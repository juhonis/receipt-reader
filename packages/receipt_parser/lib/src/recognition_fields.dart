import 'amount_geometry.dart';
import 'finance.dart';
import 'geometry.dart';
import 'layout_detection.dart';
import 'layout_recovery.dart';
import 'parser.dart';
import 'retail_blocks.dart';
import 'receipt_syntax.dart';

ReceiptDraft? _draft(OcrPage p) {
  final l = proposeLayout(p);
  return l.available
      ? parseReceipt(
          p,
          itemTop: l.itemTop!,
          priceColumnLeft: l.priceColumnLeft!,
        )
      : null;
}

List<OcrWord> _price(ReceiptDraft d, ParseFinding f) => f.words
    .where((w) => w.box.left >= d.parseContext!.priceColumnLeft)
    .toList();
bool _invalidPrice(ReceiptDraft d, ParseFinding f) =>
    f.issue == ParseIssue.invalidAmount &&
    f.scope == FindingScope.item &&
    _price(d, f).isNotEmpty &&
    f.words.any(
      (w) =>
          w.box.right < d.parseContext!.priceColumnLeft &&
          RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]').hasMatch(w.text),
    ) &&
    !f.words.any((w) => w.clippedToImage);
BigInt? _cents(List<OcrWord> words) {
  final literal = joinAmountWords(words);
  return literal == null
      ? null
      : parseCents(normalizedOcrAmountLiteral(literal));
}

String _digits(List<OcrWord> words) => words
    .map((w) => w.text)
    .join()
    .replaceAll('\u2212', '-')
    .replaceAll(RegExp(r'[^0-9-]'), '');
bool _near(List<OcrWord> a, List<OcrWord> b) {
  if (a.isEmpty || b.isEmpty) return false;
  double y(List<OcrWord> w) =>
      w.map((w) => w.box.centerY).reduce((a, b) => a + b) / w.length;
  final h = [
    ...a,
    ...b,
  ].map((w) => w.box.height).reduce((a, b) => a < b ? a : b);
  return (y(a) - y(b)).abs() <= h * .8;
}

OcrPage _copy(
  OcrPage p,
  Iterable<OcrWord> words, {
  Iterable<Iterable<OcrWord>>? dates,
}) => OcrPage(
  p.width,
  p.height,
  words,
  baselineSlope: p.baselineSlope,
  lineSlopes: p.lineSlopes,
  headerReadings: p.headerReadings,
  alternativeDates: dates ?? p.alternativeDates,
);

bool needsLayoutRetry(OcrPage page) {
  if (page.words.isEmpty || page.words.any((word) => word.clippedToImage))
    return false;
  final issues = proposeLayout(page).issues;
  return issues.contains(LayoutIssue.ambiguousTotal) ||
      issues.contains(LayoutIssue.missingHeaderDate) ||
      issues.contains(LayoutIssue.insufficientRows);
}

OcrPage? recoverLayoutReading(OcrPage original, OcrPage alternate) {
  if (original.width != alternate.width ||
      original.height != alternate.height ||
      !needsLayoutRetry(original))
    return null;
  final observed = _draft(alternate);
  if (observed == null) return null;
  final candidate = OcrPage(
    original.width,
    original.height,
    original.words,
    baselineSlope: alternate.baselineSlope,
    lineSlopes: alternate.lineSlopes,
    headerReadings: original.headerReadings,
    alternativeDates: original.alternativeDates,
  );
  final draft = _draft(candidate);
  if (draft == null ||
      draft.evidenceCoverage?.complete != true ||
      draft.findings.any(
        (finding) => finding.issue == ParseIssue.ambiguousGeometry,
      ))
    return null;
  if (draft.printedTotal == null ||
      draft.printedTotal != observed.printedTotal ||
      draft.rows.length != observed.rows.length)
    return null;
  for (final (index, row) in draft.rows.indexed) {
    if (row.cents != observed.rows[index].cents ||
        row.kind != observed.rows[index].kind ||
        !_near(draft.rowEvidence[index], observed.rowEvidence[index]))
      return null;
  }
  return candidate;
}

bool needsReceiptFieldRetry(OcrPage page) {
  final retail = detectRetailBlocks(page);
  final d = _draft(page);
  if (d == null) return false;
  if (retail != null)
    return page.alternativeDates.isEmpty ||
        d.rows.any((r) => r.quantity == null) ||
        _cents(retail.display) == null;
  return d.findings.any((f) => _invalidPrice(d, f));
}

/// A small, bounded crop around unresolved source evidence, never expected data.
({int left, int top, int right, int bottom})? receiptFieldRegion(OcrPage page) {
  final d = _draft(page);
  if (d == null) return null;
  final retail = detectRetailBlocks(page);
  List<OcrWord>? words;
  if (retail != null) {
    for (var i = 0; i < d.rows.length; i++) {
      if (d.rows[i].quantity == null && retail.items[i].quantity.isNotEmpty) {
        words = retail.items[i].quantity;
        break;
      }
    }
  }
  words ??= d.findings.where((f) => _invalidPrice(d, f)).firstOrNull?.words;
  if (words == null || words.isEmpty) return null;
  final heights = words.map((w) => w.box.height).toList()..sort();
  final padding = heights[heights.length ~/ 2] * 2;
  return (
    left:
        (words.map((w) => w.box.left).reduce((a, b) => a < b ? a : b) - padding)
            .floor()
            .clamp(0, page.width - 1),
    top: (words.map((w) => w.box.top).reduce((a, b) => a < b ? a : b) - padding)
        .floor()
        .clamp(0, page.height - 1),
    right:
        (words.map((w) => w.box.right).reduce((a, b) => a > b ? a : b) +
                padding)
            .ceil()
            .clamp(1, page.width),
    bottom:
        (words.map((w) => w.box.bottom).reduce((a, b) => a > b ? a : b) +
                padding)
            .ceil()
            .clamp(1, page.height),
  );
}

/// Adopt a newly observed decimal separator only in a previously invalid price
/// field. All digits/signs, readable rows and unrelated words are retained.
OcrPage? recoverReceiptFields(OcrPage original, OcrPage alternate) {
  if (original.width != alternate.width || original.height != alternate.height)
    return null;
  final retail = detectRetailBlocks(original);
  if (retail != null) return _recoverRetail(retail, alternate);
  final before = _draft(original);
  if (before == null) return null;
  final bands = ReceiptBands(alternate).bands;
  for (final f in before.findings.where((f) => _invalidPrice(before, f))) {
    final old = _price(before, f);
    final options = <List<OcrWord>>[];
    for (final band in bands) {
      final words = band
          .where((w) => w.box.left >= before.parseContext!.priceColumnLeft)
          .toList();
      if (words.isEmpty ||
          words.any((w) => w.clippedToImage) ||
          !_near(old, words) ||
          _cents(words) == null ||
          _digits(old) != _digits(words))
        continue;
      final h = old.map((w) => w.box.height).reduce((a, b) => a < b ? a : b);
      if ((old.first.box.left - words.first.box.left).abs() > h * 2 ||
          (old.last.box.right - words.last.box.right).abs() > h * 2)
        continue;
      options.add(words);
    }
    if (options.length != 1) continue;
    final added = options.single;
    final merged = _copy(original, [
      ...original.words.where((w) => !old.contains(w)),
      ...added,
    ]);
    final after = _draft(merged);
    if (after == null ||
        after.rows.length != before.rows.length + 1 ||
        !retainsReceiptRows(before, after))
      continue;
    final owners = [
      for (var i = 0; i < after.rows.length; i++)
        if (added.every(after.rowEvidence[i].contains)) i,
    ];
    if (owners.length != 1 ||
        after.rows[owners.single].quantityMatches == false)
      continue;
    if (after.findings
            .where((f) => f.issue == ParseIssue.invalidAmount)
            .length >=
        before.findings
            .where((f) => f.issue == ParseIssue.invalidAmount)
            .length)
      continue;
    return merged;
  }
  return null;
}

OcrPage? _recoverRetail(RetailBlocks original, OcrPage alternate) {
  final page = original.page;
  final other = detectRetailBlocks(alternate);
  final removed = <OcrWord>{}, added = <OcrWord>{};
  final dates = <List<OcrWord>>[...page.alternativeDates];
  if (other != null &&
      other.items.length == original.items.length &&
      _cents(other.payment) == _cents(original.payment) &&
      original.items.indexed.every(
        (e) =>
            e.$2.code.text == other.items[e.$1].code.text &&
            _near([e.$2.code], [other.items[e.$1].code]) &&
            _cents(e.$2.charge) == _cents(other.items[e.$1].charge),
      )) {
    dates.addAll(
      retailDateBands(other).where((b) => b.every((w) => !w.clippedToImage)),
    );
    if (_cents(original.display) == null &&
        _cents(other.display) != null &&
        _near(original.display, other.display)) {
      removed.addAll(original.display);
      added.addAll(other.display);
    }
  }
  final before = parseRetailBlocks(original);
  for (var i = 0; i < original.items.length; i++) {
    if (before.rows[i].quantity != null) continue;
    final item = original.items[i];
    final options = <List<OcrWord>>[];
    for (final band in ReceiptBands(alternate).bands) {
      final words = band
          .where(
            (w) =>
                w.box.left > item.code.box.right &&
                w.box.right < item.charge.first.box.left,
          )
          .toList();
      if (!_near(item.quantity, words) || words.any((w) => w.clippedToImage))
        continue;
      final m = RegExp(
        r'^([-\u2212]?[0-9]+(?:[,.][0-9]+)?)\s*@\s*([0-9]+[,.][0-9]{2})$',
      ).firstMatch(words.map((w) => w.text).join(' '));
      if (m == null) continue;
      final q = parseFixed(m[1]!, 6), rate = parseFixed(m[2]!, 6);
      if (q != null &&
          rate != null &&
          extendedCents(Quantity(q, 6, QuantityUnit.piece), rate) ==
              before.rows[i].cents)
        options.add(words);
    }
    if (options.length == 1) {
      removed.addAll(item.quantity);
      added.addAll(options.single);
    }
  }
  if (removed.isEmpty && dates.length == page.alternativeDates.length)
    return null;
  final merged = _copy(page, [
    ...page.words.where((w) => !removed.contains(w)),
    ...added,
  ], dates: dates);
  final detected = detectRetailBlocks(merged);
  if (detected == null) return null;
  final after = parseRetailBlocks(detected);
  if (after.rows.length != before.rows.length ||
      after.printedTotal != before.printedTotal)
    return null;
  for (var i = 0; i < before.rows.length; i++) {
    final x = before.rows[i], y = after.rows[i];
    if (x.name != y.name || x.cents != y.cents || x.kind != y.kind) return null;
    if (x.quantity != null &&
        (y.quantity == null ||
            x.quantity!.value != y.quantity!.value ||
            x.rateMicros != y.rateMicros))
      return null;
  }
  return merged;
}
