import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/trail_ascents_section.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_leaderboard.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';
import 'package:hiiko/provider/trail/trail_leaderboard_provider.dart';
import 'package:hiiko/routes/trail_ascents_screen.dart';
import 'package:hiiko/models/summit_log.dart';

class _StubAuth extends Auth {
  _StubAuth(this._user);
  final UserEntity? _user;

  @override
  UserEntity? build() => _user;
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubSummitLogs extends SummitLogListNotifier {
  @override
  Future<List<SummitLog>> build(String trailId) async => const [];
}

Trail _sampleTrail() => Trail(
  id: 'tr-asc-1',
  name: 'Vf. Omu',
  ascentCount: 12,
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
);

UserEntity _signedInUser() => UserEntity(
  id: 'u-me',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-me',
  username: 'Ana Munte',
  preferredUsername: 'ana',
  email: 'ana@example.com',
  avatar: '',
  iri: '',
  serverUrl: 'https://trasee.skillfy.ro',
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
);

List<LeaderboardRow> _sampleRows() => List.generate(
  6,
  (i) => LeaderboardRow(
    rank: i + 1,
    actor: LeaderboardActor(
      id: i == 2 ? 'actor-me' : 'actor-${i + 1}',
      username: i == 2 ? 'Ana Munte' : 'Hiker ${i + 1}',
      preferredUsername: i == 2 ? 'ana' : 'hiker${i + 1}',
    ),
    summitLogId: 'sl-${i + 1}',
    date: '2026-11-18',
    ascentSeconds: 3600 + i * 600,
  ),
);

Widget _wrap({
  required Trail trail,
  required TrailLeaderboard leaderboard,
  UserEntity? user,
  Locale locale = const Locale('en'),
}) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(() => _StubAuth(user)),
      onlineStatusProvider.overrideWith(_StubOnline.new),
      summitLogListProvider(trail.id).overrideWith(_StubSummitLogs.new),
      trailLeaderboardProvider(trail.id, LeaderboardPeriod.month).overrideWith(
        (ref) async => leaderboard,
      ),
      trailLeaderboardProvider(trail.id, LeaderboardPeriod.all).overrideWith(
        (ref) async => leaderboard,
      ),
      trailLeaderboardProvider(trail.id, LeaderboardPeriod.friends)
          .overrideWith((ref) async => leaderboard),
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
      home: Scaffold(
        body: SingleChildScrollView(child: TrailAscentsSection(trail: trail)),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'renders top 5 rows, personal best with improvement callout, and Friends tab for signed-in user',
    (tester) async {
      final lb = TrailLeaderboard(
        trailId: 'tr-asc-1',
        period: LeaderboardPeriod.month,
        totalAscents: 12,
        rows: _sampleRows(),
        me: const LeaderboardMe(
          rank: 3,
          total: 12,
          bestSeconds: 4800, // 1 h 20
          lastSeconds: 4800, // latest == best
          previousSeconds: 5400, // 10 min slower previously
        ),
      );

      await tester.pumpWidget(
        _wrap(trail: _sampleTrail(), leaderboard: lb, user: _signedInUser()),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.ascents_title), findsOneWidget);
      expect(find.text(l10n.ascents_count(12)), findsOneWidget);

      // Personal best card
      expect(
        find.text(l10n.ascents_my_best(l10n.ascents_peak_fallback)),
        findsOneWidget,
      );
      expect(find.text('1 h 20'), findsWidgets);
      expect(find.text(l10n.ascents_faster(10)), findsOneWidget);
      expect(find.text(l10n.ascents_rank(3, 12)), findsOneWidget);

      // Signed-in sees Friends segment
      expect(find.text(l10n.ascents_month), findsOneWidget);
      expect(find.text(l10n.ascents_all), findsOneWidget);
      expect(find.text(l10n.ascents_friends), findsOneWidget);

      // Top 5 only (6th hidden in section)
      expect(find.text('Hiker 1'), findsOneWidget);
      expect(find.text('Ana Munte'), findsOneWidget);
      expect(find.text(l10n.ascents_you), findsOneWidget);
      expect(find.text('Hiker 5'), findsOneWidget);
      expect(find.text('Hiker 6'), findsNothing);

      // Rules footnote
      expect(
        find.text(l10n.ascents_rules(l10n.ascents_peak_fallback)),
        findsOneWidget,
      );

      // See all pushes TrailAscentsScreen
      await tester.tap(find.text(l10n.ascents_see_all));
      await tester.pumpAndSettle();
      expect(find.byType(TrailAscentsScreen), findsOneWidget);
    },
  );

  testWidgets(
    'hides improvement callout when latest != best and hides Friends tab for guests',
    (tester) async {
      final lb = TrailLeaderboard(
        trailId: 'tr-asc-1',
        period: LeaderboardPeriod.month,
        totalAscents: 5,
        rows: _sampleRows().take(3).toList(),
        me: const LeaderboardMe(
          rank: 3,
          total: 5,
          bestSeconds: 4800,
          lastSeconds: 5100, // latest != best
          previousSeconds: 5400,
        ),
      );

      await tester.pumpWidget(
        _wrap(trail: _sampleTrail(), leaderboard: lb, user: null),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.ascents_friends), findsNothing);
      expect(find.textContaining('faster than last time'), findsNothing);
    },
  );
}
