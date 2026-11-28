import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/gps_health_watchdog.dart'
    show GpsHealthIssueKind, GpsHealthSnapshot;

class NavGpsHealthBanners extends StatelessWidget {
  const NavGpsHealthBanners({
    super.key,
    required this.l10n,
    required this.warmupStateListenable,
    required this.gpsSnapshotListenable,
    required this.batteryWarningDismissed,
    required this.onDismissBatteryWarning,
    required this.onRequestIgnoreBatteryOptimizations,
  });

  final AppLocalizations l10n;
  final ValueListenable<({bool locked, int count, int total})>
  warmupStateListenable;
  final ValueListenable<GpsHealthSnapshot> gpsSnapshotListenable;
  final bool batteryWarningDismissed;
  final VoidCallback onDismissBatteryWarning;
  final VoidCallback onRequestIgnoreBatteryOptimizations;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<({bool locked, int count, int total})>(
          valueListenable: warmupStateListenable,
          builder: (context, warmup, _) {
            if (warmup.locked) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Container(
                key: const ValueKey('gps-warmup-banner'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: HiikoTokens.darkSurface.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: HiikoTokens.darkBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.gps_not_fixed,
                      color: HiikoTokens.darkWarning,
                      size: 15,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        l10n.gpsWarmupBanner(warmup.count, warmup.total),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        ValueListenableBuilder<GpsHealthSnapshot>(
          valueListenable: gpsSnapshotListenable,
          builder: (context, snap, _) {
            final tokens = OutdoorTokens.of(context);
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final warningFg = isDark ? HiikoTokens.darkBackground : Colors.white;
            final dangerFg = isDark ? HiikoTokens.darkOnSos : Colors.white;
            final children = <Widget>[];
            if (snap.isBatterySaverBlocking && !batteryWarningDismissed) {
              children.add(
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    key: const ValueKey('gps-battery-warning-banner'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: tokens.statusWarning.withValues(
                        alpha: tokens.isSunMode ? 1.0 : 0.95,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.battery_alert,
                              color: warningFg,
                              size: 16,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                l10n.gpsHealthBatteryWarningTitle,
                                style: TextStyle(
                                  color: warningFg,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: l10n.close,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              visualDensity: VisualDensity.compact,
                              onPressed: onDismissBatteryWarning,
                              icon: Icon(
                                Icons.close,
                                color: warningFg.withValues(alpha: 0.85),
                                size: 16,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          l10n.gpsHealthBatteryWarningBody,
                          style: TextStyle(
                            color: warningFg,
                            fontSize: 11,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            style: TextButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: HiikoTokens.warning,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: onRequestIgnoreBatteryOptimizations,
                            child: Text(
                              l10n.gpsHealthFixBatteryButton,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            final isStalled =
                snap.issue == GpsHealthIssueKind.noLocation ||
                snap.issue == GpsHealthIssueKind.oldLocation ||
                snap.issue == GpsHealthIssueKind.duplicateLocation;

            if (snap.exhaustedAutoRecovery && isStalled) {
              children.add(
                _gpsHealthPill(
                  key: const ValueKey('gps-manual-recovery-banner'),
                  color: tokens.statusDanger,
                  foreground: dangerFg,
                  icon: Icons.gps_off,
                  text: l10n.gpsHealthManualRecoveryHint,
                ),
              );
            } else if (isStalled) {
              children.add(
                _gpsHealthPill(
                  key: const ValueKey('gps-stalled-banner'),
                  color: tokens.statusWarning,
                  foreground: warningFg,
                  icon: Icons.sync_problem,
                  text: l10n.gpsHealthOldLocationBanner(
                    snap.stalledSeconds ?? 30,
                  ),
                ),
              );
            } else if (snap.issue == GpsHealthIssueKind.accuracyExcursion) {
              children.add(
                _gpsHealthPill(
                  key: const ValueKey('gps-excursion-banner'),
                  color: tokens.statusWarning,
                  foreground: warningFg,
                  icon: Icons.signal_cellular_alt_1_bar,
                  text: l10n.gpsHealthExcursionBanner(
                    (snap.lastAccuracyM ?? 150).round(),
                  ),
                ),
              );
            }

            if (children.isEmpty) return const SizedBox.shrink();
            return Column(mainAxisSize: MainAxisSize.min, children: children);
          },
        ),
      ],
    );
  }

  Widget _gpsHealthPill({
    required Key key,
    required Color color,
    Color foreground = Colors.white,
    required IconData icon,
    required String text,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Container(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: foreground, size: 15),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                style: TextStyle(
                  color: foreground,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NavReturnToStartBanner extends StatelessWidget {
  const NavReturnToStartBanner({
    super.key,
    required this.l10n,
    required this.visibleListenable,
    required this.onKeepGoing,
    required this.onStopNow,
  });

  final AppLocalizations l10n;
  final ValueListenable<bool> visibleListenable;
  final VoidCallback onKeepGoing;
  final VoidCallback onStopNow;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: visibleListenable,
      builder: (context, visible, _) {
        if (!visible) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final tokens = OutdoorTokens.of(context);
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Container(
            key: const ValueKey('return-to-start-banner'),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: tokens.hairlineBorder,
                width: tokens.borderWidth,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.flag_circle_outlined,
                      size: 20,
                      color: tokens.statusInfo,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.returnToStartReminderTitle,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.returnToStartReminderBody,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: tokens.inkSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      key: const ValueKey('return-to-start-keep-going-btn'),
                      onPressed: onKeepGoing,
                      child: Text(l10n.returnToStartKeepGoingAction),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const ValueKey('return-to-start-stop-now-btn'),
                      onPressed: onStopNow,
                      child: Text(l10n.returnToStartStopNowAction),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class NavDriveAwayBanner extends StatelessWidget {
  const NavDriveAwayBanner({
    super.key,
    required this.l10n,
    required this.visibleListenable,
    required this.onDismiss,
    required this.onStopNow,
  });

  final AppLocalizations l10n;
  final ValueListenable<bool> visibleListenable;
  final VoidCallback onDismiss;
  final VoidCallback onStopNow;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: visibleListenable,
      builder: (context, visible, _) {
        if (!visible) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final tokens = OutdoorTokens.of(context);
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Container(
            key: const ValueKey('drive-away-reminder-banner'),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: tokens.hairlineBorder,
                width: tokens.borderWidth,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.directions_car_outlined,
                      size: 20,
                      color: tokens.statusWarning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.driveAwayReminderTitle,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.driveAwayReminderBody,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: tokens.inkSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    TextButton(
                      key: const ValueKey('drive-away-dismiss-btn'),
                      onPressed: onDismiss,
                      child: Text(l10n.close),
                    ),
                    FilledButton(
                      key: const ValueKey('drive-away-stop-btn'),
                      onPressed: onStopNow,
                      child: Text(l10n.returnToStartStopNowAction),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
