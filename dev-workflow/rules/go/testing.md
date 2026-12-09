---
paths:
  - "**/*_test.go"
  - "migrations/**/*.sql"
---

# Testing rules (Go)

- **One runner wrapper**: run tests through the project's target (`make test…`), never ad-hoc flags that skip setup. One DB test run per machine at a time.
- **Commands**: focused `go test ./internal/<pkg>/...` for touched packages + direct dependents · single test `-run '^TestName$'` · full / fresh-DB only nightly or on owner's request. Use `-race` for anything concurrent; `-count=1` when a cached result would hide a DB change.
- **Shape**: table-driven tests with `t.Run`; helpers call `t.Helper()`; clean up with `t.Cleanup`.
- **Isolation**: integration tests use the test DB, never dev. Each test seeds its own rows with unique codes; never rely on shared seed. `t.Parallel()` only when the test owns all its data.
- **What to test** (lean, ~8–10 per slice max): money rounding/totals, races/double submit, tenant isolation (incl. RLS with the non-bypass role), direct-API permission, append-only/audit rows, encryption/reveal, migrations, regressions. Not what the compiler proves.
- **Per AC**: success + key errors (400 with fields, 403, 404 cross-tenant, 409 conflict).
- **Never mask red**: no raised timeouts, retries, `t.Skip`, weakened assertions. A flaky test under load = contention → rerun the package alone, report load.
- **Docs**: each added/changed/removed test updates its scenario doc in the same commit.
