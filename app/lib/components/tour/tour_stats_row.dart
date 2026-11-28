import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/util/format.dart';

/// Three-column summary card displaying distance, moving time, and elevation
/// climbed on [TourDoneScreen].
class TourStatsRow extends StatelessWidget {
  const TourStatsRow({super.key, required this.stats});

  final NavigationStats stats;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));

    return Row(
      children: [
        Expanded(
          child: _TourStatTile(
            value: formatDistance(stats.distanceMeters),
            label: l10n.stat_distance,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _TourStatTile(
            value: formatElapsed(stats.elapsed),
            label: l10n.stat_time,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _TourStatTile(
            value: '${stats.elevationGainMeters.round()}',
            label: l10n.stat_meters_climbed,
          ),
        ),
      ],
    );
  }
}

class _TourStatTile extends StatelessWidget {
  const _TourStatTile({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
