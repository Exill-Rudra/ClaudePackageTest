# SessionStart hook (decisions 40, 41, 48; K1): gives Claude one line of project context, and on Windows without
# PowerShell 7 asks Claude to offer the install once. Runs through kit-run.ps1 on Windows PowerShell 5.1 or 7.
# Never blocks and never fails a session: any error prints nothing and exits 0. No network calls; it only looks at
# PATH, one marker file, the module notes' header lines and git. Output: hookSpecificOutput.additionalContext (for Claude only).
#   Line:    "Phoenix kit: notes <names> (verified at <sha>) ...; branch <name> (protected: yes|no)." plus, v0.2, one
#            "<note>: N tagged file(s) changed since <sha>" per stale note (lib/notes-tags.ps1), plus ".NET SDK not
#            found" only when it is missing; the PowerShell version is named only inside the PowerShell 7 offer.
#            v0.6: "Base <remote branch> (last fetch N day(s) ago) has N commit(s) since this branch started, touching the
#            <top 3 note areas> area(s)" when the base moved; no network call; nothing when the base has no new commits.
#   Offer:   Windows only, when pwsh.exe is not found and %LOCALAPPDATA%\claude-kit\ps7-declined does not exist.
#            v0.7.5: after a decline, every session adds one sentence naming the scripts that can't run and the fallback.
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
    # v0.6: what changed on the base branch since this branch started, as of the last fetch (no network call). Base =
    # the branch's upstream on a protected branch, else the remote protected branch (newest 6 by commit date) whose
    # merge-base with HEAD is newest. One line naming the note areas those commits touched; nothing when none.
    try {
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try {
            $base = ''; $mb = ''
            if ($prot -eq 'yes' -and $branch -ne 'detached HEAD') {
                $up = & git -C $proj rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>$null
                if ($LASTEXITCODE -eq 0 -and $up) { $base = [string]$up; $mb = 'HEAD' }
            } else {
                $refs = @(& git -C $proj for-each-ref --sort=-committerdate --format='%(refname:short)' refs/remotes 2>$null |
                          Where-Object { $_ -match '^[^/]+/(.+)$' -and $Matches[1] -match "(?i)$ProtectedBranch" -and $_ -notmatch '/HEAD$' } | Select-Object -First 6)
                $runs = @{}
                foreach ($r in $refs) {
                    $psi = [Diagnostics.ProcessStartInfo]::new('git')
                    $psi.Arguments = '-C "' + $proj + '" merge-base HEAD "' + $r + '"'
                    $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
                    $runs[$r] = [Diagnostics.Process]::Start($psi)
                }
                $mbs = @{}
                foreach ($r in $refs) { $pr = $runs[$r]; $o = $pr.StandardOutput.ReadToEnd().Trim(); [void]$pr.StandardError.ReadToEnd(); $pr.WaitForExit(); if ($pr.ExitCode -eq 0 -and $o) { $mbs[$r] = $o } }
                if ($mbs.Count -gt 0) {
                    $keys = @($refs | Where-Object { $mbs.ContainsKey($_) })
                    $times = @(& git -C $proj show -s --format=%ct @($keys | ForEach-Object { $mbs[$_] }) 2>$null)
                    $best = -1
                    for ($i = 0; $i -lt $keys.Count -and $i -lt $times.Count; $i++) { if ([long]$times[$i] -gt $best) { $best = [long]$times[$i]; $base = $keys[$i]; $mb = $mbs[$keys[$i]] } }
                }
            }
            if ($base) {
                $log = @(& git -C $proj log --format=%H --name-only "$mb..$base" -- 2>$null)
                $n = @($log | Where-Object { $_ -match '^[0-9a-f]{40}$' }).Count
                if ($n -gt 0) {
                    $changedSet = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
                    foreach ($l in $log) { if ($l -and $l -notmatch '^[0-9a-f]{40}$') { [void]$changedSet.Add([IO.Path]::GetFileName($l)) } }
                    $hits = @{}   # note name -> distinct changed tagged files
                    if ($staleTags) { foreach ($tg in $staleTags) { foreach ($g in $tg.Groups) { foreach ($f in $g.Files) {
                        $bn = [IO.Path]::GetFileName($f); $nn = [IO.Path]::GetFileNameWithoutExtension($tg.Note)
                        if ($changedSet.Contains($bn)) { if (-not $hits.ContainsKey($nn)) { $hits[$nn] = @{} }; $hits[$nn][$bn] = 1 }
                    } } } }
                    $ranked = @($hits.Keys | Sort-Object -Property @{ Expression = { $hits[$_].Count }; Descending = $true }, @{ Expression = { $_ } })
                    $areas = @($ranked | Select-Object -First 3)
                    if ($ranked.Count -gt 3) { $areas += "+$($ranked.Count - 3) more" }
                    $fh = [IO.Path]::Combine((Find-RepoTop $proj), '.git', 'FETCH_HEAD')
                    $age = if ([IO.File]::Exists($fh)) { ' (last fetch ' + [int]([DateTime]::UtcNow - [IO.File]::GetLastWriteTimeUtc($fh)).TotalDays + ' day(s) ago)' } else { '' }
                    $what = if ($areas.Count -gt 0) { "touching the $($areas -join ', ') area(s): read those files fresh" } else { 'none in the notes'' areas' }
                    $since = if ($mb -eq 'HEAD') { 'not in your local copy yet' } else { 'since this branch started' }
                    $text += " Base $base$age has $n commit(s) $since, $what."
                }
            }
        } finally { $ErrorActionPreference = $eap }
    } catch { }
    if (-not $dotnetFound) { $text += ' .NET SDK not found, so builds cannot run here.' }
    $text += ' Context for you; do not repeat it to the user unless it matters.'

    if ($onWindows -and $v.Major -lt 7) {
        $pwshDirs = @()
        if ($env:ProgramFiles) { $pwshDirs += [IO.Path]::Combine($env:ProgramFiles, 'PowerShell', '7') }
        if ($env:LOCALAPPDATA) { $pwshDirs += [IO.Path]::Combine($env:LOCALAPPDATA, 'Microsoft', 'WindowsApps') }
        if (-not (Find-Exe 'pwsh' $pwshDirs)) {
            # v0.7.5: phx-find, sql-refs and pricing-copies need PowerShell 7. The offer comes once; after a "no", every
            # session still says which scripts can't run and what to use instead, so a skipped check is never silent.
            $declined = $env:LOCALAPPDATA -and [IO.File]::Exists([IO.Path]::Combine($env:LOCALAPPDATA, 'claude-kit', 'ps7-declined'))
            $fallback = 'search C# with git grep -n <name> -- ''*.cs'' (designer bindings included) and the SQL scripts with the Grep tool (path PhoenixRepository/Assets/DB, glob *.sql; it reads the UTF-16 file), check every pricing copy by hand from pricing.md, and say in the answer which of those checks were skipped'
            if (-not $declined) {
                $text += ' PowerShell 7 offer (do this FIRST, before any other work, and only once): tell the user that the kit''s safety checks run on the built-in Windows PowerShell 5.1, which works, but the kit''s search and analysis scripts (phx-find, sql-refs and pricing-copies) run only on PowerShell 7; without it you fall back to plain searches and say what was not checked. ' +
                         'Offer to install it with exactly: winget install --id Microsoft.PowerShell -e --source winget . Run it only if the user says yes, and then ask them to start a new session. ' +
                         'If the user says no: tell them you will continue on the built-in Windows PowerShell 5.1 without those scripts, then run exactly: powershell -NoProfile -ExecutionPolicy Bypass -File .claude/scripts/ps7-offer.ps1 -Decline . It records the answer in %LOCALAPPDATA%\claude-kit (outside the repo), so the offer is not repeated. ' +
                         'Until PowerShell 7 is installed: ' + $fallback + '.'
            } else {
                $text += ' PowerShell 7 is not installed (the user declined it), so phx-find, sql-refs and pricing-copies cannot run here: ' + $fallback + '. When a skipped check matters to the answer, mention once that installing PowerShell 7 (winget install --id Microsoft.PowerShell -e --source winget) enables them.'
            }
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
