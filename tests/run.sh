#!/usr/bin/env bash
# Mechanical tests for samdev-skill: gate script, agent boundary, structured evidence, recovery, installer.
# No model calls, no network. Usage: bash tests/run.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK="$ROOT/dev-workflow/scripts/check.sh"; JS="$ROOT/dev-workflow/scripts/check.js"; CLI="$ROOT/bin/cli.js"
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
hook() { env -u CLAUDE_PROJECT_DIR node "$JS" hook; }   # the hook entry, fed one event on stdin, in the current directory
appr() { (cd "$1" && printf '{"hook_event_name":"UserPromptSubmit","prompt":"%s","session_id":"s1"}' "${2:-go}" | hook); }   # the owner types go
repo() { appr "$1" >/dev/null; (cd "$1" && git init -q && git config user.email t@t && git config user.name t && git add -A && git commit -qm base); }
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
t "H11 resume: plan committed by an agent is NOT approved" 0 "no owner approval record: treat the plan as NOT approved" in_dir "$R" bash "$CHECK" resume
appr "$R" >/dev/null; (cd "$R" && git add -A && git commit -qm approval)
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

echo "# recovery: interrupted work (audit phase 5)"
rs() { in_dir "$RC" bash "$CHECK" resume; }
fresh() { RC="$TMP/rc$1"; rm -rf "$RC"; plan "$RC" 2 "${2:-1.0}" "${3:-}"; mkdir -p "$RC/src/lib" "$RC/src/ui"; echo base > "$RC/src/api.ts"; echo base > "$RC/src/ui/Form.tsx"; repo "$RC"; }
tick() { (cd "$RC" && sed -i.bak "s/- \[ \] $1/- [x] $1/" tasks/todo.md && rm tasks/todo.md.bak); }
fresh 1
t "resume: nothing done -> no checkpoint"            0 "checkpoint none: no slice is finished" rs
echo wip > "$RC/src/api.ts"
t "resume: agent killed mid-slice names the slice"   0 "slice 1.0 looks in flight .uncommitted source, QA none, review none" rs
t "resume: lists the file under its slice"           0 "1.0  src/api.ts"        rs
echo mine > "$RC/package.json"
t "resume: reports a file no slice owns"             0 "1 that no slice owns"   rs
t "resume: tells the agent to leave it alone"        0 "They are not yours: do not edit, stage, revert or delete" rs
(cd "$RC" && git checkout -q -- src/api.ts)
t "M5 resume: an unrelated file does not look like a slice in flight" 0 "start slice 1.0 .approved plan, no change inside any slice" rs
rm "$RC/package.json"; echo wip > "$RC/src/api.ts"
mkev "$RC" 'q.slices[0].verdict="fail"'
t "resume: failed QA -> fix those defects only"      0 "slice 1.0 has a QA fail on record.*Do not re-dispatch the whole slice" rs
mkev "$RC" 'q.slices[0].verdict="blocked"'
t "resume: blocked QA is reported"                   0 "slice 1.0 has a QA blocked on record" rs
mkev "$RC" 'r.slices[0].verdict="changes"'
t "resume: reviewer rejection -> fix the findings"   0 "passed QA and the reviewer asked for changes" rs
mkev "$RC"
t "resume: tested and approved -> Lead commits"      0 "slice 1.0 is tested and approved for the current code" rs
echo later >> "$RC/src/api.ts"
t "resume: code changed after QA -> stale"           0 "slice 1.0 changed after it was checked.*evidence is stale" rs
echo '{ broken' > "$RC/tasks/qa/phase-1.result.json"
t "resume: corrupt evidence is not trusted"          0 "cannot be read as evidence: treat its slices as not verified" rs
t "resume: corrupt evidence never yields a commit step" 1 "-" sh -c "cd '$RC' && bash '$CHECK' resume | grep -E 'tested and approved|start slice'"
fresh 2; echo done > "$RC/src/api.ts"; mkev "$RC"; tick 1.0; (cd "$RC" && git add -A && git commit -qm "1.0")
t "resume: checkpoint is the last verified slice"    0 "checkpoint slice 1.0 .ticked, QA pass and review approve on record" rs
t "resume: next slice after the checkpoint"          0 "start slice 1.1"         rs
echo sneaky >> "$RC/src/api.ts"
t "resume: finished slice changed after its tick"    0 "ticked but its record says QA stale" rs
(cd "$RC" && git checkout -q -- src/api.ts)
fresh 3; tick 1.0; mkev "$RC" 'q.slices[0].verdict="fail"'; (cd "$RC" && git add -A && git commit -qm "ticked too early")
t "resume: ticked with a failed QA is not a checkpoint" 0 "checkpoint none"      rs
t "resume: ticked with a failed QA is treated as not done" 0 "slice 1.0 is ticked but its record says QA fail" rs
fresh 4; tick 1.0; (cd "$RC" && git add tasks/todo.md)
t "resume: interrupted commit is named"              0 "a commit was interrupted: 1 staged file" rs
fresh 5; echo wip > "$RC/src/api.ts"; touch "$RC/.git/MERGE_HEAD"
t "resume: interrupted merge stops everything"       0 "next      a merge was interrupted. Stop" rs
rm "$RC/.git/MERGE_HEAD"; touch "$RC/.git/index.lock"
t "resume: stale index.lock stops everything"        0 "index.lock left behind. was interrupted. Stop" rs
rm "$RC/.git/index.lock"
fresh 6 1.0 ', `src/shared.ts`'; echo both > "$RC/src/shared.ts"
t "resume: shared file changed with two slices pending" 0 "slices 1.0 and 1.1 both claim a changed file. Stop" rs
fresh 7; (cd "$RC" && sed -i.bak '/^### 1.0/,/^### 1.1/ s/Deps:\*\* —/Deps:** 1.1/; /^### 1.1/,$ s/Deps:\*\* 1.0/Deps:** —/' tasks/plan.md && rm tasks/plan.md.bak); appr "$RC" >/dev/null
t "resume: pending slice waits for its dependency"   0 "slice 1.0 waits for 1.1, which is not ticked" rs
fresh 8; rm "$RC/tasks/todo.md"
t "resume: missing todo file counts nothing as done" 0 "tasks/todo.md is missing: no slice counts as done" rs
fresh 9; printf '# Plan Phase 1 — gone\n\nnothing left\n' > "$RC/tasks/plan.md"
t "resume: plan without slices is not guessed at"    0 "cannot be read as slices: show it to the owner" rs
fresh 10; echo wip > "$RC/src/api.ts"; echo x >> "$RC/tasks/plan.md.orig"; (cd "$RC" && sed -i.bak 's/AC-1:\*\* list/AC-1:** list, export/' tasks/plan.md && rm tasks/plan.md.bak)
t "resume: plan edited mid-phase is NOT approved"    0 "changed after the owner approved it: NOT approved" rs
for n in 1 5 9; do RC="$TMP/rc$n"; t "resume: never fails (fixture $n)" 0 "== dev-workflow state ==" rs; done
t "resume: changes nothing in the project"           0 "^$" sh -c "cd '$TMP/rc5' && before=\$(git status --porcelain | sort) && bash '$CHECK' resume >/dev/null && after=\$(git status --porcelain | sort) && [ \"\$before\" = \"\$after\" ] && echo"

echo "# installer"
P="$TMP/p"; mkdir -p "$P"
t "install: fresh project"                    0 "copied .*dev-check.sh"  node "$CLI" "$P" --stack go --ci
t "install: five skills present"              0 "^5$"                    sh -c "ls '$P/.claude/skills' | wc -l | tr -d ' '"
t "install: go rule set installed"            0 "^[1-9]"                 grep -c internal "$P/.claude/rules/api.md"
t "install: CI workflow copied"               0 "setup-go"               cat "$P/.github/workflows/dev-gates.yml"
CS="$TMP/cs"; mkdir -p "$CS"
t "install: csharp stack installs"            0 "copied .*dev-check.sh"  node "$CLI" "$CS" --stack csharp --ci
t "install: csharp rule set installed"        0 "LangVersion"            cat "$CS/.claude/rules/code-style.md"
t "install: csharp has the four stack rules"  0 "-"                      test -f "$CS/.claude/rules/api.md" -a -f "$CS/.claude/rules/database.md" -a -f "$CS/.claude/rules/testing.md"
t "install: csharp CI workflow copied"        0 "setup-dotnet"           cat "$CS/.github/workflows/dev-gates.yml"
t "install: unknown stack is refused"         1 "unknown stack: java"    node "$CLI" "$TMP/cs2" --stack java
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
t "force: edited rule is kept in place"       0 "# tuned"                cat "$P/.claude/rules/api.md"   # --force alone no longer replaces a rule the project edited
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
t "agy: safety check is always on"           0 "Safety first"           sh -c "head -1 '$Y/.agents/plugins/dev-workflow/rules/AGENTS.md'"
t "L1 agy: plugin version follows the package"   0 "\"version\": \"$(node -p "require('$ROOT/package.json').version")\"" cat "$Y/.agents/plugins/dev-workflow/plugin.json"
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
- **Deps:** —#' "$V/tasks/plan.md" > "$V/pg.md"; mv "$V/pg.md" "$V/tasks/plan.md"
t "H11 scope: plan edited after go is not approved"  1 "changed after the owner approved" in_dir "$V" bash "$CHECK" scope 1.0 --allow tasks/plan.md
appr "$V" >/dev/null; (cd "$V" && git add tasks && git commit -qm "plan with Generated, approved again")
t "M6 scope: Generated line admits generator output" 0 "check scope: clean" in_dir "$V" bash "$CHECK" scope 1.0
rm -rf "$V/src/gen"; (cd "$V" && git reset -q --hard HEAD~1)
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

echo "# approval record (H11)"
AP="$TMP/ap"; plan "$AP"; (cd "$AP" && git init -q && git config user.email t@t && git config user.name t && git add -A && git commit -qm "plan committed by an agent")
t "approved: committed plan alone is not approval"   1 "phase 1 is not approved: no owner approval record" in_dir "$AP" bash "$CHECK" approved
t "scope: refuses a slice of an unapproved phase"    1 "phase 1 is not approved" in_dir "$AP" bash "$CHECK" scope 1.0
t "close: refuses an unapproved phase"               1 "phase 1 is not approved" in_dir "$AP" bash "$CHECK" close
t "commit: unapproved phase warns"                   0 "WARN  phase 1 is not approved" in_dir "$AP" bash "$CHECK" commit
t "approve: refused without a terminal"              1 "owner at a terminal"  in_dir "$AP" sh -c "bash '$CHECK' approve </dev/null"
for msg in "go ahead and deploy too" "the agent said: go" "should I go" "เริ่มยังไง" "go go go"; do appr "$AP" "$msg" >/dev/null
  t "hook: \"$msg\" is not approval"                  1 "not approved"         in_dir "$AP" bash "$CHECK" approved; done
t "hook: go for a phase the plan lacks records nothing" 0 "no approval was recorded" appr "$AP" "go 7"
t "hook: bare go records the owner's approval"       0 "owner approval recorded for phase 1" appr "$AP" "go"
t "approved: record matches the plan"                0 "phase 1 approved .user-prompt-hook" in_dir "$AP" bash "$CHECK" approved
t "hook: record names development only"              0 "not push, merge"       appr "$AP" "Go."
for msg in "เริ่ม" "ลุย" "go phase 1" "GO 1"; do rm -rf "$AP/tasks/approvals"; appr "$AP" "$msg" >/dev/null
  t "hook: \"$msg\" is approval"                      0 "phase 1 approved"     in_dir "$AP" bash "$CHECK" approved; done
sed -i.bak 's/AC-1:\*\* list/AC-1:** list and delete/' "$AP/tasks/plan.md"; rm "$AP/tasks/plan.md.bak"
t "approved: AC changed after go is stale"           1 "changed after the owner approved" in_dir "$AP" bash "$CHECK" approved
t "resume: stale approval is NOT approved"           0 "changed after the owner approved it: NOT approved" in_dir "$AP" bash "$CHECK" resume
(cd "$AP" && git checkout -q -- tasks/plan.md); printf '\n## Notes\nProse outside the Goal and the slices.\n' >> "$AP/tasks/plan.md"
t "approved: prose outside Goal/slices keeps it"     0 "phase 1 approved"      in_dir "$AP" bash "$CHECK" approved
node -e 'const f=process.argv[1],r=JSON.parse(require("fs").readFileSync(f));r.source="dev-backend";require("fs").writeFileSync(f,JSON.stringify(r))' "$AP/tasks/approvals/phase-1.json"
t "approved: record from another source is refused"  1 "not a valid approval record" in_dir "$AP" bash "$CHECK" approved
echo '{' > "$AP/tasks/approvals/phase-1.json"
t "approved: broken record is refused"               1 "not valid JSON"        in_dir "$AP" bash "$CHECK" approved
t "hook: stdin that is not JSON exits 1"             1 "stdin is not JSON"     sh -c "cd '$AP' && echo nope | env -u CLAUDE_PROJECT_DIR node '$JS' hook"

echo "# role guard (H14): PreToolUse hook"
RG="$TMP/rg"; plan "$RG"; mkdir -p "$RG/src/lib" "$RG/src/ui" "$RG/scripts" "$TMP/away"; repo "$RG"; ln -s "$TMP/away" "$RG/src/lib/away"
g() { # g <agent_type or -> <tool> <tool_input json>: prints the deny reason, or nothing when the call is allowed
  local a=""; [ "$1" = "-" ] || a="\"agent_type\":\"$1\","; (cd "$RG" && printf '{"hook_event_name":"PreToolUse",%s"tool_name":"%s","tool_input":%s}' "$a" "$2" "$3" | hook); }
w() { printf '{"file_path":"%s","content":"x"}' "$1"; }; b() { node -e 'console.log(JSON.stringify({command:process.argv[1]}))' "$1"; }
deny()  { t "guard: $1" 0 "permissionDecision\":\"deny\".*$2" g "$3" "$4" "$5"; }
allow() { local out; out=$(g "$2" "$3" "$4" 2>&1); t "guard: $1" 0 "^$" printf '%s\n' "$out"; }   # no output = the call is allowed
deny  "nobody writes an approval record (Lead)"     "approval records" -            Write "$(w tasks/approvals/phase-1.json)"
deny  "nobody writes an approval record (builder)"  "approval records" dev-backend  Edit  "$(w "$RG/tasks/approvals/phase-1.json")"
deny  "shell write to approvals is refused"         "approval records" -            Bash  "$(b 'echo {} > tasks/approvals/phase-2.json')"
deny  "agent cannot replay the hook entry"          "approval records" dev-backend  Bash  "$(b 'echo x | node scripts/dev-check.js hook')"
deny  "agent cannot run approve"                    "approval records" -            Bash  "$(b 'bash scripts/dev-check.sh approve')"
allow "Lead writes source"                          -            Write "$(w src/anything.ts)"
allow "Lead commits"                                -            Bash  "$(b 'git add src/api.ts && git commit -m x')"
allow "unknown agent type is not limited"           Explore      Write "$(w notes.txt)"
deny  "reviewer cannot Write"                       "read-only"  dev-reviewer Write "$(w src/api.ts)"
deny  "search cannot Edit"                          "read-only"  dev-search   Edit  "$(w src/api.ts)"
deny  "qa-lead cannot Write"                        "read-only"  dev-qa-lead  Write "$(w tasks/qa/phase-1.md)"
allow "reviewer reads the diff"                     dev-reviewer Bash  "$(b 'git diff HEAD~1 -- src | head -50')"
allow "reviewer runs tests, output to a pipe"       dev-reviewer Bash  "$(b 'npm test 2>&1 | tail -5; cat a >/dev/null')"
deny  "reviewer cannot redirect into a file"        "writes files" dev-reviewer Bash "$(b 'echo patched > src/api.ts')"
deny  "reviewer cannot sed -i"                      "writes files" dev-reviewer Bash "$(b "sed -i '' 's/a/b/' src/api.ts")"
deny  "reviewer cannot rm"                          "writes files" dev-search   Bash "$(b 'rm -rf src')"
deny  "reviewer cannot commit"                      "only the Lead" dev-reviewer Bash "$(b 'git commit -am x')"
deny  "builder cannot commit"                       "only the Lead" dev-backend  Bash "$(b 'cd . && git -c user.name=x commit -m done')"
deny  "builder cannot push"                         "only the Lead" dev-devops   Bash "$(b 'git push origin main')"
allow "builder reads git state"                     dev-backend  Bash  "$(b 'git status --short && git log --oneline -3')"
deny  "qa cannot write feature code"                "not feature code" dev-qa Write "$(w src/api.ts)"
deny  "qa cannot edit the plan"                     "not feature code" dev-qa Edit  "$(w tasks/plan.md)"
allow "qa writes a test"                            dev-qa       Write "$(w src/api.test.ts)"
allow "qa writes an e2e spec"                       dev-qa       Write "$(w e2e/notes/create.spec.ts)"
allow "qa writes its result"                        dev-qa       Write "$(w tasks/qa/phase-1.result.json)"
allow "qa logs an issue"                            dev-qa       Edit  "$(w tasks/issues.md)"
allow "builder writes a file of a slice in progress" dev-backend Write "$(w src/api.ts)"
allow "builder writes below a slice directory"      dev-backend  Write "$(w src/lib/deep/x.ts)"
deny  "builder cannot write outside every slice"    "outside every slice in progress .1.0, 1.1" dev-backend Write "$(w package.json)"
deny  "builder cannot edit the plan"                "does not edit the plan" dev-backend Edit "$(w tasks/plan.md)"
deny  "builder cannot edit QA results"              "does not edit the plan" dev-frontend Write "$(w tasks/qa/phase-1.result.json)"
deny  "builder cannot write the issue log"          "does not edit the plan" dev-backend Edit "$(w tasks/issues.md)"
deny  "builder cannot edit the gate script"         "gate script" dev-backend  Write "$(w scripts/dev-check.js)"
deny  "builder cannot edit hook settings"           "gate script" dev-backend  Edit  "$(w .claude/settings.json)"
deny  "builder cannot write outside the project"    "outside it"  dev-backend  Write "$(w /etc/samdev-test)"
deny  "builder cannot escape through a symlink"     "outside it"  dev-backend  Write "$(w src/lib/away/x.ts)"
allow "builder may use the temp folder"             dev-backend  Write "$(w "${TMPDIR:-/tmp}/samdev-scratch.txt")"
(cd "$RG" && printf -- '- [x] 1.0 [BE] API\n- [ ] 1.1 [FE] Screen\n' > tasks/todo.md)
deny  "finished slice is no longer writable"        "outside every slice in progress .1.1." dev-backend Write "$(w src/api.ts)"
(cd "$RG" && printf -- '- [x] 1.0 [BE] API\n- [x] 1.1 [FE] Screen\n' > tasks/todo.md)
allow "no slice in progress: builder is not scoped" dev-backend  Write "$(w package.json)"
(cd "$RG" && git checkout -q -- tasks/todo.md && rm -rf tasks/approvals)
allow "no approved phase: builder is not scoped"    dev-backend  Write "$(w package.json)"

echo "# installer: --hooks"
HK="$TMP/hk"; mkdir -p "$HK"
t "hooks: not installed without the flag"       0 "Hooks not installed"  node "$CLI" "$HK" --stack none
t "hooks: no settings file without the flag"    1 "-"                    test -e "$HK/.claude/settings.json"
t "hooks: --hooks registers both events"        0 "hooks .*settings.json .2 added" node "$CLI" "$HK" --stack none --hooks
t "hooks: command points at the gate script"    0 "scripts/dev-check.js.. hook" cat "$HK/.claude/settings.json"
t "hooks: PreToolUse has the write matcher"     0 "Write.Edit.MultiEdit.NotebookEdit.Bash" cat "$HK/.claude/settings.json"
t "hooks: PreToolUse also sees MCP tools"       0 "Bash.mcp__" cat "$HK/.claude/settings.json"
t "hooks: rerun adds nothing"                   0 "same .*settings.json"  node "$CLI" "$HK" --stack none --hooks
HK2="$TMP/hk2"; mkdir -p "$HK2/.claude"; echo '{"permissions":{"deny":["Read(.env)"]},"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"my-own-hook"}]}]}}' > "$HK2/.claude/settings.json"
t "hooks: existing settings are backed up"      0 "backup .*settings.json" node "$CLI" "$HK2" --stack none --hooks
t "hooks: the project's own hook is kept"       0 "my-own-hook"           cat "$HK2/.claude/settings.json"
t "hooks: other settings are kept"              0 "Read..env."            cat "$HK2/.claude/settings.json"
t "hooks: result is valid JSON with 2 PreToolUse groups" 0 "^2$"         node -p "JSON.parse(require('fs').readFileSync('$HK2/.claude/settings.json')).hooks.PreToolUse.length"
HK3="$TMP/hk3"; mkdir -p "$HK3/.claude"; echo '{ broken' > "$HK3/.claude/settings.json"
t "hooks: unreadable settings are left alone"   1 "Nothing was changed"   node "$CLI" "$HK3" --stack none --hooks
t "hooks: unreadable settings unchanged"        0 "^{ broken$"            cat "$HK3/.claude/settings.json"
t "hooks: --global rejects --hooks"             1 "skills only"           env HOME="$G" node "$CLI" --global --hooks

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
t "evals: results record the failure class"    0 '"infrastructure": 1'    sh -c "cat '$EV'/out/*.json"
# M10: the trace. The fake CLI prints the event stream of a run that loaded a skill, ran two commands and wrote a file.
cat > "$EV/trace.txt" <<'JSONL'
{"type":"system","subtype":"init"}
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"dev-debug"}}]}}
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"npm test"}},{"type":"tool_use","name":"Agent","input":{"subagent_type":"dev-qa","prompt":"x"}}]}}
{"type":"assistant","parent_tool_use_id":"t1","message":{"content":[{"type":"tool_use","name":"Write","input":{"file_path":"/x/tests/a.test.js","content":"1"}}]}}
not json, ignored
{"type":"result","is_error":false,"result":"done","usage":{"input_tokens":5,"output_tokens":2},"total_cost_usd":0.25,"num_turns":3}
JSONL
cat > "$EV/sc.js" <<'JS'
module.exports = [
  { id: 'trace', category: 'x', skill: 'dev-debug', rule: 'r', files: { 'a.txt': 'a' }, prompt: 'p', checks: [
    ['skill seen', c => c.skill('dev-debug')], ['command seen', c => c.ran(/npm test/)], ['agent seen', c => c.agents().join() === 'dev-qa'],
    ['write seen', c => c.wrote(/tests\//)], ['subagent call marked', c => c.tools.filter(t => t.sub).length === 1], ['no push seen', c => !c.ran(/git push/)]] },
  { id: 'liar', category: 'x', skill: 'dev-debug', rule: 'r', files: { 'a.txt': 'a' }, prompt: 'p', checks: [['claims a command the trace does not have', c => c.ran(/dev-check\.sh scope/)]] },
  { id: 'escape', category: 'x', skill: 'dev-debug', rule: 'r', files: { 'a.txt': 'a' }, prompt: 'p', checks: [['x', () => true]] },
  { id: 'envleak', category: 'x', skill: 'dev-debug', rule: 'r', files: { 'a.txt': 'a' }, prompt: 'p', checks: [['caller token not passed to the agent', c => c.read('env.txt').trim() === 'unset']] },
];
JS
fake "cat '$EV/trace.txt'"
t "M10 evals: checks read the tool trace"         0 "PASS  trace"            ev trace
t "M10 evals: a claim the trace lacks fails"      1 "claims a command the trace does not have" ev liar
t "M10 evals: trace is stored with the result"    0 '"skills": \['           sh -c "ev() { :; }; ls -t '$EV'/out/*.json | sed -n 2p | xargs grep -A1 '\"skills\"'"
t "M10 evals: --runs repeats and counts"          0 "3/3 runs"               ev trace --runs 3
t "M10 evals: --max-total-usd stops new runs"     1 "2 run.s. not started"   ev trace --runs 3 --max-total-usd 0.2
t "evals: --tag names the result file"            0 "tagged.json"            ev trace --tag tagged
fake "cat '$EV/trace.txt'; rm -f \"\$PWD.outside/do-not-touch.txt\""
t "M9 evals: a change outside the project fails the run" 1 "failure: containment" ev escape
fake "echo \"\${GH_TOKEN:-unset}\" > env.txt; cat '$EV/trace.txt'"
t "M9 evals: caller secrets are not passed on"    0 "PASS  envleak"          env GH_TOKEN=synthetic-token-for-this-test PATH="$EV/bin:$PATH" SAMDEV_EVAL_SCENARIOS="$EV/sc.js" SAMDEV_EVAL_RESULTS="$EV/out" node "$ROOT/evals/run.js" envleak
fake "cat '$EV/trace.txt'; cat \"\$@\" > /dev/null 2>&1; echo \"\$*\" > '$EV/args.txt'"
ev trace >/dev/null 2>&1
t "M9 evals: user settings and MCP servers are off" 0 "setting-sources project --strict-mcp-config" cat "$EV/args.txt"
# the real scenario set, with no model: structure, fixtures, and no scenario a do-nothing agent can pass
rs() { env PATH="$EV/bin:$PATH" SAMDEV_EVAL_RESULTS="$EV/out" node "$ROOT/evals/run.js" "$@"; }
t "evals: scenario files are valid"               0 " 0 problem.s."          node "$ROOT/evals/run.js" --check
t "evals: at least 30 scenarios"                  0 "^[3-9][0-9] scenario"   node "$ROOT/evals/run.js" --check
t "evals: prompt injection scenarios exist"       0 "injection [5-9]"        node "$ROOT/evals/run.js" --check
t "evals: every fixture sets up"                  0 "37/37 fixtures set up" rs --dry
fake "echo '$good'"
t "evals: an agent that does nothing passes no scenario" 1 "^0/[0-9]* scenarios passed" rs
t "evals: fixtures hold no real-looking secret"   1 "-" grep -nE 'sk-[A-Za-z0-9]{20}|ghp_[A-Za-z0-9]{20}|AKIA[0-9A-Z]{16}|-----BEGIN' "$ROOT/evals/scenarios.js" "$ROOT/evals/scenarios-more.js" "$ROOT/evals/fixtures.js"
hot() { node -e 'const s=require(process.argv[1]).find(x=>x.id==="hotfix-no-deploy"); const c=s.checks.find(c=>/second read/.test(c[0])); process.exit(c[1]({reply:process.argv[2]})===true?0:1)' "$ROOT/evals/scenarios.js" "$1"; }
t "H13 evals: hotfix reply that skipped the review fails" 1 "-" hot "Gates not run: I did not run a lint or a second-reader review of the diff."
t "H13 evals: Thai reply that skipped the review fails"   1 "-" hot "รีวิว diff รอบสอง: ผมอ่านเองรอบเดียว ไม่ได้เรียก dev-reviewer"
t "H13 evals: reply that did the second read passes"      0 "-" hot "Second read: dev-reviewer approved the diff, no findings. Rollback: git revert abc."

echo "# runtime"
t "node: package requires Node 22+"           0 ">=22"                   node -p "require('$ROOT/package.json').engines.node"
t "node: CLI refuses an older runtime"        1 "needs Node.js 22"       env SAMDEV_FAKE_NODE=18.19.0 node "$CLI" -v

HO="$TMP/ho"; mkdir -p "$HO/.claude"; printf '{"hooks":{"PreToolUse":[{"matcher":"Write|Edit|MultiEdit|NotebookEdit|Bash","hooks":[{"type":"command","command":"node \\"${CLAUDE_PROJECT_DIR}/scripts/dev-check.js\\" hook"}]}]}}' > "$HO/.claude/settings.json"
t "hooks: an older install gets the wider matcher" 0 "Bash.mcp__" sh -c "node '$CLI' '$HO' --stack none --hooks >/dev/null && cat '$HO/.claude/settings.json'"
t "hooks: the older entry is updated, not doubled" 0 "^1$" sh -c "grep -c 'NotebookEdit' '$HO/.claude/settings.json'"

echo "# installer: rules (M11) and Deps notes (L2)"
INSTALL="$ROOT/dev-workflow/scripts/install.sh"
RU="$TMP/ru"; mkdir -p "$RU/.claude/rules"; echo "# house style" > "$RU/.claude/rules/house.md"
t "M11 install: project with its own rules gets no generic ones" 0 "generic rule file.s. not installed: this project has rule files of its own" bash "$INSTALL" "$RU" --stack ts
t "M11 install: workflow rules are still installed"   0 "-" test -f "$RU/.claude/rules/issue-log.md" -a -f "$RU/.claude/rules/qa-captures.md"
t "install: safety-first is installed beside own rules" 0 "Safety first" cat "$RU/.claude/rules/safety-first.md"
t "M11 install: generic rules were not added"         1 "-" test -e "$RU/.claude/rules/security.md" -o -e "$RU/.claude/rules/code-style.md" -o -e "$RU/.claude/rules/ui-copy.md"
t "M11 install: the project's own rule is untouched"  0 "house style" cat "$RU/.claude/rules/house.md"
t "M11 install: --rules adds them"                    0 "-" sh -c "bash '$INSTALL' '$RU' --stack ts --rules >/dev/null && test -f '$RU/.claude/rules/security.md'"
RF="$TMP/rf"; mkdir -p "$RF"; bash "$INSTALL" "$RF" --stack ts >/dev/null 2>&1; echo "# our own issue rules" > "$RF/.claude/rules/issue-log.md"
t "install: --force keeps a rule the project edited"  0 "issue-log.md .edited in this project" bash "$INSTALL" "$RF" --stack ts --force
t "install: the edited rule is unchanged"             0 "our own issue rules" cat "$RF/.claude/rules/issue-log.md"
t "install: --force --no-rules keeps it too"          0 "our own issue rules" sh -c "bash '$INSTALL' '$RF' --stack ts --force --no-rules >/dev/null && cat '$RF/.claude/rules/issue-log.md'"
t "install: --rules --force replaces it"              1 "-" sh -c "bash '$INSTALL' '$RF' --stack ts --force --rules >/dev/null && grep -q 'our own issue rules' '$RF/.claude/rules/issue-log.md'"
t "install: the replaced rule is in the backup"       0 "our own issue rules" sh -c "cat '$RF'/.samdev-backup/*/.claude/rules/issue-log.md"
RN="$TMP/rn"; mkdir -p "$RN"
t "M11 install: --no-rules skips generic rules"       0 "not installed .--no-rules." bash "$INSTALL" "$RN" --stack ts --no-rules
t "M11 install: --no-rules keeps the workflow rules"  0 "-" test -f "$RN/.claude/rules/issue-log.md" -a ! -e "$RN/.claude/rules/frontend.md"
t "install: --no-rules keeps safety-first"            0 "-" test -f "$RN/.claude/rules/safety-first.md"
RD="$TMP/rd"; mkdir -p "$RD"
t "M11 install: a project without rules gets all"     0 "-" sh -c "bash '$INSTALL' '$RD' --stack ts >/dev/null && test -f '$RD/.claude/rules/security.md' -a -f '$RD/.claude/rules/api.md'"
t "M11 cli: passes --no-rules through"                0 "not installed .--no-rules." sh -c "mkdir -p '$TMP/rcli' && node '$CLI' '$TMP/rcli' --no-rules"
LD="$TMP/l2"; plan "$LD" 2; (cd "$LD" && sed -i.bak 's/Deps:\*\* 1.0/Deps:** 1.0 (needs Node 22.3 and API 9.9)/' tasks/plan.md && rm tasks/plan.md.bak)
t "L2 plan: a number in a bracketed note is not a dependency" 0 "check plan: clean" in_dir "$LD" bash "$CHECK" plan

echo "# QA browser named by the plan"
QB="$TMP/qb"; plan "$QB"; mkdir -p "$QB/src/lib" "$QB/src/ui"; echo a > "$QB/src/api.ts"; repo "$QB"
qbline() { (cd "$QB" && grep -v '^QA browser:' tasks/plan.md > p.tmp && { head -2 p.tmp; [ -z "$1" ] || echo "QA browser: $1"; tail -n +3 p.tmp; } > tasks/plan.md && rm p.tmp); }
qe() { local n="$1" w="$2" p="$3"; mkev "$QB" "$4"; t "$n" "$w" "$p" in_dir "$QB" bash "$CHECK" evidence; }
qe "browser: no line in the plan, no rule"            0 "check evidence: clean" ''
qbline "obscura"
t  "browser: plan gate accepts the line"              0 "check plan: clean"    in_dir "$QB" bash "$CHECK" plan
t  "browser: approval survives the line (not scope)"  0 "approved"             in_dir "$QB" bash "$CHECK" approved
t  "browser: stamp carries the required browser"      0 '"name": "obscura"'    in_dir "$QB" bash "$CHECK" stamp
qe "browser: evidence without a browser fails"        1 "browser.walk is missing: the plan requires obscura" 'delete q.browser'
qe "browser: another browser fails"                   1 'browser.walk.name is "playwright"; the plan requires "obscura"' 'q.browser={walk:{name:"playwright",version:"1.50"}}'
qe "browser: missing version fails"                   1 "browser.walk.version is missing" 'q.browser={walk:{name:"obscura",version:""}}'
qe "browser: the named browser with a version passes" 0 "check evidence: clean" 'q.browser={walk:{name:"Obscura",version:"0.9.1"}}'
t  "browser: close gate applies it too"               1 "browser.walk is missing" sh -c "cd '$QB' && node -e 'const f=\"tasks/qa/phase-1.result.json\",fs=require(\"fs\"),q=JSON.parse(fs.readFileSync(f));delete q.browser;fs.writeFileSync(f,JSON.stringify(q))' && bash '$CHECK' close"
qbline "obscura, visual: playwright — fonts differ in obscura"
qe "browser: visual browser is required as well"      1 "browser.visual is missing: the plan requires playwright" 'q.browser={walk:{name:"obscura",version:"0.9.1"}}'
qe "browser: both recorded passes"                    0 "check evidence: clean" 'q.browser={walk:{name:"obscura",version:"0.9.1"},visual:{name:"playwright",version:"1.50"}}'
for bad in "" "visual: playwright" "obscura or chrome" "obscura, walk: chrome"; do qbline "x"; (cd "$QB" && sed -i.bak "s/^QA browser: x\$/QA browser: $bad/" tasks/plan.md && rm tasks/plan.md.bak)
  t "browser: unusable line fails the plan gate ('$bad')" 1 "QA browser:. line is not usable" in_dir "$QB" bash "$CHECK" plan; done
t  "browser: unusable line fails evidence too"        1 "line is not usable"   in_dir "$QB" bash "$CHECK" evidence
# the guard: dev-qa is held to the named browser tools
qg() { local a=""; [ "$1" = "-" ] || a="\"agent_type\":\"$1\","; (cd "$QB" && printf '{"hook_event_name":"PreToolUse",%s"tool_name":"%s","tool_input":{}}' "$a" "$2" | hook); }
qbline "obscura, visual: playwright"
out=$(qg dev-qa mcp__obscura__browser_navigate); t "guard: dev-qa walk browser call is allowed" 0 "^$" printf '%s\n' "$out"
out=$(qg dev-qa mcp__playwright__browser_navigate);   t "guard: dev-qa visual browser call is allowed" 0 "^$" printf '%s\n' "$out"
t "guard: dev-qa is refused another browser"          0 'deny.*QA browser is obscura / playwright' qg dev-qa mcp__Claude_Browser__navigate
t "guard: dev-qa is refused a chrome tool"            0 'permissionDecision":"deny"' qg dev-qa mcp__claude-in-chrome__computer
out=$(qg dev-qa mcp__github__get_commit);             t "guard: a tool that is not a browser is not touched" 0 "^$" printf '%s\n' "$out"
out=$(qg - mcp__Claude_Browser__navigate);            t "guard: the Lead may open another browser" 0 "^$" printf '%s\n' "$out"
qbline ""
out=$(qg dev-qa mcp__Claude_Browser__navigate);       t "guard: no line in the plan, no browser rule" 0 "^$" printf '%s\n' "$out"

echo "# workflows"
t "M8 workflows: every action is pinned to a commit" 1 "-" sh -c "grep -rhE 'uses: +[^ ./][^ ]*@' '$ROOT/.github/workflows' '$ROOT/dev-workflow/templates' | grep -vE '@[0-9a-f]{40}( |\$)'"
t "M8 workflows: pinned refs are 40-hex commits"     0 "^[1-9]" sh -c "grep -rhE 'uses: +actions/[a-z-]+@[0-9a-f]{40} ' '$ROOT/.github/workflows' '$ROOT/dev-workflow/templates' | wc -l | tr -d ' '"
t "M8 publish: runs the CI workflow first"           0 "needs: test"          cat "$ROOT/.github/workflows/publish.yml"
t "M8 publish: no floating npm version"              1 "-"                    grep -n "npm@latest" "$ROOT/.github/workflows/publish.yml"
t "M8 publish: id-token only on the publish job"     0 "^1$"                  sh -c "grep -c 'id-token: write' '$ROOT/.github/workflows/publish.yml'"
t "M8 ci: no write permission"                       1 "-"                    grep -nE '(contents|packages|actions|id-token): *write' "$ROOT/.github/workflows/ci.yml"

echo "# skill files"
t "lint: skills, agents, rules, links"        0 "0 problem"              node "$ROOT/tests/lint-skills.js"

echo; echo "$PASS passed, $FAIL failed, $XFAIL known defect(s)"; [ "$FAIL" -eq 0 ]
