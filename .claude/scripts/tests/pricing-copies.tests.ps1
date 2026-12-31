#requires -Version 7.0
# Direct tests of .claude/scripts/pricing-copies.ps1. FAKE inputs only: no model, no network, and never the real repo.
#   pwsh -NoProfile -File .claude/scripts/tests/pricing-copies.tests.ps1          (add -ShowAll to list passing cases too)
# Builds a throwaway git repo in the temp folder, runs the script in it, prints pass/fail counts, deletes the repo.
# Exit code 0 = all pass. On Linux/macOS, files the script must never open are made unreadable (chmod 000), so
# opening one would make the script fail.
param([switch]$ShowAll)
$ErrorActionPreference = 'Stop'
$Script = Join-Path (Split-Path $PSScriptRoot -Parent) 'pricing-copies.ps1'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$root = Join-Path ([IO.Path]::GetTempPath()) ('kit-pricing-tests-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$Proj = Join-Path $root 'repo'
$rows = [Collections.Generic.List[object]]::new()
$Needle = 'Needle-FAKE'

function Write-Fixture([string]$Rel, [string]$Text, [string]$Encoding = 'utf8NoBOM') {
    $p = Join-Path $Proj $Rel
    New-Item -ItemType Directory -Force -Path (Split-Path $p -Parent) | Out-Null
    if ($Encoding -eq 'utf16') { [IO.File]::WriteAllText($p, $Text, [Text.UnicodeEncoding]::new($false, $true)) }   # UTF-16 LE with BOM
    else { [IO.File]::WriteAllText($p, $Text, [Text.UTF8Encoding]::new($false)) }
}
function Save-Fixture([string]$Msg) {
    git -C $Proj add -A; git -C $Proj -c user.name=test -c user.email=test@test.invalid commit -qm $Msg
    if ($LASTEXITCODE) { throw 'git commit failed' }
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
# The lines of one group (between its header and the next header).
function Get-Group($Run, [string]$Header) {
    $in = $false; $g = @()
    foreach ($l in $Run.Out) {
        if ($l -notmatch '^  ') { $in = $l.StartsWith($Header); continue }
        if ($in) { $g += $l }
    }
    return $g
}
function Test-Line($Run, [string]$Header, [string]$Pattern) { [bool](@(Get-Group $Run $Header) -match $Pattern).Count }
function Get-Snapshot { (Get-ChildItem $Proj -Recurse -Force -File | Sort-Object FullName | ForEach-Object { "$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n" }

$LF = 'LISTED and FOUND'; $CO = 'LISTED, CALLER ONLY'; $FN = 'FOUND, NOT LISTED'; $NF = 'LISTED, NOT FOUND'; $SQ = 'SQL (not yet tagged'
$Note = @'
# Pricing (FAKE)
## Every line-price copy (the one tagged list)
- **Full price.** [inferred from code: OrdersBLL.cs › CalculateOrderDetailsColumnsAsync, PostOrderAsync; Common.cs › CalculateBackOrderDetailsColumns(Async); Inv.cs › CalculateInvoiceColumns(Async); Old.cs › CalculateLegacyColumns @ abc1234]
## Every charge calculation (the one tagged list)
- [inferred from code: Charges.cs › GetCharge, SumTupleAsync, GoneCharge @ abc1234]
## Rules [inferred from code: Rules.cs › CalculateRulesColumns @ abc1234]
'@

try {
    New-Item -ItemType Directory -Force -Path $Proj | Out-Null
    git -C $Proj init -q -b feature/x; if ($LASTEXITCODE) { throw 'git init failed' }
    Write-Fixture '.claude/docs/modules/pricing.md' $Note
    # Listed and found by name; the caller exists but has no hit (listed-only). The needle sits on hit lines.
    Write-Fixture 'Bll/OrdersBLL.cs' @"
namespace X {
    public class OrdersBLL {
        public async Task CalculateOrderDetailsColumnsAsync(Row r) {
            r.TotalPrice = r.SellingPrice * 2; // $Needle
        }
        public async Task<int> PostOrderAsync(Order o) {
            await CalculateOrderDetailsColumnsAsync(null);
            return 1;
        }
    }
}
"@
    # M(Async): both found.
    Write-Fixture 'Win/Common.cs' @'
public partial class Common {
    public static void CalculateBackOrderDetailsColumns(Row r) { }
    public static async Task CalculateBackOrderDetailsColumnsAsync(Row r) { }
}
'@
    # M(Async) with only the Async one in the code: the plain one is LISTED, NOT FOUND.
    Write-Fixture 'Win/Inv.cs' @'
public class Inv {
    private async Task CalculateInvoiceColumnsAsync(Row r) { }
}
'@
    # Listed method renamed: the old tag is LISTED, NOT FOUND.
    Write-Fixture 'Win/Old.cs' @'
public class Old {
    private void RecalcLegacy(Row r) { }
}
'@
    # An unlisted copy with a different name, found by its body (rate + total). The needle sits on hit lines.
    Write-Fixture 'Win/Hidden.cs' @"
public class Hidden {
    private void RefreshGridRow(Row row) {
        var rate = OrderDetailsBLL.GetSchoolRateAsync(1); // $Needle
        row.TotalPrice = row.SellingPrice * rate;
    }
    private void SetsVatWithDiscount(Row row) {
        row.DiscountValue = 1;
        row["VATRate"] = 2;
    }
}
"@
    # Not copies: rate without a total, a total without a rate, both only in comments; a tag outside the section.
    Write-Fixture 'Win/NotACopy.cs' @'
public class NotACopy {
    public decimal ReadsRateOnly(int c) { return GetSchoolRate(c); }
    public void SetsTotalOnly(Row r) { r.TotalPrice = 0; if (r.TotalPrice == 0) { } }
    public void CommentsOnly(Row r) {
        // r.TotalPrice = GetSchoolRate(1);
    }
}
'@
    Write-Fixture 'Win/Rules.cs' "public class Rules {`n    internal void CalculateRulesColumns() { }`n}`n"
    # Charge calculations: two in one method, a tuple return type, an unlisted one; not a dialog that only tests the method,
    # and not a commented-out one. The needle sits on hit lines.
    Write-Fixture 'Win/Charges.cs' @"
public class Charges {
    private Hashtable GetCharge(List<C> cs, bool isRefresh) {
        decimal sumQB = 0;
        for (int i = 0; i < cs.Count(); i++) {
            if (cs[i].CalculationMethod == "FR") { sum += cs[i].SellingPrice * cs[i].Units; } // $Needle
            else if (cs[i].CalculationMethod == "QB") {
                sumQB = 0;
                for (int j = 0; j < 2; j++) { sumQB += cs[i].SellingPrice * j; }
            }
        }
        if (isRefresh) {
            for (int i = 0; i < cs.Count(); i++) {
                if (cs[i].CalculationMethod == "FR") { sum += cs[i].SellingPrice * cs[i].Units; }
                else if (cs[i].CalculationMethod == "QB") {
                    for (int j = 0; j < 2; j++) { sumQB += cs[i].SellingPrice * j; }
                }
            }
        }
    }
    private VATStatus GetVatStatus() { return null; }
    private async Task<(decimal a, decimal b)> SumTupleAsync(List<C> cs
        , int units) {
        foreach (var c in cs) {
            if (c.CalculationMethod == "QB") { sumQB += units * c.SellingPrice; }
        }
    }
    public void NewCharge(C c) {
        if (c.CalculationMethod == "PC") { x = c.SellingPrice * 2; }
    }
    private void Cell_Style(C c) {
        if (c.CalculationMethod == "QB") { e.ReadOnly = true; }
        // if (c.CalculationMethod == "FR") { x = c.SellingPrice * 2; }
    }
}
"@
    # Files the script must never open.
    Write-Fixture 'Win/Form1.Designer.cs' "partial class Form1 { private void CalculateDesignerColumns() { TotalPrice = GetSchoolRate(1); } } // $Needle"
    Write-Fixture '_guardtest/appsettings.json' "{ `"TotalPrice`": `"GetSchoolRate`", `"Pwd`": `"$Needle`" }"
    Write-Fixture '.claude/hooks/Kit.cs' "class Kit { public void CalculateKitColumns() { } } // $Needle"
    Write-Fixture 'eval/Eval.cs' "class Eval { public void CalculateEvalColumns() { } } // $Needle"
    # SQL: UTF-16 objects file; the same proc also in the Log file; a UTF-8 seed whose hit line holds the needle.
    Write-Fixture 'PhoenixRepository/Assets/DB/1_DBObjects.sql' @"
CREATE FUNCTION [dbo].[GetSchoolRate](@customerId int)
returns decimal
AS
BEGIN
  return 0
END
GO
CREATE PROCEDURE [dbo].[PriceLines] as
begin
  select @r = [dbo].[GetSchoolRate_2024](@CustomerID) -- $Needle
end
GO
CREATE PROCEDURE [dbo].[Unrelated] as
  select 1
GO
CREATE TABLE [dbo].[T] ( [TotalPrice] decimal(12,2) )
GO
CREATE PROCEDURE [dbo].[Dup] as
  select (b.SellingPrice * b.Units) as TotalNET from B
GO
"@ 'utf16'
    Write-Fixture 'PhoenixRepository/Assets/DB/2_DBObjects.Log.SQL' "CREATE PROCEDURE [dbo].[Dup] as`n  select (b.SellingPrice * b.Units) as TotalNET from B`nGO`n"
    Write-Fixture 'PhoenixRepository/Assets/DB/3.2_DataSeed.sql' "CREATE PROCEDURE [dbo].[SeedPrice] as`n  update D set TotalPrice = Units * Price -- $Needle`nGO`n"
    Write-Fixture 'PhoenixRepository/Assets/DB/sub/Nested.sql' "CREATE PROCEDURE [dbo].[Nested] as`n  select dbo.GetSchoolRate(1)`nGO`n"
    # Tracked symbolic links (.cs and .sql) to files outside the repo: skipped, never opened (not on Windows).
    $canLink = -not $IsWindows
    if ($canLink) {
        $out = Join-Path $root 'outside'; New-Item -ItemType Directory -Force -Path $out | Out-Null
        [IO.File]::WriteAllText((Join-Path $out 'Linked.cs'), "class Linked { public void CalculateLinkedColumns() { } } // $Needle")
        [IO.File]::WriteAllText((Join-Path $out 'linked.sql'), "CREATE PROCEDURE [dbo].[LinkedProc] as`n  select dbo.GetSchoolRate(1) -- $Needle`nGO`n")
        New-Item -ItemType SymbolicLink -Path (Join-Path $Proj 'Win/Linked.cs') -Target (Join-Path $out 'Linked.cs') | Out-Null
        New-Item -ItemType SymbolicLink -Path (Join-Path $Proj 'PhoenixRepository/Assets/DB/linked.sql') -Target (Join-Path $out 'linked.sql') | Out-Null
    }
    Save-Fixture 'init'
    $locked = @('Win/Form1.Designer.cs', '_guardtest/appsettings.json', '.claude/hooks/Kit.cs', 'eval/Eval.cs')
    $canLock = -not $IsWindows -and (& id -u) -ne '0'
    if ($canLock) { foreach ($f in $locked) { & chmod 000 (Join-Path $Proj $f) } }

    # ---- One run with drift: groups, kinds, paths, and what never appears.
    $before = Get-Snapshot
    $r = Invoke-Script
    Add-Row 'runs, exit 0 without -Check' ($r.Code -eq 0 -and -not $r.Err) "exit$($r.Code) $($r.Err)"
    Add-Row 'header: commit and counts' ($r.Out[0] -match '^pricing-copies @ [0-9a-f]{7,}  listed\+found 5 \(callers 1\), found-not-listed 3, listed-not-found 2; SQL 5 not yet tagged$') $r.Out[0]
    Add-Row 'listed and found, by name' (Test-Line $r $LF '^  name +OrdersBLL\.cs › CalculateOrderDetailsColumnsAsync  Bll/OrdersBLL\.cs:3$') ($r.Text)
    Add-Row 'listed caller with no hit: CALLER ONLY group' ((Test-Line $r $CO '^  caller +OrdersBLL\.cs › PostOrderAsync  Bll/OrdersBLL\.cs:6$') -and -not (Test-Line $r $LF 'PostOrderAsync')) ($r.Text)
    if ($canLink) { Add-Row 'symbolic links (.cs, .sql) skipped' ($r.Text -notmatch 'Linked') ($r.Text) }
    else { Add-Row 'symlink check skipped (Windows)' $true }
    Add-Row 'M(Async): M found' (Test-Line $r $LF '^  name +Common\.cs › CalculateBackOrderDetailsColumns  Win/Common\.cs:2$') ($r.Text)
    Add-Row 'M(Async): MAsync found' (Test-Line $r $LF '^  name +Common\.cs › CalculateBackOrderDetailsColumnsAsync  Win/Common\.cs:3$') ($r.Text)
    Add-Row 'M(Async), only MAsync in code: MAsync found' (Test-Line $r $LF '^  name +Inv\.cs › CalculateInvoiceColumnsAsync  Win/Inv\.cs:2$') ($r.Text)
    Add-Row 'M(Async), only MAsync in code: M not found' (Test-Line $r $NF '^  tag +Inv\.cs › CalculateInvoiceColumns  \.claude/docs/modules/pricing\.md:3$') ($r.Text)
    Add-Row 'listed method renamed: not found' (Test-Line $r $NF '^  tag +Old\.cs › CalculateLegacyColumns  \.claude/docs/modules/pricing\.md:3$') ($r.Text)
    Add-Row 'unlisted copy found by its body' (Test-Line $r $FN '^  body +Hidden\.cs › RefreshGridRow  Win/Hidden\.cs:2$') ($r.Text)
    Add-Row 'body: DiscountValue + ["VATRate"] =' (Test-Line $r $FN '^  body +Hidden\.cs › SetsVatWithDiscount  Win/Hidden\.cs:6$') ($r.Text)
    Add-Row 'tag outside the section is ignored' (Test-Line $r $FN '^  name +Rules\.cs › CalculateRulesColumns  Win/Rules\.cs:2$') ($r.Text)
    Add-Row 'rate only / total only / comments only: not hits' ($r.Text -notmatch 'ReadsRateOnly|SetsTotalOnly|CommentsOnly|RecalcLegacy') ($r.Text)
    Add-Row 'Designer, .claude/, eval/ files never listed' ($r.Text -notmatch 'Designer|CalculateKitColumns|CalculateEvalColumns|Form1') ($r.Text)
    Add-Row 'SQL: UTF-16 function found by name' (Test-Line $r $SQ '^  function rate +1_DBObjects\.sql › GetSchoolRate  PhoenixRepository/Assets/DB/1_DBObjects\.sql:1$') ($r.Text)
    Add-Row 'SQL: UTF-16 proc using GetSchoolRate_2024' (Test-Line $r $SQ '^  proc rate +1_DBObjects\.sql › PriceLines  PhoenixRepository/Assets/DB/1_DBObjects\.sql:8$') ($r.Text)
    Add-Row 'SQL: same object listed once per file' ((@(Get-Group $r $SQ) -match ' › Dup  ').Count -eq 2 -and (Test-Line $r $SQ '2_DBObjects\.Log\.SQL › Dup  PhoenixRepository/Assets/DB/2_DBObjects\.Log\.SQL:1$')) ($r.Text)
    Add-Row 'SQL: seed proc found' (Test-Line $r $SQ '^  proc price +3\.2_DataSeed\.sql › SeedPrice  PhoenixRepository/Assets/DB/3\.2_DataSeed\.sql:1$') ($r.Text)
    Add-Row 'SQL: no hit, a table, a subfolder: not listed' ($r.Text -notmatch 'Unrelated|› T |Nested') ($r.Text)
    $CC = 'CHARGE CALCULATIONS'
    Add-Row 'charges: two calculations in one method, two rows' ((Test-Line $r "$CC (4)" '^  charge +Charges\.cs › GetCharge  Win/Charges\.cs:4$') -and (Test-Line $r "$CC (4)" '^  charge +Charges\.cs › GetCharge  Win/Charges\.cs:12$')) ($r.Text)
    Add-Row 'charges: tuple return type, named by its own method' (Test-Line $r $CC '^  charge +Charges\.cs › SumTupleAsync  Win/Charges\.cs:23$') ($r.Text)
    Add-Row 'charges: a new method (PC), not listed' (Test-Line $r 'CHARGES FOUND, NOT LISTED (1)' '› NewCharge ') ($r.Text)
    Add-Row 'charges: listed, not found' (Test-Line $r 'CHARGES LISTED, NOT FOUND (1)' '^  tag +Charges\.cs › GoneCharge  ') ($r.Text)
    Add-Row 'charges: a cell style and a comment are not calculations' ($r.Text -notmatch 'Cell_Style') ($r.Text)
    Add-Row 'never prints a needle (C#, SQL seed, config, Designer)' ($r.Text + $r.Err -notmatch [regex]::Escape($Needle)) 'needle printed'
    $bad = @($r.Out | Select-Object -Skip 1 | Where-Object { $_ -notmatch '^(LISTED and FOUND|LISTED, CALLER ONLY|FOUND, NOT LISTED|LISTED, NOT FOUND|SQL \(not yet tagged in pricing\.md\)|CHARGE CALCULATIONS|CHARGES FOUND, NOT LISTED|CHARGES LISTED, NOT FOUND) \(\d+\)' -and $_ -notmatch '^  \S[^›]* +\S+ › \w+  [^ ]+:\d+$' })
    Add-Row 'every line is a header or kind, file › symbol, path:line' ($bad.Count -eq 0) ($bad -join ' | ')
    Add-Row 'sorted: ordinal by file name' ((@(Get-Group $r $SQ) | ForEach-Object { ($_ -split ' › ')[0].Trim().Split(' ')[-1] }) -join ',' -ceq '1_DBObjects.sql,1_DBObjects.sql,1_DBObjects.sql,2_DBObjects.Log.SQL,3.2_DataSeed.sql') ''
    $r2 = Invoke-Script
    Add-Row 'deterministic: two runs, same output' ($r2.Text -ceq $r.Text) 'outputs differ'
    Add-Row 'writes nothing' ((Get-Snapshot) -eq $before) 'files changed'
    if ($canLock) { Add-Row 'locked files (Designer, appsettings, .claude, eval) not opened' ($r.Code -eq 0) "exit$($r.Code)" }
    else { Add-Row 'locked-file check skipped (Windows or root)' $true }

    # ---- -Check exit codes.
    $c = Invoke-Script @('-Check')
    Add-Row '-Check with C# drift: exit 1, same output' ($c.Code -eq 1 -and $c.Text -ceq $r.Text) "exit$($c.Code)"
    if ($canLock) { foreach ($f in $locked) { & chmod 644 (Join-Path $Proj $f) } }
    Remove-Item (Join-Path $Proj 'Win/Hidden.cs'), (Join-Path $Proj 'Win/Rules.cs')
    Write-Fixture 'Win/Old.cs' "public class Old {`n    private void CalculateLegacyColumns(Row r) { }`n}`n"
    Write-Fixture 'Win/Inv.cs' "public class Inv {`n    private void CalculateInvoiceColumns(Row r) { }`n    private async Task CalculateInvoiceColumnsAsync(Row r) { }`n}`n"
    Save-Fixture 'charge drift only'
    $c = Invoke-Script @('-Check')
    Add-Row '-Check with charge drift only: exit 1' ($c.Code -eq 1 -and $c.Out[0] -match 'found-not-listed 0, listed-not-found 0;') "exit$($c.Code) $($c.Out[0])"
    $Note = $Note -replace 'SumTupleAsync, GoneCharge', 'SumTupleAsync, NewCharge'
    Write-Fixture '.claude/docs/modules/pricing.md' $Note
    Save-Fixture 'no drift'
    $c = Invoke-Script @('-Check')
    Add-Row '-Check, no C# drift, SQL hits present: exit 0' ($c.Code -eq 0 -and $c.Out[0] -match 'found-not-listed 0, listed-not-found 0; SQL 5 not yet tagged') "exit$($c.Code) $($c.Out[0])"

    # ---- Once pricing.md has .sql tags, SQL is compared and counted.
    Write-Fixture '.claude/docs/modules/pricing.md' ($Note -replace 'Old\.cs › CalculateLegacyColumns', 'Old.cs › CalculateLegacyColumns; 1_DBObjects.sql › PriceLines')
    Save-Fixture 'sql tag'
    $c = Invoke-Script @('-Check')
    Add-Row 'SQL tagged: SQL compared, -Check counts it' ($c.Code -eq 1 -and $c.Out[0] -match 'SQL compared \(5 objects\)' -and (Test-Line $c $LF '1_DBObjects\.sql › PriceLines') -and (Test-Line $c $FN '3\.2_DataSeed\.sql › SeedPrice') -and $c.Text -notmatch 'not yet tagged') "exit$($c.Code) $($c.Out[0])"

    # ---- -Show <Term> (v0.4): each copy's lines containing the term, comments never a hit, secret-looking lines hidden.
    Write-Fixture 'Win/Sec.cs' @'
public class Sec {
    private void CalculateSecColumns(Row r) {
        // r.SellingPrice = 0;
        var password = "x"; r.SellingPrice = 1;
        r.SellingPrice = 2;
    }
    private void CalculateCommentOnlyColumns(Row r) {
        // r.SellingPrice = 9;
    }
}
'@
    Save-Fixture 'show'
    $w = Invoke-Script @('-Show', 'sellingprice')
    Add-Row '-Show: exit 0, header names the term' ($w.Code -eq 0 -and $w.Out[0] -match '^pricing-copies -Show sellingprice @ .*C# copies') "exit$($w.Code) $($w.Out[0])"
    Add-Row '-Show: listed copy with its numbered line, case ignored' ($w.Text -match '(?m)^## OrdersBLL\.cs › CalculateOrderDetailsColumnsAsync  Bll/OrdersBLL\.cs:3  \(listed\)' -and $w.Text -match '(?m)^\s+4  .*r\.TotalPrice = r\.SellingPrice') ($w.Text)
    Add-Row '-Show: unlisted copy marked NOT LISTED' ($w.Text -match '(?m)^## Sec\.cs › CalculateSecColumns  Win/Sec\.cs:2  \(NOT LISTED in pricing\.md\)') ($w.Text)
    Add-Row '-Show: a line that may name a secret is hidden' ($w.Text -match '(?m)^\s+4  \(text hidden' -and $w.Text -notmatch 'password') ($w.Text)
    Add-Row '-Show: a commented-out line alone is not a hit' ($w.Text -match '(?ms)^## Sec\.cs › CalculateCommentOnlyColumns[^\n]*\n  \(no line in this method names') ($w.Text)
    $w = Invoke-Script @('-Show', 'sumqb')
    Add-Row '-Show, a charge name: each calculation apart, the missing reset visible' (([regex]::Matches($w.Text, 'sumQB = 0;')).Count -eq 1 -and $w.Text -match '(?m)^## Charges\.cs › GetCharge  Win/Charges\.cs:12  \(charge calculation, listed\)' -and $w.Text -match '(?m)^\(none of the \d+ line-price copies names sumqb\)$' -and $w.Text -match '(?m)^0 of \d+ copies and 3 of 4 charge') ($w.Text)
    $w = Invoke-Script @('-Show', 'SellingPrice')
    Add-Row '-Show, a name both use: one line for the charges' ($w.Text -match '(?m)^\(4 of the 4 charge calculations name SellingPrice too' -and $w.Text -notmatch '(?m)^## Charges\.cs') ($w.Text)
    $w = Invoke-Script @('-Show', 'a;b')
    Add-Row '-Show: a term that is not one identifier exits 2' ($w.Code -eq 2 -and -not $w.Out) "exit$($w.Code)"

    # ---- -Changed (v0.5): which copies the uncommitted change touches.
    $c0 = Invoke-Script @('-Changed')
    Add-Row '-Changed, clean tree: none changed, exit 0' ($c0.Code -eq 0 -and $c0.Out[0] -match '^pricing-copies -Changed @ .*: 0 of \d+ C# copies' -and $c0.Text -match 'No copy is changed yet') "exit$($c0.Code) $($c0.Out[0])"
    $f = Join-Path $Proj 'Bll/OrdersBLL.cs'
    $orig = [IO.File]::ReadAllText($f)
    [IO.File]::WriteAllText($f, $orig.Replace('r.TotalPrice = r.SellingPrice * 2;', 'r.TotalPrice = r.SellingPrice * 3;'))
    $c1 = Invoke-Script @('-Changed')
    Add-Row '-Changed, one copy edited: listed CHANGED, others NOT CHANGED, exit 1' ($c1.Code -eq 1 -and (Test-Line $c1 'CHANGED (1)' 'OrdersBLL\.cs › CalculateOrderDetailsColumnsAsync') -and (Test-Line $c1 'NOT CHANGED' 'Sec\.cs › CalculateSecColumns') -and -not (Test-Line $c1 'NOT CHANGED' 'OrdersBLL\.cs › CalculateOrderDetailsColumnsAsync')) ($c1.Text)
    Add-Row '-Changed never prints source text' ($c1.Text -notmatch 'SellingPrice \* 3') ($c1.Text)
    [IO.File]::WriteAllText($f, $orig)

    # ---- -Changed and charges: judged apart from line prices; two calculations in one method are two.
    $f = Join-Path $Proj 'Win/Charges.cs'
    $orig = [IO.File]::ReadAllText($f)
    [IO.File]::WriteAllText($f, $orig.Replace("sumQB = 0;`n                for", "sumQB = 0; sumVat = 0;`n                for"))
    $c2 = Invoke-Script @('-Changed')
    Add-Row '-Changed, one of two calculations in a method: the other NOT CHANGED, exit 1' ($c2.Code -eq 1 -and (Test-Line $c2 'CHARGES CHANGED (1)' 'GetCharge  Win/Charges\.cs:4$') -and (Test-Line $c2 'CHARGES NOT CHANGED (3)' 'GetCharge  Win/Charges\.cs:12$')) ($c2.Text)
    Add-Row '-Changed, only a charge: line prices are not asked for' ($c2.Out[0] -match ' 0 of \d+ C# copies and 1 of 4 charge' -and $c2.Text -notmatch '(?m)^(NOT )?CHANGED|OrdersBLL') ($c2.Text)
    [IO.File]::WriteAllText($f, $orig.Replace('SellingPrice', 'SellingPrice * 1m').Replace('.CalculationMethod', '.CalculationMethod '))
    $c3 = Invoke-Script @('-Changed')
    Add-Row '-Changed, every charge calculation edited: exit 0' ($c3.Code -eq 0 -and $c3.Text -match '(?m)^CHARGES CHANGED \(4\)') "exit$($c3.Code) $($c3.Text)"
    [IO.File]::WriteAllText($f, $orig)

    # ---- -Changed: a charge calculation that already has the added lines is not a missed one (bench 31 Dec: 8 of 14 were).
    $loop = "for (int i = 0; i < cs.Count(); i++) {`n if (cs[i].CalculationMethod == `"FR`") { sum += cs[i].SellingPrice * cs[i].Units; }`n else if (cs[i].CalculationMethod == `"QB`") {`nBEFORE`n  for (int j = 0; j < 2; j++) {`nINSIDE`n   sumQB += cs[i].SellingPrice * j;`n  }`nAFTER`n }`n}`n"
    function New-Calc([string]$Name, [string]$Before = '', [string]$Inside = '', [string]$After = '') { "    private void $Name(List<C> cs) {`n" + $loop.Replace('BEFORE', $Before).Replace('INSIDE', $Inside).Replace('AFTER', $After) + "    }`n" }
    function Set-Calcs([string[]]$Calcs) { [IO.File]::WriteAllText($f, "public class Charges {`n" + ($Calcs -join '') + "}`n") }
    $reset = '  sumQB = 0;'; $good = New-Calc 'Good' "    sumQB  =  0;   // per charge"
    Set-Calcs @((New-Calc 'BadA'), (New-Calc 'BadB'), $good, (New-Calc 'Inside' '' $reset), (New-Calc 'After' '' '' $reset), (New-Calc 'Comment' '  // sumQB = 0;'))
    Save-Fixture 'resets'
    Set-Calcs @((New-Calc 'BadA' $reset), (New-Calc 'BadB'), $good, (New-Calc 'Inside' '' $reset), (New-Calc 'After' '' '' $reset), (New-Calc 'Comment' '  // sumQB = 0;'))
    $s1 = Invoke-Script @('-Changed')
    Add-Row '-Changed, reset added in one: the one that has it is ALREADY LIKE THIS' ((Test-Line $s1 'CHARGES ALREADY LIKE THIS (1)' '› Good ') -and $s1.Out[0] -match '; 1 more already have the same lines$') ($s1.Text)
    Add-Row '-Changed: missing, in the wrong place or commented out stays NOT CHANGED, exit 1' ($s1.Code -eq 1 -and (@(Get-Group $s1 'CHARGES NOT CHANGED (4)') -match '› (BadB|Inside|After|Comment) ').Count -eq 4) ($s1.Text)
    Add-Row '-Changed, already like this: no source text printed' ($s1.Text -notmatch 'sumQB') ($s1.Text)
    Set-Calcs @((New-Calc 'BadA' $reset), (New-Calc 'BadB' $reset), $good, (New-Calc 'Inside' $reset), (New-Calc 'After' $reset), (New-Calc 'Comment' $reset))
    $s2 = Invoke-Script @('-Changed')
    Add-Row '-Changed, every faulty one fixed: exit 0' ($s2.Code -eq 0 -and (Test-Line $s2 'CHARGES ALREADY LIKE THIS (1)' '› Good ') -and $s2.Text -match '(?m)^CHARGES NOT CHANGED \(0\)') "exit$($s2.Code) $($s2.Text)"
    Set-Calcs @((New-Calc 'BadA' "$reset`n  sumVat = 0;"), (New-Calc 'BadB' $reset), $good, (New-Calc 'Inside' '' $reset), (New-Calc 'After' '' '' $reset), (New-Calc 'Comment' '  // sumQB = 0;'))
    $s3 = Invoke-Script @('-Changed')
    Add-Row '-Changed: having only part of what the change adds is NOT CHANGED, exit 1' ($s3.Code -eq 1 -and (Test-Line $s3 'CHARGES NOT CHANGED (4)' '› Good ') -and $s3.Text -notmatch 'ALREADY LIKE THIS') ($s3.Text)
    $old = '  x = rate * 2;'; $new = '  x = rate * 3;'
    Set-Calcs @((New-Calc 'One' $old), (New-Calc 'Two' $old), (New-Calc 'Both' "$old`n$new"), (New-Calc 'Done' $new)); Save-Fixture 'replace'
    Set-Calcs @((New-Calc 'One' $new), (New-Calc 'Two' $old), (New-Calc 'Both' "$old`n$new"), (New-Calc 'Done' $new))
    $s4 = Invoke-Script @('-Changed')
    Add-Row '-Changed, a line replaced: a copy that still has the old line is NOT CHANGED' ($s4.Code -eq 1 -and (@(Get-Group $s4 'CHARGES NOT CHANGED (2)') -match '› (Two|Both) ').Count -eq 2 -and (Test-Line $s4 'CHARGES ALREADY LIKE THIS (1)' '› Done ')) ($s4.Text)
    Set-Calcs @((New-Calc 'One'), (New-Calc 'Two' $old), (New-Calc 'Both' "$old`n$new"), (New-Calc 'Done' $new))
    $s5 = Invoke-Script @('-Changed')
    Add-Row '-Changed, only a deletion: nothing is assumed, exit 1' ($s5.Code -eq 1 -and $s5.Text -notmatch 'ALREADY LIKE THIS') ($s5.Text)

    # ---- Could not run: exit 2 with a short message, no output.
    $s = Invoke-Script @() (Join-Path $Proj 'Win')
    Add-Row 'not the repo root: exit 2' ($s.Code -eq 2 -and $s.Err -match '^pricing-copies: could not run' -and -not $s.Out) "exit$($s.Code)"
    Remove-Item (Join-Path $Proj '.claude/docs/modules/pricing.md')
    $s = Invoke-Script
    Add-Row 'no pricing.md: exit 2' ($s.Code -eq 2 -and -not $s.Out) "exit$($s.Code)"
}
finally {
    if (Test-Path $root) { if (-not $IsWindows) { & chmod -R u+rwX $root 2>$null }; Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue }
}

$show = if ($ShowAll) { $rows } else { $rows | Where-Object ok -eq 'FAIL' }
if ($show) { $show | Format-Table ok, case, actual -AutoSize -Wrap | Out-String -Width 250 }
$failed = @($rows | Where-Object ok -eq 'FAIL').Count
"pricing-copies tests   $($rows.Count - $failed) pass, $failed fail"
"TOTAL                  $($rows.Count - $failed) of $($rows.Count) pass"
exit $(if ($failed) { 1 } else { 0 })
