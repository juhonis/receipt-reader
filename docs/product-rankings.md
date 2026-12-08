# Product spending rankings on the dashboard

Implemented November 24, 2026 for offline Windows and Android use.

## Find products from Seuranta

The primary **Kulutuksen jakauma → Tuotteet** pie shows the five largest positive
linked product nets plus **Muut**; the denominator and excluded negative/unlinked
amounts remain explicit. **Näytä kaikki tuotteet** opens the full signed list.
See the [compact dashboard](spending-dashboard.md) for share and navigation rules.

The expandable **Tuotteiden tarkat luvut → Mihin tuotteisiin rahaa kuluu?** section uses the dashboard's week, month,
year or custom range and selected branch. It shows up to ten products by descending
signed net euros, followed by the exact net remainder for all other linked products.
Choose **Näytä kaikki tuotteet** for the full list in pages of 30. Pagination only
limits visible rows; totals and ranking cover the complete selected range.

Every product shows its current reviewed catalog name, branch/location, a short
identity suffix, net amount, product-row count, distinct receipt count and return-row
count. Return-row net amounts remain explicit. Bars share one scale, with negative
nets extending left of zero. Zero and refund-only products remain in the full list.
Ties use the current name, branch identity and product identity deterministically.

Choose any product to open **Ostohistoria ja hinnat** with its exact branch/product
identity and the displayed dashboard's inclusive dates. This works from both the
top ten and the full list. Product history starts on its first receipt page; its
existing date controls can deliberately expand or change that scope. Returning
reloads the rankings after linking, unlinking, corrections or deletion.

## Money and coverage rules

A product's net equals all its explicitly linked product-row amounts plus attached
item discounts. Returns and rows without quantities contribute, as do negative nets
caused by item discounts. A negative net does not by itself invent a return. Duplicate
rows count separately, while one receipt contributes only once to that product's
receipt count. Different products can legitimately share a receipt.

Amounts from different recorded revisions of the same product identity combine for
spending. This does not infer quantity or price equivalence: the price-history view
retains its existing unit/revision comparison rules. Equal names never merge product
identities or branches. There is no automatic cross-store matching, alias acceptance,
package conversion or new historical linking.

Coverage shows linked product rows against all selected product rows. Linked and
unlinked product nets are separate, including their attached discounts. Deposits,
receipt-wide discounts and adjustments remain separately labelled and unallocated.
These components reconcile exactly to the dashboard's full receipt total; the top-ten
remainder is a subset of linked product spending, not a whole-receipt residual.
Current catalog names affect labels/tie order without rewriting receipt documents.

## Snapshot, limits and navigation

The existing complete dashboard scan supplies rankings, categories and financial
statistics within one verified read transaction. Current product metadata is resolved
in that transaction through a bounded 128-entry cache. The streaming ranking keeps
at most **2048** branch/product groups with counts, BigInt amounts and label metadata;
it never retains a complete receipt collection per group.

Above 2048 groups the complete ranking is withheld and its partial groups discarded.
Coverage and all financial totals continue consuming every selected row. The rest of
the dashboard stays available; narrow the branch/range to recover a complete ranking.
Existing separate branch/category guards retain their prior behavior. No sample or
silently truncated product list is shown. Aggregate arithmetic can exceed SQLite
int64 without overflowing; only scaled bar coordinates use floating point.

The full list initially reuses the dashboard snapshot. Refresh and returning from a
product read a fresh complete snapshot with the list's original inclusive dates and
branch. Product history reads current receipts and fresh product metadata; it is not
an immutable historical view. Opening validates both product and branch identity,
ignores late metadata after scope changes, tab/route changes or disposal, and reports load failures without
navigating to a different product. Failed list refreshes clear stale entries and allow
retry. All workflows use the existing workspace queue with backup activation.

The feature is read-only. Schema 8, receipt/event/review formats, structured backups
and the password-protected envelope are unchanged. No dependencies or SDKs changed.

## Verification

Run the focused widget checks from the repository root:

```powershell
flutter test test/product_rankings_test.dart
```

Run the corresponding domain/parser/storage package suites for financial rules,
persistence and recovery. The [shared checks and test ownership](testing.md)
describe the current suite boundaries and remaining native acceptance workflows.
