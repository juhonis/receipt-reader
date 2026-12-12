import 'amount_geometry.dart';
import 'geometry.dart';
import 'receipt_anchors.dart';
import 'receipt_date.dart';
import 'receipt_syntax.dart';
import 'retail_blocks.dart';

enum LayoutIssue {
  missingHeaderDate,
  missingTotal,
  ambiguousTotal,
  insufficientRows,
  ambiguousColumn,
}

class LayoutProposal {
  LayoutProposal(
    this.itemTop,
    this.priceColumnLeft,
    Iterable<LayoutIssue> issues,
  ) : issues = Set.unmodifiable(issues);
  final double? itemTop, priceColumnLeft;
  final Set<LayoutIssue> issues;
  bool get available =>
      itemTop != null && priceColumnLeft != null && issues.isEmpty;
  bool get requiresReview => true;
}

/// Conservative single-column proposal. Never chooses boundaries by arithmetic.
/// A complete customer notice can anchor the item section without supplying a date.
LayoutProposal proposeLayout(OcrPage page) {
  final retail = detectRetailBlocks(page);
  if (retail != null)
    return LayoutProposal(retail.itemTop, retail.priceLeft, []);
  LayoutProposal fail(LayoutIssue issue) => LayoutProposal(null, null, [issue]);
  bool sameLine(OcrWord a, OcrWord b) => ReceiptBands.sameLine(page, a, b);
  final reconstructed = receiptAnchorBands(page);
  final footers = page.words.where((w) => receiptFooterLabel(w.text)).toList();
  final footerY = footers.isEmpty
      ? double.infinity
      : footers.map(page.baselineY).reduce((a, b) => a < b ? a : b);
  final totals = page.words
      .where(
        (w) => receiptTotalLabel(w.text) != null && page.baselineY(w) < footerY,
      )
      .toList();
  if (totals.isEmpty) return fail(LayoutIssue.missingTotal);
  if (totals.length != 1) return fail(LayoutIssue.ambiguousTotal);
  final label = totals.single;
  if (page.words.any(
    (word) =>
        word.clippedToImage &&
        page.baselineY(word) - word.box.height / 2 <=
            page.baselineY(label) + label.box.height / 2,
  )) {
    return fail(LayoutIssue.ambiguousColumn);
  }
  final totalLine = reconstructed.bands.singleWhere(
    (line) => line.contains(label),
  );
  final totalAmounts = amountCandidates(totalLine)
      .where((w) => w.box.left > label.box.right)
      .toList();
  if (totalAmounts.length != 1) return fail(LayoutIssue.ambiguousTotal);
  final totalAmount = totalAmounts.single;
  final labelWords =
      totalLine.where((w) => w.box.left < totalAmount.box.left).toList()
        ..sort((a, b) => a.box.left.compareTo(b.box.left));
  if (receiptTotalLabel(labelWords.map((w) => w.text).join(' ')) == null) {
    return fail(LayoutIssue.ambiguousTotal);
  }
  if (reconstructed.ambiguous.any(
    (words) => words.any((w) => page.baselineY(w) < page.baselineY(label)),
  )) {
    return fail(LayoutIssue.ambiguousColumn);
  }
  final headerLines = reconstructed.bands
      .where(
        (line) => line.every((w) => page.baselineY(w) < page.baselineY(label)),
      )
      .toList();
  final dates = headerLines
      .where(
        (line) =>
            findReceiptDate([line.map((w) => w.text).join(' ')]).printed !=
            null,
      )
      .toList();
  final anchors = dates.isNotEmpty
      ? dates
      : headerLines
            .where(
              (line) =>
                  receiptHeaderNotice(line.map((word) => word.text).join(' ')),
            )
            .toList();
  if (anchors.length != 1) return fail(LayoutIssue.missingHeaderDate);
  final anchor = anchors.single.first;
  if (dates.isEmpty &&
      headerLines
          .takeWhile((line) => line != anchors.single)
          .any((line) => amountCandidates(line).isNotEmpty)) {
    return fail(LayoutIssue.missingHeaderDate);
  }
  final tolerance = totalAmount.box.height;
  final lineAmounts = headerLines.map(amountCandidates).toList();
  final amounts = lineAmounts.expand((line) => line).toList();
  final candidates = <OcrWord>[];
  var rightAnchor = totalAmount;
  // Follow the price column upwards from the total. Gentle perspective/curvature
  // can shift its edge by more than one word height across a long receipt, while
  // adjacent posted prices remain aligned. Do not select by amounts or sums.
  for (final line in lineAmounts.reversed) {
    final aligned = line.where((word) {
      final edgeTolerance = word.box.height < rightAnchor.box.height
          ? word.box.height
          : rightAnchor.box.height;
      return page.baselineY(word) > page.baselineY(anchor) &&
          page.baselineY(word) < page.baselineY(label) &&
          (word.box.right - rightAnchor.box.right).abs() <= edgeTolerance;
    }).toList();
    if (aligned.length > 1) return fail(LayoutIssue.ambiguousColumn);
    if (aligned.isEmpty) continue;
    candidates.add(aligned.single);
    rightAnchor = aligned.single;
  }
  candidates.sort((a, b) => page.baselineY(a).compareTo(page.baselineY(b)));
  if (candidates.isEmpty ||
      (candidates.length == 1 &&
          (dates.isEmpty ||
              amounts.length != 1 ||
              headerLines
                      .where(
                        (line) =>
                            page.baselineY(line.first) >
                                page.baselineY(anchor) &&
                            !receiptHeaderNotice(
                              line.map((word) => word.text).join(' '),
                            ),
                      )
                      .length !=
                  1))) {
    return fail(LayoutIssue.insufficientRows);
  }
  for (var i = 1; i < candidates.length; i++) {
    if (sameLine(candidates[i - 1], candidates[i]))
      return fail(LayoutIssue.ambiguousColumn);
  }
  final left = [
    ...candidates,
    totalAmount,
  ].map((w) => w.box.left).reduce((a, b) => a < b ? a : b);
  final boundary = left - tolerance * .25;
  final firstLine = page.words
      .where((w) => sameLine(w, candidates.first))
      .toList();
  if (boundary <= 0 ||
      !firstLine.any(
        (w) =>
            w.box.right < boundary &&
            RegExp(r'[A-Za-zÄÖÅäöå]').hasMatch(w.text),
      ))
    return fail(LayoutIssue.ambiguousColumn);
  // An additional decimal column may be unit prices or another receipt. Do not
  // silently decide its meaning, even if one interpretation reconciles.
  if (amounts.any(
    (w) =>
        w.box.right < boundary &&
        candidates.any((p) => sameLine(p, w)) &&
        !headerLines.any((line) {
          final description = line
              .where((s) => s.box.right < boundary)
              .toList();
          final denomination = receiptDepositDenomination(
            description.map((s) => s.text).join(' '),
          );
          return denomination != null &&
              description.any(
                (s) => s.box.left <= w.box.left && s.box.right >= w.box.left,
              ) &&
              amountCandidates(description).length == 1 &&
              sameLine(line.first, w);
        }),
  ))
    return fail(LayoutIssue.ambiguousColumn);
  // Preserve unpriced lines before the first recognized price for review.
  final top =
      page.words
          .where(
            (word) => anchors.single.contains(word) || sameLine(word, anchor),
          )
          .map((word) => word.box.bottom)
          .reduce((first, second) => first > second ? first : second) +
      1;
  if (firstLine.any((w) => w.box.top <= top))
    return fail(LayoutIssue.ambiguousColumn);
  return LayoutProposal(top, boundary, []);
}
