---
paths:
  - "PhoenixRepository/Assets/DB/**"
---

# PhoenixRepository/Assets/DB: database scripts

- **Plan mode first.** Scripts here are applied to the company databases. [assumption: confirm with Ketan whether every company, every time]
- **Never edit an existing script in this folder.** Never run any script, and never connect to a database.
- **A schema change:** draft the SQL in your reply for the developer to review. Say which databases it must run on: every company database, the master database, or both. Create a new file here only when the developer asks.
- **Encodings differ. Don't convert or re-save.** `1_DBObjects.sql` is UTF-16 LE with CRLF line endings. The other scripts are plain ASCII. Plain `grep` and `sed` don't work on UTF-16, so search it with `iconv -f UTF-16LE -t UTF-8 PhoenixRepository/Assets/DB/1_DBObjects.sql | grep <pattern>`. [inferred from code: PhoenixRepository/Assets/DB/1_DBObjects.sql › file encoding @ 5b26475]
- **Where things are:** `1_DBObjects.sql` holds the tables, views, triggers, functions and stored procedures. Stock figures are kept by triggers on `dbo.Inventory`; the tagged map is in `.claude/docs/modules/stock.md`. Pricing SQL (`GetSchoolRate`, `GetDiscountRate`, `CalculateOldPricing_*`) is mapped in `.claude/docs/modules/pricing.md`.
- **The data-seed scripts** (`3.1…`, `3.2…`) hold seed data. Don't open them unless the task needs it, and never copy their values into notes or replies.
- If a procedure's result shape changes, the EF Core procedure mapping must be regenerated too (see the efcore rule).

## Recipe: add a column end to end (example: `Customers.Notes`, already present)
1. **Check it isn't there already:** `git grep -n '<Column>' -- 'Phoenix.EFCore/<Entity>.cs' 'PhoenixRepository/DTO/*.cs'`. `Notes` exists on `Customer`, `CustomersDTO` and `GetCustomersResult`. [inferred from code: Phoenix.EFCore/Customer.cs › Notes; PhoenixRepository/DTO/CustomersDTO.cs › Notes @ 5b26475]
2. **SQL, drafted in the reply:** `ALTER TABLE dbo.<Table> ADD <Column> <type> NULL;` plus any list procedure that should return it (`GetCustomers` feeds the customers list). It must run on **every company database** (the master DB only for master tables). Never edit `1_DBObjects.sql`; a new file only when asked. There is no numbered upgrade-script folder at 5b26475, so how an upgrade reaches each company DB: [assumption: confirm with Ketan]
3. **EF model:** the developer regenerates entity, procedure result and `CompiledModel/` together; commit `5b26475ee` "Took dbchanges" is one such update (`Customer.cs`, `Order.cs`, `Innovation2Entities.cs`, `CompiledModel/`). [inferred from code: git show 5b26475ee --stat @ 5b26475]
4. **DTO + mapping:** add the property to the DTO; AutoMapper maps by name in `MapperConfig.cs` (`CreateMap<GetCustomersResult, CustomersDTO>`, `CreateMap<CustomersDTO, Customer>`). [inferred from code: PhoenixRepository/MapperConfig.cs › MapperConfigNew @ 5b26475]
5. **Edit screen:** the developer adds the control in the designer, bound to the screen's binding source; in code wire dirty tracking `<Control>.EditValueChanged += (s, e) => ControlEdited(s, e);`. **Save copies control values onto the entity by hand**: add a line in the screen's save method (`customer.Notes = MemoEditAccountNotes.EditValue.ToString();`) before `_unitOfWork.Customer.AddOrUpdate(customer)` and `_unitOfWork.Complete()`. [inferred from code: frmXtraFormCustomersAddEdit.cs › FrmXtraFormCustomersAddEdit (ctor: MemoEditAccountNotes), SaveCustomer @ 5b26475]
6. **List grid:** a grid column reads the result field by name (`gridView.GetRowCellValue(rowHandle, "ConsignmentNumber")`). Users' saved grid layouts may keep a new column hidden: [assumption: confirm with Ketan] [inferred from code: frmXtraFormOrders.cs › (ConsignmentNumber read) @ 5b26475]
7. **API, only if exposed:** add it to the `…APIResult` procedure and the response class in `PhoenixERPController` (see the api rule).
