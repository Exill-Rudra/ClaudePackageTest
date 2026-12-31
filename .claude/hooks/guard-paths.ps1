# PreToolUse guard for Claude's file tools (Read, Grep, Glob, Edit, Write, MultiEdit, NotebookEdit).
# Reads the hook JSON from stdin. Exit 0 = no objection (the permission rules still apply).
# Exit 2 = blocked; the stderr line is shown to Claude.
# Fail closed: any unexpected error exits 2. Never prints file contents, values or full paths.
#
# Rule ([kit] tag)        line  what it blocks
#   network                75    K4g: WebFetch: other sites ASK; blocked if the URL could carry data, or nobody can be asked
#   secret-search          94    K4f: a Grep whose pattern looks for a password, key, token or connection string
#   config                 116   a config or secret file, by name or by a Grep glob or Glob pattern
#   eval-answers           190   evaluation answer keys and hidden tests
#   folder-search          194   a Grep or Glob over a folder (not a file) that holds a config or secret file
#                                (tracked, untracked or ignored) and has no code-only filter (tag: config); any Grep
#                                or Glob into eval/ (tag: eval-answers)
#   kit-files              204   an edit inside .claude/ or eval/
#   git-dir                208   an edit inside .git/ (config and hooks make git run programs)
#   released-script        212   an edit to a committed script in PhoenixRepository/Assets/DB/. v0.8: an uncommitted one ASKS, unless
#                                Claude created it in this session (then it is allowed); blocked when nobody can be asked
#   ef-generated           220   CompiledModel/: blocked; another generated EF Core file ASKS (v0.5, pending the team), blocked when nobody can be asked
#   protected-branch       234   any edit while on a protected branch or a detached HEAD (v0.6: except Write of a NEW docs/team/lessons/*.md)
# Each line number points at a "# RULE" marker below; tests/run-tests.ps1 checks that they match.
# After changing a rule run: pwsh -NoProfile -File .claude/hooks/tests/run-tests.ps1

$ErrorActionPreference = 'Stop'

function Stop-Call([string]$Rule, [string]$Message) {
    [Console]::Error.WriteLine("[kit] ${Rule}: $Message")
    exit 2
}

# Protected: main, Development, QA, Staging, Staging/*, Production, Production/* (any case). Detached HEAD too.
$ProtectedBranch = '^(main|development|qa|staging|staging/.+|production|production/.+)$'
$SecretName      = '^(appsettings.*\.json|app\.config|nuget\.config|settings\.designer\.cs)$|\.(pubxml|pubxml\.user|pfx|publishsettings)$'
$WriteTools      = @('Edit', 'Write', 'MultiEdit', 'NotebookEdit')
# K4f/K4g: WebFetch. The documentation sites in settings.json's allow list run; another site ASKS the developer (default,
# acceptEdits and plan mode). Blocked: a URL that could carry code out (very long, or a long encoded-looking part),
# and any other site when nobody can answer (auto mode, bypass, headless/SDK run).
$WebHosts        = @('learn.microsoft.com', 'docs.devexpress.com')
$AskModes        = @('default', 'acceptEdits', 'plan')
# K4f/K4h: a Grep pattern aimed at a secret VALUE is blocked; a bare field name (Password) asks (same as guard-commands.ps1).
$SecretValue     = '(?i)pass(?:word|wd)?(?:\\\w|[^\w=:]){0,10}[=:]|pwd(?:\\\w|[^\w=:]){0,10}[=:]|connection\s*string|connstr|api[_-]?key(?:\\\w|[^\w=:]){0,10}[=:]|private[_ -]?key|access[_-]?(?:key|token)|auth[_-]?token|client[_-]?secret|secret(?:\\\w|[^\w=:]){0,10}[=:]|bearer|networkcredential|sharedaccess|accountkey|begin.{0,20}private|user\s*id\s*=|(?<![a-z])uid\s*=|(?<![a-z])server\s*=|data\s+source\s*='
$SecretWord      = '(?i)passw|(?<![a-z])pwd(?![a-z])|secret|credential|api[_-]?key'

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
        foreach ($k in @('command', 'file_path', 'notebook_path', 'path', 'glob', 'type', 'pattern', 'url')) { $in[$k] = Get-Text $r @('tool_input', $k) }
        return [pscustomobject]@{ tool_name = (Get-Text $r 'tool_name'); cwd = (Get-Text $r 'cwd'); session_id = (Get-Text $r 'session_id')
                                  tool_use_id = (Get-Text $r 'tool_use_id'); permission_mode = (Get-Text $r 'permission_mode'); tool_input = [pscustomobject]$in }
    }
    $r = $raw | ConvertFrom-Json
    function Get-Str($v) { if ($v -is [string]) { return $v }; return $null }
    foreach ($k in @('command', 'file_path', 'notebook_path', 'path', 'glob', 'type', 'pattern', 'url')) { $v = $null; if ($r.tool_input) { $v = $r.tool_input.$k }; $in[$k] = Get-Str $v }
    return [pscustomobject]@{ tool_name = (Get-Str $r.tool_name); cwd = (Get-Str $r.cwd); session_id = (Get-Str $r.session_id)
                              tool_use_id = (Get-Str $r.tool_use_id); permission_mode = (Get-Str $r.permission_mode); tool_input = [pscustomobject]$in }
}

try {
    $evt  = Read-HookInput
    $tool = [string]$evt.tool_name
    $in   = $evt.tool_input
    $cwd  = [string]$evt.cwd
    $proj = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { $cwd }
    if (-not $proj) { throw 'no project directory' }
    if (-not $cwd)  { $cwd = $proj }

    # RULE network
    if ($tool -eq 'WebFetch') {
        $u = $null
        $url = [string]$in.url
        if (-not [Uri]::TryCreate($url, [UriKind]::Absolute, [ref]$u) -or $u.Scheme -notin @('https', 'http')) {
            Stop-Call 'network' 'only http and https pages can be fetched.'
        }
        if ($WebHosts -contains $u.Host.ToLowerInvariant()) { exit 0 }
        $longPart = @(($u.PathAndQuery + $u.Fragment) -split '[/?&=#.;,+]' | Where-Object { $_.Length -ge 64 }).Count -gt 0
        if ($url.Length -gt 300 -or $longPart) {
            Stop-Call 'network' 'this URL is long enough to carry code or data out, so it is blocked. Fetch the page without the extra text, or ask the developer to open it.'
        }
        if ($AskModes -ccontains [string]$evt.permission_mode -and [string]$env:CLAUDE_CODE_ENTRYPOINT -notmatch '^sdk') {
            $reason = '[kit] network: a page outside the documentation sites the kit allows. Check the full URL in this prompt carries no code or data before you allow it.'
            [Console]::Out.Write('{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"' + $reason + '"}}')
            exit 0
        }
        Stop-Call 'network' 'a page outside learn.microsoft.com and docs.devexpress.com, and in this mode nobody can be asked first, so it is blocked. Ask the developer to open it, or run the session in default mode.'
    }
    # RULE secret-search
    $secretAsk = $false; $efAsk = $false
    if ($tool -eq 'Grep' -and ([string]$in.pattern) -match $SecretValue) {
        Stop-Call 'secret-search' 'Claude does not search for password, key, token or connection-string VALUES: the matches would print them. Search for the class, method or setting name instead. If you find a secret in the code, tell the developer the file and line only, never the value.'
    }
    if ($tool -eq 'Grep' -and ([string]$in.pattern) -match $SecretWord) { $secretAsk = $true }   # asked at the end, if nothing blocks

    function ConvertTo-FullPath([string]$p) {
        $p = $p -replace '\\', '/'
        if (-not [System.IO.Path]::IsPathRooted($p)) { $p = [IO.Path]::Combine($cwd, $p) }   # not Join-Path: a cmdlet module load costs ~0.2 s
        return ([System.IO.Path]::GetFullPath($p) -replace '\\', '/')
    }
    $projFull = (ConvertTo-FullPath $proj).TrimEnd('/')

    # The paths this call touches.
    $paths = @()
    switch ($tool) {
        'NotebookEdit' { $paths += [string]$in.notebook_path }
        { $_ -in @('Grep', 'Glob') } { $paths += $(if ($in.path) { [string]$in.path } else { $cwd }) }
        default        { $paths += [string]$in.file_path }
    }

    # RULE config
    # Grep's glob and Glob's pattern can target a secret file by name.
    $filter = if ($tool -eq 'Grep') { [string]$in.glob } elseif ($tool -eq 'Glob') { [string]$in.pattern } else { '' }
    if ($filter) {
        $g = $filter -replace '[\*\?\{\}\[\]]', ''
        if ($g -match '(?i)appsettings|app\.config|nuget\.config|pubxml|pfx|publishsettings|settings\.designer') {
            Stop-Call 'config' 'config and secret files are not read by Claude. Ask the developer for the setting name you need.'
        }
    }

    # 16d: a Grep/Glob over a folder. Its filter is safe when no config or secret file could match it (Grep: glob, or a
    # type known to hold only code; Glob: its pattern). *, **, *.json, *.config and the like count as no filter.
    $Samples   = @('appsettings.json', 'appsettings.Production.json', 'App.config', 'Profile.pubxml', 'Profile.pubxml.user', 'cert.pfx', 'site.publishsettings', 'NuGet.config')
    $CodeTypes = @('cs', 'csharp', 'vb', 'fsharp', 'sql', 'md', 'markdown', 'txt', 'ps', 'powershell', 'js', 'ts', 'css', 'html', 'razor', 'cshtml', 'py', 'sh', 'bat', 'yaml', 'csproj', 'msbuild', 'xaml', 'resx')
    function Test-GlobSafe([string]$g) {
        $leaf = (($g -replace '\\', '/') -split '/')[-1]
        $alts = @($leaf); if ($leaf -match '^(.*)\{([^{}]*)\}(.*)$') { $alts = @($Matches[2] -split ',' | ForEach-Object { "$($Matches[1])$_$($Matches[3])" }) }
        foreach ($a in $alts) { foreach ($x in $Samples) { if ($x -like $a) { return $false } } }
        return $true
    }
    function Test-SafeFilter([string]$Tool, $In) {
        if ($Tool -eq 'Glob') { return ([bool]$In.pattern -and (Test-GlobSafe ([string]$In.pattern))) }
        if ($In.glob -and (Test-GlobSafe ([string]$In.glob))) { return $true }
        return ([bool]$In.type -and $CodeTypes -contains ([string]$In.type).ToLowerInvariant())
    }
    # Does the folder hold a config or secret file: tracked, untracked or git-ignored (git ls-files without
    # --exclude-standard lists ignored files too). Not a git folder, or git fails: treated as yes (fail closed).
    function Test-HasSecret([string]$Dir) {
        $spec = @('appsettings*.json', 'app.config', '*.pubxml', '*.pubxml.user', '*.pfx', '*.publishsettings', 'nuget.config') | ForEach-Object { ":(glob,icase)**/$_" }
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'   # 5.1: git's stderr would otherwise stop the script
        try { $o = @(& git -C $Dir ls-files --cached --others -- @spec 2>$null); $code = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
        if ($code -ne 0) { return $true }
        return ($o.Count -gt 0)
    }

    # v0.8: database scripts. True only when git clearly says the file was never committed (untracked, or newly added);
    # a committed file, two answers for one path, or a git error all count as committed (fail closed).
    function Test-Uncommitted([string]$RelPath) {
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'   # 5.1: git's stderr would otherwise stop the script
        try { $o = @(& git -C $projFull status --porcelain=v1 --ignored --untracked-files=all --no-renames -- ":(top,literal,icase)$RelPath" 2>$null); $code = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
        return ($code -eq 0 -and $o.Count -eq 1 -and [string]$o[0] -cmatch '^(\?\?|!!|A[ M]) ')
    }
    # The scripts Claude created in this session, kept beside the session snapshot (lib/snapshot.ps1), outside the repo.
    # The list only saves a question: a committed script is blocked whatever it says.
    $sid = [string]$evt.session_id -replace '[^\w-]', ''
    $createdFile = if ($sid) { [IO.Path]::Combine([IO.Path]::GetTempPath(), 'claude-kit-check', $sid, 'created-scripts.txt') } else { '' }
    function Get-CreatedScripts { if ($createdFile -and [IO.File]::Exists($createdFile)) { return [IO.File]::ReadAllLines($createdFile) } }
    $newScripts = @(); $scriptAsk = $false

    $isWrite = $WriteTools -contains $tool
    $branchChecked = $false
    $onProtected = $false

    foreach ($raw in $paths) {
        if (-not $raw) { throw 'no path in tool input' }
        $full = ConvertTo-FullPath $raw
        $name = [System.IO.Path]::GetFileName($full)

        if ($name -match "(?i)$SecretName") {
            Stop-Call 'config' 'config and secret files are not read or changed by Claude. Ask the developer for the setting name you need.'
        }

        $rel = $null
        if ($full.Equals($projFull, [StringComparison]::OrdinalIgnoreCase)) { $rel = '' }
        elseif ($full.StartsWith("$projFull/", [StringComparison]::OrdinalIgnoreCase)) {
            $rel = $full.Substring($projFull.Length + 1)
        }
        if ($null -eq $rel) {             # outside the project: the secret-name check, and a folder search must not reach secrets
            if ($tool -in @('Grep', 'Glob') -and [IO.Directory]::Exists($full) -and -not (Test-SafeFilter $tool $in) -and (Test-HasSecret $full)) {
                Stop-Call 'config' 'this folder holds config or secret files (or could not be checked) and the search has no file filter. Add a glob or type that excludes config files (glob ''*.cs'', type cs).'
            }
            continue
        }

        # RULE eval-answers
        if ($rel -match '(?i)^eval/(.+/)?answers(/|$)|^eval/tasks/(.+/)?hidden(/|$)') {
            Stop-Call 'eval-answers' 'evaluation answer keys and hidden tests are not available to Claude.'
        }
        # RULE folder-search
        if ($tool -in @('Grep', 'Glob') -and $rel -match '(?i)^eval(/|$)') { Stop-Call 'eval-answers' 'Grep and Glob do not search eval/: it holds evaluation answer keys and hidden tests.' }
        if ($tool -in @('Grep', 'Glob') -and [IO.Directory]::Exists($full)) {
            if (-not (Test-SafeFilter $tool $in) -and (Test-HasSecret $full)) {
                Stop-Call 'config' 'this folder holds config or secret files and the search has no file filter. Add a glob or type that excludes config files (glob ''*.cs'', type cs).'
            }
        }

        if (-not $isWrite) { continue }

        # RULE kit-files
        if ($rel -match '(?i)^(\.claude|eval)(/|$)') {
            Stop-Call 'kit-files' '.claude/ and eval/ change only through a reviewed pull request. Put the proposed change in your reply.'
        }
        # RULE git-dir
        if ($rel -match '(?i)(^|/)\.git(/|$)') {
            Stop-Call 'git-dir' 'files inside .git/ (config, hooks) make git run programs, so Claude does not edit them. Say what should change; the developer does it.'
        }
        # RULE released-script
        if ($rel -match '(?i)^PhoenixRepository/Assets/DB/') {
            if (-not [IO.File]::Exists($full)) { if ($tool -eq 'Write') { $newScripts += $rel } }   # remembered at the end, if nothing blocks
            elseif (-not (Test-Uncommitted $rel)) {
                Stop-Call 'released-script' 'released scripts are never edited. Write the change as a NEW script file instead (upgrade-script skill).'
            }
            elseif (@(Get-CreatedScripts) -notcontains $rel) { $scriptAsk = $true }
        }
        # RULE ef-generated
        if ($rel -match '(?i)^Phoenix\.EFCore[^/]*/CompiledModel/') {   # never hand-edited: a wrong line can build and still fail at runtime
            Stop-Call 'ef-generated' 'the compiled model is never hand-edited: it is large, generated and loaded when the app runs, so a wrong line can build and still fail. Edit the entity and context only, and tell the developer to regenerate the compiled model before running.'
        }
        if ($rel -match '(?i)^Phoenix\.EFCore[^/]*/' -and [IO.File]::Exists($full)) {
            $top = [Collections.Generic.List[string]]::new()
            $rd = [IO.StreamReader]::new($full, $true)
            try { while ($top.Count -lt 15) { $l = $rd.ReadLine(); if ($null -eq $l) { break }; $top.Add($l) } } finally { $rd.Dispose() }
            $head = $top -join "`n"
            if ($head -match '<auto-generated') {
                $efAsk = $true   # v0.5: ASKS at the end (after the branch check); blocked when nobody can be asked
            }
        }

        # RULE protected-branch
        if (-not $branchChecked) {
            $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'   # 5.1: git's stderr would otherwise stop the script
            try { $branch = & git -C $projFull symbolic-ref --short -q HEAD 2>$null; $code = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
            if ($code -eq 1) { $branch = '' }              # detached HEAD: treated as protected
            elseif ($code -ne 0) { throw 'git failed' }
            $onProtected = ($branch -eq '') -or ([string]$branch -match "(?i)$ProtectedBranch")
            $branchChecked = $true
        }
        # v0.6: a NEW lesson file from kit-update (docs/team/lessons/<name>.md) may be written on any branch, so a correction
        # made on Staging/... is not lost. It stays an untracked file (commits are blocked there); edits still need a feature branch.
        $newLesson = ($tool -eq 'Write') -and ($rel -match '(?i)^docs/team/lessons/[^/]+\.md$') -and -not [IO.File]::Exists($full)
        if ($onProtected -and -not $newLesson) {
            Stop-Call 'protected-branch' 'this branch is protected. Create a feature branch first: git switch -c <name>'
        }
    }
    if ($scriptAsk) {
        $msg = 'an uncommitted database script that Claude did not create in this session, so it may be the work of someone else. Allow it only if it is yours and should change; otherwise the change goes in a new script.'
        if ($AskModes -ccontains [string]$evt.permission_mode -and [string]$env:CLAUDE_CODE_ENTRYPOINT -notmatch '^sdk') {
            [Console]::Out.Write('{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"[kit] released-script: ' + $msg + '"}}')
            exit 0
        }
        Stop-Call 'released-script' "$msg In this mode nobody can be asked first, so it is blocked: write the change as a NEW script file."
    }
    if ($efAsk) {
        $msg = 'a generated EF Core file. Allow it only to add or change a property exactly as the scaffold writes it, for a column the new upgrade script adds; the developer regenerates the model after running the script to confirm.'
        if ($AskModes -ccontains [string]$evt.permission_mode -and [string]$env:CLAUDE_CODE_ENTRYPOINT -notmatch '^sdk') {
            [Console]::Out.Write('{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"[kit] ef-generated: ' + $msg + '"}}')
            exit 0
        }
        Stop-Call 'ef-generated' "$msg In this mode nobody can be asked first, so every such edit is blocked and retrying will not help: give the exact property lines in your reply, then finish the rest."
    }
    if ($secretAsk) {
        $msg = 'this search looks for password or secret fields, and a match can show a secret value. Allow it if you need those lines; Claude must never repeat a value it sees.'
        if ($AskModes -ccontains [string]$evt.permission_mode -and [string]$env:CLAUDE_CODE_ENTRYPOINT -notmatch '^sdk') {
            [Console]::Out.Write('{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"[kit] secret-search: ' + $msg + '"}}')
            exit 0
        }
        Stop-Call 'secret-search' "$msg In this mode nobody can be asked first, so it is blocked."
    }
    if ($newScripts.Count -and $createdFile) {
        try {
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($createdFile))
            [IO.File]::AppendAllLines($createdFile, [string[]]$newScripts)
        } catch { }                                                          # not remembered: a later edit asks
    }
    exit 0
}
catch {
    [Console]::Error.WriteLine('[kit] guard-error: the path guard could not check this call, so it is blocked (the kit blocks when it is unsure). Next: tell the user; check that git is on PATH, and see .claude/docs/install.md (Requirements). Do not retry or work around it.')
    exit 2
}
