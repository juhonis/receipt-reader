import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart' show formatCents;
import 'package:receipt_storage/receipt_storage.dart';

import 'catalog_editor.dart';
import 'catalog_service.dart';
import 'l10n/generated/app_localizations.dart';
import 'local_store.dart';
import 'product_discovery.dart';
import 'product_picker.dart';
import 'receipt_format.dart';

class HistoricalLinksPage extends StatefulWidget {
  const HistoricalLinksPage({
    super.key,
    required this.store,
    required this.catalog,
    required this.branch,
    required this.group,
    required this.initialProduct,
    required this.alias,
  });
  final HistoricalLinkStore store;
  final CatalogService catalog;
  final ReceiptBranch branch;
  final ProductDiscovery group;
  final StoredProduct? initialProduct;
  final ProductAliasMatch? alias;

  @override
  State<HistoricalLinksPage> createState() => _HistoricalLinksPageState();
}

class _HistoricalLinksPageState extends State<HistoricalLinksPage> {
  late StoredProduct? _product = widget.initialProduct;
  late final _selected = widget.group.purchases
      .map((purchase) => purchase.key)
      .toSet();
  List<ReviewedReceipt>? _pending, _undo;
  bool _busy = false,
      _failed = false,
      _stale = false,
      _undone = false,
      _remembered = false;

  Future<void> _choose({bool create = false}) async {
    if (create) {
      final result = await showDialog<CatalogEditResult>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CatalogEditor(
          service: widget.catalog,
          branch: widget.branch,
          aliasMode: false,
          initialName: widget.group.name,
        ),
      );
      if (mounted && result?.product != null) {
        setState(() => _product = result!.product);
      }
    } else {
      final choice = await chooseProduct(
        context,
        widget.catalog,
        widget.branch.id,
        receiptName: widget.group.name,
      );
      if (mounted && choice != null) setState(() => _product = choice.product);
    }
  }

  Future<void> _remember() async {
    final result = await showDialog<CatalogEditResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CatalogEditor(
        service: widget.catalog,
        branch: widget.branch,
        aliasMode: true,
        initialName: widget.group.name,
        initialTarget: _product!.link,
      ),
    );
    if (mounted && result?.alias?.alias.isActive == true) {
      setState(() => _remembered = true);
    }
  }

  Future<void> _save() async {
    if (_busy || _stale || _selected.isEmpty || _product == null) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final commands = _pending ??=
          _undo ?? widget.group.link(_selected, _product!.link);
      final results = await widget.store.saveHistoricalLinks(commands);
      if (!mounted) return;
      if (_undo != null) {
        _undone = true;
        _undo = null;
      } else {
        _undo = ProductDiscovery.undo(commands, results);
      }
      _pending = null;
    } catch (error) {
      _failed = true;
      _stale =
          error is StorageFailure &&
          (error.code.startsWith('stale') ||
              const {
                'syncConflict',
                'receiptDeleted',
                'missingProduct',
                'crossStoreProduct',
              }.contains(error.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final labels = AppLocalizations.of(context)!;
    final purchases = widget.group.purchases;
    final product = _product;
    final done = _undo != null || _undone;
    final locked = done || _busy || _failed;
    final selected = purchases.where(
      (purchase) => _selected.contains(purchase.key),
    );
    final count = selected.map((purchase) => purchase.key.$1).toSet().length;
    final amount = selected.fold(
      BigInt.zero,
      (sum, purchase) => sum + purchase.netCents,
    );
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(labels.discoveryPreview),
          automaticallyImplyLeading: !_busy,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: locked ? 1 : purchases.length + 1,
                itemBuilder: (context, index) {
                  if (index > 0) {
                    final purchase = purchases[index - 1];
                    return CheckboxListTile(
                      key: ValueKey('discovery-row-$index'),
                      value: _selected.contains(purchase.key),
                      onChanged: (value) => setState(() {
                        if (value == true) {
                          _selected.add(purchase.key);
                        } else {
                          _selected.remove(purchase.key);
                        }
                      }),
                      title: Text(
                        '${receiptDateText(purchase.receipt.document.snapshot.date)} · ${formatCents(purchase.netCents)} €',
                      ),
                      subtitle: Text(
                        '${purchase.item.name} · ${labels.manualRowNumber(purchase.number)} · ${purchase.key.$1.value.substring(0, 8)}',
                      ),
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(widget.branch.name),
                      Text(
                        widget.group.name,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (product != null) ...[
                        Text(
                          '${labels.productSelected}: ${productLabel(product)}',
                        ),
                        Text(
                          product.document.product.category ??
                              labels.categoryUncategorized,
                        ),
                      ],
                      if (!locked)
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton(
                              key: const Key('discovery-choose'),
                              onPressed: _choose,
                              child: Text(labels.productChoose),
                            ),
                            TextButton(
                              key: const Key('discovery-create'),
                              onPressed: () => _choose(create: true),
                              child: Text(labels.catalogAddProduct),
                            ),
                          ],
                        ),
                      const Divider(),
                      if (done)
                        Text(
                          _undone
                              ? labels.discoveryUndone
                              : labels.discoverySaved,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      Text(
                        '${labels.discoveryStats(_selected.length, count)} · ${formatCents(amount)} €',
                      ),
                      if (!locked) ...[
                        Text(labels.discoveryScope),
                        TextButton(
                          onPressed: () => setState(() {
                            if (_selected.length == purchases.length) {
                              _selected.clear();
                            } else {
                              _selected.addAll(
                                purchases.map((purchase) => purchase.key),
                              );
                            }
                          }),
                          child: Text(
                            _selected.length == purchases.length
                                ? labels.discoveryClear
                                : labels.discoveryAll,
                          ),
                        ),
                      ],
                      if (_busy) const LinearProgressIndicator(),
                      if (_failed) ...[
                        Text(
                          _stale
                              ? labels.discoveryStale
                              : labels.discoveryFailed,
                        ),
                        if (!_stale)
                          FilledButton(
                            onPressed: _save,
                            child: Text(labels.retrySave),
                          ),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(labels.discoveryClose),
                        ),
                      ] else if (done && !_busy) ...[
                        if (!_undone) ...[
                          Text(labels.discoveryIndependent),
                          if (_remembered ||
                              widget.alias?.product.link.id == product?.link.id)
                            Text(labels.discoveryRemembered)
                          else if (widget.alias == null)
                            OutlinedButton(
                              key: const Key('discovery-remember'),
                              onPressed: _remember,
                              child: Text(labels.discoveryRemember),
                            ),
                          TextButton(
                            key: const Key('discovery-undo'),
                            onPressed: _save,
                            child: Text(labels.discoveryUndo),
                          ),
                        ],
                        FilledButton(
                          key: const Key('discovery-done'),
                          onPressed: () => Navigator.pop(context),
                          child: Text(labels.discoveryDone),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        bottomNavigationBar: locked
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton(
                    key: const Key('discovery-save'),
                    onPressed: product == null || _selected.isEmpty
                        ? null
                        : _save,
                    child: Text(labels.discoverySave(_selected.length)),
                  ),
                ),
              ),
      ),
    );
  }
}
