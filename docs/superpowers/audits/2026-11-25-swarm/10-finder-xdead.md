# Cross-Cutting Dead-Code Audit (`XDEAD`)

## Global Dead-Code Sweep Table (Uncommitted Production Files)

- **Files scanned:** `217` uncommitted hand-written production files (`.dart`, `.ts`, `.svelte`, `.go`, `.py` from `git status --porcelain -uall`; excluding tests, `*.g.dart`, `*.freezed.dart`, `app_localizations*.dart`, `objectbox.g.dart`, `web/src/lib/vendor/**`, `db/migrations/**`, and `docs/`).
- **Total public symbols checked:** `1,676` (`1,175` top-level public/exported symbols + `501` added Dart public class members), plus `1` write-only private backing field surfaced by a dead public getter (`OfflineVoiceCoach._activeLanguage`).
- **Live symbols:** `1,609` (`1,148` top-level + `461` added Dart class members).
- **Non-live symbols:** `68` (`20` `dead`, `1` `write-only`, `47` `test-only`, `0` `flag-dead` — note `kTerrain3dSupported = false` in `app/lib/util/map/terrain_3d.dart:11` / `app/lib/provider/map_style_json_provider.dart:147` is intentional under Known Decision `DI-13` and excluded).
- **Note on extensions & Riverpod:** Dart extension names (`RouteTravelBucketData`, `TrailDownloadBatchQueue`, `FitBoundsKeepingRotation`, `SafeCamera`) and `@riverpod class CommentNotifier` (`commentProvider`) were verified via their dot-called methods and generated `*Provider` names and are **live**.

| Symbol | File:Line | References | Class | Removable Lines | Notes |
| --- | --- | --- | --- | --- | --- |
| `NavLiveSyncController.resetWatchEta` | `app/lib/services/navigation/nav_live_sync_controller.dart:463` | 0 prod, 0 test | `dead` | 5 | Intended for group end / watch revoke; `_handleLeaveGroup` never calls it |
| `GpsHealthWatchdog.onStepsDelta` | `app/lib/util/navigation/gps_health_watchdog.dart:230` | 0 prod, 0 test | `dead` | 4 | `navigation_screen.dart` only calls `onStepsTotal` |
| `NavigationScreenState.gpsHealthNotifier` | `app/lib/routes/navigation_screen.dart:456` | 0 prod, 0 test | `dead` | 2 | Screen uses `_gpsWatchdog.snapshotNotifier` directly |
| `OfflineVoiceCoach.activeLanguage` | `app/lib/services/navigation/offline_voice_coach.dart:106` | 0 prod, 0 test | `dead` | 1 | Public getter never read |
| `OfflineVoiceCoach._activeLanguage` | `app/lib/services/navigation/offline_voice_coach.dart:101` | 3 internal writes, 0 reads | `write-only` | 4 | Set in `init()` (`113,136,142`), never read outside dead getter |
| `kTraseeMeshServiceUuid` | `app/lib/services/ble/ble_mesh_engine.dart:25` | 0 prod, 0 test | `dead` | 1 | Native Android/iOS plugins hardcode UUID literal |
| `kTraseeCharSyncReadUuid` | `app/lib/services/ble/ble_mesh_engine.dart:26` | 0 prod, 0 test | `dead` | 1 | Native Android/iOS plugins hardcode UUID literal |
| `kTraseeCharMeshIngressUuid` | `app/lib/services/ble/ble_mesh_engine.dart:27` | 0 prod, 0 test | `dead` | 2 | Native Android/iOS plugins hardcode UUID literal |
| `kTraseeServiceDataUuid16` | `app/lib/services/ble/ble_mesh_engine.dart:29` | 0 prod, 0 test | `dead` | 1 | Native Android plugin hardcodes `00007a4e-...` |
| `MassifDeltaPlan.hasChanges` | `app/lib/services/massif_offline_pack_service.dart:236` | 0 prod, 0 test | `dead` | 1 | Unused inverse of `isEmpty` |
| `TrailLiveService.resetOnlineNotifiedSosKeysForTest` | `app/lib/services/trail_live_service.dart:381` | 0 prod, 0 test | `dead` | 5 | Unused `@visibleForTesting` reset hook |
| `CalorieEstimator.estimateFromGpx` | `app/lib/util/health/calorie_estimator.dart:198` | 0 prod, 0 test | `dead` | 31 | `tour_done_screen.dart` calls `estimateFromSamples` / `estimateFromSummary` |
| `lerpBearingShortestArc` | `app/lib/util/map/trail_flyover_controller.dart:33` | 0 prod, 0 test | `dead` | 6 | Top-level flyover helper never invoked |
| `TrailFlyoverController.isPlayingListenable` | `app/lib/util/map/trail_flyover_controller.dart:109` | 0 prod, 0 test | `dead` | 1 | Only `isPlaying` is read |
| `ReturnToStartDetector.maxWalkedDistanceM` | `app/lib/util/navigation/return_to_start_detector.dart:62` | 0 prod, 0 test | `dead` | 1 | Public getter never read |
| `ReturnToStartDetector.setStartPosition` | `app/lib/util/navigation/return_to_start_detector.dart:65` | 0 prod, 0 test | `dead` | 5 | Detector auto-anchors on first `evaluate()` |
| `PostTourHighlightScanner.prepareUploadBytes` | `app/lib/util/tour/post_tour_highlight_scanner.dart:81` | 0 prod, 0 test | `dead` | 2 | Callers invoke `stripTourPhotoBytes` directly |
| `LiveMemoryStore.ActiveRespondersMap` | `db/services/live/memory_store.go:1058` | 0 prod, 0 test | `dead` | 14 | `QueryActiveSos` builds responder map inline |
| `editTrail` | `web/src/lib/stores/trail_store.ts:193` | 0 prod, 0 test | `dead` | 1 | Unused Svelte writable store |
| `TraceAttributesRequest` | `web/src/lib/models/api/valhalla_trace_attributes_schema.ts:17` | 0 prod, 0 test | `dead` | 1 | Unimported TS inferred type |
| `TraceAttributesShapePoint` | `web/src/lib/models/api/valhalla_trace_attributes_schema.ts:19` | 0 prod, 0 test | `dead` | 4 | Unimported TS helper type |
| `MassifDeltaPlan` | `app/lib/services/massif_offline_pack_service.dart:222` | 0 live prod, 0 direct test | `test-only` | 16 | Only used by test-only `computeMassifDeltaPlan` / `syncMassifDelta` |
| `MassifOfflinePackService.computeMassifDeltaPlan` | `app/lib/services/massif_offline_pack_service.dart:595` | 0 live prod, 2 test hits | `test-only` | 49 | Un-wired incremental delta planner (tests valuable if wired) |
| `MassifOfflinePackService.syncMassifDelta` | `app/lib/services/massif_offline_pack_service.dart:647` | 0 prod, 2 test hits | `test-only` | 122 | Un-wired incremental delta downloader (tests valuable if wired) |
| `shouldSuggestSunMode` | `app/lib/theme/outdoor_tokens.dart:198` | 0 prod, 6 test hits | `test-only` | 13 | DI-10 suggestion helper never wired to UI (test valuable if wired) |
| `buildCostingOptions` | `app/lib/models/route_travel_bucket.dart:367` | 0 prod, 1 test hit | `test-only` | 11 | Duplicate wrapper of `costingOptionsFor` (test redundant) |
| `TrailManeuverSynthesizer.formatMarkingForVoice` | `app/lib/util/navigation/trail_maneuver_synthesizer.dart:49` | 0 prod, 5 test hits | `test-only` | 10 | Prod only calls `formatMarkingFromTags`; test covers marking strings |
| `TrailNearbyPlacesService.fetchPlannerBbox` | `app/lib/services/trail_nearby_places_service.dart:370` | 0 prod, 2 test hits | `test-only` | 16 | Prod only calls `tryFetchPlannerBbox`; test should target prod method |
| `ClimbSegmentDetector.detectFromGpx` | `app/lib/util/navigation/climb_segment_detector.dart:225` | 0 prod, 2 test hits | `test-only` | 9 | Prod calls `detect`; test validates GPX extraction + detect |
| `ClientIDCreateGuardCollections` | `db/hooks/trail_reviews.go:20` | 0 prod, 2 test hits | `test-only` | 1 | `db/main.go:229` hardcodes list instead of using this slice |
| `hasVotedOnReport` | `web/src/lib/live/live_client.ts:383` | 0 prod, 3 test hits | `test-only` | 5 | Tested vote helper unused in Svelte UI |
| `isAllowedWebPushEndpoint` | `web/src/lib/server/live/vapid_push.ts:274` | 0 prod, 4 test hits | `test-only` | 1 | Alias of `isPublicHttpsPushEndpoint`; test only asserts equality |
| `AppTheme.lightTheme` | `app/lib/theme/theme.dart:9` | 0 prod, 17 test hits | `test-only` | 1 | `main.dart:1075` calls `createTheme(...)`; tests use getter as fixture |
| `NavLockNotificationPayload.compactMirrorText` | `app/lib/services/navigation/nav_lock_screen_presenter.dart:63` | 0 prod, 1 test hit | `test-only` | 1 | Alias of `summaryLine`; tested in lock-screen presenter test |
| `ActiveRouteOverrideStore.markClearedAndDelete` | `app/lib/services/navigation/nav_session_persistence.dart:734` | 0 prod, 1 test hit | `test-only` | 3 | Superseded by `clearDocumentsInBackground`; test covers override clear |
| `OfflineVoiceCoach.isAvailable` | `app/lib/services/navigation/offline_voice_coach.dart:104` | 0 prod, 2 test hits | `test-only` | 1 | Inspected only in `voice_cue_planner_test.dart` |
| `CrashLoopGuard.consecutiveShortLaunches` | `app/lib/util/crash_loop_guard.dart:81` | 0 prod, 9 test hits | `test-only` | 1 | Inspected only in `crash_loop_guard_test.dart` (valuable test state) |
| `DisplaySnapper.isSnapped` | `app/lib/services/navigation/nav_track_progress_controller.dart:68` | 0 prod, 1 test hit | `test-only` | 1 | Inspected only in snapper unit test |
| `NavTrackProgressController.activeRouteReplaced` | `app/lib/services/navigation/nav_track_progress_controller.dart:365` | 0 prod, 6 test hits | `test-only` | 1 | Inspected only in route-replace tests (valuable state assertion) |
| `NavTrackProgressController.activeTrailId` | `app/lib/services/navigation/nav_track_progress_controller.dart:369` | 0 prod, 4 test hits | `test-only` | 1 | Inspected only in trail-switch tests (valuable state assertion) |
| `CooperativeGpsConsensusGuard.isHolding` | `app/lib/util/navigation/cooperative_gps_fusion.dart:181` | 0 prod, 2 test hits | `test-only` | 1 | Inspected only in consensus hold test |
| `DemTileGrid.cachedTileCount` | `app/lib/util/navigation/dem_tile_grid.dart:200` | 0 prod, 2 test hits | `test-only` | 1 | Inspected only in offload tests |
| `DemTerrainSnapshot.tileCount` | `app/lib/util/navigation/dem_tile_grid.dart:906` | 0 prod, 1 test hit | `test-only` | 1 | Inspected only in coarse DEM test |
| `AlternateRouteDetector.isAwaitingCandidate` | `app/lib/util/navigation/alternate_route_detector.dart:67` | 0 prod, 1 test hit | `test-only` | 1 | Inspected only in detector test |
| `NavFixPipeline.lastAcceptedRaw` | `app/lib/util/navigation/nav_fix_pipeline.dart:163` | 0 prod, 1 test hit | `test-only` | 1 | Inspected only in pipeline test |
| `TurnScreenWakeController.isWakeActive` | `app/lib/util/navigation/turn_screen_wake_controller.dart:90` | 0 prod, 15 test hits | `test-only` | 1 | Inspected only in wake controller tests (valuable state assertion) |
| `NavLiveSyncController.pendingWatchExtendMinutes` | `app/lib/services/navigation/nav_live_sync_controller.dart:201` | 0 prod, 3 test hits | `test-only` | 1 | Inspected only in watch ETA queue tests |
| `LiveMemoryStore.PresenceCount` | `db/services/live/memory_store.go:421` | 0 prod, 6 test hits | `test-only` | 9 | Exported test observer (valuable in store/tombstone tests) |
| `SlidingWindowLimiter.TotalTrackedKeys` | `db/services/live/rate_limiter.go:227` | 0 prod, 3 test hits | `test-only` | 9 | Exported test observer (valuable in limiter cap tests) |
| `GenerateTestSubscriberKeys` | `db/services/live/vapid_push.go:76` | 0 prod, 8 test hits | `test-only` | 3 | Exported test-key helper used by 4 Go test files |
| `resetStartPermissionsForTest` | `app/lib/actions/request_start_permissions.dart:18` | 0 prod, 1 test hit | `test-only` | 3 | `@visibleForTesting` reset hook (test valuable) |
| `resolveLocalNotificationsL10nForTest` | `app/lib/services/local_notifications_bootstrap.dart:77` | 0 prod, 5 test hits | `test-only` | 7 | `@visibleForTesting` l10n test hook (valuable 16-locale test) |
| `localNotificationsInitCount` | `app/lib/services/local_notifications_bootstrap.dart:90` | 0 prod, 3 test hits | `test-only` | 1 | `@visibleForTesting` idempotency counter (test valuable) |
| `resetLocalNotificationsInitForTest` | `app/lib/services/local_notifications_bootstrap.dart:93` | 0 prod, 18 test hits | `test-only` | 5 | `@visibleForTesting` reset hook (test valuable) |
| `resetStepPermissionPromptForTest` | `app/lib/services/power/step_permission_prompt.dart:48` | 0 prod, 2 test hits | `test-only` | 1 | `@visibleForTesting` reset hook (test valuable) |
| `resetCrashLoggingForTest` | `app/lib/util/crash_log.dart:292` | 0 prod, 1 test hit | `test-only` | 14 | `@visibleForTesting` handler cleanup hook (test valuable) |
| `resetSafeCameraLog` | `app/lib/util/map/safe_camera.dart:147` | 0 prod, 2 test hits | `test-only` | 1 | `@visibleForTesting` throttle reset hook (test valuable) |
| `GlobalGroupSessionNotifier.restoreDone` | `app/lib/provider/group_session_provider.dart:74` | 0 prod, 12 test hits | `test-only` | 1 | `@visibleForTesting` future awaiter (test valuable) |
| `ActiveRouteOverrideStore.debugResetProcessState` | `app/lib/services/navigation/nav_session_persistence.dart:686` | 0 prod, 4 test hits | `test-only` | 4 | `@visibleForTesting` static state reset (test valuable) |
| `ActiveRouteOverrideStore.debugPendingDelete` | `app/lib/services/navigation/nav_session_persistence.dart:692` | 0 prod, 1 test hit | `test-only` | 1 | `@visibleForTesting` delete barrier awaiter (test valuable) |
| `NavTrackProgressController.pendingRestore` | `app/lib/services/navigation/nav_track_progress_controller.dart:372` | 0 prod, 3 test hits | `test-only` | 1 | `@visibleForTesting` restore awaiter (test valuable) |
| `NavTrackProgressController.pendingAlternateFetch` | `app/lib/services/navigation/nav_track_progress_controller.dart:398` | 0 prod, 1 test hit | `test-only` | 1 | `@visibleForTesting` fetch awaiter (test valuable) |
| `TrailLiveService.chosenLocaleForTest` | `app/lib/services/trail_live_service.dart:346` | 0 prod, 3 test hits | `test-only` | 1 | `@visibleForTesting` locale inspector (test valuable) |
| `TrailLiveService.onlineNotifiedSosCountForTest` | `app/lib/services/trail_live_service.dart:387` | 0 prod, 16 test hits | `test-only` | 1 | `@visibleForTesting` tracker count inspector (test valuable) |
| `TrailLiveService.flushPendingSosClosureChecksForTest` | `app/lib/services/trail_live_service.dart:390` | 0 prod, 24 test hits | `test-only` | 5 | `@visibleForTesting` async flush helper (test valuable) |
| `IncomingSosPresenter.showingIdsForTest` | `app/lib/routes/incoming_sos_screen.dart:582` | 0 prod, 4 test hits | `test-only` | 1 | `@visibleForTesting` visible-SOS inspector (test valuable) |
| `resetLiveWireStateForTests` | `web/src/lib/live/live_client.ts:313` | 0 prod, 4 test hits | `test-only` | 6 | Test-only state reset helper for `live_client.test.ts` (test valuable) |
| `resetVapidKeysCache` | `web/src/lib/server/live/vapid_push.ts:73` | 0 prod, 11 test hits | `test-only` | 4 | Test-only cache reset helper for `live_api.test.ts` (test valuable) |

---

## Verified Findings (`XDEAD-01` .. `XDEAD-25`)

```yaml
id: XDEAD-01
lens: L1
title: "dead: NavLiveSyncController.resetWatchEta is never called, leaving watch ETA extensions stale across group sessions"
where:
  - "app/lib/services/navigation/nav_live_sync_controller.dart:461-467"
  - "app/lib/routes/navigation_screen.dart:3014-3026"
quote: |
  /// Clears local watch ETA extension state when a watch link is revoked or
  /// the group session ends.
  void resetWatchEta() {
    watchEtaAt.value = null;
    watchExtendedMinutes.value = 0;
    _pendingWatchExtendMinutes = 0;
  }
proof:
  - cmd: "git grep -n --untracked -w resetWatchEta -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/services/navigation/nav_live_sync_controller.dart:463:  void resetWatchEta() {
  - cmd: "git grep -n --untracked -w 'watchEtaAt|watchExtendedMinutes' -- app/lib"
    out: |
      app/lib/routes/navigation_screen.dart:3080:      watchExtendedMinutesListenable: _liveSync.watchExtendedMinutes,
      app/lib/services/navigation/nav_live_sync_controller.dart:195:  final ValueNotifier<DateTime?> watchEtaAt = ValueNotifier<DateTime?>(null);
      app/lib/services/navigation/nav_live_sync_controller.dart:198:  final ValueNotifier<int> watchExtendedMinutes = ValueNotifier<int>(0);
      app/lib/services/navigation/nav_live_sync_controller.dart:450:    watchExtendedMinutes.value += 30;
      app/lib/services/navigation/nav_live_sync_controller.dart:464:    watchEtaAt.value = null;
      app/lib/services/navigation/nav_live_sync_controller.dart:465:    watchExtendedMinutes.value = 0;
checked: "Searched all production and test directories with git grep -w and read _handleLeaveGroup in navigation_screen.dart:3014-3026."
cost: "watchExtendedMinutes and watchEtaAt are never reset when leaving a group or revoking a watch link in the same navigation session, causing stale extended minutes to persist in the group sheet UI and hit the 240-minute cap prematurely."
fix: "Call _liveSync.resetWatchEta() inside _handleLeaveGroup (navigation_screen.dart:3014) and when groupSession transitions to null or watch link revocation occurs."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-02
lens: L1
title: "test-only / dead: Massif incremental delta-sync API (MassifDeltaPlan, computeMassifDeltaPlan, syncMassifDelta, hasChanges) is never wired to production UI"
where:
  - "app/lib/services/massif_offline_pack_service.dart:222-237"
  - "app/lib/services/massif_offline_pack_service.dart:595-643"
  - "app/lib/services/massif_offline_pack_service.dart:647-768"
quote: |
  class MassifDeltaPlan {
    const MassifDeltaPlan({
      required this.massifId,
      required this.changedTrailIds,
      required this.outdatedRegionPaths,
      required this.estimatedDeltaBytes,
    });
proof:
  - cmd: "git grep -n --untracked -w syncMassifDelta -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/services/massif_offline_pack_service.dart:647:  Future<MassifDeltaPlan> syncMassifDelta({
      app/test/services/massif_delta_sync_test.dart:317:      'syncMassifDelta re-downloads strictly changed trails and outdated regions',
      app/test/services/massif_delta_sync_test.dart:353:        final plan = await service.syncMassifDelta(
  - cmd: "git grep -n --untracked -w hasChanges -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/services/massif_offline_pack_service.dart:236:  bool get hasChanges => !isEmpty;
checked: "Searched all production callers of MassifOfflinePackService; trail_getting_there_card.dart and settings_offline_regions_screen.dart only invoke estimateMassifPack and downloadMassifPack."
cost: "187 lines of incremental delta-sync code (MassifDeltaPlan, computeMassifDeltaPlan, syncMassifDelta) are test-only (and MassifDeltaPlan.hasChanges is completely dead); massif_delta_sync_test.dart remains valuable only if incremental massif updates are wired into offline settings."
fix: "Either wire syncMassifDelta into settings_offline_regions_screen.dart for outdated massifs (and drop unused hasChanges), or remove the un-wired delta-sync API and its test."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-03
lens: L1
title: "test-only: DI-10 shouldSuggestSunMode evaluator is implemented and unit-tested but never wired into production navigation UI"
where:
  - "app/lib/theme/outdoor_tokens.dart:198-210"
quote: |
  bool shouldSuggestSunMode({
    required DateTime localTime,
    required bool isNavigationActive,
    required bool sunModeEnabled,
    double? ambientLux,
  }) {
    if (sunModeEnabled || !isNavigationActive) return false;
    if (ambientLux != null) {
      return ambientLux >= 10000.0;
    }
    final hour = localTime.hour;
    return hour >= 10 && hour <= 16;
proof:
  - cmd: "git grep -n --untracked -w shouldSuggestSunMode -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/theme/outdoor_tokens.dart:198:bool shouldSuggestSunMode({
      app/test/theme/outdoor_tokens_test.dart:170:    test('DI-10 shouldSuggestSunMode suggests non-forced sun mode during daytime/bright nav', () {
      app/test/theme/outdoor_tokens_test.dart:172:        shouldSuggestSunMode(
      app/test/theme/outdoor_tokens_test.dart:180:        shouldSuggestSunMode(
      app/test/theme/outdoor_tokens_test.dart:188:        shouldSuggestSunMode(
      app/test/theme/outdoor_tokens_test.dart:197:        shouldSuggestSunMode(
      app/test/theme/outdoor_tokens_test.dart:205:        shouldSuggestSunMode(
checked: "Grepped sunMode across app/lib; only gps_diagnostics_sheet.dart exposes a manual sunModeToggleLabel switch."
cost: "Daytime high-contrast Sun Mode prompt never fires in navigation; outdoor_tokens_test.dart tests are valuable only if shouldSuggestSunMode is wired to a navigation banner/sheet."
fix: "Wire shouldSuggestSunMode into navigation_screen.dart to surface a dismissible Sun Mode suggestion chip, or delete the un-wired helper and its test block."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-04
lens: L1
title: "dead: Four BLE mesh GATT UUID/ServiceData constants in ble_mesh_engine.dart have zero Dart references"
where:
  - "app/lib/services/ble/ble_mesh_engine.dart:25-29"
quote: |
  /// Canonical GATT UUIDs & 16-bit ServiceData alias shared across Android, iOS, and Dart.
  const String kTraseeMeshServiceUuid = '7a4e0001-8c3b-4f2d-9e1a-5b6c7d8e9f00';
  const String kTraseeCharSyncReadUuid = '7a4e0002-8c3b-4f2d-9e1a-5b6c7d8e9f00';
  const String kTraseeCharMeshIngressUuid =
      '7a4e0003-8c3b-4f2d-9e1a-5b6c7d8e9f00';
  const int kTraseeServiceDataUuid16 = 0x7A4E;
proof:
  - cmd: "git grep -n --untracked -w kTraseeMeshServiceUuid -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/services/ble/ble_mesh_engine.dart:25:const String kTraseeMeshServiceUuid = '7a4e0001-8c3b-4f2d-9e1a-5b6c7d8e9f00';
  - cmd: "git grep -n --untracked -w kTraseeServiceDataUuid16 -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/services/ble/ble_mesh_engine.dart:29:const int kTraseeServiceDataUuid16 = 0x7A4E;
checked: "Searched all repo directories including app/android and app/ios; BleProximityPlugin.kt and BleProximityPlugin.swift hardcode the 7a4e* UUID literals independently."
cost: "Dead exported constants in Dart that give a false impression of single-source-of-truth UUID sharing with native plugins."
fix: "Remove the 4 unused Dart constants (5 lines) or pass them over bleProximityMethodChannel if single-source config is desired."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-05
lens: L1
title: "dead + write-only: OfflineVoiceCoach.activeLanguage is dead and _activeLanguage is write-only"
where:
  - "app/lib/services/navigation/offline_voice_coach.dart:101-106"
  - "app/lib/services/navigation/offline_voice_coach.dart:134-145"
quote: |
  String? _activeLanguage;

  bool get isInitialized => _initialized;
  bool get isAvailable => _isAvailable;
  bool get missingPreferredVoice => _missingPreferredVoice;
  String? get activeLanguage => _activeLanguage;
proof:
  - cmd: "git grep -n --untracked -w activeLanguage -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/services/navigation/offline_voice_coach.dart:106:  String? get activeLanguage => _activeLanguage;
  - cmd: "git grep -n --untracked -w _activeLanguage -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/services/navigation/offline_voice_coach.dart:101:  String? _activeLanguage;
      app/lib/services/navigation/offline_voice_coach.dart:106:  String? get activeLanguage => _activeLanguage;
      app/lib/services/navigation/offline_voice_coach.dart:113:    _activeLanguage = null;
      app/lib/services/navigation/offline_voice_coach.dart:136:        _activeLanguage = preferred;
      app/lib/services/navigation/offline_voice_coach.dart:142:          _activeLanguage = 'en-US';
checked: "Read offline_voice_coach.dart:95-184 and verified all references across app/."
cost: "5 dead/write-only lines maintained on every init() branch without any reader (plus isAvailable at :104 is test-only)."
fix: "Delete _activeLanguage and activeLanguage from OfflineVoiceCoach."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-06
lens: L1
title: "dead: GpsHealthWatchdog.onStepsDelta is never called in production or tests"
where:
  - "app/lib/util/navigation/gps_health_watchdog.dart:230-233"
quote: |
  void onStepsDelta(int delta) {
    if (delta <= 0) return;
    _explicitStepsDeltaDuringDuplicate += delta;
  }
proof:
  - cmd: "git grep -n --untracked -w onStepsDelta -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/util/navigation/gps_health_watchdog.dart:230:  void onStepsDelta(int delta) {
checked: "Checked navigation_screen.dart:999, which only feeds _gpsWatchdog.onStepsTotal(event.stepsTotal!)."
cost: "Unused public mutation method on GpsHealthWatchdog (4 lines)."
fix: "Delete onStepsDelta; onRejectedFix already handles recentStepsDelta directly."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-07
lens: L1
title: "dead: NavigationScreenState.gpsHealthNotifier getter is unused because callers read _gpsWatchdog.snapshotNotifier directly"
where:
  - "app/lib/routes/navigation_screen.dart:455-457"
quote: |
  late final GpsHealthWatchdog _gpsWatchdog;
  ValueNotifier<GpsHealthSnapshot> get gpsHealthNotifier =>
      _gpsWatchdog.snapshotNotifier;
proof:
  - cmd: "git grep -n --untracked -w gpsHealthNotifier -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/routes/navigation_screen.dart:456:  ValueNotifier<GpsHealthSnapshot> get gpsHealthNotifier =>
checked: "Checked all 6 occurrences of snapshotNotifier in navigation_screen.dart (lines 457, 984, 1504, 4388, 5217)."
cost: "Redundant public getter on a private State class (2 lines)."
fix: "Delete gpsHealthNotifier."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-08
lens: L1
title: "test-only: ClientIDCreateGuardCollections is only checked in a test while db/main.go hardcodes the collection list"
where:
  - "db/hooks/trail_reviews.go:19-20"
  - "db/main.go:229"
quote: |
  // ClientIDCreateGuardCollections lists the collections protected by ClientIDCreateGuard.
  var ClientIDCreateGuardCollections = []string{"trails", "waypoints", "summit_logs", "comments"}
proof:
  - cmd: "git grep -n --untracked -w ClientIDCreateGuardCollections -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      db/hooks/trail_reviews.go:19:// ClientIDCreateGuardCollections lists the collections protected by ClientIDCreateGuard.
      db/hooks/trail_reviews.go:20:var ClientIDCreateGuardCollections = []string{"trails", "waypoints", "summit_logs", "comments"}
      db/hooks/trail_reviews_test.go:391:	if !slices.Contains(ClientIDCreateGuardCollections, "comments") {
      db/hooks/trail_reviews_test.go:392:		t.Fatalf("ClientIDCreateGuardCollections missing comments: %v", ClientIDCreateGuardCollections)
checked: "Read db/main.go:229 where app.OnRecordCreateRequest(\"trails\", \"waypoints\", \"summit_logs\", \"comments\") is hardcoded."
cost: "The test in trail_reviews_test.go:391 gives false confidence that comments are guarded in production because db/main.go ignores ClientIDCreateGuardCollections and can drift from it."
fix: "Pass hooks.ClientIDCreateGuardCollections... into app.OnRecordCreateRequest(...) in db/main.go:229."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-09
lens: L1
title: "dead + test-only: LiveMemoryStore.ActiveRespondersMap is completely dead; PresenceCount is test-only"
where:
  - "db/services/live/memory_store.go:1057-1070"
  - "db/services/live/memory_store.go:420-429"
quote: |
  // ActiveRespondersMap returns the active 'coming' responder deviceHashes within 30m for sosID.
  func (s *LiveMemoryStore) ActiveRespondersMap(sosID string, now time.Time) map[string]bool {
  	cutoff := now.Add(-PresenceRetentionWindow)
  	s.sosMu.RLock()
  	defer s.sosMu.RUnlock()
  	rmap := s.responders[sosID]
  	out := make(map[string]bool, len(rmap))
  	for dh, r := range rmap {
  		if r.Status == "coming" && !r.LastSeen.Before(cutoff) {
  			out[dh] = true
  		}
  	}
proof:
  - cmd: "git grep -n --untracked -w ActiveRespondersMap -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      db/services/live/memory_store.go:1057:// ActiveRespondersMap returns the active 'coming' responder deviceHashes within 30m for sosID.
      db/services/live/memory_store.go:1058:func (s *LiveMemoryStore) ActiveRespondersMap(sosID string, now time.Time) map[string]bool {
  - cmd: "git grep -n --untracked -w PresenceCount -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      db/routes/trail_live_sos_tombstone_test.go:256:	presenceBefore := h.memoryStore().PresenceCount()
      db/routes/trail_live_sos_tombstone_test.go:277:	if h.memoryStore().PresenceCount() != presenceBefore {
      db/routes/trail_live_test.go:295:	if gotRam := handler.memoryStore().PresenceCount(); gotRam != 1 {
      db/services/live/memory_store.go:420:// PresenceCount returns the total number of retained presence entries across all 32 shards.
      db/services/live/memory_store.go:421:func (s *LiveMemoryStore) PresenceCount() int {
      db/services/live/memory_store_test.go:307:		if n := store.PresenceCount(); n != 1 {
      db/sqlite_tuning_test.go:72:	if reloaded.PresenceCount() != 1 {
      db/sqlite_tuning_test.go:73:		t.Fatalf("expected 1 restored presence entry, got %d", reloaded.PresenceCount())
checked: "Read QueryActiveSos right below ActiveRespondersMap; QueryActiveSos computes responder maps inline under a single RLock. PresenceCount is used by 4 Go test files (valuable test assertions)."
cost: "14 dead lines in ActiveRespondersMap; PresenceCount is a justified test observer."
fix: "Delete ActiveRespondersMap from LiveMemoryStore; keep PresenceCount as a test helper (or move to test file in package live)."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-10
lens: L1
title: "dead: Exported Svelte store editTrail in trail_store.ts is never imported or referenced"
where:
  - "web/src/lib/stores/trail_store.ts:191-193"
quote: |
  export const trail: Writable<Trail> = writable(new Trail(""));

  export const editTrail: Writable<Trail> = writable(new Trail(""));
proof:
  - cmd: "git grep -n --untracked -w editTrail -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      web/src/lib/stores/trail_store.ts:193:export const editTrail: Writable<Trail> = writable(new Trail(""));
checked: "Checked all imports across web/src/** including web/src/routes/trail/edit/[id]/+page.svelte."
cost: "Dead exported store instantiating an unused Trail object at module load."
fix: "Remove export const editTrail from web/src/lib/stores/trail_store.ts."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-11
lens: L1
title: "dead: Exported TypeScript types TraceAttributesRequest and TraceAttributesShapePoint are never imported"
where:
  - "web/src/lib/models/api/valhalla_trace_attributes_schema.ts:17-22"
quote: |
  export type TraceAttributesRequest = z.infer<typeof TraceAttributesRequestSchema>;

  export type TraceAttributesShapePoint = {
    lat: number;
    lon: number;
  };
proof:
  - cmd: "git grep -n --untracked -w TraceAttributesRequest -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      web/src/lib/models/api/valhalla_trace_attributes_schema.ts:17:export type TraceAttributesRequest = z.infer<typeof TraceAttributesRequestSchema>;
  - cmd: "git grep -n --untracked -w TraceAttributesShapePoint -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      web/src/lib/models/api/valhalla_trace_attributes_schema.ts:19:export type TraceAttributesShapePoint = {
checked: "Verified web/src/routes/api/v1/valhalla/trace-attributes/+server.ts only imports TraceAttributesRequestSchema and response types."
cost: "5 lines of unused exported TypeScript type definitions."
fix: "Remove unused exports TraceAttributesRequest and TraceAttributesShapePoint."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-12
lens: L1
title: "dead: CalorieEstimator.estimateFromGpx (31 lines) has zero callers in production or tests"
where:
  - "app/lib/util/health/calorie_estimator.dart:197-228"
quote: |
  /// Convenience estimator directly over a [Gpx] track.
  static CalorieEstimateResult estimateFromGpx(
    Gpx gpx, {
    double bodyWeightKg = 75.0,
    double packWeightKg = 6.0,
    TerrainSurfaceFactor terrain = TerrainSurfaceFactor.trail,
    Duration? fallbackTotalDuration,
  }) {
proof:
  - cmd: "git grep -n --untracked -w estimateFromGpx -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/util/health/calorie_estimator.dart:198:  static CalorieEstimateResult estimateFromGpx(
checked: "Checked all callers of CalorieEstimator in app/; tour_done_screen.dart only calls estimateFromSamples and estimateFromSummary."
cost: "31 lines of dead GPX traversal code in CalorieEstimator."
fix: "Delete CalorieEstimator.estimateFromGpx."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-13
lens: L1
title: "dead: lerpBearingShortestArc and TrailFlyoverController.isPlayingListenable have zero references"
where:
  - "app/lib/util/map/trail_flyover_controller.dart:33-38"
  - "app/lib/util/map/trail_flyover_controller.dart:109"
quote: |
  double lerpBearingShortestArc(double fromDeg, double toDeg, double t) {
    final a = ((fromDeg % 360.0) + 360.0) % 360.0;
    final b = ((toDeg % 360.0) + 360.0) % 360.0;
    final delta = ((b - a + 540.0) % 360.0) - 180.0;
    return ((a + delta * t) % 360.0 + 360.0) % 360.0;
  }
proof:
  - cmd: "git grep -n --untracked -w lerpBearingShortestArc -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/util/map/trail_flyover_controller.dart:33:double lerpBearingShortestArc(double fromDeg, double toDeg, double t) {
  - cmd: "git grep -n --untracked -w isPlayingListenable -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/util/map/trail_flyover_controller.dart:109:  ValueListenable<bool> get isPlayingListenable => _isPlaying;
checked: "Read trail_flyover_controller.dart:1-125 and checked trail_detail_map_screen.dart."
cost: "7 dead lines in trail_flyover_controller.dart."
fix: "Remove lerpBearingShortestArc and isPlayingListenable."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-14
lens: L1
title: "dead: ReturnToStartDetector.maxWalkedDistanceM and setStartPosition have zero callers"
where:
  - "app/lib/util/navigation/return_to_start_detector.dart:62-69"
quote: |
  double get maxWalkedDistanceM => _maxWalkedDistanceM;

  /// Explicitly sets or overrides the trailhead start coordinate.
  void setStartPosition(double lat, double lon) {
    if (!_isValidCoord(lat, lon)) return;
    _startLat = lat;
    _startLon = lon;
  }
proof:
  - cmd: "git grep -n --untracked -w maxWalkedDistanceM -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/util/navigation/return_to_start_detector.dart:62:  double get maxWalkedDistanceM => _maxWalkedDistanceM;
  - cmd: "git grep -n --untracked -w setStartPosition -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/util/navigation/return_to_start_detector.dart:65:  void setStartPosition(double lat, double lon) {
checked: "Verified _maxWalkedDistanceM is still read internally at line 122 of evaluate(); only the public getter maxWalkedDistanceM and setStartPosition are unused."
cost: "6 dead lines on ReturnToStartDetector."
fix: "Remove maxWalkedDistanceM getter and setStartPosition method."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-15
lens: L1
title: "dead: PostTourHighlightScanner.prepareUploadBytes is an unused forwarding wrapper around stripTourPhotoBytes"
where:
  - "app/lib/util/tour/post_tour_highlight_scanner.dart:80-82"
quote: |
  /// Strips private EXIF metadata from [rawBytes] via [stripTourPhotoBytes].
  static Future<Uint8List> prepareUploadBytes(Uint8List rawBytes) =>
      stripTourPhotoBytes(rawBytes);
proof:
  - cmd: "git grep -n --untracked -w prepareUploadBytes -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/util/tour/post_tour_highlight_scanner.dart:81:  static Future<Uint8List> prepareUploadBytes(Uint8List rawBytes) =>
checked: "Checked all stripTourPhotoBytes callers; tour_publish_provider.dart calls stripTourPhotoBytes directly."
cost: "2 dead wrapper lines."
fix: "Delete PostTourHighlightScanner.prepareUploadBytes."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-16
lens: L1
title: "dead + test-only: TrailLiveService.resetOnlineNotifiedSosKeysForTest is unused even in tests; 3 sibling test hooks are test-only"
where:
  - "app/lib/services/trail_live_service.dart:380-394"
  - "app/lib/services/trail_live_service.dart:345-346"
quote: |
  @visibleForTesting
  void resetOnlineNotifiedSosKeysForTest() {
    _onlineNotifiedSosKeys.clear();
    _inFlightClosureKeys.clear();
  }
proof:
  - cmd: "git grep -n --untracked -w resetOnlineNotifiedSosKeysForTest -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/services/trail_live_service.dart:381:  void resetOnlineNotifiedSosKeysForTest() {
checked: "Verified chosenLocaleForTest (3 test hits), onlineNotifiedSosCountForTest (16 test hits), and flushPendingSosClosureChecksForTest (24 test hits) are actively used by valuable SOS tests, while resetOnlineNotifiedSosKeysForTest has 0 callers."
cost: "5 dead lines for resetOnlineNotifiedSosKeysForTest; the 3 other @visibleForTesting hooks remain valuable for sos_notified_persistence_test.dart."
fix: "Delete resetOnlineNotifiedSosKeysForTest; keep the 3 active @visibleForTesting hooks."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-17
lens: L1
title: "test-only: buildCostingOptions duplicates costingOptionsFor with different parameter names and only has 1 test caller"
where:
  - "app/lib/models/route_travel_bucket.dart:366-377"
quote: |
  /// Delegates to [costingOptionsFor] with J1 plan parameter names.
  Map<String, dynamic> buildCostingOptions(
    RouteTravelBucket bucket, {
    FitnessPaceLevel pace = FitnessPaceLevel.moderate,
    SacHikingGrade? maxSac,
    bool avoidSteepHills = false,
  }) => _computeCostingOptions(
    bucket,
    paceLevel: pace,
    maxSacGrade: maxSac,
    avoidSteepHills: avoidSteepHills,
  );
proof:
  - cmd: "git grep -n --untracked -w buildCostingOptions -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/models/route_travel_bucket.dart:16:/// Use [costingOptionsFor] / [buildCostingOptions] to derive options adjusted
      app/lib/models/route_travel_bucket.dart:367:Map<String, dynamic> buildCostingOptions(
      app/test/util/route/fitness_pace_test.dart:435:        final delegated = buildCostingOptions(
checked: "Verified costingOptionsFor is the only variant used in production; fitness_pace_test.dart:435 only tests that buildCostingOptions equals costingOptionsFor."
cost: "11 lines of redundant public API; the test in fitness_pace_test.dart:435 is non-valuable once buildCostingOptions is removed."
fix: "Remove buildCostingOptions and its test assertion in fitness_pace_test.dart:435, updating the doc comment on line 16."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-18
lens: L1
title: "test-only: TrailManeuverSynthesizer.formatMarkingForVoice is only called in voice_cue_planner_test.dart while production uses formatMarkingFromTags"
where:
  - "app/lib/util/navigation/trail_maneuver_synthesizer.dart:49-58"
quote: |
  static String? formatMarkingForVoice(
    String? rawTag, {
    String localeCode = 'ro',
  }) {
    if (rawTag == null || rawTag.trim().isEmpty) return null;
    final normalized = rawTag.replaceAll('_', ' ').replaceAll('-', ' ');
    final marking = trailMarkingFromTags(<String>[normalized]);
    if (marking == null) return null;
    return formatTrailMarkingObjectForVoice(marking, localeCode: localeCode);
  }
proof:
  - cmd: "git grep -n --untracked -w formatMarkingForVoice -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/util/navigation/trail_maneuver_synthesizer.dart:49:  static String? formatMarkingForVoice(
      app/test/util/navigation/voice_cue_planner_test.dart:95:        TrailManeuverSynthesizer.formatMarkingForVoice('banda_rosie'),
      app/test/util/navigation/voice_cue_planner_test.dart:99:        TrailManeuverSynthesizer.formatMarkingForVoice('triunghi_galben'),
      app/test/util/navigation/voice_cue_planner_test.dart:103:        TrailManeuverSynthesizer.formatMarkingForVoice('cruce_albastra'),
      app/test/util/navigation/voice_cue_planner_test.dart:107:        TrailManeuverSynthesizer.formatMarkingForVoice('punct_rosu'),
      app/test/util/navigation/voice_cue_planner_test.dart:111:        TrailManeuverSynthesizer.formatMarkingForVoice(
checked: "Checked navigation_screen.dart:1698 and :2412; both call formatMarkingFromTags instead."
cost: "10 lines of unused single-tag wrapper; the marking localization test in voice_cue_planner_test.dart is valuable and can test formatMarkingFromTags([tag]) directly."
fix: "Switch voice_cue_planner_test.dart to formatMarkingFromTags([tag]) and remove formatMarkingForVoice."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-19
lens: L1
title: "test-only: TrailNearbyPlacesService.fetchPlannerBbox is unused in production (planner_poi_service.dart calls tryFetchPlannerBbox)"
where:
  - "app/lib/services/trail_nearby_places_service.dart:370-385"
quote: |
  Future<List<TrailPlannerOverpassPlace>> fetchPlannerBbox({
    required Dio api,
    required double minLat,
    required double minLon,
    required double maxLat,
    required double maxLon,
  }) async {
    final res = await tryFetchPlannerBbox(
      api: api,
      minLat: minLat,
      minLon: minLon,
proof:
  - cmd: "git grep -n --untracked -w fetchPlannerBbox -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/services/trail_nearby_places_service.dart:370:  Future<List<TrailPlannerOverpassPlace>> fetchPlannerBbox({
      app/test/services/planner_poi_service_test.dart:146:    test('fetchPlannerBbox parses springs, shelters, transit stops, parking and openNow', () async {
      app/test/services/planner_poi_service_test.dart:163:      final places = await service.fetchPlannerBbox(
checked: "Checked planner_poi_service.dart:586 and :638; both call tryFetchPlannerBbox directly."
cost: "16 lines of test-only wrapper; the Overpass parsing test in planner_poi_service_test.dart is valuable and should call tryFetchPlannerBbox."
fix: "Update planner_poi_service_test.dart:163 to call tryFetchPlannerBbox and remove fetchPlannerBbox."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-20
lens: L1
title: "test-only: ClimbSegmentDetector.detectFromGpx is never called in production"
where:
  - "app/lib/util/navigation/climb_segment_detector.dart:225-233"
quote: |
  static List<DetectedClimbSegment> detectFromGpx(
    Gpx gpx, {
    bool includeDescents = false,
  }) {
    return detect(
      extractNavTrackPoints(gpx),
      includeDescents: includeDescents,
    );
  }
proof:
  - cmd: "git grep -n --untracked -w detectFromGpx -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/util/navigation/climb_segment_detector.dart:225:  static List<DetectedClimbSegment> detectFromGpx(
      app/test/util/navigation/climb_segment_detector_test.dart:614:  group('ClimbSegmentDetector.detectFromGpx', () {
      app/test/util/navigation/climb_segment_detector_test.dart:633:      final climbs = ClimbSegmentDetector.detectFromGpx(gpx);
checked: "Verified production callers call ClimbSegmentDetector.detect on pre-extracted track points."
cost: "9 lines of test-only convenience wrapper; the GPX integration test in climb_segment_detector_test.dart is still valuable if it invokes detect(extractNavTrackPoints(gpx))."
fix: "Inline detect(extractNavTrackPoints(gpx)) in climb_segment_detector_test.dart:633 and remove detectFromGpx."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-21
lens: L1
title: "test-only: hasVotedOnReport in web live_client.ts is unused in production web UI"
where:
  - "web/src/lib/live/live_client.ts:383-387"
quote: |
  export function hasVotedOnReport(reportId: string): boolean {
  	if (memoryVotes.has(reportId)) return true;
  	const map = getVotedReportsMap();
  	return Boolean(map[reportId]);
  }
proof:
  - cmd: "git grep -n --untracked -w hasVotedOnReport -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      web/src/lib/live/live_client.test.ts:51:	hasVotedOnReport,
      web/src/lib/live/live_client.test.ts:413:		expect(hasVotedOnReport("rep-bear-1")).toBe(true);
      web/src/lib/live/live_client.test.ts:417:		expect(hasVotedOnReport("rep-1")).toBe(true);
      web/src/lib/live/live_client.ts:383:export function hasVotedOnReport(reportId: string): boolean {
checked: "Checked all Svelte components and TS modules in web/; only getVotedReportsMap and recordLocalReportVote are used in production."
cost: "5 lines of test-only export; live_client.test.ts can assert on getVotedReportsMap()[id] directly."
fix: "Replace hasVotedOnReport assertions in live_client.test.ts with getVotedReportsMap() and remove hasVotedOnReport."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-22
lens: L1
title: "test-only: isAllowedWebPushEndpoint is a redundant alias of isPublicHttpsPushEndpoint tested only for reference equality"
where:
  - "web/src/lib/server/live/vapid_push.ts:274"
quote: |
  export const isAllowedWebPushEndpoint = isPublicHttpsPushEndpoint;
proof:
  - cmd: "git grep -n --untracked -w isAllowedWebPushEndpoint -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      web/src/lib/server/live/vapid_push.test.ts:22:	isAllowedWebPushEndpoint,
      web/src/lib/server/live/vapid_push.test.ts:28:describe("isPublicHttpsPushEndpoint / isAllowedWebPushEndpoint", () => {
      web/src/lib/server/live/vapid_push.test.ts:29:	it("exports isAllowedWebPushEndpoint alias", () => {
      web/src/lib/server/live/vapid_push.test.ts:30:		expect(isAllowedWebPushEndpoint).toBe(isPublicHttpsPushEndpoint);
      web/src/lib/server/live/vapid_push.ts:274:export const isAllowedWebPushEndpoint = isPublicHttpsPushEndpoint;
checked: "Verified all callers in web/ use isPublicHttpsPushEndpoint."
cost: "Redundant exported alias and trivial reference-equality test (non-valuable test)."
fix: "Remove isAllowedWebPushEndpoint and its alias test in vapid_push.test.ts:29-31."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-23
lens: L1
title: "test-only: AppTheme.lightTheme is bypassed in main.dart and only used as a test fixture"
where:
  - "app/lib/theme/theme.dart:9"
  - "app/lib/main.dart:1075-1078"
quote: |
  class AppTheme {
    static ThemeData get lightTheme => createTheme(Brightness.light);
proof:
  - cmd: "git grep -n --untracked -w lightTheme -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/theme/theme.dart:9:  static ThemeData get lightTheme => createTheme(Brightness.light);
      app/test/components/map/map_layers_sheet_max_overlays_test.dart:69:            theme: AppTheme.lightTheme,
      app/test/components/navigation/airplane_battery_tip_banner_test.dart:9:    theme: AppTheme.lightTheme,
      app/test/components/navigation/hold_to_finish_button_test.dart:38:      theme: AppTheme.lightTheme,
      app/test/components/navigation/peak_finder_sheet_test.dart:216:              theme: AppTheme.lightTheme,
      app/test/components/trail/elevation_profile_scrub_sync_test.dart:51:      theme: AppTheme.lightTheme,
      app/test/components/trail/trail_sticky_cta_bar_test.dart:12:    theme: theme ?? AppTheme.lightTheme,
      app/test/components/trail/trail_sticky_cta_bar_test.dart:113:      final lightTheme = AppTheme.lightTheme;
      app/test/theme/outdoor_tokens_test.dart:43:      final light = AppTheme.lightTheme;
checked: "Read app/lib/main.dart:1075 which calls AppTheme.createTheme(Brightness.light, sunMode: sunMode)."
cost: "Minor: lightTheme acts as a convenient test fixture across 9 test files (tests are valuable, especially outdoor_tokens_test.dart:42 checking WCAG contrast)."
fix: "Keep lightTheme as a canonical shorthand (or use AppTheme.lightTheme in main.dart when sunMode is false)."
effort: S
severity: info
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-24
lens: L1
title: "test-only: ActiveRouteOverrideStore.markClearedAndDelete was superseded by clearDocumentsInBackground in production"
where:
  - "app/lib/services/navigation/nav_session_persistence.dart:732-736"
  - "app/lib/services/navigation/nav_session_persistence.dart:435"
quote: |
  /// Sync entry point for [NavSessionPersistence.clear]: marks cleared now,
  /// deletes in the background.
  static void markClearedAndDelete(String directoryPath) {
    unawaited(ActiveRouteOverrideStore(directoryPath: directoryPath).clear());
  }
proof:
  - cmd: "git grep -n --untracked -w markClearedAndDelete -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      app/lib/services/navigation/nav_session_persistence.dart:734:  static void markClearedAndDelete(String directoryPath) {
      app/test/services/navigation/nav_track_progress_replace_route_test.dart:227:      clearRouteOverride: () => ActiveRouteOverrideStore.markClearedAndDelete(docs.path),
checked: "Read nav_session_persistence.dart:435 and main.dart:819,1051, which all use ActiveRouteOverrideStore.clearDocumentsInBackground."
cost: "3 lines of superseded method; the test in nav_track_progress_replace_route_test.dart:227 is valuable for testing directory-scoped override clearing without path_provider."
fix: "Update nav_track_progress_replace_route_test.dart:227 to invoke ActiveRouteOverrideStore(directoryPath: docs.path).clear() directly (wrapped in unawaited) and delete markClearedAndDelete."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDEAD-25
lens: L1
title: "test-only: SlidingWindowLimiter.TotalTrackedKeys and GenerateTestSubscriberKeys are test-only exports in db/services/live"
where:
  - "db/services/live/rate_limiter.go:226-235"
  - "db/services/live/vapid_push.go:75-78"
quote: |
  // TotalTrackedKeys returns the total active keys across all shards.
  func (l *SlidingWindowLimiter) TotalTrackedKeys() int {
  	total := 0
  	for i := range l.shards {
  		l.shards[i].mu.Lock()
  		total += len(l.shards[i].buckets)
  		l.shards[i].mu.Unlock()
  	}
  	return total
  }
proof:
  - cmd: "git grep -n --untracked -w TotalTrackedKeys -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      db/services/live/device_identity_test.go:152:	if got := lim.TotalTrackedKeys(); got > maxTrackedDevicesTotal {
      db/services/live/rate_limiter.go:226:// TotalTrackedKeys returns the total active keys across all shards.
      db/services/live/rate_limiter.go:227:func (l *SlidingWindowLimiter) TotalTrackedKeys() int {
      db/services/live/rate_limiter_test.go:164:	if got := lim.TotalTrackedKeys(); got != 0 {
      db/services/live/rate_limiter_test.go:165:		t.Fatalf("TotalTrackedKeys after full refund = %d, want 0", got)
  - cmd: "git grep -n --untracked -w GenerateTestSubscriberKeys -- app web db plugins scripts Makefile .github contracts fixtures deploy"
    out: |
      db/routes/trail_live_body_cap_test.go:171:	_, subPub, err := live.GenerateTestSubscriberKeys()
      db/routes/trail_live_public_test.go:117:	_, subPub, err := live.GenerateTestSubscriberKeys()
      db/routes/trail_live_push_test.go:492:	_, subPub, err := live.GenerateTestSubscriberKeys()
      db/services/live/vapid_push.go:75:// GenerateTestSubscriberKeys generates a valid base64url P-256 keypair for unit tests.
      db/services/live/vapid_push.go:76:func GenerateTestSubscriberKeys() (privateKey, publicKey string, err error) {
      db/services/live/vapid_push_test.go:93:	subPriv, subPub, err := GenerateTestSubscriberKeys()
      db/services/live/vapid_push_test.go:179:	_, subPub, err := GenerateTestSubscriberKeys()
checked: "Verified all callers in db/; both are used exclusively by Go tests in db/services/live and db/routes."
cost: "12 lines of test-only helpers compiled into the production Go binary; the underlying cap/push tests are valuable."
fix: "Keep TotalTrackedKeys only if exposed on a test-build helper (or guard with //go:build test), and move GenerateTestSubscriberKeys into a shared test helper or call webpush.GenerateVAPIDKeys() directly in tests."
effort: S
severity: info
confidence: verified
uncommitted: "yes"
```
