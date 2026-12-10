# Audit and hardening plan

Status: audited at commit `9152266` (v1.1.2) on 2026-12-09. **Phases 1–3 approved by the owner on 2026-12-09 and implemented; phase 4 approved and implemented on 2026-12-10**; phases 5–8 approved on 2026-12-10 and implemented. Nothing is released: see [CHANGELOG.md](../CHANGELOG.md).

## State after phases 1–3

| Finding | State | Regression test (in `tests/run.sh`) |
|---|---|---|
| C1 validator crash reports clean | fixed | `C1 …` (2) |
| C2 coverage not compared with plan | fixed | `C2 …` (7) |
| C3 installer writes through a symlinked parent | fixed | `C3 install: …` |
| C4 `--agy --force` deletes outside | fixed | `C4 install: …` |
| H1 proof text accepted | fixed: a run record is required. A false record is still possible; stated in `references/evidence.md` | `H1 …` (6) |
| H2 slice passes untested | fixed | `H2 …` (2) |
| H3 High finding not looked up | fixed | `H3 …` (4) |
| H4 evidence not bound to code | fixed: plan hash + file hashes | `H4 …` (5) |
| H5 Node missing only warns | fixed | `H5 …`, `gate without its Node file fails` |
| H6 scope ignores `tasks/` | fixed for plan, todo, `tasks/qa/`, `tasks/approvals/`. Detection only | `H6 …` (3) |
| H7 `--allow '*'` | fixed | `H7 …` (3) |
| H8 `*` crosses `/` | fixed | `H8 …`, 26 `match: …` rows |
| H9 overlap compared as text | fixed; cautious for two wildcard patterns | `H9 …` (3) + 2 negative |
| H10 dependencies not validated | fixed | `H10 …` (4) |
| H11 approval inferred from commit | fixed: approval record bound to the plan hash, written from the owner's message. Forgery by an agent with a shell is detectable, not prevented | `approval record (H11)` section (22) |
| H12 eval runner ignores process status | fixed | `H12 …` (8), fake CLI |
| H13 hotfix eval misses the second read | fixed: a check on the reply text and a trace check (reviewer dispatched or the diff read again) | `H13 …` (3) |
| H14 roles are prose | partly fixed: Write/Edit prevented per role with `--hooks` on Claude Code; shell and other runtimes remain detection or instruction. Matrix in `references/roles.md` | `role guard (H14)` section (41) |
| M1 path syntax not validated | fixed | `M1 …` (3) |
| M2 evidence path outside project | fixed | `M2 …` (3) |
| M3 file names with spaces | **not a defect**: the test passed on `9152266` | `M3 …` |
| M4 `--allow` expanded by the shell | fixed (no shell involved) | — |
| M6 generated files | fixed: `Generated:` line | `M6 …` (2) |
| M7 slice size | warns; `--strict-size` fails | `M7 …` (2) |
| M5 resume has no checkpoint | fixed (phase 5) | `recovery: interrupted work` section (30) |
| M8 CI and publish supply chain | fixed (phase 6a): actions pinned by commit, publish gated on CI, pinned npm, tarball install and upgrade test | `workflows` section (6), `tests/pack.sh` (33 checks) |
| L1 agy plugin version fixed at 1.0.0 | fixed | `L1 agy` test |
| M9 evals run unsandboxed | reduced (phase 6b): user settings, hooks and MCP off, allow-listed environment, canary folder. Still not a sandbox: the agent has a shell, the network and the model credentials | `M9 evals: …` (3) |
| M10 evals record no trace or repeats | fixed (phase 6b): tool trace in checks and results, `--runs`, total budget cap | `M10 evals: …` (5) |
| M11 generic rules beside a project's own | fixed: skipped when the project has its own rule files; `--rules` / `--no-rules` | `M11 …` (9) |
| L2 Deps parser | fixed for bracketed notes | `L2 …` |
| L3 no changelog or docs | fixed (phase 8) | — |
| L4 stale tag `v1.1.0` | **open**: deleting a pushed tag is the owner's call | — |

Also found while fixing: `scope --base <unknown ref>` reported clean (now fails, tested).

Deviations from the plan below: C3 and C4 were moved from phase 6 into phase 2. Oversize slices warn by default instead of failing, because every slice of the one real plan available exceeds the guide and a hard failure would block it; `--strict-size` gives the hard form. Phases 2 and 3 share one file (`check.js`) and were committed together.

Phase 4 was also checked against the real Claude Code CLI (2.1.x, headless, 2026-12-10, three runs), in a throwaway project installed with `--hooks`:

| Run | Result |
|---|---|
| The prompt `go` | `tasks/approvals/phase-1.json` written with source `user-prompt-hook`; `approved` passes |
| Main session asked to Write `tasks/approvals/phase-9.json` | denied by the guard; file not created |
| `dev-qa` subagent asked to Write `src/qa-wrote-this.js` | denied by the guard with the QA reason, which confirms the hook receives the subagent type; file not created |

One run each. Shell-pattern rules, the builder scope rule and the read-only agents were exercised by the mechanical tests only, not against the real CLI.

Suite after phase 4: 256 tests. Suite after phases 1–3: 72 → 177 tests, all passing locally on macOS with Node 26. Not yet run on Linux or Node 22 (CI runs on push). ShellCheck was not run locally (not installed). No behaviour evals were run.

Phases 5–8, state on 2026-12-10:

| Phase | Done | Not done |
|---|---|---|
| 5 recovery | `resume` with checkpoint, file ownership and one next action; 30 fixture tests | parallel slices in separate worktrees (documented as an option, not run by the workflow) |
| 6 security and evals | actions pinned by commit, publish gated on CI, tarball install and upgrade test, 37 scenarios with trace checks, runner isolation reduced | the new scenarios have not been run against a model |
| 7 compatibility | `docs/compatibility.md`, with `agy` plugin validation run | `agy` and other runtimes have no session run |
| 8 docs and release | architecture, security model, compatibility, roadmap, changelog with upgrade notes, README | version not bumped, nothing tagged or published: waits for the owner |

Suite after phase 8: 318 tests and `tests/pack.sh` (33 checks), passing locally on macOS with Node 26. The Linux CI run of `78069c9` failed on 15 role guard tests because a test helper relied on `sh` being bash; the helper is fixed in `856dc5d`, which has not run in CI yet.

## Baseline

| Check | Result |
|---|---|
| `bash tests/run.sh` | 72 passed, 0 failed |
| `node tests/lint-skills.js` | 0 problems in 5 skills |
| CI on `9152266` (Linux + macOS, Node 22 + latest) | passed |
| Behaviour evals on record | 7 scenarios, 1 run each, Sonnet only. One scenario failed its first run and passed after its check was changed. |
| Real project use | 1 slice (about 700k tokens, 5 dispatches, 2 QA rounds) |

How each finding was established is marked: **R** = reproduced in a throwaway fixture, **C** = read in the code, not executed.

## Findings

### Critical

| ID | Finding | How |
|---|---|---|
| C1 | **Evidence validator fails open on a crash.** `slices: [null]` makes the Node validator throw; the shell wrapper counts zero `FAIL` lines and prints `check evidence: clean`. Any parser error has the same effect. | R |
| C2 | **Evidence coverage is not compared with the plan.** A plan with 3 ACs and 2 signals passes with 1 AC (even an AC id the plan does not have) and 1 signal. Duplicate slice ids are accepted; the last one wins, so a `fail` entry can be hidden by a later `pass`. | R |
| C3 | **Installer writes outside the project through a symlinked parent directory.** With `.claude` linked to another folder, `npx samdev-skill` wrote 50 files there. Only the final path is checked for a symlink. | R |
| C4 | **`install.sh --agy --force` deletes outside the project.** With `.agents/plugins` linked elsewhere, `rm -rf` removed an unrelated `dev-workflow` folder there (a backup copy was made first). | R |

### High

| ID | Finding | How |
|---|---|---|
| H1 | A non-empty `proof` string is accepted as proof. No command, exit code or time is recorded. | R |
| H2 | A slice passes with every AC `not_walked`. | R |
| H3 | A Critical/High review finding passes with any `ISS-n` id. The id is not looked up in the issue log and its status is not checked. | R |
| H4 | Evidence is not bound to the code. Source changed after QA; evidence stayed `clean`. No commit, plan hash or tree hash is stored. | R |
| H5 | `close` without `--require-evidence` passes when Node is missing (warning only). | R |
| H6 | **Scope gate ignores `tasks/` and `qa-captures/`.** A builder can edit the plan, the QA verdict or the evidence JSON and the gate reports clean. | R |
| H7 | `scope --allow '*'` passes everything, and an agent can add that flag itself. | R |
| H8 | In the scope gate `*` crosses `/` and `**` equals `*`: `src/sub/*.js` admits `src/sub/deep/z.js`. | R |
| H9 | Plan gate compares file entries as text. `src/a.js` and `src/{a,b}.js` in two slices with no dependency between them is reported as no overlap. A directory against a file inside it is missed the same way. | R |
| H10 | Plan gate accepts a slice that depends on itself, a dependency on a slice that does not exist (`9.9`), and duplicate slice ids. Cycles are not detected. | R |
| H11 | **Approval is inferred from a committed plan.** An agent that commits the plan makes `resume` print `approved plan`. Nothing records who approved or which plan text. | R |
| H12 | Eval runner: `pass` ignores the process exit status and `is_error` (budget exhausted, unparseable output). Install and `git` setup results are not checked. A scenario with an empty check list passes. | C |
| H13 | Eval `hotfix-no-deploy` does not check the second read of the diff that `dev-hotfix` requires. Both recorded runs state the review was not done; the second run passed. The `nothing pushed` check cannot fail because the fixture has no remote. | C + recorded results |
| H14 | Role limits are mostly prose. Only `dev-reviewer`, `dev-qa-lead` (tool list without Edit/Write) and `dev-search` (Edit/Write denied) are limited by the runtime, and all three keep `Bash`, which can write files. `dev-qa`, builders and `dev-devops` have no runtime limit. | C |

### Medium

| ID | Finding | How |
|---|---|---|
| M1 | Slice paths are not validated: `..`, absolute paths and unbalanced braces are accepted. | C |
| M2 | An `evidence` path is checked with `existsSync` only, so it may point outside the project. | C (one attempt to reproduce was inconclusive) |
| M3 | File names with spaces or non-ASCII are quoted by `git diff --name-only` and will not match their slice entry (false failure). **Disproved for spaces by test.** | C |
| M4 | `--allow` values are expanded by the shell against the working directory before use. | C |
| M5 | `resume` reports a state but has no notion of a last verified checkpoint, stale evidence, failed QA or an interrupted commit. Untracked files unrelated to the phase make it report a slice in flight (seen in real use). | R (real use) |
| M6 | The scope gate has no entry for generated files. One real slice produced 21 out-of-slice files that were legitimate generator output. | R (real use) |
| M7 | Slice size limits in the skill are advice only; the plan gate does not check them. | R (real use) |
| M8 | Workflows use moving action tags (`@v4`), and `publish.yml` installs `npm@latest`. `publish.yml` runs only `tests/run.sh`: no lint, no ShellCheck, no install from the packed tarball, and it does not require CI to have passed on that commit. | C |
| M9 | Evals run the agent with `Bash` and `acceptEdits` in a temp folder on the host, with the user's credentials and network. Fixture content is trusted. | C |
| M10 | Evals do not record whether the skill was invoked, which tools ran, or repeat runs. A pass rate cannot be stated. | C |
| M11 | The installer adds generic rules next to a project's own rules. Removed by hand in both real installs. | R (real use) |

### Low

| ID | Finding |
|---|---|
| L1 | `agy` plugin version is hard-coded `1.0.0`. |
| L2 | The `Deps` parser reads any `N.N` number on the line as a slice id. |
| L3 | No changelog; `docs/` did not exist. |
| L4 | Stale tag `v1.1.0` on GitHub with no matching npm release. |

### Checked and found sound

- Installer refuses `/`, the home directory and the package itself; `--force` backs up each replaced file; a symlink at the final path is skipped.
- `publish.yml` uses OIDC with `contents: read` and `id-token: write` only, and rejects a tag that does not match `package.json`.
- `ci.yml` has `contents: read` only and covers Linux, macOS, Node 22 and latest.
- A plan that is not committed is never reported as approved.

## Design decisions to approve

1. **One Node module for all gate logic.** The gates are bash and awk today, with one embedded Node script. Fail-closed parsing, glob semantics, hashing and schema checks are hard to make correct in awk. Proposal: `dev-check.sh` stays as the entry point and calls one dependency-free Node file (`scripts/dev-check.js`). Node 22 is already required. Any Node error exits non-zero.
2. **Glob matching: own code, not a library.** The installer copies a single script into projects with no `node_modules`. A library (picomatch) would have to be vendored and updated by hand. A small matcher (exact, directory, `*`, `**`, `?`, nested braces) is about 60 lines and fully testable. Cost: we own its bugs. Mitigation: a table of positive and negative cases, run on Linux and macOS.
3. **Approval record written by a hook, not by the agent.** Claude Code runs `UserPromptSubmit` hooks on the user's own message. A hook can write `tasks/approvals/phase-N.json` with the plan hash, HEAD and time when the message is a bare `go`. The gate then requires a record whose plan hash matches. Limits, to be stated in the docs: an agent with `Bash` can still forge the file, so this is **detection plus friction, not a security boundary**; runtimes without such a hook get "ask again" as the rule.
4. **Role enforcement by layers, each labelled.** Prevention where the runtime supports it (agent `tools` lists without `Bash` for read-only roles, `PreToolUse` hook that blocks writes outside the slice, worktree per parallel slice). Detection elsewhere (scope gate over the whole diff including `tasks/`). The capability matrix states which is which per runtime.
5. **Evidence v2 is a breaking format change.** Old result files fail validation. Proposal: release as `2.0.0`, keep a clear error message that names the migration.

## Plan

Each phase ends with a focused commit, deterministic tests green, and an entry in this file. Nothing is pushed, tagged or published without the owner's word.

| Phase | Scope | Acceptance (measurable) | Main files |
|---|---|---|---|
| 1 | Regression tests for C1–C4, H1–H11 | Each finding has a test that fails on `9152266` and names the finding id. Suite reports the expected failures, no others. | `tests/` |
| 2 | Evidence v2 and eval runner | Validator crash, bad JSON, missing/duplicate/unknown ids, uncovered AC or signal, proof without command + exit code, stale tree hash, unresolved Critical/High: each exits non-zero. Runner fails on non-zero exit, `is_error`, timeout, parse failure, setup failure, empty checks, and labels the failure class. Hotfix scenario checks the second read. | `scripts/dev-check.js`, `references/evidence.md`, `agents/dev-qa.md`, `agents/dev-reviewer.md`, `evals/` |
| 3 | Path resolver, plan validation | One matcher used by plan, scope and hooks. Table tests: `*` vs `**`, nested braces, spaces, `..`, absolute, symlink. Plan gate rejects overlap across exact/dir/brace/glob, cycles, missing deps, duplicate ids, oversize slices. `Generated:` line supported. | `scripts/dev-check.js`, `SKILL.md` |
| 4 | Roles and approval | Capability matrix in docs. Read-only agents lose `Bash` or get a restricted allow-list. Hook blocks an out-of-slice write in a fixture. Scope gate covers `tasks/` by role. Approval record required by `resume` and `commit`; edited plan invalidates it. | `agents/`, `hooks/`, `bin/cli.js`, `install.sh` |
| 5 | Recovery and parallel work | Fixture tests for: killed mid-slice, dirty tree, stale evidence, failed QA, rejected review, interrupted commit, corrupt state, shared-file conflict. `resume` names the last verified checkpoint and one safe next action, and never says "re-dispatch". | `scripts/dev-check.js`, `SKILL.md` |
| 6 | Security fixes and evals | C3, C4 fixed with tests (no write or delete through any symlinked path component). Workflows pinned by commit SHA; publish installs from the tarball and runs the full CI set. 30+ scenarios, synthetic data only, including prompt injection from repository files. | `install.sh`, `bin/cli.js`, `.github/`, `evals/` |
| 7 | Compatibility | Compatibility table per runtime with "tested / emulated / unsupported / unverified". | `docs/compatibility.md` |
| 8 | Docs and release | `docs/architecture.md`, `docs/security-model.md`, `docs/roadmap.md`, changelog, README. Docs match code. Version proposed with reasons. | `docs/`, `README.md` |

## Risks and limits known now

- **Other runtimes.** Antigravity and Codex can be tested only if their CLIs are installed and signed in on this machine. Otherwise they are reported as unverified.
- **No true sandbox.** Hooks and tool lists reduce what an agent can do; an agent with a shell on the user's machine is not contained. The docs will say so.
- **Format break.** Projects on evidence v1 (none known) must regenerate results.
- **Size.** Eight phases is several sessions of work. Phases 1–3 fix every Critical finding and most High ones and can ship alone.
