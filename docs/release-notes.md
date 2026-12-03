# v0.2.0-alpha.11

Improves receipt row reconstruction, deposit handling and automatic preparation
for review. This is Android build **12**, signed with the same permanent
certificate as earlier alphas. Install over the existing alpha to retain receipts
and products. Keep an independent encrypted backup before upgrading.

- Importing or photographing a receipt starts OCR automatically and prepares an
  editable draft when the detected layout is supported. Cancellation and edits
  are protected from late recognition results; manual layout remains available.
- Row reconstruction handles changing local text slopes and deposit denominations
  within item labels, improving product/price associations on folded receipts.
- Deposit rows retain their printed quantities and unit rates. Supported drink
  links are prefilled and remain editable; contradictory edits clear inferred
  links. Multipack purchases and individual container counts remain distinct.
- Deposits remain separate charges, included once in spending and excluded from
  product-price comparisons. Final **Hyväksy ja tallenna** approval is required.

Android original-image checks recovered the confirmed financial fields and
deposit links on the previously failing receipt. Product-name mistakes remain.
Windows can still miss digits and fail automatic layout on difficult photos.
A developer-only preprocessing experiment did not justify changing production
recognition. A matching total does not prove that all receipt content is correct.

Includes alpha.10's duplicate comparison/replacement, text search, conflict review
and manual pinned-HTTPS PC/phone sync. Existing SQLite schema **10**, sync protocol
**2** and inner backups up to **7** are unchanged in this release. Older readers
that do not support these formats cannot open the database or restore newer
backups. Retain a compatible app for recovery; sync does not replace a backup.
See the [sync setup guide](https://github.com/juhonis/receipt-reader/blob/v0.2.0-alpha.11/docs/lan-sync.md).

Android: use the universal APK; minimum Android 7/API 24. Windows: close the old
app, extract the entire x64 ZIP to a fresh folder and run `receipt_reader.exe`.
Windows executables remain unsigned; OCR models and runtime files are bundled.

Test this exact build on the phone: retained-data upgrade, import/capture,
amounts/quantities/deposit links, name corrections, save/reopen and fresh photos.
Broader receipt accuracy, physical-device acceptance and real Wi-Fi sync acceptance
remain open. PDF/multi-image import and in-app update checking remain unavailable.
Receipt deletion retains history and is not secure erasure.

The workflow creates a **draft pre-release** for testing before public publication.
Source is MIT; bundled dependencies retain their own terms and notices.
