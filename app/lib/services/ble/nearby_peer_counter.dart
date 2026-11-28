import 'dart:async';

import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, visibleForTesting;

/// Tracks distinct BLE [peerId]s seen within a sliding [window] (2 minutes by
/// default).
///
/// Notifies [count] listeners only when the distinct count changes or entries
/// expire, and runs a periodic [cleanupInterval] (15 s) timer strictly while
/// `count > 0` (stopping the timer immediately when `count` reaches `0`).
class NearbyPeerCounter {
  NearbyPeerCounter({
    DateTime Function()? clock,
    this.window = defaultWindow,
    this.cleanupInterval = defaultCleanupInterval,
  }) : _clock = clock ?? DateTime.now;

  static const Duration defaultWindow = Duration(minutes: 2);
  static const Duration defaultCleanupInterval = Duration(seconds: 15);

  final DateTime Function() _clock;
  final Duration window;
  final Duration cleanupInterval;

  final Map<String, DateTime> _lastSeenByPeer = <String, DateTime>{};
  final ValueNotifier<int> _count = ValueNotifier<int>(0);
  Timer? _cleanupTimer;
  bool _disposed = false;

  /// Live count of distinct peers seen within [window].
  ValueListenable<int> get count => _count;

  /// Whether the periodic cleanup ticker is currently active.
  @visibleForTesting
  bool get isTickerActive => _cleanupTimer?.isActive ?? false;

  /// Records a sighting of [peerId] at the current [clock] instant.
  void record(String peerId) {
    if (_disposed) return;
    final id = peerId.trim();
    if (id.isEmpty) return;

    final now = _clock();
    _evictExpiredAt(now);
    _lastSeenByPeer[id] = now;
    _syncCountAndTimer();
  }

  /// Clears all tracked peers and stops the cleanup ticker immediately.
  void clear() {
    if (_disposed) return;
    _lastSeenByPeer.clear();
    _stopTimer();
    if (_count.value != 0) {
      _count.value = 0;
    }
  }

  /// Cancels any active timer and disposes [count].
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _stopTimer();
    _lastSeenByPeer.clear();
    _count.dispose();
  }

  void _onTick(Timer _) {
    if (_disposed) {
      _stopTimer();
      return;
    }
    _evictExpiredAt(_clock());
    _syncCountAndTimer();
  }

  void _evictExpiredAt(DateTime now) {
    if (_lastSeenByPeer.isEmpty) return;
    _lastSeenByPeer.removeWhere((_, seenAt) {
      if (now.isBefore(seenAt)) return false;
      return now.difference(seenAt) >= window;
    });
    _lastSeenByPeer.updateAll(
      (_, seenAt) => now.isBefore(seenAt) ? now : seenAt,
    );
  }

  void _syncCountAndTimer() {
    final next = _lastSeenByPeer.length;
    if (next == 0) {
      _stopTimer();
    } else if (_cleanupTimer == null || !_cleanupTimer!.isActive) {
      _cleanupTimer = Timer.periodic(cleanupInterval, _onTick);
    }
    if (_count.value != next) {
      _count.value = next;
    }
  }

  void _stopTimer() {
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
  }
}
