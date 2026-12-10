import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:receipt_parser/receipt_parser.dart';

import 'receipt_import.dart';
import 'windows_ocr.dart';

bool get supportsReceiptOcr =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.windows;

/// A route-owned request. Pixels and recognition output are never saved to disk.
final class ReceiptRecognition {
  ReceiptRecognition(ReceiptEvidence evidence) {
    final image = evidence.image.clone();
    result = _recognize(image);
  }
  late final Future<OcrPage> result;
  WindowsOcrTask? _windows;
  bool _cancelled = false;

  /// Waits for native shutdown even when [result] has already timed out.
  Future<void> get stopped async {
    try {
      await result;
    } catch (_) {
      /* Completion is observed by the caller. */
    }
    await _windows?.stopped;
  }

  void cancel() {
    _cancelled = true;
    _windows?.cancel();
  }

  Future<OcrPage> _recognize(ui.Image image) async {
    try {
      final windows = defaultTargetPlatform == TargetPlatform.windows;
      if (!windows && defaultTargetPlatform != TargetPlatform.android) {
        throw const FormatException('Unsupported OCR platform');
      }
      final bytes = await image.toByteData(
        format: windows
            ? ui.ImageByteFormat.rawStraightRgba
            : ui.ImageByteFormat.png,
      );
      if (bytes == null || _cancelled) {
        throw const FormatException('Recognition unavailable');
      }
      final input = bytes.buffer.asUint8List(
        bytes.offsetInBytes,
        bytes.lengthInBytes,
      );
      if (windows) {
        final task = WindowsOcrTask(input, image.width, image.height);
        _windows = task;
        if (_cancelled) task.cancel();
        return await task.result;
      }
      final original = await _androidPage(input, image.width, image.height);
      final page = recoverReceiptAlignment(original) ?? original;
      // Retry located receipts with incomplete quantities/boilerplate or an
      // ambiguous header glyph. Preserve financial fields on conflicting reads.
      if (!needsReceiptRecognitionRetry(page) ||
          image.width * 2 > 12000 ||
          image.height * 2 > 12000 ||
          image.width * image.height * 4 > 24000000) {
        return page;
      }
      final heights = page.words.map((w) => w.box.height).toList()..sort();
      final margin = heights[heights.length ~/ 2] * 2;
      final left = math.max(
        0,
        (page.words.map((w) => w.box.left).reduce(math.min) - margin).floor(),
      );
      final right = math.min(
        page.width,
        (page.words.map((w) => w.box.right).reduce(math.max) + margin).ceil(),
      );
      for (final bounds in [
        (0, image.width),
        if (right - left < image.width * .9) (left, right),
      ]) {
        try {
          final candidate = await _enlargedReading(image, bounds.$1, bounds.$2);
          final recovered = recoverReceiptRecognition(page, candidate);
          if (recovered != null) return recovered;
        } on Exception {
          if (_cancelled) rethrow;
          // A failed retry must not discard the valid original recognition.
        }
      }
      return page;
    } finally {
      image.dispose();
    }
  }

  Future<OcrPage> _androidPage(Uint8List input, int width, int height) async {
    final json = await const MethodChannel('receipt_reader/ocr')
        .invokeMethod<String>('recognize', input);
    if (_cancelled) throw const FormatException('Recognition cancelled');
    final page = OcrPage.fromJson(
      jsonDecode(json!) as Map<String, dynamic>,
      clipToImage: true,
    );
    if (page.width != width || page.height != height) {
      throw const FormatException('OCR image dimensions differ');
    }
    return page;
  }

  Future<OcrPage> _enlargedReading(ui.Image source, int left, int right) async {
    if (_cancelled) throw const FormatException('Recognition cancelled');
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      source,
      ui.Rect.fromLTRB(
        left.toDouble(),
        0,
        right.toDouble(),
        source.height.toDouble(),
      ),
      ui.Rect.fromLTWH(0, 0, (right - left) * 2.0, source.height * 2.0),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );
    final picture = recorder.endRecording();
    ui.Image? enlarged;
    try {
      enlarged = await picture.toImage((right - left) * 2, source.height * 2);
      if (_cancelled) throw const FormatException('Recognition cancelled');
      final bytes = await enlarged.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw const FormatException('Recognition unavailable');
      final page = await _androidPage(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        enlarged.width,
        enlarged.height,
      );
      // Uniform scaling preserves slope. Local samples use the image centre as
      // their horizontal origin, so translating a crop also shifts that origin.
      final offset = left + page.width / 4 - source.width / 2;
      return OcrPage(
        source.width,
        source.height,
        [
          for (final w in page.words)
            OcrWord(
              w.text,
              PixelBox(
                left + w.box.left / 2,
                w.box.top / 2,
                left + w.box.right / 2,
                w.box.bottom / 2,
              ),
              sourceBox: w.sourceBox == null
                  ? null
                  : (
                      left: left + w.sourceBox!.left / 2,
                      top: w.sourceBox!.top / 2,
                      right: left + w.sourceBox!.right / 2,
                      bottom: w.sourceBox!.bottom / 2,
                    ),
            ),
        ],
        baselineSlope: page.baselineSlope,
        lineSlopes: [
          for (final s in page.lineSlopes)
            OcrLineSlope(s.y / 2 - s.slope * offset, s.height / 2, s.slope),
        ],
      );
    } finally {
      enlarged?.dispose();
      picture.dispose();
    }
  }
}

Future<OcrPage> recognizeReceipt(ReceiptEvidence evidence) =>
    ReceiptRecognition(evidence).result;
