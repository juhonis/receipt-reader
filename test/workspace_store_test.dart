import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_reader/local_store.dart';
import 'package:receipt_reader/product_discovery.dart';
import 'package:receipt_reader/spending_service.dart';
import 'package:receipt_storage/receipt_storage.dart';

import '../packages/receipt_storage/test/catalog_support.dart';
import '../packages/receipt_storage/test/support.dart'
    show command, id, row, snapshot;

// Exercise the real app adapter and SQLite together. Widget tests cover the
// screens; package tests cover the full financial/migration/failure matrices.
void main() {
  late Directory directory;
  late WorkspaceStore store;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('workspace-store-test-');
    store = WorkspaceStore(await ReceiptWorkspace.open(directory));
  });
  tearDown(() async {
    await store.close();
    expect(directory.parent.absolute.path, Directory.systemTemp.absolute.path);
    expect(
      directory.path.split(Platform.pathSeparator).last,
      startsWith('workspace-store-test-'),
    );
    await directory.delete(recursive: true);
  });

  test('discovery ignores persist locally; link and undo preserve repeat purchases', () async {
    await store.saveManual(command(snapshot()));
    final branch = (await store.branches()).single;
    await store.saveProduct(productDocument(branch), mutationId: id(12));
    final product = (await store.readProduct(id(10)))!;
    await store.saveManual(
      command(
        snapshot(
          number: 20,
          branch: branch,
          items: [
            row(number: 21, name: 'MAITO  1 L'),
            row(number: 22, name: 'maito 1 l'),
            row(number: 23, name: 'Maito 2 l'),
            row(
              number: 24,
              name: 'ALENNUS',
              kind: LineKind.discount,
              parent: id(21),
              scope: DiscountScope.item,
              cents: BigInt.from(-20),
            ),
            row(
              number: 25,
              name: 'PANTTI',
              kind: LineKind.deposit,
              parent: id(21),
              cents: BigInt.from(15),
            ),
          ],
          total: BigInt.from(595),
        ),
        mutation: 26,
      ),
    );
    Future<List<ProductDiscovery>> discover() async => ProductDiscovery.group(
      branch.id,
      await store.unlinkedReceipts(branch.id),
    );
    final groups = await discover();
    expect(groups, hasLength(2));
    final group = groups.first;
    expect(group.purchases, hasLength(3));
    expect(group.total, BigInt.from(580));
    await store.ignoreSuggestion(group.digest, true);
    await store.close();
    store = WorkspaceStore(await ReceiptWorkspace.open(directory));
    expect(await store.ignoredSuggestions(), {group.digest});
    await store.ignoreSuggestion(group.digest, false);
    expect(await store.ignoredSuggestions(), isEmpty);
    final commands = group.link(
      group.purchases.map((purchase) => purchase.key).toSet(),
      product.link,
    );
    expect(commands, hasLength(2));
    final results = await store.saveHistoricalLinks(commands);
    expect((await discover()).single.name, 'Maito 2 l');
    await store.saveHistoricalLinks(ProductDiscovery.undo(commands, results));
    expect((await discover()).first.total, group.total);
  });

  test(
    'breakdown preference persists without changing receipt storage',
    () async {
      expect(await store.readBreakdown(), isNull);
      await store.saveBreakdown(SpendingBreakdownMode.category);
      await store.close();
      store = WorkspaceStore(await ReceiptWorkspace.open(directory));
      expect(await store.readBreakdown(), SpendingBreakdownMode.category);
      expect(await store.history(), isEmpty);
    },
  );

  test(
    'catalog, scoped reports and reviewed edits use the active repository',
    () async {
      await store.saveManual(command(snapshot()));
      final branch = (await store.branches()).single;
      await store.saveProduct(productDocument(branch), mutationId: id(12));
      final product = (await store.readProduct(id(10)))!;
      await store.saveAlias(
        aliasDocument(branch, product.revision),
        mutationId: id(13),
      );
      ReceiptSnapshot linked(int cents) => snapshot(
        number: 20,
        branch: branch,
        date: '17.11.2026',
        total: BigInt.from(cents),
        items: [
          ReceiptItemSnapshot(
            id: id(21),
            name: 'LINKED NEEDLE',
            kind: LineKind.product,
            cents: BigInt.from(cents),
            product: product.link,
          ),
        ],
      );
      final saved = await store.saveManual(command(linked(300), mutation: 22));
      final day = StoredReceiptDate.parse('17.11.2026');
      final filter = HistoryFilter(
        branchId: branch.id,
        fromDate: day,
        throughDate: day,
        query: 'needle',
      );
      final range = PurchaseDateRange(fromDate: day, throughDate: day);
      final query = SpendingDashboardQuery(
        unit: SpendingPeriodUnit.custom,
        anchor: day,
        today: day,
        branchId: branch.id,
        customFrom: day,
        customThrough: day,
      );

      expect(
        (await store.history(filter: filter)).single.revision,
        saved.revision,
      );
      expect(await store.history(filter: filter, offset: 1), isEmpty);
      expect(
        (await store.products(branch.id, query: 'milk')).single.revision,
        product.revision,
      );
      expect(await store.products(branch.id, query: 'absent'), isEmpty);
      final alias = (await store.aliases(branch.id, query: 'milk')).single;
      expect(
        (await store.readAlias(alias.document.alias.id))!.revision,
        alias.revision,
      );
      expect(await store.matchAlias(branch.id, 'test milk'), isNotNull);
      expect(
        (await store.purchases(branch.id, product.link.id, range: range)),
        hasLength(1),
      );
      expect(
        (await store.purchaseHistory(
          branch.id,
          product.link.id,
          range: range,
        )).summary.effectiveCents,
        BigInt.from(300),
      );
      expect(
        (await store.spendingSummary(filter: filter)).totals.totalCents,
        BigInt.from(300),
      );
      expect(
        (await store.spendingDashboard(query)).selected.totalCents,
        BigInt.from(300),
      );

      await store.saveManual(
        command(linked(150), mutation: 23, heads: [saved.revision]),
      );
      final corrected = (await store.history(filter: filter)).single;
      expect(
        (await store.spendingDashboard(query)).selected.totalCents,
        BigInt.from(150),
      );
      await store.deleteReceipt(
        ReceiptDeletionChecks(
          document: corrected.document,
          expectedHead: corrected.revision,
          mutationId: id(24),
          receiptReviewed: true,
        ).confirm(deletedAtMs: BigInt.from(1000), appVersion: 'adapter-test'),
      );
      await store.close();
      store = WorkspaceStore(await ReceiptWorkspace.open(directory));
      expect(await store.history(filter: filter), isEmpty);
      expect((await store.spendingDashboard(query)).selected.receiptCount, 0);
      expect(
        (await store.readProduct(product.link.id))!.revision,
        product.revision,
      );
    },
  );

  test(
    'queued reads follow recovery; failed writes and closing cannot leak work',
    () async {
      await store.saveManual(command(snapshot()));
      final backup = await store.exportProtected('synthetic adapter password');
      final branch = (await store.branches()).single;
      await store.saveManual(
        command(
          snapshot(number: 30, branch: branch, items: [row(number: 32)]),
          mutation: 31,
        ),
      );
      final candidate = await store.prepareProtected(
        backup,
        'synthetic adapter password',
      );
      final activating = store.activateBackup(candidate);
      final queuedRead = store.history();
      await activating;
      expect((await queuedRead).single.document.snapshot.id, id(1));
      expect(store.canReturnToPrevious, isTrue);
      await store.returnToPrevious();
      expect(await store.history(), hasLength(2));

      final failed = expectLater(
        store.saveManual(command(snapshot(), mutation: 99)),
        throwsA(isA<StorageFailure>()),
      );
      final afterFailure = store.history();
      await failed;
      expect(await afterFailure, hasLength(2));
      final closing = store.close();
      await expectLater(store.history(), throwsA(isA<StorageFailure>()));
      await closing;
    },
  );
}
