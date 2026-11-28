import 'dart:async';
import 'dart:io' show NetworkInterface, Platform;
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/util/connectivity.dart';

// `isConnectionFailure` lives next to the probe it shares its rule with, in
// util/connectivity.dart — a pure helper that must not depend on a provider.
// Re-exported here because this is where every caller already imports it from.
export 'package:hiiko/util/connectivity.dart' show isConnectionFailure;

part 'online_status_provider.g.dart';

/// Returns `true` when at least one non-loopback, non-link-local OS network
/// interface currently holds an IP address. Pure `dart:io` check with zero
/// network traffic, used to detect connectivity return while offline.
Future<bool> defaultIsNetworkInterfaceUp() async {
  try {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      includeLinkLocal: false,
    );
    for (final iface in interfaces) {
      if (iface.addresses.isNotEmpty) return true;
    }
    return false;
  } catch (_) {
    return false;
  }
}

/// Injectable OS network-interface check for connectivity-return detection.
final networkInterfaceUpProvider = Provider<Future<bool> Function()>(
  (_) => defaultIsNetworkInterfaceUp,
);

/// Polling interval for connectivity-return detection while offline.
///
/// Disabled (`null`) by default under `FLUTTER_TEST` so unrelated widget/unit
/// tests never leave pending timers behind; override in tests that verify
/// automatic offline -> online recovery.
final onlineReprobeIntervalProvider = Provider<Duration?>(
  (_) => Platform.environment.containsKey('FLUTTER_TEST')
      ? null
      : const Duration(seconds: 5),
);

/// The app's single keepAlive source of truth for "is the backend reachable
/// right now". Optimistic by default (`true`), kept live by an
/// `InterceptorsWrapper` on the shared api client (see `api_provider.dart`)
/// so ordinary request/response traffic maintains it without any screen
/// having to probe explicitly.
///
/// While `false`, monitors OS network interface state on
/// [onlineReprobeIntervalProvider] (doing zero HTTP calls while no interface is
/// up) and automatically calls [refresh] once connectivity returns or after a
/// transient timeout.
///
/// `build()` reads no other provider — this is what prevents mutual
/// synchronous initialisation with `Api.build()`, since the api client's
/// interceptor reads this notifier lazily inside its callbacks, never during
/// its own `build()`.
@Riverpod(keepAlive: true)
class OnlineStatus extends _$OnlineStatus {
  Timer? _reprobeTimer;
  bool _reprobeInFlight = false;
  bool _sawInterfaceDown = false;
  bool _probeSoonOnInterfaceUp = false;
  int _consecutiveFailedProbes = 0;
  int _ticksUntilNextRetry = 0;

  @override
  bool build() {
    ref.onDispose(_stopReprobeMonitor);
    return true;
  }

  void markOnline() {
    _stopReprobeMonitor();
    if (state != true) state = true;
  }

  void markOffline({bool isTimeout = false}) {
    if (isTimeout) {
      _probeSoonOnInterfaceUp = true;
    }
    if (state != false) state = false;
    _startReprobeMonitor();
  }

  /// Re-probes the backend directly (via [isBackendReachable]) and updates
  /// [state] to match, returning the fresh result. Runs post-build, so
  /// writing `state` here is always safe.
  Future<bool> refresh() async {
    final api = ref.read(apiProvider);
    final result = await isBackendReachable(api);
    if (!ref.mounted) return result;
    if (result) {
      _stopReprobeMonitor();
    } else {
      _startReprobeMonitor();
    }
    state = result;
    return result;
  }

  void _startReprobeMonitor() {
    if (_reprobeTimer != null || !ref.mounted) return;
    final interval = ref.read(onlineReprobeIntervalProvider);
    if (interval == null) return;
    _reprobeTimer = Timer.periodic(interval, (_) {
      unawaited(_onReprobeTick());
    });
  }

  void _stopReprobeMonitor() {
    _reprobeTimer?.cancel();
    _reprobeTimer = null;
    _reprobeInFlight = false;
    _sawInterfaceDown = false;
    _probeSoonOnInterfaceUp = false;
    _consecutiveFailedProbes = 0;
    _ticksUntilNextRetry = 0;
  }

  Future<void> _onReprobeTick() async {
    if (!ref.mounted || state == true) {
      _stopReprobeMonitor();
      return;
    }
    if (_reprobeInFlight) return;
    _reprobeInFlight = true;
    try {
      final interfaceUp = await ref.read(networkInterfaceUpProvider)();
      if (!ref.mounted || state == true) return;
      if (!interfaceUp) {
        _sawInterfaceDown = true;
        _ticksUntilNextRetry = 0;
        return;
      }

      if (_sawInterfaceDown || _probeSoonOnInterfaceUp) {
        _sawInterfaceDown = false;
        _probeSoonOnInterfaceUp = false;
        _consecutiveFailedProbes = 0;
        _ticksUntilNextRetry = 0;
      } else if (_ticksUntilNextRetry > 0) {
        _ticksUntilNextRetry--;
        return;
      }

      final online = await refresh();
      if (!ref.mounted || online) return;
      _consecutiveFailedProbes++;
      // Exponential tick backoff capped at 6 ticks (~30s at 5s interval).
      final nextDelayTicks = math.min(
        6,
        1 << math.min(_consecutiveFailedProbes, 3),
      );
      _ticksUntilNextRetry = math.max(0, nextDelayTicks - 1);
    } catch (_) {
      // Best-effort monitor: never throw out of a background timer tick.
    } finally {
      _reprobeInFlight = false;
    }
  }
}
