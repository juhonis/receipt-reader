import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:zxing2/qrcode.dart';

import '../receipt_import.dart';
import 'lan_sync.dart';

String _decodeQr((Uint8List, int, int) frame) {
  final (rgba, width, height) = frame;
  final pixels = Int32List(width * height);
  for (var i = 0; i < pixels.length; i++) {
    final p = i * 4;
    pixels[i] = (rgba[p] << 16) | (rgba[p + 1] << 8) | rgba[p + 2];
  }
  final source = RGBLuminanceSource(width, height, pixels);
  try {
    return QRCodeReader().decode(BinaryBitmap(HybridBinarizer(source))).text;
  } catch (_) {
    return QRCodeReader()
        .decode(BinaryBitmap(GlobalHistogramBinarizer(source)))
        .text;
  }
}

Future<PairingOffer> decodePairingPixels(
  Uint8List rgba,
  int width,
  int height,
) async {
  if (width <= 0 ||
      height <= 0 ||
      width > 1600 ||
      height > 1600 ||
      rgba.length != width * height * 4) {
    throw const LanFailure('qr');
  }
  final String text;
  try {
    text = await compute(_decodeQr, (rgba, width, height));
  } catch (_) {
    throw const LanFailure('qr');
  }
  try {
    return PairingOffer.decode(text);
  } on LanFailure {
    throw const LanFailure('qrFormat');
  }
}

/// Reuses memory-only camera capture; QR photos never enter OCR or a file.
Future<PairingOffer?> scanPairingOffer() async {
  final evidence = await captureReceiptImage(pairing: true);
  if (evidence == null) return null;
  try {
    return await decodePairingImage(evidence.image);
  } finally {
    evidence.dispose();
  }
}

Future<PairingOffer> decodePairingImage(ui.Image image) async {
  final full = ui.Rect.fromLTWH(
    0,
    0,
    image.width.toDouble(),
    image.height.toDouble(),
  );
  final square = ui.Rect.fromCenter(
    center: full.center,
    width: full.shortestSide,
    height: full.shortestSide,
  );
  try {
    return await _decodeRegion(image, square, 1200);
  } on LanFailure catch (failure) {
    if (failure.code != 'qr') rethrow;
    return _decodeRegion(image, full, 1600);
  }
}

Future<PairingOffer> _decodeRegion(
  ui.Image image,
  ui.Rect region,
  int limit,
) async {
  ui.Image? scaled;
  try {
    final scale = min(1.0, limit / region.longestSide);
    final width = (region.width * scale).round(),
        height = (region.height * scale).round();
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      image,
      region,
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    try {
      scaled = await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
    final pixels = await scaled.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (pixels == null) throw const LanFailure('qr');
    return await decodePairingPixels(
      Uint8List.sublistView(pixels),
      width,
      height,
    );
  } on LanFailure {
    rethrow;
  } catch (_) {
    throw const LanFailure('qr');
  } finally {
    scaled?.dispose();
  }
}
