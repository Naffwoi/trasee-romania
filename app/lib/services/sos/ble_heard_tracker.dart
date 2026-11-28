/// Remembers, per alert, the newest Bluetooth packet stamp heard and when it
/// was heard, so multi-hop echoes of an old packet are not mistaken for a
/// fresh sign of life, and a BLE-only alert nobody hears from anymore can be
/// dropped.
class BleHeardTracker {
  BleHeardTracker({DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// A BLE-only alert not heard with a newer stamp for this long, and not
  /// listed as active by the server, is no longer shown.
  static const Duration staleAfter = Duration(minutes: 30);

  final DateTime Function() _now;
  final Map<String, int> _stamp = <String, int>{};
  final Map<String, DateTime> _heardAt = <String, DateTime>{};

  /// Records a heard packet of [clientSosId] stamped [stampEpochSec]. Returns
  /// true only when the stamp is strictly newer than any heard before (or the
  /// first one): only then is it a fresh sign of life.
  bool noteHeard(String clientSosId, int stampEpochSec) {
    final prev = _stamp[clientSosId];
    if (prev != null && stampEpochSec <= prev) return false;
    _stamp[clientSosId] = stampEpochSec;
    _heardAt[clientSosId] = _now();
    return true;
  }

  /// Whether no newer stamp was heard for [staleAfter]. An id never heard is
  /// not stale: nothing is known about it.
  bool isStale(String clientSosId) {
    final at = _heardAt[clientSosId];
    if (at == null) return false;
    return _now().difference(at) >= staleAfter;
  }

  /// Whether a BLE-only alert is a phantom to drop: nothing newer heard for
  /// [staleAfter], the phone is online and the server's summary does not list
  /// it as active ([listedByServer]). Offline, or while the server lists it,
  /// it is kept.
  bool isPhantom(
    String? clientSosId, {
    required bool online,
    required bool listedByServer,
  }) =>
      online &&
      !listedByServer &&
      clientSosId != null &&
      clientSosId.isNotEmpty &&
      isStale(clientSosId);
}
