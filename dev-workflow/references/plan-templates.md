# Plan file templates

Reuse existing files when continuing a phase. Phase number `N` is the same in all three files.

## tasks/plan.md

```md
# Plan Phase N — <name> (planned YYYY-MM-DD)
Mode: solo | team — <one-line reason>
QA browser: <tool name>[, visual: <tool name>]      ← optional; when present QA must use it and the evidence gate checks it

## Goal
<Goal block — see goal.md>

## Scope
- In: …
- Non-goals: …

## Assumptions & decisions
- D1: … (why)

## Risks
- R1: … → mitigation

## Slices

### N.0 [BE] Foundation — <shared piece>   → signal #1   flags: schema
- **AC-1:** <Given/When/Then or observable statement>
- **Contract:** `POST /api/<ctx>/<thing>` body `{…}` → `{ data, meta }` | `{ error: { code, message, fields? } }`
- **Files (exclusive):** `path/a.ts`, `path/b.ts`
- **Generated:** `path/gen/**`   ← only when the slice runs a generator; omit otherwise
- **Deps:** —
- **Verify:** lint + typecheck <pkg> · test <file>
- **Issues:** checked, no overlap | ISS-n fixed first in N.0

### N.1 [FE] <screen change>   → signal #2
- **AC-1:** …
- **Files (exclusive):** …
- **Deps:** N.0
- **Verify:** browser walk <flow> · spec `e2e/<domain>/<flow>.spec.ts`
```

Slice rules: vertical, 1–5 files, ≤3 ACs, files never overlap across uncommitted slices, shared code hoisted into a foundation slice, `schema` slices sequential, `security` flag for sensitive data / auth / permissions / money / public endpoints / uploads.

## tasks/todo.md

```md
## Phase N — <name>
- [ ] N.0 [BE] Foundation — <shared piece> → signal #1
- [ ] N.1 [FE] <screen change> → signal #2
- [ ] ✅ Checkpoint N
```

Review findings not fixed now go to `tasks/issues.md` as `ISS-n` (issue-log rule), never into todo. A fix big enough to be a slice gets a normal line `- [ ] N.x [BE|FE] fix ISS-n …`. Tick `[x]` only after verification.

## tasks/qa/phase-N.md

```md
# QA Phase N — <name>

## Signals → proof
- Signal #1 → <walk / spec / test / measurement>
- Signal #2 → …

## Slice N.0
- [ ] AC-1 → unit/DB test `path/x.test.ts` (rule a screen cannot prove: <why>)

## Slice N.1
- [ ] AC-1 → browser walk `<flow>` · evidence `qa-captures/<date>-<flow>/` · spec `e2e/...`

## Not tested, and why
- …
```
