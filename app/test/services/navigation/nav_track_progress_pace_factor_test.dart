import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

Trail _gpxTrail() {
  final gpx = Gpx()
    ..trks = <Trk>[
      Trk(
        trksegs: <Trkseg>[
          Trkseg(
            trkpts: <Wpt>[
              for (var i = 0; i <= 20; i++)
                Wpt(
                  lat: 45.0 + i * 0.0009,
                  lon: 25.0,
                  ele: 1000.0 + i * 10.0,
                ),
            ],
          ),
        ],
      ),
    ];
  return Trail.empty().copyWith(
    id: 'trail-pace-a',
    name: 'Traseu Ritm',
    expand: TrailExpand(gpx: gpx),
  );
}

List<NavTrackPoint> _replacementRoute({double lon = 25.01}) {
  final out = <NavTrackPoint>[];
  var distM = 0.0;
  for (var i = 0; i <= 20; i++) {
    final g = ml.Geographic(lat: 45.0 + i * 0.0009, lon: lon);
    if (i > 0) {
      distM += ml.SphericalGreatCircle(out.last.geographic).distanceTo(g);
    }
    out.add(
      NavTrackPoint(
        lat: g.lat,
        lon: g.lon,
        ele: 1050.0 + i * 8.0,
        distanceM: distM,
        gradePct: 8.0,
      ),
    );
  }
  return out;
}

void main() {
  late Directory docsSlow;
  late Directory docsFast;

  setUp(() async {
    docsSlow = await Directory.systemTemp.createTemp('pace_factor_slow_');
    docsFast = await Directory.systemTemp.createTemp('pace_factor_fast_');
    ActiveRouteOverrideStore.debugResetProcessState();
  });

  tearDown(() async {
    if (await docsSlow.exists()) await docsSlow.delete(recursive: true);
    if (await docsFast.exists()) await docsFast.delete(recursive: true);
  });

  NavTrackProgressController buildController({
    required Directory docsDir,
    double Function()? resolveInitialPaceFactor,
  }) => NavTrackProgressController(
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
    resolveDocumentsDirPath: () async => docsDir.path,
    resolveInitialPaceFactor: resolveInitialPaceFactor,
    clock: () => DateTime.utc(2026, 11, 26, 10, 0),
  );

  test(
    'resolveInitialPaceFactor scales initial ETA (relaxed > fast) and survives replaceActiveRoute',
    () async {
      final trail = _gpxTrail();

      final slowController = buildController(
        docsDir: docsSlow,
        resolveInitialPaceFactor: () =>
            FitnessPaceLevel.relaxed.durationMultiplier,
      );
      addTearDown(slowController.dispose);

      final fastController = buildController(
        docsDir: docsFast,
        resolveInitialPaceFactor: () =>
            FitnessPaceLevel.fast.durationMultiplier,
      );
      addTearDown(fastController.dispose);

      slowController.initTrailNavigation(
        trail,
        isCycling: false,
        localDemArchives: const <String>[],
        spawnWorker: false,
      );
      fastController.initTrailNavigation(
        trail,
        isCycling: false,
        localDemArchives: const <String>[],
        spawnWorker: false,
      );
      await slowController.pendingRestore;
      await fastController.pendingRestore;

      final slowInitialEta = slowController.etaListenable.value;
      final fastInitialEta = fastController.etaListenable.value;
      expect(slowInitialEta, isNotNull);
      expect(fastInitialEta, isNotNull);
      expect(
        slowController.etaCalculator!.paceFactor,
        closeTo(FitnessPaceLevel.relaxed.durationMultiplier, 1e-6),
      );
      expect(
        fastController.etaCalculator!.paceFactor,
        closeTo(FitnessPaceLevel.fast.durationMultiplier, 1e-6),
      );
      expect(
        slowInitialEta!.remainingSeconds,
        greaterThan(fastInitialEta!.remainingSeconds),
      );

      // Must survive replaceActiveRoute (both alternatePath and switchTrail).
      final replacement = _replacementRoute();
      await slowController.replaceActiveRoute(
        replacement,
        reason: RouteReplaceReason.alternatePath,
      );
      await fastController.replaceActiveRoute(
        replacement,
        reason: RouteReplaceReason.alternatePath,
      );

      expect(
        slowController.etaCalculator!.paceFactor,
        closeTo(FitnessPaceLevel.relaxed.durationMultiplier, 1e-6),
      );
      expect(
        fastController.etaCalculator!.paceFactor,
        closeTo(FitnessPaceLevel.fast.durationMultiplier, 1e-6),
      );
      expect(
        slowController.etaListenable.value!.remainingSeconds,
        greaterThan(fastController.etaListenable.value!.remainingSeconds),
      );

      await slowController.replaceActiveRoute(
        _replacementRoute(lon: 25.02),
        reason: RouteReplaceReason.switchTrail,
        newTrailId: 'trail-pace-b',
        newTrailName: 'Traseu B',
      );
      expect(
        slowController.etaCalculator!.paceFactor,
        closeTo(FitnessPaceLevel.relaxed.durationMultiplier, 1e-6),
      );
    },
  );

  test(
    'explicit initialPaceFactor on initTrailNavigation overrides resolver',
    () async {
      final controller = buildController(
        docsDir: docsSlow,
        resolveInitialPaceFactor: () =>
            FitnessPaceLevel.fast.durationMultiplier,
      );
      addTearDown(controller.dispose);

      controller.initTrailNavigation(
        _gpxTrail(),
        isCycling: false,
        localDemArchives: const <String>[],
        spawnWorker: false,
        initialPaceFactor: FitnessPaceLevel.relaxed.durationMultiplier,
      );
      await controller.pendingRestore;

      expect(
        controller.etaCalculator!.paceFactor,
        closeTo(FitnessPaceLevel.relaxed.durationMultiplier, 1e-6),
      );
    },
  );
}
