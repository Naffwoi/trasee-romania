import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/group_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/navigation/nav_live_sync_controller.dart';
import 'package:hiiko/services/navigation/nav_lock_screen_presenter.dart';
import 'package:hiiko/services/power/radio_sync_scheduler.dart';

class _FakeNotificationsPlugin extends Fake
    implements FlutterLocalNotificationsPlugin {
  final List<({int id, String? title, String? body, String? payload})> shown =
      [];

  @override
  Future<void> show(
    int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails, {
    String? payload,
  }) async {
    shown.add((id: id, title: title, body: body, payload: payload));
  }
}

void main() {
  test('formats lock_nav_title/text, throttles 30s unless instruction changes, and finish posts once', () async {
    var now = DateTime.utc(2026, 11, 20, 14, 0, 0);
    final updates = <({String title, String text})>[];
    var resetCount = 0;
    final fakePlugin = _FakeNotificationsPlugin();
    final alerts = NavAlertNotificationService(
      plugin: fakePlugin,
      ensureInitializedOverride: () async => true,
    );
    final l10n = lookupAppLocalizations(const Locale('ro'));

    final presenter = NavLockScreenPresenter(
      alertService: alerts,
      l10n: l10n,
      clock: () => now,
      updateNotificationOverride: (title, text) async {
        updates.add((title: title, text: text));
      },
      resetOngoingNotificationOverride: () async {
        resetCount++;
      },
    );

    // First update emits immediately.
    presenter.update(
      const NavLockSnapshot(
        instruction: 'Ține stânga',
        distanceLabel: '300 m',
        remainingLabel: '3,2 km',
        etaLabel: '14:20',
        sunsetLabel: '17:05',
      ),
    );
    expect(updates, hasLength(1));
    expect(updates.first.title, 'Ține stânga · 300 m');
    expect(updates.first.text, '3,2 km rămași · ajungi 14:20 · apus 17:05');

    // Same instruction after 10s -> throttled.
    now = now.add(const Duration(seconds: 10));
    presenter.update(
      const NavLockSnapshot(
        instruction: 'Ține stânga',
        distanceLabel: '250 m',
        remainingLabel: '3,1 km',
        etaLabel: '14:20',
        sunsetLabel: '17:05',
      ),
    );
    expect(updates, hasLength(1));

    // Different instruction after 12s -> bypasses throttle immediately.
    now = now.add(const Duration(seconds: 2));
    presenter.update(
      const NavLockSnapshot(
        instruction: 'Continuă drept',
        distanceLabel: '500 m',
        remainingLabel: '2,9 km',
        etaLabel: '14:19',
        sunsetLabel: '17:05',
      ),
    );
    expect(updates, hasLength(2));
    expect(updates[1].title, 'Continuă drept · 500 m');

    // Same instruction after >= 30s with changed distance -> emits.
    now = now.add(const Duration(seconds: 30));
    presenter.update(
      const NavLockSnapshot(
        instruction: 'Continuă drept',
        distanceLabel: '400 m',
        remainingLabel: '2,8 km',
        etaLabel: '14:19',
        sunsetLabel: '17:05',
      ),
    );
    expect(updates, hasLength(3));

    // Off-trail bypasses throttle immediately with off-trail text.
    now = now.add(const Duration(seconds: 5));
    presenter.update(
      const NavLockSnapshot(
        instruction: 'Continuă drept',
        distanceLabel: '400 m',
        remainingLabel: '2,8 km',
        etaLabel: '14:19',
        sunsetLabel: '17:05',
        isOffTrail: true,
        offTrailMeters: 85,
      ),
    );
    expect(updates, hasLength(4));
    expect(updates[3].title, l10n.off_trail_title);
    expect(updates[3].text, l10n.off_trail_body(85));

    // Finish resets ongoing updates and posts one finish notification.
    await presenter.finish(
      const NavFinishSnapshot(
        distanceLabel: '12,4 km',
        durationLabel: '3h 40m',
      ),
    );
    await presenter.finish(
      const NavFinishSnapshot(
        distanceLabel: '12,4 km',
        durationLabel: '3h 40m',
      ),
    );

    // Subsequent update after finish is ignored.
    now = now.add(const Duration(minutes: 1));
    presenter.update(
      const NavLockSnapshot(instruction: 'After finish', distanceLabel: '10 m'),
    );
    expect(updates, hasLength(4));
    expect(resetCount, 1);
    expect(fakePlugin.shown, hasLength(1));
    expect(fakePlugin.shown.first.id, 45);
    expect(fakePlugin.shown.first.title, l10n.lock_finished_title);
    expect(
      fakePlugin.shown.first.body,
      l10n.lock_finished_body('12,4 km', '3h 40m'),
    );
  });

  group('H.2-6b: default locale resolves via resolveAppLocale', () {
    const snapshot = NavLockSnapshot(
      instruction: 'X',
      distanceLabel: '300 m',
      remainingLabel: '3,2 km',
      etaLabel: '14:20',
      sunsetLabel: '17:05',
    );

    ({String title, String text}) firstUpdate({
      Locale? locale,
      required Locale device,
    }) {
      final updates = <({String title, String text})>[];
      final presenter = NavLockScreenPresenter(
        locale: locale,
        deviceLocale: () => device,
        updateNotificationOverride: (title, text) async {
          updates.add((title: title, text: text));
        },
      );
      presenter.update(snapshot);
      return updates.single;
    }

    for (final supported in AppLocalizations.supportedLocales) {
      test('device ${supported.languageCode} without explicit locale', () {
        final l10n = lookupAppLocalizations(supported);
        final got = firstUpdate(device: supported);
        expect(got.title, l10n.lock_nav_title('X', '300 m'));
        expect(got.text, l10n.lock_nav_text('3,2 km', '14:20', '17:05'));
      });
    }

    test('unsupported device locale (ja) falls to English, never Romanian', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final got = firstUpdate(device: const Locale('ja'));
      expect(got.title, en.lock_nav_title('X', '300 m'));
      expect(got.text, en.lock_nav_text('3,2 km', '14:20', '17:05'));
    });

    test('explicit supported locale wins over the device locale', () {
      final de = lookupAppLocalizations(const Locale('de'));
      final got = firstUpdate(
        locale: const Locale('de'),
        device: const Locale('fr'),
      );
      expect(got.title, de.lock_nav_title('X', '300 m'));
    });

    test('explicit unsupported locale falls to the device locale', () {
      final fr = lookupAppLocalizations(const Locale('fr'));
      final got = firstUpdate(
        locale: const Locale('ja'),
        device: const Locale('fr'),
      );
      expect(got.title, fr.lock_nav_title('X', '300 m'));
    });
  });

  group('I3-3: Lock-screen progress bar & Free Hike guard', () {
    test(
      '10 km target trail at 4 km emits progress=40, maxProgress=100, indeterminate=false, and compact km + D+ + ETA subtitle',
      () {
        NavLockProgressPayload? captured;
        final presenter = NavLockScreenPresenter(
          locale: const Locale('ro'),
          updateProgressNotificationOverride: (payload) async {
            captured = payload;
          },
        );

        presenter.update(
          const NavLockSnapshot(
            instruction: 'Urmează poteca',
            distanceLabel: '250 m',
            completedDistanceM: 4000,
            totalTrailDistanceM: 10000,
            remainingAscentM: 320,
            etaLabel: '16:40',
          ),
        );

        expect(captured, isNotNull);
        expect(captured!.showProgress, isTrue);
        expect(captured!.progress, 40);
        expect(captured!.maxProgress, 100);
        expect(captured!.indeterminate, isFalse);
        expect(captured!.text, '4,0 / 10,0 km · +320 m · ETA 16:40');
        expect(captured!.iosSubtitle, '4,0 / 10,0 km · +320 m · ETA 16:40');

        final details = captured!.toNotificationDetails();
        expect(details.android!.showProgress, isTrue);
        expect(details.android!.progress, 40);
        expect(details.android!.maxProgress, 100);
        expect(details.android!.indeterminate, isFalse);
        expect(details.iOS!.subtitle, '4,0 / 10,0 km · +320 m · ETA 16:40');
      },
    );

    test(
      'Free Hike (no target trail) sets showProgress=false with no fake 0% progress bar',
      () {
        NavLockProgressPayload? captured;
        final presenter = NavLockScreenPresenter(
          locale: const Locale('ro'),
          defaultOngoingText: 'Înregistrare activă',
          updateProgressNotificationOverride: (payload) async {
            captured = payload;
          },
        );

        presenter.update(
          const NavLockSnapshot(
            instruction: 'Tură liberă',
          ),
        );

        expect(captured, isNotNull);
        expect(captured!.showProgress, isFalse);
        expect(captured!.indeterminate, isFalse);
        final details = captured!.toNotificationDetails();
        expect(details.android!.showProgress, isFalse);
      },
    );
  });

  group('I3-3: Live check-in +30 min ETA outbox & GroupSheet UI', () {
    test(
      'NavLiveSyncController updates ETA locally offline, caps at +240 min, and flushes on next online burst',
      () async {
        var online = false;
        final now = DateTime.utc(2026, 11, 24, 12, 0);
        final flushed = <({String code, DateTime etaAt, int extendMinutes})>[];
        final burstReasons = <String>[];

        final ctrl = NavLiveSyncController(
          trailId: 'bucegi-1',
          isRecording: false,
          liveService: () => null,
          isActive: () => true,
          isUiVisible: () => true,
          isOnline: () => online,
          isStationarySleep: () => false,
          currentGeoFix: () => null,
          userAltitudeM: () => null,
          alongTrackM: () => null,
          latestAccuracy: () => null,
          latestRawLat: () => null,
          latestRawLon: () => null,
          latestHeading: () => null,
          latestSpeed: () => null,
          selfGroupDisplayName: () => 'Grigore',
          isBleSupported: () => false,
          publishBleGroupPosition: (_) async {},
          trackMatcher: () => null,
          triggerImmediateBurst: ({required reason, forceHeartbeat = false}) async {
            burstReasons.add(reason);
          },
          nextSseReconnectDelay: (_) => const Duration(seconds: 5),
          flushSosOutboxAndRelay: () async {},
          onSummarySos: (_, _) {},
          onSosEvent: (_, _) {},
          onSosCommunityFix: (_, _, _) {},
          sendWatchEtaExtend: ({
            required code,
            required etaAt,
            required extendMinutes,
          }) async {
            flushed.add((
              code: code,
              etaAt: etaAt,
              extendMinutes: extendMinutes,
            ));
          },
          clock: () => now,
        );
        addTearDown(ctrl.dispose);

        ctrl.groupSession.value = const GroupSessionModel(
          code: 'K7P42X9M',
          selfMemberId: 'm1',
          watchActive: true,
        );

        final baseline = DateTime.utc(2026, 11, 24, 15, 0);
        expect(ctrl.extendWatchEtaBy30m(baselineEta: baseline), isTrue);
        expect(ctrl.watchExtendedMinutes.value, 30);
        expect(ctrl.watchEtaAt.value, DateTime.utc(2026, 11, 24, 15, 30));
        expect(ctrl.pendingWatchExtendMinutes, 30);
        expect(burstReasons, ['extend_watch_eta']);

        // While offline, radio burst keeps pending extension queued in outbox.
        await ctrl.executeCoalescedRadioBurst(
          const RadioBurstContext(
            reason: 'extend_watch_eta',
            includeHeartbeat: false,
            isStationary: false,
            sosActive: false,
          ),
        );
        expect(flushed, isEmpty);
        expect(ctrl.pendingWatchExtendMinutes, 30);

        // Reconnect flushes the queued +30m extension.
        online = true;
        final res = await ctrl.executeCoalescedRadioBurst(
          const RadioBurstContext(
            reason: 'reconnect',
            includeHeartbeat: false,
            isStationary: false,
            sosActive: false,
          ),
        );
        expect(res, isTrue);
        expect(flushed, hasLength(1));
        expect(flushed.single.code, 'K7P42X9M');
        expect(flushed.single.extendMinutes, 30);
        expect(flushed.single.etaAt, DateTime.utc(2026, 11, 24, 15, 30));
        expect(ctrl.pendingWatchExtendMinutes, 0);

        // Remaining 7 extensions reach +240 min; 9th is rejected.
        for (var i = 0; i < 7; i++) {
          expect(ctrl.extendWatchEtaBy30m(), isTrue);
        }
        expect(ctrl.watchExtendedMinutes.value, 240);
        expect(ctrl.extendWatchEtaBy30m(), isFalse);
        expect(ctrl.watchExtendedMinutes.value, 240);

        // XDEAD-01: revoking watch link clears local watch ETA extension state.
        ctrl.groupSession.value = ctrl.groupSession.value!.copyWith(
          watchActive: false,
        );
        expect(ctrl.watchEtaAt.value, isNull);
        expect(ctrl.watchExtendedMinutes.value, 0);
        expect(ctrl.pendingWatchExtendMinutes, 0);

        // Re-enable watch, extend offline, then leave group (groupSession = null)
        // -> must clear state and never flush stale extension to a new group!
        online = false;
        ctrl.groupSession.value = const GroupSessionModel(
          code: 'K7P42X9M',
          selfMemberId: 'm1',
          watchActive: true,
        );
        expect(ctrl.extendWatchEtaBy30m(baselineEta: baseline), isTrue);
        expect(ctrl.watchExtendedMinutes.value, 30);
        expect(ctrl.pendingWatchExtendMinutes, 30);

        ctrl.groupSession.value = null;
        expect(ctrl.watchEtaAt.value, isNull);
        expect(ctrl.watchExtendedMinutes.value, 0);
        expect(ctrl.pendingWatchExtendMinutes, 0);

        // Switching directly to a different group code also resets watch ETA state.
        ctrl.groupSession.value = const GroupSessionModel(
          code: 'GROUP_A1',
          selfMemberId: 'm1',
          watchActive: true,
        );
        expect(ctrl.extendWatchEtaBy30m(baselineEta: baseline), isTrue);
        expect(ctrl.watchExtendedMinutes.value, 30);

        ctrl.groupSession.value = const GroupSessionModel(
          code: 'GROUP_B2',
          selfMemberId: 'm2',
          watchActive: true,
        );
        expect(ctrl.watchEtaAt.value, isNull);
        expect(ctrl.watchExtendedMinutes.value, 0);
        expect(ctrl.pendingWatchExtendMinutes, 0);
      },
    );

    testWidgets(
      'LiveGroupSheet +30 min ETA button works offline & online and shows liveCheckInExtendedToast',
      (tester) async {
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(
          const GroupSessionModel(
            code: 'K7P42X9M',
            selfMemberId: 'm1',
            watchActive: true,
            members: [
              GroupMemberModel(
                memberId: 'm1',
                displayName: 'Grigore',
                lat: 45.4,
                lon: 25.46,
                isSelf: true,
              ),
            ],
          ),
        );
        addTearDown(sessionNotifier.dispose);

        final extendedCodes = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: SingleChildScrollView(
                child: LiveGroupSheet(
                  sessionListenable: sessionNotifier,
                  isOnline: false,
                  onCreateGroup: (_) async => null,
                  onJoinGroup: (_, _) async => null,
                  onLeaveGroup: () async {},
                  onExtendWatchEta30m: (code) async {
                    extendedCodes.add(code);
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final btn = find.byKey(const ValueKey('group-watch-extend-30m-btn'));
        expect(btn, findsOneWidget);
        expect(find.text('+30 min ETA'), findsOneWidget);

        await tester.tap(btn);
        await tester.pump();

        expect(extendedCodes, ['K7P42X9M']);
        final roL10n = lookupAppLocalizations(const Locale('ro'));
        expect(find.text(roL10n.liveCheckInExtendedToast), findsOneWidget);
      },
    );
  });
}
