import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart' show LineKind;
import 'package:receipt_storage/receipt_storage.dart';

import 'app_version.dart';

typedef PurchaseKey = (DurableId, DurableId);

final class DiscoveredPurchase {
  const DiscoveredPurchase(this.receipt, this.item, this.number, this.netCents);
  final StoredReceipt receipt;
  final ReceiptItemSnapshot item;
  final int number;
  final BigInt netCents;
  PurchaseKey get key => (receipt.document.snapshot.id, item.id);
}

final class ProductDiscovery {
  ProductDiscovery._(this.name, this.purchases);
  final String name;
  final List<DiscoveredPurchase> purchases;
  late final digest = sha256
      .convert(
        utf8.encode(
          '${purchases.first.receipt.document.snapshot.branch.id.value}:${normalizeReceiptNameV1(name)}',
        ),
      )
      .toString();
  late final total = purchases.fold(
    BigInt.zero,
    (sum, purchase) => sum + purchase.netCents,
  );

  static List<ProductDiscovery> group(
    DurableId branch,
    List<StoredReceipt> receipts,
  ) {
    final groups = <String, List<DiscoveredPurchase>>{};
    for (final receipt in receipts) {
      final snapshot = receipt.document.snapshot;
      if (snapshot.branch.id != branch) continue;
      final discounts = <DurableId, BigInt>{};
      for (final item in snapshot.items) {
        if (item.kind == LineKind.discount && item.parentItemId != null) {
          discounts.update(
            item.parentItemId!,
            (amount) => amount + item.cents,
            ifAbsent: () => item.cents,
          );
        }
      }
      for (final (index, item) in snapshot.items.indexed) {
        if (item.kind != LineKind.product || item.product != null) continue;
        (groups[item.normalizedName] ??= []).add(
          DiscoveredPurchase(
            receipt,
            item,
            index + 1,
            item.cents + (discounts[item.id] ?? BigInt.zero),
          ),
        );
      }
    }
    return [
      for (final rows in groups.values)
        ProductDiscovery._(rows.first.item.name, List.unmodifiable(rows)),
    ]..sort((left, right) {
      final count = right.purchases.length.compareTo(left.purchases.length);
      if (count != 0) return count;
      final amount = right.total.compareTo(left.total);
      return amount != 0 ? amount : left.name.compareTo(right.name);
    });
  }

  List<ReviewedReceipt> link(
    Set<PurchaseKey> selected,
    ReceiptProductLink product,
  ) {
    final changes = <StoredReceipt, Map<DurableId, ReceiptProductLink?>>{};
    for (final purchase in purchases) {
      if (selected.contains(purchase.key)) {
        (changes[purchase.receipt] ??= {})[purchase.item.id] = product;
      }
    }
    return [
      for (final entry in changes.entries) _command(entry.key, entry.value),
    ];
  }

  static List<ReviewedReceipt> undo(
    List<ReviewedReceipt> commands,
    List<SaveResult> saved,
  ) => [
    for (final (index, command) in commands.indexed)
      _command(StoredReceipt(command.document, saved[index].revision), {
        for (final row in command.document.review.reviewedRowIds) row: null,
      }),
  ];

  static ReviewedReceipt _command(
    StoredReceipt receipt,
    Map<DurableId, ReceiptProductLink?> changes,
  ) => ReviewedReceipt.productLinks(
    confirmation:
        ProductLinkReviewChecks(
          base: receipt.document,
          expectedHead: receipt.revision,
          selections: changes,
          mutationId: DurableId.generate(),
        ).confirm(
          reviewedAtMs: BigInt.from(DateTime.now().millisecondsSinceEpoch),
          appVersion: receiptAppVersion,
        ),
  );
}
