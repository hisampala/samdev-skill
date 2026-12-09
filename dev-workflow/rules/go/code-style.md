---
paths:
  - "internal/**/*.go"        # adjust to server/service dirs
---

# Code style (Go) — pure rules vs IO

## 1. Split rule from IO
- Pure business rules → `<context>/rules.go` (or `*_rules.go`): no `ctx`, no DB handle, no `time.Now()`, no random IDs. Clock, actor and DB-read values are **inputs**.
- IO (queries, transactions, locks, audit, crypto) stays in the service/store.
- Interfaces are defined by the consumer, kept small, and added only when a second implementation or a test needs one.

## 2. Extract only for a real reason
- Same rule written in more than one place (strongest).
- Untestable because welded to the DB.
- Fails silently when wrong.
Never extract "to look clean". Small readable functions stay put.

## 3. Never refactor these
- Error branches that discriminate with `errors.Is` / `errors.As`.
- A returned error that triggers a transaction rollback, or a `defer` whose order matters.
- Code that writes compensating rows or arbitrates a race.
- Anything inside a transaction, lock, append-only ledger, audit sequence or encrypt/reveal flow — ordering is the rule.

## 4. Refactors must not change behaviour
- User-facing error strings byte-identical; sentinel errors keep their identity.
- Money keeps its rounding order and points.
- `nil` vs empty slice/map and zero value vs pointer-nil semantics preserved (JSON output changes otherwise).

## 5. Baseline
- `gofmt` + the project linter clean. Every error handled or explicitly discarded with a reason. No goroutine without a known exit and a `ctx`.
