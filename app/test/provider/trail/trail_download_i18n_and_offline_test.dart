import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/glyph_sprite_cache_paths.dart';
import 'package:hiiko/models/region_download_state.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_leaderboard.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/download_notification_provider.dart';
import 'package:hiiko/provider/glyph_sprite_cache_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/region/tile_repository_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';
import 'package:hiiko/provider/trail/trail_download_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_leaderboard_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_nearby_places_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/routes/trail_detail_screen.dart';
import 'package:hiiko/services/download_notification_service.dart';
import 'package:hiiko/services/trail_download_service.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';

class _StubRegionList extends RegionListNotifier {
  _StubRegionList(this._regions);
  final List<RegionEntity> _regions;

  @override
  List<RegionEntity> build() => _regions;
}

class _StubTileRepoStatus extends TileRepositoryStatus {
  @override
  Map<String, RegionDownloadState> build() => const {};

  @override
  Future<void> downloadVector(
    String regionPath, {
    bool showNotification = true,
  }) async {}

  @override
  Future<void> downloadDem(
    String regionPath, {
    bool showNotification = true,
  }) async {}
}

class _StubTrailDownloadService implements TrailDownloadService {
  _StubTrailDownloadService({this.shouldThrow = false});
  final bool shouldThrow;

  @override
  Future<void> downloadTrail(
    Trail trail, {
    CancelToken? cancelToken,
    void Function(int done, int total)? onProgress,
    List<Subcategory> subcategories = const [],
    String? savedByUserId,
    bool includePhotos = true,
  }) async {
    onProgress?.call(5, 10);
    if (shouldThrow) throw Exception('network fail');
  }
}

class _StaticTrailDownloadNotifier extends TrailDownloadServiceNotifier {
  _StaticTrailDownloadNotifier(this._svc);
  final TrailDownloadService _svc;

  @override
  TrailDownloadService build() => _svc;
}

class _RecordingNotifications extends DownloadNotificationService {
  final List<(String title, String body)> aggregateCalls = [];

  @override
  Future<void> showProgress(String trailName, int done, int total) async {}

  @override
  Future<void> showAggregateProgress(
    String title,
    String body,
    int done,
    int total,
  ) async {
    aggregateCalls.add((title, body));
  }

  @override
  Future<void> showSuccess(String trailName) async {}

  @override
  Future<void> showError(String trailName) async {}
}

class _StubSubcategories extends SubcategoryNotifier {
  @override
  List<Subcategory> build() => const [];
}

class _StubGlyphSpriteCache extends GlyphSpriteCache {
  @override
  Future<GlyphSpriteCachePaths> build() async => const GlyphSpriteCachePaths(
    root: '/tmp/c',
    glyphBase: '/tmp/c/g',
    spriteLightBase: '/tmp/c/l',
    spriteDarkBase: '/tmp/c/d',
  );
}

class _StubTrailLibrary extends TrailLibraryNotifier {
  _StubTrailLibrary(this._items);
  final List<Trail> _items;

  @override
  List<Trail> build() => _items;
}

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _OfflineStatus extends OnlineStatus {
  @override
  bool build() => false;
}

class _StubTrailSync extends TrailSync {
  @override
  Set<String> build() => const {};
}

class _StubTrailNotifier extends TrailNotifier {
  _StubTrailNotifier(this._trail);
  final Trail _trail;

  @override
  Future<Trail> build(String id) async => _trail;
}

class _StubComments extends CommentNotifier {
  @override
  Future<List<Comment>> build(String trailId) async => const [];
}

class _StubSummitLogs extends SummitLogListNotifier {
  @override
  Future<List<SummitLog>> build(String trailId) async => const [];
}

class _RecordingDownloadingIds extends DownloadingTrailIds {
  final List<String> calls = [];

  @override
  Set<String> build() => const {};

  @override
  Future<void> download(Trail trail, {bool silent = false}) async {
    calls.add(trail.id);
  }
}

void main() {
  test(
    'S0-14: DownloadingTrailIds uses localized ARB strings instead of hardcoded English on partial coverage, start, and saved',
    () async {
      final l10n = lookupAppLocalizations(const Locale('ro'));
      final trail = Trail.empty().copyWith(
        id: 'trail-ro-1',
        name: 'Jepii Mici',
        minLon: 25.40,
        minLat: 45.40,
        maxLon: 25.48,
        maxLat: 45.48,
      );

      final container = ProviderContainer(
        overrides: [
          regionListNotifierProvider.overrideWith(
            () => _StubRegionList(const []),
          ),
          tileRepositoryStatusProvider.overrideWith(_StubTileRepoStatus.new),
          trailDownloadServiceProvider.overrideWith(
            () => _StaticTrailDownloadNotifier(_StubTrailDownloadService()),
          ),
          downloadNotificationServiceProvider.overrideWithValue(
            _RecordingNotifications(),
          ),
          subcategoryProvider.overrideWith(_StubSubcategories.new),
          glyphSpriteCacheProvider.overrideWith(_StubGlyphSpriteCache.new),
          trailLibraryProvider.overrideWith(() => _StubTrailLibrary(const [])),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(downloadingTrailIdsProvider.notifier)
          .download(trail);

      final texts = container.read(toastProvider).map((t) => t.text).toList();
      expect(
        texts,
        containsAll([
          l10n.trail_download_partial_coverage,
          l10n.trail_download_starting('Jepii Mici'),
          l10n.trail_download_saved,
        ]),
      );
      expect(
        texts.any((t) => t.contains("Part of this trail isn't covered")),
        isFalse,
      );
      expect(texts.any((t) => t.startsWith('Downloading ')), isFalse);
      expect(texts.contains('Trail saved for offline use'), isFalse);
    },
  );

  test(
    'S0-14: DownloadingTrailIds uses localized ARB error string on failure',
    () async {
      final l10n = lookupAppLocalizations(const Locale('ro'));
      final trail = Trail.empty().copyWith(
        id: 'trail-ro-err',
        name: 'Valea Cerbului',
        minLon: 25.40,
        minLat: 45.40,
        maxLon: 25.48,
        maxLat: 45.48,
      );
      final coveredRegion = RegionEntity(
        path: 'romania.bucegi',
        id: 'reg1',
        name: 'Bucegi',
        minLon: 25.0,
        minLat: 45.0,
        maxLon: 26.0,
        maxLat: 46.0,
        inCatalog: true,
        catalogStatus: CatalogStatus.ready,
        version: '1',
        lastDownloadedVersion: '1',
        vectorUrl: 'https://test.ro/regions/bucegi.tar.gz',
        vectorSize: 1024,
      );

      final container = ProviderContainer(
        overrides: [
          regionListNotifierProvider.overrideWith(
            () => _StubRegionList([coveredRegion]),
          ),
          tileRepositoryStatusProvider.overrideWith(_StubTileRepoStatus.new),
          trailDownloadServiceProvider.overrideWith(
            () => _StaticTrailDownloadNotifier(
              _StubTrailDownloadService(shouldThrow: true),
            ),
          ),
          downloadNotificationServiceProvider.overrideWithValue(
            _RecordingNotifications(),
          ),
          subcategoryProvider.overrideWith(_StubSubcategories.new),
          glyphSpriteCacheProvider.overrideWith(_StubGlyphSpriteCache.new),
          trailLibraryProvider.overrideWith(() => _StubTrailLibrary(const [])),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(downloadingTrailIdsProvider.notifier)
          .download(trail);

      final texts = container.read(toastProvider).map((t) => t.text).toList();
      expect(texts, contains(l10n.trail_download_error));
      expect(texts.contains('Error saving trail'), isFalse);
    },
  );

  testWidgets(
    'S0-14: TrailDetailScreen guards sticky download button when offline with localized offline message',
    (tester) async {
      final l10n = lookupAppLocalizations(const Locale('ro'));
      final trail = Trail.empty().copyWith(
        id: 'trail-offline-guard',
        name: 'Piatra Mare',
        syncState: TrailSyncState.synced,
      );
      final recordingDownloader = _RecordingDownloadingIds();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            onlineStatusProvider.overrideWith(_OfflineStatus.new),
            unitProvider.overrideWithValue('metric'),
            localeProvider.overrideWithValue(const Locale('ro')),
            apiProvider.overrideWithValue(Dio()),
            trailProvider(
              trail.id,
            ).overrideWith(() => _StubTrailNotifier(trail)),
            ownLiveCaptureProvider(trail.id).overrideWithValue(false),
            ownLiveCaptureProvider(null).overrideWithValue(false),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary(const []),
            ),
            downloadingTrailIdsProvider.overrideWith(() => recordingDownloader),
            trailSyncProvider.overrideWith(_StubTrailSync.new),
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
            navigatorKey: navigatorKey,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: TrailDetailScreen(id: trail.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(TrailDetailScreen)),
      );

      await tester.tap(find.byKey(const ValueKey('trail-sticky-download-btn')));
      await tester.pumpAndSettle();

      expect(recordingDownloader.calls, isEmpty);
      expect(
        container.read(toastProvider).map((t) => t.text),
        contains(l10n.offline_action_unavailable),
      );
    },
  );
}
