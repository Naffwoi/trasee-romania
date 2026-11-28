import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/provider/region/tile_repository_provider.dart';
import 'package:hiiko/services/massif_offline_pack_service.dart';
import 'package:hiiko/services/tile_proxy_server.dart';
import 'package:hiiko/services/trail_download_service.dart';

void main() {
  group('MAP-04 MassifPackEstimateCache', () {
    test('memoizes estimate + isReady per massif and invalidates on input change', () {
      final cache = MassifPackEstimateCache(maxEntries: 2);
      final bucegi = kDefaultRomanianMassifs.firstWhere((m) => m.id == 'bucegi');
      final fagaras = kDefaultRomanianMassifs.firstWhere((m) => m.id == 'fagaras');
      final trails = <Trail>[
        Trail.mock().copyWith(
          id: 't-bucegi-1',
          name: 'Bucegi Loop',
          location: 'Bucegi',
          lat: 45.44,
          lon: 25.45,
          distance: 8000,
        ),
      ];
      final downloadedEmpty = <String>{};
      final downloadedAll = <String>{'t-bucegi-1'};

      final r1 = cache.evaluate(
        massif: bucegi,
        trails: trails,
        downloadedTrailIds: downloadedEmpty,
      );
      final r2 = cache.evaluate(
        massif: bucegi,
        trails: trails,
        downloadedTrailIds: downloadedEmpty,
      );
      expect(r1.estimate.trailCount, 1);
      expect(r1.isReady, isFalse);
      expect(identical(r1.estimate, r2.estimate), isTrue);

      // Invalidation when downloadedTrailIds changes.
      final r3 = cache.evaluate(
        massif: bucegi,
        trails: trails,
        downloadedTrailIds: downloadedAll,
      );
      expect(r3.isReady, isTrue);
      expect(r3.estimate.estimatedGpxBytes, 0);

      // Bounded cap eviction does not crash.
      cache.evaluate(
        massif: fagaras,
        trails: trails,
        downloadedTrailIds: downloadedAll,
      );
      expect(
        cache
            .evaluate(
              massif: bucegi,
              trails: trails,
              downloadedTrailIds: downloadedAll,
            )
            .isReady,
        isTrue,
      );
    });
  });

  group('MAP-22 MassifOfflinePackService preserves remote photo names when includePhotos is false', () {
    test('passes intact trail & waypoint photos with includePhotos: false to downloadTrail', () async {
      final capturedTrails = <Trail>[];
      final capturedIncludePhotos = <bool>[];
      final fakeDownloader = _CapturingTrailDownloader(
        onCall: (trail, includePhotos) {
          capturedTrails.add(trail);
          capturedIncludePhotos.add(includePhotos);
        },
      );
      final bucegi = kDefaultRomanianMassifs.firstWhere((m) => m.id == 'bucegi');
      final wp = Waypoint(
        id: 'wp1',
        name: 'Summit',
        lat: 45.44,
        lon: 25.45,
        photos: const ['wp_photo.jpg'],
        trail: 't1',
        created: DateTime(2025, 1, 1),
        updated: DateTime(2025, 1, 1),
        collectionId: 'waypoints',
        collectionName: 'waypoints',
      );
      final trail = Trail.mock().copyWith(
        id: 't1',
        location: 'Bucegi',
        lat: 45.44,
        lon: 25.45,
        photos: const ['trail_photo.jpg'],
        expand: TrailExpand(waypointsViaTrail: [wp]),
      );

      final service = MassifOfflinePackService(
        trailDownloadService: fakeDownloader,
        queryFreeDiskBytes: () async => 5 * 1024 * 1024 * 1024,
      );

      await service
          .downloadMassifPack(
            massif: bucegi,
            trails: [trail],
            profile: const OfflineDownloadProfile(
              includeDem: false,
              includePhotos: false,
            ),
          )
          .drain<void>();

      expect(capturedIncludePhotos, [false]);
      expect(capturedTrails, hasLength(1));
      expect(capturedTrails.single.photos, ['trail_photo.jpg']);
      expect(
        capturedTrails.single.expand?.waypointsViaTrail?.single.photos,
        ['wp_photo.jpg'],
      );
    });
  });

  group('MAP-08 tileRepositoryManagerProvider -> TileProxyServer.invalidateRegion', () {
    test('forwards onArchiveChanged(filePath) to tileProxyServerProvider.invalidateRegion', () async {
      final fakeProxy = _FakeTileProxyServer();
      final container = ProviderContainer(
        overrides: [
          objectBoxProvider.overrideWithValue(_FakeStore()),
          apiProvider.overrideWithValue(Dio()),
          tileProxyServerProvider.overrideWithValue(fakeProxy),
        ],
      );
      addTearDown(container.dispose);

      final manager = container.read(tileRepositoryManagerProvider);
      expect(manager.onArchiveChanged, isNotNull);

      await manager.onArchiveChanged!('/tmp/regions/ro/vector.pmtiles');
      await manager.onArchiveChanged!('/tmp/regions/ro/dem.pmtiles');

      expect(fakeProxy.invalidatedPaths, [
        '/tmp/regions/ro/vector.pmtiles',
        '/tmp/regions/ro/dem.pmtiles',
      ]);
    });
  });
}

class _FakeStore implements Store {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTileProxyServer implements TileProxyServer {
  final List<String?> invalidatedPaths = <String?>[];

  @override
  Future<void> invalidateRegion([String? filePath]) async {
    invalidatedPaths.add(filePath);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CapturingTrailDownloader implements TrailDownloadService {
  _CapturingTrailDownloader({required this.onCall});
  final void Function(Trail trail, bool includePhotos) onCall;

  @override
  Future<void> downloadTrail(
    Trail trail, {
    CancelToken? cancelToken,
    void Function(int done, int total)? onProgress,
    List<Subcategory> subcategories = const [],
    String? savedByUserId,
    bool includePhotos = true,
  }) async {
    onCall(trail, includePhotos);
  }
}
