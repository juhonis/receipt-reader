# Reviewed receipt deletion

Manual and OCR receipt detail pages now offer a separate Finnish deletion
confirmation on Android and Windows. The confirmation shows the saved branch,
printed date and total, explains retention, and requires an explicit checkbox
before enabling deletion. Cancel leaves the receipt unchanged. Successful
deletion returns to refreshed history with the same applied filters at offset
zero. Deleted receipts are excluded before filtering, pagination and limits.

Deletion removes the current receipt from normal history. It retains the prior
structured snapshots and an immutable tombstone in the local change log. It is
**not secure erasure**. There is no undo or receipt restoration workflow yet.
The app does not delete imported original images or separately exported files.

## Duplicate replacement

The [new-receipt duplicate comparison](receipt-review.md#possible-duplicate-receipts)
can explicitly keep the incoming receipt and remove one selected old receipt.
`ReceiptRepository.replaceReceipt(incoming, deletion)` wraps the existing reviewed
save and reviewed deletion in one outer SQLite transaction. It requires a new,
distinct receipt ID, no correction heads, separate mutation IDs and a plausible
date/time match with the exact current old document/head. Manual and OCR provenance
remain independent; replacing one with the other never relabels its prior history.

Both mutations must be new together or exact replays together. A separately saved
incoming mutation cannot be repurposed to delete another receipt, and a separately
committed deletion cannot admit an otherwise fresh incoming save. Any validation
or statement failure rolls back both changes, sequence/cursor updates and retry
records. Later retries cannot resurrect either receipt after subsequent deletion.

The app adapters serialize the whole replacement with workspace/backup operations.
Pending retries freeze both commands. Existing tombstone/event formats, schema,
backup versions, catalog entries and original receipt files remain unchanged.
Backups retain both prior history and the one current replacement; spending counts
only live receipts. Native tests verify rollback, reopen, retry, backup restore and
single-counted spending with a real temporary SQLite dataset.

## Reviewed command and causal identity

`ReceiptDeletionChecks` captures the exact displayed document and expected
revision. Confirming produces a privately constructed
`ReviewedReceiptDeletion` with one mutation UUID. The strict canonical version-1
tombstone contains the receipt ID, expected revision, reviewed document SHA-256,
manual/OCR source, deletion policy version, explicit review assertion, UTC audit
time and app version. It contains no receipt names, amounts, pixels, paths or
OCR notes. Decoding historical tombstone bytes cannot authorize a local write.

The repository revalidates the displayed document digest, source and current
head. A stale screen cannot delete a newer revision. One transaction reserves
one sequence, appends a one-event tombstone mutation with the prior receipt head
as parent, removes current item/review children, writes a minimal deleted shell,
selects the tombstone head, advances the cursor and records the retry result.
The shell retains only receipt identity, deletion state, revision and audit
fields. Prior receipt events, row identities and branch catalog entries remain.
A statement failure rolls the entire transaction back.

An uncertain result locks editing and dismissal, offering the identical command
for retry or explicit close to refreshed history. A stale result disables retry
and returns to history for a fresh review. A matching committed mutation returns
its original revision, even after reopening. Reusing its ID with different
content fails. A historical committed save retry can return its original result
but cannot recreate the deleted projection; every new save targeting that receipt
ID fails with `receiptDeleted`. Retired row IDs remain reserved.

`read(id)` returns null for a validated deleted receipt; `readDeleted(id)`
returns the tombstone and selected revision. The startup integrity replay checks
tombstone ancestry, reviewed-document hash/source, audit time, mutation grouping,
minimal shell and empty current children, and rejects later snapshot resurrection.
It supports retained local and foreign histories; [sync conflicts](sync-conflicts.md)
require an explicit choice for concurrent edit/delete heads.

## Compatibility and verification

Deletion was introduced in schema 3. Current migration support is in the
[storage contract](local-storage-contract.md#compatibility); migrations preserve
canonical events, identities and retry results and roll back DDL/version on failure.
Encrypted [backups](backup-recovery.md) retain tombstones and all prior financial
history. Deletion is not secure erasure. Receipt undo and whole-dataset erasure are
not implemented; concurrent edit/delete resolution uses the separate conflict UI.

Follow [test ownership and shared checks](testing.md).
[Widget tests](../test/receipt_deletion_test.dart),
[storage tests](../packages/receipt_storage/test/deletion_test.dart) and
[replacement tests](../packages/receipt_storage/test/replacement_test.dart) cover
cancellation, stale heads, frozen retries, unchanged earlier bytes, reserved rows,
resurrection rejection, rollback, reopen and filtered-history refresh.
The [workspace adapter](../test/workspace_store_test.dart) checks actual deletion
through the app-to-SQLite boundary; the selected native
[duplicate replacement](../integration_test/duplicate_receipt_review_test.dart)
workflow retains end-to-end coverage without a separate deletion harness.
