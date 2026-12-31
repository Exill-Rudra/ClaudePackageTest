# Stock

verified-at: 5b26475 (14 Dec 2026, re-audited line by line). Scope: per-item stock figures, the SQL that keeps them, the C# that reads them.
A map, not the proof: read the code before stating a fact. If they differ, trust the code and say so in one line.
The SQL below was read from `1_DBObjects.sql` (18 March 2026), which is older than the live databases: before changing a trigger, procedure or function, ask for its live definition.

## Where it lives
C# writes the source rows (orders, POs, `Stock`); triggers keep table `Inventory` (one row per item).
| Figure | Kept by (SQL) | Read by (C#) |
|---|---|---|
| Warehouse, showroom | [inferred from code: 1_DBObjects.sql › TRG_Inventory_INS @ 5b26475] | — |
| Forward orders, picked/packed | [inferred from code: 1_DBObjects.sql › TRG_Inventory_OD_INS, TRG_Inventory_OD_UPD, TRG_Inventory_OD_DEL, TRG_Inventory_Orders_UPD @ 5b26475] | — |
| Back orders | [inferred from code: 1_DBObjects.sql › TRG_Inventory_BOD_INS @ 5b26475] | — |
| Goods in, outstanding POs | [inferred from code: 1_DBObjects.sql › TRG_Inventory_POI_INS, TRG_Inventory_POD_INS @ 5b26475] | — |
| Allocated | [inferred from code: 1_DBObjects.sql › TRG_AllocateStockOrderLevel, TRG_AllocateStockAfterInsert, TRG_AllocateStockAfterUpdate_New, TRG_AllocateStockAfterDelete, TRG_Inventory_Item_UPD @ 5b26475] | C# also edits `Items.UnitsAllocated`: [inferred from code: frmXtraFormOrdersAddEdit.cs › AllocateStock, StockManagementForDeallocation; frmXtraFormOrdersPicking.cs › StockManagementForDeallocationAsync @ 5b26475] |
| Total, available, sold | [inferred from code: 1_DBObjects.sql › VW_InventoryItemsNew, GetInventoryItemsNew @ 5b26475] | [inferred from code: InventoryBLL.cs › GetInventoryItemsNew @ 5b26475] |

## Rules (sources: the table)
1. To explain a stock figure, read the trigger, not only the C#.
2. A `Stock` row adds its units to warehouse or showroom, by location.
3. **Forward-order units** follow the order's status (+ all its line units on entering `FORWARDORDER`, − on leaving) and line inserts, edits and deletes. Picked/packed counts packed units once non-zero, else picked, and is removed when the order goes `ORDERPACKED` → `ORDERSHIPPED`. [inferred from code: 1_DBObjects.sql › TRG_Inventory_Orders_UPD, TRG_Inventory_OD_INS, TRG_Inventory_OD_UPD, TRG_Inventory_OD_DEL @ 5b26475]
4. **Allocate and release.** Line triggers move `Items.UnitsAllocated` on a new line, a quantity or item change, a quotation/forward/back-order flag change, a line delete, and on picking (`ORDERINPICKING` → `ORDERPICKED` with nothing picked before releases the line's allocation, remark "Qty Picked."). Order-level events below skip types `THP` and `CHG`; the delete trigger skips `THP` only. [inferred from code: 1_DBObjects.sql › TRG_AllocateStockAfterInsert, TRG_AllocateStockAfterUpdate_New, TRG_AllocateStockAfterDelete @ 5b26475]
   - A forward order moving from `FORWARDORDER` to `ORDERAWAITINGPAYMENT` or `ORDERAWAITINGPICKING` adds its lines' allocated units to `Items.UnitsAllocated`, which is copied into `Inventory`.
   - `ORDERCANCELLED`, per allocated line, one way or the other: units picked go back to `Stock` and `Items.UnitsAllocated` is left as it is; with nothing picked, `Items.UnitsAllocated` falls by the line's allocated units (not below 0) and an `OUT` row goes to `AllocatedStockMovements`. Either way `OrderDetails.UnitsAllocated` becomes 0 (old value kept in `UnitsDeallocated`). Skipped when a forward order or quotation is cancelled from awaiting approval, on hold or forward order. [inferred from code: 1_DBObjects.sql › TRG_AllocateStockOrderLevel @ 5b26475]
5. **Goods in.** A receipt on a PO line in status `OUTSTANDING` or `COMPLETED` adds received − allocated. Outstanding falls by received, for `OUTSTANDING` lines only.
6. **Reading.** Total = warehouse + showroom + goods in. Available = Total − allocated, never below 0; SoldOver is the negative shortfall. Sold YTD and prior year go by the invoice date's calendar year.

## Examples (illustrative inputs, not Phoenix data)
- **Available.** Warehouse 40, showroom 5, goods in 10, allocated 48: Total 55, Available 7. With 60 allocated: Available 0, SoldOver −5. [inferred from code: 1_DBObjects.sql › VW_InventoryItemsNew @ 5b26475]
- **Goods in.** An `OUTSTANDING` PO line receives 12 units, 5 allocated: goods in +7, outstanding −12. On a `COMPLETED` line: goods in +7, outstanding unchanged. [inferred from code: 1_DBObjects.sql › TRG_Inventory_POI_INS @ 5b26475]

## Known quirks [assumption: confirm each with the team]
- **Disabled and duplicate triggers** (difference). `TRG_Stock_INS_UPD_OLD` and `TRG_StockMovementLog_UPD` are disabled, and `_NEW`/`_OLD` variants coexist; check which is live.
- **`GetInventoryUnits*`** (difference): only `GetInventoryUnitsOutstandingOrder` is called (by `VW_InventoryItems`, still used by the inventory screen through `GetInventoryItems` and by Sage item history through `InsertItemsHistory`); the other six have no caller.
- **Other PO statuses** (pattern-risk): receipts on lines not `OUTSTANDING`/`COMPLETED` don't change goods in.
- **Picked lines on cancel** (difference). Cancel doesn't lower `Items.UnitsAllocated` for a line with units picked, because picking already released it (`ORDERINPICKING` → `ORDERPICKED`). [inferred from code: 1_DBObjects.sql › TRG_AllocateStockOrderLevel, TRG_AllocateStockAfterUpdate_New @ 5b26475]
- **Picked but not packed: the unit is lost** (bug). Picking takes the picked units off `Stock` (`TRG_Stock_UPD_NEW`); shipping clears picked/packed and can put the shortfall on a back order, but nothing in the repo adds it back to `Stock`; only a cancel does. Pick 8, pack 7: on-hand falls by 8, 7 leave, and the back-ordered unit is allocated and picked again. [inferred from code: 1_DBObjects.sql › TRG_Stock_UPD_NEW, TRG_AllocateStockOrderLevel, TRG_Inventory_Orders_UPD; frmXtraFormOrdersPacking.cs › CreateBackOrdersAsync @ 5b26475]
- **Cancel after picking releases a 0-picked line twice** (bug). Confirming the pick releases every line's allocation, also one picked at 0, but `OrderDetails.UnitsAllocated` keeps its value; the cancel trigger then sees `UnitsPicked` 0 and lowers `Items.UnitsAllocated` again, so other orders' allocation shrinks. [inferred from code: 1_DBObjects.sql › TRG_AllocateStockAfterUpdate_New, TRG_AllocateStockOrderLevel; frmXtraFormOrdersPicking.cs:735 @ 5b26475]
- **Pick more than the record shows, then cancel** (pattern-risk). Picking stops `Stock` at 0, a cancel adds back all units picked: 3 on record, 5 picked, cancelled gives 5. [inferred from code: 1_DBObjects.sql › TRG_Stock_UPD_NEW, TRG_AllocateStockOrderLevel @ 5b26475]
- **One order per update** (pattern-risk). The cancel trigger reads status and order number into single variables, so an `UPDATE` of several orders at once is handled as one. One order can't hold two lines of one item (`UK_OrderDetails`). [inferred from code: 1_DBObjects.sql › TRG_AllocateStockOrderLevel @ 5b26475]
