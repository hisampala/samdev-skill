#!/usr/bin/env bash
# Mechanical gate checks for dev-workflow. Run from the project root.
# Usage: check.sh [plan|commit|close] [--plan <file>] [--issues <file>]
#   plan    every Goal block has 2-4 signals, every slice names an existing signal and its files,
#           no file shared by two slices of one phase unless one depends on the other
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
  # One awk pass: every Goal block has 2-4 signals + non-goals + guardrails; every slice names an
  # existing signal and lists files; a file shared by two slices of the SAME phase is fine only when
  # one depends on the other (directly or through other slices) - otherwise they could run in parallel.
  OUT=$(awk '
    function endgoal() { if (ing) { goals++
        if (sig<2 || sig>4) print "FAIL\tGoal block at line " gl " has " sig " signals (need 2-4)"
        if (!ng) print "FAIL\tGoal block at line " gl " lacks: Not this round"
        if (!mb) print "FAIL\tGoal block at line " gl " lacks: Must not break"
        lastsig=sig } ing=0 }
    function endslice() { if (sid!="" && !hasf) print "FAIL\tslice has no Files line: " stitle }
    /^## (Goal|เป้าหมาย)/ { endgoal(); ing=1; gl=NR; sig=0; ng=0; mb=0; next }
    /^#{1,3} / && !/^## (Goal|เป้าหมาย)/ { endgoal() }
    ing && /^[[:space:]]+[0-9]+\. / { sig++ }
    ing && /Not this round|ไม่ใช่เป้าหมาย/ { ng=1 }
    ing && /Must not break|ห้ามเสีย/ { mb=1 }
    /^### [0-9]+\.[0-9]+/ { endslice(); stitle=$0; sid=$2; hasf=0; n++; ids[n]=sid
        if ($0 !~ /signals? #[0-9]/) print "FAIL\tslice names no signal: " $0
        else { t=$0; while (match(t,/#[0-9]+/)) { v=substr(t,RSTART+1,RLENGTH-1)+0
                 if (lastsig && (v<1 || v>lastsig)) print "FAIL\tslice names signal #" v " but its Goal has " lastsig ": " $0
                 t=substr(t,RSTART+RLENGTH) } }
        next }
    /^#{1,3} / { endslice(); sid="" }
    sid!="" && /\*\*Files/ { hasf=1; t=$0
        while (match(t,/`[^`]+`/)) { f=substr(t,RSTART+1,RLENGTH-2); k=++nf[sid]; files[sid,k]=f; t=substr(t,RSTART+RLENGTH) } }
    sid!="" && /\*\*Deps/ { t=$0; while (match(t,/[0-9]+\.[0-9]+/)) { dep[sid,substr(t,RSTART,RLENGTH)]=1; t=substr(t,RSTART+RLENGTH) } }
    END { endgoal(); endslice()
      print "INFO\t" goals+0 " Goal block(s), " n+0 " slice(s)"
      if (!goals) print "FAIL\tno Goal block"
      if (!n) print "FAIL\tno slices (### N.x headings)"
      do { ch=0                                   # transitive closure of Deps
        for (a=1;a<=n;a++) for (b=1;b<=n;b++) if (dep[ids[a],ids[b]]) for (c=1;c<=n;c++)
          if (dep[ids[b],ids[c]] && !dep[ids[a],ids[c]]) { dep[ids[a],ids[c]]=1; ch=1 } } while (ch)
      for (a=1;a<=n;a++) for (b=a+1;b<=n;b++) { x=ids[a]; y=ids[b]
        px=x; sub(/\..*/,"",px); py=y; sub(/\..*/,"",py); if (px!=py) continue
        if (dep[x,y] || dep[y,x]) continue
        for (i=1;i<=nf[x];i++) for (j=1;j<=nf[y];j++) if (files[x,i]==files[y,j])
          print "FAIL\tfile in two slices with no Deps between them: " files[x,i] " -> " x " and " y } }' "$PLAN")
  printf '%s\n' "$OUT" | awk -F'\t' '$1=="INFO"{print "ok    " $2} $1=="FAIL"{print "FAIL  " $2}'
  FAILS=$((FAILS + $(printf '%s\n' "$OUT" | grep -c '^FAIL')))
  printf '%s\n' "$OUT" | grep -q '^FAIL.*two slices' || ok "no unordered file overlap inside a phase"
fi

if [ "$MODE" != plan ]; then
  STUBS=$(grep -rnIF "CONTRACT-STUB(" . --exclude='*check.sh' --exclude='*.md' --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=.claude --exclude-dir=.agents --exclude-dir=tasks --exclude-dir=docs --exclude-dir=dist --exclude-dir=vendor 2>/dev/null | cut -c1-160)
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
