import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/components/navigation/nav_sheet_metrics.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Map-level hikers pill displayed beneath `NavBanner` when `count > 0`
/// (DD-3.14; hidden at 0).
class NavHikersOnTrailPill extends StatelessWidget {
  const NavHikersOnTrailPill({
    super.key,
    required this.activeHikersListenable,
  });

  final ValueListenable<int?> activeHikersListenable;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    return ValueListenableBuilder<int?>(
      valueListenable: activeHikersListenable,
      builder: (context, activeCount, _) {
        if (activeCount == null || activeCount <= 0) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              key: const ValueKey('nav-hikers-on-trail-pill'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: tokens.surfaceCard.withValues(
                  alpha: tokens.isSunMode ? 1.0 : 0.95,
                ),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: tokens.statusSafe,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      l10n.nav_hikers_on_trail(activeCount),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class NavPinHighlightAction extends StatelessWidget {
  const NavPinHighlightAction({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: SizedBox(
        width: double.infinity,
        height: 48,
        child: Material(
          color: tokens.canvas,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: tokens.hairlineBorder,
              width: tokens.borderWidth,
            ),
          ),
          child: InkWell(
            key: const ValueKey('nav-pin-highlight-btn'),
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.add_location_alt_outlined,
                    size: 16,
                    color: tokens.actionPrimary,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: tokens.inkPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Expanded 4-tool row inside `NavStatsSheet` (DD-3.14):
/// Pause (`nav-pause-btn`), Elevation (`nav-elevation-btn`), Map layers
/// (`nav-map-layers-btn`), and Peak Finder (`nav-peak-finder-btn`).
class NavExpandedToolsRow extends ConsumerWidget {
  const NavExpandedToolsRow({
    super.key,
    required this.statsProviderInstance,
    required this.showingElevation,
    required this.onTogglePause,
    required this.onToggleElevation,
    required this.onOpenMapLayers,
    required this.onOpenPeakFinder,
  });

  final NavigationStatsNotifierProvider statsProviderInstance;
  final bool showingElevation;
  final VoidCallback? onTogglePause;
  final VoidCallback? onToggleElevation;
  final VoidCallback? onOpenMapLayers;
  final VoidCallback? onOpenPeakFinder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isPaused = ref.watch(statsProviderInstance.select((s) => s.isPaused));
    final tinyLine = navExpandedToolsLabelLineHeight(
      theme.textTheme,
      MediaQuery.textScalerOf(context),
    );
    final tileHeight = 36.0 + tinyLine;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: NavToolTile(
              key: const ValueKey('nav-pause-btn'),
              height: tileHeight,
              iconBuilder: (fg) => FaIcon(
                isPaused ? FontAwesomeIcons.play : FontAwesomeIcons.pause,
                size: 15,
                color: fg,
              ),
              label: isPaused ? l10n.resume : l10n.pause,
              active: isPaused,
              onTap: onTogglePause,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: NavToolTile(
              key: const ValueKey('nav-elevation-btn'),
              height: tileHeight,
              iconBuilder: (fg) => FaIcon(
                showingElevation
                    ? FontAwesomeIcons.chartSimple
                    : FontAwesomeIcons.chartArea,
                size: 15,
                color: fg,
              ),
              label: l10n.elevation_profile,
              active: showingElevation,
              onTap: onToggleElevation,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: NavToolTile(
              key: const ValueKey('nav-map-layers-btn'),
              height: tileHeight,
              iconBuilder: (fg) =>
                  FaIcon(FontAwesomeIcons.layerGroup, size: 15, color: fg),
              label: l10n.nav_map_layers,
              active: false,
              onTap: onOpenMapLayers,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: NavToolTile(
              key: const ValueKey('nav-peak-finder-btn'),
              height: tileHeight,
              iconBuilder: (fg) =>
                  Icon(Icons.landscape_outlined, size: 17, color: fg),
              label: l10n.nav_peak_finder,
              active: false,
              onTap: onOpenPeakFinder,
            ),
          ),
        ],
      ),
    );
  }
}

class NavToolTile extends StatelessWidget {
  const NavToolTile({
    super.key,
    required this.height,
    required this.iconBuilder,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final double height;
  final Widget Function(Color fg) iconBuilder;
  final String label;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final fg = active ? tokens.onActionPrimary : tokens.inkPrimary;
    final bg = active ? tokens.actionPrimary : tokens.canvas;

    return SizedBox(
      height: height,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: active ? tokens.actionPrimary : tokens.hairlineBorder,
            width: tokens.borderWidth,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                iconBuilder(fg),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
