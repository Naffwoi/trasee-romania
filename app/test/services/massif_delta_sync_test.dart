import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:objectbox/objectbox.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/entities/downloaded_tile_package_entity.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/region_download_state.dart';
import 'package:hiiko/models/region_hierarchy_row.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/region/tile_repository_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/routes/settings_offline_regions_screen.dart';
import 'package:hiiko/services/massif_offline_pack_service.dart';
import 'package:hiiko/services/tile_repository_manager.dart';
import 'package:hiiko/services/trail_download_service.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class _RecordingTrailDownloadService implements TrailDownloadService {
  final List<Trail> downloadedTrails = <Trail>[];
  final List<bool> includePhotosCalls = <bool>[];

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
  }
}

class _MemorySmartOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  _MemorySmartOutdoorPrefsStore(this._prefs);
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

class _FakeStore implements Store {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubRegionRepository extends RegionRepository {
  _StubRegionRepository(this._rows) : super(Dio(), _FakeStore());
  final List<RegionHierarchyRow> _rows;

  @override
  Future<List<RegionHierarchyRow>> refreshCatalogAndFetchHierarchy() async =>
      _rows;
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubRegionListNotifier extends RegionListNotifier {
  _StubRegionListNotifier(this._regions);
  final List<RegionEntity> _regions;

  @override
  List<RegionEntity> build() => _regions;
}

class _RecordingTileRepositoryStatus extends TileRepositoryStatus {
  final List<String> vectorDownloads = <String>[];

  @override
  Map<String, RegionDownloadState> build() => {};

  @override
  Future<void> downloadVector(
    String regionPath, {
    bool showNotification = true,
  }) async {
    vectorDownloads.add(regionPath);
  }
}

class _StubTrailLibrary extends TrailLibraryNotifier {
  _StubTrailLibrary(this._trails);
  final List<Trail> _trails;

  @override
  List<Trail> build() => _trails;
}

RegionEntity _makeBucegiRegion({
  required String path,
  required String version,
  String? lastDownloadedVersion,
  int vectorSize = 40 * 1024 * 1024,
  int demSize = 25 * 1024 * 1024,
  bool vectorDownloaded = false,
}) {
  final region = RegionEntity(
    path: path,
    id: 'rec-$path',
    name: path,
    minLon: 25.0,
    minLat: 45.0,
    maxLon: 26.0,
    maxLat: 45.8,
    version: version,
    lastDownloadedVersion: lastDownloadedVersion,
    vectorUrl: '/api/v1/regions/$path/download',
    vectorSize: vectorSize,
    demUrl: '/api/v1/regions/$path/download-dem',
    demSize: demSize,
    catalogStatus: CatalogStatus.ready,
  );
  if (vectorDownloaded) {
    region.vectorPackage.target = DownloadedTilePackageEntity(
      status: PackageStatus.downloaded,
      sizeBytesOnDisk: vectorSize,
    );
  }
  return region;
}

List<Trail> _makeBucegiTrails({required DateTime t0, required DateTime t1}) {
  return [
    Trail(
      id: 'bucegi-1',
      name: 'Jepii Mici',
      location: 'Bucegi',
      lat: 45.41,
      lon: 25.52,
      distance: 10000,
      photos: const ['a.jpg', 'b.jpg', 'c.jpg'],
      created: t0,
      updated: t1,
    ),
    Trail(
      id: 'bucegi-2',
      name: 'Valea Cerbului',
      location: 'Bucegi',
      lat: 45.44,
      lon: 25.47,
      distance: 12000,
      photos: const ['d.jpg', 'e.jpg'],
      created: t0,
      updated: t0,
    ),
  ];
}

void main() {
  group('OfflineDownloadProfile & MassifOfflinePackService delta sync (J4-3)', () {
    test(
      'estimateMassifPack drops DEM to 0 and excludes _avgTrailPhotoBytes when disabled in profile',
      () {
        final bucegi = kDefaultRomanianMassifs.firstWhere(
          (m) => m.id == 'bucegi',
        );
        final now = DateTime.utc(2026, 11, 24);
        final trails = _makeBucegiTrails(t0: now, t1: now);
        final region = _makeBucegiRegion(
          path: 'europe.romania.muntenia',
          version: '2026-11',
        );

        final service = MassifOfflinePackService(
          trailDownloadService: _RecordingTrailDownloadService(),
        );

        final full = service.estimateMassifPack(
          massif: bucegi,
          trails: trails,
          regions: [region],
          profile: const OfflineDownloadProfile(
            includeDem: true,
            includePhotos: true,
            includeHighlights: true,
          ),
        );
        final lean = service.estimateMassifPack(
          massif: bucegi,
          trails: trails,
          regions: [region],
          profile: const OfflineDownloadProfile(
            includeDem: false,
            includePhotos: false,
            includeHighlights: true,
          ),
        );

        expect(full.estimatedDemBytes, 25 * 1024 * 1024);
        expect(lean.estimatedDemBytes, 0);
        // 5 total photos across the 2 Bucegi trails * 380 KiB excluded
        expect(
          full.estimatedGpxBytes - lean.estimatedGpxBytes,
          5 * 380 * 1024,
        );
      },
    );

    test(
      'downloadMassifPack reads SmartOutdoorPrefs defaults, skips DEM when !includeDem, and passes includePhotos: false while preserving model photo names (MAP-22)',
      () async {
        final bucegi = kDefaultRomanianMassifs.firstWhere(
          (m) => m.id == 'bucegi',
        );
        final now = DateTime.utc(2026, 11, 24);
        final trails = _makeBucegiTrails(t0: now, t1: now);
        final region = _makeBucegiRegion(
          path: 'europe.romania.muntenia',
          version: '2026-11',
        );

        final downloader = _RecordingTrailDownloadService();
        final prefsStore = _MemorySmartOutdoorPrefsStore(
          const SmartOutdoorPrefs(
            offlineIncludeDem: false,
            offlineIncludePhotos: false,
            offlineIncludeHighlights: true,
          ),
        );
        final vectorCalls = <String>[];
        final demCalls = <String>[];

        final service = MassifOfflinePackService(
          trailDownloadService: downloader,
          prefsStore: prefsStore,
          queryFreeDiskBytes: () async => 500 * 1024 * 1024,
          downloadRegionVector: (path, {onProgress, cancelToken}) async {
            vectorCalls.add(path);
          },
          downloadRegionDem: (path, {onProgress, cancelToken}) async {
            demCalls.add(path);
          },
        );

        final events = await service
            .downloadMassifPack(
              massif: bucegi,
              trails: trails,
              regions: [region],
            )
            .toList();

        expect(events.last.isCompleted, isTrue);
        expect(vectorCalls, ['europe.romania.muntenia']);
        expect(demCalls, isEmpty);
        expect(downloader.downloadedTrails, hasLength(2));
        expect(downloader.includePhotosCalls, [false, false]);
        expect(
          downloader.downloadedTrails.every((t) => t.photos.isNotEmpty),
          isTrue,
        );
      },
    );

    test(
      'computeMassifDeltaPlan selects only trails with updated > local snapshot and regions with version > lastDownloadedVersion',
      () {
        final bucegi = kDefaultRomanianMassifs.firstWhere(
          (m) => m.id == 'bucegi',
        );
        final t0 = DateTime.utc(2026, 11, 20, 10, 0);
        final t1 = DateTime.utc(2026, 11, 24, 10, 0);
        final trails = _makeBucegiTrails(t0: t0, t1: t1);

        final outdatedRegion = _makeBucegiRegion(
          path: 'europe.romania.muntenia',
          version: '2026-12',
          lastDownloadedVersion: '2026-11',
          vectorDownloaded: true,
        );
        final freshRegion = _makeBucegiRegion(
          path: 'europe.romania.transilvania',
          version: '2026-11',
          lastDownloadedVersion: '2026-11',
          vectorDownloaded: true,
        );

        final service = MassifOfflinePackService(
          trailDownloadService: _RecordingTrailDownloadService(),
        );

        final plan = service.computeMassifDeltaPlan(
          massif: bucegi,
          trails: trails,
          localTrailUpdatedById: {
            'bucegi-1': t0, // outdated -> must be included
            'bucegi-2': t0, // equal timestamp -> up to date, must skip
          },
          regions: [outdatedRegion, freshRegion],
        );

        expect(plan.massifId, 'bucegi');
        expect(plan.changedTrailIds, ['bucegi-1']);
        expect(plan.outdatedRegionPaths, ['europe.romania.muntenia']);
        expect(plan.estimatedDeltaBytes, greaterThan(40 * 1024 * 1024));
      },
    );

    test(
      'syncMassifDelta re-downloads strictly changed trails and outdated regions',
      () async {
        final bucegi = kDefaultRomanianMassifs.firstWhere(
          (m) => m.id == 'bucegi',
        );
        final t0 = DateTime.utc(2026, 11, 20, 10, 0);
        final t1 = DateTime.utc(2026, 11, 24, 10, 0);
        final trails = _makeBucegiTrails(t0: t0, t1: t1);

        final outdatedRegion = _makeBucegiRegion(
          path: 'europe.romania.muntenia',
          version: '2026-12',
          lastDownloadedVersion: '2026-11',
          vectorDownloaded: true,
        );
        final freshRegion = _makeBucegiRegion(
          path: 'europe.romania.transilvania',
          version: '2026-11',
          lastDownloadedVersion: '2026-11',
          vectorDownloaded: true,
        );

        final downloader = _RecordingTrailDownloadService();
        final vectorCalls = <String>[];
        final demCalls = <String>[];
        final service = MassifOfflinePackService(
          trailDownloadService: downloader,
          queryFreeDiskBytes: () async => 500 * 1024 * 1024,
          downloadRegionVector: (path, {onProgress, cancelToken}) async {
            vectorCalls.add(path);
          },
          downloadRegionDem: (path, {onProgress, cancelToken}) async {
            demCalls.add(path);
          },
        );

        final plan = await service.syncMassifDelta(
          massif: bucegi,
          trails: trails,
          localTrailUpdatedById: {'bucegi-1': t0, 'bucegi-2': t0},
          regions: [outdatedRegion, freshRegion],
        );

        expect(plan.changedTrailIds, ['bucegi-1']);
        expect(plan.outdatedRegionPaths, ['europe.romania.muntenia']);
        expect(downloader.downloadedTrails.map((t) => t.id), ['bucegi-1']);
        expect(vectorCalls, ['europe.romania.muntenia']);
        expect(demCalls, isEmpty);
      },
    );
  });

  group('TileRepositoryManager outdatedRegions & updateAllOutdatedRegions', () {
    test(
      'filters RegionStatus.updateAvailable and downloads strictly those regions',
      () async {
        final outdated1 = _makeBucegiRegion(
          path: 'europe.romania.muntenia',
          version: '2026-12',
          lastDownloadedVersion: '2026-11',
          vectorDownloaded: true,
        );
        final outdated2 = _makeBucegiRegion(
          path: 'europe.romania.transilvania',
          version: '2026-12',
          lastDownloadedVersion: '2026-10',
          vectorDownloaded: true,
        );
        final upToDate = _makeBucegiRegion(
          path: 'europe.romania.moldova',
          version: '2026-11',
          lastDownloadedVersion: '2026-11',
          vectorDownloaded: true,
        );
        final notDownloaded = _makeBucegiRegion(
          path: 'europe.romania.banat',
          version: '2026-11',
          vectorDownloaded: false,
        );

        final allRegions = [outdated1, outdated2, upToDate, notDownloaded];
        final started = <String>[];
        final manager = TileRepositoryManager(
          _FakeStore(),
          Dio(),
          vectorDownloadOverride: (path, {onProgress}) async {
            started.add(path);
          },
        );

        final outdated = manager.outdatedRegions(allRegions);
        expect(outdated.map((r) => r.path), [
          'europe.romania.muntenia',
          'europe.romania.transilvania',
        ]);

        final updated = await manager.updateAllOutdatedRegions(
          regions: allRegions,
        );
        expect(updated, [
          'europe.romania.muntenia',
          'europe.romania.transilvania',
        ]);
        expect(started, [
          'europe.romania.muntenia',
          'europe.romania.transilvania',
        ]);
      },
    );
  });

  group('SettingsOfflineRegionsScreen J4-3 profile & delta batch UI', () {
    testWidgets(
      'renders collapsible offlineProfileTitle toggles persisted to SmartOutdoorPrefsStore and batch update button',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = _MemorySmartOutdoorPrefsStore(
          const SmartOutdoorPrefs(
            offlineIncludeDem: true,
            offlineIncludePhotos: false,
            offlineIncludeHighlights: true,
          ),
        );
        final recordingStatus = _RecordingTileRepositoryStatus();

        final outdated1 = _makeBucegiRegion(
          path: 'europe.romania.muntenia',
          version: '2026-12',
          lastDownloadedVersion: '2026-11',
          vectorSize: 20 * 1024 * 1024,
          vectorDownloaded: true,
        );
        final outdated2 = _makeBucegiRegion(
          path: 'europe.romania.transilvania',
          version: '2026-12',
          lastDownloadedVersion: '2026-11',
          vectorSize: 10 * 1024 * 1024,
          vectorDownloaded: true,
        );

        final rows = [
          const RegionHierarchyRow(
            id: 'europe',
            name: 'Europe',
            kind: RegionNodeKind.group,
            parent: '',
            path: 'europe',
            depth: 0,
          ),
          const RegionHierarchyRow(
            id: 'ro-muntenia',
            name: 'Muntenia',
            kind: RegionNodeKind.leaf,
            parent: 'europe',
            path: 'europe.romania.muntenia',
            depth: 1,
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              smartOutdoorPrefsStoreProvider.overrideWithValue(store),
              onlineStatusProvider.overrideWith(_StubOnline.new),
              regionRepositoryProvider.overrideWithValue(
                _StubRegionRepository(rows),
              ),
              regionListNotifierProvider.overrideWith(
                () => _StubRegionListNotifier([outdated1, outdated2]),
              ),
              tileRepositoryStatusProvider.overrideWith(() => recordingStatus),
              trailLibraryProvider.overrideWith(
                () => _StubTrailLibrary(const []),
              ),
              downloadedTrailIdsProvider.overrideWithValue(const <String>{}),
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
              locale: const Locale('en'),
              home: const SettingsOfflineRegionsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final l10n = lookupAppLocalizations(const Locale('en'));

        // Collapsible profile card header is visible and collapsed by default
        expect(find.text(l10n.offlineProfileTitle), findsOneWidget);
        expect(
          find.byKey(const ValueKey('offline-profile-include-dem')),
          findsNothing,
        );

        // Expand profile card and toggle DEM off + Photos on
        await tester.tap(
          find.byKey(const ValueKey('offline-profile-card-toggle')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('offline-profile-include-dem')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('offline-profile-include-photos')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('offline-profile-include-highlights')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('offline-profile-include-dem')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('offline-profile-include-photos')),
        );
        await tester.pumpAndSettle();

        expect(store.current.offlineIncludeDem, isFalse);
        expect(store.current.offlineIncludePhotos, isTrue);

        // Batch update button is rendered for 2 outdated regions (30 MB) and triggers updates
        final updateBtn = find.byKey(
          const ValueKey('offline-delta-update-all-button'),
        );
        expect(updateBtn, findsOneWidget);
        expect(
          find.text(l10n.offlineDeltaUpdateAllButton(2, '30')),
          findsOneWidget,
        );

        await tester.tap(updateBtn);
        await tester.pumpAndSettle();

        expect(recordingStatus.vectorDownloads, [
          'europe.romania.muntenia',
          'europe.romania.transilvania',
        ]);
      },
    );

    testWidgets(
      'shows offlineDeltaUpToDateBadge when no regions are outdated',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = _MemorySmartOutdoorPrefsStore(const SmartOutdoorPrefs());
        final upToDate = _makeBucegiRegion(
          path: 'europe.romania.muntenia',
          version: '2026-11',
          lastDownloadedVersion: '2026-11',
          vectorDownloaded: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              smartOutdoorPrefsStoreProvider.overrideWithValue(store),
              onlineStatusProvider.overrideWith(_StubOnline.new),
              regionRepositoryProvider.overrideWithValue(
                _StubRegionRepository(const []),
              ),
              regionListNotifierProvider.overrideWith(
                () => _StubRegionListNotifier([upToDate]),
              ),
              tileRepositoryStatusProvider.overrideWith(
                _RecordingTileRepositoryStatus.new,
              ),
              trailLibraryProvider.overrideWith(
                () => _StubTrailLibrary(const []),
              ),
              downloadedTrailIdsProvider.overrideWithValue(const <String>{}),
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
              locale: const Locale('en'),
              home: const SettingsOfflineRegionsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final l10n = lookupAppLocalizations(const Locale('en'));
        expect(
          find.byKey(const ValueKey('offline-delta-up-to-date-badge')),
          findsOneWidget,
        );
        expect(find.text(l10n.offlineDeltaUpToDateBadge), findsOneWidget);
      },
    );
  });
}
