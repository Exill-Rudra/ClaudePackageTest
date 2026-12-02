---
paths:
  - "PhoenixRepository/**"
---

# PhoenixRepository: BLL, DAL and DTOs

- It builds in WSL: `dotnet build PhoenixRepository/Phoenix.Repository.csproj`.
- **Pattern:** a BLL class exposes static methods. It calls an `internal` DAL class. The DAL calls a stored procedure through `DbContextFactory.Create().GetProcedures()`. The BLL maps the result to a DTO with `MapperConfigNew.Mapper` (AutoMapper; maps are declared in `MapperConfig.cs`). New methods follow the same path. [inferred from code: PhoenixRepository/BLL/OrdersBLL.cs › GetOrders @ 5b26475; PhoenixRepository/DAL/OrdersDAL.cs › GetOrders @ 5b26475; PhoenixRepository/MapperConfig.cs › MapperConfigNew @ 5b26475]
- **Entity access:** some BLL methods use `UnitOfWork` (`Implementation/UnitOfWork.cs`) and its repositories. `CreateOrderFromAPI` accepts an optional `IUnitOfWork` and creates its own if none is passed. [inferred from code: PhoenixRepository/BLL/OrdersBLL.cs › CreateOrderFromAPI @ 5b26475]
- **Two kinds of database:** the master database (companies; `BLL/MasterDB`, `UnitOfWorkMasterDB`, project `Phoenix.EFCore.Master`) and one database per company (`Innovation2Entities`, project `Phoenix.EFCore`). Know which one a change touches. [inferred from code: PhoenixRepository/Common/DbContextFactory.cs › Create @ 5b26475; PhoenixRepository/Implementation/MasterDB/UnitOfWorkMasterDB.cs › UnitOfWorkMasterDB @ 5b26475]
- **Pricing copies in the BLL:** `OrdersBLL` (via `CreateOrderFromAPI`), `OrderDetailsBLL` and `OrderReturnDetailsBLL`, with more in the screens. Change one, check all; the full tagged list is in `.claude/docs/modules/pricing.md`.
- **Statuses:** call `StatusesBLL.GetStatusesAsync("<type>")` and map `Code` to `ID`. Never hard-code a status ID. [inferred from code: PhoenixRepository/BLL/OrdersBLL.cs › CreateOrderFromAPI @ 5b26475]
- **SQL is part of the logic.** If a DAL method calls a procedure, read that procedure in `Assets/DB/1_DBObjects.sql` before you explain or change the result.
- A new or changed procedure needs a database script **and** an EF Core model update. The developer regenerates the model; Claude doesn't (see the db-scripts and efcore rules). Ask which one the task wants if it doesn't say.
