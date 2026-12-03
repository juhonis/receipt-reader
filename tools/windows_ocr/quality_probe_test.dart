// Explicit local-only experiment. Never uses the application database, bundles
// private data, chooses a winning variant, or saves source/processed images.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_reader/receipt_import.dart';
import 'package:receipt_reader/windows_ocr.dart';

import '../../packages/receipt_parser/bin/src/capture_comparison.dart';
import 'quality_variants.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const manifestPath = String.fromEnvironment('OCR_QUALITY_MANIFEST');
  const outputPath = String.fromEnvironment('OCR_QUALITY_OUTPUT');
  const bundlePath = String.fromEnvironment('OCR_QUALITY_BUNDLE');
  testWidgets(
    'explicit Windows OCR quality experiment (content not logged)',
    (tester) async {
      await tester.runAsync(() async {
        try {
          if (!Platform.isWindows || outputPath.isEmpty || bundlePath.isEmpty) {
            throw const FormatException();
          }
          final output = File(outputPath);
          if (output.existsSync()) throw const FormatException();
          final manifestBytes = await File(manifestPath).readAsBytes();
          final inputs =
              (jsonDecode(utf8.decode(manifestBytes))
                      as Map<String, dynamic>)['inputs']
                  as List;
          if (inputs.isEmpty || inputs.length > 10) {
            throw const FormatException();
          }
          await validateWindowsOcrBundle(Directory(bundlePath).absolute);
          final bundleManifest = await File('$bundlePath/manifest.json')
              .readAsBytes();
          final reports = <Map<String, Object?>>[];
          for (final entry in inputs.cast<Map<String, dynamic>>()) {
            final input = File(entry['input'] as String);
            final expectedFile = File(entry['expected'] as String);
            final bytes = await input.readAsBytes(),
                expectedBytes = await expectedFile.readAsBytes();
            final hash = sha256.convert(bytes).toString();
            final expected =
                jsonDecode(utf8.decode(expectedBytes)) as Map<String, dynamic>;
            // Verify the independent source reference before doing any recognition.
            if (expected['sourceSha256'] != hash) throw const FormatException();
            final evidence = await ReceiptEvidence.decode(bytes);
            final results = <Map<String, Object?>>[];
            try {
              for (final variant in qualityVariants) {
                final transform = QualityTransform(
                  evidence.image.width,
                  evidence.image.height,
                  variant,
                );
                final image = await transform.render(evidence.image);
                try {
                  final rgba = (await image.toByteData(
                    format: ui.ImageByteFormat.rawStraightRgba,
                  ))!;
                  final timer = Stopwatch()..start();
                  final task = WindowsOcrTask(
                    rgba.buffer.asUint8List(
                      rgba.offsetInBytes,
                      rgba.lengthInBytes,
                    ),
                    image.width,
                    image.height,
                    bundle: Directory(bundlePath).absolute,
                  );
                  try {
                    final page = await task.result;
                    timer.stop();
                    final mapped = transform.mapPage(page);
                    final raw = qualityCapture(page, hash);
                    final original = mapped.page == null
                        ? null
                        : qualityCapture(mapped.page!, hash);
                    results.add({
                      'transform': transform.metadata,
                      'milliseconds': timer.elapsedMilliseconds,
                      'clippedWords': mapped.clippedWords,
                      'outsideOriginalWords': mapped.outsideWords,
                      'mappingIssues': mapped.issues,
                      'variantCapture': raw,
                      'originalCoordinateCapture': original,
                      'variantComparison': compareCapture(raw, expected),
                      'originalCoordinateComparison': original == null
                          ? null
                          : compareCapture(original, expected),
                    });
                  } finally {
                    await task.stopped;
                  }
                } finally {
                  image.dispose();
                }
              }
            } finally {
              evidence.dispose();
            }
            if (sha256.convert(await input.readAsBytes()).toString() != hash ||
                sha256.convert(await expectedFile.readAsBytes()) !=
                    sha256.convert(expectedBytes)) {
              throw const FormatException();
            }
            reports.add({
              'sourceSha256': hash,
              'expectedSha256': sha256.convert(expectedBytes).toString(),
              'variants': results,
            });
          }
          if (sha256.convert(await File(manifestPath).readAsBytes()) !=
              sha256.convert(manifestBytes)) {
            throw const FormatException();
          }
          final report = {
            'schemaVersion': 1,
            'sourceCommit': const String.fromEnvironment('OCR_QUALITY_COMMIT'),
            'bundleManifestSha256': sha256.convert(bundleManifest).toString(),
            'bundleManifest': jsonDecode(utf8.decode(bundleManifest)),
            'selectionPolicy': 'none; all fixed variants reported independently; expectations never select output',
            'originalsAndReferencesUnchanged': true,
            'imagesWritten': false,
            'databaseOpened': false,
            'sources': reports,
          };
          // Exclusive creation protects existing baselines and accidental aliases.
          await output.create(exclusive: true);
          await output.writeAsString(
            const JsonEncoder.withIndent('  ').convert(report),
          );
        } catch (_) {
          fail(
            'Quality experiment failed. Check explicit inputs, pinned bundle and unused output path; private content is not logged.',
          );
        }
      });
    },
    skip: manifestPath.isEmpty,
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
