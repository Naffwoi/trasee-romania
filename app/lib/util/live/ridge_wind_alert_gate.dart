import 'dart:math' as math;

import 'package:hiiko/util/navigation/eta_calculator.dart' show NavTrackPoint;

/// Default ridge elevation margin below the route's highest point used to
/// identify the exposed upper-ridge span (`RD11-6`).
const double kRidgeElevationMarginMeters = 80.0;

/// Maximum ETA window (exclusive) before reaching an exposed ridge segment for
/// surfacing the in-navigation ridge wind warning card (`< 60 min`).
const int kRidgeWindAlertLeadMinutes = 60;

/// Once-per-day gate for in-navigation ridge wind warnings (`NavRidgeWindCard`)
/// and trail freezing advisories (`NavFreezingTrailChip`).
class RidgeWindAlertGate {
  RidgeWindAlertGate({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Set<String> _shownWindKeys = <String>{};
  final Set<String> _shownFreezingKeys = <String>{};

  static String _dayKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Returns `true` at most once per `(segmentKey, YYYY-MM-DD)` day when
  /// [ridgeWindSeverity] is `'danger'` and [etaToRidgeMinutes] is `< 60`.
  bool shouldShowWindCard({
    required String segmentKey,
    required String ridgeWindSeverity,
    required int? etaToRidgeMinutes,
    DateTime? now,
  }) {
    final cleanKey = segmentKey.trim();
    if (cleanKey.isEmpty) return false;
    if (ridgeWindSeverity.trim().toLowerCase() != 'danger') return false;
    if (etaToRidgeMinutes == null ||
        etaToRidgeMinutes < 0 ||
        etaToRidgeMinutes >= kRidgeWindAlertLeadMinutes) {
      return false;
    }
    final composite = '$cleanKey|${_dayKey(now ?? _clock())}';
    if (_shownWindKeys.contains(composite)) return false;
    _shownWindKeys.add(composite);
    return true;
  }

  /// Returns `true` at most once per `(trailKey, YYYY-MM-DD)` day when
  /// [freezingOnTrail] is `true`.
  bool shouldShowFreezingChip({
    required String trailKey,
    required bool freezingOnTrail,
    DateTime? now,
  }) {
    if (!freezingOnTrail) return false;
    final cleanKey = trailKey.trim();
    if (cleanKey.isEmpty) return false;
    final composite = '$cleanKey|${_dayKey(now ?? _clock())}';
    if (_shownFreezingKeys.contains(composite)) return false;
    _shownFreezingKeys.add(composite);
    return true;
  }

  void reset() {
    _shownWindKeys.clear();
    _shownFreezingKeys.clear();
  }
}

/// Identifies the highest/ridge span ahead of [currentAlongM] along [points]
/// and estimates ETA in minutes to reach that span.
///
/// Returns `null` when the track has no valid elevation profile or the hiker
/// has already passed the ridge span. The returned `segmentKey` is derived from
/// the span's fixed along-track bounds so it stays stable as the hiker advances
/// toward the same ridge.
({String segmentKey, int etaMinutes})? estimateUpcomingRidgeSegment({
  required List<NavTrackPoint> points,
  required double currentAlongM,
  int? remainingSeconds,
  double? totalDistanceM,
  double fallbackSpeedMps = 0.9,
  String trailKey = '',
  double ridgeMarginMeters = kRidgeElevationMarginMeters,
}) {
  if (points.length < 2 || !currentAlongM.isFinite) return null;

  var routeMaxEle = double.negativeInfinity;
  var maxEleIndex = -1;
  for (var i = 0; i < points.length; i++) {
    final p = points[i];
    if (!p.ele.isFinite || !p.distanceM.isFinite) continue;
    if (p.ele > routeMaxEle) {
      routeMaxEle = p.ele;
      maxEleIndex = i;
    }
  }
  if (maxEleIndex < 0 || routeMaxEle <= 0.0) return null;

  final threshold = routeMaxEle - ridgeMarginMeters;

  // Expand around the peak to capture its contiguous ridge span, and also check
  // if another high span (>= threshold) lies ahead after currentAlongM.
  var spanStartIdx = maxEleIndex;
  while (spanStartIdx > 0 &&
      points[spanStartIdx - 1].ele.isFinite &&
      points[spanStartIdx - 1].ele >= threshold) {
    spanStartIdx--;
  }
  var spanEndIdx = maxEleIndex;
  while (spanEndIdx + 1 < points.length &&
      points[spanEndIdx + 1].ele.isFinite &&
      points[spanEndIdx + 1].ele >= threshold) {
    spanEndIdx++;
  }

  var spanStartM = points[spanStartIdx].distanceM;
  var spanEndM = points[spanEndIdx].distanceM;

  // If the primary peak span is already behind the hiker, look for any later
  // secondary ridge span meeting the same elevation band.
  if (spanEndM < currentAlongM) {
    var nextStart = -1;
    var nextEnd = -1;
    for (var i = spanEndIdx + 1; i < points.length; i++) {
      final p = points[i];
      if (!p.ele.isFinite || !p.distanceM.isFinite) continue;
      if (p.ele >= threshold && p.distanceM >= currentAlongM) {
        if (nextStart < 0) nextStart = i;
        nextEnd = i;
      } else if (nextStart >= 0) {
        break;
      }
    }
    if (nextStart < 0) return null;
    spanStartM = points[nextStart].distanceM;
    spanEndM = points[nextEnd].distanceM;
  }

  final distanceToRidgeM = math.max(0.0, spanStartM - currentAlongM);
  final routeTotalM =
      (totalDistanceM != null && totalDistanceM.isFinite && totalDistanceM > 0)
      ? totalDistanceM
      : points.last.distanceM;
  final remainingRouteM = math.max(0.0, routeTotalM - currentAlongM);

  final int etaMinutes;
  if (distanceToRidgeM <= 0.0) {
    etaMinutes = 0;
  } else if (remainingSeconds != null &&
      remainingSeconds > 0 &&
      remainingRouteM > 0.0) {
    final fraction = (distanceToRidgeM / remainingRouteM).clamp(0.0, 1.0);
    etaMinutes = ((fraction * remainingSeconds) / 60.0).round();
  } else {
    final speed = (fallbackSpeedMps.isFinite && fallbackSpeedMps > 0.0)
        ? fallbackSpeedMps
        : 0.9;
    etaMinutes = ((distanceToRidgeM / speed) / 60.0).round();
  }

  final prefix = trailKey.trim().isEmpty ? 'ridge' : trailKey.trim();
  final startBucket = (spanStartM / 250.0).round();
  final endBucket = (spanEndM / 250.0).round();
  return (segmentKey: '$prefix:$startBucket-$endBucket', etaMinutes: etaMinutes);
}
