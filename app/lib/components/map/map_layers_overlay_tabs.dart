import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hiiko/components/map/map_layers_style_cards.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

typedef MapLayersOverlayToggleCallback =
    void Function({
      required BuildContext context,
      required AppLocalizations l10n,
      required bool currentlyEnabled,
      required bool desiredEnabled,
      required int currentActiveOverlays,
      required Future<void> Function(bool) applyChange,
    });

/// Rich icon-tile toggle row matching `B04Straturi_canvas.png` (`Marcaje`,
/// `Pante peste 30°`, `Baze Salvamont`, satellite/extra overlays).
class LayerIconToggleRow extends StatelessWidget {
  const LayerIconToggleRow({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.iconTileColor,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.showDivider = true,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconTileColor;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final dividerColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: iconTileColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: Icon(icon, size: 20, color: iconColor),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 13,
                            color: muted,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Switch(value: value, onChanged: onChanged),
              ],
            ),
          ),
        ),
        if (showDivider) Divider(height: 1, color: dividerColor),
      ],
    );
  }
}

/// Overlay detail switches, secondary map styles, satellite layers, and legend
/// shown on the "Detalii" tab of [MapLayersSheet].
class MapLayersDetailsTab extends StatelessWidget {
  const MapLayersDetailsTab({
    super.key,
    required this.l10n,
    required this.theme,
    required this.tokens,
    required this.settings,
    required this.notifier,
    required this.ovMap,
    required this.activeOverlaysCount,
    required this.showTerrainSafetyLayers,
    required this.recentDates,
    required this.currentSatDate,
    required this.onOverlayToggle,
  });

  final AppLocalizations l10n;
  final ThemeData theme;
  final OutdoorTokens tokens;
  final dynamic settings;
  final LocalSettingsNotifier notifier;
  final Map<String, dynamic> ovMap;
  final int activeOverlaysCount;
  final bool showTerrainSafetyLayers;
  final List<String> recentDates;
  final String currentSatDate;
  final MapLayersOverlayToggleCallback onOverlayToggle;

  @override
  Widget build(BuildContext context) {
    final isDark = theme.brightness == Brightness.dark;
    final bool showSlope = settings.showAvalancheSlope as bool;
    final bool showShadows = settings.showSolarShadows as bool;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final mintBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;
    final forestFg = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final dangerBg = isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg;
    final dangerFg = isDark ? HiikoTokens.darkDangerText : HiikoTokens.sos;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          l10n.layers_other_maps,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: ink,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: BaseMapStyleCard(
                key: const ValueKey('layers-base-opentopomap'),
                styleKey: 'opentopomap',
                label: l10n.layers_base_topo,
                selected: settings.mapBaseStyle == 'opentopomap',
                isDark: isDark,
                onTap: () => unawaited(notifier.setMapBaseStyle('opentopomap')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: BaseMapStyleCard(
                key: const ValueKey('layers-base-sentinel2_cloudless'),
                styleKey: 'sentinel2_cloudless',
                label: l10n.layers_base_sentinel,
                selected: settings.mapBaseStyle == 'sentinel2_cloudless',
                isDark: isDark,
                onTap: () => unawaited(
                  notifier.setMapBaseStyle('sentinel2_cloudless'),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (showTerrainSafetyLayers) ...[
          LayerIconToggleRow(
            key: const ValueKey('layers-toggle-details-slope'),
            icon: Icons.warning_amber_rounded,
            iconColor: dangerFg,
            iconTileColor: dangerBg,
            title: l10n.layers_slope,
            subtitle: l10n.slope_avalanche_disclaimer,
            value: showSlope,
            onChanged: (v) => onOverlayToggle(
              context: context,
              l10n: l10n,
              currentlyEnabled: showSlope,
              desiredEnabled: v,
              currentActiveOverlays: activeOverlaysCount,
              applyChange: notifier.setShowAvalancheSlope,
            ),
          ),
          LayerIconToggleRow(
            key: const ValueKey('layers-toggle-solarShadows'),
            icon: Icons.wb_sunny_outlined,
            iconColor: forestFg,
            iconTileColor: mintBg,
            title: l10n.layers_sun_shadow,
            value: showShadows,
            onChanged: (v) => onOverlayToggle(
              context: context,
              l10n: l10n,
              currentlyEnabled: showShadows,
              desiredEnabled: v,
              currentActiveOverlays: activeOverlaysCount,
              applyChange: notifier.setShowSolarShadows,
            ),
          ),
        ],
        LayerIconToggleRow(
          key: const ValueKey('layers-toggle-weatherRadar'),
          icon: Icons.grain_rounded,
          iconColor: forestFg,
          iconTileColor: mintBg,
          title: l10n.layers_radar,
          value: ovMap['weatherRadar'] == true,
          onChanged: (v) => onOverlayToggle(
            context: context,
            l10n: l10n,
            currentlyEnabled: ovMap['weatherRadar'] == true,
            desiredEnabled: v,
            currentActiveOverlays: activeOverlaysCount,
            applyChange: (en) => notifier.toggleMapOverlay('weatherRadar', en),
          ),
        ),
        LayerIconToggleRow(
          key: const ValueKey('layers-toggle-snowCover'),
          icon: Icons.ac_unit_rounded,
          iconColor: forestFg,
          iconTileColor: mintBg,
          title: l10n.layers_snow,
          value: ovMap['snowCover'] == true,
          onChanged: (v) => onOverlayToggle(
            context: context,
            l10n: l10n,
            currentlyEnabled: ovMap['snowCover'] == true,
            desiredEnabled: v,
            currentActiveOverlays: activeOverlaysCount,
            applyChange: (en) => notifier.toggleMapOverlay('snowCover', en),
          ),
        ),
        LayerIconToggleRow(
          key: const ValueKey('layers-toggle-dailySatellite'),
          icon: Icons.satellite_alt_outlined,
          iconColor: forestFg,
          iconTileColor: mintBg,
          title: l10n.layers_daily_sat,
          value: ovMap['dailySatellite'] == true,
          onChanged: (v) => onOverlayToggle(
            context: context,
            l10n: l10n,
            currentlyEnabled: ovMap['dailySatellite'] == true,
            desiredEnabled: v,
            currentActiveOverlays: activeOverlaysCount,
            applyChange: (en) =>
                notifier.toggleMapOverlay('dailySatellite', en),
          ),
        ),
        if (ovMap['snowCover'] == true || ovMap['dailySatellite'] == true)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 8),
            child: DropdownButtonFormField<String>(
              initialValue:
                  currentSatDate == 'default' ||
                      recentDates.contains(currentSatDate)
                  ? currentSatDate
                  : 'default',
              decoration: InputDecoration(
                labelText: l10n.layers_sat_date_label,
                isDense: true,
              ),
              items: [
                DropdownMenuItem(
                  value: 'default',
                  child: Text(l10n.layers_sat_date),
                ),
                for (final d in recentDates)
                  DropdownMenuItem(value: d, child: Text(d)),
              ],
              onChanged: (val) {
                if (val != null) notifier.setSatellitePassDate(val);
              },
            ),
          ),
        LayerIconToggleRow(
          key: const ValueKey('layers-toggle-forestDisturbance'),
          icon: Icons.park_outlined,
          iconColor: dangerFg,
          iconTileColor: dangerBg,
          title: l10n.layers_forest_loss,
          value: ovMap['forestDisturbance'] == true,
          onChanged: (v) => onOverlayToggle(
            context: context,
            l10n: l10n,
            currentlyEnabled: ovMap['forestDisturbance'] == true,
            desiredEnabled: v,
            currentActiveOverlays: activeOverlaysCount,
            applyChange: (en) =>
                notifier.toggleMapOverlay('forestDisturbance', en),
          ),
        ),
        LayerIconToggleRow(
          key: const ValueKey('layers-toggle-trailView'),
          icon: Icons.alt_route_rounded,
          iconColor: forestFg,
          iconTileColor: mintBg,
          title: l10n.trailViewTitle,
          value: ovMap['trailView'] == true,
          showDivider: false,
          onChanged: (v) => unawaited(notifier.toggleMapOverlay('trailView', v)),
        ),
        const Divider(height: 16),
        Theme(
          data: theme.copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const ValueKey('map-layers-legend-tile'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(top: 6, bottom: 4),
            title: Text(
              l10n.mapLayersLegendTitle,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: ink,
              ),
            ),
            children: [
              Container(
                key: const ValueKey('map-layers-legend-content'),
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.surfaceCard,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: tokens.hairlineBorder,
                    width: tokens.borderWidth,
                  ),
                ),
                child: Wrap(
                  spacing: 14,
                  runSpacing: 10,
                  children: [
                    _LegendItem(
                      swatch: const _MarkingSignSwatch(
                        kind: _MarkingKind.stripe,
                        color: HiikoTokens.sos,
                      ),
                      label: l10n.layers_legend_stripe,
                    ),
                    _LegendItem(
                      swatch: const _MarkingSignSwatch(
                        kind: _MarkingKind.triangle,
                        color: HiikoTokens.info,
                      ),
                      label: l10n.layers_legend_triangle,
                    ),
                    _LegendItem(
                      swatch: const _MarkingSignSwatch(
                        kind: _MarkingKind.cross,
                        color: HiikoTokens.sos,
                      ),
                      label: l10n.layers_legend_cross,
                    ),
                    _LegendItem(
                      swatch: const _MarkingSignSwatch(
                        kind: _MarkingKind.dot,
                        color: HiikoTokens.info,
                      ),
                      label: l10n.layers_legend_dot,
                    ),
                    _LegendItem(
                      swatch: Icon(
                        Icons.terrain_rounded,
                        size: 18,
                        color: tokens.statusWarning,
                      ),
                      label: l10n.layers_legend_contours,
                    ),
                    _LegendItem(
                      swatch: Icon(
                        Icons.water_drop_rounded,
                        size: 18,
                        color: tokens.statusInfo,
                      ),
                      label: l10n.layers_legend_water,
                    ),
                    _LegendItem(
                      swatch: Icon(
                        Icons.medical_services_rounded,
                        size: 18,
                        color: tokens.statusDanger,
                      ),
                      label: l10n.layers_salvamont,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.swatch, required this.label});

  final Widget swatch;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        swatch,
        const SizedBox(width: 6),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: tokens.inkPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

enum _MarkingKind { stripe, triangle, cross, dot }

class _MarkingSignSwatch extends StatelessWidget {
  const _MarkingSignSwatch({required this.kind, required this.color});

  final _MarkingKind kind;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: HiikoTokens.ink, width: 1.2),
      ),
      child: CustomPaint(
        painter: _MarkingSignPainter(kind: kind, color: color),
      ),
    );
  }
}

class _MarkingSignPainter extends CustomPainter {
  const _MarkingSignPainter({required this.kind, required this.color});

  final _MarkingKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    switch (kind) {
      case _MarkingKind.stripe:
        canvas.drawRect(
          Rect.fromLTWH(
            size.width * 0.34,
            2,
            size.width * 0.32,
            size.height - 4,
          ),
          paint,
        );
      case _MarkingKind.triangle:
        final path = Path()
          ..moveTo(size.width * 0.5, 3)
          ..lineTo(size.width - 3, size.height - 3)
          ..lineTo(3, size.height - 3)
          ..close();
        canvas.drawPath(path, paint);
      case _MarkingKind.cross:
        canvas.drawRect(
          Rect.fromLTWH(
            size.width * 0.38,
            3,
            size.width * 0.24,
            size.height - 6,
          ),
          paint,
        );
        canvas.drawRect(
          Rect.fromLTWH(
            3,
            size.height * 0.38,
            size.width - 6,
            size.height * 0.24,
          ),
          paint,
        );
      case _MarkingKind.dot:
        canvas.drawCircle(
          Offset(size.width * 0.5, size.height * 0.5),
          size.width * 0.28,
          paint,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _MarkingSignPainter oldDelegate) {
    return oldDelegate.kind != kind || oldDelegate.color != color;
  }
}
