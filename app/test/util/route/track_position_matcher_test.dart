import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/util/route/track_position_matcher.dart';

// ---------------------------------------------------------------------------
// Helpers — copied from map_matcher_test.dart (private there).
// ---------------------------------------------------------------------------

List<double> _cumulativeMeters(List<Geographic> shape) {
  final cum = List<double>.filled(shape.length, 0.0);
  for (var i = 1; i < shape.length; i++) {
    cum[i] =
        cum[i - 1] + SphericalGreatCircle(shape[i - 1]).distanceTo(shape[i]);
  }
  return cum;
}

/// A straight route running north, points ~11.1 m apart (0.0001° latitude).
List<Geographic> _straightShape({int points = 30}) {
  return List.generate(
    points,
    (i) => Geographic(lat: 47.0000 + 0.0001 * i, lon: 9.0000),
  );
}

void main() {
  group('TrackPositionMatcher', () {
    test(
      'straight track: sequential fixes exactly on points return along-track '
      'values within 5 m of each point\'s cumulative distance',
      () {
        final shape = _straightShape();
        final cumulative = _cumulativeMeters(shape);
        final matcher = TrackPositionMatcher(
          shape: shape,
          cumulativeMeters: cumulative,
        );

        for (final i in [0, 5, 10, 15, 20]) {
          final result = matcher.matchDetailed(shape[i]);
          expect(result, isNotNull);
          expect(result!.isOffTrail, isFalse);
          expect(result.alongTrackMeters, closeTo(cumulative[i], 5.0));
        }
      },
    );

    test(
      'fixes 200 m off-track after a warm fix on the track trigger off-trail',
      () {
        final shape = _straightShape();
        final cumulative = _cumulativeMeters(shape);
        final matcher = TrackPositionMatcher(
          shape: shape,
          cumulativeMeters: cumulative,
        );

        matcher.matchDetailed(shape[10]);
        final farFix = Geographic(
          lat: shape[10].lat,
          lon: shape[10].lon + 0.0027,
        );
        final first = matcher.matchDetailed(farFix);
        expect(first, isNotNull);
        expect(first!.crossTrackMeters, greaterThan(150.0));
        expect(first.consecutiveOffTrailFixes, 1);

        matcher.matchDetailed(farFix);
        final confirmed = matcher.matchDetailed(farFix);
        expect(confirmed!.isOffTrail, isTrue);
      },
    );

    test('pointAtAlongTrack at a half-segment offset lies within 1 m of the '
        'segment midpoint', () {
      final shape = _straightShape();
      final cumulative = _cumulativeMeters(shape);
      final matcher = TrackPositionMatcher(
        shape: shape,
        cumulativeMeters: cumulative,
      );

      final segLen = cumulative[11] - cumulative[10];
      final midpoint = matcher.pointAtAlongTrack(
        cumulative[10] + segLen / 2,
        10,
      );
      final expectedMidpoint = SphericalGreatCircle(
        shape[10],
      ).intermediatePointTo(shape[11], fraction: 0.5);

      expect(
        SphericalGreatCircle(midpoint).distanceTo(expectedMidpoint),
        lessThan(1.0),
      );
    });

    test('a zero-length first segment does not produce NaN from '
        'pointAtAlongTrack(0, 0)', () {
      final shape = [
        Geographic(lat: 47.0000, lon: 9.0000),
        Geographic(lat: 47.0000, lon: 9.0000),
        Geographic(lat: 47.0001, lon: 9.0000),
      ];
      final cumulative = _cumulativeMeters(shape);
      final matcher = TrackPositionMatcher(
        shape: shape,
        cumulativeMeters: cumulative,
      );

      final point = matcher.pointAtAlongTrack(0, 0);

      expect(point.lat.isNaN, isFalse);
      expect(point.lon.isNaN, isFalse);
      expect(point, shape[0]);
    });

    test('a matcher built over a single point returns null from matchDetailed '
        'without throwing', () {
      final shape = [Geographic(lat: 47.0000, lon: 9.0000)];
      final matcher = TrackPositionMatcher(
        shape: shape,
        cumulativeMeters: [0.0],
      );

      expect(() => matcher.matchDetailed(shape[0]), returnsNormally);
      expect(matcher.matchDetailed(shape[0]), isNull);
    });

    test('a matcher built over empty lists returns null from matchDetailed '
        'without throwing', () {
      final matcher = TrackPositionMatcher(shape: [], cumulativeMeters: []);

      expect(
        () => matcher.matchDetailed(Geographic(lat: 47.0, lon: 9.0)),
        returnsNormally,
      );
      expect(matcher.matchDetailed(Geographic(lat: 47.0, lon: 9.0)), isNull);
    });

    test('offTrailEntryFloorMeters is honoured', () {
      final shape = _straightShape();
      final cumulative = _cumulativeMeters(shape);

      final strictMatcher = TrackPositionMatcher(
        shape: shape,
        cumulativeMeters: cumulative,
        offTrailEntryFloorMeters: 5,
        offTrailConfirmFixes: 1,
      );
      strictMatcher.matchDetailed(shape[10]);
      final closeFix = Geographic(
        lat: shape[10].lat,
        lon: shape[10].lon + 0.000105,
      );
      expect(strictMatcher.matchDetailed(closeFix)!.isOffTrail, isTrue);

      final defaultMatcher = TrackPositionMatcher(
        shape: shape,
        cumulativeMeters: cumulative,
        offTrailConfirmFixes: 1,
      );
      defaultMatcher.matchDetailed(shape[10]);
      final result = defaultMatcher.matchDetailed(closeFix);
      expect(result!.isOffTrail, isFalse);
    });

    test(
      'XDUP-06/NAV-05: nearestProjection queries 200m spatial grid statelessly without mutating HMM or off-trail state',
      () {
        final shape = _straightShape(points: 200);
        final cumulative = _cumulativeMeters(shape);
        final matcher = TrackPositionMatcher(
          shape: shape,
          cumulativeMeters: cumulative,
        );

        final initial = matcher.matchDetailed(shape[10], accuracy: 8.0)!;
        expect(initial.isOffTrail, isFalse);
        expect(initial.consecutiveOffTrailFixes, 0);

        // Query a point far off-trail and further down the track statelessly.
        final offQuery = Geographic(
          lat: shape[120].lat,
          lon: shape[120].lon + 0.0015, // ~113 m east
        );
        final proj = matcher.nearestProjection(offQuery);
        expect(proj, isNotNull);
        expect(proj!.alongTrackMeters, closeTo(cumulative[120], 5.0));
        expect(proj.crossTrackMeters, closeTo(113.0, 15.0));

        // Repeat 5 times — must NOT trigger off-trail or jump HMM position!
        for (var k = 0; k < 5; k++) {
          matcher.nearestProjection(offQuery);
        }
        final next = matcher.matchDetailed(shape[11], accuracy: 8.0)!;
        expect(next.isOffTrail, isFalse);
        expect(next.consecutiveOffTrailFixes, 0);
        expect(next.alongTrackMeters, closeTo(cumulative[11], 5.0));
      },
    );

    test(
      'PLAN-16/XDUP-06: off-trail forward corridor matching via binary-searched window tracks progress on long 2000-point trail',
      () {
        final shape = _straightShape(points: 2000);
        final cumulative = _cumulativeMeters(shape);
        final matcher = TrackPositionMatcher(
          shape: shape,
          cumulativeMeters: cumulative,
        );

        // Warm match at index 500 (~5.56 km).
        final warm = matcher.matchDetailed(shape[500], accuracy: 8.0)!;
        expect(warm.isOffTrail, isFalse);
        expect(warm.alongTrackMeters, closeTo(cumulative[500], 5.0));

        // Walk parallel ~80 m east from index 500 -> 530 (off-trail corridor advance).
        TrackMatchDetail? last;
        for (var idx = 500; idx <= 530; idx += 3) {
          last = matcher.matchDetailed(
            Geographic(lat: shape[idx].lat, lon: shape[idx].lon + 0.00105),
            accuracy: 8.0,
          );
        }
        expect(last, isNotNull);
        expect(last!.isOffTrail, isTrue);
        expect(last.alongTrackMeters, closeTo(cumulative[530], 15.0));
      },
    );
  });
}
