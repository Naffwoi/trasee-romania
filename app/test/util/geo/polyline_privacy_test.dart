import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/util/geo/geo_math.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/geo/polyline_privacy.dart';

/// Builds a north-bound synthetic track starting at `(45.5, 25.5)` with
/// `count` vertices spaced ~[stepMeters] apart.
List<Geographic> _linearTrack({
  required int count,
  required double stepMeters,
  double startLat = 45.5,
  double startLon = 25.5,
}) {
  const metersPerDegLat = kEarthRadiusM * math.pi / 180.0;
  final dLat = stepMeters / metersPerDegLat;
  return <Geographic>[
    for (var i = 0; i < count; i++)
      Geographic(lat: startLat + i * dLat, lon: startLon),
  ];
}

double _trackLengthMeters(List<Geographic> pts) {
  var total = 0.0;
  for (var i = 1; i < pts.length; i++) {
    total += haversineMeters(
      pts[i - 1].lat,
      pts[i - 1].lon,
      pts[i].lat,
      pts[i].lon,
    );
  }
  return total;
}

void main() {
  group('polyline_privacy constants', () {
    test('exposes expected default privacy trim and max points', () {
      expect(kDefaultPrivacyTrimMeters, 200.0);
      expect(kMaxPublicPolylinePoints, 500);
    });
  });

  group('trimPolylineEnds', () {
    test('returns empty list for fewer than 2 points', () {
      expect(trimPolylineEnds(const []), isEmpty);
      expect(
        trimPolylineEnds(const [Geographic(lat: 45.5, lon: 25.5)]),
        isEmpty,
      );
    });

    test('returns empty list when total track length <= 2 * trimMeters', () {
      // Exactly 400 m track with 200 m trim from each end -> empty.
      final exact400 = _linearTrack(count: 9, stepMeters: 50.0);
      expect(_trackLengthMeters(exact400), closeTo(400.0, 0.5));
      expect(trimPolylineEnds(exact400), isEmpty);

      // Shorter 300 m track -> empty.
      final short300 = _linearTrack(count: 7, stepMeters: 50.0);
      expect(trimPolylineEnds(short300), isEmpty);
    });

    test('drops exactly 200m from start and end via great-circle slerp', () {
      // 2-point sparse track of 1000m forces interpolation inside the single segment.
      final sparse = _linearTrack(count: 2, stepMeters: 1000.0);
      final trimmed = trimPolylineEnds(sparse);

      expect(trimmed, hasLength(2));
      final distFromOriginalStart = haversineMeters(
        sparse.first.lat,
        sparse.first.lon,
        trimmed.first.lat,
        trimmed.first.lon,
      );
      final distFromOriginalEnd = haversineMeters(
        trimmed.last.lat,
        trimmed.last.lon,
        sparse.last.lat,
        sparse.last.lon,
      );
      expect(distFromOriginalStart, closeTo(200.0, 0.01));
      expect(distFromOriginalEnd, closeTo(200.0, 0.01));
      expect(_trackLengthMeters(trimmed), closeTo(600.0, 0.01));
    });

    test('preserves interior vertices strictly between cut distances', () {
      // 11 vertices * 100 m = 1000 m total; 200m trim drops [0..200m] and [800..1000m].
      final pts = _linearTrack(count: 11, stepMeters: 100.0);
      final trimmed = trimPolylineEnds(pts, trimMeters: 200.0);

      expect(_trackLengthMeters(trimmed), closeTo(600.0, 0.1));
      expect(
        haversineMeters(
          pts.first.lat,
          pts.first.lon,
          trimmed.first.lat,
          trimmed.first.lon,
        ),
        closeTo(200.0, 0.1),
      );
      expect(
        haversineMeters(
          trimmed.last.lat,
          trimmed.last.lon,
          pts.last.lat,
          pts.last.lon,
        ),
        closeTo(200.0, 0.1),
      );
      // Should include cut start, interior points at 300..700m (5 pts), and cut end -> 7 pts.
      expect(trimmed.length, 7);
    });
  });

  group('simplifyPolylineMaxPoints', () {
    test('returns unchanged list when points.length <= maxPoints', () {
      final pts = _linearTrack(count: 50, stepMeters: 25.0);
      final out = simplifyPolylineMaxPoints(pts, maxPoints: 500);
      expect(out, hasLength(50));
      expect(out.first, pts.first);
      expect(out.last, pts.last);
    });

    test('simplifies noisy 1500-point wavy track to <= 500 points keeping endpoints', () {
      const metersPerDegLat = kEarthRadiusM * math.pi / 180.0;
      final wavy = <Geographic>[
        for (var i = 0; i < 1500; i++)
          Geographic(
            lat: 45.4 + (i * 10.0) / metersPerDegLat,
            lon: 25.4 + math.sin(i * 0.17) * 0.002 + math.cos(i * 0.53) * 0.0005,
          ),
      ];

      final simplified = simplifyPolylineMaxPoints(wavy);
      expect(simplified.length, lessThanOrEqualTo(kMaxPublicPolylinePoints));
      expect(simplified.length, greaterThan(2));
      expect(simplified.first, wavy.first);
      expect(simplified.last, wavy.last);
    });
  });

  group('encodePublicSummitPolyline', () {
    test('showStart: true preserves full start and finish endpoints', () {
      final pts = _linearTrack(count: 21, stepMeters: 100.0); // 2000m
      final encoded = encodePublicSummitPolyline(pts, showStart: true);
      expect(encoded, isNotNull);

      final decoded = PolylineUtil.decode(encoded!);
      expect(decoded.length, lessThanOrEqualTo(kMaxPublicPolylinePoints));
      expect(
        haversineMeters(
          pts.first.lat,
          pts.first.lon,
          decoded.first.lat,
          decoded.first.lon,
        ),
        lessThan(2.0),
      );
      expect(
        haversineMeters(
          pts.last.lat,
          pts.last.lon,
          decoded.last.lat,
          decoded.last.lon,
        ),
        lessThan(2.0),
      );
    });

    test('showStart: false trims 200m from both ends and simplifies <= 500 pts', () {
      const metersPerDegLat = kEarthRadiusM * math.pi / 180.0;
      final pts = <Geographic>[
        for (var i = 0; i < 1200; i++)
          Geographic(
            lat: 45.4 + (i * 5.0) / metersPerDegLat,
            lon: 25.4 + math.sin(i * 0.11) * 0.001,
          ),
      ];

      final encoded = encodePublicSummitPolyline(pts, showStart: false);
      expect(encoded, isNotNull);

      final decoded = PolylineUtil.decode(encoded!);
      expect(decoded.length, lessThanOrEqualTo(kMaxPublicPolylinePoints));
      expect(decoded.length, greaterThanOrEqualTo(2));

      final trimmedExpected = trimPolylineEnds(pts);
      // Encoded start/end should match trimmed start/end (within polyline 1e-5 deg ~= 1.2m precision)
      expect(
        haversineMeters(
          trimmedExpected.first.lat,
          trimmedExpected.first.lon,
          decoded.first.lat,
          decoded.first.lon,
        ),
        lessThan(2.0),
      );
      expect(
        haversineMeters(
          trimmedExpected.last.lat,
          trimmedExpected.last.lon,
          decoded.last.lat,
          decoded.last.lon,
        ),
        lessThan(2.0),
      );
      // Along a curved sine path, 200 m of path length still shifts the
      // endpoints well away from the raw start/finish coordinates.
      expect(
        haversineMeters(
          pts.first.lat,
          pts.first.lon,
          decoded.first.lat,
          decoded.first.lon,
        ),
        greaterThan(100.0),
      );
      expect(
        haversineMeters(
          pts.last.lat,
          pts.last.lon,
          decoded.last.lat,
          decoded.last.lon,
        ),
        greaterThan(100.0),
      );

      // Along a straight 2000 m track, start and finish shift by ~200 m directly.
      final straight = _linearTrack(count: 21, stepMeters: 100.0);
      final encodedStraight = encodePublicSummitPolyline(
        straight,
        showStart: false,
      );
      expect(encodedStraight, isNotNull);
      final decodedStraight = PolylineUtil.decode(encodedStraight!);
      expect(
        haversineMeters(
          straight.first.lat,
          straight.first.lon,
          decodedStraight.first.lat,
          decodedStraight.first.lon,
        ),
        closeTo(200.0, 2.0),
      );
      expect(
        haversineMeters(
          straight.last.lat,
          straight.last.lon,
          decodedStraight.last.lat,
          decodedStraight.last.lon,
        ),
        closeTo(200.0, 2.0),
      );
    });

    test('showStart: false returns null for short track <= 400m', () {
      final shortTrack = _linearTrack(count: 5, stepMeters: 80.0); // 320m
      expect(
        encodePublicSummitPolyline(shortTrack, showStart: false),
        isNull,
      );
      // Same track with showStart: true still encodes cleanly.
      expect(
        encodePublicSummitPolyline(shortTrack, showStart: true),
        isNotNull,
      );
    });
  });
}
