import 'package:receipt_parser/receipt_parser.dart';

/// Invented coordinates and prices: one column drifts gradually across more
/// than two word heights. No private photograph/capture is embedded here.
OcrPage driftingPriceReceipt({
  bool extraPrice = false,
  bool wrongTotal = false,
}) {
  OcrWord word(String text, double x, double y, double width) =>
      OcrWord(text, PixelBox(x, y, x + width, y + 16));
  final names = [
    'TEST COLA 4X0,25L TLK',
    'PANTTI 0,20 EUR TÖLKKI',
    'TEST MILK',
    'TEST BREAD',
    'TEST FRUIT',
    'TEST CHEESE',
    'TEST JUICE',
  ];
  const prices = ['2,40', '0,80', '1,20', '2,00', '1,00', '1,60', '1,00'];
  const edges = [460.0, 466.0, 472.0, 482.0, 492.0, 500.0, 506.0];
  const tops = [100.0, 150.0, 240.0, 310.0, 370.0, 430.0, 490.0];
  return OcrPage(600, 650, [
    word('SYNTHETIC BRANCH', 20, 15, 200),
    word('23.11.2026 09:20', 20, 45, 200),
    for (var i = 0; i < names.length; i++) ...[
      word(names[i], 20, tops[i], 280),
      word(prices[i], edges[i] - 40, tops[i], 40),
    ],
    if (extraPrice) word('9,99', 350, 100, 40),
    word('4 KPL 0,20 EUR/KPL', 30, 180, 330),
    word('2 KPL 0,60 EUR/KPL', 30, 270, 330),
    word('YHTEENSÄ', 20, 560, 160),
    word(wrongTotal ? '99,99' : '10,00', 452, 560, 60),
  ]);
}
