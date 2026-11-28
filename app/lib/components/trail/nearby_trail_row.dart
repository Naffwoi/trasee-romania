import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/trail/active_hikers_badge.dart';
import 'package:hiiko/components/trail/trail_photo_placeholder.dart';
import 'package:hiiko/components/trail/trail_thumbnail.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_summary.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/trail/nearby_sort.dart';

class NearbyTrailRow extends ConsumerWidget {
  const NearbyTrailRow({
    super.key,
    required this.trail,
    this.onTap,
    this.showDistance = true,
  });

  final TrailSummary trail;
  final VoidCallback? onTap;
  final bool showDistance;

  static ({Color bg, Color fg}) _difficultyColors(int difficulty) {
    return switch (difficulty) {
      0 => (bg: const Color(0xFFE5F4EC), fg: const Color(0xFF0B6B4F)),
      1 => (bg: const Color(0xFFFFF2DB), fg: const Color(0xFF7A4F01)),
      _ => (bg: const Color(0xFFFDECEA), fg: const Color(0xFF8F1D14)),
    };
  }

  String _difficultyLabel(AppLocalizations l10n, int difficulty) {
    return switch (difficulty) {
      0 => l10n.easy,
      1 => l10n.moderate,
      _ => l10n.difficult,
    };
  }

  Widget _buildPhoto(BuildContext context, ThemeData theme) {
    return TrailThumbnail(
      trail: trail,
      thumb: '200x200',
      placeholderBuilder: (_) => _buildPlaceholder(theme),
    );
  }

  Widget _buildPlaceholder(ThemeData theme) =>
      const TrailPhotoPlaceholder();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final unit = ref.watch(unitProvider);
    final localeTag = Localizations.localeOf(context).toString();

    final place = (trail.location ?? '').trim();
    final geoDist = (showDistance && trail is TrailSearchResult)
        ? (trail as TrailSearchResult).geoDistanceM
        : null;
    final distFromYou = geoDist != null
        ? formatFromYou(geoDist, locale: localeTag)
        : null;

    final String? whereLine;
    if (place.isNotEmpty && distFromYou != null) {
      whereLine = l10n.trail_where_from_you(place, distFromYou);
    } else if (place.isNotEmpty) {
      whereLine = place;
    } else if (distFromYou != null) {
      whereLine = l10n
          .trail_where_from_you('', distFromYou)
          .replaceFirst(RegExp(r'^\s*·\s*'), '');
    } else {
      whereLine = null;
    }

    final distanceStr = formatDistance(
      trail.distance,
      unit: unit,
      locale: localeTag,
    );
    final gainStr = '↑${formatElevation(trail.elevationGain, unit: unit)}';
    final durSec = (trailDisplayDuration(trail) ?? 0).round();
    final isLoop = trail is TrailSearchResult
        ? (trail as TrailSearchResult).isLoop
        : (trail is Trail ? (trail as Trail).isLoop : false);
    final statsParts = <String>[
      distanceStr,
      gainStr,
      if (durSec > 0) formatDurationSeconds(durSec),
      if (isLoop) l10n.chip_loop.toLowerCase(),
    ];
    final statsLine = statsParts.join(' · ');

    final difficulty = trail.summaryDifficulty;
    final diffColors = difficulty != null
        ? _difficultyColors(difficulty)
        : null;

    final trailId = trail is TrailSearchResult
        ? (trail as TrailSearchResult).id
        : (trail is Trail ? (trail as Trail).id : null);
    final lat = trail is TrailSearchResult
        ? (trail as TrailSearchResult).geo.lat
        : (trail is Trail ? (trail as Trail).lat : null);
    final lon = trail is TrailSearchResult
        ? (trail as TrailSearchResult).geo.lng
        : (trail is Trail ? (trail as Trail).lon : null);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: _buildPhoto(context, theme),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            trail.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                            ),
                          ),
                        ),
                        if (difficulty != null && diffColors != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: diffColors.bg,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              _difficultyLabel(l10n, difficulty),
                              style: TextStyle(
                                color: diffColors.fg,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                height: 1.1,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (whereLine != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        whereLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.65,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 3),
                    Text(
                      statsLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.85,
                        ),
                      ),
                    ),
                    if (trailId != null && trailId.isNotEmpty)
                      ActiveHikersBadge(
                        trailId: trailId,
                        lat: lat,
                        lon: lon,
                        compact: true,
                        showWhenZero: false,
                        topPadding: 5,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
