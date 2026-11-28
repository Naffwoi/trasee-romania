import 'dart:async';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hiiko/services/local_notifications_bootstrap.dart';

/// Local OS notifications for in-navigation safety alerts, nearby hazards, turn
/// wake cues, return-to-start reminders, and tour completion.
///
/// Uses `ensureLocalNotificationsInitialized` with dedicated high-importance
/// Android channels and fixed notification IDs (`43` off-trail / check-in,
/// `44` hazard ahead, `45` finished, `46` teammate alert, `47` GPS battery
/// saver warning, `49` turn wake cue, `50` return-to-start reminder, `51`
/// drive-away reminder, `52` sunset alert — distinct from download id `42`,
/// ongoing lock-screen progress id `48`, and region ids `1000+`).
/// Action buttons on the off-trail check-in notification.
enum OffTrailNotificationAction { ok, help }

class NavAlertNotificationService {
  NavAlertNotificationService({
    @visibleForTesting FlutterLocalNotificationsPlugin? plugin,
    @visibleForTesting Future<bool> Function()? ensureInitializedOverride,
    this._chosenLocale,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       // Preserves the public non-underscore named parameter with @visibleForTesting.
       // ignore: prefer_initializing_formals
       _ensureInitializedOverride = ensureInitializedOverride;

  @visibleForTesting
  static const int offTrailNotificationId = 43;

  @visibleForTesting
  static const int hazardNotificationId = 44;

  @visibleForTesting
  static const int finishedNotificationId = 45;

  @visibleForTesting
  static const int groupAlertNotificationId = 46;

  @visibleForTesting
  static const int gpsBatteryWarningNotificationId = 47;

  /// Fixed notification ID for turn wake cues (48 is reserved by
  /// `NavLockScreenPresenter.ongoingProgressNotificationId`).
  static const int turnWakeNotificationId = 49;

  /// Fixed notification ID for return-to-start reminders.
  static const int returnToStartNotificationId = 50;

  /// Fixed notification ID for vehicle drive-away stop-recording reminders (`K1`).
  static const int driveAwayNotificationId = 51;

  /// Fixed notification ID for approaching / after-sunset alerts (`RD4-6`).
  static const int sunsetNotificationId = 52;

  static const offTrailOkActionId = 'off_trail_ok';
  static const offTrailHelpActionId = 'off_trail_help';

  static final StreamController<OffTrailNotificationAction> _actionController =
      StreamController<OffTrailNotificationAction>.broadcast();

  static final StreamController<NotificationResponse> _sosController =
      StreamController<NotificationResponse>.broadcast();

  /// Taps and buttons on the incoming-SOS notification; the SOS presenter
  /// (`routes/incoming_sos_screen.dart`) listens.
  static Stream<NotificationResponse> get sosResponses => _sosController.stream;

  /// Taps on the "Da, sunt bine" / "Am nevoie de ajutor" notification buttons.
  static Stream<OffTrailNotificationAction> get offTrailActions =>
      _actionController.stream;

  /// Plug into `FlutterLocalNotificationsPlugin.initialize(
  /// onDidReceiveNotificationResponse: ...)`.
  static void handleNotificationResponse(NotificationResponse response) {
    final payload = response.payload;
    if (payload != null && payload.contains('"type":"sos"')) {
      _sosController.add(response);
      return;
    }
    switch (response.actionId) {
      case offTrailOkActionId:
        _actionController.add(OffTrailNotificationAction.ok);
      case offTrailHelpActionId:
        _actionController.add(OffTrailNotificationAction.help);
    }
  }

  static const _channelId = 'nav_alerts';
  static const _channelName = 'Alerte de navigare';
  static const _channelDescription = 'Alerte la ieșirea de pe traseu';

  final FlutterLocalNotificationsPlugin _plugin;
  final Future<bool> Function()? _ensureInitializedOverride;
  final Locale? _chosenLocale;
  bool _initialized = false;

  Future<bool> _ensureInitialized() async {
    if (_initialized) return true;
    final override = _ensureInitializedOverride;
    if (override != null) {
      _initialized = await override();
    } else {
      _initialized = await ensureLocalNotificationsInitialized(
        _plugin,
        requestSoundPermission: true,
        chosenLocale: _chosenLocale,
      );
    }
    return _initialized;
  }

  Future<void> showOffTrail({
    required String title,
    required String body,
  }) => _showAlert(
    id: offTrailNotificationId,
    caller: 'showOffTrail',
    title: title,
    body: body,
  );

  /// Teammate alerts (behind / off trail) use their own id so they neither
  /// overwrite nor get cleared with the user's own off-trail notification.
  Future<void> showGroupAlert({
    required String title,
    required String body,
  }) => _showAlert(
    id: groupAlertNotificationId,
    caller: 'showGroupAlert',
    title: title,
    body: body,
  );

  Future<void> clearOffTrail() async {
    if (!_initialized) return;
    try {
      await _plugin.cancel(offTrailNotificationId);
    } catch (e) {
      debugPrint('NavAlertNotificationService: clearOffTrail failed — $e');
    }
  }

  Future<void> showHazardAhead({
    required String title,
    required String body,
  }) => _showAlert(
    id: hazardNotificationId,
    caller: 'showHazardAhead',
    title: title,
    body: body,
  );

  Future<void> clearHazard() async {
    if (!_initialized) return;
    try {
      await _plugin.cancel(hazardNotificationId);
    } catch (e) {
      debugPrint('NavAlertNotificationService: clearHazard failed — $e');
    }
  }

  Future<void> showOffTrailCheckIn({
    required String title,
    required String body,
    String? okLabel,
    String? helpLabel,
  }) {
    final actions = <AndroidNotificationAction>[
      if (okLabel != null && okLabel.isNotEmpty)
        AndroidNotificationAction(
          offTrailOkActionId,
          okLabel,
          showsUserInterface: true,
        ),
      if (helpLabel != null && helpLabel.isNotEmpty)
        AndroidNotificationAction(
          offTrailHelpActionId,
          helpLabel,
          showsUserInterface: true,
        ),
    ];
    return _showAlert(
      id: offTrailNotificationId,
      caller: 'showOffTrailCheckIn',
      title: title,
      body: body,
      actions: actions,
    );
  }

  Future<void> showBatterySaverWarning({
    required String title,
    required String body,
  }) => _showAlert(
    id: gpsBatteryWarningNotificationId,
    caller: 'showBatterySaverWarning',
    title: title,
    body: body,
  );

  Future<void> showFinished({
    required String title,
    required String body,
    String? payload,
  }) => _showAlert(
    id: finishedNotificationId,
    caller: 'showFinished',
    title: title,
    body: body,
    importance: Importance.defaultImportance,
    priority: Priority.defaultPriority,
    payload: payload,
  );

  /// Sends a high-priority local notification (time-sensitive on iOS/macOS) to
  /// wake the display or surface an approaching turn/alert when backgrounded.
  Future<void> showTurnWakeCue({
    required String title,
    required String body,
  }) => _showAlert(
    id: turnWakeNotificationId,
    caller: 'showTurnWakeCue',
    title: title,
    body: body,
    iosInterruptionLevel: InterruptionLevel.timeSensitive,
    iosPresentBannerAndList: true,
  );

  /// Sends a high-priority reminder when the hiker has returned near the trail
  /// start and stopped moving.
  Future<void> showReturnToStartReminder({
    required String title,
    required String body,
  }) => _showAlert(
    id: returnToStartNotificationId,
    caller: 'showReturnToStartReminder',
    title: title,
    body: body,
  );

  /// Sends a high-priority reminder when sustained vehicle driving speed is
  /// detected during active recording (`K1-4`).
  Future<void> showDriveAwayReminder({
    required String title,
    required String body,
  }) => _showAlert(
    id: driveAwayNotificationId,
    caller: 'showDriveAwayReminder',
    title: title,
    body: body,
  );

  /// Sends a high-priority alert when projected finish approaches or crosses
  /// ridge/astronomical sunset (`RD4-6`).
  Future<void> showSunset({
    required String title,
    required String body,
  }) => _showAlert(
    id: sunsetNotificationId,
    caller: 'showSunset',
    title: title,
    body: body,
  );

  Future<void> clearSunset() async {
    if (!_initialized) return;
    try {
      await _plugin.cancel(sunsetNotificationId);
    } catch (e) {
      debugPrint('NavAlertNotificationService: clearSunset failed — $e');
    }
  }

  Future<void> _showAlert({
    required int id,
    required String caller,
    required String title,
    required String body,
    Importance importance = Importance.high,
    Priority priority = Priority.high,
    List<AndroidNotificationAction>? actions,
    InterruptionLevel? iosInterruptionLevel,
    bool iosPresentBannerAndList = false,
    String? payload,
  }) async {
    try {
      if (!await _ensureInitialized()) return;

      final androidDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: importance,
        priority: priority,
        autoCancel: true,
        actions: actions == null || actions.isEmpty ? null : actions,
      );
      final iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: iosPresentBannerAndList ? true : null,
        presentList: iosPresentBannerAndList ? true : null,
        presentBadge: false,
        presentSound: true,
        interruptionLevel: iosInterruptionLevel,
      );

      await _plugin.show(
        id,
        title,
        body,
        NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: payload,
      );
    } catch (e) {
      debugPrint('NavAlertNotificationService: $caller failed — $e');
    }
  }
}
