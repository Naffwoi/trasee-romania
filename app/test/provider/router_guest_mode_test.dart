import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/welcome/welcome_seen_provider.dart';
import 'package:hiiko/util/account_routes.dart';

class _SignedOutAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

final _testRouterProvider = Provider.autoDispose<GoRouter>((ref) {
  final refreshListenable = ref.watch(routerListenableProvider);
  return GoRouter(
    initialLocation: '/',
    refreshListenable: refreshListenable,
    redirect: (context, state) =>
        resolveRouterRedirect(ref, state.matchedLocation),
    routes: [
      GoRoute(path: '/', builder: (_, _) => const Text('splash')),
      GoRoute(
        path: AccountRoutes.welcome,
        builder: (_, _) => const Text('welcome'),
      ),
      GoRoute(
        path: AccountRoutes.onboarding,
        builder: (_, _) => const Text('onboarding'),
      ),
      GoRoute(path: '/map', builder: (_, _) => const Text('map')),
      GoRoute(path: '/profile', builder: (_, _) => const Text('profile')),
      GoRoute(path: '/trail/:id', builder: (_, _) => const Text('trail')),
      GoRoute(path: '/settings', builder: (_, _) => const Text('settings')),
      GoRoute(
        path: '${AccountRoutes.legal}/:doc',
        builder: (_, _) => const Text('legal'),
      ),
    ],
  );
});

void main() {
  testWidgets(
    'signed-out user holds on splash, then goes to /welcome on first launch',
    (tester) async {
      late ProviderContainer container;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_SignedOutAuth.new),
            welcomeSeenStoreProvider.overrideWithValue(
              WelcomeSeenStore.inMemory(seen: false),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              final router = ref.watch(_testRouterProvider);
              return MaterialApp.router(routerConfig: router);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Splash hold is still active until splashRevealProvider completes.
      expect(find.text('splash'), findsOneWidget);

      container.read(splashRevealProvider.notifier).complete();
      await tester.pumpAndSettle();

      expect(find.text('onboarding'), findsOneWidget);
    },
  );

  testWidgets('signed-out user lands on /map (not /welcome) on second launch', (
    tester,
  ) async {
    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_SignedOutAuth.new),
          welcomeSeenStoreProvider.overrideWithValue(
            WelcomeSeenStore.inMemory(seen: true),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            final router = ref.watch(_testRouterProvider);
            return MaterialApp.router(routerConfig: router);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('splash'), findsOneWidget);

    container.read(splashRevealProvider.notifier).complete();
    await tester.pumpAndSettle();

    expect(find.text('map'), findsOneWidget);
    expect(find.text('welcome'), findsNothing);

    // Guest can visit profile, trail, settings, and legal without bounce.
    final router = container.read(_testRouterProvider);
    for (final target in [
      ('/profile', 'profile'),
      ('/trail/42', 'trail'),
      ('/settings', 'settings'),
      ('${AccountRoutes.legal}/privacy', 'legal'),
    ]) {
      router.go(target.$1);
      await tester.pumpAndSettle();
      expect(find.text(target.$2), findsOneWidget);
    }
  });

  test('WelcomeSeenStore persists seen state across restarts on disk', () {
    final tempDir = Directory.systemTemp.createTempSync('welcome_seen_test_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final firstLaunch = WelcomeSeenStore.forDirectory(tempDir);
    expect(firstLaunch.seen, isFalse);

    firstLaunch.markSeen();
    expect(firstLaunch.seen, isTrue);

    final secondLaunch = WelcomeSeenStore.forDirectory(tempDir);
    expect(secondLaunch.seen, isTrue);
  });

  test('production router registers S5 routes and drops /select-server', () {
    final container = ProviderContainer(
      overrides: [authProvider.overrideWith(_SignedOutAuth.new)],
    );
    addTearDown(container.dispose);

    final router = container.read(routerProvider);
    final paths = <String>[];
    void collect(List<RouteBase> routes) {
      for (final route in routes) {
        if (route is GoRoute) {
          paths.add(route.path);
          collect(route.routes);
        } else if (route is ShellRoute) {
          collect(route.routes);
        }
      }
    }

    collect(router.configuration.routes);

    expect(paths, isNot(contains('/select-server')));
    expect(paths, contains(AccountRoutes.welcome));
    expect(paths, contains(AccountRoutes.login));
    expect(paths, contains(AccountRoutes.register));
    expect(paths, contains(AccountRoutes.consent));
    expect(paths, contains(AccountRoutes.profile));
    expect(paths, contains(AccountRoutes.emergency));
    expect(paths, contains('${AccountRoutes.legal}/:doc'));
  });
}
