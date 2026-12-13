part of 'repository.dart';

/// Storage-only protocol. These limits also bound work before any future
/// transport, authentication, or peer UI is enabled.
abstract final class ReceiptSyncLimits {
  static const protocolVersion = '2';
  static const maxBatchBytes = 4 * 1024 * 1024;
  static const maxBatchEvents = 128;
  static const maxStateBytes = 64 * 1024;
  static const maxOrigins = ReceiptBackupLimits.maxOrigins;
}

/// A rejected batch has no committed effects or acknowledgement. The sender
/// retains the incoming events. Valid concurrent candidates commit as conflicts.
final class SyncRejection implements Exception {
  SyncRejection(
    this.code, {
    Iterable<RevisionId> missing = const [],
    Iterable<SyncConflict> conflicts = const [],
  }) : missing = List.unmodifiable(missing),
       conflicts = List.unmodifiable(conflicts);
  final String code;
  final List<RevisionId> missing;
  final List<SyncConflict> conflicts;
  @override
  String toString() => 'SyncRejection($code)';
}

final class SyncConflict {
  const SyncConflict(
    this.kind,
    this.localEntityId,
    this.localRevision,
    this.incomingEntityId,
    this.incomingRevision, {
    this.aliasCollision = false,
  });
  final String kind;
  final DurableId localEntityId, incomingEntityId;
  final RevisionId localRevision, incomingRevision;
  final bool aliasCollision;
}

/// The digest binds the entire contiguous origin prefix, not just its last
/// event. It detects cloned/diverged histories even when a later event matches.
final class SyncCursor {
  const SyncCursor._(this.origin, this.sequence, this.historySha256);
  final DurableId origin;
  final BigInt sequence;
  final String historySha256;
  Map<String, Object?> _json() => {
    'origin': origin.value,
    'sequence': sequence.toString(),
    'history_sha256': historySha256,
  };
  static SyncCursor _decode(Object? value) {
    final map = _backupObject(value, ['origin', 'sequence', 'history_sha256']);
    final origin = DurableId.parse(_backupString(map['origin']));
    final sequence = _backupNumber(map['sequence']);
    final digest = _backupString(map['history_sha256']);
    _syncCheck(
      sequence < sqliteInt64Max && RegExp(r'^[0-9a-f]{64}$').hasMatch(digest),
      'invalidSyncState',
    );
    _syncCheck(
      sequence != BigInt.zero || digest == _syncSeed(origin),
      'invalidSyncState',
    );
    return SyncCursor._(origin, sequence, digest);
  }
}

final class SyncState {
  SyncState._(this.datasetId, this.deviceId, Iterable<SyncCursor> cursors)
    : cursors = Map.unmodifiable({for (final c in cursors) c.origin: c});
  final DurableId datasetId, deviceId;
  final Map<DurableId, SyncCursor> cursors;

  Uint8List toBytes() => utf8.encode(
    jsonEncode({
      'format': 'receipt_reader_sync_state',
      'protocol_version': ReceiptSyncLimits.protocolVersion,
      'dataset_id': datasetId.value,
      'device_id': deviceId.value,
      'cursors': _sortedCursors(cursors.values).map((c) => c._json()).toList(),
    }),
  );

  static SyncState decode(Uint8List bytes) => _decodeSync(() {
    _syncCheck(bytes.length <= ReceiptSyncLimits.maxStateBytes, 'syncTooLarge');
    final map = _backupObject(jsonDecode(utf8.decode(bytes)), [
      'format',
      'protocol_version',
      'dataset_id',
      'device_id',
      'cursors',
    ]);
    _syncCheck(
      map['format'] == 'receipt_reader_sync_state' &&
          map['protocol_version'] == ReceiptSyncLimits.protocolVersion,
      'unsupportedSync',
    );
    final cursors = _decodeCursors(map['cursors']);
    final device = DurableId.parse(_backupString(map['device_id']));
    _syncCheck(cursors.any((c) => c.origin == device), 'invalidSyncState');
    return SyncState._(
      DurableId.parse(_backupString(map['dataset_id'])),
      device,
      cursors,
    );
  });
}

/// Immutable, validated wire envelope. The digest is corruption detection;
/// authentication/encryption belongs to the later transport, not this codec.
final class SyncBatch {
  SyncBatch._(
    this.datasetId,
    this.senderDeviceId,
    this._base,
    this._events,
    this.hasMore,
  );
  final DurableId datasetId, senderDeviceId;
  final Map<DurableId, SyncCursor> _base;
  final List<_BackupEvent> _events;
  final bool hasMore;
  int get eventCount => _events.length;
  List<RevisionId> get revisions =>
      List.unmodifiable(_events.map((e) => e.revision));

  Uint8List toBytes() {
    final content = <String, Object?>{
      'dataset_id': datasetId.value,
      'sender_device_id': senderDeviceId.value,
      'base_cursors': _sortedCursors(_base.values)
          .map((c) => c._json())
          .toList(),
      'events': [
        for (final e in _events)
          {'canonical_event': e.canonical, 'event_sha256': _sha(e.canonical)},
      ],
      'has_more': hasMore,
    };
    return utf8.encode(
      jsonEncode({
        'format': 'receipt_reader_sync_batch',
        'protocol_version': ReceiptSyncLimits.protocolVersion,
        'content_sha256': _sha(jsonEncode(content)),
        'content': content,
      }),
    );
  }

  static SyncBatch decode(Uint8List bytes) => _decodeSync(() {
    _syncCheck(bytes.length <= ReceiptSyncLimits.maxBatchBytes, 'syncTooLarge');
    final root = _backupObject(jsonDecode(utf8.decode(bytes)), [
      'format',
      'protocol_version',
      'content_sha256',
      'content',
    ]);
    _syncCheck(
      root['format'] == 'receipt_reader_sync_batch' &&
          root['protocol_version'] == ReceiptSyncLimits.protocolVersion,
      'unsupportedSync',
    );
    final content = _backupObject(root['content'], [
      'dataset_id',
      'sender_device_id',
      'base_cursors',
      'events',
      'has_more',
    ]);
    _syncCheck(
      root['content_sha256'] == _sha(jsonEncode(content)),
      'syncChecksum',
    );
    final dataset = DurableId.parse(_backupString(content['dataset_id']));
    final sender = DurableId.parse(_backupString(content['sender_device_id']));
    final cursors = _decodeCursors(content['base_cursors']);
    final raw = content['events'];
    _syncCheck(
      raw is List &&
          raw.length <= ReceiptSyncLimits.maxBatchEvents &&
          content['has_more'] is bool,
      'invalidSyncBatch',
    );
    final events = [
      for (final entry in raw! as List) _BackupEvent.decode(entry, dataset),
    ];
    final base = {for (final c in cursors) c.origin: c};
    _validateSyncEvents(events, base);
    _syncCheck(
      events.isNotEmpty || content['has_more'] == false,
      'invalidSyncBatch',
    );
    return SyncBatch._(
      dataset,
      sender,
      Map.unmodifiable(base),
      List.unmodifiable(events),
      content['has_more']! as bool,
    );
  });
}

final class SyncApplyResult {
  const SyncApplyResult(
    this.appliedEvents,
    this.replayedEvents,
    this.state, {
    this.unresolvedCases = 0,
  });
  final int unresolvedCases;
  final int appliedEvents, replayedEvents;

  /// Acknowledgement returned only after the enclosing transaction commits.
  final SyncState state;
}

String _syncSeed(DurableId origin) =>
    _sha('receipt_reader_sync_prefix_v1:${origin.value}');
String _syncNext(String prefix, String eventDigest) =>
    _sha('$prefix:$eventDigest');
void _syncCheck(bool value, String code) {
  if (!value) throw SyncRejection(code);
}

T _decodeSync<T>(T Function() decode) {
  try {
    return decode();
  } on SyncRejection {
    rethrow;
  } catch (_) {
    throw SyncRejection('invalidSyncBatch');
  }
}

List<SyncCursor> _sortedCursors(Iterable<SyncCursor> cursors) =>
    cursors.toList()..sort((a, b) => a.origin.compareTo(b.origin));
List<SyncCursor> _decodeCursors(Object? raw) {
  _syncCheck(
    raw is List && raw.length <= ReceiptSyncLimits.maxOrigins,
    'invalidSyncState',
  );
  final cursors = (raw! as List).map(SyncCursor._decode).toList();
  _syncCheck(
    cursors.map((c) => c.origin).toSet().length == cursors.length,
    'invalidSyncState',
  );
  return cursors;
}

void _validateSyncEvents(
  List<_BackupEvent> events,
  Map<DurableId, SyncCursor> base,
) {
  final sequences = {for (final c in base.values) c.origin: c.sequence};
  final groups = <DurableId, List<_BackupEvent>>{};
  final origins = <DurableId>{};
  for (final event in events) {
    origins.add(event.revision.origin);
    _syncCheck(
      event.revision.sequence ==
          (sequences[event.revision.origin] ?? -BigInt.one) + BigInt.one,
      'syncSequenceGap',
    );
    sequences[event.revision.origin] = event.revision.sequence;
    groups.putIfAbsent(event.mutation, () => []).add(event);
    if (event.operation == 'resolution') {
      final record = _ResolutionRecord.decode(event.payload);
      _syncCheck(
        record.kind == event.kind &&
            record.id == event.id &&
            record.at == event.auditAt &&
            _sameHeads(record.heads, event.parents),
        'invalidSyncBatch',
      );
    } else if (event.kind == 'receipt') {
      if (event.operation == 'snapshot') {
        final document = ReceiptDocumentCodec.decode(event.payload);
        _syncCheck(
          document.snapshot.id == event.id &&
              document.review.reviewedAtMs == BigInt.from(event.auditAt) &&
              document.review.expectedHeads.length == event.parents.length &&
              document.review.expectedHeads.every(event.parents.contains),
          'invalidSyncBatch',
        );
      } else {
        final tombstone = ReceiptTombstoneCodec.decode(event.payload);
        _syncCheck(
          tombstone.receiptId == event.id &&
              event.parents.length == 1 &&
              event.parents.single == tombstone.expectedHead &&
              tombstone.deletedAtMs == BigInt.from(event.auditAt),
          'invalidSyncBatch',
        );
      }
    } else if (event.kind == 'product' || event.kind == 'alias') {
      final record = _CatalogRecord.decode(event.kind, event.payload);
      _syncCheck(
        record.id == event.id &&
            record.auditAt == event.auditAt &&
            (record.expectedHead == null
                ? event.parents.isEmpty
                : event.parents.length == 1 &&
                      event.parents.single == record.expectedHead),
        'invalidSyncBatch',
      );
    }
  }
  _syncCheck(
    origins.length == base.length && origins.every(base.containsKey),
    'invalidSyncBatch',
  );
  for (final group in groups.values) {
    final first = group.first;
    _syncCheck(group.length == first.count, 'syncIncompleteMutation');
    for (var i = 0; i < group.length; i++) {
      _syncCheck(
        group[i].index == i &&
            group[i].count == group.length &&
            group[i].revision.origin == first.revision.origin &&
            group[i].revision.sequence ==
                first.revision.sequence + BigInt.from(i),
        'syncIncompleteMutation',
      );
    }
  }
}

final class _SyncHistory {
  _SyncHistory(this.state, this.events, this.hashes);
  final SyncState state;
  final List<_BackupEvent> events;
  final Map<RevisionId, String> hashes;
  String hashAt(DurableId origin, BigInt sequence) => sequence == BigInt.zero
      ? _syncSeed(origin)
      : hashes[RevisionId(origin, sequence)]!;
}

extension ReceiptSync on ReceiptRepository {
  Future<void> adoptEmptySyncDataset({
    required DurableId expectedDataset,
    required DurableId expectedDevice,
    required DurableId phoneDataset,
  }) => _guard(
    () => _db.transaction(() async {
      final identity = await _identity();
      _syncCheck(
        identity.datasetId == expectedDataset &&
            identity.deviceId == expectedDevice &&
            identity.nextLocalSequence == BigInt.one &&
            (await _rows('SELECT 1 FROM change_log LIMIT 1')).isEmpty,
        'syncDatasetMismatch',
      );
      await _verifyIntegrity();
      await _db.customStatement(
        'UPDATE dataset_state SET dataset_id = ? WHERE singleton = 1',
        [phoneDataset.value],
      );
    }),
  );

  Future<SyncState> syncState() => _guard(
    () => _db.transaction(() async {
      await _checkBackupSize();
      await _verifyIntegrity();
      return (await _syncHistory()).state;
    }),
  );

  /// Export a dependency-ordered prefix, ending only at complete mutation and
  /// replacement boundaries. Calls are read-only; peer acknowledgements aren't
  /// persisted as trust or authorization by this storage-only API.
  Future<SyncBatch> exportSyncBatch(
    SyncState peer, {
    int maxEvents = ReceiptSyncLimits.maxBatchEvents,
    int maxBytes = ReceiptSyncLimits.maxBatchBytes,
  }) {
    if (maxEvents < 1 ||
        maxEvents > ReceiptSyncLimits.maxBatchEvents ||
        maxBytes < 1 ||
        maxBytes > ReceiptSyncLimits.maxBatchBytes) {
      throw ArgumentError('invalid_sync_page');
    }
    return _guard(
      () => _db.transaction(() async {
        await _checkBackupSize();
        await _verifyIntegrity();
        final history = await _syncHistory();
        _syncCheck(
          peer.datasetId == history.state.datasetId,
          'syncDatasetMismatch',
        );
        _syncCheck(
          peer.deviceId != history.state.deviceId,
          'syncDeviceIdentity',
        );
        for (final cursor in peer.cursors.values) {
          final local =
              history.state.cursors[cursor.origin]?.sequence ?? BigInt.zero;
          if (cursor.sequence <= local) {
            _syncCheck(
              history.hashAt(cursor.origin, cursor.sequence) ==
                  cursor.historySha256,
              'syncHistoryMismatch',
            );
          }
        }
        final remaining = history.events
            .where(
              (e) =>
                  e.revision.sequence >
                  (peer.cursors[e.revision.origin]?.sequence ?? BigInt.zero),
            )
            .toList();
        final positions = {
          for (var i = 0; i < remaining.length; i++) remaining[i].revision: i,
        };
        final ends = [for (var i = 0; i < remaining.length; i++) i];
        final mutationGroups = <DurableId, List<_BackupEvent>>{};
        final byOrigin = <DurableId, List<_BackupEvent>>{};
        for (final e in history.events) {
          mutationGroups.putIfAbsent(e.mutation, () => []).add(e);
          byOrigin.putIfAbsent(e.revision.origin, () => []).add(e);
        }
        void fence(Iterable<_BackupEvent> events, {bool strict = false}) {
          final members = events.toList();
          final indices = members
              .map((e) => positions[e.revision])
              .whereType<int>()
              .toList();
          _syncCheck(
            !strict || indices.isEmpty || indices.length == members.length,
            'syncCursorSplitsMutation',
          );
          if (indices.isEmpty) return;
          final end = indices.reduce((a, b) => a > b ? a : b);
          for (final index in indices) {
            if (ends[index] < end) ends[index] = end;
          }
        }

        for (final group in mutationGroups.values) {
          fence(group, strict: true);
        }
        // A valid alias handoff may interleave historical activations from
        // independent origins. Keep the unknown revisions for competing alias
        // identities together so each committed page has a valid final mapping.
        final aliasKeys = <String, List<_BackupEvent>>{};
        final resolutionGraph =
            history.events.any((e) => e.operation == 'resolution')
            ? await _buildConflictGraph()
            : null;
        for (final e in history.events.where((e) => e.kind == 'alias')) {
          final alias = e.operation == 'resolution'
              ? resolutionGraph!.values[e.revision]!.catalog!.alias!.alias
              : ProductAliasDocumentCodec.decode(e.payload).alias;
          aliasKeys
              .putIfAbsent(
                '${alias.storeId.value}:${alias.normalizedName}',
                () => [],
              )
              .add(e);
        }
        for (final group in aliasKeys.values) {
          if (group
                  .where((e) => positions.containsKey(e.revision))
                  .map((e) => e.id)
                  .toSet()
                  .length >
              1) {
            fence(group);
          }
        }
        // Replacement currently consists of two immutable mutations in one local
        // transaction. Conservatively fence a creation and the immediately next
        // deletion on that origin, even when those were independent operations.
        // An already acknowledged creation need not be resent for a later delete.
        for (final origin in byOrigin.values) {
          for (var i = 0; i + 1 < origin.length; i++) {
            final first = origin[i], next = origin[i + 1];
            if (first.kind == 'receipt' &&
                first.operation == 'snapshot' &&
                first.parents.isEmpty &&
                next.operation == 'tombstone') {
              fence([...mutationGroups[first.mutation]!, next]);
            }
          }
        }
        SyncBatch batch(int count) {
          final selected = remaining.take(count).toList();
          final base = <DurableId, SyncCursor>{};
          for (final e in selected) {
            base.putIfAbsent(e.revision.origin, () {
              final sequence = e.revision.sequence - BigInt.one;
              return SyncCursor._(
                e.revision.origin,
                sequence,
                history.hashAt(e.revision.origin, sequence),
              );
            });
          }
          return SyncBatch._(
            history.state.datasetId,
            history.state.deviceId,
            Map.unmodifiable(base),
            List.unmodifiable(selected),
            count < remaining.length,
          );
        }

        var accepted = 0, next = 0;
        while (next < remaining.length) {
          var end = ends[next];
          for (var i = next; i <= end; i++) {
            if (ends[i] > end) end = ends[i];
          }
          final count = end + 1;
          if (count > maxEvents || batch(count).toBytes().length > maxBytes) {
            break;
          }
          accepted = count;
          next = count;
        }
        _syncCheck(remaining.isEmpty || accepted > 0, 'syncBatchLimit');
        final result = batch(accepted);
        _syncCheck(result.toBytes().length <= maxBytes, 'syncBatchLimit');
        return result;
      }),
    );
  }

  Future<SyncApplyResult> applySyncBatch(SyncBatch batch) => _guard(
    () => _db.transaction(() async {
      await _checkBackupSize();
      await _verifyIntegrity();
      final history = await _syncHistory();
      final identity = await _identity();
      _syncCheck(batch.datasetId == identity.datasetId, 'syncDatasetMismatch');
      _syncCheck(
        batch.senderDeviceId != identity.deviceId,
        'syncDeviceIdentity',
      );
      // Exported and decoded envelopes share exactly the same validation path.
      _syncCheck(
        batch.toBytes().length <= ReceiptSyncLimits.maxBatchBytes,
        'syncTooLarge',
      );
      _decodeSync(() => _validateSyncEvents(batch._events, batch._base));
      final sequences = {
        for (final c in history.state.cursors.values) c.origin: c.sequence,
      };
      for (final base in batch._base.values) {
        final local = sequences[base.origin] ?? BigInt.zero;
        if (base.sequence > local) {
          throw SyncRejection(
            'syncMissingHistory',
            missing: [RevisionId(base.origin, local + BigInt.one)],
          );
        }
        _syncCheck(
          history.hashAt(base.origin, base.sequence) == base.historySha256,
          'syncHistoryMismatch',
        );
      }
      final known = {for (final e in history.events) e.revision: e};
      final mutations = history.events.map((e) => e.mutation).toSet();
      final incomingMutations = <DurableId>{};

      var applied = 0, replayed = 0;
      for (final event in batch._events) {
        final existing = known[event.revision];
        if (existing != null) {
          _syncCheck(
            existing.canonical == event.canonical,
            'syncEventIdentity',
          );
          replayed++;
          continue;
        }
        _syncCheck(event.revision.origin != identity.deviceId, 'syncOwnOrigin');
        _syncCheck(
          event.revision.sequence ==
              (sequences[event.revision.origin] ?? BigInt.zero) + BigInt.one,
          'syncSequenceGap',
        );
        if (incomingMutations.add(event.mutation)) {
          _syncCheck(
            !mutations.contains(event.mutation),
            'syncMutationIdentity',
          );
        }
        final missing = {
          ...event.parents,
          ...event.dependencies,
        }.where((r) => !known.containsKey(r)).toList();
        if (missing.isNotEmpty) {
          throw SyncRejection('syncMissingHistory', missing: missing);
        }
        for (final parent in event.parents) {
          _syncCheck(
            known[parent]!.kind == event.kind && known[parent]!.id == event.id,
            'invalidSyncBatch',
          );
        }
        await _appendEvent(
          identity,
          event.revision,
          event.kind,
          event.id,
          event.payload,
          event.mutation,
          event.index,
          event.count,
          event.auditAt,
          event.parents,
          event.dependencies,
          operation: event.operation,
        );
        known[event.revision] = event;
        sequences[event.revision.origin] = event.revision.sequence;
        applied++;
      }
      if (applied > 0) {
        await _materializeConflictGraph(await _buildConflictGraph());
      }
      await _checkBackupSize();
      await _verifyIntegrity();
      return SyncApplyResult(
        applied,
        replayed,
        (await _syncHistory()).state,
        unresolvedCases: (await conflictStatus()).cases,
      );
    }),
  );

  Future<_SyncHistory> _syncHistory() async {
    final identity = await _identity();
    final rows = await _orderedEvents(preferSameMutation: true);
    final events = <_BackupEvent>[];
    final prefixes = <DurableId, String>{};
    final hashes = <RevisionId, String>{};
    for (final row in rows) {
      final event = _BackupEvent.decode({
        'canonical_event': row['canonical_event'],
        'event_sha256': row['event_sha256'],
      }, identity.datasetId);
      final prefix = _syncNext(
        prefixes[event.revision.origin] ?? _syncSeed(event.revision.origin),
        row['event_sha256']! as String,
      );
      prefixes[event.revision.origin] = prefix;
      hashes[event.revision] = prefix;
      events.add(event);
    }
    final cursors = <SyncCursor>[];
    for (final row in await _rows('SELECT * FROM received_cursors')) {
      final origin = DurableId.parse(row['origin_device_id']! as String);
      cursors.add(
        SyncCursor._(
          origin,
          BigInt.from(row['committed_seq']! as int),
          prefixes[origin] ?? _syncSeed(origin),
        ),
      );
    }
    _syncCheck(cursors.length <= ReceiptSyncLimits.maxOrigins, 'syncTooLarge');
    return _SyncHistory(
      SyncState._(identity.datasetId, identity.deviceId, cursors),
      events,
      hashes,
    );
  }
}
