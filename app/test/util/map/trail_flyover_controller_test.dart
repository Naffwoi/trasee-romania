import 'dart:convert';

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/util/map/terrain_3d.dart';
import 'package:hiiko/util/map/trail_flyover_controller.dart';

class _TestTickerProvider implements TickerProvider {
  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

/// Builds a 90° L-shaped polyline: 1 km due North (bearing 0°) then 1 km due
/// East (bearing 90°) sampled every ~50 m so cumulative arc-length is ~2000 m.
List<({double lat, double lon})> _northThenEastTrack() {
  final pts = <({double lat, double lon})>[];
  const baseLat = 45.0;
  const baseLon = 25.0;
  // 1 deg lat ≈ 111.32 km -> 1 km ≈ 0.008983 deg (20 steps of 50 m)
  const dLat1km = 1000.0 / 111320.0;
  // At 45°N, 1 deg lon ≈ 78.71 km -> 1 km ≈ 0.01270 deg
  const dLon1km = 1000.0 / 78715.0;

  for (var i = 0; i <= 20; i++) {
    pts.add((lat: baseLat + dLat1km * (i / 20.0), lon: baseLon));
  }
  final cornerLat = baseLat + dLat1km;
  for (var j = 1; j <= 20; j++) {
    pts.add((lat: cornerLat, lon: baseLon + dLon1km * (j / 20.0)));
  }
  return pts;
}

/// Builds a track turning across the 360°/0° North seam: 350° -> 10°.
List<({double lat, double lon})> _northSeamWrapTrack() {
  return const [
    (lat: 45.0000, lon: 25.0022), // start
    (lat: 45.0090, lon: 25.0000), // heading ~350° NNW (~1 km)
    (lat: 45.0180, lon: 25.0022), // heading ~10° NNE (~1 km)
  ];
}

void main() {
  group('TrailFlyoverController — geometry, ±120m smoothing & 0/360° wrap', () {
    test('90-degree North->East corner interpolates bearing along shortest arc (~45°, never 315°)', () {
      final frames = <FlyoverCameraFrame>[];
      final controller = TrailFlyoverController(
        vsync: _TestTickerProvider(),
        points: _northThenEastTrack(),
        onCameraFrame: frames.add,
      );
      addTearDown(controller.dispose);

      final startFrame = controller.frameAtProgress(0.0);
      expect(startFrame.distanceM, closeTo(0.0, 1e-3));
      // Bearing near 0° (either 0..8 or 352..360)
      final startBearing = startFrame.bearingDeg % 360;
      expect(startBearing <= 8.0 || startBearing >= 352.0, isTrue);

      final cornerFrame = controller.frameAtProgress(0.5);
      // At the 1 km corner, ±120m smoothing blends 0° and 90° -> ~45° (never 225° or 315°!)
      expect(cornerFrame.bearingDeg, inInclusiveRange(30.0, 60.0));
      expect(cornerFrame.distanceM, closeTo(controller.totalDistanceM * 0.5, 15.0));

      final endFrame = controller.frameAtProgress(1.0);
      expect(endFrame.bearingDeg, inInclusiveRange(82.0, 98.0));
    });

    test('350° -> 10° wrap across due North interpolates through 0° (never 180° spin)', () {
      final controller = TrailFlyoverController(
        vsync: _TestTickerProvider(),
        points: _northSeamWrapTrack(),
        onCameraFrame: (_) {},
      );
      addTearDown(controller.dispose);

      final seamFrame = controller.frameAtProgress(0.5);
      final b = seamFrame.bearingDeg % 360.0;
      expect(
        b <= 15.0 || b >= 345.0,
        isTrue,
        reason: 'Expected bearing near 0° across North seam, got $b°',
      );
    });

    test('DI-13 terrain_3d flyoverCameraForProgress & 2.5D hillshade fallback', () {
      final cam25d = flyoverCameraForProgress(
        lat: 45.4,
        lon: 25.4,
        bearingDeg: 42.0,
        totalDistanceM: 8000.0,
        terrainSupported: false,
      );
      final cam3d = flyoverCameraForProgress(
        lat: 45.4,
        lon: 25.4,
        bearingDeg: 42.0,
        totalDistanceM: 8000.0,
        terrainSupported: true,
      );

      expect(cam25d.pitchDeg, inInclusiveRange(58.0, 60.0));
      expect(cam3d.pitchDeg, closeTo(62.0, 0.1));
      expect(cam25d.zoom, inInclusiveRange(12.8, 15.2));

      final fallbackStyle = withTerrain(
        jsonEncode({
          'version': 8,
          'sources': {},
          'layers': [
            {'id': 'hillshade', 'type': 'hillshade'},
          ],
        }),
        on: true,
        terrainSupported: false,
      );
      final decoded = jsonDecode(fallbackStyle) as Map<String, dynamic>;
      final layer = (decoded['layers'] as List).single as Map<String, dynamic>;
      expect((layer['paint'] as Map<String, dynamic>)['hillshade-exaggeration'], 0.8);
    });
  });

  group('TrailFlyoverController — 15s playback lifecycle & gesture stop', () {
    testWidgets('stops immediately on CameraChangeReason.apiGesture without throwing', (tester) async {
      final frames = <FlyoverCameraFrame>[];
      var completedCalls = 0;

      final controller = TrailFlyoverController(
        vsync: tester,
        points: _northThenEastTrack(),
        onCameraFrame: frames.add,
        onCompleted: () => completedCalls++,
      );
      addTearDown(controller.dispose);

      controller.start();
      expect(controller.isPlaying, isTrue);

      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(frames, isNotEmpty);
      expect(frames.last.progress, closeTo(0.20, 0.05));

      // Programmatic camera animation event must NOT cancel flyover
      controller.handleCameraMoveReason(ml.CameraChangeReason.developerAnimation);
      expect(controller.isPlaying, isTrue);

      // User drag/pinch gesture stops flyover immediately
      final countAtStop = frames.length;
      controller.handleCameraMoveReason(ml.CameraChangeReason.apiGesture);
      expect(controller.isPlaying, isFalse);
      expect(completedCalls, 0);

      await tester.pump(const Duration(seconds: 5));
      expect(frames.length, countAtStop);
    });

    testWidgets('completes cleanly at 15s (progress == 1.0) and triggers onCompleted', (tester) async {
      final frames = <FlyoverCameraFrame>[];
      var completedCalls = 0;

      final controller = TrailFlyoverController(
        vsync: tester,
        points: _northThenEastTrack(),
        onCameraFrame: frames.add,
        onCompleted: () => completedCalls++,
      );
      addTearDown(controller.dispose);

      controller.start();
      await tester.pump();
      await tester.pump(const Duration(seconds: 15, milliseconds: 50));

      expect(controller.isPlaying, isFalse);
      expect(completedCalls, 1);
      expect(frames.last.progress, closeTo(1.0, 1e-6));
    });

    test('MAP-21 binary-searched _smoothedBearingAt matches exact bearing on long dense track', () {
      // 4000-point L-shaped track: 20 km North then 20 km East (~10 m spacing)
      final pts = <({double lat, double lon})>[];
      const baseLat = 45.0;
      const baseLon = 25.0;
      const dLat10m = 10.0 / 111320.0;
      const dLon10m = 10.0 / 78715.0;
      for (var i = 0; i <= 2000; i++) {
        pts.add((lat: baseLat + dLat10m * i, lon: baseLon));
      }
      final cornerLat = baseLat + dLat10m * 2000;
      for (var j = 1; j <= 2000; j++) {
        pts.add((lat: cornerLat, lon: baseLon + dLon10m * j));
      }

      final controller = TrailFlyoverController(
        vsync: _TestTickerProvider(),
        points: pts,
        onCameraFrame: (_) {},
      );
      addTearDown(controller.dispose);

      // Sample across the whole track including start, mid-North, corner, mid-East, end.
      final f0 = controller.frameAtProgress(0.0);
      expect(f0.bearingDeg % 360 <= 5.0 || f0.bearingDeg % 360 >= 355.0, isTrue);

      final f25 = controller.frameAtProgress(0.25);
      expect(f25.bearingDeg % 360 <= 5.0 || f25.bearingDeg % 360 >= 355.0, isTrue);

      // At 45.18°N, 1 deg lon is slightly shorter than at 45.0°N so the corner is
      // slightly past progress 0.50; check right at the exact corner distance.
      final f50 = controller.frameAtProgress(0.5);
      expect(f50.bearingDeg, inInclusiveRange(20.0, 55.0));

      final f75 = controller.frameAtProgress(0.75);
      expect(f75.bearingDeg, inInclusiveRange(85.0, 95.0));

      final f100 = controller.frameAtProgress(1.0);
      expect(f100.bearingDeg, inInclusiveRange(85.0, 95.0));
    });
  });
}
