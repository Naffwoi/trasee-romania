import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/cookie_jar_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/welcome/welcome_seen_provider.dart';
import 'package:hiiko/routes/update_required_screen.dart';
import 'package:hiiko/util/app_config.dart';

class _GuestStubAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

class _MemStorage implements Storage {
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

class _SeenWelcome extends WelcomeSeenNotifier {
  @override
  bool build() => true;
}

class _MinVersionAdapter implements HttpClientAdapter {
  _MinVersionAdapter(this.minVersion);
  String minVersion;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({'ok': true}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        'x-min-app-version': [minVersion],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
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

  testWidgets(
    'X-Min-App-Version higher than app version opens /update-required once per start, Later returns to /map, and Update opens downloads URL',
    (tester) async {
      final launchedUris = <Uri>[];
      final adapter = _MinVersionAdapter('0.3.0');
      late ProviderContainer container;

      final testRouterProvider = Provider.autoDispose<GoRouter>((ref) {
        final refreshListenable = ref.watch(routerListenableProvider);
        return GoRouter(
          initialLocation: '/map',
          refreshListenable: refreshListenable,
          redirect: (context, state) =>
              resolveRouterRedirect(ref, state.uri.toString()),
          routes: [
            GoRoute(
              path: '/map',
              builder: (_, _) => const Scaffold(body: Text('map-screen')),
            ),
            GoRoute(
              path: UpdateRequiredScreen.routePath,
              builder: (_, _) => UpdateRequiredScreen(
                onLaunchUrl: (uri) async {
                  launchedUris.add(uri);
                  return true;
                },
              ),
            ),
          ],
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cookieJarProvider.overrideWithValue(PersistCookieJar(storage: _MemStorage())),
            authProvider.overrideWith(_GuestStubAuth.new),
            welcomeSeenProvider.overrideWith(_SeenWelcome.new),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              container.read(apiProvider).httpClientAdapter = adapter;
              final router = ref.watch(testRouterProvider);
              return MaterialApp.router(
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('ro'),
                routerConfig: router,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('map-screen'), findsOneWidget);

      // Trigger a backend response carrying X-Min-App-Version: 0.3.0 (> 0.2.1).
      // Note: Dio schedules Timer.run internally, so pump FakeAsync rather than
      // awaiting directly on the FakeAsync zone without pumping.
      unawaited(container.read(apiProvider).get<dynamic>('/legal/terms'));
      await tester.pumpAndSettle();

      expect(find.byType(UpdateRequiredScreen), findsOneWidget);
      expect(find.text('Actualizează aplicația'), findsOneWidget);

      // Tap "Actualizează" -> opens $kDefaultServerUrl/downloads/
      await tester.tap(find.text('Actualizează'));
      await tester.pumpAndSettle();
      expect(launchedUris, [Uri.parse('$kDefaultServerUrl/downloads/')]);

      // Tap "Mai târziu" -> returns to /map
      await tester.tap(find.text('Mai târziu'));
      await tester.pumpAndSettle();
      expect(find.text('map-screen'), findsOneWidget);
      expect(find.byType(UpdateRequiredScreen), findsNothing);

      // Subsequent backend responses in the same app start must NOT re-open /update-required!
      unawaited(container.read(apiProvider).get<dynamic>('/legal/terms'));
      await tester.pumpAndSettle();
      expect(find.text('map-screen'), findsOneWidget);
      expect(find.byType(UpdateRequiredScreen), findsNothing);
    },
  );
}
