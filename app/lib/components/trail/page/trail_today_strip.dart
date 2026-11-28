import 'package:flutter/material.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/timeago_ro.dart';

void _ensureTimeagoLocales() => registerHiikoRoTimeago();

class TodayConditionTally {
  const TodayConditionTally({
    required this.condition,
    required this.count,
    required this.latestAt,
  });

  final TrailCondition condition;
  final int count;
  final DateTime latestAt;
}

class TrailTodaySummary {
  const TrailTodaySummary({
    required this.topConditions,
    required this.recentReportCount,
    this.latestReportAt,
  });

  final List<TodayConditionTally> topConditions;
  final int recentReportCount;
  final DateTime? latestReportAt;

  bool get hasRecentConditions => topConditions.isNotEmpty;
}

/// Pure summary of trail conditions reported in [comments] within [maxAge] of
/// [now], ordered descending by frequency then recency (max 3 conditions).
TrailTodaySummary summarizeTrailToday(
  List<Comment> comments, {
  required DateTime now,
  Duration maxAge = const Duration(days: 14),
}) {
  final counts = <TrailCondition, int>{};
  final latestByCondition = <TrailCondition, DateTime>{};
  DateTime? latestOverall;
  var recentReports = 0;

  for (final comment in comments) {
    final age = now.difference(comment.created);
    if (age > maxAge) continue;

    final parsedConditions = <TrailCondition>{
      for (final raw in comment.conditions) ?TrailCondition.fromWire(raw),
    };
    if (parsedConditions.isEmpty) continue;

    recentReports++;
    if (latestOverall == null || comment.created.isAfter(latestOverall)) {
      latestOverall = comment.created;
    }

    for (final cond in parsedConditions) {
      counts[cond] = (counts[cond] ?? 0) + 1;
      final prevLatest = latestByCondition[cond];
      if (prevLatest == null || comment.created.isAfter(prevLatest)) {
        latestByCondition[cond] = comment.created;
      }
    }
  }

  final entries = <TodayConditionTally>[
    for (final entry in counts.entries)
      TodayConditionTally(
        condition: entry.key,
        count: entry.value,
        latestAt: latestByCondition[entry.key]!,
      ),
  ]..sort((a, b) {
    final byCount = b.count.compareTo(a.count);
    if (byCount != 0) return byCount;
    final byLatest = b.latestAt.compareTo(a.latestAt);
    if (byLatest != 0) return byLatest;
    return a.condition.index.compareTo(b.condition.index);
  });

  return TrailTodaySummary(
    topConditions: entries.take(3).toList(growable: false),
    recentReportCount: recentReports,
    latestReportAt: latestOverall,
  );
}

Color _conditionAccentColor(TrailCondition condition, OutdoorTokens tokens) {
  return switch (condition) {
    TrailCondition.ice || TrailCondition.fallenTree => tokens.statusDanger,
    TrailCondition.snow ||
    TrailCondition.mud ||
    TrailCondition.markingFaded ||
    TrailCondition.crowded => tokens.statusWarning,
    TrailCondition.markingGood ||
    TrailCondition.springFlows ||
    TrailCondition.quiet => tokens.statusSafe,
  };
}

/// Compact "Today on the trail" summary strip (`I2-2`) placed directly below
/// the quick stats row on Trail Detail.
class TrailTodayStrip extends StatelessWidget {
  const TrailTodayStrip({
    super.key,
    required this.comments,
    this.clock,
    this.onTapReviews,
  });

  final List<Comment> comments;
  final DateTime Function()? clock;
  final VoidCallback? onTapReviews;

  @override
  Widget build(BuildContext context) {
    _ensureTimeagoLocales();
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final theme = Theme.of(context);
    final localeCode = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ro';
    final now = (clock ?? DateTime.now)();

    final summary = summarizeTrailToday(comments, now: now);

    return Container(
      key: const ValueKey('trail-today-strip'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.bolt_outlined,
                size: 16,
                color: tokens.actionPrimary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.trailTodayConditionsTitle,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (summary.hasRecentConditions && summary.latestReportAt != null)
                Text(
                  '${summary.recentReportCount} · ${timeago.format(summary.latestReportAt!, clock: now, locale: localeCode)}',
                  style: tabularMetricStyle(
                    (theme.textTheme.labelSmall ?? const TextStyle()).copyWith(
                      color: tokens.inkSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (!summary.hasRecentConditions)
            Text(
              l10n.trailTodayNoReports,
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.inkSecondary,
              ),
            )
          else ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in summary.topConditions)
                  _SemanticConditionChip(
                    label: '${trailConditionLabel(l10n, item.condition)} · ${item.count}',
                    accent: _conditionAccentColor(item.condition, tokens),
                    tokens: tokens,
                  ),
              ],
            ),
            if (onTapReviews != null) ...[
              const SizedBox(height: 6),
              InkWell(
                key: const ValueKey('trail-today-see-reviews'),
                borderRadius: BorderRadius.circular(6),
                onTap: onTapReviews,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.reviews_see_all,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: tokens.actionPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: tokens.actionPrimary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _SemanticConditionChip extends StatelessWidget {
  const _SemanticConditionChip({
    required this.label,
    required this.accent,
    required this.tokens,
  });

  final String label;
  final Color accent;
  final OutdoorTokens tokens;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.isSunMode
            ? tokens.canvas
            : accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: tokens.isSunMode ? accent : accent.withValues(alpha: 0.45),
          width: tokens.borderWidth,
        ),
      ),
      child: Text(
        label,
        style: tabularMetricStyle(
          (theme.textTheme.labelMedium ?? const TextStyle()).copyWith(
            color: tokens.isSunMode ? tokens.inkPrimary : accent,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
