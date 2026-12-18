# Compatibility

What was actually run, and where. Four states are used and nothing else:

- **Tested** — run on that runtime, by the tests or by hand, with the result recorded here.
- **Emulated** — exercised by a test that feeds the runtime's documented input to our code, without the runtime itself.
- **Unverified** — expected to work from the documentation; not run.
- **Unsupported** — the feature does not exist there, or there is no installer target.

Checked on 2026-12-10 with Claude Code CLI 2.1.339, Antigravity CLI (`agy`) 1.5.25 and Codex CLI 0.163.0, on macOS 15 (arm64).

## By runtime

| Feature | Claude Code CLI | Claude Code desktop and IDE | Antigravity (`agy`) | Codex CLI, Cursor, Gemini CLI |
|---|---|---|---|---|
| Install target | Tested (`.claude/`) | same files as the CLI: Unverified | Tested (`.agents/plugins/dev-workflow`, `agy plugin validate` passes: 5 skills, 7 agents) | Unsupported: no installer target |
| Skills load | Tested on 1.1.2 (7 eval scenarios on Sonnet, 2026-12-09, results in `evals/results/`). Not re-run on this version | Unverified | Unverified: no session was run | Unsupported |
| Gate script (`scripts/dev-check.sh`) | Tested | Tested: it is a shell command, independent of the runtime | Tested, same reason | Tested, same reason: copy the two files by hand |
| Subagents with tool lists | Tested (`dev-qa` dispatched in a real run) | Unverified | Agents are copied **without** tool lists (agy rejects the keys): read-only roles are Instructed only | Unsupported |
| Approval from a typed `go` (`UserPromptSubmit` hook) | Tested, one real run | Unverified | Unsupported: the plugin has no hooks. The owner runs `scripts/dev-check.sh approve` in a terminal | Unsupported: same fallback |
| Role guard (`PreToolUse` hook) | Tested for two denials in real runs; all other rules Emulated by 41 tests on the hook input | Unverified | Unsupported | Unsupported |
| QA browser rule (`QA browser:` line) | Gate check: Tested by `tests/run.sh`. Hook refusal: Emulated on the hook input; no real session was run. Obscura itself was driven by hand, see below | Unverified | Gate check works; no hook | Gate check works; no hook |
| Path-scoped rules | Unverified: files are installed with `paths:` globs; not checked that the runtime applies them | Unverified | Unsupported by agy: one always-on rule file plus an index | Unsupported |
| Behaviour evals (`evals/run.js`) | Tested: the runner drives this CLI | — | Unsupported: the runner does not drive `agy` | Unsupported |

Without hooks the workflow still works, with weaker guarantees: every role rule becomes detection (`scope` gate) or instruction, and approval needs the owner to run one command. This is stated per rule in [roles.md](../dev-workflow/references/roles.md).

## Obscura as the QA browser

Tried on 2026-12-15: Obscura 0.2.9, the official Docker image on macOS arm64, driven through its MCP server by a small script, against one synthetic page with Thai text, a grid, a table and a form. One page, one run: an indication, not a verdict.

| Check | Result |
|---|---|
| Behaviour walk through MCP (navigate, fill, select, click, evaluate, console) | Worked. The form saved, the error state appeared, console messages were returned |
| Dev server on the host | Reached at `host.docker.internal` only with `--allow-private-network`, and only when the server listened on all interfaces, not on `127.0.0.1` alone |
| Local files | `file://` is refused by the MCP server; the page had to be served over HTTP |
| Thai text, image as shipped | Every Thai character drawn as an empty box: the image has no Thai font |
| Thai text with `--font-dir` (Tahoma, Ayuthaya, Silom) | Mostly readable, but words with sara am (กำลัง, จำนวน, น้ำ) were drawn as boxes or misplaced marks, letter spacing differed from Chrome, and table headers lost their bold |
| HTML form validation | A submit click on a form with an empty `required` field ran the submit handler. Chrome blocks that submit |
| Tool names | `browser_navigate`, `browser_click`, …; under an MCP server named `obscura` they match the `QA browser: obscura` rule |

Consequence for a plan: `QA browser: obscura, visual: <a Chromium-based tool>`. Obscura alone is not enough for a Thai interface, and a behaviour AC that depends on native form validation needs the `visual` browser as well.

## By platform

| Platform | Gate script and installer | Hooks |
|---|---|---|
| macOS arm64, Node 26 | Tested locally: `tests/run.sh`, `tests/pack.sh` | Tested |
| macOS, Node 22 and latest | Tested in CI | Emulated in CI |
| Ubuntu, Node 22 and latest | Tested in CI | Emulated in CI |
| Windows with Git Bash or WSL | Unverified. The installer and the gate entry point need bash | Unverified |
| Windows without bash | Unsupported | Unsupported |
| Node older than 22 | Unsupported: the CLI and the gate refuse to run | — |

## Stacks

The gates read only the plan, the task files and git, so they do not depend on the project's language. The rule files and CI templates exist for TypeScript (`--stack ts`), Go (`--stack go`) and C# 9 and later (`--stack csharp`); `--stack none` installs neither. Real use so far: TypeScript and Go monorepos. Other stacks: Unverified.

## What would change a row

- `agy`: one full phase run by hand, recorded here, moves "Skills load" to Tested.
- Codex and others: an installer target and a session run. Not planned; see [roadmap.md](roadmap.md).
- Windows: a CI job on `windows-latest` with Git Bash.
