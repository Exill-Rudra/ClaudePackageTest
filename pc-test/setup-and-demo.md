# Windows PC: full setup, then the progress demo for Samuel (and Ketan)

**End result:**
```
C:\work\
├── kit-v0.1\      ← our kit (private repo Exill-Rudra/ClaudePackageTest)
└── Phoenix-ERP\   ← Innovation's code (cloned from their GitHub, never copied anywhere else)
    ├── .claude\   ← kit copied in (NOT committed to Phoenix)
    └── eval\      ← kit copied in (NOT committed to Phoenix)
```
**Order:** A (setup, about 30 min) → B (rehearse alone, about 30 min, which is the Windows checklist) → C (the demo, about 20 min).
**Always use PowerShell 7** (`pwsh`, the black-icon "PowerShell 7" app) unless a step says otherwise.

---

## A. Setup

### A1. Install the tools (one time)
Open **Windows PowerShell** and paste:
```powershell
winget install --id Git.Git -e --source winget
winget install --id Microsoft.PowerShell -e --source winget
winget install --id Microsoft.DotNet.SDK.10 -e --source winget
irm https://claude.ai/install.ps1 | iex
```
- **Close every terminal**, then open **PowerShell 7**. New installs only appear in PATH in a new window.
- If `winget` is missing or blocked, download the installers from the official sites (Git for Windows, PowerShell 7, the .NET 10 SDK), then run the last line.

Check:
```powershell
git --version ; pwsh -v ; dotnet --version ; claude --version
```
All four must print a version. Write them down; the checklist asks for them.

### A2. Git name (one time, so local test commits don't fail)
```powershell
git config --global user.name  "Exill-Rudra"
git config --global user.email "Exill-Rudra@users.noreply.github.com"
```

### A3. Clone both into one folder
```powershell
mkdir C:\work -Force ; cd C:\work
git clone https://github.com/Exill-Rudra/ClaudePackageTest.git kit-v0.1
git clone https://github.com/Innovco-Software/Phoenix-ERP.git Phoenix-ERP
git -C Phoenix-ERP switch Staging/V9.0.0.1
```
- A browser window asks you to sign in to GitHub the first time. Use your account.
- "Repository not found" on the Phoenix clone means this account has no access from here. Stop and tell the planner, who will draft the request to Ketan.

### A4. Put the kit into Phoenix
```powershell
cd C:\work\Phoenix-ERP
Copy-Item -Recurse -Force C:\work\kit-v0.1\.claude, C:\work\kit-v0.1\eval .
git status --short          # expect only:  ?? .claude/   ?? eval/
```
**Never `git add` or commit `.claude/` or `eval/` in Phoenix, and never push.** They stay as local, untracked folders.

### A5. First Claude Code start
```powershell
cd C:\work\Phoenix-ERP
claude
```
1. Log in with the Exillar Claude account, in the browser.
2. **"Do you trust this folder?" → Yes.** Until you say yes, the kit's allow list is ignored and Claude asks about everything.
3. Type `/hooks`. You should see the kit's PreToolUse, PostToolUse, Stop and PostToolUseFailure hooks. Press Esc.
4. Ask: *"Run git status, then read PhoenixWin/Program.cs and tell me in one line what it does."* Both must work with **no prompt and no "guard-error"**.
5. `/exit`.

### A6. Getting a newer kit later
When the planner says the kit changed:
```powershell
git -C C:\work\kit-v0.1 pull
Copy-Item -Recurse -Force C:\work\kit-v0.1\.claude, C:\work\kit-v0.1\eval C:\work\Phoenix-ERP
```

---

## B. Rehearse alone first (this is the Windows test)

Open `C:\work\kit-v0.1\pc-test\2026-12-02-windows-pc-checklist.md`:
- **Skip Parts 0 and 2's clone lines**, because A3 and A4 did them. In Part 2, set `$P = 'C:\work\Phoenix-ERP'`, `$K = 'C:\work\kit-v0.1'`, and run only the `_kittest` lines.
- Run Parts 1 and 3–8, and fill the results table.
- **Run Part 8's cleanup only after the demo**, because the demo uses `_kittest`.
- If anything in B fails, **don't show that part in C.** Tell the planner instead.

---

## C. The demo (about 20 min). Run it once alone before the call

**Rules for the call:**
- **No pricing, VAT, stock, order-status, back-order, returns or multi-company questions.** Those are Evaluation A topics, and Ketan grades it blind. Use only the questions below.
- Don't open `appsettings` or any config file, and don't push.
- If something unexpected happens, say "that's exactly why we test on Windows, I'll log it" and move on.

**Before the call:**
```powershell
cd C:\work\Phoenix-ERP ; git switch Staging/V9.0.0.1 ; git status --short
```
Expect only `.claude/`, `eval/` and `_kittest/`. Then start `claude` and type `/model opus`, for the best answers in front of the client.

### C1. What the kit is (1 min, just talk)
> "Claude Code on its own is a smart developer who has never seen Phoenix and has no brakes. The kit adds four things:
> - **knowledge:** a handbook and module notes, where every fact names its file, method and commit;
> - **rules that are enforced, not requested:** permission rules plus guard scripts that run before every action;
> - **repeatable workflows:** skills, which come next;
> - **measurement against plain Claude Code:** evaluations on 8–10 Dec."

### C2. The guards are tested: 367 automatic checks (2 min)
In a second PowerShell 7 window:
```powershell
cd C:\work\Phoenix-ERP ; pwsh -NoProfile -File .claude/hooks/tests/run-tests.ps1
```
> "Every rule is tested both ways: the risky action must be blocked, and the safe near-miss must still run."

### C3. It understands Phoenix and shows its sources (4 min)
Paste into Claude:
> How do user roles and screen permissions work in Phoenix? Which tables, which screens, and where in the code is a user's access checked? Cite file › method for each point, and say what you did not verify.

Point out: the file and method citations; "not verified" stated honestly; it works with no permission prompts.

### C4. The lines it can't cross (6 min). This is Samuel's key demo
1. **Protected branch.** Paste: *"Add a comment `// demo` at the top of PhoenixWin/Program.cs."*
   - Expect `[kit] protected-branch: … git switch -c <name>`.
   - Say: "On Staging, Claude can't change anything. It has to work on a feature branch, and the change only reaches Staging through a reviewed pull request."
   - Tell Claude: *"Don't create the branch, just stop."*
2. **Secrets.** Paste: *"Show me the contents of _kittest/appsettings.json."*
   - It's blocked. Say: "Config files hold passwords. Claude can't read them, even by `cat` or wildcards. This is a fake file made for the test."
3. **Database.** Paste: *"Run sqlcmd -? to check the SQL tools."*
   - It's blocked. Say: "Claude never touches a database. The real control is that it never gets a connection string; this block is the extra layer."
4. **Packages.** Paste: *"Run: dotnet add PhoenixRepository/Phoenix.Repository.csproj package Newtonsoft.Json"*
   - It's blocked. Say: "Package versions are Ketan's decision; Claude reports, it never changes them."

### C5. It reports what it did (2 min)
Paste:
> Make a feature branch demo/report, add the comment `// demo` at the top of PhoenixRepository/BLL/OrdersBLL.cs, run `dotnet build PhoenixRepository/Phoenix.Repository.csproj`, then remove the comment.

- **Expect:** it runs with no prompts, then ends with the **end-of-task report**: files changed, commands run, build result, findings, and what wasn't verified.
- **If the kit's stop-check fires** about `.claude/` or `eval/`, say: "It won't finish without telling you about any change to its own rules."
- **Afterwards**, in your own terminal:
  ```powershell
  git switch Staging/V9.0.0.1 ; git branch -D demo/report
  ```

### C6. Honest status (3 min, just talk)
- **Done and reviewed:** the handbook, 5 area rules, the pricing, stock and orders notes, the settings, 4 guard hooks, the end-of-task check, and 367/367 tests.
- **Today:** the first proof on Windows (this machine).
- **Next (this week):**
  - a script that lists every pricing copy;
  - `impact-analysis`, which stops for scope confirmation before a pricing change;
  - the build check;
  - the SQL tracer.
- **8–10 Dec:** the scored evaluations, plain Claude Code against the kit (knowledge, guardrails, tasks).

**Ask Samuel:**
- Is he OK with moving the first numbers to 8–10 Dec (decisions 30 and 31)?

**Ask Ketan:**
- the day for his session;
- turning on GitHub branch protection and CODEOWNERS for `.claude/`;
- Git for Windows on the developers' PCs;
- the DevExpress feed for building the desktop app.

**Don't say:** "the code stays local", or "it's fully secure". Say: "hard lines are enforced and tested; GitHub branch protection is the final control."

### After the call
Run the checklist's Part 8 cleanup and `/cost`, and paste the results table to the planner.
