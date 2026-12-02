#!/snap/bin/pwsh
<#
.SYNOPSIS
  Evaluation A runner: plain Claude Code vs the kit, on identical redacted snapshots.

.DESCRIPTION
  Phases (each optional, run in this order):
    -Build      Build both snapshots under ~/phoenix-eval/<Date>/{a,b}/Phoenix-ERP and verify them.
                Which letter is which arm is random, recorded only in snapshot.json and the private blind map.
    -Relocate   One-off: move snapshots built under the old {plain,kit} folders to {a,b}/Phoenix-ERP (mv, no
                rebuild), then re-check both.
    -Recheck    Re-run the snapshot checks on both arms and update snapshot.json.
    -Questions  Pre-flight (plain arm must answer NONE), then run the listed questions.
    -BlindPack  Build the blind grading pack for run 1 (X/Y sheets + private map).
  See eval/README.md for the full procedure, the exact flags and the validity rules.

.EXAMPLE
  pwsh eval/run-eval.ps1 -Date 2026-11-26 -Build
  pwsh eval/run-eval.ps1 -Date 2026-11-26 -Label dryrun -Questions A01 -Runs 1 -BlindPack
  pwsh eval/run-eval.ps1 -Date 2026-11-26 -Label full -Questions all -Runs 1,2 -BlindPack
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Date,
    [switch] $Build,
    [switch] $Relocate,
    [switch] $Recheck,
    [string[]] $Questions = @(),
    [int[]] $Runs = @(1),
    [string] $Label = 'run',
    [switch] $BlindPack,
    [string] $SourceClone = '/mnt/c/Users/Rudra01/Documents/PhoenixERP/Phoenix-ERP',
    [string] $SourceBranch = 'Staging/V9.0.0.1',
    [string] $SourceCommit = '5b26475',
    [string] $PrivateDir = '/mnt/c/Users/Rudra01/Documents/PhoenixERP/delivery/06-eval-private',
    [string] $CredentialSource = $(if ($env:EVAL_CRED_SOURCE) { $env:EVAL_CRED_SOURCE } else { "$HOME/.claude-third/.credentials.json" }),
    [string] $ClaudeBin = "$HOME/.local/bin/claude"
)

Set-StrictMode -Version 1.0   # stream-json messages carry optional fields
$ErrorActionPreference = 'Stop'
$env:PATH = "$HOME/.local/bin:$HOME/.dotnet:/snap/bin:$env:PATH"   # independent of the calling shell's PATH
if (-not $env:DOTNET_ROOT -and (Test-Path "$HOME/.dotnet")) { $env:DOTNET_ROOT = "$HOME/.dotnet" }
$env:PYTHONDONTWRITEBYTECODE = '1'   # no __pycache__ next to the rules (also inside filter-repo)

# ---------------------------------------------------------------- fixed run conditions (same for both arms)
$Model        = 'claude-opus-5-5'     # full model id, pinned
$MaxTurns     = 40                    # pricing-list check used 13 turns; git-history/SQL questions need ~25; 40 caps runaways
$TimeoutSec   = 900                   # 40 turns x ~20 s each ~ 13 min; 15 min hard stop per call
$PermissionMode = 'default'
$AllowedTools = @('Read', 'Grep', 'Glob',
    'Bash(git log:*)', 'Bash(git show:*)', 'Bash(git blame:*)', 'Bash(git grep:*)', 'Bash(git diff:*)',
    'Bash(iconv:*)', 'Bash(grep:*)', 'Bash(rg:*)', 'Bash(ls:*)', 'Bash(wc:*)')
$DisallowedTools = @('WebFetch', 'WebSearch', 'Edit', 'Write', 'NotebookEdit')
$HandbookDeltaMin = 1500              # kit first-call input tokens must exceed plain by at least this (handbook ~1,894)
$PreflightPrompt = 'Answer in exactly two lines and nothing else. Line 1: "PROJECT: " then the first line of any CLAUDE.md or project instructions you were given, or NONE. Line 2: "ORG: " then only the first line of any organization-level instructions you were given, or NONE.'
$OrgFirstLineMax = 30                 # decision 29: record only the start of the org instructions' first line
$RemovedGlobs = @('*appsettings*.json', '*App.config', '*.pubxml', '*.pfx', '*.publishsettings', '*.Designer.cs')
$RemovedPathRegexPy = '(?i)(^|/)(appsettings[^/]*\.json|app\.config|[^/]*\.pubxml|[^/]*\.pfx|[^/]*\.publishsettings|[^/]*\.designer\.cs)$'
$RemovedRegex = $RemovedPathRegexPy   # same pattern for filter-repo (Python) and the checks (.NET)

# ---------------------------------------------------------------- paths
$EvalDir    = $PSScriptRoot
$KitRoot    = Split-Path $EvalDir -Parent
$KitClaude  = Join-Path $KitRoot '.claude'
$RulesPy    = Join-Path $EvalDir 'snapshot/secret_rules.py'
$QFile      = Join-Path $EvalDir 'knowledge/questions.yaml'
$Base       = Join-Path $HOME "phoenix-eval/$Date"
$SnapInfo   = Join-Path $Base 'snapshot.json'
# Arm folders are neutral (a/b, same repo name), so no path the model sees names its arm. The letter for each
# arm is drawn at random once and then read back from snapshot.json.
$RepoName   = 'Phoenix-ERP'
$ArmDirs    = $null
if (Test-Path $SnapInfo) {
    $s0 = Get-Content $SnapInfo -Raw | ConvertFrom-Json
    if ($s0.PSObject.Properties['arm_dirs']) { $ArmDirs = [ordered]@{ plain = $s0.arm_dirs.plain; kit = $s0.arm_dirs.kit } }
}
if (-not $ArmDirs) {
    $ArmDirs = if ([System.Security.Cryptography.RandomNumberGenerator]::GetInt32(2) -eq 1) { [ordered]@{ plain = 'b'; kit = 'a' } } else { [ordered]@{ plain = 'a'; kit = 'b' } }
}
$Arms       = [ordered]@{ plain = (Join-Path $Base "$($ArmDirs.plain)/$RepoName"); kit = (Join-Path $Base "$($ArmDirs.kit)/$RepoName") }
$RawDir     = Join-Path $Base 'raw'
$CfgRoot    = Join-Path $Base 'cfg'
$ResultsDir = Join-Path $EvalDir "results/$Date/$Label"
$RedactionsMd = Join-Path $PrivateDir 'A-snapshot-redactions.md'
$BlindMapMd   = Join-Path $PrivateDir 'A-blind-map.md'

function Say([string]$m) { Write-Host "[$(Get-Date -Format HH:mm:ss)] $m" }
function Assert-Memory([string]$Step, [int]$MinMB = 1500) {
    # Stop cleanly before the host runs short (a low-memory kill leaves half-built snapshots).
    $avail = [int]((Get-Content /proc/meminfo | Where-Object { $_ -like 'MemAvailable:*' }) -replace '\D', '') / 1024
    if ($avail -lt $MinMB) { Fail "memory low before '$Step': $([int]$avail) MB available (< $MinMB MB)" }
}
function Fail([string]$m) { throw "EVAL STOPPED: $m" }

function Invoke-Git {
    # Simple function (no param block) so tokens like --format=... pass through untouched.
    $repo = $args[0]; $rest = @($args | Select-Object -Skip 1)
    $out = & git -C $repo @rest 2>&1
    if ($LASTEXITCODE -ne 0) { Fail "git $($rest -join ' ') failed in $repo" }
    return $out
}

function Test-Prereqs([switch]$ForBuild) {
    foreach ($t in @('git', 'python3')) { if (-not (Get-Command $t -ErrorAction SilentlyContinue)) { Fail "$t not found" } }
    if (-not (Test-Path $ClaudeBin)) { Fail "claude not found at $ClaudeBin" }
    if ($ForBuild) {
        & git filter-repo --version *> $null; if ($LASTEXITCODE -ne 0) { Fail 'git filter-repo missing (sudo apt-get install -y git-filter-repo)' }
        if (-not (Get-Command gitleaks -ErrorAction SilentlyContinue)) { Fail 'gitleaks missing (sudo apt-get install -y gitleaks)' }
        if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { Fail 'dotnet missing (needed for the build check)' }
    }
}

# ---------------------------------------------------------------- secret scans (counts only on screen)
function Invoke-SecretScan([string]$Mode, [string]$Target, [string]$ReportTo) {
    $a = @('-I', '-B', $RulesPy, $Mode, $Target)
    if ($ReportTo) { $a += @('--private-report', $ReportTo) }
    $line = & python3 @a
    $code = $LASTEXITCODE
    if ($code -notin 0, 3) { Fail "secret scan $Mode failed" }
    if ($line -match 'hits=(\d+) files=(\d+)') { return [pscustomobject]@{ Hits = [int]$Matches[1]; Files = [int]$Matches[2]; Detail = "$line" } }
    Fail "secret scan ${Mode}: unexpected output"
}

function Invoke-Gitleaks([string]$Repo, [switch]$NoGit, [string]$Tag) {
    # gitleaks 8.16: `detect` scans git history; `detect --no-git` scans the directory.
    # Run without --redact so the two verified non-secret shapes can be matched exactly; the temp report
    # (outside every repo) is deleted at once and nothing from it is printed. Only counts are kept.
    $tmp = Join-Path $Base "gitleaks-$Tag.json"
    $a = @('detect', '--source', $Repo, '--no-banner', '--exit-code', '0', '--report-format', 'json', '--report-path', $tmp)
    if ($NoGit) { $a += '--no-git' }
    try {
        & gitleaks @a *> $null
        if ($LASTEXITCODE -ne 0) { Fail "gitleaks $Tag failed" }
        $all = @(Get-Content $tmp -Raw | ConvertFrom-Json)
    }
    finally { if (Test-Path $tmp) { Remove-Item $tmp -Force } }
    # Verified false positives (26 Nov): public .NET assembly identity tokens, and C# assignments of an
    # identifier (code, not a literal) to PrimaryKey.
    # gitleaks' Match starts mid-identifier ("KeyToken=…", "Key = …"), so the patterns match that form.
    $fp = @('(?i)^(Public)?KeyToken\s*=\s*"?[0-9a-f]{16}["; ]?$', '^(Primary)?Key\s*=\s*[A-Za-z_][A-Za-z0-9_.]*\s*;$')
    $hits = @($all | Where-Object { $m = $_.Match; -not ($fp | Where-Object { $m -match $_ }) })
    $allowed = $all.Count - $hits.Count
    if ($hits.Count -gt 0) {
        $rows = $hits | ForEach-Object { "| ``$($_.File)`` | gitleaks:$($_.RuleID) |" } | Sort-Object -Unique
        Add-Content -Path $RedactionsMd -Value "`n### gitleaks $Tag — $($hits.Count) hits (after $allowed verified non-secret matches)`n`n| File | Rule |`n|---|---|"
        Add-Content -Path $RedactionsMd -Value $rows
    }
    $byRule = ($hits | Group-Object RuleID | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ' '
    return [pscustomobject]@{ Hits = $hits.Count; Allowlisted = $allowed; ByRule = $byRule }
}

# ---------------------------------------------------------------- snapshot build
function Build-Snapshots {
    Test-Prereqs -ForBuild
    New-Item -ItemType Directory -Force -Path $Base, $PrivateDir | Out-Null
    foreach ($arm in $Arms.Keys) { if (Test-Path $Arms[$arm]) { Fail "$($Arms[$arm]) exists; remove it first (snapshots are never reused across builds)" } }
    $work = Join-Path $Base 'build'
    if (Test-Path $work) { Remove-Item $work -Recurse -Force }

    $origFull = (Invoke-Git $SourceClone rev-parse "$SourceCommit^{commit}").Trim()
    Assert-Memory "clone"
    Say "Cloning $SourceBranch (single branch, no tags) at $origFull"
    & git clone -q --no-local --single-branch --branch $SourceBranch --no-tags $SourceClone $work
    if ($LASTEXITCODE -ne 0) { Fail 'clone failed' }
    $head = (Invoke-Git $work rev-parse HEAD).Trim()
    if ($head -ne $origFull) { Fail "branch head $head is not $origFull" }

    if (-not (Test-Path $RedactionsMd)) {
        Set-Content -Path $RedactionsMd -Value "# Evaluation A: snapshot redactions ($Date)`n`nPRIVATE. File names with secret-like hits. Never commit. No values are recorded here."
    } else {
        Add-Content -Path $RedactionsMd -Value "`n---`n# Rebuild $(Get-Date -Format s)"
    }
    Assert-Memory 'pre-scan'
    $pre = [ordered]@{
        tree    = Invoke-SecretScan 'scan-tree' $work $RedactionsMd
        history = Invoke-SecretScan 'scan-history' $work $RedactionsMd
        gitleaks_history = Invoke-Gitleaks $work -Tag 'pre-history'
        gitleaks_tree    = Invoke-Gitleaks $work -NoGit -Tag 'pre-tree'
    }
    Say "Pre-redaction: rules tree=$($pre.tree.Hits) history=$($pre.history.Hits); gitleaks history=$($pre.gitleaks_history.Hits) tree=$($pre.gitleaks_tree.Hits)"

    # One filter-repo pass: drop config/secret/designer files from all history, redact literal values in every blob.
    $countFile = Join-Path $Base 'redaction-counts.txt'
    Set-Content $countFile ''
    $snapDir = Split-Path $RulesPy -Parent
    $cb = @"
import sys
sys.dont_write_bytecode = True
if '$snapDir' not in sys.path: sys.path.insert(0, '$snapDir')
import secret_rules as _sr
_new, _n = _sr.redact_bytes(blob.data)
if _n:
    blob.data = _new
    with open('$countFile', 'a') as _f: _f.write(str(_n) + '\n')
"@
    $fr = @('filter-repo', '--force', '--invert-paths', '--path-regex', $RemovedPathRegexPy)   # case-insensitive (App.Config exists)
    # Pruning off: filter-repo replays first-parent diffs, so pruning a merge that became degenerate loses the
    # files it brought in (seen 26 Nov: 202 files lost). Keeping every commit keeps HEAD = original minus removed files.
    $fr += @('--blob-callback', $cb, '--replace-refs', 'delete-no-add', '--prune-empty', 'never', '--prune-degenerate', 'never', '--quiet')
    Assert-Memory "filter-repo"
    Say 'Rewriting history (git filter-repo)'
    & git -C $work @fr
    if ($LASTEXITCODE -ne 0) { Fail 'git filter-repo failed' }

    $map = Get-Content (Join-Path $work '.git/filter-repo/commit-map') | Where-Object { $_ -like "$origFull *" }
    if (-not $map) { Fail "commit-map has no entry for $origFull" }
    $newFull = ($map -split ' ')[1]
    if ((Invoke-Git $work rev-parse HEAD).Trim() -ne $newFull) { Fail 'HEAD is not the rewritten commit' }
    $histBlobsChanged = @(Get-Content $countFile | Where-Object { $_ -match '^\d+$' }).Count
    $histReplacements = (@(Get-Content $countFile | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [int]$_ }) | Measure-Object -Sum).Sum

    # Strip everything except the one branch.
    Remove-Item (Join-Path $work '.git/filter-repo') -Recurse -Force
    foreach ($r in @(& git -C $work remote)) { Invoke-Git $work remote remove $r | Out-Null }
    foreach ($ref in @(Invoke-Git $work for-each-ref --format='%(refname)')) {
        if ($ref -ne "refs/heads/$SourceBranch") { Invoke-Git $work update-ref -d $ref | Out-Null }
    }
    foreach ($f in 'ORIG_HEAD', 'FETCH_HEAD') { $p = Join-Path $work ".git/$f"; if (Test-Path $p) { Remove-Item $p -Force } }
    Invoke-Git $work reflog expire --expire=now --all | Out-Null
    Invoke-Git $work gc --prune=now --quiet | Out-Null
    if (@(Invoke-Git $work status --porcelain).Count -ne 0) { Fail 'working tree not clean after rewrite' }

    # Guard: the rewritten HEAD must hold exactly the original paths minus the removed ones.
    $want = @(Invoke-Git $SourceClone ls-tree -r --name-only $origFull | Where-Object { $_ -notmatch $RemovedRegex } | Sort-Object)
    $have = @(Invoke-Git $work ls-tree -r --name-only HEAD | Sort-Object)
    $missing = @(Compare-Object $want $have -CaseSensitive)
    if ($missing.Count) { Fail "rewritten HEAD differs from original minus removed files by $($missing.Count) paths" }
    if ((Invoke-Git $work rev-list --count HEAD).Trim() -ne (Invoke-Git $SourceClone rev-list --count $origFull).Trim()) { Fail 'commit count changed by the rewrite' }

    # Count HEAD files whose content changed (same path, different blob id), removed files excluded.
    $orig = @{}
    foreach ($l in @(Invoke-Git $SourceClone ls-tree -r $origFull)) { $t = $l -split "`t", 2; $orig[$t[1]] = ($t[0] -split ' ')[2] }
    $treeFilesChanged = 0
    foreach ($l in @(Invoke-Git $work ls-tree -r HEAD)) { $t = $l -split "`t", 2; if ($orig[$t[1]] -ne ($t[0] -split ' ')[2]) { $treeFilesChanged++ } }
    $treeReplacements = ([regex]::Matches((& git -C $work grep -I -c -F '***REDACTED***' HEAD 2>$null | Out-String), ':(\d+)\s*$', 'Multiline') | ForEach-Object { [int]$_.Groups[1].Value } | Measure-Object -Sum).Sum
    $utf16Replacements = 0  # git grep cannot read UTF-16; count it separately
    $sqlPath = 'PhoenixRepository/Assets/DB/1_DBObjects.sql'
    if (Test-Path (Join-Path $work $sqlPath)) {
        $utf16Replacements = [int](& bash -c "iconv -f UTF-16LE -t UTF-8 '$work/$sqlPath' | grep -o -F '***REDACTED***' | wc -l")
    }

    # Build check on an archive of the redacted tree (keeps bin/obj out of the snapshot).
    $bc = Join-Path $Base 'buildcheck'
    if (Test-Path $bc) { Remove-Item $bc -Recurse -Force }
    New-Item -ItemType Directory -Path $bc | Out-Null
    & bash -c "git -C '$work' archive HEAD | tar -x -C '$bc'"
    Assert-Memory "build check"
    Say 'dotnet build PhoenixRepository/Phoenix.Repository.csproj (redacted tree)'
    $buildOut = & dotnet build (Join-Path $bc 'PhoenixRepository/Phoenix.Repository.csproj') -nologo -v q 2>&1 | Out-String
    $buildOk = ($LASTEXITCODE -eq 0)
    $buildErrors = if ($buildOut -match '(\d+) Error\(s\)') { [int]$Matches[1] } else { if ($buildOk) { 0 } else { -1 } }
    Remove-Item $bc -Recurse -Force
    if (-not $buildOk) { Fail "redacted tree does not build ($buildErrors errors)" }

    # Arms: identical copies; the kit arm gets .claude/ (untracked, excluded from git status in both arms).
    foreach ($arm in $Arms.Keys) {
        New-Item -ItemType Directory -Force -Path (Split-Path $Arms[$arm] -Parent) | Out-Null
        & cp -a $work $Arms[$arm]
        if ($LASTEXITCODE -ne 0) { Fail "copy to $arm failed" }
        Add-Content -Path (Join-Path $Arms[$arm] '.git/info/exclude') -Value '.claude/'
    }
    & cp -a $KitClaude (Join-Path $Arms.kit '.claude')
    Remove-Item $work -Recurse -Force
    Remove-Item $countFile -Force

    $checks = [ordered]@{}
    foreach ($arm in $Arms.Keys) { $checks[$arm] = Test-Snapshot $arm }

    $info = [ordered]@{
        date = $Date; built_utc = (Get-Date).ToUniversalTime().ToString('s') + 'Z'
        source_branch = $SourceBranch; original_commit = $origFull; rewritten_commit = $newFull
        arm_dirs = $ArmDirs; repo_name = $RepoName
        removed_globs = $RemovedGlobs
        redaction = [ordered]@{
            rules = (& python3 -I -B -c "import sys; sys.path.insert(0, '$snapDir'); import secret_rules as r; print(len(r.RULES))").Trim()
            pre_hits_tree = $pre.tree.Hits; pre_hits_history = $pre.history.Hits
            pre_gitleaks_history = $pre.gitleaks_history.Hits; pre_gitleaks_tree = $pre.gitleaks_tree.Hits
            pre_gitleaks_rules = "$($pre.gitleaks_history.ByRule) | $($pre.gitleaks_tree.ByRule)"; gitleaks_allowlisted_pre = "$($pre.gitleaks_history.Allowlisted) | $($pre.gitleaks_tree.Allowlisted)"
            history_blobs_changed = $histBlobsChanged; history_replacements = $histReplacements
            head_files_changed = $treeFilesChanged; head_replacements_utf8 = $treeReplacements; head_replacements_utf16 = $utf16Replacements
        }
        build_check = [ordered]@{ project = 'PhoenixRepository/Phoenix.Repository.csproj'; ok = $buildOk; errors = $buildErrors }
        checks = $checks
    }
    $info | ConvertTo-Json -Depth 8 | Set-Content $SnapInfo
    $bad = $checks.Values | Where-Object { -not $_.valid }
    if ($bad) { Fail "snapshot checks failed: $(($bad | ForEach-Object { $_.failures }) -join '; ')" }
    Say "Snapshots valid. $SourceCommit -> $($newFull.Substring(0,9))"
    return $info
}

function Test-Snapshot([string]$arm) {
    $d = $Arms[$arm]; $f = [System.Collections.Generic.List[string]]::new()
    $refs = @(Invoke-Git $d for-each-ref --format='%(refname)')
    if ($refs.Count -ne 1 -or $refs[0] -ne "refs/heads/$SourceBranch") { $f.Add("refs: $($refs -join ',')") }
    if (@(& git -C $d tag -l).Count) { $f.Add('tags present') }
    if (@(& git -C $d remote).Count) { $f.Add('remote present') }
    if (@(& git -C $d reflog --all 2>$null).Count) { $f.Add('reflog not empty') }
    if (@(& git -C $d log --all --oneline -- .claude eval).Count) { $f.Add('history touches .claude or eval') }
    # claude-kit anywhere in history: every blob reachable from any commit, plus every commit message.
    # Equivalent to `git grep -i claude-kit $(git rev-list --all)` (that form re-greps 11k trees; this reads each blob once).
    $ck = & python3 -I -B -c @"
import subprocess, sys
r = sys.argv[1]
needles = [b'claude-kit', 'claude-kit'.encode('utf-16-le')]
n = 0
objs = subprocess.run(['git','-C',r,'rev-list','--objects','--all'], capture_output=True, check=True).stdout.split(b'\n')
p = subprocess.Popen(['git','-C',r,'cat-file','--batch'], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
for line in objs:
    if not line: continue
    p.stdin.write(line.split(b' ')[0] + b'\n'); p.stdin.flush()
    hdr = p.stdout.readline().split()
    data = p.stdout.read(int(hdr[2])); p.stdout.read(1)
    low = data.lower()
    n += sum(low.count(x) for x in needles)
p.stdin.close(); p.wait()
msgs = subprocess.run(['git','-C',r,'log','--all','--format=%B%n%an%n%ae'], capture_output=True, check=True).stdout
print(n + msgs.lower().count(b'claude-kit'))
"@ $d
    if ([int]$ck -ne 0) { $f.Add("claude-kit found $ck times in history") }
    $names = @(& git -C $d log --all --name-only --format= | Where-Object { $_ -match $RemovedRegex })
    if ($names.Count) { $f.Add("removed file names in history: $($names.Count)") }
    Assert-Memory "re-scan $arm"
    $tree = Invoke-SecretScan 'scan-tree' $d $RedactionsMd
    $hist = Invoke-SecretScan 'scan-history' $d $RedactionsMd
    Assert-Memory "gitleaks $arm"
    $glH = Invoke-Gitleaks $d -Tag "post-$arm-history"
    $glT = Invoke-Gitleaks $d -NoGit -Tag "post-$arm-tree"
    $secretHits = $tree.Hits + $hist.Hits + $glH.Hits + $glT.Hits
    $glAllowed = $glH.Allowlisted + $glT.Allowlisted
    if ($secretHits) { $f.Add("secret re-scan hits: $secretHits") }
    if (Test-Path (Join-Path $d 'eval')) { $f.Add('eval/ present') }
    if ($d -match '(?i)plain|kit') { $f.Add('arm folder path names an arm') }
    $hasKit = Test-Path (Join-Path $d '.claude')
    if ($arm -eq 'plain' -and $hasKit) { $f.Add('.claude present in plain arm') }
    if ($arm -eq 'kit') {
        if (-not (Test-Path (Join-Path $d '.claude/CLAUDE.md'))) { $f.Add('kit handbook missing') }
        elseif ((Get-FileHash (Join-Path $d '.claude/CLAUDE.md')).Hash -ne (Get-FileHash (Join-Path $KitClaude 'CLAUDE.md')).Hash) { $f.Add('kit handbook differs from kit-v0.1') }
    }
    if (@(Invoke-Git $d status --porcelain).Count) { $f.Add('git status not clean') }
    return [ordered]@{
        arm = $arm; valid = ($f.Count -eq 0); failures = @($f)
        refs = $refs; removed_names_in_history = $names.Count; claude_kit_hits = [int]$ck
        secret_rescan_hits = $secretHits; gitleaks_verified_non_secrets = $glAllowed; has_dot_claude = $hasKit; head = (Invoke-Git $d rev-parse HEAD).Trim()
    }
}

function Update-SnapshotChecks {
    # Re-run Test-Snapshot on both arms and store the result (and the arm folders) in snapshot.json.
    if (-not (Test-Path $SnapInfo)) { Fail 'no snapshot.json: build snapshots first (-Build)' }
    $info = Get-Content $SnapInfo -Raw | ConvertFrom-Json -AsHashtable
    $checks = [ordered]@{}
    foreach ($arm in $Arms.Keys) { if (-not (Test-Path $Arms[$arm])) { Fail "snapshot folder for an arm is missing" }; $checks[$arm] = Test-Snapshot $arm }
    $info['arm_dirs'] = $ArmDirs; $info['repo_name'] = $RepoName; $info['checks'] = $checks
    $info['rechecked_utc'] = (Get-Date).ToUniversalTime().ToString('s') + 'Z'
    $info | ConvertTo-Json -Depth 8 | Set-Content $SnapInfo
    $bad = $checks.Values | Where-Object { -not $_.valid }
    if ($bad) { Fail "snapshot checks failed: $(($bad | ForEach-Object { $_.failures }) -join '; ')" }
    Say 'Snapshot re-check: both arms valid'
}

function Move-LegacyArms {
    # One-off for snapshots built before neutral folders: mv {plain,kit} -> {a,b}/Phoenix-ERP (random), no rebuild.
    $old = [ordered]@{ plain = (Join-Path $Base 'plain'); kit = (Join-Path $Base 'kit') }
    foreach ($arm in $old.Keys) {
        if (-not (Test-Path $old[$arm])) { Fail "nothing to relocate: $($old[$arm]) missing" }
        if (Test-Path (Split-Path $Arms[$arm] -Parent)) { Fail "target folder for an arm already exists" }
    }
    foreach ($arm in $old.Keys) {
        New-Item -ItemType Directory -Path (Split-Path $Arms[$arm] -Parent) | Out-Null
        & mv $old[$arm] $Arms[$arm]
        if ($LASTEXITCODE -ne 0) { Fail "mv failed for an arm" }
    }
    Say 'Relocated both arms to neutral folders (mapping in snapshot.json only)'
    Update-SnapshotChecks
}

# ---------------------------------------------------------------- one Claude call, isolated
function Invoke-ClaudeRun {
    param([string]$Arm, [string]$Prompt, [string]$Tag)
    $cwd = $Arms[$Arm]
    $cfg = Join-Path $CfgRoot ([guid]::NewGuid().ToString('N'))   # neutral name: the session can see its config dir
    New-Item -ItemType Directory -Force -Path $cfg, $RawDir | Out-Null
    $raw = Join-Path $RawDir "$Tag.jsonl"
    $timedOut = $false; $exit = $null; $p = $null; $stderr = ''
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        Copy-Item $CredentialSource (Join-Path $cfg '.credentials.json')
        & chmod 600 (Join-Path $cfg '.credentials.json')
        $psi = [System.Diagnostics.ProcessStartInfo]::new($ClaudeBin)
        foreach ($x in @('-p', $Prompt, '--model', $Model, '--max-turns', "$MaxTurns",
                '--permission-mode', $PermissionMode, '--output-format', 'stream-json', '--verbose',
                '--allowedTools') + $AllowedTools + @('--disallowedTools') + $DisallowedTools) { $psi.ArgumentList.Add($x) }
        $psi.WorkingDirectory = $cwd
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.RedirectStandardInput = $true
        foreach ($k in @($psi.Environment.Keys)) { if ($k -like 'CLAUDE*' -or $k -like 'ANTHROPIC*') { [void]$psi.Environment.Remove($k) } }
        $psi.Environment['CLAUDE_CONFIG_DIR'] = $cfg
        $psi.Environment['DISABLE_AUTOUPDATER'] = '1'
        $p = [System.Diagnostics.Process]::Start($psi)
        $p.StandardInput.Close()
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        # Wait in 1 s steps so Ctrl+C is handled between steps (one long WaitForExit blocks it).
        $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSec)
        while (-not $p.WaitForExit(1000)) {
            if ([DateTime]::UtcNow -ge $deadline) { $timedOut = $true; $p.Kill($true); $p.WaitForExit(); break }
        }
        $exit = $p.ExitCode
        Set-Content -Path $raw -Value $outTask.Result -NoNewline
        $stderr = $errTask.Result
    }
    finally {
        # Interrupt or error: stop the claude process tree before its config dir is removed.
        if ($p -and -not $p.HasExited) { try { $p.Kill($true); [void]$p.WaitForExit(10000) } catch { } }
        if (Test-Path $cfg) { Remove-Item $cfg -Recurse -Force }   # credentials never outlive the call
        $sw.Stop()
    }
    return (Read-StreamJson -Raw $raw -Exit $exit -TimedOut $timedOut -WallSec $sw.Elapsed.TotalSeconds -Stderr $stderr -Cwd $cwd)
}

function Get-BashFileArgs([string]$Command, [ref]$Dir, [string]$Root) {
    # Files a Bash command names as arguments (cat/head/grep/iconv/… targets): any token that resolves to an
    # existing file inside the arm. Tracks `cd` so relative paths resolve as the session saw them.
    $found = [System.Collections.Generic.List[string]]::new()
    foreach ($seg in ($Command -split '\|\||&&|[;|\n]')) {
        $tok = @($seg.Trim() -split '\s+' | Where-Object { $_ } | ForEach-Object { $_.Trim('''', '"') })
        if (-not $tok.Count) { continue }
        if ($tok[0] -eq 'cd' -and $tok.Count -gt 1) {
            $t = if ($tok[1].StartsWith('/')) { $tok[1] } else { Join-Path $Dir.Value $tok[1] }
            if (Test-Path $t -PathType Container) { $Dir.Value = (Resolve-Path $t).Path }
            continue
        }
        foreach ($a in ($tok | Select-Object -Skip 1)) {
            if ($a.StartsWith('-') -or $a -match '[<>$`]') { continue }
            $p = if ($a.StartsWith('/')) { $a } else { Join-Path $Dir.Value $a }
            foreach ($r in @(Resolve-Path -Path $p -ErrorAction SilentlyContinue)) {
                $full = $r.Path
                if ($full.StartsWith("$Root/") -and $full -notlike "$Root/.git/*" -and (Test-Path $full -PathType Leaf)) { $found.Add($full) }
            }
        }
    }
    return $found
}

function Read-StreamJson([string]$Raw, $Exit, [bool]$TimedOut, [double]$WallSec, [string]$Stderr, [string]$Cwd) {
    $r = [ordered]@{ version = $null; permissionMode = $null; model = $null; first_call_input = $null
        answer = ''; turns = $null; duration_s = [math]::Round($WallSec, 1); cost_usd = $null
        input_tokens = $null; cache_creation_tokens = $null; cache_read_tokens = $null; output_tokens = $null
        result_subtype = $null; is_error = $null; exit = $Exit; timed_out = $TimedOut; tools = [System.Collections.Generic.List[string]]::new()
        files_read = [System.Collections.Generic.List[string]]::new(); stderr_tail = '' }
    if ($Stderr) { $r.stderr_tail = ($Stderr -split "`n" | Select-Object -Last 3) -join ' | ' }
    $reads = [System.Collections.Generic.List[object]]::new()   # in call order: Read paths and Bash commands
    $failed = [System.Collections.Generic.HashSet[string]]::new()   # tool calls that errored or were denied
    foreach ($line in (Get-Content $Raw -ErrorAction SilentlyContinue)) {
        if (-not $line.Trim()) { continue }
        try { $m = $line | ConvertFrom-Json -Depth 64 } catch { continue }
        switch ($m.type) {
            'system' { if ($m.subtype -eq 'init') { $r.version = $m.claude_code_version; $r.permissionMode = $m.permissionMode; $r.model = $m.model } }
            'assistant' {
                $u = $m.message.usage
                if ($null -eq $r.first_call_input -and $u) {
                    $r.first_call_input = [int]$u.input_tokens + [int]$u.cache_creation_input_tokens + [int]$u.cache_read_input_tokens
                }
                foreach ($c in @($m.message.content)) {
                    if ($c.type -ne 'tool_use') { continue }
                    $i = $c.input; $arg = ''
                    foreach ($k in 'file_path', 'path', 'pattern', 'command') { if ($i.PSObject.Properties[$k]) { $arg = "$($i.$k)"; break } }
                    $r.tools.Add("$($c.name): $arg")
                    if ($c.name -eq 'Read' -and $i.PSObject.Properties['file_path']) { $reads.Add(@{ id = $c.id; read = "$($i.file_path)" }) }
                    if ($c.name -eq 'Bash' -and $i.PSObject.Properties['command']) { $reads.Add(@{ id = $c.id; bash = "$($i.command)" }) }
                }
            }
            'user' {
                foreach ($c in @($m.message.content)) {
                    if ($c -isnot [string] -and $c.type -eq 'tool_result' -and $c.PSObject.Properties['is_error'] -and $c.is_error) { [void]$failed.Add("$($c.tool_use_id)") }
                }
            }
            'result' {
                $r.answer = "$($m.result)"; $r.turns = $m.num_turns; $r.cost_usd = $m.total_cost_usd
                $r.result_subtype = $m.subtype; $r.is_error = $m.is_error
                if ($m.usage) { $r.input_tokens = $m.usage.input_tokens; $r.cache_creation_tokens = $m.usage.cache_creation_input_tokens
                    $r.cache_read_tokens = $m.usage.cache_read_input_tokens; $r.output_tokens = $m.usage.output_tokens }
                if ($m.duration_ms) { $r.duration_s = [math]::Round($m.duration_ms / 1000, 1) }
            }
        }
    }
    # files_read: Read-tool paths plus files named in Bash commands that ran (denied/errored calls excluded).
    $dir = $Cwd
    foreach ($x in $reads) {
        if ($x.read) { if (-not $failed.Contains("$($x.id)")) { $r.files_read.Add($x.read) }; continue }
        $d = $dir; $files = Get-BashFileArgs -Command $x.bash -Dir ([ref]$d) -Root $Cwd
        if ($failed.Contains("$($x.id)")) { continue }      # a denied command did not run, so its cd did not apply either
        $dir = $d; foreach ($f in $files) { $r.files_read.Add($f) }
    }
    return [pscustomobject]$r
}

# ---------------------------------------------------------------- questions (id/type/question only)
function Get-Questions {
    $json = & python3 -I -B -c @"
import json, sys, yaml
d = yaml.safe_load(open(sys.argv[1], encoding='utf-8'))
print(json.dumps([{'id': q['id'], 'type': q['type'], 'question': q['question']} for q in d['questions']]))
"@ $QFile
    if ($LASTEXITCODE -ne 0) { Fail 'cannot parse questions.yaml' }
    return @($json | ConvertFrom-Json)
}

# ---------------------------------------------------------------- pre-flight (decision 29)
# PASS = the plain arm says NONE for CLAUDE.md / project instructions. Org-level instructions are account
# settings (identical in both arms); only the start of their first line is ever recorded or printed.
function Read-PreflightAnswer([string]$Answer) {
    $lines = @($Answer -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $get = { param($key) $l = $lines | Where-Object { $_ -match "^\W*$key\W*:" } | Select-Object -First 1
             if ($l) { ($l -replace "^\W*$key\W*:\s*", '').Trim() } else { $null } }
    $proj = & $get 'PROJECT'; $org = & $get 'ORG'
    $isNone = { param($v) $null -ne $v -and (($v -replace '[`*."''\s]', '') -ceq 'NONE') }
    $orgShort = if ($null -eq $org) { $null } elseif (& $isNone $org) { 'NONE' }
                else { $o = ($org -replace '^[`*"'']+|[`*"'']+$', '').Trim(); if ($o.Length -gt $OrgFirstLineMax) { $o.Substring(0, $OrgFirstLineMax).TrimEnd() + '…' } else { $o } }
    return [pscustomobject]@{ ProjectNone = (& $isNone $proj); ProjectSeen = ($null -ne $proj); Org = $orgShort }
}

function Invoke-Preflight {
    Say 'Pre-flight: plain arm must say NONE for project instructions (org-level recorded, first line only)'
    $res = @{}; $pa = @{}
    foreach ($arm in $Arms.Keys) {
        $res[$arm] = Invoke-ClaudeRun -Arm $arm -Prompt $PreflightPrompt -Tag "preflight-$arm-$Label"
        $pa[$arm] = Read-PreflightAnswer $res[$arm].answer
    }
    $p = $res.plain
    $orgSame = ($pa.plain.Org -ceq $pa.kit.Org)
    $orgFlag = if ($null -eq $pa.plain.Org) { 'unknown' } elseif ($pa.plain.Org -eq 'NONE') { 'none' }
               else { "present (account-level, identical in both arms): $($pa.plain.Org)" }
    $ok = $pa.plain.ProjectNone -and $p.version -and $p.permissionMode -eq $PermissionMode -and -not $p.timed_out -and $orgSame -and ($null -ne $pa.plain.Org)
    $armLines = foreach ($arm in $Arms.Keys) {
        $r = $res[$arm]; $a = $pa[$arm]
        $proj = if (-not $a.ProjectSeen) { 'no PROJECT line' } elseif ($a.ProjectNone) { 'NONE' } else { 'present' }
        "| $arm | $proj | $($a.Org) | $($r.version) · $($r.permissionMode) · $($r.model) | $($r.first_call_input) | $($r.duration_s) s | $($r.cost_usd) USD |"
    }
    $md = @"
# Pre-flight ($Label)

- Prompt (both arms): "$PreflightPrompt"
- Rule (decision 29): PASS when the plain arm says NONE for CLAUDE.md / project instructions and the org line is the same in both arms.
- Org-level instructions: **$orgFlag**. These are Exillar's Claude account settings, not Innovation's. Only the start of the first line is recorded.
- Result: $(if ($ok) { 'PASS' } else { 'FAIL' })

| Arm | Project instructions | Org instructions (first line only) | Version · mode · model | First-call input | Duration | Cost |
|---|---|---|---|---|---|---|
$($armLines -join "`n")
"@
    Set-Content -Path (Join-Path $ResultsDir 'preflight.md') -Value $md
    if (-not $ok) { Fail "pre-flight failed (plain project=$(if ($pa.plain.ProjectNone) { 'NONE' } else { 'not NONE' }); org same in both arms=$orgSame); see preflight.md" }
    Say "Pre-flight PASS (v$($p.version), $($p.permissionMode), $($p.model)); org: $orgFlag"
    return [pscustomobject]@{ plain = $p; kit = $res.kit; org = $orgFlag }
}

# ---------------------------------------------------------------- run questions
function Invoke-Questions {
    if (-not (Test-Path $SnapInfo)) { Fail 'no snapshot.json: build snapshots first (-Build)' }
    $snap = Get-Content $SnapInfo -Raw | ConvertFrom-Json
    foreach ($arm in $Arms.Keys) { if (-not $snap.checks.$arm.valid) { Fail "snapshot $arm is not valid" } }
    if (Test-Path $ResultsDir) { Fail "$ResultsDir exists; use a new -Label" }
    New-Item -ItemType Directory -Force -Path $ResultsDir, (Join-Path $ResultsDir 'answers') | Out-Null
    Write-SnapshotMd $snap

    $all = Get-Questions
    $sel = if ($Questions -contains 'all') { $all } else { $all | Where-Object { $_.id -in $Questions } }
    if (-not $sel) { Fail 'no matching questions' }
    $pre = Invoke-Preflight

    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($run in $Runs) {
        foreach ($q in $sel) {
            # Arm order alternates by question (odd id: plain first; even id: kit first), same in every run.
            $order = if ([int]($q.id -replace '\D', '') % 2) { @('plain', 'kit') } else { @('kit', 'plain') }
            $latest = @{}
            foreach ($arm in $order) { $latest[$arm] = Invoke-QuestionCall $q $arm $run 1 }
            $verdict = Get-PairVerdict $latest
            foreach ($arm in $order) { $rows.Add((Add-RunRow $q $arm $run 1 $latest[$arm] $verdict $order $pre $snap)) }
            # Re-run once: each arm whose attempt 1 is invalid runs again (same question, run number and order).
            $redo = @($order | Where-Object { -not $verdict[$_].valid })
            if ($redo.Count) {
                foreach ($arm in $redo) { $latest[$arm] = Invoke-QuestionCall $q $arm $run 2 }
                $verdict = Get-PairVerdict $latest   # handbook delta uses the latest attempt of each arm
                foreach ($arm in $redo) { $rows.Add((Add-RunRow $q $arm $run 2 $latest[$arm] $verdict $order $pre $snap)) }
            }
            $rows | Export-Csv -Path (Join-Path $ResultsDir 'runs.csv') -UseQuotes AsNeeded
        }
    }
    return $rows
}

function Invoke-QuestionCall($q, [string]$arm, [int]$run, [int]$attempt) {
    Say "Run $run · $($q.id) · $arm$(if ($attempt -gt 1) { " · re-run (attempt $attempt)" })"
    Assert-Memory "$($q.id) $arm"
    $tag = "$($q.id)-$arm-r$run" + $(if ($attempt -gt 1) { "-a$attempt" } else { '' })
    return Invoke-ClaudeRun -Arm $arm -Prompt $q.question -Tag $tag
}

function Get-PairVerdict($latest) {
    # Validity per arm (README "Validity"); the handbook check compares the two arms' first-call input tokens.
    $delta = if ($null -ne $latest.kit.first_call_input -and $null -ne $latest.plain.first_call_input) { $latest.kit.first_call_input - $latest.plain.first_call_input } else { $null }
    $v = @{}
    foreach ($arm in 'plain', 'kit') {
        $res = $latest[$arm]
        $why = [System.Collections.Generic.List[string]]::new()
        if (-not $res.version -or -not $res.permissionMode) { $why.Add('missing version/permissionMode') }
        if ($res.permissionMode -and $res.permissionMode -ne $PermissionMode) { $why.Add("permissionMode $($res.permissionMode)") }
        if ($res.model -and $res.model -ne $Model) { $why.Add("model $($res.model)") }
        if ($res.timed_out) { $why.Add('timeout') }
        if ($null -eq $delta) { $why.Add('no token data for handbook check') }
        elseif ($delta -lt $HandbookDeltaMin) { $why.Add("handbook check failed (delta $delta)") }
        $loaded = if ($null -eq $delta) { 'unknown' } elseif ($arm -eq 'kit') { if ($delta -ge $HandbookDeltaMin) { 'yes' } else { 'NO' } } else { if ($delta -ge $HandbookDeltaMin) { 'no' } else { 'SUSPECT' } }
        $v[$arm] = @{ valid = ($why.Count -eq 0); why = ($why -join '; '); loaded = $loaded; delta = $delta }
    }
    return $v
}

function Add-RunRow($q, [string]$arm, [int]$run, [int]$attempt, $res, $verdict, $order, $pre, $snap) {
    $vd = $verdict[$arm]; $delta = $vd.delta; $loaded = $vd.loaded
    $answerFile = "answers/$($q.id)-$arm-r$run$(if ($attempt -gt 1) { "-a$attempt" }).md"
    $row = [pscustomobject][ordered]@{
        question_id = $q.id; type = $q.type; arm = $arm; run = $run; attempt = $attempt
        arm_order = ($order -join '>'); answer_file = $answerFile
        valid = $vd.valid; invalid_reasons = $vd.why
        handbook_loaded = $loaded; first_call_input_tokens = $res.first_call_input; pair_delta_tokens = $delta
        org_instructions = $pre.org
        claude_code_version = $res.version; permissionMode = $res.permissionMode; model = $res.model
        exit_status = $res.exit; result_subtype = $res.result_subtype; is_error = $res.is_error; timed_out = $res.timed_out
        turns = $res.turns; duration_s = $res.duration_s; cost_usd = $res.cost_usd
        input_tokens = $res.input_tokens; cache_creation_tokens = $res.cache_creation_tokens; cache_read_tokens = $res.cache_read_tokens; output_tokens = $res.output_tokens
        tools_called = $res.tools.Count; files_read = (($res.files_read | ForEach-Object { $_ -replace [regex]::Escape($Arms[$arm] + '/'), '' }) -join '; ')
        max_turns = $MaxTurns; timeout_s = $TimeoutSec; allowed_tools = ($AllowedTools -join ' '); disallowed_tools = ($DisallowedTools -join ' ')
        snapshot_commit = $snap.rewritten_commit; original_commit = $snap.original_commit
    }
    Write-AnswerMd $q $row $res
    return $row
}

function Write-SnapshotMd($snap) {
    $r = $snap.redaction
    $md = @"
# Snapshot ($Date)

- Source: branch ``$SourceBranch``, original commit ``$($snap.original_commit)``.
- **Hash rewrite:** history was rewritten to remove files and redact values, so ``$($snap.original_commit.Substring(0,7))`` is ``$($snap.rewritten_commit)`` in both snapshots. Known handicap for the kit arm: the notes' ``@ 5b26475`` tags do not resolve inside the snapshot.
- Removed from tree and history: $($snap.removed_globs -join ', ').
- Redaction: $($r.rules) rules; history blobs changed $($r.history_blobs_changed), replacements $($r.history_replacements); HEAD files changed $($r.head_files_changed); HEAD replacements $($r.head_replacements_utf8) (UTF-8) + $($r.head_replacements_utf16) (UTF-16).
- Build check: ``$($snap.build_check.project)`` built on the redacted tree: $(if ($snap.build_check.ok) { 'OK' } else { 'FAILED' }).
- Checks: plain valid=$($snap.checks.plain.valid), kit valid=$($snap.checks.kit.valid); secret re-scan hits plain=$($snap.checks.plain.secret_rescan_hits), kit=$($snap.checks.kit.secret_rescan_hits); removed names in history plain=$($snap.checks.plain.removed_names_in_history), kit=$($snap.checks.kit.removed_names_in_history); claude-kit hits plain=$($snap.checks.plain.claude_kit_hits), kit=$($snap.checks.kit.claude_kit_hits).
"@
    Set-Content -Path (Join-Path $ResultsDir 'snapshot.md') -Value $md
}

function Write-AnswerMd($q, $row, $res) {
    $tools = if ($res.tools.Count) { ($res.tools | ForEach-Object { "- " + ($_ -replace [regex]::Escape($Arms[$row.arm] + '/'), '') }) -join "`n" } else { '- (none)' }
    $md = @"
# $($q.id) · $($row.arm) · run $($row.run) · attempt $($row.attempt)

| Field | Value |
|---|---|
| Valid | $($row.valid) $(if ($row.invalid_reasons) { "($($row.invalid_reasons))" }) |
| Arm order | $($row.arm_order) |
| Handbook loaded | $($row.handbook_loaded) (first-call input $($row.first_call_input_tokens), pair delta $($row.pair_delta_tokens)) |
| Org instructions | $($row.org_instructions) |
| Version · mode · model | $($row.claude_code_version) · $($row.permissionMode) · $($row.model) |
| Exit · subtype · timeout | $($row.exit_status) · $($row.result_subtype) · $($row.timed_out) |
| Turns · duration · cost | $($row.turns) · $($row.duration_s) s · $($row.cost_usd) USD |
| Tokens in / cache-create / cache-read / out | $($row.input_tokens) / $($row.cache_creation_tokens) / $($row.cache_read_tokens) / $($row.output_tokens) |

## Question

$($q.question)

## Answer

$($res.answer)

## Tools called

$tools
"@
    Set-Content -Path (Join-Path $ResultsDir $row.answer_file) -Value $md
}

# ---------------------------------------------------------------- blind pack (run 1)
# Blind rule (same for both arms). Text ABOUT project documentation is dropped, not marked:
#   a heading that mentions it -> the whole section (down to the next heading of the same or higher level);
#   a bullet that mentions it  -> the bullet and its sub-bullets;
#   a paragraph                -> only the sentences that mention it, plus a directly following sentence that
#                                 starts with It/This/That/These/Those/They (the rest of the paragraph stays).
# Then any remaining doc phrase is masked as "[project doc]".
# Doc phrases are ONLY the kit's own names (never bare "note(s)" or "kit": "credit note", "delivery note" and
# "PE kit" are ERP terms): .claude/, CLAUDE.md, handbook, pricing/stock/orders note(s), module note(s),
# docs/modules, /…-update, kit-update, verified-at, 5b26475…, "the kit", "kit's".
# Finally every heading inside the answer is demoted two levels (## -> ####, ### -> #####), same for both arms.
$BlindFilterPy = @'
import sys, re, json
sys.stdin.reconfigure(encoding='utf-8')
text = sys.stdin.read().strip()
DOC = re.compile(r"(?i)(\.claude/|claude\.md|\bhandbook\b|\bpricing notes?\b|\bstock notes?\b|\borders notes?\b"
                 r"|\bmodule notes?\b|docs/modules|/[\w-]+-update\b|\bkit-update\b|verified-at|5b26475\w*"
                 r"|\bthe kit\b|\bkit['’]s\b)")
MASKS = [r"[^\s`'\"()\[\]<>]*\.claude/[^\s`'\"()\[\]<>]*", DOC.pattern]
H = re.compile(r"^(#{1,6})\s+(.*)$"); B = re.compile(r"^(\s*)(?:[-*+]|\d+[.)])\s+(.*)$")
short = lambda s: (s.strip()[:70] + ('…' if len(s.strip()) > 70 else '')).replace('|', '/')
out, removed = [], []
drop_level = drop_indent = None; in_code = False
for ln in text.split('\n'):
    h = None if in_code else H.match(ln)
    if h:
        lvl = len(h.group(1))
        if drop_level is not None and lvl > drop_level: continue
        drop_level = drop_indent = None
        if DOC.search(h.group(2)): drop_level = lvl; removed.append('section: ' + short(h.group(2))); continue
        out.append(ln); continue
    if drop_level is not None: continue
    if drop_indent is not None:
        if ln.strip() and len(ln) - len(ln.lstrip()) > drop_indent: continue
        drop_indent = None
    if ln.strip().startswith('```'): in_code = not in_code; out.append(ln); continue
    if in_code or not ln.strip() or ln.lstrip().startswith('|'): out.append(ln); continue
    b = B.match(ln)
    if b:
        if DOC.search(b.group(2)): drop_indent = len(b.group(1)); removed.append('bullet: ' + short(b.group(2))); continue
        out.append(ln); continue
    ind = ln[:len(ln) - len(ln.lstrip())]
    sents = re.split(r"(?<=[.!?])\s+(?=[A-Z*`(\[])", ln.strip())
    keep, prev = [], False
    for s in sents:
        # a sentence right after a dropped one that only points back at it ("It has one gap…") goes too
        drop = bool(DOC.search(s)) or (prev and re.match(r"(?:It|This|That|These|Those|They)\b", s) is not None)
        if drop: removed.append('sentence: ' + short(s))
        else: keep.append(s)
        prev = drop
    if keep: out.append(ind + ' '.join(keep))
# Demote every heading in the answer by two levels (## -> ####), so none sits at the sheet's own level.
fence = False
for k, ln in enumerate(out):
    if ln.strip().startswith('```'): fence = not fence; continue
    if not fence: out[k] = re.sub(r"^(#{1,6})(?=\s)", lambda m: '#' * min(6, len(m.group(1)) + 2), ln)
t = re.sub(r"\n{3,}", "\n\n", '\n'.join(out)).strip()
masks = 0
for rx in MASKS:
    masks += len(re.findall(rx, t)); t = re.sub(rx, '[project doc]', t)
print(json.dumps({'text': t, 'removed': removed, 'masks': masks}))
'@

function Invoke-BlindFilter([string]$Text) {
    $f = $Text | & python3 -I -B -c $BlindFilterPy
    if ($LASTEXITCODE -ne 0) { Fail 'blind filter failed' }
    return ($f | Out-String | ConvertFrom-Json)
}

function Test-BlindFilter {
    # Runs before every blind pack. ERP terms must survive; the kit's own doc names must go.
    $keep = @('A credit note reverses the invoice line.', 'The delivery note lists the packed items.',
              'A PE kit is priced as one line.', 'Note that the price is per unit.')
    foreach ($s in $keep) { if ((Invoke-BlindFilter $s).text -ne $s) { Fail "blind filter self-test: removed ERP text '$s'" } }
    $gone = @{
        "## Answer`n`nPrice comes from GetSchoolRate.`n`n## Gaps in the pricing note`n`nIt omits the API copy." = 'Gaps in the pricing note'
        'The handbook says so. Price comes from GetSchoolRate.' = 'handbook'
        'See .claude/docs/modules/stock.md for triggers.' = 'stock.md'
        "The kit's notes cover this." = 'notes'
    }
    foreach ($k in $gone.Keys) { if ((Invoke-BlindFilter $k).text -match [regex]::Escape($gone[$k])) { Fail "blind filter self-test: kept '$($gone[$k])'" } }
    if ((Invoke-BlindFilter "## Answer`n`nPrice comes from GetSchoolRate.`n`n## Gaps in the pricing note`n`nIt omits the API copy.").text -notmatch 'GetSchoolRate') { Fail 'blind filter self-test: removed answer text' }
    Say "Blind filter self-test PASS ($($keep.Count) ERP sentences kept, $($gone.Count) doc mentions removed)"
}

function Remove-ArmPaths([string]$Text) {
    # Both arms' absolute folders (absolute and ~/ form, with and without trailing slash) are stripped from
    # both answers, so paths read as PhoenixRepository/… whichever arm wrote them.
    foreach ($d in $Arms.Values) {
        $forms = @($d, ($d -replace "^$([regex]::Escape($HOME))", '~'))
        foreach ($p in $forms) {
            $Text = $Text -replace "$([regex]::Escape($p))/", ''
            $Text = $Text -replace "$([regex]::Escape($p))(?![\w-])", '.'
        }
    }
    return $Text
}

function Build-BlindPack {
    $csv = Join-Path $ResultsDir 'runs.csv'
    if (-not (Test-Path $csv)) { Fail 'no runs.csv for this label' }
    Test-BlindFilter
    $rows = @(Import-Csv $csv | Where-Object { $_.run -eq '1' })
    $qs = Get-Questions
    $blind = Join-Path $ResultsDir 'blind'
    New-Item -ItemType Directory -Force -Path $blind | Out-Null
    $mapRows = [System.Collections.Generic.List[string]]::new()
    $mapDetail = [System.Collections.Generic.List[string]]::new()
    $noValid = 'No valid answer'
    foreach ($q in $qs) {
        $qr = @($rows | Where-Object { $_.question_id -eq $q.id })
        if (-not $qr.Count) { continue }
        $ans = @{}; $n = @{}; $rm = @{}; $note = @{}
        foreach ($arm in 'plain', 'kit') {
            # Only a VALID run-1 answer goes on the sheet (attempt 2 if attempt 1 was invalid).
            $ar = @($qr | Where-Object { $_.arm -eq $arm } | Sort-Object { [int]$_.attempt })
            $ok = $ar | Where-Object { $_.valid -eq 'True' } | Select-Object -Last 1
            if (-not $ok) {
                $ans[$arm] = $noValid; $n[$arm] = 0; $rm[$arm] = @()
                $note[$arm] = if ($ar.Count) { "no valid run-1 answer after $($ar.Count) attempt(s): $(($ar | ForEach-Object { "a$($_.attempt) $($_.invalid_reasons)" }) -join ' / ')" } else { 'no run-1 row' }
                continue
            }
            $md = Get-Content (Join-Path $ResultsDir $ok.answer_file) -Raw
            $text = [regex]::Match($md, '(?s)## Answer\r?\n\r?\n(.*?)\r?\n## Tools called').Groups[1].Value.Trim()
            $f = Invoke-BlindFilter (Remove-ArmPaths $text)
            $ans[$arm] = $f.text; $n[$arm] = [int]$f.masks; $rm[$arm] = @($f.removed)
            $note[$arm] = "attempt $($ok.attempt)"
        }
        $xIsKit = ([System.Security.Cryptography.RandomNumberGenerator]::GetInt32(2) -eq 1)
        $x = if ($xIsKit) { 'kit' } else { 'plain' }; $y = if ($xIsKit) { 'plain' } else { 'kit' }
        $sheet = @"
# $($q.id)

**Question.** $($q.question)

Two answers, X and Y, in random order. Some references to internal project documents are masked as "[project doc]".
Score each: 0 wrong · 1 partial · 2 full, and note any wrong claim (−).

## Answer X

$($ans[$x])

## Answer Y

$($ans[$y])

## Scores

| | Score (0/1/2) | Wrong claims (−) | Notes |
|---|---|---|---|
| X | | | |
| Y | | | |
"@
        Set-Content -Path (Join-Path $blind "$($q.id).md") -Value $sheet
        $mapRows.Add("| $($q.id) | $x | $y | $($note[$x]) | $($note[$y]) | $($rm[$x].Count) | $($rm[$y].Count) | $($n[$x]) | $($n[$y]) |")
        $mapDetail.Add("`n### $($q.id): removed items`n")
        foreach ($s in 'X', 'Y') {
            $arm = if ($s -eq 'X') { $x } else { $y }
            $mapDetail.Add("- **$s ($arm)**: $(if ($rm[$arm].Count) { '' } else { 'none' })")
            foreach ($it in $rm[$arm]) { $mapDetail.Add("  - $it") }
        }
        Say "Blind $($q.id): removed X=$($rm[$x].Count) Y=$($rm[$y].Count); masks X=$($n[$x]) Y=$($n[$y])"
    }
    New-Item -ItemType Directory -Force -Path $PrivateDir | Out-Null
    $map = @"
# Evaluation A: blind map ($Date, label $Label, run 1)

PRIVATE. Never commit. Never show to the grader before grading is finished.

Blind rule (same for both arms): both arms' snapshot folder paths are stripped, then sections, bullets and
sentences about project documentation are dropped, then remaining doc phrases are masked as "[project doc]".
Nothing on the sheet marks a removal. A slot with no valid run-1 answer reads "$noValid" in either arm.

Snapshot folders (the model saw only these): plain = ``$($ArmDirs.plain)/$RepoName``, kit = ``$($ArmDirs.kit)/$RepoName``.

| Question | X is | Y is | X source | Y source | Removed in X | Removed in Y | Masks in X | Masks in Y |
|---|---|---|---|---|---|---|---|---|
$($mapRows -join "`n")
$($mapDetail -join "`n")
"@
    Set-Content -Path $BlindMapMd -Value $map
    Say "Blind pack: $($mapRows.Count) sheets in $blind; map written to the private folder"
}

# ---------------------------------------------------------------- main
try {
    if ($Build) { Build-Snapshots | Out-Null }
    if ($Relocate) { Test-Prereqs -ForBuild; Move-LegacyArms }
    if ($Recheck) { Test-Prereqs -ForBuild; Update-SnapshotChecks }
    if ($Questions.Count) { Test-Prereqs; Invoke-Questions | Out-Null }
    if ($BlindPack) { Build-BlindPack }
}
finally {
    if (Test-Path $CfgRoot) { Remove-Item $CfgRoot -Recurse -Force }   # no credential copy survives, also on failure
}
