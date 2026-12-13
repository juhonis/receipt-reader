import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_storage/receipt_storage.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

import 'catalog_support.dart';
import 'backup_test.dart' show ocr;
import 'support.dart';

Matcher rejected(String code) =>
    throwsA(isA<SyncRejection>().having((e) => e.code, 'code', code));

SyncBatch changedBatch(
  SyncBatch batch,
  void Function(Map<String, dynamic>) change,
) {
  final root = jsonDecode(utf8.decode(batch.toBytes())) as Map<String, dynamic>;
  change(root['content'] as Map<String, dynamic>);
  root['content_sha256'] = sha256
      .convert(utf8.encode(jsonEncode(root['content'])))
      .toString();
  return SyncBatch.decode(utf8.encode(jsonEncode(root)));
}

void changeEvent(
  Map<String, dynamic> content,
  int index,
  void Function(Map<String, dynamic>) change,
) {
  final entry = content['events'][index] as Map<String, dynamic>;
  final event =
      jsonDecode(entry['canonical_event'] as String) as Map<String, dynamic>;
  change(event);
  entry['canonical_event'] = jsonEncode(event);
  entry['event_sha256'] = sha256
      .convert(utf8.encode(entry['canonical_event'] as String))
      .toString();
}

Future<int> transfer(
  ReceiptRepository from,
  ReceiptRepository to, {
  int limit = 3,
}) async {
  var applied = 0;
  for (var n = 0; n < 100; n++) {
    final batch = SyncBatch.decode(
      (await from.exportSyncBatch(
        SyncState.decode((await to.syncState()).toBytes()),
        maxEvents: limit,
      )).toBytes(),
    );
    final result = await to.applySyncBatch(batch);
    applied += result.appliedEvents;
    if (!batch.hasMore) return applied;
  }
  fail('Sync failed to finish bounded pages');
}

Future<String> contents(ReceiptRepository r) async =>
    base64Encode(await r.exportBackup());
Future<String> state(ReceiptRepository r) async =>
    base64Encode((await r.syncState()).toBytes());

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  late Harness h;
  ReceiptRepository? peer;
  File? peerFile;
  setUp(() async {
    h = await Harness.create();
  });
  tearDown(() async {
    await peer?.close();
    peer = null;
    await h.dispose();
  });
  Future<ReceiptRepository> clone() async {
    final restored = await ReceiptRepository.restoreBackup(
      await h.repository.exportBackup(),
      stagingParent: h.directory,
    );
    peerFile = restored.databaseFile;
    return peer = await ReceiptRepository.open(peerFile!);
  }

  test('empty bootstrap has a fresh device identity, matching dataset and stable state codec', () async {
    final b = await clone();
    final aState = await h.repository.syncState(), bState = await b.syncState();
    expect(aState.datasetId, bState.datasetId);
    expect(aState.deviceId, isNot(bState.deviceId));
    expect(SyncState.decode(aState.toBytes()).toBytes(), aState.toBytes());
    final empty = await h.repository.exportSyncBatch(bState);
    expect(empty.eventCount, 0);
    expect(empty.hasMore, isFalse);
    final before = await state(b);
    final result = await b.applySyncBatch(SyncBatch.decode(empty.toBytes()));
    expect(result.appliedEvents, 0);
    expect(await state(b), before);
    expect((await b.identity()).nextLocalSequence, BigInt.one);
    await expectLater(
      h.repository.exportSyncBatch(aState),
      rejected('syncDeviceIdentity'),
    );
  });

  test('two-way offline creation includes all catalog kinds, small pages, no echo and independent local sequences', () async {
    await h.repository.saveManual(command(snapshot()));
    final b = await clone();
    final branch = (await b.branches()).single;
    await h.repository.saveProduct(
      ProductDocument(
        product: ProductSnapshot(
          id: id(10),
          storeId: branch.id,
          canonicalName: 'TEST MILK',
          category: 'TEST CATEGORY',
          comparisonKey: 'TEST MILK GROUP',
          packageValue: BigInt.one,
          packageScale: 0,
          packageUnit: QuantityUnit.litre,
        ),
        storeRevision: branch.revision!,
        expectedHead: null,
        reviewedAtMs: BigInt.from(1000),
        appVersion: 'sync-test',
      ),
      mutationId: id(100),
    );
    final product = (await h.repository.products(branch.id)).single;
    await h.repository.saveAlias(
      aliasDocument(branch, product.revision),
      mutationId: id(101),
    );
    for (var i = 0; i < 6; i++) {
      final number = 200 + i * 10;
      await h.repository.saveManual(
        command(
          snapshot(
            number: number,
            branch: branch,
            items: [row(number: number + 1)],
          ),
          mutation: number + 2,
        ),
      );
    }
    await b.saveManual(
      command(
        snapshot(number: 500, branch: branch, items: [row(number: 501)]),
        mutation: 502,
      ),
    );
    final bSequence = (await b.identity()).nextLocalSequence;
    expect(await transfer(h.repository, b), 8);
    expect((await b.identity()).nextLocalSequence, bSequence);
    expect(await transfer(b, h.repository), 1);
    expect(await transfer(h.repository, b), 0);
    expect(await transfer(b, h.repository), 0);
    expect(await contents(h.repository), await contents(b));
    await peer!.close();
    peer = await ReceiptRepository.open(peerFile!);
    await h.reopen();
    expect(await transfer(h.repository, peer!), 0);
    expect((await peer!.aliases(branch.id)).single.document.alias.id, id(11));
    expect(
      (await peer!.products(branch.id)).single.document.product.comparisonKey,
      'TEST MILK GROUP',
    );
    expect((await peer!.spendingSummary()).totals.receiptCount, 8);
    await peer!.verifyIntegrity();
  });

  test('lost acknowledgement replays exact bytes without events, cursor writes, or local sequence consumption', () async {
    final b = await clone();
    await h.repository.saveManual(command(snapshot()));
    final batch = await h.repository.exportSyncBatch(await b.syncState());
    expect(batch.eventCount, 2);
    expect((await b.applySyncBatch(batch)).appliedEvents, 2);
    final before = await contents(b), beforeState = await state(b);
    final raw = sqlite.sqlite3.open(peerFile!.path);
    try {
      raw.execute(
        "CREATE TRIGGER no_ack_write BEFORE UPDATE ON received_cursors BEGIN SELECT RAISE(ABORT, 'replay wrote a cursor'); END",
      );
      final retried = await b.applySyncBatch(SyncBatch.decode(batch.toBytes()));
      expect(retried.appliedEvents, 0);
      expect(retried.replayedEvents, 2);
      expect(await state(b), beforeState);
      expect(await contents(b), before);
    } finally {
      raw.close();
    }
  });

  test('batch boundaries retain branch creation and duplicate replacement as one visible result', () async {
    await h.repository.saveManual(command(snapshot(date: '16.11.2026 12:34')));
    final b = await clone();
    final old = (await h.repository.history()).single;
    final replacement = command(
      snapshot(
        number: 20,
        branch: ReceiptBranch(id: id(21), name: 'OTHER BRANCH'),
        date: '16.11.2026 12:34',
        items: [row(number: 22)],
      ),
      mutation: 23,
    );
    final removal = ReceiptDeletionChecks(
      document: old.document,
      expectedHead: old.revision,
      mutationId: id(24),
      receiptReviewed: true,
    ).confirm(deletedAtMs: BigInt.from(2000), appVersion: 'sync-test');
    await h.repository.replaceReceipt(replacement, removal);
    await expectLater(
      h.repository.exportSyncBatch(await b.syncState(), maxEvents: 2),
      rejected('syncBatchLimit'),
    );
    final batch = await h.repository.exportSyncBatch(
      await b.syncState(),
      maxEvents: 3,
    );
    expect(batch.eventCount, 3);
    await b.applySyncBatch(batch);
    expect(
      (await b.history()).single.document.sha256Hex,
      replacement.document.sha256Hex,
    );
    expect((await b.spendingSummary()).totals.receiptCount, 1);
    expect(await b.readDeleted(old.document.snapshot.id), isNotNull);
  });

  test('a separately acknowledged creation does not block its later adjacent deletion', () async {
    await h.repository.saveManual(command(snapshot()));
    final b = await clone();
    final old = (await h.repository.history()).single;
    final branch = (await h.repository.branches()).single;
    await h.repository.saveManual(
      command(
        snapshot(number: 20, branch: branch, items: [row(number: 21)]),
        mutation: 22,
      ),
    );
    await transfer(h.repository, b);
    await h.repository.deleteReceipt(
      ReceiptDeletionChecks(
        document: old.document,
        expectedHead: old.revision,
        mutationId: id(23),
        receiptReviewed: true,
      ).confirm(deletedAtMs: BigInt.from(2000), appVersion: 'sync-test'),
    );
    expect(await transfer(h.repository, b, limit: 1), 1);
    expect((await b.history()).single.document.snapshot.id, id(20));
  });

  test('concurrent receipt edits and delete/edit persist both candidates without totals', () async {
    await h.repository.saveManual(command(snapshot()));
    final b = await clone();
    final base = (await h.repository.history()).single;
    final branch = (await h.repository.branches()).single;
    await h.repository.saveManual(
      command(
        snapshot(
          branch: branch,
          items: [row(name: 'PC EDIT')],
        ),
        heads: [base.revision],
        mutation: 10,
        at: 999999,
      ),
    );
    await b.saveManual(
      command(
        snapshot(
          branch: branch,
          items: [row(name: 'PHONE EDIT')],
        ),
        heads: [base.revision],
        mutation: 11,
        at: 1,
      ),
    );
    final batch = await h.repository.exportSyncBatch(await b.syncState());
    expect((await b.applySyncBatch(batch)).unresolvedCases, 1);
    expect(await b.history(), isEmpty);
    expect((await b.conflicts()).cases.single.candidates, hasLength(2));
    expect((await b.spendingSummary()).totals.receiptCount, 0);
    final pc = (await h.repository.history()).single;
    await h.repository.deleteReceipt(
      ReceiptDeletionChecks(
        document: pc.document,
        expectedHead: pc.revision,
        mutationId: id(12),
        receiptReviewed: true,
      ).confirm(deletedAtMs: BigInt.from(2000000), appVersion: 'sync-test'),
    );
    await transfer(h.repository, b);
    expect(await b.history(), isEmpty);
    expect(
      (await b.conflicts()).cases.single.candidates.where((c) => c.deleted),
      hasLength(1),
    );
  });

  test('one conflict retains preceding receipt/catalog changes and duplicate replacement', () async {
    await h.repository.saveManual(command(snapshot()));
    final b = await clone();
    final base = (await h.repository.history()).single;
    final branch = (await b.branches()).single;
    await b.saveManual(
      command(
        snapshot(
          branch: branch,
          items: [row(name: 'PHONE EDIT')],
        ),
        heads: [base.revision],
        mutation: 50,
      ),
    );
    await h.repository.saveProduct(productDocument(branch), mutationId: id(51));
    final replacement = command(
      snapshot(number: 20, branch: branch, items: [row(number: 21)]),
      mutation: 52,
    );
    await h.repository.replaceReceipt(
      replacement,
      ReceiptDeletionChecks(
        document: base.document,
        expectedHead: base.revision,
        mutationId: id(53),
        receiptReviewed: true,
      ).confirm(deletedAtMs: BigInt.from(2000), appVersion: 'sync-test'),
    );
    await transfer(h.repository, b, limit: 128);
    expect((await b.conflictStatus()).cases, 1);
    expect(await b.read(id(1)), isNull);
    expect(await b.read(replacement.document.snapshot.id), isNotNull);
    expect(await b.products(branch.id), hasLength(1));
  });

  test('catalog concurrent edits are explicit conflicts', () async {
    await h.repository.saveManual(command(snapshot()));
    final branch = (await h.repository.branches()).single;
    await h.repository.saveProduct(
      productDocument(branch),
      mutationId: id(100),
    );
    final b = await clone();
    final original = (await b.products(branch.id)).single;
    await h.repository.saveProduct(
      productDocument(branch, name: 'PC NAME', head: original.revision),
      mutationId: id(101),
    );
    await b.saveProduct(
      productDocument(branch, name: 'PHONE NAME', head: original.revision),
      mutationId: id(102),
    );
    await transfer(h.repository, b);
    expect((await b.conflictStatus()).cases, 1);
    expect(await b.products(branch.id), isEmpty);
  });

  test(
    'independent alias identities cannot choose a winner through arrival order',
    () async {
      await h.repository.saveManual(command(snapshot()));
      final branch = (await h.repository.branches()).single;
      await h.repository.saveProduct(
        productDocument(branch),
        mutationId: id(100),
      );
      final product = (await h.repository.products(branch.id)).single;
      final b = await clone();
      await h.repository.saveAlias(
        aliasDocument(branch, product.revision, number: 20),
        mutationId: id(21),
      );
      await b.saveAlias(
        aliasDocument(branch, product.revision, number: 30),
        mutationId: id(31),
      );
      await transfer(h.repository, b);
      expect((await b.conflicts()).cases.single.aliasCollision, isTrue);
      expect(await b.aliases(branch.id, activeOnly: true), isEmpty);
      await transfer(b, h.repository);
      expect(await contents(b), await contents(h.repository));
    },
  );

  test('projection or cursor failure rolls back all records; retry/reopen is exact', () async {
    final b = await clone();
    await h.repository.saveManual(command(snapshot()));
    final batch = await h.repository.exportSyncBatch(await b.syncState());
    final before = await contents(b), beforeState = await state(b);
    final raw = sqlite.sqlite3.open(peerFile!.path);
    try {
      for (final table in ['receipt_items', 'received_cursors']) {
        raw.execute(
          "CREATE TRIGGER fail_sync BEFORE INSERT ON $table BEGIN SELECT RAISE(ABORT, 'synthetic sync failure'); END",
        );
        await expectLater(
          b.applySyncBatch(batch),
          throwsA(
            isA<StorageFailure>().having((e) => e.code, 'code', 'constraint'),
          ),
        );
        expect(await contents(b), before);
        expect(await state(b), beforeState);
        raw.execute('DROP TRIGGER fail_sync');
      }
    } finally {
      raw.close();
    }
    await peer!.close();
    peer = await ReceiptRepository.open(peerFile!);
    expect((await peer!.applySyncBatch(batch)).appliedEvents, 2);
    expect((await peer!.applySyncBatch(batch)).replayedEvents, 2);
    await peer!.verifyIntegrity();
  });

  test('malformed, oversized, partial, corrupted, incompatible and wrong-dataset envelopes write nothing', () async {
    final b = await clone();
    await h.repository.saveManual(command(snapshot()));
    final batch = await h.repository.exportSyncBatch(await b.syncState());
    final before = await contents(b);
    expect(
      () => SyncBatch.decode(Uint8List(ReceiptSyncLimits.maxBatchBytes + 1)),
      throwsA(isA<SyncRejection>()),
    );
    expect(
      () => SyncBatch.decode(
        batch.toBytes().sublist(0, batch.toBytes().length - 1),
      ),
      throwsA(isA<SyncRejection>()),
    );
    expect(
      () => changedBatch(batch, (c) => c['events'].removeLast()),
      throwsA(isA<SyncRejection>()),
    );
    final bad = batch.toBytes();
    bad[20] ^= 1;
    expect(() => SyncBatch.decode(bad), throwsA(isA<SyncRejection>()));
    final unsupported =
        jsonDecode(utf8.decode(batch.toBytes())) as Map<String, dynamic>;
    unsupported['protocol_version'] = '999';
    expect(
      () => SyncBatch.decode(utf8.encode(jsonEncode(unsupported))),
      rejected('unsupportedSync'),
    );
    final unrelated = await Harness.create();
    try {
      await expectLater(
        unrelated.repository.applySyncBatch(batch),
        rejected('syncDatasetMismatch'),
      );
      await expectLater(
        h.repository.exportSyncBatch(await unrelated.repository.syncState()),
        rejected('syncDatasetMismatch'),
      );
    } finally {
      await unrelated.dispose();
    }
    expect(await contents(b), before);
  });

  test('missing dependencies, cursor gaps, reused events and divergent origin prefixes are rejected', () async {
    await h.repository.saveManual(command(snapshot()));
    final b = await clone();
    final branch = (await h.repository.branches()).single;
    await h.repository.saveManual(
      command(
        snapshot(number: 20, branch: branch, items: [row(number: 21)]),
        mutation: 22,
      ),
    );
    final batch = await h.repository.exportSyncBatch(await b.syncState());
    final before = await contents(b);
    final missing = changedBatch(
      batch,
      (c) => changeEvent(
        c,
        0,
        (e) => e['dependencies'][0]['origin'] = id(9999).value,
      ),
    );
    await expectLater(
      b.applySyncBatch(missing),
      throwsA(
        isA<SyncRejection>().having((e) => e.missing, 'missing', isNotEmpty),
      ),
    );
    expect(await contents(b), before);
    final ack = await b.applySyncBatch(batch);
    expect(ack.appliedEvents, 1);
    final reused = changedBatch(
      batch,
      (c) => changeEvent(c, 0, (e) => e['mutation_id'] = id(9000).value),
    );
    await expectLater(b.applySyncBatch(reused), rejected('syncEventIdentity'));
    final badState = jsonDecode(
      utf8.decode((await b.syncState()).toBytes()),
    ) as Map<String, dynamic>;
    final positive = (badState['cursors'] as List).firstWhere(
      (c) => c['sequence'] != '0',
    );
    positive['history_sha256'] = '0' * 64;
    await expectLater(
      h.repository.exportSyncBatch(
        SyncState.decode(utf8.encode(jsonEncode(badState))),
      ),
      rejected('syncHistoryMismatch'),
    );
  });

  test('restore creates a new writer and recovers peer changes beyond the backup, including old-origin events', () async {
    await h.repository.saveManual(command(snapshot()));
    final oldBackup = await h.repository.exportBackup();
    final b = await clone();
    final branch = (await b.branches()).single;
    await h.repository.saveManual(
      command(
        snapshot(number: 20, branch: branch, items: [row(number: 21)]),
        mutation: 22,
      ),
    );
    await transfer(h.repository, b);
    await b.saveManual(
      command(
        snapshot(number: 30, branch: branch, items: [row(number: 31)]),
        mutation: 32,
      ),
    );
    final recovery = await ReceiptRepository.restoreBackup(
      oldBackup,
      stagingParent: h.directory,
    );
    final recovered = await ReceiptRepository.open(recovery.databaseFile);
    try {
      final recoveredId = await recovered.identity();
      expect(
        recoveredId.deviceId,
        isNot((await h.repository.identity()).deviceId),
      );
      expect(await transfer(b, recovered), 2);
      await recovered.saveManual(
        command(
          snapshot(number: 40, branch: branch, items: [row(number: 41)]),
          mutation: 42,
        ),
      );
      expect(await transfer(recovered, b), 1);
      expect(await contents(recovered), await contents(b));
      expect((await recovered.identity()).nextLocalSequence, BigInt.two);
    } finally {
      await recovered.close();
    }
  });

  test('a receiver missing the advertised prefix reports required history without writes', () async {
    final emptyBackup = await h.repository.exportBackup();
    final b = await clone();
    await h.repository.saveManual(command(snapshot()));
    await transfer(h.repository, b);
    final branch = (await h.repository.branches()).single;
    await h.repository.saveManual(
      command(
        snapshot(number: 20, branch: branch, items: [row(number: 21)]),
        mutation: 22,
      ),
    );
    final later = await h.repository.exportSyncBatch(await b.syncState());
    final staging = await ReceiptRepository.restoreBackup(
      emptyBackup,
      stagingParent: h.directory,
    );
    final lagging = await ReceiptRepository.open(staging.databaseFile);
    try {
      final before = await state(lagging);
      await expectLater(
        lagging.applySyncBatch(later),
        throwsA(
          isA<SyncRejection>()
              .having((e) => e.code, 'code', 'syncMissingHistory')
              .having(
                (e) => e.missing.single.sequence,
                'first missing sequence',
                BigInt.one,
              ),
        ),
      );
      expect(await state(lagging), before);
      expect(await transfer(h.repository, lagging), 3);
    } finally {
      await lagging.close();
    }
  });

  test('cursors cannot split an immutable mutation and byte/event limits never return an empty unfinished page', () async {
    final b = await clone();
    await h.repository.saveManual(command(snapshot()));
    final batch = await h.repository.exportSyncBatch(await b.syncState());
    final root = jsonDecode(utf8.decode(batch.toBytes())) as Map;
    final event = root['content']['events'][0] as Map;
    final identity = await h.repository.identity();
    final prefix = sha256
        .convert(
          utf8.encode(
            'receipt_reader_sync_prefix_v1:${identity.deviceId.value}',
          ),
        )
        .toString();
    final firstHash = sha256
        .convert(utf8.encode('$prefix:${event['event_sha256']}'))
        .toString();
    final rawState = jsonDecode(
      utf8.decode((await b.syncState()).toBytes()),
    ) as Map<String, dynamic>;
    (rawState['cursors'] as List).add({
      'origin': identity.deviceId.value,
      'sequence': '1',
      'history_sha256': firstHash,
    });
    await expectLater(
      h.repository.exportSyncBatch(
        SyncState.decode(utf8.encode(jsonEncode(rawState))),
      ),
      rejected('syncCursorSplitsMutation'),
    );
    await expectLater(
      h.repository.exportSyncBatch(await b.syncState(), maxEvents: 1),
      rejected('syncBatchLimit'),
    );
    await expectLater(
      h.repository.exportSyncBatch(
        await b.syncState(),
        maxBytes: batch.toBytes().length - 1,
      ),
      rejected('syncBatchLimit'),
    );
    expect(
      () => h.repository.exportSyncBatch(
        SyncState.decode(utf8.encode(jsonEncode(rawState))),
        maxEvents: 0,
      ),
      throwsArgumentError,
    );
  });

  test('incoming events cannot extend this installation own origin even with matching dataset and valid digests', () async {
    final b = await clone();
    await h.repository.saveManual(command(snapshot()));
    final batch = await h.repository.exportSyncBatch(await b.syncState());
    final receiverId = (await b.identity()).deviceId;
    final forged = changedBatch(batch, (content) {
      final base = content['base_cursors'][0] as Map;
      base['origin'] = receiverId.value;
      base['history_sha256'] = sha256
          .convert(
            utf8.encode('receipt_reader_sync_prefix_v1:${receiverId.value}'),
          )
          .toString();
      for (var i = 0; i < 2; i++) {
        changeEvent(content, i, (event) {
          event['origin'] = receiverId.value;
          for (final dependency in event['dependencies'] as List) {
            dependency['origin'] = receiverId.value;
          }
        });
      }
    });
    final before = await state(b);
    await expectLater(b.applySyncBatch(forged), rejected('syncOwnOrigin'));
    expect(await state(b), before);
  });

  test('sequential row removal, OCR provenance and foreign deletion survive replay and backup recovery', () async {
    await h.repository.saveManual(
      command(
        snapshot(
          items: [
            row(cents: BigInt.from(100)),
            row(number: 5, cents: BigInt.from(100)),
          ],
        ),
      ),
    );
    final b = await clone();
    final original = (await h.repository.history()).single;
    final branch = (await h.repository.branches()).single;
    final edit = command(
      snapshot(
        branch: branch,
        items: [row(name: 'KEPT ROW')],
      ),
      mutation: 40,
      heads: [original.revision],
      at: 1,
    );
    await h.repository.saveManual(edit);
    await h.repository.saveOcr(ocr(branch));
    final batch = await h.repository.exportSyncBatch(await b.syncState());
    await b.applySyncBatch(batch);
    expect((await b.read(id(1)))!.document.snapshot.items.map((i) => i.id), [
      id(3),
    ]);
    expect((await b.read(id(20)))!.document.review.source, 'ocr');
    final current = (await b.read(id(1)))!;
    await b.deleteReceipt(
      ReceiptDeletionChecks(
        document: current.document,
        expectedHead: current.revision,
        mutationId: id(50),
        receiptReviewed: true,
      ).confirm(deletedAtMs: BigInt.from(2), appVersion: 'sync-test'),
    );
    expect(await transfer(b, h.repository), 1);
    expect(await h.repository.read(id(1)), isNull);
    expect((await b.applySyncBatch(batch)).appliedEvents, 0);
    expect(await b.read(id(1)), isNull);
    final restored = await ReceiptRepository.restoreBackup(
      await b.exportBackup(),
      stagingParent: h.directory,
    );
    final recovered = await ReceiptRepository.open(restored.databaseFile);
    try {
      expect(await recovered.read(id(1)), isNull);
      expect((await recovered.read(id(20)))!.document.review.source, 'ocr');
      expect(await transfer(b, recovered), 0);
    } finally {
      await recovered.close();
    }
  });

  test('foreign sync invalidates a prepared restore even when the local sequence stays unchanged', () async {
    final workspace = await ReceiptWorkspace.open(
      Directory('${h.directory.path}/workspace'),
    );
    ReceiptRepository? remote;
    RestorePreview? preview;
    try {
      await workspace.repository.saveManual(command(snapshot()));
      final seed = await ReceiptRepository.restoreBackup(
        await workspace.repository.exportBackup(),
        stagingParent: h.directory,
      );
      remote = await ReceiptRepository.open(seed.databaseFile);
      final protected = await workspace.exportProtected('SYNTHETIC PASSWORD');
      preview = await workspace.prepare(protected, 'SYNTHETIC PASSWORD');
      final localSequence =
          (await workspace.repository.identity()).nextLocalSequence;
      final branch = (await remote.branches()).single;
      await remote.saveManual(
        command(
          snapshot(number: 20, branch: branch, items: [row(number: 21)]),
          mutation: 22,
        ),
      );
      await transfer(remote, workspace.repository);
      expect(
        (await workspace.repository.identity()).nextLocalSequence,
        localSequence,
      );
      await expectLater(
        workspace.activate(preview),
        throwsA(
          isA<StorageFailure>().having((e) => e.code, 'code', 'staleRestore'),
        ),
      );
      expect((await workspace.repository.history()).length, 2);
    } finally {
      if (preview != null) await workspace.discard(preview);
      await remote?.close();
      await workspace.close();
    }
  });

  void writer(sqlite.Database raw, DurableId next) {
    final old =
        raw.select('SELECT device_id FROM dataset_state').single['device_id']!
            as String;
    raw.execute('UPDATE dataset_state SET device_id = ?', [next.value]);
    raw.execute(
      'UPDATE received_cursors SET origin_device_id = ? WHERE origin_device_id = ?',
      [next.value, old],
    );
  }

  test('first import keeps branch creation with its receipt when a later writer sorts first', () async {
    writer(h.raw, id(900000));
    final empty = await h.repository.exportBackup();
    await h.repository.saveManual(command(snapshot()));
    final source = await clone();
    final raw = sqlite.sqlite3.open(peerFile!.path);
    try {
      writer(raw, id(100000));
    } finally {
      raw.close();
    }
    final branch = (await source.branches()).single;
    for (final number in [100, 110, 120]) {
      await source.saveManual(
        command(
          snapshot(
            number: number,
            branch: branch,
            items: [row(number: number + 1)],
          ),
          mutation: number + 2,
        ),
      );
    }
    final seed = await ReceiptRepository.restoreBackup(
      empty,
      stagingParent: h.directory,
    );
    final destination = await ReceiptRepository.open(seed.databaseFile);
    try {
      expect(await transfer(source, destination, limit: 3), 5);
      expect(await contents(destination), await contents(source));
    } finally {
      await destination.close();
    }
  });

  test('sequential cross-device alias handoff replays final mappings independently of origin ordering', () async {
    writer(h.raw, id(900000));
    final empty = await h.repository.exportBackup();
    await h.repository.saveManual(command(snapshot()));
    final branch = (await h.repository.branches()).single;
    final product = await h.repository.saveProduct(
      productDocument(branch),
      mutationId: id(100),
    );
    final alias = await h.repository.saveAlias(
      aliasDocument(branch, product.revision),
      mutationId: id(101),
    );
    final b = await clone();
    final raw = sqlite.sqlite3.open(peerFile!.path);
    try {
      writer(raw, id(100000));
    } finally {
      raw.close();
    }
    await h.repository.saveAlias(
      aliasDocument(
        branch,
        product.revision,
        active: false,
        head: alias.revision,
      ),
      mutationId: id(102),
    );
    await transfer(h.repository, b);
    await b.saveAlias(
      aliasDocument(branch, product.revision, number: 30),
      mutationId: id(103),
    );
    await b.verifyIntegrity();
    final seed = await ReceiptRepository.restoreBackup(
      empty,
      stagingParent: h.directory,
    );
    final c = await ReceiptRepository.open(seed.databaseFile);
    try {
      await transfer(b, c, limit: 3);
      expect(
        (await c.matchAlias(branch.id, 'TEST MILK'))!.alias.document.alias.id,
        id(30),
      );
      expect((await c.aliases(branch.id, activeOnly: false)).length, 2);
      expect(await contents(c), await contents(b));
      final restored = await ReceiptRepository.restoreBackup(
        await c.exportBackup(),
        stagingParent: h.directory,
      );
      final recovered = await ReceiptRepository.open(restored.databaseFile);
      try {
        expect(
          (await recovered.matchAlias(
            branch.id,
            'TEST MILK',
          ))!.alias.document.alias.id,
          id(30),
        );
        await recovered.verifyIntegrity();
      } finally {
        await recovered.close();
      }
    } finally {
      await c.close();
    }
  });

  for (final phase in ['projection', 'cursor', 'afterCommit']) {
    test(
      'process exit during $phase leaves a complete retryable database',
      () async {
        final b = await clone();
        final before = await state(b);
        await h.repository.saveManual(command(snapshot()));
        final batch = await h.repository.exportSyncBatch(await b.syncState());
        await peer!.close();
        peer = null;
        await h.closeConnection();
        final child = await Process.run(Platform.resolvedExecutable, [
          'run',
          'test/helpers/sync_exit.dart',
          h.file.path,
          peerFile!.path,
          phase,
        ]);
        expect(child.exitCode, 42, reason: '${child.stdout}\n${child.stderr}');
        await h.open();
        final reopened = peer = await ReceiptRepository.open(peerFile!);
        await reopened.verifyIntegrity();
        if (phase == 'afterCommit') {
          expect((await reopened.applySyncBatch(batch)).replayedEvents, 2);
        } else {
          expect(await state(reopened), before);
          expect((await reopened.applySyncBatch(batch)).appliedEvents, 2);
        }
        expect((await reopened.history()).length, 1);
        expect((await reopened.identity()).nextLocalSequence, BigInt.one);
      },
    );
  }
}
