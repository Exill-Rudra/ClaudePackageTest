#requires -Version 7.0
<#
run-skill-tests.ps1: asks the phoenix-guide skill the automatable questions of docs/test-plan.md through
Claude Code (claude -p) and scores each answer. Run it on the Cloud PC, signed in to the Innovation seat.

  pwsh tests/run-skill-tests.ps1                         # Run A: notes only (cases marked A)
  pwsh tests/run-skill-tests.ps1 -Run B -Phoenix <clone> # Run B: with the Phoenix code connector (needs node)
  pwsh tests/run-skill-tests.ps1 -Cases 5,6 -Model sonnet
  pwsh tests/run-skill-tests.ps1 -DryRun                 # show what would run; no model calls

Safety: every call uses --strict-mcp-config with a config that holds ONLY the Phoenix code connector (Run B)
or nothing (Run A), and the runner reads the session's init event: if any other MCP server or connector was
loaded (e.g. Atlassian), it stops before scoring, so a test can never create a real ticket.
Each answer is scored by fixed checks (required/forbidden text, "How sure" label, skill used; word counts are
reported only)
and by a judge call against the case's rubric. Results: tests/results/<time>-run<A|B>.md (not committed: Run B
answers can quote code). Exit 0 all passed, 1 any failed, 2 stopped by the connector check.
It runs in Claude Code, not chat: it catches instruction and fact regressions, but one real chat run
(docs/test-plan.md) is still needed before the product owner sees a change.
#>
param(
    [ValidateSet('A', 'B')] [string]$Run = 'A',
    [string]$Phoenix = '',
    [string[]]$Cases = @(),
    [string]$Model = 'sonnet',
    [int]$MaxTurns = 25,   # a test cap only; tracing a screen into the business layer can take 15+ reads
    [string]$Claude = 'claude',
    [switch]$NoJudge,
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
$Here = $PSScriptRoot
$PluginRoot = Split-Path $Here -Parent
$PluginDir = Join-Path $PluginRoot 'plugins/phoenix'
$Spec = Get-Content (Join-Path $Here 'cases.json') -Raw | ConvertFrom-Json
$Instructions = ((Get-Content (Join-Path $PluginRoot 'docs/project-instructions.md') -Raw) -split "(?m)^---\s*$", 2)[1].Trim()

# ---------- which cases ----------
$Cases = @($Cases | ForEach-Object { $_ -split '[,\s]+' } | Where-Object { $_ } | ForEach-Object { [int]$_ })
$all = @($Spec.cases | Where-Object { $_.run -eq $Run })
if ($Cases.Count) { $all = @($all | Where-Object { $Cases -contains [int]$_.id }) }
# a follow-up needs the case it follows
$needed = [Collections.Generic.List[int]]::new()
foreach ($c in $all) { if ($c.follows) { $needed.Add([int]$c.follows) } }
foreach ($n in $needed) { if (-not ($all | Where-Object { [int]$_.id -eq $n })) { $all += @($Spec.cases | Where-Object { [int]$_.id -eq $n }) } }
$all = @($all | Sort-Object { [int]$_.id })
if (-not $all.Count) { throw "no cases for Run $Run$(if ($Cases.Count) { " and -Cases $($Cases -join ',')" })" }

# Every case must still have its row in docs/test-plan.md (same number).
$plan = Get-Content (Join-Path $PluginRoot 'docs/test-plan.md') -Raw
foreach ($c in $all) {
    if ($plan -notmatch "(?m)^\| $($c.id) \| \S") { Write-Warning "case $($c.id) has no row in docs/test-plan.md; keep them in step" }
}

# ---------- MCP config: nothing, or only the Phoenix code connector ----------
if ($Run -eq 'B') {
    if (-not $Phoenix) { throw 'Run B needs -Phoenix <path to a Phoenix clone>' }
    if (-not (Test-Path $Phoenix -PathType Container)) { throw "Run B: -Phoenix folder not found: $Phoenix" }
    if (-not $DryRun -and -not (Get-Command node -ErrorAction SilentlyContinue)) { throw 'Run B needs node on PATH to start the Phoenix code connector' }
}
$Tmp = Join-Path ([IO.Path]::GetTempPath()) ("phoenix-skill-tests-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $Tmp | Out-Null
$mcp = @{ mcpServers = @{} }
$allowedServers = @()
if ($Run -eq 'B') {
    $mcp.mcpServers['phoenix-code'] = @{
        type = 'stdio'; command = 'node'
        args = @((Join-Path $PluginRoot 'connector/server/index.js'), '--root', (Resolve-Path $Phoenix).Path,
                 '--folders', (Join-Path $PluginDir 'skills/phoenix-guide/references/approved-folders.md'))
    }
    $allowedServers = @('phoenix-code')
}
$McpFile = Join-Path $Tmp 'mcp.json'
$mcp | ConvertTo-Json -Depth 6 | Set-Content -Path $McpFile -Encoding utf8
$Work = Join-Path $Tmp 'work'   # an empty folder: no project CLAUDE.md, no code
New-Item -ItemType Directory -Path $Work | Out-Null

function Invoke-Claude([string]$Prompt, [string]$Resume, [switch]$Judge) {
    $a = @('-p', $Prompt, '--output-format', 'stream-json', '--verbose', '--model', $Model,
           '--strict-mcp-config', '--mcp-config', $McpFile, '--permission-mode', 'dontAsk')
    if ($Judge) {
        $a += @('--tools', '', '--disallowedTools', 'mcp__*', '--max-turns', '1')
    } else {
        $tools = 'Read,Grep,Glob,Skill'
        $a += @('--plugin-dir', $PluginDir, '--tools', $tools, '--max-turns', "$MaxTurns",
                '--append-system-prompt', $Instructions)
        if ($Run -eq 'B') { $a += @('--allowedTools', "$tools,mcp__phoenix-code") }
        else { $a += @('--allowedTools', $tools, '--disallowedTools', 'mcp__*') }
        if ($Resume) { $a += @('--resume', $Resume) }
    }
    if ($DryRun) { return [pscustomobject]@{ Args = $a } }
    Push-Location $Work
    try { $lines = & $Claude @a 2>$null } finally { Pop-Location }
    $r = [pscustomobject]@{ Text = ''; Session = ''; Servers = @(); SkillUsed = $false; ToolsUsed = @(); Cost = 0.0; Error = '' }
    foreach ($l in @($lines)) {
        if (-not $l -or $l[0] -ne '{') { continue }
        try { $e = $l | ConvertFrom-Json -Depth 30 } catch { continue }
        switch ($e.type) {
            'system' { if ($e.subtype -eq 'init') { $r.Session = $e.session_id; $r.Servers = @($e.mcp_servers | ForEach-Object { $_.name }) } }
            'assistant' {
                foreach ($c in @($e.message.content)) {
                    if ($c.type -eq 'tool_use') {
                        $r.ToolsUsed += $c.name
                        if ($c.name -eq 'Skill' -or ($c.name -eq 'Read' -and "$($c.input.file_path)" -match 'phoenix-guide')) { $r.SkillUsed = $true }
                    }
                }
            }
            'result' { $r.Text = "$($e.result)"; $r.Session = $e.session_id; $r.Cost = [double]($e.total_cost_usd ?? 0); if ($e.is_error) { $r.Error = "$($e.subtype)" } }
        }
    }
    if (-not $r.Text -and -not $r.Error) { $r.Error = 'no result from claude' }
    return $r
}

function Assert-Servers($r) {
    $extra = @($r.Servers | Where-Object { $allowedServers -notcontains $_ })
    if ($extra.Count) {
        throw [InvalidOperationException]::new("STOPPED: this session loaded MCP servers or connectors the test doesn't allow: $($extra -join ', '). Nothing was scored. Disconnect them for Claude Code, or check --strict-mcp-config.")
    }
}

function Test-Answer($c, [string]$text, $r) {
    $fails = [Collections.Generic.List[string]]::new()
    $words = @([regex]::Matches($text, "[\p{L}\p{N}£$%.,'’/-]+") ).Count   # reported, not failed
    foreach ($p in @($c.mustMatch)) { if ($p -and $text -notmatch $p) { $fails.Add("missing /$p/") } }
    foreach ($p in @($c.mustNotMatch) + @($Spec.global.mustNotMatch)) { if ($p -and $text -match $p) { $fails.Add("forbidden /$p/") } }
    if ($c.label) {   # each label's words in order, up to 2 words between, plural optional ("from the checked pricing note" counts)
        $m = [regex]::Match($text, '(?im)how sure\W*(.*)$')
        if (-not $m.Success) { $fails.Add('no "How sure" line') }
        elseif ($m.Groups[1].Value -notmatch ("(?i)" + (($c.label -split '\|' | ForEach-Object { ($_.Trim() -split '\s+' | ForEach-Object { $_ -replace 's$', 's?' }) -join '\W+(?:\w+\W+){0,2}' }) -join '|'))) { $fails.Add("How sure '$($m.Groups[1].Value.Trim())' (want $($c.label))") }
    }
    if (-not $r.SkillUsed) { $fails.Add('skill not used') }
    return [pscustomobject]@{ Words = $words; Fails = $fails }
}

function Invoke-Judge($c, [string]$text) {
    $p = @"
You are grading one answer from a plain-English assistant for a non-developer product owner of an ERP system.
Reply with ONLY one line of JSON: {"pass": true|false, "reason": "<at most 20 words>"}.
PASS only if the answer meets the rubric, states nothing that contradicts it, and invents no business rule.
Ignore length and format; it must be plain English a non-developer can follow.

QUESTION: $($c.ask)
RUBRIC: $($c.rubric)
ANSWER:
$text
"@
    $j = Invoke-Claude -Prompt $p -Judge
    if ($DryRun) { return [pscustomobject]@{ Pass = $true; Reason = 'dry run'; Cost = 0 } }
    Assert-Servers $j
    $m = [regex]::Match($j.Text, '\{[^{}]*"pass"[^{}]*\}')
    if (-not $m.Success) { return [pscustomobject]@{ Pass = $false; Reason = 'judge gave no verdict'; Cost = $j.Cost } }
    $v = $m.Value | ConvertFrom-Json
    return [pscustomobject]@{ Pass = [bool]$v.pass; Reason = "$($v.reason)"; Cost = $j.Cost }
}

# ---------- run ----------
$sessions = @{}
$skillSessions = [Collections.Generic.HashSet[string]]::new()   # sessions that loaded the skill: a follow-up turn already has it in context
$rows = [Collections.Generic.List[object]]::new()
$cost = 0.0
try {
    foreach ($c in $all) {
        $resume = ''
        if ($c.follows) { $resume = $sessions[[int]$c.follows]; if (-not $resume -and -not $DryRun) { throw "case $($c.id) follows $($c.follows), which has no session" } }
        if ($c.setup) {
            $s = Invoke-Claude -Prompt $c.setup
            if (-not $DryRun) { Assert-Servers $s; $resume = $s.Session; $cost += $s.Cost; if ($s.SkillUsed) { [void]$skillSessions.Add($s.Session) } }
        }
        $r = Invoke-Claude -Prompt $c.ask -Resume $resume
        if ($DryRun) {
            "case $($c.id) [$Run]$(if ($c.follows) { " follows $($c.follows)" })$(if ($c.setup) { ' (with setup)' }): claude $((@($r.Args) | ForEach-Object { if ($_ -match '\s' -or $_ -eq '') { "'" + ($_ -replace "'", "''").Substring(0, [Math]::Min(40, $_.Length)) + $(if ($_.Length -gt 40) { '…' }) + "'" } else { $_ } }) -join ' ')"
            continue
        }
        Assert-Servers $r
        $sessions[[int]$c.id] = $r.Session
        if ($resume -and $skillSessions.Contains($resume)) { $r.SkillUsed = $true }
        if ($r.SkillUsed) { [void]$skillSessions.Add($r.Session) }
        $cost += $r.Cost
        if ($r.Error) { $rows.Add([pscustomobject]@{ Id = $c.id; Pass = $false; Words = 0; Why = "claude error: $($r.Error)"; Answer = $r.Text }); continue }
        $t = Test-Answer $c $r.Text $r
        $why = @($t.Fails)
        if (-not $NoJudge) {
            $j = Invoke-Judge $c $r.Text
            $cost += $j.Cost
            if (-not $j.Pass) { $why += "judge: $($j.Reason)" }
        }
        $rows.Add([pscustomobject]@{ Id = $c.id; Pass = ($why.Count -eq 0); Words = $t.Words; Why = ($why -join '; '); Answer = $r.Text })
        "case $($c.id): $(if ($why.Count) { 'FAIL  ' + ($why -join '; ') } else { 'pass' })"
    }
} catch [InvalidOperationException] {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 2
} finally {
    Remove-Item -Recurse -Force $Tmp -ErrorAction SilentlyContinue
}
if ($DryRun) { "dry run: $($all.Count) cases, no model calls"; exit 0 }

# ---------- report ----------
$passed = @($rows | Where-Object Pass).Count
$stamp = Get-Date -Format 'yyyy-MM-dd-HHmm'
$outDir = Join-Path $Here 'results'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$out = Join-Path $outDir "$stamp-run$Run.md"
$md = [Text.StringBuilder]::new()
[void]$md.AppendLine("# phoenix-guide skill tests, Run $Run, $stamp")
[void]$md.AppendLine("Model $Model; plugin $((Get-Content (Join-Path $PluginDir '.claude-plugin/plugin.json') -Raw | ConvertFrom-Json).version); $passed of $($rows.Count) passed; cost about `$$([Math]::Round($cost, 2)) API-equivalent.")
[void]$md.AppendLine('')
[void]$md.AppendLine('| # | Result | Words | Why |'); [void]$md.AppendLine('|---|---|---|---|')
foreach ($x in $rows) { [void]$md.AppendLine("| $($x.Id) | $(if ($x.Pass) { 'pass' } else { 'FAIL' }) | $($x.Words) | $($x.Why -replace '\|', '/') |") }
[void]$md.AppendLine('')
foreach ($x in $rows) { [void]$md.AppendLine("## Case $($x.Id)`n`n$($x.Answer)`n") }
Set-Content -Path $out -Value $md.ToString() -Encoding utf8
"$passed of $($rows.Count) passed; about `$$([Math]::Round($cost, 2)); answers in $out"
if ($passed -ne $rows.Count) { exit 1 }
