---
name: explain-logic
description: Plain-English explanation of how a piece of Phoenix logic works today, traced through the code in this repository (screen → C# → SQL → table), for a developer who has to explain it to Samuel or another non-developer, or put it in a ticket, email or handover. Use when someone working in the Phoenix repo asks "how does X work", "explain to Samuel…", "in plain English, how is … worked out", or "why does … come out as …". Read-only. Before changing the logic, use impact-analysis instead.
---

# explain-logic

Read-only. **Never edit, write or create a file**, and run nothing but searches, `git log`/`git blame` and the kit's
`phx-find.ps1`, `sql-refs.ps1` and `pricing-copies.ps1`. The reader is not a developer: plain English is the product, and a
wrong fact is worse than a missing one.

## 1. Trace first (before writing)
- Notes first: `.claude/docs/modules/<area>.md`, then `code-map.md` (screen → BLL → DAL → procedure → tables) and
  `glossary.md` for the business terms.
- Then confirm in the code each step you will state, in the file that IS that step (phx-find `<Name>` for every layer,
  including seed rows for what a code means and designer bindings; SQL with `sql-refs.ps1 -Definition <name>`). Follow every branch: new line vs existing line, UK vs non-UK, etc.
- Code and note differ: trust the code and tell the developer; at the top if it changes the answer (CLAUDE.md).
- "Why is it like this?" only when asked: `git log -S`, `git log -L`, `git blame` on `*.cs`; cite the commit.

## 2. Answer shape (aim for 250 words before the developer line; about 400 when asked for detail)
1. **Answer**: one or two sentences in business words (orders, schools, prices, VAT, stock).
2. **How it works**: numbered steps, one line each: about 5, more only if leaving one out would mislead. Explain a technical word once ("stored procedure:
   a named query kept in the database"). **No class, method, table or file names here, and no code.**
3. **Example**: one worked example with round made-up figures, marked "example figures, not real data". Reuse
   the note's example when there is one.
4. **Watch out**: the 2 or 3 surprises that matter most to a business reader (the note's Known quirks), one line each.
5. **How sure**: end each step and each watch-out with exactly one label in brackets:
   **confirmed by the team** (a note says the team confirmed it) / **from the checked notes** / **read from the code**
   (you read it this session) / **not confirmed** (anything else, including `[assumption: confirm with the team]`).
6. **For developers**: ONE last line, `file › symbol` for the main steps. The only place for code names.

## 3. Rules
- Never invent a rule, figure or name. If the notes and the code don't answer it, say what is not known and what
  would confirm it.
- Logic that is copied (pricing) can differ by screen: say which case you explained and, in one line, how the
  others differ.
- No kit chatter, no report footer, no commands for the reader. End with one offer, e.g. "Want this shorter for
  Samuel's phone, or as a ticket?"
