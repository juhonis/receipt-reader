import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_storage/receipt_storage.dart';

import '../test/finnish_receipt_review_test.dart' show open, tap;
import '../test/promotion_review_test.dart' show runPromotionReviewTests;
import '../test/review_value_editor_test.dart' show runReviewValueEditorTests;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  runReviewValueEditorTests(native: true);
  runPromotionReviewTests();
  testWidgets(
    'approved promotion keeps one net charge and two decisions after native reopen and backup recovery',
    (t) async {
      final fake = await open(t, 'net_price_explanations');
      // The isolated repository has no copy of FakeStore's existing branch.
      // Approve a new synthetic branch through the real UI instead.
      await tap(t, 'ocr-branch');
      await t.tap(find.text('Luo uusi toimipiste').last);
      await t.pumpAndSettle();
      await tap(t, 'branch');
      await t.enterText(
        find.byKey(const Key('branch')),
        'SYNTHETIC PROMOTION BRANCH',
      );
      await t.pumpAndSettle();
      await tap(t, 'problem-accept');
      await tap(t, 'ocr-save');
      final approved = fake.saved.single;
      final encoded = ReceiptDocumentCodec.encode(approved.document);
      final support = await getApplicationSupportDirectory();
      final directory = await support.createTemp('review-streamlining-smoke-');
      ReceiptRepository? repository;
      try {
        final file = File('${directory.path}/receipts.sqlite');
        repository = await ReceiptRepository.open(file);
        await repository.saveOcr(approved);
        await repository.close();
        repository = await ReceiptRepository.open(file);
        final saved = (await repository.read(approved.document.snapshot.id))!
            .document;
        expect(ReceiptDocumentCodec.encode(saved), encoded);
        expect(saved.snapshot.items.length, 2);
        expect(saved.snapshot.items.first.cents, BigInt.from(149));
        expect(saved.snapshot.totalCents, BigInt.from(349));
        expect((saved.review as OcrReviewRecord).decisions.length, 2);
        final backup = await repository.exportBackup();
        await repository.close();
        repository = null;
        final restored = await ReceiptRepository.restoreBackup(
          backup,
          stagingParent: directory,
        );
        repository = await ReceiptRepository.open(restored.databaseFile);
        expect(
          ReceiptDocumentCodec.encode(
            (await repository.read(saved.snapshot.id))!.document,
          ),
          encoded,
        );
        await repository.verifyIntegrity();
      } finally {
        await repository?.close();
        if (directory.parent.absolute.path != support.absolute.path ||
            !directory.uri.pathSegments.any(
              (s) => s.startsWith('review-streamlining-smoke-'),
            )) {
          throw StateError('unexpected_review_streamlining_directory');
        }
        await directory.delete(recursive: true);
      }
    },
  );
}
