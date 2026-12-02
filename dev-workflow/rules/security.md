---
paths:                      # adjust: server, auth, uploads, public endpoints
  - "apps/api/**/*"
  - "src/server/**/*"
  - "packages/{auth,security}/**/*"
  - "**/*upload*"
---

# Security baseline

- **Secrets**: never commit, print, echo or pass on argv. Read from env/secret manager. Never `cat .env` to inspect; check presence only. `.env.example` lists names, never values.
- **AuthN/AuthZ**: every non-public route behind auth middleware + permission code check server-side. Never trust client-sent user/tenant IDs.
- **Tenant isolation**: every query scoped by tenant/org/branch from session. Cross-tenant access returns 404, not 403.
- **Input**: validate all input with shared schemas; parameterised queries only; escape output; sanitise uploads (type, size, re-encode images, private storage).
- **Sensitive data (PII, health, payment)**: encrypt at rest, blind index for lookup, mask in lists, reveal flow = permission + rate limit + audit before decrypt, `Cache-Control: no-store`, never in logs or URLs.
- **Public endpoints**: rate limit, bot/throttle by IP hash, verify third-party tokens with the provider, consent captured with version.
- **Audit**: append-only, written in the same transaction as the change.
- **Dependencies**: no new package without a reason in the slice plan; prefer maintained, pinned versions.
- **Docs/changelog**: never write exploit details, internal hosts/IPs, keys, or real customer data.
- Slices touching any of the above are flagged `security` → reviewer runs the full checklist.
