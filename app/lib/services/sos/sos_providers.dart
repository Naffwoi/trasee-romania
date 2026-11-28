import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/sos/clock_jump_guard.dart';
import 'package:hiiko/services/sos/sos_ble_broadcaster.dart';
import 'package:hiiko/services/sos/sos_radio.dart';
import 'package:hiiko/services/sos/sos_sender.dart';
import 'package:hiiko/services/trail_live_service.dart';

/// Single store for the phone's own SOS (the "my SOS" slot, the pending
/// cancels and the cancelled ids), shared by every screen.
///
/// Its local timestamps follow the phone clock through a [ClockJumpGuard]: a
/// wall clock that is set or corrected never makes an age wrong.
final sosOutboxProvider = Provider<SosOutboxAndRelayStore>((ref) {
  final clock = ref.watch(sosClockProvider);
  return SosOutboxAndRelayStore(
    nowEpochSec: () => clock().toUtc().millisecondsSinceEpoch ~/ 1000,
    clockGuard: ClockJumpGuard(wallClock: clock),
  );
});

/// The ONE Bluetooth engine of the app. The SOS broadcaster and the navigation
/// screen both drive it (navigation only configures group / relay features on
/// it); each feature retains and releases the radio, so none can stop another's.
final bleMeshEngineProvider = Provider<BleMeshEngine>((ref) {
  final outbox = ref.watch(sosOutboxProvider);
  final engine = BleMeshEngine(knownClaimHashLookup: outbox.lookupClaimHash);
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
});

final sosBleBroadcasterProvider = Provider<SosBleBroadcaster>((ref) {
  final b = SosBleBroadcaster(
    engineFactory: () => ref.read(bleMeshEngineProvider),
  );
  ref.onDispose(() => unawaited(b.dispose()));
  return b;
});

/// The one radio the controller talks to: the shared broadcaster over the
/// app-wide engine.
final sosRadioProvider = Provider<SosRadioRouter>((ref) {
  final router = SosRadioRouter(fallback: ref.watch(sosBleBroadcasterProvider));
  ref.onDispose(router.dispose);
  return router;
});

/// Wall clock of the SOS pipeline (a test seam).
final sosClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Builds the create pipeline from app-wide dependencies. Used only by
/// `MySosController`.
final sosSenderProvider = Provider<SosSender>((ref) {
  final radio = ref.watch(sosRadioProvider);
  final clock = ref.watch(sosClockProvider);
  return SosSender(
    outbox: ref.watch(sosOutboxProvider),
    liveService: () => ref.read(trailLiveServiceProvider),
    deviceToken: () {
      final service = ref.read(trailLiveServiceProvider);
      return service != null
          ? service.getDeviceToken()
          : LiveDeviceTokenStore.getOrCreateToken();
    },
    publishBle: radio.publishAlert,
    stopBle: radio.stopAlert,
    nowEpochSec: () {
      final outbox = ref.read(sosOutboxProvider);
      outbox.checkClock();
      return clock().toUtc().millisecondsSinceEpoch ~/ 1000;
    },
  );
});

class MySosState {
  const MySosState({
    this.active,
    this.submitting = false,
    this.failed = false,
    this.resendPending = false,
  });

  /// The phone's own alert, while it is active.
  final SosAlertModel? active;
  final bool submitting;

  /// True after a send that reached nobody: the UI shows the persistent
  /// "call 112 / Salvamont" message until dismissed or a later send succeeds.
  final bool failed;

  /// "Resend SOS" was tapped and the server has not taken it yet (offline):
  /// the controller keeps retrying, also after an app restart; the button shows
  /// a waiting state instead of a second tap.
  final bool resendPending;

  /// The server let the alert expire on its own (never "rescued"): the alert
  /// is kept, still advertised over Bluetooth, and the person can resend it.
  bool get serverExpired => active?.status == 'expired';

  MySosState copyWith({
    SosAlertModel? active,
    bool clearActive = false,
    bool? submitting,
    bool? failed,
    bool? resendPending,
  }) => MySosState(
    active: clearActive ? null : (active ?? this.active),
    submitting: submitting ?? this.submitting,
    failed: failed ?? this.failed,
    resendPending: resendPending ?? this.resendPending,
  );
}
