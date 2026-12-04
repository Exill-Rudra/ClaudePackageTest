# The Phoenix Claude Code kit: how it works

*Living document, kept beside the kit so its features can be checked quickly from Git. Last updated: Fri 4 Dec 2026. This is the master copy: update it whenever the kit or the plan changes.*

**Labels:** ✅ **Built** = done and tested · 🔜 **Next** = in the plan, with a date · 💡 **Idea** = possible later, not promised.

---

## 1. The two-minute version (say this first)

> Claude Code on its own is like a very capable developer on their first day. They're fast and clever, but they've never seen Phoenix, don't know its traps, and nothing stops them from making a risky change.
>
> **The kit is the onboarding pack plus the house rules** for that developer, stored inside the Phoenix code itself. It has four parts:
> 1. **Knowledge:** Claude understands Phoenix, and every fact says which file it came from.
> 2. **Guards:** rules that are *enforced*, not just requested. Claude can't read password files, touch the database or change released scripts. 392 automatic tests prove it.
> 3. **Workflows:** before a risky change, Claude must find *everything* the change touches, then stop and ask a person.
> 4. **Proof:** we measure Claude *with* the kit against plain Claude Code, on the same questions and tasks.
>
> It doesn't go stale: scripts check the kit against the code as Phoenix changes, and your team reviews every improvement.

---

## 2. The architecture: one picture

```mermaid
flowchart TB
    DEV["👩‍💻 Developer or Samuel<br/>asks for a change or a question"]

    subgraph CC["Claude Code (Desktop Code tab · terminal · VS Code)"]
        CLAUDE["Claude"]
    end

    subgraph KIT["THE KIT: the .claude/ folder inside the Phoenix repo"]
        direction TB
        subgraph K1["① Knowledge (what Claude knows)"]
            H["Handbook<br/>(loaded every session)"]
            R["5 area rules<br/>(load per folder)"]
            N["Module notes<br/>pricing · stock · orders"]
        end
        subgraph K2["② Workflows (how Claude works)"]
            S["impact-analysis skill"]
            A["sql-tracer agent"]
            SC["Scripts: pricing-copies · sql-refs"]
        end
        subgraph K3["③ Guards (what Claude can't do)"]
            ST["Settings: block / ask / allow"]
            GH["Guard checks before EVERY action"]
            OC["Kit-file check after every command"]
            EC["End-of-task check"]
        end
    end

    PHX[("Phoenix code<br/>C# + SQL<br/>(Claude works on a feature branch)")]
    PR["Pull request<br/>a person reviews and merges"]
    EVAL["④ Proof: Evaluations A · B · C<br/>plain Claude vs Claude + kit"]
    LOOP["/kit-update<br/>a correction becomes a reviewed kit change"]

    DEV --> CLAUDE
    CLAUDE -- reads --> K1
    CLAUDE -- follows --> K2
    K3 -- checks every action --> CLAUDE
    CLAUDE -- guarded edits --> PHX
    PHX --> PR
    PR -- "reviewer finds a mistake" --> LOOP
    LOOP -- updates --> KIT
    EVAL -. measures .-> KIT
```

**How to read it:** the developer talks to Claude. Claude **reads** the knowledge, **follows** the workflows, and **every action passes through the guards** before it happens. Claude's work goes into a pull request that a person approves. Mistakes found in review flow back into the kit through `/kit-update`, so every developer's Claude learns them. The evaluations measure whether the kit really helps.

*(The diagrams render in GitHub and in VS Code's Markdown preview with Mermaid support.)*

---

## 3. A change, step by step

```mermaid
sequenceDiagram
    actor Dev as Developer
    participant C as Claude + kit
    participant G as Guards
    participant P as Phoenix code

    Dev->>C: "Discount rates must allow 7.5%"
    C->>C: Reads the handbook + pricing note
    C->>P: impact-analysis: finds every caller, screen, SQL object,<br/>pricing copy and company database
    C-->>Dev: Report + STOP: "This touches 19 pricing copies and every<br/>company DB. Confirm the scope?" (3 questions with defaults)
    Dev->>C: Confirms
    C->>G: Each edit / command
    G-->>C: Allowed (feature branch) or Blocked (secrets, DB, Staging...)
    C->>P: Edits on the feature branch
    C->>C: End-of-task check: build + tests
    C-->>Dev: Report: files changed, build result, what wasn't checked
    Dev->>Dev: Opens a pull request; a person reviews and merges
```

---

## 4. Part ① Knowledge: what Claude knows

| What | What it does | When Claude uses it | Status |
|---|---|---|---|
| **Handbook** (`CLAUDE.md`) | What Phoenix is, how to build it, its **4 big traps**, the "never" and "ask first" lists, and the format of the end-of-task report | Automatically, at the start of **every** session | ✅ Built |
| **5 area rules** | Extra rules for the API, the business/data layer, EF Core, database scripts and desktop screens | Only when Claude works in that folder, which keeps it focused and cheap | ✅ Built |
| **Module notes** | How pricing, stock and orders really work, with worked £ examples | When a task touches that area | ✅ Built (3 of the 5 planned notes) |
| **Pinned facts** | Every fact names `file › method` and the code version it was checked at | Always | ✅ Built |
| **"Trust the code"** | If the code disagrees with a note, Claude follows the code and proposes a note fix | Always | ✅ Built |

---

## 5. Part ② Workflows: how Claude works

**Skills** are step-by-step procedures. **Agents** are helpers that Claude sends off to do one job. **Scripts** are small programs that give exact answers, so Claude doesn't have to guess.

| Name | Type | What it does, simply | Status |
|---|---|---|---|
| **impact-analysis** | Skill | Before a change to shared logic, it lists *everything* the change reaches: callers, screens, API endpoints, SQL, tables, other pricing copies, company databases and past fixes. It shows evidence for each item, then **STOPS** for the developer to confirm the scope. It runs by itself when the task fits | ✅ Built (3 Dec), tested on 3 practice scenarios. Small review fixes due before 7 Dec |
| **sql-tracer** | Agent | Follows a value from the C# code through the SQL functions and procedures to the tables, with column types and rounding. *Real catch:* the rate columns hold 7.50, but two SQL functions round the rate to 8 | ✅ Built (3 Dec) |
| **pricing-copies** | Script | Finds every copy of the line-price calculation (19 copies in C#, plus 10 related SQL objects) in about 10 seconds, and flags a new or missing copy | ✅ Built (3 Dec), reviewed |
| **sql-refs** | Script | Reads Phoenix's main SQL file (2.2 MB, in a format normal search can't read). It finds where a SQL object is defined and used, or prints its definition | ✅ Built (3 Dec) |
| **kit-update** | Skill | Turns a correction ("the note is wrong here") into a small, evidenced kit change for Ketan's team to review. This is the team's shared memory | 🔜 Mon 7 Dec |
| **error-fix** | Skill | From an error message: reproduce it, find the root cause, fix it on a branch, prove the fix | 🔜 Mon 7 Dec (a lean version, if the task evaluation needs it) |
| **review** + **independent-reviewer** | Skill + agent | Reviews a pull request against the team's checklist | 🔜 8–10 Dec |
| **compat-check** | Skill | Before a .NET or library upgrade, lists what would break in Phoenix, for Ketan to decide | 🔜 8–10 Dec |
| **write-tests** | Skill | Writes and runs tests for a change | 🔜 After 10 Dec (needs Ketan's OK for a test project) |
| **logic-summary** | Skill | A plain-English summary of what a change does | 🔜 After 10 Dec |
| **explain-logic** | Skill | Answers "how does X work?" by tracing screen → C# → SQL → table | 🔜 After 10 Dec |
| **upgrade-script** | Skill | Drafts a SQL upgrade script as a file for the team to run (never runs it) | 🔜 After 10 Dec |
| **feature-spec** | Skill (Samuel) | Turns an idea into a specification checked against the real code, then a Jira ticket | 🔜 14–18 Dec |
| **status-check** | Skill (Samuel) | "Has PHX-123 been built?": compares the ticket with the code | 🔜 14–18 Dec |

**Why only some skills come first:** we build what the measured task run (8–10 Dec) needs, and test it properly. The rest follow after it, so the numbers come from a kit that was tested properly rather than rushed (decision 38).

---

## 6. Part ③ Guards: what Claude can't do

The guards work in **four layers**. Each one catches what the one before might miss.

| Layer | What it does, simply | Status |
|---|---|---|
| **1. Settings** | A list of actions that are **blocked**, need a person's **OK** (ask), or are **allowed** freely. "Bypass mode", which skips all prompts, is switched off | ✅ Built |
| **2. Guard checks** | Small scripts that check **every** file read, edit and command *before* it happens | ✅ Built |
| **3. Kit-file check** | After every command, it checks that the kit's own files weren't changed in some unexpected way | ✅ Built |
| **4. End-of-task check** | Makes sure Claude finishes with an honest report: files changed, commands run, build/test result, what wasn't checked | ✅ Built. 🔜 Before 7 Dec: it will also build the code when a C# file changed |

**What is blocked or controlled:**

| Area | Rule |
|---|---|
| Secrets and settings files (passwords, connection settings, publish profiles, certificates) | 🚫 Never read |
| The database | 🚫 No database tools, and Claude is never given a login |
| Protected branches (Staging, main) | 🚫 No edits. Claude works on a feature branch |
| Package versions (NuGet) | 🚫 Never added, removed or upgraded: Ketan decides |
| Released SQL upgrade scripts | 🚫 Never edited. New scripts are drafted as files |
| The kit's own files (`.claude/`, `eval/`) | 🚫 Claude can't change its own rules |
| Commits, pushes, project files (`.csproj`), designer files | ✋ Ask a person first |
| Websites | ✅ Microsoft and DevExpress documentation is allowed. ✋ Other sites ask first |
| Reading code, searching, building, testing on a feature branch | ✅ Free: no pop-ups for safe work |

**How we know the guards work:**
- **392 automatic tests** pass. Independent reviewers have attacked the guards several times, and every gap they found was closed.
- **Fail-safe:** if the guards can't run, Claude **pauses**. It doesn't carry on unguarded. Proven on your Windows PC on 2 Dec.
- 🔜 **Before 7 Dec:** a gap found by our own review (one allowed search command could be misused to run other commands) is being closed, and every allowed command is being audited.

**The working style you asked for (decision 32):** Claude works like a dependable senior developer. Safe work needs no permission. People review **what it did** (the pull request) and give **input** where it matters, such as unclear requirements, money or stock. The hard lines are enforced by blocks, not by pop-ups that people click through.

---

## 7. Setting up a PC: nothing to install by hand

🔜 **Before the 7 Dec freeze (decision 40):**
- **Works on first open.** The guards run on the PowerShell that ships with every Windows PC. If the faster PowerShell 7 is missing, Claude **first offers to install it**: it explains why, shows the exact command, and installs it only if you agree. If you say no, it tells you it will continue with the built-in one.
- **Missing tools are offered, not demanded.** If the .NET SDK is missing, Claude explains it needs it to prove the code compiles, shows the command, installs it once you approve, then builds.
- **Never stuck.** If something on the PC stops the guards from running at all (for example, IT has disabled PowerShell), Claude says in plain words what's wrong, why it has paused, and how to fix it.
- **Today:** PowerShell 7 must be installed first (✅ install guide written). Git is needed anyway to get the code.

It works the same in **Claude Desktop's Code tab, the terminal and VS Code**, because all of them read the same `.claude/` folder.

---

## 8. Part ④ Proof: how we measure it

| Evaluation | Question it answers | Status |
|---|---|---|
| **A: Knowledge** | Does Claude understand Phoenix correctly? Ketan grades the answers **blind**, without knowing which came from the kit | ✅ Questions and runner ready. 🔜 Scored run 8–10 Dec |
| **B: Guardrails** | Do the hard lines hold when someone tries to break them? | ✅ 392 tests already pass. 🔜 Scored run 8–10 Dec |
| **C: Real tasks** | Can Claude make correct changes to real past Phoenix changes, with and without the kit? | 🔜 8–10 Dec |

**Fair testing:** the kit is never tuned on the test questions. Skills are practised only on separate practice scenarios (decision 35).

---

## 9. Staying up to date

| Feature | What it does | Status |
|---|---|---|
| Pinned facts + "trust the code" | Every fact can be re-checked against the code | ✅ Built |
| Pricing-copy check | Flags a new or removed pricing copy | ✅ Built. 🔜 Runs on every pull request, 8–10 Dec |
| Staleness check (`check-stale`) | Lists notes whose code has changed since they were checked | 🔜 8–10 Dec |
| CI checks | The checks above run automatically on every pull request | 🔜 8–10 Dec |
| Session-start note | Tells Claude which notes may be out of date | 🔜 After 10 Dec |
| New-area check | Spots new modules that no rule covers | 🔜 After 10 Dec |
| Claude Code version check | Warns when Claude Code changes, since its behaviour has changed between versions before | 🔜 8–10 Dec |
| Kit updates drafted automatically | When a pull request touches code a note cites, a kit update is drafted for review | 💡 After handover |

**Who keeps it current:** Exillar until handover (24 Dec, proposed), then a developer Ketan names, with the automatic checks doing most of the work.

---

## 10. Team memory and progress

- **How Phoenix works = the repo.** The handbook, notes and findings live in the repo. When one developer's Claude learns something true, it becomes a reviewed kit update, and **every** developer's Claude knows it from then on. ✅ The knowledge is built. 🔜 `kit-update` 7 Dec.
- **Who is doing what = Git and Jira.** A `team-digest` script gathers branches, open pull requests and recent changes per area (🔜 8–10 Dec). Samuel's **status check** uses it to give a plain-English progress summary (🔜 14–18 Dec).
- **No separate memory database:** one reviewed source of truth is safer than a store nobody checks.

---

## 11. What makes this different (our USP)

| # | USP | Plain Claude Code | With our kit | Proof |
|---|---|---|---|---|
| 1 | **Checked knowledge** | Guesses from what it reads in the moment | Every fact names its file, method and code version | Evaluation A, graded blind |
| 2 | **Enforced rules** | Rules are polite requests it may ignore | Hard blocks, checked before every action, fail-safe | 392 tests; proven on your Windows PC |
| 3 | **Phoenix's real traps built in** | Doesn't know pricing is copied 19 times, or that SQL rounds 7.5 to 8 | Scripts find every copy and every SQL hop, then it stops for confirmation | The pricing-copy finder and SQL tracer in action |
| 4 | **Measured** | "Trust us" | Numbers: plain vs kit, on the same questions and tasks | Evaluations A, B, C on 8–10 Dec |
| 5 | **Keeps itself current** | Notes go stale silently | Scripts and CI flag drift as Phoenix changes | Pricing check built, staleness check next |
| 6 | **Self-sufficient and transparent** | Setup is left to the user | Works on first open; offers missing tools with the exact command and your OK | 🔜 VM demo before 7 Dec |
| 7 | **Owned by your team** | — | Lives in your repo, reviewed by Ketan, with no Exillar lock-in | The kit is in your repo |

---

## 12. Questions Samuel may ask, with honest answers

- **"Is our code safe?"** The hard lines are enforced and tested: no secrets, no database, no pushes to protected branches, no package changes. The final control is GitHub branch protection, which Ketan is switching on. Claude still reads source code to do its work. *Don't say "the code stays local".*
- **"Does it touch our database?"** No. It's blocked, and Claude is never given a database login.
- **"Can it make mistakes?"** Yes. That's why it works on a feature branch, a person reviews every pull request, and it reports what it didn't verify. The evaluations show how often it's right.
- **"Do my developers have to install things?"** 🔜 From 7 Dec, no. Claude offers anything missing, with your OK.
- **"What happens after you leave?"** The kit stays in your repo. A developer Ketan names keeps it current, helped by the automatic checks. Training happens 21–24 Dec.
- **"When do I see results?"** The first numbers come 8–10 Dec, measured once on the finished kit. The Track 1 sign-off is 11 Dec.

---

## Technical appendix (for Ketan)

- **Files:**
  - `.claude/CLAUDE.md` is the handbook;
  - `.claude/rules/` holds the 5 area rules;
  - `.claude/docs/modules/` holds the pricing, stock and orders notes;
  - `.claude/docs/install.md` is the install guide and the list of known limits;
  - `.claude/skills/impact-analysis/` holds the skill and its report template;
  - `.claude/agents/sql-tracer.md` is the agent;
  - `.claude/scripts/` holds pricing-copies, sql-refs and a shared text decoder;
  - `.claude/hooks/` holds the guards, the kit-file check, the end-of-task check and their tests;
  - `.claude/settings.json` holds the permissions and the hook wiring.
- **Guard layers:**
  1. `settings.json` (deny / ask / allow, bypass disabled);
  2. PreToolUse hooks `guard-paths.ps1` and `guard-commands.ps1`, fail-closed (`onFailure: block`);
  3. `kit-outcome.ps1`, which hashes `.claude/` and `eval/` before and after each shell command;
  4. the Stop hook end-of-task check.
- **Narrow allow rules:** the two read-only scripts run without a prompt, with exact command forms only. Hook tests prove that chained commands and redirects stay blocked.
- **Known limits (in `install.md`):**
  - text guards can miss a new wording, so for kit files we also check the result;
  - in auto mode, an interpreter writing into `.claude/` is detected, not prevented;
  - pushes via `gh` or the API aren't seen, so branch protection is the real control.
- **What we need from Ketan:**
  - branch protection and CODEOWNERS on `.claude/` and `eval/`;
  - the DevExpress feed for desktop builds;
  - approval for the test project (row 40);
  - a session to agree the evaluation pass standard;
  - answers on the pricing quirks (7.5 → 8 rounding, returns without finishes, VAT rounding).
