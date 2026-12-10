import 'package:receipt_parser/receipt_parser.dart';
import 'package:test/test.dart';

import 'fixtures/return_receipt.dart';

void main() {
  test('closed notation variants retain source and exact numeric facts', () {
    for (final notice in [
      'ASTAKASOMISTAJAN EDUT ON HUOMIOITU.',
      'ASIAKASOM LSTAJAN EDUT ON HUOMIOITU.',
    ]) {
      final p = page(notice: notice), d = draft(p);
      expect(d.findings, isEmpty);
      expect(d.rows.single.cents, BigInt.from(480));
      expect(d.rows.single.quantityMatches, isTrue);
      expect(d.branchCandidates.map((b) => b.name), contains('TEST SHOP'));
      expect(d.evidenceCoverage!.complete, isTrue);
      expect(d.rowEvidence.single.every(p.words.contains), isTrue);
    }
  });
  test('only complete negative returns preselect standalone, keeping section text out of names', () {
    final d = draft(page(returned: true));
    expect(d.rows.single.kind, LineKind.deposit);
    expect(d.rows.single.name, 'PULLOPANTTI 2');
    expect(d.rows.single.quantity!.value, BigInt.from(-2000000));
    expect(d.findings, isEmpty);
    expect(d.evidenceCoverage!.complete, isTrue);
    expect(proposeStandaloneDepositReturns(d), [0]);
    expect(
      proposeStandaloneDepositReturns(draft(page(returned: true, sign: false))),
      isEmpty,
    );
    expect(d.notes, contains('KÄTEINEN -4,80'));
  });
}
