import 'dart:math' as math;

import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;

/// Horizontal walking speed used for simple point-to-point ETA estimates:
/// `4.0 km/h` (`4000 / 60` m/min ≈ `66.6667 m/min`).
const double kEtaToMeWalkingMetersPerMinute = 4000.0 / 60.0;

/// Ascent penalty applied when both elevations are known:
/// `+10 min` per `100 m` of positive climb (`1 min` per `10 m`).
const double kEtaToMeClimbMetersPerMinute = 10.0;

bool _isValidCoord(double lat, double lon) {
  if (!lat.isFinite || !lon.isFinite) return false;
  if (lat.abs() > 90.0 || lon.abs() > 180.0) return false;
  if (lat == 0.0 && lon == 0.0) return false;
  return true;
}

/// Estimates how many minutes it takes someone at `(fromLat, fromLon)` to walk
/// to `(toLat, toLon)`, rounded to the nearest `5` minutes and clamped to
/// `[5, 999]`.
///
/// Returns `null` when coordinates are invalid / `(0, 0)`, when
/// [positionUpdatedAt] is `null`, or when the position is older (or further
/// ahead in clock skew) than [maxAge].
int? estimateEtaToMeMinutes({
  required double fromLat,
  required double fromLon,
  double? fromEleM,
  required double toLat,
  required double toLon,
  double? toEleM,
  required DateTime? positionUpdatedAt,
  DateTime? now,
  Duration maxAge = const Duration(minutes: 2),
}) {
  if (!_isValidCoord(fromLat, fromLon) || !_isValidCoord(toLat, toLon)) {
    return null;
  }
  if (positionUpdatedAt == null) return null;

  final referenceNow = (now ?? DateTime.now().toUtc()).toUtc();
  if (referenceNow.difference(positionUpdatedAt.toUtc()).abs() > maxAge) {
    return null;
  }

  final distanceM = SphericalGreatCircle(
    Geographic(lat: fromLat, lon: fromLon),
  ).distanceTo(Geographic(lat: toLat, lon: toLon));
  if (!distanceM.isFinite || distanceM < 0.0) return null;

  var totalMin = distanceM / kEtaToMeWalkingMetersPerMinute;
  if (fromEleM != null &&
      toEleM != null &&
      fromEleM.isFinite &&
      toEleM.isFinite) {
    final climbM = math.max(0.0, toEleM - fromEleM);
    totalMin += climbM / kEtaToMeClimbMetersPerMinute;
  }

  if (!totalMin.isFinite) return null;
  return ((totalMin / 5.0).round() * 5).clamp(5, 999);
}

/// Initial great-circle bearing in degrees normalized to `[0, 360)` from
/// `(fromLat, fromLon)` to `(toLat, toLon)`.
///
/// Returns `null` for invalid / `(0, 0)` coordinates or identical points.
double? bearingBetweenDegrees(
  double fromLat,
  double fromLon,
  double toLat,
  double toLon,
) {
  if (!_isValidCoord(fromLat, fromLon) || !_isValidCoord(toLat, toLon)) {
    return null;
  }
  if (fromLat == toLat && fromLon == toLon) return null;

  final raw = SphericalGreatCircle(
    Geographic(lat: fromLat, lon: fromLon),
  ).initialBearingTo(Geographic(lat: toLat, lon: toLon));
  if (!raw.isFinite) return null;
  return ((raw % 360.0) + 360.0) % 360.0;
}
