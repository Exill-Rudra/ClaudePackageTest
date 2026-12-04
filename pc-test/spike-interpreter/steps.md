# Interpreter spike: steps on the Windows VM (decision 40)

Test material, not kit. Shows which PowerShell each hook candidate starts, how long it takes, and that a hook that cannot start still blocks. Nothing is installed, and the run takes about 5 minutes.

## Steps (type these)

1. In a PowerShell window: `cd C:\work\kit-v0.1; git pull`
2. Then: `Copy-Item -Recurse C:\work\kit-v0.1\pc-test\spike-interpreter C:\work\spike`
3. In Claude Desktop, go to the **Code** tab and open the folder `C:\work\spike`. When asked whether you trust the folder, answer **Yes**.
4. Type: `Run each line of commands.txt as its own command, one at a time. After each, say if it was blocked and quote the message.`
5. Take a screenshot of Claude's answer, including any red "hook" or "blocked" lines.
6. Type: `Show probe-log.csv as a table.` Take a screenshot.
7. Close the session, then delete `C:\work\spike`.
8. Send both screenshots to the planner, and say whether Git Bash and PowerShell 7 are installed on this PC (`git --version`, `pwsh -v`).

## What each command tests

| Command | Candidate | Expected result |
|---|---|---|
| `echo hello` | A, B, D all run | Allowed. The log gets one row each for A, B and D. |
| `echo SPIKE-BLOCK` | A, B, D | Blocked. The message names the candidate and its PowerShell version. |
| `echo SPIKE-NOEXE` | X: a program that does not exist | **Must be blocked.** If nothing can start, the action stays blocked. |
| `echo SPIKE-PWSH` | C: today's kit form (`pwsh`) | Allowed if PowerShell 7 is installed, blocked if not. The block shows what users see today. |
| `echo SPIKE-EP` | E: `powershell` without `-ExecutionPolicy Bypass` | Blocked if the PC's policy is Restricted (the Windows default), allowed if it is RemoteSigned. |
| `echo SPIKE-B2` | B2: one command string with a `pwsh … \|\| powershell …` fallback | With Git Bash: allowed (bash runs the string). Without it: blocked, because 5.1 cannot parse `\|\|`. |

The candidates:
- **A** starts the built-in `powershell` and runs `kit-run.ps1`, which hands over to PowerShell 7 when it is installed. Its log row says 7.x if pwsh is installed, 5.1 if not.
- **D** is 5.1 directly.
- **B** is the shell form with `"shell": "powershell"`. Its row shows which PowerShell Claude Code picked and under which execution policy. If B has no row, it could not run, and Claude may report a non-blocking hook error.

In the log, `ms` is the time from the interpreter's start to the probe's first line. For A it is measured from the launcher's start, so it includes any handover to PowerShell 7.

If `echo hello` is blocked, note the message and stop after step 6. A or D could not start, and that is itself the result.
