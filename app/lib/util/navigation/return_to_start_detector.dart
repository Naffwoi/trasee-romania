import 'dart:math' as math;

import 'package:hiiko/util/navigation/nav_fix.dart' show navDistanceM;

/// Immutable snapshot returned by [ReturnToStartDetector.evaluate] (`DJ-13`).
class ReturnToStartSnapshot {
  const ReturnToStartSnapshot({
    required this.shouldRemind,
    required this.isArmed,
    required this.hasTriggered,
    required this.withinReturnRadius,
    required this.distanceFromStartM,
    required this.maxExcursionFromStartM,
    required this.stationaryElapsed,
  });

  /// `true` on the single evaluation where the return-to-start reminder fires.
  final bool shouldRemind;
  final bool isArmed;
  final bool hasTriggered;
  final bool withinReturnRadius;
  final double distanceFromStartM;
  final double maxExcursionFromStartM;
  final Duration stationaryElapsed;
}

/// Detects when a hiker has completed an excursion (`>= 1500 m` walked AND
/// `>= 300 m` excursion from start), returned within `60 m` of the start, and
/// remained stationary for `>= 180 s` — emitting at most one reminder per
/// session (`DJ-13`, `CJ-11`).
class ReturnToStartDetector {
  ReturnToStartDetector({
    this.armDistanceM = 1500.0,
    this.minExcursionFromStartM = 300.0,
    this.returnRadiusM = 60.0,
    this.stationaryConfirmDuration = const Duration(seconds: 180),
    double? startLat,
    double? startLon,
  }) : _startLat = _isValidCoord(startLat, startLon) ? startLat : null,
       _startLon = _isValidCoord(startLat, startLon) ? startLon : null;

  final double armDistanceM;
  final double minExcursionFromStartM;
  final double returnRadiusM;
  final Duration stationaryConfirmDuration;

  double? _startLat;
  double? _startLon;
  double? _prevLat;
  double? _prevLon;
  double _maxWalkedDistanceM = 0.0;
  double _maxExcursionFromStartM = 0.0;
  bool _isArmed = false;
  bool _hasTriggered = false;
  DateTime? _stationaryAtStartSince;

  double? get startLat => _startLat;
  double? get startLon => _startLon;
  bool get isArmed => _isArmed;
  bool get hasTriggered => _hasTriggered;
  double get maxExcursionFromStartM => _maxExcursionFromStartM;

  /// Evaluates a location/motion sample and returns the updated state.
  ReturnToStartSnapshot evaluate({
    required double userLat,
    required double userLon,
    required bool isStationary,
    required DateTime timestamp,
    double? walkedDistanceM,
  }) {
    if (!_isValidCoord(userLat, userLon)) {
      return ReturnToStartSnapshot(
        shouldRemind: false,
        isArmed: _isArmed,
        hasTriggered: _hasTriggered,
        withinReturnRadius: false,
        distanceFromStartM: double.infinity,
        maxExcursionFromStartM: _maxExcursionFromStartM,
        stationaryElapsed: Duration.zero,
      );
    }

    if (_startLat == null || _startLon == null) {
      _startLat = userLat;
      _startLon = userLon;
    }

    if (walkedDistanceM != null &&
        walkedDistanceM.isFinite &&
        walkedDistanceM >= 0) {
      _maxWalkedDistanceM = math.max(_maxWalkedDistanceM, walkedDistanceM);
    } else if (_prevLat != null && _prevLon != null && !isStationary) {
      final step = navDistanceM(_prevLat!, _prevLon!, userLat, userLon);
      if (step.isFinite && step > 0) {
        _maxWalkedDistanceM += step;
      }
    }
    _prevLat = userLat;
    _prevLon = userLon;

    final distFromStartM = navDistanceM(
      _startLat!,
      _startLon!,
      userLat,
      userLon,
    );
    if (distFromStartM.isFinite) {
      _maxExcursionFromStartM = math.max(
        _maxExcursionFromStartM,
        distFromStartM,
      );
    }

    if (_maxWalkedDistanceM >= armDistanceM &&
        _maxExcursionFromStartM >= minExcursionFromStartM) {
      _isArmed = true;
    }

    final withinRadius =
        distFromStartM.isFinite && distFromStartM <= returnRadiusM;

    if (_hasTriggered) {
      return ReturnToStartSnapshot(
        shouldRemind: false,
        isArmed: _isArmed,
        hasTriggered: true,
        withinReturnRadius: withinRadius,
        distanceFromStartM: distFromStartM,
        maxExcursionFromStartM: _maxExcursionFromStartM,
        stationaryElapsed: Duration.zero,
      );
    }

    if (!_isArmed || !withinRadius || !isStationary) {
      _stationaryAtStartSince = null;
      return ReturnToStartSnapshot(
        shouldRemind: false,
        isArmed: _isArmed,
        hasTriggered: false,
        withinReturnRadius: withinRadius,
        distanceFromStartM: distFromStartM,
        maxExcursionFromStartM: _maxExcursionFromStartM,
        stationaryElapsed: Duration.zero,
      );
    }

    _stationaryAtStartSince ??= timestamp;
    if (timestamp.isBefore(_stationaryAtStartSince!)) {
      _stationaryAtStartSince = timestamp;
    }
    final elapsed = timestamp.difference(_stationaryAtStartSince!);

    if (elapsed >= stationaryConfirmDuration) {
      _hasTriggered = true;
      return ReturnToStartSnapshot(
        shouldRemind: true,
        isArmed: true,
        hasTriggered: true,
        withinReturnRadius: true,
        distanceFromStartM: distFromStartM,
        maxExcursionFromStartM: _maxExcursionFromStartM,
        stationaryElapsed: elapsed,
      );
    }

    return ReturnToStartSnapshot(
      shouldRemind: false,
      isArmed: true,
      hasTriggered: false,
      withinReturnRadius: true,
      distanceFromStartM: distFromStartM,
      maxExcursionFromStartM: _maxExcursionFromStartM,
      stationaryElapsed: elapsed,
    );
  }

  /// Prevents any reminder from firing for the remainder of the session.
  void suppressForSession() {
    _hasTriggered = true;
    _stationaryAtStartSince = null;
  }

  /// Resets all tracking, arming, and one-shot state.
  void reset({bool clearStartPosition = true}) {
    if (clearStartPosition) {
      _startLat = null;
      _startLon = null;
    }
    _prevLat = null;
    _prevLon = null;
    _maxWalkedDistanceM = 0.0;
    _maxExcursionFromStartM = 0.0;
    _isArmed = false;
    _hasTriggered = false;
    _stationaryAtStartSince = null;
  }

  static bool _isValidCoord(double? lat, double? lon) =>
      lat != null &&
      lon != null &&
      lat.isFinite &&
      lon.isFinite &&
      lat.abs() <= 90.0 &&
      lon.abs() <= 180.0;
}
