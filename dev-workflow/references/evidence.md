# Structured evidence — QA and review results as JSON (schema 2)

Prose reports are read by people; these two files are read by `scripts/check.sh evidence` (and by `close`, and by CI). Code decides PASS/FAIL from them. One pair per phase, committed with the phase.

Start from the skeleton, never from memory: `scripts/check.sh stamp` prints the phase's slice ids, AC ids, signal count, the plan hash and the file hashes. Fill in verdicts and runs, keep the ids and hashes as printed.

## tasks/qa/phase-N.result.json — written by QA

```json
{
  "schema": 2,
  "phase": "3",
  "plan_sha256": "<from stamp>",
  "files_sha256": "<from stamp: all files of the phase, taken when the signals were checked>",
  "browser": { "walk": { "name": "obscura", "version": "<as the browser reported>" } },
  "slices": [
    {
      "id": "3.1",
      "verdict": "pass",
      "files_sha256": "<from stamp: this slice's files, taken when it was tested>",
      "acs": [
        { "id": "AC-1", "verdict": "pass",
          "runs": [ { "cmd": "npx playwright test e2e/notes/create.spec.ts", "exit": 0, "at": "2026-01-12T09:41:07Z" } ],
          "evidence": ["qa-captures/2026-01-12-create-note/summary.md"] },
        { "id": "AC-2", "verdict": "not_tested", "reason": "needs a second tenant" }
      ]
    }
  ],
  "signals": [
    { "n": 1, "verdict": "pass", "runs": [ { "cmd": "browser walk: create-note", "exit": 0, "at": "2026-01-12T09:55:00Z" } ] }
  ]
}
```

AC verdicts: `pass` · `fail` · `blocked` (could not be run: say why) · `not_tested` (not attempted: say why). Slice verdicts: `pass` · `fail` · `blocked`. The file may hold any of them while work is in progress; **the gate passes only when every AC, slice and signal is `pass`**.

A `run` is one real execution: the exact command (or the named walk), its exit code, and the time it finished, copied from the terminal. Rerun after a fix → append a run; the last run decides.

## tasks/qa/phase-N.review.json — written by Lead from the reviewer's `JSON` line

```json
{
  "schema": 2,
  "phase": "3",
  "plan_sha256": "<from stamp>",
  "slices": [
    { "id": "3.1", "verdict": "approve", "files_sha256": "<from stamp, at review time>",
      "findings": [ { "severity": "High", "summary": "owner check missing on update", "at": "src/notes/update.ts:31", "issue": "ISS-41" } ] }
  ]
}
```

## What the gate checks

| Check | Fails when |
|---|---|
| Form | not valid JSON, not an object, `schema` is not `2`, the gate script itself errors |
| Phase and plan | `phase` differs from the plan; `plan_sha256` differs from the current Goal block and slice blocks (**stale**) |
| Coverage | a slice, AC or signal of the plan has no entry; an id is listed twice; an id is not in the plan |
| Currency | a slice's `files_sha256` differs from its files on disk; the phase `files_sha256` differs (**stale**: test again, stamp again) |
| Verdicts | any AC, slice or signal is not `pass`; an unknown verdict word |
| Runs | a `pass` with no run, a run without `cmd`, integer `exit` or a valid `at`, a last run that did not exit `0` |
| Evidence files | a listed path does not exist, uses `..`, is absolute, or resolves outside the project |
| Review | a slice is not `approve`; a finding lacks a valid `severity` or a `summary` |
| Critical/High findings | no `ISS-n`; the id is not in `tasks/issues.md`; its status is not `fixed` (or `invalid`); `fixed` without a `- Verified:` line |

`check.sh close` fails when the two files are absent.

## Rules
- The JSON says what happened. A FAIL stays `fail` until a rerun passes; then QA appends the run and changes the verdict. Nobody edits a verdict, a hash or a run by hand to get past the gate.
- Hashes cover the files the slice lists (`Files` and `Generated`). Code changed after QA makes the entry stale on purpose.
- Solo mode: Lead writes both files, and says in the report that builder and checker were the same session.

## What this does not prove
The gate checks that the record is complete, consistent with the plan and taken against the code that is on disk. It cannot see whether a command was really run or whether a `browser walk` happened: an agent can still write a false record. CI rerunning the same commands, and the reviewer reading the diff, are the checks on that.

## Browser named by the plan

When the plan has a line `QA browser: <name>` (optionally `, visual: <name>`), the QA result must carry `browser.walk` (and `browser.visual`) with that `name` and a non-empty `version`. `stamp` prints the fields with the names filled in. A plan without the line has no such check. A name is a word from the browser tool's own name (`obscura` for `mcp__obscura__…`, `playwright` for `mcp__playwright__…`), which is also how the role guard recognises the tool. The field is written by the agent: the gate proves it was recorded, not that it is true.
