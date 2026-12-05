# SessionStart hook (decisions 40, 41, 48): tells Claude, in one line, what the kit is running on, and on Windows
# without PowerShell 7 asks Claude to offer the install once. Runs through kit-run.ps1 on Windows PowerShell 5.1 or 7.
# Never blocks and never fails a session: any error prints nothing and exits 0. No network calls; it only looks at
# PATH, one marker file and the current git branch. Output: hookSpecificOutput.additionalContext (for Claude only).
#   Status:  "Kit active: guards on PowerShell <7.x|5.1>; .NET SDK <found|not found>; branch <name> (protected: yes|no)."
#   Offer:   Windows only, when pwsh.exe is not found and %LOCALAPPDATA%\claude-kit\ps7-declined does not exist.
$ErrorActionPreference = 'Stop'
try {
    # Protected: the same list as the guards (main, Development, QA, Staging, Staging/*, Production, Production/*).
    $ProtectedBranch = '^(main|development|qa|staging|staging/.+|production|production/.+)$'
    $onWindows = ($env:OS -eq 'Windows_NT')
    $v = $PSVersionTable.PSVersion
    $psText = if ($v.Major -ge 7) { "$($v.Major).$($v.Minor)" } else { '5.1' }

    # A program on PATH, found by looking at the folders (Get-Command costs about 1.7 s on 5.1).
    function Find-Exe([string]$Name, [string[]]$Extra) {
        $file = if ($onWindows) { "$Name.exe" } else { $Name }
        foreach ($d in @(([string]$env:PATH) -split [IO.Path]::PathSeparator) + $Extra) {
            if (-not $d -or $d.IndexOfAny([IO.Path]::GetInvalidPathChars()) -ge 0) { continue }
            if ([IO.File]::Exists([IO.Path]::Combine($d, $file))) { return $true }
        }
        return $false
    }
    $dotnetDirs = if ($onWindows -and $env:ProgramFiles) { @([IO.Path]::Combine($env:ProgramFiles, 'dotnet')) } else { @() }
    $dotnet = if (Find-Exe 'dotnet' $dotnetDirs) { 'found' } else { 'not found' }

    $proj = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { [IO.Directory]::GetCurrentDirectory() }
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $b = & git -C $proj symbolic-ref --short -q HEAD 2>$null; $code = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
    if ($code -eq 0 -and $b) { $branch = [string]$b; $prot = if ($branch -match "(?i)$ProtectedBranch") { 'yes' } else { 'no' } }
    elseif ($code -eq 1) { $branch = 'detached HEAD'; $prot = 'yes' }
    else { throw 'not a git work tree' }

    $text = "Kit active: guards on PowerShell $psText; .NET SDK $dotnet; branch $branch (protected: $prot). " +
            'Mention this line to the user once, and only when it matters (for example before a build, or when a guard stops something).'

    if ($onWindows -and $v.Major -lt 7) {
        $pwshDirs = @()
        if ($env:ProgramFiles) { $pwshDirs += [IO.Path]::Combine($env:ProgramFiles, 'PowerShell', '7') }
        if ($env:LOCALAPPDATA) { $pwshDirs += [IO.Path]::Combine($env:LOCALAPPDATA, 'Microsoft', 'WindowsApps') }
        $declined = $env:LOCALAPPDATA -and [IO.File]::Exists([IO.Path]::Combine($env:LOCALAPPDATA, 'claude-kit', 'ps7-declined'))
        if (-not $declined -and -not (Find-Exe 'pwsh' $pwshDirs)) {
            $text += ' PowerShell 7 offer (do this FIRST, before any other work, and only once): tell the user that the kit''s safety checks run on the built-in Windows PowerShell 5.1, which works, but the kit''s analysis scripts (pricing-copies and sql-refs) run only on PowerShell 7, so without it you cannot run them and will say what was not checked. ' +
                     'Offer to install it with exactly: winget install --id Microsoft.PowerShell -e --source winget . Run it only if the user says yes, and then ask them to start a new session. ' +
                     'If the user says no: tell them you will continue on the built-in Windows PowerShell 5.1, then run exactly: powershell -NoProfile -ExecutionPolicy Bypass -File .claude/scripts/ps7-offer.ps1 -Decline . It records the answer in %LOCALAPPDATA%\claude-kit (outside the repo), so the offer is not repeated.'
        }
    }
    # JSON by hand (.NET calls only: loading ConvertTo-Json's module costs ~100-250 ms). Escape \ " and control characters.
    $esc = [regex]::Replace($text, '[\\"\x00-\x1f]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
    $json = '{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"' + $esc + '"}}'
    [Console]::Out.Write($json)
    exit 0
}
catch {
    exit 0
}
