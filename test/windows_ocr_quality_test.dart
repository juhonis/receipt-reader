import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_parser/receipt_parser.dart';

import '../tools/windows_ocr/quality_variants.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fixed transforms round-trip points and baseline directions', () {
    for (final variant in qualityVariants) {
      final transform = QualityTransform(400, 600, variant);
      for (final point in [
        ui.Offset.zero,
        const ui.Offset(400, 600),
        const ui.Offset(123, 456),
      ]) {
        final actual = transform.toSource(transform.toVariant(point));
        expect(actual.dx, closeTo(point.dx, 1e-9));
        expect(actual.dy, closeTo(point.dy, 1e-9));
      }
      final first = transform.toVariant(const ui.Offset(100, 200));
      final second = transform.toVariant(const ui.Offset(200, 210));
      final slope = (second.dy - first.dy) / (second.dx - first.dx);
      expect(transform.sourceSlope(slope), closeTo(.1, 1e-9));
      final sourcePoint = transform.toSource(
        ui.Offset(transform.width / 2, 200),
      );
      final line = transform.sourceLine(OcrLineSlope(200, 20, slope));
      expect(
        line.y + line.slope * (sourcePoint.dx - 200),
        closeTo(sourcePoint.dy, 1e-9),
      );
    }
  });

  test('inverse word boxes contain all four transformed corners', () {
    final transform = QualityTransform(
      400,
      600,
      const QualityVariant('rotation', angle: 2),
    );
    final box = PixelBox(100, 200, 180, 220);
    final rect = transform.sourceRect(box);
    for (final corner in [
      const ui.Offset(100, 200),
      const ui.Offset(180, 200),
      const ui.Offset(100, 220),
      const ui.Offset(180, 220),
    ]) {
      final mapped = transform.toSource(corner);
      expect(mapped.dx, inInclusiveRange(rect.left, rect.right));
      expect(mapped.dy, inInclusiveRange(rect.top, rect.bottom));
    }
    expect(rect.width, greaterThan(80));
    expect(rect.height, greaterThan(20));
  });

  test('crop mapping restores source dimensions, words and line locations', () {
    final transform = QualityTransform(
      400,
      600,
      const QualityVariant('crop', crop: .025),
    );
    final mapped = transform.mapPage(
      OcrPage(
        380,
        570,
        [OcrWord('1,23', PixelBox(90, 185, 140, 205))],
        baselineSlope: .1,
        lineSlopes: [OcrLineSlope(195, 20, .1)],
      ),
    );
    expect(mapped.clippedWords, 0);
    expect(mapped.outsideWords, 0);
    final page = mapped.page!;
    expect((page.width, page.height), (400, 600));
    expect(page.words.single.text, '1,23');
    expect(page.words.single.box.left, 100);
    expect(page.words.single.box.top, 200);
    expect(page.baselineSlope, .1);
    expect(page.lineSlopes.single.y, 210);
    expect(page.lineSlopes.single.height, 20);
    expect(
      () => transform.mapPage(OcrPage(400, 600, [])),
      throwsFormatException,
    );
  });

  test('edge clipping is counted and wholly outside text rejects mapping', () {
    final transform = QualityTransform(
      400,
      600,
      const QualityVariant('rotation', angle: 2),
    );
    final clipped = transform.mapPage(
      OcrPage(400, 600, [OcrWord('edge', PixelBox(0, 0, 40, 40))]),
    );
    expect(clipped.clippedWords, 1);
    expect(clipped.page!.words.single.box.left, greaterThanOrEqualTo(0));
    final outside = transform.mapPage(
      OcrPage(400, 600, [OcrWord('outside', PixelBox(0, 0, 1, 1))]),
    );
    expect(outside.outsideWords, 1);
    expect(outside.page, isNull);
    expect(outside.issues, ['textOutsideOriginal']);
    final steep = transform.mapPage(OcrPage(400, 600, [], baselineSlope: -.15));
    expect(steep.page, isNull);
    expect(steep.issues, ['unsupportedMappedSlope']);
  });

  testWidgets(
    'rendered crop agrees with mapped coordinates and retains source',
    (tester) async {
      await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder)
          ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
        canvas.drawRect(
          const ui.Rect.fromLTWH(20, 30, 10, 10),
          ui.Paint()..color = const ui.Color(0xff000000),
        );
        final picture = recorder.endRecording();
        final source = await picture.toImage(100, 100);
        picture.dispose();
        try {
          final before = await source.toByteData();
          for (final variant in qualityVariants) {
            final transform = QualityTransform(100, 100, variant);
            final image = await transform.render(source);
            try {
              expect(
                (image.width, image.height),
                (transform.width, transform.height),
              );
              final point = transform.toVariant(const ui.Offset(25, 35));
              final bytes = (await image.toByteData())!;
              final offset =
                  (point.dy.floor() * image.width + point.dx.floor()) * 4;
              expect(bytes.getUint8(offset), 0);
              expect(bytes.getUint8(offset + 3), 255);
              // A background point stays white after rotation/contrast/cropping.
              final white = transform.toVariant(const ui.Offset(70, 70));
              final whiteOffset =
                  (white.dy.floor() * image.width + white.dx.floor()) * 4;
              expect(bytes.getUint8(whiteOffset), 255);
            } finally {
              image.dispose();
            }
          }
          expect(
            (await source.toByteData())!.buffer.asUint8List(),
            before!.buffer.asUint8List(),
          );
        } finally {
          source.dispose();
        }
      });
    },
  );

  test('invalid or unbounded transforms are rejected', () {
    for (final variant in [
      const QualityVariant('crop', crop: .1),
      const QualityVariant('angle', angle: 3),
      const QualityVariant('contrast', contrast: 2),
      QualityVariant('angle', angle: math.pi * double.infinity),
    ]) {
      expect(() => QualityTransform(400, 600, variant), throwsFormatException);
    }
    expect(
      () => QualityTransform(6000, 6000, qualityVariants.first),
      throwsFormatException,
    );
  });
}
