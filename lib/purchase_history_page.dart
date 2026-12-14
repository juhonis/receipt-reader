import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_storage/receipt_storage.dart';

import 'history_page.dart';
import 'catalog_service.dart';
import 'product_comparison_service.dart';
import 'product_comparison_page.dart';
import 'local_store.dart';
import 'product_picker.dart';
import 'purchase_history_service.dart';
import 'purchase_range_dialog.dart';
import 'purchase_summary_view.dart';
import 'receipt_format.dart';
import 'l10n/generated/app_localizations.dart';
import 'wide_layout.dart';

String _unit(QuantityUnit unit) => switch (unit) {
  QuantityUnit.piece => 'kpl',
  QuantityUnit.kg => 'kg',
  QuantityUnit.litre => 'l',
  QuantityUnit.unknown => '?',
};
String _revision(RevisionId revision) =>
    '${revision.origin.value} / ${revision.sequence}';

class PurchaseHistoryPage extends StatefulWidget {
  const PurchaseHistoryPage({
    super.key,
    required this.store,
    required this.service,
    required this.product,
    required this.branchName,
    this.initialRange,
  });
  final LocalStore store;
  final PurchaseHistoryService service;
  final StoredProduct product;
  final String branchName;
  final PurchaseDateRange? initialRange;
  @override
  State<PurchaseHistoryPage> createState() => _PurchaseHistoryPageState();
}

class _PurchaseHistoryPageState extends State<PurchaseHistoryPage> {
  final _scroll = ScrollController();
  int _offset = 0;
  late PurchaseDateRange _range = widget.initialRange ?? PurchaseDateRange();
  late Future<PurchaseHistoryResult> _items = _load();
  Future<PurchaseHistoryResult> _load() => widget.service.purchaseHistory(
    widget.product.document.product.storeId,
    widget.product.document.product.id,
    offset: _offset,
    range: _range,
  );
  void _reload() => setState(() {
    _items = _load();
  });
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _applyRange(PurchaseDateRange range) {
    _range = range;
    _offset = 0;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _reload();
  }

  Future<void> _selectRange() async {
    final range = await showDialog<PurchaseDateRange>(
      context: context,
      builder: (_) => PurchaseRangeDialog(range: _range),
    );
    if (!mounted || range == null) return;
    _applyRange(range);
  }

  Future<void> _open(StoredProductPurchase item) async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ReceiptDetailPage(receipt: item.receipt, store: widget.store),
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    final wide = useWideLayout(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.purchaseHistory),
        actions: [
          IconButton(
            key: const Key('purchases-refresh'),
            onPressed: _reload,
            tooltip: s.refreshHistory,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 1100 : 800),
            child: FutureBuilder<PurchaseHistoryResult>(
              key: ObjectKey(_items),
              future: _items,
              builder: (context, result) {
                final data = result.data;
                final items = data?.purchases;
                return ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      wide
                          ? widget.product.document.product.canonicalName
                          : widget.branchName,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      wide
                          ? widget.branchName
                          : '${s.purchaseCurrentProduct}: ${productLabel(widget.product)}',
                    ),
                    const SizedBox(height: 12),
                    if (!wide) Text(s.purchasePolicy),
                    Text(
                      _range.isEmpty
                          ? s.purchaseAllDates
                          : '${_range.fromDate == null ? s.purchaseStartOpen : receiptDateText(_range.fromDate!)} – ${_range.throughDate == null ? s.purchaseEndOpen : receiptDateText(_range.throughDate!)}',
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (widget.store is ProductComparisonService &&
                            widget.store is CatalogService)
                          TextButton.icon(
                            key: const Key('purchases-compare'),
                            icon: const Icon(Icons.compare_arrows),
                            label: Text(s.comparisonTitle),
                            onPressed: () async {
                              await Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ProductComparisonPage(
                                    store: widget.store,
                                    catalog: widget.store as CatalogService,
                                    service:
                                        widget.store
                                            as ProductComparisonService,
                                    productId:
                                        widget.product.document.product.id,
                                    initialRange: _range,
                                  ),
                                ),
                              );
                              if (mounted) _reload();
                            },
                          ),
                        TextButton.icon(
                          key: const Key('purchases-range'),
                          onPressed: _selectRange,
                          icon: const Icon(Icons.date_range),
                          label: Text(s.purchaseDateRange),
                        ),
                        if (!_range.isEmpty)
                          TextButton(
                            key: const Key('purchases-reset-range'),
                            onPressed: () {
                              _applyRange(PurchaseDateRange());
                            },
                            child: Text(s.historyResetFilters),
                          ),
                      ],
                    ),
                    if (result.hasError)
                      TextButton(
                        key: const Key('purchases-retry'),
                        onPressed: _reload,
                        child: Text(
                          result.error is StorageFailure &&
                                  (result.error as StorageFailure).code ==
                                      'purchaseGroupLimit'
                              ? s.purchaseTooManyGroups
                              : s.purchaseLoadFailed,
                        ),
                      )
                    else if (items == null)
                      const LinearProgressIndicator()
                    else ...[
                      PurchaseSummaryView(
                        summary: data!.summary,
                        onRange: _applyRange,
                      ),
                      if (data.summary.totalRows == 0)
                        Text(s.purchaseEmpty)
                      else if (items.isEmpty)
                        Text(s.purchasePageEmpty),
                      if (items.isNotEmpty) ...[
                        Text(
                          '${s.purchaseRows}: ${_offset + 1}–${_offset + items.length}',
                        ),
                      ],
                      for (final item in items) _observation(context, item),
                      Wrap(
                        spacing: 12,
                        children: [
                          TextButton(
                            key: const Key('purchases-previous'),
                            onPressed: _offset == 0
                                ? null
                                : () {
                                    _offset -= 30;
                                    _reload();
                                  },
                            child: Text(s.catalogPrevious),
                          ),
                          TextButton(
                            key: const Key('purchases-next'),
                            onPressed:
                                _offset + items.length >= data.summary.totalRows
                                ? null
                                : () {
                                    _offset += 30;
                                    _reload();
                                  },
                            child: Text(s.catalogNext),
                          ),
                        ],
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _observation(BuildContext context, StoredProductPurchase item) {
    final s = AppLocalizations.of(context)!;
    final p = item.purchase, row = p.row;
    final price = p.effectiveUnitPrice;
    final wide = useWideLayout(context);
    final details = <Widget>[
      if (row.rawName != null) Text(row.rawName!),
      Text('${s.purchaseRaw}: ${formatCents(row.cents)} €'),
      Text('${s.purchaseDiscount}: ${formatCents(p.itemDiscountCents)} €'),
      Text('${s.purchaseDeposit}: ${formatCents(p.depositCents)} €'),
    ];
    final version = Text(
      '${s.purchaseVersion}: ${_revision(row.product!.revision)}',
    );
    final open = TextButton(
      onPressed: () => _open(item),
      child: Text(s.purchaseOpenReceipt),
    );
    return Card(
      key: ValueKey('purchase-row-${row.id.value}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (wide)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${receiptDateText(p.date)} · ${row.name}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Text(
                    '${s.purchaseEffective}: ${formatCents(p.effectiveCents)} €',
                  ),
                  const SizedBox(width: 16),
                  open,
                ],
              )
            else ...[
              Text(
                receiptDateText(p.date),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(row.name),
              ...details,
              Text(
                '${s.purchaseEffective}: ${formatCents(p.effectiveCents)} €',
              ),
            ],
            if (row.quantityValue != null) ...[
              Text(
                '${s.purchaseQuantity}: ${formatFixed(row.quantityValue!, row.quantityScale!)} ${_unit(row.quantityUnit!)}',
              ),
              Text(
                '${s.purchasePrintedRate}: ${formatFixed(row.rateMicros!, 6)} €/${_unit(row.quantityUnit!)}',
              ),
            ],
            if (price != null)
              Text(
                '${s.purchaseUnitPrice}: ${price.euros} €/${_unit(row.quantityUnit!)}',
              )
            else
              Text(
                p.isReturn
                    ? s.purchaseReturn
                    : row.quantityValue == null
                    ? s.purchaseNoQuantity
                    : s.purchaseNegative,
              ),
            if (p.receiptDiscountCents != BigInt.zero)
              Text(s.purchaseReceiptDiscount),
            if (p.hasReceiptAdjustment) Text(s.purchaseAdjustment),
            if (wide)
              ExpansionTile(
                key: PageStorageKey('purchase-details-${row.id.value}'),
                tilePadding: EdgeInsets.zero,
                title: Text(s.purchaseRowDetails),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [...details, version],
              )
            else ...[
              version,
              open,
            ],
          ],
        ),
      ),
    );
  }
}
