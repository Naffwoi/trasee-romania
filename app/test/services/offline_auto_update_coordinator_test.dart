import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:objectbox/objectbox.dart';
import 'package:hiiko/entities/downloaded_tile_package_entity.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/region_download_state.dart';
import 'package:hiiko/models/region_hierarchy_row.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/region/tile_repository_provider.dart';
import 'package:hiiko/provider/trail/trail_download_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/routes/settings_offline_regions_screen.dart';
import 'package:hiiko/services/massif_offline_pack_service.dart';
import 'package:hiiko/services/offline_auto_update_coordinator.dart';
import 'package:hiiko/services/tile_repository_manager.dart';
import 'package:hiiko/services/trail_download_service.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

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

class _StubTileRepositoryStatus extends TileRepositoryStatus {
  @override
  Map<String, RegionDownloadState> build() => {};
}

class _StubTrailLibrary extends TrailLibraryNotifier {
  _StubTrailLibrary(this._trails);
  final List<Trail> _trails;

  @override
  List<Trail> build() => _trails;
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

class _StubTrailDownloadServiceNotifier extends TrailDownloadServiceNotifier {
  _StubTrailDownloadServiceNotifier(this._service);
  final TrailDownloadService _service;

  @override
  TrailDownloadService build() => _service;
}

class _RecordingTrailDownloadService implements TrailDownloadService {
  final List<Trail> downloadedTrails = <Trail>[];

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
  }
}

RegionEntity _makeTestRegion() {
  final region = RegionEntity(
    path: 'europe.romania.muntenia',
    id: 'rec-muntenia',
    name: 'Muntenia',
    minLon: 25.0,
    minLat: 45.0,
    maxLon: 26.0,
    maxLat: 45.8,
    version: '2026-11',
    lastDownloadedVersion: '2026-11',
    vectorUrl: '/api/v1/regions/europe.romania.muntenia/download',
    vectorSize: 20 * 1024 * 1024,
    catalogStatus: CatalogStatus.ready,
  );
  region.vectorPackage.target = DownloadedTilePackageEntity(
    status: PackageStatus.downloaded,
    sizeBytesOnDisk: 20 * 1024 * 1024,
  );
  return region;
}

void main() {
  group('OfflineAutoUpdateCoordinator (CK-12)', () {
    late Directory tempDir;
    late SmartOutdoorPrefsStore store;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp(
        'offline_auto_update_coordinator_test_',
      );
      store = SmartOutdoorPrefsStore(directory: () async => tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('wifiOnly on cellular does NOT sync (executed == false)', () async {
      await store.save(
        const SmartOutdoorPrefs(
          offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.wifiOnly,
        ),
      );
      var syncCount = 0;
      final fixedNow = DateTime.utc(2026, 11, 26, 12, 0);

      final coordinator = OfflineAutoUpdateCoordinator(
        prefsStore: store,
        now: () => fixedNow,
        getConnectivity: () async => OfflineConnectivityType.cellular,
        syncOutdated: () async {
          syncCount++;
          return const OfflineSyncOutcome(
            updatedRegionsCount: 2,
            updatedMassifsCount: 1,
          );
        },
      );

      final result = await coordinator.runIfEligible();

      expect(result.executed, isFalse);
      expect(result.skipReason, 'wifiRequired');
      expect(syncCount, 0);
      expect((await store.load()).offlineLastAutoUpdateAtMs, isNull);
    });

    test(
      'wifiOnly on Wi-Fi with never checked (null or 0) syncs AND updates offlineLastAutoUpdateAtMs atomically in SmartOutdoorPrefsStore',
      () async {
        await store.save(
          const SmartOutdoorPrefs(
            offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.wifiOnly,
            offlineLastAutoUpdateAtMs: 0,
            sunModeEnabled: true,
          ),
        );
        var syncCount = 0;
        final fixedNow = DateTime.utc(2026, 11, 26, 12, 0);

        final coordinator = OfflineAutoUpdateCoordinator(
          prefsStore: store,
          now: () => fixedNow,
          getConnectivity: () async => OfflineConnectivityType.wifi,
          syncOutdated: () async {
            syncCount++;
            return const OfflineSyncOutcome(
              updatedRegionsCount: 3,
              updatedMassifsCount: 2,
            );
          },
        );

        final result = await coordinator.runIfEligible();

        expect(result.executed, isTrue);
        expect(result.skipReason, isNull);
        expect(result.updatedRegionsCount, 3);
        expect(result.updatedMassifsCount, 2);
        expect(result.checkedAtMs, fixedNow.millisecondsSinceEpoch);
        expect(syncCount, 1);

        final persisted = await store.load();
        expect(
          persisted.offlineLastAutoUpdateAtMs,
          fixedNow.millisecondsSinceEpoch,
        );
        // Atomic update preserves sibling prefs fields.
        expect(persisted.sunModeEnabled, isTrue);
      },
    );

    test(
      'wifiOnly on Wi-Fi with > 24h elapsed syncs AND updates offlineLastAutoUpdateAtMs',
      () async {
        final now = DateTime.utc(2026, 11, 26, 12, 0);
        final lastMs = now
            .subtract(const Duration(hours: 24, minutes: 1))
            .millisecondsSinceEpoch;
        await store.save(
          SmartOutdoorPrefs(
            offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.wifiOnly,
            offlineLastAutoUpdateAtMs: lastMs,
          ),
        );
        var syncCount = 0;

        final coordinator = OfflineAutoUpdateCoordinator(
          prefsStore: store,
          now: () => now,
          getConnectivity: () async => OfflineConnectivityType.wifi,
          syncOutdated: () async {
            syncCount++;
            return const OfflineSyncOutcome(
              updatedRegionsCount: 1,
              updatedMassifsCount: 1,
            );
          },
        );

        final result = await coordinator.runIfEligible();

        expect(result.executed, isTrue);
        expect(syncCount, 1);
        expect(
          (await store.load()).offlineLastAutoUpdateAtMs,
          now.millisecondsSinceEpoch,
        );
      },
    );

    test('< 24h since last update is throttled (syncCount == 0)', () async {
      final now = DateTime.utc(2026, 11, 26, 12, 0);
      final recentMs = now
          .subtract(const Duration(hours: 23, minutes: 59))
          .millisecondsSinceEpoch;
      await store.save(
        SmartOutdoorPrefs(
          offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.wifiOnly,
          offlineLastAutoUpdateAtMs: recentMs,
        ),
      );
      var syncCount = 0;

      final coordinator = OfflineAutoUpdateCoordinator(
        prefsStore: store,
        now: () => now,
        getConnectivity: () async => OfflineConnectivityType.wifi,
        syncOutdated: () async {
          syncCount++;
          return const OfflineSyncOutcome();
        },
      );

      final result = await coordinator.runIfEligible();

      expect(result.executed, isFalse);
      expect(result.skipReason, 'throttled');
      expect(syncCount, 0);
      expect((await store.load()).offlineLastAutoUpdateAtMs, recentMs);
    });

    test(
      'manual never triggers sync even on Wi-Fi with > 24h elapsed',
      () async {
        final now = DateTime.utc(2026, 11, 26, 12, 0);
        final oldMs = now
            .subtract(const Duration(days: 7))
            .millisecondsSinceEpoch;
        await store.save(
          SmartOutdoorPrefs(
            offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.manual,
            offlineLastAutoUpdateAtMs: oldMs,
          ),
        );
        var syncCount = 0;
        var probedConnectivity = false;

        final coordinator = OfflineAutoUpdateCoordinator(
          prefsStore: store,
          now: () => now,
          getConnectivity: () async {
            probedConnectivity = true;
            return OfflineConnectivityType.wifi;
          },
          syncOutdated: () async {
            syncCount++;
            return const OfflineSyncOutcome();
          },
        );

        final result = await coordinator.runIfEligible();

        expect(result.executed, isFalse);
        expect(result.skipReason, 'manualPolicy');
        expect(syncCount, 0);
        expect(probedConnectivity, isFalse);
      },
    );

    test(
      'wifiAndCellular on cellular with > 24h elapsed syncs cleanly',
      () async {
        final now = DateTime.utc(2026, 11, 26, 12, 0);
        final oldMs = now
            .subtract(const Duration(hours: 25))
            .millisecondsSinceEpoch;
        await store.save(
          SmartOutdoorPrefs(
            offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.wifiAndCellular,
            offlineLastAutoUpdateAtMs: oldMs,
          ),
        );
        var syncCount = 0;

        final coordinator = OfflineAutoUpdateCoordinator(
          prefsStore: store,
          now: () => now,
          getConnectivity: () async => OfflineConnectivityType.cellular,
          syncOutdated: () async {
            syncCount++;
            return const OfflineSyncOutcome(
              updatedRegionsCount: 1,
              updatedMassifsCount: 0,
            );
          },
        );

        final result = await coordinator.runIfEligible();

        expect(result.executed, isTrue);
        expect(result.skipReason, isNull);
        expect(result.updatedRegionsCount, 1);
        expect(result.updatedMassifsCount, 0);
        expect(syncCount, 1);
        expect(
          (await store.load()).offlineLastAutoUpdateAtMs,
          now.millisecondsSinceEpoch,
        );
      },
    );

    test('offline connectivity returns skipReason offline', () async {
      await store.save(
        const SmartOutdoorPrefs(
          offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.wifiAndCellular,
        ),
      );
      var syncCount = 0;

      final coordinator = OfflineAutoUpdateCoordinator(
        prefsStore: store,
        getConnectivity: () async => OfflineConnectivityType.none,
        syncOutdated: () async {
          syncCount++;
          return const OfflineSyncOutcome();
        },
      );

      final result = await coordinator.runIfEligible();

      expect(result.executed, isFalse);
      expect(result.skipReason, 'offline');
      expect(syncCount, 0);
    });

    test('missing syncOutdated returns skipReason noSyncFn', () async {
      await store.save(
        const SmartOutdoorPrefs(
          offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.wifiOnly,
        ),
      );

      final coordinator = OfflineAutoUpdateCoordinator(
        prefsStore: store,
        getConnectivity: () async => OfflineConnectivityType.wifi,
      );

      final result = await coordinator.runIfEligible();

      expect(result.executed, isFalse);
      expect(result.skipReason, 'noSyncFn');
      expect((await store.load()).offlineLastAutoUpdateAtMs, isNull);
    });

    test(
      'Riverpod offlineAutoUpdateCoordinatorProvider runs default syncOutdated on outdated regions and persists timestamp',
      () async {
        final outdatedRegion = _makeTestRegion()
          ..version = '2026-12'
          ..lastDownloadedVersion = '2026-11';
        final vectorUpdates = <String>[];
        final tileManager = TileRepositoryManager(
          _FakeStore(),
          Dio(),
          vectorDownloadOverride: (path, {onProgress}) async {
            vectorUpdates.add(path);
          },
        );
        final container = ProviderContainer(
          overrides: [
            smartOutdoorPrefsStoreProvider.overrideWithValue(store),
            offlineConnectivityProbeProvider.overrideWithValue(
              () async => OfflineConnectivityType.wifi,
            ),
            regionRepositoryProvider.overrideWithValue(
              _StubRegionRepository(const []),
            ),
            regionListNotifierProvider.overrideWith(
              () => _StubRegionListNotifier([outdatedRegion]),
            ),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary(const []),
            ),
            tileRepositoryManagerProvider.overrideWithValue(tileManager),
            trailDownloadServiceProvider.overrideWith(
              () => _StubTrailDownloadServiceNotifier(
                _RecordingTrailDownloadService(),
              ),
            ),
            massifFreeDiskBytesProvider.overrideWithValue(
              () async => 500 * 1024 * 1024,
            ),
            apiProvider.overrideWithValue(Dio()),
          ],
        );
        addTearDown(container.dispose);

        final coordinator = container.read(offlineAutoUpdateCoordinatorProvider);
        expect(coordinator, isA<OfflineAutoUpdateCoordinator>());

        final result = await coordinator.runIfEligible();
        expect(result.executed, isTrue);
        expect(result.updatedRegionsCount, 1);
        expect(vectorUpdates, ['europe.romania.muntenia']);
        expect((await store.load()).offlineLastAutoUpdateAtMs, isNotNull);
      },
    );
  });

  group('SettingsOfflineRegionsScreen K4-4 auto-update card', () {
    testWidgets(
      'renders offlineAutoUpdateTitle selector card and persists policy changes at 320px width without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = _MemorySmartOutdoorPrefsStore(
          const SmartOutdoorPrefs(
            offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.wifiOnly,
          ),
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
                () => _StubRegionListNotifier([_makeTestRegion()]),
              ),
              tileRepositoryStatusProvider.overrideWith(
                _StubTileRepositoryStatus.new,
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

        expect(find.text(l10n.offlineAutoUpdateTitle), findsOneWidget);
        expect(find.text(l10n.offlineAutoUpdateWifiOnly), findsOneWidget);
        expect(
          find.text(l10n.offlineAutoUpdateWifiAndCellular),
          findsOneWidget,
        );
        expect(find.text(l10n.offlineAutoUpdateManual), findsOneWidget);
        expect(find.text(l10n.offlineAutoUpdateFooter), findsOneWidget);
        expect(
          find.byKey(const ValueKey('offline-auto-update-last-checked')),
          findsOneWidget,
        );
        // Existing J4-3 offline profile card remains present and untouched.
        expect(find.text(l10n.offlineProfileTitle), findsOneWidget);

        // Tap Wi-Fi + Cellular and verify persistence.
        final cellularFinder = find.text(l10n.offlineAutoUpdateWifiAndCellular);
        await tester.ensureVisible(cellularFinder);
        await tester.tap(cellularFinder);
        await tester.pumpAndSettle();

        expect(
          store.current.offlineAutoUpdatePolicy,
          OfflineAutoUpdatePolicy.wifiAndCellular,
        );

        // Tap Manual only and verify persistence.
        final manualFinder = find.text(l10n.offlineAutoUpdateManual);
        await tester.ensureVisible(manualFinder);
        await tester.tap(manualFinder);
        await tester.pumpAndSettle();

        expect(
          store.current.offlineAutoUpdatePolicy,
          OfflineAutoUpdatePolicy.manual,
        );

        // Verify no RenderFlex overflow or layout exceptions occurred at 320px.
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders formatted offlineAutoUpdateLastChecked timestamp at 320px without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final checkedAt = DateTime.utc(2026, 11, 26, 10, 30);
        final store = _MemorySmartOutdoorPrefsStore(
          SmartOutdoorPrefs(
            offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.wifiOnly,
            offlineLastAutoUpdateAtMs: checkedAt.millisecondsSinceEpoch,
          ),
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
                () => _StubRegionListNotifier([_makeTestRegion()]),
              ),
              tileRepositoryStatusProvider.overrideWith(
                _StubTileRepositoryStatus.new,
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

        final lastCheckedWidget = tester.widget<Text>(
          find.byKey(const ValueKey('offline-auto-update-last-checked')),
        );
        expect(lastCheckedWidget.data, startsWith('Last checked: '));
        expect(lastCheckedWidget.data, isNot(contains('Never')));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
