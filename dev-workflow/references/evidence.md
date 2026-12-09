# Structured evidence — QA and review results as JSON

Prose reports are read by people; these two files are read by `scripts/check.sh evidence` (and by `close`, and by CI). They let code decide PASS/FAIL instead of trusting a sentence. One pair per phase, updated slice by slice, committed with the slice they describe.

## tasks/qa/phase-N.result.json — written by QA

```json
{
  "phase": 3,
  "slices": [
    {
      "id": "3.1",
      "verdict": "pass",
      "acs": [
        { "id": "AC-1", "verdict": "pass", "proof": "e2e/notes/create.spec.ts", "evidence": "qa-captures/2026-01-12-create-note/" },
        { "id": "AC-2", "verdict": "not_walked", "reason": "needs a second tenant; traced by reviewer" }
      ]
    }
  ],
  "signals": [
    { "n": 1, "verdict": "pass", "proof": "walk create-note + spec" }
  ]
}
```

## tasks/qa/phase-N.review.json — written by Lead from the reviewer's `JSON` line, unchanged

```json
{
  "phase": 3,
  "slices": [
    { "id": "3.1", "verdict": "approve",
      "findings": [ { "severity": "Low", "summary": "helper name hides the unit", "at": "src/notes/format.ts:12", "issue": "ISS-41" } ] }
  ]
}
```

## What the gate checks

| Check | Fails when |
|---|---|
| Phase | `phase` differs from the plan's `# Plan Phase N` |
| Coverage | a slice of the plan has no entry in either file |
| QA verdict | a slice or signal is not `"pass"` |
| AC | verdict is not `pass` / `not_walked`; `pass` without `proof`; `not_walked` without `reason`; `evidence` path does not exist |
| Review verdict | a slice is not `"approve"` |
| Findings | no `severity` or `summary`; a Critical/High finding without an `ISS-n` id |

`check.sh close` warns when both files are absent; `check.sh close --require-evidence` fails. Use the strict form once a project has adopted the files.

## Rules
- The JSON says what happened. A FAIL stays `fail` until a rerun passes; then QA rewrites the entry. Nobody edits a verdict by hand to get past the gate.
- `not_walked` is honest and allowed for an AC; a **signal** has no such state — unproven means the phase is not done.
- `proof` names something a reader can run or open: a test path, a spec path, a walk name with its capture folder.
- Solo mode: Lead writes both files, and says in the report that builder and checker were the same session.
