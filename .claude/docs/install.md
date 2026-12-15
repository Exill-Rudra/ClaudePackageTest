# Installing the Phoenix Claude Code kit

New here? Start with `.claude/docs/start-developer.md` (one page). This file is the full reference.

**Kit version:** `.claude/VERSION` holds one line, `kit <claude-kit commit> <date>`. It is written when the kit is copied out of the claude-kit branch, so it names that branch's commit, not its own.

## Requirements

- **Windows: nothing to install.** The guard hooks run on Windows PowerShell 5.1 (`powershell.exe`), which is part of every Windows 10 and 11 PC. Each hook in `settings.json` is `"command": "powershell"` with `-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "try { & <project>/.claude/hooks/kit-run.ps1 <hook>; exit $LASTEXITCODE } catch { ...; exit 2 }"` in `"args"`: no shell, so Git Bash doesn't matter. The project folder comes from the `CLAUDE_PROJECT_DIR` variable Claude Code sets for hooks. `kit-run.ps1` runs the hook in the same PowerShell process, on 5.1 or 7 alike.
  - Why `-Command` and not `-File`: Windows PowerShell 5.1 exits with code 0 when the `-File` script is missing, and Claude Code reads 0 as "no objection". With the `try`/`catch`, a missing launcher exits 2 and the action is blocked.
  - `-ExecutionPolicy Bypass` is required: the Windows default refuses to run scripts ("running scripts is disabled on this system").
  - **IT policy limit:** a Group Policy execution policy (MachinePolicy or UserPolicy) overrides `-ExecutionPolicy Bypass`. On such a PC every hook fails to start, so every action is blocked. IT must allow the kit's scripts; there is no workaround inside the kit.
- **PowerShell 7 is optional on Windows.** The guards don't need it, and they keep running on 5.1 even when 7 is installed (handing over to 7 would cost a second PowerShell start, 0.6 to 1.0 s per call on the Windows VM). The kit's analysis scripts (`pricing-copies.ps1`, `sql-refs.ps1`) do need PowerShell 7: they are allowed as `pwsh -NoProfile -File ...`. At the start of a session without `pwsh`, Claude offers the install once (`winget install --id Microsoft.PowerShell -e --source winget`, only on a yes). If you say no, Claude records it in `%LOCALAPPDATA%\claude-kit\ps7-declined` (outside the repo) and doesn't ask again; delete that file to get the offer back.
- **WSL and Linux: PowerShell 7 plus a one-time link**, so that `powershell` starts `pwsh`: `sudo ln -s "$(command -v pwsh)" /usr/local/bin/powershell`. Check with `powershell -v` (7.x). The launcher runs the hook in that same process: no second start, no loop. Cloud sessions get the same link from the environment's setup script. The PowerShell 7 offer is Windows-only.
  - If `pwsh` is installed as a snap, `/snap/bin` is often missing from PATH in zsh: link `/snap/bin/pwsh` instead.
- **If `powershell` can't start, or a guard fails, Claude is blocked from reading files, editing files and running commands.** Every guard hook has `"onFailure": "block"`: a hook that can't start, or exits with any code other than 0 or 2, blocks the action. The guards' own errors, and the launcher's (for example a missing hook script), say "guard-error". Fix the cause; do not remove the hooks.
- `git` on PATH (the guards read the current branch).
- **Session start:** a hook gives Claude one line of project context, `Phoenix kit: notes orders, pricing, stock (verified at <sha>; …); branch <name> (protected: yes|no).`, plus `.NET SDK not found` only when it is missing (the PowerShell version is named only in the PowerShell 7 offer). It also records a snapshot of the kit folders for the end-of-task check (below). It never blocks a session and prints nothing if it fails.
- **.NET 10 SDK for builds.** If C# or project files changed during the session and `dotnet` is not found, the end-of-task check asks Claude to explain that a build is needed to prove the change compiles and to offer `winget install --id Microsoft.DotNet.SDK.10 -e --source winget` (Windows; only after you approve), then build.
- **Trust the repo folder once.** On the first `claude` start in the clone, accept the workspace-trust prompt. Until a folder is trusted, Claude Code ignores the kit's allow list, so safe work asks every time. Blocks and asks still apply.
  - This also affects headless runs (`claude -p`) in a folder nobody has trusted, such as an evaluation snapshot: Claude Code logs "Ignoring … permissions.allow entries … this workspace has not been trusted".

**First check on a new PC:** in the clone, start `claude`. It should mention nothing unless it matters (on Windows without PowerShell 7 it first offers the install). Ask it to run `git status`, then to read `PhoenixWin/Program.cs`: both should work without a "guard-error". To prove the guards fail closed, rename `.claude/hooks/kit-run.ps1` for a moment and repeat: both must be blocked. Put it back afterwards.

## What the guards do

The kit has three guard layers and an end-of-task check in `.claude/settings.json`. All of them work in the shipped mode and in auto mode.

1. **Permission rules.** Claude Code applies these itself.
   - **Blocked:**
     - reading or changing `appsettings*.json`, `App.config`, `*.pubxml`, `*.pfx` and `*.publishsettings`;
     - reading evaluation answer keys and hidden tests;
     - editing `.claude/`, `eval/`, the EF Core compiled model and the released database scripts;
     - `sqlcmd`, `Invoke-Sqlcmd`, `bcp`, `osql` and `dotnet ef`;
     - adding, removing or updating packages;
     - force pushes, and pushes to `main`, `Development`, `QA`, `Staging`, `Staging/…`, `Production` and `Production/…`;
     - defining git aliases or config includes (`git -c alias.…`, `git config … alias.…`);
     - bypass-permissions mode.
   - **Asks you first:**
     - `git push` (until GitHub branch protection is on);
     - `dotnet run`;
     - edits to `*.Designer.cs`, `*.resx`, `*.csproj`, `*.props`, `*.targets` (such as `Directory.Build.targets`) and `Directory.Build.rsp`.
   - **Runs without asking:**
     - edits inside the repo;
     - `dotnet build`, `dotnet test` and `dotnet list package`. **`dotnet build` and `dotnet test` run project code by design**: build targets, source generators and the tests themselves. The kit does not try to filter their options (a `-p:` property, a logger). That is why edits to the files that define the build (`*.csproj`, `*.props`, `*.targets`, `Directory.Build.rsp`) ask you first;
     - read-only git;
     - `git switch -c` / `git checkout -b`, `git add`, and `git commit` on a feature branch;
     - `ls`, `cat`, `head`, `tail`, `wc`, `grep`, `rg` and `iconv`.
2. **Guard hooks before each action** (`.claude/hooks/guard-paths.ps1` for file tools, `guard-commands.ps1` for shell commands). They catch what the rules can't:
   - a shell read of a config file (`cat`, `Get-Content`, `type` …), also when the name is split by quotes or escapes (`cat app""settings.json`);
   - a read through a wildcard or a file list that could include a config file:
     - a wildcard: `head *.json`, `cat PhoenixWin/*`, `Get-Content *.config`;
     - a list the reader can't see: `xargs cat`, `find … -exec cat`, `cat $(…)`, `cat "$f"` in a loop, `Get-ChildItem | Get-Content`;
     - such a list is fine when it is limited to code: `find . -name '*.cs' -exec cat {} \;`, `git ls-files '*.cs' | xargs wc -l`;
   - a Grep or Glob over a folder (not one file) that holds a config or secret file (tracked, untracked or git-ignored, such as a copy in `bin/`) and has no code-only filter. A filter is code-only when no config file could match it: a glob such as `*.cs`, or a type such as `cs`. `*`, `**`, `*.json` and `*.config` count as no filter. Any Grep or Glob into `eval/` is blocked. (Claude Code itself applies `Read` deny rules to Grep and Glob only on a best-effort basis, per its permissions page, so the kit checks this too. Glob is in the guard's matcher for this reason.);
   - a search that could print a config file, unless it is limited to code or excludes the config files. *(K4h)* A search over named folders that hold no config file (tracked, untracked or ignored), such as `PhoenixWin/Views`, `PhoenixRepository/BLL` or `Phoenix.EFCore`, runs:
     - which searches: `grep -r`, `rg`, `git grep`, `findstr /s`, `Select-String` over a recursive listing, a search fed by `find`/`xargs`, and a wildcard path such as `grep x PhoenixWin/*`;
     - how to limit it to code: `--include='*.cs'`, `rg -g '*.cs'`, `git grep … -- '*.cs'`;
     - how to exclude the config files instead: `appsettings*.json`, `App.config`, `*.pubxml`, `*.pfx` and `*.publishsettings`, using `--exclude=…`, `-g '!…'` or `':!…'`;
     - a search of one named file (`grep x src/a.cs`) runs as normal;
   - a database tool behind a wrapper (`bash -c`, `env`, `xargs` …);
   - *(K4f)* code that opens a database connection (`SqlConnection`, `SqlClient`, `pyodbc`, `sqlalchemy` …), inline (`pwsh -c`, `python -c`, `node -e`) or in a script file Claude runs (`pwsh -File x.ps1`, `python x.py`, `./x.sh`): the guard reads the script before it runs. A search for those names (`git grep -n SqlConnection -- '*.cs'`) still runs;
   - *(K4f)* anything that sends data to another computer: `curl`, `wget`, `Invoke-WebRequest`/`Invoke-RestMethod`, `scp`, `sftp`, `ssh`, `rsync`, `nc`, code that uploads (`WebClient`, `HttpClient`, `requests`, `fetch(`), a push to a URL instead of a named remote, `git remote add`/`set-url`, and the same inside a script Claude runs;
   - *(K4g)* a web fetch: `learn.microsoft.com` and `docs.devexpress.com` run; any other page **asks you first** (check the full URL), in default, acceptEdits and plan mode. Blocked: a URL long enough to carry code out (over 300 characters, or a part of 64+ characters), and any other page in auto mode or a headless run, where nobody can be asked;
   - *(K4f, K4h)* a search whose pattern is aimed at a secret **value** (`Password=`, `pwd=`, connection string, API key, private key, access token, `Server=` …), in the shell or with Grep: the matches would print it. A bare field name (`Password`, `PasswordHash`, `secret`, `credential`) **asks you first** instead, because users, company email and Sage settings are normal code; in auto mode or a headless run it is blocked. Only the pattern is checked, so `cat SecretService.cs` or a search for `LoginForm` runs;
   - *(K4f)* a shell write that names `PhoenixRepository/Assets/DB/` or a released script (`sed -i`, `>`, `tee`, `Add-Content` …). Reading `1_DBObjects.sql` (`sql-refs.ps1`, or `iconv … | grep`) still runs. *(K4h)* A redirect or `tee` into `/tmp`, `$TMPDIR` or `$env:TEMP` is not a write to the repo, for this rule, `kit-files` and `protected-branch` alike, so a temporary copy (`iconv … > /tmp/db.sql`) also runs on a protected branch; a path with `..` is never treated as temporary;
   - a push worded differently (`HEAD:main`, `refs/heads/QA`, `-uf`, `--all`, `git -C`, `git.exe`, `send-pack`, `subtree push`, `git pu""sh`);
   - a push the guard can't read: `git $x`, a push target in a variable or `$(…)`, a wildcard refspec, or a shell alias or function that pushes;
   - git settings that can hide or redirect a push: aliases, includes, `push.default`, `remote.*.push`, `GIT_CONFIG_*` variables, and writes to `.git/config` or `.gitconfig`;
   - `git grep -O` (it runs another program);
   - options that run a program or write a file: git `--output`, `--ext-diff`, `--textconv`, `-c` program settings, an editor or pager variable set in any form (`EDITOR=`, `$env:GIT_PAGER=`, `${PAGER:=…}`, `Set-Item Env:EDITOR`, `setx`), `rg --pre`, and `iconv -o`/`--output`;
   - a shell write into `.claude/` or `eval/` (`sed -i`, `>`, `tee`, `mv`, `rm`, `git diff --output=…`, `Set-Content` …);
   - edits to an existing released script (a generated EF Core file **asks**, v0.5: see below);
   - **any file edit, shell write or commit while the current branch is `main`, `Development`, `QA`, `Staging`, `Staging/…`, `Production` or `Production/…` (any case), or a detached HEAD.** Shell writes include `git reset --hard`, `git clean`, `git restore` and `git checkout -- <file>`. Branches that only start with those words, such as `staging-fix-x`, are not protected. The hook reads the branch with `git symbolic-ref --short -q HEAD` in the project folder.
   - every rule checks each part of a command on its own: after `;` `&` `|` `&&` `||` `)` `}` or a newline; inside `( )`, `$( )`, backticks, `{ }`, `sh -c '…'`, `bash -c "…"`, `pwsh -Command`/`-EncodedCommand`, `cmd /c`, `eval` or `Invoke-Expression`; and behind a wrapper (`VAR=x`, `env`, `xargs`, `nohup`, `time`, `command`, `builtin`, `exec`, `sudo`, `nice`, `timeout <n>`). Blocking wins over asking, and asking over allowing. Git options before the subcommand (`-C`, `-c`, `--git-dir <dir>`, `--work-tree`, `--namespace` …) can't hide it. Abbreviated options count as the full option (`--har`, `--forc`, `--disc`, `--rec`, `--out`);
   - a command the guard can't split into its parts (an open quote or bracket, a heredoc with no end line, shells nested more than 3 deep) is treated like a destructive one: it asks on a feature branch in default, acceptEdits or plan mode, and is blocked otherwise;
   - destructive git and file commands: asks on a feature branch, blocked on a protected branch. These are every `git reset` except `--soft`, `--mixed`, `-q`/`--quiet`, `--no-refresh`, a path reset or no option; `git clean` unless it is a dry run (`-n`); `git checkout -- <paths>`/`.`/`-f`, `git restore` (working tree), `git stash drop`/`clear`, `git branch -D`, `git switch -f`/`--discard-changes`, `git worktree remove --force`, and recursive deletes (`rm -r`, `Remove-Item -Recurse`, `rmdir /s`). The question says what would be lost (uncommitted and untracked file counts; for `branch -D`, whether the branch is merged) and a safer option. It asks only in default, acceptEdits and plan mode; in any other mode or a headless run it blocks with the same message.
   - Text that is not a command is ignored by the name, kit-path and redirect checks: a quoted commit message (`-m "…"`, or the `"$(cat <<'EOF' … EOF)"` form) and a search pattern. So `git grep -n appsettings -- '*.cs'` runs.
3. **No check after each shell command (v0.2, 14 Dec).** The per-command outcome check (`kit-outcome.ps1`) was retired: it started two extra PowerShell processes per command (about 1 s), and on 14 Dec it stopped a whole answer because Claude Desktop wrote `.claude/settings.local.json` after an "Always allow" click. A kit file changed through the shell in a way the text guards miss is now reported by the end-of-task check (4), when Claude finishes, instead of straight after the command. Agreed by the user on 14 Dec ("first focus on performance of our kit").
   - **Why this guard could go:** Claude can't write `.claude/settings.local.json` (or any `.claude/`/`eval/` file) itself: the `kit-files` rule blocks it in both guards (`guard-paths.ps1:189`, `guard-commands.ps1:1004`). So the only writer of that file is your own "Always allow" click. Any other `.claude/` or `eval/` change made some way the text guards miss is still reported by the end-of-task check (4).
   - **Gap that remains:** a broad "Always allow" click (for example one that allows every `pwsh` command) is your own setting and is not reported by anything. Prefer "Allow once"; review `.claude/settings.local.json` if a prompt surprised you.
   - **Kit search scripts never prompt.** The command guard approves exactly `phx-find.ps1`, `sql-refs.ps1 -Name|-Definition <name>` and `pricing-copies.ps1 [-Check | -Show <identifier>]` from this repo's `.claude/scripts/`, by the relative or the absolute path, from Bash or PowerShell, with plain arguments only (no `$ ; & | < > ( ) { }` or backtick), optionally followed by `2>&1` and `| head -N` / `| Select-Object -First N`, which only shorten the output. Permission rules match command text only, so before this an absolute path or the PowerShell tool asked, and "Always allow" wrote `settings.local.json`. `PowerShell(...)` allow rules mirror the `Bash(...)` ones as a fallback.
4. **End-of-task check** (`.claude/hooks/stop-check.ps1`, a Stop hook). When the session starts, `session-start.ps1` records a snapshot: every `.claude/` and `eval/` entry that differs from the last commit, with a hash of its content (`claude-kit-check/<session>/snapshot.txt` in the temp folder, outside the repo; paths and hashes only). When Claude is about to finish, the check reports only what **changed during the session** (staged, unstaged or untracked; ignored files such as `.claude/settings.local.json` are left out). An untracked kit, as on a developer PC, is not reported unless something in it changes. If something changed, Claude is stopped once and told to list each file with its undo in its end-of-task report, for example:
   ```
   [kit] stop-check: .claude/ or eval/ changed during this session. Before you finish, list these files for the user with the undo for each, ...
     modified  .claude/CLAUDE.md  undo: git checkout HEAD -- '.claude/CLAUDE.md'
     new  eval/x.md  undo: rm -- 'eval/x.md'
     changed  .claude/docs/modules/stock.md  (no undo: it already differed from the last commit when the session began)
   ```
   - A file that already differed from the last commit when the session began gets no undo: `git checkout` or `rm` would also throw away its earlier state (for an untracked kit, the file itself).
   - With no snapshot for the session (session-start did not run or failed), the check stays silent: it is a reporting aid.
   - The second stop is always allowed (`stop_hook_active`), so it can't loop.
   - It blocks again only when the list changes. The last list is kept as a hash next to the snapshot (`claude-kit-check/<session>/stop-check.txt`).
   - Your own kit edits during the session count too: the check can't tell who made them, so Claude lists them once.

Each block shows a `[kit] <rule>:` message that says what to do instead, for example:
- `[kit] protected-branch: this branch is protected. Create a feature branch first: git switch -c <name>`
- `[kit] packages: package versions are not changed by Claude. Report it with /compat-check; Ketan decides.`

The messages never repeat the command, a file's contents or a value.

## What the guards can't stop

- **The before-each-action guards match text.** A command worded in a way the patterns don't know can get through. Examples: a script that builds its command at run time, a config file name built in a variable, or a symlink. *(K4f)* A script file is read before it runs, but one it calls in turn is not. For `.claude/` and `eval/` the end-of-task check reports the result when Claude finishes; for reads and pushes nothing can be undone afterwards, which is why the text rules for them are strict.
- **Git aliases and settings that already exist can't be seen.** If a developer's own git config already has an alias such as `p = push`, or `push.default = matching`, the guard can't know that `git p` pushes. Settings changed during a session through a differently worded command are not seen either (v0.2: the outcome check was retired).
- **Pushes through the GitHub CLI or API** (`gh`, `gh api`) don't use `git push`, so the guards don't see them. GitHub branch protection is the real control for these.
- **Scripts run by an interpreter can write into the kit folders in auto mode** (for example `python3 -c "open('.claude/x.txt','w')"`); this is reported by the end-of-task check when Claude finishes, not prevented; branch protection plus CODEOWNERS on `.claude/` is the real control.
- **Git history can show config changes.** `git log -p`, `git show <commit>` and `git diff <a> <b>` print old versions of files, config files included. The real fix is to rotate the secrets and remove them from the repository.
- **Writes outside the repo.** In auto mode, auto mode's own reviewer may allow a write to a temporary folder without asking. The kit does not block this, because it can be normal work.
- **Secrets inside source files.** Claude must read source files to work, so a secret written into a `.cs` file is visible to it. The guard stops searches aimed at secrets, and `CLAUDE.md` tells Claude never to repeat one, but reading the file still shows it. The fix is to rotate those secrets and move them out of source.
- **A person can approve an "ask" prompt** without reading it.
- **The end-of-task check is a reporting aid, not a safety gate.** It has no `onFailure`, so if `powershell` can't start, Claude simply stops (the guards before each action already block everything in that case). An error inside the check stops Claude once; without a session id, or without the session's snapshot, it always lets Claude stop. It can't check that the report is true or complete. `.claude/settings.local.json` is left out by name.
- **The end-of-task check assumes the project folder is the repository root.** It checks `.claude/` and `eval/` at the top of the git work tree that holds the project folder. If Claude Code is opened in a subfolder of the repository, that subfolder's own `.claude/` is not checked.
- **Generated EF Core files: entity and context ask first (v0.5, pending Ketan, tracker row 57; held from export to claude-kit); `CompiledModel/` is always blocked.** Phoenix's own commits change the entity and context in the same change as each new column, so Claude may add the property exactly as the generator would, and the developer approves each edit. The compiled model is never hand-edited (large, generated, loaded at runtime: a wrong line can build and still fail); the developer regenerates it before running. The guard spots generated files by their `<auto-generated>` header and asks after the protected-branch check; where nobody can be asked (bypass, auto, headless) it blocks. `settings.json` denies `CompiledModel/` too. If `powershell` can't start, the guard blocks every file tool anyway.

**The real controls are outside Claude Code:**
- **GitHub branch protection** with a required reviewer on `Development` and above, plus CODEOWNERS on `.claude/` and `eval/`. This is the real control for pushes: it holds whatever the command looks like.
- No database login on any developer machine (a masked test database only).

The guards are an extra layer on top of these, not a replacement for them.

## Auto mode (Samuel, 10 Dec)

Use auto mode only on your own working branch, never on Development, QA, Staging or main. If Claude or the kit ever reports that kit files (`.claude/`) changed, stop and check with Ketan before you go on.

Why: in auto mode a script run by an interpreter can still change kit files (see "What the guards can't stop"). The end-of-task check reports it when Claude finishes, but does not undo it. The real control is Ketan's review of any `.claude/` change in the pull request.

## Permission mode

The kit sets `"defaultMode": "default"`. Safe work runs without prompts because of the allow list above. Claude decides how much to agree first (CLAUDE.md "Making a change"): a risky or wide change gets a plan and waits for you; a small, clear one is made and reported. Use plan mode (Shift+Tab) whenever you want to review a plan before any edit. (v0.5-flow briefly forced plan mode for every session; dropped as friction that could push people to auto mode.) Project settings cannot turn on auto mode or bypass-permissions mode.

**Use the shipped mode, not auto mode,** until GitHub branch protection is on and Evaluation B has passed (decision 32). In the shipped mode every push asks you first; in auto mode a push the guards don't recognise could run without a prompt.

When auto mode is allowed:
- every block above still applies;
- the "asks you first" items still ask;
- destructive git and file commands are blocked, not asked (the hook asks only in default, acceptEdits and plan mode);
- auto mode's own reviewer decides on actions outside the repo, such as writing to `/tmp`, without asking.

Do not add broad allow rules for `Bash`, or for paths outside the repo, in your own settings.

## Speed

**Since 10 Dec** each shell command makes Claude wait for one round of PowerShell (5.1 on Windows, 7 on WSL and Linux): the guard and the "before" record start in parallel. The "after" check also starts PowerShell, but in the background, so Claude doesn't wait for it. The checks also use .NET calls only, never a cmdlet such as `Test-Path` or `Join-Path`, because loading the cmdlet's module costs about 0.2 s on every call.

Measured on the WSL test machine (10 Dec, 8 cores, PowerShell 7, median of 10 `git status` calls, the full hook sequence as Claude Code runs it, kit untracked as on a developer PC):

| Repo on | Before (K4h) | After (10 Dec) |
|---|---|---|
| Linux file system | 2.37 s per command | 0.96 s |
| `/mnt/c` (slow file access from WSL) | 3.85 s | 1.71 s |

Most of what is left is PowerShell's own start-up (0.4 to 0.7 s). Putting the two "before" steps in one process was measured as well and was slower here, because they already run side by side. File tools (Read, Edit, Grep) run only `guard-paths.ps1`: about 0.6 s, unchanged.

*(v0.2, 14 Dec)* Each shell command now starts one hook (`guard-commands`) instead of three: the two outcome-check processes are gone. Measure on the Windows PC.

The end-of-task check runs once each time Claude finishes, not per command: one PowerShell start and one `git status`. Measured on the WSL test machine (1 Dec), median of 10 runs: about 1.0 s with the repo on the Linux file system and about 1.5 s with the repo on `/mnt/c` (PowerShell's start-up alone is about 0.45 s; `git status` on `/mnt/c` about 0.25 s). The test run prints this figure for the test repo. *(8 Dec, K1)* The check now compares against the session's snapshot instead of HEAD, and session-start takes that snapshot (one `git status`). Measured on the WSL test machine, median of 10 through the launcher, against a worktree with the kit untracked and its git folder on `/mnt/c`: session-start 513 ms before, 944 ms after (once per session); stop-check 1,303 ms before, 789 ms after (every time Claude finishes). The hooks use .NET calls only, because loading a cmdlet module such as Sort-Object costs about 0.4 s here.

Through the launcher (5 Dec, WSL test machine, median of 10, one guard call, repo on the Linux file system): `guard-commands` 840 ms before, 864 ms after on PowerShell 7; 889 ms on Windows PowerShell 5.1 (through WSL interop; 5.1's own start-up about 0.4 s). The launcher itself adds almost nothing: it uses .NET calls only, because loading a cmdlet module would cost 0.1 to 0.25 s per call. The session-start hook takes about 0.5 s once per session.

Windows: measure the hook time per Bash call (and per stop) at the first check on the Windows PC (2 Dec). File tools (Read, Edit) run only `guard-paths.ps1`.

## Changing a guard rule

Each script starts with a table that maps each `[kit]` rule to the line of its `# RULE` marker. After a change, run the direct tests (fake inputs, a throwaway repo in the temp folder, no model):

```
pwsh -NoProfile -File .claude/hooks/tests/run-tests.ps1
pwsh -NoProfile -File .claude/hooks/tests/run-tests.ps1 -Interp ps51   # WSL only: the same hooks on Windows PowerShell 5.1
```

It prints pass/fail counts, and lists any failing case (`-ShowAll` lists every case). Add a case to `.claude/hooks/tests/cases.ps1` for each rule you change: one that must be blocked and one near miss that must run.

## Release gate: kit-check (v0.2)

Nothing is committed to `kit-v0.1` (the kit's source of truth), exported to `claude-kit` or released unless this passes. Run it from the repo root in a clean PowerShell 7:
```
pwsh -NoProfile -File .claude/scripts/kit-check.ps1
```
It runs the hook suite, every `.claude/scripts/tests/*.tests.ps1`, `pricing-copies.ps1 -Check`, `notes-check.ps1 -Check` and the CLAUDE.md length check (at most 60 lines), prints one PASS/FAIL line each and a total, and exits 1 if any step fails. About 12 minutes in WSL, mostly the hook suite.

## Lessons (how the kit learns from mistakes)
When a developer says an answer was wrong, `kit-update` checks the correction against the code (a wrong correction is answered with evidence, not recorded), answers again, names the cause (a **fact**, a **place** not looked at, or **reasoning**), checks where else the same slip could happen, and writes one file in `docs/team/lessons/`. phx-find lists lessons that mention a searched name, so the next session sees them when it looks that name up. Weekly, the kit owner:
1. collects the lesson files (from pull requests, or sent by developers) and moves each accepted one into `.claude/docs/lessons.md` (notes-check then verifies its tag against the code);
2. adds its test question to the bench, so a kit version that brings the mistake back is caught;
3. promotes a lesson that recurs to its permanent home and deletes it from lessons.md: a **fact** to the area note, a **place** to phx-find (the search finds it by itself), **reasoning** to one CLAUDE.md line (59-line ceiling).
Lessons are advice for next time, never rules: they don't replace reading the code.

## Changelog
One line per release, newest first. Bump `.claude/VERSION` with each one.
- **v0.5 (15 Dec):** less friction, safer EF. No forced plan mode (`defaultMode` back to `default`): Claude matches the process to the change: money or data logic, shared code, schema or an ambiguous request get the impact, a better approach or problem, and agreement first; a small clear change is made and reported; every change ends with a report in proportion. "How to answer" no longer forces ONE approach, risks and a next step onto every answer (design and change questions only; a next step only when obvious). `CompiledModel/` is blocked again (guard by path + settings deny): never hand-edited; the developer regenerates before running. Entity and context edits still ask (approved by the user to proceed; Ketan to be informed, tracker row 57).
- **v0.5-flow (15 Dec):** every change follows analyse → agree → implement → report. Sessions start in plan mode (`defaultMode: plan`), so nothing is edited until the developer approves a plan that lists what changes, every other place it affects, risks, and a better approach or problem if any; a "go" in the request doesn't skip it. When done, Claude reports files changed, checks and results (build, `-Changed`, tests), what is still affected, and anything worth flagging. CLAUDE.md "Making a change" replaces "When to ask"; start-developer.md explains the flow.
- **v0.5-dev (15 Dec):** development-ready. Edit-mode test (two real tasks, kit vs plain) showed the kit knew Phoenix better but advised instead of implementing. Now: generated EF Core files **ask** instead of being blocked (still blocked on protected branches and when nobody can be asked; CompiledModel moved from deny to ask), and the efcore/db-scripts/winforms rules say how to make the edit (as the generator would; copy a neighbouring designer control); when implementing, the upgrade script is written as a new file (`upgrade-script`), still never run; `pricing-copies.ps1 -Changed` lists copies the uncommitted change touched or missed (exit 1 on a partial change), auto-allowed. Guard: a bare `ApiKey` search now asks like `Password` (it was blocked; `ApiKey=` still is). 9 hook cases, 3 script cases.
- **v0.4-lessons (15 Dec):** the kit learns from mistakes. `kit-update` also handles "that's wrong": it checks the correction against the code first, answers again, names the cause (fact, place or reasoning), checks for the same slip elsewhere, and writes a lesson in `docs/team/lessons/`; phx-find lists lessons that mention the searched name (kit: `.claude/docs/lessons.md`); weekly promotion and bench intake are in Lessons above. 2 phx-find and 2 guard cases.
- **v0.4-dev (15 Dec):** a developer kit for doing, not only analysing. `pricing-copies.ps1 -Show <Term>` prints every pricing copy's lines that touch a value, side by side, in one call (comments never a hit, secret-looking lines hidden); impact-analysis uses it to make the same change in every copy, mark intended differences versus drift, and show all copies again after the edit; the guard auto-allows `-Show <identifier>` only (4 hook cases, 6 script cases). (A "lookup path" was tried and dropped: impact-analysis did not fire on lookups before it, and the answers were the same.) New note `permissions.md` (roles, menu, ribbon buttons, the rights editor, API roles), every tag checked by notes-check. Source of truth: kit-v0.1; `claude-kit` is refreshed only by `delivery/tools/export-to-claude-kit.sh` when preparing the PR to Innovation (kit-check first, no push). Evaluation A uses tag `eval-a-freeze` (v0.3-clean).
- **v0.3-clean (14 Dec):** one rule in one place, and "how to look" instead of stale facts. CLAUDE.md traps 1 and 5 point at `pricing-copies.ps1` and phx-find instead of a hard list and a table count; the secret-file list, SQL narrowing, audit-log and binding rules are no longer restated in sql-tracer, impact-analysis and db-scripts (each points to its home); bare line numbers in the rules became `file › symbol` tags that notes-check verifies; the leaked bench answers (FlatDiscountable examples) and the stale worked cases in the impact-analysis template were removed. Repo: `pc-test/` removed; the chat plugin's sync matched `## Phoenix traps` exactly and failed on the real heading, now fixed.
- **v0.3-trust (14 Dec):** answers you can rely on. phx-find no longer allows "not found in the repo" after a search narrowed with `-In` (a wrong folder now falls back to the whole repo, and the narrowing ignores case); CLAUDE.md labels every claim not read in code (`per <note>, not re-checked` / `[assumption: …]`), checks the answer for contradictions before sending, looks past the checklist, keeps going after a guard block, and trap 2 is now the general SQL-type rule (the rate facts live in pricing.md); impact-analysis gets an **Also noticed** section; stale "straight after" wording fixed (start-developer.md, BX-08). Guard: the kit-script auto-allow no longer accepts `$( )`, `;`, backticks or `..` in the script path (independent review found `pwsh -File "$(cmd)/../.claude/scripts/phx-find.ps1" X` ran `cmd` with no prompt); 10 new hook cases. Guard: a double-quoted search pattern with a harmless backslash (`"Math\.Truncate"`) is text again, not a `truncate` command (it was falsely blocked on protected branches); 6 new hook cases. Evidence names the method (`file › method:line`): a bench answer cited the credit-return copy for the order path.
- **v0.2 (14 Dec, claude-kit 828cd21a1):** correctness first, phx-find, notes-check, kit-check, per-command outcome check retired.

## Scripts

**`notes-check.ps1`** (v0.2) checks that the notes are still true to the code. For every `[inferred from code: file › symbol @ sha]` tag in `.claude/docs/` and `.claude/rules/` it checks that the file exists, each symbol occurs in it (C# and UTF-16 SQL) and each `file:line` is within the file, and lists the notes whose tagged files changed since the tag's commit (`git diff --name-only <sha> HEAD`). `-Check` exits 1 on any MISSING; `-All` also prints the OK rows. Read-only; never opens config files. About 5 s. Tests: `.claude/scripts/tests/notes-check.tests.ps1`.
At session start Claude gets one line per stale note (`pricing.md: 3 tagged file(s) changed since 5b26475; re-check before relying on it`) and nothing when nothing changed. The git diff runs alongside session-start's own git calls: measured 14 Dec, median of 12 interleaved, 1,175 ms before and 1,020 ms after on WSL with the git folder on `/mnt/c`.


**`pricing-copies.ps1`** lists every line-price copy in Phoenix and compares it with the tagged list in `.claude/docs/modules/pricing.md` ("Every line-price copy"). Run it from the repo root:

```
pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1          # always exits 0
pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 -Check   # exits 1 on C# drift (for CI later)
```

Both commands are in the allow list, so Claude runs them without a prompt. The script is read-only: it writes nothing and opens only `pricing.md`, tracked `*.cs` files (never `*.Designer.cs`, nothing under `.claude/` or `eval/`) and tracked `PhoenixRepository/Assets/DB/*.sql`. A tracked path that is a symbolic link is skipped. It prints only a kind, `file › symbol` and `path:line`, never a line of source. About 10 s on the WSL test machine with the repo on `/mnt/c`.

It prints four groups for C#:
- **LISTED and FOUND**: in the note and in the code.
- **LISTED, CALLER ONLY**: in the note, no pricing hit: a caller of a copy (such as the API entry point), not a copy. The first line counts these in `listed+found` and shows how many (`callers n`).
- **FOUND, NOT LISTED**: read the method; if it prices a line, propose /kit-update.
- **LISTED, NOT FOUND**: renamed or removed; the note is stale.

SQL hits are listed in a fourth group, "SQL (not yet tagged in pricing.md)". **`-Check` covers C# drift only** until `pricing.md` has `.sql` tags; from then on SQL is compared and counted like C#.

Limits:
- **It is a text heuristic, not a parser.** C#: a hit is a method named `Calculate*Columns*`, or a method that mentions a rate (`GetSchoolRate*`, `GetDiscountRate*`, `SchoolPrice`, `DiscountValue`) and assigns `TotalPrice`, `VAT` or `VATRate`. A line belongs to the nearest method declaration above it, so code in a constructor, a lambda field or a method declared on one line with its class is counted to the wrong method or missed. A copy that uses other names (for example a new rate function) is not found.
- SQL: an object runs from its `CREATE`/`ALTER` line to the next `GO` or the next `CREATE`/`ALTER`. "Computes a selling price" means `SellingPrice` multiplied, or `TotalPrice =`, so report procedures that total a line for display are listed too.
- Tags are matched by file name and method name, so two files with the same name share their tags.

**`phx-find.ps1`** (v0.2) is the first search: one call over every layer, so "there is no X" and "X isn't saved" have a search behind them.
```
pwsh -NoProfile -File .claude/scripts/phx-find.ps1 FlatDiscountable
pwsh -NoProfile -File .claude/scripts/phx-find.ps1 "next day" -In PhoenixWin/Views -Max 40
```
- Groups hits by layer: EF model, BLL/DAL, screens, API, Sage service, tests, screen designers, SQL objects (UTF-16 decoded), the log DB, the seed scripts. Lines that SET the value come first in each C# layer.
- Designer files: only binding lines (`DataBindings`, `FieldName`, `DataMember`, report expression bindings), each flagged `[control hidden …]` when the bound control's layout item is `Visibility = Never` or `Visible = false`. Other designer lines are counted.
- Seed rows are printed as they are (status, code, type rows), except `Users`, `UserRoles` and `AppSettings` rows, which are counted only. A line that names a password, key, token or connection string is printed as "(text hidden)"; a search FOR such a name is refused (use git grep, which the guard checks).
- Never opens config files or `Settings.Designer.cs`. Read-only. Ends with what it searched, so "not found in the repo at <commit>" is a real search result. About 3 s on the Linux disk.
- Tests (fake repo): `pwsh -NoProfile -File .claude/scripts/tests/phx-find.tests.ps1`.

**`sql-refs.ps1`** shows where one SQL name (proc, function, view, table, index or column) is defined, altered and referenced in the tracked database scripts. `1_DBObjects.sql` is UTF-16, which `git grep` can't read.

```
pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Name GetInvoiceDetailsSAGE
```

```
pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Definition GetSchoolRate
```

- **`-Name *` and `-Definition *` are in the allow list, so Claude runs them without a prompt.** The wildcard is safe because the script refuses anything but one identifier (letters, digits, `_`). A chain, a redirect or another script path is not covered by the rule, so Claude Code asks; a write into `.claude/` is blocked.
- `-Definition` prints the definition of the object with that name (each `CREATE`/`ALTER` of it), line-numbered, so Claude can check parameter, return and column types. It reads only `1_DBObjects.sql`, never the seed, log or data scripts, and prints at most 300 lines per object.
- Read-only. It shares the decoder in `lib/text.ps1` with `pricing-copies.ps1`.
- `-Name` prints `defines | alters | references`, the object type and `object › path:line`, never a line of SQL.
- Matching is whole-word and ignores case; `--` comment lines and `PRINT` lines are skipped.
- An object runs from its `CREATE`/`ALTER` line to the next `GO` or the next `CREATE`/`ALTER` (a `#temp` table created inside a proc stays part of the proc).
- About 2 s on `/mnt/c`.

Tests for both scripts (fake repo in the temp folder, no model):

```
pwsh -NoProfile -File .claude/scripts/tests/pricing-copies.tests.ps1
pwsh -NoProfile -File .claude/scripts/tests/sql-refs.tests.ps1
```

## Skills

**`impact-analysis`** (`.claude/skills/impact-analysis/`) is a read-only report to run before a change to shared logic, pricing, stock, orders, SQL objects, or anything called from more than one place.
- Claude picks it up by itself, or the developer types `/impact-analysis <the change>`.
- It reports, in a fixed format (`output-template.md`): C# callers, screens and API endpoints; SQL objects and tables; the scripts needed; the pricing copies (via `pricing-copies.ps1`); whether every company database is affected; history; and confidence.
- For SQL it calls the `sql-tracer` agent (below), or runs `sql-refs.ps1` itself, without a prompt.
- It never edits. It **stops for you to confirm scope** if confidence is low, another pricing copy is affected, or every company database is affected: at most 2 questions, each with a default. If the request itself is unclear, it gives its recommendation and the questions first, and the full report after your answers.

The other skills (each starts on a plain request, or type `/<name>`):
- **`explain-logic`**: how something works today, in plain English for Samuel, a ticket or a handover. Read-only.
- **`error-fix`**: a crash, error or wrong figure. Reproduces it first (failing test or written steps), then the smallest root-cause fix.
- **`write-tests`**: xUnit tests in `Phoenix.xUnitTest`, isolated from SQL Server; lists the cases first, then runs them or says why it can't.
- **`review`**: reviews a diff, branch or commits before the PR; findings ranked, each with `file:line` and a fix. Read-only.
- **`logic-summary`**: the pull request summary for a logic change (also before the change exists), in the headings the PR template uses.
- **`upgrade-script`**: drafts a database upgrade script in the reply for every company database. Never runs SQL.
- **`compat-check`**: outdated, deprecated or vulnerable packages and .NET support. A report only; Ketan decides.
- **`kit-update`**: when a note and the code disagree, the corrected note line as a diff for Ketan to confirm. It writes nothing.

## Agents

**`sql-tracer`** (`.claude/agents/sql-tracer.md`, the session's model) follows one name (a SQL proc, function, view, table or column, or a C# method that calls SQL) from the C# caller through EF Core into the functions, procs and views in `1_DBObjects.sql`, and returns, in a fixed format: the chain (`object › path:line` per hop), the declared types of the parameters and columns on it, any rounding or type conversion it noticed (for example a `numeric(5,2)` rate returned as `decimal(18,0)`), whether every company database is affected, and what it did not check. `impact-analysis` calls it for its SQL step; you can also ask for it by name ("use sql-tracer on GetSchoolRate"). It is read-only: its tools are Read and Bash. It needs Bash because Read and `git grep` can't search the UTF-16 file, and uses it only for `phx-find.ps1`, `sql-refs.ps1` and `git grep` on `*.cs`; none of them asks (proven headless on 2.1.341, 14 Dec: relative path, absolute path and the agent's own calls, `permission_denials: []`). It reads object definitions through the scripts, and the seed rows that say what a status or code means (v0.2); never user or settings rows.

## Later (not in v0.2)

- A `/ticket` chain skill (spec → impact → change → tests → PR summary): first the single skills must be dependable on the bench.
- A caller-tracer agent and a fresh-context reviewer agent: after the bench is green; phx-find already lists callers by layer.
- Module notes for Sage (a path rule exists: `rules/sage-service.md`), roles and permissions, reports, and products: one per commit, each through notes-check.
- Connecting the ticket tracker: needs Innovation's tool and Ketan's approval.
- Real CI for the kit: needs a repository the kit can run in; `kit-check.ps1` is the local stand-in.
