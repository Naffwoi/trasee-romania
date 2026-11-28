# Wave L Code Audit — Finder F-NAV

Scope: `app/lib/routes/navigation_screen.dart` (6102 lines), `app/lib/services/navigation/**`, `app/lib/util/navigation/**`, `app/lib/components/navigation/**` (excluding `sos_*`, `my_sos_overlay.dart`, `rescue_coordinates_and_signal_card.dart`), `app/lib/services/tracelet_position_source.dart`, `app/lib/services/nav_alert_notification_service.dart`, `app/lib/services/power/**`, `app/lib/actions/launch_navigation.dart`.

---

## Per-GPS-Fix Detector & Listener Audit

Complexity symbol definitions:
- `n`: `_navTrackPoints.length` (filtered/resampled trail points for active route).
- `m`: Valhalla `response.shape.length` (capped at `<= 500` vertices).
- `B`: `_navProviderInstance.breadcrumb.length` (recorded GPX crumbs, grows unbounded with hike duration).
- `s`: step samples retained in `MountainPowerEngine` sliding window (`Duration(minutes: 5)`, bounded by ~300–1000 samples).
- `p`: active group peer count (`_liveSync.groupSession.value?.members.length ?? 0`).
- `r`: active live community reports (`_liveSync.liveReports.value.length`).
- `c`: detected climb segments (`_detectedClimbs.length`).
- `w`: climb/trail waypoints (`_climbWaypoints.length`).
- `k`: backward breadcrumb hops within 1000 m of off-trail point.

### 1. Synchronous Per-Fix Pipeline & Detectors (`NavFixPipeline.onPosition` + `_subscribeToPositionStream`)

Total per-GPS-fix detectors/stages executed on the stream path: **21 sequential stages** (`#1–#6` inside `NavFixPipeline.onPosition`, `#7–#21` inside `_subscribeToPositionStream` and downstream match handlers).

| # | Stage / Detector | Entry Call Site | Implementation Location | Thread / Isolate | Complexity | Notes |
|---|---|---|---|---|---|---|
| 1 | Raw `Position -> NavFix` & seed check | `nav_fix_pipeline.dart:199-233` | `nav_fix_pipeline.dart:45-64` | UI isolate | `O(1)` | Early-returns `isSeed: true` bypassing gates/Kalman/engine. |
| 2 | Cold-start warm-up gate (`DI-1`) | `nav_fix_pipeline.dart:239-244` | `cold_start_warmup_gate.dart` | UI isolate | `O(1)` | 6 fixes < 12 m or 15 s fallback. |
| 3 | Recent step lookup + `FixPlausibilityGate.evaluate` | `nav_fix_pipeline.dart:253-262` | `mountain_power_engine.dart`, `fix_plausibility_gate.dart` | UI isolate | `O(s)` | Linear scan over 5-min step queue in `_engine.recentSteps`, then `O(1)` gate. |
| 4 | `MountainPowerEngine.ingestGpsFix` | `nav_fix_pipeline.dart:265-273` | `mountain_power_engine.dart:284-340` | UI isolate | `O(s)` | `_cadenceAt` scans recent step window; updates vehicle & stationary state. |
| 5 | `StepKalmanFilter.update` | `nav_fix_pipeline.dart:282-287` | `step_kalman_filter.dart` | UI isolate | `O(1)` | Fixed 4×4 Kalman update (resets on gate re-anchor). |
| 6 | `LookaheadTrailSmoother.smooth` (`DI-3`) | `nav_fix_pipeline.dart:305-318` | `lookahead_trail_smoother.dart:71-110` | UI isolate | `O(log n)` w/ hint, **`O(n)` w/o hint** | `_activeTrailSegmentHint()` (`navigation_screen.dart:1717-1732`) is `O(log n)` when `lastMatchedAlongTrackM != null`; falls back to `O(n)` full-trail scan before first match (**NAV-21**). |
| 7 | `GpsHealthWatchdog` (`onRawFix`, `onAcceptedFix`/`onRejectedFix`) | `navigation_screen.dart:1141-1151` | `gps_health_watchdog.dart` | UI isolate | `O(1)` | Ring buffer of recent fix timestamps & accuracy verdicts. |
| 8 | DEM sampling + Baro anchor (`onTerrainElevation`) | `navigation_screen.dart:1167-1179` | `dem_tile_grid.dart:453-464`, `navigation_stats_provider.dart` | UI isolate | `O(1)` | Bilinear tile lookup in LRU map; enqueues async tile fetch if online & missing. Runs **after** stage 6 read `baroAltitudeM` (**NAV-04**). |
| 9 | `CooperativeGpsFusion.fuse` + `GroupConsensusGuard` | `navigation_screen.dart:1198-1202` | `nav_track_progress_controller.dart`, `cooperative_gps_fusion.dart:188-340` | UI isolate | `O(p)` | Scans peers for proximity/consensus; `O(1)` when not in a group. |
| 10 | `NavTrackProgressController.onFilteredFix` | `navigation_screen.dart:1228` | `nav_track_progress_controller.dart:433-468` | UI isolate | `O(1)` | No-op in nav mode if `_trackMatcher != null`; publishes recording dot directly. |
| 11 | `Navigation.onPosition` (`RouteMapMatcher` + breadcrumb) | `navigation_screen.dart:1233-1243` | `navigation_provider.dart:157-214` | UI isolate | `O(m)` amortized (`O(1)` windowed) | Appends `Wpt`, matches Valhalla `shape` (`<= 500` pts), triggers `ref.listen(_navProviderInstance)` (`4774`). |
| 12 | `NavigationStatsNotifier.onFilteredFix` (`WeightedGpsAltitudeFilter`) | `navigation_screen.dart:1244` | `navigation_stats_provider.dart:326-420`, `weighted_gps_altitude_filter.dart` | UI isolate | `O(1)` | Fixed 8-sample window EWMA; bypassed if baro stops > 10 s (**NAV-04**). |
| 13 | `ReturnToStartDetector.evaluate` | `navigation_screen.dart:1248-1253` | `return_to_start_detector.dart:90-180` | UI isolate | `O(1)` | Distance to `_startLat/_startLon` + excursion peak + stationary timer check. |
| 14 | `NavCameraFollowController.onFix` | `navigation_screen.dart:1254-1267` | `nav_camera_follow_controller.dart` | UI isolate | `O(1)` | Bearing/speed follow & optional camera animation. |
| 15 | `TrackPositionMatcher.matchDetailed` + `EtaCalculator` | `navigation_screen.dart:1282-1295` | `nav_track_progress_controller.dart:960-1026`, `track_position_matcher.dart` | Worker isolate (`_terrainWorker != null`) or UI isolate fallback | `O(1)` amortized (200 m bucket) + `O(log n)` ETA; **`O(n)`** if >3.2 km fallback | Dispatched off-UI when `_terrainWorker` is up; runs synchronously on UI isolate until worker spawn completes or in test mode. |
| 16 | `DisplaySnapper.update` + `GpsPaceCoaster.ingestFix` + `sideOfTrail` | `nav_track_progress_controller.dart:1043-1086` | `nav_track_progress_controller.dart:53-149`, `gps_pace_coaster.dart`, `off_trail_side.dart:14-54` | UI isolate | `O(log n)` | Runs inside `applyNavMatchDetail` after match returns. |
| 17 | `OffTrailAlertGate.update` (+ `_refreshBacktrackCandidate` on enter) | `nav_track_progress_controller.dart:1088-1091, 1190-1224` | `off_trail_alert_gate.dart`, `backtrack_route.dart:61-106`, `nav_track_progress_controller.dart:1429-1496` | UI isolate | `O(1)` steady; **`O(B + k*n)`** on `leftTrail` / reroute | Copies full breadcrumb `O(B)` and linear-scans all `n` trail points per hop (**NAV-05**). |
| 18 | `AlternateRouteDetector.observe` | `nav_track_progress_controller.dart:1092-1096, 1266-1287` | `alternate_route_detector.dart` | UI isolate | `O(1)` (async Valhalla HTTP on trigger) | Evaluates approach stability over 3 samples; triggers `_fetchAlternate` at most after 2 gated checks. |
| 19 | `WrongDirectionDetector.evaluate` | `nav_track_progress_controller.dart:1100-1106, 1230-1264` | `wrong_direction_detector.dart:60-138` | UI isolate | `O(1)` | Checks monotonic reverse fixes & 25 m hairpin guard (`DJ-4`). |
| 20 | `OffTrailRouter` (off-trail reroute when > threshold & gated) | `nav_track_progress_controller.dart:1157-1163, 1627-1729` | `off_trail_router.dart:219-850`, `nav_terrain_worker_isolate.dart:699-770` | Worker isolate (`_terrainWorker != null`) | **`O(n + G log G)`** (`G <= 32,400` grid cells) | Always runs `_refreshBacktrackCandidate` **`O(B + k*n)` on UI isolate** before sending `'reroute'` to worker; races when sheet open (**NAV-02**). |
| 21 | `NavLiveSyncController.onLiveCommunityFix` (Waze prompt, BLE group, group alerts, SOS responder rescue route) | `navigation_screen.dart:1297-1300` | `nav_live_sync_controller.dart:280-303`, `navigation_screen.dart:2602-2625, 3882` | UI isolate | `O(r + p)` steady; **`O(n + G log G)`** on SOS responder gate | `_onSosCommunityFix` calls `OffTrailRouter.computeDirectRescueRoute` **synchronously on UI isolate** when responding to SOS (**NAV-03**). |

*(Note: Stages 16–20 execute inside `applyNavMatchDetail` for every matched navigation fix.)*

### 2. Per-Fix Listeners & Subscriptions Attached in `NavigationScreen` / Widgets

Total active per-fix listener callbacks triggered synchronously/reactively per GPS fix: **14 distinct listener registrations** (resulting in **17 callback executions per matched fix** because 3 callbacks are double-registered on both `liveTrackMeters` and `etaListenable`, **NAV-01**).

| # | Observable / Provider | Listener Callback | Registration Location | Triggered Per Fix? | Complexity per Invocation | Issue |
|---|---|---|---|---|---|---|
| 1 | `_positionStream` | `_subscribeToPositionStream` body | `navigation_screen.dart:1125` | Every GPS fix | Sum of Stages #1–#21 | — |
| 2 | `_trackProgress.displayPosition` | `_onDisplayPositionChanged` -> `_cameraFollow.animateMarkerTo` | `navigation_screen.dart:681, 1749` | Every fix (or stationary hold) | `O(1)` | Updates map puck source. |
| 3 | `_trackProgress.etaListenable` | `syncMiniBarDistance` | `navigation_screen.dart:729` | Every matched fix | `O(1)` | Also fires on `_statsProviderInstance` (`730`). |
| 4 | `_trackProgress.liveTrackMeters` | `_syncSwitchedManeuverIndex` | `navigation_screen.dart:733, 2425` | Every matched fix | `O(log M)` / maneuver scan | **Double-fired** with #5 (**NAV-01**). |
| 5 | `_trackProgress.etaListenable` | `_syncSwitchedManeuverIndex` | `navigation_screen.dart:734, 2425` | Every matched fix | Same as #4 | **Double-fired** with #4 (**NAV-01**). |
| 6 | `_trackProgress.etaListenable` | `_lockScreenSyncListener` (`_syncLockScreenSnapshot`) | `navigation_screen.dart:875, 2144` | Every matched fix | `O(M + m)` (`ref.read(trailProvider)` + `ref.read(_navProviderInstance)` + `applyTrailMarkingToManeuvers`) | **Quad-attached** (#6–#9); runs **2×/fix** (`liveTrackMeters` + `etaListenable`), hashes full route shape via `ref.read` (**NAV-01**). |
| 7 | `_trackProgress.liveTrackMeters` | `_lockScreenSyncListener` (`_syncLockScreenSnapshot`) | `navigation_screen.dart:876, 2144` | Every matched fix | Same as #6 | Same (**NAV-01**). |
| 8 | `_trackProgress.offTrailListenable` | `_lockScreenSyncListener` (`_syncLockScreenSnapshot`) | `navigation_screen.dart:877, 2144` | On off-trail state transitions | Same as #6 | — |
| 9 | `_trackProgress.solarForecastListenable` | `_lockScreenSyncListener` (`_syncLockScreenSnapshot`) | `navigation_screen.dart:878, 2144` | On solar recompute | Same as #6 | — |
| 10 | `_trackProgress.liveTrackMeters` | `_onProgressVoiceTick` (`_evaluateVoiceCues`, `_evaluateTurnWake`, `_evaluateClimbsAndWaypoints`) | `navigation_screen.dart:989, 1399` | Every matched fix | `O(c + w log w)` | **Double-fired** with #11; scans climbs & sorts waypoints twice per fix (**NAV-01**). |
| 11 | `_trackProgress.etaListenable` | `_onProgressVoiceTick` | `navigation_screen.dart:990, 1399` | Every matched fix | `O(c + w log w)` | **Double-fired** with #10 (**NAV-01**). |
| 12 | `_trackProgress.offTrailListenable` | `_evaluateTurnWake` | `navigation_screen.dart:5500, 5537` | On off-trail transitions | `O(M)` bounded advance | Scans maneuvers when active. |
| 13 | `_trackProgress.wrongDirectionPrompt` | `_onWrongDirectionChanged` | `navigation_screen.dart:991, 1405` | On wrong-dir transitions | `O(1)` | Updates TTS / turn wake on state flip. |
| 14 | `_gpsWatchdog.snapshotNotifier` | `_onWatchdogSnapshotForVoice` | `navigation_screen.dart:984, 1413` | On watchdog issue changes | `O(1)` | — |
| 15 | `ref.listenManual(_statsProviderInstance)` | Frozen/walked-distance/baro mirror + `_syncCoasterTimer` | `navigation_screen.dart:797-805`, `730` | Every accepted non-frozen fix & 1 s tick | `O(1)` | `distanceMeters`/`elapsed` updates. |
| 16 | `ref.listen(_navProviderInstance)` (`build`) | `_syncLockScreenSnapshot` (maneuver change) + `_mapSources.pushBreadcrumbSources` (breadcrumb length change) | `navigation_screen.dart:4774-4783` | On breadcrumb append (`O(1)`), maneuver advance | `O(1)` per crumb; `O(B)` every 250 crumbs (`simplifyBreadcrumbForMap`) | Incremental GeoJSON push every crumb when `_mapShown`. |
| 17 | `_liveSync.nearbyPromptReport` | `_onNearbyPromptChanged` | `navigation_screen.dart:873, 2100` | When entering/leaving `< 150 m` of a report | `O(1)` | Posts/clears background proximity notification. |

---

## L3 Split Seams for God Files

### 1. `app/lib/routes/navigation_screen.dart` (6102 lines)

Currently mixes GPS ingestion, outdoor voice/wake/climb/return orchestration, BLE mesh & SOS outbox/responder flow, group session RPCs, trail-switching/reversing, map/style callbacks, recording export, and the full 730-line `build` tree in a single `_NavigationScreenState`.

| Line Range | Current Responsibility | Target Filename | Extracted Seam / Notes |
|---|---|---|---|
| `162–261` | Pure lock-screen snapshot & maneuver trail-marking builders (`applyTrailMarkingToManeuvers`, `buildNavLockSnapshot`) | `app/lib/services/navigation/nav_lock_screen_presenter.dart` | Already imported in `navigation_screen.dart`; move pure formatting helpers next to `NavLockScreenPresenter`. |
| `1458–1677` | GPS health / battery / warmup status banner & pill builders (`_buildGpsHealthBanners`, `_gpsHealthPill`) | `app/lib/components/navigation/nav_gps_health_banners.dart` | Pure stateless UI widget taking listenables & callbacks (`_warmupStateNotifier`, `_gpsWatchdog`, `_batteryWarningBannerDismissed`). |
| `2249–2498`, `2029–2060` | Trail switching, `_terrainSwitchApproach`, switched maneuver index sync & persistence restore | `app/lib/services/navigation/nav_trail_switch_controller.dart` | Isolates switched-trail state (`_switchedTrailId`, `_switchedResponse`, `_switchedManeuverStartM`, `_switchedIndex`) and eliminates duplicated `_maneuverStartMetersForResponse`. |
| `2602–3956` | SOS outbox, BLE SOS mesh handlers (`_onBleSos*`), responder routing (`_handleRespondComing`, `_handleCancelRespond`, `_recomputeRescueRoute`), offline group upgrade & relay flush | `app/lib/services/navigation/nav_sos_coordinator.dart` | Separates ~1,350 lines of SOS/BLE/Salvamont safety orchestration from map & turn-by-turn UI state; moves `_recomputeRescueRoute` off UI isolate (`NAV-03`). |
| `2819–3038` | Live Group create / join / leave / BLE peer session glue | `app/lib/services/navigation/nav_group_actions_controller.dart` | Bridges `NavLiveSyncController`, `BleMeshEngine`, and `showLiveGroupSheet`. |
| `1343–1456`, `5477–5842` | Smart outdoor features: voice cues, turn-screen wake, climb auto-switch, return-to-start evaluation & banner | `app/lib/services/navigation/smart_outdoor_coordinator.dart` | Owns `_turnWakeController`, `_voicePlanner`, `_voiceCoach`, `_returnToStartDetector`, `_outdoorPrefs`, climb dismiss/expand tracking. |
| `4540–4688`, `5844–6102` | Recorded GPX save/post-tour flow, pin-highlight bottom sheet, and exit confirmation | `app/lib/components/navigation/nav_post_tour_actions.dart` | Moves modal form sheets (~380 lines) out of `_NavigationScreenState`. |

### 2. `app/lib/util/navigation/off_trail_router.dart` (2338 lines)

Currently places heap/obstacle primitives, two 400+ line A* terrain routers (`compute` and `computeDirectRescueRoute` with duplicated IDW/grid/edgeCost/smoothing), Valhalla HTTP access/rejoin clients, polyline geometry/interpolation helpers, and string-pull/Chaikin smoothing in one file.

| Line Range | Current Responsibility | Target Filename | Extracted Seam / Notes |
|---|---|---|---|
| `1–183` | Result/request types (`OffTrailMode`, `OffTrailRerouteResult`, `_RejoinCandidate`, `_ProjectedObstacle`, `_IntMinHeap`) | `app/lib/util/navigation/off_trail_types.dart` | Pure value models & binary min-heap used by both A* and Valhalla layers. |
| `219–851`, `1911–2338` | Unified terrain grid builder, IDW fallback, 16-neighbor Tobler/cliff A* kernel + trail-rejoin & point-to-point wrappers | `app/lib/util/navigation/off_trail_astar_kernel.dart` | Extracts single shared `_solveTerrainGridAStar(...)` parameterized by goal-target generator so `compute` and `computeDirectRescueRoute` share zero duplicated A* code (`NAV-12`). |
| `852–1337` | Online Valhalla hybrid rejoin (`computeHybridWithValhalla`), access route, point route (`computeValhallaRouteToPoint`), JSON/Geo helpers | `app/lib/util/navigation/off_trail_valhalla_client.dart` | Separates HTTP/Dio & cancel-token networking from pure offline DEM geometry. |
| `1504–1910` | Polygon hit tests, tangent escape point, Chaikin & line-of-sight shortcut smoothing (`_chaikinSmoothSafely`, `_smoothPathSafely`, `_canShortcut`) | `app/lib/util/navigation/off_trail_path_smoother.dart` | Independent geometry-smoothing stage usable by both trail-rejoin and rescue paths. |

### 3. `app/lib/components/navigation/group_sheet.dart` (2092 lines)

Currently holds pure code/distance formatting helpers, dialog/sheet entry point, API create/join/leave/watch-link mutation logic, and a 1,300-line `_LiveGroupSheetState` mixing Group Live tab, Family Watch banner & actions, Plan-ahead sharing subpage, and Member list rows.

| Line Range | Current Responsibility | Target Filename | Extracted Seam / Notes |
|---|---|---|---|
| `31–164` | Pure helpers (`normalizeGroupCodeInput`, `formatGroupCode`, `generateOfflineGroupCode8`, `parseGroupHexColor`, `formatRelativeGroupDistance`) | `app/lib/components/navigation/group_format_utils.dart` | Zero-widget utilities directly unit-testable without Flutter bindings. |
| `935–1136`, `1137–1588` | Active group code/share card & family watch link banner/row widgets | `app/lib/components/navigation/group_active_cards.dart` | Stateless subwidgets (`GroupActiveCodeCard`, `GroupFamilyLinkRow`, `GroupBleOffNotice`) receiving view data and callbacks. |
| `1589–1745`, `1929–2077` | Join code input section, member list row, and bottom links | `app/lib/components/navigation/group_join_and_members.dart` | Separates join form + member status rows (~320 lines). |
| `1746–1928` | Plan-ahead hiking window / shareable schedule subpage (`_buildPlanSubpage`) | `app/lib/components/navigation/group_plan_subpage.dart` | Self-contained subpage inside the sheet modal. |

### 4. `app/lib/services/navigation/nav_track_progress_controller.dart` (1912 lines)

Currently combines display position snapping (`DisplaySnapper`), worker isolate lifecycle & message dispatch, cooperative peer fusion, off-trail alert/backtrack/A* reroute orchestration, wrong-direction & alternate-route detectors, ETA/coaster ticking, and solar forecast updates in one 1912-line class.

| Line Range | Current Responsibility | Target Filename | Extracted Seam / Notes |
|---|---|---|---|
| `37–150` | `DisplayPosition` & `DisplaySnapper` (track-snapping hysteresis state machine) | `app/lib/util/navigation/display_snapper.dart` | Pure synchronous geometry helper (`113` lines) with no dependency on worker/timers. |
| `524–627`, `1871–1885` | Worker isolate spawning, override store restore, solar forecast dispatch (`_spawnWorker`, `_restoreOverrideThenSpawn`, `updateSolarForecast`) | `app/lib/services/navigation/nav_worker_coordinator.dart` | Owns worker generation tokens, retry backoff (`_kWorkerRetryInterval`), and message lifecycle (`NAV-10`). |
| `1190–1229`, `1429–1851` | Off-trail alert gate, backtrack calculation, mode/choice selection, double-mode reroute scheduling, far-preview access route, off-trail chart spots | `app/lib/services/navigation/off_trail_coordinator.dart` | Isolates off-trail state & 3-option coordination (`shortest`, `minClimb`, `backtrack`) from on-trail matching. |
| `1230–1428` | Wrong-direction reversal handling, Valhalla alternate-route detector/fetcher, 1-tap route-switch offers | `app/lib/services/navigation/route_deviation_detectors.dart` | Clean cohesive unit managing `_wrongDirectionDetector`, `_alternateDetector`, and offer TTLs. |

---

## Findings

```yaml
id: NAV-01
lens: L5
title: "Double listener registration on liveTrackMeters and etaListenable runs lock-screen ref.reads and voice/climb ticks twice per GPS fix"
where:
  - "app/lib/routes/navigation_screen.dart:733-734"
  - "app/lib/routes/navigation_screen.dart:875-880"
  - "app/lib/routes/navigation_screen.dart:989-990"
  - "app/lib/routes/navigation_screen.dart:2144-2156"
  - "app/lib/services/navigation/nav_track_progress_controller.dart:1098-1137"
quote: |
  // app/lib/routes/navigation_screen.dart:733-734
      _trackProgress.liveTrackMeters.addListener(_syncSwitchedManeuverIndex);
      _trackProgress.etaListenable.addListener(_syncSwitchedManeuverIndex);
  // app/lib/routes/navigation_screen.dart:874-880
      _lockScreenSyncListener = _syncLockScreenSnapshot;
      _trackProgress.etaListenable.addListener(_lockScreenSyncListener!);
      _trackProgress.liveTrackMeters.addListener(_lockScreenSyncListener!);
      _trackProgress.offTrailListenable.addListener(_lockScreenSyncListener!);
      _trackProgress.solarForecastListenable.addListener(
        _lockScreenSyncListener!,
      );
  // app/lib/routes/navigation_screen.dart:989-990
      _trackProgress.liveTrackMeters.addListener(_onProgressVoiceTick);
      _trackProgress.etaListenable.addListener(_onProgressVoiceTick);
  // app/lib/routes/navigation_screen.dart:2149-2156
      final trail = ref.read(trailProvider(_activeTrailId)).value;
      final markedManeuvers = applyTrailMarkingToManeuvers(
        _activeResponse.maneuvers,
        l10n,
        trail,
      );
      final navState = ref.read(_navProviderInstance);
      final eta = _trackProgress.etaListenable.value;
proof:
  - cmd: "git grep -n --untracked -w _syncLockScreenSnapshot -- app/lib/routes/navigation_screen.dart"
    out: |
      app/lib/routes/navigation_screen.dart:874:    _lockScreenSyncListener = _syncLockScreenSnapshot;
      app/lib/routes/navigation_screen.dart:1742:    _syncLockScreenSnapshot();
      app/lib/routes/navigation_screen.dart:1804:        _syncLockScreenSnapshot();
      app/lib/routes/navigation_screen.dart:1842:        _syncLockScreenSnapshot();
      app/lib/routes/navigation_screen.dart:1996:    _syncLockScreenSnapshot();
      app/lib/routes/navigation_screen.dart:2144:  void _syncLockScreenSnapshot() {
      app/lib/routes/navigation_screen.dart:2400:    _syncLockScreenSnapshot();
      app/lib/routes/navigation_screen.dart:2442:    _syncLockScreenSnapshot();
      app/lib/routes/navigation_screen.dart:4778:        _syncLockScreenSnapshot();
checked: "Checked all addListener sites for liveTrackMeters and etaListenable in navigation_screen.dart and both ValueNotifier assignments inside NavTrackProgressController.applyNavMatchDetail."
cost: "Every matched GPS fix mutates both _liveTrackMeters (line 1099) and _etaNotifier.value (line 1135/1166), synchronously executing _syncSwitchedManeuverIndex, _syncLockScreenSnapshot (including ref.read(trailProvider) + ref.read(_navProviderInstance) + applyTrailMarkingToManeuvers, explicitly banned from the per-fix hot path by lines 1127-1130), and _onProgressVoiceTick (climb scan + waypoint sort) TWICE per GPS fix on the UI isolate."
fix: "Attach _syncSwitchedManeuverIndex, _lockScreenSyncListener, and _onProgressVoiceTick only to _trackProgress.etaListenable (updated once at the end of applyNavMatchDetail after _lastMatchedAlongTrackM is committed), and cache current Trail? / currentManeuverIndex instead of calling ref.read(_navProviderInstance) inside _syncLockScreenSnapshot."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-02
lens: L5
title: "Double-mode off-trail reroute sends shortestSafe then minClimb with same generation, cancelling shortestSafe's Valhalla request in the worker"
where:
  - "app/lib/services/navigation/nav_track_progress_controller.dart:1646-1679"
  - "app/lib/services/navigation/nav_terrain_worker_isolate.dart:699-737"
quote: |
  // app/lib/services/navigation/nav_track_progress_controller.dart:1646-1660
      final modesToCompute = _offTrailSheetOpen
          ? const <OffTrailMode>[OffTrailMode.shortestSafe, OffTrailMode.minClimb]
          : <OffTrailMode>[_offTrailMode];
      if (worker != null && !worker.isDisposed) {
        for (final mode in modesToCompute) {
          unawaited(
            worker
                .computeReroute(
                  generation: myGen,
  // app/lib/services/navigation/nav_terrain_worker_isolate.dart:699-708
        if (cmd == 'reroute') {
          final gen = raw[2] as int;
          if (gen < latestGen) {
            out.send(<Object?>[reqId, 'null']);
            return;
          }
          latestGen = gen;
          activeValhallaCancel?.cancel('superseded');
          activeValhallaCancel = null;
proof:
  - cmd: "git grep -n --untracked activeValhallaCancel -- app/lib/services/navigation/nav_terrain_worker_isolate.dart"
    out: |
      app/lib/services/navigation/nav_terrain_worker_isolate.dart:498:  CancelToken? activeValhallaCancel;
      app/lib/services/navigation/nav_terrain_worker_isolate.dart:590:      activeValhallaCancel?.cancel('superseded');
      app/lib/services/navigation/nav_terrain_worker_isolate.dart:591:      activeValhallaCancel = null;
      app/lib/services/navigation/nav_terrain_worker_isolate.dart:595:      activeValhallaCancel?.cancel('dispose');
      app/lib/services/navigation/nav_terrain_worker_isolate.dart:706:        activeValhallaCancel?.cancel('superseded');
      app/lib/services/navigation/nav_terrain_worker_isolate.dart:707:        activeValhallaCancel = null;
      app/lib/services/navigation/nav_terrain_worker_isolate.dart:770:          activeValhallaCancel = token;
checked: "Read both caller loop in nav_track_progress_controller.dart:1646-1679 and async ReceivePort handler in nav_terrain_worker_isolate.dart:699-775."
cost: "While the Abatere sheet is open (_offTrailSheetOpen == true), shortestSafe and minClimb share generation = myGen. Because the worker ReceivePort callback is async and awaits prefetchCorridor / Valhalla HTTP, the second message (minClimb) runs before shortestSafe's hybrid Valhalla request finishes and immediately cancels activeValhallaCancel, dropping shortestSafe's online road-rejoin upgrade."
fix: "Only cancel activeValhallaCancel when gen > latestGen (a genuinely newer position/recompute generation), or include mode in the cancellation/concurrency key (or compute both modes inside a single worker request per generation)."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-03
lens: L5
title: "OffTrailRouter.computeDirectRescueRoute (16-neighbor terrain A*) runs synchronously on UI isolate on SOS responder GPS fixes and trail switch"
where:
  - "app/lib/routes/navigation_screen.dart:2343-2354"
  - "app/lib/routes/navigation_screen.dart:2618-2622"
  - "app/lib/routes/navigation_screen.dart:3882-3892"
  - "app/lib/routes/navigation_screen.dart:3977-4004"
quote: |
  // app/lib/routes/navigation_screen.dart:2618-2621
      if (_rescueRouteGate.shouldFire(fix, now)) {
        _recomputeRescueRoute(fix, responding, syncWithServer: true);
      }
  // app/lib/routes/navigation_screen.dart:3882-3892
      final route = OffTrailRouter.computeDirectRescueRoute(
        userPos: userPos,
        userEleM: _lastKnownAltitudeM,
        targetPos: targetPos,
        targetEleM: sos.ele > 0 ? sos.ele : null,
        referencePoints: _navTrackPoints,
        sampler: _demGrid.sampleElevation,
        mode: _trackProgress.offTrailMode,
        localeCode: _localeCode,
        isCycling: _trackProgress.isCycling,
      );
proof:
  - cmd: "git grep -n --untracked -w computeDirectRescueRoute -- app/lib"
    out: |
      app/lib/routes/navigation_screen.dart:2343:    final res = OffTrailRouter.computeDirectRescueRoute(
      app/lib/routes/navigation_screen.dart:3882:    final route = OffTrailRouter.computeDirectRescueRoute(
      app/lib/routes/navigation_screen.dart:3977:          final refreshed = OffTrailRouter.computeDirectRescueRoute(
      app/lib/routes/navigation_screen.dart:3994:    final route = OffTrailRouter.computeDirectRescueRoute(
      app/lib/util/navigation/off_trail_router.dart:941:        final headConn = computeDirectRescueRoute(
      app/lib/util/navigation/off_trail_router.dart:966:        final tailConn = computeDirectRescueRoute(
      app/lib/util/navigation/off_trail_router.dart:1911:  static OffTrailRerouteResult? computeDirectRescueRoute({
      app/lib/util/navigation/off_trail_router.dart:2317:/// Top-level convenience wrapper for [OffTrailRouter.computeDirectRescueRoute].
      app/lib/util/navigation/off_trail_router.dart:2318:OffTrailRerouteResult? computeDirectRescueRoute({
      app/lib/util/navigation/off_trail_router.dart:2328:}) => OffTrailRouter.computeDirectRescueRoute(
checked: "Inspected all 4 NavigationScreen callers and verified NavTerrainWorkerIsolate exposes no rescue/point-to-point command."
cost: "Unlike off-trail rejoin (offloaded to NavTerrainWorkerIsolate), responder SOS routing every 20 m / 12 s in _onSosCommunityFix (2619), Salvamont routing (_routeToPoint:3977, 3994), and trail-switch approach (_terrainSwitchApproach:2343) execute a 180x180 16-neighbor A* grid search, IDW elevation fallback, string-pulling, and Chaikin smoothing synchronously on the UI isolate, freezing UI frames during live SOS response."
fix: "Add a 'rescueRoute' message to NavTerrainWorkerIsolate (or run OffTrailRouter.computeDirectRescueRoute inside Isolate.run with DemTileGrid.terrainSnapshotAround) and pass a generation guard so UI-thread frame rendering stays unblocked."
effort: M
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-04
lens: L2
title: "Barometer DEM anchoring happens after NavFixPipeline reads baroAltitudeM, and >10s baro dropout skips WeightedGpsAltitudeFilter"
where:
  - "app/lib/routes/navigation_screen.dart:1131-1190"
  - "app/lib/util/navigation/nav_fix_pipeline.dart:299-302"
  - "app/lib/provider/navigation_stats_provider.dart:333-336"
  - "app/lib/provider/navigation_stats_provider.dart:385-402"
quote: |
  // app/lib/routes/navigation_screen.dart:1131, 1168-1189
        final result = _fixPipeline.onPosition(pos);
  ...
          final demEle = _demGrid.sampleElevation(pos.latitude, pos.longitude);
          if (demEle != null) {
            _statsNotifier.onTerrainElevation(demEle, accuracyM: pos.accuracy, at: f.time);
          }
  ...
        final baroAlt = _statsNotifier.baroAltitudeM;
  ...
        final usableAlt = baroAlt ?? f.altitudeM ?? result.raw.altitudeM;
  // app/lib/provider/navigation_stats_provider.dart:333, 385-392
      useGpsEwma: !_baro.hasBaroSamples,
  ...
      if (_baro.hasBaro(at)) {
        _lastAltitude = null;
      } else if (altitudeM != null && altitudeM.isFinite) {
        double? effectiveAlt = altitudeM;
        if (useGpsEwma) {
          final smoothed = _gpsAltFilter.push(
proof:
  - cmd: "git grep -n --untracked -w hasBaroSamples -- app/lib"
    out: |
      app/lib/provider/navigation_stats_provider.dart:192:  /// on [onFilteredFix] when [_baro.hasBaroSamples] is false.
      app/lib/provider/navigation_stats_provider.dart:333:    useGpsEwma: !_baro.hasBaroSamples,
      app/lib/util/navigation/baro_altitude_filter.dart:58:  bool get hasBaroSamples => _relM != null;
      app/lib/util/navigation/weighted_gps_altitude_filter.dart:37:/// (`BaroAltitudeFilter.hasBaroSamples == false`) or as a secondary reference.
checked: "Verified call order in _subscribeToPositionStream and compared BaroAltitudeFilter.hasBaroSamples vs BaroAltitudeFilter.hasBaro(at)."
cost: "Two altitude state bugs: (1) On the first DEM-anchored fix (or after tile load/re-anchor), _fixPipeline.onPosition reads _statsNotifier.baroAltitudeM before line 1170 anchors _baro, so FilteredFix.altitudeM receives raw GPS altitude while usableAlt (breadcrumb/live sync) gets the freshly anchored barometer altitude. (2) Once a barometer sample has ever arrived (_baro.hasBaroSamples == true), if the barometer stops delivering samples for >10s (_baro.hasBaro(at) == false), useGpsEwma stays false and raw unfiltered GPS altitude spikes feed straight into elevationGainMeters/elevationLossMeters."
fix: "Anchor _demGrid -> _statsNotifier.onTerrainElevation before _fixPipeline.onPosition (or before reading _fusedAltitudeM when pos.accuracy <= maxAnchorAccuracyM), and change line 333 to `useGpsEwma: !_baro.hasBaro(fix.time)`."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-05
lens: L5
title: "computeBacktrackRoute allocates full breadcrumb O(B) and linear-scans all n trail segments O(k*n) on UI isolate per off-trail trigger/reroute"
where:
  - "app/lib/util/navigation/backtrack_route.dart:68-96"
  - "app/lib/services/navigation/nav_track_progress_controller.dart:1429-1453"
  - "app/lib/services/navigation/nav_track_progress_controller.dart:1485-1496"
  - "app/lib/services/navigation/nav_track_progress_controller.dart:1635"
quote: |
  // app/lib/util/navigation/backtrack_route.dart:68-95
    final valid = <Wpt>[
      for (final w in breadcrumb)
        if (w.lat != null && w.lon != null && w.lat!.isFinite && w.lon!.isFinite) w,
    ];
    if (valid.length < 2) return null;
    for (var i = valid.length - 2; i >= 0; i--) {
      ...
      if (cumDistM > maxBackM) return null;
      final ct = crossTrackM(curr.lat, curr.lon);
      if (ct.isFinite && ct <= onTrailM) { rejoinIdx = i; break; }
    }
  // app/lib/services/navigation/nav_track_progress_controller.dart:1440-1450
      for (var i = 0; i < _navTrackPoints.length - 1; i++) {
        final a = _navTrackPoints[i];
        final b = _navTrackPoints[i + 1];
proof:
  - cmd: "git grep -n --untracked -w _refreshBacktrackCandidate -- app/lib"
    out: |
      app/lib/services/navigation/nav_track_progress_controller.dart:1218:        _refreshBacktrackCandidate();
      app/lib/services/navigation/nav_track_progress_controller.dart:1485:  void _refreshBacktrackCandidate() {
      app/lib/services/navigation/nav_track_progress_controller.dart:1635:    _refreshBacktrackCandidate();
      app/lib/services/navigation/nav_track_progress_controller.dart:1734:      _refreshBacktrackCandidate();
checked: "Inspected computeBacktrackRoute and all 3 UI-thread callers in NavTrackProgressController."
cost: "Every off-trail alert, Abatere sheet open, and off-trail reroute copies the entire session breadcrumb O(B) on the UI isolate (even when returning null after 1000 m), and each backward hop calls _crossTrackToTrailM which scans all n _navTrackPoints segments O(k*n) instead of using TrackPositionMatcher's 200 m spatial grid."
fix: "Iterate breadcrumb backward directly (stopping once cumDistM > maxBackM without copying earlier points) and pass `_trackMatcher?.matchDetailed(Geographic(lat: lat, lon: lon))?.crossTrackMeters ?? _crossTrackToTrailM(lat, lon)` as crossTrackM."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-06
lens: L5
title: "_programmaticClimbExpandDepth decrements in first postFrameCallback before toggle()'s sheet animation starts, prematurely dismissing active climb"
where:
  - "app/lib/routes/navigation_screen.dart:5653-5670"
  - "app/lib/routes/navigation_screen.dart:5700-5714"
  - "app/lib/components/navigation/nav_button_row.dart:41-54"
quote: |
  // app/lib/routes/navigation_screen.dart:5657-5670
      _programmaticClimbExpandDepth++;
      if (!_sheetElevationToggle.showingElevation) {
        _sheetElevationToggle.toggle(
          sheetController: _sheetController,
          elevationSheetSize: elevationSnap,
          statsSnapSize: statsSnap,
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_programmaticClimbExpandDepth > 0) _programmaticClimbExpandDepth--;
        });
        return;
      }
  // app/lib/components/navigation/nav_button_row.dart:41-52
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_disposed &&
              generation == _toggleGeneration &&
              _showingElevation &&
              sheetController.isAttached) {
            unawaited(
              sheetController.animateTo(elevationSheetSize, ...),
            );
          }
        });
proof:
  - cmd: "git grep -n --untracked -w _programmaticClimbExpandDepth -- app/lib/routes/navigation_screen.dart"
    out: "app/lib/routes/navigation_screen.dart:485:  int _programmaticClimbExpandDepth = 0;\napp/lib/routes/navigation_screen.dart:5657:    _programmaticClimbExpandDepth++;\napp/lib/routes/navigation_screen.dart:5665:        if (_programmaticClimbExpandDepth > 0) {\napp/lib/routes/navigation_screen.dart:5666:          _programmaticClimbExpandDepth--;\napp/lib/routes/navigation_screen.dart:5681:              if (_programmaticClimbExpandDepth > 0) {\napp/lib/routes/navigation_screen.dart:5682:                _programmaticClimbExpandDepth--;\napp/lib/routes/navigation_screen.dart:5688:    if (_programmaticClimbExpandDepth > 0) {\napp/lib/routes/navigation_screen.dart:5689:      _programmaticClimbExpandDepth--;\napp/lib/routes/navigation_screen.dart:5709:        _programmaticClimbExpandDepth == 0 &&"
checked: "Traced postFrameCallback execution order between _expandSheetForClimb, NavSheetElevationToggleController.toggle, and _onSheetExtentChanged."
cost: "Both _sheetElevationToggle.toggle() and _expandSheetForClimb() schedule addPostFrameCallback during the same frame; _programmaticClimbExpandDepth is decremented back to 0 before the 300 ms sheetController.animateTo completes (and in the immediate frame while sheetController.size may still be <= snaps.stats + 0.02), allowing _onSheetExtentChanged to reset _elevationSheetWasExpanded and erroneously call _dismissActiveClimb()."
fix: "Hold _programmaticClimbExpandDepth > 0 across the Future returned by toggle() (or add an optional onAnimationComplete callback on NavSheetElevationToggleController.toggle) so it decrements only when animateTo settles, matching the branch on lines 5680-5684."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-07
lens: L5
title: "PeakFinderSheet initial open runs synchronous 720-ray DEM computePanorama on UI isolate despite computePanoramaInBackground helper right below"
where:
  - "app/lib/routes/navigation_screen.dart:4038-4061"
quote: |
  // app/lib/routes/navigation_screen.dart:4038-4046
      final panorama = ValueNotifier<HorizonPanorama>(
        _peakFinder.computePanorama(
          _demGrid, center.lat, center.lon,
          _statsNotifier.baroAltitudeM, localeCode: _localeCode,
        ),
      );
  // app/lib/routes/navigation_screen.dart:4054-4061
        final at = observer();
        final next = await _peakFinder.computePanoramaInBackground(
          _demGrid.terrainSnapshotAround(at.lat, at.lon),
          at.lat, at.lon, _statsNotifier.baroAltitudeM, localeCode: _localeCode,
        );
proof:
  - cmd: "git grep -n --untracked -w computePanorama -- app/lib"
    out: |
      app/lib/routes/navigation_screen.dart:4039:      _peakFinder.computePanorama(
      app/lib/util/navigation/peak_finder_engine.dart:345:  HorizonPanorama computePanorama(
      app/lib/util/navigation/peak_finder_engine.dart:364:  /// Same as [computePanorama], off the UI isolate, on a terrain snapshot.
checked: "Inspected _openPeakFinderSheet and OfflinePeakFinder.computePanorama / computePanoramaInBackground."
cost: "When cached DEM tiles already exist, opening PeakFinderSheet executes 720 horizon azimuth marches up to 35 km plus line-of-sight peak visibility checks synchronously on the UI isolate before showing the sheet, stalling UI responsiveness even though computePanoramaInBackground is already wired on line 4055."
fix: "Initialize the panorama ValueNotifier with a lightweight empty/placeholder HorizonPanorama (or compute via computePanoramaInBackground immediately before/as the sheet opens) instead of blocking the UI thread with synchronous computePanorama."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-08
lens: L2
title: "SmartOutdoorPrefsStore concurrent un-reloaded saves and missing smartOutdoorPrefsProvider invalidation in _toggleVoiceCoach"
where:
  - "app/lib/routes/navigation_screen.dart:987-988"
  - "app/lib/routes/navigation_screen.dart:1385-1397"
  - "app/lib/routes/navigation_screen.dart:5513-5534"
quote: |
  // app/lib/routes/navigation_screen.dart:987-988
      _initSmartOutdoorFeatures();
      unawaited(_loadOutdoorPrefs());
  // app/lib/routes/navigation_screen.dart:1385-1391
    Future<void> _toggleVoiceCoach() async {
      final nextEnabled = !_outdoorPrefs.voiceCoachEnabled;
      final next = _outdoorPrefs.copyWith(voiceCoachEnabled: nextEnabled);
      _outdoorPrefs = next;
      _voiceCoachEnabledNotifier.value = nextEnabled;
      unawaited(_outdoorPrefsStore.save(next));
  // app/lib/routes/navigation_screen.dart:5523-5531
        final nextPrefs = _outdoorPrefs.copyWith(screenTimeoutMode: nextMode);
        _outdoorPrefs = nextPrefs;
        _screenTimeoutModeNotifier.value = nextMode;
        unawaited(_turnWakeController.setMode(nextMode));
        _evaluateTurnWake();
        await _outdoorPrefsStore.save(nextPrefs);
        if (mounted) {
          ref.invalidate(smartOutdoorPrefsProvider);
        }
proof:
  - cmd: "git grep -n --untracked -w smartOutdoorPrefsProvider -- app/lib"
    out: |
      app/lib/components/route_planner/settings_tab.dart:62:final smartOutdoorPrefsProvider =
      app/lib/components/route_planner/settings_tab.dart:68:/// [smartOutdoorPrefsProvider].
      app/lib/components/route_planner/settings_tab.dart:72:      ref.watch(smartOutdoorPrefsProvider.select((p) => p.fitnessPaceLevel));
      app/lib/components/route_planner/settings_tab.dart:75:      ref.read(smartOutdoorPrefsProvider.notifier).setFitnessPaceLevel(level);
      app/lib/components/route_planner/settings_tab.dart:84:  (ref) => ref.watch(smartOutdoorPrefsProvider.select((p) => p.maxSacGrade)),
      app/lib/components/route_planner/settings_tab.dart:89:      ref.watch(smartOutdoorPrefsProvider.select((p) => p.avoidSteepHills)),
      app/lib/components/route_planner/settings_tab.dart:158:      ref.read(smartOutdoorPrefsProvider.notifier).setMaxSacGrade(nextGrade);
      app/lib/components/route_planner/settings_tab.dart:174:      ref.read(smartOutdoorPrefsProvider.notifier).setAvoidSteepHills(nextAvoid);
      app/lib/routes/navigation_screen.dart:41:    show smartOutdoorPrefsProvider;
      app/lib/routes/navigation_screen.dart:5479:    final initialPrefs = ref.read(smartOutdoorPrefsProvider);
      app/lib/routes/navigation_screen.dart:5508:      smartOutdoorPrefsProvider,
      app/lib/routes/navigation_screen.dart:5530:        ref.invalidate(smartOutdoorPrefsProvider);
      app/lib/routes/settings_notifications_screen.dart:14:    show smartOutdoorPrefsProvider;
      app/lib/routes/settings_notifications_screen.dart:75:          ref.invalidate(smartOutdoorPrefsProvider);
checked: "Compared all write sites of SmartOutdoorPrefsStore (navigation_screen.dart, settings_tab.dart, settings_notifications_screen.dart)."
cost: "Toggling voice coach in NavigationScreen leaves smartOutdoorPrefsProvider out of sync until restart because ref.invalidate(smartOutdoorPrefsProvider) is omitted. In addition, both _toggleVoiceCoach and _toggleScreenTimeoutMode save _outdoorPrefs directly without reloading latest prefs from disk (unlike SettingsTab._persistUpdate and SettingsNotificationsScreen._updateOutdoorPrefs), so toggling voice and screen timeout—or changing climber/units elsewhere—overwrites concurrent fields, while initState loads the store twice."
fix: "Route both NavigationScreen preference updates through a serialized read-modify-write helper that loads latest prefs from _outdoorPrefsStore before applying the toggle, awaits save(), invalidates smartOutdoorPrefsProvider, and relies on smartOutdoorPrefsProvider hydration instead of duplicate _loadOutdoorPrefs()."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-09
lens: L5
title: "NavigationScreen.build schedules addPostFrameCallback(host.renameSession) on every widget rebuild"
where:
  - "app/lib/routes/navigation_screen.dart:4788-4795"
quote: |
  // app/lib/routes/navigation_screen.dart:4788-4795
      final trailAsync = ref.watch(trailProvider(_activeTrailId));
      final loadedTrailName = trailAsync.value?.name;
      if (loadedTrailName != null && loadedTrailName.isNotEmpty) {
        final host = _hostController;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          host?.renameSession(loadedTrailName);
        });
      }
proof:
  - cmd: "git grep -n --untracked -w renameSession -- app/lib"
    out: |
      app/lib/routes/navigation_screen.dart:4793:        host?.renameSession(loadedTrailName);
      app/lib/services/navigation/active_navigation_host.dart:140:  void renameSession(String trailName) {
checked: "Read navigation_screen.dart:4788-4795 and ActiveNavigationHostController.renameSession."
cost: "Every NavigationScreen rebuild (orientation, sheet height update via _statusStripHeight, follow toggle, maneuver index change, connectivity change) schedules a new post-frame callback invoking host.renameSession(loadedTrailName)."
fix: "Use ref.listen(trailProvider(_activeTrailId), ...) or compare against a cached _lastRenamedTrailTitle so renameSession is scheduled only when loadedTrailName actually changes."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-10
lens: L5
title: "_spawnWorker completion never triggers a pending off-trail reroute if off-trail started during isolate startup"
where:
  - "app/lib/services/navigation/nav_track_progress_controller.dart:611-616"
  - "app/lib/services/navigation/nav_track_progress_controller.dart:1632"
  - "app/lib/services/navigation/nav_track_progress_controller.dart:1685-1697"
quote: |
  // app/lib/services/navigation/nav_track_progress_controller.dart:611-616
          _terrainWorker = worker;
          _terrainWorkerFailedAt = null;
          await worker.prefetchCorridor(corridorGeos);
          if (_isActive()) {
            updateSolarForecast();
          }
  // app/lib/services/navigation/nav_track_progress_controller.dart:1685-1697
      if (_terrainWorkerRequested) {
        final failedAt = _terrainWorkerFailedAt;
        if (failedAt != null &&
            _clock().difference(failedAt) >= _kWorkerRetryInterval) {
          _terrainWorkerFailedAt = null;
          _retryTerrainWorkerSpawn?.call();
        }
        _publishOffTrailOptions();
        if (_latestBacktrack != null) _syncChosenVisualsAndEta();
        return;
      }
proof:
  - cmd: "git grep -n --untracked -w _terrainWorkerRequested -- app/lib"
    out: |
      app/lib/services/navigation/nav_track_progress_controller.dart:297:  bool _terrainWorkerRequested = false;
      app/lib/services/navigation/nav_track_progress_controller.dart:573:    _terrainWorkerRequested = true;
      app/lib/services/navigation/nav_track_progress_controller.dart:1685:    if (_terrainWorkerRequested) {
checked: "Traced _spawnWorker and recomputeOffTrailReroute in NavTrackProgressController."
cost: "If recomputeOffTrailReroute fires while NavTerrainWorkerIsolate is still spawning, line 1632 records _rerouteGate and line 1696 returns without setting _offTrailNotifier (because worker is null and A* is disallowed on UI isolate). When _spawnWorker finishes at line 611, it only runs prefetchCorridor and updateSolarForecast(); the hiker receives no off-trail A*/Valhalla route until the next fix passes the 20 m / 10 s gate."
fix: "Record a pending `(userPos, alongTrackM)` (or only record _rerouteGate once a worker/sync compute actually starts) and invoke `recomputeOffTrailReroute` immediately after `_terrainWorker = worker` when `_lastCrossTrackM != null` and `_offTrailAlertGate.isAlerting` (or `_offTrailNotifier.value == null` with off-trail active)."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-11
lens: L4
title: "CooperativeGpsFusion peer freshness window drifted 2.5x between Dart (30s) and TypeScript (12s) while GroupConsensusGuard exists only in Dart"
where:
  - "app/lib/util/navigation/cooperative_gps_fusion.dart:282-286"
  - "web/src/lib/navigation/cooperative_gps_fusion.ts:10-12"
quote: |
  // app/lib/util/navigation/cooperative_gps_fusion.dart:282-286
    static const int maxOwnFixAgeMs = 6000;
    static const int maxPeerAgeMs = 30000;
    static const double minProximityGateMeters = 35.0;
    static const double maxPeerAccuracyMeters = 60.0;
    static const double tetherLastKnownMaxDistM = 45.0;
  // web/src/lib/navigation/cooperative_gps_fusion.ts:10-12
  const MAX_PEER_AGE_MS = 12_000;
  const MAX_PEER_ACCURACY_M = 60;
  const GROUP_FORMATION_VARIANCE_M2 = 64; // 8m natural trail spacing variance
proof:
  - cmd: "git grep -n --untracked 'MAX_PEER_AGE_MS\\|maxPeerAgeMs' -- app/lib/util/navigation web/src/lib/navigation"
    out: |
      app/lib/util/navigation/cooperative_gps_fusion.dart:283:  static const int maxPeerAgeMs = 30000;
      app/lib/util/navigation/cooperative_gps_fusion.dart:290:  /// [maxPeerAgeMs] and at most 5 s in the future (clock skew).
      app/lib/util/navigation/cooperative_gps_fusion.dart:300:    return ageMs <= maxPeerAgeMs && ageMs >= -5000;
      web/src/lib/navigation/cooperative_gps_fusion.ts:10:const MAX_PEER_AGE_MS = 12_000;
      web/src/lib/navigation/cooperative_gps_fusion.ts:46:		if (nowMs - peer.updatedAtMs > MAX_PEER_AGE_MS) continue;
      web/src/lib/navigation/cooperative_gps_fusion.ts:80:			if (nowMs - peer.updatedAtMs > MAX_PEER_AGE_MS) continue;
      web/src/lib/navigation/cooperative_gps_fusion.ts:114:		if (nowMs - peer.updatedAtMs > MAX_PEER_AGE_MS) continue;
checked: "Compared Dart CooperativeGpsFusion and TS cooperative_gps_fusion.ts constants and functions."
cost: "A peer fix between 12 s and 30 s old is fused on mobile (Dart) yet rejected as stale on Web (TS), and mobile adds GroupConsensusGuard hold suppression absent on Web, producing divergent group-fused tracks and tether drops."
fix: "Align MAX_PEER_AGE_MS / maxPeerAgeMs (e.g. both 30_000 ms for BLE/radio intervals or both 12_000 ms if intentional) and document any deliberate mobile/web difference alongside the constant."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-12
lens: L4
title: "OffTrailRouter.compute and computeDirectRescueRoute duplicate ~220 lines of IDW fallback, A* grid search, edgeCost, and metrics"
where:
  - "app/lib/util/navigation/off_trail_router.dart:285-830"
  - "app/lib/util/navigation/off_trail_router.dart:1940-2290"
quote: |
  // app/lib/util/navigation/off_trail_router.dart:595-625
      final maxOffTrailSpeedMs =
          0.6 * (isCycling ? 32.0 : 7.5) / 3.6; // fastest possible Tobler off-trail
      final minCostPerMeter =
          (mode == OffTrailMode.minClimb ? (1.0 / maxOffTrailSpeedMs) : 1.0) *
          (pathMask != null ? pathCostFactor : 1.0);
      double edgeCost(int c0, int r0, int c1, int r1, double distM) {
        final e0 = cellEle(c0, r0);
        final e1 = cellEle(c1, r1);
        final dEle = e1 - e0;
        final s = distM > 0.0 ? dEle / distM : 0.0;
        var hazardMult = s.abs() > cliffSlopeRatioThreshold
  // app/lib/util/navigation/off_trail_router.dart:2179-2215
      final eles = <double>[
        for (var i = 0; i < smoothedCoords.length; i++)
          if (i == 0 && userEleM != null && userEleM.isFinite && sampler(userPos.lat, userPos.lon) == null)
            userEleM
          else if (i == smoothedCoords.length - 1 && targetEleM != null && targetEleM.isFinite && sampler(targetPos.lat, targetPos.lon) == null)
            targetEleM
          else
            sampleWithFallback(toLat(smoothedCoords[i].y), toLon(smoothedCoords[i].x)),
      ];
      for (var i = 0; i < smoothedCoords.length; i++) {
        if (i > 0) {
          final prev = outPoints[i - 1];
proof:
  - cmd: "git grep -n --untracked -w _IntMinHeap -- app/lib/util/navigation/off_trail_router.dart"
    out: |
      app/lib/util/navigation/off_trail_router.dart:122:class _IntMinHeap {
      app/lib/util/navigation/off_trail_router.dart:126:  _IntMinHeap(this._priority);
      app/lib/util/navigation/off_trail_router.dart:688:    final openHeap = _IntMinHeap(fScore)..push(startIdx);
      app/lib/util/navigation/off_trail_router.dart:2091:      final openHeap = _IntMinHeap(fScore)..push(startIdx);
checked: "Read both OffTrailRouter.compute and OffTrailRouter.computeDirectRescueRoute end-to-end in off_trail_router.dart."
cost: "Every cost-model tuning change (Tobler speed, cliff multiplier, knight-move cliff guard, IDW fallback, cell capping at 180x180, slopeAdvice generation) has to be patched in two ~400-line methods, risking silent divergence between trail-rejoin routing and SOS rescue routing."
fix: "Extract a shared private `_runAStarGrid(...)` helper taking the local-tangent frame, DEM sampler + IDW references, optional obstacle/path masks, and goal cells (`List<_GoalCell>`), shared by both `compute` and `computeDirectRescueRoute`."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-13
lens: L4
title: "Binary-search and linear interpolation over List<NavTrackPoint> duplicated in four navigation utilities"
where:
  - "app/lib/util/navigation/off_trail_router.dart:1338-1371"
  - "app/lib/util/navigation/gps_pace_coaster.dart:251-290"
  - "app/lib/util/navigation/eta_calculator.dart:391-430"
  - "app/lib/util/navigation/ridge_sunset_calculator.dart:224-248"
quote: |
  // app/lib/util/navigation/off_trail_router.dart:1350-1365
      var lo = 0;
      var hi = trailPoints.length - 1;
      while (hi - lo > 1) {
        final mid = (lo + hi) >> 1;
        if (trailPoints[mid].distanceM <= alongM) { lo = mid; } else { hi = mid; }
      }
      final a = trailPoints[lo]; final b = trailPoints[hi];
      final span = b.distanceM - a.distanceM;
      final t = span > 0.0 ? ((alongM - a.distanceM) / span).clamp(0.0, 1.0) : 0.0;
  // app/lib/util/navigation/ridge_sunset_calculator.dart:227-240
    var lo = 0;
    var hi = pts.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (pts[mid].distanceM <= distM) { lo = mid; } else { hi = mid; }
    }
    final a = pts[lo]; final b = pts[hi];
    final span = b.distanceM - a.distanceM;
    final t = span > 1e-6 ? ((distM - a.distanceM) / span).clamp(0.0, 1.0) : 0.0;
proof:
  - cmd: "git grep -n --untracked 'while (hi - lo > 1)' -- app/lib/util/navigation"
    out: |
      app/lib/util/navigation/eta_calculator.dart:394:    while (hi - lo > 1) {
      app/lib/util/navigation/gps_pace_coaster.dart:280:    while (hi - lo > 1) {
      app/lib/util/navigation/off_trail_router.dart:1352:    while (hi - lo > 1) {
      app/lib/util/navigation/ridge_sunset_calculator.dart:229:  while (hi - lo > 1) {
checked: "Inspected all 4 implementations (off_trail_router, gps_pace_coaster, eta_calculator, ridge_sunset_calculator)."
cost: "Four copies of binary-search + linear interpolation over `NavTrackPoint.distanceM`, each with slightly different edge tolerances (`span > 0` vs `span > 1e-6`, NaN guards vs none) and separate point output shapes."
fix: "Extract a single shared `interpolateNavTrackPoint(List<NavTrackPoint> pts, double alongM)` helper in `eta_calculator.dart` (already imported by all three other files) and delegate all four call sites to it."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-14
lens: L4
title: "Maneuver cumulative start-distance builder duplicated between NavigationScreen and VoiceCuePlanner"
where:
  - "app/lib/routes/navigation_screen.dart:2029-2060"
  - "app/lib/util/navigation/voice_cue_planner.dart:382-425"
quote: |
  // app/lib/routes/navigation_screen.dart:2032-2049
      if (response.shape.length >= 2) {
        final cumM = List<double>.filled(response.shape.length, 0.0);
        for (var i = 1; i < response.shape.length; i++) {
          final prev = response.shape[i - 1];
          final cur = response.shape[i];
          if (prev.length >= 2 && cur.length >= 2) {
            final d = ml.SphericalGreatCircle(
              ml.Geographic(lat: prev[0], lon: prev[1]),
            ).distanceTo(ml.Geographic(lat: cur[0], lon: cur[1]));
            cumM[i] = cumM[i - 1] + (d.isFinite ? d : 0.0);
          } else { cumM[i] = cumM[i - 1]; }
        }
  // app/lib/util/navigation/voice_cue_planner.dart:391-409
      if (response.shape.length >= 2) {
        final cumM = List<double>.filled(response.shape.length, 0.0);
        for (var i = 1; i < response.shape.length; i++) {
          final prev = response.shape[i - 1];
          final cur = response.shape[i];
          if (prev.length >= 2 && cur.length >= 2) {
            final d = SphericalGreatCircle(
              Geographic(lat: prev[0], lon: prev[1]),
            ).distanceTo(Geographic(lat: cur[0], lon: cur[1]));
            cumM[i] = cumM[i - 1] + (d.isFinite ? d : 0.0);
          } else { cumM[i] = cumM[i - 1]; }
        }
proof:
  - cmd: "git grep -n --untracked 'cumM\\[' -- app/lib/routes/navigation_screen.dart app/lib/util/navigation/voice_cue_planner.dart"
    out: "app/lib/routes/navigation_screen.dart:2041:          cumM[i] = cumM[i - 1] + (d.isFinite ? d : 0.0);\napp/lib/routes/navigation_screen.dart:2043:          cumM[i] = cumM[i - 1];\napp/lib/routes/navigation_screen.dart:2048:          cumM[m.beginShapeIndex.clamp(0, response.shape.length - 1).toInt()],\napp/lib/util/navigation/voice_cue_planner.dart:400:          cumM[i] = cumM[i - 1] + (d.isFinite ? d : 0.0);\napp/lib/util/navigation/voice_cue_planner.dart:402:          cumM[i] = cumM[i - 1];\napp/lib/util/navigation/voice_cue_planner.dart:409:        starts[i] = cumM[idx];"
checked: "Verified both NavigationScreen._maneuverStartMetersForResponse and VoiceCuePlanner._resolveManeuverStartMeters."
cost: "Both NavigationScreen (for TurnScreenWakeController) and VoiceCuePlanner independently compute the exact same cumulative shape distances for `widget.response` on startup/first voice cue, duplicating 35 lines of shape accumulation and fallback logic."
fix: "Reuse `computeManeuverStartMeters(NavigateResponse response)` from `voice_cue_planner.dart` inside `NavigationScreen` and pass `_baseManeuverStarts` into `_voicePlanner.plan(maneuverStartMeters: ...)`."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-15
lens: L1
title: "Write-only callback onSelectOffTrailMode wired through NavigationScreen -> NavStatsSheet -> NavStatusStrip and never read"
where:
  - "app/lib/routes/navigation_screen.dart:5251"
  - "app/lib/components/navigation/nav_stats_sheet.dart:128,187,276"
  - "app/lib/components/navigation/nav_status_strip.dart:36,58"
quote: |
  // app/lib/routes/navigation_screen.dart:5251
                          onSelectOffTrailMode: _trackProgress.selectOffTrailMode,
  // app/lib/components/navigation/nav_stats_sheet.dart:187, 276
    final ValueChanged<OffTrailMode>? onSelectOffTrailMode;
  ...
                        onSelectOffTrailMode: onSelectOffTrailMode,
  // app/lib/components/navigation/nav_status_strip.dart:36, 58
      this.onSelectOffTrailMode,
  ...
    final ValueChanged<OffTrailMode>? onSelectOffTrailMode;
proof:
  - cmd: "git grep -n --untracked -w onSelectOffTrailMode -- app"
    out: "app/lib/components/navigation/nav_stats_sheet.dart:128:    this.onSelectOffTrailMode,\napp/lib/components/navigation/nav_stats_sheet.dart:187:  final ValueChanged<OffTrailMode>? onSelectOffTrailMode;\napp/lib/components/navigation/nav_stats_sheet.dart:276:                      onSelectOffTrailMode: onSelectOffTrailMode,\napp/lib/components/navigation/nav_status_strip.dart:36:    this.onSelectOffTrailMode,\napp/lib/components/navigation/nav_status_strip.dart:58:  final ValueChanged<OffTrailMode>? onSelectOffTrailMode;\napp/lib/routes/navigation_screen.dart:5251:                        onSelectOffTrailMode: _trackProgress.selectOffTrailMode,\napp/test/components/navigation/nav_controls_layout_test.dart:212:                onSelectOffTrailMode: (_) {},\napp/test/components/navigation/nav_sheet_layout_and_sunset_test.dart:125:                onSelectOffTrailMode: (_) {},\napp/test/components/navigation/nav_sheet_no_overlap_test.dart:123:              onSelectOffTrailMode: (_) {},"
checked: "Searched the entire repo with git grep -n --untracked -w onSelectOffTrailMode."
cost: "Write-only prop: `onSelectOffTrailMode` is stored on `NavStatsSheet` and forwarded into `NavStatusStrip`, where it is never referenced inside `build()`, keeping dead constructor parameters across two widgets and three widget tests (mode selection moved to `OffTrailSheet`)."
fix: "Remove `onSelectOffTrailMode` from `NavStatusStrip`, `NavStatsSheet`, `NavigationScreen`, and the three widget test constructors."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-16
lens: L1
title: "Dead provider gpsHealthListenableProvider defaults to null and has zero override sites"
where:
  - "app/lib/components/navigation/gps_diagnostics_sheet.dart:13-15,162-165"
  - "app/lib/components/navigation/nav_status_strip.dart:97-98"
quote: |
  // app/lib/components/navigation/gps_diagnostics_sheet.dart:13-15
  final gpsHealthListenableProvider = Provider<ValueListenable<GpsHealthSnapshot>?>(
    (ref) => null,
  );
  // app/lib/components/navigation/gps_diagnostics_sheet.dart:162-165
      final listenable =
          widget.snapshotListenable ??
          ref.watch(gpsHealthListenableProvider) ??
          _defaultSnapshot;
  // app/lib/components/navigation/nav_status_strip.dart:97-98
      final effectiveHealthListenable =
          gpsHealthListenable ?? ref.watch(gpsHealthListenableProvider);
proof:
  - cmd: "git grep -n --untracked -w gpsHealthListenableProvider -- app"
    out: |
      app/lib/components/navigation/gps_diagnostics_sheet.dart:13:final gpsHealthListenableProvider = Provider<ValueListenable<GpsHealthSnapshot>?>(
      app/lib/components/navigation/gps_diagnostics_sheet.dart:164:        ref.watch(gpsHealthListenableProvider) ??
      app/lib/components/navigation/nav_status_strip.dart:98:        gpsHealthListenable ?? ref.watch(gpsHealthListenableProvider);
checked: "Searched entire app/ including tests for gpsHealthListenableProvider."
cost: "Dead provider: `gpsHealthListenableProvider` is watched in both `GpsDiagnosticsSheet` and `NavStatusStrip` yet never overridden anywhere (`NavigationScreen` passes `gpsHealthNotifier` via constructor params), adding unnecessary provider subscriptions in two widgets."
fix: "Remove `gpsHealthListenableProvider` and read `widget.snapshotListenable` / `gpsHealthListenable` directly."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-17
lens: L1
title: "Dead constructor parameters on NavButtonRow (showingElevation, statsProviderInstance, onTogglePause, onToggleElevation) are never read in build"
where:
  - "app/lib/components/navigation/nav_button_row.dart:102-125"
  - "app/lib/routes/navigation_screen.dart:5292-5303"
quote: |
  // app/lib/components/navigation/nav_button_row.dart:102-122
      this.showingElevation = false,
      this.statsProviderInstance,
      this.groupSessionListenable,
      this.onTogglePause,
      required this.onConfirmExit,
      this.onToggleElevation,
    final bool showingElevation;
    final NavigationStatsNotifierProvider? statsProviderInstance;
    final ValueListenable<GroupSessionModel?>? groupSessionListenable;
    final VoidCallback? onTogglePause;
    final VoidCallback? onToggleElevation;
  // app/lib/routes/navigation_screen.dart:5292-5298
                          return NavButtonRow(
                            isRecording: widget.isRecording,
                            savingTrack: _savingTrack,
                            showingElevation:
                                _sheetElevationToggle.showingElevation,
                            statsProviderInstance: _statsProviderInstance,
proof:
  - cmd: "git grep -n --untracked 'showingElevation\\|statsProviderInstance\\|onTogglePause\\|onToggleElevation' -- app/lib/components/navigation/nav_button_row.dart"
    out: |
      app/lib/components/navigation/nav_button_row.dart:19:    : _showingElevation = initialShowingElevation,
      app/lib/components/navigation/nav_button_row.dart:22:  bool _showingElevation;
      app/lib/components/navigation/nav_button_row.dart:27:  bool get showingElevation => _showingElevation;
      app/lib/components/navigation/nav_button_row.dart:36:    if (!_showingElevation) {
      app/lib/components/navigation/nav_button_row.dart:39:      _showingElevation = true;
      app/lib/components/navigation/nav_button_row.dart:44:            _showingElevation &&
      app/lib/components/navigation/nav_button_row.dart:59:      _showingElevation = false;
      app/lib/components/navigation/nav_button_row.dart:72:                    !_showingElevation) {
      app/lib/components/navigation/nav_button_row.dart:102:    this.showingElevation = false,
      app/lib/components/navigation/nav_button_row.dart:103:    this.statsProviderInstance,
      app/lib/components/navigation/nav_button_row.dart:105:    this.onTogglePause,
      app/lib/components/navigation/nav_button_row.dart:107:    this.onToggleElevation,
      app/lib/components/navigation/nav_button_row.dart:117:  final bool showingElevation;
      app/lib/components/navigation/nav_button_row.dart:118:  final NavigationStatsNotifierProvider? statsProviderInstance;
      app/lib/components/navigation/nav_button_row.dart:120:  final VoidCallback? onTogglePause;
      app/lib/components/navigation/nav_button_row.dart:122:  final VoidCallback? onToggleElevation;
checked: "Checked every occurrence inside nav_button_row.dart and NavigationScreen."
cost: "Dead fields: `NavigationScreen` wraps `NavButtonRow` in a `ListenableBuilder(listenable: _sheetElevationToggle)` at line 5289 solely to pass `showingElevation`, even though `NavButtonRow.build` ignores `showingElevation`, `statsProviderInstance`, `onTogglePause`, and `onToggleElevation`."
fix: "Remove the 4 unused parameters from `NavButtonRow` and drop the unneeded `ListenableBuilder(listenable: _sheetElevationToggle)` around `NavButtonRow` in `navigation_screen.dart:5289-5305`."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-18
lens: L1
title: "Dead TraceletPositionSource.isMovingStream keeps a broadcast StreamController and speedMotion subscription active with zero listeners"
where:
  - "app/lib/services/tracelet_position_source.dart:63,88-90,483-499"
quote: |
  // app/lib/services/tracelet_position_source.dart:63, 88-90
    final _movingController = StreamController<bool>.broadcast();
  ...
    /// Still exposed for compatibility; nothing in the app listens to it.
    /// The power engine (`MountainPowerEngine`) is the only motion authority.
    Stream<bool> get isMovingStream => _movingController.stream;
  // app/lib/services/tracelet_position_source.dart:483-486
    void _onSpeedMotionChange(tl.SpeedMotionEvent event) {
      if (_movingController.isClosed) return;
      _movingController.add(event.state != tl.SpeedMotionState.stationary);
    }
proof:
  - cmd: "git grep -n --untracked -w isMovingStream -- app"
    out: "app/lib/services/tracelet_position_source.dart:90:  Stream<bool> get isMovingStream => _movingController.stream;"
checked: "Searched entire app/ including tests for isMovingStream and _movingController."
cost: "Dead stream & native event listener: Tracelet maintains `_motionSub` (`onSpeedMotionChange`) and dispatches events into `_movingController` across every navigation session while zero code anywhere in `app/` listens to `isMovingStream`."
fix: "Delete `isMovingStream`, `_movingController`, `_onSpeedMotionChange`, and the `onSpeedMotionChange` subscription (`_motionSub`) from `TraceletPositionSource`."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-19
lens: L1
title: "Dead empty class NavLockScreenSnapshot left in nav_lock_screen_presenter.dart"
where:
  - "app/lib/services/navigation/nav_lock_screen_presenter.dart:13-15"
quote: |
  // app/lib/services/navigation/nav_lock_screen_presenter.dart:13-15
  class NavLockScreenSnapshot {
    const NavLockScreenSnapshot._();
  }
proof:
  - cmd: "git grep -n --untracked -w NavLockScreenSnapshot -- app"
    out: "app/lib/services/navigation/nav_lock_screen_presenter.dart:13:class NavLockScreenSnapshot {\napp/lib/services/navigation/nav_lock_screen_presenter.dart:14:  const NavLockScreenSnapshot._();"
checked: "Searched entire app/ including tests for NavLockScreenSnapshot."
cost: "Dead class: empty private-constructor leftover alongside the live `NavLockSnapshot` model."
fix: "Delete `NavLockScreenSnapshot`."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-20
lens: L1
title: "Test-only wrappers ClimbSegmentDetector.detectFromGpx and top-level computeDirectRescueRoute have zero production callers"
where:
  - "app/lib/util/navigation/climb_segment_detector.dart:225-245"
  - "app/lib/util/navigation/off_trail_router.dart:2318-2338"
quote: |
  // app/lib/util/navigation/climb_segment_detector.dart:225-232
    static List<DetectedClimbSegment> detectFromGpx(
      Gpx gpx, {
      double minVerticalM = defaultMinVerticalM,
  ...
  // app/lib/util/navigation/off_trail_router.dart:2318-2329
  OffTrailRerouteResult? computeDirectRescueRoute({
    required Geographic userPos,
    double? userEleM,
    required Geographic targetPos,
    ...
  }) => OffTrailRouter.computeDirectRescueRoute(
proof:
  - cmd: "git grep -n --untracked -w detectFromGpx -- app && git grep -n --untracked 'computeDirectRescueRoute(' -- app/lib"
    out: |
      app/lib/util/navigation/climb_segment_detector.dart:225:  static List<DetectedClimbSegment> detectFromGpx(
      app/test/util/navigation/climb_segment_detector_test.dart:614:  group('ClimbSegmentDetector.detectFromGpx', () {
      app/test/util/navigation/climb_segment_detector_test.dart:633:      final climbs = ClimbSegmentDetector.detectFromGpx(gpx);
      app/lib/routes/navigation_screen.dart:2343:    final res = OffTrailRouter.computeDirectRescueRoute(
      app/lib/routes/navigation_screen.dart:3882:    final route = OffTrailRouter.computeDirectRescueRoute(
      app/lib/routes/navigation_screen.dart:3977:          final refreshed = OffTrailRouter.computeDirectRescueRoute(
      app/lib/routes/navigation_screen.dart:3994:    final route = OffTrailRouter.computeDirectRescueRoute(
      app/lib/util/navigation/off_trail_router.dart:941:        final headConn = computeDirectRescueRoute(
      app/lib/util/navigation/off_trail_router.dart:966:        final tailConn = computeDirectRescueRoute(
      app/lib/util/navigation/off_trail_router.dart:1911:  static OffTrailRerouteResult? computeDirectRescueRoute({
      app/lib/util/navigation/off_trail_router.dart:2318:OffTrailRerouteResult? computeDirectRescueRoute({
      app/lib/util/navigation/off_trail_router.dart:2328:}) => OffTrailRouter.computeDirectRescueRoute(
checked: "Searched app/lib and app/test for detectFromGpx and top-level computeDirectRescueRoute."
cost: "Test-only wrappers: `detectFromGpx` is called only in `climb_segment_detector_test.dart` (production calls `detect` directly); top-level `computeDirectRescueRoute` is called only in `trail_live_models_test.dart` (the test assertions themselves remain valuable if rewritten against the canonical static method / `EtaCalculator.cleanPoints` + `detect`)."
fix: "Update the two unit tests to call `ClimbSegmentDetector.detect` and `OffTrailRouter.computeDirectRescueRoute`, then remove both test-only convenience wrappers."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: NAV-21
lens: L5
title: "LookaheadTrailSmoother.smooth falls back to O(n) full-trail polyline projection per fix whenever activeSegmentHintIndex is null"
where:
  - "app/lib/util/navigation/lookahead_trail_smoother.dart:71-90"
  - "app/lib/routes/navigation_screen.dart:1717-1721"
quote: |
  // app/lib/util/navigation/lookahead_trail_smoother.dart:74-81
      if (activeSegmentHintIndex != null) {
        final hint = activeSegmentHintIndex.clamp(0, maxSeg);
        startSeg = math.max(0, hint - 12);
        endSeg = math.min(maxSeg, hint + 25);
      } else {
        startSeg = 0;
        endSeg = maxSeg;
      }
  // app/lib/routes/navigation_screen.dart:1717-1721
    int? _activeTrailSegmentHint() {
      final alongM = _trackProgress.lastMatchedAlongTrackM;
      final pts = _trackProgress.navTrackPoints;
      if (alongM == null || pts.length < 2) return null;
proof:
  - cmd: "git grep -n --untracked -w _activeTrailSegmentHint -- app/lib"
    out: |
      app/lib/routes/navigation_screen.dart:1101:      activeSegmentHint: _activeTrailSegmentHint,
      app/lib/routes/navigation_screen.dart:1717:  int? _activeTrailSegmentHint() {
checked: "Read LookaheadTrailSmoother.smooth and _activeTrailSegmentHint() in navigation_screen.dart."
cost: "Before the first matched along-track distance arrives (or in resumed states where lastMatchedAlongTrackM is null), every GPS fix on the UI isolate scans all `0 .. trailPolyline.length - 2` segments (`O(n)`) inside `NavFixPipeline.onPosition`."
fix: "Pass a cheap distance/anchor gate into `LookaheadTrailSmoother.smooth` or skip polyline projection when `activeSegmentHintIndex == null` (letting the worker/matcher supply the initial trail segment first)."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```
