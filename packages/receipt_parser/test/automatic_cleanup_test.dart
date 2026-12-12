import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

OcrWord word(
  String text,
  double x,
  double y,
  double width, {
  bool clipped = false,
}) => OcrWord(
  text,
  PixelBox(x, y, x + width, y + 20),
  sourceBox: clipped
      ? (left: x, top: y, right: x + width, bottom: y + 21)
      : null,
);
ReceiptDraft promotion({
  String reduction = '-0,40',
  String net = '1,60',
  bool unknown = false,
  bool clipped = false,
  bool quantityMismatch = false,
}) => parseReceipt(
  OcrPage(800, 500, [
    word('20.11.2026', 20, 10, 140),
    word('TEST FOOD', 20, 80, 150),
    word(net, 650, 80, 60),
    word(
      quantityMismatch ? '2 KPL 0,85 EUR/KPL' : '2 KPL 0,80 EUR/KPL',
      20,
      110,
      400,
    ),
    if (unknown) word('UNKNOWN ITEM', 20, 140, 150),
    word('NORM.', 40, unknown ? 170 : 140, 100),
    word('2,00', 520, unknown ? 170 : 140, 60, clipped: clipped),
    word('KAMPANJA', 40, unknown ? 200 : 170, 120),
    word(reduction, 520, unknown ? 200 : 170, 60),
    word('YHTEENSÄ', 20, 240, 150),
    word(net, 650, 240, 60),
  ]),
  itemTop: 50,
  priceColumnLeft: 620,
);
ReceiptDraft overlap({
  double width = 101,
  String first = 'SWEET',
  String second = 'BAG',
  bool clipped = false,
}) => parseReceipt(
  OcrPage(800, 400, [
    word('20.11.2026', 20, 10, 140),
    word('TEST', 20, 80, 70),
    word(first, 110, 80, width),
    word(second, 210, 80, 100, clipped: clipped),
    word('1,60', 650, 80, 60),
    word('YHTEENSÄ', 20, 140, 150),
    word('1,60', 650, 140, 60),
  ]),
  itemTop: 50,
  priceColumnLeft: 620,
);
void main() {
  test('only a complete bonus footer variant after the total accounts for those words', () {
    ReceiptDraft footer(String label) {
      final p = overlap().parseContext!.page;
      return parseReceipt(
        OcrPage(800, 400, [
          ...p.words,
          word(label, 20, 200, 500),
          word('1,60', 650, 200, 60),
          word('VISA', 20, 240, 100),
          word('1,60', 650, 240, 60),
        ]),
        itemTop: 50,
        priceColumnLeft: 620,
      );
    }

    final d = footer('5ONUSTA KERRYTTAÄVÄT OSTOT');
    expect(d.evidenceCoverage!.complete, isTrue);
    expect(d.rows, hasLength(1));
    expect(d.rows.single.cents, BigInt.from(160));
    expect(
      footer('SONUSTA KERRYTTAVAT OSTOT').evidenceCoverage!.complete,
      isTrue,
    );
    for (final text in [
      'SONUSTA UNKNOWN',
      '5ONUSTA',
      '5ONUSTA UNKNOWN ITEM',
      'UNKNOWN KERRYTTÄVÄT OSTOT',
    ])
      expect(footer(text).evidenceCoverage!.complete, isFalse);
  });
  test(
    'only complete quantity unit notation accepts E/slash or a final period',
    () {
      ReceiptDraft quantity(String text) => parseReceipt(
        OcrPage(800, 400, [
          word('20.11.2026', 20, 10, 140),
          word('TEST FOOD', 20, 80, 150),
          word('1,60', 650, 80, 60),
          word(text, 20, 110, 400),
          word('YHTEENSÄ', 20, 170, 150),
          word('1,60', 650, 170, 60),
        ]),
        itemTop: 50,
        priceColumnLeft: 620,
      );
      expect(quantity('2 KPL U,80 €/KPL').findings, isNotEmpty);
      expect(quantity('2 KG 0,80 CKPL').findings, isNotEmpty);
      expect(
        quantity('2 KPL 0,90 €/XPL').issues,
        contains(ParseIssue.quantityMismatch),
      );
      for (final text in [
        '2 KPL 0,80 E/KPL',
        '2 KPL 0,80 €/KPL.',
        '2 KPL 0,80 CKPL',
        '2 KPL 0,80 €/XPL',
      ]) {
        final d = quantity(text);
        expect(d.rows.single.quantityMatches, isTrue);
        expect(d.findings, isEmpty);
        expect(
          d.diagnostics.any((f) => f.issue == ParseIssue.normalizedOcrAmount),
          isTrue,
        );
        expect(d.rowEvidence.single.any((w) => w.text == text), isTrue);
      }
      for (final text in [
        '2 KPL 0,80 E /KPL',
        '2 KPL 0,80 C/KPL',
        '2 KPL 0,80 6/KPL',
        '2 KPL O,80 E/KPL',
      ])
        expect(quantity(text).findings, isNotEmpty);
      expect(
        quantity('2 KPL 0,85 E/KPL').findings
            .any((f) => f.issue == ParseIssue.quantityMismatch),
        isTrue,
      );
      expect(parseCents('1,60 E'), isNull);
    },
  );
  test(
    'complete adjacent signed explanations become source-backed diagnostics',
    () {
      final d = promotion();
      expect(d.findings, isEmpty);
      expect(
        d.diagnostics.where(
          (f) => f.discountKind == DiscountFindingKind.explanatoryPrice,
        ),
        hasLength(2),
      );
      expect(d.rows.single.cents, BigInt.from(160));
      expect(d.rows.single.quantityMatches, isTrue);
      expect(d.evidenceCoverage!.complete, isTrue);
      expect(d.notes, contains('KAMPANJA -0,40'));
    },
  );
  test('unsigned, contradictory, interrupted, clipped and mismatched explanations stay reviewable', () {
    for (final d in [
      promotion(reduction: '0,40'),
      promotion(net: '1,70'),
      promotion(unknown: true),
      promotion(clipped: true),
      promotion(quantityMismatch: true),
    ]) {
      expect(
        d.findings.where(
          (f) => f.discountKind == DiscountFindingKind.explanatoryPrice,
        ),
        hasLength(2),
      );
    }
  });
  test(
    'only a small alphabetic overlap in a complete posted row is harmless',
    () {
      final d = overlap();
      expect(d.findings, isEmpty);
      expect(
        d.diagnostics.single.geometryKind,
        GeometryFindingKind.wordOverlap,
      );
      expect(d.rows.single.name, 'TEST SWEET BAG');
      expect(d.rows.single.cents, BigInt.from(160));
      expect(d.evidenceCoverage!.complete, isTrue);
      for (final d in [
        overlap(width: 104),
        overlap(first: 'SWEET2'),
        overlap(second: '3BAG'),
        overlap(clipped: true),
      ]) {
        expect(
          d.findings.where(
            (f) => f.geometryKind == GeometryFindingKind.wordOverlap,
          ),
          isNotEmpty,
        );
      }
    },
  );
}
