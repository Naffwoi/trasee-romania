import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart' hide GpxReader;
import 'package:intl/date_symbol_data_local.dart';
import 'package:hiiko/components/journal/journal_season_comparison_card.dart';
import 'package:hiiko/components/map/track_replay_player_sheet.dart';
import 'package:hiiko/components/navigation/ski_touring_stats_strip.dart';
import 'package:hiiko/components/trail/track_timeline_editor_sheet.dart';
import 'package:hiiko/components/trail/trail_how_it_rides_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/surface_verdict.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/routes/trail_source_select_screen.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart';
import 'package:hiiko/util/gpx/gps_track_cropper.dart'
    show TimedNavTrackPoint;
import 'package:hiiko/util/map/track_replay_engine.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

const Set<int> _kForbiddenSosRedArgb = <int>{
  0xFFDC2626,
  0xFFB62F24,
  0xFFC8261B,
};

bool _isForbiddenYellowOrGold(Color color) {
  if (color.a == 0) return false;
  final hsv = HSVColor.fromColor(color);
  if (hsv.hue >= 35.0 && hsv.hue <= 60.0 && hsv.saturation > 0.35) {
    return true;
  }
  final hsl = HSLColor.fromColor(color);
  if (hsl.hue >= 35.0 && hsl.hue <= 60.0 && hsl.saturation > 0.35) {
    return true;
  }
  return false;
}

bool _isForbiddenSosRed(Color color) {
  final opaque = color.withValues(alpha: 1.0);
  return _kForbiddenSosRedArgb.contains(opaque.toARGB32());
}

class _OfflineStatus extends OnlineStatus {
  @override
  bool build() => false;

  @override
  Future<bool> refresh() async => false;
}

class _MemoryPrefsStore implements SmartOutdoorPrefsStore {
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

TrackReplayEngine _buildReplayEngine() {
  final t0 = DateTime.utc(2026, 2, 14, 9, 0, 0);
  final points = <TimedNavTrackPoint>[
    for (var i = 0; i <= 16; i++)
      TimedNavTrackPoint(
        lat: 45.40 + i * 0.0005,
        lon: 25.50 + i * 0.0002,
        ele: 1200.0 + (i < 8 ? i * 25.0 : (16 - i) * 25.0),
        distanceM: i * 60.0,
        gradePct: i < 8 ? 14.5 : -18.2,
        time: t0.add(Duration(seconds: i * 15)),
      ),
  ];
  final segments = <ClassifiedActivitySegment>[
    ClassifiedActivitySegment(
      id: 'seg_ascent',
      kind: ActivitySegmentKind.ascentSkinning,
      startIndex: 0,
      endIndex: 4,
      startDistanceM: points[0].distanceM,
      endDistanceM: points[4].distanceM,
      elevationGainM: 100.0,
      elevationLossM: 0.0,
      duration: const Duration(seconds: 60),
      avgSpeedMps: 1.5,
      maxSpeedMps: 2.0,
    ),
    ClassifiedActivitySegment(
      id: 'seg_pause',
      kind: ActivitySegmentKind.pause,
      startIndex: 4,
      endIndex: 6,
      startDistanceM: points[4].distanceM,
      endDistanceM: points[6].distanceM,
      elevationGainM: 0.0,
      elevationLossM: 0.0,
      duration: const Duration(seconds: 30),
      avgSpeedMps: 0.1,
      maxSpeedMps: 0.2,
    ),
    ClassifiedActivitySegment(
      id: 'seg_lift',
      kind: ActivitySegmentKind.lift,
      startIndex: 6,
      endIndex: 10,
      startDistanceM: points[6].distanceM,
      endDistanceM: points[10].distanceM,
      elevationGainM: 120.0,
      elevationLossM: 0.0,
      duration: const Duration(seconds: 60),
      avgSpeedMps: 4.0,
      maxSpeedMps: 4.2,
    ),
    ClassifiedActivitySegment(
      id: 'seg_descent',
      kind: ActivitySegmentKind.descentRun,
      startIndex: 10,
      endIndex: 14,
      startDistanceM: points[10].distanceM,
      endDistanceM: points[14].distanceM,
      elevationGainM: 0.0,
      elevationLossM: 180.0,
      duration: const Duration(seconds: 60),
      avgSpeedMps: 10.5,
      maxSpeedMps: 14.2,
    ),
    ClassifiedActivitySegment(
      id: 'seg_vehicle',
      kind: ActivitySegmentKind.vehicleDrive,
      startIndex: 14,
      endIndex: 16,
      startDistanceM: points[14].distanceM,
      endDistanceM: points[16].distanceM,
      elevationGainM: 0.0,
      elevationLossM: 10.0,
      duration: const Duration(seconds: 30),
      avgSpeedMps: 15.0,
      maxSpeedMps: 18.0,
    ),
  ];

  return TrackReplayEngine(
    points: points,
    segments: segments,
    skipLiftsAndPauses: false,
  );
}

Widget _narrowApp({
  required Widget child,
  required ThemeMode themeMode,
  Locale locale = const Locale('ro'),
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
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    themeMode: themeMode,
    builder: (context, inner) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(textScaler: const TextScaler.linear(1.3)),
        child: inner!,
      );
    },
    home: child,
  );
}

void _assertNoForbiddenColorsInTree(WidgetTester tester) {
  for (final box in tester.widgetList<ColoredBox>(find.byType(ColoredBox))) {
    expect(
      _isForbiddenYellowOrGold(box.color),
      isFalse,
      reason: 'ColoredBox used forbidden yellow/gold ${box.color}',
    );
    expect(
      _isForbiddenSosRed(box.color),
      isFalse,
      reason: 'ColoredBox used forbidden SOS red ${box.color}',
    );
  }
  for (final icon in tester.widgetList<Icon>(find.byType(Icon))) {
    final c = icon.color;
    if (c == null) continue;
    expect(
      _isForbiddenYellowOrGold(c),
      isFalse,
      reason: 'Icon(${icon.icon}) used forbidden yellow/gold $c',
    );
    expect(
      _isForbiddenSosRed(c),
      isFalse,
      reason: 'Icon(${icon.icon}) used forbidden SOS red $c',
    );
  }
}

void _assertAllIconButtonsHaveTooltip(WidgetTester tester) {
  for (final button in tester.widgetList<IconButton>(find.byType(IconButton))) {
    expect(
      button.tooltip,
      isNotNull,
      reason: 'IconButton(${button.key}) is missing a tooltip',
    );
    expect(
      button.tooltip!.trim(),
      isNotEmpty,
      reason: 'IconButton(${button.key}) has an empty tooltip',
    );
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ro');
    await initializeDateFormatting('en');
  });

  group('RD12-A2: surfaceFirmnessColor hiiko palette guard', () {
    test('never returns yellow/gold (hue 35°-60°, sat > 0.35) or SOS red', () {
      for (final firmness in SurfaceFirmness.values) {
        final color = surfaceFirmnessColor(firmness);
        expect(
          _isForbiddenYellowOrGold(color),
          isFalse,
          reason:
              'surfaceFirmnessColor($firmness) returned forbidden yellow/gold $color',
        );
        expect(
          _isForbiddenSosRed(color),
          isFalse,
          reason:
              'surfaceFirmnessColor($firmness) returned forbidden SOS red $color',
        );
      }

      expect(surfaceFirmnessColor(SurfaceFirmness.powder), HiikoTokens.cabinet);
      expect(surfaceFirmnessColor(SurfaceFirmness.packed), HiikoTokens.forest);
      expect(
        surfaceFirmnessColor(SurfaceFirmness.granular),
        const Color(0xFFD98B5F),
      );
      expect(
        surfaceFirmnessColor(SurfaceFirmness.icy),
        HiikoTokens.dangerText,
      );
      expect(
        surfaceFirmnessColor(SurfaceFirmness.wet),
        HiikoTokens.textMuted,
      );
      expect(
        surfaceFirmnessColor(SurfaceFirmness.mud),
        const Color(0xFF7A4F38),
      );
    });

    test(
      'owned RD12-A2 source files contain zero forbidden hexes, SOS tokens, or BackdropFilter',
      () {
        const ownedFiles = <String>[
          'lib/components/trail/trail_how_it_rides_card.dart',
          'lib/components/navigation/ski_touring_stats_strip.dart',
          'lib/components/map/track_replay_player_sheet.dart',
          'lib/components/trail/track_timeline_editor_sheet.dart',
          'lib/components/journal/journal_season_comparison_card.dart',
          'lib/routes/trail_source_select_screen.dart',
        ];
        const forbiddenTokens = <String>[
          '0xFFEAB308',
          '0xFFDC2626',
          '0xFFB62F24',
          '0xFFC8261B',
          'HiikoTokens.sos',
          'tokens.statusDanger',
          'BackdropFilter',
        ];

        for (final path in ownedFiles) {
          final content = File(path).readAsStringSync();
          for (final token in forbiddenTokens) {
            expect(
              content.contains(token),
              isFalse,
              reason: '$path must not contain forbidden token "$token"',
            );
          }
        }
      },
    );
  });

  group('RD12-A2: 320x568 @ 1.3x light & dark restyle checks', () {
    for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
        'TrailHowItRidesCard renders cleanly at 320x568 @ 1.3x (${mode.name})',
        (tester) async {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          const verdict = TrailRideVerdict(
            trailId: 'rd12-winter-1',
            firmness: SurfaceFirmness.granular,
            firmnessScores: <SurfaceFirmness, double>{
              SurfaceFirmness.powder: 0.2,
              SurfaceFirmness.packed: 0.25,
              SurfaceFirmness.granular: 0.3,
              SurfaceFirmness.icy: 0.15,
              SurfaceFirmness.wet: 0.1,
            },
            recentVotesCount: 9,
            isWeatherEstimated: false,
            cramponsRecommended: true,
            windHoldRisk: true,
          );

          await tester.pumpWidget(
            _narrowApp(
              themeMode: mode,
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: TrailHowItRidesCard(
                    verdict: verdict,
                    initiallyExpandedPicker: true,
                    onVoteSelected: (_) {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('trail-how-it-rides-card')),
            findsOneWidget,
          );
          final ro = lookupAppLocalizations(const Locale('ro'));
          expect(find.text(ro.rideVerdictTitle), findsOneWidget);
          expect(find.text(ro.rideVerdictVotesCount(9)), findsOneWidget);
          expect(find.text(ro.rideVerdictCramponsAdvisory), findsOneWidget);
          expect(find.text(ro.rideVerdictWindHoldRisk), findsOneWidget);
          _assertNoForbiddenColorsInTree(tester);
          _assertAllIconButtonsHaveTooltip(tester);
        },
      );

      testWidgets(
        'SkiTouringStatsStrip renders cleanly at 320x568 @ 1.3x (${mode.name})',
        (tester) async {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            _narrowApp(
              themeMode: mode,
              child: const Scaffold(
                body: SingleChildScrollView(
                  padding: EdgeInsets.all(12),
                  child: SkiTouringStatsStrip(
                    runCount: 7,
                    descentMeters: 2450,
                    topSpeedKmh: 62.4,
                    onLiftDetected: true,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          final ro = lookupAppLocalizations(const Locale('ro'));
          expect(
            find.byKey(const ValueKey('ski-touring-stats-strip')),
            findsOneWidget,
          );
          expect(find.text(ro.winterStatsRunsCount(7)), findsOneWidget);
          expect(find.text(ro.winterStatsDescentM(2450)), findsOneWidget);
          expect(find.text(ro.winterStatsTopSpeed('62,4')), findsOneWidget);
          expect(find.text(ro.winterLiftAutoDetectTip), findsOneWidget);
          _assertNoForbiddenColorsInTree(tester);
        },
      );

      testWidgets(
        'TrackReplayPlayerSheet renders cleanly at 320x568 @ 1.3x (${mode.name}) with honest skip label & tooltips',
        (tester) async {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final engine = _buildReplayEngine();
          addTearDown(engine.dispose);

          await tester.pumpWidget(
            _narrowApp(
              themeMode: mode,
              child: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: TrackReplayPlayerSheet(
                    engine: engine,
                    onClose: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          final ro = lookupAppLocalizations(const Locale('ro'));
          expect(
            ro.replaySkipLiftsAndPauses,
            'Sari peste pauze și instalații',
          );
          expect(find.text('Sari peste pauze și instalații'), findsOneWidget);
          expect(find.byType(BackdropFilter), findsNothing);
          _assertAllIconButtonsHaveTooltip(tester);
          _assertNoForbiddenColorsInTree(tester);
        },
      );

      testWidgets(
        'TrackTimelineEditorSheet renders cleanly at 320x568 @ 1.3x (${mode.name}) with tooltips',
        (tester) async {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final engine = _buildReplayEngine();
          addTearDown(engine.dispose);
          final gpx = Gpx()
            ..trks = [
              Trk(
                trksegs: [
                  Trkseg(
                    trkpts: [
                      for (final pt in engine.points)
                        Wpt(lat: pt.lat, lon: pt.lon, ele: pt.ele, time: pt.time),
                    ],
                  ),
                ],
              ),
            ];

          await tester.pumpWidget(
            _narrowApp(
              themeMode: mode,
              child: Scaffold(
                body: TrackTimelineEditorSheet(
                  sourceGpx: gpx,
                  points: engine.points,
                  baseSegments: engine.segments,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          final ro = lookupAppLocalizations(const Locale('ro'));
          expect(find.text(ro.timelineEditorTitle), findsOneWidget);
          _assertAllIconButtonsHaveTooltip(tester);
          _assertNoForbiddenColorsInTree(tester);
        },
      );

      testWidgets(
        'JournalSeasonComparisonCard renders cleanly at 320x568 @ 1.3x (${mode.name})',
        (tester) async {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final hikes = [
            HikeSummary(
              key: 'h-26-1',
              name: 'Bucegi Ski',
              date: DateTime(2026, 1, 18),
              distanceM: 14500,
              elevationGainM: 1050,
              track: const [],
              source: HikeSource.device,
              updated: DateTime(2026, 1, 18),
            ),
            HikeSummary(
              key: 'h-25-1',
              name: 'Făgăraș Ski',
              date: DateTime(2025, 1, 20),
              distanceM: 12000,
              elevationGainM: 880,
              track: const [],
              source: HikeSource.device,
              updated: DateTime(2025, 1, 20),
            ),
          ];

          await tester.pumpWidget(
            _narrowApp(
              themeMode: mode,
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: JournalSeasonComparisonCard(
                    hikes: hikes,
                    referenceDate: DateTime(2026, 2, 15),
                    companionsByHikeKey: const {
                      'h-26-1': ['Ana', 'Vlad'],
                    },
                    onCompareTap: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          final ro = lookupAppLocalizations(const Locale('ro'));
          expect(find.text(ro.seasonCompareTitle), findsOneWidget);
          _assertNoForbiddenColorsInTree(tester);
        },
      );

      testWidgets(
        'TrailSourceSelectScreen renders cleanly at 320x568 @ 1.3x (${mode.name})',
        (tester) async {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final store = _MemoryPrefsStore();

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                onlineStatusProvider.overrideWith(_OfflineStatus.new),
                smartOutdoorPrefsStoreProvider.overrideWithValue(store),
                initialSmartOutdoorPrefsProvider.overrideWithValue(
                  const SmartOutdoorPrefs(),
                ),
              ],
              child: _narrowApp(
                themeMode: mode,
                child: const TrailSourceSelectScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          final ro = lookupAppLocalizations(const Locale('ro'));
          expect(find.text(ro.plus_title), findsOneWidget);
          expect(find.text(ro.winterSportModeLabel), findsOneWidget);
          _assertAllIconButtonsHaveTooltip(tester);
        },
      );
    }
  });
}
