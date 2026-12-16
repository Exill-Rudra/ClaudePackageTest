---
name: kit-update
description: Learns from a mistake: proposes a correction to the Phoenix kit's notes (.claude/docs/modules, code-map.md, glossary.md, .claude/rules). Use whenever, while answering ANY question, you find that a note says something the code contradicts (a type, rule, file or name), or a Phoenix fact is missing from the notes. Also use when asked: "the note says X but the code does Y", "is pricing.md still right about…", "that note is out of date", "the notes are wrong about…", "update the notes" or "kit-update". It changes no kit file; it may write one lesson file in docs/team/lessons/. It gives the corrected note line(s) as a diff in the reply, with a new verified-at, reviewed in the pull request. Also use when a developer says an answer was wrong or missed something ("that's wrong", "you missed…", "no, it's actually…"): it checks the correction against the code and records the lesson.
---

# kit-update

**The code wins.** A note is a summary checked at one commit; when they differ, answer from the code and say
the note is wrong. **Never edit `.claude/`** (the guards block it): the proposal goes in the reply.

## 0. A developer says you were wrong
1. **Check the correction against the code first** (the same proof as step 1). The developer can be wrong too: if the
   code disagrees with them, show the evidence and stop there.
2. **Answer again, correctly**, with the evidence.
3. **Find why it happened** (one line): a **fact** a note had wrong or missing; a **place** you didn't look (designer
   bindings, seeds, the API path, another copy); or **reasoning** (a near-copy cited, a risk called a bug, a count
   that didn't add up). Then ask: where else could the same slip happen? Check those places now, in this session.
4. **Record the lesson** in `docs/team/lessons/<yyyy-mm-dd>-<short-name>.md` (an ordinary file in the developer's
   repo; say you wrote it; a new file there is allowed on any branch, even a protected one), in this shape:
   ```markdown
   ## <the lesson in one line, as advice: "A saved field can be bound only in the designer file">
   Kind: fact | place | reasoning. Asked: "<the question>". Wrong: <the claim>. Right: <the fact>.
   Next time: <what to check in this kind of question, so similar mistakes are caught too>.
   [inferred from code: <File.cs › MethodOrName>[, <Name>] @ <sha>]   (names that occur in the file, no line numbers)
   Test question: <a question that would catch this mistake again>. A right answer mentions: <the key facts>.
   ```
   For a **fact**, also give the note fix (steps 1–3 below). Lessons are advice for next time, not rules: they never
   replace reading the code. Never record a security problem in a lesson file or a note: tell the developer in this
   session only.

## 1. Prove the difference
- Quote the note line (`file:line`) and the code that contradicts it (`file:line` or `sql-refs.ps1 -Definition
  <name>`), read this session. Check one level further (the caller, the SQL type) before calling the note wrong.
- Not proven either way: say so; propose nothing, or an `[assumption: confirm with the team]` tag.

## 2. Propose (one note per proposal)
- The smallest change: the wrong line(s) only, as a unified diff in the reply:
  ```diff
  --- .claude/docs/modules/<note>.md  (line N)
  -<old line>
  +<new line>
  ```
- Keep the note's style: the same tag form (`[inferred from code: file › symbol @ <sha>]`, `[assumption: …]`),
  the short commit from `git rev-parse --short HEAD`.
- **A new verified-at on every changed line**: the tag's commit becomes today's (`@ <sha>`), or the line ends
  `(verified-at <sha>, <date>)`. Change the header `verified-at:` only after re-checking the whole note; else say
  "rest of the note not re-checked".
- Another note repeats the same fact (CLAUDE.md, another module)? List it as a separate proposal.

## 3. Hand over
- **Who confirms:** the developer, and the correction is reviewed in the pull request. The kit owner applies an
  accepted one to the kit's source, not to a PC's `.claude/` copy.
- End the proposal with `kit version: <the line in .claude/VERSION>` (or `kit version: unknown`).
- Then go back to the user's question, answered from the code.
- Lesson files travel with the developer's pull request (or are sent to the kit owner). Each week the kit owner
  moves accepted ones to `.claude/docs/lessons.md`, where phx-find shows them to every developer (install.md › Lessons).
