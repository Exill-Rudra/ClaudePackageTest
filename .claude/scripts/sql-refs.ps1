#requires -Version 7.0
# SQL references: where a SQL name is defined, and which SQL objects mention it, in the tracked database scripts.
#   pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Name <identifier> [<identifier> ...]        (run from the repo root)
#   pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Definition <identifier> [<identifier> ...]  (each object's definition)
# Up to 5 names in one call: much quicker than one call each, because the scripts are read once.
#
# Read-only. Runs git only for "ls-files" and "rev-parse", writes nothing, and opens only tracked
# PhoenixRepository/Assets/DB/*.sql (top level; 1_DBObjects.sql is UTF-16), decoded by byte-order mark through
# lib/text.ps1. A path that is a symbolic link is skipped. settings.json allows -Name * and -Definition *: safe only because of the check below.
# A name: one SQL identifier (letters, digits, _; up to 128), e.g. a proc, function, view, table or column. Anything
# else exits 2. Matching is whole-word and case-insensitive, so [dbo].[Name] and dbo.Name match; "--" comment lines and
# PRINT lines are skipped (block comments are not); @variables and #temp names do not match.
# An object runs from its CREATE/ALTER line (proc, function, trigger, view, table, type, index) to the next GO or
# the next CREATE/ALTER (a #temp table created inside a proc stays part of the proc). A match outside any object is
# reported as "(script)". The scan is in lib/sql.ps1, shared with phx-find.
# Output, for each name: a header, then one row per object: defines (CREATE of the name) | alters (ALTER of it) | references, type, object › path:line (first matching line) and
# the number of matching lines. -Name never prints the text of a SQL line.
# -Definition: prints the definition of the object(s) with that name (each CREATE/ALTER of it), line-numbered, to
# check parameter, return and column types. It reads ONLY PhoenixRepository/Assets/DB/1_DBObjects.sql, never the
# seed, log or data scripts. Same object boundaries; at most 300 lines per object and 600 lines in one call (the rest is
# counted, not printed; past 600 the output ends with "narrow the name").
# Give -Name or -Definition, not both.
# Exit: 0 (also when nothing is found); 2 for a bad name or if the script could not run.
[CmdletBinding(PositionalBinding = $false)]
param([string]$Name = '', [string]$Definition = '', [Parameter(ValueFromRemainingArguments)][string[]]$More = @())

$ErrorActionPreference = 'Stop'
$ObjectsFile = 'PhoenixRepository/Assets/DB/1_DBObjects.sql'
$MaxNames = 5
$MaxLines = 300
$MaxTotal = 600

# The definition of each object called $Id, as output lines. $Budget.Left is what the call may still print.
function Get-Definition([string]$Id, [regex]$Word, $Script, $Budget) {
    $out = [Collections.Generic.List[string]]::new()
    $n = 0; $cut = 0
    foreach ($i in $(if ($Script) { Get-MatchLines $Script $Word })) {
        $h = Get-SqlHeader $Script.Lines[$i]
        if (-not $h -or $h.Name -ine $Id) { continue }
        $end = (Get-SqlObjectAt $Script ($i + 1)).End
        $n++; $out.Add("--- $ObjectsFile`:$($i + 1)")
        $show = [Math]::Min([Math]::Min($end - $i, $MaxLines), $Budget.Left)
        for ($k = $i; $k -lt $i + $show; $k++) { $out.Add(('{0,6}  {1}' -f ($k + 1), $Script.Lines[$k].TrimEnd("`r"))) }
        $Budget.Left -= $show
        $rest = $end - $i - $show
        if ($rest -and $Budget.Left -eq 0) { $cut += $rest } elseif ($rest) { $out.Add("  … $rest more lines not shown") }
    }
    if ($cut) { $out.Add("  … stopped at $MaxTotal lines in total; $cut more lines of $Id not shown. Narrow the name (one object per call), or read the file at the --- lines above.") }
    "sql-refs -Definition $Id @ $commit  objects $n ($ObjectsFile only; at most $MaxLines lines each, $MaxTotal in total)"
    $out
}

# The objects that define, alter or mention $Id, as output lines.
function Get-References([string]$Id, [regex]$Word, $Scripts) {
    $rows = @(foreach ($s in $Scripts) { Find-SqlObjects $s $Word })
    $def = @($rows | Where-Object Kind -eq 'defines'); $alt = @($rows | Where-Object Kind -eq 'alters'); $ref = @($rows | Where-Object Kind -eq 'references')
    "sql-refs $Id @ $commit  defines $($def.Count), alters $($alt.Count), references $($ref.Count) (whole word, case ignored; -- comments and PRINT skipped)"
    foreach ($r in $def + $alt + $ref) {
        '  {0,-10} {1,-9} {2} › {3}:{4}  ({5} line{6})' -f $r.Kind, $r.Type, $r.Object, $r.Path, $r.Line, $r.Count, $(if ($r.Count -eq 1) { '' } else { 's' })
    }
}

try {
    if ($Name -and $Definition) { throw 'give -Name or -Definition, not both' }
    $mode = if ($Definition) { 'Definition' } else { 'Name' }
    $ids = @($(if ($Definition) { $Definition } else { $Name })) + $More
    if ($ids.Count -gt $MaxNames) { throw "give at most $MaxNames names in one call" }
    foreach ($id in $ids) {
        if ($id -cnotmatch '^[A-Za-z_][A-Za-z0-9_]{0,127}\z') { throw "give -$mode one SQL identifier (or several, separated by spaces): letters, digits and _ only" }
    }
    foreach ($lib in 'text', 'sql') { . ([IO.Path]::Combine($PSScriptRoot, 'lib', "$lib.ps1")) }
    $commit = Get-RepoCommit
    $paths = @(Get-SqlPaths | Where-Object { ($mode -eq 'Name' -or $_ -ceq $ObjectsFile) -and (Test-Openable $_) })
    $scripts = @($paths | ForEach-Object { Read-SqlScript $_ })
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

    $budget = @{ Left = $MaxTotal }
    foreach ($id in $ids) {
        $word = [regex]('(?i)(?<![\w@#$])' + $id + '(?![\w$#])')
        $lines = if ($mode -eq 'Definition') { Get-Definition $id $word $scripts[0] $budget } else { Get-References $id $word $scripts }
        foreach ($l in $lines) { [Console]::Out.WriteLine($l) }
    }
    exit 0
}
catch {
    [Console]::Error.WriteLine("sql-refs: could not run ($($_.Exception.Message)).")
    exit 2
}
