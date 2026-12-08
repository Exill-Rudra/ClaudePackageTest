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

## Recipe: add a screen or ribbon action (example: `FrmXtraFormInvoices`)
1. **List screen:** a public class deriving from `FrmXtraFormCrud` (edit dialogs: `FrmXtraFormCrudSave`), constructor taking what it needs by DI (`IUnitOfWork`). DI registration is automatic. [inferred from code: FrmXtraFormInvoices.cs › FrmXtraFormInvoices; Common/ServiceLocator.cs › FormRegistrationHelper.RegisterForms @ 5b26475]
2. **Menu entry:** the developer adds an accordion element in the main form's designer with `AccessibleName` = the form class name; `OpeningSideBarForms` opens it by reflection and `InsertFormMasterData` adds its `FormMaster` row at start-up. A dialog needs a `FormMaster` row with `FormType = 'DIALOG'` (seed example: `FrmXtraFormRolesAddEdit`). [inferred from code: frmMDIXtraFormMain.cs › OpeningSideBarForms, InsertFormMasterData; 3.2_DataSeed.sql › INSERT INTO dbo.FormMaster @ 5b26475]
3. **Opening a dialog:** `FormScopeFactory.CreateForm<FrmXtraForm…AddEdit>()` then `ShowDialog()`. [inferred from code: FrmXtraFormInvoices.cs › OpenAddEditForm @ 5b26475]
4. **Ribbon button:** the inherited buttons (`barButtonItemAdd`, `…Edit`, `…ExportToXLSX`…) are shown in the constructor (`.Visibility = BarItemVisibility.Always`) and wired with `ItemClick +=`. A new button is added in the designer. [inferred from code: FrmXtraFormInvoices.cs › FrmXtraFormInvoices (ctor) @ 5b26475]
5. **Permission (ACTION):** a button's `AccessibleName` must equal a `Statuses.Code` of type `ACTION`. A new action = a new `Statuses` row of that type (script, every company DB); trigger `TRG_Statuses_InsertAction` then adds a `FormActions` row for every form. Call `SetPermissionBaseAction(_unitOfWork, this)` on load; it hides buttons the user's first role lacks, admins skip it, and it matches the form by `FormMaster.OrgFormName == form.Name`. [inferred from code: frmXtraFormCommon.cs › SetPermissionBaseActionAsync; FrmXtraFormInvoices.cs › (SetPermissionBaseAction call); 1_DBObjects.sql › TRG_Statuses_InsertAction @ 5b26475]
6. **Data:** load through the BLL (bll-dal rule); where everything lives: `.claude/docs/code-map.md`.
