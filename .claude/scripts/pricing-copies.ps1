#requires -Version 7.0
# Pricing copies: lists every line-price copy in Phoenix (C# and SQL) and compares it with the tagged list in
# .claude/docs/modules/pricing.md, section "Every line-price copy".
#   pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 [-Check]        (run from the repo root)
#   pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 -Show <Term>    (v0.4: each C# copy's lines containing Term)
#   pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 -Changed        (v0.5: which copies the uncommitted change touches)
#
# Read-only. Runs git only for "ls-files", "rev-parse", "grep -l" and (with -Changed) "diff", writes nothing, and opens only:
#   - .claude/docs/modules/pricing.md;
#   - tracked *.cs files that name a pricing word or a method in the note (git grep -l picks them: about 40 of 1,100, so
#     the rest are never read), never *.Designer.cs and nothing under .claude/ or eval/. git grep can't look inside a
#     UTF-16 .cs file, so one would be missed; the repo has none;
#   - tracked PhoenixRepository/Assets/DB/*.sql, decoded by byte-order mark (1_DBObjects.sql is UTF-16);
#   - lib/text.ps1 (dot-sourced). A tracked path that is a symbolic link is skipped, never opened.
# Output is kind, file › symbol and path:line only; it never prints the text of a source line, except with -Show:
#   for each C# copy (listed or found), the lines of that method containing <Term> (case ignored: VAT finds vatStatus), with one
#   line either side, numbered (comment lines never count as a hit); a line that may name a secret is replaced by "(text hidden)". One call instead of a
#   file read per copy, so a change can be made the same way in every copy and checked side by side.
# -Changed: runs git diff (working tree and index against HEAD, *.cs only, no text printed) and lists each C# copy as
#   CHANGED or NOT CHANGED, so "change every copy" can be checked after editing. Exit 1 when some copies changed and
#   others did not (a partial change: each NOT CHANGED copy needs the change or a reason); 0 otherwise.
#
# C# hits (a heuristic, not a parser):
#   name   a method named Calculate*Columns*;
#   body   a method that reads a rate (GetSchoolRate*, GetDiscountRate*, SchoolPrice, DiscountValue) AND sets
#          TotalPrice or VAT (VAT, VATRate).
#   A line belongs to the nearest method declaration above it (a line with an access modifier, a return type, a
#   name and "("). Comment lines are skipped. Code in a constructor or a local function is counted to the method above.
# SQL hits: a CREATE/ALTER of a proc, function, trigger or view (up to the next GO) that references GetSchoolRate or
#   GetDiscountRate, or a name starting with either, such as GetSchoolRate_2024 (rate), or computes a selling price: SellingPrice multiplied, or TotalPrice assigned (price).
#
# Groups: LISTED and FOUND; LISTED, CALLER ONLY; FOUND, NOT LISTED; LISTED, NOT FOUND. A tag whose method still
# exists in that file but has no hit (a caller, such as an API entry point) is CALLER ONLY, not drift; the first
# line counts it in listed+found ("callers n").
# SQL: while pricing.md has no .sql tags, SQL hits are listed in their own group and do not count toward -Check
# (C# drift only). Once it has .sql tags, SQL is compared and counted like C#.
# Exit: 0; with -Check, 1 if FOUND, NOT LISTED or LISTED, NOT FOUND is not empty; 2 if the script could not run.
param([switch]$Check, [string]$Show = '', [switch]$Changed)

$ErrorActionPreference = 'Stop'
$Note = '.claude/docs/modules/pricing.md'
$DbDir = 'PhoenixRepository/Assets/DB/'
$Ord = [StringComparer]::Ordinal

# Tags from the "Every line-price copy" section: "file › A, B(Async); file2 › C". M(Async) means M and MAsync.
function Get-Tags {
    $lines = [IO.File]::ReadAllLines((Join-Path $PWD $Note))
    $in = $false; $tags = @()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^## ') { $in = $lines[$i] -match '^## Every line-price copy'; continue }
        if (-not $in) { continue }
        foreach ($m in [regex]::Matches($lines[$i], '\[[^\]:]*:([^\]]*)\]')) {
            foreach ($part in ($m.Groups[1].Value -replace '\s@\s*\w+\s*$', '') -split ';') {
                $fs = $part -split '›', 2
                if ($fs.Count -ne 2) { continue }
                $file = $fs[0].Trim()
                foreach ($sym in $fs[1] -split ',') {
                    $sym = $sym.Trim()
                    $names = if ($sym -match '^(\w+)\(Async\)$') { @($Matches[1], "$($Matches[1])Async") } else { @($sym) }
                    foreach ($n in $names) { if ($n -match '^\w+$') { $tags += [pscustomobject]@{ File = $file; Symbol = $n; Line = $i + 1 } } }
                }
            }
        }
    }
    return $tags
}

$Decl = [regex]'^\s*(?:(?:public|private|protected|internal|static|async|override|virtual|sealed|extern|unsafe|partial|new)\s+)+[\w.?\[\]]+(?:<[^=;()]+>)?[?\[\]]*\s+(\w+)\s*(?:<[^=;()]+>)?\s*\('
$Rate = [regex]'\b(GetSchoolRate|GetDiscountRate)\w*|\b(SchoolPrice|DiscountValue)\b'     # GetSchoolRateAsync too
$Sets = [regex]'\b(TotalPrice|VAT|VATRate)\s*=(?!=)|\[\s*"(TotalPrice|VAT|VATRate)"\s*\]\s*=(?!=)'

# The tracked C# files that can hold a hit or a tagged caller: they name a pricing word or a method in the tags.
function Get-CsPaths($Tags) {
    $words = @('Calculate[A-Za-z0-9_]*Columns', 'GetSchoolRate', 'GetDiscountRate', 'SchoolPrice', 'DiscountValue') + @($Tags | ForEach-Object Symbol)
    $patterns = @($words | Select-Object -Unique | ForEach-Object { '-e'; $_ })
    $out = & git grep -l -z -E @patterns -- '*.cs' 2>$null
    if ($LASTEXITCODE -gt 1) { throw 'git grep failed' }
    return @((@($out) -join "`n") -split "`0" | Where-Object { $_ })
}

# C#: every method declaration in those files (for callers) and every hit.
function Get-CsMethods($Tags) {
    $all = [Collections.Generic.List[object]]::new()
    foreach ($p in Get-CsPaths $Tags) {
        if ($p -match '(?i)\.designer\.cs$|^(\.claude|eval)/' -or -not (Test-Openable $p)) { continue }
        $lines = [IO.File]::ReadAllLines((Join-Path $PWD $p))
        $cur = $null
        for ($i = 0; $i -le $lines.Count; $i++) {
            $t = if ($i -lt $lines.Count) { $lines[$i] } else { $null }
            $m = if ($null -ne $t) { $Decl.Match($t) } else { $null }
            if ($null -eq $t -or $m.Success) {
                if ($cur) { $cur | Add-Member End $i; $all.Add($cur) }
                if ($null -eq $t) { break }
                $n = $m.Groups[1].Value
                $cur = [pscustomobject]@{ Path = $p; File = [IO.Path]::GetFileName($p); Symbol = $n; Line = $i + 1
                                          Name = $n -match '^Calculate\w*Columns\w*$'; Rate = $false; Sets = $false }
                continue
            }
            if (-not $cur -or $t -match '^\s*(//|/\*|\*)') { continue }
            if (-not $cur.Rate -and $Rate.IsMatch($t)) { $cur.Rate = $true }
            if (-not $cur.Sets -and $Sets.IsMatch($t)) { $cur.Sets = $true }
        }
    }
    foreach ($c in $all) {
        $body = $c.Rate -and $c.Sets
        $kind = if ($c.Name -and $body) { 'name+body' } elseif ($c.Name) { 'name' } elseif ($body) { 'body' } else { '' }
        $c | Add-Member Kind $kind
    }
    return $all.ToArray()
}

$SqlObj   = [regex]'(?i)^\s*(?:CREATE|ALTER)\s+(?:OR\s+ALTER\s+)?(PROC|PROCEDURE|FUNCTION|TRIGGER|VIEW)\s+([^\s(]+)'
$SqlRate  = [regex]'(?i)\b(GetSchoolRate|GetDiscountRate)\w*'        # GetSchoolRate_2024 too
$SqlPrice = [regex]'(?i)\bSellingPrice\b[^,;]*\*|\*[^,;]*\bSellingPrice\b|\bTotalPrice\b\s*=(?!=)'

# SQL: one object from its CREATE/ALTER line to the next GO (or the next object).
function Get-SqlHits {
    $hits = @()
    foreach ($p in Get-Tracked "$DbDir*") {
        if ($p.Substring($DbDir.Length) -notmatch '(?i)^[^/]+\.sql$' -or -not (Test-Openable $p)) { continue }
        $lines = (Read-Text $p) -split '\r?\n'
        $cur = $null
        for ($i = 0; $i -le $lines.Count; $i++) {
            $t = if ($i -lt $lines.Count) { $lines[$i] } else { $null }
            $m = if ($null -ne $t) { $SqlObj.Match($t) } else { $null }
            if ($null -eq $t -or $m.Success -or $t -match '(?i)^\s*GO\s*$') {
                if ($cur -and ($cur.Rate -or $cur.Price)) { $hits += $cur }
                $cur = $null
                if ($null -eq $t) { break }
                if ($m.Success) {
                    $type = switch -regex ($m.Groups[1].Value) { '(?i)^PROC' { 'proc' } '(?i)^FUNC' { 'function' } '(?i)^TRIG' { 'trigger' } default { 'view' } }
                    $name = ($m.Groups[2].Value -split '\.')[-1].Trim('[', ']', '"')
                    # The CREATE line counts, so the rate functions themselves are listed.
                    $cur = [pscustomobject]@{ Path = $p; File = [IO.Path]::GetFileName($p); Symbol = $name; Line = $i + 1; Type = $type; Rate = $SqlRate.IsMatch($t); Price = $false }
                }
                continue
            }
            if (-not $cur -or $t -match '^\s*--') { continue }
            if (-not $cur.Rate -and $SqlRate.IsMatch($t)) { $cur.Rate = $true }
            if (-not $cur.Price -and $SqlPrice.IsMatch($t)) { $cur.Price = $true }
        }
    }
    foreach ($h in $hits) {
        $k = if ($h.Rate -and $h.Price) { 'rate+price' } elseif ($h.Rate) { 'rate' } else { 'price' }
        $h | Add-Member Kind "$($h.Type) $k"
    }
    return $hits
}

function Get-Key($x) { "$($x.File)`0$($x.Symbol)`0$($x.Path)`0$('{0:D7}' -f [int]$x.Line)" }
function Format-Row($x) { '  {0,-22} {1} › {2}  {3}:{4}' -f $x.Kind, $x.File, $x.Symbol, $x.Path, $x.Line }
function Sort-Rows($Items) {                                         # ordinal: the same order on every machine
    $l = [Collections.Generic.List[object]]::new()
    foreach ($x in @($Items)) { $l.Add([pscustomobject]@{ K = (Get-Key $x); V = $x }) }
    $l.Sort([Comparison[object]] { param($a, $b) [string]::CompareOrdinal($a.K, $b.K) })
    return @($l | ForEach-Object V)
}

# Compare hits with tags (matched by file name and symbol). Methods = every declaration, for callers.
function Compare-Tags($Hits, $Methods, $Tags) {
    $tagSet = [Collections.Generic.HashSet[string]]::new($Ord)
    foreach ($t in $Tags) { [void]$tagSet.Add("$($t.File)`0$($t.Symbol)") }
    $listed = @(); $callers = @(); $unlisted = @(); $missing = @()
    foreach ($h in $Hits) { if ($tagSet.Contains("$($h.File)`0$($h.Symbol)")) { $listed += $h } else { $unlisted += $h } }
    $seen = [Collections.Generic.HashSet[string]]::new($Ord)
    foreach ($t in $Tags) {
        $k = "$($t.File)`0$($t.Symbol)"
        if (-not $seen.Add($k)) { continue }
        if (@($Hits | Where-Object { $_.File -ceq $t.File -and $_.Symbol -ceq $t.Symbol }).Count) { continue }
        $decl = @($Methods | Where-Object { $_.File -ceq $t.File -and $_.Symbol -ceq $t.Symbol })
        if ($decl.Count) { foreach ($d in $decl) { $callers += [pscustomobject]@{ Kind = 'caller'; File = $d.File; Symbol = $d.Symbol; Path = $d.Path; Line = $d.Line } } }
        else { $missing += [pscustomobject]@{ Kind = 'tag'; File = $t.File; Symbol = $t.Symbol; Path = $Note; Line = $t.Line } }
    }
    return [pscustomobject]@{ Listed = @(Sort-Rows $listed); Callers = @(Sort-Rows $callers); Unlisted = @(Sort-Rows $unlisted); Missing = @(Sort-Rows $missing) }
}

try {
    . (Join-Path $PSScriptRoot 'lib/text.ps1')
    $commit = Get-RepoCommit
    if (-not [IO.File]::Exists((Join-Path $PWD $Note))) { throw "$Note not found" }
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

    if ($Show -and $Show -cnotmatch '^[A-Za-z_][A-Za-z0-9_]{0,63}$') { throw 'give -Show one identifier (letters, digits, _)' }
    $tags = @(Get-Tags)
    $csTags = @($tags | Where-Object { $_.File -match '(?i)\.cs$' })
    $sqlTags = @($tags | Where-Object { $_.File -match '(?i)\.sql$' })
    $methods = @(Get-CsMethods $csTags)
    $cs = Compare-Tags @($methods | Where-Object Kind) $methods $csTags
    if ($Show) {
        $secret = [regex]'(?i)pass(?:word|wd)|\bpwd\b|secret|connection\s*string|connstr|api[_-]?key|access[_-]?key|private[_-]?key|bearer|\btoken|credential|user\s*id\s*=|data\s+source\s*='
        $term = [regex]('(?i)' + [regex]::Escape($Show))
        $copies = @(Sort-Rows (@($cs.Listed) + @($cs.Unlisted)))
        $out = @("pricing-copies -Show $Show @ ${commit}: $($copies.Count) C# copies (lines with an identifier containing $Show, case ignored, one line either side)")
        $hit = 0
        foreach ($c in $copies) {
            $m = $methods | Where-Object { $_.Path -ceq $c.Path -and $_.Line -eq $c.Line } | Select-Object -First 1
            $state = if (@($cs.Listed) -contains $c) { 'listed' } else { 'NOT LISTED in pricing.md' }
            $out += "## $($c.File) › $($c.Symbol)  $($c.Path):$($c.Line)  ($state)"
            $lines = [IO.File]::ReadAllLines((Join-Path $PWD $c.Path))
            $want = [Collections.Generic.SortedSet[int]]::new()
            for ($i = $c.Line - 1; $i -lt $m.End; $i++) { if ($lines[$i] -notmatch '^\s*(//|/\*|\*)' -and $term.IsMatch($lines[$i])) { foreach ($k in ($i - 1)..($i + 1)) { if ($k -ge $c.Line - 1 -and $k -lt $m.End) { [void]$want.Add($k) } } } }
            if ($want.Count -eq 0) { $out += "  (no line in this method names $Show)"; continue }
            $hit++; $prev = -2
            foreach ($k in $want) {
                if ($prev -ge 0 -and $k -gt $prev + 1) { $out += '  ...' }
                $t = if ($secret.IsMatch($lines[$k])) { '(text hidden: it may name a secret)' } else { $lines[$k].TrimEnd() }
                $out += ('  {0,6}  {1}' -f ($k + 1), $t); $prev = $k
            }
        }
        $out += "$hit of $($copies.Count) copies name $Show. Differences between copies: intended ones are described in pricing.md; anything else is drift to report."
        $out | ForEach-Object { [Console]::Out.WriteLine($_) }
        exit 0
    }
    if ($Changed) {
        $touched = @{}
        $cur = $null
        foreach ($l in @(& git -c core.quotepath=off diff -U0 --no-color --no-ext-diff --no-textconv HEAD -- '*.cs')) {
            if ($l -match '^\+\+\+ b/(.+)$') { $cur = $Matches[1]; if (-not $touched.ContainsKey($cur)) { $touched[$cur] = [Collections.Generic.List[int[]]]::new() }; continue }
            if ($l -match '^\+\+\+ ') { $cur = $null; continue }
            if ($cur -and $l -match '^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@') { $s = [int]$Matches[1]; $n = if ($Matches[2]) { [int]$Matches[2] } else { 1 }; $touched[$cur].Add(@($s, [Math]::Max($s, $s + $n - 1))) }
        }
        if ($LASTEXITCODE -ne 0) { throw 'git diff failed' }
        $copies = @(Sort-Rows (@($cs.Listed) + @($cs.Unlisted)))
        $yes = @(); $no = @()
        foreach ($c in $copies) {
            $m = $methods | Where-Object { $_.Path -ceq $c.Path -and $_.Line -eq $c.Line } | Select-Object -First 1
            $hit = $touched.ContainsKey($c.Path) -and @($touched[$c.Path] | Where-Object { $_[0] -le $m.End -and $_[1] -ge $c.Line }).Count -gt 0
            if ($hit) { $yes += $c } else { $no += $c }
        }
        $out = @("pricing-copies -Changed @ ${commit}: $($yes.Count) of $($copies.Count) C# copies touched by the uncommitted change (git diff HEAD)")
        $out += "CHANGED ($($yes.Count))"; $out += @($yes | ForEach-Object { Format-Row $_ })
        $out += "NOT CHANGED ($($no.Count)): each needs the same change, or a reason it is different (pricing.md groups)"; $out += @($no | ForEach-Object { Format-Row $_ })
        if ($yes.Count -eq 0) { $out += 'No copy is changed yet.' }
        $out | ForEach-Object { [Console]::Out.WriteLine($_) }
        exit $(if ($yes.Count -gt 0 -and $no.Count -gt 0) { 1 } else { 0 })
    }
    $sqlHits = @(Get-SqlHits)
    $sql = if ($sqlTags.Count) { Compare-Tags $sqlHits $sqlHits $sqlTags } else { $null }

    $listed = @($cs.Listed); $callers = @($cs.Callers); $unlisted = @($cs.Unlisted); $missing = @($cs.Missing)
    if ($sql) { $listed += $sql.Listed; $callers += $sql.Callers; $unlisted += $sql.Unlisted; $missing += $sql.Missing }
    $drift = $unlisted.Count + $missing.Count
    $sqlNote = if ($sql) { "SQL compared ($($sqlHits.Count) objects)" } else { "SQL $($sqlHits.Count) not yet tagged" }
    $out = @("pricing-copies @ $commit  listed+found $($listed.Count + $callers.Count) (callers $($callers.Count)), found-not-listed $($unlisted.Count), listed-not-found $($missing.Count); $sqlNote")
    $out += "LISTED and FOUND ($($listed.Count))"
    $out += @($listed | ForEach-Object { Format-Row $_ })
    $out += "LISTED, CALLER ONLY ($($callers.Count)): in the note, no pricing hit; a caller of a copy, not a copy"
    $out += @($callers | ForEach-Object { Format-Row $_ })
    $out += "FOUND, NOT LISTED ($($unlisted.Count)): read it; if it prices a line, propose /kit-update"
    $out += @($unlisted | ForEach-Object { Format-Row $_ })
    $out += "LISTED, NOT FOUND ($($missing.Count)): renamed or removed; the note is stale"
    $out += @($missing | ForEach-Object { Format-Row $_ })
    if (-not $sql) {
        $out += "SQL (not yet tagged in pricing.md) ($($sqlHits.Count)): not counted by -Check"
        $out += @(Sort-Rows $sqlHits | ForEach-Object { Format-Row $_ })
    }
    $out | ForEach-Object { [Console]::Out.WriteLine($_) }
    exit $(if ($Check -and $drift) { 1 } else { 0 })
}
catch {
    [Console]::Error.WriteLine("pricing-copies: could not run ($($_.Exception.Message)).")
    exit 2
}
