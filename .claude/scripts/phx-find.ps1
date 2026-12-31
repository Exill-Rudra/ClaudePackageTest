#requires -Version 7.0
# phx-find: ONE search across every layer of Phoenix, so a "there is no X" or "X isn't saved" claim has a search behind it.
#   pwsh -NoProfile -File .claude/scripts/phx-find.ps1 <name> [<name> ...]     (up to 5 names; run from the repo root)
#   pwsh -NoProfile -File .claude/scripts/phx-find.ps1 "next day" DispatchID   (quotes make a phrase: its words may be
#                                                                              joined by space, _ . : -)
# One call with several names is much quicker than one call each: the files are read once.
#
# Prints, for all the names together:
#   kit notes: what the area notes and rules say about them (lib/notes.ps1): the best 3 entries, then where the rest are;
#   past lessons: the headings of sections in .claude/docs/lessons.md and docs/team/lessons/*.md that mention one.
#   Both are advice, not proof: read the code before stating a fact.
# Then for each name, grouped by layer, case ignored, whole word:
#   C#: EF model (company and master DB), BLL/DAL, screens, API, Sage service, tests (git grep over tracked *.cs);
#   screen designers (*.Designer.cs): only binding lines are printed (DataBindings, FieldName, DataMember, report
#     expression bindings), each flagged when the bound control is hidden on the screen (its layout item
#     Visibility = Never, or Visible = false); other designer hits are counted. Settings.Designer.cs is never searched;
#   SQL (tracked PhoenixRepository/Assets/DB/*.sql, UTF-16 decoded): objects in 1_DBObjects.sql (company DB), the log
#     DB (2_DBObjects.Log.SQL), the seed scripts (3.1 master, 3.2 company). One row per object with its first matching
#     line; seed rows are printed as they are (codes and descriptions), except rows of Users, UserRoles and AppSettings,
#     which are counted only.
# Never opens config files (appsettings*.json, App.config, Web.config, NuGet.config, *.pubxml, *.pfx, *.publishsettings).
# A printed line that names a password, key, token or connection string is replaced by "(text hidden)". Terms that ask
# for one (password, secret, token, ...) are refused: use git grep, which the guard checks.
# Read-only: writes nothing; runs git only for rev-parse, ls-files and grep. Exit 0 (also when nothing is found), 2 on a
# bad term (then nothing is searched) or if it could not run. At most -Max rows per layer (default 25 for one name, fewer
# for several); the rest are counted. Over 28,000 characters it prints fewer rows per layer and says so on the second line:
# Claude Code saves a result over 30,000 to a file, which costs another step to read. In each C# layer the lines that SET the name (X = ..., not ==) come first.
# -In <folder or file prefix> narrows the code search to that path; an -In that matches no tracked file is reported and
# the whole repo is searched instead, and a narrowed search with no hits never says "not found in the repo".
[CmdletBinding(PositionalBinding = $false)]
param([Parameter(Position = 0, ValueFromRemainingArguments)][string[]]$Term = @(), [int]$Max = 0, [string]$In = '')

$ErrorActionPreference = 'Stop'
$MaxNames = 5
$MaxChars = 28000
$NotesInFull = 3; $NotesListed = 5; $NoteLength = 600
$Secret = [regex]'(?i)pass(?:word|wd)|\bpwd\b|secret|connection\s*string|connstr|api[_-]?key|access[_-]?key|private[_-]?key|bearer|\btoken|credential|user\s*id\s*=|data\s+source\s*='
$SecretTerm = '(?i)^(?:.*\b)?(?:pass(?:word|wd)?|pwd|secret|connection\s*string|connstr|api\s*key|key|token|credential|bearer)s?(?:\b.*)?$'
$HiddenSeed = '(?i)^(users|userroles|appsettings)$'
$Binding = [regex]'(?i)databinding|\bbinding\(|fieldname|datamember|expressionbinding|"\[[A-Za-z_]'

function Get-Layer([string]$P) {
    if ($P -match '(?i)\.designer\.cs$') { return 'screen designers (binding lines only)' }
    switch -regex ($P) {
        '^Phoenix\.EFCore\.Master/' { return 'EF model (master DB)' }
        '^Phoenix\.EFCore/CompiledModel/' { return 'EF compiled model (generated)' }
        '^Phoenix\.EFCore/' { return 'EF model (company DB)' }
        '^PhoenixRepository/' { return 'BLL / DAL' }
        '^PhoenixWin/' { return 'screens' }
        '^Phoneix\.API/' { return 'API' }
        '^Phoenix\.SAGEService/' { return 'Sage service' }
        '^Phoenix\.xUnitTest/' { return 'tests' }
        default { return 'other C#' }
    }
}
function Show-Text([string]$T) {
    if ($Secret.IsMatch($T)) { return '(text hidden: it may name a secret)' }
    $t = ($T -replace '\s+', ' ').Trim()
    if ($t.Length -gt 150) { $t = $t.Substring(0, 150) + '…' }
    return $t
}

# For a designer binding line "<control>.DataBindings.Add(...)": is the control hidden on the screen? A control can be
# bound (so it saves) and still be invisible to users, through its layout item (Visibility = Never) or Visible = false.
$script:designerText = @{}
function Get-HiddenFlag([string]$Path, [string]$Line) {
    if ($Line -notmatch '^\s*(?:this\.)?([A-Za-z_]\w*)\.DataBindings\b') { return '' }
    $ctl = $Matches[1]
    if (-not $script:designerText.ContainsKey($Path)) { $script:designerText[$Path] = if (Test-Openable $Path) { Read-Text $Path } else { '' } }
    $t = $script:designerText[$Path]
    $e = [regex]::Escape($ctl)
    if ($t -match "(?m)^\s*(?:this\.)?$e\.Visible\s*=\s*false\b") { return '   [control hidden: Visible = false]' }
    $item = [regex]::Match($t, "(?m)^\s*(?:this\.)?(\w+)\.Control\s*=\s*(?:this\.)?$e\s*;")
    if ($item.Success) {
        $i = [regex]::Escape($item.Groups[1].Value)
        if ($t -match "(?m)^\s*(?:this\.)?$i\.Visibility\s*=\s*[\w.]*LayoutVisibility\.Never\b") { return "   [control hidden: layout item $($item.Groups[1].Value) Visibility = Never]" }
    }
    return ''
}

# One searched name, checked: Term, Words, Ere (for git grep) and the patterns that match it.
function Get-Name([string]$Text) {
    $t = $Text.Trim()   # v0.7.1: 'GB' or "next day" is searched as GB / next day
    if ($t.Length -ge 2 -and $t[0] -eq $t[-1] -and $t[0] -in @([char]39, [char]34)) { $t = $t.Substring(1, $t.Length - 2).Trim() }
    $words = @($t -split '[\s_.:-]+' | Where-Object { $_ })
    if ($t -cnotmatch '^[A-Za-z0-9_][A-Za-z0-9_ .:-]{0,79}$' -or $words.Count -lt 1 -or $words.Count -gt 6) {
        throw 'give one name or a short phrase: letters, digits, space and _ . : - only (up to 6 words)'
    }
    if ($t -match $SecretTerm) { throw 'phx-find does not search for secret names; use git grep with a file filter (the guard checks it)' }
    $escaped = @($words | ForEach-Object { [regex]::Escape($_) })
    $core = $escaped -join '(?:[^\S\n]|[_.:-])*'                      # never across a line break
    return [pscustomobject]@{
        Term  = $t
        Words = $words
        Ere   = $escaped -join '[[:space:]_.:-]*'
        Whole = [regex]"(?i)(?<![A-Za-z0-9_])$core(?![A-Za-z0-9_])"
        Set   = [regex]"(?i)(?<![A-Za-z0-9_])$core(?:\.Value)?\s*[-+*/?]?=(?!=)"
        Part  = $(if ($t.Length -ge 5) { [regex]"(?i)$core" } else { $null })     # inside a longer name (notes only)
    }
}

# The hits of one name: layer -> Rows (printed) and Hidden (counted only), in the order the layers were met.
function New-Layers { return [ordered]@{} }
function Add-Hit($Layers, [string]$Layer, [string]$Row, [bool]$Show = $true) {
    if (-not $Layers.Contains($Layer)) { $Layers[$Layer] = [pscustomobject]@{ Rows = [Collections.Generic.List[string]]::new(); Hidden = 0 } }
    if ($Show) { $Layers[$Layer].Rows.Add($Row) } else { $Layers[$Layer].Hidden++ }
}

# C#: $Hits are git grep lines (path:line:text) for all the names. The lines that set this one come first.
function Add-CsHits($Layers, $Name, $Hits) {
    $sets = [Collections.Generic.List[string]]::new(); $others = [Collections.Generic.List[string]]::new()
    foreach ($h in $Hits) {
        $text = ($h -split ':', 3)[2]
        if (-not $Name.Whole.IsMatch($text)) { continue }
        if ($Name.Set.IsMatch($text)) { $sets.Add($h) } else { $others.Add($h) }
    }
    foreach ($h in @($sets) + @($others)) {
        $p, $n, $text = $h -split ':', 3
        $layer = Get-Layer $p
        if ($layer -like 'screen designers*') {
            $flag = if ($Binding.IsMatch($text)) { Get-HiddenFlag $p $text } else { '' }
            Add-Hit $Layers $layer "  $p`:$n  $(Show-Text $text)$flag" ($Binding.IsMatch($text)); continue
        }
        if ($layer -like 'EF compiled*') { Add-Hit $Layers $layer '' $false; continue }
        Add-Hit $Layers $layer "  $p`:$n  $(Show-Text $text)"
    }
}

function Get-SqlLayer([string]$Path) {
    $leaf = [IO.Path]::GetFileName($Path)
    if ($leaf -match '(?i)\.log\.') { return 'SQL log DB (2_DBObjects.Log.SQL)' }
    if ($leaf -match '(?i)master') { return 'SQL seed (master DB)' }
    if ($leaf -match '(?i)seed') { return 'SQL seed (company DB)' }
    return 'SQL objects (company DB)'
}
function Add-SqlHits($Layers, $Name, $Script) {
    $layer = Get-SqlLayer $Script.Path
    if ($Script.Path -match '(?i)seed[^/]*$') { Add-SeedHits $Layers $layer $Name $Script; return }
    foreach ($o in Find-SqlObjects $Script $Name.Whole) {
        Add-Hit $Layers $layer ('  {0,-10} {1,-8} {2} › {3}:{4}  ({5} line{6})  {7}' -f $o.Kind, $o.Type, $o.Object, $o.Path, $o.Line, $o.Count, $(if ($o.Count -eq 1) { '' } else { 's' }), (Show-Text $o.Text))
    }
}
# Seed rows, each with the table its INSERT fills (the nearest statement above it). Rows of $HiddenSeed tables are
# counted, never printed.
$SeedEdge = [regex]::new('(?im)^[^\S\n]*(?:INSERT[^\S\n]+INTO[^\S\n]+\[?dbo\]?\.?\[?([A-Za-z0-9_]+)|(?:GO|UPDATE|DELETE|DECLARE|MERGE|CREATE|ALTER|EXEC)\b)', 'RightToLeft')
function Add-SeedHits($Layers, [string]$Layer, $Name, $Script) {
    foreach ($i in Get-MatchLines $Script $Name.Whole) {
        $t = $Script.Lines[$i].TrimEnd("`r")
        if ($t -match '^\s*PRINT\b') { continue }
        $table = $SeedEdge.Match($Script.Text, $Script.Starts[$i] + $t.Length).Groups[1].Value
        if ($table -match $HiddenSeed) { Add-Hit $Layers $Layer '' $false; continue }
        Add-Hit $Layers $Layer "  $(if ($table) { "$table " })› $($Script.Path):$($i + 1)  $(Show-Text $t)"
    }
}

# The headings of the lesson sections that mention any of the names.
function Get-Lessons($Names) {
    $files = @('.claude/docs/lessons.md')
    $team = [IO.Path]::Combine($PWD.Path, 'docs/team/lessons')
    if ([IO.Directory]::Exists($team)) { $files += @([IO.Directory]::GetFiles($team, '*.md') | ForEach-Object { "docs/team/lessons/$([IO.Path]::GetFileName($_))" }) }
    [Array]::Sort($files, 1, $files.Count - 1, [StringComparer]::Ordinal)      # the accepted lessons stay first
    foreach ($f in $files) {
        if (-not (Test-Openable $f)) { continue }
        $intro, $parts = "`n$(Read-Text $f)" -split '\n## '
        foreach ($part in $parts) {
            if (@($Names | Where-Object { $_.Whole.IsMatch($part) }).Count) { "  $f › $(($part -split '\r?\n', 2)[0].Trim())" }
        }
    }
}

function Get-First($Items, [int]$N) { $a = @($Items); if ($a.Count -le $N) { return $a }; return $a[0..($N - 1)] }
function Format-Count([int]$N, [string]$Word) { return "$N $Word$(if ($N -ne 1) { 's' })" }
function Get-NotePlace($Entry) {
    $h = $Entry.Heading; if ($h.Length -gt 40) { $h = $h.Substring(0, 40) + '…' }
    return "$($Entry.Path -replace '^\.claude/', ''):$($Entry.Line) ($h)"
}
function Write-Notes($Out, $Notes) {
    if ($Notes.Count -eq 0) { return }
    $Out.Add("## kit notes  ($($Notes.Count), files under .claude/): a map, not proof; read the code before stating a fact")
    foreach ($e in Get-First $Notes $NotesInFull) {
        $t = $e.Text; if ($t.Length -gt $NoteLength) { $t = $t.Substring(0, $NoteLength) + '…' }
        $open = if ($e.Open -and -not $t.Contains($e.Open)) { " $($e.Open)" } else { '' }      # the label is on the heading, or was cut off
        $Out.Add("  $(Get-NotePlace $e)$open  $t")
    }
    if ($Notes.Count -le $NotesInFull) { return }
    $rest = @($Notes[$NotesInFull..($Notes.Count - 1)])
    $more = if ($rest.Count -gt $NotesListed) { "; $($rest.Count - $NotesListed) more" } else { '' }
    $Out.Add("  also: $((@(Get-First $rest $NotesListed | ForEach-Object { Get-NotePlace $_ }) -join '; '))$more")
}
function Write-Layers($Out, $Layers) {
    foreach ($k in $Layers.Keys) {
        $l = $Layers[$k]
        $Out.Add("## $k  ($($l.Rows.Count + $l.Hidden))")
        foreach ($r in Get-First $l.Rows $Max) { $Out.Add($r) }
        if ($l.Rows.Count -gt $Max) { $Out.Add("  … $($l.Rows.Count - $Max) more rows not shown: narrow the term, raise -Max, or search this layer's folder with git grep") }
        if ($l.Hidden) {
            $why = if ($k -like 'screen designers*') { 'other designer lines (layout, names), counted only' } elseif ($k -like 'EF compiled*') { 'generated lines, counted only' } else { 'rows of Users, UserRoles or AppSettings, counted only' }
            $Out.Add("  + $($l.Hidden) $why")
        }
    }
}

try {
    if ($Term.Count -gt $MaxNames) { throw "give at most $MaxNames names in one call; put quotes round a phrase" }
    $names = @($(if ($Term.Count) { $Term } else { '' }) | ForEach-Object { Get-Name $_ })
    if ($Max -le 0) { $Max = [Math]::Max(8, [Math]::Floor(25 / $names.Count)) }
    foreach ($lib in 'text', 'sql', 'notes') { . ([IO.Path]::Combine($PSScriptRoot, 'lib', "$lib.ps1")) }
    $commit = Get-RepoCommit
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

    if ($In -and ($In -cnotmatch '^[A-Za-z0-9_.][A-Za-z0-9_./ -]{0,199}$' -or $In -match '(^|[\\/])\.\.([\\/]|$)')) { throw 'give -In a repo-relative folder or file prefix' }
    $In = ($In.Trim() -replace '\\', '/').TrimStart('.', '/').TrimEnd('/')
    # v0.3: an -In that matches no tracked file (a guessed folder name) used to search nothing and then allow "not found
    # in the repo". Now it says so and searches the whole repo instead.
    $inNote = ''
    if ($In -and (Get-Tracked @(":(glob,icase)$In/**", ":(glob,icase)$In*")).Count -eq 0) {
        $inNote = "-In $In matches no tracked file (wrong folder name?), so the whole repo was searched instead."
        $In = ''
    }

    # C#: one git grep for all the names (fast, tracked files only, binary files skipped)
    [string[]]$spec = if ($In) { @(":(glob,icase)$In/**/*.cs", ":(glob,icase)$In*.cs") } else { @(':(top)*.cs') }   # :(top): PowerShell on Linux would expand a bare *.cs itself
    $spec += ':(exclude,icase,glob)**/Settings.Designer.cs'
    $csCount = (Get-Tracked $spec).Count
    $patterns = @($names | ForEach-Object { '-e'; $_.Ere })
    $csHits = & git -c core.quotepath=off grep -n -I -i -w -E @patterns -- @spec 2>$null
    if ($LASTEXITCODE -gt 1) { throw 'git grep failed' }
    $csHits = @(@($csHits) | Where-Object { $_ -match '^[^:]+\.cs:\d+:' })

    # SQL scripts (decoded by byte-order mark; 1_DBObjects.sql is UTF-16), each read once
    $sqlFiles = @(Get-SqlPaths)
    if ($In) { $sqlFiles = @($sqlFiles | Where-Object { $_.StartsWith($In, [StringComparison]::OrdinalIgnoreCase) -or $DbDir.StartsWith($In, [StringComparison]::OrdinalIgnoreCase) }) }
    $scripts = @($sqlFiles | Where-Object { Test-Openable $_ } | ForEach-Object { Read-SqlScript $_ })

    $joined = if (@($names | Where-Object { $_.Words.Count -gt 1 }).Count) { '; words may be joined by space, _ . : -' } else { '' }
    $results = foreach ($n in $names) {
        $layers = New-Layers
        Add-CsHits $layers $n $csHits
        foreach ($s in $scripts) { Add-SqlHits $layers $n $s }
        $total = 0; foreach ($l in $layers.Values) { $total += $l.Rows.Count + $l.Hidden }
        [pscustomobject]@{ Name = $n; Layers = $layers; Total = $total; Head = "`"$($n.Term)`" @ ${commit}: $(Format-Count $total 'hit') in $(Format-Count $layers.Count 'layer') (case ignored, whole word$joined)" }
    }
    $notes = @(Find-Notes $names)
    $lessons = @(Get-Lessons $names)
    $asked = $Max
    while ($true) {
    $out = [Collections.Generic.List[string]]::new()
    $out.Add($(if ($names.Count -eq 1) { "phx-find $($results.Head)" } else { "phx-find: $($names.Count) names @ $commit" }))
    if ($Max -lt $asked) { $out.Add("cut short: at most $Max rows per layer instead of $asked, to keep this in one result. For more, search fewer names, or narrow it with -In.") }
    if ($inNote) { $out.Add($inNote) }
    Write-Notes $out $notes
    if ($lessons.Count) {
        $out.Add("## past lessons  ($($lessons.Count)): earlier mistakes about this name; read them, then check the code")
        foreach ($l in Get-First $lessons $Max) { $out.Add($l) }
    }
    foreach ($r in $results) {
        if ($names.Count -gt 1) { $out.Add(''); $out.Add("=== $($r.Head)") }
        Write-Layers $out $r.Layers
        if ($r.Total) { continue }
        if ($In) { $out.Add("No hits under $In only. This is not a repo-wide result: run again without -In before saying it is missing.") }
        else { $out.Add("No hits in any layer listed under 'searched'. You may say `"not found in the repo at $commit`" for this term; try the business words too (e.g. a phrase from the screen or a status description).") }
    }
    if ($names.Count -gt 1) { $out.Add('') }
    $scope = if ($In) { " under $In" } else { '' }
    $out.Add("searched$scope`: $csCount tracked .cs files (designer files: binding lines printed; Settings.Designer.cs never), $($sqlFiles.Count) SQL scripts (objects, log DB, seeds). Not searched: config files, .resx, .datasource, other repos, live data.")
    $size = 0; foreach ($l in $out) { $size += $l.Length + 1 }
    if ($size -le $MaxChars -or $Max -le 3) { break }
    $Max = [Math]::Max(3, [Math]::Floor($Max * 0.7))
    }
    $out | ForEach-Object { [Console]::Out.WriteLine($_) }
    exit 0
}
catch {
    [Console]::Error.WriteLine("phx-find: could not run ($($_.Exception.Message)).")
    exit 2
}
