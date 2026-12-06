import 'package:receipt_parser/receipt_parser.dart';

/// Explicit pending findings from an older parser. Keeps legacy approval and
/// invalidation tests independent of the current informational-cleanup policy.
ReceiptDraft legacyReviewDraft(ReceiptDraft draft) => ReceiptDraft(
  draft.rows,
  draft.printedTotal,
  {...draft.issues, ...draft.diagnostics.map((d) => d.issue)},
  draft.notes,
  draft.date,
  draft.wrappedNames,
  rowEvidence: draft.rowEvidence,
  findings: [...draft.findings, ...draft.diagnostics],
  evidenceCoverage: draft.evidenceCoverage,
  parseContext: draft.parseContext,
  branchCandidates: draft.branchCandidates,
);
