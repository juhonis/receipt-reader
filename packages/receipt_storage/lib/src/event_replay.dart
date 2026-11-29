part of 'repository.dart';

/// Replay already validated retained history without minting local events or
/// re-approving a receipt. The caller owns the transaction and final audit.
extension _EventReplay on ReceiptRepository {
  Future<void> _replayEvent(
    _BackupEvent event,
    DatasetIdentity identity, {
    bool deferAliases = false,
  }) async {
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
    if (event.kind == 'store') {
      final fields = _backupObject(jsonDecode(event.payload), [
        'id',
        'name',
        'chain',
        'address',
        'printed_identifier',
      ]);
      final branch = ReceiptBranch(
        id: DurableId.parse(_backupString(fields['id'])),
        name: _backupString(fields['name']),
        chain: fields['chain'] as String?,
        address: fields['address'] as String?,
        printedIdentifier: fields['printed_identifier'] as String?,
      );
      _check(
        branch.id == event.id &&
            event.operation == 'snapshot' &&
            _branchPayload(branch) == event.payload,
        'invalidBackup',
      );
      await _insert('stores', {
        'id': branch.id.value,
        'display_name': branch.name,
        'chain': branch.chain,
        'address': branch.address,
        'printed_identifier': branch.printedIdentifier,
        'current_revision_origin': event.revision.origin.value,
        'current_revision_seq': event.revision.sequence.toInt(),
        'created_at_ms': event.auditAt,
        'updated_at_ms': event.auditAt,
      });
    } else if (event.kind == 'product' || event.kind == 'alias') {
      final record = _CatalogRecord.decode(event.kind, event.payload);
      _check(
        record.id == event.id && event.operation == 'snapshot',
        'invalidBackup',
      );
      if (event.kind != 'alias' || !deferAliases) {
        await _projectCatalog(record, event.revision);
      }
      await _insert(
        'catalog_mutations',
        _catalogMutation(record, event.mutation, event.revision),
      );
    } else {
      final current = await _rows(
        'SELECT created_at_ms FROM receipts WHERE id = ?',
        [event.id.value],
      );
      final exists = current.isNotEmpty;
      final first = exists
          ? current.single['created_at_ms']! as int
          : event.auditAt;
      await _db.customStatement(
        'DELETE FROM receipt_items WHERE receipt_id = ?',
        [event.id.value],
      );
      await _db.customStatement(
        'DELETE FROM receipt_reviews WHERE receipt_id = ?',
        [event.id.value],
      );
      if (event.operation == 'tombstone') {
        final tombstone = ReceiptTombstoneCodec.decode(event.payload);
        _check(exists && tombstone.receiptId == event.id, 'invalidBackup');
        await _upsertReceipt(
          _tombstoneFields(tombstone, event.revision, first),
          true,
        );
      } else {
        final document = ReceiptDocumentCodec.decode(event.payload);
        _check(document.snapshot.id == event.id, 'invalidBackup');
        await _upsertReceipt(
          _receiptFields(document, event.revision, first),
          exists,
        );
        for (final row in _documentRowIds(document)) {
          if ((await _rows('SELECT 1 FROM row_identities WHERE row_id = ?', [
            row.value,
          ])).isEmpty) {
            await _insert('row_identities', {
              'row_id': row.value,
              'receipt_id': event.id.value,
              'first_origin': event.revision.origin.value,
              'first_seq': event.revision.sequence.toInt(),
            });
          }
        }
        for (var i = 0; i < document.snapshot.items.length; i++) {
          await _insert('receipt_items', _itemFields(document.snapshot, i));
        }
        await _insert('receipt_reviews', _reviewFields(document));
      }
      if (event.index == event.count - 1) {
        await _insert('local_mutations', {
          'mutation_id': event.mutation.value,
          'command_sha256': _sha(event.payload),
          'receipt_id': event.id.value,
          'result_origin': event.revision.origin.value,
          'result_seq': event.revision.sequence.toInt(),
        });
      }
    }
    await _selectHead(event.kind, event.id, event.revision);
  }

  /// Alias versions on unrelated origin streams can interleave historical
  /// activations. Materialize selected heads after the complete replay unit,
  /// checking the final business keys before touching their projections.
  Future<void> _projectAliasHeads({
    Set<DurableId>? affected,
    void Function(StoredProductAlias, StoredProductAlias)? onCollision,
  }) async {
    final selected = <StoredProductAlias>[];
    final active = <String, StoredProductAlias>{};
    for (final row in await _rows(
      "SELECT e.payload, e.origin_device_id, e.origin_seq FROM entity_heads h JOIN change_log e ON e.origin_device_id = h.origin_device_id AND e.origin_seq = h.origin_seq WHERE h.entity_kind = 'alias' ORDER BY h.entity_id",
    )) {
      final document = ProductAliasDocumentCodec.decode(
        row['payload']! as String,
      );
      final item = StoredProductAlias(
        document,
        RevisionId(
          DurableId.parse(row['origin_device_id']! as String),
          BigInt.from(row['origin_seq']! as int),
        ),
      );
      if (document.alias.isActive) {
        final key =
            '${document.alias.storeId.value}:${document.alias.normalizedName}';
        final existing = active[key];
        if (existing != null) {
          onCollision?.call(existing, item);
          throw const StorageFailure('aliasCollision');
        }
        active[key] = item;
      }
      if (affected == null || affected.contains(document.alias.id))
        selected.add(item);
    }
    for (final item in selected) {
      await _db.customStatement(
        'UPDATE product_aliases SET is_active = 0 WHERE id = ?',
        [item.document.alias.id.value],
      );
    }
    for (final item in selected) {
      final roots = await _rows(
        "SELECT e.audit_at_ms FROM change_log e WHERE e.entity_kind = 'alias' AND e.entity_id = ? AND NOT EXISTS (SELECT 1 FROM revision_parents p WHERE p.child_origin = e.origin_device_id AND p.child_seq = e.origin_seq)",
        [item.document.alias.id.value],
      );
      _check(roots.length == 1, 'eventAncestry');
      await _projectCatalog(
        _CatalogRecord.decode(
          'alias',
          ProductAliasDocumentCodec.encode(item.document),
        ),
        item.revision,
        createdAt: roots.single['audit_at_ms']! as int,
      );
    }
  }
}
