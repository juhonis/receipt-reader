import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:receipt_parser/receipt_parser.dart';

Rect receiptEvidenceBounds(ui.Image image, List<OcrWord> words) {
  if (words.isEmpty) return Rect.zero;
  var bounds = Rect.fromLTRB(
    words.first.box.left,
    words.first.box.top,
    words.first.box.right,
    words.first.box.bottom,
  );
  for (final word in words.skip(1)) {
    bounds = bounds.expandToInclude(
      Rect.fromLTRB(
        word.box.left,
        word.box.top,
        word.box.right,
        word.box.bottom,
      ),
    );
  }
  return bounds
      .inflate(12)
      .intersect(
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      );
}

/// Fits short source lines without reserving the height of a full receipt.
/// Zoom/pan still exposes the original pixels inside the bounded viewport.
class ReceiptEvidenceCrop extends StatelessWidget {
  const ReceiptEvidenceCrop({
    super.key,
    required this.image,
    required this.words,
  });
  final ui.Image image;
  final List<OcrWord> words;

  @override
  Widget build(BuildContext context) {
    final bounds = receiptEvidenceBounds(image, words);
    if (bounds.isEmpty) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48, maxHeight: 180),
      child: AspectRatio(
        aspectRatio: bounds.width / bounds.height,
        child: InteractiveViewer(
          maxScale: 8,
          child: SizedBox.expand(
            child: CustomPaint(painter: ReceiptEvidencePainter(image, words)),
          ),
        ),
      ),
    );
  }
}

class ReceiptEvidencePainter extends CustomPainter {
  ReceiptEvidencePainter(this.image, this.words);
  final ui.Image image;
  final List<OcrWord> words;
  @override
  void paint(Canvas canvas, Size size) {
    final source = receiptEvidenceBounds(image, words);
    if (source.isEmpty) return;
    final fitted = applyBoxFit(BoxFit.contain, source.size, size);
    final destination = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & size,
    );
    canvas.drawImageRect(image, source, destination, Paint());
  }

  @override
  bool shouldRepaint(ReceiptEvidencePainter oldDelegate) =>
      image != oldDelegate.image || words != oldDelegate.words;
}

/// Original upright pixels with overlays; never rotates/resamples OCR geometry.
class ReceiptLayoutPainter extends CustomPainter {
  ReceiptLayoutPainter(
    this.image,
    this.page,
    this.itemTop,
    this.priceLeft,
    this.highlights,
    this.showWords,
  );
  final ui.Image image;
  final OcrPage page;
  final double itemTop, priceLeft;
  final List<OcrWord> highlights;
  final bool showWords;
  @override
  void paint(Canvas canvas, Size size) {
    final source = Size(page.width.toDouble(), page.height.toDouble());
    final fit = applyBoxFit(BoxFit.contain, source, size);
    final destination = Alignment.center.inscribe(
      fit.destination,
      Offset.zero & size,
    );
    final scale = destination.width / source.width;
    if (scale <= 0) return;
    canvas.save();
    canvas.clipRect(destination);
    canvas.translate(destination.left, destination.top);
    canvas.scale(scale);
    canvas.drawImage(image, Offset.zero, Paint());
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1 / scale;
    if (showWords) {
      paint.color = Colors.grey;
      for (final word in page.words) {
        canvas.drawRect(
          Rect.fromLTRB(
            word.box.left,
            word.box.top,
            word.box.right,
            word.box.bottom,
          ),
          paint,
        );
      }
    }
    paint
      ..color = Colors.orange
      ..strokeWidth = 2 / scale;
    for (final word in highlights) {
      canvas.drawRect(
        Rect.fromLTRB(
          word.box.left,
          word.box.top,
          word.box.right,
          word.box.bottom,
        ),
        paint,
      );
    }
    paint.color = Colors.red;
    canvas.drawLine(Offset(0, itemTop), Offset(source.width, itemTop), paint);
    paint.color = Colors.blue;
    canvas.drawLine(
      Offset(priceLeft, 0),
      Offset(priceLeft, source.height),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(ReceiptLayoutPainter old) =>
      image != old.image ||
      page != old.page ||
      itemTop != old.itemTop ||
      priceLeft != old.priceLeft ||
      highlights != old.highlights ||
      showWords != old.showWords;
}
