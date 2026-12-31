---
name: scope-change
description: Narrows an open request for a new feature or change BEFORE any design. Use when a developer asks for something without saying what it is for, who uses it or what should happen ("add QR codes", "we need notifications", "improve the packing screen", "I want to implement X, help me"). Takes a quick look at the code, asks at most 3 short questions with Phoenix-specific options, then plans only the path chosen. Not for a request whose result is already clear (impact-analysis, or just make the change), a bug (error-fix) or a question about how something works (explain-logic).
---

# scope-change

The developer knows what they want; the code doesn't say it. Get that in one short exchange. **No design, option
table, risk list or effort estimate before they answer.**

## 1. Quick look (one round of searches, then stop)
- One phx-find call on the request's words (up to 5 names or phrases; it brings the kit notes with it), and the area's
  note if there is one. No sql-tracer, no impact-analysis, no tracing callers yet.
- The aim is only to ask good questions: what exists today, and which screens, reports or records it could attach to.

## 2. Ask once, then stop
- The whole message should read in under a minute: aim for 150 words. First one or two lines: what Phoenix has today
  that matters here (one or two `file:line`), and "Say **full analysis** to compare every option first."
- Then **1 to 3 questions in one go**, with the AskUserQuestion tool; no such tool: a numbered list. Most important first:
  1. **Purpose:** what should someone be able to do that they can't today?
  2. **Place:** which screen, document or record, and who uses it?
  3. **What right looks like:** the one thing they will check, or what must never go wrong. It shapes the plan most, so
     leave it out only if the request says it.
- Each question: 2 to 4 options in Phoenix terms, a few words each, your recommended one first with its reason in
  a few words, so "yes to all" is a complete answer. Skip a question the request already answers.
- **Ask only if** the answer changes what gets built AND the code, notes and traps can't answer it. Never ask which pricing
  copies, which companies, which files, or whether a script is needed: work it out. A detail with a usual
  default (the scanner types like a keyboard) isn't a question: put it in the plan as "Default: …".
- Told to go ahead, or to make the calls yourself? Don't ask: choose, list the calls, continue at step 3.

## 3. Plan only the chosen path (aim for 25 short lines, about 300 words)
- Now check what that path reaches (`impact-analysis` for existing behaviour or a critical area).
- Give, in this shape rather than impact-analysis's: what will be built, in 2 or 3 lines; the files; defaults you chose; the risks that change the work (at most 3);
  how it will be checked, starting with what they said "right" looks like. One line each: what and where, not how you
  found it. Rejected options: leave them out. An unrelated bug: one line, the worst one only.
- "Yes to all", "you choose" or "I don't know": use your recommended options and say so. Ask again only if an answer
  opens a new choice that changes the design: one question, once.
- End with one line asking for a "go". Then CLAUDE.md › Making a change applies.

## 4. Full analysis (only when asked)
Compare the options in one table (benefit, size, what it reaches), recommend one, and ask which to plan.
