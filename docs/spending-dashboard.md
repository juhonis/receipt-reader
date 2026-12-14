# Spending dashboard and home tabs

**Seuranta** is the default home tab and includes the
[full-range Kulutus summary](spending-summary.md). **Kuitit** contains
import/manual entry, receipt history/correction/deletion, catalog management,
and backups. Both tabs work
offline on Android and Windows. Tab switching preserves dashboard filters and
scroll position; returning reloads totals. An unavailable dataset opens recovery
and disables analytics until recovered. The no-storage development harness also
disables analytics.

## Navigation and charts

On phones (under 600 logical pixels), tap the pinned date to select a period
or open the calendar. The filter button opens branch selection. Remove a
branch with the chip below the controls. Pull down to refresh. Larger screens
keep the inline controls and refresh button.

At 1,000 logical pixels or wider with standard text sizing, the net spending
summary and changes sit beside the breakdown. A compact panel shows receipt
days, the largest receipt, the median when available and recorded discounts
already included in spending. The timeline still spans the full
content width. Narrower windows and large text stack the sections vertically.

Select **Viikko**, **Kuukausi**, **Vuosi** or **Oma aikaväli**, and one branch or
all branches. Weeks run Monday–Sunday; months/years use the Helsinki calendar,
independent of the computer's timezone. The default is the current month. Arrows
and the date picker visit earlier periods; **Nykyinen jakso** restores the current
calendar period, or the current month from a custom range. Future periods cannot
be selected. Custom ranges require two valid inclusive `p.k.vvvv` dates; blank,
timestamp, reversed and future bounds are rejected. Cancel keeps the selection;
pressing the date reopens its editor.

**Jakson nettokulutus** shows the signed net, comparison change/previous total,
receipt count and average. Its info button explains exact comparison windows and
coverage and links to both comparison receipt lists. Receipt count opens selected
history. On phones the selected trend follows the summary. **Kulutuksen jakauma**
defaults to stores on phones and products on wider screens. The last choice is
saved in the local workspace's `dashboard-mode` file, outside receipt backups
and sync. Phones show up to four ranked positive groups, with remaining stores
and categories under **Muut** and a separate full product list. Exact figures
follow the active mode. Missing product links open the corresponding receipts,
filtered before pagination; linked products without categories do not qualify.
On wider screens **Kulutuksen kehitys / Tuoteryhmien vertailu**
switches between the timeline with compact category totals and paired category
comparison bars; that choice also survives filter changes. Exact store/product/period
figures and coverage are expandable.

<img src="screenshots/android-dashboard.png" width="320" alt="Android dashboard comparing cumulative December spending with the previous month">

The selected-period timeline has one bucket per day for weeks/months, one per
elapsed month for years, and at most 24 consecutive calendar-day groups for custom
ranges, differing by at most one day. No bucket extends outside the selection;
all buckets reconcile exactly to its total. Positive/negative nets appear
above/below zero. Tooltips, accessibility labels and the exact-period list retain
amounts, dates and counts. The phone overview fits the whole selection. Tap or
drag to select a bucket, then tap its amount to open receipts. In monthly
**Kertymä**, the step line is the sum of recorded receipts so far; a point marks
each observed day. The dashed comparison uses only the previous comparison
window. Each amount opens its own inclusive range from the start of the month.
No amount is shown before the first receipt or past the end of that series.

Timeline bars and exact-period entries open history with that bucket's inclusive
dates and the branch filter. The selected receipt button opens the entire selected
range. History retains pagination, correction and deletion; returning refreshes
the dashboard. An em dash means no stored receipts; an observed zero has a count
and zero amount. Neither establishes complete actual spending. Missing periods
are not interpolated.

## Fair comparisons

Current weeks/months/years include only receipts through today's printed Helsinki
day and show a partial-period notice. Comparison uses equal numbers of days from
the beginnings of the selected and preceding periods, with no extrapolation.
November 1–18 compares with October 1–18. On March 31 after a 28-day February,
comparison is March 1–28 against February 1–28, while the selected total still
includes March 29–31. Completed historical periods compare full calendar intervals
even when month lengths differ.

Year-to-date comparison also matches day counts: January 1–March 1, 2024 compares
with January 1–March 2, 2023. Weeks clip at the supported January 1970 boundary;
unavailable predecessors are omitted. Custom ranges compare with the immediately
preceding equal-length interval. If that whole interval cannot fit after January
1, 1970, comparison is unavailable rather than clipped. Exact windows/totals and
their receipt links remain explicit.

Euro change is current comparison net minus previous comparison net. Percentage
uses a positive previous net, rounded to one decimal, half away from zero. A zero
or negative previous net has no percentage. If either window has no receipts,
comparison is missing rather than treating absence as measured zero.

## Shopping and changes

**Mikä muuttui?** uses the matched comparison windows, not the headline total
when it includes extra days. It shows the largest nonzero named category change,
receipt count changes and changes in rounded average receipt value where available.
It is omitted if either side lacks receipts or none of those metrics changed.

**Ostokäyttäytyminen** counts distinct printed days with receipts, including
returns. Mean gap divides the first-to-last day span by one less than the day
count. Weekday totals are signed and based on the printed date. The largest
receipt opens that day's history; the branch with the most receipts opens its
history. Median uses a histogram of signed totals, averaging the middle pair
with cent rounding; it is omitted beyond 4096 distinct amounts. Day storage
is bounded by the supported calendar, not the number of receipts.

**Alennukset ja palautukset** reports signed item and receipt discounts,
positive deposits, negative deposit returns, net deposits and negative product
lines separately. These are components already in the total, not extra savings
or a measurement of outstanding bottles.

## Share charts on wider screens

Every share denominator is the sum of **positive eligible group nets**, after
netting returns/item discounts within each group. Zero/negative groups do not
form slices; negative eligible nets remain separately visible.

| Mode | Eligible groups and denominator | Separate slices | Opens |
| --- | --- | --- | --- |
| **Tuotteet** (default) | Positive explicitly linked branch/product nets | Five largest, then **Muut** | Exact product/branch history for the selected dates |
| **Toimipisteet** | Positive whole-receipt branch nets | Eight largest, then **Muut** | Branch receipts for the entire selected range |
| **Tuoteryhmät** | Positive product-category and uncategorized nets | Eight largest, then **Muut** | Category receipts for the selected range and branch filter |

Product/category slices exclude deposits, receipt-wide discounts and adjustments;
these remain in the headline receipt total and are detailed in info dialogs.
Unlinked product nets stay separate from the product denominator; category mode
includes uncategorized product amounts. For stores +8 €, +2 € and −1 €, the net
is 9 € but the donut denominator is 10 €, giving 80% and 20%. Returns already
reduce each branch net: this is neither gross purchases nor gross refunds.

**Muut** preserves exact combined amounts and explicit membership. Opening it
always asks which member to open, even for one member; it creates no new identity.
A real category named Muut remains separate from the grouped remainder. Equal
names never merge product or branch identities. Arc and legend buttons offer the
same navigation, including keyboard/accessibility alternatives. Shares round to
one decimal, half away from zero; tiny nonzero shares show `<0,1 %`. Rounded shares
need not total exactly 100%. With no positive nets, an explanation replaces the
pie while signed details remain; no stored data is a separate state.

## Store spending comparisons

**Toimipisteiden tarkat luvut / Toimipisteiden vertailu** follows the selected
range and branch filter. It uses full reviewed receipt totals, including unlinked
products, deposits, discounts, returns and adjustments. Signed horizontal bars
share one zero/scale, extending right for positive and left for negative nets.
All selected branches remain, including observed zero nets. Cards show exact net,
receipt count, average receipt value and negative-final-total receipt counts.
Order is descending net, then name and durable ID.

Branches group by durable ID. Labels/addresses come from the newest selected
receipt day, with receipt ID breaking ties; comparison-only and future receipts
cannot supply labels. Store totals/counts reconcile to selected totals, and
positive plus negative branch nets reconcile to the signed net. Bar, slice and
legend links use the **entire selected range**, not a timeline bucket.

## Product spending rankings

**Tuotteiden tarkat luvut → Mihin tuotteisiin rahaa kuluu?** shows up to ten
products by descending signed net and the exact net remainder for all other linked
products. **Näytä kaikki tuotteet** opens the full list in pages of 30. Pagination
only limits visible rows: totals/order cover the full range. Signed bars share one
scale; zero/refund-only products remain in the full list.

Each entry shows current reviewed catalog name, branch/location, identity suffix,
net, product-row count, distinct receipt count, return-row count and return-row
net. Ties use current name, branch ID and product ID. Net is explicitly linked
row amounts plus attached item discounts, including returns, missing quantities
and negative effective amounts. Negative net alone does not invent a return:
negative original amount or quantity identifies a return. Duplicate rows count
separately, but each receipt counts once per product; products may share receipts.

Spending combines revisions of one product identity without implying quantity or
price equivalence. [Purchase history](purchase-history.md#price-policy) retains
separate unit/revision price groups. Equal names never merge; there is no automatic
cross-store matching, alias acceptance, package conversion or historical linking.
For explicit equivalence and package rules, see [cross-store prices](cross-store-prices.md).

Coverage compares linked rows with all selected product rows. Linked and unlinked
nets, including their item discounts, plus deposits, receipt-wide discounts and
adjustments reconcile exactly to the receipt total. The top-ten remainder covers
linked spending only. Current names affect labels/ties without rewriting receipts.

Products from slices, top ten or full list open **Ostohistoria ja hinnat** with the
exact branch/product and inclusive dashboard dates, starting at page one. History
date controls may deliberately change that scope. Returning reloads rankings.
The full list initially shares the dashboard snapshot; refresh/return reads a fresh
complete snapshot for the list's original dates/branch. Product history also reads
current receipts/metadata. Navigation validates both identities; late metadata
after scope/tab/route changes or disposal is ignored, and load failures cannot
redirect to a different product. Failed refreshes clear stale entries and allow retry.

## Category shares and comparisons

[Product categories](product-categories.md) use current reviewed classifications
for earlier purchases too. Signed category totals and classification coverage
remain available alongside the share chart. Comparison bars use the headline's
exact matched comparison windows, which can differ from the full selection.
The five largest nonzero absolute euro changes appear first; **Kaikki tuoteryhmät**
expands the rest, including unchanged groups.

Comparison needs receipts in both windows. Once both are observed, a category
absent from one has zero net/rows/receipts there. Zero/negative previous category
nets have no percentage; a disappearing positive category can show −100%.
Both windows use current catalog classifications from the same transaction.
Deposits, receipt discounts and adjustments form separate typed comparison groups;
all deltas reconcile to the headline delta. A category row offers current/previous
receipt links with exact comparison dates/branch; a side without receipts for that
category is disabled.

Paired bars share one absolute scale and zero, negative values extend left, and
amount labels reserve equal width so digit counts cannot distort bar lengths.

## Financial rules, consistency and limits

Each current, nondeleted reviewed receipt contributes its signed total once.
Unresolved receipt conflicts and receipts dependent on conflicted catalog records
are excluded until resolution, from totals, charts and drill-down history.
Product links/quantities are unnecessary for receipt totals. Deposits, discounts,
returns, unlinked products and reviewed adjustments are already included; do not
add rows again or allocate receipt-wide amounts to normalized prices.

Totals, rankings, averages, deltas and percentages use `BigInt`. Average net cents
divide by all selected receipts, including zero/negative totals, rounding once to
cents, half away from zero. Empty selections have no average. Only bounded drawing
coordinates use floating point after exact scaling; aggregate amounts can exceed int64.

Immutable civil-day queries drive one verified read transaction for selected
totals, timeline, store/product/category folds and both comparisons. Matching
current receipt IDs stream in keyset batches of 16 through canonical document and
projection checks. No paginated sample, SQLite integer `SUM`, persisted aggregate
or complete in-memory receipt history supplies totals. The scan covers selection
and comparison dates; runtime grows with matching data.

| Bound | Overflow behavior |
| --- | --- |
| At most 31 timeline buckets (24 for custom ranges), one selected and two comparison total folds | Calendar partitioning bounds chart size |
| 128 selected branches/labels | Reject the entire dashboard; narrow branch/date filters. Comparison-only branches do not consume this bound |
| 64 groups per category fold; at most 128 in the comparison union | Reject the entire dashboard with a range/filter prompt; no partial groups |
| 2048 branch/product ranking groups; 128-entry current-product metadata cache | Above 2048, discard/withhold the complete ranking and product pie; coverage and every financial total still consume all rows. Other dashboard results remain available. Cache eviction does not truncate results |

Workspace reads share the saves/backup-activation queue and resolve the active
repository when executed. Refresh, filter changes, history return and app resume
reload data; following the current period follows Helsinki calendar rollover.
Obsolete results cannot replace a new selection. Loading/failure clears stale
monetary output and offers retry. Ranking overflow is the explicit exception to
whole-result refusal above. Analytics are read-only and preserve saved receipt,
event and backup data.

## Verification

Use [test ownership and shared checks](testing.md). Relevant tests:

| Area | Domain/storage | Widgets |
| --- | --- | --- |
| Periods, receipt totals, store folds | [Domain dashboard](../packages/receipt_domain/test/spending_dashboard_test.dart), [storage spending](../packages/receipt_storage/test/spending_test.dart), [storage dashboard](../packages/receipt_storage/test/spending_dashboard_test.dart) | [Dashboard](../test/spending_dashboard_test.dart), [stores](../test/store_spending_test.dart) |
| Shares and navigation | [Product spending](../packages/receipt_domain/test/product_spending_test.dart) | [Compact dashboard](../test/compact_dashboard_test.dart) |
| Rankings/limits/current metadata | [Storage products](../packages/receipt_storage/test/product_spending_test.dart) | [Rankings](../test/product_rankings_test.dart) |
| Categories and matched comparisons | [Domain comparisons](../packages/receipt_domain/test/category_comparison_test.dart), [storage categories](../packages/receipt_storage/test/category_test.dart) | [Comparisons](../test/category_comparison_test.dart) |
| Conflict exclusions and resolution | [Storage conflicts](../packages/receipt_storage/test/conflicts_test.dart) | [Conflict screens](../test/conflicts_page_test.dart) |

Coverage includes signed/zero/missing data, exact large sums, short months/leap
years/1970 bounds, identities, pagination-independent totals, overflow refusal,
correction/deletion/recovery, stale requests/retry and 320px layouts with doubled text.
The [workspace adapter](../test/workspace_store_test.dart) checks actual scoped reports,
queued recovery and app-to-SQLite integration instead of repeated native chart harnesses.
