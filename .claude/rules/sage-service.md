---
paths:
  - "Phoenix.SAGEService/**"
---

# Phoenix.SAGEService: the Sage sync app

A **WinForms app, not a Windows service** (`OutputType` WinExe, `net10.0-windows7.0`): `Program.Main` builds the DI
container and runs `FrmXtraFormSAGEService`, whose WinForms timers do all the work. It references only
`PhoenixRepository`, so it shares the BLL/DAL, the pricing helpers and the tenant switching with the desktop app.
Builds on Windows only. [inferred from code: Phoenix.SAGEService.csproj; Program.cs › Main; FrmXtraFormSAGEService.cs › FrmXtraFormSAGEService @ 5b26475]

- **Every active company, one after another.** Each job lists active companies from the master DB
  (`CompanyBLL.GetCompaniesAsync(" and IsActive = 1")`) and switches to `PhoenixDB.<DBName>` with `SetCompanyDB`;
  a company whose DB can't connect is logged and skipped. A change here runs for all companies at once. [inferred from code: FrmXtraFormSAGEService.cs › SetCompanyDB, ProcessCustomersAsync, ProcessInvoicesAsync @ 5b26475]
- **Settings are data**: master `AppSettings` (`SAGESyncInterval.Customers`, `SAGESyncTime.Invoices`, `SAGESyncStartTime.Customers`, `SAGESyncEndTime.Customers`, `AvailableStockHistoryTime`, `BASEAPIURL`) and per-company `AppSettings` (`ImportPlusCommandCustomers`, `ImportPlusCommandInvoices`, `SageToPhoenixPath`, `PhoenixToSagePath`, `DaybookFilePath`, `DaybookSequence`). Name the key; never print a value. [inferred from code: FrmXtraFormSAGEService.cs › RefreshAppSettingsAsync, RefreshTenantAppSettingsAsync @ 5b26475]
- **Customers in (Sage → Phoenix)**, every N minutes between the start and end times: run Sage's ImportPlus with
  the company's command, then read `<SageToPhoenixPath>\Customers.xml` (`SALES_LEDGER` rows matched on
  `ACCOUNT_REF`). Changed fields are copied onto `Customer` and `CustomerSundry` (name, addresses, `BALANCE`,
  `CREDIT_LIMIT`, `ACCOUNT_STATUS` → an `ACCSTATUS` row by `Code`, emails, analysis fields), `IsFromSAGE` = true, and
  saved in one batch; then master `SAGESyncCompletedDateTime` is set and the API's SignalR hub is told. An
  `ACCOUNT_STATUS` code with no `ACCSTATUS` row throws for that row: it is logged as an error and skipped, the
  import reports failure, and the other changed rows are still saved (:968-993). [inferred from code: FrmXtraFormSAGEService.cs › ImportSAGECustomersXMLAsync (:670, :899-900, :916, :1032), ProcessCustomersAsync (:493) @ 5b26475]
- **Invoices out (Phoenix → Sage)**, once a day at `SAGESyncTime.Invoices`: pauses the customer sync, then per
  company takes the `READYTOEXPORT` invoices, writes `Invoices_<No>.xml` to `PhoenixToSagePath`
  (`GetInvoicesSAGE` + `GetInvoiceDetailsSAGE`), marks each written one `EXPORTED`, prints the day-book PDF
  (`GetDaybookReport`, `DaybookSequence` + 1), runs ImportPlus, and restarts the customer sync. See `invoices.md` rule 7. [inferred from code: FrmXtraFormSAGEService.cs › ProcessInvoicesAsync (:540, :555, :616), ExportSAGEInvoiceXMLAsync, GetDayBookReportAsync @ 5b26475]
- **Item history**, daily at `AvailableStockHistoryTime`: `ItemsBLL.InsertItemsHistoryAsync` and
  `AlterPartitionFunctionItemsHistoryAsync` per company. [inferred from code: FrmXtraFormSAGEService.cs › RunItemHistoryInsertAsync, GetItemHistoryInitialIntervalAsync @ 5b26475]
- **DEBUG builds behave differently**: ImportPlus is never run (customers only re-read an existing XML), syncing
  doesn't auto-start, and the SignalR URL is localhost. Say which build a behaviour belongs to. [inferred from code: FrmXtraFormSAGEService.cs › FrmXtraFormSAGEService_Shown, SendLastSAGESyncDate, ProcessCustomersAsync, ProcessInvoicesAsync @ 5b26475]
- A field change in the Sage XML (either way) changes Sage's import too: the ImportPlus interpreter files live on
  the Sage side, outside this repo; say so and don't guess their format. Commented-out lines in this file hold old
  command lines: never copy them into a reply (they may carry credentials; give `file:line` only).
