import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_reader/app.dart';
import 'package:receipt_reader/receipt_import.dart';
import 'package:receipt_reader/receipt_ocr.dart';
import 'package:receipt_reader/review_page.dart';

import '../packages/receipt_parser/test/fixtures/deposit_receipt.dart';
import 'ocr_review_guidance_test.dart' show reveal;
import 'support/fake_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('receipt_reader/ocr');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test(
    'Android adapter retains native edge bounds without rejecting the image',
    () async {
      final evidence = await ReceiptEvidence.decode(
        await File('test/fixtures/rotated.jpg').readAsBytes(),
      );
      addTearDown(evidence.dispose);
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => jsonEncode({
          'schemaVersion': 1,
          'image': {'width': 8, 'height': 12, 'orientation': 'upright'},
          'blocks': [
            {
              'lines': [
                {
                  'words': [
                    {
                      'text': 'EDGE',
                      'box': {'left': 1, 'top': 10, 'right': 7, 'bottom': 14},
                    },
                  ],
                },
              ],
            },
          ],
        }),
      );
      final page = await recognizeReceipt(evidence);
      expect(page.words.single.box.bottom, 12);
      expect(page.words.single.sourceBox!.bottom, 14);
      expect(page.words.single.text, 'EDGE');
      expect(evidence.isDisposed, isFalse);
    },
  );

  test(
    'adapter validates dimensions and preserves upright image lifetime',
    () async {
      final evidence = await ReceiptEvidence.decode(
        await File('test/fixtures/rotated.jpg').readAsBytes(),
      );
      var width = 8;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'recognize');
        expect(call.arguments, isA<Uint8List>());
        return jsonEncode({
          'schemaVersion': 1,
          'image': {'width': width, 'height': 12, 'orientation': 'upright'},
          'blocks': [],
        });
      });
      expect((await recognizeReceipt(evidence)).height, 12);
      expect(evidence.isDisposed, isFalse);
      width = 12;
      await expectLater(recognizeReceipt(evidence), throwsFormatException);
      evidence.dispose();
    },
  );

  test('cancelled recognition observes native shutdown before retry', () async {
    final evidence = await ReceiptEvidence.decode(
      await File('test/fixtures/rotated.jpg').readAsBytes(),
    );
    final started = Completer<void>(), native = Completer<String>();
    messenger.setMockMethodCallHandler(channel, (_) {
      started.complete();
      return native.future;
    });
    final request = ReceiptRecognition(evidence);
    final checked = expectLater(request.result, throwsFormatException);
    await started.future;
    request.cancel();
    evidence.dispose();
    var stopped = false;
    final shutdown = request.stopped.then((_) => stopped = true);
    await Future<void>.value();
    expect(stopped, isFalse);
    native.complete('{}');
    await checked;
    await shutdown;
    expect(stopped, isTrue);
    expect(evidence.isDisposed, isTrue);
  });
  runRecognitionPreparationTests();
}

OcrPage _page() => OcrPage(600, 650, [
  OcrWord('SYNTHETIC BRANCH', PixelBox(20, 15, 300, 31)),
  OcrWord('15.11.2026', PixelBox(20, 45, 200, 61)),
  OcrWord('MILK', PixelBox(20, 150, 200, 166)),
  OcrWord('2,00', PixelBox(500, 150, 550, 166)),
  OcrWord('BREAD', PixelBox(20, 250, 200, 266)),
  OcrWord('3,00', PixelBox(500, 250, 550, 266)),
  OcrWord('YHTEENSÄ', PixelBox(20, 400, 200, 416)),
  OcrWord('5,00', PixelBox(500, 400, 550, 416)),
]);

Future<ReceiptEvidence> _open(
  WidgetTester tester,
  Future<OcrPage> Function(ReceiptEvidence) recognize, {
  FakeStore? store,
  bool compact = false,
  ReceiptDraft? draft,
}) async {
  tester.view.physicalSize = compact
      ? const Size(360, 960)
      : const Size(1400, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  // Invented geometry and in-memory pixels test the lifecycle, not OCR accuracy.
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
  await tester.pumpWidget(const ReceiptReaderApp());
  Navigator.of(tester.element(find.text('Kokeile kuitin tarkistusta'))).push(
    MaterialPageRoute<void>(
      builder: (_) => ReviewPage(
        evidence: evidence,
        recognizer: recognize,
        store: store,
        draft: draft,
      ),
    ),
  );
  // Pending recognition animates progress, so do not wait for it to settle.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return evidence;
}

/// Also exercised on native Windows/Android, without real receipt data.
void runRecognitionPreparationTests() {
  testWidgets('unsupported layout offers explicitly manual boundaries', (
    tester,
  ) async {
    await _open(tester, (_) async => OcrPage(600, 650, []));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ocr-layout-unavailable')), findsOneWidget);
    expect(find.byKey(const Key('ocr-draft-blocked')), findsNothing);
    expect(find.byKey(const Key('ocr-layout-item-top')), findsNothing);
    await tester.tap(find.byKey(const Key('ocr-manual-layout')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Aloitusrajat ovat esimerkkejä'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('ocr-use-layout')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ocr-draft-blocked')), findsOneWidget);
    expect(find.byKey(const Key('review-complete')), findsNothing);
  });

  testWidgets('financial edits prevent a failed recognition retry', (
    tester,
  ) async {
    await _open(tester, (_) async => throw const FormatException());
    await tester.pumpAndSettle();
    expect(find.textContaining('Tekstintunnistus epäonnistui'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('date')), '1.12.2026');
    await tester.pump();
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const Key('recognize')))
          .onPressed,
      isNull,
    );
    expect(find.text('1.12.2026'), findsOneWidget);
  });

  testWidgets(
    'late completion after closing disposes evidence and is ignored',
    (tester) async {
      final pending = Completer<OcrPage>();
      final evidence = await _open(tester, (_) => pending.future);
      expect(find.byKey(const Key('ocr-preparing')), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(evidence.isDisposed, isTrue);
      pending.complete(_page());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('ocr-draft-blocked')), findsNothing);
    },
  );

  testWidgets(
    'startup failure clears on retry without discarding branch edits',
    (tester) async {
      var attempts = 0;
      await _open(tester, (_) async {
        if (++attempts == 1) {
          throw PlatformException(
            code: 'ocr_failed',
            message: 'PRIVATE DETAIL',
          );
        }
        return _page();
      });
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Tekstintunnistus epäonnistui'),
        findsOneWidget,
      );
      expect(find.textContaining('PRIVATE DETAIL'), findsNothing);
      await tester.enterText(find.byKey(const Key('branch')), 'My store');
      await tester.tap(find.byKey(const Key('recognize')));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.textContaining('Tekstintunnistus epäonnistui'), findsNothing);
      expect(find.byKey(const Key('ocr-draft-blocked')), findsOneWidget);
      expect(find.text('My store'), findsOneWidget);
    },
  );

  testWidgets(
    'cancel and retry ignore older results even after the retry completes',
    (tester) async {
      final older = Completer<OcrPage>(), newer = Completer<OcrPage>();
      var calls = 0;
      await _open(tester, (_) => ++calls == 1 ? older.future : newer.future);
      expect(calls, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 1);
      await tester.tap(find.byKey(const Key('ocr-cancel')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ocr-preparing')), findsNothing);
      expect(find.textContaining('Tekstintunnistus peruttiin'), findsOneWidget);
      await tester.tap(find.byKey(const Key('recognize')));
      await tester.pump();
      newer.complete(_page());
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.byKey(const Key('ocr-draft-blocked')), findsOneWidget);
      older.completeError(const FormatException('stale failure'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tekstintunnistus epäonnistui'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cancelled completion cannot overwrite subsequent financial edits',
    (tester) async {
      final pending = Completer<OcrPage>();
      await _open(tester, (_) => pending.future);
      await tester.tap(find.byKey(const Key('ocr-cancel')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('date')), '1.12.2026');
      pending.complete(_page());
      await tester.pumpAndSettle();
      expect(find.text('1.12.2026'), findsOneWidget);
      expect(find.byKey(const Key('ocr-draft-blocked')), findsNothing);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('recognize')))
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets(
    'automatic draft keeps source and layout inspection available after edits',
    (tester) async {
      final page = _page();
      var calls = 0;
      await _open(tester, (_) async {
        calls++;
        return page;
      });
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.byKey(const Key('ocr-draft-blocked')), findsOneWidget);
      expect(find.byKey(const Key('ocr-use-layout')), findsNothing);
      expect(find.text('5,00'), findsOneWidget);
      await reveal(tester, 'row-name-0');
      await tester.enterText(
        find.byKey(const Key('row-name-0')),
        'Corrected milk',
      );
      await tester.pumpAndSettle();
      expect(page.words[2].text, 'MILK');
      expect(find.text('Corrected milk'), findsOneWidget);
      await reveal(tester, 'inspect-layout');
      await tester.tap(find.byKey(const Key('inspect-layout')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('layout-overlay')), findsOneWidget);
      expect(find.byKey(const Key('repair-item-top')), findsOneWidget);
      expect(calls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('an already prepared draft never starts recognition again', (
    tester,
  ) async {
    var calls = 0;
    await _open(tester, (_) async {
      calls++;
      return _page();
    }, draft: depositDraft());
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.byKey(const Key('ocr-preparing')), findsNothing);
  });

  for (final compact in [false, true]) {
    testWidgets(
      'automatic deposit draft needs only final save: compact=$compact',
      (tester) async {
        final store = FakeStore();
        await _open(
          tester,
          (_) async => depositReceipt(),
          store: store,
          compact: compact,
        );
        await tester.pumpAndSettle();
        expect(store.saved, isEmpty);
        expect(find.byKey(const Key('recognize')), findsNothing);
        expect(find.byKey(const Key('ocr-use-layout')), findsNothing);
        await reveal(tester, 'ocr-save');
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('ocr-save')))
              .onPressed,
          isNotNull,
        );
        await tester.tap(find.byKey(const Key('ocr-save')));
        await tester.pumpAndSettle();
        final receipt = store.saved.single.document.snapshot;
        expect(receipt.totalCents, BigInt.from(650));
        expect(receipt.items.length, 5);
        expect(receipt.items[1].parentItemId, receipt.items[0].id);
        expect(receipt.items[3].parentItemId, receipt.items[2].id);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
