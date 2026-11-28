import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/community/track_inset_painter.dart';
import 'package:hiiko/components/trail/page/trail_stats_row.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/community_reel_item.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart';

/// Opens the E9 `"Vezi traseul"` modal bottom sheet for [item].
Future<void> showReelRouteSheet({
  required BuildContext context,
  required CommunityReelItem item,
  VoidCallback? onStartTrail,
  VoidCallback? onOpenTrailPage,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: isDark ? HiikoTokens.darkSurface : HiikoTokens.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) => ReelRouteSheet(
      item: item,
      onStartTrail: onStartTrail,
      onOpenTrailPage: onOpenTrailPage,
    ),
  );
}

/// Modal route preview & launch sheet opened from a vertical Reel (`E9`).
class ReelRouteSheet extends ConsumerWidget {
  const ReelRouteSheet({
    super.key,
    required this.item,
    this.onStartTrail,
    this.onOpenTrailPage,
  });

  final CommunityReelItem item;
  final VoidCallback? onStartTrail;
  final VoidCallback? onOpenTrailPage;

  String _safeUnit(WidgetRef ref) {
    try {
      return ref.watch(unitProvider);
    } catch (_) {
      return 'metric';
    }
  }

  void _handleStartTrail(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    }
    if (onStartTrail != null) {
      onStartTrail!();
      return;
    }
    final trailId = item.trailId;
    if (trailId != null && trailId.isNotEmpty) {
      router?.push('/trail/$trailId/navigate');
    }
  }

  void _handleOpenTrailPage(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    }
    if (onOpenTrailPage != null) {
      onOpenTrailPage!();
      return;
    }
    final trailId = item.trailId;
    if (trailId != null && trailId.isNotEmpty) {
      router?.push('/trail/$trailId');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceBg = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final previewBg = isDark
        ? HiikoTokens.mint.withValues(alpha: 0.92)
        : HiikoTokens.sage;
    final emptyBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.sage;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondaryColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final primaryBg = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final primaryFg = isDark ? HiikoTokens.darkOnPrimary : Colors.white;

    final unit = _safeUnit(ref);
    final points = decodeTrackPolylineSafely(item.polyline);
    final hasRoute = points.length >= 2;
    final hasTrailId = item.trailId != null && item.trailId!.isNotEmpty;
    final hasStats =
        (item.distanceM != null && item.distanceM! > 0) ||
        (item.elevationGainM != null && item.elevationGainM! > 0) ||
        (item.durationS != null && item.durationS! > 0);

    return Container(
      key: const Key('reel-route-sheet'),
      color: surfaceBg,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Trail title & location
              Text(
                item.trailName.isNotEmpty
                    ? item.trailName
                    : l10n.community_reel_see_trail,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  fontWeight: FontWeight.w700,
                  color: inkColor,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (item.location != null && item.location!.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.place_outlined,
                      size: 16,
                      color: secondaryColor,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        item.location!.trim(),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          color: secondaryColor,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),

              // Route polyline preview OR honest fallback note (never fake GPX)
              if (hasRoute)
                Container(
                  key: const Key('reel-route-preview'),
                  height: 168,
                  decoration: BoxDecoration(
                    color: previewBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: borderColor),
                  ),
                  padding: const EdgeInsets.all(16),
                  child: CustomPaint(
                    painter: TrackInsetPainter(
                      points: points,
                      strokeColor: HiikoTokens.forest,
                      startColor: HiikoTokens.forest,
                      endColor: HiikoTokens.record,
                    ),
                  ),
                )
              else
                Container(
                  key: const Key('reel-route-no-polyline'),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: emptyBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.route_outlined,
                        size: 20,
                        color: secondaryColor,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l10n.community_reel_no_route,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                fontFamily: HiikoTokens.fontFamily,
                                color: secondaryColor,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),

              // Stats row (distance, elevation gain, duration)
              if (hasStats) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: emptyBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _RouteStatColumn(
                          label: l10n.community_stat_distance,
                          value: formatDistance(item.distanceM, unit: unit),
                          labelColor: secondaryColor,
                          valueColor: inkColor,
                        ),
                      ),
                      Expanded(
                        child: _RouteStatColumn(
                          label: l10n.community_stat_ascent,
                          value: formatElevation(
                            item.elevationGainM,
                            unit: unit,
                          ),
                          labelColor: secondaryColor,
                          valueColor: inkColor,
                        ),
                      ),
                      Expanded(
                        child: _RouteStatColumn(
                          label: l10n.community_stat_time,
                          value: TrailStatsRow.formatEstimatedDuration(
                            item.durationS,
                          ),
                          labelColor: secondaryColor,
                          valueColor: inkColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 18),

              // Primary CTA: "Pornește pe traseul ăsta"
              FilledButton.icon(
                key: const Key('reel-start-trail-btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: primaryBg,
                  foregroundColor: primaryFg,
                  minimumSize: const Size(double.infinity, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: (hasTrailId || onStartTrail != null)
                    ? () => _handleStartTrail(context)
                    : null,
                icon: const Icon(Icons.navigation_outlined, size: 20),
                label: Text(
                  l10n.community_reel_start_trail,
                  style: const TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 10),

              // Secondary CTA: "Deschide pagina traseului"
              OutlinedButton.icon(
                key: const Key('reel-open-trail-btn'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: inkColor,
                  side: BorderSide(color: borderColor),
                  minimumSize: const Size(double.infinity, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: (hasTrailId || onOpenTrailPage != null)
                    ? () => _handleOpenTrailPage(context)
                    : null,
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(
                  l10n.community_reel_open_trail_page,
                  style: const TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RouteStatColumn extends StatelessWidget {
  const _RouteStatColumn({
    required this.label,
    required this.value,
    required this.labelColor,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color labelColor;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            fontFamily: HiikoTokens.fontFamily,
            color: labelColor,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: HiikoTokens.numbers.merge(
            theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
