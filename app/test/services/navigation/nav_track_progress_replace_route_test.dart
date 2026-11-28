import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/services/navigation/nav_map_sources_controller.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';
import 'package:hiiko/util/navigation/trail_switch_route.dart';

geo.Position _pos(double lat, double lon, DateTime t) => geo.Position(
  latitude: lat,
  longitude: lon,
  timestamp: t,
  accuracy: 5.0,
  altitude: 1000.0,
  altitudeAccuracy: 3.0,
  heading: 0.0,
  headingAccuracy: 5.0,
  speed: 1.4,
  speedAccuracy: 0.3,
);

Trail _gpxTrail() {
  final gpx = Gpx()
    ..trks = <Trk>[
      Trk(trksegs: <Trkseg>[
        Trkseg(trkpts: <Wpt>[
          for (var i = 0; i <= 10; i++) Wpt(lat: 45.0 + i * 0.0009, lon: 25.0, ele: 1000.0 + i),
        ]),
      ]),
    ];
  return Trail.empty().copyWith(
    id: 'trail-a',
    name: 'Start - Cabana Test - Capăt',
    expand: TrailExpand(gpx: gpx),
  );
}

List<NavTrackPoint> _route({double lon = 25.01, int count = 11}) {
  final out = <NavTrackPoint>[];
  var d = 0.0;
  for (var i = 0; i < count; i++) {
    final g = ml.Geographic(lat: 45.0 + i * 0.0009, lon: lon);
    if (i > 0) d += ml.SphericalGreatCircle(out.last.geographic).distanceTo(g);
    out.add(NavTrackPoint(lat: g.lat, lon: g.lon, ele: 1100.0, distanceM: d, gradePct: 0.0));
  }
  return out;
}

void main() {
  late Directory docs;
  late DateTime now;
  ml.Geographic? position;

  NavTrackProgressController build() => NavTrackProgressController(
    isRecording: false,
    demGrid: DemTileGrid(),
    isActive: () => true,
    isFrozen: () => false,
    isOnline: () => false,
    isLiveConfigured: () => false,
    localeCode: () => 'ro',
    userAltitudeM: () => 1000.0,
    currentGeoFix: () => position,
    lastInterpolatedPosition: () => null,
    onAnimateMarkerTo: (_, _, _) {},
    onPushOffTrailSource: (_) {},
    onPushOffTrailGeoJson: (_) {},
    onOffTrailAlert: (_, _) {},
    resolveDocumentsDirPath: () async => docs.path,
    clock: () => now,
  );

  Future<NavTrackProgressController> started() async {
    final c = build();
    c.initTrailNavigation(_gpxTrail(), isCycling: false, localDemArchives: const <String>[], spawnWorker: false);
    await c.pendingRestore;
    return c;
  }

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('route_override_');
    now = DateTime.utc(2026, 11, 22, 10);
    position = null;
    ActiveRouteOverrideStore.debugResetProcessState();
  });

  tearDown(() async {
    if (await docs.exists()) await docs.delete(recursive: true);
  });

  test('replaceActiveRoute rebuilds matcher, ETA and coaster and keeps the chart marker off', () async {
    final c = await started();
    addTearDown(c.dispose);
    final oldMatcher = c.trackMatcher;
    expect(c.navTrackPoints.length, 11);
    expect(c.activeRouteReplaced, isFalse);

    final route = _route();
    await c.replaceActiveRoute(route, reason: RouteReplaceReason.alternatePath);

    expect(c.activeRouteReplaced, isTrue);
    expect(c.navTrackPoints.first.lon, closeTo(25.01, 1e-9));
    expect(identical(c.trackMatcher, oldMatcher), isFalse);
    expect(c.etaCalculator!.totalDistanceM, closeTo(route.last.distanceM, 0.01));
    expect(c.activeRouteOverride.value!.length, 11);
    expect(c.liveTrackMeters.value, isNull);
    expect(c.offTrailListenable.value, isNull);
    expect(c.isOffTrailAlerting, isFalse);

    // A fix on the NEW route is on-trail and advances along it.
    now = now.add(const Duration(seconds: 5));
    final fix = const ml.Geographic(lat: 45.0045, lon: 25.01);
    c.handleNavMatchFix(_pos(fix.lat, fix.lon, now), fix, effectiveAccuracy: 5.0, nowMs: now.millisecondsSinceEpoch);
    expect(c.lastMatchedAlongTrackM, closeTo(500.9, 30.0));
    expect(c.lastCrossTrackMeters, lessThan(10.0));
    expect(c.liveTrackMeters.value, isNull);

    // A later style reload must not put the GPX route back.
    c.initTrailNavigation(_gpxTrail(), isCycling: false, localDemArchives: const <String>[], spawnWorker: false);
    expect(c.navTrackPoints.first.lon, closeTo(25.01, 1e-9));

    final file = File('${docs.path}/${ActiveRouteOverrideStore.fileName}');
    expect(file.existsSync(), isTrue);
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(json['reason'], 'alternatePath');
    expect((json['points'] as List).length, 11);
  });

  test('a resumed controller restores the saved route', () async {
    final first = await started();
    await first.replaceActiveRoute(_route(), reason: RouteReplaceReason.alternatePath);
    first.dispose();

    position = const ml.Geographic(lat: 45.0045, lon: 25.01);
    final second = await started();
    addTearDown(second.dispose);
    expect(second.activeRouteReplaced, isTrue);
    expect(second.navTrackPoints.first.lon, closeTo(25.01, 1e-9));
    expect(second.lastMatchedAlongTrackM, closeTo(500.9, 30.0));
  });

  test('switchTrail stores and restores the new trail id and name', () async {
    final first = await started();
    await first.replaceActiveRoute(
      _route(),
      reason: RouteReplaceReason.switchTrail,
      newTrailId: 'trail-b',
      newTrailName: 'Alt - Final',
    );
    expect(first.activeTrailId, 'trail-b');
    first.dispose();

    final second = await started();
    addTearDown(second.dispose);
    expect(second.activeTrailId, 'trail-b');
    expect(second.activeTrailName, 'Alt - Final');
  });

  test('switchTrail -> alternatePath -> restore keeps the switched trail id and name', () async {
    final first = await started();
    await first.replaceActiveRoute(
      _route(lon: 25.01),
      reason: RouteReplaceReason.switchTrail,
      newTrailId: 'trail-b',
      newTrailName: 'Alt - Final',
    );
    await first.replaceActiveRoute(
      _route(lon: 25.02),
      reason: RouteReplaceReason.alternatePath,
    );
    first.dispose();

    final file = File('${docs.path}/${ActiveRouteOverrideStore.fileName}');
    expect(file.existsSync(), isTrue);
    final raw = file.readAsStringSync();
    final json = jsonDecode(raw) as Map<String, dynamic>;
    expect(json['reason'], 'alternatePath');
    expect(json['trailId'], 'trail-b');
    expect(json['trailName'], 'Alt - Final');

    final parsed = parseSwitchedTrailOverride(raw);
    expect(parsed, isNotNull);
    expect(parsed!.trailId, 'trail-b');
    expect(parsed.trailName, 'Alt - Final');
    expect(parsed.hasTurnByTurnSteps, isFalse);

    final second = await started();
    expect(second.activeTrailId, 'trail-b');
    expect(second.activeTrailName, 'Alt - Final');
    expect(second.navTrackPoints.first.lon, closeTo(25.02, 1e-9));
    expect(second.lastReplaceReason, RouteReplaceReason.alternatePath);

    // Another alternatePath after restore still preserves the switched trail.
    await second.replaceActiveRoute(
      _route(lon: 25.03),
      reason: RouteReplaceReason.alternatePath,
    );
    second.dispose();

    final third = await started();
    addTearDown(third.dispose);
    expect(third.activeTrailId, 'trail-b');
    expect(third.activeTrailName, 'Alt - Final');
    expect(third.navTrackPoints.first.lon, closeTo(25.03, 1e-9));
  });

  test('a cleared session never restores (fresh navigation in the same process)', () async {
    final first = await started();
    await first.replaceActiveRoute(_route(), reason: RouteReplaceReason.alternatePath);
    first.dispose();

    var rowCleared = false;
    NavSessionPersistence(
      isRecording: false,
      trailId: 'trail-a',
      recordingCosting: null,
      sessionNavJson: null,
      saveSession: (_) => 1,
      clearSession: () => rowCleared = true,
      clearRouteOverride: () => ActiveRouteOverrideStore.markClearedAndDelete(docs.path),
    ).clear();
    expect(rowCleared, isTrue);

    final second = await started();
    addTearDown(second.dispose);
    expect(second.activeRouteReplaced, isFalse);
    expect(second.navTrackPoints.first.lon, closeTo(25.0, 1e-9));
    await ActiveRouteOverrideStore.debugPendingDelete;
    expect(File('${docs.path}/${ActiveRouteOverrideStore.fileName}').existsSync(), isFalse);
  });

  test('a route without 2 valid points changes nothing', () async {
    final c = await started();
    addTearDown(c.dispose);
    await c.replaceActiveRoute(
      const <NavTrackPoint>[
        NavTrackPoint(lat: double.nan, lon: 25.0, ele: 0, distanceM: 0, gradePct: 0),
        NavTrackPoint(lat: 45.0, lon: double.infinity, ele: 0, distanceM: 1, gradePct: 0),
      ],
      reason: RouteReplaceReason.alternatePath,
    );
    expect(c.activeRouteReplaced, isFalse);
    expect(c.navTrackPoints.length, 11);
  });

  test('activeRouteGeoJson writes [lon, lat] and an empty collection for null', () {
    final geo = jsonDecode(NavMapSourcesController.activeRouteGeoJson(_route(count: 2))) as Map<String, dynamic>;
    final coords = ((geo['features'] as List).single as Map)['geometry']['coordinates'] as List;
    expect(coords.first, <double>[25.01, 45.0]);
    final empty = jsonDecode(NavMapSourcesController.activeRouteGeoJson(null)) as Map<String, dynamic>;
    expect(empty['features'], isEmpty);
  });

  test('S0-5: learned pace factor survives alternatePath, switchTrail, and reverse', () async {
    final c = await started();
    addTearDown(c.dispose);

    // Walk slowly along the initial trail so EtaCalculator learns a slow pace (> 1.0).
    // Each step is ~100 m; at Tobler flat speed (~5 km/h = ~72 s / 100 m),
    // taking 140 s per 100 m teaches paceFactor well above 1.2.
    for (var i = 0; i <= 5; i++) {
      final fix = ml.Geographic(lat: 45.0 + i * 0.0009, lon: 25.0);
      position = fix;
      c.handleNavMatchFix(
        _pos(fix.lat, fix.lon, now),
        fix,
        effectiveAccuracy: 5.0,
        nowMs: now.millisecondsSinceEpoch,
      );
      now = now.add(const Duration(seconds: 140));
    }

    final learnedPace = c.etaCalculator!.paceFactor;
    expect(
      learnedPace,
      greaterThan(1.2),
      reason: 'precondition: slow hiker must have learned paceFactor > 1.2',
    );

    final altRoute = _route(lon: 25.01, count: 11);
    final baselineRemainingSec = EtaCalculator.fromPoints(
      altRoute,
      isCycling: false,
      initialPaceFactor: 1.0,
    ).compute(0.0, now: now).remainingSeconds;

    // 1. Reroute (alternatePath) must preserve learnedPace.
    await c.replaceActiveRoute(altRoute, reason: RouteReplaceReason.alternatePath);
    expect(c.etaCalculator!.paceFactor, closeTo(learnedPace, 1e-6));
    expect(c.etaListenable.value!.paceFactor, closeTo(learnedPace, 1e-6));
    expect(
      c.etaListenable.value!.remainingSeconds,
      greaterThan((baselineRemainingSec * 1.15).round()),
      reason: 'ETA must stay conservative rather than resetting to 1.0',
    );
    // Also verify solar forecast is recomputed with the preserved slow pace:
    // compute what the forecast WOULD be with paceFactor = learnedPace.
    final expectedForecast = computeTrailSolarForecast(
      points: c.navTrackPoints,
      etaCalc: EtaCalculator.fromPoints(
        c.navTrackPoints,
        isCycling: false,
        initialPaceFactor: learnedPace,
      ),
      dem: c.demGrid,
      alongTrackM: 0.0,
      now: now,
    );
    expect(
      c.solarForecastListenable.value?.status,
      expectedForecast.status,
      reason: 'sunset forecast must use the preserved pace ETA',
    );

    // 2. Trail switch (switchTrail) must also preserve learnedPace.
    await c.replaceActiveRoute(
      _route(lon: 25.02, count: 11),
      reason: RouteReplaceReason.switchTrail,
      newTrailId: 'trail-b',
      newTrailName: 'Trail B',
    );
    expect(c.etaCalculator!.paceFactor, closeTo(learnedPace, 1e-6));
    expect(c.etaListenable.value!.paceFactor, closeTo(learnedPace, 1e-6));

    // 3. Reversing the track must also preserve learnedPace.
    final reversed = _route(lon: 25.02, count: 11).reversed.toList();
    var cum = 0.0;
    final cleanReversed = <NavTrackPoint>[];
    for (var i = 0; i < reversed.length; i++) {
      if (i > 0) {
        cum += ml.SphericalGreatCircle(
          reversed[i - 1].geographic,
        ).distanceTo(reversed[i].geographic);
      }
      cleanReversed.add(
        NavTrackPoint(
          lat: reversed[i].lat,
          lon: reversed[i].lon,
          ele: reversed[i].ele,
          distanceM: cum,
          gradePct: 0.0,
        ),
      );
    }
    final ok = await c.applyReversedTrack(cleanReversed);
    expect(ok, isTrue);
    expect(c.etaCalculator!.paceFactor, closeTo(learnedPace, 1e-6));
  });
}
