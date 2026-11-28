import 'dart:async';

import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

export 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show ScreenTimeoutMode;

/// Outcome of a single [TurnScreenWakeController.evaluate] tick.
enum TurnWakeAction {
  none,
  keptOn,
  wokeNative,
  sentFallbackNotification,
  released,
  skippedCooldown,
}

/// Pure state machine managing screen timeout / wake-for-turns behavior during
/// active navigation (`DJ-11`, `CJ-10`).
///
/// - [ScreenTimeoutMode.keepOn]: calls `setScreenKeepOn(true)` once on [start]
///   and `setScreenKeepOn(false)` on [stop]/[dispose], with no redundant pulses.
/// - [ScreenTimeoutMode.systemDefault]: leaves system screen timeout untouched.
/// - [ScreenTimeoutMode.wakeForTurns]: wakes the display at `<= 120 m` before
///   the next maneuver (once per maneuver), releases `+30 m` past the maneuver
///   or after `18 s` max, enforces a `15 s` cooldown between pulses, and
///   bypasses cooldown immediately on `offTrail` or `wrongDirection` alerts.
///   Falls back to [NavAlertNotificationService.showTurnWakeCue] when native
///   returns `false` (e.g., iOS background).
class TurnScreenWakeController {
  TurnScreenWakeController({
    ScreenTimeoutMode initialMode = ScreenTimeoutMode.systemDefault,
    MountainMotionChannel? motionChannel,
    NavAlertNotificationService? notificationService,
    DateTime Function()? clock,
    Timer Function(Duration duration, void Function() callback)? timerFactory,
    this.wakeLeadDistanceM = defaultWakeLeadDistanceM,
    this.passedReleaseMeters = defaultPassedReleaseMeters,
    this.pulseDuration = defaultPulseDuration,
    this.maxWakeTimeout = defaultMaxWakeTimeout,
    this.cooldown = defaultCooldown,
  }) : _mode = initialMode,
       _injectedChannel = motionChannel,
       _notificationService =
           notificationService ?? NavAlertNotificationService(),
       _clock = clock ?? DateTime.now,
       _timerFactory = timerFactory ?? Timer.new;

  static const double defaultWakeLeadDistanceM = 120.0;
  static const double defaultPassedReleaseMeters = 30.0;
  static const Duration defaultPulseDuration = Duration(seconds: 15);
  static const Duration defaultMaxWakeTimeout = Duration(seconds: 18);
  static const Duration defaultCooldown = Duration(seconds: 15);

  final double wakeLeadDistanceM;
  final double passedReleaseMeters;
  final Duration pulseDuration;
  final Duration maxWakeTimeout;
  final Duration cooldown;

  final MountainMotionChannel? _injectedChannel;
  MountainMotionChannel? _ownedChannel;
  final NavAlertNotificationService _notificationService;
  final DateTime Function() _clock;
  final Timer Function(Duration duration, void Function() callback)
  _timerFactory;

  ScreenTimeoutMode _mode;
  bool _started = false;
  bool _stopped = false;
  bool _disposed = false;
  bool _keepOnApplied = false;
  bool _wakeActive = false;
  bool _nativeWakeActive = false;
  int _opEpoch = 0;

  Timer? _wakeTimer;
  DateTime? _lastReleaseAt;
  int? _activeWakeManeuverIndex;
  double? _activeWakeTargetAlongM;
  bool _activeWakeWasManeuver = false;
  final Set<int> _pulsedManeuverIndices = <int>{};
  bool _unnamedManeuverPulsed = false;
  bool _inOffTrailEpisode = false;
  bool _inWrongDirectionEpisode = false;

  ScreenTimeoutMode get mode => _mode;
  bool get isWakeActive => _wakeActive;

  MountainMotionChannel _channel() =>
      _injectedChannel ?? (_ownedChannel ??= MountainMotionChannel());

  /// Starts managing screen timeout for the active session.
  Future<void> start() async {
    if (_disposed) return;
    _started = true;
    _stopped = false;
    if (_mode == ScreenTimeoutMode.keepOn && !_keepOnApplied) {
      _keepOnApplied = true;
      final ok = await _channel().setScreenKeepOn(keepOn: true);
      if (!ok && (_disposed || _stopped || _mode != ScreenTimeoutMode.keepOn)) {
        _keepOnApplied = false;
      }
    }
  }

  /// Switches the active [ScreenTimeoutMode], updating native flags cleanly.
  Future<void> setMode(ScreenTimeoutMode nextMode) async {
    if (_disposed || _mode == nextMode) return;
    _opEpoch++;
    final prevMode = _mode;
    _mode = nextMode;

    _inOffTrailEpisode = false;
    _inWrongDirectionEpisode = false;

    if (prevMode == ScreenTimeoutMode.wakeForTurns && _wakeActive) {
      await _releaseWake(now: _clock());
    }

    if (nextMode == ScreenTimeoutMode.keepOn) {
      if (_started && !_stopped && !_keepOnApplied) {
        _keepOnApplied = true;
        await _channel().setScreenKeepOn(keepOn: true);
      }
      return;
    }

    if (_keepOnApplied) {
      _keepOnApplied = false;
      await _channel().setScreenKeepOn(keepOn: false);
    }
  }

  /// Clears maneuver history (e.g., when reversing or switching routes).
  void resetManeuvers() {
    _pulsedManeuverIndices.clear();
    _unnamedManeuverPulsed = false;
    _activeWakeManeuverIndex = null;
    _activeWakeTargetAlongM = null;
    _activeWakeWasManeuver = false;
    _inOffTrailEpisode = false;
    _inWrongDirectionEpisode = false;
  }

  /// Evaluates the current navigation fix and triggers/releases wake pulses.
  Future<TurnWakeAction> evaluate({
    required double? distToNextManeuverM,
    int? maneuverIndex,
    double? alongTrackM,
    bool isOffTrail = false,
    bool isWrongDirection = false,
    String? cueTitle,
    String? cueBody,
    DateTime? now,
  }) async {
    if (_disposed || _stopped) return TurnWakeAction.none;
    if (_mode == ScreenTimeoutMode.systemDefault) return TurnWakeAction.none;
    if (_mode == ScreenTimeoutMode.keepOn) return TurnWakeAction.keptOn;

    final timestamp = now ?? _clock();

    // 1. Safety alerts (off-trail / wrong-direction) bypass cooldown on new episode.
    final offTrailTriggered = isOffTrail && !_inOffTrailEpisode;
    final wrongDirectionTriggered =
        isWrongDirection && !_inWrongDirectionEpisode;
    _inOffTrailEpisode = isOffTrail;
    _inWrongDirectionEpisode = isWrongDirection;

    if (offTrailTriggered || wrongDirectionTriggered) {
      return _triggerWake(
        timestamp: timestamp,
        maneuverIndex: null,
        targetAlongM: null,
        isManeuver: false,
        isOffTrail: offTrailTriggered,
        isWrongDirection: wrongDirectionTriggered,
        distToNextManeuverM: distToNextManeuverM,
        cueTitle: cueTitle,
        cueBody: cueBody,
      );
    }

    // 2. If a turn/alert wake is currently active, check +30 m past release.
    if (_wakeActive) {
      if (_shouldReleaseActiveManeuverWake(
        maneuverIndex: maneuverIndex,
        distToNextManeuverM: distToNextManeuverM,
        alongTrackM: alongTrackM,
      )) {
        await _releaseWake(now: timestamp);
        return TurnWakeAction.released;
      }
      return TurnWakeAction.none;
    }

    // 3. Otherwise, check if approaching an un-pulsed maneuver within 120 m.
    final validDist = distToNextManeuverM != null && distToNextManeuverM.isFinite;
    if (!validDist ||
        distToNextManeuverM > wakeLeadDistanceM ||
        distToNextManeuverM <= -passedReleaseMeters) {
      if (maneuverIndex == null) {
        _unnamedManeuverPulsed = false;
      }
      return TurnWakeAction.none;
    }

    if (maneuverIndex != null) {
      if (_pulsedManeuverIndices.contains(maneuverIndex)) {
        return TurnWakeAction.none;
      }
    } else if (_unnamedManeuverPulsed) {
      return TurnWakeAction.none;
    }

    if (_lastReleaseAt != null &&
        timestamp.difference(_lastReleaseAt!) < cooldown) {
      return TurnWakeAction.skippedCooldown;
    }

    if (maneuverIndex != null) {
      _pulsedManeuverIndices.add(maneuverIndex);
    } else {
      _unnamedManeuverPulsed = true;
    }

    final targetAlongM = (alongTrackM != null && alongTrackM.isFinite)
        ? alongTrackM + distToNextManeuverM
        : null;

    return _triggerWake(
      timestamp: timestamp,
      maneuverIndex: maneuverIndex,
      targetAlongM: targetAlongM,
      isManeuver: true,
      isOffTrail: false,
      isWrongDirection: false,
      distToNextManeuverM: distToNextManeuverM,
      cueTitle: cueTitle,
      cueBody: cueBody,
    );
  }

  bool _shouldReleaseActiveManeuverWake({
    required int? maneuverIndex,
    required double? distToNextManeuverM,
    required double? alongTrackM,
  }) {
    if (!_activeWakeWasManeuver) return false;
    final targetAlong = _activeWakeTargetAlongM;
    if (targetAlong != null && alongTrackM != null && alongTrackM.isFinite) {
      return alongTrackM >= targetAlong + passedReleaseMeters;
    }
    if (distToNextManeuverM != null &&
        distToNextManeuverM.isFinite &&
        distToNextManeuverM <= -passedReleaseMeters) {
      return true;
    }
    if (maneuverIndex != null &&
        _activeWakeManeuverIndex != null &&
        maneuverIndex != _activeWakeManeuverIndex) {
      if (distToNextManeuverM == null ||
          !distToNextManeuverM.isFinite ||
          distToNextManeuverM > wakeLeadDistanceM) {
        return true;
      }
    }
    return false;
  }

  Future<TurnWakeAction> _triggerWake({
    required DateTime timestamp,
    required int? maneuverIndex,
    required double? targetAlongM,
    required bool isManeuver,
    required bool isOffTrail,
    required bool isWrongDirection,
    required double? distToNextManeuverM,
    required String? cueTitle,
    required String? cueBody,
  }) async {
    _wakeTimer?.cancel();
    _wakeActive = true;
    _activeWakeManeuverIndex = maneuverIndex;
    _activeWakeTargetAlongM = targetAlongM;
    _activeWakeWasManeuver = isManeuver;
    final opEpoch = ++_opEpoch;

    _wakeTimer = _timerFactory(maxWakeTimeout, _onWakeTimeout);

    final pulseMs = pulseDuration.inMilliseconds.clamp(3000, 18000);
    final wokeNative = await _channel().pulseWakeScreenForTurn(
      durationMs: pulseMs,
    );

    if (_disposed || _stopped || opEpoch != _opEpoch) {
      if (wokeNative && !_keepOnApplied) {
        await _channel().setScreenKeepOn(keepOn: false);
      }
      return TurnWakeAction.none;
    }

    if (wokeNative) {
      _nativeWakeActive = true;
      return TurnWakeAction.wokeNative;
    }

    _nativeWakeActive = false;
    final title = _resolveCueTitle(
      cueTitle: cueTitle,
      isOffTrail: isOffTrail,
      isWrongDirection: isWrongDirection,
    );
    final body = _resolveCueBody(
      cueBody: cueBody,
      distToNextManeuverM: distToNextManeuverM,
      isOffTrail: isOffTrail,
      isWrongDirection: isWrongDirection,
    );
    await _notificationService.showTurnWakeCue(title: title, body: body);
    return TurnWakeAction.sentFallbackNotification;
  }

  String _resolveCueTitle({
    required String? cueTitle,
    required bool isOffTrail,
    required bool isWrongDirection,
  }) {
    final trimmed = cueTitle?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    if (isOffTrail) return 'Off trail';
    if (isWrongDirection) return 'Wrong direction';
    return 'Turn ahead';
  }

  String _resolveCueBody({
    required String? cueBody,
    required double? distToNextManeuverM,
    required bool isOffTrail,
    required bool isWrongDirection,
  }) {
    final trimmed = cueBody?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    if (isOffTrail || isWrongDirection) return 'Check your route';
    if (distToNextManeuverM != null && distToNextManeuverM.isFinite) {
      return '${distToNextManeuverM.round().clamp(0, 9999)} m';
    }
    return 'Check upcoming maneuver';
  }

  void _onWakeTimeout() {
    if (_disposed ||
        _stopped ||
        !_wakeActive ||
        _mode != ScreenTimeoutMode.wakeForTurns) {
      return;
    }
    unawaited(_releaseWake(now: _clock()));
  }

  Future<void> _releaseWake({required DateTime now}) async {
    _wakeTimer?.cancel();
    _wakeTimer = null;
    if (!_wakeActive) return;
    _opEpoch++;
    _wakeActive = false;
    _activeWakeManeuverIndex = null;
    _activeWakeTargetAlongM = null;
    _activeWakeWasManeuver = false;
    _lastReleaseAt = now;
    final shouldClearNative = _nativeWakeActive;
    _nativeWakeActive = false;
    if (shouldClearNative && !_keepOnApplied) {
      await _channel().setScreenKeepOn(keepOn: false);
    }
  }

  /// Stops screen wake management for the session and clears any active wake flag.
  Future<void> stop() async {
    _started = false;
    _stopped = true;
    _opEpoch++;
    _wakeTimer?.cancel();
    _wakeTimer = null;
    _inOffTrailEpisode = false;
    _inWrongDirectionEpisode = false;

    final shouldClearNative = _keepOnApplied || _nativeWakeActive;
    _keepOnApplied = false;
    _wakeActive = false;
    _nativeWakeActive = false;
    _activeWakeManeuverIndex = null;
    _activeWakeTargetAlongM = null;
    _activeWakeWasManeuver = false;

    if (shouldClearNative) {
      await _channel().setScreenKeepOn(keepOn: false);
    }
  }

  /// Stops wake handling and disposes any internally owned resources.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stop();
    await _ownedChannel?.dispose();
    _ownedChannel = null;
  }
}
