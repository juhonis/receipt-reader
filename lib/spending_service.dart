import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_storage/receipt_storage.dart';

enum SpendingBreakdownMode { product, branch, category }

abstract interface class DashboardPreferences {
  Future<SpendingBreakdownMode?> readBreakdown();
  Future<void> saveBreakdown(SpendingBreakdownMode mode);
}

abstract interface class SpendingService {
  Future<SpendingSummary> spendingSummary({HistoryFilter? filter});
}

abstract interface class SpendingDashboardService {
  Future<SpendingDashboard> spendingDashboard(SpendingDashboardQuery query);
}
