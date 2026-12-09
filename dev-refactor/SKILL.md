---
name: dev-refactor
description: Behaviour-preserving structural change across many files — rename, move, extract a shared module, replace a library, split a package. Proves "nothing changed" with characterization tests, moves in small reversible steps, keeps the tree green at every commit. Use for "refactor", "ย้ายโครงสร้าง", "rename ทั้งโปรเจกต์", "แยก package", "เปลี่ยน library". Skip when behaviour changes (dev-workflow) or the cause of a defect is unknown (dev-debug).
---

# dev-refactor — same behaviour, new shape

dev-workflow's "1–5 files per slice" does not fit a rename that touches 80 files. This path replaces the slice size limit with a stronger rule: **every commit is green and changes no behaviour.** Everything else from dev-workflow still holds — Goal block, approval gate (`go`), issue log, Lead-only commits, no push without the user's word.

## 0. Is it a refactor?
Yes only if a user or caller cannot tell the difference afterwards. Any new behaviour, changed error text, changed response shape, changed rounding → split it out: refactor first, behaviour change after, in separate commits.

## 1. Plan (then wait for go)
`tasks/plan.md` with a Goal block whose signals are about the shape, each checkable:
- e.g. "no import of `old/pkg` remains (`rg` count 0)", "module X has no dependency on Y", "test suite and public API output identical before and after".
- **Must not break** lists what must stay byte-identical: API responses, user-facing strings, money results, migration history, public exports.
- Steps instead of slices: each step = one mechanical move, named by its command or transformation, with the proof it is safe. Order: add new → switch callers → remove old (expand / migrate / contract).
- Check `tasks/issues.md`: an open defect in the code being moved is fixed **before** or left exactly as is and noted — never half-fixed by the move.

## 2. Pin behaviour first
- Run the full touched test set; record the baseline (pass counts, durations).
- Thin coverage on the code to move → write characterization tests **before** moving: capture current outputs (including odd ones) for representative inputs. They pin what is, not what should be; odd behaviour found → `ISS-n`, do not fix here.
- Public API / response shapes → snapshot them (golden files or a recorded request set) to diff afterwards.

## 3. Move in steps
- One kind of change per commit: rename only, move only, signature change only. Never mix a move with an edit inside the moved code — reviewers cannot see the edit.
- Prefer tool-driven edits (language server rename, codemod, `git mv`) over hand edits; state the command in the commit body so it can be re-run.
- After each step: lint + typecheck/build + touched tests, all raw. Red → revert the step, do not patch forward.
- Old and new can coexist for a while (re-export, adapter, deprecated alias) so each step stays small; the plan names the step that removes the bridge.
- Generated code, lockfiles, migrations: regenerate, never hand-edit; migration history is not refactored.

## 4. Who does the work
- Mechanical steps (rename, move, codemod) → Lead runs them directly; a subagent costs more than the command.
- Steps needing judgement across many files with **zero file overlap** between groups → builders in parallel, each with an exact file list and the same transformation rule; Lead runs the gates and commits each group.
- Reviewer gets the diff with rename detection (`git diff -M --stat`, then the non-rename hunks only).

## 5. Prove nothing changed
- Same test set green, same counts as the baseline (fewer tests = something was dropped).
- Characterization tests and snapshots unchanged — a needed snapshot update is a behaviour change: stop and split it out.
- Shape signals met: the `rg` counts / dependency checks from the Goal.
- Build output or bundle size roughly unchanged, when the project tracks it.
- Browser walk of one main flow per touched UI area when UI files moved.

## 6. Close
Remove bridges and dead code named in the plan · update docs and memory that name old paths (`rg` the old names in `docs/`, `CLAUDE.md`, `AGENTS.md`, rule `paths:` globs, CI config) · report each signal with its evidence and anything deliberately left.

## Never
Change behaviour "while here" · fix a bug inside a move commit · leave the tree red between commits · hand-edit generated files · delete a failing test to get green · rename and reformat in one commit · run a codemod on a dirty tree.
