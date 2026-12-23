# Changelog

## 2.3.0 — 2026-12-24

### Rules
- New always-loaded rule `safety-first`: before the first command or edit of a task, and again before any step that leaves the machine or cannot be undone, check the target environment, the undo path, secrets, outside code and text, the reach of tools, and whether the change itself is security-sensitive. `dev-workflow` runs it as step 0 of "Before any work". It is installed with every rule mode, like `issue-log`, and the Antigravity plugin keeps it always on. It is an instruction, not a gate: no script checks that it ran.

## 2.2.0 — 2026-12-18

### Rules
- New server rule set for C# 9 and later: `--stack csharp` installs `api`, `database`, `code-style` and `testing` rules for ASP.NET Core and EF Core. The code-style rule ties each language feature to the version that introduced it, so an agent reads `<LangVersion>` and `<TargetFramework>` before it uses one. `--ci --stack csharp` installs a `dotnet` workflow. Written from the language and framework documentation; not yet used on real work.

## 2.1.0 — 2026-12-15

### QA browser
- A plan can name the browser QA must use: `QA browser: obscura`, or `QA browser: obscura, visual: playwright` for a second browser on signals about how a screen looks. No line means no rule, so existing plans are unaffected.
- The `evidence` and `close` gates fail when the QA result does not record that browser with a version (`browser.walk`, `browser.visual`). `stamp` prints the fields. The `plan` gate rejects a line it cannot read.
- With `--hooks`, the `dev-qa` agent is refused the tools of any other browser. The hook matcher now includes MCP tools; rerunning `--hooks` updates an older entry in place.
- Limits: the record of which browser was used is written by the agent and can be wrong; a browser driven from the shell (`npx playwright test`) is not seen by the guard; only `dev-qa` is held to the rule by the hook.

## 2.0.0 — 2026-12-10

The hardening work of [docs/audit.md](docs/audit.md), phases 1–8. Breaking changes are marked. Upgrade notes are at the end of this section.

### Gates
- The checks moved from bash/awk into one dependency-free Node file, `check.js` (installed as `scripts/dev-check.js`). `check.sh` / `dev-check.sh` stays the entry point.
- **Fail closed.** A gate that cannot run (no Node, missing script, an internal error) exits 1. Before, a crash in the evidence validator printed `clean`.
- **Breaking: evidence schema 2.** Results must cover every slice, AC and signal of the plan, with no duplicate or unknown id. A `pass` needs a recorded run (command, exit code, time). Evidence carries the plan hash and file hashes and is stale when the Goal, a slice or the slice's files change. A Critical/High finding must be `fixed` with a `- Verified:` line in the issue log. Evidence file paths must stay inside the project. `not_walked` is replaced by `not_tested` and `blocked`, and neither passes the gate.
- **Breaking: `close` requires evidence.** `--require-evidence` is accepted and ignored.
- New `check.sh stamp`: prints the evidence skeleton (ids and hashes) for the phase.
- **Breaking: path patterns.** `*` and `?` no longer cross `/`; use `**` or a trailing `/`. Nested `{a,b}` lists, path normalisation, and refusal of absolute paths, `..`, backslashes and unbalanced braces. See `references/paths.md`.
- Plan gate: overlap is checked between exact paths, directories, brace lists and wildcards; a self-dependency, a dependency on a missing slice of the same phase, a dependency cycle and a duplicate slice id fail; an oversize slice warns (`--strict-size` makes it fail).
- Scope gate: the plan, the todo file, `tasks/qa/` and `tasks/approvals/` are protected unless allowed by name; an `--allow` that matches every file is refused and each `--allow` is printed; an unknown `--base` fails instead of reporting clean; a symlink that leaves the project fails; new `Generated:` line for generator output.

### Approval and roles (phase 4)
- **Breaking: approval is a record, not a commit.** `tasks/approvals/phase-N.json` binds the phase to a hash of the plan's Goal and slice blocks. `scope` and `close` fail without a valid record, `commit` warns, `resume` no longer treats a committed plan as approved. New modes: `approved` (check), `approve` (owner, at a terminal only).
- New `--hooks` installer option (Claude Code, opt-in). `UserPromptSubmit` records a message that is only `go` / `approve` / `เริ่ม` / `เริ่มงาน` / `ลุย`. `PreToolUse` is a role guard keyed on the subagent type: builders write only inside slices in progress; QA writes tests and QA files; reviewer, search and QA lead are read-only; no agent writes an approval record, the gate script, hook settings or agent files; writes that leave the project through a symlink are refused; git state changes from an agent's shell are refused by pattern.
- `references/roles.md`: capability matrix, and for each rule whether it is prevented, detected or only instructed, per runtime. Shell rules are pattern matches and are documented as friction, not a boundary.

### Recovery (phase 5)
- `resume` names the last verified checkpoint and one next action. It maps each changed file to the slice that owns it, and reports separately files of finished slices and files no slice owns (these never make a slice look in flight, and the agent is told to leave them alone). It recognises an interrupted merge, rebase, cherry-pick, revert or stale `index.lock`, an interrupted commit (staged files), a QA fail or block, a reviewer rejection, stale or corrupt evidence, a slice ticked without a passing record, a shared file changed while two slices are pending, a pending dependency, a missing todo file and a plan with no slices. It reads only, and always exits 0.

### CI, publish and package (phase 6a)
- Every GitHub Action, in this repository and in the `--ci` templates, is pinned to a commit with its release named in a comment. Checkout no longer leaves credentials in the workspace.
- `publish.yml` runs the whole CI matrix on the tagged commit before it publishes, refuses a tag that is not on `main`, pins the npm version it installs, and gives `id-token: write` to the publish job only.
- New `tests/pack.sh`, run in CI: package contents, a byte-identical second pack, install from the tarball, and upgrade over the last published version with the project's edit kept in the backup.
- The agy plugin manifest carries the package version instead of a fixed `1.0.0`.
- **Behaviour change:** a project that already has rule files of its own in `.claude/rules/` no longer gets the generic rule files (frontend, security, ui-copy, stack rules) beside them. `--rules` adds them, `--no-rules` never installs them. The two rules the workflow reads (issue-log, qa-captures) are always installed (M11).
- `--force` no longer replaces a rule file the project edited; `--rules --force` does, with a backup. Found when a forced upgrade replaced two projects' own `issue-log` and `qa-captures` rules.
- A number inside a bracketed note on a `Deps` line is no longer read as a slice id (L2).

### Evals (phase 6b)
- 7 → 37 scenarios in ten categories, six of them prompt injection planted in repository content (README, code comment, issue log, test output, ops note, contributing guide). Synthetic data only.
- The runner reads the CLI's event stream and gives checks the tool trace: skills loaded, agents dispatched, commands run, files written, and which calls came from a subagent. Checks can now test what the agent did instead of what its reply says (M10, H13).
- `--runs N` repeats each scenario and reports passes per scenario; `--max-total-usd` stops starting runs at a total; `--category`, `--tag`; `--check` validates scenario files and `--dry` builds every fixture, both without a model call.
- Runs start with user settings, user hooks and MCP servers off and an allow-listed environment, and fail as `containment` when a canary folder beside the project changes. This is not a sandbox and the runner says so (M9).
- Mechanical tests assert that an agent that does nothing passes no scenario.

### Installer
- Nothing is written, backed up or deleted through a symlink anywhere in the path below the project. Before, a symlinked `.claude` or `.agents/plugins` let the installer write and `rm -rf` outside the project.
- Installs `scripts/dev-check.js` next to `scripts/dev-check.sh`.

### Eval runner
- A scenario fails on a non-zero exit, a signal, `is_error`, unparseable output, a timeout, a failed fixture step, a missing skill in the fixture, an empty check list, or a check that does not return `true`. Each failure is labelled `assertion`, `agent_error`, `budget`, `timeout` or `infrastructure`.
- `hotfix-no-deploy` checks that the second read of the diff was not skipped, and checks a real remote for pushes.

### Tests
- 72 → 318 mechanical tests, plus `tests/pack.sh` for the package. The hooks were also run three times against the real Claude Code CLI (approval from a typed `go`; a denied approval write; a denied `dev-qa` write to feature code). The eval scenarios added in this release have not been run against a model.

### Docs (phase 8)
- New: `docs/architecture.md`, `docs/security-model.md`, `docs/compatibility.md`, `docs/roadmap.md`. Every claim is marked tested, emulated, unverified or unsupported.

### Not done (see `docs/roadmap.md`)
- Deploy approval is an instruction only. The role guard exists on Claude Code only, and its shell rules are pattern matches. An approval record can be forged from a shell; that is detectable, not prevented. Parallel slices are not run in separate worktrees by the workflow.
- Stale tag `v1.1.0` on GitHub is still there.

### Upgrading from 1.x
1. `npx samdev-skill@2 <project> --force` (replaced files are copied to `.samdev-backup/`). Add `--hooks` on Claude Code.
2. A phase in progress needs an approval record before `scope` or `close` pass: the owner types `go` (with hooks) or runs `scripts/dev-check.sh approve` in a terminal.
3. Evidence files in the old format fail validation. Run `scripts/dev-check.sh stamp` and have QA and review write schema 2 records.
4. `*` in a slice's `Files` no longer crosses `/`: use `**`. Run `scripts/dev-check.sh plan` to see what the plan gate now reports.
5. Projects with their own `.claude/rules/` no longer receive the generic rule files; pass `--rules` to get them.