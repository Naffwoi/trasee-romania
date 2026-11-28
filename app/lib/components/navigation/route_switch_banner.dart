import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/alternate_route_detector.dart';

/// „Schimbă ruta” (T6 / DF-3 / RD4-4 D4). Same slot as the off-trail banner.
class RouteSwitchBanner extends StatelessWidget {
  const RouteSwitchBanner({
    super.key,
    required this.offer,
    required this.onAccept,
    required this.onKeep,
  });

  final RouteSwitchOffer offer;
  final VoidCallback onAccept;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final destination = offer.destinationName.isEmpty
        ? l10n.route_switch_destination_fallback
        : offer.destinationName;
    final km = NumberFormat('0.0', l10n.localeName);
    final body = offer.extraM < 0
        ? l10n.route_switch_body_shorter(km.format(-offer.extraM / 1000.0))
        : l10n.route_switch_body(
            km.format(offer.extraM / 1000.0),
            math.max(0, offer.extraMin),
          );
    return _BannerShell(
      key: const ValueKey('route-switch-banner'),
      icon: Icons.alt_route_rounded,
      title: l10n.route_switch_title(destination),
      body: body,
      primaryKey: const ValueKey('route-switch-accept'),
      primaryLabel: l10n.route_switch_accept,
      onPrimary: onAccept,
      secondaryKey: const ValueKey('route-switch-keep'),
      secondaryLabel: l10n.route_switch_keep,
      onSecondary: onKeep,
    );
  }
}

/// D4 „Schimbi traseul?” prompt shown when the hiker has moved onto an
/// alternate named trail leading to [destinationName].
class PathChangeBanner extends StatelessWidget {
  const PathChangeBanner({
    super.key,
    required this.trailName,
    required this.destinationName,
    required this.estimatedRemaining,
    required this.extraMinutes,
    required this.onAccept,
    required this.onKeep,
  });

  final String trailName;
  final String destinationName;
  final Duration estimatedRemaining;
  final int extraMinutes;
  final VoidCallback onAccept;
  final VoidCallback onKeep;

  static String _formatRemainingDuration(Duration duration) {
    final totalMinutes = math.max(1, duration.inMinutes);
    if (totalMinutes < 60) {
      return '$totalMinutes min';
    }
    final hours = totalMinutes ~/ 60;
    final remMinutes = totalMinutes % 60;
    if (remMinutes == 0) {
      return '$hours h';
    }
    return '$hours h $remMinutes min';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final resolvedTrail = trailName.trim().isEmpty
        ? l10n.route_switch_destination_fallback
        : trailName.trim();
    final resolvedDestination = destinationName.trim().isEmpty
        ? l10n.route_switch_destination_fallback
        : destinationName.trim();
    final durationLabel = _formatRemainingDuration(estimatedRemaining);
    final deltaLabel = extraMinutes > 0
        ? l10n.path_change_delta_plus(extraMinutes)
        : extraMinutes < 0
            ? l10n.path_change_delta_minus(-extraMinutes)
            : l10n.path_change_delta_same;

    return _BannerShell(
      key: const ValueKey('path-change-banner'),
      icon: Icons.alt_route_rounded,
      title: l10n.path_change_title,
      body: l10n.path_change_body(
        resolvedTrail,
        resolvedDestination,
        durationLabel,
        deltaLabel,
      ),
      primaryKey: const ValueKey('path-change-accept'),
      primaryLabel: l10n.route_switch_accept,
      onPrimary: onAccept,
      secondaryKey: const ValueKey('path-change-keep'),
      secondaryLabel: l10n.route_switch_keep,
      onSecondary: onKeep,
    );
  }
}

/// Offline variant: no route can be computed, only „stop the alerts?”.
class RouteSwitchOfflineBanner extends StatelessWidget {
  const RouteSwitchOfflineBanner({
    super.key,
    required this.offer,
    required this.onStopAlerts,
    required this.onKeepAlerts,
  });

  final RouteSwitchOfflineOffer offer;
  final VoidCallback onStopAlerts;
  final VoidCallback onKeepAlerts;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final destination = offer.destinationName.isEmpty
        ? l10n.route_switch_destination_fallback
        : offer.destinationName;
    return _BannerShell(
      key: const ValueKey('route-switch-offline-banner'),
      icon: Icons.alt_route_rounded,
      title: l10n.route_switch_offline(destination),
      body: null,
      primaryKey: const ValueKey('route-switch-offline-yes'),
      primaryLabel: l10n.route_switch_offline_yes,
      onPrimary: onStopAlerts,
      secondaryKey: const ValueKey('route-switch-offline-no'),
      secondaryLabel: l10n.route_switch_offline_no,
      onSecondary: onKeepAlerts,
    );
  }
}

class _BannerShell extends StatelessWidget {
  const _BannerShell({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.primaryKey,
    required this.primaryLabel,
    required this.onPrimary,
    required this.secondaryKey,
    required this.secondaryLabel,
    required this.onSecondary,
  });

  final IconData icon;
  final String title;
  final String? body;
  final Key primaryKey;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final Key secondaryKey;
  final String secondaryLabel;
  final VoidCallback onSecondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final iconBg = isDark
        ? tokens.actionPrimary.withValues(alpha: 0.18)
        : HiikoTokens.mint;

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: tokens.actionPrimary.withValues(
              alpha: tokens.isSunMode ? 1.0 : 0.38,
            ),
            width: tokens.borderWidth,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.12),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, color: tokens.actionPrimary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (body != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          body!,
                          style: tabularMetricStyle(
                            theme.textTheme.bodySmall?.copyWith(
                                  color: tokens.inkSecondary,
                                  fontWeight: FontWeight.w600,
                                ) ??
                                TextStyle(
                                  color: tokens.inkSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: secondaryKey,
                  onPressed: onSecondary,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.inkPrimary,
                    side: BorderSide(
                      color: tokens.hairlineBorder,
                      width: tokens.borderWidth,
                    ),
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    secondaryLabel,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                FilledButton(
                  key: primaryKey,
                  onPressed: onPrimary,
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.actionPrimary,
                    foregroundColor: tokens.onActionPrimary,
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    primaryLabel,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
