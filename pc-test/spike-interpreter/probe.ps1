# Spike probe (decision 40). Test material, not kit. Windows PowerShell 5.1 compatible.
# Called by every candidate hook in .claude/settings.json with the candidate's name.
# Appends one row to probe-log.csv: time, candidate, PowerShell version and edition, ms from the
# interpreter's start to this line, execution policy, tool, command, verdict.
# Blocks (exit 2) only the sentinel command: echo SPIKE-BLOCK. Everything else is allowed.
param([string]$Candidate = '?')
$ErrorActionPreference = 'Stop'
$t1 = [DateTime]::UtcNow
try {
    $raw = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.UTF8Encoding]::new($false)).ReadToEnd()
    $cmd = ''; $tool = ''
    try { $j = $raw | ConvertFrom-Json; $cmd = [string]$j.tool_input.command; $tool = [string]$j.tool_name } catch { $cmd = '(unreadable input)' }
    # Start time: the launcher's, when it handed over (KIT_T0), else this process's.
    $t0 = if ($env:KIT_T0) { [DateTime]::new([long]$env:KIT_T0, [DateTimeKind]::Utc) } else { (Get-Process -Id $PID).StartTime.ToUniversalTime() }
    $ms = [int]($t1 - $t0).TotalMilliseconds
    $block = $cmd.Trim() -eq 'echo SPIKE-BLOCK'
    $row = '{0},{1},{2},{3},{4},{5},{6},"{7}",{8}' -f (Get-Date -Format s), $Candidate, $PSVersionTable.PSVersion, $PSVersionTable.PSEdition, $ms,
        (Get-ExecutionPolicy), $tool, ($cmd -replace '"', "'"), $(if ($block) { 'BLOCK' } else { 'allow' })
    $log = Join-Path $PSScriptRoot 'probe-log.csv'
    if (-not (Test-Path -LiteralPath $log)) { try { [IO.File]::AppendAllText($log, "time,candidate,ps_version,edition,ms,exec_policy,tool,command,verdict`r`n") } catch { } }
    for ($i = 0; $i -lt 40; $i++) { try { [IO.File]::AppendAllText($log, $row + "`r`n"); break } catch { Start-Sleep -Milliseconds 50 } }   # hooks run in parallel
    if ($block) { [Console]::Error.WriteLine("[spike] candidate $Candidate blocked the sentinel (PowerShell $($PSVersionTable.PSVersion))."); exit 2 }
    exit 0
}
catch {
    [Console]::Error.WriteLine("[spike] candidate $Candidate could not run its probe: $($_.Exception.Message)")
    exit 2
}
