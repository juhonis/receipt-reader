import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'conflict_notice.dart';
import 'l10n/generated/app_localizations.dart';
import 'sync_service.dart';
import 'sync/pairing_camera.dart';

class SyncPage extends StatefulWidget {
  const SyncPage({
    super.key,
    required this.service,
    this.conflictStore,
    this.scan = scanPairingOffer,
  });
  final LanSyncService service;
  final Object? conflictStore;
  final Future<PairingOffer?> Function() scan;
  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<SyncPage> with WidgetsBindingObserver {
  final _code = TextEditingController(), _endpoint = TextEditingController();
  LanSyncInfo? _info;
  List<String> _addresses = [];
  String? _address, _error, _message;
  bool _busy = false;
  Timer? _status;
  int _refresh = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _status = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!_busy && (_info?.listening ?? false)) unawaited(_load());
    });
  }

  @override
  void dispose() {
    _status?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(widget.service.stopSync());
    _code.dispose();
    _endpoint.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(
        widget.service.stopSync().then((_) {
          if (mounted) unawaited(_load());
        }),
      );
    }
  }

  Future<void> _load() async {
    try {
      final info = await widget.service.syncInfo();
      final addresses = info.host
          ? await widget.service.syncAddresses()
          : <String>[];
      if (!mounted) return;
      setState(() {
        _info = info;
        _refresh++;
        _addresses = addresses;
        if (!_addresses.contains(_address)) _address = _addresses.firstOrNull;
        if (_endpoint.text.isEmpty) _endpoint.text = info.endpoint ?? '';
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = AppLocalizations.of(context)!.lanVaultFailed);
      }
    }
  }

  String _failure(Object e) {
    final s = AppLocalizations.of(context)!;
    return switch (e is LanFailure ? e.code : '') {
      'dataset' || 'datasetChanged' || 'identity' => s.lanDatasetFailed,
      'certificate' => s.lanCertificateFailed,
      'expired' || 'offer' || 'qr' || 'pending' => s.lanPairFailed,
      'vault' => s.lanVaultFailed,
      'endpoint' => s.lanEndpointFailed,
      _ => s.lanNetworkFailed,
    };
  }

  Future<void> _work(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = _failure(e));
    } finally {
      if (mounted) {
        await _load();
        if (mounted) {
          setState(() {
            _busy = false;
            _refresh++;
          });
        }
      }
    }
  }

  Future<void> _pair(PairingOffer offer) async {
    // The button/scan is the explicit choice to trust this complete out-of-band
    // offer. The server certificate is checked before any secret is transmitted.
    await widget.service.pairSync(offer);
    _code.clear();
    if (mounted) {
      setState(() => _message = AppLocalizations.of(context)!.lanPaired);
    }
  }

  Future<void> _forget() async {
    final s = AppLocalizations.of(context)!;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.lanForget),
        content: Text(s.lanForgetNotice),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.cancelAction),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.lanForget),
          ),
        ],
      ),
    );
    if (approved == true && mounted) await _work(widget.service.forgetSyncPeer);
  }

  Future<void> _reset() async {
    final s = AppLocalizations.of(context)!;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.lanReset),
        content: Text(s.lanResetNotice),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.cancelAction),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.lanReset),
          ),
        ],
      ),
    );
    if (approved == true && mounted) await _work(widget.service.resetSyncTrust);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!, info = _info;
    final offer = info?.offer;
    final validOffer =
        offer != null && DateTime.now().millisecondsSinceEpoch < offer.expires;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(s.lanTitle)),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 700),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(s.lanDisclosure),
                  const SizedBox(height: 12),
                  Text(s.lanSetup),
                  if (_busy || info == null && _error == null)
                    const LinearProgressIndicator(),
                  if (_error != null)
                    Text(_error!, key: const Key('lan-error')),
                  if (_message != null)
                    Text(_message!, key: const Key('lan-message')),
                  if (info == null && !_busy)
                    TextButton(onPressed: _load, child: Text(s.retryAction)),
                  if (info == null && !_busy && _error != null)
                    TextButton(
                      key: const Key('lan-reset'),
                      onPressed: _reset,
                      child: Text(s.lanReset),
                    ),
                  if (info != null) ...[
                    const SizedBox(height: 16),
                    Text(info.paired ? s.lanPaired : s.lanUnpaired),
                    if (info.host) ...[
                      Text(s.lanHostNotice),
                      if (!info.listening) ...[
                        DropdownButtonFormField<String>(
                          key: const Key('lan-address'),
                          initialValue: _address,
                          decoration: InputDecoration(labelText: s.lanAddress),
                          isExpanded: true,
                          items: [
                            for (final address in _addresses)
                              DropdownMenuItem(
                                value: address,
                                child: Text(address),
                              ),
                          ],
                          onChanged: _busy
                              ? null
                              : (v) => setState(() => _address = v),
                        ),
                        if (_addresses.isEmpty) Text(s.lanNoAddress),
                        FilledButton(
                          key: const Key('lan-start'),
                          onPressed: !_busy && _address != null
                              ? () => _work(() async {
                                  final started = await widget.service
                                      .startSyncHost(_address!);
                                  if (mounted) setState(() => _info = started);
                                })
                              : null,
                          child: Text(s.lanStart),
                        ),
                      ] else ...[
                        SelectableText(info.endpoint ?? ''),
                        Text(s.lanListening),
                        TextButton(
                          key: const Key('lan-stop'),
                          onPressed: _busy
                              ? null
                              : () => _work(widget.service.stopSync),
                          child: Text(s.lanStop),
                        ),
                        if (validOffer) ...[
                          Text(s.lanOfferNotice),
                          Center(
                            child: ColoredBox(
                              color: Colors.white,
                              child: QrImageView(
                                data: offer.encode(),
                                size: 280,
                                backgroundColor: Colors.white,
                              ),
                            ),
                          ),
                          ExpansionTile(
                            title: Text(s.lanManualCode),
                            children: [
                              SelectableText(offer.encode()),
                              TextButton(
                                key: const Key('lan-copy'),
                                onPressed: () => Clipboard.setData(
                                  ClipboardData(text: offer.encode()),
                                ),
                                child: Text(s.lanCopy),
                              ),
                              SelectableText(offer.pin),
                            ],
                          ),
                        ] else if (!info.paired)
                          Text(s.lanExpired),
                      ],
                    ] else if (info.paired) ...[
                      TextField(
                        key: const Key('lan-endpoint'),
                        controller: _endpoint,
                        enabled: !_busy,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(labelText: s.lanEndpoint),
                      ),
                      TextButton(
                        key: const Key('lan-update-endpoint'),
                        onPressed: _busy
                            ? null
                            : () => _work(
                                () => widget.service.changeSyncEndpoint(
                                  _endpoint.text,
                                ),
                              ),
                        child: Text(s.lanUpdateEndpoint),
                      ),
                      FilledButton.icon(
                        key: const Key('lan-sync'),
                        icon: const Icon(Icons.sync),
                        onPressed: _busy
                            ? null
                            : () => _work(() async {
                                final result = await widget.service.syncNow();
                                if (mounted) {
                                  setState(
                                    () => _message = s.lanResult(
                                      result.sent,
                                      result.received,
                                      result.conflicts,
                                    ),
                                  );
                                }
                              }),
                        label: Text(s.lanSync),
                      ),
                    ] else if (info.pending) ...[
                      Text(s.lanPending),
                      FilledButton(
                        key: const Key('lan-retry-pair'),
                        onPressed: _busy
                            ? null
                            : () => _work(widget.service.retrySyncPair),
                        child: Text(s.lanRetryPair),
                      ),
                    ] else ...[
                      FilledButton.icon(
                        key: const Key('lan-scan'),
                        icon: const Icon(Icons.qr_code_scanner),
                        onPressed: _busy
                            ? null
                            : () => _work(() async {
                                final scanned = await widget.scan();
                                if (scanned != null) await _pair(scanned);
                              }),
                        label: Text(s.lanScan),
                      ),
                      TextField(
                        key: const Key('lan-code'),
                        controller: _code,
                        enabled: !_busy,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(labelText: s.lanManualCode),
                      ),
                      FilledButton(
                        key: const Key('lan-pair'),
                        onPressed: _busy
                            ? null
                            : () => _work(
                                () => _pair(
                                  PairingOffer.decode(_code.text.trim()),
                                ),
                              ),
                        child: Text(s.lanPair),
                      ),
                    ],
                    if (info.paired || info.pending)
                      TextButton(
                        key: const Key('lan-forget'),
                        onPressed: _busy ? null : _forget,
                        child: Text(s.lanForget),
                      ),
                  ],
                  ConflictNotice(
                    store: widget.conflictStore,
                    refreshToken: _refresh,
                    onChanged: () => setState(() => _refresh++),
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
