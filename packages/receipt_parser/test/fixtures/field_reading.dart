import 'package:receipt_parser/receipt_parser.dart';

OcrPage reading({String price = '8 18'}) {
  OcrWord w(String t, double x, double y, double width) =>
      OcrWord(t, PixelBox(x, y, x + width, y + 20));
  return OcrPage(600, 600, [
    w('20.11.2026', 20, 20, 150),
    w('TEST FISH', 20, 100, 150),
    w(price, 470, 100, 60),
    w('2 KPL 4,09 EUR/KPL', 20, 130, 350),
    w('TEST BREAD', 20, 220, 150),
    w('1,40', 470, 220, 60),
    w('1 KPL 1,40 EUR/KPL', 20, 250, 350),
    w('TEST APPLE', 20, 300, 150),
    w('2,00', 470, 300, 60),
    w('YHTEENSÄ', 20, 420, 150),
    w('11,58', 470, 420, 60),
  ]);
}

ReceiptDraft draft(OcrPage p) {
  final l = proposeLayout(p);
  return parseReceipt(
    p,
    itemTop: l.itemTop!,
    priceColumnLeft: l.priceColumnLeft!,
  );
}
