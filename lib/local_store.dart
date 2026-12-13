import 'dart:typed_data';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_storage/receipt_storage.dart';

import 'backup_service.dart';
import 'sync_service.dart';
import 'sync/lan_sync.dart';
import 'sync/sync_vault.dart';
import 'conflict_service.dart';
import 'catalog_service.dart';
import 'purchase_history_service.dart';
import 'product_comparison_service.dart';
import 'spending_service.dart';

/// App-facing seam: widget tests never open the user's real database.
abstract interface class LocalStore {
  Future<List<ReceiptBranch>> branches();
  Future<List<StoredReceipt>> history({
    int limit = 30,
    int offset = 0,
    HistoryFilter? filter,
  });
  Future<SaveResult> saveManual(ReviewedReceipt command);
  Future<SaveResult> saveOcr(ReviewedReceipt command);
  Future<SaveResult> deleteReceipt(ReviewedReceiptDeletion command);
  Future<void> close();
}

abstract interface class HistoricalLinkStore {
  Future<List<StoredReceipt>> unlinkedReceipts(DurableId storeId);
  Future<List<SaveResult>> saveHistoricalLinks(List<ReviewedReceipt> commands);
  Future<Set<String>> ignoredSuggestions();
  Future<void> ignoreSuggestion(String digest, bool ignore);
}

/// Optional seam for adapters that support an atomic duplicate replacement.
abstract interface class ReceiptReplacementStore {
  Future<SaveResult> replaceReceipt(
    ReviewedReceipt incoming,
    ReviewedReceiptDeletion duplicate,
  );
}

final class RepositoryStore
    implements
        HistoricalLinkStore,
        LocalStore,
        ReceiptReplacementStore,
        ConflictService,
        CatalogService,
        PurchaseHistoryService,
        ProductComparisonService,
        SpendingService,
        SpendingDashboardService {
  RepositoryStore(this.repository);
  final ReceiptRepository repository;
  final _ignored = <String>{};
  @override
  Future<Set<String>> ignoredSuggestions() async => Set.unmodifiable(_ignored);
  @override
  Future<void> ignoreSuggestion(String digest, bool ignore) async {
    if (ignore) {
      _ignored.add(digest);
    } else {
      _ignored.remove(digest);
    }
  }

  @override
  Future<List<StoredReceipt>> unlinkedReceipts(DurableId storeId) =>
      repository.unlinkedReceipts(storeId);
  @override
  Future<List<SaveResult>> saveHistoricalLinks(
    List<ReviewedReceipt> commands,
  ) => repository.saveHistoricalLinks(commands);
  @override
  Future<ConflictStatus> conflictStatus() => repository.conflictStatus();
  @override
  Future<ConflictOverview> conflicts() => repository.conflicts();
  @override
  Future<SaveResult> resolveConflict(ReviewedConflictChoice choice) =>
      repository.resolveConflict(choice);
  @override
  Future<ProductComparisonResult> productComparison(
    DurableId productId, {
    PurchaseDateRange? range,
  }) => repository.productComparison(productId, range: range);

  @override
  Future<SpendingDashboard> spendingDashboard(SpendingDashboardQuery query) =>
      repository.spendingDashboard(query);
  @override
  Future<SpendingSummary> spendingSummary({HistoryFilter? filter}) =>
      repository.spendingSummary(filter: filter);
  @override
  Future<List<StoredProductPurchase>> purchases(
    DurableId storeId,
    DurableId productId, {
    PurchaseDateRange? range,
    int limit = 30,
    int offset = 0,
  }) => repository.purchases(
    storeId,
    productId,
    range: range,
    limit: limit,
    offset: offset,
  );
  @override
  Future<PurchaseHistoryResult> purchaseHistory(
    DurableId storeId,
    DurableId productId, {
    PurchaseDateRange? range,
    int limit = 30,
    int offset = 0,
  }) => repository.purchaseHistory(
    storeId,
    productId,
    range: range,
    limit: limit,
    offset: offset,
  );
  @override
  Future<List<StoredProduct>> products(
    DurableId storeId, {
    int limit = 30,
    int offset = 0,
    String query = '',
  }) =>
      repository.products(storeId, limit: limit, offset: offset, query: query);
  @override
  Future<List<StoredProductAlias>> aliases(
    DurableId storeId, {
    bool activeOnly = false,
    int limit = 30,
    int offset = 0,
    String query = '',
  }) => repository.aliases(
    storeId,
    activeOnly: activeOnly,
    query: query,
    limit: limit,
    offset: offset,
  );
  @override
  Future<StoredProduct?> readProduct(DurableId id) =>
      repository.readProduct(id);
  @override
  Future<StoredProductAlias?> readAlias(DurableId id) =>
      repository.readAlias(id);
  @override
  Future<ProductAliasMatch?> matchAlias(DurableId storeId, String name) =>
      repository.matchAlias(storeId, name);
  @override
  Future<SaveResult> saveProduct(
    ProductDocument document, {
    required DurableId mutationId,
  }) => repository.saveProduct(document, mutationId: mutationId);
  @override
  Future<SaveResult> saveAlias(
    ProductAliasDocument document, {
    required DurableId mutationId,
  }) => repository.saveAlias(document, mutationId: mutationId);

  @override
  Future<List<ReceiptBranch>> branches() => repository.branches();
  @override
  Future<List<StoredReceipt>> history({
    int limit = 30,
    int offset = 0,
    HistoryFilter? filter,
  }) => repository.history(limit: limit, offset: offset, filter: filter);
  @override
  Future<SaveResult> saveManual(ReviewedReceipt command) =>
      repository.saveManual(command);
  @override
  Future<SaveResult> saveOcr(ReviewedReceipt command) =>
      repository.saveOcr(command);
  @override
  Future<SaveResult> deleteReceipt(ReviewedReceiptDeletion command) =>
      repository.deleteReceipt(command);
  @override
  Future<SaveResult> replaceReceipt(
    ReviewedReceipt incoming,
    ReviewedReceiptDeletion duplicate,
  ) => repository.replaceReceipt(incoming, duplicate);
  @override
  Future<void> close() => repository.close();
}

/// Serializes all app reads/writes with backup preparation and activation.
final class WorkspaceStore
    implements
        HistoricalLinkStore,
        DashboardPreferences,
        LocalStore,
        LanSyncService,
        ReceiptReplacementStore,
        ConflictService,
        BackupService,
        CatalogService,
        PurchaseHistoryService,
        ProductComparisonService,
        SpendingService,
        SpendingDashboardService {
  WorkspaceStore(this.workspace);
  final ReceiptWorkspace workspace;
  Future<File> _ignoredFile() async {
    final identity = await workspace.repository.identity();
    return File(
      '${workspace.directory.path}/ignored-products-${identity.datasetId.value}',
    );
  }

  Future<Set<String>> _readIgnored(File file) async =>
      await file.exists() ? (await file.readAsLines()).toSet() : <String>{};
  @override
  Future<Set<String>> ignoredSuggestions() =>
      _run(() async => _readIgnored(await _ignoredFile()));
  @override
  Future<void> ignoreSuggestion(String digest, bool ignore) => _run(() async {
    final file = await _ignoredFile();
    final ignored = await _readIgnored(file);
    if (ignore) {
      ignored.add(digest);
    } else {
      ignored.remove(digest);
    }
    await file.writeAsString(ignored.join('\n'));
  });
  @override
  Future<List<StoredReceipt>> unlinkedReceipts(DurableId storeId) =>
      _run(() => workspace.repository.unlinkedReceipts(storeId));
  @override
  Future<List<SaveResult>> saveHistoricalLinks(
    List<ReviewedReceipt> commands,
  ) => _run(() => workspace.repository.saveHistoricalLinks(commands));
  File get _breakdownFile => File('${workspace.directory.path}/dashboard-mode');

  @override
  Future<SpendingBreakdownMode?> readBreakdown() => _run(() async {
    if (!await _breakdownFile.exists()) return null;
    final name = await _breakdownFile.readAsString();
    return SpendingBreakdownMode.values
        .where((mode) => mode.name == name)
        .firstOrNull;
  });

  @override
  Future<void> saveBreakdown(SpendingBreakdownMode mode) => _run(() async {
    await _breakdownFile.writeAsString(mode.name);
  });
  late final _lan = LanSyncEngine(
    host: Platform.isWindows,
    vault: ProtectedSyncVault(
      File('${workspace.directory.path}/sync-vault.sqlite'),
    ),
    local: LanLocal(
      current: () => _run(() async {
        final i = await workspace.repository.identity();
        return SyncBinding(i.datasetId, i.deviceId);
      }),
      state: (b) => _withSyncBinding(b, (r) => r.syncState()),
      adopt: (binding, dataset) => _withSyncBinding(
        binding,
        (repository) => repository.adoptEmptySyncDataset(
          expectedDataset: binding.dataset,
          expectedDevice: binding.device,
          phoneDataset: dataset,
        ),
      ),
      export: (b, s) => _withSyncBinding(b, (r) => r.exportSyncBatch(s)),
      apply: (b, packet) =>
          _withSyncBinding(b, (r) => r.applySyncBatch(packet)),
    ),
  );
  Future<T> _withSyncBinding<T>(
    SyncBinding binding,
    Future<T> Function(ReceiptRepository) action,
  ) => _run(() async {
    final r = workspace.repository, identity = await r.identity();
    if (!binding.active ||
        identity.datasetId != binding.dataset ||
        identity.deviceId != binding.device) {
      throw const LanFailure('datasetChanged');
    }
    return action(r);
  });
  @override
  Future<LanSyncInfo> syncInfo() => _lan.info();
  @override
  Future<List<String>> syncAddresses() => _lan.addresses();
  @override
  Future<LanSyncInfo> startSyncHost(String address) =>
      _lan.start(address, port: 45443);
  @override
  Future<void> stopSync() => _lan.stop();
  @override
  Future<void> pairSync(PairingOffer offer) => _lan.pair(offer);
  @override
  Future<void> retrySyncPair() => _lan.retryPair();
  @override
  Future<LanSyncResult> syncNow() => _lan.sync();
  @override
  Future<void> forgetSyncPeer() => _lan.forget();
  @override
  Future<void> resetSyncTrust() => _lan.resetTrust();
  @override
  Future<void> changeSyncEndpoint(String endpoint) =>
      _lan.changeEndpoint(endpoint);
  @override
  Future<ConflictStatus> conflictStatus() =>
      _run(() => workspace.repository.conflictStatus());
  @override
  Future<ConflictOverview> conflicts() =>
      _run(() => workspace.repository.conflicts());
  @override
  Future<SaveResult> resolveConflict(ReviewedConflictChoice choice) =>
      _run(() => workspace.repository.resolveConflict(choice));
  @override
  Future<ProductComparisonResult> productComparison(
    DurableId productId, {
    PurchaseDateRange? range,
  }) => _run(
    () => workspace.repository.productComparison(productId, range: range),
  );

  @override
  Future<SpendingDashboard> spendingDashboard(SpendingDashboardQuery query) =>
      _run(() => workspace.repository.spendingDashboard(query));
  @override
  Future<SpendingSummary> spendingSummary({HistoryFilter? filter}) =>
      _run(() => workspace.repository.spendingSummary(filter: filter));
  @override
  Future<PurchaseHistoryResult> purchaseHistory(
    DurableId storeId,
    DurableId productId, {
    PurchaseDateRange? range,
    int limit = 30,
    int offset = 0,
  }) => _run(
    () => workspace.repository.purchaseHistory(
      storeId,
      productId,
      range: range,
      limit: limit,
      offset: offset,
    ),
  );
  @override
  Future<List<StoredProductPurchase>> purchases(
    DurableId storeId,
    DurableId productId, {
    PurchaseDateRange? range,
    int limit = 30,
    int offset = 0,
  }) => _run(
    () => workspace.repository.purchases(
      storeId,
      productId,
      range: range,
      limit: limit,
      offset: offset,
    ),
  );
  @override
  Future<List<StoredProduct>> products(
    DurableId storeId, {
    int limit = 30,
    int offset = 0,
    String query = '',
  }) => _run(
    () => workspace.repository.products(
      storeId,
      limit: limit,
      offset: offset,
      query: query,
    ),
  );
  @override
  Future<List<StoredProductAlias>> aliases(
    DurableId storeId, {
    bool activeOnly = false,
    int limit = 30,
    int offset = 0,
    String query = '',
  }) => _run(
    () => workspace.repository.aliases(
      storeId,
      activeOnly: activeOnly,
      query: query,
      limit: limit,
      offset: offset,
    ),
  );
  @override
  Future<StoredProduct?> readProduct(DurableId id) =>
      _run(() => workspace.repository.readProduct(id));
  @override
  Future<StoredProductAlias?> readAlias(DurableId id) =>
      _run(() => workspace.repository.readAlias(id));
  @override
  Future<ProductAliasMatch?> matchAlias(DurableId storeId, String name) =>
      _run(() => workspace.repository.matchAlias(storeId, name));
  @override
  Future<SaveResult> saveProduct(
    ProductDocument document, {
    required DurableId mutationId,
  }) => _run(
    () => workspace.repository.saveProduct(document, mutationId: mutationId),
  );
  @override
  Future<SaveResult> saveAlias(
    ProductAliasDocument document, {
    required DurableId mutationId,
  }) => _run(
    () => workspace.repository.saveAlias(document, mutationId: mutationId),
  );

  Future<void> _tail = Future.value();
  bool _closed = false;
  Future<T> _run<T>(Future<T> Function() action) {
    if (_closed) return Future.error(const StorageFailure('workspaceClosed'));
    final result = _tail.then((_) {
      if (!workspace.usable) throw const StorageFailure('workspaceRestart');
      return action();
    });
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  bool get canReturnToPrevious => workspace.canReturnToPrevious;
  @override
  bool get datasetAvailable => workspace.datasetAvailable;
  @override
  Future<List<ReceiptBranch>> branches() =>
      _run(() => workspace.repository.branches());
  @override
  Future<List<StoredReceipt>> history({
    int limit = 30,
    int offset = 0,
    HistoryFilter? filter,
  }) => _run(
    () => workspace.repository.history(
      limit: limit,
      offset: offset,
      filter: filter,
    ),
  );
  @override
  Future<SaveResult> saveManual(ReviewedReceipt command) =>
      _run(() => workspace.repository.saveManual(command));
  @override
  Future<SaveResult> saveOcr(ReviewedReceipt command) =>
      _run(() => workspace.repository.saveOcr(command));
  @override
  Future<SaveResult> deleteReceipt(ReviewedReceiptDeletion command) =>
      _run(() => workspace.repository.deleteReceipt(command));
  @override
  Future<SaveResult> replaceReceipt(
    ReviewedReceipt incoming,
    ReviewedReceiptDeletion duplicate,
  ) => _run(() => workspace.repository.replaceReceipt(incoming, duplicate));
  @override
  Future<Uint8List> exportProtected(String password) =>
      _run(() => workspace.exportProtected(password));
  @override
  Future<BackupCandidate> prepareProtected(Uint8List file, String password) =>
      _run(() async {
        final preview = await workspace.prepare(file, password);
        return BackupCandidate(
          receipts: preview.receipts,
          deleted: preview.deleted,
          events: preview.events,
          token: preview,
          conflicts: preview.conflicts,
        );
      });
  @override
  Future<void> activateBackup(BackupCandidate candidate) =>
      _run(() => workspace.activate(candidate.token as RestorePreview));
  @override
  Future<void> discardBackup(BackupCandidate candidate) =>
      _run(() => workspace.discard(candidate.token as RestorePreview));
  @override
  Future<void> returnToPrevious() => _run(workspace.returnToPrevious);
  @override
  Future<void> close() {
    if (_closed) return _tail;
    _closed = true;
    return _tail = _tail.then((_) async {
      await _lan.stop();
      await workspace.close();
    });
  }
}

Future<LocalStore> openApplicationStore() async => WorkspaceStore(
  await ReceiptWorkspace.open(await getApplicationSupportDirectory()),
);

Future<LocalStore> openApplicationRecoveryStore() async => WorkspaceStore(
  await ReceiptWorkspace.open(
    await getApplicationSupportDirectory(),
    recoverActive: true,
  ),
);
