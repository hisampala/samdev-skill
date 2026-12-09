#!/usr/bin/env node
// samdev-skill installer.
//   npx github:hisampala/samdev-skill [project-dir] [options]
// Copies the skills, then runs dev-workflow/scripts/install.sh for agents, rules and the gate script.
'use strict';
const fs = require('fs');
const path = require('path');
const os = require('os');
const { spawnSync } = require('child_process');

const ROOT = path.resolve(__dirname, '..');
const SKILLS = ['dev-workflow', 'dev-debug', 'dev-hotfix', 'dev-refactor', 'dev-retro'];
const HELP = `samdev-skill — install the dev-workflow skills

Usage
  npx github:hisampala/samdev-skill [project-dir] [options]

Where the skills go
  (default)        <project-dir>/.claude/skills/   + agents, rules, gate script in the project
  --global         ~/.claude/skills/               skills only, for every project
  --skills-only    copy skills, skip agents / rules / gate script

Passed to the project installer
  --claude         agents + rules -> .claude/                 (default)
  --agy            plugin -> .agents/plugins/dev-workflow/    (Antigravity agy)
  --all            both
  --stack <ts|go|none>   server rule set (default ts)

Other
  --force          overwrite existing skill folders and files (project edits are lost)
  --dry-run        show what would happen, change nothing
  -h, --help       this text
  -v, --version    version

Existing files are kept unless --force.`;

const args = process.argv.slice(2);
const opt = { global: false, skillsOnly: false, force: false, dry: false, mode: null, stack: null, dest: null };
for (let i = 0; i < args.length; i++) {
  const a = args[i];
  if (a === '-h' || a === '--help') { console.log(HELP); process.exit(0); }
  else if (a === '-v' || a === '--version') { console.log(require(path.join(ROOT, 'package.json')).version); process.exit(0); }
  else if (a === '--global') opt.global = true;
  else if (a === '--skills-only') opt.skillsOnly = true;
  else if (a === '--force') opt.force = true;
  else if (a === '--dry-run') opt.dry = true;
  else if (a === '--claude' || a === '--agy' || a === '--all') opt.mode = a;
  else if (a === '--stack') opt.stack = args[++i];
  else if (a.startsWith('--stack=')) opt.stack = a.slice(8);
  else if (a.startsWith('-')) { console.error(`unknown option: ${a}\n\n${HELP}`); process.exit(1); }
  else if (opt.dest === null) opt.dest = a;
  else { console.error(`unexpected argument: ${a}`); process.exit(1); }
}
if (opt.stack !== null && !['ts', 'go', 'none'].includes(opt.stack)) { console.error(`unknown stack: ${opt.stack} (ts | go | none)`); process.exit(1); }
if (opt.global && (opt.mode || opt.stack || opt.dest)) { console.error('--global installs skills only; it takes no project-dir, --agy/--all/--claude or --stack'); process.exit(1); }

const dest = path.resolve(opt.dest || process.cwd());
if (!opt.global && !fs.existsSync(dest)) { console.error(`no such dir: ${dest}`); process.exit(1); }
if (!opt.global && dest === os.homedir()) { console.error('refusing to install into the home directory as a project; use --global or pass a project dir'); process.exit(1); }

const say = (verb, p) => console.log(`${verb.padEnd(7)}${p}`);
function copySkills(targetDir) {
  for (const s of SKILLS) {
    const from = path.join(ROOT, s);
    const to = path.join(targetDir, s);
    if (!fs.existsSync(path.join(from, 'SKILL.md'))) { console.error(`missing in package: ${s}`); process.exit(1); }
    if (fs.existsSync(to) && !opt.force) { say('keep', to); continue; }
    say(opt.dry ? 'would' : 'copied', to);
    if (opt.dry) continue;
    fs.rmSync(to, { recursive: true, force: true });
    fs.cpSync(from, to, { recursive: true });
  }
}

if (opt.global) {
  copySkills(path.join(os.homedir(), '.claude', 'skills'));
  console.log('\nSkills are available in every project. For agents, rules and the gate script run this in a project:\n  npx github:hisampala/samdev-skill <project-dir>');
  process.exit(0);
}

// --agy alone needs no .claude copy: the plugin carries the skills.
if (opt.mode !== '--agy') copySkills(path.join(dest, '.claude', 'skills'));
if (opt.skillsOnly) process.exit(0);

const sh = path.join(ROOT, 'dev-workflow', 'scripts', 'install.sh');
const shArgs = [sh, dest];
if (opt.mode) shArgs.push(opt.mode);
if (opt.stack) shArgs.push('--stack', opt.stack);
if (opt.force) shArgs.push('--force');
if (opt.dry) { console.log(`would  run: bash ${shArgs.map(a => (a.includes(' ') ? `"${a}"` : a)).join(' ')}`); process.exit(0); }
const r = spawnSync('bash', shArgs, { stdio: 'inherit' });
if (r.error) {
  console.error(`\ncould not run bash (${r.error.code}). The skills were copied; agents, rules and the gate script need bash (on Windows use Git Bash or WSL):\n  bash "${sh}" "${dest}"`);
  process.exit(1);
}
if (r.status !== 0) process.exit(r.status || 1);
const setup = opt.mode === '--agy'
  ? path.join('.agents', 'plugins', 'dev-workflow', 'skills', 'dev-workflow', 'references', 'project-setup.md')
  : path.join('.claude', 'skills', 'dev-workflow', 'references', 'project-setup.md');
console.log(`\nNext: paste the project block from ${setup} into ${opt.mode === '--agy' ? 'AGENTS.md' : 'CLAUDE.md (AGENTS.md for agy)'}${opt.mode === '--agy' ? '' : ' and adjust the paths: globs in .claude/rules/*.md'}`);
