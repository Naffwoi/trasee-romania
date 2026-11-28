import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/welcome/welcome_seen_provider.dart';
import 'package:hiiko/routes/welcome_screen.dart';
import 'package:hiiko/util/account_routes.dart';

void main() {
  Widget buildHarness(WelcomeSeenStore store) {
    final router = GoRouter(
      initialLocation: AccountRoutes.welcome,
      routes: [
        GoRoute(
          path: AccountRoutes.welcome,
          builder: (_, _) => const WelcomeScreen(),
        ),
        GoRoute(path: '/map', builder: (_, _) => const Text('map-screen')),
        GoRoute(
          path: AccountRoutes.login,
          builder: (_, _) => const Text('login-screen'),
        ),
        GoRoute(
          path: AccountRoutes.register,
          builder: (_, _) => const Text('register-screen'),
        ),
      ],
    );

    return ProviderScope(
      overrides: [welcomeSeenStoreProvider.overrideWithValue(store)],
      child: MaterialApp.router(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        routerConfig: router,
      ),
    );
  }

  testWidgets(
    'shows tagline and three actions without server selector; guest button marks seen and opens /map',
    (tester) async {
      final store = WelcomeSeenStore.inMemory(seen: false);
      await tester.pumpWidget(buildHarness(store));
      // TopographyBackground drives a repeating animation, so pump frames
      // explicitly instead of pumpAndSettle while WelcomeScreen is mounted.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text("Trails, navigation and SOS for Romania's mountains"),
        findsOneWidget,
      );
      expect(find.text('Continue without an account'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Create account'), findsOneWidget);

      await tester.tap(find.text('Continue without an account'));
      await tester.pumpAndSettle();

      expect(store.seen, isTrue);
      expect(find.text('map-screen'), findsOneWidget);
    },
  );

  testWidgets('Sign in marks welcome seen and navigates to /login', (
    tester,
  ) async {
    final store = WelcomeSeenStore.inMemory(seen: false);
    await tester.pumpWidget(buildHarness(store));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Sign in'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(store.seen, isTrue);
    expect(find.text('login-screen'), findsOneWidget);
  });

  testWidgets('Create account marks welcome seen and navigates to /register', (
    tester,
  ) async {
    final store = WelcomeSeenStore.inMemory(seen: false);
    await tester.pumpWidget(buildHarness(store));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Create account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(store.seen, isTrue);
    expect(find.text('register-screen'), findsOneWidget);
  });
}
