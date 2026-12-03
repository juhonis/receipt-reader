import 'finance.dart';
import 'geometry.dart';
import 'parser.dart';
import 'receipt_syntax.dart';
import 'review.dart';

/// A transient, source-backed proposal. It changes no financial row or identity.
class DepositParentProposal {
  DepositParentProposal(
    this.depositIndex,
    this.productIndex,
    Iterable<OcrWord> evidence,
  ) : evidence = List.unmodifiable(evidence);
  final int depositIndex, productIndex;
  final List<OcrWord> evidence;
}

/// Prefill only the supported adjacent beverage/container pattern. Unknown
/// layouts, damaged quantity evidence, standalone deposits and refunds remain
/// manual. A posted multipack can support container count without supplying a
/// missing purchased quantity or changing the product's charged amount.
List<DepositParentProposal> proposeDepositParents(ReceiptDraft draft) {
  final context = draft.parseContext;
  if (context == null || draft.rowEvidence.length != draft.rows.length)
    return const [];
  final bands = ReceiptBands(context.page);
  final bandIndices = <OcrWord, int>{
    for (final (index, band) in bands.bands.indexed)
      for (final word in band) word: index,
  };
  final proposals = <DepositParentProposal>[];
  for (var index = 1; index < draft.rows.length; index++) {
    final product = draft.rows[index - 1], deposit = draft.rows[index];
    if (!_supportedPair(product, deposit)) continue;
    final productWords = draft.rowEvidence[index - 1];
    final depositWords = draft.rowEvidence[index];
    if (productWords.isEmpty ||
        depositWords.isEmpty ||
        [
          ...productWords,
          ...depositWords,
        ].any((w) => !bandIndices.containsKey(w))) {
      continue;
    }
    final lastProductBand = productWords
        .map((w) => bandIndices[w]!)
        .reduce((a, b) => a > b ? a : b);
    final firstDepositBand = depositWords
        .map((w) => bandIndices[w]!)
        .reduce((a, b) => a < b ? a : b);
    if (firstDepositBand != lastProductBand + 1) continue;
    final evidence = {...productWords, ...depositWords};
    if (bands.ambiguous.any((words) => words.any(evidence.contains)) ||
        draft.findings.any(
          (finding) =>
              {
                ParseIssue.ambiguousGeometry,
                ParseIssue.invalidAmount,
                ParseIssue.quantityMismatch,
                ParseIssue.wrappedNameNeedsReview,
                ParseIssue.unclassifiedRow,
                ParseIssue.quantityWithoutProduct,
              }.contains(finding.issue) &&
              finding.words.any(evidence.contains),
        )) {
      continue;
    }
    proposals.add(DepositParentProposal(index, index - 1, evidence));
  }
  return List.unmodifiable(proposals);
}

BigInt? _pieces(Quantity? quantity) {
  if (quantity == null ||
      quantity.unit != QuantityUnit.piece ||
      quantity.value <= BigInt.zero)
    return null;
  final factor = BigInt.from(10).pow(quantity.scale);
  return quantity.value % factor == BigInt.zero
      ? quantity.value ~/ factor
      : null;
}

Set<String> _containers(String name) {
  final matches = RegExp(r'(?:^|\s)(TLK|TÖLKKI|TOLKKI|PULLO)(?=\s|$)')
      .allMatches(name)
      .map((m) => m[1] == 'PULLO' ? 'bottle' : 'can')
      .toSet();
  return matches;
}

/// Field prerequisites for retaining an existing source-backed proposal after
/// editing. Callers must also retain its original adjacency/source evidence;
/// this check alone cannot establish a relationship.
bool canRetainDepositParent(ReviewRowInput product, ReviewRowInput deposit) {
  FinancialRow? row(ReviewRowInput input) {
    final cents = parseCents(input.amount);
    final state = input.quantityState;
    if (input.name.trim().isEmpty ||
        cents == null ||
        (state != QuantityReviewState.absent &&
            state != QuantityReviewState.matched)) {
      return null;
    }
    final quantity = state == QuantityReviewState.matched;
    return FinancialRow(
      name: input.name,
      cents: cents,
      kind: input.kind,
      quantity: quantity
          ? Quantity(parseFixed(input.quantity, 6)!, 6, input.unit)
          : null,
      rateMicros: quantity ? parseFixed(input.rate, 6) : null,
    );
  }

  final parent = row(product), child = row(deposit);
  return parent != null && child != null && _supportedPair(parent, child);
}

bool _supportedPair(FinancialRow product, FinancialRow deposit) {
  if (product.kind != LineKind.product ||
      deposit.kind != LineKind.deposit ||
      product.cents <= BigInt.zero ||
      deposit.cents <= BigInt.zero ||
      deposit.quantityMatches != true ||
      deposit.rateMicros! <= BigInt.zero) {
    return false;
  }
  final depositCount = _pieces(deposit.quantity);
  if (depositCount == null) return false;
  final productName = normalizedOcrAmountLiteral(product.name.toUpperCase());
  final depositName = normalizedOcrAmountLiteral(deposit.name.toUpperCase());
  if (!RegExp(r'^PANTTI(?:\s|$)').hasMatch(depositName) ||
      RegExp(r'PALAUTUS|ERILLINEN').hasMatch(depositName) ||
      !RegExp(
        r'JUOM|(?:^|[\s-])(?:COLA|DRINK|WATER|SODA|BEER|OLUT|SIIDERI|MEHU|LIMU|VESI|TONIC)(?:$|[\s-])',
      ).hasMatch(productName))
    return false;
  final containers = _containers(productName);
  if (containers.length != 1) return false;
  final depositContainers = _containers(depositName);
  if (depositContainers.any((container) => container != containers.single))
    return false;
  // An intact continuation supplies rate evidence independently of a damaged
  // duplicate denomination in the label. Never repair its letters into digits;
  // a readable contradictory denomination prevents automatic association.
  final denomination = RegExp(
    r'^PANTTI\s+([0-9]+[,.][0-9]{1,6})\s+(?:EUR|€)(?:\s|$)',
  ).firstMatch(depositName)?.group(1);
  if (denomination != null &&
      parseFixed(denomination, 6) != deposit.rateMicros) {
    return false;
  }
  final packs = RegExp(
    r'(?<![A-Z0-9])([1-9][0-9]*)\s*[X×]\s*[0-9]+(?:[,.][0-9]+)?\s*(?:ML|CL|L)(?![A-Z])',
  ).allMatches(productName).toList();
  if (packs.length > 1) return false;
  final containersPerUnit = packs.isEmpty
      ? BigInt.one
      : BigInt.parse(packs.single[1]!);
  BigInt purchasedUnits = BigInt.one;
  if (product.quantity != null) {
    final count = _pieces(product.quantity);
    if (count == null || product.quantityMatches != true) return false;
    purchasedUnits = count;
  } else if (product.rateMicros != null) {
    return false;
  }
  return purchasedUnits * containersPerUnit == depositCount;
}
