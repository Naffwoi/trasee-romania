import 'package:fl_chart/fl_chart.dart' show FlSpot;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/nav_button_row.dart'
    show NavSheetElevationToggleController;
import 'package:hiiko/components/navigation/nav_elevation_panel.dart';
import 'package:hiiko/components/navigation/nav_sheet_metrics.dart';
import 'package:hiiko/components/navigation/nav_stats_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/gps_pace_coaster.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';

class _TestSheetHarness extends StatefulWidget {
  const _TestSheetHarness({
    required this.navProvider,
    required this.statsProvider,
    required this.toggleController,
    required this.solarForecast,
    this.isRecording = false,
  });

  final NavigationProvider navProvider;
  final NavigationStatsNotifierProvider statsProvider;
  final NavSheetElevationToggleController toggleController;
  final ValueNotifier<TrailSolarForecast?> solarForecast;
  final bool isRecording;

  @override
  State<_TestSheetHarness> createState() => _TestSheetHarnessState();
}

class _TestSheetHarnessState extends State<_TestSheetHarness> {
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  final ValueNotifier<int?> _activeHikers = ValueNotifier<int?>(null);
  final ValueNotifier<MountainPowerState> _powerState =
      ValueNotifier<MountainPowerState>(MountainPowerState.movingActive);
  final ValueNotifier<double?> _farPreview = ValueNotifier<double?>(null);
  final ValueNotifier<OffTrailRerouteResult?> _offTrail =
      ValueNotifier<OffTrailRerouteResult?>(null);
  final ValueNotifier<GpsSignalState> _gpsSignal =
      ValueNotifier<GpsSignalState>(GpsSignalState.good);
  final ValueNotifier<double> _gpsAcc = ValueNotifier<double>(8.0);
  final ValueNotifier<bool> _accessLoading = ValueNotifier<bool>(false);
  final ValueNotifier<EtaSnapshot?> _eta = ValueNotifier<EtaSnapshot?>(
    const EtaSnapshot(
      remainingDistanceM: 3200,
      remainingSeconds: 3600,
      arrivalTimeFormatted: '14:20',
      remainingAscentM: 250,
      remainingDescentM: 120,
      currentEleM: 1450,
      currentGradePct: 8,
      progressRatio: 0.4,
      nextPeak: null,
      paceFactor: 1.0,
    ),
  );
  final ValueNotifier<double?> _liveTrack = ValueNotifier<double?>(null);
  final ValueNotifier<List<FlSpot>?> _offTrailSpots =
      ValueNotifier<List<FlSpot>?>(null);

  @override
  void dispose() {
    _sheetController.dispose();
    _activeHikers.dispose();
    _powerState.dispose();
    _farPreview.dispose();
    _offTrail.dispose();
    _gpsSignal.dispose();
    _gpsAcc.dispose();
    _accessLoading.dispose();
    _eta.dispose();
    _liveTrack.dispose();
    _offTrailSpots.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final snaps = computeNavSheetSnaps(
      screenHeight: size.height,
      screenWidth: size.width,
      bottomInset: bottomInset,
      isRecording: widget.isRecording,
      textScaler: MediaQuery.textScalerOf(context),
      textTheme: Theme.of(context).textTheme,
    );
    final sheetMinSize = snaps.min;
    final statsSnapSize = snaps.stats;
    final elevationSheetSize = snaps.elevation;

    return ListenableBuilder(
      listenable: widget.toggleController,
      builder: (context, _) {
        return Scaffold(
          body: Stack(
            children: [
              NavStatsSheet(
                sheetController: _sheetController,
                sheetMinSize: sheetMinSize,
                statsSnapSize: statsSnapSize,
                elevationSheetSize: elevationSheetSize,
                sheetAtElevationSize:
                    widget.toggleController.sheetAtElevationSize,
                showingElevation: widget.toggleController.showingElevation,
                isRecording: widget.isRecording,
                unit: 'metric',
                isRo: true,
                trailAsync: const AsyncValue<Trail>.loading(),
                navProviderInstance: widget.navProvider,
                statsProviderInstance: widget.statsProvider,
                activeHikersListenable: _activeHikers,
                powerStateListenable: _powerState,
                farPreviewDistanceListenable: _farPreview,
                offTrailListenable: _offTrail,
                gpsSignalStateListenable: _gpsSignal,
                effectiveGpsAccuracyListenable: _gpsAcc,
                accessRouteLoadingListenable: _accessLoading,
                etaListenable: _eta,
                solarForecastListenable: widget.solarForecast,
                liveTrackMeters: _liveTrack,
                offTrailChartSpots: _offTrailSpots,
                showingAccessRoute: false,
                onToggleAccessRoute: () {},
                onSnoozeOffTrail: () {},
                onTogglePause: () {},
                onConfirmExit: () {},
                onToggleElevation: () => widget.toggleController.toggle(
                  sheetController: _sheetController,
                  elevationSheetSize: elevationSheetSize,
                  statsSnapSize: statsSnapSize,
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: TextButton(
                  key: const ValueKey('test-toggle-elevation-btn'),
                  onPressed: () => widget.toggleController.toggle(
                    sheetController: _sheetController,
                    elevationSheetSize: elevationSheetSize,
                    statsSnapSize: statsSnapSize,
                  ),
                  child: const Text('elev'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

Widget _wrapApp({
  required Widget child,
  required Size size,
  EdgeInsets padding = EdgeInsets.zero,
  Locale locale = const Locale('ro'),
}) {
  return ProviderScope(
    overrides: [expeditionBatteryModeProvider.overrideWith((_) => false)],
    child: MediaQuery(
      data: MediaQueryData(size: size, padding: padding),
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('ro'), Locale('en')],
        home: child,
      ),
    ),
  );
}

TrailSolarForecast _makeForecast({
  required LightSafetyStatus status,
  required DateTime sunsetLocal,
}) {
  return TrailSolarForecast(
    status: status,
    finishRidgeSunset: RidgeSunsetResult(
      ridgeSunset: sunsetLocal,
      astroSunset: sunsetLocal.add(const Duration(minutes: 25)),
      civilDusk: sunsetLocal.add(const Duration(minutes: 55)),
      ridgeHorizonDeg: 8.0,
      minutesBeforeAstroSunset: 25,
      partialDemCoverage: false,
    ),
    ridgeShadeAlongM: null,
    ridgeShadeTime: null,
    astroSunsetAlongM: null,
    civilDuskAlongM: null,
    nightRemainingDistanceM: 0.0,
  );
}

void main() {
  const response = NavigateResponse(
    shape: <List<double>>[],
    maneuvers: <NavigateManeuver>[],
  );
  final navProvider = navigationProvider(response);
  final statsProvider = navigationStatsProvider(response);

  group('N1 BC: collapsed sheet does not overlap Pauza/Termina buttons with stats or sunset note', () {
    for (final cfg in <({String label, Size size, EdgeInsets padding})>[
      (
        label: '375x667 (iPhone SE)',
        size: const Size(375, 667),
        padding: EdgeInsets.zero,
      ),
      (
        label: '430x932 (iPhone 15 Pro Max)',
        size: const Size(430, 932),
        padding: const EdgeInsets.only(top: 59, bottom: 34),
      ),
    ]) {
      testWidgets('no overlap at ${cfg.label}', (tester) async {
        tester.view.physicalSize = cfg.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final toggle = NavSheetElevationToggleController(
          initialShowingElevation: false,
        );
        final sunset = DateTime.now().add(const Duration(hours: 3));
        final solar = ValueNotifier<TrailSolarForecast?>(
          _makeForecast(
            status: LightSafetyStatus.daylightSafe,
            sunsetLocal: sunset,
          ),
        );
        addTearDown(toggle.dispose);
        addTearDown(solar.dispose);

        await tester.pumpWidget(
          _wrapApp(
            size: cfg.size,
            padding: cfg.padding,
            child: _TestSheetHarness(
              navProvider: navProvider,
              statsProvider: statsProvider,
              toggleController: toggle,
              solarForecast: solar,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final statsRect = tester.getRect(
          find.byKey(const ValueKey('nav-primary-stats-row')),
        );
        final sunsetRect = tester.getRect(
          find.byKey(const ValueKey('nav-sunset-stat')),
        );
        final pauseRect = tester.getRect(
          find.byKey(const ValueKey('nav-pause-btn')),
        );
        final exitRect = tester.getRect(
          find.byKey(const ValueKey('nav-exit-btn')),
        );

        for (final btn in [('pause', pauseRect), ('exit', exitRect)]) {
          expect(
            btn.$2.overlaps(statsRect),
            isFalse,
            reason:
                '${btn.$1} button (${btn.$2}) must not intersect primary stats row ($statsRect) at ${cfg.label}',
          );
          expect(
            btn.$2.overlaps(sunsetRect),
            isFalse,
            reason:
                '${btn.$1} button (${btn.$2}) must not intersect sunset note ($sunsetRect) at ${cfg.label}',
          );
        }
      });
    }

    testWidgets('no overlap in recording mode at 375x667 (iPhone SE)', (
      tester,
    ) async {
      const size = Size(375, 667);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final toggle = NavSheetElevationToggleController(
        initialShowingElevation: false,
      );
      final solar = ValueNotifier<TrailSolarForecast?>(null);
      addTearDown(toggle.dispose);
      addTearDown(solar.dispose);

      await tester.pumpWidget(
        _wrapApp(
          size: size,
          child: _TestSheetHarness(
            navProvider: navProvider,
            statsProvider: statsProvider,
            toggleController: toggle,
            solarForecast: solar,
            isRecording: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final statsRect = tester.getRect(
        find.byKey(const ValueKey('nav-primary-stats-row')),
      );
      final pauseRect = tester.getRect(
        find.byKey(const ValueKey('nav-pause-btn')),
      );
      final exitRect = tester.getRect(
        find.byKey(const ValueKey('nav-exit-btn')),
      );

      for (final btn in [('pause', pauseRect), ('exit', exitRect)]) {
        expect(btn.$2.overlaps(statsRect), isFalse);
      }
    });
  });

  group(
    'N15 BC: rapid elevation toggle does not race-clamp sheet ceiling',
    () {
      testWidgets(
        'toggling elevation->stats->elevation within 150ms keeps sheetAtElevationSize true',
        (tester) async {
          const size = Size(390, 844);
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final toggle = NavSheetElevationToggleController(
            initialShowingElevation: true,
          );
          final solar = ValueNotifier<TrailSolarForecast?>(null);
          addTearDown(toggle.dispose);
          addTearDown(solar.dispose);

          await tester.pumpWidget(
            _wrapApp(
              size: size,
              child: _TestSheetHarness(
                navProvider: navProvider,
                statsProvider: statsProvider,
                toggleController: toggle,
                solarForecast: solar,
              ),
            ),
          );
          await tester.pump();

          // Tap 1: Elevation -> Stats (starts 300ms shrink).
          await tester.tap(
            find.byKey(const ValueKey('test-toggle-elevation-btn')),
          );
          await tester.pump(const Duration(milliseconds: 150));
          expect(toggle.showingElevation, isFalse);

          // Tap 2: Stats -> Elevation before Tap 1's 300ms finishes.
          await tester.tap(
            find.byKey(const ValueKey('test-toggle-elevation-btn')),
          );
          await tester.pump();
          expect(toggle.showingElevation, isTrue);
          expect(toggle.sheetAtElevationSize, isTrue);

          // Advance past Tap 1's original 300ms window and settle Tap 2.
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pump(const Duration(milliseconds: 250));

          expect(toggle.showingElevation, isTrue);
          expect(
            toggle.sheetAtElevationSize,
            isTrue,
            reason:
                'Stale completion from Tap 1 must not lower sheetAtElevationSize while showingElevation is true',
          );
        },
      );
    },
  );

  group('D2/D06 single sunset source note in navigation stats', () {
    const sampleEta = EtaSnapshot(
      remainingDistanceM: 3200,
      remainingSeconds: 1800,
      arrivalTimeFormatted: '15:10',
      remainingAscentM: 250,
      remainingDescentM: 120,
      currentEleM: 1450,
      currentGradePct: 8,
      progressRatio: 0.4,
      nextPeak: null,
      paceFactor: 1.0,
    );

    testWidgets('shows nav_sunset_note_ok in RO when margin >= 60 min', (
      tester,
    ) async {
      final sunsetLocal = DateTime.now().add(const Duration(hours: 3));
      final hhmm = formatClock(sunsetLocal);
      final solar = ValueNotifier<TrailSolarForecast?>(
        _makeForecast(
          status: LightSafetyStatus.daylightSafe,
          sunsetLocal: sunsetLocal,
        ),
      );
      final eta = ValueNotifier<EtaSnapshot?>(sampleEta);
      addTearDown(solar.dispose);
      addTearDown(eta.dispose);

      await tester.pumpWidget(
        _wrapApp(
          size: const Size(390, 844),
          locale: const Locale('ro'),
          child: Scaffold(
            body: NavSunsetStat(
              solarForecastListenable: solar,
              etaListenable: eta,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('nav-sunset-stat')), findsOneWidget);
      expect(
        find.text(
          'Apus la $hhmm. Ajungi la vârf la 15:10, ai timp de coborâre.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'shows nav_sunset_note_tight in RO when twilightWarning and EN variants',
      (tester) async {
        final sunsetSafe = DateTime.now().add(const Duration(hours: 3));
        final sunsetTight = DateTime.now().add(const Duration(minutes: 40));
        final hhmmTight = formatClock(sunsetTight);
        final hhmmSafe = formatClock(sunsetSafe);

        final solar = ValueNotifier<TrailSolarForecast?>(
          _makeForecast(
            status: LightSafetyStatus.twilightWarning,
            sunsetLocal: sunsetTight,
          ),
        );
        final eta = ValueNotifier<EtaSnapshot?>(sampleEta);
        addTearDown(solar.dispose);
        addTearDown(eta.dispose);

        await tester.pumpWidget(
          _wrapApp(
            size: const Size(390, 844),
            locale: const Locale('ro'),
            child: Scaffold(
              body: NavSunsetStat(
                solarForecastListenable: solar,
                etaListenable: eta,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.text('Apus la $hhmmTight. Ajungi la vârf la 15:10, grăbește-te.'),
          findsOneWidget,
        );

        await tester.pumpWidget(
          _wrapApp(
            size: const Size(390, 844),
            locale: const Locale('en'),
            child: Scaffold(
              body: NavSunsetStat(
                solarForecastListenable: solar,
                etaListenable: eta,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.text('Sunset at $hhmmTight. Reach top at 15:10, hurry up.'),
          findsOneWidget,
        );

        solar.value = _makeForecast(
          status: LightSafetyStatus.daylightSafe,
          sunsetLocal: sunsetSafe,
        );
        await tester.pump();
        expect(
          find.text(
            'Sunset at $hhmmSafe. Reach top at 15:10, enough daylight to descend.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'shows headlamp note (never grăbește-te) when now is already after sunset, and turn-back note when ETA crosses sunset while sun is still up',
      (tester) async {
        final nowAfter = DateTime(2026, 11, 27, 23, 4);
        final pastSunset = DateTime(2026, 11, 27, 16, 38);
        final solar = ValueNotifier<TrailSolarForecast?>(
          _makeForecast(
            status: LightSafetyStatus.nightDanger,
            sunsetLocal: pastSunset,
          ),
        );
        final eta = ValueNotifier<EtaSnapshot?>(sampleEta);
        addTearDown(solar.dispose);
        addTearDown(eta.dispose);

        await tester.pumpWidget(
          _wrapApp(
            size: const Size(390, 844),
            locale: const Locale('ro'),
            child: Scaffold(
              body: NavSunsetStat(
                solarForecastListenable: solar,
                etaListenable: eta,
                clock: () => nowAfter,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.text('Soarele a apus. Ai nevoie de frontală.'),
          findsOneWidget,
        );
        expect(find.textContaining('grăbește-te'), findsNothing);

        final nowBefore = DateTime(2026, 11, 27, 16, 0);
        final sunsetSoon = DateTime(2026, 11, 27, 16, 38);
        solar.value = _makeForecast(
          status: LightSafetyStatus.nightDanger,
          sunsetLocal: sunsetSoon,
        );
        eta.value = const EtaSnapshot(
          remainingDistanceM: 3200,
          remainingSeconds: 3600,
          arrivalTimeFormatted: '17:00',
          remainingAscentM: 250,
          remainingDescentM: 120,
          currentEleM: 1450,
          currentGradePct: 8,
          progressRatio: 0.4,
          nextPeak: null,
          paceFactor: 1.0,
        );
        await tester.pumpWidget(
          _wrapApp(
            size: const Size(390, 844),
            locale: const Locale('ro'),
            child: Scaffold(
              body: NavSunsetStat(
                solarForecastListenable: solar,
                etaListenable: eta,
                clock: () => nowBefore,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.text(
            'Apus la 16:38. Ajungi după apus (17:00), ia în calcul să te întorci.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('grăbește-te'), findsNothing);

        // Pre-dawn darkness (e.g. 00:28 AM, >10h before today's 16:37 sunset
        // with LightSafetyStatus.nightDanger): never tell hiker "grăbește-te"
        // for a sunset 16 hours away — show headlamp warning instead.
        final preDawnNow = DateTime(2026, 11, 28, 0, 28);
        final todayAfternoonSunset = DateTime(2026, 11, 28, 16, 37);
        final nightForecast = TrailSolarForecast(
          status: LightSafetyStatus.nightDanger,
          finishRidgeSunset: RidgeSunsetResult(
            ridgeSunset: todayAfternoonSunset.toUtc(),
            astroSunset: todayAfternoonSunset.toUtc(),
            civilDusk: todayAfternoonSunset.toUtc().add(
              const Duration(minutes: 25),
            ),
            ridgeHorizonDeg: 2.0,
            minutesBeforeAstroSunset: 0,
            partialDemCoverage: false,
          ),
          ridgeShadeAlongM: null,
          ridgeShadeTime: null,
          astroSunsetAlongM: null,
          civilDuskAlongM: null,
          nightRemainingDistanceM: 8300,
        );
        await tester.pumpWidget(
          _wrapApp(
            size: const Size(390, 844),
            locale: const Locale('ro'),
            child: Scaffold(
              body: NavSunsetStat(
                solarForecastListenable: ValueNotifier<TrailSolarForecast?>(
                  nightForecast,
                ),
                etaListenable: eta,
                clock: () => preDawnNow,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.text('Soarele a apus. Ai nevoie de frontală.'),
          findsOneWidget,
        );
        expect(find.textContaining('grăbește-te'), findsNothing);
      },
    );
  });

  group('N1 sheet metrics formula & bounds', () {
    test(
      'clamps min size to [0.2, 0.4] and maintains stats snap >= min + 0.06',
      () {
        // Very tall tablet -> clamps at 0.2.
        final tall = computeNavSheetMinSize(
          screenHeight: 1400,
          bottomInset: 0,
          isRecording: false,
        );
        expect(tall, 0.2);
        expect(computeNavSheetStatsSize(tall), 0.3);

        // Compact screen with high text scale -> clamps at 0.4, stats >= 0.46.
        final tiny = computeNavSheetMinSize(
          screenHeight: 500,
          bottomInset: 34,
          isRecording: false,
          textScaleFactor: 1.5,
        );
        expect(tiny, 0.4);
        expect(computeNavSheetStatsSize(tiny), closeTo(0.46, 1e-6));

        final navSe = computeNavSheetMinSize(
          screenHeight: 667,
          bottomInset: 0,
          isRecording: false,
        );
        final recSe = computeNavSheetMinSize(
          screenHeight: 667,
          bottomInset: 0,
          isRecording: true,
        );
        expect(recSe, lessThan(navSe));
        expect(navSe, closeTo(224.0 / 667.0, 1e-6));
        expect(recSe, closeTo(180.0 / 667.0, 1e-6));
      },
    );
  });
}
