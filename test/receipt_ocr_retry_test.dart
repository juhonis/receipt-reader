import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_reader/receipt_import.dart';
import 'package:receipt_reader/receipt_ocr.dart';

import '../packages/receipt_parser/test/fixtures/recognition_retry.dart'
    show reading;
import '../packages/receipt_parser/test/fixtures/curved_receipt.dart'
    show curvedReceipt;
import '../packages/receipt_parser/test/fixtures/field_reading.dart' as fields;

Future<ReceiptEvidence> pixels(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  try {
    return await ReceiptEvidence.decode(
      (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
          .asUint8List(),
    );
  } finally {
    image.dispose();
  }
}

String native(
  OcrPage page, {
  int scale = 1,
  int left = 0,
  int top = 0,
  int? width,
  int? height,
}) => jsonEncode({
  'schemaVersion': 1,
  'image': {
    'width': width ?? page.width * scale,
    'height': height ?? page.height * scale,
    'orientation': 'upright',
  },
  'blocks': [
    {
      'lines': [
        for (final w in page.words)
          {
            'words': [
              {
                'text': w.text,
                'box': {
                  'left': (w.box.left - left) * scale,
                  'top': (w.box.top - top) * scale,
                  'right': (w.box.right - left) * scale,
                  'bottom': (w.box.bottom - top) * scale,
                },
              },
            ],
          },
      ],
    },
  ],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('receipt_reader/ocr');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test(
    'field crop maps both offsets and keeps unrelated financial observations',
    () async {
      final evidence = await pixels(600, 600);
      addTearDown(evidence.dispose);
      final original = fields.reading();
      final region = receiptFieldRegion(original)!;
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls++;
        if (calls == 1) return native(original);
        if (calls == 2) return native(original, scale: 2);
        final bytes = ByteData.sublistView(call.arguments as Uint8List);
        expect(bytes.getUint32(16), (region.right - region.left) * 2);
        expect(bytes.getUint32(20), (region.bottom - region.top) * 2);
        final crop = OcrPage(600, 600, [
          OcrWord('8.18', PixelBox(470, 100, 530, 120)),
        ]);
        return native(
          crop,
          scale: 2,
          left: region.left,
          top: region.top,
          width: (region.right - region.left) * 2,
          height: (region.bottom - region.top) * 2,
        );
      });
      final page = await recognizeReceipt(evidence);
      expect(calls, 3);
      final draft = fields.draft(page);
      expect(draft.rows, hasLength(3));
      expect(draft.findings, isEmpty);
      expect(draft.rows.first.cents, BigInt.from(818));
      expect(draft.rows[1].cents, BigInt.from(140));
      expect(page.words.singleWhere((w) => w.text == '8.18').box.top, 100);
    },
  );
  test('missing cross-column alignment recovers before requesting another native read', () async {
    final evidence = await pixels(800, 600);
    addTearDown(evidence.dispose);
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      calls++;
      return native(curvedReceipt());
    });
    final page = await recognizeReceipt(evidence);
    expect(calls, 1);
    final l = proposeLayout(page);
    expect(l.available, isTrue);
    final d = parseReceipt(
      page,
      itemTop: l.itemTop!,
      priceColumnLeft: l.priceColumnLeft!,
    );
    expect(d.rows, hasLength(6));
    expect(d.findings, isEmpty);
  });
  test('an enlarged pixel reading supplies missing quantity at original coordinates', () async {
    final evidence = await pixels(600, 600);
    addTearDown(evidence.dispose);
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      final bytes = ByteData.sublistView(call.arguments as Uint8List);
      expect(bytes.getUint32(16), calls == 1 ? 600 : 1200);
      expect(bytes.getUint32(20), calls == 1 ? 600 : 1200);
      return native(
        reading(quantity: calls == 1 ? 'KPL 0,60 C/KPL' : '2 KPL 0,60 EUR/KPL'),
        scale: calls == 1 ? 1 : 2,
      );
    });
    final page = await recognizeReceipt(evidence);
    expect(calls, 2);
    expect(page.width, 600);
    expect(page.height, 600);
    final layout = proposeLayout(page),
        draft = parseReceipt(
          page,
          itemTop: proposeLayout(page).itemTop!,
          priceColumnLeft: layout.priceColumnLeft!,
        );
    expect(draft.rows.first.quantity!.value, BigInt.from(2000000));
    expect(draft.rows.first.cents, BigInt.from(120));
    expect(draft.findings, isEmpty);
    expect(
      page.words.singleWhere((w) => w.text == '2 KPL 0,60 EUR/KPL').box.left,
      20,
    );
  });
  for (final failure in ['exception', 'changed price']) {
    test('retry $failure retains the valid first reading', () async {
      final evidence = await pixels(600, 600);
      addTearDown(evidence.dispose);
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (_) async {
        if (++calls == 1) return native(reading());
        if (failure == 'exception') throw PlatformException(code: 'ocr_failed');
        return native(
          reading(quantity: '2 KPL 0,65 EUR/KPL', price: '1,30', total: '2,70'),
          scale: 2,
        );
      });
      final page = await recognizeReceipt(evidence);
      expect(calls, 2);
      expect(page.words.any((w) => w.text == '2 KPL 0,60 C/KPL'), isTrue);
    });
  }
  test(
    'a crop retry translates coordinates and does not change the source image',
    () async {
      final evidence = await pixels(1000, 800);
      addTearDown(evidence.dispose);
      var calls = 0;
      OcrPage shifted(OcrPage p) => OcrPage(1000, 800, [
        for (final w in p.words)
          OcrWord(
            w.text,
            PixelBox(
              w.box.left + 200,
              w.box.top,
              w.box.right + 200,
              w.box.bottom,
            ),
          ),
      ]);
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls++;
        final bytes = ByteData.sublistView(call.arguments as Uint8List);
        if (calls == 1) {
          return native(shifted(reading()));
        }
        if (calls == 2) {
          return native(
            shifted(
              reading(
                quantity: '2 KPL 0,65 EUR/KPL',
                price: '1,30',
                total: '2,70',
              ),
            ),
            scale: 2,
          );
        }
        expect(bytes.getUint32(16), 1180);
        expect(bytes.getUint32(20), 1600);
        return native(
          shifted(reading(quantity: '2 KPL 0,60 EUR/KPL')),
          scale: 2,
          left: 180,
          width: 1180,
          height: 1600,
        );
      });
      final page = await recognizeReceipt(evidence);
      expect(calls, 3);
      expect(page.width, 1000);
      expect(page.height, 800);
      expect(
        page.words.singleWhere((w) => w.text == '2 KPL 0,60 EUR/KPL').box.left,
        220,
      );
      expect(evidence.image.width, 1000);
      expect(evidence.image.height, 800);
      expect(evidence.isDisposed, isFalse);
    },
  );
  test(
    'cancellation during the retry awaits native completion and discards it',
    () async {
      final evidence = await pixels(600, 600);
      final started = Completer<void>(), done = Completer<String>();
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (_) {
        if (++calls == 1) return Future.value(native(reading()));
        started.complete();
        return done.future;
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
      done.complete(native(reading(quantity: '2 KPL 0,60 EUR/KPL'), scale: 2));
      await checked;
      await shutdown;
      expect(stopped, isTrue);
    },
  );
}
