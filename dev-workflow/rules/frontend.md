---
paths:
  - "apps/web/**/*"           # adjust to project's UI apps
  - "apps/admin/**/*"
  - "packages/ui/**/*"
---

# Frontend rules

- **Structure**: feature code in `features/<domain>/`, routes/pages in `app/` (or framework equivalent). UI package = presentational primitives only, no data fetching.
- **API access**: typed client generated/inferred from the server contract; no `as any`. No typed client possible (static page, no build step) → one small fetch wrapper per page that checks status and envelope, and the mirrored contract constants named in one place.
- **Theme**: semantic design tokens only (`text-ink`, `bg-surface`, `bg-brand-*`, `success/warning/danger`…). No raw hex, no ad-hoc palette classes. Project without a token layer → CSS custom properties declared once at the top, used everywhere. Follow the project's theme decision (e.g. light only).
- **States**: every data view has loading, empty, error and success states.
- **Responsive**: works at 375px, no horizontal scroll; tables collapse or scroll inside their own container.
- **Forms**: realistic example placeholder (never a repeated label) · password fields use the shared password component · client schema = server schema · show server `fields` errors inline · disable submit while pending.
- **Accessibility**: label every input; `aria-label` on icon-only buttons and kept when visible text is hidden; focus visible; keyboard reachable; colour never the only signal.
- **Copy**: follow [ui-copy rule](ui-copy.md). Never show internal phase/module/enum/table names.
- **Icons**: one icon library per file; pick names from the library's search/MCP, never guess. State chosen icon names in the DONE report.
- **Sensitive data**: masked by default; reveal only through the server reveal flow.
- Never run a production build while the dev server shares its output folder.
- Load the project's UI/UX skill before building or reviewing a page, form, dialog or table; paste its checklist into the DONE report.
- **Design source**: `design-system/<slug>/MASTER.md` exists → it is the source for colour, type, spacing, radius (page override first). `ui-ux-pro-max` skill installed → targeted lookups only (`--domain ux` / `--stack <stack>`, ≤3 per slice); never generate or `--persist` a design system inside a slice.
- **No slop**: before DONE, check the files you touched against the `unslop` skill's `references/signs.md` when that skill is installed (else the short list in the dev-workflow `references/ui-craft.md`). Use it as a do-not-introduce list only — no redesign, nothing outside your files; follow the `Design direction` in the brief; project tokens and glossary win. Redesigning an existing screen is its own planned slice.
