import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_storage/receipt_storage.dart';

import '../test/deposit_review_test.dart' show runDepositReviewChecks;
import '../test/oscillating_layout_review_test.dart'
    show runOscillatingLayoutChecks;
import '../packages/receipt_domain/test/fixtures/deposit_ocr.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  runDepositReviewChecks();
  runOscillatingLayoutChecks();
  testWidgets(
    'native SQL preserves approved deposit links and product charges after reopen',
    (tester) async {
      final support = await getApplicationSupportDirectory();
      final directory = Directory(
        '${support.path}/deposit-smoke-${DurableId.generate().value}',
      );
      await directory.create();
      ReceiptRepository? repository;
      try {
        final file = File('${directory.path}/receipts.sqlite');
        repository = await ReceiptRepository.open(file);
        final approved = approvedDepositReceipt();
        await repository.saveOcr(approved);
        await repository.close();
        repository = await ReceiptRepository.open(file);
        final saved = (await repository.read(approved.document.snapshot.id))!
            .document;
        expect(
          ReceiptDocumentCodec.encode(saved),
          ReceiptDocumentCodec.encode(approved.document),
        );
        final rows = saved.snapshot.items;
        expect(rows[1].parentItemId, rows[0].id);
        expect(rows[3].parentItemId, rows[2].id);
        expect(rows[1].quantityValue, BigInt.from(4000000));
        expect(rows[3].quantityValue, BigInt.from(3000000));
        expect(rows[0].cents, BigInt.from(160));
        expect(rows[2].cents, BigInt.from(150));
        expect(rows[2].quantityValue, isNull);
        expect(saved.snapshot.totalCents, BigInt.from(650));
        await repository.verifyIntegrity();
      } finally {
        await repository?.close();
        if (directory.parent.absolute.path != support.absolute.path ||
            !directory.path.contains('deposit-smoke-')) {
          throw StateError('unexpected_deposit_directory');
        }
        await directory.delete(recursive: true);
      }
    },
  );
}
