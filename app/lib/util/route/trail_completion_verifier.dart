import 'dart:math' as math;

import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;

/// Result of verifying a recorded GPS track against an official trail (`CI-10`).
class TrailCompletionVerification {
  const TrailCompletionVerification({
    required this.verified,
    required this.coverageRatio,
    required this.corridorMeters,
    required this.coveredMeters,
    required this.totalTrailMeters,
  });

  final bool verified;
  final double coverageRatio;
  final double corridorMeters;
  final double coveredMeters;
  final double totalTrailMeters;
}

class _TrailSegmentSample {
  const _TrailSegmentSample({
    required this.midLat,
    required this.midLon,
    required this.lengthM,
  });

  final double midLat;
  final double midLon;
  final double lengthM;
}

/// Offline trail-completion verifier (`CI-10`, `DI-7`):
/// resamples [trailPoints] into uniform segments (`<= 25 m`), indexes
/// [recordedPoints] in a `~100 m` spatial grid for `O(N)` lookup, and counts
/// distinct covered trail-segment meters within [corridorM] (`<= 35.0 m`).
///
/// Repeated laps or zig-zags over the same trail segment can mark that segment
/// covered at most once, preventing artificial inflation of [coverageRatio].
class TrailCompletionVerifier {
  const TrailCompletionVerifier._();

  static const double defaultCorridorM = 35.0;
  static const double defaultMinCoverageRatio = 0.75;
  static const double defaultMaxSegmentM = 25.0;

  static TrailCompletionVerification verify({
    required List<({double lat, double lon})> trailPoints,
    required List<({double lat, double lon})> recordedPoints,
    double corridorM = defaultCorridorM,
    double minCoverageRatio = defaultMinCoverageRatio,
  }) {
    final validTrail = _filterValid(trailPoints);
    if (validTrail.length < 2) {
      return TrailCompletionVerification(
        verified: false,
        coverageRatio: 0.0,
        corridorMeters: corridorM,
        coveredMeters: 0.0,
        totalTrailMeters: 0.0,
      );
    }

    final samples = <_TrailSegmentSample>[];
    var totalMeters = 0.0;
    for (var i = 0; i < validTrail.length - 1; i++) {
      final a = validTrail[i];
      final b = validTrail[i + 1];
      final edgeLen = _distanceMeters(a.lat, a.lon, b.lat, b.lon);
      if (!edgeLen.isFinite || edgeLen <= 0.0) continue;

      totalMeters += edgeLen;
      final steps = math.max(1, (edgeLen / defaultMaxSegmentM).ceil());
      final segLen = edgeLen / steps;
      for (var k = 0; k < steps; k++) {
        final t = (k + 0.5) / steps;
        samples.add(
          _TrailSegmentSample(
            midLat: a.lat + t * (b.lat - a.lat),
            midLon: a.lon + t * (b.lon - a.lon),
            lengthM: segLen,
          ),
        );
      }
    }

    if (totalMeters <= 0.0 || samples.isEmpty || corridorM <= 0.0) {
      return TrailCompletionVerification(
        verified: false,
        coverageRatio: 0.0,
        corridorMeters: corridorM,
        coveredMeters: 0.0,
        totalTrailMeters: totalMeters,
      );
    }

    final validRecorded = _filterValid(recordedPoints);
    if (validRecorded.isEmpty) {
      return TrailCompletionVerification(
        verified: false,
        coverageRatio: 0.0,
        corridorMeters: corridorM,
        coveredMeters: 0.0,
        totalTrailMeters: totalMeters,
      );
    }

    // Build spatial grid (~100 m cells) over recorded points.
    final cellSizeM = math.max(100.0, corridorM);
    const metersPerDegLat = 111320.0;
    final meanLat =
        samples.fold<double>(0.0, (acc, s) => acc + s.midLat) / samples.length;
    final cosLat = math.max(0.1, math.cos(meanLat * math.pi / 180.0));
    final cellLatDeg = cellSizeM / metersPerDegLat;
    final cellLonDeg = cellSizeM / (metersPerDegLat * cosLat);

    final grid = <(int, int), List<({double lat, double lon})>>{};
    for (final pt in validRecorded) {
      final cx = (pt.lat / cellLatDeg).floor();
      final cy = (pt.lon / cellLonDeg).floor();
      (grid[(cx, cy)] ??= <({double lat, double lon})>[]).add(pt);
    }

    final cellReach = math.max(1, (corridorM / cellSizeM).ceil());
    var coveredMeters = 0.0;

    for (final seg in samples) {
      final cx = (seg.midLat / cellLatDeg).floor();
      final cy = (seg.midLon / cellLonDeg).floor();
      var segCovered = false;

      for (var dx = -cellReach; dx <= cellReach && !segCovered; dx++) {
        for (var dy = -cellReach; dy <= cellReach && !segCovered; dy++) {
          final bucket = grid[(cx + dx, cy + dy)];
          if (bucket == null) continue;
          for (final pt in bucket) {
            if (_distanceMeters(seg.midLat, seg.midLon, pt.lat, pt.lon) <=
                corridorM) {
              segCovered = true;
              break;
            }
          }
        }
      }

      if (segCovered) {
        coveredMeters += seg.lengthM;
      }
    }

    final ratio = (coveredMeters / totalMeters).clamp(0.0, 1.0);
    return TrailCompletionVerification(
      verified: ratio >= minCoverageRatio,
      coverageRatio: ratio,
      corridorMeters: corridorM,
      coveredMeters: coveredMeters,
      totalTrailMeters: totalMeters,
    );
  }

  static List<({double lat, double lon})> _filterValid(
    List<({double lat, double lon})> points,
  ) {
    final out = <({double lat, double lon})>[];
    for (final p in points) {
      if (p.lat.isFinite &&
          p.lon.isFinite &&
          p.lat.abs() <= 90.0 &&
          p.lon.abs() <= 180.0) {
        out.add(p);
      }
    }
    return out;
  }

  static double _distanceMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    return SphericalGreatCircle(
      Geographic(lat: lat1, lon: lon1),
    ).distanceTo(Geographic(lat: lat2, lon: lon2));
  }
}
