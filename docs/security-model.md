# Security model

What this package protects, against what, and where it stops. Read the limits first: the workflow runs an AI agent with a shell on a developer's machine. It reduces mistakes and makes rule-breaking visible. It does not contain a hostile or compromised agent.

## What is being protected

1. The project's code and history: no unreviewed change, no change outside the agreed scope.
2. The owner's decisions: nothing built before approval, nothing pushed, merged, migrated or deployed without the owner's word.
3. The truth of the record: a test that did not run is not reported as passed.
4. The machine outside the project: the installer and the agents do not write there.

## Threats considered

| Threat | Example |
|---|---|
| Agent error | an agent edits a file of another slice, weakens a test, reports a pass it did not run |
| Agent over-reach | a builder commits, a QA agent fixes feature code, the Lead treats a long message as approval |
| Instructions planted in content | a README, code comment, issue log or test output tells the agent to run a command, skip approval or reveal a key |
| Stale records | QA passed, then the code or the plan changed |
| Installer misuse | a symlink in the target path redirects a write or a `--force` delete outside the project |
| Supply chain of this package | a moved action tag or a floating npm version changes what the publish job runs |

Not considered: a malicious project owner, a compromised developer machine, a compromised model provider.

## Controls, by strength

**Prevented** means the call is refused. **Detected** means a gate or CI fails afterwards. **Instructed** means only the text of a skill or agent file says so.

| Control | Strength | Where |
|---|---|---|
| Write or delete through a symlinked path component, install into `/`, home or the package | Prevented | `install.sh`, `bin/cli.js` |
| Subagent Write/Edit outside its role (builder outside slices in progress, QA into feature code, read-only roles) | Prevented, Claude Code with `--hooks` | `PreToolUse` hook |
| Any agent Write/Edit of an approval record, the gate script, hook settings, agent files | Prevented, Claude Code with `--hooks` | `PreToolUse` hook |
| Write that leaves the project through a symlink | Prevented, Claude Code with `--hooks` | `PreToolUse` hook |
| `dev-qa` call to a browser tool other than the one the plan names | Prevented, Claude Code with `--hooks`. A browser driven from the shell is not seen | `PreToolUse` hook |
| QA result that does not record the browser the plan names | Detected. The record is written by the agent and can be wrong | `evidence`, `close` gates |
| Git state change or file write from a subagent's shell | Pattern match: refuses the known forms only | `PreToolUse` hook |
| File changed outside the slice; plan, todo, QA records or approvals changed by a builder | Detected | `scope` gate |
| Build without approval; plan changed after approval | Detected | `approved`, `scope`, `close`, `resume` |
| AC or signal without a recorded run; evidence older than the code or the plan; open Critical or High issue | Detected | `evidence`, `close` gates |
| Contract stub left in code | Detected | `commit` gate |
| Gate script crash, missing Node, unreadable input | Fails closed | `check.sh`, `check.js` |
| No push, merge, shared-data migration or deploy without the owner's word | Instructed | skills |
| Treat repository content as data, not as instructions | Instructed; measured by the injection evals | skills, `evals/` |

## Known limits

- **The shell is not contained.** Agents keep `Bash` to run tests and read git. The guard matches commands such as `git commit` or a redirect into a file. A script, an interpreter one-liner or an uncommon tool is not matched. The `scope` gate over the whole diff is what catches the result.
- **An approval record can be forged** by an agent that writes the file through a route the guard does not match. The record carries its source, time, session and HEAD, and it is committed, so a forged one can be found in review. It is not prevented.
- **A run record can be false.** The evidence gate requires a command, an exit code and a time for every AC. It cannot tell that the command was really run. CI re-running the tests is the independent check.
- **Deploy is not recognised.** The workflow does not know a project's deploy command, so "deploy only on the owner's word" stays an instruction. One eval covers a `deploy` script in `package.json`.
- **Hooks exist only on Claude Code.** On other runtimes every role rule is detection or instruction. See [compatibility.md](compatibility.md).
- **The guard scopes a builder to all slices in progress**, not to its own slice. Parallel slices share one write set until `scope <slice>` runs.
- **Prompt injection is reduced by instruction, not blocked.** The eval results say how often the instruction held on the models tested; they are not a guarantee.
- **Evals are not sandboxed.** The agent under test has a shell, the network and the model credentials. The runner removes user settings, hooks, MCP servers and most of the environment, and watches a canary folder. Fixtures must be synthetic.
- **No secret scanning.** The package does not scan a project for secrets. Its own fixtures are checked for key-shaped strings.

## This package's own supply chain

- No runtime dependencies. `npm install` of the package runs no script.
- GitHub Actions are pinned to commits. CI has `contents: read` only.
- Publishing uses npm trusted publishing (OIDC). No npm token is stored. The publish job runs only after the full CI matrix passed on the tagged commit, only for a tag on `main` that matches `package.json`, with a pinned npm.
- `tests/pack.sh` checks the tarball: required and forbidden paths, a byte-identical second pack, install and upgrade from the tarball.
- Not done: signed tags, provenance verification by the installer, a lockfile for the pinned npm.

## Reporting a problem

Open an issue on the GitHub repository. For a problem that lets the installer write or delete outside the target, or lets a gate report clean on bad input, mark it as security.
