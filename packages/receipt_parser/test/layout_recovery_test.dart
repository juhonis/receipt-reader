import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

import 'fixtures/curved_receipt.dart';

void main() {
  test('unique repeated cross-column geometry recovers layout without changing words', () {
    final raw = curvedReceipt();
    final original = OcrPage(
      raw.width,
      raw.height,
      raw.words,
      baselineSlope: raw.baselineSlope,
      lineSlopes: raw.lineSlopes,
      headerReadings: [
        [raw.words.first],
      ],
      alternativeDates: [
        [raw.words.first],
      ],
    );

    expect(proposeLayout(original).available, isFalse);
    final recovered = recoverReceiptAlignment(original)!;
    expect(recovered.words, orderedEquals(original.words));
    expect(recovered.headerReadings, original.headerReadings);
    expect(recovered.alternativeDates, original.alternativeDates);
    for (var i = 0; i < original.words.length; i++)
      expect(recovered.words[i], same(original.words[i]));
    final l = proposeLayout(recovered),
        d = parseReceipt(
          recovered,
          itemTop: l.itemTop!,
          priceColumnLeft: l.priceColumnLeft!,
        );
    expect(d.rows, hasLength(6));
    expect(d.findings, isEmpty);
    expect(d.evidenceCoverage!.complete, isTrue);
    expect(d.rows.map((r) => r.cents), everyElement(BigInt.from(100)));
    expect(d.totals.state, TotalState.matched);
    expect(recoverReceiptAlignment(recovered), isNull);
  });
  test('competing descriptions, clipped evidence, few anchors and omissions abstain', () {
    for (final original in [
      curvedReceipt(ambiguous: true),
      curvedReceipt(clipped: true),
      curvedReceipt(count: 3),
      curvedReceipt(unknownFooter: true),
      curvedReceipt(firstPrice: '1,O0'),
    ]) {
      expect(recoverReceiptAlignment(original), isNull);
    }
  });
  test('a mismatching sum cannot choose or repair the observed prices', () {
    final recovered = recoverReceiptAlignment(
      curvedReceipt(firstPrice: '1,01'),
    )!;
    final l = proposeLayout(recovered),
        d = parseReceipt(
          recovered,
          itemTop: l.itemTop!,
          priceColumnLeft: l.priceColumnLeft!,
        );
    expect(d.rows.first.cents, BigInt.from(101));
    expect(d.printedTotal, BigInt.from(600));
    expect(d.totals.state, TotalState.mismatched);
  });
}
