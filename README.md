# Phoenix Claude Code kit: package source

**New here? Read [KIT-EXPLAINER.md](KIT-EXPLAINER.md) first.** It explains what the kit does, its key features and its safety limits in plain language, for Samuel and the team. Technical details: `.claude/docs/install.md`.

This folder is the master copy of the Claude Code kit for Phoenix ERP. It was recreated on 23 Nov 2026 and replaces the 30 Oct starter, which was deleted. The layout was changed the same day so that the kit stays inside folders it owns (decision 19, proposed).

## Footprint in the client repo

The kit adds new folders only. It does not change any existing Innovation file.

| Added to the repo | Contents |
| --- | --- |
| `.claude/` | All guidance and tooling (see the layout below) |
| `eval/` | Evaluations A, B, C, the runner and dated results. Answer keys and hidden acceptance tests are never committed |
| `.github/` | PR template (`pull_request_template.md`). CODEOWNERS and a CI workflow are planned, not written yet. Optional: Ketan decides |

`owner/` (the kit owner's tools: the kit-correction inbox and the lessons-to-bench script, see `owner/README.md`) stays in this folder and is never exported.

The one exception is `Phoenix.xUnitTest/`. The worked-example tests and the test-project fix change client code, so they are delivered only with Ketan's approval (tracker row 40).

## Layout of `.claude/`

| Path | Holds | When Claude loads it |
| --- | --- | --- |
| `.claude/CLAUDE.md` | Root handbook (about 2,000 tokens): what Phoenix is, build/test, "done means", traps, never-do list, when to ask | Every session |
| `.claude/rules/*.md` | Folder-specific guidance, one file per area (WinForms/DevExpress, API, BLL/DAL, DB scripts, EF Core, tests). Each file declares the paths it applies to | Only when Claude works with matching files |
| `.claude/docs/` | Code map, conventions, glossary, install guide; `modules/` holds the pricing, stock, orders, customers and purchasing notes | On demand, by path |
| `.claude/settings.json`, `hooks/` | Permissions and guards | Always enforced |
| `.claude/skills/`, `agents/` | Workflows and subagents | Skill descriptions are always in context; the full skill loads when it is used |
| `.claude/scripts/` | Kit maintenance: `sync-kit`, `check-stale` (notes whose code changed) | Run by people or CI |

**To be proved before building on it (spike):** on the installed Claude Code version, check that `.claude/CLAUDE.md` loads as the project handbook and that path-scoped `.claude/rules/` files load only for matching files. If either fails, fall back to the root `CLAUDE.md` and folder `CLAUDE.md` files (the original Build Plan §3).

## How it is used

1. **Build here.** Paths are the same as in the repo.
2. **Test in the repo.** `sync-kit` copies the folder onto the `claude-kit` branch of the WSL clone (README excluded). Evaluations run there.
3. **Deliver from the branch.** One pull request into Development, reviewed and merged by Ketan, tagged `kit-v1.0`. Developers receive it with `git pull`; Samuel's cloud sessions clone it.

## Rules for this folder

- Every code fact carries a provenance tag: `[verified: Ketan, date]`, `[inferred from code: file › symbol @ commit]` or `[assumption: confirm with Ketan]`. In notes, use symbol names, not line numbers: line numbers drift with every edit.
- No secrets, connection strings, customer names or tokens.
- A file is added only after it passes its quality bar and the fresh-context review (see `delivery/05-prompts/`). No placeholder files.
