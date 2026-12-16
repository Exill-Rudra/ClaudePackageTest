# Invoices

verified-at: 5b26475 (14 Dec 2026, re-audited line by line). Scope: how an order or credit return becomes an invoice, invoice statuses and numbers, the Sage hand-off (by name only). Line pricing: `pricing.md`; order statuses: `orders.md`.
A map, not the proof: read the code before stating a fact. If they differ, trust the code and propose the fix (kit-update skill).

## Where it lives
| Step | C# | SQL |
|---|---|---|
| Order → invoice (`INV`) | [inferred from code: frmXtraFormCommon.cs › CreateInvoiceAsync, SaveInvoiceDetails, GetPaymentDueDateAsync; OrdersBLL.cs › MapOrderToInvoice @ 5b26475] | tables `Invoices`, `InvoiceDetails`, `InvoiceFinishes`, `InvoiceAdditionalCharges` |
| Who calls it | [inferred from code: frmXtraFormOrdersPacking.cs › CreateInvoiceForShippedOrder, ShippingOrderForSingle, ShippingOrderForMultiple; frmXtraFormOrdersAddEdit.cs › (CHG order completed) @ 5b26475] | — |
| Credit return → credit note (`CRD`) | [inferred from code: FrmXtraFormOrderCreditReturnAddEdit.cs › ApproveOrderAsync; frmXtraFormCommon.cs › CreateInvoiceOrderReturnAsync; OrderReturnsBLL.cs › MapOrderReturnToInvoice @ 5b26475] | — |
| Invoice list / edit | [inferred from code: FrmXtraFormInvoices.cs; FrmXtraFormInvoicesAddEdit.cs › BindDataAsync @ 5b26475] | [inferred from code: 1_DBObjects.sql › GetInvoices, GetInvoiceDetails @ 5b26475] |
| Number | — | [inferred from code: 1_DBObjects.sql › CREATE TABLE Invoices (InvoiceNo) @ 5b26475] |
| Sage hand-off (boundary) | [inferred from code: InvoicesBLL.cs › GetInvoicesSAGE(Async); InvoiceDetailsBLL.cs › GetInvoiceDetailsSAGE @ 5b26475] | `GetInvoicesSAGE`, `GetInvoiceDetailsSAGE` |

## Rules
1. **When.** Packing creates the invoice when an order is shipped (single or multiple); a `CHG` (charges) order gets one when completed on the order screen. One invoice per order: if an invoice row already has that `OrderID`, nothing is created. [inferred from code: frmXtraFormOrdersPacking.cs › CreateInvoiceForShippedOrder; frmXtraFormCommon.cs › CreateInvoiceAsync @ 5b26475]
2. **What is copied.** The order header (mapped), lines **as packed**, the order's finishes and additional charges, and the carriage rate. Invoice and shipped date = now; for an already-shipped order ("Create Invoice Only") the order's `ShippedDate` (frmXtraFormOrdersPacking.cs:2529). `ExpectedDispatchDate` is set to the invoice date (frmXtraFormCommon.cs:3356, and :3422 for credit notes). Totals/VAT come from the invoice helpers (`pricing.md`, total/VAT-only copies). [inferred from code: frmXtraFormCommon.cs › CreateInvoiceAsync, SaveInvoiceDetails, SaveInvoiceFinishes, SaveInvoiceAdditionalCharges @ 5b26475]
3. **Due date.** The order's `PaymentDueDate` if today or later, else today + the customer's `PAYTERMS` code (`30DAYS`, `60DAYS`, `NEXTMTHEND` = end of next month, `PROFORMA` = today); with no terms, the order's due date even if past, or order date + 30 if it had none. [inferred from code: frmXtraFormCommon.cs › GetPaymentDueDateAsync @ 5b26475]
4. **Statuses** (`INVOICESTATUS`): `PENDINGDRAFT`, `PROFORMA`, `READYTOEXPORT`, `EXPORTED`. Invoices and credit notes made from orders and returns start `READYTOEXPORT`; a new invoice made on the edit screen starts `PENDINGDRAFT` (FrmXtraFormInvoicesAddEdit.cs:1538). The edit screen has Proforma, Pending/Draft and Ready-to-export buttons. An `EXPORTED` invoice can't be edited. [inferred from code: 3.2_DataSeed.sql › INVOICESTATUS rows; FrmXtraFormInvoicesAddEdit.cs › BarButtonItemReadyExport_ItemClick, BindDataAsync @ 5b26475]
5. **Numbers.** `InvoiceNo` is a computed column, 500000 + `ID`; credit notes share the sequence. [inferred from code: 1_DBObjects.sql › CREATE TABLE Invoices @ 5b26475]
6. **Credit notes.** Approving a credit return sets it `ORDERCOMPLETED` and creates one `CRD` invoice; its `OrderID` holds the **return's** ID. Return lines are priced without finishes and the credit note adds none: no finishes are copied and its lines keep the return's `TotalPrice` (frmXtraFormCommon.cs:3451, :3646). The list relabels "View order" as "View credit note". [inferred from code: FrmXtraFormOrderCreditReturnAddEdit.cs › ApproveOrderAsync; frmXtraFormCommon.cs › CreateInvoiceOrderReturnAsync; FrmXtraFormInvoices.cs › (CRD caption) @ 5b26475]
7. **Sage boundary.** `Phoenix.SAGEService` (out of scope) lists `READYTOEXPORT` invoices per active company (`InvoicesBLL.GetInvoicesAsync`), builds each one's Sage XML with `GetInvoicesSAGE` + `GetInvoiceDetailsSAGE`, sets `EXPORTED` once the file exists, then runs the Sage import (ImportPlus; release builds only). The edit screen's "Export to XML" writes the same XML to a chosen file without changing status. [inferred from code: FrmXtraFormSAGEService.cs › ProcessInvoicesAsync, ExportSAGEInvoiceXMLAsync; FrmXtraFormInvoicesAddEdit.cs › BarButtonItemExportToXML_ItemClick @ 5b26475]

## Examples (illustrative inputs, not Phoenix data)
- **Number.** Invoice row `ID` 1234 → `InvoiceNo` 501234; the next credit note, `ID` 1235 → 501235.
- **Due date.** Order 1 Mar, no due date, terms `30DAYS`, shipped 10 Mar: due 9 Apr (today + 30), not 31 Mar.

## Known quirks [assumption: confirm each with the team]
- **`OrderID` is shared by orders and returns** (bug). `CreateInvoiceAsync` checks "any invoice with this `OrderID`" without the type. If return 42 already has a `CRD` with `OrderID` 42, shipping order 42 creates no invoice (packing says "Invoice data already created"). [inferred from code: frmXtraFormCommon.cs › CreateInvoiceAsync, CreateInvoiceOrderReturnAsync; frmXtraFormOrdersPacking.cs › CreateInvoiceForShippedOrder @ 5b26475]
- **`OrderReturn` tables and procs** (difference): not defined in `Assets/DB`, like `GetOrderReturns`; where is their script?
- **`EXPORTED` before the Sage import** (pattern-risk). Invoices are saved as `EXPORTED` before ImportPlus runs, and the invoice run never checks its exit code (the customer run does). If the import fails, the invoices stay `EXPORTED` and are never sent again; debug builds never run the import. [inferred from code: FrmXtraFormSAGEService.cs › ProcessInvoicesAsync, ProcessCustomersAsync @ 5b26475]
- **Proforma vs `ACCSTATUS` 9** (difference): how the Proforma invoice status relates to "Proforma only" customers isn't set in one place.
