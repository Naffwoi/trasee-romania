import 'dart:math';

import 'package:flutter/material.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/util/gpx/conversion.dart';
import 'package:hiiko/util/gpx/gpx.dart';

/// Interpolated sample emitted during interactive scrubbing along
/// `ElevationProfile` (`I2-4`).
@immutable
class ElevationScrubSample {
  const ElevationScrubSample({
    required this.distanceM,
    required this.elevationM,
    required this.lat,
    required this.lon,
    required this.gradePct,
    required this.duration,
  });

  final double distanceM;
  final double elevationM;
  final double lat;
  final double lon;
  final double gradePct;
  final Duration duration;
}

class TrackPoint {
  final double distanceM;
  double elevationM;
  Duration duration;
  double gradient;
  Color color;
  Geographic lonlat;

  TrackPoint({
    required this.distanceM,
    required this.elevationM,
    required this.lonlat,
    this.duration = Duration.zero,
    this.gradient = 0,
    this.color = Colors.white,
  });
}

void _smoothElevations(List<TrackPoint> points, {required int windowSize}) {
  if (windowSize < 1) windowSize = 1;
  if (windowSize == 1 || points.length < 2) return;

  final half = windowSize ~/ 2;
  final smoothed = List<double>.filled(points.length, 0);

  for (int i = 0; i < points.length; i++) {
    final start = max(0, i - half);
    final end = min(points.length, i + half + 1); // exclusive

    double weightedSum = 0;
    double weightTotal = 0;

    for (int j = start; j < end; j++) {
      final weight = (j - start + 1).toDouble();
      weightedSum += points[j].elevationM * weight;
      weightTotal += weight;
    }

    smoothed[i] = weightedSum / weightTotal;
  }

  for (int i = 0; i < points.length; i++) {
    points[i].elevationM = smoothed[i];
  }
}

Color elevationGradientColor(double gradientPct) {
  final g = gradientPct.clamp(-20.0, 20.0);

  // ── Descents (negative) ───────────────────────────────────────────────────
  if (g <= -10) return const Color(0xFF1565C0); // deep blue
  if (g <= -6) return const Color(0xFF2196F3); // blue
  if (g <= -3) return const Color(0xFF4DD0E1); // cyan
  if (g < 0) return const Color(0xFF90CAF9); // light blue

  // ── Flat ──────────────────────────────────────────────────────────────────
  if (g < 3) return const Color(0xFF9575CD); // soft purple

  // ── Ascents (positive) ────────────────────────────────────────────────────
  if (g < 6) return const Color(0xFFCDDC39); // yellow-green
  if (g < 9) return const Color(0xFFFFA726); // amber
  if (g < 13) return const Color(0xFFEF6C00); // deep orange
  return const Color(0xFFD32F2F); // crimson red
}

double niceChartInterval(double range, int targetCount) {
  if (range <= 0) return 1.0; // guard against flat/zero-range data
  final raw = range / targetCount;
  final magnitude = pow(10, (log(raw) / ln10).floor()).toDouble();
  final residual = raw / magnitude;
  if (residual <= 1) return magnitude;
  if (residual <= 2) return 2 * magnitude;
  if (residual <= 5) return 5 * magnitude;
  return 10 * magnitude;
}

/// Douglas-Peucker-style thinning for the chart. Pure helper so
/// [buildElevationTrackPoints] can be tested outside a widget.
List<TrackPoint> _simplifyTrackPoints(
  List<TrackPoint> points,
  int targetCount,
) {
  if (points.length <= targetCount) return points;

  final numBuckets = targetCount ~/ 2;
  final bucketSize = points.length / numBuckets;
  final result = <TrackPoint>[];

  result.add(points.first);

  for (int i = 0; i < numBuckets; i++) {
    final start = max(1, (i * bucketSize).floor());
    final end = min(points.length - 1, ((i + 1) * bucketSize).floor());
    if (start >= end) continue;

    int minIdx = start;
    int maxIdx = start;
    double minEle = points[start].elevationM;
    double maxEle = points[start].elevationM;

    for (int j = start + 1; j < end; j++) {
      final ele = points[j].elevationM;
      if (ele < minEle) {
        minEle = ele;
        minIdx = j;
      }
      if (ele > maxEle) {
        maxEle = ele;
        maxIdx = j;
      }
    }

    if (minIdx == maxIdx) {
      result.add(points[minIdx]);
    } else if (minIdx < maxIdx) {
      result.add(points[minIdx]);
      result.add(points[maxIdx]);
    } else {
      result.add(points[maxIdx]);
      result.add(points[minIdx]);
    }
  }

  if (result.last != points.last) {
    result.add(points.last);
  }

  final uniqueResult = <TrackPoint>[];
  for (final pt in result) {
    if (uniqueResult.isEmpty || uniqueResult.last != pt) {
      uniqueResult.add(pt);
    }
  }

  return uniqueResult;
}

/// Every plottable sample of [gpx], unsmoothed and unsimplified.
///
/// `distanceM` is the elevation chart's x-axis coordinate; `lonlat` the
/// sample position — together they are the polyline `TrackPositionMatcher`
/// matches live fixes against, so the marker lands on the chart's own axis.
/// Keep this the single source of that axis: the chart's own points (see
/// [buildElevationTrackPoints]) are a subset of these with identical
/// `distanceM`.
List<TrackPoint> buildRawTrackPoints(Gpx gpx) {
  if (gpx.allWaypoints.isEmpty) return [];

  final result = <TrackPoint>[];
  Duration cumDuration = Duration.zero;

  // RAW per-sample cumulative distance — deliberately NOT the smoothed total.
  double cumDist = 0;
  Wpt? prevPoint;

  for (final track in gpx.trks) {
    for (final segment in track.trksegs) {
      for (final wpt in segment.trkpts) {
        if (wpt.lat == null || wpt.lon == null) continue;
        final elevation = parseGpxElevation(wpt.ele);
        if (elevation == null) continue;

        if (prevPoint != null) {
          final hop = haversineMeters(prevPoint, wpt);
          if (hop.isFinite) cumDist += hop;

          final prevTime = prevPoint.time;
          final currTime = wpt.time;
          if (prevTime != null && currTime != null) {
            final delta = currTime.difference(prevTime);
            if (delta > Duration.zero) cumDuration += delta;
          }
        }
        prevPoint = wpt;

        result.add(
          TrackPoint(
            distanceM: cumDist,
            elevationM: elevation,
            lonlat: Geographic(lat: wpt.lat!, lon: wpt.lon!),
            duration: cumDuration,
            gradient: 0,
            color: Colors.white,
          ),
        );
      }
    }
  }

  return result;
}

/// Builds the elevation chart's track points from [gpx]: the same raw walk
/// as [buildRawTrackPoints], smoothed, coloured by gradient, and thinned to
/// 250 points for the chart.
List<TrackPoint> buildElevationTrackPoints(Gpx gpx, int windowSize) {
  final result = buildRawTrackPoints(gpx);
  if (result.isEmpty) return [];

  _smoothElevations(result, windowSize: windowSize);

  for (int i = 0; i < result.length; i++) {
    if (i == 0) {
      result[i].gradient = 0;
    } else {
      final dElev = result[i].elevationM - result[i - 1].elevationM;
      final dDist = result[i].distanceM - result[i - 1].distanceM;
      result[i].gradient = dDist > 0 ? (dElev / dDist) * 100 : 0;
    }
    result[i].color = elevationGradientColor(result[i].gradient);
  }
  result[0].color = result.length > 1
      ? result[1].color
      : elevationGradientColor(0);

  return _simplifyTrackPoints(result, 250);
}

/// Linear-interpolated elevation at [distanceM] along [points] (chart x-axis
/// units — see [buildElevationTrackPoints]). Clamps to the first/last
/// point's elevation outside the track's range. Requires `points.length >=
/// 2` and strictly ascending `distanceM` (guaranteed by the builders above).
double elevationAtDistance(List<TrackPoint> points, double distanceM) {
  assert(points.length >= 2, 'elevationAtDistance needs at least 2 points');

  if (distanceM <= points.first.distanceM) return points.first.elevationM;
  if (distanceM >= points.last.distanceM) return points.last.elevationM;

  var lo = 0;
  var hi = points.length - 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) >> 1;
    if (points[mid].distanceM <= distanceM) {
      lo = mid;
    } else {
      hi = mid;
    }
  }

  final a = points[lo];
  final b = points[hi];
  final span = b.distanceM - a.distanceM;
  if (span <= 0) return a.elevationM;
  final t = (distanceM - a.distanceM) / span;
  return a.elevationM + (b.elevationM - a.elevationM) * t;
}

int _lowerBoundByDistance(List<TrackPoint> points, double distanceM) {
  var lo = 0;
  var hi = points.length - 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) >> 1;
    if (points[mid].distanceM <= distanceM) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return lo;
}

/// Linearly interpolates coordinates, elevation, gradient, and elapsed duration
/// at [distanceM] along [rawPoints] and [chartPoints].
ElevationScrubSample sampleElevationAtDistance({
  required List<TrackPoint> rawPoints,
  required List<TrackPoint> chartPoints,
  required double distanceM,
}) {
  assert(rawPoints.length >= 2 && chartPoints.length >= 2);
  final minDist = chartPoints.first.distanceM;
  final maxDist = chartPoints.last.distanceM;
  final d = distanceM.clamp(minDist, maxDist);

  final double lat;
  final double lon;
  final Duration dur;
  if (d <= rawPoints.first.distanceM) {
    lat = rawPoints.first.lonlat.lat;
    lon = rawPoints.first.lonlat.lon;
    dur = rawPoints.first.duration;
  } else if (d >= rawPoints.last.distanceM) {
    lat = rawPoints.last.lonlat.lat;
    lon = rawPoints.last.lonlat.lon;
    dur = rawPoints.last.duration;
  } else {
    final lo = _lowerBoundByDistance(rawPoints, d);
    final a = rawPoints[lo];
    final b = rawPoints[lo + 1];
    final span = b.distanceM - a.distanceM;
    final t = span > 0 ? (d - a.distanceM) / span : 0.0;
    lat = a.lonlat.lat + (b.lonlat.lat - a.lonlat.lat) * t;
    lon = a.lonlat.lon + (b.lonlat.lon - a.lonlat.lon) * t;
    final dtMs = (b.duration - a.duration).inMilliseconds;
    dur = a.duration + Duration(milliseconds: (dtMs * t).round());
  }

  final double ele;
  final double grade;
  if (d <= chartPoints.first.distanceM) {
    ele = chartPoints.first.elevationM;
    grade = chartPoints.length > 1 ? chartPoints[1].gradient : 0.0;
  } else if (d >= chartPoints.last.distanceM) {
    ele = chartPoints.last.elevationM;
    grade = chartPoints.last.gradient;
  } else {
    final lo = _lowerBoundByDistance(chartPoints, d);
    final a = chartPoints[lo];
    final b = chartPoints[lo + 1];
    final span = b.distanceM - a.distanceM;
    final t = span > 0 ? (d - a.distanceM) / span : 0.0;
    ele = a.elevationM + (b.elevationM - a.elevationM) * t;
    grade = span > 0
        ? ((b.elevationM - a.elevationM) / span) * 100.0
        : b.gradient;
  }

  return ElevationScrubSample(
    distanceM: d,
    elevationM: ele,
    lat: lat,
    lon: lon,
    gradePct: grade,
    duration: dur,
  );
}

/// Projects a map tap `(lat, lon)` onto the nearest segment of [rawPoints]
/// within [maxCorridorM], returning its along-track distance and snapped
/// coordinate (or `null` when farther than [maxCorridorM]).
({double distanceM, double lat, double lon})? nearestPointAlongTrack(
  List<TrackPoint> rawPoints, {
  required double lat,
  required double lon,
  double maxCorridorM = 400.0,
}) {
  if (rawPoints.length < 2) return null;

  const metersPerDegLat = 111320.0;
  final cosLat = cos(lat * pi / 180.0);
  final metersPerDegLon = metersPerDegLat * cosLat;

  var bestDistSq = double.infinity;
  double bestAlongM = 0;
  double bestLat = rawPoints.first.lonlat.lat;
  double bestLon = rawPoints.first.lonlat.lon;

  for (var i = 0; i < rawPoints.length - 1; i++) {
    final a = rawPoints[i];
    final b = rawPoints[i + 1];

    final ax = (a.lonlat.lon - lon) * metersPerDegLon;
    final ay = (a.lonlat.lat - lat) * metersPerDegLat;
    final bx = (b.lonlat.lon - lon) * metersPerDegLon;
    final by = (b.lonlat.lat - lat) * metersPerDegLat;

    final dx = bx - ax;
    final dy = by - ay;
    final segLenSq = dx * dx + dy * dy;
    final t = segLenSq > 1e-9
        ? ((-ax * dx - ay * dy) / segLenSq).clamp(0.0, 1.0)
        : 0.0;

    final px = ax + dx * t;
    final py = ay + dy * t;
    final distSq = px * px + py * py;
    if (distSq < bestDistSq) {
      bestDistSq = distSq;
      bestAlongM = a.distanceM + (b.distanceM - a.distanceM) * t;
      bestLat = a.lonlat.lat + (b.lonlat.lat - a.lonlat.lat) * t;
      bestLon = a.lonlat.lon + (b.lonlat.lon - a.lonlat.lon) * t;
    }
  }

  if (bestDistSq > maxCorridorM * maxCorridorM) return null;
  return (distanceM: bestAlongM, lat: bestLat, lon: bestLon);
}
