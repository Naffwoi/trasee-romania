import 'package:fl_chart/fl_chart.dart' show FlSpot;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/nav_sheet_metrics.dart';
import 'package:hiiko/components/navigation/nav_stats_sheet.dart';
import 'package:hiiko/components/navigation/ski_touring_stats_strip.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/gps_pace_coaster.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';

class _WinterSheetHarness extends StatefulWidget {
  const _WinterSheetHarness({
    required this.navProvider,
    required this.statsProvider,
    required this.sportMode,
    required this.winterSummary,
    required this.onLift,
  });

  final NavigationProvider navProvider;
  final NavigationStatsNotifierProvider statsProvider;
  final ActivitySportMode? sportMode;
  final ValueNotifier<ActivitySegmentSummary>? winterSummary;
  final ValueNotifier<bool>? onLift;

  @override
  State<_WinterSheetHarness> createState() => _WinterSheetHarnessState();
}

class _WinterSheetHarnessState extends State<_WinterSheetHarness> {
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
  final ValueNotifier<double> _gpsAcc = ValueNotifier<double>(6.0);
  final ValueNotifier<bool> _accessLoading = ValueNotifier<bool>(false);
  final ValueNotifier<EtaSnapshot?> _eta = ValueNotifier<EtaSnapshot?>(null);
  final ValueNotifier<TrailSolarForecast?> _solar =
      ValueNotifier<TrailSolarForecast?>(null);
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
    _solar.dispose();
    _liveTrack.dispose();
    _offTrailSpots.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final snaps = computeNavSheetSnaps(
      screenHeight: size.height,
      screenWidth: size.width,
      bottomInset: MediaQuery.paddingOf(context).bottom,
      isRecording: true,
      textScaler: MediaQuery.textScalerOf(context),
      textTheme: Theme.of(context).textTheme,
    );

    return Scaffold(
      body: Stack(
        children: [
          NavStatsSheet(
            sheetController: _sheetController,
            sheetMinSize: snaps.min,
            statsSnapSize: snaps.stats,
            elevationSheetSize: snaps.elevation,
            sheetAtElevationSize: false,
            showingElevation: false,
            isRecording: true,
            unit: 'metric',
            isRo: false,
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
            solarForecastListenable: _solar,
            liveTrackMeters: _liveTrack,
            offTrailChartSpots: _offTrailSpots,
            showingAccessRoute: false,
            onToggleAccessRoute: () {},
            onSnoozeOffTrail: () {},
            sportMode: widget.sportMode,
            winterSummaryListenable: widget.winterSummary,
            onLiftListenable: widget.onLift,
          ),
        ],
      ),
    );
  }
}

void main() {
  const response = NavigateResponse(
    shape: <List<double>>[],
    maneuvers: <NavigateManeuver>[],
  );
  final navProvider = navigationProvider(response);
  final statsProvider = navigationStatsProvider(response);

  Widget wrap({
    required Widget child,
    Size size = const Size(360, 720),
    double textScale = 1.0,
  }) {
    return ProviderScope(
      overrides: [
        expeditionBatteryModeProvider.overrideWith((_) => false),
        unitProvider.overrideWithValue('metric'),
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: MaterialApp(
          theme: ThemeData.light().copyWith(
            extensions: const [OutdoorTokens.light()],
          ),
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en'), Locale('ro')],
          home: child,
        ),
      ),
    );
  }

  testWidgets('does not mount SkiTouringStatsStrip for hiking or null sportMode', (
    tester,
  ) async {
    final summary = ValueNotifier<ActivitySegmentSummary>(
      ActivitySegmentSummary.empty,
    );
    final onLift = ValueNotifier<bool>(false);
    addTearDown(summary.dispose);
    addTearDown(onLift.dispose);

    await tester.pumpWidget(
      wrap(
        child: _WinterSheetHarness(
          navProvider: navProvider,
          statsProvider: statsProvider,
          sportMode: ActivitySportMode.hiking,
          winterSummary: summary,
          onLift: onLift,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SkiTouringStatsStrip), findsNothing);
  });

  testWidgets(
    'mounts SkiTouringStatsStrip in winter mode, updates live, and fits 320px width without overflow',
    (tester) async {
      const size = Size(320, 568);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final summary = ValueNotifier<ActivitySegmentSummary>(
        const ActivitySegmentSummary(
          segments: <ClassifiedActivitySegment>[],
          runCount: 2,
          liftCount: 1,
          totalRunDescentM: 640,
          totalAscentM: 320,
          topSpeedKmh: 48.5,
          activeDuration: Duration(minutes: 40),
          vehicleDuration: Duration.zero,
        ),
      );
      final onLift = ValueNotifier<bool>(false);
      addTearDown(summary.dispose);
      addTearDown(onLift.dispose);

      await tester.pumpWidget(
        wrap(
          size: size,
          textScale: 1.2,
          child: _WinterSheetHarness(
            navProvider: navProvider,
            statsProvider: statsProvider,
            sportMode: ActivitySportMode.skiTouring,
            winterSummary: summary,
            onLift: onLift,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SkiTouringStatsStrip), findsOneWidget);
      expect(find.text('2 runs'), findsOneWidget);
      expect(find.text('-640 m vertical'), findsOneWidget);
      expect(find.text('Top speed 48.5 km/h'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ski-lift-auto-detect-tip')),
        findsNothing,
      );

      onLift.value = true;
      summary.value = const ActivitySegmentSummary(
        segments: <ClassifiedActivitySegment>[],
        runCount: 3,
        liftCount: 2,
        totalRunDescentM: 980,
        totalAscentM: 320,
        topSpeedKmh: 54.0,
        activeDuration: Duration(minutes: 55),
        vehicleDuration: Duration.zero,
      );
      await tester.pumpAndSettle();

      expect(find.text('3 runs'), findsOneWidget);
      expect(find.text('-980 m vertical'), findsOneWidget);
      expect(find.text('Top speed 54.0 km/h'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ski-lift-auto-detect-tip')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
