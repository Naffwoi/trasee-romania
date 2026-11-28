import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/services/navigation/nav_terrain_worker_isolate.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';

List<NavTrackPoint> _trail() => <NavTrackPoint>[
  for (var i = 0; i <= 20; i++)
    NavTrackPoint(lat: 45.0 + i * 0.0009, lon: 25.0, ele: 1000.0, distanceM: i * 100.19, gradePct: 0.0),
];

void main() {
  late Directory cacheDir;

  setUp(() async {
    cacheDir = await Directory.systemTemp.createTemp('alt_route_worker_');
  });

  tearDown(() async {
    if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
  });

  test('no API base URL → offline', () async {
    final worker = await NavTerrainWorkerIsolate.spawn(
      trailPoints: _trail(),
      isCycling: false,
      localeCode: 'ro',
      demTileUrlTemplate: 'https://unconfigured.invalid/{z}/{x}/{y}.webp',
      cacheRootPath: cacheDir.path,
      demArchivePaths: const <String>[],
    );
    addTearDown(worker.dispose);
    final res = await worker.computeAltRoute(
      userPos: const Geographic(lat: 45.005, lon: 25.005),
      destination: const Geographic(lat: 45.018, lon: 25.0),
      destinationEleM: 1000.0,
      localeCode: 'ro',
    );
    expect(res.status, ValhallaRouteStatus.offline);
  });

  test('Valhalla on loopback → ok with packed points', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final shape = PolylineUtil.encode(<Geographic>[
      for (var i = 0; i <= 13; i++) Geographic(lat: 45.005 + i * 0.001, lon: 25.005 - i * 0.000385),
    ], precision: 6);
    server.listen((req) async {
      expect(req.uri.path, '/api/v1/valhalla/route');
      expect(req.headers.value('X-Device-Token'), 'test-token');
      await utf8.decoder.bind(req).join();
      req.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({
          'trip': {
            'legs': [
              {'shape': shape},
            ],
            'summary': {'time': 900, 'length': 1.4},
          },
        }));
      await req.response.close();
    });

    final worker = await NavTerrainWorkerIsolate.spawn(
      trailPoints: _trail(),
      isCycling: false,
      localeCode: 'ro',
      demTileUrlTemplate: 'https://unconfigured.invalid/{z}/{x}/{y}.webp',
      cacheRootPath: cacheDir.path,
      demArchivePaths: const <String>[],
      apiBaseUrl: 'http://127.0.0.1:${server.port}/api/v1',
      deviceToken: 'test-token',
    );
    addTearDown(worker.dispose);
    final res = await worker.computeAltRoute(
      userPos: const Geographic(lat: 45.005, lon: 25.005),
      userEleM: 1100.0,
      destination: const Geographic(lat: 45.018, lon: 25.0),
      destinationEleM: 1000.0,
      localeCode: 'ro',
    );
    expect(res.status, ValhallaRouteStatus.ok);
    expect(res.points.length, 14);
    expect(res.valhallaSeconds, 900);
    expect(res.points.first.ele, closeTo(1100.0, 0.01));
    expect(res.points.last.ele, closeTo(1000.0, 0.01));
  });
}
