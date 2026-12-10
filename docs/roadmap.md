# Roadmap

What is open after the hardening work of December 2026, in the order it would be done. Nothing here is promised. Each item names what would count as done.

## Open findings

| Item | Why it is open | Done when |
|---|---|---|
| Stale tag `v1.1.0` on GitHub (audit L4) | Deleting a pushed tag is the owner's decision | the owner deletes it or decides to keep it |
| Deploy approval is an instruction only | The workflow cannot recognise a project's deploy command | a project can declare its deploy commands and the guard refuses them without a recorded owner word |
| Approval record can be forged from a shell | The guard matches known command forms | the record is signed with a key the agent's shell cannot read, or the limit is accepted as it is |
| Builder is scoped to all slices in progress | The hook sees the agent type, not its brief | each parallel slice runs in its own worktree, and the guard reads the slice from the worktree |
| Run records can be false | The gate cannot see whether a command really ran | CI re-runs every recorded command and compares exit codes |

## Not verified yet

| Item | Done when |
|---|---|
| A full team-mode phase on a real project with the 2.0 gates | one phase closed with `close` clean, cost recorded |
| A phase that needs a database migration | one run recorded |
| A full phase under `agy` | one run recorded in `compatibility.md` |
| Windows | a CI job on `windows-latest` |
| Path-scoped rules applied by the runtime | one eval that checks a rule was read for a matching path |

## Ideas, not planned

- A second runner for `agy`, so the same scenarios can be run there.
- Secret scanning in the `commit` gate.
- A `doctor` mode that checks an installed copy against the package and the hook registration.
- A machine-readable form of the capability matrix, checked against the guard's code by a test.

## Rules for changing this package

- A defect gets a failing test first, named after its finding id.
- A gate never gets weaker to make a test pass.
- A claim in the docs is one of: tested, emulated, unverified, unsupported. A number in the docs names the run it came from.
- Nothing is pushed, tagged or published without the owner's word.
