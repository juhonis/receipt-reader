import 'package:receipt_parser/receipt_parser.dart';

// Invented source coordinates, names and values. Alternatives represent another
// actual OCR reading of the same pixels, not inferred financial replacements.
OcrPage reading({
  String? quantity = '2 KPL 0,60 E/KPL',
  String known = '1 KPL 1,40 EUR/KPL',
  String price = '1,20',
  String total = '2,60',
  String date = '20.11.2026',
  String? notice,
  bool unknown = false,
  bool promotion = false,
  double shift = 0,
}) {
  OcrWord w(String t, double x, double y, double width) =>
      OcrWord(t, PixelBox(x, y, x + width, y + 20));
  return OcrPage(600, 600, [
    w(date, 20, 20, 160),
    if (notice != null) w(notice, 20, 80, 400),
    if (unknown) w('UNKNOWN UNPRICED PRODUCT', 20, 105, 300),
    w('TEST JUICE', 20, 130 + shift, 200),
    w(price, 470, 130 + shift, 60),
    if (quantity != null) w(quantity, 20, 160 + shift, 360),
    if (promotion) ...[
      w('NORM.', 20, 200, 100),
      w('1,60', 360, 200, 60),
      w('KAMPANJA', 20, 230, 130),
      w('-0,40', 360, 230, 60),
    ],
    w('TEST BREAD', 20, 300, 200),
    w('1,40', 470, 300, 60),
    w(known, 20, 330, 360),
    w('YHTEENSA', 20, 400, 160),
    w(total, 470, 400, 60),
    w('VISA', 20, 450, 100),
  ]);
}
