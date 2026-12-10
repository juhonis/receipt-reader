import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_reader/finding_review.dart';

import 'finnish_receipt_review_test.dart' show open, reveal, tap;

void main() {
  testWidgets(
    'a complete signed promotion saves without extra review or a second discount',
    (t) async {
      final store = await open(t, 'net_price_explanations');
      expect(find.byType(FindingReviewPanel), findsNothing);
      await reveal(t, 'ocr-save');
      expect(
        t.widget<FilledButton>(find.byKey(const Key('ocr-save'))).onPressed,
        isNotNull,
      );
      expect(store.saved, isEmpty);
      await tap(t, 'ocr-save');
      final document = ReceiptDocumentCodec.decode(
        ReceiptDocumentCodec.encode(store.saved.single.document),
      );
      expect(document.snapshot.items.map((r) => r.cents), [
        BigInt.from(149),
        BigInt.from(200),
      ]);
      expect(document.snapshot.totalCents, BigInt.from(349));
      expect((document.review as OcrReviewRecord).decisions, isEmpty);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'an unsigned campaign remains explicit and cancelling changes nothing',
    (t) async {
      final store = await open(t, 'unsigned_price_explanations');
      await reveal(t, 'problem-progress');
      final panel = t.widget<FindingReviewPanel>(
        find.byType(FindingReviewPanel),
      );
      expect(panel.total, 1);
      expect(panel.group.indices, hasLength(2));
      await tap(t, 'finding-${panel.group.indices.first}');
      expect(
        find.byKey(const Key('relationship-target-explanatoryPrice')),
        findsOneWidget,
      );
      await t.tap(find.text('Sulje').last);
      await t.pumpAndSettle();
      await reveal(t, 'problem-progress');
      expect(find.text('Käsitelty 0/1'), findsOneWidget);
      await reveal(t, 'ocr-save');
      expect(
        t.widget<FilledButton>(find.byKey(const Key('ocr-save'))).onPressed,
        isNull,
      );
      expect(store.saved, isEmpty);
      await tap(t, 'problem-accept');
      await tap(t, 'ocr-save');
      final saved = ReceiptDocumentCodec.decode(
        ReceiptDocumentCodec.encode(store.saved.single.document),
      );
      expect(saved.snapshot.items.map((r) => r.cents), [
        BigInt.from(149),
        BigInt.from(200),
      ]);
      expect(saved.snapshot.totalCents, BigInt.from(349));
      final decisions = (saved.review as OcrReviewRecord).decisions;
      expect(decisions, hasLength(2));
      expect(
        decisions.every((d) => d.targetRowId == saved.snapshot.items.first.id),
        isTrue,
      );
    },
  );
}
