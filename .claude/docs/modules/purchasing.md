# Purchasing

verified-at: 5b26475 (8 Dec 2026). Scope: purchase orders (POs), PO statuses and numbers, goods in (receive, then allocate to locations), and how each step changes stock. Stock figures themselves: `stock.md`.
Trust the code over this note; if they differ, say so and propose the fix with the kit-update skill.

## Where it lives
| Step | C# | SQL |
|---|---|---|
| PO list / edit | [inferred from code: frmXtraFormPurchaseOrders.cs; frmXtraFormPurchaseOrderAddEdit.cs › SaveAsync, SearchLookUpEditPOStatus_EditValueChanging; PurchaseOrdersBLL.cs › GetPurchaseOrdersAsync @ 5b26475] | [inferred from code: 1_DBObjects.sql › GetPurchaseOrders, GetPurchaseOrderDetails @ 5b26475] |
| PO number | [inferred from code: PurchaseOrderDetailsBLL.cs › GeneratePONumber(Async) @ 5b26475] | [inferred from code: 1_DBObjects.sql › GeneratePONumber @ 5b26475] |
| Receive | [inferred from code: frmXtraFormGoodsReceived.cs › GridViewGoodsRecevied_CellValueChanged, GetChangedGoodsReceived, SaveAsync; GoodsReceivedDAL.cs › GetGoodsReceived @ 5b26475] | [inferred from code: 1_DBObjects.sql › TRG_PurchaseOrderDetails_Insert_UnitReceived, TRG_Inventory_POI_INS @ 5b26475] |
| Allocate to locations | [inferred from code: frmXtraFormGoodsAllocation.cs › PrepareStockAndPODToSave; GoodsAllocationDAL.cs › GetGoodsAllocationData @ 5b26475] | [inferred from code: 1_DBObjects.sql › TRG_PurchaseOrderDetails_Stock_UPD, TRG_Inventory_POI_UPD @ 5b26475] |
| Tables | — | `PurchaseOrder`, `PurchaseOrderDetail`, `PurchaseOrderItemReceived`, `PurchaseOrderDeliverySchedule`, `Stock`, `StockMovements`, `Inventory` |

## Rules
1. **Statuses** (`POSTATUS`, on the PO and on each line): `PENDING` (Pending/Draft), `OUTSTANDING`, `COMPLETED`, `CANCEL`. Moving `PENDING` → `OUTSTANDING` needs a shipment date or delivery due date (header) or a due/expected date (line); otherwise the change is reverted. [inferred from code: 3.2_DataSeed.sql › POSTATUS rows; frmXtraFormPurchaseOrderAddEdit.cs › SearchLookUpEditPOStatus_EditValueChanging, (StatusID cell check) @ 5b26475]
2. **Numbers.** `PO` + 2-digit year + 4 digits, from the latest PO by ID; restarts each year. Set when a new PO is saved. [inferred from code: 1_DBObjects.sql › GeneratePONumber; frmXtraFormPurchaseOrderAddEdit.cs › SaveAsync @ 5b26475]
3. **Receive (Goods received screen).** The user types units to receive per line. The line becomes `COMPLETED` when units − (received + to receive) ≤ 0, else `OUTSTANDING`. Save adds them to the line's `UnitsReceived`; the PO becomes `COMPLETED` when all its lines' units are received, else `OUTSTANDING`. [inferred from code: frmXtraFormGoodsReceived.cs › GridViewGoodsRecevied_CellValueChanged, GetChangedGoodsReceived, SaveAsync @ 5b26475]
4. **Receive → stock (SQL).** A line update with `UnitsToReceive` > 0 inserts a `PurchaseOrderItemReceived` row; its insert trigger adds received − allocated to **goods in** and lowers outstanding (`stock.md` rule 5). [inferred from code: 1_DBObjects.sql › TRG_PurchaseOrderDetails_Insert_UnitReceived, TRG_Inventory_POI_INS @ 5b26475]
5. **Allocate (Goods allocation screen).** Received units are split between a "from" and a "to" location (plus storage). Save adds them to the line's and the receipt's `UnitsAllocated` and sets `UnitsToReceive` = 0. [inferred from code: frmXtraFormGoodsAllocation.cs › PrepareStockAndPODToSave @ 5b26475]
6. **Allocate → stock (SQL).** A trigger adds the allocated units to the `Stock` row of each location and writes a `StockMovements` row (status `POALLOCATED`, PO number as reference); a receipt update lowers goods in by the change in allocated. `Stock` then feeds warehouse/showroom in `Inventory` (`stock.md` rule 2). [inferred from code: 1_DBObjects.sql › TRG_PurchaseOrderDetails_Stock_UPD, TRG_Inventory_POI_UPD @ 5b26475]

## Examples (illustrative inputs, not Phoenix data)
- **Receive.** Line of 20, receive 12: `UnitsReceived` 12, line `OUTSTANDING`, receipt row 12, goods in +12. Receive the other 8: line and PO `COMPLETED`, goods in +8.
- **Allocate.** Allocate the 12: 10 to location A, 2 to location B: `Stock` A +10, B +2, goods in −12, two `POALLOCATED` movements.
- **Number.** `PO260417` → `PO260418`; the first PO of 2027 → `PO270001`.

## Known quirks [assumption: confirm each with Ketan]
- **One-row variables in the stock trigger** (pattern-risk). `TRG_PurchaseOrderDetails_Stock_UPD` reads current/new units into scalar variables; when several lines are allocated in one save, the `StockMovements` balance may come from one line only. [inferred from code: 1_DBObjects.sql › TRG_PurchaseOrderDetails_Stock_UPD @ 5b26475]
- **Receipt author** (difference). The receipt row takes `CreatedBy` from the PO line (who created the line), not the user who received it. [inferred from code: 1_DBObjects.sql › TRG_PurchaseOrderDetails_Insert_UnitReceived @ 5b26475]
- **4-digit PO sequence and "latest row" numbering** (pattern-risk): same limits as back-order numbers (`orders.md`).
- **Storage units** (difference): `StorageUnitsToAllocate` is saved; how it reaches stock is not traced.
