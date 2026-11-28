# 07 — Navigation: Alternatives with "+N min" and "Schimbi traseul?" Reroute Confirmation

**Date:** 2026-11-25  
**Task:** R4 — Navigation architecture, UX & offline design for Owner's Goal 2  
**Inputs verified:** Current Flutter app (`app/`), SvelteKit API (`web/`), PocketBase/Go region builder (`db/`), OSM extraction pipeline (`scripts/`), and [`04-mobbin-patterns.md`](file:///Volumes/SSD%20extern/Proiecte/Maps/docs/superpowers/research/2026-11-25-redesign/04-mobbin-patterns.md) (Section 3).

> **Executive Summary:** The codebase already contains an unusually mature navigation stack — HMM map-matching (`RouteMapMatcher`), a dedicated terrain worker isolate (`NavTerrainWorkerIsolate`), offline z12 Terrarium DEM tiles (`DemTileGrid`), an off-trail 16-neighbor A* router (`OffTrailRouter`), a post-hoc `AlternateRouteDetector`, and a manual `planTrailSwitch` flow. However, **Owner's Goal 2** (*proactive `"+N min"` pills on adjacent/alternative paths + calm `"Schimbi traseul?"` confirmation when stepping onto another path*) is **not** satisfied today: `AlternateRouteDetector` fires only **3–4 minutes and 300–750 m after** the hiker has already triggered the red `"Ai ieșit de pe traseu"` alarm, works **online-only** via a single Valhalla call to the final destination, shows **no map pills**, and **drops turn-by-turn guidance and the elevation progress dot** if accepted. This report audits every existing component (`path:line`), benchmarks 9 navigation apps, compares 4 hiking-time formulas quantitatively for the Romanian Carpathians, and specifies an **on-device-first, offline-capable** junction-discovery, time-delta, Liquid Glass pill, and `"Schimbi traseul?"` state-machine design.

---

## 1. Current Codebase Audit

### 1.1 How a Route Is Planned & Represented in Memory and Storage

| Stage | Representation | Storage / Lifecycle | Exact `path:line` |
|---|---|---|---|
| **Route Planner** | `RouteAnchorsState`: ordered `List<RouteAnchor>` + `List<RouteSegment>` (`polyline`, `durationSeconds`, `elevationProfile`, `elevations`, `typedSpans`, `state: routed\|straight\|blocked\|offGrid`) | `@Riverpod(keepAlive: true)` in-memory state (`RouteAnchors`); resolved leg-by-leg via `POST /valhalla/route` (`directions_type: 'none'`), heights via `POST /valhalla/height`, surface/waytype/SAC via `POST /valhalla/trace-attributes` | `app/lib/provider/route_anchor_provider.dart:36-130, 198-336, 408-560` |
| **Saved / Offline Trail** | `TrailEntity` in ObjectBox: raw XML `gpxData`, bounding box (`minLat..maxLon`), `distance`, `elevationGain`, `elevationLoss`, `duration`, `movingDuration`, `navCacheJson` (serialized `NavigateResponse`), `tagsJson` (carries Romanian markings like `Bandă Roșie`) | Persisted in ObjectBox (`TrailDownloadService.downloadTrail` downloads photos + caches `/valhalla/navigate` into `navCacheJson`); `TrailEntity.toModel()` parses GPX via `parseGpxSafely` | `app/lib/entities/trail_entity.dart:19-62, 428-441`; `app/lib/services/trail_download_service.dart:47-190` |
| **Launch Handoff** | `NavigateResponse` (`maneuvers: List<NavigateManeuver>`, `shape: List<List<double>>` `[lat, lon]` ≤ 500 pts) | `launchNavigation()` calls `POST /valhalla/navigate` (`shape`, `costing`). Fallback order on failure/offline: (1) ObjectBox `TrailEntity.navCacheJson` via `readCachedNav`, (2) local `TrailManeuverSynthesizer.fromGpx` | `app/lib/models/navigate_response.dart:9-44`; `app/lib/actions/launch_navigation.dart:41-81, 250-350` |
| **Active Navigation (In-Memory)** | **Dual route representation:** (a) `NavigationState` holds `NavigateResponse` (≤ 500-pt Valhalla/synthesized shape + `currentManeuverIndex` + grow-in-place `breadcrumb`), while (b) `NavTrackProgressController` holds full-resolution `List<NavTrackPoint>` (`lat, lon, ele, distanceM, gradePct`) extracted from the GPX (or replacement route), mirrored into `NavTerrainWorkerIsolate` as a `Float64List` | Hosted outside `GoRouter` in `ActiveNavigationHost` (`NavHostState: none\|visible\|minimised`) so minimising to browse the map keeps tracking alive without destroying state | `app/lib/provider/navigation_provider.dart:11-50, 78-136`; `app/lib/services/navigation/nav_track_progress_controller.dart:289-295, 514-552`; `app/lib/services/navigation/nav_terrain_worker_isolate.dart:66-105`; `app/lib/services/navigation/active_navigation_host.dart:15-177` |
| **Active Session Persistence** | Single ObjectBox row `ActiveNavigationEntity` (`trailId`, `navResponseJson`, `currentManeuverIndex`, stats, fallback `breadcrumbPolyline`) + append-only `BreadcrumbSlabStore` + JSON file `active_route_override.json` (`ActiveRouteOverride`: `reason`, `points`, optional `trailId`/`trailName`, max 20,000 pts) | Periodic dirty-checked write via `NavSessionPersistence.persistNow`; replacement routes (`alternatePath` / `switchTrail`) saved atomically via `ActiveRouteOverrideStore` and restored before spawning the terrain worker | `app/lib/entities/active_navigation_entity.dart:13-77`; `app/lib/services/navigation/nav_session_persistence.dart:397-757`; `app/lib/services/navigation/nav_track_progress_controller.dart:556-581, 717-767` |

### 1.2 Routing Engines Used (Online vs Offline)

1. **Backend Valhalla Proxy (Online Only):** Five SvelteKit endpoints under `web/src/routes/api/v1/valhalla/` proxy to `getValhallaUrl()`:
   - `POST /api/v1/valhalla/route` (`web/src/routes/api/v1/valhalla/route/+server.ts:35-54`): transparent JSON proxy to `${VALHALLA_URL}/route`. **Notice:** it forwards arbitrary request JSON, so it *already* passes Valhalla's `alternates` field if sent, **but no caller in `app/lib/` ever passes `alternates` today**.
   - `POST /api/v1/valhalla/navigate` (`web/src/routes/api/v1/valhalla/navigate/+server.ts:103-183`): calls Valhalla `/trace_route` (`shape_match: "map_snap"`, `directions_type: "instructions"`). If `VALHALLA_URL` is unset or upstream fails, transparently falls back to server-side `synthesizeTrailManeuvers()`.
   - `POST /api/v1/valhalla/height` (`web/src/routes/api/v1/valhalla/height/+server.ts:32-51`): elevation sampling for planned segments.
   - `POST /api/v1/valhalla/trace-attributes` (`web/src/routes/api/v1/valhalla/trace-attributes/+server.ts:71-135`): map-matching for `edge.surface`, `edge.use`, `edge.sac_scale`, `edge.mtb_scale`, `edge.mean_elevation`.
   - `POST /api/v1/valhalla/trace-route` (`web/src/routes/api/v1/valhalla/trace-route/+server.ts:72-124`): post-capture breadcrumb road snapping.
2. **On-Device Synthesized Guidance (`TrailManeuverSynthesizer`):** Pure-Dart turn-by-turn generator (`app/lib/util/navigation/trail_maneuver_synthesizer.dart:33-623`) detecting turns (`>= 32°` over 25 m chords, `>= 60°` right/left, `>= 105°` sharp), steep grades (`>= ±14%` over `>= 150 m`), summits (`>= 30 m` relief), and waypoints within 40 m. Works 100% offline.
3. **On-Device Terrain A* (`OffTrailRouter`):** Pure-Dart 16-neighbor Multi-Target A* over an adaptive grid (`cellSize` 15–35 m, max `180×180`, `app/lib/util/navigation/off_trail_router.dart:184-856`), sampling local z12 Terrarium `.pmtiles` / `.dem16` slabs via `DemTileGrid` (`app/lib/util/navigation/dem_tile_grid.dart:155-241`), avoiding cliffs (`slope > 0.75` ≈ 36.87° ×40 penalty, `off_trail_router.dart:192, 625-629`) and optionally preferring mapped paths extracted from rendered MapLibre vector tiles (`preferredPaths`, `pathCostFactor = 0.35`, `off_trail_router.dart:197, 512-556`). Runs off the UI thread in `NavTerrainWorkerIsolate` (`app/lib/services/navigation/nav_terrain_worker_isolate.dart:42-800`).
4. **On-Device Backtrack (`computeBacktrackRoute`):** Reverses the user's own recorded breadcrumb up to `maxBackM = 1000 m` until cross-track `<= 25 m` (`app/lib/util/navigation/backtrack_route.dart:61-195`).
5. **What Happens Offline Today:**
   - **Route planner (`RouteAnchors`):** Segments stay `SegmentState.blocked` unless auto-routing is turned off (`SegmentState.straight`) or accepted as `SegmentState.offGrid` (`route_anchor_provider.dart:263-347, 745-789`).
   - **Launching navigation:** Works offline via ObjectBox `navCacheJson` or `TrailManeuverSynthesizer.fromGpx` (`launch_navigation.dart:258-279`).
   - **Off-trail recovery:** Works offline using `BacktrackRoute` + `OffTrailRouter.compute` with DEM + rendered-tile `preferredPaths` (`nav_track_progress_controller.dart:1671-1759`; `nav_map_sources_controller.dart:681-726`).
   - **Alternate route switching (`AlternateRouteDetector`):** **Fails offline.** When `!_isOnline() || !_isLiveConfigured()`, `_fetchAlternate` returns `ValhallaRouteStatus.offline` (`nav_track_progress_controller.dart:1374-1418`), which only shows `RouteSwitchOfflineBanner` (*"Pari pe altă potecă spre {destination}. Oprim alertele?"* → mute 30 min) — it cannot compute an alternative route or `"+N min"` delta.
   - **Manual trail switch (`planTrailSwitch`):** Works offline using direct join (`<= 50 m`), DEM terrain A* (`_terrainSwitchApproach`), or straight-line fallback (`trail_switch_route.dart:269-339`; `navigation_screen.dart:2240-2320`).
   - **Offline region/massif packs (`MassifOfflinePackService` & `TileRepositoryManager`):** Downloads Protomaps vector `.pmtiles` up to z14 (`db/services/regions/builder.go:23`, `proxy_style_rewriter.dart:15`), Mapterhorn Terrarium DEM `.pmtiles` up to z12 (`builder.go:28`, `proxy_style_rewriter.dart:21`), and ObjectBox `TrailEntity` GPX tracks per massif (`massif_offline_pack_service.dart:39-129, 241-265`). **There is currently no offline routing graph in massif packs.**

### 1.3 What Already Exists for Alternatives & Trail Switching vs. What Is Missing

The repo already contains **four** partial building blocks related to Goal 2:

| Existing Mechanism | File & Lines | Exact Current Behavior | Gap vs. Owner's Goal 2 |
|---|---|---|---|
| **1. Post-hoc `AlternateRouteDetector` + `RouteSwitchBanner`** | `app/lib/util/navigation/alternate_route_detector.dart:9-252`; `app/lib/components/navigation/route_switch_banner.dart:10-187`; `app/lib/services/navigation/nav_track_progress_controller.dart:379-397, 1332-1480`; `app/lib/routes/navigation_screen.dart:5012-5038` | Fires **only after** `offTrailConfirmed` (3 off-trail fixes + 30 s alert dwell) **and** `crossTrackM >= 120 m` **and** 3 steady-approach samples spaced `250 m` or `60 s` apart (`minShrinkPerCheckM = 20 m`, `maxCourseChangeDeg = 35°`). Then calls Valhalla `/valhalla/route` to `trailPoints.last` (destination), checks DF-3 (`candidate <= remaining + max(25%, 1000 m)`), computes `extraMin` with Tobler `EtaCalculator`, and renders solid-blue `RouteSwitchBanner` (*"Altă potecă spre {destination}"* / *"Cu X km și Y min mai mult"* / `"Schimbă ruta"` / `"Rămân pe traseu"`). | **Too late & reactive:** fires 300–750 m / 3–4 min *after* the red `"Ai ieșit de pe traseu"` modal sheet has already interrupted the hiker. **Blind to map topology:** does not know which path the hiker is on, cannot show proactive `"+N min"` pills at upcoming junctions. **Online-only:** degrades offline to *"Oprim alertele?"*. **Breaks guidance on accept:** `effectiveNavManeuvers` hides all turn-by-turn steps (`navigation_screen.dart:211, 5063-5073`) and `_publishAlong` hides the elevation chart marker (`nav_track_progress_controller.dart:1002-1005`). |
| **2. Manual `planTrailSwitch` (`trail_switch_route.dart`)** | `app/lib/util/navigation/trail_switch_route.dart:13-487`; `app/lib/actions/launch_navigation.dart:354-438`; `app/lib/routes/navigation_screen.dart:2240-2311` | User minimises active nav, opens another trail's detail page, taps `"Schimbă pe traseul ăsta"`, confirms modal `AlertDialog` `"Schimbi traseul?"`, and switches active route (max approach `3 km`, direct join `<= 50 m`, synthesizes new maneuvers via `buildSwitchedGuidance`). | Requires manual browsing out of active navigation; uses a blocking `AlertDialog`; does not auto-detect walking onto an adjacent path or show `"+N min"` comparison pills. |
| **3. Rendered-tile path extraction (`collectPathsAround`)** | `app/lib/services/navigation/nav_map_sources_controller.dart:681-815` | Queries MapLibre's currently visible screen (`featuresInRect`) on Protomaps layers `roads_other`, `roads_tunnels_other`, `roads_bridges_other`, `roads_minor`, keeping `kind == 'path'`, `kind == 'other'` (non-pier), and `kind == 'minor_road' && kind_detail == 'track'` into a rolling 3 km cache (`maxPathVertices = 6000`). Fed as `preferredPaths` to offline `OffTrailRouter.compute`. | **Viewport-bound & tag-stripped:** only sees paths currently rendered on screen, loses `route=hiking` markings, `name`, and `sac_scale`, and splits geometries at vector tile borders without a routable topological graph. |
| **4. `WrongDirectionDetector` + `RouteReverseBanner`** | `app/lib/util/navigation/wrong_direction_detector.dart:29-171`; `app/lib/components/navigation/route_reverse_banner.dart:9-124` | Detects `>= 60 m` sustained reverse travel over 4 fixes (with `25 m` hairpin guard and `120 s` cooldown) and offers 1-tap track reversal via non-blocking banner. | Good pattern to keep & coordinate with: must not collide in the banner slot with `"Schimbi traseul?"`. |

### 1.4 How Hiking Time Is Currently Estimated (and an Existing Bug)

Today the codebase uses **three inconsistent time models**:

1. **Route Planner / Static Trail Cards — Unified Naismith/Munter (`app/lib/util/route/valhalla.dart:51-77`):**
   - Pedestrian: `distance / 4.5 km/h + ascent / 600 m/h + descent / 1800 m/h`, scaled by `FitnessPaceLevel.durationMultiplier` (`relaxed 1.28`, `steady 1.11`, `moderate 1.00`, `fast 0.88`, `veryFast 0.78`, defined in `app/lib/util/navigation/smart_outdoor_prefs_store.dart:10-24`).
   - Used as fallback by `RouteIntelligenceAnalyzer.analyzePoints` (`app/lib/util/route/route_intelligence_analyzer.dart:286-293`), whereas Valhalla-routed planner segments prefer Valhalla's own `trip.summary.time` (computed at flat `5.1 km/h`, `valhalla.dart:18`, `route_anchor_provider.dart:317-320`, `route_intelligence_analyzer.dart:67-80, 283-285`) scaled by `paceLevel`.
2. **Active Navigation, Backtrack, Off-Trail A*, and `AlternateRouteDetector` — Raw Tobler (`app/lib/util/navigation/eta_calculator.dart:73-81, 180-285`):**
   - $W(s) = 6.0 \cdot e^{-3.5\,|s + 0.05|}$ km/h, clamped to $[0.7, 7.5]$ km/h (off-trail multiplied by `0.6`, `off_trail_router.dart:672, 1431`).
   - Live EMA adaptation: `EtaCalculator.recordProgress` (`eta_calculator.dart:256-285`) updates `_paceFactor = 0.2 * instantPace + 0.8 * _paceFactor` clamped `[0.55, 1.85]` every `>= 15 m` of forward progress.
3. **Unwired Pace Seed Bug Found in Audit:** `EtaCalculator` explicitly supports `initialPaceFactor` (`eta_calculator.dart:184, 213, 225`) and `SmartOutdoorPrefs` documents `fitnessPaceLevel` as the *"initial EMA prior during live navigation"* (`smart_outdoor_prefs_store.dart:8-9`), **yet neither `NavTrackProgressController.initTrailNavigation` (`nav_track_progress_controller.dart:543`), `_commitRouteGeometry` (`nav_track_progress_controller.dart:688`), nor `_terrainWorkerEntryPoint` (`nav_terrain_worker_isolate.dart:507`) passes `initialPaceFactor`**. Every active hike silently resets to `1.0` regardless of the hiker's configured pace tier.

### 1.5 How Off-Route Detection Works Today

The active navigation fix pipeline flows through six sequential gates:

1. **Fix Ingestion & Plausibility (`NavFixPipeline`, `app/lib/util/navigation/nav_fix_pipeline.dart:199-332`):**
   - `ColdStartWarmupGate` (`nav_fix_pipeline.dart:143, 240-245`) locks warm-up fixes.
   - `FixPlausibilityGate` (`app/lib/util/navigation/fix_plausibility_gate.dart:24-166`): rejects `accuracyM > 50 m` (nav) / `35 m` (rec), `> 15 m` right after GPS tier change, speed `> 3.5 m/s` (hiking) / `15 m/s` (cycling/vehicle), distance exceeding `steps * 0.9 m + 2 * maxAcc`, or micro-jitter below `clamp(0.75 * acc, 3 m, 20 m)`; re-anchors on 3 agreeing rejected fixes + `>= 10` steps (or 5 fixes over 120 s).
   - `StepKalmanFilter` + `LookaheadTrailSmoother` (`nav_fix_pipeline.dart:144-146, 283-326`): produces `FilteredFix` (separate physics `lat/lon` vs visual `displayLat/displayLon`).
   - `CooperativeGpsFusion` (`nav_track_progress_controller.dart:791-828`): optionally fuses co-located group peers.
2. **Track Matching & Cross-Track Hysteresis (`TrackPositionMatcher` + `RouteMapMatcher`):**
   - `RouteMapMatcher` (`app/lib/util/route/map_matcher.dart:62-406`): online Viterbi HMM (`topK = 3`, `accuracyFloor = 8 m`, `transitionSigma = 12 m`, `headingSigma = 35°`, `offRouteCrossTrackThreshold = 40 m + 3 * speed`, 3-fix recovery trigger, 3-fix jump commit confirmation) prevents switchback/out-and-back flips.
   - `TrackPositionMatcher.matchDetailed` (`app/lib/util/route/track_position_matcher.dart:9-18, 50-260`): computes global nearest cross-track via a `200 m` spatial hash grid. Enters `isOffTrail = true` after **`offTrailConfirmFixes = 3` consecutive fixes** beyond `computeOffTrailEntryThreshold(acc)`:
     - `acc <= 25 m` → `max(35.0, 1.5 * acc)` (i.e. **35–37.5 m**).
     - `acc > 25 m` (forest canopy / gorge) → `max(35.0, min(140.0, 2.2 * acc))`.
   - Exits off-trail once `crossTrackMeters <= 22.0 m` (`offTrailRejoinMeters = 22.0`, `track_position_matcher.dart:56, 227`).
3. **Canopy Suppression & Coasting (`GpsPaceCoaster`, `app/lib/util/navigation/gps_pace_coaster.dart:50-227`):**
   - When `accuracy > 25 m` and `crossTrackM <= offTrailThreshold`, sets `suppressOffTrail = true` (`gps_pace_coaster.dart:113-117`) so canyon/canopy scatter never triggers false off-trail alerts.
   - During GNSS blackout (`> 6 s`, up to `180 s`), coasts along the trail at 1 Hz using Tobler pace capped by pedometer steps (`nav_track_progress_controller.dart:905-934, 979-988`).
4. **Dwell & Escalation Gate (`OffTrailAlertGate`, `app/lib/util/navigation/off_trail_alert_gate.dart:10-106`):**
   - Requires `30 s` continuous `effectiveOffTrail` (`15 s` urgent after ridge sunset or battery `< 20%`, `nav_track_progress_controller.dart:1245-1254`) before emitting `OffTrailAlert.leftTrail`.
   - Escalates to `OffTrailAlert.checkIn` (*"E totul bine?"*) after `10 min` or `500 m` cross-track (`5 min` / `250 m` urgent).
   - Snooze mutes alerts for `15 min`. Beyond `3000 m`, enters Calm Preview Mode (`farPreviewThresholdMeters`, `off_trail_router.dart:189`).
5. **UI Trigger Today:** `OffTrailAlert.leftTrail` opens the modal bottom sheet `OffTrailSheet` (`app/lib/components/navigation/off_trail_sheet.dart:51-393`; `navigation_screen.dart:1778-1807`) with a red banner (*"Ai ieșit de pe traseu"*) and 3 return choices (`Pe unde ai venit`, `Cel mai scurt`, `Fără urcare`), plus replaces `NavBanner` with `_OffTrailBannerContent` (`nav_banner.dart:101-108`) and speaks a Priority-3 voice cue (`voice_cue_planner.dart:122-138`).

---

## 2. Competitive & UX Research

### 2.1 Comparison Matrix (9 Leading Navigation & Outdoor Apps)

| App | When Alternatives Appear | Time Delta Labeling | Switch / Reroute Behavior | Offline Routing / Alternatives | Alert-Fatigue Prevention | Verified Source |
|---|---|---|---|---|---|---|
| **Apple Maps** | Route preview + mid-route when traffic/incidents create a distinct branch (and via route overview) | Floating pills anchored directly on each route line: selected route solid pill (`"19 min Fastest"`), alternates white/glass pills showing `"X min slower"`, `"X min faster"`, or `"Similar ETA"` | Auto-switches only if a significantly faster route saves ~3+ min and user doesn't dismiss; slower/similar options require explicit tap on the map bubble or **Go** | Offline downloaded areas support turn-by-turn & local recalculation, but no live traffic alternatives | Only surfaces high-value time deltas; Liquid Glass floats above map canvas without obstructing the trail/road | [Apple Maps Guide](https://support.apple.com/guide/ipod-touch/select-other-route-options-iph0c6c0bad8/ios), [Apple HIG Materials](https://developer.apple.com/design/human-interface-guidelines/materials), [`04-mobbin-patterns.md` §3](file:///Volumes/SSD%20extern/Proiecte/Maps/docs/superpowers/research/2026-11-25-redesign/04-mobbin-patterns.md#L38-L50) |
| **Google Maps** | Pre-navigation overview (grey lines) + mid-navigation floating callouts near upcoming forks | Map callouts directly on branch lines: `"+4 min"`, `"3 min slower"`, `"2 min faster"`, `"Similar ETA"` | **Auto-accepts faster routes after a short countdown** unless user taps "No" (widely criticized by cyclists/motorcyclists/hikers who cannot tap safely or want their chosen route); slower forks switch only if you physically drive onto them or tap the callout | Offline map areas route statically; no dynamic traffic-based alternatives | Caps visible bubbles to 1–2 per upcoming split; suppresses trivial detours | [Google Maps Community — Default-to-Reject](https://support.google.com/maps/thread/391857679/alternate-route-to-default-to-reject?hl=en), [Google Maps Community — Alternate Routes](https://support.google.com/maps/thread/214752841/finding-alternate-routes-on-google-map?hl=en) |
| **Waze** | Pre-drive (up to 3 options) + mid-drive via ETA bar → Routes or dynamic traffic callouts | Compact bubbles on map lines: `"+3 min"`, `"5 min slower"`, `"Similar ETA"` | Silently auto-reroutes only when savings exceed a substantial threshold (~3–5+ min relative to trip length); no native "always ask" toggle | Online-dependent for routing & alternatives | Time-saving hysteresis avoids constant ping-pong rerouting for 1-minute gains | [Waze Help — Change Your Route](https://support.google.com/waze/answer/6262424?hl=en), [Waze Community — Reroute](https://support.google.com/waze/thread/261226159/reroute-button-while-driving?hl=en) |
| **komoot** | No proactive `"+N min"` fork pills during hiking nav; reacts only when you leave the planned tour | No comparative `"+N min"` branch pills on the map during active nav | **"Back on Track" auto-replan** silently routes back to a forward point on the original tour (route line turns black while off-route); can be toggled off in settings | **Critical weakness:** automatic rerouting requires active cellular data; offline it only warns and shows the static planned line | Toggleable auto-replan prevents nagging during intentional detours | [komoot Navigation FAQ](https://support.komoot.com/hc/en-us/articles/10605424981402-Navigation-FAQ) |
| **AllTrails** | Never shows dynamic alternative routes during navigation | N/A (fixed planned/downloaded trail) | **Wrong-Turn Alerts only:** notifies when hiker deviates **~50 m (164 ft)** off route (banner + lock screen + watch); never recalculates or switches routes | Alerts work offline via device GPS against downloaded map | Tapping the alert silences further alerts for that deviation episode; auto-rearms only after returning to trail | [AllTrails Help — Wrong-turn alerts](https://support.alltrails.com/hc/en-us/articles/37213407013908-Wrong-turn-alerts) |
| **Gaia GPS** | Route creation only (**Snap-to-Trail** over OSM in Gaia Topo) | N/A during active tracking | Visual track-following (no automated off-route reroute prompts; relies on hiker watching blue arrow vs track line) | **Offline Snap-to-Trail** bundles OSM routing data alongside offline map downloads for off-grid planning | Zero alert fatigue because it never interrupts — at the cost of zero safety warning on wrong turns | [Gaia GPS — Offline Snap-to-Trail Routing](https://help.gaiagps.com/hc/en-us/articles/4406144762135-Offline-Snap-to-Trail-Routing), [Gaia GPS — Create Routes](https://help.gaiagps.com/hc/en-us/articles/115003526167-Create-Edit-and-Measure-Routes-in-the-Android-App) |
| **Organic Maps** | Single calculated A→B pedestrian route (no simultaneous multi-branch `"+N min"` bubbles in hiking nav) | Total ETA only | **Silent automatic rerouting** whenever deviating from an A→B route; imported GPX tracks are visual-only (cannot snap turn-by-turn guidance onto raw GPX) | **100% offline** routing from local OSM `.mwm` region maps | Minimal UI, no popups — but silent rerouting can override a hiker's deliberate scenic path | [Organic Maps FAQ — Creating Routes](https://organicmaps.app/faq/map/how-to-create-a-route/) |
| **Locus Map** | Single active route; no proactive junction `"+N min"` pills | Total remaining ETA / distance | Configurable **Auto-recalculation** (Premium): (1) **OFF** (straight-line guidance to nearest track point), (2) **Route Priority** (rejoin original track asap), (3) **Point Priority** (route forward to next via-point / destination) + audio/visual out-of-route alarm | **Offline via BRouter** (`.rd5` 5°×5° files, ~15–40 MB per rural tile) or online via **LoRouter** | User-tunable deviation threshold (*Distance for recalculation*) and toggleable recalculation | [Locus Map Docs — Navigation Settings](https://docs.locusmap.app/doku.php/manual:user_guide:functions:navigation:settings) |
| **OsmAnd** | Single route (or Follow Track GPX with optional 50 m *Attach to the roads*); no live junction `"+N min"` pills | Total remaining ETA / distance | Auto-recalculates when off-route beyond user-configured **Minimal distance to recalculate route**; hikers commonly disable auto-recalc because it silently reroutes onto forest roads instead of the planned footpath | **100% offline** native OsmAnd OSM routing or BRouter integration; supports offline fallback segment for online routes | Tunable *Minimal distance to recalculate*, optional voice prompt toggle, or passive GPX display | [OsmAnd Docs — Route Navigation](https://osmand.net/docs/user/navigation/setup/route-navigation/), [OsmAnd Docs — Follow Track](https://osmand.net/docs/user/navigation/setup/gpx-navigation/), [OsmAnd Docs — Offline Routing](https://osmand.net/docs/user/navigation/routing/osmand-routing/) |

### 2.2 Key UX Takeaways & Alignment with `04-mobbin-patterns.md`

1. **The Outdoor Gap Nobody Solves Cleanly:** Urban car apps (Apple Maps, Google Maps, Waze) nailed **in-map `"+N min"` callout pills**, but they **auto-switch silently** (dangerous on a mountain where a "faster" shortcut might be a T4 rocky gully or closed trail) and require internet. Outdoor apps (komoot, AllTrails, Locus, OsmAnd) understand tracks, but **none** show proactive Apple-Maps-style `"+N min"` pills on adjacent mountain junctions *and* ask a calm `"Schimbi traseul?"` offline. **This is a genuine product differentiator for Romania and Europe.**
2. **Alignment & Explicit Refinements to [`04-mobbin-patterns.md` §3](file:///Volumes/SSD%20extern/Proiecte/Maps/docs/superpowers/research/2026-11-25-redesign/04-mobbin-patterns.md#L38-L50):**
   - **Keep from Mobbin §3:** Three-layer minimalist active nav (top maneuver/prompt card, thin bottom status strip, full-bleed map); Liquid Glass pills directly on alternative map lines (Apple Maps / Transit reference); non-modal top glass prompt (never a blocking `AlertDialog` or forced full-screen modal when on another valid trail); gold (`#C9A96E` / dark `#A6874F`) for calm navigation warnings, reserving red strictly for SOS and genuine off-any-path danger; subtle haptic feedback on prompt appearance.
   - **Explicit Refinements vs. Mobbin §3 (confirmed by Mobbin Pro visual audit in `04-mobbin-patterns.md` §9.1):**
     - **Direct Mobbin Pro visual benchmarks verified (iOS):** **AllTrails `"Switch route"`** ([Mobbin](https://mobbin.com/screens/da24bdf9-8fe5-428f-82c2-20b1450790fd)) validates our route-switch sheet anatomy (inline km/ascent/descent + steepness-shaded elevation profile + twin `Cancel` / `Switch route` pills); **Waze** ([Mobbin](https://mobbin.com/screens/f47095e5-62dc-49ca-a0bf-79a4443d88b8)) validates directional speech-tail time bubbles on alternative branches; **Apple Maps iOS 26** ([flow](https://mobbin.com/flows/e46bc17e-9672-47e5-8e5d-5afa4da152d4), [cycling elevation alternatives](https://mobbin.com/screens/dca0f526-6656-4fc9-88cc-6010e1af7d80), [active glass tray](https://mobbin.com/screens/f0561a97-688a-43c8-8c19-d6a2b3756fdd)) proves pairing ETA + climb + unpaved-road amber caution while keeping the top maneuver card opaque high-contrast dark; and **Google Maps** ([flow](https://mobbin.com/flows/d86212fa-6491-479f-bd6a-b641182430e8)) validates a tucked `"Then ↩"` next-step chip + single right-edge control column.
     - Mobbin §3 suggested *"auto-dismiss after ~10 s"* for map pills and a *"count-down ring on the x for auto-keep"* on a single *"Ai ieșit de pe traseu - Recalculează"* toast. For mountain hiking, we refine both:
       1. **Distance-driven pill lifecycle, not a 10 s timer:** Hikers move at `~1.1 m/s` and look at their phone intermittently at junctions. A 10 s timer would hide pills before the hiker even pulls the phone out of a pocket. Instead, pills appear when within `250 m` of a junction and auto-hide cleanly once `> 30 m` past it (or on tap outside a preview).
       2. **Two distinct prompts, never conflated:** Walking cleanly onto a *known adjacent path* triggers a calm, **non-blocking glass prompt** `"Schimbi traseul?"` (`"Da, schimb"` / `"Nu, mă întorc"`) that **never auto-switches** (defaults to keeping the planned route if dismissed/timed out after 45 s). Stepping off *all* mapped paths into open terrain escalates to the existing safety-oriented `"Ai ieșit de pe traseu"` recovery flow (`off_trail_sheet.dart`).

---

## 3. Complete Technical & UX Design

### 3.1 Adjacent / Alternative Path Discovery

#### Lookahead Window & Candidate Sources
- **Dynamic lookahead window:** While `ON_ROUTE` at along-track position $s$:
  $$L_{\text{ahead}} = \text{clamp}(200 + 80 \cdot v_{\text{mps}},\; 180\text{ m},\; 350\text{ m})$$
  - Walking at `1.1 m/s` (`~4 km/h`): **$L_{\text{ahead}} \approx 290\text{ m}$** (~4 minutes before a fork).
  - Steep climb at `0.5 m/s`: **$L_{\text{ahead}} \approx 240\text{ m}$**.
  - Mountain biking at `4.0 m/s`: **$L_{\text{ahead}} = 350\text{ m}$** (expanded to `450 m` when `isCycling == true`).
  - In **Map Overview** mode (user zoomed out / panned away from puck), scan up to `1.5 km` ahead (capped to top 3 junctions by prominence).
- **Candidate edge filter (OSM tags + local DB):**
  1. **Marked hiking routes (Priority 1):** Ways belonging to `route=hiking` or `route=foot` relations carrying `osmc:symbol` (e.g., `red:white:red_stripe` → *Bandă Roșie*, `blue:white:blue_cross` → *Cruce Albastră*) or matching an ObjectBox `TrailEntity` in the downloaded library (`trail_entity.dart:20-62`).
  2. **General traversable paths (Priority 2):** `highway=path`, `highway=footway`, `highway=track`, `highway=bridleway`, `highway=steps`, `highway=unclassified` (short village connectors), **excluding** `access=private|no`, `foot=no`, `highway=via_ferrata`, and any edge with `sac_scale > userMaxSac` (default cap: `max(plannedRouteMaxSac, T3)` so a family on a T1–T2 route is never offered a T4–T6 alpine scramble as a "shortcut").
- **Junction detection:** A graph node $J$ within $18\text{ m}$ of the planned polyline segment in $[s - 20\text{ m},\, s + L_{\text{ahead}}]$ is a **candidate junction** if it has at least one incident edge $e_{\text{branch}}$ whose outgoing bearing over the first `30 m` diverges from the planned route's forward AND backward bearings by $\ge 25^\circ$.

#### Computing Alternative Routes (Rejoin vs. Destination) & Detour Guards
For each outgoing candidate branch edge $e_{\text{branch}}$ at junction $J$ (located at planned along-track $s_J$):
1. **Multi-target forward search:** Run a bounded A* search (on-device graph) starting by forcing the first edge $e_{\text{branch}}$ (so it cannot immediately U-turn back onto the planned route), with two valid goal families:
   - **Rejoin goals:** Any graph node within `15 m` of the planned route at along-track $s_{\text{rejoin}} \ge s_J + 250\text{ m}$ (prevents trivial 40 m switchback cuts or parallel braid paths from polluting the map). Remaining time after $s_{\text{rejoin}}$ is simply the already-precomputed planned tail `baseSec(total) - baseSec(s_rejoin)`.
   - **Destination goal:** The planned route's end point $P_{\text{end}}$ (for genuinely independent descents/ridges that meet only at the finish, e.g. Cabana Mălăiești → Râșnov via Take Ionescu vs. Glăjărie).
2. **Pruning & Sanity Guards (suppressing nonsensical detours):**
   - **Minimum divergence:** Alternative must stay $> 45\text{ m}$ away from the planned polyline for at least `150 m` (eliminates OSM mapping braids / parallel footpaths along the same forest road).
   - **Maximum detour cutoff:** Reject candidate if:
     - $\Delta t > +60\text{ min}$ (or $> +40\%$ of remaining planned time, whichever is larger, hard-capped at `+90 min`), OR
     - $d_{\text{alt,rem}} > d_{\text{cur,rem}} + \max(0.35 \cdot d_{\text{cur,rem}},\, 1500\text{ m})$ (tightening DF-3's `0.25 / 1000 m` slightly only for huge detours, while allowing short-remaining-route loops up to +1.5 km), OR
     - **SAC safety guard:** Candidate's max `sac_scale` exceeds `max(plannedRouteMaxSac, prefs.maxSacGrade ?? T3)`.
   - **Deduplication:** If two outgoing edges at $J$ produce alternatives sharing $> 75\%$ of their length (e.g., a small loop around a mountain spring), keep only the faster / marked one.

#### Online vs. Fully Offline Architecture Comparison

| Approach | Latency | Offline? | Knows `osmc:symbol` & `sac_scale`? | Works Beyond Viewport? | Verdict for This Codebase |
|---|---|---|---|---|---|
| **A. Online Valhalla `/valhalla/route` with `alternates: 2`** | 150–600 ms (or timeout on mountain ridge) | **No** (0% on Bucegi/Făgăraș ridges without cell) | Yes (server OSM graph; note Valhalla `alternates` supports **2 locations only**, not via-points — [Valhalla API Ref](https://valhalla.github.io/valhalla/api/route/api-reference/)) | Yes | **Optional online enhancer only** (cannot be primary; fails when hikers need it most) |
| **B. Current `collectPathsAround` (`featuresInRect`)** | < 10 ms | Yes (if vector tiles cached) | **No** (Protomaps `roads` tiles drop `osmc:symbol`, `sac_scale`, and split ways at tile borders) | **No** (screen rect only) | **Good Tier-2 fallback** when outside a downloaded massif pack, insufficient as primary |
| **C. On-Device Massif Routing Graph (`.rograph` binary CSR + R-tree/grid) in `NavTerrainWorkerIsolate`** | **3–18 ms** per junction (zero network!) | **100% offline** | **Yes** (packed directly from Romania OSM PBF by extending `scripts/extract_romania_osm_trails.py`) | **Yes** (entire massif + 18 km buffer) | **Recommended Primary Engine** — fits existing `MassifOfflinePackService` + `DemTileGrid` + `NavTerrainWorkerIsolate` cleanly |

> **Why not embed full BRouter or Valhalla C++ on-device?** Embedding Valhalla C++ adds ~25–40 MB native binary size per ABI + massive tile build complexity; BRouter requires JVM/Android-only IPC (no clean iOS Flutter integration) and ships 5°×5° `.rd5` tiles of **15–40 MB each (~100–150 MB for Romania)** ([OSM Wiki: BRouter Map Creator](https://wiki.openstreetmap.org/wiki/BRouter/Map_Creator)). By contrast, a hiking-only compact CSR graph built in Python from Geofabrik's Romania PBF (`~319 MB` total raw OSM extract, [Geofabrik Romania](https://download.geofabrik.de/europe/romania/index.html)) containing **only** pedestrian/MTB edges (`highway=path|footway|track|bridleway|steps|service|unclassified|residential` inside mountain massifs) + elevations already sampled from DEM takes **~0.5–1.8 MB per massif** (see §3.6 for exact byte math) and runs pure Dart A* inside the existing `NavTerrainWorkerIsolate` on both iOS and Android!

---

### 3.2 Time Delta (`"+N min"` / `"−N min"`) Calculation

#### Quantitative Comparison of Hiking-Time Formulas (Carpathian Terrain)

Four established formulas were evaluated against six representative Romanian Carpathian terrain profiles, including a real benchmark (**Jepii Mici**: Bușteni 885 m → Cabana Caraiman 2,025 m, 4.5 km, +1,140 m, avg grade `+25.3%`, where official Romanian mountain signposts state **4 h – 4 h 30 min**):

| Model & Reference | Formula | Flat (2 km, 0%) | Gentle Climb (2 km, +200 m, +10%) | Steep Climb (2 km, +500 m, +25%) | **Jepii Mici** (4.5 km, +1,140 m) | Alpine Couloir (1 km, +400 m, +40%) | Gentle Descent (2 km, −160 m, −8%) | Steep Descent (2 km, −600 m, −30%) |
|---|---|---|---|---|---|---|---|---|
| **Naismith (1892)** ([Wikipedia](https://en.wikipedia.org/wiki/Naismith%27s_rule), [Scarf 2007](https://pubmed.ncbi.nlm.nih.gov/17454539/)) | $t = \frac{d}{5\text{ km/h}} + \frac{\Delta h^+}{600\text{ m/h}}$ | 24.0 min | 44.0 min | 74.0 min | 168.0 min *(2h 48m)* | 52.0 min | 24.0 min | **24.0 min** *(ignores descent!)* |
| **Codebase Naismith/Munter** (`valhalla.dart:58-77`) | $\frac{d}{4.5} + \frac{\Delta h^+}{600} + \frac{\Delta h^-}{1800}$ | 26.7 min | 46.7 min | 76.7 min | 174.0 min *(2h 54m)* | 53.3 min | 32.0 min | 46.7 min |
| **Raw Tobler (1993)** ([Tobler NCGIA 93-1](https://escholarship.org/uc/item/05r820mz), [Wikipedia](https://en.wikipedia.org/wiki/Tobler%27s_hiking_function), `eta_calculator.dart:80`) | $v(s) = 6 e^{-3.5|s+0.05|}$ km/h | 23.8 min | 33.8 min | 57.2 min | **130.0 min** *(2h 10m — 2× too fast!)* | 48.3 min | 22.2 min | 48.0 min |
| **DIN 33466 / DAV-ÖAV** ([Marschzeitberechnung](https://de.wikipedia.org/wiki/Marschzeitberechnung), [swisstopo](https://www.swisstopo.admin.ch/en/time-management)) | $t_h=\frac{d}{4},\; t_v=\frac{\Delta h^+}{300}+\frac{\Delta h^-}{500}$; $t = \max(t_h,t_v)+\frac{1}{2}\min(t_h,t_v)$ | 30.0 min | 55.0 min | 115.0 min | **261.8 min** *(4h 22m — matches signs!)* | 87.5 min | 39.6 min *(slow on gentle descent)* | 87.0 min |
| **Swiss Wanderwege (SN 640 829a)** ([Schweizer Wanderwege](https://www.schweizer-wanderwege.ch/de/wissen/signalisation/wanderzeit), [SAC](https://www.sac-cas.ch/de/die-alpen/die-praktische-wanderzeitformel-25135/)) | 4.2 km/h flat + Weber 15th-deg polynomial (practical rule ≈ 4 km/h, 300/500 m/h) | 28.6 min | ~52 min | ~112 min | ~255 min *(4h 15m)* | ~85 min | ~27 min | ~84 min |
| **Recommended: Segment-Additive DIN 33466 (Refined)** | See exact formula below | **30.0 min** | **55.0 min** | **115.0 min** | **261.8 min** *(4h 22m)* | **87.5 min** | **27.9 min** | **87.0 min** |

#### Recommendation & Justification

**Recommend: Segment-Additive DIN 33466 with Gentle-Descent Smooth Ramp, Personalized by `paceFactor`.**

Why this beats both raw Tobler and global DIN 33466 for the Carpathians:
1. **Realistic Carpathian steepness & knee-braking descent:** Raw Tobler (calibrated to unladen walkers at `5.04 km/h` flat, `6.0 km/h` at `-5%`) predicts **2 h 10 min** for Jepii Mici and **48 min** for a `-600 m` rocky descent in Piatra Craiului — dangerously misleading for normal hikers planning around sunset (`NavRidgeSunsetWarningPill`). DIN 33466 (`4 km/h` flat, `300 m/h` ascent, `500 m/h` descent) matches official Salvamont / Alpine Club signposts almost to the minute (`4 h 22 min` on Jepii Mici, `1 h 27 min` on a `-600 m` steep descent).
2. **Fixes DIN 33466's two mathematical flaws:**
   - **Additivity:** Global DIN 33466 is non-additive across sub-legs ($\max(t_h, t_v) + 0.5\min(t_h, t_v)$ on a whole track $\ne$ sum of parts). Applying DIN 33466 **per resampled 25–50 m smoothed DEM segment** makes total time strictly additive, so $t_{\text{remaining}}(s) = T_{\text{total}} - T(s)$ and $\Delta t$ across shared tails cancel cleanly without path-splitting artifacts.
   - **Gentle descent penalty:** Raw DIN 33466 treats a gentle `-8%` forest road as *slower* (`39.6 min`) than flat ground (`30.0 min`), which can invert the sign of `"+N min"` on gentle valley descents! Blending smoothly into a `4.3 km/h` gentle-downhill speed for $-0.10 \le s < 0$ (ramping linearly back into DIN descent between $s = -0.10$ and $s = -0.15$) fixes this cleanly with $C^0$ continuity.
3. **Personalization via existing `FitnessPaceLevel` + live EMA:** Seed `EtaCalculator._paceFactor` from `SmartOutdoorPrefs.fitnessPaceLevel.durationMultiplier` (`0.78` very fast … `1.28` relaxed, fixing the unwired bug noted in §1.4!), then adapt via the existing EMA (`alpha = 0.2`, clamped `[0.55, 1.85]`, `eta_calculator.dart:256-275`). Fast hikers automatically see faster times and proportionally smaller deltas; tired hikers see realistic ones.
4. **Unifies planner & active nav:** Using the exact same segment-additive function in `EtaCalculator`, `OffTrailRouter`, and `RouteIntelligenceAnalyzer` eliminates the current jarring jump where a trail card says `3 h 15` (Naismith/Munter) and tapping Start suddenly shows `2 h 10` (raw Tobler).

#### Exact Equations

Resample any polyline (current route or alternative branch) to uniform horizontal steps $d_i \in [25\text{ m}, 50\text{ m}]$, sample elevations $e_i$ via `DemTileGrid.sampleBilinear` (`dem_tile_grid.dart:103-125`), and apply a 5-point moving average (matching `extractNavTrackPoints`, `eta_calculator.dart:134-145`) to suppress DEM micro-noise. For segment $i$ with horizontal length $d_i > 0$, elevation delta $\Delta h_i = e_i - e_{i-1}$, and slope $s_i = \Delta h_i / d_i$:

$$t_{\text{DIN}, i} = \max(t_{h,i},\, t_{v,i}) + 0.5 \cdot \min(t_{h,i},\, t_{v,i})$$

where (in seconds):
$$t_{h,i} = \frac{d_i}{4000 / 3600} = 0.9\,d_i, \qquad t_{v,i} = \begin{cases} \frac{\Delta h_i}{300 / 3600} = 12.0\,\Delta h_i & \text{if } \Delta h_i \ge 0 \\ \frac{|\Delta h_i|}{500 / 3600} = 7.2\,|\Delta h_i| & \text{if } \Delta h_i < 0 \end{cases}$$

With the gentle-descent smooth ramp ($t_{\text{gentle}, i} = \frac{d_i}{4300 / 3600} \approx 0.837\,d_i$):

$$t_{\text{base}, i} = \begin{cases} t_{\text{gentle}, i} & -0.10 \le s_i < 0 \\ (1 - \alpha)\,t_{\text{gentle}, i} + \alpha\,t_{\text{DIN}, i},\quad \alpha = \frac{-0.10 - s_i}{0.05} & -0.15 < s_i < -0.10 \\ t_{\text{DIN}, i} & \text{otherwise} \end{cases}$$

*(Optional SAC roughness multiplier $m_{\text{SAC}}$: `1.00` for T1–T2/untagged, `1.12` for T3, `1.30` for T4+ when `sac_scale` is present in the graph or Valhalla `trace-attributes`; `m_offtrail = 1.45` on unmapped terrain.)*

For an alternative branching at junction $J$ (planned distance $s_J$) and either rejoining at $s_{\text{rejoin}}$ or ending at $P_{\text{end}}$:

$$t_{\text{cur,rem}} = p \cdot \sum_{i \in [s_J, s_{\text{end}}]} t_{\text{base}, i}, \qquad t_{\text{alt,rem}} = p \cdot \left( \sum_{j \in \text{branch}} t_{\text{base}, j} + \sum_{i \in [s_{\text{rejoin}}, s_{\text{end}}]} t_{\text{base}, i} \right)$$

$$\Delta t = t_{\text{alt,rem}} - t_{\text{cur,rem}} = p \cdot \left( T_{\text{branch}} - T_{\text{planned}}[s_J \to s_{\text{rejoin}}] \right)$$

Notice how clean this cancellation is: when an alternative rejoins at $s_{\text{rejoin}}$, **the shared tail cancels identically** (zero drift from far-away segments), and $p$ is the live `EtaCalculator.paceFactor`!

#### Display & Rounding Rules (Plain Romanian)

| Condition on $\Delta t_{\text{min}} = \text{round}(\Delta t / 60)$ | Pill Text | Sheet Subtitle Example |
|---|---|---|
| $|\Delta t_{\text{min}}| \le 2$ | `Similar` *(or `~0 min` in ultra-compact pill)* | `Același timp · +15 m urcare` |
| $-30 \le \Delta t_{\text{min}} \le -3$ | `−4 min` *(Unicode minus U+2212 `−`, never ASCII hyphen)* | `Cu 4 min mai rapid · −30 m urcare` |
| $+3 \le \Delta t_{\text{min}} \le +30$ | `+12 min` | `Cu 12 min mai lung · +85 m urcare` |
| $31 \le |\Delta t_{\text{min}}| \le 59$ | Round to nearest 5 min: `+35 min`, `−35 min` | `Cu ~35 min mai lung · +240 m urcare` |
| $|\Delta t_{\text{min}}| \ge 60$ | Round to nearest 5 min, `h` format: `+1 h 10`, `+1 h`, `−1 h 05` | `Cu ~1 h 10 mai lung · +420 m urcare` |
| $\Delta t_{\text{min}} > +90$ or $> +40\%$ detour | **Hidden** (pruned as unreasonable detour) | — |

---

### 3.3 Map Presentation (Liquid Glass Pills)

Aligned with the owner's warmer/darker Cabinet HUB palette (`#4A9183` brand green, `#27685D` forest, `#E7F0ED` sage, `#F7FAF9` cream, `#C9A96E` gold, `#1c302c` ink) and [`04-mobbin-patterns.md` §3 & §5](file:///Volumes/SSD%20extern/Proiecte/Maps/docs/superpowers/research/2026-11-25-redesign/04-mobbin-patterns.md#L38-L77):

1. **Alternative Line Rendering (Native MapLibre GeoJSON Layer):**
   - Add a dedicated GeoJSON source `nav-alternatives` (`NavMapSourcesController`) placed **below** `trail-casing` and `breadcrumb-route` so the active route always stays visually dominant:
     - **Active route:** Forest green `#27685D` (`4.5 px`) over `#F7FAF9` casing (`7 px`).
     - **Unselected alternative branch:** Muted sage-slate `#5F7D76` (`3.5 px`, opacity `0.72`, light casing `#F7FAF9` opacity `0.65`, dashed `[2.2, 1.4]` when unmarked or solid when a marked `route=hiking` trail).
     - **Tapped / previewed alternative:** Elevates to `#4A9183` (`4.5 px`, opacity `0.95`, white casing) while dimming the bypassed portion of the active route to `0.45` opacity.
2. **Glass Pill Anchor & Anatomy:**
   - **Geographic anchor point:** Placed along the alternative branch at `anchorDist = clamp(0.18 * branchLen, 35 m, 65 m)` past junction $J$, offset laterally away from the planned line by `14 px` in screen space so the pill never covers the junction vertex or the hiker's location puck (`96×96` px in `NavLocationMarkerLayer`, `nav_map_marker_layers.dart:131`).
   - **Contents (strictly minimal):**
     - Optional `8 px` trail-marking micro-dot/shape if the branch is a marked Romanian trail (e.g., red stripe / blue cross from `TrailMarking`, `trail_marking.dart:7-19`).
     - Bold tabular label (`fontFeatures: [FontFeature.tabularFigures()]`): `"+12 min"` (ink `#1c302c` on light cream glass; `#F7FAF9` on dark forest glass), or `"−5 min"` (highlighted with a subtle `#27685D` forest tint badge when faster), or `"Similar"`.
     - Optional micro ascent cue **only** when $|\Delta\text{ascent}| \ge 80\text{ m}$ and pill width allows: tiny `↗` / `↘` glyph (keeps pill `< 96 px` wide, height `28–32 px`, tap target padded invisibly to `44×44 px` via `HitTestBehavior.opaque`!).
   - **Liquid Glass Recipe:**
     - **Normal light/dark:** Rounded `StadiumBorder` pill with `BackdropFilter(ImageFilter.blur(sigmaX: 12, sigmaY: 12))` (clamped to `<= 3` small pills simultaneously — total blurred area `< 9,000 logical px²`, negligible GPU cost over MapLibre!), warm cream fill `#F7FAF9` at `74%` alpha (`#1c302c` at `76%` in dark mode), `1 px` inner specular highlight stroke (`Colors.white.withValues(alpha: 0.55)`), subtle soft shadow.
     - **Accessibility & Sun Mode fallback:** When `MediaQuery.disableAnimations` / iOS *Reduce Transparency* is on, or `OutdoorTokens.of(context).isSunMode` (`outdoor_tokens.dart:57-70`) is active, or on low-tier Android GPU, drop `BackdropFilter` entirely and render solid `#F7FAF9` with `1.5 px` `#1c302c` border (`>= 10:1` contrast in direct Carpathian sunlight).
3. **Rendering Pipeline & Anti-Overlap Rules:**
   - Render pills inside the existing **`ScreenMarkerLayer`** (`app/lib/components/map/screen_marker_layer.dart:44-181`) — it already uses `projectBatched` (5 JNI calls total at `pitch = 0` regardless of marker count) and `Flow.unwrapped` with per-marker `RepaintBoundary`.
   - **Hard cap:** Maximum **2 pills** in close-up navigation (`zoom >= 14.5`) and **3 pills** in overview (`zoom < 14.5`).
   - **Visibility window:** Show when junction $J$ is within `[−30 m, +L_ahead]` along the planned track; fade out smoothly (`220 ms easeOut`) once the hiker passes `30 m` beyond $J$ on the planned route.
   - **Collision priority:** Greedy screen-space AABB test (inflated by `6 px` margin) against: (1) user location puck (`96×96`), (2) top maneuver/prompt banner rect, (3) bottom status strip rect, (4) right-edge vertical control pill, (5) higher-priority pills. Priority order: marked hiking trails (`route=hiking`) > closest upcoming junction > smallest $|\Delta t|$. If a pill collides with the puck or UI chrome, try flipping its anchor along the branch (`+25 m` further); if still colliding, suppress that pill for the current frame.
4. **Tap Interaction (Proactive Preview):**
   - Tapping a `"+12 min"` pill highlights that alternative branch on the map and shows a compact, non-blocking Liquid Glass preview bar above the bottom status strip:
     - *"Variantă: Cruce Albastră · +12 min · +85 m urcare"* + primary pill `"Mergi pe aici"` + close `×`.
   - Tapping `"Mergi pe aici"` immediately commits `replaceActiveRoute(..., reason: RouteReplaceReason.alternatePath)` (synthesizing full maneuvers + refreshing elevation profile!). Tapping the map or `×` clears the preview.

---

### 3.4 `"Schimbi traseul?"` Flow & State Machine

```mermaid
stateDiagram-v2
    [*] --> ON_ROUTE

    ON_ROUTE --> APPROACHING_JUNCTION : Junction within L_ahead (180-350 m)
    APPROACHING_JUNCTION --> ON_ROUTE : Passed junction > 30 m on planned route

    ON_ROUTE --> ON_ALTERNATIVE_CANDIDATE : On known adjacent path (d_alt <= 22 m, d_plan > 28 m)
    APPROACHING_JUNCTION --> ON_ALTERNATIVE_CANDIDATE : Diverged onto branch (d_alt <= 22 m, d_plan > 28 m)

    ON_ALTERNATIVE_CANDIDATE --> APPROACHING_JUNCTION : Returned to planned route (d_plan <= 22 m)
    ON_ALTERNATIVE_CANDIDATE --> OFF_ANY_PATH : Left branch too (d_alt > 35 m for 3 fixes)
    ON_ALTERNATIVE_CANDIDATE --> PROMPTING_SWITCH : Walked > 40 m AND > 20 s on branch,\nheading aligned (<= 40 deg), d_plan increasing

    PROMPTING_SWITCH --> SWITCHED : Tap "Da, schimb"
    PROMPTING_SWITCH --> RETURNING_TO_JUNCTION : Tap "Nu, ma intorc"
    PROMPTING_SWITCH --> ON_ROUTE : User turns back onto planned route (d_plan <= 22 m)
    PROMPTING_SWITCH --> ON_ALTERNATIVE_CANDIDATE : Auto-hide after 45 s (keep planned, snooze branch 10 min)

    SWITCHED --> ON_ROUTE : Active route replaced + maneuvers synthesized

    RETURNING_TO_JUNCTION --> ON_ROUTE : Rejoined planned route (d_plan <= 22 m)
    RETURNING_TO_JUNCTION --> OFF_ANY_PATH : Left known paths (d_alt > 35 m, 30 s dwell)

    ON_ROUTE --> OFF_ANY_PATH : 3 fixes > entryThreshold AND 30 s dwell,\nnot snapped to any known path
    APPROACHING_JUNCTION --> OFF_ANY_PATH : 3 fixes > entryThreshold AND 30 s dwell,\nnot snapped to any known path
    OFF_ANY_PATH --> ON_ROUTE : Rejoined planned route (d_plan <= 22 m)
    OFF_ANY_PATH --> ON_ALTERNATIVE_CANDIDATE : Entered known path heading toward destination
```

#### Exact Trigger Criteria for `"Schimbi traseul?"` (`ON_ALTERNATIVE_CANDIDATE` → `PROMPTING_SWITCH`)

ALL six conditions must hold simultaneously — preventing GPS drift, parallel-trail ambiguity, and momentary rests near a fork from ever causing a false prompt:

1. **GPS quality gate:** Current fix is not degraded (`effectiveAccuracy <= 25 m`) and not coasting (`GpsSignalState.good` or `cooperative`). If accuracy is `26–40 m` (forest canopy), distance and time gates automatically tighten (`> 65 m` and `> 35 s`, see §3.5).
2. **Cleanly off the planned route:** Global cross-track to the planned route $d_{\text{plan}} > \max(28\text{ m},\, 1.4 \cdot \text{acc})$ — **and** strictly moving *away* from it: $\Delta d_{\text{plan}} = d_{\text{plan}}(t) - d_{\text{plan}}(t_0) \ge +15\text{ m}$ over the candidate window (filters static lateral GPS bias or parallel trail walking where $d_{\text{plan}}$ stays flat).
3. **Snapped to a known alternative path:** Nearest distance to a candidate branch $e_{\text{alt}}$ (from `.rograph`, local DB trails, or decoded tiles) satisfies $d_{\text{alt}} \le \max(22\text{ m},\, 1.1 \cdot \text{acc})$, with a clear separation ratio $d_{\text{alt}} < 0.6 \cdot d_{\text{plan}}$ (disambiguates right after a narrow Y-fork).
4. **Sustained distance & dwell hysteresis:** User has progressed **$D_{\text{branch}} \ge 40\text{ m}$** along the candidate path AND spent **$T_{\text{branch}} \ge 20\text{ s}$** on it across **$\ge 4$ accepted fixes** (with pedometer confirmation $\ge 25$ steps when available via `MountainPowerEngine.recentSteps`, `mountain_power_engine.dart:185`).
5. **Heading alignment:** Smoothed course over the last `25 m` agrees with the alternative branch's forward tangent: $\cos(\theta_{\text{course}} - \theta_{\text{alt}}) \ge 0.766$ (i.e. $|\Delta\theta| \le 40^\circ$).
6. **Viable route & not snoozed:** Branch passes the detour guard (§3.1) and its `(junctionId, branchEdgeId)` is not inside an active dismissal cooldown (`10 min`).

> **Why this is dramatically better than today's `AlternateRouteDetector`:** Today's detector waits for `30 s` off-trail alert dwell + `120 m` cross-track + `3 × (250 m or 60 s)` = **3–4 minutes and 300–750 m** down the wrong path *after* the red alarm has already gone off. With local graph awareness, `"Schimbi traseul?"` triggers calmly at **~40–60 m / 25–35 s** onto the fork — **suppressing the scary red `"Ai ieșit de pe traseu"` modal** because the app knows you are safely on a real trail!

#### Non-Blocking Liquid Glass UI for `"Schimbi traseul?"`

Rendered in the top banner slot (`navigation_screen.dart:5012-5038`), replacing the solid blue `RouteSwitchBanner`, with **zero modal barrier** (the hiker can still pan/zoom the map to inspect the fork!):

- **Visual style:** Liquid Glass card (warm cream blur, `1.5 px` gold `#C9A96E` accent border — matching Mobbin §3's *"gold for warning, not red"*), subtle double-tap haptic (`HapticFeedback.mediumImpact()`), optional calm voice cue if Voice Coach is enabled.
- **Map highlights while prompting:** The candidate alternative renders in brand green `#4A9183` with its `"+12 min"` pill; the bypassed planned track remains visible at `0.55` opacity with a subtle arrow back to the fork.
- **Exact layout & Romanian copy (friendly, plain Romanian as spoken on the mountain):**
  - **Title:** `Schimbi traseul?`
  - **Subtitle (known marked trail):** `Ești pe Cruce Albastră · +12 min · +85 m urcare`
  - **Subtitle (faster unmarked path):** `Altă potecă spre Cabana Omu · −5 min`
  - **Subtitle (same ETA):** `Ești pe Bandă Galbenă · Același timp`
  - **Primary button (forest `#27685D`, white text, `>= 48 pt` height):** `Da, schimb`
  - **Secondary button (glass outline, ink text, `>= 48 pt` height):** `Nu, mă întorc`
- **Action behaviors:**
  - **`Da, schimb`:**
    1. Calls `replaceActiveRoute(altRoute, reason: RouteReplaceReason.alternatePath)` — **upgraded** so it synthesizes full turn-by-turn maneuvers via `TrailManeuverSynthesizer.fromNavPoints` (fixing `navigation_screen.dart:5066-5073` where steps were blanked!), rebuilds the elevation chart from the new `NavTrackPoint` list (fixing `nav_track_progress_controller.dart:1003` where the chart dot vanished!), saves `ActiveRouteOverride`, and keeps the recorded breadcrumb & stats intact.
    2. Shows a brief `2.5 s` confirmation toast: `"Am schimbat traseul."`
    3. Resets state to `ON_ROUTE` on the new track (cancels any pending off-trail alert/notification).
  - **`Nu, mă întorc`:**
    1. Dismisses the card and transitions to `RETURNING_TO_JUNCTION`.
    2. Draws a crisp gold return line back along the branch to junction $J$ (reusing `BacktrackRoute` / branch geometry) and updates the compact top maneuver chip to: `"Întoarce-te 55 m până la bifurcație"` with a live compass arrow.
    3. Starts a **`10 min` per-branch cooldown** (and suppresses re-prompting for the same `(junctionId, branchEdgeId)` until the hiker either rejoins the planned route and leaves again, OR walks `> 300 m` further along the branch without turning back, in which case one single follow-up prompt is allowed).
  - **No response (user ignores card in pocket / keeps walking):** After `45 s`, the card gently collapses to a small gold pill under the maneuver chip (`"Altă potecă (+12 min) · Schimbi?"`) — **never silently switches the route** and **never blocks the screen**.
  - **Escalation to `"Ai ieșit de pe traseu"` (`OFF_ANY_PATH`):**
    - If the hiker is NOT snapped to any known path ($d_{\text{alt}} > 35\text{ m}$ and $d_{\text{plan}} > \text{entryThreshold}$) for the existing `OffTrailAlertGate` dwell (`30 s` normal / `15 s` urgent), OR if they leave the alternative path into bush/scree, the state transitions cleanly to `OFF_ANY_PATH` and triggers the existing `OffTrailSheet` (`off_trail_sheet.dart`) with its 3 return options (`Pe unde ai venit`, `Cel mai scurt`, `Fără urcare`) and 10 min / 500 m `"E totul bine?"` safety check-in.

#### Plain Romanian Copy Table (UI + Voice Coach)

| Surface / Event | Plain Romanian Copy | Notes |
|---|---|---|
| Map pill (slower / faster / same) | `+12 min` / `−5 min` / `Similar` | Tabular digits, U+2212 minus |
| Pill tap preview bar | `Variantă pe Cruce Albastră · +12 min · +85 m` / CTA: `Mergi pe aici` | Compact glass bar above status strip |
| Reroute card title | `Schimbi traseul?` | Matches owner's exact wording |
| Reroute card subtitle (marked) | `Ești pe Bandă Roșie · +12 min · +85 m urcare` | Shows marking + time & climb delta |
| Reroute card subtitle (unmarked) | `Altă potecă spre Azuga · −4 min` | Falls back to `destinație` if unnamed |
| Reroute card actions | Primary: `Da, schimb` · Secondary: `Nu, mă întorc` | No jargon ("Recalculează", "Deviere") |
| Post-switch toast | `Am schimbat traseul.` | Calm 2.5 s confirmation |
| Return-to-junction chip | `Întoarce-te 65 m la bifurcație` | Replaces maneuver chip while returning |
| Offline no-graph fallback card | `Pari pe altă potecă. Schimbi în mod liber?` (`Da, opresc alertele` / `Nu, mă întorc`) | Used only when outside downloaded packs & offline |
| Voice Coach cue (Priority 2) | `Ești pe altă potecă, cu 12 minute mai lungă. Verifică ecranul dacă vrei să schimbi traseul.` | Respects `prefs.voiceCoachEnabled` |

---

### 3.5 GPS Noise, Hysteresis & Battery Budget (Carpathian Forests & Canyons)

Dense spruce/beech canopy (Făgăraș valleys, Ciucaș, Retezat) and narrow limestone gorges (Cheile Turzii, Cheile Bicazului, Prăpăstiile Zărneștilor) cause severe sky obstruction and cliff-wall **GNSS multipath**, pushing single-frequency smartphone horizontal error to `10–30+ m` (while modern L1+L5 dual-frequency handsets improve canopy accuracy to roughly `2–6 m` except under near-total canyon sky blockage — [EUSPA Dual-Frequency GNSS](https://www.euspa.europa.eu/newsroom-events/news-archive/worlds-first-dual-frequency-gnss-smartphone-hits-market), [Esri Forest GNSS Field Discussion](https://community.esri.com/en/discussion/210491/has-anyone-tested-newer-cellphones-with-dual-frequency-gnss-gps-with-collector-any-noticeable-improvement-in-accuracy)).

#### Concrete Parameter & Hysteresis Table

| Parameter | Normal Sky (`acc <= 25 m`) | Degraded Canopy / Gorge (`25 < acc <= 40 m`) | Severe Canyon (`acc > 40 m` or Coasting) | Rationale |
|---|---|---|---|---|
| **Junction lookahead $L_{\text{ahead}}$** | `clamp(200 + 80·v, 180, 350) m` | Same (`250 m` default) | Same (read-only visual pills stay useful) | Pills depend on along-track estimate, not cross-track precision |
| **Planned-route off-corridor threshold** | `max(28 m, 1.4 × acc)` | `max(45 m, 1.8 × acc)` | **Freeze** switch detection (rely on `GpsPaceCoaster`) | Tighter than `offTrailEntryFloorMeters` (35 m) *only* when simultaneously snapped to a known branch |
| **Alternative-branch snap width** | `max(22 m, 1.1 × acc)` | `max(30 m, 1.2 × acc)` | Disabled | Must beat planned distance by ratio `d_alt < 0.6 × d_plan` |
| **Parallel-trail separation guard** | Require `d_plan` growing by `>= +15 m` AND branch angle `>= 25°` | Require `d_plan` growing by `>= +25 m` | Disabled | Prevents false prompts where an old forest road parallels a trail 20 m away |
| **Sustained distance on alternative $D_{\text{branch}}$** | `>= 40 m` | `>= 65 m` | Disabled | Eliminates momentary pauses/photo detours at a trailhead signpost |
| **Sustained dwell time $T_{\text{branch}}$** | `>= 20 s` AND `>= 4` accepted fixes | `>= 35 s` AND `>= 6` accepted fixes | Disabled | Filters transient 5–15 s multipath reflections off canyon walls |
| **Pedometer corroboration** | `>= 25` steps in window (when `hasStepCounter`) | `>= 40` steps in window | Required before any transition | Reuses `MountainPowerEngine.recentSteps` (`mountain_power_engine.dart:185`) to veto stationary GPS drift |
| **Heading / velocity filter** | Speed `>= 0.5 m/s` (from `NavFixPipeline`, `nav_fix_pipeline.dart:50`), `|Δbearing| <= 40°` | Speed `>= 0.6 m/s`, `|Δbearing| <= 35°` | Disabled | Rejects sideways drift and U-turns |
| **Dismissal cooldown (`"Nu, mă întorc"`)** | `10 min` for same `(junctionId, branchEdgeId)` | `10 min` | `10 min` | Zero nagging while walking back to the fork or taking a deliberate water detour |
| **Rejoin planned route threshold** | `d_plan <= 22 m` (matches `TrackPositionMatcher.offTrailRejoinMeters`) | `d_plan <= 25 m` | `d_plan <= 25 m` | Hysteresis gap (`28 m` exit vs `22 m` rejoin) stops border flicker |

#### Battery & CPU Budget Analysis

- **Zero additional GNSS polling:** Consumes the exact filtered fix stream already produced by `NavFixPipeline` (`nav_fix_pipeline.dart:199-332`) under `MountainPowerEngine`'s existing tiers (`foreground3m`, `background5m`, `expedition12m`, `stationarySleep`, `mountain_power_engine.dart:15-21`). During `stationaryCabanaSleep` (`isStatsFrozen == true`), zero junction/alternative work runs.
- **Event-gated isolate compute (never per-frame, never on UI isolate):**
  - All junction scanning, A* alternative computation, and DIN 33466 DEM integration execute inside the **already-spawned `NavTerrainWorkerIsolate`** (`nav_terrain_worker_isolate.dart:42`).
  - **Junction lookahead gate:** Re-evaluate upcoming junctions only when moved `>= 20 m` along-track (using `MoveOrElapsedGate`, already in `app/lib/util/navigation/move_or_elapsed_gate.dart`).
  - **Per-junction memoization:** Once alternatives for junction `J` are computed when entering `[s_J - 350 m, s_J]`, store the computed `List<JunctionAlternative>` in an LRU map keyed by `junctionId` (max 16 junctions in RAM, `< 200 KB`). Re-computing only the scalar `Δt` when `paceFactor` shifts by `> 5%` is `O(1)` multiplication!
  - **Typical cost per 6-hour Carpathian hike (~12–25 junctions):** 25 local A* runs × `~8 ms` each = **`~0.2 seconds` of total CPU time over 6 hours** (`< 0.05%` battery impact).
  - **Expedition mode (`battery <= 15%` or user toggle):** Keep `"Schimbi traseul?"` safety detection active on cached `.rograph` edges, disable background `BackdropFilter` blur on pills (solid cream fallback), and disable optional online Valhalla enrichment calls.

---

### 3.6 Offline Behaviour & Massif Pack Architecture

Hikers in Bucegi, Făgăraș, Retezat, Piatra Craiului, or Rodna lose cellular signal precisely in forested valleys and high cols where trails bifurcate. Both `"+N min"` pills and `"Schimbi traseul?"` **must work identically with zero signal**.

#### Three-Tier Graceful Offline Fallback

| Tier | Available Local Data | `"+N min"` Pills | `"Schimbi traseul?"` | Typical Availability |
|---|---|---|---|---|
| **Tier 1 (Full Offline — Target Default)** | Downloaded **Massif Pack** (`MassifOfflinePackService`) containing: (a) Protomaps vector `.pmtiles` (z14), (b) Mapterhorn DEM `.pmtiles` (z12), (c) **compact `.rograph` routing graph**, (d) ObjectBox `TrailEntity` DB trails | **Full:** All nearby marked & unmarked forks up to 350 m ahead, exact DIN 33466 + DEM time deltas & trail markings | **Full:** Triggers at ~40 m / 20 s onto any mapped path, instant full-route replacement + synthesized maneuvers | Every user who tapped "Descarcă masivul" (1-tap pack) |
| **Tier 2 (Partial Offline — Single Trail Only)** | Only the active trail's GPX + cached vector `.pmtiles` / ObjectBox library trails (no `.rograph` file) | **Partial:** Detects intersections with other downloaded `TrailEntity` GPX tracks in ObjectBox (`minLat..maxLon` bbox query) + rendered tile paths (`collectPathsAround`) that rejoin within 1.5 km; labels `"+N min"` using local DEM / IDW | **Partial:** Triggers `"Schimbi traseul?"` when stepping onto another downloaded `TrailEntity` (using existing `planTrailSwitch` logic!) or a visible tile path | Users who saved a few trails without downloading the full massif |
| **Tier 3 (Online Connected, No Massif Pack)** | Active internet connection | Queries `POST /api/v1/valhalla/route` (using `alternates: 2` when appropriate or junction-seeded 2-point queries) + `DemTileGrid` | Triggers via online Valhalla + caches fetched alternatives locally for the session | Lowland hikes / areas with 4G coverage |
| **Tier 4 (Zero Signal + Zero Local Data)** | Only the active trail GPX, no DEM/tiles/graph | No map pills shown | Falls back gracefully to existing `RouteSwitchOfflineBanner` (*"Pari pe altă potecă. Oprim alertele?"*) and `OffTrailSheet` (`Pe unde ai venit` breadcrumb backtrack always works 100% offline!) | Worst-case emergency fallback |

#### `.rograph` Compact Massif Graph Format & Size Estimates

Built offline by extending the existing Python OSM pipeline (`scripts/extract_romania_osm_trails.py`, which already uses `pyosmium` + `DemTileCache` on Romania's Geofabrik PBF!):

- **Binary layout (`.rograph`, gzip/zstd compressed for transfer, mmap/flat `TypedData` in `NavTerrainWorkerIsolate`):**
  1. **Header (32 B):** Magic `ROGR`, version `u16`, bbox (`4 × f32`), `nodeCount (u32)`, `edgeCount (u32)`, `gridCols/Rows (u16)` for 500 m spatial index.
  2. **Nodes (`10 B/node`):** `latE6 (i32)`, `lonE6 (i32)`, `eleU16 (u16)` (same `0.167 m` DM16 quantization as `dem_tile_grid.dart:17-39`!).
  3. **Directed/Undirected CSR Edges (`16 B/edge`):** `toNode (u32)`, `lengthM (u16)`, `ascentM (u16)`, `descentM (u16)`, `dinBaseSec (u16)` (precomputed segment-additive DIN 33466 seconds!), `flags (u16)` (highway class, `sac_scale` 3 bits, `bicycle_ok` 1 bit, `marked` 1 bit), `metaIdx (u16)` (index into string/marking intern table for `osmc:symbol` + trail name + optional `trailId`).
  4. **Geometry compression:** Only junction nodes (`degree != 2`) and significant shape turns (`Douglas-Peucker 6 m` tolerance) are stored as nodes; intermediate shape points of long degree-2 trail segments are collapsed into edge polyline strips (`delta-varint` `dLatE6, dLonE6`).
- **Storage budget estimates (derived from [HDX/OSM Romania road stats](https://data.humdata.org/dataset/hotosm_rou_roads): ~219k `track` + ~103k `footway` + mountain `path` ways across the whole country):**
  - **Typical Carpathian massif** (e.g., **Bucegi** ~35×35 km, ~2,500–4,500 km of paths/tracks, ~65k–110k simplified vertices, ~15k–25k graph edges): **~0.8–1.8 MB uncompressed (~0.4–0.9 MB gzipped)** — less than 2% of an existing massif vector+DEM `.pmtiles` download!
  - **Large massif** (e.g., **Făgăraș** ~70×40 km): **~1.8–3.2 MB uncompressed (~0.9–1.5 MB gzipped)**.
  - **All 32 Romanian massifs combined:** **~18–26 MB gzipped** (compared to ~100–150 MB for BRouter `.rd5` tiles covering Romania).
  - **RAM footprint in `NavTerrainWorkerIsolate`:** `< 4 MB` for the active massif in flat `Int32List`/`Uint16List` typed arrays (zero per-object Dart GC overhead!).

---

## 4. Files to Change / Create & Backend vs. On-Device Decision

### 4.1 Architectural Decision: On-Device First, Backend as Enhancer

**Decision:** Run **junction discovery, alternative A* pathfinding, DIN 33466 time-delta scoring, and `"Schimbi traseul?"` state transitions 100% on-device inside `NavTerrainWorkerIsolate`**, backed by pre-built per-massif `.rograph` files served alongside existing `.pmtiles` region downloads.

- **Why On-Device Primary:**
  1. Carpathian signal reality: mobile data vanishes in valleys and at mountain passes — exactly where forks happen. Komoot's #1 hiker complaint is that *"Back on Track"* fails offline ([komoot FAQ](https://support.komoot.com/hc/en-us/articles/10605424981402-Navigation-FAQ)).
  2. Latency & battery: `5–18 ms` local isolate compute vs. `500–6,000 ms` cellular radio wakeup (which drains 10–30× more battery per weak-signal retry on mountain slopes).
  3. Reuses existing architecture: `NavTerrainWorkerIsolate`, `DemTileGrid`, `MassifOfflinePackService`, and `scripts/extract_romania_osm_trails.py` are already built for this exact pattern.
- **Role of Backend (`db/` + `web/` + `scripts/`):**
  - **Build-time (`scripts/` + `db/services/regions/`):** Generate `.rograph` per massif/region during the same periodic pipeline that extracts Protomaps vector & Mapterhorn DEM `.pmtiles` (`db/services/regions/builder.go:107-155`), and expose `GET /api/v1/regions/<path>/download-graph` (mirroring `download-dem` in `app/lib/services/tile_repository_manager.dart:599-603`).
  - **Runtime online enhancer (`web/src/routes/api/v1/valhalla/route/+server.ts`):** No breaking backend change needed! The existing transparent proxy already forwards Valhalla's `alternates` parameter for Tier-3 online fallback outside downloaded massifs. (Optionally add a small `POST /api/v1/valhalla/alternatives` wrapper only if we later want server-side caching/rate-limiting.)

### 4.2 Exact Files to Modify (with Integration Points)

| File | Exact `path:line` Integration Points | Required Change |
|---|---|---|
| `app/lib/util/navigation/eta_calculator.dart` | `L73-81` (`toblerSpeedKmh`), `L180-208` (`EtaCalculator._`), `L256-285` (`recordProgress`) | Add `din33466SegmentSeconds(distM, dEleM, sacGrade)` (segment-additive DIN 33466 with `-10%..-15%` gentle-descent ramp) as the default hiking time model; keep `toblerSpeedKmh` for cycling or feature-flagged comparison; add helper `formatTimeDeltaPill(int deltaSeconds, {required String localeCode})`. |
| `app/lib/util/route/valhalla.dart` | `L58-77` (`estimateMountainMovingDurationSeconds`) | Align fallback mountain duration estimator with DIN 33466 so trail cards, route planner, and active navigation agree. |
| `app/lib/services/navigation/nav_terrain_worker_isolate.dart` | `L66-118` (`spawn`), `L136-160` (`_handleWorkerMessage`), `L249-275` (`computeAltRoute`), `L476-515` (`_terrainWorkerEntryPoint`), `L650-765` (commands) | Pass `initialPaceFactor` + `graphArchivePaths` into `_WorkerInitPayload`; load `.rograph` in worker isolate; add commands `load_graph`, `scan_junctions`, and `match_alternatives` (evaluating both planned track and nearby graph branches on every accepted fix off the UI thread). |
| `app/lib/services/navigation/nav_track_progress_controller.dart` | `L379-403` (offer notifiers), `L514-552` (`initTrailNavigation`), `L661-767` (`_commitRouteGeometry` / `replaceActiveRoute`), `L1000-1005` (`_publishAlong`), `L1136-1173` (`_applyNavMatchDetailInner`), `L1332-1480` (`_feedAlternateDetector`..`declineOfflineAlternate`) | (1) Seed `EtaCalculator` with `FitnessPaceLevel.durationMultiplier`; (2) wire new `RouteSwitchStateMachine` + `ValueNotifier<List<JunctionAlternative>> upcomingAlternatives` + `ValueNotifier<JunctionAlternative?> previewedAlternative` + `ValueNotifier<ReturnToJunctionGuide?> returnToJunction`; (3) suppress `OffTrailAlertGate` while cleanly in `ON_ALTERNATIVE_CANDIDATE` / `PROMPTING_SWITCH` / `RETURNING_TO_JUNCTION`; (4) on `acceptRouteSwitch`, allow elevation chart marker to bind to the new `_navTrackPoints` instead of nulling `_liveTrackMeters`. |
| `app/lib/services/navigation/nav_map_sources_controller.dart` | `L358-480` (`addTrailOutline`, `_applyActiveRouteOverride`), `L534-576` (`initOffTrailLayers`), `L681-726` (`collectPathsAround`) | Add `nav-alternatives` GeoJSON source + casing/line layers (below active route & breadcrumb) supporting `previewed` highlight state, plus `return-to-junction` gold guide line; keep `collectPathsAround` as Tier-2 fallback input. |
| `app/lib/routes/navigation_screen.dart` | `L211` & `L5063-5073` (`effectiveNavManeuvers`), `L1768-1884` (`_onOffTrailAlertWithSide`, `_openOffTrailSheet`), `L1926-1940` (`_onRouteSwitchAccepted`/`Kept`), `L4712-4736` (`_onStyleLoaded`), `L4940-4989` (`MapLibreMap.children`), `L5012-5038` (`RouteSwitchBanner` slot) | (1) Mount `NavAlternativePillsLayer` inside `MapLibreMap.children` (using `ScreenMarkerLayer`); (2) replace `RouteSwitchBanner` with Liquid Glass `RouteSwitchPromptCard` (`"Schimbi traseul?"` / `"Da, schimb"` / `"Nu, mă întorc"`); (3) mount compact pill-tap preview bar above bottom strip; (4) synthesize turn-by-turn maneuvers on `alternatePath` switch via `TrailManeuverSynthesizer.fromNavPoints` so guidance continues seamlessly instead of disappearing. |
| `app/lib/components/navigation/route_switch_banner.dart` | `L10-187` | Redesign into Liquid Glass `"Schimbi traseul?"` prompt card (`Da, schimb` / `Nu, mă întorc`, marking dot, time + ascent delta, gold accent border, Sun Mode / Reduce Transparency fallback). |
| `app/lib/components/navigation/nav_banner.dart` | `L101-125` (`NavBanner`) | Support calm `RETURNING_TO_JUNCTION` state (*"Întoarce-te 65 m la bifurcație"* with directional arrow) distinct from urgent off-trail state. |
| `app/lib/util/navigation/voice_cue_planner.dart` | `L11-22` (`VoiceCueKind`), `L99-266` (`plan`) | Add `VoiceCueKind.alternatePathDetected` (Priority 2) and Romanian spoken cue when entering `PROMPTING_SWITCH`. |
| `app/lib/services/massif_offline_pack_service.dart` & `app/lib/services/tile_repository_manager.dart` | `massif_offline_pack_service.dart:176-265`; `tile_repository_manager.dart:36-45, 473-603` | Include `.rograph` archive in massif size estimate, download queue, and cleanup alongside vector/DEM `.pmtiles`. |
| `app/lib/i18n/app_ro.arb` (+ other locales) | `L1338-1346` (`route_switch_*`), `L1371-1380` (`trail_switch_*`) | Update/add plain Romanian strings from §3.4 copy table. |
| `db/services/regions/builder.go` | `L19-38, 131-155` | Add optional per-region `.rograph` build step & download endpoint (`download-graph`). |

### 4.3 New Files to Create

| New File | Responsibility |
|---|---|
| `app/lib/util/navigation/hiking_time_model.dart` | Pure-Dart segment-additive DIN 33466 (+ gentle-descent ramp + SAC multiplier) & `formatTimeDeltaPill` (`+12 min`, `−5 min`, `Similar`, 5-min rounding `> 30 min`). Unit-tested against Carpathian benchmarks. |
| `app/lib/util/navigation/offline_trail_graph.dart` | Binary `.rograph` reader (`Uint8List` → compact `Int32List`/`Uint16List` CSR arrays + 500 m spatial grid) + bounded multi-target A* junction alternative solver. Pure Dart, isolate-safe, zero Flutter UI imports. |
| `app/lib/util/navigation/junction_alternatives_engine.dart` | Scans `[s - 20 m, s + L_ahead]` for junctions (Tier 1 `.rograph`, Tier 2 ObjectBox `TrailEntity` + rendered tiles, Tier 3 Valhalla), computes `JunctionAlternative` list, applies detour & SAC guards, deduplicates, and caches by `junctionId`. |
| `app/lib/util/navigation/route_switch_state_machine.dart` | Pure-Dart deterministic 7-state machine (`ON_ROUTE`, `APPROACHING_JUNCTION`, `ON_ALTERNATIVE_CANDIDATE`, `PROMPTING_SWITCH`, `SWITCHED`, `RETURNING_TO_JUNCTION`, `OFF_ANY_PATH`) with GPS accuracy scaling, heading dot-product check, increasing cross-track check, pedometer gate, and 10 min per-branch cooldown. Replaces/evolves `AlternateRouteDetector`. |
| `app/lib/components/navigation/nav_alternative_pills_layer.dart` | Liquid Glass `"+N min"` map pills over `ScreenMarkerLayer` with greedy screen-space anti-overlap against puck & chrome, marking dot, `44×44` tap target, Sun Mode / Reduce Transparency fallback. |
| `app/lib/components/navigation/nav_alternative_preview_bar.dart` | Compact non-blocking glass preview bar shown when tapping a `"+N min"` pill (`"Mergi pe aici"` / `×`). |
| `scripts/build_romania_rograph.py` | Extends `scripts/extract_romania_osm_trails.py` (`pyosmium` + `DemTileCache`) to emit per-massif `.rograph` binary files + manifest SHA-256 checksums. |

---

## 5. Risks, Edge Cases & Open Questions

### 5.1 Carpathian & Field Edge Cases

| Risk / Edge Case | Failure Mode | Concrete Mitigation |
|---|---|---|
| **Limestone gorge multipath** *(Cheile Turzii, Cheile Bicazului, Prăpăstiile Zărneștilor)* | Reflected GNSS signals jump 25–60 m laterally onto a parallel rim trail or cliffside path, falsely firing `"Schimbi traseul?"`. | Degraded mode (`acc > 25 m`) raises distance/time hysteresis to `65 m / 35 s / 6 fixes`; severe mode (`acc > 40 m` or `GpsPaceCoaster` coasting) freezes switch transitions completely; require pedometer steps + monotonic `d_plan` growth + `3D` elevation mismatch check (`|baroAlt - altBranchEle| > 45 m` vetoes snapping to a cliff-top rim trail when the hiker is down in the gorge!). |
| **Loops, figure-8s & out-and-back trails** | At a self-intersection, the return leg looks like an "alternative branch" with `"−2 h 30"`! | Exclude any branch edge that overlaps the planned route's own geometry within `±15 m` (except at the crossing node itself); enforce HMM along-track continuity (`RouteMapMatcher`, `map_matcher.dart:36-61`) and ignore branches whose rejoin point is **behind** current along-track (`s_rejoin <= s_J + 250 m` or would skip `> 60%` of a loop unless the hiker explicitly committed onto it). |
| **SAC technical difficulty escalation** | An alternative path is 15 minutes shorter only because it climbs a T4–T5 chain/scramble gully (e.g., *Brâna Caprelor* or *La Lanțuri*) instead of the planned T2 trail. | Hard SAC cap (`branchMaxSac <= max(plannedMaxSac, prefs.maxSacGrade ?? T3)`); never label a harder technical grade as a casual `"−15 min"` shortcut without an explicit gold difficulty badge (`"T4 · Tehnic"`). |
| **Unmarked shepherd trails (*poteci ciobănești*) & switchback cuts** | Hikers take a well-worn local shortcut not mapped in OSM, or cut across a hairpin bend. | Unmapped paths are not in `.rograph`, so after `35 m` + `30 s` they cleanly follow the existing `OffTrailAlertGate` path (and short `< 150 m` switchback cuts rejoin within 30 s before any alarm fires). When an unmarked shepherd trail *is* in OSM (`highway=path`, unmarked), draw it dashed (visually weaker than marked trails) and show `"Potecă nemarcată"` in the confirmation subtitle. |
| **Winter snow tracks & seasonal closures** | In winter, snowshoe/ski tracks deviate 50–200 m off summer trails (avoiding avalanche bowls); conversely, summer trails marked in OSM may be closed in winter (*trasee interzise iarna* in Făgăraș/Bucegi/Piatra Craiului). | Never auto-switch; allow `"Știu, merg pe aici"` (existing snooze) and check active community Waze reports (`TrailReportModel.isDryOrClosed`, `nav_map_marker_layers.dart:288`) to down-rank or tag any alternative crossing a reported closure / avalanche / windfall (*doborâturi*) with a warning icon. |
| **Stale / overgrown OSM paths** | OSM in parts of Apuseni, Maramureș, or Munții Banatului contains forestry tracks (`highway=track`) that are overgrown or flooded. | Prioritize `route=hiking` marked relations strongly over bare `highway=track` (`+15%` preference penalty in A* for unmarked tracks); surface trail-marking badge on pills so hikers immediately distinguish an official Salvamont-marked trail from an anonymous logging track. |
| **Thermal throttling & GPU cost on mid-range Android** | Multiple `BackdropFilter` layers over a 60 FPS MapLibre `HybridComposition` surface (`androidMode: AndroidPlatformViewMode.hc`, `navigation_screen.dart:4900`) can spike frame times above 16.6 ms in summer heat. | Cap pills at `2` in active nav (`< 6,000 px²` blur total), isolate each pill in `RepaintBoundary` via `ScreenMarkerLayer`, and automatically fall back to translucent solid cream (`#F7FAF9` at `92%` alpha, zero blur) on Android API < 31, in Sun Mode, in Expedition battery mode, or when frame budget exceeds 20 ms. |

### 5.2 Open Questions for the Owner

1. **Unmarked paths vs. marked trails only on the map:** Should `"+N min"` pills appear on *all* routable OSM paths/tracks at upcoming junctions, or **only on marked hiking trails (`route=hiking` / `osmc:symbol`)** by default (with unmarked footpaths triggering `"Schimbi traseul?"` only if the hiker actually walks onto them)? Showing only marked trails on pills keeps the map cleaner in forest-road-heavy areas like Bucegi/Postăvaru.
2. **Global hiking-time formula unification:** Switching `EtaCalculator` from raw Tobler to Segment-Additive DIN 33466 will make initial estimated durations on steep climbs noticeably longer (e.g., Jepii Mici ~4h 20m instead of ~2h 10m — matching Salvamont signs). Confirm whether we should unify **both** route planner and active navigation onto DIN 33466 (plus `FitnessPaceLevel` seeding) in the same wave.
3. **Destination-only vs. partial-loop switch behavior:** If the hiker is on a **circular loop** and takes a bisecting shortcut across the middle that cuts 1 h 30 min off the hike, should we show `"−1 h 30"` as a pill (helpful if bad weather/fatigue hits!) or cap negative savings on loops so hikers don't accidentally abort half their planned circuit?
4. **Offline `.rograph` packaging trigger:** Should `.rograph` (~0.5–1.5 MB per massif) be bundled **automatically inside every existing massif download** (zero extra user toggle — recommended for "dead simple" UX) and also pre-bundled for Romania's top 10 massifs (~8 MB) or downloaded on demand?
5. **Barometric altitude veto in gorges:** Many mid-range Android phones lack a hardware barometer (`BaroAltitudeFilter` falls back to GPS altitude). Should the `45 m` vertical-separation veto (preventing canyon-floor to rim-trail false snaps) apply only when a calibrated barometer or DEM-anchored vertical accuracy `< 15 m` is present? (Recommended: yes.)
