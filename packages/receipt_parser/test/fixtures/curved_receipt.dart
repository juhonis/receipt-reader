import 'package:receipt_parser/receipt_parser.dart';

/// Invented geometry: text is horizontal within each column, while the first
/// three prices sit slightly higher than their descriptions across the paper.
OcrPage curvedReceipt({
  int count = 6,
  bool ambiguous = false,
  bool clipped = false,
  String firstPrice = '1,00',
  bool unknownFooter = false,
}) {
  OcrWord word(
    String text,
    double x,
    double y,
    double width, {
    bool edge = false,
  }) => OcrWord(
    text,
    PixelBox(x, y, x + width, y + 20),
    sourceBox: edge
        ? (left: x, top: y, right: x + width, bottom: y + 21)
        : null,
  );
  return OcrPage(800, 600, [
    word('20.11.2026', 20, 30, 140),
    if (ambiguous) word('UNKNOWN ITEM', 20, 80, 150),
    for (var i = 0; i < count; i++) ...[
      word('TEST FOOD $i', 20, 100 + i * 40, 180, edge: clipped && i == 0),
      word(
        i == 0 ? firstPrice : '1,00',
        650,
        100 + i * 40 - (i < 3 ? 10 : 0),
        60,
      ),
    ],
    word('YHTEENSÄ', 20, 380, 150),
    word('$count,00', 650, 380, 60),
    if (unknownFooter) word('UNKNOWN POST TOTAL', 20, 410, 300),
    word('VISA', 20, 450, 80),
    word('$count,00', 650, 450, 60),
  ]);
}
