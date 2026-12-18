---
paths:
  - "**/*Tests/**/*.cs"       # adjust: tests/, *.Tests, *.IntegrationTests
  - "**/*Tests.cs"
  - "**/Migrations/**/*"
---

# Testing rules (C# 9 and later)

- **One runner wrapper**: run tests through the project's target (`make test…`, a script), never ad-hoc flags that skip setup. One DB test run per machine at a time.
- **Commands**: focused `dotnet test <TestProject>` for touched projects + direct dependents · single test `--filter "FullyQualifiedName~ClassName.MethodName"` · full / fresh-DB only nightly or on owner's request. `--no-build` only right after a build of the same commit.
- **Shape**: one behaviour per test, name says the case and the result. Many inputs for one rule = one data-driven test (`[Theory]` / `[TestCase]`), not copies. Use the project's test framework and assertion library; do not add a second one.
- **Async**: tests are `async Task`, never `async void`; never `.Result` / `.Wait()`. No `Thread.Sleep` or `Task.Delay` to wait for a result: wait on the condition.
- **Time and IDs**: inject the clock (`TimeProvider` on .NET 8+) and fix it in the test; never assert against `DateTime.Now`.
- **Isolation**: integration tests run the real app (`WebApplicationFactory<T>`) against the test DB, never dev, and never the EF in-memory provider for behaviour that depends on SQL (constraints, transactions, filters). Each test seeds its own rows with unique codes; never rely on shared seed. Parallel only when the test owns all its data.
- **Mocks**: mock at the edge (HTTP, queue, clock, payment), not the code under test and not `DbContext`.
- **What to test** (lean, ~8–10 per slice max): money rounding/totals, races/double submit, tenant isolation (query filter on and off), direct-API permission, append-only/audit rows, encryption/reveal, migrations, regressions. Not what the compiler or nullable analysis proves.
- **Per AC**: success + key errors (400 with fields, 403, 404 cross-tenant, 409 conflict).
- **Never mask red**: no raised timeouts, retries, `Skip = "…"`, `[Ignore]`, weakened assertions, or `#pragma warning disable` to get a build. A flaky test under load = contention → rerun the project alone, report load.
- **Docs**: each added/changed/removed test updates its scenario doc in the same commit.
