import 'package:material_ui/material_ui.dart';
import 'package:receipt_storage/receipt_storage.dart';

import 'conflict_service.dart';
import 'conflicts_page.dart';
import 'l10n/generated/app_localizations.dart';

class ConflictNotice extends StatefulWidget {
  const ConflictNotice({
    super.key,
    required this.store,
    this.refreshToken,
    required this.onChanged,
  });
  final Object? store;
  final Object? refreshToken;
  final VoidCallback onChanged;
  @override
  State<ConflictNotice> createState() => _ConflictNoticeState();
}

class _ConflictNoticeState extends State<ConflictNotice> {
  Future<ConflictStatus>? _status;
  void _load() {
    _status = widget.store is ConflictService
        ? (widget.store! as ConflictService).conflictStatus()
        : null;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ConflictNotice oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.store != oldWidget.store ||
        widget.refreshToken != oldWidget.refreshToken) {
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_status == null) return const SizedBox.shrink();
    final s = AppLocalizations.of(context)!;
    return FutureBuilder<ConflictStatus>(
      future: _status,
      builder: (context, result) {
        if (result.hasError) {
          return TextButton(
            onPressed: () => setState(_load),
            child: Text(s.conflictsLoadFailed),
          );
        }
        final value = result.data;
        if (value == null || value.cases == 0 && value.omittedReceipts == 0) {
          return const SizedBox.shrink();
        }
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.conflictsSummary(value.cases, value.omittedReceipts),
                  key: const Key('conflict-notice'),
                ),
                TextButton.icon(
                  key: const Key('open-conflicts'),
                  icon: const Icon(Icons.compare_arrows),
                  label: Text(s.conflictsTitle),
                  onPressed: () async {
                    await Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => ConflictsPage(
                          service: widget.store! as ConflictService,
                        ),
                      ),
                    );
                    if (mounted) {
                      setState(_load);
                      widget.onChanged();
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
