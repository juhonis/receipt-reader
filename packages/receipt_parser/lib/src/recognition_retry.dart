import 'amount_geometry.dart';
import 'deposits.dart';
import 'finance.dart';
import 'geometry.dart';
import 'layout_detection.dart';
import 'parser.dart';
import 'receipt_date.dart';
import 'receipt_syntax.dart';

String _text(Iterable<OcrWord> words) =>
    words.map((w) => w.text).join(' ').toUpperCase();
bool _notice(String text) =>
    RegExp(r'^ASIAKASOMISTAJAN(?:\s|$)').hasMatch(text);
final _quantityPrefix = RegExp(
  r'^(?:([-\u2212]?[0-9]+(?:[,.][0-9]+)?)\s+)?(KPL|KG|L)\s+(?:[X×]\s*)?([0-9]+(?:[,.][0-9]+)?)(?:\s|$)',
);
RegExpMatch? _partialQuantity(Iterable<OcrWord> words) =>
    _quantityPrefix.firstMatch(normalizedOcrAmountLiteral(_text(words)));
bool _retryable(ParseFinding f) =>
    (f.issue == ParseIssue.unclassifiedRow &&
        (_notice(_text(f.words)) || _partialQuantity(f.words) != null)) ||
    (f.issue == ParseIssue.wrappedNameNeedsReview &&
        f.rowIndex == 0 &&
        _notice(_text(f.words)));

ReceiptDraft? _draft(OcrPage page) {
  final layout = proposeLayout(page);
  return layout.available
      ? parseReceipt(
          page,
          itemTop: layout.itemTop!,
          priceColumnLeft: layout.priceColumnLeft!,
        )
      : null;
}

/// Retry only incomplete quantity/known-boilerplate readings. Unknown products,
/// unreadable posted amounts and clipped financial evidence cannot be discarded
/// by a second reading. No references, totals reconciliation or catalog are used.
bool needsReceiptRecognitionRetry(OcrPage page) {
  final d = _draft(page);
  return d != null &&
      d.findings.any(_retryable) &&
      !d.findings.any(
        (f) =>
            f.issue == ParseIssue.invalidAmount ||
            f.geometryKind == GeometryFindingKind.imageEdge ||
            ((f.issue == ParseIssue.unclassifiedRow ||
                    f.issue == ParseIssue.wrappedNameNeedsReview) &&
                !_retryable(f)),
      );
}

bool _near(List<OcrWord> a, List<OcrWord> b) {
  if (a.isEmpty || b.isEmpty) return false;
  double y(List<OcrWord> words) =>
      words.fold(0.0, (n, w) => n + w.box.centerY) / words.length;
  final height = [
    ...a,
    ...b,
  ].map((w) => w.box.height).reduce((a, b) => a < b ? a : b);
  return (y(a) - y(b)).abs() <= height * .8;
}

bool _sameQuantity(Quantity? a, Quantity? b) => a == null
    ? b == null
    : b != null && a.value == b.value && a.scale == b.scale && a.unit == b.unit;

bool _sameNameRegion(
  ReceiptDraft a,
  ReceiptDraft b,
  int index,
  List<OcrWord> ax,
  List<OcrWord> bx,
) {
  List<OcrWord> names(ReceiptDraft d, List<OcrWord> price) {
    final y = price.fold(0.0, (n, w) => n + w.box.centerY) / price.length;
    final height = price
        .map((w) => w.box.height)
        .reduce((a, b) => a < b ? a : b);
    return d.rowEvidence[index]
        .where(
          (w) =>
              w.box.right < d.parseContext!.priceColumnLeft &&
              (w.box.centerY - y).abs() <=
                  (w.box.height < height ? w.box.height : height) * .8,
        )
        .toList();
  }

  final x = names(a, ax), y = names(b, bx);
  if (x.isEmpty || y.isEmpty || !_near(x, y)) return false;
  double left(List<OcrWord> words) =>
      words.map((w) => w.box.left).reduce((a, b) => a < b ? a : b);
  double right(List<OcrWord> words) =>
      words.map((w) => w.box.right).reduce((a, b) => a > b ? a : b);
  final xl = left(x), xr = right(x), yl = left(y), yr = right(y);
  final overlap = (xr < yr ? xr : yr) - (xl > yl ? xl : yl);
  return overlap >= ((xr - xl) > (yr - yl) ? xr - xl : yr - yl) * .5;
}

bool _sameDate(ReceiptDateResult a, ReceiptDateResult b) {
  final x = a.printed, y = b.printed;
  return a.state == b.state &&
      x != null &&
      y != null &&
      x.year == y.year &&
      x.month == y.month &&
      x.day == y.day &&
      (x.hour == null || x.hour == y.hour) &&
      (x.minute == null || x.minute == y.minute) &&
      (x.second == null || x.second == y.second);
}

String _explanation(ParseFinding f) =>
    '${f.discountKind}:${f.words.isEmpty ? '' : f.words.first.text.toUpperCase()}:'
    '${amountCandidates(f.words).map((w) => normalizedOcrAmountLiteral(w.text)).join('|')}';

/// A retry must retain every already parsed financial fact at its source row,
/// retain unresolved explanatory prices, and strictly reduce unparsed source
/// work. New geometry warnings stay in the selected page and still block Save.
bool receiptRecognitionImproves(OcrPage original, OcrPage candidate) {
  if (original.width != candidate.width ||
      original.height != candidate.height ||
      !needsReceiptRecognitionRetry(original))
    return false;
  final a = _draft(original)!, b = _draft(candidate);
  if (b == null ||
      a.printedTotal == null ||
      a.printedTotal != b.printedTotal ||
      a.rows.length != b.rows.length ||
      !_sameDate(a.date, b.date))
    return false;
  if (b.findings.any(
    (f) =>
        f.issue == ParseIssue.invalidAmount ||
        f.geometryKind == GeometryFindingKind.imageEdge,
  ))
    return false;
  final parents = proposeDepositParents(b);
  for (final originalParent in proposeDepositParents(a)) {
    if (!parents.any(
      (p) =>
          p.depositIndex == originalParent.depositIndex &&
          p.productIndex == originalParent.productIndex,
    ))
      return false;
  }
  for (var i = 0; i < a.rows.length; i++) {
    final x = a.rows[i], y = b.rows[i];
    if (x.cents != y.cents ||
        x.kind != y.kind ||
        (x.quantity != null &&
            (!_sameQuantity(x.quantity, y.quantity) ||
                x.rateMicros != y.rateMicros)) ||
        (x.quantity == null && y.quantity != null && y.quantityMatches != true))
      return false;
    final ax = a.rowEvidence[i]
        .where((w) => w.box.left >= a.parseContext!.priceColumnLeft)
        .toList();
    final bx = b.rowEvidence[i]
        .where((w) => w.box.left >= b.parseContext!.priceColumnLeft)
        .toList();
    if (!_near(ax, bx)) return false;
    if (!_sameNameRegion(a, b, i, ax, bx)) return false;
  }
  final explanations = b.findings
      .where((f) => f.issue == ParseIssue.discountNeedsReview)
      .map(_explanation)
      .toList();
  for (final f in a.findings.where(
    (f) => f.issue == ParseIssue.discountNeedsReview,
  )) {
    if (!explanations.remove(_explanation(f))) return false;
  }
  final bands = ReceiptBands(candidate).bands;
  for (final f in a.findings.where(
    (f) => f.issue == ParseIssue.unclassifiedRow,
  )) {
    if (_notice(_text(f.words))) {
      final retained =
          bands.any(
            (band) => _near(f.words, band) && receiptHeaderNotice(_text(band)),
          ) ||
          b.findings.any(
            (other) =>
                other.issue == ParseIssue.unclassifiedRow &&
                _notice(_text(other.words)) &&
                _near(f.words, other.words),
          );
      if (!retained) return false;
      continue;
    }
    final partial = _partialQuantity(f.words)!;
    final value = partial[1] == null ? null : parseFixed(partial[1]!, 6);
    final rate = parseFixed(partial[3]!, 6);
    final unit = switch (partial[2]) {
      'KPL' => QuantityUnit.piece,
      'KG' => QuantityUnit.kg,
      _ => QuantityUnit.litre,
    };
    var retained = false;
    for (var i = 0; i < b.rows.length; i++) {
      final row = b.rows[i];
      if (row.quantity != null &&
          b.rowEvidence[i].any((w) => _near(f.words, [w])) &&
          row.quantity!.unit == unit &&
          (value == null || value == row.quantity!.value) &&
          rate == row.rateMicros)
        retained = true;
    }
    if (!retained) {
      retained = b.findings.any((other) {
        if (other.issue != ParseIssue.unclassifiedRow ||
            !_near(f.words, other.words))
          return false;
        final p = _partialQuantity(other.words);
        return p != null &&
            p[2] == partial[2] &&
            parseFixed(p[3]!, 6) == rate &&
            (value == null || (p[1] != null && parseFixed(p[1]!, 6) == value));
      });
    }
    if (!retained) return false;
  }
  int unresolved(ReceiptDraft d) => d.findings
      .where(
        (f) =>
            f.issue == ParseIssue.unclassifiedRow ||
            f.issue == ParseIssue.wrappedNameNeedsReview,
      )
      .length;
  return unresolved(b) < unresolved(a);
}

/// Adopt observations only for the initially unresolved bands. Complete names,
/// prices, quantities and header fields retain their original word identities;
/// worse OCR elsewhere in a retry cannot overwrite them.
OcrPage? recoverReceiptRecognition(OcrPage original, OcrPage alternate) {
  if (original.width != alternate.width ||
      original.height != alternate.height ||
      !needsReceiptRecognitionRetry(original))
    return null;
  final a = _draft(original)!, b = _draft(alternate);
  if (b == null ||
      a.rows.length != b.rows.length ||
      a.printedTotal != b.printedTotal)
    return null;
  for (var i = 0; i < a.rows.length; i++) {
    if (a.rows[i].cents != b.rows[i].cents || a.rows[i].kind != b.rows[i].kind)
      return null;
  }
  final bands = ReceiptBands(alternate).bands;
  final removed = <OcrWord>{}, added = <OcrWord>{};
  for (final finding in a.findings.where(
    (f) => f.issue == ParseIssue.unclassifiedRow,
  )) {
    final options = <List<OcrWord>>[];
    for (final band in bands.where((band) => _near(finding.words, band))) {
      if (band.any((w) => w.clippedToImage)) continue;
      if (_notice(_text(finding.words))) {
        if (receiptHeaderNotice(_text(band))) options.add(band);
        continue;
      }
      if (_partialQuantity(band) == null) continue;
      for (var i = 0; i < b.rows.length; i++) {
        if (a.rows[i].quantity != null ||
            b.rows[i].quantity == null ||
            b.rows[i].quantityMatches != true ||
            !band.every(b.rowEvidence[i].contains))
          continue;
        final ax = a.rowEvidence[i]
            .where((w) => w.box.left >= a.parseContext!.priceColumnLeft)
            .toList();
        final bx = b.rowEvidence[i]
            .where((w) => w.box.left >= b.parseContext!.priceColumnLeft)
            .toList();
        if (_near(ax, bx)) options.add(band);
      }
    }
    if (options.length != 1) continue;
    removed.addAll(finding.words);
    added.addAll(options.single);
  }
  if (removed.isEmpty) return null;
  final recovered = OcrPage(
    original.width,
    original.height,
    [...original.words.where((w) => !removed.contains(w)), ...added],
    baselineSlope: original.baselineSlope,
    lineSlopes: original.lineSlopes,
  );
  return receiptRecognitionImproves(original, recovered) ? recovered : null;
}
