part of '../receipt_domain.dart';

enum ReceiptDuplicateReason { sameMinute, sameDayBranchTotal }

/// A warning candidate, never proof of identity or permission to delete. Printed
/// seconds may be missing/misread, so timestamp matching uses minute precision.
/// Without a time on either receipt, require branch and total as well as the day.
ReceiptDuplicateReason? receiptDuplicateReason(
  ReceiptSnapshot a,
  ReceiptSnapshot b,
) => a.id == b.id
    ? null
    : duplicateHeaderReason(
        date: a.date,
        branchId: a.branch.id,
        branchName: a.branch.name,
        totalCents: a.totalCents,
        saved: b,
      );

ReceiptDuplicateReason? duplicateHeaderReason({
  required StoredReceiptDate date,
  required DurableId? branchId,
  required String branchName,
  required BigInt? totalCents,
  required ReceiptSnapshot saved,
}) {
  if (date.year != saved.date.year ||
      date.month != saved.date.month ||
      date.day != saved.date.day)
    return null;
  if (date.hour != null && saved.date.hour != null) {
    return date.hour == saved.date.hour && date.minute == saved.date.minute
        ? ReceiptDuplicateReason.sameMinute
        : null;
  }
  final sameBranch =
      branchId == saved.branch.id ||
      (branchName.trim().isNotEmpty &&
          normalizeReceiptNameV1(branchName) ==
              normalizeReceiptNameV1(saved.branch.name));
  return sameBranch && totalCents == saved.totalCents
      ? ReceiptDuplicateReason.sameDayBranchTotal
      : null;
}
