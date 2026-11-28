import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show NavTrackPoint;
import 'package:hiiko/util/navigation/trail_switch_route.dart';

/// A straight east-going trail at lat 45.0 from lon 25.000 to 25.010
/// (~786 m), 11 points, climbing 10 m per point.
List<NavTrackPoint> _eastTrail() => buildNavTrackPoints([
  for (var i = 0; i <= 10; i++)
    (lat: 45.0, lon: 25.0 + i * 0.001, ele: 1000.0 + i * 10),
]);

void main() {
  group('projectOntoTrack', () {
    test('finds the segment and the perpendicular foot', () {
      final track = _eastTrail();
      // ~22 m north of the point between vertex 3 and 4.
      final p = projectOntoTrack(45.0002, 25.0035, track)!;
      expect(p.segmentIndex, 3);
      expect(p.t, closeTo(0.5, 0.01));
      expect(p.lat, closeTo(45.0, 1e-9));
      expect(p.lon, closeTo(25.0035, 1e-6));
      expect(p.distanceM, closeTo(22.2, 0.5));
      expect(p.ele, closeTo(1035, 0.5));
    });

    test('clamps to the ends', () {
      final track = _eastTrail();
      final before = projectOntoTrack(45.0, 24.99, track)!;
      expect(before.segmentIndex, 0);
      expect(before.t, 0);
      final after = projectOntoTrack(45.0, 25.02, track)!;
      expect(after.segmentIndex, 9);
      expect(after.t, 1);
    });

    test('rejects non-finite input', () {
      expect(projectOntoTrack(double.nan, 25, _eastTrail()), isNull);
      expect(projectOntoTrack(45, 25, const []), isNull);
    });
  });

  group('buildNavTrackPoints', () {
    test('cumulative distance, clamped grade, duplicates and NaN dropped', () {
      final pts = buildNavTrackPoints([
        (lat: 45.0, lon: 25.0, ele: 1000.0),
        (lat: 45.0, lon: 25.0, ele: 1000.0), // duplicate
        (lat: double.nan, lon: 25.0, ele: 1000.0), // invalid
        (lat: 45.0, lon: 25.001, ele: double.nan), // ele falls back
        (lat: 45.0, lon: 25.002, ele: 2000.0), // absurd climb
      ]);
      expect(pts.length, 3);
      expect(pts.first.distanceM, 0);
      expect(pts[1].distanceM, closeTo(78.6, 0.5));
      expect(pts[1].ele, 1000);
      expect(pts[2].distanceM, closeTo(157.2, 1.0));
      expect(pts[2].gradePct, 100);
      for (var i = 1; i < pts.length; i++) {
        expect(pts[i].distanceM, greaterThan(pts[i - 1].distanceM));
      }
    });
  });

  group('composeSwitchedRoute', () {
    test('approach, join, then the rest of the trail to its end', () {
      final track = _eastTrail();
      final join = projectOntoTrack(45.002, 25.0035, track)!; // ~222 m north
      final approach = straightApproach(
        (lat: 45.002, lon: 25.0035, ele: 1100.0),
        join,
      );
      final route = composeSwitchedRoute(
        approach: approach,
        join: join,
        track: track,
      );
      expect(route.first.lat, closeTo(45.002, 1e-9));
      expect(route.last.lon, closeTo(25.010, 1e-9));
      // trail part = join + vertices 4..10
      // approach end (≈ join, the join itself is merged into it) + 7 vertices
      final onTrail = route.where((p) => (p.lat - 45.0).abs() < 1e-7).length;
      expect(onTrail, 8);
      for (var i = 1; i < route.length; i++) {
        expect(route[i].distanceM, greaterThan(route[i - 1].distanceM));
      }
    });

    test('straight approach steps are at most 25 m', () {
      final track = _eastTrail();
      final join = projectOntoTrack(45.002, 25.0035, track)!;
      final pts = buildNavTrackPoints(
        straightApproach((lat: 45.002, lon: 25.0035, ele: 1100.0), join),
      );
      for (var i = 1; i < pts.length; i++) {
        expect(
          pts[i].distanceM - pts[i - 1].distanceM,
          lessThanOrEqualTo(kTrailSwitchStraightStepM + 0.01),
        );
      }
    });
  });

  group('guidance', () {
    test('approach maneuver first, then the trail maneuvers', () {
      final route = _eastTrail();
      final g = buildSwitchedGuidance(
        route: route,
        approachM: 200,
        approachInstruction: 'Walk to the trail',
        localeCode: 'en',
      );
      expect(g.maneuvers.first.instruction, 'Walk to the trail');
      expect(g.maneuvers.first.length, closeTo(0.2, 1e-9));
      expect(g.startM.first, 0);
      expect(g.startM.length, g.maneuvers.length);
      for (var i = 1; i < g.startM.length; i++) {
        expect(g.startM[i], greaterThanOrEqualTo(g.startM[i - 1]));
      }
    });

    test('no approach maneuver when the join is direct', () {
      final g = buildSwitchedGuidance(
        route: _eastTrail(),
        approachM: 0,
        approachInstruction: 'Walk to the trail',
        localeCode: 'en',
      );
      expect(
        g.maneuvers.where((m) => m.instruction == 'Walk to the trail'),
        isEmpty,
      );
    });

    test('maneuver index advances 30 m early and never goes back', () {
      const starts = [0.0, 200.0, 500.0];
      expect(switchedManeuverIndex(starts, 0, 0), 0);
      expect(switchedManeuverIndex(starts, 169, 0), 0);
      expect(switchedManeuverIndex(starts, 171, 0), 1);
      expect(switchedManeuverIndex(starts, 100, 1), 1); // GPS jitter back
      expect(switchedManeuverIndex(starts, 9999, 1), 2);
      expect(switchedManeuverIndex(const [], 50, 0), 0);
    });
  });

  group('parseSwitchedTrailOverride', () {
    test('reads a switchTrail file', () {
      final o = parseSwitchedTrailOverride(
        '{"reason":"switchTrail","trailId":"abc","trailName":"Nou",'
        '"points":[[45.0,25.0,1000],[45.0,25.001,1010],[45.0,25.002,1020]]}',
      )!;
      expect(o.trailId, 'abc');
      expect(o.trailName, 'Nou');
      expect(o.reason, 'switchTrail');
      expect(o.hasTurnByTurnSteps, isTrue);
      expect(o.points.length, 3);
      expect(o.points.last.distanceM, closeTo(157.2, 1.0));
    });

    test('reads an alternatePath file with a switched trailId without turn-by-turn steps', () {
      final o = parseSwitchedTrailOverride(
        '{"reason":"alternatePath","trailId":"abc","trailName":"Nou",'
        '"points":[[45.0,25.0,1000],[45.0,25.001,1010],[45.0,25.002,1020]]}',
      )!;
      expect(o.trailId, 'abc');
      expect(o.trailName, 'Nou');
      expect(o.reason, 'alternatePath');
      expect(o.hasTurnByTurnSteps, isFalse);
      expect(o.points.length, 3);
    });

    test('ignores other reasons and broken files', () {
      expect(
        parseSwitchedTrailOverride(
          '{"reason":"alternatePath","points":[[45,25,1],[45,25.001,1]]}',
        ),
        isNull,
      );
      expect(
        parseSwitchedTrailOverride(
          '{"reason":"other","trailId":"abc","points":[[45,25,1],[45,25.001,1]]}',
        ),
        isNull,
      );
      expect(parseSwitchedTrailOverride('{"reason":"switchTrail"'), isNull);
      expect(
        parseSwitchedTrailOverride(
          '{"reason":"switchTrail","trailId":"","points":[]}',
        ),
        isNull,
      );
      expect(
        parseSwitchedTrailOverride(
          '{"reason":"switchTrail","trailId":"a","points":[["x",25,1]]}',
        ),
        isNull,
      );
    });
  });
}
