# Durable sync conflicts and explicit review

Stage 2, November 29, 2026. This implements conflict storage and review on top of
the [bounded sync engine](architecture.md#implemented-storage-only-core-november-29-2026).
It adds no network endpoint, pairing, credentials or phone/PC exchange button.
Release version and tags remain unchanged during development.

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
creation-only in the ordinary write API; this stage does not add store editing.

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
