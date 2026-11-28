import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/navigation/nav_camera_follow_controller.dart';

void main() {
  group('NavCameraFollowController heading (A6)', () {
    testWidgets('publishes the real compass accuracy, not 0', (tester) async {
      final now = DateTime.utc(2026, 11, 21, 9, 39);
      final ctrl = NavCameraFollowController(
        vsync: const TestVSync(),
        onMoveCamera: (_, _, _) {},
        onAnimateCamera: (_, _, _, _) {},
        clock: () => now,
      );
      addTearDown(ctrl.dispose);

      ctrl.onHeading(90, deadbandDeg: 0.5, accuracyDeg: 12);
      ctrl.onFix(lat: 45.5, lon: 25.5, accuracy: 6);
      expect(ctrl.rawFixNotifier.value!.headingAccuracy, 12);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(ctrl.currentPosition.value!.headingAccuracy, 12);
    });

    testWidgets('GPS course takes over while walking and hands back', (
      tester,
    ) async {
      var now = DateTime.utc(2026, 11, 21, 9, 39);
      final ctrl = NavCameraFollowController(
        vsync: const TestVSync(),
        onMoveCamera: (_, _, _) {},
        onAnimateCamera: (_, _, _, _) {},
        clock: () => now,
      );
      addTearDown(ctrl.dispose);

      ctrl.onHeading(10, deadbandDeg: 0.1, accuracyDeg: 10);
      expect(ctrl.smoothedHeading, closeTo(10, 1e-9));

      final t0 = now;
      for (var s = 0; s < 5; s++) {
        now = t0.add(Duration(seconds: s));
        ctrl.onFix(
          lat: 45.5 + s * 1e-5,
          lon: 25.5,
          accuracy: 8,
          gpsHeading: 90,
          gpsSpeed: 1.2,
          deadbandDeg: 0.1,
          fixTime: now,
          stepsPerSecond: 1.8,
        );
      }
      expect(ctrl.smoothedHeading, closeTo(10, 1e-9), reason: 'not yet 5 s');

      for (var s = 5; s < 10; s++) {
        now = t0.add(Duration(seconds: s));
        ctrl.onFix(
          lat: 45.5 + s * 1e-5,
          lon: 25.5,
          accuracy: 8,
          gpsHeading: 90,
          gpsSpeed: 1.2,
          deadbandDeg: 0.1,
          fixTime: now,
          stepsPerSecond: 1.8,
        );
      }
      // 5 course updates with alpha 0.35 from 10°: 90 − 80 × 0.65^5 ≈ 80.7°.
      expect(ctrl.smoothedHeading!, greaterThan(75));
      expect(ctrl.rawFixNotifier.value!.headingAccuracy, 20);

      // Compass is ignored while the course is active.
      final before = ctrl.smoothedHeading!;
      ctrl.onHeading(10, deadbandDeg: 0.1, accuracyDeg: 10);
      expect(ctrl.smoothedHeading, before);

      // Standing still: steps stop -> compass again.
      now = t0.add(const Duration(seconds: 10));
      ctrl.onFix(
        lat: 45.5001,
        lon: 25.5,
        accuracy: 8,
        gpsHeading: 90,
        gpsSpeed: 0.1,
        deadbandDeg: 0.1,
        fixTime: now,
        stepsPerSecond: 0,
      );
      ctrl.onHeading(10, deadbandDeg: 0.1, accuracyDeg: 10);
      expect(ctrl.smoothedHeading!, lessThan(before));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
    });
  });
}
