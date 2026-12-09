# Manual receipt entry and correction

Manual receipts use their own reviewed command and retain source `manual`.
Image-backed receipts use the separate [OCR workflow](ocr-saving.md); they cannot
be relabelled as manual. Storage paths, lifecycle and transaction rules are in the
[local storage contract](local-storage-contract.md).

## New manual receipts

1. Open manual entry and select an existing branch with its stored revision, or
   explicitly create a named branch. Duplicate names remain distinct identities.
2. Enter the printed Finnish date/time and EUR total. Date-only remains date-only;
   invalid or ambiguous Helsinki times and out-of-range values block saving.
3. Enter products, negative discounts, deposits/returns or reviewed adjustments.
   Discounts need receipt-wide scope or a product parent; deposits need an explicit
   standalone/product choice. Adjustments need a reason. Optional quantity/unit/rate
   fields must be complete and match the posted amount; quantity one is never inferred.
4. Check the branch, date, total and every row against the original. Any content or
   relationship edit clears the checks. Removing/reclassifying a product clears
   affected parent choices.
5. Approve the separate final confirmation. The command binds the exact snapshot,
   reviewed rows, branch dependency, expected heads and fresh mutation UUID.
   Cancelling writes nothing. Success opens history only after commit.

Optional product links and [inline catalog editing](product-catalog.md#inline-editing)
require an existing branch. Catalog changes save separately from the receipt.
New receipts also use the [possible-duplicate comparison](receipt-review.md#possible-duplicate-receipts)
before committing a keep-old/new/both choice.

## Manual corrections

From **Kuittihistoria**, open a manual receipt and choose
**Korjaa käsin syötettyä kuittia**. The editor preloads its values, but every review
check starts unchecked. Compare the full receipt again. An unchanged snapshot
cannot create another version; resolving a pending branch to its stored dependency
alone is not a content change.

Retained rows keep durable IDs, original names, quantity scales, rates, links,
discount scopes, deposit parents and adjustment reasons. New rows get fresh IDs;
removed IDs remain reserved. Edited quantities support up to six decimals while
untouched quantities preserve their original scale. Changing branch selects or
creates another branch; it never renames the catalog branch or moves its products.

Final confirmation is checked again against the live values. Saving appends a
new manual-policy-1 revision with the displayed receipt head as parent and preserves
earlier events. Decoding the prior document only preloads data; it is not approval.
The runtime source guard rejects OCR receipts, including in release builds.

A successful correction returns to refreshed history, retains its filters and
restarts pagination. The receipt may move or stop matching those filters.
[Saved product-link editing](saved-product-links.md) changes links without repeating
financial review. Receipt version browsing/revert is not exposed.

## Save failures and retries

An uncertain write locks editing/back navigation and keeps the exact immutable
command, timestamp and row/mutation IDs. Retry sends that command again rather
than creating a duplicate. **Sulje ja tarkista historia** explicitly leaves for
fresh history because the write may already have committed. Pending commands live
only in memory; inspect history after restarting before entering the receipt again.

A definite `staleReceipt` or `staleBranch` rejection cannot overwrite newer data.
Retry is disabled; return to history and review the current receipt/catalog.
Preparation/size failures remain editable and require renewed review. Repository
failures roll back the whole write and local sequence allocation.

## Verification

Follow [testing](testing.md) for test ownership, shared checks and native entry-point
restoration. [Manual saving](../test/manual_save_test.dart) and
[correction](../test/manual_correction_test.dart) widget tests cover no-op edits,
metadata/row identity, source guards, cancelled/uncertain saves, stale heads,
filtered-history refresh and enlarged narrow layouts. The
[workspace adapter](../test/workspace_store_test.dart) exercises real SQLite edits,
scoped reports and recovery; package tests own the full persistence/failure matrix.
The selected native [manual save/reopen](../integration_test/manual_save_test.dart)
workflow checks bundled SQLite on Android/Windows without repeating every correction.
