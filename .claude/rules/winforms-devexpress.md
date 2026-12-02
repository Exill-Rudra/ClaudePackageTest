---
paths:
  - "PhoenixWin/**"
---

# PhoenixWin: WinForms and DevExpress desktop app

- `Phoenix.Win.csproj` targets `net10.0-windows7.0` and references DevExpress. Build it on Windows. In WSL it can't build: say `build blocked: Windows/DevExpress needed` rather than guessing. [inferred from code: PhoenixWin/Phoenix.Win.csproj › TargetFramework @ 5b26475]
- **Don't hand-edit `*.Designer.cs` or `*.resx`:** describe the designer change for the developer. If the developer asks you to edit one, the edit asks for approval first.
- **Startup order:** `Program.Main` shows the company selector (`FrmXtraFormCompanySelector`) first. `CreateTenantScope` then builds that company's EF context, and registers the login form and the other forms in that scope. Code in a form always runs against the company the user picked. [inferred from code: PhoenixWin/Program.cs › Main, CreateTenantScope @ 5b26475]
- **Forms come from dependency injection.** `FormRegistrationHelper.RegisterForms` registers every public, non-abstract `Form` in the `PhoenixWin` namespace as transient. A new form needs no manual registration. [inferred from code: PhoenixWin/Common/ServiceLocator.cs › FormRegistrationHelper.RegisterForms @ 5b26475]
- **Screens hold pricing copies.** The order, back-order, credit-return, invoice, packing and picking screens, plus the shared helpers in `frmXtraFormCommon.cs`, calculate line prices in their own `Calculate…Columns` methods. Change one, check all; the full tagged list is in `.claude/docs/modules/pricing.md` (find them: `git grep -nE 'Calculate\w*Columns' -- 'PhoenixWin/*.cs'`).
- **Screens call the BLL** (`PhoenixRepository/BLL`, static methods). Put business logic in the BLL, not in a form, unless the developer says otherwise.
- **Status lists come from data** (`StatusesBLL.GetStatusesAsync("<type>")`). Match on `Code`; never hard-code a status ID.
