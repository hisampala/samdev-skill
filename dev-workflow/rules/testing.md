---
paths:
  - "**/*.test.ts"
  - "**/*.test.tsx"
  - "**/*.spec.ts"
  - "**/vitest.config.ts"
  - "**/migrations/**/*.sql"
---

# Testing rules

- **One runner wrapper**: run tests through the project's wrapper (turbo task / script with a lock), never bare `vitest`/`jest`. One DB test run per machine at a time.
- **Commands**: focused `test:touched [<ref>]` (touched + direct dependents) · single file `test:file -- <file>` · full / fresh-DB only nightly or on owner's request.
- **Isolation**: integration tests use the test DB, never dev. Each test file seeds its own data in `beforeAll` with unique codes (`Date.now()`); never rely on shared seed. Tests that scan the whole DB (sweeps, totals) go in the isolated/serial list.
- **Speed**: reuse a fixed precomputed password hash unless the test is about passwords.
- **What to test** (lean, ~8–10 per slice max): money rounding/totals, races/double submit, tenant isolation, direct-API permission, append-only/audit rows, encryption/reveal, migrations, regressions. Not layout, classes, props or what typecheck proves.
- **Per AC**: success + key errors (400 with fields, 403, 404 cross-tenant, 409 conflict).
- **Never mask red**: no raised timeouts, retries, `.skip`, `as any`, weakened assertions. `Test timed out` under machine load = contention → rerun file alone, report load.
- **Docs**: each added/changed/removed test updates its scenario doc in the same commit (project docs-freshness rule).
