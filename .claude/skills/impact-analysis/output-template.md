# impact-analysis: report format

Copy this exactly: these headings, in this order (Build Plan §5), and no extra blocks. Extra findings go under
History or What was not checked. Rows are `kind  file › symbol  path:line` plus a short reason.
Write "none: <why>" for an empty section; never leave one out. SQL: `object › path:line` and declared types only,
never SQL text.

```
## Impact: <the change in one line>

**Changed symbols**
- <file › symbol  path:line>: <what changes>

**C# callers**
- <file › caller  path:line>  calls <symbol>   (one row per caller; both sync and Async names searched)
- for each proc or function the export/report calls: <proc>: BLL <file › method  path:line> → DAL <file › method  path:line>;
  called from <screen or service file › method  path:line> (one row per screen or service)
- stopped at <file › method  path:line>: <why the chain could not be followed further>

**Screens**
- <form › handler  path:line>  → <caller chain>   (PhoenixWin/Views, Phoenix.SAGEService)

**API endpoints**
- <VERB route>  <controller › action  path:line>  → <caller chain>

**SQL functions / procs / views**
- <defines|alters|references> <type> <object> › <path:line>  (<touched | called from file › method>)
- types: <object>: <@param type; RETURNS type; table.column type>; conversion: <from → to: effect> | none

**Tables**
- <table>: <read | written | schema change>; triggers: <trigger › path:line, or none>

**Scripts needed**
- <new upgrade script: what it creates or alters | EF mapping regeneration | seed rows | none: why>

**Other pricing copies**   (pricing-copies.ps1 @ <commit>, or "not near pricing: <why>")
- affected | not affected | unsure   <file › symbol  path:line>: <reason>

**All company databases?**
- <yes | master only | no>: <why>

**History**
- <sha> <date> <subject>: <what it explains>
- Partial past fix: <sha changed copy A but not B, C> | none found (<commits checked>)

**Confidence:** <high | medium | low>: <reason>

**What was not checked**
- <search not run, or refused, and why>

**STOP** (if confidence is low, another pricing copy is affected, or every company DB is affected)
1. <question>? Default: <proposed answer>
2. …   (at most 2; an early stop has only the recommendation and these questions)
or: No stop: <reason>
```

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
several (`pricing.md`), so the report STOPs.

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
