import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'l10n/generated/app_localizations.dart';
import 'receipt_import.dart';

enum CaptureWarning { dark, bright, soft }

CaptureWarning? assessCapture(Uint8List rgba, int width) {
  final pixels = rgba.length ~/ 4;
  var dark = 0, bright = 0, edges = 0;
  final gray = Uint8List(pixels);
  for (var index = 0; index < pixels; index++) {
    final offset = index * 4;
    final tone = (rgba[offset] + 2 * rgba[offset + 1] + rgba[offset + 2]) ~/ 4;
    gray[index] = tone;
    if (tone < 50) dark++;
    if (tone > 249) bright++;
    if ((index >= width && (tone - gray[index - width]).abs() > 32) ||
        (index % width != 0 && (tone - gray[index - 1]).abs() > 32)) {
      edges++;
    }
  }
  if (dark > pixels * .92) return CaptureWarning.dark;
  if (bright > pixels * .985) return CaptureWarning.bright;
  if (edges < pixels * .001) return CaptureWarning.soft;
  return null;
}

Future<CaptureWarning?> inspectCapture(ui.Image image) async {
  const size = 512;
  if (image.width < size || image.height < size) return null;
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImage(
    image,
    ui.Offset(
      (size - image.width) ~/ 2 * 1.0,
      (size - image.height) ~/ 2 * 1.0,
    ),
    ui.Paint(),
  );
  final picture = recorder.endRecording();
  ui.Image? sample;
  try {
    sample = await picture.toImage(size, size);
    final bytes = await sample.toByteData();
    return bytes == null
        ? null
        : assessCapture(Uint8List.sublistView(bytes), size);
  } catch (_) {
    return null;
  } finally {
    sample?.dispose();
    picture.dispose();
  }
}

Future<ReceiptEvidence?> captureWithReview(
  BuildContext context,
  Future<ReceiptEvidence?> Function() capture,
) async {
  while (context.mounted) {
    final evidence = await capture();
    if (evidence == null) return null;
    var keep = false;
    try {
      final warning = await inspectCapture(evidence.image);
      if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) {
        return null;
      }
      if (warning == null) {
        keep = true;
        return evidence;
      }
      final strings = AppLocalizations.of(context)!;
      final use = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 220,
                child: RawImage(image: evidence.image, fit: BoxFit.contain),
              ),
              Text(switch (warning) {
                CaptureWarning.dark => strings.cameraDark,
                CaptureWarning.bright => strings.cameraBright,
                CaptureWarning.soft => strings.cameraSoft,
              }),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.cameraKeep),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(strings.cameraRetake),
            ),
          ],
        ),
      );
      if (use == null || !context.mounted) return null;
      if (use) {
        keep = true;
        return evidence;
      }
    } finally {
      if (!keep) evidence.dispose();
    }
  }
  return null;
}
