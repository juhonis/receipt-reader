import 'sync/lan_sync.dart';
export 'sync/lan_sync.dart'
    show LanSyncInfo, LanSyncResult, PairingOffer, LanFailure;

abstract interface class LanSyncService {
  Future<LanSyncInfo> syncInfo();
  Future<List<String>> syncAddresses();
  Future<LanSyncInfo> startSyncHost(String address);
  Future<void> stopSync();
  Future<void> pairSync(PairingOffer offer);
  Future<void> retrySyncPair();
  Future<LanSyncResult> syncNow();
  Future<void> forgetSyncPeer();
  Future<void> resetSyncTrust();
  Future<void> changeSyncEndpoint(String endpoint);
}
