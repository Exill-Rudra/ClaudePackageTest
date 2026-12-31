# Session snapshot, shared by session-start.ps1 (writes it) and stop-check.ps1 (compares against it). Dot-sourced.
# K1: the stop check reports only what changed DURING the session. On a developer PC the kit is untracked, so comparing
# .claude/ to HEAD fired on every stop. session-start records, once per session id, every .claude/ and eval/ entry that
# differs from HEAD (and, when no .NET SDK is found, every changed C# or project file) with a SHA-256 of its content.
# One git process per call. File contents never leave the machine and are never printed: only paths and hashes.
# Snapshot file: <temp>/claude-kit-check/<session id>/snapshot.txt, outside the repo. Lines: "kind<TAB>XY<TAB>hash<TAB>path",
# kind = kit | code; a first line "#code<TAB>1|0" says whether the code list was taken.

$KitDirs = @('.claude', 'eval')
$KitSkip = '.claude/settings.local.json'     # personal settings; not git-ignored in every repo
# :(top) stops PowerShell on Linux from expanding *.cs itself when a name in the repo root matches.
$CodeGlobs = @(':(top)*.cs', ':(top)*.csproj', ':(top)*.sln', ':(top)*.props', ':(top)*.targets')
# .NET calls only, no cmdlets from other modules (Join-Path, Sort-Object, ...): loading one costs ~100-250 ms per hook start.
function Get-Sorted([string[]]$Items) { if ($null -eq $Items) { return ,([string[]]@()) }; $a = [string[]]$Items.Clone(); [Array]::Sort($a, [StringComparer]::Ordinal); return ,$a }

# Hook input, read as UTF-8 on every version: session_id, cwd and stop_hook_active. Bad JSON gives empty fields.
function Read-HookInput {
    $raw = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.UTF8Encoding]::new($false)).ReadToEnd()
    $s = ''; $c = ''; $a = $false
    try {
        if ($PSVersionTable.PSVersion.Major -ge 7) {
            $r = [System.Text.Json.JsonDocument]::Parse($raw).RootElement
            if ($r.ValueKind -eq 'Object') {
                $v = [System.Text.Json.JsonElement]::new()
                if ($r.TryGetProperty('session_id', [ref]$v) -and $v.ValueKind -eq 'String') { $s = $v.GetString() }
                if ($r.TryGetProperty('cwd', [ref]$v) -and $v.ValueKind -eq 'String') { $c = $v.GetString() }
                if ($r.TryGetProperty('stop_hook_active', [ref]$v) -and $v.ValueKind -eq 'True') { $a = $true }
            }
        } else {
            $r = $raw | ConvertFrom-Json
            if ($r.session_id -is [string]) { $s = $r.session_id }
            if ($r.cwd -is [string]) { $c = $r.cwd }
            $a = ($r.stop_hook_active -is [bool] -and $r.stop_hook_active)
        }
    } catch { }
    return [pscustomobject]@{ session_id = ($s -replace '[^\w-]', ''); cwd = $c; active = $a }
}

# The work tree that holds the project folder: the nearest folder with .git (a folder, or a file for a linked work tree).
function Find-RepoTop([string]$Start) {
    $d = [IO.DirectoryInfo]::new([IO.Path]::GetFullPath($Start))
    while ($d) {
        $dot = [IO.Path]::Combine($d.FullName, '.git')
        if ([IO.Directory]::Exists($dot) -or [IO.File]::Exists($dot)) { return $d.FullName }
        $d = $d.Parent
    }
    throw 'not in a git repository'
}

function Get-StatePath([string]$SessionId, [string]$Name) {
    if (-not $SessionId) { throw 'no session id' }
    return [IO.Path]::Combine([IO.Path]::GetTempPath(), 'claude-kit-check', $SessionId, "$Name.txt")
}

function Test-Dotnet {
    $onWindows = ($env:OS -eq 'Windows_NT')
    $file = if ($onWindows) { 'dotnet.exe' } else { 'dotnet' }
    $dirs = @(([string]$env:PATH) -split [IO.Path]::PathSeparator)
    if ($onWindows -and $env:ProgramFiles) { $dirs += [IO.Path]::Combine($env:ProgramFiles, 'dotnet') }
    foreach ($d in $dirs) {
        if (-not $d -or $d.IndexOfAny([IO.Path]::GetInvalidPathChars()) -ge 0) { continue }
        if ([IO.File]::Exists([IO.Path]::Combine($d, $file))) { return $true }
    }
    return $false
}

function Get-FileHashText([string]$Path) {
    try {
        if (-not [IO.File]::Exists($Path)) { return '-' }
        $sha = [Security.Cryptography.SHA256]::Create()
        $fs = [IO.File]::OpenRead($Path)
        try { return ([BitConverter]::ToString($sha.ComputeHash($fs)) -replace '-', '') } finally { $fs.Dispose() }
    } catch { return '?' }
}

# One git status for the kit folders (and the code globs when $WithCode): an ordered map path -> entry, where
# entry = @{ Kind = kit|code; XY = 'XY'; Hash = sha256|-; Line = 'XY path' (git's own porcelain line) }.
function Get-StatusMap([string]$Top, [bool]$WithCode) {
    $spec = @(':(literal).claude', ':(literal)eval')
    if ($WithCode) { $spec += $CodeGlobs }
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'   # 5.1: git's stderr would otherwise stop the script
    try { $out = & git -C $Top status --porcelain=v1 -z --untracked-files=all --no-renames -- @spec 2>$null; $code = $LASTEXITCODE }
    finally { $ErrorActionPreference = $eap }
    if ($code -ne 0) { throw 'git failed' }
    $map = [ordered]@{}
    foreach ($e in ((@($out) -join "`n") -split "`0")) {
        if ($e.Length -lt 4) { continue }
        $p = $e.Substring(3)
        $isKit = ($p.StartsWith('.claude/') -or $p.StartsWith('eval/'))
        if ($isKit -and $p -eq $KitSkip) { continue }
        if (-not $isKit -and -not $WithCode) { continue }
        $kind = if ($isKit) { 'kit' } else { 'code' }
        $map[$p] = @{ Kind = $kind; XY = $e.Substring(0, 2); Hash = (Get-FileHashText ([IO.Path]::Combine($Top, $p))); Line = $e }
    }
    return $map
}

function Save-Snapshot([string]$Path, $Map, [bool]$WithCode) {
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("#code`t$(if ($WithCode) { '1' } else { '0' })")
    foreach ($k in $Map.Keys) { $v = $Map[$k]; $lines.Add("$($v.Kind)`t$($v.XY)`t$($v.Hash)`t$k") }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    [IO.File]::WriteAllLines($Path, $lines, [Text.UTF8Encoding]::new($false))
}

# Returns @{ WithCode = bool; Map = path -> @{ Kind; XY; Hash } }, or $null when there is no snapshot.
function Read-Snapshot([string]$Path) {
    if (-not [IO.File]::Exists($Path)) { return $null }
    $map = @{}; $withCode = $false
    foreach ($l in [IO.File]::ReadAllLines($Path, [Text.UTF8Encoding]::new($false))) {
        if ($l.StartsWith('#code')) { $withCode = $l.EndsWith('1'); continue }
        $f = $l.Split("`t", 4)
        if ($f.Count -eq 4) { $map[$f[3]] = @{ Kind = $f[0]; XY = $f[1]; Hash = $f[2] } }
    }
    return @{ WithCode = $withCode; Map = $map }
}
