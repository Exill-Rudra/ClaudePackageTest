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
