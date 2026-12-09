# Dispatch briefs (Lead side)

Briefs are self-contained: subagents know only what the brief says. When caveman is active add one line to every brief: `Reply: terse — fragments, no preamble, exact paths/errors/numbers; files you write stay in normal prose.` (conditions: [token-tools.md](token-tools.md)). Brief = slice facts only. Standing rules and output formats live in the agent files — never repeat them.

| Agent | Output format defined in |
|---|---|
| dev-search | `Answer · Mode · Pointers · Tests · gaps · REMEMBER` |
| dev-backend / dev-frontend | DONE report (`Status · Goal · Files · AC · Check · Docs made stale`) |
| dev-qa-lead | QA plan |
| dev-qa | PASS/FAIL reply + `REPAIR ORDER` |
| dev-reviewer | `path:line · severity · problem · fix` |
| dev-devops | deploy report |

## Search brief

```
Question: <one question — where / what calls / what breaks / how does X flow>
Known: <names, routes, error text, files already seen>
Scope: <dirs to stay in | whole repo>
Need: <pointers only | + tests | + impact list>
```
One question per dispatch; several questions → several dispatches in one message.

## Builder brief (BE or FE)

```
<Goal block — verbatim>
This slice serves signal #<n>.

Slice: N.x [BE|FE] <title>
AC:
- AC-1 …
Contract: <route, method, request schema, response shape>
Allowed files: <exact list>
Off-limits (parallel slices): <files>
Reference pattern: <path:line of a similar, good implementation>
Design direction: <five lines verbatim from the plan — FE slices with new/changed screens | n/a>
Open issues on these files: <ISS-n — one line | none>
Lint command: <lint> <files>
```

## QA brief

```
<Goal block — verbatim>
Slice N.x · AC: <list> · changed files: <list>
Flows to walk: <flow → URL/role> · seed: <exists | add to seed:uat>
Existing specs: <paths | none>
Browser tool: <what this project has> · evidence archive: <path | none — skip>
```

## Review brief

```
<Goal block — verbatim>
Slice N.x · AC: <list> · diff: `git diff <range> -- <paths>` · flags: <security | schema | none>
QA: <PASS + test counts> · Not walked: <QA's list verbatim | none>
Accepted by Lead: <deviations already agreed, e.g. extra status code | none>
```

## Devops brief
Quote the owner's ship instruction verbatim + approved sha.

## Handling replies
- `BLOCKED` / `NEEDS_CONTRACT_CHANGE` → fix scope or contract, re-dispatch; never let the agent widen scope itself.
- `dev-search` says `INDEX MISSING` or `absent → rg` → Lead decides whether to index (SocratiCode `codebase_index`, once per project); its pointers are still valid, they were read on disk.
- `NEW ISSUE` → append to `tasks/issues.md` before anything else; overlaps a pending slice → order its fix first.
- `REPAIR ORDER` → dispatch to its `owner` at once with the order pasted, rerun only failing tests, max 3 rounds, then escalate to the user.
- Red only on fresh DB / CI but green locally → test lacks self-sufficiency → route to QA, not the builder.
