# Phoenix kit: start here (developers)

Claude Code in this repo works like a senior Phoenix developer: it knows where things live, recommends one
approach, and lists every place a change reaches (pricing copies, SQL, every company database). It drafts;
a person reviews and merges every change.

## Install or update
1. **Install PowerShell 7 first:** `winget install --id Microsoft.PowerShell -e --source winget`. Check it in a new
   terminal: `pwsh -v` must show 7 or later. Then restart Claude Code. **Without it, the kit blocks every edit and
   command,** because its safety checks can't run.
2. Copy the kit's `.claude/` folder into the root of your Phoenix clone (on an update, replace the old one).
   The kit owner gives you the copy until `.claude/` is committed to the repo.
3. Start `claude` in the clone and accept the trust prompt once (until then the kit's allow list is ignored).
4. Your kit version is the one line in `.claude/VERSION`, for example `kit 1a2b3c4 2026-12-10`.

## Keep it quick and cheap
Claude re-reads the whole session at every step, so a long session makes every question slower and uses up your limit faster.
- **New question, new session:** type `/clear` first. In one trace (31 Dec) the earlier chat and instructions were about 43% of the cost.
- **Turn off connectors you don't need** (`/mcp`): their tool descriptions can be sent with every step.
- **One area at a time:** "trace the stock when an order is partly shipped", then charges, then the invoice and Sage.

## Ask in plain words: the right skill starts by itself
| You type | Skill |
|---|---|
| "I want to add QR codes to Phoenix, help me" (still open) | `scope-change`: up to 3 questions, then a short plan |
| "What breaks if school-band rates allow 7.5%?" | `impact-analysis` |
| "Explain how back-order numbers are made, so I can tell Samuel" | `explain-logic` |
| "Saving a credit return throws a NullReferenceException: <stack trace>" | `error-fix` |
| "Write tests for the discount rule in OrderDetailsBLL" | `write-tests` |
| "Review my branch before I open the PR" | `review` |
| "Write the PR summary for this change" | `logic-summary` |
| "Write the upgrade script to add PreferredCourier to Customers" | `upgrade-script` |
| "Are any of our NuGet packages out of date or vulnerable?" | `compat-check` |
| "pricing.md says the rate is decimal(18,2) but the code says otherwise" | `kit-update` |
"Where is VAT worked out on an order line?" is answered from the notes and code map, no skill needed.

## How a change works
1. Ask for the change in plain words. For anything risky or wide (pricing, VAT, stock, database, shared code), Claude first shows what it will change, every other place the change reaches (pricing copies, SQL, screens, API, companies), the risks, and a better approach or a problem if it sees one, and waits for you. A small, clear fix it just makes.
2. When done it reports what changed, what it checked (build, every pricing copy) and what it couldn't, whether anything else is affected, and anything you should know.
Want to see a plan before any edit? Use plan mode (Shift+Tab). Small fixes outside plan mode are fine; don't live in auto mode (it stops asking).

## A big or tough change: say what you'll judge
For a large or risky change, tell Claude what "right" means to you. In our tests (26 Dec) this one habit gave better
work than any change to Claude's own instructions: with the bar named, Claude covered more of what the change reaches
(both SQL rate functions instead of one) and checked its work against your bar, and it went ahead on a change it
would otherwise have stopped to ask about. Copy this and fill in the brackets:
> [What you want, in a sentence or two.] I'll judge it on: [the details you'll check, e.g. order, invoice and Sage
> totals agreeing to the penny; every pricing copy; every company database; no change for orders on other dispatch
> methods]. You have my go. If a question comes up, make your best call and list it at the end. When you think you're
> done, treat it as a first draft: I'll get a second opinion. At the end, tell me what still feels rough and what you
> couldn't check.

- **Name checkable details**, not "make it good": a figure that must match, a place that must change, something that
  must NOT change.
- **One ticket, one branch, one session.** Type `/clear` before the next ticket, so old context doesn't steer the new one.
- **Second opinion:** start a new session on the same branch, say "review my branch" and paste your original request.
  It checks the change against what you asked for. Bring its findings back to the first session for another pass.
- **Last look:** read what Claude says is rough or unchecked first (screens don't build on WSL; no live database is
  ever checked), then the rest of the diff. A person reviews and merges every PR.

## What Claude won't do here
- Read config or secret files (`appsettings*.json`, `App.config` …), or repeat a password it sees in code.
- Connect to any database: it drafts the SQL or upgrade script for you to run.
- Push to Development, QA, Staging, Production or main, or force-push. It asks before any other push.
- Delete work without asking first (`git reset --hard`, `git clean`, `rm -r` …).
- Change the kit (`.claude/`) or the released scripts in `PhoenixRepository/Assets/DB/`.
- Send code to an outside address. Another web page asks you first.
Work on a feature branch (`feature/<ticket>-<name>`). Open the PR from the template (`.github/pull_request_template.md`).

## Auto mode (Samuel, 10 Dec)
Stay in the default mode until the kit owner says auto mode is allowed. Then:
- **Use auto mode only on your own working branch, never on Development, QA, Staging or main.**
- **If Claude or the kit ever reports that kit files (`.claude/`) changed, stop and check with the kit owner before
  you go on.**
Why: in auto mode a script can still change kit files. The kit reports it when Claude finishes its turn, not
straight after the command; the PR review of any `.claude/` change is the real control.

## When Claude is wrong
Send the kit owner three things: your question, Claude's answer (or a screenshot), and the `.claude/VERSION` line.
If Claude says a note is out of date, say "kit-update" to get the corrected line as a diff, and forward that too.

## Samuel's chat plugin
If the "phoenix" plugin is on your Claude account, this repo turns it off in Claude Code
(`enabledPlugins` in `.claude/settings.json`), so only the kit's instructions apply here.
