import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_reader/finding_review.dart';
import 'package:receipt_reader/receipt_evidence_painter.dart';
import 'package:receipt_reader/review_row_summary.dart';
import 'package:receipt_reader/review_value_editor.dart';

import 'finnish_receipt_review_test.dart' show open, reveal, tap;

void main() => runReviewValueEditorTests();

void runReviewValueEditorTests({bool native = false}) {
  TextField field(WidgetTester t, String name) =>
      t.widget<TextField>(find.byKey(ValueKey('value-editor-$name')));
  Future<void> apply(WidgetTester t) async {
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('apply-row-values')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('apply-row-values')));
    await t.pumpAndSettle();
  }

  testWidgets(
    'focused edits show arithmetic without changing the posted amount or approving it',
    (t) async {
      final store = await open(t, 'quantity_mismatch');
      await tap(t, 'edit-review-rate');
      expect(
        t.widget<ReviewValueEditor>(find.byType(ReviewValueEditor)).focus,
        ReviewValueField.rate,
      );
      final rate = find.descendant(
        of: find.byKey(const Key('value-editor-rate')),
        matching: find.byType(EditableText),
      );
      expect(t.widget<EditableText>(rate).focusNode.hasFocus, isTrue);
      expect(find.text('-0,01 €'), findsWidgets);
      await t.enterText(find.byKey(const Key('value-editor-rate')), '2,00');
      await t.pumpAndSettle();
      expect(field(t, 'amount').controller!.text, '1,43');
      expect(find.text('1,50 €'), findsOneWidget);
      expect(find.text('0,07 €'), findsOneWidget);
      await apply(t);
      await reveal(t, 'problem-progress');
      expect(find.text('Käsitelty 0/1'), findsOneWidget);
      expect(find.byKey(const Key('problem-accept')), findsNothing);
      await reveal(t, 'ocr-save');
      expect(
        t.widget<FilledButton>(find.byKey(const Key('ocr-save'))).onPressed,
        isNull,
      );
      expect(store.saved, isEmpty);
      // A genuine correction makes the arithmetic resolvable, with a separate
      // explicit approval still required before saving.
      await tap(t, 'edit-review-quantity');
      await t.enterText(
        find.byKey(const Key('value-editor-quantity')),
        '0,715',
      );
      await apply(t);
      await reveal(t, 'problem-progress');
      expect(find.text('Käsitelty 0/1'), findsOneWidget);
      await tap(t, 'problem-accept');
      await tap(t, 'ocr-save');
      final saved = store.saved.single.document;
      expect(saved.snapshot.items.first.cents, BigInt.from(143));
      expect(saved.snapshot.items.first.quantityValue, BigInt.from(715000));
      expect(saved.snapshot.items.first.rateMicros, BigInt.from(2000000));
    },
  );

  testWidgets(
    'cancel and unchanged apply preserve promotion approval; a price edit reopens it',
    (t) async {
      final store = await open(t, 'net_price_explanations');
      await tap(t, 'problem-accept');
      await tap(t, 'edit-review-amount');
      await t.enterText(find.byKey(const Key('value-editor-amount')), '1,50');
      await t.tap(find.text('Peruuta'));
      await t.pumpAndSettle();
      await reveal(t, 'problem-progress');
      expect(find.text('Käsitelty 1/1'), findsOneWidget);
      expect(
        t
            .widget<ReviewRowSummary>(
              find.byKey(const Key('problem-row-summary')),
            )
            .row
            .amount,
        '1,49',
      );
      await tap(t, 'edit-review-amount');
      await apply(t);
      await reveal(t, 'problem-progress');
      expect(find.text('Käsitelty 1/1'), findsOneWidget);
      await tap(t, 'edit-review-amount');
      await t.enterText(find.byKey(const Key('value-editor-amount')), '1,50');
      await apply(t);
      await reveal(t, 'problem-progress');
      expect(find.text('Käsitelty 0/1'), findsOneWidget);
      expect(find.byKey(const Key('problem-accept')), findsNothing);
      expect(store.saved, isEmpty);
    },
  );

  testWidgets(
    'short context crops stay bounded and raw text is available on demand',
    (t) async {
      await open(t, 'net_price_explanations');
      await reveal(t, 'problem-progress');
      final panel = t.widget<FindingReviewPanel>(
        find.byType(FindingReviewPanel),
      );
      expect(panel.evidenceWords!.any((w) => w.text == 'JOGURTTI'), isTrue);
      final crop = find.byType(ReceiptEvidenceCrop);
      expect(t.getSize(crop).height, lessThanOrEqualTo(180));
      expect(find.byType(SelectableText), findsNothing);
      await tap(t, 'problem-source-text');
      expect(find.byType(SelectableText), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsWidgets);
    },
  );

  testWidgets(
    'refund editor supports signed values and fits enlarged compact screens',
    (t) async {
      await open(t, 'quantity_mismatch');
      // Native IME insets remain in the emulator's real pixel coordinates.
      // Preserve its height when narrowing the synthetic test viewport; the
      // widget run separately verifies the 320 x 960 enlarged-text layout.
      t.view.physicalSize = Size(320, native ? 2400 : 960);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      await tap(t, 'edit-review-quantity');
      await t.enterText(
        find.byKey(const Key('value-editor-quantity')),
        '-0,500',
      );
      await t.enterText(find.byKey(const Key('value-editor-rate')), '2,00');
      await t.enterText(find.byKey(const Key('value-editor-amount')), '-1,00');
      await t.enterText(
        find.byKey(const Key('value-editor-name')),
        'test õmena',
      );
      await apply(t);
      await reveal(t, 'problem-progress');
      final row = t
          .widget<ReviewRowSummary>(
            find.byKey(const Key('problem-row-summary')),
          )
          .row;
      expect(row.quantityState, QuantityReviewState.matched);
      expect(row.name, 'TEST ÕMENA');
      expect(row.amount, '-1,00');
      expect(t.takeException(), isNull);
    },
  );
}
