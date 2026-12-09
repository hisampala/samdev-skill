#!/usr/bin/env bash
# Mechanical gate checks for dev-workflow. Run from the project root.
# Usage: check.sh [plan|commit|close] [--plan <file>] [--issues <file>]
#   plan    Goal block + signals, every slice names a signal, no file listed in two slices
#   commit  plan checks + no CONTRACT-STUB left in source
#   close   commit checks + no open Critical/High issue
# Exit 0 = clean, 1 = at least one FAIL. WARN never fails.
set -uo pipefail
MODE="${1:-plan}"; [ $# -gt 0 ] && shift
PLAN="tasks/plan.md"; ISSUES="tasks/issues.md"
while [ $# -gt 0 ]; do
  case "$1" in --plan) PLAN="$2"; shift 2 ;; --issues) ISSUES="$2"; shift 2 ;; *) echo "unknown arg: $1" >&2; exit 2 ;; esac
done
case "$MODE" in plan|commit|close) ;; *) echo "usage: check.sh [plan|commit|close]" >&2; exit 2 ;; esac
FAILS=0
fail() { echo "FAIL  $*"; FAILS=$((FAILS+1)); }
ok()   { echo "ok    $*"; }
warn() { echo "WARN  $*"; }

if [ ! -f "$PLAN" ]; then fail "$PLAN not found"; else
  # Goal block and its signals
  SIG=$(awk '/^## (Goal|เป้าหมาย)/{g=1;next} /^## /{g=0} g && /^[[:space:]]+[0-9]+\. /{n++} END{print n+0}' "$PLAN")
  if ! grep -Eq '^## (Goal|เป้าหมาย)' "$PLAN"; then fail "no Goal block in $PLAN"
  elif [ "$SIG" -lt 2 ] || [ "$SIG" -gt 4 ]; then fail "Goal has $SIG signals (need 2-4)"
  else ok "Goal block with $SIG signals"; fi
  for k in 'Not this round|ไม่ใช่เป้าหมาย' 'Must not break|ห้ามเสีย'; do
    grep -Eq "$k" "$PLAN" || fail "Goal block lacks: ${k%%|*}"
  done
  # Slices: each names a signal, an existing signal number, and has files
  SL=$(awk -v max="$SIG" '
    /^### /{ if (s!="" && !f) print "NOFILES\t" s; s=$0; f=0; n++
             if ($0 !~ /signals? #[0-9]/) print "NOSIGNAL\t" $0
             else { t=$0; while (match(t,/#[0-9]+/)) { v=substr(t,RSTART+1,RLENGTH-1)+0; if (v<1||v>max) print "BADSIGNAL\t" $0; t=substr(t,RSTART+RLENGTH) } } }
    s!="" && /\*\*Files/ {f=1}
    END{ if (s!="" && !f) print "NOFILES\t" s; print "COUNT\t" n+0 }' "$PLAN")
  N=$(printf '%s\n' "$SL" | awk -F'\t' '$1=="COUNT"{print $2}')
  [ "$N" -gt 0 ] && ok "$N slices" || fail "no slices (### headings) in $PLAN"
  printf '%s\n' "$SL" | awk -F'\t' '$1=="NOSIGNAL"{print "FAIL  slice names no signal: " $2} $1=="BADSIGNAL"{print "FAIL  slice names a signal that does not exist: " $2} $1=="NOFILES"{print "FAIL  slice has no Files line: " $2}'
  FAILS=$((FAILS + $(printf '%s\n' "$SL" | grep -Ec '^(NOSIGNAL|BADSIGNAL|NOFILES)')))
  # File overlap between slices
  OV=$(awk '
    /^### /{s=$0; sub(/^### /,"",s); sub(/ .*/,"",s)}
    s!="" && /\*\*Files/ { t=$0; while (match(t,/`[^`]+`/)) { p=substr(t,RSTART+1,RLENGTH-2); if ((p in own) && own[p]!=s) print p " -> " own[p] " and " s; else own[p]=s; t=substr(t,RSTART+RLENGTH) } }' "$PLAN")
  if [ -n "$OV" ]; then printf '%s\n' "$OV" | while IFS= read -r l; do echo "FAIL  file in two slices: $l"; done; FAILS=$((FAILS + $(printf '%s\n' "$OV" | wc -l)))
  else ok "no file listed in two slices"; fi
fi

if [ "$MODE" != plan ]; then
  STUBS=$(grep -rnI "CONTRACT-STUB" . --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=.claude --exclude-dir=.agents --exclude-dir=tasks --exclude-dir=docs --exclude-dir=dist --exclude-dir=vendor 2>/dev/null | cut -c1-160)
  if [ -n "$STUBS" ]; then printf '%s\n' "$STUBS" | sed 's/^/FAIL  stub left: /'; FAILS=$((FAILS + $(printf '%s\n' "$STUBS" | wc -l)))
  else ok "no CONTRACT-STUB in source"; fi
fi

if [ -f "$ISSUES" ]; then
  OPEN=$(grep -Ec '· open$' "$ISSUES" || true)
  BAD=$(grep -En '· (Critical|High) · open$' "$ISSUES" || true)
  if [ -n "$BAD" ]; then
    if [ "$MODE" = close ]; then printf '%s\n' "$BAD" | sed 's/^/FAIL  open Critical\/High: /'; FAILS=$((FAILS + $(printf '%s\n' "$BAD" | wc -l)))
    else printf '%s\n' "$BAD" | sed 's/^/WARN  open Critical\/High: /'; fi
  else ok "$OPEN open issues, none Critical/High"; fi
else warn "$ISSUES not found"; fi

[ "$FAILS" -eq 0 ] && { echo "check $MODE: clean"; exit 0; } || { echo "check $MODE: $FAILS problem(s)"; exit 1; }
