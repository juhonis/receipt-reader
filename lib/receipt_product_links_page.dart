import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart'
    show LineKind, formatCents, receiptItemName;
import 'package:receipt_storage/receipt_storage.dart';

import 'app_version.dart';
import 'catalog_editor.dart';
import 'catalog_service.dart';
import 'l10n/generated/app_localizations.dart';
import 'local_store.dart';
import 'product_picker.dart';
import 'product_discovery_page.dart';
import 'receipt_format.dart';

class ReceiptProductLinksPage extends StatefulWidget {
  const ReceiptProductLinksPage({
    super.key,
    required this.store,
    required CatalogService this.catalog,
    required this.receipt,
  }) : item = null,
       onSaved = null;

  const ReceiptProductLinksPage.item({
    super.key,
    required this.store,
    required this.receipt,
    required this.catalog,
    required ReceiptItemSnapshot this.item,
    required ValueChanged<StoredReceipt> this.onSaved,
  });
  final LocalStore store;
  final CatalogService? catalog;
  final ReceiptItemSnapshot? item;
  final ValueChanged<StoredReceipt>? onSaved;
  final StoredReceipt receipt;
  @override
  State<ReceiptProductLinksPage> createState() =>
      _ReceiptProductLinksPageState();
}

class _ReceiptProductLinksPageState extends State<ReceiptProductLinksPage> {
  final _selections = <DurableId, ReceiptProductLink?>{};
  ReviewedReceipt? _pending;
  bool _saving = false, _failed = false, _stale = false;
  bool _linkMode = false;
  bool _checkingAlias = false;
  late String _name = widget.item!.name;

  Future<void> _remember(ReceiptItemSnapshot item) async {
    final service = widget.catalog!;
    final link = item.product!;
    final labels = AppLocalizations.of(context)!;
    setState(() => _checkingAlias = true);
    try {
      final match = await service.matchAlias(link.storeId, item.name);
      final product = await service.readProduct(link.id);
      final branch = (await service.branches()).firstWhere(
        (entry) => entry.id == link.storeId,
      );
      if (!mounted || !_linkMode || _changed(item) || _pending != null) return;
      if (product == null ||
          (match != null && match.product.link.id != link.id)) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(labels.catalogStale)));
        return;
      }
      final result = match == null
          ? await showDialog<CatalogEditResult>(
              context: context,
              barrierDismissible: false,
              builder: (_) => CatalogEditor(
                service: service,
                branch: branch,
                aliasMode: true,
                initialName: item.name,
                initialTarget: product.link,
              ),
            )
          : CatalogEditResult(null, alias: match.alias.document);
      if (!mounted || result == null) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(labels.discoveryRemembered)));
      if (widget.store case final HistoricalLinkStore store) {
        final reviewed = await offerHistoricalLinks(
          context,
          store,
          service,
          branch,
          result,
        );
        if (mounted && reviewed) Navigator.pop(context, true);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(labels.catalogLoadFailed)));
      }
    } finally {
      if (mounted) setState(() => _checkingAlias = false);
    }
  }

  bool _changed(ReceiptItemSnapshot row) {
    if (!_selections.containsKey(row.id)) return false;
    final before = row.product, after = _selections[row.id];
    return before?.id != after?.id ||
        before?.revision != after?.revision ||
        before?.storeId != after?.storeId;
  }

  Future<void> _save() async {
    if (_saving) return;
    _pending ??= widget.item != null && !_linkMode
        ? ReviewedReceipt.rowName(
            base: widget.receipt.document,
            expectedHead: widget.receipt.revision,
            rowId: widget.item!.id,
            name: _name,
            mutationId: DurableId.generate(),
            reviewedAtMs: BigInt.from(
              DateTime.now().toUtc().millisecondsSinceEpoch,
            ),
            appVersion: receiptAppVersion,
          )
        : ReviewedReceipt.productLinks(
            confirmation:
                ProductLinkReviewChecks(
                  base: widget.receipt.document,
                  expectedHead: widget.receipt.revision,
                  selections: _selections,
                  mutationId: DurableId.generate(),
                ).confirm(
                  reviewedAtMs: BigInt.from(
                    DateTime.now().toUtc().millisecondsSinceEpoch,
                  ),
                  appVersion: receiptAppVersion,
                ),
          );
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      final command = _pending!;
      final result = command.document.review.source == 'ocr'
          ? await widget.store.saveOcr(command)
          : await widget.store.saveManual(command);
      if (!mounted) return;
      if (!result.replayed) {
        widget.onSaved?.call(StoredReceipt(command.document, result.revision));
      }
      if (mounted) Navigator.pop(context, true);
    } on StorageFailure catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _stale = const [
            'staleReceipt',
            'receiptDeleted',
            'staleProduct',
            'staleBranch',
            'crossStoreProduct',
            'missingProduct',
          ].contains(error.code);
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    final snapshot = widget.receipt.document.snapshot;
    final locked = _pending != null;
    if (widget.item case final item?) {
      final changed = _linkMode
          ? _changed(item)
          : _name.isNotEmpty && _name != item.name;
      return PopScope(
        canPop: !locked,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(item.name, style: Theme.of(context).textTheme.titleMedium),
              if (widget.catalog != null)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final linking in [false, true])
                      ChoiceChip(
                        label: Text(
                          linking ? s.receiptCatalogLabel : s.receiptItemLabel,
                        ),
                        selected: linking == _linkMode,
                        onSelected: locked || changed || _checkingAlias
                            ? null
                            : (_) => setState(() => _linkMode = linking),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              if (_linkMode) ...[
                Text(s.receiptCatalogNotice),
                ReceiptProductSelector(
                  service: widget.catalog!,
                  storeId: snapshot.branch.id,
                  receiptName: item.name,
                  enabled: !locked && !_checkingAlias,
                  editable: !_changed(item),
                  link: _selections.containsKey(item.id)
                      ? _selections[item.id]
                      : item.product,
                  onChanged: (link) =>
                      setState(() => _selections[item.id] = link),
                ),
                if (!changed && item.product != null)
                  TextButton(
                    key: const Key('receipt-remember-alias'),
                    onPressed: _checkingAlias ? null : () => _remember(item),
                    child: Text(s.discoveryRemember),
                  ),
              ] else ...[
                TextFormField(
                  key: const Key('receipt-row-name'),
                  initialValue: _name,
                  enabled: !locked,
                  decoration: InputDecoration(labelText: s.receiptItemLabel),
                  onChanged: (value) =>
                      setState(() => _name = receiptItemName(value)),
                ),
                if (item.rawName != null && item.rawName != item.name)
                  Text(s.receiptOriginalLabel(item.rawName!)),
                Text(s.receiptItemNotice),
              ],
              if (_saving) const LinearProgressIndicator(),
              if (_failed)
                Text(_stale ? s.productLinksStale : s.productLinksFailed),
              if (!_stale)
                FilledButton(
                  key: const Key('save-receipt-row'),
                  onPressed: !_saving && changed ? _save : null,
                  child: Text(
                    _failed
                        ? s.retrySave
                        : _linkMode
                        ? s.receiptSaveLink
                        : s.receiptSaveItem,
                  ),
                ),
              if (!locked || _failed)
                TextButton(
                  key: const Key('close-receipt-row'),
                  onPressed: () => Navigator.pop(context, _failed),
                  child: Text(_failed ? s.closeToHistory : s.cancelAction),
                ),
            ],
          ),
        ),
      );
    }
    return PopScope(
      canPop: !locked,
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.productLinksTitle),
          automaticallyImplyLeading: !locked,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(snapshot.branch.name),
                  Text(receiptDateText(snapshot.date)),
                  Text('${formatCents(snapshot.totalCents)} €'),
                  Text(s.productLinksNotice),
                  for (var i = 0; i < snapshot.items.length; i++)
                    if (snapshot.items[i].kind == LineKind.product)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.manualRowNumber(i + 1)),
                              Text(snapshot.items[i].name),
                              Text('${formatCents(snapshot.items[i].cents)} €'),
                              if (_changed(snapshot.items[i]))
                                Text(s.productLinksChanged),
                              ReceiptProductSelector(
                                key: ValueKey('saved-product-$i'),
                                service: widget.catalog!,
                                storeId: snapshot.branch.id,
                                receiptName: snapshot.items[i].name,
                                enabled: !locked,
                                link:
                                    _selections.containsKey(
                                      snapshot.items[i].id,
                                    )
                                    ? _selections[snapshot.items[i].id]
                                    : snapshot.items[i].product,
                                onChanged: (link) {
                                  if (!locked) {
                                    setState(
                                      () => _selections[snapshot.items[i].id] =
                                          link,
                                    );
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                  if (_saving) const LinearProgressIndicator(),
                  if (_failed)
                    Text(_stale ? s.productLinksStale : s.productLinksFailed),
                  if (locked && !_stale) Text(s.productLinksPending),
                  if (!_stale)
                    FilledButton(
                      key: const Key('save-product-links'),
                      onPressed:
                          !_saving && (locked || snapshot.items.any(_changed))
                          ? _save
                          : null,
                      child: Text(_failed ? s.retrySave : s.productLinksSave),
                    ),
                  if (!locked)
                    TextButton(
                      key: const Key('cancel-product-links'),
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(s.cancelAction),
                    ),
                  if (_failed)
                    TextButton(
                      key: const Key('close-product-links'),
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(s.closeToHistory),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
