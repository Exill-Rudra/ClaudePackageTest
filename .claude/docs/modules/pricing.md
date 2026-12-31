# Pricing

verified-at: 5b26475 (14 Dec 2026, re-audited line by line). Scope: line price, VAT and line total on orders, back orders, returns, invoices; additional charges.
A map, not the proof: read the code before stating a fact. If they differ, trust the code and say so in one line.
The SQL below was read from `1_DBObjects.sql` (18 March 2026), which is older than the live databases: before changing a trigger, procedure or function, ask for its live definition.

## Where it lives
| Step | C# | SQL |
|---|---|---|
| School-band rate | [inferred from code: OrderDetailsDAL.cs › GetSchoolRate (also called by OrderReturnDetailsBLL; the OrderReturnDetailsDAL copies have no caller) @ 5b26475] | [inferred from code: 1_DBObjects.sql › GetSchoolRate @ 5b26475] |
| Discount rate | [inferred from code: OrderDetailsDAL.cs › GetDiscountRate (also used for returns) @ 5b26475] | [inferred from code: 1_DBObjects.sql › GetDiscountRate @ 5b26475] |
| Finishes price | [inferred from code: frmXtraFormOrdersAddEdit.cs › GetOrderFinishesPriceAsync @ 5b26475] | — |
| Batch repricing | none | [inferred from code: 1_DBObjects.sql › CalculateOldPricing_Orders @ 5b26475] (also `_BackOrders`, `_Invoices`) |

## Every line-price copy (the one tagged list)
Find them: `pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1` (or phx-find `GetSchoolRate`).
- **Full price** (school band or discount, finishes, VAT). The OrdersBLL copy serves the API and the customers-screen web import. [inferred from code: OrdersBLL.cs › CalculateOrderDetailsColumnsAsync; PhoenixERPController.cs › PostOrderAsync; frmXtraFormCustomers.cs › ImportBulkWebOrdersAsync; OrderDetailsBLL.cs › CalculateOrderDetailsColumnsForAVUnits(Async); frmXtraFormOrdersAddEdit.cs › CalculateOrderDetailsColumnsAsync; FrmXtraFormBackOrdersAddEdit.cs › CalculateOrderDetailsColumns(Async); FrmXtraFormInvoicesAddEdit.cs › CalculateInvoiceDetailsColumns @ 5b26475]
- **Full price, no finishes** (returns). [inferred from code: OrderReturnDetailsBLL.cs › CalculateOrderReturnDetailsColumnsForAVUnits(Async); FrmXtraFormOrderCreditReturnAddEdit.cs › CalculateOrderDetailsColumnsAsync @ 5b26475]
- **Total and VAT only**, keeping the line's selling price (back-order conversion, shared helpers, packing, picking). [inferred from code: FrmXtraFormBackOrders.cs › CalculateOrderDetailsColumns, CalculateBackOrderDetailsColumns, CalculateBackOrderDetailsColumnsForReport; frmXtraFormCommon.cs › CalculateBackOrderDetailsColumns(Async), CalculateInvoiceDetailsColumnsAsync, CalculateInvoiceDetailsColumnsOrderReturnAsync; frmXtraFormOrdersPacking.cs › CalculateBackOrderDetailsColumnsAsync; frmXtraFormOrdersPicking.cs › CalculateBackOrderDetailsColumnsAsync @ 5b26475]

## Additional charges (extras on top of the lines: a surcharge goes here, not into the line price)
A charge type is a `Charges` row; its `CalculationMethod` is `FR` (flat: SellingPrice × the charge's Units) or `QB` (SellingPrice × the lines' units, per VAT group). It is copied to `OrderAdditionalCharges`, `BackOrderAdditionalCharges`, `InvoiceAdditionalCharges` and `OrderReturnAdditionalCharges`. The `Charges` column default is `FL`, which no C# branch handles; seeded charges are `FR`/`QB`. C# totals add VAT only for `T1`, rounded to 2 dp; the two `…AdditionalChargesReport` procs apply the rate whatever the VAT status. Each method is a branch in 11 C# files (`git grep -n 'CalculationMethod == "FR"' -- '*.cs'`: the order, back-order, invoice, credit-return, packing and picking screens, their charge dialogs and frmXtraFormCommon). A new method, such as a percentage, needs every branch plus the SQL procs `Get(Order|BackOrder|Invoice)AdditionalCharges`, `GetOrderReturnAdditionalCharges` (in the EF model only, not in `1_DBObjects.sql`) and the two `…AdditionalChargesReport` procs. [inferred from code: Charge.cs › CalculationMethod; frmXtraFormCommon.cs › GetAdditionalChargeAsync, GetAdditionalChargeForBackOrder(Async); 1_DBObjects.sql › GetOrderAdditionalChargesReport, GetInvoiceAdditionalChargesReport, Charges (default 'FL'); 3.2_DataSeed.sql › Charges @ 5b26475]
API and web-import orders get no charges: `CreateOrderFromAPI` saves lines and finishes only, and `CalculateSummaryForOrders` totals the lines; the API payload has no charges field. [inferred from code: OrdersBLL.cs › CreateOrderFromAPI, CalculateSummaryForOrders; OrdersDTO.cs › OrderAPI @ 5b26475]

## Rules [inferred from code: OrderDetailsBLL.cs › CalculateOrderDetailsColumnsForAVUnits; 1_DBObjects.sql › GetDiscountRate @ 5b26475]
1. **School band.** Price band `FlatDiscountable` and a rate > 0 AFTER SQL's whole-number rounding: rate = band `Discount`. SchoolPrice = Selling × rate (2 dp, half away from zero); Selling += SchoolPrice; discount 0. A flat band whose rate rounds to 0 falls through to rule 2.
2. **Discount.** Otherwise the rate is the customer-product discount, else the band `Discount` if product and item are `Discountable`, else 0. `DiscountValue` = Selling × rate, NOT rounded; Selling = round(Selling − DiscountValue, 2, half away from zero). [inferred from code: OrderDetailsBLL.cs:222-223 @ 5b26475]
3. Rules 1–2 run only for a new line or on refresh (OrdersBLL: always); an existing line keeps its selling price.
4. **Total** = (Selling + finishes per unit) × Units; finishes per unit = sum of the order's finish prices.
5. **VAT** only for VAT status `T1` (comment: "For UK Customers"), at the line's VAT rate (the item's rate by default; editable on the order and return screens), else 0. VAT = Total × rate, rounded half to even. LineTotal = Total + VAT.

## Examples (illustrative inputs, not Phoenix data) [inferred from code: OrderDetailsBLL.cs › CalculateOrderDetailsColumnsForAVUnits @ 5b26475]
- **School band.** £12.00, school 10%, finishes £2.50, 3 units, `T1`, VAT 20%: Selling 12.00 + 1.20 = £13.20; Total (13.20 + 2.50) × 3 = £47.10; VAT £9.42; line total £56.52.
- **Discount.** £8.00, discount 15%, 10 units, `T1`, VAT 20%: Selling 8.00 − 1.20 = £6.80; Total £68.00; VAT £13.60; line total £81.60. Non-`T1`: VAT £0, line total £68.00.

## Known quirks [assumption: confirm each with the team]
- **Starting price** (difference). OrdersBLL and the back-order and invoice screens start from the item's list price; the order and return screens only when flagged; OrderDetailsBLL and OrderReturnDetailsBLL from the line's current price. [inferred from code: frmXtraFormOrdersAddEdit.cs › CalculateOrderDetailsColumnsAsync; OrderDetailsBLL.cs › CalculateOrderDetailsColumnsForAVUnits @ 5b26475]
- **School band is a markup** (pattern-risk): added to the price, though the SQL column is named `Discount`.
- **Whole-number SQL rates** (bug). `GetSchoolRate`, `GetDiscountRate` and both `_2024` copies are `returns decimal` (decimal(18,0)): 7.5% becomes 8% (£0.96 on £12.00, not £0.90), and a rate under 0.5% becomes 0, so a school band below 0.5% prices as an ordinary band.
- **Unrounded discount amount** (difference). `DiscountValue` is kept unrounded in C# and stored as decimal(12,2) (SqlClient cuts extra decimals when EF sets the scale), so stored DiscountValue + Selling can differ from the list price by 1p.
- **VAT rounds half to even** (difference). £10.10 at 5% = 0.505 → £0.50, not £0.51.
- **Returns and finishes** (difference). Return lines leave finishes out: the school-band line as a return is Total £39.60, line total £47.52 (order: £56.52). The credit note adds none back: `CalculateInvoiceDetailsColumnsOrderReturnAsync` has no caller, and lines keep the return's TotalPrice. [inferred from code: FrmXtraFormOrderCreditReturnAddEdit.cs › CalculateOrderDetailsColumnsAsync; frmXtraFormCommon.cs:3646, :3679 @ 5b26475] Until ticket 1090 (Sep 2026) return lines included finishes: `40f2d55c3` moved the term from the return screen into `OrderReturnDetailsBLL`, and `34dc356c0` removed it there [assumption: intended or a regression; the ticket's description would confirm it].
- **Quantity charges on a new company** (bug, new databases only). The seed gives `CalculationType` the code `GB` for quantity-based, but charges use `QB`, and the six `Get(Order|BackOrder|Invoice)AdditionalCharges` queries inner-join on that code, so a database built from the seed lists no `QB` charges. [inferred from code: 3.2_DataSeed.sql › CalculationType; 1_DBObjects.sql › GetOrderAdditionalCharges, GetBackOrderAdditionalCharges, GetInvoiceAdditionalCharges @ 5b26475] [assumption: live companies hold `QB`; `SELECT Code FROM CalculationType` on one company would confirm it]
- **`CalculateOldPricing_*`, `GetSchoolRate_2024`, `GetDiscountRate_2024`** (difference): no app caller; the `_2024` functions are mapped in the generated EF model only.
