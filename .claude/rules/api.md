---
paths:
  - "Phoneix.API/**"
---

# Phoneix.API: Web API

- **The folder name is `Phoneix.API` (sic).** The project is `Phoenix.API.csproj`. Don't rename the folder or "fix" the spelling in paths. [inferred from code: Phoenix.sln › Phoenix.API project entry @ 5b26475]
- It builds in WSL: `dotnet build Phoneix.API/Phoenix.API.csproj`.
- **No pricing code here.** API orders are priced by `OrdersBLL.CalculateOrderDetailsColumnsAsync` (reached from `CreateOrderFromAPI`), which the desktop customers-screen web import also reaches, so a change there affects both. It is one of the pricing copies listed in `.claude/docs/modules/pricing.md`.
- **API-key authentication:** `ApiKeyAuthenticationHandler` is registered as the `ApiKey` scheme. It matches the request's key to a company in the master database and adds that company's tenant code and database as claims. Controllers opt in with `[Authorize(AuthenticationSchemes = "ApiKey")]`, as `PhoenixERPController` does. [inferred from code: Phoneix.API/Services/ApiKeyAuthenticationHandler.cs › HandleAuthenticateAsync @ 5b26475; Phoneix.API/Program.cs › AddAuthentication @ 5b26475]
- **Tenant resolution:** controllers that use company data carry `[ServiceFilter(typeof(TenantFilter))]` at class level. `TenantFilter` works out the company database for the request, gets its connection through `TenantConnectionResolver` and sets up that company's scope. A new controller only needs the class-level attribute. `TenantInitializer.InitializeTenant` does the same outside the filter; `EmailController.SendEmailAsync` uses it. [inferred from code: Phoneix.API/Tenant/TenantFilter.cs › OnActionExecutionAsync @ 5b26475; Phoneix.API/Controllers/EmailController.cs › SendEmailAsync @ 5b26475]
- **Routes are slugified** by `SlugifyParameterTransformer`, registered in `AddControllers`. [inferred from code: Phoneix.API/Program.cs › AddControllers @ 5b26475]
- **Controller shapes:** the item, colour, category, size and product controllers derive from the generic `BaseController<T, TContext>`, which takes an `IRepository<T, TContext>`. `PhoenixERPController` derives from `ControllerBase` and calls the BLL. [inferred from code: Phoneix.API/Controllers/BaseController.cs › BaseController; Phoneix.API/Controllers/ItemController.cs › ItemController @ 5b26475]
- Business logic belongs in `PhoenixRepository/BLL`, not in a controller.

## Recipe: add an API endpoint (example: `PhoenixERPController.GetPriceBandsAsync`)
1. **Controller:** add the action to `PhoenixERPController`, which already has `[Authorize(AuthenticationSchemes = "ApiKey")]`, `[ApiController]`, `[Route("[controller]")]` and `[ServiceFilter(typeof(TenantFilter))]` at class level. A new controller needs those class attributes; without them it is anonymous and has no company. [inferred from code: Phoneix.API/Controllers/PhoenixERPController.cs › PhoenixERPController @ 5b26475]
2. **Action:** `[HttpGet("[action]")]` (or `HttpPost`) + `[ProducesResponseType(typeof(List<…Response>), StatusCodes.Status200OK)]`; signature `(string filterQuery, int? offset = 0, int? limit = null)` for lists. [inferred from code: PhoenixERPController.cs › GetPriceBandsAsync @ 5b26475]
3. **Body:** call one BLL method (`PriceBandBLL.GetPriceBandsAPIAsync`) and project the DTOs to a response class; no business logic in the controller. [inferred from code: PhoenixERPController.cs › GetPriceBandsAsync @ 5b26475]
4. **BLL/DAL:** an `…APIAsync` pair calling its own `…API` procedure (`PriceBandsDAL.GetPriceBandsAPIAsync` → `GetPriceBandsAPI`), per the bll-dal rule. The `…API` procedures are mapped in the EF model but not defined in any `Assets/DB` script: [assumption: confirm with the team where they are kept] [inferred from code: PhoenixRepository/DAL/PriceBandsDAL.cs › GetPriceBandsAPIAsync @ 5b26475]
5. Build: `dotnet build Phoneix.API/Phoenix.API.csproj`. Endpoint list: `.claude/docs/code-map.md`.
