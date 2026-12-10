import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

// Invented engine output. No receipt image or private coordinates are retained.
Map<String, dynamic> edgeReceipt({String edge = 'footer'}) {
  Map<String, Object> word(
    String text,
    int x,
    int y,
    int width, {
    int h = 20,
  }) => {
    'text': text,
    'box': {'left': x, 'top': y, 'right': x + width, 'bottom': y + h},
  };
  final words = [
    word('20.11.2026', 20, edge == 'header' ? -4 : 15, 140),
    if (edge == 'notice')
      word('ASIAKASOMISTAJAN EDUT ON HUOMIOITU.', -4, 45, 390),
    word('TEST FIRST', edge == 'product' ? -4 : 20, 70, 160),
    word('1,20', 450, 70, 50),
    word('TEST SECOND', 20, 120, 160),
    word('2,40', 450, 120, 50),
    word('YHTEENSA', 20, 170, 140),
    word(
      '3,60',
      edge.startsWith('total') ? 570 : 450,
      edge == 'total-offset' ? 176 : 170,
      50,
    ),
    word('VISA', 20, 220, 100),
    word('PAYMENT DETAIL', 20, 286, 180),
  ];
  return {
    'schemaVersion': 1,
    'image': {'width': 600, 'height': 300, 'orientation': 'upright'},
    'blocks': [
      {
        'lines': [
          for (final w in words)
            {
              'words': [w],
            },
        ],
      },
    ],
  };
}

void main() {
  test(
    'native clipping preserves the original rectangle and anchored footer',
    () {
      final raw = edgeReceipt();
      expect(() => OcrPage.fromJson(raw), throwsFormatException);
      final page = OcrPage.fromJson(raw, clipToImage: true);
      final footer = page.words.last;
      expect(footer.text, 'PAYMENT DETAIL');
      expect(footer.box.bottom, 300);
      expect(footer.sourceBox!.bottom, 306);
      expect(raw['blocks'][0]['lines'].last['words'][0]['box']['bottom'], 306);
      final layout = proposeLayout(page);
      expect(layout.available, isTrue);
      final draft = parseReceipt(
        page,
        itemTop: layout.itemTop!,
        priceColumnLeft: layout.priceColumnLeft!,
      );
      expect(draft.rows.map((r) => r.cents.toInt()), [120, 240]);
      expect(draft.totals.state, TotalState.matched);
      expect(draft.findings, isEmpty);
      expect(draft.evidenceCoverage!.complete, isTrue);
    },
  );
  for (final section in [
    'header',
    'notice',
    'product',
    'total',
    'total-offset',
  ]) {
    test('clipped $section evidence cannot pass as automatic geometry', () {
      final page = OcrPage.fromJson(
        edgeReceipt(edge: section),
        clipToImage: true,
      );
      expect(proposeLayout(page).issues, contains(LayoutIssue.ambiguousColumn));
      final draft = parseReceipt(page, itemTop: 45, priceColumnLeft: 440);
      expect(
        draft.findings.any(
          (f) => f.geometryKind == GeometryFindingKind.imageEdge,
        ),
        isTrue,
      );
      expect(
        reviewFindingsForDraft(
          draft,
          streamlined: true,
        ).any((f) => f.geometryKind == GeometryFindingKind.imageEdge),
        isTrue,
      );
      expect(draft.evidenceCoverage!.complete, isTrue);
    });
  }
  test('unanchored footer clipping still requires review', () {
    final raw = edgeReceipt();
    (raw['blocks'][0]['lines'] as List).removeWhere(
      (line) => ['YHTEENSA', '3,60'].contains(line['words'][0]['text']),
    );
    final page = OcrPage.fromJson(raw, clipToImage: true);
    final draft = parseReceipt(page, itemTop: 45, priceColumnLeft: 440);
    expect(draft.issues, contains(ParseIssue.missingTotal));
    expect(
      draft.findings.any(
        (f) => f.geometryKind == GeometryFindingKind.imageEdge,
      ),
      isTrue,
    );
  });
  test(
    'clipping cannot admit empty, reversed, wholly outside or nonfinite boxes',
    () {
      for (final b in [
        {'left': 10, 'top': 310, 'right': 50, 'bottom': 330},
        {'left': 10, 'top': 20, 'right': 10, 'bottom': 30},
        {'left': 40, 'top': 20, 'right': 10, 'bottom': 30},
        {'left': double.nan, 'top': 20, 'right': 50, 'bottom': 30},
      ]) {
        final raw = edgeReceipt();
        raw['blocks'][0]['lines'].last['words'][0]['box'] = b;
        expect(
          () => OcrPage.fromJson(raw, clipToImage: true),
          throwsFormatException,
        );
      }
    },
  );
}
