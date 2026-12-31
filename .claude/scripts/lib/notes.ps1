# Used by phx-find.ps1 (dot-sourced after lib/text.ps1): finds what the kit's notes say about the searched names, so the
# known traps arrive with the search. Read-only. A note is a map, not proof.
# Reads .claude/docs/modules/*.md, .claude/docs/code-map.md, .claude/docs/glossary.md and .claude/rules/*.md.
# An entry is one bullet, numbered item, table row or paragraph, under its nearest heading. A line
# after an unwrapped line (over 200 characters) starts a new paragraph. No cmdlets that load a module (see lib/text.ps1).

$NoteTag = [regex]'\s*\[inferred from code[^\]]*\]'      # evidence: left out of what is shown
$OpenTag = [regex]'\[assumption[^\]]*\]'                  # not confirmed by the team: always shown

function Get-NotePaths {
    [string[]]$paths = @(foreach ($d in '.claude/docs/modules', '.claude/rules') {
        $full = [IO.Path]::Combine($PWD.Path, $d)
        if ([IO.Directory]::Exists($full)) { [IO.Directory]::GetFiles($full, '*.md') | ForEach-Object { "$d/$([IO.Path]::GetFileName($_))" } }
    }) + '.claude/docs/code-map.md' + '.claude/docs/glossary.md'
    [Array]::Sort($paths, [StringComparer]::Ordinal)
    return @($paths | Where-Object { Test-Openable $_ })
}

# The entries of one note ($Text is the file's text): Path, Line, Heading, Text (as shown: evidence tags removed), Tags (the symbols in those tags),
# Open (its "[assumption: …]" label, or its heading's; empty when there is none)
# and Shapes (names written with a placeholder, such as TRG_<Table>_Log, as patterns that match TRG_Customers_Log).
function Read-NoteEntries([string]$Path, [string]$Text) {
    $heading = ''; $headOpen = ''; $start = 0; $buf = [Collections.Generic.List[string]]::new()
    $lines = @($Text -split '\r?\n') + ''
    $front = $lines[0] -eq '---'
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $t = $lines[$i]
        if ($front) { if ($i -gt 0 -and $t -eq '---') { $front = $false }; continue }
        $isHead = $t -match '^#{1,6}\s+(.+)$'; $head = if ($isHead) { $Matches[1] } else { '' }
        if ($buf.Count -and ($isHead -or $buf[-1].Length -gt 200 -or $t -match '^\s*(?:$|\||[-*]\s|\d+\.\s)')) {
            $raw = ($buf -join ' ').Trim(); $buf.Clear()
            if ($raw -notmatch '^\|[\s|:-]+$') {
                $shapes = @([regex]::Matches($raw, '\w*<\w+>\w*') | Where-Object { ($_.Value -replace '<\w+>', '').Length -ge 4 } |
                            ForEach-Object { [regex]('(?i)^' + ($_.Value -replace '<\w+>', '\w+') + '$') })
                $open = $OpenTag.Match($raw).Value; if (-not $open) { $open = $headOpen }
                [pscustomobject]@{ Path = $Path; Line = $start; Heading = $heading; Text = $NoteTag.Replace($raw, ''); Open = $open; Tags = (@($NoteTag.Matches($raw)) -join ' '); Shapes = $shapes; Score = 0 }
            }
        }
        if ($isHead) { $headOpen = $OpenTag.Match($head).Value; $heading = $OpenTag.Replace($NoteTag.Replace($head, ''), '').Trim(); continue }
        if ($t.Trim()) { if (-not $buf.Count) { $start = $i + 1 }; $buf.Add($t.Trim()) }
    }
}

# How well an entry fits one name: 0 = not at all. The name itself beats a longer name that contains it, and both beat a
# name found only in the evidence tag. A name of fewer than 5 characters must match whole. A known quirk counts for more
# (a developer needs the trap first); a worked example, or a code-map row (only where things are, which the search shows
# anyway), for less.
function Get-NoteScore($Entry, $Name) {
    $s = 0
    if ($Name.Whole.IsMatch($Entry.Text)) { $s = 4 }
    elseif (@($Entry.Shapes | Where-Object { $_.IsMatch($Name.Term) }).Count) { $s = 4 }
    elseif ($Name.Part -and $Name.Part.IsMatch($Entry.Text)) { $s = 2 }
    elseif ($(if ($Name.Part) { $Name.Part } else { $Name.Whole }).IsMatch($Entry.Tags)) { $s = 1 }
    if ($Name.Whole.IsMatch($Entry.Heading)) { $s += 2 }
    if ($s -and $Entry.Heading -match '(?i)quirk') { $s++ }
    if ($s -gt 1 -and ($Entry.Heading -match '(?i)^examples' -or $Entry.Path -match 'code-map\.md$')) { $s-- }
    return $s
}

# Matching entries, best first: those that fit more of the names, then the shorter ones (they are more to the point).
# Each name is an object with Term, Whole (regex) and Part (regex or $null).
function Find-Notes($Names) {
    $found = [Collections.Generic.List[object]]::new(); $keys = [Collections.Generic.List[string]]::new()
    foreach ($p in Get-NotePaths) {
        $text = Read-Text $p
        $worth = $text -match '<\w+>'                                 # it may write a name with a placeholder
        foreach ($n in $Names) { if ($worth) { break }; $worth = $(if ($n.Part) { $n.Part } else { $n.Whole }).IsMatch($text) }
        if (-not $worth) { continue }
        foreach ($e in Read-NoteEntries $p $text) {
            foreach ($n in $Names) { $e.Score += Get-NoteScore $e $n }
            if ($e.Score -eq 0) { continue }
            $keys.Add(('{0:D4} {1:D6} {2:D6}' -f (1000 - $e.Score), $e.Text.Length, $found.Count)); $found.Add($e)
        }
    }
    $keys.Sort([StringComparer]::Ordinal)
    return @(foreach ($k in $keys) { $found[[int]$k.Substring(12)] })      # the key ends with the entry's place in $found
}
