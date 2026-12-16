---
name: upgrade-script
description: Drafts a SQL upgrade script for a Phoenix database change (add or change a column, table, index, view, function, stored procedure, trigger or seed row) for the developer to review and run through the team's own process. Use when asked to "write the database script", an "upgrade script", a "migration", an "ALTER TABLE", or to "add a column to <table>". It never runs SQL and never edits the existing scripts.
---

# upgrade-script

Follow `.claude/rules/db-scripts.md`; nothing here overrides it. **Never run SQL or connect to a database, and
never edit the 4 existing scripts in `PhoenixRepository/Assets/DB/`.**

## 1. Check first (before drafting)
- **Does it exist already?** Recipe step 1: `git grep -n '<Column>' -- 'Phoenix.EFCore/<Entity>.cs' 'PhoenixRepository/DTO/*.cs'`,
  and `pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Definition <Table>` for the current columns and types.
  If it exists, **say so first** (type, entity, DTO, screen) and ask what is really wanted (longer? another type?
  a second field?), with your default. **Write no script in that reply**; draft it once the developer answers.
- **Archive copies**: `Customers`, `Items` and `PriceBands` have `_2024` and `_2025` tables. Say whether the
  change belongs there too; default no [assumption: confirm with the team].
- **Which databases**: every company database (company tables), or master only (`Phoenix.EFCore.Master` tables).
- **Dependants**: `pwsh -NoProfile -File .claude/scripts/phx-find.ps1 <Table>` and `<Column>` list the procs,
  views, functions, triggers and indexes that use it, the log DB table, and the C# (the table name misses the
  column's indexes, so run both); name any list proc that should return a new column.
- **Audit log**: if the table has `TRG_<Table>_Log` / `TRG_<Table>_Log_Delete`, they copy a LISTED set of columns
  into `<Table>_Log` in the log database (`2_DBObjects.Log.SQL`). A new column needs: `ALTER TABLE <Table>_Log ADD`
  (run on the LOG database) and both triggers re-created with the column (`CREATE OR ALTER TRIGGER`, read the live
  code below the commented-out block with `sql-refs.ps1 -Definition`). Say so, or say why logging is left out. A column in an index (key or INCLUDE) or a constraint
  can't change type or shrink until that index or constraint is dropped; the script drops and recreates it.

## 2. The script (in the plan: in the reply; once approved: a new file)
- Header comment: purpose, "Run on: EVERY company database" (or master), "Re-runnable: yes", the date.
- Re-runnable: guard each step, e.g. `IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id =
  OBJECT_ID(N'dbo.<Table>') AND name = N'<Column>')`; `CREATE OR ALTER` for procs, functions and views;
  `IF OBJECT_ID(N'dbo.<Table>', N'U') IS NULL` for a table. New columns are `NULL` or have a named DEFAULT.
- Match `1_DBObjects.sql`'s style: `[dbo].[Name]`, `GO` between batches, one `PRINT N'…';` per step.
- Format, file name and folder: [assumption: confirm with the team]. There is no numbered upgrade folder and no
  released sample yet (access tracker row 27). Never add the change to `1_DBObjects.sql`.
- **Where it goes:** while planning, show it in the reply. Once the developer approves, write it as a new UTF-8 file, at
  the path they give or `PhoenixRepository/Assets/DB/Upgrade_<yyyyMMdd>_<Change>.sql` [assumption: the team's release
  folder and name, confirm with the team]. Never run it.

## 3. After the script (point to the recipe, don't repeat it)
- EF model (efcore rule; recipe step 3): entity and context added as the generator would when implementing; the developer
  regenerates, including `CompiledModel/` (never hand-edited), before running.
- C# load and save places: recipe steps 4–7 (DTO and mapping, the edit screen's save line, the list grid, the
  API). Name the actual files for this table.
- One offer, e.g. "Shall I run impact-analysis on the procs that read it?"
