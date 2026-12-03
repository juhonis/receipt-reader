import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Observe automatic OCR through the native bridge without running an engine.
Future<void> Function() mockEmptyOcr(WidgetTester tester) {
  const channel = MethodChannel('receipt_reader/ocr');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final started = Completer<void>();
  messenger.setMockMethodCallHandler(channel, (_) async {
    if (!started.isCompleted) started.complete();
    return jsonEncode({
      'schemaVersion': 1,
      'image': {'width': 8, 'height': 12, 'orientation': 'upright'},
      'blocks': [],
    });
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return () async {
    await tester.pump();
    // Image encoding completes on a real engine thread outside fake test time.
    for (var i = 0; i < 100 && !started.isCompleted; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(started.isCompleted, isTrue);
    await tester.pumpAndSettle();
  };
}
