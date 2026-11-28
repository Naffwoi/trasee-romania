import 'package:flutter/foundation.dart' show immutable;
import 'package:hiiko/models/journal/hike_summary.dart';

/// Comparison window for [SeasonComparisonCalculator].
enum SeasonCompareMode { yearToDate, fullSeason }

/// Aggregated activity totals for a single calendar season year.
@immutable
class SeasonPeriodTotals {
  const SeasonPeriodTotals({
    required this.year,
    required this.distanceKm,
    required this.elevationGainM,
    required this.activityCount,
    required this.winterDays,
    required this.longestStreakDays,
  });

  final int year;
  final double distanceKm;
  final double elevationGainM;
  final int activityCount;
  final int winterDays;
  final int longestStreakDays;
}

/// Year-over-year comparison summary for [currentSeason] vs [previousSeason].
@immutable
class SeasonComparisonSummary {
  const SeasonComparisonSummary({
    required this.mode,
    required this.referenceDate,
    required this.currentSeason,
    required this.previousSeason,
    this.recentCompanions = const [],
  });

  final SeasonCompareMode mode;
  final DateTime referenceDate;
  final SeasonPeriodTotals currentSeason;
  final SeasonPeriodTotals previousSeason;
  final List<({String name, int daysCount})> recentCompanions;
}

/// Pure calculator comparing year `Y` against `Y - 1` (`K4-3`).
class SeasonComparisonCalculator {
  const SeasonComparisonCalculator._();

  /// Computes a [SeasonComparisonSummary] comparing `referenceDate.year` (`Y`)
  /// and `Y - 1` across [hikes].
  ///
  /// When [mode] is [SeasonCompareMode.yearToDate], both `Y` and `Y - 1` are
  /// filtered strictly to local calendar dates where
  /// `month < ref.month || (month == ref.month && day <= ref.day)`.
  ///
  /// Optional [winterHikeKeys] marks hikes as winter-tagged even outside
  /// calendar winter months (12, 1, 2, 3). Optional [companionsByHikeKey]
  /// counts unique activity days per companion in the current season period.
  static SeasonComparisonSummary calculate(
    List<HikeSummary> hikes, {
    required DateTime referenceDate,
    SeasonCompareMode mode = SeasonCompareMode.yearToDate,
    Set<String>? winterHikeKeys,
    Map<String, Iterable<String>>? companionsByHikeKey,
  }) {
    final localRef = referenceDate.toLocal();
    final currentYear = localRef.year;
    final previousYear = currentYear - 1;

    final current = _aggregatePeriod(
      hikes,
      targetYear: currentYear,
      localRef: localRef,
      mode: mode,
      winterHikeKeys: winterHikeKeys,
    );
    final previous = _aggregatePeriod(
      hikes,
      targetYear: previousYear,
      localRef: localRef,
      mode: mode,
      winterHikeKeys: winterHikeKeys,
    );

    final companions = companionsByHikeKey == null || companionsByHikeKey.isEmpty
        ? const <({String name, int daysCount})>[]
        : _aggregateCompanions(
            current.matchedHikes,
            companionsByHikeKey: companionsByHikeKey,
          );

    return SeasonComparisonSummary(
      mode: mode,
      referenceDate: referenceDate,
      currentSeason: current.totals,
      previousSeason: previous.totals,
      recentCompanions: companions,
    );
  }

  static ({SeasonPeriodTotals totals, List<(HikeSummary, DateTime)> matchedHikes})
      _aggregatePeriod(
    List<HikeSummary> hikes, {
    required int targetYear,
    required DateTime localRef,
    required SeasonCompareMode mode,
    required Set<String>? winterHikeKeys,
  }) {
    var distanceKm = 0.0;
    var elevationGainM = 0.0;
    var activityCount = 0;
    final activeDays = <(int, int, int)>{};
    final winterDays = <(int, int, int)>{};
    final matchedHikes = <(HikeSummary, DateTime)>[];

    for (final hike in hikes) {
      final localDate = hike.date.toLocal();
      if (localDate.year != targetYear) continue;

      if (mode == SeasonCompareMode.yearToDate &&
          !_isOnOrBeforeYtd(localDate, localRef)) {
        continue;
      }

      activityCount++;
      matchedHikes.add((hike, localDate));

      if (hike.distanceM.isFinite && hike.distanceM > 0) {
        distanceKm += hike.distanceM / 1000.0;
      }
      if (hike.elevationGainM.isFinite && hike.elevationGainM > 0) {
        elevationGainM += hike.elevationGainM;
      }

      final dayKey = (localDate.year, localDate.month, localDate.day);
      activeDays.add(dayKey);

      final isCalendarWinter =
          localDate.month == 12 ||
          localDate.month == 1 ||
          localDate.month == 2 ||
          localDate.month == 3;
      final isTaggedWinter = winterHikeKeys?.contains(hike.key) ?? false;
      if (isCalendarWinter || isTaggedWinter) {
        winterDays.add(dayKey);
      }
    }

    return (
      totals: SeasonPeriodTotals(
        year: targetYear,
        distanceKm: distanceKm,
        elevationGainM: elevationGainM,
        activityCount: activityCount,
        winterDays: winterDays.length,
        longestStreakDays: _longestConsecutiveDays(activeDays),
      ),
      matchedHikes: matchedHikes,
    );
  }

  static bool _isOnOrBeforeYtd(DateTime candidate, DateTime ref) {
    return candidate.month < ref.month ||
        (candidate.month == ref.month && candidate.day <= ref.day);
  }

  static int _longestConsecutiveDays(Set<(int, int, int)> uniqueDays) {
    if (uniqueDays.isEmpty) return 0;
    final sortedUtcDays = [
      for (final (y, m, d) in uniqueDays) DateTime.utc(y, m, d),
    ]..sort();

    var longest = 1;
    var current = 1;
    for (var i = 1; i < sortedUtcDays.length; i++) {
      final diffDays = sortedUtcDays[i].difference(sortedUtcDays[i - 1]).inDays;
      if (diffDays == 1) {
        current++;
        if (current > longest) longest = current;
      } else if (diffDays > 1) {
        current = 1;
      }
    }
    return longest;
  }

  static List<({String name, int daysCount})> _aggregateCompanions(
    List<(HikeSummary, DateTime)> matchedHikes, {
    required Map<String, Iterable<String>> companionsByHikeKey,
  }) {
    final daysByCompanion = <String, Set<(int, int, int)>>{};

    for (final (hike, localDate) in matchedHikes) {
      final names = companionsByHikeKey[hike.key];
      if (names == null) continue;
      final dayKey = (localDate.year, localDate.month, localDate.day);
      for (final rawName in names) {
        final name = rawName.trim();
        if (name.isEmpty) continue;
        daysByCompanion.putIfAbsent(name, () => <(int, int, int)>{}).add(dayKey);
      }
    }

    final result = [
      for (final entry in daysByCompanion.entries)
        (name: entry.key, daysCount: entry.value.length),
    ]..sort((a, b) {
        final byCount = b.daysCount.compareTo(a.daysCount);
        if (byCount != 0) return byCount;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    return List<({String name, int daysCount})>.unmodifiable(result);
  }
}
