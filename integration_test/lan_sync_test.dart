import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_storage/receipt_storage.dart';
import 'package:receipt_reader/sync/lan_sync.dart';
import 'package:receipt_reader/sync/sync_vault.dart';

import '../test/lan_sync_test.dart' show localReplica;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native protected credentials, pinned TLS, pairing retry and two-way transfer',
    (tester) async {
      final parent = await getApplicationSupportDirectory();
      final name = 'receipt-lan-smoke-${DurableId.generate().value}';
      final directory = await Directory('${parent.path}/$name').create();
      ReceiptRepository? a, b;
      LanSyncEngine? server, client;
      try {
        a = await ReceiptRepository.open(File('${directory.path}/a.sqlite'));
        final snap = ReceiptSnapshot(
          id: DurableId.generate(),
          branch: ReceiptBranch(
            id: DurableId.generate(),
            name: 'SYNTHETIC LAN',
          ),
          date: StoredReceiptDate.parse('29.11.2026'),
          totalCents: BigInt.from(200),
          items: [
            ReceiptItemSnapshot(
              id: DurableId.generate(),
              name: 'TEST MILK',
              kind: LineKind.product,
              cents: BigInt.from(200),
            ),
          ],
        );
        final checks = ManualReviewChecks(
          snapshot: snap,
          mutationId: DurableId.generate(),
          expectedHeads: [],
          branchReviewed: true,
          dateReviewed: true,
          totalReviewed: true,
          reviewedRowIds: snap.items.map((r) => r.id),
        );
        await a.saveManual(
          ReviewedReceipt.manual(
            current: snap,
            expectedHeads: [],
            confirmation: checks.confirm(
              reviewedAtMs: BigInt.one,
              appVersion: 'native-lan-test',
            ),
          ),
        );
        final seed = await ReceiptRepository.restoreBackup(
          await a.exportBackup(),
          stagingParent: directory,
        );
        b = await ReceiptRepository.open(seed.databaseFile);
        final hostFile = File('${directory.path}/host-vault.sqlite'),
            phoneFile = File('${directory.path}/phone-vault.sqlite');
        final hostVault = ProtectedSyncVault(hostFile),
            phoneVault = ProtectedSyncVault(phoneFile);
        server = LanSyncEngine(
          local: localReplica(() => a!),
          vault: hostVault,
          host: true,
          allowLoopback: true,
        );
        client = LanSyncEngine(
          local: localReplica(() => b!),
          vault: phoneVault,
          host: false,
          allowLoopback: true,
        );
        final offer = (await server.start('127.0.0.1')).offer!;
        try {
          await client.pair(offer);
        } catch (_) {
          fail('Native pairing refused: ${server.lastFailureCode}');
        }
        expect((await ProtectedSyncVault(phoneFile).read())['peer'], isNotNull);
        final original = (await b.history()).single;
        await b.deleteReceipt(
          ReceiptDeletionChecks(
            document: original.document,
            expectedHead: original.revision,
            mutationId: DurableId.generate(),
            receiptReviewed: true,
          ).confirm(deletedAtMs: BigInt.two, appVersion: 'native-lan-test'),
        );
        final result = await client.sync();
        expect(result.sent, 1);
        expect(await a.read(snap.id), isNull);
        expect(await a.exportBackup(), await b.exportBackup());
        final cipherText = latin1.decode(await phoneFile.readAsBytes());
        final peer = (await phoneVault.read())['peer'] as Map;
        expect(cipherText, isNot(contains(peer['token'])));
        expect(
          latin1.decode(await hostFile.readAsBytes()),
          isNot(contains('PRIVATE KEY')),
        );
        if (Platform.isAndroid) {
          final policy = await const MethodChannel(
            'receipt_reader/sync_secrets',
          ).invokeMapMethod<String, dynamic>('networkPolicy');
          expect(
            policy?['roots'],
            0,
            reason: 'Java SDKs must have no trusted HTTPS roots',
          );
          expect(policy?['cleartext'], isFalse);
        }
        await server.forget();
        await expectLater(client.sync(), throwsA(isA<LanFailure>()));
      } finally {
        await client?.stop();
        await server?.stop();
        await b?.close();
        await a?.close();
        if (directory.absolute.parent.path != parent.absolute.path ||
            directory.uri.pathSegments.where((s) => s.isNotEmpty).last !=
                name) {
          throw StateError('Unexpected LAN test directory');
        }
        await directory.delete(recursive: true);
      }
    },
  );
}
