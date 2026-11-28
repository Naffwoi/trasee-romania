import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/community/reel_page.dart';
import 'package:hiiko/components/trail/comment_card.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/community_post.dart';
import 'package:hiiko/models/community_reel_item.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_methods_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/community/community_feed_providers.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/notifications/notification_providers.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/profile/profile_provider.dart';
import 'package:hiiko/routes/community_screen.dart';
import 'package:hiiko/util/account_gate.dart';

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

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
}

class _StubOwnProfile extends OwnProfile {
  @override
  Future<Actor> build() async => Actor.mock().copyWith(followingCount: 1);
}

class _StubUnreadCount extends UnreadNotificationCountNotifier {
  @override
  Future<int> build() async => 0;

  @override
  Future<void> refresh() async {}
}

class _StubFeedNotifier extends CommunityFeedNotifier {
  _StubFeedNotifier(super.tab, this._state);
  final CommunityFeedState _state;

  @override
  Future<CommunityFeedState> build() async => _state;
}

class _StubReelsNotifier extends CommunityReelsNotifier {
  _StubReelsNotifier(super.tab, this._state);
  final CommunityReelsState _state;

  @override
  Future<CommunityReelsState> build() async => _state;
}

UserEntity _signedInUser() => UserEntity(
  id: 'u-me',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-me',
  username: 'ion',
  preferredUsername: 'ion',
  email: 'ion@example.ro',
  iri: 'https://trasee.skillfy.ro/u/ion',
  serverUrl: 'https://trasee.skillfy.ro',
  created: DateTime(2026),
  updated: DateTime(2026),
);

Dio _mockDio(
  Future<Response<dynamic>> Function(RequestOptions options) handler,
) {
  final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, interceptorHandler) async {
        try {
          final res = await handler(options);
          interceptorHandler.resolve(res);
        } on DioException catch (e) {
          interceptorHandler.reject(e);
        }
      },
    ),
  );
  return dio;
}

void main() {
  testWidgets(
    'CommunityScreen: blocking an author via post "..." menu hides all posts by that author immediately',
    (tester) async {
      final requests = <RequestOptions>[];
      final dio = _mockDio((options) async {
        requests.add(options);
        return Response(
          requestOptions: options,
          statusCode: 201,
          data: {'id': 'blk-1', 'blocked': 'actor-troll'},
        );
      });

      final posts = [
        CommunityPost(
          id: 't-1',
          kind: CommunityPostKind.trail,
          trailId: 't-1',
          authorId: 'actor-troll',
          authorName: 'Troll',
          authorHandle: 'troll',
          title: 'Postare Troll 1',
          created: DateTime.now().subtract(const Duration(hours: 1)),
          completed: true,
        ),
        CommunityPost(
          id: 't-2',
          kind: CommunityPostKind.trail,
          trailId: 't-2',
          authorId: 'actor-troll',
          authorName: 'Troll',
          authorHandle: 'troll',
          title: 'Postare Troll 2',
          created: DateTime.now().subtract(const Duration(hours: 2)),
          completed: true,
        ),
        CommunityPost(
          id: 't-3',
          kind: CommunityPostKind.trail,
          trailId: 't-3',
          authorId: 'actor-good',
          authorName: 'Ana',
          authorHandle: 'ana',
          title: 'Postare Ana',
          created: DateTime.now().subtract(const Duration(hours: 3)),
          completed: true,
        ),
      ];

      final router = GoRouter(
        initialLocation: '/community',
        routes: [
          GoRoute(
            path: '/community',
            builder: (context, state) => const CommunityScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth(_signedInUser())),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            apiProvider.overrideWith(() => _StubApi(dio)),
            ownProfileProvider.overrideWith(_StubOwnProfile.new),
            unreadNotificationCountProvider.overrideWith(_StubUnreadCount.new),
            unitProvider.overrideWithValue('metric'),
            accountGateProvider.overrideWithValue((_, _, _) async => true),
            authMethodsProvider.overrideWith(
              (ref) async => const AuthMethods(oauthProviders: [], signupDisabled: false),
            ),
            communityFeedProvider(CommunityTab.friends).overrideWith(
              () => _StubFeedNotifier(
                CommunityTab.friends,
                CommunityFeedState(items: posts, page: 1, totalPages: 1),
              ),
            ),
            communityFeedProvider(CommunityTab.nearby).overrideWith(
              () => _StubFeedNotifier(
                CommunityTab.nearby,
                const CommunityFeedState(items: [], page: 1, totalPages: 1),
              ),
            ),
            communityFeedProvider(CommunityTab.country).overrideWith(
              () => _StubFeedNotifier(
                CommunityTab.country,
                const CommunityFeedState(items: [], page: 1, totalPages: 1),
              ),
            ),
            communityReelsProvider(CommunityTab.friends).overrideWith(
              () => _StubReelsNotifier(
                CommunityTab.friends,
                CommunityReelsState(
                  items: [
                    for (final p in posts)
                      ...CommunityReelItem.flattenFromPost(p),
                  ],
                ),
              ),
            ),
            communityReelsProvider(CommunityTab.nearby).overrideWith(
              () => _StubReelsNotifier(
                CommunityTab.nearby,
                const CommunityReelsState(items: []),
              ),
            ),
            communityReelsProvider(CommunityTab.country).overrideWith(
              () => _StubReelsNotifier(
                CommunityTab.country,
                const CommunityReelsState(items: []),
              ),
            ),
            trailPeakHeadlineProvider('').overrideWith((ref) async => null),
            commentCountProvider('t-1').overrideWith((ref) async => 0),
            commentCountProvider('t-2').overrideWith((ref) async => 0),
            commentCountProvider('t-3').overrideWith((ref) async => 0),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch from default Reels mode to classic list mode so all 3 PostCards are rendered.
      await tester.tap(find.byKey(const Key('community-view-mode-toggle')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Postare Troll 1'), findsOneWidget);
      expect(find.textContaining('Postare Troll 2'), findsOneWidget);
      expect(find.textContaining('Postare Ana'), findsOneWidget);

      // Tap "..." menu on Troll's first post.
      await tester.tap(find.byKey(const ValueKey('post-more-btn-t-1')));
      await tester.pumpAndSettle();

      // Tap Block action in bottom sheet.
      await tester.tap(find.byKey(const ValueKey('moderation-action-block')));
      await tester.pumpAndSettle();

      // Confirm block dialog.
      await tester.tap(find.byKey(const ValueKey('moderation-block-confirm')));
      await tester.pumpAndSettle();

      // Both of Troll's posts disappear immediately, Ana's post remains.
      expect(find.textContaining('Postare Troll 1'), findsNothing);
      expect(find.textContaining('Postare Troll 2'), findsNothing);
      expect(find.textContaining('Postare Ana'), findsOneWidget);
      expect(requests.any((r) => r.path == '/moderation/blocks' && r.method == 'POST'), isTrue);
    },
  );

  testWidgets(
    'CommunityScreen (Reels default): blocking an author via reel "..." menu hides all reels by that author immediately',
    (tester) async {
      final requests = <RequestOptions>[];
      final dio = _mockDio((options) async {
        requests.add(options);
        return Response(
          requestOptions: options,
          statusCode: 201,
          data: {'id': 'blk-reels-1', 'blocked': 'actor-troll'},
        );
      });

      final reels = [
        CommunityReelItem(
          id: 'sl-1_0',
          summitLogId: 'sl-1',
          trailId: 't-1',
          trailName: 'Reel Troll 1',
          authorId: 'actor-troll',
          authorName: 'Troll',
          authorHandle: 'troll',
          created: DateTime.now().subtract(const Duration(hours: 1)),
        ),
        CommunityReelItem(
          id: 'sl-2_0',
          summitLogId: 'sl-2',
          trailId: 't-2',
          trailName: 'Reel Troll 2',
          authorId: 'actor-troll',
          authorName: 'Troll',
          authorHandle: 'troll',
          created: DateTime.now().subtract(const Duration(hours: 2)),
        ),
        CommunityReelItem(
          id: 'sl-3_0',
          summitLogId: 'sl-3',
          trailId: 't-3',
          trailName: 'Reel Ana',
          authorId: 'actor-good',
          authorName: 'Ana',
          authorHandle: 'ana',
          created: DateTime.now().subtract(const Duration(hours: 3)),
        ),
      ];

      final router = GoRouter(
        initialLocation: '/community',
        routes: [
          GoRoute(
            path: '/community',
            builder: (context, state) => const CommunityScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth(_signedInUser())),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            apiProvider.overrideWith(() => _StubApi(dio)),
            ownProfileProvider.overrideWith(_StubOwnProfile.new),
            unreadNotificationCountProvider.overrideWith(_StubUnreadCount.new),
            unitProvider.overrideWithValue('metric'),
            accountGateProvider.overrideWithValue((_, _, _) async => true),
            authMethodsProvider.overrideWith(
              (ref) async =>
                  const AuthMethods(oauthProviders: [], signupDisabled: false),
            ),
            communityReelsProvider(CommunityTab.friends).overrideWith(
              () => _StubReelsNotifier(
                CommunityTab.friends,
                CommunityReelsState(items: reels),
              ),
            ),
            communityReelsProvider(CommunityTab.nearby).overrideWith(
              () => _StubReelsNotifier(
                CommunityTab.nearby,
                const CommunityReelsState(items: []),
              ),
            ),
            communityReelsProvider(CommunityTab.country).overrideWith(
              () => _StubReelsNotifier(
                CommunityTab.country,
                const CommunityReelsState(items: []),
              ),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reel Troll 1'), findsOneWidget);

      await tester.longPress(find.byType(ReelPage));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('moderation-action-block')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('moderation-block-confirm')));
      await tester.pumpAndSettle();

      // Both Troll reels vanish immediately and Ana's reel becomes active.
      expect(find.text('Reel Troll 1'), findsNothing);
      expect(find.text('Reel Troll 2'), findsNothing);
      expect(find.text('Reel Ana'), findsOneWidget);
      expect(
        requests.any((r) => r.path == '/moderation/blocks' && r.method == 'POST'),
        isTrue,
      );
    },
  );

  testWidgets(
    'CommentCard: report menu submits /moderation/reports and hides the reported comment',
    (tester) async {
      final requests = <RequestOptions>[];
      final dio = _mockDio((options) async {
        requests.add(options);
        return Response(
          requestOptions: options,
          statusCode: 201,
          data: {
            'id': 'rep-c1',
            'target_type': 'comment',
            'target_id': 'c-1',
            'reason': 'spam',
            'status': 'open',
            'open_report_count': 1,
            'hidden': false,
          },
        );
      });

      final comment = Comment(
        id: 'c-1',
        text: 'Reclamă nedorită',
        author: 'actor-spammer',
        trail: 'tr-1',
        created: DateTime.now().subtract(const Duration(minutes: 10)),
        updated: DateTime.now().subtract(const Duration(minutes: 10)),
        expand: CommentExpand(
          author: Actor.mock().copyWith(
            id: 'actor-spammer',
            username: 'Spammer',
            preferredUsername: 'spammer',
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth(_signedInUser())),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            apiProvider.overrideWith(() => _StubApi(dio)),
            accountGateProvider.overrideWithValue((_, _, _) async => true),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(body: CommentCard(comment: comment)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reclamă nedorită'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('comment-more-btn-c-1')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('moderation-action-report')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('moderation-reason-spam')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('moderation-report-submit')));
      await tester.pumpAndSettle();

      expect(find.text('Reclamă nedorită'), findsNothing);
      expect(
        requests.any(
          (r) =>
              r.path == '/moderation/reports' &&
              r.method == 'POST' &&
              (r.data as Map)['target_type'] == 'comment' &&
              (r.data as Map)['target_id'] == 'c-1' &&
              (r.data as Map)['reason'] == 'spam',
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'CommentCard: long-press block hides all comments by blocked author while keeping others',
    (tester) async {
      final dio = _mockDio((options) async {
        return Response(
          requestOptions: options,
          statusCode: 201,
          data: {'id': 'blk-2', 'blocked': 'actor-abusive'},
        );
      });

      final c1 = Comment(
        id: 'c-10',
        text: 'Comentariu abuziv 1',
        author: 'actor-abusive',
        trail: 'tr-1',
        created: DateTime.now(),
        updated: DateTime.now(),
        expand: CommentExpand(
          author: Actor.mock().copyWith(
            id: 'actor-abusive',
            username: 'Bad',
            preferredUsername: 'bad',
          ),
        ),
      );
      final c2 = Comment(
        id: 'c-11',
        text: 'Comentariu abuziv 2',
        author: 'actor-abusive',
        trail: 'tr-1',
        created: DateTime.now(),
        updated: DateTime.now(),
        expand: CommentExpand(
          author: Actor.mock().copyWith(
            id: 'actor-abusive',
            username: 'Bad',
            preferredUsername: 'bad',
          ),
        ),
      );
      final c3 = Comment(
        id: 'c-12',
        text: 'Comentariu util',
        author: 'actor-kind',
        trail: 'tr-1',
        created: DateTime.now(),
        updated: DateTime.now(),
        expand: CommentExpand(
          author: Actor.mock().copyWith(
            id: 'actor-kind',
            username: 'Elena',
            preferredUsername: 'elena',
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth(_signedInUser())),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            apiProvider.overrideWith(() => _StubApi(dio)),
            accountGateProvider.overrideWithValue((_, _, _) async => true),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: Column(
                children: [
                  CommentCard(comment: c1),
                  CommentCard(comment: c2),
                  CommentCard(comment: c3),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Comentariu abuziv 1'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('moderation-action-block')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('moderation-block-confirm')));
      await tester.pumpAndSettle();

      expect(find.text('Comentariu abuziv 1'), findsNothing);
      expect(find.text('Comentariu abuziv 2'), findsNothing);
      expect(find.text('Comentariu util'), findsOneWidget);
    },
  );
}
