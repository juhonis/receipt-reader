import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_reader/app.dart';
import 'package:receipt_reader/finding_review.dart';
import 'package:receipt_reader/review_page.dart';

import '../packages/receipt_parser/test/fixtures/retail_receipt.dart';
import '../packages/receipt_parser/test/fixtures/return_receipt.dart'
    as returns;
import 'receipt_ocr_retry_test.dart' show pixels;
import 'ocr_review_guidance_test.dart' as guidance;
import 'support/fake_store.dart';

Future<void> reveal(WidgetTester t, String key) async {
  final target = find.byKey(ValueKey(key));
  if (target.evaluate().isNotEmpty) {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
  } else {
    await guidance.reveal(t, key);
  }
}

class RetailStore extends FakeStore {
  RetailStore(String name)
    : _testBranch = ReceiptBranch(
        id: DurableId.generate(),
        name: name,
        revision: RevisionId(DurableId.generate(), BigInt.one),
      );
  @override
  ReceiptBranch get branch => _testBranch;
  final ReceiptBranch _testBranch;
}

Future<void> open(WidgetTester t, OcrPage page, FakeStore store) async {
  t.view.physicalSize = const Size(411, 915);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final layout = proposeLayout(page);
  final draft = layout.available
      ? parseReceipt(
          page,
          itemTop: layout.itemTop!,
          priceColumnLeft: layout.priceColumnLeft!,
        )
      : returns.draft(page);
  final evidence = (await t.runAsync(() => pixels(page.width, page.height)))!;
  addTearDown(evidence.dispose);
  await t.pumpWidget(ReceiptReaderApp(storageOpener: () async => store));
  await t.pumpAndSettle();
  Navigator.of(t.element(find.byKey(const Key('open-history')))).push(
    MaterialPageRoute<void>(
      builder: (_) => ReviewPage(
        draft: draft,
        evidence: evidence,
        store: store,
        recognizer: (_) async => page,
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, String key) async {
  await reveal(t, key);
  await t.tap(find.byKey(ValueKey(key)));
  await t.pumpAndSettle();
}

Future<void> enter(WidgetTester t, String key, String text) async {
  await reveal(t, key);
  await t.enterText(find.byKey(ValueKey(key)), text);
  await t.pumpAndSettle();
}

Future<bool> ready(WidgetTester t) async {
  await reveal(t, 'ocr-save');
  return t.widget<FilledButton>(find.byKey(const Key('ocr-save'))).onPressed !=
      null;
}

Finder deposit() => find.byWidgetPredicate(
  (w) =>
      w is DropdownButtonFormField<Object> &&
      w.key is ValueKey &&
      (w.key as ValueKey).value.toString().startsWith('ocr-deposit-0-'),
);
void main() {
  testWidgets(
    'retail corrections retain separate observed date, quantity and payment checks through saving',
    (t) async {
      final store = RetailStore('TEST HARDWARE');
      final page = retailReceipt(
        quantity: '23,60',
        display: '7,30',
        date: '19/11/2026',
        alternateDate: '20/11/2026',
      );
      await open(t, page, store);
      expect(await ready(t), isFalse);
      await reveal(t, 'date');
      expect(
        t.widget<TextField>(find.byKey(const Key('date'))).controller!.text,
        isEmpty,
      );
      final chip = find.byKey(
        const ValueKey('ocr-observed-date-20.11.2026 10:15'),
      );
      await t.ensureVisible(chip);
      await t.tap(chip);
      await t.pumpAndSettle();
      await tap(t, 'expand-row-0');
      await tap(t, 'quantity-panel-0');
      await enter(t, 'row-quantity-0', '2');
      await enter(t, 'row-rate-0', '3,60');
      await reveal(t, 'row-unit-0');
      await t.tap(find.byKey(const Key('row-unit-0')));
      await t.pumpAndSettle();
      await t.tap(find.text('kpl').last);
      await t.pumpAndSettle();
      await tap(t, 'problem-accept');
      await reveal(t, 'problem-progress');
      final panel = t.widget<FindingReviewPanel>(
        find.byType(FindingReviewPanel),
      );
      expect(panel.group.finding.totalEvidence, isNotNull);
      expect(panel.message, contains('7,30'));
      expect(panel.message, contains('7,20'));
      await enter(t, 'total', '7,30');
      await reveal(t, 'problem-progress');
      expect(
        t.widget<FindingReviewPanel>(find.byType(FindingReviewPanel)).onAccept,
        isNull,
      );
      await enter(t, 'total', '7,20');
      await tap(t, 'problem-accept');
      expect(await ready(t), isTrue);
      await tap(t, 'ocr-save');
      final saved = ReceiptDocumentCodec.decode(
        ReceiptDocumentCodec.encode(store.saved.single.document),
      );
      expect(saved.snapshot.totalCents, BigInt.from(720));
      expect(saved.snapshot.date.day, 20);
      expect(saved.snapshot.items.single.quantityValue, BigInt.from(2000000));
      expect(saved.snapshot.items.single.rateMicros, BigInt.from(3600000));
      expect(saved.snapshot.items, hasLength(1));
    },
  );
  testWidgets('standalone negative return survives the saved document codec', (
    t,
  ) async {
    final store = RetailStore('TEST SHOP');
    await open(t, returns.page(returned: true), store);
    expect(await ready(t), isTrue);
    await tap(t, 'ocr-save');
    final document = ReceiptDocumentCodec.decode(
      ReceiptDocumentCodec.encode(store.saved.single.document),
    );
    final item = document.snapshot.items.single;
    expect(item.kind, LineKind.deposit);
    expect(item.parentItemId, isNull);
    expect(item.cents, BigInt.from(-480));
    expect(item.quantityValue, BigInt.from(-2000000));
    expect(item.rateMicros, BigInt.from(2400000));
    expect(document.snapshot.totalCents, BigInt.from(-480));
  });
  testWidgets(
    'complete negative deposit returns preselect standalone and incompatible edits clear it',
    (t) async {
      final store = RetailStore('TEST SHOP');
      await open(t, returns.page(returned: true), store);
      expect(await ready(t), isTrue);
      await tap(t, 'expand-row-0');
      await reveal(t, 'quantity-panel-0');
      await t.ensureVisible(deposit());
      await t.pumpAndSettle();
      expect(t.state<FormFieldState<Object>>(deposit()).value, 'standalone');
      await enter(t, 'row-amount-0', '4,80');
      await reveal(t, 'quantity-panel-0');
      await t.ensureVisible(deposit());
      await t.pumpAndSettle();
      expect(t.state<FormFieldState<Object>>(deposit()).value, isNull);
      expect(await ready(t), isFalse);
      expect(store.saved, isEmpty);
    },
  );
}
