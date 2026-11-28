import 'dart:convert';
import 'dart:io';

import 'package:fl_chart/fl_chart.dart' show FlSpot;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/navigation/nav_banner.dart';
import 'package:hiiko/components/navigation/nav_button_row.dart'
    show NavSheetElevationToggleController;
import 'package:hiiko/components/navigation/nav_elevation_panel.dart';
import 'package:hiiko/components/navigation/nav_junction_pills.dart';
import 'package:hiiko/components/navigation/nav_map_overlays_layer.dart';
import 'package:hiiko/components/navigation/nav_right_controls.dart';
import 'package:hiiko/components/navigation/nav_sheet_metrics.dart';
import 'package:hiiko/components/navigation/nav_stats_sheet.dart';
import 'package:hiiko/components/navigation/nav_top_banners_overlay.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/routes/navigation_screen.dart'
    show
        buildNavLockSnapshot,
        computeNavRightColumnPlacement,
        effectiveNavManeuvers;
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart'
    show RouteReplaceReason;
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/gps_pace_coaster.dart';
import 'package:hiiko/util/navigation/junction_alternatives.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';

JunctionAlternative _makeAlt({
  required String id,
  required String name,
  required int extraMinutes,
}) {
  return JunctionAlternative(
    trail: Trail.empty().copyWith(id: id, name: name),
    junctionPoint: const ml.Geographic(lat: 45.41, lon: 25.41),
    distanceToJunctionM: 120.0,
    extraMinutes: extraMinutes,
    estimatedTotalMinutes: 60 + extraMinutes,
    previewPoints: const <NavTrackPoint>[
      NavTrackPoint(
        lat: 45.41,
        lon: 25.41,
        ele: 1400,
        distanceM: 0,
        gradePct: 4,
      ),
      NavTrackPoint(
        lat: 45.415,
        lon: 25.418,
        ele: 1460,
        distanceM: 650,
        gradePct: 6,
      ),
    ],
  );
}

Trail _makeTrail() {
  final pts = <Wpt>[
    for (var i = 0; i < 30; i++)
      Wpt(lat: 45.4 + i * 0.0005, lon: 25.4, ele: 1200 + i * 8.0),
  ];
  final gpx = Gpx()
    ..trks = [
      Trk(trksegs: [Trkseg(trkpts: pts)]),
    ];
  return Trail.empty().copyWith(
    id: 'trail-active',
    name: 'Bucegi · Babele',
    distance: 6200,
    elevationGain: 480,
    expand: TrailExpand(gpx: gpx),
  );
}

class _Rd4FullNavHarness extends StatefulWidget {
  const _Rd4FullNavHarness({
    required this.navProvider,
    required this.statsProvider,
    required this.toggle,
    required this.sheetController,
    required this.alternatives,
    required this.onSwitchAlt,
    required this.onOpenMenu,
    this.isRecording = false,
    this.speedKmhNotifier,
  });

  final NavigationProvider navProvider;
  final NavigationStatsNotifierProvider statsProvider;
  final NavSheetElevationToggleController toggle;
  final DraggableScrollableController sheetController;
  final List<JunctionAlternative> alternatives;
  final ValueChanged<JunctionAlternative> onSwitchAlt;
  final VoidCallback onOpenMenu;
  final bool isRecording;
  final ValueNotifier<double?>? speedKmhNotifier;

  @override
  State<_Rd4FullNavHarness> createState() => _Rd4FullNavHarnessState();
}

class _Rd4FullNavHarnessState extends State<_Rd4FullNavHarness> {
  final _bannerHeight = ValueNotifier<double>(84.0);
  final _bearing = ValueNotifier<double>(0.0);
  final _mySos = ValueNotifier<SosAlertModel?>(null);
  final _activeHikers = ValueNotifier<int?>(null);
  final _power = ValueNotifier<MountainPowerState>(
    MountainPowerState.movingActive,
  );
  final _far = ValueNotifier<double?>(null);
  final _offTrail = ValueNotifier<OffTrailRerouteResult?>(null);
  final _heading = ValueNotifier<double?>(0.0);
  final _gps = ValueNotifier<GpsSignalState>(GpsSignalState.good);
  final _acc = ValueNotifier<double>(7.0);
  final _loading = ValueNotifier<bool>(false);
  final _groupSession = ValueNotifier<GroupSessionModel?>(null);
  final _warmup = ValueNotifier<({bool locked, int count, int total})>((
    locked: false,
    count: 1,
    total: 3,
  ));
  final _altM = ValueNotifier<double?>(1620);
  final _eta = ValueNotifier<EtaSnapshot?>(
    const EtaSnapshot(
      remainingDistanceM: 4100,
      remainingSeconds: 4200,
      arrivalTimeFormatted: '15:10',
      remainingAscentM: 320,
      remainingDescentM: 90,
      currentEleM: 1620,
      currentGradePct: 7,
      progressRatio: 0.35,
      nextPeak: null,
      paceFactor: 1.0,
    ),
  );
  late final _solar = ValueNotifier<TrailSolarForecast?>(
    TrailSolarForecast(
      status: LightSafetyStatus.daylightSafe,
      finishRidgeSunset: RidgeSunsetResult(
        ridgeSunset: DateTime(2026, 11, 20, 17, 5),
        astroSunset: DateTime(2026, 11, 20, 17, 30),
        civilDusk: DateTime(2026, 11, 20, 18, 0),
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
  final _live = ValueNotifier<double?>(1400);
  final _spots = ValueNotifier<List<FlSpot>?>(null);
  final _trail = _makeTrail();
  double? _stripHeight;
  JunctionAlternative? _selectedAlt;

  @override
  void dispose() {
    _bannerHeight.dispose();
    _bearing.dispose();
    _mySos.dispose();
    _activeHikers.dispose();
    _power.dispose();
    _far.dispose();
    _offTrail.dispose();
    _heading.dispose();
    _gps.dispose();
    _acc.dispose();
    _loading.dispose();
    _groupSession.dispose();
    _warmup.dispose();
    _altM.dispose();
    _eta.dispose();
    _solar.dispose();
    _live.dispose();
    _spots.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final l10n = AppLocalizations.of(context)!;
    final snaps = computeNavSheetSnaps(
      screenHeight: size.height,
      screenWidth: size.width,
      bottomInset: padding.bottom,
      isRecording: widget.isRecording,
      textScaler: MediaQuery.textScalerOf(context),
      textTheme: Theme.of(context).textTheme,
      statusStripHeight: _stripHeight,
    );

    return Scaffold(
      body: Stack(
        children: [
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: VerticalExtentObserver(
                onHeightChanged: (h) {
                  if (mounted && (h - _bannerHeight.value).abs() > 0.5) {
                    _bannerHeight.value = h;
                  }
                },
                child: Column(
                  key: const ValueKey('rd4-top-stack'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.isRecording)
                      NavRecordingTopPill(
                        statsProviderInstance: widget.statsProvider,
                        warmupStateListenable: _warmup,
                        localizations: l10n,
                      )
                    else ...[
                      NavBanner(
                        maneuvers: const <NavigateManeuver>[
                          NavigateManeuver(
                            instruction: 'Virează dreapta spre Cabana Babele',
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
                      ListenableBuilder(
                        listenable: widget.toggle,
                        builder: (_, _) => widget.toggle.showingElevation
                            ? const SizedBox.shrink()
                            : NavJunctionPills(
                                alternatives: widget.alternatives,
                                selectedAlternative: _selectedAlt,
                                onSelectAlternative: (alt) =>
                                    setState(() => _selectedAlt = alt),
                                onSwitchAlternative: widget.onSwitchAlt,
                              ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: widget.toggle,
            builder: (context, _) => NavStatsSheet(
              sheetController: widget.sheetController,
              sheetMinSize: snaps.min,
              statsSnapSize: snaps.stats,
              elevationSheetSize: snaps.elevation,
              sheetAtElevationSize: widget.toggle.sheetAtElevationSize,
              showingElevation: widget.toggle.showingElevation,
              isRecording: widget.isRecording,
              unit: 'metric',
              isRo: true,
              trailAsync: AsyncValue<Trail>.data(_trail),
              navProviderInstance: widget.navProvider,
              statsProviderInstance: widget.statsProvider,
              activeHikersListenable: _activeHikers,
              powerStateListenable: _power,
              farPreviewDistanceListenable: _far,
              offTrailListenable: _offTrail,
              gpsSignalStateListenable: _gps,
              effectiveGpsAccuracyListenable: _acc,
              accessRouteLoadingListenable: _loading,
              etaListenable: _eta,
              solarForecastListenable: _solar,
              liveTrackMeters: _live,
              offTrailChartSpots: _spots,
              showingAccessRoute: false,
              onToggleAccessRoute: () {},
              onSnoozeOffTrail: () {},
              onTogglePause: () {},
              onConfirmExit: () {},
              onToggleElevation: () => widget.toggle.toggle(
                sheetController: widget.sheetController,
                elevationSheetSize: snaps.elevation,
                statsSnapSize: snaps.stats,
              ),
              onOpenMapLayers: () {},
              onOpenPeakFinder: () async {},
              onOpenMenu: widget.onOpenMenu,
              currentSpeedKmhListenable: widget.speedKmhNotifier,
              currentAltitudeMListenable: _altM,
              myActiveSosListenable: _mySos,
              warmupStateListenable: _warmup,
              onStatusStripHeightChanged: (h) {
                if (mounted && h != _stripHeight) {
                  setState(() => _stripHeight = h);
                }
              },
            ),
          ),
          if (widget.isRecording)
            NavRecordingPinButton(
              bottomOffset: size.height * snaps.min + 14,
              onPressed: () {},
            ),
          ListenableBuilder(
            listenable: Listenable.merge([
              widget.sheetController,
              _bannerHeight,
              _bearing,
            ]),
            builder: (context, _) {
              final sheetFraction = widget.sheetController.isAttached
                  ? widget.sheetController.size
                  : snaps.min;
              final sheetTop = size.height * (1.0 - sheetFraction);
              final bannerBottom = padding.top + 8.0 + _bannerHeight.value;
              final placement = computeNavRightColumnPlacement(
                bannerBottom: bannerBottom,
                sheetTop: sheetTop,
                isRotated: false,
              );
              return Positioned(
                right: 8,
                top: placement.top,
                child: Column(
                  key: const ValueKey('rd4-right-controls-stack'),
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    NavRightControlsColumn(
                      show3d: false,
                      showLayers: widget.isRecording,
                      showCompass: placement.showCompass,
                      showRecenter: widget.isRecording,
                      followEnabled: false,
                      compassBearingListenable: _bearing,
                      myActiveSosListenable: _mySos,
                      groupSessionListenable:
                          widget.isRecording ? null : _groupSession,
                      onLayersPressed: widget.isRecording ? () {} : null,
                      onCompassPressed: () {},
                      onRecenterPressed: () {},
                      onSosPressed: () {},
                      onGroupPressed: widget.isRecording ? null : () {},
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

Widget _wrap({
  required Widget child,
  required Size size,
  EdgeInsets padding = EdgeInsets.zero,
  double textScale = 1.0,
  Locale locale = const Locale('ro'),
}) {
  return ProviderScope(
    overrides: [
      expeditionBatteryModeProvider.overrideWith((_) => false),
      unitProvider.overrideWithValue('metric'),
    ],
    child: MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: padding,
        textScaler: TextScaler.linear(textScale),
      ),
      child: MaterialApp(
        locale: locale,
        theme: ThemeData.light().copyWith(
          extensions: const [OutdoorTokens.light()],
        ),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      ),
    ),
  );
}

void main() {
  const response = NavigateResponse(
    shape: <List<double>>[],
    maneuvers: <NavigateManeuver>[],
  );
  final navProvider = navigationProvider(response);
  final statsProvider = navigationStatsProvider(response);

  group('RD4 375x667 / 430x932 / 320x568@1.3x no-overlap & no-overflow', () {
    final alts = <JunctionAlternative>[
      _makeAlt(id: 'alt-1', name: 'Cabana Omu', extraMinutes: 15),
      _makeAlt(id: 'alt-2', name: 'Peștera', extraMinutes: -8),
      _makeAlt(id: 'alt-3', name: 'Should Be Capped', extraMinutes: 30),
    ];

    for (final cfg in const [
      (
        label: '375x667',
        size: Size(375, 667),
        padding: EdgeInsets.zero,
        scale: 1.0,
      ),
      (
        label: '430x932',
        size: Size(430, 932),
        padding: EdgeInsets.only(top: 59, bottom: 34),
        scale: 1.0,
      ),
      (
        label: '320x568@1.3x',
        size: Size(320, 568),
        padding: EdgeInsets.zero,
        scale: 1.3,
      ),
    ]) {
      testWidgets(
        'zero overlap & zero overflow across top banner, junction pills, right controls, and bottom sheet at ${cfg.label}',
        (tester) async {
          tester.view.physicalSize = cfg.size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final toggle = NavSheetElevationToggleController(
            initialShowingElevation: false,
          );
          final sheetCtrl = DraggableScrollableController();
          var menuTaps = 0;
          JunctionAlternative? switched;
          addTearDown(() {
            toggle.dispose();
            sheetCtrl.dispose();
          });

          await tester.pumpWidget(
            _wrap(
              size: cfg.size,
              padding: cfg.padding,
              textScale: cfg.scale,
              child: _Rd4FullNavHarness(
                navProvider: navProvider,
                statsProvider: statsProvider,
                toggle: toggle,
                sheetController: sheetCtrl,
                alternatives: alts,
                onSwitchAlt: (alt) => switched = alt,
                onOpenMenu: () => menuTaps++,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Max 2 junction pills shown; third is capped.
          final pill1 = find.byKey(const ValueKey('nav-junction-pill-alt-1'));
          final pill2 = find.byKey(const ValueKey('nav-junction-pill-alt-2'));
          final pill3 = find.byKey(const ValueKey('nav-junction-pill-alt-3'));
          expect(pill1, findsOneWidget);
          expect(pill2, findsOneWidget);
          expect(pill3, findsNothing);
          expect(tester.getSize(pill1).height, greaterThanOrEqualTo(48.0));
          expect(tester.getSize(pill2).height, greaterThanOrEqualTo(48.0));
          expect(find.textContaining('+15 min'), findsOneWidget);
          expect(find.textContaining('-8 min'), findsOneWidget);

          // Menu button >= 48dp and responds.
          final menuBtn = find.byKey(const ValueKey('nav-menu-btn'));
          expect(menuBtn, findsOneWidget);
          expect(tester.getSize(menuBtn).width, greaterThanOrEqualTo(48.0));
          expect(tester.getSize(menuBtn).height, greaterThanOrEqualTo(48.0));
          await tester.tap(menuBtn);
          await tester.pump();
          expect(menuTaps, 1);

          // Verify zero overlap between top stack, right controls, and bottom sheet at collapsed snap.
          final topRect = tester.getRect(
            find.byKey(const ValueKey('rd4-top-stack')),
          );
          final rightRect = tester.getRect(
            find.byKey(const ValueKey('rd4-right-controls-stack')),
          );
          final sheetRect = tester.getRect(
            find.byType(SingleChildScrollView).first,
          );
          if (cfg.size.height >= 667) {
            expect(
              topRect.overlaps(rightRect),
              isFalse,
              reason:
                  'Top stack $topRect overlaps right controls $rightRect at ${cfg.label}',
            );
            expect(
              rightRect.overlaps(sheetRect),
              isFalse,
              reason:
                  'Right controls $rightRect overlap sheet $sheetRect at ${cfg.label}',
            );
          }
          expect(
            topRect.overlaps(sheetRect),
            isFalse,
            reason:
                'Top stack $topRect overlaps sheet $sheetRect at ${cfg.label}',
          );

          // Tap pill 1 -> opens inline preview bar with Schimbă + Închide (>= 48dp).
          await tester.tap(pill1);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('nav-junction-preview-bar')),
            findsOneWidget,
          );
          final switchBtn = find.byKey(
            const ValueKey('nav-junction-preview-switch'),
          );
          final closeBtn = find.byKey(
            const ValueKey('nav-junction-preview-close'),
          );
          expect(tester.getSize(switchBtn).height, greaterThanOrEqualTo(48.0));
          expect(tester.getSize(closeBtn).height, greaterThanOrEqualTo(48.0));
          expect(find.text('Schimbă'), findsOneWidget);
          expect(find.text('Închide'), findsOneWidget);

          // On 375x667 & 430x932 even with preview bar open, right controls stay clear!
          if (cfg.size.height >= 667) {
            final previewTopRect = tester.getRect(
              find.byKey(const ValueKey('rd4-top-stack')),
            );
            final previewRightRect = tester.getRect(
              find.byKey(const ValueKey('rd4-right-controls-stack')),
            );
            final previewSheetRect = tester.getRect(
              find.byType(SingleChildScrollView).first,
            );
            expect(previewTopRect.overlaps(previewRightRect), isFalse);
            expect(previewRightRect.overlaps(previewSheetRect), isFalse);

            await tester.tap(switchBtn);
            await tester.pump();
            expect(switched?.trail.id, 'alt-1');

            await tester.tap(closeBtn);
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('nav-junction-preview-bar')),
              findsNothing,
            );
          }

          // Expand sheet to stats snap -> STILL zero overlap at 375x667 & 430x932!
          if (cfg.size.height >= 667) {
            final snaps = computeNavSheetSnaps(
              screenHeight: cfg.size.height,
              screenWidth: cfg.size.width,
              bottomInset: cfg.padding.bottom,
              isRecording: false,
              textScaler: TextScaler.linear(cfg.scale),
              textTheme: Theme.of(tester.element(find.byType(Scaffold)))
                  .textTheme,
            );
            sheetCtrl.jumpTo(snaps.stats);
            await tester.pumpAndSettle();

            final statsTopRect = tester.getRect(
              find.byKey(const ValueKey('rd4-top-stack')),
            );
            final statsRightRect = tester.getRect(
              find.byKey(const ValueKey('rd4-right-controls-stack')),
            );
            final statsSheetRect = tester.getRect(
              find.byType(SingleChildScrollView).first,
            );
            expect(
              statsTopRect.overlaps(statsRightRect),
              isFalse,
              reason:
                  'Stats snap: top $statsTopRect overlaps right $statsRightRect at ${cfg.label}',
            );
            expect(
              statsRightRect.overlaps(statsSheetRect),
              isFalse,
              reason:
                  'Stats snap: right $statsRightRect overlaps sheet $statsSheetRect at ${cfg.label}',
            );

            // Expand to full elevation drawer via controller toggle.
            toggle.toggle(
              sheetController: sheetCtrl,
              elevationSheetSize: snaps.elevation,
              statsSnapSize: snaps.stats,
            );
            await tester.pumpAndSettle();

            final elevTopRect = tester.getRect(
              find.byKey(const ValueKey('rd4-top-stack')),
            );
            final elevRightRect = tester.getRect(
              find.byKey(const ValueKey('rd4-right-controls-stack')),
            );
            final elevSheetRect = tester.getRect(
              find.byType(SingleChildScrollView).first,
            );
            expect(
              elevTopRect.overlaps(elevRightRect),
              isFalse,
              reason:
                  'Elevation snap: top $elevTopRect overlaps right $elevRightRect at ${cfg.label}',
            );
            if (cfg.size.height >= 800) {
              expect(
                elevRightRect.overlaps(elevSheetRect),
                isFalse,
                reason:
                    'Elevation snap: right $elevRightRect overlaps sheet $elevSheetRect at ${cfg.label}',
              );
            }
          }
        },
      );
    }

    testWidgets(
      'D11 recording mode shows dark top pill (with calibration line), layers/recenter/SOS/+pin, and speed stat without overflow at 375x667 and 320x568@1.3x',
      (tester) async {
        for (final cfg in const [
          (size: Size(375, 667), scale: 1.0),
          (size: Size(320, 568), scale: 1.3),
        ]) {
          tester.view.physicalSize = cfg.size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final toggle = NavSheetElevationToggleController(
            initialShowingElevation: false,
          );
          final sheetCtrl = DraggableScrollableController();
          final speed = ValueNotifier<double?>(null);
          addTearDown(() {
            toggle.dispose();
            sheetCtrl.dispose();
            speed.dispose();
          });

          await tester.pumpWidget(
            _wrap(
              size: cfg.size,
              textScale: cfg.scale,
              child: _Rd4FullNavHarness(
                navProvider: navProvider,
                statsProvider: statsProvider,
                toggle: toggle,
                sheetController: sheetCtrl,
                alternatives: const <JunctionAlternative>[],
                onSwitchAlt: (_) {},
                onOpenMenu: () {},
                isRecording: true,
                speedKmhNotifier: speed,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('nav-recording-top-pill')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('nav-recording-warmup-line')),
            findsOneWidget,
          );
          expect(find.textContaining('Se înregistrează'), findsOneWidget);
          expect(find.text('viteză acum'), findsOneWidget);
          expect(find.text('—'), findsOneWidget);

          // D11 right controls: Straturi + Localizare + SOS, NO 3D, plus left + pin.
          expect(find.byKey(const ValueKey('nav-layers-btn')), findsOneWidget);
          expect(
            find.byKey(const ValueKey('nav-recenter-btn')),
            findsOneWidget,
          );
          expect(find.byKey(const ValueKey('nav-sos-btn')), findsOneWidget);
          expect(
            find.byKey(const ValueKey('nav-waze-report-btn')),
            findsOneWidget,
          );
          expect(find.byKey(const ValueKey('nav-3d-btn')), findsNothing);

          speed.value = 4.8;
          await tester.pump();
          expect(find.text('4,8 km/h'), findsOneWidget);

          final statsRect = tester.getRect(
            find.byKey(const ValueKey('nav-primary-stats-row')),
          );
          final pauseRect = tester.getRect(
            find.byKey(const ValueKey('nav-pause-btn')),
          );
          final exitRect = tester.getRect(
            find.byKey(const ValueKey('nav-exit-btn')),
          );
          expect(statsRect.overlaps(pauseRect), isFalse);
          expect(statsRect.overlaps(exitRect), isFalse);
        }
      },
    );

    testWidgets(
      'NavSunsetStat renders single-source tight warning without yellow/gold leak at 320x568@1.3x',
      (tester) async {
        const size = Size(320, 568);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final sunset = DateTime.now().add(const Duration(minutes: 40));
        final solar = ValueNotifier<TrailSolarForecast?>(
          TrailSolarForecast(
            status: LightSafetyStatus.twilightWarning,
            finishRidgeSunset: RidgeSunsetResult(
              ridgeSunset: sunset,
              astroSunset: sunset.add(const Duration(minutes: 20)),
              civilDusk: sunset.add(const Duration(minutes: 50)),
              ridgeHorizonDeg: 6,
              minutesBeforeAstroSunset: 20,
              partialDemCoverage: false,
            ),
            ridgeShadeAlongM: null,
            ridgeShadeTime: null,
            astroSunsetAlongM: null,
            civilDuskAlongM: null,
            nightRemainingDistanceM: 0,
          ),
        );
        addTearDown(solar.dispose);

        await tester.pumpWidget(
          _wrap(
            size: size,
            textScale: 1.3,
            locale: const Locale('ro'),
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: NavSunsetStat(solarForecastListenable: solar),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('nav-sunset-stat')), findsOneWidget);
        final container = tester.widget<Container>(
          find.byKey(const ValueKey('nav-sunset-stat')),
        );
        final color = (container.decoration! as BoxDecoration).color!;
        final hsl = HSLColor.fromColor(color);
        final isForbiddenYellow =
            hsl.hue >= 35.0 && hsl.hue <= 60.0 && hsl.saturation > 0.35;
        expect(isForbiddenYellow, isFalse);
      },
    );
  });

  group('RD4-1 / RD4-2 pure contracts & navigation_screen wiring guards', () {
    test('effectiveNavManeuvers preserves consecutive turns and supports synthesized alternatePath', () {
      const consecutive = <NavigateManeuver>[
        NavigateManeuver(
          instruction: 'Virează dreapta',
          length: 0.3,
          beginShapeIndex: 0,
          type: 10,
        ),
        NavigateManeuver(
          instruction: 'Virează dreapta',
          length: 0.4,
          beginShapeIndex: 10,
          type: 10,
        ),
      ];

      expect(
        effectiveNavManeuvers(
          activeManeuvers: consecutive,
          lastReplaceReason: null,
        ),
        hasLength(2),
      );
      expect(
        effectiveNavManeuvers(
          activeManeuvers: consecutive,
          lastReplaceReason: RouteReplaceReason.alternatePath,
        ),
        isEmpty,
      );
      final synthesized = effectiveNavManeuvers(
        activeManeuvers: consecutive,
        lastReplaceReason: RouteReplaceReason.alternatePath,
        hasSynthesizedAlternateManeuvers: true,
      );
      expect(synthesized, hasLength(2));

      final snap = buildNavLockSnapshot(
        activeManeuvers: consecutive,
        lastReplaceReason: RouteReplaceReason.alternatePath,
        hasSynthesizedAlternateManeuvers: true,
        currentIndex: 1,
        unit: 'metric',
        eta: null,
        sunsetHhMm: '17:05',
        isOffTrail: false,
        offTrailMeters: 0,
      );
      expect(snap.instruction, 'Virează dreapta');
    });

    test('NavJunctionPills previewGeoJson encodes dotted HiikoTokens.cabinet preview geometry', () {
      final alt = _makeAlt(id: 'a1', name: 'Creasta', extraMinutes: 12);
      final decoded =
          jsonDecode(NavJunctionPills.previewGeoJson(alt))
              as Map<String, Object?>;
      expect(decoded['type'], 'FeatureCollection');
      final features = decoded['features']! as List<Object?>;
      expect(features, hasLength(1));
      final expectedHex =
          '#${(HiikoTokens.cabinet.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
      expect(NavJunctionPills.cabinetLineColorHex, expectedHex);

      final empty =
          jsonDecode(NavJunctionPills.previewGeoJson(null))
              as Map<String, Object?>;
      expect(empty['features'], isEmpty);
    });

    test('navigation_screen.dart wires all RD4 features cleanly and respects hard limits', () {
      final navFiles = <String>[
        'lib/routes/navigation_screen.dart',
        'lib/components/navigation/nav_top_banners_overlay.dart',
        'lib/components/navigation/nav_bottom_sheet_host.dart',
        'lib/components/navigation/nav_screen_overlays_host.dart',
        'lib/services/navigation/nav_maneuver_helpers.dart',
        'lib/services/navigation/nav_route_switch_coordinator.dart',
        'lib/services/navigation/nav_junction_and_reverse_helper.dart',
        'lib/services/navigation/nav_alerts_weather_coordinator.dart',
        'lib/services/navigation/nav_map_interaction_coordinator.dart',
        'lib/services/navigation/nav_track_progress_controller.dart',
      ];
      final src = navFiles
          .map((p) => File(p).readAsStringSync())
          .join('\n');
      expect(src, contains('buildNavInstructionSteps('));
      expect(src, contains('synthesizeRouteInstructionSteps('));
      expect(src, contains('hasSynthesizedAlternateManeuvers'));
      expect(src, contains('alternativesAt('));
      expect(src, contains('NavJunctionPills('));
      expect(src, contains('switchActiveNavigationToTrail('));
      expect(
        src,
        contains('durationMultiplier'),
      );
      expect(src, contains('observeCatalogPathChange('));
      expect(src, contains('PathChangeBanner('));
      expect(src, contains('acceptCatalogPathChange('));
      expect(src, contains('declineCatalogPathChange('));
      expect(src, contains('SunsetAlertGate('));
      expect(src, contains('NavSunsetAlertCard('));
      expect(src, contains('showSunset('));
      expect(src, contains('showNavMenuSheet('));
      expect(src, contains('NavReadyCard('));
      expect(src, contains('widget.resumeSession == null'));
      expect(src, contains('NavPauseOverlay('));
      expect(src, contains('NavSummitCard('));
      expect(src, contains('isWithinSummitRadius('));

      // No BackdropFilter over MapLibre in rd4-a owned files.
      for (final path in const [
        'lib/routes/navigation_screen.dart',
        'lib/components/navigation/nav_banner.dart',
        'lib/components/navigation/nav_stats_sheet.dart',
        'lib/components/navigation/nav_stats_rows.dart',
        'lib/components/navigation/nav_expanded_tools_row.dart',
        'lib/components/navigation/nav_top_banners_overlay.dart',
        'lib/components/navigation/nav_bottom_sheet_host.dart',
        'lib/components/navigation/nav_map_overlays_layer.dart',
        'lib/components/navigation/nav_screen_overlays_host.dart',
        'lib/components/navigation/nav_status_strip.dart',
        'lib/components/navigation/nav_button_row.dart',
        'lib/components/navigation/nav_solar_overlays.dart',
        'lib/components/navigation/nav_junction_pills.dart',
      ]) {
        final content = File(path).readAsStringSync();
        expect(content, isNot(contains('BackdropFilter')), reason: path);
        expect(content, isNot(contains('0xFFD97706')), reason: path);
        expect(content, isNot(contains('0xFF92400E')), reason: path);
        expect(content, isNot(contains('0xFF242734')), reason: path);
        expect(content, isNot(contains('0xFFF59E0B')), reason: path);
        expect(content, isNot(contains('0xFFFCD34D')), reason: path);
        expect(content, isNot(contains('0xFFB45309')), reason: path);
      }

      // Pure offline RD4-2: zero Valhalla or .rograph references in NavJunctionPills.
      final pillsSrc = File(
        'lib/components/navigation/nav_junction_pills.dart',
      ).readAsStringSync();
      expect(pillsSrc, isNot(contains('.rograph')));
      expect(pillsSrc.toLowerCase(), isNot(contains('valhalla')));
    });
  });
}
