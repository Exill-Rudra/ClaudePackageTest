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

    # audit: a new column on a table with log triggers must reach both triggers and the log table
    Write-Fixture 'PhoenixRepository/Assets/DB/1_DBObjects.sql' "CREATE Trigger [dbo].[TRG_Customers_log]`nON [dbo].[Customers]`nAS select 1`nGO`nCREATE TRIGGER [dbo].[TRG_Customers_Log_Delete]`nON [dbo].[Customers]`nAS select 1`nGO`n"
    git -C $Proj -c user.email=t@t -c user.name=t commit -qam triggers; if ($LASTEXITCODE) { throw 'commit failed' }
    $new = 'PhoenixRepository/Assets/DB/Upgrade_X.sql'
    $add = "IF COL_LENGTH('dbo.Customers','Courier') IS NULL`n  ALTER TABLE [dbo].[Customers] ADD [Courier] NVARCHAR(50) NULL;`nGO`n"
    $log = "ALTER TABLE dbo.Customers_Log ADD Courier nvarchar(50) NULL;`nGO`n"
    $upd = "CREATE OR ALTER TRIGGER [dbo].[TRG_Customers_log] ON dbo.Customers AFTER UPDATE AS`n INSERT Customers_Log(ID, Courier) SELECT ID, Courier FROM deleted`nGO`n"
    $del = "CREATE OR ALTER TRIGGER dbo.TRG_Customers_Log_Delete ON dbo.Customers AFTER DELETE AS`n INSERT Customers_Log(ID, Courier) SELECT ID, Courier FROM deleted`nGO`n"
    Write-Fixture $new ($add + $log + $upd + $del)
    Test-Case 'audit: triggers and log table covered' (Invoke-Verify) 0 @('PASS  audit     Customers\.Courier: the script covers TRG_Customers_log, TRG_Customers_Log_Delete, Customers_Log \(not run\)') @('FAIL')
    Write-Fixture $new $add
    Test-Case 'audit: all three missing' (Invoke-Verify) 1 @('FAIL  audit     Customers\.Courier is not in TRG_Customers_log, TRG_Customers_Log_Delete, Customers_Log')
    Write-Fixture $new ($add + $log + $upd + ($del -replace 'Courier', 'Name'))
    Test-Case 'audit: one trigger without the column' (Invoke-Verify) 1 @('Customers\.Courier is not in TRG_Customers_Log_Delete: add')
    Write-Fixture $new ($add + $log + $upd + ($del -replace ' INSERT', ' -- INSERT'))
    Test-Case 'audit: a commented-out line does not count' (Invoke-Verify) 1 @('is not in TRG_Customers_Log_Delete: add')
    Write-Fixture $new $add; Write-Fixture 'PhoenixRepository/Assets/DB/Upgrade_X_Log.sql' $log; Write-Fixture 'PhoenixRepository/Assets/DB/Upgrade_X_Trg.sql' ($upd + $del)
    Test-Case 'audit: spread over several new scripts' (Invoke-Verify) 0 @('PASS  audit') @('FAIL')
    Reset-Repo
    # the EF model lists TRG_<Table>_Audit: the old pair is gone from the live table
    $ef = 'Phoenix.EFCore/Innovation2Entities.cs'
    Write-Fixture $ef 'tb.HasTrigger("TRG_Customers_Audit");'; git -C $Proj add -A; git -C $Proj -c user.email=t@t -c user.name=t commit -qm model; if ($LASTEXITCODE) { throw 'commit failed' }
    Write-Fixture $new $add
    Test-Case 'audit: live _Audit trigger is a NOTE, the old pair is not asked for' (Invoke-Verify) 0 @('NOTE  audit     Customers\.Courier: the table is audited by TRG_Customers_Audit, whose SQL is not in the repo') @('FAIL', 'TRG_Customers_log')
    Write-Fixture $new ($add + $log + $upd + $del)
    Test-Case 'audit: bringing the old pair back fails' (Invoke-Verify) 1 @('FAIL  audit     Customers\.Courier: the script brings back TRG_Customers_log, TRG_Customers_Log_Delete, which')
    Write-Fixture $new ($add + ($upd -replace 'TRG_Customers_log', 'TRG_Customers_Audit'))
    Test-Case 'audit: the live trigger with the column passes' (Invoke-Verify) 0 @('PASS  audit     Customers\.Courier: the script covers TRG_Customers_Audit \(not run\)') @('FAIL', 'NOTE  audit')
    Write-Fixture $ef 'tb.HasTrigger("TRG_Customers_Audit"); tb.HasTrigger("TRG_Customers_log"); tb.HasTrigger("TRG_Customers_Log_Delete");'
    Write-Fixture $new $add
    Test-Case 'audit: a table with both kinds needs both' (Invoke-Verify) 1 @('FAIL  audit     Customers\.Courier is not in TRG_Customers_log', 'NOTE  audit .*TRG_Customers_Audit')
    Write-Fixture $ef 'tb.HasTrigger("TRG_Customers_Log_Audit");'
    Test-Case 'audit: a live _Log_Audit trigger counts too' (Invoke-Verify) 0 @('NOTE  audit .*audited by TRG_Customers_Log_Audit, whose') @('FAIL')
    Write-Fixture $ef 'entity.ToTable("Customers");'
    Test-Case 'audit: silent when the model lists no audit trigger' (Invoke-Verify) 0 @('is new: not run') @('audit')
    Write-Fixture $new ($add + $log + $upd)
    Test-Case 'audit: and the old one still may not come back' (Invoke-Verify) 1 @('FAIL  audit     Customers\.Courier: the script brings back TRG_Customers_log, which')
    Reset-Repo
    Write-Fixture $new "ALTER TABLE dbo.Couriers ADD Code int NULL, [Name] varchar(9);`nALTER TABLE dbo.Customers ADD CONSTRAINT DF_C DEFAULT (0) FOR ID;`nGO`n"
    Test-Case 'audit: silent for a table without log triggers, and for a constraint' (Invoke-Verify) 0 @('is new: not run') @('audit')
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
