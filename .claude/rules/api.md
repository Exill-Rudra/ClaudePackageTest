---
paths:
  - "Phoneix.API/**"
---

# Phoneix.API: Web API

- **The folder name is `Phoneix.API` (sic).** The project is `Phoenix.API.csproj`. Don't rename the folder or "fix" the spelling in paths. [inferred from code: Phoenix.sln › Phoenix.API project entry @ 5b26475]
- It builds in WSL: `dotnet build Phoneix.API/Phoenix.API.csproj`.
- **No pricing code here.** API orders are priced by `OrdersBLL.CreateOrderFromAPI` in `PhoenixRepository`, which the desktop customers screen also calls, so a change there affects both. Tagged details: `.claude/docs/modules/pricing.md`.
- **API-key authentication:** `ApiKeyAuthenticationHandler` is registered as the `ApiKey` scheme. It matches the request's key to a company in the master database and adds that company's tenant code and database as claims. Controllers opt in with `[Authorize(AuthenticationSchemes = "ApiKey")]`, as `PhoenixERPController` does. [inferred from code: Phoneix.API/Services/ApiKeyAuthenticationHandler.cs › HandleAuthenticateAsync @ 5b26475; Phoneix.API/Program.cs › AddAuthentication @ 5b26475]
- **Tenant resolution:** controllers that use company data carry `[ServiceFilter(typeof(TenantFilter))]` at class level. `TenantFilter` works out the company database for the request, gets its connection through `TenantConnectionResolver` and sets up that company's scope. A new controller only needs the class-level attribute. `TenantInitializer.InitializeTenant` does the same outside the filter; `EmailController.SendEmailAsync` uses it. [inferred from code: Phoneix.API/Tenant/TenantFilter.cs › OnActionExecutionAsync @ 5b26475; Phoneix.API/Controllers/EmailController.cs › SendEmailAsync @ 5b26475]
- **Routes are slugified** by `SlugifyParameterTransformer`, registered in `AddControllers`. [inferred from code: Phoneix.API/Program.cs › AddControllers @ 5b26475]
- **Controller shapes:** the item, colour, category, size and product controllers derive from the generic `BaseController<T, TContext>`, which takes an `IRepository<T, TContext>`. `PhoenixERPController` derives from `ControllerBase` and calls the BLL. [inferred from code: Phoneix.API/Controllers/BaseController.cs › BaseController; Phoneix.API/Controllers/ItemController.cs › ItemController @ 5b26475]
- Business logic belongs in `PhoenixRepository/BLL`, not in a controller.
