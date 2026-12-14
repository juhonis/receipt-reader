# Branch-owned products and receipt names

**Kuitit → Tuotteet ja kuittinimet** manages products and exact receipt-name aliases
for a selected branch. Existing receipts are never silently matched or rewritten.
Products retain distinct UUIDs even when their names are identical. Branch ownership
is immutable; catalog deletion and moving products between branches have no API.

On phones, tap the info button in the catalog or product suggestions to read
how receipt names are matched or how suggested purchase totals are calculated.
Wide windows keep branch and catalog controls on the left while the product list
scrolls on the right. Hover over a product name for its package and short ID.
Discovery shows purchase counts and net amounts alongside each receipt name.

## Identity and matching rules

**Hae tuotteita** searches canonical names and active alias names in the selected
branch, both in the catalog and receipt picker. Every space-separated term must
match part of a name/active alias for that product. Matching ignores case, keeps
Finnish diacritics/punctuation literal and runs before pagination. Inactive aliases
do not make products searchable. **Kuittinimet** searches alias text within its
active/inactive view. Changing query/branch resets paging; late results cannot
replace a newer query. Searches never merge identities or select a receipt link.

Aliases reuse `normalizeReceiptNameV1`: trim, collapse whitespace and lowercase.
They preserve accents, punctuation, sizes and variants; matching is not fuzzy.
An alias's UUID, branch and normalized key are fixed. To change spelling, deactivate
that identity and create another key. Target product/active state can change through
a reviewed revision. Changing a mapping affects future suggestions, not old receipts.
An active key is unique within a branch; collisions never replace another mapping.
Concurrent business-key collisions use [explicit conflict review](sync-conflicts.md).

A product has a corrected canonical name, optional
[category](product-categories.md) and [comparison key](cross-store-prices.md).
Optional package metadata is a positive integer quantity, scale 0..6 and known
`piece`/`kg`/`litre` unit, all present or all absent. Package content is distinct
from purchased quantity and never supplies a missing receipt quantity.

## Reviewed catalog editing

Select a product or add one, review its name/category/package/comparison values,
check the catalog review box and save. Receipt-name aliases additionally require an
explicit product selection. Exact active aliases preselect a product on new
manual and OCR receipts. Change or remove the link before saving to override it.
Receipt corrections do not preselect links. Both entry paths offer separate
[spelling/catalog proposals](receipt-review.md#product-name-and-catalog-suggestions);
they never create aliases, merge products or choose a link silently.

## Discover products in history

Select a branch and open **Tuote-ehdotukset**. Unlinked product rows are grouped
by their current reviewed name, using the same exact normalization as aliases.
Frequent names come first, followed by highest net spend. Totals include item
discounts, not deposits or receipt-wide discounts. The eye button hides a group;
**Ohitetut tällä laitteella** lets you restore it. This preference is local to
the device and dataset, not part of sync or backups.

<img src="screenshots/android-discovery.png" width="320" alt="Android product suggestions showing recurring receipt names, counts and spending at Market Keskusta">

Open a name, choose or create a product, then review the individual purchases.
An active alias prefills the selection. Uncheck exceptions before saving. Creating
a product or activating an alias in the catalog also offers a review if exact
unlinked rows exist. Saving a catalog item alone never changes past receipts.

The result screen offers **Kumoa nämä liitokset** until you leave it. This writes
inverse revisions, not a deletion of history. If a receipt changed in the meantime,
the whole undo is refused. Products and aliases remain saved independently.
Choose **Vahvista kuittinimi tuleville kuiteille** to explicitly approve the name
for future receipts. The same action is available on an already linked saved
row under **Tuoteliitos**, including after correcting its name.

The shared editor binds the displayed branch/product revisions and expected head.
An uncertain save freezes its exact command/mutation for retry. Closing reloads the
list because a write may already have committed; stale changes require reloading.
Editing a catalog label/category can regroup reports, but never changes stored
receipt amounts or historical reviewed product references.

## Inline editing

1. In a receipt product row, open **Valitse tuote** for an existing branch.
2. **Lisää tuote** opens the same catalog editor, prefilled from the current row
   name. Existing products also have an edit action. Review category and optional
   package/comparison data, then save.
3. The picker shows **Juuri tallennettu tuote** even if normally on another page.
   Explicitly select it to link the receipt row; creating/editing alone never links.
4. Continue normal receipt review. Cancelling the receipt/picker does not remove a
   separately committed catalog save. Closing an unsaved editor creates nothing.

The picker reloads whenever its editor closes. A changed row name, branch or editable
state invalidates a late picker result; cancelling preserves the previous link.
No alias is created from the prefilled name. A new branch must have its first receipt
saved before its catalog can be used.

Saved linked rows offer **Muokkaa tuotetta ja luokkaa**, using fresh catalog metadata.
This edits the product, not the receipt. Current-category reports regroup older
explicit links; history refreshes when details close and a receipt can leave the
unclassified filter. Use [saved product-link editing](saved-product-links.md) to add,
replace or remove links without financial/image review.

## Receipt links and historical revisions

Links are optional, only on product rows, and must belong to the receipt's branch.
**Jätä ilman tuoteliitosta** explicitly removes a choice. Relevant name/kind/branch
changes clear inapplicable choices. Final approval binds link identities/revisions;
a stale catalog selection cannot save. OCR financial corrections start with fresh
image review and explicit row matching; choose links again.

History shows current catalog labels with a notice when their revision is newer
than the recorded link. Fetch failure does not hide financial history. Catalog
edits never rewrite the saved link. [Purchase history](purchase-history.md) interprets
historical package revisions; categories and comparison membership use their
documented current-label rules.

## Storage-facing APIs

`ProductSnapshot`, `ProductDocument`, `ProductAliasSnapshot` and
`ProductAliasDocument` are immutable values with canonical codecs. Documents bind
expected head (null on creation), reviewed branch revision, review time and app
version; aliases also bind reviewed product revision. Decoding is not local approval.

The repository's `ProductCatalog` extension exposes:

- `saveProduct(document, mutationId: ...)`, `saveAlias(document, mutationId: ...)`.
- `readProduct(id)`, `readAlias(id)` with canonical event/projection validation.
- `products(storeId, query:, limit:, offset:)` and
  `aliases(storeId, query:, activeOnly:, limit:, offset:)`, ordered by name/ID,
  with page sizes 1..200. Nonempty queries scan bounded batches in one transaction.
- `matchAlias(storeId, receiptName)` returns a suggestion and current revisions;
  it never writes a row link or catalog data.

Writes reparse canonical bytes, check immutable ownership/current dependencies and
expected head, then atomically append one full snapshot event, projection, heads,
cursor and retry result. UUID retries return their original result after reopen,
subsequent edits or restore; different content under that UUID fails. Stale,
cross-branch or colliding commands commit nothing. Catalog writes queue with receipt,
backup and sync operations and invalidate prepared restore previews.

Current categories/comparison keys come from verified canonical product documents.
Product payloads 1/2/3 and alias payload 1 preserve earlier bytes. See
[storage compatibility](local-storage-contract.md#compatibility) and
[backup format selection](backup-recovery.md#structured-inner-formats), rather than
inferring the current schema from a feature's introduction version.

## Verification

Follow [test ownership and shared checks](testing.md).
[Catalog UI](../test/catalog_page_test.dart) and [inline editing](../test/inline_catalog_test.dart)
cover explicit selection, independently committed catalog saves, frozen retries,
stale heads, regrouping and enlarged layouts. [Catalog storage](../packages/receipt_storage/test/catalog_test.dart)
checks canonical data, aliases, ownership, unchanged receipt history and recovery.
The [workspace adapter](../test/workspace_store_test.dart) exercises the real queued
catalog/receipt/report boundary with temporary SQLite. These checks do not need a
separate native catalog harness; retained application data is never a fixture.
