import 'finance.dart';
import 'amount_geometry.dart';
import 'geometry.dart';
import 'receipt_anchors.dart';
import 'receipt_date.dart';
import 'receipt_branch.dart';
import 'receipt_syntax.dart';
import 'promotions.dart';
import 'retail_blocks.dart';

enum ParseIssue {
  missingTotal,
  ambiguousTotal,
  unclassifiedRow,
  ambiguousGeometry,
  invalidAmount,
  quantityWithoutProduct,
  quantityMismatch,
  discountNeedsReview,
  wrappedNameNeedsReview,
  skewAdjusted,
  totalLabelNeedsReview,
  normalizedOcrAmount,
  unassignedSource,
  geometrySource,
  removedSource,
}

class WrappedNameCandidate {
  const WrappedNameCandidate(this.rowIndex, this.proposedName);
  final int rowIndex;
  final String proposedName;
}

enum DiscountFindingKind { explanatoryPrice, postedDiscount }

class QuantityRateCandidate {
  const QuantityRateCandidate(this.quantity, this.rateMicros);
  final Quantity quantity;
  final BigInt rateMicros;
}

enum FindingScope { receipt, item, total }

enum GeometryFindingKind {
  sectionBoundary,
  priceBoundary,
  ambiguousBand,
  wordOverlap,
  imageEdge,
  skew,
}

class ReceiptParseContext {
  const ReceiptParseContext(this.page, this.itemTop, this.priceColumnLeft);
  final OcrPage page;
  final double itemTop, priceColumnLeft;
}

/// Structural source coverage, not proof that text was read or classified
/// correctly. Word identities are preserved, including identical OCR strings.
class ReceiptEvidenceCoverage {
  ReceiptEvidenceCoverage({
    required Iterable<OcrWord> sourceWords,
    required Iterable<OcrWord> header,
    required Iterable<OcrWord> rows,
    required Iterable<OcrWord> findings,
    required Iterable<OcrWord> totals,
    required Iterable<OcrWord> footer,
  }) : sourceWords = List.unmodifiable(sourceWords) {
    final assigned = {...header, ...rows, ...findings, ...totals, ...footer};
    unassignedWords = List.unmodifiable(
      this.sourceWords.where((w) => !assigned.contains(w)),
    );
  }
  final List<OcrWord> sourceWords;
  late final List<OcrWord> unassignedWords;
  bool get complete => unassignedWords.isEmpty;
}

/// One occurrence, rather than a deduplicated category. Indices refer to the
/// immutable draft rows, never the current position in an edited row list.
class ParseFinding {
  ParseFinding(
    this.issue, {
    this.rowIndex,
    Iterable<OcrWord> words = const [],
    this.quantityCandidate,
    this.discountKind,
    this.scope = FindingScope.receipt,
    this.geometryKind,
    this.totalEvidence,
  }) : words = List.unmodifiable(words);
  final ParseIssue issue;
  final int? rowIndex;
  final List<OcrWord> words;
  final QuantityRateCandidate? quantityCandidate;
  final DiscountFindingKind? discountKind;
  final FindingScope scope;
  final GeometryFindingKind? geometryKind;
  final TotalAmountEvidence? totalEvidence;
}

class TotalAmountEvidence {
  const TotalAmountEvidence(
    this.displayedText,
    this.displayedCents,
    this.paymentCents,
  );
  final String displayedText;
  final BigInt? displayedCents;
  final BigInt paymentCents;
}

class ReceiptDraft {
  ReceiptDraft(
    Iterable<FinancialRow> rows,
    this.printedTotal,
    Iterable<ParseIssue> issues,
    Iterable<String> notes,
    this.date,
    Iterable<WrappedNameCandidate> wrappedNames, {
    Iterable<Iterable<OcrWord>> rowEvidence = const [],
    Iterable<ParseFinding> findings = const [],
    Iterable<ParseFinding> diagnostics = const [],
    this.evidenceCoverage,
    this.parseContext,
    Iterable<ReceiptBranchCandidate> branchCandidates = const [],
  }) : rowEvidence = List.unmodifiable(
         rowEvidence.map((words) => List<OcrWord>.unmodifiable(words)),
       ),
       rows = List.unmodifiable(rows),
       issues = Set.unmodifiable(issues),
       notes = List.unmodifiable(notes),
       wrappedNames = List.unmodifiable(wrappedNames),
       findings = List.unmodifiable(findings),
       diagnostics = List.unmodifiable(diagnostics),
       branchCandidates = List.unmodifiable(branchCandidates);
  final List<ReceiptBranchCandidate> branchCandidates;
  final List<ParseFinding> findings;

  /// Source-backed successful cleanup; not a pending user decision.
  final List<ParseFinding> diagnostics;
  final ReceiptEvidenceCoverage? evidenceCoverage;
  final ReceiptParseContext? parseContext;
  final List<FinancialRow> rows;

  /// Original words associated with each row, including attached quantity lines
  /// and proposed wrapped descriptions. Empty for manually constructed drafts.
  final List<List<OcrWord>> rowEvidence;
  final BigInt? printedTotal;
  final Set<ParseIssue> issues;
  final ReceiptDateResult date;
  final List<WrappedNameCandidate> wrappedNames;

  /// Explanatory discount text is not a second financial contribution.
  final List<String> notes;
  Reconciliation get totals => Reconciliation(rows, printedTotal);
  bool get requiresReview => true;
}

/// Initial S-style single-column parser. Caller supplies the item section top
/// and price-column left edge in this page's pixel coordinates. These are
/// explicit layout hints, not inferred branch/date recognition.
ReceiptDraft parseReceipt(
  OcrPage page, {
  required double itemTop,
  required double priceColumnLeft,
}) {
  if (!itemTop.isFinite ||
      !priceColumnLeft.isFinite ||
      itemTop < 0 ||
      itemTop >= page.height ||
      priceColumnLeft <= 0 ||
      priceColumnLeft >= page.width) {
    throw ArgumentError('Layout hints outside page');
  }
  final retail = detectRetailBlocks(page);
  if (retail != null &&
      (retail.itemTop - itemTop).abs() < .5 &&
      (retail.priceLeft - priceColumnLeft).abs() < .5)
    return parseRetailBlocks(retail);
  final issues = <ParseIssue>{};
  final findings = <ParseFinding>[];
  final diagnostics = <ParseFinding>[];
  Iterable<OcrWord> activeWords = const [];
  int? activeRow;
  var activeScope = FindingScope.receipt;
  void report(
    ParseIssue issue, {
    QuantityRateCandidate? quantityCandidate,
    DiscountFindingKind? discountKind,
    GeometryFindingKind? geometryKind,
    bool informational = false,
  }) {
    if (!informational) issues.add(issue);
    (informational ? diagnostics : findings).add(
      ParseFinding(
        issue,
        rowIndex: activeRow,
        words: activeWords,
        quantityCandidate: quantityCandidate,
        discountKind: discountKind,
        scope: activeScope,
        geometryKind: geometryKind,
      ),
    );
  }

  if (page.skewAdjusted) {
    activeWords = page.words;
    report(
      ParseIssue.skewAdjusted,
      geometryKind: GeometryFindingKind.skew,
      informational: true,
    );
  }
  for (final word in page.words.where((word) => word.clippedToImage)) {
    activeWords = [word];
    report(
      ParseIssue.ambiguousGeometry,
      geometryKind: GeometryFindingKind.imageEdge,
    );
  }
  for (final kind in [
    GeometryFindingKind.sectionBoundary,
    GeometryFindingKind.priceBoundary,
  ]) {
    final words = page.words
        .where(
          (w) => kind == GeometryFindingKind.sectionBoundary
              ? w.box.top < itemTop && w.box.bottom > itemTop
              : w.box.top >= itemTop &&
                    w.box.left < priceColumnLeft &&
                    w.box.right > priceColumnLeft,
        )
        .toList();
    if (words.isNotEmpty) {
      activeWords = words;
      report(ParseIssue.ambiguousGeometry, geometryKind: kind);
    }
  }
  final reconstructed = receiptAnchorBands(page);
  final bands = reconstructed.bands;
  for (final words in reconstructed.ambiguous) {
    activeWords = words;
    report(
      ParseIssue.ambiguousGeometry,
      geometryKind: GeometryFindingKind.ambiguousBand,
    );
  }
  for (final band in bands) {
    activeWords = band;
    band.sort((a, b) => a.box.left.compareTo(b.box.left));
    for (var i = 1; i < band.length; i++) {
      if (band[i].box.left < band[i - 1].box.right)
        report(
          ParseIssue.ambiguousGeometry,
          geometryKind: GeometryFindingKind.wordOverlap,
        );
    }
  }
  String label(List<OcrWord> band) => band
      .where((w) => w.box.left < priceColumnLeft)
      .map((w) => w.text)
      .join(' ')
      .trim();
  String price(List<OcrWord> band) {
    final tokens = band.where((w) => w.box.left >= priceColumnLeft).toList();
    return joinAmountWords(tokens) ?? tokens.map((w) => w.text).join(' | ');
  }

  BigInt? amount(String text) {
    text = amountWithoutCurrency(text);
    final strict = parseCents(text);
    if (strict != null) return strict;
    // Only decimal-adjacent whitespace and a leading OCR dash are recovered.
    // The printed value is proposed with an explicit review finding.
    final normalized = normalizedOcrAmountLiteral(text);
    final parsed = parseCents(normalized);
    if (parsed != null)
      report(
        ParseIssue.normalizedOcrAmount,
        informational: !RegExp(r'^[\u2013\u2014]').hasMatch(text),
      );
    return parsed;
  }

  final date = findReceiptHeaderDate(
    bands.where((b) => b.every((w) => w.box.bottom <= itemTop)).toList(),
  );
  final branchCandidates = [
    ...receiptBranchCandidates(
      bands.where((b) => b.every((w) => w.box.bottom <= itemTop)),
    ),
    for (final reading in page.headerReadings)
      if (reading.isNotEmpty &&
          reading.every((w) => !w.clippedToImage && w.box.bottom <= itemTop))
        ...receiptBranchCandidates([reading]),
  ];
  bands.removeWhere((b) => b.any((w) => w.box.top < itemTop));
  final totals = bands
      .where((b) => receiptTotalLabel(label(b)) != null)
      .toList();
  // VAT and payment sections are never scanned for purchased items.
  final footer = bands.indexWhere((b) => receiptFooterLabel(label(b)));
  final candidates = totals
      .where((b) => footer < 0 || bands.indexOf(b) < footer)
      .toList();
  // Only an uninterrupted prefix of exact, unpriced boilerplate is header
  // evidence. Unknown descriptions or a posted amount end that prefix; they
  // may be an unpriced product and must not disappear into header metadata.
  final headerNotices = <List<OcrWord>>{};
  if (date.printed != null) {
    for (final band in bands) {
      if (!receiptHeaderNotice(band.map((w) => w.text).join(' '))) break;
      headerNotices.add(band);
    }
  }
  activeWords = candidates.expand((band) => band);
  activeScope = FindingScope.total;
  BigInt? total;
  if (candidates.isEmpty) {
    report(ParseIssue.missingTotal);
  } else if (candidates.length > 1) {
    report(ParseIssue.ambiguousTotal);
  } else {
    total = amount(price(candidates.single));
    if (receiptTotalLabel(label(candidates.single)) != 'YHTEENSÄ') {
      report(ParseIssue.totalLabelNeedsReview, informational: true);
    }
    if (total == null) report(ParseIssue.invalidAmount);
  }
  // Finalize geometry only after identifying non-financial evidence. A unique
  // readable pre-footer total anchors footer exclusion. Unknown post-total text
  // stays uncovered; absent/ambiguous totals retain conservative geometry checks.
  final totalBottom = total == null
      ? null
      : candidates.single
            .map((word) => page.baselineY(word) + word.box.height / 2)
            .reduce((a, b) => a > b ? a : b);
  final returnHeadings = <List<OcrWord>>{};
  for (var i = 0; i < bands.length; i++) {
    if (bands[i].map((w) => w.text).join(' ').trim().toUpperCase() !=
        'PALAUTUS:')
      continue;
    if (totalBottom != null &&
        bands[i].every(
          (w) => page.baselineY(w) - w.box.height / 2 > totalBottom,
        ) &&
        i + 1 < bands.length &&
        RegExp(r'^KÄTEINEN(?:\s|$)')
            .hasMatch(label(bands[i + 1]).toUpperCase())) {
      returnHeadings.add(bands[i]);
    } else if (i + 1 < bands.length &&
        receiptDepositReturnLabel(label(bands[i + 1])) &&
        (parseCents(normalizedOcrAmountLiteral(price(bands[i + 1])))
                ?.isNegative ??
            false)) {
      returnHeadings.add(bands[i]);
    }
  }
  final footerWords = <OcrWord>{
    if (footer >= 0 && totalBottom != null)
      ...bands
          .skip(footer)
          .expand((band) => band)
          .where(
            (word) => page.baselineY(word) - word.box.height / 2 > totalBottom,
          ),
  };
  final nonFinancial = <OcrWord>{
    ...headerNotices.expand((band) => band),
    ...footerWords,
    ...returnHeadings.expand((b) => b),
  };
  findings.removeWhere(
    (finding) =>
        finding.issue == ParseIssue.ambiguousGeometry &&
        finding.geometryKind != GeometryFindingKind.sectionBoundary &&
        finding.words.isNotEmpty &&
        finding.words.every(
          finding.geometryKind == GeometryFindingKind.imageEdge
              ? footerWords.contains
              : nonFinancial.contains,
        ),
  );
  issues
    ..clear()
    ..addAll(findings.map((finding) => finding.issue));
  final end = candidates.isNotEmpty
      ? bands.indexOf(candidates.first)
      : footer >= 0
      ? footer
      : bands.length;
  final rows = <FinancialRow>[];
  final rowEvidence = <List<OcrWord>>[];
  final notes = <String>[];
  if (returnHeadings.isNotEmpty &&
      footer >= 0 &&
      label(bands[footer]).toUpperCase() == 'KÄTEINEN')
    notes.add(bands[footer].map((w) => w.text).join(' '));
  final wrappedNames = <WrappedNameCandidate>[];
  List<OcrWord>? pendingDescription;
  var canAttachQuantity = false;
  final quantityPattern = RegExp(
    r'^([-\u2212]?[0-9]+(?:[,.][0-9]+)?)\s+(kg|kpl|l)\.?\s+(?:[x×]\s*)?([0-9]+(?:[,.][0-9]+)?)\s+(?:€|EUR|E(?=/))?/?(kg|kpl|l)\.?$',
    caseSensitive: false,
  );
  for (final band in bands.take(end)) {
    if (headerNotices.contains(band) || returnHeadings.contains(band)) continue;
    activeWords = band;
    activeScope = FindingScope.item;
    activeRow = null;
    final preceding = pendingDescription;
    pendingDescription = null;
    final name = label(band);
    final upper = name.toUpperCase();
    final amountText = price(band);
    final fullText = band.map((w) => w.text).join(' ');
    // Recover decimal-adjacent OCR whitespace only within the complete quantity
    // grammar. Distant fragments and separate digit runs must remain unparsed.
    final closeDecimalFragments = !List.generate(band.length - 1, (i) => i).any(
      (i) =>
          ((RegExp(r'[,.]$').hasMatch(band[i].text.trim()) &&
                  !RegExp(
                    r'^(?:KG|KPL|L)\.$',
                    caseSensitive: false,
                  ).hasMatch(band[i].text.trim()) &&
                  RegExp(r'^[0-9]').hasMatch(band[i + 1].text.trim())) ||
              (RegExp(r'[0-9]$').hasMatch(band[i].text.trim()) &&
                  RegExp(r'^[,.]').hasMatch(band[i + 1].text.trim()))) &&
          band[i + 1].box.left - band[i].box.right >
              (band[i].box.height < band[i + 1].box.height
                  ? band[i].box.height
                  : band[i + 1].box.height),
    );
    final unitText = fullText.replaceAllMapped(
      RegExp(r'\b(kg|kpl|l)\.(?=\s)', caseSensitive: false),
      (m) => m[1]!,
    );
    final quantityText = closeDecimalFragments
        ? unitText
              .replaceAll(RegExp(r'(?<=[,.])\s+(?=[0-9])'), '')
              .replaceAll(RegExp(r'(?<=[0-9])\s+(?=[,.])'), '')
        : unitText;
    final pieceText =
        RegExp(
          r'^\d+\s+KPL\s+\d+[,.]\d+\s+(?:€/XPL|CKPL)$',
          caseSensitive: false,
        ).hasMatch(quantityText)
        ? quantityText.replaceFirst(RegExp(r'\S+$'), '€/KPL')
        : quantityText;
    final quantity = quantityPattern.firstMatch(pieceText);
    if (quantity != null) {
      final value = parseFixed(quantity[1]!, 6);
      final rate = parseFixed(quantity[3]!, 6);
      final unit = switch (quantity[2]!.toLowerCase()) {
        'kg' => QuantityUnit.kg,
        'kpl' => QuantityUnit.piece,
        'l' => QuantityUnit.litre,
        _ => QuantityUnit.unknown,
      };
      final candidate =
          value != null &&
              rate != null &&
              quantity[2]!.toLowerCase() == quantity[4]!.toLowerCase()
          ? QuantityRateCandidate(Quantity(value, 6, unit), rate)
          : null;
      if (!canAttachQuantity ||
          rows.isEmpty ||
          value == null ||
          rate == null ||
          quantity[2]!.toLowerCase() != quantity[4]!.toLowerCase()) {
        report(ParseIssue.quantityWithoutProduct, quantityCandidate: candidate);
        notes.add(fullText);
      } else {
        rows[rows.length - 1] = rows.last.withQuantity(
          Quantity(value, 6, unit),
          rate,
        );
        rowEvidence.last.addAll(band);
        activeRow = rows.length - 1;
        activeWords = rowEvidence.last;
        if (pieceText != fullText ||
            RegExp(
              r'\sE/(?:KG|KPL|L)\.?$',
              caseSensitive: false,
            ).hasMatch(quantityText) ||
            quantityText.endsWith('.') ||
            RegExp(
              r'\b(?:KG|KPL|L)\.\s',
              caseSensitive: false,
            ).hasMatch(quantityText))
          report(ParseIssue.normalizedOcrAmount, informational: true);
        if (rows.last.quantityMatches == false)
          report(ParseIssue.quantityMismatch);
      }
      canAttachQuantity = false;
      continue;
    }
    canAttachQuantity = false;
    if (RegExp(r'^(NORM\.?|NORMAALIHINTA|KAMPANJA)(?:\s|$)').hasMatch(upper)) {
      notes.add(fullText);
      report(
        ParseIssue.discountNeedsReview,
        discountKind: DiscountFindingKind.explanatoryPrice,
      );
      continue;
    }
    // A valid posted row will use this index; malformed/unclassified bands
    // are reset below because they never become a row.
    activeRow = name.isEmpty ? null : rows.length;
    final cents = amount(amountText);
    if (name.isEmpty || cents == null) {
      activeRow = null;
      notes.add(fullText);
      report(
        amountText.isNotEmpty
            ? ParseIssue.invalidAmount
            : ParseIssue.unclassifiedRow,
      );
      // Only propose a single adjacent description line. Keep the original
      // row and note unchanged; missing prices can masquerade as wrapping.
      if (name.isNotEmpty &&
          amountText.isEmpty &&
          !RegExp(r'[0-9€/=]').hasMatch(name))
        pendingDescription = band;
      continue;
    }
    final kind =
        (RegExp(r'^PANTTI(?:\s|$)').hasMatch(upper) ||
            receiptDepositDenomination(upper) != null ||
            receiptDepositReturnLabel(upper))
        ? LineKind.deposit
        : RegExp(r'^(ALENNUS|ALE)(?:\s|$)').hasMatch(upper)
        ? LineKind.discount
        : LineKind.product;
    if (kind == LineKind.discount) {
      report(
        ParseIssue.discountNeedsReview,
        discountKind: DiscountFindingKind.postedDiscount,
      );
    }
    rows.add(FinancialRow(name: name, cents: cents, kind: kind));
    rowEvidence.add(List.of(band));
    if (preceding != null &&
        kind == LineKind.product &&
        (preceding.first.box.left - band.first.box.left).abs() <=
            band.first.box.height &&
        band.first.box.top - preceding.first.box.bottom <=
            1.5 * band.first.box.height) {
      wrappedNames.add(
        WrappedNameCandidate(rows.length - 1, '${label(preceding)} $name'),
      );
      rowEvidence.last.insertAll(0, preceding);
      activeWords = rowEvidence.last;
      report(ParseIssue.wrappedNameNeedsReview);
    }
    canAttachQuantity = kind == LineKind.product || kind == LineKind.deposit;
  }
  // A tiny overlap between alphabetic fragments of one complete description
  // cannot change the price assignment. Numeric/unit overlaps remain uncertain.
  for (final finding in findings.toList()) {
    if (finding.geometryKind != GeometryFindingKind.wordOverlap ||
        finding.words.any((w) => w.clippedToImage) ||
        reconstructed.ambiguous.any((b) => b.any(finding.words.contains)))
      continue;
    final overlaps = <int>[
      for (var i = 1; i < finding.words.length; i++)
        if (finding.words[i - 1].box.right > finding.words[i].box.left) i,
    ];
    final dateParts = <OcrWord>{
      if (finding.words.every((w) => w.box.bottom <= itemTop))
        for (var start = 0; start < finding.words.length; start++)
          for (
            var end = start + 1;
            end <= finding.words.length && end <= start + 5;
            end++
          )
            if (parseReceiptDate(
                  finding.words
                      .sublist(start, end)
                      .map((w) => w.text)
                      .join(' '),
                ).state ==
                ReceiptDateState.valid)
              ...finding.words.sublist(start, end),
    };
    if (date.state == ReceiptDateState.valid &&
        finding.words.every((w) => w.box.bottom <= itemTop) &&
        overlaps.isNotEmpty &&
        overlaps.every(
          (i) =>
              dateParts.contains(finding.words[i - 1]) &&
              dateParts.contains(finding.words[i]) &&
              RegExp(r'^\d{1,2}[.]$').hasMatch(finding.words[i - 1].text) &&
              RegExp(r'^\d{1,4}[.]?$').hasMatch(finding.words[i].text) &&
              finding.words[i - 1].box.right - finding.words[i].box.left <=
                  .1 *
                      (finding.words[i - 1].box.height <
                              finding.words[i].box.height
                          ? finding.words[i - 1].box.height
                          : finding.words[i].box.height),
        )) {
      findings.remove(finding);
      diagnostics.add(finding);
      continue;
    }
    final owners = [
      for (var i = 0; i < rowEvidence.length; i++)
        if (finding.words.every(rowEvidence[i].contains)) i,
    ];
    if (owners.length != 1 ||
        amountCandidates(finding.words).length != 1 ||
        price(finding.words).isEmpty)
      continue;
    final words = finding.words;
    var harmless = true;
    for (var i = 1; i < words.length; i++) {
      final a = words[i - 1], b = words[i];
      final overlap = a.box.right - b.box.left;
      if (overlap <= 0) continue;
      final height = a.box.height < b.box.height ? a.box.height : b.box.height;
      if (a.box.right >= priceColumnLeft ||
          b.box.right >= priceColumnLeft ||
          !RegExp(r'^[A-Za-zÀ-ÖØ-öø-ÿ]+$').hasMatch(a.text) ||
          !RegExp(r'^[A-Za-zÀ-ÖØ-öø-ÿ]+$').hasMatch(b.text) ||
          overlap > height * .15)
        harmless = false;
    }
    if (harmless) {
      findings.remove(finding);
      diagnostics.add(finding);
    }
  }
  ReceiptDraft buildDraft() => ReceiptDraft(
    rows,
    total,
    issues,
    notes,
    date,
    wrappedNames,
    rowEvidence: rowEvidence,
    findings: findings,
    diagnostics: diagnostics,
    branchCandidates: branchCandidates,
    parseContext: ReceiptParseContext(page, itemTop, priceColumnLeft),
    evidenceCoverage: ReceiptEvidenceCoverage(
      sourceWords: page.words,
      header: [
        ...page.words.where((word) => word.box.bottom <= itemTop),
        ...headerNotices.expand((band) => band),
        ...returnHeadings.expand((band) => band),
      ],
      rows: rowEvidence.expand((words) => words),
      // Geometry evidence locates a problem; it does not classify its words.
      // Whole-page skew evidence must not conceal section omissions.
      findings: [...findings, ...diagnostics]
          .where(
            (finding) =>
                finding.issue != ParseIssue.ambiguousGeometry &&
                finding.issue != ParseIssue.skewAdjusted,
          )
          .expand((finding) => finding.words),
      totals: candidates.expand((words) => words),
      footer: footer < 0
          ? const []
          : bands.skip(footer).expand((words) => words),
    ),
  );
  final explained = automaticPromotionFindings(buildDraft());
  findings.removeWhere(explained.contains);
  diagnostics.addAll(explained);
  issues
    ..clear()
    ..addAll(findings.map((f) => f.issue));
  return buildDraft();
}
