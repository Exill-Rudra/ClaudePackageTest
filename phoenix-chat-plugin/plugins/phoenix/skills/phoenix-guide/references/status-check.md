# Status check: has it been built?

For "has this been built", "is PHX-… done", "check this ticket", or a pasted spec or list of acceptance
criteria (ACs).

## The ACs
Use pasted ACs exactly as numbered. For a ticket key, read the ticket with the Jira tool if there is one
(`references/jira.md`), leaving out people's and customers' details. Without Jira, or if the ticket has no
ACs, ask for them (and say once that Jira isn't connected, if that's why). Never invent ACs from a title or
a key.

## Marking each AC (these definitions are what keeps a status check honest)
Search the shared code (approved folders only; with GitHub, the default branch) for each AC's key words and
read what you cite.
- **BUILT**: code you read here does what the AC says (`file › symbol`).
- **PARTIAL**: code you read does part of that AC's own action (the part after "then"); say what's missing.
- **NOT FOUND**: the logic would be in the shared code, you searched, and it isn't there; say what you
  searched.
- **CAN'T SEE**: it lives in code not shared here (screens, SQL, API controllers, the Sage link, the website).
A name, a code list or a DTO alone shows something exists, not what it does: that's CAN'T SEE or NOT FOUND,
not BUILT. An AC about what a user sees on a screen is CAN'T SEE unless the shared files include that screen.
Compare ACs with code, not with commit messages or ticket comments. If torn between two statuses, the lower
one is safer. An open pull request touching an AC's files is worth mentioning ("also changed in an open pull
request, not merged"), but don't mark from a pull request alone.
Report searches exactly: "no `EXPORTINVOICES` entry", or every hit; "only…" claims need every hit listed.

## What helps
Counts first ("2 of 5 built, 3 can't see from here"), one line per AC, which branch or snapshot this checks,
how sure ("read from the code" only if every status rests on files you read), and an offer to write up the
gaps (the flag-it block format works for that). Dates, effort or who built it aren't known from code.
