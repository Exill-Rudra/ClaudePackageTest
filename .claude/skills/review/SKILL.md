---
name: review
description: Reviews a Phoenix code change before it is merged: the current uncommitted diff, the branch against its base, or named files or commits. Use when asked to "review my change", "review this branch / diff / PR", "check my code before I open the PR" or "anything wrong with this change?". Findings ranked, each with file:line and one fix. Read-only. For writing the PR text, use logic-summary.
---

# review

Read-only: **never edit, stage or commit**. Review what changed, not the whole file.

## 1. Get the change
- Default: `git status` + `git diff HEAD` (uncommitted). A branch: `git diff <base>...HEAD`, base from the
  developer or `Staging/V9.0.0.1` [assumption: confirm with the team]. Named files or commits: diff those only.
- The developer's original request (pasted, or in the PR text): review against it too: what was asked but is
  missing, and what changed but wasn't asked. You did not write this change: check it, don't defend it.
- No diff: say so and stop. Never review config files (`appsettings*.json`, `*.config`, …): name them only.
- Read each changed hunk with enough context to know the method, and the module note for the area.

## 2. Check (in this order)
1. **Correctness**: the new code does what the change intends for every branch (null, 0, empty, new vs existing
   line, UK vs non-UK); exceptions, async/await, transactions; no behaviour changed by accident.
2. **Copies and twins**: a pricing change in one copy must be in all (`pricing.md`, `pricing-copies.ps1`); the
   twin screen (order / forward order / back order / invoice / return) and the API path (`Phoneix.API`).
3. **SQL and databases**: a changed proc, function, table or seed needs a NEW upgrade script that runs on EVERY
   company database (never an edit to a committed script in `PhoenixRepository/Assets/DB/`); `.Master` = master only.
4. **EF**: lines added to the entity, context or result classes read as the generator would write them; `CompiledModel/`
   is never hand-edited; the developer regenerates both before running (efcore rule).
5. **Tests**: what proves the change? If nothing, name the cases to add (write-tests).
6. **Kit rules**: a package or `.csproj` change is flagged for the team's review; no secrets in code; statuses by `Code`, never by ID.

## 3. Report
- **Verdict** in one line: ready / ready after fixes / not ready.
- **Findings**, most serious first, each: severity (must fix / should fix / note), `file:line`, what goes wrong
  with an example input, and ONE fix. Call it a bug only with an input that gives a wrong result.
- **Risk in plain English**: who notices and how (e.g. "some prices change by 1p on the order screen only").
- **Not checked**: what you could not verify (build, tests, data). Then one offer, e.g. "Shall I write the tests?"
- Before saying "nothing found", recheck 2 and 3.
