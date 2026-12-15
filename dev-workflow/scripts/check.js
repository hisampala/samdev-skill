#!/usr/bin/env node
// Mechanical gate checks for dev-workflow. Run through check.sh / dev-check.sh from the project root.
// Usage: check.sh <mode> [options]
//   plan              Goal blocks, slices, path syntax, overlap between slices, dependencies
//   commit            plan checks + no CONTRACT-STUB left in source
//   close             commit checks + no open Critical/High issue + structured evidence (required)
//   scope <slice>     every changed file belongs to the slice (Files + Generated); protected files untouched
//   evidence          tasks/qa/phase-N.result.json and phase-N.review.json cover the plan and are current
//   stamp             print the evidence skeleton for the phase: ids from the plan, plan hash, file hashes
//   resume            print where the phase stands; never fails
//   approved          exit 0 when the phase has an owner approval record that matches the current plan
//   approve           owner only, from a terminal: write that record by hand (runtimes without a prompt hook)
//   hook              Claude Code hook entry (UserPromptSubmit: record a bare `go`; PreToolUse: guard writes)
// Options: --plan <file>  --issues <file>  --todo <file>  --phase <N>  --base <git-ref> (scope, default HEAD)
//          --allow <glob> (scope, repeatable)  --strict-size (plan: oversize slice fails instead of warns)
// Exit 0 = clean, 1 = at least one FAIL or any internal error, 2 = usage error. WARN never fails.
'use strict';
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const { spawnSync } = require('child_process');

let FAILS = 0, MODE = 'plan';
const fail = m => { console.log('FAIL  ' + m); FAILS++; };
const ok = m => console.log('ok    ' + m);
const warn = m => console.log('WARN  ' + m);
const usage = m => { console.error(m); process.exit(2); };
// Fail closed: a bug or an unexpected input in this script is a failed gate, never a clean one.
process.on('uncaughtException', e => { console.log('FAIL  internal error in the gate script: ' + (e && e.message || e)); console.log(`check ${MODE}: 1 problem(s)`); process.exit(1); });
const finish = () => { if (FAILS === 0) { console.log(`check ${MODE}: clean`); process.exit(0); } console.log(`check ${MODE}: ${FAILS} problem(s)`); process.exit(1); };

// ---------- arguments ----------
const argv = process.argv.slice(2);
if (argv.length && !argv[0].startsWith('-')) MODE = argv.shift();
const O = { plan: 'tasks/plan.md', issues: 'tasks/issues.md', todo: 'tasks/todo.md', phase: '', base: 'HEAD', allow: [], slice: '', strict: false };
while (argv.length) {
  const a = argv.shift();
  const val = () => { if (!argv.length) usage(`usage: ${a} needs a value`); return argv.shift(); };
  if (a === '--plan') O.plan = val(); else if (a === '--issues') O.issues = val(); else if (a === '--todo') O.todo = val();
  else if (a === '--phase') O.phase = val(); else if (a === '--base') O.base = val(); else if (a === '--allow') O.allow.push(val());
  else if (a === '--slice') O.slice = val(); else if (a === '--strict-size') O.strict = true; else if (a === '--role') O.role = val();
  else if (a === '--require-evidence') { /* kept for old callers: close always requires evidence now */ }
  else if (a.startsWith('-')) usage(`unknown arg: ${a}`);
  else if (MODE === 'scope' && !O.slice) O.slice = a; else usage(`unknown arg: ${a}`);
}
if (!['plan', 'commit', 'close', 'scope', 'evidence', 'stamp', 'resume', 'approved', 'approve', 'hook'].includes(MODE)) usage('usage: check.sh [plan|commit|close|scope <slice>|evidence|stamp|resume|approved|approve]');

// ---------- paths: one resolver for plan, scope and evidence ----------
// Pattern language (documented in references/paths.md):
//   exact path `src/a.ts` · directory `src/lib/` (everything below) · `*` and `?` inside one segment ·
//   `**` across segments · `{a,b}` lists, nested allowed. Always relative to the project root, `/` separators.
function badPath(p) {
  if (!p || !p.trim()) return 'empty';
  if (/[\0\n\r]/.test(p)) return 'control character';
  if (p.includes('\\')) return 'backslash (use /)';
  if (p.startsWith('/') || p.startsWith('~') || /^[A-Za-z]:/.test(p)) return 'absolute path';
  if (p.split('/').some(s => s === '..')) return 'path traversal (..)';
  return '';
}
function braces(p) { // `a/{b,c{d,e}}.x` -> every combination; throws on unbalanced braces
  const i = p.indexOf('{');
  if (i < 0) { if (p.includes('}')) throw new Error('unbalanced }'); return [p]; }
  if (p.slice(0, i).includes('}')) throw new Error('unbalanced }');
  let d = 0, j = -1;
  for (let k = i; k < p.length; k++) { if (p[k] === '{') d++; else if (p[k] === '}' && --d === 0) { j = k; break; } }
  if (j < 0) throw new Error('unbalanced {');
  const parts = []; let cur = '', dd = 0;
  for (const ch of p.slice(i + 1, j)) { if (ch === '{') dd++; if (ch === '}') dd--; if (ch === ',' && dd === 0) { parts.push(cur); cur = ''; } else cur += ch; }
  parts.push(cur);
  const out = [];
  for (const part of parts) for (const mid of braces(part)) for (const rest of braces(p.slice(j + 1))) out.push(p.slice(0, i) + mid + rest);
  return out;
}
const norm = p => p.replace(/^(\.\/)+/, '').replace(/\/{2,}/g, '/');
function expand(p) { // -> { list, error }
  const why = badPath(p); if (why) return { list: [], error: why };
  try { const list = braces(norm(p)); const bad = list.map(badPath).find(Boolean); return bad ? { list: [], error: bad } : { list, error: '' }; }
  catch (e) { return { list: [], error: e.message }; }
}
const isGlob = p => /[*?]/.test(p);
const rxCache = new Map();
function rx(p) { // one expanded pattern -> RegExp over a normalized relative path
  if (rxCache.has(p)) return rxCache.get(p);
  let s = '', dir = p.endsWith('/');
  for (let i = 0; i < p.length; i++) {
    const c = p[i];
    if (c === '*' && p[i + 1] === '*') { if (p[i + 2] === '/') { s += '(?:.*/)?'; i += 2; } else { s += '.*'; i += 1; } }
    else if (c === '*') s += '[^/]*';
    else if (c === '?') s += '[^/]';
    else s += c.replace(/[.+^${}()|[\]\\]/g, '\\$&');
  }
  const r = new RegExp('^' + s + (dir ? '.*' : '') + '$'); rxCache.set(p, r); return r;
}
const matches = (patterns, file) => patterns.some(p => rx(p).test(file));
function mayOverlap(a, b) { // can one path satisfy both expanded patterns? Exact for literals; conservative for two globs.
  const da = a.endsWith('/'), db = b.endsWith('/'), ga = isGlob(a), gb = isGlob(b);
  if (!ga && !gb) { if (da && db) return a.startsWith(b) || b.startsWith(a); if (da) return b.startsWith(a); if (db) return a.startsWith(b); return a === b; }
  if (!ga && !da) return rx(b).test(a);
  if (!gb && !db) return rx(a).test(b);
  const pre = p => { const i = p.search(/[*?]/); return i < 0 ? p : p.slice(0, i); };
  const suf = p => p.endsWith('/') ? '' : p.slice(Math.max(p.lastIndexOf('*'), p.lastIndexOf('?')) + 1);
  const pa = pre(a), pb = pre(b), sa = suf(a), sb = suf(b);
  if (!(pa.startsWith(pb) || pb.startsWith(pa))) return false;
  if (sa && sb && !(sa.endsWith(sb) || sb.endsWith(sa))) return false;
  return true;
}

// ---------- plan ----------
const read = f => { try { return fs.readFileSync(f, 'utf8'); } catch { return null; } };
const ticks = t => { const out = []; let m; const r = /`([^`]+)`/g; while ((m = r.exec(t))) out.push(m[1]); return out; };
function parsePlan(text) {
  const lines = text.split('\n'), plan = { goals: [], slices: [], phases: [] };
  let goal = null, slice = null, phase = null;
  const endSlice = n => { if (slice) { slice.end = n; slice = null; } };
  lines.forEach((line, i) => {
    const head = /^#{1,3} /.test(line), isGoal = /^## (Goal|เป้าหมาย)/.test(line);
    if (head) { if (goal) goal = null; endSlice(i); }
    const ph = /^# Plan Phase (\d+)/.exec(line);
    if (ph) { if (phase) phase.end = i; phase = { n: ph[1], start: i, end: lines.length }; plan.phases.push(phase); }
    if (isGoal) { goal = { line: i + 1, start: i, end: lines.length, signals: 0, ng: false, mb: false, phase: phase ? phase.n : '' }; plan.goals.push(goal); return; }
    if (goal) { goal.end = i + 1; if (/^\s+\d+\. /.test(line)) goal.signals++; if (/Not this round|ไม่ใช่เป้าหมาย/.test(line)) goal.ng = true; if (/Must not break|ห้ามเสีย/.test(line)) goal.mb = true; }
    const sl = /^### (\d+\.\d+)(?![\d.])/.exec(line);
    if (sl) { slice = { id: sl[1], phase: sl[1].split('.')[0], title: line, start: i, end: lines.length, files: [], generated: [], deps: [], acs: [], hasFiles: false,
        goal: plan.goals[plan.goals.length - 1] || null, signals: (line.match(/#\d+/g) || []).map(s => +s.slice(1)), namesSignal: /signals? #\d/.test(line) }; plan.slices.push(slice); return; }
    if (!slice) return;
    if (/\*\*Files/.test(line)) { slice.hasFiles = true; slice.files.push(...ticks(line)); }
    else if (/\*\*Generated/.test(line)) slice.generated.push(...ticks(line));
    else if (/\*\*Deps/.test(line)) slice.deps.push(...(line.replace(/\([^)]*\)/g, ' ').match(/(?<![\w.])\d+\.\d+(?![\w.])/g) || []));   // a note in brackets is not a slice id
    else if (/^\s*[-*]\s+\**AC-\d+/.test(line) || /\*\*AC[^*]*\*\*/.test(line)) for (const a of line.match(/\bAC-\d+\b/g) || []) if (!slice.acs.includes(a)) slice.acs.push(a);
  });
  plan.lines = lines; return plan;
}
const patternsOf = s => [...s.files, ...s.generated].flatMap(p => expand(p).list);
function phaseOf(plan) { if (O.phase) return String(O.phase); return plan.phases.length ? plan.phases[plan.phases.length - 1].n : ''; }
const sha = s => crypto.createHash('sha256').update(s).digest('hex');
function planHash(plan, ph) { // the text that defines scope: the phase's Goal block and every slice block. Other prose may change freely.
  const parts = [];
  for (const g of plan.goals) if (g.phase === ph) parts.push(plan.lines.slice(g.start, g.end).join('\n'));
  for (const s of plan.slices) if (s.phase === ph) parts.push(plan.lines.slice(s.start, s.end).join('\n'));
  return sha(parts.map(t => t.replace(/[ \t]+$/gm, '').trim()).join('\n\u0000\n'));
}
// ---------- QA browser ----------
// A plan may name the browser QA must use, on one line above the Goal:
//   QA browser: obscura                       one browser for every walk
//   QA browser: obscura, visual: playwright   one for behaviour walks, another for signals about how a screen looks
// A name is a word that appears in the browser tool's own name (mcp__obscura__…, mcp__playwright__…). No line = no rule.
function qaBrowsers(text) { // -> null | { walk?, visual? } | { error }
  const l = String(text).split('\n').find(x => /^QA browser:/i.test(x)); if (!l) return null;
  const parts = l.replace(/^QA browser:/i, '').split(/\s+[—–-]\s+|\s*\(/)[0].split(/[,;]/).map(x => x.trim()).filter(Boolean), out = {};
  if (!parts.length) return { error: 'no browser named' };
  for (const part of parts) { const m = /^(?:(walk|visual)\s*[:=]\s*)?([A-Za-z0-9_.-]+)$/i.exec(part); if (!m) return { error: `cannot read "${part}"` };
    const use = (m[1] || 'walk').toLowerCase(); if (out[use]) return { error: `${use} is named twice` }; out[use] = m[2]; }
  return out.walk ? out : { error: 'a visual browser needs a walk browser too' };
}
function checkPlan() {
  { const t0 = read(O.plan), qb = t0 === null ? null : qaBrowsers(t0); if (qb && qb.error) fail(`${O.plan}: the "QA browser:" line is not usable (${qb.error}). Write e.g. "QA browser: obscura" or "QA browser: obscura, visual: playwright"`); }
  const text = read(O.plan); if (text === null) { fail(`${O.plan} not found`); return null; }
  const plan = parsePlan(text), ids = plan.slices.map(s => s.id), seen = new Set();
  for (const g of plan.goals) {
    if (g.signals < 2 || g.signals > 4) fail(`Goal block at line ${g.line} has ${g.signals} signals (need 2-4)`);
    if (!g.ng) fail(`Goal block at line ${g.line} lacks: Not this round`);
    if (!g.mb) fail(`Goal block at line ${g.line} lacks: Must not break`);
  }
  for (const s of plan.slices) {
    if (seen.has(s.id)) fail(`slice id ${s.id} appears more than once`); seen.add(s.id);
    if (!s.namesSignal) fail(`slice names no signal: ${s.title}`);
    else if (s.goal && s.goal.signals) for (const v of s.signals) if (v < 1 || v > s.goal.signals) fail(`slice names signal #${v} but its Goal has ${s.goal.signals}: ${s.title}`);
    if (!s.hasFiles) fail(`slice has no Files line: ${s.title}`);
    for (const p of [...s.files, ...s.generated]) { const e = expand(p).error; if (e) fail(`slice ${s.id}: bad path \`${p}\`: ${e}`); }
    for (const d of s.deps) {
      if (d === s.id) fail(`slice ${s.id} depends on itself`);
      else if (!ids.includes(d) && d.split('.')[0] === s.phase) fail(`slice ${s.id} depends on ${d}, which is not in the plan`);
    }
    const nf = s.files.flatMap(p => expand(p).list).length;
    if (nf > 5 || s.acs.length > 3) (O.strict ? fail : warn)(`slice ${s.id} is large: ${nf} file entr${nf === 1 ? 'y' : 'ies'}, ${s.acs.length} AC(s) (guide: 1-5 files, at most 3 ACs); split it or accept the cost`);
  }
  ok(`${plan.goals.length} Goal block(s), ${plan.slices.length} slice(s)`);
  if (!plan.goals.length) fail('no Goal block');
  if (!plan.slices.length) fail('no slices (### N.x headings)');
  // dependencies: cycle detection, then transitive closure for the overlap rule
  const by = new Map(plan.slices.map(s => [s.id, s])), state = new Map();
  const visit = (id, trail) => {
    if (state.get(id) === 2) return; if (state.get(id) === 1) { fail(`dependency cycle: ${[...trail.slice(trail.indexOf(id)), id].join(' -> ')}`); return; }
    state.set(id, 1); for (const d of by.get(id).deps) if (by.has(d) && d !== id) visit(d, [...trail, id]); state.set(id, 2);
  };
  for (const id of by.keys()) visit(id, []);
  const reach = new Map(); const closure = id => { if (reach.has(id)) return reach.get(id); const r = new Set(); reach.set(id, r);
    for (const d of by.get(id).deps) if (by.has(d) && d !== id) { r.add(d); for (const x of closure(d)) r.add(x); } return r; };
  let overlaps = 0;
  for (let a = 0; a < plan.slices.length; a++) for (let b = a + 1; b < plan.slices.length; b++) {
    const x = plan.slices[a], y = plan.slices[b];
    if (x.phase !== y.phase || x.id === y.id || closure(x.id).has(y.id) || closure(y.id).has(x.id)) continue;
    const hit = new Set();
    for (const p of x.files.flatMap(f => expand(f).list)) for (const q of y.files.flatMap(f => expand(f).list)) if (mayOverlap(p, q)) hit.add(p === q ? p : `${p} and ${q}`);
    for (const h of hit) { overlaps++; fail(`${h.includes(' and ') ? 'paths in two slices can overlap' : 'file in two slices'} with no Deps between them: ${h} -> ${x.id} and ${y.id}`); }
  }
  if (!overlaps) ok('no unordered file overlap inside a phase');
  return plan;
}

// ---------- files, git, stubs, issues ----------
const git = args => spawnSync('git', ['-c', 'core.quotePath=false', ...args], { encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 });
const inRepo = () => git(['rev-parse', '--git-dir']).status === 0;
const SKIP_DIRS = new Set(['node_modules', 'tasks', 'docs', 'dist', 'vendor', 'qa-captures']);
function walk(dir, out, skip) { // relative paths below cwd; dot entries and skip dirs left out; symlinks never followed
  for (const e of fs.readdirSync(dir || '.', { withFileTypes: true })) {
    if (e.name.startsWith('.')) continue; const p = dir ? dir + '/' + e.name : e.name;
    if (e.isSymbolicLink()) continue;
    if (e.isDirectory()) { if (!skip.has(e.name)) walk(p, out, skip); } else if (e.isFile()) out.push(p);
  }
  return out;
}
function projectFiles() { // tracked + untracked-not-ignored when in git, else a plain walk
  if (inRepo()) { const r = git(['ls-files', '-co', '--exclude-standard', '-z']); if (r.status !== 0) throw new Error('git ls-files failed: ' + r.stderr.trim());
    return r.stdout.split('\0').filter(Boolean); }
  return walk('', [], new Set(['node_modules']));
}
function filesHash(patterns) { // content hash of every existing file the patterns cover
  const rows = [];
  for (const f of projectFiles().sort()) { if (!matches(patterns, f)) continue; let st; try { st = fs.lstatSync(f); } catch { continue; }
    rows.push(f + '\0' + (st.isSymbolicLink() ? 'link:' + fs.readlinkSync(f) : st.isFile() ? sha(fs.readFileSync(f)) : 'other')); }
  return sha(rows.join('\n'));
}
function stubs() {
  const out = [], own = new Set(['check.sh', 'check.js', 'dev-check.sh', 'dev-check.js']);
  for (const f of walk('', [], SKIP_DIRS)) {
    if (f.endsWith('.md') || own.has(path.basename(f))) continue;
    let st; try { st = fs.statSync(f); } catch { continue; } if (st.size > 2 * 1024 * 1024) continue;
    const buf = fs.readFileSync(f); if (buf.subarray(0, 8000).includes(0)) continue;
    buf.toString('utf8').split('\n').forEach((l, i) => { if (l.includes('CONTRACT-STUB(')) out.push(`${f}:${i + 1}:${l}`.slice(0, 160)); });
  }
  return out;
}
function issues() { // -> { text, open, bad[], byId }
  const text = read(O.issues); if (text === null) return null;
  const lines = text.split('\n'), byId = new Map(); let cur = null;
  lines.forEach((l, i) => { const m = /^### (ISS-\d+) · .* · ([^·]+)$/.exec(l);
    if (m) { cur = { id: m[1], line: i + 1, head: l, status: m[2].trim(), severity: (/· (Critical|High|Medium|Low) ·/.exec(l) || [])[1] || '', verified: false }; byId.set(m[1], cur); }
    else if (/^#{1,3} /.test(l)) cur = null; else if (cur && /^\s*-\s*Verified:\s*\S/.test(l)) cur.verified = true; });
  return { byId, open: lines.filter(l => /· open$/.test(l)).length, bad: lines.map((l, i) => [i + 1, l]).filter(([, l]) => /· (Critical|High) · open$/.test(l)) };
}

// ---------- evidence (schema 2) ----------
const VERDICT_AC = ['pass', 'fail', 'blocked', 'not_tested'], VERDICT_SLICE = ['pass', 'fail', 'blocked'];
function expected(plan, ph) {
  const slices = plan.slices.filter(s => s.phase === ph), goal = plan.goals.filter(g => g.phase === ph).pop() || (slices[0] && slices[0].goal) || null;
  return { slices, signals: goal ? goal.signals : 0, planHash: planHash(plan, ph), hashOf: s => filesHash(patternsOf(s)), phaseHash: () => filesHash(slices.flatMap(patternsOf)) };
}
function insideProject(p) { // existing file whose real path stays below the project root
  if (typeof p !== 'string' || badPath(p)) return false;
  try { const root = fs.realpathSync('.'), real = fs.realpathSync(p); return real === root || real.startsWith(root + path.sep); } catch { return false; }
}
function runsOk(runs, where) { // at least one recorded execution, the last one green, each with command, exit code and time
  if (!Array.isArray(runs) || !runs.length) { fail(`${where} is "pass" with no recorded run (need runs: [{cmd, exit, at}])`); return; }
  runs.forEach((r, i) => {
    if (!r || typeof r !== 'object') { fail(`${where} run ${i + 1} is not an object`); return; }
    if (typeof r.cmd !== 'string' || !r.cmd.trim()) fail(`${where} run ${i + 1} has no cmd`);
    if (!Number.isInteger(r.exit)) fail(`${where} run ${i + 1} has no integer exit code`);
    if (typeof r.at !== 'string' || Number.isNaN(Date.parse(r.at))) fail(`${where} run ${i + 1} has no valid time (at)`);
  });
  const last = runs[runs.length - 1]; if (last && Number.isInteger(last.exit) && last.exit !== 0) fail(`${where} is "pass" but its last run exited ${last.exit}`);
}
function loadJson(f) { const t = read(f); if (t === null) { fail(`${f} missing`); return null; }
  let d; try { d = JSON.parse(t); } catch (e) { fail(`${f} is not valid JSON: ${e.message}`); return null; }
  if (!d || typeof d !== 'object' || Array.isArray(d)) { fail(`${f} must be a JSON object`); return null; } return d; }
function header(d, f, ph, exp) {
  if (d.schema !== 2) fail(`${f}: schema is ${JSON.stringify(d.schema)}; this gate reads evidence schema 2 (run: check.sh stamp, see references/evidence.md)`);
  if (String(d.phase) !== ph) fail(`${f}: phase is ${d.phase}, plan phase is ${ph}`);
  if (d.plan_sha256 !== exp.planHash) fail(`${f}: plan_sha256 does not match the current plan (Goal or slices changed after this evidence was written): stale`);
  if (!Array.isArray(d.slices)) { fail(`${f}: slices must be an array`); return null; }
  const by = new Map(), want = new Set(exp.slices.map(s => s.id));
  d.slices.forEach((s, i) => {
    if (!s || typeof s !== 'object' || typeof s.id !== 'string') { fail(`${f}: slices[${i}] is not an object with an id`); return; }
    if (by.has(s.id)) { fail(`${f}: slice ${s.id} is listed more than once`); return; }
    if (!want.has(s.id)) { fail(`${f}: slice ${s.id} is not in the plan for phase ${ph}`); return; }
    by.set(s.id, s); });
  return by;
}
function evidence() {
  const text = read(O.plan); if (text === null) { fail(`${O.plan} not found`); return; }
  const plan = parsePlan(text), ph = phaseOf(plan);
  if (!ph) { fail(`no '# Plan Phase N' heading in ${O.plan} (or pass --phase)`); return; }
  const qr = `tasks/qa/phase-${ph}.result.json`, rr = `tasks/qa/phase-${ph}.review.json`;
  if (!fs.existsSync(qr) && !fs.existsSync(rr)) { fail(`no structured evidence: ${qr} and ${rr} are missing`); return; }
  const exp = expected(plan, ph); if (!exp.slices.length) { fail(`plan has no slices for phase ${ph}`); return; }
  const stale = (got, s, f) => { if (got !== exp.hashOf(s)) fail(`${f}: slice ${s.id} files_sha256 does not match the files on disk (code changed after this evidence was written): stale`); };
  const q = loadJson(qr), qb = qaBrowsers(text);
  if (qb && qb.error) fail(`${O.plan}: the "QA browser:" line is not usable (${qb.error})`);
  else if (q && qb) for (const [use, name] of Object.entries(qb)) { const b = q.browser && typeof q.browser === 'object' ? q.browser[use] : null;   // the walk was done in the browser the plan names
    if (!b || typeof b !== 'object') { fail(`${qr}: browser.${use} is missing: the plan requires ${name} for the ${use} walk`); continue; }
    if (String(b.name || '').toLowerCase() !== name.toLowerCase()) fail(`${qr}: browser.${use}.name is ${JSON.stringify(b.name)}; the plan requires ${JSON.stringify(name)}`);
    if (typeof b.version !== 'string' || !b.version.trim()) fail(`${qr}: browser.${use}.version is missing: record the version the browser reported`); }
  if (q) { const by = header(q, qr, ph, exp);
    if (by) for (const s of exp.slices) { const e = by.get(s.id); if (!e) { fail(`${qr}: no result for slice ${s.id}`); continue; }
      if (!VERDICT_SLICE.includes(e.verdict)) fail(`${qr}: slice ${s.id} has an unknown verdict ${JSON.stringify(e.verdict)}`);
      else if (e.verdict !== 'pass') fail(`${qr}: slice ${s.id} verdict is ${JSON.stringify(e.verdict)} (need "pass")`);
      stale(e.files_sha256, s, qr);
      if (!Array.isArray(e.acs)) { fail(`${qr}: slice ${s.id} acs must be an array`); continue; }
      const got = new Map();
      e.acs.forEach((a, i) => { const w = `${qr}: slice ${s.id} ${a && a.id || 'acs[' + i + ']'}`;
        if (!a || typeof a !== 'object' || typeof a.id !== 'string') { fail(`${w} is not an object with an id`); return; }
        if (got.has(a.id)) { fail(`${w} is listed more than once`); return; }
        if (s.acs.length && !s.acs.includes(a.id)) { fail(`${w} is not an AC of this slice in the plan`); return; }
        got.set(a.id, a);
        if (!VERDICT_AC.includes(a.verdict)) fail(`${w} has an unknown verdict ${JSON.stringify(a.verdict)}`);
        else if (a.verdict === 'pass') runsOk(a.runs, w);
        else fail(`${w} is ${a.verdict}${a.reason ? ' (' + String(a.reason).slice(0, 80) + ')' : ''}: every AC must be "pass" to close`);
        for (const p of [].concat(a.evidence || [])) if (!insideProject(p)) fail(`${w} evidence file is missing or outside the project: ${p}`); });
      if (!s.acs.length && !got.size) fail(`${qr}: slice ${s.id} lists no ACs`);
      for (const id of s.acs) if (!got.has(id)) fail(`${qr}: slice ${s.id} has no result for ${id}`); }
    if (!Array.isArray(q.signals)) fail(`${qr}: signals must be an array`);
    else { const seen = new Set();
      q.signals.forEach((g, i) => { const w = `${qr}: signal #${g && g.n}`;
        if (!g || typeof g !== 'object' || !Number.isInteger(g.n)) { fail(`${qr}: signals[${i}] is not an object with a number n`); return; }
        if (seen.has(g.n)) { fail(`${w} is listed more than once`); return; }
        if (g.n < 1 || g.n > exp.signals) { fail(`${w} is not a signal of the Goal (it has ${exp.signals})`); return; }
        seen.add(g.n);
        if (g.verdict !== 'pass') fail(`${w} verdict is ${JSON.stringify(g.verdict)} (need "pass")`); else runsOk(g.runs, w); });
      for (let n = 1; n <= exp.signals; n++) if (!seen.has(n)) fail(`${qr}: no result for signal #${n}`);
      if (q.files_sha256 !== exp.phaseHash()) fail(`${qr}: files_sha256 does not match the phase files on disk (code changed after the signals were checked): stale`); }
    ok(`${qr}: ${exp.slices.length} slice(s), ${exp.signals} signal(s) read`); }
  const r = loadJson(rr);
  if (r) { const by = header(r, rr, ph, exp), log = issues();
    if (by) for (const s of exp.slices) { const e = by.get(s.id); if (!e) { fail(`${rr}: no review for slice ${s.id}`); continue; }
      if (e.verdict !== 'approve') fail(`${rr}: slice ${s.id} verdict is ${JSON.stringify(e.verdict)} (need "approve")`);
      stale(e.files_sha256, s, rr);
      if (e.findings !== undefined && !Array.isArray(e.findings)) { fail(`${rr}: slice ${s.id} findings must be an array`); continue; }
      for (const f of e.findings || []) {
        if (!f || !['Critical', 'High', 'Medium', 'Low'].includes(f.severity) || !String(f.summary || '').trim()) { fail(`${rr}: slice ${s.id} has a finding without a valid severity or summary`); continue; }
        if (f.severity !== 'Critical' && f.severity !== 'High') continue;
        if (!/^ISS-\d+$/.test(f.issue || '')) { fail(`${rr}: slice ${s.id} ${f.severity} finding has no ISS-n id`); continue; }
        const it = log && log.byId.get(f.issue);
        if (!it) fail(`${rr}: slice ${s.id} ${f.severity} finding ${f.issue} is not in ${O.issues}`);
        else if (!/^(fixed|invalid)\b/.test(it.status)) fail(`${rr}: slice ${s.id} ${f.severity} finding ${f.issue} is "${it.status}" in ${O.issues} (need fixed)`);
        else if (it.status.startsWith('fixed') && !it.verified) fail(`${rr}: slice ${s.id} ${f.severity} finding ${f.issue} is fixed but has no "- Verified:" line`);
      } }
    ok(`${rr}: ${exp.slices.length} slice(s) read`); }
}
function stamp() { // skeleton QA and reviewer fill in: ids and hashes come from the plan and the files, not from memory
  const text = read(O.plan); if (text === null) usage(`usage: ${O.plan} not found`);
  const plan = parsePlan(text), ph = phaseOf(plan); if (!ph) usage(`usage: no '# Plan Phase N' heading in ${O.plan} (or pass --phase)`);
  const exp = expected(plan, ph);
  const qb = qaBrowsers(text), browser = qb && !qb.error ? { browser: Object.fromEntries(Object.entries(qb).map(([use, name]) => [use, { name, version: '' }])) } : {};
  console.log(JSON.stringify({ schema: 2, phase: ph, plan_sha256: exp.planHash, files_sha256: exp.phaseHash(), ...browser,
    slices: exp.slices.map(s => ({ id: s.id, files_sha256: exp.hashOf(s), acs: s.acs })), signals: exp.signals }, null, 2));
  process.exit(0);
}

// ---------- owner approval ----------
// A record that the owner said go for one phase and one plan text. Written by the UserPromptSubmit hook from the
// owner's own message, or by the owner in a terminal. Never by an agent. It binds the phase and the plan hash;
// a plan whose Goal or slices change afterwards is no longer approved.
const APPROVAL_SOURCES = ['user-prompt-hook', 'owner-terminal'];
const approvalFile = ph => `tasks/approvals/phase-${ph}.json`;
function approval(plan, ph) { // -> { state: 'valid' | 'missing' | 'stale' | 'bad', why, rec }
  const f = approvalFile(ph), t = read(f); if (t === null) return { state: 'missing', why: `no owner approval record (${f})` };
  let r; try { r = JSON.parse(t); } catch { return { state: 'bad', why: `${f} is not valid JSON` }; }
  if (!r || typeof r !== 'object' || r.schema !== 1 || String(r.phase) !== ph || !APPROVAL_SOURCES.includes(r.source) || typeof r.at !== 'string' || Number.isNaN(Date.parse(r.at)))
    return { state: 'bad', why: `${f} is not a valid approval record` };
  if (r.plan_sha256 !== planHash(plan, ph)) return { state: 'stale', why: `the plan's Goal or slices changed after the owner approved it (${f})`, rec: r };
  return { state: 'valid', why: '', rec: r };
}
function writeApproval(plan, ph, source, extra) {
  fs.mkdirSync('tasks/approvals', { recursive: true });
  const head = inRepo() ? git(['rev-parse', 'HEAD']).stdout.trim() : '';
  const rec = { schema: 1, phase: ph, plan_sha256: planHash(plan, ph), plan: O.plan, source, at: new Date().toISOString(), head, ...extra };
  fs.writeFileSync(approvalFile(ph), JSON.stringify(rec, null, 2) + '\n'); return rec;
}
function needApproval(plan, ph, how) { const a = approval(plan, ph); if (a.state !== 'valid') how(`phase ${ph} is not approved: ${a.why}. Show the plan and wait for the owner's go`); return a; }

// ---------- modes ----------
if (MODE === 'stamp') stamp();

// ---------- Claude Code hooks ----------
// UserPromptSubmit: the owner's own message, exactly `go` (or `approve`, เริ่ม, เริ่มงาน, ลุย; optionally `go 12` / `go phase 12`), records approval.
//   The event also fires for messages other sessions and background agents send, so only a message that is nothing
//   but the word counts; a report that merely contains it does not.
// PreToolUse: role guard. `agent_type` names the subagent making the call; no agent_type means the main session (Lead).
//   Writes through Write/Edit are prevented by path. Bash is matched by pattern: that is friction and detection, not a
//   boundary, because a shell can write files in ways no pattern list covers. references/roles.md states this.
const ROLE_OF = { 'dev-backend': 'builder', 'dev-frontend': 'builder', 'dev-devops': 'builder', 'dev-qa': 'qa', 'dev-qa-lead': 'readonly', 'dev-reviewer': 'readonly', 'dev-search': 'readonly' };
const QA_WRITES = ['tasks/qa/', 'tasks/issues.md', 'qa-captures/', '**/*.test.*', '**/*.spec.*', '**/*_test.*', '**/test_*', 'e2e/', '**/e2e/**', 'tests/', '**/tests/**', 'test/', '**/test/**', '**/__tests__/**', '**/testdata/**', '**/fixtures/**'];
const GIT_WRITE = /(^|[;&|(\s])git\s+(?:-[^\s]+\s+(?:\S+\s+)?)*(commit|push|add|reset|checkout|switch|merge|rebase|stash|restore|rm|mv|tag|clean|cherry-pick|revert|apply|am)\b/;
const SHELL_WRITE = /(^|[;&|(\s])(rm|mv|cp|tee|touch|mkdir|rmdir|chmod|chown|ln|truncate|dd|install)\s|\bsed\s+(-[a-zA-Z]*i|--in-place)|(^|[^0-9&>])>{1,2}\s*(?!\/dev\/null|&)[^\s&|;]/;
const APPROVAL_TOUCH = /tasks\/approvals|(?:dev-)?check\.(?:sh|js)["']?\s+(?:approve|hook)\b/;
const BROWSER_TOOL = /^mcp__.*(playwright|puppeteer|browser|chrome|obscura|selenium|webdriver)/i;
function guard(inp) { // -> reason to deny, or ''
  const role = inp.agent_type ? (ROLE_OF[inp.agent_type] || 'other') : 'lead', tool = inp.tool_name, ti = inp.tool_input || {}, who = inp.agent_type || 'the main session';
  // QA walks in the browser the plan names. Only the QA agent is held to it here: the Lead may open another browser to read documentation.
  if (role === 'qa' && BROWSER_TOOL.test(String(tool))) { const t = read(O.plan), qb = t === null ? null : qaBrowsers(t); if (!qb || qb.error) return '';
    const names = Object.values(qb); return names.some(n => String(tool).toLowerCase().includes(n.toLowerCase())) ? '' : `this project's QA browser is ${names.join(' / ')} (plan line "QA browser:"); ${tool} belongs to another browser. Use the named one, or report that it is not available`; }
  if (tool === 'Bash') { const c = String(ti.command || '');
    if (APPROVAL_TOUCH.test(c)) return 'approval records are written only from the owner\'s own go; no agent creates, edits or removes them';
    if (role === 'lead' || role === 'other') return '';
    if (GIT_WRITE.test(c)) return `${who} does not change git state: only the Lead stages and commits`;
    if (role === 'readonly' && SHELL_WRITE.test(c)) return `${who} is read-only: this command writes files`;
    return ''; }
  if (!['Write', 'Edit', 'MultiEdit', 'NotebookEdit'].includes(tool)) return '';
  const fp = ti.file_path || ti.notebook_path; if (typeof fp !== 'string' || !fp) return role === 'lead' ? '' : `${tool} without a file path`;
  const root = fs.realpathSync('.'), lexical = path.resolve(root, fp); let abs = lexical;
  for (let d = path.dirname(lexical), tail = [path.basename(lexical)]; ; tail.unshift(path.basename(d)), d = path.dirname(d)) {   // resolve the deepest existing directory
    try { abs = path.join(fs.realpathSync(d), ...tail); break; } catch { if (d === path.dirname(d)) break; } }
  const inside = abs === root || abs.startsWith(root + path.sep), rel = inside ? path.relative(root, abs).split(path.sep).join('/') : '';
  if (!inside && role !== 'lead' && role !== 'other' && lexical.startsWith(root + path.sep)) return `${who} writes only inside the project (${fp} is outside it: it leaves through a symlink)`;
  if (inside && matches(['tasks/approvals/'], rel)) return 'approval records are written only from the owner\'s own go; no agent creates, edits or removes them';
  if (role === 'lead' || role === 'other') return '';
  if (!inside) { const tmp = [require('os').tmpdir(), '/tmp', '/private/tmp'].map(d => { try { return fs.realpathSync(d); } catch { return d; } });
    return tmp.some(d => abs.startsWith(d + path.sep)) ? '' : `${who} writes only inside the project (${fp} is outside it)`; }
  if (matches(['scripts/dev-check.sh', 'scripts/dev-check.js', '.claude/settings.json', '.claude/settings.local.json', '.claude/agents/'], rel)) return `${who} does not edit the gate script, the hook settings or agent definitions`;
  if (role === 'readonly') return `${who} is read-only`;
  if (role === 'qa') return matches(QA_WRITES, rel) ? '' : `dev-qa writes tests, tasks/qa/, qa-captures/ and tasks/issues.md, not feature code (${rel}). Report the defect; a dev agent fixes it`;
  // builder
  if (matches([norm(O.plan), norm(O.todo), 'tasks/qa/', 'tasks/issues.md'], rel)) return `${who} does not edit the plan, the todo list, QA results or the issue log (${rel}); report it and the Lead writes it`;
  const text = read(O.plan); if (text === null) return '';
  const plan = parsePlan(text), todo = read(O.todo) || '';
  const active = plan.slices.filter(sl => approval(plan, sl.phase).state === 'valid' && !new RegExp('^- \\[[xX]\\] ' + sl.id.replace('.', '\\.') + '( |$)', 'm').test(todo));
  if (!active.length) return '';                       // no approved phase in progress: nothing to scope against (hotfix, debug, ad hoc)
  return matches(active.flatMap(patternsOf), rel) ? '' : `${rel} is outside every slice in progress (${active.map(sl => sl.id).join(', ')}). Stop and report: the Lead decides whether the plan changes`;
}
if (MODE === 'hook') {
  // A hook must not break the session it runs in: an internal error exits 1 (reported, not blocking). Only a positive match denies.
  process.removeAllListeners('uncaughtException');
  process.on('uncaughtException', e => { console.error('dev-check hook: ' + (e && e.message || e)); process.exit(1); });
  let inp; try { inp = JSON.parse(fs.readFileSync(0, 'utf8')); } catch { console.error('dev-check hook: stdin is not JSON'); process.exit(1); }
  const dir = process.env.CLAUDE_PROJECT_DIR || inp.cwd; if (dir) process.chdir(dir);
  if (inp.hook_event_name === 'UserPromptSubmit') {
    const m = /^(?:go|approve|เริ่มงาน|เริ่ม|ลุย)(?:\s+(?:phase\s*)?(\d+))?[\s.!]*$/i.exec(String(inp.prompt || '').trim());
    const text = m && read(O.plan);
    if (m && text) { const plan = parsePlan(text), ph = m[1] || phaseOf(plan);
      if (ph && plan.slices.some(sl => sl.phase === ph)) { const r = writeApproval(plan, ph, 'user-prompt-hook', { session_id: inp.session_id || '', prompt: String(inp.prompt).trim() });
        console.log(`dev-workflow: owner approval recorded for phase ${ph} (plan ${r.plan_sha256.slice(0, 12)}, ${approvalFile(ph)}). It covers development of this plan only: not push, merge, migration on shared data, or deploy.`); }
      else console.log(`dev-workflow: "${String(inp.prompt).trim()}" received, but ${O.plan} has no slices for phase ${ph || '?'}; no approval was recorded.`); }
    process.exit(0);
  }
  if (inp.hook_event_name === 'PreToolUse') {
    const why = guard(inp);
    if (why) console.log(JSON.stringify({ hookSpecificOutput: { hookEventName: 'PreToolUse', permissionDecision: 'deny', permissionDecisionReason: 'dev-workflow role guard: ' + why } }));
  }
  process.exit(0);
}

if (MODE === 'approved' || MODE === 'approve') {
  const text = read(O.plan); if (text === null) { fail(`${O.plan} not found`); finish(); }
  const plan = parsePlan(text), ph = phaseOf(plan); if (!ph) { fail(`no '# Plan Phase N' heading in ${O.plan} (or pass --phase)`); finish(); }
  if (MODE === 'approve') {
    // Only a person at a terminal. An agent's shell has no terminal on stdin, so this refuses there.
    if (!process.stdin.isTTY || !process.stdout.isTTY) { fail('approve is for the owner at a terminal; an agent never runs it. Ask the owner for go'); finish(); }
    const rec = writeApproval(plan, ph, 'owner-terminal', {}); ok(`phase ${ph} approved by the owner at ${rec.at} (plan ${rec.plan_sha256.slice(0, 12)})`); finish();
  }
  const a = needApproval(plan, ph, fail); if (a.state === 'valid') ok(`phase ${ph} approved (${a.rec.source}, ${a.rec.at}, plan ${a.rec.plan_sha256.slice(0, 12)})`);
  finish();
}

if (MODE === 'scope') {
  if (!O.slice) usage('usage: check.sh scope <slice-id> [--base <ref>] [--allow <glob>]');
  const allow = [];
  for (const a of O.allow) { const e = expand(a); if (e.error) usage(`usage: --allow ${a}: ${e.error}`);
    for (const p of e.list) { if (/^[*?\/.]*$/.test(p)) usage(`usage: --allow ${a} matches every file; name the paths`); allow.push(p); } }
  if (!inRepo()) { fail('not a git repository'); finish(); }
  const text = read(O.plan); if (text === null) { fail(`${O.plan} not found`); finish(); }
  const plan = parsePlan(text), found = plan.slices.filter(s => s.id === O.slice);
  if (found.length > 1) fail(`slice id ${O.slice} appears more than once in ${O.plan}`);
  const s = found[0], own = [];
  if (!s || !s.files.length) fail(`slice ${O.slice} not found in ${O.plan} or it lists no files`);
  else for (const p of [...s.files, ...s.generated]) { const e = expand(p); if (e.error) fail(`slice ${s.id}: bad path \`${p}\`: ${e.error}`); else own.push(...e.list); }
  if (s) needApproval(plan, s.phase, fail);
  const d = git(['diff', '--name-only', '-z', O.base]); if (d.status !== 0) { fail(`git diff against ${O.base} failed: ${d.stderr.trim().split('\n')[0]}`); finish(); }
  const u = git(['ls-files', '--others', '--exclude-standard', '-z']); if (u.status !== 0) { fail('git ls-files failed'); finish(); }
  const changed = [...new Set([...d.stdout.split('\0'), ...u.stdout.split('\0')].filter(Boolean))].sort();
  // Files that record decisions and verdicts. A dev agent never edits them; the Lead allows them by name when it runs the gate after QA.
  const protectedPaths = [norm(O.plan), norm(O.todo), 'tasks/qa/', 'tasks/approvals/'], root = fs.realpathSync('.');
  let n = 0;
  for (const f of changed) {
    if (matches(protectedPaths, f)) { if (matches(allow, f)) continue; fail(`protected file changed: ${f} (plan, todo, QA results and approvals are not a dev agent's to edit)`); continue; }
    if (f.startsWith('tasks/') || f.startsWith('qa-captures/')) continue;
    try { if (fs.lstatSync(f).isSymbolicLink()) { const real = fs.realpathSync(f); if (!(real + path.sep).startsWith(root + path.sep)) { fail(`symlink leaves the project: ${f}`); continue; } } } catch { /* deleted file */ }
    if (matches(own, f) || matches(allow, f)) n++; else fail(`outside slice ${O.slice}: ${f}`);
  }
  if (allow.length) console.log(`note  --allow in use: ${allow.join(', ')}`);
  if (FAILS === 0) ok(`${n} changed file(s), all inside slice ${O.slice}`);
  finish();
}

if (MODE === 'evidence') { evidence(); finish(); }

if (MODE === 'resume') {
  // Recovery after a lost session, a timed-out agent or an interrupted command. Rebuild the state from files and git,
  // name the last verified checkpoint and ONE safe next action. It reads; it never changes anything and never fails.
  const say = (k, v) => console.log(k.padEnd(10) + (k.length >= 10 ? ' ' : '') + v);
  console.log('== dev-workflow state ==');
  const text = read(O.plan);
  if (text === null) { say('plan', `none (${O.plan} missing)`); say('next', 'L1: write the plan (Goal block first)'); process.exit(0); }
  const plan = parsePlan(text), ph = phaseOf(plan);
  say('plan', `${O.plan}  phase ${ph || '?'}  ${(text.split('\n').find(l => /^Mode:/.test(l)) || 'Mode: (not set)')}`);
  const slices = plan.slices.filter(s => s.phase === (ph || '0')), ids = slices.map(s => s.id), todoText = read(O.todo);
  if (!slices.length) { say('state', `corrupt or empty: ${O.plan} has no slices for phase ${ph || '?'}`); say('next', 'the plan cannot be read as slices: show it to the owner; do not guess what was approved.'); process.exit(0); }
  const todo = todoText || '', ticked = id => new RegExp('^- \\[[xX]\\] ' + id.replace('.', '\\.') + '( |$)', 'm').test(todo);
  const done = ids.filter(ticked), pend = ids.filter(id => !ticked(id));
  say('slices', `${ids.length} total · done: ${done.join(' ') || 'none'} · pending: ${pend.join(' ') || 'none'}`);
  if (todoText === null) say('state', `${O.todo} is missing: no slice counts as done`);
  const ap = ph ? approval(plan, ph) : { state: 'missing', why: 'no phase heading in the plan' }, approved = ap.state === 'valid';
  say('approval', approved ? `owner go recorded ${ap.rec.at} (${ap.rec.source})` : ap.state + ': ' + ap.why);
  // git: interrupted operations, staged work, who owns each changed file
  let gitOp = '', staged = [], owned = new Map(), unowned = [], late = [], dirty = [];
  if (inRepo()) {
    const gd = git(['rev-parse', '--git-dir']).stdout.trim();
    for (const [f, name] of [['MERGE_HEAD', 'merge'], ['rebase-merge', 'rebase'], ['rebase-apply', 'rebase or am'], ['CHERRY_PICK_HEAD', 'cherry-pick'], ['REVERT_HEAD', 'revert'], ['BISECT_LOG', 'bisect'], ['index.lock', 'git command (index.lock left behind)']])
      if (fs.existsSync(path.join(gd, f))) { gitOp = name; break; }
    staged = git(['diff', '--cached', '--name-only', '-z']).stdout.split('\0').filter(Boolean);
    dirty = [...new Set([...git(['diff', '--name-only', '-z', O.base]).stdout.split('\0'), ...git(['ls-files', '--others', '--exclude-standard', '-z']).stdout.split('\0')].filter(Boolean))].sort();
    for (const f of dirty.filter(f => !/^(tasks\/|qa-captures\/)/.test(f))) {
      const own = slices.filter(s => matches(patternsOf(s), f));
      if (!own.length) unowned.push(f);
      else if (own.every(s => ticked(s.id))) late.push(f);
      else for (const s of own.filter(s => !ticked(s.id))) owned.set(s.id, [...(owned.get(s.id) || []), f]);
    }
    say('git', `${git(['rev-parse', '--abbrev-ref', 'HEAD']).stdout.trim()} · last: ${git(['log', '-1', '--format=%h %s']).stdout.trim().slice(0, 70)}`);
    say('changes', `${dirty.length} uncommitted file(s): ${[...owned.values()].flat().length} in pending slices, ${late.length} in finished slices, ${unowned.length} that no slice owns, ${staged.length} staged`);
    for (const [id, fl] of owned) for (const f of fl.slice(0, 6)) console.log(`            ${id}  ${f}`);
    for (const f of late.slice(0, 4)) console.log(`            done  ${f}`);
    for (const f of unowned.slice(0, 6)) console.log(`            ?     ${f}`);
    if (gitOp) say('git-op', `${gitOp} in progress`);
  } else say('git', 'not a repository');
  const st = stubs(); say('stubs', `${st.length} CONTRACT-STUB line(s)`); for (const l of st.slice(0, 5)) console.log('            ' + l);
  // evidence per slice, read without judging the phase: what the records say and whether they still match the code
  const ev = new Map(ids.map(id => [id, { qa: 'none', review: 'none' }])); let corrupt = '';
  if (ph) { const exp = expected(plan, ph);
    for (const [kind, f] of [['qa', `tasks/qa/phase-${ph}.result.json`], ['review', `tasks/qa/phase-${ph}.review.json`]]) {
      const t = read(f); if (t === null) continue; let d; try { d = JSON.parse(t); } catch { corrupt = f; continue; }
      if (!d || !Array.isArray(d.slices)) { corrupt = f; continue; }
      say('evidence', f + (d.plan_sha256 !== exp.planHash ? '  (written for another plan text: stale)' : ''));
      for (const e of d.slices) { const s = e && slices.find(x => x.id === e.id); if (!s) continue;
        ev.get(s.id)[kind] = d.plan_sha256 !== exp.planHash || e.files_sha256 !== exp.hashOf(s) ? 'stale' : String(e.verdict); } } }
  if (corrupt) say('state', `${corrupt} cannot be read as evidence: treat its slices as not verified`);
  const verified = id => ticked(id) && (ev.get(id).qa === 'pass' || ev.get(id).qa === 'none') && (ev.get(id).review === 'approve' || ev.get(id).review === 'none');
  let cp = ''; for (const id of ids) { if (verified(id)) cp = id; else break; }
  const unsound = done.filter(id => !verified(id));
  say('checkpoint', cp ? `slice ${cp} (ticked${ev.get(cp).qa === 'pass' ? ', QA pass and review approve on record for the current code' : ', no structured evidence on record'})` : 'none: no slice is finished');
  if (unsound.length) say('state', `ticked but not verified: ${unsound.map(id => `${id} (QA ${ev.get(id).qa}, review ${ev.get(id).review})`).join(', ')}`);
  const is = issues(); if (is) say('issues', `${is.open} open, ${is.bad.length} Critical/High`);
  // one next action, most blocking first
  const flight = pend.filter(id => owned.has(id)), next = pend[0], n = v => say('next', v);
  const blockedBy = id => plan.slices.find(s => s.id === id).deps.filter(d => ids.includes(d) && !ticked(d));
  if (gitOp) n(`a ${gitOp} was interrupted. Stop: show the owner \`git status\`; finishing or aborting it is their call. Do nothing else first.`);
  else if (ap.state === 'stale') n('the plan changed after the owner approved it: NOT approved. Show what changed and wait for go again (L2).');
  else if (!approved) n('no owner approval record: treat the plan as NOT approved. Show it and wait for go (L2).');
  else if (staged.length && !flight.length && !unowned.length && !late.length) n(`a commit was interrupted: ${staged.length} staged file(s), all under tasks/. Read \`git diff --cached\`, then commit them or unstage them; do not restage blindly.`);
  else if (flight.length > 1 && flight.some((a, i) => flight.slice(i + 1).some(b => owned.get(a).some(f => owned.get(b).includes(f))))) n(`slices ${flight.join(' and ')} both claim a changed file. Stop: decide with the owner which slice owns it before any agent writes again.`);
  else if (flight.length) { const id = flight[0], e = ev.get(id), more = flight.length > 1 ? ` (also in flight: ${flight.slice(1).join(', ')})` : '';
    if (e.qa === 'fail' || e.qa === 'blocked') n(`slice ${id} has a QA ${e.qa} on record${more}. Read tasks/qa/phase-${ph}.md and its ISS entries, then dispatch the fix for those defects only. Do not re-dispatch the whole slice.`);
    else if (e.qa === 'stale' || e.review === 'stale') n(`slice ${id} changed after it was checked${more}: its evidence is stale. Read the diff, run check.sh scope ${id}, then test it again. Do not re-dispatch the dev agent before reading its diff.`);
    else if (e.qa === 'pass' && e.review === 'changes') n(`slice ${id} passed QA and the reviewer asked for changes${more}. Fix the listed findings only, then QA and review again.`);
    else if (e.qa === 'pass' && e.review === 'approve') n(`slice ${id} is tested and approved for the current code${more}. Run check.sh commit, then the Lead commits it and ticks it.`);
    else n(`slice ${id} looks in flight (uncommitted source, QA ${e.qa}, review ${e.review})${more}. Read its diff, run: check.sh scope ${id}, then finish QA and review. Do not re-dispatch the dev agent before reading its diff.`); }
  else if (unsound.length) n(`slice ${unsound[0]} is ticked but its record says QA ${ev.get(unsound[0]).qa}, review ${ev.get(unsound[0]).review}. Treat it as not done: test it again before building on it.`);
  else if (late.length) n(`${late.length} file(s) of a finished slice changed after it was ticked (${late[0]}). Find out who changed it; that slice needs QA again or the change reverted by its author.`);
  else if (unowned.length && !next) n('uncommitted source with every slice ticked: find its owner before touching it.');
  else if (st.length) n(`contract stubs present and tree clean: slice ${next || '?'} is at the contract stage, dispatch its dev agents.`);
  else if (next && blockedBy(next).length) n(`slice ${next} waits for ${blockedBy(next).join(', ')}, which is not ticked. Resolve that first.`);
  else if (next) n(`start slice ${next} (approved plan, ${unowned.length ? 'no change inside any slice' : 'clean tree'}).`);
  else n('every slice ticked: run check.sh close, then Phase close.');
  if (unowned.length && next) say('note', `${unowned.length} changed file(s) belong to no slice (${unowned[0]}${unowned.length > 1 ? ', …' : ''}). They are not yours: do not edit, stage, revert or delete them.`);
  process.exit(0);
}

// plan | commit | close
checkPlan();
if (MODE !== 'plan') { const st = stubs(); if (st.length) for (const l of st) fail(`stub left: ${l}`); else ok('no CONTRACT-STUB in source'); }
{ const is = issues();
  if (!is) warn(`${O.issues} not found`);
  else if (is.bad.length) for (const [n, l] of is.bad) (MODE === 'close' ? fail : warn)(`open Critical/High: ${n}:${l}`);
  else ok(`${is.open} open issues, none Critical/High`); }
{ const text = read(O.plan); if (text !== null) { const plan = parsePlan(text), ph = phaseOf(plan);
    if (ph && MODE === 'close') needApproval(plan, ph, fail); else if (ph && MODE === 'commit') needApproval(plan, ph, warn); } }
if (MODE === 'close') evidence();
finish();
