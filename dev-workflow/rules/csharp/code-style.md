---
paths:
  - "**/*.cs"                 # adjust to server/service dirs
  - "**/*.csproj"
  - "Directory.Build.props"
---

# Code style (C# 9 and later) — language level, pure rules vs IO

## 1. Language level
- The project file decides: read `<LangVersion>` and `<TargetFramework>` (or `Directory.Build.props`) before using a feature. Default language per target: .NET 5 = C# 9, .NET 6 = 10, .NET 7 = 11, .NET 8 = 12, .NET 9 = 13. Never raise `<LangVersion>` above the target's default, and never set `latest` / `preview`.
- Feature floor — do not use below it:
  - C# 9: `record`, `init` setters, `with`, target-typed `new()`, `is not`, `and` / `or` patterns, top-level statements.
  - C# 10: file-scoped `namespace X;`, `global using`, `record struct`.
  - C# 11: `required` members, raw string literals `"""`, list patterns, `file` types.
  - C# 12: primary constructors on classes, collection expressions `[..]`.
- Follow the style already in the file. Do not convert old code to a newer syntax in a feature slice; that is a refactor of its own.

## 2. Nullability
- `<Nullable>enable</Nullable>` and `<TreatWarningsAsErrors>true</TreatWarningsAsErrors>` (or nullable warnings as errors) in every project.
- No `!` to silence a warning; no `#nullable disable`; no `default!`. Fix the type, or check and throw (`ArgumentNullException.ThrowIfNull`, .NET 6+).
- A reference a caller may not have is `T?`. Never return `null` for a collection: return an empty one.

## 3. Types
- Data that travels (requests, responses, events, value objects) is a `record` with `init` or positional members. Entities with identity and behaviour stay classes.
- Prefer `switch` expressions and patterns over `if` chains on type or enum. A `switch` over an enum has no silent fallthrough: the default arm throws.
- `var` when the right side shows the type; the explicit type otherwise. `sealed` by default; `internal` unless another assembly needs it.

## 4. Split rule from IO
- Pure business rules live in static methods or small classes with no `DbContext`, no `HttpClient`, no `DateTime.Now` / `Guid.NewGuid()`. Clock, actor and DB-read values are **inputs** (`TimeProvider` on .NET 8+, a clock interface before).
- IO (queries, transactions, locks, audit, crypto) stays in the service/store.
- An interface exists only when a second implementation or a test needs one.

## 5. Extract only for a real reason
- Same rule written in more than one place; untestable because welded to the DB; fails silently when wrong. Never extract "to look clean".

## 6. Never refactor these
- `catch` filters and branches that discriminate exception types.
- Anything inside a transaction, lock, append-only ledger, audit sequence or encrypt/reveal flow — ordering is the rule.
- `using` / `await using` scopes and `finally` blocks whose order matters.

## 7. Refactors must not change behaviour
- User-facing error strings byte-identical. Money keeps its rounding mode and points (`MidpointRounding` stated, never the default by accident).
- `null` vs empty, and class vs record equality, preserved: a class turned into a record changes `==`, `GetHashCode` and `ToString`.

## 8. Baseline
- `dotnet format --verify-no-changes` clean; build with zero warnings. Every `IDisposable` / `IAsyncDisposable` is in a `using`. No `Task` left unawaited; no `lock` around an `await`.
