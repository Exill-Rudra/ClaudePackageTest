---
name: kit-update
description: Proposes a correction to the Phoenix kit's notes (.claude/docs/modules, code-map.md, glossary.md, .claude/rules). Use whenever, while answering ANY question, you find that a note says something the code contradicts (a type, rule, file or name), or a Phoenix fact is missing from the notes. Also use when asked: "the note says X but the code does Y", "is pricing.md still right about…", "that note is out of date", "the notes are wrong about…", "update the notes" or "kit-update". It writes nothing: it gives the corrected line(s) as a diff in the reply, with a new verified-at, for Ketan to confirm.
---

# kit-update

**The code wins.** A note is a summary checked at one commit; when they differ, answer from the code and say
the note is wrong. **Never edit `.claude/`** (the guards block it): the proposal goes in the reply.

## 1. Prove the difference
- Quote the note line (`file:line`) and the code that contradicts it (`file:line` or `sql-refs.ps1 -Definition
  <name>`), read this session. Check one level further (the caller, the SQL type) before calling the note wrong.
- Not proven either way: say so; propose nothing, or an `[assumption: confirm with Ketan]` tag.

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
- **Who confirms: Ketan** (or the developer who owns the area). Until team memory exists, Ketan applies it
  to the kit's source, not to a PC's `.claude/` copy.
- End the proposal with `kit version: <the line in .claude/VERSION>` (or `kit version: unknown`).
- Then go back to the user's question, answered from the code.
