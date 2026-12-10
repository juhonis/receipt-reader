import 'amount_geometry.dart';
import 'geometry.dart';
import 'layout_detection.dart';
import 'parser.dart';
import 'receipt_date.dart';
import 'receipt_syntax.dart';

/// Recover a missing cross-column slope from several uniquely adjacent printed
/// descriptions and prices. Values and receipt sums never select an alignment.
/// All original words/bounds survive; only the geometric slope observations vary.
OcrPage? recoverReceiptAlignment(OcrPage original) {
  final beforeLayout = proposeLayout(original);
  final before = beforeLayout.available
      ? parseReceipt(
          original,
          itemTop: beforeLayout.itemTop!,
          priceColumnLeft: beforeLayout.priceColumnLeft!,
        )
      : null;
  if (before != null &&
      !before.findings.any(
        (f) => {
          ParseIssue.invalidAmount,
          ParseIssue.unclassifiedRow,
          ParseIssue.wrappedNameNeedsReview,
          ParseIssue.ambiguousGeometry,
        }.contains(f.issue),
      ))
    return null;
  for (final basis in [
    original,
    OcrPage(
      original.width,
      original.height,
      original.words,
      baselineSlope: original.baselineSlope,
      headerReadings: original.headerReadings,
      alternativeDates: original.alternativeDates,
    ),
  ]) {
    final candidate = _fitAlignment(basis);
    if (candidate == null) continue;
    final layout = proposeLayout(candidate);
    final after = parseReceipt(
      candidate,
      itemTop: layout.itemTop!,
      priceColumnLeft: layout.priceColumnLeft!,
    );
    if (before != null && !retainsReceiptRows(before, after)) continue;
    return candidate;
  }
  return null;
}

/// Verify already readable rows by original price-word identities, including
/// their names, kinds, quantities and rates. New rows may fill unresolved gaps.
bool retainsReceiptRows(ReceiptDraft before, ReceiptDraft after) {
  final x = before.date.printed, y = after.date.printed;
  if (x != null &&
      (y == null ||
          x.year != y.year ||
          x.month != y.month ||
          x.day != y.day ||
          (x.hour != null && x.hour != y.hour) ||
          (x.minute != null && x.minute != y.minute)))
    return false;
  if (before.printedTotal != after.printedTotal) return false;
  for (var i = 0; i < before.rows.length; i++) {
    final price = before.rowEvidence[i]
        .where((w) => w.box.left >= before.parseContext!.priceColumnLeft)
        .toList();
    final owners = [
      for (var j = 0; j < after.rows.length; j++)
        if (price.isNotEmpty && price.every(after.rowEvidence[j].contains)) j,
    ];
    if (owners.length != 1) return false;
    final a = before.rows[i], b = after.rows[owners.single];
    if (a.cents != b.cents || a.kind != b.kind || a.name != b.name)
      return false;
    if (a.quantity != null &&
        (b.quantity == null ||
            a.quantity!.value != b.quantity!.value ||
            a.quantity!.scale != b.quantity!.scale ||
            a.quantity!.unit != b.quantity!.unit ||
            a.rateMicros != b.rateMicros))
      return false;
  }
  return true;
}

OcrPage? _fitAlignment(OcrPage original) {
  final bands = ReceiptBands(original).bands;
  final footer = original.words.where((w) => receiptFooterLabel(w.text));
  final footerY = footer.isEmpty
      ? double.infinity
      : footer.map(original.baselineY).reduce((a, b) => a < b ? a : b);
  final labels = original.words
      .where(
        (w) =>
            receiptTotalLabel(w.text) != null &&
            original.baselineY(w) < footerY,
      )
      .toList();
  if (labels.length != 1) return null;
  final label = labels.single;
  if (original.words.any(
    (w) =>
        w.clippedToImage &&
        original.baselineY(w) - w.box.height / 2 <=
            original.baselineY(label) + label.box.height / 2,
  ))
    return null;
  final totals = amountCandidates(
    original.words
        .where((w) => ReceiptBands.sameLine(original, label, w))
        .toList(),
  ).where((w) => w.box.left > label.box.right).toList();
  if (totals.length != 1) return null;
  final dates = bands
      .where(
        (b) =>
            b.every((w) => original.baselineY(w) < original.baselineY(label)) &&
            findReceiptDate([b.map((w) => w.text).join(' ')]).printed != null,
      )
      .toList();
  if (dates.length != 1) return null;
  final top = dates.single
      .map((w) => w.box.bottom)
      .reduce((a, b) => a > b ? a : b);
  final boundary = totals.single.box.left - totals.single.box.height * .5;
  OcrPage side(bool left) => OcrPage(
    original.width,
    original.height,
    original.words.where(
      (w) => left ? w.box.right < boundary : w.box.left >= boundary,
    ),
    baselineSlope: original.baselineSlope,
    lineSlopes: original.lineSlopes,
  );
  final descriptions = ReceiptBands(side(true)).bands.where((b) {
    final text = b.map((w) => w.text).join(' ').toUpperCase();
    return b.every(
          (w) =>
              w.box.top > top &&
              original.baselineY(w) < original.baselineY(label),
        ) &&
        RegExp(r'^[A-ZÀ-ÖØ-Þ]').hasMatch(text) &&
        !receiptHeaderNotice(text) &&
        !receiptFooterLabel(text) &&
        receiptTotalLabel(text) == null &&
        !RegExp(r'^(NORM\.?|NORMAALIHINTA|KAMPANJA)(?:\s|$)').hasMatch(text);
  }).toList();
  double center(List<OcrWord> words) {
    final values = words.map(original.baselineY).toList()..sort();
    return values[values.length ~/ 2];
  }

  double height(List<OcrWord> words) =>
      words.map((w) => w.box.height).reduce((a, b) => a < b ? a : b);
  final used = <List<OcrWord>>{};
  final samples = <OcrLineSlope>[];
  for (final band in ReceiptBands(side(false)).bands) {
    if (band.any(
      (w) =>
          w.box.top <= top ||
          original.baselineY(w) >= original.baselineY(label),
    ))
      continue;
    final amounts = amountCandidates(band);
    if (amounts.length != 1 || joinAmountWords(band) == null) return null;
    final price = amounts.single;
    final nearby = descriptions.where((d) {
      final h = height(d) < price.box.height ? height(d) : price.box.height;
      return (center(d) - original.baselineY(price)).abs() <= h * .75;
    }).toList();
    if (nearby.length != 1) return null;
    final description = nearby.single;
    if (!used.add(description)) return null;
    final first = description.first.box;
    final x = (first.left + first.right) / 2,
        px = (price.box.left + price.box.right) / 2;
    final h = height(description) < price.box.height
        ? height(description)
        : price.box.height;
    if (px - x < original.width * .2 || px - x < h * 8) return null;
    final slope = (price.box.centerY - first.centerY) / (px - x);
    if (slope.abs() > .08 ||
        description.any(
          (w) =>
              (w.box.centerY -
                      first.centerY -
                      slope * ((w.box.left + w.box.right) / 2 - x))
                  .abs() >
              w.box.height * .4,
        ))
      return null;
    samples.add(
      OcrLineSlope(first.centerY - slope * (x - original.width / 2), h, slope),
    );
  }
  if (samples.length < 4) return null;
  samples.sort((a, b) => a.y.compareTo(b.y));
  for (var i = 1; i < samples.length; i++) {
    if ((samples[i].slope - samples[i - 1].slope).abs() > .03) return null;
  }
  final candidate = OcrPage(
    original.width,
    original.height,
    original.words,
    baselineSlope: original.baselineSlope,
    lineSlopes: samples,
    headerReadings: original.headerReadings,
    alternativeDates: original.alternativeDates,
  );
  final layout = proposeLayout(candidate);
  if (!layout.available) return null;
  final draft = parseReceipt(
    candidate,
    itemTop: layout.itemTop!,
    priceColumnLeft: layout.priceColumnLeft!,
  );
  if (draft.rows.length != samples.length ||
      !draft.evidenceCoverage!.complete ||
      draft.findings.any((f) => f.issue != ParseIssue.discountNeedsReview))
    return null;
  return candidate;
}
