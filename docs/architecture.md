# Architecture

What the package is made of, what runs when, and where state lives. For what each control can and cannot stop, see [security-model.md](security-model.md).

## Parts

| Part | Path | Runs where | Depends on |
|---|---|---|---|
| Five skills | `dev-workflow/`, `dev-debug/`, `dev-hotfix/`, `dev-refactor/`, `dev-retro/` | read by the agent | nothing |
| Agent definitions | `dev-workflow/agents/dev-*.md` | Claude Code subagents; copied into the agy plugin without tool lists | the runtime |
| Rules | `dev-workflow/rules/` | read by the agent when a path matches | the runtime |
| Gate script | `dev-workflow/scripts/check.sh` → `check.js` (installed as `scripts/dev-check.sh`, `scripts/dev-check.js`) | the project, CI, hooks | bash, Node 22+, git. No packages |
| Installer | `bin/cli.js` → `dev-workflow/scripts/install.sh` | the user's shell | Node 22+, bash |
| CI templates | `dev-workflow/templates/ci-*.yml` | GitHub Actions in the project | — |
| Tests | `tests/run.sh`, `tests/pack.sh`, `tests/lint-skills.js` | this repository, CI | no model, no network except `pack.sh` reading npm |
| Behaviour evals | `evals/` | a developer's machine, on demand | the Claude Code CLI |

The skills are instructions. The gate script, the hooks and CI are the parts that check or refuse. Everything the workflow claims as enforced goes through `check.js`.

## One gate module

`check.sh` only finds Node and the JS file and fails if either is missing. All logic is in `check.js`:

| Mode | Purpose | Fails when |
|---|---|---|
| `plan` | plan form | no Goal block, signals outside 2–4, slice without files or signal, bad path, overlap between slices, missing or cyclic dependency |
| `approved` | owner approval | no record, or the record's plan hash differs from the plan |
| `scope <slice>` | agent boundary | a changed file is outside the slice's `Files` and `Generated`, a protected file changed, no valid approval |
| `commit` | before a commit | contract stubs, open Critical or High issue; warns without approval |
| `evidence` | QA and review records | schema 2 violated, an AC or signal not covered, a run record missing, hash differs from plan or code, the browser the plan names is not recorded |
| `close` | phase close | everything `commit` and `evidence` check, plus approval |
| `stamp` | prints the hashes QA and review must record | — |
| `resume` | recovery | never fails; reads only |
| `approve` | owner approval from a terminal | stdin is not a terminal |
| `hook` | Claude Code hook entry | denies a tool call that breaks a role rule |

An internal error in any mode exits 1 with `FAIL  internal error`. The one exception is `hook`: an internal error there does not block the tool call, so that a bug in the guard cannot stop all work.

One path matcher serves `plan`, `scope` and `hook`: exact path, directory (`dir/`), `*` and `?` within a segment, `**` across segments, nested braces. Absolute paths, `..` and backslashes are refused. Rules: [paths.md](../dev-workflow/references/paths.md).

## State

All state is files in the project. Nothing is kept in the agent's memory or in a service.

| File | Written by | Read by |
|---|---|---|
| `tasks/plan.md`, `tasks/todo.md` | Lead | every gate |
| `tasks/approvals/phase-N.json` | the prompt hook, or the owner with `approve` | `approved`, `scope`, `close`, `resume` |
| `tasks/qa/phase-N.result.json`, `.review.json` | QA, reviewer | `evidence`, `close`, `resume` |
| `tasks/issues.md` | whoever finds the defect | `commit`, `close`, `evidence` |
| git index and work tree | Lead | `scope`, `resume` |

Two hashes tie the records together. The **plan hash** covers the Goal block and every slice block of the phase: an approval or an evidence file made for another plan text is rejected. The **files hash** covers the content of the files a slice owns: evidence written before the code changed is stale.

## Flow of one phase

```
L1 plan ──► plan gate ──► L2 owner types go ──► approval record
                                                    │
L3 per slice: contract ─► build ─► scope gate ─► QA (result.json) ─► review (review.json) ─► commit gate ─► Lead commits
                                                    │
L4 close: evidence gate + close gate ─► archive ─► report ─► deploy only on the owner's word
```

After any interruption `resume` rebuilds the position from the files above and names one next step.

## Hooks (Claude Code, opt-in)

`npx samdev-skill --hooks` adds two entries to `.claude/settings.json`, both calling `dev-check.js hook`:

- `UserPromptSubmit`: a message that is only the approval word writes the approval record.
- `PreToolUse` on `Write|Edit|MultiEdit|NotebookEdit|Bash`: the role guard. It reads the subagent type from the event and applies the matrix in [roles.md](../dev-workflow/references/roles.md).

## Design decisions

1. **One Node file, no packages.** The installer copies one script into projects that may have no `node_modules`. Cost: the glob matcher and the JSON checks are our own code, covered by table tests.
2. **Fail closed.** A gate that cannot decide fails. A missing Node, an unreadable file, an unknown git ref and a parser error all exit non-zero.
3. **Records are bound to content, not to time.** Hashes, not timestamps or commit order, decide whether an approval or a test result still applies.
4. **Approval comes from the owner's own message.** The agent is never the writer of the record. Limits are in the security model.
5. **Evals are not CI.** They need a signed-in model CLI, and their result varies between runs. CI runs only deterministic checks.
