import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/navigation/nav_banner.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/routes/navigation_screen.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';

Trail _gpxTrail() {
  final gpx = Gpx()
    ..trks = <Trk>[
      Trk(
        trksegs: <Trkseg>[
          Trkseg(
            trkpts: <Wpt>[
              for (var i = 0; i <= 10; i++)
                Wpt(lat: 45.0 + i * 0.0009, lon: 25.0, ele: 1000.0 + i),
            ],
          ),
        ],
      ),
    ];
  return Trail.empty().copyWith(
    id: 'trail-a',
    name: 'Traseu A',
    expand: TrailExpand(gpx: gpx),
  );
}

List<NavTrackPoint> _route({double lon = 25.01}) {
  final out = <NavTrackPoint>[];
  var d = 0.0;
  for (var i = 0; i <= 10; i++) {
    final g = ml.Geographic(lat: 45.0 + i * 0.0009, lon: lon);
    if (i > 0) d += ml.SphericalGreatCircle(out.last.geographic).distanceTo(g);
    out.add(
      NavTrackPoint(
        lat: g.lat,
        lon: g.lon,
        ele: 1100.0,
        distanceM: d,
        gradePct: 0.0,
      ),
    );
  }
  return out;
}

Widget _bannerHost({required List<NavigateManeuver> maneuvers}) {
  return ProviderScope(
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ro'),
      home: Scaffold(
        body: NavBanner(
          maneuvers: maneuvers,
          currentIndex: 0,
          isArrived: false,
          unit: 'km',
          isRo: true,
          farPreviewDistanceListenable: ValueNotifier<double?>(null),
          offTrailListenable: ValueNotifier<OffTrailRerouteResult?>(null),
          headingListenable: ValueNotifier<double?>(null),
          fallbackHeading: null,
          hasSavableTrack: false,
          savingTrack: false,
          onSaveRecordedTrack: () {},
          onLeaveNavigation: () {},
        ),
      ),
    ),
  );
}

void main() {
  const baseManeuvers = <NavigateManeuver>[
    NavigateManeuver(
      instruction: 'Mergi pe Traseul A',
      length: 0.5,
      beginShapeIndex: 0,
    ),
  ];
  const switchedManeuvers = <NavigateManeuver>[
    NavigateManeuver(
      instruction: 'Mergi până la Traseul B',
      length: 0.8,
      beginShapeIndex: 0,
    ),
  ];
  const eta = EtaSnapshot(
    remainingDistanceM: 2500,
    remainingSeconds: 1800,
    arrivalTimeFormatted: '14:30',
    remainingAscentM: 120,
    remainingDescentM: 20,
    currentEleM: 1100,
    currentGradePct: 4.0,
    progressRatio: 0.3,
    nextPeak: null,
    paceFactor: 1.0,
  );

  late Directory docs;

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('nav_maneuvers_replace_');
    ActiveRouteOverrideStore.debugResetProcessState();
  });

  tearDown(() async {
    if (await docs.exists()) await docs.delete(recursive: true);
  });

  Future<NavTrackProgressController> started() async {
    final c = NavTrackProgressController(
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
    );
    c.initTrailNavigation(
      _gpxTrail(),
      isCycling: false,
      localDemArchives: const <String>[],
      spawnWorker: false,
    );
    await c.pendingRestore;
    return c;
  }

  testWidgets(
    'banner and lock-screen snapshot follow G3.2 across alternatePath and switchTrail',
    (tester) async {
      final c = (await tester.runAsync(started))!;
      addTearDown(c.dispose);

      // 1. No replacement: GPX maneuvers shown in banner and snapshot.
      final initialManeuvers = effectiveNavManeuvers(
        activeManeuvers: baseManeuvers,
        lastReplaceReason: c.lastReplaceReason,
      );
      expect(initialManeuvers, hasLength(1));
      await tester.pumpWidget(_bannerHost(maneuvers: initialManeuvers));
      await tester.pumpAndSettle();
      expect(find.text('Mergi pe Traseul A'), findsOneWidget);

      final initialSnap = buildNavLockSnapshot(
        activeManeuvers: baseManeuvers,
        lastReplaceReason: c.lastReplaceReason,
        currentIndex: 0,
        unit: 'km',
        eta: eta,
        sunsetHhMm: '18:00',
        isOffTrail: false,
        offTrailMeters: 0,
      );
      expect(initialSnap.instruction, 'Mergi pe Traseul A');
      expect(initialSnap.distanceLabel, isNotEmpty);

      // 2. alternatePath alone -> empty in banner and snapshot, keep ETA/distance.
      await tester.runAsync(
        () => c.replaceActiveRoute(
          _route(lon: 25.01),
          reason: RouteReplaceReason.alternatePath,
        ),
      );
      final altManeuvers = effectiveNavManeuvers(
        activeManeuvers: baseManeuvers,
        lastReplaceReason: c.lastReplaceReason,
      );
      expect(altManeuvers, isEmpty);
      await tester.pumpWidget(_bannerHost(maneuvers: altManeuvers));
      await tester.pumpAndSettle();
      expect(find.text('Mergi pe Traseul A'), findsNothing);

      final altSnap = buildNavLockSnapshot(
        activeManeuvers: baseManeuvers,
        lastReplaceReason: c.lastReplaceReason,
        currentIndex: 0,
        unit: 'km',
        eta: eta,
        sunsetHhMm: '18:00',
        isOffTrail: false,
        offTrailMeters: 0,
      );
      expect(altSnap.instruction, isEmpty);
      expect(altSnap.distanceLabel, isEmpty);
      expect(altSnap.remainingLabel, isNotEmpty);
      expect(altSnap.etaLabel, '14:30');

      // 3. switchTrail -> switched steps shown in banner and snapshot.
      await tester.runAsync(
        () => c.replaceActiveRoute(
          _route(lon: 25.02),
          reason: RouteReplaceReason.switchTrail,
          newTrailId: 'trail-b',
          newTrailName: 'Traseu B',
        ),
      );
      final switchManeuvers = effectiveNavManeuvers(
        activeManeuvers: switchedManeuvers,
        lastReplaceReason: c.lastReplaceReason,
      );
      expect(switchManeuvers, hasLength(1));
      await tester.pumpWidget(_bannerHost(maneuvers: switchManeuvers));
      await tester.pumpAndSettle();
      expect(find.text('Mergi până la Traseul B'), findsOneWidget);

      final switchSnap = buildNavLockSnapshot(
        activeManeuvers: switchedManeuvers,
        lastReplaceReason: c.lastReplaceReason,
        currentIndex: 0,
        unit: 'km',
        eta: eta,
        sunsetHhMm: '18:00',
        isOffTrail: false,
        offTrailMeters: 0,
      );
      expect(switchSnap.instruction, 'Mergi până la Traseul B');
      expect(switchSnap.distanceLabel, isNotEmpty);

      // 4. switchTrail -> alternatePath -> empty in banner and snapshot!
      await tester.runAsync(
        () => c.replaceActiveRoute(
          _route(lon: 25.03),
          reason: RouteReplaceReason.alternatePath,
        ),
      );
      final switchThenAltManeuvers = effectiveNavManeuvers(
        activeManeuvers: switchedManeuvers,
        lastReplaceReason: c.lastReplaceReason,
      );
      expect(switchThenAltManeuvers, isEmpty);
      await tester.pumpWidget(_bannerHost(maneuvers: switchThenAltManeuvers));
      await tester.pumpAndSettle();
      expect(find.text('Mergi până la Traseul B'), findsNothing);

      final switchThenAltSnap = buildNavLockSnapshot(
        activeManeuvers: switchedManeuvers,
        lastReplaceReason: c.lastReplaceReason,
        currentIndex: 0,
        unit: 'km',
        eta: eta,
        sunsetHhMm: '18:00',
        isOffTrail: false,
        offTrailMeters: 0,
      );
      expect(switchThenAltSnap.instruction, isEmpty);
      expect(switchThenAltSnap.distanceLabel, isEmpty);
      expect(switchThenAltSnap.remainingLabel, isNotEmpty);
      expect(switchThenAltSnap.etaLabel, '14:30');
    },
  );

  test('navigation_screen.dart wires both NavBanner and lock screen through G3.2 rule', () {
    final bannerSrc = File(
      'lib/components/navigation/nav_top_banners_overlay.dart',
    ).readAsStringSync();
    final lockSrc = File(
      'lib/services/navigation/nav_alerts_weather_coordinator.dart',
    ).readAsStringSync();
    expect(bannerSrc.contains('override != null &&'), isFalse);
    expect(lockSrc.contains('override != null &&'), isFalse);
    expect(bannerSrc.contains('effectiveNavManeuvers('), isTrue);
    expect(lockSrc.contains('buildNavLockSnapshot('), isTrue);
  });
}
