# Shared by phx-find.ps1, sql-refs.ps1 and pricing-copies.ps1 (dot-sourced). Read-only helpers; paths are relative to $PWD.
# These libraries use .NET calls where a cmdlet would load a module (Join-Path, Sort-Object, Select-Object, Add-Member):
# the first one costs 0.2-0.3 s on every run (measured 30 Dec).

# The short commit the repo is at ('no commit' in an empty repo). Throws unless $PWD is the repo root.
function Get-RepoCommit {
    $r = @(& git rev-parse --show-toplevel --short HEAD 2>$null)      # one git call for both answers
    if ($r.Count -eq 0) { throw 'not in a git repository' }
    if ([IO.Path]::GetFullPath($r[0]).TrimEnd('/', '\') -ne [IO.Path]::GetFullPath($PWD.Path).TrimEnd('/', '\')) { throw 'run it from the repo root' }
    if ($r.Count -gt 1 -and $r[1] -match '^[0-9a-f]+$') { return $r[1] }
    return 'no commit'
}

# Tracked files that match the pathspecs.
function Get-Tracked([string[]]$Spec) {
    $out = & git ls-files -z -- @Spec
    if ($LASTEXITCODE -ne 0) { throw 'git ls-files failed' }
    return @((@($out) -join "`n") -split "`0" | Where-Object { $_ })
}

# False for a symbolic link or junction (LinkType set): the scripts never follow one out of the repo.
function Test-Openable([string]$Path) {
    $full = [IO.Path]::Combine($PWD.Path, $Path)
    if (-not [IO.File]::Exists($full)) { return $false }
    if (-not ([IO.File]::GetAttributes($full) -band [IO.FileAttributes]::ReparsePoint)) { return $true }
    $i = Get-Item -LiteralPath $full -Force -ErrorAction SilentlyContinue     # a link, or a cloud-synced file (not a link)
    return [bool]$i -and -not $i.LinkType -and -not $i.PSIsContainer
}

# Text of a file, decoded by byte-order mark (1_DBObjects.sql is UTF-16 LE); UTF-8 without one.
function Read-Text([string]$Path) {
    $b = [IO.File]::ReadAllBytes([IO.Path]::Combine($PWD.Path, $Path))
    if ($b.Length -ge 2 -and $b[0] -eq 0xFF -and $b[1] -eq 0xFE) { return [Text.Encoding]::Unicode.GetString($b, 2, $b.Length - 2) }
    if ($b.Length -ge 2 -and $b[0] -eq 0xFE -and $b[1] -eq 0xFF) { return [Text.Encoding]::BigEndianUnicode.GetString($b, 2, $b.Length - 2) }
    if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) { return [Text.Encoding]::UTF8.GetString($b, 3, $b.Length - 3) }
    return [Text.Encoding]::UTF8.GetString($b)
}
