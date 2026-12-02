---
paths:
  - "apps/api/**/*.ts"        # adjust to server/service dirs
---

# Code style — pure rules vs IO

## 1. Split rule from IO
- Pure business rules → `<context>/*.rules.ts` (or `*.logic.ts`). No `await`, DB/tx handles, `new Date()`, random IDs, or throw-as-control-flow inside. Clock, actor and DB-read values are **inputs**.
- IO (queries, transactions, locks, audit, crypto) stays in `*.service.ts`.
- Use functional helpers (Either/Maybe/pipe/guard) only on pure code; a plain `if` beats an operator wrapped around IO.

## 2. Extract only for a real reason
- Same rule written in more than one place (strongest).
- Untestable because welded to the DB.
- Fails silently when wrong.
Never extract "to look clean". Small readable functions stay put.

## 3. Never refactor these
- `try/catch` that discriminates error types via `instanceof`.
- `throw` that triggers a transaction/savepoint rollback.
- `catch` that writes compensating rows or arbitrates a race.
- Anything inside a transaction, lock, append-only ledger, audit sequence or encrypt/reveal flow — ordering is the rule.
- Guard clauses that exist for type narrowing.

## 4. Refactors must not change behaviour
- User-facing error strings byte-identical.
- Money keeps its rounding order and points.
- `undefined` vs `null` semantics preserved (don't collapse with `??`).
- Error classes keep being thrown from the same layer.
