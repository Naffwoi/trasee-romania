import 'dart:collection';

import 'package:hiiko/models/journal/hike_summary.dart';

/// Mount Everest elevation in metres used for vertical-climb milestones.
const double kEverestHeightM = 8849.0;

/// Pure aggregation of hike summaries, climbed peaks, and completed massifs
/// into [JournalStats] relative to [now].
JournalStats buildJournalStats(
  List<HikeSummary> hikes,
  List<ClimbedPeak> peaks,
  Set<String> massifIdsDone,
  DateTime now, {
  int totalMassifs = 32,
  bool partial = false,
}) {
  final currentYear = now.year;
  var hikesThisYear = 0;
  var kmThisYear = 0.0;
  var gainThisYear = 0.0;
  final kmByYear = SplayTreeMap<int, double>();
  final yearMonthsWithHikes = <(int, int)>{};

  for (final hike in hikes) {
    final year = hike.date.year;
    final month = hike.date.month;
    final km = hike.distanceM.isFinite && hike.distanceM > 0
        ? hike.distanceM / 1000.0
        : 0.0;
    final gain = hike.elevationGainM.isFinite && hike.elevationGainM > 0
        ? hike.elevationGainM
        : 0.0;

    kmByYear[year] = (kmByYear[year] ?? 0.0) + km;
    yearMonthsWithHikes.add((year, month));

    if (year == currentYear) {
      hikesThisYear++;
      kmThisYear += km;
      gainThisYear += gain;
    }
  }

  final months = <MonthCell>[
    for (var offset = -3; offset <= 3; offset++)
      () {
        final cellDate = DateTime(now.year, now.month + offset);
        final isFuture = offset > 0;
        final hasHike =
            !isFuture &&
            yearMonthsWithHikes.contains((cellDate.year, cellDate.month));
        return MonthCell(
          month: cellDate,
          hasHike: hasHike,
          isFuture: isFuture,
        );
      }(),
  ];

  final monthStreak = _computeMonthStreak(yearMonthsWithHikes, now);

  return JournalStats(
    year: currentYear,
    hikesThisYear: hikesThisYear,
    kmThisYear: kmThisYear,
    gainThisYear: gainThisYear,
    kmByYear: kmByYear,
    months: List<MonthCell>.unmodifiable(months),
    monthStreak: monthStreak,
    peaks: List<ClimbedPeak>.unmodifiable(peaks),
    massifIdsDone: Set<String>.unmodifiable(massifIdsDone),
    totalMassifs: totalMassifs,
    partial: partial,
  );
}

int _computeMonthStreak(Set<(int, int)> yearMonthsWithHikes, DateTime now) {
  final current = DateTime(now.year, now.month);
  var startOffset = 0;
  if (!yearMonthsWithHikes.contains((current.year, current.month))) {
    final prev = DateTime(now.year, now.month - 1);
    if (!yearMonthsWithHikes.contains((prev.year, prev.month))) {
      return 0;
    }
    startOffset = -1;
  }

  var streak = 0;
  var offset = startOffset;
  while (true) {
    final m = DateTime(now.year, now.month + offset);
    if (!yearMonthsWithHikes.contains((m.year, m.month))) {
      break;
    }
    streak++;
    offset--;
  }
  return streak;
}

/// Computes the Everest comparison parameters for [gainM] metres climbed.
///
/// - Below 8 849 m: `belowEverest: true`, `pct: (gainM / 8849 * 100).round()`.
/// - At or above 8 849 m: `belowEverest: false`, `whole` + fractional bucket
///   (`'none'`, `'third'`, `'half'`, `'twothirds'`), rolling up to
///   `(whole + 1, 'none')` when remainder `>= 0.85`.
({bool belowEverest, int pct, int whole, String frac}) everestPhrase(
  double gainM,
) {
  final safeGain = gainM.isFinite && gainM > 0 ? gainM : 0.0;
  if (safeGain < kEverestHeightM) {
    return (
      belowEverest: true,
      pct: (safeGain / kEverestHeightM * 100.0).round(),
      whole: 0,
      frac: 'none',
    );
  }

  final r = safeGain / kEverestHeightM;
  final whole = r.floor();
  final rem = r - whole;
  final pct = (r * 100.0).round();

  if (rem < 0.15) {
    return (belowEverest: false, pct: pct, whole: whole, frac: 'none');
  }
  if (rem < 0.42) {
    return (belowEverest: false, pct: pct, whole: whole, frac: 'third');
  }
  if (rem < 0.58) {
    return (belowEverest: false, pct: pct, whole: whole, frac: 'half');
  }
  if (rem < 0.85) {
    return (belowEverest: false, pct: pct, whole: whole, frac: 'twothirds');
  }
  return (belowEverest: false, pct: pct, whole: whole + 1, frac: 'none');
}
