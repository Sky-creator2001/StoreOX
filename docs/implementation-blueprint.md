# StoreOX implementation status

StoreOX v1 targets Windows and macOS for a single operator and one local store. Its data model carries store identifiers so a later multi-store release can extend the same schema. The app uses Flutter, Drift, SQLite, Riverpod, and GoRouter.

## Implemented

- Local database and initial store setup
- Product catalogue create, edit, search, deactivate, barcode capture, opening stock, and price-change audit history
- POS cart, GST and non-GST totals, cash and UPI tender recording, sale persistence, and receipt printing to the selected installed USB printer
- Shop profile, GST mode, receipt layout, printer choice, paper width, copy count, and printer test
- Sales history with invoice search and direct bill reprints
- Inventory stock-in and stock-out adjustments with stock movement and audit records
- Live overview and 7-day, 30-day, and 12-month reports based on completed local sales
- One-time migration cleanup for legacy demo products; completed sales are retained
- Animated route transitions; screen titles no longer use shared Hero tags

## Remaining planned work

- Manual database backup and restore
- Cloud sync and multi-store operation
- Automated coverage for tax, checkout, inventory, and report calculations
