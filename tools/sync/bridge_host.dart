// Synthetic cross-device acceptance fixture. No application directories are read.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:receipt_storage/receipt_storage.dart';
import 'package:receipt_reader/sync/lan_sync.dart';
import 'package:receipt_reader/sync/sync_types.dart';

import '../../packages/receipt_storage/test/support.dart';

class _Vault implements SyncVault {
  Map<String, dynamic> value = {};
  @override
  Future<Map<String, dynamic>> read() async =>
      Map<String, dynamic>.from(jsonDecode(jsonEncode(value)) as Map);
  @override
  Future<void> write(Map<String, dynamic> v) async {
    value = Map<String, dynamic>.from(jsonDecode(jsonEncode(v)) as Map);
  }
}

Future<void> main(List<String> args) async {
  if (args.length != 1) throw StateError('Expected fixture output directory');
  final output = Directory(args.single).absolute;
  if (output.parent.path != Directory('build').absolute.path ||
      !output.path.endsWith('lan-bridge')) {
    throw StateError('Unexpected fixture output');
  }
  await output.create();
  final directory = await Directory.systemTemp.createTemp(
    'receipt-lan-bridge-',
  );
  final repo = await ReceiptRepository.open(
    File('${directory.path}/receipts.sqlite'),
  );
  Future<T> checked<T>(SyncBinding b, Future<T> Function() action) async {
    final i = await repo.identity();
    if (!b.active || i.datasetId != b.dataset || i.deviceId != b.device) {
      throw const LanFailure('datasetChanged');
    }
    return action();
  }

  final server = LanSyncEngine(
    host: true,
    allowLoopback: true,
    vault: _Vault(),
    local: LanLocal(
      current: () async {
        final i = await repo.identity();
        return SyncBinding(i.datasetId, i.deviceId);
      },
      state: (b) => checked(b, repo.syncState),
      export: (b, s) => checked(b, () => repo.exportSyncBatch(s, maxEvents: 3)),
      apply: (b, packet) => checked(b, () => repo.applySyncBatch(packet)),
    ),
  );
  try {
    await repo.saveManual(command(snapshot()));
    final seed = await repo.exportBackup(),
        branch = (await repo.branches()).single;
    await repo.saveManual(
      command(
        snapshot(number: 20, branch: branch, items: [row(number: 21)]),
        mutation: 22,
      ),
    );
    final offer = (await server.start('127.0.0.1')).offer!;
    final port = Uri.parse(offer.endpoint).port;
    final phoneOffer = PairingOffer(
      'https://10.0.2.2:$port',
      offer.pin,
      offer.secret,
      offer.expires,
      offer.dataset,
      offer.device,
    );
    await File('${output.path}/input.json').writeAsString(
      jsonEncode({'offer': phoneOffer.encode(), 'backup': base64Encode(seed)}),
      flush: true,
    );
    stdout.writeln('Synthetic host ready');
    final deadline = DateTime.now().add(const Duration(minutes: 5));
    while (!await File('${output.path}/stop').exists() &&
        DateTime.now().isBefore(deadline)) {
      if ((await repo.spendingSummary()).totals.receiptCount == 3) {
        await File('${output.path}/result.json').writeAsString(
          jsonEncode({
            'sha256': sha256.convert(await repo.exportBackup()).toString(),
            'receipts': 3,
          }),
          flush: true,
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  } finally {
    await server.stop();
    await repo.close();
    if (directory.parent.absolute.path != Directory.systemTemp.absolute.path ||
        !directory.path.contains('receipt-lan-bridge-')) {
      throw StateError('Unexpected cleanup target');
    }
    await directory.delete(recursive: true);
  }
}
