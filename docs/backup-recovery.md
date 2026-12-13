# Password-protected backups and recovery

Android and Windows export and accept encrypted `.rrbackup` files. The structured
plaintext core is an internal format, not a user-facing fallback. Backups retain
past corrections and deleted records; they contain no receipt images, full OCR,
source paths, evidence notes, credentials or peer trust. Live, staged and retained
SQLite files rely on private OS storage rather than backup-password encryption.

## Using the app

1. Open **Varmuuskopiointi ja palautus**. For export, enter the password twice and
   choose **Tallenna salattu varmuuskopio**. Passwords require at least 12 Unicode
   characters and at most 1024 UTF-8 bytes; case/spaces matter. There is no password
   reset. Keep the password separately and a completed backup outside this device.
2. Choose a destination with the native picker. Windows exclusively creates a new
   file and never truncates an existing backup; Android creates a separate document.
3. For restore, enter the backup password and choose **Avaa salattu varmuuskopio**.
   Authentication and full history validation precede preview; failure leaves the
   active data unchanged. Review receipt/deletion/event counts, any conflict warning
   and the replacement notice. Check the review box and choose
   **Ota varmuuskopio käyttöön**. This selects a complete dataset, not a merge.
4. Cancelling preview removes its staged candidate. **Palaa edelliseen paikalliseen
   aineistoon** separately confirms switching to the prior local slot. Both slots
   remain retained; switching preserves each slot's writer identity and sequence.

If the receipt database cannot open, startup offers **Palauta varmuuskopiosta**
with normal editing/export disabled. It preserves unreadable original files.
An unreadable/future workspace registry fails closed rather than silently resetting.
Keeping prior slots is not secure erasure; automatic purging/dataset erasure are
separate work. Sync propagates deletions and does not replace an independent backup.

## Encrypted envelope v1

| Bytes | Meaning |
| --- | --- |
| 0..7 | ASCII `RRBACKUP` |
| 8 | Envelope version 1 |
| 9 | Fixed algorithm suite 1 |
| 10..25 | Fresh random 16-byte Argon2id salt |
| 26..37 | Fresh random 12-byte GCM nonce |
| 38..end-17 | AES-256-GCM ciphertext |
| final 16 | Authentication tag |

Suite 1 derives a 32-byte key using Argon2id v19, 19,456 KiB memory, two iterations
and one lane. All 38 header bytes are authenticated additional data. Input files
cannot choose KDF costs. Unknown suites/versions, short and oversized inputs fail
before derivation. Maximum encrypted size is 64 MiB plus 54 bytes.

The pinned `cryptography` 2.9.0 implementation runs derivation/encryption in a worker
isolate and uses secure random salt/nonce. Passwords/keys are not persisted or sent
through native channels. Mutable buffers are cleared where practical; runtime
strings/copies do not guarantee memory zeroization. Authentication failures do not
distinguish wrong passwords from tampering. A valid tag still requires complete
historical validation. The synthetic compatibility fixture was independently
generated with Python `argon2-cffi` and `cryptography`.

The parameters follow the [OWASP Argon2id baseline](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html#argon2id).
See [implementation](../packages/receipt_storage/lib/src/protected_backup.dart).

## Structured inner formats

The reader accepts formats 1–8. Export chooses the highest required format from
**all retained history**, so unlinking, clearing a label or deleting a receipt does
not remove its format requirement. The encrypted outer envelope stays v1.

| Inner format | Retained feature requiring it |
| --- | --- |
| 1 | Receipt/branch history without catalog records |
| 2 | Products or aliases |
| 3 | Receipt snapshots containing reviewed product links |
| 4 | Categorized product-v2 events |
| 5 | Saved product-link review policy 4 |
| 6 | Product-v3 comparison keys |
| 7 | Conflict-capable history: unresolved conflicts or retained resolution events |
| 8 | Saved product-row name corrections (review policy 5), including conflicted or deleted history |

Format 8 retains event version 1 for ordinary history and version 2 with a
conflict count for conflict-capable history. Catalog counts are present for
catalog or conflict-capable history. Restoration verifies each correction against
its exact parent, including the original name, financial data and pinned links.
Earlier histories without corrections retain their exact
older representation. The JSON envelope has `format: receipt_reader_backup`, a
string `format_version`, `content_sha256` and canonical content. It includes:

- Dataset ID, supported event version and counts for events, stores, receipt
  identities/deleted shells, reserved rows and heads; applicable catalog/conflict
  counts are added by later formats.
- Every original canonical event string and SHA-256, with parents/dependencies,
  origin/sequence, mutation grouping, snapshots, reviews and tombstones.
- All selected/maximal entity heads, checked against replay rather than trusted.

Use fixed field order, compact strict UTF-8 without BOM/trailing whitespace and
canonical decimal strings. Unknown/missing fields, noncanonical data, downgraded
version declarations, invalid events, missing ancestry, stream gaps, identity reuse
and incomplete mutations fail. Recomputed checksums cannot bypass domain/history
validation; checksums are corruption checks, not publisher authentication.

Bounds are 64 MiB per inner package, 20,000 events, 1 MiB per canonical event,
128 origins and 200,000 reserved row identities. Oversized exports fail without
truncation. Current schema/payload/protocol support is centralized in
[compatibility](local-storage-contract.md#compatibility).

## Core APIs and restored identity

`ReceiptRepository.exportBackup()` audits and exports canonical bytes from one
consistent read transaction, without allocating sequences or changing identity.
A concurrent writer cannot create a half-mutation export.

`ReceiptRepository.restoreBackup(bytes, stagingParent: privateDirectory)` validates
and rebuilds a unique `receipt-restore-*` directory under the caller's existing
private parent. It transactionally replays into the current schema, audits projections
and manifest/heads, then closes before returning `RestoredReceiptBackup` with its
files, identity and counts. The caller owns successful output until activation or
cleanup. Failure closes/removes only that attempt's guarded directory.

Restore keeps the dataset and original event bytes, candidates, tombstones, row
ownership and retry results. It assigns a writer UUID distinct from all imported
origins and starts its allocator at sequence 1. Cursors are recomputed from complete
history; trust and peer acknowledgements are not imported. Audit order follows
causal dependencies and origin sequences, never clocks or SQL insertion order.

Alias handoffs choose final mappings before materialization; interleaved historical
activations cannot create a false uniqueness failure. Final collisions remain durable
conflicts with matching disabled. Conflicted receipts remain excluded until reviewed;
a fresh writer does not approve their content. Committed old save retries return
their original result without resurrecting deleted receipts.

After restore, remove the old pairing on both devices and
[re-pair explicitly](lan-sync.md). Later peer changes, including events from the old
writer, can be received without extending that old writer or rewinding the peer.
Unrelated populated datasets cannot be merged.

## Atomic activation and retained data

The initial `receipts.sqlite` remains intact. A version-1 `workspace.sqlite` registry
with WAL/FULL selects active/previous slots and generation. Restored slots remain
under unique `receipt-restore-*` directories. An exclusive lease prevents two app
processes from owning the workspace.

Activation audits/opens the candidate, then commits the active/previous selection
in one registry transaction. It never renames, overwrites or deletes receipt files.
After commit the adapter swaps repositories and closes the old connection. A lost
COMMIT response is reconciled against persisted selection; an uncertain state blocks
mutations until restart. Before commit, restart selects the old slot; after commit,
it selects the new one. Startup removes only unregistered staging under the owned
prefix and retains every activated slot. A missing selected file is an error.

Receipt reads/writes, catalog changes, sync and backup operations share the workspace
queue. Activation rechecks the staged digest/fresh writer and rejects stale previews,
including after foreign imports. Android backup/transfer exclusions cover registry,
slots, sidecars and identities.

## Native files and cancellation

Windows `file_selector` uses bounded reads and exclusive creation/flushing. Android
uses `ACTION_CREATE_DOCUMENT`/`ACTION_OPEN_DOCUMENT`, off the activity thread, with
only encrypted bytes crossing the channel, bounded reads, no plaintext cache,
persistent URI grant or broad storage permission. Picker cancellation is normal.
A provider failure/crash may leave an incomplete encrypted file; it cannot pass
import authentication and does not truncate earlier backups.

Processing disables controls/back navigation and clears masked password fields once
started. Late prepared results are discarded if the route closes. Preview cancellation
and rebuild failure remove only the owned staging attempt.

## Verification

Use [test ownership and shared checks](testing.md) and
[migration/recovery](migration-recovery.md).
[Protected-backup tests](../packages/receipt_storage/test/protected_backup_test.dart)
cover independent crypto compatibility, random encryption, bounds and tampering;
[backup replay](../packages/receipt_storage/test/backup_test.dart) covers historical
reconstruction and malformed packages. [Workspace tests](../packages/receipt_storage/test/workspace_test.dart)
cover slot selection, stale previews, rollback and process exits.
[Backup widgets](../test/backup_page_test.dart) and the
[real app adapter](../test/workspace_store_test.dart) cover UI and queued activation.
Selected native [protected recovery](../integration_test/protected_backup_test.dart)
and opt-in [picker](../integration_test/backup_picker_test.dart) tests check platform
boundaries. All use isolated synthetic data. They do not certify physical power-loss
durability, cloud-provider reliability, manufacturer transfer behavior or retained-device
upgrade acceptance.
