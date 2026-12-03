import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

import '../../receipt_parser/test/fixtures/deposit_receipt.dart';
import '../../receipt_domain/test/ocr_support.dart';
import 'support.dart';

void main() {
  test('approved inferred deposit links and quantities survive SQL reopen without changing product prices', () async {
    final harness = await Harness.create();
    addTearDown(harness.dispose);
    final source = depositDraft();
    final fixture = OcrFixture(source: source)..date = '20.11.2026 09:20';
    fixture.rows = [
      for (final (index, row) in source.rows.indexed)
        OcrReviewRow(
          fixture.originals[index],
          ReviewRowInput(
            row.name,
            formatCents(row.cents),
            row.kind,
            quantity: row.quantity == null
                ? ''
                : formatFixed(row.quantity!.value, row.quantity!.scale),
            rate: row.rateMicros == null ? '' : formatFixed(row.rateMicros!, 6),
            unit: row.quantity?.unit ?? QuantityUnit.unknown,
          ),
          true,
          source.rowEvidence[index],
        ),
    ];
    final details = {
      for (final proposal in proposeDepositParents(source))
        fixture.originals[proposal.depositIndex]: OcrRowDetails(
          depositParent: fixture.originals[proposal.productIndex],
        ),
    };
    final current = fixture.receiptAudit(
      approval: ReceiptReviewApproval(
        fixture.snapshot,
        ReceiptReviewMethod.quick,
      ),
    );
    final confirmation = fixture
        .checks(current: current, details: details)
        .confirm(reviewedAtMs: BigInt.from(123), appVersion: 'deposit-test');
    final approved = fixture.save(
      current: current,
      details: details,
      confirmation: confirmation,
    );
    await harness.repository.saveOcr(approved);
    await harness.reopen();
    final saved = (await harness.repository.read(
      approved.document.snapshot.id,
    ))!.document.snapshot;
    expect(saved.totalCents, BigInt.from(650));
    expect(saved.items[1].kind, LineKind.deposit);
    expect(saved.items[1].parentItemId, saved.items[0].id);
    expect(saved.items[3].parentItemId, saved.items[2].id);
    expect(saved.items[1].quantityValue, BigInt.from(4000000));
    expect(saved.items[3].quantityValue, BigInt.from(3000000));
    expect(saved.items[0].cents, BigInt.from(160));
    expect(saved.items[2].cents, BigInt.from(150));
    expect(saved.items[2].quantityValue, isNull);
    expect(
      saved.items.fold(BigInt.zero, (sum, row) => sum + row.cents),
      BigInt.from(650),
    );
    await harness.repository.verifyIntegrity();
  });
}
