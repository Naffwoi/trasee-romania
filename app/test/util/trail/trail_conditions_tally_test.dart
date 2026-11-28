import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/util/trail/trail_conditions_tally.dart';

Comment _comment({
  required String id,
  required String author,
  required DateTime created,
  List<String> conditions = const [],
}) => Comment(
  id: id,
  text: '',
  author: author,
  trail: 't1',
  created: created,
  updated: created,
  conditions: conditions,
);

TrailReportModel _report({
  required String id,
  TrailReportCategory category = TrailReportCategory.fallenTreeTerrain,
  double lat = 45.51,
  double lon = 25.58,
  double? alongTrackM = 3200,
  String conditionStatus = 'active',
  DateTime? createdAt,
  DateTime? lastConfirmedAt,
  DateTime? expiresAt,
  bool isPermanent = false,
}) => TrailReportModel(
  id: id,
  trailId: 't1',
  category: category,
  kind: category.defaultKind,
  isPermanent: isPermanent,
  conditionStatus: conditionStatus,
  lat: lat,
  lon: lon,
  alongTrackM: alongTrackM,
  createdAt: createdAt,
  lastConfirmedAt: lastConfirmedAt,
  expiresAt: expiresAt,
);

void main() {
  group('tallyConditions', () {
    final now = DateTime.utc(2026, 11, 20, 12, 0);

    test('aggregates chips inside 72h window, sorts descending, counts distinct hikers', () {
      final comments = [
        _comment(
          id: 'c1',
          author: 'a1',
          created: now.subtract(const Duration(hours: 2)),
          conditions: ['noroi', 'marcaj_bun'],
        ),
        _comment(
          id: 'c2',
          author: 'a2',
          created: now.subtract(const Duration(hours: 24)),
          conditions: ['noroi', 'gheata'],
        ),
        // Same author a1 again within 72h — should not double-count hikers.
        _comment(
          id: 'c3',
          author: 'a1',
          created: now.subtract(const Duration(hours: 1)),
          conditions: ['noroi'],
        ),
        // Comment with no conditions — should not inflate hikers.
        _comment(
          id: 'c4',
          author: 'a3',
          created: now.subtract(const Duration(hours: 3)),
          conditions: const [],
        ),
        // Outside 72h window — must be excluded.
        _comment(
          id: 'c5',
          author: 'a4',
          created: now.subtract(const Duration(hours: 73)),
          conditions: ['zapada', 'noroi'],
        ),
      ];

      final tally = tallyConditions(comments, const [], now);
      expect(tally.chips, [
        (TrailCondition.mud, 3),
        (TrailCondition.markingGood, 1),
        (TrailCondition.ice, 1),
      ]);
      expect(tally.located, isEmpty);
      expect(tally.hikers, 2);
    });

    test('includes active located reports within window and filters expired/resolved/old ones', () {
      final reports = [
        _report(
          id: 'r1',
          category: TrailReportCategory.fallenTreeTerrain,
          alongTrackM: 3200,
          createdAt: now.subtract(const Duration(hours: 4)),
          expiresAt: now.add(const Duration(days: 10)),
        ),
        _report(
          id: 'r2',
          category: TrailReportCategory.bear,
          alongTrackM: 1500,
          createdAt: now.subtract(const Duration(hours: 1)),
          expiresAt: now.add(const Duration(hours: 2)),
        ),
        // Expired report — excluded.
        _report(
          id: 'r3',
          category: TrailReportCategory.bear,
          alongTrackM: 2000,
          createdAt: now.subtract(const Duration(hours: 5)),
          expiresAt: now.subtract(const Duration(hours: 2)),
        ),
        // Resolved report — excluded.
        _report(
          id: 'r4',
          category: TrailReportCategory.iceMud,
          conditionStatus: 'resolved',
          alongTrackM: 1000,
          createdAt: now.subtract(const Duration(hours: 1)),
          expiresAt: now.add(const Duration(hours: 20)),
        ),
        // Old permanent spring outside 72h window — excluded.
        _report(
          id: 'r5',
          category: TrailReportCategory.spring,
          isPermanent: true,
          alongTrackM: 4000,
          createdAt: now.subtract(const Duration(days: 30)),
          lastConfirmedAt: now.subtract(const Duration(days: 10)),
        ),
      ];

      final tally = tallyConditions(const [], reports, now);
      expect(tally.located.map((r) => r.id).toList(), ['r2', 'r1']);
      expect(tally.hikers, 2);
    });

    test('returns empty tally when nothing matches window', () {
      final tally = tallyConditions(const [], const [], now);
      expect(tally.chips, isEmpty);
      expect(tally.located, isEmpty);
      expect(tally.hikers, 0);
    });
  });
}
