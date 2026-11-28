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
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/cookie_jar_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/welcome/welcome_seen_provider.dart';
import 'package:hiiko/routes/consent_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/services/device_session_store.dart';
import 'package:hiiko/util/account_routes.dart';

class _MemCookieStorage implements Storage {
  final _m = <String, String>{};
  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {}
  @override
  Future<String?> read(String key) async => _m[key];
  @override
  Future<void> write(String key, String value) async => _m[key] = value;
  @override
  Future<void> delete(String key) async => _m.remove(key);
  @override
  Future<void> deleteAll(List<String> keys) async => keys.forEach(_m.remove);
}

class _EmptyBox<T> extends Fake implements Box<T> {
  @override
  List<T> getAll() => <T>[];
  @override
  int removeAll() => 0;
  @override
  int put(T object, {PutMode mode = PutMode.put}) => 1;
}

class _EmptyStore extends Fake implements Store {
  @override
  Box<T> box<T>() => _EmptyBox<T>();
  @override
  R runInTransaction<R>(TxMode mode, R Function() fn) => fn();
}

class _TestObjectBox extends ObjectBox {
  _TestObjectBox(this._store);
  final Store _store;
  @override
  Store build() => _store;
}

/// Storage whose every operation throws a [PlatformException], like the iOS
/// keychain while the phone is locked.
class _ThrowingStorage extends FlutterSecureStorage {
  const _ThrowingStorage();
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => throw PlatformException(code: '-25308', message: 'locked');
  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => throw PlatformException(code: '-25308', message: 'locked');
  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => throw PlatformException(code: '-25308', message: 'locked');
}

class _Adapter implements HttpClientAdapter {
  _Adapter({this.status = 200, this.body = const {'ok': true}});
  final int status;
  final Map<String, Object?> body;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _GuestAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

class _SeenWelcome extends WelcomeSeenNotifier {
  @override
  bool build() => true;
}

Widget _app(GoRouter router) => MaterialApp.router(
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

  group('bug 1: unreadable secure storage must not hang requests', () {
    test('store.read returns null when storage throws PlatformException', () async {
      final store = DeviceSessionStore(storage: const _ThrowingStorage());
      expect(await store.read(), isNull);
    });

    test('request still completes as guest when the store throws', () async {
      final adapter = _Adapter();
      final container = ProviderContainer(
        overrides: [
          cookieJarProvider.overrideWithValue(
            PersistCookieJar(storage: _MemCookieStorage()),
          ),
          deviceSessionStoreProvider.overrideWithValue(
            DeviceSessionStore(storage: const _ThrowingStorage()),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(apiProvider).httpClientAdapter = adapter;

      final res = await container
          .read(apiProvider)
          .get<dynamic>('/live/heartbeat')
          .timeout(const Duration(seconds: 5));
      expect(res.statusCode, 200);
      expect(adapter.requests.single.headers['Authorization'], isNull);
    });

    test('interceptor still forwards when the store itself throws', () async {
      final adapter = _Adapter();
      final container = ProviderContainer(
        overrides: [
          cookieJarProvider.overrideWithValue(
            PersistCookieJar(storage: _MemCookieStorage()),
          ),
          deviceSessionStoreProvider.overrideWithValue(_ExplodingStore()),
        ],
      );
      addTearDown(container.dispose);
      container.read(apiProvider).httpClientAdapter = adapter;

      final res = await container
          .read(apiProvider)
          .get<dynamic>('/map/search')
          .timeout(const Duration(seconds: 5));
      expect(res.statusCode, 200);
    });
  });

  group('bug 3: stale device token without a saved user', () {
    test('startup with no saved user deletes the stored device token', () async {
      FlutterSecureStorage.setMockInitialValues({
        DeviceSessionStore.tokenKey: 'wds_old_account',
        DeviceSessionStore.sessionIdKey: 'sess_old',
      });
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(_EmptyStore())),
          cookieJarProvider.overrideWithValue(
            PersistCookieJar(storage: _MemCookieStorage()),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(authProvider, (_, _) {});
      expect(await container.read(authProvider.future), isNull);

      expect(await container.read(deviceSessionStoreProvider).read(), isNull);
      final raw = DeviceSessionStore();
      expect(await raw.read(), isNull);
    });
  });

  group('bug 6: session_revoked as guest', () {
    test('deletes the token, issues one request and does not loop', () async {
      final adapter = _Adapter(
        status: 401,
        body: const {
          'code': 'session_revoked',
          'error': 'session_revoked',
          'message': 'revoked',
        },
      );
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWith(() => _TestObjectBox(_EmptyStore())),
          cookieJarProvider.overrideWithValue(
            PersistCookieJar(storage: _MemCookieStorage()),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(authProvider, (_, _) {});
      await container.read(authProvider.future);
      container.read(apiProvider).httpClientAdapter = adapter;

      final store = container.read(deviceSessionStoreProvider);
      await store.write(token: 'wds_revoked', sessionId: 'sess');

      await expectLater(
        container.read(apiProvider).get<dynamic>('/live/heartbeat'),
        throwsA(isA<DioException>()),
      );
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      expect(await store.read(), isNull);
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.headers['Authorization'], 'Bearer wds_revoked');
      expect(container.read(authProvider).value, isNull);
    });
  });

  group('bug 2: min-version redirect never interrupts live screens', () {
    late ProviderContainer container;
    late Ref ref;

    setUp(() {
      container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(_GuestAuth.new),
          welcomeSeenProvider.overrideWith(_SeenWelcome.new),
        ],
      );
      addTearDown(container.dispose);
    });

    Future<void> arm() async {
      await container.read(authProvider.future);
      ref = container.read(Provider<Ref>((r) => r));
      container.read(appUpdateRequiredProvider.notifier).requireUpdate();
    }

    test('navigation, recording and trail routes are left alone', () async {
      await arm();
      for (final loc in const [
        '/trail/42/navigate',
        '/record',
        '/trail/42',
        '/settings',
      ]) {
        expect(resolveRouterRedirect(ref, loc), isNull, reason: loc);
      }
    });

    test('map still redirects to the update page', () async {
      await arm();
      expect(resolveRouterRedirect(ref, '/map'), '/update-required');
      expect(resolveRouterRedirect(ref, '/update-required'), isNull);
    });

    test('dismissed ("Mai tarziu") never re-triggers this session', () async {
      await arm();
      container.read(appUpdateRequiredProvider.notifier).dismiss();
      container.read(appUpdateRequiredProvider.notifier).requireUpdate();
      expect(container.read(appUpdateRequiredProvider), isFalse);
      expect(resolveRouterRedirect(ref, '/map'), isNull);
    });
  });

  group('bug 4: background consent_required must not re-open the screen', () {
    Future<ProviderContainer> pump(
      WidgetTester tester, {
      required String initial,
      required List<String> pushedLog,
    }) async {
      late ProviderContainer container;
      final adapter = _Adapter(
        status: 403,
        body: const {
          'code': 'consent_required',
          'message': 'missing',
          'details': {
            'missing': ['terms'],
          },
        },
      );
      final router = GoRouter(
        initialLocation: initial,
        routes: [
          GoRoute(
            path: '/map',
            builder: (_, _) => const Scaffold(body: Text('map-screen')),
          ),
          GoRoute(
            path: '/record',
            builder: (_, _) => const Scaffold(body: Text('record-screen')),
          ),
          GoRoute(
            path: AccountRoutes.consent,
            builder: (_, _) {
              pushedLog.add('consent');
              return const ConsentScreen();
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cookieJarProvider.overrideWithValue(
              PersistCookieJar(storage: _MemCookieStorage()),
            ),
            authProvider.overrideWith(_GuestAuth.new),
            accountApiProvider.overrideWithValue(_NoopAccountApi()),
          ],
          child: Consumer(
            builder: (context, r, _) {
              container = ProviderScope.containerOf(context);
              container.read(apiProvider).httpClientAdapter = adapter;
              container
                  .read(consentNavigationControllerProvider)
                  .attachRouter(router);
              container.read(consentPromptPolicyProvider).attachRouter(router);
              return _app(router);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    Future<void> fireWrite(WidgetTester tester, ProviderContainer c) async {
      unawaited(
        c
            .read(apiProvider)
            .post<dynamic>('/trail/1/like')
            .then<void>((_) {}, onError: (_) {}),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('opens once, then stays closed after dismissal', (tester) async {
      final log = <String>[];
      final c = await pump(tester, initial: '/map', pushedLog: log);
      await fireWrite(tester, c);
      expect(find.byType(ConsentScreen), findsOneWidget);

      Navigator.of(tester.element(find.byType(ConsentScreen))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(ConsentScreen), findsNothing);

      await fireWrite(tester, c);
      await fireWrite(tester, c);
      expect(find.byType(ConsentScreen), findsNothing);
      expect(log, hasLength(1));
    });

    testWidgets('never opens on top of a recording route', (tester) async {
      final log = <String>[];
      final c = await pump(tester, initial: '/record', pushedLog: log);
      await fireWrite(tester, c);
      expect(find.byType(ConsentScreen), findsNothing);
      expect(find.text('record-screen'), findsOneWidget);
      expect(log, isEmpty);
    });
  });
}

class _ExplodingStore extends DeviceSessionStore {
  @override
  Future<DeviceSession?> read() async =>
      throw PlatformException(code: 'boom', message: 'unreadable');
}

class _NoopAccountApi extends AccountApi {}
