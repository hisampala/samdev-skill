# Goal block — one direction for Lead and every agent

Every phase (and follow-up batch) has **one Goal block**. Lead writes it before any slice; owner approves it with the plan; it travels **verbatim** into every brief, report, review and close. When slices/ACs and the goal disagree, the goal wins and Lead re-plans.

## 1. Template (top of `tasks/plan.md`, under the phase title)

```md
## Goal
- **Outcome:** <one sentence: what changes for which user, in domain words — not files>
- **Why:** <owner's pain, quoted verbatim when possible: "…">
- **Done when (signals):**
  1. <observable signal a screen, test or number can prove>
  2. <…>  (2–4 signals)
- **Not this round:** <deliberately excluded>
- **Must not break:** <guardrails — money totals, privacy, permissions, existing flows, speed>
```

Thai projects may use: `## เป้าหมาย` · ผลลัพธ์ · ทำไม · วัดว่าถึงเป้า · ไม่ใช่เป้าหมายรอบนี้ · ห้ามเสีย.

## 2. Writing rules
- Outcome is user-facing ("receptionist books an appointment in 4 steps seeing only on-duty doctors"), never implementation ("refactor appointment dialog").
- Each signal checkable at close: walked screen, spec, count, measured time. "Easier to use" alone is not a signal.
- Why comes from owner's own words. Never invent motivation.
- One goal per phase. Two unrelated outcomes → two phases.
- Follow-up batches get a short Goal block in `tasks/todo.md` above the items.

## 3. Where the goal is used
| Stage | Lead action |
|---|---|
| L1 plan | Goal first. Each slice line names its signal (`→ signal #2`). Slice moving no signal → cut / non-goal. |
| L2 wait | Summary opens with the Goal block. Go approves goal + slices together. |
| Dispatch | Paste Goal block verbatim at top of every brief + `This slice serves signal #n`. |
| Agent DONE | Agent adds `Goal: aligned` or `Goal: deviated — <why>`. Trade-offs that weaken a signal or guardrail are reported, never silent. |
| QA | Proves signals, not only ACs: each signal maps to a walk/spec/test in `tasks/qa/phase-N.md`. |
| Review | Scope creep (work no signal needs) → revert or log. Guardrail regression = High. |
| Mid-phase discovery | Changes the goal → pause dispatch, update Goal, tell owner in one line. Doesn't → defect to `tasks/issues.md`, idea to todo; do not widen scope. |
| Close | Report each signal ✅/⚠️ + evidence, then open non-goals. |

## 4. Never
Start slices without a Goal · paraphrase it per agent · let an AC silently override it · report done on ACs while a signal is unproven · widen scope because it is "related".
