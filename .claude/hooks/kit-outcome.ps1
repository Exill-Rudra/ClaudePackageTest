# Outcome check for shell commands (Bash, PowerShell): did THIS command change .claude/, eval/ or git's push settings?
# Catches any wording (python -c, node -e, git diff --output, ...) because it compares the RESULT, not the text.
#   pre  (PreToolUse):                     saves a fingerprint before the command runs.
#   post (PostToolUse, PostToolUseFailure): compares; if it changed, exit 2 and the message goes to Claude.
# The fingerprint (temp folder, keyed by session and tool call) holds the branch, a hash of the git settings, and a
# SHA-256 per kit file with its path. Never file contents or setting values. A developer's own earlier edits are in
# both fingerprints, so they never trigger it. No git process runs unless a change is seen (git costs ~120 ms per call).
# Fail closed: if the "pre" step can't run, the command is blocked (exit 2).
#
# Rule ([kit] tag)        line  what it reports
#   kit-files              214   the command changed a file under .claude/ or eval/ (tracked, untracked or ignored);
#                                lists each file with its undo (git checkout HEAD -- <path>, or delete if new). Never reverts.
#   git-config             219  the command changed git aliases, includes or push settings
# Each line number points at a "# RULE" marker below; tests/run-tests.ps1 checks that they match.
param([Parameter(Mandatory)][ValidateSet('pre', 'post')][string]$Phase)

$ErrorActionPreference = 'Stop'
$KitDirs = @('.claude', 'eval')
$CfgSections = @('alias', 'include', 'includeif', 'push', 'remote')   # git settings that can hide or redirect a push

function Invoke-Git([string[]]$GitArgs) {
    $ErrorActionPreference = 'Continue'              # 5.1: git's stderr would otherwise stop the script (local to this function)
    $out = & git --literal-pathspecs -c core.quotepath=off -C $script:top @GitArgs 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'git failed' }
    return @($out)
}
# Same, for commands run with -z: returns the NUL-separated entries.
function Invoke-GitZ([string[]]$GitArgs) {
    $text = (Invoke-Git $GitArgs) -join "`n"
    return @($text -split "`0" | Where-Object { $_ -ne '' })
}
function Get-Hash([byte[]]$Bytes) { return ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($Bytes)) -replace '-', '') }

# The work tree that holds the project folder: the nearest folder with .git (a folder, or a file for a linked work tree).
function Find-Repo([string]$Start) {
    $d = [IO.DirectoryInfo]::new([IO.Path]::GetFullPath($Start))
    while ($d) {
        $dot = Join-Path $d.FullName '.git'
        if ([IO.Directory]::Exists($dot)) { return @{ Top = $d.FullName; Git = $dot; Common = $dot } }
        if ([IO.File]::Exists($dot)) {
            if ([IO.File]::ReadAllText($dot).Trim() -notmatch '^gitdir:\s*(.+)$') { throw 'bad .git file' }
            $g = $Matches[1]; if (-not [IO.Path]::IsPathRooted($g)) { $g = Join-Path $d.FullName $g }
            $common = $g; $cf = Join-Path $g 'commondir'
            if ([IO.File]::Exists($cf)) { $c = [IO.File]::ReadAllText($cf).Trim(); $common = if ([IO.Path]::IsPathRooted($c)) { $c } else { Join-Path $g $c } }
            return @{ Top = $d.FullName; Git = $g; Common = $common }
        }
        $d = $d.Parent
    }
    throw 'not in a git repository'
}

# Fingerprint: HEAD (branch or commit), a hash of the push-related git settings, and path -> SHA-256 for every file
# under .claude/ and eval/ on disk (untracked and ignored files too, so .claude/settings.local.json counts).
function Get-Fingerprint($Repo) {
    $head = [IO.File]::ReadAllText((Join-Path $Repo.Git 'HEAD')).Trim()
    $cfg = [Text.StringBuilder]::new()
    $home_ = if ($env:HOME) { $env:HOME } else { $HOME }
    $xdg = if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $home_ '.config' }
    $cfgFiles = @((Join-Path $Repo.Common 'config'), (Join-Path $Repo.Git 'config.worktree'))
    $cfgFiles += if ($env:GIT_CONFIG_GLOBAL) { @($env:GIT_CONFIG_GLOBAL) } else { @((Join-Path $home_ '.gitconfig'), (Join-Path $xdg 'git/config')) }
    foreach ($f in $cfgFiles) {
        if (-not [IO.File]::Exists($f)) { continue }
        [void]$cfg.Append("#$f`n"); $keep = $false
        foreach ($l in [IO.File]::ReadAllLines($f)) {
            if ($l -match '^\s*\[\s*([A-Za-z0-9.-]+)') { $keep = $Matches[1].ToLowerInvariant() -in $CfgSections }
            if ($keep) { [void]$cfg.Append("$l`n") }
        }
    }
    $files = [Collections.Generic.SortedDictionary[string, string]]::new([StringComparer]::Ordinal)
    foreach ($k in $KitDirs) {
        $dir = Join-Path $Repo.Top $k
        if (-not [IO.Directory]::Exists($dir)) { continue }
        foreach ($f in [IO.Directory]::EnumerateFiles($dir, '*', [IO.SearchOption]::AllDirectories)) {
            $rel = $f.Substring($Repo.Top.TrimEnd('\', '/').Length + 1) -replace '\\', '/'   # $f is under $Repo.Top (GetRelativePath is not in .NET Framework)
            $files[$rel] = Get-Hash ([IO.File]::ReadAllBytes($f))
        }
    }
    return @{ Head = $head; Cfg = (Get-Hash ([Text.Encoding]::UTF8.GetBytes($cfg.ToString()))); Files = $files }
}
function Save-Fingerprint($Fp, [string]$Path) {
    $lines = @($Fp.Head, $Fp.Cfg) + @(foreach ($k in $Fp.Files.Keys) { "$($Fp.Files[$k])`t$k" })
    [IO.File]::WriteAllLines($Path, [string[]]$lines)
}
function Read-Fingerprint([string]$Path) {
    $lines = [IO.File]::ReadAllLines($Path)
    $files = [Collections.Generic.SortedDictionary[string, string]]::new([StringComparer]::Ordinal)
    foreach ($l in ($lines | Select-Object -Skip 2)) { $h, $p = $l -split "`t", 2; $files[$p] = $h }
    return @{ Head = $lines[0]; Cfg = $lines[1]; Files = $files }
}
# Kit files whose content, presence or absence differs between two fingerprints.
function Get-ChangedFiles($A, $B) {
    $out = @()
    foreach ($k in $A.Files.Keys) { $v = $null; if (-not $B.Files.TryGetValue($k, [ref]$v) -or $v -ne $A.Files[$k]) { $out += $k } }
    foreach ($k in $B.Files.Keys) { if (-not $A.Files.ContainsKey($k)) { $out += $k } }
    return $out
}
# Of these paths, the ones git status lists (changed against HEAD or the index, or untracked).
function Get-StatusPaths([string[]]$Paths) {
    $out = @(); $skip = $false
    foreach ($e in (Invoke-GitZ (@('status', '--porcelain', '-z', '--untracked-files=all', '--') + $Paths))) {
        if ($skip) { $skip = $false; continue }
        if ($e.Length -lt 4) { continue }
        if ($e[0] -in 'R', 'C') { $skip = $true }          # a rename entry is followed by its old path
        $out += $e.Substring(3)
    }
    return $out
}
# Of these paths, the ones in the last commit (HEAD) and the ones in the index. No commit yet: none in HEAD.
function Get-GitState([string[]]$Paths) {
    $inHead = @()
    $ErrorActionPreference = 'Continue'              # 5.1: see Invoke-Git (local to this function)
    & git -C $script:top rev-parse -q --verify 'HEAD^{commit}' *> $null
    $ErrorActionPreference = 'Stop'
    if ($LASTEXITCODE -eq 0) { $inHead = @(Invoke-GitZ (@('ls-tree', '-r', '-z', '--name-only', '--full-tree', 'HEAD', '--') + $Paths)) }
    $inIndex = @(Invoke-GitZ (@('ls-files', '-z', '--') + $Paths))
    return @{ Head = $inHead; Index = $inIndex }
}
# One line per changed kit file: what happened and the exact undo for the user. Paths are quoted for bash and PowerShell.
function Format-Undo($Before, $After, [string[]]$Paths) {
    $max = 20
    $shown = @($Paths | Select-Object -First $max)
    $git = Get-GitState $shown
    $lines = @(); $fromGit = $false
    foreach ($p in $shown) {
        $q = if ($p.Contains("'")) { $null } else { "'$p'" }
        $wasThere = $Before.Files.ContainsKey($p); $isThere = $After.Files.ContainsKey($p)
        $what = if (-not $wasThere) { 'new' } elseif (-not $isThere) { 'deleted' } else { 'modified' }
        if (-not $wasThere) {
            $undo = if ($p -cin $git.Index -and $p -cnotin $git.Head) { "git rm -f -- $q" } else { "rm -- $q" }
        } elseif ($p -cin $git.Head) { $undo = "git checkout HEAD -- $q"; $fromGit = $true }
        elseif ($p -cin $git.Index) { $undo = "git checkout -- $q"; $fromGit = $true }
        else { $undo = $null }
        if (-not $undo) { $lines += "  $what  $p  (not in git, so git cannot restore it; ask the user if they have a copy)" }
        elseif (-not $q) { $lines += "  $what  $p  (undo: $($undo -replace ' \S*$', '') on this path; the name has a quote, so type it carefully)" }
        else { $lines += "  $what  $p  undo: $undo" }
    }
    if ($Paths.Count -gt $max) { $lines += "  ... and $($Paths.Count - $max) more; run: git status -- .claude eval" }
    if ($fromGit) { $lines += '  git checkout puts back the committed (or staged) version; uncommitted edits the file had before the command cannot be restored from git.' }
    return $lines
}

function Get-StatePath($evt) {
    $sid = ([string]$evt.session_id) -replace '[^\w-]', ''
    $tid = ([string]$evt.tool_use_id) -replace '[^\w-]', ''
    if (-not $sid -or -not $tid) { throw 'no session or tool call id' }
    $dir = Join-Path ([IO.Path]::GetTempPath()) "claude-kit-check/$sid"
    return @{ Dir = $dir; File = (Join-Path $dir "$tid.txt") }
}

# Hook input, read as UTF-8 on every version (Windows PowerShell 5.1 would decode it with the console code page, so a
# non-ASCII name such as a cafe-with-accent .sql would not match). On PowerShell 7 it is parsed with System.Text.Json (about 150 ms faster than
# ConvertFrom-Json); on 5.1 with ConvertFrom-Json. Only string fields are read.
function Read-HookInput {
    $raw = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.UTF8Encoding]::new($false)).ReadToEnd()
    $in = [ordered]@{}
    if ($PSVersionTable.PSVersion.Major -ge 7) {
        $r = [System.Text.Json.JsonDocument]::Parse($raw).RootElement
        function Get-Text($El, [string[]]$Path) {
            foreach ($p in $Path) { $v = [System.Text.Json.JsonElement]::new(); if ($El.ValueKind -ne 'Object' -or -not $El.TryGetProperty($p, [ref]$v)) { return $null }; $El = $v }
            if ($El.ValueKind -eq 'String') { return $El.GetString() }; return $null
        }
        foreach ($k in @('command', 'file_path', 'notebook_path', 'path', 'glob')) { $in[$k] = Get-Text $r @('tool_input', $k) }
        return [pscustomobject]@{ tool_name = (Get-Text $r 'tool_name'); cwd = (Get-Text $r 'cwd'); session_id = (Get-Text $r 'session_id')
                                  tool_use_id = (Get-Text $r 'tool_use_id'); tool_input = [pscustomobject]$in }
    }
    $r = $raw | ConvertFrom-Json
    function Get-Str($v) { if ($v -is [string]) { return $v }; return $null }
    foreach ($k in @('command', 'file_path', 'notebook_path', 'path', 'glob')) { $v = $null; if ($r.tool_input) { $v = $r.tool_input.$k }; $in[$k] = Get-Str $v }
    return [pscustomobject]@{ tool_name = (Get-Str $r.tool_name); cwd = (Get-Str $r.cwd); session_id = (Get-Str $r.session_id)
                              tool_use_id = (Get-Str $r.tool_use_id); tool_input = [pscustomobject]$in }
}

$tag = 'guard-error'
try {
    $evt = Read-HookInput
    $root = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { [string]$evt.cwd }
    if (-not $root) { throw 'no project directory' }
    $repo = Find-Repo $root
    $script:top = $repo.Top
    $state = Get-StatePath $evt

    if ($Phase -eq 'pre') {
        # Remove fingerprints older than a day (a blocked call never reaches "post").
        $base = Split-Path $state.Dir -Parent
        if (Test-Path -LiteralPath $base) {
            Get-ChildItem -LiteralPath $base -Recurse -File -ErrorAction SilentlyContinue |
                Where-Object { $_.LastWriteTimeUtc -lt [DateTime]::UtcNow.AddDays(-1) } | Remove-Item -Force -ErrorAction SilentlyContinue
        }
        $fp = Get-Fingerprint $repo
        [void](New-Item -ItemType Directory -Force -Path $state.Dir)
        Save-Fingerprint $fp $state.File
        exit 0
    }

    # post
    $tag = 'kit-check-error'
    if (-not (Test-Path -LiteralPath $state.File)) { throw 'no fingerprint from before the command' }
    $before = Read-Fingerprint $state.File
    Remove-Item -LiteralPath $state.File -Force
    $after = Get-Fingerprint $repo
    $changed = @(Get-ChangedFiles $before $after)
    $report = $changed
    if ($changed.Count -gt 0) { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) }   # git prints UTF-8 paths
    if ($changed.Count -gt 0 -and $before.Head -ne $after.Head) {
        # The command switched branch or commit. Files that differ between the two commits were changed by the switch;
        # anything else, or one of those files no longer matching the new commit, was changed by the command.
        $old = if ($before.Head -match '^ref:\s*(.+)$') { $Matches[1] } else { $before.Head }
        $byCheckout = @(Invoke-Git (@('diff', '--name-only', $old, 'HEAD', '--') + $KitDirs))
        $switched = @($changed | Where-Object { $_ -cin $byCheckout })
        $dirty = if ($switched.Count) { @(Get-StatusPaths $switched) } else { @() }
        $report = @($changed | Where-Object { $_ -cnotin $byCheckout -or $_ -cin $dirty })
    }
    $msg = @()
    # RULE kit-files
    if ($report.Count -gt 0) {
        $msg += '[kit] kit-files: your last command changed files in .claude/ or eval/. Stop and tell the user before continuing: name the command and show them this list. Do not undo it yourself; the undo is for the user to run.'
        $msg += Format-Undo $before $after $report
    }
    # RULE git-config
    if ($after.Cfg -ne $before.Cfg) {
        $msg += '[kit] git-config: your last command changed git aliases, includes or push settings. Stop and tell the user before continuing: name the command. Do not try to undo it yourself.'
    }
    if ($msg.Count) { [Console]::Error.WriteLine(($msg -join "`n")); exit 2 }
    exit 0
}
catch {
    if ($tag -eq 'guard-error') {
        [Console]::Error.WriteLine('[kit] guard-error: the kit-file check could not run, so this command is blocked (the kit blocks when it is unsure). Next: tell the user; check that git is on PATH, and see .claude/docs/install.md (Requirements). Do not retry or work around it.')
    } else {
        [Console]::Error.WriteLine('[kit] kit-check-error: the kit-file check could not compare after your last command. Tell the developer; do not retry the command.')
    }
    exit 2
}
