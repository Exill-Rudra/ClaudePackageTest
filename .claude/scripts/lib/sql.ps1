# Shared by phx-find.ps1 and sql-refs.ps1 (dot-sourced after lib/text.ps1): finds names in the tracked database scripts.
# Read-only. A script is read once and can then be searched for several names. The work starts from the matches and
# looks outwards for the object around each one, so the rest of the 2 MB in 1_DBObjects.sql is never walked.

$DbDir = 'PhoenixRepository/Assets/DB/'
$SqlObj = [regex]'(?i)^\s*(CREATE|ALTER)\s+(?:OR\s+ALTER\s+)?(?:UNIQUE\s+)?(?:(?:NON)?CLUSTERED\s+)?(PROC|PROCEDURE|FUNCTION|TRIGGER|VIEW|TABLE|TYPE|INDEX)\s+([^\s(]+)'
# A line that may start or end an object, searched forwards and backwards from a match.
$SqlEdge = '(?im)^[^\S\n]*(?:CREATE|ALTER|GO)\b'
$SqlEdgeNext = [regex]$SqlEdge
$SqlEdgeBack = [regex]::new($SqlEdge, 'RightToLeft')

# The tracked *.sql files at the top level of the database folder.
function Get-SqlPaths {
    [string[]]$paths = @(Get-Tracked "$DbDir*" | Where-Object { $_.Substring($DbDir.Length) -match '(?i)^[^/]+\.sql$' })
    [Array]::Sort($paths, [StringComparer]::Ordinal)
    return $paths
}

# A script ready to search: its lines, and the position in the text where each one starts.
function Read-SqlScript([string]$Path) {
    $text = Read-Text $Path
    $lines = $text.Split("`n")
    $starts = [int[]]::new($lines.Length)
    $at = 0
    for ($i = 0; $i -lt $lines.Length; $i++) { $starts[$i] = $at; $at += $lines[$i].Length + 1 }
    return [pscustomobject]@{ Path = $Path; Text = $text; Lines = $lines; Starts = $starts }
}

# The number (from 0) of the line that holds a position in the text.
function Get-LineAt($Script, [int]$Position) {
    $k = [Array]::BinarySearch($Script.Starts, $Position)
    if ($k -ge 0) { return $k }
    return -bnot $k - 1
}

# The numbers of the lines where a pattern matches, in order. The pattern must not match across a line break.
function Get-MatchLines($Script, [regex]$Rx) {
    $last = -1
    foreach ($m in $Rx.Matches($Script.Text)) {
        $k = Get-LineAt $Script $m.Index
        if ($k -ne $last) { $k; $last = $k }
    }
}

# The name of the object a CREATE/ALTER line opens, with the line's match; $null for any other line. A #temp table or
# @table variable made inside a proc is part of the proc.
function Get-SqlHeader([string]$Line) {
    $m = $SqlObj.Match($Line)
    if (-not $m.Success -or $m.Groups[3].Value -match '^\[?[#@]') { return $null }
    $type = switch -regex ($m.Groups[2].Value) { '(?i)^PROC' { 'proc' } '(?i)^FUNC' { 'function' } '(?i)^TRIG' { 'trigger' } '(?i)^VIEW' { 'view' } '(?i)^TABLE' { 'table' } '(?i)^INDEX' { 'index' } default { 'type' } }
    return [pscustomobject]@{ Verb = $m.Groups[1].Value.ToUpperInvariant(); Type = $type; Name = ($m.Groups[3].Value -split '\.')[-1].Trim('[', ']', '"') }
}

# The object around a line: Header ($null outside any object) and End (the number of the line that ends it).
# It runs from its CREATE/ALTER line to the next GO or the next CREATE/ALTER.
function Get-SqlObjectAt($Script, [int]$Line) {
    $o = [pscustomobject]@{ Header = $null; End = $Script.Lines.Length }
    if ($Line -ge $Script.Lines.Length) { return $o }
    for ($m = $SqlEdgeBack.Match($Script.Text, $Script.Starts[$Line]); $m.Success; $m = $m.NextMatch()) {
        $k = Get-LineAt $Script $m.Index
        if ($k -ge $Line) { continue }
        $o.Header = Get-SqlHeader $Script.Lines[$k]
        if ($o.Header -or $Script.Lines[$k] -match '(?i)^\s*GO\s*$') { break }
    }
    for ($m = $SqlEdgeNext.Match($Script.Text, $Script.Starts[$Line]); $m.Success; $m = $m.NextMatch()) {
        $k = Get-LineAt $Script $m.Index
        if ($Script.Lines[$k] -match '(?i)^\s*GO\s*$' -or (Get-SqlHeader $Script.Lines[$k])) { $o.End = $k; break }
    }
    return $o
}

# One row per object that defines, alters or mentions the name $Rx matches: Kind, Type, Object, Path, Line (the first
# matching line), Count (matching lines) and Text (that first line). A match outside any object is "(script)".
# "--" and PRINT lines don't count.
function Find-SqlObjects($Script, [regex]$Rx) {
    $row = $null; $end = -1                                           # the open row, and the line where its object ends
    foreach ($i in Get-MatchLines $Script $Rx) {
        $t = $Script.Lines[$i].TrimEnd("`r")
        if ($t -match '(?i)^\s*GO\s*$') { continue }
        $h = Get-SqlHeader $t
        if ($h -or $i -ge $end) {
            if ($row -and $row.Count) { $row }
            $around = if ($h) { $null } else { Get-SqlObjectAt $Script $i }
            $end = if ($h) { (Get-SqlObjectAt $Script ($i + 1)).End } else { $around.End }
            $head = if ($h) { $h } else { $around.Header }
            $row = [pscustomobject]@{ Kind = 'references'; Type = '(script)'; Object = '(script)'; Path = $Script.Path; Line = $i + 1; Count = 0; Text = '' }
            if ($head) { $row.Type = $head.Type; $row.Object = $head.Name }
            if ($h) {
                $m = $Rx.Match($h.Name)
                if ($m.Success -and $m.Length -eq $h.Name.Length) {
                    $row.Kind = if ($h.Verb -eq 'CREATE') { 'defines' } else { 'alters' }
                    $row.Count = 1; $row.Text = $t; continue
                }
            }
        }
        if ($t -match '^\s*(--|PRINT\b)') { continue }
        if ($row.Count -eq 0) { $row.Line = $i + 1; $row.Text = $t }
        $row.Count++
    }
    if ($row -and $row.Count) { $row }
}
