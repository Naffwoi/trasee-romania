import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/gps_health_watchdog.dart';

/// Diagnostic bottom sheet displaying live GPS horizontal/vertical accuracy,
/// barometer vs EWMA fallback state, OS battery optimization status, watchdog
/// auto-recovery count, and a quick Sun Mode switch (`I2-3`).
class GpsDiagnosticsSheet extends ConsumerStatefulWidget {
  const GpsDiagnosticsSheet({
    super.key,
    this.snapshotListenable,
    this.fallbackHorizontalAccuracyM,
    this.verticalAccuracyM,
    this.barometerActive,
    this.motionChannel,
    this.onRequestIgnoreBatteryOptimizations,
  });

  final ValueListenable<GpsHealthSnapshot>? snapshotListenable;
  final double? fallbackHorizontalAccuracyM;
  final double? verticalAccuracyM;
  final bool? barometerActive;
  final MountainMotionChannel? motionChannel;
  final Future<bool> Function()? onRequestIgnoreBatteryOptimizations;

  static Future<void> show(
    BuildContext context, {
    ValueListenable<GpsHealthSnapshot>? snapshotListenable,
    double? fallbackHorizontalAccuracyM,
    double? verticalAccuracyM,
    bool? barometerActive,
    MountainMotionChannel? motionChannel,
    Future<bool> Function()? onRequestIgnoreBatteryOptimizations,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => GpsDiagnosticsSheet(
        snapshotListenable: snapshotListenable,
        fallbackHorizontalAccuracyM: fallbackHorizontalAccuracyM,
        verticalAccuracyM: verticalAccuracyM,
        barometerActive: barometerActive,
        motionChannel: motionChannel,
        onRequestIgnoreBatteryOptimizations:
            onRequestIgnoreBatteryOptimizations,
      ),
    );
  }

  @override
  ConsumerState<GpsDiagnosticsSheet> createState() =>
      _GpsDiagnosticsSheetState();
}

class _GpsDiagnosticsSheetState extends ConsumerState<GpsDiagnosticsSheet> {
  static final ValueNotifier<GpsHealthSnapshot> _defaultSnapshot =
      ValueNotifier<GpsHealthSnapshot>(GpsHealthSnapshot.initial);

  BatteryHealthStatus? _liveBatteryStatus;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshBatteryStatus());
  }

  Future<void> _refreshBatteryStatus() async {
    final channel = widget.motionChannel ?? MountainMotionChannel();
    if (!channel.isSupported) return;
    try {
      final status = await channel.getBatteryHealthStatus();
      if (!mounted) return;
      setState(() => _liveBatteryStatus = status);
    } catch (_) {
      // Fallback gracefully to GpsHealthSnapshot fields offline/in tests.
    }
  }

  Future<void> _handleFixBatteryOptimization() async {
    final override = widget.onRequestIgnoreBatteryOptimizations;
    if (override != null) {
      await override();
      await _refreshBatteryStatus();
      return;
    }
    final channel = widget.motionChannel ?? MountainMotionChannel();
    await channel.requestIgnoreBatteryOptimizations();
    await _refreshBatteryStatus();
  }

  ({String label, Color color, IconData icon}) _issueVisuals(
    GpsHealthIssueKind issue,
    OutdoorTokens tokens,
    bool isRo,
  ) {
    return switch (issue) {
      GpsHealthIssueKind.healthy => (
        label: 'OK',
        color: tokens.statusSafe,
        icon: Icons.gps_fixed_rounded,
      ),
      GpsHealthIssueKind.oldLocation => (
        label: isRo ? 'Înghețat (oldLocation)' : 'Stalled (oldLocation)',
        color: tokens.statusWarning,
        icon: Icons.schedule_rounded,
      ),
      GpsHealthIssueKind.accuracyExcursion => (
        label: isRo
            ? 'Semnal slab (accuracyExcursion)'
            : 'Weak lock (accuracyExcursion)',
        color: tokens.statusWarning,
        icon: Icons.gps_not_fixed_rounded,
      ),
      GpsHealthIssueKind.noLocation => (
        label: isRo ? 'Fără semnal (noLocation)' : 'No signal (noLocation)',
        color: tokens.statusDanger,
        icon: Icons.gps_off_rounded,
      ),
      GpsHealthIssueKind.duplicateLocation => (
        label: isRo
            ? 'Fix blocat (duplicateLocation)'
            : 'Frozen fix (duplicateLocation)',
        color: tokens.statusDanger,
        icon: Icons.sync_problem_rounded,
      ),
      GpsHealthIssueKind.batterySaverBlocking => (
        label: isRo
            ? 'Limitat de baterie (batterySaverBlocking)'
            : 'Throttled (batterySaverBlocking)',
        color: tokens.statusDanger,
        icon: Icons.battery_alert_rounded,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final sunMode = ref.watch(sunModeProvider);
    final isRo = Localizations.localeOf(
      context,
    ).languageCode.toLowerCase().startsWith('ro');

    final listenable = widget.snapshotListenable ?? _defaultSnapshot;

    return ValueListenableBuilder<GpsHealthSnapshot>(
      valueListenable: listenable,
      builder: (context, snapshot, _) {
        final visuals = _issueVisuals(snapshot.issue, tokens, isRo);
        final hAcc =
            snapshot.lastAccuracyM ?? widget.fallbackHorizontalAccuracyM;
        final vAcc = widget.verticalAccuracyM;
        final hAccText = (hAcc != null && hAcc.isFinite && hAcc > 0)
            ? '±${hAcc.round()} m'
            : '—';
        final vAccText = (vAcc != null && vAcc.isFinite && vAcc > 0)
            ? '±${vAcc.round()} m'
            : '—';

        final baroText = widget.barometerActive == true
            ? (isRo ? 'Barometru activ' : 'Barometer active')
            : (isRo ? 'GPS EWMA' : 'GPS EWMA fallback');

        final isIgnoringOpt =
            _liveBatteryStatus?.isIgnoringBatteryOptimizations ??
            snapshot.isIgnoringBatteryOptimizations;
        final isPowerSave =
            _liveBatteryStatus?.isPowerSaveMode ?? snapshot.isPowerSaveMode;

        final batteryOptText = isIgnoringOpt
            ? (isRo ? 'Fără restricții' : 'Unrestricted')
            : (isPowerSave
                  ? (isRo ? 'Economisire activă' : 'Battery saver active')
                  : (isRo ? 'Optimizat OS' : 'Optimized by OS'));

        final metricValueStyle = tabularMetricStyle(
          (theme.textTheme.titleSmall ?? const TextStyle()).copyWith(
            color: tokens.inkPrimary,
            fontWeight: FontWeight.w700,
          ),
        );

        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(visuals.icon, color: visuals.color, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.gpsDiagnosticsTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: tokens.inkPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    key: const ValueKey('gps-diagnostics-status-pill'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: visuals.color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: visuals.color,
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: Text(
                      visuals.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: visuals.color,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _DiagRow(
                tokens: tokens,
                label: l10n.gpsDiagnosticsAccuracy,
                value: '$hAccText / $vAccText · $baroText',
                valueStyle: metricValueStyle,
              ),
              const SizedBox(height: 10),
              _DiagRow(
                tokens: tokens,
                label: l10n.gpsDiagnosticsBatteryOpt,
                value: batteryOptText,
                valueStyle: metricValueStyle.copyWith(
                  color: isIgnoringOpt
                      ? tokens.statusSafe
                      : tokens.statusWarning,
                ),
              ),
              const SizedBox(height: 10),
              _DiagRow(
                tokens: tokens,
                label: l10n.gpsDiagnosticsRecoveryCount,
                value:
                    '${snapshot.autoRecoveryAttempts} / ${GpsHealthWatchdog.maxAutoRecoveryAttempts}',
                valueStyle: metricValueStyle,
              ),
              if (!isIgnoringOpt) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: tokens.statusWarning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: tokens.statusWarning,
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l10n.gpsHealthBatteryWarningTitle,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.gpsHealthBatteryWarningBody,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        key: const ValueKey('gps-diagnostics-fix-battery-btn'),
                        onPressed: _handleFixBatteryOptimization,
                        icon: const Icon(Icons.battery_charging_full, size: 18),
                        label: Text(l10n.gpsHealthFixBatteryButton),
                      ),
                    ],
                  ),
                ),
              ],
              const Divider(height: 24),
              SwitchListTile.adaptive(
                key: const ValueKey('gps-diagnostics-sun-mode-switch'),
                contentPadding: EdgeInsets.zero,
                secondary: Icon(
                  Icons.wb_sunny_outlined,
                  color: tokens.inkPrimary,
                ),
                title: Text(
                  l10n.sunModeToggleLabel,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                value: sunMode,
                onChanged: (enabled) {
                  unawaited(
                    ref.read(sunModeProvider.notifier).setEnabled(enabled),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DiagRow extends StatelessWidget {
  const _DiagRow({
    required this.tokens,
    required this.label,
    required this.value,
    required this.valueStyle,
  });

  final OutdoorTokens tokens;
  final String label;
  final String value;
  final TextStyle valueStyle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.inkSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: valueStyle,
            ),
          ),
        ],
      ),
    );
  }
}
