# Dependency notices and redistribution audit

This guide covers the retained dependency inventory, readable notices and checks
against actual APK/ZIP contents. Current inputs and hashes are recorded in
[third_party/dependencies.json](../third_party/dependencies.json); reproduce them
after dependency or build-input changes.

## Notice coverage

| Area | Evidence and handling |
| --- | --- |
| Dart/Flutter | Package identities in the production dependency closure, including first-party packages, platform alternatives and build-hook dependencies. Notice families and source hashes are recorded. Flutter's engine has an aggregate notice with its own component terms. |
| Android native dependencies | Resolved release artifacts, including bundled ML Kit 16.0.1, its Google/AndroidX dependencies, Flutter's embedding and target ABI artifacts. POM license declarations and embedded AAR/JAR notices are retained. |
| Supplemental notices | Deduplicated text blocks retain complete copyright, conditions, disclaimers, source references and exceptions. Identical text can have several component labels. Only line endings and indentation of literal Flutter separator lines are normalized. The engine aggregate keeps its separate readable entries from Flutter. |
| Windows OCR | Tesseract 5.5.1 and the pinned Finnish/English tessdata_fast models use Apache-2.0; Leptonica 1.85.0 uses its BSD-2-Clause-style license. Source/model hashes and the original notice files remain pinned in the OCR bundle. No NOTICE file was present in the pinned Tesseract archive. |
| SQLite | The native binary comes from sqlite3.dart 3.9.1; the observed Windows SQLite engine is 3.54.1. The Windows DLL matches the package's asset hash. Android's stripped binaries match after reproducing AGP's strip transformation on all three verified input assets. SQLite's public-domain status is separate from its MIT-licensed Dart wrapper. |
| Android native bridge/toolchain | JNI's generated Android header copyright, Dart native API copyright/full SDK license, and NDK 28.2.13676358 sysroot notices are explicitly retained. The JNI library builds as C rather than introducing a separate C++ shared runtime. |
| Microsoft runtime | The ZIP copies unmodified x64 Microsoft.VC143.CRT redistributable files, never debug_nonredist. BUILD-INFO records their version and individual hashes. Microsoft's redistribution rights depend on its terms and builder entitlement. |

Supplemental notices retain complete native Google SDK embedded notices and full
package/SDK license texts alongside Flutter's engine aggregate. Artifact checks
reject missing notice bodies or truncated copyright stubs instead of merely
checking that NOTICES.Z exists.

The app's home-screen information action opens **Tietoja ja lisenssit**. Its
license screen reads the packaged notices offline. Vendor terms and SDK metrics
information are explained separately; reading licenses never opens a browser or
downloads notice text. The Windows ZIP additionally contains readable
THIRD-PARTY-NOTICES.txt and THIRD-PARTY-COMPONENTS.json.

## Scope of the recorded inventory

[third_party/dependencies.json](../third_party/dependencies.json) records public
coordinates/versions, declared license families, POM/artifact/notice hashes,
Flutter/Dart revisions, OCR source/model pins and native SQLite asset hashes.
It contains no local usernames, cache paths, receipt images or application data.
[third_party/NOTICES.txt](../third_party/NOTICES.txt) is generated from those public
dependency files and included through Flutter's additional-license mechanism.

Repository build-input fingerprints normalize CRLF to LF to match Git's
`.gitattributes` policy, so a Windows editor cannot make the generated inventory
differ from a fresh CI checkout. Dependency archives, license files and shipped
binaries retain exact byte checksums; actual source-content changes still
invalidate the inventory.

This is deliberately a conservative inventory. Alternative-platform packages,
build hooks and publishers' broader aggregate notices can appear even when their
code is not included in a particular executable. The aggregate notices include
MPL-covered entries such as Eigen and GPL text accompanied by the GCC Runtime
Library Exception. Those texts, exceptions and upstream source references are
preserved; neither a GPL keyword nor a top-level Apache declaration alone decides
the license of the application. Do not remove exceptions or source references
when updating the generated files.

The one explicit inherited-POM case is listenablefuture 1.0, whose Apache-2.0
declaration comes from guava-parent 26.0-android. The namespace-free javax.inject
POM is parsed normally. Flutter's native Maven artifacts are tied to the exact
engine revision and covered by the SDK aggregate rather than an invented Maven
license declaration. Platform-plugin project code is covered by its pub-package
source notices; the Maven inventory excludes Gradle project artifacts.

Unfamiliar license declarations fail inventory generation for review.
Changing build inputs, SDK revisions, source license texts or supplemental notices
invalidates the recorded review. Generation is an explicit maintainer action;
it is not an automatic legal approval of a new dependency.

## Vendor terms and release decisions

Android camera capture uses platform Camera2 with no third-party camera
dependency. The current release permission allowlist is **INTERNET, CAMERA and
fi.juhonis.receipt_reader.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION**. CAMERA is
requested at runtime for capture; INTERNET supports explicit
[manual LAN sync](lan-sync.md#android-permission-and-dependency-review).
ACCESS_NETWORK_STATE and storage/media permissions remain absent. Capture uses
ImageReader/process memory, not files or MediaStore.

ML Kit's SDK/model terms are not the Apache license printed below its web code
samples. Its POMs identify the [ML Kit terms](https://developers.google.com/ml-kit/terms),
which incorporate the [Google APIs terms](https://developers.google.com/terms).
Other Google components identify the [Android SDK terms](https://developer.android.com/studio/terms.html).
The embedded open-source notices supplement those vendor terms.

Google documents on-device receipt-content processing and SDK diagnostics/usage
metrics, and requires appropriate user disclosure. The information screen now
mentions this distinction. The current manifest enables INTERNET for explicit
LAN sync. Android network-security policy supplies no Java HTTPS trust anchors
and forbids cleartext; native checks verify both. The separately pinned Dart
client is used for sync. See the [review and its limits](lan-sync.md#android-permission-and-dependency-review).
This is not a vendor telemetry opt-out claim. Retain the pinned SDK evidence.

Microsoft's [VS 2022 redistribution list](https://learn.microsoft.com/visualstudio/releases/2022/redistribution)
permits the specified unmodified runtime files subject to its license terms.
Installed build tools and copied runtime files do not prove the owner's
licensing entitlement. Before public distribution, confirm
that entitlement under the [Microsoft licensing guidance](https://www.microsoft.com/licensing/guidance/Visual-Studio).
The owner selected the [MIT application license](../LICENSE) on November 25, 2026.
It does not replace third-party component licenses or vendor terms.

Before publishing, confirm applicable Google/Microsoft conditions and retained
source-availability references. Notice coverage is separate from those decisions.
Android release builds require the permanent certificate; Windows ZIPs remain
unsigned. See [release signing and verification](releases.md#signing-and-version-identity).

## Reproduce and update

Use the Windows toolchain described in [development setup](windows-development.md).
After dependency/build-input changes, refresh the resolved inventory first:

```powershell
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
./android/gradlew.bat -p android -I ../tools/licenses/android-inventory.init.gradle :app:receiptLicenseInventory --console=plain
python tools/licenses/audit.py --generate
python tools/licenses/audit.py
python -m unittest discover -s tools/licenses -p 'test_*.py'
flutter analyze
flutter test
flutter build windows --release
python tools/licenses/audit.py --windows build/windows/x64/runner/Release
flutter build apk --release
python tools/licenses/audit.py --apk build/app/outputs/flutter-apk/app-release.apk
python tools/windows_ocr/package.py
```

Review new components/terms and update the explicit review date when changing
pins. Commit the generated inventory and notices together with dependency changes.
The build-local inventory contains cache paths and is intentionally not committed.
After flutter clean, rerun Windows OCR setup before regenerating its evidence.

The packager requires the reviewed inputs, validates every retained Dart notice
body and the complete supplemental text inside the actual compressed asset,
checks Windows SQLite provenance, then copies the readable notices and inventory.
The APK check validates its actual packaged notice asset, reproduces SQLite
stripping with the pinned NDK, and inspects final permissions with aapt2. It writes
build/licenses/android-release-evidence.json with the APK/native-library hashes,
inventory hash and observed permissions. Neither substitutes for the separate
Windows native-import audit or end-user acceptance.

## Primary references

- [Flutter LicenseRegistry and generated notices](https://api.flutter.dev/flutter/foundation/LicenseRegistry-class.html)
- [Google's native notice-display guidance](https://developers.google.com/android/guides/opensource)
- [ML Kit Android data disclosure](https://developers.google.com/ml-kit/android-data-disclosure)
- [Guava's exact inherited parent POM](https://repo.maven.apache.org/maven2/com/google/guava/guava-parent/26.0-android/guava-parent-26.0-android.pom)
- [Pinned Tesseract license](https://github.com/tesseract-ocr/tesseract/blob/5.5.1/LICENSE)
- [Pinned Leptonica license](https://github.com/DanBloomberg/leptonica/blob/1.85.0/leptonica-license.txt)
- [Pinned model license](https://github.com/tesseract-ocr/tessdata_fast/blob/87416418657359cb625c412a48b6e1d6d41c29bd/LICENSE)
- [SQLite copyright and redistribution statement](https://sqlite.org/copyright.html)

## Native notice verification

Run `integration_test/software_licenses_test.dart` on Windows and the Android
emulator using the [native test procedure](testing.md#native-integration-workflows).
The test opens a retained Google SDK notice and its full license text offline.
Its binding disables Flutter's automatic registry, so the harness explicitly
registers the actual packaged asset; ordinary startup uses ServicesBinding.

Artifact audits verify complete engine/package/SDK/supplemental notice bodies,
component-label parsing, Windows SQLite provenance, stripped Android SQLite
inputs and the current final permission allowlist. Audit tools and license-page
smokes do not open receipt databases. Restore normal app entry points and the
emulator's prior airplane setting after native tests as described in
[testing](testing.md#restore-normal-entry-points-after-integration-tests).
