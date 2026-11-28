import 'dart:math' show exp;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/material.dart'
    show AnimationController, CurvedAnimation, Curves;
import 'package:flutter/scheduler.dart' show Ticker, TickerProvider;
import 'package:hiiko/provider/foreground_position_stream_provider.dart'
    show LocationMarkerPosition;
import 'package:hiiko/util/map/compass_rate_policy.dart'
    show CameraPushThrottle;
import 'package:hiiko/util/map/heading_math.dart'
    show
        WalkingCourseArbiter,
        lerpBearing,
        normalizeHeading,
        shortestAngleDelta;

typedef NavMoveCameraCallback = void Function(
  double lat,
  double lon,
  double bearing,
);
typedef NavAnimateCameraCallback = void Function(
  double lat,
  double lon,
  double bearing,
  Duration duration,
);

/// Owns the navigation screen's smooth location-puck interpolation, discrete
/// raw-fix publication (for SOS), compass heading smoothing, heading-up bearing
/// easing, and follow/recenter state.
class NavCameraFollowController {
  NavCameraFollowController({
    required TickerProvider vsync,
    required this._onMoveCamera,
    required this._onAnimateCamera,
    this._onFollowStateChanged,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _positionAnimController = AnimationController(
      vsync: vsync,
      duration: const Duration(milliseconds: 200),
    )..addListener(_applyAnimatedFrame);
    _positionCurve = CurvedAnimation(
      parent: _positionAnimController,
      curve: Curves.fastOutSlowIn,
    );

    _bearingTransitionController = AnimationController(
      vsync: vsync,
      duration: const Duration(milliseconds: 400),
    )..addListener(_applyBearingTransition);
    _bearingTransitionCurve = CurvedAnimation(
      parent: _bearingTransitionController,
      curve: Curves.easeInOut,
    );

    _bearingFollowTicker = vsync.createTicker(_onBearingFollowTick);
  }

  static const double _kBearingFollowTauSeconds = 0.15;
  static const double _kHeadingSmoothingAlpha = 0.35;

  final NavMoveCameraCallback _onMoveCamera;
  final NavAnimateCameraCallback _onAnimateCamera;
  final void Function()? _onFollowStateChanged;
  final DateTime Function() _clock;
  final CameraPushThrottle _cameraPushThrottle = CameraPushThrottle();

  /// Animated (60–120 Hz) position driving the map puck and smooth camera follow.
  final ValueNotifier<LocationMarkerPosition?> currentPosition =
      ValueNotifier<LocationMarkerPosition?>(null);

  /// Discrete raw GPS fix notifier (updated once per incoming GPS fix, never on
  /// 60 Hz animation frames) — safe to pass to the SOS dialog without causing
  /// high-frequency rebuilds.
  final ValueNotifier<LocationMarkerPosition?> rawFixNotifier =
      ValueNotifier<LocationMarkerPosition?>(null);

  /// Smoothed device heading in degrees `[0, 360)` for the LocationPuck cone.
  final ValueNotifier<double?> headingNotifier = ValueNotifier<double?>(null);

  /// Throttled camera bearing in degrees for the standalone compass button.
  final ValueNotifier<double> compassBearingNotifier = ValueNotifier<double>(
    0.0,
  );

  late final AnimationController _positionAnimController;
  late final CurvedAnimation _positionCurve;
  late final AnimationController _bearingTransitionController;
  late final CurvedAnimation _bearingTransitionCurve;
  late final Ticker _bearingFollowTicker;

  double? _animStartLat;
  double? _animStartLon;
  double? _animTargetLat;
  double? _animTargetLon;
  double _animAccuracy = 0;

  double? _lastLat;
  double? _lastLon;

  double _mapBearing = 0;
  double _bearingTransitionStart = 0;
  double _bearingTransitionTarget = 0;
  Duration? _lastBearingFollowElapsed;

  double? _smoothedHeading;
  bool _followEnabled = true;
  bool _headingUp = false;
  bool _headingSensorActive = false;

  /// Accuracy (degrees) of the heading in [_smoothedHeading]; null = unknown.
  double? _headingAccuracyDeg;

  /// GPS course on foot replaces the compass (A6).
  final WalkingCourseArbiter _course = WalkingCourseArbiter();

  bool get followEnabled => _followEnabled;
  bool get headingUp => _headingUp;
  double get mapBearing => _mapBearing;
  double? get smoothedHeading => _smoothedHeading;
  double? get latestLat => _animTargetLat ?? _lastLat;
  double? get latestLon => _animTargetLon ?? _lastLon;
  double? get lastInterpolatedLat => _lastLat;
  double? get lastInterpolatedLon => _lastLon;
  double get latestAccuracy => _animAccuracy;
  ValueListenable<LocationMarkerPosition?> get liveRawFixListenable =>
      rawFixNotifier;

  /// Records a new fix, publishes [rawFixNotifier], and starts the 200 ms
  /// position tween toward it. [stationary] (the filter's zero-velocity
  /// state, and not a gate re-anchor — the caller passes
  /// `f.stationary && !reanchored`) holds the dot where it is: GPS drift
  /// while you sit never moves it. Non-finite coordinates are ignored.
  void onFix({
    required double lat,
    required double lon,
    required double accuracy,
    double? gpsHeading,
    double? gpsSpeed,
    double deadbandDeg = 0.5,
    bool stationary = false,
    DateTime? fixTime,
    double? stepsPerSecond,
    // G3 C8: false when the dot is driven by the progress controller's
    // `displayPosition` (navigation screen); heading and the raw-fix
    // notifier are still updated here.
    bool moveMarker = true,
  }) {
    if (!lat.isFinite || !lon.isFinite) return;
    final acc = accuracy.isFinite && accuracy >= 0 ? accuracy : _animAccuracy;
    final course = _course.onFix(
      at: fixTime ?? _clock(),
      courseDeg: gpsHeading,
      speedMps: gpsSpeed,
      accuracyM: acc,
      stepsPerSecond: stepsPerSecond,
    );
    if (course != null) {
      _applyHeading(
        course,
        deadbandDeg: deadbandDeg,
        accuracyDeg: WalkingCourseArbiter.courseAccuracyDeg,
      );
    } else if (_smoothedHeading == null &&
        gpsHeading != null &&
        gpsHeading.isFinite &&
        gpsHeading >= 0 &&
        gpsSpeed != null &&
        gpsSpeed > 0.5) {
      _applyHeading(
        gpsHeading,
        deadbandDeg: deadbandDeg,
        accuracyDeg: WalkingCourseArbiter.courseAccuracyDeg,
      );
    }
    final heldLat = _animTargetLat;
    final heldLon = _animTargetLon;
    var hold = false;
    var outLat = lat;
    var outLon = lon;
    if (stationary && heldLat != null && heldLon != null) {
      hold = true;
      outLat = heldLat;
      outLon = heldLon;
    }
    rawFixNotifier.value = LocationMarkerPosition(
      latitude: outLat,
      longitude: outLon,
      accuracy: acc,
      heading: _smoothedHeading,
      headingAccuracy: _smoothedHeading == null ? null : _headingAccuracyDeg,
    );
    if (hold) {
      _animAccuracy = acc;
    } else if (moveMarker) {
      animateMarkerTo(lat, lon, acc);
    }
  }

  /// Smoothly interpolates the live map marker (and camera when following) to
  /// `[lat, lon]` — also called by the 1 Hz pace coaster during weak GPS.
  /// Non-finite coordinates are ignored; a non-finite accuracy keeps the
  /// previous one.
  void animateMarkerTo(double lat, double lon, double accuracy) {
    if (!lat.isFinite || !lon.isFinite) return;
    final startLat = _lastLat;
    final startLon = _lastLon;
    _animStartLat = startLat != null && startLat.isFinite ? startLat : lat;
    _animStartLon = startLon != null && startLon.isFinite ? startLon : lon;
    _animTargetLat = lat;
    _animTargetLon = lon;
    if (accuracy.isFinite && accuracy >= 0) _animAccuracy = accuracy;
    _positionAnimController.forward(from: 0);
  }

  /// Compass heading (degrees, true north) with its accuracy. Ignored while
  /// the GPS course on foot is active and fresh (A6).
  void onHeading(
    double rawDegrees, {
    required double deadbandDeg,
    double? accuracyDeg,
  }) {
    if (_course.active) {
      if (!_course.isStale(_clock())) return;
      _course.reset();
    }
    _applyHeading(
      rawDegrees,
      deadbandDeg: deadbandDeg,
      accuracyDeg: accuracyDeg,
    );
  }

  /// Low-pass smooths a heading in degrees and updates [headingNotifier] when
  /// the smoothed delta exceeds [deadbandDeg].
  void _applyHeading(
    double rawDegrees, {
    required double deadbandDeg,
    double? accuracyDeg,
  }) {
    if (!rawDegrees.isFinite) return;
    _headingAccuracyDeg = accuracyDeg;
    final normalized = normalizeHeading(rawDegrees);
    final previous = _smoothedHeading;
    _smoothedHeading = previous == null
        ? normalized
        : lerpBearing(previous, normalized, _kHeadingSmoothingAlpha);
    if (previous != null &&
        shortestAngleDelta(previous, _smoothedHeading!).abs() < deadbandDeg) {
      return;
    }
    headingNotifier.value = _smoothedHeading;
  }

  /// Updates whether the hardware orientation sensor is currently active so
  /// continuous heading-up easing only ticks while samples can arrive.
  void syncHeadingSensorActive(bool active) {
    _headingSensorActive = active;
    _syncBearingFollowTicker();
  }

  /// User toggled the compass button: enters/exits heading-up mode, re-enables
  /// follow when entering heading-up, and smoothly animates the camera bearing.
  void toggleHeadingUp() {
    _headingUp = !_headingUp;
    if (_headingUp) _followEnabled = true;
    _onFollowStateChanged?.call();
    _syncBearingFollowTicker();
    animateBearingTo(_headingUp ? (_smoothedHeading ?? 0) : 0);
  }

  /// Single-finger map drag broke follow mode.
  void onPanStart() {
    if (!_followEnabled) return;
    _followEnabled = false;
    _onFollowStateChanged?.call();
    _syncBearingFollowTicker();
  }

  /// User tapped recenter: re-enables follow and animates back to the latest
  /// position while preserving prior heading-up vs north-up preference.
  void onRecenter() {
    _followEnabled = true;
    _onFollowStateChanged?.call();
    _syncBearingFollowTicker();
    final pos = currentPosition.value ?? rawFixNotifier.value;
    if (pos == null) return;
    _mapBearing = _headingUp ? (_smoothedHeading ?? _mapBearing) : 0;
    syncCompassBearing(_mapBearing);
    _onAnimateCamera(
      pos.latitude,
      pos.longitude,
      _mapBearing,
      const Duration(milliseconds: 300),
    );
  }

  /// Smoothly animates [_mapBearing] to [target] over 400 ms.
  void animateBearingTo(double target) {
    _bearingTransitionStart = _mapBearing;
    _bearingTransitionTarget = normalizeHeading(target);
    _bearingTransitionController.forward(from: 0);
  }

  /// Syncs the standalone compass button bearing with a 0.25° deadband.
  void syncCompassBearing(double bearing) {
    if ((compassBearingNotifier.value - bearing).abs() >= 0.25 ||
        (bearing == 0 && compassBearingNotifier.value != 0)) {
      compassBearingNotifier.value = bearing;
    }
  }

  void _onBearingFollowTick(Duration elapsed) {
    final target = _smoothedHeading;
    if (target == null || _bearingTransitionController.isAnimating) {
      _lastBearingFollowElapsed = elapsed;
      return;
    }
    final last = _lastBearingFollowElapsed;
    _lastBearingFollowElapsed = elapsed;
    if (last == null) return;
    final dtSeconds =
        (elapsed - last).inMicroseconds / Duration.microsecondsPerSecond;
    if (dtSeconds <= 0) return;
    final alpha = 1 - exp(-dtSeconds / _kBearingFollowTauSeconds);
    final previous = _mapBearing;
    _mapBearing = lerpBearing(_mapBearing, target, alpha);
    syncCompassBearing(_mapBearing);
    if (shortestAngleDelta(previous, _mapBearing).abs() < 0.02) return;
    _pushCamera();
  }

  void _syncBearingFollowTicker() {
    final shouldRun = _followEnabled && _headingUp && _headingSensorActive;
    if (shouldRun && !_bearingFollowTicker.isTicking) {
      _lastBearingFollowElapsed = null;
      _bearingFollowTicker.start();
    } else if (!shouldRun && _bearingFollowTicker.isTicking) {
      _bearingFollowTicker.stop();
    }
  }

  void _publishMarker() {
    final lat = _lastLat;
    final lon = _lastLon;
    if (lat == null || lon == null) return;
    currentPosition.value = LocationMarkerPosition(
      latitude: lat,
      longitude: lon,
      accuracy: _animAccuracy,
      heading: _smoothedHeading,
      headingAccuracy: _smoothedHeading == null ? null : _headingAccuracyDeg,
    );
  }

  void _applyAnimatedFrame() {
    final targetLat = _animTargetLat;
    final targetLon = _animTargetLon;
    if (targetLat == null || targetLon == null) return;

    final t = _positionCurve.value;
    final nextLat = lerpDouble(_animStartLat, targetLat, t);
    final nextLon = lerpDouble(_animStartLon, targetLon, t);
    if (nextLat == null ||
        nextLon == null ||
        !nextLat.isFinite ||
        !nextLon.isFinite) {
      return; // never publish or push a non-finite frame (T5)
    }
    _lastLat = nextLat;
    _lastLon = nextLon;
    _publishMarker();
    _pushCamera(force: _positionAnimController.value >= 1.0);
  }

  void _applyBearingTransition() {
    _mapBearing = lerpBearing(
      _bearingTransitionStart,
      _bearingTransitionTarget,
      _bearingTransitionCurve.value,
    );
    syncCompassBearing(_mapBearing);
    _pushCamera(force: _bearingTransitionController.value >= 1.0);
  }

  void _pushCamera({bool force = false}) {
    if (!_followEnabled) return;
    final lat = _lastLat;
    final lon = _lastLon;
    if (lat == null || lon == null) return;
    final nowElapsed = Duration(microseconds: _clock().microsecondsSinceEpoch);
    if (!_cameraPushThrottle.shouldPush(nowElapsed, isFinalFrame: force)) {
      return;
    }
    _onMoveCamera(lat, lon, _mapBearing);
  }

  void dispose() {
    _positionAnimController.dispose();
    _bearingTransitionController.dispose();
    _bearingFollowTicker.dispose();
    currentPosition.dispose();
    rawFixNotifier.dispose();
    headingNotifier.dispose();
    compassBearingNotifier.dispose();
  }
}
