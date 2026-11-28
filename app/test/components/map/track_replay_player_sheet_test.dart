import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/track_replay_player_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart';
import 'package:hiiko/util/gpx/gps_track_cropper.dart'
    show TimedNavTrackPoint;
import 'package:hiiko/util/map/track_replay_engine.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class _InMemorySmartOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  _InMemorySmartOutdoorPrefsStore([
    this._current = const SmartOutdoorPrefs(),
  ]);

  SmartOutdoorPrefs _current;

  @override
  Future<SmartOutdoorPrefs> load() async => _current;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    _current = prefs;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    _current = transform(_current);
    return _current;
  }
}

/// Synthetic multi-phase track:
/// - `0..5`: ascentHike (~5.4 km/h, +13.3% grade, 1200 -> 1210 m)
/// - `5..10`: pause (~0 km/h, 0% grade, 1210 m)
/// - `10..15`: lift (~14.4 km/h, +30.0% grade, 1210 -> 1270 m)
/// - `15..20`: descentRun (~36.0 km/h, -28.0% grade, 1270 -> 1200 m)
TrackReplayEngine _buildMultiPhaseEngine({
  bool skipLiftsAndPauses = false,
  ReplayHeatmapColorMode colorMode = ReplayHeatmapColorMode.speed,
  Duration baseDuration = const Duration(seconds: 10),
}) {
  final t0 = DateTime.utc(2026, 2, 10, 9, 0, 0);
  final points = <TimedNavTrackPoint>[];
  const baseLat = 45.4000;
  const baseLon = 25.5000;
  var cumDist = 0.0;
  var ele = 1200.0;
  var time = t0;

  points.add(
    TimedNavTrackPoint(
      lat: baseLat,
      lon: baseLon,
      ele: ele,
      distanceM: 0.0,
      gradePct: 0.0,
      time: time,
    ),
  );

  // 1..5: ascentHike (15 m / 10 s = 1.5 m/s = 5.4 km/h, +2 m/edge)
  for (var i = 1; i <= 5; i++) {
    const stepLat = 15.0 / 111320.0;
    const dEle = 2.0;
    cumDist += 15.0;
    ele += dEle;
    time = time.add(const Duration(seconds: 10));
    points.add(
      TimedNavTrackPoint(
        lat: baseLat + i * stepLat,
        lon: baseLon,
        ele: ele,
        distanceM: cumDist,
        gradePct: (dEle / 15.0) * 100.0,
        time: time,
      ),
    );
  }

  final ascentEndLat = points.last.lat;

  // 6..10: pause (0.2 m / 20 s = 0.036 km/h, 0 m/edge)
  for (var i = 1; i <= 5; i++) {
    const stepLat = 0.2 / 111320.0;
    cumDist += 0.2;
    time = time.add(const Duration(seconds: 20));
    points.add(
      TimedNavTrackPoint(
        lat: ascentEndLat + i * stepLat,
        lon: baseLon,
        ele: ele,
        distanceM: cumDist,
        gradePct: 0.0,
        time: time,
      ),
    );
  }

  final pauseEndLat = points.last.lat;

  // 11..15: lift (40 m / 10 s = 4.0 m/s = 14.4 km/h, +12 m/edge)
  for (var i = 1; i <= 5; i++) {
    const stepLat = 40.0 / 111320.0;
    const dEle = 12.0;
    cumDist += 40.0;
    ele += dEle;
    time = time.add(const Duration(seconds: 10));
    points.add(
      TimedNavTrackPoint(
        lat: pauseEndLat + i * stepLat,
        lon: baseLon,
        ele: ele,
        distanceM: cumDist,
        gradePct: (dEle / 40.0) * 100.0,
        time: time,
      ),
    );
  }

  final liftEndLat = points.last.lat;

  // 16..20: descentRun (50 m / 5 s = 10.0 m/s = 36.0 km/h, -14 m/edge)
  for (var i = 1; i <= 5; i++) {
    const stepLon = 50.0 / 78200.0;
    const dEle = -14.0;
    cumDist += 50.0;
    ele += dEle;
    time = time.add(const Duration(seconds: 5));
    points.add(
      TimedNavTrackPoint(
        lat: liftEndLat,
        lon: baseLon + i * stepLon,
        ele: ele,
        distanceM: cumDist,
        gradePct: (dEle / 50.0) * 100.0,
        time: time,
      ),
    );
  }

  final segments = <ClassifiedActivitySegment>[
    ClassifiedActivitySegment(
      id: 'seg_ascent',
      kind: ActivitySegmentKind.ascentHike,
      startIndex: 0,
      endIndex: 5,
      startDistanceM: points[0].distanceM,
      endDistanceM: points[5].distanceM,
      elevationGainM: 10.0,
      elevationLossM: 0.0,
      duration: const Duration(seconds: 50),
      avgSpeedMps: 1.5,
      maxSpeedMps: 1.5,
    ),
    ClassifiedActivitySegment(
      id: 'seg_pause',
      kind: ActivitySegmentKind.pause,
      startIndex: 5,
      endIndex: 10,
      startDistanceM: points[5].distanceM,
      endDistanceM: points[10].distanceM,
      elevationGainM: 0.0,
      elevationLossM: 0.0,
      duration: const Duration(seconds: 100),
      avgSpeedMps: 0.01,
      maxSpeedMps: 0.01,
    ),
    ClassifiedActivitySegment(
      id: 'seg_lift',
      kind: ActivitySegmentKind.lift,
      startIndex: 10,
      endIndex: 15,
      startDistanceM: points[10].distanceM,
      endDistanceM: points[15].distanceM,
      elevationGainM: 60.0,
      elevationLossM: 0.0,
      duration: const Duration(seconds: 50),
      avgSpeedMps: 4.0,
      maxSpeedMps: 4.0,
    ),
    ClassifiedActivitySegment(
      id: 'seg_run',
      kind: ActivitySegmentKind.descentRun,
      startIndex: 15,
      endIndex: 20,
      startDistanceM: points[15].distanceM,
      endDistanceM: points[20].distanceM,
      elevationGainM: 0.0,
      elevationLossM: 70.0,
      duration: const Duration(seconds: 25),
      avgSpeedMps: 10.0,
      maxSpeedMps: 10.0,
    ),
  ];

  return TrackReplayEngine(
    points: points,
    segments: segments,
    skipLiftsAndPauses: skipLiftsAndPauses,
    colorMode: colorMode,
    baseDuration: baseDuration,
  );
}

Widget _wrapSheet({
  required TrackReplayEngine engine,
  Locale locale = const Locale('en'),
  double width = 390,
  double textScale = 1.0,
  ValueChanged<bool>? onSkipLiftsChanged,
  VoidCallback? onClose,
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
    theme: ThemeData.light().copyWith(extensions: const [OutdoorTokens.light()]),
    builder: (context, child) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      );
    },
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          width: width,
          child: TrackReplayPlayerSheet(
            engine: engine,
            onSkipLiftsChanged: onSkipLiftsChanged,
            onClose: onClose,
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('TrackReplayPlayerSheet (K3-2)', () {
    testWidgets(
      'renders replayTitle, telemetry readout, and top speed label',
      (tester) async {
        final engine = _buildMultiPhaseEngine();
        addTearDown(engine.dispose);
        final l10n = lookupAppLocalizations(const Locale('en'));

        await tester.pumpWidget(_wrapSheet(engine: engine));
        await tester.pumpAndSettle();

        expect(find.text(l10n.replayTitle), findsOneWidget);
        expect(find.text(l10n.replayTopSpeedLabel('36.0')), findsOneWidget);

        final sample = engine.activePoint!;
        expect(find.text(formatElevation(sample.eleM)), findsOneWidget);
        expect(
          find.text('${sample.speedKmh.toStringAsFixed(1)} km/h'),
          findsOneWidget,
        );
        expect(
          find.text(
            '${sample.gradePct >= 0 ? '+' : ''}${sample.gradePct.toStringAsFixed(1)}%',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'play/pause toggles button label and advances engine progress at active speed',
      (tester) async {
        final engine = _buildMultiPhaseEngine(
          baseDuration: const Duration(seconds: 10),
        );
        addTearDown(engine.dispose);
        final l10n = lookupAppLocalizations(const Locale('en'));

        await tester.pumpWidget(_wrapSheet(engine: engine));
        await tester.pumpAndSettle();

        expect(find.text(l10n.replayPlayAction), findsOneWidget);
        expect(find.text(l10n.replayPauseAction), findsNothing);
        expect(engine.progress, 0.0);

        await tester.tap(find.text(l10n.replayPlayAction));
        await tester.pump();

        expect(find.text(l10n.replayPauseAction), findsOneWidget);
        expect(find.text(l10n.replayPlayAction), findsNothing);

        await tester.pump(const Duration(seconds: 1));
        expect(engine.progress, closeTo(0.1, 0.02));

        // Pause halts advancement.
        await tester.tap(find.text(l10n.replayPauseAction));
        await tester.pump();
        final pausedAt = engine.progress;
        expect(find.text(l10n.replayPlayAction), findsOneWidget);

        await tester.pump(const Duration(seconds: 1));
        expect(engine.progress, equals(pausedAt));
      },
    );

    testWidgets(
      '1x/2x/4x speed chips update engine.playbackSpeed and advancement rate',
      (tester) async {
        final engine = _buildMultiPhaseEngine(
          baseDuration: const Duration(seconds: 10),
        );
        addTearDown(engine.dispose);
        final l10n = lookupAppLocalizations(const Locale('en'));

        await tester.pumpWidget(_wrapSheet(engine: engine));
        await tester.pumpAndSettle();

        expect(engine.playbackSpeed, 1.0);

        await tester.tap(find.text(l10n.replaySpeedMultiplier('2')));
        await tester.pump();
        expect(engine.playbackSpeed, 2.0);

        await tester.tap(find.text(l10n.replaySpeedMultiplier('4')));
        await tester.pump();
        expect(engine.playbackSpeed, 4.0);

        await tester.tap(find.text(l10n.replayPlayAction));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(engine.progress, closeTo(0.4, 0.05));

        await tester.tap(find.text(l10n.replaySpeedMultiplier('1')));
        await tester.pump();
        expect(engine.playbackSpeed, 1.0);
      },
    );

    testWidgets(
      'replaySkipLiftsAndPauses toggles engine.skipLiftsAndPauses and invokes callback in pure widget test',
      (tester) async {
        final engine = _buildMultiPhaseEngine(skipLiftsAndPauses: false);
        addTearDown(engine.dispose);
        final l10n = lookupAppLocalizations(const Locale('en'));
        final callbackValues = <bool>[];

        await tester.pumpWidget(
          _wrapSheet(
            engine: engine,
            onSkipLiftsChanged: callbackValues.add,
          ),
        );
        await tester.pumpAndSettle();

        expect(engine.skipLiftsAndPauses, isFalse);

        await tester.tap(find.text(l10n.replaySkipLiftsAndPauses));
        await tester.pump();

        expect(engine.skipLiftsAndPauses, isTrue);
        expect(callbackValues, [true]);

        await tester.tap(find.text(l10n.replaySkipLiftsAndPauses));
        await tester.pump();

        expect(engine.skipLiftsAndPauses, isFalse);
        expect(callbackValues, [true, false]);
      },
    );

    testWidgets(
      'persists replaySkipLiftsAndPauses to SmartOutdoorPrefsNotifier when mounted with Riverpod',
      (tester) async {
        final store = _InMemorySmartOutdoorPrefsStore(
          const SmartOutdoorPrefs(replaySkipPausesAndLifts: false),
        );
        final engine = _buildMultiPhaseEngine(skipLiftsAndPauses: false);
        addTearDown(engine.dispose);
        final l10n = lookupAppLocalizations(const Locale('en'));
        late ProviderContainer container;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              smartOutdoorPrefsStoreProvider.overrideWithValue(store),
              initialSmartOutdoorPrefsProvider.overrideWithValue(
                const SmartOutdoorPrefs(replaySkipPausesAndLifts: false),
              ),
            ],
            child: Builder(
              builder: (ctx) {
                container = ProviderScope.containerOf(ctx, listen: false);
                return _wrapSheet(engine: engine);
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(container.read(replaySkipPausesAndLiftsProvider), isFalse);

        await tester.tap(find.text(l10n.replaySkipLiftsAndPauses));
        await tester.pumpAndSettle();

        expect(engine.skipLiftsAndPauses, isTrue);
        expect(container.read(replaySkipPausesAndLiftsProvider), isTrue);
        expect((await store.load()).replaySkipPausesAndLifts, isTrue);
      },
    );

    testWidgets(
      'replayColorBySpeed and replayColorBySlope toggle engine.colorMode',
      (tester) async {
        final engine = _buildMultiPhaseEngine(
          colorMode: ReplayHeatmapColorMode.speed,
        );
        addTearDown(engine.dispose);
        final l10n = lookupAppLocalizations(const Locale('en'));

        await tester.pumpWidget(_wrapSheet(engine: engine));
        await tester.pumpAndSettle();

        expect(engine.colorMode, ReplayHeatmapColorMode.speed);

        await tester.tap(find.text(l10n.replayColorBySlope));
        await tester.pump();
        expect(engine.colorMode, ReplayHeatmapColorMode.slope);

        await tester.tap(find.text(l10n.replayColorBySpeed));
        await tester.pump();
        expect(engine.colorMode, ReplayHeatmapColorMode.speed);
      },
    );

    testWidgets(
      'slider seek updates engine.progress and telemetry readout',
      (tester) async {
        final engine = _buildMultiPhaseEngine();
        addTearDown(engine.dispose);

        await tester.pumpWidget(_wrapSheet(engine: engine));
        await tester.pumpAndSettle();

        final initialSample = engine.activePoint!;
        expect(initialSample.segmentKind, ActivitySegmentKind.ascentHike);

        final sliderFinder = find.byKey(const ValueKey('track-replay-slider'));
        expect(sliderFinder, findsOneWidget);

        // Drag slider to far right -> descentRun segment.
        final sliderBox = tester.getRect(sliderFinder);
        await tester.dragFrom(
          sliderBox.centerLeft + const Offset(16, 0),
          Offset(sliderBox.width - 32, 0),
        );
        await tester.pumpAndSettle();

        expect(engine.progress, greaterThan(0.75));
        final endSample = engine.activePoint!;
        expect(endSample.segmentKind, ActivitySegmentKind.descentRun);
        expect(find.text(formatElevation(endSample.eleM)), findsOneWidget);
        expect(
          find.text('${endSample.speedKmh.toStringAsFixed(1)} km/h'),
          findsOneWidget,
        );
        expect(
          find.text(
            '${endSample.gradePct >= 0 ? '+' : ''}${endSample.gradePct.toStringAsFixed(1)}%',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'TimelineMovementStrip tap seeks engine.progress across segments',
      (tester) async {
        final engine = _buildMultiPhaseEngine();
        addTearDown(engine.dispose);

        await tester.pumpWidget(_wrapSheet(engine: engine));
        await tester.pumpAndSettle();

        final stripFinder = find.byKey(
          const ValueKey('track-replay-timeline-strip'),
        );
        expect(stripFinder, findsOneWidget);

        final stripRect = tester.getRect(stripFinder);
        await tester.tapAt(
          stripRect.centerLeft + Offset(stripRect.width * 0.85, 0),
        );
        await tester.pumpAndSettle();

        expect(engine.progress, closeTo(0.85, 0.05));
        expect(engine.activePoint?.segmentKind, ActivitySegmentKind.descentRun);
      },
    );

    testWidgets(
      'close button invokes onClose callback',
      (tester) async {
        final engine = _buildMultiPhaseEngine();
        addTearDown(engine.dispose);
        var closed = false;

        await tester.pumpWidget(
          _wrapSheet(engine: engine, onClose: () => closed = true),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('track-replay-close')));
        await tester.pump();

        expect(closed, isTrue);
      },
    );

    for (final locale in [const Locale('en'), const Locale('ro')]) {
      testWidgets(
        'renders cleanly at 320px width and textScale 1.3 in ${locale.languageCode} with zero overflow',
        (tester) async {
          final errors = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = (details) {
            errors.add(details);
          };
          addTearDown(() => FlutterError.onError = prevOnError);

          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final engine = _buildMultiPhaseEngine();
          addTearDown(engine.dispose);
          final l10n = lookupAppLocalizations(locale);

          await tester.pumpWidget(
            _wrapSheet(
              engine: engine,
              locale: locale,
              width: 320,
              textScale: 1.3,
              onClose: () {},
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text(l10n.replayTitle), findsOneWidget);
          expect(find.text(l10n.replaySkipLiftsAndPauses), findsOneWidget);
          expect(find.text(l10n.replayColorBySpeed), findsOneWidget);
          expect(find.text(l10n.replayColorBySlope), findsOneWidget);
          expect(
            errors.where(
              (e) => e.toString().contains('RenderFlex overflowed'),
            ),
            isEmpty,
          );
          expect(errors, isEmpty);
        },
      );
    }
  });
}
