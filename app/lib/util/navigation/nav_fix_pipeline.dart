import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart' as geo;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/services/tracelet_position_source.dart'
    show hasUsableAltitude, usableVerticalAccuracyM;
import 'package:hiiko/util/io/atomic_write.dart';
import 'package:hiiko/util/navigation/cold_start_warmup_gate.dart';
import 'package:hiiko/util/navigation/fix_plausibility_gate.dart';
import 'package:hiiko/util/navigation/lookahead_trail_smoother.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';
import 'package:hiiko/util/navigation/nav_trace.dart';
import 'package:hiiko/util/navigation/step_kalman_filter.dart';

/// What [NavFixPipeline.onPosition] made of one raw fix.
class NavFixResult {
  const NavFixResult({
    required this.raw,
    required this.verdict,
    this.filtered,
    this.isSeed = false,
  });

  final NavFix raw;
  final GateVerdict verdict;

  /// "Where the user is" after this fix; null when the fix was invalid or
  /// rejected by the gate or the filter — then nothing downstream sees it.
  final FilteredFix? filtered;

  /// The screen's seed position (last known / map marker): display only,
  /// never fed to the gate, the filter, the engine, stats or the breadcrumb.
  final bool isSeed;

  bool get accepted => filtered != null;
  bool get reanchored => verdict.reanchored;
}

/// [geo.Position] → [NavFix] with the fix's own time. Speed only when
/// finite and ≥ 0; course only above 0.5 m/s (below that the GPS course is
/// noise); altitude only when [hasUsableAltitude].
NavFix navFixFromPosition(geo.Position pos) {
  final speed = pos.speed.isFinite && pos.speed >= 0 ? pos.speed : null;
  final course =
      speed != null &&
          speed > 0.5 &&
          pos.heading.isFinite &&
          pos.heading >= 0 &&
          pos.heading <= 360
      ? pos.heading % 360
      : null;
  return NavFix(
    lat: pos.latitude,
    lon: pos.longitude,
    accuracyM: pos.accuracy,
    time: pos.timestamp,
    speedMps: speed,
    courseDeg: course,
    altitudeM: hasUsableAltitude(pos) ? pos.altitude : null,
    verticalAccuracyM: usableVerticalAccuracyM(pos),
  );
}

/// The filter's motion model, from the one motion authority (A3).
MotionMode motionModeOf(MountainPowerEngine engine) {
  if (engine.isVehicle) return MotionMode.vehicle;
  if (engine.isStatsFrozen) return MotionMode.still;
  return MotionMode.walking;
}

/// Raw GPS fix → plausibility gate (A1) → step-aided Kalman filter (A7) →
/// [FilteredFix]. Owns the 1 s tick that evaluates the power engine and
/// advances the filter, the steps trace line every 10 s, and stride
/// learning/persistence. See the plan (Task A2) for the order of operations.
class NavFixPipeline {
  NavFixPipeline({
    required MountainPowerEngine engine,
    required bool isRecording,
    required bool Function() consumeTierChange,
    required bool Function() isActive,
    bool isCycling = false,
    geo.Position? seed,
    StrideStore? strideStore,
    DateTime Function()? clock,
    bool startTicker = true,
    double? Function()? fusedAltitudeM,
    List<({double lat, double lon})>? trailContext,
    int? Function()? activeSegmentHint,
  }) : _engine = engine,
       _isRecording = isRecording,
       _consumeTierChange = consumeTierChange,
       _isActive = isActive,
       _cycling = isCycling,
       _seed = seed,
       _strideStore = strideStore,
       _fusedAltitudeM = fusedAltitudeM,
       _trailContext = trailContext,
       _activeSegmentHint = activeSegmentHint,
       _clock = clock ?? DateTime.now {
    _gate = _buildGate();
    _engine.setCycling(isCycling);
    if (startTicker) {
      _timer = Timer.periodic(tickInterval, (_) => tick());
    }
  }

  /// Gate accuracy ceilings: a recording is saved, so it is stricter.
  static const double navigatingMaxAccuracyM = 50;
  static const double recordingMaxAccuracyM = 35;

  /// Gate speed limits: 3.5 m/s is a fast descent on foot; 15 m/s a bike.
  static const double hikingMaxSpeedMps = 3.5;
  static const double cyclingMaxSpeedMps = 15;

  static const Duration tickInterval = Duration(seconds: 1);
  static const Duration stepsTraceInterval = Duration(seconds: 10);
  static const Duration strideSaveInterval = Duration(minutes: 5);

  /// Stride samples are taken over windows of at least this long while
  /// walking (the filter's own minimum, A7).
  static const Duration strideWindow = StepKalmanFilter.strideMinSpan;

  final MountainPowerEngine _engine;
  final bool _isRecording;
  final bool Function() _consumeTierChange;
  final bool Function() _isActive;
  final StrideStore? _strideStore;
  final DateTime Function() _clock;

  /// A8: the barometric altitude (anchored to the terrain model) when the
  /// phone has a barometer; null → the fix keeps its GPS altitude.
  final double? Function()? _fusedAltitudeM;
  List<({double lat, double lon})>? _trailContext;
  final int? Function()? _activeSegmentHint;
  bool _cycling;
  geo.Position? _seed;

  late FixPlausibilityGate _gate;
  final ColdStartWarmupGate _warmupGate = ColdStartWarmupGate();
  final LookaheadTrailSmoother _smoother = LookaheadTrailSmoother();
  DateTime? _sessionStart;
  StepKalmanFilter _kalman = StepKalmanFilter();
  Timer? _timer;
  bool _disposed = false;
  bool _kalmanTierChange = false;

  FilteredFix? _lastFiltered;
  NavFix? _lastAcceptedRaw;

  (FilteredFix, int)? _strideStart;
  bool _strideDirty = false;
  DateTime? _lastStrideSaveAt;
  DateTime? _lastStepsTraceAt;

  /// Last accepted, filtered position (null before the first one).
  FilteredFix? get lastFiltered => _lastFiltered;

  /// Last raw fix that the gate and the filter accepted (G3 C6 reports,
  /// A10 peak finder).
  NavFix? get lastAcceptedRaw => _lastAcceptedRaw;

  bool get isCycling => _cycling;
  double get strideM => _kalman.strideM;

  bool get isWarmupLocked => _warmupGate.isLocked;
  int get warmupAcceptedFixes => _warmupGate.acceptedWarmupFixes;
  int get warmupRequiredFixes => _warmupGate.requiredGoodFixes;

  void setTrailContext(List<({double lat, double lon})>? trailContext) {
    _trailContext = trailContext;
  }

  FixPlausibilityGate _buildGate() => FixPlausibilityGate(
    maxAccuracyM: _isRecording ? recordingMaxAccuracyM : navigatingMaxAccuracyM,
    maxSpeedMps: _cycling ? cyclingMaxSpeedMps : hikingMaxSpeedMps,
  );

  /// Cycling raises the gate's speed limit and turns the engine's step
  /// rules off. A new gate re-anchors on the next fix.
  void setCycling(bool cycling) {
    if (_disposed || cycling == _cycling) return;
    _cycling = cycling;
    _gate = _buildGate();
    _engine.setCycling(cycling);
  }

  /// Loads the learned stride. Applied only while the filter has not
  /// started (the stride is a constructor value of the filter).
  Future<void> loadStride() async {
    final stride = await _strideStore?.load();
    if (stride == null || _disposed || _kalman.isInitialized) return;
    _kalman = StepKalmanFilter(strideM: stride);
  }

  NavFixResult onPosition(geo.Position pos) {
    final raw = navFixFromPosition(pos);
    if (_disposed) {
      return NavFixResult(
        raw: raw,
        verdict: const GateVerdict.reject(FixRejectReason.invalid),
      );
    }

    // 0. The seed is shown, never trusted: it can be minutes old.
    final seed = _seed;
    if (seed != null && identical(pos, seed)) {
      _seed = null;
      if (!raw.isValid) {
        return NavFixResult(
          raw: raw,
          verdict: const GateVerdict.reject(FixRejectReason.invalid),
        );
      }
      return NavFixResult(
        raw: raw,
        verdict: const GateVerdict.accept(),
        isSeed: true,
        filtered: FilteredFix(
          lat: raw.lat,
          lon: raw.lon,
          accuracyM: math.max(
            StepKalmanFilter.minOutputAccuracyM,
            raw.accuracyM,
          ),
          time: raw.time,
          speedMps: 0,
          stationary: false,
        ),
      );
    }

    // 1. Cold-start warm-up evaluation (DI-1) + tier-change flag.
    if (raw.isValid) {
      _sessionStart ??= raw.time;
    }
    final warmupLocked = raw.isValid
        ? _warmupGate.evaluate(
            raw,
            sessionStart: _sessionStart ?? raw.time,
          )
        : _warmupGate.isLocked;

    // Provider options changed since the last fix → stricter first fix.
    if (_consumeTierChange()) {
      _gate.markTierChange();
      _kalmanTierChange = true;
    }

    // 2. Gate, with the steps walked since the last accepted fix.
    final last = _gate.lastAccepted;
    final steps = last == null
        ? null
        : _engine.recentSteps(_clock().difference(last.time));
    final verdict = _gate.evaluate(
      raw,
      stepsSinceLastAccepted: steps,
      vehicle: _engine.isVehicle,
    );
    NavTrace.instance.fix(raw, verdict);

    // 3. The engine sees every valid fix, flagged accepted or not.
    if (raw.isValid) {
      _engine.ingestGpsFix(
        lat: raw.lat,
        lon: raw.lon,
        speedMps: raw.speedMps ?? 0,
        accuracyM: raw.accuracyM,
        accepted: verdict.accepted,
      );
    }
    if (!verdict.accepted) return NavFixResult(raw: raw, verdict: verdict);

    // 4. Filter. A gate re-anchor restarts the filter and smoother on this fix.
    if (verdict.reanchored) {
      _kalman.reset();
      _smoother.reset();
    }
    final mode = motionModeOf(_engine);
    var filtered = _kalman.update(
      raw,
      mode: mode,
      stepsPerSecond: _engine.stepsPerSecond,
      afterTierChange: _kalmanTierChange,
    );
    _kalmanTierChange = false;
    if (filtered == null) {
      NavTrace.instance.event('kf_reject', {
        'ft': raw.time.toUtc().toIso8601String(),
        'acc': raw.accuracyM,
      });
      return NavFixResult(raw: raw, verdict: verdict);
    }

    // A8 (G1b I-4, contract C-1): FilteredFix.altitudeM = the barometer,
    // anchored to the terrain model, when there is one; else the GPS value.
    final fusedAltitude = _fusedAltitudeM?.call();
    final effectiveAlt = (fusedAltitude != null && fusedAltitude.isFinite)
        ? fusedAltitude
        : filtered.altitudeM;

    // I1-3 (DI-3, CI-4): Dual-path visual smoother never alters filtered.lat/lon.
    final smoothedDisplay = _smoother.smooth(
      fix: NavFix(
        lat: filtered.lat,
        lon: filtered.lon,
        accuracyM: raw.accuracyM,
        time: filtered.time,
        speedMps: filtered.speedMps,
        courseDeg: filtered.courseDeg,
        altitudeM: effectiveAlt,
        verticalAccuracyM: raw.verticalAccuracyM,
      ),
      trailPolyline: _trailContext,
      activeSegmentHintIndex: _activeSegmentHint?.call(),
    );
    filtered = filtered.copyWith(
      altitudeM: effectiveAlt,
      verticalAccuracyM: raw.verticalAccuracyM,
      isWarmup: !warmupLocked,
      displayLat: smoothedDisplay?.lat,
      displayLon: smoothedDisplay?.lon,
    );

    _lastAcceptedRaw = raw;
    _lastFiltered = filtered;
    _learnStride(filtered, mode);
    return NavFixResult(raw: raw, verdict: verdict, filtered: filtered);
  }

  /// 1 s tick: engine evaluation (pushes the 15 s freeze, sleep, GPS
  /// checks), filter prediction (keeps the state current; the dot is NOT
  /// moved by predictions), steps trace, stride save. Stops itself once the
  /// screen is gone. Returns the prediction (tests).
  FilteredFix? tick() {
    if (_disposed) return null;
    if (!_isActive()) {
      dispose();
      return null;
    }
    final now = _clock();
    _engine.evaluateTick();
    final predicted = _kalman.predict(
      now,
      mode: motionModeOf(_engine),
      stepsPerSecond: _engine.stepsPerSecond,
    );
    final lastTrace = _lastStepsTraceAt;
    if (lastTrace == null || now.difference(lastTrace) >= stepsTraceInterval) {
      _lastStepsTraceAt = now;
      final total = _engine.stepsTotal;
      if (total != null) NavTrace.instance.event('steps', {'total': total});
    }
    final lastSave = _lastStrideSaveAt;
    if (_strideDirty &&
        (lastSave == null || now.difference(lastSave) >= strideSaveInterval)) {
      _saveStride(now);
    }
    return predicted;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    if (_strideDirty) _saveStride(_clock());
    unawaited(NavTrace.instance.stop());
  }

  void _saveStride(DateTime now) {
    _strideDirty = false;
    _lastStrideSaveAt = now;
    final store = _strideStore;
    if (store != null) unawaited(store.save(_kalman.strideM));
  }

  /// One stride sample per ≥ 60 s of uninterrupted walking with a counter:
  /// straight-line filtered distance ÷ steps (A7 rejects implausible ones).
  void _learnStride(FilteredFix f, MotionMode mode) {
    final total = _engine.stepsTotal;
    if (mode != MotionMode.walking ||
        !_engine.hasStepCounter ||
        total == null) {
      _strideStart = null;
      return;
    }
    final start = _strideStart;
    if (start == null) {
      _strideStart = (f, total);
      return;
    }
    final span = f.time.difference(start.$1.time);
    if (span < strideWindow) return;
    final before = _kalman.strideM;
    _kalman.learnStride(
      distanceM: navDistanceM(start.$1.lat, start.$1.lon, f.lat, f.lon),
      steps: total - start.$2,
      span: span,
    );
    if (_kalman.strideM != before) _strideDirty = true;
    _strideStart = (f, total);
  }
}

/// `nav_stride.json` in the app documents directory:
/// `{"strideM": 0.74, "savedAt": "<ISO-8601 UTC>"}`. Atomic write (tmp +
/// rename). Errors are swallowed: without a file the default 0.72 m is used.
class StrideStore {
  StrideStore({
    Future<Directory> Function()? directory,
    DateTime Function()? clock,
  }) : _directory = directory ?? getApplicationDocumentsDirectory,
       _clock = clock ?? DateTime.now;

  static const String fileName = 'nav_stride.json';

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;

  /// The stored stride, or null when missing, unreadable or outside
  /// 0.45–1.0 m.
  Future<double?> load() async {
    try {
      final dir = await _directory();
      final file = File('${dir.path}/$fileName');
      if (!await file.exists()) return null;
      final json = jsonDecode(await file.readAsString());
      if (json is! Map) return null;
      final v = json['strideM'];
      if (v is! num || !v.isFinite) return null;
      final stride = v.toDouble();
      if (stride < StepKalmanFilter.minStrideM ||
          stride > StepKalmanFilter.maxStrideM) {
        return null;
      }
      return stride;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(double strideM) async {
    if (!strideM.isFinite) return;
    try {
      final dir = await _directory();
      await atomicWriteString(
        File('${dir.path}/$fileName'),
        jsonEncode({
          'strideM': double.parse(strideM.toStringAsFixed(3)),
          'savedAt': _clock().toUtc().toIso8601String(),
        }),
      );
    } catch (_) {}
  }
}
