# v0.2.0-alpha.15

Fixes automatic boundary detection on receipt photos where a local text-slope
estimate alternates between neighbouring profiles. This is Android build **16**,
using the existing permanent signing identity.
Keep an independent encrypted backup before upgrading a retained installation.

- A small, bounded slope oscillation no longer rejects the entire receipt when
  every possible projected position agrees on row membership. Larger oscillations,
  conflicting observations and uncertain row assignments still require review.
- Original OCR words, boxes and amounts remain intact. Totals do not choose the
  layout or supply missing digits. Final **Hyväksy ja tallenna** approval stays explicit.

Includes alpha.14's multipack deposit matching and drifting price-column fixes.
Recognition engines and dependency pins are unchanged. Existing product-name and
package-text OCR errors can still require visual correction.

Local validation passes 353 app tests and 200 parser tests, with clean analysis.
Native Android/Windows checks cover automatic draft preparation, saving and SQL
reopen. Fresh Android Debug and optimized Release recognition pass the independent
financial references for all six private receipt photos: 89 rows, 30 quantities,
dates, totals and deposit links. Four photos need no checks; two retain one genuine
review prompt each and become Save-ready after confirmation without financial
edits. Debug/Release results agree, and earlier OCR output and product names remain
unchanged. Original images and retained application data were preserved.

Retest this exact build on the phone: upgrade from alpha.14 without data loss,
import the creased receipt, compare the automatic boundaries and row values, then
save and reopen. Phone acceptance of this fix remains pending. Difficult Windows
photos can still lose digits or fail layout recognition. Windows executables remain
unsigned; extract the entire x64 ZIP to a fresh folder while the old app is closed.

SQLite schema **10**, sync protocol **2** and inner backups up to **7** are unchanged.
Retain a compatible app for recovery; sync does not replace a backup. See the
[sync setup guide](https://github.com/juhonis/receipt-reader/blob/v0.2.0-alpha.15/docs/lan-sync.md).
PDF/multi-image import and in-app update checking remain unavailable.

The release workflow creates a **draft pre-release** for testing before public
publication. Source is MIT; dependencies retain their own terms and notices.
