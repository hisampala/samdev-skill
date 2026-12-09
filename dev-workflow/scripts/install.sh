#!/usr/bin/env bash
# Install dev-workflow into a project.
# Usage: install.sh [project-dir] [--claude|--agy|--all] [--force]
#   --claude (default)  agents + rules -> .claude/        (Claude Code)
#   --agy               plugin -> .agents/plugins/dev-workflow/  (Antigravity `agy`)
#   --all               both
# Existing files are kept unless --force.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$PWD"; MODE="claude"; FORCE=""
for a in "$@"; do
  case "$a" in
    --claude) MODE="claude" ;; --agy) MODE="agy" ;; --all) MODE="all" ;;
    --force) FORCE=1 ;; -*) echo "unknown flag: $a" >&2; exit 1 ;; *) DEST="$a" ;;
  esac
done
[ -d "$DEST" ] || { echo "no such dir: $DEST" >&2; exit 1; }

put() { # put <src> <dest>
  if [ -e "$2" ] && [ -z "$FORCE" ]; then echo "keep   $2"; else mkdir -p "$(dirname "$2")"; cp "$1" "$2"; echo "copied $2"; fi
}

mkdir -p "$DEST/tasks/qa" "$DEST/tasks/archive"
[ -e "$DEST/tasks/issues.md" ] || printf '# Issue log\n\nFormat and rules: issue-log rule (.claude/rules/issue-log.md or the dev-workflow plugin rules)\n' > "$DEST/tasks/issues.md"

if [ "$MODE" = claude ] || [ "$MODE" = all ]; then
  for kind in agents rules; do
    for f in "$SRC/$kind"/*.md; do put "$f" "$DEST/.claude/$kind/$(basename "$f")"; done
  done
  echo "Claude Code: adjust paths: globs in $DEST/.claude/rules/*.md, then paste the CLAUDE.md block from references/project-setup.md"
fi

if [ "$MODE" = agy ] || [ "$MODE" = all ]; then
  P="$DEST/.agents/plugins/dev-workflow"; SK="$P/skills/dev-workflow"
  if [ -e "$P" ] && [ -z "$FORCE" ]; then
    echo "keep   $P (use --force to rebuild)"
  else
    rm -rf "$P"; mkdir -p "$SK" "$P/agents" "$P/rules"
    printf '{\n  "name": "dev-workflow",\n  "version": "1.0.0",\n  "description": "Lead-driven development workflow: goal-first plan, approval gate, vertical slices, BE/FE/QA subagents, issue log."\n}\n' > "$P/plugin.json"
    cp "$SRC/SKILL.md" "$SK/"; cp -R "$SRC/references" "$SRC/rules" "$SK/"
    # agy rejects Claude-only frontmatter (model tier names, comma-separated tools) and skips the agent.
    for f in "$SRC/agents"/*.md; do
      awk 'NR==1{print;next} !done && /^---$/{done=1} !done && /^(model|tools|disallowedTools):/{next} {print}' "$f" > "$P/agents/$(basename "$f")"
    done
    # agy has no path-scoped rules: keep the issue log always on, index the rest for on-demand reads.
    R=".agents/plugins/dev-workflow/skills/dev-workflow/rules"
    { cat "$SRC/rules/issue-log.md"
      printf '\n# Rules to read on demand\n\nBefore editing files of a kind below, read its rule file once per session (paths relative to the repository root):\n\n'
      printf -- '- server / API code -> `%s/api.md`, `%s/code-style.md`, `%s/security.md`\n' "$R" "$R" "$R"
      printf -- '- schema / migrations -> `%s/database.md`\n' "$R"
      printf -- '- UI code -> `%s/frontend.md`, `%s/ui-copy.md`\n' "$R" "$R"
      printf -- '- tests -> `%s/testing.md`\n' "$R"
      printf -- '- browser QA / evidence -> `%s/qa-captures.md`\n' "$R"
      printf '\nThe project instruction file (`AGENTS.md` / `GEMINI.md`) wins over these generic rules.\n'
    } > "$P/rules/AGENTS.md"
    echo "built  $P"
  fi
  echo "agy: check with \`agy plugin validate $P\`; project facts go in AGENTS.md (see references/project-setup.md)"
fi
