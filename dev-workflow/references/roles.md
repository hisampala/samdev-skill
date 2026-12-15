# Roles, approval and what enforces them

Three layers, from strongest to weakest. Each rule below says which layer carries it.

- **Prevented** — the runtime refuses the call. Claude Code only, with the hooks installed (`npx samdev-skill --hooks`).
- **Detected** — a gate fails afterwards (`scope`, `close`, `approved`, CI). Any runtime that can run Node.
- **Instructed** — written in the agent file. Nothing checks it.

## Capability matrix

| Role (agent) | Read | Write files | Shell | Git | Deploy |
|---|---|---|---|---|---|
| Lead (main session) | all | all except approval records | all | stages and commits by path; push and merge only on the owner's word | only on the owner's word |
| Builder (`dev-backend`, `dev-frontend`, `dev-devops`) | all | files of slices in progress (`Files`, `Generated`) | all | read only | never without the Lead relaying the owner's word |
| QA (`dev-qa`) | all | tests, `tasks/qa/`, `qa-captures/`, `tasks/issues.md` | all | read only | never |
| QA Lead (`dev-qa-lead`) | all | none | no file writes | read only | never |
| Reviewer (`dev-reviewer`) | all | none | no file writes | read only | never |
| Search (`dev-search`) | all | none | no file writes | read only | never |

## How each rule is carried

| Rule | Claude Code + hooks | Claude Code, no hooks | Other runtimes |
|---|---|---|---|
| Nobody but the owner creates an approval record | Prevented for Write/Edit; shell commands that name the records or the hook entry are refused (pattern match) | Detected: a record with another source is invalid | Detected |
| Builder writes only inside slices in progress | Prevented for Write/Edit | Detected by `scope` | Detected by `scope` |
| Builder does not edit plan, todo, QA results, issue log | Prevented for Write/Edit | Detected by `scope` (plan, todo, QA results) | Detected by `scope` |
| QA does not edit feature code | Prevented for Write/Edit | Instructed | Instructed |
| Reviewer, Search, QA Lead are read-only | Prevented: no Write/Edit tool (agent file) and the guard; shell writes refused by pattern | Prevented for Write/Edit by the agent file's tool list; shell is Instructed | Instructed (agy drops the tool lists) |
| Only the Lead changes git state | Shell `git commit/add/push/…` from an agent refused by pattern | Instructed | Instructed |
| QA walks in the browser the plan names (`QA browser:` line) | Other browser tools refused for `dev-qa`. A browser driven from the shell is not seen | Detected: `evidence` gate checks the recorded browser | Detected: `evidence` gate |
| No agent edits the gate script, hook settings, agent files | Prevented for Write/Edit | Instructed | Instructed |
| Writes stay inside the project (symlinks resolved) | Prevented for Write/Edit | Instructed | Instructed |
| Deploy needs the owner's word | Instructed: the workflow cannot recognise a project's deploy command | Instructed | Instructed |

## Limits, stated plainly

- **A shell is not contained.** Agents keep `Bash` because they must run tests and read git. The guard matches known write and git commands; a script, an interpreter one-liner or an unusual tool writes files without matching. Treat the shell rules as friction and as a record of intent, not as a boundary. The `scope` gate over the whole diff is the check that catches what the guard misses.
- **The guard scopes a builder to every slice in progress**, not to the one slice it was given: the hook sees the agent type, not its brief. Parallel slices therefore share one write set; `scope <slice>` at Dev DONE is the per-slice check. Use `isolation: worktree` on an agent when parallel slices must not see each other's files.
- **With no approved phase in progress the builder rule is off**, so `dev-hotfix` and `dev-debug` can use the same agents. The other rules stay on.
- **A hook that errors does not block** (exit 1): a bug in the guard must not stop every tool call. Only a positive match denies.
- **Unknown agent types are not limited.** The guard knows the seven `dev-*` agents.

## Owner approval

`go` from the owner is recorded as `tasks/approvals/phase-N.json`: phase, hash of the plan's Goal and slice blocks, time, source, session. `scripts/dev-check.sh approved` checks it; `scope` and `close` fail without a valid record and `commit` warns; `resume` never calls a plan approved without one. Commit the record with the plan.

- **Source `user-prompt-hook`** — written by the `UserPromptSubmit` hook when the owner's message is nothing but `go`, `approve`, `เริ่ม`, `เริ่มงาน` or `ลุย`, optionally with a phase (`go 12`, `go phase 12`). A longer message is not approval: the Lead asks for the bare word. The event also fires for messages from other sessions and background agents, which is why only an exact message counts.
- **Source `owner-terminal`** — `scripts/dev-check.sh approve [--phase N]`, run by the owner in their own terminal. It refuses when stdin is not a terminal, which is the case in an agent's shell. For runtimes without a prompt hook.
- **Stale** — any change to the Goal block or a slice block after go (scope, ACs, files, dependencies) invalidates the record. Show the change, ask again. Prose elsewhere in the plan is free.
- **What it covers** — development of that plan. Push, merge, a migration on shared data, a production data change, rollback and deploy each need their own word from the owner at the time, and are not recorded by this file.
- **What it does not prove** — that a person typed it. An agent with a shell can write the file by a route the guard does not match. A forged record is visible in review (`git log -- tasks/approvals`, the session id) but is not prevented.
