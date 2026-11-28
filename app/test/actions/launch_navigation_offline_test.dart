import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/actions/launch_navigation.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/glyph_sprite_cache_paths.dart';
import 'package:hiiko/models/region_download_state.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/download_notification_provider.dart';
import 'package:hiiko/provider/glyph_sprite_cache_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/region/tile_repository_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_download_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/services/download_notification_service.dart';
import 'package:hiiko/services/trail_download_service.dart';

class _FakeGeolocator extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.always;

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async {
    return Position(
      latitude: 45.44,
      longitude: 25.45,
      timestamp: DateTime.utc(2026, 11, 20, 9, 0),
      accuracy: 5,
      altitude: 1400,
      altitudeAccuracy: 5,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
  }
}

class _ValhallaAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      '{"maneuvers":[{"instruction":"Head north","length":1.2,"time":600,"beginShapeIndex":0,"endShapeIndex":1,"type":1}],"shape":"_p~iF~ps|U_ulLnnqC"}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _HangingDownloadingIds extends DownloadingTrailIds {
  final List<(String trailId, bool silent)> calls = [];
  final Completer<void> neverCompletes = Completer<void>();

  @override
  Set<String> build() => {};

  @override
  Future<void> download(Trail trail, {bool silent = false}) {
    calls.add((trail.id, silent));
    return neverCompletes.future;
  }
}

class _FakeTrailLibrary extends TrailLibraryNotifier {
  _FakeTrailLibrary(this._items);
  final List<Trail> _items;

  @override
  List<Trail> build() => _items;
}

class _FakeSubcategories extends SubcategoryNotifier {
  @override
  List<Subcategory> build() => const [];
}

class _FakeRegionList extends RegionListNotifier {
  _FakeRegionList(this._regions);
  final List<RegionEntity> _regions;

  @override
  List<RegionEntity> build() => _regions;
}

class _FakeTileRepositoryStatus extends TileRepositoryStatus {
  final List<String> vectorDownloads = [];
  final List<String> demDownloads = [];

  @override
  Map<String, RegionDownloadState> build() => const {};

  @override
  Future<void> downloadVector(
    String regionPath, {
    bool showNotification = true,
  }) async {
    vectorDownloads.add(regionPath);
  }

  @override
  Future<void> downloadDem(
    String regionPath, {
    bool showNotification = true,
  }) async {
    demDownloads.add(regionPath);
  }
}

class _FakeTrailDownloadService implements TrailDownloadService {
  final List<(String trailId, String? savedByUserId)> downloadedTrails = [];

  @override
  Future<void> downloadTrail(
    Trail trail, {
    CancelToken? cancelToken,
    void Function(int done, int total)? onProgress,
    List<Subcategory> subcategories = const [],
    String? savedByUserId,
    bool includePhotos = true,
  }) async {
    downloadedTrails.add((trail.id, savedByUserId));
  }
}

class _NoopNotificationService extends DownloadNotificationService {
  @override
  Future<void> showProgress(String trailName, int done, int total) async {}

  @override
  Future<void> showAggregateProgress(
    String title,
    String body,
    int done,
    int total,
  ) async {}

  @override
  Future<void> showSuccess(String trailName) async {}

  @override
  Future<void> showError(String trailName) async {}
}

class _StaticTrailDownloadNotifier extends TrailDownloadServiceNotifier {
  _StaticTrailDownloadNotifier(this._service);
  final TrailDownloadService _service;

  @override
  TrailDownloadService build() => _service;
}

class _FakeGlyphSpriteCache extends GlyphSpriteCache {
  @override
  Future<GlyphSpriteCachePaths> build() async => const GlyphSpriteCachePaths(
    root: '/tmp/map_cache',
    glyphBase: '/tmp/map_cache/glyphs',
    spriteLightBase: '/tmp/map_cache/sprites/light',
    spriteDarkBase: '/tmp/map_cache/sprites/dark',
  );
}

Trail _makeTrail({String id = 'trail1234567890'}) {
  final gpx = Gpx()
    ..trks = [
      Trk(
        trksegs: [
          Trkseg(
            trkpts: [
              Wpt(lat: 45.40, lon: 25.40, ele: 1200),
              Wpt(lat: 45.45, lon: 25.48, ele: 1800),
            ],
          ),
        ],
      ),
    ];
  return Trail.mock().copyWith(
    id: id,
    name: 'Jepii Mici',
    minLon: 25.40,
    minLat: 45.40,
    maxLon: 25.48,
    maxLat: 45.45,
    expand: TrailExpand(gpx: gpx),
  );
}

void main() {
  late GeolocatorPlatform previousGeolocator;

  setUp(() {
    previousGeolocator = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = _FakeGeolocator();
  });

  tearDown(() {
    GeolocatorPlatform.instance = previousGeolocator;
  });

  testWidgets(
    'launchNavigation proceeds immediately even if silent download future never completes',
    (tester) async {
      final hangingDownload = _HangingDownloadingIds();
      final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
        ..httpClientAdapter = _ValhallaAdapter();
      final trail = _makeTrail();

      String? navigatedPath;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Consumer(
              builder: (context, ref, _) => Scaffold(
                body: TextButton(
                  onPressed: () => launchNavigation(
                    context: context,
                    ref: ref,
                    trail: trail,
                  ),
                  child: const Text('start-nav'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/trail/:id/navigate',
            builder: (context, state) {
              navigatedPath = state.uri.path;
              return const Scaffold(body: Text('NAVIGATING'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiProvider.overrideWithValue(dio),
            subcategoryProvider.overrideWith(_FakeSubcategories.new),
            trailLibraryProvider.overrideWith(() => _FakeTrailLibrary(const [])),
            downloadingTrailIdsProvider.overrideWith(() => hangingDownload),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('start-nav'));
      await tester.pumpAndSettle();

      expect(navigatedPath, '/trail/${trail.id}/navigate');
      expect(find.text('NAVIGATING'), findsOneWidget);
      expect(hangingDownload.calls, [(trail.id, true)]);
    },
  );

  testWidgets(
    'launchNavigation skips silent download when trail is already in trailLibraryProvider',
    (tester) async {
      final hangingDownload = _HangingDownloadingIds();
      final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
        ..httpClientAdapter = _ValhallaAdapter();
      final trail = _makeTrail();

      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Consumer(
              builder: (context, ref, _) => Scaffold(
                body: TextButton(
                  onPressed: () => launchNavigation(
                    context: context,
                    ref: ref,
                    trail: trail,
                  ),
                  child: const Text('start-nav'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/trail/:id/navigate',
            builder: (context, state) => const Scaffold(body: Text('NAVIGATING')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiProvider.overrideWithValue(dio),
            subcategoryProvider.overrideWith(_FakeSubcategories.new),
            trailLibraryProvider.overrideWith(
              () => _FakeTrailLibrary([trail]),
            ),
            downloadingTrailIdsProvider.overrideWith(() => hangingDownload),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('start-nav'));
      await tester.pumpAndSettle();

      expect(find.text('NAVIGATING'), findsOneWidget);
      expect(hangingDownload.calls, isEmpty);
    },
  );

  test(
    'silent download with large region (> 150 MB) triggers offline_map_missing toast and starts no region package',
    () async {
      final trail = _makeTrail();
      final largeRegion = RegionEntity(
        path: 'romania.bucegi',
        id: 'reg1',
        name: 'Bucegi',
        minLon: 25.0,
        minLat: 45.0,
        maxLon: 26.0,
        maxLat: 46.0,
        inCatalog: true,
        catalogStatus: CatalogStatus.ready,
        vectorUrl: 'https://test.ro/regions/bucegi.tar.gz',
        vectorSize: 200 * 1024 * 1024, // 200 MB > 150 MB
      );
      final fakeTileRepo = _FakeTileRepositoryStatus();
      final fakeTrailService = _FakeTrailDownloadService();

      final container = ProviderContainer(
        overrides: [
          regionListNotifierProvider.overrideWith(
            () => _FakeRegionList([largeRegion]),
          ),
          tileRepositoryStatusProvider.overrideWith(() => fakeTileRepo),
          trailDownloadServiceProvider.overrideWith(
            () => _StaticTrailDownloadNotifier(fakeTrailService),
          ),
          downloadNotificationServiceProvider.overrideWithValue(
            _NoopNotificationService(),
          ),
          subcategoryProvider.overrideWith(_FakeSubcategories.new),
          glyphSpriteCacheProvider.overrideWith(_FakeGlyphSpriteCache.new),
          trailLibraryProvider.overrideWith(() => _FakeTrailLibrary(const [])),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(downloadingTrailIdsProvider.notifier)
          .download(trail, silent: true);

      expect(fakeTileRepo.vectorDownloads, isEmpty);
      expect(fakeTileRepo.demDownloads, isEmpty);
      expect(fakeTrailService.downloadedTrails, [(trail.id, null)]);

      final toasts = container.read(toastProvider);
      final expectedText = lookupAppLocalizations(
        const Locale('ro'),
      ).offline_map_missing;
      expect(toasts.map((t) => t.text), [expectedText]);
    },
  );

  test(
    'silent download with small region (<= 150 MB) auto-starts vector download with zero toasts',
    () async {
      final trail = _makeTrail();
      final smallRegion = RegionEntity(
        path: 'romania.bucegi',
        id: 'reg1',
        name: 'Bucegi',
        minLon: 25.0,
        minLat: 45.0,
        maxLon: 26.0,
        maxLat: 46.0,
        inCatalog: true,
        catalogStatus: CatalogStatus.ready,
        vectorUrl: 'https://test.ro/regions/bucegi.tar.gz',
        vectorSize: 80 * 1024 * 1024, // 80 MB <= 150 MB
      );
      final fakeTileRepo = _FakeTileRepositoryStatus();
      final fakeTrailService = _FakeTrailDownloadService();

      final container = ProviderContainer(
        overrides: [
          regionListNotifierProvider.overrideWith(
            () => _FakeRegionList([smallRegion]),
          ),
          tileRepositoryStatusProvider.overrideWith(() => fakeTileRepo),
          trailDownloadServiceProvider.overrideWith(
            () => _StaticTrailDownloadNotifier(fakeTrailService),
          ),
          downloadNotificationServiceProvider.overrideWithValue(
            _NoopNotificationService(),
          ),
          subcategoryProvider.overrideWith(_FakeSubcategories.new),
          glyphSpriteCacheProvider.overrideWith(_FakeGlyphSpriteCache.new),
          trailLibraryProvider.overrideWith(() => _FakeTrailLibrary(const [])),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(downloadingTrailIdsProvider.notifier)
          .download(trail, silent: true);

      expect(fakeTileRepo.vectorDownloads, ['romania.bucegi']);
      expect(fakeTileRepo.demDownloads, isEmpty);
      expect(fakeTrailService.downloadedTrails, [(trail.id, null)]);
      expect(container.read(toastProvider), isEmpty);
    },
  );
}
