---
paths:
  - "e2e/**"
  - "qa-captures/**"
---

# Browser QA & evidence (`qa-captures/`)

## Browser runtime
- **The plan names it → use only that.** A line `QA browser: <name>` above the Goal (optionally `, visual: <name>`) is binding: walk behaviour in the first, check signals about how a screen looks in the `visual` one. Record both in the QA result as `browser.walk` / `browser.visual` with the version the browser reported; the `evidence` gate fails without them. Named browser not available → stop and report; never walk in another one and record the named one.
- An engine that is not Chromium, WebKit or Gecko (Obscura, any headless renderer of its own) can lay out and draw differently from what users see. Use it for behaviour walks; a signal about layout, fonts or visual state needs a `visual` browser on a real engine, or it goes under `Not walked`.
- Use the browser tool the project names (Playwright MCP in Docker, a built-in browser, …). None named → use whatever browser tool the session has and say which. No browser tool at all → never fake a walk: verify over HTTP, mark each browser item `NOT WALKED`.
- One browser session at a time. **Stop it — and any dev server you started — right after the walk**; confirm the port is free. Docker Playwright:
  ```bash
  docker ps --filter ancestor=mcr.microsoft.com/playwright/mcp -q | xargs -r docker stop
  ```
- Walk only on a clean tree; never during typecheck, build or DB tests.
- Batch steps with run-code/evaluate tools; save screenshots to disk, not inline.

## States a normal walk cannot reach
Error and pending states must be forced, not skipped:
- **Load error** → intercept the request and fail it (Playwright `route.abort()` / a 500 fulfil), or block the URL, then reload. Stopping the server only works when the page itself is served elsewhere.
- **Pending / disabled-while-saving** → delay the response (route handler with a wait, or network throttling) and assert the state during the delay.
- **Empty** → fresh data set or a filter that matches nothing.
Could not force it → list it under `Not walked` with the reason. Never mark it passed from reading code; that is the reviewer's job.

## Evidence per campaign
Folder `qa-captures/<YYYY-MM-DD>-<topic>/` (gitignored):
1. Screenshots named by step + tenant/role: `01-<tenant>-login-<role>.png`, `02-…`.
2. `README.md`: date, environment, table of each image (screen, account/role, result), image links.
3. Issues found → logged in `tasks/issues.md` (issue-log rule); README lists their `ISS-n` + screenshot names. No separate issue file.

## Archive (mandatory at campaign close and after each re-test)
Because `qa-captures/` is not in git:
1. Local index `qa-captures/README.md` — campaign row (date, folder, env, scope, **image count counted from disk**, issue IDs, result) + issue rows + totals.
2. Permanent record in git `docs/test/qa-captures-archive.md` (or the project's equivalent; project has none → say so in the reply and skip) — same rows, readable without images (cause, files fixed, re-test result).
3. Re-test passed → mark the `ISS-n` `fixed` in `tasks/issues.md` and add the re-test table (account, check, result, image) to the campaign README.

Never end a campaign with the index out of sync with the folders.
