---
paths:
  - "src/**/*.cs"             # adjust to the project's server dirs
  - "**/Program.cs"
---

# API rules (C# 9 and later, ASP.NET Core)

- **Layout — one folder per feature**: `Features/<Context>/` holds endpoint, request/response types, service, pure rules and store together. Never split into global `Controllers/` + `Services/` + `Models/`. Shared code lives in a small named namespace, never `Utils` / `Common` / `Helpers`.
- **Surfaces**: one route group (or controller area) per audience (staff, public/customer, admin, internal), each with its own authorization policy. Public surfaces never trust client-sent identity.
- **Authorization**: policies check permission codes, never role names. Every endpoint states its policy; `[AllowAnonymous]` needs a comment that says why. Tenant/org comes from the authenticated principal, never from the request body.
- **Async**: every IO method is `async`, returns `Task` / `ValueTask`, and takes `CancellationToken` as its last parameter; pass the token to every DB and HTTP call. Never `.Result`, `.Wait()` or `GetAwaiter().GetResult()`. `async void` only for event handlers.
- **Contracts**: request and response types are `record`s or classes with `init` setters, separate from EF entities. Never bind or return an entity. Mark what the client must send (`required` from C# 11, or a validator) so a missing field is a 400, not a `default`.
- **Validation**: validate before the service is called; return RFC 7807 `ProblemDetails` with field errors. The API contract (OpenAPI) is the source of truth for clients.
- **Response shape**: one shape for the whole API, built in one place (`TypedResults` + a shared error writer). Error `code` is technical; `message` is user-facing copy (ui-copy rule).
- **Errors**: domain failures are typed (result type or domain exception) and map to HTTP status in one place (`IExceptionHandler` / middleware). Never `catch (Exception)` and continue; never return `ex.Message` or a stack trace to the client. Rethrow with `throw;`, not `throw ex;`.
- **Dependencies**: constructor injection only; no service locator, no `static` mutable state. A singleton never holds a scoped service (`DbContext`). `HttpClient` comes from `IHttpClientFactory`.
- **Configuration**: bind to an options class, validate at startup (`ValidateOnStart`). Secrets come from the environment or a secret store, never `appsettings.json` in git.
- **Logging**: `ILogger` with message templates (`"Order {OrderId} paid"`), never string interpolation. No personal data, tokens or full request bodies in logs.
- **Audit**: every write endpoint records actor, action, target, before/after — in the same transaction.
- **Idempotency & races**: money, stock and sequence writes run in a transaction with a concurrency token or row lock; double submit must not double-write.
- **Snapshots**: copy prices, rates, workflow definitions onto the record at creation; later master-data edits never rewrite history.
- **No hard-coded business constants**: names, categories, statuses, fees come from DB/config. Technical constants are fine.
- **Contract stubs**: `// CONTRACT-STUB(<slice>)` endpoints return 501 and must be gone before commit.
