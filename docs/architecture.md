# Architecture and invariants

One native Flutter app serves Android and Windows with a Finnish UI and EUR
receipts. Camera/import, offline OCR, review, storage, catalog and analytics work
locally. Manual pinned-HTTPS PC/phone sync and durable conflict review are
implemented; an empty PC can adopt the phone dataset during authenticated pairing.
[The roadmap](plan.md) tracks remaining acceptance and product work.

## Components and source boundaries

| Component | Responsibility |
| --- | --- |
| `lib/` and platform adapters | UI, bounded image ownership, native OCR/camera/pickers, workspace lifecycle and manual LAN transport |
| `receipt_parser` | Pure Dart OCR geometry, draft parsing, exact financial/date rules and live evidence validation |
| `receipt_domain` | Durable values, canonical codecs and source-specific reviewed commands; no SQLite/native integration |
| `receipt_storage` | Drift schema, atomic immutable events/projections, catalog, queries, migrations, backup replay and sync conflicts |

The [storage contract](local-storage-contract.md) owns persistence representations,
current format versions, approval boundaries, transactions and integrity rules.
Exact columns/constraints live in the committed schema source. Peer trust is stored
separately in an OS-protected sync vault, not in receipt database/export columns.

## Financial and identity rules

- Posted money is signed integer cents; intermediate arithmetic uses `BigInt`.
  Quantities/rates use explicit fixed-point values and units. Do not invent quantity
  one, use binary floating-point money or overwrite a posted amount with a calculated
  quantity/rate result.
- Product, discount, deposit and reviewed adjustment rows contribute exactly once.
  Their sum equals the printed total with no unexplained tolerance. Already-net
  campaign explanations, payment methods, cash/change and VAT are not extra charges.
- Printed local date/time and precision are preserved. Date-only has no invented
  clock/UTC; timed saves require an unambiguous Helsinki instant. Audit clocks are
  context, never revision order or conflict arbitration.
- Products/aliases belong to a branch. Equal names do not merge identities. Unknown
  rows stay unlinked until an explicit choice; conservative spelling proposals do
  not select identities or create aliases.
- Product prices exclude deposits and include only linked item discounts. Receipt-wide
  discounts are not silently allocated. Unit comparisons require compatible evidence.
  Current category/comparison labels may regroup earlier links without rewriting money
  or the receipt's historically reviewed product revision.

## OCR, parsing and review

```text
Android in-memory capture OR Android/Windows image import
  -> bundled offline OCR adapter with original word geometry
  -> shared geometry/section parsing and automatic layout proposal
  -> editable fields, quantities, relationships and independent validation
  -> focused review of actual uncertainty + explicit final approval
  -> atomic SQLite save and immutable events
  -> release route-owned image resources
```

[Image import](image-import.md) owns byte/pixel limits and platform behavior.
Android Camera2 capture transfers bounded JPEG bytes by process-only token, without
image files, MediaStore, external camera app or URI grants. Decoded pixels remain
for review and are disposed on exit. Imported originals are read-only; reopening a
saved receipt cannot recover its source image.

[Parser documentation](parser-foundations.md) defines normalized OCR geometry,
section/row proposals, diagnostics, supported date syntax and limitations.
Engine reading order and reconciliation never decide financial row associations or
invent missing digits. Independent totals/date/branch/row states replace statistical
confidence claims. Safe cleanup diagnostics do not create duplicate approvals;
actual missing source, ambiguous geometry and arithmetic problems remain actionable.

[Receipt review](receipt-review.md) describes the quick/guided workflow.
[Manual](manual-saving.md) and [OCR](ocr-saving.md) commands have separate approval
policies. A matching total is not an accuracy guarantee or authority to save.
Relevant edits invalidate prepared approvals; every saved assertion is bound to the
exact reviewed content and expected head.

## Secure bidirectional local sync

Windows explicitly enables reception; Android initiates push/pull. Both can edit.
Pinned HTTPS, short-lived out-of-band QR/manual pairing, protected credentials and
revocation are described in [LAN sync](lan-sync.md). There is no discovery, cloud
receipt service or background exchange. Software update checking is a separate,
[deferred feature](releases.md).

The [incremental core](sync-conflicts.md#incremental-sync-core) exchanges bounded
immutable events and contiguous origin-prefix cursors. Incoming events retain their
identity and generate no echo mutations. Acknowledgement follows atomic commit,
including conflict projections. Ancestry advances descendants; concurrent heads
require explicit review rather than wall-clock wins or row merges.

The [conflict contract](sync-conflicts.md) specifies choices, graph replay, retries,
alias-key collisions and analytic exclusions. Unresolved/dependency-blocked receipts
are omitted from history/totals with notices; neither candidate is counted.
Recovery preserves historical streams/conflicts and assigns a fresh writer. A peer
can supply later old-origin events without being rewound. Unrelated datasets are
never silently merged. Network bootstrap, compaction and more-than-two-device
acceptance remain outside current scope.

## Privacy, retention and verification

Production receipt storage/exports contain structured fields and review results,
not images, full OCR, geometry, source paths or free-text evidence notes. Logs and
public errors must omit receipt content and credentials. Imported originals,
external provider caches/screenshots and separately exported backups are outside
app-owned image cleanup. Memory disposal is not forensic erasure.

Live SQLite relies on OS protection. Android cloud-backup/transfer exclusions are
configured; manufacturer behavior requires acceptance. [Encrypted backups](backup-recovery.md)
retain corrected/deleted history and are separate from sync. Whole-dataset erasure
and its replica/export limits need an explicit future workflow.

[Testing](testing.md) owns shared checks and native data protection. Commit only
invented or explicitly anonymized fixtures; keep private images/captures/references
ignored. Assert financial fields, quantities, evidence and warnings independently
of totals. Native-engine, optimized Android, camera/picker, migration/recovery and
exact-artifact phone/clean-PC acceptance test different boundaries; one does not
substitute for the others.
