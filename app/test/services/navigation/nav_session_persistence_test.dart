import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/entities/active_navigation_entity.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart';
import 'package:hiiko/util/geo/polyline.dart';

void main() {
  const emptyNavResponse = NavigateResponse(
    shape: <List<double>>[],
    maneuvers: <NavigateManeuver>[],
  );

  // C7: a saved maneuver index is validated against the route's maneuver
  // count, so the resume test needs a route that really has index 3.
  const fourManeuverResponse = NavigateResponse(
    shape: <List<double>>[
      [45.0, 25.0],
      [45.001, 25.0],
    ],
    maneuvers: <NavigateManeuver>[
      NavigateManeuver(instruction: 'a', length: 0.1, beginShapeIndex: 0),
      NavigateManeuver(instruction: 'b', length: 0.1, beginShapeIndex: 0),
      NavigateManeuver(instruction: 'c', length: 0.1, beginShapeIndex: 1),
      NavigateManeuver(instruction: 'd', length: 0.0, beginShapeIndex: 1),
    ],
  );

  group('NavResumeSeeds.decode', () {
    test('decodes polyline, elevations, timestamps, and stats defensively', () {
      final poly = PolylineUtil.encode(const [
        ml.Geographic(lat: 45.4457, lon: 25.4563),
        ml.Geographic(lat: 45.4460, lon: 25.4570),
      ]);
      final resume = ActiveNavigationEntity(
        obxId: 7,
        sessionType: ActiveSessionType.nav,
        trailId: 'trail-1',
        navResponseJson: '{"cached":true}',
        currentManeuverIndex: 3,
        breadcrumbPolyline: poly,
        elevations: [1420.5], // shorter than polyline -> second ele is null
        timestampsUtc: [1700000000000, 1700000010000],
        distanceMeters: 850.0,
        elevationGainMeters: 120.0,
        elevationLossMeters: 30.0,
        currentElapsedSeconds: 615,
        pausedAccumSeconds: 45,
        isPaused: true,
        updatedAtUtc: DateTime.utc(2026, 11, 19, 10, 0),
      );

      final seeds = NavResumeSeeds.decode(
        isRecording: false,
        response: fourManeuverResponse,
        resumeSession: resume,
      );

      expect(seeds.activeRowObxId, 7);
      expect(seeds.sessionNavJson, '{"cached":true}');
      expect(seeds.maneuverIndex, 3);
      expect(seeds.breadcrumb, hasLength(2));
      expect(seeds.breadcrumb![0].ele, 1420.5);
      expect(seeds.breadcrumb![1].ele, isNull);
      expect(seeds.statsSeed?.distanceMeters, 850.0);
      expect(seeds.statsSeed?.elapsed, const Duration(seconds: 615));
      expect(seeds.statsSeed?.pausedAccum, const Duration(seconds: 45));
      expect(seeds.statsSeed?.isPaused, isTrue);
    });

    test(
      'recording session keeps sessionNavJson null and preserves costing',
      () {
        final seeds = NavResumeSeeds.decode(
          isRecording: true,
          response: emptyNavResponse,
          freshRecordingCosting: 'bicycle',
        );
        expect(seeds.sessionNavJson, isNull);
        expect(seeds.recordingCosting, 'bicycle');
        expect(seeds.activeRowObxId, 0);
        expect(seeds.statsSeed, isNull);
      },
    );
  });

  group('NavSessionPersistence', () {
    test('dirty-check skips redundant saves and reuses obxId on updates', () {
      final saved = <ActiveNavigationEntity>[];
      var nextId = 42;
      final persistence = NavSessionPersistence(
        isRecording: false,
        trailId: 'bucegi-1',
        recordingCosting: null,
        sessionNavJson: '{}',
        saveSession: (entity) {
          saved.add(entity);
          return entity.obxId == 0 ? nextId++ : entity.obxId;
        },
        clearSession: () {},
        clock: () => DateTime.utc(2026, 11, 19, 12, 0),
      );
      addTearDown(persistence.dispose);

      final snap1 = NavPersistSnapshot(
        breadcrumb: [Wpt(lat: 45.5, lon: 25.5, ele: 1500)],
        currentManeuverIndex: 1,
        distanceMeters: 100,
        elevationGainMeters: 20,
        elevationLossMeters: 5,
        elapsedSeconds: 60,
        pausedAccumSeconds: 0,
        isPaused: false,
      );

      expect(persistence.persistNow(snap1, force: true), isTrue);
      expect(saved, hasLength(1));
      expect(saved.single.obxId, 0);
      expect(persistence.activeRowObxId, 42);

      // Identical snapshot without force -> zero disk I/O.
      expect(persistence.persistNow(snap1), isFalse);
      expect(saved, hasLength(1));

      // Pause toggle marks dirty -> updates existing obxId 42.
      final snap2 = NavPersistSnapshot(
        breadcrumb: snap1.breadcrumb,
        currentManeuverIndex: 1,
        distanceMeters: 100,
        elevationGainMeters: 20,
        elevationLossMeters: 5,
        elapsedSeconds: 60,
        pausedAccumSeconds: 0,
        isPaused: true,
      );
      expect(persistence.persistNow(snap2), isTrue);
      expect(saved, hasLength(2));
      expect(saved.last.obxId, 42);
      expect(saved.last.isPaused, isTrue);
    });

    test('clearAndStop cancels periodic timer before clearing session', () {
      final events = <String>[];
      final persistence = NavSessionPersistence(
        isRecording: true,
        trailId: '',
        recordingCosting: 'pedestrian',
        sessionNavJson: null,
        saveSession: (_) {
          events.add('save');
          return 1;
        },
        clearSession: () => events.add('clear'),
      );
      addTearDown(persistence.dispose);

      persistence.startPeriodic(
        const Duration(seconds: 10),
        () => const NavPersistSnapshot(
          breadcrumb: <Wpt>[],
          currentManeuverIndex: 0,
          distanceMeters: 0,
          elevationGainMeters: 0,
          elevationLossMeters: 0,
          elapsedSeconds: 1,
          pausedAccumSeconds: 0,
          isPaused: false,
        ),
      );
      expect(persistence.isTimerRunning, isTrue);

      persistence.clearAndStop();
      expect(persistence.isTimerRunning, isFalse);
      expect(events, ['clear']);
    });
  });
}
