import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

ReceiptDraft promotionDraft({
  String reduction = '-0,40',
  String net = '1,60',
  bool interrupted = false,
  bool gap = false,
}) {
  OcrWord word(String text, double y, {double x = 10}) =>
      OcrWord(text, PixelBox(x, y, x + 170, y + 16));
  return parseReceipt(
    OcrPage(500, 500, [
      word('19.11.2026', 10),
      word('TEST PRODUCT', 70),
      word(net, 70, x: 320),
      if (interrupted) word('UNKNOWN ITEM', 100),
      word('NORM.', 130),
      word('2,00', 130, x: 320),
      if (gap) word('UNKNOWN PRICE', 160),
      word('KAMPANJA', 190),
      word(reduction, 190, x: 320),
      word('YHTEENSÄ', 250),
      word(net, 250, x: 320),
    ]),
    itemTop: 40,
    priceColumnLeft: 300,
  );
}

void main() {
  test(
    'one adjacent normal/campaign pair explains the original net row once',
    () {
      final draft = promotionDraft();
      final p = proposePromotions(draft).single;
      expect(p.productIndex, 0);
      expect(p.normalCents, BigInt.from(200));
      expect(p.reductionCents, BigInt.from(-40));
      expect(p.netCents, BigInt.from(160));
      expect(draft.findings.contains(p.normal), isTrue);
      expect(draft.findings.contains(p.reduction), isTrue);
      expect(draft.rows.length, 1);
      expect(draft.totals.rowSum, BigInt.from(160));
    },
  );
  test(
    'intervening text, contradictions, refunds and positive reductions abstain',
    () {
      for (final draft in [
        promotionDraft(interrupted: true),
        promotionDraft(gap: true),
        promotionDraft(net: '1,70'),
        promotionDraft(net: '-1,60'),
        promotionDraft(reduction: '0,40'),
        promotionDraft(reduction: '-O,40'),
      ]) {
        expect(proposePromotions(draft), isEmpty);
      }
    },
  );
}
