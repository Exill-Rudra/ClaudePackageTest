# The Phoenix kit for Claude Code: a plain-English guide

*For Samuel and the Innovation team. Describes kit version 0.7.4 (17 Dec 2026). Kept beside the kit, so it can be checked against it.*

---

## 1. In one minute

**Claude Code** is Anthropic's AI developer. It is fast and capable, but on its own it has never seen Phoenix. It doesn't know where the traps are, and its safety settings are general, not specific to Phoenix.

**The kit** is a small folder (`.claude/`) that sits inside Phoenix's own code. Claude Code reads it automatically, so every developer gets the same Claude, which already knows Phoenix:

- **It knows Phoenix:** how pricing, stock, orders, invoices and the Sage export really work, and where Phoenix's traps are.
- **It has Phoenix tools:** searches and checks built for Phoenix, which give exact answers instead of guesses.
- **It is safe:** firm limits on the few things that must never happen, such as reading passwords or touching a database.
- **It learns:** when a developer corrects it, the correction is checked against the code and kept, so the mistake isn't repeated.

Think of a very good new developer who has been handed Phoenix's best onboarding pack, the team's tools, and a short list of house rules.

---

## 2. An extension, not a replacement

The kit doesn't change Claude Code or replace how developers work. It plugs into the extension points Claude Code already offers (a handbook, skills, helpers and safety checks). Developers keep using Claude Code exactly as before, in the terminal, VS Code or the Claude desktop app.

The kit also isn't a long list of rules. Claude is trusted to use its judgment like a senior developer. The kit gives it better knowledge and better tools, and hard limits only where a mistake would be serious.

```mermaid
flowchart LR
    DEV["Developer asks,<br/>in plain English"] --> CC["Claude Code"]
    KIT["The Phoenix kit<br/>knowledge · tools · safety · learning"] -. "read automatically" .-> CC
    CC --> OUT["A checked answer,<br/>or a change on its own branch"]
    OUT --> PR["A person reviews<br/>and merges"]
```

| | Claude Code on its own | Claude Code with the kit |
|---|---|---|
| **Knowing Phoenix** | Learns the code from scratch each time | Starts with checked notes on 8 areas of Phoenix, a code map and the team's terms |
| **Finding things** | Ordinary search, which often misses Phoenix's main database file (it is saved in a special text format) | One search covers the screens, the code, the database objects and the setup data |
| **Making a change** | Changes what it was asked to | First finds everything the change reaches, including the copies people forget |
| **Safety** | Asks permission for actions, with no Phoenix-specific limits | Firm blocks on passwords, databases, released scripts and protected branches |
| **Mistakes** | Can repeat the same one next session | A correction is checked against the code, kept, and shared with the team once reviewed |

---

## 3. Key features

| Feature | What it does | What it means for you |
|---|---|---|
| **Phoenix knowledge** | A handbook with Phoenix's 8 known traps, plus notes on pricing, stock, orders, invoices, customers, purchasing, permissions and the API | Claude knows Phoenix's traps from the first minute |
| **Evidence for every fact** | Every claim points to the exact place in the code that shows it, or is clearly marked as unchecked | You never have to take Claude's word for it |
| **One search for everything** | A Phoenix search tool that reads the C# code, the screen designs, the database objects and the setup data in one go | Fewer "it isn't there" answers that turn out to be wrong |
| **Impact check before changes** | Before a change to pricing, stock, statuses, the database or Sage, Claude lists everything it reaches and proposes a plan | Problems are caught before work starts, not after release |
| **Pricing-copy finder** | Phoenix works out a line price in many places (19 in the C# code and 10 in the database at the last count). A tool finds them all and flags any a change missed | One price rule stays the same on every screen, in the API and in the database |
| **Proof before "done"** | After a change, Claude builds the code, re-checks the pricing copies and reports what it did *not* check | Honest reports, with no unproven "it's fixed" |
| **Second opinion** | For risky areas, a separate reviewer checks the finished change with fresh eyes | A second check before a person reviews |
| **Ready-made workflows** | 9 skills that start on a plain request: explain how something works, check impact, fix a bug, write tests, review a change, write the pull request summary, draft a database script, check packages, correct a note | The same good process for every developer |
| **Learning from mistakes** | A correction becomes a "lesson" that Claude sees next time the same subject comes up | The team's knowledge builds up instead of being lost |
| **Stays current** | Each note records when it was last checked. At the start of a session, Claude is told which notes may be out of date and what has changed on the main branch | Old notes are flagged, not trusted blindly |
| **For you, in Claude chat** | The `phoenix-guide` skill answers "how does Phoenix do X?" in plain English, on your phone or computer, from the same checked notes | You get answers without asking a developer |

---

## 4. How it gives better answers

- **Answer first.** The conclusion comes first, then only the detail needed to act on it.
- **Shows its evidence.** "The school rate is rounded to a whole number: `GetSchoolRate`, in the database file", not "I think".
- **Says what it doesn't know.** An unchecked point is labelled as unchecked. It never invents a business rule.
- **Follows a value all the way.** From the screen, through the C# code, to the database and the triggers behind it, so half-answers are rare.
- **Puts wrong figures in order.** When two numbers should match but don't, Claude lists the 3 most likely causes and gives one safe, read-only query a developer can run to tell them apart.

**Real catches so far:**
- A school discount of 7.50 is stored correctly, but two database functions quietly round it to **8**. The rule sits in a database file that ordinary search tools often miss.
- An invoice line could differ from Sage by a penny. The kit traced it to two different rounding paths: one in the C# code and one in the database. This is now a lesson every developer's Claude sees.

---

## 5. How it helps Phoenix's development

- **New developers get up to speed faster.** Claude explains any part of Phoenix in plain English, with the code to look at.
- **Fewer missed places.** Pricing, VAT and stock rules are copied across screens, the API and the database. The kit makes Claude change all of them, or say which ones it left alone and why.
- **Every company is covered.** Phoenix has a separate database for each company. Claude flags every change that must run on all of them.
- **Safer database changes.** Claude drafts new database scripts for the team to check and run. It never runs them and never edits released ones.
- **Better pull requests.** Claude writes a plain-English summary of each logic change (what changes for users, where, which databases, what was tested), so reviewers see the risks quickly.
- **Bugs fixed at the root.** From an error message or a wrong figure, Claude finds the cause and makes the smallest fix on a separate branch.

---

## 6. Why it fits Phoenix so well

The kit was built from Phoenix's own code, around Phoenix's own risks:

| Phoenix's risk | What the kit does about it |
|---|---|
| The same price rule is copied in many places | Finds every copy and flags any that a change missed |
| Some rules live in C# and some in SQL, with hidden rounding | Follows a value into the database and reads the number types, where rounding hides |
| One database per company | Flags that every change must run on every company database |
| Audit history is kept by database triggers | Checks that a new column is added to the history tables too |
| Sage gets its own copy of the figures | Checks that a VAT or rounding change matches in both places |
| The same logic is reached from the desktop screens and the API | Checks both routes |
| Statuses and permissions are stored as data, not code | Looks them up in the setup data instead of guessing |

A general-purpose AI tool doesn't know any of this. The kit means Claude starts every session already knowing it.

---

## 7. What makes it different

1. **Built for Phoenix, not general advice.** Its notes, traps and tools come from reading Phoenix's own code.
2. **Evidence, not confidence.** Every fact points to the code, and anything unchecked is labelled.
3. **Firm limits where they matter, freedom elsewhere.** Real risks are blocked outright. Everyday work runs without pop-ups.
4. **It learns and stays current.** Corrections are kept, and notes are re-checked as the code changes.
5. **Measured, not just promised.** It is tested against plain Claude Code on the same Phoenix questions.
6. **Yours to keep.** It lives in Innovation's own code and doesn't depend on Exillar or on third-party add-ons.

---

## 8. Safety, in plain words

| | |
|---|---|
| 🚫 **Never** | Read password or connection files · use any database tool · send code or data outside · change package versions · edit released database scripts · change protected branches (Development, QA, Staging, Production, main) · change its own rules |
| ✋ **Asks a person first** | Pushing code · running the application · commands that could delete someone's unsaved work · edits to project and screen-design files · websites other than Microsoft's and DevExpress's documentation |
| ✅ **Free** | Reading and searching the code · building and testing · editing on its own feature branch |

- **If the safety checks can't run, Claude stops.** It never carries on unprotected.
- **A person always reviews and merges.** Claude works on a separate branch, and nothing reaches the main code without a person's approval.

---

## 9. Proof so far

- **Better answers:** on 6 new Phoenix questions, the kit scored **23/30**, against **17/30** for plain Claude Code (our own scoring, 11 Dec). The formal evaluations are graded by Ketan and reported separately.
- **Safety:** every rule has automatic tests, and every one must pass before a new version of the kit is released.

---

## 10. Next (not promised; each needs the team's agreement)

- **A shared record of merged work:** a short note for each merged pull request, so every developer's Claude knows what the team recently delivered, and why.
- **One guided flow for a ticket:** from branch to plan, change, checks, review and pull request text.
- **More notes:** Sage, reports and products.

---

## 11. Common questions

- **"Is our code safe?"** Passwords, databases and protected branches are firmly blocked, and every rule is tested. Claude does read the source code to do its work. The final safeguard is GitHub's branch protection, where a person must approve every merge.
- **"Does it touch our database?"** No. Database tools are blocked, and Claude is never given a database login.
- **"Can it make mistakes?"** Yes. That's why it shows its evidence, says what it didn't check, works on a separate branch, and has every change reviewed by a person.
- **"Do developers need to install anything?"** On Windows, no. If an optional tool is missing, Claude offers to install it and waits for a yes.
- **"What happens after handover?"** The kit lives in your code. Your team owns it and can improve it, and it doesn't depend on Exillar.

---

*Technical details for Ketan's team (installing, the full list of safety rules and their known limits, maintaining the kit) are in `.claude/docs/install.md`.*
