# Receipt history filters

In a wide window, select a receipt on the left to inspect or edit it on the
right. The two panes scroll independently. The first result opens automatically;
filtering or searching resets the selection. Narrow windows and large text use
the separate detail page instead.

![Windows receipt history with December results on the left and the selected receipt’s items, prices and product links on the right](screenshots/windows-history.png)

## Text search

**Hae kuitteja** searches saved branch names and receipt row names, including
unlinked rows. Type part of a name; searches ignore letter case and require every
space-separated word somewhere in the receipt. For example, `market leipä` can
match a branch name and a product row. Finnish letters and punctuation remain
distinct: `ä` does not match `a`, and `%`/`_` are literal characters.

Search combines with branch, date, amount and category filters. It covers the
whole matching history before pagination, preserves the usual date/time order,
and restarts at the first result when changed. The clear icon removes only text;
**Tyhjennä suodattimet** clears all criteria. Refresh and returning from receipt
details keep the active search. Each result can be opened as usual.

Typing waits briefly before querying; the keyboard search action applies at once.
An older pending result cannot replace results for a newer query. Failed searches
offer the normal retry path. Search lasts for this screen and never writes data.

The repository accepts `HistoryFilter(query: '...')`; `withQuery` preserves the
other criteria. Text matching uses Dart Unicode lowercasing over saved branch and
row names, rather than SQLite's ASCII-only default case conversion. Search and
category filtering scan bounded batches in one read transaction and paginate
after matching. `spendingSummary` respects the same query when supplied one.
No schema, canonical document, event or backup format changes are needed.
Large-history performance remains a release check; there is no full-text index.

## Date, branch and amount filters

The Android and Windows history screens filter current resolved manual and OCR
receipts. Deleted, unresolved and dependency-blocked receipts are excluded;
[conflict notices](sync-conflicts.md) explain incomplete totals. Open **Kuittihistoria → Suodata kuitteja**. Select a
stored branch and/or enter date and total-amount bounds, then choose
**Käytä suodattimia**. Unused fields stay blank; **Kaikki toimipisteet** includes
all branches. The applied bounds appear above the results.

- Dates use Finnish `d.m.yyyy` syntax (1970–2099), without a time. Both boundary
  days are included according to the printed Helsinki calendar date. Date-only
  receipts and receipts with known times are included on the same basis;
  no UTC midnight or invented time is used.
- Amounts require two decimals, with comma or dot, for example `-12,50` or
  `12.50`. Bounds include equality and support negative returns, zero and the
  complete SQLite signed 64-bit cent range. No floating-point amounts are used.
- Bounds combine with AND. Branch selection uses the durable branch ID, so
  branches with the same display name stay distinct.
- Invalid dates, times in date fields, out-of-range amounts and inverted ranges
  stay in the dialog for correction. They do not change the applied query.
- Cancel discards draft edits. **Tyhjennä suodattimet** returns to all receipts.
  Applying or clearing filters starts at offset zero; refresh retains the applied
  filters and also starts at zero. Empty filtered results have a separate message.
- **Näytä lisää kuitteja** reads another 30 matching receipts. A failed read keeps
  already loaded matching rows; retry uses the same filter object and offset.
  Applying a different filter clears the prior results before the request, so a
  failed first page cannot show rows from the previous query. Filter-dialog and
  refresh controls are disabled during a read; a new text query may supersede it.
- Filters last for the current history screen only. Closing and reopening history
  starts unfiltered. [Reviewed manual corrections](manual-saving.md#manual-corrections) and
  [fresh-image OCR corrections](ocr-saving.md#ocr-corrections) are available from receipt
  details; completing either refreshes the active filtered result.

## Repository contract

`ReceiptRepository.history(filter: HistoryFilter(...), limit: 30, offset: 0)`
accepts an immutable filter with optional `branchId`, day-precision `fromDate` and
`throughDate`, and exact `minTotalCents`/`maxTotalCents`. Construction validates day
precision, inclusive range order and signed integer bounds before SQL execution.
Existing calls without a filter keep their prior behavior.

Values are bound query parameters. SQL applies branch/date/amount predicates;
text and category matching run before result pagination. History retains
printed-date/time descending order with durable ID ties.
Date-only receipts follow known times on the same day. Each page is read in a
consistent transaction and returned documents are checked against their
canonical data and projections. The existing branch/date index is reused. There
are no writes, new events or changes to canonical
receipt bytes, review provenance, identities or mutation retry records.

After correction, deletion or a saved-link edit, returning to history preserves
filters and restarts pagination. Each page has its own transaction; multiple page
requests are not a frozen snapshot across intervening writes/sync. Refresh to reload
a changed dataset. Large-history performance remains a release check; an amount-only
query has no dedicated amount index.

## Verification

Follow [test ownership and shared checks](testing.md). Focused checks are
[history UI](../test/history_page_test.dart), [text search](../test/text_search_test.dart),
[repository filters](../packages/receipt_storage/test/history_filter_test.dart),
[stored search](../packages/receipt_storage/test/text_search_test.dart) and
[workspace integration](../test/workspace_store_test.dart). They cover combined
bounds, duplicate branch names with distinct IDs, exact signed limits, calendar/DST
boundaries, search/category matching before pagination, read-only event preservation,
retry/failure, stale-query rejection and enlarged narrow screens. Real SQLite checks
run in package/app-adapter tests rather than separate native filter/search harnesses.
