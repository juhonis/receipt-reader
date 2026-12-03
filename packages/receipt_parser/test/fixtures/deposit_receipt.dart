import 'package:receipt_parser/receipt_parser.dart';

// Entirely invented receipt, shared by parser and native/widget review checks.
OcrPage depositReceipt({
  String product = 'TEST DRINK 0,25L TLK',
  String productQuantity = '4 KPL 0,40 EUR/KPL',
  String deposit = 'PANTTI 0,20 EUR TÖLKKI',
  String depositQuantity = '4 KPL 0,20 EUR/KPL',
  String depositAmount = '0,80',
  bool interrupted = false,
}) {
  OcrWord word(String text, double x, double y, double width) =>
      OcrWord(text, PixelBox(x, y, x + width, y + 16));
  return OcrPage(600, 650, [
    word('SYNTHETIC BRANCH', 20, 15, 200),
    word('20.11.2026 09:20', 20, 45, 200),
    word(product, 20, 100, 320),
    word('1,60', 500, 100, 50),
    if (productQuantity.isNotEmpty) word(productQuantity, 30, 130, 340),
    if (interrupted) word('UNKNOWN UNPRICED ITEM', 20, 152, 300),
    word(deposit, 20, 175, 320),
    word(depositAmount, 500, 175, 50),
    word(depositQuantity, 30, 205, 340),
    word('TEST COLA 3X0,25L TLK', 20, 270, 320),
    word('1,50', 500, 270, 50),
    word('PANTTI 0,20 EUR TOLKKI', 20, 310, 320),
    word('0,60', 500, 310, 50),
    word('3 KPL 0,20 EUR/KPL', 30, 340, 340),
    word('TEST FOOD', 20, 400, 200),
    word('2,00', 500, 400, 50),
    word('YHTEENSÄ', 20, 470, 160),
    word('6,50', 500, 470, 50),
  ]);
}

ReceiptDraft depositDraft([OcrPage? page]) =>
    parseReceipt(page ?? depositReceipt(), itemTop: 80, priceColumnLeft: 470);
