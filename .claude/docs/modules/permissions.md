# Permissions

verified-at: 5b26475 (15 Dec 2026). Scope: roles, menu and ribbon-button access, the rights editor, the API check.
A map, not the proof: read the code before stating a fact. If they differ, trust the code and propose the fix (kit-update skill).

## Where it lives
| Step | C# | SQL |
|---|---|---|
| Role at login | [inferred from code: FrmXtraFormLogin.cs › ValidateUserAsync, AssignGlobalObjects; GlobalAccountClass.cs › SetLoginUserInfo @ 5b26475] | `GetRoleWiseForms` |
| Menu | [inferred from code: frmMDIXtraFormMain.cs › HideSideMenuItem, InsertFormMasterData, OpeningSideBarForms @ 5b26475] | — |
| Ribbon buttons | [inferred from code: frmXtraFormCommon.cs › SetPermissionBaseActionAsync, SetPermissionBaseAction, IsUserAdmin @ 5b26475] | — |
| Edit button rights | [inferred from code: FrmXtraFormRoleWiseFormActions.cs › FetchGridData, Save @ 5b26475] | [inferred from code: 1_DBObjects.sql › GetRoleWiseFormActions, TRG_Statuses_InsertAction @ 5b26475] |

## Tables (each company DB) [inferred from code: 1_DBObjects.sql › Roles, UserRoles, FormMaster, FormActions, RoleWiseFormActions, RoleWiseForms @ 5b26475]
- `Roles`: `RoleName` (varchar 20), `IsActive`. Seeded: SuperAdmin, Admin, WEBAPI. [inferred from code: 3.2_DataSeed.sql › SuperAdmin, WEBAPI @ 5b26475]
- `UserRoles`: `UserId`, `RoleId`. Many allowed; the user screen keeps one. [inferred from code: FrmXtraFormUsersAddEdit.cs › existingRoles @ 5b26475]
- `FormMaster`: one row per menu element or dialog; `OrgFormName` = the form name buttons match on.
- `Statuses` of type `ACTION`: one per action; `Code` = a button's `AccessibleName`.
- `FormActions` (`FormId`, `ActionId`, `IsVisible`): actions listed per form.
- `RoleWiseFormActions` (`RoleId`, `FormId`, `ActionId`, `IsActive`): the grant. `RoleWiseForms`: menu access.

## Rules
1. **Login** takes one `UserRoles` row (`FirstOrDefault`, no order), so the session holds one role. `ActiveForms` = the role's active `RoleWiseForms`. [inferred from code: FrmXtraFormLogin.cs › ValidateUserAsync, AssignGlobalObjects @ 5b26475]
2. **Menu.** Role named exactly `Admin`/`SuperAdmin` sees all; others see entries in `ActiveForms`. Then `InsertFormMasterData` adds a `FormMaster` row for each new element under a known top group, `OrgFormName` = the element's `AccessibleName` (the form class). [inferred from code: frmMDIXtraFormMain.cs › HideSideMenuItem, ProcessElements @ 5b26475]
3. **Buttons**, on each screen's load: any role named Admin/SuperAdmin (case ignored) skips all checks. Else find `FormMaster` where `OrgFormName == form.Name`; not found = nothing hidden. Use `Roles.First()`. Only buttons that are visible and whose `AccessibleName` is an `ACTION` code are checked; those without an active grant are hidden, then any group with all items hidden. Uncoded buttons always show. [inferred from code: frmXtraFormCommon.cs › SetPermissionBaseAction, validActionCodes, allHidden @ 5b26475]
4. Most coded buttons sit on base forms. [inferred from code: frmXtraFormCrud.Designer.cs › NEWORDER @ 5b26475]
5. **FormActions rows** come only from the trigger on `Statuses`: a new `ACTION` row gets one row (`IsVisible` 1) per existing form. [inferred from code: 1_DBObjects.sql › TRG_Statuses_InsertAction @ 5b26475]
6. **Editor**: pick a role (active, not SuperAdmin) and one action. It lists forms with `OrgFormName` set and visible `FormActions` only; ticks save to `RoleWiseFormActions`. [inferred from code: FrmXtraFormRoleWiseFormActions.cs › BindDropdowns, ExceptRoles; 1_DBObjects.sql › GetRoleWiseFormActions @ 5b26475]
7. **API** uses none of these tables: the key is checked in the master DB; claims: tenant, database. [inferred from code: ApiKeyAuthenticationHandler.cs › HandleAuthenticateAsync, tenantCode @ 5b26475]

## Recipes
- **New button.** In every company DB add an `ACTION` status (or reuse a code); set the button's `AccessibleName` to the code; the screen must call `SetPermissionBaseAction` and its `Name` must match `OrgFormName`; grant it per role in the editor. Coding an existing button hides it from non-admins until granted.
- **New screen.** Open it from the menu once per company (makes `FormMaster`), then script its `FormActions`.
- **New role.** Roles screen per company DB; grant menu and buttons; set on users. [inferred from code: FrmXtraFormRolesAddEdit.cs › AddOrUpdate @ 5b26475]

## Known quirks [assumption: confirm each with Ketan]
- **New screens can't get button rights** (bug). Add a menu screen after the `ACTION` codes exist: no `FormActions` rows, so the editor never lists it and non-admins never see its coded buttons.
- **Duplicate grants** (bug). New grants have no ID and the grid isn't reloaded after Save. Tick a cell, Save, untick, Save: an inactive second row is added, the first stays active, the button still shows. [inferred from code: FrmXtraFormRoleWiseFormActions.cs › AddChangedItem, Save @ 5b26475]
- **Admin checks differ** (difference). Role `admin` gets all buttons (case ignored) but a filtered menu (exact case).
- **Form name vs class** (pattern-risk). Menu-made rows store the class; buttons match `form.Name`. Class `frmXtraFormOrdersAddEdit` has `Name` `FrmXtraFormOrdersAddEdit`: such a pair matches only under case-insensitive collation. [inferred from code: frmXtraFormOrdersAddEdit.Designer.cs › FrmXtraFormOrdersAddEdit @ 5b26475]
- **Inactive role** (difference): login doesn't check `Roles.IsActive`.
- **WEBAPI role** (bug). Five controllers need role `WEBAPI`, but the key handler adds no role claim: a valid key gets 403. [inferred from code: CategoryController.cs › WEBAPI @ 5b26475]
- **`IsReadOnly`** (difference): in the EF model, not in the script's table or `GetRoleWiseForms`. [inferred from code: RoleWiseForm.cs › IsReadOnly @ 5b26475]

## Open questions
- The seed has the `ACTION` type but no `ACTION` codes. Where do a new company's codes come from? [assumption: confirm with Ketan]
- One role per user: intended? [assumption: confirm with Ketan]
