import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/components/community/reel_page.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/community_reel_item.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_methods_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/community/community_feed_providers.dart';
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
  _StubOnline(this._online);
  final bool _online;

  @override
  bool build() => _online;
}

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
}

class _StubOwnProfile extends OwnProfile {
  _StubOwnProfile(this._actor);
  final Actor? _actor;

  @override
  Future<Actor> build() async {
    final a = _actor;
    if (a == null) throw const NotAuthenticatedException();
    return a;
  }
}

class _StubUnreadCount extends UnreadNotificationCountNotifier {
  @override
  Future<int> build() async => 0;

  @override
  Future<void> refresh() async {}
}

class _StubReelsNotifier extends CommunityReelsNotifier {
  _StubReelsNotifier(
    super.tab,
    this._state, {
    this.onLoadMore,
  });

  final CommunityReelsState _state;
  final VoidCallback? onLoadMore;

  @override
  Future<CommunityReelsState> build() async => _state;

  @override
  Future<void> loadMore() async {
    onLoadMore?.call();
  }
}

UserEntity _signedInUser() => UserEntity(
  id: 'u1',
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

CommunityReelItem _reel(
  int index, {
  String authorId = 'actor-ana',
  String authorName = 'Ana',
}) => CommunityReelItem(
  id: 'reel-$index',
  summitLogId: 'sl-$index',
  trailId: 'trail-$index',
  trailName: 'Traseu Reel $index',
  location: 'Bucegi',
  photoUrl: 'https://example.ro/photo_$index.jpg',
  photoIndex: 0,
  photoCount: 1,
  authorId: authorId,
  authorName: authorName,
  authorHandle: 'ana_$index',
  created: DateTime.now().subtract(Duration(hours: index + 1)),
  likeCount: index,
  commentCount: index,
);

Widget _reelsScreenHost({
  required List<CommunityReelItem> items,
  bool hasMore = false,
  VoidCallback? onLoadMore,
  void Function(BuildContext, String)? imagePreloader,
  UserEntity? user,
  Dio? dio,
}) {
  final router = GoRouter(
    initialLocation: '/community',
    routes: [
      GoRoute(
        path: '/community',
        builder: (context, state) => CommunityScreen(
          photoBuilder: (_, url) => Container(
            key: ValueKey('mock-reel-img-$url'),
            color: Colors.teal.shade900,
          ),
          imagePreloader: imagePreloader,
        ),
      ),
      GoRoute(
        path: '/trail/:id',
        builder: (context, state) => const Scaffold(body: Text('Trail')),
      ),
    ],
  );

  return ProviderScope(
    overrides: [
      authProvider.overrideWith(() => _StubAuth(user)),
      onlineStatusProvider.overrideWith(() => _StubOnline(true)),
      ownProfileProvider.overrideWith(
        () => _StubOwnProfile(user != null ? Actor.mock().copyWith(followingCount: 0) : null),
      ),
      unreadNotificationCountProvider.overrideWith(_StubUnreadCount.new),
      unitProvider.overrideWithValue('metric'),
      accountGateProvider.overrideWithValue((_, _, _) async => true),
      if (dio != null) apiProvider.overrideWith(() => _StubApi(dio)),
      authMethodsProvider.overrideWith(
        (ref) async => const AuthMethods(oauthProviders: [], signupDisabled: false),
      ),
      communityReelsProvider(CommunityTab.nearby).overrideWith(
        () => _StubReelsNotifier(
          CommunityTab.nearby,
          CommunityReelsState(
            items: items,
            hasMore: hasMore,
          ),
          onLoadMore: onLoadMore,
        ),
      ),
      communityReelsProvider(CommunityTab.friends).overrideWith(
        () => _StubReelsNotifier(
          CommunityTab.friends,
          CommunityReelsState(items: const [], isGuest: user == null),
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
  );
}

void main() {
  group('communityReelsProvider', () {
    test('queries /community/reels with tab, limit=20, lat/lon, and paginates via cursor', () async {
      final requests = <RequestOptions>[];
      final dio = _mockDio((options) async {
        requests.add(options);
        final cursor = options.queryParameters['cursor'];
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: cursor == null
              ? {
                  'items': [
                    {
                      'id': 'sl-1_0',
                      'summitLogId': 'sl-1',
                      'trailId': 't-1',
                      'trailName': 'Vârful Omu',
                      'photoUrl': 'https://example.ro/1.jpg',
                      'authorId': 'actor-ana',
                      'authorName': 'Ana',
                      'created': '2026-08-12T10:00:00Z',
                      'likeCount': 3,
                      'likedByMe': false,
                    },
                  ],
                  'nextCursor': 'cur-2',
                  'hasMore': true,
                }
              : {
                  'items': [
                    {
                      'id': 'sl-2_0',
                      'summitLogId': 'sl-2',
                      'trailId': 't-2',
                      'trailName': 'Piatra Mare',
                      'photoUrl': 'https://example.ro/2.jpg',
                      'authorId': 'actor-dan',
                      'authorName': 'Dan',
                      'created': '2026-08-11T10:00:00Z',
                    },
                  ],
                  'nextCursor': '',
                  'hasMore': false,
                },
        );
      });

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _StubAuth(_signedInUser())),
          onlineStatusProvider.overrideWith(() => _StubOnline(true)),
          apiProvider.overrideWith(() => _StubApi(dio)),
          lastKnownPositionProvider.overrideWith(
            (ref) async => const Geographic(lat: 45.65, lon: 25.60),
          ),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(
        communityReelsProvider(CommunityTab.nearby),
        (_, _) {},
      );
      addTearDown(sub.close);

      final first = await container.read(
        communityReelsProvider(CommunityTab.nearby).future,
      );
      expect(first.items.length, 1);
      expect(first.items.first.trailName, 'Vârful Omu');
      expect(first.hasMore, isTrue);
      expect(first.nextCursor, 'cur-2');
      expect(requests.first.path, '/community/reels');
      expect(requests.first.queryParameters['tab'], 'nearby');
      expect(requests.first.queryParameters['limit'], 20);
      expect(requests.first.queryParameters['lat'], 45.65);
      expect(requests.first.queryParameters['lon'], 25.60);

      await container
          .read(communityReelsProvider(CommunityTab.nearby).notifier)
          .loadMore();

      final second = container
          .read(communityReelsProvider(CommunityTab.nearby))
          .requireValue;
      expect(second.items.length, 2);
      expect(second.items[1].trailName, 'Piatra Mare');
      expect(second.hasMore, isFalse);
      expect(requests[1].queryParameters['cursor'], 'cur-2');
    });

    test('falls back to flattening CommunityFeedNotifier when /community/reels returns 404', () async {
      final dio = _mockDio((options) async {
        if (options.path == '/community/reels') {
          throw DioException(
            requestOptions: options,
            response: Response(requestOptions: options, statusCode: 404),
          );
        }
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'hits': [
              {
                'id': 't-legacy',
                'author': 'actor-elena',
                'author_name': 'elena',
                'author_avatar': '',
                'name': 'Ciucaș Legacy',
                'description': 'Fain',
                'location': 'Brașov',
                'distance': 10000.0,
                'elevation_gain': 650.0,
                'elevation_loss': 650.0,
                'duration': 10800.0,
                'difficulty': 1,
                'completed': true,
                'date': 1755000000,
                'created': 1755000000,
                'public': true,
                'thumbnail': 'thumb.jpg',
                'like_count': 4,
                'gpx': 'track.gpx',
                '_geo': {'lat': 45.4, 'lng': 25.5},
              },
            ],
            'page': 1,
            'totalPages': 1,
          },
        );
      });

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _StubAuth(null)),
          onlineStatusProvider.overrideWith(() => _StubOnline(true)),
          apiProvider.overrideWith(() => _StubApi(dio)),
        ],
      );
      addTearDown(container.dispose);

      final state = await container.read(
        communityReelsProvider(CommunityTab.country).future,
      );
      expect(state.usedLegacyFallback, isTrue);
      expect(state.items.length, 1);
      expect(state.items.first.trailName, 'Ciucaș Legacy');
      expect(state.items.first.trailId, 't-legacy');
    });

    test('toggleLike calls PUT /community/summit-log-like and POST /community/summit-log-like/delete', () async {
      final requests = <RequestOptions>[];
      final dio = _mockDio((options) async {
        requests.add(options);
        if (options.path == '/community/reels') {
          return Response(
            requestOptions: options,
            statusCode: 200,
            data: {
              'items': [
                {
                  'id': 'sl-1_0',
                  'summitLogId': 'sl-1',
                  'trailId': 't-1',
                  'trailName': 'Retezat',
                  'photoUrl': 'https://example.ro/1.jpg',
                  'authorId': 'actor-ana',
                  'authorName': 'Ana',
                  'created': '2026-08-12T10:00:00Z',
                  'likeCount': 4,
                  'likedByMe': false,
                },
                {
                  'id': 'sl-1_1',
                  'summitLogId': 'sl-1',
                  'trailId': 't-1',
                  'trailName': 'Retezat',
                  'photoUrl': 'https://example.ro/2.jpg',
                  'authorId': 'actor-ana',
                  'authorName': 'Ana',
                  'created': '2026-08-12T10:00:00Z',
                  'likeCount': 4,
                  'likedByMe': false,
                },
              ],
              'hasMore': false,
            },
          );
        }
        final isLike = options.method == 'PUT';
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'summitLogId': 'sl-1',
            'likedByMe': isLike,
            'likeCount': isLike ? 5 : 4,
          },
        );
      });

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _StubAuth(_signedInUser())),
          onlineStatusProvider.overrideWith(() => _StubOnline(true)),
          apiProvider.overrideWith(() => _StubApi(dio)),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(
        communityReelsProvider(CommunityTab.country),
        (_, _) {},
      );
      addTearDown(sub.close);

      final initial = await container.read(
        communityReelsProvider(CommunityTab.country).future,
      );
      final notifier = container.read(
        communityReelsProvider(CommunityTab.country).notifier,
      );

      await notifier.toggleLike(initial.items.first);
      var afterLike = container
          .read(communityReelsProvider(CommunityTab.country))
          .requireValue;
      // Both photos from the same summit log update together.
      expect(afterLike.items[0].likedByMe, isTrue);
      expect(afterLike.items[0].likeCount, 5);
      expect(afterLike.items[1].likedByMe, isTrue);
      expect(afterLike.items[1].likeCount, 5);
      expect(requests.last.method, 'PUT');
      expect(requests.last.path, '/community/summit-log-like');

      await notifier.toggleLike(afterLike.items.first);
      final afterUnlike = container
          .read(communityReelsProvider(CommunityTab.country))
          .requireValue;
      expect(afterUnlike.items[0].likedByMe, isFalse);
      expect(afterUnlike.items[0].likeCount, 4);
      expect(requests.last.method, 'POST');
      expect(requests.last.path, '/community/summit-log-like/delete');
    });

    test('filters moderated authors and supports optimistic hideAuthor and hidePost', () async {
      final dio = _mockDio((options) async {
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'items': [
              {
                'id': 'sl-a_0',
                'summitLogId': 'sl-a',
                'trailId': 't-a',
                'trailName': 'Keep',
                'authorId': 'actor-good',
                'authorName': 'Good',
                'created': '2026-08-12T10:00:00Z',
              },
              {
                'id': 'sl-b_0',
                'summitLogId': 'sl-b',
                'trailId': 't-b',
                'trailName': 'Hide Post',
                'authorId': 'actor-other',
                'authorName': 'Other',
                'created': '2026-08-12T09:00:00Z',
              },
              {
                'id': 'sl-c_0',
                'summitLogId': 'sl-c',
                'trailId': 't-c',
                'trailName': 'Hide Author',
                'authorId': 'actor-troll',
                'authorName': 'Troll',
                'created': '2026-08-12T08:00:00Z',
              },
            ],
            'hasMore': false,
          },
        );
      });

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _StubAuth(_signedInUser())),
          onlineStatusProvider.overrideWith(() => _StubOnline(true)),
          apiProvider.overrideWith(() => _StubApi(dio)),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(
        communityReelsProvider(CommunityTab.country),
        (_, _) {},
      );
      addTearDown(sub.close);

      await container.read(communityReelsProvider(CommunityTab.country).future);
      final notifier = container.read(
        communityReelsProvider(CommunityTab.country).notifier,
      );

      notifier.hideAuthor('actor-troll');
      notifier.hidePost('sl-b');

      final updated = container
          .read(communityReelsProvider(CommunityTab.country))
          .requireValue;
      expect(updated.items.map((e) => e.id).toList(), ['sl-a_0']);
    });
  });

  group('CommunityScreen Reels PageView & +-1 preloading', () {
    test('reelPreloadUrlsForIndex strictly returns only index-1 and index+1', () {
      final items = List.generate(6, _reel);
      expect(
        reelPreloadUrlsForIndex(items, 0),
        ['https://example.ro/photo_1.jpg'],
      );
      expect(
        reelPreloadUrlsForIndex(items, 2),
        [
          'https://example.ro/photo_1.jpg',
          'https://example.ro/photo_3.jpg',
        ],
      );
      expect(
        reelPreloadUrlsForIndex(items, 5),
        ['https://example.ro/photo_4.jpg'],
      );
    });

    testWidgets('vertical PageView defaults to Reels, preloads strictly +-1, and loads more near end', (
      tester,
    ) async {
      final preloaded = <String>[];
      var loadMoreCalls = 0;
      final items = List.generate(6, _reel);

      await tester.pumpWidget(
        _reelsScreenHost(
          items: items,
          hasMore: true,
          onLoadMore: () => loadMoreCalls++,
          imagePreloader: (_, url) => preloaded.add(url),
        ),
      );
      await tester.pumpAndSettle();

      // Default is vertical PageView of ReelPage.
      final pageView = tester.widget<PageView>(find.byType(PageView));
      expect(pageView.scrollDirection, Axis.vertical);
      expect(find.byType(ReelPage), findsOneWidget);
      expect(find.text('Traseu Reel 0'), findsOneWidget);

      // At index 0: ONLY index 1 preloaded (strictly +-1, never index 2+).
      expect(preloaded, ['https://example.ro/photo_1.jpg']);
      expect(loadMoreCalls, 0);

      // Swipe vertically to index 1 -> preloads index 0 and 2 strictly (+-1).
      preloaded.clear();
      await tester.drag(find.byType(PageView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('Traseu Reel 1'), findsOneWidget);
      expect(
        preloaded,
        unorderedEquals([
          'https://example.ro/photo_0.jpg',
          'https://example.ro/photo_2.jpg',
        ]),
      );

      // Swipe to index 2 and 3 (index 3 >= 6 - 3 triggers loadMore).
      await tester.drag(find.byType(PageView), const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(PageView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('Traseu Reel 3'), findsOneWidget);
      expect(loadMoreCalls, greaterThanOrEqualTo(1));
    });

    testWidgets('blocking an author from ReelPage immediately removes all reels by that author', (
      tester,
    ) async {
      final dio = _mockDio((options) async {
        return Response(
          requestOptions: options,
          statusCode: 201,
          data: {'id': 'blk-1', 'blocked': 'actor-troll'},
        );
      });

      final items = [
        _reel(0, authorId: 'actor-troll', authorName: 'Troll'),
        _reel(1, authorId: 'actor-troll', authorName: 'Troll'),
        _reel(2, authorId: 'actor-good', authorName: 'Elena'),
      ];

      await tester.pumpWidget(
        _reelsScreenHost(
          items: items,
          user: _signedInUser(),
          dio: dio,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Traseu Reel 0'), findsOneWidget);

      await tester.longPress(find.byType(ReelPage));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('moderation-action-block')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('moderation-block-confirm')));
      await tester.pumpAndSettle();

      // Both of Troll's reels are hidden immediately; Elena's reel is now visible.
      expect(find.text('Traseu Reel 0'), findsNothing);
      expect(find.text('Traseu Reel 1'), findsNothing);
      expect(find.text('Traseu Reel 2'), findsOneWidget);
    });

    testWidgets('CommunityScreen zero overflow at 320x568 @ 1.3x text scale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 568),
            textScaler: TextScaler.linear(1.3),
          ),
          child: _reelsScreenHost(items: [_reel(0), _reel(1)]),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(ReelPage), findsOneWidget);
    });
  });
}
