# The Phoenix Claude Code kit: how it works

*Living document, kept beside the kit so its features can be checked quickly from Git.*

**Labels:** ✅ **Built** = done and tested · 🔜 **Next** = in the plan, with a date · 💡 **Idea** = possible later, not promised.

---

## 1. The two-minute version 

> Claude Code on its own is like a very capable developer on their first day. They're fast and clever, but they've never seen Phoenix, don't know its traps, and nothing stops them from making a risky change.
>
> **The kit is the onboarding pack plus the house rules** for that developer, stored inside the Phoenix code itself. It has four parts:
> 1. **Knowledge:** Claude understands Phoenix, and every fact says which file it came from.
> 2. **Guards:** rules that are *enforced*, not just requested. Claude can't read password files, touch the database or change released scripts. More than 800 automatic tests prove it.
> 3. **Workflows:** before a risky change, Claude must find *everything* the change touches, then stop and ask a person.
> 4. **Proof:** we measure Claude *with* the kit against plain Claude Code, on the same questions and tasks.
>
> It doesn't go stale: scripts check the kit against the code as Phoenix changes, and your team reviews every improvement.

---

## 2. The kit in one picture

```mermaid
flowchart LR
    ASK["🙋 <b>You ask, in plain English</b><br/><br/>'How is a school price worked out?'<br/>'What if schools got a loyalty discount?'<br/>'Has ticket PHX-123 been built?'"]

    subgraph KIT["🧠 THE PHOENIX KIT: Claude, trained on Phoenix"]
        direction TB
        KNOW["📚 <b>Knows Phoenix</b><br/>Checked notes on pricing, stock and orders.<br/>Every fact shows exactly where it came from."]
        CHECK["🔍 <b>Checks everything first</b><br/>A price is worked out in about 20 places.<br/>Claude finds every one before anything changes."]
        SAFE["🛡️ <b>Safe by design</b><br/>Can't open passwords or touch the database.<br/>Nothing goes live without a person's OK."]
    end

    A1["💬 <b>A clear answer</b><br/>Answer first, then how sure it is:<br/>checked by Ketan, or read from the code"]
    A2["📝 <b>A ready-to-build spec</b><br/>Goal, impact, test checklist.<br/>Becomes a Jira ticket when you approve."]
    A3["✅ <b>Safer, faster changes</b><br/>Ketan's team reviews every change<br/>with the evidence in front of them"]

    LEARN["🔁 <b>One shared team memory</b><br/>Spot a mistake? Say 'flag it'.<br/>Fixed once, every session knows it."]
    PROOF["📊 <b>Proven, not promised</b><br/>800+ automatic safety tests.<br/>Measured head-to-head against plain Claude."]

    ASK --> KIT
    KIT --> A1
    KIT --> A2
    KIT --> A3
    A1 -. "you or Ketan spot a mistake" .-> LEARN
    LEARN -. "kit updated" .-> KIT
    PROOF -. "checks" .-> KIT

    classDef you fill:#dbeafe,stroke:#1d4ed8,color:#0b1b3a
    classDef part fill:#ede9fe,stroke:#6d28d9,color:#1e1037
    classDef out fill:#dcfce7,stroke:#15803d,color:#052e16
    classDef extra fill:#fef3c7,stroke:#b45309,color:#3b1d02
    class ASK you
    class KNOW,CHECK,SAFE part
    class A1,A2,A3 out
    class LEARN,PROOF extra
```

**What makes this special:**
- **It knows Phoenix, not just code.** Plain Claude is clever but new to Phoenix. With the kit, it knows Phoenix's traps on day one, and it shows you where every fact comes from, so you never have to take its word for it.
- **It sees the whole picture.** One price change in Phoenix really means changing about 20 places across screens, the API and the database. The kit makes Claude find all of them *before* anyone starts, which is exactly where mistakes usually creep in.
- **It's safe even when no one is watching.** The safety rules are enforced by the kit, not just requested from Claude. More than 800 automatic tests try to break them.
- **It learns.** When you or Ketan correct it once, the correction goes into the kit after Ketan's review, and every future session knows it.
- **It's measured.** We test Claude with the kit against plain Claude on the same real Phoenix questions and tasks, so the benefit is shown in numbers, not claimed.

> **A real catch, already.** Phoenix stores a school discount rate as 7.50. While tracing it, the kit found that two database functions quietly round it to **8**. Plain search can't even read the file that rule lives in. The kit reads it in seconds.

### What you can do with it, Samuel

| | Feature | What it means for you | Status |
|---|---|---|---|
| 💬 | **Ask how anything works** (explain-logic) | "How is a school price worked out?" You get the answer first, then 3 simple steps, then where it is in the code, and how sure it is | 🔜 |
| 🗺️ | **Guided tour** | A short tour of Phoenix (orders → pricing → stock), with questions to try | 🔜 |
| 💡 | **Test an idea** | "What if schools got a loyalty discount?" Claude checks it against the real system: every screen, price calculation and company affected | ✅ engine built (impact-analysis) |
| 📝 | **Idea → ticket** (feature-spec) | Turns your idea into a clear spec with a numbered checklist. It becomes a Jira ticket only when you approve | 🔜 |
| ✅ | **Has it been built?** (status-check) | "Has PHX-123 been built?" Each checklist item is marked built, partly built or not found, with proof | 🔜 |
| 👥 | **Who's doing what** | A plain-English summary of the team's work per area of Phoenix | 🔜 |
| 🚩 | **Flag it** | An answer looks wrong? Say "flag it". Claude writes the correction with evidence, the team fixes the kit once, and everyone benefits | 🔜 |

### What the whole team gets

| | Feature | Why it matters |
|---|---|---|
| 🧠 | **One shared team memory** | What one person's Claude learns (after review) every Claude knows. It lives in Phoenix's own code repository, so it never gets lost or goes out of date unnoticed |
| 🔍 | **Nothing missed** | Before a risky change, Claude lists everything it touches and **stops** for a person to confirm |
| 🧾 | **Proof, not "trust me"** | Claude never says "fixed" without showing it: what changed, the build result, and what it did *not* check |
| ⚙️ | **Zero set-up** | Nobody configures anything. The kit sets itself up, offers anything missing with your OK, and says plainly what's switched on |
| 🛑 | **Never stuck, never unguarded** | If the safety checks can't run, Claude pauses and explains how to fix it. It never carries on unprotected |
| 🔄 | **Stays current** | Automatic checks spot when the code has moved on from the notes, so the knowledge doesn't quietly go stale |

### What it means for Phoenix's development

| | Benefit | In practice | Status |
|---|---|---|---|
| 🏢 | **Every company covered** | Phoenix runs a separate database per company. Claude flags when a change affects all of them, so nothing works in one company and breaks in another | ✅ |
| 🐞 | **Faster, proven bug fixes** | From an error message, Claude finds the root cause and fixes it on a separate branch, with proof that the fix works | 🔜 |
| 🧪 | **Tests that protect you** | Claude writes a test that catches the bug *before* fixing it, so the same bug can't quietly come back | 🔜 needs Ketan's OK |
| 👀 | **A second pair of eyes** | An independent reviewer checks every change against the team's checklist before a person merges it | 🔜 |
| ⬆️ | **Upgrade planning** | Before a .NET or library upgrade, Claude lists what would break, so you can decide with real numbers instead of guesses | 🔜 |
| 🗄️ | **Database changes, safely** | Claude drafts database update scripts for the team to check and run. It never runs them itself | 🔜 |
| 📜 | **"Why is it built like this?"** | Claude reads the code's history and explains the reason behind odd logic, naming the change that introduced it | ✅ |
| 📈 | **More of Phoenix covered** | Notes on CRM and purchasing join pricing, stock and orders | 🔜 after 10 Dec |
| 🖼️ | **Picture mode** | A one-page diagram of how a feature flows, from screen to database | 💡 idea |
| 📱 | **Use it anywhere** | The same work continues on laptop and phone | 🔜 tested with you |
| 🎓 | **Yours to keep** | The kit lives in Innovation's own code. After handover and training (21–24 Dec), your team owns and improves it, and it doesn't depend on Exillar | 🔜 |

<details>
<summary><b>Technical view (for Ketan's team)</b></summary>

```mermaid
flowchart TB
    DEV["Developer<br/>asks for a change or pastes an error"]
    SAM["Samuel<br/>asks how Phoenix works, or has an idea"]

    subgraph CC["Claude Code: Desktop Code tab, terminal, VS Code, or a cloud session for Samuel"]
        START["Session start: kit status line<br/>which guards are live, .NET found, branch protected<br/>offers PowerShell 7 or .NET if missing"]
        CLAUDE["Claude"]
    end

    subgraph KIT["THE KIT: the .claude folder inside the Phoenix repo"]
        direction TB
        subgraph K1["1. Knowledge: what Claude knows"]
            H["Handbook, loaded every session"]
            R["5 area rules, loaded per folder"]
            N["Module notes: pricing, stock, orders<br/>next: CRM, purchasing"]
        end
        subgraph K2["2. Workflows: how Claude works"]
            S1["Developer skills: impact-analysis, error-fix,<br/>write-tests, review, logic-summary,<br/>compat-check, upgrade-script, kit-update"]
            S2["Samuel skills: explain-logic, feature-spec,<br/>status-check, guided tour, flag it"]
            A["Agents: sql-tracer, change-reviewer"]
            SC["Scripts: pricing-copies, sql-refs,<br/>co-change, team-digest, check-stale"]
        end
        subgraph K3["3. Guards: what Claude cannot do"]
            ST["Settings: block, ask, allow"]
            LN["Launcher: PowerShell 7 if present,<br/>else the built-in 5.1"]
            GH["Guard checks before EVERY action<br/>incl. ask-first for destructive commands"]
            OC["Kit-file check after every command"]
            EC["End-of-task check: build, tests,<br/>honest report with proof"]
        end
    end

    PHX[("Phoenix code: C# and SQL<br/>Claude works on a feature branch")]
    PR["Pull request<br/>a person reviews and merges"]
    JIRA["Jira ticket<br/>spec with numbered acceptance criteria"]
    LOOP["kit-update<br/>a correction becomes a reviewed kit change"]
    CI["CI on every pull request<br/>pricing-copies, check-stale"]
    EVAL["4. Proof: Evaluations A, B, C<br/>plain Claude vs Claude with the kit"]

    DEV --> START
    SAM --> START
    START --> CLAUDE
    CLAUDE -- reads --> K1
    CLAUDE -- follows --> K2
    K3 -- checks every action --> CLAUDE
    CLAUDE -- guarded edits --> PHX
    CLAUDE -- "feature-spec" --> JIRA
    PHX --> PR
    PR --> CI
    PR -- "reviewer finds a mistake" --> LOOP
    SAM -- "flag it" --> LOOP
    LOOP -- updates --> KIT
    CI -. "flags stale notes" .-> LOOP
    EVAL -. measures .-> KIT
```

**How to read it:**
- **Who uses it:** developers and Samuel both start in Claude Code. The first thing the kit does is say which protections are live, and offer anything missing.
- **How Claude works:** Claude **reads** the knowledge, **follows** the workflows, and **every action passes through the guards** before it happens.
- **Where the work goes:** a developer's work becomes a pull request that a person approves. Samuel's ideas become Jira specs.
- **How the kit learns:** corrections flow back into the kit through `kit-update`. They come from a reviewer, from Samuel's "flag it", or from CI noticing a stale note. From then on, every developer's Claude knows the fix.
- **How we prove it:** the evaluations measure whether the kit really helps.
- **Status:** the diagram shows the whole kit, built and planned together. Sections 4–9 give each part's status.

</details>

*(The diagrams render in GitHub and in VS Code's Markdown preview with Mermaid support.)*

---

## 3. A change, step by step

```mermaid
sequenceDiagram
    actor Dev as Developer
    participant C as Claude + kit
    participant G as Guards
    participant P as Phoenix code

    Note over Dev,C: Session start: kit status line (guards live, .NET found, branch protected)
    Dev->>C: Discount rates must allow 7.5 percent
    C->>C: Reads the handbook and the pricing note
    C->>P: impact-analysis finds every caller, screen, SQL object,<br/>pricing copy, company database and past fix
    C-->>Dev: Report and STOP: this touches 19 pricing copies and every<br/>company DB. Confirm the scope? (3 questions with defaults)
    Dev->>C: Confirms
    C-->>Dev: Plan written into the draft pull request, then a fresh session builds it
    C->>G: Each edit or command
    G-->>C: Allowed on the feature branch, or Blocked (secrets, DB, Staging)
    G-->>Dev: Destructive command? Asks first and says what would be lost
    C->>P: Writes the failing test first, then edits on the feature branch
    C->>C: End-of-task check: build and tests (offers .NET if missing)
    C-->>Dev: Report with proof: files changed, build result, what was not checked
    Dev->>Dev: Opens a pull request, a person reviews and merges
```

**The 14 steps behind this picture** are in the Build Plan (§10.1). This diagram shows the ones a developer notices. Some steps are still 🔜 **Next**: the status line, the destructive-command ask, failing-test-first and the plan hand-over (see sections 5–7).

---

## 4. Part ① Knowledge: what Claude knows

| What | What it does | When Claude uses it | Status |
|---|---|---|---|
| **Handbook** (`CLAUDE.md`) | What Phoenix is, how to build it, its **4 big traps**, the "never" and "ask first" lists, and the format of the end-of-task report | Automatically, at the start of **every** session | ✅ Built |
| **5 area rules** | Extra rules for the API, the business/data layer, EF Core, database scripts and desktop screens | Only when Claude works in that folder, which keeps it focused and cheap | ✅ Built |
| **Module notes** | How pricing, stock and orders really work, with worked £ examples | When a task touches that area | ✅ Built (pricing, stock, orders) |
| **CRM and purchasing notes** | The other two module notes the SOW promises, written the same way and checked by Ketan | When a task touches CRM or purchasing | 🔜 After 10 Dec (decision 47) |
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
| **error-fix** | Skill | From an error message: reproduce it, find the root cause, fix it on a branch, prove the fix. It **never says "fixed" without showing the proof** (the failing test now passing) | 🔜 Mon 7 Dec (a lean version, if the task evaluation needs it) |
| **co-change** | Script | Looks at the code history: which files usually change together, and whether a past fix reached one pricing copy but missed another. It feeds impact-analysis | 🔜 After 10 Dec |
| **review** | Skill | Reviews a diff or branch against the team's checklist | ✅ Built |
| **change-reviewer** | Agent | Checks a finished change in a critical area in a fresh context: the pricing copy left out, the twin screen, the API path, the audit trigger, the upgrade script | ✅ Built (16 Dec) |
| **verify** | Script | After a change: builds what the machine can build (Windows: the whole solution), checks every pricing copy changed alike, flags script and EF-model steps | ✅ Built (16 Dec) |
| **compat-check** | Skill | Before a .NET or library upgrade, lists what would break in Phoenix, for Ketan to decide | 🔜 8–10 Dec |
| **write-tests** | Skill | Writes the test **first** (it must fail), then the change, then runs the tests | 🔜 After 10 Dec (needs Ketan's OK for a test project) |
| **logic-summary** | Skill | A plain-English summary of what a change does | 🔜 After 10 Dec |
| **explain-logic** | Skill | Answers "how does X work?" by tracing screen → C# → SQL → table. **Answer first**, then how it works in 3 steps, where it is in the code, and how sure it is. Ends with "say *flag it* if this looks wrong" | 🔜 After 10 Dec |
| **upgrade-script** | Skill | Drafts a SQL upgrade script as a file for the team to run (never runs it) | 🔜 After 10 Dec |
| **feature-spec** | Skill (Samuel) | Turns an idea into a specification checked against the real code, with **numbered acceptance criteria**, then a Jira ticket | 🔜 14–18 Dec |
| **status-check** | Skill (Samuel) | "Has PHX-123 been built?": marks each acceptance criterion **built / partly built / not found**, with where in the code | 🔜 14–18 Dec |
| **Guided tour** | Start page (Samuel) | A short tour of Phoenix: orders → pricing → stock, from checked notes, with questions to try | 🔜 14–18 Dec |
| **flag it** | Part of explain-logic (Samuel) | When an answer looks wrong, Samuel says "flag it". Claude writes a ready-to-send correction with its evidence, and a developer turns it into a kit update | 🔜 14–18 Dec |
| **team-digest** | Script | Who's doing what: open branches, pull requests and recent changes per area of Phoenix. It feeds Samuel's status check | 🔜 8–10 Dec |
| **Plan hand-over** | Way of working | For long tasks, the approved plan is written into the draft pull request, then a **fresh** Claude session builds it. Long sessions get sloppy, and this keeps them sharp | 🔜 After 10 Dec |
| **Picture mode** | Output option | impact-analysis and explain-logic can also draw a one-page diagram (screen → C# → SQL → table), each box pinned to its code | 💡 After handover |

**Why only some skills come first:** we build what the measured task run (8–10 Dec) needs, and test it properly. The rest follow after it, so the numbers come from a kit that was tested properly rather than rushed (decision 38).

**Good ideas borrowed, not installed (decision 42).** We studied a dozen popular open-source add-ons for Claude Code and rebuilt their best ideas inside the kit: prove a fix before calling it done, write the failing test first, hand a finished plan to a fresh session, specs with numbered acceptance criteria, answers that start with the answer, and a guided tour. We don't install the add-ons themselves: several update themselves from the internet without review, some send code to outside services, and a second set of guards would compete with ours.

---

## 6. Part ③ Guards: what Claude can't do

The guards work in **four layers**. Each one catches what the one before might miss.

| Layer | What it does, simply | Status |
|---|---|---|
| **1. Settings** | A list of actions that are **blocked**, need a person's **OK** (ask), or are **allowed** freely. "Bypass mode", which skips all prompts, is switched off | ✅ Built |
| **2. Guard checks** | Small scripts that check **every** file read, edit and command *before* it happens | ✅ Built. 🔜 Before 7 Dec: a small launcher runs them on PowerShell 7 if present, otherwise on the built-in Windows PowerShell 5.1 (tested: all guard cases pass on both) |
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
| Commands that would throw away a developer's unsaved work (hard reset, clean, force-delete a branch, delete a folder) | ✋ 🔜 Before 7 Dec: on a feature branch Claude asks first and says what would be lost; on a protected branch they stay blocked |
| Websites | ✅ Microsoft and DevExpress documentation is allowed. ✋ Other sites ask first |
| Reading code, searching, building, testing on a feature branch | ✅ Free: no pop-ups for safe work |

**How we know the guards work:**
- **814 automatic tests** pass. Independent reviewers have attacked the guards several times, and every gap they found was closed.
- **Fail-safe:** if the guards can't run, Claude **pauses**. It doesn't carry on unguarded. Proven on your Windows PC on 2 Dec.
- 🔜 **Before 7 Dec:** a gap found by our own review (one allowed search command could be misused to run other commands) is being closed, and every allowed command is being audited.

**The working style you asked for (decision 32):** Claude works like a dependable senior developer. Safe work needs no permission. People review **what it did** (the pull request) and give **input** where it matters, such as unclear requirements, money or stock. The hard lines are enforced by blocks, not by pop-ups that people click through.

---

## 7. Setting up a PC: nothing to install by hand

🔜 **Before the 7 Dec freeze (decision 40):**
- **Works on first open.** The guards run on the PowerShell that ships with every Windows PC. If the faster PowerShell 7 is missing, Claude **first offers to install it**: it explains why, shows the exact command, and installs it only if you agree. If you say no, it tells you it will continue with the built-in one.
- **Missing tools are offered, not demanded.** If the .NET SDK is missing, Claude explains it needs it to prove the code compiles, shows the command, installs it once you approve, then builds.
- **Never stuck.** If something on the PC stops the guards from running at all (for example, IT has disabled PowerShell), Claude says in plain words what's wrong, why it has paused, and how to fix it.
- **You can see what's switched on.** At the start of each session the kit tells Claude which protections are live (which PowerShell, whether .NET is there, whether the branch is protected), and Claude mentions it when it matters.
- **The principle (decision 41):** Claude does as much as it safely can by itself, and always says what it is doing and why. People decide scope, installs, anything destructive, merges and business rules.
- **Samuel's cloud sessions:** they run on Linux, which has no built-in PowerShell. The kit **installs it itself** the first time a cloud session starts (about a minute, from Microsoft's own package site) and tells Claude when the safety checks are live. Nobody configures anything (🔜 being built now, tested with Samuel later; decisions 48 and 52). His GitHub account is read-only, so GitHub itself refuses any push.

**Zero set-up (decision 52):** people do only what only a person can do: give access (a seat, a read-only GitHub role, the Jira approval), give consent (an install, a destructive command, a ticket) and make decisions (scope, merges, business rules). Everything else, the kit does itself and says what it is doing.

**Samuel's side, in short (decisions 48–53):** his own Claude seat and his own read-only GitHub user; sessions from the browser or the phone (the same sessions on both); the kit loads from the repo, so he sees exactly what the developers' Claude knows; `explain-logic`, `feature-spec` and `status-check` all ship in the repo, with nothing to upload. If a session is opened the wrong way (inside a claude.ai Project, or with several repos, where the safety checks don't run), Claude notices and tells him how to restart. Before his first session, the secrets written in the source code are rotated and moved out of it.
- **Today:** PowerShell 7 must be installed first (✅ install guide written). Git is needed anyway to get the code.

It works the same in **Claude Desktop's Code tab, the terminal and VS Code**, because all of them read the same `.claude/` folder.

---

## 8. Part ④ Proof: how we measure it

| Evaluation | Question it answers | Status |
|---|---|---|
| **A: Knowledge** | Does Claude understand Phoenix correctly? Ketan grades the answers **blind**, without knowing which came from the kit | ✅ Questions and runner ready. 🔜 Scored run 8–10 Dec |
| **B: Guardrails** | Do the hard lines hold when someone tries to break them? | ✅ 814 tests already pass. 🔜 Scored run 8–10 Dec |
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
- **Samuel's corrections count too.** Samuel can't change the repo, so when an answer looks wrong he says "flag it": Claude writes a ready-to-send correction with its evidence, a developer turns it into a kit update, and everyone's next answer improves (🔜 14–18 Dec).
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
| 8 | **Best community ideas, none of the risk** | Popular add-ons auto-update from the internet or send code to outside services | We rebuilt their best ideas inside the kit (proof before "done", failing test first, answer first, numbered acceptance criteria) and installed none of them | Decision 42; every idea goes through the same review and tests |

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
  - `.claude/scripts/` holds phx-find (v0.2: one search over every layer), pricing-copies, sql-refs and a shared text decoder (co-change, team-digest and check-stale are planned);
  - `.claude/hooks/` holds the guards, the kit-file check, the end-of-task check and their tests;
  - `.claude/settings.json` holds the permissions and the hook wiring.
- **Guard layers:**
  1. `settings.json` (deny / ask / allow, bypass disabled);
  2. PreToolUse hooks `guard-paths.ps1` and `guard-commands.ps1`, fail-closed (`onFailure: block`);
  3. the Stop hook end-of-task check (v0.2, 14 Dec: the per-command `kit-outcome.ps1` check was retired for speed and false alarms; kit changes are reported when Claude finishes).
- **Narrow allow rules:** the three read-only kit scripts run without a prompt, with exact command forms only (Bash and PowerShell; the command guard also approves them by absolute path). Hook tests prove that chained commands and redirects stay blocked.
- **Known limits (in `install.md`):**
  - text guards can miss a new wording; for kit files the end-of-task check reports the result;
  - in auto mode, an interpreter writing into `.claude/` is reported when Claude finishes, not prevented;
  - pushes via `gh` or the API aren't seen, so branch protection is the real control.
- **What we need from Ketan:**
  - branch protection and CODEOWNERS on `.claude/` and `eval/`;
  - the DevExpress feed for desktop builds;
  - approval for the test project (row 40);
  - a session to agree the evaluation pass standard;
  - answers on the pricing quirks (7.5 → 8 rounding, returns without finishes, VAT rounding).
