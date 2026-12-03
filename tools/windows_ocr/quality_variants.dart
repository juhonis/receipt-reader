// Development experiment only. No variant is selected for application use.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:receipt_parser/receipt_parser.dart';

class QualityVariant {
  const QualityVariant(
    this.name, {
    this.angle = 0,
    this.crop = 0,
    this.contrast = 1,
  });
  final String name;
  final double angle, crop, contrast;
}

// Fixed in advance, independent of receipt text, expected values or row sums.
const qualityVariants = [
  QualityVariant('original'),
  QualityVariant('crop-025', crop: .025),
  QualityVariant('rotate-minus-2', angle: -2),
  QualityVariant('rotate-plus-2', angle: 2),
  QualityVariant('contrast-15', contrast: 1.5),
  QualityVariant('contrast-15-rotate-plus-2', contrast: 1.5, angle: 2),
];

/// Source-to-variant rigid transform. Inverse boxes conservatively enclose all
/// four corners; rotation cannot recover the engine's original glyph outlines.
class QualityTransform {
  QualityTransform(this.sourceWidth, this.sourceHeight, this.variant)
    : width = sourceWidth - 2 * (sourceWidth * variant.crop).round(),
      height = sourceHeight - 2 * (sourceHeight * variant.crop).round() {
    if (sourceWidth <= 0 ||
        sourceHeight <= 0 ||
        sourceWidth > 12000 ||
        sourceHeight > 12000 ||
        sourceWidth * sourceHeight > 24000000 ||
        variant.crop < 0 ||
        variant.crop > .05 ||
        !variant.angle.isFinite ||
        variant.angle.abs() > 2 ||
        !variant.contrast.isFinite ||
        variant.contrast < 1 ||
        variant.contrast > 1.5) {
      throw const FormatException('Unsupported quality variant');
    }
  }
  final int sourceWidth, sourceHeight, width, height;
  final QualityVariant variant;
  double get _radians => variant.angle * math.pi / 180;
  double get _cos => math.cos(_radians);
  double get _sin => math.sin(_radians);
  double get _tx =>
      sourceWidth / 2 * (1 - _cos) +
      sourceHeight / 2 * _sin -
      (sourceWidth * variant.crop).round();
  double get _ty =>
      sourceHeight / 2 * (1 - _cos) -
      sourceWidth / 2 * _sin -
      (sourceHeight * variant.crop).round();

  ui.Offset toSource(ui.Offset point) => ui.Offset(
    _cos * (point.dx - _tx) + _sin * (point.dy - _ty),
    -_sin * (point.dx - _tx) + _cos * (point.dy - _ty),
  );

  ui.Offset toVariant(ui.Offset point) => ui.Offset(
    _cos * point.dx - _sin * point.dy + _tx,
    _sin * point.dx + _cos * point.dy + _ty,
  );

  double sourceSlope(double slope) =>
      (_cos * slope - _sin) / (_cos + _sin * slope);

  OcrLineSlope sourceLine(OcrLineSlope line) {
    final slope = sourceSlope(line.slope);
    final point = toSource(ui.Offset(width / 2, line.y));
    // Observations are intercepts at each page's horizontal centre, rather
    // than arbitrary points on the baseline. Transform the intercept as well.
    return OcrLineSlope(
      point.dy - slope * (point.dx - sourceWidth / 2),
      line.height / (_cos + _sin * line.slope).abs(),
      slope,
    );
  }

  ui.Rect sourceRect(PixelBox box) {
    final points = [
      toSource(ui.Offset(box.left, box.top)),
      toSource(ui.Offset(box.right, box.top)),
      toSource(ui.Offset(box.left, box.bottom)),
      toSource(ui.Offset(box.right, box.bottom)),
    ];
    return ui.Rect.fromLTRB(
      points.map((p) => p.dx).reduce(math.min),
      points.map((p) => p.dy).reduce(math.min),
      points.map((p) => p.dx).reduce(math.max),
      points.map((p) => p.dy).reduce(math.max),
    );
  }

  ({OcrPage? page, int clippedWords, int outsideWords, List<String> issues})
  mapPage(OcrPage page) {
    if (page.width != width || page.height != height) {
      throw const FormatException('Variant dimensions differ');
    }
    var clipped = 0, outside = 0;
    final words = <OcrWord>[];
    final bounds = ui.Rect.fromLTWH(
      0,
      0,
      sourceWidth.toDouble(),
      sourceHeight.toDouble(),
    );
    for (final word in page.words) {
      final rect = sourceRect(word.box);
      final inside = rect.intersect(bounds);
      if (inside.isEmpty) {
        outside++;
        continue;
      }
      if (rect != inside) clipped++;
      words.add(
        OcrWord(
          word.text,
          PixelBox(inside.left, inside.top, inside.right, inside.bottom),
        ),
      );
    }
    final issues = [
      if (outside != 0) 'textOutsideOriginal',
      if (sourceSlope(page.baselineSlope).abs() > .15 ||
          page.lineSlopes.any((line) => sourceSlope(line.slope).abs() > .15))
        'unsupportedMappedSlope',
    ];
    return (
      // Do not silently drop OCR text outside the original: retain the raw
      // capture, report the problem, and decline mapped parsing altogether.
      page: issues.isNotEmpty
          ? null
          : OcrPage(
              sourceWidth,
              sourceHeight,
              words,
              baselineSlope: sourceSlope(page.baselineSlope),
              lineSlopes: page.lineSlopes.map(sourceLine),
            ),
      clippedWords: clipped, outsideWords: outside,
      issues: issues,
    );
  }

  Future<ui.Image> render(ui.Image original) async {
    if (original.width != sourceWidth || original.height != sourceHeight) {
      throw const FormatException('Source dimensions differ');
    }
    if (variant.angle == 0 && variant.crop == 0 && variant.contrast == 1) {
      return original.clone();
    }
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
    canvas.transform(
      Float64List.fromList([
        _cos,
        _sin,
        0,
        0,
        -_sin,
        _cos,
        0,
        0,
        0,
        0,
        1,
        0,
        _tx,
        _ty,
        0,
        1,
      ]),
    );
    final paint = ui.Paint()..filterQuality = ui.FilterQuality.high;
    if (variant.contrast != 1) {
      final c = variant.contrast, offset = 128 * (1 - variant.contrast);
      paint.colorFilter = ui.ColorFilter.matrix([
        c,
        0,
        0,
        0,
        offset,
        0,
        c,
        0,
        0,
        offset,
        0,
        0,
        c,
        0,
        offset,
        0,
        0,
        0,
        1,
        0,
      ]);
    }
    canvas.drawImage(original, ui.Offset.zero, paint);
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
  }

  Map<String, Object> get metadata => {
    'name': variant.name,
    'rotationDegrees': variant.angle,
    'cropFractionPerEdge': variant.crop,
    'contrast': variant.contrast,
    'width': width,
    'height': height,
    'sourceToVariant': [_cos, -_sin, _tx, _sin, _cos, _ty],
    'inverseBoxes': 'axisAlignedEnclosureOfFourCorners',
    'edgeContentMayBeLost': variant.crop != 0 || variant.angle != 0,
  };
}

Map<String, Object?> qualityCapture(OcrPage page, String hash) => {
  'engine': 'bundled Windows Tesseract 5.5.1 fin+eng fast PSM 6',
  'sourceSha256': hash,
  'imageWidth': page.width,
  'imageHeight': page.height,
  'baselineSlope': page.baselineSlope,
  'lineSlopes': [
    for (final line in page.lineSlopes)
      {'y': line.y, 'height': line.height, 'slope': line.slope},
  ],
  'words': [
    for (final word in page.words)
      {
        'text': word.text,
        'left': word.box.left,
        'top': word.box.top,
        'right': word.box.right,
        'bottom': word.box.bottom,
      },
  ],
};
