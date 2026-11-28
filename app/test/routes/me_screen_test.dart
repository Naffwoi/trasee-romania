import 'dart:collection';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/components/me/massif_grid.dart';
import 'package:hiiko/components/me/me_group_emergency_card.dart';
import 'package:hiiko/components/me/month_strip.dart';
import 'package:hiiko/components/me/year_card.dart';
import 'package:hiiko/components/navigation/group_sheet.dart';
import 'package:hiiko/entities/downloaded_tile_package_entity.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_ro.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/group_session_provider.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/me/me_public_hike_count_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/profile/profile_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/saved/favorite_trails_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/routes/me_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/services/massif_offline_pack_service.dart';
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

class _StubRegionList extends RegionListNotifier {
  _StubRegionList(this._regions);
  final List<RegionEntity> _regions;

  @override
  List<RegionEntity> build() => _regions;
}

class _StubTrailLibrary extends TrailLibraryNotifier {
  _StubTrailLibrary(this._trails);
  final List<Trail> _trails;

  @override
  List<Trail> build() => _trails;
}

class _StubGroupSession extends GlobalGroupSessionController {
  _StubGroupSession(this._initial);
  final GroupSessionModel? _initial;

  @override
  GroupSessionModel? build() => _initial;
}

class _StubMassifDownloads extends MassifPackDownloadController {
  _StubMassifDownloads(this._initial);
  final Map<String, MassifDownloadTaskState> _initial;

  @override
  Map<String, MassifDownloadTaskState> build() => _initial;
}

UserEntity _fakeUser() => UserEntity(
  id: 'user-1',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-1',
  username: 'Grigore',
  preferredUsername: 'grigore',
  email: 'grigore@example.com',
  iri: 'https://example.com/u/grigore',
  serverUrl: 'https://example.com',
  created: DateTime(2025, 1, 1),
  updated: DateTime(2026, 1, 1),
);

Actor _fakeActor({int followingCount = 38}) => Actor(
  id: 'actor-1',
  collectionId: 'actors',
  collectionName: 'actors',
  created: DateTime(2025, 1, 1),
  updated: DateTime(2026, 1, 1),
  username: 'Grigore',
  preferredUsername: 'grigore',
  followingCount: followingCount,
  iri: 'https://example.com/u/grigore',
  inbox: 'https://example.com/u/grigore/inbox',
  publicKey: '',
  lastFetched: '',
  user: 'user-1',
);

List<ClimbedPeak> _samplePeaks(int count) => [
  for (var i = 0; i < count; i++)
    ClimbedPeak(
      name: 'Vârf $i',
      lat: 45.4 + i * 0.01,
      lon: 25.4 + i * 0.01,
      ele: 2000 + i * 10,
      firstDate: DateTime(2026, 6, 1),
    ),
];

JournalStats _sampleStats({
  int hikesThisYear = 14,
  double kmThisYear = 186.4,
  double gainThisYear = 11260,
  int peakCount = 11,
}) {
  return JournalStats(
    year: 2026,
    hikesThisYear: hikesThisYear,
    kmThisYear: kmThisYear,
    gainThisYear: gainThisYear,
    kmByYear: SplayTreeMap<int, double>.from({2026: kmThisYear}),
    months: const [],
    monthStreak: 0,
    peaks: _samplePeaks(peakCount),
    massifIdsDone: const {'bucegi', 'piatra_craiului'},
    totalMassifs: 32,
    partial: false,
  );
}

RegionEntity _downloadedBucegiRegion() {
  final region = RegionEntity(
    id: 'reg-bucegi',
    name: 'Bucegi',
    path: 'ro/bucegi',
    minLon: 25.44,
    minLat: 45.38,
    maxLon: 25.50,
    maxLat: 45.45,
    vectorUrl: 'https://example.com/bucegi.pmtiles',
    vectorSize: 220 * 1024 * 1024,
  );
  region.vectorPackage.target = DownloadedTilePackageEntity(
    status: PackageStatus.downloaded,
    sizeBytesOnDisk: 220 * 1024 * 1024,
  );
  return region;
}

GoRouter _buildTestRouter(List<String> pushedRoutes) {
  return GoRouter(
    initialLocation: '/profile',
    routes: [
      GoRoute(path: '/profile', builder: (_, _) => const MeScreen()),
      GoRoute(
        path: '/settings',
        builder: (_, _) {
          pushedRoutes.add('/settings');
          return const Scaffold(body: Text('SETTINGS'));
        },
      ),
      GoRoute(
        path: '/settings/regions',
        builder: (_, _) {
          pushedRoutes.add('/settings/regions');
          return const Scaffold(body: Text('REGIONS'));
        },
      ),
      GoRoute(
        path: '/login',
        builder: (_, state) {
          pushedRoutes.add(state.uri.toString());
          return const Scaffold(body: Text('LOGIN'));
        },
      ),
      GoRoute(
        path: '/saved',
        builder: (_, state) {
          pushedRoutes.add(state.uri.toString());
          return const Scaffold(body: Text('SAVED'));
        },
      ),
      GoRoute(
        path: AccountRoutes.emergency,
        builder: (_, _) {
          pushedRoutes.add(AccountRoutes.emergency);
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

  test('Romanian plurals for me_friends: 1 / 3 / 38', () {
    final ro = AppLocalizationsRo();
    expect(ro.me_friends(1), '1 prieten');
    expect(ro.me_friends(3), '3 prieteni');
    expect(ro.me_friends(38), '38 de prieteni');
  });

  test('Everest phrase for 11260 m in Romanian', () {
    final ro = AppLocalizationsRo();
    expect(
      formatEverestPhrase(ro, 11260),
      'Ai urcat cât un Everest și o treime.',
    );
    expect(formatEverestPhrase(ro, 4425), 'Ai urcat 50% dintr-un Everest.');
  });

  test('maskEmergencyPhone masks middle digits cleanly', () {
    expect(maskEmergencyPhone('0722123418'), '0722 *** 418');
    expect(maskEmergencyPhone('0722 123 418'), '0722 *** 418');
    expect(maskEmergencyPhone('112'), '112');
    expect(maskEmergencyPhone('123456'), '12 *** 56');
  });

  testWidgets(
    'guest MeScreen renders Oaspete, sign-in link, empty cards, and navigates to /login?gate=1, /settings, /settings/regions, /saved, /saved?tab=mine, emergency, and group sheet',
    (tester) async {
      final pushed = <String>[];
      final router = _buildTestRouter(pushed);
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth(null)),
            onlineStatusProvider.overrideWith(_StubOnlineStatus.new),
            localeProvider.overrideWithValue(const Locale('ro')),
            journalStatsProvider.overrideWith(
              (_) async => _sampleStats(
                hikesThisYear: 0,
                kmThisYear: 0,
                gainThisYear: 0,
                peakCount: 0,
              ),
            ),
            myHikesProvider.overrideWith((_) async => const []),
            emergencyContactProvider.overrideWith(
              () => _StubEmergencyContact(null),
            ),
            regionListNotifierProvider.overrideWith(
              () => _StubRegionList(const []),
            ),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary(const []),
            ),
            downloadedTrailIdsProvider.overrideWithValue(const {}),
            globalGroupSessionProvider.overrideWith(
              () => _StubGroupSession(null),
            ),
            massifPackDownloadsProvider.overrideWith(
              () => _StubMassifDownloads(const {}),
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
            locale: const Locale('ro'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Oaspete'), findsOneWidget);
      expect(find.text('Intră în cont'), findsOneWidget);
      expect(find.text('Hărți fără net'), findsOneWidget);
      expect(find.text('Nicio hartă descărcată încă'), findsOneWidget);
      expect(find.text('Adaugă un masiv'), findsOneWidget);
      expect(find.text('Salvate'), findsOneWidget);
      expect(find.text('0 trasee'), findsOneWidget);
      expect(find.text('Turele mele'), findsOneWidget);
      expect(find.text('Nicio tură încă'), findsOneWidget);
      expect(find.text('Grupul meu'), findsOneWidget);
      expect(find.text('Pornește sau intră într-un grup'), findsOneWidget);
      expect(find.text('Contact de urgență'), findsOneWidget);
      expect(find.text('Adaugă un contact'), findsOneWidget);

      // Legacy cards are removed from MeScreen.
      expect(find.byType(YearCard), findsNothing);
      expect(find.byType(MassifGrid), findsNothing);
      expect(find.byType(MonthStrip), findsNothing);

      await tester.tap(find.bySemanticsLabel('settings'));
      await tester.pumpAndSettle();
      expect(pushed.last, '/settings');
      router.pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('me-header-signin-link')));
      await tester.pumpAndSettle();
      expect(pushed.last, '/login?gate=1');
      router.pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('me-offline-add-massif-btn')));
      await tester.pumpAndSettle();
      expect(pushed.last, '/settings/regions');
      router.pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('me-saved-tile')));
      await tester.pumpAndSettle();
      expect(pushed.last, '/saved');
      router.pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('me-my-tours-tile')));
      await tester.pumpAndSettle();
      expect(pushed.last, '/saved?tab=mine');
      router.pop();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('me-emergency-row')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('me-emergency-row')));
      await tester.pumpAndSettle();
      expect(pushed.last, AccountRoutes.emergency);
      router.pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('me-group-row')));
      await tester.pumpAndSettle();
      expect(find.byType(LiveGroupSheet), findsOneWidget);
    },
  );

  testWidgets(
    'signed-in MeScreen renders stats summary, downloaded & downloading massifs, saved/latest tiles, active group, and masked emergency contact',
    (tester) async {
      final pushed = <String>[];
      final router = _buildTestRouter(pushed);
      addTearDown(router.dispose);

      const bucegiMassif = Massif(
        id: 'bucegi',
        name: 'Bucegi',
        anchors: [MassifAnchor(peak: 'Omu', lat: 45.445, lon: 25.456)],
      );
      const fagarasMassif = Massif(
        id: 'fagaras',
        name: 'Făgăraș',
        anchors: [MassifAnchor(peak: 'Moldoveanu', lat: 45.599, lon: 24.736)],
      );
      final bucegiRegion = _downloadedBucegiRegion();
      final savedTrails = [
        for (var i = 0; i < 9; i++)
          Trail.empty().copyWith(
            id: 'saved-$i',
            name: 'Traseu $i',
            author: 'other-actor',
          ),
      ];
      final latestHike = HikeSummary(
        key: 'hike-1',
        name: 'Ciucaș',
        date: DateTime(2026, 11, 20),
        distanceM: 186400,
        elevationGainM: 1200,
        track: const [],
        source: HikeSource.device,
        updated: DateTime(2026, 11, 20),
      );
      final groupSession = GroupSessionModel(
        code: 'BUC482',
        selfMemberId: 'self-1',
        members: const [
          GroupMemberModel(
            memberId: 'self-1',
            displayName: 'Grigore',
            lat: 45.4,
            lon: 25.5,
            isSelf: true,
          ),
          GroupMemberModel(
            memberId: 'm-1',
            displayName: 'Ana',
            lat: 45.41,
            lon: 25.51,
          ),
          GroupMemberModel(
            memberId: 'm-2',
            displayName: 'Mihai',
            lat: 45.42,
            lon: 25.52,
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth(_fakeUser())),
            ownProfileProvider.overrideWith(() => _StubOwnProfile(_fakeActor())),
            journalStatsProvider.overrideWith((_) async => _sampleStats()),
            myHikesProvider.overrideWith((_) async => [latestHike]),
            favoriteTrailsProvider.overrideWith((_) async => const []),
            emergencyContactProvider.overrideWith(
              () => _StubEmergencyContact(
                const EmergencyContact(
                  name: 'Mama',
                  phone: '0722123418',
                  relation: 'Mamă',
                ),
              ),
            ),
            regionListNotifierProvider.overrideWith(
              () => _StubRegionList([bucegiRegion]),
            ),
            massifCatalogProvider.overrideWith(
              (_) async => const [bucegiMassif, fagarasMassif],
            ),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary(savedTrails),
            ),
            downloadedTrailIdsProvider.overrideWithValue({
              for (final t in savedTrails) t.id,
            }),
            globalGroupSessionProvider.overrideWith(
              () => _StubGroupSession(groupSession),
            ),
            massifPackDownloadsProvider.overrideWith(
              () => _StubMassifDownloads({
                'fagaras': const MassifDownloadTaskState(
                  massif: fagarasMassif,
                  progress: MassifDownloadProgress(
                    massifId: 'fagaras',
                    massifName: 'Făgăraș',
                    completedTrails: 1,
                    totalTrails: 2,
                    bytesDone: 192 * 1024 * 1024,
                    totalEstimatedBytes: 300 * 1024 * 1024,
                  ),
                  status: MassifDownloadStatus.downloading,
                ),
              }),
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
            locale: const Locale('ro'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Grigore'), findsOneWidget);
      expect(find.text('1 tură · 186 km · 11 vârfuri'), findsOneWidget);
      expect(find.text('Hărți fără net'), findsOneWidget);
      expect(find.text('412.0 MB'), findsOneWidget);
      expect(find.text('Bucegi'), findsOneWidget);
      expect(find.text('Gata'), findsOneWidget);
      expect(find.text('Făgăraș'), findsOneWidget);
      expect(find.text('Se descarcă · 64%'), findsOneWidget);
      expect(find.text('9 trasee'), findsOneWidget);
      expect(find.text('Ultima: Ciucaș'), findsOneWidget);
      expect(find.text('Ana, Mihai · 2 pe hartă'), findsOneWidget);
      expect(find.text('Mama · 0722 *** 418'), findsOneWidget);
    },
  );

  group('mePublicHikeCountProvider', () {
    test('returns 0 for guest without making any HTTP call', () async {
      var requests = 0;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests++;
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'totalItems': 99},
                ),
              );
            },
          ),
        );

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _StubAuth(null)),
          apiProvider.overrideWithValue(dio),
        ],
      );
      addTearDown(container.dispose);

      final count = await container.read(mePublicHikeCountProvider.future);
      expect(count, 0);
      expect(requests, 0);
    });

    test('fetches totalItems for signed-in user and returns 0 on error', () async {
      RequestOptions? captured;
      final okDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              captured = options;
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'totalItems': 11},
                ),
              );
            },
          ),
        );

      final okContainer = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _StubAuth(_fakeUser())),
          apiProvider.overrideWithValue(okDio),
        ],
      );
      addTearDown(okContainer.dispose);

      expect(await okContainer.read(mePublicHikeCountProvider.future), 11);
      expect(captured?.path, '/trail');
      expect(
        captured?.queryParameters['filter'],
        "author='actor-1'&&public=true",
      );
      expect(captured?.queryParameters['perPage'], 1);
      expect(captured?.queryParameters['fields'], 'id');

      final errDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handler.reject(DioException(requestOptions: options));
            },
          ),
        );
      final errContainer = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => _StubAuth(_fakeUser())),
          apiProvider.overrideWithValue(errDio),
        ],
      );
      addTearDown(errContainer.dispose);

      expect(await errContainer.read(mePublicHikeCountProvider.future), 0);
    });
  });

  testWidgets(
    'MeScreen renders overflow-free at 320x568 textScale 1.3, 375x667, and 430x932',
    (tester) async {
      const cases = [
        (Size(320, 568), 1.3),
        (Size(375, 667), 1.0),
        (Size(430, 932), 1.0),
      ];
      for (final (viewport, scale) in cases) {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(() => _StubAuth(_fakeUser())),
              ownProfileProvider.overrideWith(() => _StubOwnProfile(_fakeActor())),
              onlineStatusProvider.overrideWith(_StubOnlineStatus.new),
              journalStatsProvider.overrideWith((_) async => _sampleStats()),
              myHikesProvider.overrideWith((_) async => const []),
              favoriteTrailsProvider.overrideWith((_) async => const []),
              emergencyContactProvider.overrideWith(
                () => _StubEmergencyContact(null),
              ),
              regionListNotifierProvider.overrideWith(
                () => _StubRegionList(const []),
              ),
              trailLibraryProvider.overrideWith(
                () => _StubTrailLibrary(const []),
              ),
              downloadedTrailIdsProvider.overrideWithValue(const {}),
              globalGroupSessionProvider.overrideWith(
                () => _StubGroupSession(null),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              builder: (context, child) {
                final data = MediaQuery.of(context);
                return MediaQuery(
                  data: data.copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                );
              },
              home: const MeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Overflow at $viewport with textScale $scale',
        );
      }
    },
  );
}
