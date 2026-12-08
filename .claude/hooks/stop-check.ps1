# Stop check: when Claude is about to finish, did .claude/ or eval/ change DURING this session?
# A reporting aid, not a safety gate. It compares against the snapshot session-start.ps1 took when the session began
# (lib/snapshot.ps1). With no snapshot for this session (session-start did not run, or failed) it stays SILENT: on a
# developer PC the kit itself is untracked, so "differs from HEAD" would fire on every stop (K1, 8 Dec).
# If something changed, block the stop ONCE and tell Claude to list each file for the user with its undo.
# An error inside the script, once a snapshot exists, blocks once (stop-check-error); if PowerShell is missing or can't
# start, the settings give this hook no "onFailure", so Claude simply stops (fail open). No session_id: always allowed.
#   - stop_hook_active (Claude is already continuing because of a stop hook): always allowed, so it can't loop.
#   - Reported: a kit entry whose git status or content hash differs from the snapshot, and an untracked kit file that
#     existed at the start and is gone now. Ignored files, and .claude/settings.local.json by name, are left out.
#   - Undo: only for a file that did not differ from HEAD when the session began (git can put it back). A file that
#     already differed (for example the untracked kit itself) gets no undo, because git cannot restore its earlier state.
#   - Blocks again only when the reported list changes: its hash is kept in the temp folder, named by session
#     (claude-kit-check/<session>/stop-check.txt), outside the repo. Never file contents.
#   - One git process per stop (~120 ms on /mnt/c), plus PowerShell's start-up and hashing the listed files.
#   - .NET SDK missing (decision 40): if C# or project files changed during the session and no dotnet is found on PATH,
#     block once per list and tell Claude to offer the .NET 10 SDK (winget on Windows; only after the user approves),
#     then build. Uses the same git call; silent when the session's snapshot has no code list.
#
# Rule ([kit] tag)        line  what it reports
#   stop-check             105   .claude/ or eval/ changed during the session; lists each file (with its undo when git has one).
#   dotnet-missing         116   C# or project files changed during the session and no .NET SDK (dotnet) on PATH.
# Each line number points at a "# RULE" marker below; tests/run-tests.ps1 checks that they match.

$ErrorActionPreference = 'Stop'

# One line per file: what changed and, when git can put it back, the exact undo. Paths are quoted for bash and PowerShell.
function Format-Undo([string[]]$Entries, $Before, [string[]]$Gone) {
    $max = 20
    $lines = @(); $fromGit = $false; $fromRm = $false; $noUndo = $false; $shown = 0
    foreach ($e in $Entries) {
        if ($shown -ge $max) { break }; $shown++
        $x = $e[0]; $y = $e[1]; $p = $e.Substring(3)
        $what = if ($x -eq '?' -or $x -eq 'A') { 'new' } elseif ($x -eq 'D' -or $y -eq 'D') { 'deleted' } else { 'modified' }
        if ($Before.ContainsKey($p)) { $lines += "  changed  $p  (no undo: it already differed from the last commit when the session began)"; $noUndo = $true; continue }
        $q = if ($p.Contains("'")) { $null } else { "'$p'" }
        if ($x -eq '?') { $undo = "rm -- $q" }
        elseif ($x -eq 'A') { $undo = "git rm -f -- $q"; $fromRm = $true }
        else { $undo = "git checkout HEAD -- $q"; $fromGit = $true }
        if (-not $q) { $lines += "  $what  $p  (undo: $($undo -replace ' \S*$', '') on this path; the name has a quote, so type it carefully)" }
        else { $lines += "  $what  $p  undo: $undo" }
    }
    foreach ($g in $Gone) {
        if ($shown -ge $max) { break }; $shown++
        $lines += "  deleted  $g  (no undo: it was untracked, so git has no copy)"; $noUndo = $true
    }
    $total = $Entries.Count + $Gone.Count
    if ($total -gt $max) { $lines += "  ... and $($total - $max) more; run: git status -- .claude eval" }
    if ($fromGit) { $lines += '  git checkout HEAD puts back the committed version; uncommitted edits the file had cannot be restored from git.' }
    if ($fromRm) { $lines += '  git rm -f deletes the new file from git and from disk; uncommitted edits the file had cannot be restored from git.' }
    if ($noUndo) { $lines += '  For a file with no undo, tell the user what you changed so they can put it back by hand.' }
    return $lines
}
function Get-ListHash([string[]]$Entries) {
    return ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($Entries -join "`0"))) -replace '-', '')
}
# Entries of $Now (kind $Kind) that differ from the snapshot, as git porcelain lines; and untracked snapshot files now gone.
function Compare-Snapshot($Now, $Snap, [string]$Kind) {
    $changed = @(); $gone = @(); $before = @{}
    foreach ($p in $Now.Keys) {
        $n = $Now[$p]; if ($n.Kind -ne $Kind) { continue }
        $s = $Snap[$p]
        if ($s -and $s.Kind -eq $Kind) {
            $before[$p] = $true
            if ($s.XY -eq $n.XY -and $s.Hash -eq $n.Hash) { continue }
        }
        $changed += $n.Line
    }
    foreach ($p in $Snap.Keys) {
        $s = $Snap[$p]
        if ($s.Kind -eq $Kind -and $s.XY -eq '??' -and -not $Now.Contains($p) -and -not [IO.File]::Exists([IO.Path]::Combine($script:top, $p))) { $gone += $p }
    }
    return @{ Changed = (Get-Sorted $changed); Gone = (Get-Sorted $gone); Before = $before }
}
function Test-Reported([string]$State, [string[]]$List) {
    if ($List.Count -eq 0) { if ([IO.File]::Exists($State)) { [IO.File]::Delete($State) }; return $true }   # clean again: a later change is new
    $hash = Get-ListHash $List
    if ([IO.File]::Exists($State) -and [IO.File]::ReadAllText($State).Trim() -eq $hash) { return $true }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($State))
    [IO.File]::WriteAllText($State, $hash)
    return $false
}

$active = $false; $sid = ''; $armed = $false
try {
    . ([IO.Path]::Combine($PSScriptRoot, 'lib', 'snapshot.ps1'))
    $evt = Read-HookInput
    $active = $evt.active; $sid = $evt.session_id
    if ($active -or -not $sid) { exit 0 }                            # second stop, or nowhere to keep state: allowed
    $snapPath = Get-StatePath $sid 'snapshot'
    if (-not [IO.File]::Exists($snapPath)) { exit 0 }                # no snapshot: silent (reporting aid)
    $armed = $true
    $snap = Read-Snapshot $snapPath
    $root = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { $evt.cwd }
    if (-not $root) { throw 'no project directory' }
    $script:top = Find-RepoTop $root
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)     # git prints UTF-8 paths
    $checkCode = $snap.WithCode -and -not (Test-Dotnet)
    $now = Get-StatusMap $script:top $checkCode

    $msg = @()
    $kit = Compare-Snapshot $now $snap.Map 'kit'
    $kitList = @($kit.Changed) + @($kit.Gone | ForEach-Object { "gone $_" })
    if (-not (Test-Reported (Get-StatePath $sid 'stop-check') $kitList)) {
        # RULE stop-check
        $msg += '[kit] stop-check: .claude/ or eval/ changed during this session. Before you finish, list these files for the user with the undo for each, and say which ones this task changed and why. Do not undo them yourself; the undo is for the user to run.'
        $msg += Format-Undo $kit.Changed $kit.Before $kit.Gone
    }

    if ($checkCode) {
        $cs = Compare-Snapshot $now $snap.Map 'code'
        $codeList = @($cs.Changed) + @($cs.Gone | ForEach-Object { "gone $_" })
        if (-not (Test-Reported (Get-StatePath $sid 'dotnet-check') $codeList)) {
            $how = if ($env:OS -eq 'Windows_NT') { 'offer to install it with exactly: winget install --id Microsoft.DotNet.SDK.10 -e --source winget .' }
                   else { 'offer to install it with this system''s package manager (this is not Windows, so do not offer winget).' }
            # RULE dotnet-missing
            $msg += "[kit] dotnet-missing: $($codeList.Count) C# or project file(s) changed during this session, but the .NET SDK (dotnet) was not found on this PC, so the change has not been proven to compile. Before you finish: tell the user that the .NET 10 SDK is needed to build and check this change, and $how Install it only after the user approves; then build (dotnet build) and report the result. If the user declines, say in your report that the change was not compiled."
        }
    }
    if ($msg.Count -eq 0) { exit 0 }
    [Console]::Error.WriteLine(($msg -join "`n"))
    exit 2
}
catch {
    if ($active -or -not $sid -or -not $armed) { exit 0 }
    [Console]::Error.WriteLine('[kit] stop-check-error: the end-of-task kit check could not run. Tell the developer in your report; do not retry. See .claude/docs/install.md.')
    exit 2
}
