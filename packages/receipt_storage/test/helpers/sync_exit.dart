import 'dart:io';

import 'package:drift/native.dart';
import 'package:receipt_storage/receipt_storage.dart';
import 'package:receipt_storage/src/database.dart';

class _ExitDatabase extends ReceiptDatabase {
  _ExitDatabase(File file, this.phase)
    : super(NativeDatabase(file, setup: configureSqlite));
  final String phase;
  bool armed = false;
  @override
  Future<void> customStatement(String statement, [List<Object?>? args]) async {
    await super.customStatement(statement, args);
    if (armed &&
        ((phase == 'projection' &&
                statement.startsWith('INSERT INTO receipt_items')) ||
            (phase == 'cursor' &&
                statement.startsWith('INSERT INTO received_cursors')))) {
      exit(42); // Bypass rollback, close and all cleanup deliberately.
    }
  }
}

Future<void> main(List<String> args) async {
  final sender = await ReceiptRepository.open(File(args[0]));
  final db = _ExitDatabase(File(args[1]), args[2]);
  final receiver = await ReceiptRepository.connect(db);
  final batch = await sender.exportSyncBatch(await receiver.syncState());
  db.armed = true;
  await receiver.applySyncBatch(batch);
  exit(42); // In the afterCommit case, emulate a lost acknowledgement.
}
