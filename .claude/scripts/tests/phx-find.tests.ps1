#requires -Version 7.0
# Direct tests of .claude/scripts/phx-find.ps1. FAKE inputs only: no model, no network, and never the real repo.
#   pwsh -NoProfile -File .claude/scripts/tests/phx-find.tests.ps1          (add -ShowAll to list passing cases too)
# Builds a throwaway git repo in the temp folder, runs the script in it, prints pass/fail counts, deletes the repo.
param([switch]$ShowAll)
$ErrorActionPreference = 'Stop'
$Script = Join-Path (Split-Path $PSScriptRoot -Parent) 'phx-find.ps1'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$root = Join-Path ([IO.Path]::GetTempPath()) ('kit-phxfind-tests-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$Proj = Join-Path $root 'repo'
$rows = [Collections.Generic.List[object]]::new()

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
function Get-Snapshot { (Get-ChildItem $Proj -Recurse -Force -File | Where-Object FullName -notmatch '[\\/]\.git[\\/]' | Sort-Object FullName | ForEach-Object { "$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n" }

$Db = 'PhoenixRepository/Assets/DB'
try {
    New-Item -ItemType Directory -Force -Path $Proj | Out-Null
    git -C $Proj init -q -b feature/x; if ($LASTEXITCODE) { throw 'git init failed' }
    Write-Fixture 'PhoenixRepository/BLL/BandBLL.cs' "class BandBLL {`n  void Read(Band b) { var x = b.FlatFake == true; }`n  void Save(Band b) { b.FlatFake = true; }`n}`n"
    Write-Fixture 'Phoenix.EFCore/Band.cs' "public class Band { public bool FlatFake { get; set; } }`n"
    Write-Fixture 'Phoenix.EFCore/CompiledModel/BandEntityType.cs' "// FlatFake generated`n"
    Write-Fixture 'PhoenixWin/Views/BandEdit.cs' "// band.FlatFake = check.Checked;`nvar conn = ""Password=FlatFake"";`n"
    Write-Fixture 'PhoenixWin/Views/BandEdit.Designer.cs' "check.DataBindings.Add(new Binding(""EditValue"", bandBindingSource, ""FlatFake"", true));`nFlatFake.Location = new Point(1, 2);`nitem61.Control = check;`nitem61.Visibility = DevExpress.XtraLayout.Utils.LayoutVisibility.Never;`n"
    Write-Fixture 'PhoenixWin/Views/ShownEdit.Designer.cs' "shown.DataBindings.Add(new Binding(""EditValue"", src, ""FlatFake"", true));`nitem2.Control = shown;`nitem2.Visibility = DevExpress.XtraLayout.Utils.LayoutVisibility.Always;`nother.DataBindings.Add(new Binding(""EditValue"", src, ""FlatFake"", true));`nother.Visible = false;`n"
    Write-Fixture 'PhoenixWin/Properties/Settings.Designer.cs' "// FlatFake in settings`n"
    Write-Fixture 'PhoenixWin/appsettings.json' "{ ""FlatFake"": ""x"" }`n"
    Write-Fixture 'Phoneix.API/Controllers/BandController.cs' "// NextDay route`n"
    Write-Fixture "$Db/1_DBObjects.sql" "CREATE TABLE [dbo].[Bands] (`r`n    [ID] INT NOT NULL,`r`n    [FlatFake] BIT NOT NULL`r`n)`r`nGO`r`nCREATE FUNCTION [dbo].[GetFake](@id int)`r`nreturns decimal`r`nas begin`r`n  return (select 1 from Bands where FlatFake = 1)`r`nend`r`nGO`r`n" 'utf16'
    Write-Fixture "$Db/2_DBObjects.Log.SQL" "CREATE TABLE [dbo].[Bands_Log] (`n    [FlatFake] BIT NOT NULL`n)`nGO`n"
    Write-Fixture "$Db/3.2_DataSeed.sql" "INSERT INTO dbo.Statuses (TypeId, Code, Description) VALUES`n-- Dispatch codes`n(2, 'D1', 'FAKE Next Day Delivery'),`n(2, 'D2', 'FAKE Two Day Delivery');`nGO`nINSERT INTO [dbo].[Users] (Name) VALUES`n('Next Day Person');`nGO`n"
    git -C $Proj add -A; git -C $Proj -c user.name=t -c user.email=t@t.invalid commit -q -m fixture; if ($LASTEXITCODE) { throw 'commit failed' }
    $before = Get-Snapshot

    $r = Invoke-Script @('FlatFake')
    Add-Row 'exit 0 on hits' ($r.Code -eq 0) "$($r.Code) $($r.Err)"
    Add-Row 'header names term and counts' ($r.Out[0] -match '^phx-find "FlatFake" @ \w+: \d+ hits in \d+ layers') $r.Out[0]
    Add-Row 'BLL layer with path:line' ($r.Text -match '(?m)^## BLL / DAL' -and $r.Text -match 'PhoenixRepository/BLL/BandBLL\.cs:3') $r.Text
    Add-Row 'set line comes before read line' ($r.Text.IndexOf('BandBLL.cs:3') -lt $r.Text.IndexOf('BandBLL.cs:2')) $r.Text
    Add-Row 'EF model layer' ($r.Text -match '(?m)^## EF model \(company DB\)' -and $r.Text -match 'Phoenix\.EFCore/Band\.cs:1') $r.Text
    Add-Row 'compiled model counted, not printed' ($r.Text -match 'generated lines, counted only' -and $r.Text -notmatch 'BandEntityType\.cs:') $r.Text
    Add-Row 'designer binding line printed' ($r.Text -match 'BandEdit\.Designer\.cs:1 .*DataBindings') $r.Text
    Add-Row 'hidden bound control flagged (layout item Never)' ($r.Text -match 'BandEdit\.Designer\.cs:1 .*\[control hidden: layout item item61 Visibility = Never\]') $r.Text
    Add-Row 'visible bound control not flagged' ($r.Text -match 'ShownEdit\.Designer\.cs:1 ' -and $r.Text -notmatch 'ShownEdit\.Designer\.cs:1 [^\n]*hidden') $r.Text
    Add-Row 'hidden bound control flagged (Visible = false)' ($r.Text -match 'ShownEdit\.Designer\.cs:4 .*\[control hidden: Visible = false\]') $r.Text
    Add-Row 'designer layout line counted only' ($r.Text -notmatch 'BandEdit\.Designer\.cs:2' -and $r.Text -match 'other designer lines') $r.Text
    Add-Row 'commented-out save line shown' ($r.Text -match 'BandEdit\.cs:1 .*// band\.FlatFake') $r.Text
    Add-Row 'secret-looking line hidden' ($r.Text -match 'BandEdit\.cs:2 +\(text hidden' -and $r.Text -notmatch 'Password=') $r.Text
    Add-Row 'Settings.Designer.cs never searched' ($r.Text -notmatch 'Settings\.Designer\.cs:') $r.Text
    Add-Row 'config file never searched' ($r.Text -notmatch 'appsettings') $r.Text
    Add-Row 'UTF-16 table column with type' ($r.Text -match 'table +Bands › PhoenixRepository/Assets/DB/1_DBObjects\.sql:3 .*\[FlatFake\] BIT NOT NULL') $r.Text
    Add-Row 'UTF-16 function reference' ($r.Text -match 'function GetFake › .*1_DBObjects\.sql:9') $r.Text
    Add-Row 'log DB layer' ($r.Text -match '(?m)^## SQL log DB' -and $r.Text -match 'Bands_Log › .*2_DBObjects\.Log\.SQL:2') $r.Text
    Add-Row 'only .cs files are counted and searched (30 Dec: *.cs was split into letters and matched every file)' ($r.Out[-1] -match '^searched: 7 tracked \.cs files') $r.Out[-1]
    Add-Row 'footer says what was searched' ($r.Out[-1] -match '^searched: \d+ tracked \.cs files.*Not searched: config files') $r.Out[-1]

    $r = Invoke-Script @('next day')
    Add-Row 'phrase matches seed row' ($r.Text -match 'Statuses › .*3\.2_DataSeed\.sql:3 .*FAKE Next Day Delivery') $r.Text
    Add-Row 'phrase matches joined word (NextDay)' ($r.Text -match 'BandController\.cs:1') $r.Text
    Add-Row 'Users seed row hidden' ($r.Text -notmatch 'Person' -and $r.Text -match 'rows of Users, UserRoles or AppSettings') $r.Text
    Add-Row 'seed comment not a hit for other words' ($r.Text -notmatch 'Two Day') $r.Text

    $r = Invoke-Script @('GetFake')
    Add-Row 'defines row for the object itself' ($r.Text -match 'defines +function GetFake › .*1_DBObjects\.sql:6') $r.Text

    $r = Invoke-Script @('FlatFake', '-In', 'PhoenixRepository/BLL')
    Add-Row '-In narrows C# to the folder' ($r.Text -match 'BandBLL\.cs' -and $r.Text -notmatch 'Band\.cs:1' -and $r.Text -notmatch 'Bands_Log') $r.Text
    Add-Row '-In footer counts only that folder' ($r.Out[-1] -match '^searched under PhoenixRepository/BLL: 1 tracked') $r.Out[-1]
    $r = Invoke-Script @('FlatFake', '-In', 'PhoenixRepository/Assets/DB')
    Add-Row '-In on the DB folder keeps SQL' ($r.Text -match 'Bands_Log' -and $r.Text -notmatch 'BandBLL') $r.Text
    # v0.3: a guessed folder that doesn't exist (VM Q1: PhoenixWin/Views/PriceBands) must not end in "not found in the repo"
    $r = Invoke-Script @('FlatFake', '-In', 'PhoenixWin/Views/NoSuchFolder')
    Add-Row '-In missing folder: says so' ($r.Text -match '-In PhoenixWin/Views/NoSuchFolder matches no tracked file') $r.Text
    Add-Row '-In missing folder: searches whole repo' ($r.Text -match 'BandBLL\.cs' -and $r.Text -match 'BandEdit\.Designer\.cs' -and $r.Out[-1] -match '^searched: ') $r.Text
    $r = Invoke-Script @('ZzNothing', '-In', 'PhoenixWin/Views/NoSuchFolder')
    Add-Row '-In missing folder, no hits: repo-wide not-found' ($r.Text -match 'matches no tracked file' -and $r.Text -match 'not found in the repo at') $r.Text
    $r = Invoke-Script @('ZzNothing', '-In', 'PhoenixRepository/BLL')
    Add-Row '-In real folder, no hits: never "not found in the repo"' ($r.Text -notmatch 'not found in the repo' -and $r.Text -match 'not a repo-wide result') $r.Text
    $r = Invoke-Script @('FlatFake', '-In', 'phoenixrepository/bll')
    Add-Row '-In folder case ignored' ($r.Text -notmatch 'matches no tracked file' -and $r.Text -match 'BandBLL\.cs:3' -and $r.Text -notmatch 'Band\.cs:1') $r.Text
    # Past lessons (v0.4): headings of lesson sections that mention the term, from the kit and from docs/team/lessons.
    Write-Fixture '.claude/docs/lessons.md' "# Lessons`n## A band flag can be bound only in the designer`nNext time: check FlatFake bindings.`n## Unrelated lesson`nNothing here.`n"
    Write-Fixture 'docs/team/lessons/2026-12-15-x.md' "## Count the copies twice`nWrong: said 12 FlatFake copies, listed 10.`n"
    $r = Invoke-Script @('FlatFake')
    Add-Row 'lessons: matching sections listed from both places' ($r.Text -match '## past lessons  \(2\)' -and $r.Text -match '\.claude/docs/lessons\.md › A band flag can be bound only in the designer' -and $r.Text -match 'docs/team/lessons/2026-12-15-x\.md › Count the copies twice' -and $r.Text -notmatch 'Unrelated lesson') $r.Text
    $r = Invoke-Script @('ZzNothing')
    Add-Row 'lessons: none listed when nothing matches' ($r.Text -notmatch 'past lessons') $r.Text
    Remove-Item -Recurse -Force (Join-Path $Proj 'docs'), (Join-Path $Proj '.claude/docs/lessons.md')

    # Several names in one call: each gets its own section, with the same rows as a call of its own.
    $one = Invoke-Script @('FlatFake'); $two = Invoke-Script @('next day')
    $r = Invoke-Script @('FlatFake', 'next day', 'ZzNothing')
    Add-Row 'several names: header and one section each' ($r.Out[0] -match '^phx-find: 3 names @ \w+$' -and @($r.Out -match '^=== "').Count -eq 3) $r.Text
    $own = { param($x) @($x.Out | Where-Object { $_ -match '^  ' }) }
    Add-Row 'several names: the same rows as one call each' (((& $own $r) -join "`n") -ceq ((@(& $own $one) + @(& $own $two)) -join "`n")) $r.Text
    Add-Row 'several names: not found is said for the one that is missing' (@($r.Out -match 'not found in the repo at').Count -eq 1 -and $r.Text.IndexOf('=== "ZzNothing"') -lt $r.Text.IndexOf('not found in the repo at')) $r.Text
    Add-Row 'several names: one footer, last' (@($r.Out -match '^searched').Count -eq 1 -and $r.Out[-1] -match '^searched') $r.Text
    $r = Invoke-Script @('FlatFake', 'GetFake', '-In', 'PhoenixRepository/BLL', '-Max', '1')
    Add-Row 'several names with -In and -Max' ($r.Code -eq 0 -and $r.Text -match '1 more rows not shown' -and $r.Text -match 'No hits under PhoenixRepository/BLL only' -and $r.Out[-1] -match '^searched under PhoenixRepository/BLL') $r.Text
    # Over 28,000 characters: fewer rows per layer, said on line 2, and still a complete report.
    $big = 'PhoenixWin/Views/Big1.cs', 'PhoenixRepository/BLL/Big2.cs', 'Phoneix.API/Big3.cs', 'Phoenix.EFCore/Big4.cs'
    $long = (1..60 | ForEach-Object { "        var a$_ = BigFakeName; // $('x' * 180)" }) -join "`n"
    foreach ($d in $big) { Write-Fixture $d "class Big {`n$long`n}" }
    git -C $Proj add -A
    $r = Invoke-Script @('BigFakeName', '-Max', '60')
    Add-Row 'long result: cut to under 28,000 characters and says so' ($r.Code -eq 0 -and $r.Text.Length -lt 28500 -and $r.Text -match '(?m)^cut short: at most \d+ rows per layer instead of 60' -and $r.Text -match 'more rows not shown' -and $r.Text -match '(?m)^searched') "exit$($r.Code) $($r.Text.Length)"
    $r = Invoke-Script @('BigFakeName', '-Max', '5')
    Add-Row 'short result: not cut' ($r.Code -eq 0 -and $r.Text -notmatch 'cut short') "$($r.Text.Length)"
    foreach ($d in $big) { Remove-Item (Join-Path $Proj $d) }
    git -C $Proj add -A
    $r = Invoke-Script @('FlatFake', 'password')
    Add-Row 'several names: one secret term refuses the whole call' ($r.Code -eq 2 -and $r.Err -match 'secret names' -and -not $r.Text) "$($r.Code) $($r.Text)"
    $r = Invoke-Script @('a1', 'a2', 'a3', 'a4', 'a5', 'a6')
    Add-Row 'more than 5 names refused' ($r.Code -eq 2 -and $r.Err -match 'at most 5 names') "$($r.Code) $($r.Err)"

    # Kit notes: what the area notes and rules say about the names comes with the search.
    Write-Fixture '.claude/docs/modules/pricing.md' "# Pricing`n## Rules`n1. A band sets the rate.`n   GetFake returns it. [inferred from code: X.cs › Tagged @ 1]`n| Step | Where |`n|---|---|`n| Rate | ``GetFake`` |`n`nPlain paragraph about GetFakeLonger.`n## Known quirks`n- **Whole numbers** (bug). GetFake rounds 7.5 to 8, which is a longer entry than the others.`n## Examples`n- GetFake 1.`n## Surcharges go here`nNothing names it.`n`nLongLine $('x' * 200).`nNextLine is about FakeOwn.`n- Tag only, short. [inferred from code: X.cs › FakeOwn @ 1]`n"
    Write-Fixture '.claude/rules/db.md' "---`npaths:`n  - ""GetFake/**""`n---`n# DB`n- **Audit log:** find ``TRG_<Table>_Log``.`n"
    $r = Invoke-Script @('GetFake')
    $notes = @($r.Out | Where-Object { $_ -match '^  (docs|rules)/' })
    Add-Row 'notes: listed before the code' ($r.Text.IndexOf('## kit notes  (5') -gt 0 -and $r.Text.IndexOf('## kit notes') -lt $r.Text.IndexOf('## SQL objects')) $r.Text
    Add-Row 'notes: best 3 in full, the known quirk first' ($notes.Count -eq 3 -and $notes[0] -match '^  docs/modules/pricing\.md:11 \(Known quirks\)  .*rounds 7\.5 to 8') $r.Text
    Add-Row 'notes: the rest as places only' (($r.Out -match '^  also: ') -match 'pricing\.md:9 \(Rules\)' -and $r.Text -notmatch 'Plain paragraph') $r.Text
    Add-Row 'notes: an item over two lines is one entry, evidence tag removed' ($r.Text -match 'A band sets the rate\. GetFake returns it\.' -and $r.Text -notmatch 'inferred from code') $r.Text
    Add-Row 'notes: front matter is not an entry' ($r.Text -notmatch 'rules/db\.md') $r.Text
    $r = Invoke-Script @('TRG_Bands_Log')
    Add-Row 'notes: a placeholder in a note matches the real name' ($r.Text -match 'rules/db\.md:6 \(DB\)  - \*\*Audit log') $r.Text
    $r = Invoke-Script @('Surcharges')
    Add-Row 'notes: a heading that names it brings its entries' ($r.Text -match 'pricing\.md:15 \(Surcharges go here\)') $r.Text
    $r = Invoke-Script @('FakeOwn')
    Add-Row 'notes: the line after an unwrapped line is its own entry, and beats one that names it only in a tag' ($r.Text -match '\(2, files under' -and @($r.Out -match '^  docs/')[0] -match 'pricing\.md:18 .*  NextLine is about FakeOwn\.$') $r.Text
    Write-Fixture '.claude/docs/modules/open.md' "# Open`n## Guesses [assumption: confirm each with the team]`n- OpenHead is one.`n## Facts`n- OpenLine is two [assumption: ask Sales]. [inferred from code: X.cs › Y @ 1]`n- OpenLong $('word ' * 150) [assumption: ask Stock]`n- OpenNone is sure.`n"
    $r = Invoke-Script @('OpenHead')
    Add-Row 'notes: an unconfirmed heading labels its entries' ($r.Text -match 'open\.md:3 \(Guesses\) \[assumption: confirm each with the team\]  - OpenHead') $r.Text
    $r = Invoke-Script @('OpenLine')
    Add-Row 'notes: an unconfirmed line keeps its label, once' (([regex]::Matches($r.Text, '\[assumption: ask Sales\]')).Count -eq 1 -and $r.Text -notmatch 'inferred from code') $r.Text
    $r = Invoke-Script @('OpenLong')
    Add-Row 'notes: a label past the cut is still shown' ($r.Text -match 'open\.md:6 \(Facts\) \[assumption: ask Stock\]  - OpenLong') $r.Text
    $r = Invoke-Script @('OpenNone')
    Add-Row 'notes: a sure entry has no label' ($r.Text -match 'OpenNone is sure' -and $r.Text -notmatch 'assumption') $r.Text
    $r = Invoke-Script @('ake')
    Add-Row 'notes: a short name must match whole' ($r.Text -notmatch 'kit notes') $r.Text
    $r = Invoke-Script @('FlatFake')
    Add-Row 'notes: no section when nothing matches' ($r.Text -notmatch 'kit notes') $r.Text
    Remove-Item -Recurse -Force (Join-Path $Proj '.claude')

    $r = Invoke-Script @('ZzNothing')
    Add-Row 'zero hits: exit 0 and a not-found line' ($r.Code -eq 0 -and $r.Text -match 'not found in the repo at') $r.Text

    foreach ($bad in @('password', 'api key', 'ConnectionString', 'token')) {
        $r = Invoke-Script @($bad)
        Add-Row "secret term refused: $bad" ($r.Code -eq 2 -and $r.Err -match 'secret names') "$($r.Code) $($r.Err)"
    }
    foreach ($bad in @('a;b', '$(x)', 'one two three four five six seven', '')) {
        $r = Invoke-Script @($bad)
        Add-Row "bad term refused: '$bad'" ($r.Code -eq 2) "$($r.Code) $($r.Text)"
    }
    $r = Invoke-Script @('FlatFake', '-In', '../etc')
    Add-Row 'bad -In refused' ($r.Code -eq 2) "$($r.Code) $($r.Text)"
    $r = Invoke-Script @('FlatFake') (Join-Path $Proj 'PhoenixRepository')
    Add-Row 'refused outside the repo root' ($r.Code -eq 2 -and $r.Err -match 'repo root') "$($r.Code) $($r.Err)"

    Add-Row 'read-only: nothing in the repo changed' ((Get-Snapshot) -eq $before) 'files changed'
}
finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}

$pass = @($rows | Where-Object ok -eq 'PASS').Count; $fail = @($rows | Where-Object ok -eq 'FAIL').Count
foreach ($row in $rows) { if ($ShowAll -or $row.ok -eq 'FAIL') { "{0}  {1}{2}" -f $row.ok, $row.case, $(if ($row.actual) { "`n      " + ($row.actual -replace "`n", "`n      ") } else { '' }) } }
"phx-find tests: $pass passed, $fail failed"
exit $(if ($fail) { 1 } else { 0 })
