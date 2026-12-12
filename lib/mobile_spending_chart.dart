import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart' show formatCents;

import 'dashboard_help.dart';
import 'l10n/generated/app_localizations.dart';
import 'receipt_format.dart';

class MobileSpendingChart extends StatefulWidget {
  const MobileSpendingChart({
    super.key,
    required this.data,
    required this.onPeriod,
  });
  final SpendingDashboard data;
  final ValueChanged<SpendingPeriod> onPeriod;

  @override
  State<MobileSpendingChart> createState() => _MobileSpendingChartState();
}

class _MobileSpendingChartState extends State<MobileSpendingChart> {
  int? _index;
  bool _cumulative = false;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final data = widget.data;
    final buckets = data.periods;
    final colors = Theme.of(context).colorScheme;
    final monthly = data.query.unit == SpendingPeriodUnit.month;
    final cumulative = monthly && _cumulative;
    final previous = data.shopping.previousMonth;
    final current = <BigInt?>[
      for (final bucket in buckets)
        bucket.totals.receiptCount == 0 ? null : bucket.totals.totalCents,
    ];
    final prior = <BigInt?>[
      if (cumulative && data.comparisonAvailable)
        for (
          var index = 0;
          index < data.query.comparisonPrevious!.dayCount;
          index++
        )
          previous[index],
    ];
    final count = math.max(current.length, prior.length);
    final selected =
        _index ?? current.lastIndexWhere((amount) => amount != null);
    final index = selected < 0 ? count - 1 : selected;
    final bucket = index < buckets.length ? buckets[index] : null;
    BigInt? amount(List<BigInt?> values) {
      if (index >= values.length) return null;
      final observed = values.take(index + 1).whereType<BigInt>();
      return cumulative && observed.isNotEmpty
          ? observed.reduce((sum, item) => sum + item)
          : values[index];
    }

    String money(BigInt? cents) =>
        cents == null ? '—' : '${formatCents(cents)} €';
    final selectedAmount = amount(current), previousAmount = amount(prior);

    String label(int position) {
      if (monthly) return '${position + 1}.';
      final day = purchaseCalendarDate(buckets[position].period.firstDay);
      return data.query.chartScale == SpendingChartScale.month
          ? '${day.month}.'
          : '${day.day}.${day.month}.';
    }

    String range(SpendingPeriod period) {
      final first = receiptDateText(purchaseCalendarDate(period.firstDay));
      return period.dayCount == 1
          ? first
          : '$first–${receiptDateText(purchaseCalendarDate(period.lastDay))}';
    }

    final target = bucket == null
        ? null
        : cumulative
        ? SpendingPeriod(data.query.selected.firstDay, bucket.period.lastDay)
        : bucket.period;
    final priorTarget = index < prior.length
        ? SpendingPeriod(
            data.query.comparisonPrevious!.firstDay,
            data.query.comparisonPrevious!.firstDay + index,
          )
        : null;
    final value = target == null
        ? '—'
        : '${range(target)} · ${money(selectedAmount)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          children: [
            if (monthly) ...[
              ChoiceChip(
                label: Text(strings.dashboardDaily),
                selected: !cumulative,
                onSelected: (_) => setState(() {
                  _cumulative = false;
                  _index = null;
                }),
              ),
              ChoiceChip(
                key: const Key('dashboard-cumulative'),
                label: Text(strings.dashboardCumulative),
                selected: cumulative,
                onSelected: (_) => setState(() {
                  _cumulative = true;
                  _index = null;
                }),
              ),
            ] else
              Text(
                strings.dashboardTrend,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            DashboardInfoButton(
              title: strings.dashboardTrend,
              paragraphs: [
                if (cumulative)
                  strings.dashboardCumulativeHelp
                else
                  strings.dashboardInspect,
              ],
            ),
          ],
        ),
        Semantics(
          label: strings.dashboardTrend,
          value: value,
          increasedValue: index < count - 1 ? label(index + 1) : null,
          decreasedValue: index > 0 ? label(index - 1) : null,
          onIncrease: index < count - 1
              ? () => setState(() => _index = index + 1)
              : null,
          onDecrease: index > 0
              ? () => setState(() => _index = index - 1)
              : null,
          child: LayoutBuilder(
            builder: (context, constraints) {
              void select(Offset point) => setState(
                () => _index = (point.dx * count / constraints.maxWidth)
                    .floor()
                    .clamp(0, count - 1),
              );
              return GestureDetector(
                key: const Key('dashboard-plot'),
                behavior: HitTestBehavior.opaque,
                onTapUp: (details) => select(details.localPosition),
                onHorizontalDragUpdate: (details) =>
                    select(details.localPosition),
                child: CustomPaint(
                  size: Size(constraints.maxWidth, 106),
                  painter: _Timeline(current, prior, cumulative, index, colors),
                ),
              );
            },
          ),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            for (final position in <int>{
              0,
              if (count > 4) count ~/ 2,
              count - 1,
            })
              Text(
                label(position),
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
        TextButton(
          key: const Key('dashboard-selected-period'),
          onPressed: target == null || selectedAmount == null
              ? null
              : () => widget.onPeriod(target),
          child: Text(value),
        ),
        if (prior.isNotEmpty)
          TextButton(
            onPressed: priorTarget == null || previousAmount == null
                ? null
                : () => widget.onPeriod(priorTarget),
            child: Text(
              '${strings.dashboardPreviousShort}: ${priorTarget == null ? '—' : '${range(priorTarget)} · ${money(previousAmount)}'}',
              style: TextStyle(color: colors.secondary),
            ),
          ),
      ],
    );
  }
}

class _Timeline extends CustomPainter {
  _Timeline(
    this.current,
    this.previous,
    this.cumulative,
    this.selected,
    this.colors,
  );
  final List<BigInt?> current, previous;
  final bool cumulative;
  final int selected;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / math.max(current.length, previous.length);
    var low = BigInt.zero, high = BigInt.zero;
    List<BigInt?> series(List<BigInt?> values) {
      BigInt? running;
      return values.map((value) {
        if (value != null) running = (running ?? BigInt.zero) + value;
        final amount = cumulative ? running : value;
        if (amount != null && amount < low) low = amount;
        if (amount != null && amount > high) high = amount;
        return amount;
      }).toList();
    }

    final active = series(current), prior = series(previous);
    double height(BigInt value) => low == high
        ? size.height / 2
        : 5 +
              (size.height - 10) *
                  (((high - value) * BigInt.from(10000)) ~/ (high - low))
                      .toInt() /
                  10000;
    final zero = height(BigInt.zero);
    final paint = Paint()..color = colors.surfaceContainerHighest;
    canvas.drawRect(
      Rect.fromLTWH(selected * step, 0, step, size.height),
      paint,
    );
    canvas.drawLine(
      Offset(0, zero),
      Offset(size.width, zero),
      paint..color = colors.outline,
    );
    void draw(List<BigInt?> amounts, bool comparison) {
      Offset? last;
      for (var position = 0; position < amounts.length; position++) {
        final value = amounts[position];
        if (value == null) continue;
        final point = Offset(step * (position + .5), height(value));
        paint.color = comparison
            ? colors.secondary
            : value.isNegative
            ? colors.error
            : colors.primary;
        if (!cumulative) {
          if (value == BigInt.zero) {
            canvas.drawCircle(point, 3, paint);
          } else {
            canvas.drawLine(
              Offset(point.dx, zero),
              point,
              paint..strokeWidth = math.min(step * .68, 24),
            );
          }
        } else {
          paint.strokeWidth = 2;
          if (last != null) {
            final corner = Offset(point.dx, last.dy);
            if (comparison) {
              for (var start = last.dx; start < corner.dx; start += 6) {
                canvas.drawLine(
                  Offset(start, last.dy),
                  Offset(math.min(start + 3, corner.dx), last.dy),
                  paint,
                );
              }
            } else {
              canvas.drawLine(last, corner, paint);
            }
            canvas.drawLine(corner, point, paint);
          }
          if ((comparison ? previous : current)[position] != null) {
            canvas.drawCircle(point, comparison ? 4 : 2.5, paint);
          }
          last = point;
        }
      }
    }

    draw(prior, true);
    draw(active, false);
  }

  @override
  bool shouldRepaint(_Timeline oldDelegate) => true;
}
