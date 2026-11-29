# v0.2.0-alpha.10

Adds manual PC/phone synchronization, duplicate-receipt protection and text search.
This is Android build **11**, signed with the same permanent certificate as the
previous release. Install over the existing alpha to retain receipts and products.
Keep an independent encrypted backup before upgrading.

- Possible duplicates show a comparison: discard the incoming receipt or keep it
  and replace the old receipt atomically.
- Search receipt and product text alongside existing history filters.
- Pair Windows and Android with a private QR/manual code and pinned HTTPS.
  Windows receives while its sync page is open; the phone starts **Synkronoi nyt**
  to exchange changes in both directions. Credentials use OS-protected storage.
- Concurrent edits and edit/delete conflicts retain every version. Review one case
  at a time and choose a version or deletion; comments are optional. Notices show
  receipts omitted from totals until their conflicts are resolved.
- Encrypted backups preserve unresolved conflicts and resolution history.

For first sync, export an encrypted backup from the device whose receipts you
want to use and restore it on the second device through **Varmuuskopiot**. Then
pair them on the same private network. Unrelated datasets are not merged
automatically. Keep the Windows sync page open; allow TCP 45443 on the private
network if Windows asks. Do not forward the port to the internet. See the
[setup guide](https://github.com/juhonis/receipt-reader/blob/v0.2.0-alpha.10/docs/lan-sync.md).

Android now requests INTERNET for this explicit sync feature, alongside CAMERA.
Java SDK HTTPS trust roots and cleartext connections are blocked; the sync client
trusts only the paired PC certificate. Receipt images and raw OCR text are not
sent. There is no cloud service or automatic background sync.

SQLite schema **10**, sync protocol **2** and inner backups up to **7** require a
compatible reader. Older app versions cannot open the migrated database or restore
newer conflict backups. Keep this updated app for recovery. Sync propagates
deletions and does not replace an independent backup.

Includes the earlier one-at-a-time receipt review, optional comments, progress
tracking, memory-only Android camera capture and release-mode OCR startup fix.
Offline OCR, review, history, analytics and encrypted backups remain available.

Android: use the universal APK; minimum Android 7/API 24. Windows: extract the
entire x64 ZIP and run `receipt_reader.exe` with the older copy closed. Windows
executables remain unsigned. OCR models and required runtime files are bundled.

Windows/Android native checks and a Windows-to-emulator HTTPS exchange pass.
Physical phone Wi-Fi, firewall, QR-camera and retained-data upgrade acceptance
remain to be completed with these exact artifacts. PDF/multi-image import and
in-app update checking remain unavailable. OCR can miss content even when totals
match; deletion retains history and is not secure erasure.

The workflow creates a **draft pre-release**. Test its exact APK/ZIP before public
publication. Source is MIT; bundled dependencies retain their own terms/notices.
