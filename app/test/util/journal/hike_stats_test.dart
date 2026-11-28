import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/util/journal/hike_stats.dart';

HikeSummary _hike({
  required String key,
  required DateTime date,
  double distanceM = 10000,
  double gainM = 500,
}) {
  return HikeSummary(
    key: key,
    name: key,
    date: date,
    distanceM: distanceM,
    elevationGainM: gainM,
    track: const [],
    source: HikeSource.trail,
    updated: date,
  );
}

void main() {
  group('buildJournalStats', () {
    test('counts year totals only for now.year while kmByYear sums all years', () {
      final now = DateTime(2026, 11, 20);
      final hikes = [
        _hike(
          key: 'h1',
          date: DateTime(2024, 7, 10),
          distanceM: 15000,
          gainM: 900,
        ),
        _hike(
          key: 'h2',
          date: DateTime(2025, 8, 1),
          distanceM: 22500,
          gainM: 1200,
        ),
        _hike(
          key: 'h3',
          date: DateTime(2026, 6, 14),
          distanceM: 12000,
          gainM: 750,
        ),
        _hike(
          key: 'h4',
          date: DateTime(2026, 10, 3),
          distanceM: 8500,
          gainM: 450,
        ),
      ];
      final peaks = [
        ClimbedPeak(
          name: 'Vârful Omu',
          lat: 45.44572,
          lon: 25.45628,
          ele: 2505,
          firstDate: DateTime(2026, 6, 14),
        ),
      ];

      final stats = buildJournalStats(
        hikes,
        peaks,
        {'bucegi', 'fagaras'},
        now,
        totalMassifs: 32,
        partial: true,
      );

      expect(stats.year, 2026);
      expect(stats.hikesThisYear, 2);
      expect(stats.kmThisYear, closeTo(20.5, 1e-6));
      expect(stats.gainThisYear, closeTo(1200, 1e-6));
      expect(stats.kmByYear, isA<SplayTreeMap<int, double>>());
      expect(stats.kmByYear.keys.toList(), [2024, 2025, 2026]);
      expect(stats.kmByYear[2024], closeTo(15.0, 1e-6));
      expect(stats.kmByYear[2025], closeTo(22.5, 1e-6));
      expect(stats.kmByYear[2026], closeTo(20.5, 1e-6));
      expect(stats.peaks, hasLength(1));
      expect(stats.massifIdsDone, {'bucegi', 'fagaras'});
      expect(stats.totalMassifs, 32);
      expect(stats.partial, isTrue);
    });

    test('builds 7 MonthCells from now-3 to now+3 normalized across year boundaries', () {
      final now = DateTime(2026, 11, 20);
      final hikes = [
        _hike(key: 'aug', date: DateTime(2026, 8, 5)),
        _hike(key: 'oct', date: DateTime(2026, 10, 31)),
        _hike(key: 'nov', date: DateTime(2026, 11, 1)),
        // Future-dated entry should not mark future cell as completed hike
        _hike(key: 'dec_future', date: DateTime(2026, 12, 15)),
      ];

      final stats = buildJournalStats(hikes, const [], const {}, now);

      expect(stats.months, hasLength(7));
      expect(
        stats.months.map((m) => (m.month.year, m.month.month)).toList(),
        [
          (2026, 8),
          (2026, 9),
          (2026, 10),
          (2026, 11),
          (2026, 12),
          (2027, 1),
          (2027, 2),
        ],
      );
      expect(stats.months.map((m) => m.isFuture).toList(), [
        false,
        false,
        false,
        false,
        true,
        true,
        true,
      ]);
      expect(stats.months.map((m) => m.hasHike).toList(), [
        true,
        false,
        true,
        true,
        false,
        false,
        false,
      ]);

      // Also verify January normalization backwards into previous year
      final janNow = DateTime(2026, 1, 15);
      final janStats = buildJournalStats(
        [_hike(key: 'nov25', date: DateTime(2025, 11, 9))],
        const [],
        const {},
        janNow,
      );
      expect(
        janStats.months.map((m) => (m.month.year, m.month.month)).toList(),
        [
          (2025, 10),
          (2025, 11),
          (2025, 12),
          (2026, 1),
          (2026, 2),
          (2026, 3),
          (2026, 4),
        ],
      );
      expect(janStats.months[1].hasHike, isTrue);
    });

    test('computes monthStreak ending at current or previous month and breaks on gaps', () {
      final now = DateTime(2026, 11, 20);

      // Board example: Aug-Nov 2026 with now = 2026-11-20 -> 4
      final boardStats = buildJournalStats(
        [
          _hike(key: 'aug', date: DateTime(2026, 8, 12)),
          _hike(key: 'sep', date: DateTime(2026, 9, 3)),
          _hike(key: 'oct', date: DateTime(2026, 10, 18)),
          _hike(key: 'nov', date: DateTime(2026, 11, 2)),
        ],
        const [],
        const {},
        now,
      );
      expect(boardStats.monthStreak, 4);

      // Current month empty -> streak ends at previous month (Aug-Oct -> 3)
      final prevMonthStats = buildJournalStats(
        [
          _hike(key: 'aug', date: DateTime(2026, 8, 12)),
          _hike(key: 'sep', date: DateTime(2026, 9, 3)),
          _hike(key: 'oct', date: DateTime(2026, 10, 18)),
        ],
        const [],
        const {},
        now,
      );
      expect(prevMonthStats.monthStreak, 3);

      // Both current and previous month empty -> 0
      final staleStats = buildJournalStats(
        [
          _hike(key: 'aug', date: DateTime(2026, 8, 12)),
          _hike(key: 'sep', date: DateTime(2026, 9, 3)),
        ],
        const [],
        const {},
        now,
      );
      expect(staleStats.monthStreak, 0);

      // Gap breaks streak (Aug, Oct, Nov -> 2)
      final gappedStats = buildJournalStats(
        [
          _hike(key: 'aug', date: DateTime(2026, 8, 12)),
          _hike(key: 'oct', date: DateTime(2026, 10, 18)),
          _hike(key: 'nov', date: DateTime(2026, 11, 2)),
        ],
        const [],
        const {},
        now,
      );
      expect(gappedStats.monthStreak, 2);

      // Crosses year boundary (Nov 2025, Dec 2025, Jan 2026 with now = 2026-01-10 -> 3)
      final crossYearStats = buildJournalStats(
        [
          _hike(key: 'nov25', date: DateTime(2025, 11, 20)),
          _hike(key: 'dec25', date: DateTime(2025, 12, 28)),
          _hike(key: 'jan26', date: DateTime(2026, 1, 4)),
        ],
        const [],
        const {},
        DateTime(2026, 1, 10),
      );
      expect(crossYearStats.monthStreak, 3);
    });
  });

  group('everestPhrase', () {
    test('returns belowEverest and rounded percentage below 8849 m', () {
      final zero = everestPhrase(0);
      expect(zero.belowEverest, isTrue);
      expect(zero.pct, 0);

      final half = everestPhrase(4424.5);
      expect(half.belowEverest, isTrue);
      expect(half.pct, 50);

      final almost = everestPhrase(8000);
      expect(almost.belowEverest, isTrue);
      expect(almost.pct, 90);
    });

    test('computes whole and fractional Everest buckets at and above 8849 m', () {
      // Board check: 11260 m -> whole: 1, frac: 'third'
      final board = everestPhrase(11260);
      expect(board.belowEverest, isFalse);
      expect(board.whole, 1);
      expect(board.frac, 'third');

      // Exact 1 Everest -> rem = 0 < 0.15 -> (1, 'none')
      final exactOne = everestPhrase(8849);
      expect(exactOne.belowEverest, isFalse);
      expect(exactOne.whole, 1);
      expect(exactOne.frac, 'none');

      // rem = 0.50 -> 'half'
      final oneAndHalf = everestPhrase(8849 * 1.5);
      expect(oneAndHalf.belowEverest, isFalse);
      expect(oneAndHalf.whole, 1);
      expect(oneAndHalf.frac, 'half');

      // rem = 0.70 -> 'twothirds'
      final oneAndTwoThirds = everestPhrase(8849 * 1.7);
      expect(oneAndTwoThirds.belowEverest, isFalse);
      expect(oneAndTwoThirds.whole, 1);
      expect(oneAndTwoThirds.frac, 'twothirds');

      // rem = 0.90 >= 0.85 -> rolls up to (whole + 1, 'none')
      final rolledUp = everestPhrase(8849 * 1.9);
      expect(rolledUp.belowEverest, isFalse);
      expect(rolledUp.whole, 2);
      expect(rolledUp.frac, 'none');
    });
  });
}
