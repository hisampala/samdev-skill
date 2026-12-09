---
paths:
  - "cmd/**/*.go"             # adjust to the project's server dirs
  - "internal/**/*.go"
---

# API rules (Go)

- **Layout — one package per domain**: `internal/<context>/` holds handler, service, pure rules, store and tests together. Never split into global `handlers/` + `services/`. Shared code lives in a small named package, never `util` / `common`.
- **Surfaces**: separate router per audience (staff, public/customer, admin, internal), each with its own auth middleware. Public surfaces never trust client-sent identity — verify tokens server-side.
- **Authorization**: check permission codes, never role names. Tenant/org comes from the authenticated context, never from the request body.
- **Context**: `ctx context.Context` is the first parameter of every function that does IO; pass it to every DB and HTTP call; never store it in a struct. Tenant and actor travel in typed context keys set by middleware.
- **Validation**: decode into a request struct, reject unknown fields, validate before the service is called. The API contract (OpenAPI / proto / shared types) is the source of truth for clients.
- **Response envelope**: one shape for the whole API, built by helpers (`respond.OK` / `respond.Error`). Error `code` is technical; `message` is user-facing copy (ui-copy rule).
- **Errors**: wrap with `fmt.Errorf("…: %w", err)`; branch with `errors.Is` / `errors.As`, never string matching. Map domain errors to HTTP status in one place. Never `panic` for control flow; never return an internal error text to the client.
- **Audit**: every write endpoint records actor, action, target, before/after — in the same transaction.
- **Idempotency & races**: money, stock and sequence writes run in a transaction with row locks or advisory locks; double submit must not double-write.
- **Snapshots**: copy prices, rates, workflow definitions onto the record at creation; later master-data edits never rewrite history.
- **No hard-coded business constants**: names, categories, statuses, fees come from DB/config. Technical constants are fine.
- **Contract stubs**: `// CONTRACT-STUB(<slice>)` handlers return 501 and must be gone before commit.
