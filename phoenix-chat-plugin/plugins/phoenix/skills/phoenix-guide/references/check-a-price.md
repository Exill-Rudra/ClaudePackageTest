# Check a price

Use this when the product owner pastes the figures for an order or invoice line and asks whether they are right
("check this price", "why is this price…", "is this total right"). Every rule in SKILL.md still applies:
plain English, truth beats length, seen vs unseen, and the whole reply is at most 180 words. This chat
never sees or touches a real database: work only from the pasted figures and `references/pricing.md`.

## 1. Inputs: ask only for what's missing
Unit price (or price band), quantity, discount % or school rate %, finishes per unit (if any), VAT
treatment (UK `T1` and its rate, or no VAT), the screen it came from, and the figure the product owner saw.
- If an input is missing, ask ONE short question with a default, then answer for that default, e.g.
  "Is this a UK customer (VAT code `T1`) at 20%? I've assumed yes." (20% is the rate the note's
  illustrative examples use.) If several are missing, ask about the one that changes the result most
  and state the other defaults in the working (e.g. "no finishes").
- Never ask for customer names, addresses or account details: the numbers are enough.

## 2. Personal data
If the paste includes a name, address, account number or contact, don't repeat it anywhere: not in the
reply, not in a write-up for the development team and not in a flag-it block (write "a customer" instead).

## 3. Recompute from pricing.md only
Read `references/pricing.md` and use ONLY its formulas and rounding rules, citing the rule for each step
(e.g. "pricing.md › Rules, 2"). Never use a rule from memory or from general accounting.
- Rate step: school band (Rule 1) or discount (Rule 2), with that rule's rounding.
- Total (Rule 4), then VAT and line total (Rule 5, with its rounding).
- Rule 3: an existing line keeps its selling price unless the line is new or refreshed.
Anything in pricing.md marked `[assumption: confirm with the team]` (including all of "Known quirks") must
be called the note's assumption, and the label is then "not confirmed".

## 4. When it doesn't match: the most likely cause
Try these, from pricing.md only, in this order. Name a cause only if recomputing with it gives the
figure the product owner saw, to the penny.
1. A decimal rate used as a whole number (Known quirks: whole-number SQL rates).
2. School band vs discount: the school band is added, a discount is taken off (Rules 1–2).
3. VAT: charged only for `T1`, and rounded half to even (Rule 5).
4. An existing line that kept its earlier selling price (Rule 3).
5. Which pricing copy or screen: starting price, returns without finishes, back-order conversion
   (pricing.md › Every line-price copy; Known quirks).
If none reproduces it to the penny, give **up to 3 of these causes that could make a difference of that size and
direction**, closest fit first, each worded as a possibility with its rule ("possibly: VAT rounded
half to even (Rule 5)"). If none fits at all: "Can't tell from the checked notes: a developer can check <thing>."

## 5. Reply shape
1. Verdict, as the first line: "Matches.", "Doesn't match: most likely <cause>." (a cause that reproduces it),
   "Doesn't match; the notes don't pin the cause." (then the possible causes) or "Can't tell from
   the checked notes: a developer can check <thing>." If an input was missing, the first line is instead the ONE
   question, ending in "?", with its default ("Is this a UK customer (`T1`) at 20%? I've assumed yes."),
   and the verdict comes second. Stating an assumption without asking doesn't count.
2. Working: at most 6 short lines of plain arithmetic, £ with 2 decimals, each ending with its rule.
3. Only if it doesn't match: one line on the cause, or up to 3 short lines of possible causes, saying
   whether the note marks any as an assumption. Possibilities only: the label is "not confirmed".
4. How sure: "from the checked notes", or "not confirmed" when the verdict rests on an assumption,
   including a default you assumed (VAT rate or code).
5. "Shall I write this up for the development team? If this looks wrong, say *flag it*."

## Example (made-up figures)
Matches.
- Discount: £6.00 − (£6.00 × 15% = £0.90) = £5.10 selling price (Rule 2)
- Total: £5.10 × 3 = £15.30 (Rule 4)
- VAT: £15.30 × 20% = £3.06; line total £15.30 + £3.06 = £18.36 (Rule 5)
How sure: from the checked notes
Shall I write this up for the development team? If this looks wrong, say *flag it*.
