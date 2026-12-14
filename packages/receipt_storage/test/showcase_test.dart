import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_storage/receipt_storage.dart';
import 'package:test/test.dart';

import '../../../tools/demo_receipts/showcase.dart';

void main() {
  test(
    'showcase reconciles a year of purchases across five fictional stores',
    () async {
      final repository = await openShowcase();
      addTearDown(repository.close);
      final history = await repository.history(limit: 200);
      expect(history, hasLength(120));
      final months = <int>{};
      var linked = 0;
      var products = 0;
      var total = BigInt.zero;
      for (final saved in history) {
        final receipt = saved.document.snapshot;
        months.add(receipt.date.month);
        total += receipt.totalCents;
        expect(
          receipt.totalCents,
          receipt.items.fold(BigInt.zero, (sum, row) => sum + row.cents),
        );
        for (final row in receipt.items.where(
          (row) => row.kind == LineKind.product,
        )) {
          products++;
          if (row.product != null) linked++;
        }
      }
      expect(months, hasLength(12));
      expect(products, inInclusiveRange(1000, 2000));
      expect(linked / products, inInclusiveRange(0.85, 0.90));
      final branches = await repository.branches();
      expect(branches, hasLength(5));
      for (final branch in branches) {
        expect(await repository.products(branch.id), hasLength(34));
        expect(await repository.unlinkedReceipts(branch.id), isNotEmpty);
      }
      final milk = await repository.matchAlias(
        branches.first.id,
        'KEVYTMAITO 1 L',
      );
      final comparison = await repository.productComparison(
        milk!.product.link.id,
      );
      expect(comparison.members, hasLength(5));
      expect(comparison.summary.totalRows, 115);
      final anchor = StoredReceiptDate.parse('31.12.2026');
      final report = await repository.spendingDashboard(
        SpendingDashboardQuery(
          unit: SpendingPeriodUnit.year,
          anchor: anchor,
          today: anchor,
        ),
      );
      expect(report.selected.totalCents, total);
      expect(
        report.categories.groups.where((group) => group.category.name != null),
        hasLength(6),
      );
    },
  );
}
