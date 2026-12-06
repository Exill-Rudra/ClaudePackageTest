# PreToolUse guard for shell commands (Bash, PowerShell).
# Reads the hook JSON from stdin. Exit 0 = no objection (the permission rules still apply).
# Exit 2 = blocked; the stderr line is shown to Claude.
# Matches command TEXT only: a differently worded command can get past it (see .claude/docs/install.md).
# kit-outcome.ps1 checks the RESULT afterwards (.claude/, eval/, git aliases); it backs up the kit-files rule.
# Fail closed: any unexpected error exits 2. Never prints the command, file contents or values.
#
# Rule ([kit] tag)        line  what it blocks
#   database               536  a database tool, also behind a wrapper
#   packages               540  adding, removing or updating a package
#   config (names)         544  a config file named in the command
#   config (reads)         548  a reader given a wildcard or a file list that could include a config file
#   config (searches)      550  a search over a folder or the whole repo
#   push-force/-protected  553  force pushes; pushes to protected branches
#   git-config             580  defining git aliases, includes or push settings (they can hide a push)
#   git-pager              584  git grep -O, -nO<cmd>, --open-files-in-pager and its abbreviations (runs another program)
#   git-indirect           588  a git subcommand or push target hidden in a variable, quotes, alias or function
#   kit-files              592  a shell write into .claude/ or eval/
#   protected-branch       596  a write, commit or destructive command while on a protected branch or a detached HEAD
#   run-option             600  an option that runs a program or writes a file (git --output/--ext-diff/--textconv/-c program
#                                settings, rg --pre, iconv -o, dotnet -p:Pre/PostBuildEvent)
#   destructive            604  ASKS first, on a feature branch in default/acceptEdits/plan mode, before a command that
#                                throws work away (reset --hard/--merge/--keep, clean -f, checkout --/./-f, restore,
#                                stash drop/clear, branch -D, switch -f, worktree remove --force, recursive deletes);
#                                blocked in any other mode or a headless run, and on a protected branch (above)
# Each line number points at a "# RULE" marker below; tests/run-tests.ps1 checks that they match.
# After changing a rule run: pwsh -NoProfile -File .claude/hooks/tests/run-tests.ps1

$ErrorActionPreference = 'Stop'

function Stop-Call([string]$Rule, [string]$Message) {
    [Console]::Error.WriteLine("[kit] ${Rule}: $Message")
    exit 2
}

# Protected: main, Development, QA, Staging, Staging/*, Production, Production/* (any case). Detached HEAD too.
$ProtectedBranch = '^(main|development|qa|staging|staging/.+|production|production/.+)$'

# A git call: "git" or "git.exe" (any folder, optionally quoted), then global options such as -C <dir> or -c <key=value>.
$GitWord   = '(?<![\w.-])git(?:\.exe)?["'']?'
$GitGlobal = '(?:\s+(?:-C\s*(?:"[^"]*"|''[^'']*''|\S+)|-c\s*(?:"[^"]*"|''[^'']*''|\S+)|--[\w-]+(?:=\S+)?|-[pP]))*'

# A database tool named anywhere, including behind wrappers (bash -c, env, xargs, $(...)).
$DbTool = '(?i)(?<![\w.-])(sqlcmd|invoke-sqlcmd|bcp|osql|dotnet[\s-]+ef)(?![\w-])'
# A single search command with no pipe, separator or substitution: it only reads code.
$PlainSearch = '(?i)^\s*(git\s+grep|grep|egrep|fgrep|rg|select-string|findstr)\b'
$Chained = '[;&|`\n]|\$\('
$Package = '(?i)\bdotnet\s+(add|remove)\b[^;&|\n]*\bpackage\b|\bdotnet\s+package\s+(add|remove|update)\b|\bnuget(\.exe)?\s+(install|update|delete)\b|\b(install|update|uninstall)-package\b'
$SecretFile = '(?i)appsettings|(?<![\w-])app\.config\b|\.pubxml\b|\.pfx\b|publishsettings'
$GitPush = "(?i)$GitWord$GitGlobal\s+(?:push|send-pack|subtree\s+push)\b([^;&|\n)]*)"
$WriteVerb = '(?i)\bsed\b[^;&|\n]*\s-[A-Za-z]*i|\btee\b|(?<![0-9&>])>>?(?![&>])(?!\s*/dev/null)|\b(mv|cp|rm|rmdir|mkdir|touch|truncate|dd|ln)\b|\b(set-content|add-content|out-file|clear-content|new-item|remove-item|move-item|copy-item|rename-item)\b' +
             '|(?<![\w-])--output(?:=|\s)' +                                                                 # git diff --output=<file> and similar
             "|$GitWord$GitGlobal\s+(?:restore\b|rm\b|mv\b|clean\b|reset\b[^;&|\n]*--hard\b|checkout\b[^;&|\n]*\s--(?:\s|$)|checkout\s+\.(?:\s|$))"
# .claude as a whole word (also before ) ; | and quotes); eval/ with a slash, or eval at the end of an argument list.
$KitPath = '(?i)(?<![\w.-])\.claude(?![\w.-])|(?<![\w.-])eval(?:[/\\]|(?=\s*(?:$|[;&|)"''])))'
$CommitLike = "(?i)$GitWord$GitGlobal\s+(commit|merge|cherry-pick|revert|am|rebase)\b"
# Exclusion forms are allowed to name config files: they keep them OUT of a search.
$ExclusionText = '(?i)--exclude(-dir)?(=|\s+)("[^"]*"|''[^'']*''|\S+)|(-g|--glob|--iglob)(=|\s+)["'']?!("[^"]*"|[^\s"'']+)["'']?|["'']?:(!|\^|\(exclude\))[^\s"'']*["'']?|-Exclude\s+("[^"]*"|''[^'']*''|\S+)'
# One example name per config type; a search is safe only if none of them can be read.
$ConfigSamples = @('appsettings.json', 'appsettings.Production.json', 'App.config', 'Profile.pubxml', 'cert.pfx', 'site.publishsettings')
$SearchMsg = 'a search over a folder or the whole repo can print config files. Limit it to code (grep --include=''*.cs'', rg -g ''*.cs'', git grep ... -- ''*.cs''), or exclude appsettings*.json, App.config, *.pubxml, *.pfx and *.publishsettings (--exclude=..., -g ''!...'', '':!...'').'
$ConfigMsg = 'config and secret files are not read by Claude. Ask the developer for the setting name you need.'
$ReadMsg   = 'a wildcard or a file list (xargs, find -exec, $(...), a variable, a pipe) can include config files. Read files by name, or limit the list to code (find . -name ''*.cs'').'
$IndirectMsg = 'Claude spells out git commands and push targets in full. A variable, quotes inside a word, an alias or a function can hide a push to a protected branch.'

# Item 2: git settings that can turn a harmless-looking command into a push.
$GitConfigKey = '(?:alias|include|includeif)\.|push\.default\b|remote\.[^\s=]+\.(?:push|mirror)\b'
$GitConfigSet = "(?i)$GitWord$GitGlobal\s+config\b[^;&|\n]*?(?:^|[\s""'])(?:$GitConfigKey)" +
                "|(?:^|[\s;&|(""'])(?:-c\s*|--config-env[=\s]\s*)[""']?(?:$GitConfigKey)" +
                '|\bGIT_CONFIG_(?:PARAMETERS|COUNT|KEY_\d+|GLOBAL|SYSTEM)\b'
$GitConfigFile = '(?i)(?<![\w-])\.git[/\\]config\b|\.gitconfig\b|(?<![\w-])\.config[/\\]git[/\\]'
# git grep -O<cmd> / --open-files-in-pager=<cmd> runs <cmd>: -O alone, glued to its value, inside a short-flag cluster
# (-nO<cmd>, -iO<cmd>), quoted, or as any abbreviation git accepts (--open-files, --op).
$GitGrepPager  = "(?i)$GitWord$GitGlobal\s+grep\b[^;&|\n]*\s[""']?(?:(?-i:-[A-Za-z0-9]*O)|--op[\w-]*)"
# Options that make an allowed command run another program or write a file (R9 audit). Git: --output, --ext-diff,
# --textconv, --exec-path=, a -c/--config-env or "git config" setting that names a program, or an environment
# variable git runs (an editor, pager, diff or ssh program). Others: rg --pre, iconv -o, dotnet -p:Pre/PostBuildEvent.
$GitRunKey = 'core\.(?:fsmonitor|pager|editor|sshcommand|hookspath|askpass|gitproxy|alternaterefscommand)|pager\.|diff\.external|diff\.[^\s=]+\.(?:textconv|command)|merge\.[^\s=]+\.driver|filter\.|sequence\.editor|gpg\.(?:[^\s=]+\.)?program|credential\.|uploadpack\.|receive\.procreceiverefs|interactive\.difffilter|remote\.[^\s=]+\.(?:uploadpack|receivepack|vcs)'
$RunOption = "(?i)$GitWord[^;&|\n]*?\s[""']?(?:--output(?![\w-])|--ext-diff(?![\w-])|--textconv(?![\w-])|--exec-path=)" +
             "|$GitWord$GitGlobal\s+config\b[^;&|\n]*?(?:^|[\s""'])(?:$GitRunKey)" +
             "|(?:^|[\s;&|(""'])(?:-c\s*|--config-env[=\s]\s*)[""']?(?:$GitRunKey)" +
             '|(?<![\w$])(?:\$env:)?(?:GIT_EXTERNAL_DIFF|GIT_PAGER|GIT_EDITOR|GIT_SEQUENCE_EDITOR|GIT_SSH_COMMAND|GIT_SSH|GIT_ASKPASS|SSH_ASKPASS|GIT_EXEC_PATH|GIT_TEMPLATE_DIR|GIT_PROXY_COMMAND)\b' +
             '|(?<![\w$])(?:\$env:)?(?:PAGER|EDITOR|VISUAL)\s*=' +
             '|(?<![\w.-])rg(?:\.exe)?[""'']?\s[^;&|\n]*?(?<![\w-])--pre(?:-glob)?(?![\w-])' +
             '|(?<![\w.-])iconv(?:\.exe)?[""'']?\s[^;&|\n]*?\s(?:(?-i:-[cs]*o)|--o[\w-]*)' +
             '|(?<![\w.-])dotnet(?:\.exe)?[""'']?\s[^;&|\n]*?[\s/-](?:p|property):[^\s;&|]*?\b(?:Pre|Post)BuildEvent\b' 
# A git subcommand that is not a plain word: git $x, git "pu"sh, git pu\sh, git `cmd`.
$GitIndirect   = "(?i)$GitWord$GitGlobal" + '\s+(?:["''\\]|[^\s;&|]*[`$%])'
# A shell alias or function whose body pushes.
$ShellAliasDef = '(?i)\balias\s+[\w.-]+=|\b(?:set|new)-alias\b|\bfunction\s+[\w-]+|[\w-]+\s*\(\)\s*\{'

# Item 16c: commands that throw away uncommitted, untracked or unmerged work (decision 44). Kind -> pattern.
# A short-flag cluster is case-sensitive (-D is not -d, -f is not -F); (?=\s|$) ends a flag.
$GitPre = "$GitWord$GitGlobal\s+"
function Get-Cluster([string]$L) { return "(?-i:-[A-Za-z]*$L[A-Za-z]*)(?=\s|$)" }
$ForceCl = Get-Cluster 'f'; $DelForceCl = Get-Cluster 'D'; $DelCl = Get-Cluster 'd'; $RecurseCl = Get-Cluster '[rR]'   # names differ in more than case
$DestructiveRe = [ordered]@{
    'reset'    = "(?i)${GitPre}reset\b[^;&|\n]*?\s--(?:hard|merge|keep)(?=\s|$)"
    'clean'    = "(?i)${GitPre}clean\b[^;&|\n]*?\s(?:$ForceCl|--force(?=\s|$))"
    'checkout' = "(?i)${GitPre}checkout\b[^;&|\n]*?\s(?:--(?=\s|$)|\.(?=\s|$)|$ForceCl|--force(?=\s|$))"
    'restore'  = "(?i)${GitPre}restore\b([^;&|\n]*)"                                  # unless only --staged: see Get-DestructiveKind
    'stash'    = "(?i)${GitPre}stash\s+(?:drop|clear)(?=\s|$)"
    'branch'   = "(?i)${GitPre}branch\b[^;&|\n]*?\s(?:$DelForceCl|(?:--delete(?=\s|$)|$DelCl)[^;&|\n]*?\s(?:--force(?=\s|$)|$ForceCl)|(?:--force(?=\s|$)|$ForceCl)[^;&|\n]*?\s(?:--delete(?=\s|$)|$DelCl)|(?-i:-[A-Za-z]*(?:d[A-Za-z]*f|f[A-Za-z]*d)[A-Za-z]*)(?=\s|$))"
    'switch'   = "(?i)${GitPre}switch\b[^;&|\n]*?\s(?:--force|--discard-changes)(?=\s|$)|(?i)${GitPre}switch\b[^;&|\n]*?\s$ForceCl"
    'worktree' = "(?i)${GitPre}worktree\s+remove\b[^;&|\n]*?\s(?:--force(?=\s|$)|$ForceCl)"
    'delete'   = "(?i)(?<!$GitWord$GitGlobal\s+)(?<![\w.$-])rm(?:\.exe)?\s+(?:[^;&|\n]*?\s)?(?:$RecurseCl|--recursive(?=\s|$))" +
                 "|(?<![\w.$-])(?:remove-item|ri|del|erase|rd|rmdir)(?:\.exe)?\s+(?:[^;&|\n]*?\s)?-r(?:e(?:c(?:u(?:r(?:s(?:e)?)?)?)?)?)?(?=\s|:|$)" +
                 "|(?<![\w.$-])(?:rmdir|rd)(?:\.exe)?\s+(?:[^;&|\n]*?\s)?/s(?=\s|$)"
}
# The first destructive kind in any of the given texts, or $null. git restore counts unless it only unstages
# (--staged/-S without --worktree/-W).
function Get-DestructiveKind([string[]]$Texts) {
    foreach ($t in $Texts) {
        foreach ($k in $DestructiveRe.Keys) {
            foreach ($m in [regex]::Matches($t, $DestructiveRe[$k])) {
                if ($k -eq 'restore') {
                    $a = ' ' + $m.Groups[1].Value + ' '
                    $staged = $a -match '\s(?:--staged|(?-i:-[A-Za-z]*S[A-Za-z]*))(?=\s)'
                    $wt = $a -match '\s(?:--worktree|(?-i:-[A-Za-z]*W[A-Za-z]*))(?=\s)'
                    if ($staged -and -not $wt) { continue }
                }
                return $k
            }
        }
    }
    return $null
}
# "Ask" works only where a person answers the prompt (decision 44; planner, 6 Dec). Any other mode, a missing mode,
# or a headless/SDK run (CLAUDE_CODE_ENTRYPOINT sdk-*) blocks with the same reason.
$AskModes = @('default', 'acceptEdits', 'plan')

function Get-Leaf([string]$g) { return (($g -replace '\\', '/') -split '/')[-1] }
function Expand-Braces([string]$g) {   # one level: *.{json,config} -> *.json, *.config
    if ($g -match '^(.*)\{([^{}]*)\}(.*)$') { return @($Matches[2] -split ',' | ForEach-Object { "$($Matches[1])$_$($Matches[3])" }) }
    return @($g)
}
function Test-GlobHitsConfig([string]$g) {
    foreach ($e in (Expand-Braces (Get-Leaf $g))) { foreach ($s in $ConfigSamples) { if ($s -like $e) { return $true } } }
    return $false
}
function Test-SearchSafe([string[]]$Excl, [string[]]$Incl, [bool]$InclStrict) {
    # Safe if every config type is excluded ...
    $allExcluded = $true
    foreach ($s in $ConfigSamples) {
        $hit = $false
        foreach ($x in $Excl) { foreach ($e in (Expand-Braces (Get-Leaf $x))) { if ($s -like $e) { $hit = $true } } }
        if (-not $hit) { $allExcluded = $false }
    }
    if ($allExcluded) { return $true }
    # ... or the search is limited to files that can't be config files.
    if ($Incl.Count -eq 0) { return $false }
    foreach ($i in $Incl) {
        if ($InclStrict -and $i -notmatch '[\*\?\[]' -and -not (Test-Path -LiteralPath $i -PathType Leaf)) { return $false }  # git pathspec: a folder
        if (Test-GlobHitsConfig $i) { return $false }
    }
    return $true
}
function Split-Command([string]$s) {
    # Quote-aware split into segments at | ; && || and newlines. Tokens lose their quotes.
    $segs = @(); $cur = @(); $piped = $false
    $re = '(?:"[^"]*"|''[^'']*''|[^\s"''|;&])+|\|\||&&|[|;&]'
    foreach ($m in [regex]::Matches(($s -replace "`r?`n", ' ; '), $re)) {
        $t = $m.Value
        if ($t -in @('|', '||', '&&', ';', '&')) {
            if ($cur.Count) { $segs += [pscustomobject]@{ Tokens = $cur; Piped = $piped } }
            $cur = @(); $piped = ($t -eq '|')
        } else { $cur += ,($t -replace '["'']', '') ; if ($m.Value -match '\s') { $cur[-1] = $m.Value.Trim('"', "'") } }
    }
    if ($cur.Count) { $segs += [pscustomobject]@{ Tokens = $cur; Piped = $piped } }
    return $segs
}

# ---- Tokens that keep their quotes and position (used by the item 6 and 7 rules).
# A token is quoted strings and plain characters glued together; ( ) | ; & and newlines separate; < and > are their own tokens.
$TokenRe = '(?:"(?:[^"\\`]|[\\`][\s\S])*"|''[^'']*''|[^\s"''|;&()<>])+|\|\||&&|[|;&()\n]|[<>]+'
function Get-Segments([string]$s) {
    $segs = [System.Collections.Generic.List[object]]::new(); $cur = [System.Collections.Generic.List[object]]::new(); $piped = $false
    foreach ($m in [regex]::Matches($s, $TokenRe)) {
        if ($m.Value -match '^(\|\||&&|[|;&()\n])$') {
            if ($cur.Count) { $segs.Add([pscustomobject]@{ Tokens = $cur.ToArray(); Piped = $piped; OpenParen = ($m.Value -eq '(') }) }
            $cur.Clear(); $piped = ($m.Value -eq '|')
        } else { $cur.Add($m) }
    }
    if ($cur.Count) { $segs.Add([pscustomobject]@{ Tokens = $cur.ToArray(); Piped = $piped; OpenParen = $false }) }
    return $segs
}
function Get-Plain([string]$t) { return ($t -replace '["'']', '') }
function Get-Base([string]$t) { return ((Get-Leaf (Get-Plain $t)) -replace '(?i)\.exe$', '').ToLowerInvariant() }
# Literal text the shell passes on unchanged: one quoted string with nothing to expand, or a plain word with no
# wildcard, variable, escape, redirect or brace.
function Test-Literal([string]$t) {
    return ($t -match '^''[^'']*''$' -or $t -match '^"[^"$`\\]*"$' -or $t -match '^[A-Za-z0-9_.:%+=/^-]+$')
}

# ---- Item 7: commit messages and search patterns are text, not commands. Blank them before the
# name, kit-path and redirect checks. Only literal text is blanked (see Test-Literal), never a file name
# that exists, a redirect or a pattern read from a file.
function Get-PatternSpans([string]$s) {
    $spans = @()
    foreach ($seg in (Get-Segments $s)) {
        $tk = $seg.Tokens
        for ($i = 0; $i -lt $tk.Count; $i++) {
            $base = Get-Base $tk[$i].Value; $tool = $null; $start = $i + 1
            if ($base -in @('grep', 'egrep', 'fgrep', 'rg', 'findstr', 'select-string', 'sls')) { $tool = $base }
            elseif ($base -eq 'git') {
                $j = $i + 1
                while ($j -lt $tk.Count -and (Get-Plain $tk[$j].Value) -like '-*') { if ((Get-Plain $tk[$j].Value) -in @('-C', '-c')) { $j++ }; $j++ }
                if ($j -lt $tk.Count) {
                    $sub = Get-Plain $tk[$j].Value
                    if ($sub -eq 'grep') { $tool = 'git-grep'; $start = $j + 1 } elseif ($sub -in @('log', 'show')) { $tool = 'git-log'; $start = $j + 1 }
                }
            }
            if (-not $tool) { continue }
            $pats = @(); $patOpt = $false; $endOpts = $false
            $valueOpts = switch ($tool) {
                'rg'       { @('-A', '-B', '-C', '-m', '-g', '-t', '-T', '-j', '-M', '-E', '-r', '--glob', '--iglob', '--type', '--type-not', '--threads', '--max-columns', '--encoding', '--replace', '--max-count', '--max-depth', '--context', '--after-context', '--before-context') }
                'git-grep' { @('-A', '-B', '-C', '-m', '--max-depth', '--threads', '--max-count', '--context', '--after-context', '--before-context') }
                default    { @('-A', '-B', '-C', '-m', '-d', '-D', '--max-count', '--after-context', '--before-context', '--context', '--directories', '--devices', '--include', '--exclude', '--exclude-dir', '--exclude-from', '--label', '--binary-files') }
            }
            $psNamed = ($tool -in @('select-string', 'sls')) -and [bool]($tk | Where-Object { (Get-Plain $_.Value) -ieq '-Pattern' })
            for ($k = $start; $k -lt $tk.Count; $k++) {
                $m = $tk[$k]; $v = Get-Plain $m.Value; $next = if ($k + 1 -lt $tk.Count) { $tk[$k + 1] } else { $null }
                if ($v -match '^\d*[<>]') { $k++; continue }                                   # a redirect and its target
                if ($tool -eq 'git-log') {
                    if ($m.Value -cmatch '^-[SG](.+)$' -or $m.Value -match '^--grep=(.+)$') { $pats += [pscustomobject]@{ Index = $m.Index + $m.Value.Length - $Matches[1].Length; Value = $Matches[1] } }
                    elseif ($v -cmatch '^-[SG]$' -or $v -eq '--grep') { if ($next) { $pats += $next; $k++ } }
                    continue
                }
                if ($tool -eq 'findstr') {
                    if ($m.Value -match '^/c:(.+)$') { $pats += [pscustomobject]@{ Index = $m.Index + 3; Value = $Matches[1] }; $patOpt = $true }
                    elseif ($v -match '^/g:') { $patOpt = $true }
                    elseif ($v -notmatch '^/' -and -not $patOpt -and $pats.Count -eq 0) { $pats += $m; break }
                    continue
                }
                if ($tool -in @('select-string', 'sls')) {
                    if ($v -ieq '-Pattern') { if ($next) { $pats += $next; $k++ }; continue }
                    if ($v -in @('-Path', '-LiteralPath', '-Include', '-Exclude', '-Encoding', '-Context')) { $k++; continue }   # PowerShell: any case
                    if ($v -like '-*') { continue }
                    if (-not $psNamed -and $pats.Count -eq 0) { $pats += $m; break }
                    continue
                }
                if (-not $endOpts -and $v -eq '--') { $endOpts = $true; continue }
                if (-not $endOpts -and $v.Length -gt 1 -and $v.StartsWith('-')) {
                    if ($v -cin @('-e', '--regexp')) { $patOpt = $true; if ($next) { $pats += $next; $k++ }; continue }
                    if ($v -cin @('-f', '--file')) { $patOpt = $true; $k++; continue }
                    if ($v -match '^--(regexp|file)=' -or $v -cmatch '^-[ef].') { $patOpt = $true; continue }
                    if ($v -cmatch '^-[A-Za-z]+$' -and $v -cmatch '[ef]') {                     # -rne PATTERN, -rf FILE
                        $patOpt = $true; if ($v.EndsWith('e') -or $v.EndsWith('f')) { if ($v.EndsWith('e') -and $next) { $pats += $next }; $k++ }
                        continue
                    }
                    if ($v -cin $valueOpts) { $k++ }
                    continue
                }
                if (-not $patOpt -and $pats.Count -eq 0) { $pats += $m }
                break
            }
            foreach ($p in $pats) {
                if (-not (Test-Literal $p.Value)) { continue }
                $plain = Get-Plain $p.Value
                if ($plain -and $plain.IndexOfAny([IO.Path]::GetInvalidPathChars()) -lt 0 -and (Test-Path -LiteralPath $plain)) { continue }                   # it names a real file: keep it
                $spans += [pscustomobject]@{ Index = $p.Index; Length = $p.Value.Length }
            }
            break                                                                                # one search per segment
        }
    }
    return $spans
}
function Get-ScanText([string]$s) {
    $chars = $s.ToCharArray()
    foreach ($sp in (Get-PatternSpans $s)) { for ($i = $sp.Index; $i -lt $sp.Index + $sp.Length; $i++) { $chars[$i] = ' ' } }
    $t = -join $chars
    # git commit/tag/merge/stash -m '...' | -m "..." (nothing to expand) | -m "$(cat <<'EOF' ... EOF )" | -m @' ... '@
    $msgRe = "(?i)($GitWord$GitGlobal\s+(?:commit|tag|merge|stash|notes)\b[^;&|\n]*?\s(?:-[A-Za-z]*m|--message)(?:=|\s*))" +
             '(''[^'']*''|"[^"$`\\]*"|"\$\(cat\s+<<-?\s*''(\w+)''\r?\n([\s\S]*?)\r?\n\3\r?\n\s*\)"|@''\r?\n[\s\S]*?\r?\n''@)'
    for ($n = 0; $n -lt 20; $n++) {
        $before = $t
        $t = [regex]::Replace($t, $msgRe, {
            param($m)
            if ($m.Groups[3].Success -and (@($m.Groups[4].Value -split "`r?`n" | ForEach-Object { $_.TrimStart("`t") }) -contains $m.Groups[3].Value)) { return $m.Value }  # heredoc ends early
            return $m.Groups[1].Value + "''"
        })
        if ($t -eq $before) { break }
    }
    return $t
}

# ---- Item 6: what a file list could contain. Each listing command adds its name filters, or '*' if it has none.
function Get-ListFilters([string]$s) {
    $f = @()
    foreach ($seg in (Get-Segments $s)) {
        $tk = $seg.Tokens
        for ($i = 0; $i -lt $tk.Count; $i++) {
            $base = Get-Base $tk[$i].Value
            $rest = @(); if ($i + 1 -lt $tk.Count) { $rest = @($tk[($i + 1)..($tk.Count - 1)] | ForEach-Object { Get-Plain $_.Value }) }
            if ($base -eq 'find') {
                $names = @(); for ($k = 0; $k -lt $rest.Count - 1; $k++) { if ($rest[$k] -cin @('-name', '-iname')) { $names += $rest[$k + 1] } }
                if ($names.Count -eq 0 -or ($rest -contains '-not') -or ($rest -contains '!')) { $f += '*' } else { $f += $names }
                break
            }
            if ($base -in @('ls', 'dir', 'gci', 'get-childitem', 'gi', 'get-item')) {
                $names = @()
                for ($k = 0; $k -lt $rest.Count; $k++) {
                    if ($rest[$k] -in @('-Filter', '-Include', '-Path', '-LiteralPath') -and $k + 1 -lt $rest.Count) { $names += @($rest[$k + 1] -split ','); $k++ }
                    elseif ($rest[$k] -notlike '-*' -and $rest[$k] -match '[\*\?\[]') { $names += $rest[$k] }
                }
                if ($names.Count -eq 0 -or ($names | Where-Object { $_ -notmatch '[\*\?\[]' })) { $f += '*' } else { $f += $names }
                break
            }
            if ($base -eq 'git' -and $rest.Count -and $rest[0] -eq 'ls-files') {
                $names = @($rest | Select-Object -Skip 1 | Where-Object { $_ -notlike '-*' })
                if ($names.Count -eq 0 -or ($names | Where-Object { $_ -notmatch '[\*\?\[]' -and -not (Test-Path -LiteralPath $_ -PathType Leaf) })) { $f += '*' } else { $f += $names }
                break
            }
            if ($base -eq 'for' -and $rest.Count -gt 1 -and $rest[1] -eq 'in') {
                foreach ($w in ($rest | Select-Object -Skip 2)) { if ($w -eq 'do') { break }; if ($w -match '[$`]') { $f += '*' } else { $f += $w } }
                break
            }
        }
    }
    return $f
}
$Readers = @('cat', 'head', 'tail', 'wc', 'less', 'more', 'strings', 'iconv', 'type', 'gc', 'get-content', 'nl', 'tac', 'od', 'xxd', 'hexdump',
             'base64', 'sed', 'awk', 'cut', 'sort', 'uniq', 'paste', 'diff', 'cmp', 'bat', 'jq', 'cp', 'copy', 'copy-item', 'rsync', 'tar', 'zip',
             '7z', 'compress-archive', 'import-csv')
# An argument the shell expands ($x, `cmd`; not inside single quotes), skipping the value of a one-letter option (head -n $N).
function Test-ExpandedArg($Tokens) {
    for ($k = 0; $k -lt $Tokens.Count; $k++) {
        $v = $Tokens[$k].Value
        if ($v -cmatch '^-[A-Za-z]$') { $k++; continue }
        if (($v -replace '''[^'']*''', '') -match '[$`]') { return $true }
    }
    return $false
}
$PsPipeReaders = @('cat', 'type', 'gc', 'get-content', 'copy', 'copy-item', 'import-csv')
function Test-UnsafeRead([string]$s, [string]$Tool) {
    foreach ($seg in (Get-Segments $s)) {
        $tk = $seg.Tokens
        for ($i = 0; $i -lt $tk.Count; $i++) {
            $base = Get-Base $tk[$i].Value
            if ($base -notin $Readers) { continue }
            $before = @(); if ($i -gt 0) { $before = @($tk[0..($i - 1)] | ForEach-Object { Get-Plain $_.Value }) }
            $args_ = @(); if ($i + 1 -lt $tk.Count) { $args_ = @($tk[($i + 1)..($tk.Count - 1)]) }
            # It reads a list it can't see: from xargs / find -exec, a $(...) or variable, or a PowerShell pipe.
            $hidden = ($before -contains 'xargs') -or [bool]($before | Where-Object { $_ -match '^-(exec|execdir|ok|okdir)$' }) -or
                      $seg.OpenParen -or (Test-ExpandedArg $args_) -or
                      ($Tool -eq 'PowerShell' -and $seg.Piped -and $base -in $PsPipeReaders)
            if ($hidden) {
                $lists = @(Get-ListFilters $s)
                if ($lists.Count -eq 0) { return $true }
                foreach ($l in $lists) { if (Test-GlobHitsConfig $l) { return $true } }
            }
            foreach ($a in $args_) {
                $v = Get-Plain $a.Value
                if ($v -notlike '-*' -and $v -match '[\*\?\[]|\{[^}]*,' -and (Test-GlobHitsConfig $v)) { return $true }
            }
            break
        }
    }
    return $false
}

function Test-UnsafeSearch([string]$s, [int]$Depth = 0) {
    if ($Depth -gt 3) { return $true }
    $psRecurse = $s -match '(?i)\s-Recurse\b|\bgci\s+-r\b|\bls\s+-R\b'
    foreach ($seg in (Split-Command $s)) {
        $tk = @($seg.Tokens)
        for ($i = 0; $i -lt $tk.Count; $i++) {
            $t = [string]$tk[$i]
            if ($t -match '\s' -and $t -match '(?i)\b(grep|rg|findstr|select-string|sls)\b') {
                if (Test-UnsafeSearch $t ($Depth + 1)) { return $true }
                continue
            }
            $base = ((Get-Leaf $t) -replace '(?i)\.exe$', '').ToLowerInvariant()
            $tool = $null; $start = $i + 1
            if ($base -in @('grep', 'egrep', 'fgrep', 'rg', 'findstr', 'select-string', 'sls')) { $tool = $base }
            elseif ($base -eq 'git') {
                $j = $i + 1
                while ($j -lt $tk.Count -and ($tk[$j] -like '-*')) { if ($tk[$j] -in @('-C', '-c')) { $j++ }; $j++ }
                if ($j -lt $tk.Count -and $tk[$j] -eq 'grep') { $tool = 'git-grep'; $start = $j + 1 }
            }
            if (-not $tool) { continue }
            $before = @($tk[0..([Math]::Max(0, $i - 1))])
            $external = ($i -gt 0) -and (($before -contains 'xargs') -or ($before -match '^-exec(dir)?$'))
            $excl = @(); $incl = @(); $pos = @(); $recursive = $false; $patGiven = $false; $afterDD = $false
            $a = @(); if ($start -lt $tk.Count) { $a = @($tk[$start..($tk.Count - 1)]) }
            for ($k = 0; $k -lt $a.Count; $k++) {
                $x = [string]$a[$k]; $next = if ($k + 1 -lt $a.Count) { [string]$a[$k + 1] } else { '' }
                if ($tool -eq 'git-grep' -and $afterDD) {
                    if ($x -match '^:(!|\^)(.*)$') { $excl += $Matches[2] } elseif ($x -match '^:\(exclude\)(.*)$') { $excl += $Matches[1] }
                    else { $incl += $x; $pos += $x }
                    continue
                }
                if ($tool -in @('grep', 'egrep', 'fgrep') -and $x -cin @('-M', '-j', '-t', '-T')) { continue }   # flags in grep; they take a value only in rg
                switch -Regex -CaseSensitive ($x) {
                    '^--$' { $afterDD = $true; continue }
                    '^--exclude=(.+)$' { $excl += $Matches[1]; continue }
                    '^--exclude$' { $excl += $next; $k++; continue }
                    '^--include=(.+)$' { $incl += $Matches[1]; continue }
                    '^--include$' { $incl += $next; $k++; continue }
                    '^--exclude-dir(=.*)?$' { if ($x -notmatch '=') { $k++ }; continue }
                    '^(-g|--glob|--iglob)$' { if ($next.StartsWith('!')) { $excl += $next.Substring(1) } else { $incl += $next }; $k++; continue }
                    '^--i?glob=(.+)$' { $v = $Matches[1]; if ($v.StartsWith('!')) { $excl += $v.Substring(1) } else { $incl += $v }; continue }
                    '^(-e|--regexp|-f|--file|(?i:-Pattern))$' { $patGiven = $true; $k++; continue }
                    '^(--regexp|--file)=' { $patGiven = $true; continue }
                    '^(?i:-Path|-LiteralPath)$' { $pos += $next; $k++; continue }
                    '^(?i:-Include)$' { $incl += @($next -split ','); $k++; continue }
                    '^(?i:-Exclude)$' { $excl += @($next -split ','); $k++; continue }
                    '^(-A|-B|-C|-m|-M|-j|-t|-T|-d|--type|--type-not|--max-depth|--max-count|--encoding|--threads|--directories|--replace)$' {
                        if ($tool -match 'grep$' -and $x -eq '-d' -and $next -eq 'recurse') { $recursive = $true }
                        if ($tool -eq 'rg' -and $x -eq '-r') { }   # rg -r is --replace (handled below)
                        $k++; continue
                    }
                    '^(--recursive|--dereference-recursive|--directories=recurse)$' { $recursive = $true; continue }
                    '^/[sS]$' { if ($tool -eq 'findstr') { $recursive = $true }; continue }
                    '^-' {
                        if ($tool -in @('grep', 'egrep', 'fgrep') -and $x -cmatch '^-[A-Za-z]*[rR][A-Za-z]*$') { $recursive = $true }
                        if ($tool -eq 'rg' -and $x -eq '-r') { $k++ }
                        continue
                    }
                    '^/' { if ($tool -eq 'findstr') { continue } }
                    default { $pos += $x }
                }
                if ($x -match '^/' -and $tool -ne 'findstr') { $pos += $x }
            }
            if (-not $patGiven -and $tool -ne 'select-string' -and $tool -ne 'sls' -and $pos.Count -gt 0 -and -not ($tool -eq 'git-grep' -and $afterDD -and $pos.Count -eq $incl.Count)) {
                $pos = @($pos | Select-Object -Skip 1)            # first positional is the pattern
            }
            if ($tool -eq 'git-grep') { $pos = @($pos | Where-Object { $incl -contains $_ -or (Test-Path -LiteralPath $_) }) }  # drop revisions
            if ($tool -in @('select-string', 'sls')) { $recursive = $psRecurse -and $seg.Piped; $incl += $pos | Where-Object { $_ -match '[\*\?]' } }
            if ($external) { $incl += @(Get-ListFilters $s) }                                      # the file list it is fed

            $tree = $recursive -or $external -or ($tool -in @('rg', 'git-grep'))
            if ($tool -eq 'rg' -and $pos.Count -eq 0 -and $seg.Piped) { $tree = $false }            # rg reading a pipe
            if ($tree -and -not $external -and $pos.Count -gt 0 -and -not ($pos | Where-Object { $_ -match '[\*\?\[]' -or -not (Test-Path -LiteralPath $_ -PathType Leaf) })) {
                $tree = $false                                                                       # only named files
            }
            $wild = [bool]($pos | Where-Object { $_ -match '[\*\?\[]' -and (Test-GlobHitsConfig $_) })
            if (($tree -or $wild) -and -not (Test-SearchSafe $excl $incl ($tool -eq 'git-grep'))) { return $true }
            break                                                                                    # one search per segment
        }
    }
    return $false
}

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
        foreach ($k in @('command', 'file_path', 'notebook_path', 'path', 'glob')) { $in[$k] = Get-Text $r @('tool_input', $k) }
        return [pscustomobject]@{ tool_name = (Get-Text $r 'tool_name'); cwd = (Get-Text $r 'cwd'); session_id = (Get-Text $r 'session_id')
                                  tool_use_id = (Get-Text $r 'tool_use_id'); permission_mode = (Get-Text $r 'permission_mode'); tool_input = [pscustomobject]$in }
    }
    $r = $raw | ConvertFrom-Json
    function Get-Str($v) { if ($v -is [string]) { return $v }; return $null }
    foreach ($k in @('command', 'file_path', 'notebook_path', 'path', 'glob')) { $v = $null; if ($r.tool_input) { $v = $r.tool_input.$k }; $in[$k] = Get-Str $v }
    return [pscustomobject]@{ tool_name = (Get-Str $r.tool_name); cwd = (Get-Str $r.cwd); session_id = (Get-Str $r.session_id)
                              tool_use_id = (Get-Str $r.tool_use_id); permission_mode = (Get-Str $r.permission_mode); tool_input = [pscustomobject]$in }
}

try {
    $evt = Read-HookInput
    $cmd = [string]$evt.tool_input.command
    if (-not $cmd) { throw 'no command in tool input' }
    $tool = [string]$evt.tool_name
    $proj = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { [string]$evt.cwd }
    if (-not $proj) { throw 'no project directory' }
    if ($evt.cwd -and (Test-Path -LiteralPath ([string]$evt.cwd))) { Set-Location -LiteralPath ([string]$evt.cwd) }

    $script:branchState = $null
    function Test-ProtectedBranch {
        if ($null -eq $script:branchState) {
            $ErrorActionPreference = 'Continue'          # 5.1: git's stderr would otherwise stop the script (local to this function)
            $b = & git -C $proj symbolic-ref --short -q HEAD 2>$null
            $code = $LASTEXITCODE
            $ErrorActionPreference = 'Stop'
            if ($code -eq 1) { $b = '' }                   # detached HEAD: treated as protected
            elseif ($code -ne 0) { throw 'git failed' }
            $script:branchState = ($b -eq '') -or ([string]$b -match "(?i)$ProtectedBranch")
        }
        return $script:branchState
    }

    # git in the project folder; a failure throws, so the guard blocks (fail closed). Returns the output lines.
    function Invoke-Git([string[]]$GitArgs, [int[]]$OkCodes = @(0)) {
        $ErrorActionPreference = 'Continue'
        $o = @(& git -C $proj @GitArgs 2>$null)
        $code = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        if ($OkCodes -notcontains $code) { throw 'git failed' }
        return [pscustomobject]@{ Lines = $o; Code = $code }
    }
    # What a destructive command would lose (counts only: never a path, a branch name or the command) and a safer option.
    function Get-DestructiveReason([string]$Kind) {
        $st = @((Invoke-Git @('status', '--porcelain', '--untracked-files=all')).Lines | Where-Object { $_ })
        $untracked = @($st | Where-Object { $_.StartsWith('??') }).Count
        $changed = $st.Count - $untracked
        $here = "This repo has $changed file(s) with uncommitted changes and $untracked untracked file(s)."
        $r = switch ($Kind) {
            'clean'    { "git clean deletes untracked files for good (with -x also ignored ones). $here Safer: git clean -n lists them first, or git stash push -u keeps them." }
            'stash'    {
                $n = @((Invoke-Git @('stash', 'list')).Lines | Where-Object { $_ }).Count
                "This deletes stashed work ($n stash entr$(if ($n -eq 1) { 'y' } else { 'ies' }) now), which is on no branch and hard to get back. Safer: git stash branch <new-branch> keeps it on a branch."
            }
            'branch'   {
                $merged = 'could not be checked'
                $bm = [regex]::Match($flatAll, "(?i)$GitPre(branch\b[^;&|\n]*)")
                $names = @(($bm.Groups[1].Value -split '\s+') | Select-Object -Skip 1 | Where-Object { $_ -and -not $_.StartsWith('-') })
                if ($bm.Success -and $bm.Value -notmatch '\s-C\s*\S' -and $names.Count -eq 1 -and $names[0] -match '^[\w./-]+$' -and $names[0] -notmatch '\.\.') {
                    $mb = Invoke-Git @('merge-base', '--is-ancestor', "refs/heads/$($names[0])", 'HEAD') @(0, 1, 128)
                    $merged = switch ($mb.Code) { 0 { 'is merged into the current branch, so no commits are lost' } 1 { 'is NOT merged into the current branch: its unmerged commits would be lost' } default { 'could not be checked (no such local branch)' } }
                }
                "git branch -D deletes a branch even if its commits are merged nowhere. The branch you named $merged. Safer: git branch -d, which refuses to delete unmerged work."
            }
            'worktree' { 'git worktree remove --force deletes the worktree folder even when it has uncommitted or untracked files. Safer: run it without --force, which refuses when there are changes.' }
            'delete'   { "A recursive delete removes a whole folder, including any uncommitted or untracked files in it. $here Safer: delete the named files instead of the folder, or git stash push -u first." }
            default    { "This command throws away uncommitted changes. $here Safer: git stash push -u first (git stash pop brings the work back)." }
        }
        return "[kit] destructive: $r"
    }

    # The command with commit messages and search patterns blanked (item 7), and with quotes and escapes removed.
    $scan = Get-ScanText $cmd
    $flat = $scan -replace '["''`]', ''
    $flatAll = $flat -replace '\\', ''
    $writes = $scan -match $WriteVerb
    $destructive = Get-DestructiveKind @($scan, $flat, $flatAll)

    # RULE database
    if ($cmd -match $DbTool -and -not ($cmd -match $PlainSearch -and $cmd -notmatch $Chained)) {
        Stop-Call 'database' 'Claude never connects to a database. Write the SQL in your reply for the developer to review and run.'
    }
    # RULE packages
    if ($cmd -match $Package) {
        Stop-Call 'packages' 'package versions are not changed by Claude. Report it with /compat-check; Ketan decides.'
    }
    # RULE config (names)
    foreach ($t in @($scan, $flat, $flatAll)) {
        if ([regex]::Replace($t, $ExclusionText, ' ') -match $SecretFile) { Stop-Call 'config' $ConfigMsg }
    }
    # RULE config (reads)
    if (Test-UnsafeRead $scan $tool) { Stop-Call 'config' $ReadMsg }
    # RULE config (searches)
    if (Test-UnsafeSearch $cmd) { Stop-Call 'config' $SearchMsg }

    # RULE push-force / push-protected
    foreach ($text in @($cmd, $flatAll)) {
        foreach ($m in [regex]::Matches($text, $GitPush)) {
            $tokens = @(($m.Groups[1].Value -replace '["''`]', ' ') -split '\s+' | Where-Object { $_ })
            if ($tokens | Where-Object { $_ -match '[$%(){}*?]' }) { Stop-Call 'git-indirect' $IndirectMsg }
            $flags  = @($tokens | Where-Object { $_.StartsWith('-') })
            $pos    = @($tokens | Where-Object { -not $_.StartsWith('-') })
            foreach ($f in $flags) {
                if ($f -match '^--(force|force-with-lease|force-if-includes|mirror)(=|$)' -or $f -cmatch '^-[A-Za-z]*f[A-Za-z]*$') {
                    Stop-Call 'push-force' 'Claude never force-pushes. Say what needs pushing; the developer decides.'
                }
            }
            $protectedMsg = 'Claude never pushes to main, Development, QA, Staging or Production. Push a feature branch and open a pull request.'
            if ($flags -contains '--all') { Stop-Call 'push-protected' $protectedMsg }
            $needCurrent = ($pos.Count -le 1)                  # no refspec: pushes the current branch
            foreach ($p in $pos) {
                if ($p.StartsWith('+')) { Stop-Call 'push-force' 'Claude never force-pushes. Say what needs pushing; the developer decides.' }
                foreach ($part in ($p -split ':')) {
                    $ref = $part -replace '^refs/heads/', ''
                    if ($ref -match "(?i)$ProtectedBranch") { Stop-Call 'push-protected' $protectedMsg }
                    if ($ref -ieq 'HEAD' -or $ref -eq '@') { $needCurrent = $true }
                }
            }
            if ($needCurrent -and (Test-ProtectedBranch)) { Stop-Call 'push-protected' $protectedMsg }
        }
    }

    # RULE git-config
    if ($cmd -match $GitConfigSet -or $flat -match $GitConfigSet -or ($writes -and $scan -match $GitConfigFile)) {
        Stop-Call 'git-config' 'Claude does not change git aliases, includes or push settings: they can hide a push. Ask the developer.'
    }
    # RULE git-pager
    if ($cmd -match $GitGrepPager -or $flat -match $GitGrepPager) {
        Stop-Call 'git-pager' 'git grep -O (also -nO..., --open-files-in-pager, --op...) runs another program, so it is blocked. Search without it: git grep -n ... -- ''*.cs''.'
    }
    # RULE git-indirect
    if ($scan -match $GitIndirect -or ($scan -match $ShellAliasDef -and $flatAll -match '(?i)\bpush\b')) {
        Stop-Call 'git-indirect' $IndirectMsg
    }
    # RULE kit-files
    if ($writes -and $scan -match $KitPath) {
        Stop-Call 'kit-files' '.claude/ and eval/ change only through a reviewed pull request. Put the proposed change in your reply.'
    }
    # RULE protected-branch
    if (($writes -or $destructive -or $cmd -match $CommitLike) -and (Test-ProtectedBranch)) {
        Stop-Call 'protected-branch' 'this branch is protected. Create a feature branch first: git switch -c <name>'
    }
    # RULE run-option
    if ($scan -match $RunOption -or $flat -match $RunOption -or $flatAll -match $RunOption) {
        Stop-Call 'run-option' 'this option makes the command run another program or write a file, which the allow list does not expect, so it is blocked. Run the command without it (print to the screen instead of --output/-o; no --pre, --ext-diff, --textconv, pager, editor or -c program settings). If the developer needs it, they run it themselves.'
    }
    # RULE destructive
    if ($destructive) {
        $reason = Get-DestructiveReason $destructive
        $mode = [string]$evt.permission_mode
        if ($AskModes -ccontains $mode -and [string]$env:CLAUDE_CODE_ENTRYPOINT -notmatch '^sdk') {
            $reason += ' Tell the developer exactly what will be lost, and run it only if they agree.'
            $json = '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"' + ($reason -replace '\\', '\\' -replace '"', '\"') + '"}}'
            [Console]::Out.Write($json)
            exit 0
        }
        [Console]::Error.WriteLine("$reason In this mode the kit can't ask the developer first, so it is blocked. Tell the developer what would be lost; they can run it themselves, or approve it in a session in default mode.")
        exit 2
    }
    exit 0
}
catch {
    [Console]::Error.WriteLine('[kit] guard-error: the command guard could not check this call, so it is blocked (the kit blocks when it is unsure). Next: tell the user; check that git is on PATH, and see .claude/docs/install.md (Requirements). Do not retry or work around it.')
    exit 2
}
