import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';

enum MountainMotionEventKind {
  motionSample,
  stepWake,
  battery,
  steps,
  baro,
  rot,
}

class MountainMotionEvent {
  const MountainMotionEvent({
    required this.kind,
    this.stepBandVariance = 0.0,
    this.isMovingHardware = true,
    this.batteryPercent,
    this.osLowPowerMode,
    this.stepsTotal,
    this.baroRelM,
    this.rotationMatrix,
    this.headingAccuracyDeg,
    this.displayRotationDeg,
    this.at,
  });

  final MountainMotionEventKind kind;
  final double stepBandVariance;
  final bool isMovingHardware;
  final int? batteryPercent;
  final bool? osLowPowerMode;

  /// `steps`: steps since the native stream started (0 at registration).
  final int? stepsTotal;

  /// `baro`: metres relative to the barometer stream start (A8).
  final double? baroRelM;

  /// `rot`: 9 values, row-major device→world rotation (world = X east,
  /// Y true north, Z up) (A6, contract C-3).
  final List<double>? rotationMatrix;

  /// `rot`: heading accuracy in degrees; null when unknown (native −1).
  final double? headingAccuracyDeg;

  /// `rot`: UI display rotation in degrees (0, 90, 180, 270; Android
  /// `Display.getRotation()` convention), null when absent (A6, R-4).
  final int? displayRotationDeg;

  /// Sample time from the native `t` (ms since epoch); receive time when
  /// absent. Null only for the legacy kinds.
  final DateTime? at;
}

class MountainBatterySnapshot {
  const MountainBatterySnapshot({
    required this.batteryPercent,
    required this.osLowPowerMode,
  });

  final int batteryPercent;
  final bool osLowPowerMode;

  static const MountainBatterySnapshot full = MountainBatterySnapshot(
    batteryPercent: 100,
    osLowPowerMode: false,
  );
}

class BatteryHealthStatus {
  const BatteryHealthStatus({
    required this.batteryLevel,
    required this.isCharging,
    required this.isPowerSaveMode,
    required this.isIgnoringBatteryOptimizations,
  });

  final int batteryLevel;
  final bool isCharging;
  final bool isPowerSaveMode;
  final bool isIgnoringBatteryOptimizations;

  bool get isBatterySaverBlocking =>
      isPowerSaveMode && !isIgnoringBatteryOptimizations;

  static const BatteryHealthStatus healthy = BatteryHealthStatus(
    batteryLevel: 100,
    isCharging: false,
    isPowerSaveMode: false,
    isIgnoringBatteryOptimizations: true,
  );
}

class MountainMotionChannel {
  MountainMotionChannel({
    MethodChannel methodChannel = const MethodChannel(
      'ro.hiiko.app/mountain_motion',
    ),
    EventChannel eventChannel = const EventChannel(
      'ro.hiiko.app/mountain_motion/events',
    ),
    Stream<Object?>? eventStreamOverride,
    bool? isSupportedPlatformOverride,
  }) :
       // ignore: prefer_initializing_formals
       _methodChannel = methodChannel,
       // ignore: prefer_initializing_formals
       _eventChannel = eventChannel,
       // ignore: prefer_initializing_formals
       _eventStreamOverride = eventStreamOverride,
       _isSupported =
           isSupportedPlatformOverride ??
           (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final Stream<Object?>? _eventStreamOverride;
  final bool _isSupported;

  final StreamController<MountainMotionEvent> _controller =
      StreamController<MountainMotionEvent>.broadcast();
  StreamSubscription<Object?>? _sub;
  bool _disposed = false;

  bool get isSupported => _isSupported;
  Stream<MountainMotionEvent> get events => _controller.stream;

  /// One broadcast stream per event-channel name for the whole process: a
  /// second `receiveBroadcastStream().listen` on the same channel would steal
  /// the platform message handler from the first instance, and the first
  /// instance's cancel would stop native events for everybody (Wave F, C-3).
  static final Map<String, Stream<dynamic>> _sharedRawStreams =
      <String, Stream<dynamic>>{};

  void _ensureListening() {
    if (_sub != null || !_isSupported || _disposed) return;
    final rawStream =
        _eventStreamOverride ??
        _sharedRawStreams.putIfAbsent(
          _eventChannel.name,
          () => _eventChannel.receiveBroadcastStream(),
        );
    _sub = rawStream.listen(_onRawEvent, onError: (_) {});
  }

  void _onRawEvent(Object? raw) {
    if (_disposed || _controller.isClosed || raw is! Map) return;
    final event = parseRawEvent(raw, DateTime.now());
    if (event != null) _controller.add(event);
  }

  /// Pure parser for one native event map; null = malformed, dropped.
  @visibleForTesting
  static MountainMotionEvent? parseRawEvent(
    Map<Object?, Object?> raw,
    DateTime now,
  ) {
    final kindStr = raw['kind']?.toString() ?? 'motion_sample';
    final tRaw = raw['t'];
    final at = tRaw is num && tRaw.isFinite
        ? DateTime.fromMillisecondsSinceEpoch(tRaw.toInt())
        : now;
    switch (kindStr) {
      case 'steps':
        final total = raw['total'];
        if (total is! num || !total.isFinite || total < 0) return null;
        return MountainMotionEvent(
          kind: MountainMotionEventKind.steps,
          stepsTotal: total.toInt(),
          at: at,
        );
      case 'baro':
        final rel = raw['relM'];
        if (rel is! num || !rel.isFinite) return null;
        return MountainMotionEvent(
          kind: MountainMotionEventKind.baro,
          baroRelM: rel.toDouble(),
          at: at,
        );
      case 'rot':
        final m = raw['m'];
        if (m is! List || m.length != 9) return null;
        final values = <double>[];
        for (final v in m) {
          if (v is! num || !v.isFinite) return null;
          values.add(v.toDouble());
        }
        final accRaw = raw['accuracyDeg'];
        final acc = accRaw is num && accRaw.isFinite && accRaw >= 0
            ? accRaw.toDouble()
            : null;
        final dispRaw = raw['disp'];
        final disp = dispRaw is num && dispRaw.isFinite
            ? dispRaw.toInt()
            : null;
        return MountainMotionEvent(
          kind: MountainMotionEventKind.rot,
          rotationMatrix: List<double>.unmodifiable(values),
          headingAccuracyDeg: acc,
          displayRotationDeg: disp,
          at: at,
        );
    }
    final kind = switch (kindStr) {
      'step_wake' => MountainMotionEventKind.stepWake,
      'battery' => MountainMotionEventKind.battery,
      _ => MountainMotionEventKind.motionSample,
    };
    final variance = (raw['stepBandVariance'] as num?)?.toDouble() ?? 0.0;
    return MountainMotionEvent(
      kind: kind,
      stepBandVariance: variance.isFinite ? variance : 0.0,
      isMovingHardware: raw['isMovingHardware'] == true,
      batteryPercent: (raw['batteryPercent'] as num?)?.toInt(),
      osLowPowerMode: raw['osLowPowerMode'] as bool?,
    );
  }

  Future<bool> startStepMonitoring() async {
    if (!_isSupported || _disposed) return false;
    _ensureListening();
    try {
      final ok = await _methodChannel
          .invokeMethod<bool>('startStepMonitoring')
          .timeout(const Duration(seconds: 3));
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> armStationaryWakeTrigger() async {
    if (!_isSupported || _disposed) return false;
    _ensureListening();
    try {
      final ok = await _methodChannel
          .invokeMethod<bool>('armStationaryWakeTrigger')
          .timeout(const Duration(seconds: 3));
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Android: ACTIVITY_RECOGNITION granted (always true below API 29).
  /// iOS: Motion & Fitness authorized. False on any error.
  Future<bool> hasStepPermission() => _invokeBool('hasStepPermission');

  /// True when the OS can still show the system step-permission dialog
  /// (false when already granted, unsupported, or permanently denied).
  Future<bool> canRequestStepPermission() =>
      _invokeBool('canRequestStepPermission');

  /// Shows the system prompt when the OS still allows it. Resolves to the
  /// granted state. False on any error.
  Future<bool> requestStepPermission() => _invokeBool(
    'requestStepPermission',
    timeout: const Duration(minutes: 5), // the user reads the dialog
  );

  Future<bool> _invokeBool(
    String method, {
    Map<String, Object?>? args,
    bool listen = false,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    if (!_isSupported || _disposed) return false;
    if (listen) _ensureListening();
    try {
      final ok = await _methodChannel
          .invokeMethod<bool>(method, args)
          .timeout(timeout);
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _invokeVoid(String method) async {
    if (!_isSupported) return;
    try {
      await _methodChannel
          .invokeMethod<void>(method)
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  /// Starts `rot` events (A6) at [period] (native clamps to 20–1000 ms).
  /// False when the phone has no usable rotation sensor / magnetometer frame.
  Future<bool> startAttitude({
    Duration period = const Duration(milliseconds: 50),
  }) => _invokeBool(
    'startAttitude',
    args: <String, Object?>{'periodMs': period.inMilliseconds},
    listen: true,
  );

  Future<void> stopAttitude() => _invokeVoid('stopAttitude');

  /// Starts `baro` events (A8). False without a barometer or when Motion
  /// access is denied (iOS).
  Future<bool> startBarometer() => _invokeBool('startBarometer', listen: true);

  Future<void> stopBarometer() => _invokeVoid('stopBarometer');

  /// Stops this instance's events without touching native sensors other
  /// instances may use (unlike [dispose], which calls native `stop`).
  Future<void> detach() async {
    _disposed = true;
    await _sub?.cancel();
    _sub = null;
    if (!_controller.isClosed) await _controller.close();
  }

  Future<MountainBatterySnapshot> getBatterySnapshot() async {
    if (!_isSupported || _disposed) return MountainBatterySnapshot.full;
    try {
      final map = await _methodChannel
          .invokeMethod<Map<Object?, Object?>>('getBatterySnapshot')
          .timeout(const Duration(seconds: 2));
      if (map == null) return MountainBatterySnapshot.full;
      final pct = (map['batteryPercent'] as num?)?.toInt() ?? 100;
      final lowPower = map['osLowPowerMode'] == true;
      return MountainBatterySnapshot(
        batteryPercent: pct.clamp(0, 100),
        osLowPowerMode: lowPower,
      );
    } on MissingPluginException {
      return MountainBatterySnapshot.full;
    } catch (_) {
      return MountainBatterySnapshot.full;
    }
  }

  Future<BatteryHealthStatus> getBatteryHealthStatus() async {
    if (!_isSupported || _disposed) return BatteryHealthStatus.healthy;
    try {
      final map = await _methodChannel
          .invokeMethod<Map<Object?, Object?>>('getBatteryHealthStatus')
          .timeout(const Duration(seconds: 2));
      if (map == null) return BatteryHealthStatus.healthy;
      final level = (map['batteryLevel'] as num?)?.toInt() ?? 100;
      return BatteryHealthStatus(
        batteryLevel: level.clamp(0, 100),
        isCharging: map['isCharging'] == true,
        isPowerSaveMode: map['isPowerSaveMode'] == true,
        isIgnoringBatteryOptimizations:
            (map['isIgnoringBatteryOptimizations'] as bool?) ?? true,
      );
    } on MissingPluginException {
      return BatteryHealthStatus.healthy;
    } catch (_) {
      return BatteryHealthStatus.healthy;
    }
  }

  Future<bool> requestIgnoreBatteryOptimizations() =>
      _invokeBool('requestIgnoreBatteryOptimizations');

  /// Enables or disables persistent screen keep-on during active navigation (`CJ-10`).
  Future<bool> setScreenKeepOn({required bool keepOn}) => _invokeBool(
    'setScreenKeepOn',
    args: <String, Object?>{'keepOn': keepOn},
  );

  /// Temporarily wakes / keeps the screen on for [durationMs] (clamped to `3000..18000`)
  /// ahead of a turn or safety alert; returns `false` if the OS cannot wake
  /// programmatically (e.g., iOS background).
  Future<bool> pulseWakeScreenForTurn({int durationMs = 15000}) => _invokeBool(
    'pulseWakeScreenForTurn',
    args: <String, Object?>{'durationMs': durationMs.clamp(3000, 18000)},
  );

  Future<void> stop() async {
    if (!_isSupported) return;
    try {
      await _methodChannel
          .invokeMethod<void>('stop')
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  Future<void> dispose() async {
    _disposed = true;
    await _sub?.cancel();
    _sub = null;
    await stop();
    if (!_controller.isClosed) await _controller.close();
  }
}
