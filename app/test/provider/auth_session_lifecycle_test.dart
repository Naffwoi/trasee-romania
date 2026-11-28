import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:objectbox/objectbox.dart';
import 'package:hiiko/components/toast_overlay.dart';
import 'package:hiiko/entities/local_settings_entity.dart';
import 'package:hiiko/entities/settings_entity.dart';
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/main.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/cookie_jar_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/store/account_data_purge.dart';
import 'package:hiiko/store/current_account.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/app_config.dart';

const _userPayload = {
  'id': 'user1',
  'collectionId': 'users',
  'collectionName': 'users',
  'created': '2026-01-01T00:00:00.000Z',
  'updated': '2026-01-01T00:00:00.000Z',
  'username': 'hiker',
  'email': 'hiker@example.com',
  'emailVisibility': false,
  'verified': true,
  'expand': {
    'activitypub_actors_via_user': {
      'id': 'actor1',
      'collectionId': 'actors',
      'collectionName': 'activitypub_actors',
      'created': '2026-01-01T00:00:00.000Z',
      'updated': '2026-01-01T00:00:00.000Z',
      'username': 'hiker',
      'preferred_username': 'hiker',
      'iri': '$kDefaultServerUrl/api/v1/activitypub/user/hiker',
      'inbox': '$kDefaultServerUrl/api/v1/activitypub/user/hiker/inbox',
      'public_key': 'key',
      'last_fetched': '2026-01-01T00:00:00.000Z',
      'user': 'user1',
    },
  },
};

const _user2Payload = {
  'id': 'user2',
  'collectionId': 'users',
  'collectionName': 'users',
  'created': '2026-01-01T00:00:00.000Z',
  'updated': '2026-01-01T00:00:00.000Z',
  'username': 'hiker2',
  'email': 'hiker2@example.com',
  'emailVisibility': false,
  'verified': true,
  'expand': {
    'activitypub_actors_via_user': {
      'id': 'actor2',
      'collectionId': 'actors',
      'collectionName': 'activitypub_actors',
      'created': '2026-01-01T00:00:00.000Z',
      'updated': '2026-01-01T00:00:00.000Z',
      'username': 'hiker2',
      'preferred_username': 'hiker2',
      'iri': '$kDefaultServerUrl/api/v1/activitypub/user/hiker2',
      'inbox': '$kDefaultServerUrl/api/v1/activitypub/user/hiker2/inbox',
      'public_key': 'key2',
      'last_fetched': '2026-01-01T00:00:00.000Z',
      'user': 'user2',
    },
  },
};

UserEntity _makeUser({
  String id = 'user1',
  String username = 'hiker',
  String serverUrl = kDefaultServerUrl,
  int obxId = 1,
}) => UserEntity(
  id: id,
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor1',
  username: username,
  preferredUsername: 'hiker',
  email: 'hiker@example.com',
  iri: '$serverUrl/u/hiker',
  serverUrl: serverUrl,
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
)..obxId = obxId;

TrailEntity _makeLocalTrail({
  required String id,
  required String? owner,
  TrailSyncState syncState = TrailSyncState.pending,
}) => TrailEntity(
  id: id,
  name: 'Local Hike',
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
  owner: owner,
  localId: id,
  syncState: syncState,
);

class _MemoryCookieStorage implements Storage {
  final _data = <String, String>{};

  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {}

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async => _data[key] = value;

  @override
  Future<void> delete(String key) async => _data.remove(key);

  @override
  Future<void> deleteAll(List<String> keys) async => keys.forEach(_data.remove);
}

class _TrackingBox<T> extends Fake implements Box<T> {
  _TrackingBox(this.events);

  final List<String> events;
  final List<T> rows = <T>[];

  @override
  List<T> getAll() => List.of(rows);

  @override
  int put(T object, {PutMode mode = PutMode.put}) {
    if (object is TrailEntity) {
      events.add('trail_put:${object.localId}:owner=${object.owner}');
      final idx = rows.indexWhere(
        (r) => r is TrailEntity && r.localId == object.localId,
      );
      if (idx >= 0) {
        rows[idx] = object;
        return idx + 1;
      }
    }
    if (object is LocalSettingsEntity) {
      if (rows.isNotEmpty) {
        rows[0] = object;
        return 1;
      }
      rows.add(object);
      return 1;
    }
    rows.add(object);
    return rows.length;
  }

  @override
  int removeAll() {
    events.add('removeAll:$T');
    final count = rows.length;
    rows.clear();
    return count;
  }

  @override
  int removeMany(List<int> ids) {
    events.add('removeMany:$T:$ids');
    var removed = 0;
    rows.removeWhere((row) {
      if (row is UserEntity && ids.contains(row.obxId)) {
        removed++;
        return true;
      }
      return false;
    });
    return removed;
  }

  @override
  QueryBuilder<T> query([Condition<T>? qc]) => _TrackingQueryBuilder<T>(rows);
}

class _TrackingQueryBuilder<T> extends Fake implements QueryBuilder<T> {
  _TrackingQueryBuilder(this.rows);

  final List<T> rows;

  @override
  Query<T> build() => _TrackingQuery<T>(rows);
}

class _TrackingQuery<T> extends Fake implements Query<T> {
  _TrackingQuery(this.rows);

  final List<T> rows;

  @override
  List<T> find() => List.of(rows);

  @override
  T? findFirst() => rows.firstOrNull;

  @override
  void close() {}
}

class _TrackingStore extends Fake implements Store {
  final events = <String>[];
  final _boxes = <Type, Object>{};

  @override
  Box<T> box<T>() =>
      _boxes.putIfAbsent(T, () => _TrackingBox<T>(events)) as Box<T>;

  @override
  R runInTransaction<R>(TxMode mode, R Function() fn) => fn();
}

class _TestObjectBox extends ObjectBox {
  _TestObjectBox(this._store);
  final Store _store;

  @override
  Store build() => _store;
}

class _SpyTrailSync extends TrailSync {
  int drainCalls = 0;

  @override
  Set<String> build() => {};

  @override
  Future<void> drainIfOnline() async {
    if (!ref.read(sessionValidatedProvider)) return;
    drainCalls++;
  }
}

ResponseBody _json(
  Object body,
  int status, [
  Map<String, List<String>> headers = const {},
]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
    ...headers,
  },
);

Future<void> _pollUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
  Duration step = const Duration(milliseconds: 20),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Condition not met within $timeout');
    }
    await Future<void>.delayed(step);
  }
}

class _FakeAuthServer implements HttpClientAdapter {
  _FakeAuthServer({
    this.userGetStatus = 200,
    this.loginConsentHeader,
    this.userGetCompleter,
    this.userGetThrowConnectionError = false,
    this.accountMissingConsents,
  });

  int userGetStatus;
  String? loginConsentHeader;
  Completer<void>? userGetCompleter;
  bool userGetThrowConnectionError;
  List<String>? accountMissingConsents;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'PUT' && options.path.endsWith('/user')) {
      return _json(_userPayload, 200);
    }
    if (options.method == 'POST' && options.path.endsWith('/auth/login')) {
      final body = options.data;
      final isUser2 = body is Map && body['username'] == 'hiker2';
      final payload = isUser2 ? _user2Payload : _userPayload;
      return _json(
        {'token': 'jwt', 'record': payload},
        200,
        {
          if (loginConsentHeader != null)
            'x-consent-required': [loginConsentHeader!],
        },
      );
    }
    if (options.method == 'GET' && options.path.endsWith('/user/user1')) {
      if (userGetCompleter != null) {
        await userGetCompleter!.future;
      }
      if (userGetThrowConnectionError) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      }
      if (userGetStatus != 200) {
        return _json({'message': 'Unauthorized'}, userGetStatus);
      }
      return _json(_userPayload, 200);
    }
    if (options.method == 'GET' && options.path.endsWith('/user/user2')) {
      return _json(_user2Payload, 200);
    }
    if (options.method == 'GET' && options.path.endsWith('/account')) {
      if (userGetCompleter != null) {
        await userGetCompleter!.future;
      }
      if (userGetThrowConnectionError) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      }
      if (userGetStatus != 200) {
        return _json({'message': 'Unauthorized'}, userGetStatus);
      }
      return _json({
        'id': 'user1',
        'email': 'hiker@example.com',
        'verified': true,
        'display_name': 'Hiker',
        'phone': '',
        'city': '',
        'language': 'ro',
        'experience_level': '',
        'missing_consents': accountMissingConsents ?? const <String>[],
      }, 200);
    }
    return _json({'message': 'not found'}, 404);
  }

  @override
  void close({bool force = false}) {}
}

Future<int> _releaseToGuestInMemory(Store store, String ownerAccountId) async {
  if (store is _TrackingStore) {
    store.events.add('releaseToGuest:$ownerAccountId');
  }
  final trailBox = store.box<TrailEntity>();
  return releaseUnsyncedTrailEntitiesToGuest(
    trailBox.getAll(),
    ownerAccountId,
    onUpdate: trailBox.put,
  );
}

void main() {
  test('expired session (missing pb_auth cookie): releases unsynced trails to guest before clearing UserEntity, currentAccountId returns null, emits sessionExpiredProvider', () async {
    final store = _TrackingStore();
    store.box<UserEntity>().put(_makeUser());
    store.box<TrailEntity>().put(
      _makeLocalTrail(id: 'local-1700000000000-1', owner: 'user1'),
    );
    store.events.clear();

    final jar = PersistCookieJar(storage: _MemoryCookieStorage());
    final container = ProviderContainer(
      overrides: [
        objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
        cookieJarProvider.overrideWithValue(jar),
        releaseStaleTrailsToGuestProvider.overrideWithValue(
          _releaseToGuestInMemory,
        ),
      ],
    );
    addTearDown(container.dispose);

    final user = await container.read(authProvider.future);
    expect(user, isNull);
    expect(currentAccountId(store), isNull);
    expect(store.box<TrailEntity>().getAll(), hasLength(1));
    expect(store.box<TrailEntity>().getAll().single.owner, isNull);
    expect(container.read(sessionExpiredProvider), isTrue);
    expect(container.read(sessionValidatedProvider), isTrue);

    final releaseIdx = store.events.indexOf('releaseToGuest:user1');
    final removeIdx = store.events.indexOf('removeAll:UserEntity');
    expect(releaseIdx, greaterThanOrEqualTo(0));
    expect(removeIdx, greaterThan(releaseIdx));
  });

  test('expired session (_validateInBackground gets 401): releases unsynced trails to guest before clearing UserEntity, resolves authProvider to null, emits sessionExpiredProvider', () async {
    final store = _TrackingStore();
    store.box<UserEntity>().put(_makeUser());
    store.box<TrailEntity>().put(
      _makeLocalTrail(id: 'local-1700000000000-2', owner: 'user1'),
    );
    store.events.clear();

    final jar = PersistCookieJar(storage: _MemoryCookieStorage());
    await jar.saveFromResponse(Uri.parse(kDefaultServerUrl), [
      Cookie('pb_auth', 'expired-token'),
    ]);

    final server = _FakeAuthServer(userGetStatus: 401);
    final container = ProviderContainer(
      overrides: [
        objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
        cookieJarProvider.overrideWithValue(jar),
        releaseStaleTrailsToGuestProvider.overrideWithValue(
          _releaseToGuestInMemory,
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(apiProvider).httpClientAdapter = server;

    container.listen(authProvider, (_, _) {});
    await container.read(authProvider.future);
    // Poll until background validation expires the session (5 s cap).
    await _pollUntil(() => container.read(sessionExpiredProvider));

    expect(container.read(authProvider).value, isNull);
    expect(currentAccountId(store), isNull);
    expect(store.box<TrailEntity>().getAll(), hasLength(1));
    expect(store.box<TrailEntity>().getAll().single.owner, isNull);
    expect(container.read(sessionExpiredProvider), isTrue);
    expect(container.read(sessionValidatedProvider), isTrue);

    final releaseIdx = store.events.indexOf('releaseToGuest:user1');
    final removeIdx = store.events.indexOf('removeAll:UserEntity');
    expect(releaseIdx, greaterThanOrEqualTo(0));
    expect(removeIdx, greaterThan(releaseIdx));
  });

  testWidgets(
    'SessionExpiredListener shows localized session_expired_message from arb',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: ToastOverlay(
              child: SessionExpiredListener(child: Scaffold(body: Text('map'))),
            ),
          ),
        ),
      );
      await tester.pump();

      container.read(sessionExpiredProvider.notifier).markExpired();
      await tester.pump();
      await tester.pump();

      expect(
        find.text('Your session expired, please sign in again.'),
        findsOneWidget,
      );
      expect(container.read(sessionExpiredProvider), isFalse);

      // Drain Toast's 4s auto-dismiss timer cleanly.
      await tester.pump(const Duration(seconds: 5));
    },
  );

  test('resetStaleServerUsers in main.dart releases unsynced trails to guest BEFORE deleting stale UserEntity', () async {
    final store = _TrackingStore();
    store.box<UserEntity>().put(
      _makeUser(
        id: 'stale-u2',
        serverUrl: 'https://legacy.example.com',
        obxId: 7,
      ),
    );
    final localTrail = _makeLocalTrail(
      id: 'local-1700000000000-4',
      owner: 'stale-u2',
    );
    store.box<TrailEntity>().put(localTrail);
    store.events.clear();

    final jar = PersistCookieJar(storage: _MemoryCookieStorage());
    await resetStaleServerUsers(
      store,
      jar,
      releaseToGuest: (s, ownerAccountId) async {
        store.events.add('releaseToGuest:$ownerAccountId');
        localTrail.owner = null;
        return 1;
      },
    );

    expect(currentAccountId(store), isNull);
    expect(localTrail.owner, isNull);

    final releaseIdx = store.events.indexOf('releaseToGuest:stale-u2');
    final removeIdx = store.events.indexWhere(
      (e) => e.startsWith('removeMany:UserEntity'),
    );
    expect(releaseIdx, greaterThanOrEqualTo(0));
    expect(removeIdx, greaterThan(releaseIdx));
  });

  test('Auth.register ignores X-Consent-Required on its internal sign-in while Auth.login sets pendingConsentsProvider', () async {
    final store = _TrackingStore();
    final jar = PersistCookieJar(storage: _MemoryCookieStorage());
    final server = _FakeAuthServer(loginConsentHeader: 'privacy,terms');

    final container = ProviderContainer(
      overrides: [
        objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
        cookieJarProvider.overrideWithValue(jar),
      ],
    );
    addTearDown(container.dispose);
    container.listen(authProvider, (_, _) {});
    await container.read(authProvider.future);

    container.read(apiProvider).httpClientAdapter = server;

    final registered = await container
        .read(authProvider.notifier)
        .register('hiker', 'hiker@example.com', 'password123');
    expect(registered, isNotNull);
    expect(container.read(pendingConsentsProvider), isEmpty);

    // Normal login still sets pendingConsentsProvider from X-Consent-Required.
    final loggedIn = await container
        .read(authProvider.notifier)
        .login('hiker', 'password123');
    expect(loggedIn, isNotNull);
    expect(container.read(pendingConsentsProvider), ['privacy', 'terms']);
  });

  group('sessionValidatedProvider', () {
    test('guest startup keeps sessionValidatedProvider true', () async {
      final store = _TrackingStore();
      final jar = PersistCookieJar(storage: _MemoryCookieStorage());
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
          cookieJarProvider.overrideWithValue(jar),
        ],
      );
      addTearDown(container.dispose);

      final user = await container.read(authProvider.future);
      expect(user, isNull);
      expect(container.read(sessionValidatedProvider), isTrue);
    });

    test('cached startup sets sessionValidatedProvider false while checking, then true on 200', () async {
      final store = _TrackingStore();
      store.box<UserEntity>().put(_makeUser());
      final jar = PersistCookieJar(storage: _MemoryCookieStorage());
      await jar.saveFromResponse(Uri.parse(kDefaultServerUrl), [
        Cookie('pb_auth', 'valid-token'),
      ]);

      final gate = Completer<void>();
      final server = _FakeAuthServer(
        userGetStatus: 200,
        userGetCompleter: gate,
      );
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
          cookieJarProvider.overrideWithValue(jar),
        ],
      );
      addTearDown(container.dispose);

      container.read(apiProvider).httpClientAdapter = server;

      container.listen(authProvider, (_, _) {});
      final cached = await container.read(authProvider.future);
      expect(cached, isNotNull);
      expect(container.read(sessionValidatedProvider), isFalse);

      gate.complete();
      await _pollUntil(() => container.read(sessionValidatedProvider));
      expect(container.read(sessionValidatedProvider), isTrue);
      expect(container.read(authProvider).value?.id, 'user1');
    });

    test('offline start keeps sessionValidatedProvider false, then back online validates and runs drain', () async {
      final store = _TrackingStore();
      store.box<UserEntity>().put(_makeUser());
      final jar = PersistCookieJar(storage: _MemoryCookieStorage());
      await jar.saveFromResponse(Uri.parse(kDefaultServerUrl), [
        Cookie('pb_auth', 'valid-token'),
      ]);

      final gate = Completer<void>();
      final server = _FakeAuthServer(
        userGetCompleter: gate,
        userGetThrowConnectionError: true,
      );
      final spySync = _SpyTrailSync();
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
          cookieJarProvider.overrideWithValue(jar),
          trailSyncProvider.overrideWith(() => spySync),
        ],
      );
      addTearDown(container.dispose);

      container.read(apiProvider).httpClientAdapter = server;

      final drainController = AppSyncDrainController.forContainer(container);
      addTearDown(drainController.dispose);

      container.listen<AsyncValue<UserEntity?>>(authProvider, (_, next) {
        if (!next.isLoading) {
          drainController.onAuthSettled(next.value);
        }
      }, fireImmediately: true);
      await container.read(authProvider.future);
      expect(container.read(sessionValidatedProvider), isFalse);
      expect(spySync.drainCalls, 0);

      gate.complete();
      // Wait for the failed offline check to flip onlineStatusProvider offline.
      await _pollUntil(() => !container.read(onlineStatusProvider));
      expect(container.read(sessionValidatedProvider), isFalse);
      expect(container.read(authProvider).value?.id, 'user1');
      expect(container.read(sessionExpiredProvider), isFalse);
      expect(spySync.drainCalls, 0);

      // Server comes back reachable and connectivity returns -> Auth retries
      // validation, marks validated on 200, and AppSyncDrainController runs
      // the upload drain once.
      server.userGetThrowConnectionError = false;
      container.read(onlineStatusProvider.notifier).markOnline();

      await _pollUntil(
        () =>
            container.read(sessionValidatedProvider) && spySync.drainCalls == 1,
        timeout: const Duration(seconds: 2),
      );
      expect(container.read(sessionValidatedProvider), isTrue);
      expect(container.read(authProvider).value?.id, 'user1');
      expect(spySync.drainCalls, 1);
    });

    test('cached session + validation succeeds after 1 s -> exactly one drain after it', () async {
      final store = _TrackingStore();
      // Use a different username so _validateInBackground emits a fresh
      // AsyncData(UserEntity) on authProvider too, proving no duplicate drain.
      store.box<UserEntity>().put(_makeUser(username: 'cached-name'));
      final jar = PersistCookieJar(storage: _MemoryCookieStorage());
      await jar.saveFromResponse(Uri.parse(kDefaultServerUrl), [
        Cookie('pb_auth', 'valid-token'),
      ]);

      final gate = Completer<void>();
      final server = _FakeAuthServer(
        userGetStatus: 200,
        userGetCompleter: gate,
      );
      final spySync = _SpyTrailSync();
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
          cookieJarProvider.overrideWithValue(jar),
          trailSyncProvider.overrideWith(() => spySync),
        ],
      );
      addTearDown(container.dispose);

      container.read(apiProvider).httpClientAdapter = server;

      final drainController = AppSyncDrainController.forContainer(container);
      addTearDown(drainController.dispose);

      container.listen<AsyncValue<UserEntity?>>(authProvider, (_, next) {
        if (!next.isLoading) {
          drainController.onAuthSettled(next.value);
        }
      }, fireImmediately: true);

      final cached = await container.read(authProvider.future);
      expect(cached, isNotNull);
      expect(container.read(sessionValidatedProvider), isFalse);
      expect(spySync.drainCalls, 0);

      // Simulate 1 s server latency before background validation succeeds.
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(spySync.drainCalls, 0);

      gate.complete();
      await _pollUntil(() => container.read(sessionValidatedProvider));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(container.read(sessionValidatedProvider), isTrue);
      expect(spySync.drainCalls, 1);
    });

    test('recheckSession (a 401 seen during an upload drain) expires a session '
        'the server now rejects, and is throttled', () async {
      final store = _TrackingStore();
      store.box<UserEntity>().put(_makeUser());
      final jar = PersistCookieJar(storage: _MemoryCookieStorage());
      await jar.saveFromResponse(Uri.parse(kDefaultServerUrl), [
        Cookie('pb_auth', 'valid-token'),
      ]);

      final server = _FakeAuthServer();
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
          cookieJarProvider.overrideWithValue(jar),
          releaseStaleTrailsToGuestProvider.overrideWithValue(
            _releaseToGuestInMemory,
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(apiProvider).httpClientAdapter = server;

      await container.read(authProvider.future);
      await _pollUntil(() => container.read(sessionValidatedProvider));
      expect(container.read(authProvider).value?.id, 'user1');

      // The server revokes the session behind our back.
      server.userGetStatus = 401;
      await container.read(authProvider.notifier).recheckSession();

      expect(container.read(sessionExpiredProvider), isTrue);
      expect(container.read(authProvider).value, isNull);
    });

    test('5xx error schedules exponential backoff (5 s -> 5 min cap) and validates + drains on retry', () async {
      expect(sessionValidationBackoffDelay(0), const Duration(seconds: 5));
      expect(sessionValidationBackoffDelay(1), const Duration(seconds: 10));
      expect(sessionValidationBackoffDelay(2), const Duration(seconds: 20));
      expect(sessionValidationBackoffDelay(5), const Duration(seconds: 160));
      expect(sessionValidationBackoffDelay(6), const Duration(seconds: 300));
      expect(sessionValidationBackoffDelay(12), const Duration(seconds: 300));

      final store = _TrackingStore();
      store.box<UserEntity>().put(_makeUser());
      final jar = PersistCookieJar(storage: _MemoryCookieStorage());
      await jar.saveFromResponse(Uri.parse(kDefaultServerUrl), [
        Cookie('pb_auth', 'valid-token'),
      ]);

      final server = _FakeAuthServer(userGetStatus: 503);
      final spySync = _SpyTrailSync();
      final scheduledAttempts = <int>[];
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
          cookieJarProvider.overrideWithValue(jar),
          trailSyncProvider.overrideWith(() => spySync),
          sessionValidationBackoffProvider.overrideWithValue((attempt) {
            scheduledAttempts.add(attempt);
            return const Duration(milliseconds: 30);
          }),
        ],
      );
      addTearDown(container.dispose);

      container.read(apiProvider).httpClientAdapter = server;

      final drainController = AppSyncDrainController.forContainer(container);
      addTearDown(drainController.dispose);

      container.listen<AsyncValue<UserEntity?>>(authProvider, (_, next) {
        if (!next.isLoading) {
          drainController.onAuthSettled(next.value);
        }
      }, fireImmediately: true);
      await container.read(authProvider.future);

      // Wait until at least two backoff retries have been scheduled while 503.
      await _pollUntil(() => scheduledAttempts.length >= 2);
      expect(container.read(sessionValidatedProvider), isFalse);
      expect(spySync.drainCalls, 0);

      // Server recovers -> next backoff tick validates and drains once.
      server.userGetStatus = 200;
      await _pollUntil(
        () =>
            container.read(sessionValidatedProvider) && spySync.drainCalls == 1,
      );
      expect(container.read(sessionValidatedProvider), isTrue);
      expect(spySync.drainCalls, 1);
    });

    test('app resume retries pending validation after non-auth error and runs drain once validated', () async {
      final store = _TrackingStore();
      store.box<UserEntity>().put(_makeUser());
      final jar = PersistCookieJar(storage: _MemoryCookieStorage());
      await jar.saveFromResponse(Uri.parse(kDefaultServerUrl), [
        Cookie('pb_auth', 'valid-token'),
      ]);

      final server = _FakeAuthServer(userGetStatus: 503);
      final spySync = _SpyTrailSync();
      var backoffCalls = 0;
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
          cookieJarProvider.overrideWithValue(jar),
          trailSyncProvider.overrideWith(() => spySync),
          sessionValidationBackoffProvider.overrideWithValue((_) {
            backoffCalls++;
            return const Duration(minutes: 5);
          }),
        ],
      );
      addTearDown(container.dispose);

      container.read(apiProvider).httpClientAdapter = server;

      final drainController = AppSyncDrainController.forContainer(container);
      addTearDown(drainController.dispose);

      container.listen(authProvider, (_, _) {});
      await container.read(authProvider.future);

      await _pollUntil(() => backoffCalls >= 1);
      expect(container.read(sessionValidatedProvider), isFalse);
      expect(spySync.drainCalls, 0);

      // Server recovers and user brings app to foreground -> immediate retry
      // without waiting 5 minutes.
      server.userGetStatus = 200;
      drainController.onAppResumed();

      await _pollUntil(
        () =>
            container.read(sessionValidatedProvider) && spySync.drainCalls == 1,
      );
      expect(container.read(sessionValidatedProvider), isTrue);
      expect(spySync.drainCalls, 1);
    });

    test('fresh sign-in marks sessionValidatedProvider true even after offline false', () async {
      final store = _TrackingStore();
      final jar = PersistCookieJar(storage: _MemoryCookieStorage());
      final server = _FakeAuthServer(userGetStatus: 200);
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
          cookieJarProvider.overrideWithValue(jar),
        ],
      );
      addTearDown(container.dispose);

      container.read(apiProvider).httpClientAdapter = server;

      container.listen(authProvider, (_, _) {});
      await container.read(authProvider.future);

      container.read(sessionValidatedProvider.notifier).markPending();
      expect(container.read(sessionValidatedProvider), isFalse);

      final loggedIn = await container
          .read(authProvider.notifier)
          .login('hiker', 'password123');
      expect(loggedIn, isNotNull);
      expect(container.read(sessionValidatedProvider), isTrue);
    });
  });

  test('M1: _validateInBackground reads GET /account missing_consents, sets pendingConsentsProvider, keeps /map and the Eu tab open and gates account settings', () async {
    final store = _TrackingStore();
    store.box<UserEntity>().put(_makeUser());
    final jar = PersistCookieJar(storage: _MemoryCookieStorage());
    await jar.saveFromResponse(Uri.parse(kDefaultServerUrl), [
      Cookie('pb_auth', 'valid-token'),
    ]);

    final server = _FakeAuthServer(
      userGetStatus: 200,
      accountMissingConsents: ['terms'],
    );
    final container = ProviderContainer(
      overrides: [
        objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
        cookieJarProvider.overrideWithValue(jar),
      ],
    );
    addTearDown(container.dispose);

    container.read(apiProvider).httpClientAdapter = server;

    container.listen(authProvider, (_, _) {});
    await container.read(authProvider.future);
    await _pollUntil(() => container.read(sessionValidatedProvider));

    expect(container.read(pendingConsentsProvider), ['terms']);

    // Verify router keeps /map open and gates account routes to /account/consent.
    String? mapRedirect;
    String? profileRedirect;
    String? accountRedirect;
    final probe = Provider<void>((ref) {
      mapRedirect = resolveRouterRedirect(ref, '/map');
      profileRedirect = resolveRouterRedirect(ref, '/profile');
      accountRedirect = resolveRouterRedirect(ref, '/settings/account');
    });
    container.read(probe);
    expect(mapRedirect, isNull);
    // The Eu tab (packing list, journal, emergency contact) stays reachable.
    expect(profileRedirect, isNull);
    expect(accountRedirect, AccountRoutes.consent);
  });

  test('L1 + F4: after account A expires, signing in as account B still triggers account-scoped purge via lastAccountId', () async {
    final store = _TrackingStore();
    store.box<UserEntity>().put(_makeUser(id: 'user1'));
    store.box<SettingsEntity>().put(
      SettingsEntity(
        id: 'settings-user1',
        languageCode: 'ro',
        unit: 'metric',
        bio: 'user1 bio',
        user: 'user1',
      ),
    );
    store.box<LocalSettingsEntity>().put(LocalSettingsEntity());

    final jar = PersistCookieJar(storage: _MemoryCookieStorage());
    final server = _FakeAuthServer(userGetStatus: 200);
    var purgeCount = 0;

    final container = ProviderContainer(
      overrides: [
        objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
        cookieJarProvider.overrideWithValue(jar),
        releaseStaleTrailsToGuestProvider.overrideWithValue(
          _releaseToGuestInMemory,
        ),
        purgeAccountScopedDataProvider.overrideWithValue((s) async {
          purgeCount++;
          purgeAccountScopedBoxes(s);
        }),
      ],
    );
    addTearDown(container.dispose);

    container.read(apiProvider).httpClientAdapter = server;

    // Startup with missing pb_auth cookie -> expires user1, preserves lastAccountId.
    container.listen(authProvider, (_, _) {});
    final initialUser = await container.read(authProvider.future);
    expect(initialUser, isNull);
    expect(purgeCount, 0);
    expect(store.box<SettingsEntity>().getAll(), hasLength(1));

    // lastAccountId must be stored in its dedicated field, NOT in mapOverlaysJson.
    final localSettingsAfterExpiry = store
        .box<LocalSettingsEntity>()
        .getAll()
        .single;
    expect(localSettingsAfterExpiry.lastAccountId, 'user1');
    expect(
      localSettingsAfterExpiry.mapOverlaysJson,
      isNot(contains('lastAccountId')),
    );

    // Now sign in as a DIFFERENT account (user2) -> must purge user1's scoped data.
    final user2 = await container
        .read(authProvider.notifier)
        .login('hiker2', 'password123');
    expect(user2?.id, 'user2');
    expect(purgeCount, 1);
    expect(store.box<SettingsEntity>().getAll(), isEmpty);
    expect(
      store.box<LocalSettingsEntity>().getAll().single.lastAccountId,
      'user2',
    );
  });

  test('Item 2: legacy lastAccountId in mapOverlaysJson still triggers purge on account switch and migrates to LocalSettingsEntity.lastAccountId', () async {
    final store = _TrackingStore();
    store.box<SettingsEntity>().put(
      SettingsEntity(
        id: 'settings-user1',
        languageCode: 'ro',
        unit: 'metric',
        bio: 'user1 bio',
        user: 'user1',
      ),
    );
    store.box<LocalSettingsEntity>().put(
      LocalSettingsEntity(
        mapOverlaysJson: '{"snowCover":true,"lastAccountId":"user1"}',
        lastAccountId: null,
      ),
    );

    final jar = PersistCookieJar(storage: _MemoryCookieStorage());
    final server = _FakeAuthServer(userGetStatus: 200);
    var purgeCount = 0;

    final container = ProviderContainer(
      overrides: [
        objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
        cookieJarProvider.overrideWithValue(jar),
        purgeAccountScopedDataProvider.overrideWithValue((s) async {
          purgeCount++;
          purgeAccountScopedBoxes(s);
        }),
      ],
    );
    addTearDown(container.dispose);

    container.read(apiProvider).httpClientAdapter = server;

    container.listen(authProvider, (_, _) {});
    await container.read(authProvider.future);

    final user2 = await container
        .read(authProvider.notifier)
        .login('hiker2', 'password123');
    expect(user2?.id, 'user2');
    expect(purgeCount, 1);
    expect(store.box<SettingsEntity>().getAll(), isEmpty);

    final localSettings = store.box<LocalSettingsEntity>().getAll().single;
    expect(localSettings.lastAccountId, 'user2');
    expect(localSettings.mapOverlaysJson, contains('"snowCover":true'));
    expect(localSettings.mapOverlaysJson, isNot(contains('lastAccountId')));
  });
}
