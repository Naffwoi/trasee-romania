import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/ski_touring_stats_strip.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/routes/trail_source_select_screen.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/health/calorie_estimator.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class _OfflineStatus extends OnlineStatus {
  @override
  bool build() => false;

  @override
  Future<bool> refresh() async => false;
}

class _MemorySmartOutdoorPrefsStore implements SmartOutdoorPrefsStore {
  SmartOutdoorPrefs _prefs = const SmartOutdoorPrefs();

  @override
  Future<SmartOutdoorPrefs> load() async => _prefs;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    _prefs = prefs;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    _prefs = transform(_prefs);
    return _prefs;
  }
}

List<CalorieTrackSample> _syntheticClimb({
  double speedKmh = 4.0,
  double gradePct = 10.0,
  Duration duration = const Duration(hours: 1),
  int steps = 60,
}) {
  final speedMps = speedKmh / 3.6;
  final dtSec = duration.inSeconds / steps;
  final dsMeters = speedMps * dtSec;
  final dEleMeters = dsMeters * (gradePct / 100.0);
  const metersPerDegLat = 111320.0;

  final start = DateTime.utc(2026, 11, 26, 9, 0);
  return <CalorieTrackSample>[
    for (var i = 0; i <= steps; i++)
      CalorieTrackSample(
        lat: 45.5 + (dsMeters * i) / metersPerDegLat,
        lon: 25.5,
        elevationM: 1200.0 + dEleMeters * i,
        time: start.add(Duration(milliseconds: (dtSec * 1000 * i).round())),
      ),
  ];
}

Widget _wrapStrip({
  required Widget child,
  Locale locale = const Locale('en'),
  double width = 360,
  double textScale = 1.0,
  ThemeData? theme,
}) {
  return MaterialApp(
    theme: theme ?? ThemeData.light().copyWith(extensions: const [OutdoorTokens.light()]),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 640),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Center(
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
}

void main() {
  group('SkiTouringStatsStrip', () {
    testWidgets('renders runs, descent vertical, and top speed without lift tip when off', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapStrip(
          locale: const Locale('en'),
          child: const SkiTouringStatsStrip(
            runCount: 3,
            descentMeters: 1240,
            topSpeedKmh: 54.2,
            onLiftDetected: false,
          ),
        ),
      );

      final l10n = AppLocalizations.of(
        tester.element(find.byType(SkiTouringStatsStrip)),
      )!;
      expect(find.text(l10n.winterStatsRunsCount(3)), findsOneWidget);
      expect(find.text(l10n.winterStatsDescentM(1240)), findsOneWidget);
      expect(find.text(l10n.winterStatsTopSpeed('54.2')), findsOneWidget);
      expect(find.text(l10n.winterLiftAutoDetectTip), findsNothing);
    });

    testWidgets('shows calm lift auto-detect tip when onLiftDetected is true', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapStrip(
          locale: const Locale('ro'),
          child: const SkiTouringStatsStrip(
            runCount: 3,
            descentMeters: 1240,
            topSpeedKmh: 54.2,
            onLiftDetected: true,
          ),
        ),
      );

      final l10n = AppLocalizations.of(
        tester.element(find.byType(SkiTouringStatsStrip)),
      )!;
      expect(find.text(l10n.winterStatsRunsCount(3)), findsOneWidget);
      expect(find.text(l10n.winterStatsDescentM(1240)), findsOneWidget);
      expect(find.text(l10n.winterStatsTopSpeed('54,2')), findsOneWidget);
      expect(find.text(l10n.winterLiftAutoDetectTip), findsOneWidget);
    });

    testWidgets('renders cleanly at 320px width and 1.3x text scale with zero overflow', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapStrip(
          locale: const Locale('ro'),
          width: 320,
          textScale: 1.3,
          theme: ThemeData.light().copyWith(extensions: const [OutdoorTokens.sun()]),
          child: const SkiTouringStatsStrip(
            runCount: 12,
            descentMeters: 3480,
            topSpeedKmh: 78.6,
            onLiftDetected: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(SkiTouringStatsStrip)),
      )!;
      expect(find.text(l10n.winterStatsRunsCount(12)), findsOneWidget);
      expect(find.text(l10n.winterLiftAutoDetectTip), findsOneWidget);
    });
  });

  group('CalorieEstimator — winter snow sportMode hook', () {
    test('skiTouring uses TerrainSurfaceFactor.snow (1.8x) automatically in estimateFromSamples', () {
      final samples = _syntheticClimb();
      final hiking = CalorieEstimator.estimateFromSamples(
        samples,
        sportMode: ActivitySportMode.hiking,
      );
      final skiTouring = CalorieEstimator.estimateFromSamples(
        samples,
        sportMode: ActivitySportMode.skiTouring,
      );
      final explicitSnow = CalorieEstimator.estimateFromSamples(
        samples,
        terrain: TerrainSurfaceFactor.snow,
      );

      expect(skiTouring.totalKcal, closeTo(explicitSnow.totalKcal, 0.001));
      expect(skiTouring.totalKcal, greaterThan(hiking.totalKcal * 1.35));
    });

    test('all winter snow modes use 1.8x in estimateFromSummary unless terrain is explicitly overridden', () {
      for (final mode in [
        ActivitySportMode.skiTouring,
        ActivitySportMode.alpineSki,
        ActivitySportMode.snowboard,
        ActivitySportMode.snowshoe,
      ]) {
        final winter = CalorieEstimator.estimateFromSummary(
          distanceMeters: 6000,
          elevationGainMeters: 700,
          elevationLossMeters: 700,
          duration: const Duration(hours: 2),
          sportMode: mode,
        );
        final explicitSnow = CalorieEstimator.estimateFromSummary(
          distanceMeters: 6000,
          elevationGainMeters: 700,
          elevationLossMeters: 700,
          duration: const Duration(hours: 2),
          terrain: TerrainSurfaceFactor.snow,
        );
        expect(winter.totalKcal, closeTo(explicitSnow.totalKcal, 0.001));
      }

      final explicitAsphalt = CalorieEstimator.estimateFromSummary(
        distanceMeters: 6000,
        elevationGainMeters: 700,
        elevationLossMeters: 700,
        duration: const Duration(hours: 2),
        terrain: TerrainSurfaceFactor.asphalt,
        sportMode: ActivitySportMode.skiTouring,
      );
      final snowOnly = CalorieEstimator.estimateFromSummary(
        distanceMeters: 6000,
        elevationGainMeters: 700,
        elevationLossMeters: 700,
        duration: const Duration(hours: 2),
        terrain: TerrainSurfaceFactor.snow,
      );
      expect(explicitAsphalt.totalKcal, lessThan(snowOnly.totalKcal));
    });
  });

  group('TrailSourceSelectScreen — WinterSportMode selector', () {
    testWidgets('displays sport mode chips and persists selection to SmartOutdoorPrefs', (
      tester,
    ) async {
      final store = _MemorySmartOutdoorPrefsStore();
      final container = ProviderContainer(
        overrides: [
          onlineStatusProvider.overrideWith(_OfflineStatus.new),
          smartOutdoorPrefsStoreProvider.overrideWithValue(store),
          initialSmartOutdoorPrefsProvider.overrideWithValue(
            const SmartOutdoorPrefs(),
          ),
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
            home: TrailSourceSelectScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(TrailSourceSelectScreen)),
      )!;

      expect(find.text(l10n.winterSportModeLabel), findsOneWidget);
      expect(find.text(l10n.winterSportHiking), findsOneWidget);
      expect(find.text(l10n.winterSportSkiTouring), findsOneWidget);
      expect(find.text(l10n.winterSportAlpineSki), findsOneWidget);
      expect(find.text(l10n.winterSportSnowboard), findsOneWidget);
      expect(find.text(l10n.winterSportSnowshoe), findsOneWidget);
      expect(container.read(preferredSportModeProvider), ActivitySportMode.hiking);

      await tester.tap(find.text(l10n.winterSportSkiTouring));
      await tester.pumpAndSettle();

      expect(
        container.read(preferredSportModeProvider),
        ActivitySportMode.skiTouring,
      );
      final persisted = await store.load();
      expect(persisted.preferredSportMode, ActivitySportMode.skiTouring);

      final snowboardChip = find.text(l10n.winterSportSnowboard);
      await tester.ensureVisible(snowboardChip);
      await tester.tap(snowboardChip);
      await tester.pumpAndSettle();

      expect(
        container.read(preferredSportModeProvider),
        ActivitySportMode.snowboard,
      );
      final persistedSecond = await store.load();
      expect(persistedSecond.preferredSportMode, ActivitySportMode.snowboard);
    });
  });
}
