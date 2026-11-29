part of 'repository.dart';

final class ConflictEntityHeads {
  ConflictEntityHeads(this.kind, this.id, Iterable<RevisionId> heads)
    : heads = List.unmodifiable(heads.toList()..sort());
  final String kind;
  final DurableId id;
  final List<RevisionId> heads;
}

/// Display data only. A local write rechecks the complete current head set.
final class ConflictCandidate {
  const ConflictCandidate({
    required this.kind,
    required this.id,
    required this.revision,
    required this.auditAtMs,
    this.receipt,
    this.deleted = false,
    this.product,
    this.alias,
    this.branch,
    this.storeName,
    this.productName,
    this.rowProductNames = const {},
  });
  final String kind;
  final DurableId id;
  final RevisionId revision;
  final BigInt auditAtMs;
  final ReceiptDocument? receipt;
  final bool deleted;
  final ProductDocument? product;
  final ProductAliasDocument? alias;
  final ReceiptBranch? branch;
  final String? storeName, productName;
  final Map<DurableId, String> rowProductNames;
}

final class ConflictCase {
  ConflictCase({
    required this.key,
    required this.kind,
    required Iterable<ConflictEntityHeads> entities,
    required Iterable<ConflictCandidate> candidates,
    this.aliasCollision = false,
  }) : entities = List.unmodifiable(entities),
       candidates = List.unmodifiable(candidates);
  final String key, kind;
  final List<ConflictEntityHeads> entities;
  final List<ConflictCandidate> candidates;
  final bool aliasCollision;
}

final class ConflictStatus {
  const ConflictStatus(this.cases, this.omittedReceipts);
  final int cases, omittedReceipts;
}

final class ConflictOverview {
  ConflictOverview(this.status, Iterable<ConflictCase> cases)
    : cases = List.unmodifiable(cases);
  final ConflictStatus status;
  final List<ConflictCase> cases;
}

/// An explicit choice between existing reviewed candidates; this does not
/// manufacture a new OCR approval or relabel an OCR receipt as manual.
final class ConflictChoiceChecks {
  ConflictChoiceChecks({
    required this.conflict,
    required this.selected,
    required this.reviewed,
    this.deleteReceipt = false,
    DurableId? mutationId,
  }) : mutationId = mutationId ?? DurableId.generate();
  final ConflictCase conflict;
  final RevisionId selected;
  final bool reviewed, deleteReceipt;
  final DurableId mutationId;
  ReviewedConflictChoice confirm({
    required BigInt reviewedAtMs,
    required String appVersion,
  }) {
    _check(
      reviewed && conflict.candidates.any((c) => c.revision == selected),
      'uncheckedConflict',
    );
    _check(
      !deleteReceipt || conflict.kind == 'receipt',
      'invalidConflictChoice',
    );
    final at = checkedInt64(
      reviewedAtMs,
      'conflict.reviewedAt',
      nonnegative: true,
    ).toInt();
    _check(
      appVersion.trim() == appVersion &&
          appVersion.isNotEmpty &&
          appVersion.length <= 200 &&
          !RegExp(r'[\x00-\x1f]').hasMatch(appVersion),
      'invalidConflictChoice',
    );
    return ReviewedConflictChoice._(
      conflict,
      selected,
      deleteReceipt,
      mutationId,
      at,
      appVersion,
    );
  }
}

final class ReviewedConflictChoice {
  const ReviewedConflictChoice._(
    this._conflict,
    this.selected,
    this.deleteReceipt,
    this.mutationId,
    this._at,
    this._app,
  );
  final ConflictCase _conflict;
  final RevisionId selected;
  final bool deleteReceipt;
  final DurableId mutationId;
  final int _at;
  final String _app;
  List<_ResolutionRecord> _records() {
    final entities = _conflict.entities.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final selectedEntity = _conflict.candidates
        .singleWhere((c) => c.revision == selected)
        .id;
    return [
      for (final entity in entities)
        _ResolutionRecord(
          entity.kind,
          entity.id,
          _conflict.key,
          _conflict.aliasCollision ? 'alias_key' : 'entity',
          entity.heads.contains(selected) ? selected : entity.heads.first,
          entity.heads,
          deleteReceipt,
          _conflict.aliasCollision ? entity.id == selectedEntity : null,
          _at,
          _app,
        ),
    ];
  }
}

bool _sameHeads(Iterable<RevisionId> a, Iterable<RevisionId> b) {
  final left = a.toList(), right = b.toList();
  return left.length == right.length &&
      left.toSet().length == left.length &&
      right.toSet().length == right.length &&
      left.every(right.contains);
}

final class _ResolutionRecord {
  _ResolutionRecord(
    this.kind,
    this.id,
    this.groupKey,
    this.scope,
    this.selected,
    Iterable<RevisionId> heads,
    this.deleteReceipt,
    this.aliasActive,
    this.at,
    this.app,
  ) : heads = List.unmodifiable(heads.toList()..sort());
  final String kind, groupKey, scope, app;
  final DurableId id;
  final RevisionId selected;
  final List<RevisionId> heads;
  final bool deleteReceipt;
  final bool? aliasActive;
  final int at;
  String encode() => jsonEncode({
    'payload_version': '4',
    'resolution_version': '1',
    'entity_kind': kind,
    'entity_id': id.value,
    'group_key': groupKey,
    'scope': scope,
    'selected': _syncRevisionJson(selected),
    'expected_heads': heads.map(_syncRevisionJson).toList(),
    'delete_receipt': deleteReceipt,
    'alias_active': aliasActive,
    'candidates_reviewed': true,
    'reviewed_at_ms': at.toString(),
    'app_version': app,
  });
  static _ResolutionRecord decode(String payload) {
    final root = _backupObject(jsonDecode(payload), [
      'payload_version',
      'resolution_version',
      'entity_kind',
      'entity_id',
      'group_key',
      'scope',
      'selected',
      'expected_heads',
      'delete_receipt',
      'alias_active',
      'candidates_reviewed',
      'reviewed_at_ms',
      'app_version',
    ]);
    _check(
      root['payload_version'] == '4' &&
          root['resolution_version'] == '1' &&
          root['candidates_reviewed'] == true,
      'invalidResolution',
    );
    RevisionId revision(Object? value) {
      final object = _backupObject(value, ['origin', 'sequence']);
      final sequence = _backupNumber(object['sequence']);
      _check(
        sequence > BigInt.zero && sequence < sqliteInt64Max,
        'invalidResolution',
      );
      return RevisionId(
        DurableId.parse(_backupString(object['origin'])),
        sequence,
      );
    }

    final raw = root['expected_heads'];
    _check(
      raw is List && raw.isNotEmpty && raw.length <= 32,
      'invalidResolution',
    );
    final heads = (raw! as List).map(revision).toList();
    final result = _ResolutionRecord(
      _backupString(root['entity_kind']),
      DurableId.parse(_backupString(root['entity_id'])),
      _backupString(root['group_key']),
      _backupString(root['scope']),
      revision(root['selected']),
      heads,
      root['delete_receipt']! as bool,
      root['alias_active'] as bool?,
      _backupNumber(root['reviewed_at_ms']).toInt(),
      _backupString(root['app_version']),
    );
    _check(
      ['store', 'product', 'alias', 'receipt'].contains(result.kind) &&
          ['entity', 'alias_key'].contains(result.scope) &&
          heads.toSet().length == heads.length &&
          heads.contains(result.selected) &&
          (!result.deleteReceipt || result.kind == 'receipt') &&
          (result.scope == 'alias_key'
              ? result.kind == 'alias' && result.aliasActive != null
              : result.aliasActive == null &&
                    result.groupKey == '${result.kind}:${result.id.value}') &&
          result.app.isNotEmpty &&
          result.app.trim() == result.app &&
          result.app.length <= 200 &&
          result.encode() == payload,
      'invalidResolution',
    );
    return result;
  }
}

Map<String, String> _syncRevisionJson(RevisionId value) => {
  'origin': value.origin.value,
  'sequence': value.sequence.toString(),
};

extension ConflictRepository on ReceiptRepository {
  Future<bool> _hasConflict(String kind, DurableId id) async => (await _rows(
    'SELECT 1 FROM sync_conflicts WHERE entity_kind = ? AND entity_id = ?',
    [kind, id.value],
  )).isNotEmpty;
  Future<ConflictStatus> conflictStatus() => _guard(
    () => _db.transaction(() async {
      final cases =
          (await _rows(
                'SELECT COUNT(DISTINCT group_key) AS n FROM sync_conflicts WHERE (reasons & 3) <> 0',
              )).single['n']!
              as int;
      final omitted =
          (await _rows(
                "SELECT COUNT(*) AS n FROM sync_conflicts WHERE entity_kind = 'receipt'",
              )).single['n']!
              as int;
      return ConflictStatus(cases, omitted);
    }),
  );
  Future<ConflictOverview> conflicts() => _guard(
    () => _db.transaction(() async {
      final graph = await _buildConflictGraph();
      return ConflictOverview(await conflictStatus(), graph.cases());
    }),
  );

  Future<SaveResult> resolveConflict(ReviewedConflictChoice choice) => _guard(
    () => _db.transaction(() async {
      await _verifyIntegrity();
      final records = choice._records();
      _check(
        records.isNotEmpty && records.length <= 32,
        'invalidConflictChoice',
      );
      final digest = _sha(jsonEncode(records.map((r) => r.encode()).toList()));
      final prior = await _rows(
        'SELECT * FROM conflict_mutations WHERE mutation_id = ?',
        [choice.mutationId.value],
      );
      if (prior.isNotEmpty) {
        _check(
          prior.single['command_sha256'] == digest,
          'mutationIdentityReused',
        );
        return SaveResult(
          RevisionId(
            DurableId.parse(prior.single['result_origin']! as String),
            BigInt.from(prior.single['result_seq']! as int),
          ),
          replayed: true,
        );
      }
      _check(
        (await _rows('SELECT 1 FROM change_log WHERE mutation_id = ? LIMIT 1', [
          choice.mutationId.value,
        ])).isEmpty,
        'mutationIdentityReused',
      );
      final graph = await _buildConflictGraph();
      final current = graph
          .cases()
          .where((c) => c.key == choice._conflict.key)
          .firstOrNull;
      _check(
        current != null && current.entities.length == records.length,
        'staleConflict',
      );
      for (final r in records) {
        _check(
          _sameHeads(graph.heads['${r.kind}:${r.id.value}'] ?? [], r.heads) &&
              current!.entities.any((e) => e.kind == r.kind && e.id == r.id),
          'staleConflict',
        );
        final selected = graph.values[r.selected];
        _check(
          selected != null &&
              selected.event.kind == r.kind &&
              selected.event.id == r.id,
          'invalidConflictChoice',
        );
        if (!r.deleteReceipt &&
            selected!.tombstone == null &&
            selected.document != null) {
          final document = selected.document!;
          _check(
            !graph.blocked.containsKey(
                  'store:${document.snapshot.branch.id.value}',
                ) &&
                document.snapshot.items.every(
                  (i) =>
                      i.product == null ||
                      !graph.blocked.containsKey(
                        'product:${i.product!.id.value}',
                      ),
                ),
            'unresolvedDependency',
          );
        }
        if (selected!.catalog case final record?) {
          _check(
            !graph.blocked.containsKey('store:${record.storeId.value}') &&
                (record.alias == null ||
                    !graph.blocked.containsKey(
                      'product:${record.alias!.alias.productId.value}',
                    )),
            'unresolvedDependency',
          );
        }
      }
      final identity = await _identity();
      final next = identity.nextLocalSequence + BigInt.from(records.length);
      _check(next <= sqliteInt64Max, 'sequenceExhausted');
      for (var i = 0; i < records.length; i++) {
        final record = records[i],
            revision = RevisionId(
              identity.deviceId,
              identity.nextLocalSequence + BigInt.from(i),
            );
        final selected = graph.values[record.selected]!;
        await _appendEvent(
          identity,
          revision,
          record.kind,
          record.id,
          record.encode(),
          choice.mutationId,
          i,
          records.length,
          record.at,
          record.heads,
          selected.event.dependencies,
          operation: 'resolution',
        );
      }
      await _db.customStatement(
        'UPDATE dataset_state SET next_local_seq = ? WHERE singleton = 1',
        [next.toInt()],
      );
      await _db.customStatement(
        'UPDATE received_cursors SET committed_seq = ? WHERE origin_device_id = ?',
        [(next - BigInt.one).toInt(), identity.deviceId.value],
      );
      await _materializeConflictGraph(await _buildConflictGraph());
      await _verifyIntegrity();
      await _checkBackupSize();
      return SaveResult(
        RevisionId(identity.deviceId, next - BigInt.one),
        replayed: false,
      );
    }),
  );
}
