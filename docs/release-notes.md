# v0.2.0-alpha.9

Streamlines receipt review after phone feedback. Possible problems now appear one
at a time with clear completed/remaining progress. Ignore non-purchase text, choose
**Selittävä teksti** or another information category, or correct/link a row. The
next unfinished problem appears automatically and scrolls into view.

Comments are optional throughout problem review. Separate source-word checks on
one printed line share one action, and already-accounted overlap text no longer
needs repeated classification. Completed decisions survive unrelated edits;
changing relevant values reopens their approval. Next alone never dismisses a
problem. Final saving still requires valid financial data and explicit approval.

Includes alpha.8's split-price layout improvements, branch recommendations and
explicit product-name/catalog suggestions. Unknown product names still need manual
correction. Original OCR evidence and financial values remain preserved during
name correction; suggestions never create aliases or merge products automatically.

Includes alpha.7's release-mode OCR startup fix. This is Android build **10** with
the same permanent signing certificate. Install over the existing release alpha
to retain receipts and catalog data. Before updating, keep an independent encrypted
backup. Schema and backup format versions are unchanged, but newly supported review
decisions need alpha.9 or newer for opening/restoring; older alpha builds may reject
data containing them. Keep the updated app for recovery.

Includes **Ota kuva** on Android: photograph receipts inside the app without creating
gallery or temporary image files. The picture stays in memory during OCR/review
and is released on save/cancel. Camera access is requested only when capturing;
storage permissions are not added. Development LAN sync now uses INTERNET with
explicit pairing and the reviewed SDK network policy. Keep the paper receipt if you may
need to re-scan it. Existing gallery import remains available.

- Offline JPEG/PNG receipt recognition, reviewed saving/corrections and history.
- Week/month/year/custom spending charts, categories and product price comparisons.
- Password-protected backups and reviewed dataset recovery.

Android: download the universal APK; Android 7/API 24 or newer, including Android 14.
Approve the system installer. USB and developer mode are not required. Future updates
must retain the same signing certificate and use an increasing build number.

Windows: extract the entire x64 ZIP, close any older running copy, then run
`receipt_reader.exe`. OCR models and runtime dependencies are bundled. The Windows
executable is unsigned; this is an alpha evaluation package, not a certified release.

Keep independent encrypted backups. The app stores structured data outside the
program folder; an older executable may not open a migrated database or newer backup.
SQLite schema 10 and inner backups up to 7 require a compatible reader.

Development additions: manual PC/phone LAN sync with QR/manual pairing and
explicit conflict choices. First setup uses the same encrypted backup on both
devices. Real Wi-Fi/phone acceptance remains before the next tag.

Known limits: PDF/multi-image import and in-app update checking are not implemented. Capture one complete receipt at a time.
OCR can miss or misread receipt content: review it even when totals match. Receipt
deletion retains historical data; it is not secure erasure. Real-phone acceptance,
manufacturer backup/transfer behavior and broader receipt layouts remain under test.

This workflow creates a draft pre-release. Publish only after the exact APK/ZIP
has completed the appropriate acceptance checks. Source is MIT; bundled third-party
components retain their own terms and notices.
