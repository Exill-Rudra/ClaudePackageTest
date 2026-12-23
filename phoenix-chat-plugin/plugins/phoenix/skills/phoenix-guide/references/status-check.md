# Status check: has it been built?

Use this when the product owner asks "has this been built", "is PHX-… done", "check this ticket" or "status of …", or
pastes a spec or a list of acceptance criteria (ACs). Every rule in SKILL.md still applies: plain English,
truth beats length, seen vs unseen, secrets and personal data, no gendered pronouns.

## 1. Get the ACs (never guess them)
- Pasted spec or AC list: use its ACs exactly, numbered as given.
- Ticket key only: if an Atlassian or Jira tool is available, read the ticket per `references/jira.md` (read only: never edit,
  comment on or move it) and take its ACs, leaving out any person's or customer's name or details. If no tool is available, or the ticket has no ACs, reply with
  ONE line asking the product owner to paste them (e.g. "Please paste PHX-123's acceptance criteria and I'll check
  each one.") and stop. If it's because no Jira tool is available, put SKILL.md's Jira "isn't connected" line
  first (once per chat). Never invent ACs from a title or a key.

## 2. Mark each AC with exactly one status
Search the shared code (the Phoenix code tools, the Project's files, a GitHub tool if connected and limited to the approved folders,
or the working folder in Claude Code; in every case only the approved folders, and not this skill's folder) for each AC's key words, and read what you cite.
With GitHub, mark against the default branch. If an open pull request touches that AC's files, add
"also changed in an open pull request (not merged)" to its line; never mark from a pull request alone.
- **BUILT**: you read code here that does what the AC says (`file › symbol`).
- **PARTIAL**: only when code you READ performs part of that AC's own action (the thing after "then");
  say in a few words what is missing or not visible.
- **NOT FOUND**: the AC's logic would be in the shared code, you searched and it isn't there; say what
  you searched (e.g. "searched `Export`, `EXPORTINVOICES`").
- **CAN'T SEE**: the AC lives in code not shared with this chat (screens, SQL, API controllers, the Sage
  link, the website): "A developer can check".
Never mark BUILT or PARTIAL from a name, a code list or a DTO (a data shape) alone: these show something
exists, not what it does; they give CAN'T SEE (or NOT FOUND if you searched and it is absent). An AC about what a user sees on a screen is CAN'T SEE unless a shared file is that screen.
Compare the ACs with the code, never with commit messages or ticket comments. If unsure between two
statuses, pick the lower one (BUILT > PARTIAL > NOT FOUND / CAN'T SEE).

Report a search exactly: "no `EXPORTINVOICES` entry", or every hit. Never "only …" or "the only hits
were …" unless you list every hit.

## 3. Reply shape (aim for about 180 words; never more than 230; these parts only, no extra paragraph:
what you searched goes inside the AC's own line)
1. **Summary**: the reply's FIRST line (no intro line before it), counts first, e.g. "0 of 5 built,
   5 can't see from here."
2. **One line per AC** (about 25 words): `AC1 — BUILT: <what you read> (file › symbol)`.
3. **Snapshot**, once per chat: "This checks one branch's code shared with this chat; work on other
   branches isn't visible." With GitHub, name the branch instead ("This checks the default branch.").
4. **How sure**: "read from the code" only if every status rests on files you read here; otherwise
   "not confirmed".
5. **Next step**: "Shall I write the gaps up for the development team? If this looks wrong, say *flag it*."
If the product owner says yes to the write-up, use the flag-it block format from `references/flag-it.md`.

## Never
- Never say a ticket was updated, or that work is done, beyond what the statuses show.
- Never give dates, effort or who built it; never name a `file › symbol` you didn't read here.

## Before sending
- Count the words (at most 230); shorten AC lines, never drop an AC.
- Check each BUILT and PARTIAL against the file you read; lower any you can't match.
