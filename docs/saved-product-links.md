# Product links on saved receipts

Available offline on Windows and Android for saved manual and OCR receipts.

## Edit one row

Open the pencil beside a product. **Nimi kuitilla** changes that row only,
without a photo. **Tallenna rivin nimi** preserves the original name, product
link and financial details. The receipt stays open for the next correction.
Deposits and discounts appear with their parent but retain their own amounts
and original row numbers. Full correction and deletion are in **Kuitin toiminnot**.

Choose **Tuoteliitos** instead to select, create or unlink a product. Review
and save that link separately. Editing a shared product's name or category
affects all its linked purchases, not the printed receipt names. Catalog saves
are independent of receipt saves. No alias is inferred from a corrected name.

## Edit multiple links

Open a saved receipt from history or a dashboard category, then choose
**Muokkaa kuitin tuoteliitoksia**. Each product row shows its original receipt name,
amount and current product/category. Choose a product explicitly, replace an
existing link or remove it through the picker. Catalog creation and category
editing are available in that same picker.

Choose **Hyväksy tuoteliitokset ja tallenna** once to approve the changed links.
There is no receipt-image import or financial checklist for this operation.
Saving is disabled until a link changes. Selecting the original product revision
again is a no-op. Cancelling the draft leaves the receipt unchanged. Products
created or edited in the picker remain independently saved to the catalog, as the
screen and picker explain.

The date, branch, original/reviewed row names, order, durable row identities,
quantities, unit prices, signed amounts, discounts, deposits, adjustments and total
cannot be changed here. For financial corrections use the existing receipt
correction action; full OCR corrections still require fresh image/evidence review.
For multiple receipts, use [Tuote-ehdotukset](product-catalog.md#discover-products-in-history).
The preview includes only unlinked product rows for one exact name and branch.
Local batch linking and undo each commit in a single transaction using one
reviewed link revision per affected receipt. Sync and recovery replay those
revisions through the existing receipt history. A concurrent edit can result
in a conflict on an individual receipt; the batch is not one network event.

History and dashboard reports reload on return. A newly categorized link can move
a receipt out of the unclassified history filter. Its item discounts follow the
product; total spending remains unchanged. Current product categories regroup
earlier linked purchases according to [product categories](product-categories.md).

## Approval and storage

Review policy **4** records only changed product-row identities, the exact prior
receipt document's SHA-256, the expected receipt revision, original manual/OCR
provenance, review time/app version and retained OCR source-row identities. It
does not assert another review of the receipt's financial fields or invent OCR
evidence. Prior approval documents and canonical events remain unchanged in
history; the current document gains a new explicitly approved link revision.

The live command derives its snapshot directly from the saved document and an
immutable selection map. Decoding historical review data cannot authorize a
write. Transaction validation and full history/backup replay check that only
product references changed, that the recorded changed rows match exactly, and
that the predecessor hash, provenance and OCR identities agree. Branch ownership,
product dependencies and receipt heads remain checked.

Newly selected references must use the current reviewed catalog revision.
Untouched references retain their original reviewed revisions even if a product
has since changed category/name. Thus linking a second row does not silently
refresh existing links. Explicitly selecting a newer revision is itself a link
change. Uncertain saves freeze the exact command/mutation for retry; a successful
retry does not create another event. Stale/deleted receipts and stale selections
require returning to history and reopening.

## Compatibility and recovery

Policy 4 was introduced in schema 8; it is supported by the
[current schema](local-storage-contract.md#compatibility). Migration preserves
original canonical documents, events, identities and retry results.

Any retained policy-4 revision requires at least structured backup 5, including
after unlinking or receipt deletion. Later features can require format 6 or 7;
[backup selection](backup-recovery.md#structured-inner-formats) considers all history.
Row name corrections use policy 5 (schema 11) and require structured backup 8.
Update both devices before syncing those revisions. Concurrent changes to the
same receipt require conflict review rather than choosing by device time.
The reader supports 1–8 and rebuilds the current schema, validating predecessor
digests and unchanged financial fields. The encrypted outer envelope stays v1.

## Verification

Follow [test ownership and shared checks](testing.md).
[Widgets](../test/receipt_product_links_test.dart) and
[storage](../packages/receipt_storage/test/product_link_review_test.dart) cover explicit
link/replacement/removal, no-op/cancel, separately retained catalog saves, stale/deleted/
cross-branch rejection, exact retries, historical revisions and forged predecessor
backups. [Workspace integration](../test/workspace_store_test.dart) checks actual
app-adapter reads/writes and recovery with temporary SQLite. Native migration and
protected recovery use the selected entry points in [testing](testing.md), rather
than a separate harness for every link workflow.
