# Cost benchmark — solo vs team

Use this to choose `Mode:` on real numbers, and to keep the numbers current. All figures are tokens (input + output) unless marked.

## Measured so far

| Run | Mode | Size | Tokens | Source |
|---|---|---|---|---|
| Notes trial phase, Bun + TS sandbox | team | 2 slices, ~200 changed lines | BE 86k · FE 85k · QA 111k · reviewer 93k = **375k** in subagents, plus the Lead session | dispatch results, one run |
| Skill text loaded | either | — | ~1.3k always loaded · ~7–9k per phase | file sizes |
| Behaviour evals (`evals/run.js`), Sonnet | solo, headless | 7 small scenarios, 1–3 files each | 234k–870k per scenario, $0.27–$0.42 each, 12–53 s — almost all cached input re-read each turn; the range depends on the plugins and rules the machine loads | CLI usage report, one run each, 2026-12-09 |

Not measured yet: a full **solo** phase on the same task as a team phase. Until one exists, the comparison below is an estimate, and is labelled so.

## Rule of thumb (estimate)

A subagent costs about 85–110k tokens before it writes anything useful, because it re-reads the brief, the rules and the code. So:

| Phase size | Likely cheaper | Why |
|---|---|---|
| 1 slice, ≤ ~150 changed lines, one layer | solo | a team run spends 3–4 agent start-ups (~350k) on work a single session does in well under that |
| 2–3 slices, BE + FE in parallel, UI to walk | team, with QA merged per phase | parallel builders save wall-clock time; independent QA starts to pay for itself |
| Money, stock, auth, concurrency, migrations | team, whatever the size | the cost of a missed defect is larger than the agents |

Team mode buys independence (the checker did not write the code) and wall-clock time. It never buys tokens.

## Keep it measured

After each phase, `dev-retro` adds one row to `docs/cost-log.md` in the project:

```md
| Date | Phase | Mode | Slices | Changed lines | Dispatches | Subagent tokens | Lead tokens | QA rounds | Issues found | Minutes |
|---|---|---|---|---|---|---|---|---|---|---|
| 2026-01-12 | 3 | team | 2 | 214 | 4 | 375k | — | 1 | 2 | 38 |
```

- Changed lines: `git diff --shortstat <phase start>..HEAD`.
- Subagent tokens: the usage line of each dispatch result; Lead tokens when the client shows them, else `—`.
- Five rows of each mode on comparable work is enough to replace the estimate above with the project's own threshold. Write that threshold into the project instruction file (`Mode default: solo under N lines`).

## Benchmark on purpose
To compare modes on the same task: cut two branches from the same commit, run the same Goal block once with `Mode: solo` and once with `Mode: team`, and log both rows. Compare tokens, minutes, and defects found after merge — a cheaper run that ships a defect did not win.
