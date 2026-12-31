# Installing the Phoenix Claude Code kit

New here? Start with `.claude/docs/start-developer.md` (one page). This file is the reference for installing, the guards and their limits, and maintaining the kit.

**Kit version:** `.claude/VERSION` (`kit <base commit>+<release> <date>`), bumped with each changelog line below. The kit's source is the `kit-v0.1` repo (ClaudePackageTest); `claude-kit` in the Phoenix repo is refreshed from it only for the pull request to Innovation (`delivery/tools/export-to-claude-kit.sh`).

## Requirements

- **First, PowerShell 7** on every developer PC: every hook and script in the kit runs on it. **Without it, the kit blocks every edit and command.**
  1. Install: `winget install --id Microsoft.PowerShell -e --source winget`
  2. Check in a new terminal: `pwsh -v` must show 7 or later. Then restart Claude Code, so it sees the new PATH.
  - WSL and Linux: install PowerShell 7 so that `pwsh` is on PATH.
  - **IT policy limit:** a Group Policy execution policy overrides the hooks' `-ExecutionPolicy Bypass`; then every hook fails and every action is blocked. IT must allow the kit's scripts.
- **`git` on PATH** (the guards read the branch). **.NET 10 SDK** for builds: if C# changed and `dotnet` is missing, Claude says a build is needed and offers the install (only after you approve).
- **If `pwsh` can't start or a guard fails, every edit, content search and command is blocked** (`"onFailure": "block"`). Fix the cause; don't remove the hooks.
- **Trust the repo folder once** (the first `claude` start asks). Until then Claude Code ignores the kit's allow list, so safe work asks every time; this also affects `claude -p` in an untrusted folder.
- **Session start** gives Claude one line of context (notes and the commit they were checked at, any stale notes, the branch and whether it is protected, a missing .NET SDK) and records a snapshot for the end-of-task check. It never blocks.

**First check on a new PC:** in the clone, start `claude`, ask it to run `git status` and to read `PhoenixWin/Program.cs`: both should work without `guard-error`. To prove the guards fail closed, rename `.claude/hooks/kit-run.ps1` for a moment: both must then be blocked. Put it back.

## What the guards do

Three layers in `.claude/settings.json`, active in every mode. Each block prints `[kit] <rule>: <what to do instead>` and never repeats a command's text, a file's contents or a value. The exact patterns are in the rule table at the top of each guard script, with a test case for each in `.claude/hooks/tests/cases.ps1`.

**1. Permission rules** (Claude Code applies them):
- **Blocked:** reading or changing `appsettings*.json`, `App.config`, `*.pubxml`, `*.pfx`, `*.publishsettings`; evaluation answer keys; editing `.claude/`, `eval/`, the EF `CompiledModel/` and released database scripts; `sqlcmd`, `Invoke-Sqlcmd`, `bcp`, `osql`, `dotnet ef`; package changes; force pushes and pushes to `main`, `Development`, `QA`, `Staging…`, `Production…`; git aliases and config includes; bypass-permissions mode.
- **Asks you first:** `git push`; `dotnet run`; edits to `*.Designer.cs`, `*.resx`, `*.csproj`, `*.props`, `*.targets`, `Directory.Build.rsp`.
- **Runs without asking:** edits inside the repo; `dotnet build`, `dotnet test`, `dotnet list package` (build and test run project code by design, which is why the build files ask); read-only git; `git switch -c`, `git add`, `git commit` on a feature branch; `ls`, `cat`, `head`, `tail`, `wc`, `grep`, `rg`, `iconv`; the kit's scripts (`phx-find.ps1`, `sql-refs.ps1 -Name|-Definition`, `pricing-copies.ps1 [-Check | -Show <name> | -Changed]`, `verify.ps1`, plain arguments only).

**2. Guard hooks before each action** (`guard-paths.ps1` for file tools, `guard-commands.ps1` for shell commands) catch what text rules can't:
- **Secrets:** a shell read of a config file, also through a wildcard, a file list (`xargs cat`, `cat $(…)`) or a split name; a Grep/Glob or recursive search over a folder holding a config file without a code-only filter (`--include='*.cs'`, `-- '*.cs'`); a search for a secret **value** (`Password=`, connection string, `ApiKey=`, private key …) is blocked, a bare field name (`Password`, `ApiKey`, `secret`) **asks**.
- **Databases:** a database tool behind a wrapper; code that opens a connection (`SqlConnection`, `pyodbc` …), inline or in a script Claude runs (the script is read first). Searching for those names runs.
- **Sending code out:** `curl`, `wget`, `Invoke-WebRequest`, `scp`, `ssh`, `nc`, upload code, a push to a URL, `git remote add`/`set-url`. Web pages: `learn.microsoft.com` and `docs.devexpress.com` run; another page **asks**; a URL long enough to carry data is blocked.
- **Pushes worded differently** (`HEAD:main`, `-uf`, `git -C`, `send-pack`, a target in a variable) and settings that could redirect one (`push.default`, `remote.*.push`, `GIT_CONFIG_*`, writes to `.git/config`).
- **Kit and released files:** a shell write into `.claude/`, `eval/` or `PhoenixRepository/Assets/DB/` (a redirect into `/tmp` is fine); an edit to a committed database script (v0.8: a new one Claude created in the session can be corrected until it is committed; any other uncommitted script asks). **Generated EF entity and context files ask** (Claude adds a property exactly as the generator would; the developer regenerates to confirm); `CompiledModel/` is always blocked: a wrong line there can build and still fail at runtime.
- **Protected branches:** any edit, shell write or commit on `main`, `Development`, `QA`, `Staging…`, `Production…` (any case) or a detached HEAD. Make a feature branch.
- **Destructive commands** (`git reset --hard`, `git clean`, `git restore`, `git branch -D`, `rm -r`, `Remove-Item -Recurse` …) and commands the guard can't parse **ask** on a feature branch, saying what would be lost; blocked on a protected branch.
- Every part of a command is checked: after `;` `&&` `|`, inside `$( )`, `bash -c`, `pwsh -Command`, `eval`, and behind wrappers (`env`, `xargs`, `sudo`, `timeout` …). Blocking wins over asking. A quoted commit message or search pattern is text, not a command.

**"Asks" and modes:** an ask needs a person. In auto mode, bypass or a headless run (`claude -p`), every ask is blocked instead.

**3. End-of-task check** (`stop-check.ps1`): if a `.claude/` or `eval/` file changed during the session (compared with the session-start snapshot), Claude is stopped once and lists each file with its undo. It is a report, not a gate, and can't loop.

## What the guards can't stop (known limits)

- **They match text.** A command built at run time, a config name in a variable or a symlink can get through; a script Claude runs is read, but one it calls in turn is not.
- **Existing git aliases or settings** on a PC (`p = push`, `push.default = matching`) can't be seen.
- **`gh` / GitHub API pushes** don't use `git push`. Branch protection is the control.
- **In auto mode an interpreter script can write into `.claude/`**; the end-of-task check reports it, it doesn't undo it.
- **Git history** (`git log -p`, `git show`) can print old config files. Rotate the secrets and remove them from history.
- **Secrets inside `.cs` files** are visible when Claude reads the file; the guard only stops searches aimed at them.
- **A person can approve an ask without reading it**, and a broad "Always allow" click writes `.claude/settings.local.json`, which nothing reports. Prefer "Allow once".
- **The end-of-task check assumes Claude Code is opened at the repo root.**

**The real controls are outside Claude Code:** GitHub branch protection with a required reviewer on `Development` and above, CODEOWNERS on `.claude/` and `eval/`, and no database login on developer machines. The guards are an extra layer, not a replacement.

## Modes

The kit ships `"defaultMode": "default"`; the allow list keeps safe work prompt-free. Claude decides how much to agree first (CLAUDE.md "Making a change"): a risky change gets a plan and waits for you, a small clear one is made and reported. Use plan mode (Shift+Tab) whenever you want a plan before any edit.

**Stay out of auto mode** until GitHub branch protection is on and Evaluation B has passed (decision 32): there a push the guards don't recognise could run without a prompt. When it is allowed: only on your own working branch, never on `Development`, `QA`, `Staging` or `main`; every block still applies, every ask becomes a block, and if Claude reports that `.claude/` changed, stop and check with the kit owner. Don't add broad `Bash` allow rules or rules for paths outside the repo to your own settings.

## Speed

Each shell command starts one PowerShell guard, each file tool one, and the end-of-task check runs once when Claude finishes. Measured on WSL (PowerShell 7, median of 10): about 0.6 s per file-tool guard and 0.85 s per shell-command guard, most of it PowerShell's start-up; session start about 0.9 s once; stop-check about 0.8 s each time Claude finishes. The hooks use .NET calls only, because loading a cmdlet module costs 0.1–0.4 s per call. **Not yet measured on the Windows PC:** run `pwsh -NoProfile -File .claude/hooks/tests/time-hooks.ps1` from the repo root (median and slowest of 10 calls per hook, started exactly as settings.json starts them). If a Read call costs much more than on WSL, Read can leave the path guard's matcher: the deny rules in settings.json cover its config names (incl. `*.pubxml.user`) and the evaluation answer keys; Grep and Glob stay guarded (secret and folder searches). **Fewer checks through a hook `if` filter? Not used (checked 26 Dec):** Claude Code can skip starting a hook when the call does not match an `if` permission rule such as `Bash(git *)`, but the rule can only say when a hook RUNS (no "run unless"), and when Claude Code cannot split a Bash command it runs the hook anyway. Every shell command, edit and search can carry one of the promised risks, so a list of "risky" patterns would miss the reworded forms the guard exists to catch. The saving has to come from a faster start, not from fewer checks: measure on Windows first.

## Maintaining the kit

**How the command guard decides** (`guard-commands.ps1`; `guard-paths.ps1` is the same idea for one path): it reads the hook JSON, cuts the command into parts (`Get-CommandParts`: after `;` `&&` `|`, inside `$( )`, `sh -c '…'`, behind `env`/`xargs`/`sudo` …), blanks commit messages and search patterns (they are text), then runs every rule in `Test-Rules` on the whole command, each nested script and each simple command. The first block wins and exits 2 with `[kit] <rule>: <what to do instead>`; a destructive or unparseable command, or a search for a secret field name, is only noted, then ASKS at the end (a destructive or unparseable one is blocked on a protected branch; every ask is blocked when nobody can be asked); a kit search script is ALLOWED without a prompt; anything else gets no objection and the `settings.json` rules decide. The table at the top of each guard maps every `[kit]` tag to its `# RULE` line.

**A developer reports a block** (`[kit] <rule>: …`), or you change a rule:
1. Reproduce it in a Phoenix clone with the kit, on the same kind of branch: `pwsh -NoProfile -File .claude/hooks/tests/try-guard.ps1 -Command '<the command>'` (file tools: `-Tool Edit -Path …`, `-Tool Grep -Pattern … -Glob …`; `-Mode auto` or `-Headless` to see what a mode does). It prints BLOCK / ASK / ALLOW / NO OBJECTION with the rule; nothing is run.
2. Find the rule by its tag in the table, and decide: a promised risk stays blocked; a false block becomes allowed or an ask (grey areas ask).
3. Add the case to `.claude/hooks/tests/cases.ps1`: the call that must be blocked or asked, and the near miss that must run.
4. Quick loop: `pwsh -NoProfile -File .claude/hooks/tests/run-tests.ps1 -Match <text>`: only the guard cases whose input or expected tag contains the text, e.g. `-Match push` (66 cases, about 1 minute in WSL) or `-Match secret-search` (15 s), against about 13 minutes for the whole suite. `-ShowAll` lists every case.
5. Before committing: the full `kit-check` (release gate below).

**Release gate:** nothing is committed to `kit-v0.1`, exported or released unless `pwsh -NoProfile -File .claude/scripts/kit-check.ps1` passes (from the repo root). It runs the hook suite, every `.claude/scripts/tests/*.tests.ps1`, `pricing-copies.ps1 -Check`, `notes-check.ps1 -Check` and the CLAUDE.md size budget (at most 11,500 characters, about 3,000 tokens); about 13 minutes in WSL from `/mnt/c`, under 7 from a Phoenix clone on the Linux file system (hook suite 324 s instead of 778 s, 23 Dec). Run it in such a clone with the kit's `.claude/` copied in: then `pricing-copies -Check` and `notes-check -Check` have Phoenix code to check, and all 9 steps run in one place. Then bump `.claude/VERSION` and add a changelog line.

**Scripts** (all read-only, never open config files, refuse anything but a plain name; usage and limits in each script's header; tests in `.claude/scripts/tests/`):

| Script | What it does |
|---|---|
| `phx-find.ps1 <name or "phrase"> … [-In <folder>] [-Max <n>]` | Up to 5 names in one call. What the kit notes and rules say about them (best 3 entries, then where the rest are), then one search over every layer: EF, BLL/DAL, screens, API, Sage, tests, designer bindings (flags hidden controls), UTF-16 SQL, log DB, seed rows; lines that SET a value first; lists past lessons that mention the name; ends with what it searched |
| `sql-refs.ps1 -Name <x> …` / `-Definition <x> …` | Up to 5 names in one call. Where a SQL name is defined, altered and used; or an object's full definition with its types |
| `pricing-copies.ps1 [-Check]` | Every line-price copy in C# and SQL, and every additional-charge calculation, versus the tagged lists in `pricing.md` (drift groups; `-Check` exits 1 on C# drift) |
| `pricing-copies.ps1 -Show <name>` / `-Changed` | Each copy's lines touching a value, side by side / which copies the uncommitted change touched or missed |
| `notes-check.ps1 [-Check]` | Every `[inferred from code: file › symbol @ sha]` tag in the notes, rules and lessons: file and symbol still exist; notes whose files changed since |

**Skills** (each starts on a plain request, or `/<name>`): `scope-change` (an open request: a quick look, up to 3 questions, then a plan for the chosen path only), `impact-analysis` (what a change reaches, before changing existing behaviour), `explain-logic` (how it works, in plain English), `error-fix` (reproduce, then smallest root-cause fix), `write-tests` (xUnit, isolated from SQL Server), `review` (a diff or branch, findings ranked), `logic-summary` (PR summary of a logic change), `upgrade-script` (in the plan, then a new script file once approved; never run), `compat-check` (packages and .NET support; a report only, it changes nothing), `kit-update` (a developer's correction, or a request to check or fix a note: checks it against the code, gives the note fix, writes a lesson; drift Claude spots itself gets one line at the end of the answer instead). **Agents:** `sql-tracer` follows one name from C# through EF into the SQL objects and reports the chain, the types and any rounding on it (only for chains of 4 or more SQL objects; shorter ones are read with `sql-refs.ps1 -Definition`); `change-reviewer` checks a finished critical-area change in a fresh context, including the copies, twin screens, API path, triggers and scripts the diff should have touched. Both read-only.

## Lessons (how the kit learns from mistakes)

When a developer says an answer was wrong, `kit-update` checks the correction against the code (a wrong correction is answered with evidence, not recorded), answers again, names the cause (a **fact**, a **place** not looked at, or **reasoning**), checks where else the same slip could happen, and writes one file in `docs/team/lessons/` (a new file there is allowed even on a protected branch; it stays untracked). From then on phx-find lists it whenever a search names something it mentions, and notes-check verifies its tag, in every session on that PC. Commit it with the developer's pull request to share it. Weekly, the kit owner:
1. moves each accepted lesson into `.claude/docs/lessons.md` (notes-check verifies its tag);
2. adds its test question to the bench, so a version that brings the mistake back is caught;
3. promotes a lesson that recurs to its permanent home and deletes it: a **fact** to the area note, a **place** to phx-find, **reasoning** to one CLAUDE.md line (within its size budget).

Lessons are advice for next time, never rules: they don't replace reading the code.

## Changelog

Newest first; details in the commit messages.
- **v0.8.0-test8 (for colleagues to try, not released):** asks first, searches less often, and the notes arrive with the search.
  - **PowerShell 7 only:** the hooks start with `pwsh`; support for Windows PowerShell 5.1 is gone, with the install offer (`ps7-offer.ps1`), the fallbacks and the 5.1 test mode. No guard rule changed.
  - test8: the command guard no longer blocks a read-only `awk` for a comparison such as `NR>=10` (it took the `>` for writing a file). A real write, or a program that can run a command, is still blocked.
  - test7: `pricing-copies.ps1 -Changed` and `verify.ps1` no longer FAIL a charge fix for the calculations that already have the added lines; they are listed as "CHARGES ALREADY LIKE THIS". Line-price copies are judged as before.
  - test6 (from a VM test: "trace a partly shipped order", 8.4M tokens): a question over several areas is answered area by area, and the end only ranks; at most 5 risks, bugs apart from possible ones. The handbook's skills list is shorter (Claude Code loads the descriptions itself).
  - test6: helpers (`sql-tracer` or any other) get the exact objects and what is already read, and report in under 400 words. `phx-find` keeps its result under 28,000 characters and says when it was cut short. `start-developer.md` starts with new question = new session, connectors off, one area at a time.
  - test6 measured once on Sonnet 5.6 high, in a new session without connectors or the new notes: 4.9M tokens, $1.49, 6 min, no helper (VM: 8.4M, about $2.50, 5 min). It missed some risks the VM run found (carriage on merged shipments, carriage VAT code, cancelling).
  - test6: 12 stock, back-order, invoice and carriage findings added to the notes, each checked in the code (`stock.md`, `orders.md`, `invoices.md`).
  - test5 (from a VM test: "back order with a charge, order total too low"): `pricing-copies.ps1` also covers the 14 additional-charge calculations, one row per calculation (two methods hold two); `-Changed` and `verify.ps1` judge them apart from line prices.
  - test5: `pricing-copies.ps1 -Show` and `-Changed` run without a prompt inside a longer command too (`… | head`), like the other read-only scripts. In a bench run that prompt stopped Claude comparing the copies.
  - test5: `error-fix` looks for a missing reset, guard or rounding in all the code that should have it, before it says how many files. Findings come after the first search, then whenever one shapes the answer; the answer isn't repeated before the question.
  - test5: three bugs added to the notes, one rule corrected: a converted back order leaves its charges out of the totals; two per-unit charges add up twice in 6 of the 14 calculations; refresh doesn't round charge VAT (`orders.md`, `pricing.md`).
  - test4: Claude may question the notes, traps and checks (never the hard rules), compares sources that can disagree, and puts a doubt that affects the work at the top.
  - test4: says that the repo's SQL (March 2026) is older than live: 35 procedures and functions and 18 non-audit triggers in the EF model aren't in it. Audit dates and names corrected (`TRG_<Table>_Log_Audit` on six tables); companies can differ.
  - test3: audit triggers corrected. Most tables use `TRG_<Table>_Audit` since 28 Oct (EF model; SQL not in the repo). The kit no longer asks for the old `_Log` pair, and `verify.ps1` fails a script that brings it back.
  - test2: Claude shares findings while it looks, and doesn't sum a plan up again before its question.
  - Clearer instructions: contradictions between the handbook, rules and skills removed; `impact-analysis` prints only what changes the work; `explain-logic` limits are targets. A new column goes into the year tables a list reads. phx-find shows which notes the team hasn't confirmed.
  - `scope-change` skill: an open request gets a quick look, up to 3 questions, then a plan for the chosen path only. A critical area gets a plan and waits for a "go" whatever the size of the change. `impact-analysis` prints affected rows only.
  - `phx-find` and `sql-refs` take up to 5 names in one call. `phx-find` starts with what the kit notes and rules say about them (`lib/notes.ps1`): the best 3 entries, known quirks first, then where the rest are. Both share one SQL scan (`lib/sql.ps1`) that starts from the matches.
  - Fixed: without `-In`, phx-find passed git the letters of `*.cs`, one of them `.`, so git searched every tracked file, config files included. Those hits were always dropped before printing, but it was slow and the "searched: n .cs files" count was wrong (1,683 instead of 1,132).
  - Measured on a Linux-disk clone (WSL): one phx-find 2.7 → 1.5 s; three names 8.1 → 2.0 s; `sql-refs -Definition` 1.7 → 1.0 s; `pricing-copies` 8.8 → 3.1 s (it opens only files that name pricing). Same output as v0.7.9 on 20 names and 11 sql-refs and pricing-copies calls. Windows not measured.
  - `verify.ps1` checks the audit trigger when a column is added; the report starts with a one-line receipt.
  - Guards: the kit's own searches are decided first (the other checks still run when an argument names something they look for). Two false blocks gone: a search of named `.cs` files when one of the names doesn't exist, and a correction to a database script Claude created in the same session. A committed script stays blocked.
- **v0.7.9 (27 Dec):** notes: additional charges and carriage. `orders.md` rules 6–7: the `Charges` catalogue vs carriage (two separate mechanisms, and which one a new fee belongs in), and charges copied to back orders and again to the order made from one; quirk: a flat charge on a split order can be invoiced twice. `invoices.md` rule 9: how charges are copied and recalculated on the invoice and sent to Sage (one line per `QB` VAT group, one per `FR` charge; carriage in the header); quirk: Sage charge VAT ignores the VAT status. Found by the 26 Dec bench: no run used the catalogue. notes-check: 220 tags, 0 missing.
- **v0.7.8 (27 Dec):** developer guide: "A big or tough change: say what you'll judge", a request template that names the bar, asks Claude to make and list its own calls, and to say what is rough and unchecked; plus the second-opinion and last-look steps. Benched 26 Dec (20 runs, blind grading): the template improved results with either kit (both SQL rate functions fixed instead of one; a change done instead of stalled), while the same steps written into CLAUDE.md did not (graders preferred the old handbook 5 of 8), so the handbook is unchanged. The `review` skill checks the change against the developer's original request when it is given (not benched; it is what the second-opinion step uses).
- **v0.7.7 (26 Dec):** faster command guard, same decisions: it keeps the session's folder in a variable instead of setting PowerShell's location, a call that is slow on a WSL `/mnt/c` path (16 ms on a Linux path; Windows not yet measured). Measured on WSL `/mnt/c`, median of 11: `git status` 1.24 → 0.95 s, `sed -n` 1.42 → 1.09 s, about 0.3 s less per shell command; file-tool guards unchanged. The folder check for secret files now gives git an absolute path. No rule, block or Claude-facing text changed; the full hook suite passes.
- **v0.7.6 (26 Dec):** guard maintenance, so a second person can change the guards and fix a false block: `try-guard.ps1` shows what the guards would do with one call (BLOCK / ASK / ALLOW / NO OBJECTION and the rule); `run-tests.ps1 -Match <text>` runs only one rule's cases (about 1 minute instead of 13; a guards-only mode measured 645 s of 778 and was dropped); Maintaining explains how the command guard decides and the steps for a reported block. No rule, block or Claude-facing text changed.
- **v0.7.5 (23 Dec):** PowerShell 7 is a stated requirement on Windows: the offer names phx-find, and after a "no" every session tells Claude which scripts can't run, the fallback searches, and to say which checks it skipped (start-developer step 4, Requirements). Post-demo backlog 3–5: kit-update runs on a developer's correction or a request; drift Claude spots itself is one line at the end of the answer. The critical-area list lives only in CLAUDE.md (change-reviewer and error-fix point to it; custom agents load CLAUDE.md, per the Claude Code docs). sql-tracer only for chains of 4+ SQL objects. Not yet benched.
- **v0.7.4 (17 Dec):** Read leaves the path guard too (speed; about 0.65 s per Read on Windows). The deny rules cover secret names in the project and anywhere on disk. Pending: a Windows check that they ignore case. Notes: Sage reads "service internals not traced" instead of "out of scope" (its figures are critical, trap 8); internal labels removed.
- **v0.7.3 (17 Dec):** speed and Windows cover. Glob leaves the path guard (it returns names only). Every `Bash(...)` deny and ask rule has a `PowerShell(...)` twin, so the settings layer also covers the PowerShell tool. `Web.config` denied to Read and Edit; secret names also denied to Read anywhere on disk (`Read(//**/…)`). Read stays guarded until deny rules are shown to ignore case on Windows. Hook test for a new lesson file on a protected branch matches the v0.6 rule (allowed); an Edit there stays blocked.
- **v0.7.2 (17 Dec):** handbook clean-up, no rule removed: each rule stated once (never invent, report and done, searching), and answers aim for about 25 lines with more on offer. First accepted lesson in `lessons.md`. Read stays guarded (VM timing: about 0.65 s per call) until deny rules are shown to ignore case on Windows.
- **v0.7.1 (16 Dec):** from test 4. Trap 8 corrected: Sage item lines use the stored `*SAGE` columns; only finish and charge lines are rebuilt in SQL (the fact now lives, tagged, in `invoices.md` rule 8). New tagged facts: API orders carry no additional charges, the `GB`/`QB` seed mismatch, the ticket-1090 history of return finishes (`pricing.md`), unknown API dispatch codes ignored (`api.md`). phx-find accepts a quoted term. impact-analysis names the business decisions a rule change raises.
- **v0.7 (16 Dec):** Claude can check its own work. `verify.ps1` builds what the machine can build (Windows: the whole solution; WSL: the API and the projects under it), checks every pricing copy changed alike, and flags script and EF steps; it runs on Windows PowerShell 5.1 too. The `change-reviewer` agent checks a finished critical-area change in a fresh context, including what the diff should have touched. Session start says what changed on the base branch since this branch started. Lessons are checked by notes-check and can be written on any branch. Guard: a leading `cd <folder> &&` is followed; `*.pubxml.user` deny rules; `time-hooks.ps1` for measuring hook cost on Windows.
- **v0.6 (16 Dec):** senior developer, not process. Depth follows the area: critical areas (pricing, SQL rates, stock, status, schema/EF, Sage, permissions) get an impact check and a plan with an effort line; other code is just done. A "go" is honoured on a feature branch; Claude stops only for something the developer likely doesn't know, or work that can't be undone. Short answer first; a wrong figure gets the top 3 causes and one `SELECT`. Git history is checked before hidden or commented-out code is called a bug. Trap 8: the Sage export recalculates VAT in SQL. Guard: the search message says to name files directly instead of through a variable.
- **v0.5 (15 Dec):** Claude matches the process to the change: risky changes get a proposed plan and wait for approval, small clear ones are made and reported; every change ends with a report. No forced plan mode. Generated EF entity/context files ask (the team to be informed); `CompiledModel/` stays blocked. Upgrade scripts: in the plan, then a new file once approved. `pricing-copies -Changed`. A bare `ApiKey` search asks.
- **v0.4 (15 Dec):** `pricing-copies -Show`; `permissions.md` note; the lesson loop (`kit-update` corrections, phx-find lists lessons). kit-v0.1 is the source of truth.
- **v0.3 (14 Dec):** every claim labelled with its evidence or as unchecked; phx-find `-In` can't produce a false "not found"; "look past the checklist"; one rule in one place, look-ups instead of hard-coded lists. Guard: closed an auto-allow bypass through the script path; fixed a false block on quoted search patterns.
- **v0.2 (14 Dec):** correctness first: phx-find, notes-check, kit-check; per-command outcome check retired (speed).

## Later

- A `/ticket` flow chaining the skills (branch → plan → change → checks → review → PR text), after the single skills are proven on real work.
- Pricing characterisation tests (needs the team's approval), hook timing on the Windows PC, team memory in `docs/team/` (needs the team's go).
- Notes for Sage, reports and products: one per commit, each through notes-check.
- Real CI for the kit; `kit-check.ps1` is the local stand-in.
