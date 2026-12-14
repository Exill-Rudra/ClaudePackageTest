# Code map: where things are

verified-at: 5b26475 (8 Dec 2026; sub-list and goods-in rows traced in K3b). Scope: desktop screens, BLL/DAL, procedures and tables per module; the API; shared base forms.
Read on demand for "where is…" and "how do I add…" questions. Trust the code over this map; if they differ, say so and offer the corrected line.
Paths: screens are under `PhoenixWin/Views/<folder>/`, BLL under `PhoenixRepository/BLL/`, DAL under `PhoenixRepository/DAL/`, procedures in `PhoenixRepository/Assets/DB/1_DBObjects.sql` (UTF-16: search with `phx-find.ps1` or `sql-refs.ps1`).

## How a request flows (most modules; some look-up lists such as couriers and price bands read `_unitOfWork.<Entity>.GetAll()` in the screen)
Screen (`FrmXtraForm…`, a `FrmXtraFormCrud` list or a `FrmXtraFormCrudSave` edit dialog) → static `…BLL.Get…Async` → `internal static …DAL.Get…Async` → `DbContextFactory.Create().GetProcedures().<Proc>Async(filterQuery)` → stored procedure `dbo.<Proc>` → result mapped to a DTO with AutoMapper (`MapperConfig.cs`). Saves go the other way through the unit of work: `_unitOfWork.<Entity>.AddOrUpdate(entity)` then `_unitOfWork.Complete()`. [inferred from code: InvoicesBLL.cs › GetInvoicesAsync; InvoicesDAL.cs › GetInvoicesAsync; FrmXtraFormCustomersAddEdit.cs › (save: AddOrUpdate, Complete) @ 5b26475]
**35 of the 126 procedures mapped in `Innovation2EntitiesProcedures.cs` are not defined in any `Assets/DB` script**, including every `…API` procedure, `GetOrderReturns`, `GetOrderReturnDetails`, `GetPriceBands`, `GetSizes`, `GetColors`, `GetCustomersProspects`, `GetCalendarEvents`. For those, SQL can't be read from the repo. [inferred from code: Innovation2EntitiesProcedures.cs vs 1_DBObjects.sql › CREATE PROCEDURE names @ 5b26475] Where they are kept: [assumption: confirm with Ketan]
List procs take a `filterQuery` string built by the screen (for example `" and I.CustomerID = 5"`). [inferred from code: FrmXtraFormInvoices.cs › (filterCriteria) @ 5b26475]

## Menu → screen
- The side menu is a DevExpress accordion in `frmMDIXtraFormMain`. Each entry's `AccessibleName` is the **form class name**; `OpeningSideBarForms` finds that type by reflection and opens it as an MDI tab with `FormScopeFactory.CreateForm`. [inferred from code: frmMDIXtraFormMain.cs › OpeningSideBarForms @ 5b26475]
- At start-up `InsertFormMasterData` copies every menu entry into table `FormMaster` (`FormName` = element, `FormDisplayName` = menu text, `OrgFormName` = form class). Edit dialogs are seeded there with `FormType = 'DIALOG'`. Permissions key on `FormMaster.OrgFormName`. [inferred from code: frmMDIXtraFormMain.cs › InsertFormMasterData, ProcessElements; 3.2_DataSeed.sql › INSERT INTO dbo.FormMaster @ 5b26475]
- Top-level groups (seed): Sales, Purchasing, Inventory, Products, Users & Roles, System, Exit. [inferred from code: 3.2_DataSeed.sql › INSERT INTO dbo.FormMaster @ 5b26475]
- The menu text and which group each list screen sits under are set in the main form's designer, which this map does not read. Group per screen below follows its `Views/` folder. [assumption: confirm with Ketan]
- To find the menu text for a screen: `git grep -n '"<FormClassName>"' -- 'PhoenixWin/Views/frmMDIXtraFormMain.Designer.cs'` (a symbol search; don't open the designer).

## Modules: list screen → edit screen → BLL → DAL → procs → main tables
| Module | List screen | Edit screen | BLL | DAL | Main procs / functions | Main tables |
|---|---|---|---|---|---|---|
| Sales orders | `Orders/FrmXtraFormOrders` | `Orders/frmXtraFormOrdersAddEdit` (class `FrmXtraFormOrdersAddEdit`) | `OrdersBLL`, `OrderDetailsBLL` | `OrdersDAL`, `OrderDetailsDAL` | `GetOrders`, `GetOrderDetails`, `GetOrdersDataReports` | `Orders`, `OrderDetails`, `OrderFinishes`, `Customers`, `Statuses` |
| Order workflow | `Orders/FrmXtraFormOrdersApproval`, `…Picking`, `…Packing`, `…InProduction`, `…InProductionReceived`, `…Finishing`, `FrmXtraFormForwardOrders`, `FrmXtraFormMailManifestOrder` | (open the order edit screen) | `OrdersBLL` | `OrdersDAL` | `GetOrders` (filtered by status) | `Orders`, `OrdersConsignmentNo` (packing/DPD) |
| Back orders | `Orders/FrmXtraFormBackOrders` | `Orders/FrmXtraFormBackOrdersAddEdit` | `BackOrdersBLL`, `BackOrderDetailsBLL` | `BackOrdersDAL`, `BackOrderDetailsDAL` | `GetBackOrders`, `GetBackOrderDetails` | `BackOrders`, `BackOrderDetails`, `BackOrderFinishes`, `Orders` |
| **Invoices (the list)** | `Invoices/FrmXtraFormInvoices` | `Invoices/FrmXtraFormInvoicesAddEdit` | `InvoicesBLL`, `InvoiceDetailsBLL` | `InvoicesDAL`, `InvoiceDetailsDAL` | `GetInvoices`, `GetInvoiceDetails`, `GetInvoiceDataReport`, `GetInvoiceFinishesReport` | `Invoices`, `InvoiceDetails`, `InvoiceFinishes`, `Customers`, `CustomerDeliverAddresses`, `Statuses`, `InvoiceType` |
| Invoice search (line level, not the list) | `Invoices/FrmXtraFormInvoiceSearch` | — | `InvoiceSearchBLL` | `InvoiceSearchDAL` | `GetInvoiceSearchData` | `InvoiceDetails`, `Invoices`, `Items` |
| Credit returns | `Orders/FrmXtraFormOrderCreditReturn` | `Orders/FrmXtraFormOrderCreditReturnAddEdit` | `OrderReturnsBLL`, `OrderReturnDetailsBLL` | `OrderReturnsDAL`, `OrderReturnDetailsDAL` | `GetOrderReturns`, `GetOrderReturnDetails` | `OrderReturn`, `OrderReturnDetail` entities |
| Customers | `Customers/FrmXtraFormCustomers` | `Customers/FrmXtraFormCustomersAddEdit` (binds the `Customer` entity through `CustomersBindingSource`) | `CustomersBLL` | `CustomersDAL` | `GetCustomers` | `Customers`, `PriceBands`, `VATStatus`, `CustomerSundry`, `Statuses` |
| Customer sub-lists | `FrmXtraFormCustomerContacts`, `FrmXtraFormCustomerDeliveryAddress`, `FrmXtraFormCustomerProductDiscount`, `FrmXtraFormCustomerFinishes`, `FrmXtraFormCustomersProspects`, `FrmXtraFormCustomerAccountStatusLogs` | matching `…AddEdit` dialogs | `CustomersContactsBLL`, `CustomerDeliverAddressesBLL`, `CustomerProductDiscountBLL`, `FinishesBLL`, `CustomerLogBLL` | `CustomersContactsDAL`, `CustomerDeliverAddressesDAL`, `CustomerProductDiscountDAL`, `FinishesDAL`, `CustomerLogDAL` | `GetCustomersContacts`, `GetCustomerDeliverAddresses`, `GetCustomerProductDiscount(s)`, `GetFinishes`, `GetCustomerAccountStatusLogs` | `CustomerContacts`, `CustomerDeliverAddresses`, `CustomerProductDiscount`, `CustomerLog` (see `customers.md`) |
| Price bands (school bands) | `Customers/frmXtraFormCustomersPriceBand` (reads `_unitOfWork.PriceBand` directly) | `Customers/frmXtraFormCustomersPriceBandAddEdit` | `PriceBandBLL` | `PriceBandsDAL` (API only) | `GetSchoolRate`, `GetDiscountRate` (functions) | `PriceBands` |
| Products | `Products/frmXtraFormProducts` | `Products/frmXtraFormProductsAddEdit` | `ProductsBLL` | `ProductsDAL` | `GetProducts`, `GetApprovedProducts` | `Products`, `Categories`, `VATRate`, `Suppliers` |
| Items (SKUs) | `Products/FrmXtraFormItemsMaintenance`, `FrmXtraFormItemCreation` | — | `ItemsBLL` | `ItemsDAL` | `GetItems` | `Items`, `Products`, `Colours`, `Sizes` |
| Stock levels | `Stocks/FrmXtraFormInventory` | — | `InventoryBLL` | `InventoryDAL` | `GetInventoryItemsNew` (view `VW_InventoryItemsNew`) | `Inventory`, `Items` (see `stock.md`) |
| Stock by location | `Stocks/FrmXtraFormStockMaintenance`, `FrmXtraFormStockTransfers`, `frmXtraFormStockMovements` | — | `StockBLL`, `StockTransferBLL`, `StockMovementBLL` | `StockDAL`, `StockMovementDAL`, `StockTransferDAL` | `GetStock`, `GetStockMovements`, `GetStockTransferDetails(New)` | `Stock`, `Items`, `VW_LocationDetails` |
| Purchasing | `POrders/FrmXtraFormPurchaseOrders` | `POrders/FrmXtraFormPurchaseOrderAddEdit` | `PurchaseOrdersBLL`, `PurchaseOrderDetailsBLL` | `PurchaseOrdersDAL`, `PurchaseOrderDetailDAL` | `GetPurchaseOrders`, `GetPurchaseOrderDetails` | `PurchaseOrder`, `PurchaseOrderDetail`, `PurchaseOrderItemReceived`, `Suppliers` |
| Goods in | `POrders/FrmXtraFormGoodsReceived`, `FrmXtraFormGoodsAllocation`, `FrmXtraFormGoodsScheduleDelivery`, `FrmXtraFormStockEta` | — | `GoodsReceivedBLL`, `GoodsAllocationBLL` | `GoodsReceivedDAL`, `GoodsAllocationDAL` | `GetGoodsReceived`, `GetGoodsAllocationData`; triggers `TRG_PurchaseOrderDetails_Insert_UnitReceived`, `TRG_PurchaseOrderDetails_Stock_UPD` | `PurchaseOrderDetail`, `PurchaseOrderItemReceived`, `Stock` (see `purchasing.md`, `stock.md`) |
| Users | `Account/FrmXtraFormUsers` | `Account/FrmXtraFormUsersAddEdit` | `UserBLL` | `UserDAL` | `GetUsers` | `Users`, `UserRoles`, `Roles` |
| Roles | `Account/FrmXtraFormRoles` | `Account/FrmXtraFormRolesAddEdit` | `RoleBLL` (unit of work) | — | — | `Roles` |
| Permissions (form actions) | `Account/FrmXtraFormRoleWiseFormActions` | — | `RoleWiseFormActionsBLL` | `RoleWiseFormActionsDAL` | `GetRoleWiseFormActions` | `FormMaster`, `FormActions`, `RoleWiseFormActions`, `Statuses` (type `ACTION`) |
| Reports | `Reports/XtraFormReportViewer` showing `PhoenixWin/Reports/XtraReport*` (invoice, order acknowledgement, manifest, labels, back orders…) | — | `…BLL.Get…DataReport(Async)`, e.g. `InvoicesBLL.GetInvoiceDataReportAsync`, `OrdersBLL.GetOrdersDataReportsAsync` | `InvoicesDAL`, `OrdersDAL` | `GetInvoiceDataReport`, `GetOrdersDataReports`, `Get…AdditionalChargesReport` | as the module |
| Settings (company) | `Utility/FrmXtraFormSettings` | `Utility/FrmXtraFormAppSettingsAddEdit` | `AppSettingsBLL` | `AppSettingsDAL` | `GetAppSettings` | `AppSettings` |
| Look-ups | `Others/`: couriers, suppliers, locations, statuses/status types, VAT rates/status, additional services; `Products/`: categories, colours, sizes | matching `…AddEdit` dialogs | `StatusesBLL`, `SuppliersBLL`, `ColoursBLL`, `SizesBLL`, `VATStatusBLL` … | — | `GetStatuses` | `Statuses`, `StatusTypes`, `Couriers`, `Suppliers`, `VATRate`, `VATStatus` |
| Companies (master DB) | `MasterDB/FrmXtraFormCompanySelector` (shown first at start-up) | `MasterDB/FrmXtraFormCompanyAddEdit` | `BLL/MasterDB/CompanyBLL`, `BLL/MasterDB/AppSettingsBLL` | `CompanyDAL` | — | master DB, model `Phoenix.EFCore.Master` |

Row tags:
- Orders, back orders, invoices, invoice search, returns, customers, products, items, stock, purchasing, users, permissions, settings, companies: [inferred from code: each list screen's `.cs` › its `…BLL.Get…Async` call; each BLL › DAL method; each DAL › `GetProcedures().<Proc>Async`; procedure bodies in 1_DBObjects.sql › FROM/JOIN @ 5b26475]
- `GetOrderReturns` and `GetOrderReturnDetails` are mapped in `Innovation2EntitiesProcedures.cs` but are **not defined in any script in `Assets/DB/`**, nor is the `OrderReturn` table, so their tables are not traced. How a return becomes a `CRD` credit note is traced in `invoices.md`. [assumption: confirm with Ketan where these procedures are kept]
- Order workflow screens filter `GetOrders` by status: [assumption: confirm with Ketan] (not each screen traced).
- Customer sub-lists and goods in: [inferred from code: each DAL › `GetProcedures().<Proc>Async`; frmXtraFormGoodsReceived.cs › SaveAsync; frmXtraFormGoodsAllocation.cs › PrepareStockAndPODToSave @ 5b26475] (K3b; details in `customers.md`, `purchasing.md`).
- Look-ups and reports: names from the form classes and BLL file names only; DAL and procs not traced. [assumption: confirm with Ketan]

## Which screen for which question
- "The list of invoices" = `FrmXtraFormInvoices` (`InvoicesBLL.GetInvoicesAsync` → `InvoicesDAL.GetInvoicesAsync` → `GetInvoices`; the sync `FetchGridData` path uses `InvoicesBLL.GetInvoices`). `FrmXtraFormInvoiceSearch` is a separate line-level search (`GetInvoiceSearchData`). [inferred from code: FrmXtraFormInvoices.cs › (GetInvoicesAsync call); FrmXtraFormInvoiceSearch.cs › (GetInvoiceSearchDataAsync call) @ 5b26475]
- Both invoice screens have an Excel export button `barButtonItemExportToXLSX`, set visible in their constructors. A change to "the invoices list" may need both. [inferred from code: FrmXtraFormInvoices.cs › FrmXtraFormInvoices (ctor); FrmXtraFormInvoiceSearch.cs › FrmXtraFormInvoiceSearch (ctor) @ 5b26475]
- An order line's price: the order screen and the BLL copies (`pricing.md`). Stock figures: triggers (`stock.md`). Statuses and numbering: `orders.md`.
- Customers, bands and credit: `customers.md`. Order → invoice, invoice statuses, credit notes, Sage hand-off: `invoices.md`. API endpoints, company per request, order import: `api.md`. POs and goods in: `purchasing.md`.

## Shared base forms (`PhoenixWin/Views/Common/`)
| Form | Provides |
|---|---|
| `FrmXtraFormCommon` (base of all) | `SetPermissionBaseAction(Async)` (hides ribbon items by role), `IsUserAdmin`, `ExportToExcel`/`ExportToXLSX`, grid layout save/load (`SaveGridLayoutToDatabase`, `LoadGridLayoutFromDatabase`), progress/overlay helpers, `SafeInvoke`, back-order and invoice helpers including total/VAT-only pricing copies (`CalculateBackOrderDetailsColumns…`, `CalculateInvoiceDetailsColumns…`, `SaveInvoiceDetails`). |
| `FrmXtraFormCrud` : Common | List screens: the ribbon (Add/Edit/Delete/Refresh/Export…, each button's `AccessibleName` is an `ACTION` code), grid row selection and layout helpers, `MDIMainForm` link. |
| `FrmXtraFormCrudSave` : Common | Edit dialogs: Save/Refresh buttons, `ControlEdited` (dirty tracking), `SetButtonsEnable`. |
| `XtraUserControlCrud` | The same ribbon as a user control. |
[inferred from code: frmXtraFormCommon.cs › SetPermissionBaseActionAsync, ExportToExcel; frmXtraFormCrud.cs › FrmXtraFormCrud; frmXtraFormCrudSave.cs › FrmXtraFormCrudSave, ControlEdited @ 5b26475]
- Forms are created with `FormScopeFactory.CreateForm<T>()`, inside the chosen company's scope; `FormRegistrationHelper.RegisterForms` registers every form, so a new form needs no registration. [inferred from code: Common/ServiceLocator.cs › FormScopeFactory, FormRegistrationHelper @ 5b26475]
- Start-up: `Program.Main` → company selector → `CreateTenantScope` → login → `FrmMDIXtraFormMain`. [inferred from code: PhoenixWin/Program.cs › Main, CreateTenantScope @ 5b26475]

## API (`Phoneix.API`, folder spelled that way)
| Controller | Endpoints | Calls |
|---|---|---|
| `PhoenixERPController` (template `[controller]/[action]`, slugified: `phoenix-erp/get-customers`) | `GetCustomersAsync`, `GetCustomerFinishesAsync`, `GetCustomerDeliveryAddressesAsync`, `PostCustomerDeliveryAddressesAsync`, `GetCustomerProductDiscountsAsync`, `GetProductsAsync`, `GetColorsAsync`, `GetSizesAsync`, `GetItemsAsync`, `GetPriceBandsAsync`, `GetInventoryItemsAsync` (+ a second inventory action), `PostOrderAsync`, `GetDispatchMethodAsync` | `CustomersBLL.GetCustomersAPIAsync`, `FinishesBLL.GetCustomerFinishesAPIAsync`, `CustomerDeliverAddressesBLL.GetCustomerDeliverAddressesAPIAsync`/`AddOrUpdate`, `CustomerProductDiscountBLL.GetCustomerProductDiscountsAPIAsync`, `ProductsBLL.GetProductsAPIAsync`, `ColoursBLL.GetColorsAPIAsync`, `SizesBLL.GetSizesAPIAsync`, `ItemsBLL.GetItemsAPIAsync`, `PriceBandBLL.GetPriceBandsAPIAsync`, `InventoryBLL.GetInventoryItemsAPIAsync`/`GetInventoryItemsNewAPIAsync`, `OrdersBLL.ValidateOrderPostDataFromAPI` + `CreateOrderFromAPI`, `StatusesBLL.GetDispatchMethodAPIAsync` |
| `EmailController` | 3 actions | `EmailTemplatesBLL.SaveSentEmailLog`, `OrdersBLL.UpdateEmailDateForwardOrder` |
| `AuthController` | `apikey` | — |
| `PaymentController` | 3 actions | not traced |
| `SyncController` | `notify` | SignalR hubs |
| `Category`, `Color`, `Item`, `Product`, `Size` controllers | none active: they derive from `BaseController<T, TContext>`, whose actions are commented out | — |
[inferred from code: Phoneix.API/Controllers/*.cs › class attributes, [Http…] actions, BLL calls; BaseController.cs › (commented actions) @ 5b26475]
- **Auth and tenant entry points (names only):** scheme `ApiKey` → `ApiKeyAuthenticationHandler`; `TenantFilter.OnActionExecutionAsync` (applied with `[ServiceFilter(typeof(TenantFilter))]`), `TenantConnectionResolver`, `TenantContext`, `TenantInitializer.InitializeTenant`; hubs `NotificationHub`, `PublicNotificationHub`; background `ChangeTrackingWorker` with `BadgeChangeHandler`, `StockChangeHandler`. [inferred from code: Phoneix.API/Program.cs › AddAuthentication, AddScoped, MapHub; Tenant/TenantFilter.cs › OnActionExecutionAsync @ 5b26475]
- Desktop and API reach the same BLL: `PostOrderAsync` and the customers-screen web import both run `OrdersBLL.CreateOrderFromAPI`. [inferred from code: PhoenixERPController.cs › PostOrderAsync; frmXtraFormCustomers.cs › ImportBulkWebOrdersAsync @ 5b26475]

## Other projects
- `Phoenix.SAGEService`: WinForms app (company selector, then `FrmXtraFormSAGEService` with timers) that exports invoices to Sage as XML (`FrmXtraFormSAGEService.ExportSAGEInvoiceXMLAsync` → `InvoicesBLL.GetInvoicesSAGEAsync` → `GetInvoicesSAGE`; lines `GetInvoiceDetailsSAGE`). **Out of scope for the kit:** listed only. [inferred from code: FrmXtraFormSAGEService.cs › ExportSAGEInvoiceXMLAsync @ 5b26475]
- `Phoenix.EFCore` (company model, generated) and `Phoenix.EFCore.Master` (master model, generated): see `rules/efcore.md`.
- `Phoenix.xUnitTest`: no working test suite yet.
