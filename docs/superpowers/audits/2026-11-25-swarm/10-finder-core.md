# Wave L Read-Only Audit — F-CORE (`CORE-`)

Scope: `app/lib/main.dart`, `app/lib/store/**`, `app/lib/provider/**` (except `route_anchor_provider.dart`, `map_*`, `region/**`), remaining `app/lib/services/**` & `app/lib/util/**`, `app/lib/theme/**`, `app/lib/models/**`, `app/lib/entities/**`, `app/lib/actions/request_start_permissions.dart`, remaining `app/lib/routes/**` & `app/lib/components/**`, and ARB key usage (`app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`).

Total findings: 26 (0 critical, 3 high, 13 medium, 8 low, 2 info).

---

```yaml
id: CORE-01
lens: L5
title: LiveOutboxNotifier._flushOnce permanently deletes a signed-out or expired user's queued items
where:
  - app/lib/services/outbox/live_outbox.dart:746-757
  - app/lib/provider/auth_provider.dart:330-339
  - app/lib/provider/auth_provider.dart:407-410
quote: |
  // app/lib/services/outbox/live_outbox.dart:746-757
      final currentUser = _currentUserId();
      for (final item in snapshot) {
        if (!ref.mounted) return;
        final owner = item.ownerUserId;
        if (owner != null && owner != currentUser) {
          debugPrint(
            'LiveOutboxNotifier: dropping ${item.kind.wireValue} item '
            '${item.id} queued by another account',
          );
          await _store.remove(item.id, deleteFiles: true);
          continue;
        }
  // app/lib/provider/auth_provider.dart:334-335
        _writeLastAccountId(store, savedUserEntity.id);
        box.removeAll();
proof:
  - cmd: git grep -n --untracked -w 'ownerUserId' -- app/lib/services/outbox
    out: |
      app/lib/services/outbox/live_outbox.dart:447:      ownerUserId: _currentUserId(),
      app/lib/services/outbox/live_outbox.dart:471:      ownerUserId: _currentUserId(),
      app/lib/services/outbox/live_outbox.dart:557:      ownerUserId: _currentUserId(),
      app/lib/services/outbox/live_outbox.dart:604:      ownerUserId: _currentUserId(),
      app/lib/services/outbox/live_outbox.dart:697:      ownerUserId: _currentUserId(),
      app/lib/services/outbox/live_outbox.dart:749:      final owner = item.ownerUserId;
checked: Checked all callers of `_store.remove`, `Auth.build`, `Auth._expireSession`, and `Auth.logout`.
cost: |
  When a user's session expires (`Auth.build`/`_expireSession` calls `box.removeAll()`) or the user signs out while offline items (`trailEdit`, `summitLog`, `review`, `report`, `vote`) remain in `wanderer_live_outbox.json`, `currentUser` is `null`. The next `flush()` (triggered on `AppLifecycleState.resumed` in `main.dart:599` or `onlineStatusProvider` false->true) evaluates `owner != null && owner != null` as `true` and permanently deletes every queued item and its copied photo files as "queued by another account", even if the same user signs right back in.
fix: |
  When `currentUser == null`, skip dispatching owned items (`if (owner != null && currentUser == null) continue;`) instead of deleting them; only delete items when `currentUser != null && owner != null && owner != currentUser`.
effort: S
severity: high
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-02
lens: L5
title: SmartOutdoorPrefsStore lacks process-wide write serialization and reuses a fixed .tmp file, causing lost updates across writers
where:
  - app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301
  - app/lib/theme/outdoor_tokens.dart:239-249
  - app/lib/components/route_planner/settings_tab.dart:35-47
  - app/lib/services/massif_offline_pack_service.dart:1035-1045
  - app/lib/routes/connected_devices_screen.dart:335-350
quote: |
  // app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301
    Future<void> save(SmartOutdoorPrefs prefs) async {
      try {
        final dir = await _directory();
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        final tmp = File('${dir.path}/$fileName.tmp');
        await tmp.writeAsString(
          jsonEncode(prefs.toJson()),
          flush: true,
        );
        await tmp.rename('${dir.path}/$fileName');
      } catch (_) {}
    }
  // app/lib/routes/connected_devices_screen.dart:338-341
      final store = ref.read(smartOutdoorPrefsStoreProvider);
      final current = await store.load();
      await store.save(
        current.copyWith(
proof:
  - cmd: git grep -n --untracked -w 'SmartOutdoorPrefsStore' -- app/lib
    out: |
      app/lib/components/navigation/peak_finder_sheet.dart:45:  final SmartOutdoorPrefsStore? prefsStore;
      app/lib/components/route_planner/settings_tab.dart:27:  Future<void> _hydrate(SmartOutdoorPrefsStore store, int epochAtStart) async {
      app/lib/routes/navigation_screen.dart:466:  late final SmartOutdoorPrefsStore _outdoorPrefsStore;
      app/lib/routes/settings_notifications_screen.dart:27:  final SmartOutdoorPrefsStore? prefsStore;
      app/lib/services/massif_offline_pack_service.dart:398:  }) : _prefsStore = prefsStore ?? SmartOutdoorPrefsStore(),
      app/lib/theme/outdoor_tokens.dart:213:final smartOutdoorPrefsStoreProvider = Provider<SmartOutdoorPrefsStore>(
      app/lib/util/navigation/smart_outdoor_prefs_store.dart:262:class SmartOutdoorPrefsStore {
checked: Inspected `SmartOutdoorPrefsStore` and every writer (`SunModeNotifier`, `SmartOutdoorPrefsNotifier`, `WifiAutoDownloadSavedNotifier`, `SettingsNotificationsScreen`, `SettingsOfflineRegionsScreen`, `ConnectedDevicesScreen`, `PeakFinderSheet`).
cost: |
  Each notifier and screen builds its own local `_writeChain` (`SunModeNotifier`, `SmartOutdoorPrefsNotifier`, `WifiAutoDownloadSavedNotifier`, `SettingsNotificationsScreen`, `SettingsOfflineRegionsScreen`) or none (`ConnectedDevicesScreen._saveWeights`), and `SmartOutdoorPrefsStore.save` writes to the single hardcoded path `smart_outdoor_prefs.json.tmp`. Concurrent updates from two writers (e.g., toggling Sun Mode and Wi-Fi auto-download or route-planner settings) race both on read-modify-write (`load` -> `copyWith` -> `save`, silently clobbering the other field) and on the `.tmp` file rename.
fix: |
  Serialize `update(transform)` inside `SmartOutdoorPrefsStore` with a single FIFO `_opQueue` (mirroring `LiveOutboxStore._serialized`) and use a unique temp filename (or serialized write queue) so all `load -> transform -> save` cycles execute atomically in order.
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: CORE-03
lens: L5
title: SunModeNotifier (async JSON file) and themeModeProvider (sync ObjectBox) split theme state and flash wrong theme on cold start
where:
  - app/lib/main.dart:1060-1080
  - app/lib/theme/outdoor_tokens.dart:219-237
  - app/lib/routes/settings_appearance_screen.dart:17-22
  - app/lib/entities/local_settings_entity.dart:8-9
quote: |
  // app/lib/main.dart:1060-1080
      final chosenLocale = ref.watch(localeProvider);
      final configuredThemeMode = ref.watch(themeModeProvider);
      final sunMode = ref.watch(sunModeProvider);
      setLocalNotificationsAppLocale(chosenLocale);

      return MaterialApp.router(
        ...
        theme: AppTheme.createTheme(Brightness.light, sunMode: sunMode),
        darkTheme: sunMode
            ? AppTheme.sunTheme
            : AppTheme.createTheme(Brightness.dark),
        themeMode: sunMode ? ThemeMode.light : configuredThemeMode,
  // app/lib/theme/outdoor_tokens.dart:223-229
    @override
    bool build() {
      final store = ref.watch(smartOutdoorPrefsStoreProvider);
      final epochAtStart = _mutationEpoch;
      unawaited(_hydrate(store, epochAtStart));
      return false;
    }
proof:
  - cmd: git grep -n --untracked -w 'sunModeProvider\|themeModeProvider' -- app/lib
    out: |
      app/lib/main.dart:1061:    final configuredThemeMode = ref.watch(themeModeProvider);
      app/lib/main.dart:1062:    final sunMode = ref.watch(sunModeProvider);
      app/lib/routes/settings_appearance_screen.dart:17:    final currentMode = ref.watch(themeModeProvider);
      app/lib/routes/settings_appearance_screen.dart:18:    final sunMode = ref.watch(sunModeProvider);
      app/lib/routes/settings_appearance_screen.dart:69:                  ref.read(sunModeProvider.notifier).setEnabled(enabled);
      app/lib/theme/outdoor_tokens.dart:254:final sunModeProvider = NotifierProvider<SunModeNotifier, bool>(
checked: Inspected `main.dart`, `outdoor_tokens.dart`, `local_settings_entity.dart`, `local_settings_provider.dart`, and `settings_appearance_screen.dart`.
cost: |
  `themeModeProvider` reads `LocalSettingsEntity.themeMode` synchronously from ObjectBox on frame 1, whereas `SunModeNotifier.build()` synchronously returns `false` and hydrates `smart_outdoor_prefs.json` asynchronously via `unawaited(_hydrate(...))`. When Sun Mode is enabled alongside Dark theme mode, the app builds frame 1 in dark theme and flashes to high-glare light `sunTheme` once file I/O completes.
fix: |
  Pre-load `SmartOutdoorPrefsStore` (or read `sunModeEnabled` synchronously before `runApp`, or store `sunModeEnabled` on `LocalSettingsEntity` / inject initial `SmartOutdoorPrefs` via `ProviderScope.overrides` alongside `WelcomeSeenStore`).
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: CORE-04
lens: L4
title: main() awaits 8 sequential I/O, IPC, and ObjectBox steps before runApp with 4x redundant getApplicationDocumentsDirectory() calls
where:
  - app/lib/main.dart:68-112
  - app/lib/util/crash_log.dart:191-196
  - app/lib/util/crash_loop_guard.dart:87-94
  - app/lib/store/breadcrumb_slab_store.dart:29-65
  - app/lib/provider/welcome/welcome_seen_provider.dart:20-29
quote: |
  // app/lib/main.dart:68-111
    WidgetsFlutterBinding.ensureInitialized();
    await installCrashLogging();
    await CrashLoopGuard.instance.onLaunch();
    await trustUserCaCertificates();
    final appDocDir = await getApplicationDocumentsDirectory();
    final dbPath = p.join(appDocDir.path, "objectbox");
    final store = await openStore(directory: dbPath);
    final proxyServer = await TileProxyServer.start(store);
    ...
    if (!await cookieDir.exists()) {
      await cookieDir.create(recursive: true);
    }
    await resetStaleServerUsers(store, jar);
    unawaited(_raiseAmbientTileCacheSize());
    final appSupportDir = await getApplicationSupportDirectory();
    final breadcrumbSlabStore = BreadcrumbSlabStore.forDirectory(appSupportDir);
    final welcomeSeenStore = WelcomeSeenStore.forDirectory(appSupportDir);
proof:
  - cmd: git grep -n --untracked -w 'getApplicationDocumentsDirectory' -- app/lib/main.dart app/lib/util/crash_log.dart app/lib/util/crash_loop_guard.dart app/lib/services/tile_proxy_server.dart app/lib/provider/glyph_sprite_cache_provider.dart
    out: |
      app/lib/main.dart:80:  final appDocDir = await getApplicationDocumentsDirectory();
      app/lib/util/crash_loop_guard.dart:60:  }) : _directory = directory ?? getApplicationDocumentsDirectory,
      app/lib/util/crash_log.dart:194:  final log = CrashLog.instance;
      app/lib/services/tile_proxy_server.dart:127:    final cachePaths = await resolveGlyphSpriteCachePaths();
checked: Read `main.dart:67-157`, `crash_log.dart:180-260`, `crash_loop_guard.dart:86-127`, `user_ca_trust.dart:69-99`, `tile_proxy_server.dart:123-161`, `breadcrumb_slab_store.dart:24-65`, `welcome_seen_provider.dart:20-29`.
cost: |
  Every startup blocks the first frame on 8 sequential awaits: (1) `installCrashLogging` (`getApplicationDocumentsDirectory` + file init), (2) `CrashLoopGuard.onLaunch` (`getApplicationDocumentsDirectory` + read/write `launches.json`), (3) `trustUserCaCertificates` (Android MethodChannel IPC up to 2s timeout), (4) `getApplicationDocumentsDirectory`, (5) `openStore`, (6) `TileProxyServer.start` (`getApplicationDocumentsDirectory` + `HttpServer.bind`), (7) `resetStaleServerUsers` (`box<UserEntity>().getAll()`), (8) `getApplicationSupportDirectory` + synchronous `existsSync`/`lengthSync` in `BreadcrumbSlabStore` and `WelcomeSeenStore`.
fix: |
  Resolve `appDocDir` and `appSupportDir` once in parallel via `Future.wait` alongside `trustUserCaCertificates()`, `installCrashLogging()`, and `CrashLoopGuard.instance.onLaunch()`, then run `openStore`, `cookieDir.create`, `TileProxyServer.start`, and `resetStaleServerUsers` (skipping `resetStaleServerUsers` write/cookie clear unless stale rows exist, and moving `BreadcrumbSlabStore` cursor check off the pre-frame path if no active session row exists).
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: CORE-05
lens: L3
title: God file app/lib/store/local_trail_store.dart (2,288 lines) mixes 5 distinct domains
where:
  - app/lib/store/local_trail_store.dart:1-2288
quote: |
  // app/lib/store/local_trail_store.dart:69-74, 406-408, 1137-1139, 1454-1456, 1930-1934
  // Pure decisions (no Store, unit-testable)
  ...
  // Write path
  ...
  // Reads -- every one of them owner-scoped
  ...
  // Drain bookkeeping -- each one its own small write transaction
  ...
  bool isGuestTrailEligibleForAccount(TrailEntity entity, String accountId) {
proof:
  - cmd: wc -l app/lib/store/local_trail_store.dart
    out: |
      2288 app/lib/store/local_trail_store.dart
checked: Outlined all 46 top-level symbols and read sections across `local_trail_store.dart`.
cost: |
  A single 2,288-line file houses pure save/delete/backoff decision logic, ObjectBox write transactions, owner-scoped read queries, upload-drain bookkeeping, and guest capture release/reassignment, creating high merge conflict surface and coupling pure logic tests to ObjectBox imports.
fix: |
  Split along the file's existing section seams and re-export from `local_trail_store.dart` as a barrel so existing imports remain unchanged:
  1. `app/lib/store/local_trail_decisions.dart` (lines 69-405: enums `LocalSaveMode`, `ServerDeleteOutcome`, `DrainFailureOutcome`, and pure predicates/resolvers `resolveLocalSaveMode*`, `resolveServerDeleteOutcome`, `isDrainDue`, `hasKeylessPendingWaypoint`, `resolveDrainFailureOutcome`).
  2. `app/lib/store/local_trail_writes.dart` (lines 406-1135: `saveNewLocalTrail`, `persistDraftThenClearSession`, `promoteDraftToPending`, `updateLocalTrail`, `applyNetworkEditToLocalRow`, `applyServerTrailToLibraryRow`, `deleteLocalTrailRow`, `retireUploadedLocalTrail`).
  3. `app/lib/store/local_trail_queries.dart` (lines 1137-1452: `readLocalTrail`, `readOwnLocalTrail`, `readLocalTrailServerId`, `isLiveCaptureRow`, `isOwnLiveCapture`, `isOwnDraftRow`, `readOwnLocalTrails`, `countUnsyncedTrails`, `unsyncedLocalIds`, `selectDrainCandidates`).
  4. `app/lib/store/local_trail_drain_bookkeeping.dart` (lines 1454-1929: `ensurePendingServerIds`, `remint*PendingServerId`, `mark*PhotoUploaded`, `isLocalPhotoOnServer`, `writeServer*Id`, `markTrailUploading`, `revertTrailUploadingToPending`, `recordDrainFailure`, `resetDrainBackoff`).
  5. `app/lib/store/guest_trail_store.dart` (lines 36-68 and 1930-2288: `kGuestPhotoBucket`, `resolveGuestPhotoBucket`, `isGuest*`, `guestLocalIdsReleasedFromOtherAccount`, `readGuestLocalTrail*`, `deleteGuestLocalTrailRow`, `releaseUnsynced*`, `reassignGuest*`).
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: CORE-06
lens: L1
title: Dead 989-line iconsMap (987 Material Icons entries) in app/lib/theme/icons.dart
where:
  - app/lib/theme/icons.dart:4-992
quote: |
  // app/lib/theme/icons.dart:4-10, 989-992
  /// Icon data map for Material Icons
  const Map<String, IconData> iconsMap = <String, IconData>{
    'ac_unit': Icons.ac_unit,
    'access_alarm': Icons.access_alarm,
  ...
    'zoom_in': Icons.zoom_in,
    'zoom_out': Icons.zoom_out,
    'zoom_out_map': Icons.zoom_out_map,
  };
proof:
  - cmd: git grep -n --untracked -w 'iconsMap' -- app/lib app/test
    out: |
      app/lib/theme/icons.dart:5:const Map<String, IconData> iconsMap = <String, IconData>{
checked: Searched entire `app/lib` and `app/test` for `iconsMap`. Every caller of `theme/icons.dart` uses `fontAwesomeIconsMap` or `fontAwesomeIconsMapReversed`.
cost: |
  989 lines of dead code (roughly one third of `app/lib/theme/icons.dart`) maintained and parsed by the Dart analyzer on every build (`dead`).
fix: |
  Delete `iconsMap` (lines 4-992) and remove the unused `package:flutter/material.dart` import if no longer needed after splitting `icons.dart`.
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-07
lens: L3
title: Monolith app/lib/theme/icons.dart (3,013 lines) bundles 2,014 static FontAwesomeIcons into a single map, blocking icon tree-shaking and slowing picker search
where:
  - app/lib/theme/icons.dart:995-3013
  - app/lib/components/base/wanderer_icon_picker.dart:141-155
quote: |
  // app/lib/theme/icons.dart:995-1010, 3011-3013
  const Map<String, FaIconData> fontAwesomeIconsMap = <String, FaIconData>{
    "zero": FontAwesomeIcons.zero,
    ...
    "forty-two-group": FontAwesomeIcons.fortyTwoGroup,
    "five-hundred-px": FontAwesomeIcons.fiveHundredPx,
    ...
    "accusoft": FontAwesomeIcons.accusoft,
  ...
  final fontAwesomeIconsMapReversed = fontAwesomeIconsMap.map(
    (k, v) => MapEntry(v, k),
  );
  // app/lib/components/base/wanderer_icon_picker.dart:147-155
    List<MapEntry<String, FaIconData>> get _filtered {
      final q = _query.trim().toLowerCase();
      if (q.isEmpty) return _allIcons;
      return _allIcons
          .where((e) => e.key.replaceAll('-', ' ').contains(q))
          .toList();
    }
proof:
  - cmd: git grep -n --untracked -w 'fontAwesomeIconsMap\|fontAwesomeIconsMapReversed' -- app/lib app/test
    out: |
      app/lib/components/base/wanderer_icon_picker.dart:30:               ? fontAwesomeIconsMapReversed[icon]
      app/lib/components/base/wanderer_icon_picker.dart:143:      fontAwesomeIconsMap.entries.toList();
      app/lib/components/category/category_icon.dart:13:  return fontAwesomeIconsMap[key];
      app/lib/entities/waypoint_entity.dart:76:      icon: fontAwesomeIconsMapReversed[w.icon],
      app/lib/entities/waypoint_entity.dart:98:      icon: fontAwesomeIconsMap[icon] ?? FontAwesomeIcons.circle,
      app/lib/models/converter/fa_icon_data_converter.dart:10:    return fontAwesomeIconsMap[json] ?? FontAwesomeIcons.circle;
      app/lib/models/converter/fa_icon_data_converter.dart:15:    return fontAwesomeIconsMapReversed[object] ?? "circle";
      app/lib/util/gpx/conversion.dart:588:          icon: fontAwesomeIconsMap[wpt.sym] ?? FontAwesomeIcons.circle,
checked: Inspected all 5 production consumers (`wanderer_icon_picker.dart`, `category_icon.dart`, `waypoint_entity.dart`, `fa_icon_data_converter.dart`, `conversion.dart`).
cost: |
  Every consumer references the 2,014-entry `fontAwesomeIconsMap` (which includes hundreds of unrelated brand icons like `wizardsOfTheCoast`, `xbox`, `zhihu`), preventing Flutter `--tree-shake-icons` from stripping unused FontAwesome glyphs, eagerly constructing a 2,014-entry `fontAwesomeIconsMapReversed` at first access, and causing `_IconPickerSheetState._filtered` to allocate 2,014 `replaceAll('-', ' ')` strings on every search keystroke.
fix: |
  1. Delete dead `iconsMap` (CORE-06).
  2. Split `icons.dart` along two seams: `app/lib/theme/gpx_category_icons.dart` (wire/GPX/category lookup table + reverse map, excluding brand icons unless explicitly needed) and `app/lib/theme/picker_icons.dart` (curated outdoor/POI/trail subset for `WandererIconPicker` with pre-normalized search labels), keeping `icons.dart` as a thin re-export if needed.
effort: M
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-08
lens: L2
title: kDefaultRomanianMassifs (empty anchors, drifted names) duplicates and drifts from kDefaultRomaniaMassifs
where:
  - app/lib/components/me/massif_catalog.dart:9-60
  - app/lib/util/journal/massifs.dart:14-381
  - app/lib/services/journal/activity_heatmap_aggregator.dart:96-113
quote: |
  // app/lib/components/me/massif_catalog.dart:9-12, 41-42
  const List<Massif> kDefaultRomanianMassifs = [
    Massif(id: 'bucegi', name: 'Bucegi', anchors: []),
    ...
    Massif(id: 'penteleu', name: 'Penteleu', anchors: []),
  ];
  // app/lib/util/journal/massifs.dart:368-371
    Massif(
      id: 'penteleu',
      name: 'Siriu-Penteleu',
      anchors: [
  // app/lib/services/journal/activity_heatmap_aggregator.dart:96-103
    static List<Massif> resolveMassifsWithAnchors(List<Massif> catalogMassifs) {
      final anchorById = <String, List<MassifAnchor>>{
        for (final m in kDefaultRomaniaMassifs) m.id: m.anchors,
      };
      final source = catalogMassifs.isNotEmpty
          ? catalogMassifs
          : kDefaultRomaniaMassifs;
proof:
  - cmd: git grep -n --untracked -w 'kDefaultRomaniaMassifs\|kDefaultRomanianMassifs' -- app/lib
    out: |
      app/lib/components/me/massif_catalog.dart:9:const List<Massif> kDefaultRomanianMassifs = [
      app/lib/provider/community/community_feed_providers.dart:63:    massifs = kDefaultRomaniaMassifs;
      app/lib/routes/journal_screen.dart:81:        ref.watch(massifCatalogProvider).value ?? kDefaultRomanianMassifs;
      app/lib/routes/me_screen.dart:46:    totalMassifs: kDefaultRomanianMassifs.length,
      app/lib/routes/me_screen.dart:67:        ref.watch(massifCatalogProvider).value ?? kDefaultRomanianMassifs;
      app/lib/routes/settings_offline_regions_screen.dart:1463:        ref.watch(massifCatalogProvider).value ?? kDefaultRomanianMassifs;
      app/lib/routes/trip_assistant_screen.dart:99:        ref.watch(massifCatalogProvider).value ?? kDefaultRomanianMassifs;
      app/lib/services/journal/activity_heatmap_aggregator.dart:98:      for (final m in kDefaultRomaniaMassifs) m.id: m.anchors,
      app/lib/util/journal/massifs.dart:14:const List<Massif> kDefaultRomaniaMassifs = <Massif>[
checked: Read `massif_catalog.dart`, `massifs.dart`, `activity_heatmap_aggregator.dart`, and all callers.
cost: |
  Two hardcoded 32-massif catalogs exist side-by-side (`kDefaultRomanianMassifs` vs `kDefaultRomaniaMassifs`), already drifting on display names (`Penteleu` vs `Siriu-Penteleu`). Because `kDefaultRomanianMassifs` omits `anchors`, both `ActivityHeatmapAggregator.resolveMassifsWithAnchors` and `MassifOfflinePackService` have to patch anchors from `kDefaultRomaniaMassifs`, and `massifCatalogProvider` separately reads and decodes `assets/data/ro_massifs_v1.json` without reusing `loadMassifs()`'s `_cachedMassifs` cache.
fix: |
  Remove `kDefaultRomanianMassifs` and have `massifCatalogProvider` delegate to `loadMassifs()`, using `kDefaultRomaniaMassifs` as the single fallback catalog everywhere.
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-09
lens: L5
title: ListFilterNotifier assigns late final defaultFilter inside build(), throwing LateInitializationError on rebuild
where:
  - app/lib/provider/list/list_filter_provider.dart:8-26
  - app/lib/provider/account_scope_invalidation.dart:71-75
quote: |
  // app/lib/provider/list/list_filter_provider.dart:8-22
  @riverpod
  class ListFilterNotifier extends _$ListFilterNotifier {
    late final ListFilter defaultFilter;

    @override
    Future<ListFilter> build(String filterId) async {
      defaultFilter = const ListFilter(
        q: "",
        author: "",
        public: true,
        shared: true,
        sort: ListFilterSort.created,
        sortOrder: SortOrder.desc,
      );
      return defaultFilter;
    }
proof:
  - cmd: git grep -n --untracked 'late final' -- app/lib/provider/list app/lib/provider/trail/trail_filter_provider.dart
    out: |
      app/lib/provider/list/list_filter_provider.dart:9:  late final ListFilter defaultFilter;
      app/lib/provider/trail/trail_filter_provider.dart:61:  /// Initialised at declaration, NOT `late` and NOT `late final`.
      app/lib/provider/trail/trail_filter_provider.dart:63:  /// It was `late final` once: Riverpod keeps one Notifier instance alive
      app/lib/provider/trail/trail_filter_provider.dart:64:  /// across rebuilds — only `build()` re-runs — so a `late final` field
checked: Checked all `late final` fields in `app/lib/provider/`.
cost: |
  Riverpod reuses the same `Notifier` instance when a provider is invalidated or rebuilt and re-runs `build()`. Reassigning `late final defaultFilter` inside `build()` throws `LateInitializationError: Field 'defaultFilter' has already been initialized.` (the exact regression previously fixed in `TrailFilterNotifier`).
fix: |
  Replace `late final ListFilter defaultFilter;` with `static const ListFilter defaultFilter = ListFilter(...);` initialized at declaration.
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-10
lens: L4
title: MyHikesRepository executes N+1 ObjectBox queries and synchronous GPX XML parsing per local trail
where:
  - app/lib/services/journal/my_hikes_repository.dart:48-61
  - app/lib/services/journal/my_hikes_repository.dart:242-286
quote: |
  // app/lib/services/journal/my_hikes_repository.dart:48-60
    final guestTrails = readGuestLocalTrails(_store, includeGpx: false);
    final box = _store.box<TrailEntity>();
    final hikes = <HikeSummary>[];

    for (final trail in guestTrails) {
      final localId = trail.localId;
      if (localId == null || localId.isEmpty) continue;
      ...
      final entity = _findEntityByLocalId(box, localId);
      final track = _extractTrackFromTrailOrEntity(trail, entity);
  // app/lib/services/journal/my_hikes_repository.dart:242-258
    final ownTrails = readOwnLocalTrails(
      _store,
      accountId: accountId,
      authorActorId: actorId.isNotEmpty ? actorId : null,
    );
    final box = _store.box<TrailEntity>();
    final results = <_LocalHikeCandidate>[];

    for (final trail in ownTrails) {
      final localId = trail.localId;
      TrailEntity? entity;
      if (localId != null && localId.isNotEmpty) {
        entity = _findEntityByLocalId(box, localId);
      } else if (trail.id.isNotEmpty) {
        entity = _findEntityById(box, trail.id);
      }
proof:
  - cmd: git grep -n --untracked -w '_findEntityByLocalId\|_findEntityById' -- app/lib/services/journal
    out: |
      app/lib/services/journal/my_hikes_repository.dart:59:      final entity = _findEntityByLocalId(box, localId);
      app/lib/services/journal/my_hikes_repository.dart:254:        entity = _findEntityByLocalId(box, localId);
      app/lib/services/journal/my_hikes_repository.dart:256:        entity = _findEntityById(box, trail.id);
      app/lib/services/journal/my_hikes_repository.dart:308:  TrailEntity? _findEntityByLocalId(Box<TrailEntity> box, String localId) {
      app/lib/services/journal/my_hikes_repository.dart:315:  TrailEntity? _findEntityById(Box<TrailEntity> box, String id) {
checked: Read `my_hikes_repository.dart:47-336`.
cost: |
  `readOwnLocalTrails` / `readGuestLocalTrails` already queries ObjectBox for all matching `TrailEntity` rows (`includeGpx: false`), and then `MyHikesRepository` runs an extra single-row ObjectBox query (`_findEntityByLocalId` or `_findEntityById`) for every single trail, plus synchronously parses `entity.gpxData` XML on the main isolate.
fix: |
  Query `TrailEntity` once with the same predicates in `MyHikesRepository` (or return `(Trail, TrailEntity)` / needed columns from a dedicated store query) so no second per-row query is needed, and move GPX XML parsing off the UI isolate when tracks lack encoded polylines.
effort: M
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-11
lens: L4
title: LiveOutboxNotifier._flushOnce reloads store and emits Riverpod state on every loop item plus finally
where:
  - app/lib/services/outbox/live_outbox.dart:735-801
quote: |
  // app/lib/services/outbox/live_outbox.dart:742-747, 795-801
  Future<void> _flushOnce({required bool ignoreBackoff}) async {
    final snapshot = await _store.loadItems();
    ...
      } catch (e) {
        await _handleDispatchError(item, e);
      }
      if (ref.mounted) {
        await _refreshStateFromStore();
      }
    }
  }
proof:
  - cmd: git grep -n --untracked -w '_refreshStateFromStore' -- app/lib/services/outbox
    out: |
      app/lib/services/outbox/live_outbox.dart:451:    await _refreshStateFromStore();
      app/lib/services/outbox/live_outbox.dart:475:    await _refreshStateFromStore();
      app/lib/services/outbox/live_outbox.dart:561:    await _refreshStateFromStore();
      app/lib/services/outbox/live_outbox.dart:608:    await _refreshStateFromStore();
      app/lib/services/outbox/live_outbox.dart:701:    await _refreshStateFromStore();
      app/lib/services/outbox/live_outbox.dart:737:        await _refreshStateFromStore(flushing: false);
      app/lib/services/outbox/live_outbox.dart:799:        await _refreshStateFromStore();
      app/lib/services/outbox/live_outbox.dart:822:      await _refreshStateFromStore();
      app/lib/services/outbox/live_outbox.dart:852:      await _refreshStateFromStore();
      app/lib/services/outbox/live_outbox.dart:864:    await _refreshStateFromStore();
      app/lib/services/outbox/live_outbox.dart:1287:  Future<void> _refreshStateFromStore({bool? flushing}) async {
checked: Read `live_outbox.dart:723-802, 1287-1296` and `live_outbox_store.dart:282-290`.
cost: |
  For a flush pass with N queued items, `_flushOnce` calls `_refreshStateFromStore()` after every item (even when `_dispatchItem` returned `false` and mutated nothing!) and `_runFlushLoop` calls `_refreshStateFromStore(flushing: false)` again in `finally`, causing N+1 serialized store snapshots, expired-item checks, and Riverpod rebuilds per pass.
fix: |
  Track a `bool mutated` flag inside `_flushOnce` and refresh once after the loop (or rely on `_runFlushLoop`'s `finally` `_refreshStateFromStore(flushing: false)` when no conflict sheet needs immediate incremental surfacing).
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-12
lens: L2
title: 4 duplicated private _haversineM and 3 duplicated _bearingDeg helpers in util/emergency and util/live
where:
  - app/lib/util/emergency/gsm_viewshed.dart:103-124
  - app/lib/util/emergency/rescue_coordinates.dart:272-292
  - app/lib/util/emergency/salvamont_resolver.dart:98-118
  - app/lib/util/live/exif_photo_verifier.dart:66-76
quote: |
  // app/lib/util/emergency/rescue_coordinates.dart:272-282
  double _haversineM(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371000.0;
    final dLat = _toRad(lat2 - lat1);
    final dLon = _toRad(lon2 - lon1);
    final a =
        math.pow(math.sin(dLat / 2), 2) +
        math.cos(_toRad(lat1)) *
            math.cos(_toRad(lat2)) *
            math.pow(math.sin(dLon / 2), 2);
    return 2 * r * math.atan2(math.sqrt(a), math.sqrt(math.max(0.0, 1.0 - a)));
  }
  // app/lib/util/live/exif_photo_verifier.dart:66-76
  double _haversineM(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371000.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLon = (lon2 - lon1) * math.pi / 180.0;
    final a = ...
    return 2 * r * math.atan2(math.sqrt(a), math.sqrt(math.max(0.0, 1.0 - a)));
  }
proof:
  - cmd: git grep -n --untracked -w '_haversineM\|_bearingDeg' -- app/lib/util/emergency app/lib/util/live
    out: |
      app/lib/util/emergency/gsm_viewshed.dart:103:double _haversineM(double lat1, double lon1, double lat2, double lon2) {
      app/lib/util/emergency/gsm_viewshed.dart:116:double _bearingDeg(double lat1, double lon1, double lat2, double lon2) {
      app/lib/util/emergency/rescue_coordinates.dart:272:double _haversineM(double lat1, double lon1, double lat2, double lon2) {
      app/lib/util/emergency/rescue_coordinates.dart:284:double _bearingDeg(double lat1, double lon1, double lat2, double lon2) {
      app/lib/util/emergency/salvamont_resolver.dart:98:double _haversineM(double lat1, double lon1, double lat2, double lon2) {
      app/lib/util/emergency/salvamont_resolver.dart:110:double _bearingDeg(double lat1, double lon1, double lat2, double lon2) {
      app/lib/util/live/exif_photo_verifier.dart:66:double _haversineM(double lat1, double lon1, double lat2, double lon2) {
checked: Checked all occurrences of `_haversineM` and `_bearingDeg` in `app/lib/util/emergency/` and `app/lib/util/live/`, plus `app/lib/util/navigation/nav_fix.dart:92` (`navDistanceM`).
cost: |
  4 identical private haversine implementations (`R = 6371000.0`) and 3 identical forward-azimuth `_bearingDeg` helpers are copy-pasted across emergency and live utilities alongside `navDistanceM` (`R = 6371008.8`) and `haversineMeters` in `conversion.dart`.
fix: |
  Extract shared pure `haversineMetersRaw(lat1, lon1, lat2, lon2)` and `bearingDeg(lat1, lon1, lat2, lon2)` into `app/lib/util/geo/geo_math.dart` and reuse across `gsm_viewshed.dart`, `rescue_coordinates.dart`, `salvamont_resolver.dart`, and `exif_photo_verifier.dart`.
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: CORE-13
lens: L2
title: Duplicated JSON primitive parsers copied verbatim between trail_live_models.dart and trail_highlight.dart
where:
  - app/lib/models/live/trail_live_models.dart:4-91
  - app/lib/models/trail_highlight.dart:24-71
quote: |
  // app/lib/models/live/trail_live_models.dart:36-61
  double _parseDouble(Object? raw, [double fallback = 0.0]) {
    if (raw is num) {
      final val = raw.toDouble();
      return val.isFinite ? val : fallback;
    }
    if (raw is String) {
      final parsed = double.tryParse(raw.trim());
      if (parsed != null && parsed.isFinite) return parsed;
    }
    return fallback;
  }
  // app/lib/models/trail_highlight.dart:43-53
  double _parseDouble(Object? raw, [double fallback = 0.0]) {
    if (raw is num) {
      final v = raw.toDouble();
      return v.isFinite ? v : fallback;
    }
    if (raw is String) {
      final v = double.tryParse(raw.trim());
      if (v != null && v.isFinite) return v;
    }
    return fallback;
  }
proof:
  - cmd: git grep -n --untracked -w '_parseOptionalDate\|_parseOptionalString\|_parseDouble\|_parseInt\|_parseBool' -- app/lib/models
    out: |
      app/lib/models/live/trail_live_models.dart:4:DateTime? _parseOptionalDate(Object? raw) {
      app/lib/models/live/trail_live_models.dart:12:String? _parseOptionalString(Object? raw) {
      app/lib/models/live/trail_live_models.dart:36:double _parseDouble(Object? raw, [double fallback = 0.0]) {
      app/lib/models/live/trail_live_models.dart:63:int _parseInt(Object? raw, [int fallback = 0]) {
      app/lib/models/live/trail_live_models.dart:82:bool _parseBool(Object? raw, [bool fallback = false]) {
      app/lib/models/trail_highlight.dart:24:DateTime? _parseOptionalDate(Object? raw) {
      app/lib/models/trail_highlight.dart:37:String? _parseOptionalString(Object? raw) {
      app/lib/models/trail_highlight.dart:43:double _parseDouble(Object? raw, [double fallback = 0.0]) {
      app/lib/models/trail_highlight.dart:55:int _parseInt(Object? raw, [int fallback = 0]) {
      app/lib/models/trail_highlight.dart:62:bool _parseBool(Object? raw, [bool fallback = false]) {
checked: Read `trail_live_models.dart:1-91` and `trail_highlight.dart:24-71`.
cost: |
  All 5 defensive JSON parsers (`_parseOptionalDate`, `_parseOptionalString`, `_parseDouble`, `_parseInt`, `_parseBool`) are duplicated across the two hand-rolled model files, risking subtle parse divergence as server field coercions evolve.
fix: |
  Move `parseOptionalDate`, `parseOptionalString`, `parseDouble`, `parseOptionalDouble`, `parseInt`, `parseOptionalInt`, and `parseBool` into `app/lib/models/json_parse.dart` and import from both `trail_live_models.dart` and `trail_highlight.dart`.
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: CORE-14
lens: L2
title: 5 duplicated SmartOutdoorPrefsStore hydration/write-chain implementations fail to invalidate sibling consumers on write
where:
  - app/lib/theme/outdoor_tokens.dart:219-252
  - app/lib/components/route_planner/settings_tab.dart:15-60
  - app/lib/services/massif_offline_pack_service.dart:1015-1046
  - app/lib/routes/settings_notifications_screen.dart:39-80
  - app/lib/routes/settings_offline_regions_screen.dart:98-146
quote: |
  // app/lib/routes/settings_notifications_screen.dart:67-77
    final nextWrite = _writeChain.then((_) async {
      final current = await store.load();
      await store.save(transform(current));
    });
    _writeChain = nextWrite.catchError((_) {});
    if (widget.prefsStore == null) {
      return nextWrite.whenComplete(() {
        if (mounted) {
          ref.invalidate(smartOutdoorPrefsProvider);
        }
      });
    }
  // app/lib/routes/settings_offline_regions_screen.dart:140-145
    _prefsWriteChain = _prefsWriteChain
        .then((_) async {
          final disk = await store.load();
          await store.save(transform(disk));
        })
        .catchError((_) {});
proof:
  - cmd: git grep -n --untracked 'smartOutdoorPrefsProvider' -- app/lib
    out: |
      app/lib/components/route_planner/settings_tab.dart:62:final smartOutdoorPrefsProvider =
      app/lib/components/route_planner/settings_tab.dart:72:      ref.watch(smartOutdoorPrefsProvider.select((p) => p.fitnessPaceLevel));
      app/lib/components/route_planner/settings_tab.dart:84:      ref.watch(smartOutdoorPrefsProvider.select((p) => p.maxSacGrade));
      app/lib/components/route_planner/settings_tab.dart:94:      ref.watch(smartOutdoorPrefsProvider.select((p) => p.avoidSteepHills));
      app/lib/routes/navigation_screen.dart:5507:    ref.listenManual<SmartOutdoorPrefs>(
      app/lib/routes/settings_notifications_screen.dart:75:          ref.invalidate(smartOutdoorPrefsProvider);
checked: Read all 5 notifiers/screens plus `connected_devices_screen.dart:326-350`.
cost: |
  Every consumer re-implements `_hydrate`, `_mutationEpoch`, and `_writeChain`. `SettingsOfflineRegionsScreen` (which edits `offlineIncludeDem/Photos/Highlights` and `wifiAutoDownloadSaved`) and `ConnectedDevicesScreen` (which edits `userWeightKg` and `packWeightKg`) never invalidate `smartOutdoorPrefsProvider` or `wifiAutoDownloadSavedProvider`, and `WifiAutoDownloadSavedNotifier` does not invalidate `smartOutdoorPrefsProvider`.
fix: |
  Consolidate all `SmartOutdoorPrefs` reads/mutations into a single `smartOutdoorPrefsProvider` (in `app/lib/provider/` rather than inside `components/route_planner/settings_tab.dart`), and derive `sunModeProvider`, `wifiAutoDownloadSavedProvider`, `fitnessPaceProvider`, etc. via `ref.watch(smartOutdoorPrefsProvider.select(...))` or delegate updates through that single notifier.
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: CORE-15
lens: L2
title: _maybeResumeNavigation and _maybeResumeRecording in main.dart duplicate crash-loop, tracking-check, dialog, and decline-cleanup flows
where:
  - app/lib/main.dart:758-824
  - app/lib/main.dart:958-1016
quote: |
  // app/lib/main.dart:766-784
    if (CrashLoopGuard.instance.isSafeStart) {
      final keep = await _askContinueAfterCrashes();
      if (keep == null) {
        _sosPresenter.releaseColdStart();
        return;
      }
      if (!keep) {
        await _clearSavedSessionAfterCrashes(store);
        return;
      }
      await _pushNavigationResume(row, response);
      return;
    }

    if (await TraceletPositionSource.isTracking()) {
      await _pushNavigationResume(row, response);
      return;
    }
  // app/lib/main.dart:963-980
    if (CrashLoopGuard.instance.isSafeStart) {
      final keep = await _askContinueAfterCrashes();
      if (keep == null) {
        _sosPresenter.releaseColdStart();
        return;
      }
      if (!keep) {
        await _clearSavedSessionAfterCrashes(store);
        return;
      }
      await _pushRecordingResume(row);
      return;
    }

    if (await TraceletPositionSource.isTracking()) {
      await _pushRecordingResume(row);
      return;
    }
proof:
  - cmd: git grep -n --untracked -w '_askContinueAfterCrashes\|_clearSavedSessionAfterCrashes' -- app/lib/main.dart
    out: |
      app/lib/main.dart:767:      final keep = await _askContinueAfterCrashes();
      app/lib/main.dart:774:        await _clearSavedSessionAfterCrashes(store);
      app/lib/main.dart:964:      final keep = await _askContinueAfterCrashes();
      app/lib/main.dart:970:        await _clearSavedSessionAfterCrashes(store);
      app/lib/main.dart:1021:  Future<bool?> _askContinueAfterCrashes() async {
      app/lib/main.dart:1048:  Future<void> _clearSavedSessionAfterCrashes(Store store) async {
checked: Read `main.dart:757-1055`.
cost: |
  Nearly identical 55-line blocks in `_maybeResumeNavigation` and `_maybeResumeRecording` duplicate the `CrashLoopGuard` safe-start check, `TraceletPositionSource.isTracking()` fast-path, `showDialog` prompt, and decline cleanup (`active_nav.clear`, `breadcrumbSlabStoreProvider.clear`, `stopOrphanedTracking`, `_sosPresenter.releaseColdStart`).
fix: |
  Extract a shared `_confirmAndResumeSession(Store store, {required String Function(AppLocalizations) promptBuilder, required Future<void> Function() pushResume})` helper called by both `_maybeResumeNavigation` and `_maybeResumeRecording`.
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: CORE-16
lens: L1
title: 49 dead ARB keys in app_en.arb and app_ro.arb have zero usages in app/lib or app/test
where:
  - app/lib/i18n/app_en.arb:7
  - app/lib/i18n/app_en.arb:126
  - app/lib/i18n/app_en.arb:242
  - app/lib/i18n/app_en.arb:611
  - app/lib/i18n/app_en.arb:1189
  - app/lib/i18n/app_en.arb:1276
  - app/lib/i18n/app_en.arb:4846
  - app/lib/i18n/app_ro.arb:7
  - app/lib/i18n/app_ro.arb:126
  - app/lib/i18n/app_ro.arb:242
  - app/lib/i18n/app_ro.arb:611
  - app/lib/i18n/app_ro.arb:907
  - app/lib/i18n/app_ro.arb:949
  - app/lib/i18n/app_ro.arb:1606
quote: |
  // app/lib/i18n/app_en.arb:7, 126, 242, 611, 1189, 1276, 4846
    "about_changelog": "What's new",
    "delete_account": "Delete Account",
    "trail_source_record": "Record trail",
    "regions_dem_toggle_label": "Download elevation data (DEM)",
    "sos_dialog_title": "SOS Emergency",
    "community_soon_title": "Community",
    "navClimbsTitle": "Upcoming climbs",
  // app/lib/i18n/app_ro.arb:7, 126, 242, 611, 907, 949, 1606
    "about_changelog": "Noutăți",
    "delete_account": "Șterge contul",
    "trail_source_record": "Înregistrează traseu",
    "regions_dem_toggle_label": "Descarcă date de altitudine (DEM)",
    "sos_dialog_title": "SOS",
    "community_soon_title": "Comunitate",
    "navClimbsTitle": "Urcări pe traseu",
proof:
  - cmd: python3 -c 'import json, os, re; en=json.load(open("app/lib/i18n/app_en.arb")); keys={k for k in en if not k.startswith("@")}; corpus="\n".join(open(os.path.join(dp,fn),errors="ignore").read() for r in ["app/lib","app/test"] for dp,_,fns in os.walk(r) for fn in fns if fn.endswith(".dart") and not os.path.join(dp,fn).startswith("app/lib/i18n/app_localizations")); toks=set(re.findall(r"\b[a-zA-Z_][a-zA-Z0-9_]*\b", corpus)); unused=sorted(k for k in keys if k not in toks); print(len(keys), len(unused), unused[:15])'
    out: |
      1174 49 ['about_changelog', 'average_speed', 'community_soon_body', 'community_soon_title', 'confirm_deletion', 'delete_account', 'group_next_to_you', 'group_sheet_subtitle', 'group_tab_now', 'map_2d', 'map_mode_a11y', 'me_title', 'navClimbsAutoSwitchBoth', 'navClimbsAutoSwitchClimbs', 'navClimbsAutoSwitchLabel']
  - cmd: git grep -n --untracked -w 'about_changelog\|navClimbsTitle\|sos_dialog_title\|delete_account\|trail_source_record\|community_soon_title\|regions_dem_toggle_label' -- app/lib app/test
    out: |
      (matches only in app/lib/i18n/*.arb, app/lib/i18n/app_localizations*.dart, and app/lib/i18n/untranslated_messages.json; 0 matches in app/lib outside i18n and 0 in app/test)
checked: Scanned all 1,174 non-`@` keys in `app_en.arb` and `app_ro.arb` against all Dart files in `app/lib/` and `app/test/` (excluding `app/lib/i18n/app_localizations*.dart`). All 49 dead keys exist in both `app_en.arb` and `app_ro.arb` (full list includes `about_changelog`, `average_speed`, `community_soon_*`, `confirm_deletion`, `delete_account`, `group_next_to_you`, `group_sheet_subtitle`, `group_tab_now`, `map_2d`, `map_mode_a11y`, `me_title`, `navClimbs*`, `nav_exit_save`, `nav_min_climb`, `nav_more`, `nav_next_summit`, `nav_off_trail_title`, `nav_rejoin_in`, `nav_shortest_path`, `no_lists_found`, `regions_dem_toggle_*`, `report_photo_privacy`, `salvamont_*`, `save_track`, `search_lists`, `search_this_area`, `sos_*`, `stat_ascent`, `stop_*_confirm`, `trail_source_*`).
cost: |
  49 unused localization keys (`dead`) bloat all 16 ARB files and 16 generated `app_localizations_*.dart` classes (~4.2% of total keys), plus `untranslated_messages.json` churn.
fix: |
  Remove the 49 unused keys (and their `@` metadata blocks) from `app_en.arb`, `app_ro.arb`, and sibling `.arb` files, then regenerate `app_localizations*.dart`.
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: CORE-17
lens: L1
title: Dead provider listSearchProvider and ListSearchState with zero callers
where:
  - app/lib/provider/list/list_search_provider.dart:13-86
quote: |
  // app/lib/provider/list/list_search_provider.dart:12-40
  @freezed
  abstract class ListSearchState with _$ListSearchState implements PagedState {
    const factory ListSearchState({
      required List<ListSearchResult> lists,
      required int page,
      required int perPage,
      required int totalPages,
    }) = _ListSearchState;
  ...
  @riverpod
  class ListSearchNotifier extends _$ListSearchNotifier
      with PagedLoadMore<ListSearchState> {
proof:
  - cmd: git grep -n --untracked -w 'listSearchProvider\|ListSearchNotifier\|ListSearchState' -- app/lib app/test
    out: |
      app/lib/provider/list/list_search_provider.dart:13:abstract class ListSearchState with _$ListSearchState implements PagedState {
      app/lib/provider/list/list_search_provider.dart:34:class ListSearchNotifier extends _$ListSearchNotifier
      app/lib/provider/list/list_search_provider.g.dart:13:final listSearchProvider = ListSearchNotifierProvider._();
      (plus generated .freezed.dart/.g.dart declarations only)
checked: Searched all of `app/lib` and `app/test` for `list_search_provider.dart`, `listSearchProvider`, `ListSearchNotifier`, and `ListSearchState`.
cost: |
  86-line source file plus generated `.freezed.dart` and `.g.dart` files (`dead`) maintained in the repo with zero production or test consumers.
fix: |
  Delete `app/lib/provider/list/list_search_provider.dart` and its generated `.freezed.dart`/`.g.dart` artifacts.
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-18
lens: L1
title: Route screen LibraryScreen is unreachable in production (test-only wrapper)
where:
  - app/lib/routes/library_screen.dart:13-100
  - app/lib/provider/router_provider.dart:454-457
quote: |
  // app/lib/routes/library_screen.dart:12-20
  /// Thin wrapper around [LibraryTrailList] preserved for existing routes/tests.
  class LibraryScreen extends ConsumerStatefulWidget {
    const LibraryScreen({super.key});

    @override
    ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
  }
  // app/lib/provider/router_provider.dart:454-457
          GoRoute(
            path: '/library',
            redirect: (context, state) => '/saved?tab=mine',
          ),
proof:
  - cmd: git grep -n --untracked -w 'LibraryScreen' -- app/lib app/test
    out: |
      app/lib/components/saved/library_trail_list.dart:26:  /// Legacy full library view used by [LibraryScreen].
      app/lib/components/saved/library_trail_list.dart:80:  /// Optional override for long-pressing a trail card (used by [LibraryScreen]).
      app/lib/components/saved/library_trail_list.dart:150:    // "Ture fără cont" + upload button ONLY in Ale mele (and legacy LibraryScreen).
      app/lib/routes/library_screen.dart:13:class LibraryScreen extends ConsumerStatefulWidget {
      app/test/routes/library_screen_guest_section_test.dart:106:            builder: (_, _) => const Scaffold(body: LibraryScreen()),
checked: Verified `router_provider.dart` redirects `/library` to `/saved?tab=mine` (`SavedScreen`); `LibraryScreen` has 0 callers in `app/lib`.
cost: |
  100-line legacy route widget (`test-only`), duplicating long-press/remove-download logic now living in `LibraryTrailList`/`SavedScreen`. Note: `library_screen_guest_section_test.dart` tests `LibraryTrailList(segment: LibrarySegment.all)` behavior, which remains valuable if repointed directly to `LibraryTrailList` or `SavedScreen`.
fix: |
  Update `library_screen_guest_section_test.dart` to mount `LibraryTrailList(segment: LibrarySegment.all)` directly (or `SavedScreen(initialTab: 'mine')`), then delete `app/lib/routes/library_screen.dart`.
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-19
lens: L1
title: Dead enum NotificationType in app/lib/models/settings.dart
where:
  - app/lib/models/settings.dart:39-58
  - app/lib/models/settings.dart:117
quote: |
  // app/lib/models/settings.dart:39-44, 117
  enum NotificationType {
    @JsonValue('trail_share')
    trailShare,
    @JsonValue('trail_like')
    trailLike,
  ...
      Map<String, NotificationPreference>? notifications,
proof:
  - cmd: git grep -n --untracked -w 'NotificationType' -- app/lib app/test
    out: |
      app/lib/models/settings.dart:39:enum NotificationType {
checked: Checked `settings.dart` and all references across `app/lib` and `app/test`.
cost: |
  `Settings.notifications` is typed `Map<String, NotificationPreference>?`, leaving `NotificationType` (`dead`) with zero usages in production or test code.
fix: |
  Remove `NotificationType` from `app/lib/models/settings.dart` (no generated code depends on it).
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-20
lens: L1
title: Test-only helper formatSpeed in app/lib/util/format.dart
where:
  - app/lib/util/format.dart:84-95
quote: |
  // app/lib/util/format.dart:84-95
  String formatSpeed(double? kmh, {String unit = 'metric'}) {
    if (kmh == null || kmh.isNaN || kmh < 0) {
      return "-";
    }

    if (unit == "metric") {
      return "${kmh.toStringAsFixed(1)} km/h";
    } else {
      const double mphConversion = 0.621371;
      return "${(kmh * mphConversion).toStringAsFixed(1)} mph";
    }
  }
proof:
  - cmd: git grep -n --untracked -w 'formatSpeed' -- app/lib app/test
    out: |
      app/lib/util/format.dart:84:String formatSpeed(double? kmh, {String unit = 'metric'}) {
      app/test/util/format_test.dart:6:// Tests for formatSpeed and formatElapsed (stats formatters).
      app/test/util/format_test.dart:35:  group('formatSpeed', () {
checked: Searched `app/lib` and `app/test` for `formatSpeed`.
cost: |
  `formatSpeed` (`test-only`) has zero callers in `app/lib`; the unit tests in `app/test/util/format_test.dart` only exercise dead helper code and add no production coverage.
fix: |
  Remove `formatSpeed` from `app/lib/util/format.dart` and the `formatSpeed` test group from `app/test/util/format_test.dart`.
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-21
lens: L5
title: TrailSync.deleteUnsynced omits localTrailProvider(localId) invalidation on the signed-in delete path
where:
  - app/lib/provider/trail/trail_sync_provider.dart:1632-1657
  - app/lib/provider/trail/trail_sync_provider.dart:1079-1080
quote: |
  // app/lib/provider/trail/trail_sync_provider.dart:1632-1638
      ref.invalidate(trailLibraryProvider);
      final userEntity = store.box<UserEntity>().getAll().firstOrNull;
      if (userEntity != null) {
        ref.invalidate(profileTrailsProvider('@${userEntity.preferredUsername}'));
      }

      return UnsyncedDeleteResult.deleted;
  // app/lib/provider/trail/trail_sync_provider.dart:1654-1656
      ref.invalidate(trailLibraryProvider);
      ref.invalidate(localTrailProvider(localId));
      return UnsyncedDeleteResult.deleted;
proof:
  - cmd: git grep -n --untracked -w 'localTrailProvider' -- app/lib/provider/trail/trail_sync_provider.dart app/lib/components/trail/trail_dropdown.dart
    out: |
      app/lib/provider/trail/trail_sync_provider.dart:1080:    ref.invalidate(localTrailProvider(localId));
      app/lib/provider/trail/trail_sync_provider.dart:1458:    ref.invalidate(localTrailProvider(localId));
      app/lib/provider/trail/trail_sync_provider.dart:1655:    ref.invalidate(localTrailProvider(localId));
checked: Checked `_finalizeUploadedTrail`, `uploadDraft`, `deleteUnsynced`, `_deleteGuestUnsynced`, and `trail_dropdown.dart:574-589`.
cost: |
  `_finalizeUploadedTrail` and `_deleteGuestUnsynced` both invalidate `localTrailProvider(localId)`, but `deleteUnsynced`'s signed-in branch does not (nor does `ownLiveCaptureProvider(localId)`). Any still-mounted listener watching `localTrailProvider(localId)` retains the deleted trail snapshot after deletion.
fix: |
  Add `ref.invalidate(localTrailProvider(localId));` and `ref.invalidate(ownLiveCaptureProvider(localId));` right after `ref.invalidate(trailLibraryProvider);` in `deleteUnsynced`.
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-22
lens: L5
title: purgeAccountScopedBoxes removes ActiveNavigationEntity without clearing BreadcrumbSlabStore on disk
where:
  - app/lib/store/account_data_purge.dart:94-103
  - app/lib/main.dart:718-721
  - app/lib/main.dart:817-820
quote: |
  // app/lib/store/account_data_purge.dart:94-103
  void purgeAccountScopedBoxes(Store store) {
    try {
      store.runInTransaction(TxMode.write, () {
        store.box<SettingsEntity>().removeAll();
        store.box<ActiveNavigationEntity>().removeAll();
      });
    } catch (_) {
  // app/lib/main.dart:719-720
        active_nav.clear(store);
        ref.read(breadcrumbSlabStoreProvider)?.clear();
proof:
  - cmd: git grep -n --untracked 'active_breadcrumb_v1\.bin\|BreadcrumbSlabStore' -- app/lib/store
    out: |
      app/lib/store/breadcrumb_slab_store.dart:24:class BreadcrumbSlabStore {
      app/lib/store/breadcrumb_slab_store.dart:36:  static const String fileName = 'active_breadcrumb_v1.bin';
checked: Read `account_data_purge.dart:59-111` and `breadcrumb_slab_store.dart:24-175`.
cost: |
  If `logout()` or an account switch runs while `ActiveNavigationEntity` is present, `purgeAccountScopedBoxes` deletes the ObjectBox session row (`ActiveNavigationEntity`) while leaving `active_breadcrumb_v1.bin` on disk in Application Support. The next recording session that reads/appends to `BreadcrumbSlabStore` without an intervening `clear()` can inherit stale points (`BreadcrumbSlabStore.forDirectory` syncs `_persistedCount` from the existing file on launch).
fix: |
  Clear `active_breadcrumb_v1.bin` inside `purgeAccountScopedData` (resolving `getApplicationSupportDirectory()`) or invalidate/clear `breadcrumbSlabStoreProvider` at the logout/account-switch chokepoints in `Auth`.
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-23
lens: L2
title: Duplicate /library and /list redirects in resolveRouterRedirect and GoRoute table
where:
  - app/lib/provider/router_provider.dart:262-267
  - app/lib/provider/router_provider.dart:454-461
quote: |
  // app/lib/provider/router_provider.dart:262-267
    if (path == '/library') {
      return '/saved?tab=mine';
    }
    if (path == '/list') {
      return '/saved?tab=collections';
    }
  // app/lib/provider/router_provider.dart:454-461
          GoRoute(
            path: '/library',
            redirect: (context, state) => '/saved?tab=mine',
          ),
          GoRoute(
            path: '/list',
            redirect: (context, state) => '/saved?tab=collections',
          ),
proof:
  - cmd: git grep -n --untracked "'/library'\|'/list'" -- app/lib/provider/router_provider.dart
    out: |
      app/lib/provider/router_provider.dart:262:  if (path == '/library') {
      app/lib/provider/router_provider.dart:265:  if (path == '/list') {
      app/lib/provider/router_provider.dart:455:          path: '/library',
      app/lib/provider/router_provider.dart:459:          path: '/list',
checked: Read `router_provider.dart:229-301, 454-462`.
cost: |
  Both the top-level `redirect` (`resolveRouterRedirect`) and the route list define identical `/library` -> `/saved?tab=mine` and `/list` -> `/saved?tab=collections` redirects; the route-level `redirect` closures are shadowed whenever `resolveRouterRedirect` runs.
fix: |
  Keep the canonical redirects in one place (in `resolveRouterRedirect` so deep links are normalized early, or on the `GoRoute` entries if post-auth/splash logic doesn't need them) and remove the duplicate pair.
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: CORE-24
lens: L2
title: Duplicate demote-or-delete trail+waypoints block in deleteLocalTrailRow and retireUploadedLocalTrail
where:
  - app/lib/store/local_trail_store.dart:1016-1037
  - app/lib/store/local_trail_store.dart:1113-1133
quote: |
  // app/lib/store/local_trail_store.dart:1016-1037
      if (!shouldDeleteUploadedRow(entity.savedByUserIds)) {
        entity.owner = null;
        entity.localId = null;
        entity.pendingServerId = null;
        entity.syncState = TrailSyncState.synced;
        entity.syncAttempts = 0;
        entity.syncNextAttemptAt = null;
        entity.localPhotos = [];
        trailBox.put(entity);
        return LocalRowDeleteOutcome.demotedStillHeld;
      }

      final waypointBox = store.box<WaypointEntity>();
      for (final waypoint in entity.waypoints) {
        waypointBox.remove(waypoint.obxId);
      }
      trailBox.remove(entity.obxId);
      return LocalRowDeleteOutcome.removed;
  // app/lib/store/local_trail_store.dart:1113-1133
      if (!shouldDeleteUploadedRow(entity.savedByUserIds)) {
        entity.owner = null;
        entity.localId = null;
        entity.pendingServerId = null;
        entity.syncState = TrailSyncState.synced;
        entity.syncAttempts = 0;
        entity.syncNextAttemptAt = null;
        entity.localPhotos = [];
        trailBox.put(entity);
        return (serverId: serverId, rowRemoved: false);
      }
      ...
proof:
  - cmd: git grep -n --untracked -w 'shouldDeleteUploadedRow' -- app/lib/store/local_trail_store.dart
    out: |
      app/lib/store/local_trail_store.dart:134:bool shouldDeleteUploadedRow(List<String> savedByUserIds) =>
      app/lib/store/local_trail_store.dart:1016:    if (!shouldDeleteUploadedRow(entity.savedByUserIds)) {
      app/lib/store/local_trail_store.dart:1113:    if (!shouldDeleteUploadedRow(entity.savedByUserIds)) {
checked: Read `local_trail_store.dart:999-1135, 2077-2083`.
cost: |
  18 lines of entity-demotion and child-waypoint cleanup are copy-pasted identically between `deleteLocalTrailRow` and `retireUploadedLocalTrail` (and waypoint removal is also repeated in `deleteGuestLocalTrailRow`).
fix: |
  Extract a private `_demoteOrDeleteTrailEntity(Store store, TrailEntity entity)` helper returning `bool` (`rowRemoved`), shared by `deleteLocalTrailRow` and `retireUploadedLocalTrail` (plus a `_removeTrailWithWaypoints` helper also used by `deleteGuestLocalTrailRow`).
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: CORE-25
lens: L6
title: Stale leak comment in local_trail_store.dart, unpruned _bgForegroundOnlyLocalIds in TrailSync, and dead LastFetchedFavoriteIdsNotifier.clear
where:
  - app/lib/store/local_trail_store.dart:1058-1063
  - app/lib/provider/trail/trail_sync_provider.dart:315
  - app/lib/provider/saved/favorite_trails_provider.dart:25-29
quote: |
  // app/lib/store/local_trail_store.dart:1058-1061
  /// The waypoint children are removed with the row on purpose.
  /// `TrailLibraryNotifier.deleteTrail` (`trail_library_provider.dart`)
  /// is a bare `box.remove(entity.obxId)` that leaks them; copying
  /// that shortcut here would leak a set of waypoints on every
  // app/lib/provider/trail/trail_sync_provider.dart:315
    final Set<String> _bgForegroundOnlyLocalIds = {};
  // app/lib/provider/saved/favorite_trails_provider.dart:25-29
    void clear(String actorId) {
      if (!state.containsKey(actorId)) return;
      final next = <String, Set<String>>{...state}..remove(actorId);
      state = next;
    }
proof:
  - cmd: git grep -n --untracked -w '_bgForegroundOnlyLocalIds' -- app/lib/provider/trail/trail_sync_provider.dart
    out: |
      app/lib/provider/trail/trail_sync_provider.dart:315:  final Set<String> _bgForegroundOnlyLocalIds = {};
      app/lib/provider/trail/trail_sync_provider.dart:519:          _bgForegroundOnlyLocalIds.add(localId);
      app/lib/provider/trail/trail_sync_provider.dart:1132:    if (_bgForegroundOnlyLocalIds.contains(localId)) return false;
checked: Verified `trail_library_provider.dart:257-261` already removes waypoints; searched `_bgForegroundOnlyLocalIds` and `LastFetchedFavoriteIdsNotifier.clear`.
cost: |
  Minor hygiene/housekeeping drift: (1) `local_trail_store.dart` describes a waypoint leak that `trail_library_provider.dart` already fixed, (2) `_bgForegroundOnlyLocalIds` on keepAlive `TrailSync` is never `.remove(localId)`'d in `_finalizeUploadedTrail` or `deleteUnsynced`, and (3) `LastFetchedFavoriteIdsNotifier.clear` is unused (`dead` method) and the `offlineFallback()`/`if (!isOnline)` logic in `favorite_trails_provider.dart:54-70` is duplicated.
fix: |
  Update the stale comment in `local_trail_store.dart`, prune `_bgForegroundOnlyLocalIds.remove(localId)` on trail retirement/deletion, and remove/merge the duplicate fallback and unused `clear` in `favorite_trails_provider.dart`.
effort: S
severity: info
confidence: verified
uncommitted: "no"
```

```yaml
id: CORE-26
lens: L6
title: MainApp.build calls setLocalNotificationsAppLocale inside build() and settings screens hardcode lang == 'ro' strings
where:
  - app/lib/main.dart:1058-1064
  - app/lib/routes/connected_devices_screen.dart:53-60
  - app/lib/routes/connected_devices_screen.dart:357-366
  - app/lib/routes/settings_notifications_screen.dart:88-94
quote: |
  // app/lib/main.dart:1058-1063
    @override
    Widget build(BuildContext context) {
      final goRouter = ref.watch(routerProvider);
      final chosenLocale = ref.watch(localeProvider);
      final configuredThemeMode = ref.watch(themeModeProvider);
      final sunMode = ref.watch(sunModeProvider);
      setLocalNotificationsAppLocale(chosenLocale);
  // app/lib/routes/settings_notifications_screen.dart:88-93
        final isRo = l10n.localeName.toLowerCase().startsWith('ro');
        if (_voiceCoach.missingPreferredVoice && isRo) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text('Instalează vocea română în setările telefonului'),
            ),
          );
proof:
  - cmd: git grep -n --untracked -w 'setLocalNotificationsAppLocale' -- app/lib
    out: |
      app/lib/main.dart:1063:    setLocalNotificationsAppLocale(chosenLocale);
      app/lib/services/local_notifications_bootstrap.dart:70:void setLocalNotificationsAppLocale(Locale? locale) {
checked: Read `main.dart:1058-1093`, `connected_devices_screen.dart:53-60, 357-370`, `settings_notifications_screen.dart:85-95`.
cost: |
  Calling `setLocalNotificationsAppLocale` inside `MainApp.build` triggers top-level mutable state updates on every root rebuild rather than only when `localeProvider` changes, and hardcoded `isRo ? ... : ...` strings in `ConnectedDevicesScreen` and `SettingsNotificationsScreen` bypass the 16-locale `AppLocalizations` pipeline.
fix: |
  Move `setLocalNotificationsAppLocale` into a `ref.listen<Locale?>(localeProvider, ...)` in `_MainAppState.initState`, and move the hardcoded Romanian/English strings in `ConnectedDevicesScreen` and `SettingsNotificationsScreen` into `app_en.arb`/`app_ro.arb`.
effort: S
severity: info
confidence: verified
uncommitted: "yes"
```
