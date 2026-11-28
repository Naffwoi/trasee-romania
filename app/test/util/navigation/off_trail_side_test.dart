import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/navigation/off_trail_side.dart';

void main() {
  group('sideOfTrail', () {
    const segStart = Geographic(lat: 45.0000, lon: 25.0000);
    const segEndNorth = Geographic(lat: 45.0020, lon: 25.0000);
    const segEndEast = Geographic(lat: 45.0000, lon: 25.0030);

    test('hiker east of northbound segment has the trail on their left', () {
      // ~79 m east of a northbound trail: facing north, the trail is west (left).
      const user = Geographic(lat: 45.0010, lon: 25.0010);
      final side = sideOfTrail(
        user: user,
        segStart: segStart,
        segEnd: segEndNorth,
      );
      expect(side, OffTrailSide.left);

      final ro = lookupAppLocalizations(const Locale('ro'));
      expect(
        ro.off_trail_body_side(95, side.name),
        'Traseul e la 95 m, în stânga ta',
      );
    });

    test('hiker west of northbound segment has the trail on their right', () {
      // ~79 m west of a northbound trail: facing north, the trail is east (right).
      const user = Geographic(lat: 45.0010, lon: 24.9990);
      final side = sideOfTrail(
        user: user,
        segStart: segStart,
        segEnd: segEndNorth,
      );
      expect(side, OffTrailSide.right);

      final ro = lookupAppLocalizations(const Locale('ro'));
      expect(
        ro.off_trail_body_side(95, side.name),
        'Traseul e la 95 m, în dreapta ta',
      );
    });

    test('hiker north/south of eastbound segment resolves right/left', () {
      // North of an eastbound trail: facing east, the trail is south (right).
      expect(
        sideOfTrail(
          user: const Geographic(lat: 45.0008, lon: 25.0010),
          segStart: segStart,
          segEnd: segEndEast,
        ),
        OffTrailSide.right,
      );
      // South of an eastbound trail: facing east, the trail is north (left).
      expect(
        sideOfTrail(
          user: const Geographic(lat: 44.9992, lon: 25.0010),
          segStart: segStart,
          segEnd: segEndEast,
        ),
        OffTrailSide.left,
      );
    });

    test('returns unknown within 5 m, collinear, or degenerate segment', () {
      // Collinear on the segment.
      expect(
        sideOfTrail(
          user: const Geographic(lat: 45.0010, lon: 25.0000),
          segStart: segStart,
          segEnd: segEndNorth,
        ),
        OffTrailSide.unknown,
      );

      // ~3.1 m east (< 5 m threshold).
      expect(
        sideOfTrail(
          user: const Geographic(lat: 45.0010, lon: 25.00004),
          segStart: segStart,
          segEnd: segEndNorth,
        ),
        OffTrailSide.unknown,
      );

      // Degenerate zero-length segment.
      expect(
        sideOfTrail(
          user: const Geographic(lat: 45.0010, lon: 25.0010),
          segStart: segStart,
          segEnd: segStart,
        ),
        OffTrailSide.unknown,
      );
    });
  });
}
