---
name: logic-summary
description: Writes the plain-English pull request summary for a change to Phoenix business logic (pricing, rates, discounts, school bands, VAT, stock, order or invoice status, exports, SQL functions or procedures). It says what changes for users, where they see it, every pricing copy, SQL object and company database affected, and what was tested. Use when asked to write a pull request (PR) summary or description, a change summary or a release note for such a change, including a planned change with no diff yet, or when a logic change is done.
---

# logic-summary

Read-only: write the summary in the reply, ready to paste into `.github/pull_request_template.md` (if the repo has it;
its headings match §2). Never commit, push or open the PR.

## 1. Gather
- **The diff**: `git diff <base>...HEAD --stat`, then the changed hunks (`-- '*.cs'` and any new SQL file). Base
  is the PR's target branch; if not given, the branch it was cut from (`git merge-base`); say which.
- **No diff** (only a description): still write it. Open with "Written from the description; no diff read.",
  base Places changed on the notes, and mark every Tested line "not tested". Don't refuse or only ask.
- The note for the area (`.claude/docs/modules/<area>.md`). Near pricing: run
  `pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1` and check each copy against the diff.

## 2. The summary (this order, these headings; about 250 words)
- **What changes**: 1–3 sentences for users in business words, with one before/after example (made-up figures,
  marked as such).
- **Where users see it**: the screens where the value is entered or edited (e.g. the price band and customer
  discount screens for a rate), then the screens, reports, exports and API callers that show its effect.
- **Places changed**: every pricing copy changed, and every copy NOT changed with why (e.g. the total/VAT-only
  copies keep the line's price); SQL objects; EF regeneration yes/no.
- **Databases**: "runs on every company database" (or master only, or none), the new script, run through the
  team's own process; what happens to existing data (stored rates, old orders keep their price).
- **Tested**: exactly what was run and its result. Anything else: "not tested". There is no working test suite
  yet: say what was checked instead (build, a worked example by hand). Never claim a test you did not run.
- **For reviewers**: at most 3 risks, one line each.
- **Not checked**: one line.

## 3. Rules
- Name every copy from `pricing.md` by screen or class; never "and other places".
- What changes and Where users see it are plain English; `file › symbol` only from Places changed on.
- A copy changed in the diff but missing from `pricing.md`, or the reverse: list it as note drift and offer the
  note text.
- No kit chatter and no report footer after the summary.
