import 'amount_geometry.dart';
import 'finance.dart';
import 'geometry.dart';
import 'parser.dart';
import 'receipt_branch.dart';
import 'receipt_date.dart';
import 'receipt_syntax.dart';

class RetailItemBlock {
  RetailItemBlock(
    this.code,
    this.name,
    this.quantity,
    this.charge,
    this.taxCode,
  );
  final OcrWord code;
  final List<OcrWord> name, quantity, charge, taxCode;
}

/// A structural format: SKU/name followed by a quantity/@/rate/charge line,
/// item-count marker, displayed total, card payment and a footer timestamp.
/// Store names, prices, receipt sums and expected annotations do not select it.
class RetailBlocks {
  RetailBlocks(
    this.page,
    this.items,
    this.count,
    this.totalLabel,
    this.display,
    this.paymentLabel,
    this.payment,
  );
  final OcrPage page;
  final List<RetailItemBlock> items;
  final List<OcrWord> count, totalLabel, display, payment;
  final OcrWord paymentLabel;
  double get itemTop => items.first.code.box.top - 1;
  double get priceLeft =>
      items
          .map((i) => i.charge.first.box.left)
          .reduce((a, b) => a < b ? a : b) -
      1;
}

List<OcrWord> _ordered(Iterable<OcrWord> words) =>
    words.toList()..sort((a, b) => a.box.left.compareTo(b.box.left));
String _text(Iterable<OcrWord> words) =>
    words.map((w) => w.text).join(' ').trim();
bool _near(OcrWord a, OcrWord b, double factor) =>
    (a.box.centerY - b.box.centerY).abs() <=
    (a.box.height < b.box.height ? a.box.height : b.box.height) * factor;
BigInt? _cents(List<OcrWord> words) {
  final literal = joinAmountWords(_ordered(words));
  return literal == null
      ? null
      : parseCents(normalizedOcrAmountLiteral(literal));
}

RetailBlocks? detectRetailBlocks(OcrPage page) {
  final titles = page.words
      .where((w) => w.text.toUpperCase() == 'KASSAKUITTI')
      .toList();
  if (titles.length != 1 || !page.words.any((w) => euroCurrencyMarker(w.text)))
    return null;
  final counts = page.words
      .where(
        (w) =>
            w.text.toUpperCase() == 'TUOTTEITA' &&
            w.box.top > titles.single.box.bottom,
      )
      .toList();
  if (counts.length != 1) return null;
  final count = _ordered(page.words.where((w) => _near(w, counts.single, .6)));
  if (!RegExp(
    r'^TUOTTEITA\s+KPL:\s+[1-9][0-9]*$',
    caseSensitive: false,
  ).hasMatch(_text(count)))
    return null;
  final cards =
      page.words
          .where(
            (w) =>
                RegExp(
                  r'^(VISA|MASTERCARD)$',
                  caseSensitive: false,
                ).hasMatch(w.text) &&
                w.box.top > counts.single.box.bottom,
          )
          .toList()
        ..sort((a, b) => a.box.top.compareTo(b.box.top));
  if (cards.isEmpty) return null;
  final card = cards.first;
  final payment = _ordered(
    page.words.where((w) => w.box.left > card.box.right && _near(w, card, .8)),
  );
  if (_cents(payment) == null || payment.any((w) => w.clippedToImage))
    return null;
  final codes =
      page.words
          .where(
            (w) =>
                RegExp(r'^[0-9]{2,6}-[0-9]{2,6}$').hasMatch(w.text) &&
                w.box.top > titles.single.box.bottom &&
                w.box.bottom < counts.single.box.top,
          )
          .toList()
        ..sort((a, b) => a.box.top.compareTo(b.box.top));
  if (codes.isEmpty) return null;
  final items = <RetailItemBlock>[];
  for (final (index, code) in codes.indexed) {
    final end = index + 1 < codes.length
        ? codes[index + 1].box.top
        : counts.single.box.top;
    final name = _ordered(
      page.words.where(
        (w) => w.box.left > code.box.right && _near(w, code, .6),
      ),
    );
    if (name.isEmpty || !RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]').hasMatch(_text(name)))
      return null;
    final right = page.words
        .where(
          (w) =>
              w.box.left > name.last.box.right + code.box.height * .5 &&
              (w.box.right - payment.last.box.right).abs() <=
                  w.box.height * 2 &&
              w.box.top >= code.box.top &&
              w.box.bottom < end,
        )
        .toList();
    final amounts = amountCandidates(right);
    if (amounts.length != 1) return null;
    final amount = amounts.single;
    final charge = _ordered(
      right.where(
        (w) => w.box.left >= amount.box.left && w.box.right <= amount.box.right,
      ),
    );
    if (_cents(charge) == null) return null;
    final quantity = _ordered(
      page.words.where(
        (w) =>
            !name.contains(w) &&
            w.box.left > code.box.right &&
            w.box.right < charge.first.box.left &&
            w.box.top >= name.first.box.bottom - 2 &&
            w.box.centerY <= charge.last.box.bottom + code.box.height * .3,
      ),
    );
    final taxCode = page.words
        .where(
          (w) =>
              w.box.right < code.box.left &&
              _near(w, code, .6) &&
              RegExp(r'^[a-z]$', caseSensitive: false).hasMatch(w.text),
        )
        .toList();
    if ([
      code,
      ...name,
      ...quantity,
      ...charge,
      ...taxCode,
    ].any((w) => w.clippedToImage))
      return null;
    items.add(RetailItemBlock(code, name, quantity, charge, taxCode));
  }
  final between = _ordered(
    page.words.where(
      (w) =>
          w.box.top > counts.single.box.bottom && w.box.bottom < card.box.top,
    ),
  );
  final labels = <List<OcrWord>>[];
  for (var start = 0; start < between.length; start++) {
    for (
      var end = start + 1;
      end <= between.length && end <= start + 3;
      end++
    ) {
      final words = between.sublist(start, end);
      if (words.every((w) => _near(w, words.first, .6)) &&
          receiptTotalLabel(words.map((w) => w.text).join('')) != null)
        labels.add(words);
    }
  }
  if (labels.length != 1) return null;
  final label = labels.single;
  final edge = items.first.charge.last.box.right;
  final display = _ordered(
    between.where(
      (w) =>
          !label.contains(w) &&
          w.box.left > label.last.box.right &&
          (w.box.right - edge).abs() <= w.box.height * 2 &&
          w.box.centerY >=
              label.first.box.centerY - label.first.box.height * .5 &&
          w.box.centerY <= label.first.box.bottom + label.first.box.height * 2,
    ),
  );
  if ([...count, ...label, ...display].any((w) => w.clippedToImage))
    return null;
  if (display.isNotEmpty && display.any((w) => !_near(w, display.first, .6)))
    return null;
  return RetailBlocks(page, items, count, label, display, card, payment);
}

List<List<OcrWord>> retailDateBands(RetailBlocks data) {
  final result = <List<OcrWord>>[];
  for (final w in data.page.words) {
    if (w.box.top <= data.paymentLabel.box.bottom ||
        !RegExp(r'^\d{1,2}[/.]\d{1,2}[/.]\d{4}$').hasMatch(w.text))
      continue;
    final clocks = data.page.words
        .where(
          (other) =>
              other.box.left > w.box.right &&
              other.box.left - w.box.right <= w.box.height * 2 &&
              _near(w, other, .6) &&
              RegExp(r'^\d{1,2}:\d{2}(?::\d{2})?$').hasMatch(other.text),
        )
        .toList();
    if (clocks.isEmpty) result.add([w]);
    for (final clock in clocks) result.add([w, clock]);
  }
  return result;
}

ReceiptDateResult _date(RetailBlocks data) {
  final readings = [...retailDateBands(data), ...data.page.alternativeDates];
  final texts = readings
      .map((b) => _text(b).replaceAll('/', '.'))
      .toSet()
      .toList();
  if (texts.isEmpty)
    return ReceiptDateResult(ReceiptDateState.missing, null, [], []);
  if (data.page.alternativeDates.isEmpty ||
      texts.length != 1 ||
      readings.any((b) => b.any((w) => w.clippedToImage)))
    return ReceiptDateResult(ReceiptDateState.ambiguous, null, [], texts);
  return parseReceiptDate(texts.single);
}

ReceiptDraft parseRetailBlocks(RetailBlocks data) {
  final page = data.page;
  final rows = <FinancialRow>[],
      evidence = <List<OcrWord>>[],
      findings = <ParseFinding>[],
      notes = <String>[];
  final used = <OcrWord>{};
  for (final item in data.items) {
    final index = rows.length;
    final words = [
      ...item.taxCode,
      item.code,
      ...item.name,
      ...item.quantity,
      ...item.charge,
    ];
    used.addAll(words);
    evidence.add(words);
    final match = RegExp(
      r'^([-\u2212]?[0-9]+(?:[,.][0-9]+)?)\s*@\s*([0-9]+[,.][0-9]{2})(?:\s*(?:EUR|€))?$',
    ).firstMatch(normalizedOcrAmountLiteral(_text(item.quantity)));
    final quantity = match == null ? null : parseFixed(match[1]!, 6),
        rate = match == null ? null : parseFixed(match[2]!, 6);
    final row = FinancialRow(
      name: _text(item.name),
      cents: _cents(item.charge)!,
      quantity: quantity == null
          ? null
          : Quantity(quantity, 6, QuantityUnit.piece),
      rateMicros: rate,
    );
    rows.add(row);
    if (row.quantityMatches != true)
      findings.add(
        ParseFinding(
          ParseIssue.quantityMismatch,
          rowIndex: index,
          scope: FindingScope.item,
          words: words,
        ),
      );
  }
  // Only a complete parenthesized savings note is nonfinancial. Unknown body
  // text remains uncovered and therefore blocks Save.
  final physical = ReceiptBands(OcrPage(page.width, page.height, page.words))
      .bands;
  final noteWords = <OcrWord>{};
  for (final band in physical) {
    if (band.every(
          (w) =>
              w.box.top >= data.itemTop &&
              w.box.bottom < data.count.first.box.top,
        ) &&
        RegExp(
          r'^\(KAMPANJAS[ÄA]{2}ST[ÖOŐ]\s+[0-9]+[,.][0-9]{2}\)$',
          caseSensitive: false,
        ).hasMatch(_text(band))) {
      notes.add(_text(band));
      noteWords.addAll(band);
    }
  }
  final paid = _cents(data.payment)!;
  final displayed = _cents(data.display);
  if (displayed != paid)
    findings.add(
      ParseFinding(
        ParseIssue.totalLabelNeedsReview,
        scope: FindingScope.total,
        words: [
          ...data.totalLabel,
          ...data.display,
          data.paymentLabel,
          ...data.payment,
        ],
        totalEvidence: TotalAmountEvidence(
          _text(data.display),
          displayed,
          paid,
        ),
      ),
    );
  notes.add('${_text(data.totalLabel)}: ${_text(data.display)}');
  notes.add('${data.paymentLabel.text}: ${_text(data.payment)}');
  final header = page.words.where((w) => w.box.bottom < data.itemTop).toList();
  final headerBands = physical.where((b) => b.every(header.contains)).toList();
  final branches = receiptBranchCandidates(headerBands).toList();
  for (final b in headerBands) {
    if (b.length >= 3 &&
        RegExp(r'^[oO0]$').hasMatch(b.first.text) &&
        b.first.box.height >= 60 &&
        (b.first.box.right - b.first.box.left) / b.first.box.height > .8 &&
        (b.first.box.right - b.first.box.left) / b.first.box.height < 1.2 &&
        b.skip(1).every((w) => w.box.height >= b.first.box.height * .7))
      branches.addAll(receiptBranchCandidates([b.skip(1).toList()]));
  }
  final footer = page.words
      .where(
        (w) =>
            w.box.top >=
            data.paymentLabel.box.top - data.paymentLabel.box.height * .5,
      )
      .toList();
  final coverage = ReceiptEvidenceCoverage(
    sourceWords: page.words,
    header: [...header, ...data.count, ...noteWords],
    rows: used,
    findings: findings.expand((f) => f.words),
    totals: [...data.totalLabel, ...data.display, ...data.payment],
    footer: footer,
  );
  return ReceiptDraft(
    rows,
    paid,
    findings.map((f) => f.issue),
    notes,
    _date(data),
    const [],
    rowEvidence: evidence,
    findings: findings,
    evidenceCoverage: coverage,
    parseContext: ReceiptParseContext(page, data.itemTop, data.priceLeft),
    branchCandidates: branches,
  );
}
