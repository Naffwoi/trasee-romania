import 'dart:math' as math;
import 'dart:typed_data';

import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/util/geo/geo_math.dart';
import 'package:hiiko/util/geo/polyline.dart';

/// Default privacy buffer (in metres) trimmed from both the start and finish
/// of a public summit polyline when the hiker turns off "Arată și startul".
const double kDefaultPrivacyTrimMeters = 200.0;

/// Maximum vertex count allowed in an encoded public summit polyline.
const int kMaxPublicPolylinePoints = 500;

const double _degToRad = math.pi / 180.0;
const double _radToDeg = 180.0 / math.pi;
const double _kLengthEpsilonMeters = 1e-3;

/// Drops the first [trimMeters] and last [trimMeters] from [points] measured
/// along cumulative Haversine distance, interpolating the two cut points along
/// the spherical great-circle arc.
///
/// Returns `const <Geographic>[]` when fewer than 2 finite points are provided
/// or when total track length is `<= 2 * trimMeters`.
List<Geographic> trimPolylineEnds(
  List<Geographic> points, {
  double trimMeters = kDefaultPrivacyTrimMeters,
}) {
  final valid = _finitePoints(points);
  if (valid.length < 2) return const <Geographic>[];
  if (!trimMeters.isFinite || trimMeters <= 0.0) {
    return List<Geographic>.unmodifiable(valid);
  }

  final cumDist = Float64List(valid.length);
  for (var i = 1; i < valid.length; i++) {
    final prev = valid[i - 1];
    final cur = valid[i];
    cumDist[i] =
        cumDist[i - 1] + haversineMeters(prev.lat, prev.lon, cur.lat, cur.lon);
  }

  final total = cumDist[valid.length - 1];
  if (!total.isFinite || total <= 2.0 * trimMeters + _kLengthEpsilonMeters) {
    return const <Geographic>[];
  }

  final startDist = trimMeters;
  final endDist = total - trimMeters;
  if (endDist - startDist <= _kLengthEpsilonMeters) {
    return const <Geographic>[];
  }

  final startPoint = _interpolatePointAtDistance(valid, cumDist, startDist);
  final endPoint = _interpolatePointAtDistance(valid, cumDist, endDist);

  final trimmed = <Geographic>[startPoint];
  for (var i = 1; i < valid.length - 1; i++) {
    final d = cumDist[i];
    if (d > startDist + _kLengthEpsilonMeters &&
        d < endDist - _kLengthEpsilonMeters) {
      trimmed.add(valid[i]);
    }
  }
  trimmed.add(endPoint);

  return List<Geographic>.unmodifiable(trimmed);
}

/// Simplifies [points] using iterative Ramer-Douglas-Peucker so that
/// `result.length <= maxPoints` while always preserving the first and last
/// points (for `points.length >= 2` and `maxPoints >= 2`).
List<Geographic> simplifyPolylineMaxPoints(
  List<Geographic> points, {
  int maxPoints = kMaxPublicPolylinePoints,
}) {
  final valid = _finitePoints(points);
  if (maxPoints <= 0 || valid.isEmpty) return const <Geographic>[];
  if (maxPoints == 1) {
    return List<Geographic>.unmodifiable(<Geographic>[valid.first]);
  }
  if (valid.length <= maxPoints) {
    return List<Geographic>.unmodifiable(valid);
  }

  var hi = 1.0;
  var best = _rdpSimplify(valid, hi);
  while (best.length > maxPoints && hi < 1e8) {
    hi *= 2.0;
    best = _rdpSimplify(valid, hi);
  }

  var lo = 0.0;
  for (var iter = 0; iter < 18; iter++) {
    final mid = (lo + hi) * 0.5;
    final candidate = _rdpSimplify(valid, mid);
    if (candidate.length <= maxPoints) {
      best = candidate;
      hi = mid;
    } else {
      lo = mid;
    }
  }

  if (best.length > maxPoints) {
    best = _strideDownsample(best, maxPoints);
  }

  return List<Geographic>.unmodifiable(best);
}

/// Encodes a public summit polyline for [points].
///
/// - When [showStart] is `true`, keeps the full start and finish.
/// - When [showStart] is `false`, trims [trimMeters] (default 200 m) from both
///   ends before simplification.
/// - Simplifies to at most [maxPoints] (default 500) points and returns a
///   Google Encoded Polyline (precision 5), or `null` if fewer than 2 points
///   remain.
String? encodePublicSummitPolyline(
  List<Geographic> points, {
  required bool showStart,
  double trimMeters = kDefaultPrivacyTrimMeters,
  int maxPoints = kMaxPublicPolylinePoints,
}) {
  final valid = _finitePoints(points);
  if (valid.length < 2) return null;

  final working = showStart
      ? valid
      : trimPolylineEnds(valid, trimMeters: trimMeters);
  if (working.length < 2) return null;

  final simplified = simplifyPolylineMaxPoints(working, maxPoints: maxPoints);
  if (simplified.length < 2) return null;

  final encoded = PolylineUtil.encode(simplified);
  return encoded.isEmpty ? null : encoded;
}

List<Geographic> _finitePoints(List<Geographic> points) {
  return <Geographic>[
    for (final p in points)
      if (p.lat.isFinite && p.lon.isFinite) p,
  ];
}

Geographic _interpolatePointAtDistance(
  List<Geographic> points,
  Float64List cumDist,
  double targetDist,
) {
  if (targetDist <= 0.0) return points.first;
  final total = cumDist[points.length - 1];
  if (targetDist >= total) return points.last;

  var lo = 0;
  var hi = points.length - 1;
  while (lo + 1 < hi) {
    final mid = (lo + hi) >> 1;
    if (cumDist[mid] <= targetDist) {
      lo = mid;
    } else {
      hi = mid;
    }
  }

  while (lo < points.length - 2 && cumDist[lo + 1] <= cumDist[lo]) {
    lo++;
  }
  final segLen = cumDist[lo + 1] - cumDist[lo];
  if (segLen <= 0.0) return points[lo];

  final fraction = ((targetDist - cumDist[lo]) / segLen).clamp(0.0, 1.0);
  return _slerpGreatCircle(points[lo], points[lo + 1], fraction);
}

/// Spherical great-circle interpolation (SLERP on the unit sphere) between [a]
/// and [b] at [fraction] in `[0.0, 1.0]`.
Geographic _slerpGreatCircle(Geographic a, Geographic b, double fraction) {
  if (fraction <= 0.0) return a;
  if (fraction >= 1.0) return b;

  final phi1 = a.lat * _degToRad;
  final lam1 = a.lon * _degToRad;
  final phi2 = b.lat * _degToRad;
  final lam2 = b.lon * _degToRad;

  final delta = haversineMeters(a.lat, a.lon, b.lat, b.lon) / kEarthRadiusM;
  if (delta < 1e-12) {
    return Geographic(
      lat: a.lat + (b.lat - a.lat) * fraction,
      lon: a.lon + (b.lon - a.lon) * fraction,
    );
  }

  final sinDelta = math.sin(delta);
  final weightA = math.sin((1.0 - fraction) * delta) / sinDelta;
  final weightB = math.sin(fraction * delta) / sinDelta;

  final cosPhi1 = math.cos(phi1);
  final cosPhi2 = math.cos(phi2);

  final x =
      weightA * cosPhi1 * math.cos(lam1) + weightB * cosPhi2 * math.cos(lam2);
  final y =
      weightA * cosPhi1 * math.sin(lam1) + weightB * cosPhi2 * math.sin(lam2);
  final z = weightA * math.sin(phi1) + weightB * math.sin(phi2);

  final lat = math.atan2(z, math.sqrt(x * x + y * y)) * _radToDeg;
  final lon = math.atan2(y, x) * _radToDeg;
  return Geographic(lat: lat, lon: lon);
}

List<Geographic> _rdpSimplify(List<Geographic> points, double epsilonMeters) {
  final n = points.length;
  if (n <= 2) return points;

  final keep = Uint8List(n);
  keep[0] = 1;
  keep[n - 1] = 1;

  final stack = <(int, int)>[(0, n - 1)];
  while (stack.isNotEmpty) {
    final (start, end) = stack.removeLast();
    if (end - start <= 1) continue;

    final a = points[start];
    final b = points[end];
    var maxDist = -1.0;
    var splitIdx = -1;

    for (var i = start + 1; i < end; i++) {
      final p = points[i];
      final dist = projectPointOnSegment(
        p.lat,
        p.lon,
        a.lat,
        a.lon,
        b.lat,
        b.lon,
      ).crossTrackMeters;
      if (dist > maxDist) {
        maxDist = dist;
        splitIdx = i;
      }
    }

    if (splitIdx != -1 && maxDist > epsilonMeters) {
      keep[splitIdx] = 1;
      stack.add((start, splitIdx));
      stack.add((splitIdx, end));
    }
  }

  final out = <Geographic>[];
  for (var i = 0; i < n; i++) {
    if (keep[i] == 1) out.add(points[i]);
  }
  return out;
}

List<Geographic> _strideDownsample(List<Geographic> points, int maxPoints) {
  if (points.length <= maxPoints) return points;
  if (maxPoints <= 2) return <Geographic>[points.first, points.last];

  final out = <Geographic>[points.first];
  final interiorSlots = maxPoints - 2;
  final span = points.length - 1;
  for (var k = 1; k <= interiorSlots; k++) {
    final idx = ((k * span) / (maxPoints - 1)).round().clamp(
      1,
      points.length - 2,
    );
    out.add(points[idx]);
  }
  out.add(points.last);
  return out;
}
