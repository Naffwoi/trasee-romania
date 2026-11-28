import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/off_trail_alert_gate.dart';

class _FakeValhallaAdapter implements HttpClientAdapter {
  _FakeValhallaAdapter(this._handler);
  final Future<ResponseBody> Function(RequestOptions options) _handler;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) {
    calls++;
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

const double _east = 0.00508; // 400 m at 45°N

Trail _trail() {
  final gpx = Gpx()
    ..trks = <Trk>[
      Trk(trksegs: <Trkseg>[
        Trkseg(trkpts: <Wpt>[
          for (var i = 0; i <= 60; i++) Wpt(lat: 45.0 + i * 0.0009, lon: 25.0, ele: 1000.0),
        ]),
      ]),
    ];
  return Trail.empty().copyWith(id: 't1', name: 'Start - Cabana Test - Capăt', expand: TrailExpand(gpx: gpx));
}

String _parallelShape(double fromLat) => PolylineUtil.encode(<ml.Geographic>[
  for (var lat = fromLat; lat <= 45.054; lat += 0.0009) ml.Geographic(lat: lat, lon: 25.0 + _east),
  const ml.Geographic(lat: 45.054, lon: 25.0 + _east / 2),
  const ml.Geographic(lat: 45.054, lon: 25.0),
], precision: 6);

geo.Position _pos(double lat, double lon, DateTime t) => geo.Position(
  latitude: lat, longitude: lon, timestamp: t, accuracy: 5.0, altitude: 1000.0,
  altitudeAccuracy: 3.0, heading: 0.0, headingAccuracy: 5.0, speed: 1.3, speedAccuracy: 0.3,
);

void main() {
  late Directory docs;
  late DateTime now;
  late bool online;
  late _FakeValhallaAdapter adapter;
  late List<OffTrailAlert> alerts;
  ml.Geographic? lastFix;

  NavTrackProgressController build() {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.invalid/api/v1'))..httpClientAdapter = adapter;
    return NavTrackProgressController(
      isRecording: false,
      // An unresolvable tile host: DEM prefetches fail at once, no network.
      demGrid: DemTileGrid(
        tileUrlTemplate: 'https://unconfigured.invalid/{z}/{x}/{y}.webp',
        cacheRootProvider: () async => docs,
      ),
      isActive: () => true,
      isFrozen: () => false,
      isOnline: () => online,
      isLiveConfigured: () => true,
      localeCode: () => 'ro',
      userAltitudeM: () => 1000.0,
      currentGeoFix: () => lastFix,
      lastInterpolatedPosition: () => null,
      onAnimateMarkerTo: (_, _, _) {},
      onPushOffTrailSource: (_) {},
      onPushOffTrailGeoJson: (_) {},
      onOffTrailAlert: (a, _) => alerts.add(a),
      resolveDio: () => dio,
      resolveDocumentsDirPath: () async => docs.path,
      clock: () => now,
    );
  }

  Future<void> walkParallel(NavTrackProgressController c, {required int fixes, double startLat = 45.010}) async {
    for (var i = 0; i < fixes; i++) {
      final fix = ml.Geographic(lat: startLat + i * 0.000719, lon: 25.0 + _east);
      lastFix = fix;
      c.handleNavMatchFix(_pos(fix.lat, fix.lon, now), fix, effectiveAccuracy: 5.0, nowMs: now.millisecondsSinceEpoch);
      await c.pendingAlternateFetch;
      now = now.add(const Duration(seconds: 61));
    }
  }

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('route_switch_');
    now = DateTime.utc(2026, 11, 22, 10);
    online = true;
    alerts = <OffTrailAlert>[];
    lastFix = null;
    ActiveRouteOverrideStore.debugResetProcessState();
    adapter = _FakeValhallaAdapter((o) async {
      final body = o.data as Map<String, Object?>;
      final from = ((body['locations'] as List).first as Map)['lat'] as double;
      return ResponseBody.fromString(
        jsonEncode({'trip': {'legs': [{'shape': _parallelShape(from)}], 'summary': {'time': 3600}}}),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    });
  });

  tearDown(() async {
    if (await docs.exists()) await docs.delete(recursive: true);
  });

  Future<NavTrackProgressController> started() async {
    final c = build();
    c.initTrailNavigation(_trail(), isCycling: false, localDemArchives: const <String>[], spawnWorker: false);
    await c.pendingRestore;
    return c;
  }

  test('online: walking a parallel path towards the end offers „Schimbă ruta”', () async {
    final c = await started();
    addTearDown(c.dispose);
    await walkParallel(c, fixes: 6);
    final offer = c.routeSwitchOffer.value;
    expect(offer, isNotNull);
    expect(offer!.destinationName, 'Capăt');
    expect(offer.extraM, inInclusiveRange(200.0, 700.0));
    expect(adapter.calls, 1);

    // More fixes while the offer is shown → no new request.
    await walkParallel(c, fixes: 4, startLat: 45.0145);
    expect(adapter.calls, 1);

    await c.acceptRouteSwitch();
    expect(c.routeSwitchOffer.value, isNull);
    expect(c.activeRouteReplaced, isTrue);
    expect(c.navTrackPoints.first.lon, closeTo(25.0 + _east, 1e-5));
    expect(c.isOffTrailAlerting, isFalse);
  });

  test('declined: no new request for 15 min', () async {
    final c = await started();
    addTearDown(c.dispose);
    await walkParallel(c, fixes: 6);
    expect(c.routeSwitchOffer.value, isNotNull);
    c.declineRouteSwitch();
    expect(c.routeSwitchOffer.value, isNull);
    await walkParallel(c, fixes: 13, startLat: 45.0145); // 13 min 13 s
    expect(adapter.calls, 1);
  });

  test('offline: asks to stop alerts; „Da” mutes alerts for 30 min', () async {
    online = false;
    final c = await started();
    addTearDown(c.dispose);
    await walkParallel(c, fixes: 6);
    expect(adapter.calls, 0);
    expect(c.routeSwitchOfflineOffer.value?.destinationName, 'Capăt');

    c.acceptOfflineAlternate();
    expect(c.routeSwitchOfflineOffer.value, isNull);
    final before = alerts.length;
    await walkParallel(c, fixes: 20, startLat: 45.0145); // ~20 min, still off-trail
    expect(alerts.length, before, reason: 'no checkIn while muted');
  });

  test('an offer expires after 10 min', () async {
    final c = await started();
    addTearDown(c.dispose);
    await walkParallel(c, fixes: 6);
    expect(c.routeSwitchOffer.value, isNotNull);
    await walkParallel(c, fixes: 11, startLat: 45.0145);
    expect(c.routeSwitchOffer.value, isNull);
  });
}
