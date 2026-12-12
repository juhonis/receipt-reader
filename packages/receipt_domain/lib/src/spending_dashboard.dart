part of '../receipt_domain.dart';

enum SpendingPeriodUnit { week, month, year, custom }

enum SpendingChartScale { day, month, interval }

/// Inclusive civil-day interval, not a duration measured in a device timezone.
final class SpendingPeriod {
  const SpendingPeriod(this.firstDay, this.lastDay, {this.inProgress = false});
  final int firstDay, lastDay;
  final bool inProgress;
  int get dayCount => lastDay - firstDay + 1;
  bool contains(int day) => day >= firstDay && day <= lastDay;
}

/// Chart buckets partition the selected range, never the comparison range.
/// Future days are excluded. Comparisons use verified receipts in the same read.
final class SpendingDashboardQuery {
  SpendingDashboardQuery({
    required this.unit,
    required this.anchor,
    required this.today,
    this.branchId,
    this.customFrom,
    this.customThrough,
  }) {
    _require(
      anchor.hour == null && today.hour == null,
      'dashboard',
      'dayRequired',
    );
    final day = purchaseCalendarDay(anchor), now = purchaseCalendarDay(today);
    _require(day <= now, 'dashboard', 'futurePeriod');
    final date = DateTime.utc(anchor.year, anchor.month, anchor.day);
    int ordinal(DateTime value) => value.difference(DateTime.utc(1970)).inDays;
    if (unit == SpendingPeriodUnit.custom) {
      _require(
        customFrom != null &&
            customThrough != null &&
            customFrom!.hour == null &&
            customThrough!.hour == null,
        'dashboard',
        'customDaysRequired',
      );
      final first = purchaseCalendarDay(customFrom!),
          last = purchaseCalendarDay(customThrough!);
      _require(first <= last && last <= now, 'dashboard', 'customRange');
      selected = SpendingPeriod(first, last);
      final preceding = first - selected.dayCount;
      // Never compare a complete range with a silently clipped predecessor.
      comparisonCurrent = preceding < 0 ? null : selected;
      comparisonPrevious = preceding < 0
          ? null
          : SpendingPeriod(preceding, first - 1);
    } else {
      DateTime start(int offset) => unit == SpendingPeriodUnit.week
          ? date.subtract(Duration(days: date.weekday - 1 + offset * 7))
          : unit == SpendingPeriodUnit.year
          ? DateTime.utc(date.year - offset)
          : DateTime.utc(date.year, date.month - offset);
      SpendingPeriod period(int offset) {
        final first = start(offset);
        final end = unit == SpendingPeriodUnit.week
            ? first.add(const Duration(days: 6))
            : unit == SpendingPeriodUnit.year
            ? DateTime.utc(first.year + 1, 1, 0)
            : DateTime.utc(first.year, first.month + 1, 0);
        return SpendingPeriod(
          max(0, ordinal(first)),
          min(now, ordinal(end)),
          inProgress: ordinal(first) <= now && now <= ordinal(end),
        );
      }

      selected = period(0);
      final previous = period(1);
      if (previous.lastDay >= 0) {
        // Partial periods compare equally many calendar days. If last month was
        // shorter, both comparison windows are shortened and explicitly labelled.
        final days = min(selected.dayCount, previous.dayCount);
        comparisonCurrent = selected.inProgress
            ? SpendingPeriod(selected.firstDay, selected.firstDay + days - 1)
            : selected;
        comparisonPrevious = selected.inProgress
            ? SpendingPeriod(previous.firstDay, previous.firstDay + days - 1)
            : previous;
      } else {
        comparisonCurrent = null;
        comparisonPrevious = null;
      }
    }
    final buckets = <SpendingPeriod>[];
    if (unit == SpendingPeriodUnit.year) {
      chartScale = SpendingChartScale.month;
      for (var month = 1; month <= 12; month++) {
        final first = ordinal(DateTime.utc(anchor.year, month));
        if (first > selected.lastDay) break;
        final last = min(
          selected.lastDay,
          ordinal(DateTime.utc(anchor.year, month + 1, 0)),
        );
        buckets.add(
          SpendingPeriod(
            first,
            last,
            inProgress: selected.inProgress && last == selected.lastDay,
          ),
        );
      }
    } else {
      final count = min(
        selected.dayCount,
        unit == SpendingPeriodUnit.custom ? 24 : 31,
      );
      chartScale = count == selected.dayCount
          ? SpendingChartScale.day
          : SpendingChartScale.interval;
      for (var i = 0; i < count; i++) {
        buckets.add(
          SpendingPeriod(
            selected.firstDay + selected.dayCount * i ~/ count,
            selected.firstDay + selected.dayCount * (i + 1) ~/ count - 1,
            inProgress: selected.inProgress && i == count - 1,
          ),
        );
      }
    }
    periods = List.unmodifiable(buckets);
  }
  final SpendingPeriodUnit unit;
  final StoredReceiptDate anchor, today;
  final DurableId? branchId;
  final StoredReceiptDate? customFrom, customThrough;
  late final SpendingChartScale chartScale;
  late final List<SpendingPeriod> periods;
  late final SpendingPeriod selected;
  late final SpendingPeriod? comparisonCurrent, comparisonPrevious;
  int get scanFirstDay => comparisonPrevious?.firstDay ?? selected.firstDay;
}

final class PeriodSpending {
  const PeriodSpending(this.period, this.totals);
  final SpendingPeriod period;
  final SpendingTotals totals;
}

final class SpendingDashboard {
  SpendingDashboard(
    this.query,
    Iterable<PeriodSpending> periods,
    this.comparisonCurrent,
    this.comparisonPrevious,
    this.selected,
    Iterable<BranchSpending> branches,
    this.categories,
    this.products,
    this.categoryCurrent,
    this.categoryPrevious,
    this.shopping,
  ) : periods = List.unmodifiable(periods),
      branches = List.unmodifiable(branches);
  final SpendingDashboardQuery query;
  final List<PeriodSpending> periods;
  final SpendingTotals comparisonCurrent, comparisonPrevious;
  final SpendingTotals selected;
  final CategorySpendingSummary categories;
  final ProductSpendingSummary products;
  final CategorySpendingSummary categoryCurrent, categoryPrevious;
  final ShoppingSummary shopping;
  bool get comparisonAvailable =>
      query.comparisonPrevious != null &&
      comparisonCurrent.receiptCount > 0 &&
      comparisonPrevious.receiptCount > 0;

  /// Exact union of two bounded folds (at most 128 groups). Missing categories
  /// mean zero only when both comparison periods contain observed receipts.
  late final List<CategorySpendingChange> categoryChanges = _categoryChanges();
  List<CategorySpendingChange> _categoryChanges() {
    final current = {for (final g in categoryCurrent.groups) g.category: g};
    final previous = {for (final g in categoryPrevious.groups) g.category: g};
    final changes = [
      for (final key in {...current.keys, ...previous.keys})
        CategorySpendingChange(
          current[key] ?? CategorySpending(key, BigInt.zero, 0, 0),
          previous[key] ?? CategorySpending(key, BigInt.zero, 0, 0),
          comparisonAvailable,
        ),
    ];
    changes.sort((a, b) {
      final delta = b.changeCents.abs().compareTo(a.changeCents.abs());
      if (delta != 0) return delta;
      final kind = a.category.kind.index.compareTo(b.category.kind.index);
      return kind != 0
          ? kind
          : (a.category.name ?? '').compareTo(b.category.name ?? '');
    });
    return List.unmodifiable(changes);
  }

  /// Selected range only, sorted by descending signed net, then label and ID.
  final List<BranchSpending> branches;
  BigInt get positiveBranchNet => branches.fold(
    BigInt.zero,
    (sum, b) =>
        b.totals.totalCents > BigInt.zero ? sum + b.totals.totalCents : sum,
  );
  BigInt get negativeBranchNet => branches.fold(
    BigInt.zero,
    (sum, b) =>
        b.totals.totalCents < BigInt.zero ? sum + b.totals.totalCents : sum,
  );
  BigInt get changeCents =>
      comparisonCurrent.totalCents - comparisonPrevious.totalCents;

  /// Signed percentage, in tenths of a percent. Zero/negative baselines and
  /// missing observations do not have a useful conventional percentage change.
  BigInt? get changeTenthsPercent =>
      query.comparisonPrevious == null ||
          comparisonCurrent.receiptCount == 0 ||
          comparisonPrevious.receiptCount == 0 ||
          comparisonPrevious.totalCents <= BigInt.zero
      ? null
      : roundSpendingRatio(
          changeCents * BigInt.from(1000),
          comparisonPrevious.totalCents,
        );
}

final class CategorySpendingChange {
  const CategorySpendingChange(this.current, this.previous, this.observed);
  final CategorySpending current, previous;
  final bool observed;
  ReceiptCategory get category => current.category;
  BigInt get changeCents => current.totalCents - previous.totalCents;
  BigInt? get changeTenthsPercent =>
      !observed || previous.totalCents <= BigInt.zero
      ? null
      : roundSpendingRatio(
          changeCents * BigInt.from(1000),
          previous.totalCents,
        );
}

/// Display rounding only: nearest integer, halfway away from zero.
BigInt roundSpendingRatio(BigInt numerator, BigInt denominator) {
  if (denominator <= BigInt.zero) throw ArgumentError.value(denominator);
  final rounded =
      (numerator.abs() * BigInt.two + denominator) ~/
      (denominator * BigInt.two);
  return numerator.isNegative ? -rounded : rounded;
}

BigInt? averageReceiptCents(SpendingTotals totals) => totals.receiptCount == 0
    ? null
    : roundSpendingRatio(totals.totalCents, BigInt.from(totals.receiptCount));

/// Complete receipts counted exactly once per calendar bucket. Constant-sized
/// folds; no receipt list, persisted aggregates, or linked-product prerequisite.
final class SpendingDashboardBuilder {
  SpendingDashboardBuilder(this.query)
    : _folds = [for (final _ in query.periods) _SpendingFold()];
  final SpendingDashboardQuery query;
  final List<_SpendingFold> _folds;
  final _branches = _BranchSpendingBuilder();
  final _categories = CategorySpendingBuilder();
  final _products = ProductSpendingBuilder();
  final _shopping = _ShoppingBuilder();
  final _categoryCurrent = CategorySpendingBuilder(),
      _categoryPrevious = CategorySpendingBuilder();
  final _current = _SpendingFold(),
      _previous = _SpendingFold(),
      _selected = _SpendingFold();
  void add(
    ReceiptSnapshot receipt, {
    Map<DurableId, String?> productCategories = const {},
    Map<DurableId, ProductSnapshot> products = const {},
  }) {
    if (query.branchId != null && query.branchId != receipt.branch.id) return;
    final day = purchaseCalendarDay(receipt.date);
    if (query.selected.contains(day)) {
      _shopping.add(receipt, day);
      _branches.add(receipt);
      _selected.add(receipt);
      _categories.add(receipt, productCategories);
      _products.add(receipt, products);
    }
    for (var i = 0; i < query.periods.length; i++) {
      if (query.periods[i].contains(day)) {
        _folds[i].add(receipt);
        break;
      }
    }
    if (query.comparisonCurrent?.contains(day) ?? false) {
      _current.add(receipt);
      _categoryCurrent.add(receipt, productCategories);
    }
    if (query.comparisonPrevious?.contains(day) ?? false) {
      if (query.unit == SpendingPeriodUnit.month) {
        _shopping.addPrevious(
          day - query.comparisonPrevious!.firstDay,
          receipt.totalCents,
        );
      }
      _previous.add(receipt);
      _categoryPrevious.add(receipt, productCategories);
    }
  }

  SpendingDashboard build() {
    final branches = _branches.build()
      ..sort((a, b) {
        final amount = b.totals.totalCents.compareTo(a.totals.totalCents);
        if (amount != 0) return amount;
        final name = a.branch.name.compareTo(b.branch.name);
        return name != 0
            ? name
            : a.branch.id.value.compareTo(b.branch.id.value);
      });
    return SpendingDashboard(
      query,
      [
        for (var i = 0; i < query.periods.length; i++)
          PeriodSpending(query.periods[i], _folds[i].build()),
      ],
      _current.build(),
      _previous.build(),
      _selected.build(),
      branches,
      _categories.build(),
      _products.build(),
      _categoryCurrent.build(),
      _categoryPrevious.build(),
      _shopping.build(),
    );
  }
}

final class ShoppingSummary {
  const ShoppingSummary({
    required this.days,
    required this.daySpan,
    required this.weekdays,
    required this.largest,
    required this.largestDay,
    required this.median,
    required this.itemDiscounts,
    required this.receiptDiscounts,
    required this.deposits,
    required this.depositReturns,
    required this.returns,
    required this.previousMonth,
  });

  final int days;
  final int daySpan;
  final Map<int, BigInt> weekdays;
  final BigInt? largest, median;
  final int? largestDay;
  final BigInt itemDiscounts,
      receiptDiscounts,
      deposits,
      depositReturns,
      returns;
  final Map<int, BigInt> previousMonth;
}

final class _ShoppingBuilder {
  final _days = <int>{};
  final _weekdays = <int, BigInt>{};
  final _previous = <int, BigInt>{};
  Map<BigInt, int>? _prices = {};
  BigInt? _largest;
  int? _largestDay;
  var _items = BigInt.zero,
      _receipts = BigInt.zero,
      _deposits = BigInt.zero,
      _depositReturns = BigInt.zero,
      _returns = BigInt.zero;

  void addPrevious(int offset, BigInt cents) {
    _previous[offset] = (_previous[offset] ?? BigInt.zero) + cents;
  }

  void add(ReceiptSnapshot receipt, int day) {
    _days.add(day);
    final total = receipt.totalCents;
    final weekday = (day + 3) % 7 + 1;
    _weekdays[weekday] = (_weekdays[weekday] ?? BigInt.zero) + total;
    if (_largest == null ||
        total > _largest! ||
        (total == _largest && day < _largestDay!)) {
      _largest = total;
      _largestDay = day;
    }
    final prices = _prices;
    if (prices != null) {
      prices[total] = (prices[total] ?? 0) + 1;
      if (prices.length > 4096) _prices = null;
    }
    for (final row in receipt.items) {
      switch (row.kind) {
        case LineKind.product:
          if (row.cents.isNegative) _returns += row.cents;
        case LineKind.deposit:
          if (row.cents.isNegative) {
            _depositReturns += row.cents;
          } else {
            _deposits += row.cents;
          }
        case LineKind.discount:
          if (row.discountScope == DiscountScope.item) {
            _items += row.cents;
          } else {
            _receipts += row.cents;
          }
        case LineKind.adjustment:
          break;
      }
    }
  }

  BigInt? _median() {
    final prices = _prices;
    if (prices == null || prices.isEmpty) return null;
    final count = prices.values.reduce((sum, value) => sum + value);
    var seen = 0;
    BigInt? lower;
    for (final value in prices.keys.toList()..sort()) {
      seen += prices[value]!;
      if (seen > (count - 1) ~/ 2) lower ??= value;
      if (seen > count ~/ 2)
        return roundSpendingRatio(lower! + value, BigInt.two);
    }
    return null;
  }

  ShoppingSummary build() => ShoppingSummary(
    days: _days.length,
    daySpan: _days.isEmpty ? 0 : _days.reduce(max) - _days.reduce(min),
    weekdays: Map.unmodifiable(_weekdays),
    largest: _largest,
    largestDay: _largestDay,
    median: _median(),
    itemDiscounts: _items,
    receiptDiscounts: _receipts,
    deposits: _deposits,
    depositReturns: _depositReturns,
    returns: _returns,
    previousMonth: Map.unmodifiable(_previous),
  );
}
