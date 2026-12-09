# Cross-store product prices

Compare identical products explicitly grouped by the user. Different pack sizes can share a group when their contents are equivalent.
There is no automatic match based on product names or categories.

## Using the comparison

1. Open **Kuitit → Tuotteet ja kuittinimet**, select a branch and edit a product.
2. Set **Sama tuote · vertailuryhmä** to a descriptive group name. Give the same
   exact group name to the identical product in other branches. Review and save.
   For pack-count purchases, also review the package contents (kg, l or kpl).
3. Open a product's chart icon (**Ostohistoria ja hinnat**) and select
   **Hintavertailu toimipisteittäin**. Its selected date range carries over.

The comparison has a date filter, quantity-weighted average price bars ordered
from lowest to highest, and price trends with store colors. Kg, litres and pieces
remain separate. Select a chart interval or use its previous/next buttons to read
exact prices. It initially selects the latest interval with a comparable purchase.
Open a store bar to choose a member product's purchase history with the same dates.
The group's products and excluded-row counts are expandable; calculation rules
are behind the info button.

Group labels trim/collapse whitespace, are case-sensitive and allow at most 80
Unicode code points. Renaming or clearing a group changes only that product's
membership. It does not rename other products' groups. Membership uses current
reviewed product metadata, including for older explicitly linked purchases;
clearing the field removes that product from comparisons. Group edits require
catalog review and retain the existing retry/stale-save safeguards.

## Price policy

The average is the exact sum of effective purchased cents divided by the exact
sum of normalized purchased quantities. Item discounts follow their parent row.
For example, two 500 g packs at EUR 3 each and one 1 kg pack at EUR 5 contribute
EUR 11 over 2 kg, giving EUR 5.50/kg, rather than averaging pack prices.

- Purchases already recorded in kg or litres use that reviewed quantity directly.
- A purchased pack count is multiplied by package contents from the **exact
  product revision linked on that receipt**. A 500 g pack remains 500 g even if
  the current catalog package is later edited to 1 kg. Kpl package contents
  normalize multipacks to a reviewed per-item price.
- Missing purchased quantities are never filled from package metadata. Pack
  purchases without reviewed package contents are excluded from comparison.
  They remain visible in product history; explicitly reviewing a saved product
  link to a corrected product revision is a separate existing workflow.
- Returns and negative effective prices are excluded. Free purchases are valid.
- Deposits, receipt discounts and adjustments are not allocated to product
  prices. The coverage section retains receipt-discount/adjustment warnings.

Bars use a shared zero-based scale within each unit. Trend points show weighted
prices in at most 24 shared calendar intervals, with exact inclusive dates. Lines
only connect adjacent observed intervals; missing intervals remain empty. Prices
round to four euro decimals only for display. Amount/quantity accumulation,
sorting and conversions use BigInt/rational arithmetic, including up to twelve
quantity decimal places when purchased and package quantities multiply.

These are observed prices from recorded purchases, potentially on different days
at different stores. They do not establish current shop offers or complete price
coverage. Product identities, receipt amounts and original approvals stay separate.

## Storage and compatibility

Product payload v3 adds the comparison key, preserving v1/v2 canonical bytes.
This was introduced in schema 9; current schema/migration support is listed in
[compatibility](local-storage-contract.md#compatibility). Any retained product-v3
event requires at least inner backup 6, including after clearing a group; conflict
history can require 7. The encrypted envelope stays v1. Keep compatible software
on paired devices and for backup recovery.

A single repository transaction reads current membership, verifies original
product revisions and scans every matching current receipt, independent of UI
pagination. Workspace operations share the existing save/restore queue. Catalog
and receipt scans use bounded keyset batches; package revisions use a 128-entry
LRU. A group supports at most 64 products and 64 store/unit series, with 24 trend
buckets each. Overflow rejects the complete result rather than showing partial
comparisons. No new packages, network permissions or SDK upgrades are required.

## Verification

Follow [test ownership and shared checks](testing.md).
[Domain rules](../packages/receipt_domain/test/product_comparison_test.dart),
[storage checks](../packages/receipt_storage/test/product_comparison_test.dart) and
[widgets](../test/product_comparison_test.dart) cover historical packages, exact
conversions, discounts/returns/missing quantities, zero prices, shared buckets with
gaps, bounds, scoped navigation, read-only exports and encrypted recovery.
The [workspace adapter](../test/workspace_store_test.dart) owns the queued app-to-SQLite
boundary; repeated native feature-only harnesses are unnecessary.
