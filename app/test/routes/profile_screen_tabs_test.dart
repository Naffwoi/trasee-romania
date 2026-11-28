import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/feed_item.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/profile/profile_counts_provider.dart';
import 'package:hiiko/provider/profile/profile_feed_provider.dart';
import 'package:hiiko/provider/profile/profile_lists_provider.dart';
import 'package:hiiko/provider/profile/profile_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/routes/profile_screen.dart';
import 'package:hiiko/theme/theme.dart';

class _StubAuth extends Auth {
  @override
  Future<UserEntity?> build() async => UserEntity(
    id: 'user-1',
    collectionId: 'users',
    collectionName: 'users',
    actorId: 'actor-1',
    username: 'Ioana',
    preferredUsername: 'ioana',
    email: 'ioana@hiiko.ro',
    iri: 'https://trasee.skillfy.ro/u/ioana',
    serverUrl: 'https://trasee.skillfy.ro',
    created: DateTime.utc(2025, 5, 1),
    updated: DateTime.utc(2025, 5, 1),
  );
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubTrailSync extends TrailSync {
  @override
  Set<String> build() => const {};
}

class _StubOwnProfile extends OwnProfile {
  _StubOwnProfile(this._actor);
  final Actor _actor;

  @override
  Future<Actor> build() async => _actor;
}

class _StubFeed extends ProfileFeedNotifier {
  _StubFeed(this._state);
  final ProfileFeedState _state;

  @override
  Future<ProfileFeedState> build(String handle) async => _state;
}

class _StubLists extends ProfileListsNotifier {
  _StubLists(this._state);
  final ProfileListsState _state;

  @override
  Future<ProfileListsState> build(String handle) async => _state;
}

Actor _makeActor() => Actor(
  id: 'actor-1',
  collectionId: 'activitypub_actors',
  collectionName: 'activitypub_actors',
  created: DateTime.utc(2025, 5, 1),
  updated: DateTime.utc(2025, 5, 1),
  username: 'Ioana Munteanu',
  preferredUsername: 'ioana',
  followerCount: 14,
  followingCount: 9,
  iri: 'https://trasee.skillfy.ro/u/ioana',
  inbox: 'https://trasee.skillfy.ro/u/ioana/inbox',
  publicKey: 'pk',
  lastFetched: '2026-11-26T00:00:00Z',
  user: 'user-1',
);

void main() {
  setUp(() {
    debugProfilePhotoBuilder = (_, url) => Container(
      key: ValueKey('stub-photo-$url'),
      color: const Color(0xFF1F5A4E),
    );
  });

  tearDown(() {
    debugProfilePhotoBuilder = null;
  });

  Widget buildApp({
    required ProfileFeedState feed,
    required ProfileListsState lists,
    ThemeMode themeMode = ThemeMode.light,
    double textScale = 1.0,
    void Function(String)? onPushedTrail,
  }) {
    final router = GoRouter(
      initialLocation: '/profile',
      routes: [
        GoRoute(
          path: '/profile',
          builder: (_, _) => const ProfileScreen(),
        ),
        GoRoute(
          path: '/trail/:id',
          builder: (_, state) {
            final id = state.pathParameters['id']!;
            onPushedTrail?.call(id);
            return Scaffold(body: Text('trail-$id'));
          },
        ),
        GoRoute(
          path: '/settings',
          builder: (_, _) => const Scaffold(body: Text('settings')),
        ),
        GoRoute(
          path: '/profile/share',
          builder: (_, _) => const Scaffold(body: Text('share')),
        ),
      ],
    );

    return ProviderScope(
      overrides: [
        authProvider.overrideWith(_StubAuth.new),
        onlineStatusProvider.overrideWith(_StubOnline.new),
        unitProvider.overrideWithValue('metric'),
        trailSyncProvider.overrideWith(_StubTrailSync.new),
        ownProfileProvider.overrideWith(() => _StubOwnProfile(_makeActor())),
        profileCountsProvider('actor-1').overrideWith(
          (ref) async => const ProfileCounts(trailCount: 5, listCount: 2),
        ),
        profileFeedProvider('@ioana').overrideWith(() => _StubFeed(feed)),
        profileListsProvider('@ioana').overrideWith(() => _StubLists(lists)),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: themeMode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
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

  testWidgets(
    'renders 3 tabs (Ture · Poze · Recenzii), tooltips on IconButtons, photo grid, and reviews',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final trailWithPhotosAndReview = Trail(
        id: 'trail-omu',
        name: 'Bușteni – Vârful Omu',
        public: true,
        photos: const ['photo1.jpg', 'photo2.jpg', 'photo3.jpg'],
        created: DateTime.utc(2026, 8, 10),
        updated: DateTime.utc(2026, 8, 10),
        distance: 12000,
        elevationGain: 1400,
        duration: 14400,
        expand: TrailExpand(
          commentsViaTrail: [
            Comment(
              id: 'rev-1',
              text: 'Potecă excelentă, marcaj proaspăt!',
              author: 'actor-1',
              trail: 'trail-omu',
              rating: 5,
              created: DateTime.utc(2026, 8, 10),
              updated: DateTime.utc(2026, 8, 10),
            ),
          ],
        ),
      );
      final privateTrail = Trail(
        id: 'trail-priv',
        name: 'Tură privată',
        public: false,
        photos: const ['secret.jpg'],
        created: DateTime.utc(2026, 8, 11),
        updated: DateTime.utc(2026, 8, 11),
      );

      final pushedTrails = <String>[];

      await tester.pumpWidget(
        buildApp(
          feed: ProfileFeedState(
            items: [
              FeedItem.trail(
                id: 'f-1',
                actor: 'actor-1',
                type: 'trail',
                created: '2026-08-10T10:00:00Z',
                trail: trailWithPhotosAndReview,
              ),
              FeedItem.trail(
                id: 'f-2',
                actor: 'actor-1',
                type: 'trail',
                created: '2026-08-11T10:00:00Z',
                trail: privateTrail,
              ),
            ],
            page: 1,
            perPage: 10,
            totalPages: 1,
            totalItems: 2,
          ),
          lists: const ProfileListsState(
            lists: [],
            page: 1,
            perPage: 10,
            totalPages: 1,
          ),
          onPushedTrail: pushedTrails.add,
        ),
      );
      await tester.pumpAndSettle();

      // Tooltips on every own-profile HiikoPageHeader action button.
      final settingsBtn = find.byKey(const Key('profile-settings-btn'));
      final shareBtn = find.byKey(const Key('profile-share-btn'));
      expect(
        tester
            .widget<IconButton>(
              find.descendant(
                of: settingsBtn,
                matching: find.byType(IconButton),
              ),
            )
            .tooltip,
        isNotEmpty,
      );
      expect(
        tester
            .widget<IconButton>(
              find.descendant(
                of: shareBtn,
                matching: find.byType(IconButton),
              ),
            )
            .tooltip,
        isNotEmpty,
      );

      // All 3 tabs visible.
      expect(find.byKey(const Key('profile-tabs')), findsOneWidget);
      expect(find.text('Ture'), findsOneWidget);
      expect(find.text('Poze'), findsOneWidget);
      expect(find.text('Recenzii'), findsOneWidget);

      // Default tab (Ture) shows hikes feed.
      expect(find.text('Bușteni – Vârful Omu'), findsWidgets);

      // Switch to Poze: 3-column grid shows ONLY public photos (excludes private trail photo).
      await tester.tap(find.byKey(const Key('profile-tab-photos')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile-photos-grid')), findsOneWidget);
      expect(find.byKey(const Key('profile-photo-tile-0')), findsOneWidget);
      expect(find.byKey(const Key('profile-photo-tile-1')), findsOneWidget);
      expect(find.byKey(const Key('profile-photo-tile-2')), findsOneWidget);
      expect(find.byKey(const Key('profile-photo-tile-3')), findsNothing);

      // Switch to Recenzii: shows hiker's review card.
      await tester.tap(find.byKey(const Key('profile-tab-reviews')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile-review-card-0')), findsOneWidget);
      expect(
        find.text('Potecă excelentă, marcaj proaspăt!'),
        findsOneWidget,
      );
      expect(find.text('5/5'), findsOneWidget);

      // Tapping review navigates to the trail page.
      await tester.ensureVisible(find.byKey(const Key('profile-review-card-0')));
      await tester.tap(find.byKey(const Key('profile-review-card-0')));
      await tester.pumpAndSettle();
      expect(pushedTrails, ['trail-omu']);
    },
  );

  testWidgets('Poze and Recenzii tabs show localized empty states when empty', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      buildApp(
        feed: const ProfileFeedState(
          items: [],
          page: 1,
          perPage: 10,
          totalPages: 1,
          totalItems: 0,
        ),
        lists: const ProfileListsState(
          lists: [],
          page: 1,
          perPage: 10,
          totalPages: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('profile-tab-photos')));
    await tester.tap(find.byKey(const Key('profile-tab-photos')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('profile-photos-empty')), findsOneWidget);
    expect(find.text('Încă nu sunt fotografii publice.'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('profile-tab-reviews')));
    await tester.tap(find.byKey(const Key('profile-tab-reviews')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('profile-reviews-empty')), findsOneWidget);
    expect(find.text('Încă nu sunt recenzii.'), findsOneWidget);
  });

  testWidgets(
    'fits 320x568 @ 1.3x in light and dark themes with zero overflow across all 3 tabs',
    (tester) async {
      const smallSize = Size(320, 568);
      tester.view.physicalSize = smallSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await tester.pumpWidget(
          buildApp(
            themeMode: mode,
            textScale: 1.3,
            feed: const ProfileFeedState(
              items: [],
              page: 1,
              perPage: 10,
              totalPages: 1,
              totalItems: 0,
            ),
            lists: const ProfileListsState(
              lists: [],
              page: 1,
              perPage: 10,
              totalPages: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (final tabKey in const [
          Key('profile-tab-photos'),
          Key('profile-tab-reviews'),
          Key('profile-tab-hikes'),
        ]) {
          await tester.scrollUntilVisible(
            find.byKey(tabKey),
            150.0,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.byKey(tabKey));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}
