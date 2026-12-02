# Issue log — write first, check before every task

`tasks/issues.md` (in git). Applies to Lead, every agent, and direct one-file fixes.

## 1. Write first
Defect that needs fixing (bug, red test, wrong data, trap, review finding not fixed now) → log it **before anything else**, even when fixing right away.

```md
### ISS-<n> · <title> · <Critical|High|Medium|Low> · open
- Found: <YYYY-MM-DD> · <who> · <slice/task>
- Where: `path:line` <symbol> · area: <module/table/route/screen>
- Symptom: <exact error line>
- Cause: <mechanism | unknown>
- Touches: <files, tables, routes, shared helpers the fix changes>
- Fix plan: <one line>
```

- Writers: **Lead and QA only** (next free number, never renumber). Everyone else puts the same block in their report under `NEW ISSUE`; Lead writes it.
- Same defect already open → add a line under it. No secrets or customer data.

## 2. Check before every task
Before a slice, a dispatch, or a direct fix: `rg -n "· open$" tasks/issues.md`, compare each `Where`/`Touches`/area with what the task touches (incl. shared helpers, barrels, migrations), then write one line in the plan/brief/report:
- `Issues: checked, no overlap`
- Overlap that can break the task or make it build on wrong behaviour → **fix the issue first** (own commit or a slice ordered before). Never start on top of it.
- `Issues: ISS-n overlaps, safe because <reason>`

## 3. Close
Fix commit message carries `ISS-n` (sha via `git log --grep ISS-n`). After verification change `open` → `fixed` and add `- Verified: <command/walk → result>`. Wrong entry → `invalid <reason>`. Never delete; archive fixed entries with the phase.
