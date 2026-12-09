---
name: impact-analysis
description: Read-only impact report for Phoenix, run BEFORE planning or editing any change to existing behaviour. Use it before changing shared logic, pricing, discounts, rates, VAT, stock, orders, invoices, permissions, exports or integrations (SAGE), SQL functions, procedures, views or tables, or anything called from more than one place; also for a request to add a charge, field or value to a screen, report, invoice or export ("customers want to see X on…", "add a surcharge for…"). It finds every C# caller, screen, API endpoint, SQL object, table, pricing copy and company database the change reaches, with file:line evidence, then stops for the developer to confirm scope.
---

# impact-analysis

Read-only. **Never edit, write or create a file in this skill**, and run no script except `pricing-copies.ps1` and `sql-refs.ps1`.
Copy the format of `output-template.md` (beside this file) exactly (except an early stop, §9): its sections, in
that order, and no extra blocks. Extra findings go under History or What was not checked.
Each fact gets evidence: `file › symbol  path:line` (or a commit). Cite a line only after `git grep -n`,
sql-refs or sql-tracer gave it. If a search wasn't run, say so; never guess. Search C# with a file filter (`-- '*.cs'`); never open config files.
**No absence claim without a search:** "there is no X", "X is blank" or "X is not set" needs a search result behind
it (`git grep` on the entity, the screens and the BLL; `sql-refs.ps1 -Name X` for SQL); otherwise write "not checked".

## 1. Change and starting symbols
- Restate the change in one line. Name the starting symbols: the methods, classes, screens, procs or tables the
  request points at. Find each one: `git grep -n -w -E '<Name>(Async)?' -- '*.cs'`.
- Read the area's note (`.claude/docs/modules/<area>.md`) and its row in `.claude/docs/code-map.md`.

## 2. C# callers, screens, API endpoints
- For each starting method, find its callers by both names: `git grep -n -w -E '<Name>(Async)?' -- '*.cs'`.
  Name the enclosing method of each hit, then repeat one level up, until you reach an entry point:
  - a screen: `PhoenixWin/Views/**` (a form and its event handler), or `Phoenix.SAGEService/**` (the SAGE desktop app);
  - an API endpoint: `Phoneix.API/Controllers/**`: verb + route from `[Route]`/`[Http*]` (ASP.NET Core drops
    the `Async` suffix from `[action]` names).
- List every caller, not only the first one. A BLL method can have a desktop caller and an API caller at once.
- A chain you could not follow to an entry point: write `stopped at <file › method  path:line>: <why>`, never only
  "not traced".
- For an export, report or integration, trace **every** BLL/DAL method and proc it calls, not only the first
  (the SAGE export uses `InvoicesBLL` → GetInvoicesSAGE **and** `InvoiceDetailsBLL` → GetInvoiceDetailsSAGE).

## 3. Pricing copies (if the change is near pricing)
Near pricing means: a price, rate, discount, school band, VAT, line total, or a method or proc that
`pricing.md` names. Then run:
`pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1`
Mark each row in LISTED and FOUND, and each SQL row, **affected / not affected / unsure**, with a one-line reason.
CALLER ONLY rows are callers: affected only if the copy they call is affected. Report any FOUND, NOT LISTED or
LISTED, NOT FOUND row as a note drift (propose /kit-update). If the change isn't near pricing, write "not near
pricing" and why, but still note any touched symbol that the script lists.

## 4. SQL objects and tables
- C# → SQL: in each touched DAL/BLL method, note the procs and functions it calls (`GetProcedures().<Proc>Async`,
  `FromSqlRaw`, function names); EF maps them in `Phoenix.EFCore/Innovation2EntitiesProcedures.cs` and `*Result.cs`.
- **Use the `sql-tracer` agent when it is available** (Agent tool, one starting name per call: each proc, function
  or SQL-calling method from the step above; calls can run in parallel). It returns the chain, the declared types
  and any rounding or conversion. Copy its rows into the SQL, Tables and History sections.
- Otherwise (or to check one fact): `1_DBObjects.sql` is UTF-16, so `git grep` can't see it. Run, one name per
  command, never a loop or a chain: `pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Name <identifier>`
  It runs without a permission prompt (the kit allows `-Name *` and `-Definition *`). If it fails, say so under
  "what was not checked".
- Read a definition for its types (`sql-refs.ps1 -Definition <identifier>`); report them and any narrowing (e.g.
  `numeric(5,2)` through `RETURNS decimal`, i.e. `decimal(18,0)`). **Never print SQL text in the report**: only
  `object › path:line` and declared types.
- Tables: the tables the touched procs, views and C# entities read or write. Check triggers on them (sql-refs lists
  them as `references trigger`); stock is kept by triggers (`stock.md`).

## 5. Scripts needed
- Any schema change (table, column, index) or SQL-object change (proc, function, view, trigger): a NEW upgrade
  script, drafted in the reply (a file only when the developer asks), never an edit to an existing script in
  `PhoenixRepository/Assets/DB/` (`rules/db-scripts.md`; the upgrade-script skill drafts it).
- A proc whose result shape changes: the EF procedure mapping and `*Result.cs` must be regenerated (`rules/efcore.md`).
- New seed rows (e.g. a form action): name the seed table; the seed goes in the new script too. None: "none" and why.

## 6. All company databases?
There is one master database (`Phoenix.EFCore.Master`: Company, AppSetting, TenantChangeTrackingVersion) and one
database per company (`Phoenix.EFCore`: everything else). Answer **yes** (a schema, SQL-object or seed change in
company tables reaches every company database), **master only**, or **no** (C# only), and say why.

## 7. History
For each touched method: `git log -L :<Method>:<path> --oneline` (or `git log -S'<Name>' --oneline -- <path>`),
and `git blame -L <start>,<end> <path>` on the lines that would change; only on `*.cs` paths (never on the SQL files). Cite the commits that explain why it is
like this. For pricing: for each commit that changed one copy's rate or total logic, run
`git show --stat <sha> -- '*.cs'` and flag it if it changed one pricing copy but not the others.

## 8. Confidence and what was not checked
- **high**: every caller traced to an entry point, SQL checked with sql-tracer or sql-refs, no unsure rows.
- **medium**: traced, but some rows are unsure or one search was skipped.
- **low**: a starting symbol wasn't found, SQL couldn't be checked, or the request is ambiguous.
List what was not checked: e.g. dynamic SQL strings, reflection, `*.Designer.cs` wiring, other repos, live data.

## 9. STOP
**Early stop.** If after steps 1–2, run in full (note, code-map row, every caller), the request itself is unclear
(what it applies to, its base or when it applies), skip the template: give your recommendation in 2–3 lines, then
the questions, and end your turn. The full report comes after the answers.
Otherwise, after the report, STOP if **any** holds: confidence is low; a pricing copy other than the one asked
about is affected or unsure; every company database is affected.
Either way: at most 2 questions, each with your proposed default ("Default: …"). Then end your turn: do not plan
or make the edit until the developer answers. If none holds, write "No stop: <reason>".
The STOP block (or "No stop") ends your reply: no end-of-task report after it; nothing was edited.
