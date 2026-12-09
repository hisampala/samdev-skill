# Token tools — rtk and caveman: when to use, when not

Both are optional. Check once per session; absent → work normally and do not mention it again. A skill cannot switch a plugin on — these rules say how to behave when the tool is there, and what to imitate when it is not.

## rtk (output filter for shell commands)
Present when `command -v rtk` succeeds. Where a hook rewrites commands automatically (`git status` → `rtk git status`), the rules below still decide when the filtered result may be trusted.

| Use rtk (filtered) | Run raw (`rtk proxy <cmd>` or the plain binary) |
|---|---|
| Looking around: `ls`, `tree`, `find`, `grep`, `git log/status/diff --stat`, `gh`, `docker ps`, dependency lists | **Gates**: test runs, typecheck, lint, build — whenever the result decides PASS/FAIL |
| Long logs while hunting for the failing line (`rtk err`, `rtk log`, `rtk test` to locate) | Exit codes, counts, sha, branch/ahead-behind state used in a report or a commit decision |
| Reading a big file for orientation (`rtk read`) | Exact text that will be quoted, diffed or patched: error lines, snapshots, `git diff` fed to a reviewer, `git apply` input |
| Big JSON / tables to find one field | Security checks, migration output, anything touching production |

- Filtered output looks wrong, empty, or contradicts the task (`fatal`, `0 matches`, missing files) → **re-run raw before believing it**. A filter can drop the decisive line.
- Locate with rtk, then prove raw: `rtk test` to find the failing file → run that file raw and quote its summary.
- Reports quote raw output only. Never paste a filtered summary as evidence of a gate.
- Subagents inherit the same hook: briefs for QA and review say `gates raw` (already in their formats).

## caveman (terse reply style)
Present when the session shows caveman mode active or the plugin is installed. Not present → the same effect comes from the report formats in the agent files; keep replies inside those formats.

| Terse (fragments, no filler, no recap) | Normal prose, never compressed |
|---|---|
| Lead ↔ user status lines and progress notes | Anything written to disk: code, comments, commit messages, `tasks/plan.md`, `tasks/issues.md`, docs, memory, changelog, PR text |
| Subagent → Lead replies (DONE report, QA reply, review findings, search answer) | The **Goal block** — always verbatim |
| Brief bodies outside the Goal block: slice facts as fragments | User-facing copy (UI strings, error messages) — ui-copy rule decides |
| Listing changed files, commands run, counts | Security warnings, destructive or irreversible confirmations, deploy / rollback questions |
| | A step-by-step sequence where order matters, or when the user asks to clarify |

- Never compress away: negations (`not`, `never`, `only`, `except`), numbers and units, paths, commands, exact error strings, `ISS-n`, AC and signal numbers.
- Never invent abbreviations; a full word is cheaper than a guess.
- The L2 summary (plan presented for `go`) is terse **except** the Goal block and anything the owner must decide.
- Dispatch brief line when the tool is present: `Reply: terse — fragments, no preamble, exact paths/errors/numbers; files you write stay in normal prose.`

## Order of savings (biggest first)
1. Do not dispatch what Lead can do (Mode: solo) — one subagent ≈ 85–110k tokens.
2. Give exact `path:line` so nobody re-searches.
3. rtk on exploratory output.
4. Terse replies.
Never trade a raw gate or an exact quote for any of these.
