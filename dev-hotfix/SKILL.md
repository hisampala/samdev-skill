---
name: dev-hotfix
description: Urgent production fix path — stabilise first, smallest safe change, one test, rollback ready, deploy only on the owner's word, follow-up logged. Use for "production พัง", "แก้ด่วน", "hotfix", outage, data being written wrong right now. Skip for defects that can wait for a normal slice (dev-workflow) or whose cause is unknown and not urgent (dev-debug).
---

# dev-hotfix — short path, same gates that matter

Skips the plan files and the multi-slice pipeline. Does **not** skip: issue log, a proving test, review of the diff, the owner's word before deploy. Project facts (deploy path, rollback, test wrapper) come from `CLAUDE.md` / `AGENTS.md`; the project wins.

## 0. Is it a hotfix?
All three, else use the normal path: production is affected now · users or data are harmed while it waits · the change is small (≤3 files, no schema redesign).

## 1. Stabilise before fixing
Fastest safe option first, and say which one was chosen:
1. Roll back to the last good release — when the bad change is known and the rollback undoes nothing users need.
2. Turn the feature off (flag, config, route).
3. Fix forward — only when 1 and 2 are not possible or lose data.
Each of these touches production → propose it, wait for the owner's explicit word, quote that word in the report.

## 2. Log
`ISS-n` in `tasks/issues.md`, severity Critical/High, with symptom, start time, blast radius (who, how many, which data). Check open issues for overlap first.

## 3. Cause
Enough to be sure the change removes it: exact error, the commit or data that introduced it, `path:line`. Cause still unknown after stabilising → switch to `dev-debug`; do not ship a guess.

## 4. Change
- Branch from the commit that is **deployed**, not from the tip of main, when main holds unreleased work.
- Smallest diff. No refactor, no dependency bump, no unrelated file.
- One test that fails before and passes after. Not possible in the time → a scripted check with raw output, and the missing test becomes a follow-up issue.
- Schema change in a hotfix: additive only (new nullable column, new index). Anything destructive waits for a planned slice.
- Wrong data already written → separate, reviewed data fix after the bleeding stops; back up the affected rows first.

## 5. Gates (all raw, none skipped)
Lint + typecheck/build on touched packages · the new test + touched tests · a second read of the diff (`dev-reviewer` if available, otherwise Lead re-reads it line by line against the cause) · security checklist when auth, tenant scope, money or secrets are touched.

## 6. Ship
- Commit `fix(<area>): … (ISS-n)` — only this fix's paths.
- State before asking: what goes out, how to verify it in production, the rollback command, and what the rollback **cannot** undo.
- Deploy, merge, push, tag: only on the owner's explicit word for this fix. An earlier "go" does not carry over.
- After deploy: run the verification on production, show the result, watch errors for the agreed window.

## 7. Close
- Mark `ISS-n` `fixed` with `Verified: <production check → result>`.
- Bring the fix back to main if it was made on a release branch.
- Log follow-ups as new `ISS-n`: missing tests, the proper fix if this one is a patch, the guard that would have caught it, data repair still open.
- One memory note when the trap is likely to recur.

## Report
```
Impact: <who / what / since when>
Stabilised by: rollback | flag off | fix forward — owner said "<words>"
Cause: <mechanism> at path:line
Fix: <files> · <sha> · ISS-n
Proof: <test> red → green · production check → <result>
Rollback: <command> · cannot undo: <…>
Follow-ups: ISS-n …
```

## Never
Deploy, roll back or edit production data without the owner's word for this incident · ship without a known cause · bundle other changes · destructive migration · skip the issue log because it is urgent · force-push or rewrite a shared branch · print secrets or customer data in the report.
