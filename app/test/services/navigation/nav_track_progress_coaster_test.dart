import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/util/navigation/cooperative_gps_fusion.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/gps_pace_coaster.dart';

// Synthetic trail: straight north from (45.0, 25.0), 21 points ~100 m apart.
Trail _trail() {
  final gpx = Gpx()
    ..trks = <Trk>[
      Trk(trksegs: <Trkseg>[
        Trkseg(trkpts: <Wpt>[
          for (var i = 0; i <= 20; i++) Wpt(lat: 45.0 + i * 0.0009, lon: 25.0, ele: 1000.0),
        ]),
      ]),
    ];
  return Trail.empty().copyWith(id: 'c6', name: 'A - B', expand: TrailExpand(gpx: gpx));
}

const _terrace = ml.Geographic(lat: 45.0045, lon: 25.0); // ~501 m along

class _Rig {
  _Rig({required this.steps, this.still}) {
    controller = NavTrackProgressController(
      isRecording: false,
      demGrid: DemTileGrid(),
      isActive: () => true,
      isFrozen: () => false,
      isOnline: () => false,
      isLiveConfigured: () => false,
      localeCode: () => 'ro',
      userAltitudeM: () => 1000.0,
      currentGeoFix: () => _terrace,
      lastInterpolatedPosition: () => null,
      onAnimateMarkerTo: (lat, lon, _) => markerMoves.add(ml.Geographic(lat: lat, lon: lon)),
      onPushOffTrailSource: (_) {},
      onPushOffTrailGeoJson: (_) {},
      onOffTrailAlert: (_, _) {},
      latestRawSelfFix: () => lastRaw,
      resolvePeerObservations: (_) => peers,
      recentSteps: steps,
      isUserStill: still,
      clock: () => now,
    );
    controller.initTrailNavigation(_trail(), isCycling: false, localDemArchives: const <String>[], spawnWorker: false);
  }

  final int? Function(Duration window)? steps;
  final bool Function()? still;
  late final NavTrackProgressController controller;
  DateTime now = DateTime.utc(2026, 11, 22, 12, 15);
  SelfGpsObservation? lastRaw;
  List<PeerGpsObservation> peers = const <PeerGpsObservation>[];
  final markerMoves = <ml.Geographic>[];

  int get nowMs => now.millisecondsSinceEpoch;

  void ownFix(ml.Geographic g, {double accuracy = 9.0}) {
    lastRaw = SelfGpsObservation(lat: g.lat, lon: g.lon, accuracy: accuracy, timestampMs: nowMs);
    controller.fuseIncomingFix(lastRaw!, rawAccuracy: accuracy, nowMs: nowMs);
    controller.handleNavMatchFix(
      geo.Position(
        latitude: g.lat, longitude: g.lon, timestamp: now, accuracy: accuracy, altitude: 1000.0,
        altitudeAccuracy: 3.0, heading: 0.0, headingAccuracy: 5.0, speed: 0.0, speedAccuracy: 0.3,
      ),
      g,
      effectiveAccuracy: accuracy,
      nowMs: nowMs,
    );
  }

  PeerGpsObservation peerAt(double northM) => PeerGpsObservation(
    memberId: 'peer-1',
    lat: _terrace.lat + northM / 111320.0,
    lon: _terrace.lon,
    accuracy: 6.0,
    updatedAtMs: nowMs - 1000,
  );

  void ticks(int n) {
    for (var i = 0; i < n; i++) {
      now = now.add(const Duration(seconds: 1));
      controller.onCoasterTick();
    }
  }
}

void main() {
  test('12:15 replay: still at the terrace, no fix for 5 min, peer 300 m away → dot stays, state good', () {
    final rig = _Rig(steps: (_) => 0);
    addTearDown(rig.controller.dispose);
    rig.peers = [rig.peerAt(5.0)]; // co-located when the last fix arrives
    rig.ownFix(_terrace, accuracy: 9.0);
    rig.markerMoves.clear();
    final stateBefore = rig.controller.gpsSignalState.value;

    rig.ticks(1);
    rig.peers = [rig.peerAt(300.0)];
    for (var i = 0; i < 299; i++) {
      rig.peers = [rig.peerAt(300.0)]; // fresh sample each second
      rig.ticks(1);
    }

    expect(rig.markerMoves, isEmpty);
    expect(rig.controller.gpsSignalState.value, stateBefore);
    expect(rig.controller.gpsSignalState.value, GpsSignalState.good);
    expect(rig.controller.lastMatchedAlongTrackM, closeTo(500.9, 30.0));
  });

  test('walking without fixes: coasting distance is capped by steps × 0.9 m', () {
    final rig = _Rig(steps: (_) => 10);
    addTearDown(rig.controller.dispose);
    rig.ownFix(_terrace);
    final anchorAlong = rig.controller.lastMatchedAlongTrackM!;
    rig.ticks(60);
    expect(rig.controller.gpsSignalState.value, GpsSignalState.coasting);
    expect(rig.markerMoves, isNotEmpty);
    final movedM = (rig.markerMoves.last.lat - _terrace.lat) * 111320.0;
    expect(movedM, lessThanOrEqualTo(10.0 * 0.9 + 1.0));
    expect(rig.controller.lastMatchedAlongTrackM!, lessThanOrEqualTo(anchorAlong + 9.0 + 3.0));
  });

  test('tether only after 30 s and only to the peer that was next to me', () {
    final rig = _Rig(steps: (_) => 12);
    addTearDown(rig.controller.dispose);
    rig.peers = [rig.peerAt(8.0)];
    rig.ownFix(_terrace);
    for (var i = 0; i < 10; i++) {
      rig.peers = [rig.peerAt(8.0 + i * 1.2)];
      rig.ticks(1);
    }
    expect(rig.controller.gpsSignalState.value, GpsSignalState.coasting, reason: '10 s: coast, not tether');
    for (var i = 10; i < 40; i++) {
      rig.peers = [rig.peerAt(8.0 + i * 1.2)];
      rig.ticks(1);
    }
    expect(rig.controller.gpsSignalState.value, GpsSignalState.cooperative, reason: '40 s, peer ~56 m ≤ 30 + 1.5×40');
  });

  test('a co-located peer that walked away is not a tether target', () {
    final rig = _Rig(steps: (_) => 12);
    addTearDown(rig.controller.dispose);
    rig.peers = [rig.peerAt(5.0)];
    rig.ownFix(_terrace);
    for (var i = 0; i < 40; i++) {
      rig.peers = [rig.peerAt(300.0)];
      rig.ticks(1);
    }
    expect(rig.controller.gpsSignalState.value, GpsSignalState.coasting);
  });

  test('no step counter: falls back to isUserStill', () {
    var still = true;
    final rig = _Rig(steps: (_) => null, still: () => still);
    addTearDown(rig.controller.dispose);
    rig.ownFix(_terrace);
    rig.markerMoves.clear();
    rig.ticks(60);
    expect(rig.markerMoves, isEmpty);
    still = false;
    rig.ticks(5);
    expect(rig.markerMoves, isNotEmpty);
    expect(rig.controller.gpsSignalState.value, GpsSignalState.coasting);
  });

  test('positionForReports: the raw own fix while ≤ 60 s old', () {
    final rig = _Rig(steps: (_) => 0);
    addTearDown(rig.controller.dispose);
    rig.ownFix(_terrace, accuracy: 9.0);
    rig.ticks(30);
    final p = rig.controller.positionForReports();
    expect(p, isNotNull);
    expect(p!.lat, _terrace.lat);
    expect(p.accuracy, 9.0);
    rig.ticks(31);
    expect(rig.controller.positionForReports(), isNull);
  });

  test('XDUP-15: confirmed off-trail suppresses coasting when GPS fixes stop', () {
    final rig = _Rig(steps: null, still: () => false);
    addTearDown(rig.controller.dispose);

    // 1. Start on-trail at _terrace (~501 m along).
    rig.ownFix(_terrace, accuracy: 8.0);
    expect(rig.controller.offTrailListenable.value, isNull);

    // 2. Step ~80 m East off-trail (0.0010 deg lon at 45°N) for 3 consecutive
    //    fixes so TrackPositionMatcher enters confirmed off-trail state.
    const offTrailPos = ml.Geographic(lat: 45.0045, lon: 25.0010);
    for (var i = 0; i < 3; i++) {
      rig.now = rig.now.add(const Duration(seconds: 2));
      rig.ownFix(offTrailPos, accuracy: 8.0);
    }
    expect(rig.controller.offTrailListenable.value, isNotNull);

    final alongBeforeOutage = rig.controller.lastMatchedAlongTrackM!;
    final liveBeforeOutage = rig.controller.liveTrackMeters.value;
    rig.markerMoves.clear();

    // 3. Stop GPS fixes and advance time by 30 s.
    rig.ticks(30);

    // Along-track progress must NOT slide forward while off-trail.
    expect(rig.controller.lastMatchedAlongTrackM, closeTo(alongBeforeOutage, 1e-6));
    expect(rig.controller.liveTrackMeters.value, liveBeforeOutage);
    expect(rig.markerMoves, isEmpty);
    expect(rig.controller.gpsSignalState.value, isNot(GpsSignalState.coasting));

    // 4. Returning on-trail re-enables coasting on a subsequent GPS dropout.
    rig.now = rig.now.add(const Duration(seconds: 2));
    rig.ownFix(_terrace, accuracy: 8.0);
    expect(rig.controller.offTrailListenable.value, isNull);
    final alongOnTrail = rig.controller.lastMatchedAlongTrackM!;
    rig.ticks(20);
    expect(rig.controller.gpsSignalState.value, GpsSignalState.coasting);
    expect(rig.controller.lastMatchedAlongTrackM!, greaterThan(alongOnTrail));
  });
}
