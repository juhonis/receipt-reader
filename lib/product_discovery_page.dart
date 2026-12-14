import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart' show formatCents;

import 'catalog_editor.dart';
import 'catalog_service.dart';
import 'historical_links_page.dart';
import 'l10n/generated/app_localizations.dart';
import 'dashboard_help.dart';
import 'wide_layout.dart';
import 'local_store.dart';
import 'product_discovery.dart';
import 'text_search_field.dart';

String purchaseCounts(
  AppLocalizations labels,
  Iterable<DiscoveredPurchase> purchases,
) => labels.discoveryStats(
  purchases.length,
  purchases.map((purchase) => purchase.key.$1).toSet().length,
);

Future<bool> offerHistoricalLinks(
  BuildContext context,
  HistoricalLinkStore store,
  CatalogService catalog,
  ReceiptBranch branch,
  CatalogEditResult result,
) async {
  final labels = AppLocalizations.of(context)!;
  final alias = result.alias?.alias;
  if (alias != null && !alias.isActive) return false;
  final name =
      alias?.normalizedName ?? result.product?.document.product.canonicalName;
  if (name == null) return false;
  try {
    final key = normalizeReceiptNameV1(name);
    final groups = ProductDiscovery.group(
      branch.id,
      await store.unlinkedReceipts(branch.id),
    );
    final group = groups
        .where((group) => normalizeReceiptNameV1(group.name) == key)
        .firstOrNull;
    if (group == null || !context.mounted) return false;
    final match = await catalog.matchAlias(branch.id, name);
    final product = result.product ?? match?.product;
    if (product == null ||
        (alias != null && product.link.id != alias.productId) ||
        !context.mounted) {
      return false;
    }
    final review = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(labels.discoveryQuestion),
        content: Text(
          '${group.name}\n${purchaseCounts(labels, group.purchases)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(labels.cancelAction),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(labels.discoveryReview),
          ),
        ],
      ),
    );
    if (review == true && context.mounted) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => HistoricalLinksPage(
            store: store,
            catalog: catalog,
            branch: branch,
            group: group,
            initialProduct: product,
            alias: match,
          ),
        ),
      );
      return true;
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(labels.catalogLoadFailed)));
    }
  }
  return false;
}

class ProductDiscoveryPage extends StatefulWidget {
  const ProductDiscoveryPage({
    super.key,
    required this.store,
    required this.catalog,
    required this.branch,
  });
  final HistoricalLinkStore store;
  final CatalogService catalog;
  final ReceiptBranch branch;
  @override
  State<ProductDiscoveryPage> createState() => _ProductDiscoveryPageState();
}

class _ProductDiscoveryPageState extends State<ProductDiscoveryPage> {
  late Future<List<ProductDiscovery>> _groups = _load();
  Set<String> _ignored = {};
  String _query = '';
  bool _hidden = false, _busy = false;

  Future<List<ProductDiscovery>> _load() async {
    _ignored = await widget.store.ignoredSuggestions();
    return ProductDiscovery.group(
      widget.branch.id,
      await widget.store.unlinkedReceipts(widget.branch.id),
    );
  }

  Future<void> _act(ProductDiscovery group, {bool ignore = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (ignore) {
        await widget.store.ignoreSuggestion(group.digest, !_hidden);
        _ignored = await widget.store.ignoredSuggestions();
      } else {
        final alias = await widget.catalog.matchAlias(
          widget.branch.id,
          group.name,
        );
        if (!mounted) return;
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => HistoricalLinksPage(
              store: widget.store,
              catalog: widget.catalog,
              branch: widget.branch,
              group: group,
              initialProduct: alias?.product,
              alias: alias,
            ),
          ),
        );
        if (mounted) _groups = _load();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.catalogLoadFailed),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final labels = AppLocalizations.of(context)!;
    final wide = useWideLayout(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(labels.discoveryTitle),
        actions: [
          if (!wide)
            DashboardInfoButton(
              title: labels.discoveryTitle,
              paragraphs: [labels.discoveryIntro],
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 1040 : 760),
            child: FutureBuilder(
              future: _groups,
              builder: (context, result) {
                if (result.hasError) {
                  return TextButton(
                    onPressed: () => setState(() => _groups = _load()),
                    child: Text(labels.catalogLoadFailed),
                  );
                }
                if (result.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final groups = result.requireData
                    .where(
                      (group) =>
                          _ignored.contains(group.digest) == _hidden &&
                          group.name.toLowerCase().contains(_query),
                    )
                    .toList();
                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: groups.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.branch.name,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          if (wide) Text(labels.discoveryIntro),
                          TextSearchField(
                            fieldKey: 'discovery-search',
                            value: _query,
                            label: labels.discoverySearch,
                            hint: labels.aliasSearchHint,
                            onChanged: (value) => setState(
                              () => _query = value.trim().toLowerCase(),
                            ),
                          ),
                          FilterChip(
                            label: Text(labels.discoveryHidden),
                            selected: _hidden,
                            onSelected: _busy
                                ? null
                                : (value) => setState(() => _hidden = value),
                          ),
                          if (_busy) const LinearProgressIndicator(),
                          if (groups.isEmpty)
                            Text(
                              _hidden || _query.isNotEmpty
                                  ? labels.searchNoMatches
                                  : labels.discoveryEmpty,
                            ),
                        ],
                      );
                    }
                    final group = groups[index - 1];
                    return Card(
                      child: ListTile(
                        key: ValueKey('discovery-${group.digest}'),
                        title: wide
                            ? Row(
                                children: [
                                  Expanded(flex: 3, child: Text(group.name)),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      purchaseCounts(labels, group.purchases),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    '${formatCents(group.total)} €',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ],
                              )
                            : Text(group.name),
                        subtitle: wide
                            ? null
                            : Text(
                                '${purchaseCounts(labels, group.purchases)}\n${formatCents(group.total)} €',
                              ),
                        onTap: _busy ? null : () => _act(group),
                        trailing: IconButton(
                          tooltip: _hidden
                              ? labels.discoveryRestore
                              : labels.discoveryIgnore,
                          icon: Icon(
                            _hidden
                                ? Icons.restore
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: _busy
                              ? null
                              : () => _act(group, ignore: true),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
