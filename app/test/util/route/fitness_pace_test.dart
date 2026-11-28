import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/components/route_planner/route_anchor_sheet.dart';
import 'package:hiiko/components/route_planner/settings_tab.dart';
import 'package:hiiko/components/trail/page/trail_time_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/models/route_travel_bucket.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/route_anchor_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/route/route_intelligence_analyzer.dart';
import 'package:hiiko/util/route/trip_assistant_scorer.dart';
import 'package:hiiko/util/trail/trail_time_check.dart';

class _MemorySmartOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  _MemorySmartOutdoorPrefsStore([this.stored = const SmartOutdoorPrefs()]);

  SmartOutdoorPrefs stored;
  int saveCount = 0;

  @override
  Future<SmartOutdoorPrefs> load() async => stored;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    stored = prefs;
    saveCount++;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    final next = transform(stored);
    await save(next);
    return next;
  }
}

class _SeededRouteAnchors extends RouteAnchors {
  _SeededRouteAnchors({this.initialAnchors = const []});

  final List<RouteAnchor> initialAnchors;

  @override
  RouteAnchorsState build() {
    return RouteAnchorsState(
      anchors: initialAnchors,
      segments: const [],
      autoRoutingEnabled: true,
      travelProfile: 'pedestrian',
      costingOptions: null,
      undoStack: const [],
      redoStack: const [],
    );
  }
}

class _FakeCategoryNotifier extends CategoryNotifier {
  @override
  FutureOr<List<Category>> build() async => const [];
}

class _FakeSubcategoryNotifier extends SubcategoryNotifier {
  @override
  List<Subcategory> build() => const [];
}

Gpx _buildPredeal4hGpx() {
  const steps = 6;
  final pts = <Wpt>[];
  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    pts.add(
      Wpt(
        lat: 45.5040 + 0.0200 * t,
        lon: 25.5740 + 0.0200 * t,
        ele: 1030.0 + 590.0 * t,
      ),
    );
  }
  for (var i = steps - 1; i >= 0; i--) {
    final t = i / steps;
    pts.add(
      Wpt(
        lat: 45.5040 + 0.0200 * t,
        lon: 25.5740 + 0.0200 * t,
        ele: 1030.0 + 590.0 * t,
      ),
    );
  }
  return Gpx()
    ..trks = [
      Trk(trksegs: [Trkseg(trkpts: pts)]),
    ];
}

void main() {
  group('FitnessPaceLevel duration scaling (J1-2)', () {
    test(
      'scales 3600s segment duration across all 5 levels without mutating RouteSegment.durationSeconds',
      () {
        final segment = RouteSegment(
          beforeAnchorId: 'a1',
          afterAnchorId: 'a2',
          polyline: const [
            Geographic(lat: 45.40, lon: 25.45),
            Geographic(lat: 45.43, lon: 25.48),
          ],
          state: SegmentState.routed,
          durationSeconds: 3600.0,
        );

        final relaxedReport = RouteIntelligenceAnalyzer.analyzeSegments(
          [segment],
          paceLevel: FitnessPaceLevel.relaxed,
        );
        final steadyReport = RouteIntelligenceAnalyzer.analyzeSegments(
          [segment],
          paceLevel: FitnessPaceLevel.steady,
        );
        final moderateReport = RouteIntelligenceAnalyzer.analyzeSegments(
          [segment],
          paceLevel: FitnessPaceLevel.moderate,
        );
        final fastReport = RouteIntelligenceAnalyzer.analyzeSegments(
          [segment],
          paceLevel: FitnessPaceLevel.fast,
        );
        final veryFastReport = RouteIntelligenceAnalyzer.analyzeSegments(
          [segment],
          paceLevel: FitnessPaceLevel.veryFast,
        );

        expect(relaxedReport.estimatedDurationSeconds, 4608);
        expect(steadyReport.estimatedDurationSeconds, 3996);
        expect(moderateReport.estimatedDurationSeconds, 3600);
        expect(fastReport.estimatedDurationSeconds, 3168);
        expect(veryFastReport.estimatedDurationSeconds, 2808);
        expect(segment.durationSeconds, 3600.0);
      },
    );

    test('analyzePoints applies paceLevel multiplier to Naismith fallback', () {
      const metersPerDegLat = 111320.0;
      const baseLat = 45.40;
      const baseLon = 25.45;
      final points = <({double lat, double lon, double? ele})>[
        (lat: baseLat, lon: baseLon, ele: 1000.0),
        (lat: baseLat + 4500.0 / metersPerDegLat, lon: baseLon, ele: 1000.0),
      ];

      final moderate = RouteIntelligenceAnalyzer.analyzePoints(
        points,
        paceLevel: FitnessPaceLevel.moderate,
      );
      final relaxed = RouteIntelligenceAnalyzer.analyzePoints(
        points,
        paceLevel: FitnessPaceLevel.relaxed,
      );
      final veryFast = RouteIntelligenceAnalyzer.analyzePoints(
        points,
        paceLevel: FitnessPaceLevel.veryFast,
      );

      expect(moderate.estimatedDurationSeconds, closeTo(3600, 15));
      expect(relaxed.estimatedDurationSeconds, closeTo(4608, 20));
      expect(veryFast.estimatedDurationSeconds, closeTo(2808, 15));
    });
  });

  group('Solar safety impact in TrailTimeCard & TripAssistantScorer', () {
    test(
      '4h hike at 13:30 (11:30 UTC on Sep 25) is ok on fast (3h31m) but late on relaxed (5h07m)',
      () {
        final gpx = _buildPredeal4hGpx();
        // 2026-09-25 13:30 EET (UTC+2) == 11:30 UTC; sunset near Predeal is ~16:08 UTC.
        final departure = DateTime.utc(2026, 9, 25, 11, 30);
        const base4hSec = 4 * 3600.0;

        final fastCheck = TrailTimeCard.safeEvaluate(
          gpx: gpx,
          now: departure,
          displayDurationSec: base4hSec,
          paceLevel: FitnessPaceLevel.fast,
        );
        final relaxedCheck = TrailTimeCard.safeEvaluate(
          gpx: gpx,
          now: departure,
          displayDurationSec: base4hSec,
          paceLevel: FitnessPaceLevel.relaxed,
        );

        expect(fastCheck, isNotNull);
        expect(relaxedCheck, isNotNull);
        expect(fastCheck!.status, TrailTimeStatus.ok);
        expect(
          fastCheck.finishAt.difference(departure).inMinutes,
          closeTo(211, 1), // 3h31m -> 17:01 EET
        );
        expect(relaxedCheck!.status, TrailTimeStatus.late);
        expect(
          relaxedCheck.finishAt.difference(departure).inMinutes,
          closeTo(307, 1), // 5h07m -> 18:37 EET after sunset
        );
      },
    );

    test(
      'TrailTimeCard.safeEvaluate scales Tobler fallback when displayDurationSec is null',
      () {
        final gpx = _buildPredeal4hGpx();
        final departure = DateTime.utc(2026, 9, 25, 11, 30);

        final moderate = TrailTimeCard.safeEvaluate(
          gpx: gpx,
          now: departure,
          paceLevel: FitnessPaceLevel.moderate,
        );
        final relaxed = TrailTimeCard.safeEvaluate(
          gpx: gpx,
          now: departure,
          paceLevel: FitnessPaceLevel.relaxed,
        );

        expect(moderate, isNotNull);
        expect(relaxed, isNotNull);
        final modSec = moderate!.finishAt.difference(departure).inSeconds;
        final relSec = relaxed!.finishAt.difference(departure).inSeconds;
        expect(relSec, closeTo((modSec * 1.28).round(), 2));
      },
    );

    testWidgets(
      'TrailTimeCard widget reads fitnessPaceProvider when inside ProviderScope',
      (tester) async {
        final gpx = _buildPredeal4hGpx();
        final departure = DateTime.utc(2026, 9, 25, 11, 30);
        final store = _MemorySmartOutdoorPrefsStore(
          const SmartOutdoorPrefs(fitnessPaceLevel: FitnessPaceLevel.relaxed),
        );
        final en = lookupAppLocalizations(const Locale('en'));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              smartOutdoorPrefsStoreProvider.overrideWithValue(store),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: Scaffold(
                body: TrailTimeCard(
                  gpx: gpx,
                  displayDurationSec: 4 * 3600.0,
                  clock: () => departure,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final expectedLate = TrailTimeCard.safeEvaluate(
          gpx: gpx,
          now: departure,
          displayDurationSec: 4 * 3600.0,
          paceLevel: FitnessPaceLevel.relaxed,
        )!;
        expect(expectedLate.status, TrailTimeStatus.late);
        final latestLocal = expectedLate.latestStart.toLocal();
        final hh = latestLocal.hour.toString().padLeft(2, '0');
        final mm = latestLocal.minute.toString().padLeft(2, '0');
        expect(find.text(en.trail_time_late('$hh:$mm')), findsOneWidget);
      },
    );

    test(
      'TripAssistantScorer reflects paceLevel on estimated minutes & sunset margin',
      () {
        final departure = DateTime.utc(2026, 9, 25, 11, 30);
        final trail = Trail(
          id: 't-pace',
          name: 'Creasta Test',
          location: 'Bucegi',
          distance: 12000,
          elevationGain: 650,
          duration: 4 * 3600.0,
          difficulty: TrailDifficulty.moderate,
          lat: 45.504,
          lon: 25.574,
          ratingAvg: 4.7,
          created: DateTime.utc(2026, 1, 1),
          updated: DateTime.utc(2026, 1, 1),
        );
        final candidate = TripAssistantCandidate(
          trail: trail,
          massifName: 'Bucegi',
          maxElevationM: 1620,
        );
        final query = TripAssistantQuery(
          departureTime: departure,
          requireSunsetSafe: false,
        );

        final fastEval = TripAssistantScorer.evaluate(
          query: query,
          candidates: [candidate],
          now: departure,
          paceLevel: FitnessPaceLevel.fast,
        );
        final relaxedEval = TripAssistantScorer.evaluate(
          query: query,
          candidates: [candidate],
          now: departure,
          paceLevel: FitnessPaceLevel.relaxed,
        );

        final fastScore = fastEval.exactMatches.single;
        final relaxedScore = relaxedEval.exactMatches.single;
        expect(fastScore.estimatedDurationMinutes, 211);
        expect(relaxedScore.estimatedDurationMinutes, 307);
        expect(fastScore.solarStatus, LightSafetyStatus.daylightSafe);
        expect(
          relaxedScore.solarStatus,
          anyOf(
            LightSafetyStatus.twilightWarning,
            LightSafetyStatus.nightDanger,
          ),
        );
        expect(fastScore.score, greaterThan(relaxedScore.score));

        // Also honors paceLevel configured directly on TripAssistantQuery.
        final queryPaceEval = TripAssistantScorer.evaluate(
          query: TripAssistantQuery(
            departureTime: departure,
            requireSunsetSafe: false,
            paceLevel: FitnessPaceLevel.veryFast,
          ),
          candidates: [candidate],
          now: departure,
        );
        expect(
          queryPaceEval.exactMatches.single.estimatedDurationMinutes,
          187, // 240 * 0.78 = 187.2
        );
      },
    );
  });

  group('EtaCalculator initialPaceFactor prior', () {
    test(
      'initializes _paceFactor to 1.11 for steady, clamps bounds, and adapts via recordProgress',
      () {
        final gpx = _buildPredeal4hGpx();
        final steadyCalc = EtaCalculator.fromGpx(
          gpx,
          initialPaceFactor: FitnessPaceLevel.steady.durationMultiplier,
        );
        final moderateCalc = EtaCalculator.fromGpx(gpx);

        expect(steadyCalc.paceFactor, closeTo(1.11, 1e-9));
        final fixedNow = DateTime(2026, 9, 25, 10, 0);
        final steadyStart = steadyCalc.compute(0.0, now: fixedNow);
        final moderateStart = moderateCalc.compute(0.0, now: fixedNow);
        expect(steadyStart.paceFactor, closeTo(1.11, 1e-9));
        expect(
          steadyStart.remainingSeconds,
          closeTo((moderateStart.remainingSeconds * 1.11).round(), 2),
        );

        // Adapts via EMA on recordProgress.
        steadyCalc.recordProgress(0.0, fixedNow);
        steadyCalc.recordProgress(
          200.0,
          fixedNow.add(const Duration(seconds: 30)),
        );
        expect(steadyCalc.paceFactor, isNot(closeTo(1.11, 1e-6)));
        expect(steadyCalc.paceFactor, inInclusiveRange(0.55, 1.85));

        // Clamps extreme initial priors cleanly.
        final clampedLow = EtaCalculator.fromPoints(
          steadyCalc.points,
          initialPaceFactor: 0.20,
        );
        final clampedHigh = EtaCalculator.fromPoints(
          steadyCalc.points,
          initialPaceFactor: 3.00,
        );
        expect(clampedLow.paceFactor, 0.55);
        expect(clampedHigh.paceFactor, 1.85);
      },
    );
  });

  group('RouteTravelBucket costingOptionsFor & localization', () {
    test(
      'costingOptionsFor applies maxSacGrade and avoidSteepHills while keeping Valhalla speeds at baseline',
      () {
        final hikingOpts = costingOptionsFor(
          RouteTravelBucket.hiking,
          maxSacGrade: SacHikingGrade.t3,
          avoidSteepHills: true,
        );
        expect(hikingOpts['max_hiking_difficulty'], 3);
        expect(hikingOpts['use_hills'], 0.15);
        expect(hikingOpts['walking_speed'], 5.1);
        expect(hikingOpts['shortest'], false);

        final relaxedHiking = RouteTravelBucket.costingOptionsFor(
          RouteTravelBucket.hiking,
          paceLevel: FitnessPaceLevel.relaxed,
          maxSacGrade: SacHikingGrade.t2,
          avoidSteepHills: false,
        );
        expect(relaxedHiking['max_hiking_difficulty'], 2);
        expect(relaxedHiking['use_hills'], 1);
        expect(relaxedHiking['walking_speed'], 5.1);

        final bikeOpts = costingOptionsFor(
          RouteTravelBucket.bikingMountain,
          maxSacGrade: SacHikingGrade.t3,
          avoidSteepHills: true,
        );
        expect(bikeOpts['use_hills'], 0.15);
        expect(bikeOpts['bicycle_type'], 'Mountain');
        expect(bikeOpts.containsKey('max_hiking_difficulty'), isFalse);

        final delegated = buildCostingOptions(
          RouteTravelBucket.hiking,
          pace: FitnessPaceLevel.fast,
          maxSac: SacHikingGrade.t4,
          avoidSteepHills: true,
        );
        expect(delegated['max_hiking_difficulty'], 4);
        expect(delegated['use_hills'], 0.15);
        expect(delegated['walking_speed'], 5.1);
      },
    );

    test('localizedLabel and localizedDescription honor AppLocalizations', () {
      final ro = lookupAppLocalizations(const Locale('ro'));
      final en = lookupAppLocalizations(const Locale('en'));

      expect(RouteTravelBucket.hiking.localizedLabel(ro), ro.hiking);
      expect(RouteTravelBucket.hiking.localizedLabel(en), 'Hiking');
      for (final bucket in RouteTravelBucket.values) {
        expect(bucket.localizedLabel(ro), isNotEmpty);
        expect(bucket.localizedDescription(ro), isNotEmpty);
        expect(bucket.localizedLabel(en), isNotEmpty);
        expect(bucket.localizedDescription(en), isNotEmpty);
      }
    });
  });

  group('RouteAnchorSheet & SettingsTab localization and persistence', () {
    testWidgets(
      'RouteAnchorSheet uses l10n plannerTab* keys (RO & EN, no hardcoded English tabs)',
      (tester) async {
        final roL10n = lookupAppLocalizations(const Locale('ro'));
        final store = _MemorySmartOutdoorPrefsStore();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              unitProvider.overrideWithValue('metric'),
              smartOutdoorPrefsStoreProvider.overrideWithValue(store),
              routeAnchorsProvider.overrideWith(
                () => _SeededRouteAnchors(
                  initialAnchors: const [
                    RouteAnchor(id: 'a1', lat: 45.4, lon: 25.4),
                  ],
                ),
              ),
              categoryProvider.overrideWith(() => _FakeCategoryNotifier()),
              subcategoryProvider.overrideWith(
                () => _FakeSubcategoryNotifier(),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: const Scaffold(
                body: Stack(children: [RouteAnchorSheet()]),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(roL10n.plannerTabAnchors), findsOneWidget);
        expect(find.text(roL10n.plannerTabElevation), findsOneWidget);
        expect(find.text(roL10n.plannerTabSettings), findsOneWidget);
        expect(find.text('Route Anchors'), findsNothing);
        expect(find.text('Elevation'), findsNothing);
        expect(find.text('Settings'), findsNothing);
      },
    );

    testWidgets(
      'RouteAnchorSheet uses English l10n plannerTab* keys in Locale(en)',
      (tester) async {
        final enL10n = lookupAppLocalizations(const Locale('en'));
        final store = _MemorySmartOutdoorPrefsStore();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              unitProvider.overrideWithValue('metric'),
              smartOutdoorPrefsStoreProvider.overrideWithValue(store),
              routeAnchorsProvider.overrideWith(
                () => _SeededRouteAnchors(
                  initialAnchors: const [
                    RouteAnchor(id: 'a1', lat: 45.4, lon: 25.4),
                  ],
                ),
              ),
              categoryProvider.overrideWith(() => _FakeCategoryNotifier()),
              subcategoryProvider.overrideWith(
                () => _FakeSubcategoryNotifier(),
              ),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('en'),
              home: Scaffold(body: Stack(children: [RouteAnchorSheet()])),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(enL10n.plannerTabAnchors), findsOneWidget);
        expect(find.text(enL10n.plannerTabElevation), findsOneWidget);
        expect(find.text(enL10n.plannerTabSettings), findsOneWidget);
      },
    );

    testWidgets(
      'SettingsTab hydrates saved SmartOutdoorPrefs on mount',
      (tester) async {
        final store = _MemorySmartOutdoorPrefsStore(
          const SmartOutdoorPrefs(
            fitnessPaceLevel: FitnessPaceLevel.fast,
            maxSacGrade: SacHikingGrade.t2,
            avoidSteepHills: true,
          ),
        );
        final container = ProviderContainer(
          overrides: [
            smartOutdoorPrefsStoreProvider.overrideWithValue(store),
            routeAnchorsProvider.overrideWith(() => _SeededRouteAnchors()),
            categoryProvider.overrideWith(() => _FakeCategoryNotifier()),
            subcategoryProvider.overrideWith(() => _FakeSubcategoryNotifier()),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('en'),
              home: Scaffold(body: SettingsTab()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(container.read(fitnessPaceProvider), FitnessPaceLevel.fast);
        expect(container.read(maxSacGradeProvider), SacHikingGrade.t2);
        expect(container.read(avoidSteepHillsProvider), isTrue);
      },
    );

    testWidgets(
      'SettingsTab exposes 5 fitness tiers, SAC grade selector, and avoid steep switch backed by SmartOutdoorPrefsStore',
      (tester) async {
        final roL10n = lookupAppLocalizations(const Locale('ro'));
        final store = _MemorySmartOutdoorPrefsStore();
        final container = ProviderContainer(
          overrides: [
            smartOutdoorPrefsStoreProvider.overrideWithValue(store),
            routeAnchorsProvider.overrideWith(() => _SeededRouteAnchors()),
            categoryProvider.overrideWith(() => _FakeCategoryNotifier()),
            subcategoryProvider.overrideWith(() => _FakeSubcategoryNotifier()),
          ],
        );
        addTearDown(container.dispose);

        // Mirror RoutePlannerScreen's constraint listeners: SettingsTab only
        // persists prefs, and the planner updates costingOptions via
        // updateRoutingConstraints without wiping undo/off-grid state (PLAN-02).
        container.listen<SacHikingGrade?>(maxSacGradeProvider, (prev, next) {
          if (prev == next) return;
          container
              .read(routeAnchorsProvider.notifier)
              .updateRoutingConstraints(
                maxSacGrade: next,
                avoidSteepHills: container.read(avoidSteepHillsProvider),
                reResolveExisting: false,
              );
        });
        container.listen<bool>(avoidSteepHillsProvider, (prev, next) {
          if (prev == next) return;
          container
              .read(routeAnchorsProvider.notifier)
              .updateRoutingConstraints(
                maxSacGrade: container.read(maxSacGradeProvider),
                avoidSteepHills: next,
                reResolveExisting: false,
              );
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: const Scaffold(body: SettingsTab()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(roL10n.plannerFitnessLabel), findsOneWidget);
        expect(find.text(roL10n.plannerFitnessRelaxed), findsOneWidget);
        expect(find.text(roL10n.plannerFitnessSteady), findsOneWidget);
        expect(find.text(roL10n.plannerFitnessModerate), findsOneWidget);
        expect(find.text(roL10n.plannerFitnessFast), findsOneWidget);
        expect(find.text(roL10n.plannerFitnessVeryFast), findsOneWidget);
        expect(find.text(roL10n.plannerMaxSacLabel), findsOneWidget);
        expect(find.text('T3'), findsOneWidget);
        expect(find.text(roL10n.plannerAvoidSteepLabel), findsOneWidget);

        // Select Relaxed pace -> updates Riverpod state & persists.
        await tester.ensureVisible(find.text(roL10n.plannerFitnessRelaxed));
        await tester.tap(find.text(roL10n.plannerFitnessRelaxed));
        await tester.pumpAndSettle();

        expect(container.read(fitnessPaceProvider), FitnessPaceLevel.relaxed);
        expect(store.stored.fitnessPaceLevel, FitnessPaceLevel.relaxed);

        // Select T3 SAC cap -> updates costingOptions & persists.
        await tester.ensureVisible(find.text('T3'));
        await tester.tap(find.text('T3'));
        await tester.pumpAndSettle();

        expect(container.read(maxSacGradeProvider), SacHikingGrade.t3);
        expect(store.stored.maxSacGrade, SacHikingGrade.t3);
        expect(
          container.read(routeAnchorsProvider).costingOptions?['max_hiking_difficulty'],
          3,
        );

        // Toggle Avoid steep slopes switch -> sets use_hills 0.15 & persists.
        final steepSwitch = find.byKey(
          const ValueKey('planner-avoid-steep-switch'),
        );
        await tester.ensureVisible(steepSwitch);
        await tester.tap(steepSwitch);
        await tester.pumpAndSettle();

        expect(container.read(avoidSteepHillsProvider), isTrue);
        expect(store.stored.avoidSteepHills, isTrue);
        expect(
          container.read(routeAnchorsProvider).costingOptions?['use_hills'],
          0.15,
        );

        // Switching to a cycling profile hides the pedestrian-only SAC cap selector.
        await tester.ensureVisible(
          find.text(RouteTravelBucket.bikingRoad.localizedLabel(roL10n)),
        );
        await tester.tap(
          find.text(RouteTravelBucket.bikingRoad.localizedLabel(roL10n)),
        );
        await tester.pumpAndSettle();

        expect(find.text(roL10n.plannerMaxSacLabel), findsNothing);
        expect(
          container.read(routeAnchorsProvider).costingOptions?['use_hills'],
          0.15,
        );
      },
    );
  });
}
