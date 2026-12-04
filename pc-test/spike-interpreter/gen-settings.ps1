# Writes .claude/settings.json for the interpreter spike (decision 40). Test material, not kit.
# Run from this folder with PowerShell 7: pwsh -NoProfile -File gen-settings.ps1
# Ungated candidates run on every shell call and block only "echo SPIKE-BLOCK".
# Gated candidates (an "if" rule) run only on their own sentinel, so one that cannot start
# blocks that sentinel and nothing else.
$ps = @('-NoProfile', '-NonInteractive')
$probe = '${CLAUDE_PROJECT_DIR}/probe.ps1'
function Hook($Cmd, $HookArgs, $OnFailure = 'block', $Shell, $If) {
    $h = [ordered]@{ type = 'command'; command = $Cmd }
    if ($null -ne $HookArgs) { $h.args = @($HookArgs) }
    if ($Shell) { $h.shell = $Shell }
    if ($If) { $h.if = $If }
    $h.timeout = 30; $h.onFailure = $OnFailure
    return $h
}
$ungated = @(
    # A: built-in powershell starts a 5.1-safe launcher, which hands over to pwsh when it is installed.
    Hook 'powershell' ($ps + @('-ExecutionPolicy', 'Bypass', '-File', '${CLAUDE_PROJECT_DIR}/kit-run.ps1', $probe, 'A-launcher'))
    # D: built-in Windows PowerShell 5.1, directly (what A does when pwsh is missing).
    Hook 'powershell' ($ps + @('-ExecutionPolicy', 'Bypass', '-File', $probe, 'D-ps51'))
    # B: shell form with "shell": "powershell" (which PowerShell does Claude Code pick, and with which policy?).
    #    onFailure continue: if it cannot run, it must not spoil the other results.
    Hook '& "$env:CLAUDE_PROJECT_DIR\probe.ps1" B-shell-powershell' $null 'continue' 'powershell'
)
# Gated: sentinel -> hook. Each must BLOCK its sentinel if it cannot run, and allow it if it can.
$gated = [ordered]@{
    # C: today's kit form (exec pwsh). On a PC without PowerShell 7 this is what blocks everything today.
    'echo SPIKE-PWSH'  = Hook 'pwsh' ($ps + @('-File', $probe, 'C-pwsh-today'))
    # X: an interpreter that does not exist. Must block: "no interpreter can run" stays fail-closed.
    'echo SPIKE-NOEXE' = Hook 'kit-no-such-interpreter' ($ps + @('-File', $probe, 'X-missing-exe'))
    # E: built-in powershell WITHOUT -ExecutionPolicy Bypass (the PC's own policy decides).
    'echo SPIKE-EP'    = Hook 'powershell' ($ps + @('-File', $probe, 'E-no-bypass'))
    # B2: one shell string with a fallback, no "shell" field: bash runs it when Git Bash is installed,
    #     PowerShell otherwise (5.1 cannot parse "||").
    'echo SPIKE-B2'    = Hook 'pwsh -NoProfile -NonInteractive -File "$CLAUDE_PROJECT_DIR/probe.ps1" B2-fallback-string || powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$CLAUDE_PROJECT_DIR/probe.ps1" B2-fallback-string' $null
}
$pre = @([ordered]@{ matcher = 'Bash|PowerShell'; hooks = $ungated })
foreach ($tool in 'Bash', 'PowerShell') {
    $pre += [ordered]@{ matcher = $tool; hooks = @(foreach ($k in $gated.Keys) { $h = [ordered]@{} + $gated[$k]; $h.if = "$tool($k)"; $h }) }
}
$settings = [ordered]@{
    '$schema'   = 'https://json.schemastore.org/claude-code-settings.json'
    permissions = [ordered]@{ allow = @('Bash(echo *)', 'PowerShell(echo *)', 'Read(./**)') }
    hooks       = [ordered]@{ PreToolUse = $pre }
}
New-Item -ItemType Directory -Force (Join-Path $PSScriptRoot '.claude') | Out-Null
$settings | ConvertTo-Json -Depth 10 | Set-Content -Encoding utf8NoBOM (Join-Path $PSScriptRoot '.claude/settings.json')
'wrote .claude/settings.json'
