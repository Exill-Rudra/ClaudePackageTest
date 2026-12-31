# time-hooks: how long one kit hook call takes on this machine, started exactly as settings.json starts it
# (a new pwsh process running kit-run.ps1 with the hook JSON on stdin). Prints the median and the slowest of N calls
# per hook, in milliseconds. FAKE inputs only; reads nothing outside the kit; writes nothing. Run from the repo root:
#   pwsh -NoProfile -File .claude/hooks/tests/time-hooks.ps1
param([int]$N = 10)
$ErrorActionPreference = 'Stop'
$kitRun = [IO.Path]::Combine((Get-Location).ProviderPath, '.claude', 'hooks', 'kit-run.ps1')
if (-not [IO.File]::Exists($kitRun)) { [Console]::Error.WriteLine('time-hooks: run it from the repo root'); exit 2 }
$cwd = (Get-Location).ProviderPath
$cases = @(
    @{ Hook = 'guard-paths';    Name = 'Read a .cs file';      Json = @{ tool_name = 'Read'; tool_input = @{ file_path = 'PhoenixWin/Program.cs' } } },
    @{ Hook = 'guard-paths';    Name = 'Grep *.cs';            Json = @{ tool_name = 'Grep'; tool_input = @{ pattern = 'DispatchID'; glob = '*.cs' } } },
    @{ Hook = 'guard-commands'; Name = 'Bash git status';      Json = @{ tool_name = 'Bash'; tool_input = @{ command = 'git status --short' } } },
    @{ Hook = 'guard-commands'; Name = 'Bash sed -n of a file'; Json = @{ tool_name = 'Bash'; tool_input = @{ command = 'f=PhoenixWin/Program.cs; sed -n 1,20p $f' } } }
)
"time-hooks: $N calls per hook in $cwd"
foreach ($c in $cases) {
    $c.Json.cwd = $cwd; $c.Json.permission_mode = 'default'; $c.Json.session_id = 'time-hooks'
    $json = ConvertTo-Json $c.Json -Compress -Depth 5
    $ms = @(); $codes = @()
    for ($i = 0; $i -lt $N; $i++) {
        $psi = New-Object Diagnostics.ProcessStartInfo 'pwsh'
        $psi.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command `"try { & '$kitRun' $($c.Hook); exit `$LASTEXITCODE } catch { exit 2 }`""
        $psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $psi.WorkingDirectory = $cwd
        $psi.EnvironmentVariables['CLAUDE_PROJECT_DIR'] = $cwd
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $p = [Diagnostics.Process]::Start($psi)
        $p.StandardInput.Write($json); $p.StandardInput.Close()
        [void]$p.StandardOutput.ReadToEnd(); [void]$p.StandardError.ReadToEnd(); $p.WaitForExit()
        $sw.Stop(); $ms += [int]$sw.Elapsed.TotalMilliseconds; $codes += $p.ExitCode
    }
    $sorted = @($ms | Sort-Object)
    $median = $sorted[[int][Math]::Floor($sorted.Count / 2)]
    '{0,-15} {1,-24} median {2,5} ms   slowest {3,5} ms   exit {4}' -f $c.Hook, $c.Name, $median, $sorted[-1], (($codes | Sort-Object -Unique) -join ',')
}
