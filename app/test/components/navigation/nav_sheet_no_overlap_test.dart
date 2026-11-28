import 'package:fl_chart/fl_chart.dart' show FlSpot;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/components/navigation/nav_button_row.dart'
    show NavSheetElevationToggleController;
import 'package:hiiko/components/navigation/nav_sheet_metrics.dart';
import 'package:hiiko/components/navigation/nav_stats_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/gps_pace_coaster.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';

/// Real [NavStatsSheet] (with internal Pauză/Termină & header status chip),
/// sized with the same [computeNavSheetSnaps] the navigation screen uses.
class _Harness extends StatefulWidget {
  const _Harness({
    required this.navProvider,
    required this.statsProvider,
    required this.toggle,
    required this.sheetController,
    required this.solar,
    required this.trail,
    this.isRecording = false,
    this.alertStrip = _StripState.calm,
  });

  final _StripState alertStrip;

  final NavigationProvider navProvider;
  final NavigationStatsNotifierProvider statsProvider;
  final NavSheetElevationToggleController toggle;
  final DraggableScrollableController sheetController;
  final ValueNotifier<TrailSolarForecast?> solar;
  final Trail trail;
  final bool isRecording;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  double? _stripHeight;
  final _activeHikers = ValueNotifier<int?>(null);
  late final _power = ValueNotifier<MountainPowerState>(
    widget.alertStrip == _StripState.farPreview
        ? MountainPowerState.stationaryCabanaSleep
        : MountainPowerState.movingActive,
  );
  late final _far = ValueNotifier<double?>(
    widget.alertStrip == _StripState.farPreview ? 4200 : null,
  );
  late final _offTrail = ValueNotifier<OffTrailRerouteResult?>(
    widget.alertStrip == _StripState.offTrail ? _reroute() : null,
  );
  late final _gps = ValueNotifier<GpsSignalState>(
    widget.alertStrip == _StripState.calm
        ? GpsSignalState.good
        : GpsSignalState.degraded,
  );
  final _acc = ValueNotifier<double>(8);
  final _loading = ValueNotifier<bool>(false);
  final _eta = ValueNotifier<EtaSnapshot?>(null);
  final _live = ValueNotifier<double?>(null);
  final _spots = ValueNotifier<List<FlSpot>?>(null);
  final _warmup = ValueNotifier<({bool locked, int count, int total})>((
    locked: true,
    count: 3,
    total: 3,
  ));

  @override
  void dispose() {
    _activeHikers.dispose();
    _power.dispose();
    _far.dispose();
    _offTrail.dispose();
    _gps.dispose();
    _acc.dispose();
    _loading.dispose();
    _eta.dispose();
    _live.dispose();
    _spots.dispose();
    _warmup.dispose();
    super.dispose();
  }

  NavSheetSnaps snaps(BuildContext context) => computeNavSheetSnaps(
    screenHeight: MediaQuery.sizeOf(context).height,
    screenWidth: MediaQuery.sizeOf(context).width,
    bottomInset: MediaQuery.paddingOf(context).bottom,
    isRecording: widget.isRecording,
    textScaler: MediaQuery.textScalerOf(context),
    textTheme: Theme.of(context).textTheme,
    statusStripHeight: _stripHeight,
  );

  @override
  Widget build(BuildContext context) {
    final s = snaps(context);
    return ListenableBuilder(
      listenable: widget.toggle,
      builder: (context, _) => Scaffold(
        body: Stack(
          children: [
            NavStatsSheet(
              sheetController: widget.sheetController,
              sheetMinSize: s.min,
              statsSnapSize: s.stats,
              elevationSheetSize: s.elevation,
              sheetAtElevationSize: widget.toggle.sheetAtElevationSize,
              showingElevation: widget.toggle.showingElevation,
              isRecording: widget.isRecording,
              unit: 'metric',
              isRo: true,
              trailAsync: AsyncValue<Trail>.data(widget.trail),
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
              solarForecastListenable: widget.solar,
              liveTrackMeters: _live,
              offTrailChartSpots: _spots,
              warmupStateListenable: _warmup,
              showingAccessRoute: false,
              onToggleAccessRoute: () {},
              onSnoozeOffTrail: () {},
              onTogglePause: () {},
              onConfirmExit: () {},
              onOpenMenu: () {},
              onToggleElevation: () => widget.toggle.toggle(
                sheetController: widget.sheetController,
                elevationSheetSize: s.elevation,
                statsSnapSize: s.stats,
              ),
              onStatusStripHeightChanged: (h) {
                if (mounted && h != _stripHeight) {
                  setState(() => _stripHeight = h);
                }
              },
            ),
            Positioned(
              top: 8,
              right: 8,
              child: TextButton(
                key: const ValueKey('test-toggle-elevation-btn'),
                onPressed: () => widget.toggle.toggle(
                  sheetController: widget.sheetController,
                  elevationSheetSize: s.elevation,
                  statsSnapSize: s.stats,
                ),
                child: const Text('elev'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _StripState { calm, offTrail, farPreview }

OffTrailRerouteResult _reroute() => OffTrailRerouteResult(
  mode: OffTrailMode.minClimb,
  points: const [],
  rejoinPoint: Geographic(lat: 47, lon: 11),
  rejoinAlongTrackM: 100,
  rejoinEleM: 1000,
  distanceM: 300,
  estimatedSeconds: 400,
  ascentM: 42,
  descentM: 10,
  maxSlopeDeg: 12,
  avoidedSteepHazard: false,
  initialBearingDeg: 90,
  instruction: '',
  slopeAdvice: '',
);

Trail _trailWithProfile() {
  final pts = <Wpt>[
    for (var i = 0; i < 60; i++)
      Wpt(lat: 47.0 + i * 0.0003, lon: 11.0, ele: 1000 + i * 8.0 + (i % 7) * 3),
  ];
  final gpx = Gpx()
    ..trks = [
      Trk(trksegs: [Trkseg(trkpts: pts)]),
    ];
  return Trail.empty().copyWith(
    id: 't1',
    name: 'T',
    distance: 5000,
    expand: TrailExpand(gpx: gpx),
  );
}

TrailSolarForecast _forecast() => TrailSolarForecast(
  status: LightSafetyStatus.daylightSafe,
  finishRidgeSunset: RidgeSunsetResult(
    ridgeSunset: DateTime(2026, 11, 19, 17, 5),
    astroSunset: DateTime(2026, 11, 19, 17, 30),
    civilDusk: DateTime(2026, 11, 19, 18, 0),
    ridgeHorizonDeg: 8,
    minutesBeforeAstroSunset: 25,
    partialDemCoverage: false,
  ),
  ridgeShadeAlongM: null,
  ridgeShadeTime: null,
  astroSunsetAlongM: null,
  civilDuskAlongM: null,
  nightRemainingDistanceM: 0,
);

Rect? _visible(Rect r, Rect clip) {
  final i = r.intersect(clip);
  return (i.width <= 0 || i.height <= 0) ? null : i;
}

bool _transparent(WidgetTester tester, Element e) {
  var hidden = false;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Opacity && w.opacity == 0) {
      hidden = true;
      return false;
    }
    return true;
  });
  return hidden;
}

/// Every visible text (stats values/labels, sunset, trip summary, chart axis
/// labels) inside the sheet must stay clear of the button row.
void _expectClear(
  WidgetTester tester, {
  required String where,
  required Set<String> allowed,
  bool requireText = true,
}) {
  final sheetViewport = tester.getRect(
    find.byType(SingleChildScrollView).first,
  );
  final buttons = <Rect>[
    for (final key in const ['nav-pause-btn', 'nav-exit-btn'])
      if (find.byKey(ValueKey(key)).evaluate().isNotEmpty)
        tester.getRect(find.byKey(ValueKey(key))),
  ];
  final buttonRow = buttons.reduce((a, b) => a.expandToInclude(b));
  final texts = find.descendant(
    of: find.byKey(const ValueKey('nav-primary-stats-row')),
    matching: find.byType(Text),
  );
  var checked = 0;
  for (final element in texts.evaluate()) {
    if (_transparent(tester, element)) continue;
    final text = (element.widget as Text).data ?? '';
    if (text.isEmpty || allowed.contains(text)) continue;
    final box = element.renderObject! as RenderBox;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final vis = _visible(rect, sheetViewport);
    if (vis == null) continue;
    checked++;
    expect(
      vis.overlaps(buttonRow),
      isFalse,
      reason: '"$text" $vis intersects buttons $buttonRow at $where',
    );
  }
  if (requireText) {
    expect(checked, greaterThan(0), reason: 'no text checked at $where');
  }
}

/// Ahem (the test font) is far wider than real text, so chips/labels can
/// overflow horizontally; only vertical overflow of the sheet is a real
/// signal here.
void _ignoreHorizontalOverflow() {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.toString();
    if (text.contains('overflowed') && text.contains('on the right')) return;
    original?.call(details);
  };
  addTearDown(() => FlutterError.onError = original);
}

void main() {
  test(
    'elevation snap always exceeds the stats snap (chart button never a no-op)',
    () {
      for (final stats in [0.2, 0.3, 0.46, 0.52, 0.6, 0.8]) {
        for (final rec in [false, true]) {
          expect(
            computeNavSheetElevationSize(isRecording: rec, statsSize: stats),
            greaterThan(stats),
          );
        }
      }
    },
  );

  const response = NavigateResponse(
    shape: <List<double>>[],
    maneuvers: <NavigateManeuver>[],
  );
  final navProvider = navigationProvider(response);
  final statsProvider = navigationStatsProvider(response);

  final configs = <({String label, Size size, EdgeInsets padding})>[
    (label: '375x667', size: const Size(375, 667), padding: EdgeInsets.zero),
    (
      label: '390x844',
      size: const Size(390, 844),
      padding: const EdgeInsets.only(top: 47, bottom: 34),
    ),
    (
      label: '430x932',
      size: const Size(430, 932),
      padding: const EdgeInsets.only(top: 59, bottom: 34),
    ),
    (
      label: '844x390 landscape',
      size: const Size(844, 390),
      padding: const EdgeInsets.only(left: 47, right: 47, bottom: 21),
    ),
  ];

  for (final cfg in configs) {
    for (final scale in const [1.0, 2.0]) {
      for (final rec in const [false, true]) {
        testWidgets(
          'no text under the button row at any snap, ${cfg.label} x$scale${rec ? ' recording' : ''}',
          (tester) async {
            _ignoreHorizontalOverflow();
            tester.view.physicalSize = cfg.size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final toggle = NavSheetElevationToggleController(
              initialShowingElevation: false,
            );
            final controller = DraggableScrollableController();
            final solar = ValueNotifier<TrailSolarForecast?>(_forecast());
            addTearDown(toggle.dispose);
            addTearDown(solar.dispose);

            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  expeditionBatteryModeProvider.overrideWith((_) => false),
                  unitProvider.overrideWithValue('metric'),
                ],
                child: MediaQuery(
                  data: MediaQueryData(
                    size: cfg.size,
                    padding: cfg.padding,
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: MaterialApp(
                    locale: const Locale('ro'),
                    localizationsDelegates: const [
                      AppLocalizations.delegate,
                      GlobalMaterialLocalizations.delegate,
                      GlobalWidgetsLocalizations.delegate,
                      GlobalCupertinoLocalizations.delegate,
                    ],
                    supportedLocales: const [Locale('ro'), Locale('en')],
                    home: _Harness(
                      navProvider: navProvider,
                      statsProvider: statsProvider,
                      toggle: toggle,
                      sheetController: controller,
                      solar: solar,
                      trail: _trailWithProfile(),
                      isRecording: rec,
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final h = cfg.size.height;
            final snaps = computeNavSheetSnaps(
              screenHeight: h,
              screenWidth: cfg.size.width,
              bottomInset: cfg.padding.bottom,
              isRecording: rec,
              textScaler: TextScaler.linear(scale),
              textTheme: Theme.of(tester.element(find.byType(Scaffold)))
                  .textTheme,
            );
            expect(snaps.min, lessThanOrEqualTo(0.6 + 1e-9));
            expect(
              snaps.stats,
              lessThanOrEqualTo((h < 500 ? 0.8 : 0.6) + 1e-9),
            );
            expect(snaps.stats, greaterThan(snaps.min));

            var scrolled = false;
            Future<void> scrollToEndIfNeeded(double need, double snap) async {
              scrolled = false;
              // Content taller than the ceiling can't rest above the buttons; it
              // must still be reachable by scrolling to its end (bottom spacer).
              if (need <= snap + 1e-6) return;
              final scroll = tester.state<ScrollableState>(
                find.descendant(
                  of: find.byType(NavStatsSheet),
                  matching: find.byType(Scrollable),
                ),
              );
              scroll.position.jumpTo(scroll.position.maxScrollExtent);
              scrolled = true;
              await tester.pumpAndSettle();
            }

            // Snap 1: collapsed.
            await scrollToEndIfNeeded(snaps.minNeed, snaps.min);
            _expectClear(
              tester,
              where: '${cfg.label} x$scale min',
              allowed: const {},
              requireText: !scrolled,
            );

            // Snap 2: stats page expanded.
            controller.jumpTo(snaps.stats);
            await tester.pumpAndSettle();
            await scrollToEndIfNeeded(snaps.statsNeed, snaps.stats);
            _expectClear(
              tester,
              where: '${cfg.label} x$scale stats',
              allowed: const {},
              requireText: !scrolled,
            );

            // Snap 3: elevation page (trip summary + chart + axis labels).
            await tester.tap(
              find.byKey(const ValueKey('test-toggle-elevation-btn')),
            );
            await tester.pumpAndSettle();
            expect(toggle.showingElevation, isTrue);
            await scrollToEndIfNeeded(snaps.elevationNeed, snaps.elevation);
            _expectClear(
              tester,
              where: '${cfg.label} x$scale elevation',
              allowed: const {},
              requireText: !scrolled && !rec,
            );
          },
        );
      }
    }
  }

  for (final cfg in configs) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets(
        'header status chip clears stats and Pauza/Termina buttons at collapsed snap, ${cfg.label} x$scale',
        (tester) async {
          _ignoreHorizontalOverflow();
          tester.view.physicalSize = cfg.size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final toggle = NavSheetElevationToggleController(
            initialShowingElevation: false,
          );
          final controller = DraggableScrollableController();
          final solar = ValueNotifier<TrailSolarForecast?>(_forecast());
          addTearDown(toggle.dispose);
          addTearDown(solar.dispose);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                expeditionBatteryModeProvider.overrideWith((_) => false),
                unitProvider.overrideWithValue('metric'),
              ],
              child: MediaQuery(
                data: MediaQueryData(
                  size: cfg.size,
                  padding: cfg.padding,
                  textScaler: TextScaler.linear(scale),
                ),
                child: MaterialApp(
                  locale: const Locale('ro'),
                  localizationsDelegates: const [
                    AppLocalizations.delegate,
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  supportedLocales: const [Locale('ro'), Locale('en')],
                  home: _Harness(
                    navProvider: navProvider,
                    statsProvider: statsProvider,
                    toggle: toggle,
                    sheetController: controller,
                    solar: solar,
                    trail: _trailWithProfile(),
                    alertStrip: _StripState.offTrail,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final chip = find.byKey(const ValueKey('nav-header-chip-gps-lost'));
          expect(chip, findsOneWidget);
          final chipRect = tester.getRect(chip);
          final statsRect = tester.getRect(
            find.byKey(const ValueKey('nav-primary-stats-row')),
          );
          final pauseRect = tester.getRect(
            find.byKey(const ValueKey('nav-pause-btn')),
          );
          final exitRect = tester.getRect(
            find.byKey(const ValueKey('nav-exit-btn')),
          );

          expect(chipRect.overlaps(statsRect), isFalse);
          expect(chipRect.overlaps(pauseRect), isFalse);
          expect(chipRect.overlaps(exitRect), isFalse);
        },
      );
    }
  }
}
