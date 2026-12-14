import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart' show formatCents;

import 'category_labels.dart';
import 'l10n/generated/app_localizations.dart';
import 'receipt_format.dart';

String _money(BigInt value) => '${formatCents(value)} €';

class SpendingChanges extends StatelessWidget {
  const SpendingChanges({
    super.key,
    required this.data,
    required this.onPeriod,
  });
  final SpendingDashboard data;
  final ValueChanged<SpendingPeriod> onPeriod;

  @override
  Widget build(BuildContext context) {
    if (!data.comparisonAvailable) return const SizedBox.shrink();
    final strings = AppLocalizations.of(context)!;
    final current = data.comparisonCurrent, previous = data.comparisonPrevious;
    final category = data.categoryChanges
        .where(
          (change) =>
              change.category.kind == CategorySpendingKind.product &&
              change.changeCents != BigInt.zero,
        )
        .firstOrNull;
    final average =
        averageReceiptCents(current)! - averageReceiptCents(previous)!;
    String delta(BigInt value) =>
        '${value.isNegative ? '' : '+'}${_money(value)}';
    final observations = [
      if (category != null)
        '${categoryLabel(strings, category.category)}: ${delta(category.changeCents)}',
      if (previous.receiptCount != current.receiptCount)
        '${strings.spendingCount}: ${previous.receiptCount} → ${current.receiptCount}',
      if (average != BigInt.zero)
        '${strings.dashboardAverage}: ${delta(average)}',
    ];
    if (observations.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      key: const Key('dashboard-insights'),
      tilePadding: const EdgeInsets.symmetric(horizontal: 8),
      title: Text(strings.dashboardInsights),
      subtitle: Text(observations.take(2).join('\n')),
      children: [
        if (observations.length > 2) Text(observations.last),
        for (final (label, period, totals) in [
          (
            strings.dashboardComparisonCurrent,
            data.query.comparisonCurrent!,
            current,
          ),
          (
            strings.dashboardComparisonPrevious,
            data.query.comparisonPrevious!,
            previous,
          ),
        ])
          ListTile(
            title: Text(label),
            subtitle: Text(
              '${receiptDateText(purchaseCalendarDate(period.firstDay))}–${receiptDateText(purchaseCalendarDate(period.lastDay))}\n${_money(totals.totalCents)} · ${strings.spendingCount}: ${totals.receiptCount}',
            ),
            onTap: () => onPeriod(period),
            trailing: const Icon(Icons.chevron_right),
          ),
      ],
    );
  }
}

class ShoppingHighlights extends StatelessWidget {
  const ShoppingHighlights({super.key, required this.data});
  final SpendingDashboard data;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final stats = data.shopping;
    if (stats.days == 0) return const SizedBox.shrink();
    Widget metric(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label),
          Text(value, style: Theme.of(context).textTheme.titleLarge),
        ],
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                metric(strings.dashboardShoppingDays, '${stats.days}'),
                if (stats.largest case final largest?)
                  metric(strings.dashboardLargest, _money(largest)),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (stats.median case final median?)
                  metric(strings.dashboardMedian, _money(median)),
                metric(
                  strings.dashboardDiscountTotal,
                  _money(stats.itemDiscounts + stats.receiptDiscounts),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ShoppingDetails extends StatelessWidget {
  const ShoppingDetails({
    super.key,
    required this.data,
    required this.onDay,
    required this.onBranch,
  });
  final SpendingDashboard data;
  final ValueChanged<SpendingPeriod> onDay;
  final ValueChanged<ReceiptBranch> onBranch;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final stats = data.shopping;
    if (stats.days == 0) return const SizedBox.shrink();
    final branch = data.branches.reduce(
      (first, other) => first.totals.receiptCount >= other.totals.receiptCount
          ? first
          : other,
    );
    final peak = stats.weekdays.entries.reduce(
      (first, other) =>
          first.value > other.value ||
              (first.value == other.value && first.key < other.key)
          ? first
          : other,
    );
    final largestDay = stats.largestDay!;
    Widget detail(String label, String value, {VoidCallback? open}) => ListTile(
      title: Text(label),
      subtitle: Text(value),
      onTap: open,
      trailing: open == null ? null : const Icon(Icons.chevron_right),
    );
    return Column(
      children: [
        ExpansionTile(
          key: const Key('shopping-details'),
          title: Text(strings.dashboardShopping),
          children: [
            detail(strings.dashboardShoppingDays, '${stats.days}'),
            detail(
              strings.dashboardDailyAverage,
              _money(
                roundSpendingRatio(
                  data.selected.totalCents,
                  BigInt.from(stats.days),
                ),
              ),
            ),
            if (stats.days > 1)
              detail(
                strings.dashboardDayGap,
                NumberFormat(
                  '0.0',
                  'fi',
                ).format(stats.daySpan / (stats.days - 1)),
              ),
            if (stats.median case final median?)
              detail(strings.dashboardMedian, _money(median)),
            detail(
              strings.dashboardLargest,
              '${_money(stats.largest!)} · ${receiptDateText(purchaseCalendarDate(largestDay))}',
              open: () => onDay(SpendingPeriod(largestDay, largestDay)),
            ),
            detail(
              strings.dashboardMostReceipts,
              '${branch.branch.name} · ${branch.totals.receiptCount}',
              open: () => onBranch(branch.branch),
            ),
            if (stats.weekdays.length > 1)
              detail(
                strings.dashboardHighestWeekday,
                '${DateFormat.EEEE('fi').format(DateTime.utc(2024, 1, peak.key))} · ${_money(peak.value)}',
              ),
          ],
        ),
        ExpansionTile(
          key: const Key('shopping-components'),
          title: Text(strings.dashboardComponents),
          children: [
            Text(strings.dashboardComponentNotice),
            detail(strings.dashboardItemDiscounts, _money(stats.itemDiscounts)),
            detail(
              strings.categoryReceiptDiscounts,
              _money(stats.receiptDiscounts),
            ),
            detail(
              strings.dashboardDiscountTotal,
              _money(stats.itemDiscounts + stats.receiptDiscounts),
            ),
            detail(strings.dashboardDepositsPaid, _money(stats.deposits)),
            detail(
              strings.dashboardDepositsReturned,
              _money(stats.depositReturns),
            ),
            detail(
              strings.dashboardDepositsNet,
              _money(stats.deposits + stats.depositReturns),
            ),
            detail(strings.dashboardProductReturns, _money(stats.returns)),
          ],
        ),
      ],
    );
  }
}
