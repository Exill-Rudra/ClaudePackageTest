# Glossary: Phoenix terms and codes

verified-at: 5b26475 (8 Dec 2026). Terms as the code uses them, each with where it lives. Trust the code over this list.
Status codes are rows in `Statuses` (type in `StatusTypes`), read with `StatusesBLL.GetStatusID("<TYPE>")` or `GetStatusesAsync("<TYPE>")`; never hard-code their IDs.

## Companies and databases
- **Company DB**: one SQL Server database per company, same schema; model `Phoenix.EFCore` (`Innovation2Entities`). A schema change runs on every company DB. [inferred from code: PhoenixWin/Program.cs › CreateTenantScope @ 5b26475]
- **Master DB**: the list of companies and shared settings; model `Phoenix.EFCore.Master`, `UnitOfWorkMasterDB`, BLLs in `BLL/MasterDB/`. [inferred from code: BLL/MasterDB/CompanyBLL.cs › GetCompaniesAsync @ 5b26475]
- **Tenant**: the company a request or desktop session works on (desktop: company selector; API: `TenantFilter`). See `code-map.md`.

## Customers and pricing (details: `docs/modules/pricing.md`)
- **Price band**: `PriceBands` row on a customer (`Customer.PriceBandID`), with `Discount` NUMERIC(4,2) and `FlatDiscountable`. [inferred from code: Phoenix.EFCore/PriceBand.cs › PriceBand @ 5b26475]
- **School band**: a price band with `FlatDiscountable` = true. Its `Discount` is a **markup** added to the selling price (`GetSchoolRate`), despite the name. [inferred from code: OrderDetailsDAL.cs › GetSchoolRate @ 5b26475]
- **Discountable**: flag on products and items; the band `Discount` applies only when both are 1. A customer-product discount ignores the flag (`GetDiscountRate` checks it first). [inferred from code: 1_DBObjects.sql › GetDiscountRate @ 5b26475] [inferred from code: Phoenix.EFCore/GetItemsResult.cs › Discountable @ 5b26475]
- **Customer product discount**: per-customer, per-product rate (`CustomerProductDiscount`); wins over a normal band's `Discount`; ignored for school-band customers (markup only, discount 0). [inferred from code: CustomerProductDiscountBLL.cs @ 5b26475]
- **VAT status** (`VATStatus`): `T1` UK incl. NI (VAT charged), `T0` export outside EU, `T4` inside EU/Ireland. Only `T1` gets VAT on order lines. [inferred from code: 3.2_DataSeed.sql › INSERT INTO dbo.VATStatus @ 5b26475]
- **Prospect**: a not-yet-customer; screen `FrmXtraFormCustomersProspects`, status type `CPROSPECTSTATUS`. [inferred from code: FrmXtraFormCustomersProspectAddEdit.cs › (CPROSPECTSTATUS) @ 5b26475]
- **Account status log**: history of a customer's account status (`FrmXtraFormCustomerAccountStatusLogs`).

## Orders (details: `docs/modules/orders.md`)
- **SO / BO / MN numbers**: `SO` + yy + 6 digits (order), `BO` + yy + 4 (back order), `MN` + yy + 4 (manifest). [inferred from code: OrdersBLL.cs › GenerateSONumber, GenerateMNNumber; BackOrdersBLL.cs › GenerateBONumber @ 5b26475]
- **Order type** (`OrderType`): `STO` stock, `SPO` special, `FNO` finishes only, `THP` third party, `CHG` charges. [inferred from code: 3.2_DataSeed.sql › INSERT INTO dbo.OrderType @ 5b26475]
- **Back order**: the part of an order that can't be supplied yet (`BackOrders`) [assumption: confirm with the team]; converted to a new SO with `CreateOrders` when stock arrives. [inferred from code: FrmXtraFormBackOrders.cs › CreateOrders @ 5b26475]
- **Forward order**: an order for later dispatch [assumption: confirm with the team], status `FORWARDORDER`, confirmed by email (`FORWARDORDERCONFIRMATION`). [inferred from code: frmXtraFormCommon.cs › (FORWARDORDER lookup) @ 5b26475]
- **Manifest**: courier dispatch list for shipped orders (`FrmXtraFormMailManifestOrder`, report `XtraReportManifest`, number MN…).
- **Finishes**: decoration added to products (print method, bagging) [assumption: confirm with the team]: `Finishes` per customer, `OrderFinishes`/`InvoiceFinishes` on documents, price in `FinishesPrice`; types `FINISHTYPE`, `FINISHPRINTMETHOD`, `BAGGING`. [inferred from code: FrmXtraFormCustomerFinishes.cs › (GetStatusID calls); Phoenix.EFCore/OrderFinish.cs @ 5b26475]
- **AV units**: `AvailableUnits`, the units on a line that stock can cover now [assumption: confirm with the team]; priced by `OrderDetailsBLL.CalculateOrderDetailsColumnsForAVUnits`. [inferred from code: OrderDetailsBLL.cs › CalculateOrderDetailsColumnsForAVUnits @ 5b26475]
- **Allocated** (`UnitsAllocated`): units reserved for orders, kept by triggers (`stock.md`).

## Invoices and returns
- **Invoice type** (`InvoiceType`): `INV` invoice, `CRD` credit note. [inferred from code: 3.2_DataSeed.sql › INSERT INTO dbo.InvoiceType @ 5b26475]
- **Credit return**: goods returned against an order (`OrderReturn`, screen `FrmXtraFormOrderCreditReturn`), producing a `CRD` credit note; types `CREDITTYPE`, `CREDITRETURNREASON`. Return lines are priced without finishes (`pricing.md`).
- **SAGE export**: invoices sent to Sage by `Phoenix.SAGEService` (`GetInvoicesSAGE`); service internals not traced, the figures sent are critical (trap 8).

## Status types in use (C# string counts at 5b26475)
| Type | Used for |
|---|---|
| `SOSTATUS` | sales-order status (e.g. `ORDERAWAITINGAPPROVAL`, `ORDERAWAITINGPICKING`, `ORDERPICKED`, `ORDERSHIPPED`, `FORWARDORDER`, `BACKORDERINPROGRESS`, `ORDERCANCELLED`) |
| `POSTATUS` | purchase-order line status (`OUTSTANDING`, `PENDING`, `COMPLETED`, `CANCEL`) |
| `INVOICESTATUS` | invoice status (`PENDINGDRAFT`, `PROFORMA`, `READYTOEXPORT`, `EXPORTED`) |
| `ACTION` | a ribbon permission code; a button's `AccessibleName` must equal it (see `rules/winforms-devexpress.md`) |
| `DISPATCHCODE` | dispatch method (`Order.DispatchID`): `COLLECT` customer collecting, `OWNCOURIOR` customer's courier, `D1` DPD Next Day, `D2` DPD Two Day, `D3` DPD Pre12 Next Day, `D4` DPD Pre10:30am Next Day, `D5` sent with another order, `D6` DPD Sunday, `D7` S & L Transport, `D8` UPS Pickup (Amazon), `D9` (Manual) DPD Next Day, `D10` (Manual) DPD Two Day. **Next-day = D1, D3, D4, D9.** [3.2_DataSeed.sql:115-126] |
| `DPDNETWORKCODE` | DPD service on the consignment (`Status.NetworkId`): `1^12` Next Day, `1^11` Two Day, `1^13` Pre 12pm, `1^14` Pre 10:30am, `1^01` Sunday, `1^29` Sunday Pre 12pm; linked to courier DPD. [3.2_DataSeed.sql:232-237, :2367] |
| `REPORTCODE` | report/email layout; codes `ORDERACKNOWLEDGE`, `DELIVERYNOTE`, `ORDERLABLE`, `ORDERFINISHESREPORT`, `MANIFESTREPORT`, `INVOICEREPORT`, `FORWARDORDERCONFIRMATION`, `QUOTATIONCONFIRMATION`, `PROFORMAREPORT`, `BACKORDERREPORT`, `PURCHASEORDERREPORT`, `CUSTOMTEMPLATE`, each row naming its data proc [3.2_DataSeed.sql:240-251] |
| `CREDITTYPE`, `CREDITRETURNREASON` | credit returns |
| `FINISHTYPE`, `FINISHPRINTMETHOD`, `BAGGING` | finishes |
| `STOCKMOVEMENT` | stock movement reasons |
| `SHIPPINGTERMS`, `CURRENCY` | purchase orders |
| `CPROSPECTSTATUS`, `ORDERCHECKS`, `CALENDAREVENTTYPE`, `CALENDAREVENTLOCATION` | prospects, order checks, calendar |
[inferred from code: `git grep -ohE '"[A-Z]{4,}"' -- '*.cs'` near `GetStatusID`/`GetStatusesAsync` @ 5b26475] Meaning of each report-layout type: [assumption: confirm with the team]
