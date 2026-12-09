# Stock

verified-at: 5b26475 (9 Dec 2026). Scope: per-item stock figures, the SQL that keeps them, the C# that reads them.
Trust the code over this note; if they differ, say so and propose the fix with the kit-update skill.

## Where it lives
C# writes the source rows (orders, POs, `Stock`); triggers keep table `Inventory` (one row per item).
| Figure | Kept by (SQL) | Read by (C#) |
|---|---|---|
| Warehouse, showroom | [inferred from code: 1_DBObjects.sql › TRG_Inventory_INS @ 5b26475] | — |
| Forward orders, picked/packed | [inferred from code: 1_DBObjects.sql › TRG_Inventory_OD_INS, TRG_Inventory_OD_UPD @ 5b26475] | — |
| Back orders | [inferred from code: 1_DBObjects.sql › TRG_Inventory_BOD_INS @ 5b26475] | — |
| Goods in, outstanding POs | [inferred from code: 1_DBObjects.sql › TRG_Inventory_POI_INS, TRG_Inventory_POD_INS @ 5b26475] | — |
| Allocated | [inferred from code: 1_DBObjects.sql › TRG_AllocateStockOrderLevel, TRG_Inventory_Item_UPD @ 5b26475] | — |
| Total, available, sold | [inferred from code: 1_DBObjects.sql › VW_InventoryItemsNew, GetInventoryItemsNew @ 5b26475] | [inferred from code: InventoryBLL.cs › GetInventoryItemsNew @ 5b26475] |

## Rules (sources: the table)
1. To explain a stock figure, read the trigger, not only the C#.
2. A `Stock` row adds its units to warehouse or showroom, by location.
3. `FORWARDORDER` lines add to forward-order units. Picked/packed counts packed units once non-zero, else picked.
4. **Allocate and release** (order types `THP`, `CHG` skipped).
   - A forward order moving from `FORWARDORDER` to `ORDERAWAITINGPAYMENT` or `ORDERAWAITINGPICKING` adds its lines' allocated units to `Items.UnitsAllocated`, which is copied into `Inventory`.
   - `ORDERCANCELLED`, per allocated line, one way or the other: units picked go back to `Stock` and `Items.UnitsAllocated` is left as it is; with nothing picked, `Items.UnitsAllocated` falls by the line's allocated units (not below 0) and an `OUT` row goes to `AllocatedStockMovements`. Either way `OrderDetails.UnitsAllocated` becomes 0 (old value kept in `UnitsDeallocated`). Skipped when a forward order or quotation is cancelled from awaiting approval, on hold or forward order. [inferred from code: 1_DBObjects.sql › TRG_AllocateStockOrderLevel @ 5b26475]
5. **Goods in.** A receipt on a PO line in status `OUTSTANDING` or `COMPLETED` adds received − allocated. Outstanding falls by received, for `OUTSTANDING` lines only.
6. **Reading.** Total = warehouse + showroom + goods in. Available = Total − allocated, never below 0; SoldOver is the negative shortfall. Sold YTD and prior year go by the invoice date's calendar year.

## Examples (illustrative inputs, not Phoenix data)
- **Available.** Warehouse 40, showroom 5, goods in 10, allocated 48: Total 55, Available 7. With 60 allocated: Available 0, SoldOver −5. [inferred from code: 1_DBObjects.sql › VW_InventoryItemsNew @ 5b26475]
- **Goods in.** An `OUTSTANDING` PO line receives 12 units, 5 allocated: goods in +7, outstanding −12. On a `COMPLETED` line: goods in +7, outstanding unchanged. [inferred from code: 1_DBObjects.sql › TRG_Inventory_POI_INS @ 5b26475]

## Known quirks [assumption: confirm each with Ketan]
- **Disabled and duplicate triggers** (difference). `TRG_Stock_INS_UPD_OLD` and `TRG_StockMovementLog_UPD` are disabled, and `_NEW`/`_OLD` variants coexist; check which is live.
- **`GetInventoryUnits*`** (difference): only the older view `VW_InventoryItems` calls them. Is that view still used?
- **Other PO statuses** (pattern-risk): receipts on lines not `OUTSTANDING`/`COMPLETED` don't change goods in.
- **Picked lines on cancel keep their allocation** (difference). Cancel never lowers `Items.UnitsAllocated` for a line with units picked, and no release on a normal pick was found (only "Pick Cancelled" releases it). Where is that allocation released? [inferred from code: 1_DBObjects.sql › TRG_AllocateStockOrderLevel; frmXtraFormOrdersPicking.cs › StockManagementForDeallocationAsync @ 5b26475]
- **One order per update** (pattern-risk). The cancel trigger reads status and order number into single variables, so an `UPDATE` of several orders at once is handled as one. One order can't hold two lines of one item (`UK_OrderDetails`). [inferred from code: 1_DBObjects.sql › TRG_AllocateStockOrderLevel @ 5b26475]
