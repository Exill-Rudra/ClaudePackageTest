#requires -Version 7.0
# Direct tests of .claude/scripts/sql-refs.ps1. FAKE inputs only: no model, no network, and never the real repo.
#   pwsh -NoProfile -File .claude/scripts/tests/sql-refs.tests.ps1          (add -ShowAll to list passing cases too)
# Builds a throwaway git repo in the temp folder, runs the script in it, prints pass/fail counts, deletes the repo.
param([switch]$ShowAll)
$ErrorActionPreference = 'Stop'
$Script = Join-Path (Split-Path $PSScriptRoot -Parent) 'sql-refs.ps1'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$root = Join-Path ([IO.Path]::GetTempPath()) ('kit-sqlrefs-tests-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$Proj = Join-Path $root 'repo'
$rows = [Collections.Generic.List[object]]::new()
$Needle = 'Needle-FAKE'

function Write-Fixture([string]$Rel, [string]$Text, [string]$Encoding = 'utf8NoBOM') {
    $p = Join-Path $Proj $Rel
    New-Item -ItemType Directory -Force -Path (Split-Path $p -Parent) | Out-Null
    if ($Encoding -eq 'utf16') { [IO.File]::WriteAllText($p, $Text, [Text.UnicodeEncoding]::new($false, $true)) }
    else { [IO.File]::WriteAllText($p, $Text, [Text.UTF8Encoding]::new($false)) }
}
function Invoke-Script([string[]]$ScriptArgs = @(), [string]$Dir = $Proj) {
    Push-Location $Dir
    try { $res = & pwsh -NoProfile -NonInteractive -File $Script @ScriptArgs 2>&1; $code = $LASTEXITCODE } finally { Pop-Location }
    $out = @($res | Where-Object { $_ -isnot [Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
    $err = (@($res | Where-Object { $_ -is [Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join "`n")
    return [pscustomobject]@{ Code = $code; Out = $out; Text = ($out -join "`n"); Err = $err }
}
function Add-Row([string]$Name, [bool]$Ok, [string]$Actual = '') {
    $rows.Add([pscustomobject]@{ ok = $(if ($Ok) { 'PASS' } else { 'FAIL' }); case = $Name; actual = $(if ($Ok) { '' } else { $Actual }) })
}
function Test-Row($Run, [string]$Pattern) { [bool](@($Run.Out | Select-Object -Skip 1) -match $Pattern).Count }
function Get-Snapshot { (Get-ChildItem $Proj -Recurse -Force -File | Sort-Object FullName | ForEach-Object { "$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n" }

$Db = 'PhoenixRepository/Assets/DB'
try {
    New-Item -ItemType Directory -Force -Path $Proj | Out-Null
    git -C $Proj init -q -b feature/x; if ($LASTEXITCODE) { throw 'git init failed' }
    Write-Fixture "$Db/1_DBObjects.sql" @"
CREATE TABLE [dbo].[Invoices] ( [ID] int, [Tracking] nvarchar(50) )
GO
ALTER TABLE [dbo].[Invoices]
    ADD CONSTRAINT [DF_X] DEFAULT (0) FOR [ID];
GO
CREATE NONCLUSTERED INDEX [IX_Invoices_ID]
    ON [dbo].[Invoices]([ID] ASC);
GO
PRINT N'Creating Procedure [dbo].[GetSage]...';
GO
CREATE PROCEDURE [dbo].[GetSage] @Tracking nvarchar(50) as
begin
  -- Invoices in a comment: $Needle
  select i.ID, i.Tracking from dbo.Invoices i -- $Needle
  where i.ID > 0 and exists (select 1 from [dbo].[Invoices])
end
GO
CREATE PROCEDURE [dbo].[Other] as
  select 1 from InvoicesArchive; exec dbo.GetSage @Tracking = 'x'
GO
CREATE PROCEDURE [dbo].[WithTemp] as
  CREATE TABLE #t ( ID int )
  insert #t select ID from Invoices
GO
sp_rename 'Invoices.Old', 'Tracking'
GO
CREATE PROCEDURE [dbo].[LongProc] as
$((1..305 | ForEach-Object { '  select 1' }) -join "`n")
GO
$((@('CREATE', 'ALTER', 'ALTER') | ForEach-Object { "$_ PROCEDURE [dbo].[BigProc] as`n" + ((1..249 | ForEach-Object { '  select 2' }) -join "`n") + "`nGO" }) -join "`n")
"@ 'utf16'
    Write-Fixture "$Db/3.2_DataSeed.sql" "CREATE VIEW [dbo].[vInv] as`n  select ID from Invoices -- $Needle`nGO`n"
    Write-Fixture "$Db/sub/Nested.sql" "CREATE VIEW [dbo].[vNested] as select ID from Invoices`nGO`n"
    Write-Fixture 'Bll/Invoices.cs' "class Invoices { } // $Needle"
    $canLink = -not $IsWindows
    if ($canLink) {
        $out = Join-Path $root 'outside'; New-Item -ItemType Directory -Force -Path $out | Out-Null
        [IO.File]::WriteAllText((Join-Path $out 'linked.sql'), "CREATE VIEW [dbo].[vLinked] as select ID from Invoices -- $Needle`nGO`n")
        New-Item -ItemType SymbolicLink -Path (Join-Path $Proj "$Db/linked.sql") -Target (Join-Path $out 'linked.sql') | Out-Null
    }
    git -C $Proj add -A; git -C $Proj -c user.name=test -c user.email=test@test.invalid commit -qm init
    if ($LASTEXITCODE) { throw 'git commit failed' }

    $before = Get-Snapshot
    $r = Invoke-Script @('-Name', 'Invoices')
    Add-Row 'runs, exit 0' ($r.Code -eq 0 -and -not $r.Err) "exit$($r.Code) $($r.Err)"
    Add-Row 'header: name, commit, counts' ($r.Out[0] -match '^sql-refs Invoices @ [0-9a-f]{7,}  defines 1, alters 1, references 5 ') $r.Out[0]
    Add-Row 'CREATE TABLE: defines (UTF-16)' (Test-Row $r "^  defines +table +Invoices › $Db/1_DBObjects\.sql:1  \(1 line\)$") $r.Text
    Add-Row 'ALTER TABLE: alters' (Test-Row $r "^  alters +table +Invoices › $Db/1_DBObjects\.sql:3  ") $r.Text
    Add-Row 'index on the table: references' (Test-Row $r "^  references index +IX_Invoices_ID › $Db/1_DBObjects\.sql:7  \(1 line\)$") $r.Text
    Add-Row 'proc: first matching line, comment skipped, 2 lines' (Test-Row $r "^  references proc +GetSage › $Db/1_DBObjects\.sql:14  \(2 lines\)$") $r.Text
    Add-Row 'UTF-8 seed view found' (Test-Row $r "^  references view +vInv › $Db/3\.2_DataSeed\.sql:2  \(1 line\)$") $r.Text
    Add-Row 'outside any object: (script)' (Test-Row $r "^  references \(script\) +\(script\) › $Db/1_DBObjects\.sql:25  ") $r.Text
    Add-Row '#temp table inside a proc stays in the proc' ((Test-Row $r "^  references proc +WithTemp › $Db/1_DBObjects\.sql:23  \(1 line\)$") -and $r.Text -notmatch '#t') $r.Text
    Add-Row 'whole word, PRINT, subfolder, .cs: not listed' ($r.Text -notmatch '› Other |vNested|Invoices\.cs') $r.Text
    if ($canLink) { Add-Row 'symbolic link skipped' ($r.Text -notmatch 'vLinked') $r.Text } else { Add-Row 'symlink check skipped (Windows)' $true }
    Add-Row 'never prints a needle or SQL text' ($r.Text + $r.Err -notmatch "$([regex]::Escape($Needle))|select|nvarchar") 'SQL text printed'
    $bad = @($r.Out | Select-Object -Skip 1 | Where-Object { $_ -notmatch '^  (defines|alters|references) +\S+ +\S+ › \S+:\d+  \(\d+ lines?\)$' })
    Add-Row 'every row is kind, type, object › path:line (n lines)' ($bad.Count -eq 0) ($bad -join ' | ')
    Add-Row 'writes nothing' ((Get-Snapshot) -eq $before) 'files changed'

    $p = Invoke-Script @('-Name', 'GetSage')
    Add-Row 'proc: defines once, called by another proc, PRINT skipped' ($p.Out[0] -match 'defines 1, alters 0, references 1 ' -and (Test-Row $p "^  references proc +Other › $Db/1_DBObjects\.sql:19  ")) $p.Text
    $c = Invoke-Script @('-Name', 'tracking')
    Add-Row 'column, case ignored; @variable does not match' ($c.Out[0] -match 'defines 0, alters 0, references 3 ' -and (Test-Row $c "^  references proc +GetSage › $Db/1_DBObjects\.sql:14  \(1 line\)$")) $c.Text
    $n = Invoke-Script @('-Name', 'NoSuchThing')
    Add-Row 'nothing found: exit 0, header only' ($n.Code -eq 0 -and $n.Out.Count -eq 1 -and $n.Out[0] -match 'defines 0, alters 0, references 0') "exit$($n.Code) $($n.Text)"

    # -Definition: one object's text, 1_DBObjects.sql only
    $d = Invoke-Script @('-Definition', 'GetSage')
    $body = @($d.Out | Select-Object -Skip 2)
    Add-Row 'definition: header, one object, from its CREATE line' ($d.Code -eq 0 -and $d.Out[0] -match '^sql-refs -Definition GetSage @ [0-9a-f]{7,}  objects 1 ' -and $d.Out[1] -eq "--- $Db/1_DBObjects.sql:11") $d.Text
    Add-Row 'definition: line-numbered, ends before GO (UTF-16)' ($body.Count -eq 6 -and $body[0] -match '^ +11  CREATE PROCEDURE \[dbo\]\.\[GetSage\] @Tracking nvarchar\(50\) as$' -and $body[-1] -match '^ +16  end$') $d.Text
    $d = Invoke-Script @('-Definition', 'invoices')
    Add-Row 'definition: CREATE and ALTER of a table, not its index' ($d.Out[0] -match 'objects 2 ' -and ($d.Out -ccontains "--- $Db/1_DBObjects.sql:1") -and ($d.Out -ccontains "--- $Db/1_DBObjects.sql:3") -and $d.Text -notmatch 'IX_Invoices') $d.Text
    $d = Invoke-Script @('-Definition', 'WithTemp')
    Add-Row 'definition: #temp table stays inside the proc' ($d.Text -match '(?m)^ +22  +CREATE TABLE #t' -and $d.Text -match '(?m)^ +23  +insert #t') $d.Text
    $d = Invoke-Script @('-Definition', 'vInv')
    Add-Row 'definition: never read from seed or other files' ($d.Code -eq 0 -and $d.Out.Count -eq 1 -and $d.Out[0] -match 'objects 0 ' -and $d.Text -notmatch $Needle) $d.Text
    $d = Invoke-Script @('-Definition', 'LongProc')
    Add-Row 'definition: at most 300 lines, rest counted' (@($d.Out | Where-Object { $_ -match '^ +\d+  ' }).Count -eq 300 -and $d.Out[-1] -eq '  … 6 more lines not shown') "$($d.Out.Count) $($d.Out[-1])"
    $d = Invoke-Script @('-Definition', 'BigProc')
    $shown = @($d.Out | Where-Object { $_ -match '^ +\d+  ' }).Count
    Add-Row 'definition: 600 lines in total, then "narrow the name"' ($d.Out[0] -match 'objects 3 ' -and $shown -eq 600 -and @($d.Out -like '--- *').Count -eq 3 -and $d.Out[-1] -match '^  … stopped at 600 lines in total; 150 more lines of BigProc not shown\. Narrow the name') "$shown $($d.Out[-1])"
    $d = Invoke-Script @('-Name', 'Invoices', '-Definition', 'Invoices')
    Add-Row 'both -Name and -Definition: exit 2' ($d.Code -eq 2 -and -not $d.Out) "exit$($d.Code)"
    $d = Invoke-Script @('-Definition', 'a;b')
    Add-Row 'definition, bad name: exit 2, no output' ($d.Code -eq 2 -and -not $d.Out) "exit$($d.Code)"
    Add-Row 'definition writes nothing' ((Get-Snapshot) -eq $before) 'files changed'

    # Several names in one call: the same output as one call each, one after another.
    foreach ($mode in '-Name', '-Definition') {
        $each = @(foreach ($id in 'Invoices', 'GetSage', 'NoSuchThing') { (Invoke-Script @($mode, $id)).Out })
        $m = Invoke-Script @($mode, 'Invoices', 'GetSage', 'NoSuchThing')
        Add-Row "$mode, several names: the same as one call each" ($m.Code -eq 0 -and $m.Text -ceq ($each -join "`n")) $m.Text
    }
    $m = Invoke-Script @('-Definition', 'BigProc', 'GetSage')
    Add-Row 'definition, several names: the 600-line limit is for the whole call' (@($m.Out | Where-Object { $_ -match '^ +\d+  ' }).Count -eq 600 -and $m.Out[-1] -match 'more lines of GetSage not shown') $m.Out[-1]
    $m = Invoke-Script @('-Name', 'Invoices', 'a;b')
    Add-Row 'several names, one bad: exit 2, no output' ($m.Code -eq 2 -and -not $m.Out) "exit$($m.Code)"
    $m = Invoke-Script @('-Name', 'a1', 'a2', 'a3', 'a4', 'a5', 'a6')
    Add-Row 'more than 5 names: exit 2' ($m.Code -eq 2 -and $m.Err -match 'at most 5 names') "exit$($m.Code)"

    foreach ($bn in @('a;b', 'x y', 'a--b', 'dbo.Invoices', '1abc', "Inv`nx", "Invoices`n", ('a' * 129))) {
        $b = Invoke-Script @('-Name', $bn)
        Add-Row "bad name '$($bn.Substring(0, [Math]::Min(12, $bn.Length)) -replace "`n", '\n')': exit 2, no output" ($b.Code -eq 2 -and -not $b.Out -and $b.Err -match '^sql-refs: could not run') "exit$($b.Code)"
    }
    $b = Invoke-Script @()
    Add-Row 'no -Name: exit 2' ($b.Code -eq 2 -and -not $b.Out) "exit$($b.Code)"
    $s = Invoke-Script @('-Name', 'Invoices') (Join-Path $Proj 'Bll')
    Add-Row 'not the repo root: exit 2' ($s.Code -eq 2 -and -not $s.Out) "exit$($s.Code)"
}
finally {
    if (Test-Path $root) { Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue }
}

$show = if ($ShowAll) { $rows } else { $rows | Where-Object ok -eq 'FAIL' }
if ($show) { $show | Format-Table ok, case, actual -AutoSize -Wrap | Out-String -Width 250 }
$failed = @($rows | Where-Object ok -eq 'FAIL').Count
"sql-refs tests         $($rows.Count - $failed) pass, $failed fail"
"TOTAL                  $($rows.Count - $failed) of $($rows.Count) pass"
exit $(if ($failed) { 1 } else { 0 })
