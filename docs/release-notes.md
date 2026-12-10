# v0.2.0-alpha.16

Improves automatic receipt preparation and removes avoidable review steps. This is
Android build **17**, using the existing permanent signing identity.
Keep an independent encrypted backup before upgrading a retained installation.

- Recover supported row alignment on incomplete or previously unsupported photos.
  Android can make bounded in-memory rereads to recover unresolved fields while
  preserving already readable amounts, quantities and source evidence.
- Recognize additional complete receipt-label and unit-notation variants, and
  handle supported signed promotion explanations without another confirmation.
  Unsigned or ambiguous promotions still require review; savings are not deducted
  twice.
- Recognize complete negative deposit returns and preselect standalone status when
  their printed quantity and rate agree. Incompatible edits clear that choice.
- Support retail receipts with item-code/quantity blocks, footer dates and separate
  card-payment totals. Conflicting date readings offer explicit choices. Unreadable
  quantities and differing displayed/payment totals remain separate review work;
  missing values and balancing rows are never invented.

Recorded local validation passes 363 app, 211 parser, 130 domain and 285 storage
tests, with clean analysis. All 26 unchanged private photos were freshly recognized
offline in an optimized Android build and replayed through the shared review UI.
All produce drafts; 24 are ready for final approval without corrections. The other
two require an unsigned-promotion confirmation or retail date/quantity/total
review. All 25 S-market financial/date/quantity/deposit references match; retail
observations are checked separately. Originals and retained app data were preserved.
Save readiness does not promise character-perfect product names or package text.

Recognition engines, dependency pins, SQLite schema **10**, sync protocol **2** and
inner backups up to **7** are unchanged. Retain a compatible app for recovery;
sync does not replace a backup. See the
[sync setup guide](https://github.com/juhonis/receipt-reader/blob/v0.2.0-alpha.16/docs/lan-sync.md).
PDF/multi-image import and in-app update checking remain unavailable.

Test the exact signed APK as an upgrade from alpha.15: check existing data, then
capture/import, compare source values, approve, save and reopen. Phone acceptance
of this candidate remains pending. Difficult Windows photos can still lose digits
or fail layout recognition. Windows executables remain unsigned; extract the
complete x64 ZIP to a fresh folder while the old app is closed.

The release workflow runs its checks and creates a **draft pre-release** with APK
and Windows ZIP assets. Test those artifacts before public publication. Source is
MIT; dependencies retain their own terms and notices.
