---
name: upgrade-script
description: Drafts a SQL upgrade script for a Phoenix database change (add or change a column, table, index, view, function, stored procedure, trigger or seed row) for the developer to review and run through the team's own process. Use when asked to "write the database script", an "upgrade script", a "migration", an "ALTER TABLE", or to "add a column to <table>". It never runs SQL and never edits a committed script.
---

# upgrade-script

Follow `.claude/rules/db-scripts.md`; nothing here overrides it. **Never run SQL or connect to a database, and
never edit a committed script in `PhoenixRepository/Assets/DB/`.**

## 1. Check first (before drafting)
- **Does it exist already?** Recipe step 1: `git grep -n '<Column>' -- 'Phoenix.EFCore/<Entity>.cs' 'PhoenixRepository/DTO/*.cs'`,
  and `pwsh -NoProfile -File .claude/scripts/sql-refs.ps1 -Definition <Table>` for the current columns and types.
  If it exists, **say so first** (type, entity, DTO, screen) and ask what is really wanted (longer? another type?
  a second field?), with your default. **Write no script in that reply**; draft it once the developer answers.
- **Year tables**: `Customers`, `Items` and `PriceBands` have `_2024` and `_2025` copies. `GetCustomers` (`C.*`) and
  `GetItems` read `<Table>_<year>` for a past year, so a column those lists return must be in the year tables too, or
  that year's list can fail. Default: add it to every `<Table>_<year>` that exists (a live database may have more years
  than the repo); say so in the plan. A column no list returns: leave them out.
- **Which databases**: every company database (company tables), or master only (`Phoenix.EFCore.Master` tables).
- **Dependants**: `pwsh -NoProfile -File .claude/scripts/phx-find.ps1 <Table> <Column>` lists the procs,
  views, functions, triggers and indexes that use it, the log DB table, and the C# (the table name misses the
  column's indexes, so give both); name any list proc that should return a new column.
- **Audit log**: the EF model says which triggers the live table has (phx-find `TRG_<Table>_Audit TRG_<Table>_Log_Audit`).
  - Either of those: its SQL isn't in the repo, so ask the developer to run this on every company database (they
    can differ), then write only what it needs: `SELECT name, is_disabled, OBJECT_DEFINITION(object_id) FROM sys.triggers WHERE parent_id
    = OBJECT_ID(N'dbo.<Table>');`. Without it, write the rest and say auditing is still open. Never copy the old
    `TRG_<Table>_Log` pair from `1_DBObjects.sql`; if a company still has it live, work from its live version.
  - Only the `TRG_<Table>_Log` / `_Log_Delete` pair in the model: they copy a LISTED set of columns, so the column goes
    into `<Table>_Log` (LOG database, first) and both triggers (`CREATE OR ALTER TRIGGER`).
- **Indexes**: A column in an index (key or INCLUDE) or a constraint
  can't change type or shrink until that index or constraint is dropped; the script drops and recreates it.

## 2. The script (in the plan: in the reply; once approved: a new file)
- Header comment: purpose, "Run on: EVERY company database" (or master), "Re-runnable: yes", the date.
- Re-runnable: guard each step, e.g. `IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id =
  OBJECT_ID(N'dbo.<Table>') AND name = N'<Column>')`; `CREATE OR ALTER` for procs, functions and views;
  `IF OBJECT_ID(N'dbo.<Table>', N'U') IS NULL` for a table. New columns are `NULL` or have a named DEFAULT.
- Match `1_DBObjects.sql`'s style: `[dbo].[Name]`, `GO` between batches, one `PRINT N'…';` per step.
- Format, file name and folder: [assumption: confirm with the team]. There is no numbered upgrade folder and no
  released sample yet. Never add the change to `1_DBObjects.sql`.
- **Where it goes:** while planning, show it in the reply. Once the developer approves, write it as a new UTF-8 file, at
  the path they give or `PhoenixRepository/Assets/DB/Upgrade_<yyyyMMdd>_<Change>.sql` [assumption: the team's release
  folder and name, confirm with the team]. Never run it.

## 3. After the script (point to the recipe, don't repeat it)
- EF model (efcore rule; recipe step 3): entity and context added as the generator would when implementing; the developer
  regenerates, including `CompiledModel/` (never hand-edited), before running.
- C# load and save places: recipe steps 4–7 (DTO and mapping, the edit screen's save line, the list grid, the
  API). Name the actual files for this table.
- One offer, e.g. "Shall I run impact-analysis on the procs that read it?"
