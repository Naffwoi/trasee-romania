import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/trail_conditions_strip.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/util/live/trail_conditions.dart';

void main() {
  final now = DateTime.utc(2026, 11, 20, 12, 0);

  group('summarizeTrailConditions', () {
    test('counts mud, fallen tree, snow, and flowing spring within 24h', () {
      final reports = [
        TrailReportModel(
          id: 'mud_1',
          category: TrailReportCategory.iceMud,
          kind: 'hazard',
          isPermanent: false,
          lat: 45.5,
          lon: 25.5,
          createdAt: now.subtract(const Duration(hours: 2)),
          lastConfirmedAt: now.subtract(const Duration(hours: 2)),
          expiresAt: now.add(const Duration(hours: 46)),
        ),
        TrailReportModel(
          id: 'tree_1',
          category: TrailReportCategory.fallenTreeTerrain,
          kind: 'hazard',
          isPermanent: false,
          lat: 45.5,
          lon: 25.5,
          createdAt: now.subtract(const Duration(hours: 6)),
          lastConfirmedAt: now.subtract(const Duration(hours: 6)),
          expiresAt: now.add(const Duration(days: 10)),
        ),
        TrailReportModel(
          id: 'snow_1',
          category: TrailReportCategory.snow,
          kind: 'hazard',
          isPermanent: false,
          lat: 45.5,
          lon: 25.5,
          createdAt: now.subtract(const Duration(hours: 10)),
          lastConfirmedAt: now.subtract(const Duration(hours: 10)),
          expiresAt: now.add(const Duration(hours: 62)),
        ),
        TrailReportModel(
          id: 'snow_2',
          category: TrailReportCategory.snow,
          kind: 'hazard',
          isPermanent: false,
          lat: 45.5,
          lon: 25.5,
          createdAt: now.subtract(const Duration(hours: 20)),
          lastConfirmedAt: now.subtract(const Duration(hours: 20)),
          expiresAt: now.add(const Duration(hours: 52)),
        ),
        // Confirmed spring within 24h -> counted as water.
        TrailReportModel(
          id: 'spring_ok',
          category: TrailReportCategory.spring,
          kind: 'landmark_permanent',
          isPermanent: true,
          conditionStatus: 'active',
          lat: 45.5,
          lon: 25.5,
          createdAt: now.subtract(const Duration(days: 30)),
          lastConfirmedAt: now.subtract(const Duration(hours: 4)),
        ),
        // Dry spring within 24h -> NOT counted as water.
        TrailReportModel(
          id: 'spring_dry',
          category: TrailReportCategory.spring,
          kind: 'landmark_permanent',
          isPermanent: true,
          conditionStatus: 'dry_or_closed',
          lat: 45.5,
          lon: 25.5,
          createdAt: now.subtract(const Duration(days: 30)),
          lastConfirmedAt: now.subtract(const Duration(hours: 1)),
        ),
        // Permanent spring with no recent confirmation (>24h) -> NOT counted.
        TrailReportModel(
          id: 'spring_old',
          category: TrailReportCategory.spring,
          kind: 'landmark_permanent',
          isPermanent: true,
          conditionStatus: 'active',
          lat: 45.5,
          lon: 25.5,
          createdAt: now.subtract(const Duration(hours: 30)),
          lastConfirmedAt: now.subtract(const Duration(hours: 30)),
        ),
        // Older than 24h snow -> NOT counted.
        TrailReportModel(
          id: 'snow_old',
          category: TrailReportCategory.snow,
          kind: 'hazard',
          isPermanent: false,
          lat: 45.5,
          lon: 25.5,
          createdAt: now.subtract(const Duration(hours: 26)),
          lastConfirmedAt: now.subtract(const Duration(hours: 26)),
          expiresAt: now.add(const Duration(hours: 46)),
        ),
      ];

      final summary = summarizeTrailConditions(reports, now);
      expect(summary.mudCount, 1);
      expect(summary.treeCount, 1);
      expect(summary.snowCount, 2);
      expect(summary.waterCount, 1);
      expect(summary.hikerCount, 5);
      expect(summary.hasAny, isTrue);
    });

    test('returns hasAny == false when no qualifying reports exist', () {
      final summary = summarizeTrailConditions(const [], now);
      expect(summary.hasAny, isFalse);
      expect(summary.mudCount, 0);
      expect(summary.treeCount, 0);
      expect(summary.snowCount, 0);
      expect(summary.waterCount, 0);
      expect(summary.hikerCount, 0);
    });
  });

  group('TrailConditionsStrip', () {
    testWidgets('hides when all counts are 0', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: TrailConditionsStrip(reports: const [], now: now),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('trail-conditions-strip')), findsNothing);
    });

    testWidgets('renders 4 icons with counts and grey styling for 0 counts', (
      tester,
    ) async {
      final reports = [
        TrailReportModel(
          id: 'snow_1',
          category: TrailReportCategory.snow,
          kind: 'hazard',
          isPermanent: false,
          lat: 45.5,
          lon: 25.5,
          createdAt: now.subtract(const Duration(hours: 1)),
          lastConfirmedAt: now.subtract(const Duration(hours: 1)),
          expiresAt: now.add(const Duration(hours: 71)),
        ),
        TrailReportModel(
          id: 'snow_2',
          category: TrailReportCategory.snow,
          kind: 'hazard',
          isPermanent: false,
          lat: 45.5,
          lon: 25.5,
          createdAt: now.subtract(const Duration(hours: 2)),
          lastConfirmedAt: now.subtract(const Duration(hours: 2)),
          expiresAt: now.add(const Duration(hours: 70)),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: TrailConditionsStrip(reports: reports, now: now),
          ),
        ),
      );

      final l10n = lookupAppLocalizations(const Locale('ro'));
      expect(find.byKey(const ValueKey('trail-conditions-strip')), findsOneWidget);
      expect(find.text(l10n.conditions_title), findsOneWidget);
      expect(find.text(l10n.conditions_from(2)), findsOneWidget);
      expect(find.text(l10n.conditions_mud), findsOneWidget);
      expect(find.text(l10n.conditions_tree), findsOneWidget);
      expect(find.text(l10n.conditions_snow), findsOneWidget);
      expect(find.text(l10n.conditions_water), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('0'), findsNWidgets(3));
    });
  });
}
