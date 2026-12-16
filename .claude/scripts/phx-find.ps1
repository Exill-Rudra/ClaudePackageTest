#requires -Version 7.0
# phx-find: ONE search across every layer of Phoenix, so a "there is no X" or "X isn't saved" claim has a search behind it.
#   pwsh -NoProfile -File .claude/scripts/phx-find.ps1 <term>            (run from the repo root)
#   pwsh -NoProfile -File .claude/scripts/phx-find.ps1 "next day"        (a phrase: words may be joined by space, _ . : -)
#
# Searches, grouped by layer, case ignored, whole word:
#   past lessons (v0.4): the headings of sections in .claude/docs/lessons.md and docs/team/lessons/*.md that mention
#     the term, so an earlier mistake about this name is seen before answering (advice, not proof);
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
# bad term or if it could not run. At most -Max rows per layer (default 25); the rest are counted. In each C# layer the
# lines that SET the term (Term = ..., not ==) come first. -In <folder or file prefix> narrows the search to that path;
# an -In that matches no tracked file is reported and the whole repo is searched instead, and a narrowed search with no
# hits never says "not found in the repo".
param([Parameter(Position = 0)][string]$Term = '', [int]$Max = 25, [string]$In = '')

$ErrorActionPreference = 'Stop'
$DbDir = 'PhoenixRepository/Assets/DB/'
$SqlObj = [regex]'(?i)^\s*(CREATE|ALTER)\s+(?:OR\s+ALTER\s+)?(?:UNIQUE\s+)?(?:(?:NON)?CLUSTERED\s+)?(PROC|PROCEDURE|FUNCTION|TRIGGER|VIEW|TABLE|TYPE|INDEX)\s+([^\s(]+)'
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

try {
    $Term = $Term.Trim()   # v0.7.1: 'GB' or "next day" is searched as GB / next day; the check below is unchanged
    if ($Term.Length -ge 2 -and $Term[0] -eq $Term[-1] -and $Term[0] -in @([char]39, [char]34)) { $Term = $Term.Substring(1, $Term.Length - 2).Trim() }
    $words = @($Term -split '[\s_.:-]+' | Where-Object { $_ })
    if ($Term -cnotmatch '^[A-Za-z0-9_][A-Za-z0-9_ .:-]{0,79}$' -or $words.Count -lt 1 -or $words.Count -gt 6) {
        throw 'give one name or a short phrase: letters, digits, space and _ . : - only (up to 6 words)'
    }
    if ($Term -match $SecretTerm) { throw 'phx-find does not search for secret names; use git grep with a file filter (the guard checks it)' }
    . (Join-Path $PSScriptRoot 'lib/text.ps1')
    $top = & git rev-parse --show-toplevel 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'not in a git repository' }
    if ([IO.Path]::GetFullPath($top).TrimEnd('/', '\') -ne [IO.Path]::GetFullPath($PWD.Path).TrimEnd('/', '\')) { throw 'run it from the repo root' }
    $commit = & git rev-parse --short HEAD 2>$null
    if ($LASTEXITCODE -ne 0) { $commit = 'no commit' }
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

    $ere = ($words | ForEach-Object { [regex]::Escape($_) -replace '\\ ', ' ' }) -join '[[:space:]_.:-]*'
    $rx = [regex]('(?i)(?<![A-Za-z0-9_])' + (($words | ForEach-Object { [regex]::Escape($_) }) -join '[\s_.:-]*') + '(?![A-Za-z0-9_])')
    $layers = [ordered]@{}
    function Add-Hit([string]$Layer, [string]$Row, [bool]$Show = $true) {
        if (-not $layers.Contains($Layer)) { $layers[$Layer] = [pscustomobject]@{ Rows = [Collections.Generic.List[string]]::new(); Hidden = 0 } }
        if ($Show) { $layers[$Layer].Rows.Add($Row) } else { $layers[$Layer].Hidden++ }
    }
    $setRx = [regex]('(?i)(?<![A-Za-z0-9_])' + (($words | ForEach-Object { [regex]::Escape($_) }) -join '[\s_.:-]*') + '(?:\.Value)?\s*[-+*/?]?=(?!=)')
    if ($In -and ($In -cnotmatch '^[A-Za-z0-9_.][A-Za-z0-9_./ -]{0,199}$' -or $In -match '(^|[\\/])\.\.([\\/]|$)')) { throw 'give -In a repo-relative folder or file prefix' }
    $In = ($In.Trim() -replace '\\', '/').TrimStart('.', '/').TrimEnd('/')
    # v0.3: an -In that matches no tracked file (a guessed folder name) used to search nothing and then allow "not found
    # in the repo". Now it says so and searches the whole repo instead.
    $inNote = ''
    if ($In -and @(& git ls-files -- ":(glob,icase)$In/**" ":(glob,icase)$In*").Count -eq 0) {
        $inNote = "-In $In matches no tracked file (wrong folder name?), so the whole repo was searched instead."
        $In = ''
    }

    # C# (git grep: fast, tracked files only, binary files skipped)
    $spec = if ($In) { @(":(glob,icase)$In/**/*.cs", ":(glob,icase)$In*.cs") } else { @('*.cs') }
    $csCount = @(& git ls-files -- @spec ':(exclude,icase,glob)**/Settings.Designer.cs').Count
    $hits = & git -c core.quotepath=off grep -n -I -i -w -E -e $ere -- @spec ':(exclude,icase,glob)**/Settings.Designer.cs' 2>$null
    if ($LASTEXITCODE -gt 1) { throw 'git grep failed' }
    $hits = @(@($hits) | Where-Object { $_ -match '^[^:]+\.cs:' } | Sort-Object { if ($setRx.IsMatch(($_ -split ':', 3)[2])) { 0 } else { 1 } } -Stable)
    foreach ($h in @($hits)) {
        if ($h -notmatch '^(.+?):(\d+):(.*)$') { continue }
        $p = $Matches[1]; $n = $Matches[2]; $text = $Matches[3]
        $layer = Get-Layer $p
        if ($layer -like 'screen designers*') {
            $flag = if ($Binding.IsMatch($text)) { Get-HiddenFlag $p $text } else { '' }
            Add-Hit $layer "  $p`:$n  $(Show-Text $text)$flag" ($Binding.IsMatch($text)); continue
        }
        if ($layer -like 'EF compiled*') { Add-Hit $layer '' $false; continue }
        Add-Hit $layer "  $p`:$n  $(Show-Text $text)"
    }

    # SQL scripts (decoded by byte-order mark; 1_DBObjects.sql is UTF-16)
    $sqlFiles = @((@(& git ls-files -z -- "$DbDir*") -join "`n") -split "`0" | Where-Object { $_ -and $_.Substring($DbDir.Length) -match '(?i)^[^/]+\.sql$' } | Sort-Object { $_ } -CaseSensitive)
    if ($In) { $sqlFiles = @($sqlFiles | Where-Object { $_.StartsWith($In, [StringComparison]::OrdinalIgnoreCase) -or $DbDir.StartsWith($In, [StringComparison]::OrdinalIgnoreCase) }) }
    foreach ($p in $sqlFiles) {
        if (-not (Test-Openable $p)) { continue }
        $leaf = [IO.Path]::GetFileName($p)
        $isSeed = $leaf -match '(?i)seed'
        $layer = if ($leaf -match '(?i)\.log\.') { 'SQL log DB (2_DBObjects.Log.SQL)' } elseif ($leaf -match '(?i)master') { 'SQL seed (master DB)' } elseif ($isSeed) { 'SQL seed (company DB)' } else { 'SQL objects (company DB)' }
        $lines = (Read-Text $p) -split '\r?\n'
        if ($isSeed) {
            $table = ''
            for ($i = 0; $i -lt $lines.Count; $i++) {
                $t = $lines[$i]
                if ($t -match '(?i)^\s*INSERT\s+INTO\s+\[?dbo\]?\.?\[?([A-Za-z0-9_]+)') { $table = $Matches[1] }
                elseif ($t -match '(?i)^\s*(GO|UPDATE|DELETE|DECLARE|MERGE|CREATE|ALTER|EXEC)\b') { $table = '' }
                if (-not $rx.IsMatch($t) -or $t -match '^\s*PRINT\b') { continue }
                if ($table -match $HiddenSeed) { Add-Hit $layer '' $false; continue }
                $tag = if ($table) { "$table " } else { '' }
                Add-Hit $layer "  $tag› $p`:$($i + 1)  $(Show-Text $t)"
            }
            continue
        }
        $cur = $null
        $flush = { if ($cur -and $cur.Count) { Add-Hit $layer ('  {0,-10} {1,-8} {2} › {3}:{4}  ({5} line{6})  {7}' -f $cur.Kind, $cur.Type, $cur.Object, $p, $cur.Line, $cur.Count, $(if ($cur.Count -eq 1) { '' } else { 's' }), $cur.Text) } }
        for ($i = 0; $i -le $lines.Count; $i++) {
            if ($i -eq $lines.Count) { & $flush; break }
            $t = $lines[$i]
            $m = $SqlObj.Match($t)
            if ($m.Success -and $m.Groups[3].Value -match '^\[?[#@]') { $m = [Text.RegularExpressions.Match]::Empty }
            if ($m.Success -or $t -match '(?i)^\s*GO\s*$') {
                & $flush; $cur = $null
                if (-not $m.Success) { continue }
                $type = switch -regex ($m.Groups[2].Value) { '(?i)^PROC' { 'proc' } '(?i)^FUNC' { 'function' } '(?i)^TRIG' { 'trigger' } '(?i)^VIEW' { 'view' } '(?i)^TABLE' { 'table' } '(?i)^INDEX' { 'index' } default { 'type' } }
                $obj = ($m.Groups[3].Value -split '\.')[-1].Trim('[', ']', '"')
                $om = $rx.Match($obj); $defines = $om.Success -and $om.Length -eq $obj.Length
                $cur = [pscustomobject]@{ Kind = $(if (-not $defines) { 'references' } elseif ($m.Groups[1].Value -ieq 'CREATE') { 'defines' } else { 'alters' }); Type = $type; Object = $obj; Line = $i + 1; Count = 0; Text = '' }
                if ($defines) { $cur.Count = 1; $cur.Text = Show-Text $t; continue }
            }
            if ($t -match '^\s*(--|PRINT\b)' -or -not $rx.IsMatch($t)) { continue }
            if (-not $cur) { $cur = [pscustomobject]@{ Kind = 'references'; Type = '(script)'; Object = '(script)'; Line = $i + 1; Count = 0; Text = '' } }
            if ($cur.Count -eq 0) { $cur.Line = $i + 1; $cur.Text = Show-Text $t }
            $cur.Count++
        }
    }

    $total = 0; foreach ($l in $layers.Values) { $total += $l.Rows.Count + $l.Hidden }
    $out = [Collections.Generic.List[string]]::new()
    $out.Add("phx-find `"$Term`" @ ${commit}: $total hit$(if ($total -ne 1) { 's' }) in $($layers.Count) layer$(if ($layers.Count -ne 1) { 's' }) (case ignored, whole word$(if ($words.Count -gt 1) { '; words may be joined by space, _ . : -' }))")
    if ($inNote) { $out.Add($inNote) }
    foreach ($k in $layers.Keys) {
        $l = $layers[$k]
        $out.Add("## $k  ($($l.Rows.Count + $l.Hidden))")
        $l.Rows | Select-Object -First $Max | ForEach-Object { $out.Add($_) }
        if ($l.Rows.Count -gt $Max) { $out.Add("  … $($l.Rows.Count - $Max) more rows not shown: narrow the term, or search this layer's folder with git grep") }
        if ($l.Hidden) {
            $why = if ($k -like 'screen designers*') { 'other designer lines (layout, names), counted only' } elseif ($k -like 'EF compiled*') { 'generated lines, counted only' } else { 'rows of Users, UserRoles or AppSettings, counted only' }
            $out.Add("  + $($l.Hidden) $why")
        }
    }
    $lessons = [Collections.Generic.List[string]]::new()
    $lessonFiles = @('.claude/docs/lessons.md')
    if ([IO.Directory]::Exists((Join-Path $PWD 'docs/team/lessons'))) { $lessonFiles += @([IO.Directory]::GetFiles((Join-Path $PWD 'docs/team/lessons'), '*.md') | Sort-Object | ForEach-Object { 'docs/team/lessons/' + [IO.Path]::GetFileName($_) }) }
    foreach ($lf in $lessonFiles) {
        if (-not [IO.File]::Exists((Join-Path $PWD $lf)) -or -not (Test-Openable $lf)) { continue }
        $head = ''; $hit = $false
        foreach ($t in @((Read-Text $lf) -split "`r?`n") + '## ') {
            if ($t -match '^## ') { if ($head -and $hit) { $lessons.Add("  $lf › $head") }; $head = $t.Substring(3).Trim(); $hit = $head -and $rx.IsMatch($head); continue }
            if ($head -and -not $hit -and $rx.IsMatch($t)) { $hit = $true }
        }
    }
    if ($lessons.Count) {
        $out.Add("## past lessons  ($($lessons.Count)): earlier mistakes about this name; read them, then check the code")
        $lessons | Select-Object -First $Max | ForEach-Object { $out.Add($_) }
    }
    if ($total -eq 0 -and $In) { $out.Add("No hits under $In only. This is not a repo-wide result: run again without -In before saying it is missing.") }
    elseif ($total -eq 0) { $out.Add("No hits in any layer listed under 'searched'. You may say `"not found in the repo at $commit`" for this term; try the business words too (e.g. a phrase from the screen or a status description).") }
    $scope = if ($In) { " under $In" } else { '' }
    $out.Add("searched$scope`: $csCount tracked .cs files (designer files: binding lines printed; Settings.Designer.cs never), $($sqlFiles.Count) SQL scripts (objects, log DB, seeds). Not searched: config files, .resx, .datasource, other repos, live data.")
    $out | ForEach-Object { [Console]::Out.WriteLine($_) }
    exit 0
}
catch {
    [Console]::Error.WriteLine("phx-find: could not run ($($_.Exception.Message)).")
    exit 2
}
