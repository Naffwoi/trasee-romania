import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/live/eta_to_me.dart';

void main() {
  final fixedNow = DateTime.utc(2026, 11, 26, 12, 0, 0);

  group('estimateEtaToMeMinutes', () {
    test('returns null when positionUpdatedAt is null or stale (> maxAge)', () {
      expect(
        estimateEtaToMeMinutes(
          fromLat: 45.40,
          fromLon: 25.46,
          toLat: 45.41,
          toLon: 25.46,
          positionUpdatedAt: null,
          now: fixedNow,
        ),
        isNull,
      );

      expect(
        estimateEtaToMeMinutes(
          fromLat: 45.40,
          fromLon: 25.46,
          toLat: 45.41,
          toLon: 25.46,
          positionUpdatedAt: fixedNow.subtract(
            const Duration(minutes: 2, seconds: 1),
          ),
          now: fixedNow,
        ),
        isNull,
      );

      // Clock skew too far in the future also rejected.
      expect(
        estimateEtaToMeMinutes(
          fromLat: 45.40,
          fromLon: 25.46,
          toLat: 45.41,
          toLon: 25.46,
          positionUpdatedAt: fixedNow.add(
            const Duration(minutes: 2, seconds: 1),
          ),
          now: fixedNow,
        ),
        isNull,
      );

      // Exactly at maxAge (2 min) is still fresh.
      expect(
        estimateEtaToMeMinutes(
          fromLat: 45.40,
          fromLon: 25.46,
          toLat: 45.41,
          toLon: 25.46,
          positionUpdatedAt: fixedNow.subtract(const Duration(minutes: 2)),
          now: fixedNow,
        ),
        isNotNull,
      );
    });

    test('returns null for (0, 0), non-finite, or out-of-range coordinates', () {
      final fresh = fixedNow.subtract(const Duration(seconds: 30));

      expect(
        estimateEtaToMeMinutes(
          fromLat: 0.0,
          fromLon: 0.0,
          toLat: 45.41,
          toLon: 25.46,
          positionUpdatedAt: fresh,
          now: fixedNow,
        ),
        isNull,
      );
      expect(
        estimateEtaToMeMinutes(
          fromLat: 45.40,
          fromLon: 25.46,
          toLat: 0.0,
          toLon: 0.0,
          positionUpdatedAt: fresh,
          now: fixedNow,
        ),
        isNull,
      );
      expect(
        estimateEtaToMeMinutes(
          fromLat: double.nan,
          fromLon: 25.46,
          toLat: 45.41,
          toLon: 25.46,
          positionUpdatedAt: fresh,
          now: fixedNow,
        ),
        isNull,
      );
      expect(
        estimateEtaToMeMinutes(
          fromLat: 45.40,
          fromLon: double.infinity,
          toLat: 45.41,
          toLon: 25.46,
          positionUpdatedAt: fresh,
          now: fixedNow,
        ),
        isNull,
      );
      expect(
        estimateEtaToMeMinutes(
          fromLat: 95.0,
          fromLon: 25.46,
          toLat: 45.41,
          toLon: 25.46,
          positionUpdatedAt: fresh,
          now: fixedNow,
        ),
        isNull,
      );
    });

    test('computes horizontal walking time at 4 km/h rounded to nearest 5 min', () {
      final fresh = fixedNow.subtract(const Duration(seconds: 15));
      // ~2.22 km north (0.02 deg lat ≈ 2224 m) -> 2224 / 66.6667 ≈ 33.36 min -> rounds to 35.
      final eta = estimateEtaToMeMinutes(
        fromLat: 45.40,
        fromLon: 25.46,
        toLat: 45.42,
        toLon: 25.46,
        positionUpdatedAt: fresh,
        now: fixedNow,
      );
      expect(eta, 35);
    });

    test('clamps short distances to minimum 5 minutes', () {
      final fresh = fixedNow.subtract(const Duration(seconds: 10));
      final eta = estimateEtaToMeMinutes(
        fromLat: 45.4000,
        fromLon: 25.4600,
        toLat: 45.4001,
        toLon: 25.4600,
        positionUpdatedAt: fresh,
        now: fixedNow,
      );
      expect(eta, 5);
    });

    test('clamps huge distances to maximum 999 minutes', () {
      final fresh = fixedNow.subtract(const Duration(seconds: 10));
      final eta = estimateEtaToMeMinutes(
        fromLat: 45.40,
        fromLon: 25.46,
        toLat: 48.00,
        toLon: 25.46,
        positionUpdatedAt: fresh,
        now: fixedNow,
      );
      expect(eta, 999);
    });

    test('adds +10 min per 100 m positive climb and ignores descent or missing elevation', () {
      final fresh = fixedNow.subtract(const Duration(seconds: 10));
      // ~1.11 km north (0.01 deg lat ≈ 1112 m) -> ~16.68 min base -> rounds to 15.
      final flatEta = estimateEtaToMeMinutes(
        fromLat: 45.40,
        fromLon: 25.46,
        toLat: 45.41,
        toLon: 25.46,
        positionUpdatedAt: fresh,
        now: fixedNow,
      );
      expect(flatEta, 15);

      // +300 m climb -> +30 min -> ~46.68 min -> rounds to 45.
      final uphillEta = estimateEtaToMeMinutes(
        fromLat: 45.40,
        fromLon: 25.46,
        fromEleM: 1200.0,
        toLat: 45.41,
        toLon: 25.46,
        toEleM: 1500.0,
        positionUpdatedAt: fresh,
        now: fixedNow,
      );
      expect(uphillEta, 45);

      // -300 m descent -> 0 climb penalty -> matches flat.
      final downhillEta = estimateEtaToMeMinutes(
        fromLat: 45.40,
        fromLon: 25.46,
        fromEleM: 1500.0,
        toLat: 45.41,
        toLon: 25.46,
        toEleM: 1200.0,
        positionUpdatedAt: fresh,
        now: fixedNow,
      );
      expect(downhillEta, flatEta);

      // Non-finite elevation ignored gracefully.
      final nanEleEta = estimateEtaToMeMinutes(
        fromLat: 45.40,
        fromLon: 25.46,
        fromEleM: double.nan,
        toLat: 45.41,
        toLon: 25.46,
        toEleM: 1500.0,
        positionUpdatedAt: fresh,
        now: fixedNow,
      );
      expect(nanEleEta, flatEta);
    });
  });

  group('bearingBetweenDegrees', () {
    test('returns cardinal bearings normalized to [0, 360)', () {
      expect(bearingBetweenDegrees(45.0, 25.0, 46.0, 25.0), closeTo(0.0, 0.5));
      expect(
        bearingBetweenDegrees(45.0, 25.0, 45.0, 26.0),
        closeTo(90.0, 1.0),
      );
      expect(
        bearingBetweenDegrees(46.0, 25.0, 45.0, 25.0),
        closeTo(180.0, 0.5),
      );
      expect(
        bearingBetweenDegrees(45.0, 26.0, 45.0, 25.0),
        closeTo(270.0, 1.0),
      );
    });

    test('returns null for invalid, (0, 0), or identical coordinates', () {
      expect(bearingBetweenDegrees(45.0, 25.0, 45.0, 25.0), isNull);
      expect(bearingBetweenDegrees(0.0, 0.0, 45.0, 25.0), isNull);
      expect(bearingBetweenDegrees(45.0, 25.0, 0.0, 0.0), isNull);
      expect(bearingBetweenDegrees(double.nan, 25.0, 45.0, 25.0), isNull);
      expect(bearingBetweenDegrees(45.0, 25.0, 91.0, 25.0), isNull);
    });
  });
}
