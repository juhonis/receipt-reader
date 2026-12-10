import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

import 'fixtures/retail_receipt.dart';

ReceiptDraft draft(OcrPage p) {
  final l = proposeLayout(p);
  expect(l.available, isTrue);
  return parseReceipt(
    p,
    itemTop: l.itemTop!,
    priceColumnLeft: l.priceColumnLeft!,
  );
}

void main() {
  test(
    'a code/quantity/card format supports a single item and footer slash date',
    () {
      final d = draft(retailReceipt());
      expect(d.rows, hasLength(1));
      expect(d.rows.single.name, 'TEST LADLE');
      expect(d.rows.single.cents, BigInt.from(720));
      expect(d.rows.single.quantity!.value, BigInt.from(2000000));
      expect(d.rows.single.quantityMatches, isTrue);
      expect(d.printedTotal, BigInt.from(720));
      expect(d.date.state, ReceiptDateState.valid);
      expect(d.date.printed!.day, 20);
      expect(d.evidenceCoverage!.complete, isTrue);
      expect(d.findings, isEmpty);
      expect(d.notes, contains('(Kampanjasäästö 1,20)'));
      expect(d.branchCandidates.map((b) => b.name), contains('TEST HARDWARE'));
    },
  );
  test('displayed and paid totals remain distinct, with explicit payment acceptance', () {
    final d = draft(retailReceipt(display: '7,25'));
    final f = d.findings.single;
    expect(f.totalEvidence!.displayedCents, BigInt.from(725));
    expect(f.totalEvidence!.paymentCents, BigInt.from(720));
    expect(d.printedTotal, BigInt.from(720));
    expect(d.rows.single.cents, BigInt.from(720));
    expect(canResolveFinding(f, total: '7,20'), isTrue);
    expect(canResolveFinding(f, total: '7,25'), isFalse);
    expect(d.rows, hasLength(1));
  });
  test(
    'fused quantity text, mismatches and timestamp disagreements stay explicit',
    () {
      final d = draft(
        retailReceipt(quantity: '2360', alternateDate: '21/11/2026'),
      );
      expect(d.rows.single.quantity, isNull);
      expect(d.findings.single.issue, ParseIssue.quantityMismatch);
      expect(d.date.state, ReceiptDateState.ambiguous);
      expect(d.date.printed, isNull);
      expect(
        d.date.sourceText,
        containsAll(['20.11.2026 10:15', '21.11.2026 10:15']),
      );
      expect(
        canResolveFinding(
          d.findings.single,
          row: const ReviewRowInput('TEST LADLE', '7,20', LineKind.product),
        ),
        isFalse,
      );
      expect(
        draft(retailReceipt(alternateDate: null)).date.state,
        ReceiptDateState.ambiguous,
      );
      expect(
        draft(retailReceipt(quantity: '2 @ 3,70')).rows.single.quantityMatches,
        isFalse,
      );
    },
  );
  test('unknown item text and competing displayed fields cannot disappear', () {
    expect(
      draft(retailReceipt(unknownBody: true)).evidenceCoverage!.complete,
      isFalse,
    );
    expect(detectRetailBlocks(retailReceipt(extraTotal: true)), isNull);
    expect(detectRetailBlocks(retailReceipt(title: false)), isNull);
  });
}
