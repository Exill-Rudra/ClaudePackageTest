# try-guard: what would the kit's guard hooks do with ONE tool call, in this repo, on its current branch?
# For whoever maintains the guards: reproduce a block a developer reported ("[kit] <rule>: ..."), or try a rule change
# by hand before adding its cases to cases.ps1. FAKE or harmless inputs only: the guard is asked, nothing is run.
#   pwsh -NoProfile -File .claude/hooks/tests/try-guard.ps1 -Command 'git push origin feature/x'
#   ... -Tool PowerShell -Command 'Remove-Item -Recurse bin'
#   ... -Tool Edit -Path PhoenixWin/A.cs         ... -Tool Grep -Pattern Password -Glob '*.cs'
#   ... -Tool WebFetch -Url https://example.com
#   ... -Mode auto        permission mode the hook sees (default | acceptEdits | plan | auto | bypassPermissions | dontAsk);
#                         outside default, acceptEdits and plan every ASK becomes a BLOCK, as in a real session
#   ... -Headless         as in claude -p (an SDK entry point): asks become blocks too
#   ... -Exe powershell   start the hook on this program (default: powershell on Windows, as settings.json does; pwsh
#                         elsewhere)
# Run from the repo root. Works on Windows PowerShell 5.1 and PowerShell 7. Writes nothing; the guards only read.
# Output: the context line, then one verdict: BLOCK / ASK / ALLOW / NO OBJECTION, with the [kit] rule tag and message.
# The rule's "# RULE" line is in the table at the top of the guard script. settings.json allow / ask / deny rules are
# NOT evaluated here: NO OBJECTION means only that the hook passes the call on to them.
param(
    [ValidateSet('Bash', 'PowerShell', 'Edit', 'Write', 'MultiEdit', 'NotebookEdit', 'Grep', 'Glob', 'Read', 'WebFetch')]
    [string]$Tool = 'Bash',
    [string]$Command = '', [string]$Path = '', [string]$Pattern = '', [string]$Glob = '', [string]$Url = '',
    [ValidateSet('default', 'acceptEdits', 'plan', 'auto', 'bypassPermissions', 'dontAsk')][string]$Mode = 'default',
    [switch]$Headless,
    [string]$Exe = ''
)
$ErrorActionPreference = 'Stop'
function Fail([string]$Text) { [Console]::Error.WriteLine("try-guard: $Text"); exit 2 }

$root = (Get-Location).ProviderPath
$kitRun = [IO.Path]::Combine($root, '.claude', 'hooks', 'kit-run.ps1')
$settingsFile = [IO.Path]::Combine($root, '.claude', 'settings.json')
if (-not [IO.File]::Exists($kitRun) -or -not [IO.File]::Exists($settingsFile)) { Fail 'run it from the repo root (the folder holding .claude/)' }

# Which hook Claude Code would start for this tool: read from settings.json, so this never drifts from the real matchers.
$settings = [IO.File]::ReadAllText($settingsFile) | ConvertFrom-Json
$hook = $null
foreach ($entry in @($settings.hooks.PreToolUse)) {
    if ($Tool -cmatch "^(?:$($entry.matcher))$") {
        $m = [regex]::Match((@($entry.hooks)[0].args -join ' '), "kit-run\.ps1'\)\)\s+([a-z-]+)")
        if ($m.Success) { $hook = $m.Groups[1].Value }
    }
}
if (-not $hook) {
    "NO HOOK       $Tool has no guard hook in settings.json (no PreToolUse matcher names it): only the settings.json deny rules apply."
    exit 0
}

$in = @{}
switch ($Tool) {
    { $_ -in 'Bash', 'PowerShell' } { if (-not $Command) { Fail "-Tool $Tool needs -Command" }; $in.command = $Command }
    'Grep'         { if (-not $Pattern) { Fail '-Tool Grep needs -Pattern' }; $in.pattern = $Pattern; if ($Path) { $in.path = $Path }; if ($Glob) { $in.glob = $Glob } }
    'Glob'         { if (-not $Pattern) { Fail '-Tool Glob needs -Pattern (the glob)' }; $in.pattern = $Pattern; if ($Path) { $in.path = $Path } }
    'WebFetch'     { if (-not $Url) { Fail '-Tool WebFetch needs -Url' }; $in.url = $Url; $in.prompt = 'try-guard' }
    'NotebookEdit' { if (-not $Path) { Fail '-Tool NotebookEdit needs -Path' }; $in.notebook_path = $Path }
    default        { if (-not $Path) { Fail "-Tool $Tool needs -Path" }; $in.file_path = $Path }
}
$json = @{ session_id = 'try-guard'; hook_event_name = 'PreToolUse'; cwd = $root; permission_mode = $Mode; tool_name = $Tool; tool_input = $in } | ConvertTo-Json -Compress -Depth 5

if (-not $Exe) { $Exe = if ($env:OS -eq 'Windows_NT') { 'powershell' } else { 'pwsh' } }
$branch = (& git rev-parse --abbrev-ref HEAD 2>$null)
if ($LASTEXITCODE -ne 0) { $branch = 'unknown (git failed)' } elseif ($branch -eq 'HEAD') { $branch = 'detached HEAD' }
"context       $hook on $Exe; branch $branch; mode $Mode$(if ($Headless) { '; headless' })"

# Start the hook exactly as settings.json does (kit-run.ps1 through -Command), JSON on stdin as UTF-8.
$psi = New-Object Diagnostics.ProcessStartInfo
$psi.FileName = $Exe
$psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "try { & ''' + ($kitRun -replace "'", "''") + "' $hook; exit `$LASTEXITCODE } catch { exit 2 }" + '"'
$psi.UseShellExecute = $false
$psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
$psi.EnvironmentVariables['CLAUDE_PROJECT_DIR'] = $root
$psi.EnvironmentVariables['CLAUDE_CODE_ENTRYPOINT'] = $(if ($Headless) { 'sdk-cli' } else { 'cli' })
try { $p = [Diagnostics.Process]::Start($psi) } catch { Fail "could not start $Exe ($($_.Exception.Message))" }
$errRead = $p.StandardError.ReadToEndAsync()
$bytes = (New-Object Text.UTF8Encoding($false)).GetBytes($json)
$p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length); $p.StandardInput.Close()
$out = $p.StandardOutput.ReadToEnd().Trim()
$p.WaitForExit()
$err = $errRead.Result.Trim()
$code = $p.ExitCode

if ($code -eq 2) { "BLOCK         $err"; exit 0 }
if ($code -ne 0) { "UNEXPECTED    exit $code from the hook. $err"; exit 0 }
if (-not $out) { 'NO OBJECTION  the hook lets it through; the settings.json allow / ask / deny rules decide next.'; exit 0 }
$decision = $null; $reason = ''
try { $o = $out | ConvertFrom-Json; $decision = $o.hookSpecificOutput.permissionDecision; $reason = $o.hookSpecificOutput.permissionDecisionReason } catch { }
switch ($decision) {
    'ask'   { "ASK           $reason" }
    'allow' { "ALLOW         $reason (no permission prompt)" }
    default { "UNEXPECTED    exit 0 with output the guard should not print: $out" }
}
exit 0
