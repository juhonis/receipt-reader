import 'package:receipt_parser/receipt_parser.dart';

/// Invented text, values and geometry. No private receipt facts select parsing.
OcrPage retailReceipt({
  String quantity = '2 @ 3,60',
  String display = '7,20',
  String paid = '7,20',
  String date = '20/11/2026',
  String? alternateDate = '20/11/2026',
  bool unknownBody = false,
  bool extraTotal = false,
  bool saving = true,
  bool title = true,
}) {
  OcrWord w(String t, double x, double y, double width, {double h = 20}) =>
      OcrWord(t, PixelBox(x, y, x + width, y + h));
  return OcrPage(
    800,
    650,
    [
      w('o', 20, 10, 60, h: 60),
      w('TEST', 100, 10, 140, h: 60),
      w('HARDWARE', 260, 10, 260, h: 60),
      if (title) w('KASSAKUITTI', 20, 110, 200),
      w('e', 10, 170, 10),
      w('12-3456', 40, 170, 110),
      w('TEST LADLE', 280, 170, 200),
      w(quantity, 280, 200, 200),
      w('7,20', 650, 200, 60),
      if (saving) w('(Kampanjasäästö 1,20)', 30, 235, 400),
      if (unknownBody) w('UNKNOWN UNPRICED ITEM', 30, 250, 450, h: 10),
      w('Tuotteita', 30, 275, 100),
      w('kpl:', 150, 275, 40),
      w('2', 210, 275, 15),
      w('Yhteensä', 30, 315, 150),
      w(display, 650, 335, 60),
      if (extraTotal) w('0,10', 650, 360, 60, h: 10),
      w('VISA', 30, 400, 80),
      w(paid, 650, 400, 60),
      w(date, 30, 460, 140),
      w('10:15', 200, 460, 60),
      w('EUR', 30, 520, 60),
      w(paid, 650, 520, 60),
    ],
    alternativeDates: alternateDate == null
        ? []
        : [
            [w(alternateDate, 30, 460, 140), w('10:15', 200, 460, 60)],
          ],
  );
}
