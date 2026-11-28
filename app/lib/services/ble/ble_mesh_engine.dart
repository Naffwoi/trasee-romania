import 'dart:async';
import 'dart:collection';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, debugPrint, kIsWeb;
import 'package:flutter/services.dart'
    show EventChannel, MethodChannel, MissingPluginException, PlatformException;
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/nearby_peer_counter.dart';

/// Shared platform channel names matching `BleProximityPlugin.kt` and
/// `BleProximityPlugin.swift`.
const MethodChannel bleProximityMethodChannel = MethodChannel(
  'ro.hiiko.app/ble_proximity',
);

const EventChannel bleProximityEventChannel = EventChannel(
  'ro.hiiko.app/ble_proximity/events',
);

/// Adaptive radio duty-cycle modes managed by [BleMeshEngine].
enum BleRadioMode {
  /// Completely off outside navigation when no SOS or group is active (`0%` battery).
  idleOff,

  /// Low-power listener during solo trail navigation (`~1.5%/h`), scanning for
  /// nearby offline SOS alerts and acting as a Store-and-Forward mule.
  passiveTrailGuard,

  /// Balanced advertise + scan cycle for active hiking groups (`~3%/h`).
  groupMeshNormal,

  /// High-power emergency SOS broadcast: starts with a 3-minute `100 ms`
  /// `LOW_LATENCY` burst (re-triggered for 60s on peer detection) and steps down
  /// automatically to `250 ms` high-power sustained survival mode (`sos_sustained`).
  sosEmergencyActive,
}

/// Sub-phase of [BleRadioMode.sosEmergencyActive].
enum BleSosPowerPhase { inactive, burstLowLatency, sustainedSurvival }

/// Snapshot returned by native `getState`.
class BleNativeState {
  const BleNativeState({
    required this.supported,
    required this.adapterOn,
    required this.permissionsGranted,
    required this.running,
    this.advertising,
    this.advertiseError,
  });

  static const BleNativeState unsupported = BleNativeState(
    supported: false,
    adapterOn: false,
    permissionsGranted: false,
    running: false,
    advertising: false,
  );

  final bool supported;
  final bool adapterOn;
  final bool permissionsGranted;
  final bool running;

  /// Whether the native advertiser is really on the air. `null` when the
  /// native side predates this field (then only [running] can be checked).
  final bool? advertising;

  /// Last advertiser failure code the native side saw (Android
  /// `AdvertiseCallback.ADVERTISE_FAILED_*`, iOS error code), or `null` when
  /// the last start worked / none was reported.
  final int? advertiseError;

  factory BleNativeState.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return unsupported;
    return BleNativeState(
      supported: map['supported'] == true,
      adapterOn: map['adapterOn'] == true,
      permissionsGranted: map['permissionsGranted'] == true,
      running: map['running'] == true,
      advertising: map['advertising'] is bool
          ? map['advertising'] as bool
          : null,
      advertiseError: map['advertiseError'] is num
          ? (map['advertiseError'] as num).toInt()
          : null,
    );
  }
}

/// A user of the one app-wide radio. Each feature that needs the radio
/// retains it and releases it when done; the radio is switched off only when
/// the last feature lets go, so one user can never stop another's.
enum BleRadioFeature {
  /// The phone's own SOS advert.
  mySosAdvert,

  /// The few minutes of broadcasting the cancel (`PKT_SOS_RESOLVED`).
  cancelAdvert,

  /// The navigation screen's group / relay mesh.
  navigationMesh,

  /// Passive scan while the full-screen SOS sheet is open.
  sosScreenScan,

  /// Passive scan while the app is in the foreground, so a nearby SOS is
  /// heard without a hike (02-amendments AM-5).
  appSosListen,
}

/// Whether the phone's Bluetooth is switched on (not the app's permission).
enum AdapterPower { on, off, unknown, unsupported }

/// Orchestrates dual-role BLE mesh transport, 4 adaptive radio power modes,
/// 256-slot packet deduplication, and jittered multi-hop relaying over
/// `ro.hiiko.app/ble_proximity`.
class BleMeshEngine {
  BleMeshEngine({
    MethodChannel methodChannel = bleProximityMethodChannel,
    EventChannel eventChannel = bleProximityEventChannel,
    Stream<Object?>? eventStreamOverride,
    bool? isSupportedPlatform,
    BlePacketDeduplicator? deduplicator,
    String? Function(String clientSosId)? knownClaimHashLookup,
    math.Random? random,
    int Function()? nowEpochSec,
    DateTime Function()? clock,
    this.sosBurstDuration = const Duration(minutes: 3),
    this.sosProximityReburstDuration = const Duration(seconds: 60),
    this.peerSeenReburstThrottle = const Duration(seconds: 30),
    this.channelTimeout = const Duration(seconds: 5),
    this.advertConfirmWait = const Duration(seconds: 6),
    this.advertConfirmPoll = const Duration(milliseconds: 250),
  }) : _methodChannel = methodChannel,
       _eventChannel = eventChannel,
       _eventStreamOverride = eventStreamOverride,
       _isSupportedPlatform =
           isSupportedPlatform ??
           (!kIsWeb && (Platform.isAndroid || Platform.isIOS)),
       _deduplicator =
           deduplicator ?? BlePacketDeduplicator(nowEpochSec: nowEpochSec),
       _knownClaimHashLookup = knownClaimHashLookup,
       _random = random ?? math.Random(),
       _nowEpochSec = nowEpochSec ?? _defaultNowSec,
       _clock = clock ?? DateTime.now,
       _nearbyPeerCounter = NearbyPeerCounter(
         clock:
             clock ??
             (nowEpochSec != null
                 ? () => DateTime.fromMillisecondsSinceEpoch(
                     nowEpochSec() * 1000,
                     isUtc: true,
                   )
                 : null),
       );

  static const int minSosRelayJitterMs = 80;
  static const int maxSosRelayJitterMs = 350;
  static const int minGroupRelayJitterMs = 250;
  static const int maxGroupRelayJitterMs = 800;
  static const int _maxCachedRelayedFrames = 6;

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final Stream<Object?>? _eventStreamOverride;
  final bool _isSupportedPlatform;
  final BlePacketDeduplicator _deduplicator;
  final String? Function(String clientSosId)? _knownClaimHashLookup;
  final math.Random _random;
  final int Function() _nowEpochSec;
  final DateTime Function() _clock;

  final Duration sosBurstDuration;
  final Duration sosProximityReburstDuration;
  final Duration peerSeenReburstThrottle;
  final Duration channelTimeout;

  /// How long [publishLocalSosAlert] waits for the native side to report the
  /// advertiser as running before it answers `false`.
  final Duration advertConfirmWait;
  final Duration advertConfirmPoll;

  final StreamController<BleGroupPosPacket> _groupPosCtrl =
      StreamController<BleGroupPosPacket>.broadcast();
  final StreamController<BleSosAlertPacket> _sosAlertCtrl =
      StreamController<BleSosAlertPacket>.broadcast();
  final StreamController<BleSosAckPacket> _sosAckCtrl =
      StreamController<BleSosAckPacket>.broadcast();
  final StreamController<BleSosResolvedPacket> _sosResolvedCtrl =
      StreamController<BleSosResolvedPacket>.broadcast();

  final ValueNotifier<bool> _adapterOn = ValueNotifier<bool>(false);

  /// Own-SOS air state: `false` when the adapter turned off or the native
  /// advertiser failed, `true` when the adapter came back (the alert must be
  /// advertised again). A successful advertiser start is not reported.
  final StreamController<bool> _sosAirCtrl = StreamController<bool>.broadcast();
  final StreamController<bool> _advertiseStateCtrl =
      StreamController<bool>.broadcast();
  final Set<String> _resolvedOwnIds = <String>{};
  final ValueNotifier<BleRadioMode> _radioMode = ValueNotifier<BleRadioMode>(
    BleRadioMode.idleOff,
  );
  final ValueNotifier<BleSosPowerPhase> _sosPowerPhase =
      ValueNotifier<BleSosPowerPhase>(BleSosPowerPhase.inactive);
  final NearbyPeerCounter _nearbyPeerCounter;

  StreamSubscription<Object?>? _eventSubscription;
  Timer? _sosBurstTimer;
  Timer? _resolvedExpiryTimer;
  DateTime? _sosResolvedBroadcastUntil;
  BleRadioMode? _deferredRadioModeAfterResolved;
  DateTime? _peerSeenReburstCooldownUntil;

  /// `clientSosId` the current burst belongs to. A different id is a new SOS
  /// and always starts with the full burst, even right after a cancel.
  String? _burstClientSosId;
  final Set<Timer> _pendingRelayTimers = <Timer>{};

  bool _nativeRunning = false;
  bool _nativeStartAttempted = false;
  bool _disposed = false;
  final Map<BleRadioFeature, int> _featureHolds = <BleRadioFeature, int>{};

  GroupBleCipher? _groupCipher;
  String? _selfGroupMemberIdHex;

  Uint8List? _localGroupPosFrame;
  BleSosAlertPacket? _localSosAlert;
  Uint8List? _localSosAlertFrame;
  BleSosAckPacket? _localSosAck;
  Uint8List? _localSosAckFrame;
  BleSosResolvedPacket? _localSosResolved;
  Uint8List? _localSosResolvedFrame;

  final LinkedHashMap<String, Uint8List> _relayedSosFrames =
      LinkedHashMap<String, Uint8List>();
  final LinkedHashMap<String, Uint8List> _relayedAckFrames =
      LinkedHashMap<String, Uint8List>();
  final LinkedHashMap<String, Uint8List> _relayedGroupFrames =
      LinkedHashMap<String, Uint8List>();

  static int _defaultNowSec() =>
      DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;

  bool get isSupportedPlatform => _isSupportedPlatform;

  BlePacketDeduplicator get deduplicator => _deduplicator;

  BleRadioMode get radioMode => _radioMode.value;

  BleSosPowerPhase get sosPowerPhase => _sosPowerPhase.value;

  ValueListenable<bool> get adapterOnListenable => _adapterOn;

  ValueListenable<int> get nearbyPeerCount => _nearbyPeerCounter.count;

  Stream<bool> get sosAirStateStream => _sosAirCtrl.stream;

  Stream<BleGroupPosPacket> get onGroupPosReceived => _groupPosCtrl.stream;

  Stream<BleSosAlertPacket> get onSosAlertReceived => _sosAlertCtrl.stream;

  Stream<BleSosAckPacket> get onSosAckReceived => _sosAckCtrl.stream;

  Stream<BleSosResolvedPacket> get onSosResolvedReceived =>
      _sosResolvedCtrl.stream;

  String _nativeModeWireString() {
    switch (_radioMode.value) {
      case BleRadioMode.idleOff:
        return 'idle_off';
      case BleRadioMode.passiveTrailGuard:
        return 'passive_guard';
      case BleRadioMode.groupMeshNormal:
        return 'group_normal';
      case BleRadioMode.sosEmergencyActive:
        return _sosPowerPhase.value == BleSosPowerPhase.burstLowLatency
            ? 'sos_emergency'
            : 'sos_sustained';
    }
  }

  /// Queries native BLE support, adapter power state, and permission status.
  Future<BleNativeState> getState() async {
    if (!_isSupportedPlatform || _disposed) {
      return BleNativeState.unsupported;
    }
    try {
      final raw = await _methodChannel
          .invokeMethod<Map<Object?, Object?>>('getState')
          .timeout(channelTimeout);
      final parsed = BleNativeState.fromMap(raw);
      _adapterOn.value = parsed.adapterOn;
      return parsed;
    } catch (e) {
      debugPrint('BleMeshEngine.getState failed: $e');
      return BleNativeState.unsupported;
    }
  }

  /// Checks whether runtime Bluetooth permissions are already granted without
  /// triggering an OS permission dialog.
  Future<bool> checkPermissions() async {
    if (!_isSupportedPlatform || _disposed) return false;
    try {
      final granted = await _methodChannel
          .invokeMethod<bool>('checkPermissions')
          .timeout(channelTimeout);
      return granted ?? false;
    } catch (e) {
      debugPrint('BleMeshEngine.checkPermissions failed: $e');
      return false;
    }
  }

  /// Reads the Bluetooth switch without showing any system dialog.
  Future<AdapterPower> getAdapterPower() async {
    if (!_isSupportedPlatform || _disposed) return AdapterPower.unsupported;
    try {
      final raw = await _methodChannel
          .invokeMethod<String>('getAdapterPower')
          .timeout(const Duration(seconds: 3));
      return switch (raw) {
        'on' => AdapterPower.on,
        'off' => AdapterPower.off,
        'unsupported' => AdapterPower.unsupported,
        _ => AdapterPower.unknown,
      };
    } catch (e) {
      debugPrint('BleMeshEngine.getAdapterPower failed: $e');
      return AdapterPower.unknown;
    }
  }

  /// Android: system "turn on Bluetooth" dialog, true when it is on after.
  /// iOS: shows the system alert that leads to Settings; true when shown.
  Future<bool> requestEnableAdapter() async {
    if (!_isSupportedPlatform || _disposed) return false;
    try {
      final ok = await _methodChannel
          .invokeMethod<bool>('requestEnableAdapter')
          .timeout(const Duration(seconds: 60));
      return ok ?? false;
    } catch (e) {
      debugPrint('BleMeshEngine.requestEnableAdapter failed: $e');
      return false;
    }
  }

  /// Requests runtime Bluetooth permissions on Android 12+ / iOS CoreBluetooth.
  Future<bool> requestPermissions() async {
    if (!_isSupportedPlatform || _disposed) return false;
    try {
      final granted = await _methodChannel
          .invokeMethod<bool>('requestPermissions')
          .timeout(const Duration(seconds: 30));
      return granted ?? false;
    } catch (e) {
      debugPrint('BleMeshEngine.requestPermissions failed: $e');
      return false;
    }
  }

  /// Configures or clears the active group cipher (`HKDF-SHA256` from 6-char code)
  /// and self `memberId` (`12` hex chars) for `PKT_GROUP_POS` encryption/decryption.
  void configureGroupSession({String? groupCode, String? selfMemberIdHex}) {
    final trimmed = groupCode?.trim().toUpperCase();
    if (trimmed == null || trimmed.isEmpty) {
      _groupCipher = null;
      _selfGroupMemberIdHex = null;
      _localGroupPosFrame = null;
      return;
    }
    _groupCipher = GroupBleCipher.fromGroupCode(trimmed);
    _selfGroupMemberIdHex = selfMemberIdHex?.trim().toLowerCase();
  }

  /// Transitions the BLE dual-role transport between the 4 radio power modes.
  Future<bool> setRadioMode(BleRadioMode mode) async {
    if (_disposed) return false;
    if (!_isSupportedPlatform) {
      _radioMode.value = BleRadioMode.idleOff;
      _sosPowerPhase.value = BleSosPowerPhase.inactive;
      return false;
    }

    if (mode == BleRadioMode.idleOff) {
      await stop();
      return true;
    }

    // While a cancel/resolved frame is still being broadcast at high power,
    // defer any downgrade to a lower radio mode until the broadcast ends.
    final resolvedUntil = _sosResolvedBroadcastUntil;
    if (resolvedUntil != null &&
        _clock().isBefore(resolvedUntil) &&
        mode.index < _radioMode.value.index) {
      _deferredRadioModeAfterResolved = mode;
      return true;
    }

    if (mode == BleRadioMode.sosEmergencyActive) {
      _deferredRadioModeAfterResolved = null;
    }

    final previousMode = _radioMode.value;
    _radioMode.value = mode;

    if (mode == BleRadioMode.sosEmergencyActive) {
      if (previousMode != BleRadioMode.sosEmergencyActive ||
          _sosPowerPhase.value == BleSosPowerPhase.inactive) {
        _enterSosBurstPhase(sosBurstDuration);
      }
    } else {
      _cancelSosBurstTimer();
      _peerSeenReburstCooldownUntil = null;
      _sosPowerPhase.value = BleSosPowerPhase.inactive;
    }

    _ensureEventSubscription();
    return _syncOrStartNative();
  }

  /// Whether [feature] currently holds the radio.
  bool isFeatureHeld(BleRadioFeature feature) =>
      (_featureHolds[feature] ?? 0) > 0;

  /// Marks the radio as needed by [feature]. Counted: every call needs one
  /// [releaseFeature].
  void retainFeature(BleRadioFeature feature) {
    if (_disposed) return;
    _featureHolds[feature] = (_featureHolds[feature] ?? 0) + 1;
    if ((feature == BleRadioFeature.sosScreenScan ||
            feature == BleRadioFeature.appSosListen) &&
        _radioMode.value == BleRadioMode.idleOff &&
        _isSupportedPlatform) {
      unawaited(setRadioMode(BleRadioMode.passiveTrailGuard));
    }
  }

  /// Lets go of one hold of [feature]. The radio is switched off only when no
  /// feature holds it any more, and drops back to [_restingMode] when
  /// remaining holders do not need the current non-emergency mode.
  Future<void> releaseFeature(BleRadioFeature feature) async {
    final held = _featureHolds[feature] ?? 0;
    if (held <= 0) return;
    if (held == 1) {
      _featureHolds.remove(feature);
    } else {
      _featureHolds[feature] = held - 1;
    }
    if (_disposed) return;
    if (_featureHolds.isEmpty) {
      await stop();
    } else if (_radioMode.value != BleRadioMode.sosEmergencyActive) {
      final target = _restingMode;
      if (target.index < _radioMode.value.index) {
        await setRadioMode(target);
      }
    }
  }

  /// Where the radio rests when the emergency broadcast ends: the group mesh
  /// while navigation runs a group, otherwise the passive guard.
  BleRadioMode get _restingMode =>
      isFeatureHeld(BleRadioFeature.navigationMesh) && _groupCipher != null
      ? BleRadioMode.groupMeshNormal
      : BleRadioMode.passiveTrailGuard;

  /// Stops scanning, advertising, and GATT server, returning to [BleRadioMode.idleOff].
  Future<void> stop() async {
    if (_disposed) return;
    _cancelAllTimers();
    _radioMode.value = BleRadioMode.idleOff;
    _sosPowerPhase.value = BleSosPowerPhase.inactive;
    if (!_advertiseStateCtrl.isClosed) {
      _advertiseStateCtrl.add(false);
    }
    final wasRunning = _nativeRunning || _nativeStartAttempted;
    _nativeRunning = false;
    _nativeStartAttempted = false;

    final sub = _eventSubscription;
    _eventSubscription = null;
    if (sub != null) {
      try {
        await sub.cancel();
      } catch (_) {}
    }

    if (!_isSupportedPlatform || !wasRunning) return;
    try {
      await _methodChannel
          .invokeMethod<Object?>('stopDualRole')
          .timeout(channelTimeout);
    } on MissingPluginException {
      // Safe in headless tests without a mock handler.
    } on PlatformException catch (e) {
      debugPrint('BleMeshEngine.stop failed: $e');
    } catch (e) {
      debugPrint('BleMeshEngine.stop error: $e');
    }
  }

  /// Encrypts and publishes the user's latest group position (`PKT_GROUP_POS`).
  Future<void> publishLocalGroupPosition(
    BleGroupPosPacket packet, {
    bool pushImmediately = true,
  }) async {
    if (_disposed || !_isSupportedPlatform) return;
    final cipher = _groupCipher;
    if (cipher == null) return;
    _selfGroupMemberIdHex ??= packet.memberIdHex.trim().toLowerCase();
    final encoded = packet.encode(cipher, random: _random);
    _localGroupPosFrame = encoded;
    if (_radioMode.value != BleRadioMode.idleOff) {
      await _syncOrStartNative(pushFrame: pushImmediately ? encoded : null);
    }
  }

  /// Publishes an active `PKT_SOS_ALERT` (`0x02`) and optionally switches
  /// immediately to [BleRadioMode.sosEmergencyActive].
  /// Returns `true` only when the alert is really on the air: the native
  /// advertiser started (or was updated) and the Bluetooth adapter is on.
  Future<bool> publishLocalSosAlert(
    BleSosAlertPacket alert, {
    bool activateEmergencyMode = true,
  }) async {
    if (_disposed) return false;
    // A cancelled alert is never put back on the air: a position republish
    // that lost the race with the cancel must not swap the cancel frame for
    // the alert again.
    if (_resolvedOwnIds.contains(alert.clientSosId.trim().toLowerCase())) {
      return false;
    }
    _deduplicator.registerKnownSosCommitment(
      clientSosId: alert.clientSosId,
      sosClaimHash: alert.sosClaimHash,
      createdEpochSec: alert.createdEpochSec,
    );
    final prevResolved = _localSosResolved;
    if (prevResolved != null && prevResolved.clientSosId == alert.clientSosId) {
      _localSosResolved = null;
      _localSosResolvedFrame = null;
      _resolvedExpiryTimer?.cancel();
      _resolvedExpiryTimer = null;
    }

    final encoded = alert.encode();
    _localSosAlert = alert;
    _localSosAlertFrame = encoded;

    if (!_isSupportedPlatform) return false;

    _deferredRadioModeAfterResolved = null;
    final alertId = alert.clientSosId.trim().toLowerCase();
    final isNewSos = _burstClientSosId != alertId;
    if (activateEmergencyMode) {
      if (isNewSos) {
        // A new SOS (e.g. sent shortly after a cancel) must not inherit the
        // sustained phase, the cancel broadcast or the re-burst cooldown of
        // the previous alert.
        _burstClientSosId = alertId;
        _sosResolvedBroadcastUntil = null;
        _peerSeenReburstCooldownUntil = null;
        _radioMode.value = BleRadioMode.sosEmergencyActive;
        _enterSosBurstPhase(sosBurstDuration);
      } else if (_radioMode.value != BleRadioMode.sosEmergencyActive) {
        _radioMode.value = BleRadioMode.sosEmergencyActive;
        _enterSosBurstPhase(sosBurstDuration);
      }
    }
    var started = false;
    if (_radioMode.value != BleRadioMode.idleOff) {
      _ensureEventSubscription();
      started = await _syncOrStartNative(pushFrame: encoded);
    }
    if (!started) return false;
    return _confirmAdvertising(encoded, alert.clientSosId.trim().toLowerCase());
  }

  /// Asks the native side whether the advertiser is really on the air, waiting
  /// up to [advertConfirmWait] (CoreBluetooth and the Android advertiser start
  /// asynchronously). Also completes immediately when a native `advertiseState`
  /// or `error` event arrives. A native side that reports the radio as not
  /// running while this engine thinks it runs is started again once.
  Future<bool> _confirmAdvertising(Uint8List frame, String ownId) async {
    final completer = Completer<bool>();
    Timer? pollTimer;

    void finish(bool value) {
      if (!completer.isCompleted) completer.complete(value);
    }

    final timeoutTimer = Timer(advertConfirmWait, () => finish(false));
    final eventSub = _advertiseStateCtrl.stream.listen((advertising) {
      if (_disposed ||
          _radioMode.value == BleRadioMode.idleOff ||
          _resolvedOwnIds.contains(ownId)) {
        finish(false);
        return;
      }
      finish(advertising);
    });

    Future<void> poll() async {
      var restarted = false;
      while (!completer.isCompleted) {
        if (_disposed || _radioMode.value == BleRadioMode.idleOff) {
          finish(false);
          return;
        }
        if (_resolvedOwnIds.contains(ownId)) {
          finish(false);
          return;
        }
        final state = await getState();
        if (completer.isCompleted) return;
        if (!state.supported || !state.permissionsGranted) {
          finish(false);
          return;
        }
        if (!state.adapterOn) {
          finish(false);
          return;
        }
        if (!state.running) {
          if (!restarted) {
            restarted = true;
            _nativeRunning = false;
            if (!await _syncOrStartNative(pushFrame: frame)) {
              finish(false);
              return;
            }
            continue;
          }
        } else if (state.advertising == true) {
          // Unknown (`null`, an older native side) counts as NOT advertising: a
          // silent radio must never be reported as a working one.
          finish(true);
          return;
        }
        final nextPoll = Completer<void>();
        pollTimer = Timer(advertConfirmPoll, () {
          if (!nextPoll.isCompleted) nextPoll.complete();
        });
        await Future.any<void>(<Future<void>>[
          nextPoll.future,
          completer.future.then<void>((_) {}),
        ]);
        pollTimer?.cancel();
        pollTimer = null;
      }
    }

    unawaited(poll());
    try {
      return await completer.future;
    } finally {
      timeoutTimer.cancel();
      pollTimer?.cancel();
      await eventSub.cancel();
    }
  }

  /// Whether the phone's own SOS [clientSosId] was cancelled: the engine never
  /// puts such an alert on the air again.
  bool isOwnSosResolved(String clientSosId) =>
      _resolvedOwnIds.contains(clientSosId.trim().toLowerCase());

  /// Whether an own-SOS alert frame is currently queued for advertising.
  bool get hasLocalSosAlertFrame => _localSosAlertFrame != null;

  /// Stops advertising the phone's own SOS without a cancel packet (the
  /// server resolved it, or it expired): the alert frame is dropped, and when
  /// nothing else needs the emergency radio mode the radio returns to
  /// [fallbackMode] (default: the group mesh while navigation runs a group,
  /// else the passive guard). A different SOS than [clientSosId] is left alone.
  /// Returns whether no own alert frame remains afterwards.
  Future<bool> stopLocalSosAlert({
    String? clientSosId,
    BleRadioMode? fallbackMode,
  }) async {
    if (_disposed) return true;
    final current = _localSosAlert;
    if (current == null && _localSosAlertFrame == null) return true;
    if (clientSosId != null &&
        current != null &&
        current.clientSosId.trim().toLowerCase() !=
            clientSosId.trim().toLowerCase()) {
      return false;
    }
    _localSosAlert = null;
    _localSosAlertFrame = null;
    if (!_isSupportedPlatform) return true;
    if (_radioMode.value == BleRadioMode.sosEmergencyActive &&
        _localSosResolved == null) {
      await setRadioMode(fallbackMode ?? _restingMode);
    } else if (_radioMode.value != BleRadioMode.idleOff) {
      await _syncOrStartNative();
    }
    return true;
  }

  /// Publishes a responder confirmation (`PKT_SOS_ACK`, `0x03`) back toward the victim.
  Future<void> publishLocalSosAck(BleSosAckPacket ack) async {
    if (_disposed) return;
    _deduplicator.evaluateSosAck(ack, nowEpochSec: _nowEpochSec());
    final encoded = ack.encode();
    _localSosAck = ack;
    _localSosAckFrame = encoded;

    if (!_isSupportedPlatform) return;
    if (_radioMode.value == BleRadioMode.idleOff) {
      await setRadioMode(BleRadioMode.passiveTrailGuard);
    }
    await _syncOrStartNative(pushFrame: encoded);
  }

  /// Broadcasts a preimage-authenticated `PKT_SOS_RESOLVED` (`0x04`) for
  /// [broadcastDuration] (3 minutes default) so nearby responders and mules
  /// cancel the alert and tombstone echoes for 6 hours.
  Future<void> publishLocalSosResolved(
    BleSosResolvedPacket resolved, {
    Duration broadcastDuration = const Duration(minutes: 3),
    BleRadioMode? fallbackModeAfterBroadcast,
  }) async {
    if (_disposed) return;
    final id = resolved.clientSosId.trim().toLowerCase();
    _resolvedOwnIds.add(id);

    final currentAlert = _localSosAlert;
    if (currentAlert != null &&
        currentAlert.clientSosId.trim().toLowerCase() == id) {
      _localSosAlert = null;
      _localSosAlertFrame = null;
    }
    _relayedSosFrames.remove(id);
    _relayedAckFrames.removeWhere((key, _) => key.startsWith('$id:'));

    _deduplicator.evaluateSosResolved(resolved, nowEpochSec: _nowEpochSec());

    final encoded = resolved.encode();
    _localSosResolved = resolved;
    _localSosResolvedFrame = encoded;
    _sosResolvedBroadcastUntil = _clock().add(broadcastDuration);
    _deferredRadioModeAfterResolved = null;

    if (_radioMode.value == BleRadioMode.sosEmergencyActive &&
        _localSosAlert == null) {
      _cancelSosBurstTimer();
      _sosPowerPhase.value = BleSosPowerPhase.sustainedSurvival;
    }

    _resolvedExpiryTimer?.cancel();
    _resolvedExpiryTimer = Timer(broadcastDuration, () {
      _resolvedExpiryTimer = null;
      _sosResolvedBroadcastUntil = null;
      final deferredMode = _deferredRadioModeAfterResolved;
      _deferredRadioModeAfterResolved = null;
      if (_disposed) return;
      final stillSame = _localSosResolved;
      if (stillSame != null &&
          stillSame.clientSosId.trim().toLowerCase() == id) {
        _localSosResolved = null;
        _localSosResolvedFrame = null;
      }
      if (_localSosAlert == null &&
          _radioMode.value == BleRadioMode.sosEmergencyActive) {
        unawaited(
          setRadioMode(
            deferredMode ?? fallbackModeAfterBroadcast ?? _restingMode,
          ),
        );
      } else if (_localSosAlert == null &&
          deferredMode != null &&
          deferredMode != _radioMode.value) {
        unawaited(setRadioMode(deferredMode));
      } else if (_radioMode.value != BleRadioMode.idleOff) {
        unawaited(_syncOrStartNative());
      }
    });

    if (!_isSupportedPlatform) return;
    if (_radioMode.value == BleRadioMode.idleOff) {
      await setRadioMode(fallbackModeAfterBroadcast ?? _restingMode);
    }
    await _syncOrStartNative(pushFrame: encoded);
  }

  List<Uint8List> _collectMailboxFrames() {
    final frames = <Uint8List>[];
    final sosFrame = _localSosAlertFrame;
    if (sosFrame != null) frames.add(sosFrame);

    final resFrame = _localSosResolvedFrame;
    if (resFrame != null) frames.add(resFrame);

    final ackFrame = _localSosAckFrame;
    if (ackFrame != null) frames.add(ackFrame);

    for (final f in _relayedSosFrames.values) {
      frames.add(f);
    }
    for (final f in _relayedAckFrames.values) {
      frames.add(f);
    }

    final grpFrame = _localGroupPosFrame;
    if (grpFrame != null) frames.add(grpFrame);

    for (final f in _relayedGroupFrames.values) {
      frames.add(f);
    }
    return frames;
  }

  Future<bool> _syncOrStartNative({Uint8List? pushFrame}) async {
    if (!_isSupportedPlatform ||
        _disposed ||
        _radioMode.value == BleRadioMode.idleOff) {
      return false;
    }

    final frames = _collectMailboxFrames();
    final syncBuffer = packSyncBuffer(frames);
    final syncDigest = computeSyncDigest8B(frames);
    final modeWire = _nativeModeWireString();

    final args = <String, Object?>{
      'mode': modeWire,
      'syncDigest': syncDigest,
      'syncBuffer': syncBuffer,
      if (pushFrame != null) 'pushFrame': pushFrame,
    };

    try {
      if (!_nativeRunning) {
        // The native side may finish (or already have finished) starting even
        // if this call times out, so a later stop() must still send
        // stopDualRole.
        _nativeStartAttempted = true;
        final ok = await _methodChannel
            .invokeMethod<bool>('startDualRole', args)
            .timeout(channelTimeout);
        if (_disposed || _radioMode.value == BleRadioMode.idleOff) {
          if (ok ?? true) {
            try {
              await _methodChannel
                  .invokeMethod<Object?>('stopDualRole')
                  .timeout(channelTimeout);
            } catch (_) {}
          }
          return false;
        }
        _nativeRunning = ok ?? true;
        if (!_nativeRunning) _nativeStartAttempted = false;
        return _nativeRunning;
      } else {
        await _methodChannel
            .invokeMethod<Object?>('updateLocalPayloads', args)
            .timeout(channelTimeout);
        return true;
      }
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('BleMeshEngine native sync failed: $e');
      return false;
    } catch (e) {
      debugPrint('BleMeshEngine native sync error: $e');
      return false;
    }
  }

  void _enterSosBurstPhase(Duration duration) {
    _sosBurstTimer?.cancel();
    final changed = _sosPowerPhase.value != BleSosPowerPhase.burstLowLatency;
    _sosPowerPhase.value = BleSosPowerPhase.burstLowLatency;
    if (changed && _nativeRunning) {
      unawaited(_syncOrStartNative());
    }
    _sosBurstTimer = Timer(duration, () {
      _sosBurstTimer = null;
      if (_disposed || _radioMode.value != BleRadioMode.sosEmergencyActive) {
        return;
      }
      _sosPowerPhase.value = BleSosPowerPhase.sustainedSurvival;
      if (_nativeRunning) {
        unawaited(_syncOrStartNative());
      }
    });
  }

  void _cancelSosBurstTimer() {
    _sosBurstTimer?.cancel();
    _sosBurstTimer = null;
  }

  void _cancelAllTimers() {
    _cancelSosBurstTimer();
    _resolvedExpiryTimer?.cancel();
    _resolvedExpiryTimer = null;
    _sosResolvedBroadcastUntil = null;
    _deferredRadioModeAfterResolved = null;
    _peerSeenReburstCooldownUntil = null;
    for (final t in _pendingRelayTimers) {
      t.cancel();
    }
    _pendingRelayTimers.clear();
  }

  void _ensureEventSubscription() {
    if (_eventSubscription != null || !_isSupportedPlatform || _disposed) {
      return;
    }
    final stream =
        _eventStreamOverride ?? _eventChannel.receiveBroadcastStream();
    _eventSubscription = stream.listen(
      _handleNativeEvent,
      onError: (Object error) {
        debugPrint('BleMeshEngine event stream error: $error');
      },
    );
  }

  /// Processes a raw event map from the native `EventChannel`.
  void handleRawNativeEventForTest(Map<Object?, Object?> event) {
    _handleNativeEvent(event);
  }

  void _handleNativeEvent(Object? rawEvent) {
    if (_disposed || rawEvent is! Map) return;
    final event = rawEvent;
    final type = event['type']?.toString();
    if (type == null) return;

    switch (type) {
      case 'adapterState':
        final isOn = event['adapterOn'] == true;
        _adapterOn.value = isOn;
        if (!_sosAirCtrl.isClosed) _sosAirCtrl.add(isOn);
        if (!isOn && !_advertiseStateCtrl.isClosed) {
          _advertiseStateCtrl.add(false);
        }

      case 'advertiseState':
        if (event['advertising'] == true) {
          if (!_advertiseStateCtrl.isClosed) _advertiseStateCtrl.add(true);
        } else if (event['advertising'] == false) {
          debugPrint(
            'BleMeshEngine: advertiser failed (${event['errorCode']})',
          );
          if (!_sosAirCtrl.isClosed) _sosAirCtrl.add(false);
          if (!_advertiseStateCtrl.isClosed) _advertiseStateCtrl.add(false);
        }

      case 'peerSeen':
        final peerId = event['peerId']?.toString();
        if (peerId != null && peerId.isNotEmpty) {
          _nearbyPeerCounter.record(peerId);
        }
        _onPeerSeenActivity();

      case 'frame':
      case 'packet':
        final bytes = _extractBytes(event['bytes']);
        if (bytes == null || bytes.isEmpty) return;
        final rssi = _extractInt(event['rssi']);
        final peerId = event['peerId']?.toString();
        if (peerId != null && peerId.isNotEmpty) {
          _nearbyPeerCounter.record(peerId);
        }
        _onPeerActivityDetected();
        _processIncomingFrame(bytes, rssi: rssi, peerId: peerId);

      case 'syncBuffer':
        final bytes = _extractBytes(event['bytes']);
        if (bytes == null || bytes.isEmpty) return;
        final rssi = _extractInt(event['rssi']);
        final peerId = event['peerId']?.toString();
        if (peerId != null && peerId.isNotEmpty) {
          _nearbyPeerCounter.record(peerId);
        }
        final frames = unpackSyncBuffer(bytes);
        if (frames.isNotEmpty) {
          _onPeerActivityDetected();
        }
        for (final f in frames) {
          _processIncomingFrame(f, rssi: rssi, peerId: peerId);
        }

      case 'error':
        debugPrint('BleMeshEngine native BLE error: ${event['message']}');
        if (!_advertiseStateCtrl.isClosed) _advertiseStateCtrl.add(false);
    }
  }

  void _onPeerSeenActivity() {
    if (_radioMode.value != BleRadioMode.sosEmergencyActive ||
        _sosPowerPhase.value != BleSosPowerPhase.sustainedSurvival) {
      return;
    }
    if (_localSosResolved != null && _localSosAlert == null) {
      return;
    }
    final now = _clock();
    final blockedUntil = _peerSeenReburstCooldownUntil;
    if (blockedUntil != null && now.isBefore(blockedUntil)) {
      return;
    }
    _peerSeenReburstCooldownUntil = now
        .add(sosProximityReburstDuration)
        .add(peerSeenReburstThrottle);
    _onPeerActivityDetected();
  }

  void _onPeerActivityDetected() {
    if (_radioMode.value == BleRadioMode.sosEmergencyActive &&
        _sosPowerPhase.value == BleSosPowerPhase.sustainedSurvival) {
      _enterSosBurstPhase(sosProximityReburstDuration);
    }
  }

  void _processIncomingFrame(Uint8List raw, {int? rssi, String? peerId}) {
    final pktType = inspectBleFrameType(raw);
    if (pktType == null) return;

    switch (pktType) {
      case BlePacketType.groupPos:
        _handleIncomingGroupPos(raw, rssi: rssi, peerId: peerId);
      case BlePacketType.sosAlert:
        _handleIncomingSosAlert(raw, rssi: rssi, peerId: peerId);
      case BlePacketType.sosAck:
        _handleIncomingSosAck(raw, rssi: rssi, peerId: peerId);
      case BlePacketType.sosResolved:
        _handleIncomingSosResolved(raw, rssi: rssi, peerId: peerId);
    }
  }

  void _handleIncomingGroupPos(Uint8List raw, {int? rssi, String? peerId}) {
    final cipher = _groupCipher;
    if (cipher != null) {
      final decoded = BleGroupPosPacket.decode(
        raw,
        cipher: cipher,
        rssi: rssi,
        peerId: peerId,
      );
      if (decoded != null) {
        final selfId = _selfGroupMemberIdHex;
        if (selfId != null && decoded.memberIdHex == selfId) {
          return;
        }
        final decision = _deduplicator.evaluateGroupPos(
          decoded,
          nowEpochSec: _nowEpochSec(),
        );
        if (!decision.accepted) return;

        if (!_groupPosCtrl.isClosed) {
          _groupPosCtrl.add(decoded);
        }

        if (decision.shouldRelay) {
          final relayed = decrementTtlForRelay(raw);
          if (relayed != null) {
            _scheduleRelay(
              relayed,
              isSosPriority: false,
              cacheTarget: _relayedGroupFrames,
              cacheKey: decoded.memberIdHex,
            );
          }
        }
        return;
      }
    }

    // Opaque relay for another hiking group's encrypted beacon when active mesh is running.
    if (_radioMode.value == BleRadioMode.groupMeshNormal ||
        _radioMode.value == BleRadioMode.sosEmergencyActive) {
      if (_deduplicator.shouldAcceptRawGroupFrame(
        raw,
        nowEpochSec: _nowEpochSec(),
      )) {
        final relayed = decrementTtlForRelay(raw);
        if (relayed != null) {
          _scheduleRelay(relayed, isSosPriority: false);
        }
      }
    }
  }

  void _handleIncomingSosAlert(Uint8List raw, {int? rssi, String? peerId}) {
    final decoded = BleSosAlertPacket.decode(raw, rssi: rssi, peerId: peerId);
    if (decoded == null) return;

    final mySos = _localSosAlert;
    if (mySos != null && mySos.clientSosId == decoded.clientSosId) {
      return;
    }

    final decision = _deduplicator.evaluateSosAlert(
      decoded,
      nowEpochSec: _nowEpochSec(),
    );
    if (!decision.accepted) return;

    if (!_sosAlertCtrl.isClosed) {
      _sosAlertCtrl.add(decoded);
    }

    if (decision.shouldRelay) {
      final relayed = decrementTtlForRelay(raw);
      if (relayed != null) {
        _scheduleRelay(
          relayed,
          isSosPriority: true,
          cacheTarget: _relayedSosFrames,
          cacheKey: decoded.clientSosId,
        );
      }
    }
  }

  void _handleIncomingSosAck(Uint8List raw, {int? rssi, String? peerId}) {
    final decoded = BleSosAckPacket.decode(raw, rssi: rssi, peerId: peerId);
    if (decoded == null) return;

    final myAck = _localSosAck;
    if (myAck != null &&
        myAck.clientSosId == decoded.clientSosId &&
        myAck.responderIdHex == decoded.responderIdHex &&
        myAck.ackFlags == decoded.ackFlags) {
      return;
    }

    final decision = _deduplicator.evaluateSosAck(
      decoded,
      nowEpochSec: _nowEpochSec(),
    );
    if (!decision.accepted) return;

    if (!_sosAckCtrl.isClosed) {
      _sosAckCtrl.add(decoded);
    }

    final mySos = _localSosAlert;
    final reachedDestinationVictim =
        mySos != null && mySos.clientSosId == decoded.clientSosId;

    if (decision.shouldRelay && !reachedDestinationVictim) {
      final relayed = decrementTtlForRelay(raw);
      if (relayed != null) {
        _scheduleRelay(
          relayed,
          isSosPriority: true,
          cacheTarget: _relayedAckFrames,
          cacheKey: '${decoded.clientSosId}:${decoded.responderIdHex}',
        );
      }
    }
  }

  void _handleIncomingSosResolved(Uint8List raw, {int? rssi, String? peerId}) {
    final decoded = BleSosResolvedPacket.decode(
      raw,
      rssi: rssi,
      peerId: peerId,
    );
    if (decoded == null) return;

    final myRes = _localSosResolved;
    if (myRes != null && myRes.clientSosId == decoded.clientSosId) {
      return;
    }

    final knownHash = _knownClaimHashLookup?.call(decoded.clientSosId);
    final decision = _deduplicator.evaluateSosResolved(
      decoded,
      expectedClaimHashHex: knownHash,
      nowEpochSec: _nowEpochSec(),
    );
    if (!decision.accepted) return;

    // Evict resolved SOS alert and ACKs from our Store-and-Forward BLE mailbox.
    _relayedSosFrames.remove(decoded.clientSosId);
    _relayedAckFrames.removeWhere(
      (k, _) => k.startsWith('${decoded.clientSosId}:'),
    );

    if (!_sosResolvedCtrl.isClosed) {
      _sosResolvedCtrl.add(decoded);
    }

    if (decision.shouldRelay) {
      final relayed = decrementTtlForRelay(raw);
      if (relayed != null) {
        _scheduleRelay(
          relayed,
          isSosPriority: true,
          cacheTarget: _relayedSosFrames,
          cacheKey: decoded.clientSosId,
        );
      }
    }
  }

  void _scheduleRelay(
    Uint8List relayedFrame, {
    required bool isSosPriority,
    LinkedHashMap<String, Uint8List>? cacheTarget,
    String? cacheKey,
  }) {
    if (_disposed || _radioMode.value == BleRadioMode.idleOff) return;

    final minMs = isSosPriority ? minSosRelayJitterMs : minGroupRelayJitterMs;
    final maxMs = isSosPriority ? maxSosRelayJitterMs : maxGroupRelayJitterMs;
    final delayMs = minMs + _random.nextInt(maxMs - minMs + 1);

    late final Timer timer;
    timer = Timer(Duration(milliseconds: delayMs), () {
      _pendingRelayTimers.remove(timer);
      if (_disposed || _radioMode.value == BleRadioMode.idleOff) return;
      if (cacheTarget != null && cacheKey != null) {
        cacheTarget.remove(cacheKey);
        cacheTarget[cacheKey] = relayedFrame;
        while (cacheTarget.length > _maxCachedRelayedFrames) {
          cacheTarget.remove(cacheTarget.keys.first);
        }
      }
      unawaited(_syncOrStartNative(pushFrame: relayedFrame));
    });
    _pendingRelayTimers.add(timer);
  }

  Uint8List? _extractBytes(Object? raw) {
    if (raw is Uint8List) return raw;
    if (raw is List<int>) return Uint8List.fromList(raw);
    return null;
  }

  int? _extractInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.isFinite ? raw.round() : null;
    return null;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    await stop();
    _disposed = true;
    await _groupPosCtrl.close();
    await _sosAlertCtrl.close();
    await _sosAckCtrl.close();
    await _sosResolvedCtrl.close();
    await _sosAirCtrl.close();
    await _advertiseStateCtrl.close();
    _nearbyPeerCounter.dispose();
    _adapterOn.dispose();
    _radioMode.dispose();
    _sosPowerPhase.dispose();
  }
}
