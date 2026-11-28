import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/services/navigation/nav_map_sources_controller.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';

// Local metric frame around a synthetic origin (45.0, 25.0), same projection
// as OffTrailRouter.compute uses.
const _lat0 = 45.0;
const _lon0 = 25.0;
final _mPerDegLon = 111320.0 * math.cos(_lat0 * math.pi / 180.0);

Geographic _geo(double x, double y) => Geographic(lat: _lat0 + y / 111320.0, lon: _lon0 + x / _mPerDegLon);
({double x, double y}) _xy(double lat, double lon) => (x: (lon - _lon0) * _mPerDegLon, y: (lat - _lat0) * 111320.0);

double _distToSeg(({double x, double y}) p, ({double x, double y}) a, ({double x, double y}) b) {
  final dx = b.x - a.x, dy = b.y - a.y;
  final len2 = dx * dx + dy * dy;
  final t = len2 == 0 ? 0.0 : (((p.x - a.x) * dx + (p.y - a.y) * dy) / len2).clamp(0.0, 1.0);
  final qx = a.x + t * dx, qy = a.y + t * dy;
  return math.sqrt((p.x - qx) * (p.x - qx) + (p.y - qy) * (p.y - qy));
}

void main() {
  // Trail: straight north-south line 600 m east of the user, y = -100 … 320.
  final trail = <NavTrackPoint>[
    for (var y = -100.0; y <= 320.0; y += 20.0)
      NavTrackPoint(
        lat: _geo(600, y).lat,
        lon: _geo(600, y).lon,
        ele: 1000.0,
        distanceM: y + 100.0,
        gradePct: 0.0,
      ),
  ];
  // Path: north 300 m from the user, then east 620 m (crosses the trail at y = 300).
  final pathXY = <({double x, double y})>[(x: 0, y: 0), (x: 0, y: 300), (x: 620, y: 300)];
  final path = [for (final p in pathXY) _geo(p.x, p.y)];

  OffTrailRerouteResult? route({List<List<Geographic>> paths = const []}) => OffTrailRouter.compute(
    userPos: _geo(0, 0),
    userEleM: 1000.0,
    trailPoints: trail,
    lastAlongTrackM: 100.0,
    sampler: (_, _) => 1000.0,
    mode: OffTrailMode.shortestSafe,
    preferredPaths: paths,
  );

  test('with a mapped path the route walks to the path and follows it', () {
    final r = route(paths: [path]);
    expect(r, isNotNull);
    final pts = [for (final p in r!.points) _xy(p.lat, p.lon)];
    final nearCorner = pts.map((p) => math.sqrt(p.x * p.x + (p.y - 300) * (p.y - 300))).reduce(math.min);
    expect(nearCorner, lessThan(40.0));
    final onPath = pts.where((p) {
      final d = math.min(_distToSeg(p, pathXY[0], pathXY[1]), _distToSeg(p, pathXY[1], pathXY[2]));
      return d <= 30.0;
    }).length;
    expect(onPath / pts.length, greaterThanOrEqualTo(0.7));
    expect(r.rejoinAlongTrackM, closeTo(400.0, 40.0));
  });

  test('without paths the route goes straight across (never near the path corner)', () {
    final r = route();
    expect(r, isNotNull);
    final pts = [for (final p in r!.points) _xy(p.lat, p.lon)];
    final nearCorner = pts.map((p) => math.sqrt(p.x * p.x + (p.y - 300) * (p.y - 300))).reduce(math.min);
    expect(nearCorner, greaterThan(150.0));
  });

  test('NaN path vertices are ignored', () {
    final r = route(paths: [
      [const Geographic(lat: double.nan, lon: 25.0), _geo(0, 300)],
    ]);
    expect(r, isNotNull);
  });

  group('pathsFromRenderedFeatures', () {
    RenderedFeature line(Map<String, Object?> props, List<List<double>> coords, {String type = 'LineString'}) =>
        RenderedFeature(
          id: null,
          properties: props,
          geometry: <String, Object?>{
            'type': type,
            'coordinates': type == 'LineString' ? coords : <Object?>[coords],
          },
        );

    final around = _geo(0, 0);
    final near = [
      [_geo(0, 0).lon, _geo(0, 0).lat],
      [_geo(0, 300).lon, _geo(0, 300).lat],
    ];
    final far = [
      [_geo(0, 5000).lon, _geo(0, 5000).lat],
      [_geo(0, 5300).lon, _geo(0, 5300).lat],
    ];

    test('keeps paths, "other" and tracks; drops piers, service roads and far lines', () {
      final out = NavMapSourcesController.pathsFromRenderedFeatures([
        line({'kind': 'path'}, near),
        line({'kind': 'other', 'kind_detail': 'pier'}, near),
        line({'kind': 'minor_road', 'kind_detail': 'service'}, near),
        line({'kind': 'minor_road', 'kind_detail': 'track'}, near, type: 'MultiLineString'),
        line({'kind': 'path'}, far),
      ], around);
      expect(out.length, 1, reason: 'the two kept near lines are the same geometry → deduped');
      expect(out.single.length, 2);
      expect(out.single.first.lat, closeTo(_lat0, 1e-9));
    });

    test('skips malformed geometry', () {
      final out = NavMapSourcesController.pathsFromRenderedFeatures([
        RenderedFeature(id: 1, properties: const {'kind': 'path'}, geometry: null),
        RenderedFeature(id: 2, properties: const {'kind': 'path'}, geometry: const {'type': 'LineString', 'coordinates': 'x'}),
        line({'kind': 'path'}, [
          [double.nan, 45.0],
          [25.0, 95.0],
        ]),
      ], around);
      expect(out, isEmpty);
    });
  });
}
