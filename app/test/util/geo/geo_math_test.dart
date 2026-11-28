import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/geo/geo_math.dart';

void main() {
  group('haversineMeters golden vectors', () {
    final fixtureFile = File('../fixtures/geo/distance_vectors.json');
    final data =
        jsonDecode(fixtureFile.readAsStringSync()) as Map<String, dynamic>;
    final tolerance = (data['toleranceMeters'] as num).toDouble();
    final vectors = (data['vectors'] as List<dynamic>)
        .cast<Map<String, dynamic>>();

    test('fixture contains 10 golden vectors with R = 6371000', () {
      expect((data['earthRadiusMeters'] as num).toDouble(), kEarthRadiusM);
      expect(vectors.length, 10);
    });

    for (final v in vectors) {
      final id = v['id'] as String;
      test('matches golden vector: $id', () {
        final lat1 = (v['lat1'] as num).toDouble();
        final lon1 = (v['lon1'] as num).toDouble();
        final lat2 = (v['lat2'] as num).toDouble();
        final lon2 = (v['lon2'] as num).toDouble();
        final expected = (v['expectedMeters'] as num).toDouble();

        final actual = haversineMeters(lat1, lon1, lat2, lon2);
        expect(actual, closeTo(expected, tolerance));

        // Symmetry check
        final reverse = haversineMeters(lat2, lon2, lat1, lon1);
        expect(reverse, closeTo(actual, 1e-6));
      });
    }
  });

  group('bearingDeg and cardinal8', () {
    test('computes clockwise North=0 bearings', () {
      expect(bearingDeg(45.0, 25.0, 46.0, 25.0), closeTo(0.0, 0.1));
      expect(bearingDeg(45.0, 25.0, 45.0, 26.0), closeTo(89.65, 0.5));
      expect(bearingDeg(45.0, 25.0, 44.0, 25.0), closeTo(180.0, 0.1));
      expect(bearingDeg(45.0, 25.0, 45.0, 24.0), closeTo(270.35, 0.5));
    });

    test('maps 8-wind cardinals in Romanian and English', () {
      expect(cardinal8(0, isRo: true), 'N');
      expect(cardinal8(45, isRo: true), 'NE');
      expect(cardinal8(90, isRo: true), 'E');
      expect(cardinal8(135, isRo: true), 'SE');
      expect(cardinal8(180, isRo: true), 'S');
      expect(cardinal8(225, isRo: true), 'SV');
      expect(cardinal8(270, isRo: true), 'V');
      expect(cardinal8(315, isRo: true), 'NV');
      expect(cardinal8(-90, isRo: true), 'V');

      expect(cardinal8(225, isRo: false), 'SW');
      expect(cardinal8(270, isRo: false), 'W');
      expect(cardinal8(315, isRo: false), 'NW');
    });
  });

  group('LocalFrame', () {
    test('round-trips east/north offsets and agrees with haversineMeters', () {
      final frame = LocalFrame(45.4458, 25.4567);
      final lat = frame.lat(300.0);
      final lon = frame.lon(400.0);
      expect(frame.north(lat), closeTo(300.0, 1e-6));
      expect(frame.east(lon), closeTo(400.0, 1e-6));
      expect(haversineMeters(45.4458, 25.4567, lat, lon), closeTo(500.0, 0.5));
    });
  });

  group('projectPointOnSegment', () {
    test('projects midpoint perpendicularly and clamps endpoints', () {
      final mid = projectPointOnSegment(
        45.41,
        25.505,
        45.40,
        25.50,
        45.40,
        25.51,
      );
      expect(mid.t, closeTo(0.5, 1e-6));
      expect(mid.lat, closeTo(45.40, 1e-6));
      expect(mid.lon, closeTo(25.505, 1e-6));
      expect(mid.crossTrackMeters, closeTo(1113.2, 1.0));
      expect(mid.perpendicularMeters, closeTo(mid.crossTrackMeters, 1e-6));

      final beforeStart = projectPointOnSegment(
        45.40,
        25.49,
        45.40,
        25.50,
        45.40,
        25.51,
      );
      expect(beforeStart.t, 0.0);
      expect(beforeStart.tUnclamped, lessThan(0.0));
      expect(beforeStart.lat, 45.40);
      expect(beforeStart.lon, 25.50);

      final degenerate = projectPointOnSegment(
        45.41,
        25.50,
        45.40,
        25.50,
        45.40,
        25.50,
      );
      expect(degenerate.t, 0.0);
      expect(degenerate.lat, 45.40);
      expect(degenerate.lon, 25.50);
    });
  });
}
