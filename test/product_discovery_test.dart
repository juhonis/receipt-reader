import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_reader/local_store.dart';
import 'package:receipt_storage/receipt_storage.dart';

import 'catalog_page_test.dart' show openCatalog;
import 'category_workflow_test.dart' show CategoryStore, tap;
import 'inline_catalog_test.dart' show saveCategory;
import 'receipt_product_links_test.dart' show open;
import 'manual_save_test.dart' show enter;

class DiscoveryStore extends CategoryStore implements HistoricalLinkStore {
  final ignored = <String>{};
  @override
  Future<Set<String>> ignoredSuggestions() async => Set.of(ignored);
  @override
  Future<void> ignoreSuggestion(String digest, bool ignore) async {
    if (ignore) {
      ignored.add(digest);
    } else {
      ignored.remove(digest);
    }
  }

  @override
  Future<List<StoredReceipt>> unlinkedReceipts(DurableId storeId) async =>
      documents;
  @override
  Future<List<SaveResult>> saveHistoricalLinks(
    List<ReviewedReceipt> commands,
  ) async => [for (final command in commands) await saveManual(command)];
}

Future<DiscoveryStore> prepare(WidgetTester tester) async {
  final store = DiscoveryStore();
  for (final name in ['MILK 1L', 'Milk 1L']) {
    await store.seed([
      ReceiptItemSnapshot(
        id: DurableId.generate(),
        name: name,
        kind: LineKind.product,
        cents: BigInt.from(150),
      ),
    ]);
  }
  await openCatalog(tester, store);
  return store;
}

void main() {
  testWidgets('phone catalog and suggestions explain matching on demand', (
    tester,
  ) async {
    await prepare(tester);
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpAndSettle();
    Future<void> checkHelp(String title, String excerpt) async {
      expect(find.textContaining(excerpt), findsNothing);
      await tester.tap(find.byTooltip(title));
      await tester.pumpAndSettle();
      expect(find.textContaining(excerpt), findsOneWidget);
      await tester.tap(find.text('Sulje'));
      await tester.pumpAndSettle();
      expect(find.textContaining(excerpt), findsNothing);
    }

    await checkHelp('Tuotteet ja kuittinimet', 'Vahvistettu kuittinimi');
    await tap(tester, 'catalog-discovery');
    await checkHelp('Tuote-ehdotukset', 'Summat sisältävät tuotealennukset');
  });

  testWidgets(
    'a corrected linked name can be confirmed for later receipts and reviewed against history',
    (tester) async {
      final store = DiscoveryStore();
      final product = store.seedProduct();
      final receipt = await store.seed([
        ReceiptItemSnapshot(
          id: DurableId.generate(),
          name: 'MILK IL',
          kind: LineKind.product,
          cents: BigInt.from(150),
          product: product.link,
        ),
        ReceiptItemSnapshot(
          id: DurableId.generate(),
          name: 'MILK 1L',
          kind: LineKind.product,
          cents: BigInt.from(150),
        ),
      ]);
      await open(tester, store, receipt, bulk: false);
      await tap(tester, 'edit-receipt-row-0');
      await enter(tester, 'receipt-row-name', 'Milk 1L');
      await tap(tester, 'save-receipt-row');
      expect(store.aliasWrites, isEmpty);
      await tap(tester, 'edit-receipt-row-0');
      await tester.tap(find.text('Tuoteliitos'));
      await tester.pumpAndSettle();
      await tap(tester, 'receipt-remember-alias');
      await tap(tester, 'catalog-reviewed');
      await tap(tester, 'catalog-save');
      expect(store.aliasWrites.single.$1.alias.normalizedName, 'milk 1l');
      expect(
        store.documents.single.document.snapshot.items.last.product,
        isNull,
      );
      await tester.tap(find.text('Tarkista osumat'));
      await tester.pumpAndSettle();
      await tap(tester, 'discovery-save');
      await tap(tester, 'discovery-done');
      final rows = store.documents.single.document.snapshot.items;
      expect(rows.first.rawName, 'MILK IL');
      expect(rows.last.product?.id, product.link.id);
      expect(find.byKey(const Key('receipt-row-name')), findsNothing);
    },
  );

  testWidgets('an uncertain save retries the identical reviewed commands', (
    tester,
  ) async {
    final store = await prepare(tester);
    final product = store.seedProduct();
    await tap(tester, 'catalog-discovery');
    await tester.tap(find.text('MILK 1L'));
    await tester.pumpAndSettle();
    await tap(tester, 'discovery-choose');
    await tap(tester, 'pick-product-${product.link.id.value}');
    store.failSaveAfterCommit = true;
    await tap(tester, 'discovery-save');
    final first = store.saved.last;
    expect(find.byKey(const Key('discovery-choose')), findsNothing);
    store.failSaveAfterCommit = false;
    await tester.tap(find.text('Yritä samaa tallennusta uudelleen'));
    await tester.pumpAndSettle();
    expect(identical(store.saved[3], first), isTrue);
    expect(find.byKey(const Key('discovery-undo')), findsOneWidget);
  });
  testWidgets(
    'phone: exclude one, create, link, remember and undo only receipt links',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = await prepare(tester);
      await tap(tester, 'catalog-discovery');
      await tester.tap(find.text('MILK 1L'));
      await tester.pumpAndSettle();
      await tap(tester, 'discovery-row-2');
      await tap(tester, 'discovery-create');
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('catalog-name')))
            .controller!
            .text,
        'MILK 1L',
      );
      await saveCategory(tester);
      expect(store.saved, hasLength(2));
      await tap(tester, 'discovery-save');
      expect(
        store.documents.first.document.snapshot.items.single.product,
        isNotNull,
      );
      expect(
        store.documents.last.document.snapshot.items.single.product,
        isNull,
      );
      expect(store.aliasWrites, isEmpty);
      await tap(tester, 'discovery-remember');
      await tap(tester, 'catalog-reviewed');
      await tap(tester, 'catalog-save');
      await tap(tester, 'discovery-undo');
      await tap(tester, 'discovery-done');
      expect(
        store.documents.every(
          (receipt) => receipt.document.snapshot.items.single.product == null,
        ),
        isTrue,
      );
      expect(store.aliasWrites.single.$1.alias.normalizedName, 'milk 1l');
      expect(
        store.productRecords.single.document.product.category,
        'Ruoka ja juoma',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'catalog creation offers historical review without silently linking',
    (tester) async {
      final store = await prepare(tester);
      await tap(tester, 'catalog-add');
      await enter(tester, 'catalog-name', 'Milk 1L');
      await saveCategory(tester);
      await tester.tap(find.text('Tarkista osumat'));
      await tester.pumpAndSettle();
      expect(store.saved, hasLength(2));
      await tap(tester, 'discovery-save');
      expect(store.saved, hasLength(4));
      expect(store.aliasWrites, isEmpty);
    },
  );

  testWidgets('ignore and restore suggestions without touching receipts', (
    tester,
  ) async {
    final store = await prepare(tester);
    await tap(tester, 'catalog-discovery');
    await tester.tap(find.byTooltip('Ohita ehdotus'));
    await tester.pumpAndSettle();
    expect(find.text('MILK 1L'), findsNothing);
    await tester.tap(find.text('Ohitetut tällä laitteella'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Palauta ehdotus'));
    await tester.pumpAndSettle();
    expect(store.ignored, isEmpty);
    expect(store.saved, hasLength(2));
  });
}
