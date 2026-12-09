# receipt_storage

Drift/SQLite repository for reviewed manual/OCR receipts, catalog revisions,
exact analytics, immutable causal history, conflict review and encrypted recovery.
The Flutter app owns private application-support files and a queued active workspace.

The [storage contract](../../docs/local-storage-contract.md) owns APIs, invariants
and [format compatibility](../../docs/local-storage-contract.md#compatibility).
See [history/search](../../docs/history-filters.md),
[catalog](../../docs/product-catalog.md), [OCR commands](../../docs/ocr-saving.md),
[backup/replay](../../docs/backup-recovery.md) and
[sync/conflicts](../../docs/sync-conflicts.md) for their specific behavior.

Run with Windows-native Dart:

```powershell
dart pub get
dart test
dart analyze
```

After changing the schema, regenerate and check the migration baseline:

```powershell
dart run build_runner build
dart run drift_dev schema dump lib/src/database.dart schema/receipt_database
dart run drift_dev schema generate schema/receipt_database test/generated
```

Commit schema source, generated database code, versioned schema snapshots and
migration helpers together. Future changes require a new schema version and a
tested transactional migration; never replace a released baseline to hide drift.
