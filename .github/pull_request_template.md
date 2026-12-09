<!-- For a business-logic change, ask Claude for the `logic-summary` and paste it as one block: its headings run from "What changes" to "Not checked".
     Run `impact-analysis` before the change and paste its key findings under "Impact". Delete hints you have answered. -->

**Jira:** PHX-

## Impact
<!-- From impact-analysis: C# callers up to the screens and API endpoints, SQL objects, tables. -->

## What changes
<!-- For users, in business words, with one before/after example (made-up figures, marked as such). -->

## Where users see it
<!-- Screens where the value is entered, then the screens, reports, exports and API callers that show the effect. -->

## Places changed
- **Pricing copies:** <!-- every copy changed, and every copy NOT changed with why (see .claude/docs/modules/pricing.md). "None" if pricing is untouched. -->
- **SQL objects:** <!-- functions, procs, views, triggers -->
- **EF model regenerated:** yes / no

## Databases
- [ ] No database change
- [ ] Runs on **every company database** (or: master only)
- **Script:** <!-- new script file name; existing scripts are never edited -->
- **Existing data:** <!-- e.g. stored rates, old orders keep their price -->

## Tested
<!-- Exactly what was run and its result. Anything else: "not tested". Never claim a test that was not run. -->
- [ ] Changed projects build with 0 errors
- Tests run and results:

## For reviewers
<!-- At most 3 risks, one line each. -->

## Not checked
<!-- One line. -->

## Rollback
<!-- How to undo it: revert the commit; for a database change, the reverse script or the restore plan. -->

## Checklist
- [ ] Branch is `feature/<ticket>-<name>`, not a protected branch
- [ ] Changes logic described in `.claude/docs/modules/`? Then the note is updated (or a `kit-update` diff is attached)
- [ ] No secrets, connection strings or config values in the diff
- [ ] A person reviews and merges this PR
