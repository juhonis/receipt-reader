import 'package:receipt_parser/receipt_parser.dart';

OcrWord w(String t, double x, double y, double width, {double h = 20}) =>
    OcrWord(t, PixelBox(x, y, x + width, y + h));
OcrPage page({
  String notice = 'ASTAKASOMISTAJAN EDUT ON HUOMIOITU.',
  String unit = 'KPL.',
  bool returned = false,
  bool sign = true,
}) => OcrPage(900, 600, [
  w('TEST SHOP,', 20, 10, 130),
  w('PÜH:', 170, 10, 60),
  w('1234567', 250, 10, 120),
  w('20.11.2026 10:15', 20, 50, 250),
  if (!returned) w(notice, 20, 90, 600),
  if (returned) w('PALAUTUS:', 20, 120, 150),
  w(returned ? 'PULLOPANTTI 2' : 'TEST FOOD', 20, 160, 250),
  w(returned ? (sign ? '-4,80' : '4,80') : '4,80', 750, 160, 80),
  w('${returned && sign ? '-2' : '2'} $unit 2,40 EUR/KPL', 20, 195, 500),
  w('YHTEENSĀ', 20, 250, 180),
  w(returned && sign ? '-4,80' : '4,80', 750, 250, 80),
  if (returned) w('PALAUTUS:', 20, 290, 150),
  w('KÄTEINEN', 20, 320, 150),
  w(returned && sign ? '-4,80' : '4,80', 750, 320, 80),
]);
ReceiptDraft draft(OcrPage p) =>
    parseReceipt(p, itemTop: 80, priceColumnLeft: 700);
