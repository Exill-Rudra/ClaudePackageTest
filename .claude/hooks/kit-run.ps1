# kit-run.ps1 <hook> [args...]: starts one of the kit's hooks (.claude/hooks/<hook>.ps1). Decision 40.
# settings.json runs it as: powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "try { & <this file>
# <hook> [args]; exit $LASTEXITCODE } catch { ...; exit 2 }". Not -File: Windows PowerShell 5.1 exits 0 when the -File
# script is missing, which Claude Code would read as "no objection" (fail open). The catch blocks instead.
# "powershell" is the built-in Windows PowerShell 5.1 on Windows, and a link to pwsh 7 on Linux and WSL
# (see .claude/docs/install.md). The hook runs in this same process, on whichever version started it: no second
# start (the VM probe measured a 5.1 -> pwsh handover at 0.6-1.0 s more per call), and no loop when "powershell"
# is pwsh. The hooks run the same on 5.1 and 7.
# Fail closed: if the hook can't be found or fails outside its own checks, this exits 2 with a [kit] line, so the
# call is blocked. The hook's own exit code (0 = no objection, 2 = blocked) is passed through unchanged.
# Exceptions: session-start must never block or print an error, so its failures exit 0 silently; stop-check is a
# reporting aid with no onFailure, so its failures exit 1 (a non-blocking error: Claude can still stop, no loop).
$ErrorActionPreference = 'Stop'
$first = if ($args.Count -ge 1) { [string]$args[0] } else { '' }
$soft = ($first -eq 'session-start')
$failCode = if ($first -eq 'stop-check') { 1 } else { 2 }
$why = 'the hook failed outside its own checks'          # the default; never the error text, which could hold content
try {
    if ($args.Count -lt 1) { $why = 'no hook was named'; throw $why }
    $name = [string]$args[0]
    if ($name -notmatch '^[a-z][a-z0-9-]*$') { $why = 'the hook name is not valid'; throw $why }
    $target = [IO.Path]::Combine($PSScriptRoot, "$name.ps1")   # .NET calls only: a cmdlet module load costs ~100-250 ms per call
    if (-not [IO.File]::Exists($target)) { $why = "the hook script $name.ps1 was not found in .claude/hooks"; throw $why }
    $why = "the hook $name failed outside its own checks"
    $rest = @(); if ($args.Count -gt 1) { $rest = $args[1..($args.Count - 1)] }
    $global:LASTEXITCODE = 0
    & $target @rest
    exit $LASTEXITCODE
}
catch {
    if ($soft) { exit 0 }
    [Console]::Error.WriteLine("[kit] guard-error: the kit could not run its safety check ($why), so this action is blocked to keep the repo safe. Next: tell the user what happened and that the fix is in .claude/docs/install.md (Requirements); do not retry or work around it.")
    exit $failCode
}
