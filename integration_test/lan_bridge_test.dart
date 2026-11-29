import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_storage/receipt_storage.dart';
import 'package:receipt_reader/sync/lan_sync.dart';
import 'package:receipt_reader/sync/sync_vault.dart';

import '../test/lan_sync_test.dart' show localReplica;
import '../packages/receipt_storage/test/support.dart'
    show command, snapshot, row;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const filename = String.fromEnvironment('RECEIPT_LAN_FIXTURE');
  testWidgets('Windows host and Android emulator exchange over pinned HTTPS', (
    _,
  ) async {
    if (!RegExp(r'^lan-bridge-[0-9a-f-]+\.json$').hasMatch(filename)) {
      throw StateError('Unexpected fixture name');
    }
    final parent = await getApplicationSupportDirectory();
    final inputFile = File('${parent.path}/$filename');
    final input = jsonDecode(await inputFile.readAsString()) as Map;
    final directory = await Directory(
      '${parent.path}/receipt-lan-cross-${DurableId.generate().value}',
    ).create();
    ReceiptRepository? repo;
    LanSyncEngine? client;
    try {
      final restored = await ReceiptRepository.restoreBackup(
        base64Decode(input['backup']),
        stagingParent: directory,
      );
      repo = await ReceiptRepository.open(restored.databaseFile);
      final branch = (await repo.branches()).single;
      await repo.saveManual(
        command(
          snapshot(number: 30, branch: branch, items: [row(number: 31)]),
          mutation: 32,
        ),
      );
      client = LanSyncEngine(
        host: false,
        local: localReplica(() => repo!),
        vault: ProtectedSyncVault(File('${directory.path}/vault.sqlite')),
      );
      await client.pair(PairingOffer.decode(input['offer']));
      final result = await client.sync();
      expect(result.sent, 1);
      expect(result.received, 1);
      expect((await repo.spendingSummary()).totals.receiptCount, 3);
      await File('${parent.path}/$filename.result').writeAsString(
        jsonEncode({
          'sha256': sha256.convert(await repo.exportBackup()).toString(),
          'receipts': 3,
        }),
        flush: true,
      );
    } finally {
      await client?.stop();
      await repo?.close();
      if (directory.parent.absolute.path != parent.absolute.path ||
          !directory.path.contains('receipt-lan-cross-')) {
        throw StateError('Unexpected cleanup target');
      }
      await directory.delete(recursive: true);
      await inputFile.delete();
    }
  }, skip: !Platform.isAndroid || filename.isEmpty);
}
