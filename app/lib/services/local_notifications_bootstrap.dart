import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, visibleForTesting;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/app_locale.dart';

import 'nav_alert_notification_service.dart';

bool _isSupportedNotificationPlatform() =>
    !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// Every caller initializes the plugin with the same flags. The first caller
/// used to decide them for the whole process (a download-only caller asked for
/// no sound permission, so a later SOS notification was silent), so sound is
/// always requested.
const bool localNotificationsRequestsSoundPermission = true;

/// Buttons on the "someone needs help" notification (Wave F D3).
const String sosNotificationGoActionId = 'sos_go';
const String sosNotificationSeenActionId = 'sos_seen';

/// iOS category that carries the two SOS buttons.
const String sosNotificationCategoryId = 'sos_incoming';

/// Both buttons open the app: a background action would run in a second
/// Flutter engine, where the SOS page and the bus do not exist.
DarwinNotificationCategory buildSosIncomingCategory(AppLocalizations l10n) =>
    DarwinNotificationCategory(
      sosNotificationCategoryId,
      actions: <DarwinNotificationAction>[
        DarwinNotificationAction.plain(
          sosNotificationGoActionId,
          l10n.incoming_sos_navigate,
          options: <DarwinNotificationActionOption>{
            DarwinNotificationActionOption.foreground,
          },
        ),
        DarwinNotificationAction.plain(
          sosNotificationSeenActionId,
          l10n.incoming_sos_seen,
          options: <DarwinNotificationActionOption>{
            DarwinNotificationActionOption.foreground,
          },
        ),
      ],
    );

Locale? _chosenLocale;

/// Records the user's in-app language override so notification bootstrap
/// builds localized OS categories even when called without a `BuildContext` or
/// `WidgetRef`. Pass `null` to follow the device language.
void setLocalNotificationsAppLocale(Locale? locale) {
  _chosenLocale = locale;
}

/// The effective app/device language for texts built before the app has a context.
AppLocalizations _deviceL10n({
  Locale? chosenLocale,
  Locale? deviceLocaleOverride,
}) {
  return l10nFor(
    resolveAppLocale(
      chosenLocale ?? _chosenLocale,
      deviceLocaleOverride ?? currentDeviceLocale(),
    ),
  );
}

/// Exposes the resolved [AppLocalizations] used during notification bootstrap
/// so tests can verify all 16 supported locales without collapsing to `en`.
@visibleForTesting
AppLocalizations resolveLocalNotificationsL10nForTest({
  Locale? chosenLocale,
  Locale? deviceLocaleOverride,
}) => _deviceL10n(
  chosenLocale: chosenLocale,
  deviceLocaleOverride: deviceLocaleOverride,
);

Future<bool>? _initFuture;
int _initCount = 0;

/// Number of times the plugin was really initialized (tests).
@visibleForTesting
int get localNotificationsInitCount => _initCount;

@visibleForTesting
void resetLocalNotificationsInitForTest() {
  _initFuture = null;
  _initCount = 0;
  _chosenLocale = null;
}

/// Shared once-only initialization for `FlutterLocalNotificationsPlugin` across
/// download progress, navigation safety alerts, and nearby SOS notifications.
///
/// All callers share one in-flight [Future], so concurrent first calls never
/// initialize twice or race each other's permission prompts. A failed attempt
/// is forgotten so the next caller retries.
///
/// Returns `true` when the plugin is initialized on a supported mobile platform
/// (Android or iOS), and `false` on unsupported platforms (web/desktop).
///
/// [requestSoundPermission] is accepted for source compatibility and ignored:
/// see [localNotificationsRequestsSoundPermission].
Future<bool> ensureLocalNotificationsInitialized(
  FlutterLocalNotificationsPlugin plugin, {
  bool requestSoundPermission = localNotificationsRequestsSoundPermission,
  Locale? chosenLocale,
  @visibleForTesting Locale? deviceLocaleOverride,
  @visibleForTesting bool? isSupportedPlatformOverride,
  @visibleForTesting bool? isAndroidOverride,
  @visibleForTesting
  Future<bool?> Function(InitializationSettings settings)? initializeOverride,
}) {
  final supported =
      isSupportedPlatformOverride ?? _isSupportedNotificationPlatform();
  if (!supported) return Future<bool>.value(false);

  final existing = _initFuture;
  if (existing != null) return existing;

  final future = _initialize(
    plugin,
    chosenLocale: chosenLocale,
    deviceLocaleOverride: deviceLocaleOverride,
    isAndroidOverride: isAndroidOverride,
    initializeOverride: initializeOverride,
  );
  _initFuture = future;
  future.catchError((Object _) {
    if (identical(_initFuture, future)) _initFuture = null;
    return false;
  });
  return future;
}

Future<bool> _initialize(
  FlutterLocalNotificationsPlugin plugin, {
  Locale? chosenLocale,
  Locale? deviceLocaleOverride,
  bool? isAndroidOverride,
  Future<bool?> Function(InitializationSettings settings)? initializeOverride,
}) async {
  _initCount++;
  const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
  final iosSettings = DarwinInitializationSettings(
    requestAlertPermission: true,
    requestBadgePermission: false,
    requestSoundPermission: localNotificationsRequestsSoundPermission,
    notificationCategories: <DarwinNotificationCategory>[
      buildSosIncomingCategory(
        _deviceL10n(
          chosenLocale: chosenLocale,
          deviceLocaleOverride: deviceLocaleOverride,
        ),
      ),
    ],
  );
  final settings = InitializationSettings(
    android: androidSettings,
    iOS: iosSettings,
  );

  if (initializeOverride != null) {
    await initializeOverride(settings);
  } else {
    await plugin.initialize(
      settings,
      // Off-trail "Da, sunt bine" / "Am nevoie de ajutor" buttons.
      onDidReceiveNotificationResponse:
          NavAlertNotificationService.handleNotificationResponse,
    );
  }

  final isAndroid = isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);
  if (isAndroid) {
    // The old SOS channel (default sound, normal audio usage) is replaced by
    // `sos_alarm_v2`; a channel's sound can never change once created.
    try {
      await plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.deleteNotificationChannel('sos_emergency_alerts');
    } catch (e) {
      debugPrint('local notifications: legacy SOS channel delete failed — $e');
    }
    await plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
  }

  return true;
}
