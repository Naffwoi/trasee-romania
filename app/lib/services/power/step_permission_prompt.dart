import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';

bool _askedThisRun = false;

/// Asks for the step-counter permission once per app run, with a short
/// reason first. Safe to call on every navigation start. Always ends by
/// (re)starting step monitoring so a fresh grant registers the counter.
Future<void> askStepPermissionOnce(
  BuildContext context,
  MountainMotionChannel channel,
) async {
  if (!channel.isSupported) return;
  if (await channel.hasStepPermission()) {
    await channel.startStepMonitoring();
    return;
  }
  if (_askedThisRun || !context.mounted) return;
  if (!await channel.canRequestStepPermission()) return;
  if (_askedThisRun || !context.mounted) return;
  _askedThisRun = true;
  final l = AppLocalizations.of(context)!;
  final allow = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(l.steps_permission_reason),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l.not_now),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l.steps_permission_allow),
        ),
      ],
    ),
  );
  if (allow != true) return;
  if (await channel.requestStepPermission()) {
    await channel.startStepMonitoring();
  }
}

/// Test hook: forget that the prompt was shown.
@visibleForTesting
void resetStepPermissionPromptForTest() => _askedThisRun = false;
