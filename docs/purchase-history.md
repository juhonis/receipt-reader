# Product purchase history, prices and trends

Open **Tuotteet ja kuittinimet**, select a branch, and use the chart icon beside a
product. Its name opens the catalog editor instead. **Ostohistoria ja hinnat**
shows explicitly linked product rows from current, nondeleted reviewed receipts.
Unresolved receipt conflicts and receipts dependent on conflicted catalog records
are excluded until resolution. Equal names remain separate identities. Exact
confirmed aliases preselect products on new receipts at the same branch. To include
older unlinked purchases, [review and apply historical links](product-catalog.md#discover-products-in-history).

The summary sits above the spending chart on phones and beside it in wide
windows. Expand **Kattavuus ja laskentatapa** for coverage and excluded counts.
Chart info buttons explain
the calculations. Expand the price periods for exact first and last day values
and the full revision identifier, or **Rivin tiedot** for the original row,
discounts, deposits and saved version.

![Windows purchase history for a litre of milk showing spending, the weighted unit price and a 6% increase between the first and last purchase days](screenshots/windows-prices.png)

[Dashboard product rankings](spending-dashboard.md#product-spending-rankings)
open the same view with the exact branch/product identity and inclusive dashboard
dates. Returning refreshes the originating ranking. History's date controls can
deliberately change or clear that local scope.

Details contain up to 30 rows per page, including duplicate product rows on one
receipt. SQLite filters before pagination, ordering by printed Helsinki civil
date/time descending, receipt ID ascending and original row position. Date-only
receipts gain no invented time or UTC instant. Corrections replace observations;
unlinking/deletion removes them. Earlier snapshots remain in immutable storage
and encrypted backups.

## Price policy

- Preserve the saved amount, raw name, purchased quantity, reviewed unit price and
  exact linked product revision beside the interpretation.
- Effective product cents are the row amount plus explicitly attached item
  discounts. Do not record an already-net discount again as a financial line.
- Show attached deposits separately, excluding them from product prices.
  Standalone deposits remain on the receipt without product attribution.
- Never allocate receipt-wide discounts or adjustments to products. Warn on
  affected observations/groups: these prices precede those amounts. Open the
  receipt for the complete checkout context.
- Normalization requires a positive reviewed purchased quantity; package metadata
  cannot supply it. Missing-quantity rows remain visible without price points.
- Returns (negative row amount or quantity) and negative effective amounts do not
  enter purchase-price comparisons. A zero effective amount is a valid free purchase.
- Kilograms, litres and pieces form separate groups for the same explicitly linked
  product. No package conversion or cross-branch matching is inferred. Piece
  prices also separate by the product revision saved with the link, even after a
  name-only edit; later package edits cannot change an earlier comparison basis.

Unit prices are exact rational cents per purchased unit, compared by `BigInt`
cross multiplication. Display rounds EUR/unit to four decimals, half away from
zero. The saved reviewed rate remains separate: dividing a rounded line amount
by quantity can differ from it. Only scaled chart coordinates use floating point.
[Cross-store prices](cross-store-prices.md) have separate explicit same-product
groups and historical reviewed package-size rules.

## Date ranges and summary

**Valitse aikaväli** accepts inclusive Finnish calendar days in 1970–2099, with
either bound blank. Times, invalid dates and reversed ranges are rejected. Cancel
keeps the selection; **Tyhjennä suodattimet** restores all dates. A range change
resets pagination and scrolls to the summary.

Summary and charts cover **every matching row across all pages**. Exclusion
classification checks returns first, then missing quantity, then negative effective
price; all other rows are comparable. These counts partition total rows exactly,
so a return without quantity counts once. Receipt-discount and adjustment warning
counts are separate and may overlap. Raw and effective product subtotals include
returns where labelled; effective subtotals include item discounts. Neither includes
deposits, unallocated receipt-wide amounts or unlinked rows. For whole receipts,
use [receipt spending](spending-summary.md).

No-data and no-comparable-data states differ. A single comparable observation keeps
its price and explains why change cannot yet be assessed. **Avaa kuitti** opens the
saved receipt for detail, correction or deletion. Returning reloads summary and
details; refresh, retry and range changes clear obsolete results while loading.

## Weighted prices and day comparisons

Each compatible group shows its count, exact minimum/maximum and quantity-weighted
average: sum of effective product cents divided by sum of purchased quantity.
One unit at EUR 1 and three at EUR 3 give EUR 2.50/unit. Fixed quantity scales
combine exactly before division; excluded price observations never contribute.

First and latest comparable **purchase days** each combine all comparable rows on
that day with the same weighting. Arrival order, duplicate rows, receipt IDs and
absent times cannot choose a different endpoint. Percentage change uses these
exact daily prices and requires two distinct days. A truly zero first-day price
has no percentage; a positive baseline followed by a free day gives −100%.
A positive price rounded to zero for display remains a valid baseline. Percentages
round to tenths, half away from zero, without reusing displayed rounded prices.
This compares purchase prices, not period spending, inflation or forecasts.

The price chart partitions the calendar range into at most 24 consecutive intervals
whose lengths differ by at most one day. Each observed interval has a min/max bar
and a circular quantity-weighted average marker. Empty intervals remain empty,
without interpolation. Explicit bounds set the axis extent; open bounds use the
earliest/latest matching row, including excluded price observations. Expand
**Jaksojen tarkat hinnat ja havaintomäärät** for interval dates, displayed prices,
weighted averages and counts.

## Product spending over time

**Tuotteen ostomenot ajan mittaan** shows signed effective product subtotals for
the same range, including linked rows with returns, missing quantities and negative
effective amounts. Attached item discounts contribute; deposits and unallocated
receipt-wide discounts/adjustments do not. Buckets reconcile exactly to the
effective product subtotal, rather than whole-receipt spending.

The chart uses at most 24 consecutive calendar-day intervals, not necessarily
weeks or months. Positive bars rise above zero and negative bars fall below it.
**Jaksojen ostomenot ja ostorivit** lists actual bounds, signed amounts, row counts
and return-row counts. An observed zero subtotal differs from no purchases.

Opening a populated interval applies its inclusive dates to this product history,
resets pagination and scrolls to the summary. Totals, price groups, comparisons
and receipts reload together. Empty intervals cannot open; clearing the filter
restores all dates. Charts and text wrap at 320px with doubled text size.

## Consistency and resource bounds

Summary, both charts and one detail page share one verified read transaction and
the same branch/product/date predicates. Matching receipt IDs stream in keyset
batches of 16 through canonical receipt integrity checks. No history-page sample
or complete in-memory receipt list supplies totals. Every page/refresh recomputes
its own consistent snapshot. Workspace calls share the saves/backup-activation
queue and resolve the active database when executed.

The accumulator retains at most 64 unit/revision groups, 24 price buckets and two
endpoint-day aggregates per group, plus 24 overall spending buckets, exact counts
and `BigInt` subtotals/quantities. More than 64 groups fails the complete operation
with `purchaseGroupLimit`: narrow the range; no partial summary is shown. Aggregate
amounts/quantities can exceed int64. Runtime grows with matching history. These
views are read-only and do not rewrite receipts or backup data.

## Verification

Use [test ownership and shared checks](testing.md). Feature coverage:

- Domain: [price policy](../packages/receipt_domain/test/purchase_test.dart),
  [summary](../packages/receipt_domain/test/purchase_summary_test.dart) and
  [trends](../packages/receipt_domain/test/product_trends_test.dart) retain exact
  arithmetic, grouping/exclusions, day ties, zero baselines and boundary checks.
- Storage: [purchases](../packages/receipt_storage/test/purchases_test.dart),
  [summary](../packages/receipt_storage/test/purchase_summary_test.dart) and
  [conflicts](../packages/receipt_storage/test/conflicts_test.dart) own full scans,
  pagination, limits, correction/unlinking/deletion, recovery and conflict exclusions.
- Widgets: [history](../test/purchase_history_test.dart) and
  [trends](../test/product_trends_test.dart) cover filters, charts, drill-down,
  retry/loading and narrow enlarged-text layouts.
- [Workspace integration](../test/workspace_store_test.dart) checks the real queued
  app-to-SQLite report boundary. No separate native history/trend harness is needed.
