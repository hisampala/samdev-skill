#!/usr/bin/env bash
# Install dev-workflow agents + rules into a project (default: current dir).
# Usage: install.sh [project-dir] [--force]   — existing files are kept unless --force.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${1:-$PWD}"; FORCE="${2:-}"
[ "$DEST" = "--force" ] && { DEST="$PWD"; FORCE="--force"; }
[ -d "$DEST" ] || { echo "no such dir: $DEST" >&2; exit 1; }
mkdir -p "$DEST/.claude/agents" "$DEST/.claude/rules" "$DEST/tasks/qa" "$DEST/tasks/archive"
for kind in agents rules; do
  for f in "$SRC/$kind"/*.md; do
    t="$DEST/.claude/$kind/$(basename "$f")"
    if [ -e "$t" ] && [ "$FORCE" != "--force" ]; then echo "keep   $t"; else cp "$f" "$t"; echo "copied $t"; fi
  done
done
[ -e "$DEST/tasks/issues.md" ] || printf '# Issue log\n\nFormat and rules: .claude/rules/issue-log.md\n' > "$DEST/tasks/issues.md"
echo "Next: adjust paths: globs in $DEST/.claude/rules/*.md, then paste the CLAUDE.md block from references/project-setup.md"
