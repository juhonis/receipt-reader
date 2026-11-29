import 'package:material_ui/material_ui.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_storage/receipt_storage.dart';

import 'app_version.dart';
import 'conflict_service.dart';
import 'l10n/generated/app_localizations.dart';
import 'receipt_format.dart';

class ConflictsPage extends StatefulWidget {
  const ConflictsPage({super.key, required this.service});
  final ConflictService service;
  @override
  State<ConflictsPage> createState() => _ConflictsPageState();
}

class _ConflictsPageState extends State<ConflictsPage> {
  final _scroll = ScrollController();
  ConflictOverview? _overview;
  ReviewedConflictChoice? _pending;
  bool _loading = true, _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final overview = await widget.service.conflicts();
      if (mounted) {
        setState(() => _overview = overview);
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = AppLocalizations.of(context)!.conflictsLoadFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _choose(
    ConflictCase conflict,
    ConflictCandidate candidate, {
    bool delete = false,
  }) async {
    if (_saving || _pending != null) return;
    _pending =
        ConflictChoiceChecks(
          conflict: conflict,
          selected: candidate.revision,
          reviewed: true,
          deleteReceipt: delete,
        ).confirm(
          reviewedAtMs: BigInt.from(DateTime.now().millisecondsSinceEpoch),
          appVersion: receiptAppVersion,
        );
    await _save();
  }

  Future<void> _save() async {
    if (_saving || _pending == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.resolveConflict(_pending!);
      _pending = null;
      if (mounted) await _load();
    } on StorageFailure catch (e) {
      if (!mounted) return;
      final s = AppLocalizations.of(context)!;
      if (e.code == 'staleConflict' || e.code == 'unresolvedDependency') {
        _pending = null;
        await _load();
        if (mounted) {
          setState(
            () => _error = e.code == 'staleConflict'
                ? s.conflictsStale
                : s.conflictsDependency,
          );
        }
      } else {
        setState(() => _error = s.conflictsSaveFailed);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = AppLocalizations.of(context)!.conflictsSaveFailed,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        if (_error != null && _scroll.hasClients) _scroll.jumpTo(0);
      }
    }
  }

  Future<void> _delete(ConflictCase conflict) async {
    final s = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.conflictsDelete),
        content: Text(s.conflictsDeleteNotice),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.conflictsCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.conflictsDelete),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _choose(conflict, conflict.candidates.first, delete: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    final cases = _overview?.cases ?? const <ConflictCase>[];
    final conflict = cases.firstOrNull;
    final enabled = !_loading && !_saving && _pending == null;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.conflictsTitle),
          actions: [
            IconButton(
              key: const Key('conflicts-refresh'),
              tooltip: s.refreshHistory,
              onPressed: enabled ? _load : null,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(16),
                children: [
                  Text(s.conflictsNotice),
                  if (_loading || _saving) const LinearProgressIndicator(),
                  if (_error != null)
                    Text(_error!, key: const Key('conflicts-error')),
                  if (_pending != null && !_saving)
                    FilledButton(
                      key: const Key('conflicts-retry'),
                      onPressed: _save,
                      child: Text(s.conflictsRetry),
                    ),
                  if (!_loading && _overview != null) ...[
                    Text(
                      s.conflictsSummary(
                        _overview!.status.cases,
                        _overview!.status.omittedReceipts,
                      ),
                    ),
                    if (conflict == null)
                      Text(s.conflictsEmpty, key: const Key('conflicts-empty')),
                    if (conflict != null) ...[
                      Text(
                        s.conflictsRemaining(cases.length),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(switch (conflict.kind) {
                        'receipt' => s.conflictsReceipt,
                        'product' => s.conflictsProduct,
                        'alias' => s.conflictsAlias,
                        _ => s.branchLabel,
                      }),
                      if (conflict.aliasCollision) Text(s.conflictsAliasNotice),
                      for (var i = 0; i < conflict.candidates.length; i++)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.conflictsVersion(i + 1),
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                                _CandidateDetails(
                                  candidate: conflict.candidates[i],
                                ),
                                const SizedBox(height: 8),
                                FilledButton(
                                  key: ValueKey('conflicts-choose-$i'),
                                  onPressed: enabled
                                      ? () => _choose(
                                          conflict,
                                          conflict.candidates[i],
                                        )
                                      : null,
                                  child: Text(
                                    conflict.aliasCollision
                                        ? s.conflictsUseAlias
                                        : conflict.candidates[i].deleted
                                        ? s.conflictsConfirmDeletion
                                        : s.conflictsKeep,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (conflict.kind == 'receipt' &&
                          conflict.candidates.every((c) => !c.deleted))
                        TextButton(
                          key: const Key('conflicts-delete'),
                          onPressed: enabled ? () => _delete(conflict) : null,
                          child: Text(s.conflictsDelete),
                        ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CandidateDetails extends StatelessWidget {
  const _CandidateDetails({required this.candidate});
  final ConflictCandidate candidate;
  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    final receipt = candidate.receipt?.snapshot;
    final product = candidate.product?.product;
    final alias = candidate.alias?.alias;
    final branch = candidate.branch;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (candidate.storeName != null) Text(candidate.storeName!),
        ExpansionTile(
          title: Text(s.conflictsDetails),
          children: [
            SelectableText(
              s.conflictsOrigin(
                candidate.revision.origin.value,
                candidate.revision.sequence.toString(),
              ),
            ),
            Text(s.conflictsChanged(_auditTime(candidate.auditAtMs))),
          ],
        ),
        if (candidate.deleted) Text(s.conflictsDeleted),
        if (receipt != null) ...[
          Text(receipt.branch.name),
          Text(receiptDateText(receipt.date)),
          Text('${formatCents(receipt.totalCents)} €'),
          for (final item in receipt.items) ...[
            Text(
              '${item.name} · ${formatCents(item.cents)} €'
              '${item.quantityValue == null ? '' : ' · ${_quantity(item.quantityValue!, item.quantityScale!, item.quantityUnit!)}'}'
              '${item.adjustmentReason == null ? '' : ' · ${item.adjustmentReason}'}',
            ),
            if (item.rawName != null && item.rawName != item.name)
              Text(item.rawName!),
            if (item.product != null)
              Text(
                '${s.conflictsProduct}: ${candidate.rowProductNames[item.id] ?? item.product!.id.value}',
              ),
          ],
        ],
        if (product != null) ...[
          Text(product.canonicalName),
          Text(
            '${s.productCategory}: ${product.category ?? s.categoryUncategorized}',
          ),
          Text(
            '${s.conflictsComparisonGroup}: ${product.comparisonKey ?? '—'}',
          ),
          if (product.packageValue != null)
            Text(
              _quantity(
                product.packageValue!,
                product.packageScale!,
                product.packageUnit!,
              ),
            ),
        ],
        if (alias != null) ...[
          Text(alias.normalizedName),
          Text(
            '${s.conflictsProduct}: ${candidate.productName ?? alias.productId.value}',
          ),
          Text(
            alias.isActive ? s.conflictsAliasActive : s.conflictsAliasInactive,
          ),
        ],
        if (branch != null) ...[
          Text(branch.name),
          if (branch.address != null) Text(branch.address!),
          if (branch.chain != null) Text(branch.chain!),
        ],
      ],
    );
  }
}

String _quantity(BigInt value, int scale, QuantityUnit unit) {
  final text = value.abs().toString().padLeft(scale + 1, '0');
  final number = scale == 0
      ? text
      : '${text.substring(0, text.length - scale)},${text.substring(text.length - scale)}';
  final label = switch (unit) {
    QuantityUnit.kg => 'kg',
    QuantityUnit.litre => 'l',
    QuantityUnit.piece => 'kpl',
    _ => '',
  };
  return '${value.isNegative ? '-' : ''}$number $label';
}

String _auditTime(BigInt milliseconds) {
  try {
    return DateTime.fromMillisecondsSinceEpoch(
      milliseconds.toInt(),
      isUtc: true,
    ).toIso8601String();
  } on ArgumentError {
    return milliseconds.toString();
  }
}
