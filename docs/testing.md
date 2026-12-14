# Development checks

Keep private receipt images in the ignored `localreceipts/` directory. Commit only
synthetic or explicitly anonymized fixtures.

Run from Windows PowerShell using the [configured toolchain](windows-development.md).
Serialize Flutter commands. Use checks appropriate to the changed behavior rather
than repeating every historical milestone workflow.

## Test ownership

Keep a regression at the lowest layer that can exercise the behavior:

- `receipt_parser`: annotated OCR corpora, geometry, exact arithmetic and parsing
  failures. Keep all corpus receipts; order independence has focused checks rather
  than a second full corpus pass.
- `receipt_domain`: validation, approval binding, canonical codecs and analytics
  edge cases. Routine analytics examples already asserted through the real
  repository do not need a second fixture here.
- `receipt_storage`: real SQLite persistence, filtering, transactions, conflicts,
  migrations and recovery. These tests already save, reopen and restore databases;
  the native harnesses do not need to repeat every storage feature.
- `test/`: UI actions, navigation, stale completions, retries, evidence lifetimes
  and responsive layouts. Use representative parser fixtures for UI wiring rather
  than replaying the parser's entire input matrix through widgets.
  `workspace_store_test.dart` checks the real app adapter with temporary SQLite:
  scoped reads, catalog links, correction/deletion, recovery and queued work.
- `integration_test/`: native services and selected complete workflows. Keep OCR
  workers, packaged licenses, pickers, camera, TLS/credential storage, migrations,
  manual/OCR saving and protected recovery here. Avoid entry points that only call
  the widget suite again.

New tests should cover a distinct failure, boundary or interaction rather than
repeat a feature's existing happy path at every layer.

## CI jobs and dependency caches

Windows test/analysis checks and Android debug/optimized verification run in
parallel jobs. The final `checks` job keeps the existing required-check name and
requires both jobs to succeed, including when a dependency fails or is skipped.
Both jobs reject generated source drift. This reduces elapsed time while using
more runner minutes on cold runs because both jobs prepare their own toolchains.

The shared preparation action caches the pinned Flutter checkout/engine files,
public Dart and Gradle dependencies, and Windows OCR build intermediates. OCR
intermediates require an exact source-input and hosted-image match, so compiler
image updates start a fresh native build. Flutter's commit, tracked SDK sources
(except its regenerated bootstrap lockfile), and machine-reported SDK/engine
versions are checked after restore. App/package lockfile and
license verification, CMake configure/build, tests and both Android APK checks
still run on cache hits.

Only public dependency inputs/intermediates are cached. Gradle's cache is limited
to downloaded modules and wrapper distributions; application build outputs,
signing files and Gradle init scripts are excluded. The first run populates the
caches and can take as long as a cold run. Compare later Actions timings to judge
the gain; no runner timing threshold is enforced locally.

## Shared checks

```powershell
flutter pub get
flutter analyze
flutter test
```

Root analysis excludes the historical standalone `tools/ocr_spike` package, whose
experimental dependencies are not part of the app. When working on that harness,
run `flutter pub get` and `flutter analyze` in its own directory. Main-app analysis
must also pass without the harness's ignored `.dart_tool/package_config.json`.
Ignored private receipt/diagnostic folders are excluded from root analysis;
explicit local checks remain opt-in. Committed source and synthetic tests are
still analyzed normally.

In each affected package (`packages/receipt_domain`, `packages/receipt_parser`,
`packages/receipt_storage`), run `dart pub get`, `dart analyze` and `dart test`.
Run `python -m unittest discover -s tools/licenses -p 'test_*.py'` when changing
license tooling. Release tooling uses
`python -m unittest discover -s tools/releases -p 'test_*.py'` and
`python tools/releases/version.py --check`. CI helpers use
`python -m unittest discover -s tools/ci -p 'test_*.py'` and the checksum-pinned
`python tools/ci/dev_tools.py actionlint`. For artifact/notice checks, follow the
[dependency audit](dependency-licenses.md#reproduce-and-update).

## Explicit local capture comparison

`packages/receipt_parser/bin/compare_capture.dart` replays either normalized OCR
v1 JSON (`blocks`/`image`) or a private diagnostic capture (`words`, image
dimensions, `baselineSlope` and optional `lineSlopes` observations with `y`,
`height`, `slope`). Preserve observations in new captures; old flat captures
without them continue to use only global geometry. It performs no OCR, image loading or database
writes. Keep private captures, annotations and reports in ignored local storage.

```powershell
dart run packages/receipt_parser/bin/compare_capture.dart --capture localreceipts/capture.json --expected localreceipts/reference.expected.json --output localreceipts/comparison/new-result.json
```

The independent expected JSON has `schemaVersion: 1`, a Finnish `date` string,
`totalCents` as an integer string, optional `sourceSha256`/`branch`, and ordered
`rows`. Every row has `name`, `kind` and `cents`; an explicit quantity requires
`quantity`, `unit` (`piece`, `kg`, `litre`) and `rateMicros`. A deposit can specify
its product's zero-based `parentIndex`, compared with source-backed proposals;
actual UI selection and persistence require their separate workflow checks.
Quantities, row sums and parent references
are checked for annotation consistency. Names permit case/whitespace differences;
other differences remain visible. `branchCandidate` tests extracted text, not
database identity or actual branch selection.

An unavailable layout produces no draft or fallback success. Explicit paired
`--item-top` and `--price-left` options run a separately labelled manual diagnostic
that can never pass as automatic recognition. Expected fields never influence
layout or parsing. Reports include individual field checks and unresolved parser
findings; matching expected fields is not approval to save. Review-action metrics
remain null until measured in the UI. Output must be a new file, preserving
baseline captures, annotations and previous reports. Terminal output omits private
content; the explicitly requested report contains it.

## Explicit Windows preprocessing experiment

`tools/windows_ocr/quality_probe_test.dart` is a development-only Flutter test,
skipped without `OCR_QUALITY_MANIFEST`. It invokes the pinned production worker
directly, without installing an app, changing its entry point or opening a
database. Prepare the Windows bundle using [setup](windows-ocr.md) first.

Create an ignored local JSON manifest with one to ten explicitly chosen inputs:

```json
{
  "inputs": [
    {
      "input": "C:/private/receipt.jpg",
      "expected": "C:/private/receipt.expected.json"
    }
  ]
}
```

Use the independent expectation contract above, including the original image's
`sourceSha256`. Absolute paths avoid working-directory ambiguity. Supply a new
output path whose parent already exists; existing reports are refused.

```powershell
$qualityManifest = (Resolve-Path localreceipts/quality-inputs.json).Path
$qualityBundle = (Resolve-Path build/windows-ocr/bundle).Path
$qualityOutput = Join-Path (Get-Location) localreceipts/quality-new.json
$qualityCommit = git rev-parse HEAD
flutter test tools/windows_ocr/quality_probe_test.dart --dart-define="OCR_QUALITY_MANIFEST=$qualityManifest" --dart-define="OCR_QUALITY_OUTPUT=$qualityOutput" --dart-define="OCR_QUALITY_BUNDLE=$qualityBundle" --dart-define="OCR_QUALITY_COMMIT=$qualityCommit"
```

The fixed set is unchanged pixels, 2.5% crop per edge, rotations of minus/plus
two degrees, contrast 1.5 about mid-gray, and contrast 1.5 plus two-degree
rotation. Rotation keeps canvas dimensions and fills exposed pixels white;
cropping and rotation may remove edge content. These are exploratory transforms,
not an automatic deskew/lighting estimator or a production selection policy.
Expectations never choose a variant, provide layout hints or repair OCR text.

The private report contains all recognized words, timings, transform matrices,
bundle manifest/hash, source commit, reference hashes and separate comparisons
in variant and original coordinates. Inverse word boxes enclose all four corners;
line directions and centre intercepts are transformed too. Clipped boxes are
counted. Wholly outside text or an unsupported mapped slope disables the mapped
comparison, while retaining the raw capture. No variant is selected or merged.
An unavailable automatic layout means field checks have no draft to evaluate;
zero matching parsed rows is not a raw OCR digit-recovery score. Separate manual
replay through `compare_capture.dart` remains a diagnostic, never an automatic pass.

Original/reference/manifest hashes are checked for changes, no images are written,
and terminal errors omit private text. The JSON deliberately contains private
OCR content: retain it in ignored local storage. Review-action counts remain
unmeasured. Synthetic mapping and rendering checks run in the normal app suite:

```powershell
flutter test test/windows_ocr_quality_test.dart
```

## Native integration workflows

Use the emulator, not a phone retaining real release data. Pick a focused workflow
under `integration_test/` and the current device ID from `flutter devices`:

```powershell
flutter test integration_test/manual_save_test.dart -d windows
flutter test integration_test/manual_save_test.dart -d emulator-5554 --no-uninstall
```

**Every Android integration command must include `--no-uninstall`.** Flutter 3.50
otherwise uninstalls the package afterward and deletes its normal application data,
even when the test itself uses a temporary database. Do not use uninstall or data
clearing to recover from a build/install/signature failure.

Tests use guarded synthetic temporary workspaces except the explicitly opted-in
[demo loader](sample-receipts.md), which adds records to normal application storage.
Inspect the selected test's setup before running it. For offline workflows, record
the emulator's airplane setting, test offline, then restore that prior setting.
Keep normal Windows executables closed if a build needs to replace them, or use
an isolated build directory and restore its configuration afterward.

| Changed area | Relevant integration entry point |
| --- | --- |
| Bundled OCR/import/save | `receipt_ocr_engine_test.dart` |
| Shipped Windows image on a fresh dataset | `ocr_first_install_test.dart` (explicit `OCR_SMOKE_FIXTURE` path) |
| Reviewed manual save with bundled SQLite | `manual_save_test.dart` |
| Duplicate comparison and atomic replacement | `duplicate_receipt_review_test.dart` (synthetic UI plus real temporary SQLite rollback/reopen/backup checks) |
| LAN pairing and native protected credentials | `lan_sync_test.dart` |
| Windows host to Android TLS transfer | `lan_bridge_test.dart` (explicit bridge fixture required) |
| Android memory-only camera | `camera_capture_test.dart` (opt-in native interaction) |
| Packaged offline license display | `software_licenses_test.dart` |
| Password-protected recovery | `protected_backup_test.dart` |
| Historical-schema migration/recovery | `migration_recovery_test.dart` |

Preparation, branch/name suggestions, deposits, focused editing, sequential
problems and text search run in their corresponding `test/` widget suites.
Correction, deletion, catalog/category editing and analytics also run there;
the app-to-storage connection is checked by `test/workspace_store_test.dart`.
Deposit reopen, review-policy recovery, search persistence and storage-only sync
run in `packages/receipt_storage/test/` with real SQLite. These checks are part of
the shared checks above and do not require a separate native entry point.

## Interactive native pickers and camera

Interactive native-picker checks are opt-in and require selecting synthetic
fixtures in the system dialogs. The backup check saves/reads its synthetic encrypted
bytes. The image check imports `test/fixtures/synthetic_receipt.png`, then cancels
the second prompt. Verify the source hash separately before/after; use only local
synthetic files. Both checks initialize accessibility before recording test handles.

```powershell
flutter test integration_test/backup_picker_test.dart -d windows --dart-define=INTERACTIVE_BACKUP_PICKER=true
flutter test integration_test/image_picker_test.dart -d windows --dart-define=INTERACTIVE_IMAGE_PICKER=true
flutter test integration_test/backup_picker_test.dart -d emulator-5554 --no-uninstall --dart-define=INTERACTIVE_BACKUP_PICKER=true
flutter test integration_test/image_picker_test.dart -d emulator-5554 --no-uninstall --dart-define=INTERACTIVE_IMAGE_PICKER=true
```

Copy the committed synthetic image into the emulator's Downloads first if needed.
These picker harnesses never open normal application databases.

Camera smoke testing uses an emulator with an emulated rear camera, initially
denied CAMERA permission, and recorded airplane/permission state. Run:

```powershell
flutter test integration_test/camera_capture_test.dart -d emulator-5554 --no-uninstall --dart-define=INTERACTIVE_CAMERA=true
```

In order: deny permission; retry, allow and cancel; take two pictures; then press
Home during the final capture and return to the app. The harness checks upright
bounded images, native OCR, cancellation and disposal without opening the application database. Compare
the emulator's gallery image IDs and app-private image paths before/after (never
delete existing photos), then restore its previous permission/airplane state.
For repeat runs, reset CAMERA's `user-set`/`user-fixed` permission flags on the
emulator as well; do not clear app data to reset permission history.

## Restore normal entry points after integration tests

After native harnesses, rebuild and install the normal app entry points:

```powershell
flutter build windows --debug
flutter build apk --debug
$receiptAdb = "$env:LOCALAPPDATA/Android/Sdk/platform-tools/adb.exe"
& $receiptAdb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-debug.apk
& $receiptAdb -s emulator-5554 shell am start -W -n fi.juhonis.receipt_reader/.MainActivity
```

Replace the emulator ID when needed and target it explicitly when a phone is also
connected. Restore a normal Windows Release build too if it was used for acceptance.
Debug builds/keys are for the emulator; phone release upgrades follow
[phone testing](phone-testing.md), not this restoration command.

## Release acceptance

Unit and native tests are necessary evidence, not the full release gate. Test the
actual packaged APK/ZIP, native file pickers, offline startup, retained-data upgrade,
encrypted recovery and [Windows clean-machine behavior](windows-ocr-clean-machine.md).
See [releases](releases.md) for the draft/publication sequence.

Debug-only OCR tests missed ML Kit registrar constructors being removed by R8.
`python tools/ci/android_release_smoke.py` now builds an optimized, emulator-key APK
and inspects its actual public no-argument constructors. It uses only the existing
debug key and creates no versioned assets. The production APK wrapper repeats this
inspection with the permanent certificate and always builds `lib/main.dart`.

Local opt-in `private_ocr_check_test.dart` reads three anonymous `input-N.jpg`
copies staged in app-private `cache/receipt-private-ocr-check/`; enable it with
`--dart-define=PRIVATE_OCR_CHECK=true`. Verify copies byte-for-byte and remove them
afterward. The test and `tools/ocr_device_probe/main.dart` report only status/counts,
never recognized text. The latter can run the same inputs in optimized release mode
using the emulator's existing signing identity; never publish that entry point or
install it over the phone's retained permanent-key app. Restore the normal debug
entry point afterward. Originals and private fixtures never enter source/assets.
