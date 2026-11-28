import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:hiiko/components/trail/page/trail_time_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show fitnessPaceProvider;
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/io/atomic_write.dart';
import 'package:hiiko/util/trail/trail_time_check.dart';

/// Persistence contract tracking whether the pre-hike checklist sheet has been
/// acknowledged at least once for a given [trailId].
abstract class BeforeYouGoSeenStore {
  Future<bool> hasSeen(String trailId);
  Future<void> markSeen(String trailId);
}

/// Persistent [BeforeYouGoSeenStore] keyed by
/// `'hiiko_before_you_go_seen_v1_<trailId>'`.
///
/// Persists atomically to the application support directory (matching
/// `SmartOutdoorPrefsStore`, without introducing an extra plugin dependency)
/// and falls back cleanly to an in-memory [Set] whenever platform channels are
/// unavailable (e.g. headless unit/widget tests).
class SharedPrefsBeforeYouGoSeenStore implements BeforeYouGoSeenStore {
  SharedPrefsBeforeYouGoSeenStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  static const String _fileName = 'before_you_go_seen_v1.json';
  static const String keyPrefix = 'hiiko_before_you_go_seen_v1_';

  final Future<Directory> Function() _directory;
  final Set<String> _memorySeenKeys = <String>{};
  Future<void> _opQueue = Future<void>.value();

  static String storageKeyFor(String trailId) => '$keyPrefix$trailId';

  Future<T> _serialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _opQueue = _opQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<Map<String, bool>> _readDiskMap() async {
    final dir = await _directory();
    final file = File('${dir.path}/$_fileName');
    if (!await file.exists()) return <String, bool>{};
    final raw = await file.readAsString();
    final dynamic decoded = jsonDecode(raw);
    if (decoded is! Map) return <String, bool>{};
    final result = <String, bool>{};
    for (final entry in decoded.entries) {
      if (entry.key is String && entry.value == true) {
        result[entry.key as String] = true;
      }
    }
    return result;
  }

  @override
  Future<bool> hasSeen(String trailId) {
    final trimmed = trailId.trim();
    if (trimmed.isEmpty) return Future<bool>.value(false);
    final key = storageKeyFor(trimmed);
    return _serialized(() async {
      if (_memorySeenKeys.contains(key)) return true;
      try {
        final diskMap = await _readDiskMap();
        for (final entry in diskMap.entries) {
          if (entry.value) _memorySeenKeys.add(entry.key);
        }
        return _memorySeenKeys.contains(key);
      } on MissingPluginException {
        return _memorySeenKeys.contains(key);
      } on FlutterError {
        return _memorySeenKeys.contains(key);
      } catch (_) {
        return _memorySeenKeys.contains(key);
      }
    });
  }

  @override
  Future<void> markSeen(String trailId) {
    final trimmed = trailId.trim();
    if (trimmed.isEmpty) return Future<void>.value();
    final key = storageKeyFor(trimmed);
    return _serialized(() async {
      _memorySeenKeys.add(key);
      try {
        final dir = await _directory();
        final diskMap = await _readDiskMap();
        diskMap[key] = true;
        for (final seenKey in _memorySeenKeys) {
          diskMap[seenKey] = true;
        }
        await atomicWriteString(
          File('${dir.path}/$_fileName'),
          jsonEncode(diskMap),
        );
      } on MissingPluginException {
        // Headless test environment: in-memory fallback already updated.
      } on FlutterError {
        // Headless test environment: in-memory fallback already updated.
      } catch (_) {
        // Ignore I/O failures; in-memory fallback remains active.
      }
    });
  }
}

final beforeYouGoSeenStoreProvider = Provider<BeforeYouGoSeenStore>(
  (ref) => SharedPrefsBeforeYouGoSeenStore(),
);

final RegExp _waterKeywordPattern = RegExp(
  r'izvor|water|spring|cascad|(?:^|[^a-zA-ZăâîșțĂÂÎȘȚ])ap[aă](?:$|[^a-zA-ZăâîșțĂÂÎȘȚ])',
  caseSensitive: false,
);

/// Returns true when [trail] declares a water gorge or any water-related tag
/// or waypoint (izvor / apă / water / spring / cascadă).
bool hasReportedWaterOnTrail(Trail trail) {
  if (trail.isWaterGorge) return true;
  final candidates = <String>[
    ...trail.tags,
    ...?trail.summaryTags,
    if (trail.expand?.tags != null) ...trail.expand!.tags!.map((t) => t.name),
    if (trail.expand?.waypointsViaTrail != null)
      for (final wp in trail.expand!.waypointsViaTrail!) ...[
        wp.name ?? '',
        wp.description ?? '',
      ],
  ];
  for (final raw in candidates) {
    if (raw.isNotEmpty && _waterKeywordPattern.hasMatch(raw)) {
      return true;
    }
  }
  return false;
}

/// Opens the non-blocking "Înainte să pleci" pre-hike safety checklist bottom
/// sheet. Returns `true` if the hiker tapped "Pornește oricum", else `false`.
Future<bool> showBeforeYouGoSheet({
  required BuildContext context,
  required WidgetRef ref,
  required Trail trail,
  required bool availableOffline,
  VoidCallback? onDownloadOffline,
  Future<int?> Function()? batteryLevelLoader,
  Future<void> Function(String text)? onShareText,
  VoidCallback? onSetEmergencyContact,
  DateTime Function()? clock,
}) async {
  final tokens = OutdoorTokens.of(context);
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: tokens.surfaceCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => BeforeYouGoSheet(
      trail: trail,
      availableOffline: availableOffline,
      onDownloadOffline: onDownloadOffline,
      batteryLevelLoader: batteryLevelLoader,
      onShareText: onShareText,
      onSetEmergencyContact: onSetEmergencyContact,
      clock: clock,
    ),
  );
  return result ?? false;
}

class BeforeYouGoSheet extends ConsumerStatefulWidget {
  const BeforeYouGoSheet({
    super.key,
    required this.trail,
    required this.availableOffline,
    this.onDownloadOffline,
    this.batteryLevelLoader,
    this.onShareText,
    this.onSetEmergencyContact,
    this.clock,
  });

  final Trail trail;
  final bool availableOffline;
  final VoidCallback? onDownloadOffline;
  final Future<int?> Function()? batteryLevelLoader;
  final Future<void> Function(String text)? onShareText;
  final VoidCallback? onSetEmergencyContact;
  final DateTime Function()? clock;

  @override
  ConsumerState<BeforeYouGoSheet> createState() => _BeforeYouGoSheetState();
}

class _BeforeYouGoSheetState extends ConsumerState<BeforeYouGoSheet> {
  int? _batteryLevel;

  @override
  void initState() {
    super.initState();
    unawaited(_loadBatteryLevel());
  }

  Future<void> _loadBatteryLevel() async {
    int? level;
    try {
      if (widget.batteryLevelLoader != null) {
        level = await widget.batteryLevelLoader!();
      } else {
        final channel = MountainMotionChannel();
        try {
          final status = await channel.getBatteryHealthStatus();
          level = status.batteryLevel;
        } finally {
          await channel.detach();
        }
      }
    } catch (_) {
      level = null;
    }
    if (!mounted) return;
    setState(() {
      _batteryLevel = level?.clamp(0, 100);
    });
  }

  static String _hhMm(DateTime dt) =>
      formatClock(dt.isUtc ? dt.toLocal() : dt);

  String _safeUnit() {
    try {
      return ref.read(unitProvider);
    } catch (_) {
      return 'metric';
    }
  }

  Future<void> _handleSharePlan({
    required AppLocalizations l10n,
    required String locale,
    required TrailTimeCheck? timeCheck,
  }) async {
    final unit = _safeUnit();
    final distanceStr = formatDistance(
      widget.trail.distance,
      unit: unit,
      fractionDigits: 1,
      locale: locale,
    );
    final elevationStr = formatElevation(
      widget.trail.elevationGain,
      unit: unit,
    );
    final message = timeCheck != null
        ? l10n.before_you_go_share_message(
            widget.trail.name,
            distanceStr,
            elevationStr,
            _hhMm(timeCheck.finishAt),
          )
        : l10n.before_you_go_share_message_no_eta(
            widget.trail.name,
            distanceStr,
            elevationStr,
          );

    if (widget.onShareText != null) {
      await widget.onShareText!(message);
      return;
    }
    try {
      await SharePlus.instance.share(ShareParams(text: message));
    } catch (_) {
      // Ignore share sheet cancellations or unsupported platform errors.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final locale = Localizations.maybeLocaleOf(context)?.toString() ?? 'ro';

    final contact = ref.watch(emergencyContactProvider).value;
    final trimmedName = contact?.name.trim() ?? '';
    final trimmedPhone = contact?.phone.trim() ?? '';
    final hasEmergencyContact =
        contact != null && (trimmedName.isNotEmpty || trimmedPhone.isNotEmpty);
    final emergencyDisplayName =
        trimmedName.isNotEmpty ? trimmedName : trimmedPhone;

    final now = (widget.clock ?? DateTime.now)();
    final paceLevel = ref.watch(fitnessPaceProvider);
    final timeCheck = TrailTimeCard.safeEvaluate(
      gpx: widget.trail.expand?.gpx,
      now: now,
      displayDurationSec: trailDisplayDuration(widget.trail),
      paceLevel: paceLevel,
    );

    final hasWater = hasReportedWaterOnTrail(widget.trail);

    final rows = <Widget>[
      // 1. Offline map
      _ChecklistRow(
        key: const ValueKey('before-you-go-row-offline'),
        icon: widget.availableOffline
            ? Icons.check_circle_rounded
            : Icons.cloud_download_outlined,
        iconColor: widget.availableOffline
            ? tokens.statusSafe
            : tokens.statusWarning,
        label: widget.availableOffline
            ? l10n.before_you_go_offline_ready
            : l10n.before_you_go_offline_missing,
        actionLabel: !widget.availableOffline && widget.onDownloadOffline != null
            ? l10n.before_you_go_download_now
            : null,
        actionKey: const ValueKey('before-you-go-download-btn'),
        onAction: widget.onDownloadOffline,
      ),

      // 2. Battery (hidden when loader returns null)
      if (_batteryLevel != null)
        _ChecklistRow(
          key: const ValueKey('before-you-go-row-battery'),
          icon: _batteryLevel! >= 50
              ? Icons.check_circle_rounded
              : Icons.battery_alert_rounded,
          iconColor: _batteryLevel! >= 50
              ? tokens.statusSafe
              : tokens.statusWarning,
          label: _batteryLevel! >= 50
              ? l10n.before_you_go_battery_ok(_batteryLevel!)
              : l10n.before_you_go_battery_low(_batteryLevel!),
        ),

      // 3. Emergency contact
      _ChecklistRow(
        key: const ValueKey('before-you-go-row-emergency'),
        icon: hasEmergencyContact
            ? Icons.check_circle_rounded
            : Icons.contact_emergency_outlined,
        iconColor: hasEmergencyContact
            ? tokens.statusSafe
            : tokens.statusWarning,
        label: hasEmergencyContact
            ? l10n.before_you_go_emergency_set(emergencyDisplayName)
            : l10n.before_you_go_emergency_missing,
        actionLabel: hasEmergencyContact
            ? null
            : l10n.before_you_go_set_contact,
        actionKey: const ValueKey('before-you-go-contact-btn'),
        onAction: hasEmergencyContact
            ? null
            : () {
                if (widget.onSetEmergencyContact != null) {
                  widget.onSetEmergencyContact!();
                } else {
                  context.push(AccountRoutes.emergency);
                }
              },
      ),

      // 4. Sunset vs finish (hidden when timeCheck is null)
      if (timeCheck != null)
        _ChecklistRow(
          key: const ValueKey('before-you-go-row-sunset'),
          icon: switch (timeCheck.status) {
            TrailTimeStatus.ok => Icons.check_circle_rounded,
            TrailTimeStatus.tight => Icons.wb_twilight_rounded,
            TrailTimeStatus.late => Icons.nightlight_round,
          },
          iconColor: switch (timeCheck.status) {
            TrailTimeStatus.ok => tokens.statusSafe,
            TrailTimeStatus.tight => tokens.statusWarning,
            TrailTimeStatus.late => tokens.statusDanger,
          },
          label: switch (timeCheck.status) {
            TrailTimeStatus.ok => l10n.before_you_go_sunset_ok(
              _hhMm(timeCheck.finishAt),
              _hhMm(timeCheck.sunset),
            ),
            TrailTimeStatus.tight => l10n.before_you_go_sunset_tight(
              _hhMm(timeCheck.sunset),
            ),
            TrailTimeStatus.late => l10n.before_you_go_sunset_late(
              _hhMm(timeCheck.sunset),
            ),
          },
        ),

      // 5. Water note
      _ChecklistRow(
        key: const ValueKey('before-you-go-row-water'),
        icon: hasWater
            ? Icons.water_drop_rounded
            : Icons.water_drop_outlined,
        iconColor: hasWater ? tokens.statusInfo : tokens.statusWarning,
        label: hasWater
            ? l10n.before_you_go_water_reported
            : l10n.before_you_go_water_unknown,
      ),

      // 6. Manual plan share (§5 C8 honest copy — no automatic overdue alert)
      _ChecklistRow(
        key: const ValueKey('before-you-go-row-share'),
        icon: Icons.share_outlined,
        iconColor: tokens.actionPrimary,
        label: l10n.before_you_go_share_plan_label,
        actionLabel: l10n.before_you_go_share_btn,
        actionKey: const ValueKey('before-you-go-share-btn'),
        onAction: () => _handleSharePlan(
          l10n: l10n,
          locale: locale,
          timeCheck: timeCheck,
        ),
      ),
    ];

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.before_you_go_title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('before-you-go-close-btn'),
                  icon: Icon(Icons.close_rounded, color: tokens.inkSecondary),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < rows.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: tokens.borderWidth,
                          color: tokens.hairlineBorder,
                        ),
                      rows[i],
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              key: const ValueKey('before-you-go-start-btn'),
              style: FilledButton.styleFrom(
                backgroundColor: tokens.actionPrimary,
                foregroundColor: tokens.onActionPrimary,
                minimumSize: const Size(double.infinity, 52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.before_you_go_start_anyway),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChecklistRow extends StatelessWidget {
  const _ChecklistRow({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.label,
    this.actionLabel,
    this.actionKey,
    this.onAction,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String? actionLabel;
  final Key? actionKey;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final hasAction = actionLabel != null && onAction != null;

    Widget buildActionButton() => OutlinedButton(
      key: actionKey,
      style: OutlinedButton.styleFrom(
        foregroundColor: tokens.actionPrimary,
        side: BorderSide(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      onPressed: onAction,
      child: Text(
        actionLabel!,
        style: theme.textTheme.labelMedium?.copyWith(
          color: tokens.actionPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1.0);
          final stackActionBelow =
              hasAction && (constraints.maxWidth < 330 || textScale >= 1.25);

          if (!hasAction || stackActionBelow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(icon, size: 22, color: iconColor),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        label,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                if (hasAction) ...[
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.only(left: 34),
                    child: buildActionButton(),
                  ),
                ],
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(icon, size: 22, color: iconColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              buildActionButton(),
            ],
          );
        },
      ),
    );
  }
}
