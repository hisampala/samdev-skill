---
paths:
  - "apps/web/**/*"           # adjust to UI apps
  - "apps/admin/**/*"
  - "packages/ui/**/*"
  - "**/*copy*"
  - "**/*messages*"
  - "**/errors.ts"
---

# UI copy rules (generic — extend with the project's glossary)

Applies to every user-visible string: UI, validation messages, server error `message`, notifications.

## 1. Glossary
- Keep a project glossary table `Use → Never` per domain (people, core objects, money, stock, settings). One concept = one word everywhere.
- List allowed transliterations, banned transliterations (with replacement), and English terms kept as-is (codes, acronyms, brand names).
- Never leak internal identifiers: enum codes, table/module names, phase numbers, stack traces.

## 2. Sentences
- **Errors = `[what happened] — [what to do next]`**. No dead ends ("something went wrong", "cannot proceed").
- Active voice; name the actor or drop the subject. Avoid calqued passive.
- No pronoun "it" for objects — repeat the noun or omit. No developer slang or metaphors.
- Buttons: short `verb + object` ("Save", "Issue invoice"). No "Perform…"/"Execute…" padding.
- Show, don't tell: don't restate visible state; put prerequisites on the disabled reason; long explanations go to an info hint or empty state.
- Placeholders are realistic examples (`e.g. ULT-600`), never the label repeated.

## 3. Tone per surface
- Staff back-office: concise, direct, no polite particles or routine "please".
- Customer-facing app: warm, polite, addresses the user directly.
- Marketing site: business tone, no internal product names.

## 4. Thai projects
- Thai polite particles (`ค่ะ/ครับ`) only on customer surfaces. Avoid opening errors with `ไม่สามารถ…ได้`; avoid `ถูก…` passive except negative states (`ถูกระงับ`, `ถูกยกเลิก`).
- Buttons: verb + object, never `ทำการ…` / `ดำเนินการ…`.

## 5. Guards
Add guard tests that scan source strings for banned words and leaked codes, so the glossary is enforced automatically.
