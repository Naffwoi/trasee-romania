import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/nav_status_strip.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/routes/settings_notifications_screen.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/gps_pace_coaster.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/navigation/turn_screen_wake_controller.dart';

class _FakeTimer implements Timer {
  _FakeTimer(this.duration, this.callback, this.fireAt);

  final Duration duration;
  final void Function() callback;
  final DateTime fireAt;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => _active ? 0 : 1;

  @override
  void cancel() {
    _active = false;
  }

  void fire() {
    if (!_active) return;
    _active = false;
    callback();
  }
}

class _FakeTimerClock {
  _FakeTimerClock(this.now);

  DateTime now;
  final List<_FakeTimer> timers = <_FakeTimer>[];

  Timer createTimer(Duration duration, void Function() callback) {
    final timer = _FakeTimer(duration, callback, now.add(duration));
    timers.add(timer);
    return timer;
  }

  void advance(Duration delta) {
    now = now.add(delta);
    for (final timer in List<_FakeTimer>.from(timers)) {
      if (timer.isActive && !timer.fireAt.isAfter(now)) {
        timer.fire();
      }
    }
  }
}

class _RecordedNotification {
  const _RecordedNotification(this.id, this.title, this.body, this.details);

  final int id;
  final String? title;
  final String? body;
  final NotificationDetails? details;
}

class _FakeNotificationsPlugin extends Fake
    implements FlutterLocalNotificationsPlugin {
  final List<_RecordedNotification> shown = <_RecordedNotification>[];

  @override
  Future<void> show(
    int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails, {
    String? payload,
  }) async {
    shown.add(_RecordedNotification(id, title, body, notificationDetails));
  }

  @override
  Future<void> cancel(int id, {String? tag}) async {}
}

class _InMemoryPrefsStore extends SmartOutdoorPrefsStore {
  _InMemoryPrefsStore([this.stored = const SmartOutdoorPrefs()]);

  SmartOutdoorPrefs stored;

  @override
  Future<SmartOutdoorPrefs> load() async => stored;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    stored = prefs;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    final next = transform(stored);
    await save(next);
    return next;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MountainMotionChannel screen wake methods', () {
    test('setScreenKeepOn and pulseWakeScreenForTurn invoke native channel and clamp durationMs', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel(
        'ro.hiiko.app/mountain_motion_wake_channel_test',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return true;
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

      expect(await bridge.setScreenKeepOn(keepOn: true), isTrue);
      expect(await bridge.pulseWakeScreenForTurn(), isTrue);
      expect(await bridge.pulseWakeScreenForTurn(durationMs: 500), isTrue);
      expect(await bridge.pulseWakeScreenForTurn(durationMs: 99000), isTrue);
      expect(await bridge.setScreenKeepOn(keepOn: false), isTrue);

      expect(calls.map((c) => c.method), [
        'setScreenKeepOn',
        'pulseWakeScreenForTurn',
        'pulseWakeScreenForTurn',
        'pulseWakeScreenForTurn',
        'setScreenKeepOn',
      ]);
      expect(calls[0].arguments, {'keepOn': true});
      expect(calls[1].arguments, {'durationMs': 15000});
      expect(calls[2].arguments, {'durationMs': 3000});
      expect(calls[3].arguments, {'durationMs': 18000});
      expect(calls[4].arguments, {'keepOn': false});
    });

    test('screen wake methods return false on unsupported platforms', () async {
      final bridge = MountainMotionChannel(isSupportedPlatformOverride: false);
      addTearDown(bridge.dispose);

      expect(await bridge.setScreenKeepOn(keepOn: true), isFalse);
      expect(await bridge.pulseWakeScreenForTurn(), isFalse);
    });
  });

  group('TurnScreenWakeController', () {
    late List<MethodCall> methodCalls;
    late bool pulseResult;
    late MethodChannel channel;
    late MountainMotionChannel motionChannel;
    late _FakeNotificationsPlugin notificationsPlugin;
    late NavAlertNotificationService notificationService;
    late _FakeTimerClock fakeClock;

    setUp(() {
      methodCalls = <MethodCall>[];
      pulseResult = true;
      channel = const MethodChannel(
        'ro.hiiko.app/turn_screen_wake_controller_test',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            methodCalls.add(call);
            if (call.method == 'pulseWakeScreenForTurn') {
              return pulseResult;
            }
            return true;
          });
      motionChannel = MountainMotionChannel(
        methodChannel: channel,
        eventStreamOverride: const Stream<Object?>.empty(),
        isSupportedPlatformOverride: true,
      );
      notificationsPlugin = _FakeNotificationsPlugin();
      notificationService = NavAlertNotificationService(
        plugin: notificationsPlugin,
        ensureInitializedOverride: () async => true,
      );
      fakeClock = _FakeTimerClock(DateTime.utc(2026, 11, 24, 12, 0, 0));
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      await motionChannel.dispose();
    });

    TurnScreenWakeController createController(ScreenTimeoutMode mode) {
      return TurnScreenWakeController(
        initialMode: mode,
        motionChannel: motionChannel,
        notificationService: notificationService,
        clock: () => fakeClock.now,
        timerFactory: fakeClock.createTimer,
      );
    }

    test('keepOn mode calls setScreenKeepOn(true) once, avoids redundant pulses, and resets on stop/dispose', () async {
      final controller = createController(ScreenTimeoutMode.keepOn);
      await controller.start();

      expect(methodCalls, hasLength(1));
      expect(methodCalls.single.method, 'setScreenKeepOn');
      expect(methodCalls.single.arguments, {'keepOn': true});

      // Redundant start/evaluate calls do not re-invoke native methods.
      await controller.start();
      await controller.evaluate(maneuverIndex: 1, distToNextManeuverM: 80.0);
      await controller.evaluate(
        maneuverIndex: 1,
        distToNextManeuverM: 20.0,
        isOffTrail: true,
      );
      expect(methodCalls, hasLength(1));

      await controller.stop();
      expect(methodCalls, hasLength(2));
      expect(methodCalls.last.method, 'setScreenKeepOn');
      expect(methodCalls.last.arguments, {'keepOn': false});

      // Dispose after stop does not call setScreenKeepOn(false) twice.
      await controller.dispose();
      expect(methodCalls, hasLength(2));
    });

    test('keepOn mode clears keep-on flag on dispose without prior stop', () async {
      final controller = createController(ScreenTimeoutMode.keepOn);
      await controller.start();
      await controller.dispose();

      expect(methodCalls.map((c) => c.method).toList(), [
        'setScreenKeepOn',
        'setScreenKeepOn',
      ]);
      expect(methodCalls.map((c) => c.arguments).toList(), [
        {'keepOn': true},
        {'keepOn': false},
      ]);
    });

    test('systemDefault mode never touches screen flags or wakes for turns', () async {
      final controller = createController(ScreenTimeoutMode.systemDefault);
      await controller.start();
      await controller.evaluate(maneuverIndex: 0, distToNextManeuverM: 250.0);
      await controller.evaluate(maneuverIndex: 1, distToNextManeuverM: 50.0);
      await controller.evaluate(
        maneuverIndex: 1,
        distToNextManeuverM: 50.0,
        isOffTrail: true,
        isWrongDirection: true,
      );
      await controller.stop();
      await controller.dispose();

      expect(methodCalls, isEmpty);
      expect(notificationsPlugin.shown, isEmpty);
    });

    test('wakeForTurns wakes at <= 120m once per maneuver and releases +30m past with 15s cooldown', () async {
      final controller = createController(ScreenTimeoutMode.wakeForTurns);
      addTearDown(controller.dispose);
      await controller.start();

      // 180 m -> too far, stays off.
      final farAction = await controller.evaluate(
        maneuverIndex: 1,
        distToNextManeuverM: 180.0,
        alongTrackM: 820.0,
      );
      expect(farAction, TurnWakeAction.none);
      expect(controller.isWakeActive, isFalse);
      expect(methodCalls, isEmpty);

      // 115 m -> wakes once with durationMs: 15000.
      final wakeAction = await controller.evaluate(
        maneuverIndex: 1,
        distToNextManeuverM: 115.0,
        alongTrackM: 885.0,
      );
      expect(wakeAction, TurnWakeAction.wokeNative);
      expect(controller.isWakeActive, isTrue);
      expect(methodCalls, hasLength(1));
      expect(methodCalls.single.method, 'pulseWakeScreenForTurn');
      expect(methodCalls.single.arguments, {'durationMs': 15000});

      // Subsequent ticks for same maneuver do not re-pulse.
      fakeClock.advance(const Duration(seconds: 4));
      final holdAction = await controller.evaluate(
        maneuverIndex: 1,
        distToNextManeuverM: 60.0,
        alongTrackM: 940.0,
      );
      expect(holdAction, TurnWakeAction.none);
      expect(methodCalls, hasLength(1));

      // Even if maneuverIndex advances right at the turn (before +30m past), wake stays held.
      fakeClock.advance(const Duration(seconds: 4));
      final justPastTurn = await controller.evaluate(
        maneuverIndex: 2,
        distToNextManeuverM: 400.0,
        alongTrackM: 1010.0,
      );
      expect(justPastTurn, TurnWakeAction.none);
      expect(controller.isWakeActive, isTrue);

      // +30 m past maneuver #1 (at 1031 m) releases wake.
      fakeClock.advance(const Duration(seconds: 2));
      final releaseAction = await controller.evaluate(
        maneuverIndex: 2,
        distToNextManeuverM: 100.0,
        alongTrackM: 1031.0,
      );
      expect(releaseAction, TurnWakeAction.released);
      expect(controller.isWakeActive, isFalse);
      expect(methodCalls.last.method, 'setScreenKeepOn');
      expect(methodCalls.last.arguments, {'keepOn': false});

      // 10 s after release (< 15 s cooldown) -> blocked by cooldown.
      fakeClock.advance(const Duration(seconds: 10));
      final cooldownBlocked = await controller.evaluate(
        maneuverIndex: 2,
        distToNextManeuverM: 85.0,
        alongTrackM: 1046.0,
      );
      expect(cooldownBlocked, TurnWakeAction.skippedCooldown);
      expect(
        methodCalls.where((c) => c.method == 'pulseWakeScreenForTurn'),
        hasLength(1),
      );

      // 15 s after release -> cooldown elapsed, wakes for maneuver #2.
      fakeClock.advance(const Duration(seconds: 5));
      final nextWake = await controller.evaluate(
        maneuverIndex: 2,
        distToNextManeuverM: 70.0,
        alongTrackM: 1061.0,
      );
      expect(nextWake, TurnWakeAction.wokeNative);
      expect(
        methodCalls.where((c) => c.method == 'pulseWakeScreenForTurn'),
        hasLength(2),
      );
    });

    test('wakeForTurns releases on -31m distance when alongTrackM is omitted', () async {
      final controller = createController(ScreenTimeoutMode.wakeForTurns);
      addTearDown(controller.dispose);
      await controller.start();

      expect(
        await controller.evaluate(maneuverIndex: 1, distToNextManeuverM: 115.0),
        TurnWakeAction.wokeNative,
      );
      expect(controller.isWakeActive, isTrue);

      fakeClock.advance(const Duration(seconds: 5));
      expect(
        await controller.evaluate(maneuverIndex: 1, distToNextManeuverM: -20.0),
        TurnWakeAction.none,
      );
      expect(controller.isWakeActive, isTrue);

      fakeClock.advance(const Duration(seconds: 2));
      expect(
        await controller.evaluate(maneuverIndex: 1, distToNextManeuverM: -31.0),
        TurnWakeAction.released,
      );
      expect(controller.isWakeActive, isFalse);
    });

    test('wakeForTurns releases after 18s max timeout and respects 15s cooldown', () async {
      final controller = createController(ScreenTimeoutMode.wakeForTurns);
      addTearDown(controller.dispose);
      await controller.start();

      expect(
        await controller.evaluate(maneuverIndex: 1, distToNextManeuverM: 110.0),
        TurnWakeAction.wokeNative,
      );
      expect(controller.isWakeActive, isTrue);

      // At 17s, wake is still active.
      fakeClock.advance(const Duration(seconds: 17));
      expect(controller.isWakeActive, isTrue);

      // At 18s, max timeout releases the wake.
      fakeClock.advance(const Duration(seconds: 1));
      await Future<void>.delayed(Duration.zero);
      expect(controller.isWakeActive, isFalse);
      expect(methodCalls.last.method, 'setScreenKeepOn');
      expect(methodCalls.last.arguments, {'keepOn': false});

      // Immediately after 18s timeout, maneuver #2 is blocked by 15s cooldown.
      fakeClock.advance(const Duration(seconds: 14));
      expect(
        await controller.evaluate(maneuverIndex: 2, distToNextManeuverM: 90.0),
        TurnWakeAction.skippedCooldown,
      );

      // At 15s post-release, maneuver #2 wakes.
      fakeClock.advance(const Duration(seconds: 1));
      expect(
        await controller.evaluate(maneuverIndex: 2, distToNextManeuverM: 90.0),
        TurnWakeAction.wokeNative,
      );
    });

    test('offTrail and wrongDirection bypass cooldown and fall back to showTurnWakeCue when native returns false', () async {
      final controller = createController(ScreenTimeoutMode.wakeForTurns);
      addTearDown(controller.dispose);
      await controller.start();

      // Wake maneuver 1, then release at +30m to enter cooldown.
      await controller.evaluate(maneuverIndex: 1, distToNextManeuverM: 100.0);
      fakeClock.advance(const Duration(seconds: 3));
      await controller.evaluate(maneuverIndex: 1, distToNextManeuverM: -35.0);
      expect(controller.isWakeActive, isFalse);

      // 2 s later (still inside 15 s cooldown): offTrail bypasses cooldown!
      fakeClock.advance(const Duration(seconds: 2));
      final offTrailAction = await controller.evaluate(
        maneuverIndex: 2,
        distToNextManeuverM: 400.0,
        isOffTrail: true,
        cueTitle: 'Ai ieșit de pe traseu',
        cueBody: 'Traseul este la 45 m',
      );
      expect(offTrailAction, TurnWakeAction.wokeNative);
      expect(controller.isWakeActive, isTrue);
      expect(
        methodCalls.where((c) => c.method == 'pulseWakeScreenForTurn'),
        hasLength(2),
      );

      // Staying off-trail on the next tick does not spam pulses.
      fakeClock.advance(const Duration(seconds: 2));
      expect(
        await controller.evaluate(
          maneuverIndex: 2,
          distToNextManeuverM: 400.0,
          isOffTrail: true,
        ),
        TurnWakeAction.none,
      );
      expect(
        methodCalls.where((c) => c.method == 'pulseWakeScreenForTurn'),
        hasLength(2),
      );

      // Release via timeout to enter cooldown, then simulate iOS background (native returns false).
      fakeClock.advance(const Duration(seconds: 18));
      await Future<void>.delayed(Duration.zero);
      expect(controller.isWakeActive, isFalse);

      pulseResult = false;
      fakeClock.advance(const Duration(seconds: 2));
      final wrongDirAction = await controller.evaluate(
        maneuverIndex: 2,
        distToNextManeuverM: 420.0,
        isOffTrail: false,
        isWrongDirection: true,
        cueTitle: 'Sens invers',
        cueBody: 'Ai mers 65 m înapoi',
      );
      expect(wrongDirAction, TurnWakeAction.sentFallbackNotification);
      expect(notificationsPlugin.shown, hasLength(1));
      expect(
        notificationsPlugin.shown.single.id,
        NavAlertNotificationService.turnWakeNotificationId,
      );
      expect(notificationsPlugin.shown.single.title, 'Sens invers');
      expect(notificationsPlugin.shown.single.body, 'Ai mers 65 m înapoi');
    });

    test('setMode transitions cleanly between keepOn, wakeForTurns, and systemDefault', () async {
      final controller = createController(ScreenTimeoutMode.systemDefault);
      addTearDown(controller.dispose);
      await controller.start();
      expect(methodCalls, isEmpty);

      await controller.setMode(ScreenTimeoutMode.keepOn);
      expect(methodCalls.last.method, 'setScreenKeepOn');
      expect(methodCalls.last.arguments, {'keepOn': true});

      await controller.setMode(ScreenTimeoutMode.wakeForTurns);
      expect(methodCalls.last.method, 'setScreenKeepOn');
      expect(methodCalls.last.arguments, {'keepOn': false});

      await controller.evaluate(maneuverIndex: 1, distToNextManeuverM: 100.0);
      expect(controller.isWakeActive, isTrue);

      await controller.setMode(ScreenTimeoutMode.systemDefault);
      expect(controller.isWakeActive, isFalse);
      expect(methodCalls.last.method, 'setScreenKeepOn');
      expect(methodCalls.last.arguments, {'keepOn': false});
    });
  });

  group('UI integration for ScreenTimeoutMode', () {
    testWidgets('SettingsNotificationsScreen persists 3-way navScreenTimeoutTitle selector', (
      tester,
    ) async {
      final store = _InMemoryPrefsStore(
        const SmartOutdoorPrefs(screenTimeoutMode: ScreenTimeoutMode.systemDefault),
      );
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWithValue(const Settings(id: '1')),
            smartOutdoorPrefsStoreProvider.overrideWithValue(store),
          ],
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('ro'),
            home: SettingsNotificationsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Comportament ecran în navigare'), findsOneWidget);
      expect(find.text('Mereu aprins'), findsOneWidget);
      expect(find.text('Setarea telefonului'), findsOneWidget);
      expect(find.text('Aprinde doar înainte de viraje'), findsOneWidget);

      // Existing SwitchListTile count (18) must stay intact.
      expect(find.byType(SwitchListTile), findsNWidgets(18));

      await tester.tap(find.byKey(const ValueKey('nav-screen-timeout-wakeForTurns')));
      await tester.pumpAndSettle();
      expect(store.stored.screenTimeoutMode, ScreenTimeoutMode.wakeForTurns);

      await tester.tap(find.byKey(const ValueKey('nav-screen-timeout-keepOn')));
      await tester.pumpAndSettle();
      expect(store.stored.screenTimeoutMode, ScreenTimeoutMode.keepOn);

      await tester.tap(
        find.byKey(const ValueKey('nav-screen-timeout-systemDefault')),
      );
      await tester.pumpAndSettle();
      expect(store.stored.screenTimeoutMode, ScreenTimeoutMode.systemDefault);
    });

    testWidgets('NavStatusStrip shows navScreenTimeoutWakeShort chip when configured and handles toggle', (
      tester,
    ) async {
      final power = ValueNotifier(MountainPowerState.movingActive);
      final farDist = ValueNotifier<double?>(null);
      final offTrail = ValueNotifier<OffTrailRerouteResult?>(null);
      final sig = ValueNotifier(GpsSignalState.good);
      final acc = ValueNotifier<double>(6.0);
      final loading = ValueNotifier<bool>(false);
      final timeoutMode = ValueNotifier<ScreenTimeoutMode>(
        ScreenTimeoutMode.systemDefault,
      );
      addTearDown(() {
        power.dispose();
        farDist.dispose();
        offTrail.dispose();
        sig.dispose();
        acc.dispose();
        loading.dispose();
        timeoutMode.dispose();
      });

      var toggleCount = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            expeditionBatteryModeProvider.overrideWith((_) => false),
          ],
          child: MaterialApp(
            locale: const Locale('ro'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: NavStatusStrip(
                powerStateListenable: power,
                farPreviewDistanceListenable: farDist,
                offTrailListenable: offTrail,
                gpsSignalStateListenable: sig,
                effectiveGpsAccuracyListenable: acc,
                accessRouteLoadingListenable: loading,
                showingAccessRoute: false,
                unit: 'metric',
                isRo: true,
                onToggleAccessRoute: () {},
                onSnoozeOffTrail: () {},
                screenTimeoutModeListenable: timeoutMode,
                onToggleScreenTimeoutMode: () {
                  toggleCount++;
                  timeoutMode.value =
                      timeoutMode.value == ScreenTimeoutMode.wakeForTurns
                      ? ScreenTimeoutMode.systemDefault
                      : ScreenTimeoutMode.wakeForTurns;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('nav-turn-wake-chip')), findsOneWidget);
      expect(find.text('Wake viraje'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('nav-turn-wake-chip')));
      await tester.pumpAndSettle();

      expect(toggleCount, 1);
      expect(timeoutMode.value, ScreenTimeoutMode.wakeForTurns);
      final chip = tester.widget<NavContextModeChip>(
        find.byKey(const ValueKey('nav-turn-wake-chip')),
      );
      expect(chip.selected, isTrue);
    });
  });
}
