import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_offline_state.dart';
import 'package:hiiko/components/community/reel_page.dart';
import 'package:hiiko/components/notifications/notification_bell.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/community_post.dart';
import 'package:hiiko/models/community_reel_item.dart';
import 'package:hiiko/provider/auth_methods_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/community/community_feed_providers.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/notifications/notification_providers.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/profile/profile_provider.dart';
import 'package:hiiko/routes/community_screen.dart';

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

class _StubOwnProfile extends OwnProfile {
  _StubOwnProfile(this._actor);
  final Actor? _actor;

  @override
  Future<Actor> build() async {
    final a = _actor;
    if (a == null) throw const NotAuthenticatedException();
    return a;
  }
}

class _StubUnreadCount extends UnreadNotificationCountNotifier {
  @override
  Future<int> build() async => 0;

  static int refreshCalls = 0;

  @override
  Future<void> refresh() async {
    refreshCalls++;
  }
}

class _StubFeedNotifier extends CommunityFeedNotifier {
  _StubFeedNotifier(super.tab, this._state, {this.onRefresh, this.onLoadMore});
  final CommunityFeedState _state;
  final VoidCallback? onRefresh;
  final VoidCallback? onLoadMore;

  @override
  Future<CommunityFeedState> build() async => _state;

  @override
  Future<void> refresh() async {
    onRefresh?.call();
  }

  @override
  Future<void> loadMore() async {
    onLoadMore?.call();
  }
}

class _StubReelsNotifier extends CommunityReelsNotifier {
  _StubReelsNotifier(super.tab, this._state, {this.onRefresh, this.onLoadMore});
  final CommunityReelsState _state;
  final VoidCallback? onRefresh;
  final VoidCallback? onLoadMore;

  @override
  Future<CommunityReelsState> build() async => _state;

  @override
  Future<void> refresh() async {
    onRefresh?.call();
  }

  @override
  Future<void> loadMore() async {
    onLoadMore?.call();
  }
}

CommunityReelsState _reelsFromFeed(CommunityFeedState feed) {
  return CommunityReelsState(
    items: [
      for (final post in feed.items) ...CommunityReelItem.flattenFromPost(post),
    ],
    hasMore: feed.hasMore,
    isLoadingMore: feed.isLoadingMore,
    isGuest: feed.isGuest,
    usedMapFallback: feed.usedMapFallback,
    isOffline: feed.isOffline,
    usedLegacyFallback: true,
  );
}

UserEntity _signedInUser() => UserEntity(
  id: 'u1',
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

Actor _actorWithFollowing(int followingCount) =>
    Actor.mock().copyWith(followingCount: followingCount);

CommunityPost _post(String id, String title) => CommunityPost(
  id: id,
  kind: CommunityPostKind.trail,
  trailId: id,
  authorName: 'Ana',
  title: title,
  created: DateTime.now().subtract(const Duration(hours: 1)),
  completed: true,
);

Widget _screenHost({
  UserEntity? user,
  Actor? ownActor,
  bool isOnline = true,
  bool signupDisabled = false,
  CommunityFeedState? friendsState,
  CommunityFeedState? nearbyState,
  CommunityFeedState? countryState,
  VoidCallback? onNearbyRefresh,
  VoidCallback? onNearbyLoadMore,
  List<String>? pushedRoutes,
}) {
  final pushed = pushedRoutes ?? <String>[];
  final resolvedFriends =
      friendsState ??
      CommunityFeedState(
        items: const [],
        page: 1,
        totalPages: 1,
        isGuest: user == null,
      );
  final resolvedNearby =
      nearbyState ??
      const CommunityFeedState(items: [], page: 1, totalPages: 1);
  final resolvedCountry =
      countryState ??
      const CommunityFeedState(items: [], page: 1, totalPages: 1);

  final router = GoRouter(
    initialLocation: '/community',
    routes: [
      GoRoute(
        path: '/community',
        builder: (context, state) => CommunityScreen(
          photoBuilder: (_, url) => Container(
            key: ValueKey('stub-photo-$url'),
            color: Colors.teal.shade900,
          ),
        ),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) {
          pushed.add(state.uri.toString());
          return const Scaffold(body: Text('Login'));
        },
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) {
          pushed.add(state.uri.toString());
          return const Scaffold(body: Text('Register'));
        },
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) {
          pushed.add(state.uri.toString());
          return const Scaffold(body: Text('Notifications'));
        },
      ),
    ],
  );

  return ProviderScope(
    overrides: [
      authProvider.overrideWith(() => _StubAuth(user)),
      onlineStatusProvider.overrideWith(() => _StubOnline(isOnline)),
      ownProfileProvider.overrideWith(() => _StubOwnProfile(ownActor)),
      unreadNotificationCountProvider.overrideWith(_StubUnreadCount.new),
      unitProvider.overrideWithValue('metric'),
      authMethodsProvider.overrideWith(
        (ref) async => AuthMethods(
          oauthProviders: const [],
          signupDisabled: signupDisabled,
        ),
      ),
      communityFeedProvider(CommunityTab.friends).overrideWith(
        () => _StubFeedNotifier(CommunityTab.friends, resolvedFriends),
      ),
      communityFeedProvider(CommunityTab.nearby).overrideWith(
        () => _StubFeedNotifier(
          CommunityTab.nearby,
          resolvedNearby,
          onRefresh: onNearbyRefresh,
          onLoadMore: onNearbyLoadMore,
        ),
      ),
      communityFeedProvider(CommunityTab.country).overrideWith(
        () => _StubFeedNotifier(CommunityTab.country, resolvedCountry),
      ),
      communityReelsProvider(CommunityTab.friends).overrideWith(
        () => _StubReelsNotifier(
          CommunityTab.friends,
          _reelsFromFeed(resolvedFriends),
        ),
      ),
      communityReelsProvider(CommunityTab.nearby).overrideWith(
        () => _StubReelsNotifier(
          CommunityTab.nearby,
          _reelsFromFeed(resolvedNearby),
          onRefresh: onNearbyRefresh,
          onLoadMore: onNearbyLoadMore,
        ),
      ),
      communityReelsProvider(CommunityTab.country).overrideWith(
        () => _StubReelsNotifier(
          CommunityTab.country,
          _reelsFromFeed(resolvedCountry),
        ),
      ),
      trailPeakHeadlineProvider('').overrideWith((ref) async => null),
      commentCountProvider('t-near').overrideWith((ref) async => 2),
      commentCountProvider('t-friend').overrideWith((ref) async => 1),
      commentCountProvider('t-country').overrideWith((ref) async => 3),
      for (var i = 0; i < 10; i++)
        commentCountProvider('t-$i').overrideWith((ref) async => 0),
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

void main() {
  testWidgets('opening Comunitate refreshes the unread notification count', (
    tester,
  ) async {
    _StubUnreadCount.refreshCalls = 0;
    await tester.pumpWidget(_screenHost(user: _signedInUser()));
    await tester.pumpAndSettle();
    expect(_StubUnreadCount.refreshCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('DD-4.11: guest defaults to nearby tab in vertical Reels with floating tabs and NotificationBell', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screenHost(
        user: null,
        nearbyState: CommunityFeedState(
          items: [_post('t-near', 'Traseu de lângă mine')],
          page: 1,
          totalPages: 1,
          usedMapFallback: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Comunitate'), findsNothing);
    expect(find.text('Recente'), findsOneWidget);
    expect(find.byType(NotificationBell), findsOneWidget);
    expect(find.text('Arătăm ce e în jurul hărții.'), findsOneWidget);
    expect(find.byType(ReelPage), findsOneWidget);
    expect(find.text('Traseu de lângă mine'), findsOneWidget);
  });

  testWidgets('E7: empty nearby tab shows centered card with Nu e nimeni pe aproape încă and Vezi toată țara switches to Recente', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screenHost(
        user: null,
        nearbyState: const CommunityFeedState(
          items: [],
          page: 1,
          totalPages: 1,
        ),
        countryState: CommunityFeedState(
          items: [_post('t-country', 'Creasta Făgărașului')],
          page: 1,
          totalPages: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Comunitate'), findsOneWidget);
    expect(find.byKey(const Key('community-nearby-empty-card')), findsOneWidget);
    expect(find.text('Nu e nimeni pe aproape încă'), findsOneWidget);
    expect(find.text('Vezi toată țara'), findsOneWidget);

    await tester.tap(find.byKey(const Key('community-see-whole-country-btn')));
    await tester.pumpAndSettle();

    expect(find.byType(ReelPage), findsOneWidget);
    expect(find.text('Creasta Făgărașului'), findsOneWidget);
    expect(find.text('Comunitate'), findsNothing);
  });

  testWidgets('DD-4.11: signed-in with followingCount > 0 defaults to Prieteni', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screenHost(
        user: _signedInUser(),
        ownActor: _actorWithFollowing(3),
        friendsState: CommunityFeedState(
          items: [_post('t-friend', 'Tura prietenului')],
          page: 1,
          totalPages: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ReelPage), findsOneWidget);
    expect(find.text('Tura prietenului'), findsOneWidget);
  });

  testWidgets('DD-4.11: signed-in with followingCount == 0 defaults to Lângă mine', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screenHost(
        user: _signedInUser(),
        ownActor: _actorWithFollowing(0),
        nearbyState: CommunityFeedState(
          items: [_post('t-near', 'Tura de lângă mine')],
          page: 1,
          totalPages: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ReelPage), findsOneWidget);
    expect(find.text('Tura de lângă mine'), findsOneWidget);
  });

  testWidgets('guest tapping Prieteni sees guest card with login & register; hides register when signupDisabled', (
    tester,
  ) async {
    final pushed = <String>[];
    await tester.pumpWidget(
      _screenHost(user: null, signupDisabled: false, pushedRoutes: pushed),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('community-tab-friends')));
    await tester.pumpAndSettle();

    expect(
      find.text('Intră în cont ca să vezi turele prietenilor.'),
      findsOneWidget,
    );
    expect(find.text('Intră în cont'), findsOneWidget);
    expect(find.text('Creează cont'), findsOneWidget);

    await tester.tap(find.text('Intră în cont'));
    await tester.pumpAndSettle();
    expect(pushed, ['/login?gate=1']);
  });

  testWidgets('guest Prieteni card hides register button when signupDisabled is true', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screenHost(user: null, signupDisabled: true),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('community-tab-friends')));
    await tester.pumpAndSettle();

    expect(find.text('Intră în cont'), findsOneWidget);
    expect(find.text('Creează cont'), findsNothing);
  });

  testWidgets('following nobody: Prieteni shows follow hint and action switches to Lângă mine', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screenHost(
        user: _signedInUser(),
        ownActor: _actorWithFollowing(0),
        friendsState: const CommunityFeedState(
          items: [],
          page: 1,
          totalPages: 1,
        ),
        nearbyState: CommunityFeedState(
          items: [_post('t-near', 'Retezat')],
          page: 1,
          totalPages: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('community-tab-friends')));
    await tester.pumpAndSettle();

    expect(find.text('Încă nu urmărești pe nimeni.'), findsOneWidget);
    await tester.tap(find.text('Vezi turele de lângă tine'));
    await tester.pumpAndSettle();

    expect(find.text('Retezat'), findsOneWidget);
  });

  testWidgets('following people with no posts does not claim you follow nobody', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screenHost(
        user: _signedInUser(),
        ownActor: _actorWithFollowing(2),
        friendsState: const CommunityFeedState(
          items: [],
          page: 1,
          totalPages: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Încă nu urmărești pe nimeni.'), findsNothing);
    expect(find.text('Încă nu sunt fotografii din ture aici.'), findsOneWidget);

    // Toggle to classic list view preserves list empty message as well.
    await tester.tap(find.byKey(const Key('community-view-mode-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Nimic aici deocamdată.'), findsOneWidget);
  });

  testWidgets('offline renders HiikoOfflineState', (tester) async {
    await tester.pumpWidget(_screenHost(user: null, isOnline: false));
    await tester.pumpAndSettle();

    expect(find.byType(HiikoOfflineState), findsOneWidget);
  });

  testWidgets('switching to Recente shows country feed', (tester) async {
    await tester.pumpWidget(
      _screenHost(
        user: null,
        countryState: CommunityFeedState(
          items: [_post('t-country', 'Făgăraș integral')],
          page: 1,
          totalPages: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('community-tab-country')));
    await tester.pumpAndSettle();

    expect(find.text('Făgăraș integral'), findsOneWidget);
  });

  testWidgets('swiping near end of vertical Reels triggers loadMore when hasMore is true', (
    tester,
  ) async {
    var loadMoreCalls = 0;
    final items = List.generate(
      4,
      (i) => _post('t-$i', 'Traseu $i'),
    );
    await tester.pumpWidget(
      _screenHost(
        user: null,
        nearbyState: CommunityFeedState(
          items: items,
          page: 1,
          totalPages: 2,
        ),
        onNearbyLoadMore: () => loadMoreCalls++,
      ),
    );
    await tester.pumpAndSettle();

    // Swiping from index 0 -> 1 (1 >= 4 - 3) triggers loadMore.
    await tester.fling(find.byType(PageView), const Offset(0, -600), 1500);
    await tester.pumpAndSettle();

    expect(loadMoreCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('view-mode toggle switches between Reels and classic ListView cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screenHost(
        user: null,
        nearbyState: CommunityFeedState(
          items: [_post('t-near', 'Traseu listă')],
          page: 1,
          totalPages: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ReelPage), findsOneWidget);

    await tester.tap(find.byKey(const Key('community-view-mode-toggle')));
    await tester.pumpAndSettle();

    expect(find.byType(ReelPage), findsNothing);
    expect(find.text('Ana a făcut tura Traseu listă'), findsOneWidget);

    await tester.tap(find.byKey(const Key('community-view-mode-toggle')));
    await tester.pumpAndSettle();

    expect(find.byType(ReelPage), findsOneWidget);
  });
}
