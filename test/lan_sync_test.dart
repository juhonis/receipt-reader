import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_domain/receipt_domain.dart' show ReviewedReceipt;
import 'package:receipt_storage/receipt_storage.dart';
import 'package:receipt_reader/sync/lan_sync.dart';
import 'package:receipt_reader/sync/sync_vault.dart';

import '../packages/receipt_storage/test/catalog_support.dart';
import '../packages/receipt_storage/test/support.dart';

class MemorySyncVault implements SyncVault {
  Map<String, dynamic> data = {};
  bool failPeerSave = false;
  bool unreadable = false;
  @override
  Future<Map<String, dynamic>> read() async {
    if (unreadable) throw const LanFailure('vault');
    return Map<String, dynamic>.from(jsonDecode(jsonEncode(data)) as Map);
  }

  @override
  Future<void> write(Map<String, dynamic> value) async {
    if (failPeerSave && value['peer'] != null) {
      failPeerSave = false;
      throw const LanFailure('vault');
    }
    data = Map<String, dynamic>.from(jsonDecode(jsonEncode(value)) as Map);
    unreadable = false;
  }
}

LanLocal localReplica(ReceiptRepository Function() current, {int limit = 3}) {
  Future<T> checked<T>(
    SyncBinding b,
    Future<T> Function(ReceiptRepository) action,
  ) async {
    final repo = current(), i = await repo.identity();
    if (!b.active || i.deviceId != b.device || i.datasetId != b.dataset) {
      throw const LanFailure('datasetChanged');
    }
    return action(repo);
  }

  return LanLocal(
    current: () async {
      final i = await current().identity();
      return SyncBinding(i.datasetId, i.deviceId);
    },
    state: (b) => checked(b, (r) => r.syncState()),
    adopt: (binding, dataset) => checked(
      binding,
      (repository) => repository.adoptEmptySyncDataset(
        expectedDataset: binding.dataset,
        expectedDevice: binding.device,
        phoneDataset: dataset,
      ),
    ),
    export: (b, s) => checked(b, (r) => r.exportSyncBatch(s, maxEvents: limit)),
    apply: (b, packet) => checked(b, (r) => r.applySyncBatch(packet)),
  );
}

void main() {
  late Harness h;
  late ReceiptRepository phone;
  late LanSyncEngine server, client;
  late MemorySyncVault hostVault, phoneVault;
  late PairingOffer offer;
  late DateTime now;
  setUp(() async {
    h = await Harness.create();
    await h.repository.saveManual(command(snapshot()));
    final restored = await ReceiptRepository.restoreBackup(
      await h.repository.exportBackup(),
      stagingParent: h.directory,
    );
    phone = await ReceiptRepository.open(restored.databaseFile);
    now = DateTime.now();
    hostVault = MemorySyncVault();
    phoneVault = MemorySyncVault();
    server = LanSyncEngine(
      local: localReplica(() => h.repository),
      vault: hostVault,
      host: true,
      allowLoopback: true,
      clock: () => now,
    );
    client = LanSyncEngine(
      local: localReplica(() => phone),
      vault: phoneVault,
      host: false,
      allowLoopback: true,
      clock: () => now,
    );
    offer = (await server.start('127.0.0.1')).offer!;
  });
  tearDown(() async {
    await client.stop();
    await server.stop();
    await phone.close();
    await h.dispose();
  });

  Future<Harness> startFreshHost() async {
    await server.stop();
    final empty = await Harness.create();
    addTearDown(empty.dispose);
    server = LanSyncEngine(
      local: localReplica(() => empty.repository),
      vault: hostVault,
      host: true,
      allowLoopback: true,
    );
    final started = await server.start('127.0.0.1');
    offer = PairingOffer.decode(started.offer!.encode(), loopback: true);
    expect(offer.acceptsImport, isTrue);
    return empty;
  }

  test(
    'paired PC reuses its fallback port after restarting reception',
    () async {
      await client.pair(offer);
      final restarted = await server.start('127.0.0.1', port: 45443);
      expect(restarted.endpoint, offer.endpoint);
      expect((await client.sync()).sent, 0);
    },
  );

  test('busy default port produces a usable alternate QR endpoint', () async {
    await server.stop();
    ServerSocket? blocker;
    try {
      blocker = await ServerSocket.bind('127.0.0.1', 45443);
    } on SocketException catch (error) {
      if (!const {10048, 98, 48}.contains(error.osError?.errorCode)) rethrow;
    }
    addTearDown(() async {
      await blocker?.close();
    });
    final started = await server.start('127.0.0.1', port: 45443);
    expect(Uri.parse(started.offer!.endpoint).port, isNot(45443));
    await client.pair(started.offer!);
    expect((await client.sync()).sent, 0);
  });

  test('empty PC adopts only after authentication, retries and imports without echoes', () async {
    final empty = await startFreshHost();
    final before = await empty.repository.identity();
    final source = await phone.identity();
    expect(before.datasetId, isNot(source.datasetId));
    final wrong = PairingOffer(
      offer.endpoint,
      offer.pin,
      'Z' * 43 + '=',
      offer.expires,
      offer.dataset,
      offer.device,
      acceptsImport: true,
    );
    await expectLater(client.pair(wrong), throwsA(isA<LanFailure>()));
    expect((await empty.repository.identity()).datasetId, before.datasetId);
    await client.forget();
    phoneVault.failPeerSave = true;
    await expectLater(client.pair(offer), throwsA(isA<LanFailure>()));
    expect((await client.info()).pendingImport, isTrue);
    await client.retryPair();
    expect((await client.sync()).sent, greaterThan(0));
    expect((await empty.repository.identity()).deviceId, before.deviceId);
    expect(await empty.repository.exportBackup(), await phone.exportBackup());
    expect((await client.sync()).sent, 0);
    expect((await server.start('127.0.0.1')).paired, isTrue);
  });

  test('first import transfers 25 receipts and orders product edits by revision, not clocks', () async {
    final empty = await startFreshHost();
    final desktop = empty.repository;
    final branch = (await phone.branches()).single;
    for (var index = 1; index < 25; index++) {
      final number = 100 + index * 10;
      await phone.saveManual(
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
    final product = await phone.saveProduct(
      productDocument(branch),
      mutationId: id(401),
    );
    await client.pair(offer);
    final imported = await client.sync();
    expect(imported.received, 0);
    expect((await desktop.spendingSummary()).totals.receiptCount, 25);
    expect(await desktop.exportBackup(), await phone.exportBackup());

    final pcEdit = await desktop.saveProduct(
      productDocument(
        branch,
        name: 'PC milk',
        head: product.revision,
        at: 9000,
      ),
      mutationId: id(402),
    );
    expect((await client.sync()).received, 1);
    expect(
      (await phone.products(branch.id)).single.document.product.canonicalName,
      'PC milk',
    );
    final phoneEdit = await phone.saveProduct(
      productDocument(
        branch,
        name: 'Phone milk',
        head: pcEdit.revision,
        at: 2000,
      ),
      mutationId: id(403),
    );
    expect((await client.sync()).sent, 1);
    expect(
      (await desktop.products(branch.id)).single.document.product.canonicalName,
      'Phone milk',
    );
    final repeat = await client.sync();
    expect((repeat.sent, repeat.received, repeat.conflicts), (0, 0, 0));

    await desktop.saveProduct(
      productDocument(
        branch,
        name: 'PC offline',
        head: phoneEdit.revision,
        at: 10000,
      ),
      mutationId: id(404),
    );
    await phone.saveProduct(
      productDocument(
        branch,
        name: 'Phone offline',
        head: phoneEdit.revision,
        at: 3000,
      ),
      mutationId: id(405),
    );
    expect((await client.sync()).conflicts, 1);
    expect((await server.info()).lastResult?.conflicts, 1);
    expect((await desktop.conflictStatus()).cases, 1);
    expect(await desktop.exportBackup(), await phone.exportBackup());
  });

  test(
    'row names sync both ways and concurrent corrections remain reviewable',
    () async {
      final desktop = h.repository;
      Future<void> rename(
        ReceiptRepository device,
        String name,
        int mutation,
      ) async {
        final receipt = (await device.history()).single;
        await device.saveManual(
          ReviewedReceipt.rowName(
            base: receipt.document,
            expectedHead: receipt.revision,
            rowId: receipt.document.snapshot.items.single.id,
            name: name,
            mutationId: id(mutation),
            reviewedAtMs: BigInt.from(1000 - mutation),
            appVersion: 'sync-test',
          ),
        );
      }

      await client.pair(offer);
      await rename(desktop, 'DESKTOP MILK', 601);
      expect((await client.sync()).received, 1);
      expect(
        (await phone.history()).single.document.snapshot.items.single.name,
        'DESKTOP MILK',
      );
      await rename(phone, 'PHONE MILK', 602);
      expect((await client.sync()).sent, 1);
      final updated =
          (await desktop.history()).single.document.snapshot.items.single;
      expect(updated.name, 'PHONE MILK');
      expect(updated.rawName, row().name);
      await rename(desktop, 'DESKTOP OFFLINE', 603);
      await rename(phone, 'PHONE OFFLINE', 604);
      expect((await client.sync()).conflicts, 1);
      expect((await desktop.conflictStatus()).cases, 1);
      expect(await desktop.exportBackup(), await phone.exportBackup());
    },
  );

  test('a PC edit after showing the code blocks adoption', () async {
    expect(offer.acceptsImport, isFalse);
    final empty = await startFreshHost();
    await empty.repository.saveManual(command(snapshot()));
    final before = await empty.repository.exportBackup();
    await expectLater(client.pair(offer), throwsA(isA<LanFailure>()));
    expect((await server.info()).paired, isFalse);
    expect(await empty.repository.exportBackup(), before);
  });

  test('strict offer and LAN-only endpoint codecs reject public/DNS/cleartext/userinfo/redirect input', () {
    expect(
      PairingOffer.decode(offer.encode(), loopback: true).encode(),
      offer.encode(),
    );
    for (final endpoint in [
      'http://192.168.1.2:45443',
      'https://example.com',
      'https://8.8.8.8',
      'https://127.0.0.1',
      'https://u:p@192.168.1.2',
      'https://192.168.1.2/path',
      'https://192.168.1.2?x=1',
    ]) {
      expect(() => lanEndpoint(endpoint), throwsA(isA<LanFailure>()));
    }
    expect(
      () => PairingOffer.decode('receipt-sync:1:invalid'),
      throwsA(isA<LanFailure>()),
    );
  });

  test('pinned pair then bounded two-way offline edits converge without echo or sequence consumption', () async {
    await client.pair(offer);
    final branch = (await phone.branches()).single;
    for (var i = 0; i < 8; i++) {
      final n = 100 + i * 10;
      await h.repository.saveManual(
        command(
          snapshot(
            number: n,
            branch: branch,
            items: [row(number: n + 1)],
          ),
          mutation: n + 2,
        ),
      );
    }
    await phone.saveManual(
      command(
        snapshot(number: 300, branch: branch, items: [row(number: 301)]),
        mutation: 302,
      ),
    );
    final next = (await phone.identity()).nextLocalSequence;
    final result = await client.sync();
    expect(result.received, 8);
    expect(result.sent, 1);
    final hostInfo = await server.info();
    expect(hostInfo.lastResult?.sent, 8);
    expect(hostInfo.lastResult?.received, 1);
    expect(hostInfo.transferring, isFalse);
    expect(
      hostInfo.lastSuccess?.millisecondsSinceEpoch,
      now.millisecondsSinceEpoch,
    );
    expect((await phone.identity()).nextLocalSequence, next);
    expect(await phone.exportBackup(), await h.repository.exportBackup());
    final again = await client.sync();
    expect(again.sent, 0);
    expect(again.received, 0);
    await client.stop();
    final reopened = LanSyncEngine(
      local: localReplica(() => phone),
      vault: phoneVault,
      host: false,
      allowLoopback: true,
    );
    expect(
      (await reopened.info()).lastSuccess?.millisecondsSinceEpoch,
      now.millisecondsSinceEpoch,
    );
    expect((await reopened.sync()).received, 0);
    await reopened.stop();
  });

  test('failed confirmation keeps both previous timestamps', () async {
    await client.pair(offer);
    expect((await server.info()).lastSuccess, isNull);
    await client.sync();
    final previous = (await server.info()).lastSuccess;
    expect(previous, isNotNull);
    now = now.add(const Duration(minutes: 2));
    hostVault.failPeerSave = true;
    await expectLater(client.sync(), throwsA(isA<LanFailure>()));
    expect((await server.info()).lastSuccess, previous);
    expect((await client.info()).lastSuccess, previous);
    expect((await server.info()).transferring, isFalse);
    await client.sync();
    expect((await server.info()).lastSuccess, isNot(previous));
    await server.forget();
    expect((await server.info()).lastSuccess, isNull);
  });

  test(
    'invalid pin, expired offer and wrong secret never pair or modify history',
    () async {
      final bytes = await phone.exportBackup();
      final badPin = PairingOffer(
        offer.endpoint,
        '0' * 64,
        offer.secret,
        offer.expires,
        offer.dataset,
        offer.device,
      );
      await expectLater(
        client.pair(badPin),
        throwsA(isA<LanFailure>().having((e) => e.code, 'code', 'certificate')),
      );
      expect(hostVault.data['peer'], isNull);
      await client.forget();
      final badSecret = PairingOffer(
        offer.endpoint,
        offer.pin,
        base64UrlEncode(List.filled(32, 0)),
        offer.expires,
        offer.dataset,
        offer.device,
      );
      await expectLater(client.pair(badSecret), throwsA(isA<LanFailure>()));
      expect(hostVault.data['peer'], isNull);
      await client.forget();
      now = now.add(const Duration(minutes: 6));
      await expectLater(
        client.pair(offer),
        throwsA(isA<LanFailure>().having((e) => e.code, 'code', 'expired')),
      );
      expect(await phone.exportBackup(), bytes);
    },
  );

  test('lost pairing acknowledgement retries identical credential even after code expiry', () async {
    phoneVault.failPeerSave = true;
    await expectLater(client.pair(offer), throwsA(isA<LanFailure>()));
    final token = (hostVault.data['peer'] as Map)['token'];
    expect((await client.info()).pending, isTrue);
    now = now.add(const Duration(minutes: 6));
    await client.retryPair();
    expect((phoneVault.data['peer'] as Map)['token'], token);
    expect((await client.info()).pending, isFalse);
    expect((await client.sync()).received, 0);
  });

  test(
    'revocation and changed dataset/writer refuse further exchange',
    () async {
      await client.pair(offer);
      await server.forget();
      await server.start('127.0.0.1');
      await expectLater(client.sync(), throwsA(isA<LanFailure>()));
      final before = await phone.exportBackup();
      phoneVault.data['peer']['local'] = id(999).value;
      await expectLater(
        client.sync(),
        throwsA(
          isA<LanFailure>().having((e) => e.code, 'code', 'datasetChanged'),
        ),
      );
      expect(await phone.exportBackup(), before);
    },
  );

  test('authenticated malformed and oversized requests commit no events or cursors', () async {
    await client.pair(offer);
    final before = await h.repository.exportBackup(),
        state = (await h.repository.syncState()).toBytes();
    final http = HttpClient(context: SecurityContext(withTrustedRoots: false));
    http.badCertificateCallback = (cert, _, _) =>
        sha256.convert(cert.der).toString() == offer.pin;
    try {
      final peer = phoneVault.data['peer'];
      for (final body in ['{}', 'x' * (ReceiptSyncLimits.maxBatchBytes + 1)]) {
        final request = await http.postUrl(
          Uri.parse('${offer.endpoint}/apply'),
        );
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${peer['token']}',
        );
        request.headers.set('x-receipt-dataset', peer['dataset']);
        request.headers.set('x-receipt-device', peer['local']);
        request.write(body);
        try {
          final response = await request.close();
          expect(response.statusCode, 403);
          await response.drain<void>();
        } on HttpException {
          expect(body.length, greaterThan(ReceiptSyncLimits.maxBatchBytes));
        }
      }
      final unauth = await http.getUrl(Uri.parse('${offer.endpoint}/state'));
      final response = await unauth.close();
      expect(response.statusCode, 403);
      await response.drain<void>();
    } finally {
      http.close(force: true);
    }
    expect(await h.repository.exportBackup(), before);
    expect((await h.repository.syncState()).toBytes(), state);
  });
  test('switching the active writer during exchange cannot write into the replacement dataset', () async {
    await client.pair(offer);
    final old = phone;
    final restored = await ReceiptRepository.restoreBackup(
      await old.exportBackup(),
      stagingParent: h.directory,
    );
    final replacement = await ReceiptRepository.open(restored.databaseFile);
    final original = await replacement.exportBackup();
    final base = localReplica(() => phone);
    await client.stop();
    client = LanSyncEngine(
      host: false,
      allowLoopback: true,
      vault: phoneVault,
      local: LanLocal(
        current: base.current,
        state: base.state,
        export: base.export,
        apply: (b, packet) async {
          final applied = await base.apply(b, packet);
          phone = replacement;
          return applied;
        },
      ),
    );
    try {
      await expectLater(
        client.sync(),
        throwsA(
          isA<LanFailure>().having((e) => e.code, 'code', 'datasetChanged'),
        ),
      );
      expect(await replacement.exportBackup(), original);
    } finally {
      phone = replacement;
      await old.close();
    }
  });
  test('connection-only reset recovers unreadable credentials without changing receipts', () async {
    await client.pair(offer);
    final before = await phone.exportBackup();
    phoneVault.unreadable = true;
    await expectLater(client.info(), throwsA(isA<LanFailure>()));
    await client.resetTrust();
    expect((await client.info()).paired, isFalse);
    expect(phoneVault.data, isEmpty);
    await server.resetTrust();
    expect(hostVault.data, isEmpty);
    expect(await phone.exportBackup(), before);
    expect(await h.repository.exportBackup(), before);
  });
}
