import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart'
    show formatCents, parseCents, receiptItemName;
import 'package:receipt_storage/receipt_storage.dart';

import 'app_version.dart';
import 'l10n/generated/app_localizations.dart';
import 'local_store.dart';
import 'receipt_format.dart';

enum DuplicateSaveAction { keepNew, discardNew, replace }

class DuplicateSaveChoice {
  const DuplicateSaveChoice.keepNew()
    : action = DuplicateSaveAction.keepNew,
      deletion = null;
  const DuplicateSaveChoice.discardNew()
    : action = DuplicateSaveAction.discardNew,
      deletion = null;
  DuplicateSaveChoice.replace(StoredReceipt old)
    : action = DuplicateSaveAction.replace,
      deletion =
          ReceiptDeletionChecks(
            document: old.document,
            expectedHead: old.revision,
            mutationId: DurableId.generate(),
            receiptReviewed: true,
          ).confirm(
            deletedAtMs: BigInt.from(
              DateTime.now().toUtc().millisecondsSinceEpoch,
            ),
            appVersion: receiptAppVersion,
          );
  final DuplicateSaveAction action;
  final ReviewedReceiptDeletion? deletion;
}

Future<List<StoredReceipt>> findDuplicateReceipts(
  LocalStore store,
  ReceiptSnapshot incoming,
) => _findOnDay(
  store,
  incoming.date,
  (saved) => receiptDuplicateReason(incoming, saved) != null,
);

Future<List<StoredReceipt>> _findOnDay(
  LocalStore store,
  StoredReceiptDate d,
  bool Function(ReceiptSnapshot) matchesHeader,
) async {
  final day = StoredReceiptDate.parse('${d.day}.${d.month}.${d.year}');
  final filter = HistoryFilter(fromDate: day, throughDate: day);
  final matches = <StoredReceipt>[];
  for (var offset = 0; ; offset += 200) {
    final page = await store.history(
      limit: 200,
      offset: offset,
      filter: filter,
    );
    matches.addAll(page.where((r) => matchesHeader(r.document.snapshot)));
    if (page.length < 200) break;
  }
  return List.unmodifiable(matches);
}

class EarlyDuplicateNotice extends StatefulWidget {
  const EarlyDuplicateNotice({
    super.key,
    required this.store,
    required this.date,
    required this.total,
    required this.branchId,
    required this.branchName,
  });

  final LocalStore store;
  final String date, total, branchName;
  final DurableId? branchId;

  @override
  State<EarlyDuplicateNotice> createState() => _EarlyDuplicateNoticeState();
}

class _EarlyDuplicateNoticeState extends State<EarlyDuplicateNotice> {
  Timer? _timer;
  int _generation = 0;
  List<StoredReceipt> _matches = const [];

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(EarlyDuplicateNotice oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.store != oldWidget.store ||
        widget.date != oldWidget.date ||
        widget.total != oldWidget.total ||
        widget.branchId != oldWidget.branchId ||
        widget.branchName != oldWidget.branchName) {
      _schedule();
    }
  }

  void _schedule() {
    _timer?.cancel();
    final generation = ++_generation;
    _matches = const [];
    final input = widget;
    final StoredReceiptDate date;
    try {
      date = StoredReceiptDate.parse(input.date);
    } on ReceiptDataException {
      return;
    }
    final total = parseCents(input.total);
    if (date.hour == null &&
        (total == null || input.branchName.trim().isEmpty)) {
      return;
    }
    _timer = Timer(const Duration(milliseconds: 300), () async {
      try {
        final matches = await _findOnDay(
          input.store,
          date,
          (saved) =>
              duplicateHeaderReason(
                date: date,
                branchName: input.branchName,
                branchId: input.branchId,
                totalCents: total,
                saved: saved,
              ) !=
              null,
        );
        if (mounted && generation == _generation && matches.isNotEmpty) {
          setState(() => _matches = matches);
        }
      } catch (_) {
        return;
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _compare() async {
    final strings = AppLocalizations.of(context)!;
    final matches = _matches;
    final input = widget;
    final discard = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                strings.duplicateTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(
                strings.duplicateIncoming,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (input.branchName.isNotEmpty) Text(input.branchName),
              Text(input.date),
              if (parseCents(input.total) case final amount?)
                Text('${formatCents(amount)} €'),
              for (final match in matches) ...[
                const Divider(),
                Text(
                  strings.duplicateExisting,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                _ReceiptSummary(match.document.snapshot),
              ],
              FilledButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(strings.duplicateContinue),
              ),
              TextButton(
                key: const Key('early-discard'),
                onPressed: () => Navigator.pop(context, true),
                child: Text(strings.duplicateDiscardNew),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted &&
        discard == true &&
        identical(matches, _matches) &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_matches.isEmpty) return const SizedBox.shrink();
    final strings = AppLocalizations.of(context)!;
    return Material(
      color: Theme.of(context).colorScheme.tertiaryContainer,
      child: SafeArea(
        top: false,
        bottom: false,
        child: TextButton.icon(
          key: const Key('early-duplicate'),
          onPressed: _compare,
          icon: const Icon(Icons.content_copy),
          label: Text('${strings.duplicateEarly} ${strings.duplicateCompare}'),
        ),
      ),
    );
  }
}

/// Normal saves with no candidate add no dialog or extra confirmation. Lookup
/// failure cannot silently bypass review. Corrections never warn about themselves.
Future<DuplicateSaveChoice?> chooseDuplicateSave(
  BuildContext context,
  LocalStore store,
  ReviewedReceipt incoming,
) async {
  if (incoming.document.review.expectedHeads.isNotEmpty) {
    return const DuplicateSaveChoice.keepNew();
  }
  List<StoredReceipt>? matches;
  try {
    matches = await findDuplicateReceipts(store, incoming.document.snapshot);
  } catch (_) {
    /* Retry in the dialog. */
  }
  if (!context.mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) {
    return null;
  }
  if (matches?.isEmpty ?? false) return const DuplicateSaveChoice.keepNew();
  return showDialog<DuplicateSaveChoice>(
    context: context,
    builder: (_) => _DuplicateDialog(
      store: store,
      incoming: incoming.document.snapshot,
      initial: matches,
    ),
  );
}

class _ReceiptSummary extends StatelessWidget {
  const _ReceiptSummary(this.receipt);
  final ReceiptSnapshot receipt;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(receipt.branch.name),
      Text(receiptDateText(receipt.date)),
      Text('${formatCents(receipt.totalCents)} €'),
      ExpansionTile(
        title: Text(
          AppLocalizations.of(context)!.duplicateItems(receipt.items.length),
        ),
        children: [
          for (final item in receipt.items)
            Text(
              '${receiptItemName(item.name)} · ${formatCents(item.cents)} €',
            ),
        ],
      ),
    ],
  );
}

class _DuplicateDialog extends StatefulWidget {
  const _DuplicateDialog({
    required this.store,
    required this.incoming,
    required this.initial,
  });
  final LocalStore store;
  final ReceiptSnapshot incoming;
  final List<StoredReceipt>? initial;
  @override
  State<_DuplicateDialog> createState() => _DuplicateDialogState();
}

class _DuplicateDialogState extends State<_DuplicateDialog> {
  late List<StoredReceipt>? _matches = widget.initial;
  bool _loading = false;
  Future<void> _retry() async {
    setState(() => _loading = true);
    try {
      final matches = await findDuplicateReceipts(
        widget.store,
        widget.incoming,
      );
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      if (matches.isEmpty) {
        Navigator.pop(context, const DuplicateSaveChoice.keepNew());
        return;
      }
      setState(() => _matches = matches);
    } catch (_) {
      if (mounted) setState(() => _matches = null);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(s.duplicateTitle),
      scrollable: true,
      content: SizedBox(
        width: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s.duplicateIncoming),
            _ReceiptSummary(widget.incoming),
            if (_loading) const LinearProgressIndicator(),
            if (_matches == null) ...[
              Text(s.duplicateLookupFailed),
              TextButton(
                key: const Key('duplicate-retry-lookup'),
                onPressed: _loading ? null : _retry,
                child: Text(s.retryAction),
              ),
            ] else ...[
              Text(s.duplicateHint),
              for (final old in _matches!)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(s.duplicateExisting),
                        _ReceiptSummary(old.document.snapshot),
                        Text(
                          receiptDuplicateReason(
                                    widget.incoming,
                                    old.document.snapshot,
                                  ) ==
                                  ReceiptDuplicateReason.sameMinute
                              ? s.duplicateSameMinute
                              : s.duplicateSameDay,
                        ),
                        OutlinedButton(
                          key: ValueKey(
                            'duplicate-replace-${old.document.snapshot.id.value}',
                          ),
                          onPressed:
                              _loading ||
                                  widget.store is! ReceiptReplacementStore
                              ? null
                              : () => Navigator.pop(
                                  context,
                                  DuplicateSaveChoice.replace(old),
                                ),
                          child: Text(s.duplicateReplace),
                        ),
                      ],
                    ),
                  ),
                ),
              Text(s.duplicateReplacementNotice),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('duplicate-cancel'),
          onPressed: () => Navigator.pop(context),
          child: Text(s.duplicateBack),
        ),
        if (_matches != null) ...[
          FilledButton(
            key: const Key('duplicate-discard-new'),
            onPressed: _loading
                ? null
                : () => Navigator.pop(
                    context,
                    const DuplicateSaveChoice.discardNew(),
                  ),
            child: Text(s.duplicateDiscardNew),
          ),
          TextButton(
            key: const Key('duplicate-keep-both'),
            onPressed: _loading
                ? null
                : () => Navigator.pop(
                    context,
                    const DuplicateSaveChoice.keepNew(),
                  ),
            child: Text(s.duplicateKeepBoth),
          ),
        ],
      ],
    );
  }
}
