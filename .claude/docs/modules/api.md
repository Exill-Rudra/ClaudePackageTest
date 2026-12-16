# API (`Phoneix.API`, folder spelled that way)

verified-at: 5b26475 (14 Dec 2026, re-audited line by line). Scope: what the API does for callers (endpoint → BLL), how a request picks its company, the order-import path. Auth by name and flow only. Controller list: `code-map.md` › API.
A map, not the proof: read the code before stating a fact. If they differ, trust the code and propose the fix (kit-update skill).

## Where it lives
| Step | C# | SQL |
|---|---|---|
| Endpoints | [inferred from code: PhoenixERPController.cs (route `PhoenixERP/[action]`); EmailController.cs; AuthController.cs; PaymentController.cs; SyncController.cs @ 5b26475] | the `…API` procs (paged: `offset`, `limit`); not defined in `Assets/DB` |
| Company per request | [inferred from code: Tenant/TenantFilter.cs › OnActionExecutionAsync; Tenant/TenantConnectionResolver.cs; Program.cs › AddScoped<TenantFilter> @ 5b26475] | master DB table `Companies` |
| Auth (names) | [inferred from code: Program.cs › AddAuthentication("ApiKey"); Services/ApiKeyAuthenticationHandler.cs; AuthController.cs › GenerateApiKey @ 5b26475] | — |
| Order import | [inferred from code: PhoenixERPController.cs › PostOrderAsync; OrdersBLL.cs › ValidateOrderPostDataFromAPI, CreateOrderFromAPI, CalculateOrderDetailsColumnsAsync; UnitOfWork.cs › CompleteOrdersAsync @ 5b26475] | `Orders`, `OrderDetails`, `OrderFinishes` |
| Push to clients | [inferred from code: Program.cs › MapHub; SyncController.cs › Notify; Services/WorkerService/ChangeTrackingWorker.cs, StockChangeHandler.cs, BadgeChangeHandler.cs @ 5b26475] | — |

## Rules
1. **Read endpoints** call the BLL `…APIAsync` methods with a `filterQuery`, `offset` and `limit` (except `GetCountriesAsync`: unpaged, `CountriesBLL.GetCountries`): customers, finishes, delivery addresses, customer-product discounts, products, colours, sizes, items, price bands, inventory, dispatch methods. They return the same company data the desktop shows. [inferred from code: PhoenixERPController.cs › Get…Async actions @ 5b26475]
2. **Write endpoints**: `PostOrderAsync` (orders), `PostCustomerDeliveryAddressesAsync` (delivery addresses), `EmailController`: `send-email` and `send-email-queue` (SMTP, logged to `EmailLog`; stamps the forward-order email date for `FORWARDORDERCONFIRMATION`) and `upload` (attachments). [inferred from code: EmailController.cs:34, :155, :283 @ 5b26475] [inferred from code: PhoenixERPController.cs; EmailController.cs › (OrdersBLL.UpdateEmailDateForwardOrder) @ 5b26475]
3. **Company.** Every controller with `[ServiceFilter(typeof(TenantFilter))]` picks the company DB before the action runs: from the `X-DatabaseName` header; else a `database` claim; else, for the `apikey` login body, its tenant code looked up in master `Companies` (`PhoenixDB.<DBName>`). The filter then sets `TenantContext`, builds the tenant scope and its `Innovation2Entities`, so the BLL runs against that company. [inferred from code: Tenant/TenantFilter.cs › OnActionExecutionAsync @ 5b26475]
4. **Auth flow.** `PhoenixERPController` and `EmailController` require scheme `ApiKey` (`ApiKeyAuthenticationHandler`). A caller gets a key from `POST api/auth/apikey` for its company (each request replaces the company's one stored key, so earlier keys stop working) and sends it in the `PhoenixERP-Api` header. Payment and sync endpoints: not traced here. [inferred from code: PhoenixERPController.cs, EmailController.cs › (Authorize ApiKey attribute); AuthController.cs › GenerateApiKey @ 5b26475]
5. **Order import (`PostOrderAsync`).** `ValidateOrderPostDataFromAPI` collects every error: order type `STO` or `FNO`; active customer; active delivery address of that customer; `WebOrderNum` given and new; forward orders need a future dispatch date; lines need active items and units > 0; `FNO` needs finishes. Then `CreateOrderFromAPI`. [inferred from code: OrdersBLL.cs › ValidateOrderPostDataFromAPI @ 5b26475]
6. **`CreateOrderFromAPI`.** Status `ORDERAWAITINGAPPROVAL`; user `WebAPI` when none is sent; VAT status `T1` when the customer has none; finishes priced from their `Finishes` rows; stocked lines allocate min(units, available) unless a forward order (0); each line priced by **the OrdersBLL copy** (`pricing.md`); header totals; one transaction. Returns the `OrderNo`. [inferred from code: OrdersBLL.cs › CreateOrderFromAPI; UnitOfWork.cs › CompleteOrdersAsync @ 5b26475]
7. **The same path from the desktop.** The customers screen's bulk web-order import calls `CreateOrderFromAPI` directly. [inferred from code: frmXtraFormCustomers.cs › ImportBulkWebOrdersAsync @ 5b26475]

## Examples (illustrative inputs, not Phoenix data)
- **Rejected.** `STO`, `WebOrderNum` "W-1001" already used, one line with units 0: 400 with both errors listed; nothing saved.
- **Allocated.** Stocked item, 10 ordered, 6 available, not forward: `UnitsAllocated` 6; forward order: 0.

## Known quirks [assumption: confirm each with the team]
- **Unknown dispatch code is ignored** (pattern-risk). `CreateOrderFromAPI` sets `DispatchID` only when `DispatchMethodCODE` matches a `DISPATCHCODE` row (any case); a blank or mistyped code leaves it null with no error, and validation never checks it. The desktop web import instead falls back to the default delivery address's dispatch method. [inferred from code: OrdersBLL.cs › CreateOrderFromAPI; frmXtraFormCustomers.cs › ImportBulkWebOrdersAsync @ 5b26475] [assumption: whether every caller always sends a code; the web shop's payload would confirm it]
- **Import skips validation** (difference). The desktop web import doesn't call `ValidateOrderPostDataFromAPI`, so the API's checks (duplicate `WebOrderNum`, active address…) don't apply there.
- **Where the SO number is set** (difference). Neither `CreateOrderFromAPI` nor the order screen assigns `OrderNo`, and no default or trigger in `Assets/DB` does; `GenerateSONumber` is called only by back-order conversion. Is a DB default kept outside the scripts?
- **`…API` procedures** (difference): mapped in EF, not in any `Assets/DB` script.
- **Base controllers** (difference): `Category`/`Color`/`Item`/`Product`/`Size` controllers have no active actions.
