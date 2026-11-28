import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/trail/page/trail_hero.dart';
import 'package:hiiko/components/trail/trail_panel.dart';
import 'package:hiiko/components/trail/trail_photo_placeholder.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_leaderboard.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';
import 'package:hiiko/provider/trail/trail_leaderboard_provider.dart';
import 'package:hiiko/provider/trail/trail_nearby_places_provider.dart';
import 'package:hiiko/routes/photo_gallery_screen.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';

class _StubAuth extends Auth {
  _StubAuth(this._actorId);
  final String? _actorId;

  @override
  UserEntity? build() => _actorId == null
      ? null
      : UserEntity(
          id: 'u1',
          collectionId: 'users',
          collectionName: 'users',
          actorId: _actorId,
          username: 'me',
          preferredUsername: 'me',
          email: 'me@example.com',
          iri: 'https://example.com/u/me',
          serverUrl: 'https://example.com',
          created: DateTime(2024),
          updated: DateTime(2024),
          avatar: null,
        );
}

void main() {
  testWidgets(
    'TrailHero renders 300px height, 42px buttons, photos count badge, Save calls showSaveTrailSheet, Back pops, Share shares text',
    (tester) async {
      String? savedId;
      String? savedName;
      String? sharedText;

      final trail = Trail.empty().copyWith(
        id: 'trail-pub-1',
        name: 'Valea Jepilor',
        public: true,
        author: 'actor-owner',
        distance: 6500,
        elevationGain: 1120,
      );

      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (ctx, _) => const Scaffold(body: Text('HOME')),
          ),
          GoRoute(
            path: '/detail',
            builder: (ctx, _) => Scaffold(
              body: TrailHero(
                trail: trail,
                webPhotos: const [
                  'https://example.com/p1.jpg',
                  'https://example.com/p2.jpg',
                  'https://example.com/p3.jpg',
                  'https://example.com/p4.jpg',
                ],
                shareUrlResolver: (t, {required api, required myActorId}) async =>
                    'https://trasee.skillfy.ro/trail/view/@ana/trail-pub-1',
                onShareText: (txt) async => sharedText = txt,
                onSaveTap: (ctx, ref, {required trailId, required trailName}) async {
                  savedId = trailId;
                  savedName = trailName;
                },
              ),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth('actor-me')),
            unitProvider.overrideWithValue('metric'),
            apiProvider.overrideWithValue(Dio()),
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
      router.push('/detail');
      await tester.pumpAndSettle();

      final heroSize = tester.getSize(find.byType(TrailHero));
      expect(heroSize.height, 300);

      expect(find.text('1 / 4 poze'), findsOneWidget);

      final saveBtn = find.byKey(const ValueKey('trail-hero-save-btn'));
      final shareBtn = find.byKey(const ValueKey('trail-hero-share-btn'));
      final backBtn = find.byKey(const ValueKey('trail-hero-back-btn'));
      expect(tester.getSize(saveBtn), const Size(42, 42));
      expect(tester.getSize(shareBtn), const Size(42, 42));
      expect(tester.getSize(backBtn), const Size(42, 42));

      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(savedId, 'trail-pub-1');
      expect(savedName, 'Valea Jepilor');

      await tester.tap(shareBtn);
      await tester.pumpAndSettle();
      expect(sharedText, contains('Valea Jepilor'));
      expect(
        sharedText,
        contains('https://trasee.skillfy.ro/trail/view/@ana/trail-pub-1'),
      );

      await tester.tap(backBtn);
      await tester.pumpAndSettle();
      expect(find.text('HOME'), findsOneWidget);
    },
  );

  testWidgets(
    'TrailHero hides Share button on someone else\'s private trail',
    (tester) async {
      final otherPrivateTrail = Trail.empty().copyWith(
        id: 'trail-priv-99',
        name: 'Potecă secretă',
        public: false,
        author: 'actor-someone-else',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth('actor-me')),
            unitProvider.overrideWithValue('metric'),
            apiProvider.overrideWithValue(Dio()),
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
            home: Scaffold(
              body: TrailHero(
                trail: otherPrivateTrail,
                webPhotos: const [],
                shareUrlResolver: (t, {required api, required myActorId}) async =>
                    null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('trail-hero-share-btn')), findsNothing);
      expect(find.byKey(const ValueKey('trail-hero-save-btn')), findsOneWidget);
    },
  );

  testWidgets(
    'TrailHero shows tappable credit chip for web photo with matching credit',
    (tester) async {
      Uri? launchedUri;
      final trail = Trail.empty().copyWith(
        id: 'trail-credit-1',
        name: 'Valea Albă',
        public: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth('actor-me')),
            unitProvider.overrideWithValue('metric'),
            apiProvider.overrideWithValue(Dio()),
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
            home: Scaffold(
              body: TrailHero(
                trail: trail,
                webPhotos: const [
                  'https://trasee.skillfy.ro/api/files/trails/t1/p1.jpg?thumb=1200x0',
                ],
                photoCredits: const [
                  PhotoCredit(
                    file: 'p1.jpg',
                    author: 'Ana',
                    license: 'CC BY 4.0',
                    sourceUrl: 'https://commons.wikimedia.org/wiki/File:P1.jpg',
                  ),
                ],
                urlLauncher: (uri) async {
                  launchedUri = uri;
                  return true;
                },
                shareUrlResolver:
                    (t, {required api, required myActorId}) async => null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Credit chip moved off TrailHero into PhotoGalleryScreen.
      expect(find.byKey(const ValueKey('trail-hero-credit')), findsNothing);
      expect(find.text('1 / 1 poză'), findsOneWidget);

      launchedUri = null;
      await tester.tap(find.byKey(const ValueKey('trail-hero-photos-badge')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('gallery-photo-credit-0')), findsOneWidget);
      expect(find.text('Foto: Ana · CC BY 4.0'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('gallery-photo-credit-0')));
      await tester.pumpAndSettle();
      expect(
        launchedUri.toString(),
        'https://commons.wikimedia.org/wiki/File:P1.jpg',
      );
    },
  );

  testWidgets(
    'TrailHero shows the logo placeholder without credit when no photo, and the network photo without placeholder when present',
    (tester) async {
      final trail = Trail.empty().copyWith(
        id: 'trail-pm',
        name: 'Vârful Piatra Mare',
        public: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth('actor-me')),
            unitProvider.overrideWithValue('metric'),
            apiProvider.overrideWithValue(Dio()),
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
            home: Scaffold(
              body: TrailHero(
                trail: trail,
                webPhotos: const [],
                shareUrlResolver:
                    (t, {required api, required myActorId}) async => null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TrailPhotoPlaceholder), findsOneWidget);
      expect(find.byKey(const ValueKey('trail-hero-credit')), findsNothing);
      expect(find.text('Foto: Novichok · CC BY-SA 3.0'), findsNothing);

      // Web photo without matching credit -> no credit chip, no placeholder
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth('actor-me')),
            unitProvider.overrideWithValue('metric'),
            apiProvider.overrideWithValue(Dio()),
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
            home: Scaffold(
              body: TrailHero(
                trail: trail,
                webPhotos: const [
                  'https://trasee.skillfy.ro/api/files/trails/t1/uncredited.jpg',
                ],
                photoCredits: const [],
                shareUrlResolver:
                    (t, {required api, required myActorId}) async => null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('trail-hero-credit')), findsNothing);
      expect(find.byType(TrailPhotoPlaceholder), findsNothing);
    },
  );

  testWidgets(
    'S0-21: TrailPanel passes unified photo source (trail + summit-log photos) to TrailHero so badge count matches gallery length',
    (tester) async {
      final trail = Trail.empty().copyWith(
        id: 'trail-s0-21',
        name: 'Vârful Ciucaș',
        public: true,
        syncState: TrailSyncState.synced,
        photos: const ['cover.jpg'],
      );
      final summitLogs = [
        SummitLog(
          id: 'log-1',
          date: '2026-11-20',
          collectionId: 'summit_logs',
          collectionName: 'summit_logs',
          photos: const ['summit_a.jpg', 'summit_b.jpg'],
          trail: trail.id,
          created: DateTime.utc(2026, 11, 20),
          updated: DateTime.utc(2026, 11, 20),
        ),
      ];
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth('actor-me')),
            onlineStatusProvider.overrideWith(_StubHeroOnline.new),
            unitProvider.overrideWithValue('metric'),
            apiProvider.overrideWithValue(Dio()),
            trailLiveServiceProvider.overrideWithValue(null),
            commentProvider(trail.id).overrideWith(_StubHeroComments.new),
            summitLogListProvider(trail.id).overrideWith(
              () => _StubHeroSummitLogs(summitLogs),
            ),
            trailLeaderboardProvider(
              trail.id,
              LeaderboardPeriod.month,
            ).overrideWith(
              (ref) async => TrailLeaderboard(
                trailId: trail.id,
                period: LeaderboardPeriod.month,
                totalAscents: 1,
              ),
            ),
            trailNearbyPlacesProvider.overrideWith(
              (ref, req) async => const TrailNearbyPlaces(),
            ),
            salvamontDatasetProvider.overrideWith(
              (ref) async => const SalvamontDataset(
                version: 1,
                emergency112: '112',
                nationalDispatchPhone: '0725826668',
                nationalDispatchLabel: 'Salvamont',
                services: {},
                points: [],
              ),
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
            home: Scaffold(
              body: TrailPanel(
                trail: trail,
                scrollController: scrollController,
                embedNativeMap: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Badge counts 1 cover + 2 summit-log photos = 3.
      expect(find.text('1 / 3 poze'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('trail-hero-photos-badge')));
      await tester.pumpAndSettle();

      final gallery = tester.widget<PhotoGalleryScreen>(
        find.byType(PhotoGalleryScreen),
      );
      expect(gallery.photos, hasLength(3));
    },
  );

  testWidgets(
    'TrailHero photo counter uses proper RO & EN ICU plural rules (1 poză, 2..19 poze, 20+ de poze)',
    (tester) async {
      Widget buildHero(int count, Locale locale) {
        final trail = Trail.empty().copyWith(
          id: 'trail-plural-$count',
          name: 'Traseu Test',
          public: true,
        );
        return ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _StubAuth('actor-me')),
            unitProvider.overrideWithValue('metric'),
            apiProvider.overrideWithValue(Dio()),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: locale,
            home: Scaffold(
              body: TrailHero(
                trail: trail,
                webPhotos: [
                  for (var i = 0; i < count; i++)
                    'https://example.com/files/p$i.jpg',
                ],
                shareUrlResolver:
                    (t, {required api, required myActorId}) async => null,
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildHero(1, const Locale('ro')));
      await tester.pumpAndSettle();
      expect(find.text('1 / 1 poză'), findsOneWidget);

      await tester.pumpWidget(buildHero(3, const Locale('ro')));
      await tester.pumpAndSettle();
      expect(find.text('1 / 3 poze'), findsOneWidget);

      await tester.pumpWidget(buildHero(20, const Locale('ro')));
      await tester.pumpAndSettle();
      expect(find.text('1 / 20 de poze'), findsOneWidget);

      await tester.pumpWidget(buildHero(1, const Locale('en')));
      await tester.pumpAndSettle();
      expect(find.text('1 / 1 photo'), findsOneWidget);

      await tester.pumpWidget(buildHero(2, const Locale('en')));
      await tester.pumpAndSettle();
      expect(find.text('1 / 2 photos'), findsOneWidget);
    },
  );
}

class _StubHeroOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubHeroComments extends CommentNotifier {
  @override
  Future<List<Comment>> build(String trailId) async => const [];
}

class _StubHeroSummitLogs extends SummitLogListNotifier {
  _StubHeroSummitLogs(this._logs);
  final List<SummitLog> _logs;

  @override
  Future<List<SummitLog>> build(String trailId) async => _logs;
}
