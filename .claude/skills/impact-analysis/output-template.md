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
2. …   (at most 3)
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
