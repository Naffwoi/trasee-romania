
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hiiko/components/journal/journal_season_comparison_card.dart';
import 'package:hiiko/components/journal/tug_of_war_stat_bar.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/util/journal/season_comparison_calculator.dart';

HikeSummary _hike({
  required String key,
  required DateTime date,
  double distanceKm = 10.0,
  double elevationGainM = 500.0,
}) {
  return HikeSummary(
    key: key,
    name: 'Hike $key',
    date: date,
    distanceM: distanceKm * 1000.0,
    elevationGainM: elevationGainM,
    track: const [],
    source: HikeSource.device,
    updated: date,
  );
}

Widget _wrapCard({
  required Locale locale,
  required Widget child,
  ThemeMode themeMode = ThemeMode.light,
}) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    theme: ThemeData.light(useMaterial3: true),
    darkTheme: ThemeData.dark(useMaterial3: true),
    themeMode: themeMode,
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: child,
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('ro');
  });

  group('SeasonComparisonCalculator', () {
    test('compares YTD vs full season accurately for referenceDate 2026-02-15', () {
      final ref = DateTime(2026, 2, 15);
      final hikes = [
        _hike(key: 'h-2026-jan', date: DateTime(2026, 1, 20), distanceKm: 40, elevationGainM: 1200),
        _hike(key: 'h-2025-jan', date: DateTime(2025, 1, 18), distanceKm: 30, elevationGainM: 900),
        _hike(key: 'h-2025-aug', date: DateTime(2025, 8, 10), distanceKm: 200, elevationGainM: 6500),
        // Excluded from both 2026 and 2025:
        _hike(key: 'h-2024-jan', date: DateTime(2024, 1, 5), distanceKm: 99, elevationGainM: 3000),
      ];

      final ytd = SeasonComparisonCalculator.calculate(
        hikes,
        referenceDate: ref,
        mode: SeasonCompareMode.yearToDate,
      );

      expect(ytd.mode, SeasonCompareMode.yearToDate);
      expect(ytd.referenceDate, ref);
      expect(ytd.currentSeason.year, 2026);
      expect(ytd.currentSeason.distanceKm, 40.0);
      expect(ytd.currentSeason.elevationGainM, 1200.0);
      expect(ytd.currentSeason.activityCount, 1);

      expect(ytd.previousSeason.year, 2025);
      expect(ytd.previousSeason.distanceKm, 30.0);
      expect(ytd.previousSeason.elevationGainM, 900.0);
      expect(ytd.previousSeason.activityCount, 1);
      expect(ytd.currentSeason.distanceKm, greaterThan(ytd.previousSeason.distanceKm));

      final full = SeasonComparisonCalculator.calculate(
        hikes,
        referenceDate: ref,
        mode: SeasonCompareMode.fullSeason,
      );

      expect(full.mode, SeasonCompareMode.fullSeason);
      expect(full.currentSeason.distanceKm, 40.0);
      expect(full.previousSeason.distanceKm, 230.0);
      expect(full.previousSeason.elevationGainM, 7400.0);
      expect(full.previousSeason.activityCount, 2);
    });

    test('YTD boundary includes month==ref.month && day<=ref.day and excludes day>ref.day', () {
      final ref = DateTime(2026, 2, 15);
      final hikes = [
        _hike(key: 'y26-on', date: DateTime(2026, 2, 15, 23, 30), distanceKm: 12),
        _hike(key: 'y26-after', date: DateTime(2026, 2, 16, 0, 1), distanceKm: 50),
        _hike(key: 'y25-on', date: DateTime(2025, 2, 15, 18, 0), distanceKm: 15),
        _hike(key: 'y25-after', date: DateTime(2025, 2, 16, 8, 0), distanceKm: 60),
      ];

      final ytd = SeasonComparisonCalculator.calculate(
        hikes,
        referenceDate: ref,
        mode: SeasonCompareMode.yearToDate,
      );

      expect(ytd.currentSeason.distanceKm, 12.0);
      expect(ytd.currentSeason.activityCount, 1);
      expect(ytd.previousSeason.distanceKm, 15.0);
      expect(ytd.previousSeason.activityCount, 1);
    });

    test('longestStreakDays counts consecutive unique days and resets on a 1-day gap', () {
      final ref = DateTime(2026, 3, 1);
      final hikes = [
        // Streak 1: Jan 10, Jan 11 (two hikes same day), Jan 12, Jan 13 -> 4 days
        _hike(key: 's1-10', date: DateTime(2026, 1, 10, 9)),
        _hike(key: 's1-11a', date: DateTime(2026, 1, 11, 8)),
        _hike(key: 's1-11b', date: DateTime(2026, 1, 11, 15)),
        _hike(key: 's1-12', date: DateTime(2026, 1, 12, 10)),
        _hike(key: 's1-13', date: DateTime(2026, 1, 13, 11)),
        // 1-day gap on Jan 14, then 2-day run Jan 15..16
        _hike(key: 's2-15', date: DateTime(2026, 1, 15, 9)),
        _hike(key: 's2-16', date: DateTime(2026, 1, 16, 9)),
      ];

      final summary = SeasonComparisonCalculator.calculate(
        hikes,
        referenceDate: ref,
      );

      expect(summary.currentSeason.longestStreakDays, 4);
      expect(summary.currentSeason.activityCount, 7);
    });

    test('longestStreakDays returns 0 for empty hikes and 1 for single day', () {
      final empty = SeasonComparisonCalculator.calculate(
        const [],
        referenceDate: DateTime(2026, 2, 15),
      );
      expect(empty.currentSeason.longestStreakDays, 0);
      expect(empty.previousSeason.longestStreakDays, 0);

      final single = SeasonComparisonCalculator.calculate(
        [_hike(key: 'one', date: DateTime(2026, 1, 4))],
        referenceDate: DateTime(2026, 2, 15),
      );
      expect(single.currentSeason.longestStreakDays, 1);
    });

    test('winterDays counts distinct unique days in Dec-Mar or winter-tagged hikes', () {
      final ref = DateTime(2026, 12, 20);
      final hikes = [
        // Jan 5 (two hikes -> 1 unique winter day)
        _hike(key: 'w-jan5a', date: DateTime(2026, 1, 5, 9)),
        _hike(key: 'w-jan5b', date: DateTime(2026, 1, 5, 14)),
        // Feb 20 -> +1
        _hike(key: 'w-feb20', date: DateTime(2026, 2, 20)),
        // Mar 15 -> +1
        _hike(key: 'w-mar15', date: DateTime(2026, 3, 15)),
        // Jul 10 (not winter unless tagged) -> 0
        _hike(key: 'summer', date: DateTime(2026, 7, 10)),
        // Oct 15 (tagged winter explicitly) -> +1
        _hike(key: 'tagged-winter', date: DateTime(2026, 10, 15)),
        // Dec 12 -> +1
        _hike(key: 'w-dec12', date: DateTime(2026, 12, 12)),
      ];

      final summary = SeasonComparisonCalculator.calculate(
        hikes,
        referenceDate: ref,
        winterHikeKeys: const {'tagged-winter'},
      );

      expect(summary.currentSeason.winterDays, 5);
    });

    test('computes recentCompanions by unique days in current season when provided', () {
      final ref = DateTime(2026, 2, 15);
      final hikes = [
        _hike(key: 'h1', date: DateTime(2026, 1, 10, 9)),
        _hike(key: 'h2', date: DateTime(2026, 1, 10, 16)),
        _hike(key: 'h3', date: DateTime(2026, 1, 12, 9)),
        _hike(key: 'h4', date: DateTime(2026, 2, 1, 9)),
      ];

      final summary = SeasonComparisonCalculator.calculate(
        hikes,
        referenceDate: ref,
        companionsByHikeKey: const {
          'h1': ['Ana', 'Vlad'],
          'h2': ['Ana'], // same day Jan 10 -> Ana still 1 day so far
          'h3': ['Ana', 'Mara'],
          'h4': ['Ana', 'Vlad'],
        },
      );

      expect(summary.recentCompanions, [
        (name: 'Ana', daysCount: 3),
        (name: 'Vlad', daysCount: 2),
        (name: 'Mara', daysCount: 1),
      ]);
    });
  });

  group('JournalSeasonComparisonCard', () {
    final sampleHikes = [
      _hike(key: '26-1', date: DateTime(2026, 1, 10), distanceKm: 18, elevationGainM: 900),
      _hike(key: '26-2', date: DateTime(2026, 1, 11), distanceKm: 22, elevationGainM: 1100),
      _hike(key: '25-1', date: DateTime(2025, 1, 15), distanceKm: 30, elevationGainM: 800),
      _hike(key: '25-2', date: DateTime(2025, 8, 12), distanceKm: 200, elevationGainM: 5200),
    ];

    testWidgets('renders overflow-free at 320px width in EN and toggles YTD/Full season', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var tappedCompare = false;

      await tester.pumpWidget(
        _wrapCard(
          locale: const Locale('en'),
          child: JournalSeasonComparisonCard(
            hikes: sampleHikes,
            referenceDate: DateTime(2026, 2, 15),
            companionsByHikeKey: const {
              '26-1': ['Ana', 'Vlad'],
              '26-2': ['Ana'],
            },
            onCompareTap: () => tappedCompare = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Season comparison'), findsOneWidget);
      expect(find.byType(TugOfWarStatBar), findsNWidgets(2));
      expect(find.text('Distance'), findsOneWidget);
      expect(find.text('Elevation gain'), findsOneWidget);
      expect(find.text('Longest streak: 2 days'), findsOneWidget);
      expect(find.text('Winter days: 2'), findsOneWidget);
      expect(find.text('Went with'), findsOneWidget);
      expect(find.textContaining('Ana'), findsOneWidget);
      expect(find.text('30.0 km'), findsOneWidget);
      expect(find.text('40.0 km'), findsOneWidget);

      await tester.tap(find.text('Full season'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('230 km'), findsOneWidget);

      await tester.tap(find.text('Compare hikes'));
      await tester.pumpAndSettle();
      expect(tappedCompare, isTrue);
    });

    testWidgets('renders overflow-free at 320px width in RO', (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrapCard(
          locale: const Locale('ro'),
          child: JournalSeasonComparisonCard(
            hikes: sampleHikes,
            referenceDate: DateTime(2026, 2, 15),
            companionsByHikeKey: const {
              '26-1': ['Ioana'],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Comparație de sezon'), findsOneWidget);
      expect(find.text('Tot sezonul'), findsOneWidget);
      expect(find.text('Cel mai lung șir: 2 zile'), findsOneWidget);
      expect(find.text('Zile de iarnă: 2'), findsOneWidget);
      expect(find.text('Parteneri de tură'), findsOneWidget);
      expect(find.text('Compară ture'), findsOneWidget);
    });

    testWidgets('formats metrics in imperial units without km', (tester) async {
      await tester.pumpWidget(
        _wrapCard(
          locale: const Locale('en'),
          child: JournalSeasonComparisonCard(
            hikes: sampleHikes,
            unit: 'imperial',
            referenceDate: DateTime(2026, 2, 15),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining(' km'), findsNothing);
      expect(find.textContaining(' mi'), findsWidgets);
      expect(find.textContaining(' ft'), findsWidgets);
    });
  });

  // JournalScreen slot K4-3 was removed when JournalScreen was simplified.
}
