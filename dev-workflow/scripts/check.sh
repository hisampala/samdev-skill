#!/usr/bin/env bash
# Mechanical gate checks for dev-workflow. Run from the project root.
# Usage: check.sh <mode> [options]
#   plan              every Goal block has 2-4 signals, every slice names an existing signal and its files,
#                     no file shared by two slices of one phase unless one depends on the other
#   commit            plan checks + no CONTRACT-STUB left in source
#   close             commit checks + no open Critical/High issue + structured evidence (when present)
#   scope <slice>     every changed file belongs to the slice's Files list (agent boundary check)
#   evidence          tasks/qa/phase-N.result.json and phase-N.review.json are complete and all pass
#   resume            print where the phase stands (plan, ticks, uncommitted work, stubs, issues); never fails
# Options: --plan <file>  --issues <file>  --todo <file>  --phase <N>  --base <git-ref> (scope, default HEAD)
#          --allow <glob> (scope, repeatable)  --require-evidence (close fails when evidence files are absent)
# Exit 0 = clean, 1 = at least one FAIL, 2 = usage error. WARN never fails.
set -uo pipefail
MODE="${1:-plan}"; [ $# -gt 0 ] && shift
PLAN="tasks/plan.md"; ISSUES="tasks/issues.md"; TODO="tasks/todo.md"
SLICE=""; BASE="HEAD"; PHASE=""; REQUIRE=""; ALLOW=()
while [ $# -gt 0 ]; do
  case "$1" in
    --plan) PLAN="$2"; shift 2 ;; --issues) ISSUES="$2"; shift 2 ;; --todo) TODO="$2"; shift 2 ;;
    --phase) PHASE="$2"; shift 2 ;; --base) BASE="$2"; shift 2 ;; --allow) ALLOW+=("$2"); shift 2 ;;
    --slice) SLICE="$2"; shift 2 ;; --require-evidence) REQUIRE=1; shift ;;
    -*) echo "unknown arg: $1" >&2; exit 2 ;;
    *) if [ "$MODE" = scope ] && [ -z "$SLICE" ]; then SLICE="$1"; shift; else echo "unknown arg: $1" >&2; exit 2; fi ;;
  esac
done
case "$MODE" in plan|commit|close|scope|evidence|resume) ;; *) echo "usage: check.sh [plan|commit|close|scope <slice>|evidence|resume]" >&2; exit 2 ;; esac
FAILS=0
fail() { echo "FAIL  $*"; FAILS=$((FAILS+1)); }
ok()   { echo "ok    $*"; }
warn() { echo "WARN  $*"; }
STUB_EXCLUDES=(--exclude='*check.sh' --exclude='*.md' --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=.claude --exclude-dir=.agents --exclude-dir=tasks --exclude-dir=docs --exclude-dir=dist --exclude-dir=vendor --exclude-dir=.samdev-backup)
# Search top-level entries that do not start with a dot: tool state folders (.ruvector, .turbo, .cache ...) are not source.
stubs() { grep -rnIF "${STUB_EXCLUDES[@]}" -e "CONTRACT-STUB(" -- * 2>/dev/null | cut -c1-160; }
phase() { [ -n "$PHASE" ] && { echo "$PHASE"; return; }; sed -nE 's/^# Plan Phase ([0-9]+).*/\1/p' "$PLAN" 2>/dev/null | tail -1; }
slice_ids() { grep -E "^### $1\.[0-9]+" "$PLAN" 2>/dev/null | awk '{print $2}'; }
slice_files() { # one path per line; `a/{b,c}.go` is expanded, `**` is treated as `*` (which also crosses `/` here)
  awk -v s="$1" '
    function expand(p,   a, b, pre, post, n, parts, k) {
      a = index(p, "{"); if (!a) { gsub(/\*\*/, "*", p); print p; return }
      b = index(substr(p, a), "}"); if (!b) { print p; return }
      pre = substr(p, 1, a-1); post = substr(p, a+b); n = split(substr(p, a+1, b-2), parts, ",")
      for (k = 1; k <= n; k++) expand(pre parts[k] post)
    }
    /^#{1,3} /{on=($1=="###" && $2==s)}
    on && /\*\*Files/{t=$0; while(match(t,/`[^`]+`/)){expand(substr(t,RSTART+1,RLENGTH-2)); t=substr(t,RSTART+RLENGTH)}}' "$PLAN"; }
changed_files() { { git diff --name-only "$BASE" 2>/dev/null; git ls-files --others --exclude-standard 2>/dev/null; } | sort -u; }

# Structured evidence: QA and review results as JSON, so PASS/FAIL is checked by code, not by reading prose.
evidence() { # $1 = 1 when missing files must fail
  local ph qr rr out; ph=$(phase)
  [ -n "$ph" ] || { [ "$1" = 1 ] && fail "no '# Plan Phase N' heading in $PLAN (or pass --phase)" || warn "phase unknown, evidence not checked"; return; }
  qr="tasks/qa/phase-$ph.result.json"; rr="tasks/qa/phase-$ph.review.json"
  if [ ! -f "$qr" ] && [ ! -f "$rr" ]; then
    [ "$1" = 1 ] && fail "no structured evidence: $qr and $rr are missing" || warn "no structured evidence ($qr); close relies on prose only"; return; fi
  command -v node >/dev/null 2>&1 || { [ "$1" = 1 ] && fail "node not found, cannot validate evidence JSON" || warn "node not found, evidence JSON not validated"; return; }
  out=$(node -e '
    const fs=require("fs"); const [qr,rr,ph,sl]=process.argv.slice(1); const out=[];
    const F=m=>out.push("FAIL\t"+m), O=m=>out.push("OK\t"+m), want=sl.split(" ").filter(Boolean);
    const load=p=>{ if(!fs.existsSync(p)){F(p+" missing");return null}
      try{return JSON.parse(fs.readFileSync(p,"utf8"))}catch(e){F(p+" is not valid JSON: "+e.message);return null} };
    const index=(d,p)=>{ const by={}; if(String(d.phase)!==ph)F(p+": phase is "+d.phase+", plan phase is "+ph);
      if(!Array.isArray(d.slices))F(p+": slices must be an array"); else d.slices.forEach(s=>{by[s.id]=s}); return by };
    const q=load(qr); if(q){ const by=index(q,qr);
      for(const id of want){ const s=by[id]; if(!s){F(qr+": no result for slice "+id);continue}
        if(s.verdict!=="pass")F(qr+": slice "+id+" verdict is "+JSON.stringify(s.verdict)+" (need \"pass\")");
        if(!Array.isArray(s.acs)||!s.acs.length){F(qr+": slice "+id+" lists no ACs");continue}
        for(const a of s.acs){ const w=qr+": slice "+id+" "+(a.id||"AC ?");
          if(a.verdict!=="pass"&&a.verdict!=="not_walked")F(w+" verdict is "+JSON.stringify(a.verdict));
          if(a.verdict==="not_walked"&&!String(a.reason||"").trim())F(w+" is not_walked without a reason");
          if(a.verdict==="pass"&&!String(a.proof||"").trim())F(w+" has no proof");
          if(a.evidence&&!fs.existsSync(a.evidence))F(w+" evidence path does not exist: "+a.evidence); } }
      if(!Array.isArray(q.signals)||!q.signals.length)F(qr+": no signals listed");
      else for(const g of q.signals){ if(g.verdict!=="pass")F(qr+": signal #"+g.n+" verdict is "+JSON.stringify(g.verdict));
        if(!String(g.proof||"").trim())F(qr+": signal #"+g.n+" has no proof"); }
      O(qr+": "+want.length+" slice(s), "+(q.signals||[]).length+" signal(s) read"); }
    const r=load(rr); if(r){ const by=index(r,rr);
      for(const id of want){ const s=by[id]; if(!s){F(rr+": no review for slice "+id);continue}
        if(s.verdict!=="approve")F(rr+": slice "+id+" verdict is "+JSON.stringify(s.verdict)+" (need \"approve\")");
        for(const f of (s.findings||[])){ if(!f.severity||!String(f.summary||"").trim())F(rr+": slice "+id+" has a finding without severity or summary");
          if(/^(Critical|High)$/.test(f.severity||"")&&!/^ISS-[0-9]+$/.test(f.issue||""))F(rr+": slice "+id+" "+f.severity+" finding has no ISS-n id"); } }
      O(rr+": "+want.length+" slice(s) read"); }
    console.log(out.join("\n"));' "$qr" "$rr" "$ph" "$(slice_ids "$ph" | tr '\n' ' ')")
  printf '%s\n' "$out" | awk -F'\t' '$1=="OK"{print "ok    " $2} $1=="FAIL"{print "FAIL  " $2}'
  FAILS=$((FAILS + $(printf '%s\n' "$out" | grep -c '^FAIL')))
}

if [ "$MODE" = scope ]; then
  # Agent boundary: a dev agent may only touch the files its slice lists. Run before QA and before commit.
  [ -n "$SLICE" ] || { echo "usage: check.sh scope <slice-id> [--base <ref>] [--allow <glob>]" >&2; exit 2; }
  git rev-parse --git-dir >/dev/null 2>&1 || { fail "not a git repository"; echo "check scope: 1 problem(s)"; exit 1; }
  [ -f "$PLAN" ] || { fail "$PLAN not found"; echo "check scope: 1 problem(s)"; exit 1; }
  OWN=$(slice_files "$SLICE"); [ -n "$OWN" ] || fail "slice $SLICE not found in $PLAN or it lists no files"
  N=0
  while IFS= read -r f; do [ -n "$f" ] || continue
    case "$f" in tasks/*|qa-captures/*) continue ;; esac
    hit=""
    while IFS= read -r p; do [ -n "$p" ] || continue
      if [ "$f" = "$p" ]; then hit=1; elif [ "${p%/}" != "$p" ] && [ "${f#"$p"}" != "$f" ]; then hit=1
      else case "$p" in *\**) [[ $f == $p ]] && hit=1 ;; esac; fi
    done <<EOF
$OWN
$(printf '%s\n' ${ALLOW[@]+"${ALLOW[@]}"})
EOF
    if [ -n "$hit" ]; then N=$((N+1)); else fail "outside slice $SLICE: $f"; fi
  done <<EOF
$(changed_files)
EOF
  [ "$FAILS" -eq 0 ] && { ok "$N changed file(s), all inside slice $SLICE"; echo "check scope: clean"; exit 0; } || { echo "check scope: $FAILS problem(s)"; exit 1; }
fi

if [ "$MODE" = evidence ]; then
  evidence 1
  [ "$FAILS" -eq 0 ] && { echo "check evidence: clean"; exit 0; } || { echo "check evidence: $FAILS problem(s)"; exit 1; }
fi

if [ "$MODE" = resume ]; then
  # Recovery after a lost session or a stuck agent: rebuild state from files and git, guess nothing.
  PH=$(phase); echo "== dev-workflow state =="
  if [ ! -f "$PLAN" ]; then echo "plan      none ($PLAN missing)"; echo "next      L1: write the plan (Goal block first)"; exit 0; fi
  echo "plan      $PLAN  phase ${PH:-?}  $(grep -m1 -E '^Mode:' "$PLAN" || echo 'Mode: (not set)')"
  IDS=$(slice_ids "${PH:-0}"); TOTAL=$(printf '%s\n' "$IDS" | grep -c . || true)
  DONE=""; PEND=""
  for id in $IDS; do
    if grep -qE "^- \[[xX]\] $id( |$)" "$TODO" 2>/dev/null; then DONE="$DONE $id"; else PEND="$PEND $id"; fi
  done
  echo "slices    $TOTAL total · done:${DONE:- none} · pending:${PEND:- none}"
  NEXT=$(printf '%s\n' $PEND | head -1)
  APPROVED=""; DIRTY=""; SRC=""
  if git rev-parse --git-dir >/dev/null 2>&1; then
    git ls-files --error-unmatch "$PLAN" >/dev/null 2>&1 && [ -z "$(git status --porcelain -- "$PLAN")" ] && APPROVED=1
    DIRTY=$(changed_files); SRC=$(printf '%s\n' "$DIRTY" | grep -vE '^(tasks/|qa-captures/|$)' || true)
    echo "git       $(git rev-parse --abbrev-ref HEAD 2>/dev/null) · last: $(git log -1 --format='%h %s' 2>/dev/null | cut -c1-70)"
    echo "changes   $(printf '%s\n' "$DIRTY" | grep -c . || true) uncommitted file(s), $(printf '%s\n' "$SRC" | grep -c . || true) outside tasks/"
    printf '%s\n' "$SRC" | head -8 | sed '/^$/d; s/^/            /'
  else echo "git       not a repository"; fi
  ST=$(stubs); echo "stubs     $(printf '%s\n' "$ST" | grep -c . || true) CONTRACT-STUB line(s)"
  printf '%s\n' "$ST" | head -5 | sed '/^$/d; s/^/            /'
  for f in "tasks/qa/phase-$PH.md" "tasks/qa/phase-$PH.result.json" "tasks/qa/phase-$PH.review.json"; do [ -f "$f" ] && echo "evidence  $f"; done
  if [ -f "$ISSUES" ]; then echo "issues    $(grep -Ec '· open$' "$ISSUES" || true) open, $(grep -Ec '· (Critical|High) · open$' "$ISSUES" || true) Critical/High"; fi
  if [ -z "$APPROVED" ]; then echo "next      plan is not committed: treat it as NOT approved. Show it and wait for go (L2)."
  elif [ -n "$SRC" ] && [ -n "$NEXT" ]; then echo "next      slice $NEXT looks in flight (uncommitted source). Run: check.sh scope $NEXT, then finish QA and review. Do not re-dispatch the dev agent before reading its diff."
  elif [ -n "$SRC" ]; then echo "next      uncommitted source with every slice ticked: find its owner before touching it."
  elif [ -n "$ST" ]; then echo "next      contract stubs present and tree clean: slice ${NEXT:-?} is at the contract stage, dispatch its dev agents."
  elif [ -n "$NEXT" ]; then echo "next      start slice $NEXT (approved plan, clean tree)."
  else echo "next      every slice ticked: run check.sh close, then Phase close."; fi
  exit 0
fi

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
  STUBS=$(stubs)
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

[ "$MODE" = close ] && evidence "${REQUIRE:-0}"

[ "$FAILS" -eq 0 ] && { echo "check $MODE: clean"; exit 0; } || { echo "check $MODE: $FAILS problem(s)"; exit 1; }
