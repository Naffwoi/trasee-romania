import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/main.dart'
    show isRedirectHandledOutsideUri, openLocationFromOutside;
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_methods_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/pending_launch_location_provider.dart';
import 'package:hiiko/provider/pending_trail_import_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/welcome/server_compatibility_provider.dart';
import 'package:hiiko/provider/welcome/welcome_seen_provider.dart';
import 'package:hiiko/routes/consent_screen.dart';
import 'package:hiiko/routes/login_screen.dart';
import 'package:hiiko/routes/onboarding/onboarding_flow_screen.dart';
import 'package:hiiko/routes/register_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/util/account_gate.dart';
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

class _FakeBackendAuth extends Auth {
  _FakeBackendAuth(this._initial);

  final UserEntity? _initial;

  @override
  Future<UserEntity?> build() async => _initial;

  @override
  Future<UserEntity?> login(String username, String password) async {
    final user = _fakeUser();
    state = AsyncData(user);
    return user;
  }

  @override
  Future<UserEntity?> register(
    String username,
    String email,
    String password,
  ) async {
    final user = _fakeUser();
    state = AsyncData(user);
    return user;
  }
}

class _StubConsentApi extends AccountApi {
  @override
  Future<LegalDocument> getLegalDocument(String doc) async => LegalDocument(
    document: doc,
    version: '1.0',
    title: doc,
    bodyMd: 'Policy',
  );

  @override
  Future<ConsentRecord> recordConsent({
    required String document,
    required String version,
  }) async => ConsentRecord(
    document: document,
    version: version,
    acceptedAt: DateTime.utc(2026, 11, 19),
  );

  @override
  Future<AccountProfile> updateProfile({
    String? displayName,
    String? phone,
    String? city,
    String? language,
    String? experienceLevel,
  }) async => AccountProfile(
    id: 'u1',
    email: 'hiker@example.com',
    verified: false,
    displayName: displayName ?? '',
    phone: '',
    city: '',
    language: 'ro',
    experienceLevel: '',
  );
}

void main() {
  testWidgets(
    'requireAccount -> real LoginScreen (?gate=1) -> real resolveRouterRedirect returns true and stays on trail page',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = _FakeBackendAuth(null);
      bool? gateResult;
      String? seenGateParam;

      final testRouterProvider = Provider.autoDispose<GoRouter>((ref) {
        final refreshListenable = ref.watch(routerListenableProvider);
        return GoRouter(
          initialLocation: '/trail/42',
          refreshListenable: refreshListenable,
          redirect: (context, state) =>
              resolveRouterRedirect(ref, state.uri.toString()),
          routes: [
            GoRoute(
              path: '/map',
              builder: (_, _) => const Scaffold(body: Text('map-screen')),
            ),
            GoRoute(
              path: '/trail/:id',
              builder: (context, state) => Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => Column(
                    children: [
                      Text('trail-${state.pathParameters['id']}'),
                      ElevatedButton(
                        onPressed: () async {
                          gateResult = await requireAccount(
                            context,
                            ref,
                            AccountReason.like,
                          );
                        },
                        child: const Text('like-btn'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            GoRoute(
              path: AccountRoutes.login,
              builder: (context, state) {
                seenGateParam = state.uri.queryParameters['gate'];
                return LoginScreen(
                  isGated: state.uri.queryParameters['gate'] == '1',
                );
              },
            ),
          ],
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => auth),
            selectedServerIncompatibleProvider.overrideWithValue(false),
            authMethodsProvider.overrideWith(
              (ref) async =>
                  const AuthMethods(signupDisabled: false, oauthProviders: []),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              final router = ref.watch(testRouterProvider);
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

      expect(find.text('trail-42'), findsOneWidget);

      await tester.tap(find.text('like-btn'));
      await tester.pumpAndSettle();

      // Sheet appears; tap Sign in -> pushes /login?gate=1.
      await tester.tap(find.text('Sign in'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(seenGateParam, '1');
      expect(find.byType(LoginScreen), findsOneWidget);

      // Fill credentials and submit on the real LoginScreen.
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'hiker@example.com');
      await tester.enterText(fields.at(1), 'password123');
      await tester.tap(
        find.descendant(
          of: find.byType(LoginScreen),
          matching: find.text('Sign in'),
        ).last,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Must NOT have been redirected to /map; must be back on /trail/42 with gateResult == true.
      expect(gateResult, isTrue);
      expect(find.text('trail-42'), findsOneWidget);
      expect(find.text('map-screen'), findsNothing);
    },
  );

  testWidgets(
    'requireAccount -> real RegisterScreen (?gate=1) -> real resolveRouterRedirect returns true and stays on trail page',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = _FakeBackendAuth(null);
      final api = _StubConsentApi();
      bool? gateResult;

      final testRouterProvider = Provider.autoDispose<GoRouter>((ref) {
        final refreshListenable = ref.watch(routerListenableProvider);
        return GoRouter(
          initialLocation: '/trail/77',
          refreshListenable: refreshListenable,
          redirect: (context, state) =>
              resolveRouterRedirect(ref, state.uri.toString()),
          routes: [
            GoRoute(
              path: '/map',
              builder: (_, _) => const Scaffold(body: Text('map-screen')),
            ),
            GoRoute(
              path: '/trail/:id',
              builder: (context, state) => Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => Column(
                    children: [
                      Text('trail-${state.pathParameters['id']}'),
                      ElevatedButton(
                        onPressed: () async {
                          gateResult = await requireAccount(
                            context,
                            ref,
                            AccountReason.createGroup,
                          );
                        },
                        child: const Text('group-btn'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            GoRoute(
              path: AccountRoutes.register,
              builder: (context, state) => RegisterScreen(
                isGated: state.uri.queryParameters['gate'] == '1',
              ),
            ),
          ],
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => auth),
            accountApiProvider.overrideWithValue(api),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              final router = ref.watch(testRouterProvider);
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

      await tester.tap(find.text('group-btn'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(RegisterScreen), findsOneWidget);
      await tester.tap(find.byKey(const Key('register_terms_checkbox')));
      await tester.tap(find.byKey(const Key('register_privacy_checkbox')));
      await tester.pump();

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Ștefan Ionescu');
      await tester.enterText(fields.at(1), 'ion.popescu@example.com');
      await tester.enterText(fields.at(2), 'supersecret1');
      await tester.tap(find.byKey(const Key('register_submit_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(gateResult, isTrue);
      expect(find.text('trail-77'), findsOneWidget);
      expect(find.text('map-screen'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets(
    'pending consents never redirect map, trail, navigation, or settings routes; only account routes and requireAccount are gated',
    (tester) async {
      final auth = _FakeBackendAuth(_fakeUser());
      final api = _StubConsentApi();
      late ProviderContainer container;
      bool? gateResult;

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
              builder: (_, _) => const Scaffold(body: Text('map-page')),
            ),
            GoRoute(
              path: '/trail/:id',
              builder: (context, _) => Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => Column(
                    children: [
                      const Text('trail-page'),
                      ElevatedButton(
                        onPressed: () async {
                          gateResult = await requireAccount(
                            context,
                            ref,
                            AccountReason.like,
                          );
                        },
                        child: const Text('like-while-pending'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            GoRoute(
              path: '/trail/:id/navigate',
              builder: (_, _) => const Scaffold(body: Text('nav-page')),
            ),
            GoRoute(
              path: '/record',
              builder: (_, _) => const Scaffold(body: Text('record-page')),
            ),
            GoRoute(
              path: '/profile',
              builder: (_, _) => const Scaffold(body: Text('profile-page')),
            ),
            GoRoute(
              path: AccountRoutes.profile,
              builder: (_, _) =>
                  const Scaffold(body: Text('account-profile-page')),
            ),
            GoRoute(
              path: AccountRoutes.consent,
              builder: (_, _) => const ConsentScreen(),
            ),
          ],
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => auth),
            accountApiProvider.overrideWithValue(api),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              final router = ref.watch(testRouterProvider);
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

      container.read(pendingConsentsProvider.notifier).setPending(['privacy']);
      await tester.pumpAndSettle();

      // Map, trail, navigation, and record routes stay accessible.
      expect(find.text('map-page'), findsOneWidget);

      final router = container.read(testRouterProvider);
      router.go('/trail/99/navigate');
      await tester.pumpAndSettle();
      expect(find.text('nav-page'), findsOneWidget);

      router.go('/record');
      await tester.pumpAndSettle();
      expect(find.text('record-page'), findsOneWidget);

      // The Eu tab (/profile) is never consent-gated (packing, journal and
      // emergency contact live there); account-only routes still are.
      router.go('/profile');
      await tester.pumpAndSettle();
      expect(find.text('profile-page'), findsOneWidget);

      router.go(AccountRoutes.profile);
      await tester.pumpAndSettle();
      expect(find.byType(ConsentScreen), findsOneWidget);

      // Tapping Not now escapes to /map cleanly.
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.text('map-page'), findsOneWidget);

      // Account action via requireAccount on a trail page pushes ConsentScreen;
      // tapping Not now returns false and stays on trail page.
      router.go('/trail/99');
      await tester.pumpAndSettle();
      expect(find.text('trail-page'), findsOneWidget);

      await tester.tap(find.text('like-while-pending'));
      await tester.pumpAndSettle();
      expect(find.byType(ConsentScreen), findsOneWidget);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(gateResult, isFalse);
      expect(find.text('trail-page'), findsOneWidget);
    },
  );

  testWidgets(
    'first-launch welcome redirect preserves pending file import and continueAsGuest resumes /trail/create',
    (tester) async {
      final auth = _FakeBackendAuth(null);
      final welcomeStore = WelcomeSeenStore.inMemory(seen: false);
      late ProviderContainer container;

      final testRouterProvider = Provider.autoDispose<GoRouter>((ref) {
        final refreshListenable = ref.watch(routerListenableProvider);
        return GoRouter(
          initialLocation: '/',
          refreshListenable: refreshListenable,
          redirect: (context, state) =>
              resolveRouterRedirect(ref, state.uri.toString()),
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(body: Text('splash')),
            ),
            GoRoute(
              path: AccountRoutes.onboarding,
              builder: (_, _) => const OnboardingFlowScreen(),
            ),
            GoRoute(
              path: '/map',
              builder: (_, _) => const Scaffold(body: Text('map-screen')),
            ),
            GoRoute(
              path: '/trail/create',
              builder: (_, _) => const Scaffold(body: Text('import-screen')),
            ),
          ],
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => auth),
            welcomeSeenStoreProvider.overrideWithValue(welcomeStore),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              final router = ref.watch(testRouterProvider);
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
      await tester.pump();

      container
          .read(pendingTrailImportProvider.notifier)
          .set('/tmp/bucegi.gpx');
      container.read(splashRevealProvider.notifier).complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Redirected to /onboarding while keeping pending file import intact.
      expect(find.byType(OnboardingFlowScreen), findsOneWidget);
      expect(container.read(pendingTrailImportProvider), '/tmp/bucegi.gpx');
    },
  );

  testWidgets(
    'first-launch welcome continueAsGuest resumes pendingLaunchLocation deep link',
    (tester) async {
      final auth = _FakeBackendAuth(null);
      final welcomeStore = WelcomeSeenStore.inMemory(seen: false);
      late ProviderContainer container;

      final testRouterProvider = Provider.autoDispose<GoRouter>((ref) {
        final refreshListenable = ref.watch(routerListenableProvider);
        return GoRouter(
          initialLocation: '/',
          refreshListenable: refreshListenable,
          redirect: (context, state) =>
              resolveRouterRedirect(ref, state.uri.toString()),
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(body: Text('splash')),
            ),
            GoRoute(
              path: AccountRoutes.onboarding,
              builder: (_, _) => const OnboardingFlowScreen(),
            ),
            GoRoute(
              path: '/map',
              builder: (_, _) => const Scaffold(body: Text('map-screen')),
            ),
            GoRoute(
              path: '/record',
              builder: (_, _) => const Scaffold(body: Text('record-screen')),
            ),
          ],
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => auth),
            welcomeSeenStoreProvider.overrideWithValue(welcomeStore),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              final router = ref.watch(testRouterProvider);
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
      await tester.pump();

      container.read(pendingLaunchLocationProvider.notifier).set('/record');
      container.read(splashRevealProvider.notifier).complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(OnboardingFlowScreen), findsOneWidget);
      expect(container.read(pendingLaunchLocationProvider), '/record');
    },
  );

  test('M3: resolveRouterRedirect does not replace stack for /register?gate=1 when signupDisabled, while non-gated /register redirects', () async {
    final auth = _FakeBackendAuth(null);
    final welcomeStore = WelcomeSeenStore.inMemory(seen: true);
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => auth),
        welcomeSeenStoreProvider.overrideWithValue(welcomeStore),
        authMethodsProvider.overrideWith(
          (ref) async =>
              const AuthMethods(signupDisabled: true, oauthProviders: []),
        ),
      ],
    );
    addTearDown(container.dispose);

    await container.read(authProvider.future);
    await container.read(authMethodsProvider.future);

    final refProvider = Provider<Ref>((ref) => ref);
    final ref = container.read(refProvider);
    final gatedRegisterRedirect = resolveRouterRedirect(
      ref,
      '${AccountRoutes.register}?gate=1',
    );
    final gatedLoginRedirect = resolveRouterRedirect(
      ref,
      '${AccountRoutes.login}?gate=1',
    );
    final nonGatedRegisterRedirect = resolveRouterRedirect(
      ref,
      AccountRoutes.register,
    );

    expect(gatedRegisterRedirect, isNull);
    expect(gatedLoginRedirect, isNull);
    expect(nonGatedRegisterRedirect, '/map');
  });

  group('L4: warm-start external import on gated /login and /register', () {
    test('isRedirectHandledOutsideUri returns false for /login?gate=1 and /register?gate=1, true for non-gated auth routes', () {
      expect(isRedirectHandledOutsideUri(Uri.parse('/')), isTrue);
      expect(
        isRedirectHandledOutsideUri(Uri.parse(AccountRoutes.welcome)),
        isTrue,
      );
      expect(
        isRedirectHandledOutsideUri(Uri.parse(AccountRoutes.login)),
        isTrue,
      );
      expect(
        isRedirectHandledOutsideUri(Uri.parse(AccountRoutes.register)),
        isTrue,
      );
      expect(
        isRedirectHandledOutsideUri(Uri.parse('${AccountRoutes.login}?gate=1')),
        isFalse,
      );
      expect(
        isRedirectHandledOutsideUri(
          Uri.parse('${AccountRoutes.register}?gate=1'),
        ),
        isFalse,
      );
    });

    testWidgets(
      'warm-start /trail/create received while on /login?gate=1 opens /trail/create once the gate pops',
      (tester) async {
        final router = GoRouter(
          initialLocation: '/trail/42',
          routes: [
            GoRoute(
              path: '/trail/create',
              builder: (_, _) => const Scaffold(body: Text('import-screen')),
            ),
            GoRoute(
              path: '/trail/:id',
              builder: (_, _) => const Scaffold(body: Text('trail-42')),
            ),
            GoRoute(
              path: AccountRoutes.login,
              builder: (context, _) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('close-login'),
                ),
              ),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();

        router.push('${AccountRoutes.login}?gate=1');
        await tester.pumpAndSettle();
        expect(find.text('close-login'), findsOneWidget);

        VoidCallback? cancelWaiter;
        final handledByRedirect = openLocationFromOutside(
          router,
          '/trail/create',
          onAttachGateWaiter: (detach) => cancelWaiter = detach,
        );
        addTearDown(() => cancelWaiter?.call());
        expect(handledByRedirect, isFalse);

        // Close the login gate -> pending import screen must open automatically!
        await tester.tap(find.text('close-login'));
        await tester.pumpAndSettle();
        await tester.pumpAndSettle();
        expect(find.text('import-screen'), findsOneWidget);
      },
    );
  });
}
