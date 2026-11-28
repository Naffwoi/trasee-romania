import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/util/route/trail_auto_matcher.dart';
import 'package:hiiko/util/route/trail_completion_verifier.dart';

/// Generates a straight north-bound polyline starting at [startLat], [startLon]
/// of length [totalMeters] with points spaced every [stepMeters].
List<({double lat, double lon})> _northLine({
  double startLat = 45.4000,
  double startLon = 25.5000,
  required double totalMeters,
  double stepMeters = 20.0,
  double eastOffsetMeters = 0.0,
}) {
  const metersPerDegLat = 111320.0;
  final metersPerDegLon =
      111320.0 * math.cos(startLat * math.pi / 180.0);
  final lon = startLon + (eastOffsetMeters / metersPerDegLon);

  final count = math.max(2, (totalMeters / stepMeters).round() + 1);
  return List.generate(count, (i) {
    final dist = (i / (count - 1)) * totalMeters;
    return (lat: startLat + dist / metersPerDegLat, lon: lon);
  });
}

Trail _dummyTrail({
  required String id,
  required String name,
  required List<({double lat, double lon})> points,
}) {
  var minLat = double.infinity;
  var maxLat = double.negativeInfinity;
  var minLon = double.infinity;
  var maxLon = double.negativeInfinity;
  for (final p in points) {
    if (p.lat < minLat) minLat = p.lat;
    if (p.lat > maxLat) maxLat = p.lat;
    if (p.lon < minLon) minLon = p.lon;
    if (p.lon > maxLon) maxLon = p.lon;
  }
  return Trail(
    id: id,
    name: name,
    minLat: minLat,
    maxLat: maxLat,
    minLon: minLon,
    maxLon: maxLon,
    created: DateTime.utc(2026, 1, 1),
    updated: DateTime.utc(2026, 1, 1),
  );
}

void main() {
  group('TrailCompletionVerifier (CI-10)', () {
    test(
      'full completion (~82% within <= 35m corridor) verifies true',
      () {
        final trail = _northLine(totalMeters: 4000.0, stepMeters: 25.0);
        // 3280 m out of 4000 m = 0.82 at 12 m east of centerline.
        final recorded = _northLine(
          totalMeters: 3280.0,
          stepMeters: 15.0,
          eastOffsetMeters: 12.0,
        );

        final res = TrailCompletionVerifier.verify(
          trailPoints: trail,
          recordedPoints: recorded,
        );

        expect(res.verified, isTrue);
        expect(res.corridorMeters, 35.0);
        expect(res.totalTrailMeters, closeTo(4000.0, 25.0));
        expect(res.coveredMeters, closeTo(3280.0, 60.0));
        expect(res.coverageRatio, closeTo(0.82, 0.02));
      },
    );

    test('partial completion (~62%) returns verified=false', () {
      final trail = _northLine(totalMeters: 4000.0, stepMeters: 25.0);
      final recorded = _northLine(
        totalMeters: 2480.0,
        stepMeters: 15.0,
        eastOffsetMeters: 10.0,
      );

      final res = TrailCompletionVerifier.verify(
        trailPoints: trail,
        recordedPoints: recorded,
      );

      expect(res.verified, isFalse);
      expect(res.coverageRatio, closeTo(0.62, 0.02));
    });

    test(
      'anti-cheat: 10 km zig-zag repeated laps on first 500m of 4km trail stays ~0.125',
      () {
        final trail = _northLine(totalMeters: 4000.0, stepMeters: 25.0);
        final forward = _northLine(totalMeters: 500.0, stepMeters: 10.0);
        final backward = forward.reversed.toList();

        // 20 laps (10 km total distance walked) strictly on the first 500 m.
        final recorded = <({double lat, double lon})>[];
        for (var lap = 0; lap < 10; lap++) {
          recorded.addAll(forward);
          recorded.addAll(backward);
        }

        final res = TrailCompletionVerifier.verify(
          trailPoints: trail,
          recordedPoints: recorded,
        );

        expect(res.verified, isFalse);
        expect(res.coverageRatio, lessThan(0.15));
        expect(res.coverageRatio, closeTo(0.125, 0.02));
        expect(res.coveredMeters, lessThan(560.0));
      },
    );

    test('outside 35m corridor (e.g. 50m offset) is not counted', () {
      final trail = _northLine(totalMeters: 2000.0, stepMeters: 20.0);
      final recorded = _northLine(
        totalMeters: 2000.0,
        stepMeters: 15.0,
        eastOffsetMeters: 50.0,
      );

      final res = TrailCompletionVerifier.verify(
        trailPoints: trail,
        recordedPoints: recorded,
      );

      expect(res.verified, isFalse);
      expect(res.coverageRatio, 0.0);
      expect(res.coveredMeters, 0.0);
    });

    test('handles empty or degenerate tracks gracefully', () {
      final emptyRes = TrailCompletionVerifier.verify(
        trailPoints: const [],
        recordedPoints: const [],
      );
      expect(emptyRes.verified, isFalse);
      expect(emptyRes.coverageRatio, 0.0);
      expect(emptyRes.totalTrailMeters, 0.0);

      final trail = _northLine(totalMeters: 1000.0);
      final noRecorded = TrailCompletionVerifier.verify(
        trailPoints: trail,
        recordedPoints: const [],
      );
      expect(noRecorded.verified, isFalse);
      expect(noRecorded.coverageRatio, 0.0);
      expect(noRecorded.totalTrailMeters, closeTo(1000.0, 10.0));
    });

    test('50 km trail verifies quickly via O(N) spatial grid', () {
      final trail = _northLine(totalMeters: 50000.0, stepMeters: 50.0);
      final recorded = _northLine(
        totalMeters: 42000.0,
        stepMeters: 20.0,
        eastOffsetMeters: 8.0,
      );

      final sw = Stopwatch()..start();
      final res = TrailCompletionVerifier.verify(
        trailPoints: trail,
        recordedPoints: recorded,
      );
      sw.stop();

      expect(res.verified, isTrue);
      expect(res.coverageRatio, closeTo(0.84, 0.02));
      expect(sw.elapsedMilliseconds, lessThan(1500));
    });
  });

  group('TrailAutoMatcher', () {
    test(
      'returns trail with highest coverageRatio >= 0.75 across 3 nearby trails',
      () {
        // Trail 1: 4 km north at base lon
        final t1Pts = _northLine(totalMeters: 4000.0, eastOffsetMeters: 0.0);
        // Trail 2: 4 km north shifted 18m east (overlapping corridor, 90% match vs 80%)
        final t2Pts = _northLine(totalMeters: 4000.0, eastOffsetMeters: 18.0);
        // Trail 3: 4 km shifted 500m east (outside bbox + 50m buffer)
        final t3Pts = _northLine(totalMeters: 4000.0, eastOffsetMeters: 500.0);

        final candidates = [
          TrailMatchCandidate(
            trail: _dummyTrail(id: 't1', name: 'Traseu 1', points: t1Pts),
            trailPoints: t1Pts,
          ),
          TrailMatchCandidate(
            trail: _dummyTrail(id: 't2', name: 'Traseu 2', points: t2Pts),
            trailPoints: t2Pts,
          ),
          TrailMatchCandidate(
            trail: _dummyTrail(id: 't3', name: 'Traseu 3', points: t3Pts),
            trailPoints: t3Pts,
          ),
        ];

        // Recorded track covers 3800m centered on Trail 2 (18m east) and 3200m of Trail 1:
        // Actually make recorded 3800m at 25m east -> within 35m of Trail 2 (7m away),
        // and within 35m of Trail 1 (25m away), but add final 600m diverging to 45m east
        // so Trail 2 gets ~0.95 while Trail 1 gets ~0.80.
        final partA = _northLine(
          totalMeters: 3200.0,
          stepMeters: 15.0,
          eastOffsetMeters: 20.0,
        );
        final partB = _northLine(
          startLat: partA.last.lat,
          totalMeters: 600.0,
          stepMeters: 15.0,
          eastOffsetMeters: 45.0,
        );
        final recorded = [...partA, ...partB.skip(1)];

        final match = TrailAutoMatcher.findBestMatch(
          recordedPoints: recorded,
          candidates: candidates,
        );

        expect(match, isNotNull);
        expect(match!.trail.id, 't2');
        expect(match.verification.verified, isTrue);
        expect(match.verification.coverageRatio, greaterThan(0.90));
      },
    );

    test('returns null when best match is below 0.75', () {
      final t1Pts = _northLine(totalMeters: 4000.0);
      final recorded = _northLine(totalMeters: 2000.0, stepMeters: 15.0);

      final match = TrailAutoMatcher.findBestMatch(
        recordedPoints: recorded,
        candidates: [
          TrailMatchCandidate(
            trail: _dummyTrail(id: 't1', name: 'Traseu 1', points: t1Pts),
            trailPoints: t1Pts,
          ),
        ],
      );

      expect(match, isNull);
    });

    test('bbox +50m prefilter skips distant trails', () {
      final farPts = _northLine(
        startLat: 46.0000,
        startLon: 26.0000,
        totalMeters: 2000.0,
      );
      final recorded = _northLine(
        startLat: 45.4000,
        startLon: 25.5000,
        totalMeters: 2000.0,
      );

      final match = TrailAutoMatcher.findBestMatch(
        recordedPoints: recorded,
        candidates: [
          TrailMatchCandidate(
            trail: _dummyTrail(id: 'far', name: 'Far', points: farPts),
            trailPoints: farPts,
          ),
        ],
      );

      expect(match, isNull);
    });
  });
}
