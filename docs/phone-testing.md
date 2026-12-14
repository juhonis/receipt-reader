# Testing on a real Android phone

Use the permanently signed **0.2.0-alpha.19+20** APK and successive GitHub
pre-releases for retained phone data. Follow [releases](releases.md) for artifact
identity, signing and distribution; use [development checks](testing.md) for
emulator/integration harnesses.

Target: OnePlus Nord 2T 5G, OxygenOS 14 / Android 14 (API 34). The universal
APK must include arm64 support and support API 34. USB is optional for release
installation; download the signed APK from GitHub Releases in the phone's browser.

## First installation

1. Record phone model and Android version. A developer build can use USB debugging
   and `flutter devices`; ordinary APK installation does not require debugging.
2. If this package is already installed, record its version/signing origin and
   export an encrypted backup before changing signing or installation methods.
   Stop on a signature mismatch; do not uninstall/clear data to get past it.
3. Download the signed APK from the official repository's release, check the
   expected version/build, and approve installation through Android. Keep source
   installation permission scoped to the browser/file manager used for the APK.
4. Start offline and import the synthetic receipt before relying on the app with
   real data. A successful install alone is not an OCR/recovery test.
5. Create a password-protected backup, keep an independent copy outside app-private
   storage, and retain its password. Do not commit the backup or password.

The permanent signing key must exist before this retained installation. Do not
install emulator debug APKs, integration-test entry points or a differently signed
build over the phone's real dataset. Use the emulator for automated native tests.

## Everyday acceptance checklist

- [ ] First launch and receipt OCR work without internet or model downloads.
- [ ] Import JPEG/PNG through the actual phone picker. Imported originals stay in
  the gallery/files and may follow the phone's own backups.
- [ ] Use **Ota kuva** inside the app. Deny camera permission once,
  retry/allow it, cancel, capture, and try again. Test the rear-camera focus and
  light toggle on the OnePlus; fit the entire receipt in the frame.
- [ ] Lower the phone over a horizontal receipt from different angles. Check
  that the preview, captured text and OCR overlays agree even after holding
  still. Tap near both ends of a receipt, then press the shutter during focus.
  Verify that the guides do not crop the receipt and focus never blocks capture.
- [ ] Cover the lens. Test both retaking and using the photo anyway. Check
  rotation/retry on an unsupported sideways image, then rescan a saved receipt
  and compare or discard it before confirming any product rows.
- [ ] Confirm new captures do not appear in the gallery. Check after save, cancel,
  failed recognition, background/resume and app restart. The camera image exists
  only in memory during review; retain the paper if you may need to re-scan it.
- [ ] Verify branch, date, product rows, quantities, discounts, deposits/returns and
  printed total; confirm automatic draft preparation and any uniquely recommended
  saved branch. Correct problems, approve, save and reopen. Totals alone do not
  prove recognition accuracy. Try a realistic long/crumpled or poorly lit receipt.
- [ ] Check uppercase/Finnish name cleanup against original OCR,
  including foreign accents and package sizes. Verify informational cleanup needs
  no extra approval, and that actual quantity/layout problems remain blocking.
- [ ] Check normal-price/campaign pairs: supported signed explanations need no
  extra confirmation; unsigned or ambiguous explanations stay reviewable. Save
  and reopen, and verify that the reduction was not subtracted a second time.
- [ ] Try a deposit-return receipt and a retail receipt with item codes/footer dates.
  Check standalone return status and any separate date, quantity or payment-total
  problems against the image before saving.
- [ ] Tap quantity, unit price and row total to edit. Compare the live calculation,
  cancel once, apply a correction, and confirm affected validation/problems update.
  Applying edits must leave the receipt unsaved until final approval.
- [ ] Use the keyboard, scrolling, zoom and review controls on the physical screen.
  Check text scaling and dense dashboard layouts, including week/month/year/custom
  periods, branch filters, spending comparisons, category shares and product history.
- [ ] Re-scan a disposable saved receipt. Check that keeping the old one writes
  nothing, replacing it leaves one receipt counted, and keeping both is explicit.
  Compare date/time and totals in the warning; cancellation must preserve the draft.
- [ ] Search receipts by store and item text, including a receipt beyond the first
  page. Combine text with date/amount filters, then clear text. Search products by
  canonical name and an active alias in the catalog and receipt product picker.
- [ ] Correct a saved receipt/category and confirm affected graphs update. Test
  deletion only with a disposable sample; retain the real data you want to keep.
- [ ] Export through the native backup picker and rehearse reviewed recovery with
  disposable data/an isolated test installation, preserving the original dataset.
  Do not overwrite the only live copy to test restore.
- [ ] Follow [manual LAN sync](lan-sync.md) on the real Wi-Fi network: test a
  first import into an empty PC and pairing after backup restore. Exchange changes both
  ways and review conflicts. Check cancellation/retry and the Windows firewall
  prompt for private networks. Keep independent encrypted backups.
- [ ] Repeat cancel/retry, background/resume and app close/reopen. Confirm receipt
  originals remain unchanged and follow the planned privacy/temporary-file audit.

Capture/layout-specific failures are expected alpha feedback, not a claim of
universal Finnish receipt support. Record what was wrong and how it was corrected.

## Next-release upgrade

1. Record the installed version and a few receipt totals/counts, catalog links and
   chart results. Export an encrypted backup and verify the independent copy exists.
2. Download the next alpha APK from the official release. Confirm it uses the same
   signing identity and a greater build number; approve the system upgrade.
3. Open existing receipts, history and graphs; import/save another receipt, then
   close/reopen. Check catalog/categories and the backup export still work.
4. Repeat once offline. Record the exact release/build and device for the result.

The release loop is ready when two successive signed builds pass this upgrade
check. An older APK is not a guaranteed rollback after database migrations; use
[the documented compatible-backup recovery path](releases.md#installation-and-recovery).

## Useful feedback

Record app version/build, phone/Android version, screen/step, expected behavior,
actual behavior and whether it repeats. Screenshots and original receipts may
contain financial, location or loyalty data: keep them private or anonymize them
before posting in a public issue. Never post a backup, signing key or password.

PC and phone changes transfer only through explicit [manual LAN sync](lan-sync.md).
An empty PC can adopt the phone's dataset during pairing without restoring a
backup. Otherwise both devices need the same dataset and distinct writer identities.
Restoring a backup replaces the active dataset rather than merging independent ones.
