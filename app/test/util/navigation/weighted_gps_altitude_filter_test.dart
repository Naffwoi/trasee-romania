import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/navigation/weighted_gps_altitude_filter.dart';

void main() {
  final t0 = DateTime.utc(2026, 11, 21, 9);
  DateTime at(int s) => t0.add(Duration(seconds: s));

  group('WeightedGpsAltitudeFilter', () {
    test(
      'rejects explicit non-positive or > maxVerticalAccuracyM verticalAccuracyM, '
      'while falling back to estimated accuracy when verticalAccuracyM is null',
      () {
        final filter = WeightedGpsAltitudeFilter();

        expect(
          filter.push(
            altitudeM: 1000,
            verticalAccuracyM: 0,
            horizontalAccuracyM: 5,
            cumulativeDistanceM: 0,
            time: at(0),
          ),
          isNull,
        );
        expect(
          filter.push(
            altitudeM: 1000,
            verticalAccuracyM: -2,
            horizontalAccuracyM: 5,
            cumulativeDistanceM: 0,
            time: at(1),
          ),
          isNull,
        );
        expect(
          filter.push(
            altitudeM: 1000,
            verticalAccuracyM: 101,
            horizontalAccuracyM: 5,
            cumulativeDistanceM: 0,
            time: at(2),
          ),
          isNull,
        );
        expect(
          filter.push(
            altitudeM: double.nan,
            verticalAccuracyM: 5,
            horizontalAccuracyM: 5,
            cumulativeDistanceM: 0,
            time: at(3),
          ),
          isNull,
        );

        // Null verticalAccuracyM uses estimated max(hAcc * 1.5, 6.0) and is accepted.
        final accepted = filter.push(
          altitudeM: 1000,
          verticalAccuracyM: null,
          horizontalAccuracyM: 8,
          cumulativeDistanceM: 0,
          time: at(4),
        );
        expect(accepted, closeTo(1000.0, 1e-6));
      },
    );

    test('accuracy weighting suppresses +25 m spike with vAcc 45 m', () {
      final filter = WeightedGpsAltitudeFilter();
      final samples = [
        (ele: 1000.0, vAcc: 3.0, dist: 0.0, s: 0),
        (ele: 1025.0, vAcc: 45.0, dist: 10.0, s: 5),
        (ele: 1002.0, vAcc: 4.0, dist: 20.0, s: 10),
        (ele: 1001.0, vAcc: 3.0, dist: 30.0, s: 15),
      ];
      double? last;
      for (final p in samples) {
        last = filter.push(
          altitudeM: p.ele,
          verticalAccuracyM: p.vAcc,
          horizontalAccuracyM: 5,
          cumulativeDistanceM: p.dist,
          time: at(p.s),
        );
      }
      expect(last, isNotNull);
      expect(last!, inInclusiveRange(1000.0, 1002.5));
      expect(filter.elevationGainM, 0.0);
    });

    test(
      'dual threshold blocks static +-1.5 m jitter and < 5 m distance, '
      'while capturing a real +20 m climb over 100 m within < 1.5 m',
      () {
        final filter = WeightedGpsAltitudeFilter();

        // Static oscillations of +-1.5 m at distance <= 3.0 m -> 0 m gain
        filter.push(
          altitudeM: 1000.0,
          verticalAccuracyM: 4.0,
          horizontalAccuracyM: 5.0,
          cumulativeDistanceM: 0.0,
          time: at(0),
        );
        for (var i = 1; i <= 10; i++) {
          final ele = i.isEven ? 1001.5 : 998.5;
          filter.push(
            altitudeM: ele,
            verticalAccuracyM: 4.0,
            horizontalAccuracyM: 5.0,
            cumulativeDistanceM: i * 0.3, // max 3.0 m < 5.0 m
            time: at(i * 2),
          );
        }
        expect(filter.elevationGainM, 0.0);
        expect(filter.elevationLossM, 0.0);

        // Even with a large +5 m jump if cumulative distance < 5.0 m -> 0 m gain
        filter.push(
          altitudeM: 1005.0,
          verticalAccuracyM: 4.0,
          horizontalAccuracyM: 5.0,
          cumulativeDistanceM: 3.0,
          time: at(25),
        );
        expect(filter.elevationGainM, 0.0);

        // Reset and climb +20 m over 100 m (5 m spacing, +1 m per step + settle)
        filter.reset();
        expect(filter.elevationGainM, 0.0);
        for (var step = 0; step <= 20; step++) {
          filter.push(
            altitudeM: 1000.0 + step * 1.0,
            verticalAccuracyM: 3.0,
            horizontalAccuracyM: 4.0,
            cumulativeDistanceM: step * 5.0,
            time: at(step * 4),
          );
        }
        // Final ridge fixes at 1020 m so EWMA converges to true summit elevation
        for (var k = 1; k <= 6; k++) {
          filter.push(
            altitudeM: 1020.0,
            verticalAccuracyM: 3.0,
            horizontalAccuracyM: 4.0,
            cumulativeDistanceM: 100.0 + k * 5.0,
            time: at(84 + k * 4),
          );
        }
        expect((filter.elevationGainM - 20.0).abs(), lessThan(1.5));
        expect(filter.elevationLossM, 0.0);
      },
    );
  });
}
