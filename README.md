# StoreOX

StoreOX is an offline-first desktop point-of-sale app for Indian grocery, kirana, and supermarket stores. The v1 app is for one person operating one local store, with a multi-store-ready data model.

## Current features

- Product catalogue with create, edit, search, barcode support, opening stock, and price-change audit history
- Point of sale with USB HID barcode scanner input, cash and UPI payment recording, GST and non-GST checkout, and thermal bill printing
- Shop profile and receipt settings, including 58 mm or 80 mm paper, printer selection, copy count, and a test print
- Sales history with invoice search and receipt reprints
- Inventory balances with audited stock-in and stock-out adjustments
- Overview and sales reports calculated from the local database
- Automatic one-time removal of legacy demo catalogue entries while retaining completed sale records

## Run

Use Flutter stable with desktop support enabled. From this folder, run `flutter pub get`, then `flutter run -d macos` or `flutter run -d windows`.

The SQLite database lives in the operating system application support directory under `StoreOX/storeox.sqlite`. StoreOX is offline-first; manual backup and cloud sync are future work.
