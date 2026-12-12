import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_reader/app.dart';
import 'package:receipt_reader/receipt_import.dart';
import 'package:receipt_reader/review_page.dart';

import '../packages/receipt_parser/test/fixtures/deposit_receipt.dart';
import '../packages/receipt_parser/test/fixtures/drifting_prices.dart';
import 'support/fake_store.dart';
import 'support/legacy_review_draft.dart';
import 'ocr_review_guidance_test.dart' show reveal, tap;

Future<FakeStore> _open(
  WidgetTester tester, {
  bool compact = false,
  bool normalizedDeposit = false,
  bool missingPackUnit = false,
  bool driftingPrices = false,
}) async {
  tester.view.physicalSize = compact
      ? const Size(360, 960)
      : const Size(1400, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  // Synthetic pixels and seeded geometry; no engine accuracy or real DB claim.
  final evidence = (await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(600, 650);
    picture.dispose();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return ReceiptEvidence.decode(bytes!.buffer.asUint8List());
  }))!;
  addTearDown(evidence.dispose);
  final store = FakeStore();
  ReceiptDraft draft() {
    if (driftingPrices) {
      final page = driftingPriceReceipt();
      final layout = proposeLayout(page);
      expect(layout.available, isTrue);
      return parseReceipt(
        page,
        itemTop: layout.itemTop!,
        priceColumnLeft: layout.priceColumnLeft!,
      );
    }
    return depositDraft(
      missingPackUnit
          ? depositReceipt(
              product: 'TEST COLA 4X0,25. TLK',
              productQuantity: '',
            )
          : normalizedDeposit
          ? depositReceipt(depositAmount: '0, 80')
          : null,
    );
  }

  final preparedDraft = legacyReviewDraft(draft());
  await tester.pumpWidget(ReceiptReaderApp(storageOpener: () async => store));
  await tester.pumpAndSettle();
  Navigator.of(tester.element(find.byKey(const Key('open-history')))).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          ReviewPage(draft: preparedDraft, evidence: evidence, store: store),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

Finder _deposit(int index) => find.byWidgetPredicate(
  (widget) =>
      widget is DropdownButtonFormField<Object> &&
      widget.key is ValueKey &&
      (widget.key as ValueKey).value.toString().startsWith(
        'ocr-deposit-$index-',
      ),
);

Future<Object?> _parent(WidgetTester tester, int index) async {
  if (tester.view.physicalSize.width / tester.view.devicePixelRatio < 600) {
    await tap(tester, 'expand-row-$index');
  }
  await reveal(tester, 'quantity-panel-$index');
  await tester.ensureVisible(_deposit(index));
  await tester.pumpAndSettle();
  return tester.state<FormFieldState<Object>>(_deposit(index)).value;
}

void main() {
  testWidgets(
    'a drifting price column retains the first rows and deposit without manual edits',
    (tester) async {
      final store = await _open(tester, compact: true, driftingPrices: true);
      expect(await _parent(tester, 1), isNotNull);
      expect(find.byKey(const Key('problem-progress')), findsNothing);
      await reveal(tester, 'ocr-save');
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('ocr-save')))
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.byKey(const Key('ocr-save')));
      await tester.pumpAndSettle();
      final document = ReceiptDocumentCodec.decode(
        ReceiptDocumentCodec.encode(store.saved.single.document),
      );
      final rows = document.snapshot.items;
      expect(rows.map((r) => r.cents.toInt()), [
        240,
        80,
        120,
        200,
        100,
        160,
        100,
      ]);
      expect(rows[1].parentItemId, rows[0].id);
      expect(rows[1].quantityValue, BigInt.from(4000000));
      expect(rows[2].quantityValue, BigInt.from(2000000));
      expect(rows[2].rateMicros, BigInt.from(600000));
      expect(document.snapshot.totalCents, BigInt.from(1000));
    },
  );
  testWidgets(
    'a readable multipack count links its deposit without repairing the missing volume unit',
    (tester) async {
      final store = await _open(tester, compact: true, missingPackUnit: true);
      expect(await _parent(tester, 1), isNotNull);
      expect(await _parent(tester, 3), isNotNull);
      expect(find.byKey(const Key('problem-progress')), findsNothing);
      await reveal(tester, 'ocr-save');
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('ocr-save')))
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.byKey(const Key('ocr-save')));
      await tester.pumpAndSettle();
      final document = ReceiptDocumentCodec.decode(
        ReceiptDocumentCodec.encode(store.saved.single.document),
      );
      final rows = document.snapshot.items;
      expect(rows[0].name, 'TEST COLA 4X0,25. TLK');
      expect(rows[0].quantityValue, isNull);
      expect(rows[0].cents, BigInt.from(160));
      expect(rows[1].parentItemId, rows[0].id);
      expect(rows[1].quantityValue, BigInt.from(4000000));
      expect(rows[1].cents, BigInt.from(80));
      expect(document.snapshot.totalCents, BigInt.from(650));
    },
  );
  testWidgets(
    'changing the explicit pack count clears the automatic deposit parent',
    (tester) async {
      final store = await _open(tester, missingPackUnit: true);
      expect(await _parent(tester, 1), isNotNull);
      await reveal(tester, 'row-name-0');
      await tester.enterText(
        find.byKey(const Key('row-name-0')),
        'TEST COLA 5X0,25. TLK',
      );
      await tester.pumpAndSettle();
      expect(await _parent(tester, 1), isNull);
      await reveal(tester, 'ocr-save');
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('ocr-save')))
            .onPressed,
        isNull,
      );
      expect(store.saved, isEmpty);
    },
  );
  testWidgets(
    'deposit confirmation shows live product context and reopens after reassignment',
    (tester) async {
      await _open(tester, compact: true, normalizedDeposit: true);
      await reveal(tester, 'problem-row-summary');
      final summary = find.byKey(const Key('problem-row-summary'));
      expect(
        find.descendant(
          of: summary,
          matching: find.text('TEST DRINK 0,25L TLK'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summary, matching: find.text('4 kpl')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summary, matching: find.text('0,20 €/kpl')),
        findsOneWidget,
      );
      await reveal(tester, 'problem-accept');
      await tester.tap(find.byKey(const Key('problem-accept')));
      await tester.pumpAndSettle();
      await reveal(tester, 'problem-progress');
      expect(find.text('Käsitelty 1/1'), findsOneWidget);
      await tap(tester, 'expand-row-4');
      await reveal(tester, 'row-name-4');
      await tester.enterText(
        find.byKey(const Key('row-name-4')),
        'RENAMED FOOD',
      );
      await tester.pumpAndSettle();
      await reveal(tester, 'problem-progress');
      expect(find.text('Käsitelty 1/1'), findsOneWidget);
      await _parent(tester, 1);
      await tester.tap(_deposit(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Erillinen pantti tai pantin palautus').last);
      await tester.pumpAndSettle();
      await reveal(tester, 'problem-progress');
      expect(find.text('Käsitelty 0/1'), findsOneWidget);
      expect(
        find.descendant(
          of: summary,
          matching: find.text('Erillinen pantti tai pantin palautus'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: summary,
          matching: find.text('TEST DRINK 0,25L TLK'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
  for (final compact in [false, true]) {
    testWidgets(
      'supported deposits save without relationship selections: compact=$compact',
      (tester) async {
        final store = await _open(tester, compact: compact);
        expect(await _parent(tester, 1), isNotNull);
        expect(await _parent(tester, 3), isNotNull);
        expect(store.saved, isEmpty);
        await reveal(tester, 'ocr-save');
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('ocr-save')))
              .onPressed,
          isNotNull,
        );
        await tester.tap(find.byKey(const Key('ocr-save')));
        await tester.pumpAndSettle();
        final document = store.saved.single.document;
        final receipt = ReceiptDocumentCodec.decode(
          ReceiptDocumentCodec.encode(document),
        ).snapshot;
        expect(receipt.totalCents, BigInt.from(650));
        expect(receipt.items.map((row) => row.cents), [
          BigInt.from(160),
          BigInt.from(80),
          BigInt.from(150),
          BigInt.from(60),
          BigInt.from(200),
        ]);
        expect(receipt.items[1].parentItemId, receipt.items[0].id);
        expect(receipt.items[3].parentItemId, receipt.items[2].id);
        expect(receipt.items[1].quantityValue, BigInt.from(4000000));
        expect(receipt.items[3].quantityValue, BigInt.from(3000000));
        expect(receipt.items[2].quantityValue, isNull);
        expect(receipt.items[0].rateMicros, BigInt.from(400000));
        expect(receipt.items[1].rateMicros, BigInt.from(200000));
        expect(document.review.source, 'ocr');
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'supported corrections retain proposals; unsupported parent edits invalidate only its link',
    (tester) async {
      await _open(tester);
      final first = await _parent(tester, 1);
      final second = await _parent(tester, 3);
      await reveal(tester, 'row-name-4');
      await tester.enterText(
        find.byKey(const Key('row-name-4')),
        'RENAMED FOOD',
      );
      await tester.pumpAndSettle();
      expect(await _parent(tester, 1), same(first));
      expect(await _parent(tester, 3), same(second));
      await reveal(tester, 'row-name-0');
      await tester.enterText(
        find.byKey(const Key('row-name-0')),
        'TEST DRINK 0,30L TLK',
      );
      await tester.pumpAndSettle();
      expect(await _parent(tester, 1), same(first));
      await reveal(tester, 'row-name-0');
      await tester.enterText(
        find.byKey(const Key('row-name-0')),
        'TEST FOOD TLK',
      );
      await tester.pumpAndSettle();
      expect(await _parent(tester, 1), isNull);
      expect(await _parent(tester, 3), same(second));
    },
  );
  testWidgets(
    'explicit standalone choice survives edits; removed parents cannot leave stale proposals',
    (tester) async {
      await _open(tester);
      await _parent(tester, 1);
      await tester.tap(_deposit(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Erillinen pantti tai pantin palautus').last);
      await tester.pumpAndSettle();
      await reveal(tester, 'row-name-0');
      await tester.enterText(
        find.byKey(const Key('row-name-0')),
        'RENAMED DRINK',
      );
      await tester.pumpAndSettle();
      expect(await _parent(tester, 1), 'standalone');
      await reveal(tester, 'remove-row-2');
      await tester.tap(find.byKey(const Key('remove-row-2')));
      await tester.pumpAndSettle();
      expect(await _parent(tester, 2), isNull);
      expect(await _parent(tester, 1), 'standalone');
    },
  );
}
