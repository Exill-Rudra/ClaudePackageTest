#requires -Version 7.0
# verify: after editing and BEFORE committing, build what this machine can build and check the change against the
# Phoenix traps the code can check. One PASS / FAIL / SKIP / NOTE line per check, then a total.
#   pwsh -NoProfile -File .claude/scripts/verify.ps1
#   -Plan   print what would run and run nothing but git (used by the tests).
# Run from the repo root.
#
# What it runs
#   changes   git diff HEAD --name-only plus untracked files (the uncommitted change; nothing else is read).
#   build     Windows: dotnet build Phoenix.sln, the whole solution incl. PhoenixWin and Phoenix.SAGEService
#             [assumption: confirm the command with the team]. Elsewhere (WSL, Linux): dotnet build of Phoneix.API, which
#             also builds PhoenixRepository, Phoenix.EFCore and Phoenix.EFCore.Master; a changed Windows-only project
#             (PhoenixWin, Phoenix.SAGEService, Phoenix.xUnitTest) is a NOTE "not built here" with the Windows command.
#             No dotnet on PATH: "build blocked: .NET SDK not found" (FAIL).
#   tests     Windows only, when Phoenix.xUnitTest has a test file other than the template UnitTest1.cs: dotnet test.
#   pricing   when a .cs file changed: pricing-copies.ps1 -Changed.
#             FAIL when some pricing copies changed and others did not.
#   scripts   an edited existing script in PhoenixRepository/Assets/DB/ is a FAIL (released scripts never change); a new
#             .sql file there is a NOTE: never run by Claude, the developer runs it on a test company database first.
#   audit     when a new script adds a column to an audited table. The EF model says which triggers the live table has:
#             TRG_<Table>_Audit (its SQL is not in the repo): NOTE to check the live one; FAIL when the script brings
#             back a TRG_<Table>_Log trigger the model no longer lists. A table still on the TRG_<Table>_Log pair: PASS
#             when the new scripts add the column to both triggers and <Table>_Log, else FAIL naming what is missing.
#   EF model  a changed generated EF file (Phoenix.EFCore*) is a NOTE: the developer regenerates the model,
#             including CompiledModel/, after running the upgrade script.
# Exit: 0 when nothing FAILs; 1 when a check FAILs; 2 when the script could not run.
# Writes nothing itself; dotnet build writes bin/ and obj/ as usual. Prints at most 20 compiler error lines per build.
param([switch]$Plan, [ValidateSet('auto', 'windows', 'other')][string]$Platform = 'auto')

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }

function Out-Line([string]$State, [string]$Name, [string]$Text) {
    Write-Output ('{0,-4}  {1,-8}  {2}' -f $State, $Name, $Text)
}
function Invoke-Git([string[]]$GitArgs) {
    $o = & git @GitArgs 2>$null
    if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs[0]) failed" }
    return @($o | Where-Object { $_ })
}
function Invoke-Tool([string]$Exe, [string[]]$ToolArgs) {
    $o = & $Exe @ToolArgs 2>&1 | ForEach-Object { "$_" }
    return [pscustomobject]@{ Code = $LASTEXITCODE; Out = @($o) }
}
function Get-ErrorLines([string[]]$Lines, [string]$Root) {
    $seen = @{}
    $r = @()
    foreach ($l in $Lines) {
        if ($l -notmatch '(?i)\berror\b\s*[A-Z]{2,}\d+|: error |Build FAILED') { continue }
        $t = $l.Replace($Root, '').Trim()
        $t = $t -replace '\s*\[[^\]]*\.csproj[^\]]*\]$', ''
        if (-not $seen.ContainsKey($t)) { $seen[$t] = 1; $r += $t }
        if ($r.Count -ge 20) { break }
    }
    return $r
}

# Columns that new scripts add to audited tables: one object each with Column (Table.Column); Covered and Missing, the
# places that must have it too (the log table and the table's log triggers); Live, the table's TRG_<Table>_Audit when no
# new script has it with the column; and Revived, old log triggers a new script creates although the EF model dropped them.
# SQL comments are left out first.
function Get-AuditGaps([string[]]$NewScripts) {
    . ([IO.Path]::Combine($PSScriptRoot, 'lib', 'text.ps1'))
    $sql = @($NewScripts | ForEach-Object { Read-Text $_ }) -join "`nGO`n"
    $sql = [regex]::Replace($sql, '(?s)/\*.*?\*/|--[^\n]*', '')
    $type = '(?:n?varchar|n?char|int|bigint|smallint|tinyint|bit|decimal|numeric|money|smallmoney|float|real|date\w*|smalldatetime|time|uniqueidentifier|n?text|xml|varbinary|binary|image|rowversion)\b'
    $adds = foreach ($m in [regex]::Matches($sql, '(?is)\bALTER\s+TABLE\s+(?:\[?\w+\]?\s*\.\s*)*\[?(\w+)\]?\s+ADD\s+(.*?)(?=;|\bGO\b|\bALTER\b|\bEND\b|\z)')) {
        foreach ($c in [regex]::Matches($m.Groups[2].Value, "(?i)(?:^|,)\s*\[?(\w+)\]?\s+\[?$type")) { [pscustomobject]@{ Table = $m.Groups[1].Value; Column = $c.Groups[1].Value } }
    }
    if (-not $adds) { return }
    $objects = Read-Text 'PhoenixRepository/Assets/DB/1_DBObjects.sql'
    $modelFile = 'Phoenix.EFCore/Innovation2Entities.cs'
    $model = if (Test-Path -LiteralPath $modelFile) { Read-Text $modelFile } else { '' }
    foreach ($a in $adds) {
        $trigger = "TRG_$($a.Table)_Log(?:_Delete)?"
        $names = @([regex]::Matches($objects, "(?im)^\s*(?:CREATE|ALTER)\s+(?:OR\s+ALTER\s+)?TRIGGER\s+(?:\[?dbo\]?\.)?\[?($trigger)\]?\s") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $live = [regex]::Match($model, "(?i)HasTrigger\(""(TRG_$($a.Table)_Audit)""").Groups[1].Value
        $revived = @()
        if ($live) {
            $dropped = @($names | Where-Object { $model -notmatch "(?i)HasTrigger\(""$_""" })
            $names = @($names | Where-Object { $dropped -notcontains $_ })
            $revived = @($dropped | Where-Object { $sql -match "(?i)\bCREATE\s+(?:OR\s+ALTER\s+)?TRIGGER\s+(?:\[?dbo\]?\.)?\[?$_\]?\s" })
        }
        elseif ($names.Count -eq 0) { continue }                             # not an audited table
        $col = "(?<!\w)$($a.Column)(?!\w)"
        $have = @(); $miss = @()
        if ($live -and [regex]::Match($sql, "(?ims)\bTRIGGER\s+(?:\[?dbo\]?\.)?\[?$live\]?\s.*?(?=^\s*GO\s*$|\z)").Value -match "(?i)$col") { $have += $live; $live = '' }
        foreach ($n in $names) {
            $body = [regex]::Match($sql, "(?ims)\bTRIGGER\s+(?:\[?dbo\]?\.)?\[?$n\]?\s.*?(?=^\s*GO\s*$|\z)").Value
            if ($body -match "(?i)$col") { $have += $n } else { $miss += $n }
        }
        $log = "$($a.Table)_Log"
        if ($names.Count -eq 0) { }                                          # only the live trigger says if it uses a log table
        elseif (@($adds | Where-Object { $_.Table -ieq $log -and $_.Column -ieq $a.Column }).Count) { $have += $log } else { $miss += $log }
        [pscustomobject]@{ Column = "$($a.Table).$($a.Column)"; Covered = $have; Missing = $miss; Live = $live; Revived = $revived }
    }
}

try {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { [Console]::Error.WriteLine('verify: git is not on PATH (install.md, Requirements)'); exit 2 }
    $top = (& git rev-parse --show-toplevel 2>$null)
    if ($LASTEXITCODE -ne 0 -or -not $top) { [Console]::Error.WriteLine('verify: not inside a git repository'); exit 2 }
    $here = (Get-Location).ProviderPath
    if ([IO.Path]::GetFullPath($top).TrimEnd('/', '\') -ne [IO.Path]::GetFullPath($here).TrimEnd('/', '\')) {
        [Console]::Error.WriteLine('verify: run it from the repo root'); exit 2
    }
    $root = [IO.Path]::GetFullPath($here).TrimEnd('/', '\') + [IO.Path]::DirectorySeparatorChar
    $onWindows = if ($Platform -eq 'auto') { $env:OS -eq 'Windows_NT' } else { $Platform -eq 'windows' }

    # ---- changes (uncommitted)
    $changed = @(Invoke-Git @('diff', 'HEAD', '--name-only')) + @(Invoke-Git @('ls-files', '--others', '--exclude-standard'))
    $changed = @($changed | ForEach-Object { $_.Replace('\', '/') } | Where-Object { $_ -notmatch '^(\.claude|eval)/' } | Sort-Object -Unique)
    $added = @(Invoke-Git @('ls-files', '--others', '--exclude-standard')) + @(Invoke-Git @('diff', 'HEAD', '--name-only', '--diff-filter=A'))
    $added = @($added | ForEach-Object { $_.Replace('\', '/') })
    $cs = @($changed | Where-Object { $_ -match '\.cs$' })
    if ($changed.Count -eq 0) { Out-Line 'NOTE' 'changes' 'nothing uncommitted: run verify after editing and before committing; building anyway' }
    else { Out-Line 'NOTE' 'changes' ("$($changed.Count) file(s) changed, $($cs.Count) of them C#") }

    $fail = 0; $pass = 0
    $dotnet = Get-Command dotnet -ErrorAction SilentlyContinue

    # ---- build
    $winOnly = @(
        @{ Dir = 'PhoenixWin/'; Name = 'PhoenixWin (desktop app)' },
        @{ Dir = 'Phoenix.SAGEService/'; Name = 'Phoenix.SAGEService' },
        @{ Dir = 'Phoenix.xUnitTest/'; Name = 'Phoenix.xUnitTest' })
    $buildArgs = if ($onWindows) { @('build', 'Phoenix.sln', '-nologo', '-v', 'q') } else { @('build', 'Phoneix.API/Phoenix.API.csproj', '-nologo', '-v', 'q') }
    $buildWhat = if ($onWindows) { 'the whole solution (Phoenix.sln)' } else { 'Phoneix.API, PhoenixRepository, Phoenix.EFCore, Phoenix.EFCore.Master' }
    if ($Plan) { Out-Line 'PLAN' 'build' ("dotnet " + ($buildArgs -join ' ') + "  ($buildWhat)") }
    elseif (-not $dotnet) { Out-Line 'FAIL' 'build' 'build blocked: .NET SDK not found (dotnet is not on PATH)'; $fail++ }
    else {
        $b = Invoke-Tool 'dotnet' $buildArgs
        if ($b.Code -eq 0) { Out-Line 'PASS' 'build' "0 errors: $buildWhat"; $pass++ }
        else {
            Out-Line 'FAIL' 'build' "dotnet $($buildArgs[0..1] -join ' ') failed (exit $($b.Code)): $buildWhat"; $fail++
            foreach ($e in (Get-ErrorLines $b.Out $root)) { Write-Output "        $e" }
        }
    }
    if (-not $onWindows) {
        foreach ($w in $winOnly) {
            if (@($changed | Where-Object { $_.StartsWith($w.Dir) }).Count -gt 0) {
                Out-Line 'NOTE' 'build' "$($w.Name) changed but is not built here (Windows only). On Windows: dotnet build Phoenix.sln"
            }
        }
    }

    # ---- tests (Windows only; the test project targets Windows)
    $testFiles = @(Invoke-Git @('ls-files', ':(top)Phoenix.xUnitTest/*.cs') | Where-Object { $_ -notmatch '/(UnitTest1|GlobalUsings|AssemblyInfo)\.cs$' -and $_ -notmatch '/(obj|bin)/' })
    if ($testFiles.Count -eq 0 -and @($added | Where-Object { $_ -match '^Phoenix\.xUnitTest/.+\.cs$' }).Count -gt 0) { $testFiles = @('new') }
    if ($testFiles.Count -eq 0) { Out-Line 'SKIP' 'tests' 'Phoenix.xUnitTest has no real tests yet (only the template UnitTest1.cs)' }
    elseif (-not $onWindows) { Out-Line 'SKIP' 'tests' 'Phoenix.xUnitTest targets Windows. On Windows: dotnet test Phoenix.xUnitTest/Phoenix.xUnitTest.csproj' }
    elseif ($Plan) { Out-Line 'PLAN' 'tests' 'dotnet test Phoenix.xUnitTest/Phoenix.xUnitTest.csproj --no-build -nologo -v q' }
    elseif (-not $dotnet) { Out-Line 'FAIL' 'tests' 'tests blocked: .NET SDK not found'; $fail++ }
    else {
        $t = Invoke-Tool 'dotnet' @('test', 'Phoenix.xUnitTest/Phoenix.xUnitTest.csproj', '--no-build', '-nologo', '-v', 'q')
        $sum = @($t.Out | Where-Object { $_ -match '(?i)(Passed|Failed)!|Total tests' } | Select-Object -Last 1)
        if ($t.Code -eq 0) { Out-Line 'PASS' 'tests' ("$sum".Trim()); $pass++ } else { Out-Line 'FAIL' 'tests' ("$sum".Trim()); $fail++ }
    }

    # ---- pricing copies
    if ($cs.Count -eq 0) { Out-Line 'SKIP' 'pricing' 'no C# file changed' }
    else {
        if ($Plan) { Out-Line 'PLAN' 'pricing' 'pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 -Changed' }
        else {
            $p = Invoke-Tool 'pwsh' @('-NoProfile', '-NonInteractive', '-File', '.claude/scripts/pricing-copies.ps1', '-Changed')
            $first = @($p.Out | Where-Object { $_ -match '^pricing-copies -Changed' } | Select-Object -First 1)
            if ($p.Code -eq 0) { Out-Line 'PASS' 'pricing' ("$first".Trim()); $pass++ }
            elseif ($p.Code -eq 1) {
                Out-Line 'FAIL' 'pricing' ("partial change: $("$first".Trim()). Each NOT CHANGED copy needs the change or a stated reason"); $fail++
                $in = $false; $n = 0
                foreach ($l in $p.Out) {
                    if ($l -match '^NOT CHANGED') { $in = $true; continue }
                    if ($in -and $l -match '^\S') { break }
                    if ($in -and $l.Trim() -and $n -lt 20) { Write-Output "        not changed: $(($l.Trim() -split '\s{2,}')[1..9] -join '  ')"; $n++ }
                }
            }
            else { Out-Line 'FAIL' 'pricing' "pricing-copies could not run (exit $($p.Code))"; $fail++ }
        }
    }

    # ---- database scripts and EF model
    $db = 'PhoenixRepository/Assets/DB/'
    $dbChanged = @($changed | Where-Object { $_.StartsWith($db) })
    foreach ($f in $dbChanged) {
        if ($added -contains $f) { Out-Line 'NOTE' 'scripts' "$f is new: not run by Claude. Run it on a test company database (and its log database if it says so), then on every company" }
        else { Out-Line 'FAIL' 'scripts' "$f is a released script and was edited: revert it and put the change in a NEW upgrade script"; $fail++ }
    }
    foreach ($g in @(Get-AuditGaps @($dbChanged | Where-Object { $added -contains $_ -and $_ -match '\.sql$' }))) {
        if ($g.Missing.Count) { Out-Line 'FAIL' 'audit' "$($g.Column) is not in $($g.Missing -join ', '): add it to the new script, or say why it isn't logged"; $fail++ }
        elseif ($g.Covered.Count) { Out-Line 'PASS' 'audit' "$($g.Column): the script covers $($g.Covered -join ', ') (not run)"; $pass++ }
        if ($g.Revived.Count) { Out-Line 'FAIL' 'audit' "$($g.Column): the script brings back $($g.Revived -join ', '), which the EF model no longer lists. Take them out"; $fail++ }
        if ($g.Live) { Out-Line 'NOTE' 'audit' "$($g.Column): the table is audited by $($g.Live), whose SQL is not in the repo. Check its live definition: does it need the column?" }
    }
    $ef = @($changed | Where-Object { $_ -match '^Phoenix\.EFCore(\.Master)?/' -and $_ -notmatch '/CompiledModel/' })
    if ($ef.Count -gt 0) { Out-Line 'NOTE' 'EF model' "$($ef.Count) EF file(s) changed: regenerate the model, including CompiledModel/, after running the upgrade script" }
    if (@($changed | Where-Object { $_ -match '/CompiledModel/' }).Count -gt 0) { Out-Line 'FAIL' 'EF model' 'CompiledModel/ was edited by hand: revert it; it is only ever regenerated'; $fail++ }

    $total = if ($fail -gt 0) { "verify: FAIL ($fail failed, $pass passed)" } elseif ($Plan) { 'verify: PLAN only, nothing run' } else { "verify: PASS ($pass passed)" }
    Write-Output $total
    if ($fail -gt 0) { exit 1 }
    exit 0
}
catch {
    [Console]::Error.WriteLine("verify: could not run: $($_.Exception.Message)")
    exit 2
}
