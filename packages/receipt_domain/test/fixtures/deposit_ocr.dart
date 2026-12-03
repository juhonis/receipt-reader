import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';

import '../../../receipt_parser/test/fixtures/deposit_receipt.dart';
import '../ocr_support.dart';

/// Synthetic approved command for native persistence checks.
ReviewedReceipt approvedDepositReceipt() {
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
  return fixture.save(
    current: current,
    details: details,
    confirmation: confirmation,
  );
}
