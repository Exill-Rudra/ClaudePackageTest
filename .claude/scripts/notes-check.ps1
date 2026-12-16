#requires -Version 7.0
# notes-check: are the kit's notes still true to the code? Checks every [inferred from code: … @ sha] tag in
# .claude/docs/, .claude/rules/ and, v0.6, the team's lessons in docs/team/lessons/:
#   - each named file exists in the repo (tracked; matched by path suffix or file name);
#   - each named symbol occurs in that file (C# and SQL; UTF-16 1_DBObjects.sql decoded like sql-refs);
#   - each file:line is within the file;
#   - stale: tagged files changed between the tag's commit and HEAD (git diff --name-only).
# Usage (from the repo root): pwsh -NoProfile -File .claude/scripts/notes-check.ps1 [-Check] [-All]
#   default: problems, stale notes and a summary; -All also prints every OK; -Check: exit 1 on any MISSING.
# Read-only: writes nothing; runs git only for rev-parse, ls-files and diff. Never opens config or secret files.
param([switch]$Check, [switch]$All)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$Secret = '(?i)(^|/)(appsettings[^/]*\.json|app\.config|web\.config|nuget\.config|settings\.designer\.cs)$|\.(pubxml|pubxml\.user|pfx|publishsettings)$'
try {
    $top = & git rev-parse --show-toplevel 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'not in a git repository' }
    if ([IO.Path]::GetFullPath($top).TrimEnd('/', '\') -ne [IO.Path]::GetFullPath($PWD.Path).TrimEnd('/', '\')) { throw 'run it from the repo root' }
    . (Join-Path $PSScriptRoot 'lib/text.ps1')
    . (Join-Path (Split-Path $PSScriptRoot -Parent) 'hooks/lib/notes-tags.ps1')
    $commit = & git rev-parse --short HEAD 2>$null

    $byName = @{}; $byPath = @{}
    foreach ($p in @(& git ls-files)) {
        if ($p -match '^\.claude/' -or $p -match '^eval/') { continue }
        $byPath[$p.ToLowerInvariant()] = $p
        $n = [IO.Path]::GetFileName($p).ToLowerInvariant()
        if (-not $byName.ContainsKey($n)) { $byName[$n] = [Collections.Generic.List[string]]::new() }
        $byName[$n].Add($p)
    }
    function Resolve-Tagged([string]$F) {
        $l = $F.ToLowerInvariant()
        if ($l.Contains('/')) { return @($byPath.Keys | Where-Object { $_ -eq $l -or $_.EndsWith('/' + $l) } | ForEach-Object { $byPath[$_] }) }
        if ($byName.ContainsKey($l)) { return @($byName[$l]) }
        return @()
    }
    $textCache = @{}
    function Get-FileText([string]$P) {
        if ($P -match $Secret) { return $null }
        if (-not $textCache.ContainsKey($P)) { $textCache[$P] = if (Test-Openable $P) { Read-Text $P } else { $null } }
        return $textCache[$P]
    }
    # Regexes that would show the symbol; @() when it can't be checked (plain description).
    function Get-SymbolRx([string]$S) {
        $s = $S.Trim().Trim('`').Trim()
        $cands = [Collections.Generic.List[string]]::new()
        if ($s.StartsWith('(')) {
            foreach ($m in [regex]::Matches($s, '[A-Za-z_][\w.]*[A-Z_][\w.]*')) {
                $id = ($m.Value -split '\.')[-1]; if ($id.Length -ge 4) { $cands.Add($id) }
            }
        } else {
            $s = [regex]::Replace($s, '\s*\([^)]*\)\s*$', '')          # trailing note: "Name (proc `X`)"
            $s = [regex]::Replace($s, '\((Async|s|es|New)\)', '')     # GetX(Async), GetX(s)
            $s = $s.Trim().Trim('`')
            if (-not $s) { return @() }
            $cands.Add($s)
            $first = ($s -split '\s+')[0]
            if ($first -ne $s) { $cands.Add($first) }
        }
        # Each candidate is a set of regexes that must ALL match; Class.Method also passes when both names occur.
        $sets = [Collections.Generic.List[object]]::new()
        foreach ($c in $cands) {
            $sets.Add(@(New-SymbolRx $c))
            if ($c -match '^[A-Za-z_]\w*(\.[A-Za-z_]\w*)+$' -and $c -notmatch '^(?i)dbo\.') { $sets.Add(@($c -split '\.' | ForEach-Object { New-SymbolRx $_ })) }
        }
        foreach ($x in $sets) { , [object[]]$x }   # one array (all must match) per candidate
    }
    function New-SymbolRx([string]$C) {
        $e = [regex]::Escape($C) -replace '\\ ', '\s+' -replace '…', '\w*'
        $pre = if ($C -match '^\w') { '(?<![\w])' } else { '' }
        $post = if ($C -match '\w$') { '(?![\w])' } else { '' }
        return [regex]('(?i)' + $pre + $e + $post)
    }

    $tags = Get-NoteTags (Join-Path $PWD '.claude')
    # v0.6: lessons recorded by kit-update in the developer's repo (docs/team/lessons/) are checked the same way.
    foreach ($lt in (Get-NoteTags $PWD.Path @('docs/team/lessons'))) { $tags.Add($lt) }
    $ok = 0; $missing = 0; $unchecked = 0
    $rows = [Collections.Generic.List[string]]::new()
    foreach ($t in $tags) {
        $where = "$($t.Note):$($t.Line)"
        foreach ($g in $t.Groups) {
            $paths = [Collections.Generic.List[string]]::new()
            foreach ($f in $g.Files) {
                $r = @(Resolve-Tagged $f)
                if ($r.Count -eq 0) { $missing++; $rows.Add("FILE MISSING    $where  $f"); continue }
                if ($All) { $rows.Add("OK              $where  $f") }
                $ok++; foreach ($x in $r) { $paths.Add($x) }
            }
            if ($paths.Count -eq 0) { continue }
            foreach ($ln in $g.Lines) {
                $r = @(Resolve-Tagged $ln.File); if ($r.Count -eq 0) { continue }
                $max = ($r | ForEach-Object { $tx = Get-FileText $_; if ($null -ne $tx) { ($tx.TrimEnd("`r", "`n") -split "`n").Count } else { 0 } } | Measure-Object -Maximum).Maximum
                if ($ln.Line -gt $max) { $missing++; $rows.Add("LINE MISSING    $where  $($ln.File):$($ln.Line) (file has $max lines)") }
                else { $ok++; if ($All) { $rows.Add("OK              $where  $($ln.File):$($ln.Line)") } }
            }
            foreach ($sym in $g.Symbols) {
                $rxs = @(Get-SymbolRx $sym)
                if ($rxs.Count -eq 0) { $unchecked++; continue }
                $found = $false
                foreach ($p in $paths) {
                    $tx = Get-FileText $p; if ($null -eq $tx) { continue }
                    foreach ($set in $rxs) { if (@($set | Where-Object { -not $_.IsMatch($tx) }).Count -eq 0) { $found = $true; break } }
                    if ($found) { break }
                }
                if ($found) { $ok++; if ($All) { $rows.Add("OK              $where  $($g.Files -join ', ') › $sym") } }
                else { $missing++; $rows.Add("SYMBOL MISSING  $where  $($g.Files -join ', ') › $sym") }
            }
        }
    }
    $stale = Get-StaleNotes $PWD.Path $tags

    "notes-check @ ${commit}: $($tags.Count) tags; $ok OK, $missing MISSING, $unchecked descriptions not checkable"
    foreach ($r in $rows) { $r }
    if ($stale.Count -eq 0) { 'stale: none (no tagged file changed since its tag''s commit)' }
    foreach ($s in $stale) {
        if ($s.Error) { "STALE?          $($s.Note): verified at $($s.Sha), a commit this clone does not have" }
        else { "STALE           $($s.Note): $($s.Changed.Count) tagged file(s) changed since $($s.Sha): $(($s.Changed | Select-Object -First 6) -join ', ')" }
    }
    if ($Check -and $missing -gt 0) { exit 1 }
    exit 0
}
catch {
    [Console]::Error.WriteLine("notes-check: $($_.Exception.Message)")
    exit 2
}
