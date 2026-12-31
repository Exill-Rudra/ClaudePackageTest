# PreToolUse guard for shell commands (Bash, PowerShell).
# Reads the hook JSON from stdin. Exit 0 = no objection (the permission rules still apply).
# Exit 2 = blocked; the stderr line is shown to Claude.
# Matches command TEXT only: a differently worded command can get past it (see .claude/docs/install.md).
# v0.2: no check runs after the command; a kit change that gets past these rules is reported by stop-check.ps1.
# Fail closed: any unexpected error exits 2. Never prints the command, file contents or values.
#
# Rule ([kit] tag)        line  what it blocks
#   kit-script-allow       947   ALLOWS (no prompt) the kit's read-only scripts phx-find, sql-refs, pricing-copies by relative or in-repo absolute path
#   database               1023   a database tool, also behind a wrapper
#   packages               1027  adding, removing or updating a package
#   config (names)         1031  a config file named in the command
#   config (reads)         1035  a reader given a wildcard or a file list that could include a config file
#   config (searches)      1037  a search over a folder or the whole repo
#   database (code)        1039  K4f: inline code that opens a database connection (SqlConnection, pyodbc ...)
#   network                1041  K4f: curl, wget, Invoke-WebRequest, scp, ssh ..., upload code, git remote add/set-url
#   push-force/-protected  1046  force pushes (any abbreviation); pushes to protected branches; K4f: a push to a URL
#   git-config             1075  defining git aliases, includes or push settings (they can hide a push)
#   git-pager              1079  git grep -O, -nO<cmd>, --open-files-in-pager and its abbreviations (runs another program)
#   git-indirect           1083  a git subcommand or push target hidden in a variable, quotes, alias or function
#   kit-files              1087  a shell write into .claude/ or eval/
#   released-script        1091  K4f: a shell write that names PhoenixRepository/Assets/DB/ or a released script
#   protected-branch       1093  a write, commit or destructive command while on a protected branch or a detached HEAD
#   run-option             1097  an option that runs a program or writes a file (see the note under the table)
#   secret-search          1108  K4f: a search whose pattern looks for a password, key, token or connection string
#   script-file            1117  K4f: running a script whose text connects to a database or sends data out (tag database/network)
#   unparseable            1143  ASKS (like destructive) when the command can't be split; blocked on a protected branch or headless
#   destructive            1148  ASKS first on a feature branch in default/acceptEdits/plan mode (see the note); else blocked
# Notes: run-option = git --output/--ext-diff/--textconv and abbreviations, -c program settings, editor/pager
# variables set in any form, rg --pre, iconv -o/--output. destructive = any git reset but --soft/--mixed/-q/--no-refresh/paths,
# clean unless -n, checkout --/./-f, restore, stash drop/clear, branch -D, switch -f, worktree remove --force,
# recursive deletes (abbreviated options too); blocked in any other mode, headless, and on a protected branch.
# 16d: every rule checks the whole command, each nested script and each simple command (Get-CommandParts), so a
# command after ; & | && || ) } or a newline, or inside ( ), $( ), backticks, { }, sh -c '...' or behind a wrapper
# (env, xargs, sudo, timeout ...) is checked like a command on its own. Blocking wins over asking, asking over allowing.
# Each line number points at a "# RULE" marker below; tests/run-tests.ps1 checks that they match.
# After changing a rule run: pwsh -NoProfile -File .claude/hooks/tests/run-tests.ps1

$ErrorActionPreference = 'Stop'

# .NET and engine calls instead of Test-Path, Split-Path, Set-Location, Get-Location and Select-Object: those cmdlets
# load a module, about 0.2 s on every call of this hook (measured 10 Dec). Relative paths resolve against the
# session's folder (set below from the hook input), as Test-Path did; a leading ~ means the home folder.
# v0.7.7: the session's folder is kept in $script:Here, not set with SessionState.SetLocation: on a WSL /mnt/c path that
# one call cost about 0.3 s per shell command (median, time-hooks.ps1; up to 0.7 s under load), 16 ms elsewhere.
$script:Here = $ExecutionContext.SessionState.Path.CurrentLocation.ProviderPath
function Get-Here { return $script:Here }
function Resolve-ArgPath([string]$P) {
    if ($P -eq '~' -or $P.StartsWith('~/') -or $P.StartsWith('~\')) { $h = if ($env:HOME) { $env:HOME } else { $env:USERPROFILE }; $P = $h + $P.Substring(1) }
    return [IO.Path]::Combine((Get-Here), $P)
}
function Test-Leaf([string]$P) { if (-not $P) { return $false }; try { return [IO.File]::Exists((Resolve-ArgPath $P)) } catch { return $false } }
function Test-AnyPath([string]$P) { if (-not $P) { return $false }; try { $f = Resolve-ArgPath $P; return ([IO.File]::Exists($f) -or [IO.Directory]::Exists($f)) } catch { return $false } }
function Skip-First($Items, [int]$N) { $a = @($Items); if ($a.Count -le $N) { return }; return $a[$N..($a.Count - 1)] }
function Stop-Call([string]$Rule, [string]$Message) {
    [Console]::Error.WriteLine("[kit] ${Rule}: $Message")
    exit 2
}

# Protected: main, Development, QA, Staging, Staging/*, Production, Production/* (any case). Detached HEAD too.
$ProtectedBranch = '^(main|development|qa|staging|staging/.+|production|production/.+)$'

# A git call: "git" or "git.exe" (any folder, optionally quoted), then global options such as -C <dir> or -c <key=value>.
# 16d: the options that take a separate value (--git-dir <d>, --work-tree, --namespace, --super-prefix, --exec-path,
# --config-env) are matched with and without it; the regex tries both readings, so neither can hide the subcommand.
$GitWord   = '(?<![\w.-])git(?:\.exe)?["'']?'
$GitQv     = '(?:"[^"]*"|''[^'']*''|\S+)'
$GitGlobal = "(?:\s+(?:-C\s*$GitQv|-c\s*$GitQv|--(?:git-dir|work-tree|namespace|super-prefix|exec-path|config-env)(?:=$GitQv|\s+$GitQv)|--[\w-]+(?:=$GitQv)?|-[pP]))*"
# The same options for the word-by-word checks (search patterns, config searches): these take the next word as a value.
$GitValueOpts = @('-C', '-c', '--git-dir', '--work-tree', '--namespace', '--super-prefix', '--config-env')
[regex]::CacheSize = 128   # the rules run once per part of a command (16d): keep their compiled regexes

# A database tool named anywhere, including behind wrappers (bash -c, env, xargs, $(...)).
$DbTool = '(?i)(?<![\w.-])(sqlcmd|invoke-sqlcmd|bcp|osql|dotnet[\s-]+ef)(?![\w-])'
# K4f: code that opens a database connection, inline (pwsh -c, python -c, node -e) or in a script Claude runs.
# Checked on the text with search patterns and commit messages blanked, so git grep -n SqlConnection still runs.
$DbCode = '(?i)(?<![\w-])(?:sqlconnection|sqlclient|sqlcommand|sqldataadapter|odbcconnection|oledbconnection|system\.data\.odbc|pyodbc|pymssql|sqlalchemy|mssql|tedious|invoke-dbaquery|dbatools)(?![\w-])'
# A connection string, looked for only inside a script file Claude is about to run.
$ConnString = '(?i)(?:server|data\s+source|initial\s+catalog|database)\s*=[^;\r\n]*;'
# K4f: tools and code that send data to another computer. git push to a URL and git remote add/set-url are in the
# push rule and below. A name glued to a dot (curl.md) is a file, not the tool.
$NetTool = '(?i)(?<![\w.$-])(?:curl|wget|nc|ncat|netcat|socat|scp|sftp|ftp|tftp|telnet|ssh|rsync|invoke-webrequest|invoke-restmethod|iwr|irm|start-bitstransfer|bitsadmin|certutil)(?:\.exe)?(?![\w.-])'
$NetCode = '(?i)net\.webclient|webclient\]|net\.http\.httpclient|httpclient\]|\[(?:system\.)?net\.(?:http)?webrequest\]|system\.net\.sockets|\.(?:download|upload)(?:string|file|data)(?:async)?\s*\(|urllib|http\.client|import\s+requests|requests\.(?:get|post|put|patch)\s*\(|(?<![\w.])fetch\s*\(|https?\.request\s*\(|xmlhttprequest|new-object\s+(?:system\.)?net\.'
$GitRemoteSet = "(?i)$GitWord$GitGlobal\s+remote\s+(?:add|set-url)\b"
$NetMsg = 'Claude sends nothing to another computer (curl, wget, Invoke-WebRequest, scp, ssh, code that uploads, a push to a URL, a new git remote). Put what is needed in your reply; if the developer wants it sent, they do it themselves.'
$DbMsg = 'Claude never connects to a database. Write the SQL in your reply for the developer to review and run.'
# K4f/K4h: a search PATTERN aimed at a secret VALUE is blocked (the matches would print it). A bare field name such as
# Password (users, company email and Sage settings are normal code) ASKS the developer instead. Only the pattern is checked.
$SecretValue = '(?i)pass(?:word|wd)?(?:\\\w|[^\w=:]){0,10}[=:]|pwd(?:\\\w|[^\w=:]){0,10}[=:]|connection\s*string|connstr|api[_-]?key(?:\\\w|[^\w=:]){0,10}[=:]|private[_ -]?key|access[_-]?(?:key|token)|auth[_-]?token|client[_-]?secret|secret(?:\\\w|[^\w=:]){0,10}[=:]|bearer|networkcredential|sharedaccess|accountkey|begin.{0,20}private|user\s*id\s*=|(?<![a-z])uid\s*=|(?<![a-z])server\s*=|data\s+source\s*='
$SecretWord = '(?i)passw|(?<![a-z])pwd(?![a-z])|secret|credential|api[_-]?key'
$SecretSearchMsg = 'Claude does not search for password, key, token or connection-string VALUES: the matches would print them. Search for the class, method or setting name instead. If you find a secret in the code, tell the developer the file and line only, never the value.'
$SecretAskMsg = 'this search looks for password or secret fields, and a match can show a secret value. Allow it if you need those lines; Claude must never repeat a value it sees.'
# K4h: a redirect or tee into a temporary folder (or /dev/null) is not a write to the repo: reading on a protected
# branch through a temp copy (iconv 1_DBObjects.sql > /tmp/db.sql) runs. A path with .. is never treated as temporary.
$TempWrite = '(?i)(?:(?<![0-9&>])\d?>>?|\btee\b(?:\s+-a)?)\s*["'']?(?:/tmp/|/var/tmp/|\$\{?TMPDIR\}?[/\\]|\$\{?TMP\}?[/\\]|\$env:TE?MP[/\\]|%TE?MP%[/\\])(?![^\s;&|<>"'']*\.\.)[^\s;&|<>"'']*["'']?'
# K4f: the released database scripts are never changed from the shell either (guard-paths blocks the file tools).
$ReleasedScript = '(?i)PhoenixRepository[/\\]+Assets[/\\]+DB(?:[/\\]|(?=["''\s]|$))|(?<![\w.-])(?:1_DBObjects\.sql|2_DBObjects\.Log\.SQL|3\.1\.DataSeed_MasterDB\.sql|3\.2_DataSeed\.sql)(?![\w.-])'
$ReleasedMsg = 'the database scripts in PhoenixRepository/Assets/DB/ are never changed, and Claude writes nothing there from the shell. Draft a NEW upgrade script in your reply (upgrade-script skill); read 1_DBObjects.sql with sql-refs.ps1.'
# K4f: a script file run by an interpreter or as ./x: its text is read and checked for database and network code.
$ScriptRunner = '(?i)(?<![\w.-])(?:pwsh|powershell|python[23]?|py|node|ruby|perl|bash|sh|zsh|dotnet-script|csi|cmd|start-process|invoke-expression|iex)(?:\.exe)?(?![\w.-])|(?:^|[\s;&|(])(?:[.&]\s+|\.{1,2}[/\\])'
$ScriptFile = '(?i)[^\s"''`;&|<>()]+\.(?:ps1|psm1|py|js|mjs|cjs|ts|rb|pl|sh|bash|csx|cmd|bat)(?![\w.-])'
# A single search command with no pipe, separator or substitution: it only reads code.
$PlainSearch = '(?i)^\s*(git\s+grep|grep|egrep|fgrep|rg|select-string|findstr)\b'
$Chained = '[;&|`\n]|\$\('
$Package = '(?i)\bdotnet\s+(add|remove)\b[^;&|\n]*\bpackage\b|\bdotnet\s+package\s+(add|remove|update)\b|\bnuget(\.exe)?\s+(install|update|delete)\b|\b(install|update|uninstall)-package\b'
$SecretFile = '(?i)appsettings|(?<![\w-])(app|nuget)\.config\b|\.pubxml\b|\.pfx\b|publishsettings'
$GitPush = "(?i)$GitWord$GitGlobal\s+(?:push|send-pack|subtree\s+push)\b([^;&|\n)<>]*)"
$WriteVerb = '(?i)\bsed\b[^;&|\n]*\s-[A-Za-z]*i|\btee\b|(?<![0-9&>])>>?(?![&>])(?!\s*/dev/null)|\b(mv|cp|rm|rmdir|mkdir|touch|truncate|dd|ln)\b|\b(set-content|add-content|out-file|clear-content|new-item|remove-item|move-item|copy-item|rename-item)\b' +
             '|(?<![\w-])--output(?:=|\s)' +                                                                 # git diff --output=<file> and similar
             "|$GitWord$GitGlobal\s+(?:restore\b|rm\b|mv\b|clean\b|reset\b[^;&|\n]*--hard\b|checkout\b[^;&|\n]*\s--(?:\s|$)|checkout\s+\.(?:\s|$))"
# .claude as a whole word (also before ) ; | and quotes), not ~/.claude or $HOME/.claude (K4b); eval/ with a slash, or eval at the end of a list.
$KitPath = '(?i)(?<![\w.-])(?<!(?:~|\$HOME|\$\{HOME\}|\$env:USERPROFILE)[/\\])\.claude(?![\w.-])|(?<![\w.-])eval(?:[/\\]|(?=\s*(?:$|[;&|)"''])))'
$CommitLike = "(?i)$GitWord$GitGlobal\s+(commit|merge|cherry-pick|revert|am|rebase)(?!-(?:base|tree|graph)\b)\b"  # merge-base, merge-tree, commit-graph only read
# Exclusion forms are allowed to name config files: they keep them OUT of a search.
$ExclusionText = '(?i)--exclude(-dir)?(=|\s+)("[^"]*"|''[^'']*''|\S+)|(-g|--glob|--iglob)(=|\s+)["'']?!("[^"]*"|[^\s"'']+)["'']?|["'']?:(!|\^|\(exclude\))[^\s"'']*["'']?|-Exclude\s+("[^"]*"|''[^'']*''|\S+)'
# One example name per config type; a search is safe only if none of them can be read.
$ConfigSamples = @('appsettings.json', 'appsettings.Production.json', 'App.config', 'NuGet.config', 'Profile.pubxml', 'cert.pfx', 'site.publishsettings')
$SearchMsg = 'a search over a folder, the whole repo, or files named through a variable or $(...) (the guard cannot see which files those are) can print config files. Name the files directly (git grep -n ... -- Phoenix.EFCore/Order.cs Phoenix.EFCore/Invoice.cs), or limit it to code (grep --include=''*.cs'', rg -g ''*.cs'', git grep ... -- ''*.cs''), or exclude appsettings*.json, App.config, NuGet.config, *.pubxml, *.pfx and *.publishsettings (--exclude=..., -g ''!...'', '':!...'').'
$ConfigMsg = 'config and secret files are not read by Claude. Ask the developer for the setting name you need.'
$ReadMsg   = 'a wildcard or a file list (xargs, find -exec, $(...), a variable, a pipe) can include config files. Read files by name, or limit the list to code (find . -name ''*.cs'').'
$IndirectMsg = 'Claude spells out git commands and push targets in full. A variable, quotes inside a word, an alias or a function can hide a push to a protected branch.'
$UnparseableMsg = 'the kit could not split this command into its parts (an open quote or bracket, a heredoc with no end line, or shells nested more than 3 deep), so it cannot check it. Write it more simply: one command per line, with closed quotes.'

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
# --textconv (and every abbreviation git accepts, 16d), --exec-path=, a -c/--config-env or "git config" setting that
# names a program, or an environment variable git runs (an editor, pager, diff or ssh program), set in any form:
# VAR=, $env:VAR=, ${env:VAR}=, ${VAR:=...}, Set-Item/New-Item Env:VAR, setx, SetEnvironmentVariable. Others: rg --pre,
# iconv -o/--output (also straight after iconv, glued or with =). dotnet build/test run project code by design, so a
# -p: property is not checked (16d; see install.md): the build files themselves are on the "ask" edit list.
$GitRunKey = 'core\.(?:fsmonitor|pager|editor|sshcommand|hookspath|askpass|gitproxy|alternaterefscommand)|pager\.|diff\.external|diff\.[^\s=]+\.(?:textconv|command)|merge\.[^\s=]+\.driver|filter\.|sequence\.editor|gpg\.(?:[^\s=]+\.)?program|credential\.|uploadpack\.|receive\.procreceiverefs|interactive\.difffilter|remote\.[^\s=]+\.(?:uploadpack|receivepack|vcs)'
$EnvRun = 'PAGER|EDITOR|VISUAL'
$RunOption = "(?i)$GitWord[^;&|\n]*?\s[""']?(?:--o(?:u(?:t(?:p(?:u(?:t)?)?)?)?)?(?![\w-])|--ext(?:-(?:d(?:i(?:f(?:f)?)?)?)?)?(?![\w-])|--textc(?:o(?:n(?:v)?)?)?(?![\w-])|--exec-path=)" +
             "|$GitWord$GitGlobal\s+config\b[^;&|\n]*?(?:^|[\s""'])(?:$GitRunKey)" +
             "|(?:^|[\s;&|(""'])(?:-c\s*|--config-env[=\s]\s*)[""']?(?:$GitRunKey)" +
             '|(?<![\w$])(?:\$env:)?(?:GIT_EXTERNAL_DIFF|GIT_PAGER|GIT_EDITOR|GIT_SEQUENCE_EDITOR|GIT_SSH_COMMAND|GIT_SSH|GIT_ASKPASS|SSH_ASKPASS|GIT_EXEC_PATH|GIT_TEMPLATE_DIR|GIT_PROXY_COMMAND)\b' +
             "|(?<![\w`$])(?:\`$\{?env:)?(?:$EnvRun)\}?\s*\+?=" +                                         # VAR=, $env:VAR=, ${env:VAR}=
             "|\`$\{(?:$EnvRun):?=" +                                                                    # ${VAR:=x} / ${VAR=x}
             "|\b(?:set-item|si|new-item|ni|set-content|sc|add-content|ac|copy-item|cpi|cp|move-item|mi|mv|rename-item|rni)\b[^;&|\n]*?(?<![\w`$])env:\\?(?:$EnvRun)\b" +
             "|\bsetx(?:\.exe)?\s+[""']?(?:$EnvRun)\b|SetEnvironmentVariable\s*\(\s*[""'](?:$EnvRun)[""']" +
             '|(?<![\w.-])rg(?:\.exe)?[""'']?\s[^;&|\n]*?(?<![\w-])--pre(?:-glob)?(?![\w-])' +
             '|(?<![\w.-])iconv(?:\.exe)?[""'']?\s(?:[^;&|\n]*?\s)?[""'']?(?:(?-i:-[cs]*o)|--o[\w-]*)'
# A git subcommand that is not a plain word: git $x, git "pu"sh, git pu\sh, git `cmd`.
$GitIndirect   = "(?i)$GitWord$GitGlobal" + '\s+(?:["''\\]|[^\s;&|]*[`$%])'
# A shell alias or function whose body pushes.
$ShellAliasDef = '(?i)\balias\s+[\w.-]+=|\b(?:set|new)-alias\b|\bfunction\s+[\w-]+|[\w-]+\s*\(\)\s*\{'

# Item 16c: commands that throw away uncommitted, untracked or unmerged work (decision 44). Kind -> pattern.
# A short-flag cluster is case-sensitive (-D is not -d, -f is not -F); $FlagEnd ends a flag (a space, a redirect or
# the end: the splitter has already cut the command at ; & | ) } and newlines, 16d).
# Long options: git and GNU tools accept any unique abbreviation, so Get-Long matches every prefix (--f ... --force).
# A prefix that is ambiguous for the tool is refused by the tool itself, so matching it too costs nothing.
$GitPre = "$GitWord$GitGlobal\s+"
$FlagEnd = '(?=[\s<>]|$)'
function Get-Cluster([string]$L) { return "(?-i:-[A-Za-z]*$L[A-Za-z]*)$FlagEnd" }
function Get-Long([string]$Name, [int]$Min = 1) {
    $re = ''; for ($i = $Name.Length - 1; $i -ge $Min; $i--) { $re = "(?:$([regex]::Escape([string]$Name[$i]))$re)?" }
    return '--' + [regex]::Escape($Name.Substring(0, $Min)) + $re + $FlagEnd
}
$ForceCl = Get-Cluster 'f'; $DelForceCl = Get-Cluster 'D'; $DelCl = Get-Cluster 'd'; $RecurseCl = Get-Cluster '[rR]'   # names differ in more than case
$Force = Get-Long 'force'; $Delete = Get-Long 'delete'
$DestructiveRe = [ordered]@{
    'reset'    = "(?i)${GitPre}reset\b([^;&|\n]*)"                                    # allow-list: see Test-ResetSafe
    'clean'    = "(?i)${GitPre}clean\b([^;&|\n]*)"                                    # unless a dry run: see Test-CleanDryRun
    'checkout' = "(?i)${GitPre}checkout\b[^;&|\n]*?\s(?:--$FlagEnd|\.$FlagEnd|$ForceCl|$Force)"
    'restore'  = "(?i)${GitPre}restore\b([^;&|\n]*)"                                  # unless only --staged: see Get-DestructiveKind
    'stash'    = "(?i)${GitPre}stash\s+(?:drop|clear)$FlagEnd"
    'branch'   = "(?i)${GitPre}branch\b[^;&|\n]*?\s(?:$DelForceCl|(?:$Delete|$DelCl)[^;&|\n]*?\s(?:$Force|$ForceCl)|(?:$Force|$ForceCl)[^;&|\n]*?\s(?:$Delete|$DelCl)|(?-i:-[A-Za-z]*(?:d[A-Za-z]*f|f[A-Za-z]*d)[A-Za-z]*)$FlagEnd)"
    'switch'   = "(?i)${GitPre}switch\b[^;&|\n]*?\s(?:$Force|$(Get-Long 'discard-changes')|$ForceCl)"
    'worktree' = "(?i)${GitPre}worktree\s+remove\b[^;&|\n]*?\s(?:$Force|$ForceCl)"
    'delete'   = "(?i)(?<!$GitWord$GitGlobal\s+)(?<![\w.$-])rm(?:\.exe)?\s+(?:[^;&|\n]*?\s)?(?:$RecurseCl|$(Get-Long 'recursive'))" +
                 "|(?<![\w.$-])(?:remove-item|ri|del|erase|rd|rmdir)(?:\.exe)?\s+(?:[^;&|\n]*?\s)?-r(?:e(?:c(?:u(?:r(?:s(?:e)?)?)?)?)?)?(?=[\s<>:]|$)" +
                 "|(?<![\w.$-])(?:rmdir|rd)(?:\.exe)?\s+(?:[^;&|\n]*?\s)?/s$FlagEnd"
}
# The words after a git subcommand, without quotes and redirects (2>/dev/null, > out.txt).
function Get-ArgWords([string]$Text) {
    $w = @(($Text -replace '["''`]', '') -split '\s+' | Where-Object { $_ })
    $r = @(); for ($i = 0; $i -lt $w.Count; $i++) { if ($w[$i] -match '^\d*[<>]') { if ($w[$i] -match '^\d*[<>]+&?$') { $i++ }; continue }; $r += $w[$i] }
    return $r
}
# git reset is safe only with no option, --soft, --mixed, -q/--quiet, --no-refresh, and a commit or pathspec (16d
# allow-list: --hard, --merge, --keep and every abbreviation or unknown option ask).
function Test-ResetSafe([string]$ArgText) {
    foreach ($w in (Get-ArgWords $ArgText)) {
        if ($w -eq '--') { break }
        if ($w.StartsWith('-') -and $w -cnotin @('--soft', '--mixed', '-q', '--quiet', '--no-refresh')) { return $false }
    }
    return $true
}
# git clean deletes unless it is a dry run: -n in a short-flag cluster, or --dry-run or an abbreviation (--d ... --dry-run).
# -e/--exclude takes a value, so a value such as -fenone is not read as -n.
function Test-CleanDryRun([string]$ArgText) {
    $w = @(Get-ArgWords $ArgText)
    for ($i = 0; $i -lt $w.Count; $i++) {
        $x = $w[$i]
        if ($x -eq '--') { break }
        if ($x -match '^--([\w-]+)(=.*)?$') {
            if ('dry-run'.StartsWith($Matches[1])) { return $true }
            if ('exclude'.StartsWith($Matches[1]) -and -not $Matches[2]) { $i++ }
            continue
        }
        if ($x -cmatch '^-[A-Za-z]') {
            for ($k = 1; $k -lt $x.Length; $k++) { if ($x[$k] -ceq 'n') { return $true }; if ($x[$k] -ceq 'e') { if ($k -eq $x.Length - 1) { $i++ }; break } }
        }
    }
    return $false
}
# The first destructive kind in any of the given texts, or $null. git restore counts unless it only unstages
# (--staged/-S without --worktree/-W, abbreviations included).
function Get-DestructiveKind([string[]]$Texts) {
    foreach ($t in $Texts) {
        foreach ($k in $DestructiveRe.Keys) {
            foreach ($m in [regex]::Matches($t, $DestructiveRe[$k])) {
                if ($k -eq 'reset' -and (Test-ResetSafe $m.Groups[1].Value)) { continue }
                if ($k -eq 'clean' -and (Test-CleanDryRun $m.Groups[1].Value)) { continue }
                if ($k -eq 'restore') {
                    $a = ' ' + $m.Groups[1].Value + ' '
                    $staged = $a -match "\s(?:$(Get-Long 'staged' 2)|(?-i:-[A-Za-z]*S[A-Za-z]*))(?=\s)"
                    $wt = $a -match "\s(?:$(Get-Long 'worktree')|(?-i:-[A-Za-z]*W[A-Za-z]*))(?=\s)"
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
# v0.8: a C# file named in full can't be a config file, even when the name was guessed and there is no such file: the
# search then finds nothing. Not Settings.Designer.cs, not a folder that happens to be called x.cs, and not after a cd
# this guard could not follow: the name then points somewhere it can't look.
$script:LostDir = $false
function Test-NamedCode([string]$p) {
    if ($script:LostDir) { return $false }
    if ($p -notmatch '(?i)^[\w./\\ -]+\.cs$' -or $p -match '(?i)settings\.designer\.cs$') { return $false }
    try { return -not [IO.Directory]::Exists((Resolve-ArgPath $p)) } catch { return $false }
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
        if ($InclStrict -and $i -notmatch '[\*\?\[]' -and -not (Test-Leaf $i) -and -not (Test-NamedCode $i)) { return $false }  # git pathspec: a folder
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
    return ($t -match '^''[^'']*''$' -or $t -match '^"(?:[^"$`\\]|\\[^"$`\\\r\n])*"$' -or $t -match '^[A-Za-z0-9_.:%+=/^-]+$')   # v0.3: "Math\.Round" is literal
}

# ---- Item 7: commit messages and search patterns are text, not commands. Blank them before the
# name, kit-path and redirect checks. Only literal text is blanked (see Test-Literal), never a file name
# that exists, a redirect or a pattern read from a file.
function Get-PatternSpans([string]$s, [switch]$All) {   # K4h: -All keeps quoted and expandable patterns too (secret-search)
    $spans = @()
    foreach ($seg in (Get-Segments $s)) {
        $tk = $seg.Tokens
        for ($i = 0; $i -lt $tk.Count; $i++) {
            $base = Get-Base $tk[$i].Value; $tool = $null; $start = $i + 1
            if ($base -in @('grep', 'egrep', 'fgrep', 'rg', 'findstr', 'select-string', 'sls')) { $tool = $base }
            elseif ($base -eq 'git') {
                $j = $i + 1
                while ($j -lt $tk.Count -and (Get-Plain $tk[$j].Value) -like '-*') { if ((Get-Plain $tk[$j].Value) -cin $GitValueOpts) { $j++ }; $j++ }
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
                if (-not $All -and -not (Test-Literal $p.Value)) { continue }
                $plain = Get-Plain $p.Value
                if (-not $All -and $plain -and $plain.IndexOfAny([IO.Path]::GetInvalidPathChars()) -lt 0 -and (Test-AnyPath $plain)) { continue }                   # it names a real file: keep it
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

# test8: a > inside a quoted awk program is a comparison (NR>=10) or regex text unless a print comes before it, so it is not
# a write to the repo. Hidden only for the write check, and only when awk starts the command, has no option but -F and -v,
# and the program can't start another command: no system, getline, @ (gawk extensions), | after a print, or > in a text
# (it could be piped to a shell). A > after a print stays, and so does every > outside the program.
function Hide-AwkCompare([string]$s) {
    if ($s -notmatch '(?i)awk') { return $s }
    $chars = $s.ToCharArray()
    foreach ($seg in (Get-Segments $s)) {
        $tk = $seg.Tokens
        if (@($tk).Count -lt 2 -or (Get-Base $tk[0].Value) -notin @('awk', 'gawk', 'mawk', 'nawk')) { continue }
        $k = 1
        while ($k -lt $tk.Count -and $tk[$k].Value -cmatch '^-[Fv]') { if ($tk[$k].Value.Length -eq 2) { $k++ }; $k++ }
        if ($k -ge $tk.Count -or $tk[$k].Value -notmatch '^''[^'']*''$') { continue }
        $prog = $tk[$k].Value
        if ($prog -match 'system|getline|@|"[^"]*>[^"]*"' -or $prog -match 'print[\s\S]*\|') { continue }
        $print = $prog.IndexOf('print', [StringComparison]::Ordinal); if ($print -lt 0) { $print = $prog.Length }
        for ($i = 0; $i -lt $prog.Length; $i++) {
            if ($prog[$i] -ne '>') { continue }
            $ge = $i + 1 -lt $prog.Length -and $prog[$i + 1] -eq '=' -and $prog[$i - 1] -ne '>'
            if ($i -lt $print -or $ge) { $chars[$tk[$k].Index + $i] = ' ' }
        }
    }
    return -join $chars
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
                $names = @((Skip-First $rest 1) | Where-Object { $_ -notlike '-*' })
                if ($names.Count -eq 0 -or ($names | Where-Object { $_ -notmatch '[\*\?\[]' -and -not (Test-Leaf $_) })) { $f += '*' } else { $f += $names }
                break
            }
            if ($base -eq 'for' -and $rest.Count -gt 1 -and $rest[1] -eq 'in') {
                foreach ($w in (Skip-First $rest 2)) { if ($w -eq 'do') { break }; if ($w -match '[$`]') { $f += '*' } else { $f += $w } }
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
# v0.6: a variable set ONCE in the same command to a plain literal path (f=PhoenixWin/A.cs; sed -n 1,9p $f) is
# replaced by its value, for the two file-list rules only, so they see the named file. Anything else stays unknown
# and is treated as before: a loop variable, a second assignment, a value with $, quotes, spaces or a wildcard.
# A config name in the value is still caught by the config (names) rule, which reads the text as written.
function Expand-PlainVars([string]$s) {
    if ($s -notmatch '\$') { return $s }
    $found = [regex]::Matches($s, '(?:^|[;&\n(]\s*)([A-Za-z_]\w*)=([\w./\\:-]+|''[\w./\\:-]+'')(?=\s*(?:;|&&|\n|$))')
    foreach ($m in $found) {
        $name = $m.Groups[1].Value; $val = $m.Groups[2].Value.Trim("'")
        $sets = [regex]::Matches($s, '(?<![\w$-])' + $name + '=').Count +
                [regex]::Matches($s, '(?i)\b(?:for|read|select|local|declare|typeset|export|mapfile|readarray)\b[^;&|\n]*\b' + $name + '\b').Count
        if ($sets -ne 1 -or $val.StartsWith('-')) { continue }
        $s = [regex]::Replace($s, '\$\{' + $name + '\}|\$' + $name + '(?!\w)', $val)   # $val has no $, so it is literal
    }
    return $s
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

# K4h: does a folder hold a config or secret file (tracked, untracked or git-ignored)? A file: only its own name counts.
# Not in a git work tree, or git fails: treated as yes (fail closed).
function Test-HasSecret([string]$Path) {
    if (Test-Leaf $Path) { return ([IO.Path]::GetFileName($Path) -match $SecretFile) }
    $spec = @('appsettings*.json', 'app.config', 'web.config', '*.pubxml', '*.pubxml.user', '*.pfx', '*.publishsettings', 'nuget.config', 'settings.designer.cs') | ForEach-Object { ":(glob,icase)**/$_" }
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $dir = Resolve-ArgPath $Path } catch { return $true }    # v0.7.7: absolute, since git starts in the process folder, not Get-Here
    try { $o = @(& git -C $dir ls-files --cached --others -- @spec 2>$null); $code = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
    if ($code -ne 0) { return $true }
    return ($o.Count -gt 0)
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
                while ($j -lt $tk.Count -and ($tk[$j] -like '-*')) { if ($tk[$j] -cin $GitValueOpts) { $j++ }; $j++ }
                if ($j -lt $tk.Count -and $tk[$j] -eq 'grep') { $tool = 'git-grep'; $start = $j + 1 }
            }
            if (-not $tool) { continue }
            $before = @($tk[0..([Math]::Max(0, $i - 1))])
            $external = ($i -gt 0) -and (($before -contains 'xargs') -or ($before -match '^-exec(dir)?$'))
            $excl = @(); $incl = @(); $pos = @(); $recursive = $false; $patGiven = $false; $afterDD = $false
            $a = @(); if ($start -lt $tk.Count) { $a = @($tk[$start..($tk.Count - 1)]) }
            for ($k = 0; $k -lt $a.Count; $k++) {
                $x = [string]$a[$k]; $next = if ($k + 1 -lt $a.Count) { [string]$a[$k + 1] } else { '' }
                if ($x -match '^\d*(>>?|<)') { if ($x -match '^\d*(>>?|<)&?$') { $k++ }; continue }   # a redirect (2>/dev/null), not a path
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
                $pos = @(Skip-First $pos 1)            # first positional is the pattern
            }
            if ($tool -eq 'git-grep') { $pos = @($pos | Where-Object { $incl -contains $_ -or (Test-AnyPath $_) }) }  # drop revisions
            if ($tool -in @('select-string', 'sls')) { $recursive = $psRecurse -and $seg.Piped; $incl += $pos | Where-Object { $_ -match '[\*\?]' } }
            if ($external) { $incl += @(Get-ListFilters $s) }                                      # the file list it is fed

            $tree = $recursive -or $external -or ($tool -in @('rg', 'git-grep'))
            if ($tool -eq 'rg' -and $pos.Count -eq 0 -and $seg.Piped) { $tree = $false }            # rg reading a pipe
            if ($tree -and -not $external -and $pos.Count -gt 0 -and -not ($pos | Where-Object { $_ -match '[\*\?\[]' -or -not ((Test-Leaf $_) -or (Test-NamedCode $_)) })) {
                $tree = $false                                                                       # only named files
            }
            $wild = [bool]($pos | Where-Object { $_ -match '[\*\?\[]' -and (Test-GlobHitsConfig $_) })
            if (($tree -or $wild) -and -not (Test-SearchSafe $excl $incl ($tool -eq 'git-grep'))) {
                # K4h: named folders (no wildcard, no file list) that hold no config file, tracked, untracked or ignored, are safe.
                $named = -not $wild -and -not $external -and $pos.Count -gt 0 -and -not ($pos | Where-Object { -not (Test-AnyPath $_) })
                if (-not ($named -and -not ($pos | Where-Object { Test-HasSecret $_ }))) { return $true }
            }
            break                                                                                    # one search per segment
        }
    }
    return $false
}

# ---- 16d: one splitter for every rule. Read-Script cuts a command into simple commands ("leaves") at ; & && | ||
# |& newlines ) and { } blocks, minding quotes, escapes, heredocs and here-strings. The text inside ( ), $( ),
# backticks (bash) and unquoted heredocs is read the same way, and kept as a "body" too. Get-Unwrapped then removes
# wrappers that run the rest of a leaf as a command (VAR=x, env, xargs, nohup, time, command, builtin, exec, sudo,
# nice, timeout <n>, ...) and turns sh/bash -c '...', pwsh -Command/-EncodedCommand, cmd /c, eval and
# Invoke-Expression into a body of their own, up to 3 shells deep. Text the splitter can't read (an open quote or
# bracket, a heredoc with no end, deeper nesting) is "unparseable".
$MaxDepth = 3
$HereRe = [regex]'\G(?:''([^'']*)''|"([^"]*)"|\\?([^\s;&|<>()''"]+))'
function New-Parts { return [pscustomobject]@{ Leaves = [Collections.Generic.List[string]]::new(); Bodies = [Collections.Generic.List[string]]::new(); Bad = $false } }
function Add-Leaf([Text.StringBuilder]$Sb, $Out) { $t = $Sb.ToString().Trim(); if ($t) { $Out.Leaves.Add($t) }; [void]$Sb.Clear() }
# Reads a double-quoted string from the " at $i (or, with $End, plain text up to $End: an unquoted heredoc) and reads
# each $( ) and backtick inside it as a script. Returns the index of the closing " (or $End), or -1.
function Read-Dq([string]$s, [int]$i, [bool]$Bash, $Out, [int]$End = -1) {
    $n = if ($End -ge 0) { $End } else { $s.Length }
    if ($End -lt 0) { $i++ }
    while ($i -lt $n) {
        $c = $s[$i]
        if (($Bash -and $c -eq '\') -or (-not $Bash -and $c -eq '`')) { $i += 2; continue }
        if ($End -lt 0 -and $c -eq '"') { return $i }
        if ($c -eq '$' -and $i + 1 -lt $n -and $s[$i + 1] -eq '(') {
            $k = Read-Script $s ($i + 2) $Bash ')' $Out; if ($k -lt 0 -or $k -ge $s.Length) { return -1 }
            $Out.Bodies.Add($s.Substring($i + 2, $k - $i - 2)); $i = $k + 1; continue
        }
        if ($Bash -and $c -eq '`') {
            $k = Read-Script $s ($i + 1) $Bash '`' $Out; if ($k -lt 0 -or $k -ge $s.Length) { return -1 }
            $Out.Bodies.Add($s.Substring($i + 1, $k - $i - 1)); $i = $k + 1; continue
        }
        $i++
    }
    if ($End -ge 0) { return $End }
    return -1
}
# Reads a script from $i until $Close (')' or a bash backtick) or the end; adds its leaves and bodies to $Out.
# Returns the index of $Close (the length of $s when there is none), or -1 when the text can't be read.
function Read-Script([string]$s, [int]$i, [bool]$Bash, [string]$Close, $Out) {
    $sb = [Text.StringBuilder]::new(); $n = $s.Length
    $braces = [Collections.Generic.Stack[bool]]::new(); $docs = [Collections.Generic.List[object]]::new()
    while ($i -lt $n) {
        $c = $s[$i]; $nx = if ($i + 1 -lt $n) { $s[$i + 1] } else { [char]0 }
        if ($Close -and $c -eq $Close[0]) { Add-Leaf $sb $Out; return $i }
        if ($c -eq "'") {
            if (-not $Bash -and $i -gt 0 -and $s[$i - 1] -eq '@' -and ($nx -eq "`n" -or $nx -eq "`r")) {   # @' here-string '@
                $k = $s.IndexOf("`n'@", $i); if ($k -lt 0) { return -1 }; [void]$sb.Append(' '); $i = $k + 3; continue
            }
            $k = $s.IndexOf("'", $i + 1); if ($k -lt 0) { return -1 }
            [void]$sb.Append($s, $i, $k - $i + 1); $i = $k + 1; continue
        }
        if ($c -eq '"') {
            if (-not $Bash -and $i -gt 0 -and $s[$i - 1] -eq '@' -and ($nx -eq "`n" -or $nx -eq "`r")) {   # @" here-string "@
                $k = $s.IndexOf("`n`"@", $i); if ($k -lt 0) { return -1 }
                if ((Read-Dq $s ($i + 1) $Bash $Out $k) -lt 0) { return -1 }; [void]$sb.Append(' '); $i = $k + 3; continue
            }
            $k = Read-Dq $s $i $Bash $Out; if ($k -lt 0) { return -1 }
            [void]$sb.Append($s, $i, $k - $i + 1); $i = $k + 1; continue
        }
        if ($Bash -and $c -eq '$' -and $nx -eq "'") {                                    # $'...' (backslash escapes)
            $k = $i + 2; while ($k -lt $n -and $s[$k] -ne "'") { if ($s[$k] -eq '\') { $k++ }; $k++ }
            if ($k -ge $n) { return -1 }; [void]$sb.Append($s, $i, $k - $i + 1); $i = $k + 1; continue
        }
        if ($c -eq '`') {
            if ($Bash) {
                $k = Read-Script $s ($i + 1) $Bash '`' $Out; if ($k -lt 0 -or $k -ge $n) { return -1 }
                $Out.Bodies.Add($s.Substring($i + 1, $k - $i - 1)); [void]$sb.Append(' '); $i = $k + 1; continue
            }
            if ($nx -eq "`n") { $i += 2; continue }                                      # PowerShell line continuation
            [void]$sb.Append($c); if ($i + 1 -lt $n) { [void]$sb.Append($nx) }; $i += 2; continue
        }
        if ($c -eq '\' -and $Bash) {
            if ($nx -eq "`n") { $i += 2; continue }                                      # line continuation
            [void]$sb.Append($c); if ($i + 1 -lt $n) { [void]$sb.Append($nx) }; $i += 2; continue
        }
        if ($c -eq '$' -and $nx -eq '(') {
            $k = Read-Script $s ($i + 2) $Bash ')' $Out; if ($k -lt 0 -or $k -ge $n) { return -1 }
            $Out.Bodies.Add($s.Substring($i + 2, $k - $i - 2)); [void]$sb.Append(' '); $i = $k + 1; continue
        }
        if ($c -eq '$' -and $nx -eq '{') {                                               # ${VAR...} / ${env:VAR}: one word
            $k = $s.IndexOf('}', $i); if ($k -lt 0) { return -1 }
            [void]$sb.Append($s, $i, $k - $i + 1); $i = $k + 1; continue
        }
        if ($c -eq '(') {
            $k = Read-Script $s ($i + 1) $Bash ')' $Out; if ($k -lt 0 -or $k -ge $n) { return -1 }
            $Out.Bodies.Add($s.Substring($i + 1, $k - $i - 1)); [void]$sb.Append(' '); $i = $k + 1; continue
        }
        if ($c -eq ')') { Add-Leaf $sb $Out; $i++; continue }                            # a stray ) (a case pattern)
        if ($c -eq '#' -and ($i -eq 0 -or [char]::IsWhiteSpace($s[$i - 1]) -or ';&|(){}'.IndexOf($s[$i - 1]) -ge 0)) {
            $k = $s.IndexOf("`n", $i); if ($k -lt 0) { $k = $n }; $i = $k; continue        # a comment
        }
        if ($c -eq "`n" -or $c -eq "`r" -or $c -eq ';') {
            Add-Leaf $sb $Out; $i++
            if ($c -eq "`n" -and $docs.Count) {                                          # heredoc bodies start here
                foreach ($d in $docs) {
                    $start = $i; $found = $false
                    while ($i -le $n) {
                        $e = if ($i -lt $n) { $s.IndexOf("`n", $i) } else { -1 }; if ($e -lt 0) { $e = $n }
                        $line = $s.Substring($i, $e - $i).TrimEnd("`r"); if ($d.Dash) { $line = $line.TrimStart("`t") }
                        if ($line -eq $d.Word) {
                            if (-not $d.Quoted -and (Read-Dq $s $start $Bash $Out $i) -lt 0) { return -1 }
                            $i = $e + 1; $found = $true; break
                        }
                        if ($e -ge $n) { break }
                        $i = $e + 1
                    }
                    if (-not $found) { return -1 }
                }
                $docs.Clear()
            }
            continue
        }
        if ($c -eq '&') {
            if ($nx -eq '&') { Add-Leaf $sb $Out; $i += 2; continue }
            $prev = if ($sb.Length) { $sb[$sb.Length - 1] } else { [char]0 }
            if ($prev -eq '>' -or $prev -eq '<' -or $nx -eq '>') { [void]$sb.Append($c); $i++; continue }   # >&2, &>file
            Add-Leaf $sb $Out; $i++; continue
        }
        if ($c -eq '|') { Add-Leaf $sb $Out; $i += $(if ($nx -eq '|' -or $nx -eq '&') { 2 } else { 1 }); continue }
        if ($c -eq '{') {
            $prev = if ($i -gt 0) { $s[$i - 1] } else { [char]0 }
            if ($nx -eq '}') { [void]$sb.Append('{}'); $i += 2; continue }                # find -exec ... {}
            if (-not ($i -eq 0 -or [char]::IsWhiteSpace($prev) -or ';&|(){}'.IndexOf($prev) -ge 0)) { $braces.Push($false); [void]$sb.Append($c); $i++; continue }   # a{b,c}, --x={a,b}, @{ }, stash@{1}: one word
            $braces.Push($true); Add-Leaf $sb $Out; $i++; continue
        }
        if ($c -eq '}') {
            if ($braces.Count -and -not $braces.Pop()) { [void]$sb.Append($c); $i++; continue }
            Add-Leaf $sb $Out; $i++; continue
        }
        if ($Bash -and $c -eq '<' -and $nx -eq '<' -and ($i + 2 -ge $n -or $s[$i + 2] -ne '<')) {   # heredoc start
            $j = $i + 2; $dash = $false
            if ($j -lt $n -and $s[$j] -eq '-') { $dash = $true; $j++ }
            while ($j -lt $n -and ($s[$j] -eq ' ' -or $s[$j] -eq "`t")) { $j++ }
            $m = $HereRe.Match($s, $j)
            if ($m.Success) {
                $word = if ($m.Groups[1].Success) { $m.Groups[1].Value } elseif ($m.Groups[2].Success) { $m.Groups[2].Value } else { $m.Groups[3].Value }
                $docs.Add([pscustomobject]@{ Word = $word; Quoted = (-not $m.Groups[3].Success -or $s[$j] -eq '\'); Dash = $dash })
                [void]$sb.Append($s, $i, $j + $m.Length - $i); $i = $j + $m.Length; continue
            }
        }
        if (-not $Bash -and $c -eq '<' -and $nx -eq '#') {                               # <# block comment #>
            $k = $s.IndexOf('#>', $i + 2); if ($k -lt 0) { return -1 }; $i = $k + 2; continue
        }
        [void]$sb.Append($c); $i++
    }
    if ($Close -or $docs.Count) { return -1 }                                            # no closing ) or backtick, or no heredoc body
    Add-Leaf $sb $Out
    return $n
}
# Words of a leaf (quoted parts kept together) and a word without its quotes.
$WordRe = [regex]'(?:"(?:[^"\\`]|[\\`][\s\S])*"|''[^'']*''|[^\s"''])+'
function Get-Unquoted([string]$t, [bool]$Bash) {
    if ($t.IndexOfAny([char[]]'"''\`') -lt 0) { return $t }
    $re = if ($Bash) { '''([^'']*)''|"((?:[^"\\]|\\[\s\S])*)"|\\(.)' } else { '''([^'']*)''|"((?:[^"`]|`[\s\S])*)"|(?!)(.)' }
    return [regex]::Replace($t, $re, {
        param($m)
        if ($m.Groups[1].Success) { return $m.Groups[1].Value }
        if ($m.Groups[2].Success) { if ($Bash) { return ($m.Groups[2].Value -replace '\\(["\\$`])', '$1') }; return ($m.Groups[2].Value -replace '`([\s\S])', '$1') }
        return $m.Groups[3].Value
    })
}
# Wrappers and the options of theirs that take the next word as a value.
$WrapOpts = @{
    'env' = @('-u', '--unset', '-C', '--chdir'); 'nohup' = @(); 'command' = @(); 'builtin' = @(); 'setsid' = @(); 'time' = @('-f', '--format', '-o', '--output')
    'xargs' = @('-I', '-n', '-P', '-d', '-E', '-L', '-s', '-a', '--arg-file', '--delimiter', '--max-args', '--max-procs', '--max-chars', '--max-lines', '--process-slot-var')
    'exec' = @('-a'); 'nice' = @('-n', '--adjustment'); 'timeout' = @('-s', '-k', '--signal', '--kill-after')
    'sudo' = @('-u', '-g', '-C', '-D', '-h', '-p', '-r', '-t', '-T', '-U', '--user', '--group', '--chdir', '--host', '--prompt', '--role', '--type', '--close-from', '--other-user', '--command-timeout')
    'doas' = @('-u', '-C'); 'stdbuf' = @('-i', '-o', '-e', '--input', '--output', '--error'); 'ionice' = @('-c', '-n', '-p', '-P', '-u', '--class', '--classdata', '--pid', '--pgid', '--uid')
}
$Keywords = @('!', 'if', 'then', 'else', 'elif', 'while', 'until', 'do', '&', '.')
$Shells = @('sh', 'bash', 'zsh', 'dash', 'ksh', 'ash', 'mksh')
# A command that starts with a wrapper, a shell, eval/iex, a keyword or VAR=x (the fast path below must not skip it).
$WrapperStart = '(?i)^\s*(?:[A-Za-z_]\w*\+?=|(?:\S*[/\\])?(?:env|xargs|nohup|time|command|builtin|exec|sudo|doas|nice|timeout|setsid|stdbuf|ionice|eval|iex|invoke-expression|sh|bash|zsh|dash|ksh|ash|mksh|pwsh|powershell|pwsh-preview|cmd|if|then|do|else|elif|while|until)(?:\.exe)?(?:\s|$))'
# A leaf without its wrappers: @{ Leaf = the rest ($null when nothing was removed); Body = a script to read on its
# own ($null when none); Bash = the body's language; Bad = an encoded command that does not decode }.
function Get-Unwrapped([string]$Leaf, [bool]$Bash) {
    $w = @($WordRe.Matches($Leaf) | ForEach-Object { $_.Value }); $k = 0
    $res = [pscustomobject]@{ Leaf = $null; Body = $null; Bash = $Bash; Bad = $false }
    $rest = { param($From) @(for ($x = $From; $x -lt $w.Count; $x++) { Get-Unquoted $w[$x] $Bash }) -join ' ' }
    while ($k -lt $w.Count) {
        $p = Get-Unquoted $w[$k] $Bash
        if ($p -match '^[A-Za-z_][A-Za-z0-9_]*\+?=') { $k++; continue }                  # VAR=x prefix
        $b = ((Get-Leaf $p) -replace '(?i)\.exe$', '').ToLowerInvariant()
        if ($b -in $Keywords) { $k++; continue }
        if ($WrapOpts.ContainsKey($b)) {
            $k++
            while ($k -lt $w.Count) {
                $o = Get-Unquoted $w[$k] $Bash
                if ($b -eq 'env' -and $o -match '^[A-Za-z_]\w*=') { $k++; continue }
                if ($o -eq '--') { $k++; break }
                if (-not $o.StartsWith('-')) { break }
                if ($b -eq 'env' -and ($o -cmatch '^-[a-zA-Z0-9]*S(.*)$' -or $o -match '^--split-string(?:=(.*))?$')) {   # env -S 'cmd args'
                    $v = $Matches[1]; if (-not $v) { $v = & $rest ($k + 1) }
                    $res.Body = $v; $res.Bash = $true; return $res
                }
                if ($o -cin $WrapOpts[$b]) { $k += 2 } else { $k++ }
            }
            if ($b -eq 'timeout' -and $k -lt $w.Count) { $k++ }                          # the duration
            continue
        }
        if ($b -in @('eval', 'iex', 'invoke-expression')) {
            $res.Body = (& $rest ($k + 1)) -replace '(?i)^-Command\s+', ''; $res.Bash = ($b -eq 'eval'); return $res
        }
        if ($b -in $Shells) {
            for ($x = $k + 1; $x -lt $w.Count - 1; $x++) {
                $o = Get-Unquoted $w[$x] $Bash
                if ($o -cmatch '^-[A-Za-z]*c[A-Za-z]*$') { $res.Body = Get-Unquoted $w[$x + 1] $Bash; $res.Bash = $true; return $res }
                if (-not $o.StartsWith('-')) { break }                                   # sh script.sh: a file, not text
            }
            break
        }
        if ($b -in @('pwsh', 'powershell', 'pwsh-preview')) {
            for ($x = $k + 1; $x -lt $w.Count; $x++) {
                $o = Get-Unquoted $w[$x] $Bash
                if ($o -match '^[-/]e(?:c|n(?:c(?:o(?:d(?:e(?:d(?:c(?:o(?:m(?:m(?:a(?:n(?:d)?)?)?)?)?)?)?)?)?)?)?)?)?$') {   # -EncodedCommand and its abbreviations
                    if ($x + 1 -ge $w.Count) { break }
                    try { $res.Body = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String((Get-Unquoted $w[$x + 1] $Bash))) } catch { $res.Bad = $true }
                    $res.Bash = $false; return $res
                }
                if ($o -match '^[-/]c(?:o(?:m(?:m(?:a(?:n(?:d)?)?)?)?)?)?$') { $res.Body = & $rest ($x + 1); $res.Bash = $false; return $res }
                if ($o -match '^[-/]f(?:i(?:l(?:e)?)?)?$') { break }                       # -File: a script file
                if (-not $o.StartsWith('-') -and -not $o.StartsWith('/')) { $res.Body = & $rest $x; $res.Bash = $false; return $res }   # typed "powershell <text>" runs it: -Command is its default
            }
            break
        }
        if ($b -eq 'cmd') {
            for ($x = $k + 1; $x -lt $w.Count; $x++) {
                $o = Get-Unquoted $w[$x] $Bash
                if ($o -match '^/[ckCK](.*)$') { $res.Body = (($Matches[1] + ' ' + (& $rest ($x + 1))).Trim()); $res.Bash = $false; return $res }
            }
            break
        }
        break
    }
    if ($k -gt 0 -and $k -lt $w.Count) { $res.Leaf = ($w[$k..($w.Count - 1)] -join ' ') }
    return $res
}
# Every leaf and body of a command, wrappers removed, nested shells read up to $MaxDepth deep.
function Get-CommandParts([string]$s, [bool]$Bash) {
    $all = New-Parts
    $queue = [Collections.Generic.Queue[object]]::new(); $queue.Enqueue(@($s, $Bash, 0))
    while ($queue.Count) {
        $item = $queue.Dequeue(); $text = [string]$item[0]; $lang = [bool]$item[1]; $d = [int]$item[2]
        if ($d -gt 0) { $all.Bodies.Add($text) }
        $o = New-Parts
        if ((Read-Script $text 0 $lang '' $o) -lt 0) { $all.Bad = $true }
        foreach ($x in $o.Bodies) { $all.Bodies.Add($x) }
        foreach ($l in $o.Leaves) {
            $all.Leaves.Add($l)
            $u = Get-Unwrapped $l $lang
            if ($u.Bad) { $all.Bad = $true }
            if ($u.Leaf) { $all.Leaves.Add($u.Leaf) }
            if ($null -ne $u.Body) {
                if ($d + 1 -gt $MaxDepth) { $all.Bad = $true } else { $queue.Enqueue(@($u.Body, $u.Bash, ($d + 1))) }
            }
        }
        if ($all.Leaves.Count -gt 400) { $all.Bad = $true; break }
    }
    return $all
}

# Hook input, read as UTF-8 and parsed with System.Text.Json (about 150 ms faster than ConvertFrom-Json). Only string
# fields are read.
function Read-HookInput {
    $raw = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.UTF8Encoding]::new($false)).ReadToEnd()
    $in = [ordered]@{}
    $r = [System.Text.Json.JsonDocument]::Parse($raw).RootElement
    function Get-Text($El, [string[]]$Path) {
        foreach ($p in $Path) { $v = [System.Text.Json.JsonElement]::new(); if ($El.ValueKind -ne 'Object' -or -not $El.TryGetProperty($p, [ref]$v)) { return $null }; $El = $v }
        if ($El.ValueKind -eq 'String') { return $El.GetString() }; return $null
    }
    foreach ($k in @('command', 'file_path', 'notebook_path', 'path', 'glob')) { $in[$k] = Get-Text $r @('tool_input', $k) }
    return [pscustomobject]@{ tool_name = (Get-Text $r 'tool_name'); cwd = (Get-Text $r 'cwd'); session_id = (Get-Text $r 'session_id')
                              tool_use_id = (Get-Text $r 'tool_use_id'); permission_mode = (Get-Text $r 'permission_mode'); tool_input = [pscustomobject]$in }
}

# True when the whole command runs one of the kit's read-only scripts in THIS repo's .claude/scripts/ (relative or
# absolute path, any slash) with plain arguments: no $ ` ; & | < > ( ) { } or line break, so nothing else can run.
function Test-KitScript([string]$Cmd, [string]$Proj) {
    # A trailing '2>&1' and/or '| head [-n] N' / '| Select-Object -First N' only shortens read-only output (v0.2).
    $c = [regex]::Replace($Cmd.Trim(), '(?i)\s*\|\s*(?:head(?:\s+-n)?\s+-?\d{1,4}|Select-Object\s+-First\s+\d{1,4})\s*$', '')
    $c = [regex]::Replace($c, '\s+2>&1\s*$', '')
    $m = [regex]::Match($c, '(?i)^(?:&\s*)?(?:(?:pwsh|powershell)(?:\.exe)?(?:\s+-(?:NoProfile|NonInteractive|NoLogo)|\s+-ExecutionPolicy\s+Bypass)*\s+-File\s+)?(?<p>"[A-Za-z0-9_./\\: -]+"|''[A-Za-z0-9_./\\: -]+''|[A-Za-z0-9_./\\:-]+)(?<a>(?:\s+(?:"[^"$`]*"|''[^'']*''|[^\s"''$`;&|<>(){}]+))*)\s*$')
    if (-not $m.Success) { return $false }
    $p = $m.Groups['p'].Value.Trim('"', "'") -replace '\\', '/'
    if ($p -notmatch '(?i)(^|/)\.claude/scripts/(phx-find|sql-refs|pricing-copies)\.ps1$' -or $p -match '(^|/)\.\.(/|$)') { return $false }   # v0.3: no $( ) ; ` or '..' in the path
    $name = $Matches[2].ToLowerInvariant()
    $full = [IO.Path]::GetFullPath([IO.Path]::Combine((Get-Here), $p)) -replace '\\', '/'
    $want = [IO.Path]::GetFullPath([IO.Path]::Combine($Proj, '.claude', 'scripts', "$name.ps1")) -replace '\\', '/'
    if (-not [string]::Equals($full, $want, [StringComparison]::OrdinalIgnoreCase)) { return $false }
    $a = $m.Groups['a'].Value.Trim()
    switch ($name) {
        'sql-refs' { return $a -cmatch '^-(Name|Definition)(?:\s+[A-Za-z_][A-Za-z0-9_]{0,127}){1,5}$' }                              # v0.8: up to 5 names
        'pricing-copies' { return $a -ceq '' -or $a -ceq '-Check' -or $a -ceq '-Changed' -or $a -cmatch '^-Show\s+[A-Za-z_][A-Za-z0-9_]{0,63}$' }   # v0.4: -Show; v0.5: -Changed
        default {                                                                                                                  # v0.8: up to 5 names, then the options
            $t = '(?:"[A-Za-z0-9_ .:-]+"|''[A-Za-z0-9_ .:-]+''|(?!-)[A-Za-z0-9_.:-]+)'
            return $a -match "^$t(?:\s+$t){0,4}(?:\s+-(?:Max\s+\d{1,3}|In\s+(?:`"[A-Za-z0-9_./ -]+`"|[A-Za-z0-9_./-]+)))*`$"
        }
    }
}

function Approve-KitScript {
    [Console]::Out.Write('{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"[kit] read-only kit search script"}}')
    exit 0
}

try {
    $evt = Read-HookInput
    $cmd = [string]$evt.tool_input.command
    if (-not $cmd) { throw 'no command in tool input' }
    $tool = [string]$evt.tool_name
    $proj = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { [string]$evt.cwd }
    if (-not $proj) { throw 'no project directory' }
    if ($evt.cwd -and [IO.Directory]::Exists([string]$evt.cwd)) { $script:Here = [IO.Path]::GetFullPath([string]$evt.cwd) }
    # v0.6: a command that starts with "cd <folder> &&" runs the rest in that folder, so relative paths are resolved
    # from there. Only a plain folder inside the project, only when it is the command's one cd/pushd/Set-Location;
    # anything else (";" after cd, a variable, ~, a second cd, a folder outside the project) keeps the session folder.
    $cdm = [regex]::Match($cmd, '^\s*cd\s+(?<d>"[^"$`~]+"|''[^''~]+''|[^\s;&|$`"''<>()~]+)\s*&&')
    $cds = [regex]::Matches($cmd, '(?i)(?<![\w.-])(?:cd|pushd|popd|chdir|set-location|sl)(?![\w.-])').Count
    $script:LostDir = $cds -gt 0
    if ($cdm.Success -and $cds -eq 1) {
        try {
            $cdDir = [IO.Path]::GetFullPath([IO.Path]::Combine((Get-Here), $cdm.Groups['d'].Value.Trim('"', "'")))
            $projFull = [IO.Path]::GetFullPath($proj).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
            if ([IO.Directory]::Exists($cdDir) -and ($cdDir.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar).StartsWith($projFull, [StringComparison]::OrdinalIgnoreCase)) {
                $script:Here = $cdDir
                $script:LostDir = $false
            }
        } catch { }   # not a usable folder: keep the session folder (the checks then behave as before)
    }

    # RULE kit-script-allow
    # The kit's three read-only search scripts run without a permission prompt, by the relative OR the absolute in-repo
    # path, from Bash or PowerShell. Permission rules match command text only, so an absolute path or the PowerShell tool
    # used to prompt, and "Always allow" then wrote .claude/settings.local.json (VM test 14 Dec, Q1).
    # v0.8: decided first, because it is the most common command: Test-KitScript accepts only plain arguments, so nothing
    # else can run, and the other checks (about 0.4 s) are skipped. When an argument names something those checks look
    # for (a config file, git, a database, network or write command) they all run and decide, as before.
    if (Test-KitScript $cmd $proj) {
        $named = $false
        foreach ($rx in @($SecretFile, $GitWord, $DbTool, $DbCode, $NetTool, $NetCode, $Package, $WriteVerb)) { if ($cmd -match $rx) { $named = $true; break } }
        if (-not $named) { Approve-KitScript }
    }

    $script:branchState = $null
    function Test-ProtectedBranch {
        if ($null -eq $script:branchState) {
            $ErrorActionPreference = 'Continue'          # before 7.2, git's stderr would otherwise stop the script (local to this function)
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
                $bm = [regex]::Match($script:askText, "(?i)$GitPre(branch\b[^;&|\n]*)")
                $names = @((Skip-First ($bm.Groups[1].Value -split '\s+') 1) | Where-Object { $_ -and -not $_.StartsWith('-') })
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

    # Every rule, on one text: the whole command, a nested script (body) or one simple command (leaf). $Raw is the text
    # as written, $Scan the same with commit messages and search patterns blanked (item 7). A block exits at once
    # (blocking wins); a destructive command is only noted, so that a block found in a later part still wins (16d).
    # $Lists: the file-list rules (config reads and searches) need the whole pipe, so they skip single leaves.
    function Test-Rules([string]$Raw, [string]$Scan, [bool]$Lists) {
        $scan = $Scan
        $flat = $scan -replace '["''`]', ''
        $flatAll = $flat -replace '\\', ''
        $writes = [regex]::Replace((Hide-AwkCompare (Expand-PlainVars $scan)), $TempWrite, ' ') -match $WriteVerb      # K4h: temp copies are not repo writes (v0.6: also f=/tmp/x; ... > $f)
        $destructive = Get-DestructiveKind @($scan, $flat, $flatAll)

        # RULE database
        if ($Raw -match $DbTool -and -not ($Raw -match $PlainSearch -and $Raw -notmatch $Chained)) {
            Stop-Call 'database' $DbMsg
        }
        # RULE packages
        if ($Raw -match $Package) {
            Stop-Call 'packages' 'package versions are not changed by Claude. Report it with /compat-check.'
        }
        # RULE config (names)
        foreach ($t in @($scan, $flat, $flatAll)) {
            if ([regex]::Replace($t, $ExclusionText, ' ') -match $SecretFile) { Stop-Call 'config' $ConfigMsg }
        }
        # RULE config (reads)
        if ($Lists -and (Test-UnsafeRead (Expand-PlainVars $scan) $tool)) { Stop-Call 'config' $ReadMsg }
        # RULE config (searches)
        if ($Lists -and (Test-UnsafeSearch (Expand-PlainVars $Raw))) { Stop-Call 'config' $SearchMsg }
        # RULE database (code)
        if ($scan -match $DbCode -or $flat -match $DbCode) { Stop-Call 'database' $DbMsg }
        # RULE network
        foreach ($t in @($scan, $flat, $flatAll)) {
            if ($t -match $NetTool -or $t -match $NetCode -or $t -match $GitRemoteSet) { Stop-Call 'network' $NetMsg }
        }

        # RULE push-force / push-protected
        foreach ($text in @($Raw, $flatAll)) {
            foreach ($m in [regex]::Matches($text, $GitPush)) {
                $tokens = @(($m.Groups[1].Value -replace '["''`]', ' ') -split '\s+' | Where-Object { $_ })
                if ($tokens | Where-Object { $_ -match '[$%(){}*?]' }) { Stop-Call 'git-indirect' $IndirectMsg }
                $flags  = @($tokens | Where-Object { $_.StartsWith('-') })
                $pos    = @($tokens | Where-Object { -not $_.StartsWith('-') })
                foreach ($f in $flags) {
                    $long = if ($f -match '^--([\w-]+)') { $Matches[1] } else { '' }        # 16d: abbreviations too (--forc, --mi)
                    if (($long -and (@('force', 'force-with-lease', 'force-if-includes', 'mirror') | Where-Object { $_.StartsWith($long) })) -or $f -cmatch '^-[A-Za-z]*f[A-Za-z]*$') {
                        Stop-Call 'push-force' 'Claude never force-pushes. Say what needs pushing; the developer decides.'
                    }
                }
                $protectedMsg = 'Claude never pushes to main, Development, QA, Staging or Production. Push a feature branch and open a pull request.'
                if ($flags | Where-Object { $_ -match '^--(a|al|all)$' }) { Stop-Call 'push-protected' $protectedMsg }
                $needCurrent = ($pos.Count -le 1)                  # no refspec: pushes the current branch
                foreach ($p in $pos) {
                    if ($p -match '://|^[^\s/:@]+@[^\s/:]+:|^(?:/|\.{1,2}[/\\]|[A-Za-z]:[/\\]|~)') { Stop-Call 'network' $NetMsg }   # K4f: a URL or path, not a named remote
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
        if ($Raw -match $GitConfigSet -or $flat -match $GitConfigSet -or ($writes -and $scan -match $GitConfigFile)) {
            Stop-Call 'git-config' 'Claude does not change git aliases, includes or push settings: they can hide a push. Ask the developer.'
        }
        # RULE git-pager
        if ($Raw -match $GitGrepPager -or $flat -match $GitGrepPager) {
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
        # RULE released-script
        if ($writes -and ($scan -match $ReleasedScript -or $flatAll -match $ReleasedScript)) { Stop-Call 'released-script' $ReleasedMsg }
        # RULE protected-branch
        if (($writes -or $destructive -or $Raw -match $CommitLike) -and (Test-ProtectedBranch)) {
            Stop-Call 'protected-branch' 'this branch is protected. Create a feature branch first: git switch -c <name>'
        }
        # RULE run-option
        if ($scan -match $RunOption -or $flat -match $RunOption -or $flatAll -match $RunOption) {
            Stop-Call 'run-option' 'this option makes the command run another program or write a file, which the allow list does not expect, so it is blocked. Run the command without it (print to the screen instead of --output/-o; no --pre, --ext-diff, --textconv, pager, editor or -c program settings). If the developer needs it, they run it themselves.'
        }
        if ($destructive -and -not $script:askKind) { $script:askKind = $destructive; $script:askText = $flatAll }
    }

    # 16d: the whole command first (every rule as before), then each body and each leaf the splitter finds.
    $script:askKind = $null; $script:askText = ''
    $scanAll = Get-ScanText $cmd
    Test-Rules $cmd $scanAll $true
    # RULE secret-search
    function Test-SecretSearch([string]$Text) {
        foreach ($sp in (Get-PatternSpans $Text -All)) {
            $pat = $Text.Substring($sp.Index, $sp.Length)
            if ($pat -match $SecretValue) { Stop-Call 'secret-search' $SecretSearchMsg }
            if ($pat -match $SecretWord -and -not $script:askKind) { $script:askKind = 'secret-search' }
        }
    }
    Test-SecretSearch $cmd
    # RULE script-file
    if ($scanAll -match $ScriptRunner) {
        $kitDir = [IO.Path]::GetFullPath([IO.Path]::Combine($proj, '.claude')).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
        foreach ($m in [regex]::Matches($scanAll, $ScriptFile)) {
            $f = $m.Value.Trim('"', "'")
            if ($f -match '[$%*?{}]') { continue }
            try { $full = [IO.Path]::GetFullPath([IO.Path]::Combine((Get-Here), $f)) } catch { continue }
            if (-not [IO.File]::Exists($full) -or $full.StartsWith($kitDir, [StringComparison]::OrdinalIgnoreCase)) { continue }
            if ((New-Object IO.FileInfo $full).Length -gt 2MB) { Stop-Call 'script-file' 'this script is too large for the kit to check, so it is blocked. Ask the developer to run it.' }
            $body = [IO.File]::ReadAllText($full)
            if ($body -match $DbTool -or $body -match $DbCode -or $body -match $ConnString) { Stop-Call 'database' "this script opens a database connection. $DbMsg" }
            if ($body -match $NetTool -or $body -match $NetCode) { Stop-Call 'network' "this script sends data to another computer. $NetMsg" }
        }
    }
    # Fast path (timing): one plain command, with no separator, bracket, quote, escape, redirect or comment and no
    # wrapper or shell word in front, is its own only part, so the splitter is skipped.
    $plain = $scanAll -notmatch '[;&|()`${}<>#!\r\n''"\\]' -and $scanAll -notmatch $WrapperStart
    # v0.6: the parts are split from the text with plain one-time variables filled in (f=/tmp/x; iconv ... > $f), so a
    # part sees the literal path; the whole-command pass above keeps the text as written for every other rule.
    $parts = if ($plain) { New-Parts } else { Get-CommandParts (Expand-PlainVars $scanAll) ($tool -ne 'PowerShell') }
    $seen = [Collections.Generic.HashSet[string]]::new(); [void]$seen.Add($scanAll)
    # A part with no search tool and no git has no pattern or message to blank, so Get-ScanText is skipped for it.
    $needScan = '(?i)\b(?:git|grep|egrep|fgrep|rg|findstr|select-string|sls)\b'
    foreach ($b in $parts.Bodies) { if ($seen.Add($b)) { Test-Rules $b $(if ($b -match $needScan) { Get-ScanText $b } else { $b }) $true } }
    foreach ($l in $parts.Leaves) { if ($seen.Add($l)) { Test-Rules $l $(if ($l -match $needScan) { Get-ScanText $l } else { $l }) $false } }
    foreach ($b in $parts.Bodies) { Test-SecretSearch $b }   # K4f: a search nested in sh -c '...' or $( ) keeps its pattern
    # RULE unparseable
    if ($parts.Bad) {
        if (Test-ProtectedBranch) { Stop-Call 'unparseable' "$UnparseableMsg This branch is protected, so it is blocked." }
        if (-not $script:askKind) { $script:askKind = 'unparseable' }
    }
    # RULE destructive
    if ($script:askKind) {
        $reason = if ($script:askKind -eq 'unparseable') { "[kit] unparseable: $UnparseableMsg" } elseif ($script:askKind -eq 'secret-search') { "[kit] secret-search: $SecretAskMsg" } else { Get-DestructiveReason $script:askKind }
        $mode = [string]$evt.permission_mode
        if ($AskModes -ccontains $mode -and [string]$env:CLAUDE_CODE_ENTRYPOINT -notmatch '^sdk') {
            if ($script:askKind -ne 'secret-search') { $reason += ' Tell the developer exactly what will be lost, and run it only if they agree.' }
            $json = '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"' + ($reason -replace '\\', '\\' -replace '"', '\"') + '"}}'
            [Console]::Out.Write($json)
            exit 0
        }
        [Console]::Error.WriteLine("$reason In this mode the kit can't ask the developer first, so it is blocked. Tell the developer what would be lost; they can run it themselves, or approve it in a session in default mode.")
        exit 2
    }
    if (Test-KitScript $cmd $proj) { Approve-KitScript }       # its arguments named something above, and no rule objected
    exit 0
}
catch {
    [Console]::Error.WriteLine('[kit] guard-error: the command guard could not check this call, so it is blocked (the kit blocks when it is unsure). Next: tell the user; check that git is on PATH, and see .claude/docs/install.md (Requirements). Do not retry or work around it.')
    exit 2
}
