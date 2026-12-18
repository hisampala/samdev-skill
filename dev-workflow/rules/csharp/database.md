---
paths:
  - "**/Migrations/**/*"      # adjust: Data/, Persistence/, Infrastructure/
  - "**/*DbContext*.cs"
  - "**/*.sql"
---

# Database rules (C# 9 and later, EF Core + SQL)

- One naming style for the whole schema (follow what exists), UUID or sequential-GUID primary keys, `CreatedAt/By`, `UpdatedAt/By` on business tables. Timestamps are UTC (`DateTimeOffset` or UTC `DateTime`).
- **Mapping**: one `IEntityTypeConfiguration<T>` per entity; no mapping attributes scattered on entities. Entities never leave the service layer: project to a `record` in the query (`Select`), do not map after loading.
- **Queries**: LINQ or parameterised SQL (`FromSqlInterpolated`, Dapper parameters). Never `FromSqlRaw` / `ExecuteSqlRaw` with a concatenated or interpolated string. Read-only queries use `AsNoTracking()`.
- **No hidden queries**: no lazy loading. Load what the use case needs with `Select` or an explicit `Include`; a loop that queries per row is a defect. No `ToList()` before `Where` / `Skip` / `Take`. Lists are paged.
- **Async**: `ToListAsync` / `FirstOrDefaultAsync` / `SaveChangesAsync` with the `CancellationToken`. Never a sync call on a request path.
- **DbContext**: scoped, one per request or unit of work; never shared across threads, never held by a singleton. Background work creates its own scope (`IDbContextFactory`).
- **Tenant isolation**: every tenant table carries the tenant key, applied by a global query filter set from the authenticated context. `IgnoreQueryFilters()` needs a comment that says why. A new tenant table without the filter is a defect.
- **Transactions**: one `SaveChangesAsync` per use case where possible; an explicit transaction when several saves or raw SQL must commit together. Never hold a transaction across a network call.
- **Concurrency**: rows that two users can edit carry a concurrency token (`rowversion` / `xmin`); handle `DbUpdateConcurrencyException` as a 409, never retry blindly.
- **Business time ≠ row time**: store the business event time in its own column; never reuse `CreatedAt` for business-date logic.
- **Soft delete** for business rows (`ArchivedAt` / `ArchivedBy`) through the global filter. Hard delete only for pure mapping rows, with a comment stating why.
- **Append-only**: ledgers, audit, consent, access logs — no UPDATE/DELETE. Fix with compensating rows.
- **Money**: `decimal` with an explicit precision and scale in the mapping; never `double` / `float`. Rounding at defined points only.
- **Migrations**: generated with `dotnet ef migrations add`, reviewed by reading the SQL (`dotnet ef migrations script`), committed with the model snapshot. Never edit an applied migration; never call `Database.Migrate()` at app start in production. Destructive changes use expand → migrate data → contract across releases.
- Index every foreign key and every column used in tenant scoping or frequent filters.
- Tests never touch the dev DB; use a dedicated or throwaway test database.
