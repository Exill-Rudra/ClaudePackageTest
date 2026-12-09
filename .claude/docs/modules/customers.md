# Customers

verified-at: 5b26475 (9 Dec 2026). Scope: customers, price bands, customer-product discounts, account status and credit, and how a band reaches a line price. The pricing rules themselves: `pricing.md`.
Trust the code over this note; if they differ, say so and propose the fix with the kit-update skill.

## Where it lives
| Step | C# | SQL |
|---|---|---|
| Customer list / edit | [inferred from code: frmXtraFormCustomers.cs › FetchGridDataAsync; frmXtraFormCustomersAddEdit.cs › SaveCustomer @ 5b26475] | [inferred from code: 1_DBObjects.sql › GetCustomers @ 5b26475] |
| Price band list / edit | [inferred from code: frmXtraFormCustomersPriceBand.cs; frmXtraFormCustomersPriceBandAddEdit.cs › Save; PriceBandBLL.cs › ValidateFurtherTransaction @ 5b26475] | table `PriceBands`; `GetPriceBands` not in `Assets/DB` |
| Customer-product discount | [inferred from code: FrmXtraFormCustomerProductDiscountAddEdit.cs › (DiscountRate save); CustomerProductDiscountDAL.cs › GetCustomerProductDiscounts @ 5b26475] | [inferred from code: 1_DBObjects.sql › GetCustomerProductDiscount @ 5b26475] |
| Band/discount → line rate | [inferred from code: OrderDetailsDAL.cs › GetSchoolRate, GetDiscountRate @ 5b26475] | [inferred from code: 1_DBObjects.sql › GetSchoolRate, GetDiscountRate @ 5b26475] |
| Credit figures | [inferred from code: CustomersBLL.cs › GetCustomerFinancialDetail(Async) @ 5b26475] | [inferred from code: 1_DBObjects.sql › GetCustomerFinancialDetail @ 5b26475] |
| Account status history | [inferred from code: CustomerLogDAL.cs › GetCustomerAccountStatusLogs @ 5b26475] | [inferred from code: 1_DBObjects.sql › TRG_customerAccountStatusLog @ 5b26475] |
| Sub-lists (contacts, delivery addresses, finishes) | [inferred from code: CustomersContactsDAL.cs, CustomerDeliverAddressesDAL.cs, FinishesDAL.cs @ 5b26475] | `GetCustomersContacts`, `GetCustomerDeliverAddresses`, `GetFinishes` |

## Rules
1. **A customer has one price band** (`Customers.PriceBandID` → `PriceBands`: `Name`, `Discount`, `FlatDiscountable`). A band in use by any customer can't be deleted. [inferred from code: Phoenix.EFCore/Customer.cs; PriceBandBLL.cs › ValidateFurtherTransaction @ 5b26475]
2. **How a band reaches the price.** The line-price copies call `GetSchoolRate(customer)` and `GetDiscountRate(customer, product, item)`; they read the customer's band at that moment. School band (`FlatDiscountable`) = markup; otherwise a customer-product discount wins, else the band `Discount` if product and item are `Discountable`. Rounding, copies and which lines reprice: `pricing.md`. [inferred from code: 1_DBObjects.sql › GetSchoolRate, GetDiscountRate @ 5b26475]
3. **Change a band's rate** on `frmXtraFormCustomersPriceBandAddEdit` (`Discount`; saved with the unit of work). It applies to new lines and refreshed lines only; existing lines keep their selling price (`pricing.md` rule 3). [inferred from code: frmXtraFormCustomersPriceBandAddEdit.cs › Save @ 5b26475]
4. **Customer-product discounts** are per customer and per **product** (not item), rate `DiscountRate`. [inferred from code: Phoenix.EFCore/CustomerProductDiscount.cs @ 5b26475]
5. **Account status** is a `Statuses` row of type `ACCSTATUS`, but screens compare its `Code`: `0` Open, `2` Closed and `3` Liquidation lock editing, `5` Exceeded credit limit, `6` Overdue, `9` Proforma only. A trigger logs each change to `CustomerLog`. [inferred from code: 3.2_DataSeed.sql › ACCSTATUS rows; FrmXtraFormInvoicesAddEdit.cs › (AccountStatusCode checks); 1_DBObjects.sql › TRG_customerAccountStatusLog @ 5b26475]
6. **Credit.** Available credit = `CreditLimit` − `Balance` − orders in progress (SO status category `INPROGRESS`, not yet exported). The order and forward-order screens **warn** (a confirmation message, not a block) when order value + balance + in progress exceeds the limit; skipped for codes `9` and `6`. `Balance` and `CreditLimit` arrive from Sage imports. [inferred from code: 1_DBObjects.sql › GetCustomerFinancialDetail; frmXtraFormOrdersAddEdit.cs › (exceededLimitedBy); FrmXtraFormForwardOrders.cs › (exceededLimitedBy); frmXtraFormCustomers.cs › ImportSAGEXML @ 5b26475]
7. **Pricing year.** The customers list has a year picker; `GetCustomers` reads `Customers_<year>` when the year isn't the current one. "Import pricing" writes bands into `Customers_2024`. [inferred from code: frmXtraFormCustomers.cs › FetchGridDataAsync, ImportCustomersBands; 1_DBObjects.sql › GetCustomers @ 5b26475]

## Examples (illustrative inputs, not Phoenix data)
- **Credit warning.** Limit £5,000, balance £3,200, in progress £1,500, new order £600: exceeded by £300 (6%); the user sees the warning and can still confirm.
- **Band change.** Band `Discount` 10 → 12: a new line at £10.00 sells at £8.80 (was £9.00); a line saved earlier stays £9.00 until refreshed.

## Known quirks [assumption: confirm each with Ketan]
- **School flag not editable** (difference). The band edit screen's `FlatDiscountable` save is commented out, so a band becomes a school band only by data. [inferred from code: frmXtraFormCustomersPriceBandAddEdit.cs › Save @ 5b26475]
- **Forward-order credit % divides by the limit** (bug). With `CreditLimit` 0 the forward-order screen divides by zero; the order screen guards it (`== 0 ? 1`). [inferred from code: FrmXtraFormForwardOrders.cs › (percentage) @ 5b26475]
- **Pricing-year tables** (difference): SQL creates `Customers_2024` and `Customers_2025`, but the EF model has only `Customers_2024`. Is a new `Customers_<year>` made each year, and by whom? [inferred from code: 1_DBObjects.sql › CREATE TABLE Customers_2024, Customers_2025; Phoenix.EFCore/Customers_2024.cs @ 5b26475]
- **`IsCustomerCreditLimitReached`** (difference): its only caller is commented out.
