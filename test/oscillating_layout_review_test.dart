import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_reader/app.dart';
import 'package:receipt_reader/receipt_import.dart';
import 'package:receipt_reader/review_page.dart';

import '../packages/receipt_parser/test/fixtures/oscillating_slopes.dart';
import 'ocr_review_guidance_test.dart' show reveal;
import 'support/fake_store.dart';

void main() => runOscillatingLayoutChecks();

void runOscillatingLayoutChecks() {
  testWidgets('bounded slope oscillation opens and saves an automatic draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final evidence = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
          .drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(800, 500);
      picture.dispose();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return ReceiptEvidence.decode(bytes!.buffer.asUint8List());
    }))!;
    addTearDown(evidence.dispose);
    final store = FakeStore();
    final page = oscillatingSlopeReceipt();
    await tester.pumpWidget(ReceiptReaderApp(storageOpener: () async => store));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byKey(const Key('open-history')))).push(
      MaterialPageRoute<void>(
        builder: (_) => ReviewPage(
          evidence: evidence,
          store: store,
          recognizer: (_) async => page,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('problem-progress')), findsNothing);
    await reveal(tester, 'ocr-branch');
    await tester.tap(find.byKey(const Key('ocr-branch')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(store.branch.name).last);
    await tester.pumpAndSettle();
    await reveal(tester, 'ocr-save');
    expect(
      tester.widget<FilledButton>(find.byKey(const Key('ocr-save'))).onPressed,
      isNotNull,
    );
    expect(store.saved, isEmpty);
    await tester.tap(find.byKey(const Key('ocr-save')));
    await tester.pumpAndSettle();
    final document = ReceiptDocumentCodec.decode(
      ReceiptDocumentCodec.encode(store.saved.single.document),
    );
    expect(document.snapshot.items.map((row) => row.cents.toInt()), [120, 240]);
    expect(document.snapshot.items.map((row) => row.name), [
      'TEST FIRST',
      'TEST SECOND',
    ]);
    expect(document.snapshot.totalCents, BigInt.from(360));
    expect(tester.takeException(), isNull);
  });
}
