# kit-run.ps1 <hook.ps1> [args...]   Spike prototype of candidate A's launcher (decision 40). Test material, not kit.
# Windows PowerShell 5.1 compatible. Started as: powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File kit-run.ps1 <hook> [args]
#  - already on 7+ : run the hook in this process (no second start)
#  - on 5.1, pwsh on PATH : hand over to pwsh, passing the hook input (stdin) through as UTF-8
#  - on 5.1, no pwsh : run the hook in this process on 5.1
# Any failure here exits 2 with a [kit] line, so a hook set to onFailure "block" still blocks.
$ErrorActionPreference = 'Stop'
# Probe only: hand the launcher's start time to the probe, so its ms include the launcher (and a handover).
if (-not $env:KIT_T0) { $env:KIT_T0 = [string](Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks }
try {
    if ($args.Count -lt 1) { throw 'no hook script given' }
    $target = [string]$args[0]
    $rest = @($args | Select-Object -Skip 1)
    if (-not (Test-Path -LiteralPath $target -PathType Leaf)) { throw "hook script not found: $target" }
    if ($PSVersionTable.PSVersion.Major -lt 7 -and -not $env:KIT_FORCE_PS51) {
        # Manual PATH scan: Get-Command costs ~1.7 s on 5.1 (command discovery); this costs ~25 ms.
        $pw = $null
        $dirs = @($env:PATH -split ';') + @("$env:ProgramFiles\PowerShell\7", "$env:LOCALAPPDATA\Microsoft\WindowsApps")
        foreach ($d in $dirs) {
            if ($d -and $d.IndexOfAny([IO.Path]::GetInvalidPathChars()) -lt 0) {
                $c = [IO.Path]::Combine($d, 'pwsh.exe')
                if ([IO.File]::Exists($c)) { $pw = $c; break }
            }
        }
        if ($pw) {
            $in = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.UTF8Encoding]::new($false)).ReadToEnd()
            $OutputEncoding = [Text.UTF8Encoding]::new($false)
            $in | & $pw -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $target @rest
            exit $LASTEXITCODE
        }
    }
    & $target @rest
    exit $LASTEXITCODE
}
catch {
    [Console]::Error.WriteLine("[kit] guard-error: the kit could not start its check ($($_.Exception.Message)), so this action is blocked.")
    exit 2
}
