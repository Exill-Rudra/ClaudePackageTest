---
name: error-fix
description: Finds and fixes a reported Phoenix bug. Use whenever someone reports that something crashes, throws, errors, hangs or gives a wrong figure and wants it found or fixed: "saving X crashes when…", "X throws…", "find and fix", "debug", "why does X fail", or a stack trace or error text. Reproduces the fault first (failing test or written repro steps), then fixes the root cause with the smallest change. Not for explaining working logic (explain-logic) or a planned change of behaviour (impact-analysis).
---

# error-fix

Fix the cause, not the symptom. **Reproduce first; never guess a fix.**

## 0. A wrong figure (a total, price, VAT or stock number that differs from what someone expects)
- Give the top 3 places where the two figures can diverge, ranked most likely first, each with `file:line` and the
  input that would make it differ (short shipment, re-pricing on refresh, carriage or charge VAT, rounding mode,
  a different code path such as the API, Sage). Don't lead with one guess; offer the rest on request.
- When data decides which cause it is, draft ONE read-only `SELECT` (with `@OrderID`-style parameters) that puts the
  two figures and their parts side by side, for the developer to run. You never run SQL; say so.
- Then reproduce the most likely cause below with illustrative figures.

## 1. Reproduce (before any fix)
- Read the error, then the code on its path (phx-find `<Name>` for every layer; SQL with `sql-refs.ps1 -Definition`).
- Prove the fault one of two ways, and **say which**:
  - **Failing test** in `Phoenix.xUnitTest` (see the write-tests skill), when the faulty code can run without a database;
  - **Written repro steps**: screen or endpoint, the data needed (e.g. "a customer with credit limit 0"), the click,
    and the line that fails, with the input that makes it fail (`file:line`, the value).
- Can't reproduce or pin it to an input? Edit nothing (no fix on a hunch), but still give a complete answer: what
  you checked, the possible causes ranked with `file:line`, a read-only `SELECT` where data decides it, and what
  you need (stack trace, data, screen).

## 2. Root cause
- One sentence: the input, the `file:line`, and why it fails there (e.g. divides by a value that can be 0).
- **Same pattern elsewhere**: search for the same expression or call (`git grep -n -F '<expr>' -- '*.cs'`); check
  the twin screen (order vs forward order vs back order, desktop vs API) and, near prices or charges, every copy
  (`pricing-copies.ps1 -Show <variable>` prints them side by side). When the fault is something **missing** (a reset, a
  guard, a rounding), search for the code that should have it and check every hit: one method can hold two. Do this
  before you say how many files it is in, and give both numbers ("6 of 14 calculations, in 5 files").
  Say which already handle it: an existing guard is the model for the fix.

## 3. Fix
- The smallest change that removes the cause, copied from the existing guard when one exists. No refactor, no
  unrelated edits, no new package.
- **A critical area** (money or data logic: the list in CLAUDE.md › Making a change): give the plan (files, lines,
  the change, which copies) and wait for a "go", unless the developer already gave one.
  Otherwise make the fix on a `feature/` branch.
- A database cause: draft the script with the upgrade-script skill; never run it.

## 4. Prove and report
- Re-run the failing test (now passing) or walk the repro steps against the fixed code; build the changed project.
- Report: cause (`file:line`), fix, other places with the same pattern (fixed or left, and why), how it was proven,
  what was not verified. Offer one next step, e.g. "Shall I add the test case to Phoenix.xUnitTest?"
