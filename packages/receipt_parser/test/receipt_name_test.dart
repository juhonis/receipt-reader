import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

void main() {
  test(
    'receipt casing preserves diacritics, numeric tokens and punctuation',
    () {
      expect(receiptItemName('  tEst\t maito  6x0,33l '), 'TEST MAITO 6X0,33L');
      expect(receiptItemName('ä ö å São açaí crème'), 'Ä Ö Å SÃO AÇAÍ CRÈME');
      expect(receiptItemName('Test -0,15 € 1.234567'), 'TEST -0,15 € 1.234567');
      expect(
        receiptItemName(receiptItemName('mixed Case')),
        receiptItemName('mixed Case'),
      );
    },
  );
}
