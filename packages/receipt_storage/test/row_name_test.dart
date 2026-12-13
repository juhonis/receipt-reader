import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_storage/receipt_storage.dart';
import 'package:test/test.dart';

import '../../receipt_domain/test/ocr_support.dart';
import 'catalog_support.dart';
import 'conflicts_test.dart' show choose;
import 'product_link_review_test.dart' show linkCommand;
import 'support.dart';
import 'sync_test.dart' show transfer;

ReviewedReceipt rename(StoredReceipt stored, String name, int mutation) =>
    ReviewedReceipt.rowName(
      base: stored.document,
      expectedHead: stored.revision,
      rowId: id(3),
      name: name,
      mutationId: id(mutation),
      reviewedAtMs: BigInt.from(2000),
      appVersion: 'test',
    );

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  late Harness harness;
  setUp(() async => harness = await Harness.create());
  tearDown(() => harness.dispose());
  Future<ReceiptRepository> clone() async {
    final backup = await harness.repository.exportBackup();
    expect(jsonDecode(utf8.decode(backup))['format_version'], '8');
    final restored = await ReceiptRepository.restoreBackup(
      backup,
      stagingParent: harness.directory,
    );
    final peer = await ReceiptRepository.open(restored.databaseFile);
    addTearDown(peer.close);
    expect(await peer.exportBackup(), backup);
    return peer;
  }

  for (final ocr in [false, true]) {
    test('rename, retry, stale save and restore (ocr: $ocr)', () async {
      final repository = harness.repository;
      final save = ocr ? repository.saveOcr : repository.saveManual;
      await save(ocr ? OcrFixture().save() : command(snapshot()));
      final base = (await repository.read(id(1)))!;
      final correction = rename(base, 'Corrected', 30);
      await save(correction);
      expect((await save(correction)).replayed, isTrue);
      await expectLater(
        save(rename(base, 'Stale', 31)),
        throwsA(isA<StorageFailure>()),
      );
      await harness.reopen();
      final peer = await clone();
      final current = (await peer.read(id(1)))!.document;
      final original = base.document.snapshot.items.single;
      expect(current.snapshot.items.single.name, 'Corrected');
      expect(
        current.snapshot.items.single.rawName,
        original.rawName ?? original.name,
      );
      expect(
        originalReceiptRowIds(current),
        originalReceiptRowIds(base.document),
      );
      expect(current.review.source, base.document.review.source);
      expect(harness.count('row_identities'), 1);
    });
  }

  test(
    'rename keeps superseded product dependency, then unlink retains name',
    () async {
      final repository = harness.repository;
      await repository.saveManual(command(snapshot()));
      final branch = (await repository.branches()).single;
      await repository.saveProduct(productDocument(branch), mutationId: id(12));
      final old = (await repository.readProduct(id(10)))!;
      await repository.saveManual(
        linkCommand((await repository.read(id(1)))!, {id(3): old.link}),
      );
      await repository.saveProduct(
        productDocument(branch, head: old.revision, name: 'New'),
        mutationId: id(13),
      );
      await repository.saveManual(
        rename((await repository.read(id(1)))!, 'Milk', 31),
      );
      final renamed = (await repository.read(id(1)))!;
      expect(
        renamed.document.snapshot.items.single.product!.revision,
        old.revision,
      );
      await repository.saveManual(
        linkCommand(renamed, {id(3): null}, mutation: 32),
      );
      final peer = await clone();
      expect(
        (await peer.read(id(1)))!.document.snapshot.items.single.name,
        'Milk',
      );
    },
  );

  test(
    'concurrent corrections survive conflict backup and resolution sync',
    () async {
      final repository = harness.repository;
      await repository.saveManual(command(snapshot()));
      await repository.saveManual(
        rename((await repository.read(id(1)))!, 'First', 30),
      );
      final peer = await clone();
      final base = (await repository.read(id(1)))!;
      await repository.saveManual(rename(base, 'Local', 31));
      await peer.saveManual(rename(base, 'Remote', 32));
      await transfer(peer, repository);
      final conflict = (await repository.conflicts()).cases.single;
      expect(
        conflict.candidates
            .map((candidate) => candidate.receipt!.snapshot.items.single.name)
            .toSet(),
        {'Local', 'Remote'},
      );
      await clone();
      await repository.resolveConflict(choose(conflict));
      await repository.saveManual(
        rename((await repository.read(id(1)))!, 'Final', 33),
      );
      await transfer(repository, peer);
      expect(await peer.exportBackup(), await repository.exportBackup());
      await clone();
    },
  );
}
