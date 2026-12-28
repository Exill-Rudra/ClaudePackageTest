# phoenix-chat-plugin

Brings the Phoenix kit's checked notes into Samuel's normal Claude chat (web, Desktop Chat tab, phone)
as an **organisation plugin**. Samuel works in chat, not in Claude Code, and never sets anything up:
an Owner does it once.

It holds one marketplace (`phoenix-marketplace`) with one plugin, `phoenix`, which has one skill,
`phoenix-guide`. The skill answers "how does Phoenix do X?" in plain English (pricing, stock, orders, invoices and Sage,
customers, purchasing), and checks prices, turns ideas into specs, checks tickets and reports progress.
GitHub and Jira tools are optional: every mode works from the notes alone and uses them when connected.
The skill gives Claude Phoenix's checked knowledge and the checks that catch past mistakes, and leaves how to
answer to Claude. Its firm rules are only the safeguards: no secrets, no people's or customers' details, only
the approved folders, nothing changed in Jira or GitHub without a yes, and no invented facts.

```
.claude-plugin/marketplace.json                 marketplace (must be on the default branch)
plugins/phoenix/.claude-plugin/plugin.json      plugin metadata, version
plugins/phoenix/.mcp.json                       Atlassian's remote connector (Jira); set-up: docs/atlassian-setup.md
plugins/phoenix/skills/phoenix-guide/SKILL.md   the behaviour (changed only by reviewed PR)
plugins/phoenix/skills/phoenix-guide/references/  notes copied from the kit + SOURCE stamps, and the
                                                 skill's own rule files (flag-it, check-a-price, …)
scripts/sync-from-kit.sh                        re-copies the kit notes listed in SOURCE (6 notes,
                                                 glossary, lessons, handbook digest)
connector/                                      read-only Phoenix code connector for Claude Desktop
                                                 (see connector/README.md)
scripts/activity.sh                             writes references/activity.md from git (no names,
                                                 no commit messages) for team-progress mode
.github/workflows/sync-from-kit.yml             hourly copy, inert until the repo is on GitHub
```

## Safety: read this first
Hooks and sub-agents **do not run in chat** ([platform support][G]), so nothing like
`guard-paths.ps1` protects Samuel there. Two things stand in for it:
1. The skill tells Claude never to ask for, quote or summarise config files, connection strings, keys or passwords.
2. Only the folders listed below go into Samuel's chat Project.

## Folders to sync into the product owner's Project
- PhoenixRepository/BLL
- PhoenixRepository/DAL
- PhoenixRepository/DTO
- PhoenixRepository/Models/Interface
- PhoenixRepository/Models/Implementation
- PhoenixRepository/Common/Tenant
- PhoenixWin/Assets/Codes
- Phoneix.API/Payload
- PhoenixWin/DPD
- PhoenixRepository/Assets/DB
- not: PhoenixRepository/Assets/DB/3.1.DataSeed_MasterDB.sql
- not: PhoenixRepository/Assets/DB/3.2_DataSeed.sql
- PhoenixWin/Views
- not: PhoenixWin/Views/Account
- not: PhoenixWin/Views/MasterDB
- Phoneix.API/Controllers
- not: Phoneix.API/Controllers/AuthController.cs
- not: Phoneix.API/Controllers/PaymentController.cs

Leave out every "not:" file or folder: they hold, or may hold, hard-coded secrets, logins or personal data
(checked 28 Dec 2026 at Staging 5b26475 by a scan that listed file names only). Leave out config files and
`*.Designer.cs` files too where the sync lets you: the screen layout files had no hard-coded values in that
scan, but the report layout files did, and those stay outside the list. The Phoenix code tools enforce all
of this themselves and also mask secret-like values; a GitHub sync does neither, so tick carefully.

Add nothing else without the kit owner's OK.

The same list is in `plugins/phoenix/skills/phoenix-guide/references/approved-folders.md`, so the guide
suggests only these folders. Change both together, by reviewed PR.

## How an Owner adds it (once)
Per [org sync][A], [admin][B] and the [Help Center][C]. It needs an Owner or Primary Owner on a Team or
Enterprise plan, with **Skills** and **Cowork** both enabled for the organisation.
1. Push this repo to GitHub as a **private or internal** repo. Public repos are not supported for org
   marketplaces [A][C]. `.claude-plugin/marketplace.json` must be on the **default branch** [A].
2. Install the **Claude GitHub App** on the repo [A][C]. Turning on automatic sync needs admin access
   to the repo, and the App's Webhooks (Read & Write) permission must be approved [C].
3. In Claude: **Organization settings > Plugins & skills**. Then either **Add > Sync from GitHub**, or on
   the **Plugins** / **Marketplaces** page **Add plugins > Sync from GitHub**. The labels differ by layout [A][B][C].
4. Choose the repo (`owner/repo`), turn on **Sync automatically**, set **Default access**, then **Create** [A].
5. Set the `phoenix` plugin's **Default access** to **Not available** until after the 8–10 Dec evaluations,
   then to **Available to install** [B]. See the switch-on rule.
6. Whoever creates Samuel's "Phoenix" chat Project pastes `docs/project-instructions.md` into its instructions box and attaches the approved folders. Samuel does no set-up.

Skills from an org plugin reach chat, Cowork and Claude Code [G].

## Switch-on rule
- Availability: **Available to install** only. Not "Installed by default", not "Required" [B].
  Those two also install it in Claude Code for everyone [B][C].
- Only **after `docs/test-plan.md` passes** and the product owner's walk-through. Until then leave it **Not available**.

## How the notes stay current
- **Edit only `kit-v0.1/phoenix-chat-plugin`.** The older standalone `phoenix-chat-plugin` folder is
  superseded: don't edit it.
- **Today**, from this folder, run by hand (it reads the kit's committed `.claude/` in kit-v0.1):
  ```
  scripts/sync-from-kit.sh --repo .. --ref HEAD
  ```
  It reads only through `git show`, copies byte-for-byte the pricing, stock, orders, invoices, customers
  and purchasing notes, the glossary and the lessons, rebuilds the handbook digest (intro + "Phoenix traps"),
  and writes `references/SOURCE` (each file's kit path, verified-at date and sha256).
  Add `--phoenix <clone>` (on the Cloud PC, or in CI) to also record, per note, which cited code files
  changed since the note was checked (`code-changed`), using the kit's own `notes-tags.ps1` (needs pwsh).
  It runs only `git diff --name-only` in the clone; no Phoenix file is opened. Without it: `unchecked`. `api.md`,
  `permissions.md` and `code-map.md` are left out on purpose: they are for developers and describe the
  sign-in mechanism. It prints `no changes` when nothing
  differs. If it changed anything, bump `version` in `plugin.json` and commit.
- **Once Phoenix holds the kit**: the hourly workflow does the same against `KIT_BRANCH`, bumps the patch
  version, and commits `sync from kit <short sha>` only when files changed. If `main` requires pull
  requests, let the github-actions bot bypass that rule, or its push fails.

### Docs disagree on what triggers a sync
[A] and [B] say every push to the default branch syncs when Sync automatically is on. [C] says
auto-sync runs only when a merged PR includes a **plugin version bump**, and that direct pushes don't
trigger it. A set `version` also pins members until it changes ([plugins reference][E]). So the
workflow bumps the patch version on every reference change. If a push doesn't show up within about 30
minutes, an Owner presses **Re-sync** or **Update** on the marketplace [B]. If that keeps
happening, change the workflow to open a PR (that needs `pull-requests: write`).

## One-time access the workflow needs
Set on this repo by an admin:
- **Secret `PHOENIX_READ_KEY`**: a read-only **deploy key** on the Phoenix repo (private SSH key). Or a fine-grained token with **Contents: read** on that repo only; then switch `ssh-key:`
  to `token:` in the workflow, as its comment shows.
- **Variable `PHOENIX_REPO`**: the Phoenix repository, as `owner/repo`.
- **Variable `KIT_BRANCH`**: the Phoenix branch holding the kit's `.claude/` folder.
- **Variable `ACTIVITY_BRANCH`** (optional): the named branch team activity is measured against
  (default: `KIT_BRANCH`). The checkout fetches all branches' history for this; the working tree stays `.claude/` only.

The workflow has `permissions: contents: write` on this repo only. Phoenix is checked out read-only,
sparse (`.claude/` only), without saved credentials. Actions are pinned to full commit SHAs, and secrets
are never printed.

## Changing behaviour
`SKILL.md`, `plugin.json` (except the automatic version bump) and `marketplace.json` change **only through
reviewed pull requests**. The workflow copies the kit files listed in `references/SOURCE` and writes `activity.md` only, refuses any of them with secret-like text, and refuses to commit anything else.

**Before each change reaches the product owner**, run the automated checks on the Cloud PC (Claude Code signed in
to the Innovation seat, PowerShell 7): `pwsh tests/run-skill-tests.ps1` (notes only) and
`pwsh tests/run-skill-tests.ps1 -Run B -Phoenix <clone>` (with the code connector). They ask the questions in
`tests/cases.json`, score each answer, and stop if any connector other than the Phoenix code connector is loaded,
so no test can reach Jira. Exit 0 means all passed. They run in Claude Code, not chat, so one manual chat run
(`docs/test-plan.md`) is still needed before a walk-through.

## Sources
- [A]: https://claude.com/docs/plugins/org-sync
- [B]: https://claude.com/docs/plugins/admin
- [C]: https://support.claude.com/en/articles/13837433-manage-plugins-for-your-organization
- [D]: https://code.claude.com/docs/en/plugin-marketplaces
- [E]: https://code.claude.com/docs/en/plugins-reference
- [G]: https://claude.com/docs/plugins/platform-support

[A]: https://claude.com/docs/plugins/org-sync
[B]: https://claude.com/docs/plugins/admin
[C]: https://support.claude.com/en/articles/13837433-manage-plugins-for-your-organization
[E]: https://code.claude.com/docs/en/plugins-reference
[G]: https://claude.com/docs/plugins/platform-support
