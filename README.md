# StoreOX

StoreOX is an offline-first desktop point-of-sale (POS) app for Indian grocery, kirana and supermarket stores. It runs on **Windows** and **macOS**, keeps all data in a local SQLite database, and prints bills on thermal receipt printers and barcode stickers on TVS label printers.

Version 1 is built for one operator running one store. The data model already carries store identifiers so that multi-store operation can be added later without reshaping the schema.

## Features

### Point of sale
- Billing with a USB barcode scanner (keyboard-style HID scanners), or by searching products by name, SKU or barcode.
- Products sold by the piece, by pack, or loose by weight or volume (kg, litre), including fractional quantities such as 1.5 kg.
- GST and non-GST stores. GST can be inclusive or exclusive of the selling price, and is split into CGST and SGST.
- Cash payments with change calculation, and UPI payments with an optional reference number.
- Each checkout is saved in a single database transaction: sale, line items, stock movement, payment, invoice number and audit entry.

### Bills (receipts)
- Thermal bill printing on 58 mm or 80 mm paper, with a configurable number of copies.
- Shop name, logo, GSTIN, invoice number, date and time, items, totals, payment details and a custom footer.
- Each item shows its quantity, amount, MRP and selling price (SP). When MRP is higher than SP, the item's discount (MRP − SP × quantity) is shown on the right of the same line.
- The bill discount, the total of all item discounts, appears above the TOTAL, with its label next to the amount.
- Header alignment, and showing or hiding the logo, GSTIN, date, payment and "Powered by" line, are all set in Settings.

### Products and inventory
- Product catalogue with name, SKU, barcode, unit, pack size, selling price, MRP and GST rate.
- Opening stock when a product is created, then audited stock-in and stock-out adjustments from Inventory.
- Price changes and product edits are recorded in an audit log.
- Products can be deactivated, reactivated or deleted. A product that already has sales or stock history is removed from the active catalogue instead of being deleted, so old bills and reports stay intact.
- **Export** the catalogue to a JSON file and **Import** it into another StoreOX, so a second till does not have to be set up by hand. Import adds only the products the shop does not have yet: a row whose SKU, barcode, or name and pack size already match is listed and left alone, so importing the same file twice changes nothing. Stock in the file becomes the opening balance of the products being added, and never overwrites a quantity already counted. This is not a backup — it carries products only, and adds to the catalogue instead of replacing it.

### Barcode labels
- Barcode Generator screen: pick products and label counts, preview, and print.
- **Print barcode label** button on each product in the product list. It opens the Barcode Generator with that product selected and ready to print.
- Each sticker shows the product name, a Code 128 barcode and the barcode number. A barcode is created automatically for products that don't have one.
- Sticker width and height, 1 or 2 stickers across, the gap between columns, and horizontal and vertical print offsets are all set in Settings.
- On Windows, labels are sent to the printer as TSPL commands, so the printer draws the barcode itself with no driver page setup. On macOS they print as a PDF.

### Sales, reports and backups
- Sales history with invoice search and bill reprints.
- Overview dashboard plus 7-day, 30-day and 12-month reports, including top products, calculated from completed local sales.
- Export and import a full backup of the database as a JSON file.
- Archive bills for a date range to a file (and import them back), or export a single bill and delete it.

### Activation
- StoreOX is activated with a product key: `STOX-ABCDE-FGHJK-LMNPQ-RSTUV`. A new installation asks for it before the till, the catalogue or the reports can be opened.
- The key is bound to the computer it is activated on, so copying the installed folder, the database or the activation record to another PC does not carry the licence with it.
- A replaced disk or other single hardware change does not lock the shop out: StoreOX re-binds the licence as long as the machine is still recognisable.
- The activation screen and **Settings → Licence** show a short code for the computer, to quote when asking Aventech for a key.
- See [docs/ACTIVATION.md](docs/ACTIVATION.md) for how keys are issued, where the licence is kept, and the support steps.

## Supported hardware

| Device | Notes |
|---|---|
| Thermal receipt printer | Any USB printer installed in the operating system. 58 mm or 80 mm paper. |
| Label printer | TVS LP 46 Lite / LP 46 Dlite (203 dpi, TSPL). Other TSPL label printers should also work. |
| Barcode scanner | USB scanners that act as a keyboard (HID). |

## Getting started

### Requirements
- Flutter stable with desktop support (developed with Flutter 3.50, Dart 3.14).
- Windows 10/11 with the Visual Studio C++ desktop workload, or macOS with Xcode.

### Run

```sh
flutter pub get
flutter run -d windows   # or: flutter run -d macos
```

### Release build

```sh
flutter build windows    # output: build/windows/x64/runner/Release/
flutter build macos      # output: build/macos/Build/Products/Release/
```

### First-time setup
1. Enter your product key on the activation screen. Call Aventech on 8360717294 if you do not have one.
2. Sign in. On first launch StoreOX creates a local store automatically.
3. Open **Settings** and set the shop name, GSTIN and GST mode, invoice prefix and receipt options.
4. Choose the receipt printer and paper width (58 or 80 mm), then use **Test print**.
5. Choose the label printer and set the sticker size, the number across and the gap. Use **Print test label**, and adjust the print offsets if the print is not centred on the sticker.
6. Add products under **Products**, then start billing from **Point of sale**.

## Where data is stored

StoreOX is fully offline. The SQLite database is kept in the operating system's application support folder:

| OS | Path |
|---|---|
| Windows | `%APPDATA%\Aventech\StoreOX\StoreOX\storeox.sqlite` |
| macOS | `~/Library/Containers/in.aventech.storeox/Data/Library/Application Support/in.aventech.storeox/StoreOX/storeox.sqlite` (sandboxed app) |

Use **Sales → Export backup** regularly, and keep the backup file somewhere other than the shop PC.

The activation record is kept outside the database, in two places, so that a backup file never carries a licence to another computer. See [docs/ACTIVATION.md](docs/ACTIVATION.md).

## Project structure

```
lib/
  main.dart                     App entry point (Riverpod ProviderScope)
  app/                          App shell, routing (go_router), theme, shared widgets
  core/
    database/                   Drift schema, migrations, store bootstrap, backup
    licensing/                  Product keys, machine binding, activation record
    printing/                   Receipt (PDF), barcode labels (PDF / TSPL), Windows raw printing
  features/
    activation/                 Product key screen
    analytics/                  Report and overview calculations
    auth/                       Sign-in
    barcode/                    Barcode Generator screen
    dashboard/                  Overview screen
    inventory/                  Stock balances and adjustments
    pos/                        Cart, checkout and GST calculation
    products/                   Product catalogue, editor, import and export
    reports/                    Reports screen
    sales/                      Sales history, reprints, backups, bill archives
    settings/                   Shop profile, receipt and label settings
tool/generate_license_keys.dart   Issues product keys (never shipped)
docs/ACTIVATION.md                Activation, key issuing and support steps
docs/implementation-blueprint.md  Implementation status and planned work
```

### Tech stack
- **Flutter** for the desktop UI on Windows and macOS.
- **Riverpod** for state management, and **go_router** for navigation.
- **Drift + SQLite** for the local database (schema version 4, with migrations).
- **pdf / printing** for bills and the label preview, and **barcode** for Code 128 encoding.
- **dart:ffi** with `winspool.drv` for raw TSPL to label printers, and with `advapi32`/`kernel32` for the machine identifiers and the activation record on Windows.
- **crypto** for the HMAC-SHA256 digests that stand in for product keys and machine identifiers.

### Design notes
- All money is stored as whole **paise** and GST rates as **basis points**, so amounts are never rounded through floating point.
- Bills store a snapshot of the product names, prices and shop details at the time of sale, so later edits don't change old bills.
- After changing `lib/core/database/tables.dart`, regenerate the Drift code:
  ```sh
  dart run build_runner build --delete-conflicting-outputs
  ```

## Development

```sh
flutter analyze
flutter test
```

## Known limitations and planned work
- Sign-in uses a single built-in account. Staff accounts, roles and permissions exist in the schema but are not wired to the UI yet.
- Automated tests are minimal. Tax, checkout, inventory and report calculations still need test coverage.
- The label printer's built-in fonts only support English characters, so non-English product names are left off printed labels.
- Inter-state GST (IGST) and rounding the bill total to the nearest rupee are not implemented.
- Activation is checked entirely on the computer itself. That stops an installed copy being passed to another shop, but with no activation server StoreOX cannot tell that one key has been used on several computers, and it cannot stop someone who patches the compiled binary.
- Cloud sync and multi-store operation are planned for a later version.

## Credits

StoreOX is developed by Aventech. Roboto font © Google, under the Apache License 2.0 (`assets/fonts/Roboto-LICENSE.txt`).
