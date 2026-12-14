import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_storage/receipt_storage.dart';
import 'package:test/test.dart';

import '../../receipt_domain/test/ocr_support.dart';
import 'backup_test.dart' show deletion;
import 'catalog_support.dart';
import 'product_link_review_test.dart' show linkCommand;
import 'support.dart';
import 'sync_test.dart' show transfer;

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  late Harness harness;
  late ReceiptRepository repository;
  late ReceiptBranch branch;
  late StoredReceipt first, second;
  late ReceiptProductLink product;
  late List<ReviewedReceipt> batch;

  setUp(() async {
    harness = await Harness.create();
    repository = harness.repository;
    await repository.saveOcr(OcrFixture().save());
    branch = (await repository.branches()).single;
    await repository.saveManual(
      command(
        snapshot(
          number: 5,
          branch: branch,
          items: [row(number: 6), row(number: 7)],
          total: BigInt.from(400),
        ),
        mutation: 8,
      ),
    );
    await repository.saveProduct(productDocument(branch), mutationId: id(12));
    product = (await repository.readProduct(id(10)))!.link;
    first = (await repository.read(id(1)))!;
    second = (await repository.read(id(5)))!;
    batch = [
      linkCommand(first, {id(3): product}),
      linkCommand(second, {id(6): product, id(7): product}, mutation: 31),
    ];
  });
  tearDown(() => harness.dispose());

  Future<ReceiptRepository> clone() async {
    final restored = await ReceiptRepository.restoreBackup(
      await repository.exportBackup(),
      stagingParent: harness.directory,
    );
    final peer = await ReceiptRepository.open(restored.databaseFile);
    addTearDown(peer.close);
    return peer;
  }

  Future<void> rejects(List<ReviewedReceipt> commands, String code) async {
    final before = await repository.exportBackup();
    await expectLater(
      repository.saveHistoricalLinks(commands),
      throwsA(
        isA<StorageFailure>().having((error) => error.code, 'code', code),
      ),
    );
    expect(await repository.exportBackup(), before);
  }

  test(
    'mixed provenance links and undo survive sync, restore and retries',
    () async {
      final peer = await clone();
      final results = await repository.saveHistoricalLinks(batch);
      expect(results.map((result) => result.replayed), [false, false]);
      expect(await transfer(repository, peer, limit: 1), 2);
      final restored = await clone();
      for (final target in [repository, peer, restored]) {
        expect(await target.unlinkedReceipts(branch.id), isEmpty);
        expect((await target.read(id(1)))!.revision, results.first.revision);
        expect((await target.read(id(5)))!.revision, results.last.revision);
      }
      final undo = [
        linkCommand((await repository.read(id(1)))!, {
          id(3): null,
        }, mutation: 32),
        linkCommand((await repository.read(id(5)))!, {
          id(6): null,
          id(7): null,
        }, mutation: 33),
      ];
      await repository.saveHistoricalLinks(undo);
      await harness.reopen();
      repository = harness.repository;
      final before = await repository.exportBackup();
      for (final commands in [batch, undo]) {
        final retry = await repository.saveHistoricalLinks(commands);
        expect(retry.map((result) => result.replayed), [true, true]);
      }
      expect(await repository.exportBackup(), before);
      expect(await transfer(repository, peer), 2);
      for (final target in [repository, peer, await clone()]) {
        final previews = await target.unlinkedReceipts(id(2));
        expect(previews.map((receipt) => receipt.document.review.source), [
          'ocr',
          'manual',
        ]);
        expect(
          previews.last.document.snapshot.items.every(
            (item) => item.product == null,
          ),
          isTrue,
        );
      }
    },
  );

  test(
    'exact branch, partial links, invalid batches and deleted heads',
    () async {
      await repository.saveManual(
        command(
          snapshot(
            number: 40,
            branch: ReceiptBranch(id: id(41), name: branch.name),
            items: [row(number: 42)],
          ),
          mutation: 43,
        ),
      );
      expect(await repository.unlinkedReceipts(branch.id), hasLength(2));
      await rejects([], 'emptyHistoricalLinks');
      await rejects([
        batch.first,
        command(snapshot()),
      ], 'invalidHistoricalReview');
      await rejects([batch.first, batch.first], 'duplicateReceipt');
      final partial = linkCommand(second, {id(6): product}, mutation: 44);
      await repository.saveHistoricalLinks([partial]);
      final edited = (await repository.read(id(5)))!;
      expect(await repository.unlinkedReceipts(branch.id), hasLength(2));
      await rejects(batch, 'staleReceipt');
      await rejects([batch.first, partial], 'partialHistoricalRetry');
      await rejects([
        batch.first,
        linkCommand(edited, {id(6): null}, mutation: 45),
      ], 'mixedHistoricalLinks');
      await rejects([
        linkCommand(edited, {id(6): null, id(7): product}, mutation: 46),
      ], 'mixedHistoricalLinks');
      await repository.saveProduct(
        productDocument(branch, head: product.revision, name: 'New'),
        mutationId: id(47),
      );
      final updated = (await repository.readProduct(id(10)))!.link;
      await rejects([
        linkCommand(edited, {id(6): updated}, mutation: 48),
      ], 'historicalLinkReplacement');
      await rejects([
        linkCommand(edited, {id(7): updated}, mutation: 49),
        batch.first,
      ], 'staleProduct');
      await repository.deleteReceipt(deletion(edited));
      expect(
        (await repository.unlinkedReceipts(branch.id)).single.revision,
        first.revision,
      );
      await rejects([
        linkCommand(first, {id(3): updated}),
        batch.last,
      ], 'receiptDeleted');
    },
  );

  test('undo requires every original result head', () async {
    await repository.saveHistoricalLinks(batch);
    final linked = (await repository.read(id(5)))!;
    final undo = [
      linkCommand((await repository.read(id(1)))!, {id(3): null}, mutation: 32),
      linkCommand(linked, {id(6): null, id(7): null}, mutation: 33),
    ];
    await repository.saveManual(
      linkCommand(linked, {id(6): null}, mutation: 34),
    );
    await rejects(undo, 'staleReceipt');
  });

  test(
    'concurrent receipt edits exclude previews and roll back earlier writes',
    () async {
      final peer = await clone();
      await peer.saveManual(
        linkCommand(second, {id(6): product}, mutation: 50),
      );
      await repository.saveManual(
        linkCommand(second, {id(7): product}, mutation: 51),
      );
      await transfer(peer, repository);
      expect(
        (await repository.unlinkedReceipts(branch.id)).single.revision,
        first.revision,
      );
      await rejects(batch, 'syncConflict');
    },
  );
}
