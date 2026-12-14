import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_storage/receipt_storage.dart';

import 'l10n/generated/app_localizations.dart';
import 'wide_layout.dart';
import 'local_store.dart';
import 'conflict_notice.dart';
import 'catalog_service.dart';
import 'product_picker.dart';
import 'history_filter_dialog.dart';
import 'manual_receipt_page.dart';
import 'receipt_format.dart';
import 'receipt_import.dart';
import 'ocr_correction_page.dart';
import 'receipt_deletion_dialog.dart';
import 'category_labels.dart';
import 'receipt_product_links_page.dart';
import 'text_search_field.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({
    super.key,
    required this.store,
    this.imagePicker = pickReceiptImage,
    this.cameraCapture = captureReceiptImage,
    this.initialSelection,
  });
  final LocalStore store;
  final Future<ReceiptEvidence?> Function() imagePicker;
  final Future<ReceiptEvidence?> Function() cameraCapture;
  final HistoryFilterSelection? initialSelection;
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  static const _pageSize = 30;
  final _receipts = <StoredReceipt>[];
  bool _loading = false, _failed = false, _more = true;
  HistoryFilterSelection? _selection;
  int _generation = 0;
  int _searchReset = 0;
  DurableId? _selectedId;

  @override
  void initState() {
    super.initState();
    _selection = widget.initialSelection;
    _load();
  }

  Future<void> _load({bool refresh = false}) async {
    if (_loading && !refresh) return;
    final generation = refresh ? ++_generation : _generation;
    setState(() {
      _loading = true;
      _failed = false;
      if (refresh) {
        _receipts.clear();
        _more = true;
      }
    });
    try {
      final page = await widget.store.history(
        limit: _pageSize,
        offset: _receipts.length,
        filter: _selection?.filter,
      );
      if (mounted && generation == _generation) {
        setState(() {
          _receipts.addAll(page);
          _more = page.length == _pageSize;
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _failed = true);
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  void _search(String query) {
    final filter = (_selection?.filter ?? HistoryFilter()).withQuery(query);
    _selectedId = null;
    _selection = filter.isEmpty
        ? null
        : HistoryFilterSelection(filter, _selection?.branchName);
    _load(refresh: true);
  }

  Future<void> _filters() async {
    final selection = await showDialog<HistoryFilterSelection>(
      context: context,
      builder: (_) =>
          HistoryFilterDialog(store: widget.store, selection: _selection),
    );
    if (!mounted || selection == null) return;
    _selectedId = null;
    _selection = selection.filter.isEmpty ? null : selection;
    await _load(refresh: true);
  }

  String _filterSummary(AppLocalizations s) {
    final filter = _selection!.filter;
    return [
      if (filter.unlinkedOnly) s.dashboardUnlinkedReceipts,
      if (filter.category != null)
        '${s.productCategory}: ${categoryLabel(s, filter.category!)}',
      if (filter.branchId != null)
        '${s.branchLabel}: ${_selection!.branchName}',
      if (filter.fromDate != null)
        '${s.historyFromDate}: ${receiptDateText(filter.fromDate!)}',
      if (filter.throughDate != null)
        '${s.historyThroughDate}: ${receiptDateText(filter.throughDate!)}',
      if (filter.minTotalCents != null)
        '${s.historyMinAmount}: ${formatCents(filter.minTotalCents!)} €',
      if (filter.maxTotalCents != null)
        '${s.historyMaxAmount}: ${formatCents(filter.maxTotalCents!)} €',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    final filterSummary = _selection == null ? '' : _filterSummary(s);
    final wide = useWideLayout(context);
    final selected =
        _receipts
            .where((entry) => entry.document.snapshot.id == _selectedId)
            .firstOrNull ??
        _receipts.firstOrNull;
    final listing = ListView(
      primary: wide ? false : null,
      padding: const EdgeInsets.all(20),
      children: [
        ConflictNotice(
          store: widget.store,
          refreshToken: _generation,
          onChanged: () => _load(refresh: true),
        ),
        Text(s.historyNotice),
        TextSearchField(
          key: ValueKey(_searchReset),
          fieldKey: 'history-search',
          value: _selection?.filter.query ?? '',
          label: s.receiptSearch,
          hint: s.receiptSearchHint,
          onChanged: _search,
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              key: const Key('history-filters'),
              onPressed: _loading ? null : _filters,
              icon: const Icon(Icons.filter_list),
              label: Text(s.historyFilters),
            ),
            if (_selection != null)
              TextButton(
                key: const Key('history-reset'),
                onPressed: _loading
                    ? null
                    : () {
                        _selectedId = null;
                        _selection = null;
                        _searchReset++;
                        _load(refresh: true);
                      },
                child: Text(s.historyResetFilters),
              ),
          ],
        ),
        if (filterSummary.isNotEmpty)
          Text(filterSummary, key: const Key('history-filter-summary')),
        if (_selection?.filter.category != null) Text(s.categoryHistoryNotice),
        if (!_loading && !_failed && _receipts.isEmpty)
          Text(_selection == null ? s.historyEmpty : s.historyNoMatches),
        for (final receipt in _receipts)
          ListTile(
            key: ValueKey('history-${receipt.document.snapshot.id.value}'),
            selected: wide && selected == receipt,
            selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            title: wide
                ? Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 10,
                    children: [
                      Text(receipt.document.snapshot.branch.name),
                      Text(
                        '${formatCents(receipt.document.snapshot.totalCents)} €',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ],
                  )
                : Text(receipt.document.snapshot.branch.name),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(receiptDateText(receipt.document.snapshot.date)),
                if (!wide)
                  Text(
                    '${formatCents(receipt.document.snapshot.totalCents)} €',
                  ),
                if ((_selection?.filter.query.trim() ?? '').isNotEmpty)
                  Text(
                    receipt.document.snapshot.items
                        .map((item) => receiptItemName(item.name))
                        .take(3)
                        .join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
            onTap: () async {
              if (wide) {
                setState(() => _selectedId = receipt.document.snapshot.id);
                return;
              }
              await Navigator.push<bool>(
                context,
                MaterialPageRoute<bool>(
                  builder: (_) => ReceiptDetailPage(
                    receipt: receipt,
                    store: widget.store,
                    imagePicker: widget.imagePicker,
                    cameraCapture: widget.cameraCapture,
                  ),
                ),
              );
              if (mounted) {
                await _load(refresh: true);
              }
            },
          ),
        if (_loading) const LinearProgressIndicator(),
        if (_failed) Text(s.historyFailed),
        if (!_loading && (_more || _failed))
          TextButton(
            key: const Key('history-more'),
            onPressed: _load,
            child: Text(_failed ? s.retryAction : s.moreHistory),
          ),
      ],
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(s.historyTitle),
        actions: [
          IconButton(
            key: const Key('history-refresh'),
            onPressed: _loading ? null : () => _load(refresh: true),
            icon: const Icon(Icons.refresh),
            tooltip: s.refreshHistory,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 1340 : 720),
            child: !wide
                ? listing
                : Row(
                    children: [
                      Expanded(flex: 4, child: listing),
                      const VerticalDivider(width: 1),
                      Expanded(
                        flex: 6,
                        child: selected == null
                            ? const SizedBox.shrink()
                            : ReceiptDetailPage(
                                key: ObjectKey(selected),
                                receipt: selected,
                                store: widget.store,
                                imagePicker: widget.imagePicker,
                                cameraCapture: widget.cameraCapture,
                                onChanged: () => _load(refresh: true),
                              ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class ReceiptDetailPage extends StatefulWidget {
  const ReceiptDetailPage({
    super.key,
    required this.receipt,
    this.onChanged,
    required this.store,
    this.imagePicker = pickReceiptImage,
    this.cameraCapture = captureReceiptImage,
  });
  final StoredReceipt receipt;
  final VoidCallback? onChanged;
  final LocalStore store;
  final Future<ReceiptEvidence?> Function() imagePicker;
  final Future<ReceiptEvidence?> Function() cameraCapture;

  @override
  State<ReceiptDetailPage> createState() => _ReceiptDetailPageState();
}

class _ReceiptDetailPageState extends State<ReceiptDetailPage> {
  late StoredReceipt receipt = widget.receipt;
  LocalStore get store => widget.store;
  int _catalogGeneration = 0;

  void _finish() {
    if (widget.onChanged case final refresh?) {
      refresh();
    } else {
      Navigator.pop(context, true);
    }
  }

  Future<void> _edit(ReceiptItemSnapshot item) async {
    StoredReceipt? saved;
    final editor = ReceiptProductLinksPage.item(
      store: store,
      receipt: receipt,
      catalog: store is CatalogService ? store as CatalogService : null,
      item: item,
      onSaved: (updated) => saved = updated,
    );
    final changed = MediaQuery.sizeOf(context).width < 600
        ? await showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            enableDrag: false,
            isDismissible: false,
            builder: (context) => SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: editor,
              ),
            ),
          )
        : await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) => Dialog(child: SizedBox(width: 520, child: editor)),
          );
    if (!mounted) return;
    if (changed == true && (saved == null || widget.onChanged != null)) {
      _finish();
      return;
    }
    setState(() {
      receipt = saved ?? receipt;
      _catalogGeneration++;
    });
  }

  Future<void> _action(String action) async {
    final changed = action == 'delete'
        ? await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) =>
                ReceiptDeletionDialog(receipt: receipt, store: store),
          )
        : await Navigator.push<bool>(
            context,
            MaterialPageRoute<bool>(
              builder: (_) => action == 'manual'
                  ? ManualReceiptPage.correction(store: store, receipt: receipt)
                  : OcrCorrectionPage(
                      store: store,
                      receipt: receipt,
                      imagePicker: widget.imagePicker,
                      cameraCapture: widget.cameraCapture,
                    ),
            ),
          );
    if (mounted && changed == true) _finish();
  }

  @override
  Widget build(BuildContext context) {
    final labels = AppLocalizations.of(context)!;
    final snapshot = receipt.document.snapshot;
    final source = receipt.document.review.source;
    final children = <DurableId, List<int>>{};
    final roots = <int>[];
    for (final (index, item) in snapshot.items.indexed) {
      if (item.parentItemId case final parent?) {
        (children[parent] ??= []).add(index);
      } else {
        roots.add(index);
      }
    }
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: widget.onChanged == null,
        title: Text(labels.savedReceiptTitle),
        actions: [
          PopupMenuButton<String>(
            key: const Key('receipt-options'),
            tooltip: labels.receiptOptions,
            onSelected: _action,
            itemBuilder: (_) => [
              PopupMenuItem(
                value: source,
                key: Key('edit-$source-receipt'),
                child: Text(
                  source == 'manual'
                      ? labels.correctManualReceipt
                      : labels.correctOcrReceipt,
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                key: const Key('delete-receipt'),
                child: Text(labels.deleteReceiptAction),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView.builder(
              primary: widget.onChanged == null ? null : false,
              padding: const EdgeInsets.all(12),
              itemCount: roots.length + 1,
              itemBuilder: (context, position) {
                if (position == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        snapshot.branch.name,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Text(receiptDateText(snapshot.date)),
                          Text(
                            '${formatCents(snapshot.totalCents)} €',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ],
                      ),
                      ExpansionTile(
                        title: Text(labels.receiptDetails),
                        tilePadding: EdgeInsets.zero,
                        children: [
                          Text(
                            source == 'ocr'
                                ? labels.savedOcrNotice
                                : labels.savedManualNotice,
                          ),
                        ],
                      ),
                      if (store is CatalogService &&
                          snapshot.items.any((r) => r.kind == LineKind.product))
                        OutlinedButton.icon(
                          key: const Key('edit-product-links'),
                          onPressed: () async {
                            final changed = await Navigator.push<bool>(
                              context,
                              MaterialPageRoute<bool>(
                                builder: (_) => ReceiptProductLinksPage(
                                  store: store,
                                  catalog: store as CatalogService,
                                  receipt: receipt,
                                ),
                              ),
                            );
                            if (context.mounted && changed == true) {
                              _finish();
                            }
                          },
                          icon: const Icon(Icons.link),
                          label: Text(labels.productLinksTitle),
                        ),
                    ],
                  );
                }
                final index = roots[position - 1];
                final item = snapshot.items[index];
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _line(index, item),
                        for (final child in children[item.id] ?? const <int>[])
                          Padding(
                            padding: const EdgeInsets.only(left: 14, top: 4),
                            child: _line(child, snapshot.items[child]),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(int index, ReceiptItemSnapshot item) {
    final labels = AppLocalizations.of(context)!;
    final product = item.kind == LineKind.product;
    final kind = switch (item.kind) {
      LineKind.product => labels.productKind,
      LineKind.deposit =>
        item.parentItemId == null
            ? labels.standaloneDeposit
            : labels.depositKind,
      LineKind.discount =>
        item.discountScope == DiscountScope.receipt
            ? labels.receiptDiscount
            : labels.discountKind,
      LineKind.adjustment => labels.adjustmentKind,
    };
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                receiptItemName(item.name),
                style: product ? theme.titleSmall : theme.bodyMedium,
              ),
            ),
            const SizedBox(width: 8),
            if (product)
              IconButton(
                key: ValueKey('edit-receipt-row-$index'),
                tooltip: labels.receiptEditItem(item.name),
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _edit(item),
              ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .3,
              ),
              child: Text(
                '${formatCents(item.cents)} €',
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
        Text(
          '${labels.manualRowNumber(index + 1)} · $kind',
          style: theme.bodySmall,
        ),
        if (item.quantityValue != null)
          Text(
            '${formatFixed(item.quantityValue!, item.quantityScale!)} ${switch (item.quantityUnit!) {
              QuantityUnit.piece => 'kpl',
              QuantityUnit.kg => 'kg',
              QuantityUnit.litre => 'l',
              QuantityUnit.unknown => labels.unitUnknown,
            }} à ${formatFixed(item.rateMicros!, 6)} €',
          ),
        if (item.adjustmentReason case final reason?)
          Text('${labels.adjustmentReason}: $reason'),
        if (product && store is CatalogService)
          if (item.product == null)
            Text(labels.productUnlinked, style: theme.bodySmall)
          else
            ProductLinkLabel(
              key: ValueKey('$index:$_catalogGeneration'),
              compact: useWideLayout(context),
              service: store as CatalogService,
              link: item.product!,
            ),
      ],
    );
  }
}
