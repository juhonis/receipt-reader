import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_storage/receipt_storage.dart';
import 'package:receipt_storage/src/database.dart';
import 'package:receipt_reader/local_store.dart';
import 'package:material_ui/material_ui.dart';

import '../test/conflicts_page_test.dart' show openConflicts, conflictTap;

ReviewedReceipt _manual(
  ReceiptBranch branch, {
  DurableId? receiptId,
  DurableId? rowId,
  String name = 'TEST ITEM',
  List<RevisionId> heads = const [],
}) {
  final snapshot = ReceiptSnapshot(
    id: receiptId ?? DurableId.generate(),
    branch: branch,
    date: StoredReceiptDate.parse('29.11.2026 12:34'),
    totalCents: BigInt.from(200),
    items: [
      ReceiptItemSnapshot(
        id: rowId ?? DurableId.generate(),
        name: name,
        kind: LineKind.product,
        cents: BigInt.from(200),
      ),
    ],
  );
  return ReviewedReceipt.manual(
    current: snapshot,
    expectedHeads: heads,
    confirmation: ManualReviewChecks(
      snapshot: snapshot,
      expectedHeads: heads,
      mutationId: DurableId.generate(),
      branchReviewed: true,
      dateReviewed: true,
      totalReviewed: true,
      reviewedRowIds: snapshot.items.map((i) => i.id),
    ).confirm(reviewedAtMs: BigInt.one, appVersion: 'native-sync-test'),
  );
}

ReviewedReceiptDeletion _deletion(StoredReceipt receipt) =>
    ReceiptDeletionChecks(
      document: receipt.document,
      expectedHead: receipt.revision,
      mutationId: DurableId.generate(),
      receiptReviewed: true,
    ).confirm(deletedAtMs: BigInt.two, appVersion: 'native-sync-test');

Future<void> _transfer(
  ReceiptRepository a,
  ReceiptRepository b, {
  int limit = 3,
}) async {
  for (var i = 0; i < 100; i++) {
    final packet = SyncBatch.decode(
      (await a.exportSyncBatch(
        SyncState.decode((await b.syncState()).toBytes()),
        maxEvents: limit,
      )).toBytes(),
    );
    await b.applySyncBatch(packet);
    if (!packet.hasMore) return;
  }
  fail('Transfer did not finish');
}

Future<void> _isolated(
  Future<void> Function(Directory directory, List<ReceiptRepository> opened)
  body,
) async {
  final support = await getApplicationSupportDirectory();
  final name = 'receipt-sync-smoke-${DurableId.generate().value}';
  final directory = Directory('${support.path}/$name');
  final opened = <ReceiptRepository>[];
  await directory.create();
  try {
    await body(directory, opened);
  } finally {
    for (final repository in opened.reversed) {
      await repository.close();
    }
    if (directory.absolute.parent.path != support.absolute.path ||
        directory.uri.pathSegments.where((s) => s.isNotEmpty).last != name) {
      throw StateError('Unexpected sync test directory');
    }
    await directory.delete(recursive: true);
  }
}

Future<void> _testWriter(ReceiptDatabase database, DurableId device) async {
  final prior =
      (await database
              .customSelect('SELECT device_id FROM dataset_state')
              .getSingle())
          .read<String>('device_id');
  await database.customStatement('UPDATE dataset_state SET device_id = ?', [
    device.value,
  ]);
  await database.customStatement(
    'UPDATE received_cursors SET origin_device_id = ? WHERE origin_device_id = ?',
    [device.value, prior],
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native two-way sync preserves catalog, independent sequences, retries and reopened backup history',
    (_) async {
      await _isolated((directory, opened) async {
        final aFile = File('${directory.path}/a.sqlite');
        final a = await ReceiptRepository.open(aFile);
        opened.add(a);
        await a.saveManual(
          _manual(
            ReceiptBranch(id: DurableId.generate(), name: 'SYNTHETIC BRANCH'),
          ),
        );
        final seed = await ReceiptRepository.restoreBackup(
          await a.exportBackup(),
          stagingParent: directory,
        );
        final b = await ReceiptRepository.open(seed.databaseFile);
        opened.add(b);
        final branch = (await a.branches()).single;
        final productId = DurableId.generate();
        final product = ProductDocument(
          product: ProductSnapshot(
            id: productId,
            storeId: branch.id,
            canonicalName: 'TEST PRODUCT',
            category: 'TEST CATEGORY',
            comparisonKey: 'TEST GROUP',
          ),
          storeRevision: branch.revision!,
          expectedHead: null,
          reviewedAtMs: BigInt.one,
          appVersion: 'native-sync-test',
        );
        final saved = await a.saveProduct(
          product,
          mutationId: DurableId.generate(),
        );
        await a.saveAlias(
          ProductAliasDocument(
            alias: ProductAliasSnapshot(
              id: DurableId.generate(),
              storeId: branch.id,
              normalizedName: 'test item',
              productId: productId,
              isActive: true,
            ),
            storeRevision: branch.revision!,
            productRevision: saved.revision,
            expectedHead: null,
            reviewedAtMs: BigInt.one,
            appVersion: 'native-sync-test',
          ),
          mutationId: DurableId.generate(),
        );
        await a.saveManual(_manual(branch, name: 'PC ITEM'));
        await b.saveManual(_manual(branch, name: 'PHONE ITEM'));
        final sequence = (await b.identity()).nextLocalSequence;
        final packet = await a.exportSyncBatch(
          await b.syncState(),
          maxEvents: 2,
        );
        expect(packet.hasMore, isTrue);
        await b.applySyncBatch(packet);
        expect(
          (await b.applySyncBatch(SyncBatch.decode(packet.toBytes())))
              .replayedEvents,
          2,
        );
        await _transfer(a, b, limit: 2);
        await _transfer(b, a, limit: 2);
        expect((await b.identity()).nextLocalSequence, sequence);
        expect(
          (await b.products(branch.id)).single.document.product.comparisonKey,
          'TEST GROUP',
        );
        expect((await b.aliases(branch.id)).length, 1);
        expect(await a.exportBackup(), await b.exportBackup());
        await b.close();
        opened.remove(b);
        final reopened = await ReceiptRepository.open(seed.databaseFile);
        opened.add(reopened);
        expect(
          (await a.exportSyncBatch(await reopened.syncState())).eventCount,
          0,
        );
        final recovery = await ReceiptRepository.restoreBackup(
          await reopened.exportBackup(),
          stagingParent: directory,
        );
        final recovered = await ReceiptRepository.open(recovery.databaseFile);
        opened.add(recovered);
        expect((await recovered.spendingSummary()).totals.receiptCount, 3);
        expect(
          (await a.exportSyncBatch(await recovered.syncState())).eventCount,
          0,
        );
        await recovered.verifyIntegrity();
      });
    },
  );

  testWidgets(
    'native conflict candidates, explicit UI choice and backup recovery converge',
    (tester) async {
      await _isolated((directory, opened) async {
        final a = await ReceiptRepository.open(
          File('${directory.path}/a.sqlite'),
        );
        opened.add(a);
        await a.saveManual(
          _manual(
            ReceiptBranch(id: DurableId.generate(), name: 'SYNTHETIC BRANCH'),
          ),
        );
        final old = (await a.history()).single;
        final seed = await ReceiptRepository.restoreBackup(
          await a.exportBackup(),
          stagingParent: directory,
        );
        final b = await ReceiptRepository.open(seed.databaseFile);
        opened.add(b);
        final snapshot = old.document.snapshot;
        final branch = (await a.branches()).single;
        await a.saveManual(
          _manual(
            branch,
            receiptId: snapshot.id,
            rowId: snapshot.items.single.id,
            name: 'PC EDIT',
            heads: [old.revision],
          ),
        );
        await b.deleteReceipt(_deletion(old));
        await _transfer(a, b);
        await _transfer(b, a);
        expect((await b.conflictStatus()).cases, 1);
        expect((await b.spendingSummary()).totals.receiptCount, 0);
        expect(await b.read(snapshot.id), isNull);
        expect(await b.readDeleted(snapshot.id), isNull);
        final cases = await b.conflicts();
        final index = cases.cases.single.candidates.indexWhere(
          (c) => !c.deleted,
        );
        await openConflicts(tester, RepositoryStore(b));
        await conflictTap(tester, 'conflicts-choose-$index');
        expect(find.byKey(const Key('conflicts-empty')), findsOneWidget);
        expect(
          (await b.read(snapshot.id))!.document.snapshot.items.single.name,
          'PC EDIT',
        );
        expect((await b.spendingSummary()).totals.receiptCount, 1);
        await _transfer(b, a);
        expect(await a.exportBackup(), await b.exportBackup());
        final recoveredFiles = await ReceiptRepository.restoreBackup(
          await b.exportBackup(),
          stagingParent: directory,
        );
        final recovered = await ReceiptRepository.open(
          recoveredFiles.databaseFile,
        );
        opened.add(recovered);
        expect(await recovered.exportBackup(), await b.exportBackup());
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      });
    },
  );

  testWidgets(
    'native duplicate replacement rolls back on failure and transfers without double counting',
    (_) async {
      await _isolated((directory, opened) async {
        final a = await ReceiptRepository.open(
          File('${directory.path}/a.sqlite'),
        );
        opened.add(a);
        await a.saveManual(
          _manual(
            ReceiptBranch(id: DurableId.generate(), name: 'SYNTHETIC BRANCH'),
          ),
        );
        final old = (await a.history()).single;
        final seed = await ReceiptRepository.restoreBackup(
          await a.exportBackup(),
          stagingParent: directory,
        );
        final database = ReceiptDatabase.file(seed.databaseFile);
        final b = await ReceiptRepository.connect(database);
        opened.add(b);
        final incoming = _manual(
          ReceiptBranch(id: DurableId.generate(), name: 'CORRECTED BRANCH'),
        );
        await a.replaceReceipt(incoming, _deletion(old));
        await expectLater(
          a.exportSyncBatch(await b.syncState(), maxEvents: 2),
          throwsA(
            isA<SyncRejection>().having(
              (e) => e.code,
              'code',
              'syncBatchLimit',
            ),
          ),
        );
        final batch = await a.exportSyncBatch(
          await b.syncState(),
          maxEvents: 3,
        );
        expect(batch.eventCount, 3);
        await database.customStatement(
          "CREATE TRIGGER fail_sync BEFORE DELETE ON receipt_items BEGIN SELECT RAISE(ABORT, 'synthetic sync failure'); END",
        );
        final before = await b.exportBackup(),
            beforeState = (await b.syncState()).toBytes();
        await expectLater(
          b.applySyncBatch(batch),
          throwsA(isA<StorageFailure>()),
        );
        expect(await b.exportBackup(), before);
        expect((await b.syncState()).toBytes(), beforeState);
        await database.customStatement('DROP TRIGGER fail_sync');
        expect(
          (await b.applySyncBatch(SyncBatch.decode(batch.toBytes())))
              .appliedEvents,
          3,
        );
        expect((await b.applySyncBatch(batch)).replayedEvents, 3);
        expect(
          (await b.history()).single.document.snapshot.id,
          incoming.document.snapshot.id,
        );
        expect((await b.spendingSummary()).totals.receiptCount, 1);
        expect(await b.readDeleted(old.document.snapshot.id), isNotNull);
        await b.verifyIntegrity();
      });
    },
  );

  testWidgets(
    'native alias handoff survives interleaved origins, small pages and backup recovery',
    (_) async {
      await _isolated((directory, opened) async {
        final databaseA = ReceiptDatabase.file(
          File('${directory.path}/a.sqlite'),
        );
        final a = await ReceiptRepository.connect(databaseA);
        opened.add(a);
        await _testWriter(
          databaseA,
          DurableId.parse('00000000-0000-4000-8000-000000900000'),
        );
        final empty = await a.exportBackup();
        await a.saveManual(
          _manual(
            ReceiptBranch(id: DurableId.generate(), name: 'SYNTHETIC BRANCH'),
          ),
        );
        final branch = (await a.branches()).single,
            productId = DurableId.generate();
        final product = await a.saveProduct(
          ProductDocument(
            product: ProductSnapshot(
              id: productId,
              storeId: branch.id,
              canonicalName: 'TEST PRODUCT',
            ),
            storeRevision: branch.revision!,
            expectedHead: null,
            reviewedAtMs: BigInt.one,
            appVersion: 'native-sync-test',
          ),
          mutationId: DurableId.generate(),
        );
        ProductAliasDocument alias(
          DurableId id, {
          bool active = true,
          RevisionId? head,
        }) => ProductAliasDocument(
          alias: ProductAliasSnapshot(
            id: id,
            storeId: branch.id,
            normalizedName: 'test item',
            productId: productId,
            isActive: active,
          ),
          storeRevision: branch.revision!,
          productRevision: product.revision,
          expectedHead: head,
          reviewedAtMs: BigInt.one,
          appVersion: 'native-sync-test',
        );
        final oldId = DurableId.generate(), newId = DurableId.generate();
        final old = await a.saveAlias(
          alias(oldId),
          mutationId: DurableId.generate(),
        );
        final seed = await ReceiptRepository.restoreBackup(
          await a.exportBackup(),
          stagingParent: directory,
        );
        final databaseB = ReceiptDatabase.file(seed.databaseFile);
        final b = await ReceiptRepository.connect(databaseB);
        opened.add(b);
        await _testWriter(
          databaseB,
          DurableId.parse('00000000-0000-4000-8000-000000100000'),
        );
        await a.saveAlias(
          alias(oldId, active: false, head: old.revision),
          mutationId: DurableId.generate(),
        );
        await _transfer(a, b);
        await b.saveAlias(alias(newId), mutationId: DurableId.generate());
        await b.verifyIntegrity();
        final blank = await ReceiptRepository.restoreBackup(
          empty,
          stagingParent: directory,
        );
        final c = await ReceiptRepository.open(blank.databaseFile);
        opened.add(c);
        await _transfer(b, c, limit: 3);
        expect(
          (await c.matchAlias(branch.id, 'TEST ITEM'))!.alias.document.alias.id,
          newId,
        );
        expect(await c.exportBackup(), await b.exportBackup());
        final restored = await ReceiptRepository.restoreBackup(
          await c.exportBackup(),
          stagingParent: directory,
        );
        final recovered = await ReceiptRepository.open(restored.databaseFile);
        opened.add(recovered);
        expect(
          (await recovered.matchAlias(
            branch.id,
            'TEST ITEM',
          ))!.alias.document.alias.id,
          newId,
        );
        expect(
          (await recovered.aliases(branch.id, activeOnly: false)).length,
          2,
        );
        await recovered.verifyIntegrity();
      });
    },
  );
}
