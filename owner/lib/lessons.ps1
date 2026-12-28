# Shared by kit-inbox.ps1 and lessons-to-bench.ps1 (dot-sourced). Reads corrections in the two shapes the kit writes:
#   lesson  a "## <advice>" section from kit-update (.claude/skills/kit-update/SKILL.md step 0.4), as in lessons.md;
#   flag    the 7-line block from the chat plugin's "flag it" (phoenix-guide references/flag-it.md).
# Pure text in, objects out: no git, no network, no writes.

$script:FlagKeys = @('Question', 'Answer given', 'What looks wrong', 'Relied on', 'How sure', 'Kind', 'Test question')

# Lower case, letters and digits only: two wordings of the same question compare equal.
function Get-NormalText([string]$Text) { return ([regex]::Replace("$Text".ToLowerInvariant(), '[^\p{L}\p{N}]+', ' ')).Trim() }

# A short, stable id from the item's question, so a re-run gives the same id.
function Get-ItemId([string]$Text) {
    $h = [Security.Cryptography.SHA1]::HashData([Text.Encoding]::UTF8.GetBytes((Get-NormalText $Text)))
    return -join ($h[0..2] | ForEach-Object { $_.ToString('x2') })
}

function New-CorrectionRecord([string]$Shape, [string]$Source) {
    return [pscustomobject]@{
        Id = ''; Shape = $Shape; Source = $Source; Title = ''; Kind = ''; Question = ''; Wrong = ''; Right = ''
        NextTime = ''; Tags = @(); TestQuestion = ''; Mentions = ''; Accepted = $false; Text = ''; Problems = @()
    }
}

# Every "## " section of a lessons file. Text before the first section (the file's own header) is skipped.
function Read-LessonSections([string]$Text, [string]$Source) {
    $out = [Collections.Generic.List[object]]::new()
    $parts = [regex]::Split($Text, '(?m)^(?=## )')
    foreach ($p in $parts) {
        if ($p -notmatch '^## (.+)') { continue }
        $r = New-CorrectionRecord 'lesson' $Source
        $r.Title = $Matches[1].Trim()
        $r.Text = $p.TrimEnd()
        $body = $p.Substring($p.IndexOf("`n") + 1)
        if ($body -match '(?m)^Kind:\s*(fact|place|reasoning)\b') { $r.Kind = $Matches[1] }
        $r.Accepted = $body -match '(?m)^Kind:[^\n]*\(accepted\b'
        if ($body -match '(?s)Asked:\s*"(.+?)"') { $r.Question = $Matches[1].Trim() }
        if ($body -match '(?s)Wrong:\s*(.+?)\s*Right:') { $r.Wrong = $Matches[1].Trim() }
        if ($body -match '(?m)Right:\s*(.+)$') { $r.Right = $Matches[1].Trim() }
        if ($body -match '(?m)^Next time:\s*(.+)$') { $r.NextTime = $Matches[1].Trim() }
        $r.Tags = @([regex]::Matches($body, '\[inferred from code:[^\]]+\]') | ForEach-Object { $_.Value })
        if ($body -match '(?m)^Test question:\s*(.+?)\s*A right answer mentions:\s*(.+)$') { $r.TestQuestion = $Matches[1].Trim(); $r.Mentions = $Matches[2].Trim() }
        elseif ($body -match '(?m)^Test question:\s*(.+)$') { $r.TestQuestion = $Matches[1].Trim() }
        $missing = @()
        if (-not $r.Kind) { $missing += 'Kind (fact, place or reasoning)' }
        if (-not $r.Question) { $missing += 'Asked: "<question>"' }
        if (-not $r.Right) { $missing += 'Right:' }
        if (-not $r.NextTime) { $missing += 'Next time:' }
        if (-not $r.Tags.Count) { $missing += '[inferred from code: ...] tag' }
        if (-not $r.TestQuestion) { $missing += 'Test question:' }
        elseif (-not $r.Mentions) { $missing += 'A right answer mentions:' }
        $r.Problems = $missing
        $r.Id = Get-ItemId $(if ($r.TestQuestion) { $r.TestQuestion } else { $r.Title })
        $out.Add($r)
    }
    return $out
}

# Every flag block in a text (an email or chat paste, a Jira description). A block starts at a "Question:" line and
# runs until the next "Question:" line, a closing fence or the end; a field may wrap onto following lines.
function Read-FlagBlocks([string]$Text, [string]$Source) {
    $out = [Collections.Generic.List[object]]::new()
    $keyRx = '^\s*(' + (($script:FlagKeys | ForEach-Object { [regex]::Escape($_) }) -join '|') + '):\s*(.*)$'
    $cur = $null; $key = ''
    $finish = {
        if (-not $cur) { return }
        $f = $cur.Fields
        $r = New-CorrectionRecord 'flag' $Source
        $r.Question = "$($f['Question'])".Trim(); $r.Wrong = "$($f['What looks wrong'])".Trim()
        if ("$($f['Kind'])" -match '^\s*(fact|place|reasoning)\b') { $r.Kind = $Matches[1] }
        $r.TestQuestion = "$($f['Test question'])".Trim()
        $r.Title = $r.Question
        $r.Text = ($cur.Lines -join "`n").Trim()
        $r.Problems = @($script:FlagKeys | Where-Object { -not "$($f[$_])".Trim() } | ForEach-Object { "$($_):" })
        $r.Id = Get-ItemId $(if ($r.TestQuestion) { $r.TestQuestion } else { $r.Question })
        $out.Add($r)
    }
    foreach ($line in ($Text -split "\r?\n")) {
        if ($line -match '^\s*```') { if ($cur) { & $finish; $cur = $null; $key = '' }; continue }
        if ($line -match $keyRx) {
            if ($Matches[1] -eq 'Question') { & $finish; $cur = @{ Fields = @{}; Lines = [Collections.Generic.List[string]]::new() } }
            if (-not $cur) { continue }
            $key = $Matches[1]; $cur.Fields[$key] = $Matches[2]; $cur.Lines.Add($line.Trim()); continue
        }
        if ($cur -and $key -and $line.Trim()) { $cur.Fields[$key] += ' ' + $line.Trim(); $cur.Lines.Add($line.Trim()) }
        elseif ($cur -and -not $line.Trim()) { $key = '' }
    }
    & $finish
    return @($out | Where-Object { $_.Question -or $_.TestQuestion })
}

# Both shapes from one text: lesson sections first, then flag blocks outside them.
function Read-Corrections([string]$Text, [string]$Source) {
    $lessons = @(Read-LessonSections $Text $Source)
    $rest = [regex]::Replace($Text, '(?ms)^## .*?(?=^## |\z)', '')
    return @($lessons) + @(Read-FlagBlocks $rest $Source)
}
