#requires -Version 7.0
# Direct tests of .claude/scripts/notes-check.ps1 and the session-start stale line. FAKE inputs only: no model, no
# network, never the real repo.   pwsh -NoProfile -File .claude/scripts/tests/notes-check.tests.ps1 [-ShowAll]
# Builds a throwaway git repo in the temp folder with the kit's notes-check, its libs and session-start copied in.
param([switch]$ShowAll)
$ErrorActionPreference = 'Stop'
$Kit = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent          # .claude
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$root = Join-Path ([IO.Path]::GetTempPath()) ('kit-notescheck-tests-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$Proj = Join-Path $root 'repo'
$rows = [Collections.Generic.List[object]]::new()

function Write-Fixture([string]$Rel, [string]$Text, [string]$Encoding = 'utf8NoBOM') {
    $p = Join-Path $Proj $Rel
    New-Item -ItemType Directory -Force -Path (Split-Path $p -Parent) | Out-Null
    if ($Encoding -eq 'utf16') { [IO.File]::WriteAllText($p, $Text, [Text.UnicodeEncoding]::new($false, $true)) }
    else { [IO.File]::WriteAllText($p, $Text, [Text.UTF8Encoding]::new($false)) }
}
function Invoke-Check([string[]]$A = @(), [string]$Dir = $Proj) {
    Push-Location $Dir
    try { $res = & pwsh -NoProfile -NonInteractive -File (Join-Path $Proj '.claude/scripts/notes-check.ps1') @A 2>&1; $code = $LASTEXITCODE } finally { Pop-Location }
    $out = @($res | ForEach-Object { "$_" })
    return [pscustomobject]@{ Code = $code; Text = ($out -join "`n") }
}
function Invoke-SessionStart {
    $env:CLAUDE_PROJECT_DIR = $Proj
    try { $o = '{}' | & pwsh -NoProfile -NonInteractive -File (Join-Path $Proj '.claude/hooks/session-start.ps1') 2>&1 } finally { Remove-Item Env:CLAUDE_PROJECT_DIR }
    return (@($o) -join "`n")
}
function Add-Row([string]$Name, [bool]$Ok, [string]$Actual = '') {
    $rows.Add([pscustomobject]@{ ok = $(if ($Ok) { 'PASS' } else { 'FAIL' }); case = $Name; actual = $(if ($Ok) { '' } else { $Actual }) })
}
function Get-Snapshot { (Get-ChildItem $Proj -Recurse -Force -File | Where-Object FullName -notmatch '[\\/]\.git[\\/]' | Sort-Object FullName | ForEach-Object { "$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n" }
function Commit([string]$Msg) { git -C $Proj add -A; git -C $Proj -c user.name=t -c user.email=t@t.invalid commit -q -m $Msg; if ($LASTEXITCODE) { throw 'commit failed' } }

try {
    New-Item -ItemType Directory -Force -Path $Proj | Out-Null
    git -C $Proj init -q -b feature/x; if ($LASTEXITCODE) { throw 'git init failed' }
    foreach ($f in @('scripts/notes-check.ps1', 'scripts/lib/text.ps1', 'hooks/lib/notes-tags.ps1', 'hooks/lib/snapshot.ps1', 'hooks/session-start.ps1')) {
        $d = Join-Path $Proj ".claude/$f"; New-Item -ItemType Directory -Force -Path (Split-Path $d -Parent) | Out-Null; Copy-Item (Join-Path $Kit $f) $d
    }
    Write-Fixture 'PhoenixRepository/BLL/FakeBLL.cs' "class FakeBLL {`n  void SaveFake() { }`n  void GetThings(int a) { }`n}`n"
    Write-Fixture 'PhoenixRepository/BLL/OtherBLL.cs' "class OtherBLL { void Untouched() { } }`n"
    Write-Fixture 'PhoenixWin/Common/Helper.cs' "public static class FakeHelper {`n  public static void Register() { }`n}`n"
    Write-Fixture 'PhoenixRepository/Assets/DB/1_DBObjects.sql' "CREATE FUNCTION [dbo].[GetFakeRate](@id int)`r`nreturns decimal`r`nGO`r`n" 'utf16'
    Write-Fixture 'PhoenixWin/appsettings.json' "{ ""SaveFake"": ""x"" }`n"
    Commit 'fixture'
    $sha = (git -C $Proj rev-parse --short=7 HEAD).Trim()
    Write-Fixture '.claude/docs/modules/fake.md' (@(
        "# fake (verified-at: $sha)",
        "1. Good. [inferred from code: FakeBLL.cs › SaveFake, GetThings @ $sha]",
        "2. Missing file. [inferred from code: NoSuchFile.cs › SaveFake @ $sha]",
        "3. Missing symbol. [inferred from code: FakeBLL.cs › DeleteFake @ $sha]",
        "4. SQL UTF-16. [inferred from code: 1_DBObjects.sql › GetFakeRate @ $sha]",
        "5. Line past end. [inferred from code: PhoenixRepository/BLL/FakeBLL.cs:3, :99 @ $sha]",
        "6. Class.Method. [inferred from code: Helper.cs › FakeHelper.Register @ $sha]",
        "7. Description. [inferred from code: FakeBLL.cs › (save path) @ $sha]",
        "8. Per-group sha. [inferred from code: FakeBLL.cs › SaveFake @ $sha; Helper.cs › Register @ $sha]",
        "9. Async suffix and note. [inferred from code: FakeBLL.cs › GetThings(Async), SaveFake (the save, `SaveFake`) @ $sha]",
        "10. Secret file never read. [inferred from code: appsettings.json › SaveFake @ $sha]"
    ) -join "`n")
    Write-Fixture '.claude/docs/modules/other.md' "# other`n1. [inferred from code: OtherBLL.cs › Untouched @ $sha]`n"
    Write-Fixture '.claude/docs/install.md' "ignored [inferred from code: Nope.cs › Nope @ $sha]`n"
    Commit 'notes'
    $before = Get-Snapshot

    $r = Invoke-Check
    Add-Row 'exit 0 without -Check even with problems' ($r.Code -eq 0) "$($r.Code) $($r.Text)"
    Add-Row 'summary line' ($r.Text -match '(?m)^notes-check @ \w+: 11 tags; \d+ OK, 4 MISSING, 1 descriptions not checkable') $r.Text
    Add-Row 'missing file reported with note:line' ($r.Text -match 'FILE MISSING\s+docs/modules/fake\.md:3\s+NoSuchFile\.cs') $r.Text
    Add-Row 'missing symbol reported' ($r.Text -match 'SYMBOL MISSING\s+docs/modules/fake\.md:4\s+FakeBLL\.cs › DeleteFake') $r.Text
    Add-Row 'good tag not reported' ($r.Text -notmatch 'fake\.md:2\s') $r.Text
    Add-Row 'UTF-16 SQL symbol found' ($r.Text -notmatch 'fake\.md:5\s') $r.Text
    Add-Row 'line past end reported, line in range not' ($r.Text -match 'LINE MISSING\s+docs/modules/fake\.md:6\s+PhoenixRepository/BLL/FakeBLL\.cs:99' -and $r.Text -notmatch 'FakeBLL\.cs:3 ') $r.Text
    Add-Row 'Class.Method accepted when both names occur' ($r.Text -notmatch 'fake\.md:7\s') $r.Text
    Add-Row 'description counted as not checkable' ($r.Text -notmatch 'fake\.md:8\s') $r.Text
    Add-Row 'per-group sha parsed' ($r.Text -notmatch 'fake\.md:9\s') $r.Text
    Add-Row '(Async) suffix and trailing note handled' ($r.Text -notmatch 'fake\.md:10\s') $r.Text
    Add-Row 'secret file never read (symbol missing, no content)' ($r.Text -match 'SYMBOL MISSING\s+docs/modules/fake\.md:11\s+appsettings\.json' -and $r.Text -notmatch '"x"') $r.Text
    Add-Row 'install.md tags ignored' ($r.Text -notmatch 'Nope') $r.Text
    Add-Row 'nothing stale at the tag commit' ($r.Text -match 'stale: none') $r.Text
    $r = Invoke-Check @('-All')
    Add-Row '-All prints OK rows' ($r.Text -match '(?m)^OK\s+docs/modules/fake\.md:2\s+FakeBLL\.cs › SaveFake') $r.Text
    $r = Invoke-Check @('-Check')
    Add-Row '-Check exits 1 on MISSING' ($r.Code -eq 1) "$($r.Code)"
    $r = Invoke-Check @() (Join-Path $Proj 'PhoenixRepository')
    Add-Row 'refuses outside the repo root (exit 2)' ($r.Code -eq 2 -and $r.Text -match 'repo root') "$($r.Code) $($r.Text)"
    Add-Row 'read-only (no file changed)' ((Get-SnapShot) -eq $before) 'files changed'

    $ss = Invoke-SessionStart
    Add-Row 'session-start: silent when nothing is stale' ($ss -match 'Phoenix kit:' -and $ss -notmatch 'changed since|unverified') $ss

    Write-Fixture 'PhoenixRepository/BLL/FakeBLL.cs' "class FakeBLL {`n  void SaveFake() { /* changed */ }`n  void GetThings(int a) { }`n}`n"
    Commit 'code moves on'
    $r = Invoke-Check
    Add-Row 'stale note named with the changed file' ($r.Text -match 'STALE\s+docs/modules/fake\.md: 1 tagged file\(s\) changed since \w+: FakeBLL\.cs') $r.Text
    Add-Row 'untouched note not stale' ($r.Text -notmatch 'STALE\s+docs/modules/other\.md') $r.Text
    $ss = Invoke-SessionStart
    Add-Row 'session-start: one line for the stale note' ($ss -match 'fake\.md: 1 tagged file\(s\) changed since \w+; re-check before relying on it\.' -and $ss -notmatch 'other\.md: ') $ss
    Add-Row 'session-start: valid JSON' ($null -ne ($ss | ConvertFrom-Json -ErrorAction SilentlyContinue)) $ss

    Write-Fixture '.claude/docs/modules/other.md' "# other`n1. [inferred from code: OtherBLL.cs › Untouched @ 0123abc]`n"
    $r = Invoke-Check
    Add-Row 'unknown commit flagged STALE?' ($r.Text -match 'STALE\?\s+docs/modules/other\.md: verified at 0123abc') $r.Text
    $ss = Invoke-SessionStart
    Add-Row 'session-start: unknown commit -> unverified line' ($ss -match 'Notes verified at 0123abc, a commit this clone does not have') $ss
}
finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}
$fail = @($rows | Where-Object ok -eq 'FAIL')
foreach ($r in $rows) { if ($ShowAll -or $r.ok -eq 'FAIL') { "{0}  {1}{2}" -f $r.ok, $r.case, $(if ($r.actual) { "`n      got: " + ($r.actual -replace "`n", "`n           ") } else { '' }) } }
"notes-check tests: $($rows.Count - $fail.Count) passed, $($fail.Count) failed"
if ($fail.Count) { exit 1 }
