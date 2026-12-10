import 'amount_geometry.dart';
import 'finance.dart';
import 'geometry.dart';
import 'parser.dart';
import 'receipt_syntax.dart';

class PromotionProposal {
  const PromotionProposal(
    this.normal,
    this.reduction,
    this.productIndex,
    this.normalCents,
    this.reductionCents,
    this.netCents,
  );
  final ParseFinding normal, reduction;
  final int productIndex;
  final BigInt normalCents, reductionCents, netCents;
}

/// A complete adjacent explanation of one preceding product's posted net price.
/// No receipt sum, missing digit or inferred financial contribution is used.
/// [includeUnsigned] is for explicit review grouping only; the observed campaign
/// literal stays positive and cannot qualify for automatic cleanup.
List<PromotionProposal> proposePromotions(
  ReceiptDraft draft, {
  bool includeUnsigned = false,
}) {
  final context = draft.parseContext;
  if (context == null) return const [];
  if (draft.findings
          .where((f) => f.discountKind == DiscountFindingKind.explanatoryPrice)
          .length <
      2)
    return const [];
  final bands = ReceiptBands(context.page).bands;
  bool same(List<OcrWord> a, List<OcrWord> b) =>
      a.length == b.length && a.every(b.contains);
  BigInt? amount(ParseFinding f, bool normal) {
    final words = f.words.toList()
      ..sort((a, b) => a.box.left.compareTo(b.box.left));
    final text = words.map((w) => w.text).join(' ').toUpperCase();
    final pattern = normal
        ? r'^(?:NORM\.?|NORMAALIHINTA)\s+(.+)$'
        : r'^KAMPANJA\s+(.+)$';
    final match = RegExp(pattern).firstMatch(text);
    if (match == null) return null;
    final prices = words
        .where((w) => w.box.left >= context.priceColumnLeft)
        .toList();
    if (prices.isNotEmpty && joinAmountWords(prices) == null) return null;
    return parseCents(normalizedOcrAmountLiteral(match[1]!));
  }

  final result = <PromotionProposal>[];
  for (final normal in draft.findings.where(
    (f) => f.discountKind == DiscountFindingKind.explanatoryPrice,
  )) {
    final value = amount(normal, true);
    if (value == null || value <= BigInt.zero) continue;
    final at = bands.indexWhere((b) => same(b, normal.words));
    if (at < 1 || at + 1 >= bands.length) continue;
    final reductions = draft.findings
        .where(
          (f) =>
              f.discountKind == DiscountFindingKind.explanatoryPrice &&
              same(bands[at + 1], f.words),
        )
        .toList();
    if (reductions.length != 1) continue;
    final reduction = reductions.single;
    final discount = amount(reduction, false);
    if (discount == null ||
        discount == BigInt.zero ||
        (!discount.isNegative && !includeUnsigned))
      continue;
    final targets = <int>[
      for (var i = 0; i < draft.rows.length; i++)
        if (draft.rows[i].kind == LineKind.product &&
            draft.rows[i].quantityMatches != false &&
            draft.rows[i].cents > BigInt.zero &&
            i < draft.rowEvidence.length &&
            bands[at - 1].every(draft.rowEvidence[i].contains))
          i,
    ];
    if (targets.length != 1) continue;
    final target = targets.single;
    if (value - discount.abs() != draft.rows[target].cents) continue;
    result.add(
      PromotionProposal(
        normal,
        reduction,
        target,
        value,
        discount,
        draft.rows[target].cents,
      ),
    );
  }
  return List.unmodifiable(result);
}

/// Complete, tightly adjacent printed explanations can be accounted for without
/// a user decision. A missing sign, intervening source or uncertain geometry is
/// still a review finding. No posted amount or quantity is changed.
Set<ParseFinding> automaticPromotionFindings(ReceiptDraft draft) {
  final page = draft.parseContext?.page;
  if (page == null) return const {};
  final result = <ParseFinding>{};
  for (final p in proposePromotions(draft)) {
    final product = draft.rowEvidence[p.productIndex];
    final evidence = {...product, ...p.normal.words, ...p.reduction.words};
    if (evidence.any((w) => w.clippedToImage) ||
        draft.findings.any(
          (f) =>
              !identical(f, p.normal) &&
              !identical(f, p.reduction) &&
              f.words.any(evidence.contains),
        ))
      continue;
    bool adjacent(List<OcrWord> before, List<OcrWord> after) {
      final height = [
        ...before,
        ...after,
      ].map((w) => w.box.height).reduce((a, b) => a < b ? a : b);
      final previous = before
          .map(page.baselineY)
          .reduce((a, b) => a > b ? a : b);
      final next = after.map(page.baselineY).reduce((a, b) => a < b ? a : b);
      return next > previous && next - previous <= height * 2;
    }

    if (adjacent(product, p.normal.words) &&
        adjacent(p.normal.words, p.reduction.words)) {
      result.addAll([p.normal, p.reduction]);
    }
  }
  return Set.unmodifiable(result);
}
