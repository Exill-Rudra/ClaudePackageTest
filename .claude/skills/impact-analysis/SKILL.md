---
name: impact-analysis
description: Read-only impact check for Phoenix, run BEFORE planning or editing any change to existing behaviour. Use it before changing shared logic, pricing, discounts, rates, VAT, stock, orders, invoices, permissions, exports or integrations (SAGE), SQL functions, procedures, views or tables, or anything called from more than one place; also for a request to add a charge, field or value to a screen, report, invoice or export ("customers want to see X on…", "add a surcharge for…"). It finds every C# caller, screen, API endpoint, SQL object, trigger, table, pricing copy and company database the change reaches, with file:line evidence, and answers with the recommended design on stated defaults, what is affected, and at most 2 questions. A request whose purpose or result is missing goes to scope-change first.
---

# impact-analysis

Read-only. **Never edit, write or create a file in this skill**, and run no script except `phx-find.ps1`,
`sql-refs.ps1` and `pricing-copies.ps1`. The goal is to find everything the change reaches and be right about it;
then answer in the order of `output-template.md` (beside this file).
Every fact gets evidence you read this session: `file › symbol  path:line`. If a search wasn't run, say so.

## 1. Understand the request
- Restate it in one line. Name the starting symbols AND the words a user would use ("next day", "school band",
  "delivery date").
- Run `pwsh -NoProfile -File .claude/scripts/phx-find.ps1 <name> "<phrase>" …` on them in one call. Read the area's note and its
  `code-map.md` row as a map, then read the code the hits point to.
- A word in the request that names data (a dispatch method, status, charge, band, VAT code) is a ROW: phx-find on its
  words shows the seed rows in `3.2_DataSeed.sql` with their codes. Use the codes in the design.

## 2. Callers and entry points
- For each starting method, find its callers by both names (`<Name>` and `<Name>Async`; phx-find or
  `git grep -n -w -E '<Name>(Async)?' -- '*.cs'`). Repeat one level up until an entry point:
  a screen (`PhoenixWin/Views/**`, form + event handler), the Sage service (`Phoenix.SAGEService/**`), or an API
  endpoint (`Phoneix.API/Controllers/**`: verb + route; ASP.NET Core drops the `Async` suffix from `[action]`).
- List every caller, not only the first. A chain you can't follow: `stopped at <file › method  path:line>: <why>`.
- For an export, report or integration, trace **every** proc it calls (the SAGE export uses `GetInvoicesSAGE`
  **and** `GetInvoiceDetailsSAGE`).

## 3. Pricing copies (a price, rate, discount, school band, VAT, line total, or anything pricing.md names)
Run `pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1` and mark each copy and SQL row **affected / not
affected / unsure** with a one-line reason. CALLER ONLY rows are affected only if the copy they call is. A FOUND, NOT
LISTED or LISTED, NOT FOUND row is a note drift: say so in one line at the end (CLAUDE.md).
**Making the change in every copy:** `pricing-copies.ps1 -Show <Term>` (e.g. `SchoolPrice`, `VAT`) prints each copy's
lines that touch it, side by side, in one call. Mark each difference **intended** (pricing.md explains it, e.g. returns
have no finishes) or **drift** (no reason found: say so, don't silently copy it). Propose the same edit per copy (money logic: a
"go" first, CLAUDE.md, Making a change). After editing, run `pricing-copies.ps1 -Changed`: every copy should be CHANGED or have a
stated reason; then `-Show` again so the developer sees every copy changed alike.

## 4. SQL, tables, triggers, screens
- For each proc or function on the path, run `pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Definition <name> <name> …`
  yourself (up to 5 in one call). Use the `sql-tracer` agent only for a long chain (4+ objects); it is slower. Report declared types and any
  narrowing (CLAUDE.md trap 2). Never print SQL text: `object › path:line`.
- Tables touched: their triggers. Stock is kept by triggers (`stock.md`). Logged tables: trap 5.
- Screens: how the screen loads and saves the value. Check the save method AND the designer binding
  (`DataBindings` / `FieldName` lines; phx-find prints them and flags hidden controls). A commented-out hand-copy line
  does not mean "not saved"; a bound but hidden control means users can't set it.

## 5. Scripts, EF and companies
- Schema or SQL-object change: a NEW upgrade script (`upgrade-script` skill: in the plan, then a new file once approved);
  never an edit to an existing script in `PhoenixRepository/Assets/DB/`.
- A proc whose result shape changes, or a new column: EF regeneration (`rules/efcore.md`). New seed rows: name them.
- `Phoenix.EFCore.Master` (Company, AppSetting, TenantChangeTrackingVersion) is the master database; everything else is
  one database per company. Say **every company**, **master only** or **none (C# only)**, and why.

## 6. History (when it explains why the code is like this)
`git log -L :<Method>:<path> --oneline` or `git log -S'<Name>' --oneline -- <path>` on `*.cs` paths. For pricing,
flag a past commit that changed one copy but not the others (`git show --stat <sha> -- '*.cs'`).

## 7. Answer
Follow `output-template.md` (aim for about 400 words): the answer and the **recommended design on stated defaults** first, then
what is affected, anything else noticed, what was not checked, confidence, at most 2 questions (each with the default the
design already uses), and one offered next step as the last line.
- Hold the design back only when two readings of the request lead to different designs: then give each in two lines
  and ask which.
- Then CLAUDE.md "Making a change" decides: without a "go", wait for one; with a "go" already given, implement unless
  you found something the developer likely doesn't know that changes the change.
- Confidence: **high** (every caller traced to an entry point, SQL checked, no unsure rows), **medium** (traced, some
  rows unsure or a search skipped), **low** (a starting symbol not found, SQL not checked).
- **Look past the checklist** before you send: anything else in the code you read that can give a wrong result goes
  under **Also noticed** (a bug only with an input that gives a wrong result, else a pattern-risk).
- **Re-read the answer once:** every count, type and claim must agree (e.g. "no C# change" and "all 10 copies change"
  can't both stand). A fact you didn't read in code this session is labelled `(per <note>, not re-checked)`.
