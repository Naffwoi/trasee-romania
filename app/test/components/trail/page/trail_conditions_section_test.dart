import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/trail_conditions_section.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';

class _StubComments extends CommentNotifier {
  _StubComments(this._items);
  final List<Comment> _items;

  @override
  Future<List<Comment>> build(String trailId) async => _items;
}

Trail _sampleTrail() => Trail(
  id: 'tr-cond-1',
  name: 'Piatra Mare',
  lat: 45.55,
  lon: 25.64,
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
);

Comment _comment({
  required String id,
  required String author,
  required DateTime created,
  List<String> conditions = const [],
}) => Comment(
  id: id,
  text: 'Trail note',
  author: author,
  trail: 'tr-cond-1',
  created: created,
  updated: created,
  conditions: conditions,
);

Widget _wrap({
  required Trail trail,
  required DateTime now,
  required List<Comment> comments,
  TrailLiveSummary? liveSummary,
  Locale locale = const Locale('ro'),
}) {
  final liveKey = TrailLiveKey(trail.id, lat: trail.lat, lon: trail.lon);
  return ProviderScope(
    overrides: [
      trailLiveClockProvider.overrideWithValue(() => now),
      commentProvider(trail.id).overrideWith(() => _StubComments(comments)),
      trailLiveSummaryProvider(liveKey).overrideWith((ref) async => liveSummary),
    ],
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: TrailConditionsSection(trail: trail)),
    ),
  );
}

void main() {
  final now = DateTime.utc(2026, 11, 20, 12, 0);

  testWidgets('hides cleanly when no comments, reports, or hazards', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(trail: _sampleTrail(), now: now, comments: const []),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('trail-conditions-today')), findsNothing);
  });

  testWidgets(
    'tallies comments inside 72h, ignores older than 72h, and renders located reports and env hazards',
    (tester) async {
      final comments = [
        _comment(
          id: 'c1',
          author: 'a1',
          created: now.subtract(const Duration(hours: 5)),
          conditions: ['noroi', 'marcaj_bun'],
        ),
        _comment(
          id: 'c2',
          author: 'a2',
          created: now.subtract(const Duration(hours: 20)),
          conditions: ['noroi'],
        ),
        // Outside 72h window — should NOT be counted.
        _comment(
          id: 'c3',
          author: 'a3',
          created: now.subtract(const Duration(hours: 80)),
          conditions: ['zapada'],
        ),
      ];

      final liveSummary = TrailLiveSummary(
        trailId: 'tr-cond-1',
        activeHikers30m: 3,
        reports: [
          TrailReportModel(
            id: 'r1',
            trailId: 'tr-cond-1',
            category: TrailReportCategory.fallenTreeTerrain,
            kind: 'hazard',
            isPermanent: false,
            lat: 45.55,
            lon: 25.64,
            alongTrackM: 2500,
            confirmCount: 1,
            createdAt: now.subtract(const Duration(hours: 2)),
            expiresAt: now.add(const Duration(days: 5)),
          ),
        ],
        envHazards: const [
          TrailEnvHazardModel(
            id: 'hz-1',
            hazardType: 'wildfire',
            severity: 'danger',
            title: 'Incendiu de vegetație la 1.2 km',
          ),
        ],
      );

      await tester.pumpWidget(
        _wrap(
          trail: _sampleTrail(),
          now: now,
          comments: comments,
          liveSummary: liveSummary,
          locale: const Locale('ro'),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('ro'));
      expect(find.byKey(const ValueKey('trail-conditions-today')), findsOneWidget);
      expect(find.text(l10n.trail_conditions_today), findsOneWidget);
      // 2 recent comment authors (+ possibly located report) => hikers >= 2
      expect(find.textContaining('drumeți'), findsOneWidget);
      // Counted chips inside 72h
      expect(find.text('${l10n.trail_condition_noroi} · 2'), findsOneWidget);
      expect(
        find.text('${l10n.trail_condition_marcaj_bun} · 1'),
        findsOneWidget,
      );
      // Outside 72h excluded
      expect(find.textContaining(l10n.trail_condition_zapada), findsNothing);
      // Located report at km 2,5
      expect(find.textContaining('la km 2,5 · 1'), findsOneWidget);
      // Env hazard chip
      expect(find.text('Incendiu de vegetație la 1.2 km'), findsOneWidget);
    },
  );
}
