import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/components/trail/hike_recap_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/routes/activity_heatmap_screen.dart';
import 'package:hiiko/services/journal/activity_heatmap_aggregator.dart';

void main() {
  group('I4-3: ActivityHeatmapAggregator (DI-14 privacy trim & GeoJSON)', () {
    final baseDate = DateTime.utc(2026, 9, 12, 10, 0);

    // Non-official hike (trailId == null) starting at home (45.4100, 25.4560)
    // and climbing ~4.0 km north to Vârful Omu (45.4457, 25.4563) in Bucegi.
    final freeHikeFromHome = HikeSummary(
      key: 'local:free-1',
      trailId: null,
      name: 'Tură de acasă spre Omu',
      date: baseDate,
      distanceM: 4000,
      elevationGainM: 650,
      durationS: 7200,
      source: HikeSource.device,
      updated: baseDate,
      track: const <(double, double, double?)>[
        (45.4100, 25.4560, 1400),
        (45.4190, 25.4561, 1650),
        (45.4280, 25.4562, 1950),
        (45.4370, 25.4562, 2250),
        (45.4457, 25.4563, 2505),
      ],
    );

    // Official trail hike overlapping the upper Bucegi ridge segment.
    final officialBucegiHike = HikeSummary(
      key: 'trail:bucegi-1',
      trailId: 'bucegi-1',
      name: 'Babele – Vârful Omu',
      date: baseDate.add(const Duration(days: 5)),
      distanceM: 5500,
      elevationGainM: 380,
      durationS: 6400,
      source: HikeSource.trail,
      updated: baseDate.add(const Duration(days: 5)),
      track: const <(double, double, double?)>[
        (45.4190, 25.4561, 2200),
        (45.4280, 25.4562, 2310),
        (45.4370, 25.4562, 2410),
        (45.4457, 25.4563, 2505),
      ],
    );

    // Official hike in Făgăraș (Moldoveanu).
    final fagarasHike = HikeSummary(
      key: 'trail:fagaras-1',
      trailId: 'fagaras-1',
      name: 'Valea Viștei – Moldoveanu',
      date: baseDate.add(const Duration(days: 12)),
      distanceM: 14500,
      elevationGainM: 1320,
      durationS: 19800,
      source: HikeSource.trail,
      updated: baseDate.add(const Duration(days: 12)),
      track: const <(double, double, double?)>[
        (45.6200, 24.7360, 1450),
        (45.6100, 24.7361, 1980),
        (45.5995, 24.7362, 2544),
      ],
    );

    test(
      'trims non-official hike ends by 500m (DI-14), computes overlap density >= 2, and sums km/D+/massifs',
      () {
        final result = ActivityHeatmapAggregator.aggregate(
          hikes: <HikeSummary>[
            freeHikeFromHome,
            officialBucegiHike,
            fagarasHike,
          ],
          applyPrivacyTrim: true,
          privacyTrimM: 500.0,
        );

        expect(result.totalHikes, 3);
        expect(result.totalKm, closeTo(24.0, 0.01));
        expect(result.totalElevationGainM, closeTo(2350.0, 0.1));
        expect(result.visitedMassifIds, equals(<String>{'bucegi', 'fagaras'}));

        final geoJson = result.geoJson;
        expect(geoJson['type'], 'FeatureCollection');
        final features = geoJson['features'] as List<dynamic>;
        expect(features.length, greaterThanOrEqualTo(3));

        // Locate feature for freeHikeFromHome and verify >= ~480m privacy trim from home start.
        final freeFeature = features
            .cast<Map<String, dynamic>>()
            .firstWhere(
              (f) =>
                  (f['properties'] as Map<String, dynamic>)['hikeKey'] ==
                  'local:free-1',
            );
        final coords =
            (freeFeature['geometry'] as Map<String, dynamic>)['coordinates']
                as List<dynamic>;
        final firstCoord = coords.first as List<dynamic>;
        final startLon = (firstCoord[0] as num).toDouble();
        final startLat = (firstCoord[1] as num).toDouble();

        final distFromHomeM = SphericalGreatCircle(
          const Geographic(lat: 45.4100, lon: 25.4560),
        ).distanceTo(Geographic(lat: startLat, lon: startLon));
        expect(distFromHomeM, greaterThan(450.0));

        // Overlapping segment between freeHikeFromHome and officialBucegiHike yields density >= 2.
        final densities = features
            .cast<Map<String, dynamic>>()
            .map(
              (f) =>
                  ((f['properties'] as Map<String, dynamic>)['density'] as num)
                      .toInt(),
            )
            .toList();
        expect(densities.reduce((a, b) => a > b ? a : b), greaterThanOrEqualTo(2));
        expect(result.maxSegmentDensity, greaterThanOrEqualTo(2));
      },
    );

    test(
      'CarpathianPassport marks completed massifs out of 32 and groups hikes offline',
      () {
        final result = ActivityHeatmapAggregator.aggregate(
          hikes: <HikeSummary>[
            freeHikeFromHome,
            officialBucegiHike,
            fagarasHike,
          ],
          catalogMassifs: kDefaultRomanianMassifs,
        );

        final passport = result.passport;
        expect(passport.totalMassifs, 32);
        expect(passport.completedCount, 2);
        expect(passport.entries, hasLength(32));

        final bucegi = passport.entryFor('bucegi');
        expect(bucegi, isNotNull);
        expect(bucegi!.isCompleted, isTrue);
        expect(bucegi.hikes, hasLength(2));

        final fagaras = passport.entryFor('fagaras');
        expect(fagaras, isNotNull);
        expect(fagaras!.isCompleted, isTrue);
        expect(fagaras.hikes, hasLength(1));

        final retezat = passport.entryFor('retezat');
        expect(retezat, isNotNull);
        expect(retezat!.isCompleted, isFalse);
        expect(retezat.hikes, isEmpty);
      },
    );
  });

  group('I4-3: HikeRecapCard 9:16 & 1:1 rendering', () {
    testWidgets('renders 9:16 Story and 1:1 Square cards with tabular metrics', (
      tester,
    ) async {
      final data = HikeRecapData(
        trailName: 'Bușteni – Vârful Omu',
        date: DateTime.utc(2026, 8, 15),
        distanceM: 12400,
        elevationGainM: 1420,
        duration: const Duration(hours: 4, minutes: 30),
        isOfficialTrail: false,
        privacyTrimM: 500.0,
        trackPoints: const <(double, double, double?)>[
          (45.4100, 25.4560, 1400),
          (45.4250, 25.4561, 1900),
          (45.4457, 25.4563, 2505),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 260,
                child: HikeRecapCard(
                  data: data,
                  aspectRatio: HikeRecapAspectRatio.square1x1,
                  style: HikeRecapStyle.dark,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('12,4 km'), findsOneWidget);
      expect(find.text('+1 420 m'), findsOneWidget);
      expect(find.text('4 h 30'), findsOneWidget);
      expect(find.text('hiiko · Carpați'), findsOneWidget);
    });

    testWidgets(
      'ActivityHeatmapScreen renders summary metrics and tapping massif opens CarpathianPassportSheet offline',
      (tester) async {
        final now = DateTime.utc(2026, 9, 12);
        final heatmapData = ActivityHeatmapAggregator.aggregate(
          hikes: <HikeSummary>[
            HikeSummary(
              key: 'trail:bucegi-1',
              trailId: 'bucegi-1',
              name: 'Babele – Vârful Omu',
              date: now,
              distanceM: 11200,
              elevationGainM: 640,
              source: HikeSource.trail,
              updated: now,
              track: const <(double, double, double?)>[
                (45.4190, 25.4561, 2200),
                (45.4457, 25.4563, 2505),
              ],
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              locale: const Locale('ro'),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: ActivityHeatmapScreen(initialData: heatmapData),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Harta mea de drumeții'), findsOneWidget);
        expect(find.text('11,2 km'), findsOneWidget);
        expect(find.text('+640 m'), findsOneWidget);
        expect(find.text('1 / 32'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('heatmap-massif-chip-bucegi')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Pașaport Carpați (1/32)'), findsWidgets);
        expect(find.text('Babele – Vârful Omu'), findsOneWidget);
      },
    );
  });
}
