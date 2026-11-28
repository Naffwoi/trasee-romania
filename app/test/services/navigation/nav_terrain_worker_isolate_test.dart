import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/services/navigation/nav_terrain_worker_isolate.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';

void main() {
  late Directory tempCacheDir;

  setUp(() async {
    tempCacheDir = await Directory.systemTemp.createTemp('nav_worker_iso_test_');
  });

  tearDown(() async {
    if (await tempCacheDir.exists()) {
      await tempCacheDir.delete(recursive: true);
    }
  });

  test('persistent worker isolate matches on-trail fixes, computes off-trail A* + GeoJSON, and drops stale generations', () async {
    final trail = <NavTrackPoint>[
      for (var i = 0; i <= 40; i++)
        NavTrackPoint(
          lat: 45.4000 + i * 0.0005,
          lon: 25.4600,
          ele: 1500.0 + i * 4.0,
          distanceM: i * 55.66,
          gradePct: 7.2,
        ),
    ];

    final worker = await NavTerrainWorkerIsolate.spawn(
      trailPoints: trail,
      isCycling: false,
      localeCode: 'ro',
      demTileUrlTemplate: 'https://unconfigured.invalid/{z}/{x}/{y}.webp',
      cacheRootPath: tempCacheDir.path,
      demArchivePaths: const <String>[],
    );
    addTearDown(worker.dispose);

    // 1. On-trail fix ~278 m along track.
    final onTrail = await worker.matchFix(
      lat: 45.4025,
      lon: 25.46005,
      heading: 0.0,
      headingAccuracy: 10.0,
      speed: 1.2,
      accuracy: 6.0,
      recordProgress: true,
      nowMs: DateTime.utc(2026, 11, 18, 10, 0, 0).millisecondsSinceEpoch,
    );
    expect(onTrail, isNotNull);
    expect(onTrail!.detail.isOffTrail, isFalse);
    expect(onTrail.detail.alongTrackMeters, closeTo(278.3, 18.0));
    expect(onTrail.eta, isNotNull);

    // 2. Rapidly fire two reroute generations; latest generation produces valid
    //    reroute + UTF-8 GeoJSON LineString bytes transferred via TransferableTypedData.
    final staleFuture = worker.computeReroute(
      generation: 1,
      userPos: const Geographic(lat: 45.4030, lon: 25.4622),
      userEleM: 1520.0,
      alongTrackM: 280.0,
      mode: OffTrailMode.minClimb,
      localeCode: 'ro',
      tryValhalla: false,
    );
    final freshFuture = worker.computeReroute(
      generation: 2,
      userPos: const Geographic(lat: 45.4035, lon: 25.4625),
      userEleM: 1525.0,
      alongTrackM: 320.0,
      mode: OffTrailMode.shortestSafe,
      localeCode: 'ro',
      tryValhalla: false,
    );

    final results = await Future.wait([staleFuture, freshFuture]);
    final fresh = results[1];
    expect(fresh, isNotNull);
    expect(fresh!.generation, 2);
    expect(fresh.result.points.length, greaterThanOrEqualTo(2));
    expect(fresh.geoJsonString, isNotEmpty);

    final decodedGeoJson = jsonDecode(fresh.geoJsonString) as Map<String, dynamic>;
    expect(decodedGeoJson['type'], 'FeatureCollection');
    expect((decodedGeoJson['features'] as List), isNotEmpty);
  });

  test('NAV-02: same-generation shortestSafe and minClimb both receive delayed Valhalla hybrid results', () async {
    final trail = <NavTrackPoint>[
      for (var i = 0; i <= 40; i++)
        NavTrackPoint(
          lat: 45.4000 + i * 0.0005,
          lon: 25.4600,
          ele: 1500.0 + i * 4.0,
          distanceM: i * 55.66,
          gradePct: 7.2,
        ),
    ];

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    final shortestArrived = Completer<void>();
    final minClimbArrived = Completer<void>();
    final releaseResponses = Completer<void>();
    final seenUseHills = <double>[];

    server.listen((req) async {
      final rawBody = await utf8.decoder.bind(req).join();
      final body = jsonDecode(rawBody) as Map<String, dynamic>;
      final locations = (body['locations'] as List).cast<Map<String, dynamic>>();
      final startLat = (locations[0]['lat'] as num).toDouble();
      final startLon = (locations[0]['lon'] as num).toDouble();
      final endLat = (locations[1]['lat'] as num).toDouble();
      final endLon = (locations[1]['lon'] as num).toDouble();
      final costingOpts =
          (body['costing_options'] as Map<String, dynamic>)['pedestrian']
              as Map<String, dynamic>;
      final useHills = (costingOpts['use_hills'] as num).toDouble();
      seenUseHills.add(useHills);

      final isShortest = useHills > 0.5;
      if (isShortest && !shortestArrived.isCompleted) {
        shortestArrived.complete();
      } else if (!isShortest && !minClimbArrived.isCompleted) {
        minClimbArrived.complete();
      }

      // Hold both Valhalla requests in flight simultaneously so the second
      // mode arrives while the first mode's Valhalla call is active.
      await releaseResponses.future;

      final shape = PolylineUtil.encode(<Geographic>[
        Geographic(lat: startLat, lon: startLon),
        Geographic(
          lat: (startLat + endLat) * 0.5 + (isShortest ? 0.00005 : -0.00005),
          lon: (startLon + endLon) * 0.5,
        ),
        Geographic(lat: endLat, lon: endLon),
      ], precision: 6);

      try {
        req.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode(<String, Object?>{
              'trip': <String, Object?>{
                'legs': <Object?>[
                  <String, Object?>{'shape': shape},
                ],
                'summary': <String, Object?>{'time': isShortest ? 111 : 222},
              },
            }),
          );
        await req.response.close();
      } catch (_) {
        // Ignore socket write error if client cancelled the request.
      }
    });

    final hybridByMode = <OffTrailMode, WorkerRerouteResponse>{};
    final bothHydrated = Completer<void>();

    final worker = await NavTerrainWorkerIsolate.spawn(
      trailPoints: trail,
      isCycling: false,
      localeCode: 'ro',
      demTileUrlTemplate: 'https://unconfigured.invalid/{z}/{x}/{y}.webp',
      cacheRootPath: tempCacheDir.path,
      demArchivePaths: const <String>[],
      apiBaseUrl: 'http://127.0.0.1:${server.port}/api/v1',
      onHybridRerouteReady: (hybrid) {
        hybridByMode[hybrid.result.mode] = hybrid;
        if (hybridByMode.length == 2 && !bothHydrated.isCompleted) {
          bothHydrated.complete();
        }
      },
    );
    addTearDown(worker.dispose);

    const userPos = Geographic(lat: 45.4030, lon: 25.4622);

    // 1. Send shortestSafe (generation 1) and wait until its Valhalla HTTP
    //    request is in flight on the server.
    final shortestLocal = await worker.computeReroute(
      generation: 1,
      userPos: userPos,
      userEleM: 1520.0,
      alongTrackM: 280.0,
      mode: OffTrailMode.shortestSafe,
      localeCode: 'ro',
      tryValhalla: true,
    );
    expect(shortestLocal, isNotNull);
    await shortestArrived.future.timeout(const Duration(seconds: 5));

    // 2. Send minClimb with the SAME generation while shortestSafe's Valhalla
    //    request is still in flight.
    final minClimbLocal = await worker.computeReroute(
      generation: 1,
      userPos: userPos,
      userEleM: 1520.0,
      alongTrackM: 280.0,
      mode: OffTrailMode.minClimb,
      localeCode: 'ro',
      tryValhalla: true,
    );
    expect(minClimbLocal, isNotNull);
    await minClimbArrived.future.timeout(const Duration(seconds: 5));

    // 3. Release both delayed Valhalla responses.
    releaseResponses.complete();

    // Wait up to 2s for both hybrid pushes (fails fast if shortestSafe was cancelled).
    await bothHydrated.future.timeout(
      const Duration(seconds: 2),
      onTimeout: () {},
    );

    expect(seenUseHills, containsAll(<double>[0.75, 0.15]));
    expect(
      hybridByMode[OffTrailMode.shortestSafe],
      isNotNull,
      reason: 'shortestSafe Valhalla request must not be cancelled by same-generation minClimb',
    );
    expect(hybridByMode[OffTrailMode.shortestSafe]!.isHybrid, isTrue);
    expect(hybridByMode[OffTrailMode.shortestSafe]!.generation, 1);
    expect(hybridByMode[OffTrailMode.shortestSafe]!.result.estimatedSeconds, 111);

    expect(hybridByMode[OffTrailMode.minClimb], isNotNull);
    expect(hybridByMode[OffTrailMode.minClimb]!.isHybrid, isTrue);
    expect(hybridByMode[OffTrailMode.minClimb]!.generation, 1);
    expect(hybridByMode[OffTrailMode.minClimb]!.result.estimatedSeconds, 222);
  });

  test('NAV-02: newer generation cancels older in-flight Valhalla request for the same mode', () async {
    final trail = <NavTrackPoint>[
      for (var i = 0; i <= 40; i++)
        NavTrackPoint(
          lat: 45.4000 + i * 0.0005,
          lon: 25.4600,
          ele: 1500.0 + i * 4.0,
          distanceM: i * 55.66,
          gradePct: 7.2,
        ),
    ];

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    final gen1Arrived = Completer<void>();
    final gen2Arrived = Completer<void>();
    final releaseGen1 = Completer<void>();
    var requestCount = 0;

    server.listen((req) async {
      requestCount++;
      final seq = requestCount;
      final rawBody = await utf8.decoder.bind(req).join();
      final body = jsonDecode(rawBody) as Map<String, dynamic>;
      final locations = (body['locations'] as List).cast<Map<String, dynamic>>();
      final startLat = (locations[0]['lat'] as num).toDouble();
      final startLon = (locations[0]['lon'] as num).toDouble();
      final endLat = (locations[1]['lat'] as num).toDouble();
      final endLon = (locations[1]['lon'] as num).toDouble();

      if (seq == 1) {
        gen1Arrived.complete();
        await releaseGen1.future;
      } else if (seq == 2 && !gen2Arrived.isCompleted) {
        gen2Arrived.complete();
      }

      final shape = PolylineUtil.encode(<Geographic>[
        Geographic(lat: startLat, lon: startLon),
        Geographic(lat: (startLat + endLat) * 0.5, lon: (startLon + endLon) * 0.5),
        Geographic(lat: endLat, lon: endLon),
      ], precision: 6);

      try {
        req.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode(<String, Object?>{
              'trip': <String, Object?>{
                'legs': <Object?>[
                  <String, Object?>{'shape': shape},
                ],
                'summary': <String, Object?>{'time': seq == 1 ? 101 : 202},
              },
            }),
          );
        await req.response.close();
      } catch (_) {}
    });

    final receivedHybrids = <WorkerRerouteResponse>[];
    final gen2Ready = Completer<void>();

    final worker = await NavTerrainWorkerIsolate.spawn(
      trailPoints: trail,
      isCycling: false,
      localeCode: 'ro',
      demTileUrlTemplate: 'https://unconfigured.invalid/{z}/{x}/{y}.webp',
      cacheRootPath: tempCacheDir.path,
      demArchivePaths: const <String>[],
      apiBaseUrl: 'http://127.0.0.1:${server.port}/api/v1',
      onHybridRerouteReady: (hybrid) {
        receivedHybrids.add(hybrid);
        if (hybrid.generation == 2 && !gen2Ready.isCompleted) {
          gen2Ready.complete();
        }
      },
    );
    addTearDown(worker.dispose);

    const userPos = Geographic(lat: 45.4030, lon: 25.4622);
    await worker.computeReroute(
      generation: 1,
      userPos: userPos,
      userEleM: 1520.0,
      alongTrackM: 280.0,
      mode: OffTrailMode.shortestSafe,
      localeCode: 'ro',
      tryValhalla: true,
    );
    await gen1Arrived.future.timeout(const Duration(seconds: 5));

    await worker.computeReroute(
      generation: 2,
      userPos: userPos,
      userEleM: 1520.0,
      alongTrackM: 280.0,
      mode: OffTrailMode.shortestSafe,
      localeCode: 'ro',
      tryValhalla: true,
    );
    await gen2Arrived.future.timeout(const Duration(seconds: 5));
    releaseGen1.complete();

    await gen2Ready.future.timeout(const Duration(seconds: 5));
    // Allow any stray gen 1 message time to surface if cancellation failed.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(receivedHybrids, hasLength(1));
    expect(receivedHybrids.single.generation, 2);
    expect(receivedHybrids.single.result.estimatedSeconds, 202);
  });

  test('NAV-07: computes PeakFinder HorizonPanorama off the UI isolate on the persistent terrain worker', () async {
    final trail = <NavTrackPoint>[
      for (var i = 0; i <= 10; i++)
        NavTrackPoint(
          lat: 45.4000 + i * 0.0005,
          lon: 25.5000,
          ele: 1000.0,
          distanceM: i * 55.66,
          gradePct: 0.0,
        ),
    ];

    final worker = await NavTerrainWorkerIsolate.spawn(
      trailPoints: trail,
      isCycling: false,
      localeCode: 'ro',
      demTileUrlTemplate: 'https://unconfigured.invalid/{z}/{x}/{y}.webp',
      cacheRootPath: tempCacheDir.path,
      demArchivePaths: const <String>[],
    );
    addTearDown(worker.dispose);

    const peaks = <PeakEntryModel>[
      PeakEntryModel(
        id: 11,
        name: 'Vf. Est',
        lat: 45.40,
        lon: 25.6280,
        ele: 1800,
        prominenceM: 400,
        kind: 'peak',
      ),
      PeakEntryModel(
        id: 12,
        name: 'Vf. Nord',
        lat: 45.49,
        lon: 25.50,
        ele: 1800,
        prominenceM: 400,
        kind: 'peak',
      ),
    ];

    final dem = DemTileGrid(customSampler: _flatSampler1000);
    final terrain = dem.terrainSnapshotAround(45.40, 25.50);
    final expected = computeHorizonPanorama(
      sample: terrain.sample,
      peaks: peaks,
      lat: 45.40,
      lon: 25.50,
      observerGroundEleM: 1000.0,
      localeCode: 'ro',
    );

    final workerPano = await worker.computePeakPanorama(
      terrain: terrain,
      peaks: peaks,
      lat: 45.40,
      lon: 25.50,
      observerGroundEleM: 1000.0,
      localeCode: 'ro',
    );

    expect(workerPano, isNotNull);
    expect(workerPano!.observerEleM, expected.observerEleM);
    expect(
      workerPano.visiblePeaks.map((p) => p.peak.id).toList(),
      expected.visiblePeaks.map((p) => p.peak.id).toList(),
    );
    expect(workerPano.farDeg, expected.farDeg);
  });
}

double? _flatSampler1000(double _, double _) => 1000.0;
