import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:tracelet/tracelet.dart' as tl;
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/services/tracelet_position_source.dart';

void main() {
  group('providerOptionsForTier', () {
    test('values per tier; foreground and background are identical', () {
      (tl.DesiredAccuracy, double) o(MountainGpsTier t, TargetPlatform p) =>
          TraceletPositionSource.providerOptionsForTier(t, platform: p);
      for (final p in [TargetPlatform.android, TargetPlatform.iOS]) {
        expect(o(MountainGpsTier.sosMax2m, p), (tl.DesiredAccuracy.high, 2.0));
        expect(
          o(MountainGpsTier.foreground3m, p),
          (tl.DesiredAccuracy.high, 3.0),
        );
        expect(
          o(MountainGpsTier.background5m, p),
          o(MountainGpsTier.foreground3m, p),
        );
        expect(
          o(MountainGpsTier.expedition12m, p),
          (tl.DesiredAccuracy.high, 12.0),
        );
      }
      expect(
        o(MountainGpsTier.stationarySleep, TargetPlatform.iOS),
        (tl.DesiredAccuracy.veryLow, 25.0),
      );
      expect(
        o(MountainGpsTier.stationarySleep, TargetPlatform.android),
        (tl.DesiredAccuracy.low, 25.0),
      );
    });
  });

  group('buildConfigForTier', () {
    tl.Config build({bool cycling = false}) =>
        TraceletPositionSource.buildConfigForTier(
          tier: MountainGpsTier.foreground3m,
          notificationTitle: 'T',
          notificationText: 'N',
          platform: TargetPlatform.android,
          cycling: cycling,
        );

    test("tracelet's own stationary machine can never engage", () {
      final c = build();
      expect(c.motion.speedStationaryDelay, 86400);
      expect(c.motion.disableMotionActivityUpdates, isTrue);
    });

    test('native implied-speed gate: 6 m/s hiking, 15 m/s cycling', () {
      expect(build().geo.filter.maxImpliedSpeed, 6);
      expect(build(cycling: true).geo.filter.maxImpliedSpeed, 15);
      expect(build().geo.filter.policy, tl.LocationFilterPolicy.ignore);
    });

    test('A7 is the only smoother: tracelet Kalman off (AM-3)', () {
      expect(build().geo.filter.useKalmanFilter, isFalse);
      expect(build(cycling: true).geo.filter.useKalmanFilter, isFalse);
    });

    test('iOS never pauses location updates by itself (AM-2)', () {
      final c = build();
      expect(c.ios.pausesLocationUpdatesAutomatically, isFalse);
      expect(c.ios.activityType, tl.LocationActivityType.otherNavigation);
    });
  });

  group('parseFixTime', () {
    final now = DateTime.utc(2026, 11, 21, 10).toLocal();

    test('uses the fix time, as local time', () {
      final t = TraceletPositionSource.parseFixTime(
        '2026-11-21T09:59:30.000Z',
        now,
      );
      expect(t.isAtSameMomentAs(DateTime.utc(2026, 11, 21, 9, 59, 30)), isTrue);
      expect(t.isUtc, isFalse);
    });

    test('unparseable → now; more than 2 s in the future → now', () {
      expect(TraceletPositionSource.parseFixTime('not a date', now), now);
      expect(TraceletPositionSource.parseFixTime('', now), now);
      expect(
        TraceletPositionSource.parseFixTime('2026-11-21T10:00:05.000Z', now),
        now,
      );
      expect(
        TraceletPositionSource.parseFixTime(
          '2026-11-21T10:00:01.000Z',
          now,
        ).isAtSameMomentAs(DateTime.utc(2026, 11, 21, 10, 0, 1)),
        isTrue,
      );
    });
  });
}
