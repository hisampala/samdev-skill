---
paths:
  - "apps/api/**/*.ts"        # adjust to project's server dirs
  - "src/server/**/*.ts"
---

# API rules

- **Layout — one folder per domain**: `modules/<context>/` holds route, service, pure rules, helpers, tests together. Never split into global `routes/` + `services/`. `core/` = shared across contexts; `middleware/` = cross-cutting gates.
- **Surfaces**: separate app/router per audience (staff, public/customer, vendor/admin, internal). Each surface has its own auth middleware; public surfaces never trust client-sent identity — verify tokens server-side.
- **Authorization**: check permission codes, never role names. Scope every query by tenant/org/branch from the session, never from the request body.
- **Validation**: validate body, query and params with the shared schema package (Zod or equivalent). Schemas live in the shared package so client and server share types.
- **Response envelope**: one shape for the whole API, e.g. `{ data, meta }` / `{ error: { code, message, fields? } }`, built through helpers (`ok()` / `err()`). Error `code` is technical; `message` is user-facing copy (see ui-copy rule).
- **Audit**: every write endpoint records actor, action, target, before/after metadata.
- **Sensitive data**: use the project's security package for encrypt / mask / reveal. Reveal = permission + rate limit → write audit **before** decrypting. Lists return masked values with `Cache-Control: no-store`. Never log plaintext.
- **Idempotency & races**: money, stock and sequence writes run in a transaction with row locks or advisory locks; double submit must not double-write.
- **Snapshots**: copy prices, rates, workflow definitions onto the record at creation; later master-data edits never rewrite history.
- **No hard-coded business constants**: names, categories, statuses, fees, workflows come from DB/config. `if (item.name === "X")` is forbidden. Technical constants (HTTP codes, permission codes, state-machine codes, crypto params) are fine.
- **Contract stubs**: `// CONTRACT-STUB(<slice>)` routes return 501 and must be gone before commit.
