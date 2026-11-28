import 'dart:io';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/routes/multi_day_planner_screen.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/gpx/conversion.dart' show parseGpxSafely;
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/route/multi_day_plan_store.dart';
import 'package:hiiko/util/route/multi_day_stage_splitter.dart';
import 'package:xml/xml.dart';

typedef _TrackPt = ({double lat, double lon, double? ele});

const double _earthRadiusM = 6371000.0;

({double lat, double lon}) _offsetMeters(
  double lat,
  double lon,
  double northM,
  double eastM,
) {
  final dLat = (northM / _earthRadiusM) * (180.0 / math.pi);
  final dLon =
      (eastM / (_earthRadiusM * math.cos(lat * math.pi / 180.0))) *
      (180.0 / math.pi);
  return (lat: lat + dLat, lon: lon + dLon);
}

/// Builds a synthetic northbound track with `stepCount` equal steps of
/// `stepMeters`, using [eleAtIndex] for elevations.
List<_TrackPt> _buildTrack({
  required int stepCount,
  required double stepMeters,
  double startLat = 45.4000,
  double startLon = 25.5000,
  double Function(int index, double cumDistM)? eleAtIndex,
}) {
  final pts = <_TrackPt>[];
  for (var i = 0; i <= stepCount; i++) {
    final cumDistM = i * stepMeters;
    final pos = _offsetMeters(startLat, startLon, cumDistM, 0.0);
    pts.add((
      lat: pos.lat,
      lon: pos.lon,
      ele: eleAtIndex != null ? eleAtIndex(i, cumDistM) : 1000.0,
    ));
  }
  return pts;
}

Widget _wrapScreen(
  Widget child, {
  required MultiDayPlanStore planStore,
  Locale locale = const Locale('en'),
}) {
  return ProviderScope(
    overrides: [
      // ignore: scoped_providers_should_specify_dependencies
      unitProvider.overrideWithValue('metric'),
      multiDayPlanStoreProvider.overrideWithValue(planStore),
    ],
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      theme: ThemeData.light(
        useMaterial3: true,
      ).copyWith(extensions: const [OutdoorTokens.light()]),
      home: child,
    ),
  );
}

void main() {
  group('MultiDayStageSplitter DP (J2-3)', () {
    test(
      '4-day split on 60 km / +2400 m route produces 4 continuous balanced stages with zero gaps',
      () {
        // 120 steps of 500 m = 60,000 m; +20 m gain per step = +2,400 m D+
        final track = _buildTrack(
          stepCount: 120,
          stepMeters: 500.0,
          eleAtIndex: (i, _) => 600.0 + i * 20.0,
        );

        final itinerary = MultiDayStageSplitter.split(
          title: 'Fagaras Crest Traverse',
          trackPoints: track,
          request: const MultiDaySplitRequest(
            targetDays: 4,
            snapToHuts: false,
          ),
        );

        expect(itinerary.title, 'Fagaras Crest Traverse');
        expect(itinerary.stages, hasLength(4));
        expect(itinerary.totalDistanceM, closeTo(60000.0, 25.0));
        expect(itinerary.totalGainM, closeTo(2400.0, 1.0));

        var sumDist = 0.0;
        var sumGain = 0.0;
        for (var k = 0; k < itinerary.stages.length; k++) {
          final stage = itinerary.stages[k];
          expect(stage.dayNumber, k + 1);
          expect(stage.points.length, greaterThanOrEqualTo(2));

          final effort = stage.distanceM / 1000.0 + stage.elevationGainM / 100.0;
          expect(effort, inInclusiveRange(17.0, 25.0));

          if (k == 0) {
            expect(stage.startDistanceM, 0.0);
          } else {
            final prev = itinerary.stages[k - 1];
            expect(stage.startDistanceM, closeTo(prev.endDistanceM, 1e-6));
            // Shared split vertex connects stages seamlessly without skipping
            // or duplicating interior segments.
            expect(stage.points.first.lat, prev.points.last.lat);
            expect(stage.points.first.lon, prev.points.last.lon);
          }

          sumDist += stage.distanceM;
          sumGain += stage.elevationGainM;
        }

        expect(
          itinerary.stages.last.endDistanceM,
          closeTo(itinerary.totalDistanceM, 1e-6),
        );
        expect(sumDist, closeTo(itinerary.totalDistanceM, 1e-3));
        expect(sumGain, closeTo(itinerary.totalGainM, 1e-3));
      },
    );

    test(
      'smart hut snap chooses open hut at km 17.8 (300 m off trail) over blind km 20.0 on 40 km 2-day route',
      () {
        // Sparse 2 km vertices to also exercise <= 500 m resampling & exact hut
        // projection onto a segment.
        final track = _buildTrack(
          stepCount: 20,
          stepMeters: 2000.0,
          eleAtIndex: (_, _) => 1200.0,
        );

        final hutPos = _offsetMeters(track.first.lat, track.first.lon, 17800.0, 300.0);
        final openHut = StagePoiAnchor(
          id: 'hut-curmatura',
          name: 'Cabana Curmatura',
          lat: hutPos.lat,
          lon: hutPos.lon,
          isOpenHut: true,
          elevationM: 1470.0,
        );

        final snapped = MultiDayStageSplitter.split(
          title: 'Piatra Craiului Ridge',
          trackPoints: track,
          request: const MultiDaySplitRequest(
            targetDays: 2,
            snapToHuts: true,
            maxHutSnapDetourM: 1200.0,
          ),
          hutsAndShelters: [openHut],
        );

        expect(snapped.stages, hasLength(2));
        expect(snapped.stages[0].endDistanceM, closeTo(17800.0, 35.0));
        expect(snapped.stages[0].endAccommodation, isNotNull);
        expect(snapped.stages[0].endAccommodation!.id, 'hut-curmatura');
        expect(snapped.stages[0].endAccommodation!.name, 'Cabana Curmatura');

        // Turning snapToHuts off ignores the hut bonus and splits near km 20.0.
        final unsnapped = MultiDayStageSplitter.split(
          title: 'Piatra Craiului Ridge',
          trackPoints: track,
          request: const MultiDaySplitRequest(
            targetDays: 2,
            snapToHuts: false,
          ),
          hutsAndShelters: [openHut],
        );
        expect(unsnapped.stages[0].endDistanceM, closeTo(20000.0, 500.0));
        expect(unsnapped.stages[0].endAccommodation, isNull);
      },
    );

    test(
      'ignores closed huts and huts beyond maxHutSnapDetourM, while honoring waterBonus within 500 m',
      () {
        final track = _buildTrack(
          stepCount: 40,
          stepMeters: 1000.0,
          eleAtIndex: (_, _) => 1000.0,
        );

        final closedHutPos = _offsetMeters(track.first.lat, track.first.lon, 17800.0, 200.0);
        final farHutPos = _offsetMeters(track.first.lat, track.first.lon, 18200.0, 1500.0);
        final springPos = _offsetMeters(track.first.lat, track.first.lon, 19000.0, 250.0);

        final itinerary = MultiDayStageSplitter.split(
          title: 'Water Snap Check',
          trackPoints: track,
          request: const MultiDaySplitRequest(
            targetDays: 2,
            snapToHuts: true,
            maxHutSnapDetourM: 1200.0,
          ),
          hutsAndShelters: [
            StagePoiAnchor(
              id: 'closed-hut',
              name: 'Cabana Inchisa',
              lat: closedHutPos.lat,
              lon: closedHutPos.lon,
              isOpenHut: false,
              isShelter: false,
            ),
            StagePoiAnchor(
              id: 'far-hut',
              name: 'Cabana Departe',
              lat: farHutPos.lat,
              lon: farHutPos.lon,
              isOpenHut: true,
            ),
          ],
          waterPoints: [
            StagePoiAnchor(
              id: 'spring-1',
              name: 'Izvorul Rece',
              lat: springPos.lat,
              lon: springPos.lon,
              isWater: true,
            ),
          ],
        );

        expect(itinerary.stages[0].endAccommodation, isNull);
        expect(itinerary.stages[0].endDistanceM, closeTo(19000.0, 100.0));
      },
    );

    test(
      'DP avoids >1200 m D+ stage when a valid window alternative keeps one day <= 1200 m',
      () {
        // 30 km, +3000 m D+ split into 2 days: DP pushes 1200 m onto one day
        // and 1800 m onto the other rather than paying heavyClimbPenalty twice.
        final track = _buildTrack(
          stepCount: 60,
          stepMeters: 500.0,
          eleAtIndex: (i, _) => 600.0 + i * 50.0,
        );
        final itinerary = MultiDayStageSplitter.split(
          title: 'Climb Penalty Balance',
          trackPoints: track,
          request: const MultiDaySplitRequest(targetDays: 2),
        );
        expect(itinerary.stages, hasLength(2));
        expect(
          itinerary.stages.where((s) => !s.hasDailyClimbWarning),
          hasLength(1),
        );
        expect(
          itinerary.stages.where((s) => s.hasDailyClimbWarning),
          hasLength(1),
        );
      },
    );

    test(
      'sets hasDailyClimbWarning when stage gain > 1200 m and hasSunsetRisk when stage exceeds ridge sunset',
      () {
        // 40 km, +3600 m D+ split into 2 days -> each day ~20 km / +1800 m D+
        // (> 1200 m climb warning, ~7.4h moving time -> finishes ~15:25 UTC > ~14:35 UTC Dec sunset).
        final steepTrack = _buildTrack(
          stepCount: 80,
          stepMeters: 500.0,
          eleAtIndex: (i, _) => 600.0 + i * 45.0,
        );

        // Western high mountain wall forces early ridge shade in RidgeSunsetCalculator.
        final shadedDem = DemTileGrid(
          customSampler: (lat, lon) => lon < 25.478 ? 4800.0 : 1150.0,
        );

        final riskyItinerary = MultiDayStageSplitter.split(
          title: 'Winter Alpine Traverse',
          trackPoints: steepTrack,
          request: MultiDaySplitRequest(
            targetDays: 2,
            departureDate: DateTime.utc(2026, 12, 15, 8, 0),
          ),
          sunsetCalculator: RidgeSunsetCalculator(dem: shadedDem),
        );

        expect(riskyItinerary.stages, hasLength(2));
        expect(riskyItinerary.stages[0].elevationGainM, greaterThan(1200.0));
        expect(riskyItinerary.stages[0].hasDailyClimbWarning, isTrue);
        expect(riskyItinerary.stages[0].hasSunsetRisk, isTrue);
        expect(riskyItinerary.stages[0].sunsetTimeFormatted, isNotNull);

        // Short gentle summer stage starting at 08:00 UTC has neither warning.
        final easyTrack = _buildTrack(
          stepCount: 20,
          stepMeters: 500.0,
          eleAtIndex: (i, _) => 900.0 + i * 10.0,
        );
        final safeItinerary = MultiDayStageSplitter.split(
          title: 'Easy Summer Walk',
          trackPoints: easyTrack,
          request: MultiDaySplitRequest(
            targetDays: 2,
            departureDate: DateTime.utc(2026, 7, 15, 8, 0),
          ),
        );
        expect(safeItinerary.stages[0].hasDailyClimbWarning, isFalse);
        expect(safeItinerary.stages[0].hasSunsetRisk, isFalse);
      },
    );

    test(
      'FitnessPaceLevel.relaxed produces more days in hours/day mode than FitnessPaceLevel.fast',
      () {
        // 42 km + 1500 m D+ => E_total = 57.0
        // targetHoursPerDay = 6.0:
        //   relaxed (1.28x): capacity = 21.09 => ceil(57 / 21.09) = 3 days
        //   fast    (0.88x): capacity = 30.68 => ceil(57 / 30.68) = 2 days
        final track = _buildTrack(
          stepCount: 84,
          stepMeters: 500.0,
          eleAtIndex: (i, _) => 500.0 + (1500.0 * i / 84.0),
        );

        final relaxedPlan = MultiDayStageSplitter.split(
          title: 'Retezat Circuit',
          trackPoints: track,
          request: const MultiDaySplitRequest(
            targetDays: null,
            targetHoursPerDay: 6.0,
            fitnessPace: FitnessPaceLevel.relaxed,
          ),
        );
        final fastPlan = MultiDayStageSplitter.split(
          title: 'Retezat Circuit',
          trackPoints: track,
          request: const MultiDaySplitRequest(
            targetDays: null,
            targetHoursPerDay: 6.0,
            fitnessPace: FitnessPaceLevel.fast,
          ),
        );

        expect(relaxedPlan.stages.length, greaterThan(fastPlan.stages.length));
        expect(relaxedPlan.stages.length, 3);
        expect(fastPlan.stages.length, 2);
        expect(
          relaxedPlan.totalDurationSeconds,
          greaterThan(fastPlan.totalDurationSeconds),
        );
      },
    );

    test(
      'buildStageGpx produces valid GPX 1.1 XML with trackpoints and accommodation waypoint',
      () {
        final track = _buildTrack(
          stepCount: 20,
          stepMeters: 1000.0,
          eleAtIndex: (i, _) => 1000.0 + i * 25.0,
        );
        final hut = StagePoiAnchor(
          id: 'hut-1',
          name: 'Cabana\x00 Podragu',
          lat: track[10].lat,
          lon: track[10].lon,
          isOpenHut: true,
          elevationM: 2136.0,
        );

        final itinerary = MultiDayStageSplitter.split(
          title: 'Fagaras',
          trackPoints: track,
          request: const MultiDaySplitRequest(targetDays: 2),
          hutsAndShelters: [hut],
        );

        final xml = MultiDayStageSplitter.buildStageGpx(
          itinerary.stages.first,
          'Fagaras - Day 1',
        );
        final doc = XmlDocument.parse(xml);
        expect(doc.rootElement.name.local, 'gpx');
        expect(doc.rootElement.getAttribute('version'), '1.1');

        final parsed = parseGpxSafely(xml);
        expect(parsed.trks, hasLength(1));
        expect(parsed.trks.single.name, 'Fagaras - Day 1');
        expect(
          parsed.trks.single.trksegs.single.trkpts.length,
          itinerary.stages.first.points.length,
        );
        expect(parsed.wpts, hasLength(1));
        expect(parsed.wpts.single.sym, 'Lodge');
        expect(parsed.wpts.single.name, 'Cabana Podragu');
      },
    );

    test(
      'extractTrackPointsFromSegments interpolates sparse elevationProfile onto dense polyline',
      () {
        final poly = [
          for (var i = 0; i <= 4; i++)
            Geographic(
              lat: _offsetMeters(45.4, 25.5, i * 250.0, 0.0).lat,
              lon: 25.5,
            ),
        ];
        final segment = RouteSegment(
          beforeAnchorId: 'a1',
          afterAnchorId: 'a2',
          polyline: poly,
          state: SegmentState.routed,
          elevationProfile: [poly.first, poly.last],
          elevations: const [1000.0, 1400.0],
        );

        final extracted = MultiDayStageSplitter.extractTrackPointsFromSegments([
          segment,
        ]);
        expect(extracted, hasLength(5));
        expect(extracted.first.ele, closeTo(1000.0, 1e-6));
        expect(extracted[2].ele, closeTo(1200.0, 2.0));
        expect(extracted.last.ele, closeTo(1400.0, 1e-6));
      },
    );
  });

  group('MultiDayPlanStore atomic persistence', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('multi_day_plan_store_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      'saves, loads, updates, and deletes itineraries atomically without .tmp leftovers',
      () async {
        final store = MultiDayPlanStore(directory: () async => tempDir);
        expect(await store.loadAll(), isEmpty);

        final track = _buildTrack(
          stepCount: 40,
          stepMeters: 1000.0,
          eleAtIndex: (i, _) => 800.0 + i * 35.0,
        );
        final hut = StagePoiAnchor(
          id: 'hut-store',
          name: 'Cabana Balea',
          lat: track[20].lat,
          lon: track[20].lon,
          isOpenHut: true,
          elevationM: 2034.0,
        );
        final planA = MultiDayStageSplitter.split(
          title: 'Plan A',
          trackPoints: track,
          request: const MultiDaySplitRequest(targetDays: 2),
          hutsAndShelters: [hut],
        );
        final planB = MultiDayStageSplitter.split(
          title: 'Plan B',
          trackPoints: track,
          request: const MultiDaySplitRequest(targetDays: 3),
        );

        await store.save(planA);
        await store.save(planB);

        final tmpFile = File('${tempDir.path}/${MultiDayPlanStore.fileName}.tmp');
        expect(await tmpFile.exists(), isFalse);

        final loaded = await store.loadAll();
        expect(loaded, hasLength(2));
        expect(loaded.map((e) => e.id), containsAll([planA.id, planB.id]));

        final loadedA = loaded.firstWhere((e) => e.id == planA.id);
        expect(loadedA.title, 'Plan A');
        expect(loadedA.stages, hasLength(2));
        expect(loadedA.stages[0].endAccommodation?.name, 'Cabana Balea');
        expect(
          loadedA.stages[0].points.length,
          planA.stages[0].points.length,
        );

        // Overwrite existing plan by id.
        final updatedA = MultiDayItinerary(
          id: planA.id,
          title: 'Plan A Updated',
          stages: planA.stages,
          totalDistanceM: planA.totalDistanceM,
          totalGainM: planA.totalGainM,
          totalLossM: planA.totalLossM,
          totalDurationSeconds: planA.totalDurationSeconds,
        );
        await store.save(updatedA);
        final afterUpdate = await store.loadAll();
        expect(afterUpdate, hasLength(2));
        expect(
          afterUpdate.firstWhere((e) => e.id == planA.id).title,
          'Plan A Updated',
        );

        // Delete planA.
        await store.delete(planA.id);
        final afterDelete = await store.loadAll();
        expect(afterDelete, hasLength(1));
        expect(afterDelete.single.id, planB.id);
      },
    );

    test('corrupt or empty JSON gracefully falls back to empty list', () async {
      final store = MultiDayPlanStore(directory: () async => tempDir);
      final file = File('${tempDir.path}/${MultiDayPlanStore.fileName}');

      await file.writeAsString('');
      expect(await store.loadAll(), isEmpty);

      await file.writeAsString('{broken json:');
      expect(await store.loadAll(), isEmpty);

      await file.writeAsString('{"not": "a list"}');
      expect(await store.loadAll(), isEmpty);

      await file.writeAsString('"string"');
      expect(await store.loadAll(), isEmpty);
    });
  });

  group('MultiDayPlannerScreen widget', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('multi_day_screen_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'renders controls, tabs, stage cards with climb/hut/sparkline, and exports GPX bundle',
      (tester) async {
        final store = MultiDayPlanStore(directory: () async => tempDir);
        // 20 km + 3400 m D+ (E_total = 54.0 -> 2 days @ 6h/day, both >1200 m D+).
        final track = _buildTrack(
          stepCount: 40,
          stepMeters: 500.0,
          eleAtIndex: (i, _) => 500.0 + i * 85.0,
        );
        final polyline = [
          for (final pt in track) Geographic(lat: pt.lat, lon: pt.lon),
        ];
        final elevations = [for (final pt in track) pt.ele!];
        final segment = RouteSegment(
          beforeAnchorId: 'a1',
          afterAnchorId: 'a2',
          polyline: polyline,
          state: SegmentState.routed,
          elevationProfile: polyline,
          elevations: elevations,
        );
        final hut = StagePoiAnchor(
          id: 'hut-widget',
          name: 'Cabana Malaiesti',
          lat: track[20].lat,
          lon: track[20].lon,
          isOpenHut: true,
          elevationM: 1720.0,
        );

        final sharedPaths = <String>[];
        String? sharedSubject;

        await tester.pumpWidget(
          _wrapScreen(
            planStore: store,
            MultiDayPlannerScreen(
              seed: MultiDayItinerarySeed(
                title: 'Bucegi Traverse',
                segments: [segment],
                fitnessPace: FitnessPaceLevel.moderate,
                departureDate: DateTime.utc(2026, 7, 20, 8, 0),
                hutsAndShelters: [hut],
              ),
              tempDirectory: () async => tempDir,
              onShareFiles: (paths, {subject}) async {
                sharedPaths.addAll(paths);
                sharedSubject = subject;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Multi-day itinerary'), findsOneWidget);
        expect(find.text('Snap stages to huts & shelters'), findsOneWidget);
        expect(find.widgetWithText(Tab, 'Summary'), findsOneWidget);
        expect(find.widgetWithText(Tab, 'Day 1'), findsOneWidget);
        expect(find.widgetWithText(Tab, 'Day 2'), findsOneWidget);

        // Summary shows accommodation badge & climb warning indicator.
        expect(find.textContaining('Cabana Malaiesti'), findsWidgets);

        // Switch to Day 1 tab to verify elevation sparkline and warning pill.
        await tester.tap(find.widgetWithText(Tab, 'Day 1'));
        await tester.pumpAndSettle();

        expect(find.byType(LineChart), findsOneWidget);
        expect(find.text('Heavy climb day: over 1200 m gain'), findsOneWidget);
        expect(find.text('Cabana Malaiesti'), findsOneWidget);

        // Export stages saves to MultiDayPlanStore and writes valid stage GPX files.
        await tester.tap(find.text('Export stages (GPX)'));
        await tester.pump();
        for (var i = 0; i < 40; i++) {
          if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        final savedPlans = await tester.runAsync(() => store.loadAll());
        expect(savedPlans, hasLength(1));
        expect(savedPlans!.single.title, 'Bucegi Traverse');

        expect(sharedPaths, hasLength(savedPlans.single.stages.length));
        expect(sharedSubject, 'Bucegi Traverse');
        for (final path in sharedPaths) {
          final file = File(path);
          expect(file.existsSync(), isTrue);
          final parsed = parseGpxSafely(file.readAsStringSync());
          expect(parsed.trks, hasLength(1));
        }

        // Toggle snap-to-huts switch off updates stage accommodation.
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(find.text('Cabana Malaiesti'), findsNothing);

        // Switch to Hours/day mode and tap back to Summary -> Day 1 card navigation.
        await tester.tap(find.textContaining('Hours per day'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(Tab, 'Summary'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Bucegi Traverse'), findsOneWidget);
      },
    );

    testWidgets(
      'renders sunset warning and stays overflow-free on compact 360x740 viewport in dark mode',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final store = MultiDayPlanStore(directory: () async => tempDir);
        // 20 km + 4200 m D+ -> 3 days (~1400 m D+/day > 1200 m), 12:00 UTC
        // winter start finishes ~15:50 UTC after Dec 15 sunset (~14:35 UTC).
        final track = _buildTrack(
          stepCount: 40,
          stepMeters: 500.0,
          eleAtIndex: (i, _) => 500.0 + i * 105.0,
        );
        final polyline = [
          for (final pt in track) Geographic(lat: pt.lat, lon: pt.lon),
        ];
        final segment = RouteSegment(
          beforeAnchorId: 'a1',
          afterAnchorId: 'a2',
          polyline: polyline,
          state: SegmentState.routed,
          elevationProfile: polyline,
          elevations: [for (final pt in track) pt.ele!],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              unitProvider.overrideWithValue('metric'),
              multiDayPlanStoreProvider.overrideWithValue(store),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              theme: ThemeData.dark(
                useMaterial3: true,
              ).copyWith(extensions: const [OutdoorTokens.dark()]),
              home: MultiDayPlannerScreen(
                seed: MultiDayItinerarySeed(
                  title: 'Winter Crest',
                  segments: [segment],
                  departureDate: DateTime.utc(2026, 12, 15, 12, 0),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Risk of darkness after ridge sunset'),
          findsWidgets,
        );
        expect(find.text('Heavy climb day: over 1200 m gain'), findsWidgets);
      },
    );
  });
}
