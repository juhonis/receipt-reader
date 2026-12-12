import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

void main() {
  ReceiptDraft draft({
    bool leading = true,
    bool date = true,
    String notice = 'ASIAKASOMISTAJAN edut on huomioltu.',
  }) {
    OcrWord word(String text, double y, {double x = 10}) =>
        OcrWord(text, PixelBox(x, y, x + 170, y + 16));
    return parseReceipt(
      OcrPage(500, 500, [
        if (date) word('19.11.2026', 10),
        if (!leading) ...[word('FIRST', 55), word('1,00', 55, x: 320)],
        word(notice, 85),
        word('TEST PRODUCT', 120),
        word('1,00', 120, x: 320),
        word('YHTEENSÄ', 180),
        word(leading ? '1,00' : '2,00', 180, x: 320),
      ]),
      itemTop: 40,
      priceColumnLeft: 300,
    );
  }

  test(
    'leading complete notice with a bounded glyph confusion is header only',
    () {
      final result = draft();
      expect(
        draft(notice: 'ASIAKASOMISTAJAN edut on huoniol tu.').findings,
        isEmpty,
      );
      expect(result.rows.single.name, 'TEST PRODUCT');
      expect(result.findings, isEmpty);
      expect(result.wrappedNames, isEmpty);
      expect(result.evidenceCoverage!.complete, isTrue);
    },
  );
  test('unknown, priced, interrupted or date-less notices stay reviewable', () {
    for (final result in [
      draft(leading: false),
      draft(date: false),
      draft(notice: 'ASIAKASOMISTAJAN TEST PRODUCT'),
      draft(notice: 'ASIAKASOMISTAJAN EDUT ON HUOMIOLTU 1,00'),
    ]) {
      expect(result.findings, isNotEmpty);
    }
  });
}
