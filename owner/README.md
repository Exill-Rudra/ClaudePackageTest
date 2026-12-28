# Kit owner tools

Tools for whoever maintains the kit. They live only in kit-v0.1: the export to the client repo copies `.claude/`
and the PR template, never `owner/`, so developers and the chat plugin don't see them.

| Path | What it does |
|---|---|
| `kit-inbox.ps1` | The kit-correction inbox: gathers every correction waiting for review into one queue |
| `lessons-to-bench.ps1` | Turns each accepted lesson's test question into a practice-bench question |
| `lib/lessons.ps1` | The parser both use: reads lesson sections and "flag it" blocks |
| `inbox/` | Drop folder for the product owner's flags (git-ignored) |
| `bench/lessons.json` | The generated practice-bench questions (committed) |
| `tests/owner-tools.tests.ps1` | Tests on fake inputs: `pwsh -NoProfile -File owner/tests/owner-tools.tests.ps1` |

## Where corrections come from

Both shapes are written by the kit itself, so they arrive ready to parse:

- **A developer's lesson.** When a developer says an answer was wrong, `kit-update` checks it against the code and
  writes `docs/team/lessons/<date>-<name>.md` in their Phoenix clone. It reaches the kit owner with their pull request.
- **The product owner's flag.** "Flag it" in the Phoenix chat writes a 7-line block (Question, Answer given, What
  looks wrong, Relied on, How sure, Kind, Test question). Save the email or chat copy it arrives in as a `.md` or `.txt`
  file in `owner/inbox/`. A flag says what looks wrong, not what is right, so a developer checks it first.
- **Jira, once approved.** The plugin already offers a ticket labelled `kit-correction` when Jira is connected. Until
  the Jira admin approves the connection, flags travel by email or chat; afterwards, paste each ticket's description
  into a file in `owner/inbox/`. The block is the same, so nothing else changes.

## The weekly loop

1. **See what's waiting:** `pwsh owner/kit-inbox.ps1 -Phoenix <clone> -Branches` (add `-Out <file>` to save it). The
   queue groups items as *ready to accept*, *needs a developer check*, *incomplete* and *already accepted*, and lists
   the same question from several sources once.
2. **Flags:** give each one's ready-made `kit-update` prompt to a developer, who pastes it into Claude Code in a
   Phoenix clone. If the answer was wrong, kit-update writes a lesson, which shows up as *ready* next week.
3. **Lessons:** check the `Right:` line against the code, then `pwsh owner/kit-inbox.ps1 -Phoenix <clone> -Accept <id>`.
   It appends the lesson to `.claude/docs/lessons.md`, marked `(accepted <date>)`, and refuses a flag, an incomplete
   lesson or one already there.
4. **Bench:** `pwsh owner/lessons-to-bench.ps1` rewrites `bench/lessons.json`; `-Check` only says whether it is up
   to date. Run those questions on the next kit version before releasing it.
5. **Release** as usual: changelog line in `.claude/docs/install.md`, kit-check, export. A lesson that keeps coming
   back moves to its permanent home (install.md › Lessons) and is deleted from lessons.md.

## Rules

- **Practice bench only.** Lesson questions never go into `eval/`: that is the formal evaluation set (SOW deliverable
  8, frozen at tag `eval-a-freeze`). `lessons-to-bench.ps1` refuses any output path inside an `eval/` folder.
- **Read-only, except `-Accept`.** The inbox reads files and runs read-only git (`for-each-ref`, `ls-tree`, `show`);
  only `-Accept` writes, and only to `lessons.md`. Review the diff before committing.
- **No secrets or people in lessons.** kit-update and "flag it" already leave them out; if one slips into the inbox,
  delete it there and tell the sender privately. Security problems are never written into a lesson.
