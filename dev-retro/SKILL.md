---
name: dev-retro
description: Short retrospective after a dev-workflow phase closes — measure what the phase cost, find where the process slipped, and turn each lesson into one concrete change (rule, memory note, plan habit). Use for "retro", "สรุปบทเรียน phase", "ทำไม phase นี้ช้า/แพง", after phase close or after a hotfix. Skip mid-phase and for one-file work.
---

# dev-retro — evidence in, one change per lesson out

Facts only: every claim points to a commit, an issue, a QA file line or a measured number. No lesson without a change; no change without an owner file. Runs in the main session — never dispatch a subagent for it.

## 1. Collect (commands, not memory)
- Slices and commits: `git log --oneline <phase start>..HEAD`; fix commits: `git log --oneline --grep 'ISS-'`.
- Issues of the phase: `rg -n "^### ISS-" tasks/issues.md` (+ archive) — count by severity, by who found it (QA / reviewer / builder / production), open vs fixed.
- QA: `tasks/qa/phase-N.md` — unticked items, `Not walked` entries, REPAIR ORDER rounds per slice.
- Cost: subagent tokens and duration from each dispatch result (dispatch count × role); note when Lead did the slice directly. Add one row to the project's cost log (dev-workflow `references/cost-benchmark.md`) so solo and team runs can be compared on real numbers.
- Plan drift: slices added, cut or re-ordered after go; ACs changed after go; Goal changed (should be rare — say why).
- Gate script, if installed: `scripts/check.sh close`.

## 2. Read the signals
| Symptom | Usual cause | Change to consider |
|---|---|---|
| Slice needed ≥2 QA rounds | AC vague, contract wrong, missing reference pattern | tighten the AC template / add the pattern to memory |
| Defect found by reviewer in a state QA did not walk | state not forced | add the forcing recipe to the QA rule |
| Defect found after commit or in production | gate missing or skipped | add a guard test; name the gate that should have caught it |
| Builder went out of scope / `Goal: deviated` | brief unclear, file split wrong | fix the brief template or the slice split |
| Dispatch cost far above the work (small diff, big tokens) | slice too small to delegate | raise the solo threshold for this project |
| Same question searched twice | nothing written back | memory note |
| Rule ignored more than once | rule unclear, wrong place, or wrong | rewrite, move, or delete it |

## 3. Write the result
Append to `docs/retro.md` (create if missing), newest first — keep it short:
```md
## Phase N — <name> · <YYYY-MM-DD>
- Size: <slices> slices · <commits> commits · <dispatches> dispatches · ~<tokens> subagent tokens
- QA: <rounds per slice> · not walked: <n> · issues: <found> found / <open> open (by finder: QA n · review n · prod n)
- Went well: <1–3 facts>
- Slipped: <fact → evidence (sha / ISS-n / file:line)>
- Changes made: <file changed — what> (one per lesson)
- Not changed, and why: <…>
```

## 4. Apply the changes now
- Each lesson → edit the owner file in the same commit: project rule (`.claude/rules/…`), `CLAUDE.md` / `AGENTS.md`, a memory note, or a plan/brief habit recorded in memory.
- A lesson about the generic skill itself (not this project) → write it under `Changes proposed upstream` in the retro; do not edit the vendored skill copy silently.
- Max 3 changes per retro. More candidates → keep the three with the strongest evidence, list the rest.
- Commit `docs(retro): Phase N`. Never push without the user's word.

## Never
Blame an agent or a person · record a feeling as a finding · add a rule for something that happened once and cost little · let the retro grow past one screen · close a retro with zero changes and zero reasons.
