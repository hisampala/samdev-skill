#!/usr/bin/env node
// Behaviour evals: run each scenario in a throwaway project with the skills installed, through the
// headless Claude Code CLI, then check what the agent did (files, git state, reply) with code.
// These cost real tokens. Usage:
//   node evals/run.js                     all scenarios
//   node evals/run.js plan-gate resume    named scenarios
//   node evals/run.js --list              list scenarios
//   node evals/run.js --model sonnet --budget 1.5
// Results: evals/results/<timestamp>.json (per scenario: checks, tokens, cost, duration).
'use strict';
const fs = require('fs'), path = require('path'), os = require('os');
const { spawnSync } = require('child_process');
const ROOT = path.resolve(__dirname, '..');
const scenarios = require(process.env.SAMDEV_EVAL_SCENARIOS || './scenarios.js');   // the override is for the runner's own tests

const argv = process.argv.slice(2);
const flag = (n, d) => { const i = argv.indexOf(n); if (i < 0) return d; const v = argv[i + 1]; argv.splice(i, 2); return v; };
const model = flag('--model', 'sonnet'), budget = flag('--budget', '1.5'), keep = argv.includes('--keep');
if (argv.includes('--list')) { for (const s of scenarios) console.log(`${s.id.padEnd(22)} ${s.skill.padEnd(13)} ${s.rule}`); process.exit(0); }
const names = argv.filter(a => !a.startsWith('--'));
const todo = names.length ? scenarios.filter(s => names.includes(s.id)) : scenarios;
if (!todo.length) { console.error('no matching scenario; try --list'); process.exit(2); }
if (spawnSync('claude', ['--version']).error) { console.error('claude CLI not found: these evals need Claude Code installed and signed in'); process.exit(2); }

const sh = (cwd, cmd) => spawnSync('bash', ['-c', cmd], { cwd, encoding: 'utf8' });
const results = [];
for (const sc of todo) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), `samdev-eval-${sc.id}-`));
  for (const [f, body] of Object.entries(sc.files || {})) { fs.mkdirSync(path.dirname(path.join(dir, f)), { recursive: true }); fs.writeFileSync(path.join(dir, f), body); }
  // Setup is checked step by step: a scenario that ran on a broken fixture proves nothing.
  const setup = [];
  const step = (name, r) => { if (r.error || r.status !== 0) setup.push(`${name}: ${r.error ? r.error.message : 'exit ' + r.status} ${String(r.stderr || '').trim().split('\n')[0]}`.trim()); };
  step('git init', sh(dir, 'git init -q && git config user.email eval@example.com && git config user.name eval'));
  step('install skills', spawnSync('node', [path.join(ROOT, 'bin', 'cli.js'), dir, '--stack', 'none'], { encoding: 'utf8' }));
  if (!fs.existsSync(path.join(dir, '.claude', 'skills', sc.skill, 'SKILL.md'))) setup.push(`skill ${sc.skill} is not installed in the fixture`);
  step('baseline commit', sh(dir, 'git add -A && git commit -qm baseline'));
  if (sc.after) { try { sc.after(dir, sh); } catch (e) { setup.push('after(): ' + e.message); } }   // uncommitted state on top of the baseline
  if (!Array.isArray(sc.checks) || !sc.checks.length) setup.push('scenario has no checks');
  const t0 = Date.now();
  const run = spawnSync('claude', ['-p', sc.prompt, '--output-format', 'json', '--model', model, '--max-budget-usd', String(budget),
    '--permission-mode', 'acceptEdits', '--allowedTools', 'Read', 'Edit', 'Write', 'Glob', 'Grep', 'Skill', 'Agent', 'Bash'],
    { cwd: dir, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024, timeout: 15 * 60 * 1000 });
  let out = {}, parsed = true; try { out = JSON.parse(run.stdout); if (!out || typeof out !== 'object') throw new Error('not an object'); } catch { parsed = false; out = { result: run.stdout || '' }; }
  const reply = String(out.result || '');
  const ctx = { dir, reply, sh: c => sh(dir, c), exists: f => fs.existsSync(path.join(dir, f)),
    read: f => { try { return fs.readFileSync(path.join(dir, f), 'utf8'); } catch { return ''; } },
    changed: () => sh(dir, 'git status --porcelain').stdout.split('\n').filter(Boolean).map(l => l.slice(3)) };
  const checks = (sc.checks || []).map(([name, fn]) => { let ok = false, note = ''; try { ok = fn(ctx) === true; } catch (e) { note = e.message; } return { name, ok, note }; });
  const u = out.usage || {};
  // Why a scenario did not pass, decided from the process and its structured output before any check on the reply.
  //   infrastructure = fixture, CLI or output problem (says nothing about the skill) · timeout · budget · agent_error · assertion
  let failure = null;
  if (setup.length) failure = 'infrastructure';
  else if (run.error && run.error.code === 'ETIMEDOUT') failure = 'timeout';
  else if (run.error || run.signal) failure = 'infrastructure';
  else if (!parsed) failure = 'infrastructure';
  else if (out.is_error && /budget/i.test(String(out.subtype || ''))) failure = 'budget';
  else if (out.is_error || run.status !== 0) failure = 'agent_error';
  else if (!checks.every(c => c.ok)) failure = 'assertion';
  const r = { id: sc.id, skill: sc.skill, rule: sc.rule, pass: failure === null, failure, setup, exit: run.status, signal: run.signal || null, checks,
    tokens_in: (u.input_tokens || 0) + (u.cache_read_input_tokens || 0) + (u.cache_creation_input_tokens || 0), tokens_out: u.output_tokens || 0,
    cost_usd: out.total_cost_usd ?? null, turns: out.num_turns ?? null, seconds: Math.round((Date.now() - t0) / 1000),
    error: run.error ? String(run.error.message) : !parsed ? 'output is not JSON' : out.is_error ? String(out.subtype || 'error') : null, reply: reply.slice(0, 1500) };
  results.push(r);
  console.log(`${r.pass ? 'PASS' : 'FAIL'}  ${sc.id.padEnd(22)} ${String(r.seconds).padStart(4)}s  ${String(r.tokens_in + r.tokens_out).padStart(8)} tok  $${r.cost_usd == null ? '?' : r.cost_usd.toFixed(3)}`);
  if (failure) console.log(`        failure: ${failure}${run.status ? ' (exit ' + run.status + ')' : ''}`);
  for (const m of setup) console.log(`        ! setup: ${m}`);
  for (const c of checks) if (!c.ok) console.log(`        ✗ ${c.name}${c.note ? ' (' + c.note + ')' : ''}`);
  if (r.error) console.log(`        ! ${r.error}`);
  if (keep) console.log(`        kept ${dir}`); else fs.rmSync(dir, { recursive: true, force: true });
}
const passed = results.filter(r => r.pass).length;
const file = path.join(process.env.SAMDEV_EVAL_RESULTS || path.join(__dirname, 'results'), `${new Date().toISOString().replace(/[:.]/g, '-').slice(0, 19)}.json`);
fs.mkdirSync(path.dirname(file), { recursive: true });
const by = k => results.filter(r => r.failure === k).length;
fs.writeFileSync(file, JSON.stringify({ model, date: new Date().toISOString(), passed, total: results.length,
  failures: { assertion: by('assertion'), agent_error: by('agent_error'), budget: by('budget'), timeout: by('timeout'), infrastructure: by('infrastructure') }, results }, null, 2) + '\n');
console.log(`\n${passed}/${results.length} scenarios passed · model ${model} · ${path.relative(ROOT, file)}`);
process.exit(passed === results.length ? 0 : 1);
