import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart' hide GpxReader;
import 'package:hiiko/util/gpx/activity_segment_classifier.dart';
import 'package:hiiko/util/gpx/gps_track_cropper.dart';

/// Advances from ([lat], [lon]) by [northM] meters north and [eastM] meters
/// east using spherical earth approximations.
({double lat, double lon}) _offsetMeters(
  double lat,
  double lon, {
  double northM = 0.0,
  double eastM = 0.0,
}) {
  const earthRadiusM = 6371000.0;
  final dLatDeg = (northM / earthRadiusM) * (180.0 / math.pi);
  final cosLat = math.cos(lat * math.pi / 180.0);
  final dLonDeg =
      cosLat.abs() > 1e-6
          ? (eastM / (earthRadiusM * cosLat)) * (180.0 / math.pi)
          : 0.0;
  return (lat: lat + dLatDeg, lon: lon + dLonDeg);
}

typedef _TrackStep = ({
  double northM,
  double eastM,
  int dtSec,
  double ele,
});

Gpx _buildGpx({
  required List<_TrackStep> steps,
  double startLat = 45.4000,
  double startLon = 25.5000,
  double startEle = 1000.0,
  DateTime? startTime,
  bool includeTimestamps = true,
  bool includeElevation = true,
}) {
  final t0 = startTime ?? DateTime.utc(2026, 2, 14, 9, 0, 0);
  var lat = startLat;
  var lon = startLon;
  var t = t0;

  final wpts = <Wpt>[
    Wpt(
      lat: lat,
      lon: lon,
      ele: includeElevation ? startEle : null,
      time: includeTimestamps ? t : null,
    ),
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
    wpts.add(
      Wpt(
        lat: lat,
        lon: lon,
        ele: includeElevation ? step.ele : null,
        time: includeTimestamps ? t : null,
      ),
    );
  }

  return Gpx()
    ..version = '1.1'
    ..creator = 'HiikoTest'
    ..trks = [
      Trk(
        name: 'Winter Test Track',
        trksegs: [Trkseg(trkpts: wpts)],
      ),
    ];
}

void _expectContiguousIndexBounds(
  ActivitySegmentSummary summary,
  int pointCount,
) {
  expect(summary.segments, isNotEmpty);
  expect(summary.segments.first.startIndex, 0);
  expect(summary.segments.last.endIndex, pointCount - 1);
  for (var i = 0; i < summary.segments.length; i++) {
    final seg = summary.segments[i];
    expect(seg.endIndex, greaterThan(seg.startIndex));
    expect(seg.id, isNotEmpty);
    if (i > 0) {
      expect(seg.startIndex, summary.segments[i - 1].endIndex);
    }
  }
}

void main() {
  group('ActivitySegmentClassifier', () {
    test(
      '1. skiTouring: separates +450 m ascentSkinning (1.1 m/s) and -450 m descentRun (9.5 m/s)',
      () {
        // Ascent: 100 steps * 10s = 1000s, 11.0 m/step = 1.1 m/s, +4.5 m/step -> 1450 m.
        // Descent: 20 steps * 10s = 200s, 95.0 m/step = 9.5 m/s (~34.2 km/h), -22.5 m/step -> 1000 m.
        final steps = <_TrackStep>[
          for (var i = 1; i <= 100; i++)
            (northM: 11.0, eastM: 0.0, dtSec: 10, ele: 1000.0 + i * 4.5),
          for (var i = 1; i <= 20; i++)
            (northM: 95.0, eastM: 0.0, dtSec: 10, ele: 1450.0 - i * 22.5),
        ];

        final gpx = _buildGpx(steps: steps);
        final points = GpsTrackCropper.extractTrackPoints(gpx);
        final summary = ActivitySegmentClassifier.classifyFromGpx(
          gpx,
          sportMode: ActivitySportMode.skiTouring,
        );

        _expectContiguousIndexBounds(summary, points.length);
        expect(summary.segments.length, 2);
        expect(summary.segments[0].kind, ActivitySegmentKind.ascentSkinning);
        expect(summary.segments[1].kind, ActivitySegmentKind.descentRun);
        expect(summary.runCount, 1);
        expect(summary.liftCount, 0);
        expect(summary.totalAscentM, closeTo(450.0, 5.0));
        expect(summary.totalRunDescentM, closeTo(450.0, 5.0));
        expect(summary.topSpeedKmh, greaterThanOrEqualTo(33.0));
        expect(summary.vehicleDuration, Duration.zero);
        expect(summary.activeDuration, const Duration(seconds: 1200));
      },
    );

    test(
      '2. alpineSki: detects linear chairlift (+320 m at 4.2 m/s) separately from descentRun without adding lift gain to active totalAscentM',
      () {
        // Lift: 20 steps * 10s = 200s, 42.0 m/step = 4.2 m/s straight north, +16 m/step -> +320 m.
        // Descent: 15 steps * 10s = 150s, 100.0 m/step = 10.0 m/s south, -21.333 m/step -> -320 m.
        final steps = <_TrackStep>[
          for (var i = 1; i <= 20; i++)
            (northM: 42.0, eastM: 0.0, dtSec: 10, ele: 1200.0 + i * 16.0),
          for (var i = 1; i <= 15; i++)
            (northM: -100.0, eastM: 0.0, dtSec: 10, ele: 1520.0 - i * (320.0 / 15.0)),
        ];

        final gpx = _buildGpx(steps: steps, startEle: 1200.0);
        final points = GpsTrackCropper.extractTrackPoints(gpx);
        final summary = ActivitySegmentClassifier.classify(
          points,
          sportMode: ActivitySportMode.alpineSki,
        );

        _expectContiguousIndexBounds(summary, points.length);
        expect(summary.segments.length, 2);
        expect(summary.segments[0].kind, ActivitySegmentKind.lift);
        expect(summary.segments[1].kind, ActivitySegmentKind.descentRun);
        expect(summary.liftCount, 1);
        expect(summary.runCount, 1);
        expect(summary.totalAscentM, closeTo(0.0, 0.5));
        expect(summary.totalRunDescentM, closeTo(320.0, 5.0));
        expect(summary.topSpeedKmh, closeTo(36.0, 2.0));
        expect(summary.activeDuration, const Duration(seconds: 150));
      },
    );

    test(
      '3. mid-track vehicleDrive: classifies 42 km/h (11.6 m/s) flat road segment for 90s between two runs as vehicleDrive',
      () {
        // Run 1: 12 steps * 10s = 120s, 80 m/step (8.0 m/s), -20 m/step -> -240 m.
        // Mid-track car drive: 9 steps * 10s = 90s, 116 m/step (11.6 m/s = 41.76 km/h), flat.
        // Run 2: 12 steps * 10s = 120s, 80 m/step (8.0 m/s), -20 m/step -> -240 m.
        final steps = <_TrackStep>[
          for (var i = 1; i <= 12; i++)
            (northM: 80.0, eastM: 0.0, dtSec: 10, ele: 1800.0 - i * 20.0),
          for (var i = 1; i <= 9; i++)
            (northM: 116.0, eastM: 0.0, dtSec: 10, ele: 1560.0),
          for (var i = 1; i <= 12; i++)
            (northM: 80.0, eastM: 0.0, dtSec: 10, ele: 1560.0 - i * 20.0),
        ];

        final gpx = _buildGpx(steps: steps, startEle: 1800.0);
        final points = GpsTrackCropper.extractTrackPoints(gpx);
        final summary = ActivitySegmentClassifier.classify(
          points,
          sportMode: ActivitySportMode.alpineSki,
        );

        _expectContiguousIndexBounds(summary, points.length);
        expect(
          summary.segments.map((s) => s.kind).toList(),
          [
            ActivitySegmentKind.descentRun,
            ActivitySegmentKind.vehicleDrive,
            ActivitySegmentKind.descentRun,
          ],
        );
        expect(summary.runCount, 2);
        expect(summary.vehicleDuration, greaterThanOrEqualTo(const Duration(seconds: 90)));
        expect(summary.totalRunDescentM, closeTo(480.0, 5.0));
        // Car speed must not inflate human topSpeedKmh.
        expect(summary.topSpeedKmh, closeTo(28.8, 2.0));
      },
    );

    test(
      '4. timestamp-less GPX (ele-only): classifies safely into ascentHike/descentRun with topSpeedKmh == 0 and no false vehicleDrive',
      () {
        final steps = <_TrackStep>[
          for (var i = 1; i <= 25; i++)
            (northM: 15.0, eastM: 0.0, dtSec: 10, ele: 1000.0 + i * 8.0),
          for (var i = 1; i <= 25; i++)
            (northM: 15.0, eastM: 0.0, dtSec: 10, ele: 1200.0 - i * 8.0),
        ];

        final gpx = _buildGpx(
          steps: steps,
          startEle: 1000.0,
          includeTimestamps: false,
        );
        final points = GpsTrackCropper.extractTrackPoints(gpx);
        final summary = ActivitySegmentClassifier.classifyFromGpx(
          gpx,
          sportMode: ActivitySportMode.skiTouring,
        );

        _expectContiguousIndexBounds(summary, points.length);
        expect(
          summary.segments.map((s) => s.kind).toList(),
          [
            ActivitySegmentKind.ascentHike,
            ActivitySegmentKind.descentRun,
          ],
        );
        expect(summary.topSpeedKmh, 0.0);
        expect(summary.vehicleDuration, Duration.zero);
        expect(summary.totalAscentM, closeTo(200.0, 5.0));
        expect(summary.totalRunDescentM, closeTo(200.0, 5.0));
      },
    );

    test('detects pause (< 0.45 m/s sustained >= 45 s) mid-tour', () {
      final steps = <_TrackStep>[
        for (var i = 1; i <= 20; i++)
          (northM: 11.0, eastM: 0.0, dtSec: 10, ele: 1000.0 + i * 2.5),
        // 60 s pause (0.1 m/s)
        for (var i = 1; i <= 6; i++)
          (northM: 1.0, eastM: 0.0, dtSec: 10, ele: 1050.0),
        for (var i = 1; i <= 20; i++)
          (northM: 11.0, eastM: 0.0, dtSec: 10, ele: 1050.0 + i * 2.5),
      ];

      final gpx = _buildGpx(steps: steps);
      final points = GpsTrackCropper.extractTrackPoints(gpx);
      final summary = ActivitySegmentClassifier.classify(
        points,
        sportMode: ActivitySportMode.hiking,
      );

      _expectContiguousIndexBounds(summary, points.length);
      expect(
        summary.segments.map((s) => s.kind).toList(),
        [
          ActivitySegmentKind.ascentHike,
          ActivitySegmentKind.pause,
          ActivitySegmentKind.ascentHike,
        ],
      );
      expect(summary.activeDuration, const Duration(seconds: 400));
    });

    test(
      'vehicleDrive tolerates brief <= 30 s traffic stop inside sustained drive',
      () {
        final steps = <_TrackStep>[
          for (var i = 1; i <= 15; i++)
            (northM: 11.0, eastM: 0.0, dtSec: 10, ele: 900.0 + i * 2.0),
          // First drive leg: 30s at 12 m/s
          for (var i = 1; i <= 3; i++)
            (northM: 120.0, eastM: 0.0, dtSec: 10, ele: 930.0),
          // 20s traffic stop at 0.5 m/s
          for (var i = 1; i <= 2; i++)
            (northM: 5.0, eastM: 0.0, dtSec: 10, ele: 930.0),
          // Second drive leg: 40s at 12 m/s
          for (var i = 1; i <= 4; i++)
            (northM: 120.0, eastM: 0.0, dtSec: 10, ele: 930.0),
        ];

        final gpx = _buildGpx(steps: steps, startEle: 900.0);
        final points = GpsTrackCropper.extractTrackPoints(gpx);
        final summary = ActivitySegmentClassifier.classify(
          points,
          sportMode: ActivitySportMode.hiking,
        );

        _expectContiguousIndexBounds(summary, points.length);
        expect(summary.segments.length, 2);
        expect(summary.segments[0].kind, ActivitySegmentKind.ascentHike);
        expect(summary.segments[1].kind, ActivitySegmentKind.vehicleDrive);
        expect(
          summary.vehicleDuration,
          greaterThanOrEqualTo(const Duration(seconds: 90)),
        );
      },
    );

    test(
      'switchback uphill skinning at 2.2 m/s (low straightness) is NOT misclassified as lift',
      () {
        // Zig-zag east/west switchbacks: 30m east + 6m north, then 30m west + 6m north
        // Path per 2 steps ~ 61.2m, chord ~ 12m -> straightness ~ 0.20 < 0.92
        final steps = <_TrackStep>[
          for (var i = 1; i <= 20; i++)
            (
              northM: 6.0,
              eastM: i.isOdd ? 24.0 : -24.0,
              dtSec: 10,
              ele: 1100.0 + i * 3.0,
            ),
        ];

        final gpx = _buildGpx(steps: steps, startEle: 1100.0);
        final points = GpsTrackCropper.extractTrackPoints(gpx);
        final summary = ActivitySegmentClassifier.classify(
          points,
          sportMode: ActivitySportMode.skiTouring,
        );

        _expectContiguousIndexBounds(summary, points.length);
        expect(summary.liftCount, 0);
        expect(summary.segments.single.kind, ActivitySegmentKind.ascentSkinning);
        expect(summary.totalAscentM, closeTo(60.0, 2.0));
      },
    );

    test(
      'descentRun coalesces brief < 15 s flat traverse without splitting the run',
      () {
        final steps = <_TrackStep>[
          for (var i = 1; i <= 10; i++)
            (northM: 80.0, eastM: 0.0, dtSec: 10, ele: 1600.0 - i * 15.0),
          // 10s flat traverse at 2.5 m/s (< 15s)
          (northM: 25.0, eastM: 0.0, dtSec: 10, ele: 1450.0),
          for (var i = 1; i <= 10; i++)
            (northM: 80.0, eastM: 0.0, dtSec: 10, ele: 1450.0 - i * 15.0),
        ];

        final gpx = _buildGpx(steps: steps, startEle: 1600.0);
        final points = GpsTrackCropper.extractTrackPoints(gpx);
        final summary = ActivitySegmentClassifier.classify(
          points,
          sportMode: ActivitySportMode.snowboard,
        );

        _expectContiguousIndexBounds(summary, points.length);
        expect(summary.runCount, 1);
        expect(summary.segments.single.kind, ActivitySegmentKind.descentRun);
        expect(summary.totalRunDescentM, closeTo(300.0, 5.0));
      },
    );

    test(
      'ignores single isolated GPS teleport spike during hike (no false vehicleDrive or inflated topSpeedKmh)',
      () {
        final steps = <_TrackStep>[
          for (var i = 1; i <= 20; i++)
            (northM: 12.0, eastM: 0.0, dtSec: 10, ele: 1000.0 + i * 1.0),
          // Single 300 m teleport spike in 5 s (60 m/s)
          (northM: 300.0, eastM: 0.0, dtSec: 5, ele: 1020.0),
          for (var i = 1; i <= 20; i++)
            (northM: 12.0, eastM: 0.0, dtSec: 10, ele: 1020.0 + i * 1.0),
        ];

        final gpx = _buildGpx(steps: steps);
        final points = GpsTrackCropper.extractTrackPoints(gpx);
        final summary = ActivitySegmentClassifier.classify(
          points,
          sportMode: ActivitySportMode.hiking,
        );

        _expectContiguousIndexBounds(summary, points.length);
        expect(summary.vehicleDuration, Duration.zero);
        expect(summary.segments.single.kind, ActivitySegmentKind.ascentHike);
        expect(summary.topSpeedKmh, lessThan(15.0));
      },
    );

    test('handles empty or single-point track gracefully', () {
      const empty = <TimedNavTrackPoint>[];
      final emptySummary = ActivitySegmentClassifier.classify(empty);
      expect(emptySummary.segments, isEmpty);
      expect(emptySummary.runCount, 0);
      expect(emptySummary.liftCount, 0);
      expect(emptySummary.topSpeedKmh, 0.0);
      expect(emptySummary.activeDuration, Duration.zero);
      expect(emptySummary.vehicleDuration, Duration.zero);

      final single = [
        TimedNavTrackPoint(
          lat: 45.4,
          lon: 25.5,
          ele: 1000.0,
          distanceM: 0.0,
          gradePct: 0.0,
          time: DateTime.utc(2026, 2, 14, 9, 0),
        ),
      ];
      final singleSummary = ActivitySegmentClassifier.classify(single);
      expect(singleSummary.segments, isEmpty);
    });
  });
}
