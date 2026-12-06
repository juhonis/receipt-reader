import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_reader/finding_review.dart';

import 'finnish_receipt_review_test.dart' show open, reveal, tap;

void main() => runPromotionReviewTests();

void runPromotionReviewTests() {
  testWidgets(
    'one product-specific action accounts for both explanation lines without a second discount',
    (t) async {
      final store = await open(t, 'net_price_explanations');
      await reveal(t, 'problem-progress');
      final panel = t.widget<FindingReviewPanel>(
        find.byType(FindingReviewPanel),
      );
      expect(panel.total, 1);
      expect(panel.group.indices.length, 2);
      expect(find.text('1,99 € − 0,50 € = 1,49 €'), findsOneWidget);
      expect(find.text('JOGURTTI'), findsWidgets);
      await tap(t, 'problem-accept');
      await reveal(t, 'row-name-1');
      await t.enterText(find.byKey(const Key('row-name-1')), 'COLD JUICE');
      await t.pumpAndSettle();
      await reveal(t, 'problem-progress');
      expect(find.text('Käsitelty 1/1'), findsOneWidget);
      await reveal(t, 'row-amount-0');
      await t.enterText(find.byKey(const Key('row-amount-0')), '1,50');
      await t.pumpAndSettle();
      await reveal(t, 'problem-progress');
      expect(find.text('Käsitelty 0/1'), findsOneWidget);
      expect(find.byKey(const Key('problem-accept')), findsNothing);
      await reveal(t, 'row-amount-0');
      await t.enterText(find.byKey(const Key('row-amount-0')), '1,49');
      await t.pumpAndSettle();
      await tap(t, 'problem-accept');
      await tap(t, 'ocr-save');
      final document = ReceiptDocumentCodec.decode(
        ReceiptDocumentCodec.encode(store.saved.single.document),
      );
      expect(document.snapshot.items.map((r) => r.cents), [
        BigInt.from(149),
        BigInt.from(200),
      ]);
      expect(document.snapshot.totalCents, BigInt.from(349));
      final decisions = (document.review as OcrReviewRecord).decisions;
      expect(decisions.length, 2);
      expect(
        decisions.every(
          (d) => d.relationshipKind == ReviewRelationshipKind.explanatoryPrice,
        ),
        isTrue,
      );
      expect(
        decisions.every(
          (d) => d.targetRowId == document.snapshot.items.first.id,
        ),
        isTrue,
      );
    },
  );
  testWidgets(
    'promotion detail preselects the product and cancellation changes nothing',
    (t) async {
      final store = await open(t, 'net_price_explanations');
      await reveal(t, 'problem-progress');
      final panel = t.widget<FindingReviewPanel>(
        find.byType(FindingReviewPanel),
      );
      await tap(t, 'finding-${panel.group.indices.first}');
      final target = find.byKey(
        const Key('relationship-target-explanatoryPrice'),
      );
      expect(t.state<FormFieldState<Object>>(target).value, isNotNull);
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('confirm-relationship')))
            .onPressed,
        isNotNull,
      );
      await t.tap(find.text('Sulje').last);
      await t.pumpAndSettle();
      await reveal(t, 'problem-progress');
      expect(find.text('Käsitelty 0/1'), findsOneWidget);
      expect(store.saved, isEmpty);
    },
  );
}
