import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hiiko/components/navigation/group_sheet.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_ro.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/group_session_provider.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/profile/profile_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/saved/favorite_trails_provider.dart';
import 'package:hiiko/provider/saved/my_collections_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/routes/me_screen.dart';
import 'package:hiiko/routes/saved_screen.dart';
import 'package:hiiko/routes/settings_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/account_routes.dart';

class _StubAuth extends Auth {
  _StubAuth(this._user);
  final UserEntity? _user;

  @override
  Future<UserEntity?> build() async => _user;
}

class _StubOwnProfile extends OwnProfile {
  _StubOwnProfile(this._actor);
  final Actor _actor;

  @override
  Future<Actor> build() async => _actor;
}

class _StubEmergencyContact extends EmergencyContactNotifier {
  _StubEmergencyContact(this._contact);
  final EmergencyContact? _contact;

  @override
  Future<EmergencyContact?> build() async => _contact;
}

class _StubOnlineStatus extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubLibrary extends TrailLibraryNotifier {
  @override
  List<Trail> build() => const [];
}

class _StubRegions extends RegionListNotifier {
  @override
  List<RegionEntity> build() => const [];
}

class _StubGroupSession extends GlobalGroupSessionController {
  @override
  GroupSessionModel? build() => null;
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

UserEntity _fakeUser() => UserEntity(
  id: 'user-1',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-1',
  username: 'Maria Pop',
  preferredUsername: 'maria',
  email: 'maria@example.com',
  iri: 'https://example.com/u/maria',
  serverUrl: 'https://example.com',
  created: DateTime(2025, 1, 1),
  updated: DateTime(2026, 1, 1),
);

Actor _fakeActor() => Actor(
  id: 'actor-1',
  collectionId: 'actors',
  collectionName: 'actors',
  created: DateTime(2025, 1, 1),
  updated: DateTime(2026, 1, 1),
  username: 'Maria Pop',
  preferredUsername: 'maria',
  followingCount: 12,
  iri: 'https://example.com/u/maria',
  inbox: 'https://example.com/u/maria/inbox',
  publicKey: '',
  lastFetched: '',
  user: 'user-1',
);

JournalStats _sampleStats() => JournalStats(
  year: 2026,
  hikesThisYear: 14,
  kmThisYear: 186.4,
  gainThisYear: 11260,
  kmByYear: SplayTreeMap<int, double>.from({2026: 186.4}),
  months: const [],
  monthStreak: 0,
  peaks: const [],
  massifIdsDone: const {'bucegi', 'fagaras', 'piatra_craiului'},
  totalMassifs: 32,
  partial: false,
);

GoRouter _buildRouter(List<String> pushed) {
  return GoRouter(
    initialLocation: '/profile',
    routes: [
      GoRoute(path: '/profile', builder: (_, _) => const MeScreen()),
      GoRoute(
        path: '/saved',
        builder: (_, state) {
          pushed.add(state.uri.toString());
          return const Scaffold(body: Text('SAVED'));
        },
      ),
      GoRoute(
        path: '/settings/regions',
        builder: (_, _) {
          pushed.add('/settings/regions');
          return const Scaffold(body: Text('OFFLINE_REGIONS'));
        },
      ),
      GoRoute(
        path: '/settings',
        builder: (_, _) {
          pushed.add('/settings');
          return const Scaffold(body: Text('SETTINGS'));
        },
      ),
      GoRoute(
        path: AccountRoutes.emergency,
        builder: (_, _) {
          pushed.add(AccountRoutes.emergency);
          return const Scaffold(body: Text('EMERGENCY'));
        },
      ),
    ],
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ro');
    await initializeDateFormatting('en');
  });

  testWidgets(
    'VF2-4 MeScreen renders G0 blocks with keys, >=48dp tap targets, and routes',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final pushed = <String>[];
      final router = _buildRouter(pushed);
      addTearDown(router.dispose);
      final ro = AppLocalizationsRo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth(_fakeUser())),
            ownProfileProvider.overrideWith(() => _StubOwnProfile(_fakeActor())),
            onlineStatusProvider.overrideWith(_StubOnlineStatus.new),
            localeProvider.overrideWithValue(const Locale('ro')),
            journalStatsProvider.overrideWith((_) async => _sampleStats()),
            myHikesProvider.overrideWith((_) async => const []),
            favoriteTrailsProvider.overrideWith((_) async => const []),
            emergencyContactProvider.overrideWith(
              () => _StubEmergencyContact(null),
            ),
            regionListNotifierProvider.overrideWith(_StubRegions.new),
            trailLibraryProvider.overrideWith(_StubLibrary.new),
            downloadedTrailIdsProvider.overrideWithValue(const {}),
            globalGroupSessionProvider.overrideWith(_StubGroupSession.new),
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
        ),
      );
      await tester.pumpAndSettle();

      // Settings IconButton in MeHeader has tooltip and >= 48x48 tap target.
      final gearFinder = find.descendant(
        of: find.byType(MeScreen),
        matching: find.byWidgetPredicate(
          (w) => w is IconButton && w.tooltip == ro.settings,
        ),
      );
      expect(gearFinder, findsOneWidget);
      final gearSize = tester.getSize(gearFinder);
      expect(gearSize.width, greaterThanOrEqualTo(48));
      expect(gearSize.height, greaterThanOrEqualTo(48));
      await tester.tap(gearFinder);
      await tester.pumpAndSettle();
      expect(pushed.last, '/settings');
      router.pop();
      await tester.pumpAndSettle();

      // Required G0 interactive targets exist with >= 48dp height.
      final checks = <(ValueKey<String>, String, String?)>[
        (
          const ValueKey('me-offline-add-massif-btn'),
          ro.me_offline_add_massif,
          '/settings/regions',
        ),
        (const ValueKey('me-saved-tile'), ro.me_saved_row, '/saved'),
        (
          const ValueKey('me-my-tours-tile'),
          ro.me_my_tours_row,
          '/saved?tab=mine',
        ),
        (
          const ValueKey('me-emergency-row'),
          ro.me_emergency_row,
          AccountRoutes.emergency,
        ),
        (const ValueKey('me-group-row'), ro.me_group_row, null),
      ];

      for (final (key, label, expectedRoute) in checks) {
        final finder = find.byKey(key);
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        expect(finder, findsOneWidget);
        expect(find.text(label), findsOneWidget);
        expect(tester.getSize(finder).height, greaterThanOrEqualTo(48));

        await tester.tap(finder);
        await tester.pumpAndSettle();

        if (expectedRoute != null) {
          expect(pushed.last, expectedRoute);
          router.pop();
          await tester.pumpAndSettle();
        } else {
          expect(find.byType(LiveGroupSheet), findsOneWidget);
          Navigator.of(tester.element(find.byType(LiveGroupSheet))).pop();
          await tester.pumpAndSettle();
        }
      }
    },
  );

  testWidgets(
    'VF2-4 MeScreen uses OutdoorTokens light, dark, and sun canvas surfaces',
    (tester) async {
      final variants = <(String, ThemeMode, ThemeData)>[
        (
          'light',
          ThemeMode.light,
          ThemeData.light(
            useMaterial3: true,
          ).copyWith(extensions: const [OutdoorTokens.light()]),
        ),
        (
          'dark',
          ThemeMode.dark,
          ThemeData.dark(
            useMaterial3: true,
          ).copyWith(extensions: const [OutdoorTokens.dark()]),
        ),
        (
          'sun',
          ThemeMode.light,
          ThemeData.light(
            useMaterial3: true,
          ).copyWith(extensions: const [OutdoorTokens.sun()]),
        ),
      ];

      for (final (name, mode, themeData) in variants) {
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey('me-scope-$name'),
            overrides: [
              authProvider.overrideWith(() => _StubAuth(_fakeUser())),
              ownProfileProvider.overrideWith(
                () => _StubOwnProfile(_fakeActor()),
              ),
              journalStatsProvider.overrideWith((_) async => _sampleStats()),
              myHikesProvider.overrideWith((_) async => const []),
              favoriteTrailsProvider.overrideWith((_) async => const []),
              emergencyContactProvider.overrideWith(
                () => _StubEmergencyContact(null),
              ),
              regionListNotifierProvider.overrideWith(_StubRegions.new),
              trailLibraryProvider.overrideWith(_StubLibrary.new),
              downloadedTrailIdsProvider.overrideWithValue(const {}),
              globalGroupSessionProvider.overrideWith(_StubGroupSession.new),
            ],
            child: MaterialApp(
              theme: themeData,
              darkTheme: themeData,
              themeMode: mode,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: const MeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        final expectedBg = switch (name) {
          'dark' => HiikoTokens.darkBackground,
          'sun' => HiikoTokens.surface,
          _ => HiikoTokens.sage,
        };
        expect(scaffold.backgroundColor, expectedBg);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'RD7-3 SavedScreen and RD7-5 SettingsScreen render overflow-free at 320x568 @ 1.3x in light and dark mode',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        final savedRouter = GoRouter(
          initialLocation: '/saved',
          routes: [
            GoRoute(
              path: '/saved',
              builder: (_, state) => Scaffold(
                body: SavedScreen(initialTab: state.uri.queryParameters['tab']),
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey('saved-scope-$mode'),
            overrides: [
              authProvider.overrideWith(() => _StubAuth(null)),
              onlineStatusProvider.overrideWith(_StubOnlineStatus.new),
              settingsProvider.overrideWithValue(const Settings(id: '1')),
              unitProvider.overrideWithValue('metric'),
              trailLibraryProvider.overrideWith(_StubLibrary.new),
              downloadedTrailIdsProvider.overrideWithValue(const {}),
              signedInGuestTrailsProvider.overrideWithValue(const []),
              foreignGuestLocalIdsProvider.overrideWithValue(const {}),
              trailFilterProvider('library').overrideWith(_StubFilter.new),
              favoriteTrailsProvider.overrideWith((_) async => const []),
              myCollectionsProvider.overrideWith((_) async => const []),
              routerProvider.overrideWithValue(savedRouter),
            ],
            child: MaterialApp.router(
              routerConfig: savedRouter,
              theme: ThemeData.light(useMaterial3: true),
              darkTheme: ThemeData.dark(useMaterial3: true),
              themeMode: mode,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.3),
                ),
                child: child!,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('saved-segment-control')), findsOneWidget);

        // Tap through Favorites and Collections at 320x568 @ 1.3x.
        await tester.tap(find.byKey(const ValueKey('saved-tab-favorites')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const ValueKey('saved-tab-collections')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        addTearDown(savedRouter.dispose);

        // SettingsScreen at 320x568 @ 1.3x + back IconButton tooltip check.
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey('settings-scope-$mode'),
            overrides: [authProvider.overrideWith(() => _StubAuth(null))],
            child: MaterialApp(
              theme: ThemeData.light(useMaterial3: true),
              darkTheme: ThemeData.dark(useMaterial3: true),
              themeMode: mode,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.3),
                ),
                child: child!,
              ),
              home: const SettingsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final ro = AppLocalizationsRo();
        final backBtn = tester.widget<IconButton>(find.byType(IconButton).first);
        expect(backBtn.tooltip, ro.trail_action_back);
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          mode == ThemeMode.dark ? HiikoTokens.darkBackground : HiikoTokens.sage,
        );
      }
    },
  );
}
