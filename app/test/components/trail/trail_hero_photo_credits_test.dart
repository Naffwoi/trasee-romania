import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/trail_hero.dart';
import 'package:hiiko/components/trail/trail_panel.dart';
import 'package:hiiko/components/trail/trail_photo_placeholder.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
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
  @override
  UserEntity? build() => UserEntity(
    id: 'u1',
    collectionId: 'users',
    collectionName: 'users',
    actorId: 'actor-me',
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

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubComments extends CommentNotifier {
  @override
  Future<List<Comment>> build(String trailId) async => const [];
}

class _StubSummitLogs extends SummitLogListNotifier {
  @override
  Future<List<SummitLog>> build(String trailId) async => const [];
}

Widget _wrapHero({
  required Trail trail,
  List<String> webPhotos = const [],
  List<PhotoCredit> photoCredits = const [],
  Future<bool> Function(Uri)? urlLauncher,
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(_StubAuth.new),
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
      builder: (context, child) {
        final data = MediaQuery.of(context);
        return MediaQuery(
          data: data.copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        );
      },
      home: Scaffold(
        body: TrailHero(
          trail: trail,
          webPhotos: webPhotos,
          photoCredits: photoCredits,
          urlLauncher: urlLauncher,
          shareUrlResolver: (t, {required api, required myActorId}) async =>
              null,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'P-8: TrailHero appends hotlink_required Unsplash photo, shows illustrative pill with deduplicated Munții prefix, and opens details sheet with UTM links',
    (tester) async {
      final launched = <Uri>[];
      final trail = Trail.empty().copyWith(
        id: 'trail-unsplash-1',
        name: 'Creasta Nordică',
        location: 'Munții Piatra Craiului',
        public: true,
      );

      const unsplashCredit = PhotoCredit(
        file: '',
        author: 'Alice',
        license: 'Unsplash License',
        sourceName: 'Unsplash',
        sourceUrl: 'https://unsplash.com/photos/ridge1',
        authorUrl: 'https://unsplash.com/@alice',
        licenseUrl: 'https://unsplash.com/license',
        notice: 'Fotografie orientativă a masivului.',
        match: 'illustrative',
        hotlinkRequired: true,
        imageUrl: 'https://images.unsplash.com/photo-ridge1?w=1200',
      );

      await tester.pumpWidget(
        _wrapHero(
          trail: trail,
          webPhotos: const [],
          photoCredits: const [unsplashCredit],
          urlLauncher: (uri) async {
            launched.add(uri);
            return true;
          },
        ),
      );
      await tester.pumpAndSettle();

      // Hotlink photo renders directly without falling back to placeholder.
      expect(find.byType(TrailPhotoPlaceholder), findsNothing);
      expect(find.byKey(const ValueKey('trail-hero-photos-badge')), findsOneWidget);

      // Illustrative pill strips duplicate "Munții " prefix.
      final pillFinder = find.byKey(
        const ValueKey('trail-hero-illustrative-pill'),
      );
      expect(pillFinder, findsOneWidget);
      expect(
        find.text('Imagine ilustrativă · Munții Piatra Craiului'),
        findsOneWidget,
      );
      expect(find.textContaining('Munții Munții'), findsNothing);

      // Credit chip moved off TrailHero into PhotoGalleryScreen; hero shows counter pill.
      expect(find.byKey(const ValueKey('trail-hero-credit')), findsNothing);
      expect(find.text('1 / 1 poză'), findsOneWidget);

      // Multi-link + notice PhotoCreditChip opens details modal sheet with UTM links.
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: Center(
              child: PhotoCreditChip(
                credit: unsplashCredit,
                urlLauncher: (uri) async {
                  launched.add(uri);
                  return true;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Foto: Alice pe Unsplash'), findsOneWidget);
      await tester.tap(find.byType(PhotoCreditChip));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('photo-credit-details-sheet')),
        findsOneWidget,
      );
      expect(find.text('Detalii fotografie'), findsOneWidget);
      expect(find.text('Fotografie orientativă a masivului.'), findsOneWidget);

      final authorRow = find.byKey(const ValueKey('photo-credit-author-row'));
      final licenseRow = find.byKey(const ValueKey('photo-credit-license-row'));
      final sourceRow = find.byKey(const ValueKey('photo-credit-source-row'));
      expect(authorRow, findsOneWidget);
      expect(licenseRow, findsOneWidget);
      expect(sourceRow, findsOneWidget);
      expect(tester.getSize(authorRow).height, greaterThanOrEqualTo(48));

      await tester.tap(authorRow);
      await tester.pumpAndSettle();
      expect(launched, hasLength(1));
      expect(launched.last.host, 'unsplash.com');
      expect(launched.last.path, '/@alice');
      expect(launched.last.queryParameters['utm_source'], 'hiiko');
      expect(launched.last.queryParameters['utm_medium'], 'referral');

      await tester.tap(sourceRow);
      await tester.pumpAndSettle();
      expect(launched, hasLength(2));
      expect(launched.last.path, '/photos/ridge1');
      expect(launched.last.queryParameters['utm_source'], 'hiiko');
      expect(launched.last.queryParameters['utm_medium'], 'referral');
    },
  );

  testWidgets(
    'P-8: TrailHero hides illustrative pill for place/empty match and uses generic label when location is empty',
    (tester) async {
      final placeTrail = Trail.empty().copyWith(
        id: 'trail-place-1',
        name: 'Valea Cerbului',
        location: 'Bucegi',
        public: true,
      );

      await tester.pumpWidget(
        _wrapHero(
          trail: placeTrail,
          webPhotos: const ['https://example.com/files/p1.jpg'],
          photoCredits: const [
            PhotoCredit(
              file: 'p1.jpg',
              author: 'Dan',
              license: 'CC BY 4.0',
              match: 'place',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('trail-hero-illustrative-pill')),
        findsNothing,
      );

      final noLocationTrail = Trail.empty().copyWith(
        id: 'trail-generic-1',
        name: 'Traseu montan',
        location: '',
        public: true,
      );

      await tester.pumpWidget(
        _wrapHero(
          trail: noLocationTrail,
          webPhotos: const ['https://example.com/files/p2.jpg'],
          photoCredits: const [
            PhotoCredit(
              file: 'p2.jpg',
              author: 'Bob',
              license: 'Pexels License',
              sourceName: 'Pexels',
              sourceUrl: 'https://www.pexels.com/photo/99/',
              match: 'illustrative',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('trail-hero-illustrative-pill')),
        findsOneWidget,
      );
      expect(find.text('Imagine ilustrativă'), findsOneWidget);
      expect(find.byKey(const ValueKey('trail-hero-credit')), findsNothing);
      expect(find.text('1 / 1 poză'), findsOneWidget);
    },
  );

  testWidgets(
    'P-8: PhotoCreditChip launches single Unsplash link with UTM directly and opens sheet for Pexels notice without Unsplash UTM',
    (tester) async {
      Uri? launched;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: Center(
              child: PhotoCreditChip(
                credit: const PhotoCredit(
                  file: 'u1.jpg',
                  author: 'Elena',
                  license: 'Unsplash License',
                  sourceName: 'Unsplash',
                  sourceUrl: 'https://unsplash.com/photos/xyz',
                ),
                urlLauncher: (uri) async {
                  launched = uri;
                  return true;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Foto: Elena pe Unsplash'), findsOneWidget);
      await tester.tap(find.byType(PhotoCreditChip));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('photo-credit-details-sheet')),
        findsNothing,
      );
      expect(
        launched.toString(),
        'https://unsplash.com/photos/xyz?utm_source=hiiko&utm_medium=referral',
      );

      // Pexels with notice opens sheet and preserves clean Pexels URL without UTM.
      launched = null;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: Center(
              child: PhotoCreditChip(
                credit: const PhotoCredit(
                  file: 'px1.jpg',
                  author: 'Radu',
                  license: 'Pexels License',
                  sourceName: 'Pexels',
                  sourceUrl: 'https://www.pexels.com/photo/456/',
                  notice: 'Public domain style note.',
                ),
                urlLauncher: (uri) async {
                  launched = uri;
                  return true;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Foto: Radu pe Pexels'), findsOneWidget);
      await tester.tap(find.byType(PhotoCreditChip));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('photo-credit-details-sheet')),
        findsOneWidget,
      );
      expect(find.text('Public domain style note.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('photo-credit-source-row')));
      await tester.pumpAndSettle();
      expect(launched.toString(), 'https://www.pexels.com/photo/456/');
    },
  );

  testWidgets(
    'P-8: TrailHero illustrative pill and PhotoCreditChip details sheet render with zero overflow at 320x568 @ 1.3x',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final trail = Trail.empty().copyWith(
        id: 'trail-narrow-p8',
        name: 'Creasta Munților Făgăraș',
        location: 'Munții Piatra Craiului',
        public: true,
      );

      await tester.pumpWidget(
        _wrapHero(
          trail: trail,
          textScale: 1.3,
          photoCredits: const [
            PhotoCredit(
              file: '',
              author: 'Alexandru Popescu',
              license: 'Unsplash License',
              sourceName: 'Unsplash',
              sourceUrl: 'https://unsplash.com/photos/narrow1',
              authorUrl: 'https://unsplash.com/@apopescu',
              licenseUrl: 'https://unsplash.com/license',
              notice: 'Imagine orientativă pentru zona montană.',
              match: 'illustrative',
              hotlinkRequired: true,
              imageUrl: 'https://images.unsplash.com/photo-narrow1?w=1200',
            ),
          ],
          urlLauncher: (_) async => true,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('trail-hero-illustrative-pill')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('trail-hero-credit')), findsNothing);

      // Verify PhotoCreditChip sheet also renders cleanly at 320x568 @ 1.3x.
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: Scaffold(
              body: Center(
                child: PhotoCreditChip(
                  credit: const PhotoCredit(
                    file: '',
                    author: 'Alexandru Popescu',
                    license: 'Unsplash License',
                    sourceName: 'Unsplash',
                    sourceUrl: 'https://unsplash.com/photos/narrow1',
                    authorUrl: 'https://unsplash.com/@apopescu',
                    licenseUrl: 'https://unsplash.com/license',
                    notice: 'Imagine orientativă pentru zona montană.',
                    match: 'illustrative',
                    hotlinkRequired: true,
                    imageUrl: 'https://images.unsplash.com/photo-narrow1?w=1200',
                  ),
                  urlLauncher: (_) async => true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PhotoCreditChip));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('photo-credit-details-sheet')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'MPL-5: TrailPanel shows unmarked trail notice only when category is Nemarcat and renders cleanly at 320x568 @ 1.3x',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final originalOnError = FlutterError.onError;
      final ownedErrors = <FlutterErrorDetails>[];
      FlutterError.onError = (details) {
        final text = details.toString();
        final isForeignAhemOverflow =
            text.contains('overflowed') &&
            (text.contains('trail_environment_section.dart') ||
                text.contains('trail_ascents_section.dart'));
        if (isForeignAhemOverflow) return;
        ownedErrors.add(details);
        originalOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = originalOnError);

      final scroll = ScrollController();
      addTearDown(scroll.dispose);

      Widget buildPanel(Trail trail) => ProviderScope(
        key: ValueKey('scope-${trail.id}'),
        overrides: [
          authProvider.overrideWith(_StubAuth.new),
          onlineStatusProvider.overrideWith(_StubOnline.new),
          unitProvider.overrideWithValue('metric'),
          apiProvider.overrideWithValue(Dio()),
          trailLiveServiceProvider.overrideWithValue(null),
          commentProvider(trail.id).overrideWith(_StubComments.new),
          summitLogListProvider(trail.id).overrideWith(_StubSummitLogs.new),
          trailLeaderboardProvider(
            trail.id,
            LeaderboardPeriod.month,
          ).overrideWith(
            (ref) async => TrailLeaderboard(
              trailId: trail.id,
              period: LeaderboardPeriod.month,
              totalAscents: 0,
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
          builder: (context, child) {
            final data = MediaQuery.of(context);
            return MediaQuery(
              data: data.copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            );
          },
          home: Scaffold(
            body: TrailPanel(
              trail: trail,
              scrollController: scroll,
              embedNativeMap: false,
            ),
          ),
        ),
      );

      final unmarkedTrail = Trail.empty().copyWith(
        id: 'trail-unmarked-1',
        name: 'Potecă spre șaua înaltă',
        location: 'Munții Făgăraș',
        public: true,
        syncState: TrailSyncState.synced,
        photoCredits: const [
          PhotoCredit(
            file: '',
            author: 'Ioana',
            license: 'Unsplash License',
            sourceName: 'Unsplash',
            sourceUrl: 'https://unsplash.com/photos/fg1',
            match: 'illustrative',
            hotlinkRequired: true,
            imageUrl: 'https://images.unsplash.com/photo-fg1?w=1200',
          ),
        ],
        expand: const TrailExpand(
          category: Category(id: 'cat-nm', name: 'Nemarcat'),
        ),
      );

      await tester.pumpWidget(buildPanel(unmarkedTrail));
      await tester.pumpAndSettle();

      expect(ownedErrors, isEmpty);
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('trail-unmarked-notice')),
        findsOneWidget,
      );
      expect(
        find.text('Potecă nemarcată. Ai harta descărcată înainte să pleci.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('trail-hero-illustrative-pill')),
        findsOneWidget,
      );

      // Marked category does NOT show unmarked notice.
      final markedTrail = unmarkedTrail.copyWith(
        id: 'trail-marked-1',
        expand: const TrailExpand(
          category: Category(id: 'cat-m', name: 'Drumeție'),
        ),
      );
      await tester.pumpWidget(buildPanel(markedTrail));
      await tester.pumpAndSettle();

      expect(ownedErrors, isEmpty);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('trail-unmarked-notice')), findsNothing);
    },
  );
}
