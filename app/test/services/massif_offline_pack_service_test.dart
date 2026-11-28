import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/components/trail/page/trail_getting_there_card.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/saved/favorite_trails_provider.dart';
import 'package:hiiko/provider/trail/trail_download_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/routes/saved_screen.dart';
import 'package:hiiko/services/massif_offline_pack_service.dart';
import 'package:hiiko/services/trail_download_service.dart';
import 'package:hiiko/services/trail_highlights_repository.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/local/id.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class _FakeTrailDownloadService implements TrailDownloadService {
  _FakeTrailDownloadService({this.perTrailDelay = Duration.zero});

  final Duration perTrailDelay;
  final List<String> downloadedIds = <String>[];
  final List<Trail> downloadedTrails = <Trail>[];
  final List<bool> includePhotosCalls = <bool>[];
  int activeCount = 0;
  int maxObservedConcurrency = 0;

  @override
  Future<void> downloadTrail(
    Trail trail, {
    CancelToken? cancelToken,
    void Function(int done, int total)? onProgress,
    List<Subcategory> subcategories = const [],
    String? savedByUserId,
    bool includePhotos = true,
  }) async {
    downloadedTrails.add(trail);
    includePhotosCalls.add(includePhotos);
    if (cancelToken?.isCancelled ?? false) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: '/trails/${trail.id}'),
        reason: 'cancelled',
      );
    }
    activeCount++;
    if (activeCount > maxObservedConcurrency) {
      maxObservedConcurrency = activeCount;
    }
    try {
      onProgress?.call(500, 1000);
      if (perTrailDelay > Duration.zero) {
        await Future<void>.delayed(perTrailDelay);
      }
      if (cancelToken?.isCancelled ?? false) {
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(path: '/trails/${trail.id}'),
          reason: 'cancelled',
        );
      }
      downloadedIds.add(trail.id);
      onProgress?.call(1000, 1000);
    } finally {
      activeCount--;
    }
  }
}

class _MemoryPrefsStore extends SmartOutdoorPrefsStore {
  _MemoryPrefsStore(this._prefs);
  SmartOutdoorPrefs _prefs;

  SmartOutdoorPrefs get current => _prefs;

  @override
  Future<SmartOutdoorPrefs> load() async => _prefs;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    _prefs = prefs;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    final next = transform(_prefs);
    await save(next);
    return next;
  }
}

class _StubAuth extends Auth {
  @override
  UserEntity? build() => UserEntity(
    id: 'u-1',
    collectionId: 'users',
    collectionName: 'users',
    actorId: 'actor-1',
    username: 'drumeț',
    preferredUsername: 'drumeț',
    email: 'drumet@example.ro',
    iri: 'https://trasee.skillfy.ro/u/drumet',
    serverUrl: 'https://trasee.skillfy.ro',
    created: DateTime(2026),
    updated: DateTime(2026),
  );
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubLibrary extends TrailLibraryNotifier {
  _StubLibrary(this._items);
  final List<Trail> _items;
  @override
  List<Trail> build() => _items;
}

class _CountingRegionListNotifier extends RegionListNotifier {
  _CountingRegionListNotifier(this._regions);
  final List<RegionEntity> _regions;
  int buildCount = 0;

  @override
  List<RegionEntity> build() {
    buildCount++;
    return _regions;
  }
}

class _FakeTrailHighlightsRepository extends TrailHighlightsRepository {
  _FakeTrailHighlightsRepository({
    this.failingTrailIds = const {},
    this.perTrailDelay = Duration.zero,
    this.onFetch,
  }) : super(dio: Dio(BaseOptions(baseUrl: 'https://example.com/api/v1')));

  final Set<String> failingTrailIds;
  final Duration perTrailDelay;
  final void Function(String trailId)? onFetch;
  final List<String> fetchedTrailIds = <String>[];

  @override
  Future<TrailHighlightsResponse> fetchHighlights(String trailId) async {
    fetchedTrailIds.add(trailId);
    onFetch?.call(trailId);
    if (perTrailDelay > Duration.zero) {
      await Future<void>.delayed(perTrailDelay);
    }
    if (failingTrailIds.contains(trailId)) {
      throw DioException.connectionError(
        requestOptions: RequestOptions(path: '/live/trail/$trailId/highlights'),
        reason: 'simulated network failure',
      );
    }
    return TrailHighlightsResponse(
      trailId: trailId,
      highlights: const [],
      trailViewCount: 0,
    );
  }
}

class _SwitchableHighlightsAdapter implements HttpClientAdapter {
  bool offline = false;
  int requestCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestCount++;
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'device offline',
      );
    }
    return ResponseBody.fromString(
      jsonEncode({
        'trailViewCount': 1,
        'highlights': [
          {
            'id': 'hl-bucegi-1',
            'trailId': 'bucegi-srv-1',
            'kind': 'point',
            'category': 'spring',
            'title': 'Izvorul Rece',
            'description': 'Apă rece potabilă tot anul.',
            'lat': 45.44,
            'lon': 25.46,
            'ele': 1620.0,
            'alongTrackStartM': 2400.0,
            'alongTrackEndM': 2400.0,
            'upvotes': 5,
            'reportCount': 0,
            'gpsVerified': true,
            'privateLandWarning': false,
            'tips': const [],
          },
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

List<Trail> _buildBucegiAndOtherTrails() {
  final now = DateTime.utc(2026, 11, 24);
  return <Trail>[
    for (var i = 0; i < 12; i++)
      Trail(
        id: 'bucegi-$i',
        name: 'Traseu Bucegi $i',
        location: 'Bucegi',
        lat: 45.44 + (i * 0.002),
        lon: 25.46 + (i * 0.002),
        minLat: 45.40,
        maxLat: 45.48,
        minLon: 25.42,
        maxLon: 25.52,
        distance: 10000,
        photos: const ['p1.jpg'],
        created: now,
        updated: now,
      ),
    for (var j = 0; j < 3; j++)
      Trail(
        id: 'retezat-$j',
        name: 'Traseu Retezat $j',
        location: 'Retezat',
        lat: 45.36,
        lon: 22.89,
        minLat: 45.30,
        maxLat: 45.40,
        minLon: 22.80,
        maxLon: 22.95,
        distance: 12000,
        created: now,
        updated: now,
      ),
  ];
}

RegionEntity _bucegiRegion() {
  return RegionEntity(
    path: 'europe.romania.muntenia',
    id: 'ro-muntenia',
    name: 'Muntenia',
    minLon: 25.0,
    minLat: 45.0,
    maxLon: 26.0,
    maxLat: 45.8,
    version: '2026-11',
    vectorUrl: '/api/v1/regions/ro-muntenia/download',
    vectorSize: 40 * 1024 * 1024, // 40 MiB
    demUrl: '/api/v1/regions/ro-muntenia/download-dem',
    demSize: 25 * 1024 * 1024, // 25 MiB
    catalogStatus: CatalogStatus.ready,
  );
}

void main() {
  group('MassifOfflinePackService — CI-11 estimate & 15% disk space guard', () {
    test('estimateMassifPack computes deterministic trailCount=12 and bytes with 1.15x disk space check', () {
      final bucegi = kDefaultRomanianMassifs.firstWhere((m) => m.id == 'bucegi');
      final trails = _buildBucegiAndOtherTrails();
      final region = _bucegiRegion();
      final fakeTrailDownloader = _FakeTrailDownloadService();

      final service = MassifOfflinePackService(
        trailDownloadService: fakeTrailDownloader,
        queryFreeDiskBytes: () async => 200 * 1024 * 1024,
      );

      final estimate = service.estimateMassifPack(
        massif: bucegi,
        trails: trails,
        regions: [region],
      );
      final estimateRepeat = service.estimateMassifPack(
        massif: bucegi,
        trails: trails,
        regions: [region],
      );

      expect(estimate.massifName, 'Bucegi');
      expect(estimate.trailCount, 12);
      expect(estimate.estimatedTileBytes, 40 * 1024 * 1024);
      expect(estimate.estimatedDemBytes, 25 * 1024 * 1024);
      expect(estimate.estimatedGpxBytes, greaterThan(0));
      expect(
        estimate.totalEstimatedBytes,
        estimate.estimatedTileBytes +
            estimate.estimatedDemBytes +
            estimate.estimatedGpxBytes,
      );
      expect(estimateRepeat.totalEstimatedBytes, estimate.totalEstimatedBytes);

      final exactThreshold = (estimate.totalEstimatedBytes * 1.15).ceil();
      expect(
        MassifOfflinePackService.hasEnoughMassifDiskSpace(
          freeBytes: exactThreshold,
          totalEstimatedBytes: estimate.totalEstimatedBytes,
        ),
        isTrue,
      );
      expect(
        MassifOfflinePackService.hasEnoughMassifDiskSpace(
          freeBytes: exactThreshold - 1,
          totalEstimatedBytes: estimate.totalEstimatedBytes,
        ),
        isFalse,
      );
      expect(
        MassifOfflinePackService.hasEnoughMassifDiskSpace(
          freeBytes: null,
          totalEstimatedBytes: estimate.totalEstimatedBytes,
        ),
        isFalse,
      );
    });

    test('refuses download in Romanian before downloading a single byte when free disk < estimated * 1.15', () async {
      final bucegi = kDefaultRomanianMassifs.firstWhere((m) => m.id == 'bucegi');
      final trails = _buildBucegiAndOtherTrails();
      final region = _bucegiRegion();
      final fakeTrailDownloader = _FakeTrailDownloadService();
      var regionDownloadCalls = 0;

      final probeService = MassifOfflinePackService(
        trailDownloadService: fakeTrailDownloader,
      );
      final est = probeService.estimateMassifPack(
        massif: bucegi,
        trails: trails,
        regions: [region],
      );

      // Provide only 1.05x space (< required 1.15x safety margin)
      final tightFreeBytes = (est.totalEstimatedBytes * 1.05).floor();
      final service = MassifOfflinePackService(
        trailDownloadService: fakeTrailDownloader,
        queryFreeDiskBytes: () async => tightFreeBytes,
        downloadRegionVector: (_, {onProgress, cancelToken}) async =>
            regionDownloadCalls++,
        downloadRegionDem: (_, {onProgress, cancelToken}) async =>
            regionDownloadCalls++,
      );

      await expectLater(
        service
            .downloadMassifPack(
              massif: bucegi,
              trails: trails,
              regions: [region],
            )
            .toList(),
        throwsA(
          isA<InsufficientMassifDiskSpaceException>().having(
            (e) => e.message,
            'Romanian low-space message',
            contains('Nu e destul spațiu liber'),
          ),
        ),
      );

      expect(fakeTrailDownloader.downloadedIds, isEmpty);
      expect(regionDownloadCalls, 0);
    });

    test('streams MassifDownloadProgress and honors CancelToken cancellation', () async {
      final bucegi = kDefaultRomanianMassifs.firstWhere((m) => m.id == 'bucegi');
      final trails = _buildBucegiAndOtherTrails();
      final fakeTrailDownloader = _FakeTrailDownloadService(
        perTrailDelay: const Duration(milliseconds: 15),
      );
      final cancelToken = CancelToken();

      final service = MassifOfflinePackService(
        trailDownloadService: fakeTrailDownloader,
        queryFreeDiskBytes: () async => 2 * 1024 * 1024 * 1024, // 2 GiB
      );

      final events = <MassifDownloadProgress>[];
      final sub = service
          .downloadMassifPack(
            massif: bucegi,
            trails: trails,
            cancelToken: cancelToken,
          )
          .listen((event) {
            events.add(event);
            if (event.completedTrails >= 3 && !cancelToken.isCancelled) {
              cancelToken.cancel('user cancelled');
            }
          });

      await sub.asFuture<void>().catchError((_) {});
      expect(events, isNotEmpty);
      expect(fakeTrailDownloader.downloadedIds.length, lessThan(12));
    });

    test('M1-13: emits monotonic fractional progress during a single archive download', () async {
      final bucegi = kDefaultRomanianMassifs.firstWhere((m) => m.id == 'bucegi');
      final region = _bucegiRegion();
      final fakeTrailDownloader = _FakeTrailDownloadService();

      final service = MassifOfflinePackService(
        trailDownloadService: fakeTrailDownloader,
        queryFreeDiskBytes: () async => 2 * 1024 * 1024 * 1024,
        defaultProfile: const OfflineDownloadProfile(
          includeDem: false,
          includePhotos: false,
          includeHighlights: false,
        ),
        downloadRegionVector: (path, {onProgress, cancelToken}) async {
          for (final received in const [10, 35, 70, 100]) {
            await Future<void>.delayed(const Duration(milliseconds: 5));
            onProgress?.call(received, 100);
          }
        },
      );

      final events = await service
          .downloadMassifPack(
            massif: bucegi,
            trails: const [],
            regions: [region],
          )
          .toList();

      // Must emit intermediate fractional progress during the single archive.
      final fractionalEvents = events
          .where((e) => !e.isCompleted && e.fraction > 0.0 && e.fraction < 1.0)
          .toList();
      expect(fractionalEvents.length, greaterThanOrEqualTo(3));

      // Monotonic bytesDone and fraction across the entire stream.
      for (var i = 1; i < events.length; i++) {
        expect(
          events[i].bytesDone,
          greaterThanOrEqualTo(events[i - 1].bytesDone),
        );
        expect(
          events[i].fraction,
          greaterThanOrEqualTo(events[i - 1].fraction),
        );
      }
      expect(events.last.isCompleted, isTrue);
      expect(events.last.fraction, 1.0);
    });

    test('M1-13: cancelling mid-archive stops within one progress tick', () async {
      final bucegi = kDefaultRomanianMassifs.firstWhere((m) => m.id == 'bucegi');
      final trails = _buildBucegiAndOtherTrails().take(2).toList();
      final region = _bucegiRegion();
      final fakeTrailDownloader = _FakeTrailDownloadService();
      final cancelToken = CancelToken();
      var ticksExecuted = 0;
      var demStarted = false;

      final service = MassifOfflinePackService(
        trailDownloadService: fakeTrailDownloader,
        queryFreeDiskBytes: () async => 2 * 1024 * 1024 * 1024,
        downloadRegionVector: (path, {onProgress, cancelToken}) async {
          expect(cancelToken, isNotNull);
          for (var i = 1; i <= 10; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            if (cancelToken?.isCancelled ?? false) {
              throw DioException.requestCancelled(
                requestOptions: RequestOptions(path: '/regions/$path/download'),
                reason: 'cancelled',
              );
            }
            ticksExecuted++;
            onProgress?.call(i * 10, 100);
          }
        },
        downloadRegionDem: (path, {onProgress, cancelToken}) async {
          demStarted = true;
        },
      );

      final events = <MassifDownloadProgress>[];
      var ticksAtCancel = -1;
      await for (final event in service.downloadMassifPack(
        massif: bucegi,
        trails: trails,
        regions: [region],
        cancelToken: cancelToken,
      )) {
        events.add(event);
        if (event.bytesDone > 0 && !cancelToken.isCancelled) {
          ticksAtCancel = ticksExecuted;
          cancelToken.cancel('user cancelled mid-archive');
        }
      }

      expect(ticksAtCancel, greaterThan(0), reason: 'must receive a mid-archive progress tick to cancel on');
      expect(ticksExecuted - ticksAtCancel, lessThanOrEqualTo(1));
      expect(demStarted, isFalse);
      expect(fakeTrailDownloader.downloadedIds, isEmpty);
      expect(events.last.isCancelled, isTrue);
      expect(events.last.isCompleted, isFalse);
    });
  });

  group('MassifOfflinePackService — DI-12 Wi-Fi Auto-Download Saved', () {
    test('skips download completely on cellular (ConnectivityResult.mobile) and caps Wi-Fi concurrency to 3', () async {
      final allSaved = _buildBucegiAndOtherTrails().take(6).toList();
      final alreadyOffline = <String>{allSaved.first.id}; // 1 offline, 5 missing

      final cellularDownloader = _FakeTrailDownloadService(
        perTrailDelay: const Duration(milliseconds: 20),
      );
      final cellularService = MassifOfflinePackService(
        trailDownloadService: cellularDownloader,
        detectTransport: () async => NetworkTransportKind.cellular,
      );

      final cellularResult = await cellularService.syncSavedTrailsOnWifi(
        prefs: const SmartOutdoorPrefs(wifiAutoDownloadSaved: true),
        savedTrails: allSaved,
        downloadedTrailIds: alreadyOffline,
      );

      expect(cellularResult.status, WifiSavedSyncStatus.skippedCellular);
      expect(cellularResult.queuedCount, 0);
      expect(cellularDownloader.downloadedIds, isEmpty);

      // Now on Wi-Fi: queues the 5 missing saved trails with max 3 concurrent
      final wifiDownloader = _FakeTrailDownloadService(
        perTrailDelay: const Duration(milliseconds: 25),
      );
      final wifiService = MassifOfflinePackService(
        trailDownloadService: wifiDownloader,
        detectTransport: () async => NetworkTransportKind.wifi,
      );

      final wifiResult = await wifiService.syncSavedTrailsOnWifi(
        prefs: const SmartOutdoorPrefs(wifiAutoDownloadSaved: true),
        savedTrails: allSaved,
        downloadedTrailIds: alreadyOffline,
      );

      expect(wifiResult.status, WifiSavedSyncStatus.synced);
      expect(wifiResult.queuedCount, 5);
      expect(wifiDownloader.downloadedIds, hasLength(5));
      expect(wifiDownloader.downloadedIds, isNot(contains(allSaved.first.id)));
      expect(wifiDownloader.maxObservedConcurrency, lessThanOrEqualTo(3));
      expect(wifiDownloader.maxObservedConcurrency, greaterThanOrEqualTo(2));
    });
  });

  group('I3-4 UI integrations (SavedScreen toggle & TrailGettingThereCard massif badge)', () {
    testWidgets('SavedScreen Favorites tab renders wifiAutoDownloadSavedToggle and persists via SmartOutdoorPrefsStore', (tester) async {
      final store = _MemoryPrefsStore(const SmartOutdoorPrefs(wifiAutoDownloadSaved: false));
      var wifiSyncTriggered = 0;

      final fav = TrailSearchResult.mock().copyWith(
        id: 'fav-bucegi-1',
        name: 'Jepii Mici',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            unitProvider.overrideWithValue('metric'),
            trailLibraryProvider.overrideWith(() => _StubLibrary(const [])),
            downloadedTrailIdsProvider.overrideWithValue(const <String>{}),
            favoriteTrailsProvider.overrideWith((ref) async => [fav]),
            smartOutdoorPrefsStoreProvider.overrideWithValue(store),
            wifiSavedAutoSyncRunnerProvider.overrideWithValue((ref) async {
              wifiSyncTriggered++;
            }),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: const Scaffold(body: SavedScreen(initialTab: 'favorites')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Descarcă automat Favorite pe Wi-Fi'), findsOneWidget);
      final toggleFinder = find.byKey(const ValueKey('wifi-auto-download-saved-toggle'));
      expect(toggleFinder, findsOneWidget);

      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();

      expect(store.current.wifiAutoDownloadSaved, isTrue);
      expect(wifiSyncTriggered, greaterThanOrEqualTo(1));
    });

    testWidgets('TrailGettingThereCard displays resolved massif name and offline pack download action', (tester) async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'));
      final now = DateTime.utc(2026, 11, 24);
      final trail = Trail(
        id: 'trail-bucegi-1',
        name: 'Cabană Babele – Vârful Omu',
        location: 'Bucegi',
        lat: 45.445,
        lon: 25.456,
        created: now,
        updated: now,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(dio)],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: TrailGettingThereCard(
                trail: trail,
                parking: const TrailParking(distanceM: 50, fee: 'no'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Bucegi'), findsWidgets);
      expect(find.byKey(const ValueKey('trail-massif-pack-btn')), findsOneWidget);
    });

    testWidgets('M1-13: TrailGettingThereCard invalidates regionListNotifierProvider after pack completion', (tester) async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'));
      final now = DateTime.utc(2026, 11, 24);
      final trail = Trail(
        id: 'trail-bucegi-1',
        name: 'Cabană Babele – Vârful Omu',
        location: 'Bucegi',
        lat: 45.445,
        lon: 25.456,
        created: now,
        updated: now,
      );
      final regionNotifier = _CountingRegionListNotifier(const []);
      final fakeTrailDownloader = _FakeTrailDownloadService();
      final fakeHighlightsRepo = _FakeTrailHighlightsRepository();
      final prefsStore = _MemoryPrefsStore(const SmartOutdoorPrefs());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiProvider.overrideWithValue(dio),
            authProvider.overrideWith(_StubAuth.new),
            trailLibraryProvider.overrideWith(() => _StubLibrary([trail])),
            downloadedTrailIdsProvider.overrideWithValue(const <String>{}),
            regionListNotifierProvider.overrideWith(() => regionNotifier),
            trailDownloadServiceProvider.overrideWithValue(fakeTrailDownloader),
            trailHighlightsRepositoryProvider.overrideWithValue(
              fakeHighlightsRepo,
            ),
            smartOutdoorPrefsStoreProvider.overrideWithValue(prefsStore),
            massifFreeDiskBytesProvider.overrideWithValue(
              () async => 2 * 1024 * 1024 * 1024,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: TrailGettingThereCard(trail: trail),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final initialBuilds = regionNotifier.buildCount;
      expect(initialBuilds, greaterThanOrEqualTo(1));

      await tester.tap(find.byKey(const ValueKey('trail-massif-pack-btn')));
      await tester.pumpAndSettle();

      expect(fakeTrailDownloader.downloadedIds, contains('trail-bucegi-1'));
      expect(fakeHighlightsRepo.fetchedTrailIds, contains('trail-bucegi-1'));
      expect(regionNotifier.buildCount, greaterThan(initialBuilds));
    });
  });

  group('MassifOfflinePackService.fromRef — M1-15 highlights warm-up (MAP-09)', () {
    List<Trail> buildMixedServerAndLocalTrails() {
      final now = DateTime.utc(2026, 11, 24);
      return [
        Trail(
          id: 'bucegi-srv-1',
          name: 'Bucegi Server 1',
          location: 'Bucegi',
          lat: 45.44,
          lon: 25.46,
          distance: 8000,
          created: now,
          updated: now,
        ),
        Trail(
          id: mintLocalId(),
          name: 'Bucegi Local Draft',
          location: 'Bucegi',
          lat: 45.445,
          lon: 25.465,
          distance: 5000,
          created: now,
          updated: now,
        ),
        Trail(
          id: 'bucegi-srv-2',
          name: 'Bucegi Server 2',
          location: 'Bucegi',
          lat: 45.45,
          lon: 25.47,
          distance: 9000,
          created: now,
          updated: now,
        ),
        Trail(
          id: 'bucegi-srv-3',
          name: 'Bucegi Server 3',
          location: 'Bucegi',
          lat: 45.455,
          lon: 25.475,
          distance: 7000,
          created: now,
          updated: now,
        ),
      ];
    }

    test('1. includeHighlights: true calls fetchHighlights once per server-ID trail and skips local-only IDs', () async {
      final bucegi = kDefaultRomanianMassifs.firstWhere((m) => m.id == 'bucegi');
      final trails = buildMixedServerAndLocalTrails();
      final fakeTrailDownloader = _FakeTrailDownloadService();
      final fakeHighlightsRepo = _FakeTrailHighlightsRepository();

      final serviceProvider = Provider<MassifOfflinePackService>((ref) {
        return MassifOfflinePackService.fromRef(
          ref,
          queryFreeDiskBytes: () async => 2 * 1024 * 1024 * 1024,
        );
      });

      final container = ProviderContainer(
        overrides: [
          trailDownloadServiceProvider.overrideWithValue(fakeTrailDownloader),
          trailHighlightsRepositoryProvider.overrideWithValue(fakeHighlightsRepo),
          smartOutdoorPrefsStoreProvider.overrideWithValue(
            _MemoryPrefsStore(const SmartOutdoorPrefs(offlineIncludeHighlights: true)),
          ),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(serviceProvider);
      final events = await service
          .downloadMassifPack(
            massif: bucegi,
            trails: trails,
            profile: const OfflineDownloadProfile(
              includeDem: false,
              includePhotos: false,
              includeHighlights: true,
            ),
          )
          .toList();

      expect(events.last.isCompleted, isTrue);
      expect(events.last.highlightsErrorCount, 0);
      expect(fakeHighlightsRepo.fetchedTrailIds, [
        'bucegi-srv-1',
        'bucegi-srv-2',
        'bucegi-srv-3',
      ]);
    });

    test('2. includeHighlights: false never calls fetchHighlights', () async {
      final bucegi = kDefaultRomanianMassifs.firstWhere((m) => m.id == 'bucegi');
      final trails = buildMixedServerAndLocalTrails();
      final fakeTrailDownloader = _FakeTrailDownloadService();
      final fakeHighlightsRepo = _FakeTrailHighlightsRepository();

      final serviceProvider = Provider<MassifOfflinePackService>((ref) {
        return MassifOfflinePackService.fromRef(
          ref,
          queryFreeDiskBytes: () async => 2 * 1024 * 1024 * 1024,
        );
      });

      final container = ProviderContainer(
        overrides: [
          trailDownloadServiceProvider.overrideWithValue(fakeTrailDownloader),
          trailHighlightsRepositoryProvider.overrideWithValue(fakeHighlightsRepo),
          smartOutdoorPrefsStoreProvider.overrideWithValue(
            _MemoryPrefsStore(const SmartOutdoorPrefs(offlineIncludeHighlights: false)),
          ),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(serviceProvider);
      final events = await service
          .downloadMassifPack(
            massif: bucegi,
            trails: trails,
            profile: const OfflineDownloadProfile(
              includeDem: false,
              includePhotos: false,
              includeHighlights: false,
            ),
          )
          .toList();

      expect(events.last.isCompleted, isTrue);
      expect(fakeHighlightsRepo.fetchedTrailIds, isEmpty);
    });

    test('3. cancelling stops highlights warm-up before the next trail', () async {
      final bucegi = kDefaultRomanianMassifs.firstWhere((m) => m.id == 'bucegi');
      final trails = buildMixedServerAndLocalTrails();
      final fakeTrailDownloader = _FakeTrailDownloadService();
      final cancelToken = CancelToken();
      final fakeHighlightsRepo = _FakeTrailHighlightsRepository(
        perTrailDelay: const Duration(milliseconds: 5),
        onFetch: (trailId) {
          if (trailId == 'bucegi-srv-1') {
            cancelToken.cancel('cancelled during highlights');
          }
        },
      );

      final serviceProvider = Provider<MassifOfflinePackService>((ref) {
        return MassifOfflinePackService.fromRef(
          ref,
          queryFreeDiskBytes: () async => 2 * 1024 * 1024 * 1024,
        );
      });

      final container = ProviderContainer(
        overrides: [
          trailDownloadServiceProvider.overrideWithValue(fakeTrailDownloader),
          trailHighlightsRepositoryProvider.overrideWithValue(fakeHighlightsRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(serviceProvider);
      final events = await service
          .downloadMassifPack(
            massif: bucegi,
            trails: trails,
            cancelToken: cancelToken,
            profile: const OfflineDownloadProfile(
              includeDem: false,
              includePhotos: false,
              includeHighlights: true,
            ),
          )
          .toList();

      expect(fakeHighlightsRepo.fetchedTrailIds, ['bucegi-srv-1']);
      expect(events.last.isCancelled, isTrue);
      expect(events.last.isCompleted, isFalse);
    });

    test('4. one trail network error does not fail pack, counts error, and continues next trail', () async {
      final bucegi = kDefaultRomanianMassifs.firstWhere((m) => m.id == 'bucegi');
      final trails = buildMixedServerAndLocalTrails();
      final fakeTrailDownloader = _FakeTrailDownloadService();
      final fakeHighlightsRepo = _FakeTrailHighlightsRepository(
        failingTrailIds: const {'bucegi-srv-2'},
      );

      final serviceProvider = Provider<MassifOfflinePackService>((ref) {
        return MassifOfflinePackService.fromRef(
          ref,
          queryFreeDiskBytes: () async => 2 * 1024 * 1024 * 1024,
        );
      });

      final container = ProviderContainer(
        overrides: [
          trailDownloadServiceProvider.overrideWithValue(fakeTrailDownloader),
          trailHighlightsRepositoryProvider.overrideWithValue(fakeHighlightsRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(serviceProvider);
      final events = await service
          .downloadMassifPack(
            massif: bucegi,
            trails: trails,
            profile: const OfflineDownloadProfile(
              includeDem: false,
              includePhotos: false,
              includeHighlights: true,
            ),
          )
          .toList();

      expect(events.last.isCompleted, isTrue);
      expect(events.last.highlightsErrorCount, 1);
      expect(fakeHighlightsRepo.fetchedTrailIds, [
        'bucegi-srv-1',
        'bucegi-srv-2',
        'bucegi-srv-3',
      ]);
    });

    test('5. offline read regression guard: after warm-up, when network throws, fetchHighlights returns cached highlights', () async {
      final tempDir = await Directory.systemTemp.createTemp('massif_hl_cache_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final adapter = _SwitchableHighlightsAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = adapter;
      final realRepo = TrailHighlightsRepository(
        dio: dio,
        directoryProvider: () async => tempDir,
        tokenLoader: () async => 'test-device-token',
      );

      final bucegi = kDefaultRomanianMassifs.firstWhere((m) => m.id == 'bucegi');
      final trails = [buildMixedServerAndLocalTrails().first];
      final fakeTrailDownloader = _FakeTrailDownloadService();

      final serviceProvider = Provider<MassifOfflinePackService>((ref) {
        return MassifOfflinePackService.fromRef(
          ref,
          queryFreeDiskBytes: () async => 2 * 1024 * 1024 * 1024,
        );
      });

      final container = ProviderContainer(
        overrides: [
          trailDownloadServiceProvider.overrideWithValue(fakeTrailDownloader),
          trailHighlightsRepositoryProvider.overrideWithValue(realRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(serviceProvider);
      final events = await service
          .downloadMassifPack(
            massif: bucegi,
            trails: trails,
            profile: const OfflineDownloadProfile(
              includeDem: false,
              includePhotos: false,
              includeHighlights: true,
            ),
          )
          .toList();

      expect(events.last.isCompleted, isTrue);
      expect(adapter.requestCount, 1);

      // Go offline: network now throws DioException.
      adapter.offline = true;
      final offlineRes = await realRepo.fetchHighlights('bucegi-srv-1');
      expect(offlineRes.fromCache, isTrue);
      expect(offlineRes.highlights, hasLength(1));
      expect(offlineRes.highlights.first.id, 'hl-bucegi-1');
      expect(offlineRes.highlights.first.title, 'Izvorul Rece');
    });
  });
}
