# Shared by pricing-copies.ps1 and sql-refs.ps1 (dot-sourced). Read-only helpers; paths are relative to $PWD.

# False for a symbolic link or junction (LinkType set): the scripts never follow one out of the repo.
function Test-Openable([string]$Path) {
    $i = Get-Item -LiteralPath (Join-Path $PWD $Path) -Force -ErrorAction SilentlyContinue
    return [bool]$i -and -not $i.LinkType -and -not $i.PSIsContainer
}

# Text of a file, decoded by byte-order mark (1_DBObjects.sql is UTF-16 LE); UTF-8 without one.
function Read-Text([string]$Path) {
    $b = [IO.File]::ReadAllBytes((Join-Path $PWD $Path))
    if ($b.Length -ge 2 -and $b[0] -eq 0xFF -and $b[1] -eq 0xFE) { return [Text.Encoding]::Unicode.GetString($b, 2, $b.Length - 2) }
    if ($b.Length -ge 2 -and $b[0] -eq 0xFE -and $b[1] -eq 0xFF) { return [Text.Encoding]::BigEndianUnicode.GetString($b, 2, $b.Length - 2) }
    if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) { return [Text.Encoding]::UTF8.GetString($b, 3, $b.Length - 3) }
    return [Text.Encoding]::UTF8.GetString($b)
}
