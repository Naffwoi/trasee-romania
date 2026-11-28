import 'package:fl_chart/fl_chart.dart' show FlSpot;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/navigation/nav_banner.dart';
import 'package:hiiko/components/navigation/nav_button_row.dart'
    show NavSheetElevationToggleController;
import 'package:hiiko/components/navigation/nav_right_controls.dart';
import 'package:hiiko/components/navigation/nav_sheet_metrics.dart';
import 'package:hiiko/components/navigation/nav_stats_sheet.dart';
import 'package:hiiko/components/navigation/nav_status_strip.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/routes/navigation_screen.dart'
    show applyTrailMarkingToManeuvers;
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/gps_pace_coaster.dart';
import 'package:hiiko/util/navigation/nav_right_controls_layout.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';

class _NavControlsHarness extends StatefulWidget {
  const _NavControlsHarness({
    required this.navProvider,
    required this.statsProvider,
    required this.toggle,
    required this.sheetController,
    required this.bearing,
    required this.groupSession,
    required this.activeHikers,
    required this.onPause,
    required this.onGroup,
    required this.onSos,
    required this.onExit,
    required this.onMenu,
    required this.solar,
  });

  final NavigationProvider navProvider;
  final NavigationStatsNotifierProvider statsProvider;
  final NavSheetElevationToggleController toggle;
  final DraggableScrollableController sheetController;
  final ValueNotifier<double> bearing;
  final ValueNotifier<GroupSessionModel?> groupSession;
  final ValueNotifier<int?> activeHikers;
  final VoidCallback onPause;
  final VoidCallback onGroup;
  final VoidCallback onSos;
  final VoidCallback onExit;
  final VoidCallback onMenu;
  final ValueNotifier<TrailSolarForecast?> solar;

  @override
  State<_NavControlsHarness> createState() => _NavControlsHarnessState();
}

class _NavControlsHarnessState extends State<_NavControlsHarness> {
  final _mySos = ValueNotifier<SosAlertModel?>(null);
  final _power = ValueNotifier<MountainPowerState>(
    MountainPowerState.movingActive,
  );
  final _far = ValueNotifier<double?>(null);
  final _offTrail = ValueNotifier<OffTrailRerouteResult?>(null);
  final _gps = ValueNotifier<GpsSignalState>(GpsSignalState.good);
  final _acc = ValueNotifier<double>(8);
  final _loading = ValueNotifier<bool>(false);
  final _eta = ValueNotifier<EtaSnapshot?>(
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
  final _altM = ValueNotifier<double?>(1450);
  final _live = ValueNotifier<double?>(1200);
  final _spots = ValueNotifier<List<FlSpot>?>(null);
  final _heading = ValueNotifier<double?>(0.0);
  double? _stripHeight;

  late final Trail _trail = () {
    final pts = <Wpt>[
      for (var i = 0; i < 40; i++)
        Wpt(lat: 45.4 + i * 0.0004, lon: 25.4, ele: 1200 + i * 6.0),
    ];
    final gpx = Gpx()
      ..trks = [
        Trk(trksegs: [Trkseg(trkpts: pts)]),
      ];
    return Trail.empty().copyWith(
      id: 't-ctrl',
      name: 'Bucegi',
      distance: 5000,
      expand: TrailExpand(gpx: gpx),
    );
  }();

  @override
  void dispose() {
    _mySos.dispose();
    _power.dispose();
    _far.dispose();
    _offTrail.dispose();
    _gps.dispose();
    _acc.dispose();
    _loading.dispose();
    _eta.dispose();
    _altM.dispose();
    _live.dispose();
    _spots.dispose();
    _heading.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final snaps = computeNavSheetSnaps(
      screenHeight: size.height,
      screenWidth: size.width,
      bottomInset: padding.bottom,
      isRecording: false,
      textScaler: MediaQuery.textScalerOf(context),
      textTheme: Theme.of(context).textTheme,
      statusStripHeight: _stripHeight,
    );

    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.toggle,
          widget.sheetController,
          widget.bearing,
        ]),
        builder: (context, _) {
          final sheetFrac = widget.sheetController.isAttached
              ? widget.sheetController.size
              : snaps.min;
          final sheetTop = size.height * (1.0 - sheetFrac);
          final bannerBottom = padding.top + 92.0;
          final minTop = bannerBottom + kNavBannerClearance;
          final idealBottom = sheetTop - kNavSheetClearance;
          final avail = idealBottom - minTop;
          final rotated = (widget.bearing.value % 360).abs() >= 1.0;
          final showCompass = rotated && avail >= navControlsColumnHeight(3);
          final count = 2 + (showCompass ? 1 : 0);
          final desiredTop = idealBottom - navControlsColumnHeight(count);
          final rightTop = desiredTop < minTop ? minTop : desiredTop;

          return Stack(
            children: [
              Positioned(
                top: padding.top + 8,
                left: 16,
                right: 16,
                child: NavBanner(
                  maneuvers: const <NavigateManeuver>[
                    NavigateManeuver(
                      instruction: 'Ține banda galbenă spre Vf. Omu',
                      length: 0.45,
                      beginShapeIndex: 0,
                      type: 10,
                    ),
                  ],
                  currentIndex: 0,
                  isArrived: false,
                  unit: 'metric',
                  isRo: true,
                  farPreviewDistanceListenable: _far,
                  offTrailListenable: _offTrail,
                  headingListenable: _heading,
                  fallbackHeading: 0.0,
                  hasSavableTrack: false,
                  savingTrack: false,
                  onSaveRecordedTrack: () {},
                  onLeaveNavigation: () {},
                ),
              ),
              NavStatsSheet(
                sheetController: widget.sheetController,
                sheetMinSize: snaps.min,
                statsSnapSize: snaps.stats,
                elevationSheetSize: snaps.elevation,
                sheetAtElevationSize: widget.toggle.sheetAtElevationSize,
                showingElevation: widget.toggle.showingElevation,
                isRecording: false,
                unit: 'metric',
                isRo: true,
                trailAsync: AsyncValue<Trail>.data(_trail),
                navProviderInstance: widget.navProvider,
                statsProviderInstance: widget.statsProvider,
                activeHikersListenable: widget.activeHikers,
                powerStateListenable: _power,
                farPreviewDistanceListenable: _far,
                offTrailListenable: _offTrail,
                gpsSignalStateListenable: _gps,
                effectiveGpsAccuracyListenable: _acc,
                accessRouteLoadingListenable: _loading,
                etaListenable: _eta,
                solarForecastListenable: widget.solar,
                liveTrackMeters: _live,
                offTrailChartSpots: _spots,
                currentAltitudeMListenable: _altM,
                showingAccessRoute: false,
                onToggleAccessRoute: () {},
                onSnoozeOffTrail: () {},
                onTogglePause: widget.onPause,
                onConfirmExit: widget.onExit,
                onOpenMenu: widget.onMenu,
                onToggleElevation: () => widget.toggle.toggle(
                  sheetController: widget.sheetController,
                  elevationSheetSize: snaps.elevation,
                  statsSnapSize: snaps.stats,
                ),
                onStatusStripHeightChanged: (h) {
                  if (mounted && h != _stripHeight) {
                    setState(() => _stripHeight = h);
                  }
                },
              ),
              Positioned(
                right: 8,
                top: rightTop,
                child: NavRightControlsColumn(
                  show3d: false,
                  showLayers: false,
                  showCompass: showCompass,
                  showRecenter: false,
                  followEnabled: false,
                  compassBearingListenable: widget.bearing,
                  myActiveSosListenable: _mySos,
                  groupSessionListenable: widget.groupSession,
                  onCompassPressed: () {},
                  onRecenterPressed: () {},
                  onSosPressed: widget.onSos,
                  onGroupPressed: widget.onGroup,
                ),
              ),
            ],
          );
        },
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

  group('D2 NavBanner, NavRightControlsColumn, NavStatsSheet & Rule 7', () {
    for (final cfg in const [
      (label: '375x667', size: Size(375, 667), padding: EdgeInsets.zero),
      (
        label: '430x932',
        size: Size(430, 932),
        padding: EdgeInsets.only(top: 59, bottom: 34),
      ),
    ]) {
      testWidgets(
        'D2 right column (SOS + Grup only), dark banner, 3 stats, sunset note, and Pauza/Termina at ${cfg.label}',
        (tester) async {
          tester.view.physicalSize = cfg.size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final sunset = DateTime.now().add(const Duration(hours: 3));
          final solar = ValueNotifier<TrailSolarForecast?>(
            TrailSolarForecast(
              status: LightSafetyStatus.daylightSafe,
              finishRidgeSunset: RidgeSunsetResult(
                ridgeSunset: sunset,
                astroSunset: sunset.add(const Duration(minutes: 25)),
                civilDusk: sunset.add(const Duration(minutes: 55)),
                ridgeHorizonDeg: 6,
                minutesBeforeAstroSunset: 25,
                partialDemCoverage: false,
              ),
              ridgeShadeAlongM: null,
              ridgeShadeTime: null,
              astroSunsetAlongM: null,
              civilDuskAlongM: null,
              nightRemainingDistanceM: 0,
            ),
          );
          final toggle = NavSheetElevationToggleController(
            initialShowingElevation: false,
          );
          final sheetCtrl = DraggableScrollableController();
          final bearing = ValueNotifier<double>(0.0);
          final groupSession = ValueNotifier<GroupSessionModel?>(null);
          final hikers = ValueNotifier<int?>(0);
          var pauseTaps = 0;
          var sosTaps = 0;
          var groupTaps = 0;
          var exitTaps = 0;
          var menuTaps = 0;

          addTearDown(() {
            solar.dispose();
            toggle.dispose();
            sheetCtrl.dispose();
            bearing.dispose();
            groupSession.dispose();
            hikers.dispose();
          });

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                expeditionBatteryModeProvider.overrideWith((_) => false),
                unitProvider.overrideWithValue('metric'),
              ],
              child: MediaQuery(
                data: MediaQueryData(size: cfg.size, padding: cfg.padding),
                child: MaterialApp(
                  locale: const Locale('ro'),
                  localizationsDelegates: const [
                    AppLocalizations.delegate,
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  supportedLocales: AppLocalizations.supportedLocales,
                  home: _NavControlsHarness(
                    navProvider: navProvider,
                    statsProvider: statsProvider,
                    toggle: toggle,
                    sheetController: sheetCtrl,
                    bearing: bearing,
                    groupSession: groupSession,
                    activeHikers: hikers,
                    solar: solar,
                    onPause: () => pauseTaps++,
                    onGroup: () => groupTaps++,
                    onSos: () => sosTaps++,
                    onExit: () => exitTaps++,
                    onMenu: () => menuTaps++,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Dark ink turn banner (borderRadius 20).
          final banner = find.byKey(const ValueKey('nav-banner'));
          expect(banner, findsOneWidget);
          expect(tester.widget<Material>(banner).color, HiikoTokens.ink);

          // Right column: ONLY SOS + Grup icon-only (no 3D, no layers, no waze report).
          final rightCol = find.byType(NavRightControlsColumn);
          expect(
            find.descendant(
              of: rightCol,
              matching: find.byKey(const ValueKey('nav-sos-btn')),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: rightCol,
              matching: find.byKey(const ValueKey('nav-group-btn')),
            ),
            findsOneWidget,
          );
          expect(find.byKey(const ValueKey('nav-3d-btn')), findsNothing);
          expect(find.byKey(const ValueKey('nav-layers-btn')), findsNothing);
          expect(
            find.byKey(const ValueKey('nav-waze-report-btn')),
            findsNothing,
          );
          expect(find.byKey(const ValueKey('nav-more-btn')), findsNothing);
          expect(find.byType(NavCompassButton), findsNothing);

          // Live group session shows green dot + semantics on round Grup button.
          expect(find.byKey(const ValueKey('nav-group-live-dot')), findsNothing);
          groupSession.value = const GroupSessionModel(
            code: 'ABCD1234',
            selfMemberId: 'm1',
            members: <GroupMemberModel>[
              GroupMemberModel(
                memberId: 'm1',
                displayName: 'A',
                colorHex: '#16A34A',
                lat: 45,
                lon: 25,
                isSelf: true,
              ),
              GroupMemberModel(
                memberId: 'm2',
                displayName: 'B',
                colorHex: '#2563EB',
                lat: 45,
                lon: 25,
              ),
              GroupMemberModel(
                memberId: 'm3',
                displayName: 'C',
                colorHex: '#EA580C',
                lat: 45,
                lon: 25,
              ),
            ],
          );
          await tester.pump();
          expect(
            find.byKey(const ValueKey('nav-group-live-dot')),
            findsOneWidget,
          );
          final groupBtn = find.byKey(const ValueKey('nav-group-btn'));
          expect(
            tester.getSemantics(groupBtn).label,
            contains('Grupul tău, 3 persoane'),
          );

          // D2 Primary stats: rămași · până sus · altitudine, plus mint sunset note and … menu.
          expect(find.text('rămași'), findsOneWidget);
          expect(find.text('până sus'), findsOneWidget);
          expect(find.text('altitudine'), findsOneWidget);
          expect(find.text('1 450 m'), findsOneWidget);
          expect(
            find.text(
              'Apus la ${formatClock(sunset)}. Ajungi la vârf la 14:20, ai timp de coborâre.',
            ),
            findsOneWidget,
          );
          expect(find.byKey(const ValueKey('nav-menu-btn')), findsOneWidget);
          expect(find.byKey(const ValueKey('nav-elevation-btn')), findsNothing);
          expect(find.byKey(const ValueKey('nav-map-layers-btn')), findsNothing);
          expect(
            find.byKey(const ValueKey('nav-peak-finder-btn')),
            findsNothing,
          );

          // Taps at collapsed snap.
          await tester.tap(find.byKey(const ValueKey('nav-menu-btn')));
          await tester.tap(find.byKey(const ValueKey('nav-pause-btn')));
          await tester.tap(find.byKey(const ValueKey('nav-exit-btn')));
          await tester.tap(find.byKey(const ValueKey('nav-sos-btn')));
          await tester.tap(groupBtn);
          await tester.pump();
          expect(menuTaps, 1);
          expect(pauseTaps, 1);
          expect(exitTaps, 1);
          expect(sosTaps, 1);
          expect(groupTaps, 1);
        },
      );
    }

    testWidgets(
      'NavSheetHeaderStatusChip enforces priority SOS > GPS lost > sunset > calibrating and hides when modal open',
      (tester) async {
        final gps = ValueNotifier<GpsSignalState>(GpsSignalState.good);
        final acc = ValueNotifier<double>(8.0);
        final sos = ValueNotifier<SosAlertModel?>(null);
        final solar = ValueNotifier<TrailSolarForecast?>(null);
        final warmup = ValueNotifier<({bool locked, int count, int total})>((
          locked: false,
          count: 1,
          total: 3,
        ));
        final modalOpen = ValueNotifier<bool>(false);
        addTearDown(() {
          gps.dispose();
          acc.dispose();
          sos.dispose();
          solar.dispose();
          warmup.dispose();
          modalOpen.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ro'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: NavSheetHeaderStatusChip(
                gpsSignalStateListenable: gps,
                effectiveGpsAccuracyListenable: acc,
                myActiveSosListenable: sos,
                solarForecastListenable: solar,
                warmupStateListenable: warmup,
                isModalSheetOpenListenable: modalOpen,
              ),
            ),
          ),
        );

        // Lowest priority: calibrating (1/3).
        expect(
          find.byKey(const ValueKey('nav-header-chip-calibrating')),
          findsOneWidget,
        );
        expect(find.text('Calibrăm GPS (1/3)'), findsOneWidget);

        // Sunset overrides calibrating.
        final sunset = DateTime(2026, 11, 20, 17, 5);
        solar.value = TrailSolarForecast(
          status: LightSafetyStatus.twilightWarning,
          finishRidgeSunset: RidgeSunsetResult(
            ridgeSunset: sunset,
            astroSunset: sunset,
            civilDusk: sunset,
            ridgeHorizonDeg: 6,
            minutesBeforeAstroSunset: 20,
            partialDemCoverage: false,
          ),
          ridgeShadeAlongM: null,
          ridgeShadeTime: null,
          astroSunsetAlongM: null,
          civilDuskAlongM: null,
          nightRemainingDistanceM: 0,
        );
        await tester.pump();
        expect(
          find.byKey(const ValueKey('nav-header-chip-sunset')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('nav-header-chip-calibrating')),
          findsNothing,
        );

        // GPS lost overrides sunset.
        gps.value = GpsSignalState.degraded;
        await tester.pump();
        expect(
          find.byKey(const ValueKey('nav-header-chip-gps-lost')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('nav-header-chip-sunset')),
          findsNothing,
        );

        // SOS overrides GPS lost.
        sos.value = const SosAlertModel(
          id: 'sos-1',
          lat: 45.4,
          lon: 25.4,
          isMine: true,
        );
        await tester.pump();
        expect(
          find.byKey(const ValueKey('nav-header-chip-sos')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('nav-header-chip-gps-lost')),
          findsNothing,
        );

        // Modal sheet open (D02) hides transient chip completely.
        modalOpen.value = true;
        await tester.pump();
        expect(find.byKey(const ValueKey('nav-header-chip-sos')), findsNothing);
      },
    );

    test('Cross-wave Rule 7: applyTrailMarkingToManeuvers shows Ține banda galbenă', () {
      final ro = lookupAppLocalizations(const Locale('ro'));
      final markedTrail = Trail.empty().copyWith(
        id: 't-mark',
        tags: const <String>['Bucegi', 'Bandă galbenă'],
      );
      const rawManeuvers = <NavigateManeuver>[
        NavigateManeuver(
          instruction: 'Pornește pe traseu spre N',
          length: 1.2,
          beginShapeIndex: 0,
          type: 1,
        ),
        NavigateManeuver(
          instruction: 'Virează stânga',
          length: 0.4,
          beginShapeIndex: 12,
          type: 15,
        ),
        NavigateManeuver(
          instruction: 'Ai ajuns la destinație',
          length: 0.0,
          beginShapeIndex: 25,
          type: 4,
        ),
      ];

      final mapped = applyTrailMarkingToManeuvers(
        rawManeuvers,
        ro,
        markedTrail,
      );
      expect(mapped[0].instruction, 'Ține banda galbenă');
      expect(mapped[1].instruction, contains('Virează stânga'));
      expect(mapped[2].instruction, 'Ai ajuns la destinație');

      final unmarked = applyTrailMarkingToManeuvers(
        rawManeuvers,
        ro,
        Trail.empty(),
      );
      expect(unmarked[0].instruction, 'Pornește pe traseu spre N');
    });
  });
}
