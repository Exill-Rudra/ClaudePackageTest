# Pricing

verified-at: 5b26475 (9 Dec 2026). Scope: line price, VAT and line total on orders, back orders, returns, invoices; additional charges.
Trust the code over this note; if they differ, say so and propose the fix with the kit-update skill.

## Where it lives
| Step | C# | SQL |
|---|---|---|
| School-band rate | [inferred from code: OrderDetailsDAL.cs › GetSchoolRate; OrderReturnDetailsDAL.cs › GetSchoolRate @ 5b26475] | [inferred from code: 1_DBObjects.sql › GetSchoolRate @ 5b26475] |
| Discount rate | [inferred from code: OrderDetailsDAL.cs › GetDiscountRate; OrderReturnDetailsDAL.cs › GetDiscountRate @ 5b26475] | [inferred from code: 1_DBObjects.sql › GetDiscountRate @ 5b26475] |
| Finishes price | [inferred from code: frmXtraFormOrdersAddEdit.cs › GetOrderFinishesPriceAsync @ 5b26475] | — |
| Batch repricing | none | [inferred from code: 1_DBObjects.sql › CalculateOldPricing_Orders @ 5b26475] (also `_BackOrders`, `_Invoices`) |

## Every line-price copy (the one tagged list)
Find them: `git grep -nE 'Calculate\w*Columns|GetSchoolRate'` (C# only; for `1_DBObjects.sql` use `sql-refs.ps1`).
- **Full price** (school band or discount, finishes, VAT). The OrdersBLL copy serves the API and the customers-screen web import. [inferred from code: OrdersBLL.cs › CalculateOrderDetailsColumnsAsync; PhoenixERPController.cs › PostOrderAsync; frmXtraFormCustomers.cs › ImportBulkWebOrdersAsync; OrderDetailsBLL.cs › CalculateOrderDetailsColumnsForAVUnits(Async); frmXtraFormOrdersAddEdit.cs › CalculateOrderDetailsColumnsAsync; FrmXtraFormBackOrdersAddEdit.cs › CalculateOrderDetailsColumns(Async); FrmXtraFormInvoicesAddEdit.cs › CalculateInvoiceDetailsColumns @ 5b26475]
- **Full price, no finishes** (returns). [inferred from code: OrderReturnDetailsBLL.cs › CalculateOrderReturnDetailsColumnsForAVUnits(Async); FrmXtraFormOrderCreditReturnAddEdit.cs › CalculateOrderDetailsColumnsAsync @ 5b26475]
- **Total and VAT only**, keeping the line's selling price (back-order conversion, shared helpers, packing, picking). [inferred from code: FrmXtraFormBackOrders.cs › CalculateOrderDetailsColumns, CalculateBackOrderDetailsColumns, CalculateBackOrderDetailsColumnsForReport; frmXtraFormCommon.cs › CalculateBackOrderDetailsColumns(Async), CalculateInvoiceDetailsColumnsAsync, CalculateInvoiceDetailsColumnsOrderReturnAsync; frmXtraFormOrdersPacking.cs › CalculateBackOrderDetailsColumnsAsync; frmXtraFormOrdersPicking.cs › CalculateBackOrderDetailsColumnsAsync @ 5b26475]

## Additional charges (extras on top of the lines: a surcharge goes here, not into the line price)
A charge type is a `Charges` row; its `CalculationMethod` is `FR` (flat: SellingPrice × the charge's Units) or `QB` (SellingPrice × the lines' units, per VAT group). It is copied to `OrderAdditionalCharges`, `BackOrderAdditionalCharges`, `InvoiceAdditionalCharges` and `OrderReturnAdditionalCharges` (default `FR`); VAT only for `T1`, rounded to 2 dp. Each method is a branch in 11 C# files (`git grep -n 'CalculationMethod == "FR"' -- '*.cs'`: the order, back-order, invoice, credit-return, packing and picking screens, their charge dialogs and frmXtraFormCommon). A new method, such as a percentage, needs every branch plus the SQL procs `Get(Order|BackOrder|Invoice)AdditionalCharges` and the two `…AdditionalChargesReport` procs. [inferred from code: Charge.cs › CalculationMethod; frmXtraFormCommon.cs › GetAdditionalChargeAsync, GetAdditionalChargeForBackOrder(Async); 1_DBObjects.sql › GetOrderAdditionalChargesReport, GetInvoiceAdditionalChargesReport @ 5b26475]

## Rules [inferred from code: OrderDetailsBLL.cs › CalculateOrderDetailsColumnsForAVUnits; 1_DBObjects.sql › GetDiscountRate @ 5b26475]
1. **School band.** Price band `FlatDiscountable`: rate = band `Discount`. Selling += Selling × rate (2 dp, half away from zero); no discount.
2. **Discount.** Otherwise the rate is the customer-product discount, else the band `Discount` if product and item are `Discountable`, else 0. Selling −= Selling × rate (half away from zero).
3. Rules 1–2 run only for a new line or on refresh (OrdersBLL: always); an existing line keeps its selling price.
4. **Total** = (Selling + finishes per unit) × Units; finishes per unit = sum of the order's finish prices.
5. **VAT** only for VAT status `T1` (comment: "For UK Customers"), at the item's rate, else 0. VAT = Total × rate, rounded half to even. LineTotal = Total + VAT.

## Examples (illustrative inputs, not Phoenix data) [inferred from code: OrderDetailsBLL.cs › CalculateOrderDetailsColumnsForAVUnits @ 5b26475]
- **School band.** £12.00, school 10%, finishes £2.50, 3 units, `T1`, VAT 20%: Selling 12.00 + 1.20 = £13.20; Total (13.20 + 2.50) × 3 = £47.10; VAT £9.42; line total £56.52.
- **Discount.** £8.00, discount 15%, 10 units, `T1`, VAT 20%: Selling 8.00 − 1.20 = £6.80; Total £68.00; VAT £13.60; line total £81.60. Non-`T1`: VAT £0, line total £68.00.

## Known quirks [assumption: confirm each with Ketan]
- **Starting price** (difference). OrdersBLL and the back-order and invoice screens start from the item's list price; the order and return screens only when flagged; OrderDetailsBLL and OrderReturnDetailsBLL from the line's current price. [inferred from code: frmXtraFormOrdersAddEdit.cs › CalculateOrderDetailsColumnsAsync; OrderDetailsBLL.cs › CalculateOrderDetailsColumnsForAVUnits @ 5b26475]
- **School band is a markup** (pattern-risk): added to the price, though the SQL column is named `Discount`.
- **Whole-number SQL rates** (pattern-risk). Both rate functions are `returns decimal`, so 7.5% becomes 8%: £0.96 on £12.00, not £0.90.
- **VAT rounds half to even** (difference). £10.10 at 5% = 0.505 → £0.50, not £0.51.
- **Returns and finishes** (difference). Return lines leave finishes out: the school-band line as a return is Total £39.60, line total £47.52 (order: £56.52). The return-invoice helper adds them. [inferred from code: FrmXtraFormOrderCreditReturnAddEdit.cs › CalculateOrderDetailsColumnsAsync; frmXtraFormCommon.cs › CalculateInvoiceDetailsColumnsOrderReturnAsync @ 5b26475]
- **`CalculateOldPricing_*`, `GetSchoolRate_2024`, `GetDiscountRate_2024`** (difference): no app caller; the `_2024` functions are mapped in the generated EF model only.
