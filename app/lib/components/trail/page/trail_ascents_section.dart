import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/components/base/actor_avatar.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_leaderboard.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/trail/trail_leaderboard_provider.dart';
import 'package:hiiko/routes/trail_ascents_screen.dart';
import 'package:hiiko/util/format.dart' show formatDurationSeconds;
import 'package:hiiko/util/navigation/peak_finder_engine.dart';

final OfflinePeakFinder _sharedPeakFinder = OfflinePeakFinder();

/// Formats an ascent duration in seconds as `{h} h {mm}` (e.g. `1 h 20`).
String formatAscentDuration(int seconds) =>
    formatDurationSeconds(seconds < 0 ? 0 : seconds);

/// Resolves a named summit within 150 m of [summit] using `romania_peaks_v1.json`.
Future<String?> resolveLeaderboardPeakName(
  LeaderboardSummit? summit, {
  OfflinePeakFinder? finder,
}) async {
  if (summit == null) return null;
  final peakFinder = finder ?? _sharedPeakFinder;
  await peakFinder.ensureLoaded();
  final nearby = peakFinder.queryWithinRadius(
    summit.lat,
    summit.lon,
    maxRadiusM: 150.0,
  );
  if (nearby.isEmpty) return null;
  final origin = SphericalGreatCircle(
    Geographic(lat: summit.lat, lon: summit.lon),
  );
  PeakEntryModel closest = nearby.first;
  var bestDist = origin.distanceTo(
    Geographic(lat: closest.lat, lon: closest.lon),
  );
  for (var i = 1; i < nearby.length; i++) {
    final candidate = nearby[i];
    final d = origin.distanceTo(
      Geographic(lat: candidate.lat, lon: candidate.lon),
    );
    if (d < bestDist) {
      bestDist = d;
      closest = candidate;
    }
  }
  final name = closest.name.trim();
  return name.isEmpty ? null : name;
}

class TrailAscentsSection extends StatelessWidget {
  final Trail trail;

  const TrailAscentsSection({super.key, required this.trail});

  @override
  Widget build(BuildContext context) {
    return AscentLeaderboardView(
      trail: trail,
      maxRows: 5,
      showSeeAllLink: true,
      hideWhenEmpty: true,
    );
  }
}

/// Shared leaderboard widget used both inline on the trail page ([maxRows]: 5)
/// and full-list on [TrailAscentsScreen] ([maxRows]: null).
class AscentLeaderboardView extends ConsumerStatefulWidget {
  final Trail trail;
  final int? maxRows;
  final bool showSeeAllLink;
  final bool showHeader;
  final bool hideWhenEmpty;

  const AscentLeaderboardView({
    super.key,
    required this.trail,
    this.maxRows,
    this.showSeeAllLink = false,
    this.showHeader = true,
    this.hideWhenEmpty = false,
  });

  @override
  ConsumerState<AscentLeaderboardView> createState() =>
      _AscentLeaderboardViewState();
}

class _AscentLeaderboardViewState extends ConsumerState<AscentLeaderboardView> {
  LeaderboardPeriod _period = LeaderboardPeriod.month;
  String? _resolvedPeakName;
  double? _resolvedLat;
  double? _resolvedLon;

  void _maybeResolvePeak(LeaderboardSummit? summit) {
    if (summit == null) return;
    if (_resolvedLat == summit.lat && _resolvedLon == summit.lon) return;
    _resolvedLat = summit.lat;
    _resolvedLon = summit.lon;
    resolveLeaderboardPeakName(summit).then((name) {
      if (!mounted) return;
      if (_resolvedLat == summit.lat &&
          _resolvedLon == summit.lon &&
          name != _resolvedPeakName) {
        setState(() => _resolvedPeakName = name);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final user = ref.watch(authProvider).value;
    final isSignedIn = user != null;
    final effectivePeriod =
        (!isSignedIn && _period == LeaderboardPeriod.friends)
        ? LeaderboardPeriod.month
        : _period;

    final leaderboardAsync = ref.watch(
      trailLeaderboardProvider(widget.trail.id, effectivePeriod),
    );

    return leaderboardAsync.when(
      loading: () => widget.hideWhenEmpty
          ? const SizedBox.shrink()
          : const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            ),
      error: (_, _) => const SizedBox.shrink(),
      data: (leaderboard) {
        _maybeResolvePeak(leaderboard.summit);
        final peakName = _resolvedPeakName ?? l10n.ascents_peak_fallback;
        final visibleRows = widget.maxRows != null
            ? leaderboard.rows.take(widget.maxRows!).toList(growable: false)
            : leaderboard.rows;

        if (widget.hideWhenEmpty &&
            visibleRows.isEmpty &&
            leaderboard.me == null &&
            leaderboard.totalAscents == 0) {
          return const SizedBox.shrink();
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.showHeader) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    l10n.ascents_title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    l10n.ascents_count(leaderboard.totalAscents),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (leaderboard.me != null) ...[
              _PersonalBestCard(
                me: leaderboard.me!,
                peakName: peakName,
                l10n: l10n,
              ),
              const SizedBox(height: 12),
            ],
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<LeaderboardPeriod>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment<LeaderboardPeriod>(
                    value: LeaderboardPeriod.month,
                    label: Text(l10n.ascents_month),
                  ),
                  ButtonSegment<LeaderboardPeriod>(
                    value: LeaderboardPeriod.all,
                    label: Text(l10n.ascents_all),
                  ),
                  if (isSignedIn)
                    ButtonSegment<LeaderboardPeriod>(
                      value: LeaderboardPeriod.friends,
                      label: Text(l10n.ascents_friends),
                    ),
                ],
                selected: {effectivePeriod},
                onSelectionChanged: (selection) {
                  if (selection.isEmpty) return;
                  setState(() => _period = selection.first);
                },
              ),
            ),
            const SizedBox(height: 12),
            if (visibleRows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  l10n.no_data,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              Column(
                children: [
                  for (final row in visibleRows)
                    _LeaderboardRowTile(
                      row: row,
                      isMe:
                          user != null &&
                          (row.actor.id == user.actorId ||
                              row.actor.preferredUsername ==
                                  user.preferredUsername),
                      l10n: l10n,
                    ),
                ],
              ),
            const SizedBox(height: 8),
            Text(
              l10n.ascents_rules(peakName),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (widget.showSeeAllLink) ...[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => TrailAscentsScreen(trail: widget.trail),
                      ),
                    );
                  },
                  child: Text(l10n.ascents_see_all),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _PersonalBestCard extends StatelessWidget {
  const _PersonalBestCard({
    required this.me,
    required this.peakName,
    required this.l10n,
  });

  final LeaderboardMe me;
  final String peakName;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isNewPr =
        me.lastSeconds != null &&
        me.lastSeconds == me.bestSeconds &&
        me.previousSeconds != null &&
        me.previousSeconds! > me.lastSeconds!;
    final fasterMin = isNewPr
        ? ((me.previousSeconds! - me.lastSeconds!) / 60).round()
        : 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.ascents_my_best(peakName),
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                formatAscentDuration(me.bestSeconds),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              Text(
                l10n.ascents_rank(me.rank, me.total),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (isNewPr && fasterMin > 0) ...[
            const SizedBox(height: 4),
            Text(
              l10n.ascents_faster(fasterMin),
              style: theme.textTheme.labelMedium?.copyWith(
                color: const Color(0xFF15803D),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LeaderboardRowTile extends StatelessWidget {
  const _LeaderboardRowTile({
    required this.row,
    required this.isMe,
    required this.l10n,
  });

  final LeaderboardRow row;
  final bool isMe;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final displayName = row.actor.username.trim().isNotEmpty
        ? row.actor.username.trim()
        : row.actor.preferredUsername.trim();

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isMe
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35)
            : theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          SizedBox(width: 28, child: _RankBadge(rank: row.rank)),
          const SizedBox(width: 8),
          ActorAvatar(
            actorId: row.actor.id,
            imageUrl: row.actor.icon,
            nameSeed: row.actor.preferredUsername,
            radius: 14,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    displayName,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: isMe ? FontWeight.w700 : FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isMe) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      l10n.ascents_you,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatAscentDuration(row.ascentSeconds),
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _RankBadge extends StatelessWidget {
  const _RankBadge({required this.rank});

  final int rank;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Color? medalColor = switch (rank) {
      1 => const Color(0xFFD97706), // Gold
      2 => const Color(0xFF94A3B8), // Silver
      3 => const Color(0xFFB45309), // Bronze
      _ => null,
    };

    if (medalColor != null) {
      return Icon(
        Icons.workspace_premium_rounded,
        size: 20,
        color: medalColor,
      );
    }
    return Text(
      '#$rank',
      textAlign: TextAlign.center,
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
