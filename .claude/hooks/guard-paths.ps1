#requires -Version 7.0
# PreToolUse guard for Claude's file tools (Read, Grep, Edit, Write, MultiEdit, NotebookEdit).
# Reads the hook JSON from stdin. Exit 0 = no objection (the permission rules still apply).
# Exit 2 = blocked; the stderr line is shown to Claude.
# Fail closed: any unexpected error exits 2. Never prints file contents, values or full paths.
#
# Rule ([kit] tag)        line  what it blocks
#   config                 65    a config or secret file, by name or by a Grep glob
#   eval-answers           94    evaluation answer keys and hidden tests
#   kit-files              101   an edit inside .claude/ or eval/
#   released-script        105   an edit to an existing script in PhoenixRepository/Assets/DB/
#   ef-generated           109   an edit to a generated EF Core file
#   protected-branch       117  any edit while on a protected branch or a detached HEAD
# Each line number points at a "# RULE" marker below; tests/run-tests.ps1 checks that they match.
# After changing a rule run: pwsh -NoProfile -File .claude/hooks/tests/run-tests.ps1

$ErrorActionPreference = 'Stop'

function Stop-Call([string]$Rule, [string]$Message) {
    [Console]::Error.WriteLine("[kit] ${Rule}: $Message")
    exit 2
}

# Protected: main, Development, QA, Staging, Staging/*, Production, Production/* (any case). Detached HEAD too.
$ProtectedBranch = '^(main|development|qa|staging|staging/.+|production|production/.+)$'
$SecretName      = '^(appsettings.*\.json|app\.config)$|\.(pubxml|pubxml\.user|pfx|publishsettings)$'
$WriteTools      = @('Edit', 'Write', 'MultiEdit', 'NotebookEdit')

# Hook input with System.Text.Json (loads about 150 ms faster than ConvertFrom-Json). Only string fields are read.
function Read-HookInput {
    $r = [System.Text.Json.JsonDocument]::Parse([Console]::In.ReadToEnd()).RootElement
    function Get-Text($El, [string[]]$Path) {
        foreach ($p in $Path) { $v = [System.Text.Json.JsonElement]::new(); if ($El.ValueKind -ne 'Object' -or -not $El.TryGetProperty($p, [ref]$v)) { return $null }; $El = $v }
        if ($El.ValueKind -eq 'String') { return $El.GetString() }; return $null
    }
    $in = [ordered]@{}; foreach ($k in @('command', 'file_path', 'notebook_path', 'path', 'glob')) { $in[$k] = Get-Text $r @('tool_input', $k) }
    return [pscustomobject]@{ tool_name = (Get-Text $r 'tool_name'); cwd = (Get-Text $r 'cwd'); session_id = (Get-Text $r 'session_id')
                              tool_use_id = (Get-Text $r 'tool_use_id'); tool_input = [pscustomobject]$in }
}

try {
    $evt  = Read-HookInput
    $tool = [string]$evt.tool_name
    $in   = $evt.tool_input
    $cwd  = [string]$evt.cwd
    $proj = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { $cwd }
    if (-not $proj) { throw 'no project directory' }
    if (-not $cwd)  { $cwd = $proj }

    function ConvertTo-FullPath([string]$p) {
        $p = $p -replace '\\', '/'
        if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $cwd $p }
        return ([System.IO.Path]::GetFullPath($p) -replace '\\', '/')
    }
    $projFull = (ConvertTo-FullPath $proj).TrimEnd('/')

    # The paths this call touches.
    $paths = @()
    switch ($tool) {
        'NotebookEdit' { $paths += [string]$in.notebook_path }
        'Grep'         { $paths += $(if ($in.path) { [string]$in.path } else { $cwd }) }
        default        { $paths += [string]$in.file_path }
    }

    # RULE config
    # Grep's glob/type filters can target a secret file by name.
    if ($tool -eq 'Grep' -and $in.glob) {
        $g = ([string]$in.glob) -replace '[\*\?\{\}\[\]]', ''
        if ($g -match '(?i)appsettings|app\.config|pubxml|pfx|publishsettings') {
            Stop-Call 'config' 'config and secret files are not read by Claude. Ask the developer for the setting name you need.'
        }
    }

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
        if ($null -eq $rel) { continue }   # outside the project: only the secret-name check applies

        # RULE eval-answers
        if ($rel -match '(?i)^eval/(.+/)?answers(/|$)|^eval/tasks/(.+/)?hidden(/|$)') {
            Stop-Call 'eval-answers' 'evaluation answer keys and hidden tests are not available to Claude.'
        }

        if (-not $isWrite) { continue }

        # RULE kit-files
        if ($rel -match '(?i)^(\.claude|eval)(/|$)') {
            Stop-Call 'kit-files' '.claude/ and eval/ change only through a reviewed pull request. Put the proposed change in your reply.'
        }
        # RULE released-script
        if ($rel -match '(?i)^PhoenixRepository/Assets/DB/' -and (Test-Path -LiteralPath $full -PathType Leaf)) {
            Stop-Call 'released-script' 'released scripts are never edited. Draft a new script in your reply for the developer.'
        }
        # RULE ef-generated
        if ($rel -match '(?i)^Phoenix\.EFCore[^/]*/' -and (Test-Path -LiteralPath $full -PathType Leaf)) {
            $head = Get-Content -LiteralPath $full -TotalCount 15 -ErrorAction Stop | Out-String
            if ($head -match '<auto-generated') {
                Stop-Call 'ef-generated' 'generated EF Core files are regenerated by a developer, not hand-edited. Put hand-written code in a separate partial-class file.'
            }
        }

        # RULE protected-branch
        if (-not $branchChecked) {
            $branch = & git -C $projFull symbolic-ref --short -q HEAD 2>$null
            $code = $LASTEXITCODE
            if ($code -eq 1) { $branch = '' }              # detached HEAD: treated as protected
            elseif ($code -ne 0) { throw 'git failed' }
            $onProtected = ($branch -eq '') -or ([string]$branch -match "(?i)$ProtectedBranch")
            $branchChecked = $true
        }
        if ($onProtected) {
            Stop-Call 'protected-branch' 'this branch is protected. Create a feature branch first: git switch -c <name>'
        }
    }
    exit 0
}
catch {
    [Console]::Error.WriteLine('[kit] guard-error: the path guard could not check this call, so it is blocked. See .claude/docs/install.md (PowerShell 7 and git are required).')
    exit 2
}
