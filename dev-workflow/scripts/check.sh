#!/usr/bin/env bash
# Entry point for the dev-workflow gates. The checks live in the Node file next to this script
# (check.js in the package, dev-check.js in a project). Run from the project root.
# Usage: check.sh [plan|commit|close|scope <slice>|evidence|stamp|resume] [options]   (options: see the Node file)
# Exit 0 = clean, 1 = at least one FAIL or the gate could not run, 2 = usage error.
set -uo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
JS="$DIR/dev-check.js"; [ -f "$JS" ] || JS="$DIR/check.js"
# Fail closed: a gate that cannot run is a failed gate.
[ -f "$JS" ] || { echo "FAIL  gate script not found next to $0 (expected dev-check.js); reinstall with: npx samdev-skill --force"; exit 1; }
command -v node >/dev/null 2>&1 || { echo "FAIL  node not found: the gates need Node.js 22 or newer"; exit 1; }
exec node "$JS" "$@"
