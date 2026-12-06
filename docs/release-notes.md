# v0.2.0-alpha.14

Improves automatic receipt recognition for multipack deposits and curved receipt
photos. This is Android build **15**, using the existing permanent signing identity.
Keep an independent encrypted backup before upgrading a retained installation.

- A readable multipack count can link a deposit even when OCR drops the volume
  unit from the product name. Matching still requires an adjacent beverage/container
  and consistent deposit counts/rates. The missing unit is not guessed or inserted,
  and the pack count does not replace the independently entered product quantity.
- Price-column detection follows locally aligned amounts along a gently drifting
  column. Earlier product rows and deposits remain intact when their printed prices
  shift sideways relative to the receipt total. No amounts are inferred from sums.
- Conflicting columns, uncertain geometry, missing digits and inconsistent
  quantities remain reviewable. Final **Hyväksy ja tallenna** approval stays explicit.

Includes alpha.13's uppercase receipt names, bounded Finnish character repair,
informational OCR cleanup, combined promotion explanations and focused editing.
Original OCR text remains available; product-name/package errors can still require
visual correction. Recognition engines and dependency pins are unchanged.

Local validation passes 352 app tests and 195 parser tests, with clean analysis.
Native Android/Windows checks cover deposit selection, saving and SQL reopen.
Fresh Android Debug and optimized Release recognition match the independently
checked financial fields in two annotated receipt photos; the shared review UI
reaches Save without edits or pending findings. The earlier four receipt cases retain their
checked amounts, quantities and deposit links. Original images and retained
application data were preserved during testing.

Retest this exact build on the phone: upgrade from alpha.13 without data loss,
import multipack and curved-receipt photos, verify the deposit links and row values,
then save and reopen. Phone acceptance of these fixes remains pending. Difficult Windows
photos can still lose digits or fail layout recognition. Windows executables remain
unsigned; extract the entire x64 ZIP to a fresh folder while the old app is closed.

SQLite schema **10**, sync protocol **2** and inner backups up to **7** are unchanged.
Retain a compatible app for recovery; sync does not replace a backup. See the
[sync setup guide](https://github.com/juhonis/receipt-reader/blob/v0.2.0-alpha.14/docs/lan-sync.md).
PDF/multi-image import and in-app update checking remain unavailable.

The release workflow creates a **draft pre-release** for testing before public
publication. Source is MIT; dependencies retain their own terms and notices.
