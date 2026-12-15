#requires -Version 7.0
# kit-check: the kit's release gate. Run from the repo root, in a clean PowerShell 7 (no inherited env), e.g.
#   env -i HOME="$HOME" PATH="$PATH" pwsh -NoProfile -File .claude/scripts/kit-check.ps1        (WSL / Linux)
#   pwsh -NoProfile -File .claude/scripts/kit-check.ps1                                          (Windows)
# Runs, in order: the hook suite, every scripts/tests/*.tests.ps1, pricing-copies -Check, notes-check -Check and the
# CLAUDE.md size (at most 11,500 characters, about 3,000 tokens: it loads into every session). One PASS/FAIL line each plus a total; exit 1 if any step fails.
# Nothing is mirrored or released unless this passes (install.md). Read-only on the repo: the test suites build their
# own throwaway repos in the temp folder.
param([int]$MaxHandbookChars = 11500)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$kit = Split-Path $PSScriptRoot -Parent
$top = & git rev-parse --show-toplevel 2>$null
if ($LASTEXITCODE -ne 0 -or [IO.Path]::GetFullPath($top).TrimEnd('/', '\') -ne [IO.Path]::GetFullPath($PWD.Path).TrimEnd('/', '\')) {
    [Console]::Error.WriteLine('kit-check: run it from the repo root'); exit 2
}
$steps = [Collections.Generic.List[object]]::new()
$steps.Add(@{ Name = 'hook suite'; File = (Join-Path $kit 'hooks/tests/run-tests.ps1'); Args = @() })
foreach ($t in (Get-ChildItem (Join-Path $PSScriptRoot 'tests') -Filter '*.tests.ps1' | Sort-Object Name)) {
    $steps.Add(@{ Name = $t.BaseName; File = $t.FullName; Args = @() })
}
$steps.Add(@{ Name = 'pricing-copies -Check'; File = (Join-Path $PSScriptRoot 'pricing-copies.ps1'); Args = @('-Check') })
$steps.Add(@{ Name = 'notes-check -Check'; File = (Join-Path $PSScriptRoot 'notes-check.ps1'); Args = @('-Check') })

$fail = 0
foreach ($s in $steps) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $out = & pwsh -NoProfile -NonInteractive -File $s.File @($s.Args) 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE; $sw.Stop()
    $last = @($out | Where-Object { $_ -match 'TOTAL|passed|pass,|OK,|copies|MISSING' } | Select-Object -Last 1)
    if (-not $last) { $last = @($out | Where-Object { $_.Trim() } | Select-Object -Last 1) }
    $ok = ($code -eq 0)
    if (-not $ok) { $fail++ }
    '{0,-4}  {1,-24} {2,6:n0} s  {3}' -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $s.Name, $sw.Elapsed.TotalSeconds, ("$last".Trim() -replace '\s+', ' ')
    if (-not $ok) { $out | Where-Object { $_ -match '^FAIL|MISSING|error' } | Select-Object -First 15 | ForEach-Object { "        $_" } }
}
$n = [IO.File]::ReadAllText((Join-Path $kit 'CLAUDE.md')).Length
$ok = $n -le $MaxHandbookChars
if (-not $ok) { $fail++ }
'{0,-4}  {1,-24} {2,6} s  {3} characters (limit {4})' -f $(if ($ok) { 'PASS' } else { 'FAIL' }), 'CLAUDE.md size', '0', $n, $MaxHandbookChars
"kit-check: $($steps.Count + 1 - $fail) of $($steps.Count + 1) steps pass"
if ($fail) { exit 1 }
exit 0
