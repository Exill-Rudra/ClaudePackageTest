#requires -Version 7.0
<#
kit-inbox.ps1: the kit-correction inbox. Gathers every correction waiting for the kit owner into one review queue.

  pwsh owner/kit-inbox.ps1                                  # the queue, from owner/inbox/
  pwsh owner/kit-inbox.ps1 -Phoenix ~/phoenix -Branches     # also lessons in a Phoenix clone, on every branch
  pwsh owner/kit-inbox.ps1 -Out ~/inbox-queue.md            # write the queue to a file instead
  pwsh owner/kit-inbox.ps1 -Accept 3fa2c1                   # add a complete lesson to .claude/docs/lessons.md

Where corrections come from (all in the kit's lesson or flag shape; see owner/README.md):
  - Developer lessons: docs/team/lessons/*.md, written by kit-update in a Phoenix clone. -Phoenix reads the working
    tree; -Branches also reads every local and remote branch (read-only git: for-each-ref, ls-tree, show).
  - The product owner's "flag it" blocks, pasted into a file in owner/inbox/ (an email, a chat copy, or later a Jira
    ticket labelled kit-correction: paste its description). owner/inbox/ is git-ignored.

The queue sorts each item into: ready to accept (a complete developer lesson), needs a developer check (a flag: it says
what looks wrong, not what is right, so it carries a kit-update prompt to paste into Claude Code), incomplete (fields
missing) and already accepted. The same question from two sources is listed once, with both sources.

Read-only except -Accept, which appends one lesson to .claude/docs/lessons.md and changes nothing else. Exit codes:
0 done, 1 an -Accept was refused, 2 bad arguments.
#>
param(
    [string]$Inbox = (Join-Path $PSScriptRoot 'inbox'),
    [string]$Phoenix = '',
    [switch]$Branches,
    [string]$Lessons = (Join-Path (Split-Path $PSScriptRoot -Parent) '.claude/docs/lessons.md'),
    [string]$Out = '',
    [string]$Accept = '',
    [string]$Today = (Get-Date -Format 'd MMM yyyy')
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'lib/lessons.ps1')

function Read-File([string]$Path) { return [IO.File]::ReadAllText($Path, [Text.UTF8Encoding]::new($false)) }

# ---------- gather ----------
$items = [Collections.Generic.List[object]]::new()
function Add-From([string]$Text, [string]$Source) { foreach ($i in @(Read-Corrections $Text $Source)) { $items.Add($i) } }

if ([IO.Directory]::Exists($Inbox)) {
    foreach ($f in [IO.Directory]::GetFiles($Inbox) | Where-Object { $_ -match '\.(md|txt)$' -and (Split-Path $_ -Leaf) -ne 'README.md' } | Sort-Object) {
        Add-From (Read-File $f) ("inbox/" + (Split-Path $f -Leaf))
    }
}
if ($Phoenix) {
    if (-not [IO.Directory]::Exists($Phoenix)) { Write-Error "No folder at -Phoenix $Phoenix"; exit 2 }
    $dir = Join-Path $Phoenix 'docs/team/lessons'
    if ([IO.Directory]::Exists($dir)) {
        foreach ($f in [IO.Directory]::GetFiles($dir, '*.md') | Sort-Object) { Add-From (Read-File $f) ("working tree: docs/team/lessons/" + (Split-Path $f -Leaf)) }
    }
    if ($Branches) {
        $refs = @(git -C $Phoenix for-each-ref --format='%(refname:short)' refs/heads refs/remotes 2>$null | Where-Object { $_ -and $_ -notmatch '/HEAD$' })
        foreach ($ref in $refs) {
            foreach ($p in @(git -C $Phoenix ls-tree -r --name-only $ref -- docs/team/lessons 2>$null | Where-Object { $_ -match '\.md$' })) {
                $t = (git -C $Phoenix show "${ref}:$p" 2>$null) -join "`n"
                if ($t) { Add-From $t "branch ${ref}: $p" }
            }
        }
    }
}

# What is already accepted: lessons.md, matched by title or by test question.
$accepted = @()
if ([IO.File]::Exists($Lessons)) { $accepted = @(Read-LessonSections (Read-File $Lessons) 'lessons.md') }
$acceptedKeys = [Collections.Generic.HashSet[string]]::new()
foreach ($a in $accepted) { foreach ($k in @($a.Title, $a.TestQuestion)) { if ($k) { [void]$acceptedKeys.Add((Get-NormalText $k)) } } }
function Test-Accepted($i) { return $acceptedKeys.Contains((Get-NormalText $i.Title)) -or ($i.TestQuestion -and $acceptedKeys.Contains((Get-NormalText $i.TestQuestion))) }

# One entry per id: the same lesson on the working tree and on several branches is listed once, with every source.
$groups = [ordered]@{}
foreach ($i in $items) {
    if ($groups.Contains($i.Id)) { if ($groups[$i.Id].Sources -notcontains $i.Source) { $groups[$i.Id].Sources += $i.Source }; continue }
    $groups[$i.Id] = [pscustomobject]@{ Item = $i; Sources = @($i.Source) }
}

# ---------- accept ----------
if ($Accept) {
    $g = $groups[$Accept]
    $why = if (-not $g) { "no item with id $Accept in the queue" }
           elseif ($g.Item.Shape -ne 'lesson') { 'it is a flag: a developer checks it with kit-update first, which writes a lesson; accept that lesson' }
           elseif ($g.Item.Problems.Count) { "it is incomplete: missing $($g.Item.Problems -join ', ')" }
           elseif (Test-Accepted $g.Item) { 'it is already in lessons.md' }
           else { '' }
    if ($why) { Write-Output "Not accepted: $why."; exit 1 }
    $text = $g.Item.Text
    if ($text -notmatch '(?m)^Kind:[^\n]*\(accepted\b') { $text = [regex]::Replace($text, '(?m)^(Kind:\s*(?:fact|place|reasoning))\b', "`$1 (accepted $Today)", 1) }
    $old = Read-File $Lessons
    [IO.File]::WriteAllText($Lessons, $old.TrimEnd() + "`n`n" + $text.TrimEnd() + "`n", [Text.UTF8Encoding]::new($false))
    Write-Output "Accepted $Accept into $(Split-Path $Lessons -Leaf): $($g.Item.Title)"
    Write-Output "Next: run owner/lessons-to-bench.ps1 so its test question joins the practice bench, and review the diff before committing."
    exit 0
}

# ---------- queue ----------
$ready = @(); $check = @(); $incomplete = @(); $done = @()
foreach ($g in $groups.Values) {
    $i = $g.Item
    if (Test-Accepted $i) { $done += $g }
    elseif ($i.Shape -eq 'flag') { $check += $g }
    elseif ($i.Problems.Count) { $incomplete += $g }
    else { $ready += $g }
}

$md = [Text.StringBuilder]::new()
[void]$md.AppendLine("# Kit-correction inbox, $Today")
[void]$md.AppendLine('')
[void]$md.AppendLine("$($groups.Count) items: $($ready.Count) ready to accept, $($check.Count) need a developer check, $($incomplete.Count) incomplete, $($done.Count) already accepted.")
function Format-Sources($g) { $s = @($g.Sources); if ($s.Count -le 3) { return $s -join '; ' }; return ($s[0..2] -join '; ') + "; and $($s.Count - 3) more" }
function Add-Sources($g) { [void]$md.AppendLine("Source: $(Format-Sources $g)") }

if ($ready.Count) {
    [void]$md.AppendLine(''); [void]$md.AppendLine('## Ready to accept')
    [void]$md.AppendLine('Complete developer lessons. Check the Right: line against the code, then `pwsh owner/kit-inbox.ps1 -Accept <id>`.')
    foreach ($g in $ready) {
        $i = $g.Item
        [void]$md.AppendLine(''); [void]$md.AppendLine("### $($i.Id) · $($i.Kind) · $($i.Title)")
        Add-Sources $g
        [void]$md.AppendLine("Asked: ""$($i.Question)"". Right: $($i.Right)")
        [void]$md.AppendLine("Test question: $($i.TestQuestion)")
    }
}
if ($check.Count) {
    [void]$md.AppendLine(''); [void]$md.AppendLine('## Needs a developer check')
    [void]$md.AppendLine('Flags from the product owner say what looks wrong, not what is right. A developer pastes the prompt into Claude Code in a Phoenix clone; kit-update checks it against the code and writes a lesson if the answer was wrong.')
    foreach ($g in $check) {
        $i = $g.Item
        [void]$md.AppendLine(''); [void]$md.AppendLine("### $($i.Id) · $(if ($i.Kind) { $i.Kind } else { 'kind?' }) · $($i.Question)")
        Add-Sources $g
        if ($i.Problems.Count) { [void]$md.AppendLine("Missing: $($i.Problems -join ', ')") }
        [void]$md.AppendLine('```text')
        [void]$md.AppendLine("kit-update: the product owner flagged this answer from the Phoenix chat. Check it against the code; if it was wrong, answer again and record the lesson.")
        [void]$md.AppendLine($i.Text)
        [void]$md.AppendLine('```')
    }
}
if ($incomplete.Count) {
    [void]$md.AppendLine(''); [void]$md.AppendLine('## Incomplete')
    [void]$md.AppendLine('Lessons missing fields kit-update normally writes. Ask the developer to complete them, or complete them after checking the code.')
    foreach ($g in $incomplete) {
        $i = $g.Item
        [void]$md.AppendLine(''); [void]$md.AppendLine("### $($i.Id) · $($i.Title)")
        Add-Sources $g
        [void]$md.AppendLine("Missing: $($i.Problems -join ', ')")
    }
}
if ($done.Count) {
    [void]$md.AppendLine(''); [void]$md.AppendLine('## Already accepted')
    foreach ($g in $done) { [void]$md.AppendLine("- $($g.Item.Id) · $($g.Item.Title) ($(Format-Sources $g))") }
}
if (-not $groups.Count) { [void]$md.AppendLine(''); [void]$md.AppendLine("Nothing waiting. Looked in: $Inbox$(if ($Phoenix) { "; $Phoenix/docs/team/lessons$(if ($Branches) { ' on every branch' })" }).") }

if ($Out) { [IO.File]::WriteAllText($Out, $md.ToString(), [Text.UTF8Encoding]::new($false)); Write-Output "Wrote $Out ($($groups.Count) items)." }
else { Write-Output $md.ToString().TrimEnd() }
exit 0
