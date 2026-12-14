# impact-analysis: what the answer contains

Order: answer → design → impact → also noticed → not checked → confidence → questions → one next step. Keep each part short; write
"none: <why>" for an empty impact row, never leave one out. Evidence is `file › symbol  path:line` from this session.
SQL: `object › path:line` and declared types only, never SQL text.

```
<Answer: 2–4 lines. What to do and why. The main alternative in one line, and why not.>

**Design** (on stated defaults: "Default: …")
- <the concrete change: tables/columns, SQL objects, C# methods, screens, reports, seed rows>

**Impact**
- Callers and entry points: <every C# caller up to a screen, API endpoint or the Sage service; sync and Async names>
- Pricing copies: <affected | not affected | unsure, per copy, from pricing-copies.ps1; or "not near pricing: <why>">
- SQL objects and tables: <procs, functions, views touched; declared types and any narrowing (RETURNS decimal → 7.5 becomes 8)>
- Triggers: <stock triggers; audit-log TRG_<Table>_Log/_Log_Delete and <Table>_Log in the log DB; or "none: <why>">
- Screens and reports: <how each loads and saves the value: the save-method line AND the designer binding line>
- Scripts and EF: <new upgrade script; EF regeneration; seed rows>
- Company databases: <every company | master only | none>: <why>

**Also noticed:** <outside the checklist, in code you read: one line each, `file › symbol  path:line`, bug or pattern-risk; or "none">
**Not checked:** <searches not run, dynamic SQL, reflection, other repos, live data>
**Confidence:** <high | medium | low>: <why>

**Questions** (at most 2, only if the answer would change)
1. <question>? Default: <the default the design above already uses>

<one offered next step>
```

The worked cases below list the rows a complete Impact section must contain (they were written for the earlier
report layout; their content still applies).

## Worked case (test): a change to `CreateOrderFromAPI` in `OrdersBLL`

The report must list BOTH callers, not only the API one. Expected rows, checked at claude-kit 2b05de5ed:

```
**Changed symbols**
- OrdersBLL.cs › CreateOrderFromAPI  PhoenixRepository/BLL/OrdersBLL.cs:799

**C# callers**
- PhoenixERPController.cs › PostOrderAsync  Phoneix.API/Controllers/PhoenixERPController.cs:366
- frmXtraFormCustomers.cs › ImportBulkWebOrdersAsync  PhoenixWin/Views/Customers/frmXtraFormCustomers.cs:435

**Screens**
- frmXtraFormCustomers › BarButtonItemImportBulkWebOrders_ItemClick  PhoenixWin/Views/Customers/frmXtraFormCustomers.cs:90
  → ImportBulkWebOrdersAsync (:195) → CreateOrderFromAPI

**API endpoints**
- POST PhoenixERP/PostOrder  PhoenixERPController.cs › PostOrderAsync  Phoneix.API/Controllers/PhoenixERPController.cs:345
  → CreateOrderFromAPI
```

A report that names only `PhoenixERPController` fails this case. If the change touches the line price
(`CreateOrderFromAPI` calls `OrdersBLL.cs › CalculateOrderDetailsColumnsAsync` at :971), that copy is one of
several: list it with the other copies from `pricing.md`.

## Worked case (test): the SAGE invoice export

An export or report that calls procs needs one "for each proc" block per proc. The SAGE export calls a header proc and
a lines proc; the report must give BOTH, each with its BLL/DAL path and BOTH callers. Checked at claude-kit 9ddca0eff:

```
**C# callers**
- GetInvoicesSAGE (header): BLL InvoicesBLL.cs › GetInvoicesSAGEAsync  PhoenixRepository/BLL/InvoicesBLL.cs:57
  → DAL InvoicesDAL.cs › GetInvoicesSAGEAsync  PhoenixRepository/DAL/InvoicesDAL.cs:52 (EXEC at Phoenix.EFCore/Innovation2EntitiesProcedures.cs:1949);
  called from:
  - FrmXtraFormSAGEService.cs › ExportSAGEInvoiceXMLAsync  Phoenix.SAGEService/FrmXtraFormSAGEService.cs:1076
  - FrmXtraFormInvoicesAddEdit.cs › BarButtonItemExportToXML_ItemClick  PhoenixWin/Views/Invoices/FrmXtraFormInvoicesAddEdit.cs:439
- GetInvoiceDetailsSAGE (lines): BLL InvoiceDetailsBLL.cs › GetInvoiceDetailsSAGEAsync  PhoenixRepository/BLL/InvoiceDetailsBLL.cs:70
  → DAL InvoiceDetailsDAL.cs › GetInvoiceDetailsSAGEAsync  PhoenixRepository/DAL/InvoiceDetailsDAL.cs:42 (EXEC at Phoenix.EFCore/Innovation2EntitiesProcedures.cs:1810);
  called from:
  - FrmXtraFormSAGEService.cs › ExportSAGEInvoiceXMLAsync  Phoenix.SAGEService/FrmXtraFormSAGEService.cs:1077
  - FrmXtraFormInvoicesAddEdit.cs › BarButtonItemExportToXML_ItemClick  PhoenixWin/Views/Invoices/FrmXtraFormInvoicesAddEdit.cs:440
```

The sync copies (`InvoicesBLL.cs:43`, `InvoiceDetailsBLL.cs:56`) are called only from
`FrmXtraFormInvoicesAddEdit.cs › BarButtonItemExportToXML_ItemClickOLD` (:504, :505), which no code-behind line wires up.
A report that names only the header proc, or only the SAGE service, fails this case.
