import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/navigation/return_to_start_detector.dart';

const double _kMetersPerDegLat = 111320.0;

double _latAtNorthMeters(double startLat, double northMeters) =>
    startLat + northMeters / _kMetersPerDegLat;

void main() {
  group('ReturnToStartDetector', () {
    const startLat = 45.4000;
    const startLon = 25.5000;

    test(
      'does not trigger when standing 5 minutes at start before arming',
      () {
        final detector = ReturnToStartDetector(
          startLat: startLat,
          startLon: startLon,
        );
        final t0 = DateTime.utc(2026, 11, 24, 9, 0, 0);

        final nearLat = _latAtNorthMeters(startLat, 20.0);

        final s0 = detector.evaluate(
          userLat: nearLat,
          userLon: startLon,
          walkedDistanceM: 20.0,
          isStationary: true,
          timestamp: t0,
        );
        expect(s0.isArmed, isFalse);
        expect(s0.shouldRemind, isFalse);

        final s5min = detector.evaluate(
          userLat: nearLat,
          userLon: startLon,
          walkedDistanceM: 20.0,
          isStationary: true,
          timestamp: t0.add(const Duration(minutes: 5)),
        );
        expect(s5min.isArmed, isFalse);
        expect(s5min.shouldRemind, isFalse);
        expect(s5min.hasTriggered, isFalse);
      },
    );

    test(
      'requires BOTH walked >= 1500m AND excursion >= 300m from start to arm',
      () {
        final detector = ReturnToStartDetector(
          startLat: startLat,
          startLon: startLon,
        );
        final t0 = DateTime.utc(2026, 11, 24, 9, 0, 0);

        // Walked 2000m in tight circles only 100m from start -> NOT armed!
        final sCloseLoop = detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 100.0),
          userLon: startLon,
          walkedDistanceM: 2000.0,
          isStationary: false,
          timestamp: t0.add(const Duration(minutes: 20)),
        );
        expect(sCloseLoop.isArmed, isFalse);

        // Even stopping at start now must NOT trigger.
        final sAtStart = detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 15.0),
          userLon: startLon,
          walkedDistanceM: 2100.0,
          isStationary: true,
          timestamp: t0.add(const Duration(minutes: 25)),
        );
        expect(sAtStart.isArmed, isFalse);
        expect(sAtStart.shouldRemind, isFalse);

        // New detector: far excursion 400m, but walked < 1500m -> NOT armed!
        final detector2 = ReturnToStartDetector(
          startLat: startLat,
          startLon: startLon,
        );
        final sShortFar = detector2.evaluate(
          userLat: _latAtNorthMeters(startLat, 400.0),
          userLon: startLon,
          walkedDistanceM: 900.0,
          isStationary: false,
          timestamp: t0.add(const Duration(minutes: 10)),
        );
        expect(sShortFar.isArmed, isFalse);
      },
    );

    test(
      'arms after 2.2 km / 900m excursion and triggers ONCE after 180s stationary <= 60m from start',
      () {
        final detector = ReturnToStartDetector(
          startLat: startLat,
          startLon: startLon,
        );
        final t0 = DateTime.utc(2026, 11, 24, 9, 0, 0);

        // Out on the trail: 900m away, 1.1 km walked -> not yet armed (< 1500m)
        final sOut = detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 900.0),
          userLon: startLon,
          walkedDistanceM: 1100.0,
          isStationary: false,
          timestamp: t0.add(const Duration(minutes: 20)),
        );
        expect(sOut.isArmed, isFalse);

        // Continuing back: 1.7 km walked, 450m away -> armed!
        final sMid = detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 450.0),
          userLon: startLon,
          walkedDistanceM: 1700.0,
          isStationary: false,
          timestamp: t0.add(const Duration(minutes: 35)),
        );
        expect(sMid.isArmed, isTrue);
        expect(sMid.shouldRemind, isFalse);

        // Back at 35m from start, 2.2 km walked, now stationary at t = +45m
        final returnTime = t0.add(const Duration(minutes: 45));
        final backLat = _latAtNorthMeters(startLat, 35.0);
        final sBack0 = detector.evaluate(
          userLat: backLat,
          userLon: startLon,
          walkedDistanceM: 2200.0,
          isStationary: true,
          timestamp: returnTime,
        );
        expect(sBack0.isArmed, isTrue);
        expect(sBack0.withinReturnRadius, isTrue);
        expect(sBack0.shouldRemind, isFalse);

        // At 179s stationary: still false
        final s179 = detector.evaluate(
          userLat: backLat,
          userLon: startLon,
          walkedDistanceM: 2200.0,
          isStationary: true,
          timestamp: returnTime.add(const Duration(seconds: 179)),
        );
        expect(s179.shouldRemind, isFalse);

        // At 180s stationary: triggers ONCE!
        final s180 = detector.evaluate(
          userLat: backLat,
          userLon: startLon,
          walkedDistanceM: 2200.0,
          isStationary: true,
          timestamp: returnTime.add(const Duration(seconds: 180)),
        );
        expect(s180.shouldRemind, isTrue);
        expect(s180.hasTriggered, isTrue);

        // Subsequent stationary checks never trigger a second time
        final s240 = detector.evaluate(
          userLat: backLat,
          userLon: startLon,
          walkedDistanceM: 2200.0,
          isStationary: true,
          timestamp: returnTime.add(const Duration(seconds: 240)),
        );
        expect(s240.shouldRemind, isFalse);
        expect(s240.hasTriggered, isTrue);
      },
    );

    test(
      'resets stationary timer if user moves or steps outside return radius before 180s',
      () {
        final detector = ReturnToStartDetector(
          startLat: startLat,
          startLon: startLon,
        );
        final t0 = DateTime.utc(2026, 11, 24, 9, 0, 0);

        // Arm at 900m / 1800m walked
        detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 900.0),
          userLon: startLon,
          walkedDistanceM: 1800.0,
          isStationary: false,
          timestamp: t0,
        );

        // Stop at 40m for 120s
        final tStop1 = t0.add(const Duration(minutes: 10));
        detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 40.0),
          userLon: startLon,
          walkedDistanceM: 2400.0,
          isStationary: true,
          timestamp: tStop1,
        );
        detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 40.0),
          userLon: startLon,
          walkedDistanceM: 2400.0,
          isStationary: true,
          timestamp: tStop1.add(const Duration(seconds: 120)),
        );

        // Brief movement resets timer
        final tMove = tStop1.add(const Duration(seconds: 130));
        final sMove = detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 40.0),
          userLon: startLon,
          walkedDistanceM: 2405.0,
          isStationary: false,
          timestamp: tMove,
        );
        expect(sMove.stationaryElapsed, Duration.zero);

        // Stop again at tMove + 10s: 100s later is NOT enough
        final tStop2 = tMove.add(const Duration(seconds: 10));
        detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 30.0),
          userLon: startLon,
          walkedDistanceM: 2405.0,
          isStationary: true,
          timestamp: tStop2,
        );
        final sPartial = detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 30.0),
          userLon: startLon,
          walkedDistanceM: 2405.0,
          isStationary: true,
          timestamp: tStop2.add(const Duration(seconds: 100)),
        );
        expect(sPartial.shouldRemind, isFalse);

        // Full 180s from tStop2 triggers
        final sDone = detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 30.0),
          userLon: startLon,
          walkedDistanceM: 2405.0,
          isStationary: true,
          timestamp: tStop2.add(const Duration(seconds: 180)),
        );
        expect(sDone.shouldRemind, isTrue);
      },
    );

    test(
      'auto-anchors start position on first valid fix and supports reset()',
      () {
        final detector = ReturnToStartDetector();
        final t0 = DateTime.utc(2026, 11, 24, 9, 0, 0);

        final s0 = detector.evaluate(
          userLat: startLat,
          userLon: startLon,
          isStationary: false,
          timestamp: t0,
        );
        expect(s0.distanceFromStartM, closeTo(0.0, 0.1));

        // Walk out via cumulative GPS fixes without passing walkedDistanceM
        detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 800.0),
          userLon: startLon,
          isStationary: false,
          timestamp: t0.add(const Duration(minutes: 15)),
        );
        // Arrive back near start while moving, then stop at start.
        final sArrive = detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 20.0),
          userLon: startLon,
          isStationary: false,
          timestamp: t0.add(const Duration(minutes: 30)),
        );
        expect(sArrive.isArmed, isTrue); // 800 + 780 = 1580 >= 1500 & exc 800 >= 300

        final sStop = detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 20.0),
          userLon: startLon,
          isStationary: true,
          timestamp: t0.add(const Duration(minutes: 30, seconds: 5)),
        );
        expect(sStop.shouldRemind, isFalse);

        final sTrig = detector.evaluate(
          userLat: _latAtNorthMeters(startLat, 20.0),
          userLon: startLon,
          isStationary: true,
          timestamp: t0.add(const Duration(minutes: 33, seconds: 5)),
        );
        expect(sTrig.shouldRemind, isTrue);

        detector.reset();
        expect(detector.isArmed, isFalse);
        expect(detector.hasTriggered, isFalse);
      },
    );

    test('suppressForSession blocks reminder and invalid coords are ignored safely', () {
      final detector = ReturnToStartDetector(
        startLat: startLat,
        startLon: startLon,
      );
      final t0 = DateTime.utc(2026, 11, 24, 9, 0, 0);

      final sInvalid = detector.evaluate(
        userLat: double.nan,
        userLon: startLon,
        isStationary: false,
        timestamp: t0,
      );
      expect(sInvalid.shouldRemind, isFalse);

      detector.evaluate(
        userLat: _latAtNorthMeters(startLat, 500.0),
        userLon: startLon,
        walkedDistanceM: 1800.0,
        isStationary: false,
        timestamp: t0.add(const Duration(minutes: 10)),
      );
      detector.suppressForSession();

      detector.evaluate(
        userLat: _latAtNorthMeters(startLat, 10.0),
        userLon: startLon,
        walkedDistanceM: 2300.0,
        isStationary: true,
        timestamp: t0.add(const Duration(minutes: 20)),
      );
      final sAfter = detector.evaluate(
        userLat: _latAtNorthMeters(startLat, 10.0),
        userLon: startLon,
        walkedDistanceM: 2300.0,
        isStationary: true,
        timestamp: t0.add(const Duration(minutes: 24)),
      );
      expect(sAfter.shouldRemind, isFalse);
    });
  });
}
