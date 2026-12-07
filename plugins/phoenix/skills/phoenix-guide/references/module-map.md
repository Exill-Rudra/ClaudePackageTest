# Module map: Phoenix folders → business areas

Plugin-owned. Used by scripts/activity.sh to turn the files a branch touched into business areas.
Built from Phoenix FILE NAMES only (`git ls-tree --name-only`, Staging/V9.0.0.1); no file was opened.
Change it in a reviewed pull request. Areas: pricing, stock, orders, invoices and Sage, customers,
purchasing, couriers/DPD, website/API, users and roles, database scripts, other.

How a path is matched (exact case):
1. **Folders**: the longest prefix below wins. `by file name` sends the path to step 2.
2. **File-name words**: the first word (top to bottom) found in the file's name wins.
3. Nothing matched: other.

## Folders
| prefix | area |
|---|---|
| `PhoenixWin/Views/Orders/` | orders |
| `PhoenixWin/Views/Invoices/` | invoices and Sage |
| `PhoenixWin/Views/Customers/` | customers |
| `PhoenixWin/Views/POrders/` | purchasing |
| `PhoenixWin/Views/Stocks/` | stock |
| `PhoenixWin/Views/Products/` | stock |
| `PhoenixWin/Views/Account/` | users and roles |
| `PhoenixWin/Views/MasterDB/` | database scripts |
| `PhoenixWin/Views/` | by file name |
| `PhoenixWin/Reports/` | by file name |
| `PhoenixWin/DPD/` | couriers/DPD |
| `PhoenixWin/Assets/Payments/` | website/API |
| `Phoenix.SAGEService/` | invoices and Sage |
| `Phoneix.API/` | website/API |
| `PhoenixRepository/Assets/DB/` | database scripts |
| `Phoenix.EFCore.Master/` | database scripts |
| `Phoenix.EFCore/` | by file name |
| `PhoenixRepository/` | by file name |

## File-name words
| word | area |
|---|---|
| `SAGE` | invoices and Sage |
| `Sage` | invoices and Sage |
| `PriceBand` | pricing |
| `Price` | pricing |
| `Discount` | pricing |
| `VAT` | pricing |
| `CurrencyRate` | pricing |
| `PurchaseOrder` | purchasing |
| `POrder` | purchasing |
| `Supplier` | purchasing |
| `GoodsReceived` | purchasing |
| `DPD` | couriers/DPD |
| `Courier` | couriers/DPD |
| `Manifest` | couriers/DPD |
| `Consignment` | couriers/DPD |
| `Dispatch` | couriers/DPD |
| `Invoice` | invoices and Sage |
| `OrderReturn` | orders |
| `BackOrder` | orders |
| `Order` | orders |
| `Packing` | orders |
| `Picking` | orders |
| `Finish` | orders |
| `Customer` | customers |
| `Stock` | stock |
| `Inventory` | stock |
| `GoodsAllocation` | stock |
| `Allocat` | stock |
| `Item` | stock |
| `Product` | stock |
| `Location` | stock |
| `Warehouse` | stock |
| `Size` | stock |
| `Colour` | stock |
| `Color` | stock |
| `Role` | users and roles |
| `User` | users and roles |
| `Auth` | users and roles |
| `Session` | users and roles |
| `Login` | users and roles |
