import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/navigation/nav_lock_screen_presenter.dart';

class _RecordedCall {
  _RecordedCall.show(this.id, this.title, this.body, this.details, this.payload)
    : isCancel = false;
  _RecordedCall.cancel(this.id)
    : isCancel = true,
      title = null,
      body = null,
      details = null,
      payload = null;

  final bool isCancel;
  final int id;
  final String? title;
  final String? body;
  final NotificationDetails? details;
  final String? payload;
}

class _FakeNotificationsPlugin extends Fake
    implements FlutterLocalNotificationsPlugin {
  final List<_RecordedCall> calls = [];

  @override
  Future<void> show(
    int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails, {
    String? payload,
  }) async {
    calls.add(_RecordedCall.show(id, title, body, notificationDetails, payload));
  }

  @override
  Future<void> cancel(int id, {String? tag}) async {
    calls.add(_RecordedCall.cancel(id));
  }
}

void main() {
  test('uses distinct notification IDs 43, 44, 45 and Android actions/payload', () async {
    final plugin = _FakeNotificationsPlugin();
    final service = NavAlertNotificationService(
      plugin: plugin,
      ensureInitializedOverride: () async => true,
    );

    expect(NavAlertNotificationService.offTrailNotificationId, 43);
    expect(NavAlertNotificationService.hazardNotificationId, 44);
    expect(NavAlertNotificationService.finishedNotificationId, 45);

    await service.showOffTrailCheckIn(
      title: 'E totul bine?',
      body: 'Traseul este la 520 m',
      okLabel: 'Da, sunt bine',
      helpLabel: 'Am nevoie de ajutor',
    );
    await service.showHazardAhead(
      title: 'Urs la 120 m în față',
      body: 'confirmat de 2 drumeți',
    );
    await service.clearHazard();
    await service.showFinished(
      title: 'Felicitări, ai terminat tura!',
      body: '10,4 km · 3h 10m',
      payload: '/tour/done?trail=abc',
    );

    expect(plugin.calls, hasLength(4));

    final checkIn = plugin.calls[0];
    expect(checkIn.isCancel, isFalse);
    expect(checkIn.id, 43);
    expect(
      checkIn.details?.android?.actions?.map((a) => a.title).toList(),
      ['Da, sunt bine', 'Am nevoie de ajutor'],
    );

    final hazard = plugin.calls[1];
    expect(hazard.isCancel, isFalse);
    expect(hazard.id, 44);

    final clearHazard = plugin.calls[2];
    expect(clearHazard.isCancel, isTrue);
    expect(clearHazard.id, 44);

    final finished = plugin.calls[3];
    expect(finished.isCancel, isFalse);
    expect(finished.id, 45);
    expect(finished.payload, '/tour/done?trail=abc');
  });

  test('group alerts use their own id 46 and survive clearOffTrail', () async {
    final plugin = _FakeNotificationsPlugin();
    final service = NavAlertNotificationService(
      plugin: plugin,
      ensureInitializedOverride: () async => true,
    );
    await service.showGroupAlert(title: 'Grup', body: 'Ana a ieșit de pe traseu');
    expect(plugin.calls.single.id, 46);
    expect(plugin.calls.single.id,
        isNot(NavAlertNotificationService.offTrailNotificationId));
  });

  test('off-trail notification action buttons are surfaced as events', () async {
    final events = <OffTrailNotificationAction>[];
    final sub = NavAlertNotificationService.offTrailActions.listen(events.add);
    NavAlertNotificationService.handleNotificationResponse(
      const NotificationResponse(
        notificationResponseType:
            NotificationResponseType.selectedNotificationAction,
        actionId: 'off_trail_ok',
      ),
    );
    NavAlertNotificationService.handleNotificationResponse(
      const NotificationResponse(
        notificationResponseType:
            NotificationResponseType.selectedNotificationAction,
        actionId: 'off_trail_help',
      ),
    );
    NavAlertNotificationService.handleNotificationResponse(
      const NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotification,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(events, [OffTrailNotificationAction.ok, OffTrailNotificationAction.help]);
  });

  test('turn wake cue (49) and return-to-start reminder (50) use distinct high-priority IDs', () async {
    final plugin = _FakeNotificationsPlugin();
    final service = NavAlertNotificationService(
      plugin: plugin,
      ensureInitializedOverride: () async => true,
    );

    expect(NavAlertNotificationService.turnWakeNotificationId, 49);
    expect(NavAlertNotificationService.returnToStartNotificationId, 50);
    expect(
      {
        NavAlertNotificationService.offTrailNotificationId,
        NavAlertNotificationService.hazardNotificationId,
        NavAlertNotificationService.finishedNotificationId,
        NavAlertNotificationService.groupAlertNotificationId,
        NavAlertNotificationService.gpsBatteryWarningNotificationId,
        NavLockScreenPresenter.ongoingProgressNotificationId,
        NavAlertNotificationService.turnWakeNotificationId,
        NavAlertNotificationService.returnToStartNotificationId,
      },
      hasLength(8),
    );

    await service.showTurnWakeCue(
      title: 'Virează stânga',
      body: 'În 110 m pe poteca marcată',
    );
    await service.showReturnToStartReminder(
      title: 'Ai ajuns înapoi la punctul de start',
      body: 'Ești oprit de câteva minute lângă start. Încheiem înregistrarea?',
    );

    expect(plugin.calls, hasLength(2));

    final turnWake = plugin.calls[0];
    expect(turnWake.isCancel, isFalse);
    expect(turnWake.id, 49);
    expect(turnWake.title, 'Virează stânga');
    expect(turnWake.body, 'În 110 m pe poteca marcată');
    expect(turnWake.details?.android?.importance, Importance.high);
    expect(turnWake.details?.android?.priority, Priority.high);
    expect(turnWake.details?.android?.autoCancel, isTrue);
    expect(
      turnWake.details?.iOS?.interruptionLevel,
      InterruptionLevel.timeSensitive,
    );
    expect(turnWake.details?.iOS?.presentAlert, isTrue);
    expect(turnWake.details?.iOS?.presentSound, isTrue);

    final returnReminder = plugin.calls[1];
    expect(returnReminder.isCancel, isFalse);
    expect(returnReminder.id, 50);
    expect(returnReminder.title, 'Ai ajuns înapoi la punctul de start');
    expect(
      returnReminder.body,
      'Ești oprit de câteva minute lângă start. Încheiem înregistrarea?',
    );
    expect(returnReminder.details?.android?.importance, Importance.high);
    expect(returnReminder.details?.android?.priority, Priority.high);
    expect(returnReminder.details?.android?.autoCancel, isTrue);
    expect(returnReminder.details?.iOS?.presentAlert, isTrue);
    expect(returnReminder.details?.iOS?.presentSound, isTrue);
  });

  test('turn wake and return-to-start skip plugin.show when initialization returns false', () async {
    final plugin = _FakeNotificationsPlugin();
    final service = NavAlertNotificationService(
      plugin: plugin,
      ensureInitializedOverride: () async => false,
    );

    await service.showTurnWakeCue(title: 'Turn', body: 'In 80 m');
    await service.showReturnToStartReminder(title: 'Start', body: 'Finish?');
    await service.showDriveAwayReminder(title: 'Driving?', body: 'Stop?');

    expect(plugin.calls, isEmpty);
  });

  test('drive-away reminder (51) uses distinct high-priority ID', () async {
    final plugin = _FakeNotificationsPlugin();
    final service = NavAlertNotificationService(
      plugin: plugin,
      ensureInitializedOverride: () async => true,
    );

    expect(NavAlertNotificationService.driveAwayNotificationId, 51);
    expect(
      {
        NavAlertNotificationService.offTrailNotificationId,
        NavAlertNotificationService.hazardNotificationId,
        NavAlertNotificationService.finishedNotificationId,
        NavAlertNotificationService.groupAlertNotificationId,
        NavAlertNotificationService.gpsBatteryWarningNotificationId,
        NavLockScreenPresenter.ongoingProgressNotificationId,
        NavAlertNotificationService.turnWakeNotificationId,
        NavAlertNotificationService.returnToStartNotificationId,
        NavAlertNotificationService.driveAwayNotificationId,
      },
      hasLength(9),
    );

    await service.showDriveAwayReminder(
      title: 'Ai plecat cu mașina?',
      body: 'Oprește înregistrarea ca să nu strici statisticile.',
    );

    expect(plugin.calls, hasLength(1));
    expect(plugin.calls.single.id, 51);
    expect(plugin.calls.single.title, 'Ai plecat cu mașina?');
    expect(plugin.calls.single.details?.android?.importance, Importance.high);
    expect(plugin.calls.single.details?.android?.priority, Priority.high);
  });
}
