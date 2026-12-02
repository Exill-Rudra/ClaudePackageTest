#requires -Version 7.0
# Stop check: when Claude is about to finish, are .claude/ or eval/ different from the last commit (HEAD)?
# If so, block the stop ONCE and tell Claude to list each file and its undo for the user. A reporting aid, not a safety
# gate. An error inside the script blocks once (stop-check-error); if pwsh is missing or can't start, the settings give
# this hook no "onFailure", so Claude simply stops (fail open). No session_id: always allowed (nowhere to keep state).
#   - stop_hook_active (Claude is already continuing because of a stop hook): always allowed, so it can't loop.
#   - Counts staged, unstaged and untracked files; ignored files, and .claude/settings.local.json by name, are left out.
#   - Blocks again only when the list changes: the last list reported is kept as a hash in the temp folder, named by
#     session (claude-kit-check/<session>/stop-check.txt), outside the repo. Never file contents.
#   - One git process per stop (~120 ms on /mnt/c), plus PowerShell's start-up.
#
# Rule ([kit] tag)        line  what it reports
#   stop-check             100   .claude/ or eval/ differ from HEAD; lists each file with its undo. Never reverts.
# Each line number points at a "# RULE" marker below; tests/run-tests.ps1 checks that they match.

$ErrorActionPreference = 'Stop'
$KitDirs = @('.claude', 'eval')
$Skip = '.claude/settings.local.json'     # personal settings; not git-ignored in every repo

# The work tree that holds the project folder: the nearest folder with .git (a folder, or a file for a linked work tree).
function Find-RepoTop([string]$Start) {
    $d = [IO.DirectoryInfo]::new([IO.Path]::GetFullPath($Start))
    while ($d) {
        $dot = Join-Path $d.FullName '.git'
        if ([IO.Directory]::Exists($dot) -or [IO.File]::Exists($dot)) { return $d.FullName }
        $d = $d.Parent
    }
    throw 'not in a git repository'
}

# Hook input with System.Text.Json (loads faster than ConvertFrom-Json). Text fields, and stop_hook_active as a boolean.
function Read-HookInput {
    $r = [System.Text.Json.JsonDocument]::Parse([Console]::In.ReadToEnd()).RootElement
    function Get-Field($Name) {
        $v = [System.Text.Json.JsonElement]::new()
        if ($r.ValueKind -ne 'Object' -or -not $r.TryGetProperty($Name, [ref]$v)) { return $null }
        switch ($v.ValueKind) { 'String' { return $v.GetString() } 'True' { return $true } 'False' { return $false } default { return $null } }
    }
    return [pscustomobject]@{ session_id = [string](Get-Field 'session_id'); cwd = [string](Get-Field 'cwd'); active = ((Get-Field 'stop_hook_active') -eq $true) }
}

# git status of the kit folders against HEAD: one entry per path, "XY path" (X = index vs HEAD, Y = work tree vs index).
function Get-KitStatus([string]$Top) {
    $out = & git --literal-pathspecs -C $Top status --porcelain=v1 -z --untracked-files=all --no-renames -- @KitDirs 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'git failed' }
    return @((@($out) -join "`n") -split "`0" | Where-Object { $_.Length -ge 4 -and $_.Substring(3) -ne $Skip })
}

# One line per file: what differs and the exact undo back to HEAD. Paths are quoted for bash and PowerShell.
function Format-Undo([string[]]$Entries) {
    $max = 20
    $lines = @(); $fromGit = $false; $fromRm = $false
    foreach ($e in @($Entries | Select-Object -First $max)) {
        $x = $e[0]; $y = $e[1]; $p = $e.Substring(3)
        $q = if ($p.Contains("'")) { $null } else { "'$p'" }
        if ($x -eq '?') { $what = 'new'; $undo = "rm -- $q" }
        elseif ($x -eq 'A') { $what = 'new'; $undo = "git rm -f -- $q"; $fromRm = $true }
        else {
            $what = if ($x -eq 'D' -or $y -eq 'D') { 'deleted' } else { 'modified' }
            $undo = "git checkout HEAD -- $q"; $fromGit = $true
        }
        if (-not $q) { $lines += "  $what  $p  (undo: $($undo -replace ' \S*$', '') on this path; the name has a quote, so type it carefully)" }
        else { $lines += "  $what  $p  undo: $undo" }
    }
    if ($Entries.Count -gt $max) { $lines += "  ... and $($Entries.Count - $max) more; run: git status -- .claude eval" }
    if ($fromGit) { $lines += '  git checkout HEAD puts back the committed version; uncommitted edits the file had cannot be restored from git.' }
    if ($fromRm) { $lines += '  git rm -f deletes the new file from git and from disk; uncommitted edits the file had cannot be restored from git.' }
    return $lines
}

function Get-StatePath([string]$SessionId) {
    $sid = $SessionId -replace '[^\w-]', ''
    if (-not $sid) { throw 'no session id' }
    return Join-Path ([IO.Path]::GetTempPath()) "claude-kit-check/$sid/stop-check.txt"
}

$active = $false; $sid = ''
try {
    $evt = Read-HookInput
    $active = $evt.active
    $sid = $evt.session_id -replace '[^\w-]', ''
    if ($active) { exit 0 }                                          # second stop: always allowed
    if (-not $sid) { exit 0 }                                        # no session id: can't block "once", so allow
    $root = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { $evt.cwd }
    if (-not $root) { throw 'no project directory' }
    $top = Find-RepoTop $root
    $state = Get-StatePath $sid
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)     # git prints UTF-8 paths

    $entries = @(Get-KitStatus $top | Sort-Object -CaseSensitive)
    if ($entries.Count -eq 0) {
        if ([IO.File]::Exists($state)) { [IO.File]::Delete($state) }  # clean again: a later change is new
        exit 0
    }
    $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($entries -join "`0")))
    if ([IO.File]::Exists($state) -and [IO.File]::ReadAllText($state).Trim() -eq $hash) { exit 0 }   # this list was already reported
    [void][IO.Directory]::CreateDirectory((Split-Path $state -Parent))
    [IO.File]::WriteAllText($state, $hash)

    # RULE stop-check
    $msg = @('[kit] stop-check: .claude/ or eval/ differ from the last commit. Before you finish, list these files for the user with the undo for each, and say which ones this task changed and why. Do not undo them yourself; the undo is for the user to run.')
    $msg += Format-Undo $entries
    [Console]::Error.WriteLine(($msg -join "`n"))
    exit 2
}
catch {
    if ($active -or -not $sid) { exit 0 }
    [Console]::Error.WriteLine('[kit] stop-check-error: the end-of-task kit check could not run. Tell the developer in your report; do not retry. See .claude/docs/install.md.')
    exit 2
}
