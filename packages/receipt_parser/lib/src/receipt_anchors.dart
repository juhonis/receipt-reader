import 'dart:math';

import 'amount_geometry.dart';
import 'finance.dart';
import 'geometry.dart';
import 'receipt_date.dart';
import 'receipt_syntax.dart';

ReceiptBands receiptAnchorBands(OcrPage page) {
  final result = ReceiptBands(page);
  final bands = result.bands;
  final uncertain = result.ambiguous.expand((band) => band).toSet();
  bool overlaps(OcrWord first, OcrWord second) {
    final left = first.box, right = second.box;
    final height = min(left.height, right.height);
    return left.right <= right.left &&
        min(left.bottom, right.bottom) - max(left.top, right.top) >=
            height * .7 &&
        (page.baselineY(first) - page.baselineY(second)).abs() <= height;
  }

  final fragment = RegExp(r'^\d{1,2}\.$');
  for (final band in bands.toList()) {
    if (band.length != 1) continue;
    final anchor = band.single;
    final day = fragment.hasMatch(anchor.text);
    if (!day && receiptTotalLabel(anchor.text) == null) continue;
    if (anchor.clippedToImage || uncertain.contains(anchor)) continue;
    final matches = bands
        .where(
          (other) =>
              other != band && other.any((word) => overlaps(anchor, word)),
        )
        .toList();
    if (matches.length != 1) continue;
    final other = matches.single;
    if ((bands.indexOf(band) - bands.indexOf(other)).abs() != 1 ||
        other.any((word) => word.clippedToImage || uncertain.contains(word)))
      continue;
    if (day) {
      final next = other.where((word) => overlaps(anchor, word)).first;
      if (!fragment.hasMatch(next.text) ||
          next.box.left - anchor.box.right > anchor.box.height ||
          other.any(
            (word) =>
                word.box.left < next.box.left &&
                word.box.right > anchor.box.left,
          ))
        continue;
      final combined = [...other, anchor]
        ..sort((first, second) => first.box.left.compareTo(second.box.left));
      if (findReceiptDate([combined.map((word) => word.text).join(' ')])
                  .state !=
              ReceiptDateState.valid ||
          findReceiptDate([other.map((word) => word.text).join(' ')]).state !=
              ReceiptDateState.missing)
        continue;
      other.insert(other.indexOf(next), anchor);
      bands.remove(band);
    } else {
      if (!other.every((word) => overlaps(anchor, word)) ||
          parseCents(
                normalizedOcrAmountLiteral(joinAmountWords(other) ?? ''),
              ) ==
              null ||
          bands.any(
            (line) =>
                line != band &&
                line != other &&
                line.any((word) => overlaps(word, other.first)),
          ))
        continue;
      band.addAll(other);
      bands.remove(other);
    }
  }
  return result;
}
