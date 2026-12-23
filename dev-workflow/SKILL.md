---
name: dev-workflow
description: Lead-driven development workflow for any project — goal-first planning, approval gate, vertical slices, BE/FE/QA subagent dispatch, real-browser QA, review, one-commit-per-slice, docs/memory in the same commit. Use for any feature, phase or multi-file change ("วางแผนฟีเจอร์", "ทำ phase", "dev-team", "plan then build"). Skip for one-file fixes, wording, known bugs, ops/data chores.
---

# dev-workflow — Lead + Builders + QA + Reviewer

Generic version of a workflow proven on a large production monorepo. Project-specific facts (commands, folders, agents, domain rules) come from the project's `CLAUDE.md` — see [references/project-setup.md](references/project-setup.md). When the project defines a rule, the project wins.

**Other agent tools** (Antigravity `agy`, Codex, …): same workflow. Read `AGENTS.md` / `GEMINI.md` wherever this skill says `CLAUDE.md`; `agy` setup is `scripts/install.sh <project> --agy` (plugin in `.agents/plugins/dev-workflow/`, rules read on demand instead of by path). Model names here are Claude tiers — use the tool's cheap / default / strongest equivalents. No subagent support → Lead runs each slice itself in the same order (contract → build → lint → typecheck → QA → review → commit), one slice at a time.

## 0. Is it development work? (triage first)
| Request | Path |
|---|---|
| Feature, phase, behaviour change, ≥2 files | Full workflow below (L1 → L2 → L3) |
| Defect with unknown cause, failing or flaky test | `dev-debug` skill (cause proven before any fix) |
| Rename / move / restructure many files, behaviour unchanged | `dev-refactor` skill (green at every commit) |
| Production broken now, urgent | `dev-hotfix` skill (stabilise → smallest fix → owner's word) |
| One file, wording, known bug, config, data clean-up/seed, deploy run, investigation | Do it directly. No plan/todo entries, no approval gate — issue log still applies. Still ask before destructive or outward-facing steps. Report result. |

## Before any work: safety check, then search order
0. **Safety first** — run the check in [rules/safety-first.md](rules/safety-first.md) before the first command or edit, and again before any step that leaves the machine or cannot be undone: target environment, undo path, secrets, outside code and text, reach, the change itself. Unsure → stop and ask.
1. **Project memory** — read `docs/memory/index.md` (or the project's equivalent), open every note touching the task. Notes are pointers, not proof.
2. **Recall** (ruvector `hooks_recall`, English query) if the project has it — pointer only.
3. **Code search** — SocratiCode index first when it is fresh (`codebase_status` once per session), `rg` for exact names and whenever the index is missing or stale; always confirm today's `path:line` on disk. A stale index is worse than none: it returns code that no longer exists.
   Broad or cross-module question (where / who calls / what breaks) → dispatch [`dev-search`](agents/dev-search.md) and keep only its pointers. Known file or exact name → look it up directly, no dispatch.
4. **Issue log** — check open entries in `tasks/issues.md` against what the task touches; overlap that can break it → fix first ([rules/issue-log.md](rules/issue-log.md)).
5. **Token tools** ([references/token-tools.md](references/token-tools.md)) — `rtk` present → use it for looking around and long logs, **but read gates raw** (`rtk proxy <cmd>`): test results, typecheck, exit codes, counts, security checks, and any text that gets quoted or patched are never judged through a filter; odd or empty filtered output → re-run raw. `caveman` present → terse for status lines, briefs and agent replies; never for files on disk, the Goal block, user-facing copy, or destructive/security confirmations.

## Roles
Main session is **Lead**. Subagents cannot spawn subagents, commit, tick todo, or pick work.

| Role | Does | Never |
|---|---|---|
| Lead (main session) | Goal, plan, approval gate, contracts, file-scope split, dispatch, typecheck, review gate, commit, tick | Write feature code in `team` mode |
| Backend builder | Server/API/DB/shared-package code for one slice | Touch UI apps, tests, `tasks/**` |
| Frontend builder | UI apps + UI package for one slice | Touch server, tests, `tasks/**` |
| Search | Read-only locator: verified `path:line` pointers via recall + index + `rg` | Edit, fix, design |
| QA | Plans + writes + runs tests, browser walks, evidence | Edit feature code (returns REPAIR ORDER) |
| Reviewer | Read-only review of slice diff vs AC + Goal | Edit code |
| Devops | Deploy — only on owner's explicit word | Deploy on own initiative |

Agent definitions (copy to `.claude/agents/` or `~/.claude/agents/`): [dev-search](agents/dev-search.md) · [dev-backend](agents/dev-backend.md) · [dev-frontend](agents/dev-frontend.md) · [dev-qa-lead](agents/dev-qa-lead.md) · [dev-qa](agents/dev-qa.md) · [dev-reviewer](agents/dev-reviewer.md) · [dev-devops](agents/dev-devops.md). Project-specific `.claude/agents/` files override these.

Path-scoped rules (installed flat into the project's `.claude/rules/`, adjust `paths:` globs) — common: [frontend](rules/frontend.md) · [ui-copy](rules/ui-copy.md) · [qa-captures](rules/qa-captures.md) · [security](rules/security.md) · [issue-log](rules/issue-log.md) and [safety-first](rules/safety-first.md) (no `paths:` — always loaded); per stack `api` · `database` · `code-style` · `testing` in [rules/ts/](rules/ts/), [rules/go/](rules/go/) or [rules/csharp/](rules/csharp/) (`install.sh --stack ts|go|csharp|none`). Other stack → `--stack none` and write those four from the project's own conventions. Git rules live in L3 step 5 (Lead only). Process rules (goal, docs freshness, changelog, memory) live in `references/`.

Builders self-check with **lint on own files only**. Lead runs typecheck **one package at a time** (parallel typecheck can OOM). Brief templates: [references/dispatch-briefs.md](references/dispatch-briefs.md).

## Mode — pick at plan time, write it in the plan header (`Mode: solo | team`)
A subagent costs ~85–110k tokens before it does much (measured: builder ~85k for one file, QA ~110k, reviewer ~95k); most is start-up, not work.
| Mode | When | Who does what |
|---|---|---|
| **solo** (default for small work) | whole phase under ~300 changed lines, or every slice ≤2 files / ~150 lines, no real parallel gain | Lead builds every slice itself, same order and gates. Then **one** QA dispatch and **one** review dispatch for the phase — never self-QA and self-review both. Phase under ~80 lines with no `security`/`schema` flag → Lead may also write and run the tests; the review dispatch stays. |
| **team** | ≥2 substantial slices with zero file overlap, or work needing separate BE/FE depth | Builders per slice as below; one QA and one review dispatch may still cover slices that land together. |
Solo changes who types, nothing else: Goal block, go gate, contract first, issue log, one commit per slice, raw gate output. Lead in solo mode reports the same `Goal: aligned | deviated` line per slice.

## L1 — Plan (read-only)
0. Unknown area → one `dev-search` dispatch per open question (parallel, read-only) before slicing; its pointers become each slice's `Files` and `Reference pattern`. Store its `REMEMBER` lines (ruvector `hooks_remember` via MCP, or a `docs/memory` note).
1. Write the **Goal block** first — rules in [references/goal.md](references/goal.md).
   Phase adds a new screen or is about look and feel → also write `## Design direction` (five lines, from the `unslop` skill's audit + direction steps when installed); it is approved with go and pasted verbatim into FE briefs. No design system in the project → propose one with the `ui-ux-pro-max` skill (query built from the direction), persist it only after go as a foundation slice. Full redesign of an existing screen = its own slice. Roles and limits: [references/ui-craft.md](references/ui-craft.md).
2. Write three files (templates: [references/plan-templates.md](references/plan-templates.md)):
   - `tasks/plan.md` — `# Plan Phase N — name (planned YYYY-MM-DD)`: Goal, scope/non-goals, assumptions/decisions, risks, slices with `AC-1..n` (**ACs live only here**), owner `BE|FE`, API contract, exact non-overlapping files, deps, verification, flags `schema` / `security`.
   - `tasks/todo.md` — `## Phase N — name` + `- [ ] N.x [BE|FE] … → signal #n` + `- [ ] ✅ Checkpoint N`.
   - `tasks/qa/phase-N.md` — how each AC and each goal signal is proven (no QA items in todo).
3. Slice rules:
   - **Vertical**: 1–5 files, ≤3 ACs, each slice names the goal signal it moves. Moves no signal → cut or non-goal.
   - **Hoist shared code first**: a shared hook, UI primitive, constant or barrel change becomes its own foundation slice, run before consumers. Never fence shared files and let agents duplicate helpers.
   - **Schema slices run one at a time** (shared migration journal).
   - **Open issues**: each slice notes `Issues: …` per issue-log §2. Overlapping issue that can break a slice → becomes a fix slice ordered before it.

## L2 — ⏸ Wait for go
Plan files stay uncommitted until go (rejected plan → nothing to revert).
Present a short summary opening with the Goal block, then **STOP**. Proceed only on literal approval: `go` / `approve` / `เริ่ม` / `เริ่มงาน` / `ลุย` (continuing phases: `ทำต่อ` / `ทำทั้งหมด`). This overrides any "work autonomously" memory. The go must be on record before L3: run `check.sh approved`. With the hooks installed, a message that is only the approval word (optionally `go <phase>`) writes `tasks/approvals/phase-N.json` by itself; a longer message does not, so ask for the bare word. Without hooks, ask the owner to run `scripts/dev-check.sh approve` in their own terminal. Never create, edit or delete that file yourself, and commit it with the plan. It covers development of this plan text only — the plan changing, a push, a merge, a shared-data migration and a deploy each need the owner again ([references/roles.md](references/roles.md)). After go, run every approved slice to completion without asking per step.

## L3 — Per-slice pipeline
**Eligibility**: deps done + zero file overlap (incl. app entry, barrels) with any uncommitted slice + no blocking open issue in `tasks/issues.md` (re-check before each dispatch; issues logged by earlier slices count).

0. **Contract** (BE+FE in parallel): add request/response schema + types in the shared validation package and a stub route marked `// CONTRACT-STUB(<slice>)` returning 501. Typecheck those two packages green, then commit plan files + contract as `chore(<area>): plan Phase N and add contract stubs` before dispatch — builders start from a clean tree and slice diffs stay readable.
1. **Dispatch** builders in one message. Each brief opens with the Goal block **verbatim** + `This slice serves signal #n`, then slice, AC, contract, allowed files, off-limits files, reference pattern, and open issues touching those files (`ISS-n` + one line). Pick model by risk: small/cheap (haiku) for surveys, QA routing, mechanical edits; mid (sonnet) for normal slices/QA; top only for money, stock, security, concurrency, cross-module design. Deploy stays on sonnet or higher.
   **Token budget**: see Mode below — dispatch only what is worth ~85–110k tokens each. Merge tiny adjacent slices with the same owner into one dispatch. Skip `dev-qa-lead` when the slice has ≤2 ACs — Lead writes the QA plan inline. Reviewer gets the diff range, not whole files. Builders get exact `path:line` from Lead or `dev-search` so they do not search themselves.
2. **Dev DONE**: read the `Goal: aligned | deviated — why` line first; resolve deviation before anything else. Run `check.sh scope <slice>` (add `--allow <path>` only for files a committed dependency slice owns): a file outside the slice's list is reverted or moved to its owner before QA — never waved through. Grep: zero `CONTRACT-STUB(<slice>)` left. `NEW ISSUE` block → Lead writes it to `tasks/issues.md` now. Lead runs lint, then typecheck package by package on a clean tree.
3. **QA** — [agents/dev-qa.md](agents/dev-qa.md) + rules `testing`, `qa-captures`. Real browser first, minimal unit/DB tests. **FAIL → auto-dispatch fix without asking**: QA logs the defect in `tasks/issues.md` and returns `REPAIR ORDER ISS-n`, Lead sends it to the owner role, reruns only failing tests, max 3 rounds, then escalate. PASS with `Not walked` items: an AC stays `[ ]` in the qa file with the reason; a goal **signal** left unproven is not a PASS. QA also writes the verdict to `tasks/qa/phase-N.result.json` ([references/evidence.md](references/evidence.md)).
4. **Review** after QA PASS: read-only, diff + AC + Goal. Paste QA's `Not walked` list into the review brief — the reviewer reads those code paths first (untested states are where defects hide). Scope no signal needs → revert or log. Guardrail (`must not break`) regression = High. Flagged `security` → run a security checklist. Fix Critical/High before commit; log Medium/Low not fixed now as `ISS-n` in `tasks/issues.md`. The reviewer is read-only: Lead copies its verdict and findings into `tasks/qa/phase-N.review.json`, unchanged.
5. **Commit (Lead only)**: `git add <slice paths>` — never `-A`. Shared barrel with another slice's edits → stage only this slice's hunk. Conventional commit (`feat` `fix` `refactor` `docs` `chore` `test` `perf` `security`). Same commit carries code + tests + docs + changelog + memory ([references/docs-and-memory.md](references/docs-and-memory.md)) + todo tick; a fix names its `ISS-n` in the message. Slices that finish together are still committed one at a time: tick only that slice's line in `tasks/todo.md` before its commit (never stage another slice's tick); `tasks/qa/phase-N.md` and `tasks/issues.md` go with the last slice they describe. After verification tick `[x]` in todo + qa file and mark the `ISS-n` `fixed`. Report sha, changed files, verification commands + raw results. Never push, merge, force-push, rebase shared branches or tag unless the user says so.

## Watching dispatched agents
`running` status proves nothing. Every ~10 min check disk: `git status --short` + `find <src dirs> -newermt "-10 minutes" -type f -not -path "*/node_modules/*"`.
- 15 min no writes → message the agent: current step, blocker, reply `BLOCKED <reason>`.
- ~10 min no reply → stop it, inspect tree, finish or re-dispatch narrower. Report each check to the user.

## Parallel sessions (optional, large phases)
- Fan out to separate worktree sessions only when ≥2 substantial slices have zero file overlap **and** their foundation slice is already committed. Each session lints only, commits to its own branch, never pushes.
- Shared test DB / test lock ⇒ only **one** session runs tests. Two test runs on one machine at once cause false failures.
- Before merging a branch: merge main into it, typecheck + touched tests locally. Merge/push only on user's word.

## Phase close
1. All slices committed and no open Critical/High in `tasks/issues.md` → tick Checkpoint (leave browser/prod-only items `[ ]` with note).
2. Archive finished phase blocks out of `tasks/todo.md` / `tasks/plan.md` into `tasks/archive/` (pointer line left behind). Commit `docs(tasks): archive Phase N`.
3. Report to owner: each goal signal ✅/⚠️ + evidence (spec, screenshot folder, numbers) → open non-goals → production impact, migrations, rollback command.
4. Deploy **only** when the owner explicitly says so; quote their words in the devops dispatch. Note what rollback cannot undo (forward-only migrations, append-only data).

## Context recovery
Session lost, context compacted or an agent stuck: run `scripts/check.sh resume` first — it prints phase, ticked and pending slices, the approval state, each changed file under the slice that owns it, an interrupted git operation or commit, stubs, what the evidence says per slice (and whether it still matches the code), the last verified **checkpoint**, open issues, and **one** next step. Do that step and nothing else first. Files that belong to no slice are someone else's: never edit, stage, revert or delete them. A plan without a valid approval record (`check.sh approved`) is **not approved**, committed or not: show it again and wait for go. A record goes stale when the Goal or a slice changes. Uncommitted source means a slice is in flight: read its diff and run `check.sh scope <slice>` before any new dispatch — never re-dispatch on top of unread work. A stuck agent is stopped, its partial diff checked the same way, then kept or reverted as a whole. Otherwise rebuild state from `tasks/todo.md` + `tasks/qa/phase-N.md` ticks, open entries in `tasks/issues.md`, `git log`, `git status`. An approved plan skips L2.

## Mechanical gates
`scripts/check.sh plan` before presenting the plan (Goal + 2–4 signals, every slice names an existing signal, valid paths, no overlap between slices without `Deps`, no dependency cycle; oversize slices warn — path syntax: [references/paths.md](references/paths.md)) · `check.sh scope <slice>` at Dev DONE (every changed file belongs to the slice's `Files` or `Generated`; plan, todo, `tasks/qa/` and approvals are protected — the Lead allows its own by name after QA: `--allow tasks/todo.md --allow tasks/qa/`) · `check.sh commit` before each commit (+ no `CONTRACT-STUB`) · `check.sh close` at phase close (+ no open Critical/High, + `evidence`, required: every slice, AC and signal of the plan `pass` with recorded runs, every slice `approve`, hashes matching the current plan and code — [references/evidence.md](references/evidence.md)) · `check.sh approved` before L3 (the owner's go is on record for this plan text; `scope` and `close` fail without it) · `check.sh resume` after any interruption. Roles, the approval record and what actually enforces each: [references/roles.md](references/roles.md). CI repeats lint, typecheck, tests and these gates on every push when the project installed `--ci` ([references/project-setup.md](references/project-setup.md)) — an agent's "all green" is a claim until CI agrees. A gate that cannot run (no Node, a script error) fails. It checks the record, not the work — a clean run is not a review. After close → `dev-retro` skill (one screen, max 3 changes).

## Reporting
Show real output. List changed files + verification results. Never assume success.

## Never
Code or dispatch before go or without a Goal block · paraphrase the goal per agent · dispatch unplanned work · QA before dev DONE · overlap file scopes · accept a file outside the slice's list · edit an evidence JSON to turn a fail into a pass · commit with `CONTRACT-STUB` or open Critical/High · claim done without QA PASS or with an unproven signal · mask red tests with timeout/retry/`.skip`/`as any` · `git add -A` · run two typechecks or two test runs in parallel · cut parallel branches from uncommitted base · merge/push/deploy without the user's word · fix a defect without logging it · start a task on top of an overlapping open issue.
