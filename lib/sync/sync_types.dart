class LanFailure implements Exception {
  const LanFailure(this.code);
  final String code;
  @override
  String toString() => 'LanFailure($code)';
}

abstract interface class SyncVault {
  Future<Map<String, dynamic>> read();
  Future<void> write(Map<String, dynamic> value);
}
