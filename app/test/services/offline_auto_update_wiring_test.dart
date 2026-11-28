import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:objectbox/objectbox.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/region_download_state.dart';
import 'package:hiiko/models/region_hierarchy_row.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/main.dart' show AppSyncDrainController;
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/region/tile_repository_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/routes/settings_offline_regions_screen.dart';
import 'package:hiiko/services/offline_auto_update_coordinator.dart';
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
  @override
  List<RegionEntity> build() => const [];
}

class _StubTileRepositoryStatus extends TileRepositoryStatus {
  @override
  Map<String, RegionDownloadState> build() => const {};
}

class _StubTrailLibrary extends TrailLibraryNotifier {
  @override
  List<Trail> build() => const [];
}

class _StubAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;

  @override
  Future<void> retryPendingValidation() async {}
}

class _StubTrailSync extends TrailSync {
  @override
  Set<String> build() => const {};

  @override
  Future<void> drainIfOnline() async {}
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

void main() {
  group('S0-10 — Offline auto-update lifecycle wiring in main.dart', () {
    test(
      'AppSyncDrainController.onAppResumed triggers OfflineAutoUpdateCoordinator.runIfEligible even for guest/unvalidated session',
      () async {
        final fixedNow = DateTime.utc(2026, 11, 26, 14, 0);
        final prefsStore = _MemorySmartOutdoorPrefsStore(
          const SmartOutdoorPrefs(
            offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.wifiOnly,
          ),
        );
        var syncCalls = 0;

        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            trailSyncProvider.overrideWith(_StubTrailSync.new),
            smartOutdoorPrefsStoreProvider.overrideWithValue(prefsStore),
            offlineAutoUpdateCoordinatorProvider.overrideWithValue(
              OfflineAutoUpdateCoordinator(
                prefsStore: prefsStore,
                now: () => fixedNow,
                getConnectivity: () async => OfflineConnectivityType.wifi,
                syncOutdated: () async {
                  syncCalls++;
                  return const OfflineSyncOutcome(updatedRegionsCount: 1);
                },
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final controller = AppSyncDrainController.forContainer(container);
        addTearDown(controller.dispose);

        controller.onAppResumed();
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(syncCalls, 1);
        expect(
          prefsStore.current.offlineLastAutoUpdateAtMs,
          fixedNow.millisecondsSinceEpoch,
        );
      },
    );

    test(
      'AppSyncDrainController triggers OfflineAutoUpdateCoordinator.runIfEligible when onlineStatusProvider transitions false -> true',
      () async {
        final fixedNow = DateTime.utc(2026, 11, 26, 15, 30);
        final prefsStore = _MemorySmartOutdoorPrefsStore(
          const SmartOutdoorPrefs(
            offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.wifiOnly,
          ),
        );
        var syncCalls = 0;

        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            trailSyncProvider.overrideWith(_StubTrailSync.new),
            smartOutdoorPrefsStoreProvider.overrideWithValue(prefsStore),
            offlineAutoUpdateCoordinatorProvider.overrideWithValue(
              OfflineAutoUpdateCoordinator(
                prefsStore: prefsStore,
                now: () => fixedNow,
                getConnectivity: () async => OfflineConnectivityType.wifi,
                syncOutdated: () async {
                  syncCalls++;
                  return const OfflineSyncOutcome(updatedMassifsCount: 1);
                },
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final controller = AppSyncDrainController.forContainer(container);
        addTearDown(controller.dispose);

        // Transition offline -> online (connectivity change).
        container.read(onlineStatusProvider.notifier).markOffline();
        expect(syncCalls, 0);

        container.read(onlineStatusProvider.notifier).markOnline();
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(syncCalls, 1);
        expect(
          prefsStore.current.offlineLastAutoUpdateAtMs,
          fixedNow.millisecondsSinceEpoch,
        );
      },
    );
  });

  group('S0-10 — SettingsOfflineRegionsScreen Ultima verificare + ARB key', () {
    testWidgets(
      'shows offlineAutoUpdateNever when never checked and updates to formatted timestamp after runIfEligible completes',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixedNow = DateTime.utc(2026, 11, 26, 16, 45);
        final prefsStore = _MemorySmartOutdoorPrefsStore(
          const SmartOutdoorPrefs(
            offlineAutoUpdatePolicy: OfflineAutoUpdatePolicy.wifiOnly,
          ),
        );

        final container = ProviderContainer(
          overrides: [
            smartOutdoorPrefsStoreProvider.overrideWithValue(prefsStore),
            onlineStatusProvider.overrideWithValue(true),
            regionRepositoryProvider.overrideWithValue(_StubRegionRepository()),
            regionListNotifierProvider.overrideWith(
              _StubRegionListNotifier.new,
            ),
            tileRepositoryStatusProvider.overrideWith(
              _StubTileRepositoryStatus.new,
            ),
            trailLibraryProvider.overrideWith(_StubTrailLibrary.new),
            downloadedTrailIdsProvider.overrideWithValue(const <String>{}),
            offlineAutoUpdateCoordinatorProvider.overrideWith((ref) {
              return OfflineAutoUpdateCoordinator(
                prefsStore: prefsStore,
                now: () => fixedNow,
                getConnectivity: () async => OfflineConnectivityType.wifi,
                persistLastUpdatedAtMs: (epochMs) => ref
                    .read(smartOutdoorPrefsProvider.notifier)
                    .setOfflineLastAutoUpdateAtMs(epochMs),
                syncOutdated: () async =>
                    const OfflineSyncOutcome(updatedRegionsCount: 1),
              );
            }),
          ],
        );
        addTearDown(container.dispose);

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
              home: const SettingsOfflineRegionsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final l10nRo = lookupAppLocalizations(const Locale('ro'));
        final lastCheckedFinder = find.byKey(
          const ValueKey('offline-auto-update-last-checked'),
        );
        expect(
          tester.widget<Text>(lastCheckedFinder).data,
          l10nRo.offlineAutoUpdateLastChecked(l10nRo.offlineAutoUpdateNever),
        );

        // Run coordinator -> "Ultima verificare" updates from the result.
        final result = await container
            .read(offlineAutoUpdateCoordinatorProvider)
            .runIfEligible();
        expect(result.executed, isTrue);
        await tester.pumpAndSettle();

        final updatedText = tester.widget<Text>(lastCheckedFinder).data!;
        expect(updatedText, isNot(contains(l10nRo.offlineAutoUpdateNever)));
        expect(updatedText, startsWith('Ultima verificare: '));
      },
    );
  });
}
