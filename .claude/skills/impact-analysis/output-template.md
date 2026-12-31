# impact-analysis: the shape of the answer

The developer reads this to decide "go" or not. Aim for 25 short lines, about 300 words: one line per point, what and where, not how you found it.
Print only what changes the work or the decision; the rest of what you checked goes in one line. Evidence is `file › symbol  path:line` from this session. SQL: `object › path:line` and declared types, never SQL text.

```
<Effort: S|M|L · <n> files · <companies> · verified by <build, pricing-copies -Changed, SELECT, …> · main risk: <one line>>
<Answer: 2–4 lines. What to do and why. The main alternative in one line, and why not.>

**Design** (on stated defaults: "Default: …")
- <the concrete change: tables/columns, SQL objects, C# methods, screens, reports, seed rows, new upgrade script, EF regeneration>

**What it reaches** (only what needs a change or could go wrong)
- <callers and entry points, pricing copies by name, SQL objects with any narrowing (RETURNS decimal → 7.5 becomes 8), stock and audit triggers, screens and reports, company databases>: <what happens there>
Checked, no change needed: <the others, by name, in one line>

**For the business to decide:** <only for a new or changed business rule: is it allowed, VAT, refunds, later changes; named, not answered>
**Also noticed:** <at most 2, outside the request, one line each with `file › symbol  path:line`: a bug (with the input that goes wrong) or a pattern-risk>
**Not checked:** <searches not run, dynamic SQL, other repos, live data> · **Confidence:** <high | medium | low>: <why>

**Questions** (at most 2, only if the answer would change the design)
1. <question>? Default: <the default the design above already uses>

<one offered next step>
```
Leave out a part that has nothing to say, except **Not checked**.
