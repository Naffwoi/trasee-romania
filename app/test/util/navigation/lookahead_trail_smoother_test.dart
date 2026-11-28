import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/navigation/lookahead_trail_smoother.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';

void main() {
  final t0 = DateTime.utc(2026, 11, 21, 9);

  group('LookaheadTrailSmoother', () {
    test(
      'attenuates alternating +-7 m lateral zig-zag RMS error by at least 35% '
      'with no trail polyline',
      () {
        final frame = LocalFrame(45.5, 25.5);
        final smoother = LookaheadTrailSmoother();
        const lateralOffsets = [7.0, -7.0, 7.0, -7.0, 7.0];

        final rawErrors = <double>[];
        final smoothErrors = <double>[];

        for (var i = 0; i < lateralOffsets.length; i++) {
          final east = lateralOffsets[i];
          final north = i * 10.0;
          final fix = NavFix(
            lat: frame.lat(north),
            lon: frame.lon(east),
            accuracyM: 6.0,
            time: t0.add(Duration(seconds: i * 5)),
          );
          rawErrors.add(east);
          final out = smoother.smooth(fix: fix);
          if (i < 2) {
            expect(out, isNull);
          } else {
            expect(out, isNotNull);
            smoothErrors.add(frame.east(out!.lon));
          }
        }

        double rms(List<double> values) => math.sqrt(
          values.fold<double>(0.0, (s, v) => s + v * v) / values.length,
        );

        final rawRms = rms(rawErrors);
        final smoothRms = rms(smoothErrors);
        expect(smoothRms, lessThanOrEqualTo(rawRms * 0.65));
      },
    );

    test(
      'gently pulls display coordinate toward trail within 28 m corridor, '
      'and does not pull when off-trail at 45 m',
      () {
        final frame = LocalFrame(45.5, 25.0);
        final trail = [
          for (var n = -50.0; n <= 150.0; n += 10.0)
            (lat: frame.lat(n), lon: 25.0),
        ];

        // Case 1: 10 m east of lon 25.0 -> pulled toward trail (~4.5..5.5 m east)
        final smoother = LookaheadTrailSmoother();
        ({double lat, double lon})? outNear;
        for (var i = 0; i < 3; i++) {
          outNear = smoother.smooth(
            fix: NavFix(
              lat: frame.lat(i * 10.0),
              lon: frame.lon(10.0),
              accuracyM: 8.0,
              time: t0.add(Duration(seconds: i * 5)),
            ),
            trailPolyline: trail,
          );
        }
        expect(outNear, isNotNull);
        final nearEastM = frame.east(outNear!.lon);
        expect(nearEastM, greaterThan(2.0));
        expect(nearEastM, lessThan(7.0));

        // Case 2: 45 m east (> maxSnapCorridorM = 28 m) -> no pull
        smoother.reset();
        ({double lat, double lon})? outFar;
        for (var i = 0; i < 3; i++) {
          outFar = smoother.smooth(
            fix: NavFix(
              lat: frame.lat(i * 10.0),
              lon: frame.lon(45.0),
              accuracyM: 8.0,
              time: t0.add(Duration(seconds: i * 5)),
            ),
            trailPolyline: trail,
          );
        }
        expect(outFar, isNotNull);
        expect(frame.east(outFar!.lon), closeTo(45.0, 0.05));
      },
    );

    test(
      'switchback protection: activeSegmentHintIndex restricts corridor search '
      'to local window and prevents jumping to parallel leg',
      () {
        final frame = LocalFrame(45.5, 25.5);
        // Outbound leg (idx 0..10) at east = 0 m, north = 0..100 m
        // Turnaround (idx 11..39) going north then east = 22 m
        // Return leg (idx 40..50) at east = 22 m, north = 100..0 m
        final trail = <({double lat, double lon})>[
          for (var i = 0; i <= 10; i++)
            (lat: frame.lat(i * 10.0), lon: frame.lon(0.0)),
          for (var i = 1; i <= 29; i++)
            (lat: frame.lat(100.0 + i * 2.0), lon: frame.lon(i * (22.0 / 29.0))),
          for (var i = 0; i <= 10; i++)
            (lat: frame.lat(100.0 - i * 10.0), lon: frame.lon(22.0)),
        ];

        // Hiker is at east = 12 m, north = 50 m (closer to outbound east = 0 m: 12 m
        // vs return east = 22 m: 10 m, OR even at east = 8 m where outbound is 8 m away
        // and return is 14 m away!). With activeSegmentHintIndex = 44 (on return leg),
        // smoother MUST pull toward return leg (east = 22 m), NOT outbound (east = 0 m)!
        final smoother = LookaheadTrailSmoother();
        ({double lat, double lon})? out;
        for (var i = 0; i < 3; i++) {
          out = smoother.smooth(
            fix: NavFix(
              lat: frame.lat(60.0 - i * 5.0),
              lon: frame.lon(8.0),
              accuracyM: 8.0,
              time: t0.add(Duration(seconds: i * 5)),
            ),
            trailPolyline: trail,
            activeSegmentHintIndex: 44,
          );
        }
        expect(out, isNotNull);
        // Pulled toward east = 22 m (> 8.0 m), never toward east = 0 m (< 8.0 m)
        expect(frame.east(out!.lon), greaterThan(11.0));
      },
    );
  });
}
