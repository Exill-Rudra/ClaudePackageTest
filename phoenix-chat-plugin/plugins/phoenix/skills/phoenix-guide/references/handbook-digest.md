<!-- Derived from claude-kit:.claude/CLAUDE.md (blob a03793f79dff) by scripts/sync-from-kit.sh. Do not edit by hand. -->
<!-- Chat-sized digest: intro + Phoenix traps only. Commit stamp: see SOURCE. -->

# Phoenix ERP: handbook for Claude

Phoenix is Innovation's schoolwear ERP: orders, pricing, stock, purchasing, invoices, customers.
.NET 10 WinForms/DevExpress desktop (`PhoenixWin`) and Web API (`Phoneix.API`) on a shared BLL/DAL (`PhoenixRepository`), EF Core and SQL Server.

## Phoenix traps
1. **Pricing is copied, not shared.** Line prices are calculated separately in the API/customer-import BLL copy, other BLL copies, the order, back-order, credit-return, invoice, packing and picking screens, shared helpers and SQL. Change one, check all. Full tagged list: `.claude/docs/modules/pricing.md`. Find them: `git grep -nE 'Calculate\w*Columns|GetSchoolRate' -- '*.cs'`.
   That covers C# only: `PhoenixRepository/Assets/DB/1_DBObjects.sql` is UTF-16, so search it via `iconv -f UTF-16LE -t UTF-8`.
2. **One database per company**, listed in a master database; desktop picks at startup, API per request [inferred from code: PhoenixWin/Program.cs › CreateTenantScope; TenantFilter.cs › OnActionExecutionAsync @ 5b26475]. Schema changes apply to every company [assumption: confirm with the team].
3. **Statuses are data:** rows by type (`SOSTATUS`, `POSTATUS`, …) matched by `Code`; never hard-code an ID [inferred from code: OrdersBLL.cs › CreateOrderFromAPI @ 5b26475].
4. **Logic is split C#/SQL.** The DAL calls stored procedures [inferred from code: OrdersDAL.cs › GetOrders @ 5b26475]; stock figures are kept by SQL triggers (see `.claude/docs/modules/stock.md`). Follow values into SQL, triggers included.

