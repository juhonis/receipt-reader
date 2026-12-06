import 'package:material_ui/material_ui.dart';
import 'package:receipt_parser/receipt_parser.dart';

import 'l10n/generated/app_localizations.dart';
import 'review_row_summary.dart';

/// A temporary row edit, never a confirmation or a save. Quantity/rate edits
/// leave the independently entered row amount unchanged, including mismatches.
class ReviewValueEditor extends StatefulWidget {
  const ReviewValueEditor({
    super.key,
    required this.initial,
    required this.focus,
  });
  final ReviewRowInput initial;
  final ReviewValueField focus;
  @override
  State<ReviewValueEditor> createState() => _ReviewValueEditorState();
}

class _ReviewValueEditorState extends State<ReviewValueEditor> {
  late final _name = TextEditingController(text: widget.initial.name);
  late final _amount = TextEditingController(text: widget.initial.amount);
  late final _quantity = TextEditingController(text: widget.initial.quantity);
  late final _rate = TextEditingController(text: widget.initial.rate);
  late var _unit = widget.initial.unit;
  @override
  void dispose() {
    for (final c in [_name, _amount, _quantity, _rate]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    final row = ReviewRowInput(
      receiptItemName(_name.text),
      _amount.text,
      widget.initial.kind,
      quantity: _quantity.text,
      rate: _rate.text,
      unit: _unit,
    );
    final valid =
        row.name.isNotEmpty &&
        parseCents(row.amount) != null &&
        row.quantityState != QuantityReviewState.invalid;
    Widget field(
      ReviewValueField type,
      TextEditingController controller,
      String label,
    ) => TextField(
      key: ValueKey('value-editor-${type.name}'),
      controller: controller,
      autofocus: widget.focus == type,
      decoration: InputDecoration(labelText: label),
      keyboardType: type == ReviewValueField.name
          ? TextInputType.text
          : const TextInputType.numberWithOptions(decimal: true, signed: true),
      onChanged: (_) => setState(() {}),
    );
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text(s.reviewEditRow),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s.reviewEditHint),
            field(ReviewValueField.name, _name, s.rowNameLabel),
            field(ReviewValueField.amount, _amount, s.rowAmountLabel),
            field(ReviewValueField.quantity, _quantity, s.quantityLabel),
            field(ReviewValueField.rate, _rate, s.rateLabel),
            DropdownButtonFormField<QuantityUnit>(
              key: const Key('value-editor-unit'),
              initialValue: _unit,
              isExpanded: true,
              decoration: InputDecoration(labelText: s.unitLabel),
              items: [
                for (final unit in QuantityUnit.values)
                  DropdownMenuItem(
                    value: unit,
                    child: Text(switch (unit) {
                      QuantityUnit.unknown => s.unitUnknown,
                      QuantityUnit.kg => 'kg',
                      QuantityUnit.piece => 'kpl',
                      QuantityUnit.litre => 'l',
                    }),
                  ),
              ],
              onChanged: (unit) =>
                  setState(() => _unit = unit ?? QuantityUnit.unknown),
            ),
            const SizedBox(height: 12),
            ReviewRowSummary(row: row, showName: false),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.cancelAction),
        ),
        FilledButton(
          key: const Key('apply-row-values'),
          onPressed: valid ? () => Navigator.pop(context, row) : null,
          child: Text(s.reviewApplyEdits),
        ),
      ],
    );
  }
}
