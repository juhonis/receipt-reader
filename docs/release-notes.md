# v0.2.0-alpha.12

Makes receipt confirmation easier to read, with product context for deposits and
separate quantity/price details. This is Android build **13**, signed with the
same permanent certificate as earlier alphas. Install over the existing alpha to
retain receipts and products. Keep an independent encrypted backup before upgrading.

- Pantti confirmations show the linked product, a standalone deposit or a missing
  product choice. Changing the link or the linked product's name reopens that
  confirmation; unrelated edits preserve completed checks.
- Quantity, price per kg/piece/litre, row total and calculated total appear on
  separately labelled lines. Mismatches show the calculated total minus the row
  total, making differences easier to spot.
- Summaries update while editing quantities and unit prices or attaching a
  quantity continuation. Calculations preserve exact decimal precision and round
  to cents; they never overwrite the entered row total automatically.
- Quantity and unit-price editors use decimal keyboards. Long product names and
  enlarged text wrap on small screens. Original OCR text and receipt crops remain
  available for comparison. No extra confirmation step is added.

Includes alpha.11's automatic OCR draft preparation, improved row reconstruction
and prefilled deposit links. Deposits remain separate charges, included once in
spending and excluded from product-price comparisons. Final
**Hyväksy ja tallenna** approval is required.

Recognition engines are unchanged. Product-name mistakes remain, and Windows can
still miss digits or fail automatic layout on difficult photos. A matching total
does not prove that all receipt content is correct.

Includes alpha.10's duplicate comparison/replacement, text search, conflict review
and manual pinned-HTTPS PC/phone sync. Existing SQLite schema **10**, sync protocol
**2** and inner backups up to **7** are unchanged in this release. Older readers
that do not support these formats cannot open the database or restore newer
backups. Retain a compatible app for recovery; sync does not replace a backup.
See the [sync setup guide](https://github.com/juhonis/receipt-reader/blob/v0.2.0-alpha.12/docs/lan-sync.md).

Android: use the universal APK; minimum Android 7/API 24. Windows: close the old
app, extract the entire x64 ZIP to a fresh folder and run `receipt_reader.exe`.
Windows executables remain unsigned; OCR models and runtime files are bundled.

The change passed 341 app tests and six native Windows deposit review/save/reopen
checks, including compact layouts and enlarged text. The new layout still needs a
phone retest. Test this exact build: retained-data upgrade, import/capture,
deposit product context, quantity/price readability, editing and save/reopen.
Broader receipt accuracy, physical-device acceptance and real Wi-Fi sync acceptance
remain open. PDF/multi-image import and in-app update checking remain unavailable.
Receipt deletion retains history and is not secure erasure.

The workflow creates a **draft pre-release** for testing before public publication.
Source is MIT; bundled dependencies retain their own terms and notices.
