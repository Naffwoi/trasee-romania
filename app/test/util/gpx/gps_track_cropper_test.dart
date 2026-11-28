import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart' hide GpxReader;
import 'package:hiiko/components/trail/track_crop_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/trail/tour_publish_provider.dart';
import 'package:hiiko/routes/tour_done_screen.dart';
import 'package:hiiko/util/account_gate.dart';
import 'package:hiiko/util/gpx/conversion.dart'
    show haversineMeters, parseGpxSafely, serializeGpxToXml;
import 'package:hiiko/util/gpx/gps_track_cropper.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';

class _RecordingTourPublish extends TourPublish {
  final List<TourPublishRequest> requests = [];

  @override
  AsyncValue<void> build() => const AsyncData<void>(null);

  @override
  Future<PublishOutcome> publishTour(TourPublishRequest r) async {
    requests.add(r);
    return PublishOutcome.sent;
  }
}

/// Advances north from ([lat], [lon]) by [meters] on a spherical earth.
({double lat, double lon}) _stepNorth(double lat, double lon, double meters) {
  const earthRadiusM = 6371000.0;
  final dLatDeg = (meters / earthRadiusM) * (180.0 / math.pi);
  return (lat: lat + dLatDeg, lon: lon);
}

Gpx _buildSimulatedGpx({
  required List<({double stepM, int dtSec, double ele})> segments,
  double startLat = 45.4000,
  double startLon = 25.5000,
  double startEle = 1000.0,
  DateTime? startTime,
  String metadataName = 'Bucegi Loop',
  String trkName = 'Recorded Hike',
}) {
  final t0 = startTime ?? DateTime.utc(2026, 8, 20, 8, 0, 0);
  var lat = startLat;
  var lon = startLon;
  var t = t0;

  final wpts = <Wpt>[
    Wpt(lat: lat, lon: lon, ele: startEle, time: t),
  ];

  for (final seg in segments) {
    final next = _stepNorth(lat, lon, seg.stepM);
    lat = next.lat;
    lon = next.lon;
    t = t.add(Duration(seconds: seg.dtSec));
    wpts.add(Wpt(lat: lat, lon: lon, ele: seg.ele, time: t));
  }

  final gpx = Gpx()
    ..version = '1.1'
    ..creator = 'HiikoTest'
    ..metadata = (Metadata()
      ..name = metadataName
      ..desc = 'Test hike metadata'
      ..time = t0)
    ..wpts = [
      Wpt(
        lat: startLat,
        lon: startLon,
        ele: startEle,
        name: 'Cabana Start',
        sym: 'campground',
      ),
    ]
    ..trks = [
      Trk(
        name: trkName,
        trksegs: [Trkseg(trkpts: wpts)],
      ),
    ];
  return gpx;
}

void main() {
  group('GpsTrackCropper.detectVehicleTail', () {
    test(
      'detects vehicle tail when speed > 5.5 m/s is sustained for >= 90s at end (within +-2 points)',
      () {
        // 4.0 km hike: 364 segments * 10s = 3640s, 11.0 m per 10s = 1.1 m/s (~4 km/h).
        // Transition happens right after index 364.
        // 2.5 km drive: 15 segments * 10s = 150s, 166.67 m per 10s = 16.67 m/s (~60 km/h).
        final segments = <({double stepM, int dtSec, double ele})>[
          for (var i = 0; i < 364; i++)
            (stepM: 11.0, dtSec: 10, ele: 1000.0 + (i * 0.5)),
          for (var i = 0; i < 15; i++)
            (stepM: 166.67, dtSec: 10, ele: 1182.0 - (i * 2.0)),
        ];

        final gpx = _buildSimulatedGpx(segments: segments);
        final points = GpsTrackCropper.extractTrackPoints(gpx);
        expect(points.length, 380); // index 0 .. 379

        final suggestion = GpsTrackCropper.detectVehicleTail(points);

        expect(suggestion, isNotNull);
        expect((suggestion!.suggestedEndIndex - 364).abs(), lessThanOrEqualTo(2));
        expect(
          suggestion.vehicleDuration.inSeconds,
          greaterThanOrEqualTo(90),
        );
        expect(suggestion.vehicleDuration.inSeconds, closeTo(150, 25));
        expect(suggestion.maxDetectedSpeedMps, greaterThan(15.0));
      },
    );

    test(
      'ignores 40s downhill sprint at 6.0 m/s (< 90s sustained duration)',
      () {
        // 2.0 km hike at 1.2 m/s, then 40s downhill run (4 segments * 10s at 60m = 6.0 m/s).
        final segments = <({double stepM, int dtSec, double ele})>[
          for (var i = 0; i < 166; i++) (stepM: 12.0, dtSec: 10, ele: 1400.0),
          for (var i = 0; i < 4; i++)
            (stepM: 60.0, dtSec: 10, ele: 1380.0 - i * 5.0),
        ];

        final gpx = _buildSimulatedGpx(segments: segments);
        final points = GpsTrackCropper.extractTrackPoints(gpx);

        final suggestion = GpsTrackCropper.detectVehicleTail(points);
        expect(suggestion, isNull);
      },
    );

    test('ignores single isolated GPS teleport spike near end of hike', () {
      final segments = <({double stepM, int dtSec, double ele})>[
        for (var i = 0; i < 60; i++) (stepM: 11.0, dtSec: 10, ele: 1100.0),
        // Single 120m spike in 5s (24 m/s), followed by normal walking
        (stepM: 120.0, dtSec: 5, ele: 1100.0),
        for (var i = 0; i < 3; i++) (stepM: 11.0, dtSec: 10, ele: 1100.0),
      ];

      final gpx = _buildSimulatedGpx(segments: segments);
      final points = GpsTrackCropper.extractTrackPoints(gpx);

      expect(GpsTrackCropper.detectVehicleTail(points), isNull);
    });

    test(
      'ignores mid-hike fast section that ended > 60s before recording finished',
      () {
        final segments = <({double stepM, int dtSec, double ele})>[
          for (var i = 0; i < 40; i++) (stepM: 11.0, dtSec: 10, ele: 1100.0),
          // 120s fast ride in the middle
          for (var i = 0; i < 12; i++) (stepM: 90.0, dtSec: 10, ele: 1050.0),
          // Followed by 20 minutes of slow hiking to finish
          for (var i = 0; i < 120; i++) (stepM: 11.0, dtSec: 10, ele: 1050.0),
        ];

        final gpx = _buildSimulatedGpx(segments: segments);
        final points = GpsTrackCropper.extractTrackPoints(gpx);

        expect(GpsTrackCropper.detectVehicleTail(points), isNull);
      },
    );
  });

  group('GpsTrackCropper.preview & cropGpx', () {
    test(
      'cropping last 30% recalculates distanceM, 2m-hysteresis elevationGainM, and duration accurately',
      () {
        // Build 10 points (9 segments):
        // Indices 0..6 (first 70% = 7 points, 6 segments):
        //   - 6 segments of 100m each (~600m), 60s each (360s)
        //   - Elevation pattern with sub-2m noise and real climbs:
        //     idx 0: 1000.0
        //     idx 1: 1001.4 (+1.4m noise < 2m -> ignored, anchor stays 1000.0)
        //     idx 2: 1000.3 (+0.3m vs anchor -> ignored)
        //     idx 3: 1010.0 (+10.0m >= 2m -> gain = 10.0, anchor = 1010.0)
        //     idx 4: 1008.6 (-1.4m noise < 2m -> ignored, anchor = 1010.0)
        //     idx 5: 1015.0 (+5.0m vs 1010.0 >= 2m -> gain = 15.0, anchor = 1015.0)
        //     idx 6: 1010.0 (-5.0m loss >= 2m -> gain stays 15.0, anchor = 1010.0)
        // Indices 7..9 (last 30% = 3 points, 3 segments):
        //     idx 7: +500m, +60s, ele 1030.0 (+20m climb in tail that MUST be excluded)
        //     idx 8: +500m, +60s, ele 1050.0 (+20m)
        //     idx 9: +500m, +60s, ele 1070.0 (+20m)
        final gpx = _buildSimulatedGpx(
          startEle: 1000.0,
          segments: const [
            (stepM: 100.0, dtSec: 60, ele: 1001.4),
            (stepM: 100.0, dtSec: 60, ele: 1000.3),
            (stepM: 100.0, dtSec: 60, ele: 1010.0),
            (stepM: 100.0, dtSec: 60, ele: 1008.6),
            (stepM: 100.0, dtSec: 60, ele: 1015.0),
            (stepM: 100.0, dtSec: 60, ele: 1010.0),
            (stepM: 500.0, dtSec: 60, ele: 1030.0),
            (stepM: 500.0, dtSec: 60, ele: 1050.0),
            (stepM: 500.0, dtSec: 60, ele: 1070.0),
          ],
        );

        final points = GpsTrackCropper.extractTrackPoints(gpx);
        expect(points.length, 10);

        // Crop last 30% -> keep indices 0..6 (7 points)
        final preview = GpsTrackCropper.preview(points, 0, 6);
        expect(preview.startIndex, 0);
        expect(preview.endIndex, 6);
        expect(preview.distanceM, closeTo(600.0, 1.5));
        expect(preview.elevationGainM, closeTo(15.0, 1e-6));
        expect(preview.duration, const Duration(seconds: 360));

        // Verify exact haversine parity on cropped GPX waypoints
        final cropped = GpsTrackCropper.cropGpx(gpx, 0, 6);
        final croppedPts = cropped.trks.single.trksegs.single.trkpts;
        expect(croppedPts.length, 7);
        var expectedDist = 0.0;
        for (var i = 1; i < croppedPts.length; i++) {
          expectedDist += haversineMeters(croppedPts[i - 1], croppedPts[i]);
        }
        expect(preview.distanceM, closeTo(expectedDist, 1e-6));
      },
    );

    test(
      'cropGpx preserves valid GPX 1.1 metadata, name, waypoints, ele, and time without mutating source',
      () {
        final t0 = DateTime.utc(2026, 9, 10, 6, 30, 0);
        final gpx = _buildSimulatedGpx(
          startTime: t0,
          metadataName: 'Piatra Craiului Ridge',
          trkName: 'Creasta Nordică',
          segments: const [
            (stepM: 50.0, dtSec: 30, ele: 1510.0),
            (stepM: 50.0, dtSec: 30, ele: 1525.0),
            (stepM: 50.0, dtSec: 30, ele: 1540.0),
            (stepM: 50.0, dtSec: 30, ele: 1555.0),
          ],
        );

        final cropped = GpsTrackCropper.cropGpx(gpx, 1, 3);

        // Original GPX is untouched (5 points).
        expect(gpx.trks.single.trksegs.single.trkpts.length, 5);

        // Serialize to GPX 1.1 XML and parse back safely.
        final xml = serializeGpxToXml(cropped);
        expect(xml, contains('version="1.1"'));
        expect(xml, contains('<metadata>'));
        expect(xml, contains('Piatra Craiului Ridge'));
        expect(xml, contains('Creasta Nordică'));
        expect(xml, contains('<trkpt'));
        expect(xml, contains('<ele>'));
        expect(xml, contains('<time>'));

        final reparsed = parseGpxSafely(xml);
        expect(reparsed.version, '1.1');
        expect(reparsed.metadata?.name, 'Piatra Craiului Ridge');
        expect(reparsed.metadata?.desc, 'Test hike metadata');
        expect(reparsed.wpts.single.name, 'Cabana Start');
        expect(reparsed.trks.single.name, 'Creasta Nordică');

        final trkpts = reparsed.trks.single.trksegs.single.trkpts;
        expect(trkpts.length, 3); // indices 1, 2, 3
        expect(trkpts[0].ele, closeTo(1510.0, 1e-6));
        expect(trkpts[1].ele, closeTo(1525.0, 1e-6));
        expect(trkpts[2].ele, closeTo(1540.0, 1e-6));
        expect(trkpts[0].time, t0.add(const Duration(seconds: 30)));
        expect(trkpts[2].time, t0.add(const Duration(seconds: 90)));
      },
    );

    test('guards against leaving < 2 points in cropGpx and preview', () {
      final gpx = _buildSimulatedGpx(
        segments: const [
          (stepM: 50.0, dtSec: 30, ele: 1010.0),
          (stepM: 50.0, dtSec: 30, ele: 1020.0),
          (stepM: 50.0, dtSec: 30, ele: 1030.0),
        ],
      );
      final points = GpsTrackCropper.extractTrackPoints(gpx);
      expect(points.length, 4);

      // Same start & end -> 1 point (< 2) -> blocked!
      expect(() => GpsTrackCropper.cropGpx(gpx, 2, 2), throwsArgumentError);
      // Reversed -> 0 points (< 2) -> blocked!
      expect(() => GpsTrackCropper.cropGpx(gpx, 3, 1), throwsArgumentError);

      // Single-point GPX -> blocked!
      final singlePtGpx = Gpx()
        ..version = '1.1'
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(trkpts: [Wpt(lat: 45.4, lon: 25.5, ele: 1000.0)]),
            ],
          ),
        ];
      expect(
        () => GpsTrackCropper.cropGpx(singlePtGpx, 0, 0),
        throwsArgumentError,
      );
      final singlePoints = GpsTrackCropper.extractTrackPoints(singlePtGpx);
      expect(
        () => GpsTrackCropper.preview(singlePoints, 0, 0),
        throwsArgumentError,
      );

      // preview on >= 2 points clamps degenerate range so >= 2 points always remain.
      final clamped = GpsTrackCropper.preview(points, 2, 2);
      expect(clamped.endIndex - clamped.startIndex, greaterThanOrEqualTo(1));
    });
  });

  group('TrackCropSheet & TourDoneScreen integration', () {
    testWidgets(
      'TrackCropSheet renders fl_chart preview, RangeSlider, 1-tap vehicle trim, and returns selection',
      (tester) async {
        final segments = <({double stepM, int dtSec, double ele})>[
          for (var i = 0; i < 60; i++)
            (stepM: 12.0, dtSec: 10, ele: 1000.0 + i * 2.0),
          for (var i = 0; i < 12; i++)
            (stepM: 160.0, dtSec: 10, ele: 1120.0 - i * 3.0),
        ];
        final gpx = _buildSimulatedGpx(segments: segments);
        final points = GpsTrackCropper.extractTrackPoints(gpx);
        final suggestion = GpsTrackCropper.detectVehicleTail(points);
        expect(suggestion, isNotNull);

        TrackCropSelection? applied;

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    applied = await TrackCropSheet.show(
                      ctx,
                      points: points,
                      vehicleSuggestion: suggestion,
                    );
                  },
                  child: const Text('open-sheet'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('open-sheet'));
        await tester.pumpAndSettle();

        expect(find.byType(LineChart), findsOneWidget);
        expect(find.byType(RangeSlider), findsOneWidget);
        expect(
          find.byKey(const ValueKey('crop-sheet-vehicle-banner')),
          findsOneWidget,
        );

        // 1-tap trim moves end index to suggestedEndIndex and hides vehicle banner.
        await tester.tap(find.byKey(const ValueKey('crop-sheet-trim-tail')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('crop-sheet-vehicle-banner')),
          findsNothing,
        );

        await tester.tap(find.byKey(const ValueKey('crop-sheet-apply')));
        await tester.pumpAndSettle();

        expect(applied, isNotNull);
        expect(applied!.startIndex, 0);
        expect(applied!.endIndex, suggestion!.suggestedEndIndex);
      },
    );

    testWidgets(
      'TourDoneScreen shows vehicle banner and applies crop BEFORE publish/save',
      (tester) async {
        // 4.0 km hike + 2.5 km vehicle tail (150s @ 16.67 m/s)
        final segments = <({double stepM, int dtSec, double ele})>[
          for (var i = 0; i < 364; i++)
            (stepM: 11.0, dtSec: 10, ele: 1000.0 + (i * 0.5)),
          for (var i = 0; i < 15; i++)
            (stepM: 166.67, dtSec: 10, ele: 1182.0 - (i * 2.0)),
        ];
        final gpx = _buildSimulatedGpx(segments: segments);
        final rawXml = serializeGpxToXml(gpx);
        final fakePublish = _RecordingTourPublish();

        final args = TourDoneArgs(
          localId: 'local-crop-test-1',
          originalTrailId: 'trail999',
          trailName: 'Bucegi Hike',
          stats: const NavigationStats(
            distanceMeters: 6504,
            elapsed: Duration(seconds: 3790),
            elevationGainMeters: 182,
            elevationLossMeters: 30,
          ),
          startedAt: DateTime.utc(2026, 8, 20, 8, 0, 0),
          endedAt: DateTime.utc(2026, 8, 20, 9, 3, 10),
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
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: TourDoneScreen(args: args),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Auto-detected vehicle banner and Crop button are rendered.
        expect(
          find.byKey(const ValueKey('tour-done-vehicle-banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('tour-done-crop-button')),
          findsOneWidget,
        );

        // Tap 1-tap trim on TourDoneScreen banner.
        await tester.tap(
          find.byKey(const ValueKey('tour-done-trim-vehicle-tail')),
        );
        await tester.pumpAndSettle();

        // Banner disappears once trimmed.
        expect(
          find.byKey(const ValueKey('tour-done-vehicle-banner')),
          findsNothing,
        );

        // Publish and verify TourPublishRequest carries the cropped track & stats!
        await tester.ensureVisible(
          find.byKey(const ValueKey('tour-done-publish')),
        );
        await tester.tap(find.byKey(const ValueKey('tour-done-publish')));
        await tester.pumpAndSettle();

        expect(fakePublish.requests, hasLength(1));
        final req = fakePublish.requests.single;
        expect(req.distanceM, closeTo(4004.0, 30.0));
        expect(req.durationS, closeTo(3640, 20));
        expect(req.gpxData, isNotNull);

        final submittedGpx = parseGpxSafely(req.gpxData!);
        final submittedPts =
            submittedGpx.trks.single.trksegs.single.trkpts.length;
        expect(submittedPts, closeTo(365, 2));
      },
    );
  });
}
