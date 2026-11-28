import 'dart:async';

import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';

/// What the SOS controller needs from the Bluetooth radio. There is one radio
/// (the app-wide [BleMeshEngine]), driven through the shared broadcaster.
abstract class SosRadio {
  /// Starts or refreshes the emergency broadcast. Returns whether the alert is
  /// really on the air (supported platform, permission, adapter on, native
  /// advertiser running).
  Future<bool> publishAlert(BleSosAlertPacket packet);

  /// Broadcasts the preimage-authenticated cancel for a few minutes.
  Future<void> publishResolved(BleSosResolvedPacket packet);

  /// Stops advertising the alert [clientSosId] without a cancel packet.
  Future<void> stopAlert(String clientSosId);
}

/// Optional capability of a [SosRadio]: reports when the own-SOS air state
/// changes. `false` = nothing is broadcasting any more (adapter off, advertiser
/// failure); `true` = the adapter is back and the alert must be advertised
/// again.
abstract interface class SosRadioHealth {
  Stream<bool> get airState;
}

/// Routes the controller's radio calls to the shared [SosRadio].
class SosRadioRouter implements SosRadio, SosRadioHealth {
  SosRadioRouter({required SosRadio fallback}) : _fallback = fallback;

  final SosRadio _fallback;

  SosRadio get current => _fallback;

  /// Air state of the fallback radio (when it reports one).
  @override
  Stream<bool> get airState => _air.stream;

  final StreamController<bool> _air = StreamController<bool>.broadcast();
  final Map<SosRadio, StreamSubscription<bool>> _airSubs =
      <SosRadio, StreamSubscription<bool>>{};

  void _watch(SosRadio radio) {
    if (radio is! SosRadioHealth || _airSubs.containsKey(radio)) return;
    _airSubs[radio] = (radio as SosRadioHealth).airState.listen((ok) {
      if (!_air.isClosed) _air.add(ok);
    });
  }

  /// Starts forwarding the radio's air state (idempotent).
  void watchAir() {
    if (_air.isClosed) return;
    _watch(_fallback);
  }

  /// Cancels forwarded air-state subscriptions and closes the broadcast stream.
  void dispose() {
    for (final sub in _airSubs.values) {
      unawaited(sub.cancel());
    }
    _airSubs.clear();
    if (!_air.isClosed) {
      unawaited(_air.close());
    }
  }

  @override
  Future<bool> publishAlert(BleSosAlertPacket packet) =>
      current.publishAlert(packet);

  @override
  Future<void> publishResolved(BleSosResolvedPacket packet) =>
      current.publishResolved(packet);

  @override
  Future<void> stopAlert(String clientSosId) => current.stopAlert(clientSosId);
}
