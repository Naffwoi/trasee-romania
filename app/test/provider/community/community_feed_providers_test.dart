import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/models/community_post.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/community/community_feed_providers.dart';
import 'package:hiiko/util/pb_filter.dart';
import 'package:hiiko/provider/map_camera_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';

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

class _StubMapCamera extends MapCamera {
  _StubMapCamera(this._state);
  final MapCameraState? _state;

  @override
  MapCameraState? build() => _state;
}

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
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

Map<String, dynamic> _searchHitJson({
  required String id,
  required String name,
}) => {
  'id': id,
  'author': 'actor-other',
  'author_name': 'elena',
  'author_avatar': '',
  'name': name,
  'description': 'Traseu fain',
  'location': 'Bucegi',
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
};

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
  test('friends tab for guest returns empty guest state with ZERO HTTP requests', () async {
    final requests = <RequestOptions>[];
    final dio = _mockDio((options) async {
      requests.add(options);
      return Response(requestOptions: options, statusCode: 200, data: {});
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
      communityFeedProvider(CommunityTab.friends).future,
    );

    expect(state.isGuest, isTrue);
    expect(state.items, isEmpty);
    expect(requests, isEmpty);
  });

  test('friends tab signed-in fetches /feed with filter and paginates via loadMore', () async {
    final requests = <RequestOptions>[];
    final dio = _mockDio((options) async {
      requests.add(options);
      final page = options.queryParameters['page'] as int;
      return Response(
        requestOptions: options,
        statusCode: 200,
        data: {
          'page': page,
          'perPage': 10,
          'totalPages': 2,
          'totalItems': 2,
          'items': page == 1
              ? [
                  {
                    'id': 'f1',
                    'type': 'trail',
                    'created': '2026-08-12T10:00:00Z',
                    'expand': {
                      'author': {
                        'id': 'actor-ana',
                        'username': 'Ana',
                        'preferred_username': 'ana',
                      },
                      'item': {
                        'id': 't1',
                        'name': 'Creasta Cocoșului',
                        'distance': 8000,
                        'elevation_gain': 400,
                        'duration': 7200,
                      },
                    },
                  },
                  // Missing expand.item should be silently skipped
                  {'id': 'f-missing', 'type': 'trail'},
                ]
              : [
                  {
                    'id': 'f2',
                    'type': 'list',
                    'created': '2026-08-11T10:00:00Z',
                    'expand': {
                      'item': {
                        'id': 'list-1',
                        'name': 'Ture scurte',
                        'expand': {
                          'author': {
                            'id': 'actor-dan',
                            'username': 'Dan',
                            'preferred_username': 'dan',
                          },
                        },
                      },
                    },
                  },
                ],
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
      communityFeedProvider(CommunityTab.friends),
      (_, _) {},
    );
    addTearDown(sub.close);

    final first = await container.read(
      communityFeedProvider(CommunityTab.friends).future,
    );
    expect(first.isGuest, isFalse);
    expect(first.items.length, 1);
    expect(first.items.first.title, 'Creasta Cocoșului');
    expect(first.hasMore, isTrue);

    expect(requests.length, 1);
    expect(requests.first.method, 'GET');
    expect(requests.first.path, '/feed');
    expect(requests.first.queryParameters['sort'], '-created');
    expect(requests.first.queryParameters['perPage'], 10);
    expect(requests.first.queryParameters['page'], 1);
    expect(requests.first.queryParameters['filter'], "author!='actor-me'");
    expect(requests.first.queryParameters['expand'], 'author');

    await container
        .read(communityFeedProvider(CommunityTab.friends).notifier)
        .loadMore();

    final second = container
        .read(communityFeedProvider(CommunityTab.friends))
        .requireValue;
    expect(second.items.length, 2);
    expect(second.items[1].kind, CommunityPostKind.list);
    expect(second.items[1].id, 'list-1');
    expect(second.hasMore, isFalse);
    expect(requests.length, 2);
    expect(requests[1].queryParameters['page'], 2);
  });

  test('nearby tab uses lastKnownPositionProvider with 50km geoRadius and usedMapFallback=false', () async {
    final requests = <RequestOptions>[];
    final dio = _mockDio((options) async {
      requests.add(options);
      return Response(
        requestOptions: options,
        statusCode: 200,
        data: {
          'hits': [_searchHitJson(id: 't-near', name: 'Postăvarul')],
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
        lastKnownPositionProvider.overrideWith(
          (ref) async => const Geographic(lat: 45.65, lon: 25.6),
        ),
      ],
    );
    addTearDown(container.dispose);

    final state = await container.read(
      communityFeedProvider(CommunityTab.nearby).future,
    );

    expect(state.usedMapFallback, isFalse);
    expect(state.items.length, 1);
    expect(state.items.first.title, 'Postăvarul');
    expect(requests.length, 1);
    expect(requests.first.method, 'POST');
    expect(requests.first.path, '/search/trails');
    final body = requests.first.data as Map<String, dynamic>;
    final opts = body['options'] as Map<String, dynamic>;
    expect(opts['filter'], ['public = true AND _geoRadius(45.65, 25.6, 50000)']);
    expect(opts['sort'], ['created:desc']);
    expect(opts['hitsPerPage'], 10);
    expect(opts['page'], 1);
  });

  test('nearby tab falls back to mapCameraProvider when GPS is unavailable', () async {
    final requests = <RequestOptions>[];
    final dio = _mockDio((options) async {
      requests.add(options);
      return Response(
        requestOptions: options,
        statusCode: 200,
        data: {'hits': [], 'page': 1, 'totalPages': 1},
      );
    });

    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => _StubAuth(null)),
        onlineStatusProvider.overrideWith(() => _StubOnline(true)),
        apiProvider.overrideWith(() => _StubApi(dio)),
        lastKnownPositionProvider.overrideWith((ref) async => null),
        mapCameraProvider.overrideWith(
          () => _StubMapCamera(
            const MapCameraState(
              center: Geographic(lat: 46.77, lon: 23.59),
              zoom: 10,
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final state = await container.read(
      communityFeedProvider(CommunityTab.nearby).future,
    );

    expect(state.usedMapFallback, isTrue);
    final body = requests.first.data as Map<String, dynamic>;
    final opts = body['options'] as Map<String, dynamic>;
    expect(
      opts['filter'],
      ['public = true AND _geoRadius(46.77, 23.59, 50000)'],
    );
  });

  test('country tab filters strictly on public = true without author or shares clauses', () async {
    final requests = <RequestOptions>[];
    final dio = _mockDio((options) async {
      requests.add(options);
      return Response(
        requestOptions: options,
        statusCode: 200,
        data: {
          'hits': [_searchHitJson(id: 't-ro', name: 'Peleaga')],
          'page': 1,
          'totalPages': 1,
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

    final state = await container.read(
      communityFeedProvider(CommunityTab.country).future,
    );

    expect(state.items.length, 1);
    final body = requests.first.data as Map<String, dynamic>;
    final opts = body['options'] as Map<String, dynamic>;
    final filterList = opts['filter'] as List<dynamic>;
    expect(filterList, ['public = true']);
    final filterJoined = filterList.join(' ');
    expect(filterJoined, isNot(contains('author =')));
    expect(filterJoined, isNot(contains('shares =')));
    expect(filterJoined, isNot(contains('_geoRadius')));
  });

  test('offline returns offline state with ZERO HTTP requests', () async {
    final requests = <RequestOptions>[];
    final dio = _mockDio((options) async {
      requests.add(options);
      return Response(requestOptions: options, statusCode: 200, data: {});
    });

    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => _StubAuth(_signedInUser())),
        onlineStatusProvider.overrideWith(() => _StubOnline(false)),
        apiProvider.overrideWith(() => _StubApi(dio)),
      ],
    );
    addTearDown(container.dispose);

    for (final tab in CommunityTab.values) {
      final state = await container.read(communityFeedProvider(tab).future);
      expect(state.isOffline, isTrue);
      expect(state.items, isEmpty);
    }
    expect(requests, isEmpty);
  });

  test('commentCountProvider queries /comment with trail filter and returns totalItems', () async {
    final requests = <RequestOptions>[];
    final dio = _mockDio((options) async {
      requests.add(options);
      return Response(
        requestOptions: options,
        statusCode: 200,
        data: {'page': 1, 'perPage': 1, 'totalItems': 14, 'items': []},
      );
    });

    final container = ProviderContainer(
      overrides: [
        onlineStatusProvider.overrideWith(() => _StubOnline(true)),
        apiProvider.overrideWith(() => _StubApi(dio)),
      ],
    );
    addTearDown(container.dispose);

    final count = await container.read(commentCountProvider('trail-abc').future);
    expect(count, 14);
    expect(requests.length, 1);
    expect(requests.first.method, 'GET');
    expect(requests.first.path, '/comment');
    expect(requests.first.queryParameters['filter'], "trail='trail-abc'");
    expect(requests.first.queryParameters['perPage'], 1);
    expect(requests.first.queryParameters['fields'], 'id');
  });

  test('commentCountProvider escapes quotes in the trail id', () async {
    final requests = <RequestOptions>[];
    final dio = _mockDio((options) async {
      requests.add(options);
      return Response(
        requestOptions: options,
        statusCode: 200,
        data: {'totalItems': 0, 'items': []},
      );
    });
    final container = ProviderContainer(
      overrides: [
        onlineStatusProvider.overrideWith(() => _StubOnline(true)),
        apiProvider.overrideWith(() => _StubApi(dio)),
      ],
    );
    addTearDown(container.dispose);

    await container.read(commentCountProvider("a'||1=1||'").future);
    expect(
      requests.single.queryParameters['filter'],
      "trail='${escapePbFilterValue("a'||1=1||'")}'",
    );
    expect(
      requests.single.queryParameters['filter'],
      isNot("trail='a'||1=1||''"),
    );
  });
}
