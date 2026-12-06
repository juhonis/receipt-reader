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
List<PromotionProposal> proposePromotions(ReceiptDraft draft) {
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
    if (discount == null || !discount.isNegative) continue;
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
    if (value + discount != draft.rows[target].cents) continue;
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
