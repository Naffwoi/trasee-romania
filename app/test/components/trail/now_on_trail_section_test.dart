import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/live/report_category_icon.dart';
import 'package:hiiko/components/trail/page/now_on_trail_section.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';
import 'package:hiiko/theme/theme.dart';

Trail _sampleTrail() => Trail(
  id: 'trail-now-1',
  name: 'Bușteni – Vârful Omu',
  lat: 45.44,
  lon: 25.45,
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
);

Widget _wrap({
  required Widget child,
  required DateTime now,
  Locale locale = const Locale('ro'),
  ThemeData? theme,
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: [
      trailLiveClockProvider.overrideWithValue(() => now),
    ],
    child: MaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      builder: (context, inner) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
          child: inner!,
        );
      },
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  final now = DateTime.utc(2026, 11, 26, 10, 0);

  group('HourlyCrowdPoint & TrailLiveSummary.hourlyCrowd', () {
    test('parses camelCase and snake_case hourlyCrowd, round-trips toJson and copyWith', () {
      final empty = TrailLiveSummary.fromJson(const <String, dynamic>{
        'trailId': 'tr-1',
        'activeHikers30m': 0,
      });
      expect(empty.hourlyCrowd, isEmpty);

      final parsed = TrailLiveSummary.fromJson(const <String, dynamic>{
        'trailId': 'tr-1',
        'activeHikers30m': 5,
        'hourlyCrowd': [
          {'hour': 8, 'avgHikers': 3},
          {'hour': 11, 'avg_hikers': 9},
          {'hour': 25, 'avgHikers': 4}, // invalid hour ignored
          {'hour': -1, 'avgHikers': 4}, // invalid hour ignored
        ],
      });

      expect(parsed.hourlyCrowd, hasLength(2));
      expect(parsed.hourlyCrowd[0], const HourlyCrowdPoint(hour: 8, avgHikers: 3));
      expect(parsed.hourlyCrowd[1], const HourlyCrowdPoint(hour: 11, avgHikers: 9));

      final encoded = parsed.toJson();
      final reparsed = TrailLiveSummary.fromJson(encoded);
      expect(reparsed.hourlyCrowd, parsed.hourlyCrowd);

      final copied = parsed.copyWith(
        hourlyCrowd: const [HourlyCrowdPoint(hour: 14, avgHikers: 6)],
      );
      expect(copied.hourlyCrowd, hasLength(1));
      expect(copied.hourlyCrowd.single.hour, 14);
      expect(copied.hourlyCrowd.single.avgHikers, 6);
    });
  });

  group('RD11-4 NowOnTrailSection', () {
    testWidgets(
      'renders Nimeni acum, anonymous note, empty alerts state, and hides busy hours when empty or below floor',
      (tester) async {
        final summary = const TrailLiveSummary(
          trailId: 'trail-now-1',
          activeHikers30m: 0,
          hourlyCrowd: [
            HourlyCrowdPoint(hour: 9, avgHikers: 0),
            HourlyCrowdPoint(hour: 10, avgHikers: 2),
          ],
        );

        await tester.pumpWidget(
          _wrap(
            now: now,
            child: NowOnTrailSection(
              trail: _sampleTrail(),
              summaryOverride: summary,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('now-on-trail-section')), findsOneWidget);
        expect(find.text('Acum pe traseu'), findsOneWidget);
        expect(find.text('Nimeni acum'), findsOneWidget);
        expect(
          find.text('Număr anonim — nu arătăm cine e pe traseu.'),
          findsNothing,
        );
        expect(find.text('Nicio alertă activă acum.'), findsOneWidget);
        expect(find.text('Când e aglomerat'), findsNothing);
        expect(
          find.byKey(const ValueKey('now-on-trail-busy-hours')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'renders prominent tabular count, busy hours chart (>= 3), active reports with votes, and permanent points without emoji',
      (tester) async {
        final voted = <(String, TrailReportVoteType)>[];
        final summary = TrailLiveSummary(
          trailId: 'trail-now-1',
          activeHikers30m: 7,
          hourlyCrowd: const [
            HourlyCrowdPoint(hour: 8, avgHikers: 4),
            HourlyCrowdPoint(hour: 10, avgHikers: 9),
            HourlyCrowdPoint(hour: 12, avgHikers: 12),
            HourlyCrowdPoint(hour: 15, avgHikers: 5),
          ],
          reports: [
            TrailReportModel(
              id: 'rep-bear',
              trailId: 'trail-now-1',
              category: TrailReportCategory.bear,
              kind: 'hazard',
              isPermanent: false,
              note: 'Ursoaică văzută lângă izvor',
              lat: 45.441,
              lon: 25.451,
              confirmCount: 2,
              dismissCount: 0,
              createdAt: now.subtract(const Duration(minutes: 40)),
              lastConfirmedAt: now.subtract(const Duration(minutes: 20)),
              expiresAt: now.add(const Duration(hours: 2, minutes: 20)),
            ),
            TrailReportModel(
              id: 'rep-expired',
              trailId: 'trail-now-1',
              category: TrailReportCategory.snow,
              kind: 'hazard',
              isPermanent: false,
              note: 'Expired report should stay hidden',
              lat: 45.442,
              lon: 25.452,
              expiresAt: now.subtract(const Duration(minutes: 5)),
            ),
            const TrailReportModel(
              id: 'rep-spring',
              trailId: 'trail-now-1',
              category: TrailReportCategory.spring,
              kind: 'landmark_permanent',
              isPermanent: true,
              note: 'Apă rece la 1600 m',
              lat: 45.443,
              lon: 25.453,
            ),
          ],
        );

        await tester.pumpWidget(
          _wrap(
            now: now,
            child: NowOnTrailSection(
              trail: _sampleTrail(),
              summaryOverride: summary,
              onVoteReport: (report, vote) async {
                voted.add((report.id, vote));
                return report.applyLocalVote(vote, now: now);
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Acum pe traseu'), findsOneWidget);
        expect(find.text('7'), findsOneWidget);
        expect(find.text('7 drumeți pe traseu acum'), findsOneWidget);
        expect(
          find.text('Număr anonim — nu arătăm cine e pe traseu.'),
          findsNothing,
        );

        // Busy hours shown since >= 3.
        expect(
          find.byKey(const ValueKey('now-on-trail-busy-hours')),
          findsOneWidget,
        );
        expect(find.text('Când e aglomerat'), findsOneWidget);
        expect(
          find.text(
            'Media ultimelor 14 zile · orele cu puțini drumeți nu se afișează.',
          ),
          findsOneWidget,
        );

        // Active temporary report shown with ReportCategoryIcon and zero emoji.
        expect(find.byType(ReportCategoryIcon), findsWidgets);
        expect(find.text('🐻'), findsNothing);
        expect(find.text('💧'), findsNothing);
        expect(find.text('Urs'), findsOneWidget);
        expect(find.text('Ursoaică văzută lângă izvor'), findsOneWidget);
        expect(find.textContaining('expiră în 2h 20m'), findsOneWidget);
        expect(find.text('2 confirmări · 0 nu mai e'), findsOneWidget);
        expect(find.text('Expired report should stay hidden'), findsNothing);

        // Permanent point rendered.
        expect(find.text('Puncte pe traseu'), findsOneWidget);
        expect(find.textContaining('Izvor'), findsOneWidget);
        expect(find.textContaining('Apă rece la 1600 m'), findsOneWidget);

        // Vote confirm updates optimistically and shows neutral thanks copy.
        final confirmBtn = find.byKey(
          const ValueKey('now-on-trail-vote-confirm-rep-bear'),
        );
        expect(confirmBtn, findsOneWidget);
        await tester.ensureVisible(confirmBtn);
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        expect(voted, [('rep-bear', TrailReportVoteType.confirm)]);
        expect(find.text('3 confirmări · 0 nu mai e'), findsOneWidget);
        expect(
          find.text('Mulțumim, confirmarea ta ajută comunitatea.'),
          findsOneWidget,
        );
        expect(find.textContaining('Ai ajutat'), findsNothing);
      },
    );

    testWidgets(
      'zero RenderFlex overflow at 320x568 textScale 1.3 in light and dark modes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final summary = TrailLiveSummary(
          trailId: 'trail-now-1',
          activeHikers30m: 24,
          hourlyCrowd: const [
            HourlyCrowdPoint(hour: 6, avgHikers: 3),
            HourlyCrowdPoint(hour: 9, avgHikers: 10),
            HourlyCrowdPoint(hour: 12, avgHikers: 18),
            HourlyCrowdPoint(hour: 15, avgHikers: 11),
            HourlyCrowdPoint(hour: 19, avgHikers: 4),
          ],
          reports: [
            TrailReportModel(
              id: 'rep-long',
              trailId: 'trail-now-1',
              category: TrailReportCategory.fallenTreeTerrain,
              kind: 'hazard',
              isPermanent: false,
              note: 'Copac mare doborât de vânt peste potecă în zona stâncoasă',
              lat: 45.441,
              lon: 25.451,
              confirmCount: 12,
              dismissCount: 2,
              expiresAt: now.add(const Duration(days: 3)),
            ),
            const TrailReportModel(
              id: 'rep-shelter',
              trailId: 'trail-now-1',
              category: TrailReportCategory.shelter,
              kind: 'landmark_permanent',
              isPermanent: true,
              note: 'Refugiu curat cu 8 locuri',
              lat: 45.445,
              lon: 25.455,
            ),
          ],
        );

        for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
          await tester.pumpWidget(
            _wrap(
              now: now,
              theme: theme,
              textScale: 1.3,
              child: NowOnTrailSection(
                trail: _sampleTrail(),
                summaryOverride: summary,
                onVoteReport: (report, vote) async =>
                    report.applyLocalVote(vote, now: now),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
