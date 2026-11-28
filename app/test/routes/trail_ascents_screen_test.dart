import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_leaderboard.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';
import 'package:hiiko/provider/trail/trail_leaderboard_provider.dart';
import 'package:hiiko/routes/trail_ascents_screen.dart';

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubSummitLogs extends SummitLogListNotifier {
  _StubSummitLogs(this._logs);
  final List<SummitLog> _logs;

  @override
  Future<List<SummitLog>> build(String trailId) async => _logs;
}

void main() {
  testWidgets(
    'TrailAscentsScreen displays full leaderboard (>5 rows) and SummitLogList',
    (tester) async {
      final trail = Trail(
        id: 'tr-asc-screen',
        name: 'Vf. Moldoveanu',
        created: DateTime.utc(2026, 1, 1),
        updated: DateTime.utc(2026, 1, 1),
      );
      final rows = List.generate(
        7,
        (i) => LeaderboardRow(
          rank: i + 1,
          actor: LeaderboardActor(
            id: 'a-$i',
            username: 'Climber ${i + 1}',
            preferredUsername: 'climber${i + 1}',
          ),
          summitLogId: 'sl-$i',
          date: '2026-11-18',
          ascentSeconds: 4000 + i * 300,
        ),
      );
      final lb = TrailLeaderboard(
        trailId: trail.id,
        period: LeaderboardPeriod.month,
        totalAscents: 7,
        rows: rows,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            unitProvider.overrideWithValue('metric'),
            trailLeaderboardProvider(trail.id, LeaderboardPeriod.month)
                .overrideWith((ref) async => lb),
            trailLeaderboardProvider(trail.id, LeaderboardPeriod.all)
                .overrideWith((ref) async => lb),
            summitLogListProvider(trail.id).overrideWith(
              () => _StubSummitLogs([
                SummitLog(
                  id: 'sl-a',
                  collectionId: 'summit_logs',
                  collectionName: 'summit_logs',
                  created: DateTime.utc(2026, 11, 18),
                  updated: DateTime.utc(2026, 11, 18),
                  author: 'a-0',
                  trail: trail.id,
                  date: '2026-11-18',
                  text: 'Summit log entry text',
                ),
              ]),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: TrailAscentsScreen(trail: trail),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.ascents_title), findsOneWidget);
      expect(find.text('Climber 1'), findsOneWidget);
      expect(find.text('Climber 7'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Summit log entry text'),
        200,
      );
      expect(find.text('Summit log entry text'), findsOneWidget);
    },
  );
}
