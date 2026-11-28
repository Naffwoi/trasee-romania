import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/navigation/route_reverse_banner.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/util/gpx/conversion.dart' show haversineMeters;
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/navigation/voice_cue_planner.dart';
import 'package:hiiko/util/navigation/wrong_direction_detector.dart';

const double _kMetersPerDegLat = 111320.0;

double _latForAlong(double alongM) => 45.0 + alongM / _kMetersPerDegLat;

geo.Position _makePos(
  double lat,
  double lon,
  DateTime time, {
  double heading = 0.0,
}) => geo.Position(
  latitude: lat,
  longitude: lon,
  timestamp: time,
  accuracy: 5.0,
  altitude: 1000.0,
  altitudeAccuracy: 3.0,
  heading: heading,
  headingAccuracy: 5.0,
  speed: 1.4,
  speedAccuracy: 0.3,
);

Widget _wrapWithApp(Widget child, {Locale locale = const Locale('ro')}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  group('WrongDirectionDetector', () {
    test('detects genuine reversal 1200->1182->1164->1150->1142->1135 with >=25m linear displacement', () {
      final detector = WrongDirectionDetector();
      var ts = DateTime.utc(2026, 11, 24, 10, 0, 0);

      WrongDirectionSnapshot eval(double alongM) {
        ts = ts.add(const Duration(seconds: 5));
        return detector.evaluate(
          alongTrackM: alongM,
          crossTrackM: 8.0,
          isOffTrail: false,
          userLat: _latForAlong(alongM),
          userLon: 25.0,
          timestamp: ts,
        );
      }

      // Anchor at 1200 m.
      final s0 = eval(1200.0);
      expect(s0.isWrongDirection, isFalse);
      expect(s0.consecutiveReverseFixes, 0);

      // 1182 m (-18 m): within 25 m hairpin guard radius -> does not increment.
      final s1 = eval(1182.0);
      expect(s1.isWrongDirection, isFalse);
      expect(s1.consecutiveReverseFixes, 0);

      // 1164 m (-36 m, >= 25 m): fix 1.
      final s2 = eval(1164.0);
      expect(s2.isWrongDirection, isFalse);
      expect(s2.consecutiveReverseFixes, 1);

      // 1150 m (-50 m): fix 2.
      final s3 = eval(1150.0);
      expect(s3.isWrongDirection, isFalse);
      expect(s3.consecutiveReverseFixes, 2);

      // 1142 m (-58 m): fix 3 (both count < 4 and reverse < 60m).
      final s4 = eval(1142.0);
      expect(s4.isWrongDirection, isFalse);
      expect(s4.consecutiveReverseFixes, 3);

      // 1135 m (-65 m): fix 4 and >= 60 m cumulative -> triggers!
      final s5 = eval(1135.0);
      expect(s5.isWrongDirection, isTrue);
      expect(s5.consecutiveReverseFixes, 4);
      expect(s5.cumulativeReverseMeters, closeTo(65.0, 0.01));
    });

    test('hairpin guard suppresses negative along-track projection within < 25m radius', () {
      final detector = WrongDirectionDetector();
      var ts = DateTime.utc(2026, 11, 24, 10, 0, 0);

      // Anchor at 1200 m.
      detector.evaluate(
        alongTrackM: 1200.0,
        crossTrackM: 5.0,
        isOffTrail: false,
        userLat: 45.01,
        userLon: 25.00,
        timestamp: ts,
      );

      // Multiple fixes jumping backwards -35 m in projection while user stays
      // within ~12 m of the hairpin apex.
      for (final along in [1190.0, 1180.0, 1172.0, 1165.0]) {
        ts = ts.add(const Duration(seconds: 4));
        final snap = detector.evaluate(
          alongTrackM: along,
          crossTrackM: 10.0,
          isOffTrail: false,
          userLat: 45.01 + 0.0001, // ~11.1 m from anchor
          userLon: 25.00,
          timestamp: ts,
        );
        expect(snap.isWrongDirection, isFalse);
        expect(snap.consecutiveReverseFixes, 0);
      }
    });

    test('pauses incrementing while off-trail', () {
      final detector = WrongDirectionDetector();
      var ts = DateTime.utc(2026, 11, 24, 10, 0, 0);

      detector.evaluate(
        alongTrackM: 1200.0,
        crossTrackM: 5.0,
        isOffTrail: false,
        userLat: _latForAlong(1200.0),
        userLon: 25.0,
        timestamp: ts,
      );

      for (final along in [1170.0, 1160.0]) {
        ts = ts.add(const Duration(seconds: 5));
        detector.evaluate(
          alongTrackM: along,
          crossTrackM: 5.0,
          isOffTrail: false,
          userLat: _latForAlong(along),
          userLon: 25.0,
          timestamp: ts,
        );
      }

      // Off-trail fixes should not increment counter or trigger alert.
      for (final along in [1150.0, 1140.0, 1130.0]) {
        ts = ts.add(const Duration(seconds: 5));
        final snap = detector.evaluate(
          alongTrackM: along,
          crossTrackM: 45.0,
          isOffTrail: true,
          userLat: _latForAlong(along),
          userLon: 25.0,
          timestamp: ts,
        );
        expect(snap.isWrongDirection, isFalse);
        expect(snap.consecutiveReverseFixes, 2);
      }
    });

    test('resets counter on positive progress and honors suppressForSession / cooldown / reset', () {
      final detector = WrongDirectionDetector();
      var ts = DateTime.utc(2026, 11, 24, 10, 0, 0);

      WrongDirectionSnapshot eval(double alongM, {Duration step = const Duration(seconds: 5)}) {
        ts = ts.add(step);
        return detector.evaluate(
          alongTrackM: alongM,
          crossTrackM: 5.0,
          isOffTrail: false,
          userLat: _latForAlong(alongM),
          userLon: 25.0,
          timestamp: ts,
        );
      }

      eval(1200.0);
      eval(1170.0);
      final twoBack = eval(1160.0);
      expect(twoBack.consecutiveReverseFixes, 2);

      // +15 m forward progress resets counter and anchor.
      final forward = eval(1175.0);
      expect(forward.consecutiveReverseFixes, 0);
      expect(forward.cumulativeReverseMeters, 0.0);
      expect(forward.isWrongDirection, isFalse);

      // Full reversal from new 1175 m anchor: 4 fixes >= 25m and >= 60m back.
      eval(1145.0);
      eval(1135.0);
      eval(1125.0);
      final triggered = eval(1110.0);
      expect(triggered.isWrongDirection, isTrue);
      expect(triggered.cumulativeReverseMeters, closeTo(65.0, 0.01));

      // Cooldown blocks re-triggering for 120 seconds.
      detector.markPrompted(ts);
      final withinCooldown = eval(1100.0, step: const Duration(seconds: 60));
      expect(withinCooldown.isWrongDirection, isFalse);
      final afterCooldown = eval(1090.0, step: const Duration(seconds: 65));
      expect(afterCooldown.isWrongDirection, isTrue);

      // suppressForSession silences remaining alerts until reset().
      detector.suppressForSession();
      expect(eval(1050.0).isWrongDirection, isFalse);

      detector.reset();
      eval(1050.0);
      eval(1020.0);
      eval(1010.0);
      eval(1000.0);
      expect(eval(985.0).isWrongDirection, isTrue);
    });
  });

  group('reverseActiveNavigationTrack', () {
    test('reverses segments, rtepts, waypoints distanceFromStart and maneuvers without mutating source', () {
      final p0 = Wpt(lat: 45.000, lon: 25.000, ele: 900.0);
      final p1 = Wpt(lat: 45.005, lon: 25.000, ele: 1000.0);
      final p2 = Wpt(lat: 45.010, lon: 25.000, ele: 1100.0);
      final p3 = Wpt(lat: 45.015, lon: 25.005, ele: 1200.0);

      final sourceGpx = Gpx()
        ..metadata = Metadata(name: 'Creasta Test', desc: 'Original')
        ..trks = <Trk>[
          Trk(
            name: 'Track 1',
            trksegs: <Trkseg>[
              Trkseg(trkpts: <Wpt>[p0, p1]),
              Trkseg(trkpts: <Wpt>[p2, p3]),
            ],
          ),
        ]
        ..rtes = <Rte>[
          Rte(
            name: 'Route 1',
            rtepts: <Wpt>[p0, p3],
          ),
        ];

      final totalDistM =
          haversineMeters(p0, p1) + haversineMeters(p1, p2) + haversineMeters(p2, p3);

      final now = DateTime.utc(2026, 11, 24, 9, 0);
      final waypoints = <Waypoint>[
        Waypoint(
          id: 'wp-early',
          name: 'Izvor',
          lat: p1.lat!,
          lon: p1.lon!,
          distanceFromStart: haversineMeters(p0, p1),
          created: now,
          updated: now,
        ),
        Waypoint(
          id: 'wp-late',
          name: 'Șa',
          lat: p2.lat!,
          lon: p2.lon!,
          distanceFromStart: haversineMeters(p0, p1) + haversineMeters(p1, p2),
          created: now,
          updated: now,
        ),
      ];

      final reversed = reverseActiveNavigationTrack(
        sourceGpx,
        waypoints,
        localeCode: 'ro',
      );

      // Source GPX stays completely untouched.
      expect(sourceGpx.trks.single.trksegs[0].trkpts.first.lat, 45.000);
      expect(sourceGpx.trks.single.trksegs[1].trkpts.last.lat, 45.015);

      // Reversed segments put seg2 reversed first, then seg1 reversed.
      expect(reversed.gpx.metadata?.name, 'Creasta Test');
      expect(reversed.gpx.trks.single.trksegs[0].trkpts.map((w) => w.lat), [45.015, 45.010]);
      expect(reversed.gpx.trks.single.trksegs[1].trkpts.map((w) => w.lat), [45.005, 45.000]);
      expect(reversed.gpx.rtes.single.rtepts.map((w) => w.lat), [45.015, 45.000]);

      // Waypoints recomputed (totalDist - oldDist) and sorted ascending.
      expect(reversed.waypoints.map((w) => w.id).toList(), ['wp-late', 'wp-early']);
      expect(
        reversed.waypoints[0].distanceFromStart,
        closeTo(totalDistM - waypoints[1].distanceFromStart!, 0.5),
      );
      expect(
        reversed.waypoints[1].distanceFromStart,
        closeTo(totalDistM - waypoints[0].distanceFromStart!, 0.5),
      );

      // Synthesized response runs from p3 back to p0.
      expect(reversed.response.shape.first[0], closeTo(45.015, 1e-6));
      expect(reversed.response.shape.last[0], closeTo(45.000, 1e-6));
      expect(reversed.response.maneuvers, isNotEmpty);
      expect(reversed.response.maneuvers.last.type, 4);
    });

    test('handles empty GPX and computes distanceFromStart when waypoint distance is null', () {
      final emptyResult = reverseActiveNavigationTrack(Gpx(), const <Waypoint>[]);
      expect(emptyResult.navPoints, isEmpty);
      expect(emptyResult.totalDistanceM, 0.0);
      expect(emptyResult.response.maneuvers, isEmpty);

      final p0 = Wpt(lat: 45.000, lon: 25.000, ele: 900.0);
      final p1 = Wpt(lat: 45.010, lon: 25.000, ele: 1000.0);
      final p2 = Wpt(lat: 45.020, lon: 25.000, ele: 1100.0);
      final gpx = Gpx()
        ..trks = <Trk>[
          Trk(
            trksegs: <Trkseg>[
              Trkseg(trkpts: <Wpt>[p0, p1, p2]),
            ],
          ),
        ];
      final now = DateTime.utc(2026, 11, 24, 9, 0);
      final wpNullDist = Waypoint(
        id: 'wp-null',
        name: 'Punct',
        lat: p2.lat!,
        lon: p2.lon!,
        distanceFromStart: null,
        created: now,
        updated: now,
      );
      final reversed = reverseActiveNavigationTrack(gpx, [wpNullDist]);
      // p2 is the new start (0 m from start on reversed track).
      expect(reversed.waypoints.single.distanceFromStart, closeTo(0.0, 1.0));
    });
  });

  group('VoiceCuePlanner wrongDirection', () {
    const enabledPrefs = SmartOutdoorPrefs(
      voiceCoachEnabled: true,
      voiceMinIntervalSeconds: 20,
    );

    const route = NavigateResponse(
      maneuvers: [
        NavigateManeuver(
          instruction: 'Start',
          length: 0.5,
          beginShapeIndex: 0,
          type: 1,
        ),
        NavigateManeuver(
          instruction: 'Virează la dreapta',
          length: 0.5,
          beginShapeIndex: 1,
          type: 10,
        ),
      ],
      shape: [],
    );

    test('emits priority 3 wrongDirection bypassing cooldown once per episode in RO and EN', () {
      final planner = VoiceCuePlanner(localeCode: 'ro');
      var now = DateTime.utc(2026, 11, 24, 10, 0, 0);

      // Trigger normal maneuver cue first to start 20s cooldown.
      final turnCue = planner.plan(
        alongTrackM: 360.0,
        response: route,
        prefs: enabledPrefs,
        now: now,
      );
      expect(turnCue.single.kind, VoiceCueKind.turnApproach);

      // 2s later (inside 20s cooldown), wrongDirection still fires immediately!
      now = now.add(const Duration(seconds: 2));
      final wrongCue = planner.plan(
        alongTrackM: 340.0,
        response: route,
        prefs: enabledPrefs,
        isWrongDirection: true,
        now: now,
      );
      expect(wrongCue, hasLength(1));
      expect(wrongCue.single.kind, VoiceCueKind.wrongDirection);
      expect(wrongCue.single.priority, 3);
      expect(wrongCue.single.spokenText, contains('sens invers'));

      // Repeated ticks in same episode do not duplicate.
      now = now.add(const Duration(seconds: 5));
      expect(
        planner.plan(
          alongTrackM: 330.0,
          response: route,
          prefs: enabledPrefs,
          isWrongDirection: true,
          now: now,
        ),
        isEmpty,
      );

      // Episode ends -> next reversal in EN speaks EN phrasing.
      now = now.add(const Duration(seconds: 25));
      planner.plan(
        alongTrackM: 350.0,
        response: route,
        prefs: enabledPrefs,
        isWrongDirection: false,
        now: now,
      );
      planner.setLocaleCode('en');
      now = now.add(const Duration(seconds: 5));
      final secondCue = planner.plan(
        alongTrackM: 290.0,
        response: route,
        prefs: enabledPrefs,
        isWrongDirection: true,
        now: now,
      );
      expect(secondCue, hasLength(1));
      expect(secondCue.single.kind, VoiceCueKind.wrongDirection);
      expect(secondCue.single.spokenText.toLowerCase(), contains('wrong direction'));
    });

    test('is silent when voiceCoachEnabled is false even when isWrongDirection is true', () {
      final planner = VoiceCuePlanner(localeCode: 'ro');
      final cues = planner.plan(
        alongTrackM: 300.0,
        response: route,
        prefs: const SmartOutdoorPrefs(voiceCoachEnabled: false),
        isWrongDirection: true,
        now: DateTime.utc(2026, 11, 24, 10, 0, 0),
      );
      expect(cues, isEmpty);
    });
  });

  group('RouteReverseBanner', () {
    testWidgets('displays localized strings, triggers callbacks, and meets 48px/320px accessibility', (
      tester,
    ) async {
      var reversedCount = 0;
      var keptCount = 0;

      await tester.pumpWidget(
        _wrapWithApp(
          RouteReverseBanner(
            cumulativeReverseMeters: 74.6,
            onReverse: () => reversedCount++,
            onKeep: () => keptCount++,
          ),
          locale: const Locale('ro'),
        ),
      );

      final l10nRo = lookupAppLocalizations(const Locale('ro'));
      expect(find.text(l10nRo.navWrongDirectionTitle), findsOneWidget);
      expect(find.text(l10nRo.navWrongDirectionBody(75)), findsOneWidget);
      expect(find.text(l10nRo.navWrongDirectionReverseAction), findsOneWidget);
      expect(find.text(l10nRo.navWrongDirectionKeepAction), findsOneWidget);

      final semanticsFinder = find.ancestor(
        of: find.byKey(const ValueKey('route-reverse-banner')),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      );
      expect(semanticsFinder, findsOneWidget);

      final reverseSize = tester.getSize(
        find.byKey(const ValueKey('route-reverse-accept')),
      );
      final keepSize = tester.getSize(
        find.byKey(const ValueKey('route-reverse-keep')),
      );
      expect(reverseSize.height, greaterThanOrEqualTo(48.0));
      expect(keepSize.height, greaterThanOrEqualTo(48.0));

      await tester.tap(find.byKey(const ValueKey('route-reverse-accept')));
      await tester.tap(find.byKey(const ValueKey('route-reverse-keep')));
      expect(reversedCount, 1);
      expect(keptCount, 1);

      // Fits cleanly at 320px width and 1.3x text scaling in English.
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.3),
          ),
          child: _wrapWithApp(
            RouteReverseBanner(
              cumulativeReverseMeters: 120.0,
              onReverse: () {},
              onKeep: () {},
            ),
            locale: const Locale('en'),
          ),
        ),
      );
      final l10nEn = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10nEn.navWrongDirectionTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('NavTrackProgressController wrong-direction integration', () {
    Trail buildLongNorthTrail() {
      final gpx = Gpx()
        ..trks = <Trk>[
          Trk(
            trksegs: <Trkseg>[
              Trkseg(
                trkpts: <Wpt>[
                  for (var i = 0; i <= 20; i++)
                    Wpt(
                      lat: 45.0 + (i * 100.0) / _kMetersPerDegLat,
                      lon: 25.0,
                      ele: 1000.0 + i * 5.0,
                    ),
                ],
              ),
            ],
          ),
        ];
      return Trail.empty().copyWith(
        id: 'trail-long',
        name: 'Long North Ridge',
        expand: TrailExpand(gpx: gpx),
      );
    }

    test('triggers wrongDirectionPrompt on real reverse travel and applyReversedTrack keeps rawBreadcrumb intact', () async {
      var now = DateTime.utc(2026, 11, 24, 11, 0, 0);
      ml.Geographic? currentFix;

      final ctrl = NavTrackProgressController(
        isRecording: false,
        demGrid: DemTileGrid(),
        isActive: () => true,
        isFrozen: () => false,
        isOnline: () => false,
        isLiveConfigured: () => false,
        localeCode: () => 'ro',
        userAltitudeM: () => 1050.0,
        currentGeoFix: () => currentFix,
        lastInterpolatedPosition: () => null,
        onAnimateMarkerTo: (_, _, _) {},
        onPushOffTrailSource: (_) {},
        onPushOffTrailGeoJson: (_) {},
        onOffTrailAlert: (_, _) {},
        clock: () => now,
      );
      addTearDown(ctrl.dispose);

      final trail = buildLongNorthTrail();
      ctrl.initTrailNavigation(
        trail,
        isCycling: false,
        localDemArchives: const <String>[],
        spawnWorker: false,
      );

      final rawBreadcrumb = <Wpt>[];

      void emitAlong(double alongM, {double heading = 0.0}) {
        now = now.add(const Duration(seconds: 7));
        final lat = _latForAlong(alongM);
        final fix = ml.Geographic(lat: lat, lon: 25.0);
        currentFix = fix;
        rawBreadcrumb.add(Wpt(lat: lat, lon: 25.0, time: now));
        ctrl.handleNavMatchFix(
          _makePos(lat, 25.0, now, heading: heading),
          fix,
          effectiveAccuracy: 5.0,
          nowMs: now.millisecondsSinceEpoch,
        );
      }

      // Walk forward north to 1200 m.
      emitAlong(1000.0, heading: 0.0);
      emitAlong(1200.0, heading: 0.0);
      expect(ctrl.wrongDirectionPrompt.value, isNull);

      // Walk backward south at ~10 m/fix (< RouteMapMatcher.backMarginMeters=15m).
      emitAlong(1190.0, heading: 180.0);
      emitAlong(1180.0, heading: 180.0);
      emitAlong(1170.0, heading: 180.0);
      emitAlong(1160.0, heading: 180.0);
      emitAlong(1150.0, heading: 180.0);
      expect(ctrl.wrongDirectionPrompt.value, isNull);

      emitAlong(1138.0, heading: 180.0);
      final prompt = ctrl.wrongDirectionPrompt.value;
      expect(prompt, isNotNull);
      expect(prompt!.isWrongDirection, isTrue);
      expect(prompt.cumulativeReverseMeters, closeTo(62.0, 5.0));

      final breadcrumbSnapshotBefore = List<Wpt>.of(rawBreadcrumb);

      // Reverse track cleanly.
      final reversed = reverseActiveNavigationTrack(
        trail.expand!.gpx!,
        const <Waypoint>[],
        localeCode: 'ro',
      );
      final applied = await ctrl.applyReversedTrack(reversed.navPoints);
      expect(applied, isTrue);
      expect(ctrl.wrongDirectionPrompt.value, isNull);

      // User at 1138m on a 2000m trail is now at ~862m along the reversed track (~1138m remaining).
      expect(ctrl.lastMatchedAlongTrackM, closeTo(862.0, 10.0));
      expect(ctrl.etaListenable.value?.remainingDistanceM, closeTo(1138.0, 10.0));

      // rawBreadcrumb is 100% untouched.
      expect(rawBreadcrumb.length, breadcrumbSnapshotBefore.length);
      for (var i = 0; i < rawBreadcrumb.length; i++) {
        expect(rawBreadcrumb[i].lat, breadcrumbSnapshotBefore[i].lat);
        expect(rawBreadcrumb[i].lon, breadcrumbSnapshotBefore[i].lon);
      }

      // Suppress for session stops future prompts even if reversing again on
      // the newly reversed track (heading north back toward 1210m).
      ctrl.suppressWrongDirectionForSession();
      emitAlong(1138.0, heading: 0.0);
      emitAlong(1148.0, heading: 0.0);
      emitAlong(1158.0, heading: 0.0);
      emitAlong(1168.0, heading: 0.0);
      emitAlong(1178.0, heading: 0.0);
      emitAlong(1190.0, heading: 0.0);
      emitAlong(1202.0, heading: 0.0);
      expect(ctrl.wrongDirectionPrompt.value, isNull);
    });

    test('clears wrongDirectionPrompt automatically when hiker resumes forward progress', () {
      var now = DateTime.utc(2026, 11, 24, 12, 0, 0);
      final ctrl = NavTrackProgressController(
        isRecording: false,
        demGrid: DemTileGrid(),
        isActive: () => true,
        isFrozen: () => false,
        isOnline: () => false,
        isLiveConfigured: () => false,
        localeCode: () => 'ro',
        userAltitudeM: () => 1050.0,
        currentGeoFix: () => null,
        lastInterpolatedPosition: () => null,
        onAnimateMarkerTo: (_, _, _) {},
        onPushOffTrailSource: (_) {},
        onPushOffTrailGeoJson: (_) {},
        onOffTrailAlert: (_, _) {},
        clock: () => now,
      );
      addTearDown(ctrl.dispose);

      ctrl.initTrailNavigation(
        buildLongNorthTrail(),
        isCycling: false,
        localDemArchives: const <String>[],
        spawnWorker: false,
      );

      void emitAlong(double alongM, {double heading = 0.0}) {
        now = now.add(const Duration(seconds: 7));
        final lat = _latForAlong(alongM);
        ctrl.handleNavMatchFix(
          _makePos(lat, 25.0, now, heading: heading),
          ml.Geographic(lat: lat, lon: 25.0),
          effectiveAccuracy: 5.0,
          nowMs: now.millisecondsSinceEpoch,
        );
      }

      emitAlong(1000.0, heading: 0.0);
      emitAlong(1200.0, heading: 0.0);
      for (final m in [1190.0, 1180.0, 1170.0, 1160.0, 1150.0, 1138.0]) {
        emitAlong(m, heading: 180.0);
      }
      expect(ctrl.wrongDirectionPrompt.value?.isWrongDirection, isTrue);

      // Hiker turns around and moves > +4m forward along the route -> clears banner.
      emitAlong(1148.0, heading: 0.0);
      expect(ctrl.wrongDirectionPrompt.value, isNull);
    });
  });
}
