import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/async_loader.dart';
import 'package:hiiko/components/base/hiiko_layout.dart';
import 'package:hiiko/components/trail/trail_photo_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/map/map_screen_tap_handler.dart';

/// Animates the trails bottom sheet back to [sheetMediumSize] and resets its
/// scroll offset.
void openMapSheetToMedium({
  required DraggableScrollableController sheetController,
  required ScrollController? scrollController,
  required double sheetMediumSize,
}) {
  if (scrollController?.hasClients == true) {
    scrollController!.jumpTo(0);
  }
  if (sheetController.isAttached) {
    sheetController.animateTo(
      sheetMediumSize,
      curve: Curves.easeOut,
      duration: const Duration(milliseconds: 300),
    );
  }
}

/// Synchronizes sheet notifiers, "Hartă" button scale animation, and open-sheet
/// search refresh when [sheetController] size changes. Returns the updated
/// `wasSheetOpen` flag.
bool handleMapSheetSizeChanged({
  required DraggableScrollableController sheetController,
  required ValueNotifier<double> sheetSize,
  required ValueNotifier<bool> mapCovered,
  required AnimationController mapButtonController,
  required double sheetMinSize,
  required double sheetMaxSize,
  required double peekEpsilon,
  required bool wasSheetOpen,
  required VoidCallback onBecameOpen,
}) {
  final size = sheetController.size;
  sheetSize.value = size;
  final covered = size >= sheetMaxSize - 0.02;
  mapCovered.value = covered;
  if (covered) {
    if (!mapButtonController.isAnimating &&
        !mapButtonController.isCompleted) {
      mapButtonController.forward();
    }
  } else {
    if (mapButtonController.value > 0) {
      mapButtonController.reverse();
    }
  }

  final isOpen = size > sheetMinSize + peekEpsilon;
  if (isOpen && !wasSheetOpen) {
    onBecameOpen();
    return true;
  }
  if (!isOpen && wasSheetOpen) {
    return false;
  }
  return wasSheetOpen;
}

/// Computes the minimum and medium snap heights for [MapTrailsSheet].
({double minSize, double mediumSize}) computeMapSheetSizes({
  required double screenHeight,
  required double shellBottom,
  required double topInset,
}) {
  final minH = shellBottom + 64.0;
  final minSize = (minH / screenHeight).clamp(0.16, 0.34);
  final targetMediumH = shellBottom + 238.0;
  final maxMediumH = math.max(
    minH + 40.0,
    screenHeight - (topInset + 250.0),
  );
  final clampedMediumH = targetMediumH.clamp(minH + 40.0, maxMediumH);
  final mediumSize = (clampedMediumH / screenHeight).clamp(
    minSize + 0.05,
    0.54,
  );
  return (minSize: minSize, mediumSize: mediumSize);
}

/// Draggable bottom sheet listing trails in the current viewport (or local
/// downloaded trails when offline).
class MapTrailsSheet extends StatelessWidget {
  const MapTrailsSheet({
    super.key,
    required this.hasSelection,
    required this.sheetController,
    required this.sheetSize,
    required this.sheetMinSize,
    required this.sheetMediumSize,
    required this.sheetMaxSize,
    required this.topInset,
    required this.isOnline,
    required this.offlineLocalTrails,
    required this.shellBottom,
    required this.searchResultAsync,
    required this.searchTotal,
    required this.nearMe,
    this.activeSort,
    required this.onRetrySearch,
    required this.onExpandToList,
    required this.onTapSort,
    required this.onScrollControllerReady,
  });

  final bool hasSelection;
  final DraggableScrollableController sheetController;
  final ValueNotifier<double> sheetSize;
  final double sheetMinSize;
  final double sheetMediumSize;
  final double sheetMaxSize;
  final double topInset;
  final bool isOnline;
  final List<Trail> offlineLocalTrails;
  final double shellBottom;
  final AsyncValue<List<TrailSearchResult>> searchResultAsync;
  final int searchTotal;
  final bool nearMe;
  final TrailFilterSort? activeSort;
  final VoidCallback onRetrySearch;
  final VoidCallback onExpandToList;
  final VoidCallback onTapSort;
  final void Function(ScrollController) onScrollControllerReady;

  static String _sortLabel(AppLocalizations l10n, TrailFilterSort? sort) {
    return switch (sort) {
      null || TrailFilterSort.like_count => l10n.list_sort_recommended,
      TrailFilterSort.name => l10n.name,
      TrailFilterSort.created => l10n.creation_date,
      TrailFilterSort.date => l10n.date,
      TrailFilterSort.difficulty => l10n.difficulty,
      TrailFilterSort.distance => l10n.distance,
      TrailFilterSort.duration => l10n.duration,
      TrailFilterSort.elevation_gain => l10n.elevation_gain,
      TrailFilterSort.elevation_loss => l10n.elevation_loss,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context)!;
    final sheetSurface = isDark ? HiikoTokens.darkSurface : Colors.white;
    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final forestColor = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    return IgnorePointer(
      key: const ValueKey('trail_sheet'),
      ignoring: hasSelection,
      child: Opacity(
        opacity: hasSelection ? 0 : 1,
        child: DraggableScrollableSheet(
          controller: sheetController,
          initialChildSize: sheetMediumSize,
          minChildSize: sheetMinSize,
          maxChildSize: sheetMaxSize,
          snap: true,
          snapSizes: [sheetMinSize, sheetMediumSize, sheetMaxSize],
          builder: (context, scrollController) {
            onScrollControllerReady(scrollController);
            return ValueListenableBuilder<double>(
              valueListenable: sheetSize,
              builder: (context, size, _) {
                final isExpanded = size >= sheetMaxSize - 0.04;
                return Container(
                  decoration: BoxDecoration(
                    color: sheetSurface,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(isExpanded ? 0 : 26),
                    ),
                    boxShadow: [
                      if (!isExpanded)
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.14),
                          blurRadius: 14,
                          offset: const Offset(0, -3),
                        ),
                    ],
                  ),
                  child: !isOnline
                      ? (offlineLocalTrails.isNotEmpty
                            ? _buildOfflineDownloadedTrails(
                                context,
                                scrollController,
                                offlineLocalTrails,
                                isExpanded: isExpanded,
                              )
                            : _buildOfflineState(context, scrollController))
                      : AsyncLoader(
                          asyncValue: searchResultAsync,
                          mockData: List.generate(
                            5,
                            (_) => TrailSearchResult.mock(),
                          ),
                          onRetry: onRetrySearch,
                          builder: (trails) {
                            final effectiveTotal = searchTotal > 0
                                ? searchTotal
                                : trails.length;

                            if (isExpanded) {
                              return ListView.builder(
                                controller: scrollController,
                                padding: EdgeInsets.fromLTRB(
                                  18,
                                  topInset + 122,
                                  18,
                                  shellBottom + 88,
                                ),
                                itemCount:
                                    1 + (trails.isEmpty ? 1 : trails.length),
                                itemBuilder: (context, index) {
                                  if (index == 0) {
                                    return Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 14,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              l10n.explore_count(
                                                effectiveTotal,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: HiikoTokens.numbers
                                                  .copyWith(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w800,
                                                    color: inkColor,
                                                  ),
                                            ),
                                          ),
                                          InkWell(
                                            key: const ValueKey(
                                              'map-list-sort-btn',
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            onTap: onTapSort,
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 4,
                                                    vertical: 6,
                                                  ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    _sortLabel(
                                                      l10n,
                                                      activeSort,
                                                    ),
                                                    style: TextStyle(
                                                      color: forestColor,
                                                      fontSize: 14.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 2),
                                                  Icon(
                                                    Icons
                                                        .keyboard_arrow_down_rounded,
                                                    size: 18,
                                                    color: forestColor,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }
                                  if (trails.isEmpty) {
                                    return _buildEmptyState(context);
                                  }
                                  final t = trails[index - 1];
                                  return TrailListPhotoCard(
                                    key: ValueKey(t.id),
                                    trail: t,
                                    onTap: () =>
                                        context.push('/trail/${t.id}', extra: t),
                                  );
                                },
                              );
                            }

                            return ListView(
                              controller: scrollController,
                              padding: EdgeInsets.fromLTRB(
                                0,
                                6,
                                0,
                                shellBottom + 12,
                              ),
                              children: [
                                Center(
                                  child: Container(
                                    width: 36,
                                    height: 4,
                                    margin: const EdgeInsets.only(
                                      top: 2,
                                      bottom: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? HiikoTokens.darkBorder
                                          : HiikoTokens.borderStrong,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    18,
                                    0,
                                    14,
                                    10,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          l10n.map_trails_in_area_count(
                                            effectiveTotal,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: HiikoTokens.numbers.copyWith(
                                            fontSize: 17.5,
                                            fontWeight: FontWeight.w800,
                                            color: inkColor,
                                          ),
                                        ),
                                      ),
                                      InkWell(
                                        key: const ValueKey(
                                          'map-sheet-list-btn',
                                        ),
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: onExpandToList,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 6,
                                          ),
                                          child: Text(
                                            l10n.map_sheet_list_action,
                                            style: TextStyle(
                                              color: forestColor,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (trails.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                    ),
                                    child: _buildEmptyState(context),
                                  )
                                else
                                  SizedBox(
                                    height:
                                        136.0 +
                                        (58.0 *
                                            MediaQuery.textScalerOf(
                                              context,
                                            ).scale(1.0).clamp(1.0, 2.0)),
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 18,
                                      ),
                                      itemCount: trails.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(width: 12),
                                      itemBuilder: (context, index) {
                                        final t = trails[index];
                                        return TrailPeekCard(
                                          key: ValueKey('peek-${t.id}'),
                                          trail: t,
                                          onTap: () => context.push(
                                            '/trail/${t.id}',
                                            extra: t,
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildOfflineDownloadedTrails(
    BuildContext context,
    ScrollController scrollController,
    List<Trail> localTrails, {
    required bool isExpanded,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context)!;
    final results = localTrails.map(trailToSearchResult).toList();

    return ListView.builder(
      controller: scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        18,
        isExpanded ? topInset + 122 : 8,
        18,
        shellBottom + (isExpanded ? 88 : 24),
      ),
      itemCount: 1 + results.length,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isExpanded)
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(top: 2, bottom: 10),
                    decoration: BoxDecoration(
                      color: isDark
                          ? HiikoTokens.darkBorder
                          : HiikoTokens.borderStrong,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              Text(
                l10n.offlineMapDownloadedTrailsHeader(results.length),
                style: TextStyle(
                  fontSize: 17.5,
                  fontWeight: FontWeight.w800,
                  color: isDark ? HiikoTokens.darkInk : HiikoTokens.ink,
                ),
              ),
              const SizedBox(height: 12),
            ],
          );
        }
        final t = results[index - 1];
        return TrailListPhotoCard(
          key: ValueKey('offline-local-${t.id}'),
          trail: t,
          onTap: () => context.push('/trail/${t.id}', extra: t),
        );
      },
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        children: [
          SvgPicture.asset(
            "assets/svgs/empty_state_search_${Theme.of(context).brightness.name}.svg",
            semanticsLabel: 'comment empty state',
            height: 96,
          ),
          const SizedBox(height: 12),
          Text(
            AppLocalizations.of(context)!.no_trails_found,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: isDark
                  ? HiikoTokens.darkTextSecondary
                  : HiikoTokens.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOfflineState(
    BuildContext context,
    ScrollController scrollController,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context)!;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textMuted;

    return ListView(
      controller: scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        18,
        8,
        18,
        navClearance(context) + 12,
      ),
      children: [
        Center(
          child: Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(top: 4),
            decoration: BoxDecoration(
              color: isDark ? HiikoTokens.darkBorder : HiikoTokens.borderStrong,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 56),
          child: Column(
            children: [
              FaIcon(FontAwesomeIcons.linkSlash, size: 32, color: muted),
              const SizedBox(height: 16),
              Text(
                l10n.offline_title,
                style: theme.textTheme.labelLarge!.copyWith(color: muted),
              ),
              const SizedBox(height: 8),
              Text(
                l10n.offline_trail_search_body,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Floating "Hartă" pill button shown when the trails sheet is expanded full
/// screen (`B03`).
class MapReturnToMapButton extends StatelessWidget {
  const MapReturnToMapButton({
    super.key,
    required this.scale,
    required this.onPressed,
  });

  final Animation<double> scale;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: ScaleTransition(
        scale: scale,
        child: FilledButton.icon(
          key: const ValueKey('map-return-to-map-btn'),
          style: FilledButton.styleFrom(
            backgroundColor: HiikoTokens.ink,
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 46),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            elevation: 6,
            shadowColor: Colors.black.withValues(alpha: 0.28),
            shape: const StadiumBorder(),
          ),
          onPressed: onPressed,
          icon: const Icon(Icons.map_outlined, size: 18),
          label: Text(
            l10n.map,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}
