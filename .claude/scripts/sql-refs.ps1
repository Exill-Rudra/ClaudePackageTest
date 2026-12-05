#requires -Version 7.0
# SQL references: where a SQL name is defined, and which SQL objects mention it, in the tracked database scripts.
#   pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Name <identifier>        (run from the repo root)
#   pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Definition <identifier>  (one object's definition)
#
# Read-only. Runs git only for "ls-files" and "rev-parse", writes nothing, and opens only tracked
# PhoenixRepository/Assets/DB/*.sql (top level; 1_DBObjects.sql is UTF-16), decoded by byte-order mark through
# lib/text.ps1. A path that is a symbolic link is skipped. settings.json allows -Name * and -Definition *: safe only because of the check below.
# -Name: one SQL identifier (letters, digits, _; up to 128), e.g. a proc, function, view, table or column. Anything
# else exits 2. Matching is whole-word and case-insensitive, so [dbo].[Name] and dbo.Name match; "--" comment lines and
# PRINT lines are skipped (block comments are not); @variables and #temp names do not match.
# An object runs from its CREATE/ALTER line (proc, function, trigger, view, table, type, index) to the next GO or
# the next CREATE/ALTER (a #temp table created inside a proc stays part of the proc). A match outside any object is
# reported as "(script)".
# Output: header, then one row per object: defines (CREATE of the name) | alters (ALTER of it) | references, type, object › path:line (first matching line) and
# the number of matching lines. -Name never prints the text of a SQL line.
# -Definition: prints the definition of the object(s) with that name (each CREATE/ALTER of it), line-numbered, to
# check parameter, return and column types. It reads ONLY PhoenixRepository/Assets/DB/1_DBObjects.sql, never the
# seed, log or data scripts. Same object boundaries; at most 300 lines per object and 600 lines in total (the rest is
# counted, not printed; past 600 the output ends with "narrow the name").
# Give -Name or -Definition, not both.
# Exit: 0 (also when nothing is found); 2 for a bad name or if the script could not run.
param([string]$Name = '', [string]$Definition = '')

$ErrorActionPreference = 'Stop'
$DbDir = 'PhoenixRepository/Assets/DB/'
$ObjectsFile = 'PhoenixRepository/Assets/DB/1_DBObjects.sql'
$MaxLines = 300
$MaxTotal = 600
$SqlObj = [regex]'(?i)^\s*(CREATE|ALTER)\s+(?:OR\s+ALTER\s+)?(?:UNIQUE\s+)?(?:(?:NON)?CLUSTERED\s+)?(PROC|PROCEDURE|FUNCTION|TRIGGER|VIEW|TABLE|TYPE|INDEX)\s+([^\s(]+)'

try {
    if ($Name -and $Definition) { throw 'give -Name or -Definition, not both' }
    $mode = if ($Definition) { 'Definition' } else { 'Name' }
    if ($Definition) { $Name = $Definition }
    if ($Name -cnotmatch '^[A-Za-z_][A-Za-z0-9_]{0,127}\z') { throw "give -$mode one SQL identifier: letters, digits and _ only" }
    . (Join-Path $PSScriptRoot 'lib/text.ps1')
    $top = & git rev-parse --show-toplevel 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'not in a git repository' }
    if ([IO.Path]::GetFullPath($top).TrimEnd('/', '\') -ne [IO.Path]::GetFullPath($PWD.Path).TrimEnd('/', '\')) { throw 'run it from the repo root' }
    $commit = & git rev-parse --short HEAD 2>$null
    if ($LASTEXITCODE -ne 0) { $commit = 'no commit' }
    $files = & git ls-files -z -- "$DbDir*"
    if ($LASTEXITCODE -ne 0) { throw 'git ls-files failed' }
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

    if ($mode -eq 'Definition') {
        $out = [Collections.Generic.List[string]]::new()
        $n = 0
        if (@((@($files) -join "`n") -split "`0") -ccontains $ObjectsFile -and (Test-Openable $ObjectsFile)) {
            $lines = (Read-Text $ObjectsFile) -split '\r?\n'
            $in = $false; $shown = 0; $more = 0; $total = 0; $cut = 0
            $end = { if ($in -and $more) { $out.Add("  … $more more lines not shown") } }
            for ($i = 0; $i -lt $lines.Count; $i++) {
                $t = $lines[$i]
                $m = $SqlObj.Match($t)
                if ($m.Success -and $m.Groups[3].Value -match '^\[?[#@]') { $m = [Text.RegularExpressions.Match]::Empty }
                if ($m.Success -or $t -match '(?i)^\s*GO\s*$') {
                    & $end; $in = $false
                    if ($m.Success -and (($m.Groups[3].Value -split '\.')[-1].Trim('[', ']', '"') -ieq $Name)) {
                        $in = $true; $shown = 0; $more = 0; $n++
                        $out.Add("--- $ObjectsFile`:$($i + 1)")
                    }
                }
                if (-not $in) { continue }
                if ($total -ge $MaxTotal) { $cut++ }
                elseif ($shown -lt $MaxLines) { $out.Add(('{0,6}  {1}' -f ($i + 1), $t)); $shown++; $total++ } else { $more++ }
            }
            & $end
            if ($cut) { $out.Add("  … stopped at $MaxTotal lines in total; $cut more lines of $Name not shown. Narrow the name (one object per call), or read the file at the --- lines above.") }
        }
        [Console]::Out.WriteLine("sql-refs -Definition $Name @ $commit  objects $n ($ObjectsFile only; at most $MaxLines lines each, $MaxTotal in total)")
        $out | ForEach-Object { [Console]::Out.WriteLine($_) }
        exit 0
    }

    $word = [regex]('(?i)(?<![\w@#$])' + $Name + '(?![\w$#])')
    $rows = [Collections.Generic.List[object]]::new()
    $paths = @((@($files) -join "`n") -split "`0" | Where-Object { $_ -and $_.Substring($DbDir.Length) -match '(?i)^[^/]+\.sql$' } | Sort-Object { $_ } -CaseSensitive)
    foreach ($p in $paths) {
        if (-not (Test-Openable $p)) { continue }
        $lines = (Read-Text $p) -split '\r?\n'
        $cur = $null
        $flush = { if ($cur -and $cur.Count) { $rows.Add($cur) } }
        for ($i = 0; $i -le $lines.Count; $i++) {
            $t = if ($i -lt $lines.Count) { $lines[$i] } else { $null }
            if ($null -eq $t) { & $flush; break }
            $m = $SqlObj.Match($t)
            if ($m.Success -and $m.Groups[3].Value -match '^\[?[#@]') { $m = [Text.RegularExpressions.Match]::Empty }   # #temp inside a proc
            if ($m.Success -or $t -match '(?i)^\s*GO\s*$') {
                & $flush; $cur = $null
                if (-not $m.Success) { continue }
                $type = switch -regex ($m.Groups[2].Value) { '(?i)^PROC' { 'proc' } '(?i)^FUNC' { 'function' } '(?i)^TRIG' { 'trigger' } '(?i)^VIEW' { 'view' } '(?i)^TABLE' { 'table' } '(?i)^INDEX' { 'index' } default { 'type' } }
                $obj = ($m.Groups[3].Value -split '\.')[-1].Trim('[', ']', '"')
                $defines = $obj -ieq $Name
                $cur = [pscustomobject]@{ Kind = $(if (-not $defines) { 'references' } elseif ($m.Groups[1].Value -ieq 'CREATE') { 'defines' } else { 'alters' }); Type = $type; Object = $obj; Path = $p; Line = $i + 1; Count = 0 }
                if ($defines) { $cur.Count = 1; continue }
            }
            if ($t -match '^\s*(--|PRINT\b)' -or -not $word.IsMatch($t)) { continue }
            if (-not $cur) { $cur = [pscustomobject]@{ Kind = 'references'; Type = '(script)'; Object = '(script)'; Path = $p; Line = $i + 1; Count = 0 } }
            if ($cur.Count -eq 0) { $cur.Line = $i + 1 }
            $cur.Count++
        }
    }
    $def = @($rows | Where-Object Kind -eq 'defines').Count; $alt = @($rows | Where-Object Kind -eq 'alters').Count
    $out = @("sql-refs $Name @ $commit  defines $def, alters $alt, references $($rows.Count - $def - $alt) (whole word, case ignored; -- comments and PRINT skipped)")
    foreach ($r in @($rows | Where-Object Kind -eq 'defines') + @($rows | Where-Object Kind -eq 'alters') + @($rows | Where-Object Kind -eq 'references')) {
        $out += '  {0,-10} {1,-9} {2} › {3}:{4}  ({5} line{6})' -f $r.Kind, $r.Type, $r.Object, $r.Path, $r.Line, $r.Count, $(if ($r.Count -eq 1) { '' } else { 's' })
    }
    $out | ForEach-Object { [Console]::Out.WriteLine($_) }
    exit 0
}
catch {
    [Console]::Error.WriteLine("sql-refs: could not run ($($_.Exception.Message)).")
    exit 2
}
