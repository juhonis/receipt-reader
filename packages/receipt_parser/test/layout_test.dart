import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

import 'parser_test.dart' show fixture;

ReceiptDraft parse(OcrPage page) =>
    parseReceipt(page, itemTop: 30, priceColumnLeft: 300);

void main() {
  test('wrapped name proposal never silently changes financial rows', () {
    final result = parse(
      fixture([
        ('LONG TEST DESCRIPTION', ''),
        ('CONTINUED', '2,00'),
        ('YHTEENSÄ', '2,00'),
      ]),
    );
    expect(result.wrappedNames.single.rowIndex, 0);
    expect(
      result.wrappedNames.single.proposedName,
      'LONG TEST DESCRIPTION CONTINUED',
    );
    expect(result.rows.single.name, 'CONTINUED');
    expect(result.notes, contains('LONG TEST DESCRIPTION'));
    expect(
      result.issues,
      containsAll([
        ParseIssue.unclassifiedRow,
        ParseIssue.wrappedNameNeedsReview,
      ]),
    );
    expect(result.totals.state, TotalState.matched);
  });

  test(
    'description cannot attach across discount notes or large vertical gaps',
    () {
      final interrupted = parse(
        fixture([
          ('LOOSE NAME', ''),
          ('KAMPANJA', '-0,50'),
          ('PRODUCT', '2,00'),
          ('YHTEENSÄ', '2,00'),
        ]),
      );
      expect(interrupted.wrappedNames, isEmpty);
      final page = fixture([
        ('LOOSE NAME', ''),
        ('PRODUCT', '2,00'),
        ('YHTEENSÄ', '2,00'),
      ]);
      final moved = page.words.map(
        (word) => word.text == 'LOOSE NAME'
            ? OcrWord(word.text, PixelBox(20, 30, 260, 34))
            : word,
      );
      expect(
        parse(OcrPage(page.width, page.height, moved)).wrappedNames,
        isEmpty,
      );
    },
  );
}
