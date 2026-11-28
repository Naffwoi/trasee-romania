import 'dart:math' as math;

import 'package:hiiko/models/trail.dart';
import 'package:hiiko/util/route/trail_completion_verifier.dart';

/// A candidate trail paired with its track coordinates for [TrailAutoMatcher].
class TrailMatchCandidate {
  const TrailMatchCandidate({
    required this.trail,
    required this.trailPoints,
    this.minLat,
    this.maxLat,
    this.minLon,
    this.maxLon,
  });

  final Trail trail;
  final List<({double lat, double lon})> trailPoints;
  final double? minLat;
  final double? maxLat;
  final double? minLon;
  final double? maxLon;
}

/// Best matching trail returned by [TrailAutoMatcher.findBestMatch].
class TrailAutoMatchResult {
  const TrailAutoMatchResult({
    required this.trail,
    required this.verification,
  });

  final Trail trail;
  final TrailCompletionVerification verification;
}

/// Matches an unassociated recorded hike against local/catalog trails using a
/// `+50 m` bounding-box prefilter followed by [TrailCompletionVerifier.verify].
class TrailAutoMatcher {
  const TrailAutoMatcher._();

  static const double defaultBboxBufferM = 50.0;

  static TrailAutoMatchResult? findBestMatch({
    required List<({double lat, double lon})> recordedPoints,
    required List<TrailMatchCandidate> candidates,
    double bboxBufferM = defaultBboxBufferM,
    double corridorM = TrailCompletionVerifier.defaultCorridorM,
    double minCoverageRatio = TrailCompletionVerifier.defaultMinCoverageRatio,
  }) {
    if (recordedPoints.length < 2 || candidates.isEmpty) return null;

    final recBbox = _bboxOfPoints(recordedPoints);
    if (recBbox == null) return null;

    const metersPerDegLat = 111320.0;
    final midLat = (recBbox.minLat + recBbox.maxLat) / 2.0;
    final cosLat = math.max(0.1, math.cos(midLat * math.pi / 180.0));
    final bufLat = bboxBufferM / metersPerDegLat;
    final bufLon = bboxBufferM / (metersPerDegLat * cosLat);

    final recMinLat = recBbox.minLat - bufLat;
    final recMaxLat = recBbox.maxLat + bufLat;
    final recMinLon = recBbox.minLon - bufLon;
    final recMaxLon = recBbox.maxLon + bufLon;

    TrailAutoMatchResult? best;

    for (final candidate in candidates) {
      if (candidate.trailPoints.length < 2) continue;

      final candBbox = _candidateBbox(candidate);
      if (candBbox == null) continue;

      final overlaps =
          candBbox.maxLat >= recMinLat &&
          candBbox.minLat <= recMaxLat &&
          candBbox.maxLon >= recMinLon &&
          candBbox.minLon <= recMaxLon;
      if (!overlaps) continue;

      final verification = TrailCompletionVerifier.verify(
        trailPoints: candidate.trailPoints,
        recordedPoints: recordedPoints,
        corridorM: corridorM,
        minCoverageRatio: minCoverageRatio,
      );

      if (!verification.verified) continue;
      if (best == null ||
          verification.coverageRatio > best.verification.coverageRatio) {
        best = TrailAutoMatchResult(
          trail: candidate.trail,
          verification: verification,
        );
      }
    }

    return best;
  }

  static ({double minLat, double maxLat, double minLon, double maxLon})?
  _candidateBbox(TrailMatchCandidate candidate) {
    final cMinLat = candidate.minLat ?? candidate.trail.minLat;
    final cMaxLat = candidate.maxLat ?? candidate.trail.maxLat;
    final cMinLon = candidate.minLon ?? candidate.trail.minLon;
    final cMaxLon = candidate.maxLon ?? candidate.trail.maxLon;

    final hasExplicit =
        (cMinLat != 0.0 || cMaxLat != 0.0 || cMinLon != 0.0 || cMaxLon != 0.0) &&
        cMaxLat >= cMinLat &&
        cMaxLon >= cMinLon;
    if (hasExplicit) {
      return (
        minLat: cMinLat,
        maxLat: cMaxLat,
        minLon: cMinLon,
        maxLon: cMaxLon,
      );
    }
    return _bboxOfPoints(candidate.trailPoints);
  }

  static ({double minLat, double maxLat, double minLon, double maxLon})?
  _bboxOfPoints(List<({double lat, double lon})> points) {
    var minLat = double.infinity;
    var maxLat = double.negativeInfinity;
    var minLon = double.infinity;
    var maxLon = double.negativeInfinity;
    var count = 0;

    for (final p in points) {
      if (!p.lat.isFinite ||
          !p.lon.isFinite ||
          p.lat.abs() > 90.0 ||
          p.lon.abs() > 180.0) {
        continue;
      }
      count++;
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }

    if (count == 0) return null;
    return (
      minLat: minLat,
      maxLat: maxLat,
      minLon: minLon,
      maxLon: maxLon,
    );
  }
}
