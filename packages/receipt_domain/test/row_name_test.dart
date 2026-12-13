import 'dart:convert';

import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  final head = RevisionId(id(70), BigInt.one);
  final link = ReceiptProductLink(id: id(80), storeId: id(2), revision: head);
  final base = command(
    receipt(
      items: [
        row(product: link),
        row(number: 4),
      ],
      total: BigInt.from(400),
    ),
  ).document;
  ReceiptDocument rename(
    ReceiptDocument document,
    String name, {
    int number = 3,
  }) => ReviewedReceipt.rowName(
    base: document,
    expectedHead: head,
    rowId: id(number),
    name: name,
    mutationId: id(5),
    reviewedAtMs: BigInt.one,
    appVersion: 'test',
  ).document;
  final invalid = throwsA(isA<ReceiptDataException>());

  test('successive corrections preserve original text and pinned links', () {
    final first = rename(base, 'Milk');
    final next = ReceiptDocumentCodec.decode(
      ReceiptDocumentCodec.encode(rename(first, 'Milk 1 L')),
    );
    validateProductRowRevision(first, base);
    validateProductRowRevision(next, first);
    expect(next.review, isA<RowNameReviewRecord>());
    expect(next.review.reviewedRowIds, [id(3)]);
    expect(next.snapshot.items.first.rawName, base.snapshot.items.first.name);
    expect(next.snapshot.items.first.product!.revision, head);
    expect(() => validateProductRowRevision(next, base), invalid);
    expect(() => validateProductRowRevision(next, null), invalid);
  });

  test('rejects invalid names, unchanged, absent and non-product rows', () {
    for (final name in ['', ' ', ' Milk', base.snapshot.items.first.name]) {
      expect(() => rename(base, name), invalid);
    }
    expect(() => rename(base, 'Milk', number: 9), invalid);
    final deposit = command(receipt(items: [row(kind: LineKind.deposit)]))
        .document;
    expect(() => rename(deposit, 'Milk'), invalid);
  });

  for (final field in [
    'amount',
    'link',
    'raw',
    'other',
    'reviewed',
    'source',
  ]) {
    test('replay rejects forged $field', () {
      final json = jsonDecode(
        ReceiptDocumentCodec.encode(rename(base, 'Milk')),
      );
      final items = json['receipt']['items'];
      switch (field) {
        case 'amount':
          items[0]['cents'] = '199';
          items[1]['cents'] = '201';
        case 'link':
          items[0]['product'] = null;
        case 'raw':
          items[0]['raw_name'] = 'changed';
        case 'other':
          items[1]['name'] = 'Bread';
          items[1]['normalized_name'] = 'bread';
        case 'reviewed':
          json['review']['reviewed_product_row_ids'] = [id(4).value];
        case 'source':
          json['review']['source'] = 'ocr';
      }
      expect(
        () => validateProductRowRevision(
          ReceiptDocumentCodec.decode(jsonEncode(json)),
          base,
        ),
        invalid,
      );
    });
  }
}
