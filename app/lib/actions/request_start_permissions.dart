import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/services/ble/bluetooth_power_prompt.dart';
import 'package:hiiko/services/local_notifications_bootstrap.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/services/sos/sos_controller.dart';

bool _askedThisStart = false;
bool _handledByOnboarding = false;

/// Whether onboarding already handled the cold-start permissions sequence on
/// this app launch.
bool get isStartPermissionsHandledByOnboarding => _handledByOnboarding;

/// Marks the cold-start permission sequence as already handled by onboarding
/// (e.g. step A6) so the main shell fallback does not double-ask on the same
/// cold start. Call this after [requestStartPermissions] finishes in onboarding
/// (or when the user skips the onboarding permissions step); upgraded users
/// who bypass onboarding keep the shell fallback intact.
void markStartPermissionsHandledByOnboarding() {
  _handledByOnboarding = true;
  _askedThisStart = true;
}

@visibleForTesting
void resetStartPermissionsForTest() {
  _askedThisStart = false;
  _handledByOnboarding = false;
}

Future<bool> _areNotificationsEnabled(
  FlutterLocalNotificationsPlugin plugin,
) async {
  if (kIsWeb) return true;
  if (Platform.isAndroid) {
    final enabled = await plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.areNotificationsEnabled();
    return enabled ?? false;
  }
  if (Platform.isIOS) {
    final perms = await plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.checkPermissions();
    return perms?.isEnabled ?? false;
  }
  return true;
}

Future<bool> _isBluetoothPromptAllowed() async {
  if (kIsWeb) return false;
  if (Platform.isIOS) return true;
  if (Platform.isAndroid) {
    final permission = await Geolocator.checkPermission();
    return permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always;
  }
  return false;
}

Future<File?> _fullScreenAskedFile() async {
  try {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/hiiko_sos_fullscreen_asked.txt');
  } catch (_) {
    return null;
  }
}

Future<void> _askFullScreenIntent(
  WidgetRef ref,
  FlutterLocalNotificationsPlugin plugin,
) async {
  final flag = await _fullScreenAskedFile();
  if (flag == null || await flag.exists()) return;
  final context = ref.context;
  if (!context.mounted) return;
  final l10n = AppLocalizations.of(context)!;
  final allow = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      content: Text(l10n.incoming_sos_fullscreen_reason),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.not_now),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.incoming_sos_fullscreen_allow),
        ),
      ],
    ),
  );
  await flag.writeAsString('1', flush: true);
  if (allow != true) return;
  await plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.requestFullScreenIntentPermission();
}

/// Runs the cold-start permission sequence in order: location → notifications →
/// full-screen SOS (Android) → Bluetooth → Bluetooth power, waiting for the
/// location answer before moving on.
Future<void> runStartPermissions({
  required Future<LocationPermission> Function() checkLocation,
  required Future<bool> Function() notificationsEnabled,
  required Future<void> Function() requestNotifications,
  Future<bool> Function()? fullScreenIntentAllowed,
  Future<void> Function()? askFullScreenIntent,
  required Future<bool> Function() bluetoothPromptAllowed,
  required Future<bool> Function() checkBluetooth,
  required Future<bool> Function() requestBluetooth,
  Future<void> Function()? askBluetoothPower,
  Duration pollInterval = const Duration(seconds: 1),
  Duration maxWait = const Duration(seconds: 20),
}) async {
  final stopwatch = Stopwatch()..start();
  late LocationPermission locationPermission;

  while (true) {
    locationPermission = await checkLocation();
    if (locationPermission != LocationPermission.denied ||
        stopwatch.elapsed >= maxWait) {
      break;
    }
    await Future<void>.delayed(pollInterval);
  }

  try {
    if (!await notificationsEnabled()) {
      await requestNotifications();
    }
  } catch (e) {
    debugPrint('requestStartPermissions: notifications failed: $e');
  }

  // Android 14+: SOS alerts may cover the lock screen only with this
  // permission (Wave F D3). Asked at most once per install.
  if (fullScreenIntentAllowed != null && askFullScreenIntent != null) {
    try {
      if (!await fullScreenIntentAllowed()) await askFullScreenIntent();
    } catch (e) {
      debugPrint('requestStartPermissions: full-screen intent failed: $e');
    }
  }

  if (locationPermission != LocationPermission.denied &&
      await bluetoothPromptAllowed()) {
    if (!await checkBluetooth()) {
      await requestBluetooth();
    }
    // Owner 2026-11-23: after every other permission, at most once a day.
    if (askBluetoothPower != null) {
      try {
        await askBluetoothPower();
      } catch (e) {
        debugPrint('requestStartPermissions: Bluetooth power failed: $e');
      }
    }
  }
}

/// Requests start-up permissions once per app launch and swallows plugin errors.
Future<void> requestStartPermissions(
  WidgetRef ref, {
  @visibleForTesting
  Future<LocationPermission> Function()? checkLocationOverride,
  @visibleForTesting Future<bool> Function()? notificationsEnabledOverride,
  @visibleForTesting Future<void> Function()? requestNotificationsOverride,
  @visibleForTesting Future<bool> Function()? fullScreenIntentAllowedOverride,
  @visibleForTesting Future<void> Function()? askFullScreenIntentOverride,
  @visibleForTesting Future<bool> Function()? bluetoothPromptAllowedOverride,
  @visibleForTesting Future<bool> Function()? checkBluetoothOverride,
  @visibleForTesting Future<bool> Function()? requestBluetoothOverride,
  @visibleForTesting Future<void> Function()? askBluetoothPowerOverride,
}) async {
  if (_askedThisStart || _handledByOnboarding) return;
  _askedThisStart = true;

  try {
    Locale? appLocale;
    try {
      appLocale = ref.read(localeProvider);
    } catch (_) {
      appLocale = null;
    }
    setLocalNotificationsAppLocale(appLocale);
    final engine = ref.read(bleMeshEngineProvider);
    final notificationsPlugin = FlutterLocalNotificationsPlugin();
    await runStartPermissions(
      checkLocation: checkLocationOverride ?? Geolocator.checkPermission,
      notificationsEnabled:
          notificationsEnabledOverride ??
          () => _areNotificationsEnabled(notificationsPlugin),
      requestNotifications:
          requestNotificationsOverride ??
          () => ensureLocalNotificationsInitialized(
            notificationsPlugin,
            chosenLocale: appLocale,
          ),
      fullScreenIntentAllowed:
          fullScreenIntentAllowedOverride ??
          (!kIsWeb && Platform.isAndroid
              ? const MethodChannelSosAlarm().canUseFullScreenIntent
              : null),
      askFullScreenIntent:
          askFullScreenIntentOverride ??
          (!kIsWeb && Platform.isAndroid
              ? () => _askFullScreenIntent(ref, notificationsPlugin)
              : null),
      bluetoothPromptAllowed:
          bluetoothPromptAllowedOverride ?? _isBluetoothPromptAllowed,
      checkBluetooth: checkBluetoothOverride ?? engine.checkPermissions,
      requestBluetooth: requestBluetoothOverride ?? engine.requestPermissions,
      askBluetoothPower:
          askBluetoothPowerOverride ??
          (kIsWeb
              ? null
              : () => maybeAskBluetoothPower(
                  readPower: engine.getAdapterPower,
                  permissionGranted: engine.checkPermissions,
                  store: BluetoothPowerPromptStore(),
                  showDialog: () async {
                    final context = ref.context;
                    if (!context.mounted) return null;
                    return showBluetoothPowerDialog(
                      context,
                      isIos: Platform.isIOS,
                    );
                  },
                  requestEnable: engine.requestEnableAdapter,
                  openSettingsFallback: Platform.isIOS
                      ? () async {
                          await launchUrl(Uri.parse('app-settings:'));
                        }
                      : null,
                )),
    );
  } catch (e) {
    debugPrint('requestStartPermissions failed: $e');
  }
}
