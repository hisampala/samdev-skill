---
paths:
  - "e2e/**"
  - "qa-captures/**"
---

# Browser QA & evidence (`qa-captures/`)

## Browser runtime
- Run Playwright MCP / browser automation in a controlled environment (e.g. Docker image `mcr.microsoft.com/playwright/mcp`).
- One browser container at a time. **Stop it right after the walk** — never leave one running:
  ```bash
  docker ps --filter ancestor=mcr.microsoft.com/playwright/mcp -q | xargs -r docker stop
  ```
- Walk only on a clean tree; never during typecheck, build or DB tests.
- Batch steps with run-code/evaluate tools; save screenshots to disk, not inline.

## Evidence per campaign
Folder `qa-captures/<YYYY-MM-DD>-<topic>/` (gitignored):
1. Screenshots named by step + tenant/role: `01-<tenant>-login-<role>.png`, `02-…`.
2. `README.md`: date, environment, table of each image (screen, account/role, result), image links.
3. Issues found → logged in `tasks/issues.md` (issue-log rule); README lists their `ISS-n` + screenshot names. No separate issue file.

## Archive (mandatory at campaign close and after each re-test)
Because `qa-captures/` is not in git:
1. Local index `qa-captures/README.md` — campaign row (date, folder, env, scope, **image count counted from disk**, issue IDs, result) + issue rows + totals.
2. Permanent record in git `docs/test/qa-captures-archive.md` — same rows, readable without images (cause, files fixed, re-test result).
3. Re-test passed → mark the `ISS-n` `fixed` in `tasks/issues.md` and add the re-test table (account, check, result, image) to the campaign README.

Never end a campaign with the index out of sync with the folders.
