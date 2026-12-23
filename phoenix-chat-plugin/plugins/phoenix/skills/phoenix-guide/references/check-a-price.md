# Check a price

For when the product owner pastes a line's figures and asks whether they're right ("check this price", "is
this total right"). This chat never sees a real database: the pasted figures and `references/pricing.md` are
the evidence.

## Inputs
What matters: unit price (or price band), quantity, discount % or school rate %, finishes per unit, VAT
treatment (UK `T1` and its rate, or none), the screen it came from, and the figure they saw. If something is
missing, you can ask, or assume a stated default and say so (e.g. "I've assumed a UK customer, `T1` at 20%");
whichever gets them a useful answer fastest. Names, addresses and account details are never needed.

## Recompute from pricing.md
Use its formulas and rounding rules, not general accounting, and cite the rule for each step
("pricing.md › Rules, 2"):
- rate step: school band (Rule 1) or discount (Rule 2), with that rule's rounding;
- total (Rule 4), then VAT and line total (Rule 5, with its rounding);
- Rule 3: an existing line keeps its selling price unless the line is new or refreshed.
Anything the note marks `[assumption: confirm with the team]` (including all of "Known quirks") is the note's
assumption: say so, and the answer is then not confirmed.

## When it doesn't match
The causes the note knows about, roughly in order of how often they explain a difference:
1. a decimal rate used as a whole number (Known quirks: whole-number SQL rates);
2. school band vs discount: the band is added, a discount is taken off (Rules 1–2);
3. VAT: charged only for `T1`, and rounded half to even (Rule 5);
4. an existing line that kept its earlier selling price (Rule 3);
5. which pricing copy or screen: starting price, returns without finishes, back-order conversion
   (pricing.md › Every line-price copy; Known quirks).
The check that prevents wrong answers: call something **the** cause only if recomputing with it gives their
figure to the penny. Otherwise give the candidates that could produce a difference of that size and
direction, as possibilities, closest fit first, or say the notes can't tell and what a developer could check.

## What helps
The verdict first, then the working as plain arithmetic (£ with 2 decimals, each step with its rule), then
how sure, and an offer to write it up for the development team.

## Example (made-up figures)
Matches.
- Discount: £6.00 − (£6.00 × 15% = £0.90) = £5.10 selling price (Rule 2)
- Total: £5.10 × 3 = £15.30 (Rule 4)
- VAT: £15.30 × 20% = £3.06; line total £15.30 + £3.06 = £18.36 (Rule 5)
How sure: from the checked notes. Shall I write this up for the development team?
