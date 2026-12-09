# OCR engines and Windows bundle

Android uses Google's bundled Latin-script ML Kit; Windows uses app-bundled
Tesseract with Finnish and English models. Recognition adapters differ, while
geometry parsing, financial validation, review, catalog links and saving are shared.
The engine evaluation did not justify replacing ML Kit on Android, and limited
private-photo trials exposed missed/corrupted Windows amounts. This choice is not
an accuracy certification: broader representative photograph evaluation is still
needed. User approval and exact reconciliation remain mandatory.

## Pins and build design

- Android: `com.google.mlkit:text-recognition:16.0.1`, bundled Latin model. No
  runtime model download or cloud fallback.
- Windows: Tesseract 5.5.1 and Leptonica 1.85.0, built from public upstream source
  archives with SHA-256 checks; no installed development-engine binaries are used.
- Models: tessdata_fast Finnish and English, revision
  `87416418657359cb625c412a48b6e1d6d41c29bd`. Model/license hashes and archive URLs
  are committed in [sources.json](../tools/windows_ocr/sources.json).
- Recognition uses LSTM only and fixed page segmentation mode 6. It does not
  select a mode by checking whose total reconciles. Best-versus-fast model and
  [preprocessing experiments](testing.md#explicit-windows-preprocessing-experiment)
  remain developer diagnostics, not user settings or production selection policy.
- The worker statically links Tesseract/Leptonica and the MSVC runtime. Training,
  legacy recognition, OpenMP, native-CPU-specific optimization, graphics,
  libcurl/libarchive and external image codecs are disabled. Flutter supplies
  decoded pixels, so the worker needs no extra image-codec DLLs.

Sources download during explicit developer setup. Recognition needs no Python,
Tesseract installation, internet or PATH changes. The binary targets Windows x64;
native ARM distribution is not implemented.

Upstream references: [Tesseract models](https://tesseract-ocr.github.io/tessdoc/Data-Files.html),
[bundled ML Kit](https://developers.google.com/ml-kit/vision/text-recognition/v2/android),
and [Flutter ZIP/MSIX distribution](https://docs.flutter.dev/platform-integration/windows/building).

## Developer setup and builds

Use Windows Python 3.12+ and the Visual Studio 2022 C++/CMake tools from
[development setup](windows-development.md). Python is a build tool only. Setup
uses its standard library and discovers Visual Studio with vswhere when CMake is
not on PATH:

```powershell
python tools/windows_ocr/setup.py
flutter build windows --release
python tools/licenses/audit.py --windows build/windows/x64/runner/Release
python tools/windows_ocr/package.py
```

Sources, intermediates, logs and the OCR bundle are under ignored
`build/windows-ocr/`. Setup reuses verified downloads and incremental builds.
Compiler/toolchain differences may change binary hashes: inputs are pinned,
outputs are not guaranteed byte-identical across machines. Private receipt
directories are unused.

Windows CMake requires the prepared manifest/worker and copies the bundle beside
the Flutter executable in `ocr/`. Missing preparation fails with the setup command;
there is no installed-engine fallback. Android-only builds need no Windows OCR
setup. Repeat setup after `flutter clean` removes the build cache.

The packager includes the complete release, app-local Visual C++ runtime DLLs,
readable notices/inventory, `BUILD-INFO.json`, a synthetic PNG and clean-machine
instructions. It checks PE architecture/import dependencies and bundle hashes,
extracts to a fresh path with spaces/Finnish characters, then runs model
initialization and malformed-input checks with sanitized PATH. It does not
publish or modify normal receipt data. Follow the
[notice reproduction procedure](dependency-licenses.md#reproduce-and-update) when
dependency/build inputs change.

Development output is:

- `build/distribution/receipt-reader-windows-x64-dev.zip`
- `build/distribution/windows-ocr-evidence.json`, containing ZIP SHA-256, sizes,
  relocation/import checks, source commit and working-tree state.

Transfer the matching evidence alongside the development ZIP; it is outside the
archive. Tagged candidates instead have versioned `.zip`, `.zip.sha256` and
`.json` sidecars under `build/distribution/releases/`; see
[releases](releases.md#local-apk-build). The
[clean-machine checklist](windows-ocr-clean-machine.md) covers transfer checksums
for both forms. Neither local relocation nor a checksum establishes clean-machine
acceptance or publisher identity. Windows packaging currently produces an unsigned
portable ZIP; signing/distribution terms remain separate acceptance work.

Data lives in Windows application-support storage, outside the program folder.
Moving the ZIP contents does not move or back up receipt history.

## Runtime contract and privacy

The route-owned decoded image is cloned and encoded as straight RGBA in memory.
The worker receives `RRO1`, little-endian dimensions and exactly four bytes per
pixel through stdin. It composites alpha on white, converts to 8-bit grayscale,
and returns UTF-8 TSV word boxes. No original paths, receipt photos, intermediate
images, OCR files or subprocess logs are written to disk. Tesseract diagnostics
go to NUL and Leptonica logging is suppressed. Bounded stderr is discarded;
exceptions expose sanitized codes rather than paths, receipt text or diagnostics.

Input limits match image import: dimensions at most 12000 and at most 24 million
pixels. Output is capped at 8 MiB, stderr at 64 KiB and accepted words at 50000.
The adapter validates dimensions, page count, TSV structure and every word
rectangle. Malformed output fails completely. Paragraph IDs scope line grouping,
preventing repeated native line numbers from merging paragraphs. Shared geometry
processing estimates baselines.

One Windows request runs at a time. The absolute app-owned executable starts
without a shell in its OCR directory with a sanitized environment. Worker/model
hashes are checked before execution; model hashes are also pinned in Dart. This
detects missing/corrupt assets, but cannot protect against replacement of the
entire application or substitute for signing.

Recognition has a 90-second deadline. Closing review cancels the Windows worker;
late results cannot overwrite a closed route. The clone is disposed after
completion. Android ignores a closed route's result while the native request
finishes and releases its bitmap. Failure leaves retry/manual entry available.
Ordinary review screens expose no engine settings.

## Review behavior and verification

Image import starts recognition and draft preparation automatically. Manual
boundaries are an explicit fallback when automatic layout is unavailable. A unique
saved-branch recommendation is selected automatically unless the user has chosen
another branch; ambiguous/no matches require selection or naming. Check the branch
and all recognized values before final approval. See
[receipt review](receipt-review.md) for shared save rules and the optional guide.

Use [development checks](testing.md#native-integration-workflows) for native
workflows, Android `--no-uninstall`, offline state and entry-point restoration.
The real-engine workflow covers recognition/review/save/reopen; Windows also
checks cancellation, deadlines and retry. The exact shipped PNG has its own
Windows regression:

```powershell
$ocrFixture = (Resolve-Path test/fixtures/synthetic_receipt.png).Path
flutter test integration_test/ocr_first_install_test.dart -d windows --dart-define="OCR_SMOKE_FIXTURE=$ocrFixture"
powershell -NoProfile -ExecutionPolicy Bypass -File tools/windows_ocr/smoke_image.ps1
```

The native regression checks the source hash, real worker output, first-branch
naming, both rows, quick approval, 5,00 € saving and reopened content. The script
checks recognition directly with the release worker. Geometry replay of this
[synthetic fixture](../test/fixtures/README.md) supports deterministic UI tests;
it is separate from native recognition evidence.

Test the actual candidate on a PC without development tools using the
[clean-machine checklist](windows-ocr-clean-machine.md). Complete offline startup,
recognition/save/reopen, cancellation/retry, relocation and notice checks and
record the exact artifact hash. Real-photo accuracy, native pickers, upgrades,
backup/recovery and distribution/signing decisions remain separate release gates.
Current Android permissions and network limits are documented in the
[dependency review](dependency-licenses.md#vendor-terms-and-release-decisions).
