# Migration and encrypted recovery checks

The shared rehearsal upgrades populated released schemas 1–9 to the
[current schema](local-storage-contract.md#compatibility), exercises catalog/spending/
price APIs, and restores encrypted history. It runs in the Dart storage suite and
native Windows/Android integration tests using isolated synthetic data.

## Historical fixtures

The [fixture builder](../packages/receipt_storage/test/support/released_database.dart)
creates each database from its committed generated Drift schema and copies only
compatible synthetic history from a closed seed. It never lowers a current file's
version flag. These are schema-compatibility fixtures, not archived databases from
historical application binaries.

| Source schema | History used in the shared rehearsal |
| --- | --- |
| 1 | Manual correction, reserved retired rows, deposit, discount, adjustment, negative/zero receipts and leap-day date |
| 2 | Also OCR receipt/correction with original provenance and row identity |
| 3 | Also reviewed deletion/tombstone history |
| 4–9 | Also product edits and alias activation/deactivation; history remains representable by each source schema |

Later schemas retain the same compatible seed rather than claiming that every
feature introduced by each schema is present. Focused category, saved-link,
comparison and conflict tests exercise their own newer payloads and projections.
Old schemas without product links receive links through reviewed commands only
after their real migration succeeds.

## Assertions

For each source version, the rehearsal:

1. Injects failure after final migration DDL and checks that schema SQL, user version
   and every existing table value roll back. It retries through the normal opener.
2. Compares old table values and exact backup bytes after migration. The schema-3
   deletion default is normalized explicitly. Dataset/writer identity is unchanged.
3. Adds reviewed product links, an item discount, another product revision, an alias
   and purchase. It checks reserved rows, original bytes and historical revisions.
4. Checks exact signed spending/price summaries, inclusive calendar filters,
   coverage, negative/zero receipts, adjustments, provenance and deletion exclusion.
5. Exports encrypted history, rejects wrong-password/tampering attempts without
   changes, then makes another correction to distinguish active data from the backup.
6. Restores and checks exact history/projections/reviews/retries/ownership while
   allowing the intentional fresh writer and recomputed cursor state.
7. Retries old manual commands without new events, writes on the fresh origin at
   sequence 1, reopens and checks both summaries again.
8. Returns to the retained prior slot, checks its exact export, and restores again
   to verify another fresh writer.

Future-schema and inconsistent-total fixtures must fail opening without reset.
The baseline recovered total is 4,75 € for source 1 and 6,75 € for sources 2–9.
Linked price rows total 6,00 € before item discounts and 5,00 € afterwards; whole
receipt spending includes additional rows and therefore differs. A later correction
adds 3,00 € and restoring the older backup removes it. Native callbacks also check
the restored Finnish summary screens and separate product-revision groups.

## Running the checks

Use [shared/native test procedures](testing.md), including offline Android,
application-data protection and restoration of normal build entry points:

```powershell
flutter test integration_test/migration_recovery_test.dart -d windows
flutter test integration_test/migration_recovery_test.dart -d emulator-5554 --no-uninstall
```

Run `dart test test/upgrade_recovery_test.dart` from `packages/receipt_storage`.
The [shared assertions](../packages/receipt_storage/test/support/upgrade_rehearsal.dart)
and [migration tests](../packages/receipt_storage/test/migration_test.dart) cover
released-schema compatibility and transactional failure. Focused package
[category](../packages/receipt_storage/test/category_test.dart),
[link](../packages/receipt_storage/test/product_link_review_test.dart) and
[comparison](../packages/receipt_storage/test/product_comparison_test.dart) tests
supplement the retained native rehearsal without separate per-feature entry points.

Native directories use guarded `migration-recovery-smoke-v*-*` and
`migration-recovery-refusal-*` prefixes under app support; package tests use guarded
system temporary directories. Connections close before cleanup. Normal databases
and private images are never opened. Generated-schema rehearsals do not establish
physical power-loss durability, every historical installation, native picker/provider
reliability, manufacturer transfer behavior or retained-phone acceptance.
