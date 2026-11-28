import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/util/navigation/fix_plausibility_gate.dart';
import 'package:hiiko/util/navigation/gps_health_watchdog.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';

class _RecordedNotif {
  const _RecordedNotif(this.id, this.title, this.body);
  final int id;
  final String? title;
  final String? body;
}

class _FakeNotifPlugin extends Fake implements FlutterLocalNotificationsPlugin {
  final List<_RecordedNotif> shown = [];

  @override
  Future<void> show(
    int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails, {
    String? payload,
  }) async {
    shown.add(_RecordedNotif(id, title, body));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MountainMotionChannel battery health bridge', () {
    test('parses getBatteryHealthStatus and invokes requestIgnoreBatteryOptimizations', () async {
      const channel = MethodChannel('mountain_motion_battery_health_test');
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            if (call.method == 'getBatteryHealthStatus') {
              return <String, Object?>{
                'batteryLevel': 42,
                'isCharging': false,
                'isPowerSaveMode': true,
                'isIgnoringBatteryOptimizations': false,
              };
            }
            if (call.method == 'requestIgnoreBatteryOptimizations') {
              return true;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final bridge = MountainMotionChannel(
        methodChannel: channel,
        eventStreamOverride: const Stream<Object?>.empty(),
        isSupportedPlatformOverride: true,
      );
      addTearDown(bridge.dispose);

      final status = await bridge.getBatteryHealthStatus();
      expect(status.batteryLevel, 42);
      expect(status.isCharging, isFalse);
      expect(status.isPowerSaveMode, isTrue);
      expect(status.isIgnoringBatteryOptimizations, isFalse);
      expect(status.isBatterySaverBlocking, isTrue);

      final opened = await bridge.requestIgnoreBatteryOptimizations();
      expect(opened, isTrue);
      expect(calls, [
        'getBatteryHealthStatus',
        'requestIgnoreBatteryOptimizations',
      ]);
    });
  });

  group('NavAlertNotificationService ID 47', () {
    test('showBatterySaverWarning uses notification ID 47', () async {
      final plugin = _FakeNotifPlugin();
      final service = NavAlertNotificationService(
        plugin: plugin,
        ensureInitializedOverride: () async => true,
      );

      expect(NavAlertNotificationService.gpsBatteryWarningNotificationId, 47);
      await service.showBatterySaverWarning(
        title: 'Battery saver active',
        body: 'Allow unrestricted battery use',
      );
      expect(plugin.shown, hasLength(1));
      expect(plugin.shown.single.id, 47);
    });
  });

  group('GpsHealthWatchdog', () {
    NavFix makeFix({
      required DateTime time,
      double lat = 45.4500,
      double lon = 25.4500,
      double accuracyM = 8.0,
    }) => NavFix(lat: lat, lon: lon, accuracyM: accuracyM, time: time);

    test('noLocation in active movement emits noLocation after 30s (2 ticks) and requests restart', () {
      var now = DateTime.utc(2026, 11, 24, 10, 0, 0);
      var restartCount = 0;
      GpsHealthSnapshot? snapshotAtRestartCallback;
      late final GpsHealthWatchdog watchdog;
      watchdog = GpsHealthWatchdog(
        clock: () => now,
        onRestartLocationRequested: () {
          restartCount++;
          snapshotAtRestartCallback = watchdog.snapshot;
        },
      );
      addTearDown(watchdog.dispose);

      watchdog.onPowerStateChanged(
        MountainPowerState.movingActive,
        MountainGpsTier.foreground3m,
      );
      watchdog.onRawFix(makeFix(time: now));

      // Tick 1 at +15s: still within 30s threshold.
      now = now.add(const Duration(seconds: 15));
      var snap = watchdog.evaluateTick();
      expect(snap.issue, GpsHealthIssueKind.healthy);
      expect(restartCount, 0);

      // Tick 2 at +31s (> 30s): emits noLocation and triggers restart #1.
      now = now.add(const Duration(seconds: 16));
      snap = watchdog.evaluateTick();
      expect(snap.issue, GpsHealthIssueKind.noLocation);
      expect(snap.autoRecoveryAttempts, 1);
      expect(restartCount, 1);
      expect(snapshotAtRestartCallback, isNotNull);
      expect(snapshotAtRestartCallback!.issue, GpsHealthIssueKind.noLocation);
      expect(snapshotAtRestartCallback!.autoRecoveryAttempts, 1);

      // While in stationaryCabanaSleep, noLocation must NOT fire.
      watchdog.reset();
      now = DateTime.utc(2026, 11, 24, 11, 0, 0);
      restartCount = 0;
      watchdog.onPowerStateChanged(
        MountainPowerState.stationaryCabanaSleep,
        MountainGpsTier.stationarySleep,
      );
      watchdog.onRawFix(makeFix(time: now));
      now = now.add(const Duration(seconds: 60));
      snap = watchdog.evaluateTick();
      expect(snap.issue, GpsHealthIssueKind.healthy);
      expect(restartCount, 0);
    });

    test('oldLocation (> 90s stale timestamp) in active mode emits oldLocation and restarts', () {
      var now = DateTime.utc(2026, 11, 24, 10, 0, 0);
      var restartCount = 0;
      final watchdog = GpsHealthWatchdog(
        clock: () => now,
        onRestartLocationRequested: () => restartCount++,
      );
      addTearDown(watchdog.dispose);

      watchdog.onPowerStateChanged(
        MountainPowerState.movingActive,
        MountainGpsTier.foreground3m,
      );
      // Fix timestamp is 95s older than wall clock.
      watchdog.onRawFix(
        makeFix(time: now.subtract(const Duration(seconds: 95))),
      );

      final snap = watchdog.evaluateTick();
      expect(snap.issue, GpsHealthIssueKind.oldLocation);
      expect(snap.autoRecoveryAttempts, 1);
      expect(restartCount, 1);
    });

    test('accuracyExcursion triggers on >= 10 consecutive poorAccuracy drops or 3 fixes > 150m without restarting', () {
      var now = DateTime.utc(2026, 11, 24, 10, 0, 0);
      var restartCount = 0;
      final watchdog = GpsHealthWatchdog(
        clock: () => now,
        onRestartLocationRequested: () => restartCount++,
      );
      addTearDown(watchdog.dispose);

      for (var i = 0; i < 9; i++) {
        now = now.add(const Duration(seconds: 2));
        watchdog.onRejectedFix(FixRejectReason.poorAccuracy, 75.0, 0);
      }
      expect(watchdog.evaluateTick().issue, GpsHealthIssueKind.healthy);

      // 10th consecutive poorAccuracy rejection -> accuracyExcursion.
      now = now.add(const Duration(seconds: 2));
      watchdog.onRejectedFix(FixRejectReason.poorAccuracy, 82.0, 0);
      var snap = watchdog.evaluateTick();
      expect(snap.issue, GpsHealthIssueKind.accuracyExcursion);
      expect(snap.consecutiveDrops, 10);
      expect(snap.lastAccuracyM, 82.0);
      expect(restartCount, 0);

      // Accepted fix clears consecutive drops / excursion.
      now = now.add(const Duration(seconds: 2));
      watchdog.onAcceptedFix(makeFix(time: now, accuracyM: 7.0));
      snap = watchdog.evaluateTick();
      expect(snap.issue, GpsHealthIssueKind.healthy);
      expect(snap.consecutiveDrops, 0);

      // 3 consecutive fixes with accuracyM > 150m -> accuracyExcursion.
      for (var i = 0; i < 3; i++) {
        now = now.add(const Duration(seconds: 2));
        watchdog.onRawFix(makeFix(time: now, accuracyM: 180.0));
      }
      snap = watchdog.evaluateTick();
      expect(snap.issue, GpsHealthIssueKind.accuracyExcursion);
      expect(restartCount, 0);
    });

    test('duplicateLocation requires >= 30 identical fixes AND >= 15 pedometer steps', () {
      var now = DateTime.utc(2026, 11, 24, 10, 0, 0);
      var restartCount = 0;
      final watchdog = GpsHealthWatchdog(
        clock: () => now,
        onRestartLocationRequested: () => restartCount++,
      );
      addTearDown(watchdog.dispose);

      // At cabana (0 steps): 35 identical fixes must NOT trigger duplicateLocation.
      watchdog.onStepsTotal(100);
      for (var i = 0; i < 35; i++) {
        now = now.add(const Duration(seconds: 1));
        watchdog.onRawFix(makeFix(time: now, lat: 45.45, lon: 25.45));
      }
      var snap = watchdog.evaluateTick();
      expect(snap.issue, GpsHealthIssueKind.healthy);
      expect(restartCount, 0);

      // Now hiker walks 18 steps while GPS stays frozen on the same coordinates.
      watchdog.onStepsTotal(118);
      snap = watchdog.evaluateTick();
      expect(snap.issue, GpsHealthIssueKind.duplicateLocation);
      expect(snap.consecutiveDuplicates, 35);
      expect(snap.autoRecoveryAttempts, 1);
      expect(restartCount, 1);
    });

    test('max 3 auto-restarts with 10s, 30s, 60s cooldowns then exhaustedAutoRecovery = true', () {
      var now = DateTime.utc(2026, 11, 24, 10, 0, 0);
      var restartCount = 0;
      final watchdog = GpsHealthWatchdog(
        clock: () => now,
        onRestartLocationRequested: () => restartCount++,
      );
      addTearDown(watchdog.dispose);

      watchdog.onPowerStateChanged(
        MountainPowerState.movingActive,
        MountainGpsTier.foreground3m,
      );
      watchdog.onRawFix(makeFix(time: now));

      // Attempt 1 after >30s noLocation.
      now = now.add(const Duration(seconds: 31));
      var snap = watchdog.evaluateTick();
      expect(snap.autoRecoveryAttempts, 1);
      expect(snap.exhaustedAutoRecovery, isFalse);
      expect(restartCount, 1);

      // Within 10s cooldown -> must NOT restart.
      now = now.add(const Duration(seconds: 8));
      snap = watchdog.evaluateTick();
      expect(snap.autoRecoveryAttempts, 1);
      expect(restartCount, 1);

      // Past 10s cooldown -> Attempt 2.
      now = now.add(const Duration(seconds: 3));
      snap = watchdog.evaluateTick();
      expect(snap.autoRecoveryAttempts, 2);
      expect(snap.exhaustedAutoRecovery, isFalse);
      expect(restartCount, 2);

      // Within 30s cooldown -> must NOT restart.
      now = now.add(const Duration(seconds: 25));
      snap = watchdog.evaluateTick();
      expect(snap.autoRecoveryAttempts, 2);
      expect(restartCount, 2);

      // Past 30s cooldown -> Attempt 3.
      now = now.add(const Duration(seconds: 6));
      snap = watchdog.evaluateTick();
      expect(snap.autoRecoveryAttempts, 3);
      expect(snap.exhaustedAutoRecovery, isFalse);
      expect(restartCount, 3);

      // Within 60s grace after attempt 3 -> still not exhausted yet, no restart.
      now = now.add(const Duration(seconds: 40));
      snap = watchdog.evaluateTick();
      expect(snap.autoRecoveryAttempts, 3);
      expect(restartCount, 3);

      // 4th failure past 60s -> exhaustedAutoRecovery = true, no 4th restart.
      now = now.add(const Duration(seconds: 25));
      snap = watchdog.evaluateTick();
      expect(snap.issue, GpsHealthIssueKind.noLocation);
      expect(snap.autoRecoveryAttempts, 3);
      expect(snap.exhaustedAutoRecovery, isTrue);
      expect(restartCount, 3);
    });

    test('batterySaverBlocking notifies at most once per session', () {
      final now = DateTime.utc(2026, 11, 24, 10, 0, 0);
      var notifyCount = 0;
      final watchdog = GpsHealthWatchdog(
        clock: () => now,
        onBatterySaverBlockingNotify: () => notifyCount++,
      );
      addTearDown(watchdog.dispose);

      watchdog.onBatteryStatus(
        const BatteryHealthStatus(
          batteryLevel: 35,
          isCharging: false,
          isPowerSaveMode: true,
          isIgnoringBatteryOptimizations: false,
        ),
      );
      var snap = watchdog.evaluateTick();
      expect(snap.issue, GpsHealthIssueKind.batterySaverBlocking);
      expect(snap.isPowerSaveMode, isTrue);
      expect(snap.isIgnoringBatteryOptimizations, isFalse);
      expect(notifyCount, 1);

      // Subsequent ticks do NOT re-fire the OS notification.
      snap = watchdog.evaluateTick();
      expect(notifyCount, 1);

      // Disabling battery saver returns snapshot to healthy.
      watchdog.onBatteryStatus(
        const BatteryHealthStatus(
          batteryLevel: 35,
          isCharging: false,
          isPowerSaveMode: true,
          isIgnoringBatteryOptimizations: true,
        ),
      );
      snap = watchdog.evaluateTick();
      expect(snap.issue, GpsHealthIssueKind.healthy);
      expect(snap.isIgnoringBatteryOptimizations, isTrue);
    });
  });
}
