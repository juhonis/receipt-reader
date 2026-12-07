import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

import '../bin/src/capture_comparison.dart';
import 'fixtures/oscillating_slopes.dart';

// Invented engine geometry. Label slopes change gradually around a fold;
// the price column arrives separately, in deliberately reversed engine order.
Map<String, dynamic> foldedCapture({int? missingPrice, bool reverse = false}) {
  Map<String, Object> word(
    String text,
    double x,
    double y,
    double width,
    double slope,
  ) {
    final center = y + slope * (x + width / 2 - 400);
    return {
      'text': text,
      'box': {
        'left': x,
        'top': center - 10,
        'right': x + width,
        'bottom': center + 10,
      },
    };
  }

  const slopes = [0.0, 0.0, 0.0, 0.0, .02, .04, .06, .06, .06, .06];
  final lines = <Map<String, Object>>[];
  lines.add({
    'words': [word('21.11.2026 10:20', 70, 50, 180, 0)],
  });
  for (var index = 0; index < slopes.length; index++) {
    final y = 110.0 + index * 30;
    final slope = slopes[index];
    lines.add({
      'words': [
        word('TEST', 70, y, 60, slope),
        word('FOLDED', 145, y, 80, slope),
        word('ITEM-$index', 240, y, 110, slope),
      ],
    });
    if (missingPrice != index) {
      lines.add({
        'words': [word('1,', 680, y, 20, slope), word('20', 705, y, 25, slope)],
      });
    }
  }
  lines.add({
    'words': [word('YHTEENSÄ', 70, 450, 140, .06)],
  });
  lines.add({
    'words': [word('12,00', 670, 450, 60, .06)],
  });
  if (reverse) {
    lines.setAll(0, lines.reversed.toList());
    for (final line in lines) {
      line['words'] = (line['words'] as List).reversed.toList();
    }
  }
  return {
    'schemaVersion': 1,
    'image': {'width': 800, 'height': 600, 'orientation': 'upright'},
    'blocks': [
      {'lines': lines},
    ],
  };
}

void main() {
  for (final reverse in [false, true]) {
    test('bounded slope oscillation preserves unambiguous rows: $reverse', () {
      final page = oscillatingSlopeReceipt(reverse: reverse);
      final second = page.words.singleWhere((w) => w.text == 'TEST SECOND');
      expect(page.slopeAt(second), closeTo(.005, 1e-10));
      expect(ReceiptBands(page).ambiguous, isEmpty);
      final layout = proposeLayout(page);
      expect(layout.available, isTrue);
      final draft = parseReceipt(
        page,
        itemTop: layout.itemTop!,
        priceColumnLeft: layout.priceColumnLeft!,
      );
      expect(draft.rows.map((r) => (r.name, r.cents.toInt())), [
        ('TEST FIRST', 120),
        ('TEST SECOND', 240),
      ]);
      expect(draft.findings, isEmpty);
      expect(draft.totals.state, TotalState.matched);
      expect(draft.evidenceCoverage!.complete, isTrue);
      expect(
        draft.rowEvidence.expand((row) => row).every(page.words.contains),
        isTrue,
      );
    });
    test(
      'wide oscillation and unstable row membership still abstain: $reverse',
      () {
        for (final page in [
          oscillatingSlopeReceipt(wide: true, reverse: reverse),
          oscillatingSlopeReceipt(competingRow: true, reverse: reverse),
          oscillatingSlopeReceipt(
            competingRow: true,
            competingY: 260,
            reverse: reverse,
          ),
        ]) {
          expect(ReceiptBands(page).ambiguous, isNotEmpty);
          expect(
            proposeLayout(page).issues,
            contains(LayoutIssue.ambiguousColumn),
          );
          final draft = parseReceipt(page, itemTop: 60, priceColumnLeft: 630);
          expect(draft.issues, contains(ParseIssue.ambiguousGeometry));
        }
      },
    );
  }
  test('bounded slope recovery does not use a matching sum', () {
    final page = oscillatingSlopeReceipt(wrongTotal: true);
    final layout = proposeLayout(page);
    final original = proposeLayout(oscillatingSlopeReceipt());
    expect(layout.available, isTrue);
    expect(
      (layout.itemTop, layout.priceColumnLeft),
      (original.itemTop, original.priceColumnLeft),
    );
    final draft = parseReceipt(
      page,
      itemTop: layout.itemTop!,
      priceColumnLeft: layout.priceColumnLeft!,
    );
    expect(draft.totals.state, TotalState.mismatched);
    expect(draft.printedTotal, BigInt.from(999));
    expect(draft.rows.map((r) => r.cents.toInt()), [120, 240]);
  });
  for (final reverse in [false, true]) {
    test(
      'local slopes align folded rows independent of native order: $reverse',
      () {
        final page = OcrPage.fromJson(foldedCapture(reverse: reverse));
        final boxes = page.words.map((w) => w.box).toList();
        final layout = proposeLayout(page);
        expect(layout.available, isTrue);
        final draft = parseReceipt(
          page,
          itemTop: layout.itemTop!,
          priceColumnLeft: layout.priceColumnLeft!,
        );
        expect(draft.rows.map((r) => r.name), [
          for (var index = 0; index < 10; index++) 'TEST FOLDED ITEM-$index',
        ]);
        expect(draft.rows.map((r) => r.cents), everyElement(BigInt.from(120)));
        expect(draft.totals.state, TotalState.matched);
        expect(draft.evidenceCoverage!.complete, isTrue);
        expect(page.words.map((w) => w.box), boxes);
        expect(
          draft.rowEvidence.expand((words) => words).every(page.words.contains),
          isTrue,
        );
      },
    );
  }
  test('local correction cannot borrow an absent product price', () {
    final page = OcrPage.fromJson(foldedCapture(missingPrice: 5));
    final draft = parseReceipt(page, itemTop: 75, priceColumnLeft: 650);
    expect(draft.rows.length, 9);
    expect(draft.totals.difference, BigInt.from(-120));
    expect(draft.notes, contains('TEST FOLDED ITEM-5'));
    expect(draft.issues, contains(ParseIssue.unclassifiedRow));
  });
  test(
    'sparse, duplicated and contradictory observations keep global fallback',
    () {
      final words = [OcrWord('TEST', PixelBox(40, 100, 100, 120))];
      for (final samples in [
        [OcrLineSlope(110, 20, .06), OcrLineSlope(140, 20, .06)],
        [for (var i = 0; i < 6; i++) OcrLineSlope(110, 20, .06)],
        [
          OcrLineSlope(90, 20, -.1),
          OcrLineSlope(110, 20, 0),
          OcrLineSlope(140, 20, .1),
        ],
      ]) {
        final page = OcrPage(
          800,
          600,
          words,
          baselineSlope: .01,
          lineSlopes: samples,
        );
        expect(page.slopeAt(words.single), .01);
      }
      expect(() => OcrLineSlope(110, 20, double.nan), throwsFormatException);
      expect(() => OcrLineSlope(110, 20, .2), throwsFormatException);
    },
  );
  test('nonlinear engine lines do not supply local slopes', () {
    final input = foldedCapture();
    final lines = input['blocks'][0]['lines'] as List;
    for (final line in lines) {
      final words = line['words'] as List;
      if (words.length != 3) continue;
      words[1]['box']['top'] = words[1]['box']['top'] + 20;
      words[1]['box']['bottom'] = words[1]['box']['bottom'] + 20;
    }
    expect(OcrPage.fromJson(input).lineSlopes, isEmpty);
  });
  test('extra price columns and invalid deposit labels remain ambiguous', () {
    for (final label in [
      'PANTTI',
      'OTHER',
      'PANTTI 0,20 EUR BOX',
      'PANTTI 0,20 EUR TÖLKKI 0,30',
    ]) {
      final page = OcrPage(600, 400, [
        OcrWord('20.11.2026', PixelBox(20, 20, 170, 36)),
        OcrWord(label, PixelBox(20, 80, 260, 96)),
        OcrWord('0,20', PixelBox(300, 80, 350, 96)),
        OcrWord('0,80', PixelBox(500, 80, 550, 96)),
        OcrWord('TEST', PixelBox(20, 130, 170, 146)),
        OcrWord('1,60', PixelBox(500, 130, 550, 146)),
        OcrWord('YHTEENSÄ', PixelBox(20, 180, 170, 196)),
        OcrWord('2,40', PixelBox(500, 180, 550, 196)),
      ]);
      expect(proposeLayout(page).issues, contains(LayoutIssue.ambiguousColumn));
    }
  });
  test('flattened comparison captures preserve local observations', () {
    final native = foldedCapture();
    final page = OcrPage.fromJson(native);
    final expected = <String, dynamic>{
      'schemaVersion': 1,
      'date': '21.11.2026 10:20',
      'totalCents': '1200',
      'rows': [
        for (var index = 0; index < 10; index++)
          {
            'name': 'TEST FOLDED ITEM-$index',
            'kind': 'product',
            'cents': '120',
          },
      ],
    };
    final flat = <String, dynamic>{
      'imageWidth': page.width,
      'imageHeight': page.height,
      'baselineSlope': page.baselineSlope,
      'lineSlopes': [
        for (final s in page.lineSlopes)
          {'y': s.y, 'height': s.height, 'slope': s.slope},
      ],
      'words': [
        for (final w in page.words)
          {
            'text': w.text,
            'left': w.box.left,
            'top': w.box.top,
            'right': w.box.right,
            'bottom': w.box.bottom,
          },
      ],
    };
    expect(compareCapture(flat, expected)['automaticPass'], isTrue);
    expect(
      compareCapture(flat, expected)['checks'],
      compareCapture(native, expected)['checks'],
    );
  });
  test(
    'conflicting duplicate baselines are uncertain in either observation order',
    () {
      final word = OcrWord('TEST', PixelBox(40, 100, 100, 120));
      final samples = [
        for (final y in [80.0, 110.0, 140.0]) ...[
          OcrLineSlope(y, 20, .06),
          OcrLineSlope(y, 20, -.06),
        ],
      ];
      for (final observations in [samples, samples.reversed]) {
        final page = OcrPage(800, 600, [word], lineSlopes: observations);
        expect(page.slopeAt(word), 0);
        expect(ReceiptBands(page).ambiguous, [
          [word],
        ]);
      }
    },
  );
}
