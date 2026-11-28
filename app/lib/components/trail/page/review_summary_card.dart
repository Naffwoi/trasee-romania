import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Aggregated tally for a single [TrailCondition] across trail reviews.
@immutable
class ReviewConditionTally {
  const ReviewConditionTally({required this.condition, required this.count});

  final TrailCondition condition;
  final int count;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReviewConditionTally &&
          runtimeType == other.runtimeType &&
          condition == other.condition &&
          count == other.count;

  @override
  int get hashCode => Object.hash(condition, count);
}

/// Pure summary statistics computed from a trail's review [Comment] list.
@immutable
class ReviewSummaryStats {
  const ReviewSummaryStats({
    required this.starCounts,
    required this.ratedCount,
    required this.conditionTallies,
  });

  /// Star histogram keyed by star value `5..1`.
  final Map<int, int> starCounts;

  /// Number of comments carrying a valid star rating (`1..5`).
  final int ratedCount;

  /// Top condition tallies sorted descending by count, then ascending by
  /// [TrailCondition.index].
  final List<ReviewConditionTally> conditionTallies;

  int countForStar(int star) => starCounts[star] ?? 0;
}

/// Computes star distribution (`5..1`), rated review count, and sorted
/// [TrailCondition] tallies from [comments].
ReviewSummaryStats computeReviewSummaryStats(List<Comment> comments) {
  final starCounts = <int, int>{5: 0, 4: 0, 3: 0, 2: 0, 1: 0};
  var ratedCount = 0;
  final conditionCounts = <TrailCondition, int>{};

  for (final comment in comments) {
    final rating = comment.rating;
    if (rating != null && rating >= 1 && rating <= 5) {
      starCounts[rating] = (starCounts[rating] ?? 0) + 1;
      ratedCount++;
    }

    if (comment.conditions.isNotEmpty) {
      final seenInComment = <TrailCondition>{};
      for (final raw in comment.conditions) {
        final parsed = TrailCondition.fromWire(raw);
        if (parsed != null && seenInComment.add(parsed)) {
          conditionCounts[parsed] = (conditionCounts[parsed] ?? 0) + 1;
        }
      }
    }
  }

  final conditionTallies = conditionCounts.entries
      .map(
        (entry) =>
            ReviewConditionTally(condition: entry.key, count: entry.value),
      )
      .toList()
    ..sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      if (byCount != 0) return byCount;
      return a.condition.index.compareTo(b.condition.index);
    });

  return ReviewSummaryStats(
    starCounts: Map<int, int>.unmodifiable(starCounts),
    ratedCount: ratedCount,
    conditionTallies: List<ReviewConditionTally>.unmodifiable(conditionTallies),
  );
}

/// Compact outdoor summary card displaying average rating, 5->1 forest star
/// distribution bars, and aggregated "Ce zic drumeții" condition pills.
class ReviewSummaryCard extends StatelessWidget {
  const ReviewSummaryCard({
    super.key,
    required this.trail,
    required this.comments,
  });

  final Trail trail;
  final List<Comment> comments;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final locale = Localizations.maybeLocaleOf(context)?.toString() ?? 'ro';

    final stats = computeReviewSummaryStats(comments);
    final formattedAvg = NumberFormat('0.0', locale).format(trail.ratingAvg);
    final reviewsCountStr = l10n.trail_reviews_count(trail.ratingCount);

    final leftSummary = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (trail.ratingCount > 0) ...[
          Text(
            formattedAvg,
            style: tabularMetricStyle(
              (theme.textTheme.displaySmall ?? const TextStyle(fontSize: 34))
                  .copyWith(
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                    height: 1.05,
                  ),
            ),
          ),
          const SizedBox(height: 6),
        ],
        Semantics(
          label: l10n.reviews_stars_semantics(formattedAvg),
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 1; i <= 5; i++)
                  Icon(
                    trail.ratingAvg >= i - 0.25
                        ? Icons.star_rounded
                        : (trail.ratingAvg >= i - 0.75
                              ? Icons.star_half_rounded
                              : Icons.star_outline_rounded),
                    size: 18,
                    color: trail.ratingCount > 0
                        ? tokens.actionPrimary
                        : theme.colorScheme.outlineVariant,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          l10n.reviews_summary(reviewsCountStr, trail.ascentCount),
          style: theme.textTheme.bodySmall?.copyWith(
            color: tokens.inkSecondary,
          ),
        ),
      ],
    );

    final barsColumn = stats.ratedCount > 0
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var star = 5; star >= 1; star--) ...[
                if (star < 5) const SizedBox(height: 5),
                _StarDistributionRow(
                  key: ValueKey('review-star-bar-$star'),
                  star: star,
                  count: stats.countForStar(star),
                  total: stats.ratedCount,
                ),
              ],
            ],
          )
        : null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (barsColumn == null)
            leftSummary
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                final stackVertically =
                    constraints.maxWidth < 300 || textScale >= 1.25;
                if (stackVertically) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      leftSummary,
                      const SizedBox(height: 12),
                      barsColumn,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(flex: 4, child: leftSummary),
                    const SizedBox(width: 16),
                    Expanded(flex: 5, child: barsColumn),
                  ],
                );
              },
            ),
          if (stats.conditionTallies.isNotEmpty) ...[
            Divider(
              height: 24,
              thickness: tokens.borderWidth,
              color: tokens.hairlineBorder,
            ),
            Text(
              l10n.reviews_hikers_say_title,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: tokens.inkPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in stats.conditionTallies)
                  Container(
                    key: ValueKey(
                      'review-condition-pill-${entry.condition.wire}',
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.isSunMode
                          ? tokens.surfaceCard
                          : tokens.actionPrimary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: tokens.isSunMode
                            ? tokens.hairlineBorder
                            : tokens.actionPrimary.withValues(alpha: 0.24),
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: Text(
                      '${trailConditionLabel(l10n, entry.condition)} · ${entry.count}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: tokens.inkPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StarDistributionRow extends StatelessWidget {
  const _StarDistributionRow({
    super.key,
    required this.star,
    required this.count,
    required this.total,
  });

  final int star;
  final int count;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final fraction = total > 0 ? (count / total).clamp(0.0, 1.0) : 0.0;

    final digitStyle = tabularMetricStyle(
      (theme.textTheme.labelSmall ?? const TextStyle(fontSize: 12)).copyWith(
        color: tokens.inkSecondary,
        fontWeight: FontWeight.w600,
      ),
    );

    return Row(
      children: [
        Text('$star', style: digitStyle),
        const SizedBox(width: 2),
        Icon(Icons.star_rounded, size: 12, color: tokens.actionPrimary),
        const SizedBox(width: 8),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Container(
              height: 7,
              color: tokens.isSunMode
                  ? tokens.hairlineBorder.withValues(alpha: 0.2)
                  : tokens.hairlineBorder.withValues(alpha: 0.75),
              alignment: AlignmentDirectional.centerStart,
              child: fraction > 0
                  ? FractionallySizedBox(
                      widthFactor: fraction,
                      child: Container(
                        decoration: BoxDecoration(
                          color: tokens.actionPrimary,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 18),
          child: Text(
            '$count',
            textAlign: TextAlign.end,
            style: digitStyle,
          ),
        ),
      ],
    );
  }
}

/// C01 mint summary card `'Ce zic drumeții'` with avatar initial stack, up to
/// 3 real review/condition bullets, and total review count. Shown only when
/// `>= 3` reviews exist and real summary bullets can be derived.
class HikersSaySummaryCard extends StatelessWidget {
  const HikersSaySummaryCard({
    super.key,
    required this.trail,
    required this.comments,
  });

  final Trail trail;
  final List<Comment> comments;

  List<String> _deriveInitials() {
    final initials = <String>[];
    for (final c in comments) {
      final author = c.expand?.author;
      final raw =
          ((author?.username.trim().isNotEmpty == true
                      ? author!.username
                      : author?.preferredUsername) ??
                  '')
              .trim();
      if (raw.isEmpty) continue;
      final first = String.fromCharCode(raw.runes.first).toUpperCase();
      if (!initials.contains(first)) {
        initials.add(first);
      }
      if (initials.length == 3) break;
    }
    return initials;
  }

  List<String> _deriveBullets(AppLocalizations l10n) {
    final bullets = <String>[];
    for (final c in comments) {
      final text = c.text.trim();
      if (text.isNotEmpty) {
        bullets.add(text);
        if (bullets.length == 3) return bullets;
      }
    }
    final stats = computeReviewSummaryStats(comments);
    for (final entry in stats.conditionTallies) {
      bullets.add('${trailConditionLabel(l10n, entry.condition)} · ${entry.count}');
      if (bullets.length == 3) break;
    }
    return bullets;
  }

  @override
  Widget build(BuildContext context) {
    final totalReviews = trail.ratingCount >= comments.length
        ? trail.ratingCount
        : comments.length;
    if (totalReviews < 3 || comments.isEmpty) {
      return const SizedBox.shrink();
    }

    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final bullets = _deriveBullets(l10n);
    if (bullets.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final initials = _deriveInitials();
    final bg = tokens.isSunMode
        ? tokens.surfaceCard
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage);
    final avatarColors = isDark
        ? [HiikoTokens.darkPrimary, HiikoTokens.cabinet, HiikoTokens.darkBorder]
        : [HiikoTokens.cabinet, HiikoTokens.forest, HiikoTokens.ink];

    return Container(
      key: const ValueKey('trail-hikers-say-card'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        border: tokens.isSunMode
            ? Border.all(
                color: tokens.hairlineBorder,
                width: tokens.borderWidth,
              )
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.reviews_hikers_say_title,
                  style: (theme.textTheme.titleMedium ?? const TextStyle())
                      .copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                ),
              ),
              if (initials.isNotEmpty)
                SizedBox(
                  height: 28,
                  width: 28.0 + (initials.length - 1) * 18.0,
                  child: Stack(
                    children: [
                      for (var i = 0; i < initials.length; i++)
                        Positioned(
                          left: i * 18.0,
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: avatarColors[i % avatarColors.length],
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: tokens.surfaceCard,
                                width: 2,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              initials[i],
                              style: const TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < bullets.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: tokens.actionPrimary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    bullets[i],
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: (theme.textTheme.bodyMedium ?? const TextStyle())
                        .copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          fontSize: 14,
                          color: tokens.inkPrimary,
                          height: 1.35,
                        ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Text(
            l10n.trail_reviews_summary_from(totalReviews),
            style: tabularMetricStyle(
              (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                fontFamily: HiikoTokens.fontFamily,
                fontSize: 12.5,
                color: tokens.inkSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
