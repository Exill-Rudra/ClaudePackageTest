---
paths:
  - "PhoenixRepository/**"
---

# PhoenixRepository: BLL, DAL and DTOs

- It builds in WSL: `dotnet build PhoenixRepository/Phoenix.Repository.csproj`.
- **Pattern:** a BLL class exposes static methods. It calls a DAL class with `internal static` methods (a few DAL classes are public, e.g. `InvoicesDAL`). The DAL calls a stored procedure through `DbContextFactory.Create().GetProcedures()`; scalar SQL functions (`GetDiscountRate`, `GetSchoolRate`) run as a raw `SELECT dbo.<Fn>(…)` (`OrderDetailsDAL.cs › GetDiscountRate`). The BLL maps the result to a DTO with `MapperConfigNew.Mapper` (AutoMapper; maps are declared in `MapperConfig.cs`). New methods follow the same path. [inferred from code: PhoenixRepository/BLL/OrdersBLL.cs › GetOrders @ 5b26475; PhoenixRepository/DAL/OrdersDAL.cs › GetOrders @ 5b26475; PhoenixRepository/MapperConfig.cs › MapperConfigNew @ 5b26475]
- **Entity access:** some BLL methods use `UnitOfWork` (`Implementation/UnitOfWork.cs`) and its repositories. `CreateOrderFromAPI` accepts an optional `IUnitOfWork` and creates its own if none is passed. [inferred from code: PhoenixRepository/BLL/OrdersBLL.cs › CreateOrderFromAPI @ 5b26475]
- **Two kinds of database:** the master database (companies; `BLL/MasterDB`, `UnitOfWorkMasterDB`, project `Phoenix.EFCore.Master`) and one database per company (`Innovation2Entities`, project `Phoenix.EFCore`). Know which one a change touches. [inferred from code: PhoenixRepository/Common/DbContextFactory.cs › Create @ 5b26475; PhoenixRepository/Implementation/MasterDB/UnitOfWorkMasterDB.cs › UnitOfWorkMasterDB @ 5b26475]
- **Pricing copies in the BLL:** `OrdersBLL.CalculateOrderDetailsColumnsAsync` (reached from `CreateOrderFromAPI`), `OrderDetailsBLL` and `OrderReturnDetailsBLL`, with more in the screens. Change one, change all: the list lives only in `.claude/docs/modules/pricing.md`.
- **Statuses:** call `StatusesBLL.GetStatusesAsync("<type>")` and map `Code` to `ID`. Never hard-code a status ID. [inferred from code: PhoenixRepository/BLL/OrdersBLL.cs › CreateOrderFromAPI @ 5b26475]
- **SQL is part of the logic.** If a DAL method calls a procedure, read that procedure in `Assets/DB/1_DBObjects.sql` before you explain or change the result.
- A new or changed procedure needs a database script **and** an EF Core model update. The developer regenerates the model; Claude doesn't (see the db-scripts and efcore rules). If the task doesn't say, say both are needed as the default (script drafted in the reply; EF regeneration by the developer).

## Recipe: add a BLL/DAL method (example: `InvoicesBLL.GetInvoicesAsync`)
1. **DAL** (`DAL/<Module>DAL.cs`, `internal static`): `return await DbContextFactory.Create().GetProcedures().<Proc>Async(filterQuery);`. Older sync wrappers use `Task.Run(() => …).Result`; don't add new ones. [inferred from code: PhoenixRepository/DAL/InvoicesDAL.cs › GetInvoicesAsync, GetInvoices @ 5b26475]
2. **BLL** (`BLL/<Module>BLL.cs`, `public static async Task<IList<…DTO>>`): call the DAL, map with `MapperConfigNew.Mapper.Map<IList<<Proc>Result>, IList<…DTO>>(data.ToList())`; add the `CreateMap` in `MapperConfig.cs` if the pair is new. [inferred from code: PhoenixRepository/BLL/InvoicesBLL.cs › GetInvoicesAsync @ 5b26475]
3. **Entity reads/writes without a procedure:** `new UnitOfWork()` and its repository (`_unitOfWork.PriceBand.SingleOrDefault(…)`); writes end with `_unitOfWork.Complete()`. In a screen, use the form's injected `_unitOfWork`. [inferred from code: PhoenixRepository/BLL/PriceBandBLL.cs › GetPriceBand; frmXtraFormCustomersAddEdit.cs › SaveCustomer @ 5b26475]
4. **Filters:** list procedures take a `filterQuery` SQL fragment built by the caller. Build it from IDs and codes, never from raw user text. [inferred from code: FrmXtraFormInvoices.cs › (filterCriteria) @ 5b26475]
5. **New procedure:** a new script per the db-scripts rule, then the developer regenerates the EF procedures (efcore rule). Map: `.claude/docs/code-map.md`.
