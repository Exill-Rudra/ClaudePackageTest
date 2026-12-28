#requires -Version 7.0
<#
lessons-to-bench.ps1: turns each accepted lesson's test question into a practice-bench question, so a kit version that
brings an old mistake back is caught.

  pwsh owner/lessons-to-bench.ps1           # write owner/bench/lessons.json from .claude/docs/lessons.md
  pwsh owner/lessons-to-bench.ps1 -Check    # exit 1 if owner/bench/lessons.json is out of date (writes nothing)

Each lesson's "Test question: ... A right answer mentions: ..." line becomes one entry:
  { "id": "L-3fa2c1", "prompt": "<test question>", "mentions": "<what a right answer mentions>", "kind": "fact",
    "lesson": "<the lesson's one-line advice>", "tags": ["[inferred from code: ...]"] }
"id" and "prompt" are what the practice bench runner reads; "mentions" is for whoever grades the answers. The id comes
from the question's text, so it stays the same between runs. A lesson with no test question is listed and skipped.

PRACTICE BENCH ONLY. The output never goes into eval/: that is the formal evaluation set (SOW deliverable 8, frozen at
tag eval-a-freeze), and adding questions there would make re-run results incomparable. An -Out path inside eval/ is
refused. Exit codes: 0 done (or up to date), 1 -Check found it out of date, 2 refused or bad arguments.
#>
param(
    [string]$Lessons = (Join-Path (Split-Path $PSScriptRoot -Parent) '.claude/docs/lessons.md'),
    [string]$Out = (Join-Path $PSScriptRoot 'bench/lessons.json'),
    [switch]$Check
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'lib/lessons.ps1')

$kitRoot = [IO.Path]::GetFullPath((Split-Path $PSScriptRoot -Parent))
$outFull = [IO.Path]::GetFullPath($Out)
$evalDir = [IO.Path]::GetFullPath((Join-Path $kitRoot 'eval')) + [IO.Path]::DirectorySeparatorChar
if ($outFull.StartsWith($evalDir, [StringComparison]::OrdinalIgnoreCase) -or $outFull -match '[\\/]eval[\\/]') {
    Write-Output "Refused: $Out is inside an eval/ folder, the formal evaluation set. Lesson questions go to the practice bench only (owner/bench/)."
    exit 2
}
if (-not [IO.File]::Exists($Lessons)) { Write-Output "No lessons file at $Lessons."; exit 2 }

$all = @(Read-LessonSections ([IO.File]::ReadAllText($Lessons, [Text.UTF8Encoding]::new($false))) (Split-Path $Lessons -Leaf))
$usable = @($all | Where-Object { $_.TestQuestion })
$skipped = @($all | Where-Object { -not $_.TestQuestion })

$entries = @(foreach ($l in $usable) {
    [ordered]@{ id = "L-$($l.Id)"; prompt = $l.TestQuestion; mentions = $l.Mentions; kind = $l.Kind; lesson = $l.Title; tags = @($l.Tags) }
})
$json = (ConvertTo-Json -InputObject @($entries) -Depth 5) + "`n"

$old = if ([IO.File]::Exists($outFull)) { [IO.File]::ReadAllText($outFull) } else { '' }
$oldIds = @(); if ($old) { try { $oldIds = @(($old | ConvertFrom-Json) | ForEach-Object { $_.id }) } catch { $oldIds = @() } }
$newIds = @($entries | ForEach-Object { $_.id })
$added = @($newIds | Where-Object { $oldIds -notcontains $_ })
$removed = @($oldIds | Where-Object { $newIds -notcontains $_ })

foreach ($s in $skipped) { Write-Output "Skipped (no Test question line): $($s.Title)" }
if ($Check) {
    if ($old -eq $json) { Write-Output "Up to date: $($entries.Count) questions from $($all.Count) lessons."; exit 0 }
    Write-Output "Out of date: $($added.Count) to add, $($removed.Count) to remove$(if (-not $added.Count -and -not $removed.Count) { ', wording changed' }). Run pwsh owner/lessons-to-bench.ps1."
    exit 1
}
New-Item -ItemType Directory -Force -Path (Split-Path $outFull -Parent) | Out-Null
[IO.File]::WriteAllText($outFull, $json, [Text.UTF8Encoding]::new($false))
Write-Output "Wrote ${Out}: $($entries.Count) questions from $($all.Count) lessons ($($added.Count) added, $($removed.Count) removed)."
foreach ($id in $added) { Write-Output "  + $id $(($entries | Where-Object { $_.id -eq $id }).prompt)" }
foreach ($id in $removed) { Write-Output "  - $id (its lesson is gone or its question changed)" }
exit 0
