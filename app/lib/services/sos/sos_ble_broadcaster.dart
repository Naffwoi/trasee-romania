import 'dart:async';

import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/sos/sos_radio.dart';

/// Bluetooth side of the phone's own SOS. It drives the ONE app-wide
/// [BleMeshEngine] (the same instance the navigation screen uses) and holds
/// the radio per feature ([BleRadioFeature.mySosAdvert] while the alert is
/// advertised, [BleRadioFeature.cancelAdvert] while the cancel is broadcast),
/// so ending one never switches off what another still needs.
class SosBleBroadcaster implements SosRadio, SosRadioHealth {
  SosBleBroadcaster({
    BleMeshEngine Function()? engineFactory,
    this.cancelAdvertDuration = const Duration(minutes: 3, seconds: 10),
  }) : _engineFactory = engineFactory ?? BleMeshEngine.new;

  final BleMeshEngine Function() _engineFactory;

  /// How long the cancel packet is broadcast before its hold on the radio ends.
  final Duration cancelAdvertDuration;

  BleMeshEngine? _engine;
  bool _permissionAskedOnce = false;
  bool _advertHeld = false;
  bool _cancelHeld = false;
  String? _latestPublishId;
  Future<bool>? _permissionPrompt;
  Timer? _cancelTimer;

  BleMeshEngine get _e => _engine ??= _engineFactory();

  @override
  Stream<bool> get airState => _e.sosAirStateStream;

  /// Starts the emergency broadcast. Returns whether the radio is really
  /// broadcasting: supported platform, permission granted, adapter on and the
  /// native advertiser confirmed running.
  Future<bool> publish(BleSosAlertPacket packet) async {
    final engine = _e;
    final id = packet.clientSosId;
    // The newest id wins: an older publish still waiting on the permission
    // prompt must never replace it on the air.
    _latestPublishId = id;
    if (!engine.isSupportedPlatform) return false;
    if (engine.isOwnSosResolved(id)) return false;
    var granted = await engine.checkPermissions();
    if (!granted) {
      if (!_permissionAskedOnce) {
        _permissionAskedOnce = true;
        _permissionPrompt = engine.requestPermissions();
      }
      // A second publish shares the prompt that is already on screen.
      final prompt = _permissionPrompt;
      if (prompt != null) granted = await prompt;
    }
    if (!granted) return false;
    // The prompt may have been open while the id was cancelled or replaced:
    // nothing to broadcast, nothing to hold.
    if (_latestPublishId != id || engine.isOwnSosResolved(id)) return false;
    if (!_advertHeld) {
      _advertHeld = true;
      engine.retainFeature(BleRadioFeature.mySosAdvert);
    }
    final on = await engine.publishLocalSosAlert(
      packet,
      activateEmergencyMode: true,
    );
    // A cancel that landed while the radio started: the engine refused the
    // alert (or dropped it); nothing keeps the radio on for it.
    if (engine.isOwnSosResolved(id) && !engine.hasLocalSosAlertFrame) {
      await _releaseAdvert(engine);
    }
    return on;
  }

  @override
  Future<bool> publishAlert(BleSosAlertPacket packet) => publish(packet);

  /// Stops advertising the alert and lets go of the radio (it stays on only
  /// while another feature, such as navigation, still holds it).
  @override
  Future<void> stopAlert(String clientSosId) async {
    final engine = _engine;
    if (engine == null) return;
    final stopped = await engine.stopLocalSosAlert(clientSosId: clientSosId);
    if (stopped) await _releaseAdvert(engine);
  }

  /// Broadcasts the cancel packet for a few minutes, then lets go of the radio.
  @override
  Future<void> publishResolved(BleSosResolvedPacket packet) async {
    final engine = _e;
    if (!engine.isSupportedPlatform) return;
    if (!_cancelHeld) {
      _cancelHeld = true;
      engine.retainFeature(BleRadioFeature.cancelAdvert);
    }
    _cancelTimer?.cancel();
    _cancelTimer = Timer(cancelAdvertDuration, () {
      unawaited(_releaseCancel());
    });
    await engine.publishLocalSosResolved(packet);
    // The alert frame is gone once its cancel is broadcast.
    if (!engine.hasLocalSosAlertFrame) await _releaseAdvert(engine);
  }

  Future<void> _releaseAdvert(BleMeshEngine engine) async {
    if (!_advertHeld) return;
    _advertHeld = false;
    await engine.releaseFeature(BleRadioFeature.mySosAdvert);
  }

  Future<void> _releaseCancel() async {
    _cancelTimer?.cancel();
    _cancelTimer = null;
    final engine = _engine;
    if (engine == null || !_cancelHeld) return;
    _cancelHeld = false;
    // The cancel window is over: an advert hold that outlived the alert (a
    // publish that raced the cancel) must not keep the radio on.
    if (!engine.hasLocalSosAlertFrame) await _releaseAdvert(engine);
    await engine.releaseFeature(BleRadioFeature.cancelAdvert);
  }

  /// Lets go of everything this broadcaster holds. The engine is shared and is
  /// not disposed here.
  Future<void> release() async {
    final engine = _engine;
    await _releaseCancel();
    if (engine != null) await _releaseAdvert(engine);
  }

  Future<void> dispose() => release();
}
