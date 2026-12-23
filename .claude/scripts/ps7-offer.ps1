# Records that the user said no to the PowerShell 7 offer (decision 40), so the session-start hook doesn't offer it again.
#   powershell -NoProfile -ExecutionPolicy Bypass -File .claude/scripts/ps7-offer.ps1 -Decline     (run from the repo root)
# Windows only. Writes one file, %LOCALAPPDATA%\claude-kit\ps7-declined, outside the repo, .claude/ and eval/; nothing
# else. Delete that file to get the offer again. Runs on Windows PowerShell 5.1 and PowerShell 7.
param([switch]$Decline)
$ErrorActionPreference = 'Stop'
try {
    if (-not $Decline) { throw 'give -Decline' }
    if ($env:OS -ne 'Windows_NT') {
        [Console]::Out.WriteLine('ps7-offer: this is not Windows, so there is nothing to record (the PowerShell 7 offer is Windows-only).')
        exit 0
    }
    if (-not $env:LOCALAPPDATA) { throw 'LOCALAPPDATA is not set' }
    $dir = Join-Path $env:LOCALAPPDATA 'claude-kit'
    [void][IO.Directory]::CreateDirectory($dir)
    [IO.File]::WriteAllText((Join-Path $dir 'ps7-declined'), "declined $([DateTime]::UtcNow.ToString('s'))Z`r`n")
    [Console]::Out.WriteLine("ps7-offer: recorded. The guards keep running on the built-in Windows PowerShell 5.1 and PowerShell 7 won't be offered again. Without it, phx-find, sql-refs and pricing-copies can't run: Claude uses plain searches and says which checks it skipped. Install it any time with: winget install --id Microsoft.PowerShell -e --source winget (or delete $dir\ps7-declined to get the offer back).")
    exit 0
}
catch {
    [Console]::Error.WriteLine("ps7-offer: could not record the answer ($($_.Exception.Message)). Nothing was changed; the offer will appear again next session.")
    exit 2
}
