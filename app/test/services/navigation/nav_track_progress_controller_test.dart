import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/navigation/off_trail_sheet.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/off_trail_alert_gate.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/off_trail_side.dart';

geo.Position _makePos({
  required double lat,
  required double lon,
  required DateTime time,
  double accuracy = 5.0,
  double ele = 1000.0,
}) {
  return geo.Position(
    latitude: lat,
    longitude: lon,
    timestamp: time,
    accuracy: accuracy,
    altitude: ele,
    altitudeAccuracy: 3.0,
    heading: 0.0,
    headingAccuracy: 5.0,
    speed: 1.4,
    speedAccuracy: 0.3,
  );
}

Trail _buildThreePointTrail() {
  final gpx = Gpx()
    ..trks = <Trk>[
      Trk(
        trksegs: <Trkseg>[
          Trkseg(
            trkpts: <Wpt>[
              Wpt(lat: 45.0000, lon: 25.0000, ele: 1000.0),
              Wpt(lat: 45.0010, lon: 25.0000, ele: 1010.0),
              Wpt(lat: 45.0020, lon: 25.0000, ele: 1020.0),
            ],
          ),
        ],
      ),
    ];
  return Trail.empty().copyWith(
    id: 'trail-3pt',
    name: 'Three Point Ridge',
    expand: TrailExpand(gpx: gpx),
  );
}

void main() {
  group('NavTrackProgressController', () {
    test('far preview (> 3 km from the trail) never escalates the off-trail gate', () {
      var now = DateTime.utc(2026, 11, 19, 9, 0, 0);
      final alerts = <OffTrailAlert>[];
      final ctrl = NavTrackProgressController(
        isRecording: false,
        demGrid: DemTileGrid(),
        isActive: () => true,
        isFrozen: () => false,
        isOnline: () => false,
        isLiveConfigured: () => false,
        localeCode: () => 'ro',
        userAltitudeM: () => 1005.0,
        currentGeoFix: () => const ml.Geographic(lat: 45.0010, lon: 25.05),
        lastInterpolatedPosition: () => null,
        onAnimateMarkerTo: (_, _, _) {},
        onPushOffTrailSource: (_) {},
        onPushOffTrailGeoJson: (_) {},
        onOffTrailAlert: (alert, _) => alerts.add(alert),
        clock: () => now,
      );
      addTearDown(ctrl.dispose);
      ctrl.initTrailNavigation(
        _buildThreePointTrail(),
        isCycling: false,
        localDemArchives: const <String>[],
        spawnWorker: false,
      );
      for (var i = 0; i < 12; i++) {
        now = now.add(const Duration(seconds: 10));
        final pos = _makePos(lat: 45.0010, lon: 25.05, time: now);
        ctrl.handleNavMatchFix(
          pos,
          const ml.Geographic(lat: 45.0010, lon: 25.05),
          effectiveAccuracy: pos.accuracy,
          nowMs: now.millisecondsSinceEpoch,
        );
      }
      expect(ctrl.farPreviewDistanceM.value, isNotNull);
      expect(alerts, isEmpty);
    });

    test(
      'fix sequence along a 3-point track updates along-track metres and raises the off-trail alert once',
      () {
        var now = DateTime.utc(2026, 11, 19, 9, 0, 0);
        final alerts = <({OffTrailAlert alert, double crossTrackM})>[];
        final pushedReroutes = <OffTrailRerouteResult?>[];

        final ctrl = NavTrackProgressController(
          isRecording: false,
          demGrid: DemTileGrid(),
          isActive: () => true,
          isFrozen: () => false,
          isOnline: () => false,
          isLiveConfigured: () => false,
          localeCode: () => 'ro',
          userAltitudeM: () => 1005.0,
          currentGeoFix: () => const ml.Geographic(lat: 45.0010, lon: 25.0010),
          lastInterpolatedPosition: () => null,
          onAnimateMarkerTo: (_, _, _) {},
          onPushOffTrailSource: pushedReroutes.add,
          onPushOffTrailGeoJson: (_) {},
          onOffTrailAlert: (alert, crossTrackM) {
            alerts.add((alert: alert, crossTrackM: crossTrackM));
          },
          clock: () => now,
        );
        addTearDown(ctrl.dispose);

        final trail = _buildThreePointTrail();
        ctrl.initTrailNavigation(
          trail,
          isCycling: false,
          localDemArchives: const <String>[],
          spawnWorker: false,
        );
        expect(ctrl.trackMatcher, isNotNull);
        expect(ctrl.navTrackPoints, hasLength(3));

        void emitFix(double lat, double lon, Duration step) {
          now = now.add(step);
          final pos = _makePos(lat: lat, lon: lon, time: now);
          final fix = ml.Geographic(lat: lat, lon: lon);
          ctrl.handleNavMatchFix(
            pos,
            fix,
            effectiveAccuracy: pos.accuracy,
            nowMs: now.millisecondsSinceEpoch,
          );
        }

        // 1. Progress along the 3-point track: 0 m -> ~55 m -> ~111 m.
        emitFix(45.0000, 25.0000, Duration.zero);
        final firstAlong = ctrl.liveTrackMeters.value!;
        expect(firstAlong, closeTo(0.0, 2.0));

        emitFix(45.0005, 25.0000, const Duration(seconds: 10));
        final midAlong = ctrl.liveTrackMeters.value!;
        expect(midAlong, greaterThan(45.0));
        expect(midAlong, lessThan(70.0));

        emitFix(45.0010, 25.0000, const Duration(seconds: 10));
        final midNodeAlong = ctrl.liveTrackMeters.value!;
        expect(midNodeAlong, greaterThan(100.0));
        expect(midNodeAlong, lessThan(125.0));
        expect(alerts, isEmpty);

        // 2. Step ~79 m East off-trail (0.0010 deg lon at 45°N).
        // Matcher confirms off-trail on the 3rd consecutive fix, starting the 30s dwell.
        emitFix(45.0010, 25.0010, const Duration(seconds: 5));
        emitFix(45.0010, 25.0010, const Duration(seconds: 1));
        emitFix(45.0010, 25.0010, const Duration(seconds: 1));
        expect(ctrl.offTrailListenable.value, isNotNull);
        expect(alerts, isEmpty, reason: '30s dwell has not elapsed yet');

        // 15s into dwell: still no alert.
        emitFix(45.0010, 25.0010, const Duration(seconds: 15));
        expect(alerts, isEmpty);

        // 31s into dwell: leftTrail alert fires ONCE.
        emitFix(45.0010, 25.0010, const Duration(seconds: 16));
        expect(alerts, hasLength(1));
        expect(alerts.single.alert, OffTrailAlert.leftTrail);
        expect(alerts.single.crossTrackM, greaterThan(60.0));

        // Subsequent off-trail fixes do NOT re-fire leftTrail.
        emitFix(45.0011, 25.0011, const Duration(seconds: 20));
        emitFix(45.0012, 25.0011, const Duration(seconds: 20));
        expect(
          alerts.where((a) => a.alert == OffTrailAlert.leftTrail),
          hasLength(1),
        );

        // 3. Rejoining the trail clears off-trail state and updates along-track metres.
        emitFix(45.0015, 25.0000, const Duration(seconds: 15));
        expect(ctrl.offTrailListenable.value, isNull);
        expect(ctrl.liveTrackMeters.value!, greaterThan(150.0));
        expect(alerts.last.alert, OffTrailAlert.backOnTrail);
      },
    );

    test(
      'setOffTrailSheetOpen computes backtrack + both terrain modes and resolves sideOfTrail',
      () {
        var now = DateTime.utc(2026, 11, 20, 10, 0, 0);
        final breadcrumb = <Wpt>[
          Wpt(lat: 45.0000, lon: 25.0000, ele: 1000),
          Wpt(lat: 45.0010, lon: 25.0000, ele: 1010),
          Wpt(lat: 45.0010, lon: 25.0005, ele: 1005),
          Wpt(lat: 45.0010, lon: 25.0010, ele: 1000),
        ];
        final sideEvents = <OffTrailSide>[];
        final candidatePushes = <({bool sheetOpen, OffTrailReturnChoice choice})>[];

        final ctrl = NavTrackProgressController(
          isRecording: false,
          demGrid: DemTileGrid(),
          isActive: () => true,
          isFrozen: () => false,
          isOnline: () => false,
          isLiveConfigured: () => false,
          localeCode: () => 'ro',
          userAltitudeM: () => 1000.0,
          currentGeoFix: () => const ml.Geographic(lat: 45.0010, lon: 25.0010),
          lastInterpolatedPosition: () => null,
          onAnimateMarkerTo: (_, _, _) {},
          onPushOffTrailSource: (_) {},
          onPushOffTrailGeoJson: (_) {},
          onPushOffTrailCandidates: ({
            required sheetOpen,
            required selectedChoice,
            backtrack,
            shortest,
            minClimb,
          }) {
            candidatePushes.add((sheetOpen: sheetOpen, choice: selectedChoice));
          },
          onOffTrailAlert: (_, _) {},
          onOffTrailAlertWithSide: (alert, _, side) {
            if (alert == OffTrailAlert.leftTrail) sideEvents.add(side);
          },
          resolveBreadcrumb: () => breadcrumb,
          clock: () => now,
        );
        addTearDown(ctrl.dispose);

        ctrl.initTrailNavigation(
          _buildThreePointTrail(),
          isCycling: false,
          localDemArchives: const <String>[],
          spawnWorker: false,
        );

        void emitFix(double lat, double lon, Duration step) {
          now = now.add(step);
          final pos = _makePos(lat: lat, lon: lon, time: now);
          ctrl.handleNavMatchFix(
            pos,
            ml.Geographic(lat: lat, lon: lon),
            effectiveAccuracy: pos.accuracy,
            nowMs: now.millisecondsSinceEpoch,
          );
        }

        emitFix(45.0010, 25.0000, Duration.zero);
        emitFix(45.0010, 25.0010, const Duration(seconds: 5));
        emitFix(45.0010, 25.0010, const Duration(seconds: 1));
        emitFix(45.0010, 25.0010, const Duration(seconds: 1));
        emitFix(45.0010, 25.0010, const Duration(seconds: 31));

        // East of a northbound trail -> trail is on the hiker's left.
        expect(sideEvents, <OffTrailSide>[OffTrailSide.left]);

        // Open sheet -> backtrack + shortest + minClimb all computed!
        ctrl.setOffTrailSheetOpen(true);
        final snap = ctrl.offTrailOptions.value;
        expect(snap.backtrack, isNotNull);
        expect(snap.shortest, isNotNull);
        expect(snap.minClimb, isNotNull);
        expect(candidatePushes.last.sheetOpen, isTrue);

        // Select minClimb and close sheet -> narrows to 1 chosen route.
        ctrl.selectOffTrailReturnChoice(OffTrailReturnChoice.minClimb);
        ctrl.setOffTrailSheetOpen(false);
        expect(candidatePushes.last.sheetOpen, isFalse);
        expect(candidatePushes.last.choice, OffTrailReturnChoice.minClimb);
      },
    );

    test(
      'NAV-01: progressListenable notifies strictly once per matched GPS fix with updated along-track and ETA',
      () {
        var now = DateTime.utc(2026, 11, 25, 10, 0, 0);
        final ctrl = NavTrackProgressController(
          isRecording: false,
          demGrid: DemTileGrid(),
          isActive: () => true,
          isFrozen: () => false,
          isOnline: () => false,
          isLiveConfigured: () => false,
          localeCode: () => 'ro',
          userAltitudeM: () => 1005.0,
          currentGeoFix: () => const ml.Geographic(lat: 45.0005, lon: 25.0000),
          lastInterpolatedPosition: () => null,
          onAnimateMarkerTo: (_, _, _) {},
          onPushOffTrailSource: (_) {},
          onPushOffTrailGeoJson: (_) {},
          onOffTrailAlert: (_, _) {},
          clock: () => now,
        );
        addTearDown(ctrl.dispose);

        ctrl.initTrailNavigation(
          _buildThreePointTrail(),
          isCycling: false,
          localDemArchives: const <String>[],
          spawnWorker: false,
        );

        var progressTicks = 0;
        double? observedAlong;
        double? observedRemaining;
        ctrl.progressListenable.addListener(() {
          progressTicks++;
          observedAlong = ctrl.lastMatchedAlongTrackM;
          observedRemaining = ctrl.etaListenable.value?.remainingDistanceM;
        });

        now = now.add(const Duration(seconds: 5));
        ctrl.handleNavMatchFix(
          _makePos(lat: 45.0005, lon: 25.0000, time: now),
          const ml.Geographic(lat: 45.0005, lon: 25.0000),
          effectiveAccuracy: 5.0,
          nowMs: now.millisecondsSinceEpoch,
        );

        expect(progressTicks, 1);
        expect(observedAlong, isNotNull);
        expect(observedAlong!, closeTo(55.6, 5.0));
        expect(observedRemaining, isNotNull);
        expect(observedRemaining!, lessThan(180.0));

        now = now.add(const Duration(seconds: 10));
        ctrl.handleNavMatchFix(
          _makePos(lat: 45.0010, lon: 25.0000, time: now),
          const ml.Geographic(lat: 45.0010, lon: 25.0000),
          effectiveAccuracy: 5.0,
          nowMs: now.millisecondsSinceEpoch,
        );

        expect(progressTicks, 2);
        expect(observedAlong!, closeTo(111.2, 5.0));
      },
    );
  });
}
