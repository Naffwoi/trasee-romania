import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart' hide GpxReader;
import 'package:hiiko/components/navigation/ski_touring_stats_strip.dart';
import 'package:hiiko/components/trail/track_crop_sheet.dart';
import 'package:hiiko/components/trail/track_timeline_editor_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/provider/trail/tour_publish_provider.dart';
import 'package:hiiko/routes/tour_done_screen.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/account_gate.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart';
import 'package:hiiko/util/gpx/conversion.dart'
    show parseGpxSafely, serializeGpxToXml;
import 'package:hiiko/util/gpx/gps_track_cropper.dart';
import 'package:hiiko/util/gpx/track_timeline_editor.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

typedef _TrackStep = ({
  double northM,
  double eastM,
  int dtSec,
  double ele,
});

({double lat, double lon}) _offsetMeters(
  double lat,
  double lon, {
  double northM = 0.0,
  double eastM = 0.0,
}) {
  const earthRadiusM = 6371000.0;
  final dLatDeg = (northM / earthRadiusM) * (180.0 / math.pi);
  final cosLat = math.cos(lat * math.pi / 180.0);
  final dLonDeg = cosLat.abs() > 1e-6
      ? (eastM / (earthRadiusM * cosLat)) * (180.0 / math.pi)
      : 0.0;
  return (lat: lat + dLatDeg, lon: lon + dLonDeg);
}

Gpx _buildGpx({
  required List<_TrackStep> steps,
  double startLat = 45.4000,
  double startLon = 25.5000,
  double startEle = 1000.0,
  DateTime? startTime,
  String? trackName = 'Winter Timeline Test',
}) {
  final t0 = startTime ?? DateTime.utc(2026, 2, 14, 9, 0, 0);
  var lat = startLat;
  var lon = startLon;
  var t = t0;

  final wpts = <Wpt>[
    Wpt(lat: lat, lon: lon, ele: startEle, time: t),
  ];

  for (final step in steps) {
    final next = _offsetMeters(
      lat,
      lon,
      northM: step.northM,
      eastM: step.eastM,
    );
    lat = next.lat;
    lon = next.lon;
    t = t.add(Duration(seconds: step.dtSec));
    wpts.add(Wpt(lat: lat, lon: lon, ele: step.ele, time: t));
  }

  return Gpx()
    ..version = '1.1'
    ..creator = 'HiikoTest'
    ..metadata = Metadata(
      name: trackName,
      desc: 'Test GPX metadata',
      time: t0,
    )
    ..trks = [
      Trk(
        name: trackName,
        trksegs: [Trkseg(trkpts: wpts)],
      ),
    ];
}

class _RecordingTourPublish extends TourPublish {
  final List<TourPublishRequest> requests = <TourPublishRequest>[];

  @override
  AsyncValue<void> build() => const AsyncData<void>(null);

  @override
  Future<PublishOutcome> publishTour(TourPublishRequest r) async {
    requests.add(r);
    return PublishOutcome.sent;
  }
}

void main() {
  group('TrackTimelineEditorEngine', () {
    test('split splits target segment at splitAtPointIndex without losing points and recalculates metrics', () {
      // 20 steps of 11 m @ 10 s (~1.1 m/s) climbing 200 m -> 1 ascentHike segment [0..20].
      final steps = <_TrackStep>[
        for (var i = 1; i <= 20; i++)
          (northM: 11.0, eastM: 0.0, dtSec: 10, ele: 1000.0 + i * 10.0),
      ];
      final gpx = _buildGpx(steps: steps);
      final points = GpsTrackCropper.extractTrackPoints(gpx);
      final summary = ActivitySegmentClassifier.classify(
        points,
        sportMode: ActivitySportMode.hiking,
      );
      expect(summary.segments, hasLength(1));
      final baseSeg = summary.segments.single;
      expect(baseSeg.startIndex, 0);
      expect(baseSeg.endIndex, 20);

      final edited = TrackTimelineEditorEngine.applyOverrides(
        summary.segments,
        points,
        [
          TimelineSegmentOverride(
            targetSegmentId: baseSeg.id,
            action: TimelineOverrideAction.split,
            splitAtPointIndex: 8,
          ),
        ],
      );

      expect(edited, hasLength(2));
      final a = edited[0].segment;
      final b = edited[1].segment;
      expect(a.id, '${baseSeg.id}_a');
      expect(b.id, '${baseSeg.id}_b');
      expect(a.kind, baseSeg.kind);
      expect(b.kind, baseSeg.kind);
      expect(a.startIndex, 0);
      expect(a.endIndex, 8);
      expect(b.startIndex, 8);
      expect(b.endIndex, 20);
      expect(a.distanceM + b.distanceM, closeTo(baseSeg.distanceM, 0.01));
      expect(a.duration + b.duration, baseSeg.duration);
      expect(a.elevationGainM, closeTo(80.0, 0.5));
      expect(b.elevationGainM, closeTo(120.0, 0.5));
      expect(a.avgSpeedMps, closeTo(1.1, 0.1));
      expect(b.avgSpeedMps, closeTo(1.1, 0.1));

      // Out-of-bounds split index is safely ignored without corrupting base.
      final ignored = TrackTimelineEditorEngine.applyOverrides(
        summary.segments,
        points,
        [
          TimelineSegmentOverride(
            targetSegmentId: baseSeg.id,
            action: TimelineOverrideAction.split,
            splitAtPointIndex: 0,
          ),
          TimelineSegmentOverride(
            targetSegmentId: baseSeg.id,
            action: TimelineOverrideAction.split,
            splitAtPointIndex: 20,
          ),
        ],
      );
      expect(ignored, hasLength(1));
      expect(ignored.single.segment, baseSeg);
    });

    test('reclassify updates lift -> descentRun and updates summarizeSegments totals cleanly', () {
      // Straight climb at 4.0 m/s (+320 m) detected as lift, followed by descent run.
      final steps = <_TrackStep>[
        for (var i = 1; i <= 25; i++)
          (northM: 40.0, eastM: 0.0, dtSec: 10, ele: 1000.0 + i * 12.8),
        for (var i = 1; i <= 20; i++)
          (northM: 90.0, eastM: 5.0, dtSec: 10, ele: 1320.0 - i * 16.0),
      ];
      final gpx = _buildGpx(steps: steps);
      final points = GpsTrackCropper.extractTrackPoints(gpx);
      final base = ActivitySegmentClassifier.classify(
        points,
        sportMode: ActivitySportMode.alpineSki,
      );
      final liftSeg = base.segments.firstWhere(
        (s) => s.kind == ActivitySegmentKind.lift,
      );
      expect(base.liftCount, 1);
      expect(base.runCount, 1);

      final edited = TrackTimelineEditorEngine.applyOverrides(
        base.segments,
        points,
        [
          TimelineSegmentOverride(
            targetSegmentId: liftSeg.id,
            action: TimelineOverrideAction.reclassify,
            newKind: ActivitySegmentKind.descentRun,
          ),
        ],
      );
      final editedSummary = TrackTimelineEditorEngine.summarizeEditable(edited);

      expect(editedSummary.liftCount, 0);
      expect(editedSummary.runCount, 2);
      expect(
        editedSummary.activeDuration,
        greaterThan(base.activeDuration),
      );
    });

    test('exclude mid-track vehicleDrive updates summary and splits buildEditedGpx into contiguous trksegs without losing metadata or non-destructive reset', () {
      // Hike (0..15) -> mid-track car transfer 90s @ 12 m/s (15..24) -> ski run (24..44).
      final steps = <_TrackStep>[
        for (var i = 1; i <= 15; i++)
          (northM: 12.0, eastM: 0.0, dtSec: 10, ele: 1000.0 + i * 4.0),
        for (var i = 1; i <= 9; i++)
          (northM: 0.0, eastM: 120.0, dtSec: 10, ele: 1060.0),
        for (var i = 1; i <= 20; i++)
          (northM: 80.0, eastM: 0.0, dtSec: 10, ele: 1060.0 - i * 10.0),
      ];
      final gpx = _buildGpx(steps: steps, trackName: 'Sinaia Transfer Day');
      final points = GpsTrackCropper.extractTrackPoints(gpx);
      final base = ActivitySegmentClassifier.classify(
        points,
        sportMode: ActivitySportMode.skiTouring,
      );

      final vehicleSeg = base.segments.firstWhere(
        (s) => s.kind == ActivitySegmentKind.vehicleDrive,
      );
      expect(base.vehicleDuration, greaterThanOrEqualTo(const Duration(seconds: 30)));

      final overrides = [
        TimelineSegmentOverride(
          targetSegmentId: vehicleSeg.id,
          action: TimelineOverrideAction.exclude,
        ),
      ];
      final edited = TrackTimelineEditorEngine.applyOverrides(
        base.segments,
        points,
        overrides,
      );
      expect(edited.where((e) => e.isExcluded), hasLength(1));

      final built = TrackTimelineEditorEngine.buildEditedGpx(
        gpx,
        edited,
        points,
      );

      // Middle gap excluded -> 2 separate <trkseg>s preserving metadata & timestamps.
      expect(built.gpx.metadata?.name, 'Sinaia Transfer Day');
      expect(built.gpx.trks, hasLength(1));
      expect(built.gpx.trks.single.name, 'Sinaia Transfer Day');
      expect(built.gpx.trks.single.trksegs, hasLength(2));
      for (final seg in built.gpx.trks.single.trksegs) {
        expect(seg.trkpts.length, greaterThanOrEqualTo(2));
        expect(seg.trkpts.first.ele, isNotNull);
        expect(seg.trkpts.first.time, isNotNull);
      }

      // Distance & duration exclude the 1080 m / 90 s car transfer.
      expect(built.metrics.summary.vehicleDuration, Duration.zero);
      expect(
        built.metrics.distanceM,
        closeTo(points.last.distanceM - vehicleSeg.distanceM, 5.0),
      );
      expect(
        built.metrics.duration,
        const Duration(seconds: 150 + 200),
      );

      // Non-destructive Reset: empty overrides restores base segments & single trkseg.
      final resetEdited = TrackTimelineEditorEngine.applyOverrides(
        base.segments,
        points,
        const <TimelineSegmentOverride>[],
      );
      expect(resetEdited.every((e) => !e.isExcluded), isTrue);
      final resetBuilt = TrackTimelineEditorEngine.buildEditedGpx(
        gpx,
        resetEdited,
        points,
      );
      expect(resetBuilt.gpx.trks.single.trksegs, hasLength(1));
      expect(resetBuilt.gpx.trks.single.trksegs.single.trkpts, hasLength(points.length));
      expect(
        resetBuilt.metrics.summary.vehicleDuration,
        base.vehicleDuration,
      );
    });
  });

  group('TrackTimelineEditorSheet widget', () {
    testWidgets('renders OutdoorTokens bar, segments, split/reclassify/remove/restore/reset, and saves result without overflow at 320px', (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final steps = <_TrackStep>[
        // Hike / skinning (150s)
        for (var i = 1; i <= 15; i++)
          (northM: 12.0, eastM: 0.0, dtSec: 10, ele: 1000.0 + i * 6.0),
        // Lift (200s)
        for (var i = 1; i <= 20; i++)
          (northM: 40.0, eastM: 0.0, dtSec: 10, ele: 1090.0 + i * 10.0),
        // Mid-track vehicle drive (60s)
        for (var i = 1; i <= 6; i++)
          (northM: 0.0, eastM: 120.0, dtSec: 10, ele: 1290.0),
        // Ski descent (150s)
        for (var i = 1; i <= 15; i++)
          (northM: 90.0, eastM: 0.0, dtSec: 10, ele: 1290.0 - i * 15.0),
      ];
      final gpx = _buildGpx(steps: steps);
      final points = GpsTrackCropper.extractTrackPoints(gpx);
      final base = ActivitySegmentClassifier.classify(
        points,
        sportMode: ActivitySportMode.skiTouring,
      );

      TrackTimelineEditResult? savedResult;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light().copyWith(
            extensions: const [OutdoorTokens.light()],
          ),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  savedResult = await showTrackTimelineEditorSheet(
                    ctx,
                    sourceGpx: gpx,
                    points: points,
                    baseSegments: base.segments,
                  );
                },
                child: const Text('open-editor'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('open-editor'));
      await tester.pumpAndSettle();

      expect(find.text('Timeline editor'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('timeline-editor-segment-bar')),
        findsOneWidget,
      );

      final listScrollable = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      );

      // Split the first segment (hike) using the inline split UI.
      final firstSeg = base.segments.first;
      final splitKey = ValueKey('timeline-editor-split-${firstSeg.id}');
      await tester.scrollUntilVisible(
        find.byKey(splitKey),
        120.0,
        scrollable: listScrollable,
      );
      await tester.ensureVisible(find.byKey(splitKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(splitKey));
      await tester.pumpAndSettle();
      final confirmSplitFinder = find.byKey(
        ValueKey('timeline-editor-split-confirm-${firstSeg.id}'),
      );
      await tester.ensureVisible(confirmSplitFinder);
      await tester.pumpAndSettle();
      await tester.tap(confirmSplitFinder);
      await tester.pumpAndSettle();
      await tester.drag(listScrollable, const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('timeline-editor-segment-${firstSeg.id}_a')),
        findsOneWidget,
      );

      // Reset clears the split back to base segments.
      await tester.tap(find.byKey(const ValueKey('timeline-editor-reset')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('timeline-editor-segment-${firstSeg.id}_a')),
        findsNothing,
      );

      // Remove vehicle segment.
      final vehicleIdx = base.segments.indexWhere(
        (s) => s.kind == ActivitySegmentKind.vehicleDrive,
      );
      expect(vehicleIdx, isNonNegative);
      final removeKey = ValueKey('timeline-editor-remove-${base.segments[vehicleIdx].id}');
      await tester.scrollUntilVisible(
        find.byKey(removeKey),
        120.0,
        scrollable: listScrollable,
      );
      await tester.ensureVisible(find.byKey(removeKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(removeKey));
      await tester.pumpAndSettle();

      // Excluded segment exposes restore toggle; Reset is now enabled.
      final restoreKey = ValueKey('timeline-editor-restore-${base.segments[vehicleIdx].id}');
      expect(find.byKey(restoreKey), findsOneWidget);

      // Test Reset restores excluded segment back, then remove again and Save.
      await tester.tap(find.byKey(const ValueKey('timeline-editor-reset')));
      await tester.pumpAndSettle();
      expect(find.byKey(restoreKey), findsNothing);

      // Remove again before saving.
      await tester.scrollUntilVisible(
        find.byKey(removeKey),
        120.0,
        scrollable: listScrollable,
      );
      await tester.ensureVisible(find.byKey(removeKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(removeKey));
      await tester.pumpAndSettle();

      // Reclassify lift -> descentRun via menu.
      final liftSeg = base.segments.firstWhere(
        (s) => s.kind == ActivitySegmentKind.lift,
      );
      final reclassifyKey = ValueKey('timeline-editor-reclassify-${liftSeg.id}');
      await tester.scrollUntilVisible(
        find.byKey(reclassifyKey),
        -120.0,
        scrollable: listScrollable,
      );
      await tester.ensureVisible(find.byKey(reclassifyKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(reclassifyKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ski run').last);
      await tester.pumpAndSettle();

      // Save result.
      await tester.tap(find.byKey(const ValueKey('timeline-editor-save')));
      await tester.pumpAndSettle();

      expect(savedResult, isNotNull);
      expect(savedResult!.editedSummary.vehicleDuration, Duration.zero);
      expect(savedResult!.editedSummary.liftCount, 0);
      expect(savedResult!.editedSummary.runCount, greaterThanOrEqualTo(2));
      expect(savedResult!.overrides, isNotEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group('TrackCropSheet & TourDoneScreen integration', () {
    testWidgets('TrackCropSheet renders optional timeline editor entry only when callback provided', (tester) async {
      final steps = <_TrackStep>[
        for (var i = 1; i <= 10; i++)
          (northM: 12.0, eastM: 0.0, dtSec: 10, ele: 1000.0 + i * 2.0),
      ];
      final gpx = _buildGpx(steps: steps);
      final points = GpsTrackCropper.extractTrackPoints(gpx);
      var opened = false;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(
            body: TrackCropSheet(
              points: points,
              onOpenTimelineEditor: () => opened = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey('crop-sheet-open-timeline-editor'));
      expect(btn, findsOneWidget);
      await tester.tap(btn);
      expect(opened, isTrue);
    });

    testWidgets('TourDoneScreen shows timelineEditorVehicleBanner for mid-track vehicle, opens editor, updates stats & calories, and preserves raw for reset', (tester) async {
      final steps = <_TrackStep>[
        // Hike (150s)
        for (var i = 1; i <= 15; i++)
          (northM: 12.0, eastM: 0.0, dtSec: 10, ele: 1000.0 + i * 5.0),
        // Mid-track drive (90s @ 12 m/s = 1080 m) -> NOT tail, so VehicleTailSuggestion is null!
        for (var i = 1; i <= 9; i++)
          (northM: 0.0, eastM: 120.0, dtSec: 10, ele: 1075.0),
        // Ski descent (150s)
        for (var i = 1; i <= 15; i++)
          (northM: 90.0, eastM: 0.0, dtSec: 10, ele: 1075.0 - i * 10.0),
        // Slow walk-out back to chalet (100s @ 1.2 m/s)
        for (var i = 1; i <= 10; i++)
          (northM: 12.0, eastM: 0.0, dtSec: 10, ele: 925.0),
      ];
      final gpx = _buildGpx(steps: steps);
      final rawXml = serializeGpxToXml(gpx);
      final points = GpsTrackCropper.extractTrackPoints(gpx);
      expect(GpsTrackCropper.detectVehicleTail(points), isNull);

      final fakePublish = _RecordingTourPublish();
      final args = TourDoneArgs(
        localId: 'local-k1-2-test',
        originalTrailId: null,
        trailName: 'Bucegi Ski Tour',
        stats: NavigationStats(
          distanceMeters: points.last.distanceM,
          elapsed: const Duration(seconds: 490),
          elevationGainMeters: 75,
          elevationLossMeters: 150,
        ),
        startedAt: DateTime.utc(2026, 2, 14, 9, 0, 0),
        endedAt: DateTime.utc(2026, 2, 14, 9, 8, 10),
        gpxData: rawXml,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tourPublishProvider.overrideWith(() => fakePublish),
            tourPeakFinderProvider.overrideWithValue(
              OfflinePeakFinder.fromPeaks(const []),
            ),
            accountGateProvider.overrideWithValue((_, _, _) async => true),
            initialSmartOutdoorPrefsProvider.overrideWithValue(
              const SmartOutdoorPrefs(
                preferredSportMode: ActivitySportMode.skiTouring,
              ),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: TourDoneScreen(args: args),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Winter sport stats strip & timeline vehicle banner are rendered.
      expect(find.byType(SkiTouringStatsStrip), findsOneWidget);
      expect(
        find.byKey(const ValueKey('tour-done-timeline-vehicle-banner')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('tour-done-timeline-editor-button')),
        findsOneWidget,
      );

      final initialCaloriesText = tester
          .widget<Text>(find.byKey(const ValueKey('tour-done-calories-value')))
          .data!;

      // Open editor from the vehicle banner CTA.
      await tester.tap(
        find.byKey(const ValueKey('tour-done-open-timeline-from-banner')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TrackTimelineEditorSheet), findsOneWidget);

      final base = ActivitySegmentClassifier.classify(
        points,
        sportMode: ActivitySportMode.skiTouring,
      );
      final vehicleSeg = base.segments.firstWhere(
        (s) => s.kind == ActivitySegmentKind.vehicleDrive,
      );
      final removeKey = ValueKey('timeline-editor-remove-${vehicleSeg.id}');
      final sheetListScrollable = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.byKey(removeKey),
        120.0,
        scrollable: sheetListScrollable,
      );
      await tester.ensureVisible(find.byKey(removeKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(removeKey));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('timeline-editor-save')));
      await tester.pumpAndSettle();

      // Banner disappears once vehicle segment is excluded and calories update!
      expect(
        find.byKey(const ValueKey('tour-done-timeline-vehicle-banner')),
        findsNothing,
      );
      final editedCaloriesText = tester
          .widget<Text>(find.byKey(const ValueKey('tour-done-calories-value')))
          .data!;
      expect(editedCaloriesText, isNot(initialCaloriesText));

      // Re-open editor via button -> Reset restores raw vehicle segment!
      await tester.ensureVisible(
        find.byKey(const ValueKey('tour-done-timeline-editor-button')),
      );
      await tester.tap(
        find.byKey(const ValueKey('tour-done-timeline-editor-button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('timeline-editor-reset')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('timeline-editor-save')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('tour-done-timeline-vehicle-banner')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('tour-done-calories-value')))
            .data,
        initialCaloriesText,
      );

      // Exclude again and publish to verify TourPublishRequest carries edited GPX.
      await tester.ensureVisible(
        find.byKey(const ValueKey('tour-done-open-timeline-from-banner')),
      );
      await tester.tap(
        find.byKey(const ValueKey('tour-done-open-timeline-from-banner')),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(removeKey),
        120.0,
        scrollable: sheetListScrollable,
      );
      await tester.ensureVisible(find.byKey(removeKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(removeKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('timeline-editor-save')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('tour-done-publish')));
      await tester.tap(find.byKey(const ValueKey('tour-done-publish')));
      await tester.pumpAndSettle();

      expect(fakePublish.requests, hasLength(1));
      final req = fakePublish.requests.single;
      expect(req.durationS, 490 - vehicleSeg.duration.inSeconds);
      final submittedGpx = parseGpxSafely(req.gpxData!);
      expect(submittedGpx.trks.single.trksegs, hasLength(2));
    });
  });
}
