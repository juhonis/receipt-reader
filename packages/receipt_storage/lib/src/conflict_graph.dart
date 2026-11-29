part of 'repository.dart';

final class _GraphValue {
  _GraphValue(
    this.event,
    this.payload, {
    this.document,
    this.tombstone,
    this.catalog,
    this.branch,
  });
  final _BackupEvent event;
  final String payload;
  final ReceiptDocument? document;
  final ReceiptTombstone? tombstone;
  final _CatalogRecord? catalog;
  final ReceiptBranch? branch;

  static _GraphValue decode(_BackupEvent event, _GraphValue? selected) {
    if (event.operation == 'resolution') {
      final r = _ResolutionRecord.decode(event.payload);
      _check(
        selected != null &&
            selected.event.kind == event.kind &&
            selected.event.id == event.id,
        'invalidResolution',
      );
      if (r.deleteReceipt && selected!.tombstone == null) {
        final tombstone = ReceiptDeletionChecks(
          document: selected.document!,
          expectedHead: r.selected,
          mutationId: event.mutation,
          receiptReviewed: true,
        ).confirm(deletedAtMs: BigInt.from(r.at), appVersion: r.app).tombstone;
        return _GraphValue(
          event,
          ReceiptTombstoneCodec.encode(tombstone),
          document: selected.document,
          tombstone: tombstone,
        );
      }
      if (r.aliasActive != null) {
        final old = selected!.catalog!.alias!;
        final doc = ProductAliasDocument(
          alias: ProductAliasSnapshot(
            id: old.alias.id,
            storeId: old.alias.storeId,
            normalizedName: old.alias.normalizedName,
            productId: old.alias.productId,
            isActive: r.aliasActive!,
          ),
          storeRevision: old.storeRevision,
          productRevision: old.productRevision,
          expectedHead: old.expectedHead,
          reviewedAtMs: old.reviewedAtMs,
          appVersion: old.appVersion,
        );
        final payload = ProductAliasDocumentCodec.encode(doc);
        return _GraphValue(
          event,
          payload,
          catalog: _CatalogRecord.decode('alias', payload),
        );
      }
      return _GraphValue(
        event,
        selected!.payload,
        document: selected.document,
        tombstone: selected.tombstone,
        catalog: selected.catalog,
        branch: selected.branch,
      );
    }
    if (event.kind == 'receipt') {
      if (event.operation == 'tombstone') {
        return _GraphValue(
          event,
          event.payload,
          document: selected?.document,
          tombstone: ReceiptTombstoneCodec.decode(event.payload),
        );
      }
      return _GraphValue(
        event,
        event.payload,
        document: ReceiptDocumentCodec.decode(event.payload),
      );
    }
    if (event.kind == 'product' || event.kind == 'alias') {
      return _GraphValue(
        event,
        event.payload,
        catalog: _CatalogRecord.decode(event.kind, event.payload),
      );
    }
    final raw = _backupObject(jsonDecode(event.payload), [
      'id',
      'name',
      'chain',
      'address',
      'printed_identifier',
    ]);
    final branch = ReceiptBranch(
      id: DurableId.parse(_backupString(raw['id'])),
      name: _backupString(raw['name']),
      chain: raw['chain'] as String?,
      address: raw['address'] as String?,
      printedIdentifier: raw['printed_identifier'] as String?,
    );
    _check(
      branch.id == event.id && _branchPayload(branch) == event.payload,
      'storePayload',
    );
    return _GraphValue(event, event.payload, branch: branch);
  }
}

final class _ConflictFlag {
  _ConflictFlag(this.group, this.reasons);
  String group;
  int reasons;
}

final class _ConflictGraph {
  final events = <_BackupEvent>[];
  final values = <RevisionId, _GraphValue>{};
  final heads = <String, Set<RevisionId>>{};
  final created = <String, int>{};
  final owners = <DurableId, (DurableId, RevisionId)>{};
  final groups = <DurableId, List<_BackupEvent>>{};
  final sequences = <DurableId, BigInt>{};
  final blocked = <String, _ConflictFlag>{};

  bool ancestor(RevisionId a, RevisionId b) {
    final todo = [b], seen = <RevisionId>{};
    while (todo.isNotEmpty) {
      final next = todo.removeLast();
      if (!seen.add(next)) continue;
      if (next == a) return true;
      todo.addAll(values[next]!.event.parents);
    }
    return false;
  }

  _GraphValue chosen(String key) =>
      values[(heads[key]!.toList()..sort()).first]!;
  void block(String key, int reason, {String? group}) {
    final flag = blocked.putIfAbsent(key, () => _ConflictFlag(group ?? key, 0));
    flag.reasons |= reason;
    if (group != null) flag.group = group;
  }

  void deriveConflicts() {
    for (final entry in heads.entries) {
      if (entry.value.length > 1) block(entry.key, 1);
    }
    final aliases = <String, Set<DurableId>>{};
    for (final entry in heads.entries.where(
      (e) => e.key.startsWith('alias:'),
    )) {
      for (final head in entry.value) {
        final alias = values[head]!.catalog!.alias!.alias;
        if (alias.isActive) {
          aliases
              .putIfAbsent(
                '${alias.storeId.value}:${alias.normalizedName}',
                () => {},
              )
              .add(alias.id);
        }
      }
    }
    for (final entry in aliases.entries.where((e) => e.value.length > 1)) {
      _check(entry.value.length <= 32, 'conflictEntityLimit');
      final group = 'alias:${_sha(entry.key)}';
      for (final id in entry.value) {
        block('alias:${id.value}', 2, group: group);
      }
    }
    for (final key in heads.keys.where((key) => key.startsWith('product:'))) {
      if (blocked.containsKey('store:${chosen(key).catalog!.storeId.value}')) {
        block(key, 4);
      }
    }
    for (final key in heads.keys.where((key) => key.startsWith('alias:'))) {
      for (final head in heads[key]!) {
        final a = values[head]!.catalog!.alias!.alias;
        if (blocked.containsKey('store:${a.storeId.value}') ||
            blocked.containsKey('product:${a.productId.value}')) {
          block(key, 4);
        }
      }
    }
    for (final key in heads.keys.where((key) => key.startsWith('receipt:'))) {
      if (heads[key]!.length != 1) continue;
      final value = chosen(key);
      if (value.tombstone != null) continue;
      final doc = value.document!.snapshot;
      if (blocked.containsKey('store:${doc.branch.id.value}') ||
          doc.items.any(
            (i) =>
                i.product != null &&
                blocked.containsKey('product:${i.product!.id.value}'),
          )) {
        block(key, 4);
      }
    }
  }

  List<ConflictCase> cases() {
    final grouped = <String, List<String>>{};
    for (final e in blocked.entries) {
      if ((e.value.reasons & 3) != 0) {
        grouped.putIfAbsent(e.value.group, () => []).add(e.key);
      }
    }
    final result = <ConflictCase>[];
    for (final entry in grouped.entries) {
      final entities = <ConflictEntityHeads>[],
          candidates = <ConflictCandidate>[];
      var aliasCollision = false;
      for (final key in entry.value) {
        final value = chosen(key), event = value.event;
        aliasCollision |= (blocked[key]!.reasons & 2) != 0;
        entities.add(ConflictEntityHeads(event.kind, event.id, heads[key]!));
        for (final revision in heads[key]!.toList()..sort()) {
          final v = values[revision]!;
          candidates.add(
            ConflictCandidate(
              kind: v.event.kind,
              id: v.event.id,
              revision: revision,
              auditAtMs: BigInt.from(v.event.auditAt),
              receipt: v.document,
              rowProductNames: {
                for (final item
                    in v.document?.snapshot.items ?? <ReceiptItemSnapshot>[])
                  if (item.product case final link?)
                    item.id: values[link.revision]!
                        .catalog!
                        .product!
                        .product
                        .canonicalName,
              },
              deleted: v.tombstone != null,
              product: v.catalog?.product,
              alias: v.catalog?.alias,
              branch: v.branch,
              storeName: v.catalog == null
                  ? null
                  : values[v.catalog!.storeRevision]?.branch?.name,
              productName: v.catalog?.alias == null
                  ? null
                  : values[v.catalog!.alias!.productRevision]
                        ?.catalog
                        ?.product
                        ?.product
                        .canonicalName,
            ),
          );
        }
      }
      result.add(
        ConflictCase(
          key: entry.key,
          kind: entities.first.kind,
          entities: entities,
          candidates: candidates,
          aliasCollision: aliasCollision,
        ),
      );
    }
    const rank = {'store': 0, 'product': 1, 'alias': 2, 'receipt': 3};
    result.sort((a, b) {
      final r = rank[a.kind]!.compareTo(rank[b.kind]!);
      return r == 0 ? a.key.compareTo(b.key) : r;
    });
    return result;
  }
}

extension _ConflictGraphRepository on ReceiptRepository {
  Future<bool> _needsGraphAudit() async =>
      (await _rows(
        "SELECT 1 FROM change_log WHERE operation = 'resolution' LIMIT 1",
      )).isNotEmpty ||
      (await _rows('SELECT 1 FROM sync_conflicts LIMIT 1')).isNotEmpty ||
      (await _rows('SELECT 1 FROM conflict_mutations LIMIT 1')).isNotEmpty ||
      (await _rows(
        'SELECT 1 FROM revision_parents GROUP BY parent_origin, parent_seq HAVING COUNT(*) > 1 LIMIT 1',
      )).isNotEmpty;

  Future<_GraphValue> _effectiveEvent(RevisionId revision) async {
    final identity = await _identity(),
        chain = <_BackupEvent>[],
        seen = <RevisionId>{};
    var next = revision;
    while (true) {
      _check(
        seen.add(next) && seen.length <= ReceiptBackupLimits.maxEvents,
        'cyclicHistory',
      );
      final rows = await _rows(
        'SELECT canonical_event, event_sha256 FROM change_log WHERE origin_device_id = ? AND origin_seq = ?',
        [next.origin.value, next.sequence.toInt()],
      );
      _check(rows.length == 1, 'missingHistory');
      final e = _BackupEvent.decode(rows.single, identity.datasetId);
      chain.add(e);
      if (e.operation == 'resolution') {
        next = _ResolutionRecord.decode(e.payload).selected;
        continue;
      }
      if (e.operation == 'tombstone') {
        next = ReceiptTombstoneCodec.decode(e.payload).expectedHead;
        continue;
      }
      break;
    }
    _GraphValue? value;
    for (final event in chain.reversed) {
      value = _GraphValue.decode(event, value);
    }
    return value!;
  }

  Future<_ConflictGraph> _buildConflictGraph() async {
    final graph = _ConflictGraph(), identity = await _identity();
    final rows = await _orderedEvents();
    final roots = <String, RevisionId>{};
    for (final row in rows) {
      final e = _BackupEvent.decode({
        'canonical_event': row['canonical_event'],
        'event_sha256': row['event_sha256'],
      }, identity.datasetId);
      _check(
        _sameFields(row, {
              'origin_device_id': e.revision.origin.value,
              'origin_seq': e.revision.sequence.toInt(),
              'dataset_id': identity.datasetId.value,
              'entity_kind': e.kind,
              'entity_id': e.id.value,
              'payload_version': _eventPayloadVersion(e.kind, e.payload),
              'operation': e.operation,
              'payload': e.payload,
              'canonical_event': e.canonical,
              'event_sha256': _sha(e.canonical),
              'audit_at_ms': e.auditAt,
              'mutation_id': e.mutation.value,
              'mutation_index': e.index,
              'mutation_count': e.count,
            }) &&
            _sameHeads(
              e.parents,
              await _references('revision_parents', 'parent', e.revision),
            ) &&
            _sameHeads(
              e.dependencies,
              await _references('event_dependencies', 'dependency', e.revision),
            ),
        'eventDigest',
      );
      final key = '${e.kind}:${e.id.value}';
      _check(
        e.revision.sequence ==
            (graph.sequences[e.revision.origin] ?? BigInt.zero) + BigInt.one,
        'eventContinuity',
      );
      graph.sequences[e.revision.origin] = e.revision.sequence;
      _check(
        e.parents.toSet().length == e.parents.length &&
            e.dependencies.toSet().length == e.dependencies.length &&
            [...e.parents, ...e.dependencies].every(graph.values.containsKey),
        'missingHistory',
      );
      for (final parent in e.parents) {
        _check(
          graph.values[parent]!.event.kind == e.kind &&
              graph.values[parent]!.event.id == e.id,
          'eventAncestry',
        );
      }
      if (e.parents.isEmpty) {
        _check(!roots.containsKey(key), 'eventAncestry');
        roots[key] = e.revision;
        graph.created[key] = e.auditAt;
      }
      final parent = e.parents.length == 1
          ? graph.values[e.parents.single]
          : null;
      _GraphValue value;
      if (e.operation == 'resolution') {
        final r = _ResolutionRecord.decode(e.payload);
        _check(
          r.kind == e.kind &&
              r.id == e.id &&
              r.at == e.auditAt &&
              _sameHeads(r.heads, e.parents) &&
              e.parents.contains(r.selected) &&
              (r.scope == 'alias_key'
                  ? e.count >= 2
                  : e.count == 1 && e.parents.length >= 2),
          'invalidResolution',
        );
        for (var i = 0; i < e.parents.length; i++) {
          for (var j = 0; j < i; j++) {
            _check(
              !graph.ancestor(e.parents[i], e.parents[j]) &&
                  !graph.ancestor(e.parents[j], e.parents[i]),
              'invalidResolution',
            );
          }
        }
        final selected = graph.values[r.selected]!;
        _check(
          _sameHeads(e.dependencies, selected.event.dependencies),
          'resolutionDependencies',
        );
        value = _GraphValue.decode(e, selected);
      } else {
        _check(e.parents.length <= 1, 'eventAncestry');
        value = _GraphValue.decode(e, parent);
        if (e.kind == 'store') {
          _check(
            e.operation == 'snapshot' &&
                e.dependencies.isEmpty &&
                parent == null,
            'unsupportedCatalogEdit',
          );
        } else if (value.catalog case final record?) {
          _check(
            e.operation == 'snapshot' &&
                e.count == 1 &&
                e.index == 0 &&
                record.id == e.id &&
                record.auditAt == e.auditAt &&
                record.expectedHead == (parent?.event.revision),
            'catalogPayload',
          );
          if (parent != null) record.checkOwnership(parent.catalog!);
          _check(
            _sameHeads(record.dependencies, e.dependencies),
            'catalogDependencies',
          );
          final store = graph.values[record.storeRevision];
          _check(store?.branch?.id == record.storeId, 'branchDependency');
          if (record.alias case final alias?) {
            final product =
                graph.values[alias.productRevision]?.catalog?.product;
            _check(
              product?.product.id == alias.alias.productId &&
                  product!.product.storeId == record.storeId,
              'productDependency',
            );
          }
        } else if (e.operation == 'tombstone') {
          final tombstone = value.tombstone!;
          _check(
            parent?.document != null &&
                parent!.tombstone == null &&
                tombstone.receiptId == e.id &&
                tombstone.expectedHead == parent.event.revision &&
                tombstone.documentSha256 == parent.document!.sha256Hex &&
                tombstone.source == parent.document!.review.source &&
                tombstone.deletedAtMs == BigInt.from(e.auditAt) &&
                e.dependencies.isEmpty &&
                e.count == 1 &&
                e.index == 0,
            'tombstonePayload',
          );
        } else {
          final doc = value.document!, snapshot = doc.snapshot;
          _check(parent?.tombstone == null, 'historicalResurrection');
          _check(
            snapshot.id == e.id &&
                doc.review.reviewedAtMs == BigInt.from(e.auditAt) &&
                _sameHeads(doc.review.expectedHeads, e.parents),
            'receiptPayload',
          );
          _check(
            parent == null ||
                parent.document!.review.source == doc.review.source,
            'historicalProvenanceChange',
          );
          validateProductLinkRevision(doc, parent?.document);
          final storeDeps = e.dependencies
              .where((r) => graph.values[r]!.branch != null)
              .toList();
          final products = snapshot.items
              .map((i) => i.product)
              .whereType<ReceiptProductLink>()
              .toList();
          _check(
            storeDeps.length == 1 &&
                e.dependencies.length ==
                    products.map((p) => p.revision).toSet().length + 1 &&
                products.every((p) => e.dependencies.contains(p.revision)),
            'receiptDependencies',
          );
          final branch = graph.values[storeDeps.single]!;
          _check(
            branch.event.id == snapshot.branch.id &&
                branch.payload == _branchPayload(snapshot.branch) &&
                (snapshot.branch.revision == null ||
                    snapshot.branch.revision == storeDeps.single),
            'branchDependency',
          );
          if (snapshot.branch.revision == null &&
              doc.review is! ProductLinkReviewRecord) {
            _check(
              branch.event.mutation == e.mutation,
              'pendingBranchDependency',
            );
          }
          for (final p in products) {
            final product = graph.values[p.revision]?.catalog?.product?.product;
            _check(
              product?.id == p.id &&
                  product!.storeId == p.storeId &&
                  p.storeId == snapshot.branch.id,
              'productDependency',
            );
          }
          final previousIds = parent == null
              ? <DurableId>{}
              : _documentRowIds(parent.document!);
          for (final rowId in _documentRowIds(doc)) {
            final owner = graph.owners[rowId];
            _check(
              owner == null || owner.$1 == e.id && previousIds.contains(rowId),
              'historicalRowReuse',
            );
            graph.owners.putIfAbsent(rowId, () => (e.id, e.revision));
          }
        }
      }
      graph.events.add(e);
      graph.values[e.revision] = value;
      graph.heads.putIfAbsent(key, () => {}).removeAll(e.parents);
      graph.heads[key]!.add(e.revision);
      _check(graph.heads[key]!.length <= 32, 'conflictHeadLimit');
      graph.groups.putIfAbsent(e.mutation, () => []).add(e);
    }
    _check(
      identity.nextLocalSequence ==
          (graph.sequences[identity.deviceId] ?? BigInt.zero) + BigInt.one,
      'nextSequence',
    );
    for (final members in graph.groups.values) {
      members.sort((a, b) => a.index.compareTo(b.index));
      final first = members.first;
      _check(members.length == first.count, 'incompleteMutation');
      for (var i = 0; i < members.length; i++) {
        _check(
          members[i].revision.origin == first.revision.origin &&
              members[i].revision.sequence ==
                  first.revision.sequence + BigInt.from(i) &&
              members[i].count == members.length &&
              members[i].index == i,
          'mutationOrder',
        );
      }
      if (first.operation == 'resolution') {
        _check(
          members.every((e) => e.operation == 'resolution'),
          'mutationShape',
        );
        final records = members
            .map((e) => _ResolutionRecord.decode(e.payload))
            .toList();
        if (records.first.scope == 'alias_key') {
          final keys = <String>{},
              ids = <DurableId>{},
              previouslyActive = <DurableId>{};
          for (var i = 0; i < records.length; i++) {
            final r = records[i];
            _check(
              r.scope == 'alias_key' && ids.add(r.id),
              'invalidResolution',
            );
            for (final parent in r.heads) {
              final a = graph.values[parent]!.catalog!.alias!.alias;
              keys.add('${a.storeId.value}:${a.normalizedName}');
              if (a.isActive) previouslyActive.add(a.id);
            }
          }
          _check(
            records.length >= 2 &&
                keys.length == 1 &&
                previouslyActive.length >= 2 &&
                records.where((r) => r.aliasActive!).length == 1 &&
                records.every(
                  (r) => r.groupKey == 'alias:${_sha(keys.single)}',
                ),
            'invalidResolution',
          );
        } else {
          _check(records.length == 1, 'mutationShape');
        }
      } else {
        _check(
          members.length == 1 ||
              members.length == 2 &&
                  members.first.kind == 'store' &&
                  members.last.kind == 'receipt' &&
                  members.last.operation == 'snapshot',
          'mutationShape',
        );
        if (members.length == 2) {
          final snapshot =
              graph.values[members.last.revision]!.document!.snapshot;
          _check(
            snapshot.branch.id == members.first.id &&
                snapshot.branch.revision == null,
            'mutationBranch',
          );
        }
      }
    }
    graph.deriveConflicts();
    return graph;
  }

  Map<String, Object?> _cachedReceipt(_ConflictGraph graph, String key) {
    final v = graph.chosen(key), first = graph.created[key]!;
    if (!graph.blocked.containsKey(key)) {
      return v.tombstone == null
          ? _receiptFields(v.document!, v.event.revision, first)
          : _tombstoneFields(v.tombstone!, v.event.revision, first);
    }
    return {
      'id': v.event.id.value,
      'is_deleted': 1,
      for (final name in [
        'store_id',
        'printed_year',
        'printed_month',
        'printed_day',
        'printed_hour',
        'printed_minute',
        'printed_second',
        'date_precision',
        'timezone_id',
        'utc_instant_ms',
        'currency',
        'total_amount_cents',
        'reviewed_at_ms',
      ])
        name: null,
      'current_revision_origin': v.event.revision.origin.value,
      'current_revision_seq': v.event.revision.sequence.toInt(),
      'created_at_ms': first,
      'updated_at_ms': v.event.auditAt,
    };
  }

  Map<String, Object?> _cachedCatalog(_ConflictGraph g, String key) {
    final v = g.chosen(key),
        fields = v.catalog!.fields(v.event.revision, g.created[key]!);
    if (v.event.kind == 'alias' && g.blocked.containsKey(key)) {
      fields['is_active'] = 0;
    }
    return fields;
  }

  Future<void> _upsertFields(String table, Map<String, Object?> fields) async {
    if ((await _rows('SELECT 1 FROM $table WHERE id = ?', [
      fields['id']!,
    ])).isEmpty) {
      await _insert(table, fields);
      return;
    }
    final keys = fields.keys.where((k) => k != 'id').toList();
    await _db.customStatement(
      'UPDATE $table SET ${keys.map((k) => '$k = ?').join(', ')} WHERE id = ?',
      [...keys.map((k) => fields[k]), fields['id']],
    );
  }

  Future<void> _materializeConflictGraph(_ConflictGraph g) async {
    await _db.customStatement('DELETE FROM entity_heads');
    await _db.customStatement('DELETE FROM sync_conflicts');
    for (final entry in g.heads.entries) {
      for (final revision in entry.value) {
        final e = g.values[revision]!.event;
        await _insert('entity_heads', {
          'entity_kind': e.kind,
          'entity_id': e.id.value,
          'origin_device_id': revision.origin.value,
          'origin_seq': revision.sequence.toInt(),
        });
      }
    }
    for (final entry in g.blocked.entries) {
      final e = g.chosen(entry.key).event;
      await _insert('sync_conflicts', {
        'entity_kind': e.kind,
        'entity_id': e.id.value,
        'group_key': entry.value.group,
        'reasons': entry.value.reasons,
      });
    }
    for (final key in g.heads.keys.where((k) => k.startsWith('store:'))) {
      final v = g.chosen(key), b = v.branch!, r = v.event.revision;
      await _upsertFields('stores', {
        'id': b.id.value,
        'display_name': b.name,
        'chain': b.chain,
        'address': b.address,
        'printed_identifier': b.printedIdentifier,
        'current_revision_origin': r.origin.value,
        'current_revision_seq': r.sequence.toInt(),
        'created_at_ms': g.created[key]!,
        'updated_at_ms': v.event.auditAt,
      });
    }
    for (final key in g.heads.keys.where((k) => k.startsWith('product:'))) {
      await _upsertFields('products', _cachedCatalog(g, key));
    }
    await _db.customStatement('UPDATE product_aliases SET is_active = 0');
    for (final key in g.heads.keys.where((k) => k.startsWith('alias:'))) {
      await _upsertFields('product_aliases', _cachedCatalog(g, key));
    }
    await _db.customStatement('DELETE FROM receipt_items');
    await _db.customStatement('DELETE FROM receipt_reviews');
    for (final key in g.heads.keys.where((k) => k.startsWith('receipt:'))) {
      final v = g.chosen(key);
      await _upsertReceipt(
        _cachedReceipt(g, key),
        (await _rows('SELECT 1 FROM receipts WHERE id = ?', [
          v.event.id.value,
        ])).isNotEmpty,
      );
    }
    for (final entry in g.owners.entries) {
      if ((await _rows('SELECT 1 FROM row_identities WHERE row_id = ?', [
        entry.key.value,
      ])).isEmpty) {
        await _insert('row_identities', {
          'row_id': entry.key.value,
          'receipt_id': entry.value.$1.value,
          'first_origin': entry.value.$2.origin.value,
          'first_seq': entry.value.$2.sequence.toInt(),
        });
      }
    }
    for (final key in g.heads.keys.where((k) => k.startsWith('receipt:'))) {
      final v = g.chosen(key);
      if (g.blocked.containsKey(key) || v.tombstone != null) continue;
      final doc = v.document!;
      for (var i = 0; i < doc.snapshot.items.length; i++) {
        await _insert('receipt_items', _itemFields(doc.snapshot, i));
      }
      await _insert('receipt_reviews', _reviewFields(doc));
    }
    for (final members in g.groups.values) {
      final last = members.last;
      final table = last.operation == 'resolution'
          ? 'conflict_mutations'
          : last.kind == 'product' || last.kind == 'alias'
          ? 'catalog_mutations'
          : 'local_mutations';
      if ((await _rows('SELECT 1 FROM $table WHERE mutation_id = ?', [
        last.mutation.value,
      ])).isNotEmpty) {
        continue;
      }
      final fields = <String, Object?>{
        'mutation_id': last.mutation.value,
        'command_sha256': last.operation == 'resolution'
            ? _sha(jsonEncode(members.map((e) => e.payload).toList()))
            : _sha(last.payload),
        if (table == 'local_mutations') 'receipt_id': last.id.value,
        if (table == 'catalog_mutations') ...{
          'entity_kind': last.kind,
          'entity_id': last.id.value,
        },
        'result_origin': last.revision.origin.value,
        'result_seq': last.revision.sequence.toInt(),
      };
      await _insert(table, fields);
    }
    final identity = await _identity();
    for (final e in {identity.deviceId: BigInt.zero, ...g.sequences}.entries) {
      final current = await _rows(
        'SELECT committed_seq FROM received_cursors WHERE origin_device_id = ?',
        [e.key.value],
      );
      if (current.isEmpty) {
        await _insert('received_cursors', {
          'origin_device_id': e.key.value,
          'committed_seq': e.value.toInt(),
        });
      } else if (current.single['committed_seq'] != e.value.toInt()) {
        await _db.customStatement(
          'UPDATE received_cursors SET committed_seq = ? WHERE origin_device_id = ?',
          [e.value.toInt(), e.key.value],
        );
      }
    }
  }

  Future<void> _verifyConflictIntegrity() async {
    _check(
      (await _rows('PRAGMA integrity_check')).single.values.single == 'ok',
      'sqliteIntegrity',
    );
    _check((await _rows('PRAGMA foreign_key_check')).isEmpty, 'foreignKeys');
    final g = await _buildConflictGraph(), identity = await _identity();
    Future<void> fields(
      String table,
      List<Map<String, Object?>> expected,
      String error,
    ) async {
      final rows = await _rows('SELECT * FROM $table');
      String canonical(Map<String, Object?> row) =>
          jsonEncode({for (final k in row.keys.toList()..sort()) k: row[k]});
      final actualValues = rows.map(canonical).toList()..sort(),
          expectedValues = expected.map(canonical).toList()..sort();
      _check(jsonEncode(actualValues) == jsonEncode(expectedValues), error);
    }

    await fields('entity_heads', [
      for (final entry in g.heads.entries)
        for (final r in entry.value)
          {
            'entity_kind': g.values[r]!.event.kind,
            'entity_id': g.values[r]!.event.id.value,
            'origin_device_id': r.origin.value,
            'origin_seq': r.sequence.toInt(),
          },
    ], 'headProjection');
    await fields('sync_conflicts', [
      for (final e in g.blocked.entries)
        {
          'entity_kind': g.chosen(e.key).event.kind,
          'entity_id': g.chosen(e.key).event.id.value,
          'group_key': e.value.group,
          'reasons': e.value.reasons,
        },
    ], 'conflictProjection');
    await fields('received_cursors', [
      for (final e in {identity.deviceId: BigInt.zero, ...g.sequences}.entries)
        {'origin_device_id': e.key.value, 'committed_seq': e.value.toInt()},
    ], 'committedCursor');
    await fields('stores', [
      for (final key in g.heads.keys.where((k) => k.startsWith('store:')))
        {
          'id': g.chosen(key).event.id.value,
          'display_name': g.chosen(key).branch!.name,
          'chain': g.chosen(key).branch!.chain,
          'address': g.chosen(key).branch!.address,
          'printed_identifier': g.chosen(key).branch!.printedIdentifier,
          'current_revision_origin': g.chosen(key).event.revision.origin.value,
          'current_revision_seq': g.chosen(key).event.revision.sequence.toInt(),
          'created_at_ms': g.created[key]!,
          'updated_at_ms': g.chosen(key).event.auditAt,
        },
    ], 'storeProjection');
    for (final kind in ['product', 'alias']) {
      await fields(_catalogTable(kind), [
        for (final key in g.heads.keys.where((k) => k.startsWith('$kind:')))
          _cachedCatalog(g, key),
      ], 'catalogProjection');
    }
    await fields('receipts', [
      for (final key in g.heads.keys.where((k) => k.startsWith('receipt:')))
        _cachedReceipt(g, key),
    ], 'receiptProjection');
    final live = g.heads.keys
        .where(
          (k) =>
              k.startsWith('receipt:') &&
              !g.blocked.containsKey(k) &&
              g.chosen(k).tombstone == null,
        )
        .map((k) => g.chosen(k).document!);
    await fields('receipt_items', [
      for (final doc in live)
        for (var i = 0; i < doc.snapshot.items.length; i++)
          _itemFields(doc.snapshot, i),
    ], 'itemProjection');
    await fields('receipt_reviews', [
      for (final doc in live) _reviewFields(doc),
    ], 'reviewProjection');
    await fields('row_identities', [
      for (final e in g.owners.entries)
        {
          'row_id': e.key.value,
          'receipt_id': e.value.$1.value,
          'first_origin': e.value.$2.origin.value,
          'first_seq': e.value.$2.sequence.toInt(),
        },
    ], 'rowOwnership');
    for (final table in [
      'local_mutations',
      'catalog_mutations',
      'conflict_mutations',
    ]) {
      await fields(table, [
        for (final members in g.groups.values)
          if ((members.last.operation == 'resolution'
                  ? 'conflict_mutations'
                  : members.last.kind == 'product' ||
                        members.last.kind == 'alias'
                  ? 'catalog_mutations'
                  : 'local_mutations') ==
              table)
            {
              'mutation_id': members.last.mutation.value,
              'command_sha256': table == 'conflict_mutations'
                  ? _sha(jsonEncode(members.map((e) => e.payload).toList()))
                  : _sha(members.last.payload),
              if (table == 'local_mutations')
                'receipt_id': members.last.id.value,
              if (table == 'catalog_mutations') ...{
                'entity_kind': members.last.kind,
                'entity_id': members.last.id.value,
              },
              'result_origin': members.last.revision.origin.value,
              'result_seq': members.last.revision.sequence.toInt(),
            },
      ], 'mutationResult');
    }
  }
}
