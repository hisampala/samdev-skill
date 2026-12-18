# Adopting dev-workflow in a project

The skill is generic. Each project supplies its facts in `CLAUDE.md` (keep it short; link out). Paste and fill:

```md
## Workflow
Feature / phase / multi-file work → skill `dev-workflow` (Lead = main session). One-file / wording / known bug → fix directly.
Project memory (read before working): @docs/memory/index.md
Plan & tasks: tasks/plan.md + tasks/todo.md + tasks/qa/phase-N.md (archive: tasks/archive/)
Changelog: .changeset/ (feat/fix/security need an entry in the same commit)

## Commands
<dev>            # start services
<lint> <files>   # builder self-check
<typecheck>      # Lead only, one package at a time
<test:touched>   # touched + direct dependents
<e2e>            # browser specs
<db:generate && db:migrate && db:seed>

## Ownership (for file scopes)
BE: <server dirs, backend packages>
FE: <ui apps, ui package>
QA: *.test.*, e2e/**

## Non-negotiable rules
- <response envelope, validation lib>
- <soft delete / append-only tables>
- <no hard-coded business constants — data from DB/config>
- <sensitive data handling>
- <UI language / theme / copy rules>
- Deploy only on owner's word via <deploy path>; rollback does not undo <forward-only migrations>.
```

## Install
```bash
<skill-dir>/scripts/install.sh <project-dir>          # Claude Code: agents + rules -> .claude/, creates tasks/issues.md
<skill-dir>/scripts/install.sh <project-dir> --agy    # Antigravity agy: plugin -> .agents/plugins/dev-workflow/
<skill-dir>/scripts/install.sh <project-dir> --all    # both; existing files are kept unless --force
\1
npx samdev-skill <project-dir> --hooks            # + approval hook and role guard in .claude/settings.json (Claude Code)
<skill-dir>/scripts/install.sh <project-dir> --stack go   # server rule set: ts (default) | go | csharp | none
```
The agy plugin also carries the sibling skills (`dev-debug`, `dev-hotfix`, `dev-refactor`, `dev-retro`) when they sit next to this skill. The installer copies the gate script to `scripts/dev-check.sh` (`plan` | `commit` | `close`); wire `dev-check.sh commit` into a pre-commit hook if the project wants it enforced.
Then adjust `paths:` globs in `.claude/rules/*.md`. For `agy`, put the project facts below in `AGENTS.md` (it does not read `CLAUDE.md` or `.claude/`) and check with `agy plugin validate .agents/plugins/dev-workflow`. Without the rules, agents see none of the project rules.

## Folder skeleton

```
tasks/plan.md
tasks/todo.md
tasks/qa/
tasks/issues.md         # issue log — see rules/issue-log.md
tasks/archive/{plan,todo,qa}/
docs/memory/index.md
qa-captures/            # gitignore large binaries if needed
.changeset/README.md
.claude/rules/*.md      # path-scoped rules (api, frontend, db, testing, copy)
.claude/agents/*.md     # optional: backend / frontend / qa / devops agent definitions
```

## Optional agent definitions (`.claude/agents/`)
Create one file per role with frontmatter `name`, `description`, `model`. Body = standing rules only (scope, allowed dirs, self-check command, DONE format — see the agents in this skill). Slice facts go in each brief, never in the agent file.

## Optional search tools (used by `dev-search`)
- **SocratiCode** (MCP plugin, needs Docker): `codebase_index` once per project, keep the file watcher on (`codebase_watch`), list docs/tasks one file at a time as context artifacts. Without it `dev-search` runs in `rg` mode.
- **ruvector** (MCP `ruvector`, pinned version): recall in English; write memories only through the MCP tool (the CLI embeds with another provenance and locks the store); keep `ruvector.db` and `.ruvector/` out of git.
- Add a source entry-point map to `CLAUDE.md` / `AGENTS.md` (which folder holds routes, UI, schema, validation) — it is the fastest search aid of all.

## Optional token tools
`rtk` (shell output filter) and `caveman` (terse replies) are used when present — conditions in [token-tools.md](token-tools.md). Name the raw form of each gate command in `CLAUDE.md` / `AGENTS.md` if a hook rewrites commands (e.g. `rtk proxy bun test`).

## Optional UI craft skills
Install separately; dev-workflow uses them at fixed points — see [ui-craft.md](ui-craft.md). Neither installed → a short built-in list is used.
- [`ui-ux-pro-max`](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill) (MIT) — design data and design-system generator; needs `python3`. Claude Code: `/plugin marketplace add nextlevelbuilder/ui-ux-pro-max-skill` then `/plugin install ui-ux-pro-max@ui-ux-pro-max-skill`; other tools: `uipro init --ai <tool>`.
- [`unslop`](https://github.com/heydamir/unslop) (CC BY 4.0, by Damir Sokolovsky) — audit and redline. Claude Code: `claude plugin install unslop --marketplace heydamir/unslop`; agy: copy `skills/unslop` into `.agents/skills/`.
Say in `CLAUDE.md` / `AGENTS.md` where the design system lives (UI package, tokens file, or `design-system/<slug>/MASTER.md`) so nobody generates a second one.

## Tuning per project
- Machine weak (≤8 GB RAM)? keep "one typecheck / one test run / one browser at a time".
- No browser tooling? fall back to e2e specs + manual checklist in `tasks/qa/phase-N.md`.
- Solo small repo? Lead may build slices itself, but keep Goal → plan → go → QA → review → commit order.

## Installer safety
- Existing files are kept. `--force` overwrites, and first copies every file it replaces to `<project>/.samdev-backup/<timestamp>/` — add `.samdev-backup/` to `.gitignore`.
- `npx samdev-skill <project-dir> --diff` lists what differs between the installed copy and the package (changed, missing, local-only) and prints the diffs; it changes nothing. Run it before `--force`.
- The installer refuses the home directory, the filesystem root and the skill package itself, and never writes through a symlinked skill folder.

## CI gates
`--ci` copies a GitHub Actions workflow to `.github/workflows/dev-gates.yml`. Replace the placeholder commands with the project's lint, typecheck and test commands, then make the `gates` job a required status check on the main branch. From then on a red build blocks the merge no matter what an agent reported.
