import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/comment_card.dart';
import 'package:hiiko/components/trail/summit_log_card.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';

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

Actor _actor({
  required String username,
  required String preferredUsername,
  String? domain,
}) => Actor(
  id: 'a-1',
  collectionId: 'actors',
  collectionName: 'actors',
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
  username: username,
  preferredUsername: preferredUsername,
  domain: domain,
  iri: '',
  inbox: '',
  publicKey: '',
  lastFetched: '',
  user: 'u-1',
);

Widget _wrap(
  Widget child, {
  Locale locale = const Locale('ro'),
  List<SummitLog> summitLogs = const [],
  String trailId = 'tr-1',
  double textScale = 1.0,
}) => ProviderScope(
  overrides: [
    authProvider.overrideWith(_StubAuth.new),
    onlineStatusProvider.overrideWith(_StubOnline.new),
    unitProvider.overrideWithValue('metric'),
    summitLogListProvider(trailId).overrideWith(
      () => _StubSummitLogs(summitLogs),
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
    locale: locale,
    builder: (context, home) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
      ),
      child: home!,
    ),
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(12), child: child),
    ),
  ),
);

void main() {
  test('Comment JSON round-trips verified_summit_log_id cleanly', () {
    final json = <String, dynamic>{
      'id': 'c-json-1',
      'text': 'Superb',
      'author': 'a-1',
      'trail': 'tr-1',
      'created': '2026-11-20T10:00:00.000Z',
      'updated': '2026-11-20T10:00:00.000Z',
      'gps_verified': true,
      'coverage_ratio': 0.91,
      'verified_summit_log_id': 'sl-99',
    };
    final parsed = Comment.fromJson(json);
    expect(parsed.verifiedSummitLogId, 'sl-99');
    expect(parsed.toJson()['verified_summit_log_id'], 'sl-99');

    final withoutField = Comment.fromJson(Map<String, dynamic>.from(json)
      ..remove('verified_summit_log_id'));
    expect(withoutField.verifiedSummitLogId, isNull);
  });

  testWidgets(
    'CommentCard fixes @username header, renders rating + condition chips + plain text',
    (tester) async {
      final comment = Comment(
        id: 'c-1',
        text: 'Traseu curat și bine marcat.',
        author: 'a-1',
        trail: 'tr-1',
        created: DateTime.now().subtract(const Duration(hours: 2)),
        updated: DateTime.now().subtract(const Duration(hours: 2)),
        rating: 4,
        conditions: const ['marcaj_bun', 'noroi'],
        expand: CommentExpand(
          author: _actor(
            username: 'Ioana Pop',
            preferredUsername: 'ioana',
            domain: 'munte.ro',
          ),
        ),
      );

      await tester.pumpWidget(_wrap(CommentCard(comment: comment)));
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('ro'));
      // Fixed header: display name + @preferredUsername@domain (never ioana@ioana)
      expect(find.textContaining('Ioana Pop'), findsOneWidget);
      expect(find.textContaining('@ioana@munte.ro'), findsOneWidget);
      expect(find.textContaining('ioana@ioana'), findsNothing);

      // Condition chips
      expect(find.text(l10n.trail_condition_marcaj_bun), findsOneWidget);
      expect(find.text(l10n.trail_condition_noroi), findsOneWidget);

      // Plain text rendered directly without flutter_html
      expect(find.text('Traseu curat și bine marcat.'), findsOneWidget);
      expect(find.byType(Html), findsNothing);
      expect(
        find.byKey(const ValueKey('comment-view-hike-c-1')),
        findsNothing,
      );
    },
  );

  testWidgets('CommentCard renders Html for federated HTML markup', (
    tester,
  ) async {
    final comment = Comment(
      id: 'c-2',
      text: '<p>Federated <b>note</b></p>',
      author: 'a-1',
      trail: 'tr-1',
      created: DateTime.now().subtract(const Duration(hours: 1)),
      updated: DateTime.now().subtract(const Duration(hours: 1)),
      iri: 'https://remote.example/notes/1',
      expand: CommentExpand(
        author: _actor(username: 'Remote', preferredUsername: 'remote'),
      ),
    );

    await tester.pumpWidget(_wrap(CommentCard(comment: comment)));
    await tester.pumpAndSettle();

    expect(find.byType(Html), findsOneWidget);
    expect(find.textContaining('@remote'), findsOneWidget);
    expect(find.textContaining('remote@remote'), findsNothing);
  });

  testWidgets('SummitLogCard fixes @username header bug', (tester) async {
    final log = SummitLog(
      id: 'sl-1',
      collectionId: 'summit_logs',
      collectionName: 'summit_logs',
      created: DateTime.utc(2026, 11, 19),
      updated: DateTime.utc(2026, 11, 19),
      author: 'a-1',
      trail: 'tr-1',
      date: '2026-11-19',
      text: 'Great summit',
      expand: SummitLogExpand(
        author: _actor(username: 'Mihai', preferredUsername: 'mihai'),
      ),
    );

    await tester.pumpWidget(_wrap(SummitLogCard(summitLog: log)));
    await tester.pumpAndSettle();

    expect(find.textContaining('Mihai'), findsOneWidget);
    expect(find.textContaining('@mihai'), findsOneWidget);
    expect(find.textContaining('mihai@mihai'), findsNothing);
    expect(find.byKey(const ValueKey('summit-log-verified-badge')), findsNothing);
  });

  testWidgets('CommentCard renders green verifiedReviewBadge when gpsVerified is true', (
    tester,
  ) async {
    final l10n = lookupAppLocalizations(const Locale('ro'));
    final verifiedComment = Comment(
      id: 'c-v1',
      text: 'Superb!',
      author: 'a-1',
      trail: 'tr-1',
      created: DateTime.now(),
      updated: DateTime.now(),
      rating: 5,
      gpsVerified: true,
      coverageRatio: 0.88,
      expand: CommentExpand(
        author: _actor(username: 'Ioana', preferredUsername: 'ioana'),
      ),
    );

    await tester.pumpWidget(_wrap(CommentCard(comment: verifiedComment)));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('comment-verified-badge')), findsOneWidget);
    expect(find.text(l10n.verifiedReviewBadge(88)), findsOneWidget);
  });

  testWidgets('SummitLogCard renders verifiedCompletionBadge when gpsVerified or ascentVerified', (
    tester,
  ) async {
    final l10n = lookupAppLocalizations(const Locale('ro'));
    final gpsLog = SummitLog(
      id: 'sl-v1',
      collectionId: 'summit_logs',
      collectionName: 'summit_logs',
      created: DateTime.utc(2026, 11, 19),
      updated: DateTime.utc(2026, 11, 19),
      author: 'a-1',
      trail: 'tr-1',
      date: '2026-11-19',
      gpsVerified: true,
      coverageRatio: 0.82,
    );

    await tester.pumpWidget(_wrap(SummitLogCard(summitLog: gpsLog)));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('summit-log-verified-badge')), findsOneWidget);
    expect(find.text(l10n.verifiedCompletionBadge), findsOneWidget);

    final ascentLog = gpsLog.copyWith(gpsVerified: false, ascentVerified: true);
    await tester.pumpWidget(_wrap(SummitLogCard(summitLog: ascentLog)));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('summit-log-verified-badge')), findsOneWidget);
  });

  testWidgets(
    'CommentCard renders "Vezi tura lui Dan" link when verifiedSummitLogId is present and invokes callback or opens verified hike sheet',
    (tester) async {
      final l10n = lookupAppLocalizations(const Locale('ro'));
      var customTapped = false;
      final comment = Comment(
        id: 'c-hike-1',
        text: 'Vedere excelentă pe creastă.',
        author: 'a-1',
        trail: 'tr-1',
        created: DateTime.utc(2026, 11, 20),
        updated: DateTime.utc(2026, 11, 20),
        rating: 5,
        gpsVerified: true,
        coverageRatio: 0.94,
        verifiedSummitLogId: 'sl-dan-1',
        expand: CommentExpand(
          author: _actor(username: 'Dan Ionescu', preferredUsername: 'dan'),
        ),
      );

      // Custom callback path
      await tester.pumpWidget(
        _wrap(
          CommentCard(
            comment: comment,
            onViewVerifiedHike: () => customTapped = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final linkFinder = find.byKey(const ValueKey('comment-view-hike-c-hike-1'));
      expect(linkFinder, findsOneWidget);
      expect(find.text(l10n.review_view_author_hike('Dan')), findsOneWidget);
      expect(tester.getSize(linkFinder).height, greaterThanOrEqualTo(48));

      await tester.tap(linkFinder);
      await tester.pump();
      expect(customTapped, isTrue);

      // Default sheet path with matching SummitLog
      final matchedLog = SummitLog(
        id: 'sl-dan-1',
        collectionId: 'summit_logs',
        collectionName: 'summit_logs',
        created: DateTime.utc(2026, 11, 20),
        updated: DateTime.utc(2026, 11, 20),
        author: 'a-1',
        trail: 'tr-1',
        date: '2026-11-20',
        text: 'Zăpadă proaspătă peste 2000 m.',
        distance: 11200,
        elevationGain: 780,
        duration: 14400,
        gpsVerified: true,
        coverageRatio: 0.94,
        expand: SummitLogExpand(
          author: _actor(username: 'Dan Ionescu', preferredUsername: 'dan'),
        ),
      );

      await tester.pumpWidget(
        _wrap(
          CommentCard(comment: comment),
          summitLogs: [matchedLog],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(linkFinder);
      await tester.pumpAndSettle();

      expect(find.text(l10n.review_verified_hike_title), findsOneWidget);
      expect(find.text(l10n.review_verified_hike_coverage(94)), findsOneWidget);
      expect(find.text('11,2 km'), findsOneWidget);
      expect(find.text('↑ 780 m'), findsOneWidget);
      expect(find.text('4:00:00'), findsOneWidget);
      expect(find.text('Zăpadă proaspătă peste 2000 m.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('verified-hike-sheet-close-btn')));
      await tester.pumpAndSettle();

      // Honest cached fallback when summit log list is empty (never invents metrics)
      await tester.pumpWidget(_wrap(CommentCard(comment: comment)));
      await tester.pumpAndSettle();
      await tester.tap(linkFinder);
      await tester.pumpAndSettle();

      expect(find.text(l10n.review_verified_hike_title), findsOneWidget);
      expect(find.text(l10n.review_verified_hike_coverage(94)), findsOneWidget);
      expect(find.text('11,2 km'), findsNothing);
    },
  );

  testWidgets('CommentCard has zero overflow at 320x568@1.3x', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final comment = Comment(
      id: 'c-narrow',
      text: 'Comentariu cu text suficient de lung pentru un ecran îngust.',
      author: 'a-1',
      trail: 'tr-1',
      created: DateTime.now().subtract(const Duration(hours: 3)),
      updated: DateTime.now().subtract(const Duration(hours: 1)),
      rating: 5,
      gpsVerified: true,
      coverageRatio: 0.9,
      verifiedSummitLogId: 'sl-1',
      conditions: const ['marcaj_bun', 'izvorul_curge'],
      expand: CommentExpand(
        author: _actor(
          username: 'Alexandru Popescu',
          preferredUsername: 'alexandru',
          domain: 'munte.ro',
        ),
      ),
    );

    await tester.pumpWidget(_wrap(CommentCard(comment: comment), textScale: 1.3));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final moreFinder = find.byKey(const ValueKey('comment-more-btn-c-narrow'));
    expect(tester.widget<IconButton>(moreFinder).tooltip, isNotEmpty);
    expect(tester.getSize(moreFinder).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(moreFinder).height, greaterThanOrEqualTo(48));
  });
}
