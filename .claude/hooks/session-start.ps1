# SessionStart hook (decisions 40, 41, 48; K1): gives Claude one line of project context, and on Windows without
# PowerShell 7 asks Claude to offer the install once. Runs through kit-run.ps1 on Windows PowerShell 5.1 or 7.
# Never blocks and never fails a session: any error prints nothing and exits 0. No network calls; it only looks at
# PATH, one marker file, the module notes' header lines and git. Output: hookSpecificOutput.additionalContext (for Claude only).
#   Line:    "Phoenix kit: notes <names> (verified at <sha>) ...; branch <name> (protected: yes|no)." plus, v0.2, one
#            "<note>: N tagged file(s) changed since <sha>" per stale note (lib/notes-tags.ps1), plus ".NET SDK not
#            found" only when it is missing; the PowerShell version is named only inside the PowerShell 7 offer.
#   Offer:   Windows only, when pwsh.exe is not found and %LOCALAPPDATA%\claude-kit\ps7-declined does not exist.
#   Snapshot (K1): reads session_id from the hook input and, if this session has none yet (so resume and compact keep
#            the first one), records the kit folders' state for stop-check.ps1 (lib/snapshot.ps1). One git process.
#            Any snapshot error is silent: stop-check then stays silent too.
$ErrorActionPreference = 'Stop'
try {
    . ([IO.Path]::Combine($PSScriptRoot, 'lib', 'snapshot.ps1'))
    $evt = $null; try { $evt = Read-HookInput } catch { }
    # Protected: the same list as the guards (main, Development, QA, Staging, Staging/*, Production, Production/*).
    $ProtectedBranch = '^(main|development|qa|staging|staging/.+|production|production/.+)$'
    $onWindows = ($env:OS -eq 'Windows_NT')
    $v = $PSVersionTable.PSVersion

    # A program on PATH, found by looking at the folders (Get-Command costs about 1.7 s on 5.1).
    function Find-Exe([string]$Name, [string[]]$Extra) {
        $file = if ($onWindows) { "$Name.exe" } else { $Name }
        foreach ($d in @(([string]$env:PATH) -split [IO.Path]::PathSeparator) + $Extra) {
            if (-not $d -or $d.IndexOfAny([IO.Path]::GetInvalidPathChars()) -ge 0) { continue }
            if ([IO.File]::Exists([IO.Path]::Combine($d, $file))) { return $true }
        }
        return $false
    }
    $dotnetDirs = if ($onWindows -and $env:ProgramFiles) { @([IO.Path]::Combine($env:ProgramFiles, 'dotnet')) } else { @() }
    $dotnetFound = Find-Exe 'dotnet' $dotnetDirs

    $proj = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { [IO.Directory]::GetCurrentDirectory() }
    # v0.2 stale notes: parse the tags and start their git diff now, so it runs alongside the git calls below.
    $staleTags = $null; $staleRun = $null
    try {
        . ([IO.Path]::Combine($PSScriptRoot, 'lib', 'notes-tags.ps1'))
        $staleTags = Get-NoteFileTags ([IO.Path]::Combine($proj, '.claude'))
        if ($staleTags.Count -gt 0) { $staleRun = Start-StaleDiff $proj $staleTags }
    } catch { }
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $b = & git -C $proj symbolic-ref --short -q HEAD 2>$null; $code = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
    if ($code -eq 0 -and $b) { $branch = [string]$b; $prot = if ($branch -match "(?i)$ProtectedBranch") { 'yes' } else { 'no' } }
    elseif ($code -eq 1) { $branch = 'detached HEAD'; $prot = 'yes' }
    else { throw 'not a git work tree' }

    # Module notes: name and verified-at commit from each note's first lines (.NET reads only; never the note body).
    $notes = @(); $shas = @()
    $nd = [IO.Path]::Combine($proj, '.claude', 'docs', 'modules')
    if ([IO.Directory]::Exists($nd)) {
        foreach ($f in (Get-Sorted ([IO.Directory]::GetFiles($nd, '*.md')))) {
            $sha = ''
            $i = 0
            foreach ($l in [IO.File]::ReadLines($f)) { if ($i++ -ge 6) { break }; if ($l -match 'verified-at:\s*([0-9a-fA-F]{7,40})') { $sha = $Matches[1]; break } }
            $notes += [IO.Path]::GetFileNameWithoutExtension($f); $shas += $sha
        }
    }
    $u = @([Collections.Generic.HashSet[string]]::new([string[]]$shas))
    $noteText = if ($notes.Count -eq 0) { 'no module notes found' }
                elseif ($u.Count -eq 1 -and $u[0]) { "notes $($notes -join ', ') (verified at $($u[0]); read the one for the area before answering)" }
                else { 'notes ' + (@(for ($i = 0; $i -lt $notes.Count; $i++) { "$($notes[$i]) ($(if ($shas[$i]) { "verified at $($shas[$i])" } else { 'no verified-at' }))" }) -join ', ') + '; read the one for the area before answering' }
    $text = "Phoenix kit: $noteText; branch $branch (protected: $prot)."

    # Snapshot for stop-check (once per session id). Silent on any error.
    if ($evt -and $evt.session_id) {
        try {
            $snapPath = Get-StatePath $evt.session_id 'snapshot'
            if (-not [IO.File]::Exists($snapPath)) {
                $top = Find-RepoTop $proj
                $withCode = -not $dotnetFound
                Save-Snapshot $snapPath (Get-StatusMap $top $withCode) $withCode
            }
        } catch { }
    }

    # v0.2: one line per note whose tagged files changed since the tag's commit (the git diff started above, so it
    # ran alongside the snapshot's git status); nothing when none changed.
    try {
        if ($staleRun) {
            $unknown = @{}
            foreach ($s in (Get-StaleNotes $proj $staleTags $staleRun)) {
                if ($s.Error) { $unknown[$s.Sha] = 1; continue }
                $text += " $([IO.Path]::GetFileName($s.Note)): $($s.Changed.Count) tagged file(s) changed since $($s.Sha); re-check before relying on it."
            }
            foreach ($k in $unknown.Keys) { $text += " Notes verified at $k, a commit this clone does not have: treat them as unverified." }
        }
    } catch { }
    if (-not $dotnetFound) { $text += ' .NET SDK not found, so builds cannot run here.' }
    $text += ' Context for you; do not repeat it to the user unless it matters.'

    if ($onWindows -and $v.Major -lt 7) {
        $pwshDirs = @()
        if ($env:ProgramFiles) { $pwshDirs += [IO.Path]::Combine($env:ProgramFiles, 'PowerShell', '7') }
        if ($env:LOCALAPPDATA) { $pwshDirs += [IO.Path]::Combine($env:LOCALAPPDATA, 'Microsoft', 'WindowsApps') }
        $declined = $env:LOCALAPPDATA -and [IO.File]::Exists([IO.Path]::Combine($env:LOCALAPPDATA, 'claude-kit', 'ps7-declined'))
        if (-not $declined -and -not (Find-Exe 'pwsh' $pwshDirs)) {
            $text += ' PowerShell 7 offer (do this FIRST, before any other work, and only once): tell the user that the kit''s safety checks run on the built-in Windows PowerShell 5.1, which works, but the kit''s analysis scripts (pricing-copies and sql-refs) run only on PowerShell 7, so without it you cannot run them and will say what was not checked. ' +
                     'Offer to install it with exactly: winget install --id Microsoft.PowerShell -e --source winget . Run it only if the user says yes, and then ask them to start a new session. ' +
                     'If the user says no: tell them you will continue on the built-in Windows PowerShell 5.1, then run exactly: powershell -NoProfile -ExecutionPolicy Bypass -File .claude/scripts/ps7-offer.ps1 -Decline . It records the answer in %LOCALAPPDATA%\claude-kit (outside the repo), so the offer is not repeated.'
        }
    }
    # JSON by hand (.NET calls only: loading ConvertTo-Json's module costs ~100-250 ms). Escape \ " and control characters.
    $esc = [regex]::Replace($text, '[\\"\x00-\x1f]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
    $json = '{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"' + $esc + '"}}'
    [Console]::Out.Write($json)
    exit 0
}
catch {
    exit 0
}
