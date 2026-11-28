import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:hiiko/components/trail/elevation_profile.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

/// Shows the active navigation hike menu bottom sheet (D02 „Meniul turei”).
///
/// Only rows with non-null callbacks are rendered. Tapping an action closes
/// the sheet before invoking its callback.
Future<void> showNavMenuSheet(
  BuildContext context, {
  bool isPaused = false,
  String? destinationName,
  String? etaLabel,
  double? currentAltitudeM,
  Trail? trail,
  ValueListenable<double?>? livePositionMeters,
  String? startLabel,
  String? endLabel,
  String? liveLocationValue,
  String? groupValue,
  String? alertsValue,
  String? layers3dValue,
  String? gpsDetailsValue,
  VoidCallback? onTogglePause,
  VoidCallback? onLiveLocation,
  VoidCallback? onGroup,
  VoidCallback? onAlerts,
  VoidCallback? onSwitchTrail,
  VoidCallback? onAddWaypoint,
  VoidCallback? onLayersAnd3d,
  VoidCallback? onGpsDetails,
}) {
  final tokens = OutdoorTokens.of(context);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: tokens.surfaceCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) {
      VoidCallback? wrap(VoidCallback? cb) {
        if (cb == null) return null;
        return () {
          Navigator.of(sheetCtx).pop();
          cb();
        };
      }

      return NavMenuSheet(
        isPaused: isPaused,
        destinationName: destinationName,
        etaLabel: etaLabel,
        currentAltitudeM: currentAltitudeM,
        trail: trail,
        livePositionMeters: livePositionMeters,
        startLabel: startLabel,
        endLabel: endLabel,
        liveLocationValue: liveLocationValue,
        groupValue: groupValue,
        alertsValue: alertsValue,
        layers3dValue: layers3dValue,
        gpsDetailsValue: gpsDetailsValue,
        onTogglePause: wrap(onTogglePause),
        onLiveLocation: wrap(onLiveLocation),
        onGroup: wrap(onGroup),
        onAlerts: wrap(onAlerts),
        onSwitchTrail: wrap(onSwitchTrail),
        onAddWaypoint: wrap(onAddWaypoint),
        onLayersAnd3d: wrap(onLayersAnd3d),
        onGpsDetails: wrap(onGpsDetails),
      );
    },
  );
}

/// Sheet body for D02 „Meniul turei”.
class NavMenuSheet extends StatelessWidget {
  const NavMenuSheet({
    super.key,
    this.isPaused = false,
    this.destinationName,
    this.etaLabel,
    this.currentAltitudeM,
    this.trail,
    this.livePositionMeters,
    this.startLabel,
    this.endLabel,
    this.liveLocationValue,
    this.groupValue,
    this.alertsValue,
    this.layers3dValue,
    this.gpsDetailsValue,
    this.onTogglePause,
    this.onLiveLocation,
    this.onGroup,
    this.onAlerts,
    this.onSwitchTrail,
    this.onAddWaypoint,
    this.onLayersAnd3d,
    this.onGpsDetails,
  });

  final bool isPaused;
  final String? destinationName;
  final String? etaLabel;
  final double? currentAltitudeM;
  final Trail? trail;
  final ValueListenable<double?>? livePositionMeters;
  final String? startLabel;
  final String? endLabel;
  final String? liveLocationValue;
  final String? groupValue;
  final String? alertsValue;
  final String? layers3dValue;
  final String? gpsDetailsValue;
  final VoidCallback? onTogglePause;
  final VoidCallback? onLiveLocation;
  final VoidCallback? onGroup;
  final VoidCallback? onAlerts;
  final VoidCallback? onSwitchTrail;
  final VoidCallback? onAddWaypoint;
  final VoidCallback? onLayersAnd3d;
  final VoidCallback? onGpsDetails;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final darkBtnBg = isDark ? tokens.inkPrimary : HiikoTokens.ink;
    final darkBtnFg = isDark ? tokens.canvas : Colors.white;

    final items = <_NavMenuItem>[
      if (onLiveLocation != null)
        _NavMenuItem(
          key: const ValueKey('nav-menu-live-location'),
          icon: Icons.location_on_outlined,
          title: l10n.nav_menu_live_location,
          value: liveLocationValue,
          onTap: onLiveLocation!,
        ),
      if (onGroup != null)
        _NavMenuItem(
          key: const ValueKey('nav-menu-group'),
          icon: Icons.group_outlined,
          title: l10n.nav_menu_group,
          value: groupValue,
          onTap: onGroup!,
        ),
      if (onAlerts != null)
        _NavMenuItem(
          key: const ValueKey('nav-menu-alerts'),
          icon: Icons.notifications_none_rounded,
          title: l10n.nav_menu_alerts,
          value: alertsValue,
          onTap: onAlerts!,
        ),
      if (onSwitchTrail != null)
        _NavMenuItem(
          key: const ValueKey('nav-menu-switch-trail'),
          icon: Icons.swap_horiz_rounded,
          title: l10n.nav_menu_switch_trail,
          onTap: onSwitchTrail!,
        ),
      if (onAddWaypoint != null)
        _NavMenuItem(
          key: const ValueKey('nav-menu-add-point'),
          icon: Icons.add_location_alt_outlined,
          title: l10n.nav_menu_add_point_label,
          onTap: onAddWaypoint!,
        ),
      if (onLayersAnd3d != null)
        _NavMenuItem(
          key: const ValueKey('nav-menu-layers-3d'),
          icon: Icons.layers_outlined,
          title: l10n.nav_menu_layers_3d,
          value: layers3dValue,
          onTap: onLayersAnd3d!,
        ),
      if (onGpsDetails != null)
        _NavMenuItem(
          key: const ValueKey('nav-menu-gps-details'),
          icon: Icons.gps_fixed_rounded,
          title: l10n.nav_menu_gps_details,
          value: gpsDetailsValue,
          onTap: onGpsDetails!,
        ),
    ];

    final hasHeaderCard =
        (destinationName ?? '').trim().isNotEmpty ||
        trail?.expand?.gpx != null ||
        currentAltitudeM != null;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: tokens.hairlineBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            if (hasHeaderCard) ...[
              _MenuProfileCard(
                destinationName: destinationName,
                etaLabel: etaLabel,
                currentAltitudeM: currentAltitudeM,
                trail: trail,
                livePositionMeters: livePositionMeters,
                startLabel: startLabel,
                endLabel: endLabel,
              ),
              const SizedBox(height: 8),
            ],
            for (var i = 0; i < items.length; i++) ...[
              _NavMenuRow(item: items[i]),
              if (i < items.length - 1)
                Divider(
                  height: 1,
                  thickness: 1,
                  color: tokens.hairlineBorder,
                ),
            ],
            if (onTogglePause != null) ...[
              const SizedBox(height: 14),
              FilledButton.icon(
                key: const ValueKey('nav-menu-pause-btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: darkBtnBg,
                  foregroundColor: darkBtnFg,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(26),
                  ),
                ),
                onPressed: onTogglePause,
                icon: Icon(
                  isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  size: 20,
                ),
                label: Text(
                  isPaused ? l10n.nav_pause_resume : l10n.nav_btn_pause,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MenuProfileCard extends StatelessWidget {
  const _MenuProfileCard({
    this.destinationName,
    this.etaLabel,
    this.currentAltitudeM,
    this.trail,
    this.livePositionMeters,
    this.startLabel,
    this.endLabel,
  });

  final String? destinationName;
  final String? etaLabel;
  final double? currentAltitudeM;
  final Trail? trail;
  final ValueListenable<double?>? livePositionMeters;
  final String? startLabel;
  final String? endLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final gpx = trail?.expand?.gpx;
    final dest = (destinationName ?? trail?.name ?? '').trim();
    final eta = (etaLabel ?? '').trim();
    final leftTitle = dest.isNotEmpty && eta.isNotEmpty
        ? l10n.nav_menu_to_dest(dest, eta)
        : (dest.isNotEmpty ? dest : l10n.nav_menu_title);
    final altText =
        currentAltitudeM != null && currentAltitudeM!.isFinite
        ? l10n.nav_menu_now_alt(formatElevation(currentAltitudeM))
        : null;

    return Container(
      key: const ValueKey('nav-menu-profile-card'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: isDark ? tokens.surfaceElevated : tokens.canvas,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  leftTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tabularMetricStyle(
                    theme.textTheme.titleSmall?.copyWith(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ) ??
                        TextStyle(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                  ),
                ),
              ),
              if (altText != null) ...[
                const SizedBox(width: 8),
                Text(
                  altText,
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
          if (gpx != null) ...[
            const SizedBox(height: 8),
            ElevationProfile(
              trail: trail,
              gpx: gpx,
              chartHeight: 58,
              enableLineTouch: false,
              compactTrailPage: true,
              livePositionMeters: livePositionMeters,
              splitLiveProgress: livePositionMeters != null,
            ),
          ],
          if ((startLabel ?? '').isNotEmpty || (endLabel ?? '').isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if ((startLabel ?? '').isNotEmpty)
                  Flexible(
                    child: Text(
                      startLabel!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                if ((endLabel ?? '').isNotEmpty)
                  Flexible(
                    child: Text(
                      endLabel!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _NavMenuItem {
  const _NavMenuItem({
    required this.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.value,
  });

  final Key key;
  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback onTap;
}

class _NavMenuRow extends StatelessWidget {
  const _NavMenuRow({required this.item});

  final _NavMenuItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final circleBg = isDark ? tokens.surfaceElevated : HiikoTokens.mint;
    final val = item.value?.trim() ?? '';

    return InkWell(
      key: item.key,
      onTap: item.onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: circleBg,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  item.icon,
                  size: 20,
                  color: tokens.actionPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              if (val.isNotEmpty) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: Text(
                    val,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: tabularMetricStyle(
                      (theme.textTheme.bodyMedium ?? const TextStyle())
                          .copyWith(
                            color: tokens.actionPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: isDark ? tokens.inkSecondary : HiikoTokens.textMuted,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
