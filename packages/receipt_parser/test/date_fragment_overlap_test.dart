import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

import 'fixtures/return_receipt.dart' as fixture;

void main() {
  test('only tiny overlaps inside a fully parsed date are diagnostic', () {
    for (final overlap in [1.0, 5.0]) {
      final original = fixture.page();
      final page = OcrPage(original.width, original.height, [
        for (final w in original.words)
          if (w.text != '20.11.2026 10:15') w,
        OcrWord('20.', PixelBox(20, 50, 65, 70)),
        OcrWord('11.', PixelBox(65 - overlap, 50, 109 - overlap, 70)),
        OcrWord('2026', PixelBox(109 - overlap, 50, 180, 70)),
      ]);
      final draft = fixture.draft(page);
      expect(draft.date.state, ReceiptDateState.valid);
      expect(
        draft.findings.any((f) => f.issue == ParseIssue.ambiguousGeometry),
        overlap > 2,
      );
      expect(draft.rows.single.cents, BigInt.from(480));
    }
  });
}
