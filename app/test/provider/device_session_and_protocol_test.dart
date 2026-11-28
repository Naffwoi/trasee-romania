import 'dart:async';
import 'dart:convert';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:objectbox/objectbox.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:hiiko/entities/local_settings_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_en.dart';
import 'package:hiiko/models/oauth_provider.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/cookie_jar_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/routes/consent_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/services/device_session_store.dart';
import 'package:hiiko/services/trail_live_service.dart';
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

UserEntity _makeUser({String id = 'user1'}) => UserEntity(
  id: id,
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor1',
  username: 'hiker',
  preferredUsername: 'hiker',
  email: 'hiker@example.com',
  iri: '$kDefaultServerUrl/u/hiker',
  serverUrl: kDefaultServerUrl,
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
)..obxId = 1;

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

class _SimpleBox<T> extends Fake implements Box<T> {
  final List<T> rows = <T>[];

  @override
  List<T> getAll() => List.of(rows);

  @override
  int put(T object, {PutMode mode = PutMode.put}) {
    if (object is LocalSettingsEntity && rows.isNotEmpty) {
      rows[0] = object;
      return 1;
    }
    rows.add(object);
    return rows.length;
  }

  @override
  int removeAll() {
    final c = rows.length;
    rows.clear();
    return c;
  }

  @override
  QueryBuilder<T> query([Condition<T>? qc]) => _SimpleQueryBuilder<T>(rows);
}

class _SimpleQueryBuilder<T> extends Fake implements QueryBuilder<T> {
  _SimpleQueryBuilder(this.rows);
  final List<T> rows;

  @override
  Query<T> build() => _SimpleQuery<T>(rows);
}

class _SimpleQuery<T> extends Fake implements Query<T> {
  _SimpleQuery(this.rows);
  final List<T> rows;

  @override
  List<T> find() => List.of(rows);

  @override
  T? findFirst() => rows.firstOrNull;

  @override
  void close() {}
}

class _SimpleStore extends Fake implements Store {
  final _boxes = <Type, Object>{};

  @override
  Box<T> box<T>() => _boxes.putIfAbsent(T, _SimpleBox<T>.new) as Box<T>;

  @override
  R runInTransaction<R>(TxMode mode, R Function() fn) => fn();
}

class _TestObjectBox extends ObjectBox {
  _TestObjectBox(this._store);
  final Store _store;

  @override
  Store build() => _store;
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
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Condition not met within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

class _ProtocolServer implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  int accountStatus = 200;
  Map<String, Object?>? accountErrorBody;
  int mintCalls = 0;
  int deleteCurrentCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.method == 'PUT' && options.path.endsWith('/user')) {
      return _json(_userPayload, 200);
    }
    if (options.method == 'POST' && options.path.endsWith('/auth/login')) {
      return _json(
        {'token': 'pb-jwt', 'record': _userPayload},
        200,
        {
          'set-cookie': ['pb_auth=cookie-secret; Path=/; HttpOnly'],
        },
      );
    }
    if (options.method == 'POST' &&
        options.path.endsWith('/auth/oauth/app-state')) {
      return _json({'state': 'oauth-state-1', 'expiresIn': 600}, 200);
    }
    if (options.method == 'POST' && options.path.endsWith('/auth/oauth')) {
      return _json(
        {'token': 'pb-jwt', 'record': _userPayload},
        200,
        {
          'set-cookie': ['pb_auth=oauth-cookie; Path=/; HttpOnly'],
        },
      );
    }
    if (options.method == 'GET' && options.path.endsWith('/user/user1')) {
      return _json(_userPayload, 200);
    }
    if (options.method == 'POST' &&
        options.path.endsWith('/auth/device-session')) {
      mintCalls++;
      return _json({
        'id': 'sess-$mintCalls',
        'token': 'wds_token_$mintCalls',
        'created': '2026-11-19T12:00:00Z',
      }, 201);
    }
    if (options.method == 'GET' && options.path.endsWith('/account')) {
      if (accountStatus != 200) {
        return _json(
          accountErrorBody ??
              {'code': 'unauthorized', 'message': 'Unauthorized'},
          accountStatus,
        );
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
        'missing_consents': <String>[],
      }, 200);
    }
    if (options.method == 'DELETE' &&
        options.path.endsWith('/account/devices/current')) {
      deleteCurrentCalls++;
      return ResponseBody.fromString('', 204);
    }
    if (options.method == 'POST' && options.path.endsWith('/trail/42/like')) {
      return _json({
        'code': 'consent_required',
        'message': 'Required legal consents missing',
        'details': {
          'missing': ['terms'],
        },
      }, 403);
    }
    if (options.method == 'POST' &&
        options.path.endsWith('/live/heartbeat')) {
      return _json({
        'activeHikers': 0,
        'reports': <Object>[],
        'landmarks': <Object>[],
        'sos': <Object>[],
      }, 200);
    }
    if (options.uri.host == 'cdn.example.org') {
      return _json({'ok': true}, 200);
    }
    return _json({'code': 'not_found', 'message': 'Not found'}, 404);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'hiiko',
      packageName: 'ro.skillfy.trasee',
      version: '0.2.1',
      buildNumber: '21',
      buildSignature: '',
    );
  });

  group('Semver comparison helper', () {
    test('compares versions accurately including build metadata and pre-release', () {
      expect(
        isAppVersionBelowMinimum(
          currentVersion: '0.1.9',
          minVersion: '0.2.0',
        ),
        isTrue,
      );
      expect(
        isAppVersionBelowMinimum(
          currentVersion: '0.2.0',
          minVersion: '0.2.0',
        ),
        isFalse,
      );
      expect(
        isAppVersionBelowMinimum(
          currentVersion: '0.2.1+21',
          minVersion: '0.2.0',
        ),
        isFalse,
      );
      expect(
        isAppVersionBelowMinimum(
          currentVersion: '0.2.0-beta.1',
          minVersion: '0.2.0',
        ),
        isTrue,
      );
      expect(
        isAppVersionBelowMinimum(
          currentVersion: 'v0.2.0',
          minVersion: '0.2.0',
        ),
        isFalse,
      );
      expect(
        isAppVersionBelowMinimum(currentVersion: '0.2.1', minVersion: ''),
        isFalse,
      );
      expect(
        isAppVersionBelowMinimum(
          currentVersion: '0.2.1',
          minVersion: 'not-semver',
        ),
        isFalse,
      );
    });
  });

  group('Device session mint, headers, upgrade, revocation, logout', () {
    test('login mints device token, clears pb_auth cookie, and attaches Bearer + X-App-Version only to backend requests', () async {
      final store = _SimpleStore();
      final jar = PersistCookieJar(storage: _MemoryCookieStorage());
      final server = _ProtocolServer();

      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
          cookieJarProvider.overrideWithValue(jar),
          purgeAccountScopedDataProvider.overrideWithValue((_) async {}),
          releaseStaleTrailsToGuestProvider.overrideWithValue(
            (_, _) async => 0,
          ),
        ],
      );
      addTearDown(container.dispose);

      container.listen(authProvider, (_, _) {});
      await container.read(authProvider.future);
      container.read(apiProvider).httpClientAdapter = server;

      final user = await container
          .read(authProvider.notifier)
          .login('hiker', 'secret123');
      expect(user?.id, 'user1');

      final session = await container.read(deviceSessionStoreProvider).read();
      expect(session?.token, 'wds_token_1');
      expect(session?.sessionId, 'sess-1');

      final cookies = await jar.loadForRequest(Uri.parse(kDefaultServerUrl));
      expect(cookies.where((c) => c.name == 'pb_auth'), isEmpty);

      final mintReq = server.requests.singleWhere(
        (r) => r.path.endsWith('/auth/device-session'),
      );
      final mintBody = mintReq.data as Map;
      expect(mintBody['platform'], isIn(['ios', 'android']));
      expect((mintBody['name'] as String), isNotEmpty);

      // Next backend request carries Authorization: Bearer wds_token_1 + X-App-Version: 0.2.1
      await container.read(apiProvider).get<dynamic>('/account');
      final accountReq = server.requests.lastWhere(
        (r) => r.path.endsWith('/account'),
      );
      expect(accountReq.headers['Authorization'], 'Bearer wds_token_1');
      expect(accountReq.headers['X-App-Version'], '0.2.1');

      // Third-party host request does NOT leak Authorization or X-App-Version
      await container
          .read(apiProvider)
          .get<dynamic>('https://cdn.example.org/sprite.json');
      final cdnReq = server.requests.singleWhere(
        (r) => r.uri.host == 'cdn.example.org',
      );
      expect(cdnReq.headers['Authorization'], isNull);
      expect(cdnReq.headers['X-App-Version'], isNull);

      // TrailLiveService backed by apiProvider automatically gets both
      // Authorization: Bearer <token> and X-App-Version alongside X-Device-Token.
      final liveService = container.read(trailLiveServiceProvider);
      expect(liveService, isNotNull);
      await liveService!.sendHeartbeat(lat: 45.5, lon: 25.5);
      final liveReq = server.requests.singleWhere(
        (r) => r.path.endsWith('/live/heartbeat'),
      );
      expect(liveReq.headers['Authorization'], 'Bearer wds_token_1');
      expect(liveReq.headers['X-App-Version'], '0.2.1');
      expect(liveReq.headers['X-Device-Token'], isNotEmpty);
    });

    test('loginWithOAuth and register also mint device token and clear pb_auth', () async {
      const channel = MethodChannel('flutter_web_auth_2');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method != 'authenticate') return null;
            return 'hiiko://oauth-callback?code=c1&state=oauth-state-1';
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final store = _SimpleStore();
      final jar = PersistCookieJar(storage: _MemoryCookieStorage());
      final server = _ProtocolServer();
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
          cookieJarProvider.overrideWithValue(jar),
          purgeAccountScopedDataProvider.overrideWithValue((_) async {}),
        ],
      );
      addTearDown(container.dispose);

      container.listen(authProvider, (_, _) {});
      await container.read(authProvider.future);
      container.read(apiProvider).httpClientAdapter = server;

      final oauthUser = await container
          .read(authProvider.notifier)
          .loginWithOAuth(
            const OAuthProvider(
              name: 'google',
              displayName: 'Google',
              state: 'pb',
              codeVerifier: 'ver',
              url: 'https://accounts.example.com/auth?state=pb',
            ),
          );
      expect(oauthUser?.id, 'user1');
      expect(
        (await container.read(deviceSessionStoreProvider).read())?.token,
        'wds_token_1',
      );
      expect(
        (await jar.loadForRequest(Uri.parse(kDefaultServerUrl))).where(
          (c) => c.name == 'pb_auth',
        ),
        isEmpty,
      );

      final regUser = await container
          .read(authProvider.notifier)
          .register('hiker', 'hiker@example.com', 'secret123');
      expect(regUser?.id, 'user1');
      expect(
        (await container.read(deviceSessionStoreProvider).read())?.token,
        'wds_token_2',
      );
    });

    test('startup upgrade: cached cookie session with no device token mints one via GET /account validation and clears pb_auth', () async {
      final store = _SimpleStore();
      store.box<UserEntity>().put(_makeUser());
      final jar = PersistCookieJar(storage: _MemoryCookieStorage());
      await jar.saveFromResponse(Uri.parse(kDefaultServerUrl), [
        Cookie('pb_auth', 'legacy-cookie'),
      ]);
      final server = _ProtocolServer();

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
      expect(cached?.id, 'user1');

      await _pollUntil(() => container.read(sessionValidatedProvider));

      expect(
        server.requests.any((r) => r.method == 'GET' && r.path.endsWith('/account')),
        isTrue,
      );
      final upgraded = await container.read(deviceSessionStoreProvider).read();
      expect(upgraded?.token, 'wds_token_1');
      expect(
        (await jar.loadForRequest(Uri.parse(kDefaultServerUrl))).where(
          (c) => c.name == 'pb_auth',
        ),
        isEmpty,
      );
    });

    test('401 session_revoked expires session, clears DeviceSessionStore, and emits session_revoked_message toast', () async {
      FlutterSecureStorage.setMockInitialValues({
        DeviceSessionStore.tokenKey: 'wds_revoked',
        DeviceSessionStore.sessionIdKey: 'sess-rev',
      });
      final store = _SimpleStore();
      store.box<UserEntity>().put(_makeUser());
      final jar = PersistCookieJar(storage: _MemoryCookieStorage());
      final server = _ProtocolServer()
        ..accountStatus = 401
        ..accountErrorBody = {
          'code': 'session_revoked',
          'error': 'session_revoked',
          'message': 'Device session has been revoked',
        };

      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
          cookieJarProvider.overrideWithValue(jar),
          releaseStaleTrailsToGuestProvider.overrideWithValue(
            (_, _) async => 0,
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(apiProvider).httpClientAdapter = server;
      container.listen(authProvider, (_, _) {});
      await container.read(authProvider.future);

      await _pollUntil(() => container.read(authProvider).value == null);

      expect(await container.read(deviceSessionStoreProvider).read(), isNull);
      expect(container.read(sessionExpiredProvider), isFalse);
      final toasts = container.read(toastProvider);
      expect(toasts, isNotEmpty);
      expect(
        toasts.last.text,
        isIn([
          AppLocalizationsEn().session_revoked_message,
          'Ai fost deconectat de pe acest dispozitiv.',
        ]),
      );
    });

    test('logout calls DELETE /account/devices/current best-effort with Bearer token, then clears DeviceSessionStore', () async {
      FlutterSecureStorage.setMockInitialValues({
        DeviceSessionStore.tokenKey: 'wds_active',
        DeviceSessionStore.sessionIdKey: 'sess-active',
      });
      final store = _SimpleStore();
      store.box<UserEntity>().put(_makeUser());
      final jar = PersistCookieJar(storage: _MemoryCookieStorage());
      final server = _ProtocolServer();

      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(store)),
          cookieJarProvider.overrideWithValue(jar),
          purgeAccountScopedDataProvider.overrideWithValue((_) async {}),
        ],
      );
      addTearDown(container.dispose);

      container.read(apiProvider).httpClientAdapter = server;
      container.listen(authProvider, (_, _) {});
      await container.read(authProvider.future);
      await _pollUntil(() => container.read(sessionValidatedProvider));

      await container.read(authProvider.notifier).logout();

      expect(server.deleteCurrentCalls, 1);
      final deleteReq = server.requests.singleWhere(
        (r) => r.path.endsWith('/account/devices/current'),
      );
      expect(deleteReq.headers['Authorization'], 'Bearer wds_active');
      expect(await container.read(deviceSessionStoreProvider).read(), isNull);
    });
  });

  group('Consent interceptor (P10)', () {
    testWidgets(
      '403 consent_required sets pendingConsentsProvider, pushes ConsentScreen once without looping, and returns to original screen after accepting',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({
          DeviceSessionStore.tokenKey: 'wds_ok',
          DeviceSessionStore.sessionIdKey: 'sess-ok',
        });
        final server = _ProtocolServer();
        final recordedDocs = <String>[];
        late ProviderContainer container;

        final router = GoRouter(
          initialLocation: '/trail/42',
          routes: [
            GoRoute(
              path: '/trail/:id',
              builder: (context, state) => Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => Column(
                    children: [
                      Text('trail-screen-${state.pathParameters['id']}'),
                      ElevatedButton(
                        onPressed: () async {
                          // Fire two concurrent requests that both return 403 consent_required
                          // to prove ConsentScreen is pushed only once.
                          await Future.wait([
                            ref
                                .read(apiProvider)
                                .post<dynamic>('/trail/42/like')
                                .catchError((_) => Response(
                                      requestOptions: RequestOptions(),
                                    )),
                            ref
                                .read(apiProvider)
                                .post<dynamic>('/trail/42/like')
                                .catchError((_) => Response(
                                      requestOptions: RequestOptions(),
                                    )),
                          ]);
                        },
                        child: const Text('like-trail'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            GoRoute(
              path: AccountRoutes.consent,
              builder: (_, _) => const ConsentScreen(),
            ),
            GoRoute(
              path: '/map',
              builder: (_, _) => const Scaffold(body: Text('map-screen')),
            ),
          ],
        );
        addTearDown(router.dispose);

        final fakeAccountApi = _ConsentRecordingApi(recordedDocs);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cookieJarProvider.overrideWithValue(
                PersistCookieJar(storage: _MemoryCookieStorage()),
              ),
              authProvider.overrideWith(_LoggedInStubAuth.new),
              accountApiProvider.overrideWithValue(fakeAccountApi),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                container.read(apiProvider).httpClientAdapter = server;
                container
                    .read(consentNavigationControllerProvider)
                    .attachRouter(router);
                return MaterialApp.router(
                  localizationsDelegates: const [
                    AppLocalizations.delegate,
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  supportedLocales: AppLocalizations.supportedLocales,
                  locale: const Locale('en'),
                  routerConfig: router,
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('trail-screen-42'), findsOneWidget);

        await tester.tap(find.text('like-trail'));
        await tester.pumpAndSettle();

        expect(container.read(pendingConsentsProvider), ['terms']);
        expect(find.byType(ConsentScreen), findsOneWidget);

        await tester.tap(find.byKey(const Key('consent_accept_button')));
        await tester.pumpAndSettle();

        expect(recordedDocs, ['terms']);
        expect(container.read(pendingConsentsProvider), isEmpty);
        // Popped once right back to the original screen (proving it was not pushed twice!).
        expect(find.byType(ConsentScreen), findsNothing);
        expect(find.text('trail-screen-42'), findsOneWidget);
      },
    );
  });
}

class _LoggedInStubAuth extends Auth {
  @override
  Future<UserEntity?> build() async => _makeUser();
}

class _ConsentRecordingApi extends AccountApi {
  _ConsentRecordingApi(this.recordedDocs);
  final List<String> recordedDocs;

  @override
  Future<LegalDocument> getLegalDocument(String doc) async => LegalDocument(
    document: doc,
    version: '1.0',
    title: doc,
    bodyMd: 'Terms body',
  );

  @override
  Future<ConsentRecord> recordConsent({
    required String document,
    required String version,
  }) async {
    recordedDocs.add(document);
    return ConsentRecord(
      document: document,
      version: version,
      acceptedAt: DateTime.utc(2026, 11, 19),
    );
  }
}
