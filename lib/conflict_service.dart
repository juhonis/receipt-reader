import 'package:receipt_storage/receipt_storage.dart';

/// Optional app seam; all workspace implementations serialize these operations.
abstract interface class ConflictService {
  Future<ConflictStatus> conflictStatus();
  Future<ConflictOverview> conflicts();
  Future<SaveResult> resolveConflict(ReviewedConflictChoice choice);
}
