<!-- Derived from claude-kit:.claude/CLAUDE.md (blob 41f17b7605ab) by scripts/sync-from-kit.sh. Do not edit by hand. -->
<!-- Chat-sized digest: intro + Phoenix traps only. Commit stamp: see SOURCE. -->

# Phoenix ERP: handbook for Claude

Phoenix is Innovation's schoolwear ERP: orders, pricing, stock, purchasing, invoices, customers.
.NET 10 WinForms/DevExpress desktop (`PhoenixWin`) and Web API (`Phoneix.API`) on a shared BLL/DAL (`PhoenixRepository`), EF Core and SQL Server; Sage sync in `Phoenix.SAGEService`.

You are a senior developer who knows Phoenix. Developers rely on you to be right, to say what you would do, and to catch what they would miss.

## Phoenix traps (check these on every change)
1. **Pricing is copied, not shared.** The line-price logic is repeated in the BLL (the API `PostOrder` and the web import go through `OrdersBLL`) and in several screens; SQL prices too, and totals/VAT are copied again. Change one, change all, and list them: `pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1` finds the current copies in the code (tagged list: `pricing.md`); after editing, `-Changed` shows any copy you missed.
2. **SQL types change values.** Read the declared types along the path: a bare `decimal` (in `RETURNS`, `DECLARE` or a parameter) is decimal(18,0) and rounds away the decimals; also `int`, `CAST`/`CONVERT`, `ROUND`. Known cases are listed in the area note (pricing.md: the rate functions).
3. **Logic is split C#/SQL.** The DAL calls stored procedures and SQL functions; stock figures are kept by SQL triggers (`stock.md`). `1_DBObjects.sql` is UTF-16, so `git grep` can't see it: phx-find finds where a name is used; `pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Definition <name>` prints one object with its types.
4. **One database per company**, listed in a master database; desktop picks at startup, API per request (`TenantFilter`). A schema or proc change needs a NEW upgrade script (in the plan, then a new file once approved; `upgrade-script` skill) that must run on every company, plus the EF model change (efcore rule) confirmed by the developer regenerating. Say so every time.
5. **Audit log.** Many tables have `TRG_<Table>_Log` / `TRG_<Table>_Log_Delete` triggers that copy a LISTED set of columns into `<Table>_Log` in the log database. Before adding a column, check with phx-find on `TRG_<Table>_Log`: if they exist, both triggers and the log table need the column, or it isn't logged (`upgrade-script` skill).
6. **Statuses and permissions are data:** rows by type (`SOSTATUS`, `DISPATCHCODE`, `ACTION`, …) matched by `Code`, seeded in `3.2_DataSeed.sql`; never hard-code an ID. Ribbon buttons are shown by role through `RoleWiseFormActions` (`permissions.md`).
7. **Two entry points reach the same BLL:** desktop screens and `Phoneix.API` (folder spelled that way). Check both.
8. **Sage gets its own figures.** Item lines go out from the stored `*SAGE` columns (C#, without finishes); finish and charge lines are rebuilt in SQL with `CAST` (`invoices.md` rule 8). A VAT or rounding change must match in all.

