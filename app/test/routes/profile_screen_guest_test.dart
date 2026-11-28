import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/follow.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_methods_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/profile/follow_provider.dart';
import 'package:hiiko/provider/profile/profile_counts_provider.dart';
import 'package:hiiko/provider/profile/profile_feed_provider.dart';
import 'package:hiiko/provider/profile/profile_lists_provider.dart';
import 'package:hiiko/provider/profile/profile_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/routes/profile_screen.dart';
import 'package:hiiko/util/account_gate.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/app_config.dart';

UserEntity _makeSignedInUser() => UserEntity(
  id: 'u1',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-self',
  username: 'alice',
  preferredUsername: 'alice',
  email: 'alice@example.com',
  iri: '$kDefaultServerUrl/u/alice',
  serverUrl: kDefaultServerUrl,
  created: DateTime.utc(2026, 11, 19),
  updated: DateTime.utc(2026, 11, 19),
);

Actor _makeActor(String id, String username) => Actor(
  id: id,
  collectionId: 'actors',
  collectionName: 'activitypub_actors',
  username: username,
  preferredUsername: username,
  iri: '$kDefaultServerUrl/u/$username',
  inbox: '$kDefaultServerUrl/u/$username/inbox',
  publicKey: 'pk',
  lastFetched: '2026-11-19T00:00:00.000Z',
  user: 'u1',
  created: DateTime.utc(2026, 11, 19),
  updated: DateTime.utc(2026, 11, 19),
  followerCount: 0,
  followingCount: 0,
);

class _SignedOutAuth extends Auth {
  _SignedOutAuth([this._initial]);

  final UserEntity? _initial;

  @override
  Future<UserEntity?> build() async => _initial;

  void signInFake() {
    state = AsyncData(_makeSignedInUser());
  }
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubFollow extends FollowNotifier {
  int toggleCalls = 0;

  @override
  FollowState build(String profileActorId) =>
      const FollowState(isFollowing: false);

  @override
  Future<void> toggle() async {
    toggleCalls++;
  }
}

class _StubOwnProfile extends OwnProfile {
  _StubOwnProfile(this._actor);
  final Actor _actor;

  @override
  Actor build() => _actor;
}

class _StubRemoteProfile extends ProfileNotifier {
  _StubRemoteProfile(this._actor);
  final Actor _actor;

  @override
  Actor build(String handle) => _actor;
}

class _StubFeed extends ProfileFeedNotifier {
  @override
  ProfileFeedState build(String handle) => const ProfileFeedState(
    items: [],
    page: 1,
    perPage: 10,
    totalPages: 1,
    totalItems: 0,
  );
}

class _StubLists extends ProfileListsNotifier {
  @override
  ProfileListsState build(String handle) =>
      const ProfileListsState(lists: [], page: 1, perPage: 10, totalPages: 1);
}

void main() {
  Widget buildHarness({
    _SignedOutAuth? auth,
    void Function(Uri uri)? onPushedAuthRoute,
    bool signInOnLogin = false,
    bool signupDisabled = false,
  }) {
    final effectiveAuth = auth ?? _SignedOutAuth();
    final testRouterProvider = Provider.autoDispose<GoRouter>((ref) {
      final refreshListenable = ref.watch(routerListenableProvider);
      return GoRouter(
        initialLocation: '/profile',
        refreshListenable: refreshListenable,
        redirect: (context, state) =>
            resolveRouterRedirect(ref, state.uri.toString()),
        routes: [
          GoRoute(
            path: '/map',
            builder: (_, _) => const Scaffold(body: Text('map-screen')),
          ),
          GoRoute(
            path: '/profile',
            builder: (_, _) => const ProfileScreen(handle: null),
          ),
          GoRoute(
            path: AccountRoutes.register,
            builder: (context, state) {
              onPushedAuthRoute?.call(state.uri);
              return const Scaffold(body: Text('register-screen'));
            },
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
                        if (signInOnLogin) {
                          effectiveAuth.signInFake();
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (context.mounted) {
                              Navigator.of(context).pop(true);
                            }
                          });
                        } else {
                          Navigator.of(context).pop(true);
                        }
                      },
                      child: const Text('complete-login'),
                    ),
                  ],
                ),
              );
            },
          ),
          GoRoute(
            path: '/settings',
            builder: (_, _) => const Scaffold(body: Text('settings-screen')),
          ),
        ],
      );
    });

    return ProviderScope(
      overrides: [
        authProvider.overrideWith(() => effectiveAuth),
        authMethodsProvider.overrideWith(
          (ref) async => AuthMethods(
            oauthProviders: const [],
            signupDisabled: signupDisabled,
          ),
        ),
        onlineStatusProvider.overrideWith(_StubOnline.new),
        ownProfileProvider.overrideWith(
          () => _StubOwnProfile(_makeActor('actor-self', 'alice')),
        ),
        profileCountsProvider('actor-self').overrideWith(
          (ref) async => const ProfileCounts(trailCount: 0, listCount: 0),
        ),
        profileFeedProvider('@alice').overrideWith(_StubFeed.new),
        profileListsProvider('@alice').overrideWith(_StubLists.new),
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
            supportedLocales: const [Locale('en')],
            routerConfig: router,
          );
        },
      ),
    );
  }

  testWidgets(
    'L5: signed-out Profile tab Create account pushes /register?gate=1',
    (tester) async {
      final pushed = <Uri>[];
      await tester.pumpWidget(buildHarness(onPushedAuthRoute: pushed.add));
      await tester.pumpAndSettle();

      expect(find.text('You need an account'), findsOneWidget);
      expect(
        find.text('Create an account to see your hikes and stats.'),
        findsOneWidget,
      );
      expect(find.text('Create account'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);

      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
      expect(find.text('register-screen'), findsOneWidget);
      expect(pushed.last.path, AccountRoutes.register);
      expect(pushed.last.queryParameters['gate'], '1');
    },
  );

  testWidgets(
    'L5: signed-out Profile tab Sign in pushes /login?gate=1 and stays on Profile after sign-in',
    (tester) async {
      final pushed = <Uri>[];
      await tester.pumpWidget(
        buildHarness(onPushedAuthRoute: pushed.add, signInOnLogin: true),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('login-screen'), findsOneWidget);
      expect(pushed.last.path, AccountRoutes.login);
      expect(pushed.last.queryParameters['gate'], '1');

      await tester.tap(find.text('complete-login'));
      await tester.pumpAndSettle();
      expect(find.text('login-screen'), findsNothing);
      expect(find.text('map-screen'), findsNothing);
      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(find.text('@alice'), findsWidgets);
    },
  );

  testWidgets(
    'L5: signed-in user with pending consents tapping Follow on remote profile goes through account gate',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = _SignedOutAuth(_makeSignedInUser());
      final follow = _StubFollow();
      final reasons = <AccountReason>[];
      late ProviderContainer container;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => auth),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            profileProvider('@bob').overrideWith(
              () => _StubRemoteProfile(_makeActor('actor-bob', 'bob')),
            ),
            followProvider('actor-bob').overrideWith(() => follow),
            profileCountsProvider('actor-bob').overrideWith(
              (ref) async => const ProfileCounts(trailCount: 0, listCount: 0),
            ),
            profileFeedProvider('@bob').overrideWith(_StubFeed.new),
            profileListsProvider('@bob').overrideWith(_StubLists.new),
            accountGateProvider.overrideWithValue((context, ref, reason) async {
              reasons.add(reason);
              container.read(pendingConsentsProvider.notifier).clear();
              return true;
            }),
          ],
          child: Builder(
            builder: (context) {
              container = ProviderScope.containerOf(context);
              return MediaQuery(
                data: const MediaQueryData(
                  size: Size(1080, 2400),
                  textScaler: TextScaler.linear(0.5),
                ),
                child: const MaterialApp(
                  localizationsDelegates: [
                    AppLocalizations.delegate,
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  supportedLocales: [Locale('en')],
                  home: ProfileScreen(handle: '@bob'),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      container.read(pendingConsentsProvider.notifier).setPending(['terms']);
      await tester.pump();

      await tester.tap(find.text('Follow'));
      await tester.pumpAndSettle();

      expect(reasons, [AccountReason.follow]);
      expect(follow.toggleCalls, 1);
    },
  );

  testWidgets(
    'guest Profile hides Create account button when signup is disabled on server',
    (tester) async {
      final pushed = <Uri>[];
      await tester.pumpWidget(
        buildHarness(onPushedAuthRoute: pushed.add, signupDisabled: true),
      );
      await tester.pumpAndSettle();

      expect(find.text('You need an account'), findsOneWidget);
      expect(find.text('Create account'), findsNothing);
      expect(find.text('Sign in'), findsOneWidget);

      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('login-screen'), findsOneWidget);
      expect(pushed.last.path, AccountRoutes.login);
      expect(pushed.last.queryParameters['gate'], '1');
    },
  );
}
