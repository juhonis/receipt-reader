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
  try {
    return PairingOffer.decode(await compute(_decodeQr, (rgba, width, height)));
  } catch (_) {
    throw const LanFailure('qr');
  }
}

/// Reuses memory-only camera capture; QR photos never enter OCR or a file.
Future<PairingOffer?> scanPairingOffer() async {
  final evidence = await captureReceiptImage();
  if (evidence == null) return null;
  ui.Image? scaled;
  try {
    final image = evidence.image,
        scale = min(1.0, 1600 / max(image.width, image.height));
    final width = (image.width * scale).round(),
        height = (image.height * scale).round();
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint(),
    );
    final picture = recorder.endRecording();
    scaled = await picture.toImage(width, height);
    picture.dispose();
    final pixels = await scaled.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (pixels == null) throw const LanFailure('qr');
    return await decodePairingPixels(
      pixels.buffer.asUint8List(),
      width,
      height,
    );
  } catch (_) {
    throw const LanFailure('qr');
  } finally {
    scaled?.dispose();
    evidence.dispose();
  }
}
