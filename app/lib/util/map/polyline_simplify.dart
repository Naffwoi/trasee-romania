/// Douglas–Peucker simplification in metres (Wave F E5). Used only for what
/// is sent to the native map; stored tracks are never simplified.
library;

import 'dart:math' as math;

import 'package:gpx/gpx.dart';

/// 3 m: below GPS noise on a phone, invisible at hiking zooms.
const double kBreadcrumbSimplifyToleranceM = 3.0;

/// 2 000 points: one GeoJSON update of ≈ 50 KB, well under a frame of encode.
const int kBreadcrumbMapMaxPoints = 2000;

/// Tolerance doublings before falling back to uniform decimation
/// (3 m · 2¹² ≈ 12 km — far beyond any real need).
const int _kMaxToleranceDoublings = 12;

const double _kMetresPerDegLat = 110540.0;
const double _kMetresPerDegLonAtEquator = 111320.0;

/// Drops points with a null/non-finite/out-of-range coordinate, then keeps
/// the Douglas–Peucker subset for [toleranceM], doubling the tolerance until
/// the result has at most [maxPoints] points. First and last valid points are
/// always kept. Returns the original objects, in order.
List<T> simplifyPolylineMetres<T>(
  List<T> points, {
  required double? Function(T) latOf,
  required double? Function(T) lonOf,
  double toleranceM = kBreadcrumbSimplifyToleranceM,
  int maxPoints = kBreadcrumbMapMaxPoints,
}) {
  assert(maxPoints >= 2);
  final valid = <T>[];
  final lats = <double>[];
  final lons = <double>[];
  for (final p in points) {
    final lat = latOf(p);
    final lon = lonOf(p);
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) continue;
    if (lat.abs() > 90 || lon.abs() > 180) continue;
    valid.add(p);
    lats.add(lat);
    lons.add(lon);
  }
  if (valid.length <= 2) return valid;

  // Local equirectangular projection around the first point: < 0.5 % error
  // over a day's hike, plenty for a 3 m tolerance.
  final kx = _kMetresPerDegLonAtEquator * math.cos(lats.first * math.pi / 180);
  final xs = <double>[for (final lon in lons) (lon - lons.first) * kx];
  final ys = <double>[
    for (final lat in lats) (lat - lats.first) * _kMetresPerDegLat,
  ];

  var tol = toleranceM;
  for (var i = 0; i <= _kMaxToleranceDoublings; i++) {
    final keep = _douglasPeucker(xs, ys, tol);
    if (keep.length <= maxPoints) return <T>[for (final k in keep) valid[k]];
    tol *= 2;
  }
  return _decimate(valid, maxPoints);
}

/// [simplifyPolylineMetres] for a GPX breadcrumb.
List<Wpt> simplifyBreadcrumbForMap(List<Wpt> points) =>
    simplifyPolylineMetres<Wpt>(
      points,
      latOf: (p) => p.lat,
      lonOf: (p) => p.lon,
    );

List<int> _douglasPeucker(List<double> xs, List<double> ys, double tol) {
  final n = xs.length;
  final keep = List<bool>.filled(n, false);
  keep[0] = true;
  keep[n - 1] = true;
  final tol2 = tol * tol;
  final stack = <int>[0, n - 1];
  while (stack.isNotEmpty) {
    final last = stack.removeLast();
    final first = stack.removeLast();
    var maxD2 = -1.0;
    var index = -1;
    for (var i = first + 1; i < last; i++) {
      final d2 = _segmentDistance2(
        xs[i],
        ys[i],
        xs[first],
        ys[first],
        xs[last],
        ys[last],
      );
      if (d2 > maxD2) {
        maxD2 = d2;
        index = i;
      }
    }
    if (index != -1 && maxD2 > tol2) {
      keep[index] = true;
      stack
        ..add(first)
        ..add(index)
        ..add(index)
        ..add(last);
    }
  }
  return <int>[
    for (var i = 0; i < n; i++)
      if (keep[i]) i,
  ];
}

/// Squared distance from (px, py) to segment a–b (to point a when a == b).
double _segmentDistance2(
  double px,
  double py,
  double ax,
  double ay,
  double bx,
  double by,
) {
  final dx = bx - ax;
  final dy = by - ay;
  final len2 = dx * dx + dy * dy;
  var t = len2 == 0 ? 0.0 : ((px - ax) * dx + (py - ay) * dy) / len2;
  t = t.clamp(0.0, 1.0);
  final cx = ax + t * dx - px;
  final cy = ay + t * dy - py;
  return cx * cx + cy * cy;
}

List<T> _decimate<T>(List<T> pts, int maxPoints) {
  final step = (pts.length - 1) / (maxPoints - 1);
  return <T>[for (var i = 0; i < maxPoints; i++) pts[(i * step).round()]];
}
