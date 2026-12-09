# samdev-skill

Claude Code skills.

## Skills

| Skill | Use for |
|---|---|
| `dev-workflow` | Features, phases, multi-file changes: goal-first plan, approval gate, vertical slices, BE/FE/QA subagents, review, one commit per slice, issue log |
| `dev-debug` | A defect whose cause is unknown: reproduce → red test → mechanism → fix → verify |
| `dev-hotfix` | Urgent production fix: stabilise, smallest change, rollback ready, deploy only on the owner's word |
| `dev-refactor` | Behaviour-preserving restructure across many files: pin behaviour, small reversible steps, green at every commit |
| `dev-retro` | After a phase: measured cost, where the process slipped, one concrete change per lesson |

```
dev-workflow/
  SKILL.md        workflow (Lead)
  references/     goal block, plan templates, dispatch briefs, docs & memory, project setup
  agents/         dev-search, dev-backend, dev-frontend, dev-qa-lead, dev-qa, dev-reviewer, dev-devops
  rules/          common: frontend, ui-copy, qa-captures, security, issue-log
    ts/  go/      per stack: api, database, code-style, testing
  scripts/        install.sh, check.sh (plan / commit / close gate checks)
dev-debug/SKILL.md   dev-hotfix/SKILL.md   dev-refactor/SKILL.md   dev-retro/SKILL.md
```

### Install

```bash
git clone https://github.com/hisampala/samdev-skill.git
for s in dev-workflow dev-debug dev-hotfix dev-refactor dev-retro; do ln -s "$PWD/samdev-skill/$s" ~/.claude/skills/$s; done   # skills, all projects
samdev-skill/dev-workflow/scripts/install.sh <project-dir>               # Claude Code: agents + rules into one project
samdev-skill/dev-workflow/scripts/install.sh <project-dir> --stack go    # Go server rules instead of TypeScript (or --stack none)
samdev-skill/dev-workflow/scripts/install.sh <project-dir> --agy         # Antigravity agy: plugin in .agents/plugins/dev-workflow/
```

Then adjust the `paths:` globs in `<project-dir>/.claude/rules/*.md` and paste the `CLAUDE.md` block from `dev-workflow/references/project-setup.md`.

### Use

```
you:    วางแผนฟีเจอร์ <what you want>          # dev-workflow: Goal block + plan, then it stops
you:    go                                      # builds slice by slice: contract -> build -> QA -> review -> commit
you:    บั๊กนี้เกิดจากอะไร <symptom>             # dev-debug
you:    production พัง <symptom>                # dev-hotfix
you:    retro phase 3                           # dev-retro
```

Measured on a two-slice trial (one API slice, one page): 4 subagents, ~375k subagent tokens, 12 tests, one review finding fixed before commit. Small phases are cheaper in `solo` mode (Lead builds; one QA and one review dispatch).

Not exercised yet: a full run under `agy`, a phase with a database and migrations, a QA round that fails, `dev-debug` / `dev-hotfix` / `dev-refactor` on real work. No license file yet — all rights reserved until one is added.
