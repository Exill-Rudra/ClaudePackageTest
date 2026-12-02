# Phoenix ERP: handbook for Claude

Phoenix is Innovation's schoolwear ERP: orders, pricing, stock, purchasing, invoices, customers.
.NET 10 WinForms/DevExpress desktop (`PhoenixWin`) and Web API (`Phoneix.API`) on a shared BLL/DAL (`PhoenixRepository`), EF Core and SQL Server.

## Build and test
- Windows: `dotnet build Phoenix.sln` [assumption: confirm with Ketan]
- WSL: `dotnet build` each of Phoenix.EFCore, Phoenix.EFCore.Master, PhoenixRepository/Phoenix.Repository, Phoneix.API/Phoenix.API (`.csproj`). Desktop and Sage are Windows-only. [inferred from code: Phoenix.Win.csproj › TargetFramework; Phoenix.SAGEService.csproj › TargetFramework @ 5b26475]
- No working test suite yet.

## Done means
Changed projects build with 0 errors (else `build blocked: <reason>`); tests passed, or you say none cover it; a logic change ends with a plain-English summary naming the copies and companies affected.

## End-of-task report
After any task that edited files or ran commands, end with:
- **Files changed:** one line each; for `.claude/` or `eval/` files, add the undo.
- **Commands run:** including any blocked or refused, with the `[kit]` rule.
- **Build/tests:** what ran and the result, or `not run: <reason>`.
- **Findings:** bugs or risks noticed (rows added to findings.md); security ones in the session only.
- **Not verified:** what you did not check or could not run.

## Notes
Read before working on that area (if missing, say so and use the code): `.claude/docs/modules/pricing.md`, `.claude/docs/modules/stock.md`, `.claude/docs/modules/orders.md`.

## Before you start
- For any task bigger than a one-line fix: restate the request in one line, list your
  assumptions, and name the files or modules you expect to touch.
- If the request is unclear AND touches pricing, stock, VAT, credit, order status or
  database scripts: stop and ask. At most 3 questions, each with your proposed default.
  Always ask when:
  - the company (database) is not stated and the change touches data or schema;
  - a pricing change does not say which copies (order screens, BLL, the CreateOrderFromAPI copy
    in OrdersBLL, back orders, returns);
  - the calculation has no worked example in .claude/docs/modules/;
  - it is unclear whether a schema change is a new SQL script, an EF model change, or both.
- Never invent a business rule. If the notes and the code don't answer it, say so.
- If the code contradicts a note, trust the code, say so, and propose /kit-update.

## Phoenix traps
1. **Pricing is copied, not shared.** Line prices are calculated separately in the API/customer-import BLL copy, other BLL copies, the order, back-order, credit-return, invoice, packing and picking screens, shared helpers and SQL. Change one, check all. Full tagged list: `.claude/docs/modules/pricing.md`. Find them: `git grep -nE 'Calculate\w*Columns|GetSchoolRate' -- '*.cs'`.
   That covers C# only: `PhoenixRepository/Assets/DB/1_DBObjects.sql` is UTF-16, so search it via `iconv -f UTF-16LE -t UTF-8`.
2. **One database per company**, listed in a master database; desktop picks at startup, API per request [inferred from code: PhoenixWin/Program.cs › CreateTenantScope; TenantFilter.cs › OnActionExecutionAsync @ 5b26475]. Schema changes apply to every company [assumption: confirm with Ketan].
3. **Statuses are data:** rows by type (`SOSTATUS`, `POSTATUS`, …) matched by `Code`; never hard-code an ID [inferred from code: OrdersBLL.cs › CreateOrderFromAPI @ 5b26475].
4. **Logic is split C#/SQL.** The DAL calls stored procedures [inferred from code: OrdersDAL.cs › GetOrders @ 5b26475]; stock figures are kept by SQL triggers (see `.claude/docs/modules/stock.md`). Follow values into SQL, triggers included.

## How to work
- Plan mode first (Shift+Tab) for pricing, stock and DB scripts; otherwise present the plan and wait for approval before editing.
- Phoenix facts not in the notes: propose /kit-update, not personal memory. /kit-update is planned; until it exists, put the proposed note change in your reply.
- Log, don't fix: a problem outside the task becomes a row in `.claude/docs/findings.md` (file › symbol, category, evidence, status "observation to confirm"; create the file if missing; if the write is refused, reply with the row). "bug" only with an input that gives a wrong result, else "pattern-risk".
- Security findings: tell the developer in the session only; never write them anywhere.
- Search with a file filter (`-- '*.cs'`, `--include='*.cs'`); whole-repo searches are blocked because config files are in the repo.
- Explain *why* from git history (`git log -S/-L`, `git blame`); cite the commit.

## Never
- Change, add or remove a package or package version.
- Read `appsettings*.json`, `App.config`, `*.pubxml`, `*.pfx`, `*.publishsettings` or other secret files; repeat a secret seen in source.
- Touch a database (`sqlcmd`, `bcp`, `dotnet ef`, any tool).
  This block is best-effort; the real control is that Claude never has a connection string.
- Force-push, or push to `main`, `Development`, `QA`, `Staging…` or `Production…`.
- Hand-edit EF generated files or existing scripts in `PhoenixRepository/Assets/DB/`.

## Ask first
- Any other `git push`; `dotnet run`.
- Edits to `*.Designer.cs`, `*.resx`, `*.csproj` or `*.props`.
