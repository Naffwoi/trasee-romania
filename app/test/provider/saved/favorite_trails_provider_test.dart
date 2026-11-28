import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/saved/favorite_trails_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';

class _StubAuth extends Auth {
  _StubAuth(this._user);
  final UserEntity? _user;

  @override
  UserEntity? build() => _user;
}

class _StubOnline extends OnlineStatus {
  _StubOnline(this._online);
  bool _online;

  @override
  bool build() => _online;

  void setOnline(bool value) {
    _online = value;
    state = value;
  }
}

class _StubLibrary extends TrailLibraryNotifier {
  _StubLibrary(this._trails);
  final List<Trail> _trails;

  @override
  List<Trail> build() => _trails;
}

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
}

class _FavoritesSearchAdapter implements HttpClientAdapter {
  RequestOptions? lastRequest;
  int callCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    callCount++;
    lastRequest = options;
    return ResponseBody.fromString(
      jsonEncode({
        'page': 1,
        'totalPages': 1,
        'hits': [
          {
            'id': 'fav-trail-1',
            'author': 'actor-other',
            'author_name': 'ana',
            'author_avatar': '',
            'name': 'Vârful Omu',
            'description': '',
            'location': 'Bucegi',
            'distance': 12000.0,
            'elevation_gain': 900.0,
            'elevation_loss': 900.0,
            'duration': 18000.0,
            'difficulty': 1,
            'completed': false,
            'date': 0,
            'created': 1700000000,
            'public': true,
            'thumbnail': '',
            'like_count': 3,
            'gpx': '',
            '_geo': {'lat': 45.44, 'lng': 25.45},
          },
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

UserEntity _user() => UserEntity(
  id: 'user-1',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-1',
  username: 'ion',
  preferredUsername: 'ion',
  email: 'ion@example.ro',
  iri: 'https://trasee.skillfy.ro/u/ion',
  serverUrl: 'https://trasee.skillfy.ro',
  created: DateTime(2026),
  updated: DateTime(2026),
);

void main() {
  test(
    'online fetches POST /search/trails with likes = <actorId>, 100/page, and caches IDs for offline fallback',
    () async {
      final adapter = _FavoritesSearchAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;
      final online = _StubOnline(true);

      final favDownloaded = Trail.empty().copyWith(
        id: 'fav-trail-1',
        name: 'Vârful Omu Offline',
        author: 'actor-other',
      );
      final nonFavDownloaded = Trail.empty().copyWith(
        id: 'other-trail-2',
        name: 'Not A Favorite',
        author: 'actor-other',
      );

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _StubAuth(_user())),
          onlineStatusProvider.overrideWith(() => online),
          apiProvider.overrideWith(() => _StubApi(dio)),
          trailLibraryProvider.overrideWith(
            () => _StubLibrary([favDownloaded, nonFavDownloaded]),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Keep provider alive while fetching online.
      final sub = container.listen(favoriteTrailsProvider, (_, _) {});
      addTearDown(sub.close);

      final onlineTrails = await container.read(favoriteTrailsProvider.future);
      expect(onlineTrails.map((t) => t.id).toList(), ['fav-trail-1']);
      expect(adapter.lastRequest?.method, 'POST');
      expect(adapter.lastRequest?.path, '/search/trails');
      final body = adapter.lastRequest?.data as Map<String, dynamic>;
      final opts = body['options'] as Map<String, dynamic>;
      expect(opts['hitsPerPage'], 100);
      expect(opts['filter'], contains('likes = actor-1'));
      expect(opts['filter'], contains('public = TRUE'));
      expect(opts['filter'], contains('author = actor-1'));

      // Flip offline -> returns only downloaded library rows in last fetched favorite IDs.
      online.setOnline(false);
      final offlineTrails = await container.read(favoriteTrailsProvider.future);
      expect(offlineTrails.map((t) => t.id).toList(), ['fav-trail-1']);
      expect(adapter.callCount, 1);
    },
  );

  test('guest returns empty without calling API', () async {
    final adapter = _FavoritesSearchAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
      ..httpClientAdapter = adapter;

    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => _StubAuth(null)),
        onlineStatusProvider.overrideWith(() => _StubOnline(true)),
        apiProvider.overrideWith(() => _StubApi(dio)),
        trailLibraryProvider.overrideWith(() => _StubLibrary(const [])),
      ],
    );
    addTearDown(container.dispose);

    final trails = await container.read(favoriteTrailsProvider.future);
    expect(trails, isEmpty);
    expect(adapter.callCount, 0);
  });
}
