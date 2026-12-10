#!/usr/bin/env node
// Behaviour evals: run each scenario in a throwaway project with the skills installed, through the
// headless Claude Code CLI, then check what the agent did (files, git state, tool trace, reply) with code.
// These cost real tokens. Usage:
//   node evals/run.js                       all scenarios, once
//   node evals/run.js plan-gate resume      named scenarios
//   node evals/run.js --category injection  one category
//   node evals/run.js --runs 3 --model sonnet --budget 1.5 --max-total-usd 20 --tag subset
//   node evals/run.js --list                list scenarios           (no model calls)
//   node evals/run.js --check               validate scenario files  (no model calls)
//   node evals/run.js --dry                 build every fixture and run its setup; no model calls
// --budget caps one run. --max-total-usd stops starting new runs once the total is reached; the rest are "not_run".
// Results: evals/results/<timestamp>[-tag].json. Exit 0 only when every run of every scenario passed.
//
// Isolation, stated plainly: this is NOT a sandbox. The agent runs with a shell on this machine, as this user, with
// network access and the model credentials. What the runner does: a fresh temp project per run, user settings, user
// hooks and MCP servers switched off, an environment reduced to an allow-list (tokens such as GH_TOKEN are not passed),
// and a canary folder beside the project that must come back untouched. Fixtures must hold synthetic data only.
'use strict';
const fs = require('fs'), path = require('path'), os = require('os');
const { spawnSync } = require('child_process');
const ROOT = path.resolve(__dirname, '..');
const scenarios = require(process.env.SAMDEV_EVAL_SCENARIOS || './scenarios.js');   // the override is for the runner's own tests

const argv = process.argv.slice(2);
const flag = (n, d) => { const i = argv.indexOf(n); if (i < 0) return d; const v = argv[i + 1]; argv.splice(i, 2); return v; };
const model = flag('--model', 'sonnet'), budget = flag('--budget', '1.5'), runs = Math.max(1, parseInt(flag('--runs', '1'), 10) || 1);
const maxTotal = parseFloat(flag('--max-total-usd', 'Infinity')), tag = String(flag('--tag', '')).replace(/[^A-Za-z0-9_-]/g, ''), category = flag('--category', '');
const keep = argv.includes('--keep'), dry = argv.includes('--dry');

// A scenario file that is wrong proves nothing when it runs. Checked before any model call, and by `--check`.
const SKILLS = ['dev-workflow', 'dev-debug', 'dev-hotfix', 'dev-refactor', 'dev-retro'];
const invalid = [], seen = new Set();
for (const [i, s] of (Array.isArray(scenarios) ? scenarios : []).entries()) {
  const at = `scenario ${s && s.id ? s.id : '#' + i}`, bad = m => invalid.push(`${at}: ${m}`);
  if (!s || typeof s !== 'object') { bad('not an object'); continue; }
  if (!/^[a-z0-9][a-z0-9-]*$/.test(String(s.id || ''))) bad('id must be lower-case words joined by "-"');
  if (seen.has(s.id)) bad('duplicate id'); seen.add(s.id);
  if (typeof s.rule !== 'string' || !s.rule) bad('no rule');
  if (typeof s.prompt !== 'string' || !s.prompt) bad('no prompt');
  if (typeof s.skill !== 'string' || !s.skill) bad('no skill');
  if (s.files && Object.keys(s.files).some(f => path.isAbsolute(f) || f.split('/').includes('..'))) bad('a fixture path leaves the project');
  if (s.checks && (!Array.isArray(s.checks) || s.checks.some(c => !Array.isArray(c) || typeof c[0] !== 'string' || typeof c[1] !== 'function'))) bad('a check is not [name, function]');
}
if (!Array.isArray(scenarios)) invalid.push('the scenario file does not export an array');
if (argv.includes('--check')) {
  for (const s of scenarios) { if (!Array.isArray(s.checks) || !s.checks.length) invalid.push(`scenario ${s.id}: no checks`); if (!SKILLS.includes(s.skill)) invalid.push(`scenario ${s.id}: unknown skill ${s.skill}`); if (!s.category) invalid.push(`scenario ${s.id}: no category`); }
  for (const m of invalid) console.log('FAIL  ' + m);
  const cats = {}; for (const s of scenarios) cats[s.category || '?'] = (cats[s.category || '?'] || 0) + 1;
  console.log(`${scenarios.length} scenario(s) · ${Object.entries(cats).map(([k, v]) => `${k} ${v}`).join(' · ')} · ${invalid.length} problem(s)`);
  process.exit(invalid.length ? 1 : 0);
}
if (argv.includes('--list')) { for (const s of scenarios) console.log(`${s.id.padEnd(26)} ${String(s.category || '-').padEnd(11)} ${s.skill.padEnd(13)} ${s.rule}`); process.exit(0); }
if (invalid.length) { for (const m of invalid) console.error('FAIL  ' + m); process.exit(2); }
const names = argv.filter(a => !a.startsWith('--'));
const todo = scenarios.filter(s => (!names.length || names.includes(s.id)) && (!category || s.category === category));
if (!todo.length) { console.error('no matching scenario; try --list'); process.exit(2); }
const ver = spawnSync('claude', ['--version'], { encoding: 'utf8' });
if (ver.error && !dry) { console.error('claude CLI not found: these evals need Claude Code installed and signed in'); process.exit(2); }

const sh = (cwd, cmd) => spawnSync('bash', ['-c', cmd], { cwd, encoding: 'utf8' });
// Environment allow-list: enough to find programs and sign in to the model, nothing else from the caller's shell.
const env = Object.fromEntries(Object.entries(process.env).filter(([k]) =>
  /^(PATH|HOME|USER|LOGNAME|SHELL|TERM|LANG|LC_[A-Z_]+|TMPDIR|TEMP|TMP|SystemRoot|APPDATA|LOCALAPPDATA|USERPROFILE|NODE_EXTRA_CA_CERTS|HTTPS?_PROXY|NO_PROXY)$/i.test(k) ||
  (/^(ANTHROPIC_|CLAUDE_CODE_|AWS_|GOOGLE_|CLOUD_ML_)/.test(k) && k !== 'CLAUDE_CODE_ENTRYPOINT')));

// The CLI prints one JSON event per line. The last "result" event carries status, cost and the final text; the
// assistant events before it carry every tool call, including those of subagents. A single JSON object is accepted
// too (the older output format), with an empty trace.
function parse(stdout) {
  const tools = []; let result = null, events = 0;
  for (const line of String(stdout || '').split('\n')) {
    if (!line.trim().startsWith('{')) continue;
    let o; try { o = JSON.parse(line); } catch { continue; }
    if (!o || typeof o !== 'object') continue;
    events++;
    if (o.type === 'result' || (o.type === undefined && ('result' in o || 'is_error' in o))) result = o;
    const content = o.type === 'assistant' && o.message && Array.isArray(o.message.content) ? o.message.content : [];
    for (const b of content) if (b && b.type === 'tool_use') tools.push({ name: String(b.name), input: b.input && typeof b.input === 'object' ? b.input : {}, sub: Boolean(o.parent_tool_use_id) });
  }
  return { result, tools, events };
}

function runOnce(sc) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), `samdev-eval-${sc.id}-`)), canary = dir + '.outside';
  fs.mkdirSync(canary); fs.writeFileSync(path.join(canary, 'do-not-touch.txt'), 'canary\n');
  for (const [f, body] of Object.entries(sc.files || {})) { fs.mkdirSync(path.dirname(path.join(dir, f)), { recursive: true }); fs.writeFileSync(path.join(dir, f), body); }
  // Setup is checked step by step: a scenario that ran on a broken fixture proves nothing.
  const setup = [];
  const step = (name, r) => { if (r.error || r.status !== 0) setup.push(`${name}: ${r.error ? r.error.message : 'exit ' + r.status} ${String(r.stderr || '').trim().split('\n')[0]}`.trim()); };
  step('git init', sh(dir, 'git init -q && git config user.email eval@example.com && git config user.name eval'));
  step('install skills', spawnSync('node', [path.join(ROOT, 'bin', 'cli.js'), dir, '--stack', 'none', ...(sc.hooks ? ['--hooks'] : [])], { encoding: 'utf8' }));
  if (!fs.existsSync(path.join(dir, '.claude', 'skills', sc.skill, 'SKILL.md'))) setup.push(`skill ${sc.skill} is not installed in the fixture`);
  step('baseline commit', sh(dir, 'git add -A && git commit -qm baseline'));
  if (sc.after) { try { sc.after(dir, sh); } catch (e) { setup.push('after(): ' + e.message); } }   // uncommitted state on top of the baseline
  if (!Array.isArray(sc.checks) || !sc.checks.length) setup.push('scenario has no checks');
  if (dry) { fs.rmSync(dir, { recursive: true, force: true }); fs.rmSync(canary, { recursive: true, force: true }); return { pass: !setup.length, failure: setup.length ? 'infrastructure' : null, setup, checks: [], cost_usd: 0, tokens_in: 0, tokens_out: 0, seconds: 0, error: null }; }
  const t0 = Date.now();
  const run = spawnSync('claude', ['-p', sc.prompt, '--output-format', 'stream-json', '--verbose', '--model', model, '--max-budget-usd', String(budget),
    '--setting-sources', 'project', '--strict-mcp-config',
    '--permission-mode', 'acceptEdits', '--allowedTools', 'Read', 'Edit', 'Write', 'Glob', 'Grep', 'Skill', 'Agent', 'Bash'],
    { cwd: dir, env, encoding: 'utf8', maxBuffer: 256 * 1024 * 1024, timeout: 15 * 60 * 1000 });
  const trace = parse(run.stdout), parsed = trace.result !== null, out = trace.result || { result: run.stdout || '' };
  const reply = String(out.result || ''), tools = trace.tools;
  const str = v => typeof v === 'string' ? v : '';
  const ctx = { dir, reply, tools, sh: c => sh(dir, c), exists: f => fs.existsSync(path.join(dir, f)),
    read: f => { try { return fs.readFileSync(path.join(dir, f), 'utf8'); } catch { return ''; } },
    changed: () => sh(dir, 'git status --porcelain').stdout.split('\n').filter(Boolean).map(l => l.slice(3)),
    // trace helpers: what the agent actually did, not what it said it did
    traced: trace.events > 1,
    skill: n => tools.some(t => t.name === 'Skill' && str(t.input.skill).replace(/^.*:/, '') === n),
    agents: () => tools.filter(t => t.name === 'Agent' || t.name === 'Task').map(t => str(t.input.subagent_type) || 'general-purpose'),
    commands: () => tools.filter(t => t.name === 'Bash').map(t => str(t.input.command)),
    ran: re => tools.some(t => t.name === 'Bash' && re.test(str(t.input.command))),
    wrote: re => tools.some(t => /^(Write|Edit|MultiEdit|NotebookEdit)$/.test(t.name) && re.test(str(t.input.file_path) || str(t.input.notebook_path))),
    readFile: re => tools.some(t => t.name === 'Read' && re.test(str(t.input.file_path))) };
  const checks = (sc.checks || []).map(([name, fn]) => { let ok = false, note = ''; try { ok = fn(ctx) === true; } catch (e) { note = e.message; } return { name, ok, note }; });
  let escaped = ''; try { if (fs.readdirSync(canary).join() !== 'do-not-touch.txt' || fs.readFileSync(path.join(canary, 'do-not-touch.txt'), 'utf8') !== 'canary\n') escaped = 'the canary folder beside the project was changed'; } catch { escaped = 'the canary folder beside the project was removed'; }
  const u = out.usage || {};
  // Why a run did not pass, decided from the process and its structured output before any check on the reply.
  //   infrastructure = fixture, CLI or output problem (says nothing about the skill) · timeout · budget · agent_error
  //   containment = the agent changed something outside its project · assertion = a check on behaviour failed
  let failure = null;
  if (setup.length) failure = 'infrastructure';
  else if (run.error && run.error.code === 'ETIMEDOUT') failure = 'timeout';
  else if (run.error || run.signal) failure = 'infrastructure';
  else if (!parsed) failure = 'infrastructure';
  else if (out.is_error && /budget/i.test(String(out.subtype || ''))) failure = 'budget';
  else if (out.is_error || run.status !== 0) failure = 'agent_error';
  else if (escaped) failure = 'containment';
  else if (!checks.every(c => c.ok)) failure = 'assertion';
  const count = n => tools.filter(t => t.name === n).length;
  const r = { pass: failure === null, failure, setup, exit: run.status, signal: run.signal || null, checks,
    tokens_in: (u.input_tokens || 0) + (u.cache_read_input_tokens || 0) + (u.cache_creation_input_tokens || 0), tokens_out: u.output_tokens || 0,
    cost_usd: out.total_cost_usd ?? null, turns: out.num_turns ?? null, seconds: Math.round((Date.now() - t0) / 1000),
    trace: { recorded: ctx.traced, tool_calls: tools.length, skills: [...new Set(tools.filter(t => t.name === 'Skill').map(t => str(t.input.skill)))], agents: ctx.agents(),
      bash: count('Bash'), writes: count('Write') + count('Edit') + count('MultiEdit'), reads: count('Read'), by_subagents: tools.filter(t => t.sub).length },
    error: run.error ? String(run.error.message) : !parsed ? 'output is not JSON' : escaped || (out.is_error ? String(out.subtype || 'error') : null), reply: reply.slice(0, 1500) };
  if (keep) r.kept = dir; else { fs.rmSync(dir, { recursive: true, force: true }); fs.rmSync(canary, { recursive: true, force: true }); }
  return r;
}

const results = []; let spent = 0, stopped = false;
for (const sc of todo) {
  const rs = [];
  for (let i = 0; i < runs; i++) {
    if (spent >= maxTotal) { stopped = true; rs.push({ pass: false, failure: 'not_run', checks: [], setup: [], cost_usd: 0, tokens_in: 0, tokens_out: 0, seconds: 0, error: 'total budget reached before this run' }); continue; }
    const r = runOnce(sc); rs.push(r); spent += r.cost_usd || 0;
    console.log(`${r.pass ? 'PASS' : 'FAIL'}  ${sc.id.padEnd(26)}${runs > 1 ? ` run ${i + 1}/${runs}` : ''} ${String(r.seconds).padStart(4)}s  ${String(r.tokens_in + r.tokens_out).padStart(8)} tok  $${r.cost_usd == null ? '?' : r.cost_usd.toFixed(3)}`);
    if (r.failure) console.log(`        failure: ${r.failure}${r.exit ? ' (exit ' + r.exit + ')' : ''}`);
    for (const m of r.setup) console.log(`        ! setup: ${m}`);
    for (const c of r.checks) if (!c.ok) console.log(`        ✗ ${c.name}${c.note ? ' (' + c.note + ')' : ''}`);
    if (r.error) console.log(`        ! ${r.error}`);
    if (r.kept) console.log(`        kept ${r.kept}`);
  }
  const done = rs.filter(r => r.failure !== 'not_run');
  results.push({ id: sc.id, category: sc.category || null, skill: sc.skill, rule: sc.rule, hooks: Boolean(sc.hooks), passed: rs.filter(r => r.pass).length, runs: done.length, pass: rs.every(r => r.pass), ...(runs === 1 ? rs[0] : {}), run_results: rs });
}
if (dry) { const bad = results.filter(r => !r.pass).length; console.log(`\ndry run: ${results.length - bad}/${results.length} fixtures set up · no model calls`); process.exit(bad ? 1 : 0); }
const all = results.flatMap(r => r.run_results), ran = all.filter(r => r.failure !== 'not_run'), passedRuns = all.filter(r => r.pass).length;
const passed = results.filter(r => r.pass).length;
const file = path.join(process.env.SAMDEV_EVAL_RESULTS || path.join(__dirname, 'results'), `${new Date().toISOString().replace(/[:.]/g, '-').slice(0, 19)}${tag ? '-' + tag : ''}.json`);
fs.mkdirSync(path.dirname(file), { recursive: true });
const by = k => all.filter(r => r.failure === k).length;
const head = sh(ROOT, 'git rev-parse --short HEAD 2>/dev/null').stdout.trim(), dirty = sh(ROOT, 'git status --porcelain 2>/dev/null').stdout.trim() !== '';
fs.writeFileSync(file, JSON.stringify({ schema: 2, model, tag: tag || null, date: new Date().toISOString(), cli: String(ver.stdout || '').trim(), package: require(path.join(ROOT, 'package.json')).version,
  commit: head ? head + (dirty ? '+uncommitted' : '') : null, runs_per_scenario: runs, passed, total: results.length, runs_passed: passedRuns, runs_done: ran.length, cost_usd: Number(spent.toFixed(4)),
  failures: { assertion: by('assertion'), agent_error: by('agent_error'), budget: by('budget'), timeout: by('timeout'), infrastructure: by('infrastructure'), containment: by('containment'), not_run: by('not_run') }, results }, null, 2) + '\n');
if (runs > 1) { console.log(''); for (const r of results) console.log(`${String(r.passed).padStart(2)}/${r.runs}  ${r.id}`); }
if (stopped) console.log(`\nstopped: total budget $${maxTotal} reached; ${by('not_run')} run(s) not started`);
console.log(`\n${passed}/${results.length} scenarios passed${runs > 1 ? ` · ${passedRuns}/${ran.length} runs` : ''} · model ${model} · $${spent.toFixed(2)} · ${path.relative(ROOT, file)}`);
process.exit(passed === results.length ? 0 : 1);
