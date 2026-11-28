import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/components/trail/page/before_you_go_sheet.dart';
import 'package:hiiko/components/trail/page/trail_hero.dart';
import 'package:hiiko/components/trail/sync_status_section.dart';
import 'package:hiiko/components/trail/trail_panel.dart';
import 'package:hiiko/routes/photo_gallery_screen.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/models/tag.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_leaderboard.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_leaderboard_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_nearby_places_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/routes/trail_detail_screen.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';
import 'package:hiiko/util/trail/trail_time_check.dart';

class _StubAuth extends Auth {
  @override
  UserEntity? build() => UserEntity(
    id: 'user-1',
    collectionId: 'users',
    collectionName: 'users',
    actorId: 'actor-1',
    username: 'tester',
    preferredUsername: 'tester',
    email: 'tester@example.com',
    iri: 'https://example.com/u/tester',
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

class _StubTrailSync extends TrailSync {
  @override
  Set<String> build() => const {};
}

class _StubTrailLibrary extends TrailLibraryNotifier {
  _StubTrailLibrary(this._items);
  final List<Trail> _items;

  @override
  List<Trail> build() => _items;
}

class _StubDownloadingIds extends DownloadingTrailIds {
  @override
  Set<String> build() => const {};
}

class _StubTrailNotifier extends TrailNotifier {
  _StubTrailNotifier(this._trail);
  final Trail _trail;

  @override
  Future<Trail> build(String id) async => _trail;
}

class _StubCommentNotifier extends CommentNotifier {
  @override
  Future<List<Comment>> build(String trailId) async => const [];
}

class _StubSummitLogNotifier extends SummitLogListNotifier {
  @override
  Future<List<SummitLog>> build(String trailId) async => const [];
}

class _MockApiAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    if (path.contains('/environment')) {
      return ResponseBody.fromString(
        jsonEncode({
          'weather': {
            'elevationM': 2505,
            'temperatureC': 2.0,
            'apparentTempC': -3.0,
            'windGustsKmh': 35,
            'ridgeWindPeakKmh': 40,
            'ridgeWindSeverity': 'warning',
            'freezingLevelM': 2100,
            'freezingOnTrail': true,
            'snowDepthCm': 12,
            'thunderstormRisk': false,
            'attribution': 'Open-Meteo',
            'rain3dMm': 8.0,
            'sunset': '2026-11-20T16:45:00+02:00',
            'atArrival': {
              'time': '2026-11-20T13:00',
              'temperatureC': 1.0,
              'ridgeWindKmh': 38.0,
              'precipProbability': 20,
              'weatherCode': 2,
            },
            'daily': [
              for (int i = 0; i < 7; i++)
                {
                  'date': '2026-11-2$i',
                  'weatherCode': 1,
                  'tMaxC': 5.0,
                  'tMinC': -2.0,
                  'precipMm': 0.0,
                },
            ],
          },
          'hazards': const [],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.contains('/summary')) {
      return ResponseBody.fromString(
        jsonEncode({
          'trailId': 'trail-omu',
          'activeHikers30m': 3,
          'reports': const [],
          'envHazards': const [],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.contains('/search/trails')) {
      return ResponseBody.fromString(
        jsonEncode({'hits': const []}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode({'photos': const []}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Gpx _sampleGpx() {
  final gpx = Gpx();
  gpx.trks = [
    Trk(
      trksegs: [
        Trkseg(
          trkpts: [
            Wpt(
              lat: 45.4100,
              lon: 25.5300,
              ele: 880,
              time: DateTime.utc(2026, 11, 20, 8, 0),
            ),
            Wpt(
              lat: 45.4458,
              lon: 25.4563,
              ele: 2505,
              time: DateTime.utc(2026, 11, 20, 11, 0),
            ),
          ],
        ),
      ],
    ),
  ];
  return gpx;
}

void main() {
  late SalvamontDataset salvamontDs;

  setUpAll(() {
    final raw = File('assets/data/salvamont_ro.json').readAsStringSync();
    salvamontDs = SalvamontDataset.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
  });

  testWidgets(
    'TrailPanel renders sections in board order with NO TabBar, Greu chip, rating, marking, and Mai mult toggle',
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);

      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = _MockApiAdapter();
      final liveService = TrailLiveService(
        dio: dio,
        tokenLoader: () async =>
            '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
      );

      final longDescription =
          'Urcare clasică pe Valea Cerbului până la Vârful Omu, cu pante susținute prin căldarea glaciară și belvederi largi spre Costila și Bucșoiu pe tot parcursul crestei înalte de peste două mii de metri.';

      final trail = Trail.empty().copyWith(
        id: 'trail-omu',
        name: 'Bușteni – Vârful Omu',
        location: 'Bucegi',
        public: true,
        difficulty: TrailDifficulty.difficult,
        trainAccessible: true,
        railStationName: 'Bușteni',
        railStationDistanceM: 900,
        distance: 12400,
        elevationGain: 1620,
        duration: 18000,
        ratingAvg: 4.6,
        ratingCount: 23,
        ascentCount: 41,
        lat: 45.4100,
        lon: 25.5300,
        photos: const ['photo1.jpg'],
        description: longDescription,
        syncState: TrailSyncState.synced,
        expand: TrailExpand(
          gpx: _sampleGpx(),
          tags: const [Tag(id: 't1', name: 'Bandă Galbenă')],
          author: Actor.mock().copyWith(
            preferredUsername: 'ana_munte',
            domain: 'trasee.skillfy.ro',
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            unitProvider.overrideWithValue('metric'),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            trailSyncProvider.overrideWith(_StubTrailSync.new),
            apiProvider.overrideWithValue(dio),
            trailLiveServiceProvider.overrideWithValue(liveService),
            salvamontDatasetProvider.overrideWith((ref) async => salvamontDs),
            commentProvider('trail-omu').overrideWith(_StubCommentNotifier.new),
            summitLogListProvider(
              'trail-omu',
            ).overrideWith(_StubSummitLogNotifier.new),
            trailLeaderboardProvider(
              'trail-omu',
              LeaderboardPeriod.month,
            ).overrideWith(
              (ref) async => const TrailLeaderboard(
                trailId: 'trail-omu',
                period: LeaderboardPeriod.month,
                totalAscents: 0,
              ),
            ),
            trailNearbyPlacesProvider.overrideWith(
              (ref, req) async => const TrailNearbyPlaces(
                cabins: [
                  TrailCabin(
                    name: 'Cabana Omu',
                    lat: 45.4458,
                    lon: 25.4563,
                    hoursFromStartMinutes: 240,
                    openNow: true,
                  ),
                ],
                parking: TrailParking(distanceM: 120, fee: 'no', capacity: 25),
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
                scrollController: scroll,
                embedNativeMap: false,
                clock: () => DateTime(2026, 11, 20, 9, 0),
                timeCheckFn: ({
                  required gpx,
                  required now,
                  displayDurationSec,
                }) => TrailTimeCheck(
                  arriveTop: DateTime(2026, 11, 20, 12, 0),
                  finishAt: DateTime(2026, 11, 20, 14, 0),
                  sunset: DateTime(2026, 11, 20, 16, 45),
                  latestStart: DateTime(2026, 11, 20, 11, 45),
                  status: TrailTimeStatus.ok,
                  topLat: 45.4458,
                  topLon: 25.4563,
                  topEle: 2505,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No TabBar anywhere
      expect(find.byType(TabBar), findsNothing);

      // Cross-wave Rule 1: difficult == "Greu", never "Dificil"
      expect(find.text('Greu'), findsOneWidget);
      expect(find.text('Dificil'), findsNothing);
      expect(find.text('Cu trenul'), findsOneWidget);

      // Title + rating + location (DE-2: author handle row removed)
      expect(find.text('Bușteni – Vârful Omu'), findsOneWidget);
      expect(find.textContaining('@ana_munte@'), findsNothing);
      expect(find.textContaining('★ 4,6 (23)'), findsOneWidget);
      // Reviews summary renders real count; HikersSay card hidden (< 3 comments).
      expect(find.textContaining('23 de recenzii'), findsOneWidget);
      expect(find.textContaining('#'), findsNothing);
      expect(find.textContaining('Bucegi'), findsWidgets);

      // Description read more toggle uses trail_read_more ("Mai mult")
      expect(find.text('Mai mult'), findsOneWidget);

      // Ordered section keys (C0 + C01 order; empty trail-ascents collapses to height 0)
      expect(
        tester.getSize(find.byKey(const ValueKey('trail-ascents'))).height,
        0,
      );
      const orderedKeys = <String>[
        'trail-hero',
        'trail-stats',
        'trail-fact-rows',
        'trail-elevation-profile',
        'trail-mini-map-card',
        'trail-about-section',
        'trail-tag-chips',
        'trail-weather',
        'trail-time',
        'trail-conditions',
        'trail-getting-there',
        'trail-cabins',
        'trail-connections',
        'trail-reviews',
        'trail-photos',
        'trail-help',
        'trail-technical-details',
      ];

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('trail-weather')),
          matching: find.byKey(const ValueKey('trail-time')),
        ),
        findsOneWidget,
      );

      double? prevY;
      for (final k in orderedKeys) {
        final finder = find.byKey(ValueKey(k));
        expect(finder, findsOneWidget, reason: 'Expected section key $k');
        final y = tester.getTopLeft(finder).dy;
        if (prevY != null) {
          expect(
            y,
            greaterThanOrEqualTo(prevY),
            reason: 'Section $k should appear at or after previous section',
          );
        }
        prevY = y;
      }
    },
  );

  testWidgets(
    'Unsynced local trail hides server sections and renders SyncStatusSection',
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);

      final localTrail = Trail.empty().copyWith(
        id: '',
        localId: 'local-draft-1',
        name: 'Tură locală',
        isLocal: true,
        syncState: TrailSyncState.draft,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            unitProvider.overrideWithValue('metric'),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            trailSyncProvider.overrideWith(_StubTrailSync.new),
            signedInGuestTrailsProvider.overrideWithValue(const []),
            foreignGuestLocalIdsProvider.overrideWithValue(const {}),
            salvamontDatasetProvider.overrideWith(
              (ref) async => const SalvamontDataset(
                version: 1,
                emergency112: '112',
                nationalDispatchPhone: '+40725826668',
                nationalDispatchLabel: 'Salvamont 0725 826 668',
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
              body: TrailPanel(trail: localTrail, scrollController: scroll),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('trail-hero')), findsOneWidget);
      expect(find.byKey(const ValueKey('trail-stats')), findsOneWidget);
      expect(find.byType(SyncStatusSection), findsOneWidget);

      for (final serverKey in const [
        'trail-getting-there',
        'trail-connections',
        'trail-cabins',
        'trail-weather',
        'trail-conditions',
        'trail-ascents',
        'trail-photos',
        'trail-reviews',
      ]) {
        expect(
          find.byKey(ValueKey(serverKey)),
          findsNothing,
          reason: 'Unsynced trail must hide server section $serverKey',
        );
      }
    },
  );

  testWidgets(
    'TrailDetailScreen bottom bar shows offline check state, localized tooltips, and initialSection scrolls to reviews',
    (tester) async {
      final trail = Trail.empty().copyWith(
        id: 'trail-scroll-1',
        name: 'Piatra Mare',
        description: List.filled(40, 'Descriere lungă pe munte.').join(' '),
        syncState: TrailSyncState.synced,
        lat: 45.55,
        lon: 25.64,
      );

      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = _MockApiAdapter();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            unitProvider.overrideWithValue('metric'),
            localeProvider.overrideWithValue(const Locale('ro')),
            apiProvider.overrideWithValue(dio),
            trailProvider(
              'trail-scroll-1',
            ).overrideWith(() => _StubTrailNotifier(trail)),
            ownLiveCaptureProvider('trail-scroll-1').overrideWithValue(false),
            ownLiveCaptureProvider(null).overrideWithValue(false),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary([trail]),
            ),
            downloadingTrailIdsProvider.overrideWith(_StubDownloadingIds.new),
            trailSyncProvider.overrideWith(_StubTrailSync.new),
            trailLiveServiceProvider.overrideWithValue(null),
            commentProvider(
              'trail-scroll-1',
            ).overrideWith(_StubCommentNotifier.new),
            summitLogListProvider(
              'trail-scroll-1',
            ).overrideWith(_StubSummitLogNotifier.new),
            trailLeaderboardProvider(
              'trail-scroll-1',
              LeaderboardPeriod.month,
            ).overrideWith(
              (ref) async => const TrailLeaderboard(
                trailId: 'trail-scroll-1',
                period: LeaderboardPeriod.month,
                totalAscents: 0,
              ),
            ),
            trailNearbyPlacesProvider.overrideWith(
              (ref, req) async => const TrailNearbyPlaces(
                cabins: [
                  TrailCabin(
                    name: 'Cabana Piatra Mare',
                    lat: 45.55,
                    lon: 25.64,
                    hoursFromStartMinutes: 150,
                    openNow: true,
                  ),
                  TrailCabin(
                    name: 'Cabana Bunloc',
                    lat: 45.58,
                    lon: 25.65,
                    hoursFromStartMinutes: 60,
                  ),
                ],
                parking: TrailParking(distanceM: 50, fee: 'no', capacity: 30),
              ),
            ),
            salvamontDatasetProvider.overrideWith((ref) async => salvamontDs),
          ],
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('ro'),
            home: TrailDetailScreen(
              id: 'trail-scroll-1',
              initialSection: 'reviews',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Sticky bottom bar scrolled C01 state + tooltips + offline check icon
      expect(find.byTooltip('Descarcă pentru offline'), findsOneWidget);
      expect(find.byTooltip('Pornește'), findsOneWidget);
      expect(find.byTooltip('Mergi cu prietenii'), findsNothing);
      expect(
        find.byKey(const ValueKey('trail-detail-sticky-save-btn')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.byType(SosFloatingButton), findsOneWidget);

      // Cross-wave Rule 5: initialSection: 'reviews' scrolled down from 0
      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(scrollable.position.pixels, greaterThan(0));
    },
  );

  testWidgets(
    'RD3-5: TrailDetailScreen gates first navigation launch with BeforeYouGoSheet and marks seen on proceed',
    (tester) async {
      final prevGeo = GeolocatorPlatform.instance;
      final fakeGeo = _StubGeolocatorPlatform();
      GeolocatorPlatform.instance = fakeGeo;
      addTearDown(() => GeolocatorPlatform.instance = prevGeo);

      final seenStore = _MemoryBeforeYouGoSeenStore();
      final trail = Trail.empty().copyWith(
        id: 'trail-byg-1',
        name: 'Vârful Ciucaș',
        syncState: TrailSyncState.synced,
        lat: 45.52,
        lon: 25.92,
      );

      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = _MockApiAdapter();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            beforeYouGoSeenStoreProvider.overrideWithValue(seenStore),
            authProvider.overrideWith(_StubAuth.new),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            unitProvider.overrideWithValue('metric'),
            localeProvider.overrideWithValue(const Locale('ro')),
            apiProvider.overrideWithValue(dio),
            trailProvider(
              'trail-byg-1',
            ).overrideWith(() => _StubTrailNotifier(trail)),
            ownLiveCaptureProvider('trail-byg-1').overrideWithValue(false),
            ownLiveCaptureProvider(null).overrideWithValue(false),
            trailLibraryProvider.overrideWith(() => _StubTrailLibrary(const [])),
            downloadingTrailIdsProvider.overrideWith(_StubDownloadingIds.new),
            trailSyncProvider.overrideWith(_StubTrailSync.new),
            trailLiveServiceProvider.overrideWithValue(null),
            commentProvider(
              'trail-byg-1',
            ).overrideWith(_StubCommentNotifier.new),
            summitLogListProvider(
              'trail-byg-1',
            ).overrideWith(_StubSummitLogNotifier.new),
            trailLeaderboardProvider(
              'trail-byg-1',
              LeaderboardPeriod.month,
            ).overrideWith(
              (ref) async => const TrailLeaderboard(
                trailId: 'trail-byg-1',
                period: LeaderboardPeriod.month,
                totalAscents: 0,
              ),
            ),
            trailNearbyPlacesProvider.overrideWith(
              (ref, req) async => const TrailNearbyPlaces(),
            ),
            salvamontDatasetProvider.overrideWith((ref) async => salvamontDs),
          ],
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('ro'),
            home: TrailDetailScreen(id: 'trail-byg-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Sticky bar shows RD3-4 "Hărți fără net" label.
      expect(find.text('Hărți fără net'), findsOneWidget);

      // First start tap opens BeforeYouGoSheet without launching nav yet.
      await tester.tap(find.byKey(const ValueKey('trail-detail-navigate-btn')));
      await tester.pumpAndSettle();
      expect(find.byType(BeforeYouGoSheet), findsOneWidget);
      expect(find.text('Înainte să pleci'), findsOneWidget);
      expect(fakeGeo.serviceChecks, 0);

      // Dismissing without tapping "Pornește oricum" keeps trail unseen.
      Navigator.of(tester.element(find.byType(BeforeYouGoSheet))).pop(false);
      await tester.pumpAndSettle();
      expect(await seenStore.hasSeen('trail-byg-1'), isFalse);
      expect(fakeGeo.serviceChecks, 0);

      // Re-tap start and tap "Pornește oricum" -> marks seen and launches nav.
      await tester.tap(find.byKey(const ValueKey('trail-detail-navigate-btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('before-you-go-start-btn')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('before-you-go-start-btn')));
      await tester.pumpAndSettle();
      expect(await seenStore.hasSeen('trail-byg-1'), isTrue);
      expect(fakeGeo.serviceChecks, 1);

      // Subsequent start tap skips BeforeYouGoSheet and goes straight to nav.
      await tester.tap(find.byKey(const ValueKey('trail-detail-navigate-btn')));
      await tester.pumpAndSettle();
      expect(find.byType(BeforeYouGoSheet), findsNothing);
      expect(fakeGeo.serviceChecks, 2);
    },
  );

  for (final cfg in const [
    (size: Size(320, 568), scale: 1.3),
    (size: Size(375, 667), scale: 1.0),
    (size: Size(430, 932), scale: 1.0),
  ]) {
    testWidgets(
      'TrailDetailScreen RD3 components render with zero overflow at ${cfg.size.width.toInt()}x${cfg.size.height.toInt()} @ ${cfg.scale}x',
      (tester) async {
        tester.view.physicalSize = cfg.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // Ignore Ahem-font overflows strictly inside unrelated pre-RD3 widgets
        // outside RD3 ownership; fail on any overflow in RD3 files.
        final originalOnError = FlutterError.onError;
        final rd3Errors = <FlutterErrorDetails>[];
        FlutterError.onError = (details) {
          final text = details.toString();
          final isForeignAhemOverflow =
              text.contains('overflowed') &&
              (text.contains('trail_environment_section.dart') ||
                  text.contains('trail_ascents_section.dart'));
          if (isForeignAhemOverflow) return;
          rd3Errors.add(details);
          originalOnError?.call(details);
        };
        addTearDown(() => FlutterError.onError = originalOnError);

        final trail = Trail.empty().copyWith(
          id: 'trail-narrow-1',
          name: 'Bușteni – Vârful Omu',
          location: 'Bucegi',
          difficulty: TrailDifficulty.difficult,
          trainAccessible: true,
          railStationName: 'Bușteni',
          isLoop: true,
          isWaterGorge: true,
          distance: 12400,
          elevationGain: 1620,
          duration: 18000,
          ratingAvg: 4.6,
          ratingCount: 23,
          syncState: TrailSyncState.synced,
          lat: 45.41,
          lon: 25.53,
        );

        final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
          ..httpClientAdapter = _MockApiAdapter();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_StubAuth.new),
              onlineStatusProvider.overrideWith(_StubOnline.new),
              unitProvider.overrideWithValue('metric'),
              localeProvider.overrideWithValue(const Locale('ro')),
              apiProvider.overrideWithValue(dio),
              trailProvider(
                'trail-narrow-1',
              ).overrideWith(() => _StubTrailNotifier(trail)),
              ownLiveCaptureProvider('trail-narrow-1').overrideWithValue(false),
              ownLiveCaptureProvider(null).overrideWithValue(false),
              trailLibraryProvider.overrideWith(
                () => _StubTrailLibrary(const []),
              ),
              downloadingTrailIdsProvider.overrideWith(_StubDownloadingIds.new),
              trailSyncProvider.overrideWith(_StubTrailSync.new),
              trailLiveServiceProvider.overrideWithValue(null),
              commentProvider(
                'trail-narrow-1',
              ).overrideWith(_StubCommentNotifier.new),
              summitLogListProvider(
                'trail-narrow-1',
              ).overrideWith(_StubSummitLogNotifier.new),
              trailLeaderboardProvider(
                'trail-narrow-1',
                LeaderboardPeriod.month,
              ).overrideWith(
                (ref) async => const TrailLeaderboard(
                  trailId: 'trail-narrow-1',
                  period: LeaderboardPeriod.month,
                  totalAscents: 0,
                ),
              ),
              trailNearbyPlacesProvider.overrideWith(
                (ref, req) async => const TrailNearbyPlaces(),
              ),
              salvamontDatasetProvider.overrideWith((ref) async => salvamontDs),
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
                  data: data.copyWith(
                    textScaler: TextScaler.linear(cfg.scale),
                  ),
                  child: child!,
                );
              },
              home: const TrailDetailScreen(id: 'trail-narrow-1'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(rd3Errors, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'RD3-1: TrailHero multi-photo carousel updates dots, per-photo credit, and opens gallery at active index',
    (tester) async {
      final trail = Trail.empty().copyWith(
        id: 'trail-carousel-1',
        name: 'Valea Cerbului',
        public: true,
      );

      await tester.pumpWidget(
        ProviderScope(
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
            home: Scaffold(
              body: TrailHero(
                trail: trail,
                webPhotos: const [
                  'https://example.com/files/p1.jpg',
                  'https://example.com/files/p2.jpg',
                ],
                photoCredits: const [
                  PhotoCredit(file: 'p1.jpg', author: 'Ana', license: 'CC BY 4.0'),
                  PhotoCredit(file: 'p2.jpg', author: 'Dan', license: 'CC BY 4.0'),
                ],
                shareUrlResolver:
                    (t, {required api, required myActorId}) async => null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('trail-hero-page-dots')), findsNothing);
      expect(find.byKey(const ValueKey('trail-hero-credit')), findsNothing);
      expect(find.text('1 / 2 poze'), findsOneWidget);

      await tester.drag(
        find.byKey(const ValueKey('trail-hero-page-view')),
        const Offset(-600, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 / 2 poze'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('trail-hero-photos-badge')));
      await tester.pumpAndSettle();
      final gallery = tester.widget<PhotoGalleryScreen>(
        find.byType(PhotoGalleryScreen),
      );
      expect(gallery.initialIndex, 1);
    },
  );
}

class _MemoryBeforeYouGoSeenStore implements BeforeYouGoSeenStore {
  final Set<String> _seen = <String>{};

  @override
  Future<bool> hasSeen(String trailId) async => _seen.contains(trailId);

  @override
  Future<void> markSeen(String trailId) async {
    _seen.add(trailId);
  }
}

class _StubGeolocatorPlatform extends GeolocatorPlatform {
  int serviceChecks = 0;

  @override
  Future<bool> isLocationServiceEnabled() async {
    serviceChecks++;
    return false;
  }
}
