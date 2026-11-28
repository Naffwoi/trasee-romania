import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart' show AdapterPower;
import 'package:hiiko/theme/hiiko_tokens.dart';

enum BluetoothPowerChoice { turnOn, notNow, never }

class BluetoothPowerPromptState {
  const BluetoothPowerPromptState({this.lastAskedDay, this.neverAsk = false});

  /// `yyyy-MM-dd` in local time.
  final String? lastAskedDay;
  final bool neverAsk;
}

String dayKey(DateTime local) =>
    '${local.year.toString().padLeft(4, '0')}-'
    '${local.month.toString().padLeft(2, '0')}-'
    '${local.day.toString().padLeft(2, '0')}';

bool shouldAskBluetoothPower({
  required AdapterPower power,
  required bool permissionGranted,
  required BluetoothPowerPromptState state,
  required DateTime now,
}) {
  if (power != AdapterPower.off || !permissionGranted) return false;
  if (state.neverAsk) return false;
  return state.lastAskedDay != dayKey(now);
}

class BluetoothPowerPromptStore {
  BluetoothPowerPromptStore({@visibleForTesting Future<File?> Function()? file})
    : _file = file ?? _defaultFile;

  final Future<File?> Function() _file;

  static Future<File?> _defaultFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}/wanderer_bluetooth_power_prompt.json');
    } catch (_) {
      return null;
    }
  }

  Future<BluetoothPowerPromptState> read() async {
    try {
      final f = await _file();
      if (f == null || !await f.exists()) {
        return const BluetoothPowerPromptState();
      }
      final m = jsonDecode(await f.readAsString());
      if (m is! Map) return const BluetoothPowerPromptState();
      return BluetoothPowerPromptState(
        lastAskedDay: m['lastAskedDay'] is String
            ? m['lastAskedDay'] as String
            : null,
        neverAsk: m['neverAsk'] == true,
      );
    } catch (e) {
      debugPrint('BluetoothPowerPromptStore.read failed: $e');
      return const BluetoothPowerPromptState();
    }
  }

  Future<void> write(BluetoothPowerPromptState s) async {
    try {
      final f = await _file();
      await f?.writeAsString(
        jsonEncode({'lastAskedDay': s.lastAskedDay, 'neverAsk': s.neverAsk}),
        flush: true,
      );
    } catch (e) {
      debugPrint('BluetoothPowerPromptStore.write failed: $e');
    }
  }
}

Future<BluetoothPowerChoice?> showBluetoothPowerDialog(
  BuildContext context, {
  required bool isIos,
}) {
  final l10n = AppLocalizations.of(context)!;
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final surfaceColor = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
  final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
  final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
  final secondaryColor = isDark
      ? HiikoTokens.darkTextSecondary
      : HiikoTokens.textSecondary;
  final accentColor = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
  final onAccentColor = isDark ? HiikoTokens.darkOnPrimary : Colors.white;
  final badgeBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;

  return showDialog<BluetoothPowerChoice>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: borderColor),
      ),
      icon: Center(
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: badgeBg, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: Icon(Icons.bluetooth, color: accentColor),
        ),
      ),
      title: Text(
        l10n.bluetooth_power_title,
        style: TextStyle(
          fontFamily: HiikoTokens.fontFamily,
          fontWeight: FontWeight.w800,
          color: inkColor,
        ),
      ),
      content: SingleChildScrollView(
        child: Text(
          isIos
              ? '${l10n.bluetooth_power_reason}\n\n${l10n.bluetooth_power_ios_hint}'
              : l10n.bluetooth_power_reason,
          style: TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            color: secondaryColor,
          ),
        ),
      ),
      actionsOverflowAlignment: OverflowBarAlignment.end,
      actionsOverflowButtonSpacing: 8,
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: secondaryColor,
            minimumSize: const Size(48, 48),
            textStyle: const TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontWeight: FontWeight.w600,
            ),
          ),
          onPressed: () =>
              Navigator.of(dialogContext).pop(BluetoothPowerChoice.never),
          child: Text(l10n.bluetooth_power_never),
        ),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: inkColor,
            minimumSize: const Size(48, 48),
            textStyle: const TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontWeight: FontWeight.w600,
            ),
          ),
          onPressed: () =>
              Navigator.of(dialogContext).pop(BluetoothPowerChoice.notNow),
          child: Text(l10n.not_now),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: accentColor,
            foregroundColor: onAccentColor,
            minimumSize: const Size(48, 48),
            textStyle: const TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontWeight: FontWeight.w700,
            ),
          ),
          onPressed: () =>
              Navigator.of(dialogContext).pop(BluetoothPowerChoice.turnOn),
          child: Text(l10n.bluetooth_power_turn_on),
        ),
      ],
    ),
  );
}

/// Asks at most once per local day; "Don't ask again" stops it for good.
Future<void> maybeAskBluetoothPower({
  required Future<AdapterPower> Function() readPower,
  required Future<bool> Function() permissionGranted,
  required BluetoothPowerPromptStore store,
  required Future<BluetoothPowerChoice?> Function() showDialog,
  required Future<bool> Function() requestEnable,
  Future<void> Function()? openSettingsFallback,
  DateTime Function() now = DateTime.now,
}) async {
  final state = await store.read();
  if (state.neverAsk) return; // skip the native calls entirely
  final power = await readPower();
  final granted = await permissionGranted();
  final today = now();
  if (!shouldAskBluetoothPower(
    power: power,
    permissionGranted: granted,
    state: state,
    now: today,
  )) {
    return;
  }
  final choice = await showDialog();
  if (choice == BluetoothPowerChoice.never) {
    await store.write(
      BluetoothPowerPromptState(lastAskedDay: dayKey(today), neverAsk: true),
    );
    return;
  }
  await store.write(BluetoothPowerPromptState(lastAskedDay: dayKey(today)));
  if (choice != BluetoothPowerChoice.turnOn) return;
  final ok = await requestEnable();
  if (!ok && openSettingsFallback != null) await openSettingsFallback();
}
