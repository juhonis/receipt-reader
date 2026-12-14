import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';

import 'dashboard_help.dart';
import 'l10n/generated/app_localizations.dart';
import 'wide_layout.dart';
import 'receipt_format.dart';
import 'product_spending_trend_view.dart';

String _unit(QuantityUnit unit) => switch (unit) {
  QuantityUnit.piece => 'kpl',
  QuantityUnit.kg => 'kg',
  QuantityUnit.litre => 'l',
  QuantityUnit.unknown => '?',
};
String _day(int day) => receiptDateText(purchaseCalendarDate(day));

class PurchaseSummaryView extends StatelessWidget {
  const PurchaseSummaryView({super.key, required this.summary, this.onRange});
  final PurchaseSummary summary;
  final ValueChanged<PurchaseDateRange>? onRange;
  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    final wide = useWideLayout(context);
    final details = <Widget>[
      Text(s.purchaseRangeScope),
      if (!wide && summary.firstDay != null)
        Text('${_day(summary.firstDay!)} – ${_day(summary.lastDay!)}'),
      if (!wide) Text('${s.purchaseTotalRows}: ${summary.totalRows}'),
      Text('${s.purchaseComparableRows}: ${summary.comparableRows}'),
      Text('${s.purchaseReturnRows}: ${summary.returnRows}'),
      Text('${s.purchaseMissingRows}: ${summary.missingQuantityRows}'),
      Text('${s.purchaseNegativeRows}: ${summary.negativeEffectiveRows}'),
      Text('${s.purchaseDiscountRows}: ${summary.receiptDiscountRows}'),
      Text('${s.purchaseAdjustmentRows}: ${summary.adjustmentRows}'),
      Text('${s.purchaseRawTotal}: ${formatCents(summary.rawCents)} €'),
      Text(
        '${s.purchaseEffectiveTotal}: ${formatCents(summary.effectiveCents)} €',
      ),
    ];
    final overview = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          s.purchaseSummaryTitle,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (wide) ...[
          const SizedBox(height: 12),
          Text(
            '${formatCents(summary.effectiveCents)} €',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          Text(s.purchaseNetCaption),
          if (summary.firstDay != null)
            Text('${_day(summary.firstDay!)} – ${_day(summary.lastDay!)}'),
          Text('${s.purchaseTotalRows}: ${summary.totalRows}'),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(s.dashboardMoreDetails),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [Text(s.purchasePolicy), ...details],
          ),
        ] else
          ...details,
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wide && summary.totalRows > 0)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: overview,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: ProductSpendingTrendView(
                      summary: summary,
                      onRange: onRange,
                    ),
                  ),
                ),
              ),
            ],
          )
        else
          overview,
        if (summary.receiptDiscountRows > 0) Text(s.purchaseReceiptDiscount),
        if (summary.adjustmentRows > 0) Text(s.purchaseAdjustment),
        if (summary.totalRows > 0 && summary.comparableRows == 0)
          Text(s.purchaseNoComparable),
        if (!wide && summary.totalRows > 0)
          ProductSpendingTrendView(summary: summary, onRange: onRange),
        if (!wide && summary.groups.isNotEmpty) Text(s.purchasePiecePolicy),
        for (final group in summary.groups) _group(context, group),
      ],
    );
  }

  Widget _group(BuildContext context, PurchasePriceGroup group) {
    final s = AppLocalizations.of(context)!;
    final unit = _unit(group.unit);
    final wide = useWideLayout(context);
    final title = Text(
      '${s.purchaseUnitPrice} (€/$unit)',
      style: Theme.of(context).textTheme.titleMedium,
    );
    final figures = <Widget>[
      if (group.productRevision case final revision?)
        Text(
          '${s.purchaseVersion}: ${revision.origin.value} / ${revision.sequence}',
        ),
      Text('${s.purchaseChartCount}: ${group.count}'),
      Text(
        '${s.purchaseRange}: ${group.minimum.euros}–${group.maximum.euros} €/$unit',
      ),
      Text(
        '${s.purchaseWeightedAverage}: ${group.weightedMean.euros} €/$unit',
        key: ValueKey(
          'purchase-weighted-$unit-${group.productRevision?.origin.value}-${group.productRevision?.sequence}',
        ),
      ),
      Text(
        '${s.purchaseFirstDay}: ${_day(group.firstPurchaseDay.day)}: ${group.firstPurchaseDay.weightedMean.euros} €/$unit (n=${group.firstPurchaseDay.count})',
      ),
      Text(
        '${s.purchaseLastDay}: ${_day(group.lastPurchaseDay.day)}: ${group.lastPurchaseDay.weightedMean.euros} €/$unit (n=${group.lastPurchaseDay.count})',
      ),
    ];
    Widget metric(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        Text(value, style: Theme.of(context).textTheme.titleLarge),
      ],
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (wide) ...[
              Row(
                children: [
                  Expanded(child: title),
                  if (group.productRevision case final revision?)
                    Text('${s.purchaseVersion}: ${revision.sequence}'),
                  DashboardInfoButton(
                    title: s.purchaseUnitPrice,
                    paragraphs: [
                      if (group.productRevision != null) s.purchasePiecePolicy,
                      s.purchaseDayPolicy,
                      s.purchaseBucketPolicy,
                      s.purchaseAveragePolicy,
                    ],
                  ),
                ],
              ),
              Wrap(
                spacing: 48,
                runSpacing: 8,
                children: [
                  metric(
                    s.purchaseMeanLabel,
                    '${group.weightedMean.euros} €/$unit',
                  ),
                  metric(
                    s.purchaseRangeLabel,
                    '${group.minimum.euros}–${group.maximum.euros} €/$unit',
                  ),
                  if (group.changeTenthsPercent case final change?)
                    metric(
                      s.purchaseChangeLabel,
                      purchaseChangePercent(change),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text('${s.purchasePriceLegend} · n=${group.count}'),
            ] else ...[
              title,
              ...figures,
            ],
            if (group.firstPurchaseDay.day == group.lastPurchaseDay.day)
              Text(s.purchaseDayComparisonMissing)
            else if (group.changeTenthsPercent == null)
              Text(s.purchaseZeroBaseline)
            else if (!wide)
              Text(
                '${s.purchaseDayChange}: ${purchaseChangePercent(group.changeTenthsPercent!)}',
                key: ValueKey(
                  'purchase-change-$unit-${group.productRevision?.origin.value}-${group.productRevision?.sequence}',
                ),
              ),
            if (!wide) Text(s.purchaseDayPolicy),
            if (group.receiptDiscountRows > 0) Text(s.purchaseReceiptDiscount),
            if (group.adjustmentRows > 0) Text(s.purchaseAdjustment),
            if (group.count == 1) Text(s.purchaseChartSingle),
            if (!wide) Text(s.purchaseBucketPolicy),
            if (!wide) Text(s.purchaseAveragePolicy),
            ExcludeSemantics(
              child: SizedBox(
                height: 120,
                width: double.infinity,
                child: CustomPaint(
                  painter: _RangePainter(
                    group,
                    summary.firstDay!,
                    summary.lastDay!,
                    Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
            Text('${_day(summary.firstDay!)} → ${_day(summary.lastDay!)}'),
            ExpansionTile(
              key: ValueKey(
                'purchase-buckets-$unit-${group.productRevision?.origin.value}-${group.productRevision?.sequence}',
              ),
              title: Text(s.purchaseBucketDetails),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (wide) ...figures,
                for (final bucket in group.buckets)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_day(bucket.firstDay)}–${_day(bucket.lastDay)}: ${bucket.minimum.euros}–${bucket.maximum.euros} €/$unit (n=${bucket.count})',
                        ),
                        Text(
                          '${s.purchaseWeightedAverage}: ${bucket.weightedMean.euros} €/$unit',
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Vertical min/max bars with exact quantity-weighted mean markers.
/// Gaps remain empty and points are never interpolated.
class _RangePainter extends CustomPainter {
  _RangePainter(this.group, this.firstDay, this.lastDay, this.color);
  final PurchasePriceGroup group;
  final int firstDay, lastDay;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3;
    final span = lastDay - firstDay + 1;
    double y(UnitPrice price) =>
        6 +
        (size.height - 12) *
            (1 - price.positionBetween(group.minimum, group.maximum));
    for (final bucket in group.buckets) {
      final x =
          6 +
          (size.width - 12) *
              ((bucket.firstDay + bucket.lastDay) / 2 - firstDay + 0.5) /
              span;
      final low = y(bucket.minimum), high = y(bucket.maximum);
      canvas.drawLine(Offset(x, low), Offset(x, high), paint);
      canvas.drawLine(Offset(x - 4, low), Offset(x + 4, low), paint);
      canvas.drawLine(Offset(x - 4, high), Offset(x + 4, high), paint);
      canvas.drawCircle(Offset(x, y(bucket.weightedMean)), 5, paint);
    }
  }

  @override
  bool shouldRepaint(_RangePainter old) =>
      old.group != group ||
      old.firstDay != firstDay ||
      old.lastDay != lastDay ||
      old.color != color;
}

/// Already rounded in the domain; keep arbitrary-sized values out of doubles.
String purchaseChangePercent(BigInt tenths) {
  final value = tenths.abs().toString().padLeft(2, '0');
  return '${tenths.isNegative
      ? '-'
      : tenths > BigInt.zero
      ? '+'
      : ''}${value.substring(0, value.length - 1)},${value.substring(value.length - 1)} %';
}
