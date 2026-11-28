import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/junction_alternatives.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

// At 45°N: 0.0009° lat ≈ 100 m, 0.00127° lon ≈ 100 m.
const double _lat100m = 0.0009;
const double _lon100m = 0.00127;

Trail _buildTrail({
  required String id,
  required String name,
  required List<Wpt> points,
}) {
  final gpx = Gpx()
    ..trks = <Trk>[
      Trk(trksegs: <Trkseg>[Trkseg(trkpts: points)]),
    ];
  return Trail.empty().copyWith(
    id: id,
    name: name,
    expand: TrailExpand(gpx: gpx),
  );
}

List<Wpt> _linearWpts({
  required double startLat,
  required double startLon,
  required double dLatPerStep,
  required double dLonPerStep,
  required double startEle,
  required double dElePerStep,
  required int steps,
}) => <Wpt>[
  for (var i = 0; i <= steps; i++)
    Wpt(
      lat: startLat + i * dLatPerStep,
      lon: startLon + i * dLonPerStep,
      ele: startEle + i * dElePerStep,
    ),
];

void main() {
  // Active trail: 2.0 km straight north from (45.0, 25.0), flat at 1000 m.
  // Junction sits at index 2 => lat = 45.0018, lon = 25.0 (~200 m ahead of 0 m).
  final activeTrail = _buildTrail(
    id: 'active-trail',
    name: 'Cabana - Vârf Principal',
    points: _linearWpts(
      startLat: 45.0,
      startLon: 25.0,
      dLatPerStep: _lat100m,
      dLonPerStep: 0.0,
      startEle: 1000.0,
      dElePerStep: 0.0,
      steps: 20,
    ),
  );
  final activePoints = extractNavTrackPoints(activeTrail.expand!.gpx!);
  const junctionLat = 45.0 + 2 * _lat100m;
  const junctionLon = 25.0;

  // 3-trail massif pack all sharing the junction at ~200 m ahead:
  // 1) alt-short: 1.0 km flat east (shorter than active's 1.8 km remainder)
  final altShort = _buildTrail(
    id: 'alt-short',
    name: 'Varianta Scurtă',
    points: _linearWpts(
      startLat: junctionLat,
      startLon: junctionLon,
      dLatPerStep: 0.0,
      dLonPerStep: _lon100m,
      startEle: 1000.0,
      dElePerStep: 0.0,
      steps: 10,
    ),
  );

  // 2) alt-mid: 2.6 km climbing +320 m northeast (longer -> positive extraMinutes)
  final altMid = _buildTrail(
    id: 'alt-mid',
    name: 'Varianta Creastă',
    points: _linearWpts(
      startLat: junctionLat,
      startLon: junctionLon,
      dLatPerStep: _lat100m * 0.7,
      dLonPerStep: _lon100m * 0.7,
      startEle: 1000.0,
      dElePerStep: 12.0,
      steps: 26,
    ),
  );

  // 3) alt-long: 4.5 km climbing +540 m west (longest -> largest extraMinutes)
  final altLong = _buildTrail(
    id: 'alt-long',
    name: 'Varianta Lungă',
    points: _linearWpts(
      startLat: junctionLat,
      startLon: junctionLon,
      dLatPerStep: 0.0,
      dLonPerStep: -_lon100m,
      startEle: 1000.0,
      dElePerStep: 12.0,
      steps: 45,
    ),
  );

  final massifPack = <Trail>[activeTrail, altLong, altMid, altShort];

  group('alternativesAt', () {
    test(
      'returns at most 2 alternatives sorted ascending by extraMinutes from a 3-trail massif pack',
      () {
        final results = alternativesAt(
          position: const ml.Geographic(lat: 45.0, lon: 25.0),
          alongTrackM: 0.0,
          activePoints: activePoints,
          activeTrailId: activeTrail.id,
          massifPackTrails: massifPack,
        );

        expect(results, hasLength(2));
        expect(results[0].trail.id, 'alt-short');
        expect(results[1].trail.id, 'alt-mid');
        expect(results[0].extraMinutes, lessThan(results[1].extraMinutes));
        expect(results[0].extraMinutes, lessThan(0));
        expect(results[1].extraMinutes, greaterThan(0));
        expect(results[0].distanceToJunctionM, closeTo(200.0, 25.0));
        expect(results[1].distanceToJunctionM, closeTo(200.0, 25.0));
        expect(results[0].estimatedTotalMinutes, greaterThan(0));
        expect(results[0].previewPoints.length, greaterThanOrEqualTo(2));
        expect(
          ml.SphericalGreatCircle(results[0].junctionPoint).distanceTo(
            const ml.Geographic(lat: junctionLat, lon: junctionLon),
          ),
          lessThanOrEqualTo(45.0),
        );
      },
    );

    test(
      'scales extraMinutes and estimatedTotalMinutes by paceFactor (slow > fast delta)',
      () {
        final slowResults = alternativesAt(
          position: const ml.Geographic(lat: 45.0, lon: 25.0),
          alongTrackM: 0.0,
          activePoints: activePoints,
          activeTrailId: activeTrail.id,
          massifPackTrails: <Trail>[altMid, altLong],
          paceFactor: FitnessPaceLevel.relaxed.durationMultiplier,
        );
        final fastResults = alternativesAt(
          position: const ml.Geographic(lat: 45.0, lon: 25.0),
          alongTrackM: 0.0,
          activePoints: activePoints,
          activeTrailId: activeTrail.id,
          massifPackTrails: <Trail>[altMid, altLong],
          paceFactor: FitnessPaceLevel.fast.durationMultiplier,
        );

        expect(slowResults, hasLength(2));
        expect(fastResults, hasLength(2));
        expect(slowResults[0].trail.id, 'alt-mid');
        expect(fastResults[0].trail.id, 'alt-mid');
        expect(
          slowResults[0].extraMinutes,
          greaterThan(fastResults[0].extraMinutes),
        );
        expect(
          slowResults[0].estimatedTotalMinutes,
          greaterThan(fastResults[0].estimatedTotalMinutes),
        );
        expect(
          slowResults[1].extraMinutes,
          greaterThan(fastResults[1].extraMinutes),
        );
      },
    );

    test(
      'returns empty off-pack, beyond lookaheadM, or with < 150 m remaining after junction',
      () {
        // Empty pack (off-pack).
        expect(
          alternativesAt(
            position: const ml.Geographic(lat: 45.0, lon: 25.0),
            alongTrackM: 0.0,
            activePoints: activePoints,
            activeTrailId: activeTrail.id,
            massifPackTrails: const <Trail>[],
          ),
          isEmpty,
        );

        // Far-away trail (> 10 km east).
        final distantTrail = _buildTrail(
          id: 'alt-distant',
          name: 'Alt Masiv',
          points: _linearWpts(
            startLat: 45.0,
            startLon: 25.2,
            dLatPerStep: _lat100m,
            dLonPerStep: 0.0,
            startEle: 1000.0,
            dElePerStep: 0.0,
            steps: 10,
          ),
        );
        expect(
          alternativesAt(
            position: const ml.Geographic(lat: 45.0, lon: 25.0),
            alongTrackM: 0.0,
            activePoints: activePoints,
            activeTrailId: activeTrail.id,
            massifPackTrails: <Trail>[distantTrail],
          ),
          isEmpty,
        );

        // Junction 600 m ahead (> default 400 m lookahead).
        final beyondLookahead = _buildTrail(
          id: 'alt-far-ahead',
          name: 'Intersecție Departe',
          points: _linearWpts(
            startLat: 45.0 + 6 * _lat100m,
            startLon: 25.0,
            dLatPerStep: 0.0,
            dLonPerStep: _lon100m,
            startEle: 1000.0,
            dElePerStep: 0.0,
            steps: 10,
          ),
        );
        expect(
          alternativesAt(
            position: const ml.Geographic(lat: 45.0, lon: 25.0),
            alongTrackM: 0.0,
            activePoints: activePoints,
            activeTrailId: activeTrail.id,
            massifPackTrails: <Trail>[beyondLookahead],
          ),
          isEmpty,
        );

        // Stub trail with only 100 m remaining after junction (< 150 m floor).
        final tooShortStub = _buildTrail(
          id: 'alt-stub',
          name: 'Ciutură',
          points: _linearWpts(
            startLat: junctionLat,
            startLon: junctionLon,
            dLatPerStep: 0.0,
            dLonPerStep: _lon100m,
            startEle: 1000.0,
            dElePerStep: 0.0,
            steps: 1,
          ),
        );
        expect(
          alternativesAt(
            position: const ml.Geographic(lat: 45.0, lon: 25.0),
            alongTrackM: 0.0,
            activePoints: activePoints,
            activeTrailId: activeTrail.id,
            massifPackTrails: <Trail>[tooShortStub],
          ),
          isEmpty,
        );
      },
    );

    test('junction_alternatives.dart has zero network, Valhalla, or .rograph usage', () {
      final src = File(
        'lib/util/navigation/junction_alternatives.dart',
      ).readAsStringSync();
      expect(src.contains('package:dio/'), isFalse);
      expect(src.contains('package:http/'), isFalse);
      expect(src.contains('Valhalla'), isFalse);
      expect(src.contains('valhalla'), isFalse);
      expect(src.contains('.rograph'), isFalse);
    });
  });
}
