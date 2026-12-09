---
paths:
  - "migrations/**/*"         # adjust: db/, sql/, internal/**/queries
  - "**/*.sql"
  - "sqlc.yaml"
---

# Database rules (Go + SQL)

- `snake_case` columns, UUID primary keys, `created_at/by`, `updated_at/by` on business tables.
- **Queries**: written in SQL files and generated into typed Go (sqlc or equivalent). Never edit generated code; regenerate and commit it with the query. No string-built SQL; parameters only.
- **Tenant isolation**: every tenant table carries the tenant key. Where the project uses row-level security, set the tenant in the transaction (`SET LOCAL`) and connect with a role that cannot bypass RLS; a new table without a policy is a defect.
- **Transactions**: one helper owns begin/commit/rollback; `defer` the rollback. Never hold a transaction across a network call.
- **Business time ≠ row time**: store the business event time in its own column; never reuse `created_at` for business-date logic.
- **Soft delete** for business rows (`archived_at` / `archived_by`) with the filter in every read query. Hard delete only for pure mapping rows, with a comment stating why.
- **Append-only**: ledgers, audit, consent, access logs — no UPDATE/DELETE. Fix with compensating rows.
- **Money**: integer minor units or `numeric` with fixed scale; never `float64`. Rounding at defined points only.
- **Migrations**: forward-only, numbered, one at a time (shared sequence). Each runs in a transaction unless it cannot (`CREATE INDEX CONCURRENTLY`). Destructive changes use expand → migrate data → contract across releases.
- Index every foreign key and every column used in tenant scoping or frequent filters.
- Tests never touch the dev DB; use a dedicated or throwaway test database.
