import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/routes/consent_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/app_config.dart';

UserEntity _fakeUser() => UserEntity(
  id: 'u1',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'a1',
  username: 'hiker',
  preferredUsername: 'hiker',
  email: 'hiker@example.com',
  iri: '$kDefaultServerUrl/u/hiker',
  serverUrl: kDefaultServerUrl,
  created: DateTime.utc(2026, 11, 19),
  updated: DateTime.utc(2026, 11, 19),
);

class _FakeAuth extends Auth {
  int logoutCalls = 0;

  @override
  Future<UserEntity?> build() async => _fakeUser();

  @override
  Future<void> logout() async {
    logoutCalls++;
    ref.read(pendingConsentsProvider.notifier).clear();
    state = const AsyncData(null);
  }
}

class _FakeConsentApi extends AccountApi {
  _FakeConsentApi({
    this.mismatchFirstPrivacy = false,
    this.failTermsOnce = false,
  });

  bool failTermsOnce;

  final bool mismatchFirstPrivacy;
  int _privacyGetCount = 0;
  bool _mismatchThrown = false;
  final recorded = <({String document, String version})>[];

  @override
  Future<LegalDocument> getLegalDocument(String doc) async {
    var version = '1.0';
    if (doc == 'privacy') {
      _privacyGetCount++;
      if (mismatchFirstPrivacy && _privacyGetCount >= 2) {
        version = '2.0';
      }
    }
    return LegalDocument(
      document: doc,
      version: version,
      title: doc,
      bodyMd: 'Policy body',
    );
  }

  @override
  Future<ConsentRecord> recordConsent({
    required String document,
    required String version,
  }) async {
    if (mismatchFirstPrivacy && document == 'privacy' && !_mismatchThrown) {
      _mismatchThrown = true;
      throw DioException(
        requestOptions: RequestOptions(path: '/account/consents'),
        response: Response(
          requestOptions: RequestOptions(path: '/account/consents'),
          statusCode: 409,
          data: {'error': 'version_mismatch', 'expected_version': '2.0'},
        ),
        type: DioExceptionType.badResponse,
      );
    }
    if (failTermsOnce && document == 'terms') {
      failTermsOnce = false;
      throw DioException(
        requestOptions: RequestOptions(path: '/account/consents'),
        type: DioExceptionType.connectionError,
      );
    }
    recorded.add((document: document, version: version));
    return ConsentRecord(
      document: document,
      version: version,
      acceptedAt: DateTime.utc(2026, 11, 19),
    );
  }
}

void main() {
  testWidgets(
    'accepting again after a partial failure does not re-post documents that '
    'already succeeded',
    (tester) async {
      final auth = _FakeAuth();
      final api = _FakeConsentApi(failTermsOnce: true);
      late ProviderContainer container;

      final router = GoRouter(
        initialLocation: AccountRoutes.consent,
        routes: [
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

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => auth),
            accountApiProvider.overrideWithValue(api),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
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
      await container.read(authProvider.future);
      container.read(pendingConsentsProvider.notifier).setPending([
        'privacy',
        'terms',
      ]);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('consent_accept_button')));
      await tester.pumpAndSettle();
      expect(api.recorded.map((r) => r.document), ['privacy']);

      await tester.tap(find.byKey(const Key('consent_accept_button')));
      await tester.pumpAndSettle();
      expect(api.recorded.map((r) => r.document), ['privacy', 'terms']);
    },
  );

  testWidgets(
    'Not now leaves ConsentScreen to /map while keeping user signed in and pending consents intact',
    (tester) async {
      final auth = _FakeAuth();
      final api = _FakeConsentApi();
      late ProviderContainer container;

      final router = GoRouter(
        initialLocation: AccountRoutes.consent,
        routes: [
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

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => auth),
            accountApiProvider.overrideWithValue(api),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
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
      await container.read(authProvider.future);

      container.read(pendingConsentsProvider.notifier).setPending(['privacy']);
      await tester.pumpAndSettle();

      expect(find.text('Not now'), findsOneWidget);
      expect(find.text('Logout'), findsOneWidget);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      expect(find.text('map-screen'), findsOneWidget);
      expect(container.read(authProvider).value, isNotNull);
      expect(container.read(pendingConsentsProvider), ['privacy']);
    },
  );

  testWidgets('Logout button signs out and leaves ConsentScreen', (
    tester,
  ) async {
    final auth = _FakeAuth();
    final api = _FakeConsentApi();
    late ProviderContainer container;

    final router = GoRouter(
      initialLocation: AccountRoutes.consent,
      routes: [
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

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(() => auth),
          accountApiProvider.overrideWithValue(api),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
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
    await container.read(authProvider.future);

    container.read(pendingConsentsProvider.notifier).setPending(['privacy']);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Logout'));
    await tester.pumpAndSettle();

    expect(auth.logoutCalls, 1);
    expect(container.read(authProvider).value, isNull);
    expect(container.read(pendingConsentsProvider), isEmpty);
    expect(find.text('map-screen'), findsOneWidget);
  });

  testWidgets(
    'Accept handles 409 version_mismatch by re-fetching legal doc and retrying once',
    (tester) async {
      final auth = _FakeAuth();
      final api = _FakeConsentApi(mismatchFirstPrivacy: true);
      late ProviderContainer container;

      final router = GoRouter(
        initialLocation: AccountRoutes.consent,
        routes: [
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

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => auth),
            accountApiProvider.overrideWithValue(api),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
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
      await container.read(authProvider.future);

      container.read(pendingConsentsProvider.notifier).setPending(['privacy']);
      await tester.pumpAndSettle();

      await tester.tap(find.text('I agree'));
      await tester.pumpAndSettle();

      expect(api.recorded, equals([(document: 'privacy', version: '2.0')]));
      expect(container.read(pendingConsentsProvider), isEmpty);
      expect(find.text('map-screen'), findsOneWidget);
    },
  );
}
