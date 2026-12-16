#requires -Version 7.0
# Direct tests of .claude/scripts/verify.ps1 in -Plan mode. FAKE inputs only: no model, no network, no dotnet run,
# and never the real repo.
#   pwsh -NoProfile -File .claude/scripts/tests/verify.tests.ps1          (add -ShowAll to list passing cases too)
# Builds a throwaway git repo in the temp folder, runs the script in it, prints pass/fail counts, deletes the repo.
param([switch]$ShowAll)
$ErrorActionPreference = 'Stop'
$Script = Join-Path (Split-Path $PSScriptRoot -Parent) 'verify.ps1'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$root = Join-Path ([IO.Path]::GetTempPath()) ('kit-verify-tests-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$Proj = Join-Path $root 'repo'
$rows = [Collections.Generic.List[object]]::new()

function Write-Fixture([string]$Rel, [string]$Text = 'x') {
    $p = Join-Path $Proj $Rel
    New-Item -ItemType Directory -Force -Path (Split-Path $p -Parent) | Out-Null
    [IO.File]::WriteAllText($p, $Text, [Text.UTF8Encoding]::new($false))
}
function Invoke-Verify([string]$Platform = 'other', [string]$Dir = $Proj) {
    Push-Location $Dir
    try { $res = & pwsh -NoProfile -NonInteractive -File $Script -Plan -Platform $Platform 2>&1; $code = $LASTEXITCODE } finally { Pop-Location }
    $out = @($res | ForEach-Object { "$_" })
    return [pscustomobject]@{ Code = $code; Text = ($out -join "`n") }
}
function Add-Row([string]$Name, [bool]$Ok, [string]$Actual = '') {
    $rows.Add([pscustomobject]@{ ok = $(if ($Ok) { 'PASS' } else { 'FAIL' }); case = $Name; actual = $(if ($Ok) { '' } else { $Actual }) })
}
function Test-Case([string]$Name, $Run, [int]$Code, [string[]]$Has = @(), [string[]]$Lacks = @()) {
    $ok = $Run.Code -eq $Code
    foreach ($h in $Has) { if ($Run.Text -notmatch $h) { $ok = $false } }
    foreach ($l in $Lacks) { if ($Run.Text -match $l) { $ok = $false } }
    Add-Row $Name $ok "exit $($Run.Code): $($Run.Text -replace "`n", ' | ')"
}
function Reset-Repo { git -C $Proj checkout -q -- . 2>$null; git -C $Proj clean -qfd 2>$null }

try {
    New-Item -ItemType Directory -Force -Path $Proj | Out-Null
    git -C $Proj init -q -b feature/x; if ($LASTEXITCODE) { throw 'git init failed' }
    Write-Fixture 'Phoenix.sln'
    Write-Fixture 'Phoneix.API/Controllers/C.cs' 'class C { }'
    Write-Fixture 'PhoenixRepository/BLL/OrderDetailsBLL.cs' 'class O { }'
    Write-Fixture 'PhoenixWin/Views/F.cs' 'class F { }'
    Write-Fixture 'Phoenix.EFCore/Customer.cs' 'class Cu { }'
    Write-Fixture 'Phoenix.EFCore/CompiledModel/CustomerEntityType.cs' 'class E { }'
    Write-Fixture 'PhoenixRepository/Assets/DB/1_DBObjects.sql' 'GO'
    Write-Fixture 'Phoenix.xUnitTest/UnitTest1.cs' 'class U { }'
    git -C $Proj add -A; git -C $Proj -c user.email=t@t -c user.name=t commit -qm init; if ($LASTEXITCODE) { throw 'commit failed' }

    Test-Case 'clean repo: nothing uncommitted, WSL build plan' (Invoke-Verify) 0 @('nothing uncommitted', 'PLAN  build     dotnet build Phoneix\.API/Phoenix\.API\.csproj', 'SKIP  pricing   no C# file changed', 'PLAN only')
    Test-Case 'Windows: the whole solution' (Invoke-Verify 'windows') 0 @('dotnet build Phoenix\.sln') @('Phoneix\.API/Phoenix\.API\.csproj')
    Test-Case 'template-only test project: tests skipped' (Invoke-Verify 'windows') 0 @('SKIP  tests     Phoenix\.xUnitTest has no real tests')

    Write-Fixture 'PhoenixWin/Views/F.cs' 'class F { int x; }'
    Test-Case 'WSL: desktop change is a NOTE, pricing planned' (Invoke-Verify) 0 @('NOTE  build     PhoenixWin \(desktop app\) changed but is not built here', 'PLAN  pricing')
    Test-Case 'Windows: no "not built here" note' (Invoke-Verify 'windows') 0 @('PLAN  pricing') @('not built here')
    Reset-Repo

    Write-Fixture 'PhoenixRepository/Assets/DB/1_DBObjects.sql' 'GO -- edited'
    Test-Case 'edited released script fails' (Invoke-Verify) 1 @('FAIL  scripts   PhoenixRepository/Assets/DB/1_DBObjects\.sql is a released script', 'verify: FAIL')
    Reset-Repo

    Write-Fixture 'PhoenixRepository/Assets/DB/Upgrade_X.sql' 'PRINT 1'
    Test-Case 'new upgrade script is a NOTE, not a fail' (Invoke-Verify) 0 @('NOTE  scripts   PhoenixRepository/Assets/DB/Upgrade_X\.sql is new: not run by Claude') @('FAIL')
    Reset-Repo

    Write-Fixture 'Phoenix.EFCore/Customer.cs' 'class Cu { string P; }'
    Test-Case 'EF entity change: regenerate note' (Invoke-Verify) 0 @('NOTE  EF model  1 EF file\(s\) changed: regenerate') @('CompiledModel/ was edited')
    Reset-Repo

    Write-Fixture 'Phoenix.EFCore/CompiledModel/CustomerEntityType.cs' 'class E { int y; }'
    Test-Case 'hand-edited CompiledModel fails' (Invoke-Verify) 1 @('FAIL  EF model  CompiledModel/ was edited by hand')
    Reset-Repo

    Write-Fixture '.claude/notes.md' 'kit file'
    Test-Case 'kit files are not part of the change' (Invoke-Verify) 0 @('nothing uncommitted')
    Reset-Repo

    Write-Fixture 'Phoenix.xUnitTest/PricingTests.cs' 'class P { }'
    Test-Case 'Windows with a real test file: tests planned' (Invoke-Verify 'windows') 0 @('PLAN  tests     dotnet test Phoenix\.xUnitTest')
    Test-Case 'WSL with a real test file: tests skipped, Windows only' (Invoke-Verify) 0 @('SKIP  tests     Phoenix\.xUnitTest targets Windows')
    Reset-Repo

    Test-Case 'not the repo root: exit 2' (Invoke-Verify 'other' (Join-Path $Proj 'PhoenixWin')) 2 @('run it from the repo root')
}
finally {
    if (Test-Path $root) { Remove-Item $root -Recurse -Force }
}

$failed = @($rows | Where-Object ok -eq 'FAIL')
if ($ShowAll) { $rows | Format-Table -AutoSize | Out-String -Width 220 | Write-Output }
elseif ($failed.Count) { $failed | Format-Table -AutoSize -Wrap | Out-String -Width 220 | Write-Output }
"verify tests: $($rows.Count - $failed.Count) passed, $($failed.Count) failed"
if ($failed.Count) { exit 1 }
