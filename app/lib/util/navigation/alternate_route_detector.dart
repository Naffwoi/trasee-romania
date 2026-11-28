import 'dart:math' as math;

import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/move_or_elapsed_gate.dart';

/// Contract C-8: a Valhalla route on real paths from the user to the end of
/// the planned trail, offered as „Schimbă ruta”.
class RouteSwitchOffer {
  const RouteSwitchOffer({
    required this.route,
    required this.extraM,
    required this.extraMin,
    required this.destinationName,
  });
  final List<NavTrackPoint> route;
  final double extraM; // negative = shorter than the planned remainder
  final int extraMin;
  final String destinationName;
}

/// Offline variant (DF-3): no route can be computed, the app only asks
/// whether to stop the off-trail alerts.
class RouteSwitchOfflineOffer {
  const RouteSwitchOfflineOffer({required this.destinationName});
  final String destinationName;
}

class _Sample {
  const _Sample(this.position, this.distanceToDestM);
  final ml.Geographic position;
  final double distanceToDestM;
}

/// Notices that the user, confirmed off-trail, walks steadily towards the
/// trail's end on another path (T6), and decides whether a candidate route
/// is acceptable (DF-3). Pure logic; the caller fetches the candidate.
class AlternateRouteDetector {
  AlternateRouteDetector({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const double minCrossTrackM = 120.0;
  static const double checkEveryM = 250.0;
  static const Duration checkEvery = Duration(seconds: 60);
  static const int samplesNeeded = 3;
  static const double minShrinkPerCheckM = 20.0;
  static const double minMoveForCourseM = 15.0;
  static const double maxCourseChangeDeg = 35.0;
  static const double minDestinationDistanceM = 50.0;
  static const Duration declineSnooze = Duration(minutes: 15);
  static const Duration retryAfterNoCandidate = Duration(minutes: 5);
  static const double extraRatio = 0.25;
  static const double extraFloorM = 1000.0;

  final DateTime Function() _clock;
  final MoveOrElapsedGate _gate = MoveOrElapsedGate(
    minDistanceMeters: checkEveryM,
    minElapsed: checkEvery,
  );
  final List<_Sample> _samples = <_Sample>[];
  DateTime? _snoozedUntil;
  bool _awaitingCandidate = false;
  bool _stoppedUntilOnTrail = false;

  /// True between a positive [observe] and the caller's answer
  /// ([evaluateCandidate] / [candidateUnavailable]).
  bool get isAwaitingCandidate => _awaitingCandidate;

  /// DF-3: `candidate ≤ remaining + max(25 % × remaining, 1000 m)`.
  static bool isWithinDf3({
    required double candidateM,
    required double remainingM,
  }) {
    if (!candidateM.isFinite || !remainingM.isFinite || candidateM <= 0.0) {
      return false;
    }
    final rem = math.max(0.0, remainingM);
    return candidateM <= rem + math.max(extraRatio * rem, extraFloorM);
  }

  /// Feeds one matched fix. Returns true exactly once when the caller should
  /// fetch a candidate route to [destination].
  bool observe({
    required ml.Geographic user,
    required bool offTrailConfirmed,
    required double crossTrackM,
    required ml.Geographic destination,
  }) {
    if (!_finite(user) || !_finite(destination) || !crossTrackM.isFinite) {
      return false;
    }
    if (!offTrailConfirmed) {
      _stoppedUntilOnTrail = false;
      _clearSamples();
      return false;
    }
    if (_stoppedUntilOnTrail || _awaitingCandidate) return false;
    final now = _clock();
    final snooze = _snoozedUntil;
    if (snooze != null && now.isBefore(snooze)) return false;
    if (crossTrackM < minCrossTrackM) {
      _clearSamples();
      return false;
    }
    if (!_gate.shouldFire(user, now)) return false;
    _gate.record(user, now);

    final distToDest = _distanceM(user, destination);
    if (distToDest < minDestinationDistanceM) {
      _clearSamples();
      return false;
    }
    _samples.add(_Sample(user, distToDest));
    if (_samples.length > samplesNeeded) _samples.removeAt(0);
    if (_samples.length < samplesNeeded || !_isSteadyApproach()) return false;

    _awaitingCandidate = true;
    _clearSamples();
    return true;
  }

  /// Applies DF-3 to [candidate] (the Valhalla route from the user to the
  /// trail's end). Returns the offer, or null (and waits
  /// [retryAfterNoCandidate] before the next check).
  RouteSwitchOffer? evaluateCandidate({
    required List<NavTrackPoint> candidate,
    required double remainingPlannedM,
    required double remainingPlannedBaseSec,
    required double paceFactor,
    required String destinationName,
    required bool isCycling,
  }) {
    _awaitingCandidate = false;
    if (candidate.length < 2) {
      _snoozeRetry();
      return null;
    }
    final candidateM = candidate.last.distanceM - candidate.first.distanceM;
    if (!isWithinDf3(candidateM: candidateM, remainingM: remainingPlannedM)) {
      _snoozeRetry();
      return null;
    }
    final calc = EtaCalculator.fromPoints(candidate, isCycling: isCycling);
    final candBaseSec = calc.baseSecondsAt(candidate.last.distanceM);
    final pace = paceFactor.isFinite && paceFactor > 0.0 ? paceFactor : 1.0;
    final remBase = remainingPlannedBaseSec.isFinite
        ? remainingPlannedBaseSec
        : 0.0;
    final extraSec = (candBaseSec - remBase) * pace;
    return RouteSwitchOffer(
      route: List<NavTrackPoint>.unmodifiable(candidate),
      extraM: candidateM - math.max(0.0, remainingPlannedM),
      extraMin: extraSec.isFinite ? (extraSec / 60.0).round() : 0,
      destinationName: destinationName,
    );
  }

  /// Valhalla returned no route, or the request failed / was offline.
  void candidateUnavailable() {
    _awaitingCandidate = false;
    _snoozeRetry();
  }

  /// „Rămân pe traseu” / „Nu”.
  void declined() => snoozeFor(declineSnooze);

  /// Silences the detector for [duration] (offline „Da”: 30 min).
  void snoozeFor(Duration duration) {
    _awaitingCandidate = false;
    _snoozedUntil = _clock().add(duration);
    _clearSamples();
  }

  /// „Schimbă ruta”: no more checks until the next confirmed off-trail.
  void accepted() {
    _awaitingCandidate = false;
    _stoppedUntilOnTrail = true;
    _clearSamples();
  }

  /// Called by `replaceActiveRoute`: forget everything except a snooze.
  void reset() {
    _awaitingCandidate = false;
    _stoppedUntilOnTrail = false;
    _clearSamples();
  }

  void _snoozeRetry() {
    _snoozedUntil = _clock().add(retryAfterNoCandidate);
    _clearSamples();
  }

  void _clearSamples() {
    _samples.clear();
    _gate.reset();
  }

  bool _isSteadyApproach() {
    for (var i = 1; i < _samples.length; i++) {
      final shrink =
          _samples[i - 1].distanceToDestM - _samples[i].distanceToDestM;
      if (shrink < minShrinkPerCheckM) return false;
    }
    final courses = <double>[];
    for (var i = 1; i < _samples.length; i++) {
      final a = _samples[i - 1].position;
      final b = _samples[i].position;
      if (_distanceM(a, b) < minMoveForCourseM) return false;
      courses.add(_bearingDeg(a, b));
    }
    for (var i = 1; i < courses.length; i++) {
      var diff = (courses[i] - courses[i - 1]).abs() % 360.0;
      if (diff > 180.0) diff = 360.0 - diff;
      if (diff > maxCourseChangeDeg) return false;
    }
    return true;
  }

  static bool _finite(ml.Geographic g) => g.lat.isFinite && g.lon.isFinite;

  static double _distanceM(ml.Geographic a, ml.Geographic b) =>
      ml.SphericalGreatCircle(a).distanceTo(b);

  static double _bearingDeg(ml.Geographic a, ml.Geographic b) {
    final dy = b.lat - a.lat;
    final dx = (b.lon - a.lon) * math.cos(a.lat * math.pi / 180.0);
    final deg = math.atan2(dx, dy) * 180.0 / math.pi;
    return deg < 0 ? deg + 360.0 : deg;
  }
}

/// „Predeal - Cabana Gârbova - Azuga” → „Azuga”. Splits on a spaced hyphen,
/// en dash or em dash first (so „Babele-Sfinx” stays whole), then on a bare
/// en/em dash. Returns '' when nothing usable is left; the UI then shows
/// `route_switch_destination_fallback`.
String destinationNameFromTrailName(String trailName) {
  final name = trailName.trim();
  if (name.isEmpty) return '';
  String lastNonEmpty(List<String> parts) {
    for (var i = parts.length - 1; i >= 0; i--) {
      final p = parts[i].trim();
      if (p.isNotEmpty) return p;
    }
    return '';
  }

  final spaced = name.split(RegExp(r'\s[-–—]\s?|\s?[–—]\s'));
  if (spaced.length > 1) return lastNonEmpty(spaced);
  final dashed = name.split(RegExp(r'[–—]'));
  if (dashed.length > 1) return lastNonEmpty(dashed);
  return name;
}
