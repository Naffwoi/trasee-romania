import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/emergency/rescue_coordinates.dart'
    show stripRomanianDiacritics;

/// Minimum number of matching hiker condition reports within the last 7 days
/// required before [CrowdConditionsCard] is rendered.
const int kCrowdConditionsMinReports = 3;

/// The six canonical crowdsourced surface/weather condition buckets (Wave RD8-5 S3):
/// `Uscat · Noroi · Zăpadă · Gheață · Vânt · Ceață`.
enum CrowdConditionBucket { dry, mud, snow, ice, wind, fog }

/// Per-day summary slot for the 7-day breakdown row.
@immutable
class CrowdDayBucket {
  const CrowdDayBucket({
    required this.day,
    required this.reportCount,
    this.dominantCondition,
  });

  final DateTime day;
  final int reportCount;
  final CrowdConditionBucket? dominantCondition;
}

/// Aggregated 7-day hiker condition reports computed by
/// [aggregateSevenDayConditions].
@immutable
class SevenDayConditionsSummary {
  const SevenDayConditionsSummary({
    required this.totalReports,
    required this.counts,
    required this.dailyBreakdown,
  });

  /// Number of distinct comments within the 7-day window that matched at least
  /// one [CrowdConditionBucket].
  final int totalReports;

  /// Count of matching reports per bucket (contains all 6 buckets, defaulting
  /// to `0` when absent).
  final Map<CrowdConditionBucket, int> counts;

  /// Ordered 7-element breakdown from 6 days ago (`index 0`) to today (`index 6`).
  final List<CrowdDayBucket> dailyBreakdown;

  /// Strictly hidden (`false`) when fewer than [kCrowdConditionsMinReports]
  /// reports were recorded in the last 7 days.
  bool get shouldDisplay => totalReports >= kCrowdConditionsMinReports;
}

final RegExp _kDryPattern = RegExp(r'\b(uscat\w*|dry)\b');
final RegExp _kMudPattern = RegExp(r'\b(noroi\w*|mud\w*)\b');
final RegExp _kSnowPattern = RegExp(r'\b(zapad\w*|snow\w*)\b');
final RegExp _kIcePattern = RegExp(r'\b(gheat\w*|ghet\w*|polei\w*|ice|icy)\b');
final RegExp _kWindPattern = RegExp(r'\b(vant\w*|wind\w*)\b');
final RegExp _kFogPattern = RegExp(r'\b(ceat\w*|cet\w*|fog\w*)\b');

/// Pure 7-day condition aggregator over trail [comments] relative to [now].
///
/// Window rule: includes comments whose UTC timestamp is on or after
/// `now.toUtc().subtract(const Duration(days: 7))`.
///
/// Condition mapping (explicitly aligned with `app/lib/models/trail_condition.dart`):
/// - PocketBase `TrailCondition.mud` (`noroi`) / `'mud'` -> [CrowdConditionBucket.mud]
/// - PocketBase `TrailCondition.snow` (`zapada`) / `'snow'` -> [CrowdConditionBucket.snow]
/// - PocketBase `TrailCondition.ice` (`gheata`) / `'ice'` -> [CrowdConditionBucket.ice]
/// - Explicit wire values `'uscat'`/`'dry'`, `'vant'`/`'wind'`, `'ceata'`/`'fog'`
///   map directly to `dry`, `wind`, and `fog`.
/// - PocketBase `TrailCondition.markingGood` (`marcaj_bun`) and
///   `TrailCondition.springFlows` (`izvorul_curge`) reflect passable dry-season
///   reports and map to [CrowdConditionBucket.dry] ONLY when the same comment
///   does not also tag a wet/winter surface (`mud`, `snow`, or `ice`).
/// - Free-text Romanian/English keywords in `comment.text` (diacritic-folded)
///   also populate matching buckets so wind/fog/dry mentions are captured cleanly.
SevenDayConditionsSummary aggregateSevenDayConditions(
  List<Comment> comments,
  DateTime now,
) {
  final nowUtc = now.toUtc();
  final cutoff = nowUtc.subtract(const Duration(days: 7));
  final todayLocal = DateTime(now.toLocal().year, now.toLocal().month, now.toLocal().day);

  final counts = <CrowdConditionBucket, int>{
    for (final bucket in CrowdConditionBucket.values) bucket: 0,
  };
  final dayReportCounts = List<int>.filled(7, 0);
  final dayBucketCounts = List<Map<CrowdConditionBucket, int>>.generate(
    7,
    (_) => <CrowdConditionBucket, int>{},
  );

  var totalReports = 0;

  for (final comment in comments) {
    final createdUtc = comment.created.toUtc();
    if (createdUtc.isBefore(cutoff)) continue;

    final matched = _extractBuckets(comment);
    if (matched.isEmpty) continue;

    totalReports += 1;
    for (final bucket in matched) {
      counts[bucket] = (counts[bucket] ?? 0) + 1;
    }

    final createdLocal = comment.created.toLocal();
    final createdDay = DateTime(
      createdLocal.year,
      createdLocal.month,
      createdLocal.day,
    );
    final daysAgo = todayLocal.difference(createdDay).inDays;
    final slotIndex = (6 - daysAgo).clamp(0, 6);
    dayReportCounts[slotIndex] += 1;
    for (final bucket in matched) {
      dayBucketCounts[slotIndex][bucket] =
          (dayBucketCounts[slotIndex][bucket] ?? 0) + 1;
    }
  }

  final daily = <CrowdDayBucket>[
    for (var i = 0; i < 7; i++)
      CrowdDayBucket(
        day: todayLocal.subtract(Duration(days: 6 - i)),
        reportCount: dayReportCounts[i],
        dominantCondition: _dominantBucket(dayBucketCounts[i]),
      ),
  ];

  return SevenDayConditionsSummary(
    totalReports: totalReports,
    counts: Map<CrowdConditionBucket, int>.unmodifiable(counts),
    dailyBreakdown: List<CrowdDayBucket>.unmodifiable(daily),
  );
}

Set<CrowdConditionBucket> _extractBuckets(Comment comment) {
  final buckets = <CrowdConditionBucket>{};
  var hasDrySeasonFallbackTag = false;

  for (final raw in comment.conditions) {
    final norm = stripRomanianDiacritics(raw.trim(), asciiOnly: false)
        .toLowerCase();
    if (norm.isEmpty) continue;

    final parsed = TrailCondition.fromWire(raw.trim());
    if (parsed == TrailCondition.mud || norm == 'noroi' || norm == 'mud') {
      buckets.add(CrowdConditionBucket.mud);
    } else if (parsed == TrailCondition.snow ||
        norm == 'zapada' ||
        norm == 'snow') {
      buckets.add(CrowdConditionBucket.snow);
    } else if (parsed == TrailCondition.ice ||
        norm == 'gheata' ||
        norm == 'ice' ||
        norm == 'polei') {
      buckets.add(CrowdConditionBucket.ice);
    } else if (norm == 'uscat' || norm == 'dry') {
      buckets.add(CrowdConditionBucket.dry);
    } else if (norm == 'vant' || norm == 'wind') {
      buckets.add(CrowdConditionBucket.wind);
    } else if (norm == 'ceata' || norm == 'fog') {
      buckets.add(CrowdConditionBucket.fog);
    } else if (parsed == TrailCondition.markingGood ||
        parsed == TrailCondition.springFlows) {
      hasDrySeasonFallbackTag = true;
    }
  }

  final text = stripRomanianDiacritics(
    comment.text.trim(),
    asciiOnly: false,
  ).toLowerCase();
  if (text.isNotEmpty) {
    if (_kDryPattern.hasMatch(text)) buckets.add(CrowdConditionBucket.dry);
    if (_kMudPattern.hasMatch(text)) buckets.add(CrowdConditionBucket.mud);
    if (_kSnowPattern.hasMatch(text)) buckets.add(CrowdConditionBucket.snow);
    if (_kIcePattern.hasMatch(text)) buckets.add(CrowdConditionBucket.ice);
    if (_kWindPattern.hasMatch(text)) buckets.add(CrowdConditionBucket.wind);
    if (_kFogPattern.hasMatch(text)) buckets.add(CrowdConditionBucket.fog);
  }

  final hasWetOrWinter =
      buckets.contains(CrowdConditionBucket.mud) ||
      buckets.contains(CrowdConditionBucket.snow) ||
      buckets.contains(CrowdConditionBucket.ice);
  if (hasDrySeasonFallbackTag && !hasWetOrWinter) {
    buckets.add(CrowdConditionBucket.dry);
  }

  return buckets;
}

CrowdConditionBucket? _dominantBucket(Map<CrowdConditionBucket, int> counts) {
  CrowdConditionBucket? best;
  var bestCount = 0;
  for (final bucket in CrowdConditionBucket.values) {
    final c = counts[bucket] ?? 0;
    if (c > bestCount) {
      bestCount = c;
      best = bucket;
    }
  }
  return best;
}

/// 7-day crowdsourced trail conditions summary card (Wave RD8-5 S3).
///
/// Strictly returns [SizedBox.shrink] when fewer than 3 matching condition
/// reports were recorded in the last 7 days.
class CrowdConditionsCard extends StatelessWidget {
  const CrowdConditionsCard({
    super.key,
    required this.comments,
    this.now,
  });

  final List<Comment> comments;
  final DateTime? now;

  static String _labelFor(AppLocalizations l10n, CrowdConditionBucket bucket) =>
      switch (bucket) {
        CrowdConditionBucket.dry => l10n.condition_label_dry,
        CrowdConditionBucket.mud => l10n.trail_condition_noroi,
        CrowdConditionBucket.snow => l10n.trail_condition_zapada,
        CrowdConditionBucket.ice => l10n.trail_condition_gheata,
        CrowdConditionBucket.wind => l10n.condition_label_wind,
        CrowdConditionBucket.fog => l10n.condition_label_fog,
      };

  static IconData _iconFor(CrowdConditionBucket bucket) => switch (bucket) {
    CrowdConditionBucket.dry => Icons.wb_sunny_outlined,
    CrowdConditionBucket.mud => Icons.water_drop_outlined,
    CrowdConditionBucket.snow => Icons.ac_unit_rounded,
    CrowdConditionBucket.ice => Icons.severe_cold_rounded,
    CrowdConditionBucket.wind => Icons.air_rounded,
    CrowdConditionBucket.fog => Icons.cloud_outlined,
  };

  static Color _accentFor(
    CrowdConditionBucket bucket,
    OutdoorTokens tokens,
    bool isDark,
  ) => switch (bucket) {
    CrowdConditionBucket.dry => tokens.statusSafe,
    CrowdConditionBucket.mud => tokens.statusWarning,
    CrowdConditionBucket.snow => tokens.statusInfo,
    CrowdConditionBucket.ice =>
      isDark ? HiikoTokens.darkSos : HiikoTokens.sos,
    CrowdConditionBucket.wind => tokens.actionPrimary,
    CrowdConditionBucket.fog => tokens.inkSecondary,
  };

  static String _shortWeekday(DateTime day, String localeTag) {
    try {
      final raw = DateFormat.E(localeTag).format(day).replaceAll('.', '').trim();
      if (raw.length <= 2) return raw;
      return raw.substring(0, 2);
    } catch (_) {
      const fallbacks = ['Lu', 'Ma', 'Mi', 'Jo', 'Vi', 'Sâ', 'Du'];
      return fallbacks[(day.weekday - 1).clamp(0, 6)];
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = aggregateSevenDayConditions(
      comments,
      now ?? DateTime.now(),
    );
    if (!summary.shouldDisplay) {
      return const SizedBox.shrink();
    }

    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final localeTag = Localizations.localeOf(context).toLanguageTag();

    final maxDaily = summary.dailyBreakdown.fold<int>(
      1,
      (acc, d) => math.max(acc, d.reportCount),
    );

    return Container(
      key: const ValueKey('crowd-conditions-card'),
      margin: const EdgeInsets.only(top: 10, bottom: 16),
      padding: const EdgeInsets.all(14),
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
        children: [
          Text(
            l10n.crowd_conditions_title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontFamily: HiikoTokens.fontFamily,
              fontWeight: FontWeight.w800,
              color: tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            l10n.crowd_conditions_subtitle(summary.totalReports),
            style: HiikoTokens.numbers.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: tokens.inkSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final bucket in CrowdConditionBucket.values)
                _BucketChip(
                  icon: _iconFor(bucket),
                  label: _labelFor(l10n, bucket),
                  count: summary.counts[bucket] ?? 0,
                  accent: _accentFor(bucket, tokens, isDark),
                  tokens: tokens,
                  isDark: isDark,
                ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            key: const ValueKey('crowd-conditions-7day-row'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            decoration: BoxDecoration(
              color: isDark ? HiikoTokens.darkBackground : HiikoTokens.sage,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: tokens.hairlineBorder,
                width: tokens.borderWidth,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final slot in summary.dailyBreakdown)
                  Expanded(
                    child: _DayBarCell(
                      weekday: _shortWeekday(slot.day, localeTag),
                      count: slot.reportCount,
                      fraction: slot.reportCount == 0
                          ? 0.0
                          : (slot.reportCount / maxDaily).clamp(0.25, 1.0),
                      barColor: slot.dominantCondition != null
                          ? _accentFor(slot.dominantCondition!, tokens, isDark)
                          : tokens.actionPrimary,
                      tokens: tokens,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BucketChip extends StatelessWidget {
  const _BucketChip({
    required this.icon,
    required this.label,
    required this.count,
    required this.accent,
    required this.tokens,
    required this.isDark,
  });

  final IconData icon;
  final String label;
  final int count;
  final Color accent;
  final OutdoorTokens tokens;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final active = count > 0;
    final bg = active
        ? (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint)
        : tokens.surfaceElevated;
    final border = active ? accent.withValues(alpha: 0.45) : tokens.hairlineBorder;
    final fg = active ? tokens.inkPrimary : tokens.inkSecondary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border, width: tokens.borderWidth),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: active ? accent : tokens.inkSecondary),
          const SizedBox(width: 5),
          Text(
            '$label · $count',
            style: HiikoTokens.numbers.copyWith(
              fontSize: 12,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayBarCell extends StatelessWidget {
  const _DayBarCell({
    required this.weekday,
    required this.count,
    required this.fraction,
    required this.barColor,
    required this.tokens,
  });

  final String weekday;
  final int count;
  final double fraction;
  final Color barColor;
  final OutdoorTokens tokens;

  @override
  Widget build(BuildContext context) {
    const maxBarHeight = 28.0;
    final barHeight = count == 0 ? 4.0 : (maxBarHeight * fraction).clamp(6.0, maxBarHeight);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          count > 0 ? '$count' : '·',
          maxLines: 1,
          overflow: TextOverflow.clip,
          style: HiikoTokens.numbers.copyWith(
            fontSize: 10,
            fontWeight: count > 0 ? FontWeight.w700 : FontWeight.w500,
            color: count > 0 ? tokens.inkPrimary : tokens.inkSecondary,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: maxBarHeight,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: 12,
              height: barHeight,
              decoration: BoxDecoration(
                color: count > 0
                    ? barColor
                    : tokens.hairlineBorder.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          weekday,
          maxLines: 1,
          overflow: TextOverflow.clip,
          style: TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: tokens.inkSecondary,
          ),
        ),
      ],
    );
  }
}
