#!/usr/bin/env bash
# Package check: what `npm publish` would ship is complete, reproducible, and installs and upgrades from the tarball.
# No model calls. The upgrade step downloads the last published version from npm; skip it with SKIP_UPGRADE=1.
# Usage: bash tests/pack.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0; ok() { echo "ok      $*"; }; bad() { echo "not ok  $*"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1
VER="$(node -p "require('./package.json').version")"
mkdir -p "$TMP/a" "$TMP/b"
npm pack --silent --pack-destination "$TMP/a" >/dev/null || { bad "npm pack failed"; exit 1; }
npm pack --silent --pack-destination "$TMP/b" >/dev/null || { bad "second npm pack failed"; exit 1; }
TGZ="$TMP/a/samdev-skill-$VER.tgz"
[ -f "$TGZ" ] && ok "tarball is named for package.json version $VER" || { bad "expected $TGZ"; exit 1; }
sum() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
[ "$(sum "$TGZ")" = "$(sum "$TMP/b/samdev-skill-$VER.tgz")" ] && ok "two packs of the same tree are byte-identical ($(sum "$TGZ" | cut -c1-16))" || bad "pack is not reproducible"
LIST="$(tar -tzf "$TGZ")"
for f in package/bin/cli.js package/dev-workflow/SKILL.md package/dev-workflow/scripts/check.sh package/dev-workflow/scripts/check.js package/dev-workflow/scripts/install.sh \
         package/dev-workflow/references/evidence.md package/dev-workflow/references/paths.md package/dev-workflow/references/roles.md \
         package/dev-debug/SKILL.md package/dev-hotfix/SKILL.md package/dev-refactor/SKILL.md package/dev-retro/SKILL.md package/LICENSE package/README.md; do
  printf '%s\n' "$LIST" | grep -qx "$f" && ok "ships $f" || bad "missing from the package: $f"; done
for d in package/tests/ package/evals/ package/.github/ package/docs/ package/.samdev-backup/ package/tasks/; do
  printf '%s\n' "$LIST" | grep -q "^$d" && bad "ships $d, which is not meant to be published" || ok "does not ship $d"; done
printf '%s\n' "$LIST" | grep -Eiq '(^|/)\.env|\.pem$|id_rsa|\.npmrc$' && bad "ships a file that looks like a secret" || ok "no secret-looking file in the package"
# install from the tarball, exactly as npx would after publish
# npm exec is run from a neutral folder: inside this repository npm resolves the name to the working copy and finds no bin.
nx() { (cd "$TMP" && npm exec --yes "$@"); }
P="$TMP/proj"; mkdir -p "$P"; (cd "$P" && git init -q)
nx --package "$TGZ" -- samdev-skill "$P" --stack none --hooks >"$TMP/install.log" 2>&1 && ok "installs from the tarball" || { bad "install from the tarball failed"; tail -5 "$TMP/install.log"; }
[ -f "$P/scripts/dev-check.js" ] && [ -f "$P/scripts/dev-check.sh" ] && ok "gate entry point and checks installed" || bad "gate script files missing after install"
(cd "$P" && bash scripts/dev-check.sh resume | grep -q "L1: write the plan") && ok "installed gate runs" || bad "installed gate does not run"
[ "$(ls "$P/.claude/skills" | wc -l | tr -d ' ')" = 5 ] && ok "five skills installed" || bad "expected five skills"
grep -q 'dev-check.js\\" hook' "$P/.claude/settings.json" 2>/dev/null && ok "hooks registered" || bad "hooks not registered"
# upgrade: the last published version first, then this tarball over it
if [ "${SKIP_UPGRADE:-}" = 1 ]; then echo "skip    upgrade from the published version (SKIP_UPGRADE=1)"
else
  U="$TMP/up"; mkdir -p "$U"; (cd "$U" && git init -q)
  PREV="$(npm view samdev-skill version 2>/dev/null | tail -1)"
  if [ -z "$PREV" ] || ! nx --package "samdev-skill@$PREV" -- samdev-skill "$U" --stack none >"$TMP/prev.log" 2>&1; then echo "skip    upgrade from the published version (could not fetch or run samdev-skill@${PREV:-?} from npm)"; tail -2 "$TMP/prev.log" 2>/dev/null
  else
    echo "local note" >> "$U/.claude/skills/dev-workflow/SKILL.md"
    nx --package "$TGZ" -- samdev-skill "$U" --stack none --force >"$TMP/up.log" 2>&1 && ok "upgrades over published $PREV with --force" || { bad "upgrade over $PREV failed"; tail -5 "$TMP/up.log"; }
    [ -f "$U/scripts/dev-check.js" ] && ok "upgrade adds the new gate file" || bad "upgrade did not add scripts/dev-check.js"
    grep -rqs "local note" "$U"/.samdev-backup/*/.claude/skills/dev-workflow/SKILL.md && ok "upgrade kept the project's edit in the backup" || bad "upgrade lost the project's edit"
    (cd "$U" && bash scripts/dev-check.sh resume >/dev/null) && ok "upgraded gate runs" || bad "upgraded gate does not run"
  fi
fi
echo; [ "$FAIL" -eq 0 ] && echo "package check: clean" || echo "package check: $FAIL problem(s)"; [ "$FAIL" -eq 0 ]
