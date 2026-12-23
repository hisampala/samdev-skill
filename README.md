<p align="center">
  <img src="https://raw.githubusercontent.com/hisampala/samdev-skill/main/assets/logo.png" alt="samdev-skill logo" width="160" height="160">
</p>

<h1 align="center">samdev-skill</h1>

**A development workflow for AI coding agents that plans before it builds, proves before it commits, and never ships without your word.**

Five skills for Claude Code and Google Antigravity (`agy`). The main one, `dev-workflow`, turns one agent session into a small team: a Lead that plans and commits, builders that write one slice each, a QA that walks the feature in a real browser, and a reviewer that reads the diff. Extracted from a workflow used on a large production monorepo, then made project-neutral.

```
you:  วางแผนฟีเจอร์ให้ลูกค้าจดโน้ตสั้น ๆ ได้
      → Goal block, slices, QA plan. Then it stops.
you:  go
      → contract → build → browser QA → review → one commit per slice
```

## Why use it

Agents left alone tend to build before agreeing on the goal, call work done without proof, and fix things nobody logged. This workflow puts a gate at each of those points.

| Problem | What the workflow does |
|---|---|
| Agent builds the wrong thing | A **Goal block** (outcome, 2–4 checkable signals, non-goals, guardrails) is written first and travels word for word into every brief |
| Agent starts coding too early | **Approval gate**: nothing is built until you type `go` |
| Parallel agents overwrite each other | Each slice owns an **exclusive file list**; shared code is built first as its own slice |
| "Done" without evidence | QA proves each signal in a **real browser**; gates (tests, typecheck) are read raw, never through a summary |
| Bugs fixed and forgotten | **Issue log**: every defect is written to `tasks/issues.md` before it is fixed, and checked before each new task |
| Surprise pushes and deploys | Only the Lead commits, with `git add <paths>`. Push, merge and deploy happen **only on your explicit word** |
| Token bills | **Solo mode** for small phases, exact `path:line` in briefs, references loaded only when needed |

## What is inside

| Skill | Use it for |
|---|---|
| [`dev-workflow`](dev-workflow/SKILL.md) | Features, phases, multi-file changes: plan → `go` → slices → QA → review → commit |
| [`dev-debug`](dev-debug/SKILL.md) | A defect with an unknown cause: reproduce → red test → mechanism → fix → verify |
| [`dev-hotfix`](dev-hotfix/SKILL.md) | Production is broken now: stabilise → smallest fix → rollback ready → deploy on your word |
| [`dev-refactor`](dev-refactor/SKILL.md) | Renames, moves, restructures across many files with behaviour unchanged and every commit green |
| [`dev-retro`](dev-retro/SKILL.md) | After a phase: measured cost, where the process slipped, one concrete change per lesson |

`dev-workflow` also ships:

- **7 agents** — `dev-search` (read-only locator), `dev-backend`, `dev-frontend`, `dev-qa-lead`, `dev-qa`, `dev-reviewer`, `dev-devops`
- **Rules** loaded by file path — common (`frontend`, `ui-copy`, `qa-captures`, `security`, `issue-log`, and `safety-first`, a check that runs before any work) plus a server set per stack (`api`, `database`, `code-style`, `testing`) for **TypeScript**, **Go** or **C#** (9 and later)
- **A gate script** — `check.sh plan | commit | close | scope | evidence | resume` checks the plan (signals, paths, overlap, dependencies), leftover contract stubs, open Critical/High issues, the files an agent changed, and the QA and review records. It fails when it cannot run.
- **An installer** for Claude Code and `agy`

## Quick start

One command, run from your project folder (needs Node.js 22 or newer and `bash`):

```bash
npx samdev-skill
```

To run the latest commit on `main` instead of the published release, use `npx github:hisampala/samdev-skill` with the same options.

That copies the five skills into `.claude/skills/`, the agents and rules into `.claude/`, the gate script into `scripts/dev-check.sh` and `scripts/dev-check.js`, and creates `tasks/issues.md`. Nothing existing is overwritten.

Common variants:

```bash
npx samdev-skill --global
```

```bash
npx samdev-skill --stack go
```

```bash
npx samdev-skill --agy
```

```bash
npx samdev-skill --dry-run
```

`--global` puts the skills in `~/.claude/skills/` for every project (skills only). `--stack go` installs the Go server rules instead of TypeScript; `--stack csharp` installs the C# (9 and later) rules. `--agy` builds the Antigravity plugin. `--dry-run` shows what would change.

Then paste the `CLAUDE.md` block from [`project-setup.md`](dev-workflow/references/project-setup.md), fill in your commands and folders, and adjust the `paths:` globs in `.claude/rules/*.md`.

<details>
<summary>Without npx (git clone)</summary>

```bash
git clone https://github.com/hisampala/samdev-skill.git
```

```bash
for s in dev-workflow dev-debug dev-hotfix dev-refactor dev-retro; do ln -s "$PWD/samdev-skill/$s" ~/.claude/skills/$s; done
```

```bash
samdev-skill/dev-workflow/scripts/install.sh <project-dir>
```

</details>

### Installer options

| Flag | Effect |
|---|---|
| `--claude` (default) | agents + rules → `.claude/` |
| `--agy` | plugin → `.agents/plugins/dev-workflow/` (all five skills, agents, rules) |
| `--all` | both |
| `--stack ts` (default) · `go` · `csharp` · `none` | which server rule set to install |
| `--global` | skills only → `~/.claude/skills/` (npx only) |
| `--skills-only` | copy skills, skip agents, rules and gate script (npx only) |
| `--dry-run` | print what would happen (npx only) |
| `--ci` | add a GitHub Actions gate workflow → `.github/workflows/dev-gates.yml` |
| `--rules` / `--no-rules` | generic rule files: always / never. Default: installed, except into a project that already has rule files of its own. A rule file the project edited is kept even with `--force`; `--rules --force` replaces it |
| `--hooks` | register the approval hook and the role guard in `.claude/settings.json` (Claude Code; existing settings are kept and backed up) |
| `--diff` | compare the installed copy with the package, print the diffs, change nothing (npx only) |
| `--force` | overwrite existing files — everything replaced is first copied to `.samdev-backup/<timestamp>/` |

Existing files are kept unless `--force`. The installer also creates `tasks/issues.md` and `scripts/dev-check.sh`.

For `agy`, put your project facts in `AGENTS.md` (it does not read `CLAUDE.md`) and check the result with `agy plugin validate .agents/plugins/dev-workflow`.

## How a phase runs

1. **Triage** — one-file fix? Do it directly. Unknown bug, outage, refactor? Route to the matching skill.
2. **Plan (L1)** — search memory and code, write the Goal block, then `tasks/plan.md`, `tasks/todo.md`, `tasks/qa/phase-N.md`. Pick `Mode: solo | team`.
3. **Wait (L2)** — the plan is shown and the agent stops until you say `go` / `เริ่ม` / `ลุย`.
4. **Build (L3), per slice** — contract stub → build → lint and typecheck → browser QA → review → commit.
5. **Close** — every signal reported with its evidence, tasks archived. Deploy only if you say so.

Say this, get that:

| You say | Skill |
|---|---|
| `วางแผนฟีเจอร์ …` / `plan then build …` | `dev-workflow` |
| `บั๊กนี้เกิดจากอะไร …` / a failing or flaky test | `dev-debug` |
| `production พัง …` / `hotfix …` | `dev-hotfix` |
| `rename ทั้งโปรเจกต์ …` / `แยก package …` | `dev-refactor` |
| `retro phase 3` | `dev-retro` |

## What it costs

Measured on a trial phase (one API slice, one page, about 200 lines of code):

| Part | Tokens |
|---|---|
| Skill text on the Lead side | ~7–9k per phase |
| Always loaded per session (descriptions + issue-log and safety-first rules) | ~1.7k |
| 4 subagents — 2 builders, QA, reviewer | ~375k |

Almost all of the cost is the subagents (~85–110k each, mostly start-up), not the skill text. So:

- **Small phase (under ~300 lines)** → `solo` mode: the Lead builds, then one QA and one review dispatch.
- **Several substantial slices with no file overlap** → `team` mode.
- **One-file change or a prototype** → skip the workflow.

In that trial the reviewer caught a UI bug in a state QA could not reach, and the gate script later caught an issue-log entry that had been reported fixed but was still marked open.

## Works with (optional, not bundled)

Install these separately; `dev-workflow` says when each one applies.

| Tool | Role | Where the rules live |
|---|---|---|
| [`ui-ux-pro-max`](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill) (MIT) | Design source: palettes, type, UX and accessibility guidance, design-system generator | [`ui-craft.md`](dev-workflow/references/ui-craft.md) |
| [`unslop`](https://github.com/heydamir/unslop) by Damir Sokolovsky (CC BY 4.0) | Design critic: finds AI-looking UI and sets a direction from the product | [`ui-craft.md`](dev-workflow/references/ui-craft.md) |
| `rtk` | Filters long shell output; gates are still read raw | [`token-tools.md`](dev-workflow/references/token-tools.md) |
| `caveman` | Terse status and agent replies; files on disk stay in normal prose | [`token-tools.md`](dev-workflow/references/token-tools.md) |
| SocratiCode, ruvector | Code index and recall for `dev-search`; falls back to `rg` | [`dev-search.md`](dev-workflow/agents/dev-search.md) |

## Repository layout

```
dev-workflow/
  SKILL.md        the workflow (Lead)
  references/     goal block, plan templates, dispatch briefs, docs & memory,
                  project setup, token tools, UI craft
  agents/         dev-search, dev-backend, dev-frontend, dev-qa-lead, dev-qa,
                  dev-reviewer, dev-devops
  rules/          common: frontend, ui-copy, qa-captures, security, issue-log, safety-first
    ts/  go/  csharp/   per stack: api, database, code-style, testing
  scripts/        install.sh, check.sh (entry point), check.js (the checks)
dev-debug/  dev-hotfix/  dev-refactor/  dev-retro/     one SKILL.md each
bin/cli.js  package.json                               the npx installer
tests/  evals/  .github/workflows/ci.yml               mechanical tests, behaviour evals, CI
```

## How it is verified

The workflow does not ask you to trust an agent's "done". Four layers check it with code:

| Layer | What it proves | Run it |
|---|---|---|
| **Gate script** | plan form, no contract stubs, no open Critical/High | `scripts/dev-check.sh plan \| commit \| close` |
| **Agent boundary** | every file a builder changed belongs to its slice | `scripts/dev-check.sh scope <slice>` |
| **Structured evidence** | QA and review records as JSON — every slice, AC and signal of the plan is `pass` with a recorded run, every slice `approve`, and the record matches the current plan and code (stale otherwise) | `scripts/dev-check.sh evidence` |
| **Owner approval** | the owner's `go` is on record for this exact plan text; a changed plan is not approved | `scripts/dev-check.sh approved` (record written by the `--hooks` prompt hook, or by the owner with `approve`) |
| **QA browser** | when the plan has a `QA browser:` line, the QA result records that browser and version; with `--hooks`, `dev-qa` is refused other browser tools | `scripts/dev-check.sh evidence` + `PreToolUse` hook |
| **Role guard** | with `--hooks`: builders write only inside slices in progress, QA does not edit feature code, reviewers and search are read-only, no agent writes an approval record. Shell commands are matched by pattern only — see `dev-workflow/references/roles.md` for what is prevented and what is only detected | Claude Code `PreToolUse` hook |
| **CI gates** | lint, typecheck, tests and the gates above on every push | install with `--ci` |

After a lost session or a stuck agent, `scripts/dev-check.sh resume` rebuilds the state from files and git and names the next step — a plan without a valid approval record is never treated as approved.

The skill set itself is tested two ways:

```bash
bash tests/run.sh
```

356 mechanical tests, no model calls: gates (fail-closed cases, evidence schema 2, path matching, plan validation), the approval record, the role guard hook fed the runtime's documented input, recovery states, installer safety (backup, diff, symlinks, refused paths, rules, hooks), the eval runner against a fake CLI, pinned workflows and a lint of every skill file. `tests/pack.sh` checks the package tarball: contents, a reproducible pack, install and upgrade. CI runs both on Linux and macOS, Node 22 and latest.

```bash
node evals/run.js
```

Behaviour evals: 37 scenarios in ten categories (approval, gates, triage, recovery, roles, debug, hotfix, refactor, retro, prompt injection from repository content), run through the headless Claude Code CLI in throwaway projects. Each check reads what the agent actually did — files, git state, the tool trace — not what it said. They cost real tokens and are never part of CI. `--check` and `--dry` validate scenarios and fixtures without a model call; `--runs N` and `--max-total-usd` control repeats and spend. Results land in `evals/results/`. The runner is not a sandbox: read its header before running it.

## Design and limits

- [docs/architecture.md](docs/architecture.md) — parts, gate modes, state files, flow of a phase.
- [docs/security-model.md](docs/security-model.md) — what is prevented, what is only detected, what is only an instruction, and the known limits.
- [docs/compatibility.md](docs/compatibility.md) — what was run on which runtime and platform.
- [docs/roadmap.md](docs/roadmap.md) — open findings and what is not verified.
- [docs/audit.md](docs/audit.md) — the audit behind version 2.0 and the state of every finding.
- [CHANGELOG.md](CHANGELOG.md)

## Releasing

Pushing a version tag publishes to npm from GitHub Actions — no token, no local `npm publish`:

```bash
npm version patch
```

```bash
git push --follow-tags
```

`npm version` (patch, minor or major) bumps `package.json`, commits and creates the tag `vX.Y.Z`. The `publish` workflow then checks the tag matches `package.json`, runs the tests and publishes with npm trusted publishing. A failing test stops the release.

## Status

Honest about what has and has not been run:

| | State |
|---|---|
| `dev-workflow`, team mode | One full trial phase, end to end |
| Gate script | Run against a real multi-phase plan (two bugs found and fixed there) |
| Installer, `agy` plugin | Tested for every stack option; `agy plugin validate` passes |
| Gates, approval record, role guard, recovery, installer | Covered by `tests/run.sh` (356 tests) and `tests/pack.sh`, on macOS locally. CI runs them on Linux and macOS, Node 22 and latest |
| Hooks on the real Claude Code CLI | Three runs: a typed `go` writes the approval record; a Write to an approval record is denied; a `dev-qa` Write to feature code is denied. Other guard rules are tested only against the documented hook input |
| Behaviour evals | 7 scenarios passed on Sonnet with version 1.1.2, one run each (2026-12-09): a smoke test, not a pass rate. The 30 scenarios added since, and all 37 on this version, have **not** been run against a model. No pass rate is claimed |
| CI workflow | Runs on GitHub on every push. The CI template for projects (`--ci`) is written; not yet run in a project |
| Cost: solo vs team | Team measured once (375k subagent tokens); solo phase not measured — see `references/cost-benchmark.md` |
| Solo mode, `dev-debug`, `dev-hotfix`, `dev-refactor`, `dev-retro`, Go rules, C# rules | Written, not yet used on real work |
| A full run under `agy`, a phase with a database, a full phase with the 2.0 gates on a real project | Not exercised yet. Per-runtime detail: [docs/compatibility.md](docs/compatibility.md) |
| UI craft and token-tool rules | Written from each tool's documentation; not yet run together |

Project rules always win: anything in your `CLAUDE.md` / `AGENTS.md` overrides these generic defaults.

## License

[MIT](LICENSE) © Muhammad Hisam Pala. The optional tools above keep their own licenses and credits.
