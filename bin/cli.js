#!/usr/bin/env node
// samdev-skill installer.
//   npx samdev-skill [project-dir] [options]
// Copies the skills, then runs dev-workflow/scripts/install.sh for agents, rules and the gate script.
'use strict';
// Node.js 22 or newer only. SAMDEV_FAKE_NODE exists for the test suite.
const nodeVersion = process.env.SAMDEV_FAKE_NODE || process.versions.node;
if (Number(nodeVersion.split('.')[0]) < 22) { console.error(`samdev-skill needs Node.js 22 or newer (this is ${nodeVersion})`); process.exit(1); }
const fs = require('fs');
const path = require('path');
const os = require('os');
const { spawnSync } = require('child_process');

const ROOT = path.resolve(__dirname, '..');
const SKILLS = ['dev-workflow', 'dev-debug', 'dev-hotfix', 'dev-refactor', 'dev-retro'];
const HELP = `samdev-skill — install the dev-workflow skills

Usage
  npx samdev-skill [project-dir] [options]

Where the skills go
  (default)        <project-dir>/.claude/skills/   + agents, rules, gate script in the project
  --global         ~/.claude/skills/               skills only, for every project
  --skills-only    copy skills, skip agents / rules / gate script

Passed to the project installer
  --claude         agents + rules -> .claude/                 (default)
  --agy            plugin -> .agents/plugins/dev-workflow/    (Antigravity agy)
  --all            both
  --stack <ts|go|csharp|none>   server rule set (default ts)

Other
  --rules          always install the generic rule files (frontend, security, ui-copy, stack rules)
  --no-rules       never install them. Default: installed, except into a project that already has
                   rule files of its own. issue-log, qa-captures and safety-first rules are always installed.
  --ci             add a GitHub Actions gate workflow -> .github/workflows/dev-gates.yml
  --hooks          register the approval hook and the role guard in .claude/settings.json (Claude Code)
  --diff           compare the installed copy with this package, change nothing
  --force          overwrite existing skill folders and files; everything replaced is first
                   copied to <project>/.samdev-backup/<timestamp>/
  --dry-run        show what would happen, change nothing
  -h, --help       this text
  -v, --version    version

Existing files are kept unless --force. Symlinked targets are never written through.`;

const args = process.argv.slice(2);
const opt = { global: false, skillsOnly: false, force: false, dry: false, diff: false, ci: false, mode: null, stack: null, dest: null };
for (let i = 0; i < args.length; i++) {
  const a = args[i];
  if (a === '-h' || a === '--help') { console.log(HELP); process.exit(0); }
  else if (a === '-v' || a === '--version') { console.log(require(path.join(ROOT, 'package.json')).version); process.exit(0); }
  else if (a === '--global') opt.global = true;
  else if (a === '--skills-only') opt.skillsOnly = true;
  else if (a === '--force') opt.force = true;
  else if (a === '--dry-run') opt.dry = true;
  else if (a === '--diff') opt.diff = true;
  else if (a === '--ci') opt.ci = true;
  else if (a === '--hooks') opt.hooks = true;
  else if (a === '--rules' || a === '--no-rules') opt.rules = a;
  else if (a === '--claude' || a === '--agy' || a === '--all') opt.mode = a;
  else if (a === '--stack') opt.stack = args[++i];
  else if (a.startsWith('--stack=')) opt.stack = a.slice(8);
  else if (a.startsWith('-')) { console.error(`unknown option: ${a}\n\n${HELP}`); process.exit(1); }
  else if (opt.dest === null) opt.dest = a;
  else { console.error(`unexpected argument: ${a}`); process.exit(1); }
}
if (opt.stack !== null && !['ts', 'go', 'csharp', 'none'].includes(opt.stack)) { console.error(`unknown stack: ${opt.stack} (ts | go | csharp | none)`); process.exit(1); }
if (opt.global && (opt.mode || opt.stack || opt.dest || opt.ci || opt.hooks)) { console.error('--global installs skills only; it takes no project-dir, --agy/--all/--claude, --stack, --ci or --hooks'); process.exit(1); }

const real = p => { try { return fs.realpathSync(p); } catch { return path.resolve(p); } };
const dest = real(opt.dest || process.cwd());
const home = real(os.homedir());
if (!opt.global) {
  if (!fs.existsSync(dest) || !fs.statSync(dest).isDirectory()) { console.error(`no such dir: ${dest}`); process.exit(1); }
  if (dest === home || dest === path.parse(dest).root) { console.error(`refusing to install into ${dest}; use --global or pass a project dir`); process.exit(1); }
  if ((dest + path.sep).startsWith(real(ROOT) + path.sep)) { console.error(`refusing to install into the skill package itself: ${dest}`); process.exit(1); }
}
const stamp = new Date().toISOString().replace(/[-:]/g, '').replace('T', '-').slice(0, 15);
const backupDir = path.join(opt.global ? path.join(home, '.claude') : dest, '.samdev-backup', stamp);
const isLink = p => { try { return fs.lstatSync(p).isSymbolicLink(); } catch { return false; } };
// True when `p` or any directory between `root` and `p` is a symlink: writing or deleting there would leave `root`.
const linkedPath = (root, p) => { let cur = root; for (const part of path.relative(root, p).split(path.sep).filter(Boolean)) { cur = path.join(cur, part); if (isLink(cur)) return true; } return false; };
const walk = (dir, base = dir) => !fs.existsSync(dir) ? [] : fs.readdirSync(dir, { withFileTypes: true }).flatMap(e =>
  e.isDirectory() ? walk(path.join(dir, e.name), base) : [path.relative(base, path.join(dir, e.name))]);
const sameFile = (a, b) => fs.existsSync(a) && fs.existsSync(b) && fs.readFileSync(a).equals(fs.readFileSync(b));
const sameTree = (a, b) => { const fa = walk(a).sort(), fb = walk(b).sort();
  return fa.length === fb.length && fa.every((f, i) => f === fb[i] && sameFile(path.join(a, f), path.join(b, f))); };

const say = (verb, p) => console.log(`${verb.padEnd(8)}${p}`);
function copySkills(targetDir, backupRoot) {
  for (const s of SKILLS) {
    const from = path.join(ROOT, s);
    const to = path.join(targetDir, s);
    if (!fs.existsSync(path.join(from, 'SKILL.md'))) { console.error(`missing in package: ${s}`); process.exit(1); }
    if (linkedPath(opt.global ? targetDir : backupRoot, to)) { say('skip', `${to} (symlink in the path, not written through)`); continue; }
    if (fs.existsSync(to) && !opt.force) { say('keep', to); continue; }
    if (fs.existsSync(to) && sameTree(from, to)) { say('same', to); continue; }
    say(opt.dry ? 'would' : 'copied', to);
    if (opt.dry) continue;
    if (fs.existsSync(to)) {
      const b = path.join(backupDir, path.relative(backupRoot, to));
      fs.mkdirSync(path.dirname(b), { recursive: true }); fs.cpSync(to, b, { recursive: true }); say('backup', b);
    }
    fs.rmSync(to, { recursive: true, force: true });
    fs.cpSync(from, to, { recursive: true });
  }
}

// --diff: what differs between this package and the installed copy. Changes nothing.
function showDiff() {
  const stack = opt.stack || 'ts';
  const pairs = [];   // [packageFile, installedFile]
  const base = opt.global ? path.join(home, '.claude', 'skills') : path.join(dest, '.claude', 'skills');
  for (const s of SKILLS) for (const f of walk(path.join(ROOT, s))) pairs.push([path.join(ROOT, s, f), path.join(base, s, f)]);
  if (!opt.global) {
    const wf = path.join(ROOT, 'dev-workflow');
    for (const f of walk(path.join(wf, 'agents'))) pairs.push([path.join(wf, 'agents', f), path.join(dest, '.claude', 'agents', f)]);
    const rules = fs.readdirSync(path.join(wf, 'rules')).filter(f => f.endsWith('.md')).map(f => path.join(wf, 'rules', f));
    if (stack !== 'none') for (const f of fs.readdirSync(path.join(wf, 'rules', stack))) rules.push(path.join(wf, 'rules', stack, f));
    for (const r of rules) pairs.push([r, path.join(dest, '.claude', 'rules', path.basename(r))]);
    pairs.push([path.join(wf, 'scripts', 'check.sh'), path.join(dest, 'scripts', 'dev-check.sh')]);
    pairs.push([path.join(wf, 'scripts', 'check.js'), path.join(dest, 'scripts', 'dev-check.js')]);
  }
  const count = { same: 0, changed: 0, missing: 0, local: 0 };
  const changed = [];
  for (const [a, b] of pairs) {
    if (!fs.existsSync(b)) { count.missing++; say('missing', b); }
    else if (sameFile(a, b)) count.same++;
    else { count.changed++; changed.push([a, b]); say('changed', b); }
  }
  for (const s of SKILLS) for (const f of walk(path.join(base, s)))
    if (!fs.existsSync(path.join(ROOT, s, f))) { count.local++; say('local', `${path.join(base, s, f)} (not in package; --force would delete it, backup kept)`); }
  for (const [a, b] of changed) {
    console.log(`\n--- ${b}  (installed -> package)`);
    const r = spawnSync('diff', ['-u', b, a], { encoding: 'utf8' });
    console.log(r.error ? '(diff command not available)' : r.stdout.split('\n').slice(2).join('\n').trimEnd());
  }
  console.log(`\n${count.same} same · ${count.changed} changed · ${count.missing} missing · ${count.local} local-only`);
  process.exit(0);
}
if (opt.diff) showDiff();

if (opt.global) {
  copySkills(path.join(home, '.claude', 'skills'), path.join(home, '.claude'));
  console.log('\nSkills are available in every project. For agents, rules and the gate script run this in a project:\n  npx samdev-skill <project-dir>');
  process.exit(0);
}

// --agy alone needs no .claude copy: the plugin carries the skills.
if (opt.mode !== '--agy') copySkills(path.join(dest, '.claude', 'skills'), dest);
if (opt.skillsOnly) process.exit(0);

const sh = path.join(ROOT, 'dev-workflow', 'scripts', 'install.sh');
const shArgs = [sh, dest];
if (opt.mode) shArgs.push(opt.mode);
if (opt.stack) shArgs.push('--stack', opt.stack);
if (opt.ci) shArgs.push('--ci');
if (opt.rules) shArgs.push(opt.rules);
if (opt.force) shArgs.push('--force', '--backup-dir', backupDir);
if (opt.dry) { console.log(`would  run: bash ${shArgs.map(a => (a.includes(' ') ? `"${a}"` : a)).join(' ')}`); process.exit(0); }
const r = spawnSync('bash', shArgs, { stdio: 'inherit' });
if (r.error) {
  console.error(`\ncould not run bash (${r.error.code}). The skills were copied; agents, rules and the gate script need bash (on Windows use Git Bash or WSL):\n  bash "${sh}" "${dest}"`);
  process.exit(1);
}
if (r.status !== 0) process.exit(r.status || 1);

// --hooks: register the gate script as a Claude Code hook in the project's .claude/settings.json.
//   UserPromptSubmit -> records the owner's bare `go` as an approval record
//   PreToolUse       -> role guard on Write/Edit/Bash (see dev-workflow/references/roles.md)
// Opt-in, because it changes how every session in the project behaves. Existing hooks are kept; the file is backed up first.
if (opt.hooks && opt.mode !== '--agy') {
  const file = path.join(dest, '.claude', 'settings.json'), cmd = 'node "${CLAUDE_PROJECT_DIR}/scripts/dev-check.js" hook';
  const want = { UserPromptSubmit: undefined, PreToolUse: 'Write|Edit|MultiEdit|NotebookEdit|Bash|mcp__.*' };
  if (linkedPath(dest, file)) say('skip', `${file} (symlink in the path, not written through)`);
  else {
    let cfg = {}, raw = null;
    if (fs.existsSync(file)) { raw = fs.readFileSync(file, 'utf8'); try { cfg = JSON.parse(raw); } catch { cfg = null; } }
    if (!cfg || typeof cfg !== 'object' || Array.isArray(cfg) || (cfg.hooks !== undefined && (typeof cfg.hooks !== 'object' || Array.isArray(cfg.hooks)))) {
      console.error(`\ncould not add hooks: ${file} is not a JSON object this installer understands. Nothing was changed in it.`); process.exit(1); }
    cfg.hooks = cfg.hooks || {}; let added = 0;
    for (const [event, matcher] of Object.entries(want)) {
      const groups = Array.isArray(cfg.hooks[event]) ? cfg.hooks[event] : (cfg.hooks[event] = []);
      const mine = groups.find(g => Array.isArray(g && g.hooks) && g.hooks.some(h => h && h.command === cmd));
      if (mine) { if (matcher && mine.matcher !== matcher && mine.hooks.length === 1) { mine.matcher = matcher; added++; } continue; }   // an older install: widen its matcher
      groups.push({ ...(matcher ? { matcher } : {}), hooks: [{ type: 'command', command: cmd }] }); added++;
    }
    if (!added) say('same', file);
    else {
      if (raw !== null) { const b = path.join(backupDir, '.claude', 'settings.json'); fs.mkdirSync(path.dirname(b), { recursive: true }); fs.writeFileSync(b, raw); say('backup', b); }
      fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, JSON.stringify(cfg, null, 2) + '\n'); say('hooks', `${file} (${added} added or updated)`);
    }
  }
} else if (opt.mode !== '--agy') console.log('Hooks not installed. Approval records and the role guard need them: rerun with --hooks (Claude Code only).');
const setup = opt.mode === '--agy'
  ? path.join('.agents', 'plugins', 'dev-workflow', 'skills', 'dev-workflow', 'references', 'project-setup.md')
  : path.join('.claude', 'skills', 'dev-workflow', 'references', 'project-setup.md');
console.log(`\nNext: paste the project block from ${setup} into ${opt.mode === '--agy' ? 'AGENTS.md' : 'CLAUDE.md (AGENTS.md for agy)'}${opt.mode === '--agy' ? '' : ' and adjust the paths: globs in .claude/rules/*.md'}`);
