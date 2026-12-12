# Windows OCR clean-machine test

Use an x64 Windows PC without Flutter, Python or Tesseract installed. Test the
complete development ZIP or tagged alpha candidate; neither is a signed installer.
Do not install OCR tools to make a failing test pass.

## Transfer and identify the artifact

Copy the ZIP and its matching sidecars together using USB or another transfer
method. The packager writes sidecars **outside** the ZIP:

| Build | Files to transfer |
| --- | --- |
| Development | `receipt-reader-windows-x64-dev.zip` and `windows-ocr-evidence.json` from `build/distribution/` |
| Tagged alpha | The versioned `.zip`, its `.zip.sha256` and matching `.json` from `build/distribution/releases/` or the same GitHub release |

For alpha.17/build 18, the ZIP is
`receipt-reader-0.2.0-alpha.17-build18-windows-x64.zip`; the evidence is
`receipt-reader-0.2.0-alpha.17-build18-windows-x64.json`, and the checksum is
`receipt-reader-0.2.0-alpha.17-build18-windows-x64.zip.sha256`.

On the destination PC, run `Get-FileHash -Algorithm SHA256 <zip-path>` in
PowerShell. Compare it with `zipSha256` in the matching JSON; for a tagged alpha,
also compare with the hash and filename in `.zip.sha256`. Stop on a mismatch.
Extract the entire `Receipt Reader` folder to a writable local location. Keep
`ocr` and `data` beside `receipt_reader.exe`. Check that `BUILD-INFO.json` inside
the extracted folder agrees with the sidecar's version, commit and working-tree
state. Keep the ZIP/sidecars for the report. Checksums detect corruption; they do
not authenticate an unsigned publisher.

## Offline workflow

1. Disconnect from the network **before first launch**. Run `receipt_reader.exe`.
   Record missing-DLL, model-download or startup messages. The ZIP includes the
   Visual C++ runtime; a separate runtime installation should not be necessary.
   An unsigned-build Windows warning may appear.
2. The home screen opens **Seuranta**. Choose **Kuitit**, then image import, and
   select the included `synthetic_receipt.png`. It contains no personal purchase
   information. Keep it unchanged for repeat attempts.
3. Recognition and draft preparation should start automatically, without a
   download or connection. Check source alignment and Finnish letters. Expected
   source: store SYNTHETIC TEST STORE, date 18.11.2026, MILK 2,00 €, BREAD 3,00 €,
   total 5,00 €. Report missing, duplicated or incorrect text/amounts. If automatic
   layout is unavailable, record that failure first; use manual boundaries only
   as a fallback, with rows below the date and prices at the right edge. A manual
   success does not count as an automatic-preparation pass.
4. Check the branch. A unique matching saved branch is selected automatically
   unless an explicit choice was already made. With ambiguous/no matches, select
   the correct branch or create one. On an empty installation, enter SYNTHETIC
   TEST STORE in the new-branch field. No branch-confirmation checkbox is required.
5. Compare the date, **both** rows and total with the source; correct errors and
   resolve interpretation findings. Matching totals alone do not prove accuracy.
   **Tarkista vaiheittain** is optional; its four checks require no routine note
   and do not save or bypass validation. See [receipt review](receipt-review.md).
6. Try an incorrect total: saving must be blocked until corrected, even after
   the optional guide. With problems resolved, use **Hyväksy ja tallenna** to
   approve and save. Reopen the receipt in **Kuitit** and check both rows and
   5,00 €. If disabled, report the highlighted problem. Never approve wrong values
   merely to complete the test.
7. Import the unchanged image again. Close review while recognition is running,
   then retry from a new import. The app should remain usable without a console
   window or leftover OCR process. Repeated saving may trigger duplicate review;
   cancel it or explicitly choose the intended outcome.
8. Close the app, move the **entire** extracted folder to another local path with
   spaces or Finnish characters, and repeat recognition while offline. Check the
   previously saved receipt still opens. Databases live in Windows application
   support storage and do not move with the ZIP; moving/deleting the program is
   neither a backup nor deletion of receipt history.
9. While offline, open **Tietoja ja lisenssit** → **Näytä ohjelmistolisenssit**.
   The list and a selected license must open without downloads. Check the readable
   `THIRD-PARTY-NOTICES.txt` and `THIRD-PARTY-COMPONENTS.json` in the ZIP too.

## Report

- Windows version and x64 architecture.
- ZIP filename, measured SHA-256, sidecar version/commit and `BUILD-INFO.json`
  identity, including whether the build is marked development/dirty.
- Startup, missing-DLL or model-download messages.
- Automatic recognition/draft outcome, source alignment and Finnish lettering;
  report manual fallback separately.
- Branch selection, save/reopen, validation blocking, cancellation/retry,
  relocated recognition/history and offline notice results.

No real receipt images are needed. Preserve normal user data and independent
encrypted backups. This does not certify accuracy across real store layouts,
physical camera capture, code signing or final redistribution-license compliance.
