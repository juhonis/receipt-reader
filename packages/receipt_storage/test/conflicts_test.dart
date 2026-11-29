import 'dart:convert';

import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_storage/receipt_storage.dart';
import 'package:receipt_parser/receipt_parser.dart';

import 'backup_test.dart' show ocr, deletion;

import 'package:test/test.dart';

import 'catalog_support.dart';
import 'support.dart';
import 'sync_test.dart' show transfer;

ReviewedConflictChoice choose(
  ConflictCase conflict, {
  int index = 0,
  int mutation = 900,
  bool delete = false,
}) => ConflictChoiceChecks(
  conflict: conflict,
  selected: conflict.candidates[index].revision,
  reviewed: true,
  mutationId: id(mutation),
  deleteReceipt: delete,
).confirm(reviewedAtMs: BigInt.from(3000), appVersion: 'conflict-test');

void main() {
  late Harness h;
  final peers = <ReceiptRepository>[];
  setUp(() async => h = await Harness.create());
  tearDown(() async {
    for (final p in peers) {
      await p.close();
    }
    peers.clear();
    await h.dispose();
  });
  Future<ReceiptRepository> clone() async {
    final restored = await ReceiptRepository.restoreBackup(
      await h.repository.exportBackup(),
      stagingParent: h.directory,
    );
    final p = await ReceiptRepository.open(restored.databaseFile);
    peers.add(p);
    return p;
  }

  Future<ReceiptRepository> receiptConflict() async {
    await h.repository.saveManual(command(snapshot()));
    final p = await clone();
    final base = (await h.repository.history()).single;
    final branch = (await h.repository.branches()).single;
    await h.repository.saveManual(
      command(
        snapshot(
          branch: branch,
          items: [row(name: 'PC')],
        ),
        heads: [base.revision],
        mutation: 10,
      ),
    );
    await p.saveManual(
      command(
        snapshot(
          branch: branch,
          items: [row(name: 'PHONE')],
        ),
        heads: [base.revision],
        mutation: 11,
      ),
    );
    await transfer(p, h.repository);
    await transfer(h.repository, p);
    return p;
  }

  test('durable receipt candidates exclude finances, resolve, retry, edit and converge', () async {
    final p = await receiptConflict();
    expect(await h.repository.read(id(1)), isNull);
    expect(await h.repository.readDeleted(id(1)), isNull);
    expect(await h.repository.history(), isEmpty);
    expect((await h.repository.spendingSummary()).totals.receiptCount, 0);
    expect((await h.repository.conflictStatus()).omittedReceipts, 1);
    final overview = await h.repository.conflicts();
    expect(
      overview.cases.single.candidates
          .map((c) => c.receipt!.snapshot.items.single.name)
          .toSet(),
      {'PC', 'PHONE'},
    );
    await h.reopen();
    final approval = choose(overview.cases.single);
    final saved = await h.repository.resolveConflict(approval);
    expect((await h.repository.read(id(1)))!.revision, saved.revision);
    expect((await h.repository.read(id(1)))!.document.review.source, 'manual');
    expect((await h.repository.spendingSummary()).totals.receiptCount, 1);
    expect((await h.repository.conflictStatus()).cases, 0);
    expect((await h.repository.resolveConflict(approval)).replayed, isTrue);
    await transfer(h.repository, p);
    expect(await p.exportBackup(), await h.repository.exportBackup());
    final current = (await h.repository.read(id(1)))!;
    await h.repository.saveManual(
      command(
        snapshot(
          branch: (await h.repository.branches()).single,
          items: [row(name: 'LATER')],
        ),
        heads: [current.revision],
        mutation: 901,
      ),
    );
    expect((await h.repository.resolveConflict(approval)).replayed, isTrue);
    expect(
      (await h.repository.read(id(1)))!.document.snapshot.items.single.name,
      'LATER',
    );
    await transfer(h.repository, p);
    await h.repository.verifyIntegrity();
    expect(await p.exportBackup(), await h.repository.exportBackup());
    await expectLater(
      h.repository.resolveConflict(
        choose(overview.cases.single, mutation: 902),
      ),
      throwsA(
        isA<StorageFailure>().having((e) => e.code, 'code', 'staleConflict'),
      ),
    );
  });

  test(
    'concurrent resolutions reopen until all heads are explicitly reviewed',
    () async {
      final p = await receiptConflict();
      final a = (await h.repository.conflicts()).cases.single;
      final b = (await p.conflicts()).cases.single;
      await h.repository.resolveConflict(choose(a, mutation: 910));
      await p.resolveConflict(choose(b, index: 1, mutation: 911));
      await transfer(p, h.repository);
      await transfer(h.repository, p);
      expect((await h.repository.conflictStatus()).cases, 1);
      expect((await h.repository.spendingSummary()).totals.receiptCount, 0);
      final again = (await h.repository.conflicts()).cases.single;
      expect(again.entities.single.heads, hasLength(2));
      await h.repository.resolveConflict(choose(again, mutation: 912));
      await transfer(h.repository, p);
      expect(await p.exportBackup(), await h.repository.exportBackup());
    },
  );

  test(
    'explicit deletion resolves edits and backup seven retains all decisions',
    () async {
      await receiptConflict();
      final unresolved = await h.repository.exportBackup();
      expect(jsonDecode(utf8.decode(unresolved))['format_version'], '7');
      final restored = await ReceiptRepository.restoreBackup(
        unresolved,
        stagingParent: h.directory,
      );
      expect(restored.conflictCount, 1);
      final recovered = await ReceiptRepository.open(restored.databaseFile);
      peers.add(recovered);
      expect(await recovered.exportBackup(), unresolved);
      expect(
        (await recovered.identity()).deviceId,
        isNot((await h.repository.identity()).deviceId),
      );
      final c = (await recovered.conflicts()).cases.single;
      await recovered.resolveConflict(choose(c, delete: true));
      expect(await recovered.read(id(1)), isNull);
      expect(await recovered.readDeleted(id(1)), isNotNull);
      expect((await recovered.conflictStatus()).cases, 0);
      await transfer(recovered, h.repository);
      final finalBackup = await h.repository.exportBackup();
      final restored2 = await ReceiptRepository.restoreBackup(
        finalBackup,
        stagingParent: h.directory,
      );
      final r2 = await ReceiptRepository.open(restored2.databaseFile);
      peers.add(r2);
      expect(await r2.exportBackup(), finalBackup);
    },
  );

  test('alias business key resolves atomically and reopens after concurrent decisions', () async {
    await h.repository.saveManual(command(snapshot()));
    final branch = (await h.repository.branches()).single;
    await h.repository.saveProduct(productDocument(branch), mutationId: id(20));
    final product = (await h.repository.products(branch.id)).single;
    final p = await clone();
    await h.repository.saveAlias(
      aliasDocument(branch, product.revision, number: 30),
      mutationId: id(31),
    );
    await p.saveAlias(
      aliasDocument(branch, product.revision, number: 40),
      mutationId: id(41),
    );
    await transfer(p, h.repository);
    await transfer(h.repository, p);
    final c = (await h.repository.conflicts()).cases.single;
    expect(c.aliasCollision, isTrue);
    await expectLater(
      h.repository.saveAlias(
        aliasDocument(branch, product.revision, number: 50),
        mutationId: id(51),
      ),
      throwsA(
        isA<StorageFailure>().having((e) => e.code, 'code', 'syncConflict'),
      ),
    );
    expect(await h.repository.matchAlias(branch.id, 'test milk'), isNull);
    expect((await h.repository.spendingSummary()).totals.receiptCount, 1);
    await h.repository.resolveConflict(choose(c, mutation: 920));
    await p.resolveConflict(
      choose((await p.conflicts()).cases.single, index: 1, mutation: 921),
    );
    await transfer(p, h.repository);
    await transfer(h.repository, p);
    final again = (await h.repository.conflicts()).cases.single;
    expect(again.entities, hasLength(2));
    await h.repository.resolveConflict(choose(again, mutation: 922));
    await transfer(h.repository, p, limit: 2);
    expect(
      await h.repository.aliases(branch.id, activeOnly: true),
      hasLength(1),
    );
    expect(await h.repository.matchAlias(branch.id, 'test milk'), isNotNull);
    expect(await p.exportBackup(), await h.repository.exportBackup());
  });
  test('OCR delete/edit choice retains original review bytes and supports later deletion', () async {
    await h.repository.saveManual(command(snapshot()));
    final branch = (await h.repository.branches()).single;
    await h.repository.saveOcr(ocr(branch));
    final p = await clone();
    final base = (await h.repository.read(id(20)))!;
    final edit = ocr(branch, heads: [base.revision], mutation: 50);
    await h.repository.saveOcr(edit);
    await p.deleteReceipt(deletion(base, mutation: 51));
    await transfer(p, h.repository);
    final c = (await h.repository.conflicts()).cases.single;
    final index = c.candidates.indexWhere((c) => !c.deleted);
    await h.repository.resolveConflict(choose(c, index: index));
    final saved = (await h.repository.read(id(20)))!;
    expect(
      ReceiptDocumentCodec.encode(saved.document),
      ReceiptDocumentCodec.encode(edit.document),
    );
    expect(saved.document.review.source, 'ocr');
    await transfer(h.repository, p);
    await p.deleteReceipt(deletion((await p.read(id(20)))!, mutation: 52));
    await transfer(p, h.repository);
    expect((await h.repository.readDeleted(id(20)))!.tombstone.source, 'ocr');
  });

  test('product conflict blocks linked receipts, purchases and matching until catalog resolution', () async {
    await h.repository.saveManual(command(snapshot()));
    final branch = (await h.repository.branches()).single;
    await h.repository.saveProduct(productDocument(branch), mutationId: id(30));
    final product = (await h.repository.products(branch.id)).single;
    await h.repository.saveAlias(
      aliasDocument(branch, product.revision),
      mutationId: id(31),
    );
    final current = (await h.repository.read(id(1)))!;
    await h.repository.saveManual(
      command(
        snapshot(
          branch: branch,
          items: [
            ReceiptItemSnapshot(
              id: id(3),
              name: 'MILK',
              kind: LineKind.product,
              cents: BigInt.from(200),
              product: product.link,
            ),
          ],
        ),
        heads: [current.revision],
        mutation: 32,
      ),
    );
    final p = await clone();
    await h.repository.saveProduct(
      productDocument(branch, name: 'PC', head: product.revision),
      mutationId: id(40),
    );
    await p.saveProduct(
      productDocument(branch, name: 'PHONE', head: product.revision),
      mutationId: id(41),
    );
    await transfer(p, h.repository);
    expect((await h.repository.conflictStatus()).omittedReceipts, 1);
    expect(await h.repository.readProduct(id(10)), isNull);
    expect(await h.repository.matchAlias(branch.id, 'test milk'), isNull);
    expect(await h.repository.purchases(branch.id, id(10)), isEmpty);
    expect((await h.repository.spendingSummary()).totals.receiptCount, 0);
    final c = (await h.repository.conflicts()).cases.single;
    expect(c.kind, 'product');
    await h.repository.resolveConflict(choose(c));
    expect(await h.repository.readProduct(id(10)), isNotNull);
    expect(await h.repository.read(id(1)), isNotNull);
    expect(await h.repository.purchases(branch.id, id(10)), hasLength(1));
    expect(await h.repository.matchAlias(branch.id, 'test milk'), isNotNull);
    await transfer(h.repository, p);
    expect(await p.exportBackup(), await h.repository.exportBackup());
  });

  test('normal writes cannot bypass conflict or reuse a resolution mutation identity', () async {
    await receiptConflict();
    final c = (await h.repository.conflicts()).cases.single;
    final doc = c.candidates.first.receipt!;
    await expectLater(
      h.repository.saveManual(
        command(
          doc.snapshot,
          mutation: 60,
          heads: [c.candidates.first.revision],
        ),
      ),
      throwsA(
        isA<StorageFailure>().having((e) => e.code, 'code', 'syncConflict'),
      ),
    );
    final approval = choose(c);
    await h.repository.resolveConflict(approval);
    final r = (await h.repository.read(id(1)))!;
    await expectLater(
      h.repository.saveManual(
        command(r.document.snapshot, mutation: 900, heads: [r.revision]),
      ),
      throwsA(
        isA<StorageFailure>().having(
          (e) => e.code,
          'code',
          'mutationIdentityReused',
        ),
      ),
    );
    await expectLater(
      h.repository.saveProduct(
        productDocument((await h.repository.branches()).single),
        mutationId: id(900),
      ),
      throwsA(
        isA<StorageFailure>().having(
          (e) => e.code,
          'code',
          'mutationIdentityReused',
        ),
      ),
    );
  });

  test('resolution audits projections and canonical SQL before any repair or event append', () async {
    await receiptConflict();
    final c = (await h.repository.conflicts()).cases.single;
    final events = h.count('change_log');
    h.raw.execute('UPDATE sync_conflicts SET reasons = 3');
    await expectLater(
      h.repository.resolveConflict(choose(c)),
      throwsA(
        isA<StorageFailure>().having(
          (e) => e.code,
          'code',
          'conflictProjection',
        ),
      ),
    );
    expect(h.count('change_log'), events);
    h.raw.execute('UPDATE sync_conflicts SET reasons = 1');
    h.raw.execute('DROP TRIGGER change_log_no_update');
    h.raw.execute("UPDATE change_log SET audit_at_ms = audit_at_ms + 1");
    await expectLater(
      h.repository.verifyIntegrity(),
      throwsA(
        isA<StorageFailure>().having((e) => e.code, 'code', 'eventDigest'),
      ),
    );
  });
}
