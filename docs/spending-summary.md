# Receipt spending summaries

**Seuranta → Kaikkien aikojen kulutus** opens full-range receipt totals on Android and
Windows. For period charts, comparisons and receipt drill-down, use the
[spending dashboard](spending-dashboard.md). Product price observations have
their own [purchase history](purchase-history.md).

**Toimipiste ja aikaväli** selects a branch and optional first/last day;
**Tyhjennä suodattimet** restores all eligible stored receipts. Refresh reloads
the current dataset after corrections, deletion or backup activation.

## What the amounts mean

Each current, nondeleted reviewed receipt contributes its reconciled `totalCents`
exactly once. Unresolved receipt conflicts and receipts dependent on conflicted
catalog records are excluded until resolution. Product links and purchased
quantities are unnecessary. Totals already include products, deposits, item/receipt
discounts, returns and reviewed adjustments: rows and linked price observations
are never added again.

Signed integer cents accumulate with `BigInt`, including beyond SQLite int64.
Negative receipts reduce the net; zero receipts remain in the count. Negative
receipt counts describe negative **final totals**, not individual returns or gross
refunds. A receipt with return rows can still have a positive final total.

The selected total/count and expandable branch/month breakdowns include counts of
receipts with negative final totals, at least one adjustment, or at least one
unlinked product row. Counts overlap and are neither extra amounts nor exclusions.
Unlinked rows remain fully included. Only stored eligible receipts are known;
totals do not establish complete actual spending. Missing calendar months are
absent, not measured zero. There is no average, interpolation, currency conversion
or product-unit comparison.

## Dates and branch identity

Bounds are inclusive printed Helsinki calendar days in 1970–2099; blank bounds
remain open. A receipt at 23:59:59 on the last day is included, while date-only
receipts gain no invented UTC instant. Month groups follow printed year/month,
newest first; branch selection filters them too.

Branches group by durable ID, so equal names never merge. Labels come from the
newest selected receipt day, with receipt ID breaking same-day ties. These saved
labels may differ from the current catalog. Branches sort by label, then ID.

## Read consistency and bounds

`ReceiptSpending.spendingSummary` streams all matching current receipt IDs in
keyset batches of 16 inside one read transaction, with the same canonical-document,
event and projection integrity checks as receipt detail. There is no history-page
limit, SQLite integer `SUM` or complete in-memory receipt list. The service reuses
`HistoryFilter`, honoring exact receipt-amount bounds, text search and category
filters supplied by callers; this screen exposes branch/day bounds only.

The fold retains totals/labels for at most 128 branches and 1560 months (the
1970–2099 span). Exceeding either bound fails the entire summary; the branch-limit
message asks for a narrower selection. Integrity/database failures also hide all
totals and offer retry. Pending refreshes clear previous totals; partial results
are never shown.

`RepositoryStore` and `WorkspaceStore` expose `SpendingService`. Workspace reads
share the saves/backup-activation queue and resolve the active repository inside
the queued call, so dataset replacement cannot leave reads on the old database.
The summary is read-only, with no stored aggregate or financial-data rewrite.

## Verification

Use [test ownership and shared checks](testing.md). Feature tests:

- [Storage spending](../packages/receipt_storage/test/spending_test.dart) owns signed
  totals/counts, branch/month groups, exact large sums, bounds, complete scans,
  correction/deletion/reopen and projection integrity.
- [Storage conflicts](../packages/receipt_storage/test/conflicts_test.dart) cover
  financial exclusions and explicit resolution.
- [Widgets](../test/spending_test.dart) cover filters, stale-total clearing, retry
  and narrow enlarged-text layouts.
- [Workspace integration](../test/workspace_store_test.dart) exercises scoped reads,
  correction/deletion, queued encrypted recovery and the active app adapter.

The SQLite cases do not require a separate native spending harness or another copy
of routine financial examples at the domain layer.
