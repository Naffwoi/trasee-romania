import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/track_replay_heatmap_layer.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart';
import 'package:hiiko/util/gpx/gps_track_cropper.dart'
    show TimedNavTrackPoint;
import 'package:hiiko/util/map/terrain_3d.dart';
import 'package:hiiko/util/map/track_replay_engine.dart';

/// Builds a synthetic 31-point track (`0..30`) consisting of:
/// - `0..10`: ascentSkinning (~5 km/h, gentle climb)
/// - `10..20`: lift (~14 km/h, steep steady climb)
/// - `20..30`: descentRun (~36 km/h, fast ski descent)
({
  List<TimedNavTrackPoint> points,
  List<ClassifiedActivitySegment> segments,
}) _buildSkinLiftDescentTrack() {
  final t0 = DateTime.utc(2026, 1, 15, 9, 0, 0);
  final points = <TimedNavTrackPoint>[];

  const baseLat = 45.4000;
  const baseLon = 25.5000;
  var cumDist = 0.0;
  var ele = 1200.0;
  var time = t0;

  // Point 0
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

  // 1..10: skinning ascent (~1.5 m/s ≈ 5.4 km/h, 10 s per edge -> 15 m/edge)
  for (var i = 1; i <= 10; i++) {
    const stepLat = 15.0 / 111320.0;
    const dEle = 2.0; // ~13.3% grade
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

  final skinEndLat = points.last.lat;

  // 11..20: lift (~4.0 m/s ≈ 14.4 km/h, 10 s per edge -> 40 m/edge)
  for (var i = 1; i <= 10; i++) {
    const stepLat = 40.0 / 111320.0;
    const dEle = 12.0; // 30% grade
    cumDist += 40.0;
    ele += dEle;
    time = time.add(const Duration(seconds: 10));
    points.add(
      TimedNavTrackPoint(
        lat: skinEndLat + i * stepLat,
        lon: baseLon,
        ele: ele,
        distanceM: cumDist,
        gradePct: (dEle / 40.0) * 100.0,
        time: time,
      ),
    );
  }

  final liftEndLat = points.last.lat;

  // 21..30: descentRun (~10.0 m/s ≈ 36.0 km/h, 5 s per edge -> 50 m/edge)
  for (var i = 1; i <= 10; i++) {
    const stepLon = 50.0 / 78200.0; // eastbound turn
    const dEle = -14.0; // -28% grade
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
      id: 'seg_skin',
      kind: ActivitySegmentKind.ascentSkinning,
      startIndex: 0,
      endIndex: 10,
      startDistanceM: points[0].distanceM,
      endDistanceM: points[10].distanceM,
      elevationGainM: 20.0,
      elevationLossM: 0.0,
      duration: const Duration(seconds: 100),
      avgSpeedMps: 1.5,
      maxSpeedMps: 1.5,
    ),
    ClassifiedActivitySegment(
      id: 'seg_lift',
      kind: ActivitySegmentKind.lift,
      startIndex: 10,
      endIndex: 20,
      startDistanceM: points[10].distanceM,
      endDistanceM: points[20].distanceM,
      elevationGainM: 120.0,
      elevationLossM: 0.0,
      duration: const Duration(seconds: 100),
      avgSpeedMps: 4.0,
      maxSpeedMps: 4.0,
    ),
    ClassifiedActivitySegment(
      id: 'seg_run',
      kind: ActivitySegmentKind.descentRun,
      startIndex: 20,
      endIndex: 30,
      startDistanceM: points[20].distanceM,
      endDistanceM: points[30].distanceM,
      elevationGainM: 0.0,
      elevationLossM: 140.0,
      duration: const Duration(seconds: 50),
      avgSpeedMps: 10.0,
      maxSpeedMps: 10.0,
    ),
  ];

  return (points: points, segments: segments);
}

/// Builds a 5-point (4-edge) track where each edge hits a distinct speed band
/// AND a distinct slope band, with speed vs slope deliberately non-aligned so
/// `speed` vs `slope` heatmap modes emit distinguishable color mappings:
/// - Edge 1: ~5 km/h (green `#22C55E`), ~80% / ~38.7° slope (purple `#8B5CF6`)
/// - Edge 2: ~16 km/h (amber `#F59E0B`), ~55% / ~28.8° slope (red `#EF4444`)
/// - Edge 3: ~32 km/h (red `#EF4444`), ~35% / ~19.3° slope (amber `#F59E0B`)
/// - Edge 4: ~54 km/h (purple `#8B5CF6`), ~5% / ~2.9° slope (green `#22C55E`)
List<TimedNavTrackPoint> _buildFourBandTrack() {
  final t0 = DateTime.utc(2026, 1, 15, 10, 0, 0);
  // Step north ~100 m per edge at ~111,320 m/deg -> ~0.00089831 deg lat.
  const dLat100m = 100.0 / 111320.0;
  const baseLat = 45.5;
  const baseLon = 25.5;

  // Exact speeds (km/h):
  // Edge 1: 100m / 72s = 1.3889 m/s = 5.0 km/h; dEle = +80m (80% -> 38.66°)
  // Edge 2: 100m / 22s = 4.5455 m/s = 16.36 km/h; dEle = +55m (55% -> 28.81°)
  // Edge 3: 100m / 11s = 9.0909 m/s = 32.73 km/h; dEle = -35m (-35% -> 19.29°)
  // Edge 4: 100m / 6.67s ≈ 15.0 m/s = 54.0 km/h; dEle = -5m (-5% -> 2.86°)
  return [
    TimedNavTrackPoint(
      lat: baseLat,
      lon: baseLon,
      ele: 1000.0,
      distanceM: 0.0,
      gradePct: 0.0,
      time: t0,
    ),
    TimedNavTrackPoint(
      lat: baseLat + 1 * dLat100m,
      lon: baseLon,
      ele: 1080.0,
      distanceM: 100.0,
      gradePct: 80.0,
      time: t0.add(const Duration(seconds: 72)),
    ),
    TimedNavTrackPoint(
      lat: baseLat + 2 * dLat100m,
      lon: baseLon,
      ele: 1135.0,
      distanceM: 200.0,
      gradePct: 55.0,
      time: t0.add(const Duration(seconds: 72 + 22)),
    ),
    TimedNavTrackPoint(
      lat: baseLat + 3 * dLat100m,
      lon: baseLon,
      ele: 1100.0,
      distanceM: 300.0,
      gradePct: -35.0,
      time: t0.add(const Duration(seconds: 72 + 22 + 11)),
    ),
    TimedNavTrackPoint(
      lat: baseLat + 4 * dLat100m,
      lon: baseLon,
      ele: 1095.0,
      distanceM: 400.0,
      gradePct: -5.0,
      time: t0.add(const Duration(seconds: 72 + 22 + 11) +
          const Duration(milliseconds: 6667)),
    ),
  ];
}

void main() {
  group('TrackReplayEngine — skipLiftsAndPauses timeline filtering', () {
    test(
      'skipLiftsAndPauses == true visits [0..10] and [20..30] and NEVER enters lift interior 11..19',
      () {
        final track = _buildSkinLiftDescentTrack();
        final engine = TrackReplayEngine(
          points: track.points,
          segments: track.segments,
          skipLiftsAndPauses: true,
        );
        addTearDown(engine.dispose);

        final visitedIndices = <int>{};
        final visitedKinds = <ActivitySegmentKind>{};

        for (var step = 0; step <= 200; step++) {
          final p = step / 200.0;
          engine.seek(p);
          final idx = engine.replayIndex;
          final sample = engine.activePoint;
          expect(sample, isNotNull);
          expect(sample!.pointIndex, idx);
          visitedIndices.add(idx);
          visitedKinds.add(sample.segmentKind);

          // Must NEVER enter lift interior 11..19
          expect(
            idx >= 11 && idx <= 19,
            isFalse,
            reason: 'Progress $p entered lift interior index $idx',
          );
          expect(sample.segmentKind, isNot(ActivitySegmentKind.lift));
          expect(sample.segmentKind, isNot(ActivitySegmentKind.pause));
          expect(sample.segmentKind, isNot(ActivitySegmentKind.vehicleDrive));
        }

        // Verify start, end, and both active phases are traversed.
        expect(visitedIndices.contains(0), isTrue);
        expect(visitedIndices.contains(10), isTrue);
        expect(visitedIndices.contains(20), isTrue);
        expect(visitedIndices.contains(30), isTrue);
        expect(
          visitedIndices.any((i) => i >= 1 && i <= 9),
          isTrue,
        );
        expect(
          visitedIndices.any((i) => i >= 21 && i <= 29),
          isTrue,
        );
        expect(
          visitedKinds,
          containsAll(<ActivitySegmentKind>[
            ActivitySegmentKind.ascentSkinning,
            ActivitySegmentKind.descentRun,
          ]),
        );
      },
    );

    test(
      'skipLiftsAndPauses == false visits the whole 0..30 span including lift interior 11..19',
      () {
        final track = _buildSkinLiftDescentTrack();
        final engine = TrackReplayEngine(
          points: track.points,
          segments: track.segments,
          skipLiftsAndPauses: false,
        );
        addTearDown(engine.dispose);

        final visitedIndices = <int>{};
        final visitedKinds = <ActivitySegmentKind>{};

        for (var step = 0; step <= 200; step++) {
          engine.seek(step / 200.0);
          visitedIndices.add(engine.replayIndex);
          visitedKinds.add(engine.activePoint!.segmentKind);
        }

        for (var i = 0; i <= 30; i++) {
          expect(
            visitedIndices.contains(i),
            isTrue,
            reason: 'Expected full replay to visit index $i',
          );
        }
        expect(visitedKinds, contains(ActivitySegmentKind.lift));
      },
    );

    test('toggling skipLiftsAndPauses updates activePoint off lift immediately', () {
      final track = _buildSkinLiftDescentTrack();
      final engine = TrackReplayEngine(
        points: track.points,
        segments: track.segments,
        skipLiftsAndPauses: false,
      );
      addTearDown(engine.dispose);

      // Seek to middle of lift (around progress 0.40 -> index ~14..16).
      engine.seek(0.40);
      expect(engine.activePoint!.segmentKind, ActivitySegmentKind.lift);
      expect(engine.replayIndex, inInclusiveRange(11, 19));

      engine.skipLiftsAndPauses = true;
      expect(engine.replayIndex < 11 || engine.replayIndex > 19, isTrue);
      expect(engine.activePoint!.segmentKind.isActive, isTrue);
    });
  });

  group('TrackReplayEngine — playbackSpeed multipliers (1x, 2x, 4x)', () {
    test('advance(dt) scales progress linearly by playbackSpeed', () {
      final track = _buildSkinLiftDescentTrack();
      const dt = Duration(seconds: 2);

      final engine1x = TrackReplayEngine(
        points: track.points,
        segments: track.segments,
        playbackSpeed: 1.0,
      );
      final engine2x = TrackReplayEngine(
        points: track.points,
        segments: track.segments,
        playbackSpeed: 2.0,
      );
      final engine4x = TrackReplayEngine(
        points: track.points,
        segments: track.segments,
        playbackSpeed: 4.0,
      );
      addTearDown(() {
        engine1x.dispose();
        engine2x.dispose();
        engine4x.dispose();
      });

      engine1x.advance(dt);
      engine2x.advance(dt);
      engine4x.advance(dt);

      expect(engine1x.progress, greaterThan(0.0));
      expect(engine2x.progress, closeTo(engine1x.progress * 2.0, 1e-9));
      expect(engine4x.progress, closeTo(engine1x.progress * 4.0, 1e-9));

      // Advancing past 1.0 clamps cleanly to 1.0.
      engine4x.advance(const Duration(minutes: 5));
      expect(engine4x.progress, 1.0);
    });
  });

  group('TrackReplayEngine — buildHeatmapGeoJson (speed vs slope)', () {
    test(
      'emits valid FeatureCollection with semantic palette #22C55E -> #F59E0B -> #EF4444 -> #8B5CF6 for speed and slope',
      () {
        final points = _buildFourBandTrack();
        final engine = TrackReplayEngine(
          points: points,
          segments: const [],
        );
        addTearDown(engine.dispose);

        final speedGeo = engine.buildHeatmapGeoJson(
          mode: ReplayHeatmapColorMode.speed,
        );
        final slopeGeo = engine.buildHeatmapGeoJson(
          mode: ReplayHeatmapColorMode.slope,
        );

        for (final geo in [speedGeo, slopeGeo]) {
          expect(geo['type'], 'FeatureCollection');
          final features = geo['features'] as List<dynamic>;
          expect(features, hasLength(4));
          for (final raw in features) {
            final f = raw as Map<String, dynamic>;
            expect(f['type'], 'Feature');
            final geom = f['geometry'] as Map<String, dynamic>;
            expect(geom['type'], 'LineString');
            final coords = geom['coordinates'] as List<dynamic>;
            expect(coords.length, greaterThanOrEqualTo(2));
            final props = f['properties'] as Map<String, dynamic>;
            expect(props['color'], isA<String>());
            expect(props['speedKmh'], isA<num>());
            expect(props['gradePct'], isA<num>());
          }
        }

        final speedColors = (speedGeo['features'] as List<dynamic>)
            .map((f) => ((f as Map)['properties'] as Map)['color'] as String)
            .toList();
        final slopeColors = (slopeGeo['features'] as List<dynamic>)
            .map((f) => ((f as Map)['properties'] as Map)['color'] as String)
            .toList();

        // Speed climbs low -> moderate -> high -> extreme
        expect(speedColors, ['#22C55E', '#F59E0B', '#EF4444', '#8B5CF6']);
        // Slope descends extreme -> high -> moderate -> low
        expect(slopeColors, ['#8B5CF6', '#EF4444', '#F59E0B', '#22C55E']);
        expect(speedColors, isNot(equals(slopeColors)));
      },
    );
  });

  group('TrackReplayEngine — camera & edge cases', () {
    test('activePoint includes composed 3D FlyoverCameraSpec and telemetry', () {
      final track = _buildSkinLiftDescentTrack();
      final engine = TrackReplayEngine(
        points: track.points,
        segments: track.segments,
      );
      addTearDown(engine.dispose);

      engine.seek(0.0);
      final start = engine.activePoint!;
      expect(start.eleM, closeTo(1200.0, 1e-3));
      expect(start.camera, isA<FlyoverCameraSpec>());
      expect(start.camera.pitchDeg, inInclusiveRange(58.0, 62.0));
      expect(start.camera.zoom, inInclusiveRange(12.8, 15.2));
      expect(start.camera.bearingDeg, inInclusiveRange(0.0, 360.0));
      expect(
        start.camera.lat.isFinite && start.camera.lon.isFinite,
        isTrue,
      );
      expect(math.max(0.0, start.speedKmh), start.speedKmh);
    });

    test('empty points produces null activePoint and empty GeoJSON safely', () {
      final engine = TrackReplayEngine(
        points: const [],
        segments: const [],
      );
      addTearDown(engine.dispose);

      expect(engine.replayIndex, 0);
      expect(engine.activePoint, isNull);
      engine.advance(const Duration(seconds: 1));
      expect(engine.activePoint, isNull);

      final geo = engine.buildHeatmapGeoJson();
      expect(geo['type'], 'FeatureCollection');
      expect(geo['features'], isEmpty);

      final emptyCursor =
          jsonDecode(TrackReplayHeatmapLayer.buildCursorGeoJson(null))
              as Map<String, dynamic>;
      expect(emptyCursor['type'], 'FeatureCollection');
      expect(emptyCursor['features'], isEmpty);
    });

    test(
      'skipLiftsAndPauses skips pause and vehicleDrive and returns null if all inactive',
      () {
        final track = _buildSkinLiftDescentTrack();
        final allInactive = TrackReplayEngine(
          points: track.points.sublist(10, 21),
          segments: const [
            ClassifiedActivitySegment(
              id: 'only_lift',
              kind: ActivitySegmentKind.lift,
              startIndex: 0,
              endIndex: 10,
              startDistanceM: 0,
              endDistanceM: 400,
              elevationGainM: 120,
              elevationLossM: 0,
              duration: Duration(seconds: 100),
              avgSpeedMps: 4.0,
              maxSpeedMps: 4.0,
            ),
          ],
          skipLiftsAndPauses: true,
        );
        addTearDown(allInactive.dispose);
        expect(allInactive.activePoint, isNull);

        // Replace segment 0 with pause, segment 2 with vehicleDrive, keep 1..10 active?
        // Actually test pause (0..10) + active (10..20) + vehicleDrive (20..30).
        final mixedEngine = TrackReplayEngine(
          points: track.points,
          segments: [
            track.segments[0].copyWith(kind: ActivitySegmentKind.pause),
            track.segments[1].copyWith(kind: ActivitySegmentKind.ascentHike),
            track.segments[2].copyWith(kind: ActivitySegmentKind.vehicleDrive),
          ],
          skipLiftsAndPauses: true,
        );
        addTearDown(mixedEngine.dispose);

        for (var step = 0; step <= 50; step++) {
          mixedEngine.seek(step / 50.0);
          expect(mixedEngine.replayIndex, inInclusiveRange(10, 20));
          expect(
            mixedEngine.activePoint!.segmentKind,
            ActivitySegmentKind.ascentHike,
          );
        }

        final cursorJson = jsonDecode(
          TrackReplayHeatmapLayer.buildCursorGeoJson(mixedEngine.activePoint),
        ) as Map<String, dynamic>;
        expect(cursorJson['type'], 'FeatureCollection');
        final features = cursorJson['features'] as List<dynamic>;
        expect(features, hasLength(1));
        final feat = features.single as Map<String, dynamic>;
        expect((feat['geometry'] as Map)['type'], 'Point');
        expect((feat['properties'] as Map)['segmentKind'], 'ascentHike');
      },
    );
  });
}
