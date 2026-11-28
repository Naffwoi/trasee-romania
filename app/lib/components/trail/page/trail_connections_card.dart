import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/map/train_access_sheet.dart'
    show formatTrainWalkDistance;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/trail_connections_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/trail/trail_connections.dart';

class TrailConnectionsCard extends ConsumerWidget {
  const TrailConnectionsCard({super.key, required this.trail});

  final Trail trail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final req = trailConnectionsRequestFor(trail);
    if (req == null) {
      return const SizedBox.shrink();
    }
    final asyncConnections = ref.watch(trailConnectionsProvider(req));
    final List<TrailConnection>? connections = asyncConnections.whenOrNull(
      data: (list) => list,
    );
    if (connections == null || connections.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).toString();
    final unit = ref.watch(unitProvider);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.trail_connections_title,
            key: const ValueKey('trail-connections-title'),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          for (final c in connections) ...[
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => context.push('/trail/${c.candidate.id}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        c.reachesStation
                            ? Icons.train_outlined
                            : Icons.alt_route,
                        size: 18,
                        color: c.reachesStation
                            ? HiikoTokens.forest
                            : theme.colorScheme.onSurface.withValues(
                                alpha: 0.78,
                              ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.reachesStation
                                ? l10n.trail_connection_station(
                                    c.candidate.name,
                                    c.candidate.railStationName.trim(),
                                  )
                                : l10n.trail_connection_plain(c.candidate.name),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              l10n.trail_connection_gap(
                                unit == 'imperial'
                                    ? formatDistance(c.gapMeters, unit: unit)
                                    : formatTrainWalkDistance(
                                        c.gapMeters,
                                        locale,
                                      ),
                              ),
                              if (c.candidate.distance > 0)
                                unit == 'imperial'
                                    ? formatDistance(
                                        c.candidate.distance,
                                        unit: unit,
                                      )
                                    : formatTrainWalkDistance(
                                        c.candidate.distance,
                                        locale,
                                      ),
                              if (c.candidate.duration > 0)
                                formatDurationSeconds(
                                  c.candidate.duration.round(),
                                ),
                            ].join(' · '),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.68,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
