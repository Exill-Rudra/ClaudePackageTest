#requires -Version 7.0
# Pricing copies: lists every line-price copy in Phoenix (C# and SQL) and compares it with the tagged list in
# .claude/docs/modules/pricing.md, section "Every line-price copy".
#   pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 [-Check]        (run from the repo root)
#
# Read-only. Runs git only for "ls-files" and "rev-parse", writes nothing, and opens only:
#   - .claude/docs/modules/pricing.md;
#   - tracked *.cs files (git ls-files), never *.Designer.cs and nothing under .claude/ or eval/;
#   - tracked PhoenixRepository/Assets/DB/*.sql, decoded by byte-order mark (1_DBObjects.sql is UTF-16).
# Output is kind, file › symbol and path:line only; it never prints the text of a source line.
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
# Groups: LISTED and FOUND; FOUND, NOT LISTED; LISTED, NOT FOUND. A tag whose method still exists in that file but
# has no hit (a caller, such as an API entry point) is LISTED and FOUND as "listed-only (caller?)", not drift.
# SQL: while pricing.md has no .sql tags, SQL hits are listed in their own group and do not count toward -Check
# (C# drift only). Once it has .sql tags, SQL is compared and counted like C#.
# Exit: 0; with -Check, 1 if FOUND, NOT LISTED or LISTED, NOT FOUND is not empty; 2 if the script could not run.
param([switch]$Check)

$ErrorActionPreference = 'Stop'
$Note = '.claude/docs/modules/pricing.md'
$DbDir = 'PhoenixRepository/Assets/DB/'
$Ord = [StringComparer]::Ordinal

function Get-Tracked([string]$Spec) {
    $out = & git ls-files -z -- $Spec
    if ($LASTEXITCODE -ne 0) { throw 'git ls-files failed' }
    return @((@($out) -join "`n") -split "`0" | Where-Object { $_ })
}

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

# C#: every method declaration (for listed-only callers) and every hit.
function Get-CsMethods {
    $all = [Collections.Generic.List[object]]::new()
    foreach ($p in Get-Tracked '*.cs') {
        if ($p -match '(?i)\.designer\.cs$|^(\.claude|eval)/') { continue }
        $lines = [IO.File]::ReadAllLines((Join-Path $PWD $p))
        $cur = $null
        for ($i = 0; $i -le $lines.Count; $i++) {
            $t = if ($i -lt $lines.Count) { $lines[$i] } else { $null }
            $m = if ($null -ne $t) { $Decl.Match($t) } else { $null }
            if ($null -eq $t -or $m.Success) {
                if ($cur) { $all.Add($cur) }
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

function Read-Text([string]$Path) {
    $b = [IO.File]::ReadAllBytes((Join-Path $PWD $Path))
    if ($b.Length -ge 2 -and $b[0] -eq 0xFF -and $b[1] -eq 0xFE) { return [Text.Encoding]::Unicode.GetString($b, 2, $b.Length - 2) }
    if ($b.Length -ge 2 -and $b[0] -eq 0xFE -and $b[1] -eq 0xFF) { return [Text.Encoding]::BigEndianUnicode.GetString($b, 2, $b.Length - 2) }
    if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) { return [Text.Encoding]::UTF8.GetString($b, 3, $b.Length - 3) }
    return [Text.Encoding]::UTF8.GetString($b)
}

$SqlObj   = [regex]'(?i)^\s*(?:CREATE|ALTER)\s+(?:OR\s+ALTER\s+)?(PROC|PROCEDURE|FUNCTION|TRIGGER|VIEW)\s+([^\s(]+)'
$SqlRate  = [regex]'(?i)\b(GetSchoolRate|GetDiscountRate)\w*'        # GetSchoolRate_2024 too
$SqlPrice = [regex]'(?i)\bSellingPrice\b[^,;]*\*|\*[^,;]*\bSellingPrice\b|\bTotalPrice\b\s*=(?!=)'

# SQL: one object from its CREATE/ALTER line to the next GO (or the next object).
function Get-SqlHits {
    $hits = @()
    foreach ($p in Get-Tracked "$DbDir*") {
        if ($p.Substring($DbDir.Length) -notmatch '(?i)^[^/]+\.sql$') { continue }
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

# Compare hits with tags (matched by file name and symbol). Methods = every declaration, for listed-only callers.
function Compare-Tags($Hits, $Methods, $Tags) {
    $tagSet = [Collections.Generic.HashSet[string]]::new($Ord)
    foreach ($t in $Tags) { [void]$tagSet.Add("$($t.File)`0$($t.Symbol)") }
    $listed = @(); $unlisted = @(); $missing = @()
    foreach ($h in $Hits) { if ($tagSet.Contains("$($h.File)`0$($h.Symbol)")) { $listed += $h } else { $unlisted += $h } }
    $seen = [Collections.Generic.HashSet[string]]::new($Ord)
    foreach ($t in $Tags) {
        $k = "$($t.File)`0$($t.Symbol)"
        if (-not $seen.Add($k)) { continue }
        if (@($Hits | Where-Object { $_.File -ceq $t.File -and $_.Symbol -ceq $t.Symbol }).Count) { continue }
        $decl = @($Methods | Where-Object { $_.File -ceq $t.File -and $_.Symbol -ceq $t.Symbol })
        if ($decl.Count) { foreach ($d in $decl) { $listed += [pscustomobject]@{ Kind = 'listed-only (caller?)'; File = $d.File; Symbol = $d.Symbol; Path = $d.Path; Line = $d.Line } } }
        else { $missing += [pscustomobject]@{ Kind = 'tag'; File = $t.File; Symbol = $t.Symbol; Path = $Note; Line = $t.Line } }
    }
    return [pscustomobject]@{ Listed = @(Sort-Rows $listed); Unlisted = @(Sort-Rows $unlisted); Missing = @(Sort-Rows $missing) }
}

try {
    $top = & git rev-parse --show-toplevel 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'not in a git repository' }
    if ([IO.Path]::GetFullPath($top).TrimEnd('/', '\') -ne [IO.Path]::GetFullPath($PWD.Path).TrimEnd('/', '\')) { throw 'run it from the repo root' }
    if (-not [IO.File]::Exists((Join-Path $PWD $Note))) { throw "$Note not found" }
    $commit = & git rev-parse --short HEAD 2>$null
    if ($LASTEXITCODE -ne 0) { $commit = 'no commit' }
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

    $tags = @(Get-Tags)
    $csTags = @($tags | Where-Object { $_.File -match '(?i)\.cs$' })
    $sqlTags = @($tags | Where-Object { $_.File -match '(?i)\.sql$' })
    $methods = @(Get-CsMethods)
    $cs = Compare-Tags @($methods | Where-Object Kind) $methods $csTags
    $sqlHits = @(Get-SqlHits)
    $sql = if ($sqlTags.Count) { Compare-Tags $sqlHits $sqlHits $sqlTags } else { $null }

    $listed = @($cs.Listed); $unlisted = @($cs.Unlisted); $missing = @($cs.Missing)
    if ($sql) { $listed += $sql.Listed; $unlisted += $sql.Unlisted; $missing += $sql.Missing }
    $drift = $unlisted.Count + $missing.Count
    $sqlNote = if ($sql) { "SQL compared ($($sqlHits.Count) objects)" } else { "SQL $($sqlHits.Count) not yet tagged" }
    $out = @("pricing-copies @ $commit  listed+found $($listed.Count), found-not-listed $($unlisted.Count), listed-not-found $($missing.Count); $sqlNote")
    $out += "LISTED and FOUND ($($listed.Count))"
    $out += @($listed | ForEach-Object { Format-Row $_ })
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
