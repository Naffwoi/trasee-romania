import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/notifications/notification_providers.dart';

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

UserEntity _signedInUser() => UserEntity(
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

Map<String, dynamic> _notifJson(
  String id, {
  bool seen = false,
  String type = 'trail_like',
  String trailId = 'trail-1',
}) => {
  'id': id,
  'type': type,
  'seen': seen,
  'created': '2026-11-20T09:11:57Z',
  'metadata': {'trail_id': trailId, 'trail_name': 'Bucegi'},
  'expand': {
    'author': {
      'id': 'actor-2',
      'username': 'Ana',
      'preferred_username': 'ana',
      'domain': 'trasee.skillfy.ro',
      'icon': '',
    },
  },
};

typedef _AdapterHandler =
    Future<ResponseBody> Function(RequestOptions options);

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this.handler);

  final _AdapterHandler handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Object payload, {int status = 200}) {
  return ResponseBody.fromString(
    jsonEncode(payload),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

/// notificationsProvider is autoDispose: keep it alive for the test.
Future<NotificationsState> _load(ProviderContainer c) {
  c.listen(notificationsProvider, (_, _) {});
  return c.read(notificationsProvider.future);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('unreadNotificationCountProvider', () {
    test('guest returns 0 with zero HTTP calls', () async {
      final adapter = _FakeHttpAdapter((_) async => _jsonResponse({}));
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _StubAuth(null)),
          apiProvider.overrideWith(() => _StubApi(dio)),
        ],
      );
      addTearDown(container.dispose);

      final count = await container.read(unreadNotificationCountProvider.future);
      expect(count, 0);
      expect(adapter.requests, isEmpty);
    });

    test(
      'signed-in fetches GET /notification with exact query params and refreshes on resume',
      () async {
        var unreadTotal = 4;
        final adapter = _FakeHttpAdapter((options) async {
          expect(options.method, 'GET');
          expect(options.path, '/notification');
          expect(options.queryParameters['filter'], 'seen=false');
          expect(options.queryParameters['perPage'], 1);
          expect(options.queryParameters['fields'], 'id');
          return _jsonResponse({'totalItems': unreadTotal, 'items': []});
        });
        final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
          ..httpClientAdapter = adapter;

        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(() => _StubAuth(_signedInUser())),
            apiProvider.overrideWith(() => _StubApi(dio)),
          ],
        );
        addTearDown(container.dispose);

        expect(
          await container.read(unreadNotificationCountProvider.future),
          4,
        );
        expect(adapter.requests, hasLength(1));

        unreadTotal = 7;
        TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await pumpEventQueue();

        expect(adapter.requests, hasLength(2));
        expect(container.read(unreadNotificationCountProvider).value, 7);

        container.read(unreadNotificationCountProvider.notifier).decrement(2);
        expect(container.read(unreadNotificationCountProvider).value, 5);
        container.read(unreadNotificationCountProvider.notifier).decrement(99);
        expect(container.read(unreadNotificationCountProvider).value, 0);
      },
    );
  });

  group('notificationsProvider', () {
    test('guest returns empty paged state with zero HTTP calls', () async {
      final adapter = _FakeHttpAdapter((_) async => _jsonResponse({}));
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _StubAuth(null)),
          apiProvider.overrideWith(() => _StubApi(dio)),
        ],
      );
      addTearDown(container.dispose);

      final state = await _load(container);
      expect(state.items, isEmpty);
      expect(state.hasMore, isFalse);
      expect(adapter.requests, isEmpty);
    });

    test('is re-fetched every time the inbox is reopened (autoDispose)', () async {
      var calls = 0;
      final adapter = _FakeHttpAdapter((options) async {
        calls++;
        return _jsonResponse({
          'page': 1,
          'perPage': 30,
          'totalPages': 1,
          'totalItems': 1,
          'items': [_notifJson('n-$calls', seen: false)],
        });
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _StubAuth(_signedInUser())),
          apiProvider.overrideWith(() => _StubApi(dio)),
        ],
      );
      addTearDown(container.dispose);

      final first = container.listen(notificationsProvider, (_, _) {});
      await container.read(notificationsProvider.future);
      first.close();
      await Future<void>.delayed(Duration.zero);

      final second = container.listen(notificationsProvider, (_, _) {});
      addTearDown(second.close);
      final state = await container.read(notificationsProvider.future);
      expect(calls, 2);
      expect(state.items.single.id, 'n-2');
    });

    test('fetches page 1 with expected params, loadMore appends page 2, refresh resets', () async {
      final adapter = _FakeHttpAdapter((options) async {
        expect(options.method, 'GET');
        expect(options.path, '/notification');
        expect(options.queryParameters['sort'], '-created');
        expect(options.queryParameters['expand'], 'author');
        expect(options.queryParameters['perPage'], 30);

        final page = options.queryParameters['page'] as int;
        if (page == 1) {
          return _jsonResponse({
            'page': 1,
            'perPage': 30,
            'totalPages': 2,
            'totalItems': 2,
            'items': [_notifJson('n-1', seen: false)],
          });
        }
        return _jsonResponse({
          'page': 2,
          'perPage': 30,
          'totalPages': 2,
          'totalItems': 2,
          'items': [_notifJson('n-2', seen: false)],
        });
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _StubAuth(_signedInUser())),
          apiProvider.overrideWith(() => _StubApi(dio)),
        ],
      );
      addTearDown(container.dispose);

      final page1 = await _load(container);
      expect(page1.items.map((e) => e.id), ['n-1']);
      expect(page1.hasMore, isTrue);

      await container.read(notificationsProvider.notifier).loadMore();
      final afterLoadMore = container.read(notificationsProvider).value!;
      expect(afterLoadMore.items.map((e) => e.id), ['n-1', 'n-2']);
      expect(afterLoadMore.page, 2);
      expect(afterLoadMore.hasMore, isFalse);

      await container.read(notificationsProvider.notifier).refresh();
      final afterRefresh = container.read(notificationsProvider).value!;
      expect(afterRefresh.items.map((e) => e.id), ['n-1']);
      expect(afterRefresh.page, 1);
    });

    test(
      'markFirstPageSeen posts only unseen page-1 rows with concurrency <= 4, decrements unread count, and keeps failed rows unseen',
      () async {
        var inFlight = 0;
        var maxInFlight = 0;
        final postedIds = <String>[];
        final pendingPosts = <Completer<void>>[];

        final page1Items = [
          for (var i = 1; i <= 6; i++) _notifJson('u-$i', seen: false),
          _notifJson('already-seen', seen: true),
        ];

        final adapter = _FakeHttpAdapter((options) async {
          if (options.method == 'GET' &&
              options.queryParameters['filter'] == 'seen=false') {
            return _jsonResponse({'totalItems': 8, 'items': []});
          }
          if (options.method == 'GET') {
            final page = options.queryParameters['page'] as int;
            if (page == 1) {
              return _jsonResponse({
                'page': 1,
                'perPage': 30,
                'totalPages': 2,
                'totalItems': 8,
                'items': page1Items,
              });
            }
            return _jsonResponse({
              'page': 2,
              'perPage': 30,
              'totalPages': 2,
              'totalItems': 8,
              'items': [_notifJson('p2-unseen', seen: false)],
            });
          }

          // POST /notification/{id}
          expect(options.method, 'POST');
          expect(options.data, {'seen': true});
          final id = options.path.split('/').last;
          postedIds.add(id);

          inFlight++;
          if (inFlight > maxInFlight) maxInFlight = inFlight;

          final gate = Completer<void>();
          pendingPosts.add(gate);
          await gate.future;
          inFlight--;

          if (id == 'u-3') {
            return _jsonResponse({'error': 'fail'}, status: 500);
          }
          return _jsonResponse({'id': id, 'seen': true});
        });

        final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
          ..httpClientAdapter = adapter;

        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(() => _StubAuth(_signedInUser())),
            apiProvider.overrideWith(() => _StubApi(dio)),
          ],
        );
        addTearDown(container.dispose);

        await container.read(unreadNotificationCountProvider.future);
        await _load(container);
        await container.read(notificationsProvider.notifier).loadMore();

        final markFuture = container
            .read(notificationsProvider.notifier)
            .markFirstPageSeen();

        // Allow the first 4 workers to start and block on their Completers.
        await pumpEventQueue();
        expect(pendingPosts, hasLength(4));
        expect(maxInFlight, 4);

        // Complete batch 1, then complete remaining 2 as they start.
        for (final c in List<Completer<void>>.from(pendingPosts)) {
          if (!c.isCompleted) c.complete();
        }
        await pumpEventQueue();
        for (final c in List<Completer<void>>.from(pendingPosts)) {
          if (!c.isCompleted) c.complete();
        }
        await markFuture;

        expect(maxInFlight, lessThanOrEqualTo(4));
        expect(
          postedIds,
          unorderedEquals(['u-1', 'u-2', 'u-3', 'u-4', 'u-5', 'u-6']),
        );
        expect(postedIds, isNot(contains('already-seen')));
        expect(postedIds, isNot(contains('p2-unseen')));

        final updated = container.read(notificationsProvider).value!;
        final byId = {for (final n in updated.items) n.id: n};
        expect(byId['u-1']!.seen, isTrue);
        expect(byId['u-2']!.seen, isTrue);
        expect(byId['u-3']!.seen, isFalse);
        expect(byId['u-4']!.seen, isTrue);
        expect(byId['u-5']!.seen, isTrue);
        expect(byId['u-6']!.seen, isTrue);
        expect(byId['already-seen']!.seen, isTrue);
        expect(byId['p2-unseen']!.seen, isFalse);

        // Started at 8, 5 succeeded -> 3 remaining.
        expect(container.read(unreadNotificationCountProvider).value, 3);
      },
    );
  });
}
