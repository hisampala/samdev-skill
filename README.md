# samdev-skill

Claude Code skills.

## dev-workflow

Lead-driven development workflow for any project: goal-first planning, approval gate, vertical slices, BE/FE/QA subagents, real-browser QA, review, one commit per slice, issue log.

```
dev-workflow/
  SKILL.md        workflow (Lead)
  references/     goal block, plan templates, dispatch briefs, docs & memory, project setup
  agents/         dev-search, dev-backend, dev-frontend, dev-qa-lead, dev-qa, dev-reviewer, dev-devops
  rules/          api, database, frontend, ui-copy, testing, qa-captures, code-style, security, issue-log
  scripts/        install.sh
```

### Install

```bash
git clone https://github.com/hisampala/samdev-skill.git
ln -s "$PWD/samdev-skill/dev-workflow" ~/.claude/skills/dev-workflow     # skill, all projects
samdev-skill/dev-workflow/scripts/install.sh <project-dir>               # Claude Code: agents + rules into one project
samdev-skill/dev-workflow/scripts/install.sh <project-dir> --agy         # Antigravity agy: plugin in .agents/plugins/dev-workflow/
```

Then adjust the `paths:` globs in `<project-dir>/.claude/rules/*.md` and paste the `CLAUDE.md` block from `dev-workflow/references/project-setup.md`.
