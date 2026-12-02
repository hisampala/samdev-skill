# Docs, changelog & project memory — same commit

## 1. Docs freshness
Any commit that changes behaviour updates the doc that describes it **in the same commit**. "Docs later" is not allowed.

| What changed | Doc to update |
|---|---|
| business rule, validation, status flow, permission, user-facing error string | test scenario doc (`docs/test/<area>/*.md`): rule text, `path:line`, linked test |
| test added / renamed / deleted / weakened | its scenario entry + area README "last updated" |
| user-visible feature, fix, security change | changelog entry (below) |
| route, env var, deploy step, ops command | matching `docs/*.md` + `.env.example` |
| new flow walked in browser | spec path in the QA/campaign README |
| agent or skill workflow | the rule/skill/agent file itself |

- **Analyse before writing:** `rg` the route / symbol / permission / error string across `docs/`; list every stale doc in the DONE report and the commit.
- `path:line` refs: re-check after editing a cited file. Cite a symbol next to the line (`billing.service.ts:1035 applyPayment`).
- Style: technical terms stay English; bullets/tables over prose; no "previously… then…" history (git has it); keep last 3 "last updated" lines.
- Never change anchors: headings, scenario IDs, `path:line`, test names, quoted UI strings, links, owner quotes.
- Builders list stale docs; QA updates test docs it touches; Lead does not commit until both lists are handled.
- After each phase: cheap static audit of touched areas; log `DOC-STALE` / `REF-STALE` as `ISS-n` in `tasks/issues.md`.

## 2. Changelog (`.changeset/` or `CHANGELOG.md`)
- Every feat / fix / security change ships a changelog entry in the same commit.
- Suggested layout: one folder per version `.changeset/<x.y.z>/`, one file per topic `<kebab-name>.md`, written for end users in the product's language.
- Same topic same version → edit existing file.
- **Never write secrets**: passwords, keys, env values, internal hosts/IPs, exploit details, real customer data, internal table/file names.
- Gate it with a check script if possible (frontmatter, version matches folder, banned words).

## 3. Project memory (`docs/memory/`, in git — not per-machine)
**Read**: `docs/memory/index.md` (one line per note) is imported by `CLAUDE.md`. Before any task, open every note touching it. Verify `path:line` before trusting.

**Write** when something cost real time and would again: measured limit, owner instruction, failed approach + why, cross-module trap. Not what code, git or `CLAUDE.md` already say.

```md
---
name: <kebab-case>
description: <one line ≤120 chars — the only part loaded each session>
type: feedback | project | reference
---
- fact bullets, numbers, commands, file/symbol names
- **Why:** …
- **How to apply:** …
Related: [[other-note]]
```

- One fact per file; English (cheaper tokens), owner quotes verbatim allowed.
- Body ≤ 25 lines / ~1.5 KB (hard cap 60). No narrative, no restating rules — link them.
- Merge before adding: existing note on same area → extend it. ≥3 notes on one topic → merge.
- Supersede, don't append: rewrite when facts change; delete wrong notes.
- No secrets, no customer data; hosts by alias, never bare IP.
- Regenerate the index in the same commit (e.g. a `memory-index` script that fails on missing/long descriptions).
- Per-machine caches (vector DBs, code-search indexes) stay out of git.
