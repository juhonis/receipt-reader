# v0.2.0-alpha.13

Reduces repetitive receipt-review work and adds direct editing of displayed row
values. Targets Android build **14** with the existing permanent signing identity.
Keep an independent encrypted backup before upgrading a retained installation.

- Receipt item names use consistent uppercase formatting. Supported complete
  Finnish words and receipt labels receive bounded diacritic corrections; original
  OCR text remains available. Foreign accents, uncertain names and package digits
  stay editable, and catalog identities are preserved.
- Safe decimal-spacing recovery, recognized total-label variants and successful
  skew correction are informational. Missing values, quantity mismatches,
  competing totals and genuine layout/row ambiguity still require review.
- A supported leading loyalty notice no longer generates duplicate header and
  product-name checks. Adjacent normal-price/campaign explanations share one
  product-specific confirmation when their geometry and exact arithmetic agree
  with the posted net charge. The discount is never subtracted again.
- Review cards fit short receipt crops, keep zoom available and put duplicate raw
  text behind an expandable control. Quantity, unit price and row total open a
  focused editor with a live calculated amount and difference. Applying changes
  does not approve the check or save the receipt; cancellation preserves values
  and approvals, while relevant edits reopen affected checks.

Final **Hyv?ksy ja tallenna** approval remains explicit. A matching total or an
empty review queue does not prove that every product name/package string is correct.
Recognition engines are unchanged, and difficult Windows photos can still lose
digits or fail automatic layout.

Includes prior alpha features: automatic draft preparation, deposit context and
links, duplicate comparison/replacement, text search, conflict review and manual
pinned-HTTPS PC/phone sync. SQLite schema **10**, sync protocol **2** and inner
backups up to **7** are unchanged. Retain a compatible app for recovery; sync does
not replace a backup. See the [sync setup guide](https://github.com/juhonis/receipt-reader/blob/v0.2.0-alpha.13/docs/lan-sync.md).

Android: use the universal APK; minimum Android 7/API 24. Windows: close the old
app, extract the entire x64 ZIP to a fresh folder and run `receipt_reader.exe`.
Windows executables remain unsigned; OCR models and runtime files are bundled.

Local validation passes 349 app tests, all shared-package checks, and native
Windows/Android review, SQL reopen, backup recovery and synthetic OCR checks.
Fresh Android photo queues require 1 / 1 / 0 checks, with financial fields matching
independent references in Debug and optimized Release recognition. These checks
preserve the remaining product-name and Windows photo-recognition limitations.

Phone retesting remains required for keyboard/scrolling, enlarged text, name
corrections, promotion context, import/capture, save/reopen and a retained-data
upgrade from alpha.12. Broader physical-device and real Wi-Fi sync acceptance
remain open. PDF/multi-image import and in-app update checking remain unavailable.
Receipt deletion retains history and is not secure erasure.

The release workflow creates a **draft pre-release** for testing before public
publication. Source is MIT; dependencies retain their own terms and notices.
