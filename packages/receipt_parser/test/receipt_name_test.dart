import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

void main() {
  test(
    'known Finnish glyph repairs preserve foreign names and package digits',
    () {
      expect(
        cleanOcrReceiptName('Nenãliina silkinpehmeă'),
        'NENÄLIINA SILKINPEHMEÄ',
      );
      expect(cleanOcrReceiptName('SÃHKÕLAMPPU 0,359L'), 'SÄHKÖLAMPPU 0,359L');
      expect(
        cleanOcrReceiptName('pantti O, 15 EUR TỜLKKI'),
        'PANTTI O, 15 EUR TÖLKKI',
      );
      expect(
        cleanOcrReceiptName('SÃO AÇAÍ CRÈME ÅLAND OAT'),
        'SÃO AÇAÍ CRÈME ÅLAND OAT',
      );
      expect(cleanOcrReceiptName('unknown Ã Ò 1,0I'), 'UNKNOWN Ã Ò 1,0I');
      expect(cleanOcrReceiptName('TÕLKKI BRAND'), 'TÕLKKI BRAND');
      expect(cleanOcrReceiptName('ruokaso0da 500g'), 'RUOKASOODA 500G');
      expect(cleanOcrReceiptName('VAKIVIINAETIKKA'), 'VÄKIVIINAETIKKA');
      expect(cleanOcrReceiptName('TEST0DA 1000'), 'TEST0DA 1000');
    },
  );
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
