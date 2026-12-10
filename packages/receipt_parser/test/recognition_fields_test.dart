import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

import 'fixtures/field_reading.dart';

void main() {
  test('an actual separator reread fills the unresolved row and preserves every known word', () {
    final original = reading(), before = draft(original);
    expect(before.rows, hasLength(2));
    expect(needsReceiptFieldRetry(original), isTrue);
    expect(receiptFieldRegion(original), isNotNull);
    final region = OcrPage(600, 600, [
      OcrWord('8.18', PixelBox(470, 100, 530, 120)),
      OcrWord('6,60', PixelBox(470, 220, 530, 240)),
    ]);
    final result = recoverReceiptFields(original, region)!;
    final after = draft(result);
    expect(after.rows, hasLength(3));
    expect(after.rows.first.cents, BigInt.from(818));
    expect(after.rows.first.quantityMatches, isTrue);
    expect(after.findings, isEmpty);
    expect(after.evidenceCoverage!.complete, isTrue);
    expect(after.rows[1].cents, BigInt.from(140));
    for (final word in original.words.where((w) => w.text != '8 18'))
      expect(result.words, contains(same(word)));
  });
  test(
    'changed digits, signs and competing rereads cannot supply the price',
    () {
      final original = reading();
      for (final text in ['8.19', '-8.18', '818.00', '8 18'])
        expect(
          recoverReceiptFields(
            original,
            OcrPage(600, 600, [OcrWord(text, PixelBox(470, 100, 530, 120))]),
          ),
          isNull,
        );
      expect(
        recoverReceiptFields(
          original,
          OcrPage(600, 600, [
            OcrWord('8.18', PixelBox(470, 100, 530, 120)),
            OcrWord('8.18', PixelBox(470, 110, 530, 130)),
          ]),
        ),
        isNull,
      );
    },
  );
}
