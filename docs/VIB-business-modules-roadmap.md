# VIB business modules: functional parity roadmap
Date: 2026-12-23. Baseline: signed manager 0.2.113 and employee 0.2.62.

Goal: equivalent useful business workflows, not a pixel-identical copy or proprietary brand/assets. The reference is the public MicroPOS listing (com.mis.mismpos), its documentation and public tutorials. Internal signed-in behavior has not been verified. Preserve VIB data, main inventory, permissions, weighted average costing, and current invoice posting.

## Stage 1 candidate (manager 0.2.114)
- Ten business sections, linking to existing real pages/actions: sales, purchases, inventory, customers, suppliers, cash/accounts, expenses, reports, staff/distribution, settings.
- Existing dashboard summary, approval counters, bottom navigation and chat retained.
- Multiple barcode aliases on catalog edit and manager catalog/invoice product search. Preserve leading zeros and normalize Arabic digits for matching; existing records without aliases still work. Search presents product matches for user selection.
- Regression checks, Flutter widget test and barcode helper tests; signed APK build and signing comparison required before use.
- No data migration or Firebase rules deployment as part of this release. Employee 0.2.62 remains unchanged; employee alias search is a follow-up.

## Remaining workflows to design, implement and verify
1. Sales quotations and conversion into sales invoices without stock or receivable changes before posting; multiple independent saved open draft invoices.
2. Purchasing order lifecycle and conversion into actual purchase invoices (review actual existing reorder order features first).
3. Multiple selling/purchasing units (piece/carton/pack) and conversion quantities, per-unit prices/barcodes; inventory and cost must be based on the canonical unit. Migration and permission review required.
4. Extend multiple barcode handling to employee app; check exact scan collisions across products, labels/printing and import support.
5. Inventory in/out and adjustments with traceable document and running balances; review existing actions before adding duplication.
6. Configurable invoice/receipt templates, barcode-label printing and inventory report formats.
7. Advanced customer/supplier statement and opening balance workflows, payment categories, taxes per item, transfers between funds; audit against existing account features before expanding.
8. Backup destination scheduling, Excel import/export improvements, and other documented optional integrations; confirm actual availability, credential requirements, pricing and desired region.
9. Compare all features and screens by direct test with authorized reference demo and synthetic data; independently test VIB against fixtures. Reference app was not fully accessible internally, so this is not a complete inventory of proprietary functionality.

## Release requirements
Each phase: isolate changes, build signed APK, compare package/certificate/version, run automated tests; test with sample invoices and explicitly review any production accounting or security rule change. Never reset customer data or bypass stock/price authorization.
