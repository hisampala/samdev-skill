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

echo "# structured evidence"
E="$TMP/ev"; plan "$E"
good_q='{"phase":1,"slices":[{"id":"1.0","verdict":"pass","acs":[{"id":"AC-1","verdict":"pass","proof":"test a"}]},{"id":"1.1","verdict":"pass","acs":[{"id":"AC-1","verdict":"pass","proof":"walk b"}]}],"signals":[{"n":1,"verdict":"pass","proof":"walk"},{"n":2,"verdict":"pass","proof":"walk"}]}'
good_r='{"phase":1,"slices":[{"id":"1.0","verdict":"approve","findings":[]},{"id":"1.1","verdict":"approve","findings":[{"severity":"Low","summary":"naming"}]}]}'
t "evidence: missing files fail"              1 "no structured evidence" in_dir "$E" bash "$CHECK" evidence
t "close: missing evidence only warns"        0 "WARN  no structured evidence" in_dir "$E" bash "$CHECK" close
t "close --require-evidence fails"            1 "no structured evidence" in_dir "$E" bash "$CHECK" close --require-evidence
echo "$good_q" > "$E/tasks/qa/phase-1.result.json"; echo "$good_r" > "$E/tasks/qa/phase-1.review.json"
t "evidence: complete and passing"            0 "check evidence: clean"  in_dir "$E" bash "$CHECK" evidence
t "close: passes with good evidence"          0 "check close: clean"     in_dir "$E" bash "$CHECK" close --require-evidence
echo "${good_q/\"id\":\"1.1\",\"verdict\":\"pass\"/\"id\":\"1.1\",\"verdict\":\"fail\"}" > "$E/tasks/qa/phase-1.result.json"
t "evidence: QA fail verdict blocks close"    1 'slice 1.1 verdict is "fail"' in_dir "$E" bash "$CHECK" close
echo "${good_q/walk b/}" > "$E/tasks/qa/phase-1.result.json"
t "evidence: pass without proof fails"        1 "has no proof"           in_dir "$E" bash "$CHECK" evidence
echo '{"phase":1,"slices":[{"id":"1.0","verdict":"pass","acs":[{"id":"AC-1","verdict":"pass","proof":"t"}]}],"signals":[{"n":1,"verdict":"pass","proof":"w"}]}' > "$E/tasks/qa/phase-1.result.json"
t "evidence: slice missing from QA fails"     1 "no result for slice 1.1" in_dir "$E" bash "$CHECK" evidence
echo "$good_q" > "$E/tasks/qa/phase-1.result.json"
echo '{"phase":1,"slices":[{"id":"1.0","verdict":"changes","findings":[{"severity":"High","summary":"x"}]},{"id":"1.1","verdict":"approve"}]}' > "$E/tasks/qa/phase-1.review.json"
t "evidence: review changes blocks"           1 'verdict is "changes"'   in_dir "$E" bash "$CHECK" evidence
t "evidence: High finding needs ISS id"       1 "has no ISS-n id"        in_dir "$E" bash "$CHECK" evidence
echo '{not json' > "$E/tasks/qa/phase-1.review.json"
t "evidence: broken JSON fails"               1 "not valid JSON"         in_dir "$E" bash "$CHECK" evidence
echo "${good_r/\"phase\":1/\"phase\":2}" > "$E/tasks/qa/phase-1.review.json"
t "evidence: wrong phase number fails"        1 "phase is 2"             in_dir "$E" bash "$CHECK" evidence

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

echo "# regressions from docs/audit.md"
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
v1r='{"phase":1,"slices":[{"id":"1.0","verdict":"approve","findings":[]},{"id":"1.1","verdict":"approve","findings":[]}]}'
ac='{"id":"AC-1","verdict":"pass","proof":"x"}'; sg='"signals":[{"n":1,"verdict":"pass","proof":"x"},{"n":2,"verdict":"pass","proof":"x"}]'
echo "$v1r" > "$V/tasks/qa/phase-1.review.json"
echo '{"phase":1,"slices":[null],"signals":[]}' > "$V/tasks/qa/phase-1.result.json"
x "C1 evidence: validator crash is a failure"        1 "-"  in_dir "$V" bash "$CHECK" evidence
echo '{"phase":1,"slices":[{"id":"1.0","verdict":"pass","acs":['"$ac"']},{"id":"1.1","verdict":"pass","acs":['"$ac"']}],"signals":[{"n":1,"verdict":"pass","proof":"x"}]}' > "$V/tasks/qa/phase-1.result.json"
x "C2 evidence: 1 of 3 ACs and 1 of 2 signals fails" 1 "-"  in_dir "$V" bash "$CHECK" evidence
echo '{"phase":1,"slices":[{"id":"1.0","verdict":"fail","acs":['"$ac"']},{"id":"1.0","verdict":"pass","acs":['"$ac"']},{"id":"1.1","verdict":"pass","acs":['"$ac"']}],'"$sg"'}' > "$V/tasks/qa/phase-1.result.json"
x "C2 evidence: duplicate slice id fails"            1 "-"  in_dir "$V" bash "$CHECK" evidence
nw='{"id":"AC-1","verdict":"not_walked","reason":"later"}'
echo '{"phase":1,"slices":[{"id":"1.0","verdict":"pass","acs":['"$nw"']},{"id":"1.1","verdict":"pass","acs":['"$nw"']}],'"$sg"'}' > "$V/tasks/qa/phase-1.result.json"
x "H2 evidence: slice with no AC walked fails"       1 "-"  in_dir "$V" bash "$CHECK" evidence
echo '{"phase":1,"slices":[{"id":"1.0","verdict":"pass","acs":['"$ac"']},{"id":"1.1","verdict":"pass","acs":['"$ac"']}],'"$sg"'}' > "$V/tasks/qa/phase-1.result.json"
x "H1 evidence: proof text without a run fails"      1 "-"  in_dir "$V" bash "$CHECK" evidence
echo '{"phase":1,"slices":[{"id":"1.0","verdict":"approve","findings":[{"severity":"High","summary":"auth bypass","issue":"ISS-999"}]},{"id":"1.1","verdict":"approve","findings":[]}]}' > "$V/tasks/qa/phase-1.review.json"
x "H3 evidence: High finding unknown to issue log"   1 "-"  in_dir "$V" bash "$CHECK" evidence
echo "$v1r" > "$V/tasks/qa/phase-1.review.json"; echo changed >> "$V/src/a.js"
x "H4 evidence: code changed after QA is stale"      1 "-"  in_dir "$V" bash "$CHECK" evidence
x "H5 close: evidence not validated is a failure"    1 "-"  in_dir "$V" env PATH=/usr/bin:/bin bash "$CHECK" close
(cd "$V" && git checkout -q -- src/a.js && rm -f tasks/qa/*.json)
echo hack >> "$V/tasks/plan.md"
x "H6 scope: dev agent edited the plan"              1 "protected file changed: tasks/plan.md" in_dir "$V" bash "$CHECK" scope 1.0
(cd "$V" && git checkout -q -- tasks/plan.md); mkdir -p "$V/tasks/qa"; echo '{}' > "$V/tasks/qa/phase-1.result.json"
x "H6 scope: dev agent wrote a QA result"            1 "protected file changed: tasks/qa/" in_dir "$V" bash "$CHECK" scope 1.0
rm -f "$V/tasks/qa/phase-1.result.json"; echo o > "$V/other.txt"
x "H7 scope: --allow '*' is refused"                 2 "matches every file" in_dir "$V" bash "$CHECK" scope 1.0 --allow '*'
rm -f "$V/other.txt"; echo z > "$V/src/sub/deep/z.js"
x "H8 scope: * does not cross a directory"           1 "outside slice 1.0: src/sub/deep/z.js" in_dir "$V" bash "$CHECK" scope 1.0
rm -f "$V/src/sub/deep/z.js"; echo s > "$V/src/sub/sp ace.js"
t "M3 scope: file name with a space matches"         0 "1 changed file"   in_dir "$V" bash "$CHECK" scope 1.0
x "scope: unknown --base is a failure"               1 "git diff against" in_dir "$V" bash "$CHECK" scope 1.0 --base no-such-ref
rm -f "$V/src/sub/sp ace.js"
pl() { sed "$1" "$V/tasks/plan.md" > "$V/p2.md"; }
pl 's#`src/ui.js`#`src/{a,ui}.js`#; s#Deps:\*\* 1.0#Deps:** —#'
x "H9 plan: brace entry overlaps an exact file"      1 "two slices"       in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#`src/ui.js`#`src/`#; s#Deps:\*\* 1.0#Deps:** —#'
x "H9 plan: directory overlaps a file inside it"     1 "two slices"       in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#Deps:\*\* 1.0#Deps:** 1.1#'
x "H10 plan: slice depends on itself"                1 "depends on itself" in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#Deps:\*\* 1.0#Deps:** 1.7#'
x "H10 plan: dependency on a missing slice"          1 "not in the plan"  in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#Deps:\*\* —#Deps:** 1.1#'
x "H10 plan: dependency cycle"                       1 "dependency cycle" in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#^\#\#\# 1.1 #\#\#\# 1.0 #'
x "H10 plan: duplicate slice id"                     1 "more than once"   in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#`src/a.js`#`../outside.js`#'
x "M1 plan: path traversal in Files"                 1 "path traversal"   in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#`src/a.js`#`/etc/passwd`#'
x "M1 plan: absolute path in Files"                  1 "absolute path"    in_dir "$V" bash "$CHECK" plan --plan p2.md
pl 's#`src/a.js`#`src/{a,b.js`#'
x "M1 plan: unbalanced brace in Files"               1 "unbalanced"       in_dir "$V" bash "$CHECK" plan --plan p2.md
K="$TMP/lnk"; mkdir -p "$K/proj" "$K/out"; ln -s "$K/out" "$K/proj/.claude"
node "$CLI" "$K/proj" --stack none >/dev/null 2>&1
x "C3 install: nothing written through a linked parent" 0 "^0$"           sh -c "find '$K/out' -type f | wc -l | tr -d ' '"
K2="$TMP/lnk2"; mkdir -p "$K2/proj/.agents" "$K2/out/dev-workflow"; echo precious > "$K2/out/dev-workflow/keep.txt"; ln -s "$K2/out" "$K2/proj/.agents/plugins"
bash "$ROOT/dev-workflow/scripts/install.sh" "$K2/proj" --agy --force >/dev/null 2>&1
x "C4 install: --agy --force deletes nothing outside"  0 "^precious$"      cat "$K2/out/dev-workflow/keep.txt"

echo "# runtime"
t "node: package requires Node 22+"           0 ">=22"                   node -p "require('$ROOT/package.json').engines.node"
t "node: CLI refuses an older runtime"        1 "needs Node.js 22"       env SAMDEV_FAKE_NODE=18.19.0 node "$CLI" -v

echo "# skill files"
t "lint: skills, agents, rules, links"        0 "0 problem"              node "$ROOT/tests/lint-skills.js"

echo; echo "$PASS passed, $FAIL failed, $XFAIL known defect(s)"; [ "$FAIL" -eq 0 ]
