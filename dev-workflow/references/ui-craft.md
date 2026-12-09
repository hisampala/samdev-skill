# UI craft — using `ui-ux-pro-max` and `unslop` inside dev-workflow

Two separate skills, **not bundled here** — install each from its repository and keep its credit. This file only says when and how dev-workflow calls on them.

| Skill | Job | Use it for |
|---|---|---|
| [`ui-ux-pro-max`](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill) (MIT, nextlevelbuilder) | **Source** — searchable design data: styles, palettes, font pairings, UX and accessibility guidelines, chart types, per-stack guidance; generates a design system (`scripts/search.py … --design-system`, needs `python3`) | Choosing concrete values and patterns **before and while** building |
| [`unslop`](https://github.com/heydamir/unslop) (CC BY 4.0, Damir Sokolovsky, [@heydamir](https://x.com/heydamir)) | **Critic** — audit the signs of AI-looking UI → direction from the product → nine passes (spacing, color, icons, copy, type, layout, details, visuals, motion) | Giving the product its own character and checking the result **after** building |

Order when both are installed: unslop's *direction* first (character comes from the product, not from a catalogue) → `ui-ux-pro-max` query built from the direction's words → drop any result that contradicts the direction or is itself a sign of slop (template look, purple gradients, glows) → build → unslop's signs as the check.

Both optional. Present when the skill is listed (`ui-ux-pro-max`, `unslop` / `unslop:unslop`) or its folder exists (`.claude/skills/…`, `.agents/skills/…`, `~/.gemini/config/skills/…`, a plugin). Absent → say `<name>: absent` once and use the fallback list at the end.

## Why they need rules here
Run as written, unslop redesigns a whole screen and stops to ask the user; `ui-ux-pro-max` proposes a whole design system and can write files. A builder subagent has an exclusive file list, fixed ACs and cannot ask the user. So the work is split by role:

| Stage | Who | What from the skills | Limit |
|---|---|---|---|
| L1 plan — phase adds a new screen, or the Goal is about look and feel | Lead | unslop steps *Audit* + *Direction* only: the five-line direction (product, character, world, moments, signature) | Written into `tasks/plan.md` under `## Design direction`; the owner approves it with `go` — that is unslop's own stop point. No edits yet. |
| L1 plan — project has **no** design system yet | Lead | `ui-ux-pro-max`: `search.py "<product> <industry> <direction words>" --design-system -p "<name>"` → show the proposal in the L2 summary | Generate without `--persist` first. After go, `--persist` writes `design-system/<slug>/MASTER.md` (+ tokens) — list those files in a foundation slice and commit them with the contract. Existing `MASTER.md` → read it; `--force` only on the owner's word. Project already has tokens / a UI package → **do not generate**; lookups only. |
| Dispatch | Lead | Paste the direction into the FE brief as `Design direction:` (verbatim, like the Goal) | One direction per product area, reused across phases; never a new one per slice. |
| Build | FE builder | `ui-ux-pro-max`: read `design-system/<slug>/MASTER.md` (+ the page override) when it exists; targeted lookups for the component at hand (`--domain ux` / `--stack <stack>`, one concern per query, ≤3 queries per slice); its pre-delivery checklist. unslop: `references/signs.md` as a **do-not-introduce** list on the files it touches; `references/tokens.md` only where neither the project nor `MASTER.md` has a value | No redesign, no changes outside allowed files, no new palette or font. Never `--persist` / `--force` (writes outside the slice's files). Does not run unslop's direction step or full passes. |
| QA | QA | Screenshot of each new or changed screen checked against unslop `signs.md`; accessibility items from the `ui-ux-pro-max` checklist that a walk can show (focus, contrast, touch targets) | Signs found → listed in the reply, not a FAIL unless an AC or signal covers them. |
| Review | Reviewer | Signs introduced by this diff; values that bypass `MASTER.md` (raw hex, off-scale spacing, a third font) | New sign in new UI = Medium; contradiction with the approved direction = Medium; guardrail hit = High. |
| Redesign an existing screen | Lead plans it as its own slice or phase | Full unslop run (audit → direction → nine passes → checklist) | Goal signal is the audit list reaching zero for that screen; behaviour, content and section order stay. |

## What wins when they disagree
1. Project design system, theme decision and tokens (`CLAUDE.md` / `AGENTS.md`, UI package).
2. Approved `Design direction` (plan).
3. `design-system/<slug>/MASTER.md`, then its page overrides.
4. `ui-ux-pro-max` search results and unslop token values — suggestions only.
5. A builder's taste — last.
Project glossary and `ui-copy` rule win over any copy advice. Accessibility and the states in the `frontend` rule are never traded for looks.
unslop's RTL and CJK references apply when the screen is in those scripts.

## Needs the owner's word (never on own initiative)
Paid image generation · connecting an image service · the story video · snapshotting or redesigning a live site that is not this project · any redesign not in the approved plan · generating or regenerating a design system (`--persist`, `--force`) · adding fonts or packages a search result suggests.

## Report lines
- FE builder `UX checklist:` gains `· slop ✓/✗ (unslop signs | fallback list | absent)` and `· design system ✓/✗ (MASTER.md | project tokens | none)`; queries run are listed in one line.
- QA and reviewer name each sign as `<sign> — <where>`.

## Fallback when the skills are absent (short, generic)
Do not introduce: decoration on chrome (gradients, glows, coloured borders on nav, buttons, cards) · emoji used as icons or labels · more than one accent colour · spacing off the project scale · every card the same weight with nothing leading the eye · headline copy that shouts or says nothing specific · stock "glossy blob" visuals in place of the product · motion with no purpose. One element per screen carries the colour; the rest stays quiet. Use the project's spacing and type scale, one icon set (SVG, never emoji), visible focus, contrast that passes AA, touch targets ≥44px.
