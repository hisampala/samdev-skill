#!/usr/bin/env node
// Static checks on the skill set: frontmatter, sizes, and every file a skill points at exists.
'use strict';
const fs = require('fs'), path = require('path');
const ROOT = path.resolve(__dirname, '..');
const SKILLS = ['dev-workflow', 'dev-debug', 'dev-hotfix', 'dev-refactor', 'dev-retro'];
const problems = [];
const bad = m => problems.push(m);
const front = file => {
  const m = /^---\n([\s\S]*?)\n---\n/.exec(fs.readFileSync(file, 'utf8'));
  if (!m) { bad(`${file}: no frontmatter`); return {}; }
  return Object.fromEntries(m[1].split('\n').filter(l => /^[A-Za-z]+:/.test(l)).map(l => [l.slice(0, l.indexOf(':')), l.slice(l.indexOf(':') + 1).trim()]));
};
const rel = f => path.relative(ROOT, f);

for (const s of SKILLS) {
  const f = path.join(ROOT, s, 'SKILL.md');
  if (!fs.existsSync(f)) { bad(`${s}: SKILL.md missing`); continue; }
  const fm = front(f), body = fs.readFileSync(f, 'utf8');
  if (fm.name !== s) bad(`${rel(f)}: name "${fm.name}" does not match folder`);
  if (!fm.description || fm.description.length < 60) bad(`${rel(f)}: description missing or under 60 chars`);
  if ((fm.description || '').length > 1024) bad(`${rel(f)}: description over 1024 chars`);
  if (!/\bUse (for|when)\b/.test(fm.description || '')) bad(`${rel(f)}: description does not say when to use it`);
  if (!/\bSkip\b/.test(fm.description || '')) bad(`${rel(f)}: description does not say when to skip it`);
  if (!/^## Never/m.test(body)) bad(`${rel(f)}: no "## Never" section`);
  const limit = s === 'dev-workflow' ? 20000 : 6000;      // always-loaded budget: keep skills small
  if (body.length > limit) bad(`${rel(f)}: ${body.length} chars, over the ${limit} budget`);
  // every references/x.md, rules/x.md, agents/x.md, scripts/x.sh named in the skill exists
  for (const m of body.matchAll(/`?((?:references|rules|agents|scripts|templates)\/[\w./-]+\.(?:md|sh|yml))`?/g)) {
    const target = m[1].replace(/^scripts\/dev-check\.sh$/, 'scripts/check.sh');
    if (!fs.existsSync(path.join(ROOT, 'dev-workflow', target))) bad(`${rel(f)}: points at missing ${m[1]}`);
  }
}
const wf = path.join(ROOT, 'dev-workflow');
for (const a of fs.readdirSync(path.join(wf, 'agents'))) {
  const f = path.join(wf, 'agents', a), fm = front(f);
  if (fm.name !== a.replace(/\.md$/, '')) bad(`${rel(f)}: name "${fm.name}" does not match file`);
  if (!fm.description) bad(`${rel(f)}: no description`);
  if (!fm.model) bad(`${rel(f)}: no model tier`);
}
const ruleFiles = dir => fs.readdirSync(dir, { withFileTypes: true }).flatMap(e => e.isDirectory() ? ruleFiles(path.join(dir, e.name)) : [path.join(dir, e.name)]);
for (const f of ruleFiles(path.join(wf, 'rules'))) {
  const txt = fs.readFileSync(f, 'utf8');
  // issue-log.md and safety-first.md are always on, so they carry no paths: frontmatter
  if (!['issue-log.md', 'safety-first.md'].includes(path.basename(f)) && !/^---\n[\s\S]*?\n---\n/.test(txt)) bad(`${rel(f)}: no frontmatter`);
  if (txt.length > 4000) bad(`${rel(f)}: ${txt.length} chars, over the 4000 budget`);
}
for (const stack of ['ts', 'go', 'csharp']) for (const r of ['api', 'database', 'code-style', 'testing'])
  if (!fs.existsSync(path.join(wf, 'rules', stack, `${r}.md`))) bad(`rules/${stack}/${r}.md missing`);
for (const t of ['ci-ts.yml', 'ci-go.yml', 'ci-csharp.yml']) if (!fs.existsSync(path.join(wf, 'templates', t))) bad(`templates/${t} missing`);
const pkg = require(path.join(ROOT, 'package.json'));
for (const s of SKILLS) if (!pkg.files.includes(s)) bad(`package.json files lacks ${s}`);

problems.forEach(p => console.log(`FAIL  ${p}`));
console.log(`${problems.length} problem(s) in ${SKILLS.length} skills`);
process.exit(problems.length ? 1 : 0);
