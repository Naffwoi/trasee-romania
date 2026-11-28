import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/auth_methods_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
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
  created: DateTime(2026),
  updated: DateTime(2026),
);

class _ToggleableAuth extends Auth {
  _ToggleableAuth(this._initial);

  final UserEntity? _initial;

  @override
  Future<UserEntity?> build() async => _initial;

  void signInFake() {
    state = AsyncData(_fakeUser());
  }
}

void main() {
  Widget harness({
    required _ToggleableAuth auth,
    required AccountReason reason,
    required void Function(bool result) onResult,
    bool signInOnLoginScreen = false,
    bool signupDisabled = false,
    void Function(Uri uri)? onPushedAuthRoute,
  }) {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) => ElevatedButton(
                onPressed: () async {
                  final ok = await requireAccount(context, ref, reason);
                  onResult(ok);
                },
                child: const Text('trigger'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: AccountRoutes.login,
          builder: (context, state) {
            onPushedAuthRoute?.call(state.uri);
            return Scaffold(
              body: Column(
                children: [
                  const Text('login-screen'),
                  ElevatedButton(
                    onPressed: () {
                      if (signInOnLoginScreen) {
                        auth.signInFake();
                      }
                      context.pop(signInOnLoginScreen);
                    },
                    child: const Text('finish-login'),
                  ),
                ],
              ),
            );
          },
        ),
        GoRoute(
          path: AccountRoutes.register,
          builder: (context, state) {
            onPushedAuthRoute?.call(state.uri);
            return Scaffold(
              body: Column(
                children: [
                  const Text('register-screen'),
                  ElevatedButton(
                    onPressed: () => context.pop(),
                    child: const Text('back-register'),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );

    return ProviderScope(
      overrides: [
        // ignore: scoped_providers_should_specify_dependencies
        authProvider.overrideWith(() => auth),
        // ignore: scoped_providers_should_specify_dependencies
        authMethodsProvider.overrideWith(
          (ref) async => AuthMethods(
            signupDisabled: signupDisabled,
            oauthProviders: const [],
          ),
        ),
      ],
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

  testWidgets('returns true immediately when already signed in', (
    tester,
  ) async {
    bool? result;
    final auth = _ToggleableAuth(_fakeUser());

    await tester.pumpWidget(
      harness(
        auth: auth,
        reason: AccountReason.like,
        onResult: (r) => result = r,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();

    expect(result, isTrue);
    expect(find.text('You need an account'), findsNothing);
  });

  testWidgets('shows modal sheet with reason text and Not now returns false', (
    tester,
  ) async {
    bool? result;
    final auth = _ToggleableAuth(null);

    await tester.pumpWidget(
      harness(
        auth: auth,
        reason: AccountReason.follow,
        onResult: (r) => result = r,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();

    expect(find.text('You need an account'), findsOneWidget);
    expect(
      find.text('Create an account to follow other hikers.'),
      findsOneWidget,
    );
    expect(find.text('Create account'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
  });

  testWidgets(
    'tapping Sign in pushes /login and returns false if user backs out without signing in',
    (tester) async {
      bool? result;
      final auth = _ToggleableAuth(null);

      await tester.pumpWidget(
        harness(
          auth: auth,
          reason: AccountReason.publish,
          onResult: (r) => result = r,
          signInOnLoginScreen: false,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();

      expect(
        find.text('Create an account to publish your hike.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();

      expect(find.text('login-screen'), findsOneWidget);

      await tester.tap(find.text('finish-login'));
      await tester.pumpAndSettle();

      expect(result, isFalse);
    },
  );

  testWidgets(
    'tapping Sign in returns true only when user actually becomes signed in',
    (tester) async {
      bool? result;
      final auth = _ToggleableAuth(null);

      await tester.pumpWidget(
        harness(
          auth: auth,
          reason: AccountReason.createGroup,
          onResult: (r) => result = r,
          signInOnLoginScreen: true,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();

      expect(find.text('Create an account to start a group.'), findsOneWidget);

      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();

      expect(find.text('login-screen'), findsOneWidget);

      await tester.tap(find.text('finish-login'));
      await tester.pumpAndSettle();

      expect(result, isTrue);
    },
  );

  testWidgets('pushes /login?gate=1 and /register?gate=1 with gate=1 query', (
    tester,
  ) async {
    final pushed = <Uri>[];
    final auth = _ToggleableAuth(null);

    await tester.pumpWidget(
      harness(
        auth: auth,
        reason: AccountReason.like,
        onResult: (_) {},
        onPushedAuthRoute: pushed.add,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(pushed.last.path, AccountRoutes.register);
    expect(pushed.last.queryParameters['gate'], '1');

    await tester.tap(find.text('back-register'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(pushed.last.path, AccountRoutes.login);
    expect(pushed.last.queryParameters['gate'], '1');
  });

  testWidgets(
    'M3: hides Create account button when authMethodsProvider reports signupDisabled',
    (tester) async {
      bool? result;
      final auth = _ToggleableAuth(null);

      await tester.pumpWidget(
        harness(
          auth: auth,
          reason: AccountReason.like,
          signupDisabled: true,
          onResult: (r) => result = r,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();

      expect(find.text('Create account'), findsNothing);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    },
  );

  testWidgets(
    'AccountReason.community displays the friends and Bravo prompt',
    (tester) async {
      final auth = _ToggleableAuth(null);
      await tester.pumpWidget(
        harness(
          auth: auth,
          reason: AccountReason.community,
          onResult: (_) {},
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Create an account to see what your friends are up to and who cheered you on.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
    },
  );
}
