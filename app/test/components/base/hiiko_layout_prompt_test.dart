import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_layout.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/services/guest_upload_service.dart';
import 'package:hiiko/util/app_config.dart';

class _SpyGuestTrailRepository implements GuestTrailRepository {
  int findCalls = 0;

  @override
  Future<List<Trail>> findUnsyncedGuestTrails({String? forAccountId}) async {
    findCalls++;
    return const [];
  }

  @override
  Future<List<String>> reassignAllToAccount({
    required String accountId,
    required String authorActorId,
  }) async => const [];

  @override
  Future<bool> reassignSingleToAccount({
    required String localId,
    required String accountId,
    required String authorActorId,
  }) async => false;

  @override
  Future<void> triggerSyncDrain() async {}
}

class _ControllableAuth extends Auth {
  _ControllableAuth(this._initial);

  final UserEntity? _initial;

  @override
  UserEntity? build() => _initial;

  void setUser(UserEntity? user) {
    state = AsyncData(user);
  }
}

class _ToggleOnlineStatus extends OnlineStatus {
  @override
  bool build() => true;

  void toggle() => state = !state;
}

UserEntity _makeUser(String id) => UserEntity(
  id: id,
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-$id',
  username: 'hiker-$id',
  preferredUsername: 'hiker-$id',
  email: '$id@trasee.skillfy.ro',
  iri: '$kDefaultServerUrl/u/$id',
  serverUrl: kDefaultServerUrl,
  created: DateTime(2026, 1, 1),
  updated: DateTime(2026, 1, 1),
  avatar: null,
);

void main() {
  setUp(resetGuestUploadPromptState);

  testWidgets(
    'checks guest trails once per sign-in event via ref.listen, not on rebuilds',
    (tester) async {
      final spyRepo = _SpyGuestTrailRepository();
      final authNotifier = _ControllableAuth(null);
      final onlineNotifier = _ToggleOnlineStatus();

      final router = GoRouter(
        initialLocation: '/map',
        routes: [
          ShellRoute(
            builder: (context, state, child) => HiikoLayout(child: child),
            routes: [
              GoRoute(path: '/map', builder: (_, _) => const SizedBox.shrink()),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => authNotifier),
            onlineStatusProvider.overrideWith(() => onlineNotifier),
            routerProvider.overrideWithValue(router),
            guestUploadServiceProvider.overrideWithValue(
              GuestUploadService(spyRepo),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Signed out: never checks.
      expect(spyRepo.findCalls, 0);

      // Sign-in transition (null -> user-1): checks exactly once.
      authNotifier.setUser(_makeUser('user-1'));
      await tester.pumpAndSettle();
      expect(spyRepo.findCalls, 1);

      // Even if the global session guard is cleared, unrelated rebuilds of
      // HiikoLayout (e.g. connectivity changes) must NOT schedule another
      // check -- only a sign-in event may trigger it.
      resetGuestUploadPromptState();
      onlineNotifier.toggle();
      await tester.pumpAndSettle();
      onlineNotifier.toggle();
      await tester.pumpAndSettle();
      expect(spyRepo.findCalls, 1);

      // Sign out, then sign in again: checks once for the new sign-in event.
      authNotifier.setUser(null);
      await tester.pumpAndSettle();
      expect(spyRepo.findCalls, 1);

      authNotifier.setUser(_makeUser('user-1'));
      await tester.pumpAndSettle();
      expect(spyRepo.findCalls, 2);
    },
  );

  testWidgets(
    'when mounted already signed in, checks once on mount and not on rebuilds',
    (tester) async {
      final spyRepo = _SpyGuestTrailRepository();
      final authNotifier = _ControllableAuth(_makeUser('user-1'));
      final onlineNotifier = _ToggleOnlineStatus();

      final router = GoRouter(
        initialLocation: '/map',
        routes: [
          ShellRoute(
            builder: (context, state, child) => HiikoLayout(child: child),
            routes: [
              GoRoute(path: '/map', builder: (_, _) => const SizedBox.shrink()),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => authNotifier),
            onlineStatusProvider.overrideWith(() => onlineNotifier),
            routerProvider.overrideWithValue(router),
            guestUploadServiceProvider.overrideWithValue(
              GuestUploadService(spyRepo),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(spyRepo.findCalls, 1);

      // Rebuilds do not schedule another prompt check.
      resetGuestUploadPromptState();
      onlineNotifier.toggle();
      await tester.pumpAndSettle();
      expect(spyRepo.findCalls, 1);
    },
  );

  for (final authRoute in ['/login', '/register', '/account/consent']) {
    testWidgets(
      'suppresses guest upload prompt while $authRoute is on top and fires once route returns to /map',
      (tester) async {
        final spyRepo = _SpyGuestTrailRepository();
        final authNotifier = _ControllableAuth(null);
        final onlineNotifier = _ToggleOnlineStatus();

        final router = GoRouter(
          initialLocation: '/map',
          routes: [
            ShellRoute(
              builder: (context, state, child) => HiikoLayout(child: child),
              routes: [
                GoRoute(
                  path: '/map',
                  builder: (_, _) => const SizedBox.shrink(),
                ),
              ],
            ),
            GoRoute(
              path: '/login',
              builder: (_, _) => const Scaffold(body: Text('Login')),
            ),
            GoRoute(
              path: '/register',
              builder: (_, _) => const Scaffold(body: Text('Register')),
            ),
            GoRoute(
              path: '/account/consent',
              builder: (_, _) => const Scaffold(body: Text('Consent')),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(() => authNotifier),
              onlineStatusProvider.overrideWith(() => onlineNotifier),
              routerProvider.overrideWithValue(router),
              guestUploadServiceProvider.overrideWithValue(
                GuestUploadService(spyRepo),
              ),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Push auth route on top of the shell so HiikoLayout remains mounted
        // underneath.
        router.push(authRoute);
        await tester.pumpAndSettle();

        // Sign in while the auth route is on top: prompt must be suppressed.
        authNotifier.setUser(_makeUser('user-1'));
        await tester.pumpAndSettle();
        expect(
          spyRepo.findCalls,
          0,
          reason: 'Prompt must not fire while $authRoute is on top',
        );

        // Pop back to /map: deferred prompt fires exactly once.
        router.pop();
        await tester.pumpAndSettle();
        expect(spyRepo.findCalls, 1);
      },
    );
  }
}
