import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/trail/nearby_trail_row.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/list.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/saved/favorite_trails_provider.dart';
import 'package:hiiko/provider/saved/my_collections_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:dio/dio.dart';
import 'package:hiiko/routes/saved_screen.dart';
import 'package:hiiko/services/list_api.dart';
import 'package:hiiko/util/account_gate.dart';

class _StubLibrary extends TrailLibraryNotifier {
  _StubLibrary(this._trails);
  final List<Trail> _trails;

  @override
  List<Trail> build() => _trails;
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

class _StubAuth extends Auth {
  _StubAuth(this._user);
  final UserEntity? _user;

  @override
  UserEntity? build() => _user;
}

class _StubOnline extends OnlineStatus {
  _StubOnline(this._online);
  final bool _online;

  @override
  bool build() => _online;
}

UserEntity _signedInUser() => UserEntity(
  id: 'user-1',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-me',
  username: 'ion',
  preferredUsername: 'ion',
  email: 'ion@example.ro',
  iri: 'https://trasee.skillfy.ro/u/ion',
  serverUrl: 'https://trasee.skillfy.ro',
  created: DateTime(2026),
  updated: DateTime(2026),
);

Widget _wrapRouter({
  required GoRouter router,
  required UserEntity? user,
  List<Trail> library = const [],
  List<Trail> signedInGuestTrails = const [],
  List<TrailSearchResult> favorites = const [],
  List<ListSearchResult> collections = const [],
  bool isOnline = true,
  AccountGateFn? accountGate,
  ListApi? listApi,
}) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(() => _StubAuth(user)),
      onlineStatusProvider.overrideWith(() => _StubOnline(isOnline)),
      settingsProvider.overrideWithValue(const Settings(id: '1')),
      unitProvider.overrideWithValue('metric'),
      trailLibraryProvider.overrideWith(() => _StubLibrary(library)),
      downloadedTrailIdsProvider.overrideWithValue(
        library.map((t) => t.id).where((id) => id.isNotEmpty).toSet(),
      ),
      signedInGuestTrailsProvider.overrideWithValue(signedInGuestTrails),
      foreignGuestLocalIdsProvider.overrideWithValue(const {}),
      trailFilterProvider('library').overrideWith(_StubFilter.new),
      favoriteTrailsProvider.overrideWith((ref) async => favorites),
      myCollectionsProvider.overrideWith((ref) async => collections),
      if (listApi != null) listApiProvider.overrideWithValue(listApi),
      routerProvider.overrideWithValue(router),
      if (accountGate != null) accountGateProvider.overrideWithValue(accountGate),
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
      locale: const Locale('ro'),
    ),
  );
}

class _FailingCreateListApi extends ListApi {
  _FailingCreateListApi() : super(Dio());

  @override
  Future<HiikoList> create({
    required String name,
    required String author,
    bool public = false,
    List<String> trails = const [],
    String? description,
  }) async => throw DioException(requestOptions: RequestOptions(path: '/x'));
}

void main() {
  testWidgets('failed collection creation shows an error toast', (tester) async {
    final router = GoRouter(
      initialLocation: '/saved?tab=collections',
      routes: [
        GoRoute(
          path: '/saved',
          builder: (_, state) =>
              Scaffold(
            body: SavedScreen(initialTab: state.uri.queryParameters['tab']),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      _wrapRouter(
        router: router,
        user: _signedInUser(),
        listApi: _FailingCreateListApi(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Colecție nouă'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('create-collection-name-field')),
      'Weekend',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('create-collection-submit-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Ceva nu a mers bine'), findsOneWidget);
  });

  testWidgets(
    '(b) segment split: 2 by me, 1 other, 1 local unsynced -> Descărcate 1, Ale mele 3; Ture fără cont only in Ale mele',
    (tester) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final mine1 = Trail.empty().copyWith(
        id: 't-mine-1',
        author: 'actor-me',
        name: 'Tura Mea 1',
        syncState: TrailSyncState.synced,
      );
      final mine2 = Trail.empty().copyWith(
        id: 't-mine-2',
        author: 'actor-me',
        name: 'Tura Mea 2',
        syncState: TrailSyncState.synced,
      );
      final other = Trail.empty().copyWith(
        id: 't-other-1',
        author: 'actor-other',
        name: 'Traseu Descărcat Alt Autor',
        syncState: TrailSyncState.synced,
      );
      final localUnsynced = Trail.empty().copyWith(
        id: '',
        localId: 'local-100-0',
        author: 'actor-me',
        name: 'Înregistrare Locală',
        syncState: TrailSyncState.pending,
      );
      final guestRow = Trail.empty().copyWith(
        id: '',
        localId: 'local-guest-0',
        name: 'Tură Guest Neîncărcată',
        syncState: TrailSyncState.draft,
      );

      final router = GoRouter(
        initialLocation: '/saved',
        routes: [
          GoRoute(
            path: '/saved',
            builder: (_, state) =>
                SavedScreen(initialTab: state.uri.queryParameters['tab']),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        _wrapRouter(
          router: router,
          user: _signedInUser(),
          library: [mine1, mine2, other, localUnsynced],
          signedInGuestTrails: [guestRow],
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Descărcate -> 1 row.
      await tester.tap(find.text('Descărcate'));
      await tester.pumpAndSettle();
      expect(find.text('Traseu Descărcat Alt Autor'), findsOneWidget);
      expect(find.text('Tura Mea 1'), findsNothing);
      // "Ture fără cont" must NOT appear in Descărcate.
      expect(find.text('Ture fără cont'), findsNothing);

      // Switch to Ale mele -> 3 library rows + guest section!
      await tester.tap(find.text('Ale mele'));
      await tester.pumpAndSettle();

      expect(find.text('Tura Mea 1'), findsOneWidget);
      expect(find.text('Tura Mea 2'), findsOneWidget);
      expect(find.text('Înregistrare Locală'), findsOneWidget);
      expect(find.text('Traseu Descărcat Alt Autor'), findsNothing);
      expect(find.text('Ture fără cont'), findsOneWidget);
      expect(find.text('Tură Guest Neîncărcată'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('library-upload-guest-trails-btn')),
        findsOneWidget,
      );
    },
  );

  testWidgets('(b) guest -> defaults to Ale mele with guest rows; Descărcate empty', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final guest1 = Trail.empty().copyWith(
      id: '',
      localId: 'local-1-0',
      name: 'Tură Guest 1',
      syncState: TrailSyncState.draft,
    );
    final guest2 = Trail.empty().copyWith(
      id: '',
      localId: 'local-2-0',
      name: 'Tură Guest 2',
      syncState: TrailSyncState.pending,
    );

    final router = GoRouter(
      initialLocation: '/saved',
      routes: [
        GoRoute(
          path: '/saved',
          builder: (_, state) =>
              SavedScreen(initialTab: state.uri.queryParameters['tab']),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      _wrapRouter(router: router, user: null, library: [guest1, guest2]),
    );
    await tester.pumpAndSettle();

    // Switch to Ale mele -> guest rows.
    await tester.tap(find.text('Ale mele'));
    await tester.pumpAndSettle();
    expect(find.text('Tură Guest 1'), findsOneWidget);
    expect(find.text('Tură Guest 2'), findsOneWidget);

    // Switch to Descărcate -> shows empty state saved_empty_downloaded.
    await tester.tap(find.text('Descărcate'));
    await tester.pumpAndSettle();

    expect(
      find.text('Traseele descărcate apar aici și merg fără semnal.'),
      findsOneWidget,
    );
    expect(find.text('Tură Guest 1'), findsNothing);
  });

  testWidgets(
    '(c) guest on Favorite and Colecții sees sign-in card and tapping calls accountGateProvider with AccountReason.collections',
    (tester) async {
      final reasons = <AccountReason>[];
      final router = GoRouter(
        initialLocation: '/saved?tab=favorites',
        routes: [
          GoRoute(
            path: '/saved',
            builder: (_, state) =>
                SavedScreen(initialTab: state.uri.queryParameters['tab']),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        _wrapRouter(
          router: router,
          user: null,
          accountGate: (context, ref, reason) async {
            reasons.add(reason);
            return false;
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Intră în cont ca să-ți păstrezi favoritele și colecțiile pe orice telefon.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Intră în cont'));
      await tester.pumpAndSettle();
      expect(reasons, [AccountReason.collections]);

      // Switch to Colecții -> also shows sign-in card and calls AccountReason.collections.
      await tester.tap(find.text('Colecții'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Intră în cont ca să-ți păstrezi favoritele și colecțiile pe orice telefon.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Intră în cont'));
      await tester.pumpAndSettle();
      expect(reasons, [AccountReason.collections, AccountReason.collections]);
    },
  );

  testWidgets('(d) /saved?tab=collections opens on Colecții', (tester) async {
    final collection = ListSearchResult.mock().copyWith(
      id: 'col-1',
      name: 'Weekend în Bucegi',
    );
    final router = GoRouter(
      initialLocation: '/saved?tab=collections',
      routes: [
        GoRoute(
          path: '/saved',
          builder: (_, state) =>
              SavedScreen(initialTab: state.uri.queryParameters['tab']),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      _wrapRouter(
        router: router,
        user: _signedInUser(),
        collections: [collection],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Colecție nouă'), findsOneWidget);
    expect(find.text('Weekend în Bucegi'), findsOneWidget);

    // Switching tab mirrors to URL /saved?tab=favorites.
    await tester.tap(find.text('Favorite'));
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.toString(),
      '/saved?tab=favorites',
    );
  });

  testWidgets('Favorite tab renders NearbyTrailRow with showDistance: false', (
    tester,
  ) async {
    final fav = TrailSearchResult.mock().copyWith(
      id: 'fav-1',
      name: 'Cabana Mălăiești',
    );
    final router = GoRouter(
      initialLocation: '/saved?tab=favorites',
      routes: [
        GoRoute(
          path: '/saved',
          builder: (_, state) =>
              SavedScreen(initialTab: state.uri.queryParameters['tab']),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      _wrapRouter(router: router, user: _signedInUser(), favorites: [fav]),
    );
    await tester.pumpAndSettle();

    final rowFinder = find.byType(NearbyTrailRow);
    expect(rowFinder, findsOneWidget);
    final row = tester.widget<NearbyTrailRow>(rowFinder);
    expect(row.trail.id, 'fav-1');
    expect(row.showDistance, isFalse);
  });
}
