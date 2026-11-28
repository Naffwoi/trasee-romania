import 'dart:collection';
import 'dart:math' as math;

import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/util/navigation/nav_fix.dart' show navDistanceM;

enum MountainPowerState {
  movingActive,
  scrambleGrace,
  stationaryCabanaSleep,
  expeditionMoving,
  sosEmergencyMax,
}

enum MountainGpsTier {
  sosMax2m,
  foreground3m,
  background5m,
  expedition12m,
  stationarySleep,
}

class _StepSample {
  const _StepSample(this.at, this.total);
  final DateTime at;
  final int total; // offset-corrected, never decreasing
}

/// The ONE motion authority of a navigation session (Wave F A3): decides
/// standing / walking / vehicle from the step counter (A4) when there is
/// one, else from motion samples and accepted GPS fixes, and maps that to a
/// power state and a GPS tier. tracelet's own stationary machine is
/// disabled (`speedStationaryDelay: 86400`, `TraceletPositionSource`).
///
/// Pure Dart with an injectable clock; the pipeline calls [evaluateTick]
/// every second.
class MountainPowerEngine {
  MountainPowerEngine({
    DateTime Function()? clock,
    this.stationarySleepThreshold = const Duration(seconds: 90),
    this.statsFreezeGrace = const Duration(seconds: 15),
    this.stationaryAnchorRadiusMeters = 8.5,
    this.movingSpeedThresholdMps = 0.4,
    this.autoExpeditionBatteryPercent = 15,
    this.onStateChanged,
    this.onGpsTierChanged,
    this.onStatsFrozenChanged,
    this.onGpsCheckRequested,
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Duration stationarySleepThreshold;
  final Duration statsFreezeGrace;
  final double stationaryAnchorRadiusMeters;
  final double movingSpeedThresholdMps;
  final int autoExpeditionBatteryPercent;
  final void Function(MountainPowerState state)? onStateChanged;
  final void Function(MountainGpsTier tier)? onGpsTierChanged;

  /// Fired whenever [isStatsFrozen] flips (the screen pushes it into the
  /// stats notifier). Evaluated on every input and every [evaluateTick].
  final void Function(bool frozen)? onStatsFrozenChanged;

  /// GPS watchdog while asleep: "take one high-accuracy fix now".
  final void Function()? onGpsCheckRequested;

  // ---- Step counter (A4) ----------------------------------------------------

  /// No steps for this long (and no other movement) = standing.
  static const Duration stepStillWindow = Duration(seconds: 15);

  /// This many steps within [stepMoveWindow] = walking. 10 in 20 s, not 15:
  /// slow uphill walking is ≈ 0.7 steps/s (Correction 18).
  static const Duration stepMoveWindow = Duration(seconds: 20);
  static const int stepMoveMinSteps = 10;

  /// Cadence window, and the shortest span a cadence is computed over.
  static const Duration cadenceWindow = Duration(seconds: 30);
  static const Duration cadenceMinSpan = Duration(seconds: 10);

  /// Samples older than this are dropped (the newest older one stays as base).
  /// Retains at least 120 s of samples (5 min > 120 s) as required by G2 B4.
  static const Duration stepRetention = Duration(minutes: 5);

  // ---- Without a step counter (A3) -----------------------------------------

  /// Leaving "still" on motion samples alone needs this much continuous
  /// "moving" (a table bump or a phone picked up is shorter).
  static const Duration motionMoveConfirm = Duration(seconds: 20);

  /// Leaving "still" on GPS displacement needs this many consecutive
  /// accepted fixes outside the anchor radius that agree with each other
  /// (within max(20 m, 2 × accuracy)). One jumpy fix used to be enough (T2).
  static const int gpsMoveConsistentFixes = 3;

  /// A GPS speed only says "moving" when the fix is at least this good.
  static const double gpsSpeedMaxAccuracyM = 20;

  // ---- Vehicle (cable car, car) --------------------------------------------

  /// Vehicle = [vehicleConfirmFixes] consecutive accepted fixes faster than
  /// [vehicleMinSpeedMps] with accuracy ≤ [vehicleMaxAccuracyM], ≥
  /// [vehicleMinProgressM] apart first to last, while the cadence is below
  /// [vehicleMaxCadence] (or unknown). 3 m/s is above any sustained hiking
  /// pace and below a cable car (5–6 m/s).
  static const double vehicleMinSpeedMps = 3.0;
  static const double vehicleMaxAccuracyM = 25;
  static const int vehicleConfirmFixes = 3;
  static const double vehicleMinProgressM = 30;
  static const double vehicleMaxCadence = 0.5;

  /// Vehicle ends after [vehicleExitFixes] accepted fixes slower than
  /// [vehicleExitSpeedMps], or at once when the cadence reaches
  /// [vehicleExitCadence] (you got out and walk).
  static const double vehicleExitSpeedMps = 1.5;
  static const int vehicleExitFixes = 3;
  static const double vehicleExitCadence = 1.0;

  // ---- GPS watchdog while asleep -------------------------------------------

  /// First check this long into stationary sleep, then every
  /// [gpsCheckInterval]. Bounds a hole in the track to 2 min if a wake
  /// trigger is missed (T2: 3–16 min holes), at ≈ 2–5 s of GNSS per check.
  static const Duration gpsCheckAfterSleep = Duration(minutes: 10);
  static const Duration gpsCheckInterval = Duration(minutes: 2);

  MountainPowerState _state = MountainPowerState.movingActive;
  MountainGpsTier _gpsTier = MountainGpsTier.foreground3m;

  bool _uiForeground = true;
  bool _userExpeditionMode = false;
  bool _lowBatteryAutoExpedition = false;
  bool _sosActive = false;
  bool _cycling = false;

  bool _hardwareMoving = true;
  DateTime? _lastMovingAt;
  DateTime? _stillSince;
  (double, double)? _stillAnchor;
  DateTime? _motionMovingSince;
  final List<(double, double)> _displacedRun = <(double, double)>[];

  bool _vehicle = false;
  final List<(double, double)> _vehicleRun = <(double, double)>[];
  int _vehicleSlowFixes = 0;

  DateTime? _sleepSince;
  DateTime? _lastGpsCheckAt;
  bool _lastStatsFrozen = false;

  final ListQueue<_StepSample> _stepSamples = ListQueue<_StepSample>();
  bool _stepCounterSeen = false;
  int _stepOffset = 0;
  int? _lastRawStepTotal;
  DateTime? _lastStepAt;

  bool _disposed = false;

  MountainPowerState get state => _state;
  MountainGpsTier get gpsTier => _gpsTier;
  bool get isStationarySleep =>
      _state == MountainPowerState.stationaryCabanaSleep && !_sosActive;
  bool get effectiveExpeditionMode =>
      !_sosActive && (_userExpeditionMode || _lowBatteryAutoExpedition);

  /// True once the hiker has been genuinely motionless for at least
  /// [statsFreezeGrace] (`15s`), freezing moving-time & distance
  /// accumulation even before the `90s` deep GNSS sleep engages.
  bool get isStatsFrozen => _statsFrozenAt(_clock());

  /// Cable car / car (or a bike while cycling and not standing still).
  bool get isVehicle =>
      !_sosActive && (_cycling ? _stillSince == null : _vehicle);

  bool get isCycling => _cycling;

  /// True once a `steps` event arrived (native only sends one with
  /// permission). Always false while cycling: a cyclist takes no steps.
  bool get hasStepCounter => _stepCounterSeen && !_cycling;

  int? get stepsTotal => _stepCounterSeen && _stepSamples.isNotEmpty
      ? _stepSamples.last.total
      : null;

  int? recentSteps(Duration window) =>
      hasStepCounter ? _stepsIn(window, _clock()) : null;

  double? get stepsPerSecond => hasStepCounter ? _cadenceAt(_clock()) : null;

  void setUiForeground(bool foreground) {
    if (_disposed || _uiForeground == foreground) return;
    _uiForeground = foreground;
    _recompute();
  }

  void setExpeditionMode(bool enabled) {
    if (_disposed || _userExpeditionMode == enabled) return;
    _userExpeditionMode = enabled;
    _recompute();
  }

  /// Cycling: no step rules (they would freeze a moving bike), vehicle
  /// whenever not still.
  void setCycling(bool cycling) {
    if (_disposed || _cycling == cycling) return;
    _cycling = cycling;
    _vehicle = false;
    _vehicleRun.clear();
    _vehicleSlowFixes = 0;
    _recompute();
  }

  /// Mandatory safety preemption: active own SOS or responding to a nearby SOS
  /// immediately forces maximum 2m GPS precision and disables stationary sleep.
  void setSosActive(bool active) {
    if (_disposed || _sosActive == active) return;
    _sosActive = active;
    if (active) {
      _stillSince = null;
      _stillAnchor = null;
    }
    _recompute();
  }

  void ingestBatterySnapshot(MountainBatterySnapshot snapshot) {
    if (_disposed) return;
    final shouldAuto =
        snapshot.osLowPowerMode ||
        snapshot.batteryPercent <= autoExpeditionBatteryPercent;
    if (_lowBatteryAutoExpedition == shouldAuto) return;
    _lowBatteryAutoExpedition = shouldAuto;
    _recompute();
  }

  void ingestMotionEvent(MountainMotionEvent event) {
    if (_disposed) return;
    final now = _clock();
    switch (event.kind) {
      case MountainMotionEventKind.baro:
      case MountainMotionEventKind.rot:
        return; // A6/A8 read these from the channel; not a power input (R-3).
      case MountainMotionEventKind.steps:
        _ingestSteps(event, now);
        _recompute(now: now);
        return;
      case MountainMotionEventKind.battery:
        final pct = event.batteryPercent;
        if (pct != null) {
          ingestBatterySnapshot(
            MountainBatterySnapshot(
              batteryPercent: pct,
              osLowPowerMode: event.osLowPowerMode ?? false,
            ),
          );
        }
        return;
      case MountainMotionEventKind.stepWake:
        _hardwareMoving = true;
        _markMoving(now);
        _recompute(now: now);
        return;
      case MountainMotionEventKind.motionSample:
        _hardwareMoving = event.isMovingHardware;
        if (hasStepCounter) {
          _recompute(now: now); // the counter decides still/moving
          return;
        }
        if (event.isMovingHardware) {
          if (_stillSince == null) {
            _lastMovingAt = now;
          } else {
            _motionMovingSince ??= now; // confirmed in _recompute
          }
        } else {
          _motionMovingSince = null;
          _stillSince ??= _lastMovingAt ?? now;
        }
        _recompute(now: now);
    }
  }

  /// [accepted] = the fix passed the plausibility gate (A1). A rejected fix
  /// says nothing about motion and only triggers a recompute.
  void ingestGpsFix({
    required double lat,
    required double lon,
    required double speedMps,
    required double accuracyM,
    bool accepted = true,
  }) {
    if (_disposed || !lat.isFinite || !lon.isFinite) return;
    final now = _clock();
    if (!accepted) {
      _recompute(now: now);
      return;
    }
    final acc = accuracyM.isFinite && accuracyM > 0 ? accuracyM : 50.0;
    final speed = speedMps.isFinite && speedMps >= 0 ? speedMps : 0.0;
    _updateVehicle(lat, lon, speed, acc, now);
    if (hasStepCounter) {
      _recompute(now: now); // the legs decide; GPS only detects vehicles
      return;
    }

    // Guard against indoor cabană multipath spikes: if hardware IMU
    // reports motionless and fix accuracy is mediocre (> 14m), the speed
    // is not believed.
    final likelyMultipathSpike = !_hardwareMoving && acc > 14.0;
    final speedSaysMoving =
        speed >= movingSpeedThresholdMps &&
        acc <= gpsSpeedMaxAccuracyM &&
        !likelyMultipathSpike;

    var displacedConfirmed = false;
    final anchor = _stillAnchor;
    final radius = acc > 8.0
        ? (stationaryAnchorRadiusMeters + 0.35 * acc).clamp(8.5, 22.0)
        : stationaryAnchorRadiusMeters;
    if (anchor != null &&
        navDistanceM(anchor.$1, anchor.$2, lat, lon) > radius) {
      if (_displacedRun.isNotEmpty) {
        final p = _displacedRun.last;
        if (navDistanceM(p.$1, p.$2, lat, lon) > math.max(20.0, 2 * acc)) {
          _displacedRun.clear();
        }
      }
      _displacedRun.add((lat, lon));
      displacedConfirmed = _displacedRun.length >= gpsMoveConsistentFixes;
    } else {
      _displacedRun.clear();
    }

    if (speedSaysMoving || displacedConfirmed) {
      _hardwareMoving = true;
      _markMoving(now);
    } else {
      _stillSince ??= _lastMovingAt ?? now;
      _stillAnchor ??= (lat, lon);
    }
    _recompute(now: now);
  }

  void evaluateTick() {
    if (_disposed) return;
    _recompute(now: _clock());
  }

  // ---------------------------------------------------------------------------

  void _markMoving(DateTime at) {
    final lm = _lastMovingAt;
    _lastMovingAt = lm == null || at.isAfter(lm) ? at : lm;
    _stillSince = null;
    _stillAnchor = null;
    _motionMovingSince = null;
    _displacedRun.clear();
  }

  bool _statsFrozenAt(DateTime ts) {
    if (_sosActive) return false;
    if (_state == MountainPowerState.stationaryCabanaSleep) return true;
    final since = _stillSince;
    if (since == null) return false;
    return ts.difference(since) >= statsFreezeGrace;
  }

  void _ingestSteps(MountainMotionEvent event, DateTime now) {
    final raw = event.stepsTotal;
    if (raw == null || raw < 0) return;
    final lastRaw = _lastRawStepTotal;
    if (lastRaw != null && raw < lastRaw) _stepOffset += lastRaw;
    _lastRawStepTotal = raw;
    final total = raw + _stepOffset;
    final prev = _stepSamples.isEmpty ? null : _stepSamples.last;
    var at = event.at ?? now;
    if (prev != null && at.isBefore(prev.at)) at = prev.at; // out of order
    if (prev != null && total > prev.total) _lastStepAt = at;
    _stepSamples.addLast(_StepSample(at, total));
    _stepCounterSeen = true;
    while (_stepSamples.length > 1 &&
        now.difference(_stepSamples.elementAt(1).at) > stepRetention) {
      _stepSamples.removeFirst();
    }
  }

  int _stepsIn(Duration window, DateTime now) {
    if (_stepSamples.isEmpty) return 0;
    final from = now.subtract(window);
    var base = _stepSamples.first.total;
    for (final s in _stepSamples) {
      if (s.at.isAfter(from)) break;
      base = s.total;
    }
    return math.max(0, _stepSamples.last.total - base);
  }

  double? _cadenceAt(DateTime now) {
    if (_stepSamples.isEmpty) return null;
    final from = now.subtract(cadenceWindow);
    var base = _stepSamples.first;
    for (final s in _stepSamples) {
      if (s.at.isAfter(from)) break;
      base = s;
    }
    final span = base.at.isBefore(from)
        ? cadenceWindow
        : now.difference(base.at);
    if (span < cadenceMinSpan) return null;
    final steps = math.max(0, _stepSamples.last.total - base.total);
    return steps / (span.inMilliseconds / 1000.0);
  }

  /// With a counter the legs decide: moving on ≥ 10 steps in 20 s, still
  /// once 15 s passed with no step and no other movement.
  void _applyStepRule(DateTime now) {
    if (!hasStepCounter || _sosActive) return;
    if (_stepsIn(stepMoveWindow, now) >= stepMoveMinSteps) {
      _markMoving(_lastStepAt ?? now);
      return;
    }
    if (_stillSince != null || _stepsIn(stepStillWindow, now) != 0) return;
    final lm = _lastMovingAt;
    if (lm != null && now.difference(lm) < stepStillWindow) return;
    final ls = _lastStepAt;
    _stillSince = switch ((ls, lm)) {
      (null, null) => now,
      (final DateTime a, null) => a,
      (null, final DateTime b) => b,
      (final DateTime a, final DateTime b) => a.isAfter(b) ? a : b,
    };
  }

  void _updateVehicle(
    double lat,
    double lon,
    double speed,
    double acc,
    DateTime now,
  ) {
    if (_cycling) return;
    final cadence = hasStepCounter ? _cadenceAt(now) : null;
    if (!_vehicle) {
      final fast =
          speed > vehicleMinSpeedMps &&
          acc <= vehicleMaxAccuracyM &&
          (cadence == null || cadence < vehicleMaxCadence);
      if (!fast) {
        _vehicleRun.clear();
        return;
      }
      _vehicleRun.add((lat, lon));
      if (_vehicleRun.length >= vehicleConfirmFixes) {
        final first = _vehicleRun.first;
        if (navDistanceM(first.$1, first.$2, lat, lon) >=
            vehicleMinProgressM) {
          _vehicle = true;
          _vehicleRun.clear();
          _vehicleSlowFixes = 0;
        }
      }
      return;
    }
    if (cadence != null && cadence >= vehicleExitCadence) {
      _vehicle = false;
      _vehicleSlowFixes = 0;
      return;
    }
    if (speed < vehicleExitSpeedMps) {
      _vehicleSlowFixes++;
      if (_vehicleSlowFixes >= vehicleExitFixes) {
        _vehicle = false;
        _vehicleSlowFixes = 0;
      }
    } else {
      _vehicleSlowFixes = 0;
    }
  }

  void _recompute({DateTime? now}) {
    final ts = now ?? _clock();

    if (!_sosActive) {
      if (isVehicle && !_cycling) {
        _markMoving(ts);
      } else if (hasStepCounter) {
        _applyStepRule(ts);
      } else {
        final since = _motionMovingSince;
        if (_stillSince != null &&
            _hardwareMoving &&
            since != null &&
            ts.difference(since) >= motionMoveConfirm) {
          _markMoving(ts);
        }
      }
    }

    final MountainPowerState nextState;
    final MountainGpsTier nextTier;

    if (_sosActive) {
      nextState = MountainPowerState.sosEmergencyMax;
      nextTier = MountainGpsTier.sosMax2m;
    } else {
      final stillElapsed = _stillSince == null
          ? Duration.zero
          : ts.difference(_stillSince!);
      if (_stillSince != null && stillElapsed >= stationarySleepThreshold) {
        nextState = MountainPowerState.stationaryCabanaSleep;
        nextTier = MountainGpsTier.stationarySleep;
      } else if (_stillSince != null) {
        nextState = MountainPowerState.scrambleGrace;
        nextTier = _movingTier();
      } else if (effectiveExpeditionMode) {
        nextState = MountainPowerState.expeditionMoving;
        nextTier = MountainGpsTier.expedition12m;
      } else {
        nextState = MountainPowerState.movingActive;
        nextTier = _movingTier();
      }
    }

    final stateChanged = nextState != _state;
    final tierChanged = nextTier != _gpsTier;
    _state = nextState;
    _gpsTier = nextTier;

    var checkNow = false;
    if (nextState == MountainPowerState.stationaryCabanaSleep) {
      final sleepSince = _sleepSince ??= ts;
      if (ts.difference(sleepSince) >= gpsCheckAfterSleep) {
        final last = _lastGpsCheckAt;
        if (last == null || ts.difference(last) >= gpsCheckInterval) {
          _lastGpsCheckAt = ts;
          checkNow = true;
        }
      }
    } else {
      _sleepSince = null;
      _lastGpsCheckAt = null;
    }

    final frozen = _statsFrozenAt(ts);
    final frozenChanged = frozen != _lastStatsFrozen;
    _lastStatsFrozen = frozen;

    if (tierChanged) {
      onGpsTierChanged?.call(nextTier);
    }
    if (stateChanged) {
      onStateChanged?.call(nextState);
    }
    if (frozenChanged) {
      onStatsFrozenChanged?.call(frozen);
    }
    if (checkNow) {
      onGpsCheckRequested?.call();
    }
  }

  MountainGpsTier _movingTier() {
    if (effectiveExpeditionMode) return MountainGpsTier.expedition12m;
    return _uiForeground
        ? MountainGpsTier.foreground3m
        : MountainGpsTier.background5m;
  }

  void dispose() {
    _disposed = true;
  }
}
