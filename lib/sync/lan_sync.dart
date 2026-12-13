import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_storage/receipt_storage.dart';

import 'sync_types.dart';
export 'sync_types.dart' show LanFailure;

String _randomSecret() => base64UrlEncode(
  List<int>.generate(32, (_) => Random.secure().nextInt(256)),
);
bool _equal(String a, String b) {
  var different = a.length ^ b.length;
  for (var i = 0; i < a.length; i++) {
    different |= a.codeUnitAt(i) ^ (i < b.length ? b.codeUnitAt(i) : 0);
  }
  return different == 0;
}

void _require(bool condition, String code) {
  if (!condition) throw LanFailure(code);
}

bool isLanAddress(String text, {bool loopback = false}) {
  final ip = InternetAddress.tryParse(text);
  if (ip == null || ip.type != InternetAddressType.IPv4 || ip.address != text) {
    return false;
  }
  final b = ip.rawAddress;
  return loopback && ip.isLoopback ||
      b[0] == 10 ||
      b[0] == 192 && b[1] == 168 ||
      b[0] == 172 && b[1] >= 16 && b[1] <= 31 ||
      b[0] == 169 && b[1] == 254;
}

Uri lanEndpoint(String text, {bool loopback = false}) {
  final uri = Uri.tryParse(text.trim());
  _require(
    uri != null &&
        uri.scheme == 'https' &&
        uri.userInfo.isEmpty &&
        uri.path.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        uri.port > 0 &&
        uri.port <= 65535 &&
        isLanAddress(uri.host, loopback: loopback),
    'endpoint',
  );
  return uri!;
}

class PairingOffer {
  PairingOffer(
    this.endpoint,
    this.pin,
    this.secret,
    this.expires,
    this.dataset,
    this.device, {
    this.acceptsImport = false,
  });
  final bool acceptsImport;
  final String endpoint, pin, secret;
  final int expires;
  final DurableId dataset, device;
  String encode() =>
      'receipt-sync:2:${base64UrlEncode(utf8.encode(jsonEncode({'endpoint': endpoint, 'pin': pin, 'secret': secret, 'expires': expires, 'dataset': dataset.value, 'device': device.value, if (acceptsImport) 'import': true})))}';
  static PairingOffer decode(String text, {bool loopback = false}) {
    try {
      _require(
        text.length <= 2048 && text.startsWith('receipt-sync:2:'),
        'offer',
      );
      final m = jsonDecode(
        utf8.decode(base64Url.decode(text.substring(15))),
      ) as Map<String, dynamic>;
      _require(
        (m.length == 6 || (m.length == 7 && m['import'] == true)) &&
            RegExp(r'^[0-9a-f]{64}$').hasMatch(m['pin'] as String) &&
            RegExp(r'^[A-Za-z0-9_-]{43}=$').hasMatch(m['secret'] as String),
        'offer',
      );
      lanEndpoint(m['endpoint'] as String, loopback: loopback);
      return PairingOffer(
        m['endpoint'],
        m['pin'],
        m['secret'],
        m['expires'] as int,
        DurableId.parse(m['dataset']),
        DurableId.parse(m['device']),
        acceptsImport: m['import'] == true,
      );
    } catch (_) {
      throw const LanFailure('offer');
    }
  }
}

class SyncBinding {
  SyncBinding(this.dataset, this.device);
  factory SyncBinding.from(SyncState state) =>
      SyncBinding(state.datasetId, state.deviceId);
  final DurableId dataset, device;
  bool active = true;
}

/// Every callback must check the binding inside the workspace operation queue.
class LanLocal {
  LanLocal({
    required this.current,
    required this.state,
    required this.export,
    required this.apply,
    this.adopt,
  });
  final Future<void> Function(SyncBinding, DurableId)? adopt;
  final Future<SyncBinding> Function() current;
  final Future<SyncState> Function(SyncBinding) state;
  final Future<SyncBatch> Function(SyncBinding, SyncState) export;
  final Future<SyncApplyResult> Function(SyncBinding, SyncBatch) apply;
}

class LanSyncInfo {
  const LanSyncInfo({
    required this.host,
    this.endpoint,
    this.paired = false,
    this.listening = false,
    this.pending = false,
    this.pendingImport = false,
    this.offer,
    this.remoteDevice,
    this.lastSuccess,
    this.lastResult,
    this.transferring = false,
  });
  final DateTime? lastSuccess;
  final LanSyncResult? lastResult;
  final bool transferring;
  final bool host, paired, listening, pending, pendingImport;
  final String? endpoint, remoteDevice;
  final PairingOffer? offer;
}

class LanSyncResult {
  const LanSyncResult(this.sent, this.received, this.conflicts);
  final int sent, received, conflicts;
}

const _completionHeader = 'x-receipt-completion';

Map<String, dynamic> _makeTls(Object? _) {
  final pair = CryptoUtils.generateRSAKeyPair(keySize: 2048);
  final private = pair.privateKey as RSAPrivateKey,
      public = pair.publicKey as RSAPublicKey;
  final csr = X509Utils.generateRsaCsrPem(
    {'CN': 'Receipt Reader local sync'},
    private,
    public,
  );
  final cert = X509Utils.generateSelfSignedCertificate(
    private,
    csr,
    3650,
    notBefore: DateTime.now().toUtc().subtract(const Duration(days: 1)),
  );
  final der = base64.decode(cert.replaceAll(RegExp(r'-----[^-]+-----|\s'), ''));
  return {
    'cert': cert,
    'key': CryptoUtils.encodeRSAPrivateKeyToPem(private),
    'pin': sha256.convert(der).toString(),
  };
}

class LanSyncEngine {
  LanSyncEngine({
    required this.local,
    required this.vault,
    required this.host,
    this.allowLoopback = false,
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;
  final LanLocal local;
  final SyncVault vault;
  final bool host, allowLoopback;
  final DateTime Function() clock;
  HttpServer? _server;
  HttpClient? _client;
  PairingOffer? _offer;
  SyncBinding? _binding;
  SyncBinding? _operationBinding;
  String? _endpoint;
  bool _working = false, _requestActive = false;
  int _badPairs = 0;
  DateTime? _lastActivity;
  LanSyncResult? _exchange;
  bool _exportFinished = false, _applyFinished = false;

  /// Rejection diagnostics contain codes only, never request values.
  String? lastFailureCode;
  Future<void> _tail = Future.value();
  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<LanSyncInfo> info() => _serial(() async => _info(await vault.read()));

  LanSyncInfo _info(Map<String, dynamic> v) {
    final p = v['peer'] as Map?, last = p?['success'] as Map?;
    return LanSyncInfo(
      lastSuccess: last == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(last['time']),
      lastResult: last == null
          ? null
          : LanSyncResult(last['sent'], last['received'], last['conflicts']),
      transferring:
          _lastActivity != null &&
          clock().difference(_lastActivity!) < const Duration(seconds: 60),
      host: host,
      paired: p != null,
      pending: v['pending'] != null,
      pendingImport: v['pending']?['import'] == true,
      endpoint: _server != null ? _endpoint : p?['endpoint'] as String?,
      listening: _server != null,
      remoteDevice: p?['remote'] as String?,
      offer: _offer,
    );
  }

  Future<void> _record(SyncBinding binding, Map peer, LanSyncResult result) =>
      _serial(() async {
        final value = await vault.read();
        final current = value['peer'] as Map?;
        _require(
          binding.active &&
              current != null &&
              current['token'] == peer['token'],
          'stopped',
        );
        _checkLocal(current!, binding);
        current['success'] = {
          'time': clock().millisecondsSinceEpoch,
          'sent': result.sent,
          'received': result.received,
          'conflicts': result.conflicts,
        };
        await vault.write(value);
      });
  Future<List<String>> addresses() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    final virtual = RegExp(
      'vpn|lynx|virtual|vethernet|tunnel|wireguard',
      caseSensitive: false,
    );
    final candidates = [
      for (final network in interfaces)
        for (final address in network.addresses)
          if (isLanAddress(address.address))
            (
              address.address,
              address.isLinkLocal
                  ? 2
                  : virtual.hasMatch(network.name)
                  ? 1
                  : 0,
            ),
    ]..sort((left, right) => left.$2.compareTo(right.$2));
    return candidates.map((entry) => entry.$1).toSet().toList();
  }

  Future<HttpServer> _listen(
    String address,
    int port,
    SecurityContext context, {
    int? pairedPort,
  }) async {
    for (final candidate in {
      if (port == 45443 && pairedPort != null) pairedPort,
      port,
      if (port == 45443) ...[45444, 45445, 0],
    }) {
      try {
        return await HttpServer.bindSecure(
          address,
          candidate,
          context,
          shared: false,
        );
      } on SocketException catch (error) {
        if (candidate == 0 ||
            !const {10048, 98, 48}.contains(error.osError?.errorCode)) {
          throw const LanFailure('listen');
        }
      }
    }
    throw const LanFailure('listen');
  }

  Future<LanSyncInfo> start(String address, {int port = 0}) async {
    _require(
      host && isLanAddress(address, loopback: allowLoopback),
      'endpoint',
    );
    await stop();
    return _serial(() async {
      final v = await vault.read();
      _binding = await local.current();
      if (v['peer'] case final Map peer) {
        _checkLocal(peer, _binding!);
      }
      if (v['tls'] == null) {
        v['tls'] = await Isolate.run(() => _makeTls(null));
        await vault.write(v);
      }
      final tls = v['tls'] as Map;
      final context = SecurityContext(withTrustedRoots: false)
        ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2
        ..useCertificateChainBytes(utf8.encode(tls['cert'] as String))
        ..usePrivateKeyBytes(utf8.encode(tls['key'] as String));
      _require(_binding!.active, 'stopped');
      final acceptsImport =
          v['peer'] == null &&
          local.adopt != null &&
          (await local.state(_binding!)).cursors.values
              .every((cursor) => cursor.sequence == BigInt.zero);
      _require(_binding!.active, 'stopped');
      final peer = v['peer'] as Map?;
      final server = await _listen(
        address,
        port,
        context,
        pairedPort: peer == null
            ? null
            : lanEndpoint(peer['endpoint'], loopback: allowLoopback).port,
      );
      final endpoint = 'https://$address:${server.port}';
      if (_binding!.active && peer != null && peer['endpoint'] != endpoint) {
        try {
          peer['endpoint'] = endpoint;
          await vault.write(v);
        } catch (_) {
          await server.close(force: true);
          rethrow;
        }
      }
      if (!_binding!.active) {
        await server.close(force: true);
        throw const LanFailure('stopped');
      }
      _server = server;
      server.idleTimeout = const Duration(seconds: 15);
      _endpoint = endpoint;
      _offer = v['peer'] == null
          ? PairingOffer(
              endpoint,
              tls['pin'],
              _randomSecret(),
              clock().millisecondsSinceEpoch + 5 * 60 * 1000,
              _binding!.dataset,
              _binding!.device,
              acceptsImport: acceptsImport,
            )
          : null;
      _badPairs = 0;
      server.listen((r) => unawaited(_handle(r)), onError: (Object _) {});
      return _info(v);
    });
  }

  void _checkLocal(Map peer, SyncBinding binding) => _require(
    peer['dataset'] == binding.dataset.value &&
        peer['local'] == binding.device.value,
    'datasetChanged',
  );
  Future<void> stop() async {
    _lastActivity = null;
    _exchange = null;
    _binding?.active = false;
    _operationBinding?.active = false;
    _client?.close(force: true);
    _client = null;
    final server = _server;
    _server = null;
    _offer = null;
    await server?.close(force: true);
  }

  Future<void> forget() async {
    await stop();
    await _serial(() async {
      final v = await vault.read();
      v.remove('peer');
      v.remove('pending');
      await vault.write(v);
    });
  }

  Future<void> resetTrust() async {
    await stop();
    await _serial(() => vault.write({}));
  }

  Future<void> changeEndpoint(String endpoint) => _serial(() async {
    _require(!host && !_working, 'busy');
    final uri = lanEndpoint(endpoint, loopback: allowLoopback),
        v = await vault.read();
    _require(v['peer'] != null, 'unpaired');
    (v['peer'] as Map)['endpoint'] = uri.toString();
    await vault.write(v);
  });
  Future<void> pair(PairingOffer offer) async {
    _require(!host && !_working, 'busy');
    _working = true;
    try {
      final binding = await local.current();
      _operationBinding = binding;
      _require(
        (binding.dataset == offer.dataset || offer.acceptsImport) &&
            binding.device != offer.device,
        'dataset',
      );
      final pending = await _serial(() async {
        final v = await vault.read();
        _require(v['peer'] == null, 'paired');
        if (v['pending'] == null) {
          _require(clock().millisecondsSinceEpoch < offer.expires, 'expired');
          v['pending'] = {
            'offer': offer.encode(),
            if (offer.acceptsImport) 'import': true,
            'credential': _randomSecret(),
            'local': binding.device.value,
          };
          await vault.write(v);
        }
        final p = v['pending'] as Map;
        _require(
          p['offer'] == offer.encode() && p['local'] == binding.device.value,
          'pending',
        );
        return Map<String, dynamic>.from(p);
      });
      final peer = {
        'endpoint': offer.endpoint,
        'pin': offer.pin,
        'token': pending['credential'],
        'dataset': binding.dataset.value,
        'local': binding.device.value,
        'remote': offer.device.value,
      };
      _require(binding.active, 'stopped');
      final wire = _Wire(peer, allowLoopback: allowLoopback);
      _client = wire.client;
      try {
        final bytes = await wire.request(
          'pair',
          jsonEncode({
            'offer': offer.secret,
            'dataset': binding.dataset.value,
            'device': binding.device.value,
            'credential': pending['credential'],
          }),
          maxResponse: ReceiptSyncLimits.maxStateBytes,
          auth: false,
        );
        final state = SyncState.decode(bytes);
        _checkRemote(state, peer);
        await local.state(binding); // Refuse a restore/switch during pairing.
        await _serial(() async {
          final v = await vault.read();
          _require(
            (v['pending'] as Map?)?['credential'] == pending['credential'],
            'pending',
          );
          v['peer'] = peer;
          v.remove('pending');
          await vault.write(v);
        });
      } finally {
        wire.close();
        _client = null;
      }
    } finally {
      _working = false;
      _operationBinding = null;
    }
  }

  Future<void> retryPair() async {
    final v = await _serial(vault.read), p = v['pending'] as Map?;
    _require(p != null, 'unpaired');
    await pair(PairingOffer.decode(p!['offer'], loopback: allowLoopback));
  }

  void _checkRemote(SyncState state, Map peer) => _require(
    state.datasetId.value == peer['dataset'] &&
        state.deviceId.value == peer['remote'],
    'identity',
  );

  Future<LanSyncResult> sync() async {
    _require(!host && !_working, 'busy');
    _working = true;
    try {
      final peer = (await _serial(vault.read))['peer'] as Map?;
      _require(peer != null, 'unpaired');
      final binding = await local.current();
      _checkLocal(peer!, binding);
      _operationBinding = binding;
      final wire = _Wire(peer, allowLoopback: allowLoopback);
      _client = wire.client;
      var sent = 0, received = 0, conflicts = 0;
      try {
        for (var i = 0; i < 512; i++) {
          var state = await local.state(binding);
          final incoming = SyncBatch.decode(
            await wire.request(
              'export',
              utf8.decode(state.toBytes()),
              begin: i == 0,
              maxResponse: ReceiptSyncLimits.maxBatchBytes,
            ),
          );
          _require(
            incoming.senderDeviceId.value == peer['remote'] &&
                incoming.datasetId == binding.dataset,
            'identity',
          );
          final applied = await local.apply(binding, incoming);
          received += applied.appliedEvents;
          conflicts = applied.unresolvedCases;
          final remote = SyncState.decode(
            await wire.request(
              'state',
              null,
              maxResponse: ReceiptSyncLimits.maxStateBytes,
            ),
          );
          _checkRemote(remote, peer);
          final outgoing = await local.export(binding, remote);
          final ack = SyncState.decode(
            await wire.request(
              'apply',
              utf8.decode(outgoing.toBytes()),
              maxResponse: ReceiptSyncLimits.maxStateBytes,
            ),
          );
          _checkRemote(ack, peer);
          sent += outgoing.eventCount;
          state = await local.state(binding);
          if (!incoming.hasMore &&
              !outgoing.hasMore &&
              _sameCursors(state, ack)) {
            if (wire.supportsCompletion) {
              final confirmed = SyncState.decode(
                await wire.request(
                  'complete',
                  utf8.decode(state.toBytes()),
                  maxResponse: ReceiptSyncLimits.maxStateBytes,
                ),
              );
              _checkRemote(confirmed, peer);
              _require(_sameCursors(state, confirmed), 'history');
            }
            final result = LanSyncResult(sent, received, conflicts);
            await _record(binding, peer, result);
            return result;
          }
        }
        throw const LanFailure('limit');
      } finally {
        wire.close();
        _client = null;
      }
    } on LanFailure {
      rethrow;
    } on SyncRejection {
      throw const LanFailure('history');
    } on StorageFailure {
      throw const LanFailure('storage');
    } catch (_) {
      throw const LanFailure('network');
    } finally {
      _working = false;
      _operationBinding = null;
    }
  }

  Future<void> _handle(HttpRequest request) async {
    request.response.persistentConnection = false;
    if (_requestActive || _server == null) {
      request.response.statusCode = 503;
      await request.response.close();
      return;
    }
    _requestActive = true;
    var authenticated = false;
    try {
      _require(
        request.uri.query.isEmpty &&
            request.uri.fragment.isEmpty &&
            request.headers.value(HttpHeaders.contentEncodingHeader) == null,
        'request',
      );
      final path = request.uri.path;
      final isPair = path == '/pair';
      _require(
        (path == '/state'
                ? request.method == 'GET'
                : request.method == 'POST') &&
            [
              '/state',
              '/pair',
              '/export',
              '/apply',
              '/complete',
            ].contains(path),
        'request',
      );
      var binding = _binding!;
      final current = await local.current();
      _require(
        binding.active &&
            current.dataset == binding.dataset &&
            current.device == binding.device,
        'datasetChanged',
      );
      final peer = (await _serial(vault.read))['peer'] as Map?;
      if (!isPair) {
        _require(peer != null, 'unauthorized');
        _checkLocal(peer!, binding);
        _require(
          _equal(
                request.headers.value(HttpHeaders.authorizationHeader) ?? '',
                'Bearer ${peer['token']}',
              ) &&
              request.headers.value('x-receipt-dataset') ==
                  binding.dataset.value &&
              request.headers.value('x-receipt-device') == peer['remote'],
          'unauthorized',
        );
        authenticated = true;
        if (path == '/export' &&
            request.headers.value(_completionHeader) == 'begin') {
          _exchange = const LanSyncResult(0, 0, 0);
          request.response.headers.set(_completionHeader, '1');
        }
        if (_exchange != null) _lastActivity = clock();
      }
      final bytes = await _readBounded(
        request,
        path == '/apply'
            ? ReceiptSyncLimits.maxBatchBytes
            : path == '/export' || path == '/complete'
            ? ReceiptSyncLimits.maxStateBytes
            : 4096,
      );
      Uint8List response;
      if (isPair) {
        final m = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
        final dataset = DurableId.parse(m['dataset']);
        _require(
          m.length == 4 &&
              DurableId.parse(m['device']) != binding.device &&
              RegExp(r'^[A-Za-z0-9_-]{43}=$').hasMatch(m['credential']),
          'pair',
        );
        if (peer != null) {
          _require(dataset == binding.dataset, 'dataset');
          _checkLocal(peer, binding);
          _require(
            _equal(peer['token'], m['credential']) &&
                peer['remote'] == m['device'],
            'paired',
          );
        } else {
          final offer = _offer;
          _require(
            offer != null &&
                _badPairs < 10 &&
                clock().millisecondsSinceEpoch < offer.expires &&
                _equal(m['offer'] as String, offer.secret),
            'expired',
          );
          await _serial(() async {
            _require(binding.active, 'stopped');
            final v = await vault.read();
            _require(v['peer'] == null, 'paired');
            _require(binding.active, 'stopped');
            if (dataset != binding.dataset) {
              _require(offer!.acceptsImport && local.adopt != null, 'dataset');
              await local.adopt!(binding, dataset);
              _require(binding.active, 'stopped');
              binding.active = false;
              binding = SyncBinding(dataset, binding.device);
              _binding = binding;
            }
            v['peer'] = {
              'token': m['credential'],
              'dataset': binding.dataset.value,
              'local': binding.device.value,
              'remote': m['device'],
              'endpoint': offer!.endpoint,
            };
            await vault.write(v);
          });
          _offer = null;
        }
        response = (await local.state(binding)).toBytes();
      } else if (path == '/state') {
        response = (await local.state(binding)).toBytes();
      } else if (path == '/export' || path == '/complete') {
        final state = SyncState.decode(bytes);
        _require(
          state.deviceId.value == peer!['remote'] &&
              state.datasetId == binding.dataset,
          'identity',
        );
        final exchange = _exchange;
        if (path == '/complete') {
          final current = await local.state(binding);
          _require(
            exchange != null &&
                _exportFinished &&
                _applyFinished &&
                _sameCursors(state, current),
            'history',
          );
          await _record(binding, peer, exchange!);
          _exchange = null;
          _lastActivity = null;
          response = current.toBytes();
        } else {
          final batch = await local.export(binding, state);
          _exportFinished = !batch.hasMore;
          _applyFinished = false;
          if (exchange != null && binding.active) {
            _exchange = LanSyncResult(
              exchange.sent + batch.eventCount,
              exchange.received,
              exchange.conflicts,
            );
          }
          response = batch.toBytes();
        }
      } else {
        final batch = SyncBatch.decode(bytes);
        _require(
          batch.senderDeviceId.value == peer!['remote'] &&
              batch.datasetId == binding.dataset,
          'identity',
        );
        final applied = await local.apply(binding, batch);
        _applyFinished = !batch.hasMore;
        if (_exchange case final exchange?) {
          _exchange = LanSyncResult(
            exchange.sent,
            exchange.received + applied.appliedEvents,
            applied.unresolvedCases,
          );
        }
        response = applied.state.toBytes();
      }
      request.response.headers.contentType = ContentType.json;
      request.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      request.response.add(response);
    } catch (error) {
      if (authenticated) {
        _exchange = null;
        _lastActivity = null;
      }
      lastFailureCode = error is LanFailure
          ? error.code
          : error is StorageFailure
          ? error.code
          : error.runtimeType.toString();
      if (request.uri.path == '/pair') _badPairs++;
      request.response.statusCode = 403;
      request.response.write('{"error":"sync_refused"}');
    } finally {
      try {
        await request.response.close().timeout(const Duration(seconds: 15));
      } catch (_) {}
      _requestActive = false;
    }
  }
}

bool _sameCursors(SyncState a, SyncState b) {
  final origins = {...a.cursors.keys, ...b.cursors.keys};
  return origins.every(
    (id) =>
        (a.cursors[id]?.sequence ?? BigInt.zero) ==
            (b.cursors[id]?.sequence ?? BigInt.zero) &&
        ((a.cursors[id]?.sequence ?? BigInt.zero) == BigInt.zero ||
            a.cursors[id]?.historySha256 == b.cursors[id]?.historySha256),
  );
}

Future<Uint8List> _readBounded(Stream<List<int>> stream, int limit) async {
  final bytes = BytesBuilder(copy: false);
  final iterator = StreamIterator(stream), watch = Stopwatch()..start();
  try {
    while (await iterator.moveNext().timeout(
      const Duration(seconds: 30) - watch.elapsed,
    )) {
      final chunk = iterator.current;
      _require(bytes.length + chunk.length <= limit, 'size');
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  } finally {
    await iterator.cancel();
  }
}

class _Wire {
  _Wire(this.peer, {required bool allowLoopback})
    : endpoint = lanEndpoint(peer['endpoint'], loopback: allowLoopback),
      client = HttpClient(context: SecurityContext(withTrustedRoots: false)) {
    client.connectionTimeout = const Duration(seconds: 8);
    client.findProxy = (_) => 'DIRECT';
    client.badCertificateCallback = (cert, _, _) =>
        _equal(sha256.convert(cert.der).toString(), peer['pin'] as String);
  }
  final Map peer;
  final Uri endpoint;
  final HttpClient client;
  bool supportsCompletion = false;
  Future<Uint8List> request(
    String path,
    String? body, {
    required int maxResponse,
    bool auth = true,
    bool begin = false,
  }) async {
    try {
      final request = await client
          .openUrl(
            body == null ? 'GET' : 'POST',
            endpoint.replace(path: '/$path'),
          )
          .timeout(const Duration(seconds: 10));
      request.followRedirects = false;
      if (begin) request.headers.set(_completionHeader, 'begin');
      if (auth) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${peer['token']}',
        );
        request.headers.set('x-receipt-dataset', peer['dataset']);
        request.headers.set('x-receipt-device', peer['local']);
      }
      request.headers.contentType = ContentType.json;
      if (body != null) request.add(utf8.encode(body));
      final response = await request.close().timeout(
        const Duration(seconds: 60),
      );
      _require(response.statusCode == 200, 'refused');
      if (begin) {
        supportsCompletion = response.headers.value(_completionHeader) == '1';
      }
      return await _readBounded(response, maxResponse);
    } on HandshakeException {
      throw const LanFailure('certificate');
    } on LanFailure {
      rethrow;
    } catch (_) {
      throw const LanFailure('network');
    }
  }

  void close() => client.close(force: true);
}
