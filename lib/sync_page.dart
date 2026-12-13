import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'conflict_notice.dart';
import 'l10n/generated/app_localizations.dart';
import 'receipt_import.dart';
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
  final _scroll = ScrollController();
  LanSyncInfo? _info;
  List<String> _addresses = [];
  String? _address, _error, _message, _progress;
  bool _busy = false;
  Timer? _status;
  int _refresh = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _status = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_busy && (_info?.listening ?? false)) unawaited(_load());
    });
  }

  @override
  void dispose() {
    _status?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(widget.service.stopSync());
    _code.dispose();
    _scroll.dispose();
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
      final addresses = info.host && !info.listening
          ? await widget.service.syncAddresses()
          : _addresses;
      if (!mounted) return;
      setState(() {
        if (_info?.lastSuccess != info.lastSuccess) _refresh++;
        if (_info?.endpoint != info.endpoint) {
          _endpoint.text = info.endpoint ?? '';
        }
        _info = info;
        _addresses = addresses;
        if (!_addresses.contains(_address)) _address = _addresses.firstOrNull;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = AppLocalizations.of(context)!.lanVaultFailed);
      }
    }
  }

  String _failure(Object e) {
    final s = AppLocalizations.of(context)!;
    if (e is ReceiptImportException) return s.lanCameraFailed;
    return switch (e is LanFailure ? e.code : '') {
      'dataset' || 'datasetChanged' || 'identity' => s.lanDatasetFailed,
      'certificate' => s.lanCertificateFailed,
      'qr' => s.lanQrUnreadable,
      'qrFormat' => s.lanQrFormat,
      'expired' => s.lanExpiredPhone,
      'offer' || 'pending' => s.lanPairFailed,
      'vault' => s.lanVaultFailed,
      'endpoint' => s.lanEndpointFailed,
      'listen' => s.lanListenFailed,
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
            _progress = null;
            _refresh++;
          });
        }
      }
    }
  }

  Future<void> _pair(PairingOffer offer) async {
    setState(() => _progress = AppLocalizations.of(context)!.lanConnecting);
    // The button/scan is the explicit choice to trust this complete out-of-band
    // offer. The server certificate is checked before any secret is transmitted.
    await widget.service.pairSync(offer);
    if (!mounted) return;
    _code.clear();
    if (offer.acceptsImport) return _sync();
    setState(() => _message = AppLocalizations.of(context)!.lanPaired);
  }

  Future<void> _sync() async {
    setState(() => _progress = AppLocalizations.of(context)!.lanTransferring);
    final result = await widget.service.syncNow();
    if (!mounted) return;
    setState(
      () =>
          _message = AppLocalizations.of(context)!
              .lanResult(result.sent, result.received, result.conflicts),
    );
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
    final material = MaterialLocalizations.of(context);
    final last = info?.lastSuccess?.toLocal();
    final device = info?.remoteDevice?.split('-').first;
    final transferring = info?.transferring ?? false;
    final offer = info?.offer;
    final validOffer =
        offer != null && DateTime.now().millisecondsSinceEpoch < offer.expires;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(s.lanTitle)),
        bottomNavigationBar:
            _busy || transferring || _error != null || _message != null
            ? SafeArea(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .32,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_busy || transferring)
                          const LinearProgressIndicator(),
                        if (_error ??
                                _message ??
                                _progress ??
                                (transferring ? s.lanTransferring : null)
                            case final String status)
                          Text(
                            status,
                            key: Key(
                              _error != null ? 'lan-error' : 'lan-message',
                            ),
                            style: TextStyle(
                              color: _error == null
                                  ? null
                                  : Theme.of(context).colorScheme.error,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              )
            : null,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 700),
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(20),
                children: [
                  if (validOffer) ...[
                    Text(
                      offer.acceptsImport
                          ? s.lanImportNotice
                          : s.lanOfferNotice,
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        const frame = 12.0;
                        if (constraints.maxWidth <= 2 * frame) {
                          return const SizedBox.shrink();
                        }
                        final size = (MediaQuery.sizeOf(context).height * .68)
                            .clamp(280.0, 540.0)
                            .clamp(0.0, constraints.maxWidth - 2 * frame);
                        return Center(
                          child: RepaintBoundary(
                            key: const Key('lan-qr'),
                            child: ColoredBox(
                              color: const Color(0xff183c39),
                              child: Padding(
                                padding: const EdgeInsets.all(frame),
                                child: QrImageView(
                                  data: offer.encode(),
                                  size: size,
                                  padding: EdgeInsets.all(size * .06),
                                  backgroundColor: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ] else if (info != null && info.paired) ...[
                    Text(
                      device == null
                          ? s.lanPaired
                          : info.host
                          ? s.lanPairedPhone(device)
                          : s.lanPairedPc(device),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      last == null
                          ? s.lanNoSuccess
                          : s.lanLastSuccess(
                              '${material.formatCompactDate(last)} ${material.formatTimeOfDay(TimeOfDay.fromDateTime(last), alwaysUse24HourFormat: true)}',
                            ),
                    ),
                    if (info.lastResult case final result?
                        when _message == null)
                      Text(
                        s.lanResult(
                          result.sent,
                          result.received,
                          result.conflicts,
                        ),
                      ),
                    const SizedBox(height: 12),
                    Text(
                      info.host ? s.lanPairedHostHint : s.lanPairedPhoneHint,
                    ),
                  ] else ...[
                    Text(s.lanDisclosure),
                    const SizedBox(height: 12),
                    Text(s.lanSetup),
                  ],
                  if (!_busy && info == null && _error == null)
                    const LinearProgressIndicator(),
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
                    if (!info.paired) Text(s.lanUnpaired),
                    if (info.host) ...[
                      if (!info.paired) Text(s.lanHostNotice),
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
                              : (v) => setState(() {
                                  _address = v;
                                  _error = null;
                                }),
                        ),
                        if (_addresses.isEmpty) Text(s.lanNoAddress),
                        FilledButton(
                          key: const Key('lan-start'),
                          onPressed: !_busy && _address != null
                              ? () => _work(() async {
                                  final started = await widget.service
                                      .startSyncHost(_address!);
                                  if (!mounted) return;
                                  setState(() => _info = started);
                                  if (started.offer != null &&
                                      _scroll.hasClients) {
                                    _scroll.jumpTo(0);
                                  }
                                })
                              : null,
                          child: Text(info.paired ? s.lanStart : s.lanShowCode),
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
                        onPressed: _busy ? null : () => _work(_sync),
                        label: Text(s.lanSync),
                      ),
                    ] else if (info.pending) ...[
                      Text(s.lanPending),
                      FilledButton(
                        key: const Key('lan-retry-pair'),
                        onPressed: _busy
                            ? null
                            : () => _work(() async {
                                await widget.service.retrySyncPair();
                                if (mounted && info.pendingImport) {
                                  await _sync();
                                }
                              }),
                        child: Text(s.lanRetryPair),
                      ),
                    ] else ...[
                      FilledButton.icon(
                        key: const Key('lan-scan'),
                        icon: const Icon(Icons.qr_code_scanner),
                        onPressed: _busy
                            ? null
                            : () => _work(() async {
                                setState(() => _progress = s.lanReading);
                                final scanned = await widget.scan();
                                if (!mounted) return;
                                if (scanned == null) {
                                  setState(() => _message = s.lanScanCancelled);
                                  return;
                                }
                                await _pair(scanned);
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
