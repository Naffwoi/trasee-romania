import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/components/route_planner/settings_tab.dart'
    show fitnessPaceProvider;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/route_anchor_provider.dart';
import 'package:hiiko/routes/multi_day_planner_screen.dart'
    show MultiDayItinerarySeed;
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart';

/// Minimum route distance (meters) above which [RouteAnchorListTab] offers the
/// multi-day stage planner shortcut.
const double kMultiDayMinDistanceMeters = 18000.0;

/// Minimum cumulative elevation gain (meters) above which [RouteAnchorListTab]
/// offers the multi-day stage planner shortcut.
const double kMultiDayMinElevationGainMeters = 1400.0;

/// The sheet's "Route Anchors" tab: a [ReorderableListView] listing every
/// in-progress route anchor in order, each row showing a numbered badge,
/// its coordinates, and a trailing delete button.
///
/// Uses an optimistic working-copy reorder pattern: a local [_orderedIds]
/// list seeded from the provider on every build, guarded by [_reordering]
/// so a mid-drag provider re-emission never snaps the dragged row back.
/// `reorderAnchors` is a synchronous in-memory mutation, so there's no
/// revert-on-error path.
///
/// Delete is immediate — no confirmation dialog, no snackbar-undo; the
/// app-bar Undo/Redo is the sole safety net. The delete button is never
/// disabled — deleting to zero anchors is valid, and the parent screen
/// un-mounts the sheet once `anchors` is empty.
///
/// This is the only genuinely scrollable tab, so it's the one wired to the
/// sheet's builder-supplied [ScrollController].
class RouteAnchorListTab extends ConsumerStatefulWidget {
  final ScrollController? scrollController;

  const RouteAnchorListTab({super.key, this.scrollController});

  @override
  ConsumerState<RouteAnchorListTab> createState() => _RouteAnchorListTabState();
}

class _RouteAnchorListTabState extends ConsumerState<RouteAnchorListTab> {
  /// Working copy of the anchor id order, seeded from the provider on every
  /// build while [_reordering] is false. Never reseed mid-drag.
  List<String> _orderedIds = const [];

  /// True for the duration of a drag gesture. While true, `build()` must
  /// not reseed [_orderedIds] from the provider.
  bool _reordering = false;

  /// If every anchor shares one country, [_anchorTitle] omits it for a
  /// cleaner row title (mirrors web's `commonAnchorCountry`).
  String? _commonAnchorCountry(List<RouteAnchor> anchors) {
    final countries = anchors
        .map((a) => a.location?.country)
        .whereType<String>()
        .where((c) => c.isNotEmpty)
        .toList();

    if (countries.length < 2) {
      return null;
    }

    final first = countries.first;
    return countries.every((c) => c == first) ? first : null;
  }

  String _anchorTitle(RouteAnchor anchor, int index, String? commonCountry) {
    final location = anchor.location;
    if (location == null) {
      return 'Anchor ${index + 1}';
    }

    return (commonCountry != null && location.country == commonCountry)
        ? location.label
        : location.fullLabel;
  }

  /// Formats the cumulative distance/duration/elevation-gain "so far" line
  /// shown under each anchor after the first (whose stats are always zero).
  String _statsLabel(AnchorRouteStats stats, String unit) {
    return '${formatDistance(stats.distanceMeters, unit: unit)} · '
        '${formatDurationSeconds(stats.durationSeconds)} · '
        '↑ ${formatElevation(stats.elevationGainMeters, unit: unit)}';
  }

  @override
  Widget build(BuildContext context) {
    final routeState = ref.watch(routeAnchorsProvider);
    final anchors = routeState.anchors;
    final orderedSegments = routeState.orderedSegments;
    final cumulativeStats = routeState.cumulativeStatsByAnchorId;
    final unit = ref.watch(unitProvider);

    if (!_reordering) {
      _orderedIds = anchors.map((a) => a.id).toList();
    }

    final commonCountry = _commonAnchorCountry(anchors);

    final byId = {for (final a in anchors) a.id: a};
    final theme = Theme.of(context);
    final accent = theme.brightness == Brightness.dark
        ? const Color(0xff3E435B)
        : HiikoTokens.ink;

    // The chip row is a fixed header; the ReorderableListView below is the
    // sole owner of widget.scrollController.
    return Column(
      children: [
        _AnchorActionChips(anchors: anchors, segments: orderedSegments),
        Expanded(
          child: ReorderableListView.builder(
            scrollController: widget.scrollController,
            buildDefaultDragHandles: true,
            itemCount: _orderedIds.length,
            itemBuilder: (context, index) {
              final anchor = byId[_orderedIds[index]];
              if (anchor == null) {
                return SizedBox.shrink(key: ValueKey(_orderedIds[index]));
              }

              return ListTile(
                key: ValueKey(anchor.id),
                leading: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      '${index + 1}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                title: Text(
                  _anchorTitle(anchor, index, commonCountry),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        FaIcon(
                          FontAwesomeIcons.locationDot,
                          size: 12,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.5,
                          ),
                        ),
                        SizedBox(width: 6),
                        Text(
                          '${anchor.lat.toStringAsFixed(5)}, ${anchor.lon.toStringAsFixed(5)}',
                          style: TextStyle(
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (index > 0 && cumulativeStats[anchor.id] != null)
                      Text(
                        _statsLabel(cumulativeStats[anchor.id]!, unit),
                        style: TextStyle(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.6,
                          ),
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: FaIcon(
                        FontAwesomeIcons.personWalkingArrowLoopLeft,
                        size: 14,
                      ),
                      onPressed: () => ref
                          .read(routeAnchorsProvider.notifier)
                          .appendAnchor(
                            Geographic(lon: anchor.lon, lat: anchor.lat),
                          ),
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      icon: FaIcon(
                        FontAwesomeIcons.trash,
                        size: 14,
                        color: Colors.red.shade400,
                      ),
                      onPressed: () => ref
                          .read(routeAnchorsProvider.notifier)
                          .deleteAnchor(anchor.id),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              );
            },
            onReorderStart: (_) => setState(() => _reordering = true),
            // ignore: deprecated_member_use
            onReorder: _onReorder,
          ),
        ),
      ],
    );
  }

  void _onReorder(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex -= 1;

    final reordered = List<String>.from(_orderedIds);
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);
    setState(() => _orderedIds = reordered);

    ref.read(routeAnchorsProvider.notifier).reorderAnchors(_orderedIds);

    setState(() => _reordering = false);
  }
}

/// Route quick-action chips ("Reverse direction", "Close loop", "Out & back",
/// optional "Multi-day split" on long/steep routes, and immediate "Delete all"),
/// shown at the top of the Route Anchors tab.
/// Each chip disables cleanly rather than no-oping silently when its
/// precondition isn't met.
class _AnchorActionChips extends ConsumerWidget {
  final List<RouteAnchor> anchors;
  final List<RouteSegment> segments;

  const _AnchorActionChips({required this.anchors, required this.segments});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final notifier = ref.read(routeAnchorsProvider.notifier);
    final l10n = AppLocalizations.of(context)!;
    final fitnessPace = ref.watch(fitnessPaceProvider);
    final hasTwoOrMore = anchors.length >= 2;
    final canCloseLoop = isRouteLoopClosable(anchors);
    var totalDistanceM = 0.0;
    var elevationGainM = 0.0;
    for (final segment in segments) {
      totalDistanceM += segment.distanceMeters;
      elevationGainM += segment.elevationGainMeters;
    }
    final showMultiDay =
        totalDistanceM >= kMultiDayMinDistanceMeters ||
        elevationGainM >= kMultiDayMinElevationGainMeters;
    final enabledIconColor = theme.colorScheme.onSurface;
    final disabledIconColor = theme.colorScheme.onSurface.withValues(
      alpha: 0.38,
    );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          ActionChip(
            visualDensity: VisualDensity.compact,
            avatar: FaIcon(
              FontAwesomeIcons.arrowRightArrowLeft,
              size: 12,
              color: hasTwoOrMore ? enabledIconColor : disabledIconColor,
            ),
            label: Text(l10n.reverse_direction),
            onPressed: hasTwoOrMore ? notifier.reverseRoute : null,
          ),
          const SizedBox(width: 8),
          ActionChip(
            key: const ValueKey('planner-close-loop-chip'),
            visualDensity: VisualDensity.compact,
            avatar: FaIcon(
              FontAwesomeIcons.arrowsRotate,
              size: 12,
              color: canCloseLoop ? enabledIconColor : disabledIconColor,
            ),
            label: Text(l10n.plannerCloseLoopAction),
            onPressed: canCloseLoop ? notifier.closeLoop : null,
          ),
          const SizedBox(width: 8),
          ActionChip(
            key: const ValueKey('planner-out-and-back-chip'),
            visualDensity: VisualDensity.compact,
            avatar: FaIcon(
              FontAwesomeIcons.repeat,
              size: 12,
              color: hasTwoOrMore ? enabledIconColor : disabledIconColor,
            ),
            label: Text(l10n.plannerOutAndBackAction),
            onPressed: hasTwoOrMore ? notifier.makeOutAndBack : null,
          ),
          if (showMultiDay) ...[
            const SizedBox(width: 8),
            ActionChip(
              key: const ValueKey('planner-multi-day-chip'),
              visualDensity: VisualDensity.compact,
              avatar: FaIcon(
                FontAwesomeIcons.calendarDays,
                size: 12,
                color: enabledIconColor,
              ),
              label: Text(l10n.multiDayOpenPlannerButton),
              onPressed: () {
                context.push(
                  '/planner/multi-day',
                  extra: MultiDayItinerarySeed(
                    title: l10n.multiDayTitle,
                    segments: segments,
                    fitnessPace: fitnessPace,
                  ),
                );
              },
            ),
          ],
          const SizedBox(width: 8),
          ActionChip(
            visualDensity: VisualDensity.compact,
            avatar: FaIcon(
              FontAwesomeIcons.trash,
              size: 12,
              color: anchors.isEmpty
                  ? disabledIconColor
                  : theme.colorScheme.onErrorContainer,
            ),
            label: Text(l10n.delete_all),
            backgroundColor: anchors.isEmpty
                ? null
                : theme.colorScheme.errorContainer,
            labelStyle: anchors.isEmpty
                ? null
                : TextStyle(color: theme.colorScheme.onErrorContainer),
            onPressed: anchors.isEmpty ? null : notifier.deleteAllAnchors,
          ),
        ],
      ),
    );
  }
}
