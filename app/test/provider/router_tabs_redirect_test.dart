import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/welcome/welcome_seen_provider.dart';
import 'package:hiiko/components/base/hiiko_layout.dart';
import 'package:hiiko/routes/community_screen.dart';
import 'package:hiiko/routes/list_detail_screen.dart';
import 'package:hiiko/routes/saved_screen.dart';
import 'package:hiiko/routes/trail_source_select_screen.dart';
import 'package:hiiko/util/app_config.dart';

class _FakeAuth extends Auth {
  _FakeAuth(this._initial);

  final UserEntity? _initial;

  @override
  Future<UserEntity?> build() async => _initial;
}

class _OfflineStatus extends OnlineStatus {
  @override
  bool build() => false;

  @override
  Future<bool> refresh() async => false;
}

class _EmptyLibrary extends TrailLibraryNotifier {
  @override
  List<Trail> build() => const [];
}

class _StubFilter extends TrailFilterNotifier {
  @override
  Future<TrailFilter> build(String filterId) async => buildDefaultTrailFilter(
    const TrailFilterValues(
      maxDistance: 20000,
      maxElevationGain: 4000,
      maxElevationLoss: 4000,
    ),
  );
}

UserEntity _signedInUser() => UserEntity(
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

GoRoute? _findRoute(List<RouteBase> routes, String path) {
  for (final route in routes) {
    if (route is GoRoute) {
      if (route.path == path) return route;
      final nested = _findRoute(route.routes, path);
      if (nested != null) return nested;
    } else if (route is ShellRoute) {
      final nested = _findRoute(route.routes, path);
      if (nested != null) return nested;
    }
  }
  return null;
}

void main() {
  test(
    'resolveRouterRedirect sends /library -> /saved?tab=mine, exact /list -> /saved?tab=collections, and leaves /list/abc and /trail/create untouched',
    () async {
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _FakeAuth(null)),
          welcomeSeenStoreProvider.overrideWithValue(
            WelcomeSeenStore.inMemory(seen: true),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authProvider.future);
      final ref = container.read(Provider<Ref>((ref) => ref));

      expect(resolveRouterRedirect(ref, '/library'), '/saved?tab=mine');
      expect(resolveRouterRedirect(ref, '/list'), '/saved?tab=collections');
      expect(resolveRouterRedirect(ref, '/list/abc'), isNull);
      expect(resolveRouterRedirect(ref, '/trail/create'), isNull);
      expect(resolveRouterRedirect(ref, '/community'), isNull);
      expect(resolveRouterRedirect(ref, '/saved'), isNull);
      expect(resolveRouterRedirect(ref, '/saved?tab=mine'), isNull);
    },
  );

  test(
    '/community and /saved are NOT consent-gated when pending consents exist',
    () async {
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _FakeAuth(_signedInUser())),
          welcomeSeenStoreProvider.overrideWithValue(
            WelcomeSeenStore.inMemory(seen: true),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authProvider.future);
      container.read(pendingConsentsProvider.notifier).setPending(['privacy']);
      final ref = container.read(Provider<Ref>((ref) => ref));

      expect(resolveRouterRedirect(ref, '/community'), isNull);
      expect(resolveRouterRedirect(ref, '/saved'), isNull);
      expect(resolveRouterRedirect(ref, '/saved?tab=mine'), isNull);
      expect(resolveRouterRedirect(ref, '/library'), '/saved?tab=mine');
      expect(resolveRouterRedirect(ref, '/list'), '/saved?tab=collections');
    },
  );

  test(
    'production router defines /community, /saved, /list/:id -> ListDetailScreen, /trail/create -> TrailSourceSelectScreen, /settings/climbs, and hides /trips',
    () async {
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _FakeAuth(null)),
          welcomeSeenStoreProvider.overrideWithValue(
            WelcomeSeenStore.inMemory(seen: true),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authProvider.future);
      final router = container.read(routerProvider);
      final routes = router.configuration.routes;
      final ref = container.read(Provider<Ref>((ref) => ref));

      expect(_findRoute(routes, '/community'), isNotNull);
      expect(_findRoute(routes, '/saved'), isNotNull);
      expect(_findRoute(routes, '/list/:id'), isNotNull);
      expect(_findRoute(routes, '/trail/create'), isNotNull);
      expect(_findRoute(routes, 'climbs'), isNotNull);
      expect(_findRoute(routes, '/trips'), isNull);
      expect(resolveRouterRedirect(ref, '/trips'), '/map');

      // ShellRoute wraps ONLY the 3 root tabs: /map, /community, /profile.
      final shell = routes.whereType<ShellRoute>().single;
      final shellPaths = shell.routes
          .whereType<GoRoute>()
          .map((r) => r.path)
          .toList();
      expect(shellPaths, equals(['/map', '/community', '/profile']));
    },
  );

  testWidgets(
    'router redirects /library -> /saved?tab=mine, /list -> /saved?tab=collections, and builds /trail/create and /list/abc',
    (tester) async {
      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _FakeAuth(null)),
            onlineStatusProvider.overrideWith(_OfflineStatus.new),
            trailLibraryProvider.overrideWith(_EmptyLibrary.new),
            downloadedTrailIdsProvider.overrideWithValue(const {}),
            guestLocalTrailsProvider.overrideWithValue(const []),
            signedInGuestTrailsProvider.overrideWithValue(const []),
            foreignGuestLocalIdsProvider.overrideWithValue(const {}),
            trailFilterProvider('library').overrideWith(_StubFilter.new),
            welcomeSeenStoreProvider.overrideWithValue(
              WelcomeSeenStore.inMemory(seen: true),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              final router = ref.watch(routerProvider);
              return MaterialApp.router(
                routerConfig: router,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('ro'),
              );
            },
          ),
        ),
      );
      await tester.pump();

      final router = container.read(routerProvider);

      router.go('/library');
      await tester.pumpAndSettle();
      expect(router.state.uri.toString(), '/saved?tab=mine');
      final savedMine = tester.widget<SavedScreen>(find.byType(SavedScreen));
      expect(savedMine.initialTab, 'mine');
      expect(find.byType(HiikoLayout), findsNothing);
      expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);

      router.go('/list');
      await tester.pumpAndSettle();
      expect(router.state.uri.toString(), '/saved?tab=collections');
      final savedCollections = tester.widget<SavedScreen>(
        find.byType(SavedScreen),
      );
      expect(savedCollections.initialTab, 'collections');
      expect(find.byType(HiikoLayout), findsNothing);

      router.go('/community');
      await tester.pumpAndSettle();
      expect(find.byType(CommunityScreen), findsOneWidget);
      expect(find.byType(HiikoLayout), findsOneWidget);

      // Pushing /saved from a shell tab hides the capsule and pops back via back arrow.
      router.push('/saved');
      await tester.pumpAndSettle();
      expect(find.byType(SavedScreen), findsOneWidget);
      final backButton = find.byIcon(Icons.arrow_back_rounded);
      expect(backButton, findsOneWidget);
      final backIconBtn = tester.widget<IconButton>(
        find.ancestor(of: backButton, matching: find.byType(IconButton)),
      );
      expect(backIconBtn.tooltip, isNotEmpty);
      await tester.tap(backButton);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/community');
      expect(find.byType(CommunityScreen), findsOneWidget);

      router.go('/trail/create');
      await tester.pumpAndSettle();
      expect(find.byType(TrailSourceSelectScreen), findsOneWidget);

      // Verify /list/abc matches ListDetailScreen without redirecting.
      final listDetailRoute = _findRoute(
        router.configuration.routes,
        '/list/:id',
      );
      expect(listDetailRoute, isNotNull);
      final matchList = router.configuration.findMatch(Uri.parse('/list/abc'));
      expect(matchList.uri.path, '/list/abc');
      final matched = matchList.last.route;
      expect(matched.path, '/list/:id');
      final built = matched.builder!(
        tester.element(find.byType(TrailSourceSelectScreen)),
        GoRouterState(
          router.configuration,
          uri: Uri.parse('/list/abc'),
          matchedLocation: '/list/abc',
          fullPath: '/list/:id',
          pathParameters: const {'id': 'abc'},
          pageKey: const ValueKey('list-abc'),
        ),
      );
      expect(built, isA<ListDetailScreen>());
      expect((built as ListDetailScreen).id, 'abc');
    },
  );
}
