class PixelBox {
  PixelBox(this.left, this.top, this.right, this.bottom) {
    if (![left, top, right, bottom].every((n) => n.isFinite) ||
        left < 0 ||
        top < 0 ||
        right <= left ||
        bottom <= top) {
      throw FormatException('Invalid pixel rectangle');
    }
  }
  final double left, top, right, bottom;
  double get centerY => (top + bottom) / 2;
  double get height => bottom - top;
}

class OcrWord {
  OcrWord(this.text, this.box, {this.sourceBox});
  final String text;
  final PixelBox box;

  /// Unclipped bounds in original-preview coordinates when a native rectangle
  /// crossed the working image. Retries map these along with the visible box;
  /// clipped purchase/header/total evidence remains reviewable.
  final ({double left, double top, double right, double bottom})? sourceBox;
  bool get clippedToImage => sourceBox != null;
}

/// A geometric slope observation from one native text line. Line membership is
/// never used as a financial-row assignment; neighbouring observations must agree.
class OcrLineSlope {
  OcrLineSlope(this.y, this.height, this.slope) {
    if (![y, height, slope].every((n) => n.isFinite) ||
        height <= 0 ||
        slope.abs() > .15) {
      throw const FormatException('Invalid local slope');
    }
  }
  final double y, height, slope;
}

class OcrPage {
  OcrPage(
    this.width,
    this.height,
    Iterable<OcrWord> words, {
    this.baselineSlope = 0,
    Iterable<OcrLineSlope> lineSlopes = const [],
    Iterable<Iterable<OcrWord>> headerReadings = const [],
    Iterable<Iterable<OcrWord>> alternativeDates = const [],
  }) : words = List.unmodifiable(words),
       lineSlopes = List.unmodifiable(lineSlopes),
       alternativeDates = List.unmodifiable(
         alternativeDates.map((r) => List<OcrWord>.unmodifiable(r)),
       ),
       headerReadings = List.unmodifiable(
         headerReadings.map((r) => List<OcrWord>.unmodifiable(r)),
       ) {
    if (!baselineSlope.isFinite ||
        baselineSlope.abs() > .15 ||
        width <= 0 ||
        height <= 0 ||
        [
          ...this.words,
          ...this.headerReadings.expand((r) => r),
          ...this.alternativeDates.expand((r) => r),
        ].any((w) => w.box.right > width || w.box.bottom > height)) {
      throw FormatException('Word outside image');
    }
  }
  final int width, height;
  final List<OcrWord> words;
  final List<OcrLineSlope> lineSlopes;

  /// Additional observed header-name readings from the same pixels, mapped into
  /// preview coordinates. They never supply financial rows or replace source
  /// words. Conflicting stored-name matches remain ambiguous.
  final List<List<OcrWord>> headerReadings;

  /// Conflicting timestamp observations from actual rereads, in preview space.
  final List<List<OcrWord>> alternativeDates;

  /// Robust local text-line estimate, not a receipt-row or price association.
  final double baselineSlope;
  final _slopeCache = <OcrWord, double>{};
  final _uncertainSlopes = <OcrWord>{};
  final _baselineRanges = <OcrWord, (double, double)>{};
  double slopeAt(OcrWord word) =>
      _slopeCache.putIfAbsent(word, () => _localSlope(word));

  double _localSlope(OcrWord word) {
    if (lineSlopes.length < 3) return baselineSlope;
    var y =
        word.box.centerY -
        baselineSlope * ((word.box.left + word.box.right) / 2 - width / 2);
    final projections = <double>[];
    final estimates = <double>[];
    for (var iteration = 0; iteration < 5; iteration++) {
      final nearby =
          lineSlopes
              .where((sample) => (sample.y - y).abs() <= 8 * word.box.height)
              .toList()
            ..sort((a, b) {
              final distance = (a.y - y).abs().compareTo((b.y - y).abs());
              if (distance != 0) return distance;
              final yOrder = a.y.compareTo(b.y);
              return yOrder != 0 ? yOrder : a.slope.compareTo(b.slope);
            });
      // Multiple observations of one baseline cannot establish a local profile.
      final distinct = <OcrLineSlope>[];
      for (final sample in nearby) {
        final overlaps = distinct.where(
          (s) =>
              (s.y - sample.y).abs() <=
              .6 * (s.height < sample.height ? s.height : sample.height),
        );
        if (overlaps.any((s) => (s.slope - sample.slope).abs() > .015)) {
          _uncertainSlopes.add(word);
          return baselineSlope;
        }
        if (overlaps.isEmpty && distinct.length < 5) {
          distinct.add(sample);
        }
      }
      if (distinct.length < 3) return baselineSlope;
      final slopes = distinct.map((s) => s.slope).toList()..sort();
      final center = _median(slopes);
      final deviations = slopes.map((s) => (s - center).abs()).toList()..sort();
      if (_median(deviations) > .03) {
        _uncertainSlopes.add(word);
        return baselineSlope;
      }
      final projected =
          word.box.centerY -
          center * ((word.box.left + word.box.right) / 2 - width / 2);
      projections.add(projected);
      estimates.add(center);
      if ((projected - y).abs() < .1) return center;
      y = projected;
    }
    // At a neighbourhood boundary, the fifth nearest observation can alternate
    // between two otherwise agreeing profiles. Retain the whole projection
    // interval instead of treating a small bounded oscillation as a failed fit.
    // sameLine still rejects certainty if that interval changes row membership.
    final low = projections.reduce((a, b) => a < b ? a : b);
    final high = projections.reduce((a, b) => a > b ? a : b);
    if (high - low <= word.box.height * .2 &&
        estimates[1] == estimates[3] &&
        estimates[2] == estimates[4]) {
      _baselineRanges[word] = (low, high);
      return (estimates[3] + estimates[4]) / 2;
    }
    _uncertainSlopes.add(word);
    return baselineSlope;
  }

  double baselineY(OcrWord word) =>
      word.box.centerY -
      slopeAt(word) * ((word.box.left + word.box.right) / 2 - width / 2);

  bool get skewAdjusted =>
      baselineSlope.abs() > .005 ||
      words.any((word) => slopeAt(word).abs() > .005);

  /// Reads the spike's v1 contract. Blocks and engine line order are ignored.
  factory OcrPage.fromJson(
    Map<String, dynamic> json, {
    bool clipToImage = false,
  }) {
    final image = json['image'] as Map<String, dynamic>;
    final imageWidth = image['width'] as int;
    final imageHeight = image['height'] as int;
    if (imageWidth <= 0 || imageHeight <= 0) {
      throw const FormatException('Invalid image dimensions');
    }
    if (json['schemaVersion'] != 1 || image['orientation'] != 'upright') {
      throw FormatException('Unsupported OCR contract');
    }
    final words = <OcrWord>[];
    final slopes = <double>[];
    final local = <OcrLineSlope>[];
    for (final block in json['blocks'] as List) {
      for (final line in block['lines'] as List) {
        final lineWords = <OcrWord>[];
        for (final word in line['words'] as List) {
          final b = word['box'];
          final left = (b['left'] as num).toDouble();
          final top = (b['top'] as num).toDouble();
          final right = (b['right'] as num).toDouble();
          final bottom = (b['bottom'] as num).toDouble();
          if (![left, top, right, bottom].every((n) => n.isFinite) ||
              right <= left ||
              bottom <= top) {
            throw const FormatException('Invalid native word rectangle');
          }
          final clipped =
              clipToImage &&
              (left < 0 ||
                  top < 0 ||
                  right > imageWidth ||
                  bottom > imageHeight);
          words.add(
            OcrWord(
              word['text'] as String,
              PixelBox(
                clipped ? left.clamp(0, imageWidth).toDouble() : left,
                clipped ? top.clamp(0, imageHeight).toDouble() : top,
                clipped ? right.clamp(0, imageWidth).toDouble() : right,
                clipped ? bottom.clamp(0, imageHeight).toDouble() : bottom,
              ),
              sourceBox: clipped
                  ? (left: left, top: top, right: right, bottom: bottom)
                  : null,
            ),
          );
          lineWords.add(words.last);
        }
        lineWords.sort((a, b) => a.box.left.compareTo(b.box.left));
        if (lineWords.length >= 2 &&
            !lineWords.any((word) => word.clippedToImage)) {
          final first = lineWords.first.box;
          final last = lineWords.last.box;
          final span = (last.left + last.right - first.left - first.right) / 2;
          if (span > (image['width'] as int) * .1) {
            final slope = (last.centerY - first.centerY) / span;
            if (slope.abs() <= .15) {
              slopes.add(slope);
              // Reject overlapping native-line boxes and non-linear runs.
              final fits = lineWords.indexed.every(
                (entry) =>
                    (entry.$1 == 0 ||
                        lineWords[entry.$1 - 1].box.right <=
                            entry.$2.box.left) &&
                    (entry.$2.box.centerY -
                                first.centerY -
                                slope *
                                    ((entry.$2.box.left +
                                            entry.$2.box.right -
                                            first.left -
                                            first.right) /
                                        2))
                            .abs() <=
                        entry.$2.box.height * .3,
              );
              if (fits) {
                local.add(
                  OcrLineSlope(
                    first.centerY -
                        slope *
                            ((first.left + first.right) / 2 -
                                (image['width'] as int) / 2),
                    lineWords
                        .map((w) => w.box.height)
                        .reduce((a, b) => a < b ? a : b),
                    slope,
                  ),
                );
              }
            }
          }
        }
      }
    }
    double median(List<double> values) {
      values.sort();
      return values.length.isOdd
          ? values[values.length ~/ 2]
          : (values[values.length ~/ 2 - 1] + values[values.length ~/ 2]) / 2;
    }

    var slope = 0.0;
    if (slopes.length >= 5) {
      final center = median(slopes);
      final deviation = median(slopes.map((s) => (s - center).abs()).toList());
      if (deviation <= .025) slope = center;
    }
    return OcrPage(
      image['width'] as int,
      image['height'] as int,
      words,
      baselineSlope: slope,
      lineSlopes: local,
    );
  }
}

double _median(List<double> sorted) => sorted.length.isOdd
    ? sorted[sorted.length ~/ 2]
    : (sorted[sorted.length ~/ 2 - 1] + sorted[sorted.length ~/ 2]) / 2;

/// Shared reconstruction for layout and parsing, retaining ambiguous assignments
/// for review. Original boxes, words and monetary literals are never rewritten.
class ReceiptBands {
  ReceiptBands(OcrPage page) {
    final ordered = page.words.toList()
      ..sort((a, b) {
        final y = page.baselineY(a).compareTo(page.baselineY(b));
        if (y != 0) return y;
        final x = a.box.left.compareTo(b.box.left);
        return x != 0 ? x : a.text.compareTo(b.text);
      });
    for (final word in ordered) {
      final matches = bands
          .where((band) => sameLine(page, band.first, word))
          .toList();
      if (matches.length > 1) {
        ambiguous.add([word, ...matches.expand((band) => band)]);
      }
      if (matches.isEmpty) {
        bands.add([word]);
      } else {
        matches.first.add(word);
      }
    }
    for (final band in bands) {
      band.sort((a, b) => a.box.left.compareTo(b.box.left));
    }
    // A band representative might be an amount rather than the oscillating
    // word. Check its interval against every word, including other band members.
    for (final word in page._baselineRanges.keys.toList()) {
      for (final other in page.words) {
        sameLine(page, word, other);
      }
    }
    ambiguous.addAll(
      page.words.where(page._uncertainSlopes.contains).map((word) => [word]),
    );
  }
  final bands = <List<OcrWord>>[];
  final ambiguous = <List<OcrWord>>[];

  static bool sameLine(OcrPage page, OcrWord a, OcrWord b) {
    if (identical(a, b)) return true;
    final ay = page.baselineY(a), by = page.baselineY(b);
    final tolerance =
        (a.box.height < b.box.height ? a.box.height : b.box.height) * .45;
    final matched = (ay - by).abs() <= tolerance;
    if (!page._baselineRanges.containsKey(a) &&
        !page._baselineRanges.containsKey(b))
      return matched;
    final ar = page._baselineRanges[a] ?? (ay, ay);
    final br = page._baselineRanges[b] ?? (by, by);
    final nearest = ar.$2 < br.$1
        ? br.$1 - ar.$2
        : br.$2 < ar.$1
        ? ar.$1 - br.$2
        : 0.0;
    final farthest = (ar.$1 - br.$2).abs() > (ar.$2 - br.$1).abs()
        ? (ar.$1 - br.$2).abs()
        : (ar.$2 - br.$1).abs();
    if (nearest <= tolerance && farthest > tolerance) {
      if (page._baselineRanges.containsKey(a)) page._uncertainSlopes.add(a);
      if (page._baselineRanges.containsKey(b)) page._uncertainSlopes.add(b);
    }
    return matched;
  }
}
