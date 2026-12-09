---
name: dev-debug
description: Root-cause debugging for a defect whose cause is not known yet — reproduce, prove with a red test, find the mechanism, log it, fix, verify. Use for "บั๊กนี้เกิดจากอะไร", "หาสาเหตุ", failing or flaky tests, wrong data, "works locally but not on server". Skip when the cause and the one-line fix are already known (fix directly) and for new features (dev-workflow).
---

# dev-debug — cause first, fix second

One rule: **no fix before the cause is proven.** A change that makes the symptom disappear without a known mechanism is not a fix. Project facts (commands, test wrapper, issue log path) come from `CLAUDE.md` / `AGENTS.md`; the project wins.

## 1. Log and check
- Open an `ISS-n` in `tasks/issues.md` now with `Cause: unknown` (format: dev-workflow `rules/issue-log.md`). No issue log in the project → keep the same block in the report.
- `rg -n "· open$" tasks/issues.md` — an open issue with the same area may be the same defect; add to it instead of opening a new one.

## 2. Reproduce
- Get the exact symptom: error line, input, account/tenant, environment, time. Read gates raw — never judge a failure through a summariser.
- Reproduce with the smallest command. Cannot reproduce → say so and gather evidence (logs, data, `git log` of the area); do not guess a fix.
- Flaky → run it 10×, alone and under load, and record the failure rate. Timing out only under load is contention, not a bug in the code.

## 3. Narrow
- What changed: `git log -p --since=<last good>` on the files in the stack trace; `git bisect` when a good commit is known.
- Halve the path: confirm the value at the boundary (request → handler → service → query → row), one probe at a time. Prefer a read (query, log line already there, debugger) over adding code.
- Broad "where is this handled" questions → dispatch `dev-search` (dev-workflow) and keep only its pointers.
- Write each hypothesis and its test before running it: `H1: <mechanism> — if true, <observation>`. A refuted hypothesis is recorded, not deleted.
- Three refuted hypotheses → stop and re-read the evidence from the start; the assumption shared by all three is the suspect.

## 4. Prove
- Write the failing test that reproduces the defect at the lowest layer that shows it. It must fail **for the stated reason** — read the message.
- No automated test possible (infra, third party, data-only) → a scripted, repeatable check with its raw output.
- Update the issue: `Cause: <mechanism>`, `Where: path:line`, `Touches: …`, `Fix plan: …`.

## 5. Fix
- Smallest change that removes the cause. No refactor, no nearby clean-up in the same commit.
- Same mistake elsewhere? `rg` the pattern; other hits go in the issue under `Touches` or as new `ISS-n` — do not silently widen the fix.
- Wrong data already written → a separate, reviewed data fix; say what cannot be repaired.
- Fix needs ≥2 files across layers or changes behaviour users see → it is a slice: hand to `dev-workflow` (plan + go).

## 6. Verify and close
- The new test is green, touched tests green, lint + typecheck/build green — show raw results.
- Flaky defect → the same 10× run, failure rate 0.
- Commit names `ISS-n`: code + test (+ memory note when the trap is likely to recur). Mark the issue `fixed` with `Verified: <command → result>`. Never push or deploy without the user's word.

## Report
```
Symptom: <exact line>
Cause: <mechanism> at path:line   (or: NOT FOUND — evidence so far, next probe)
Refuted: H1 … · H2 …
Fix: <files> · ISS-n
Proof: <test name> red before / green after · <commands + raw result>
Not covered: <env, data already written, similar code not changed> | none
```

## Never
Fix before the cause is proven · raise a timeout, add a retry, `.skip`, or loosen an assertion to get green · change several things at once · leave debug prints or probes in the commit · claim "fixed" without the red-then-green proof · fix on top of an overlapping open issue.
