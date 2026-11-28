import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/util/navigation/alternate_route_detector.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/path_change_state.dart';

// At 45°N: 0.0009° lat ≈ 100 m, 0.000636° lon ≈ 50 m.
const double _lat100m = 0.0009;
const double _lon50m = 0.000636;

Trail _lineTrail({
  required String id,
  required String name,
  required double lon,
  int steps = 20,
}) {
  final gpx = Gpx()
    ..trks = <Trk>[
      Trk(
        trksegs: <Trkseg>[
          Trkseg(
            trkpts: <Wpt>[
              for (var i = 0; i <= steps; i++)
                Wpt(lat: 45.0 + i * _lat100m, lon: lon, ele: 1000.0 + i * 5.0),
            ],
          ),
        ],
      ),
    ];
  return Trail.empty().copyWith(
    id: id,
    name: name,
    expand: TrailExpand(gpx: gpx),
  );
}

void main() {
  final activeTrail = _lineTrail(
    id: 'active-1',
    name: 'Predeal - Cabana Susai',
    lon: 25.0,
    steps: 20,
  );
  final otherTrail = _lineTrail(
    id: 'other-1',
    name: 'Predeal - Cabana Gârbova - Azuga',
    lon: 25.0 + _lon50m, // ~50 m east of active trail
    steps: 25,
  );
  final catalog = <Trail>[activeTrail, otherTrail];

  group('PathChangeStateMachine', () {
    test('exposes exact RD4-4 threshold constants', () {
      expect(PathChangeStateMachine.minCrossTrackToActiveM, 35.0);
      expect(PathChangeStateMachine.maxCrossTrackToOtherCatalogM, 25.0);
      expect(PathChangeStateMachine.minConsecutiveFixes, 3);
      expect(
        PathChangeStateMachine.minDwellDuration,
        const Duration(seconds: 30),
      );
      expect(
        PathChangeStateMachine.declineSnooze,
        AlternateRouteDetector.declineSnooze,
      );
      expect(
        PathChangeStateMachine.declineSnooze,
        const Duration(minutes: 15),
      );
    });

    test('stays onRoute when crossTrackToActiveM < 35 m', () {
      var now = DateTime.utc(2026, 11, 26, 10, 0);
      final sm = PathChangeStateMachine(clock: () => now);
      final onOtherPos = const ml.Geographic(lat: 45.0045, lon: 25.0 + _lon50m);

      for (var i = 0; i < 5; i++) {
        final snap = sm.observe(
          position: onOtherPos,
          crossTrackToActiveM: 34.9,
          activeTrailId: activeTrail.id,
          catalogTrails: catalog,
          remainingPlannedSec: 1200,
        );
        expect(snap.stage, PathChangeStage.onRoute);
        expect(snap.proposal, isNull);
        now = now.add(const Duration(seconds: 20));
      }
    });

    test('requires BOTH >= 3 fixes AND >= 30 s dwell before prompting', () {
      // Case A: 2 fixes over 40 s -> still maybeOtherPath.
      var nowA = DateTime.utc(2026, 11, 26, 10, 0);
      final smA = PathChangeStateMachine(clock: () => nowA);

      final f1 = smA.observe(
        position: const ml.Geographic(lat: 45.002, lon: 25.0 + _lon50m),
        crossTrackToActiveM: 50.0,
        activeTrailId: activeTrail.id,
        catalogTrails: catalog,
        remainingPlannedSec: 1200,
      );
      expect(f1.stage, PathChangeStage.maybeOtherPath);
      expect(f1.proposal, isNull);

      nowA = nowA.add(const Duration(seconds: 40));
      final f2 = smA.observe(
        position: const ml.Geographic(lat: 45.003, lon: 25.0 + _lon50m),
        crossTrackToActiveM: 50.0,
        activeTrailId: activeTrail.id,
        catalogTrails: catalog,
        remainingPlannedSec: 1200,
      );
      expect(f2.stage, PathChangeStage.maybeOtherPath);
      expect(f2.proposal, isNull);

      // Case B: 3 fixes over 29 s (< 30 s) -> still maybeOtherPath; 4th at 30 s -> prompt.
      var nowB = DateTime.utc(2026, 11, 26, 10, 0);
      final smB = PathChangeStateMachine(clock: () => nowB);

      smB.observe(
        position: const ml.Geographic(lat: 45.002, lon: 25.0 + _lon50m),
        crossTrackToActiveM: 35.0,
        activeTrailId: activeTrail.id,
        catalogTrails: catalog,
        remainingPlannedSec: 1200,
      );
      nowB = nowB.add(const Duration(seconds: 15));
      smB.observe(
        position: const ml.Geographic(lat: 45.003, lon: 25.0 + _lon50m),
        crossTrackToActiveM: 35.0,
        activeTrailId: activeTrail.id,
        catalogTrails: catalog,
        remainingPlannedSec: 1200,
      );
      nowB = nowB.add(const Duration(seconds: 14)); // total 29 s
      final underDwell = smB.observe(
        position: const ml.Geographic(lat: 45.004, lon: 25.0 + _lon50m),
        crossTrackToActiveM: 35.0,
        activeTrailId: activeTrail.id,
        catalogTrails: catalog,
        remainingPlannedSec: 1200,
      );
      expect(underDwell.stage, PathChangeStage.maybeOtherPath);
      expect(underDwell.proposal, isNull);

      nowB = nowB.add(const Duration(seconds: 1)); // total 30 s
      final prompted = smB.observe(
        position: const ml.Geographic(lat: 45.0045, lon: 25.0 + _lon50m),
        crossTrackToActiveM: 35.0,
        activeTrailId: activeTrail.id,
        catalogTrails: catalog,
        remainingPlannedSec: 1200,
      );
      expect(prompted.stage, PathChangeStage.prompt);
      final proposal = prompted.proposal;
      expect(proposal, isNotNull);
      expect(proposal!.trail.id, 'other-1');
      expect(proposal.destinationName, 'Azuga');
      expect(proposal.estimatedRemaining, greaterThan(Duration.zero));
      expect(proposal.extraMinutes, isA<int>());
      expect(proposal.previewPoints.length, greaterThanOrEqualTo(2));
    });

    test('acceptSwitch returns to onRoute', () {
      var now = DateTime.utc(2026, 11, 26, 10, 0);
      final sm = PathChangeStateMachine(clock: () => now);
      final pos = const ml.Geographic(lat: 45.0045, lon: 25.0 + _lon50m);

      for (var i = 0; i < 3; i++) {
        sm.observe(
          position: pos,
          crossTrackToActiveM: 50.0,
          activeTrailId: activeTrail.id,
          catalogTrails: catalog,
        );
        now = now.add(const Duration(seconds: 15));
      }
      expect(sm.snapshot.stage, PathChangeStage.prompt);

      sm.acceptSwitch();
      expect(sm.snapshot.stage, PathChangeStage.onRoute);
      expect(sm.snapshot.proposal, isNull);
    });

    test(
      'declineAndSnooze snoozes that trail for 15 min and returns onRoute even while walking on it',
      () {
        var now = DateTime.utc(2026, 11, 26, 10, 0);
        final sm = PathChangeStateMachine(clock: () => now);
        final pos = const ml.Geographic(lat: 45.0045, lon: 25.0 + _lon50m);

        // Trigger prompt.
        for (var i = 0; i < 3; i++) {
          sm.observe(
            position: pos,
            crossTrackToActiveM: 50.0,
            activeTrailId: activeTrail.id,
            catalogTrails: catalog,
          );
          if (i < 2) now = now.add(const Duration(seconds: 15));
        }
        expect(sm.snapshot.stage, PathChangeStage.prompt);

        // Decline at t = 10:00:30 -> snoozed until 10:15:30.
        sm.declineAndSnooze(otherTrail.id);
        expect(sm.snapshot.stage, PathChangeStage.onRoute);

        // Walk on otherTrail for 14 min 59 s -> always onRoute.
        for (var min = 1; min <= 14; min++) {
          now = now.add(const Duration(minutes: 1));
          final snap = sm.observe(
            position: pos,
            crossTrackToActiveM: 50.0,
            activeTrailId: activeTrail.id,
            catalogTrails: catalog,
          );
          expect(snap.stage, PathChangeStage.onRoute);
        }
        now = now.add(const Duration(seconds: 59));
        expect(
          sm.observe(
            position: pos,
            crossTrackToActiveM: 50.0,
            activeTrailId: activeTrail.id,
            catalogTrails: catalog,
          ).stage,
          PathChangeStage.onRoute,
        );

        // At 15 min elapsed -> snooze expired; 3 fixes + 30 s triggers prompt again.
        now = now.add(const Duration(seconds: 1));
        expect(
          sm.observe(
            position: pos,
            crossTrackToActiveM: 50.0,
            activeTrailId: activeTrail.id,
            catalogTrails: catalog,
          ).stage,
          PathChangeStage.maybeOtherPath,
        );
        now = now.add(const Duration(seconds: 15));
        expect(
          sm.observe(
            position: pos,
            crossTrackToActiveM: 50.0,
            activeTrailId: activeTrail.id,
            catalogTrails: catalog,
          ).stage,
          PathChangeStage.maybeOtherPath,
        );
        now = now.add(const Duration(seconds: 15));
        expect(
          sm.observe(
            position: pos,
            crossTrackToActiveM: 50.0,
            activeTrailId: activeTrail.id,
            catalogTrails: catalog,
          ).stage,
          PathChangeStage.prompt,
        );
      },
    );

    test(
      'returns onRoute when off active trail but not within 25 m of any catalog trail',
      () {
        var now = DateTime.utc(2026, 11, 26, 10, 0);
        final sm = PathChangeStateMachine(clock: () => now);
        // 150 m west of active trail (200 m west of otherTrail) -> not on any catalog trail.
        final offEverywhere = const ml.Geographic(
          lat: 45.0045,
          lon: 25.0 - 3 * _lon50m,
        );

        for (var i = 0; i < 4; i++) {
          final snap = sm.observe(
            position: offEverywhere,
            crossTrackToActiveM: 150.0,
            activeTrailId: activeTrail.id,
            catalogTrails: catalog,
          );
          expect(snap.stage, PathChangeStage.onRoute);
          expect(snap.proposal, isNull);
          now = now.add(const Duration(seconds: 15));
        }
      },
    );
  });

  group('NavTrackProgressController catalog path change wiring', () {
    late Directory docs;

    setUp(() async {
      docs = await Directory.systemTemp.createTemp('path_change_ctrl_');
      ActiveRouteOverrideStore.debugResetProcessState();
    });

    tearDown(() async {
      if (await docs.exists()) await docs.delete(recursive: true);
    });

    test(
      'exposes pathChangeState and wires observe/accept/decline helpers',
      () async {
        var now = DateTime.utc(2026, 11, 26, 10, 0);
        final controller = NavTrackProgressController(
          isRecording: false,
          demGrid: DemTileGrid(),
          isActive: () => true,
          isFrozen: () => false,
          isOnline: () => false,
          isLiveConfigured: () => false,
          localeCode: () => 'ro',
          userAltitudeM: () => 1000.0,
          currentGeoFix: () => null,
          lastInterpolatedPosition: () => null,
          onAnimateMarkerTo: (_, _, _) {},
          onPushOffTrailSource: (_) {},
          onPushOffTrailGeoJson: (_) {},
          onOffTrailAlert: (_, _) {},
          resolveDocumentsDirPath: () async => docs.path,
          clock: () => now,
        );
        addTearDown(controller.dispose);

        controller.initTrailNavigation(
          activeTrail,
          isCycling: false,
          localDemArchives: const <String>[],
          spawnWorker: false,
        );
        await controller.pendingRestore;

        expect(controller.pathChangeState.value.stage, PathChangeStage.onRoute);

        final posOnOther = const ml.Geographic(
          lat: 45.0045,
          lon: 25.0 + _lon50m,
        );
        controller.observeCatalogPathChange(
          position: posOnOther,
          catalogTrails: catalog,
          crossTrackToActiveM: 50.0,
        );
        expect(
          controller.pathChangeState.value.stage,
          PathChangeStage.maybeOtherPath,
        );

        now = now.add(const Duration(seconds: 15));
        controller.observeCatalogPathChange(
          position: posOnOther,
          catalogTrails: catalog,
          crossTrackToActiveM: 50.0,
        );
        expect(
          controller.pathChangeState.value.stage,
          PathChangeStage.maybeOtherPath,
        );

        now = now.add(const Duration(seconds: 15));
        controller.observeCatalogPathChange(
          position: posOnOther,
          catalogTrails: catalog,
          crossTrackToActiveM: 50.0,
        );
        expect(controller.pathChangeState.value.stage, PathChangeStage.prompt);
        expect(controller.pathChangeState.value.proposal?.trail.id, 'other-1');

        controller.declineCatalogPathChange('other-1');
        expect(controller.pathChangeState.value.stage, PathChangeStage.onRoute);

        // Still snoozed 5 minutes later.
        now = now.add(const Duration(minutes: 5));
        controller.observeCatalogPathChange(
          position: posOnOther,
          catalogTrails: catalog,
          crossTrackToActiveM: 50.0,
        );
        expect(controller.pathChangeState.value.stage, PathChangeStage.onRoute);

        // After snooze expires, prompt again and accept.
        now = now.add(const Duration(minutes: 11));
        for (var i = 0; i < 3; i++) {
          controller.observeCatalogPathChange(
            position: posOnOther,
            catalogTrails: catalog,
            crossTrackToActiveM: 50.0,
          );
          if (i < 2) now = now.add(const Duration(seconds: 15));
        }
        expect(controller.pathChangeState.value.stage, PathChangeStage.prompt);
        controller.acceptCatalogPathChange();
        expect(controller.pathChangeState.value.stage, PathChangeStage.onRoute);
      },
    );
  });
}
