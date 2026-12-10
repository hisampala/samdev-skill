# Path patterns in `Files`, `Generated` and `--allow`

One matcher serves the plan gate, the scope gate and the evidence hashes. Paths are relative to the project root and use `/`.

| Pattern | Covers | Does not cover |
|---|---|---|
| `src/a.ts` | that file | `src/a.tsx` |
| `src/lib/` | everything below the directory | `src/library/x.ts` |
| `src/*.ts` | `src/a.ts` | `src/sub/a.ts` (`*` and `?` stay inside one segment) |
| `src/**` | everything below `src/` | |
| `src/**/*.ts` | `src/a.ts`, `src/x/y/a.ts` | `src/x/a.js` |
| `src/{a,b}.ts` | `src/a.ts`, `src/b.ts`; lists may nest | `src/c.ts` |

`[` and `]` are ordinary characters (`app/[id]/page.tsx` is an exact path). Refused: an empty entry, an absolute path, `..`, a backslash, an unbalanced brace.

- **`Files (exclusive)`** — what the slice's agents may write. Two slices of one phase whose patterns can cover the same path need a `Deps` link between them, or the plan gate fails. For two wildcard patterns the gate is cautious: it reports a possible overlap when their fixed beginnings and endings are compatible.
- **`Generated`** — output of a generator the slice runs (ORM client, sqlc models, OpenAPI client, snapshots). Admitted by the scope gate and hashed with the slice, but not counted for overlap or for slice size.
- **`--allow <pattern>`** on `check.sh scope` — extra paths for one run, printed in the output. A pattern that matches every file is refused. The Lead uses it after QA for the files it owns: `--allow tasks/todo.md --allow tasks/qa/`.

Protected in the scope gate unless allowed by name: the plan, the todo file, `tasks/qa/`, `tasks/approvals/`. A dev agent that changes one of them fails the gate.
