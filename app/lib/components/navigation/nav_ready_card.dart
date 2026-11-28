import 'package:flutter/material.dart';
import 'package:hiiko/components/trail/trail_photo_placeholder.dart';
import 'package:hiiko/components/trail/trail_thumbnail.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

/// Top bar for D01 pre-start state: round back button, single `"GPS bun"` /
/// `"GPS slab"` pill, and round layers button.
class NavReadyTopBar extends StatelessWidget {
  const NavReadyTopBar({
    super.key,
    required this.hasGoodGps,
    required this.onBack,
    required this.onLayers,
  });

  final bool hasGoodGps;
  final VoidCallback onBack;
  final VoidCallback onLayers;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dotColor = hasGoodGps ? tokens.statusSafe : tokens.statusWarning;
    final gpsLabel = hasGoodGps
        ? l10n.nav_ready_gps_good
        : l10n.nav_ready_gps_weak;

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _RoundTopButton(
              key: const ValueKey('nav-ready-back-btn'),
              tooltip: l10n.nav_exit_back,
              icon: Icons.chevron_left_rounded,
              iconSize: 26,
              onPressed: onBack,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Container(
                key: const ValueKey('nav-ready-gps-pill'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: tokens.surfaceCard,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: tokens.hairlineBorder,
                    width: tokens.borderWidth,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.34 : 0.1,
                      ),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: dotColor.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: dotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        gpsLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            _RoundTopButton(
              key: const ValueKey('nav-ready-layers-btn'),
              tooltip: l10n.nav_map_layers,
              icon: Icons.layers_outlined,
              iconSize: 21,
              onPressed: onLayers,
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundTopButton extends StatelessWidget {
  const _RoundTopButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.iconSize,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final double iconSize;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: tokens.surfaceCard,
      shape: CircleBorder(
        side: BorderSide(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      elevation: isDark ? 3 : 2,
      shadowColor: Colors.black.withValues(alpha: 0.14),
      child: SizedBox(
        width: 44,
        height: 44,
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          padding: EdgeInsets.zero,
          icon: Icon(icon, size: iconSize, color: tokens.inkPrimary),
        ),
      ),
    );
  }
}

/// Pre-start readiness bottom sheet (D01).
///
/// Single white rounded sheet with 2 zeroed counters (`0:00` / `0,0 km`),
/// trail summary card with 56x56 photo + chevron, real battery mint pill
/// (omitted when unknown), optional 1-line permissions note, and full-width
/// 56 px `"Start"` pill CTA.
class NavReadyCard extends StatelessWidget {
  const NavReadyCard({
    super.key,
    required this.trailName,
    required this.statsSummary,
    this.trail,
    this.unit = 'metric',
    this.gpsAccuracyM,
    this.batteryPercent,
    this.batteryHoursRemaining,
    this.availableOffline = false,
    this.showPermissionsPrompt = false,
    this.onRequestPermissions,
    this.onOpenTrail,
    required this.onStart,
    this.onDismiss,
  });

  final String trailName;
  final String statsSummary;
  final Trail? trail;
  final String unit;
  final int? gpsAccuracyM;
  final int? batteryPercent;
  final double? batteryHoursRemaining;
  final bool availableOffline;
  final bool showPermissionsPrompt;
  final VoidCallback? onRequestPermissions;
  final VoidCallback? onOpenTrail;
  final VoidCallback onStart;
  final VoidCallback? onDismiss;

  String _formatZeroDistance(AppLocalizations l10n) {
    final isImperial = unit == 'imperial' || unit == 'mi';
    final number = formatDecimal(
      0,
      maxDecimals: 1,
      fixedDecimals: true,
      locale: l10n.localeName,
    );
    return '$number ${isImperial ? 'mi' : 'km'}';
  }

  String _resolvedStatsLine(AppLocalizations l10n) {
    final t = trail;
    if (t != null) {
      final dur = trailDisplayDuration(t);
      final parts = <String>[
        if (t.distance > 0)
          formatDistance(t.distance, unit: unit, locale: l10n.localeName),
        if (t.elevationGain > 0)
          '↑ ${formatElevation(t.elevationGain, unit: unit)}',
        if (dur != null && dur > 0) formatDurationSeconds(dur),
      ];
      if (parts.isNotEmpty) return parts.join(' · ');
    }
    return statsSummary.trim();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final clampedBattery = batteryPercent?.clamp(0, 100);
    final int? roundedHours =
        (batteryHoursRemaining != null &&
            batteryHoursRemaining!.isFinite &&
            batteryHoursRemaining! >= 1)
        ? batteryHoursRemaining!.round()
        : null;
    final statsLine = _resolvedStatsLine(l10n);
    final mintBg = isDark ? tokens.surfaceElevated : HiikoTokens.mint;
    final batteryColor = clampedBattery == null
        ? tokens.inkPrimary
        : clampedBattery <= 15
        ? tokens.statusDanger
        : clampedBattery <= 30
        ? tokens.statusWarning
        : tokens.actionPrimary;

    return Semantics(
      container: true,
      child: Container(
        key: const ValueKey('nav-ready-card'),
        padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + bottomInset),
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(
              color: tokens.hairlineBorder,
              width: tokens.borderWidth,
            ),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.14),
              blurRadius: 18,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: tokens.hairlineBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: _ZeroMetricCell(
                    value: formatNavElapsed(Duration.zero),
                    label: l10n.nav_ready_stat_time,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _ZeroMetricCell(
                    value: _formatZeroDistance(l10n),
                    label: l10n.nav_ready_stat_distance,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Material(
              color: tokens.surfaceCard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
              ),
              child: InkWell(
                key: const ValueKey('nav-ready-trail-card'),
                borderRadius: BorderRadius.circular(16),
                onTap: onOpenTrail,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          width: 56,
                          height: 56,
                          child: trail != null
                              ? TrailThumbnail(trail: trail!, thumb: '200x0')
                              : const TrailPhotoPlaceholder(logoFraction: 0.45),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              trailName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: tokens.inkPrimary,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                                height: 1.25,
                              ),
                            ),
                            if (statsLine.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                statsLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tabularMetricStyle(
                                  (theme.textTheme.bodySmall ??
                                          const TextStyle())
                                      .copyWith(
                                        color: tokens.inkSecondary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: tokens.inkSecondary,
                        size: 22,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (clampedBattery != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const ValueKey('nav-ready-battery-pill'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: mintBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      clampedBattery <= 15
                          ? Icons.battery_alert_rounded
                          : Icons.battery_std_rounded,
                      size: 18,
                      color: batteryColor,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        roundedHours != null
                            ? l10n.nav_ready_battery_hours(
                                clampedBattery,
                                roundedHours,
                              )
                            : l10n.nav_ready_battery(clampedBattery),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tabularMetricStyle(
                          (theme.textTheme.labelLarge ?? const TextStyle())
                              .copyWith(
                                color: tokens.inkPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (showPermissionsPrompt && onRequestPermissions != null) ...[
              const SizedBox(height: 10),
              Row(
                key: const ValueKey('nav-ready-permissions-row'),
                children: [
                  Icon(
                    Icons.notifications_none_rounded,
                    size: 16,
                    color: tokens.inkSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.nav_ready_permissions_hint,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('nav-ready-permissions-btn'),
                    onPressed: onRequestPermissions,
                    style: TextButton.styleFrom(
                      foregroundColor: tokens.actionPrimary,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(48, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      l10n.nav_ready_permissions_allow,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('nav-ready-start-btn'),
              style: FilledButton.styleFrom(
                backgroundColor: tokens.actionPrimary,
                foregroundColor: tokens.onActionPrimary,
                minimumSize: const Size.fromHeight(56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
              ),
              onPressed: onStart,
              icon: const Icon(Icons.play_arrow_rounded, size: 22),
              label: Text(
                l10n.nav_ready_start,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ZeroMetricCell extends StatelessWidget {
  const _ZeroMetricCell({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: tabularMetricStyle(
              TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: tokens.inkPrimary,
                height: 1.1,
              ),
            ),
            maxLines: 1,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: tokens.inkSecondary,
            fontSize: 13,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
