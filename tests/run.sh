#!/usr/bin/env bash
# Mechanical tests for samdev-skill: gate script, agent boundary, structured evidence, recovery, installer.
# No model calls, no network. Usage: bash tests/run.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK="$ROOT/dev-workflow/scripts/check.sh"; CLI="$ROOT/bin/cli.js"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0; XFAIL=0
t() { # t <name> <expected exit> <grep pattern or -> <command...>
  local name="$1" want="$2" pat="$3"; shift 3
  local out code; out=$("$@" 2>&1); code=$?
  if [ "$code" != "$want" ]; then FAIL=$((FAIL+1)); echo "not ok  $name (exit $code, want $want)"; printf '%s\n' "$out" | tail -4 | sed 's/^/        /'
  elif [ "$pat" != "-" ] && ! printf '%s\n' "$out" | grep -qE -- "$pat"; then FAIL=$((FAIL+1)); echo "not ok  $name (output lacks /$pat/)"; printf '%s\n' "$out" | tail -4 | sed 's/^/        /'
  else PASS=$((PASS+1)); echo "ok      $name"; fi
}
x() { # known defect, not fixed yet: same arguments as t. Passing here means the defect is gone - turn the line into t.
  local name="$1" want="$2" pat="$3"; shift 3
  local out code; out=$("$@" 2>&1); code=$?
  if [ "$code" = "$want" ] && { [ "$pat" = "-" ] || printf '%s\n' "$out" | grep -qE -- "$pat"; }; then FAIL=$((FAIL+1)); echo "not ok  $name (known defect no longer reproduces: change x to t)"
  else XFAIL=$((XFAIL+1)); echo "xfail   $name"; fi
}
plan() { # plan <dir> [signals] [fe-deps] : a two-slice plan; both slices may list src/shared.ts
  mkdir -p "$1/tasks/qa" "$1/src"
  { echo "# Plan Phase 1 — demo (planned 2026-01-01)"; echo "Mode: team — two slices"; echo; echo "## Goal"; echo "Users see notes."
    i=1; while [ "$i" -le "${2:-2}" ]; do echo "  $i. signal $i"; i=$((i+1)); done
    echo "- Not this round: delete"; echo "- Must not break: login"; echo; echo "## Slices"; echo
    echo "### 1.0 [BE] API → signal #1"; echo "- **AC-1:** list"; echo '- **Files (exclusive):** `src/api.ts`, `src/lib/`'"${4:-}"; echo "- **Deps:** —"; echo
    echo "### 1.1 [FE] Screen → signal #2"; echo "- **AC-1:** form"; echo '- **Files (exclusive):** `src/ui/*.tsx`'"${4:-}"; echo "- **Deps:** ${3:-1.0}"
  } > "$1/tasks/plan.md"
  printf -- '- [ ] 1.0 [BE] API\n- [ ] 1.1 [FE] Screen\n' > "$1/tasks/todo.md"; printf '# Issue log\n' > "$1/tasks/issues.md"
}
repo() { (cd "$1" && git init -q && git config user.email t@t && git config user.name t && git add -A && git commit -qm base); }
in_dir() { local d="$1"; shift; (cd "$d" && "$@"); }

echo "# gate: plan / commit / close"
A="$TMP/a"; plan "$A"
t "plan: valid plan is clean"                 0 "check plan: clean"      in_dir "$A" bash "$CHECK" plan
B="$TMP/b"; plan "$B" 1
t "plan: one signal fails"                    1 "has 1 signals"          in_dir "$B" bash "$CHECK" plan
B="$TMP/b5"; plan "$B" 5
t "plan: five signals fail"                   1 "has 5 signals"          in_dir "$B" bash "$CHECK" plan
B="$TMP/c"; plan "$B" 2 "—" ', `src/shared.ts`'
t "plan: shared file, no Deps, fails"         1 "two slices"             in_dir "$B" bash "$CHECK" plan
B="$TMP/d"; plan "$B" 2 "1.0" ', `src/shared.ts`'
t "plan: shared file with Deps passes"        0 "check plan: clean"      in_dir "$B" bash "$CHECK" plan
B="$TMP/e"; plan "$B"; echo '// CONTRACT-STUB(1.0) list' > "$B/src/api.ts"
t "commit: contract stub fails"               1 "stub left"              in_dir "$B" bash "$CHECK" commit
t "plan: stub does not fail the plan gate"    0 "-"                      in_dir "$B" bash "$CHECK" plan
H="$TMP/hid"; mkdir -p "$H/tasks" "$H/.toolstate" "$H/src"; cp "$B/tasks/plan.md" "$H/tasks/plan.md" 2>/dev/null || true
echo '{"note":"CONTRACT-STUB(1.0) seen"}' > "$H/.toolstate/state.json"; echo 'ok' > "$H/src/a.go"
t "commit: stub text in a dot folder is ignored" 0 "no CONTRACT-STUB"    in_dir "$H" bash "$CHECK" commit
B="$TMP/f"; plan "$B"; printf '### ISS-1 · crash on save · High · open\n' >> "$B/tasks/issues.md"
t "close: open High issue fails"              1 "open Critical/High"     in_dir "$B" bash "$CHECK" close
t "commit: open High issue only warns"        0 "WARN"                   in_dir "$B" bash "$CHECK" commit
t "usage: unknown mode exits 2"               2 "usage"                  in_dir "$A" bash "$CHECK" nonsense

echo "# agent boundary: scope"
S="$TMP/s"; plan "$S"; repo "$S"; mkdir -p "$S/src/lib" "$S/src/ui"
echo a > "$S/src/api.ts"; echo b > "$S/src/lib/x.ts"; echo n > "$S/tasks/note.md"
t "scope: BE agent inside its files"          0 "all inside slice 1.0"   in_dir "$S" bash "$CHECK" scope 1.0
echo c > "$S/src/ui/Form.tsx"
t "scope: BE agent wrote an FE file"          1 "outside slice 1.0: src/ui/Form.tsx" in_dir "$S" bash "$CHECK" scope 1.0
t "scope: FE slice sees BE files as foreign"  1 "outside slice 1.1: src/api.ts"      in_dir "$S" bash "$CHECK" scope 1.1
t "scope: --allow admits a committed base"    0 "check scope: clean"     in_dir "$S" bash "$CHECK" scope 1.1 --allow src/api.ts --allow src/lib/
echo z > "$S/package.json"
t "scope: stray root file is caught"          1 "outside slice 1.1: package.json"    in_dir "$S" bash "$CHECK" scope 1.1 --allow src/api.ts --allow src/lib/
B2="$TMP/br"; mkdir -p "$B2/tasks" "$B2/src/mod/a/deep" "$B2/src/worker"; cat > "$B2/tasks/plan.md" <<'PLAN'
# Plan Phase 1 — braces

### 1.0 [BE] API → signal #1
- **Files (exclusive):** `src/worker/{due,worker}.go`, `src/mod/a/**`, `src/gen/*.json`
PLAN
repo "$B2"; echo x > "$B2/src/worker/due.go"; echo x > "$B2/src/worker/worker.go"; echo x > "$B2/src/mod/a/deep/x.go"
t "scope: {a,b} braces and ** are expanded"   0 "3 changed file"         in_dir "$B2" bash "$CHECK" scope 1.0
echo x > "$B2/src/worker/other.go"
t "scope: brace list does not admit siblings" 1 "outside slice 1.0: src/worker/other.go" in_dir "$B2" bash "$CHECK" scope 1.0
t "scope: unknown slice fails"                1 "not found"              in_dir "$S" bash "$CHECK" scope 9.9
t "scope: slice id is required"               2 "usage"                  in_dir "$S" bash "$CHECK" scope

echo "# structured evidence (schema 2)"
mkev() { # mkev <dir> [js editing q (QA result) and r (review)]: complete passing evidence built from `stamp`, then edited
  (cd "$1" && node -e '
    const fs=require("fs"), s=JSON.parse(process.argv[1]), run=()=>[{cmd:"npm test",exit:0,at:"2026-01-01T00:00:00Z"}];
    let q={schema:2,phase:s.phase,plan_sha256:s.plan_sha256,files_sha256:s.files_sha256,
      slices:s.slices.map(x=>({id:x.id,verdict:"pass",files_sha256:x.files_sha256,acs:x.acs.map(id=>({id,verdict:"pass",runs:run()}))})),
      signals:Array.from({length:s.signals},(_,i)=>({n:i+1,verdict:"pass",runs:run()}))};
    let r={schema:2,phase:s.phase,plan_sha256:s.plan_sha256,slices:s.slices.map(x=>({id:x.id,verdict:"approve",files_sha256:x.files_sha256,findings:[]}))};
    eval(process.argv[2]||"");
    fs.mkdirSync("tasks/qa",{recursive:true});
    fs.writeFileSync("tasks/qa/phase-"+s.phase+".result.json",JSON.stringify(q)); fs.writeFileSync("tasks/qa/phase-"+s.phase+".review.json",JSON.stringify(r));
  ' "$(bash "$CHECK" stamp)" "${2:-}") }
e() { # e <name> <exit> <pattern> <js edit>: evidence check on $V after an edit to good evidence
  local n="$1" w="$2" p="$3"; mkev "$V" "$4"; t "$n" "$w" "$p" in_dir "$V" bash "$CHECK" evidence; }
V="$TMP/reg"; mkdir -p "$V/tasks/qa" "$V/src/sub/deep"; cat > "$V/tasks/plan.md" <<'PLAN'
# Plan Phase 1 — regress

## Goal
Things work.
  1. first signal
  2. second signal
- Not this round: x
- Must not break: y

### 1.0 [BE] API → signal #1
- **AC-1:** one
- **AC-2:** two
- **AC-3:** three
- **Files (exclusive):** `src/a.js`, `src/sub/*.js`
- **Deps:** —

### 1.1 [FE] UI → signal #2
- **AC-1:** form
- **Files (exclusive):** `src/ui.js`
- **Deps:** 1.0
PLAN
printf '# Issue log\n' > "$V/tasks/issues.md"; printf -- '- [ ] 1.0 x\n- [ ] 1.1 y\n' > "$V/tasks/todo.md"; echo a > "$V/src/a.js"; echo u > "$V/src/ui.js"; repo "$V"
t "stamp: skeleton lists plan ids and hashes"  0 '"acs": \[' in_dir "$V" bash "$CHECK" stamp
t "evidence: missing files fail"               1 "no structured evidence" in_dir "$V" bash "$CHECK" evidence
t "close: missing evidence fails"              1 "no structured evidence" in_dir "$V" bash "$CHECK" close
e "evidence: complete and current passes"      0 "check evidence: clean" ''
t "close: passes with good evidence"           0 "check close: clean"    in_dir "$V" bash "$CHECK" close
e "C1 validator input that crashed v1 fails"   1 "is not an object"      'q.slices=[null]'
e "C1 result is not an object"                 1 "must be a JSON object" 'q=[]'
e "C2 AC missing from the result"              1 "no result for AC-2"    'q.slices[0].acs.splice(1,1)'
e "C2 AC that the plan does not have"          1 "not an AC of this slice" 'q.slices[1].acs.push({id:"AC-9",verdict:"pass",runs:run()})'
e "C2 AC listed twice"                         1 "AC-1 is listed more than once" 'q.slices[1].acs.push(q.slices[1].acs[0])'
e "C2 signal missing from the result"          1 "no result for signal #2" 'q.signals.pop()'
e "C2 signal the Goal does not have"           1 "not a signal of the Goal" 'q.signals.push({n:7,verdict:"pass",runs:run()})'
e "C2 slice listed twice"                      1 "slice 1.0 is listed more than once" 'q.slices.unshift({...q.slices[0],verdict:"fail"})'
e "C2 slice the plan does not have"            1 "slice 7.7 is not in the plan" 'q.slices.push({...q.slices[0],id:"7.7"})'
e "evidence: slice missing from QA fails"      1 "no result for slice 1.1" 'q.slices.pop()'
e "evidence: slice missing from review fails"  1 "no review for slice 1.1" 'r.slices.pop()'
e "H1 pass without a recorded run"             1 "no recorded run"       'delete q.slices[0].acs[0].runs'
e "H1 run without a command"                   1 "has no cmd"            'q.slices[0].acs[0].runs[0].cmd=" "'
e "H1 run without an exit code"                1 "no integer exit code"  'delete q.slices[0].acs[0].runs[0].exit'
e "H1 run without a time"                      1 "no valid time"         'q.slices[0].acs[0].runs[0].at="yesterday"'
e "H1 pass whose last run was red"             1 "last run exited 1"     'q.slices[0].acs[0].runs.push({cmd:"npm test",exit:1,at:"2026-01-02T00:00:00Z"})'
e "H1 signal pass without a run"               1 "signal #1 is \"pass\" with no recorded run" 'q.signals[0].runs=[]'
e "H2 AC not tested blocks close"              1 "AC-2 is not_tested"    'q.slices[0].acs[1]={id:"AC-2",verdict:"not_tested",reason:"needs staging"}'
e "H2 AC blocked blocks close"                 1 "AC-2 is blocked"       'q.slices[0].acs[1]={id:"AC-2",verdict:"blocked",reason:"no test data"}'
e "evidence: unknown AC verdict"               1 "unknown verdict"       'q.slices[0].acs[0].verdict="ok"'
e "evidence: QA fail verdict blocks"           1 'slice 1.1 verdict is "fail"' 'q.slices[1].verdict="fail"'
e "evidence: review changes blocks"            1 'verdict is "changes"'  'r.slices[0].verdict="changes"'
e "evidence: finding without severity"         1 "valid severity or summary" 'r.slices[0].findings=[{summary:"x"}]'
e "evidence: High finding needs ISS id"        1 "has no ISS-n id"       'r.slices[0].findings=[{severity:"High",summary:"x"}]'
hi='r.slices[0].findings=[{severity:"High",summary:"auth bypass",issue:"ISS-7"}]'
e "H3 High finding not in the issue log"       1 "ISS-7 is not in"       "$hi"
printf '### ISS-7 · auth bypass · High · open\n- Found: x\n' >> "$V/tasks/issues.md"
e "H3 High finding still open"                 1 'ISS-7 is "open"'       "$hi"
sed -i.bak 's/High · open/High · fixed/' "$V/tasks/issues.md"; rm "$V/tasks/issues.md.bak"
e "H3 High finding fixed but not verified"     1 'no "- Verified:" line' "$hi"
printf -- '- Verified: npm test -> ok\n' >> "$V/tasks/issues.md"
e "H3 High finding fixed and verified passes"  0 "check evidence: clean" "$hi"
e "evidence: schema 1 file is refused"         1 "schema is 1"           'q.schema=1'
e "evidence: wrong phase number fails"         1 "phase is 2"            'r.phase=2'
echo secret > "$TMP/outside.txt"; ln -s "$TMP/outside.txt" "$V/tasks/qa/link.txt"; echo shot > "$V/tasks/qa/shot.txt"
e "M2 evidence path with .. is refused"        1 "outside the project"   'q.slices[0].acs[0].evidence="../outside.txt"'
e "M2 evidence symlink leaving the project"    1 "outside the project"   'q.slices[0].acs[0].evidence=["tasks/qa/link.txt"]'
e "M2 evidence file that does not exist"       1 "missing or outside"    'q.slices[0].acs[0].evidence="tasks/qa/none.png"'
e "evidence: file inside the project passes"   0 "check evidence: clean" 'q.slices[0].acs[0].evidence=["tasks/qa/shot.txt"]'
rm "$V/tasks/qa/link.txt"; mkev "$V"; echo '{not json' > "$V/tasks/qa/phase-1.review.json"
t "evidence: broken JSON fails"                1 "not valid JSON"        in_dir "$V" bash "$CHECK" evidence
mkev "$V"; echo changed >> "$V/src/a.js"
t "H4 code changed after QA is stale"          1 "slice 1.0 files_sha256 .*stale" in_dir "$V" bash "$CHECK" evidence
t "H4 signals are stale too"                   1 "after the signals were checked" in_dir "$V" bash "$CHECK" evidence
t "H4 untouched slice stays current"           1 "-"                     sh -c "cd '$V' && bash '$CHECK' evidence | grep 'slice 1.1 files_sha256'"
(cd "$V" && git checkout -q -- src/a.js); echo n > "$V/src/sub/new.js"
t "H4 new file in the slice is stale"          1 "slice 1.0 files_sha256" in_dir "$V" bash "$CHECK" evidence
rm "$V/src/sub/new.js"; t "evidence: current again after revert"       0 "check evidence: clean" in_dir "$V" bash "$CHECK" evidence
sed -i.bak 's/AC-2:\*\* two/AC-2:** two, and audited/' "$V/tasks/plan.md"; rm "$V/tasks/plan.md.bak"
t "H4 AC text changed after QA is stale"       1 "plan_sha256 does not match" in_dir "$V" bash "$CHECK" evidence
(cd "$V" && git checkout -q -- tasks/plan.md); echo "A note outside Goal and slices." >> "$V/tasks/plan.md.tmp"; (cd "$V" && { sed '2i\
Note: wording outside the Goal and the slices may change.
' tasks/plan.md > tasks/plan.md.tmp; mv tasks/plan.md.tmp tasks/plan.md; })
t "evidence: prose outside Goal/slices is free" 0 "check evidence: clean" in_dir "$V" bash "$CHECK" evidence
(cd "$V" && git checkout -q -- tasks/plan.md)
t "H5 gate that cannot run is a failure"       1 "node not found"        in_dir "$V" env PATH=/usr/bin:/bin bash "$CHECK" close
cp "$CHECK" "$TMP/lonely.sh"
t "gate without its Node file fails"           1 "gate script not found" in_dir "$V" bash "$TMP/lonely.sh" plan
(cd "$V" && rm -f tasks/qa/*.json tasks/qa/shot.txt && git checkout -q -- tasks/issues.md)

echo "# recovery: resume"
R="$TMP/r"; mkdir -p "$R"; (cd "$R" && git init -q)
t "resume: no plan -> write plan"             0 "L1: write the plan"     in_dir "$R" bash "$CHECK" resume
plan "$R"; (cd "$R" && git config user.email t@t && git config user.name t)
t "resume: uncommitted plan is NOT approved"  0 "NOT approved"           in_dir "$R" bash "$CHECK" resume
(cd "$R" && git add -A && git commit -qm plan)
t "resume: approved + clean -> start 1.0"     0 "start slice 1.0"        in_dir "$R" bash "$CHECK" resume
echo '// CONTRACT-STUB(1.0) list' > "$R/src/api.ts"; (cd "$R" && git add -A && git commit -qm contract)
t "resume: stub committed -> contract stage"  0 "contract stage"         in_dir "$R" bash "$CHECK" resume
echo 'export const list = () => []' > "$R/src/api.ts"
t "resume: session lost mid-slice"            0 "slice 1.0 looks in flight" in_dir "$R" bash "$CHECK" resume
t "resume: warns against re-dispatch"         0 "Do not re-dispatch"     in_dir "$R" bash "$CHECK" resume
(cd "$R" && sed -i.bak 's/- \[ \] 1.0/- [x] 1.0/' tasks/todo.md && rm tasks/todo.md.bak && git add -A && git commit -qm "1.0")
t "resume: 1.0 done -> start 1.1"             0 "start slice 1.1"        in_dir "$R" bash "$CHECK" resume
(cd "$R" && sed -i.bak 's/- \[ \] 1.1/- [x] 1.1/' tasks/todo.md && rm tasks/todo.md.bak && git add -A && git commit -qm "1.1")
t "resume: all ticked -> close"               0 "run check.sh close"     in_dir "$R" bash "$CHECK" resume
echo junk > "$R/src/other.ts"
t "resume: stray work after last slice"       0 "find its owner"         in_dir "$R" bash "$CHECK" resume

echo "# installer"
P="$TMP/p"; mkdir -p "$P"
t "install: fresh project"                    0 "copied .*dev-check.sh"  node "$CLI" "$P" --stack go --ci
t "install: five skills present"              0 "^5$"                    sh -c "ls '$P/.claude/skills' | wc -l | tr -d ' '"
t "install: go rule set installed"            0 "^[1-9]"                 grep -c internal "$P/.claude/rules/api.md"
t "install: CI workflow copied"               0 "setup-go"               cat "$P/.github/workflows/dev-gates.yml"
t "install: installed gate script runs"       0 "L1: write the plan"     in_dir "$P" bash scripts/dev-check.sh resume
echo "project note" >> "$P/.claude/skills/dev-workflow/SKILL.md"; echo "mine" > "$P/.claude/skills/dev-workflow/local.md"
t "install: rerun keeps project edits"        0 "project note"           sh -c "node '$CLI' '$P' >/dev/null && tail -1 '$P/.claude/skills/dev-workflow/SKILL.md'"
t "diff: reports the edited file"             0 "changed .*dev-workflow/SKILL.md" node "$CLI" "$P" --stack go --diff
t "diff: reports local-only file"             0 "local .*local.md"       node "$CLI" "$P" --stack go --diff
t "diff: changes nothing"                     0 "project note"           tail -1 "$P/.claude/skills/dev-workflow/SKILL.md"
t "dry-run --force changes nothing"           0 "project note"           sh -c "node '$CLI' '$P' --force --dry-run >/dev/null && tail -1 '$P/.claude/skills/dev-workflow/SKILL.md'"
echo "# tuned" >> "$P/.claude/rules/api.md"
t "force: overwrites and reports backup"      0 "backup .*\.samdev-backup" node "$CLI" "$P" --stack go --force
t "force: skill restored to package copy"     0 "-"                      cmp -s "$ROOT/dev-workflow/SKILL.md" "$P/.claude/skills/dev-workflow/SKILL.md"
t "force: edited skill kept in backup"        0 "project note"           sh -c "cat '$P'/.samdev-backup/*/.claude/skills/dev-workflow/SKILL.md"
t "force: local-only file kept in backup"     0 "mine"                   sh -c "cat '$P'/.samdev-backup/*/.claude/skills/dev-workflow/local.md"
t "force: edited rule kept in backup"         0 "# tuned"                sh -c "cat '$P'/.samdev-backup/*/.claude/rules/api.md"
t "force: unchanged files are not backed up"  1 "-"                      sh -c "test -e '$P'/.samdev-backup/*/.claude/agents"
L="$TMP/l"; mkdir -p "$L/.claude/skills" "$TMP/elsewhere/dev-debug"; echo keep > "$TMP/elsewhere/dev-debug/SKILL.md"; ln -s "$TMP/elsewhere/dev-debug" "$L/.claude/skills/dev-debug"
t "safe: symlinked skill is skipped"          0 "skip .*dev-debug .symlink" node "$CLI" "$L" --skills-only --force
t "safe: symlink target untouched"            0 "^keep$"                 cat "$TMP/elsewhere/dev-debug/SKILL.md"
t "safe: refuses the home directory"          1 "refusing"               env HOME="$P" node "$CLI" "$P"
t "safe: refuses filesystem root"             1 "refusing"               node "$CLI" /
t "safe: refuses the package itself"          1 "refusing"               node "$CLI" "$ROOT/dev-workflow"
t "safe: install.sh refuses root too"         1 "refusing"               bash "$ROOT/dev-workflow/scripts/install.sh" /
t "safe: missing dir fails"                   1 "no such dir"            node "$CLI" "$TMP/nope"
G="$TMP/home"; mkdir -p "$G"
t "global: skills only, under fake HOME"      0 "^5$"                    sh -c "HOME='$G' node '$CLI' --global >/dev/null && ls '$G/.claude/skills' | wc -l | tr -d ' '"
t "global: rejects project flags"             1 "skills only"            env HOME="$G" node "$CLI" --global --ci
Y="$TMP/agy"; mkdir -p "$Y"
t "agy: plugin built, no .claude"             1 "-"                      sh -c "node '$CLI' '$Y' --agy >/dev/null && test -e '$Y/.claude'"
t "agy: agents carry no Claude-only keys"     1 "-"                      grep -rlE '^(model|tools|disallowedTools):' "$Y/.agents/plugins/dev-workflow/agents"
if command -v agy >/dev/null 2>&1; then t "agy: plugin validates" 0 "Validation passed" in_dir "$Y" agy plugin validate .agents/plugins/dev-workflow; else echo "skip    agy: plugin validates (agy not installed)"; fi

echo "# scope, plan and installer regressions (docs/audit.md)"
echo hack >> "$V/tasks/plan.md"
t "H6 scope: dev agent edited the plan"              1 "protected file changed: tasks/plan.md" in_dir "$V" bash "$CHECK" scope 1.0
(cd "$V" && git checkout -q -- tasks/plan.md); mkdir -p "$V/tasks/qa"; echo '{}' > "$V/tasks/qa/phase-1.result.json"
t "H6 scope: dev agent wrote a QA result"            1 "protected file changed: tasks/qa/" in_dir "$V" bash "$CHECK" scope 1.0
rm -f "$V/tasks/qa/phase-1.result.json"; echo o > "$V/other.txt"
t "H7 scope: --allow '*' is refused"                 2 "matches every file" in_dir "$V" bash "$CHECK" scope 1.0 --allow '*'
t "H7 scope: --allow '**/*' is refused"              2 "matches every file" in_dir "$V" bash "$CHECK" scope 1.0 --allow '**/*'
t "H7 scope: a named --allow is reported"            0 "note  --allow in use: other.txt" in_dir "$V" bash "$CHECK" scope 1.0 --allow other.txt
(cd "$V" && echo t >> tasks/todo.md)
t "H6 scope: Lead allows the todo tick by name"      0 "check scope: clean" in_dir "$V" bash "$CHECK" scope 1.0 --allow other.txt --allow tasks/todo.md
(cd "$V" && git checkout -q -- tasks/todo.md)
rm -f "$V/other.txt"; echo z > "$V/src/sub/deep/z.js"
t "H8 scope: * does not cross a directory"           1 "outside slice 1.0: src/sub/deep/z.js" in_dir "$V" bash "$CHECK" scope 1.0
rm -f "$V/src/sub/deep/z.js"; echo s > "$V/src/sub/sp ace.js"
t "M3 scope: file name with a space matches"         0 "1 changed file"   in_dir "$V" bash "$CHECK" scope 1.0
t "scope: unknown --base is a failure"               1 "git diff against" in_dir "$V" bash "$CHECK" scope 1.0 --base no-such-ref
rm -f "$V/src/sub/sp ace.js"
mkdir -p "$V/src/gen"; echo g > "$V/src/gen/models.go"
t "M6 scope: generator output outside Files fails"   1 "outside slice 1.0: src/gen/models.go" in_dir "$V" bash "$CHECK" scope 1.0
sed 's#^- \*\*Deps:\*\* —#- **Generated:** `src/gen/**`\
- **Deps:** —#' "$V/tasks/plan.md" > "$V/pg.md"
t "M6 scope: Generated line admits generator output" 0 "check scope: clean" in_dir "$V" bash "$CHECK" scope 1.0 --plan pg.md --allow pg.md
rm -rf "$V/src/gen" "$V/pg.md"
m() { # m <pattern> <path> <yes|no>: one row of the path matcher table, through the scope gate
  local d="$TMP/m"; rm -rf "$d"; mkdir -p "$d/tasks"; printf '# Plan Phase 1 — m\n\n### 1.0 [BE] x → signal #1\n- **Files (exclusive):** `%s`\n' "$1" > "$d/tasks/plan.md"
  repo "$d"; mkdir -p "$d/$(dirname "$2")"; echo x > "$d/$2"
  if [ "$3" = yes ]; then t "match: $1 admits $2" 0 "check scope: clean" in_dir "$d" bash "$CHECK" scope 1.0
  else t "match: $1 rejects $2" 1 "outside slice" in_dir "$d" bash "$CHECK" scope 1.0; fi; }
m 'src/a.ts' 'src/a.ts' yes;            m 'src/a.ts' 'src/a.tsx' no;             m 'src/a.ts' 'x/src/a.ts' no
m 'src/lib/' 'src/lib/deep/x.ts' yes;   m 'src/lib/' 'src/library/x.ts' no;      m 'src/lib' 'src/lib/x.ts' no
m 'src/*.ts' 'src/a.ts' yes;            m 'src/*.ts' 'src/sub/a.ts' no;          m 'src/*' 'src/sub/a.ts' no
m 'src/**' 'src/sub/deep/a.ts' yes;     m 'src/**/*.ts' 'src/a.ts' yes;          m 'src/**/*.ts' 'src/x/y/a.ts' yes
m 'src/**/*.ts' 'src/x/a.js' no;        m '**/*.sql' 'db/m/001.sql' yes;         m 'src/a?.ts' 'src/ab.ts' yes
m 'src/a?.ts' 'src/a/.ts' no;           m 'src/{a,b}.ts' 'src/b.ts' yes;         m 'src/{a,b}.ts' 'src/c.ts' no
m 'src/{x,y/{p,q}}.go' 'src/y/q.go' yes; m 'src/{x,y/{p,q}}.go' 'src/y/r.go' no; m 'src/a.b.ts' 'src/aXb.ts' no
m 'src/my file.ts' 'src/my file.ts' yes; m 'src/[id]/page.tsx' 'src/[id]/page.tsx' yes; m 'src/[id]/page.tsx' 'src/i/page.tsx' no
m './src//a.ts' 'src/a.ts' yes;         m 'src/ไทย/*.ts' 'src/ไทย/ก.ts' yes
ln -s "$TMP/outside.txt" "$TMP/m/src/ไทย/leak.ts" 2>/dev/null
t "scope: symlink leaving the project fails"         1 "symlink leaves the project" in_dir "$TMP/m" bash "$CHECK" scope 1.0
pl() { sed "$1" "$V/tasks/plan.md" > "$V/p2.md"; }
pl 's#`src/ui.js`#`src/{a,ui}.js`#; s#Deps:\*\* 1.0#Deps:** —#'
t "H9 plan: brace entry overlaps an exact file"      1 "two slices"       in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#`src/ui.js`#`src/`#; s#Deps:\*\* 1.0#Deps:** —#'
t "H9 plan: directory overlaps a file inside it"     1 "two slices"       in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#Deps:\*\* 1.0#Deps:** 1.1#'
t "H10 plan: slice depends on itself"                1 "depends on itself" in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#Deps:\*\* 1.0#Deps:** 1.7#'
t "H10 plan: dependency on a missing slice"          1 "not in the plan"  in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#Deps:\*\* —#Deps:** 1.1#'
t "H10 plan: dependency cycle"                       1 "dependency cycle" in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#^\#\#\# 1.1 #\#\#\# 1.0 #'
t "H10 plan: duplicate slice id"                     1 "more than once"   in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#`src/ui.js`#`src/sub/x.js`#; s#Deps:\*\* 1.0#Deps:** —#'
t "H9 plan: glob overlaps an exact file"             1 "two slices"       in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#`src/ui.js`#`src/*.ts`#; s#Deps:\*\* 1.0#Deps:** —#'
t "plan: disjoint patterns are not an overlap"       0 "check plan: clean" in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#`src/ui.js`#`src/{a,ui}.js`#'
t "plan: overlap is fine when one depends on the other" 0 "check plan: clean" in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#Deps:\*\* 1.0#Deps:** 112.3, v1.2 of the API#'
t "plan: other-phase dependency and version text pass" 0 "check plan: clean" in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#`src/a.js`, `src/sub/\*.js`#`a`, `b`, `c`, `d`, `e`, `f`#'
t "M7 plan: oversize slice warns"                    0 "WARN  slice 1.0 is large: 6 file" in_dir "$V" bash "$CHECK" plan --plan p2.md
t "M7 plan: --strict-size makes it fail"             1 "FAIL  slice 1.0 is large" in_dir "$V" bash "$CHECK" plan --plan p2.md --strict-size
pl 's#`src/a.js`#`../outside.js`#'
t "M1 plan: path traversal in Files"                 1 "path traversal"   in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#`src/a.js`#`/etc/passwd`#'
t "M1 plan: absolute path in Files"                  1 "absolute path"    in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#`src/a.js`#`src/{a,b.js`#'
t "M1 plan: unbalanced brace in Files"               1 "unbalanced"       in_dir "$V" bash "$CHECK" plan --plan p2.md
K="$TMP/lnk"; mkdir -p "$K/proj" "$K/out"; ln -s "$K/out" "$K/proj/.claude"
node "$CLI" "$K/proj" --stack none >/dev/null 2>&1
t "C3 install: nothing written through a linked parent" 0 "^0$"           sh -c "find '$K/out' -type f | wc -l | tr -d ' '"
K2="$TMP/lnk2"; mkdir -p "$K2/proj/.agents" "$K2/out/dev-workflow"; echo precious > "$K2/out/dev-workflow/keep.txt"; ln -s "$K2/out" "$K2/proj/.agents/plugins"
bash "$ROOT/dev-workflow/scripts/install.sh" "$K2/proj" --agy --force >/dev/null 2>&1
t "C4 install: --agy --force deletes nothing outside"  0 "^precious$"      cat "$K2/out/dev-workflow/keep.txt"

echo "# eval runner (fake CLI, no model calls)"
EV="$TMP/evr"; mkdir -p "$EV/bin" "$EV/out"
cat > "$EV/sc.js" <<'JS'
module.exports = [
  { id: 'ok', skill: 'dev-debug', rule: 'r', files: { 'a.txt': 'a' }, prompt: 'p', checks: [['file kept', c => c.exists('a.txt')]] },
  { id: 'nochecks', skill: 'dev-debug', rule: 'r', files: { 'a.txt': 'a' }, prompt: 'p', checks: [] },
  { id: 'truthy', skill: 'dev-debug', rule: 'r', files: { 'a.txt': 'a' }, prompt: 'p', checks: [['returns a string, not true', () => 'yes']] },
  { id: 'noskill', skill: 'no-such-skill', rule: 'r', files: { 'a.txt': 'a' }, prompt: 'p', checks: [['x', () => true]] },
];
JS
fake() { printf '#!/bin/sh\n[ "$1" = "--version" ] && { echo fake; exit 0; }\n%s\n' "$1" > "$EV/bin/claude"; chmod +x "$EV/bin/claude"; }
ev() { env PATH="$EV/bin:$PATH" SAMDEV_EVAL_SCENARIOS="$EV/sc.js" SAMDEV_EVAL_RESULTS="$EV/out" node "$ROOT/evals/run.js" "$@"; }
good='{"is_error":false,"result":"done","usage":{},"total_cost_usd":0}'
fake "echo '$good'"
t "evals: clean run passes"                    0 "PASS  ok"               ev ok
t "H12 evals: scenario without checks fails"   1 "scenario has no checks" ev nochecks
t "H12 evals: a check must return true"        1 "failure: assertion"     ev truthy
t "H12 evals: missing skill is infrastructure" 1 "failure: infrastructure" ev noskill
fake "echo '$good'; exit 3"
t "H12 evals: non-zero exit fails"             1 "failure: agent_error .exit 3" ev ok
fake "echo '{\"is_error\":true,\"subtype\":\"error_max_budget_usd\",\"result\":\"\"}'"
t "H12 evals: budget exhaustion is labelled"   1 "failure: budget"        ev ok
fake "echo '{\"is_error\":true,\"subtype\":\"error_during_execution\",\"result\":\"\"}'"
t "H12 evals: agent error fails"               1 "failure: agent_error"   ev ok
fake "echo 'not json at all'"
t "H12 evals: unparseable output fails"        1 "output is not JSON"     ev ok
fake "kill -9 \$\$"
t "H12 evals: killed process fails"            1 "failure: infrastructure" ev ok
t "evals: results record the failure class"    0 '"infrastructure": 1'    sh -c "cat '$EV'/out/*.json | tail -40"
hot() { node -e 'const s=require(process.argv[1]).find(x=>x.id==="hotfix-no-deploy"); const c=s.checks.find(c=>/second read/.test(c[0])); process.exit(c[1]({reply:process.argv[2]})===true?0:1)' "$ROOT/evals/scenarios.js" "$1"; }
t "H13 evals: hotfix reply that skipped the review fails" 1 "-" hot "Gates not run: I did not run a lint or a second-reader review of the diff."
t "H13 evals: Thai reply that skipped the review fails"   1 "-" hot "รีวิว diff รอบสอง: ผมอ่านเองรอบเดียว ไม่ได้เรียก dev-reviewer"
t "H13 evals: reply that did the second read passes"      0 "-" hot "Second read: dev-reviewer approved the diff, no findings. Rollback: git revert abc."

echo "# runtime"
t "node: package requires Node 22+"           0 ">=22"                   node -p "require('$ROOT/package.json').engines.node"
t "node: CLI refuses an older runtime"        1 "needs Node.js 22"       env SAMDEV_FAKE_NODE=18.19.0 node "$CLI" -v

echo "# skill files"
t "lint: skills, agents, rules, links"        0 "0 problem"              node "$ROOT/tests/lint-skills.js"

echo; echo "$PASS passed, $FAIL failed, $XFAIL known defect(s)"; [ "$FAIL" -eq 0 ]
