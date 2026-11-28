import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/saved/my_collections_provider.dart';

class _StubAuth extends Auth {
  _StubAuth(this._user);
  final UserEntity? _user;

  @override
  UserEntity? build() => _user;
}

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
}

class _CollectionsAdapter implements HttpClientAdapter {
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
            'id': 'list-1',
            'author': 'actor-1',
            'author_name': 'ion',
            'author_avatar': '',
            'name': 'Weekend în Bucegi',
            'description': '',
            'elevation_gain': 1200.0,
            'elevation_loss': 1200.0,
            'distance': 15000.0,
            'duration': 20000.0,
            'public': false,
            'trails': 2,
          },
          {
            'id': 'list-shared',
            'author': 'actor-2',
            'author_name': 'ana',
            'author_avatar': '',
            'name': 'Shared Retezat',
            'description': '',
            'elevation_gain': 800.0,
            'elevation_loss': 800.0,
            'distance': 10000.0,
            'duration': 15000.0,
            'public': false,
            'trails': 1,
            'shares': ['actor-1'],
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
    'fetches mine + shared lists via POST /search/lists (author = <actor> OR shares = <actor>)',
    () async {
      final adapter = _CollectionsAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _StubAuth(_user())),
          apiProvider.overrideWith(() => _StubApi(dio)),
        ],
      );
      addTearDown(container.dispose);

      final lists = await container.read(myCollectionsProvider.future);
      expect(lists.map((l) => l.id).toList(), ['list-1', 'list-shared']);
      expect(adapter.lastRequest?.method, 'POST');
      expect(adapter.lastRequest?.path, '/search/lists');
      final body = adapter.lastRequest?.data as Map<String, dynamic>;
      final opts = body['options'] as Map<String, dynamic>;
      expect(opts['filter'], 'author = actor-1 OR shares = actor-1');
    },
  );

  test('guest returns empty without calling API', () async {
    final adapter = _CollectionsAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
      ..httpClientAdapter = adapter;

    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => _StubAuth(null)),
        apiProvider.overrideWith(() => _StubApi(dio)),
      ],
    );
    addTearDown(container.dispose);

    final lists = await container.read(myCollectionsProvider.future);
    expect(lists, isEmpty);
    expect(adapter.callCount, 0);
  });
}
