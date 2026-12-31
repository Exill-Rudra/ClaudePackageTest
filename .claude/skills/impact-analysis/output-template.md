# impact-analysis: what the answer contains

Order: effort line → answer → design → impact → also noticed → not checked → confidence → questions → one next step. Aim for 35 short lines, about 400 words: one line per point, what and where, not how you found it.
Check every impact row, but print only the affected or unsure ones; name the rest in one line: "Checked, not affected: …". Evidence is `file › symbol  path:line` from this session.
SQL: `object › path:line` and declared types only, never SQL text.

```
<Effort: S|M|L · <n> files · <companies> · verified by <build, pricing-copies -Changed, SELECT, …> · main risk: <one line>>
<Answer: 2–4 lines. What to do and why. The main alternative in one line, and why not.>

**Design** (on stated defaults: "Default: …")
- <the concrete change: tables/columns, SQL objects, C# methods, screens, reports, seed rows>

**Impact**
- Callers and entry points: <every C# caller up to a screen, API endpoint or the Sage service; sync and Async names>
- Pricing copies: <affected | not affected | unsure, per copy, from pricing-copies.ps1>
- SQL objects and tables: <procs, functions, views touched; declared types and any narrowing (RETURNS decimal → 7.5 becomes 8)>
- Triggers: <stock triggers; audit-log TRG_<Table>_Log/_Log_Delete and <Table>_Log in the log DB>
- Screens and reports: <how each loads and saves the value: the save-method line AND the designer binding line>
- Scripts and EF: <new upgrade script; EF regeneration; seed rows>
- Company databases: <every company | master only | none>: <why>
- Business decisions: <for a new or changed business rule, the decisions it raises: is it allowed (legal), VAT and finance treatment, refunds or later changes, partial payment; named for the business to decide, not answered>

**Also noticed:** <at most 2, the ones that matter most; outside the checklist, in code you read: one line each, `file › symbol  path:line`, bug or pattern-risk; or "none">
**Not checked:** <searches not run, dynamic SQL, reflection, other repos, live data>
**Confidence:** <high | medium | low>: <why>

**Questions** (at most 2, only if the answer would change)
1. <question>? Default: <the default the design above already uses>

<one offered next step>
```
