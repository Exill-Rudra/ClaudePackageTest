# Orders

verified-at: 5b26475 (14 Dec 2026, re-audited line by line). Scope: sales-order statuses, numbering, back orders, returns. See also `pricing.md`, `stock.md`.
A map, not the proof: read the code before stating a fact. If they differ, trust the code and propose the fix (kit-update skill).

## Where it lives
| Step | C# | SQL |
|---|---|---|
| Order / back-order / manifest numbers | [inferred from code: OrdersBLL.cs › GenerateSONumber, GenerateMNNumber; BackOrdersBLL.cs › GenerateBONumber @ 5b26475] | [inferred from code: 1_DBObjects.sql › GenerateSONumber, GenerateBONumber, GenerateMNNumber @ 5b26475] |
| Statuses | [inferred from code: StatusesBLL.cs › GetStatusesAsync @ 5b26475] | table `Statuses` |
| Status history | — | [inferred from code: 1_DBObjects.sql › TRG_OrderStatusLog @ 5b26475] |
| API order creation | [inferred from code: OrdersBLL.cs › CreateOrderFromAPI @ 5b26475] | — |
| Back order → order | [inferred from code: FrmXtraFormBackOrders.cs › CreateOrders @ 5b26475] | — |

## Rules
1. **Statuses are data:** `Statuses` rows of type `SOSTATUS`; C# maps `Code` to `ID`. Codes in use include `FORWARDORDER`, `ORDERAWAITINGAPPROVAL`, `ORDERAWAITINGPICKING`, `ORDERSHIPPED`, `ORDERCANCELLED`. Returns use types `CREDITTYPE` and `CREDITRETURNREASON`. [inferred from code: frmXtraFormOrdersAddEdit.cs › FrmXtraFormOrdersAddEdit_Load; FrmXtraFormOrderCreditReturnAddEdit.cs › BindDropdownsAsync @ 5b26475] The lifecycle order is not set in one place. [assumption: confirm with the team]
2. **New orders.** API orders and orders converted from back orders start at `ORDERAWAITINGAPPROVAL`. A trigger on `Orders` logs each status change to `OrderStatusLogs`. [inferred from code: OrdersBLL.cs › CreateOrderFromAPI; 1_DBObjects.sql › TRG_OrderStatusLog @ 5b26475]
3. **Numbering.** `SO` + 2-digit year + 6 digits; `BO` and `MN` + year + 4 digits. Each continues from the latest number and restarts at 1 each year. `GenerateSONumber` is called only when a back order becomes an order (the order and credit-return screens' calls are commented out; `CreateOrderFromAPI` sets no `OrderNo`); how screen and API orders get their SO number is not in this repo [assumption: confirm with the team]. `Orders.OrderNo`: the script says NOT NULL + `IX_Orders_OrderNo`, the EF model nullable + filtered `UX_Orders_OrderNo`. [inferred from code: FrmXtraFormBackOrders.cs:1113; frmXtraFormOrdersAddEdit.cs:4754; Innovation2Entities.cs › Order; 1_DBObjects.sql › GenerateSONumber, IX_Orders_OrderNo @ 5b26475]
4. **Back order → order.** `CreateOrders` gives the new order an SO number, status `ORDERAWAITINGAPPROVAL` and `FromBackOrderID`. Line units = the back-order line's allocated units; finishes are copied; total and VAT are recalculated at the same selling price. [inferred from code: FrmXtraFormBackOrders.cs › CreateOrders @ 5b26475]
5. **Credit returns** are priced like orders but without finishes (`pricing.md`).

## Examples (illustrative inputs, not Phoenix data)
- **Numbering.** `SO26000123` → `SO26000124`; the first order of 2027 → `SO27000001`; `BO260042` → `BO260043`. [inferred from code: 1_DBObjects.sql › GenerateSONumber, GenerateBONumber @ 5b26475]
- **Back order → order.** 10 units, 6 allocated, selling £6.80, `T1`, VAT 20%: new line 6 units; Total £40.80; VAT £8.16; line total £48.96. [inferred from code: FrmXtraFormBackOrders.cs › CreateOrders @ 5b26475]

## Known quirks [assumption: confirm each with the team]
- **Number from the latest row** (pattern-risk). The next SO number is read from the latest order by ID with `NOLOCK`; two simultaneous saves could compute the same number, and the unique constraint would reject one.
- **4-digit back-order sequence** (bug at 10,000 back orders a year). `RIGHT('0000' + n, 4)` turns 10000 into `0000`: after `BO269999` comes `BO260000`, never used, so it saves. The next call reads it and gives `BO260001`, already used, so every later save fails the `IX_BackOrders` unique key until the year changes. What is the yearly volume? [inferred from code: 1_DBObjects.sql › GenerateBONumber, IX_BackOrders @ 5b26475]
- **Raw status IDs in SQL** (pattern-risk). One trigger compares status IDs directly instead of codes. [inferred from code: 1_DBObjects.sql › TRG_AllocateStockOrderLevel @ 5b26475]
- **Unallocated back-order units** stay on the back order: line Units −= allocated (not below 0), UnitsAllocated = 0, IsOrderCreated = true; a line at 0 units is completed, and the back order once all its lines are. [inferred from code: FrmXtraFormBackOrders.cs › CreateOrders (:1321-1347) @ 5b26475]
