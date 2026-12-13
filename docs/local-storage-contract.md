# Local storage and repository contract

The Drift/SQLite repository stores reviewed manual and OCR receipts, catalog
revisions, deletions and sync conflicts. The Flutter adapter owns private files
and serializes access with backup activation and LAN exchange. See
[architecture](architecture.md) for shared invariants and
[migration/recovery](migration-recovery.md) for upgrade rehearsals.

## Compatibility

These layers are independently versioned. Feature-introduction versions are not
the current database version.

| Layer | Supported representation |
| --- | --- |
| Receipt database | Schema 11; transactional migration from schemas 1–10 |
| Receipt payload | 1 |
| Product payload | 1 without category/comparison data; 2 with category; 3 with comparison key |
| Alias payload | 1 |
| Review policies | 1 manual; 2 historical detailed OCR; 3 current OCR; 4 saved product-link review; 5 saved product-row name correction |
| Deletion policy | 1 |
| Event envelope | 1 ordinary snapshots/tombstones; 2 resolution events, payload 4 |
| Sync protocol | 2 |
| Structured inner backup | 1–8, selected from all retained history |
| Encrypted backup envelope | 1 |

Version sources are the [database](../packages/receipt_storage/lib/src/database.dart),
[domain codecs](../packages/receipt_domain/lib/src/codec.dart),
[product codec](../packages/receipt_domain/lib/src/catalog.dart),
[backup reader](../packages/receipt_storage/lib/src/backup.dart), and
[sync codecs](../packages/receipt_storage/lib/src/sync.dart).
Older applications may reject new schemas, policies or newly supported decisions
even when outer format numbers are unchanged. Keep compatible recovery software.
Migrations never rewrite old event bytes, identities or performed review assertions.

## Ownership and database lifecycle

One active private dataset belongs to each installation. `ReceiptRepository.open(File)`
opens an explicit caller-selected file; it never chooses Downloads, an imported
image path or a network share. The app resolves its application-support directory:

- Android initially uses `/data/user/0/fi.juhonis.receipt_reader/files/receipts.sqlite`
  (an OS alias may use `/data/data`).
- Windows initially uses `%APPDATA%\fi.juhonis\receipt_reader\receipts.sqlite`.
  The actual path comes from `path_provider` and executable metadata.

A [backup workspace](backup-recovery.md#atomic-activation-and-retained-data) selects
restored slots under the same root. One repository owns each active connection;
queries return futures. An exclusive workspace lease prevents another app process
from opening the workspace. Closing the app releases its connections, including
an asynchronous open that completes after widget disposal.

Connections enable foreign keys, WAL, `synchronous = FULL` and a bounded busy
timeout. Strict tables and repository validation enforce constraints together.
Initialization, corruption and unsupported/future versions fail visibly without
resetting data or selecting a different dataset. Public failures expose sanitized
codes rather than SQL parameters, receipt text or source paths. SQLite FULL and
secondary rollback errors preserve the original actionable failure code.

SQLite files and sidecars rely on OS application storage, not app-level encryption.
Android `allowBackup=false` and backup/transfer exclusions cover roots, files,
databases, preferences, external app files, identities and SQLite sidecars.
Manufacturer enforcement still needs device acceptance. Copying a live database
is not supported recovery; clearing app data can remove all local slots.

## Primitive values and printed dates

- IDs are canonical lowercase UUIDv4 strings. Revisions pair an origin UUID with
  an exact per-origin sequence. Audit timestamps are nonnegative UTC milliseconds
  and never establish event order or choose a conflict winner.
- Posted EUR amounts are signed SQLite 64-bit integer cents. Use `BigInt` for
  intermediate arithmetic and reject values outside storage bounds before writing.
  Do not clamp, use floating-point amounts or rely on overflowing SQL `SUM`.
- Quantities are nullable signed integers with scale 0..6 and an explicit known
  unit (`piece`, `kg`, `litre`). Quantity/rate fields must be all absent or complete,
  with nonzero quantity, nonnegative millionths-of-EUR rate and matching extended
  cents. Missing quantities remain unknown. Round once, halfway away from zero;
  never rewrite a posted amount to match arithmetic.
- Names are trimmed, nonblank and version-normalized. Necessary original row names
  are retained separately from corrected names. Alias normalization v1 trims,
  collapses whitespace and lowercases without folding accents or package variants.
- Store the printed year/month/day and nullable clock fields, precision,
  `Europe/Helsinki` and nullable UTC instant. Date-only receipts have neither clock
  nor UTC. Timed receipts need a unique instant under the bundled timezone rules.
  Invalid dates, DST gaps/folds and unsupported timezone ranges block saving.
  Persist the rules version; upgrading must not reinterpret a historical approval.

Every posted row contributes once, and its signed sum must equal the receipt
total exactly. Product returns and deposit refunds retain their signs. Discounts
are negative with either a product parent or receipt-wide scope. Deposits have
an explicit product parent or standalone status; adjustments require a reason.
Already-net explanations, payment/VAT details and duplicate OCR dispositions are
not additional money rows. Receipt-wide discounts are not allocated to products.

## Projections and immutable history

The [schema source](../packages/receipt_storage/lib/src/schema.drift) defines exact
columns, indexes, foreign keys and triggers; do not infer physical columns from
the conceptual models below.

| Tables | Responsibility |
| --- | --- |
| `dataset_state` | Shared dataset UUID, distinct installation UUID and transactional `next_local_seq` |
| `stores`, `products`, `product_aliases` | Branch-owned catalog projections and reviewed revision references; active alias keys unique within a branch |
| `receipts`, `receipt_items`, `receipt_reviews` | Complete selected receipt, ordered children and canonical review document |
| `change_log` | Original canonical snapshots, tombstones and resolution events with immutable origin/sequence identities |
| `revision_parents`, `event_dependencies`, `entity_heads` | Causal ancestry, reviewed catalog dependencies and all maximal revisions |
| `sync_conflicts` | Derived entity/group keys and reason bits for competing heads, alias collisions and blocked dependencies |
| `row_identities`, `received_cursors` | Reserved historical row ownership and contiguous committed origin prefixes |
| `local_mutations`, `catalog_mutations`, `conflict_mutations` | Immutable command digests and original results for retry deduplication |

`receipt_reviews.canonical_document` contains structured decisions; there is no
separate `receipt_review_decisions` table. Product category/comparison labels are
read from verified product documents rather than separate SQL label columns.
Pairing trust and credentials live outside this database in the protected
[LAN sync vault](lan-sync.md#trust-credentials-and-request-boundaries).

A live receipt has complete financial/review fields and current item children.
Deletion removes those children and retains a minimal `is_deleted = 1` shell.
An unresolved or dependency-blocked receipt also uses that shell representation;
`sync_conflicts` distinguishes it from a deletion. There is no `has_conflict`
column. `read` and `readDeleted` return null for unresolved receipts. All history,
search and analytics queries exclude them, with UI notices of incomplete totals.
See [conflict projections](sync-conflicts.md#projections-and-financial-exclusions).

A receipt is the aggregate: its rows and approvals have no independent events.
Row positions are dense and IDs unique. Composite references enforce receipt,
branch and parent ownership; repository checks enforce parent type and arithmetic.
Products cannot move between branches. Receipt branch changes require fresh
selection and clearing or explicit remapping of product links. Removed row IDs
remain reserved forever and cannot be recycled or reassigned.

## Approval and atomic mutations

A caller-supplied boolean or decoded historical assertion cannot authorize a
write. Source-specific domain builders produce immutable reviewed commands:
[manual](manual-saving.md), [OCR](ocr-saving.md),
[link-only](saved-product-links.md), [deletion](receipt-deletion.md), and
[catalog](product-catalog.md). They bind exact values, row identities/order,
review decisions, branch/catalog revisions, expected heads and a pending mutation
UUID. Relevant edits invalidate approval. OCR uses current live evidence under
policy 3; old policy-2 reviews retain their original detailed assertions.

`ReviewedReceipt.rowName` (policy 5) corrects one existing product row through
`saveManual` or `saveOcr` according to the original source. It binds the single
expected head, predecessor document digest, changed row ID and original OCR row
IDs. The first correction keeps `raw_name` if present or sets it to the previous
name. Later corrections preserve it. Only the displayed name and its derived
normalized value can otherwise change. Links retain their exact historical
revisions, even after catalog edits. Save, integrity replay and sync graph replay
reconstruct the allowed snapshot from its parent and reject any other changes.
Concurrent corrections follow ordinary receipt conflict resolution.

Canonical JSON has explicit field order/nulls, stable enum codes, decimal strings
for integers and deterministic UTF-8 encoding. Golden fixtures pin its bytes and
SHA-256. Receipt document codecs cap content at 2 MiB. Backup export/decoding
additionally caps each canonical event at 1 MiB including its envelope; local writes
do not enforce that backup limit, so a successful save does not guarantee exportability.
A digest detects inconsistency, not a signature or proof of human review.
No image, thumbnail, full OCR, geometry, source path/hash or free-text evidence note
is persisted. Receipt rows and structured review results cannot reconstruct source.

Every repository mutation runs in one transaction:

1. Reparse and validate canonical command bytes, expected heads, current catalog
   dependencies, row ownership, source policy and command digest.
2. Reserve local sequence numbers. Creation of a branch and its first receipt
   forms one two-event mutation group; other mutations preserve their declared groups.
3. Append full immutable events and parent/dependency references; replace affected
   projections/children, update heads, conflict exclusions and contiguous cursors.
4. Store the command digest/original result and commit. Any failure rolls back
   data, sequences, events, cursors and retry metadata together.

Retrying the same UUID and command returns its original result, including after
restart, later edits or restore. Reusing an identity with different content fails.
A stale base cannot overwrite or silently rebase. Concurrent connections see a
stale head or retriable SQLite busy failure. UI success follows commit; an uncertain
write freezes its command for identical retry or an explicit return to history.
Duplicate [replacement](receipt-deletion.md#duplicate-replacement) saves the incoming
receipt and deletes the selected old receipt in one outer transaction.

## Sync, integrity and recovery

The sync engine validates complete mutation groups, causal/catalog dependencies,
dataset/version identities, contiguous prefixes and byte-identical event retries.
Incoming events retain their origins and consume no local sequence numbers.
Acknowledgement follows commit, including durable conflict storage; it does not
imply user resolution. Missing history, identity reuse or malformed batches fail
without acknowledging partial data. See the [sync core](sync-conflicts.md#incremental-sync-core).

Opening/exporting audits SQLite integrity and foreign keys, canonical digests,
origin continuity, ancestry, complete mutation groups, selected heads/projections,
row ownership and retry records. Deterministic replay can rebuild projections
without generating new events or approvals; clocks and insertion order never choose
a winner. Failed DDL migrations preserve old schema and values. Future versions
and corrupt histories are refused rather than repaired by resetting the database.

[Encrypted backup/recovery](backup-recovery.md) rebuilds an isolated candidate,
checks its manifest/history, assigns a fresh writer UUID at sequence 1 and requires
explicit activation. Historical origins, conflicts, tombstones and retry results
survive. Restore discards peer trust and needs re-pairing. Recovery with a peer
exchanges missing events, including later events from the old writer; it never
rewinds that peer. Unrelated populated datasets are not merged. Sync propagates
deletions and is not an independent backup.

Catalog deletion, receipt undo/version browsing, history compaction, whole-dataset
erasure and merging populated datasets remain outside the current workflows.

## Verification

Use [shared and native checks](testing.md). The storage suite covers strict schema
constraints, exact numeric/date edges, stale approvals, causal replay/conflicts,
full/damaged history, concurrent writers, disk-full and injected rollback, stable
canonical bytes, retries, migration and encrypted recovery. The
[migration rehearsal](migration-recovery.md) checks populated released baselines;
physical power-loss and retained-device acceptance require separate observations.
