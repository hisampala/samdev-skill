#!/usr/bin/env bash
# Install dev-workflow into a project.
# Usage: install.sh [project-dir] [--claude|--agy|--all] [--stack ts|go|csharp|none] [--ci] [--force] [--backup-dir <dir>]
#   --claude (default)  agents + rules -> .claude/        (Claude Code)
#   --agy               plugin -> .agents/plugins/dev-workflow/  (Antigravity `agy`)
#   --all               both
#   --stack ts (default) | go | csharp | none   which server rule set (api, database, code-style, testing) to install
#   A rule file that differs from the package is kept even with --force; --rules --force replaces it.
#   --rules / --no-rules   generic rule files (frontend, security, ui-copy, stack rules): always / never.
#                       Default: installed, except into a project that already has rule files of its own.
#                       The rules the workflow itself reads (issue-log, qa-captures, safety-first) are always installed.
#   --ci                copy a GitHub Actions gate workflow -> .github/workflows/dev-gates.yml
# Existing files are kept unless --force. --force first copies every file it replaces into
# <project>/.samdev-backup/<timestamp>/ (or --backup-dir). Symlinked targets are never written through.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$PWD"; MODE="claude"; FORCE=""; STACK="ts"; NEXT=""; CI=""; BACKUP=""; RULESMODE="auto"
for a in "$@"; do
  if [ "$NEXT" = stack ]; then STACK="$a"; NEXT=""; continue; fi
  if [ "$NEXT" = backup ]; then BACKUP="$a"; NEXT=""; continue; fi
  case "$a" in
    --stack) NEXT=stack ;; --backup-dir) NEXT=backup ;; --ci) CI=1 ;; --stack=*) STACK="${a#--stack=}" ;;
    --claude) MODE="claude" ;; --agy) MODE="agy" ;; --all) MODE="all" ;;
    --rules) RULESMODE="all" ;; --no-rules) RULESMODE="core" ;;
    --force) FORCE=1 ;; -*) echo "unknown flag: $a" >&2; exit 1 ;; *) DEST="$a" ;;
  esac
done
[ -d "$DEST" ] || { echo "no such dir: $DEST" >&2; exit 1; }
DEST="$(cd "$DEST" && pwd -P)"
[ "$DEST" != "/" ] && [ "$DEST" != "$(cd "$HOME" 2>/dev/null && pwd -P)" ] || { echo "refusing to install into $DEST: pass a project directory" >&2; exit 1; }
case "$DEST/" in "$(cd "$SRC/.." && pwd -P)"/*) echo "refusing to install into the skill package itself: $DEST" >&2; exit 1 ;; esac
[ -n "$BACKUP" ] || BACKUP="$DEST/.samdev-backup/$(date +%Y%m%d-%H%M%S)"
[ "$STACK" = none ] || [ -d "$SRC/rules/$STACK" ] || { echo "unknown stack: $STACK (have: $(cd "$SRC/rules" && ls -d */ | tr -d / | tr '\n' ' ')none)" >&2; exit 1; }
# Rule files for this install: common ones + the chosen stack, flattened into one folder.
RULES=("$SRC/rules"/*.md); [ "$STACK" = none ] || RULES+=("$SRC/rules/$STACK"/*.md)
EXTRA=(); for s in dev-debug dev-hotfix dev-refactor dev-retro; do [ -f "$SRC/../$s/SKILL.md" ] && EXTRA+=("$s"); done

backup() { # backup <existing path>: keep a copy under $BACKUP at the same relative path
  local rel="${1#"$DEST"/}"; mkdir -p "$BACKUP/$(dirname "$rel")"; cp -R "$1" "$BACKUP/$rel"; echo "backup $BACKUP/$rel"
}
linked() { # linked <path below $DEST>: true when the path or any directory above it (below $DEST) is a symlink
  local rel="${1#"$DEST"/}" cur="$DEST" part IFS=/
  set -f; for part in $rel; do cur="$cur/$part"; if [ -L "$cur" ]; then set +f; return 0; fi; done; set +f; return 1
}
put() { # put <src> <dest>
  if linked "$2"; then echo "skip   $2 (symlink in the path, not written through)"; return; fi
  if [ -e "$2" ] && [ -z "$FORCE" ]; then echo "keep   $2"; return; fi
  if [ -e "$2" ]; then cmp -s "$1" "$2" && { echo "same   $2"; return; }; backup "$2"; fi
  mkdir -p "$(dirname "$2")"; cp "$1" "$2"; echo "copied $2"
}

if linked "$DEST/.samdev-backup" || linked "$BACKUP"; then echo "refusing: the backup folder $BACKUP is reached through a symlink" >&2; exit 1; fi
if linked "$DEST/tasks/qa" || linked "$DEST/tasks/archive"; then echo "skip   $DEST/tasks (symlink in the path, not written through)"
else mkdir -p "$DEST/tasks/qa" "$DEST/tasks/archive"; fi
put "$SRC/scripts/check.sh" "$DEST/scripts/dev-check.sh"; put "$SRC/scripts/check.js" "$DEST/scripts/dev-check.js"
linked "$DEST/scripts/dev-check.sh" || chmod +x "$DEST/scripts/dev-check.sh" 2>/dev/null || true
linked "$DEST/tasks/issues.md" || [ -e "$DEST/tasks/issues.md" ] || printf '# Issue log\n\nFormat and rules: issue-log rule (.claude/rules/issue-log.md or the dev-workflow plugin rules)\n' > "$DEST/tasks/issues.md"

if [ "$MODE" = claude ] || [ "$MODE" = all ]; then
  for f in "$SRC/agents"/*.md; do put "$f" "$DEST/.claude/agents/$(basename "$f")"; done
  # A project with rule files of its own keeps them as the only generic rules: ours would sit beside them and say
  # the same things differently. Rules of ours that are already installed are still updated.
  OWN=""; KNOWN=" $(cd "$SRC/rules" && ls ./*.md ./*/*.md | sed 's|.*/||' | tr '\n' ' ')"
  for f in "$DEST/.claude/rules"/*.md; do [ -e "$f" ] || continue; case "$KNOWN" in *" $(basename "$f") "*) ;; *) OWN=1 ;; esac; done
  SKIPPED=0
  for f in "${RULES[@]}"; do
    n="$(basename "$f")"; core=""; case "$n" in issue-log.md|qa-captures.md|safety-first.md) core=1 ;; esac
    if [ -z "$core" ] && { [ "$RULESMODE" = core ] || { [ "$RULESMODE" = auto ] && [ -n "$OWN" ] && [ ! -e "$DEST/.claude/rules/$n" ]; }; }; then SKIPPED=$((SKIPPED+1)); continue; fi
    # Rule files are meant to be edited by the project (paths: globs, house rules). --force alone never replaces
    # one that differs from the package; --rules --force does, with a backup like every other replaced file.
    if [ -n "$FORCE" ] && [ "$RULESMODE" != all ] && [ -e "$DEST/.claude/rules/$n" ] && ! cmp -s "$f" "$DEST/.claude/rules/$n"; then
      echo "kept    $DEST/.claude/rules/$n (edited in this project; --rules --force replaces it)"; continue
    fi
    put "$f" "$DEST/.claude/rules/$n"
  done
  if [ "$SKIPPED" -gt 0 ] && [ "$RULESMODE" = auto ]; then echo "rules   $SKIPPED generic rule file(s) not installed: this project has rule files of its own (add them with --rules)"
  elif [ "$SKIPPED" -gt 0 ]; then echo "rules   $SKIPPED generic rule file(s) not installed (--no-rules)"; fi
  echo "Claude Code: adjust paths: globs in $DEST/.claude/rules/*.md, then paste the CLAUDE.md block from references/project-setup.md"
fi

if [ "$MODE" = agy ] || [ "$MODE" = all ]; then
  P="$DEST/.agents/plugins/dev-workflow"; SK="$P/skills/dev-workflow"
  if linked "$P"; then echo "skip   $P (symlink in the path, not written through)"
  elif [ -e "$P" ] && [ -z "$FORCE" ]; then
    echo "keep   $P (use --force to rebuild)"
  else
    [ -e "$P" ] && backup "$P"
    rm -rf "$P"; mkdir -p "$SK" "$P/agents" "$P/rules"
    PV="$(sed -nE 's/^[[:space:]]*"version":[[:space:]]*"([0-9][^"]*)".*/\1/p' "$SRC/../package.json" 2>/dev/null | head -1)"
    printf '{\n  "name": "dev-workflow",\n  "version": "%s",\n  "description": "Lead-driven development workflow: goal-first plan, approval gate, vertical slices, BE/FE/QA subagents, issue log."\n}\n' "${PV:-0.0.0}" > "$P/plugin.json"
    cp "$SRC/SKILL.md" "$SK/"; cp -R "$SRC/references" "$SK/"; mkdir -p "$SK/rules"; cp "${RULES[@]}" "$SK/rules/"
    for s in ${EXTRA[@]+"${EXTRA[@]}"}; do mkdir -p "$P/skills/$s"; cp "$SRC/../$s/SKILL.md" "$P/skills/$s/"; done
    # agy rejects Claude-only frontmatter (model tier names, comma-separated tools) and skips the agent.
    for f in "$SRC/agents"/*.md; do
      awk 'NR==1{print;next} !done && /^---$/{done=1} !done && /^(model|tools|disallowedTools):/{next} {print}' "$f" > "$P/agents/$(basename "$f")"
    done
    # agy has no path-scoped rules: keep the safety check and the issue log always on, index the rest for on-demand reads.
    R=".agents/plugins/dev-workflow/skills/dev-workflow/rules"
    { cat "$SRC/rules/safety-first.md"; printf '\n'; cat "$SRC/rules/issue-log.md"
      printf '\n# Rules to read on demand\n\nBefore editing files of a kind below, read its rule file once per session (paths relative to the repository root):\n\n'
      if [ "$STACK" = none ]; then printf -- '- server / API code -> `%s/security.md`\n' "$R"
      else printf -- '- server / API code -> `%s/api.md`, `%s/code-style.md`, `%s/security.md`\n' "$R" "$R" "$R"
        printf -- '- schema / migrations -> `%s/database.md`\n' "$R"; fi
      printf -- '- UI code -> `%s/frontend.md`, `%s/ui-copy.md`\n' "$R" "$R"
      [ "$STACK" = none ] || printf -- '- tests -> `%s/testing.md`\n' "$R"
      printf -- '- browser QA / evidence -> `%s/qa-captures.md`\n' "$R"
      printf '\nThe project instruction file (`AGENTS.md` / `GEMINI.md`) wins over these generic rules.\n'
    } > "$P/rules/AGENTS.md"
    echo "built  $P"
  fi
  echo "agy: check with \`agy plugin validate $P\`; project facts go in AGENTS.md (see references/project-setup.md)"
fi

if [ -n "$CI" ]; then
  T="$SRC/templates/ci-$STACK.yml"; [ -f "$T" ] || T="$SRC/templates/ci-ts.yml"
  put "$T" "$DEST/.github/workflows/dev-gates.yml"
  echo "CI: edit the commands in .github/workflows/dev-gates.yml to match the project, then make the job a required check on the main branch"
fi
