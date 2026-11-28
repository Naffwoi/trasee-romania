import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/navigation/nav_camera_follow_controller.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';

void main() {
  group('NavCameraFollowController', () {
    testWidgets(
      'updates rawFixNotifier once per fix while animating currentPosition and camera',
      (tester) async {
        final cameraMoves = <({double lat, double lon, double bearing})>[];
        var now = DateTime.utc(2026, 11, 19, 10, 0, 0);

        final ctrl = NavCameraFollowController(
          vsync: const TestVSync(),
          onMoveCamera: (lat, lon, bearing) {
            cameraMoves.add((lat: lat, lon: lon, bearing: bearing));
          },
          onAnimateCamera: (_, _, _, _) {},
          clock: () => now,
        );
        addTearDown(ctrl.dispose);

        var rawNotifications = 0;
        var animatedNotifications = 0;
        ctrl.rawFixNotifier.addListener(() => rawNotifications++);
        ctrl.currentPosition.addListener(() => animatedNotifications++);

        ctrl.onFix(lat: 45.4457, lon: 25.4563, accuracy: 8.0);
        expect(rawNotifications, 1);
        expect(ctrl.rawFixNotifier.value?.latitude, 45.4457);

        // Advance time through the 200 ms position tween.
        for (var i = 0; i < 6; i++) {
          now = now.add(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 50));
        }

        // Raw fix fired only once (N11), while animated position finished at target.
        expect(rawNotifications, 1);
        expect(animatedNotifications, greaterThanOrEqualTo(1));
        expect(ctrl.currentPosition.value?.latitude, closeTo(45.4457, 1e-6));
        expect(ctrl.currentPosition.value?.longitude, closeTo(25.4563, 1e-6));
        expect(cameraMoves, isNotEmpty);

        // Second fix animates smoothly from first to second.
        ctrl.onFix(lat: 45.4467, lon: 25.4573, accuracy: 6.0);
        expect(rawNotifications, 2);
        for (var i = 0; i < 6; i++) {
          now = now.add(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(rawNotifications, 2);
        expect(ctrl.currentPosition.value?.latitude, closeTo(45.4467, 1e-6));
      },
    );

    testWidgets(
      'smooths heading across 359->1 wraparound using heading_math and honors deadband',
      (tester) async {
        final ctrl = NavCameraFollowController(
          vsync: const TestVSync(),
          onMoveCamera: (_, _, _) {},
          onAnimateCamera: (_, _, _, _) {},
        );
        addTearDown(ctrl.dispose);

        ctrl.onHeading(358.0, deadbandDeg: 0.5);
        expect(ctrl.smoothedHeading, closeTo(358.0, 1e-6));
        expect(ctrl.headingNotifier.value, closeTo(358.0, 1e-6));

        // Crosses north (358 -> 2 is +4 deg shortest arc; alpha 0.35 -> 359.4 deg).
        ctrl.onHeading(2.0, deadbandDeg: 0.5);
        expect(ctrl.smoothedHeading, closeTo(359.4, 0.05));
        expect(ctrl.headingNotifier.value, closeTo(359.4, 0.05));

        // Tiny jitter within deadband does not notify headingNotifier.
        var headingEvents = 0;
        ctrl.headingNotifier.addListener(() => headingEvents++);
        ctrl.onHeading(359.5, deadbandDeg: 1.0);
        expect(headingEvents, 0);
      },
    );

    testWidgets(
      'pan breaks follow, recenter restores follow + bearing, toggleHeadingUp animates bearing',
      (tester) async {
        final animatedCalls =
            <({double lat, double lon, double bearing, Duration duration})>[];
        var followChanges = 0;

        final ctrl = NavCameraFollowController(
          vsync: const TestVSync(),
          onMoveCamera: (_, _, _) {},
          onAnimateCamera: (lat, lon, bearing, duration) {
            animatedCalls.add((
              lat: lat,
              lon: lon,
              bearing: bearing,
              duration: duration,
            ));
          },
          onFollowStateChanged: () => followChanges++,
        );
        addTearDown(ctrl.dispose);

        ctrl.onFix(lat: 45.5, lon: 25.5, accuracy: 5.0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        ctrl.onHeading(90.0, deadbandDeg: 0.5);

        ctrl.onPanStart();
        expect(ctrl.followEnabled, isFalse);
        expect(followChanges, 1);

        // Toggle heading-up re-enables follow and animates toward 90 deg.
        ctrl.toggleHeadingUp();
        expect(ctrl.headingUp, isTrue);
        expect(ctrl.followEnabled, isTrue);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(ctrl.mapBearing, closeTo(90.0, 0.5));

        // Break follow again, then recenter preserves heading-up bearing.
        ctrl.onPanStart();
        expect(ctrl.followEnabled, isFalse);
        ctrl.onRecenter();
        expect(ctrl.followEnabled, isTrue);
        expect(animatedCalls, hasLength(1));
        expect(animatedCalls.single.bearing, closeTo(90.0, 0.5));

        // Toggle heading-up off animates back to north (0 deg).
        ctrl.toggleHeadingUp();
        expect(ctrl.headingUp, isFalse);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(ctrl.mapBearing, closeTo(0.0, 0.5));
      },
    );

    testWidgets('ignores non-finite fixes and never publishes a NaN frame', (
      tester,
    ) async {
      final moves = <double>[];
      final ctrl = NavCameraFollowController(
        vsync: const TestVSync(),
        onMoveCamera: (lat, lon, _) => moves
          ..add(lat)
          ..add(lon),
        onAnimateCamera: (_, _, _, _) {},
      );
      addTearDown(ctrl.dispose);

      ctrl.onFix(lat: 47.0, lon: 9.0, accuracy: 8);
      await tester.pump(const Duration(milliseconds: 250));
      ctrl.onFix(lat: double.nan, lon: 9.0, accuracy: 8);
      ctrl.onFix(lat: 47.0, lon: double.infinity, accuracy: 8);
      ctrl.animateMarkerTo(double.nan, 9.0, 8);
      ctrl.animateMarkerTo(47.0001, 9.0, double.nan); // bad accuracy only
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(ctrl.rawFixNotifier.value!.latitude, 47.0);
      expect(ctrl.currentPosition.value!.latitude, closeTo(47.0001, 1e-9));
      expect(ctrl.currentPosition.value!.accuracy, 8);
      expect(moves.every((v) => v.isFinite), isTrue);
    });

    testWidgets('stationary fixes hold the dot; a non-stationary fix moves it', (
      tester,
    ) async {
      final ctrl = NavCameraFollowController(
        vsync: const TestVSync(),
        onMoveCamera: (_, _, _) {},
        onAnimateCamera: (_, _, _, _) {},
      );
      addTearDown(ctrl.dispose);
      final f = LocalFrame(47.0, 9.0);
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      ctrl.onFix(lat: f.lat(0), lon: f.lon(0), accuracy: 8);
      await settle();
      ctrl.onFix(lat: f.lat(10), lon: f.lon(0), accuracy: 8, stationary: true);
      await settle();
      expect(ctrl.currentPosition.value!.latitude, closeTo(f.lat(0), 1e-9));
      expect(ctrl.rawFixNotifier.value!.latitude, closeTo(f.lat(0), 1e-9));

      ctrl.onFix(lat: f.lat(300), lon: f.lon(0), accuracy: 8, stationary: true);
      await settle();
      expect(ctrl.currentPosition.value!.latitude, closeTo(f.lat(0), 1e-9));

      ctrl.onFix(lat: f.lat(45), lon: f.lon(0), accuracy: 8);
      await settle();
      expect(ctrl.currentPosition.value!.latitude, closeTo(f.lat(45), 1e-9));
    });
  });
}
