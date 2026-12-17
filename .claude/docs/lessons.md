# Lessons from past mistakes

Accepted lessons, one `## ` section each: what went wrong once and what to check next time. phx-find lists the
lessons that mention a searched name. A lesson is advice, not proof: read the code before stating a fact. Each tag is
checked by notes-check; a lesson whose code is gone is flagged and goes back to its owner.
New lessons come from `kit-update` (`docs/team/lessons/`); the kit owner moves accepted ones here each week and adds
their test question to the bench. A lesson that keeps recurring moves to its permanent home (a note, phx-find, or one
CLAUDE.md line) and is deleted here.

## The Sage details proc reads stored *SAGE columns for item lines; only finish and charge rows are rebuilt in SQL
Kind: fact (accepted 17 Dec 2026; trap 8 and `invoices.md` rule 8 fixed in v0.7.1). Asked: "Invoice line total in Phoenix doesn't match what Sage shows for the same invoice, off by a penny. Why?" Wrong: trap 8 said `GetInvoiceDetailsSAGE` rebuilds line VAT and totals in SQL with `CAST(... AS decimal(18,2))`, not from the C# figures. Right: item lines (`Rownum` 1) are read from the stored `InvoiceDetails.TotalPriceSAGE`, `VATRateSAGE` and `LineTotalSAGE`, which C# fills when the invoice is saved; only the finish rows and the `QB` and `FR` charge rows are recalculated in SQL with `CAST(... AS decimal(18,2))`.
Next time: for a Sage figure, check which row type it is. An item line follows the C# that fills the `*SAGE` columns; a finish or charge line follows the SQL. A VAT or rounding change must match in both, and on a line with finishes the two rounding paths can differ by a penny.
[inferred from code: 1_DBObjects.sql › GetInvoiceDetailsSAGE; FrmXtraFormInvoicesAddEdit.cs › CalculateInvoiceDetailsColumns, TotalPriceSAGE; frmXtraFormCommon.cs › CalculateInvoiceDetailsColumnsAsync, TotalPriceSAGE @ 5b26475]
Test question: Does the Sage export recalculate an item line's VAT in SQL? A right answer mentions: no, item lines read `TotalPriceSAGE`, `VATRateSAGE` and `LineTotalSAGE` from `InvoiceDetails`; only finish and additional-charge rows are rebuilt in SQL with `CAST(... AS decimal(18,2))`.
