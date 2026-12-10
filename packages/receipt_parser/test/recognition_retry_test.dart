import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

import 'fixtures/recognition_retry.dart';

void main() {
  test('a branch letter alternative requires observed header pixels and preserves both readings', () {
    OcrPage header(
      String name, {
      bool changedPrice = false,
      bool clipped = false,
      double shift = 0,
      bool metadata = false,
    }) {
      final p = reading(
        quantity: '2 KPL 0,60 EUR/KPL',
        price: changedPrice ? '1,30' : '1,20',
        total: changedPrice ? '2,70' : '2,60',
      );
      return OcrPage(600, 600, [
        OcrWord(
          name,
          PixelBox(20 + shift, 0, 300 + shift, 16),
          sourceBox: clipped
              ? (left: 20, top: -1, right: 300, bottom: 16)
              : null,
        ),
        if (metadata) ...[
          OcrWord('PUH:', PixelBox(320, 0, 360, 16)),
          OcrWord('1234567', PixelBox(380, 0, 460, 16)),
        ],
        ...p.words,
      ]);
    }

    final original = header('TEST MARKET N0RTH');
    expect(needsReceiptRecognitionRetry(original), isTrue);
    final result = recoverReceiptRecognition(
      original,
      header('TEST MARKET NORTH', changedPrice: true),
    )!;
    expect(result.words, orderedEquals(original.words));
    expect(result.headerReadings.single.single.text, 'TEST MARKET NORTH');
    final layout = proposeLayout(result);
    final d = parseReceipt(
      result,
      itemTop: layout.itemTop!,
      priceColumnLeft: layout.priceColumnLeft!,
    );
    expect(
      d.branchCandidates.map((b) => b.name),
      containsAll(['TEST MARKET N0RTH', 'TEST MARKET NORTH']),
    );
    expect(d.rows.first.cents, BigInt.from(120));
    expect(
      recoverReceiptRecognition(original, header('TEST MARKET SOUTH')),
      isNull,
    );
    expect(
      recoverReceiptRecognition(
        original,
        header('TEST MARKET NORTH', clipped: true),
      ),
      isNull,
    );
    expect(needsReceiptRecognitionRetry(header('TEST MARKET 20')), isFalse);
    final metadataResult = recoverReceiptRecognition(
      header('TEST MARKET N0RTH,', metadata: true),
      header('TEST MARKET NORTH,', metadata: true),
    )!;
    final ml = proposeLayout(metadataResult);
    expect(
      parseReceipt(
        metadataResult,
        itemTop: ml.itemTop!,
        priceColumnLeft: ml.priceColumnLeft!,
      ).branchCandidates.map((b) => b.name),
      contains('TEST MARKET NORTH'),
    );
    expect(
      recoverReceiptRecognition(
        original,
        header('TEST MARKET NORTH', shift: 200),
      ),
      isNull,
    );
  });
  test('a second reading can resolve a quantity without changing original evidence', () {
    for (final original in [reading(), reading(quantity: 'KPL 0,60 C/KPL')]) {
      final candidate = reading(quantity: '2 KPL 0,60 EUR/KPL');
      expect(needsReceiptRecognitionRetry(original), isTrue);
      expect(receiptRecognitionImproves(original, candidate), isTrue);
      expect(original.words.any((w) => w.text.endsWith('C/KPL')), isTrue);
    }
    expect(
      needsReceiptRecognitionRetry(reading(quantity: '2 KPL 0,60 EUR/KPL')),
      isFalse,
    );
  });
  test(
    'only an unresolved band is replaced; valid name words stay identical',
    () {
      final original = reading();
      final alternate = OcrPage(600, 600, [
        for (final w in reading(quantity: '2 KPL 0,60 EUR/KPL').words)
          w.text == 'TEST JUICE' ? OcrWord('TEST WRONG 0,359L', w.box) : w,
      ]);
      final result = recoverReceiptRecognition(original, alternate)!;
      final name = original.words.singleWhere((w) => w.text == 'TEST JUICE');
      expect(result.words, contains(same(name)));
      expect(result.words.any((w) => w.text == 'TEST WRONG 0,359L'), isFalse);
      expect(result.words.any((w) => w.text == '2 KPL 0,60 EUR/KPL'), isTrue);
      expect(original.words.any((w) => w.text == '2 KPL 0,60 C/KPL'), isTrue);
    },
  );
  test(
    'retry selection cannot use matching totals to repair or replace facts',
    () {
      final original = reading();
      for (final candidate in [
        reading(quantity: '2 KPL 0,65 EUR/KPL', price: '1,30', total: '2,70'),
        reading(quantity: '3 KPL 0,40 EUR/KPL'),
        reading(quantity: '2 KPL 0,60 EUR/KPL', known: '2 KPL 0,70 EUR/KPL'),
        reading(quantity: '2 KPL 0,60 EUR/KPL', date: '21.11.2026'),
        reading(quantity: '2 KPL 0,60 EUR/KPL', shift: 25),
        reading(quantity: null),
        OcrPage(600, 600, [
          for (final w in reading(quantity: '2 KPL 0,60 EUR/KPL').words)
            w.text == 'TEST JUICE'
                ? OcrWord('TEST', PixelBox(20, 130, 40, 150))
                : w,
        ]),
      ])
        expect(receiptRecognitionImproves(original, candidate), isFalse);
    },
  );
  test(
    'unknown products and unresolved price explanations cannot disappear',
    () {
      expect(needsReceiptRecognitionRetry(reading(unknown: true)), isFalse);
      expect(
        receiptRecognitionImproves(
          reading(unknown: true),
          reading(quantity: '2 KPL 0,60 EUR/KPL'),
        ),
        isFalse,
      );
      expect(
        receiptRecognitionImproves(
          reading(promotion: true),
          reading(quantity: '2 KPL 0,60 EUR/KPL'),
        ),
        isFalse,
      );
      expect(
        receiptRecognitionImproves(
          reading(promotion: true),
          reading(quantity: '2 KPL 0,60 EUR/KPL', promotion: true),
        ),
        isTrue,
      );
    },
  );
  test('a damaged notice must be reread completely rather than omitted', () {
    final original = reading(notice: 'ASIAKASOMISTAJAN EDUT ON HOMIOI TU.');
    expect(
      receiptRecognitionImproves(
        original,
        reading(quantity: '2 KPL 0,60 EUR/KPL'),
      ),
      isFalse,
    );
    expect(
      receiptRecognitionImproves(
        original,
        reading(notice: 'ASIAKASOMISTAJAN EDUT ON HUOMIOITU.'),
      ),
      isTrue,
    );
  });
  test('a retry cannot lose an already supported deposit relationship', () {
    OcrPage withDeposit({required bool candidate}) {
      final base = reading(
        quantity: candidate ? '2 KPL 0,60 EUR/KPL' : '2 KPL 0,60 C/KPL',
      );
      OcrWord word(String text, double x, double y, double width) =>
          OcrWord(text, PixelBox(x, y, x + width, y + 20));
      return OcrPage(600, 600, [
        for (final w in base.words)
          if (w.text == 'TEST BREAD')
            OcrWord(
              candidate ? 'TEST FOOD 0,25L TLK' : 'TEST DRINK 0,25L TLK',
              w.box,
            )
          else if (w.text == 'YHTEENSA')
            word(w.text, 20, 420, 160)
          else if (w.text == '2,60')
            word('2,80', 470, 420, 60)
          else
            w,
        word('PANTTI 0,20 EUR TOLKKI', 20, 360, 360),
        word('0,20', 470, 360, 60),
        word('1 KPL 0,20 EUR/KPL', 20, 385, 360),
      ]);
    }

    final original = withDeposit(candidate: false),
        candidate = withDeposit(candidate: true);
    expect(needsReceiptRecognitionRetry(original), isTrue);
    expect(receiptRecognitionImproves(original, candidate), isFalse);
  });
}
