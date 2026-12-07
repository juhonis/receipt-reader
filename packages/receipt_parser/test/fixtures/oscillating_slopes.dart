import 'package:receipt_parser/receipt_parser.dart';

// Invented geometry: the fifth nearest slope observation switches as a word is
// projected across the midpoint between two neighbourhoods. No private data.
OcrPage oscillatingSlopeReceipt({
  bool wide = false,
  bool competingRow = false,
  double competingY = 261,
  bool reverse = false,
  bool wrongTotal = false,
}) {
  OcrWord word(String text, double x, double y, double width) =>
      OcrWord(text, PixelBox(x, y - 10, x + width, y + 10));
  final high = wide ? .03 : .01;
  final words = [
    word('20.11.2026 10:15', 40, 40, 180),
    word('TEST FIRST', 80, 110 - (high + .01) * 245, 150),
    word('1,20', 650, 110 + (high + .01) * 280, 60),
    word('TEST SECOND', 80, 250, 80),
    word('2,40', 650, 251, 60),
    if (competingRow) word('OTHER', 300, competingY, 70),
    word('YHTEENSA', 40, 430, 150),
    word(wrongTotal ? '9,99' : '3,60', 650, 430, 60),
  ];
  final samples = [
    OcrLineSlope(160, 20, high + .01),
    OcrLineSlope(205, 20, high + .01),
    OcrLineSlope(225, 20, high),
    OcrLineSlope(280, 20, 0),
    OcrLineSlope(300, 20, -.01),
    OcrLineSlope(344, 20, -.01),
  ];
  return OcrPage(
    800,
    500,
    reverse ? words.reversed : words,
    baselineSlope: .005,
    lineSlopes: reverse ? samples.reversed : samples,
  );
}
