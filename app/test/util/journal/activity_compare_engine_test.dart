import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/journal/tug_of_war_stat_bar.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/routes/compare_activities_screen.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart';
import 'package:hiiko/util/journal/activity_compare_engine.dart';

HikeSummary _hike({
  required String key,
  required String name,
  required double distanceM,
  required double gainM,
  double? durationS,
  List<(double lat, double lon, double? ele)> track = const [],
  DateTime? date,
}) {
  final d = date ?? DateTime(2026, 10, 12);
  return HikeSummary(
    key: key,
    name: name,
    date: d,
    distanceM: distanceM,
    elevationGainM: gainM,
    durationS: durationS,
    track: track,
    source: HikeSource.device,
    updated: d,
  );
}

Widget _wrapWidget(
  Widget child, {
  Locale locale = const Locale('en'),
  double textScale = 1.0,
  List<HikeSummary> hikes = const [],
}) {
  return ProviderScope(
    overrides: [
      myHikesProvider.overrideWith((_) async => hikes),
      // ignore: scoped_providers_should_specify_dependencies
      unitProvider.overrideWithValue('metric'),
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
      theme: ThemeData.light().copyWith(
        extensions: const [OutdoorTokens.light()],
      ),
      builder: (context, inner) {
        final data = MediaQuery.of(context);
        return MediaQuery(
          data: data.copyWith(textScaler: TextScaler.linear(textScale)),
          child: inner!,
        );
      },
      home: child,
    ),
  );
}

void main() {
  group('ActivityCompareEngine', () {
    test(
      'computes exact deltas, tug-of-war ratios, and 60-sample curves for two HikeSummary items',
      () {
        final hikeA = _hike(
          key: 'a',
          name: 'Omu Ridge',
          distanceM: 12400,
          gainM: 850,
          durationS: 14400,
          track: const [
            (45.400, 25.450, 1200),
            (45.420, 25.455, 2050),
            (45.440, 25.460, 1650),
          ],
        );
        final hikeB = _hike(
          key: 'b',
          name: 'Piatra Mare Loop',
          distanceM: 10100,
          gainM: 920,
          durationS: 12600,
          track: const [
            (45.550, 25.630, 900),
            (45.570, 25.640, 1820),
            (45.580, 25.650, 1120),
          ],
        );

        final result = ActivityCompareEngine.compare(hikeA, hikeB);

        expect(result.distanceDeltaM, closeTo(2300.0, 1e-6));
        expect(result.gainDeltaM, closeTo(-70.0, 1e-6));
        // Loss from track: A drops 2050 -> 1650 = 400m; B drops 1820 -> 1120 = 700m.
        expect(result.lossDeltaM, closeTo(-300.0, 1e-6));
        expect(result.activeDurationDelta, const Duration(seconds: 1800));
        expect(result.runsDelta, 0);
        expect(result.topSpeedDeltaKmh, closeTo(0.0, 1e-6));

        expect(result.elevationCurveA, hasLength(60));
        expect(result.elevationCurveB, hasLength(60));
        expect(result.elevationCurveA.first, closeTo(1200.0, 1e-3));
        expect(result.elevationCurveA.last, closeTo(1650.0, 1e-3));
        expect(result.elevationCurveB.first, closeTo(900.0, 1e-3));
        expect(result.elevationCurveB.last, closeTo(1120.0, 1e-3));

        final distRatios = result.distanceRatios;
        expect(distRatios.ratioA, inInclusiveRange(0.0, 1.0));
        expect(distRatios.ratioB, inInclusiveRange(0.0, 1.0));
        expect(distRatios.ratioA + distRatios.ratioB, closeTo(1.0, 1e-6));
        expect(distRatios.ratioA, closeTo(12400 / 22500, 1e-6));
        expect(distRatios.ratioB, closeTo(10100 / 22500, 1e-6));

        final gainRatios = result.gainRatios;
        expect(gainRatios.ratioA, inInclusiveRange(0.0, 1.0));
        expect(gainRatios.ratioB, inInclusiveRange(0.0, 1.0));
        expect(gainRatios.ratioA, closeTo(850 / 1770, 1e-6));
      },
    );

    test(
      'handles missing elevation profiles gracefully by synthesizing 60-point fallback curves',
      () {
        final hikeWithGainNoTrack = _hike(
          key: 'gain_only',
          name: 'No Track Hike',
          distanceM: 5000,
          gainM: 600,
        );
        final flatZeroHike = _hike(
          key: 'zero',
          name: 'Empty Track Hike',
          distanceM: 0,
          gainM: 0,
        );

        final result = ActivityCompareEngine.compare(
          hikeWithGainNoTrack,
          flatZeroHike,
        );

        expect(result.elevationCurveA, hasLength(60));
        expect(result.elevationCurveA.first, closeTo(0.0, 1e-6));
        expect(result.elevationCurveA.last, closeTo(600.0, 1e-6));
        expect(result.elevationCurveA[29], inInclusiveRange(290.0, 310.0));

        expect(result.elevationCurveB, hasLength(60));
        expect(result.elevationCurveB, everyElement(0.0));
      },
    );

    test(
      'incorporates optional segment summaries and explicit elevation profile lists',
      () {
        final hikeA = _hike(
          key: 'skiA',
          name: 'Postăvaru Touring A',
          distanceM: 14000,
          gainM: 1100,
          durationS: 10800,
        );
        final hikeB = _hike(
          key: 'skiB',
          name: 'Postăvaru Touring B',
          distanceM: 12000,
          gainM: 950,
          durationS: 9600,
        );
        const segA = ActivitySegmentSummary(
          segments: [
            ClassifiedActivitySegment(
              id: 's1',
              kind: ActivitySegmentKind.descentRun,
              startIndex: 0,
              endIndex: 10,
              startDistanceM: 0,
              endDistanceM: 4000,
              elevationGainM: 0,
              elevationLossM: 1050,
              duration: Duration(minutes: 25),
              avgSpeedMps: 9.0,
              maxSpeedMps: 18.0,
            ),
          ],
          runCount: 4,
          liftCount: 2,
          totalRunDescentM: 1050,
          totalAscentM: 1100,
          topSpeedKmh: 64.8,
          activeDuration: Duration(hours: 2, minutes: 10),
          vehicleDuration: Duration.zero,
        );
        const segB = ActivitySegmentSummary(
          segments: [
            ClassifiedActivitySegment(
              id: 's2',
              kind: ActivitySegmentKind.descentRun,
              startIndex: 0,
              endIndex: 10,
              startDistanceM: 0,
              endDistanceM: 3500,
              elevationGainM: 0,
              elevationLossM: 900,
              duration: Duration(minutes: 22),
              avgSpeedMps: 8.0,
              maxSpeedMps: 15.0,
            ),
          ],
          runCount: 2,
          liftCount: 1,
          totalRunDescentM: 900,
          totalAscentM: 950,
          topSpeedKmh: 54.0,
          activeDuration: Duration(hours: 1, minutes: 50),
          vehicleDuration: Duration.zero,
        );

        final result = ActivityCompareEngine.compare(
          hikeA,
          hikeB,
          elevationProfileA: const [1000, 1500, 2100, 1050],
          elevationProfileB: const [950, 1900, 1000],
          segmentSummaryA: segA,
          segmentSummaryB: segB,
        );

        expect(result.lossDeltaM, closeTo(150.0, 1e-6));
        expect(result.topSpeedDeltaKmh, closeTo(10.8, 1e-6));
        expect(result.activeDurationDelta, const Duration(minutes: 20));
        expect(result.runsDelta, 2);
        expect(result.elevationCurveA, hasLength(60));
        expect(result.elevationCurveB, hasLength(60));
        expect(result.elevationCurveA.first, closeTo(1000.0, 1e-6));
        expect(result.elevationCurveA.last, closeTo(1050.0, 1e-6));
      },
    );

    test('sanitizes non-finite inputs and returns 0.5/0.5 neutral ratios for zeros', () {
      final zeroRatios = ActivityCompareEngine.tugOfWarRatios(0, 0);
      expect(zeroRatios.ratioA, 0.5);
      expect(zeroRatios.ratioB, 0.5);

      final nanRatios = ActivityCompareEngine.tugOfWarRatios(
        double.nan,
        double.infinity,
      );
      expect(nanRatios.ratioA, 0.5);
      expect(nanRatios.ratioB, 0.5);
    });
  });

  group('TugOfWarStatBar', () {
    testWidgets('renders cleanly at 320px width with EN and RO textScale 1.3', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      for (final locale in const [Locale('en'), Locale('ro')]) {
        await tester.pumpWidget(
          _wrapWidget(
            Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    TugOfWarStatBar(
                      metricLabel: locale.languageCode == 'ro'
                          ? 'Viteză maximă'
                          : 'Top speed',
                      valueALabel: '64.8 km/h',
                      valueBLabel: '54.0 km/h',
                      valueA: 64.8,
                      valueB: 54.0,
                      deltaBadge: locale.languageCode == 'ro'
                          ? 'Avantaj: A +10.8 km/h'
                          : 'Lead: A +10.8 km/h',
                    ),
                    const SizedBox(height: 12),
                    const TugOfWarStatBar(
                      metricLabel: 'Zero metric',
                      valueALabel: '0 m',
                      valueBLabel: '0 m',
                      valueA: 0,
                      valueB: 0,
                    ),
                  ],
                ),
              ),
            ),
            locale: locale,
            textScale: 1.3,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('CompareActivitiesScreen', () {
    final hikeA = _hike(
      key: 'hike_a',
      name: 'Bucegi Cabana Babele - Vârful Omu',
      distanceM: 12400,
      gainM: 850,
      durationS: 14400,
      track: const [
        (45.40, 25.47, 1600),
        (45.43, 25.46, 2505),
        (45.44, 25.45, 2200),
      ],
    );
    final hikeB = _hike(
      key: 'hike_b',
      name: 'Piatra Craiului Curmătura Loop',
      distanceM: 10100,
      gainM: 920,
      durationS: 12600,
      track: const [
        (45.53, 25.25, 1100),
        (45.55, 25.23, 2020),
        (45.56, 25.24, 1450),
      ],
    );

    testWidgets(
      'renders seeded comparison, TugOfWarStatBar metrics, and LineChart at 320x640 (EN)',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _wrapWidget(
            CompareActivitiesScreen(
              seed: CompareActivitiesSeed(
                initialActivityA: hikeA,
                initialActivityB: hikeB,
              ),
            ),
            locale: const Locale('en'),
            hikes: [hikeA, hikeB],
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Compare activities'), findsOneWidget);
        expect(find.byType(TugOfWarStatBar), findsNWidgets(5));
        expect(find.byType(LineChart), findsOneWidget);
        expect(find.text('Distance'), findsOneWidget);
        expect(find.text('Elevation gain'), findsOneWidget);
        expect(find.text('Vertical drop'), findsOneWidget);
        expect(find.text('Top speed'), findsOneWidget);
        expect(find.text('Active time'), findsOneWidget);
        expect(find.text('12,4 km'), findsOneWidget);
        expect(find.text('10,1 km'), findsOneWidget);
      },
    );

    testWidgets(
      'renders Romanian labels cleanly without overflow at 320x640',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _wrapWidget(
            CompareActivitiesScreen(
              seed: CompareActivitiesSeed(
                initialActivityA: hikeA,
                initialActivityB: hikeB,
              ),
            ),
            locale: const Locale('ro'),
            textScale: 1.15,
            hikes: [hikeA, hikeB],
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Compară două ture'), findsOneWidget);
        expect(find.text('Distanță'), findsOneWidget);
        expect(find.text('Urcare (D+)'), findsOneWidget);
        expect(find.text('Coborâre (D-)'), findsOneWidget);
        expect(find.text('Viteză maximă'), findsOneWidget);
        expect(find.text('Timp activ'), findsOneWidget);
        expect(find.byType(LineChart), findsOneWidget);
      },
    );

    testWidgets(
      'handles empty hikes list safely at 320x640 and opens picker when hikes exist',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _wrapWidget(
            const CompareActivitiesScreen(),
            locale: const Locale('en'),
            hikes: const [],
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Pick activity A'), findsOneWidget);
        expect(find.text('Pick activity B'), findsOneWidget);
        expect(find.byType(LineChart), findsNothing);
      },
    );

    testWidgets(
      'reads myHikesProvider, lets user pick activity B, swap A/B, and renders Runs when > 0',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final hikeC = _hike(
          key: 'hike_c',
          name: 'Făgăraș Moldoveanu',
          distanceM: 18500,
          gainM: 1400,
          durationS: 21600,
          track: const [
            (45.59, 24.73, 1200),
            (45.60, 24.74, 2544),
          ],
        );

        await tester.pumpWidget(
          _wrapWidget(
            const CompareActivitiesScreen(),
            locale: const Locale('en'),
            hikes: [hikeA, hikeB, hikeC],
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('12,4 km'), findsOneWidget);
        expect(find.text('10,1 km'), findsOneWidget);

        // Tap slot B to open picker sheet and choose hikeC.
        await tester.tap(find.byKey(const ValueKey('compare-pick-b')));
        await tester.pumpAndSettle();
        expect(find.text('Pick activity B'), findsOneWidget);
        await tester.tap(find.text('Făgăraș Moldoveanu'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('18,5 km'), findsOneWidget);

        // Tap swap button -> no errors.
        await tester.tap(find.byKey(const ValueKey('compare-swap-button')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Verify Runs metric renders when segmentSummary has runCount > 0.
        const segWithRuns = ActivitySegmentSummary(
          segments: [],
          runCount: 3,
          liftCount: 2,
          totalRunDescentM: 900,
          totalAscentM: 950,
          topSpeedKmh: 58.2,
          activeDuration: Duration(hours: 2),
          vehicleDuration: Duration.zero,
        );
        await tester.pumpWidget(
          _wrapWidget(
            CompareActivitiesScreen(
              seed: CompareActivitiesSeed(
                initialActivityA: hikeA,
                initialActivityB: hikeB,
                segmentSummaryA: segWithRuns,
              ),
            ),
            locale: const Locale('en'),
            hikes: [hikeA, hikeB],
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(TugOfWarStatBar), findsNWidgets(6));
        expect(find.text('Runs'), findsOneWidget);
        expect(find.text('58.2 km/h'), findsOneWidget);
      },
    );
  });
}
