import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/map/map_layers_overlay_tabs.dart';
import 'package:hiiko/components/map/map_layers_style_cards.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_3d_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/map/raster_layer_composer.dart';

Future<void> showMapLayersSheet(
  BuildContext context, {
  bool showTerrainSafetyLayers = false,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: isDark ? HiikoTokens.darkSurface : Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => MapLayersSheet(
      showTerrainSafetyLayers: showTerrainSafetyLayers,
    ),
  );
}

enum _LayersTab { map, details }

class MapLayersSheet extends ConsumerStatefulWidget {
  const MapLayersSheet({
    super.key,
    this.showTerrainSafetyLayers = false,
  });

  /// Maximum simultaneous active overlays above the base style (`DI-8`).
  static const int maxActiveOverlays = RasterLayerComposer.maxActiveOverlays;

  /// Enables slope (>30°) and solar-shadow overlays, which are wired to
  /// navigation's DEM terrain pipeline and hidden outside navigation.
  final bool showTerrainSafetyLayers;

  @override
  ConsumerState<MapLayersSheet> createState() => _MapLayersSheetState();
}

class _MapLayersSheetState extends ConsumerState<MapLayersSheet> {
  _LayersTab _selectedTab = _LayersTab.map;

  void _handleOverlayToggle({
    required BuildContext context,
    required AppLocalizations l10n,
    required bool currentlyEnabled,
    required bool desiredEnabled,
    required int currentActiveOverlays,
    required Future<void> Function(bool) applyChange,
  }) {
    if (desiredEnabled == currentlyEnabled) return;
    if (desiredEnabled &&
        currentActiveOverlays >= MapLayersSheet.maxActiveOverlays) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              l10n.mapLayersMaxOverlaysToast(MapLayersSheet.maxActiveOverlays),
            ),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
      return;
    }
    unawaited(applyChange(desiredEnabled));
  }

  bool _safeIs3d() {
    try {
      return ref.watch(map3dProvider);
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final settings = ref.watch(localSettingsProvider);
    final notifier = ref.read(localSettingsProvider.notifier);
    final ovMap = decodeMapOverlaysJson(settings.mapOverlaysJson);
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final closeBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage;
    final is3d = _safeIs3d();

    final activeOverlaysCount = countActiveMapOverlays(
      overlaysMap: ovMap,
      showAvalancheSlope:
          widget.showTerrainSafetyLayers && settings.showAvalancheSlope,
      showSolarShadows:
          widget.showTerrainSafetyLayers && settings.showSolarShadows,
    );

    final recentDates = List<String>.generate(
      7,
      (i) => DateTime.now()
          .toUtc()
          .subtract(Duration(days: i + 2))
          .toIso8601String()
          .substring(0, 10),
    );
    final currentSatDate = (ovMap['satelliteDate'] as String?) ?? 'default';

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: isDark
                      ? HiikoTokens.darkBorder
                      : HiikoTokens.borderStrong,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.layers_title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                ),
                Tooltip(
                  message: l10n.close,
                  excludeFromSemantics: true,
                  child: Semantics(
                    button: true,
                    label: l10n.close,
                    excludeSemantics: true,
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.of(context).pop(),
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Center(
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: closeBg,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.close_rounded,
                                size: 20,
                                color: ink,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _LayersSegmentedBar(
              selected: _selectedTab,
              mapLabel: l10n.layers_tab_map,
              detailsLabel: l10n.layers_tab_details,
              onSelect: (tab) => setState(() => _selectedTab = tab),
            ),
            const SizedBox(height: 16),
            switch (_selectedTab) {
              _LayersTab.map => _buildMapTab(
                context: context,
                l10n: l10n,
                selectedKey: settings.mapBaseStyle,
                is3d: is3d,
                isDark: isDark,
                settings: settings,
                notifier: notifier,
                ovMap: ovMap,
                activeOverlaysCount: activeOverlaysCount,
              ),
              _LayersTab.details => MapLayersDetailsTab(
                l10n: l10n,
                theme: theme,
                tokens: tokens,
                settings: settings,
                notifier: notifier,
                ovMap: ovMap,
                activeOverlaysCount: activeOverlaysCount,
                showTerrainSafetyLayers: widget.showTerrainSafetyLayers,
                recentDates: recentDates,
                currentSatDate: currentSatDate,
                onOverlayToggle: _handleOverlayToggle,
              ),
            },
          ],
        ),
      ),
    );
  }

  Widget _buildMapTab({
    required BuildContext context,
    required AppLocalizations l10n,
    required String selectedKey,
    required bool is3d,
    required bool isDark,
    required dynamic settings,
    required LocalSettingsNotifier notifier,
    required Map<String, dynamic> ovMap,
    required int activeOverlaysCount,
  }) {
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final mintBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;
    final forestFg = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final dangerBg = isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg;
    final dangerFg = isDark ? HiikoTokens.darkDangerText : HiikoTokens.sos;
    final bool showSalvamont = settings.showSalvamontLayer as bool;
    final bool showSlope = settings.showAvalancheSlope as bool;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: BaseMapStyleCard(
                key: const ValueKey('layers-base-default'),
                styleKey: 'default',
                label: 'Topo',
                selected: selectedKey == 'default' && !is3d,
                isDark: isDark,
                onTap: () {
                  unawaited(notifier.setMapBaseStyle('default'));
                  if (is3d) ref.read(map3dProvider.notifier).toggle();
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: BaseMapStyleCard(
                key: const ValueKey('layers-base-esri_satellite'),
                styleKey: 'esri_satellite',
                label: l10n.layers_base_satellite,
                selected: selectedKey == 'esri_satellite' && !is3d,
                isDark: isDark,
                onTap: () {
                  unawaited(notifier.setMapBaseStyle('esri_satellite'));
                  if (is3d) ref.read(map3dProvider.notifier).toggle();
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: BaseMapStyleCard(
                key: const ValueKey('layers-base-terrain-3d'),
                styleKey: 'terrain_3d',
                label: l10n.layers_base_terrain,
                badgeText: l10n.map_3d,
                selected: is3d,
                isDark: isDark,
                onTap: () => ref.read(map3dProvider.notifier).toggle(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          l10n.layers_section_on_map,
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w800,
            color: ink,
          ),
        ),
        const SizedBox(height: 6),
        LayerIconToggleRow(
          key: const ValueKey('layers-toggle-waymarkedHiking'),
          icon: Icons.flag_outlined,
          iconColor: forestFg,
          iconTileColor: mintBg,
          title: l10n.layers_waymarks_short,
          subtitle: l10n.layers_waymarks_subtitle,
          value: ovMap['waymarkedHiking'] == true,
          onChanged: (v) => _handleOverlayToggle(
            context: context,
            l10n: l10n,
            currentlyEnabled: ovMap['waymarkedHiking'] == true,
            desiredEnabled: v,
            currentActiveOverlays: activeOverlaysCount,
            applyChange: (en) =>
                notifier.toggleMapOverlay('waymarkedHiking', en),
          ),
        ),
        if (widget.showTerrainSafetyLayers)
          LayerIconToggleRow(
            key: const ValueKey('layers-toggle-slope'),
            icon: Icons.warning_amber_rounded,
            iconColor: dangerFg,
            iconTileColor: dangerBg,
            title: l10n.layers_slope,
            subtitle: l10n.slope_avalanche_disclaimer,
            value: showSlope,
            onChanged: (v) => _handleOverlayToggle(
              context: context,
              l10n: l10n,
              currentlyEnabled: showSlope,
              desiredEnabled: v,
              currentActiveOverlays: activeOverlaysCount,
              applyChange: notifier.setShowAvalancheSlope,
            ),
          ),
        LayerIconToggleRow(
          key: const ValueKey('layers-toggle-salvamont'),
          icon: Icons.medical_services_outlined,
          iconColor: dangerFg,
          iconTileColor: dangerBg,
          title: l10n.layers_salvamont,
          subtitle: l10n.layers_salvamont_subtitle,
          value: showSalvamont,
          onChanged: notifier.setShowSalvamontLayer,
        ),
        LayerIconToggleRow(
          key: const ValueKey('layers-toggle-fieldPhotos'),
          icon: Icons.photo_camera_outlined,
          iconColor: forestFg,
          iconTileColor: mintBg,
          title: l10n.layers_field_photos,
          subtitle: l10n.layers_field_photos_subtitle,
          value: ovMap['fieldPhotos'] == true,
          showDivider: false,
          onChanged: (v) =>
              unawaited(notifier.toggleMapOverlay('fieldPhotos', v)),
        ),
      ],
    );
  }
}

class _LayersSegmentedBar extends StatelessWidget {
  const _LayersSegmentedBar({
    required this.selected,
    required this.mapLabel,
    required this.detailsLabel,
    required this.onSelect,
  });

  final _LayersTab selected;
  final String mapLabel;
  final String detailsLabel;
  final ValueChanged<_LayersTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final trackBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.sage;
    final pillColor = isDark ? HiikoTokens.darkSurface : Colors.white;
    final activeTextColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final inactiveTextColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;

    final tabs = <(_LayersTab, String, ValueKey<String>)>[
      (_LayersTab.map, mapLabel, const ValueKey('layers-tab-map')),
      (_LayersTab.details, detailsLabel, const ValueKey('layers-tab-details')),
    ];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          for (final (tab, label, key) in tabs)
            Expanded(
              child: Semantics(
                button: true,
                selected: selected == tab,
                child: Material(
                  key: key,
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => onSelect(tab),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 42),
                      decoration: BoxDecoration(
                        color: selected == tab
                            ? pillColor
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: selected == tab
                            ? [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.08),
                                  blurRadius: 6,
                                  offset: const Offset(0, 1),
                                ),
                              ]
                            : null,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      child: Center(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: selected == tab
                                ? activeTextColor
                                : inactiveTextColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
