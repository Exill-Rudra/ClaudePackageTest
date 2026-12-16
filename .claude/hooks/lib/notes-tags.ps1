# Shared by session-start.ps1 (Windows PowerShell 5.1 or 7) and scripts/notes-check.ps1 (dot-sourced). Read-only.
# .NET calls only (no module-loading cmdlets: they cost 0.1-0.4 s at session start).
# Tag format in the notes: [inferred from code: File.cs › Sym1, Sym2; Other.sql › Obj; Path/File.cs:120, :140 @ <sha>]
#   one group per ';'; files before '›' (comma-separated, optional :line), symbols after it.

# Every tag in the kit's notes (.claude/docs/**/*.md and .claude/rules/*.md, install.md and start pages excluded).
# -Dirs: other folders under $ClaudeDir (v0.6: notes-check also passes the repo root with docs/team/lessons).
function Get-NoteTags([string]$ClaudeDir, [string[]]$Dirs = @('docs', 'rules')) {
    $out = [System.Collections.Generic.List[object]]::new()
    $files = [System.Collections.Generic.List[string]]::new()
    foreach ($d in $Dirs) {
        $p = [IO.Path]::Combine($ClaudeDir, $d)
        if ([IO.Directory]::Exists($p)) { foreach ($f in [IO.Directory]::GetFiles($p, '*.md', [IO.SearchOption]::AllDirectories)) { $files.Add($f) } }
    }
    $files.Sort([StringComparer]::Ordinal)
    $tagRx = [regex]'\[inferred from code: ([^\]]*?) @ ([0-9a-fA-F]{7,40})\]'
    $fileRx = [regex]'(?i)^`?(?<f>[\w./\\-]+\.(?:cs|sql|json|csproj|xml|resx|ps1|config))`?(?::(?<l>\d+)(?:-\d+)?)?$'
    foreach ($f in $files) {
        $name = [IO.Path]::GetFileName($f)
        if ($name -match '^(install|start-.*)\.md$') { continue }
        $rel = $f.Substring($ClaudeDir.Length).TrimStart('/', '\').Replace('\', '/')
        $n = 0
        foreach ($line in [IO.File]::ReadLines($f)) {
            $n++
            foreach ($m in $tagRx.Matches($line)) {
                $groups = [System.Collections.Generic.List[object]]::new()
                foreach ($part in ($m.Groups[1].Value -split ';')) {
                    $part = [regex]::Replace($part, '\s*@\s*[0-9a-fA-F]{7,40}\s*$', '')   # a group may carry its own '@ sha'
                    $left = $part; $right = ''
                    $k = $part.IndexOf([char]0x203A)   # ›
                    if ($k -ge 0) { $left = $part.Substring(0, $k); $right = $part.Substring($k + 1) }
                    $g = [pscustomobject]@{ Files = ([System.Collections.Generic.List[string]]::new()); Lines = ([System.Collections.Generic.List[object]]::new()); Symbols = ([System.Collections.Generic.List[string]]::new()) }
                    $last = $null
                    foreach ($t in ($left -split ',')) {
                        $t = $t.Trim()
                        $fm = $fileRx.Match($t)
                        if ($fm.Success) {
                            $last = $fm.Groups['f'].Value.Replace('\', '/')
                            if (-not $g.Files.Contains($last)) { $g.Files.Add($last) }
                            if ($fm.Groups['l'].Success) { $g.Lines.Add([pscustomobject]@{ File = $last; Line = [int]$fm.Groups['l'].Value }) }
                        } elseif ($last -and $t -match '^:(\d+)(?:-\d+)?$') {
                            $g.Lines.Add([pscustomobject]@{ File = $last; Line = [int]$Matches[1] })
                        }
                    }
                    if ($right) {
                        # split on commas that are not inside ( ) or < >
                        foreach ($x in [regex]::Split($right, ',(?![^(<]*[)>])')) { $x = $x.Trim(); if ($x) { $g.Symbols.Add($x) } }
                    }
                    if ($g.Files.Count -gt 0) { $groups.Add($g) }
                }
                $out.Add([pscustomobject]@{ Note = $rel; Line = $n; Sha = $m.Groups[2].Value; Groups = $groups })
            }
        }
    }
    return , $out
}

# Fast path for session-start: the same tags with file names only (no symbols, no line numbers). One regex per tag.
function Get-NoteFileTags([string]$ClaudeDir) {
    $out = [System.Collections.Generic.List[object]]::new()
    $tagRx = [regex]'\[inferred from code: ([^\]]*?) @ ([0-9a-fA-F]{7,40})\]'
    $fRx = [regex]'(?i)[\w./-]+\.(?:cs|sql|json|csproj|xml|resx|ps1|config)(?![\w.])'
    foreach ($d in @('docs', 'rules')) {
        $p = [IO.Path]::Combine($ClaudeDir, $d)
        if (-not [IO.Directory]::Exists($p)) { continue }
        foreach ($f in [IO.Directory]::GetFiles($p, '*.md', [IO.SearchOption]::AllDirectories)) {
            $name = [IO.Path]::GetFileName($f)
            if ($name -eq 'install.md' -or $name.StartsWith('start-')) { continue }
            $rel = $f.Substring($ClaudeDir.Length).TrimStart('/', '\').Replace('\', '/')
            foreach ($m in $tagRx.Matches([IO.File]::ReadAllText($f))) {
                $files = [System.Collections.Generic.List[string]]::new()
                foreach ($fm in $fRx.Matches($m.Groups[1].Value)) { $files.Add($fm.Value) }
                $g = [pscustomobject]@{ Files = $files }
                $out.Add([pscustomobject]@{ Note = $rel; Line = 0; Sha = $m.Groups[2].Value; Groups = @($g) })
            }
        }
    }
    return , $out
}

# Notes whose tagged files changed between the tag's commit and HEAD. One git process per distinct commit.
# Returns objects { Note; Sha; Changed (file names) ; Error }. A commit this clone doesn't have gives Error 'unknown commit'.
# Start 'git diff --name-only <sha> HEAD' for each distinct commit without waiting (session-start overlaps it with
# its own git calls). Returns @{ sha = Process }; Get-StaleNotes -Started reads them.
function Start-StaleDiff([string]$Proj, $Tags) {
    $started = @{}
    foreach ($t in $Tags) {
        if ($started.ContainsKey($t.Sha)) { continue }
        $psi = [Diagnostics.ProcessStartInfo]::new('git')
        $psi.Arguments = '-C "' + $Proj + '" diff --name-only ' + $t.Sha + ' HEAD --'
        $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
        $started[$t.Sha] = [Diagnostics.Process]::Start($psi)
    }
    return $started
}

function Get-StaleNotes([string]$Proj, $Tags, $Started = $null) {
    $res = [System.Collections.Generic.List[object]]::new()
    $bySha = @{}
    foreach ($t in $Tags) { if (-not $bySha.ContainsKey($t.Sha)) { $bySha[$t.Sha] = $null } }
    foreach ($sha in @($bySha.Keys)) {
        if ($Started -and $Started.ContainsKey($sha)) {
            $pr = $Started[$sha]; $txt = $pr.StandardOutput.ReadToEnd(); [void]$pr.StandardError.ReadToEnd(); $pr.WaitForExit()
            if ($pr.ExitCode -ne 0) { $bySha[$sha] = 'ERR'; continue }
            $set = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach ($l in ($txt -split "`r?`n")) { if ($l) { [void]$set.Add($l); [void]$set.Add([IO.Path]::GetFileName($l)) } }
            $bySha[$sha] = $set; continue
        }
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { $lines = & git -C $Proj diff --name-only $sha HEAD -- 2>$null; $code = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
        if ($code -ne 0) { $bySha[$sha] = 'ERR'; continue }
        $set = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($l in @($lines)) { if ($l) { [void]$set.Add([string]$l); [void]$set.Add([IO.Path]::GetFileName([string]$l)) } }
        $bySha[$sha] = $set
    }
    $notes = [ordered]@{}
    foreach ($t in $Tags) {
        $key = $t.Note + '|' + $t.Sha
        if (-not $notes.Contains($key)) { $notes[$key] = [pscustomobject]@{ Note = $t.Note; Sha = $t.Sha; Changed = ([System.Collections.Generic.List[string]]::new()); Error = '' } }
        $e = $notes[$key]; $set = $bySha[$t.Sha]
        if ($set -is [string]) { $e.Error = 'unknown commit'; continue }
        foreach ($g in $t.Groups) { foreach ($f in $g.Files) {
            $bn = [IO.Path]::GetFileName($f)
            $hit = $set.Contains($f) -or $set.Contains($bn)
            if ($hit -and -not $e.Changed.Contains($bn)) { $e.Changed.Add($bn) }
        } }
    }
    foreach ($v in $notes.Values) { if ($v.Changed.Count -gt 0 -or $v.Error) { $res.Add($v) } }
    return , $res
}
