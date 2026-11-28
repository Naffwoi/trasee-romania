import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/explore_quick_chips.dart';
import 'package:hiiko/components/map/glass_map_button.dart';
import 'package:hiiko/components/map/map_filters_sheet.dart';
import 'package:hiiko/components/map/map_layers_sheet.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/group_session_provider.dart'
    show openGlobalGroupSheet;
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/map_style_sources_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/map/romania_bounds.dart';
import 'package:hiiko/util/map/search_region_gate.dart';

/// Coordinates viewport cluster/list search and connectivity recovery for
/// [MapScreen].
class MapViewportSearchCoordinator {
  ml.LngLatBounds? lastSearchedBounds;
  double? lastSearchedZoom;

  void reset() {
    lastSearchedBounds = null;
    lastSearchedZoom = null;
  }

  ({double lat, double lon})? currentNearestTarget({
    required ml.Geographic? resolvedGpsCenter,
    required ml.MapController? controller,
  }) {
    if (resolvedGpsCenter != null &&
        isInsideRomania(resolvedGpsCenter.lat, resolvedGpsCenter.lon)) {
      return (lat: resolvedGpsCenter.lat, lon: resolvedGpsCenter.lon);
    }
    // No GPS fix yet: "nearest" is relative to the map centre (DD-1.5).
    try {
      final center = controller?.getCamera().center;
      if (center != null) return (lat: center.lat, lon: center.lon);
    } catch (_) {
      // Camera not ready yet.
    }
    return null;
  }

  void triggerSheetSearch({
    required WidgetRef ref,
    required ml.LngLatBounds bounds,
    required ml.Geographic? resolvedGpsCenter,
    required ml.MapController? controller,
  }) {
    final notifier = ref.read(
      mapTrailSearchProvider(authorId: null, filterId: 'map').notifier,
    );
    notifier.setNearestTo(
      currentNearestTarget(
        resolvedGpsCenter: resolvedGpsCenter,
        controller: controller,
      ),
    );
    notifier.searchInBounds(bounds);
  }

  void searchVisibleRegion({
    required bool isMounted,
    required WidgetRef ref,
    required ml.MapController? controller,
    required ml.Geographic? resolvedGpsCenter,
    required bool isSheetOpen,
    bool force = false,
  }) {
    if (!isMounted || controller == null) return;
    final bounds = controller.getVisibleRegion();
    final zoom = controller.getCamera().zoom;
    final prevBounds = lastSearchedBounds;
    final prevZoom = lastSearchedZoom;
    if (!force &&
        prevBounds != null &&
        prevZoom != null &&
        isSameSearchRegion(
          lastWest: prevBounds.longitudeWest,
          lastSouth: prevBounds.latitudeSouth,
          lastEast: prevBounds.longitudeEast,
          lastNorth: prevBounds.latitudeNorth,
          lastZoom: prevZoom,
          west: bounds.longitudeWest,
          south: bounds.latitudeSouth,
          east: bounds.longitudeEast,
          north: bounds.latitudeNorth,
          zoom: zoom,
        )) {
      return;
    }
    lastSearchedBounds = bounds;
    lastSearchedZoom = zoom;
    ref
        .read(
          mapClusterSearchProvider(authorId: null, filterId: 'map').notifier,
        )
        .searchInBounds(bounds, zoom);
    if (isSheetOpen) {
      triggerSheetSearch(
        ref: ref,
        bounds: bounds,
        resolvedGpsCenter: resolvedGpsCenter,
        controller: controller,
      );
    }
  }

  /// Refreshes any map-style sources that failed while offline and re-runs
  /// the visible-region trail/cluster search once connectivity returns.
  void onConnectivityRestored({
    required bool isMounted,
    required WidgetRef ref,
    required ml.MapController? controller,
    required ml.Geographic? resolvedGpsCenter,
    required bool isSheetOpen,
  }) {
    if (!ref.read(mapStyleSourcesProvider).hasValue) {
      ref.invalidate(mapStyleSourcesProvider);
      ref.invalidate(mapStyleJsonProvider);
    }
    reset();
    searchVisibleRegion(
      isMounted: isMounted,
      ref: ref,
      controller: controller,
      resolvedGpsCenter: resolvedGpsCenter,
      isSheetOpen: isSheetOpen,
      force: true,
    );
  }

  /// Re-probes connectivity, and if it's back, restores live map sources and
  /// re-runs the visible-bounds search without unmounting the map.
  Future<void> retryOnline({
    required bool Function() isMounted,
    required WidgetRef ref,
    required ml.MapController? controller,
    required ml.Geographic? resolvedGpsCenter,
    required bool isSheetOpen,
  }) async {
    final online = await ref.read(onlineStatusProvider.notifier).refresh();
    if (!online || !isMounted()) return;
    onConnectivityRestored(
      isMounted: isMounted(),
      ref: ref,
      controller: controller,
      resolvedGpsCenter: resolvedGpsCenter,
      isSheetOpen: isSheetOpen,
    );
  }
}

/// Returns whether at least one offline region package is downloaded locally.
bool safeHasDownloadedMap(WidgetRef ref) {
  try {
    final regions = ref.watch(regionListNotifierProvider);
    return regions.any(
      (RegionEntity r) =>
          r.vectorPackage.target?.status == PackageStatus.downloaded,
    );
  } catch (_) {
    return false;
  }
}

/// Reads locally saved trails without throwing in bare widget tests.
List<Trail> safeLocalTrails(WidgetRef ref) {
  try {
    return ref.watch(trailLibraryProvider);
  } catch (_) {
    return const <Trail>[];
  }
}

/// Counts how many filter fields in [current] differ from [defaultFilter].
int countActiveMapFilters(TrailFilter current, TrailFilter defaultFilter) {
  int count = 0;
  if (current.category.isNotEmpty) count++;
  if (current.tags.isNotEmpty) count++;
  if (current.difficulty.length != defaultFilter.difficulty.length ||
      !current.difficulty.every(defaultFilter.difficulty.contains)) {
    count++;
  }
  if (current.author != null) count++;
  if (current.public != defaultFilter.public) count++;
  if (current.private != defaultFilter.private) count++;
  if (current.shared != defaultFilter.shared) count++;
  if (current.liked != defaultFilter.liked) count++;
  if (current.trainAccessible != defaultFilter.trainAccessible) count++;
  count += current.isLoop ? 1 : 0;
  if (current.offlineOnly != defaultFilter.offlineOnly) count++;
  if (current.durationMax != defaultFilter.durationMax) count++;
  if (current.distanceMin > 0) count++;
  if (current.distanceMax < current.distanceLimit) count++;
  if (current.elevationGainMin > 0) count++;
  if (current.elevationGainMax < current.elevationGainLimit) count++;
  if (current.elevationLossMin > 0) count++;
  if (current.elevationLossMax < current.elevationLossLimit) count++;
  if (current.startDate != null) count++;
  if (current.endDate != null) count++;
  return count;
}

/// Builds the top scrim and search/filters/chips overlay widgets for
/// [MapScreen]'s root [Stack].
List<Widget> buildMapSearchAndFiltersOverlays({
  required BuildContext context,
  required WidgetRef ref,
  required double topInset,
  required ValueNotifier<bool> mapCovered,
  required int activeFilterCount,
  required bool isOnline,
  required bool hasDownloadedMap,
  required String? activeGroupCode,
  required TrailSearchResult? selectedTrail,
  required VoidCallback onRetryOnline,
}) {
  final theme = Theme.of(context);
  final isDark = theme.brightness == Brightness.dark;
  return [
    ValueListenableBuilder<bool>(
      valueListenable: mapCovered,
      builder: (context, covered, _) {
        if (covered) {
          return Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topInset + 124,
            child: ColoredBox(
              color: isDark ? HiikoTokens.darkSurface : Colors.white,
            ),
          );
        }
        return Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: topInset + 16,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    theme.colorScheme.surface.withValues(alpha: 0.72),
                    theme.colorScheme.surface.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
    SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ValueListenableBuilder<bool>(
          valueListenable: mapCovered,
          builder: (context, covered, _) => MapSearchAndFiltersBar(
            listMode: covered,
            activeFilterCount: activeFilterCount,
            isOnline: isOnline,
            hasDownloadedMap: hasDownloadedMap,
            activeGroupCode: activeGroupCode,
            onRetryOnline: onRetryOnline,
            onOpenActiveGroup: () => openGlobalGroupSheet(
              context,
              ref,
              trailId: selectedTrail?.id,
              trailName: selectedTrail?.name,
            ),
          ),
        ),
      ),
    ),
  ];
}

/// Top search pill, circular Straturi/Filtre button, quick chips, offline
/// banner, and active group pill displayed over [MapScreen].
class MapSearchAndFiltersBar extends StatelessWidget {
  const MapSearchAndFiltersBar({
    super.key,
    required this.listMode,
    required this.activeFilterCount,
    required this.isOnline,
    required this.hasDownloadedMap,
    required this.activeGroupCode,
    required this.onRetryOnline,
    required this.onOpenActiveGroup,
  });

  final bool listMode;
  final int activeFilterCount;
  final bool isOnline;
  final bool hasDownloadedMap;
  final String? activeGroupCode;
  final VoidCallback onRetryOnline;
  final VoidCallback onOpenActiveGroup;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hintColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;

    final Widget searchPillContent = Semantics(
      button: true,
      label: l10n.explore_search_a11y,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => context.push('/search'),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Icon(
                    Icons.search,
                    size: 20,
                    color: isDark ? HiikoTokens.darkInk : HiikoTokens.ink,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.explore_search_hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: hintColor,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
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

    final Widget searchPill = listMode
        ? Material(
            key: const ValueKey('map-top-search-pill'),
            color: isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(
                color: isDark ? HiikoTokens.darkBorder : HiikoTokens.border,
              ),
            ),
            child: searchPillContent,
          )
        : GlassMapSurface(
            key: const ValueKey('map-top-search-pill'),
            borderRadius: BorderRadius.circular(24),
            child: searchPillContent,
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: searchPill),
              const SizedBox(width: 10),
              if (listMode)
                _ListFilterButton(
                  activeFilterCount: activeFilterCount,
                  isDark: isDark,
                  tooltip: l10n.explore_filters_a11y,
                  onPressed: () => showMapFiltersSheet(context),
                )
              else
                GlassMapButton(
                  key: const ValueKey('map-screen-layers-btn'),
                  tooltip: l10n.map_tooltip_layers,
                  semanticsLabel: l10n.map_layers_a11y,
                  circular: true,
                  size: 48,
                  onPressed: () => showMapLayersSheet(context),
                  child: Icon(
                    Icons.layers_outlined,
                    size: 22,
                    color: isDark ? HiikoTokens.darkInk : HiikoTokens.ink,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          ExploreQuickChips(onOpenFilters: () => showMapFiltersSheet(context)),
          if (!isOnline && !listMode) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 64),
              child: Material(
                key: const ValueKey('map-offline-banner'),
                color: theme.colorScheme.surface,
                elevation: 3,
                shadowColor: Colors.black26,
                shape: const StadiumBorder(),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: onRetryOnline,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FaIcon(
                          FontAwesomeIcons.linkSlash,
                          size: 12,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            hasDownloadedMap
                                ? l10n.offlineMapBannerUsingPhone
                                : l10n.offlineMapBannerNoSignal,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Semantics(
                          button: true,
                          label: l10n.offline_try_again,
                          child: Icon(
                            Icons.refresh,
                            size: 15,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (activeGroupCode != null && !listMode) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 64),
              child: Material(
                key: const ValueKey('map-active-group-pill'),
                color: theme.colorScheme.surface,
                elevation: 3,
                shadowColor: Colors.black26,
                shape: const StadiumBorder(),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: onOpenActiveGroup,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: HiikoTokens.forest,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            l10n.group_active_pill(activeGroupCode!),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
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
          ],
        ],
      ),
    );
  }
}

class _ListFilterButton extends StatelessWidget {
  const _ListFilterButton({
    required this.activeFilterCount,
    required this.isDark,
    required this.tooltip,
    required this.onPressed,
  });

  final int activeFilterCount;
  final bool isDark;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? HiikoTokens.darkSurfaceElevated : Colors.white;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final fg = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Tooltip(
          message: tooltip,
          excludeFromSemantics: true,
          child: Semantics(
            button: true,
            label: tooltip,
            excludeSemantics: true,
            child: Material(
              key: const ValueKey('map-top-filter-btn'),
              color: bg,
              shape: CircleBorder(side: BorderSide(color: border, width: 1)),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onPressed,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: FaIcon(
                      FontAwesomeIcons.sliders,
                      size: 16,
                      color: fg,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (activeFilterCount > 0)
          Positioned(
            top: -2,
            right: -2,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: HiikoTokens.forest,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isDark ? HiikoTokens.darkSurface : Colors.white,
                    width: 1.5,
                  ),
                ),
                child: Text(
                  '$activeFilterCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
