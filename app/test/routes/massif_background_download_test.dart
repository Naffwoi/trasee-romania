import 'dart:async';
import 'dart:collection';

import 'package:background_downloader/background_downloader.dart'
    show DownloadTask, TaskStatus, TaskStatusUpdate;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:objectbox/objectbox.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/components/me/offline_download_progress_banner.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/region_download_state.dart';
import 'package:hiiko/models/region_hierarchy_row.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/me/me_public_hike_count_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/region/tile_repository_provider.dart';
import 'package:hiiko/provider/trail/trail_download_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/routes/me_screen.dart';
import 'package:hiiko/routes/settings_offline_regions_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/services/massif_offline_pack_service.dart';
import 'package:hiiko/services/trail_download_service.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class _FakeStore implements Store {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubRegionRepository extends RegionRepository {
  _StubRegionRepository() : super(Dio(), _FakeStore());

  @override
  Future<List<RegionHierarchyRow>> refreshCatalogAndFetchHierarchy() async =>
      const [];
}

class _StubRegionListNotifier extends RegionListNotifier {
  _StubRegionListNotifier(this._regions);
  final List<RegionEntity> _regions;

  @override
  List<RegionEntity> build() => _regions;
}

class _StubTileRepositoryStatus extends TileRepositoryStatus {
  @override
  Map<String, RegionDownloadState> build() => const {};
}

class _StubTrailLibrary extends TrailLibraryNotifier {
  _StubTrailLibrary(this._trails);
  final List<Trail> _trails;

  @override
  List<Trail> build() => _trails;
}

class _StubAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

class _StubEmergencyContact extends EmergencyContactNotifier {
  @override
  Future<EmergencyContact?> build() async => null;
}

class _StubTrailDownloadServiceNotifier extends TrailDownloadServiceNotifier {
  _StubTrailDownloadServiceNotifier(this._service);
  final TrailDownloadService _service;

  @override
  TrailDownloadService build() => _service;
}

class _MemoryPrefsStore extends SmartOutdoorPrefsStore {
  _MemoryPrefsStore(this._prefs);
  SmartOutdoorPrefs _prefs;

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

class _RecordingTrailDownloadService implements TrailDownloadService {
  final List<String> downloadedIds = <String>[];

  @override
  Future<void> downloadTrail(
    Trail trail, {
    CancelToken? cancelToken,
    void Function(int done, int total)? onProgress,
    List<Subcategory> subcategories = const [],
    String? savedByUserId,
    bool includePhotos = true,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: '/trails/${trail.id}'),
        reason: 'cancelled',
      );
    }
    downloadedIds.add(trail.id);
    onProgress?.call(1, 1);
  }
}

class _DeferredBackgroundMassifGateway
    implements BackgroundMassifDownloadGateway {
  final List<DownloadTask> startedTasks = <DownloadTask>[];
  final List<String> cancelledTaskIds = <String>[];
  Completer<TaskStatusUpdate>? activeCompleter;
  void Function(double progress)? activeOnProgress;
  bool shouldFailNext = false;

  @override
  Future<void> ensureStarted() async {}

  @override
  Future<TaskStatusUpdate> downloadArchive(
    DownloadTask task, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    startedTasks.add(task);
    activeOnProgress = onProgress;
    if (shouldFailNext) {
      shouldFailNext = false;
      return TaskStatusUpdate(task, TaskStatus.failed);
    }
    final completer = Completer<TaskStatusUpdate>();
    activeCompleter = completer;

    cancelToken?.whenCancel.then((_) {
      cancelledTaskIds.add(task.taskId);
      if (!completer.isCompleted) {
        completer.complete(TaskStatusUpdate(task, TaskStatus.canceled));
      }
    });

    // Emit initial 45% progress so tests can observe mid-flight state.
    onProgress?.call(0.45);
    return completer.future;
  }

  @override
  Future<bool> cancelTaskWithId(String taskId) async {
    cancelledTaskIds.add(taskId);
    final c = activeCompleter;
    if (c != null && !c.isCompleted && startedTasks.isNotEmpty) {
      c.complete(TaskStatusUpdate(startedTasks.last, TaskStatus.canceled));
    }
    return true;
  }
}

RegionEntity _bucegiRegion() {
  return RegionEntity(
    path: 'europe.romania.bucegi',
    id: 'reg-bucegi',
    name: 'Bucegi',
    minLon: 25.2,
    minLat: 45.2,
    maxLon: 25.8,
    maxLat: 45.7,
    version: '2026-11',
    vectorUrl: '/api/v1/regions/europe.romania.bucegi/download',
    vectorSize: 30 * 1024 * 1024,
    catalogStatus: CatalogStatus.ready,
  );
}

JournalStats _emptyStats() => JournalStats(
  year: 2026,
  hikesThisYear: 0,
  kmThisYear: 0,
  gainThisYear: 0,
  kmByYear: SplayTreeMap<int, double>(),
  months: [
    MonthCell(month: DateTime(2026, 11), hasHike: false, isFuture: false),
  ],
  monthStreak: 0,
  peaks: const [],
  massifIdsDone: const {},
  totalMassifs: kDefaultRomanianMassifs.length,
  partial: false,
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ro');
    await initializeDateFormatting('en');
  });

  group('S0-9 — Massif download survives leaving screen + Eu progress banner', () {
    testWidgets(
      'leaving SettingsOfflineRegionsScreen keeps massif download alive via background_downloader and shows live progress in MeScreen (Eu)',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final gateway = _DeferredBackgroundMassifGateway();
        final trailDownloader = _RecordingTrailDownloadService();
        final prefsStore = _MemoryPrefsStore(
          const SmartOutdoorPrefs(
            offlineIncludeDem: false,
            offlineIncludePhotos: false,
            offlineIncludeHighlights: false,
          ),
        );
        final bucegiTrail = Trail.empty().copyWith(
          id: 'trail-bucegi-1',
          name: 'Bușteni - Babele',
          location: 'Bucegi',
          lat: 45.43,
          lon: 25.47,
        );

        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            apiProvider.overrideWithValue(
              Dio(BaseOptions(baseUrl: 'https://hiiko.ro/api/v1')),
            ),
            onlineStatusProvider.overrideWithValue(true),
            smartOutdoorPrefsStoreProvider.overrideWithValue(prefsStore),
            regionRepositoryProvider.overrideWithValue(_StubRegionRepository()),
            regionListNotifierProvider.overrideWith(
              () => _StubRegionListNotifier([_bucegiRegion()]),
            ),
            tileRepositoryStatusProvider.overrideWith(
              _StubTileRepositoryStatus.new,
            ),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary([bucegiTrail]),
            ),
            downloadedTrailIdsProvider.overrideWithValue(const <String>{}),
            trailDownloadServiceProvider.overrideWith(
              () => _StubTrailDownloadServiceNotifier(trailDownloader),
            ),
            massifFreeDiskBytesProvider.overrideWithValue(
              () async => 1024 * 1024 * 1024,
            ),
            backgroundMassifDownloadGatewayProvider.overrideWithValue(gateway),
            journalStatsProvider.overrideWith((_) async => _emptyStats()),
            myHikesProvider.overrideWith((_) async => const []),
            mePublicHikeCountProvider.overrideWith((_) async => 0),
            emergencyContactProvider.overrideWith(_StubEmergencyContact.new),
          ],
        );
        addTearDown(container.dispose);

        Widget wrap(Widget home) => UncontrolledProviderScope(
          container: container,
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
            home: home,
          ),
        );

        // 1. Open SettingsOfflineRegionsScreen and tap Bucegi download.
        await tester.pumpWidget(wrap(const SettingsOfflineRegionsScreen()));
        await tester.pumpAndSettle();

        final downloadBtn = find.byKey(
          const ValueKey('massif-pack-download-bucegi'),
        );
        await tester.ensureVisible(downloadBtn);
        await tester.tap(downloadBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Gateway started a background_downloader task in the massif group.
        expect(gateway.startedTasks, hasLength(1));
        expect(gateway.startedTasks.first.group, kMassifPackDownloadGroup);
        expect(gateway.cancelledTaskIds, isEmpty);

        // 2. Leave SettingsOfflineRegionsScreen and open Eu (MeScreen).
        await tester.pumpWidget(wrap(const MeScreen()));
        await tester.pumpAndSettle();

        // Leaving the screen MUST NOT cancel the download.
        expect(gateway.cancelledTaskIds, isEmpty);
        expect(
          container.read(massifPackDownloadsProvider)['bucegi']?.isActive,
          isTrue,
        );

        // 3. Eu (MeScreen) renders the OfflineDownloadProgressBanner with progress.
        expect(find.byType(OfflineDownloadProgressBanner), findsOneWidget);
        expect(
          find.byKey(const ValueKey('me-offline-download-banner-bucegi')),
          findsOneWidget,
        );
        expect(find.textContaining('Bucegi'), findsWidgets);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);

        // 4. Complete the background archive download while on Eu.
        gateway.activeCompleter!.complete(
          TaskStatusUpdate(gateway.startedTasks.first, TaskStatus.complete),
        );
        await tester.pumpAndSettle();

        // Trail batch ran to completion and banner clears once finished.
        expect(trailDownloader.downloadedIds, ['trail-bucegi-1']);
        expect(
          find.byKey(const ValueKey('me-offline-download-banner-bucegi')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'cancelling from OfflineDownloadProgressBanner in MeScreen cancels the background_downloader task',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final gateway = _DeferredBackgroundMassifGateway();
        final prefsStore = _MemoryPrefsStore(
          const SmartOutdoorPrefs(
            offlineIncludeDem: false,
            offlineIncludePhotos: false,
            offlineIncludeHighlights: false,
          ),
        );

        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            apiProvider.overrideWithValue(
              Dio(BaseOptions(baseUrl: 'https://hiiko.ro/api/v1')),
            ),
            onlineStatusProvider.overrideWithValue(true),
            smartOutdoorPrefsStoreProvider.overrideWithValue(prefsStore),
            regionListNotifierProvider.overrideWith(
              () => _StubRegionListNotifier([_bucegiRegion()]),
            ),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary(const []),
            ),
            downloadedTrailIdsProvider.overrideWithValue(const <String>{}),
            trailDownloadServiceProvider.overrideWith(
              () => _StubTrailDownloadServiceNotifier(
                _RecordingTrailDownloadService(),
              ),
            ),
            massifFreeDiskBytesProvider.overrideWithValue(
              () async => 1024 * 1024 * 1024,
            ),
            backgroundMassifDownloadGatewayProvider.overrideWithValue(gateway),
            journalStatsProvider.overrideWith((_) async => _emptyStats()),
            myHikesProvider.overrideWith((_) async => const []),
            mePublicHikeCountProvider.overrideWith((_) async => 0),
            emergencyContactProvider.overrideWith(_StubEmergencyContact.new),
          ],
        );
        addTearDown(container.dispose);

        unawaited(
          container
              .read(massifPackDownloadsProvider.notifier)
              .startDownload(
                massif: kDefaultRomanianMassifs.firstWhere(
                  (m) => m.id == 'bucegi',
                ),
                trails: const [],
                regions: [_bucegiRegion()],
                downloadedIds: const {},
                profile: const OfflineDownloadProfile(
                  includeDem: false,
                  includePhotos: false,
                  includeHighlights: false,
                ),
              ),
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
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
              home: const MeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final cancelBtn = find.byKey(
          const ValueKey('me-offline-download-cancel-bucegi'),
        );
        expect(cancelBtn, findsOneWidget);
        await tester.tap(cancelBtn);
        await tester.pumpAndSettle();

        expect(gateway.cancelledTaskIds, isNotEmpty);
        expect(
          find.byKey(const ValueKey('me-offline-download-banner-bucegi')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'failed background download surfaces error banner in MeScreen with working Retry action',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final gateway = _DeferredBackgroundMassifGateway()
          ..shouldFailNext = true;
        final prefsStore = _MemoryPrefsStore(
          const SmartOutdoorPrefs(
            offlineIncludeDem: false,
            offlineIncludePhotos: false,
            offlineIncludeHighlights: false,
          ),
        );

        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            apiProvider.overrideWithValue(
              Dio(BaseOptions(baseUrl: 'https://hiiko.ro/api/v1')),
            ),
            onlineStatusProvider.overrideWithValue(true),
            smartOutdoorPrefsStoreProvider.overrideWithValue(prefsStore),
            regionListNotifierProvider.overrideWith(
              () => _StubRegionListNotifier([_bucegiRegion()]),
            ),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary(const []),
            ),
            downloadedTrailIdsProvider.overrideWithValue(const <String>{}),
            trailDownloadServiceProvider.overrideWith(
              () => _StubTrailDownloadServiceNotifier(
                _RecordingTrailDownloadService(),
              ),
            ),
            massifFreeDiskBytesProvider.overrideWithValue(
              () async => 1024 * 1024 * 1024,
            ),
            backgroundMassifDownloadGatewayProvider.overrideWithValue(gateway),
            journalStatsProvider.overrideWith((_) async => _emptyStats()),
            myHikesProvider.overrideWith((_) async => const []),
            mePublicHikeCountProvider.overrideWith((_) async => 0),
            emergencyContactProvider.overrideWith(_StubEmergencyContact.new),
          ],
        );
        addTearDown(container.dispose);

        final failedFuture = container
            .read(massifPackDownloadsProvider.notifier)
            .startDownload(
              massif: kDefaultRomanianMassifs.firstWhere(
                (m) => m.id == 'bucegi',
              ),
              trails: const [],
              regions: [_bucegiRegion()],
              downloadedIds: const {},
              profile: const OfflineDownloadProfile(
                includeDem: false,
                includePhotos: false,
                includeHighlights: false,
              ),
            );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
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
              home: const MeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await failedFuture;
        final l10n = lookupAppLocalizations(const Locale('ro'));
        expect(find.text(l10n.massifDownloadBannerFailed('Bucegi')), findsOneWidget);

        // Tap Retry -> restarts download in background gateway.
        await tester.tap(
          find.byKey(const ValueKey('me-offline-download-retry-bucegi')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(gateway.startedTasks, hasLength(2));
        expect(
          container.read(massifPackDownloadsProvider)['bucegi']?.isActive,
          isTrue,
        );

        // Finish retry cleanly.
        gateway.activeCompleter!.complete(
          TaskStatusUpdate(gateway.startedTasks.last, TaskStatus.complete),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('me-offline-download-banner-bucegi')),
          findsNothing,
        );
      },
    );
  });
}
