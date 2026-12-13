import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_reader/app.dart';
import 'package:receipt_reader/sync_page.dart';
import 'package:receipt_reader/sync_service.dart';
import 'package:receipt_reader/sync/pairing_camera.dart';
import 'package:qr_flutter/qr_flutter.dart';

class FakeLanService implements LanSyncService {
  FakeLanService({this.host = false, this.acceptsImport = false});
  final bool acceptsImport;
  final bool host;
  bool paired = false, listening = false, pending = false;
  int starts = 0, stops = 0, pairs = 0, syncs = 0, forgets = 0, retries = 0;
  Future<void>? gate;
  String? failure;
  bool transferring = false;
  DateTime? lastSuccess;
  late final offer = PairingOffer(
    'https://192.168.1.2:45443',
    'a' * 64,
    'A' * 43 + '=',
    DateTime.now().millisecondsSinceEpoch + 300000,
    DurableId.generate(),
    DurableId.generate(),
    acceptsImport: acceptsImport,
  );
  @override
  Future<LanSyncInfo> syncInfo() async => LanSyncInfo(
    host: host,
    paired: paired,
    remoteDevice: paired ? offer.device.value : null,
    transferring: transferring,
    lastSuccess: lastSuccess,
    lastResult: lastSuccess == null ? null : const LanSyncResult(3, 2, 1),
    listening: listening,
    pending: pending,
    endpoint: paired || listening ? offer.endpoint : null,
    offer: listening && !paired ? offer : null,
  );
  @override
  Future<List<String>> syncAddresses() async => ['192.168.1.2'];
  @override
  Future<LanSyncInfo> startSyncHost(String address) async {
    starts++;
    listening = true;
    return syncInfo();
  }

  @override
  Future<void> stopSync() async {
    stops++;
    listening = false;
  }

  @override
  Future<void> pairSync(PairingOffer offer) async {
    pairs++;
    await gate;
    if (failure != null) throw LanFailure(failure!);
    paired = true;
  }

  @override
  Future<void> retrySyncPair() async {
    retries++;
    pending = false;
    paired = true;
  }

  @override
  Future<LanSyncResult> syncNow() async {
    syncs++;
    await gate;
    if (failure != null) throw LanFailure(failure!);
    return const LanSyncResult(2, 3, 1);
  }

  @override
  Future<void> forgetSyncPeer() async {
    forgets++;
    paired = false;
    pending = false;
    listening = false;
  }

  @override
  Future<void> resetSyncTrust() async {
    paired = false;
    pending = false;
    listening = false;
  }

  @override
  Future<void> changeSyncEndpoint(String endpoint) async {}
}

Future<void> openSync(
  WidgetTester t,
  FakeLanService service, {
  Future<PairingOffer?> Function()? scan,
}) async {
  await t.pumpWidget(const ReceiptReaderApp());
  await t.pumpAndSettle();
  Navigator.of(t.element(find.text('Kokeile kuitin tarkistusta'))).push<void>(
    MaterialPageRoute(
      builder: (_) =>
          SyncPage(service: service, scan: scan ?? () async => service.offer),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> syncTap(WidgetTester t, String key) async {
  final target = find.byKey(ValueKey(key));
  if (target.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      target,
      200,
      scrollable: find.byType(Scrollable).last,
    );
  }
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('fresh PC QR survives a blurred, tilted portrait capture', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = FakeLanService(host: true, acceptsImport: true);
    await openSync(tester, service);
    await syncTap(tester, 'lan-start');
    final target = find.byKey(const Key('lan-qr'));
    expect(tester.getRect(target).bottom, lessThan(900));
    final boundary = tester.renderObject<RenderRepaintBoundary>(target);
    final decoded = await tester.runAsync(() async {
      final displayed = await boundary.toImage();
      final camera = ui.PictureRecorder();
      ui.Canvas(camera)
        ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src)
        ..translate(60, 200)
        ..rotate(.04)
        ..drawImage(
          displayed,
          ui.Offset.zero,
          ui.Paint()
            ..imageFilter = ui.ImageFilter.blur(sigmaX: 1.65, sigmaY: 1.65),
        );
      final photo = camera.endRecording();
      final image = await photo.toImage(
        displayed.width + 120,
        displayed.height + 420,
      );
      photo.dispose();
      displayed.dispose();
      try {
        return (await decodePairingImage(image)).encode();
      } finally {
        image.dispose();
      }
    });
    expect(decoded, service.offer.encode());
  });
  testWidgets('camera cancellation and unreadable QR stay visible on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = FakeLanService();
    var cancelled = true;
    await openSync(
      tester,
      service,
      scan: () async {
        if (cancelled) return null;
        throw const LanFailure('qr');
      },
    );
    await syncTap(tester, 'lan-scan');
    expect(find.textContaining('Kuvaa ei saatu').hitTestable(), findsOneWidget);
    cancelled = false;
    await syncTap(tester, 'lan-scan');
    expect(
      find.textContaining('QR-koodia ei tunnistettu').hitTestable(),
      findsOneWidget,
    );
    expect(service.pairs, 0);
  });

  testWidgets('off-center portrait QR survives full-frame retry', (
    tester,
  ) async {
    final offer = FakeLanService().offer;
    final decoded = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)
        ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src)
        ..translate(80, 32);
      QrPainter(
        data: offer.encode(),
        version: QrVersions.auto,
        gapless: true,
      ).paint(canvas, const ui.Size.square(440));
      final picture = recorder.endRecording();
      final image = await picture.toImage(600, 1200);
      picture.dispose();
      try {
        return (await decodePairingImage(image)).encode();
      } finally {
        image.dispose();
      }
    });
    expect(decoded, offer.encode());
  });
  testWidgets('empty PC scan automatically starts the first transfer', (
    tester,
  ) async {
    final service = FakeLanService(acceptsImport: true);
    await openSync(tester, service);
    await syncTap(tester, 'lan-scan');
    expect(service.pairs, 1);
    expect(service.syncs, 1);
    expect(find.byKey(const Key('lan-message')), findsOneWidget);
  });

  testWidgets(
    'host requires explicit enabling, shows QR and stops on leaving',
    (t) async {
      final service = FakeLanService(host: true);
      await openSync(t, service);
      expect(service.starts, 0);
      expect(find.textContaining('Ensimmäisellä kerralla'), findsOneWidget);
      await syncTap(t, 'lan-start');
      expect(service.starts, 1);
      expect(service.syncs, 0);
      Navigator.of(t.element(find.byType(SyncPage))).pop();
      await t.pumpAndSettle();
      expect(service.listening, isFalse);
    },
  );
  testWidgets(
    'manual pairing obscures secret and never starts sync automatically',
    (t) async {
      final service = FakeLanService();
      await openSync(t, service);
      final input = find.byKey(const Key('lan-code'));
      await t.ensureVisible(input);
      await t.enterText(input, service.offer.encode());
      expect(t.widget<TextField>(input).obscureText, isTrue);
      await syncTap(t, 'lan-pair');
      expect(service.pairs, 1);
      expect(service.syncs, 0);
      await syncTap(t, 'lan-sync');
      expect(service.syncs, 1);
      expect(find.textContaining('Lähetettyjä muutoksia: 2.'), findsOneWidget);
    },
  );
  testWidgets('certificate failure never changes trust or forgets a peer', (
    t,
  ) async {
    final service = FakeLanService()
      ..paired = true
      ..failure = 'certificate';
    await openSync(t, service);
    await syncTap(t, 'lan-sync');
    expect(find.textContaining('varmenne ei vastaa'), findsOneWidget);
    expect(service.forgets, 0);
    expect(service.pairs, 0);
  });
  testWidgets('pending pairing offers exact retry and explicit cancellation', (
    t,
  ) async {
    final service = FakeLanService()..pending = true;
    await openSync(t, service);
    expect(find.byKey(const Key('lan-code')), findsNothing);
    await syncTap(t, 'lan-retry-pair');
    expect(service.retries, 1);
    expect(service.pairs, 0);
    await syncTap(t, 'lan-forget');
    expect(service.forgets, 0);
    await t.tap(find.widgetWithText(FilledButton, 'Poista laiteyhteys'));
    await t.pumpAndSettle();
    expect(service.forgets, 1);
  });
  testWidgets('paired PC shows transfer then final totals without setup', (
    t,
  ) async {
    final service = FakeLanService(host: true)
      ..paired = true
      ..listening = true;
    await openSync(t, service);
    expect(find.textContaining('Ensimmäisellä kerralla'), findsNothing);
    expect(find.textContaining('Yhdistetty Android-puhelin:'), findsOneWidget);
    service.transferring = true;
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.text('Synkronoidaan tietoja…'), findsOneWidget);
    service.transferring = false;
    service.lastSuccess = DateTime(2026, 12, 13, 14, 30);
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(
      find.textContaining('Viimeisin onnistunut synkronointi:'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Lähetettyjä muutoksia: 3. Vastaanotettuja: 2. Ratkaistavia ristiriitoja: 1.',
      ),
      findsOneWidget,
    );
    expect(find.text('Synkronoidaan tietoja…'), findsNothing);
  });

  testWidgets('active sync blocks duplicate actions and back', (t) async {
    final gate = Completer<void>(), service = FakeLanService()..paired = true;
    service.gate = gate.future;
    await openSync(t, service);
    final button = find.byKey(const Key('lan-sync'));
    expect(find.textContaining('Yhdistetty Windows-PC:'), findsOneWidget);
    await t.ensureVisible(button);
    await t.tap(button);
    await t.pump();
    expect(find.text('Synkronoidaan tietoja…'), findsOneWidget);
    expect(t.widget<PopScope>(find.byType(PopScope).last).canPop, isFalse);
    expect(t.widget<FilledButton>(button).onPressed, isNull);
    gate.complete();
    await t.pumpAndSettle();
    expect(service.syncs, 1);
  });
  testWidgets('host controls and QR fit narrow screens with enlarged text', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 800);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final service = FakeLanService(host: true);
    await openSync(t, service);
    await syncTap(t, 'lan-start');
    expect(t.takeException(), isNull);
  });
  testWidgets('PC QR rendering decodes to the exact complete pairing offer', (
    t,
  ) async {
    final offer = FakeLanService().offer;
    final decoded = await t.runAsync(() async {
      final recorder = ui.PictureRecorder(),
          painter = QrPainter(
            data: offer.encode(),
            version: QrVersions.auto,
            gapless: true,
          );
      final canvas = ui.Canvas(recorder)
        ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src)
        ..translate(16, 16);
      painter.paint(canvas, const ui.Size(368, 368));
      final picture = recorder.endRecording();
      final image = await picture.toImage(400, 400);
      picture.dispose();
      try {
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        return (await decodePairingPixels(
          data.buffer.asUint8List(),
          400,
          400,
        )).encode();
      } finally {
        image.dispose();
      }
    });
    expect(decoded, offer.encode());
  });
}
