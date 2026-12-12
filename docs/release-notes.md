# v0.2.0-alpha.17

This update improves camera capture, receipt review and spending analysis on
phones. Android build **18** uses the existing permanent signing identity.
Keep an independent encrypted backup before upgrading a retained installation.

- Capture in portrait with framing guides, tap to focus on supported devices
  and retake photos when the app flags possible quality issues.
- Recover more layouts automatically, including single-item receipts and split
  dates or totals. If manual boundaries are needed, zoom and tap to place them.
- Compare potential duplicates before finishing review. Expand rows to inspect
  details and use the persistent check/save action. The final duplicate check
  still runs when saving.
- Explore spending in Seuranta with pinned controls, an interactive timeline,
  cumulative comparisons and ranked breakdowns. Review shopping habits,
  discounts, deposits and returns. Open Kulutus from Seuranta for the full range.

All 30 private test photos produced drafts during development. Check names,
quantities and totals against the original before saving. Physical phone capture
and upgrades with the exact release artifacts still need verification.

Recognition engines, dependency pins, SQLite schema **10**, sync protocol **2** and
inner backups up to **7** are unchanged. Retain a compatible app for recovery;
sync does not replace a backup. See the
[sync setup guide](https://github.com/juhonis/receipt-reader/blob/v0.2.0-alpha.17/docs/lan-sync.md).
PDF/multi-image import and in-app update checking remain unavailable.

Test the exact signed APK as an upgrade from alpha.16: check existing data, then
capture/import, compare source values, approve, save and reopen. Phone acceptance
of this candidate remains pending. Difficult Windows photos can still lose digits
or fail layout recognition. Windows executables remain unsigned; extract the
complete x64 ZIP to a fresh folder while the old app is closed.

The release workflow runs its checks and creates a **draft pre-release** with APK
and Windows ZIP assets. Test those artifacts before public publication. Source is
MIT; dependencies retain their own terms and notices.
