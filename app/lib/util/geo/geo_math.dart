import 'dart:math' as math;

/// Mean spherical Earth radius in metres used across Dart, TypeScript, Go, and
/// Python geo helpers (`fixtures/geo/distance_vectors.json`).
const double kEarthRadiusM = 6371000.0;

/// Approximate equatorial metres per degree of latitude used by local
/// equirectangular segment projections.
const double kMetersPerDegree = 111320.0;

const double _degToRad = math.pi / 180.0;
const double _radToDeg = 180.0 / math.pi;

const List<String> _cardinalsRo = ['N', 'NE', 'E', 'SE', 'S', 'SV', 'V', 'NV'];
const List<String> _cardinalsEn = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];

/// Great-circle Haversine distance in metres between `(lat1, lon1)` and
/// `(lat2, lon2)` on a sphere of radius [earthRadiusM] (default `6371000.0`).
///
/// Pure Dart (no `package:maplibre` dependency) so navigation filters,
/// emergency resolvers, replay harnesses, and unit tests can share one formula.
double haversineMeters(
  double lat1,
  double lon1,
  double lat2,
  double lon2, {
  double earthRadiusM = kEarthRadiusM,
}) {
  final p1 = lat1 * _degToRad;
  final p2 = lat2 * _degToRad;
  final dLat = (lat2 - lat1) * _degToRad;
  final dLon = (lon2 - lon1) * _degToRad;
  final sinHalfLat = math.sin(dLat / 2.0);
  final sinHalfLon = math.sin(dLon / 2.0);
  final a = (sinHalfLat * sinHalfLat +
          math.cos(p1) * math.cos(p2) * sinHalfLon * sinHalfLon)
      .clamp(0.0, 1.0);
  return 2.0 * earthRadiusM * math.atan2(math.sqrt(a), math.sqrt(1.0 - a));
}

/// Initial spherical bearing in `[0, 360)` degrees clockwise from true North
/// from `(lat1, lon1)` to `(lat2, lon2)`.
double bearingDeg(double lat1, double lon1, double lat2, double lon2) {
  final p1 = lat1 * _degToRad;
  final p2 = lat2 * _degToRad;
  final dLon = (lon2 - lon1) * _degToRad;
  final y = math.sin(dLon) * math.cos(p2);
  final x =
      math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dLon);
  final deg = ((math.atan2(y, x) * _radToDeg) + 360.0) % 360.0;
  return deg == 0.0 ? 0.0 : deg;
}

/// 8-wind compass direction index in `[0, 7]` (`N, NE, E, SE, S, SW/SV, W/V, NW/NV`).
int cardinal8Index(double deg) {
  if (!deg.isFinite) return 0;
  final normalized = ((deg % 360.0) + 360.0) % 360.0;
  return (normalized / 45.0).round() % 8;
}

/// Localized 8-wind compass label (`ro` uses `SV`, `V`, `NV`; `en` uses `SW`, `W`, `NW`).
String cardinal8(double deg, {bool isRo = true}) {
  final idx = cardinal8Index(deg);
  return isRo ? _cardinalsRo[idx] : _cardinalsEn[idx];
}

/// Local east/north tangent frame (equirectangular) around `(lat0, lon0)`.
/// Error < 0.1 % within 20 km of the origin, plenty for a hike.
class LocalFrame {
  LocalFrame(this.lat0, this.lon0, {double earthRadiusM = kEarthRadiusM})
    : _mPerDegLat = earthRadiusM * _degToRad,
      _mPerDegLon = earthRadiusM * _degToRad * math.cos(lat0 * _degToRad);

  final double lat0;
  final double lon0;
  final double _mPerDegLat;
  final double _mPerDegLon;

  double east(double lon) => (lon - lon0) * _mPerDegLon;
  double north(double lat) => (lat - lat0) * _mPerDegLat;
  double lat(double north) => lat0 + north / _mPerDegLat;
  double lon(double east) => lon0 + east / _mPerDegLon;
}

/// Result of projecting a point onto a line segment `A -> B` in a local
/// equirectangular tangent plane.
typedef SegmentProjection = ({
  double lat,
  double lon,
  double t,
  double tUnclamped,
  double crossTrackMeters,
  double perpendicularMeters,
});

/// Projects `(pLat, pLon)` onto segment `(aLat, aLon) -> (bLat, bLon)` in a
/// local equirectangular tangent plane using [kMetersPerDegree].
///
/// - `t` is clamped to `[0.0, 1.0]`; `tUnclamped` is the raw projection scalar.
/// - `(lat, lon)` is the closest point on the clamped segment.
/// - `crossTrackMeters` is the planar Euclidean distance from `(pLat, pLon)` to
///   the clamped point `(lat, lon)`.
/// - `perpendicularMeters` is the perpendicular distance to the infinite line
///   through `A -> B` (or `crossTrackMeters` if the segment is degenerate).
SegmentProjection projectPointOnSegment(
  double pLat,
  double pLon,
  double aLat,
  double aLon,
  double bLat,
  double bLon, {
  double minCosLat = 1e-6,
}) {
  final midLatRad = ((aLat + bLat) * 0.5) * _degToRad;
  final cosMidLat = math.max(minCosLat, math.cos(midLatRad));
  final mPerDegLon = kMetersPerDegree * cosMidLat;

  final abX = (bLon - aLon) * mPerDegLon;
  final abY = (bLat - aLat) * kMetersPerDegree;
  final apX = (pLon - aLon) * mPerDegLon;
  final apY = (pLat - aLat) * kMetersPerDegree;

  final segLenSq = abX * abX + abY * abY;
  final double tUnclamped;
  final double t;
  if (segLenSq <= 0.0) {
    tUnclamped = 0.0;
    t = 0.0;
  } else {
    tUnclamped = (apX * abX + apY * abY) / segLenSq;
    t = tUnclamped.clamp(0.0, 1.0);
  }

  final footX = apX - t * abX;
  final footY = apY - t * abY;
  final crossTrackMeters = math.sqrt(footX * footX + footY * footY);
  final perpendicularMeters = segLenSq > 0.0
      ? (apX * abY - apY * abX).abs() / math.sqrt(segLenSq)
      : crossTrackMeters;

  return (
    lat: aLat + t * (bLat - aLat),
    lon: aLon + t * (bLon - aLon),
    t: t,
    tUnclamped: tUnclamped,
    crossTrackMeters: crossTrackMeters,
    perpendicularMeters: perpendicularMeters,
  );
}
