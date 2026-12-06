import 'package:material_ui/material_ui.dart';
import 'package:receipt_parser/receipt_parser.dart';

import 'l10n/generated/app_localizations.dart';

enum ReviewValueField { name, amount, quantity, rate }

/// A view of current editable values. Calculations use the parser's exact
/// rounding rule and never replace the independently entered receipt amount.
class ReviewRowSummary extends StatelessWidget {
  const ReviewRowSummary({
    super.key,
    required this.row,
    this.depositProduct,
    this.standaloneDeposit = false,
    this.showName = true,
    this.onEdit,
  });

  final ReviewRowInput row;
  final String? depositProduct;
  final bool standaloneDeposit, showName;
  final ValueChanged<ReviewValueField>? onEdit;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    final unit = switch (row.unit) {
      QuantityUnit.kg => 'kg',
      QuantityUnit.piece => 'kpl',
      QuantityUnit.litre => 'l',
      QuantityUnit.unknown => s.unitUnknown,
    };
    final quantity = parseFixed(row.quantity, 6);
    final rate = parseFixed(row.rate, 6);
    final amount = parseCents(row.amount);
    final calculated =
        quantity != null &&
            quantity != BigInt.zero &&
            rate != null &&
            !rate.isNegative &&
            row.unit != QuantityUnit.unknown
        ? extendedCents(Quantity(quantity, 6, row.unit), rate)
        : null;
    // Keep at least two decimals for prices, without hiding printed precision.
    String price(BigInt value) {
      final text = formatFixed(value, 6);
      final parts = text.split(',');
      return '${parts.first},${(parts.length == 1 ? '' : parts.last).padRight(2, '0')}';
    }

    Widget detail(
      String label,
      String value, {
      bool emphasize = false,
      ReviewValueField? field,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Builder(
        builder: (context) {
          final labelWidget = Text(label);
          final textWidget = Text(
            value,
            style: emphasize
                ? const TextStyle(fontWeight: FontWeight.bold)
                : null,
          );
          final Widget valueWidget = field != null && onEdit != null
              ? TextButton(
                  key: ValueKey('edit-review-${field.name}'),
                  style: TextButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: () => onEdit!(field),
                  child: textWidget,
                )
              : textWidget;
          // Stack labels on phones and with enlarged text; values never
          // need to squeeze into a single line or use ellipses.
          if (MediaQuery.sizeOf(context).width < 360 ||
              MediaQuery.textScalerOf(context).scale(14) > 20) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [labelWidget, valueWidget],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: labelWidget),
              const SizedBox(width: 16),
              Expanded(child: valueWidget),
            ],
          );
        },
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showName)
          if (onEdit == null)
            Text(row.name, style: const TextStyle(fontWeight: FontWeight.bold))
          else
            TextButton(
              key: const Key('edit-review-name'),
              onPressed: () => onEdit!(ReviewValueField.name),
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: EdgeInsets.zero,
              ),
              child: Text(
                row.name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
        if (row.kind == LineKind.deposit)
          detail(
            s.reviewDepositProduct,
            standaloneDeposit
                ? s.standaloneDeposit
                : depositProduct?.trim().isNotEmpty == true
                ? depositProduct!
                : s.reviewDepositUnlinked,
          ),
        if (row.quantityState != QuantityReviewState.absent) ...[
          detail(
            s.reviewQuantity,
            quantity == null
                ? '${row.quantity} — ${s.reviewMissingValue}'
                : '${formatFixed(quantity, 6)} $unit',
            field: ReviewValueField.quantity,
          ),
          detail(
            s.reviewUnitPrice,
            rate == null || rate.isNegative
                ? '${row.rate} — ${s.reviewMissingValue}'
                : '${price(rate)} €/$unit',
            field: ReviewValueField.rate,
          ),
        ],
        detail(
          s.reviewRowTotal,
          amount == null
              ? '${row.amount} — ${s.reviewMissingValue}'
              : '${formatCents(amount)} €',
          emphasize: true,
          field: ReviewValueField.amount,
        ),
        if (row.quantityState != QuantityReviewState.absent) ...[
          detail(
            s.reviewCalculatedTotal,
            calculated == null
                ? s.reviewMissingValue
                : '${formatCents(calculated)} €',
          ),
          if (calculated != null && amount != null && calculated != amount)
            detail(
              s.reviewCalculationDifference,
              '${formatCents(calculated - amount)} €',
              emphasize: true,
            ),
          Text(switch (row.quantityState) {
            QuantityReviewState.matched => s.quantityMatched,
            QuantityReviewState.mismatched => s.quantityMismatch,
            _ => s.quantityInvalid,
          }),
        ],
      ],
    );
  }
}
