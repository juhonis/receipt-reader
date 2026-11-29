import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';

import 'sync_types.dart';
export 'sync_types.dart';

/// Only OS-protected ciphertext is persisted. Neither receipt backups nor the
/// receipt database contains TLS private keys, pairing secrets or peer tokens.
class ProtectedSyncVault implements SyncVault {
  ProtectedSyncVault(this.file);
  final File file;
  static const _channel = MethodChannel('receipt_reader/sync_secrets');
  Database _open() {
    final db = sqlite3.open(file.path);
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('PRAGMA synchronous = FULL');
    db.execute(
      'CREATE TABLE IF NOT EXISTS secret (id INTEGER PRIMARY KEY CHECK(id=1), sealed BLOB NOT NULL) STRICT',
    );
    return db;
  }

  @override
  Future<Map<String, dynamic>> read() async {
    if (!await file.exists()) return {};
    final db = _open();
    Uint8List? plain;
    try {
      final rows = db.select('SELECT sealed FROM secret WHERE id=1');
      if (rows.isEmpty) return {};
      final decoded = await _channel.invokeMethod<Uint8List>(
        'unprotect',
        rows.single['sealed'],
      );
      if (decoded == null || decoded.length > 256 * 1024) {
        throw const LanFailure('vault');
      }
      plain = Uint8List.fromList(decoded);
      final value = jsonDecode(utf8.decode(plain));
      if (value is! Map<String, dynamic> || value['version'] != 1) {
        throw const LanFailure('vault');
      }
      return value;
    } catch (_) {
      throw const LanFailure('vault');
    } finally {
      plain?.fillRange(0, plain.length, 0);
      db.close();
    }
  }

  @override
  Future<void> write(Map<String, dynamic> value) async {
    final bytes = Uint8List.fromList(
      utf8.encode(jsonEncode({'version': 1, ...value})),
    );
    try {
      if (bytes.length > 256 * 1024) throw const LanFailure('vault');
      final sealed = await _channel.invokeMethod<Uint8List>('protect', bytes);
      if (sealed == null) throw const LanFailure('vault');
      final db = _open();
      try {
        db.execute(
          'INSERT INTO secret VALUES (1, ?) ON CONFLICT(id) DO UPDATE SET sealed=excluded.sealed',
          [sealed],
        );
      } finally {
        db.close();
      }
    } catch (_) {
      throw const LanFailure('vault');
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }
}
