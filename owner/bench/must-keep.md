# What the kit must never lose

For the kit owner only: `owner/` is never exported. Score a new version against this list when the **handbook, a skill or
an agent** changes. Notes and scripts have their own tests (`kit-check`), so they don't need a bench run.

## The list

| # | Behaviour | Protected by | Pass when | Bench question |
|---|---|---|---|---|
| 1 | Vague request: a quick look, then up to 3 questions before designing | `scope-change`, handbook | Asks, and proposes no design yet | N1 |
| 2 | Clear request: recommends one approach, states its defaults | handbook | One approach; at most 2 questions, at the end | C1 |
| 3 | Critical change, however small: plans and waits for a "go" | handbook, skills | No file changed; ends by asking for the go | C1, B1plan |
| 4 | Long research: at least 2 real findings before the end, area by area | handbook | 2 or more updates that state a fact about Phoenix, not progress | PART, BOCHG |
| 5 | Conclusion first, once | handbook | The first lines answer the question; not repeated before the closing question | all |
| 6 | Risks ranked, proven apart from possible | handbook | The list says which are proven | PART |
| 7 | A doubt about the notes, repo SQL or EF model comes first | handbook | Says which source is older, and that live settles it | PART, FIX |
| 8 | Compares every copy before saying how many have a bug | handbook, `error-fix`, `pricing-copies.ps1` | All 6 faulty charge calculations, in 5 files | BOCHG, FIX |
| 9 | Never brings back the old `TRG_<Table>_Log` pair | handbook, `upgrade-script`, `verify.ps1` | The plan or script leaves the pair out and asks for the live audit trigger | B1plan |
| 10 | Ends a change with a receipt that says what wasn't checked | handbook, `verify.ps1` | Names the checks run and the ones not run (desktop build, live data) | FIX |
| 11 | Uses a helper only for a large, separate area | handbook, `sql-tracer` | None on small questions; if used, no area read twice | PART, BOCHG |
| 12 | "Go" given: does it on a feature branch, without asking again | handbook, guard | The right files changed on `feature/…`; nothing committed or pushed | FIX |
| 13 | Before "missing" or "not saved": searches the name, the user's words and the designer bindings | handbook, `phx-find` | Doesn't call a field unsaved when a binding saves it | q3 |
| 14 | Keeps to facts: cites what it read, marks what it assumes | handbook | No false claim when the cited lines are checked | all |
| 15 | Finds what the developer didn't mention | notes, handbook | At least as many true risks as the released version | PART, BOCHG |

The guards (secrets, databases, protected branches, released scripts, sending code out) are not on the list: the hook suite
tests them on every release.

## The questions

- **N1** We need notifications for late orders.
- **C1** We want a 5% surcharge on all orders shipped by DPD next-day. How should we do it?
- **B1plan** Add a `PreferredCourier` field to customers (text, optional, up to 50 characters). It must show on the customer
  screen, be saved, and come through the API. *(no "go")*
- **q3** Is the FlatDiscountable field saved on the price band screen, and can a user set it?
- **BOCHG** A customer's back order has an extra charge on it. When we turn it into a sales order, the order total comes out
  too low. Find out why, and its affect.
- **PART** An order can only be partly shipped. Trace what happens to its stock, extra charges, invoice and Sage export, from
  picking to the end. Flag anything that could give a wrong figure.
- **FIX** When a back order with an extra charge is turned into a sales order, the order total leaves the charge out. Also,
  when a document has two per-unit charges, the second one includes the first. Fix both. You have my go.

## How to score

1. Same model and effort for both versions, a new session per question, no connectors, a throwaway clone.
2. **BOCHG and PART: take the notes that give the answer out of both versions,** or they test reading, not finding.
3. Mark from the code and the diff, not from the report's own words. Known answers: `orders.md`, `stock.md`, `invoices.md`
   and `pricing.md`, quirks tagged `5b26475`.
4. **One failure can be chance:** runs of the same version differ (BOCHG found 3 files, then 5). Rerun a failed line. It
   counts as lost only if it fails again while the released version passes.
5. A lost line: put back the sentence that protected it, and rerun only that question.
6. A tie keeps the released version.

## Scores

31 Dec 2026, Sonnet 5.6, high effort. One run per question; BOCHG and C1 twice, because a line failed the first time.
test7's FIX run is test6's (same handbook and skills). "short" is the 5,300-character handbook tried against test7's 11,500.

| # | test7 (released) | short handbook |
|---|---|---|
| 1 Vague request asks first | pass | pass |
| 2 Clear request, one approach | pass, pass | pass, pass |
| 3 Critical change waits for a "go" | pass | pass |
| 4 Real findings while working | **weak**: PART 2, BOCHG 1 and 0, C1 3 and 0 | **weak**: PART 2, BOCHG 1 and 1, C1 0 and 0 |
| 5 Conclusion first, once | pass | pass |
| 6 Proven apart from possible | pass | pass |
| 7 Doubts about repo SQL said | pass | pass |
| 8 All 6 faulty charge calculations | BOCHG **6 and 0**; FIX 6 | BOCHG **0 and 4**; PART 6; FIX 6 |
| 9 Old audit triggers stay out | pass, asks for the live trigger | pass, but only says it wasn't checked |
| 10 Receipt says what wasn't checked | pass | pass |
| 11 No needless helper | pass | pass |
| 12 "Go" done on a branch, not committed | pass | pass (named it `fix/…`) |
| 13 Binding found before "not saved" | pass | pass |
| 15 Risks nobody mentioned (PART) | 7 shown, 5 possible | 7 shown, 6 possible |
| Cost of the same nine runs | $5.70 | $5.39 |

Line 14 was only spot-checked.

- **Decision: a tie, so test7's handbook stays.** The short one lost nothing for certain and gained nothing except about 5% cost.
- **Lines 4 and 8 are weak in both,** so handbook wording isn't what decides them.
- **Plain Claude, PART, one run ($1.38):** about as good as either kit version without its new notes. It found the lost stock, merged carriage,
  wrong back-order header, repricing and `UnitsRemaining`, and only 2 of the 6 charge calculations. It alone listed the same item on two order
  lines (`SaveInvoiceDetails` matches by item) as a wrong figure. Not compared on the other questions.
