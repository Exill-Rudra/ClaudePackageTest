# Folders approved for the product owner's chat Project

Suggest only these folders, by full path. Keep this list identical to the README section
"Folders to sync into the product owner's Project"; change both together in a reviewed pull request.
scripts/sync-from-kit.sh never touches this file.

- PhoenixRepository/BLL
- PhoenixRepository/DAL
- PhoenixRepository/DTO
- PhoenixRepository/Models/Interface
- PhoenixRepository/Models/Implementation
- PhoenixRepository/Common/Tenant
- PhoenixWin/Assets/Codes
- Phoneix.API/Payload
- PhoenixWin/DPD
- PhoenixRepository/Assets/DB
- not: PhoenixRepository/Assets/DB/3.1.DataSeed_MasterDB.sql
- not: PhoenixRepository/Assets/DB/3.2_DataSeed.sql
- PhoenixWin/Views
- not: PhoenixWin/Views/Account
- not: PhoenixWin/Views/MasterDB
- Phoneix.API/Controllers
- not: Phoneix.API/Controllers/AuthController.cs
- not: Phoneix.API/Controllers/PaymentController.cs

A "not:" line keeps that file or folder out even though its folder is approved: it holds, or may hold,
hard-coded secrets, logins or personal data. Config files and every `*.Designer.cs` file are never shared
either. Add nothing else without the kit owner's OK.
