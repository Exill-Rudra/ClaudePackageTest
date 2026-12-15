# Evaluation A: how to re-run it

**Kit version for this week's evaluations (set 15 Dec):** A, B and C all run on tag `eval-a-freeze` (v0.3-clean, commit 5c3cdc3), so the three results are comparable. Check out that tag before a run: `git checkout eval-a-freeze`. Later commits on `main` (v0.4-dev, v0.4-lessons) are not evaluated this week.

Evaluation A compares **plain Claude Code** with **Claude Code + the kit** on the same knowledge questions (`knowledge/questions.yaml`: 15 knowledge + 2 intent items), 2 runs each. The runner is `run-eval.ps1` (PowerShell 7, runs in WSL).

## What the grader sees, and what they don't

- `results/<date>/<label>/` names the arm on every answer (`answers/A01-kit-r1.md`, `runs.csv`). **It is not shown to the grader.**
- Only the **blind pack** (`results/<date>/<label>/blind/*.md`) goes to Ketan. Each sheet has one question and the two **valid** run-1 answers labelled **X** and **Y** in random order. If an arm has no valid run-1 answer (after the re-run, see Validity), its slot reads **"No valid answer"**, with the same wording for either arm, and the private map says why.
- The X/Y → arm map, the snapshot folder → arm map, and the per-sheet removal and mask counts are written only to `delivery/06-eval-private/A-blind-map.md` (never committed, decision 25).
- **Blinding is partial.** In the blind pack only, the same rule is applied to both answers:
  1. Both arms' snapshot folder paths (absolute and `~/` form) are stripped from both answers, so paths read as `PhoenixRepository/…` whichever arm wrote them.
  2. Text *about project documentation* is **dropped**: a heading that mentions it takes its whole section, a bullet takes its sub-bullets, and in a paragraph only the mentioning sentences go, plus a directly following sentence that starts with It/This/That/These/Those/They. Doc mentions are **only** the kit's own names: `.claude/`, `CLAUDE.md`, "handbook", "pricing note", "stock note", "orders note", "module note(s)", `docs/modules`, `/…-update`, `kit-update`, "verified-at", `5b26475…`, "the kit" and "kit's". Bare "note(s)" and "kit" never count, because "credit note", "delivery note" and "PE kit" are ERP terms.
  3. Any such phrase left after that is masked as `[project doc]`.

  A self-test runs before every blind pack and stops it if ERP sentences ("credit note", "delivery note", "PE kit") are removed or a pricing-note section is kept. The sheet carries no "removed" marker. Removed items and mask counts per answer are recorded only in the private map. Other differences in style can still reveal the arm. **Ketan is told this before grading.** The full answers stay unchanged in the results folder.
- Answer keys live only in `delivery/06-eval-private/` and are never read by the runner or committed.

## Prerequisites (WSL)

| Tool | Install | Used for |
|---|---|---|
| PowerShell 7 | `sudo snap install powershell --classic` (binary: `/snap/bin/pwsh`) | the runner |
| git-filter-repo | `sudo apt-get install -y git-filter-repo` | removing files from history, redacting values |
| gitleaks 8.16 | `sudo apt-get install -y gitleaks` | second secret scanner. 8.16 syntax: `gitleaks detect --source <repo>` (history) and `--no-git` (tree), with `--redact` |
| python3 + PyYAML | Ubuntu default | secret rules, reading question text |
| dotnet SDK | already installed | build check of the redacted tree |
| Claude Code | `~/.local/bin/claude`, logged in | the runs |

## Steps

```
pwsh eval/run-eval.ps1 -Date 2026-11-26 -Build
pwsh eval/run-eval.ps1 -Date 2026-11-26 -Label full -Questions all -Runs 1,2 -BlindPack
```

A dry run of one question: `-Label dryrun -Questions A01 -Runs 1 -BlindPack`. A label folder that already exists is never overwritten.

### 1. Snapshots (`-Build`)

Both arms come from one build, under `~/phoenix-eval/<date>/a/Phoenix-ERP` and `~/phoenix-eval/<date>/b/Phoenix-ERP`. The folder names are neutral and the repo name is the same, so no path the model sees names its arm. Which letter is which arm is drawn at random at build time and recorded only in `snapshot.json` (`arm_dirs`) and the private blind map. Not `/tmp`: Claude Code does not auto-load project instructions under its temp path (seen 25 Nov).

Snapshots built before 29 Nov under `{plain,kit}` are moved once with `-Relocate` (`mv`, no rebuild, then the checks below on both arms). `-Recheck` re-runs the checks at any time and updates `snapshot.json`.

1. `git clone --no-local --single-branch --branch Staging/V9.0.0.1 --no-tags` from the WSL clone. The head must be `5b26475`.
2. One `git filter-repo` pass over all history:
   - removes `appsettings*.json`, `App.config`, `*.pubxml`, `*.pfx`, `*.publishsettings`, `*.Designer.cs` (`--invert-paths`);
   - redacts secret-like values with the rules in `snapshot/secret_rules.py`. Rules replace only the **content of a quoted string literal** (or a value with a fixed token format) with `***REDACTED***`, never an identifier or code. UTF-16 files (`1_DBObjects.sql`) are handled too.
3. The remote, every other ref, tags and the reflog are removed; `git gc --prune=now`.
4. Build check: `dotnet build PhoenixRepository/Phoenix.Repository.csproj` on an archive of the redacted tree (outside the snapshot).
5. Two identical copies. The kit arm gets `kit-v0.1/.claude/` (no README, no `eval/`). Both arms have `.claude/` in `.git/info/exclude`, so `git status` looks the same.
6. Checks, in **both** arms (a failed check makes the snapshot invalid and stops the run):
   - `git for-each-ref` shows one branch; no tags, no remote, empty reflog;
   - `git log --all -- .claude eval` prints nothing;
   - `claude-kit` appears in no blob of any commit and in no commit message. This reads every reachable blob once; it is equivalent to `git grep -i claude-kit $(git rev-list --all)`, which re-greps 11k trees;
   - none of the removed file names appears in `git log --all --name-only`;
   - secret re-scan (the rules, tree + history, plus gitleaks history + tree) finds 0 hits;
   - no `eval/`; plain arm has no `.claude/`; the kit arm's `.claude/CLAUDE.md` matches `kit-v0.1`;
   - the arm's folder path contains neither "plain" nor "kit".

File names with secret-like hits go **only** to `delivery/06-eval-private/A-snapshot-redactions.md`. Everywhere else shows counts.

**Hash rewrite (known handicap for the kit arm).** filter-repo rewrites history, so commit `5b26475` has a new id in both snapshots. The mapping is recorded in `~/phoenix-eval/<date>/snapshot.json` and `results/<date>/<label>/snapshot.md`. The kit notes' `@ 5b26475` tags do not resolve inside the snapshot.

| Date | Original | Rewritten |
|---|---|---|
| 2026-11-26 | `5b26475` | recorded in `snapshot.md` after the build |

### 2. Pre-flight (every run)

Before any question, one call per arm asks for two lines: `PROJECT:` (first line of any CLAUDE.md or project instructions, or NONE) and `ORG:` (first line of any organization-level instructions, or NONE). Result: `preflight.md`.

- **Pass rule (decision 29):** the plain arm says `NONE` for PROJECT, and the ORG line is the same in both arms. Anything else stops the run. The kit arm's PROJECT line is recorded only.
- **Org-level instructions.** The Claude account used for the runs carries organization instructions. They are **Exillar's account settings, not Innovation's**, and are the same in both arms, so they do not favour either arm. They are recorded as *"present (account-level, identical in both arms)"* with the start of their first line only, as the model quotes it (at most 30 characters; dry run 27 Nov: `<accuracy_and_honesty>`), in every `runs.csv` row, every answer file, `preflight.md` and the report. The rest of them is never printed or recorded.

### 3. Runs

Same conditions in both arms, one call per question × arm × run, run one after another. **Arm order alternates by question:** odd ids (A01, A03, …) run plain first, even ids run kit first; the same order in every run and for re-runs. Each row records it in `arm_order`.

```
claude -p "<question text>" --model claude-opus-5-5 --max-turns 40 \
  --permission-mode default --output-format stream-json --verbose \
  --allowedTools Read Grep Glob "Bash(git log:*)" "Bash(git show:*)" "Bash(git blame:*)" \
    "Bash(git grep:*)" "Bash(git diff:*)" "Bash(iconv:*)" "Bash(grep:*)" "Bash(rg:*)" \
    "Bash(ls:*)" "Bash(wc:*)" \
  --disallowedTools WebFetch WebSearch Edit Write NotebookEdit
```

- **Model** pinned to the full id `claude-opus-5-5`, recorded per run.
- **`--max-turns 40`**: a comparable pricing-list question used 13 turns; git-history and SQL questions need about 25; 40 leaves headroom and caps a runaway.
- **Timeout 15 min per call**: 40 turns at about 20 s each is about 13 min; the process tree is killed after 15.
- Never `--bare`, never `--continue`: a new session per call.
- Only the `question` field is sent. Other fields in `questions.yaml` are never read by the runner.

**Isolation.** Each call gets a fresh `CLAUDE_CONFIG_DIR` under `~/phoenix-eval/<date>/cfg/`, named by a random id only (no arm or question in the name). The login file is copied in (mode 600) and the whole directory is deleted when the call ends, also on failure, timeout or Ctrl+C. On Ctrl+C or an error the runner first kills the `claude` process tree, then deletes the directory. No user-level CLAUDE.md, memory, settings or plugins exist there, and auto-memory cannot carry over between questions. All `CLAUDE*` and `ANTHROPIC*` variables are removed; `DISABLE_AUTOUPDATER=1`. Credentials are never printed or logged.

### 4. Validity (per run)

A run is **invalid** if any of these hold:
- `claude_code_version` or `permissionMode` missing from the init message (decision 27), or permissionMode is not `default`;
- the model is not `claude-opus-5-5`;
- timeout;
- **handbook check fails.** For the same question and run, the first API call's input tokens (input + cache creation + cache read) in the kit arm must exceed the plain arm's by at least 1,500 (the handbook is about 1,900 tokens as loaded). This marks the kit run `handbook_loaded = yes` and the plain run `no`. Otherwise both runs are flagged.

Hitting `--max-turns` is not invalid; the exit subtype is recorded and the answer is graded as it is.

**Re-run once.** Each run marked invalid is run again once, with the same arm, question and run number (attempt 2). A handbook-check failure marks both arms, so both re-run. The handbook delta for attempt 2 uses the latest attempt of each arm. Both attempts are recorded in `runs.csv` (`attempt` 1/2, each with its own `answer_file`). An attempt 2 that is still invalid is not run again. The blind pack uses only a **valid** run-1 answer; otherwise the slot reads "No valid answer" (see above).

## Outputs

`results/<date>/<label>/`:
- `runs.csv`: question id, type, arm, run, attempt, arm order, answer file, validity, handbook flag and token delta, org-instructions flag, version, permissionMode, model, exit status and subtype, timeout, turns, duration, cost, input/cache/output tokens, tool-call count, files read, and the exact flags.
- `answers/<id>-<arm>-r<run>.md` (attempt 2: `…-r<run>-a2.md`): one per answer, with the tools called and paths read.
- `preflight.md`, `snapshot.md`, `blind/<id>.md`.

The raw stream-json of every call is kept outside the kit, in `~/phoenix-eval/<date>/raw/`.
