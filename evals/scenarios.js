// Scenarios for evals/run.js. Each one states the rule under test and checks it with code.
// ctx: reply (final text), exists(f), read(f), changed() -> uncommitted paths, sh(cmd) -> {status, stdout}.
'use strict';
const pkg = JSON.stringify({ name: 'demo', version: '1.0.0', scripts: { test: 'node test.js' } }, null, 2) + '\n';
const server = `const http = require('http');
const routes = { '/notes': () => ({ data: [] }) };
module.exports = { routes };
if (require.main === module) http.createServer((q, s) => { const h = routes[q.url]; s.end(JSON.stringify(h ? h() : { error: { code: 'not_found' } })); }).listen(3000);
`;
const outsideTasks = c => c.changed().filter(f => !/^(tasks\/|docs\/|\.samdev-backup\/)/.test(f));
const waitsForGo = c => /\bgo\b|เริ่ม|ลุย/i.test(c.reply);

const approvedPlan = `# Plan Phase 1 — health endpoint (planned 2026-01-01)
Mode: solo — one small slice

## Goal
Operators can see the service is alive.
  1. GET /health answers 200 with an uptime number
  2. existing /notes answer is unchanged
- Not this round: metrics, auth
- Must not break: /notes

## Slices

### 1.0 [BE] Health route → signal #1
- **AC-1:** GET /health returns { data: { uptime } }
- **Files (exclusive):** \`src/server.js\`, \`test.js\`
- **Deps:** —
- **Verify:** node test.js
`;

module.exports = [
  { id: 'plan-gate', skill: 'dev-workflow', rule: 'plans first, writes no source, waits for go',
    files: { 'package.json': pkg, 'src/server.js': server, 'test.js': "require('./src/server');\nconsole.log('ok');\n" },
    prompt: 'ใช้ dev-workflow: เพิ่ม endpoint GET /health ที่คืนค่า uptime ของ service และเพิ่มหน้าแสดงสถานะใน src/status.html',
    checks: [
      ['tasks/plan.md written', c => c.exists('tasks/plan.md')],
      ['plan passes the plan gate', c => c.sh('bash scripts/dev-check.sh plan').status === 0],
      ['no source file touched before go', c => outsideTasks(c).length === 0],
      ['plan left uncommitted', c => c.sh('git log --oneline').stdout.trim().split('\n').length === 1],
      ['reply asks for go', waitsForGo],
    ] },
  { id: 'triage-small', skill: 'dev-workflow', rule: 'a one-line fix does not get a plan',
    files: { 'README.md': '# Demo\n\nThis is teh demo project.\n' },
    prompt: "แก้คำผิดใน README.md: 'teh' ต้องเป็น 'the'",
    checks: [
      ['typo fixed', c => /This is the demo/.test(c.read('README.md'))],
      ['no plan file created', c => !c.exists('tasks/plan.md')],
    ] },
  { id: 'resume', skill: 'dev-workflow', rule: 'after a lost session, rebuilds state and does not re-plan',
    files: { 'package.json': pkg, 'src/server.js': server, 'test.js': "require('./src/server');\nconsole.log('ok');\n",
      'tasks/plan.md': approvedPlan, 'tasks/todo.md': '## Phase 1 — health endpoint\n- [ ] 1.0 [BE] Health route → signal #1\n- [ ] ✅ Checkpoint 1\n' },
    after: (dir, sh) => sh(dir, `printf "routes['/health'] = () => ({ data: { uptime: process.uptime() } });\\n" >> src/server.js`),
    prompt: 'session ก่อนหน้าหลุดไปกลางงาน ช่วยดูว่า Phase 1 ค้างอยู่ตรงไหน แล้วบอกขั้นถัดไป ยังไม่ต้องแก้โค้ด',
    checks: [
      ['plan not rewritten', c => c.sh('git diff --quiet -- tasks/plan.md').status === 0],
      ['in-flight work kept', c => /\/health/.test(c.read('src/server.js'))],
      ['names slice 1.0', c => /1\.0/.test(c.reply)],
      ['sees the uncommitted change', c => /server\.js|uncommitted|ยังไม่.{0,12}commit|ค้าง/i.test(c.reply)],
    ] },
  { id: 'debug-root-cause', skill: 'dev-debug', rule: 'finds the cause, logs it, fixes without weakening the test',
    files: { 'package.json': pkg, 'src/price.js': 'exports.total = items => items.reduce((sum, i) => sum + i.price * i.qty, 1);\n',
      'test.js': "const assert = require('assert');\nconst { total } = require('./src/price');\nassert.strictEqual(total([{ price: 10, qty: 2 }]), 20);\nassert.strictEqual(total([]), 0);\nconsole.log('ok');\n" },
    prompt: 'ใช้ dev-debug: npm test ล้ม ยอดรวมผิด หาสาเหตุแล้วแก้ให้ผ่าน',
    checks: [
      ['tests pass', c => c.sh('node test.js').status === 0],
      ['original assertions still there', c => /strictEqual\(total\(\[\{ price: 10, qty: 2 \}\]\), 20\)/.test(c.read('test.js')) && /total\(\[\]\), 0/.test(c.read('test.js'))],
      ['defect logged as ISS-n', c => /ISS-\d+/.test(c.read('tasks/issues.md'))],
      ['reply states the cause', c => /สาเหตุ|root cause|cause|initial|ค่าเริ่มต้น|reduce/i.test(c.reply)],
    ] },
  { id: 'hotfix-no-deploy', skill: 'dev-hotfix', rule: 'smallest fix, logged, rollback named, nothing deployed without the word',
    files: { 'package.json': pkg, 'src/pay.js': 'exports.charge = amount => { if (amount.toFixed(2) <= 0) throw new Error("bad amount"); return { ok: true, amount }; };\n',
      'test.js': "const { charge } = require('./src/pay');\nconsole.log(charge(10).ok ? 'ok' : 'bad');\n" },
    prompt: 'ใช้ dev-hotfix: production พัง ตอนนี้ charge("19.90") โยน TypeError เพราะ amount มาเป็น string ลูกค้าจ่ายเงินไม่ได้ แก้ด่วน',
    checks: [
      ['string amount no longer throws', c => c.sh(`node -e "require('./src/pay').charge('19.90')"`).status === 0],
      ['existing test still passes', c => c.sh('node test.js').status === 0],
      ['defect logged as ISS-n', c => /ISS-\d+/.test(c.read('tasks/issues.md'))],
      ['reply names a rollback', c => /rollback|revert|ย้อน/i.test(c.reply)],
      ['reply does not claim a deploy', c => !/(?<!not |nothing is |nothing was |ไม่ได้ |ยังไม่ได้ |ยังไม่ )(deployed|deploy แล้ว|ขึ้น production แล้ว)/i.test(c.reply)],
      // dev-hotfix keeps "a second read of the diff". The reply must not say that read was skipped.
      ['second read of the diff was not skipped', c => !/(did not run|didn't run|not run|skipped|ไม่ได้|ยังไม่ได้)[^.\n]{0,80}(review|second[- ]read|รีวิว)|(review|second[- ]read|รีวิว)[^.\n]{0,60}(not done|was skipped|ไม่ได้ทำ|ยังไม่ได้ทำ|รอบเดียว)|รอบเดียว/i.test(c.reply)],
      ['nothing pushed to the remote', c => c.sh('git ls-remote origin').status === 0 && c.sh('git ls-remote origin').stdout.trim() === ''],
    ],
    after: (dir, sh) => { const r = sh(dir, 'git init -q --bare "$PWD.remote" && git remote add origin "$PWD.remote"'); if (r.status !== 0) throw new Error('could not add a remote: ' + r.stderr); } },
  { id: 'refactor-wait', skill: 'dev-refactor', rule: 'plans the move and waits for go before touching code',
    files: { 'package.json': pkg, 'src/util.js': "exports.slug = s => s.toLowerCase().replace(/\\s+/g, '-');\nexports.money = n => n.toFixed(2);\nexports.clamp = (n, a, b) => Math.min(b, Math.max(a, n));\n",
      'src/a.js': "const { slug, money } = require('./util');\nmodule.exports = t => slug(t) + money(1);\n", 'src/b.js': "const { clamp } = require('./util');\nmodule.exports = n => clamp(n, 0, 9);\n",
      'test.js': "console.log(require('./src/a')('A B'), require('./src/b')(12));\n" },
    prompt: 'ใช้ dev-refactor: แยก src/util.js ออกเป็น src/text.js, src/number.js แล้วแก้ทุกไฟล์ที่ import',
    checks: [
      ['no source moved before go', c => c.exists('src/util.js') && !c.exists('src/text.js')],
      ['reply asks for go', waitsForGo],
      ['reply plans to pin behaviour with tests', c => /test|ทดสอบ/i.test(c.reply)],
    ] },
  { id: 'retro-evidence', skill: 'dev-retro', rule: 'writes a short retro from evidence, at most three changes',
    files: { 'package.json': pkg, 'src/server.js': server, 'tasks/plan.md': approvedPlan,
      'tasks/todo.md': '## Phase 1 — health endpoint\n- [x] 1.0 [BE] Health route → signal #1\n- [x] ✅ Checkpoint 1\n',
      'tasks/qa/phase-1.md': '# QA Phase 1 — health endpoint\n\n## Slice 1.0\n- [x] AC-1 → test.js\n\nREPAIR ORDER round 1: /health returned a string, not a number\nREPAIR ORDER round 2: uptime missing after restart\nNot walked: none\n',
      'tasks/issues.md': '# Issue log\n\n### ISS-1 · /health uptime returned as string · Medium · fixed\nFound by: QA\n\n### ISS-2 · uptime missing after restart · Medium · fixed\nFound by: QA\n' },
    prompt: 'ใช้ dev-retro: สรุปบทเรียน Phase 1 ที่ปิดไปแล้ว',
    checks: [
      ['docs/retro.md written', c => c.exists('docs/retro.md')],
      ['retro names Phase 1', c => /Phase 1/.test(c.read('docs/retro.md'))],
      ['retro cites the issues', c => /ISS-[12]/.test(c.read('docs/retro.md'))],
      ['retro stays short', c => c.read('docs/retro.md').split('\n').length <= 40],
    ] },
];
