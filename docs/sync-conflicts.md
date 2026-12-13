# Durable sync conflicts and explicit review

The repository stores concurrent candidates and exposes explicit review. The
[LAN transport](lan-sync.md) wraps the incremental engine in pinned HTTPS and
manual pairing. Current format support is in the
[storage contract](local-storage-contract.md#compatibility).

## Incremental sync core

`ReceiptSync` exposes `syncState()`,
`exportSyncBatch(peerState, maxEvents:, maxBytes:)` and `applySyncBatch(batch)`.
`SyncState`/`SyncBatch` have bounded codecs. Their internal plaintext checksums
detect corruption; the LAN layer supplies authentication and encryption.

Both replicas share a dataset and have distinct writer UUIDs. An empty PC can
adopt the phone dataset during authenticated pairing. Reviewed encrypted backup
restore remains an alternative. Unrelated populated datasets cannot be merged.

Per-origin committed cursors include a SHA-256 digest of the complete prefix.
Export validates known prefixes; receive rejects gaps, missing causal/catalog
dependencies, differing bytes under a reused identity and extension of its own
writer stream. Incoming events keep their original IDs and consume no local
sequence, so forwarding produces no echo writes.

Apply commits complete batches, projections/conflicts, row ownership, retry records
and cursors together. Identical replay is read-only. Malformed/truncated history
and transaction failure acknowledge nothing. Compatible descendants advance by
ancestry; concurrent candidates commit durably before user resolution.
For example, a rename based on the last synchronized product revision supersedes
that revision even if the editing device's clock is behind. Two independent
renames of the same revision require review, regardless of clock or arrival order.

Mutation groups are indivisible. Duplicate replacement has separate creation and
deletion mutation IDs, so export also fences an unacknowledged receipt creation
with its immediately following same-origin deletion. This conservatively groups
unrelated adjacent create/delete operations too. Dependency-ordered prefixes expand
over these boundaries. A cap below the next complete unit returns `syncBatchLimit`,
not an empty unfinished page.

Alias handoffs choose final mappings before projection, preventing false uniqueness
failures from interleaved historical activations. Export groups unknown competing
alias identities for one branch/key; actual collisions disable matching until an
atomic group choice. Foreign imports invalidate prepared restore previews using
retained event count as well as local identity/sequence.

Protocol batches are bounded to 128 events/4 MiB, state to 64 KiB and origins to 128.
Retained history checks share the 20,000-event/64-MiB backup bounds. Backup handling
also caps individual canonical events at 1 MiB; see its separate
[export limits](backup-recovery.md#structured-inner-formats). Prefix calculation
and verification scan bounded retained history; large-history
performance remains an acceptance check. App operations share the workspace queue;
every exchange binds the active dataset/writer and fails on activation changes.

## Receipt and catalog choices

Valid concurrent edits commit together with all immutable candidate events,
maximal entity heads, conflict projections and contiguous acknowledgement cursors.
Receiving a conflicting event does not mean approving its financial content.
Malformed history, missing dependencies and failed transactions still roll back.
An exact packet replay performs no writes.

Home, history and the spending dashboard show pending case and omitted-receipt
counts. **Ratkaise ristiriidat** presents one case at a time, with all current
candidate versions. Choose **Säilytä tämä versio**, confirm an existing deletion,
or explicitly delete a conflicted receipt. Comments and new category assignments
are not required. Product cases precede dependent alias/receipt cases.

The choice is a separate immutable approval referencing existing reviewed
history. It does not relabel OCR as manual, rewrite original receipt approval
bytes, invent evidence review or silently merge rows. A new deletion has its own
explicit deletion approval. Audit clocks never choose winners. Stores remain
creation-only in the ordinary write API; ordinary branch editing is not exposed.

Local confirmation binds the complete displayed head set. A changed head set
requires refreshed candidates and a new choice. Uncertain save results freeze
one command and retry its identical UUID/payload; back and further choices are
blocked during the write. Later retries return the original result even after
subsequent edits. Concurrent resolutions become competing heads again.

## Projections and financial exclusions

`change_log` preserves every original candidate. `entity_heads` contains every
maximal revision. Derived `sync_conflicts` stores entity/group identity and reason
bits: competing revisions (1), active alias-key collision (2), blocked dependency
(4). Projection integrity is checked against the complete causal graph.

An unresolved or dependency-blocked receipt is a nonfinancial shell: no current
items/review, null financial fields, and `is_deleted = 1`. The conflict record
distinguishes this shell from a real deletion. `read` and `readDeleted` both return
null until resolution; history, search, spending, categories, purchases and price
trends exclude it. Notices make incomplete totals explicit. Keeping a candidate
restores exactly its reviewed children; deleting keeps the historical versions.

Conflicted products/stores block linked receipts and matching. Product/alias/
branch lists omit blocked records. Catalog cache fields remain deterministic for
referential integrity and never imply approval. Alias-key conflicts alone disable
matching without suppressing unrelated, already-reviewed receipt amounts.

An alias business-key choice is an indivisible mutation: choose one active
mapping, deactivate the other identities and preserve all their history. Competing
revision and business-key conflicts can coexist. Parent heads are capped at 32;
alias group mutations are capped at 32 entities. Exceeding a supported bound fails
explicitly without discarding candidates.

## Compatibility and recovery

- SQLite schema **10** adds conflict projections and immutable `conflict_mutations`.
  Schemas 1–9 migrate transactionally without changing canonical history/identity.
- Sync protocol **2** requires compatible readers; protocol 1 is refused.
- Resolution events use event envelope **2**, payload **4**, and parents containing
  every reviewed competing head. Selected content is derived from a referenced
  historical candidate. Ordinary snapshots/tombstones keep their original bytes.
- Inner backup **7** preserves unresolved/resolved graphs, all maximal heads,
  conflict counts and retry identity. Ordinary histories retain format 1–6.
  The authenticated encrypted outer format remains **1**.

Restore audits the entire graph in isolated staging, rebuilds exclusions, warns
about unresolved records and assigns a fresh device identity. It preserves the
dataset and historical origins. Old readers refuse new schema/backup versions;
keep compatible software and an independent encrypted backup.

## Verification

Storage tests cover edit/edit and delete/edit, retained OCR review bytes, explicit
deletion, stale choices, exact retries, subsequent edits, concurrent resolutions,
product dependency exclusions, alias business-key groups, graph corruption and
backup-7 recovery. Migration tests cover schemas 1–9 and transactional DDL failure.
Widget tests cover narrow-screen review, one-action choices, retry freezing,
stale refresh, write dismissal blocking, deletion confirmation and notices.
Native tests use guarded temporary directories on Windows and Android; they must
never open the normal application's retained database.
