#requires -Version 7.0
# Direct tests of owner/kit-inbox.ps1 and owner/lessons-to-bench.ps1. FAKE inputs only: no model, no network, never the
# real lessons file or a real Phoenix clone.
#   pwsh -NoProfile -File owner/tests/owner-tools.tests.ps1          (add -ShowAll to list passing cases too)
# Builds a throwaway kit folder and git repo in the temp folder, runs the scripts against them, prints pass/fail counts.
param([switch]$ShowAll)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$Owner = Split-Path $PSScriptRoot -Parent
$root = Join-Path ([IO.Path]::GetTempPath()) ('kit-owner-tests-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$rows = [Collections.Generic.List[object]]::new()

function Write-Fixture([string]$Path, [string]$Text) {
    New-Item -ItemType Directory -Force -Path (Split-Path $Path -Parent) | Out-Null
    [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
}
function Invoke-Tool([string]$Name, [string[]]$ToolArgs = @()) {
    Push-Location $Kit   # relative paths (eval/x.json) resolve inside the throwaway kit, never the real one
    try { $res = & pwsh -NoProfile -NonInteractive -File (Join-Path $Kit "owner/$Name") @ToolArgs 2>&1; $code = $LASTEXITCODE } finally { Pop-Location }
    $out = @($res | ForEach-Object { "$_" })
    return [pscustomobject]@{ Code = $code; Text = ($out -join "`n") }
}
function Add-Row([string]$Name, [bool]$Ok, [string]$Actual = '') {
    $rows.Add([pscustomobject]@{ ok = $(if ($Ok) { 'PASS' } else { 'FAIL' }); case = $Name; actual = $(if ($Ok) { '' } else { $Actual }) })
}

$Kit = Join-Path $root 'kit'
$LessonsMd = Join-Path $Kit '.claude/docs/lessons.md'
$Inbox = Join-Path $Kit 'owner/inbox'
$Repo = Join-Path $root 'phoenix'

$acceptedLesson = @'
## The fake rate function rounds to whole pounds
Kind: fact (accepted 1 Dec 2026). Asked: "Why is the fake rate a whole number?" Wrong: it keeps pence. Right: `GetFakeRate` returns a bare decimal.
Next time: read the RETURNS type of a rate function.
[inferred from code: 1_DBObjects.sql › GetFakeRate @ abc1234]
Test question: Does GetFakeRate keep pence? A right answer mentions: no, it returns decimal(18,0).
'@
$newLesson = @'
## A fake field is saved only through the designer binding
Kind: place. Asked: "Is FakeFlag saved?" Wrong: not saved. Right: saved by a DataBindings line in `FrmFake.Designer.cs`.
Next time: check designer bindings before saying a field isn't saved.
[inferred from code: FrmFake.Designer.cs › FakeFlag @ abc1234]
Test question: Is FakeFlag saved on the fake screen? A right answer mentions: yes, through the designer binding.
'@
$incompleteLesson = @'
## A half-written fake lesson
Kind: reasoning. Asked: "Why is the fake total off?" Wrong: rounding.
'@
$flag = @'
Hi team, Samuel flagged this:

```text
Question: When does a fake invoice get its number?
Answer given: When it is saved.
What looks wrong: I think it's when it is completed.
Relied on: references/invoices.md
How sure: from the checked notes
Kind: fact (the timing looks wrong)
Test question: When does a fake invoice get its number? It should say
  on completion.
```
'@

try {
    Write-Fixture $LessonsMd ("# Lessons from past mistakes`n`nHeader text, not a lesson.`n`n" + $acceptedLesson + "`n")
    foreach ($f in 'kit-inbox.ps1', 'lessons-to-bench.ps1', 'lib/lessons.ps1') { Write-Fixture (Join-Path $Kit "owner/$f") ([IO.File]::ReadAllText((Join-Path $Owner $f))) }

    # ---------- lessons-to-bench ----------
    $bench = Join-Path $Kit 'owner/bench/lessons.json'
    $r = Invoke-Tool 'lessons-to-bench.ps1'
    $j = if ([IO.File]::Exists($bench)) { @(Get-Content $bench -Raw | ConvertFrom-Json) } else { @() }
    Add-Row 'bench: one question per lesson, header skipped' ($r.Code -eq 0 -and $j.Count -eq 1) "$($r.Code) $($j.Count) $($r.Text)"
    Add-Row 'bench: entry has id, prompt, mentions, kind, tags' ($j.Count -and $j[0].id -match '^L-[0-9a-f]{6}$' -and $j[0].prompt -eq 'Does GetFakeRate keep pence?' -and $j[0].mentions -match 'decimal\(18,0\)' -and $j[0].kind -eq 'fact' -and $j[0].tags.Count -eq 1) ($j | ConvertTo-Json -Depth 4)
    $id1 = $j[0].id
    $r = Invoke-Tool 'lessons-to-bench.ps1' @('-Check')
    Add-Row 'bench: -Check passes when up to date' ($r.Code -eq 0 -and $r.Text -match 'Up to date') $r.Text
    Write-Fixture $LessonsMd ([IO.File]::ReadAllText($LessonsMd) + "`n" + $newLesson + "`n" + $incompleteLesson)
    $before = [IO.File]::ReadAllText($bench)
    $r = Invoke-Tool 'lessons-to-bench.ps1' @('-Check')
    Add-Row 'bench: -Check exits 1 when a lesson was added, and writes nothing' ($r.Code -eq 1 -and $r.Text -match '1 to add' -and [IO.File]::ReadAllText($bench) -eq $before) "$($r.Code) $($r.Text)"
    $r = Invoke-Tool 'lessons-to-bench.ps1'
    $j = @(Get-Content $bench -Raw | ConvertFrom-Json)
    Add-Row 'bench: ids are stable across runs' ($j.Count -eq 2 -and $j[0].id -eq $id1) ($j.id -join ',')
    Add-Row 'bench: a lesson with no test question is listed and skipped' ($r.Text -match 'Skipped \(no Test question line\): A half-written fake lesson') $r.Text
    foreach ($bad in @((Join-Path $Kit 'eval/knowledge/lessons.json'), 'eval/x.json', (Join-Path $root 'other/eval/y.json'))) {
        $r = Invoke-Tool 'lessons-to-bench.ps1' @('-Out', $bad)
        $abs = if ([IO.Path]::IsPathRooted($bad)) { $bad } else { Join-Path $Kit $bad }
        Add-Row "bench: refuses an output inside eval/ ($bad)" ($r.Code -eq 2 -and $r.Text -match 'formal evaluation set' -and -not [IO.File]::Exists($abs)) "$($r.Code) $($r.Text)"
    }

    # ---------- kit-inbox ----------
    # lessons.md now holds the accepted lesson and the designer lesson (not the half-written one).
    Write-Fixture $LessonsMd ("# Lessons from past mistakes`n`n" + $acceptedLesson + "`n`n" + $newLesson + "`n")
    $r = Invoke-Tool 'kit-inbox.ps1'
    Add-Row 'inbox: empty inbox says nothing is waiting' ($r.Code -eq 0 -and $r.Text -match 'Nothing waiting') $r.Text

    Write-Fixture (Join-Path $Inbox 'samuel-email.txt') $flag
    Write-Fixture (Join-Path $Inbox 'README.md') "## Not a lesson`nKind: fact. Asked: ""x"" Wrong: y Right: z`n"
    New-Item -ItemType Directory -Force -Path $Repo | Out-Null
    git -C $Repo init -q -b feature/fake; git -C $Repo config user.email t@t; git -C $Repo config user.name t
    Write-Fixture (Join-Path $Repo 'docs/team/lessons/2026-12-20-designer.md') $newLesson
    Write-Fixture (Join-Path $Repo 'docs/team/lessons/2026-12-21-half.md') $incompleteLesson
    Write-Fixture (Join-Path $Repo 'docs/team/lessons/2026-12-01-old.md') $acceptedLesson
    git -C $Repo add -A; git -C $Repo commit -q -m fixture
    git -C $Repo checkout -q -b feature/other
    Write-Fixture (Join-Path $Repo 'docs/team/lessons/2026-12-22-branch-only.md') ($newLesson -replace 'FakeFlag', 'OtherFlag' -replace 'A fake field', 'Another fake field')
    git -C $Repo add -A; git -C $Repo commit -q -m branch-only; git -C $Repo checkout -q feature/fake
    Remove-Item -LiteralPath (Join-Path $Repo 'docs/team/lessons/2026-12-22-branch-only.md') -ErrorAction SilentlyContinue

    $r = Invoke-Tool 'kit-inbox.ps1' @('-Phoenix', $Repo, '-Today', '28 Dec 2026')
    $t = $r.Text
    Add-Row 'inbox: counts every group (the designer lesson is in lessons.md, so it is "already accepted")' ($t -match '4 items: 0 ready to accept, 1 need a developer check, 1 incomplete, 2 already accepted') $t
    Add-Row 'inbox: a flag gets a kit-update prompt with its 7 lines' ($t -match '(?s)## Needs a developer check.*kit-update: the product owner flagged.*Question: When does a fake invoice get its number\?.*Test question: When does a fake invoice get its number\? It should say\s+on completion') $t
    Add-Row 'inbox: an incomplete lesson names what is missing' ($t -match '(?s)## Incomplete.*A half-written fake lesson.*Missing: Right:, Next time:, \[inferred from code: \.\.\.\] tag, Test question:') $t
    Add-Row 'inbox: README.md in the inbox is not read' ($t -notmatch 'Not a lesson') $t
    Add-Row 'inbox: the branch-only lesson is not seen without -Branches' ($t -notmatch 'OtherFlag|Another fake field') $t

    # Put lessons.md back to the accepted lesson only, so the new lesson is "ready".
    Write-Fixture $LessonsMd ("# Lessons from past mistakes`n`n" + $acceptedLesson + "`n")
    [void](Invoke-Tool 'lessons-to-bench.ps1')   # the bench now matches lessons.md (one question)
    $r = Invoke-Tool 'kit-inbox.ps1' @('-Phoenix', $Repo, '-Branches', '-Today', '28 Dec 2026')
    $t = $r.Text
    Add-Row 'inbox -Branches: finds the lesson that is only on another branch' ($t -match '(?s)## Ready to accept.*Another fake field.*branch feature/other') $t
    Add-Row 'inbox -Branches: the same lesson on the working tree and a branch is listed once, with both sources' (([regex]::Matches($t, '### [0-9a-f]{6} · place · A fake field')).Count -eq 1 -and $t -match 'working tree: docs/team/lessons/2026-12-20-designer\.md; branch feature/fake') $t
    $readyId = [regex]::Match($t, '### ([0-9a-f]{6}) · place · A fake field').Groups[1].Value
    $flagId = [regex]::Match($t, '### ([0-9a-f]{6}) · fact · When does a fake invoice').Groups[1].Value
    $halfId = [regex]::Match($t, '### ([0-9a-f]{6}) · A half-written').Groups[1].Value

    $before = [IO.File]::ReadAllText($LessonsMd)
    foreach ($c in @(@($flagId, 'it is a flag'), @($halfId, 'incomplete'), @('ffffff', 'no item'))) {
        $r = Invoke-Tool 'kit-inbox.ps1' @('-Phoenix', $Repo, '-Accept', $c[0])
        Add-Row "inbox -Accept refuses: $($c[1])" ($r.Code -eq 1 -and $r.Text -match [regex]::Escape($c[1]) -and [IO.File]::ReadAllText($LessonsMd) -eq $before) "$($r.Code) $($r.Text)"
    }
    $r = Invoke-Tool 'kit-inbox.ps1' @('-Phoenix', $Repo, '-Accept', $readyId, '-Today', '28 Dec 2026')
    $after = [IO.File]::ReadAllText($LessonsMd)
    Add-Row 'inbox -Accept appends the lesson, marked accepted, and keeps the rest' ($r.Code -eq 0 -and $after.StartsWith($before.TrimEnd()) -and $after -match '(?m)^## A fake field is saved only through the designer binding$' -and $after -match '(?m)^Kind: place \(accepted 28 Dec 2026\)\. Asked:') "$($r.Code) $($r.Text)`n$after"
    $r = Invoke-Tool 'kit-inbox.ps1' @('-Phoenix', $Repo, '-Accept', $readyId)
    Add-Row 'inbox -Accept refuses a lesson already in lessons.md' ($r.Code -eq 1 -and $r.Text -match 'already in lessons\.md') "$($r.Code) $($r.Text)"
    $r = Invoke-Tool 'lessons-to-bench.ps1' @('-Check')
    Add-Row 'after -Accept, lessons-to-bench -Check reports the bench out of date' ($r.Code -eq 1) "$($r.Code) $($r.Text)"
    $outFile = Join-Path $root 'queue.md'
    $r = Invoke-Tool 'kit-inbox.ps1' @('-Phoenix', $Repo, '-Out', $outFile)
    Add-Row 'inbox -Out writes the queue to a file' ($r.Code -eq 0 -and [IO.File]::Exists($outFile) -and (Get-Content $outFile -Raw) -match '# Kit-correction inbox') "$($r.Code) $($r.Text)"
}
finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

$fail = @($rows | Where-Object ok -eq 'FAIL')
foreach ($row in $rows) { if ($ShowAll -or $row.ok -eq 'FAIL') { "$($row.ok)  $($row.case)$(if ($row.actual) { "`n      " + ($row.actual -replace "`n", "`n      ") })" } }
"owner tools: $($rows.Count - $fail.Count) of $($rows.Count) passed"
exit $(if ($fail.Count) { 1 } else { 0 })
