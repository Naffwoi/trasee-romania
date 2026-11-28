# Wave F — G3 „Schimbă ruta” and reroute on real paths — detailed steps

Back to the main plan: [`../2026-11-21-wave-f-field-test-fixes.md`](../2026-11-21-wave-f-field-test-fixes.md) · shared names: [`00-contracts.md`](00-contracts.md).

> **Read [02-amendments.md](02-amendments.md) first.** It settles the conflicts between the stream files and overrides this file where they differ.

This stream delivers: an alternate-route detector that notices when you walk another path towards the same end (T6), a Valhalla route to the trail's end computed in the terrain worker (C2), a way to swap the active route while keeping breadcrumb/stats/recording/group (`replaceActiveRoute`, contract C-8, also used by G6), the „Schimbă ruta” banner and its offline variant (DF-3), group fusion during recordings plus an offline A* that prefers mapped paths (C5), no coasting/tether while you stand still (T9), a saved session that can never brick the app on restore (T5 / Samsung, T12), and a dot drawn on the trail when the match is sure (DF-8).

All Dart paths are under `app/`. Package name `wanderer`.

## Corrections to the main plan

1. **Off-trail handlers in `navigation_screen.dart` span `:885-1023`**, not `:885-1000`: `_onOffTrailAlertWithSide` (`:885`), `_openOffTrailSheet` (`:955`), `_openOffTrailCheckInDialog` (`:985`), `_onOffTrailNotificationAction` (`:1013-1023`). G3 owns that whole block plus the `NavBanner` mount in `build` (`:3389-3406`, the `NavBanner(` call inside the `VerticalExtentObserver` column).
2. **The Valhalla costing (`:806-818`) is in `util/navigation/off_trail_router.dart` (`computeHybridWithValhalla`, `:806-819`)**, not in the worker. The worker only creates `valhallaDio` (`nav_terrain_worker_isolate.dart:408-419`) and passes it in (`:640-656`).
3. **`nav_map_sources_controller.dart:334` is `addTrailOutline`**; the trail line itself is drawn by `components/map/trail_layer.dart` (`TrailLayer`, source `trail`, layers `trail-casing`, `trail-route`, `trail-arrows`). maplibre 0.3.7's `StyleController` has **no `setPaintProperty` / `setLayerProperty`** (only `addSource`, `addLayer(belowLayerId/aboveLayerId/atIndex)`, `updateGeoJsonSource`, `removeLayer`, `removeSource`, images, projection — `maplibre_platform_interface-0.3.7/lib/src/style_controller.dart:18-223`). Fading the planned trail to 40 % therefore means removing `trail-casing`/`trail-route`/`trail-arrows` and re-adding the two line layers with `line-opacity` (C3).
4. **Querying map features (C5):** maplibre 0.3.7 does have a rect query: `MapController.featuresInRect(Rect rect, {List<String>? layerIds})` and `featuresAtPoint(Offset, {layerIds})` (`maplibre_platform_interface-0.3.7/lib/src/map_controller.dart:119, 136`), synchronous, implemented on iOS (`visibleFeaturesInRect`, `maplibre_ios-0.3.7/lib/src/map_state.dart:335-352`) and Android (`queryRenderedFeatures$2` with a `RectF` scaled by `devicePixelRatio`, `maplibre_android-0.3.7/lib/src/map_state.dart:607-640`). Both return `RenderedFeature.geometry` as a GeoJSON map in lon/lat (`maplibre_ios-0.3.7/lib/src/extensions.dart:146-162`). Limits the plan must respect: (a) only **rendered, on-screen** features are returned, so a „3 km box” is impossible at the navigation zoom (≈ 15–16, the screen covers ≈ 0.7 × 1.4 km); (b) the app's style is the **Protomaps schema**, not OpenMapTiles: there is no `transportation` layer and no `class`; paths are in source-layer `roads` with `kind` `path` / `other` (`assets/map/wanderer_light.json`, layers `roads_other`, `roads_tunnels_other`, `roads_bridges_other`), tracks may come as `kind: minor_road, kind_detail: track` (layer `roads_minor`). The working alternative used here: query the visible rect with those layer ids on every offline reroute and keep a rolling cache of path lines within 3 km of the user (C5).
5. **The matcher G3 uses is `TrackPositionMatcher` (`util/route/track_position_matcher.dart`)**, which wraps the HMM `RouteMapMatcher` from `util/route/map_matcher.dart`. Its per-fix output is `TrackMatchDetail {isOffTrail, alongTrackMeters, crossTrackMeters, matchedPoint, segmentIndex, consecutiveOffTrailFixes}`. `segmentIndex` is a GPX vertex index and changes every 5–50 m of walking, so „same segment for ≥ 3 fixes” can't be taken literally; C8 defines „confident” as 3 consecutive fixes that are not off-trail and whose committed along-track advance matches the ground movement (no leg jump), see C8.
6. **A saved session has no last position, no along-track metres and no camera.** `ActiveNavigationEntity` (`entities/active_navigation_entity.dart:14-95`) stores: `obxId`, `dbSessionType`, `trailId`, `recordingCosting`, `currentManeuverIndex`, `breadcrumbPolyline` (precision-5 polyline, or `''` when the slab is used), `elevations`, `timestampsUtc`, `navResponseJson` (route shape `[[lat, lon]]` + maneuvers), `distanceMeters`, `elevationGainMeters`, `elevationLossMeters`, `currentElapsedSeconds`, `pausedAccumSeconds`, `isPaused`, `updatedAtUtc`. The breadcrumb normally lives in the slab file `active_breadcrumb_v1.bin` (`store/breadcrumb_slab_store.dart`, 24-byte records, in the **support** directory, `main.dart:96`). The camera starts from `widget.initialCenter ?? widget.response.shapeAsGeographic.first` (`navigation_screen.dart:3280-3284`), i.e. from the saved route. C7 validates what really exists.
7. **Two concrete brick paths exist today** (both fixed by C7): `PolylineUtil.decode` on a truncated polyline throws `RangeError` (`util/geo/polyline.dart:44-79`, `codeUnitAt(index++)` past the end), and it runs inside `NavResumeSeeds.decode` in `NavigationScreen.initState` (`navigation_screen.dart:481`), so the screen fails on every relaunch; `PolylineUtil.encode` throws on a NaN breadcrumb point (`(NaN * factor).round()`) inside the 10 s persist timer (`nav_session_persistence.dart:240-246`). Out-of-range latitudes are not filtered anywhere (the slab only checks `isFinite`, `breadcrumb_slab_store.dart:85-88, 140`; `session_gap_backfill.dart:142-145` appends tracelet points unchecked) and end up in the breadcrumb GeoJSON handed to MapLibre.
8. **„Continui tura?” must live in `main.dart`, not in the persistence file.** A session whose tracking still runs is reopened **without any dialog** (`main.dart:704-711`, `_maybeResumeNavigation` → `_pushNavigationResume`; same for recordings `:883-886`); that is exactly the crash-loop path. `main.dart` is G4's file, so the dialog is an Integration item with exact code (see Integration notes).
9. **Root cause detail for T9:** the tether branch in `onCoasterTick` (`nav_track_progress_controller.dart:363-390`) never checks whether the user moves, and `CooperativeGpsFusion.fuse` tethers to any peer whose id is in `lastCoLocatedPeerIds` (`cooperative_gps_fusion.dart:107-117`) — once a peer was co-located, it stays a tether target forever, however far it has walked. The coast branch (`:392-404`) only stops when `_isFrozen()`, which lags (main plan T1).
10. **`OffTrailAlertGate.snooze` has a fixed 15 min** (`off_trail_alert_gate.dart:20, 38-45`) and that file is not G3's; the 30 min offline mute (C4) is implemented inside the controller instead.
11. **`GpsPaceCoaster` (`util/navigation/gps_pace_coaster.dart`) is not in G3's Ownership row**; the „coast ≤ steps × 0.9 m” cap (C6) is applied in the controller on the coaster's output.
12. **Trail names use a spaced hyphen, not an en dash**: „Predeal - Cabana Gârbova - Azuga”. The destination extractor splits on a spaced `-`, `–` or `—` (C1, `destinationNameFromTrailName`).
13. **C1's second acceptance rule (`candidate < rejoinCost + remaining`) is not part of DF-3 and would reject the T6 case.** `rejoinCost` is the terrain A* distance back to the trail (straight across the slope, ignoring that there is no path), so for a parallel path 400–900 m away „go back cross-country and continue” is almost always shorter on paper than the real path. The owner's DF-3 rule alone is implemented (`candidate ≤ remaining + max(25 % × remaining, 1000 m)`); see Open questions.
14. **`MountainPowerEngine` has no public „hardware says moving” getter** (`_hardwareMoving` is private, `services/power/mountain_power_engine.dart:52`). C6's fallback without a step counter uses the public `isStatsFrozen` (`:68-74`).
15. `fuseIncomingFix` guard at `:314`, coaster tick `:352-405`, early returns `:220` / `:238`, reroute sync fallback `:893-917`, obstacle rasterisation `:430-485`, `edgeCost` `:545-590`: verified, still correct.

## Contract notes

- **C-8 `onFilteredFix(FilteredFix fix)`** needs G1's `lib/util/navigation/nav_fix.dart` (C-1). C8 is ordered last; all C8 logic lives in `DisplaySnapper` + `applyNavMatchDetail` (no `FilteredFix` needed), and `onFilteredFix` is one thin method added in the final step. If `nav_fix.dart` does not exist yet when you reach that step, skip that one method and leave it to Integration (exact code in Integration notes). Do not create G1's file.
- **C-7 `CrashLog`** (G5) is called through a replaceable sink `navSessionIssueSink` in `nav_session_persistence.dart`, so tests never need a fake `CrashLog`. If `lib/util/crash_log.dart` does not exist yet when you implement C7, make the default sink `debugPrint` and leave the Integration TODO given below.
- **C-3 fallback** „without a step counter, the motion plugin's moving flag”: not exposed. The controller takes `bool Function()? isUserStill`, wired to `() => _powerEngine.isStatsFrozen`. If G1 adds a public `bool get isHardwareMoving`, Integration may wire `() => !_powerEngine.isHardwareMoving` instead; nothing in G3 changes.
- **New optional constructor parameters on `NavTrackProgressController`** (`recentSteps`, `isUserStill`, `resolvePreferredPaths`, `resolveDocumentsDirPath`) are passed at the constructor call in `navigation_screen.dart` `initState` (`:445-475`), which G3 does not own → Integration. Until wired, behaviour is today's (null = legacy).
- **`active_route_override.json`** keeps the contract format `{reason, trailId?, trailName?, points: [[lat, lon, ele], …]}`. `distanceM` and `gradePct` are not stored; the reader recomputes them. `trailId`/`trailName` are written only for `switchTrail` (the new trail). „Is this file from the session being resumed?” is answered without extra keys: `NavSessionPersistence.clear()` (called by every fresh session, `navigation_screen.dart:686-691`) clears the file and sets a process-wide flag so a load in the same process returns null until the next save.
- **`RouteSwitchOffer.destinationName` is non-nullable**: `''` means „unknown”, and the UI shows `route_switch_destination_fallback` (new arb key, below).
- **C-8 `displayPosition` consumer (G1 camera follow)** needs `NavCameraFollowController.onFix` to stop moving the marker itself when the display stream drives it: G1 adds `bool moveMarker = true` to `onFix` at Integration (code in Integration notes).

## Additions for Step 0

arb keys (`app_en.arb` template + `app_ro.arb`):

| Key | EN | RO |
|---|---|---|
| `route_switch_offline_yes` | Yes | Da |
| `route_switch_offline_no` | No | Nu |
| `route_switch_destination_fallback` | your destination | destinație |
| `nav_continue_session_yes` | Yes, continue | Da, continui |
| `nav_continue_session_no` | No, end the hike | Nu, închei tura |

Placeholder types for keys Step 0 already lists (add the `@key.placeholders` blocks exactly so): `route_switch_title` → `destination: String`; `route_switch_body` → `extraKm: String`, `extraMin: int`; `route_switch_body_shorter` → `savedKm: String`; `route_switch_offline` → `destination: String`. `extraKm`/`savedKm` are passed already formatted (`NumberFormat('0.0', localeName)`, e.g. „1,2”).

No permission, plist, entitlement or asset.

## Order of work

1. **C7** (crash safety first, highest value; only touches `nav_session_persistence.dart` + a new test file).
2. **C1** (pure Dart, new files) and **C5 router part** (`off_trail_router.dart`, pure) — can run in parallel with C7.
3. **C2** (`off_trail_router.dart` + worker) — after the C5 router edit (same file).
4. **C6** → **C3** → **C5 controller/worker wiring** → **C4** → **C8**, strictly in this order: all edit `nav_track_progress_controller.dart`, and C4 needs C1 + C2 + C3; C8 needs G1's `nav_fix.dart` for its last step.
5. **C3 map part** (`nav_map_sources_controller.dart`) and **C5 map query** (same file) any time after C3's controller part.

## Codebase primer

**`NavTrackProgressController`** (`lib/services/navigation/nav_track_progress_controller.dart`, 1 097 lines) is a plain Dart object owned by `_NavigationScreenState` (`routes/navigation_screen.dart:240`, built at `:445-475`). It never reads providers; everything comes in through constructor callbacks (`isActive`, `isFrozen`, `isOnline`, `isLiveConfigured`, `currentGeoFix`, `latestRawSelfFix`, `resolvePeerObservations`, `resolveDio`, `clock`, …) and leaves through `ValueNotifier`s (`liveTrackMeters`, `etaListenable`, `offTrailListenable`, `offTrailOptions`, `gpsSignalState`, `effectiveGpsAccuracy`, `farPreviewDistanceM`, …) and callbacks (`onAnimateMarkerTo` → `NavCameraFollowController.animateMarkerTo`, `onPushOffTrailSource/GeoJson/Candidates` → `NavMapSourcesController`, `onOffTrailAlertWithSide` → screen).

Data flow per GPS fix (screen `:754-841`, G1 owns it): position stream → `_powerEngine.ingestGpsFix` → `_lastRawSelfFix = SelfGpsObservation(…, timestampMs: now)` → `_trackProgress.fuseIncomingFix` (group fusion, `:307-329`) → `_navNotifier.onPosition` (breadcrumb) → `_statsNotifier.onPosition(pos)` (raw) → `_cameraFollow.onFix` (dot) → `_trackProgress.handleNavMatchFix` (`:407-468`): through the worker isolate (`matchFix`) or synchronously → `applyNavMatchDetail` (`:470-588`): pace coaster ingest → side of trail → `handleOffTrailAlert` (`OffTrailAlertGate`, 30 s dwell) → along-track/ETA → if off-trail: `recomputeOffTrailReroute` (`:843-917`) via the worker (`computeReroute`, local A* then Valhalla hybrid pushed later through `onHybridRerouteReady`) or the synchronous A* fallback.

A 1 Hz `Timer` (`syncCoasterTimer`, `:335-350`) calls `onCoasterTick` (`:352-405`): when the own fix is older than 6 s it first tries a group tether, else coasts along the trail at Tobler pace (`GpsPaceCoaster.tickCoasting`, ≤ 180 s).

Route set-up: `initTrailNavigation(trail)` (`:229-303`) → `initTrackMatcher(gpx)` (matcher on `buildRawTrackPoints(gpx)`, the elevation chart axis) → `extractNavTrackPoints(gpx)` → `EtaCalculator.fromPoints`, `GpsPaceCoaster`, then spawns `NavTerrainWorkerIsolate` with the same points and prefetches the DEM corridor. Both init methods early-return when already initialised (`:220`, `:238`) — that is why the route can't be replaced today.

`NavTerrainWorkerIsolate` (`services/navigation/nav_terrain_worker_isolate.dart`) talks over `SendPort` with positional `List<Object?>` messages `[reqId, cmd, …]`; replies `[reqId, kind, …]`, decoded in `_handleWorkerMessage` (`:119-145`). Commands: `bind`, `match`, `prefetch`, `reroute`, `cancel_reroute`, `dispose`. Geometry crosses as `TransferableTypedData` of packed `Float64List`s (5 doubles per point: lat, lon, ele, distanceM, gradePct).

`OffTrailRouter` (`util/navigation/off_trail_router.dart`): `compute` = multi-target A* on a ≤ 180 × 180 grid (15–35 m cells) around the user, rejoin candidates on the trail ahead, DEM sampler with IDW fallback, optional obstacle polygons, string-pulling + Chaikin smoothing; `computeHybridWithValhalla` = Valhalla `/valhalla/route` to the A*'s rejoin point, stitched with local connectors; `computeValhallaAccessRoute` (to trail start, > 3 km).

Valhalla, as the worker sees it: `POST {apiBaseUrl}/valhalla/route` (`apiBaseUrl` already ends in `/api/v1`, Dio concatenates). The SvelteKit route `web/src/routes/api/v1/valhalla/route/+server.ts` forwards the JSON body unchanged to `${VALHALLA_URL}/route` and returns Valhalla's JSON with Valhalla's status (`web/src/lib/server/http.ts:48-55`; 400 `{"message":"VALHALLA_URL not set"}` when unconfigured, 502 when the fetch fails). Request used here: `{"directions_type":"none","language":"ro-RO"|"en-US","locations":[{"lat","lon"},{"lat","lon"}],"costing":"pedestrian"|"bicycle","costing_options":{"pedestrian":{…}}}`. Success: `{"trip":{"legs":[{"shape":"<polyline precision 6>", "summary":{…}}], "summary":{"time": <s>, "length": <km>}, …}}`. Failure (no route, no edge near a point): HTTP 400 with `{"error_code":…, "error":"…", "status_code":400}`.

`NavMapSourcesController` (`services/navigation/nav_map_sources_controller.dart`) owns GeoJSON serialisation and native source pushes; style (re)load runs `beginStyleLoad` → `addTrailOutline` → `initBreadcrumbLayers` → `initOffTrailLayers` → `initRescueLayers` (screen `:3121-3160`).

Persistence: `NavResumeSeeds.decode` (`nav_session_persistence.dart:34-99`) turns an `ActiveNavigationEntity` + slab into the breadcrumb/stats/maneuver seeds once in `initState`; `NavSessionPersistence.persistNow` (`:205-262`) writes every 10 s (dirty-checked); `main.dart:647-835` reads the row at start and pushes `/trail/:id/navigate` or `/record` with it after `backfillSessionGap` (`services/session_gap_backfill.dart`).

Tests to copy the pattern from:
- `test/services/navigation/nav_track_progress_controller_test.dart` — builds the controller with lambdas, `spawnWorker: false`, an injected `clock`, `_makePos`, and drives `handleNavMatchFix` by hand.
- `test/util/navigation/smart_navigation_test.dart:14-28` — `_FakeValhallaAdapter implements HttpClientAdapter` for Dio.
- `test/components/navigation/off_trail_sheet_test.dart:52-67` — `_wrapRo` with RO localisations for widget tests.
- `test/services/navigation/nav_terrain_worker_isolate_test.dart` — real worker isolate with a temp cache dir.

## Task C1: alternate route detector

**Files:** new `lib/util/navigation/alternate_route_detector.dart`; new test `test/util/navigation/alternate_route_detector_test.dart`.

**Interfaces:**
- Produces `RouteSwitchOffer` (contract C-8, exactly as written), `RouteSwitchOfflineOffer`, `AlternateRouteDetector`, top-level `String destinationNameFromTrailName(String trailName)`.
- Consumes `MoveOrElapsedGate` (`util/navigation/move_or_elapsed_gate.dart`), `NavTrackPoint` + `EtaCalculator` (`util/navigation/eta_calculator.dart`).
- Consumed by C4 (controller) and G6 (only `RouteSwitchOffer`).

**Current code:** none (new file). The gate it reuses, `lib/util/navigation/move_or_elapsed_gate.dart:32-60`:

```dart
  bool shouldFire(
    ml.Geographic position,
    DateTime now, {
    Duration? minElapsedOverride,
    Duration? maxElapsedOverride,
  }) {
    final prevPos = _lastPosition;
    final prevAt = _lastAt;
    if (prevPos == null || prevAt == null) return true;
    ...
    return requireBoth
        ? (movedEnough && elapsedEnough)
        : (movedEnough || elapsedEnough);
  }

  void record(ml.Geographic position, DateTime now) {
```

The first `shouldFire` after `reset()` is always true, so the first check happens on the first fix that is ≥ 120 m off.

**Constants (and why):**

| Constant | Value | Why |
|---|---|---|
| `minCrossTrackM` | 120 m | main plan; below that the normal „back to the trail” flow is the right answer |
| `checkEveryM` / `checkEvery` | 250 m / 60 s (OR) | main plan; ≥ 1 check a minute while walking slowly, few Valhalla calls |
| `samplesNeeded` | 3 | „the last 3 checks” (main plan) |
| `minShrinkPerCheckM` | 20 m | a real approach at 2–5 km/h shrinks the distance by ≥ 30 m a minute; 20 m rejects GPS wander while standing |
| `minMoveForCourseM` | 15 m | below that a course is noise |
| `maxCourseChangeDeg` | 35° | main plan (±35°) |
| `declineSnooze` | 15 min | main plan |
| `retryAfterNoCandidate` | 5 min | Valhalla said no route / offline: don't ask again every minute |
| `extraRatio` / `extraFloorM` | 0.25 / 1000 m | DF-3: `candidate ≤ remaining + max(25 % × remaining, 1000 m)`, the same as `max(1.25 × remaining, remaining + 1000 m)` |

**Edge cases:** NaN or infinite inputs → `observe` returns false and changes nothing. A destination closer than 50 m means nothing to offer → false. A candidate with < 2 points or a non-finite length → rejected. When the user is back on the trail, `observe(offTrailConfirmed: false)` re-arms after `accepted()`.

**Must NOT change:** `MoveOrElapsedGate`, `EtaCalculator`, the contract's `RouteSwitchOffer` fields.

- [ ] **Step 1: write the failing test** `test/util/navigation/alternate_route_detector_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:wanderer/util/navigation/alternate_route_detector.dart';
import 'package:wanderer/util/navigation/eta_calculator.dart';

// Synthetic geometry only: a straight trail north from (45.0, 25.0), 61 points
// 0.0009° apart (~100 m), and a parallel "other path" 400 m to the east.
const double _eastOffsetDeg = 0.00508; // 400 m at 45°N
const double _stepLatDeg = 0.000719; // 80 m

List<NavTrackPoint> _line({
  required double startLat,
  required double lon,
  required int count,
  required double stepLatDeg,
}) {
  final out = <NavTrackPoint>[];
  var dist = 0.0;
  ml.Geographic? prev;
  for (var i = 0; i < count; i++) {
    final g = ml.Geographic(lat: startLat + i * stepLatDeg, lon: lon);
    if (prev != null) dist += ml.SphericalGreatCircle(prev).distanceTo(g);
    out.add(NavTrackPoint(lat: g.lat, lon: g.lon, ele: 1000.0, distanceM: dist, gradePct: 0.0));
    prev = g;
  }
  return out;
}

void main() {
  final trail = _line(startLat: 45.0, lon: 25.0, count: 61, stepLatDeg: 0.0009);
  final destination = trail.last.geographic;

  group('AlternateRouteDetector.observe', () {
    late DateTime now;
    late AlternateRouteDetector detector;

    setUp(() {
      now = DateTime.utc(2026, 11, 22, 10);
      detector = AlternateRouteDetector(clock: () => now);
    });

    List<bool> walk({
      required double startLat,
      required int checks,
      double stepLatDeg = _stepLatDeg,
      double crossTrackM = 400.0,
      bool offTrail = true,
    }) {
      final results = <bool>[];
      for (var i = 0; i < checks; i++) {
        final user = ml.Geographic(lat: startLat + i * stepLatDeg, lon: 25.0 + _eastOffsetDeg);
        results.add(detector.observe(
          user: user,
          offTrailConfirmed: offTrail,
          crossTrackM: crossTrackM,
          destination: destination,
        ));
        now = now.add(const Duration(seconds: 61));
      }
      return results;
    }

    test('walking a parallel path towards the end raises a check on the 3rd sample', () {
      expect(walk(startLat: 45.010, checks: 3), <bool>[false, false, true]);
      expect(detector.isAwaitingCandidate, isTrue);
    });

    test('walking away from the destination never raises a check', () {
      expect(walk(startLat: 45.030, checks: 6, stepLatDeg: -_stepLatDeg), everyElement(isFalse));
    });

    test('closer than 120 m to the trail never raises a check', () {
      expect(walk(startLat: 45.010, checks: 6, crossTrackM: 110.0), everyElement(isFalse));
    });

    test('not confirmed off-trail never raises a check and clears the samples', () {
      walk(startLat: 45.010, checks: 2);
      expect(walk(startLat: 45.0115, checks: 1, offTrail: false), <bool>[false]);
      expect(walk(startLat: 45.012, checks: 2), <bool>[false, false]);
      expect(walk(startLat: 45.0135, checks: 1), <bool>[true]);
    });

    test('declined → nothing for 15 min, then again after 3 new checks', () {
      expect(walk(startLat: 45.010, checks: 3).last, isTrue);
      detector.declined();
      // 14 checks * 61 s = 14 min 14 s: still snoozed.
      expect(walk(startLat: 45.0122, checks: 14), everyElement(isFalse));
      now = now.add(const Duration(minutes: 1));
      expect(walk(startLat: 45.0230, checks: 3), <bool>[false, false, true]);
    });

    test('accepted → nothing until the user is back on a trail and off again', () {
      expect(walk(startLat: 45.010, checks: 3).last, isTrue);
      detector.accepted();
      expect(walk(startLat: 45.0122, checks: 4), everyElement(isFalse));
      walk(startLat: 45.0151, checks: 1, offTrail: false);
      expect(walk(startLat: 45.0160, checks: 3), <bool>[false, false, true]);
    });

    test('NaN position is ignored', () {
      expect(
        detector.observe(
          user: const ml.Geographic(lat: double.nan, lon: 25.0),
          offTrailConfirmed: true,
          crossTrackM: 400.0,
          destination: destination,
        ),
        isFalse,
      );
    });
  });

  group('DF-3 rule', () {
    test('remaining 4800 m → limit 6000 m (25 %)', () {
      expect(AlternateRouteDetector.isWithinDf3(candidateM: 6000.0, remainingM: 4800.0), isTrue);
      expect(AlternateRouteDetector.isWithinDf3(candidateM: 6001.0, remainingM: 4800.0), isFalse);
    });

    test('remaining 2000 m → limit 3000 m (1000 m floor)', () {
      expect(AlternateRouteDetector.isWithinDf3(candidateM: 3000.0, remainingM: 2000.0), isTrue);
      expect(AlternateRouteDetector.isWithinDf3(candidateM: 3001.0, remainingM: 2000.0), isFalse);
    });

    test('a shorter candidate is always within the rule', () {
      expect(AlternateRouteDetector.isWithinDf3(candidateM: 1500.0, remainingM: 2000.0), isTrue);
    });
  });

  group('evaluateCandidate', () {
    test('builds the offer with extra metres and minutes', () {
      final detector = AlternateRouteDetector(clock: () => DateTime.utc(2026, 11, 22, 10));
      final candidate = _line(startLat: 45.0, lon: 25.1, count: 29, stepLatDeg: 0.0009); // ~2.8 km
      final candidateM = candidate.last.distanceM;
      final candBase = EtaCalculator.fromPoints(candidate).baseSecondsAt(candidateM);
      final offer = detector.evaluateCandidate(
        candidate: candidate,
        remainingPlannedM: 2000.0,
        remainingPlannedBaseSec: 1800.0,
        paceFactor: 1.2,
        destinationName: 'Azuga',
        isCycling: false,
      );
      expect(offer, isNotNull);
      expect(offer!.extraM, closeTo(candidateM - 2000.0, 0.01));
      expect(offer.extraMin, ((candBase - 1800.0) * 1.2 / 60.0).round());
      expect(offer.destinationName, 'Azuga');
      expect(offer.route.length, 29);
    });

    test('a candidate beyond DF-3 gives no offer', () {
      final detector = AlternateRouteDetector(clock: () => DateTime.utc(2026, 11, 22, 10));
      final candidate = _line(startLat: 45.0, lon: 25.1, count: 34, stepLatDeg: 0.0009); // ~3.3 km
      expect(
        detector.evaluateCandidate(
          candidate: candidate,
          remainingPlannedM: 2000.0,
          remainingPlannedBaseSec: 1800.0,
          paceFactor: 1.0,
          destinationName: 'Azuga',
          isCycling: false,
        ),
        isNull,
      );
    });
  });

  group('destinationNameFromTrailName', () {
    test('last part after a spaced hyphen or dash', () {
      expect(destinationNameFromTrailName('Predeal - Cabana Gârbova - Azuga'), 'Azuga');
      expect(destinationNameFromTrailName('Start – Cabana Test — Capăt'), 'Capăt');
      expect(destinationNameFromTrailName('Sat–Vârf'), 'Vârf');
    });

    test('no separator → whole name; hyphenated words are kept', () {
      expect(destinationNameFromTrailName('Vârful Omu'), 'Vârful Omu');
      expect(destinationNameFromTrailName('Valea Cerbului - Babele-Sfinx'), 'Babele-Sfinx');
    });

    test('empty or blank → empty (UI shows the fallback key)', () {
      expect(destinationNameFromTrailName(''), '');
      expect(destinationNameFromTrailName('   '), '');
      expect(destinationNameFromTrailName('A - '), 'A');
    });
  });
}
```

- [ ] **Step 2: run it, expect a compile failure**

Run: `cd app && flutter test test/util/navigation/alternate_route_detector_test.dart`
Expected: FAIL — `Error: Error when reading 'lib/util/navigation/alternate_route_detector.dart': No such file or directory`.

- [ ] **Step 3: implement** `lib/util/navigation/alternate_route_detector.dart`:

```dart
import 'dart:math' as math;

import 'package:maplibre/maplibre.dart' as ml;
import 'package:wanderer/util/navigation/eta_calculator.dart';
import 'package:wanderer/util/navigation/move_or_elapsed_gate.dart';

/// Contract C-8: a Valhalla route on real paths from the user to the end of
/// the planned trail, offered as „Schimbă ruta”.
class RouteSwitchOffer {
  const RouteSwitchOffer({
    required this.route,
    required this.extraM,
    required this.extraMin,
    required this.destinationName,
  });
  final List<NavTrackPoint> route;
  final double extraM; // negative = shorter than the planned remainder
  final int extraMin;
  final String destinationName;
}

/// Offline variant (DF-3): no route can be computed, the app only asks
/// whether to stop the off-trail alerts.
class RouteSwitchOfflineOffer {
  const RouteSwitchOfflineOffer({required this.destinationName});
  final String destinationName;
}

class _Sample {
  const _Sample(this.position, this.distanceToDestM);
  final ml.Geographic position;
  final double distanceToDestM;
}

/// Notices that the user, confirmed off-trail, walks steadily towards the
/// trail's end on another path (T6), and decides whether a candidate route
/// is acceptable (DF-3). Pure logic; the caller fetches the candidate.
class AlternateRouteDetector {
  AlternateRouteDetector({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const double minCrossTrackM = 120.0;
  static const double checkEveryM = 250.0;
  static const Duration checkEvery = Duration(seconds: 60);
  static const int samplesNeeded = 3;
  static const double minShrinkPerCheckM = 20.0;
  static const double minMoveForCourseM = 15.0;
  static const double maxCourseChangeDeg = 35.0;
  static const double minDestinationDistanceM = 50.0;
  static const Duration declineSnooze = Duration(minutes: 15);
  static const Duration retryAfterNoCandidate = Duration(minutes: 5);
  static const double extraRatio = 0.25;
  static const double extraFloorM = 1000.0;

  final DateTime Function() _clock;
  final MoveOrElapsedGate _gate = MoveOrElapsedGate(
    minDistanceMeters: checkEveryM,
    minElapsed: checkEvery,
  );
  final List<_Sample> _samples = <_Sample>[];
  DateTime? _snoozedUntil;
  bool _awaitingCandidate = false;
  bool _stoppedUntilOnTrail = false;

  /// True between a positive [observe] and the caller's answer
  /// ([evaluateCandidate] / [candidateUnavailable]).
  bool get isAwaitingCandidate => _awaitingCandidate;

  /// DF-3: `candidate ≤ remaining + max(25 % × remaining, 1000 m)`.
  static bool isWithinDf3({
    required double candidateM,
    required double remainingM,
  }) {
    if (!candidateM.isFinite || !remainingM.isFinite || candidateM <= 0.0) {
      return false;
    }
    final rem = math.max(0.0, remainingM);
    return candidateM <= rem + math.max(extraRatio * rem, extraFloorM);
  }

  /// Feeds one matched fix. Returns true exactly once when the caller should
  /// fetch a candidate route to [destination].
  bool observe({
    required ml.Geographic user,
    required bool offTrailConfirmed,
    required double crossTrackM,
    required ml.Geographic destination,
  }) {
    if (!_finite(user) || !_finite(destination) || !crossTrackM.isFinite) {
      return false;
    }
    if (!offTrailConfirmed) {
      _stoppedUntilOnTrail = false;
      _clearSamples();
      return false;
    }
    if (_stoppedUntilOnTrail || _awaitingCandidate) return false;
    final now = _clock();
    final snooze = _snoozedUntil;
    if (snooze != null && now.isBefore(snooze)) return false;
    if (crossTrackM < minCrossTrackM) {
      _clearSamples();
      return false;
    }
    if (!_gate.shouldFire(user, now)) return false;
    _gate.record(user, now);

    final distToDest = _distanceM(user, destination);
    if (distToDest < minDestinationDistanceM) {
      _clearSamples();
      return false;
    }
    _samples.add(_Sample(user, distToDest));
    if (_samples.length > samplesNeeded) _samples.removeAt(0);
    if (_samples.length < samplesNeeded || !_isSteadyApproach()) return false;

    _awaitingCandidate = true;
    _clearSamples();
    return true;
  }

  /// Applies DF-3 to [candidate] (the Valhalla route from the user to the
  /// trail's end). Returns the offer, or null (and waits
  /// [retryAfterNoCandidate] before the next check).
  RouteSwitchOffer? evaluateCandidate({
    required List<NavTrackPoint> candidate,
    required double remainingPlannedM,
    required double remainingPlannedBaseSec,
    required double paceFactor,
    required String destinationName,
    required bool isCycling,
  }) {
    _awaitingCandidate = false;
    if (candidate.length < 2) {
      _snoozeRetry();
      return null;
    }
    final candidateM = candidate.last.distanceM - candidate.first.distanceM;
    if (!isWithinDf3(candidateM: candidateM, remainingM: remainingPlannedM)) {
      _snoozeRetry();
      return null;
    }
    final calc = EtaCalculator.fromPoints(candidate, isCycling: isCycling);
    final candBaseSec = calc.baseSecondsAt(candidate.last.distanceM);
    final pace = paceFactor.isFinite && paceFactor > 0.0 ? paceFactor : 1.0;
    final remBase = remainingPlannedBaseSec.isFinite
        ? remainingPlannedBaseSec
        : 0.0;
    final extraSec = (candBaseSec - remBase) * pace;
    return RouteSwitchOffer(
      route: List<NavTrackPoint>.unmodifiable(candidate),
      extraM: candidateM - math.max(0.0, remainingPlannedM),
      extraMin: extraSec.isFinite ? (extraSec / 60.0).round() : 0,
      destinationName: destinationName,
    );
  }

  /// Valhalla returned no route, or the request failed / was offline.
  void candidateUnavailable() {
    _awaitingCandidate = false;
    _snoozeRetry();
  }

  /// „Rămân pe traseu” / „Nu”.
  void declined() => snoozeFor(declineSnooze);

  /// Silences the detector for [duration] (offline „Da”: 30 min).
  void snoozeFor(Duration duration) {
    _awaitingCandidate = false;
    _snoozedUntil = _clock().add(duration);
    _clearSamples();
  }

  /// „Schimbă ruta”: no more checks until the next confirmed off-trail.
  void accepted() {
    _awaitingCandidate = false;
    _stoppedUntilOnTrail = true;
    _clearSamples();
  }

  /// Called by `replaceActiveRoute`: forget everything except a snooze.
  void reset() {
    _awaitingCandidate = false;
    _stoppedUntilOnTrail = false;
    _clearSamples();
  }

  void _snoozeRetry() {
    _snoozedUntil = _clock().add(retryAfterNoCandidate);
    _clearSamples();
  }

  void _clearSamples() {
    _samples.clear();
    _gate.reset();
  }

  bool _isSteadyApproach() {
    for (var i = 1; i < _samples.length; i++) {
      final shrink = _samples[i - 1].distanceToDestM - _samples[i].distanceToDestM;
      if (shrink < minShrinkPerCheckM) return false;
    }
    final courses = <double>[];
    for (var i = 1; i < _samples.length; i++) {
      final a = _samples[i - 1].position;
      final b = _samples[i].position;
      if (_distanceM(a, b) < minMoveForCourseM) return false;
      courses.add(_bearingDeg(a, b));
    }
    for (var i = 1; i < courses.length; i++) {
      var diff = (courses[i] - courses[i - 1]).abs() % 360.0;
      if (diff > 180.0) diff = 360.0 - diff;
      if (diff > maxCourseChangeDeg) return false;
    }
    return true;
  }

  static bool _finite(ml.Geographic g) => g.lat.isFinite && g.lon.isFinite;

  static double _distanceM(ml.Geographic a, ml.Geographic b) =>
      ml.SphericalGreatCircle(a).distanceTo(b);

  static double _bearingDeg(ml.Geographic a, ml.Geographic b) {
    final dy = b.lat - a.lat;
    final dx = (b.lon - a.lon) * math.cos(a.lat * math.pi / 180.0);
    final deg = math.atan2(dx, dy) * 180.0 / math.pi;
    return deg < 0 ? deg + 360.0 : deg;
  }
}

/// „Predeal - Cabana Gârbova - Azuga” → „Azuga”. Splits on a spaced hyphen,
/// en dash or em dash first (so „Babele-Sfinx” stays whole), then on a bare
/// en/em dash. Returns '' when nothing usable is left; the UI then shows
/// `route_switch_destination_fallback`.
String destinationNameFromTrailName(String trailName) {
  final name = trailName.trim();
  if (name.isEmpty) return '';
  String lastNonEmpty(List<String> parts) {
    for (var i = parts.length - 1; i >= 0; i--) {
      final p = parts[i].trim();
      if (p.isNotEmpty) return p;
    }
    return '';
  }

  final spaced = name.split(RegExp(r'\s[-–—]\s?|\s?[–—]\s'));
  if (spaced.length > 1) return lastNonEmpty(spaced);
  final dashed = name.split(RegExp(r'[–—]'));
  if (dashed.length > 1) return lastNonEmpty(dashed);
  return name;
}
```

Note on the regex: `'A - '.trim()` is `'A -'`, which the first pattern splits into `['A', '']` → `'A'`; `'Sat–Vârf'` has no spaces, so the second pattern gives `'Vârf'`.

- [ ] **Step 4: run it, expect a pass**

Run: `cd app && flutter test test/util/navigation/alternate_route_detector_test.dart`
Expected: `All tests passed!`

- [ ] **Step 5: analyze**

Run: `cd app && flutter analyze lib/util/navigation/alternate_route_detector.dart test/util/navigation/alternate_route_detector_test.dart`
Expected: `No issues found!`

**References:** Valhalla route API, `costing_options.pedestrian` (`use_hills`, `walkway_factor`, `max_hiking_difficulty`) — valhalla.github.io/valhalla/api/turn-by-turn/api-reference; DF-3 in the main plan's Decisions.

## Task C2: route to destination in the worker

**Files:** `lib/util/navigation/off_trail_router.dart` (new static method + result types), `lib/services/navigation/nav_terrain_worker_isolate.dart` (new command), new tests `test/util/navigation/valhalla_route_to_point_test.dart` and `test/services/navigation/nav_track_progress_worker_alt_route_test.dart`. The controller side (who calls it, when) is C4.

**Interfaces:**
- `enum ValhallaRouteStatus { ok, offline, none }`
- `class ValhallaRouteToPoint { status, points (List<NavTrackPoint>), valhallaSeconds (int?) }`
- `static Future<ValhallaRouteToPoint> OffTrailRouter.computeValhallaRouteToPoint({required Dio? dio, required Geographic userPos, double? userEleM, required Geographic target, double? targetEleM, required ElevationSampler sampler, String localeCode = 'ro', bool isCycling = false, CancelToken? cancelToken, Future<void> Function(List<Geographic>)? prefetchElevation})`
- `static List<NavTrackPoint> OffTrailRouter.navPointsFromGeos(List<Geographic> geos, {required ElevationSampler sampler, double? startEleM, double? endEleM})`
- Worker: `Future<ValhallaRouteToPoint> NavTerrainWorkerIsolate.computeAltRoute({required Geographic userPos, double? userEleM, required Geographic destination, double? destinationEleM, required String localeCode})`; wire message `[reqId, 'alt_route', userLat, userLon, userEle?, destLat, destLon, destEle?, locale]`; replies `[reqId, 'alt_ok', TransferableTypedData packedPoints(5 doubles each), int? seconds]`, `[reqId, 'alt_offline']`, `[reqId, 'alt_none']`.

**Current code:** costing block, `lib/util/navigation/off_trail_router.dart:806-840`:

```dart
    try {
      final target = localResult.rejoinPoint;
      final costing = isCycling ? 'bicycle' : 'pedestrian';
      final useHills = mode == OffTrailMode.minClimb ? 0.15 : 0.75;
      final costingOptions = isCycling
          ? <String, Object>{
              'use_hills': useHills,
              'bicycle_type': 'Mountain',
            }
          : <String, Object>{
              'use_hills': useHills,
              'walkway_factor': 0.85,
              'max_hiking_difficulty': 3,
            };

      final response = await dio.post<Object?>(
        '/valhalla/route',
        data: <String, Object?>{
          'directions_type': 'none',
          'language': localeCode.toLowerCase().startsWith('ro')
              ? 'ro-RO'
              : 'en-US',
          'locations': <Map<String, double>>[
            <String, double>{'lat': userPos.lat, 'lon': userPos.lon},
            <String, double>{'lat': target.lat, 'lon': target.lon},
          ],
          'costing': costing,
          'costing_options': <String, Object>{costing: costingOptions},
        },
        cancelToken: cancelToken,
        options: Options(
          sendTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 6),
        ),
      );
```

Worker command dispatch, `lib/services/navigation/nav_terrain_worker_isolate.dart:584-602` (`'reroute'`), the main-side reply switch `:119-145`:

```dart
    switch (kind) {
      case 'match_ok':
        completer.complete(_decodeMatchPayload(raw));
      case 'reroute_ok':
        completer.complete(_decodeReroutePayload(raw));
      case 'ack':
      case 'null':
      case 'err':
        completer.complete(null);
    }
```

**Constants:**

| Constant | Value | Why |
|---|---|---|
| `use_hills` | 0.5 | the planned trail is a hiking route; 0.5 is Valhalla's neutral default — the A* modes keep 0.15 / 0.75 |
| `walkway_factor` | 0.85 | same as the existing hybrid reroute: prefer footways slightly |
| `max_hiking_difficulty` | 3 | same as existing (SAC T3, demanding mountain hiking; never T4+ alpine) |
| send / receive timeout | 6 s / 8 s | a whole route to the end is longer than a rejoin leg (5 / 6 s) |
| `_minPointSpacingM` | 0.5 m | drop duplicate vertices (zero-length segments break grade) |
| grade clamp | ±100 % | a 1 m segment with DEM noise must not give ±3000 % |

**Status rules:** `dio == null` or base URL host empty / containing `unconfigured` → `offline`. `DioException` of type `connectionError`, `connectionTimeout`, `sendTimeout`, `receiveTimeout` or `unknown` → `offline`. `cancel`, `badResponse` (Valhalla's 400 „no path”, the proxy's 400/502), `badCertificate`, a body without legs/shape, a polyline that fails to decode or < 2 valid points → `none`.

**Edge cases:** multi-leg trips are concatenated (Valhalla returns one leg per pair of locations; with two locations there is one, but the code doesn't assume it); the first point of each later leg is dropped when it repeats the previous leg's last point; non-finite or out-of-range points from the decoder are dropped; elevation: DEM first, else a straight line between the start and end elevations, so a route never carries NaN.

**Must NOT change:** `computeHybridWithValhalla`, `computeValhallaAccessRoute`, the existing worker commands and their message positions.

- [ ] **Step 1: failing router test** `test/util/navigation/valhalla_route_to_point_test.dart`:

```dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:wanderer/util/geo/polyline.dart';
import 'package:wanderer/util/navigation/off_trail_router.dart';

class _FakeValhallaAdapter implements HttpClientAdapter {
  _FakeValhallaAdapter(this._handler);
  final Future<ResponseBody> Function(RequestOptions options) _handler;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

Dio _dio(_FakeValhallaAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'https://example.invalid/api/v1'))..httpClientAdapter = adapter;

// Synthetic geometry: a 2-leg route north from (45.0, 25.0).
final _legA = <Geographic>[
  for (var i = 0; i <= 10; i++) Geographic(lat: 45.0 + i * 0.0009, lon: 25.0),
];
final _legB = <Geographic>[
  for (var i = 10; i <= 20; i++) Geographic(lat: 45.0 + i * 0.0009, lon: 25.0),
];

void main() {
  const user = Geographic(lat: 45.0, lon: 25.0);
  const target = Geographic(lat: 45.018, lon: 25.0);

  test('ok: concatenates legs, dedupes the joint, fills elevation from start/end', () async {
    final adapter = _FakeValhallaAdapter((_) async => _json({
      'trip': {
        'legs': [
          {'shape': PolylineUtil.encode(_legA, precision: 6)},
          {'shape': PolylineUtil.encode(_legB, precision: 6)},
        ],
        'summary': {'time': 1234.4, 'length': 2.0},
      },
    }));
    final res = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: _dio(adapter),
      userPos: user,
      userEleM: 1000.0,
      target: target,
      targetEleM: 1200.0,
      sampler: (_, _) => null,
    );
    expect(res.status, ValhallaRouteStatus.ok);
    expect(res.points.length, 21);
    expect(res.valhallaSeconds, 1234);
    expect(res.points.first.ele, closeTo(1000.0, 0.01));
    expect(res.points.last.ele, closeTo(1200.0, 0.01));
    expect(res.points.last.distanceM, closeTo(2003.8, 5.0));
    expect(res.points.every((p) => p.ele.isFinite && p.gradePct.isFinite), isTrue);

    final body = adapter.requests.single.data as Map<String, Object?>;
    expect(adapter.requests.single.path, '/valhalla/route');
    expect(body['costing'], 'pedestrian');
    final opts = (body['costing_options'] as Map)['pedestrian'] as Map;
    expect(opts['use_hills'], 0.5);
    expect(opts['max_hiking_difficulty'], 3);
  });

  test('DEM elevation wins over the straight-line fallback', () async {
    final adapter = _FakeValhallaAdapter((_) async => _json({
      'trip': {
        'legs': [
          {'shape': PolylineUtil.encode(_legA, precision: 6)},
        ],
      },
    }));
    final res = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: _dio(adapter),
      userPos: user,
      target: target,
      sampler: (lat, _) => 900.0 + (lat - 45.0) * 10000.0,
    );
    expect(res.status, ValhallaRouteStatus.ok);
    expect(res.points.last.ele, closeTo(990.0, 0.5));
    expect(res.points[5].gradePct, closeTo(9.0 / 100.2 * 100.0, 0.5));
  });

  test('no route (HTTP 400 from Valhalla) → none', () async {
    final adapter = _FakeValhallaAdapter((_) async => _json(
      {'error_code': 442, 'error': 'No path could be found for input', 'status_code': 400},
      status: 400,
    ));
    final res = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: _dio(adapter),
      userPos: user,
      target: target,
      sampler: (_, _) => null,
    );
    expect(res.status, ValhallaRouteStatus.none);
    expect(res.points, isEmpty);
  });

  test('connection error → offline; null dio → offline; unconfigured host → offline', () async {
    final adapter = _FakeValhallaAdapter((o) async => throw DioException.connectionError(
      requestOptions: o,
      reason: 'no network',
    ));
    final res = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: _dio(adapter),
      userPos: user,
      target: target,
      sampler: (_, _) => null,
    );
    expect(res.status, ValhallaRouteStatus.offline);

    final noDio = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: null,
      userPos: user,
      target: target,
      sampler: (_, _) => null,
    );
    expect(noDio.status, ValhallaRouteStatus.offline);

    final unconfigured = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: Dio(BaseOptions(baseUrl: 'https://unconfigured.invalid/api/v1')),
      userPos: user,
      target: target,
      sampler: (_, _) => null,
    );
    expect(unconfigured.status, ValhallaRouteStatus.offline);
  });

  test('truncated polyline → none, never throws', () async {
    final good = PolylineUtil.encode(_legA, precision: 6);
    final adapter = _FakeValhallaAdapter((_) async => _json({
      'trip': {
        'legs': [
          {'shape': good.substring(0, good.length - 3)},
        ],
      },
    }));
    final res = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: _dio(adapter),
      userPos: user,
      target: target,
      sampler: (_, _) => null,
    );
    expect(res.status, anyOf(ValhallaRouteStatus.none, ValhallaRouteStatus.ok));
    expect(res.points.every((p) => p.lat.isFinite && p.lon.isFinite), isTrue);
  });

  test('navPointsFromGeos drops invalid points and duplicates', () {
    final pts = OffTrailRouter.navPointsFromGeos(
      const [
        Geographic(lat: 45.0, lon: 25.0),
        Geographic(lat: 45.0, lon: 25.0),
        Geographic(lat: double.nan, lon: 25.0),
        Geographic(lat: 95.0, lon: 25.0),
        Geographic(lat: 45.001, lon: 25.0),
      ],
      sampler: (_, _) => null,
      startEleM: 1000.0,
      endEleM: 1010.0,
    );
    expect(pts.length, 2);
    expect(pts.last.distanceM, closeTo(111.2, 0.5));
    expect(pts.last.gradePct, closeTo(10.0 / 111.2 * 100.0, 0.2));
  });
}
```

The truncated-polyline case accepts `ok` too: cutting 3 characters can still leave a decodable shorter string; what matters is no throw and no NaN.

- [ ] **Step 2: failing worker test** `test/services/navigation/nav_track_progress_worker_alt_route_test.dart`:

```dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:wanderer/services/navigation/nav_terrain_worker_isolate.dart';
import 'package:wanderer/util/geo/polyline.dart';
import 'package:wanderer/util/navigation/eta_calculator.dart';
import 'package:wanderer/util/navigation/off_trail_router.dart';

List<NavTrackPoint> _trail() => <NavTrackPoint>[
  for (var i = 0; i <= 20; i++)
    NavTrackPoint(lat: 45.0 + i * 0.0009, lon: 25.0, ele: 1000.0, distanceM: i * 100.19, gradePct: 0.0),
];

void main() {
  late Directory cacheDir;

  setUp(() async {
    cacheDir = await Directory.systemTemp.createTemp('alt_route_worker_');
  });

  tearDown(() async {
    if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
  });

  test('no API base URL → offline', () async {
    final worker = await NavTerrainWorkerIsolate.spawn(
      trailPoints: _trail(),
      isCycling: false,
      localeCode: 'ro',
      demTileUrlTemplate: 'https://unconfigured.invalid/{z}/{x}/{y}.webp',
      cacheRootPath: cacheDir.path,
      demArchivePaths: const <String>[],
    );
    addTearDown(worker.dispose);
    final res = await worker.computeAltRoute(
      userPos: const Geographic(lat: 45.005, lon: 25.005),
      destination: const Geographic(lat: 45.018, lon: 25.0),
      destinationEleM: 1000.0,
      localeCode: 'ro',
    );
    expect(res.status, ValhallaRouteStatus.offline);
  });

  test('Valhalla on loopback → ok with packed points', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final shape = PolylineUtil.encode(<Geographic>[
      for (var i = 0; i <= 13; i++) Geographic(lat: 45.005 + i * 0.001, lon: 25.005 - i * 0.000385),
    ], precision: 6);
    server.listen((req) async {
      expect(req.uri.path, '/api/v1/valhalla/route');
      expect(req.headers.value('X-Device-Token'), 'test-token');
      await utf8.decoder.bind(req).join();
      req.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({
          'trip': {
            'legs': [
              {'shape': shape},
            ],
            'summary': {'time': 900, 'length': 1.4},
          },
        }));
      await req.response.close();
    });

    final worker = await NavTerrainWorkerIsolate.spawn(
      trailPoints: _trail(),
      isCycling: false,
      localeCode: 'ro',
      demTileUrlTemplate: 'https://unconfigured.invalid/{z}/{x}/{y}.webp',
      cacheRootPath: cacheDir.path,
      demArchivePaths: const <String>[],
      apiBaseUrl: 'http://127.0.0.1:${server.port}/api/v1',
      deviceToken: 'test-token',
    );
    addTearDown(worker.dispose);
    final res = await worker.computeAltRoute(
      userPos: const Geographic(lat: 45.005, lon: 25.005),
      userEleM: 1100.0,
      destination: const Geographic(lat: 45.018, lon: 25.0),
      destinationEleM: 1000.0,
      localeCode: 'ro',
    );
    expect(res.status, ValhallaRouteStatus.ok);
    expect(res.points.length, 14);
    expect(res.valhallaSeconds, 900);
    expect(res.points.first.ele, closeTo(1100.0, 0.01));
    expect(res.points.last.ele, closeTo(1000.0, 0.01));
  });
}
```

`https://unconfigured.invalid` for DEM tiles makes the DEM prefetch fail fast (same trick as `nav_terrain_worker_isolate_test.dart`), so the elevations come from the start/end fallback.

- [ ] **Step 3: run both, expect compile failures**

Run: `cd app && flutter test test/util/navigation/valhalla_route_to_point_test.dart test/services/navigation/nav_track_progress_worker_alt_route_test.dart`
Expected: FAIL — `Error: Member not found: 'computeValhallaRouteToPoint'` / `Undefined name 'ValhallaRouteStatus'` / `The method 'computeAltRoute' isn't defined for the type 'NavTerrainWorkerIsolate'`.

- [ ] **Step 4: router implementation.** In `lib/util/navigation/off_trail_router.dart`, add above `class OffTrailRouter` (after `typedef ElevationSampler`, `:64`):

```dart
/// Outcome of [OffTrailRouter.computeValhallaRouteToPoint].
enum ValhallaRouteStatus { ok, offline, none }

class ValhallaRouteToPoint {
  const ValhallaRouteToPoint(
    this.status, {
    this.points = const <NavTrackPoint>[],
    this.valhallaSeconds,
  });

  final ValhallaRouteStatus status;

  /// Route from the user to the target with elevation, cumulative distance
  /// (starting at 0) and grade. Empty unless [status] is ok.
  final List<NavTrackPoint> points;

  /// Valhalla's own `trip.summary.time`, informational only.
  final int? valhallaSeconds;
}
```

Inside `class OffTrailRouter`, after `computeValhallaAccessRoute` (ends before `_decodeResponseMap`, `:1058`):

```dart
  static const double _minPointSpacingM = 0.5;

  /// Valhalla pedestrian/bicycle route on real paths from [userPos] to
  /// [target] (G3 C2: the planned trail's end). Never throws.
  static Future<ValhallaRouteToPoint> computeValhallaRouteToPoint({
    required Dio? dio,
    required Geographic userPos,
    double? userEleM,
    required Geographic target,
    double? targetEleM,
    required ElevationSampler sampler,
    String localeCode = 'ro',
    bool isCycling = false,
    CancelToken? cancelToken,
    Future<void> Function(List<Geographic> corridor)? prefetchElevation,
  }) async {
    const offline = ValhallaRouteToPoint(ValhallaRouteStatus.offline);
    const none = ValhallaRouteToPoint(ValhallaRouteStatus.none);
    if (dio == null) return offline;
    final host = Uri.tryParse(dio.options.baseUrl)?.host ?? '';
    if (host.isEmpty || host.contains('unconfigured')) return offline;
    bool usable(Geographic g) =>
        g.lat.isFinite && g.lon.isFinite && g.lat.abs() <= 85.05 && g.lon.abs() <= 180.0;
    if (!usable(userPos) || !usable(target)) return none;

    try {
      final costing = isCycling ? 'bicycle' : 'pedestrian';
      final costingOptions = isCycling
          ? <String, Object>{'use_hills': 0.5, 'bicycle_type': 'Mountain'}
          : <String, Object>{
              'use_hills': 0.5,
              'walkway_factor': 0.85,
              'max_hiking_difficulty': 3,
            };
      final response = await dio.post<Object?>(
        '/valhalla/route',
        data: <String, Object?>{
          'directions_type': 'none',
          'language': localeCode.toLowerCase().startsWith('ro') ? 'ro-RO' : 'en-US',
          'locations': <Map<String, double>>[
            <String, double>{'lat': userPos.lat, 'lon': userPos.lon},
            <String, double>{'lat': target.lat, 'lon': target.lon},
          ],
          'costing': costing,
          'costing_options': <String, Object>{costing: costingOptions},
        },
        cancelToken: cancelToken,
        options: Options(
          sendTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );

      final body = _decodeResponseMap(response.data);
      final trip = body['trip'];
      final legs = trip is Map ? trip['legs'] : null;
      if (legs is! List || legs.isEmpty) return none;
      final geos = <Geographic>[];
      for (final leg in legs) {
        final shape = leg is Map ? leg['shape'] : null;
        if (shape is! String || shape.isEmpty) continue;
        final pts = PolylineUtil.decode(shape, precision: 6);
        for (var i = 0; i < pts.length; i++) {
          if (i == 0 && geos.isNotEmpty) {
            final last = geos.last;
            if (last.lat == pts[0].lat && last.lon == pts[0].lon) continue;
          }
          geos.add(pts[i]);
        }
      }
      if (geos.length < 2) return none;
      if (prefetchElevation != null) {
        try {
          await prefetchElevation(geos);
        } catch (_) {
          // Elevation falls back to the start/end interpolation.
        }
      }
      final points = navPointsFromGeos(
        geos,
        sampler: sampler,
        startEleM: userEleM,
        endEleM: targetEleM,
      );
      if (points.length < 2) return none;
      final summary = trip is Map ? trip['summary'] : null;
      final time = summary is Map ? summary['time'] : null;
      return ValhallaRouteToPoint(
        ValhallaRouteStatus.ok,
        points: points,
        valhallaSeconds: time is num && time.isFinite ? time.round() : null,
      );
    } on DioException catch (e) {
      switch (e.type) {
        case DioExceptionType.connectionError:
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.unknown:
          return offline;
        case DioExceptionType.cancel:
        case DioExceptionType.badResponse:
        case DioExceptionType.badCertificate:
          return none;
      }
    } catch (_) {
      return none;
    }
  }

  /// Turns raw route vertices into [NavTrackPoint]s: drops non-finite /
  /// out-of-range / duplicate vertices, takes elevation from [sampler] and
  /// falls back to a straight line between the start and end elevations.
  static List<NavTrackPoint> navPointsFromGeos(
    List<Geographic> geos, {
    required ElevationSampler sampler,
    double? startEleM,
    double? endEleM,
  }) {
    final clean = <Geographic>[];
    for (final g in geos) {
      if (!g.lat.isFinite || !g.lon.isFinite || g.lat.abs() > 85.05 || g.lon.abs() > 180.0) {
        continue;
      }
      if (clean.isNotEmpty &&
          SphericalGreatCircle(clean.last).distanceTo(g) < _minPointSpacingM) {
        continue;
      }
      clean.add(g);
    }
    if (clean.length < 2) return const <NavTrackPoint>[];

    final cum = List<double>.filled(clean.length, 0.0);
    for (var i = 1; i < clean.length; i++) {
      cum[i] = cum[i - 1] + SphericalGreatCircle(clean[i - 1]).distanceTo(clean[i]);
    }
    final total = cum.last;
    double? finiteEle(double? v) =>
        (v != null && v.isFinite && v >= -500.0 && v <= 9000.0) ? v : null;
    final s = finiteEle(startEleM) ?? finiteEle(sampler(clean.first.lat, clean.first.lon)) ?? 0.0;
    final e = finiteEle(endEleM) ?? finiteEle(sampler(clean.last.lat, clean.last.lon)) ?? s;

    final out = <NavTrackPoint>[];
    var prevEle = s;
    for (var i = 0; i < clean.length; i++) {
      final g = clean[i];
      final double ele;
      if (i == 0 && finiteEle(startEleM) != null) {
        ele = s;
      } else if (i == clean.length - 1 && finiteEle(endEleM) != null) {
        ele = e;
      } else {
        ele = finiteEle(sampler(g.lat, g.lon)) ??
            (s + (e - s) * (total > 0.0 ? cum[i] / total : 0.0));
      }
      final segM = i == 0 ? 0.0 : cum[i] - cum[i - 1];
      final grade = i == 0 ? 0.0 : ((ele - prevEle) / math.max(1.0, segM) * 100.0).clamp(-100.0, 100.0);
      out.add(NavTrackPoint(lat: g.lat, lon: g.lon, ele: ele, distanceM: cum[i], gradePct: grade));
      prevEle = ele;
    }
    return out;
  }
```

In the DEM test the sampler gives 990 m at the last vertex of `_legA` and there is no `targetEleM`, so the last point takes the DEM value (990), as the test expects.

- [ ] **Step 5: worker implementation.** In `lib/services/navigation/nav_terrain_worker_isolate.dart`:

(a) main side, after `computeReroute` (`:211`):

```dart
  /// G3 C2: Valhalla route on real paths from [userPos] to [destination]
  /// (the planned trail's end), elevation from the worker's DEM.
  Future<ValhallaRouteToPoint> computeAltRoute({
    required Geographic userPos,
    double? userEleM,
    required Geographic destination,
    double? destinationEleM,
    required String localeCode,
  }) async {
    if (_disposed) return const ValhallaRouteToPoint(ValhallaRouteStatus.offline);
    final reqId = _nextReqId++;
    final completer = Completer<Object?>();
    _pending[reqId] = completer;
    _workerPort.send(<Object?>[
      reqId,
      'alt_route',
      userPos.lat,
      userPos.lon,
      userEleM,
      destination.lat,
      destination.lon,
      destinationEleM,
      localeCode,
    ]);
    final res = await completer.future;
    return res is ValhallaRouteToPoint
        ? res
        : const ValhallaRouteToPoint(ValhallaRouteStatus.none);
  }

  static List<NavTrackPoint> _unpackNavPoints(TransferableTypedData data) {
    final flat = data.materialize().asFloat64List();
    return <NavTrackPoint>[
      for (var i = 0; i + 4 < flat.length; i += 5)
        NavTrackPoint(
          lat: flat[i],
          lon: flat[i + 1],
          ele: flat[i + 2],
          distanceM: flat[i + 3],
          gradePct: flat[i + 4],
        ),
    ];
  }
```

(b) main side reply switch (`:135-144`) becomes:

```dart
    switch (kind) {
      case 'match_ok':
        completer.complete(_decodeMatchPayload(raw));
      case 'reroute_ok':
        completer.complete(_decodeReroutePayload(raw));
      case 'alt_ok':
        completer.complete(
          ValhallaRouteToPoint(
            ValhallaRouteStatus.ok,
            points: _unpackNavPoints(raw[2] as TransferableTypedData),
            valhallaSeconds: raw[3] as int?,
          ),
        );
      case 'alt_offline':
        completer.complete(const ValhallaRouteToPoint(ValhallaRouteStatus.offline));
      case 'alt_none':
        completer.complete(const ValhallaRouteToPoint(ValhallaRouteStatus.none));
      case 'ack':
      case 'null':
      case 'err':
        completer.complete(null);
    }
```

(c) worker side, in `port.listen`, right before `if (cmd == 'reroute') {` (`:584`):

```dart
      if (cmd == 'alt_route') {
        final userPos = Geographic(lat: raw[2] as double, lon: raw[3] as double);
        final dest = Geographic(lat: raw[5] as double, lon: raw[6] as double);
        final res = await OffTrailRouter.computeValhallaRouteToPoint(
          dio: valhallaDio,
          userPos: userPos,
          userEleM: raw[4] as double?,
          target: dest,
          targetEleM: raw[7] as double?,
          sampler: demGrid.sampleElevation,
          localeCode: raw[8] as String,
          isCycling: init.isCycling,
          prefetchElevation: demGrid.prefetchCorridor,
        );
        switch (res.status) {
          case ValhallaRouteStatus.ok:
            final packed = Float64List(res.points.length * 5);
            for (var i = 0; i < res.points.length; i++) {
              final p = res.points[i];
              final b = i * 5;
              packed[b] = p.lat;
              packed[b + 1] = p.lon;
              packed[b + 2] = p.ele;
              packed[b + 3] = p.distanceM;
              packed[b + 4] = p.gradePct;
            }
            out.send(<Object?>[
              reqId,
              'alt_ok',
              TransferableTypedData.fromList(<TypedData>[packed]),
              res.valhallaSeconds,
            ]);
          case ValhallaRouteStatus.offline:
            out.send(<Object?>[reqId, 'alt_offline']);
          case ValhallaRouteStatus.none:
            out.send(<Object?>[reqId, 'alt_none']);
        }
        return;
      }
```

The `'alt_route'` request is not tied to the reroute generation and is not cancelled by `'cancel_reroute'`: it is rare (≤ 1 per 5 min) and C4 drops stale replies by its own sequence number.

- [ ] **Step 6: run both tests, expect a pass**

Run: `cd app && flutter test test/util/navigation/valhalla_route_to_point_test.dart test/services/navigation/nav_track_progress_worker_alt_route_test.dart test/services/navigation/nav_terrain_worker_isolate_test.dart`
Expected: `All tests passed!` (the last file proves the existing commands still work).

- [ ] **Step 7: analyze**

Run: `cd app && flutter analyze lib/util/navigation/off_trail_router.dart lib/services/navigation/nav_terrain_worker_isolate.dart test/util/navigation/valhalla_route_to_point_test.dart test/services/navigation/nav_track_progress_worker_alt_route_test.dart`
Expected: `No issues found!`

**References:** Valhalla `/route` request/response (`trip.legs[].shape` is a precision-6 encoded polyline, `trip.summary.time` in seconds, error JSON with `error_code`) — valhalla.github.io/valhalla/api/turn-by-turn/api-reference; Dio `DioExceptionType` — pub.dev/documentation/dio/latest/dio/DioExceptionType.html; `TransferableTypedData` — api.dart.dev (dart:isolate).

## Task C3: replace the active route

**Files:** `lib/services/navigation/nav_track_progress_controller.dart`, `lib/services/navigation/nav_session_persistence.dart` (override file store), `lib/services/navigation/nav_map_sources_controller.dart` (faded trail + new line); new test `test/services/navigation/nav_track_progress_replace_route_test.dart`.

**Interfaces (contract C-8, produced here):**

```dart
enum RouteReplaceReason { alternatePath, switchTrail, restore }

Future<void> replaceActiveRoute(
  List<NavTrackPoint> route, {
  required RouteReplaceReason reason,
  String? newTrailId,
  String? newTrailName,
});
```

Extra public members (G3-internal, also usable by G6):
- `bool get activeRouteReplaced` — true after any replace (also restore).
- `ValueListenable<List<NavTrackPoint>?> get activeRouteOverride` — null while the GPX route is active; the map (Integration) listens to it.
- `String? get activeTrailId`, `String? get activeTrailName` — the GPX trail, or the `switchTrail` one.
- `@visibleForTesting Future<void>? get pendingRestore`.
- New optional constructor parameter `Future<String> Function()? resolveDocumentsDirPath` (tests pass a temp dir; production uses `getApplicationDocumentsDirectory()`).
- `nav_session_persistence.dart`: `class ActiveRouteOverride`, `class ActiveRouteOverrideStore`, new optional `void Function()? clearRouteOverride` on `NavSessionPersistence`.
- `nav_map_sources_controller.dart`: `Future<void> setActiveRouteOverride(List<NavTrackPoint>? route)`, `static String activeRouteGeoJson(List<NavTrackPoint>? route)`, layer/source id constants.

**How `replaceActiveRoute` avoids the early returns:** it never calls `initTrackMatcher` / `initTrailNavigation`. It assigns `_trackMatcher`, `_etaCalculator`, `_paceCoaster`, `_navTrackPoints` directly, and sets `_routeReplaced = true`, which makes a later `initTrailNavigation` (called again on every style reload, `navigation_screen.dart:3153`) return before it could put the GPX route back. The guards at `:220` and `:238` stay for the GPX path.

**What it rebuilds / resets (complete list):**

| Field | New value |
|---|---|
| `_navTrackPoints` | sanitized `route` (C7 `NavSessionValidator.sanitizeRoute`) |
| `_trackMatcher` | new `TrackPositionMatcher` on the route's geometry + `distanceM` |
| `_etaCalculator` | `EtaCalculator.fromPoints(route, isCycling: _isCyclingNav)` (pace factor restarts at 1.0, see Open questions) |
| `_paceCoaster` | new `GpsPaceCoaster(route, isCycling: _isCyclingNav)` |
| `_offTrailAlertGate` | new `OffTrailAlertGate()` (field becomes non-final) |
| off-trail state | `clearOffTrailState()` (cancels Valhalla, bumps `_rerouteGeneration`, clears candidates, `_rerouteGate.reset()`, pushes empty sources) |
| `_terrainWorker` | old one disposed; a new one spawned on the route (same params as today) unless `spawnWorker: false` was passed to `initTrailNavigation` |
| `_matchFixSeq` / `_latestAppliedMatchSeq` | `_latestAppliedMatchSeq = ++_matchFixSeq` so replies still in flight from the old worker are dropped (`seq < _latestAppliedMatchSeq`, `:435`) |
| `_lastCrossTrackM`, `_lastSide` | 0, `OffTrailSide.unknown` |
| `_lastMatchedAlongTrackM` | 0 (alternatePath / switchTrail: the route starts at the user); restore: projection of the current position on the route |
| `_alongAtLastOwnFix` (C6) | null |
| `_liveTrackMeters` | null, and kept null afterwards (the elevation chart's x-axis is the GPX; a value from another route would put the marker in the wrong place) |
| `_farPreviewDistanceM`, `_showingAccessRoute` | null, false |
| `_etaNotifier` | `calc.compute(along, now: _clock())` |
| solar forecast | `updateSolarForecast()` |
| `_activeRouteOverride` | the new route |
| `_routeReplaced`, `_routeGeneration` | true, `+1` |
| `_trailId`, `_trailName` | `newTrailId` / `newTrailName` for `switchTrail` |

Kept unchanged: breadcrumb (owned by the navigation provider), stats, recording, group / `_lastCoLocatedPeerIds`, `_gpsSignalState`, `_effectiveGpsAccuracy`, the user's off-trail mode preference (`_offTrailMode`, `_selectedReturnChoice`), `_offTrailSheetOpen`, the coaster timer, `demGrid` and its archives.

**Current code:** `lib/services/navigation/nav_track_progress_controller.dart:229-303` (`initTrailNavigation`; the full new version is in Step 4 (e), the lines that matter here):

```dart
  void initTrailNavigation(
    Trail trail, {
    required bool isCycling,
    required List<String> localDemArchives,
    bool spawnWorker = true,
  }) {
    final gpx = trail.expand?.gpx;
    if (gpx == null) return;
    initTrackMatcher(gpx);
    if (_etaCalculator != null) return;
    ...
    demGrid.setDemArchivePaths(localDemArchives);
    if (!spawnWorker) return;

    final corridorGeos = navPoints
        .map((p) => p.geographic)
        .toList(growable: false);

    unawaited(() async {
      final supportDirPath = _resolveSupportDirPath != null
          ? await _resolveSupportDirPath()
          : (await getApplicationSupportDirectory()).path;
      ...
      _terrainWorker = worker;
      await worker.prefetchCorridor(corridorGeos);
      if (_isActive()) {
        updateSolarForecast();
      }
    }());
  }
```

`:165`: `final OffTrailAlertGate _offTrailAlertGate = OffTrailAlertGate();`

`lib/services/navigation/nav_map_sources_controller.dart:327-340`:

```dart
  void beginStyleLoad(ml.StyleController style) {
    _loadedStyle = style;
    _trailLayerAdded = false;
  }

  Future<void> addTrailOutline(ml.StyleController style) async {
    if (_trailLayerAdded) return;
    final trail = _currentTrail();
    if (trail?.expand?.gpx == null) return;
    _trailLayerAdded = true;
    await _trailLayer.add(style, trail!);
  }
```

`lib/services/navigation/nav_session_persistence.dart:265-269`:

```dart
  void clear() {
    _clearSession();
    _slab?.clear();
  }
```

**Constants:**

| Constant | Value | Why |
|---|---|---|
| `ActiveRouteOverrideStore.fileName` | `active_route_override.json` | contract C-8 |
| `ActiveRouteOverride.maxPoints` | 20 000 | a 100 km Valhalla route has < 10 000 vertices; more means a corrupt file |
| `ActiveRouteOverride.maxJumpM` | 5 000 m | two consecutive vertices 5 km apart are corrupt |
| faded trail opacity | 0.4 (route) / 0.36 (casing = 0.9 × 0.4) | main plan: original faded to 40 % |
| new line | `#3549bb`, width 4.5, white casing 7 @ 0.9 | same colour as the trail (it IS the route now), 0.5 px wider so it reads as the active one |

**Edge cases:** `route` with < 2 valid points → nothing changes, one `bad_session` line. Called while the controller is not active → no-op. Called twice quickly → the second wins; the worker spawn guard (`_workerSpawnGeneration`) disposes the first worker if it finishes spawning late. The documents directory is unavailable (tests without a resolver, a platform error) → the replace still happens, only the file is skipped. Restore finds a file from a cleared session → ignored (process-wide cleared flag, see Contract notes). Map style reload → `beginStyleLoad` resets the layer flags, and `addTrailOutline` re-applies the fade and the new line.

**Must NOT change:** the GPX path through `initTrackMatcher` / `initTrailNavigation` when no replace happened (same points, same order of calls, same worker parameters); `TrailLayer`; the breadcrumb and off-trail layer ids.

- [ ] **Step 1: failing test** `test/services/navigation/nav_track_progress_replace_route_test.dart`:

```dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:wanderer/models/trail.dart';
import 'package:wanderer/services/navigation/nav_map_sources_controller.dart';
import 'package:wanderer/services/navigation/nav_session_persistence.dart';
import 'package:wanderer/services/navigation/nav_track_progress_controller.dart';
import 'package:wanderer/util/navigation/dem_tile_grid.dart';
import 'package:wanderer/util/navigation/eta_calculator.dart';

geo.Position _pos(double lat, double lon, DateTime t) => geo.Position(
  latitude: lat,
  longitude: lon,
  timestamp: t,
  accuracy: 5.0,
  altitude: 1000.0,
  altitudeAccuracy: 3.0,
  heading: 0.0,
  headingAccuracy: 5.0,
  speed: 1.4,
  speedAccuracy: 0.3,
);

Trail _gpxTrail() {
  final gpx = Gpx()
    ..trks = <Trk>[
      Trk(trksegs: <Trkseg>[
        Trkseg(trkpts: <Wpt>[
          for (var i = 0; i <= 10; i++) Wpt(lat: 45.0 + i * 0.0009, lon: 25.0, ele: 1000.0 + i),
        ]),
      ]),
    ];
  return Trail.empty().copyWith(
    id: 'trail-a',
    name: 'Start - Cabana Test - Capăt',
    expand: TrailExpand(gpx: gpx),
  );
}

List<NavTrackPoint> _route({double lon = 25.01, int count = 11}) {
  final out = <NavTrackPoint>[];
  var d = 0.0;
  for (var i = 0; i < count; i++) {
    final g = ml.Geographic(lat: 45.0 + i * 0.0009, lon: lon);
    if (i > 0) d += ml.SphericalGreatCircle(out.last.geographic).distanceTo(g);
    out.add(NavTrackPoint(lat: g.lat, lon: g.lon, ele: 1100.0, distanceM: d, gradePct: 0.0));
  }
  return out;
}

void main() {
  late Directory docs;
  late DateTime now;
  ml.Geographic? position;

  NavTrackProgressController build() => NavTrackProgressController(
    isRecording: false,
    demGrid: DemTileGrid(),
    isActive: () => true,
    isFrozen: () => false,
    isOnline: () => false,
    isLiveConfigured: () => false,
    localeCode: () => 'ro',
    userAltitudeM: () => 1000.0,
    currentGeoFix: () => position,
    lastInterpolatedPosition: () => null,
    onAnimateMarkerTo: (_, _, _) {},
    onPushOffTrailSource: (_) {},
    onPushOffTrailGeoJson: (_) {},
    onOffTrailAlert: (_, _) {},
    resolveDocumentsDirPath: () async => docs.path,
    clock: () => now,
  );

  Future<NavTrackProgressController> started() async {
    final c = build();
    c.initTrailNavigation(_gpxTrail(), isCycling: false, localDemArchives: const <String>[], spawnWorker: false);
    await c.pendingRestore;
    return c;
  }

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('route_override_');
    now = DateTime.utc(2026, 11, 22, 10);
    position = null;
    ActiveRouteOverrideStore.debugResetProcessState();
  });

  tearDown(() async {
    if (await docs.exists()) await docs.delete(recursive: true);
  });

  test('replaceActiveRoute rebuilds matcher, ETA and coaster and keeps the chart marker off', () async {
    final c = await started();
    addTearDown(c.dispose);
    final oldMatcher = c.trackMatcher;
    expect(c.navTrackPoints.length, 11);
    expect(c.activeRouteReplaced, isFalse);

    final route = _route();
    await c.replaceActiveRoute(route, reason: RouteReplaceReason.alternatePath);

    expect(c.activeRouteReplaced, isTrue);
    expect(c.navTrackPoints.first.lon, closeTo(25.01, 1e-9));
    expect(identical(c.trackMatcher, oldMatcher), isFalse);
    expect(c.etaCalculator!.totalDistanceM, closeTo(route.last.distanceM, 0.01));
    expect(c.activeRouteOverride.value!.length, 11);
    expect(c.liveTrackMeters.value, isNull);
    expect(c.offTrailListenable.value, isNull);
    expect(c.isOffTrailAlerting, isFalse);

    // A fix on the NEW route is on-trail and advances along it.
    now = now.add(const Duration(seconds: 5));
    final fix = const ml.Geographic(lat: 45.0045, lon: 25.01);
    c.handleNavMatchFix(_pos(fix.lat, fix.lon, now), fix, effectiveAccuracy: 5.0, nowMs: now.millisecondsSinceEpoch);
    expect(c.lastMatchedAlongTrackM, closeTo(500.9, 30.0));
    expect(c.lastCrossTrackMeters, lessThan(10.0));
    expect(c.liveTrackMeters.value, isNull);

    // A later style reload must not put the GPX route back.
    c.initTrailNavigation(_gpxTrail(), isCycling: false, localDemArchives: const <String>[], spawnWorker: false);
    expect(c.navTrackPoints.first.lon, closeTo(25.01, 1e-9));

    final file = File('${docs.path}/${ActiveRouteOverrideStore.fileName}');
    expect(file.existsSync(), isTrue);
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(json['reason'], 'alternatePath');
    expect((json['points'] as List).length, 11);
  });

  test('a resumed controller restores the saved route', () async {
    final first = await started();
    await first.replaceActiveRoute(_route(), reason: RouteReplaceReason.alternatePath);
    first.dispose();

    position = const ml.Geographic(lat: 45.0045, lon: 25.01);
    final second = await started();
    addTearDown(second.dispose);
    expect(second.activeRouteReplaced, isTrue);
    expect(second.navTrackPoints.first.lon, closeTo(25.01, 1e-9));
    expect(second.lastMatchedAlongTrackM, closeTo(500.9, 30.0));
  });

  test('switchTrail stores and restores the new trail id and name', () async {
    final first = await started();
    await first.replaceActiveRoute(
      _route(),
      reason: RouteReplaceReason.switchTrail,
      newTrailId: 'trail-b',
      newTrailName: 'Alt - Final',
    );
    expect(first.activeTrailId, 'trail-b');
    first.dispose();

    final second = await started();
    addTearDown(second.dispose);
    expect(second.activeTrailId, 'trail-b');
    expect(second.activeTrailName, 'Alt - Final');
  });

  test('a cleared session never restores (fresh navigation in the same process)', () async {
    final first = await started();
    await first.replaceActiveRoute(_route(), reason: RouteReplaceReason.alternatePath);
    first.dispose();

    var rowCleared = false;
    NavSessionPersistence(
      isRecording: false,
      trailId: 'trail-a',
      recordingCosting: null,
      sessionNavJson: null,
      saveSession: (_) => 1,
      clearSession: () => rowCleared = true,
      clearRouteOverride: () => ActiveRouteOverrideStore.markClearedAndDelete(docs.path),
    ).clear();
    expect(rowCleared, isTrue);

    final second = await started();
    addTearDown(second.dispose);
    expect(second.activeRouteReplaced, isFalse);
    expect(second.navTrackPoints.first.lon, closeTo(25.0, 1e-9));
    await ActiveRouteOverrideStore.debugPendingDelete;
    expect(File('${docs.path}/${ActiveRouteOverrideStore.fileName}').existsSync(), isFalse);
  });

  test('a route without 2 valid points changes nothing', () async {
    final c = await started();
    addTearDown(c.dispose);
    await c.replaceActiveRoute(
      const <NavTrackPoint>[
        NavTrackPoint(lat: double.nan, lon: 25.0, ele: 0, distanceM: 0, gradePct: 0),
        NavTrackPoint(lat: 45.0, lon: double.infinity, ele: 0, distanceM: 1, gradePct: 0),
      ],
      reason: RouteReplaceReason.alternatePath,
    );
    expect(c.activeRouteReplaced, isFalse);
    expect(c.navTrackPoints.length, 11);
  });

  test('activeRouteGeoJson writes [lon, lat] and an empty collection for null', () {
    final geo = jsonDecode(NavMapSourcesController.activeRouteGeoJson(_route(count: 2))) as Map<String, dynamic>;
    final coords = ((geo['features'] as List).single as Map)['geometry']['coordinates'] as List;
    expect(coords.first, <double>[25.01, 45.0]);
    final empty = jsonDecode(NavMapSourcesController.activeRouteGeoJson(null)) as Map<String, dynamic>;
    expect(empty['features'], isEmpty);
  });
}
```

`_gpxTrail` has 11 points, so `extractNavTrackPoints` yields 11 (it keeps every GPX point); if that helper ever thins points, use `greaterThanOrEqualTo(2)` in the two `length, 11` checks on the GPX route.

- [ ] **Step 2: run it, expect compile failures**

Run: `cd app && flutter test test/services/navigation/nav_track_progress_replace_route_test.dart`
Expected: FAIL — `No named parameter with the name 'resolveDocumentsDirPath'`, `The getter 'pendingRestore' isn't defined`, `Undefined name 'RouteReplaceReason'`, `Undefined name 'ActiveRouteOverrideStore'`.

- [ ] **Step 3: persistence part.** In `lib/services/navigation/nav_session_persistence.dart` add imports `dart:io`, `package:flutter/foundation.dart' show visibleForTesting`, `package:path_provider/path_provider.dart`, `package:wanderer/util/navigation/eta_calculator.dart'`, and append:

```dart
/// Saved replacement route (contract C-8, `active_route_override.json`).
class ActiveRouteOverride {
  const ActiveRouteOverride({
    required this.reason,
    required this.points,
    this.trailId,
    this.trailName,
  });

  static const int maxPoints = 20000;
  static const double maxJumpM = 5000.0;

  /// `RouteReplaceReason.name` of the controller ('alternatePath' or 'switchTrail').
  final String reason;
  final List<NavTrackPoint> points;
  final String? trailId;
  final String? trailName;

  Map<String, Object?> toJson() => <String, Object?>{
    'reason': reason,
    if (trailId != null) 'trailId': trailId,
    if (trailName != null) 'trailName': trailName,
    'points': <List<double>>[
      for (final p in points) <double>[p.lat, p.lon, p.ele],
    ],
  };

  /// Null when anything is missing, of the wrong type, out of range or
  /// implausible. Distances and grades are recomputed.
  static ActiveRouteOverride? fromJson(Object? json) {
    if (json is! Map) return null;
    final reason = json['reason'];
    final rawPoints = json['points'];
    if (reason is! String || rawPoints is! List) return null;
    if (rawPoints.length < 2 || rawPoints.length > maxPoints) return null;
    final trailId = json['trailId'];
    final trailName = json['trailName'];
    final pts = <NavTrackPoint>[];
    for (final raw in rawPoints) {
      if (raw is! List || raw.length < 2) return null;
      final lat = raw[0];
      final lon = raw[1];
      final ele = raw.length > 2 ? raw[2] : null;
      if (lat is! num || lon is! num) return null;
      if (!NavSessionValidator.isValidLatLon(lat.toDouble(), lon.toDouble())) return null;
      pts.add(NavTrackPoint(
        lat: lat.toDouble(),
        lon: lon.toDouble(),
        ele: ele is num ? ele.toDouble() : double.nan,
        distanceM: 0.0,
        gradePct: 0.0,
      ));
    }
    for (var i = 1; i < pts.length; i++) {
      if (ml.SphericalGreatCircle(pts[i - 1].geographic).distanceTo(pts[i].geographic) > maxJumpM) {
        return null;
      }
    }
    final clean = NavSessionValidator.sanitizeRoute(pts);
    if (clean.length < 2) return null;
    return ActiveRouteOverride(
      reason: reason,
      points: clean,
      trailId: trailId is String ? trailId : null,
      trailName: trailName is String ? trailName : null,
    );
  }
}

/// Reads/writes [ActiveRouteOverride] next to the session (documents dir).
class ActiveRouteOverrideStore {
  ActiveRouteOverrideStore({required this.directoryPath});

  static const String fileName = 'active_route_override.json';

  /// Set by every clear (a fresh session starts with `NavSessionPersistence.clear()`),
  /// reset by the next save: a load in the same process never returns a
  /// route from a session that has since been cleared.
  static bool _clearedSinceLastSave = false;
  static Future<void>? _pendingDelete;

  final String directoryPath;

  File get _file => File('$directoryPath${Platform.pathSeparator}$fileName');

  @visibleForTesting
  static void debugResetProcessState() {
    _clearedSinceLastSave = false;
    _pendingDelete = null;
  }

  @visibleForTesting
  static Future<void>? get debugPendingDelete => _pendingDelete;

  Future<void> save(ActiveRouteOverride value) async {
    final pending = _pendingDelete;
    if (pending != null) await pending;
    _clearedSinceLastSave = false;
    try {
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(jsonEncode(value.toJson()), flush: true);
      await tmp.rename(_file.path);
    } catch (e) {
      navSessionIssueSink('bad_session', 'route override save failed', <String, Object?>{'error': '$e'});
    }
  }

  Future<ActiveRouteOverride?> load() async {
    if (_clearedSinceLastSave) return null;
    try {
      if (!await _file.exists()) return null;
      final text = await _file.readAsString();
      final parsed = ActiveRouteOverride.fromJson(jsonDecode(text));
      if (parsed == null) {
        await _deleteQuietly();
        navSessionIssueSink('bad_session', 'route override invalid, deleted', <String, Object?>{'bytes': text.length});
      }
      return _clearedSinceLastSave ? null : parsed;
    } catch (e) {
      await _deleteQuietly();
      navSessionIssueSink('bad_session', 'route override unreadable, deleted', <String, Object?>{'error': '$e'});
      return null;
    }
  }

  Future<void> clear() {
    _clearedSinceLastSave = true;
    final f = _deleteQuietly();
    _pendingDelete = f;
    return f;
  }

  /// Sync entry point for [NavSessionPersistence.clear]: marks cleared now,
  /// deletes in the background.
  static void markClearedAndDelete(String directoryPath) {
    unawaited(ActiveRouteOverrideStore(directoryPath: directoryPath).clear());
  }

  /// Production [NavSessionPersistence.clearRouteOverride].
  static void clearDocumentsInBackground() {
    _clearedSinceLastSave = true;
    final f = () async {
      try {
        final dir = await getApplicationDocumentsDirectory();
        await ActiveRouteOverrideStore(directoryPath: dir.path)._deleteQuietly();
      } catch (_) {}
    }();
    _pendingDelete = f;
    unawaited(f);
  }

  Future<void> _deleteQuietly() async {
    for (final f in <File>[_file, File('${_file.path}.tmp')]) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }
}
```

`NavSessionPersistence` changes (constructor, `forStore`, `clear`):

```dart
  NavSessionPersistence({
    required this.isRecording,
    required this.trailId,
    required this.recordingCosting,
    required this.sessionNavJson,
    required int Function(ActiveNavigationEntity entity) saveSession,
    required void Function() clearSession,
    int initialObxId = 0,
    BreadcrumbSlabStore? slab,
    DateTime Function()? clock,
    void Function()? clearRouteOverride,
  }) : _saveSession = saveSession,
       _clearSession = clearSession,
       _activeRowObxId = initialObxId,
       _slab = slab,
       _clock = clock ?? DateTime.now,
       _clearRouteOverride = clearRouteOverride;
```

In `forStore` add `clearRouteOverride: ActiveRouteOverrideStore.clearDocumentsInBackground,` to the returned constructor call; add the field `final void Function()? _clearRouteOverride;`; `clear()` becomes:

```dart
  void clear() {
    _clearSession();
    _slab?.clear();
    _clearRouteOverride?.call();
  }
```

- [ ] **Step 4: controller part.** In `nav_track_progress_controller.dart`:

(a) imports: add `package:flutter/foundation.dart' show ValueListenable, ValueNotifier, visibleForTesting;` (replace the existing `show` list) and `package:wanderer/services/navigation/nav_session_persistence.dart'`.

(b) above `class NavTrackProgressController`:

```dart
/// Contract C-8.
enum RouteReplaceReason { alternatePath, switchTrail, restore }
```

(c) constructor: add the parameter `Future<String> Function()? resolveDocumentsDirPath,` after `resolveDio`, the initializer `_resolveDocumentsDirPath = resolveDocumentsDirPath,` and the field `final Future<String> Function()? _resolveDocumentsDirPath;`.

(d) `:165` becomes `OffTrailAlertGate _offTrailAlertGate = OffTrailAlertGate();` and add fields after `_latestAppliedMatchSeq` (`:187`):

```dart
  bool _isCyclingNav = false;
  List<String> _localDemArchives = const <String>[];
  bool _spawnWorkerEnabled = true;
  bool _routeReplaced = false;
  int _routeGeneration = 0;
  int _workerSpawnGeneration = 0;
  String? _trailId;
  String? _trailName;
  Future<void>? _restoreFuture;
  final ValueNotifier<List<NavTrackPoint>?> _activeRouteOverride =
      ValueNotifier<List<NavTrackPoint>?>(null);

  bool get activeRouteReplaced => _routeReplaced;
  ValueListenable<List<NavTrackPoint>?> get activeRouteOverride => _activeRouteOverride;
  String? get activeTrailId => _trailId;
  String? get activeTrailName => _trailName;
  @visibleForTesting
  Future<void>? get pendingRestore => _restoreFuture;
```

(e) `initTrailNavigation` (`:229-303`) becomes:

```dart
  void initTrailNavigation(
    Trail trail, {
    required bool isCycling,
    required List<String> localDemArchives,
    bool spawnWorker = true,
  }) {
    _isCyclingNav = isCycling;
    _localDemArchives = List<String>.from(localDemArchives);
    _spawnWorkerEnabled = spawnWorker;
    _trailId ??= trail.id;
    _trailName ??= trail.name;
    if (_routeReplaced) return;

    final gpx = trail.expand?.gpx;
    if (gpx == null) return;
    initTrackMatcher(gpx);
    if (_etaCalculator != null) return;

    final navPoints = extractNavTrackPoints(gpx);
    if (navPoints.length < 2) return;
    _navTrackPoints = navPoints;

    _trackMatcher ??= TrackPositionMatcher(
      shape: navPoints.map((p) => p.geographic).toList(growable: false),
      cumulativeMeters: navPoints
          .map((p) => p.distanceM)
          .toList(growable: false),
    );

    final calc = EtaCalculator.fromPoints(navPoints, isCycling: isCycling);
    _etaCalculator = calc;
    _paceCoaster = GpsPaceCoaster(navPoints, isCycling: isCycling);
    _etaNotifier.value = calc.compute(0.0);
    updateSolarForecast();

    demGrid.setDemArchivePaths(localDemArchives);
    _restoreFuture = _restoreOverrideThenSpawn(navPoints);
  }

  /// Resumed session with a saved replacement → restore it; otherwise spawn
  /// the worker on the GPX route exactly as before.
  Future<void> _restoreOverrideThenSpawn(List<NavTrackPoint> gpxPoints) async {
    ActiveRouteOverride? saved;
    try {
      saved = await (await _overrideStore())?.load();
    } catch (_) {
      saved = null;
    }
    if (!_isActive() || _routeReplaced) return;
    if (saved != null) {
      final isSwitch = saved.reason == RouteReplaceReason.switchTrail.name;
      await replaceActiveRoute(
        saved.points,
        reason: RouteReplaceReason.restore,
        newTrailId: isSwitch ? saved.trailId : null,
        newTrailName: isSwitch ? saved.trailName : null,
      );
      return;
    }
    if (_spawnWorkerEnabled) _spawnWorker(gpxPoints);
  }

  Future<ActiveRouteOverrideStore?> _overrideStore() async {
    try {
      final path = _resolveDocumentsDirPath != null
          ? await _resolveDocumentsDirPath()
          : (await getApplicationDocumentsDirectory()).path;
      return ActiveRouteOverrideStore(directoryPath: path);
    } catch (_) {
      return null;
    }
  }

  /// The worker spawn, extracted unchanged from the old initTrailNavigation,
  /// plus a generation guard so a replaced route never gets an old worker.
  void _spawnWorker(List<NavTrackPoint> navPoints) {
    final myGen = ++_workerSpawnGeneration;
    final corridorGeos = navPoints
        .map((p) => p.geographic)
        .toList(growable: false);

    unawaited(() async {
      final supportDirPath = _resolveSupportDirPath != null
          ? await _resolveSupportDirPath()
          : (await getApplicationSupportDirectory()).path;
      final token = _resolveDeviceToken != null
          ? await _resolveDeviceToken()
          : '';
      if (!_isActive() || myGen != _workerSpawnGeneration) return;
      final apiUrl = _resolveApiBaseUrl?.call();
      final worker = await NavTerrainWorkerIsolate.spawn(
        trailPoints: navPoints,
        isCycling: _isCyclingNav,
        localeCode: _localeCode(),
        demTileUrlTemplate: demGrid.tileUrlTemplate,
        cacheRootPath: supportDirPath,
        demArchivePaths: _localDemArchives,
        apiBaseUrl: (apiUrl == null || apiUrl.contains('unconfigured'))
            ? null
            : apiUrl,
        deviceToken: token,
        onHybridRerouteReady: (hybrid) {
          if (!_isActive() ||
              hybrid.generation != _rerouteGeneration ||
              _farPreviewDistanceM.value != null) {
            return;
          }
          applyWorkerRerouteResponse(hybrid);
        },
      );
      if (!_isActive() || myGen != _workerSpawnGeneration) {
        await worker.dispose();
        return;
      }
      _terrainWorker = worker;
      await worker.prefetchCorridor(corridorGeos);
      if (_isActive()) {
        updateSolarForecast();
      }
    }());
  }
```

(f) the method itself (after `_spawnWorker`):

```dart
  /// Contract C-8. Keeps breadcrumb, stats, recording and group.
  Future<void> replaceActiveRoute(
    List<NavTrackPoint> route, {
    required RouteReplaceReason reason,
    String? newTrailId,
    String? newTrailName,
  }) async {
    if (!_isActive()) return;
    final clean = NavSessionValidator.sanitizeRoute(route);
    if (clean.length < 2) {
      navSessionIssueSink('bad_session', 'replaceActiveRoute: unusable route', <String, Object?>{
        'reason': reason.name,
        'points': route.length,
      });
      return;
    }

    clearOffTrailState();

    final oldWorker = _terrainWorker;
    _terrainWorker = null;
    _workerSpawnGeneration++;
    if (oldWorker != null) unawaited(oldWorker.dispose());
    _latestAppliedMatchSeq = ++_matchFixSeq;

    _navTrackPoints = List<NavTrackPoint>.unmodifiable(clean);
    _trackMatcher = TrackPositionMatcher(
      shape: clean.map((p) => p.geographic).toList(growable: false),
      cumulativeMeters: clean.map((p) => p.distanceM).toList(growable: false),
    );
    final calc = EtaCalculator.fromPoints(clean, isCycling: _isCyclingNav);
    _etaCalculator = calc;
    _paceCoaster = GpsPaceCoaster(clean, isCycling: _isCyclingNav);
    _offTrailAlertGate = OffTrailAlertGate();
    _routeReplaced = true;
    _routeGeneration++;
    if (reason == RouteReplaceReason.switchTrail ||
        (reason == RouteReplaceReason.restore && newTrailId != null)) {
      _trailId = newTrailId ?? _trailId;
      _trailName = newTrailName ?? _trailName;
    }

    _lastCrossTrackM = 0.0;
    _lastSide = OffTrailSide.unknown;
    _alongAtLastOwnFix = null;
    final pos = _currentGeoFix() ?? _lastInterpolatedPosition();
    final along = (reason == RouteReplaceReason.restore && pos != null)
        ? _nearestAlongTrackM(pos)
        : 0.0;
    _lastMatchedAlongTrackM = along;
    _publishAlong(along);
    _farPreviewDistanceM.value = null;
    _showingAccessRoute.value = false;
    _etaNotifier.value = calc.compute(along, now: _clock());
    updateSolarForecast();
    _activeRouteOverride.value = _navTrackPoints;

    if (reason != RouteReplaceReason.restore) {
      final store = await _overrideStore();
      await store?.save(ActiveRouteOverride(
        reason: reason.name,
        points: _navTrackPoints,
        trailId: reason == RouteReplaceReason.switchTrail ? _trailId : null,
        trailName: reason == RouteReplaceReason.switchTrail ? _trailName : null,
      ));
    }
    if (_spawnWorkerEnabled && _isActive()) _spawnWorker(_navTrackPoints);
  }

  /// Every write of the chart marker goes through here: after a replace the
  /// chart's x-axis (the GPX) no longer matches, so the marker stays off.
  void _publishAlong(double alongM) {
    _liveTrackMeters.value = _routeReplaced ? null : alongM;
  }
```

`_alongAtLastOwnFix` is the field C6 adds (C6 is done before C3, see Order of work).

(g) replace the three direct writes of the chart marker by `_publishAlong(...)`: `:385` `_liveTrackMeters.value = detail.alongTrackMeters;` → `_publishAlong(detail.alongTrackMeters);`; `:402` `_liveTrackMeters.value = coast.effectiveAlongM;` → `_publishAlong(coast.effectiveAlongM);`; `:517` `_liveTrackMeters.value = effectiveAlongM;` → `_publishAlong(effectiveAlongM);` (C6 rewrites `onCoasterTick`; its new code already uses `_publishAlong`, add the helper in C6 if C3 is not done yet — it is the same three lines).

(h) `dispose()` (`:1078`): add `_workerSpawnGeneration++;` before `unawaited(_terrainWorker?.dispose());` and `_activeRouteOverride.dispose();` with the other notifier disposals.

- [ ] **Step 5: map part.** In `nav_map_sources_controller.dart` add `import 'package:wanderer/components/map/trail_layer.dart' show kTrailCasingWidth, kTrailRouteWidth;` (`TrailLayer` is already imported from that file: change the existing import to add these names if it uses `show`), `import 'package:wanderer/util/navigation/eta_calculator.dart';`, and:

```dart
  static const String activeRouteSourceId = 'active-route-override';
  static const String activeRouteCasingLayerId = 'active-route-override-casing';
  static const String activeRouteLineLayerId = 'active-route-override-line';
  static const double fadedTrailOpacity = 0.4;

  List<NavTrackPoint>? _activeRoute;
  bool _trailFaded = false;
  bool _activeRouteLayersAdded = false;

  static String activeRouteGeoJson(List<NavTrackPoint>? route) {
    if (route == null || route.length < 2) {
      return jsonEncode(const <String, Object?>{'type': 'FeatureCollection', 'features': <Object?>[]});
    }
    return jsonEncode(<String, Object?>{
      'type': 'FeatureCollection',
      'features': <Object?>[
        <String, Object?>{
          'type': 'Feature',
          'properties': const <String, Object?>{},
          'geometry': <String, Object?>{
            'type': 'LineString',
            'coordinates': <List<double>>[
              for (final p in route) <double>[p.lon, p.lat],
            ],
          },
        },
      ],
    });
  }

  /// Draws [route] as the active line and fades the GPX trail; called from the
  /// controller's `activeRouteOverride` listener (Integration) and re-applied
  /// on every style load by [addTrailOutline].
  Future<void> setActiveRouteOverride(List<NavTrackPoint>? route) async {
    _activeRoute = route;
    final style = _loadedStyle;
    if (style == null) return;
    await _applyActiveRouteOverride(style);
  }

  Future<void> _applyActiveRouteOverride(ml.StyleController style) async {
    final route = _activeRoute;
    if (route == null || route.length < 2) return;
    const round = <String, Object>{'line-cap': 'round', 'line-join': 'round'};
    if (_trailLayerAdded && !_trailFaded) {
      _trailFaded = true;
      for (final id in const <String>['trail-arrows', 'trail-route', 'trail-casing']) {
        try {
          await style.removeLayer(id);
        } catch (_) {}
      }
      await _addLayerSafely(
        style,
        const ml.LineStyleLayer(
          id: 'trail-casing',
          sourceId: 'trail',
          layout: round,
          paint: <String, Object>{
            'line-color': '#ffffff',
            'line-width': kTrailCasingWidth,
            'line-opacity': 0.9 * fadedTrailOpacity,
          },
        ),
      );
      await _addLayerSafely(
        style,
        const ml.LineStyleLayer(
          id: 'trail-route',
          sourceId: 'trail',
          layout: round,
          paint: <String, Object>{
            'line-color': '#3549bb',
            'line-width': kTrailRouteWidth,
            'line-opacity': fadedTrailOpacity,
          },
        ),
      );
    }
    final data = activeRouteGeoJson(route);
    if (_activeRouteLayersAdded) {
      try {
        await style.updateGeoJsonSource(id: activeRouteSourceId, data: data);
      } catch (e) {
        debugPrint('NavigationScreen: failed to update active route — $e');
      }
      return;
    }
    _activeRouteLayersAdded = true;
    try {
      await style.addSource(ml.GeoJsonSource(id: activeRouteSourceId, data: data));
    } catch (_) {
      await style.updateGeoJsonSource(id: activeRouteSourceId, data: data);
    }
    await _addLayerSafely(
      style,
      const ml.LineStyleLayer(
        id: activeRouteCasingLayerId,
        sourceId: activeRouteSourceId,
        layout: round,
        paint: <String, Object>{'line-color': '#ffffff', 'line-width': 7.0, 'line-opacity': 0.9},
      ),
    );
    await _addLayerSafely(
      style,
      const ml.LineStyleLayer(
        id: activeRouteLineLayerId,
        sourceId: activeRouteSourceId,
        layout: round,
        paint: <String, Object>{'line-color': '#3549bb', 'line-width': 4.5},
      ),
    );
  }

  /// Below the breadcrumb when it exists (so the walked line stays on top),
  /// else on top of everything (first style load: breadcrumb not added yet,
  /// it is added right after and lands above anyway).
  Future<void> _addLayerSafely(ml.StyleController style, ml.StyleLayer layer) async {
    try {
      await style.addLayer(layer, belowLayerId: 'breadcrumb-route');
    } catch (_) {
      try {
        await style.addLayer(layer);
      } catch (e) {
        debugPrint('NavigationScreen: failed to add ${layer.id} — $e');
      }
    }
  }
```

`beginStyleLoad` gets `_trailFaded = false; _activeRouteLayersAdded = false;`; `addTrailOutline` becomes:

```dart
  Future<void> addTrailOutline(ml.StyleController style) async {
    if (!_trailLayerAdded) {
      final trail = _currentTrail();
      if (trail?.expand?.gpx != null) {
        _trailLayerAdded = true;
        await _trailLayer.add(style, trail!);
      }
    }
    await _applyActiveRouteOverride(style);
  }
```

The arrows layer is not re-added: arrows on a faded, no-longer-active line would invite walking it. `ml.StyleLayer.id` is the getter of maplibre's base layer class; if analyze reports it missing, log `'$layer'` instead.

- [ ] **Step 6: run, expect a pass**

Run: `cd app && flutter test test/services/navigation/nav_track_progress_replace_route_test.dart test/services/navigation/nav_track_progress_controller_test.dart`
Expected: `All tests passed!` (the second file proves the GPX path is unchanged).

- [ ] **Step 7: analyze**

Run: `cd app && flutter analyze lib/services/navigation/nav_track_progress_controller.dart lib/services/navigation/nav_session_persistence.dart lib/services/navigation/nav_map_sources_controller.dart test/services/navigation/nav_track_progress_replace_route_test.dart`
Expected: `No issues found!`

**References:** maplibre 0.3.7 `StyleController.addLayer(layer, {belowLayerId, aboveLayerId, atIndex})`, `removeLayer`, `updateGeoJsonSource` (`maplibre_platform_interface-0.3.7/lib/src/style_controller.dart:40-48`); MapLibre style spec `line-opacity` — maplibre.org/maplibre-style-spec/layers/#line-opacity; atomic file replace with `File.rename` — api.dart.dev (dart:io `File.rename`).

## Task C4: UI

**Files:** new `lib/components/navigation/route_switch_banner.dart`; `lib/components/navigation/off_trail_sheet.dart`; `lib/services/navigation/nav_track_progress_controller.dart` (offer flow, mute); `lib/routes/navigation_screen.dart` (ONLY the off-trail handler block `:885-1023` and the `NavBanner(` mount `:3398-3420`); new tests `test/components/navigation/route_switch_banner_test.dart`, `test/services/navigation/nav_track_progress_route_switch_test.dart`.

**Interfaces:**
- Widgets: `RouteSwitchBanner({required RouteSwitchOffer offer, required VoidCallback onAccept, required VoidCallback onKeep})`, `RouteSwitchOfflineBanner({required RouteSwitchOfflineOffer offer, required VoidCallback onStopAlerts, required VoidCallback onKeepAlerts})`. Keys: `route-switch-banner`, `route-switch-accept`, `route-switch-keep`, `route-switch-offline-banner`, `route-switch-offline-yes`, `route-switch-offline-no`.
- Controller: `ValueListenable<RouteSwitchOffer?> get routeSwitchOffer`, `ValueListenable<RouteSwitchOfflineOffer?> get routeSwitchOfflineOffer`, `Future<void> acceptRouteSwitch()`, `void declineRouteSwitch()`, `void acceptOfflineAlternate()`, `void declineOfflineAlternate()`, `@visibleForTesting Future<void>? get pendingAlternateFetch`.
- Sheet: `OffTrailSheetResult.alternate()` + `bool acceptedAlternate`; `showOffTrailSheet(…, ValueListenable<RouteSwitchOffer?>? routeSwitchOffer, VoidCallback? onDeclineRouteSwitch)`; `OffTrailSheet(…, routeSwitchOffer, onAcceptRouteSwitch, onDeclineRouteSwitch)`.

**Current code:** sheet result `lib/components/navigation/off_trail_sheet.dart:29-35`:

```dart
class OffTrailSheetResult {
  const OffTrailSheetResult.route(this.choice) : snoozed = false;
  const OffTrailSheetResult.snooze() : choice = null, snoozed = true;

  final OffTrailReturnChoice? choice;
  final bool snoozed;
}
```

Red banner in the sheet, `off_trail_sheet.dart:198-246` (starts with `// Red banner: "Ai ieșit de pe traseu / …"` then `Container(key: const ValueKey('offtrail-sheet-banner'), …)`). The alert handler, `lib/services/navigation/nav_track_progress_controller.dart:601-608` (`handleOffTrailAlert`, start):

```dart
  void handleOffTrailAlert({
    required bool effectiveOffTrail,
    required double crossTrackMeters,
  }) {
    // Calm far-preview (> 3 km from the trail) never escalates or auto-opens
    // the off-trail sheet / check-in.
    if (crossTrackMeters > OffTrailRouter.farPreviewThresholdMeters) return;
    final now = _clock();
    ...
```

Screen mount, `lib/routes/navigation_screen.dart:3395-3420`:

```dart
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  NavBanner(
                                    maneuvers: maneuvers,
                                    currentIndex: currentIndex,
                                    isArrived: isArrived,
                                    unit: unit,
                                    isRo: _isRo,
                                    farPreviewDistanceListenable:
                                        _trackProgress.farPreviewDistanceM,
                                    offTrailListenable:
                                        _trackProgress.offTrailListenable,
                                    headingListenable:
                                        _cameraFollow.headingNotifier,
                                    fallbackHeading:
                                        _cameraFollow.smoothedHeading,
                                    hasSavableTrack: _hasSavableTrack(),
                                    savingTrack: _savingTrack,
                                    onSaveRecordedTrack: () =>
                                        _saveRecordedTrack(context),
                                    onLeaveNavigation: () {
                                      _sessionPersistence.clear();
                                      if (context.mounted) context.pop();
                                    },
                                  ),
```

Screen handlers `navigation_screen.dart:891-914` (leftTrail) and `:955-983` (`_openOffTrailSheet`): Step 7 quotes each block it replaces.

**Constants:**

| Constant | Value | Why |
|---|---|---|
| `routeSwitchOfferTtl` | 10 min | an offer older than that describes a position the user has left |
| `offlineAlertMute` | 30 min | main plan („Da” → snooze off-trail alerts 30 min) |
| banner colour | `kTrailRouteColor` (#3549bb) on white text | it proposes a route, not a warning; never the red off-trail colour |

**Behaviour rules:**
1. The detector only runs while the alert gate has confirmed off-trail (`_offTrailAlertGate.isAlerting && effectiveOffTrail`), never in far preview (> 3 km, the gate does not alert there), never in recordings.
2. While an offer (online or offline) is shown the detector is not fed (no new Valhalla call).
3. Online + live configured → worker `computeAltRoute`; no worker yet → the same router call on the main isolate with `resolveDio()`. Offline or not configured → offline offer at once (no request).
4. Banner slot: online offer → `RouteSwitchBanner` replaces `NavBanner` (so never both with the red off-trail banner, which lives inside `NavBanner`); offline offer → `RouteSwitchOfflineBanner`. If the off-trail sheet is open, the sheet shows `RouteSwitchBanner` in place of its red banner.
5. `leftTrail` does not auto-open the sheet while an offer is visible.
6. „Rămân pe traseu” / „Nu” / expiry → detector `declined()` (15 min). „Schimbă ruta” → `replaceActiveRoute(…, alternatePath)` then `accepted()`. „Da” (offline) → off-trail alerts muted 30 min or until back on the trail, detector silent 30 min.

**Must NOT change:** `OffTrailAlertGate`, `NavBanner`, the check-in dialog, notification texts, the sheet's three options.

- [ ] **Step 1: failing widget test** `test/components/navigation/route_switch_banner_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/components/navigation/route_switch_banner.dart';
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/util/navigation/alternate_route_detector.dart';
import 'package:wanderer/util/navigation/eta_calculator.dart';

Widget _wrapRo(Widget child) => MaterialApp(
  locale: const Locale('ro'),
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

const _route = <NavTrackPoint>[
  NavTrackPoint(lat: 45.0, lon: 25.0, ele: 1000, distanceM: 0, gradePct: 0),
  NavTrackPoint(lat: 45.01, lon: 25.0, ele: 1000, distanceM: 1112, gradePct: 0),
];

void main() {
  testWidgets('longer path: title, km with comma, minutes, both buttons', (tester) async {
    var accepted = 0;
    var kept = 0;
    await tester.pumpWidget(_wrapRo(RouteSwitchBanner(
      offer: const RouteSwitchOffer(route: _route, extraM: 1200, extraMin: 15, destinationName: 'Azuga'),
      onAccept: () => accepted++,
      onKeep: () => kept++,
    )));
    expect(find.text('Altă potecă spre Azuga'), findsOneWidget);
    expect(find.text('Cu 1,2 km și 15 min mai mult decât traseul ales'), findsOneWidget);
    expect(find.text('Schimbă ruta'), findsOneWidget);
    expect(find.text('Rămân pe traseu'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('route-switch-accept')));
    await tester.tap(find.byKey(const ValueKey('route-switch-keep')));
    expect(accepted, 1);
    expect(kept, 1);
  });

  testWidgets('shorter path uses the shorter text', (tester) async {
    await tester.pumpWidget(_wrapRo(RouteSwitchBanner(
      offer: const RouteSwitchOffer(route: _route, extraM: -800, extraMin: -9, destinationName: 'Azuga'),
      onAccept: () {},
      onKeep: () {},
    )));
    expect(find.text('Cu 0,8 km mai scurt decât traseul ales'), findsOneWidget);
  });

  testWidgets('empty destination falls back to „destinație”', (tester) async {
    await tester.pumpWidget(_wrapRo(RouteSwitchBanner(
      offer: const RouteSwitchOffer(route: _route, extraM: 300, extraMin: 4, destinationName: ''),
      onAccept: () {},
      onKeep: () {},
    )));
    expect(find.text('Altă potecă spre destinație'), findsOneWidget);
  });

  testWidgets('offline banner: question and Da / Nu', (tester) async {
    var yes = 0;
    var no = 0;
    await tester.pumpWidget(_wrapRo(RouteSwitchOfflineBanner(
      offer: const RouteSwitchOfflineOffer(destinationName: 'Azuga'),
      onStopAlerts: () => yes++,
      onKeepAlerts: () => no++,
    )));
    expect(find.text('Pari pe altă potecă spre Azuga. Oprim alertele?'), findsOneWidget);
    await tester.tap(find.text('Da'));
    await tester.tap(find.text('Nu'));
    expect(yes, 1);
    expect(no, 1);
  });

  testWidgets('fits at 320 px width and 1.3× text without overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(1.3)),
      child: _wrapRo(RouteSwitchBanner(
        offer: const RouteSwitchOffer(route: _route, extraM: 12300, extraMin: 125, destinationName: 'Cabana cu nume foarte lung'),
        onAccept: () {},
        onKeep: () {},
      )),
    ));
    expect(tester.takeException(), isNull);
  });
}
```

- [ ] **Step 2: failing controller flow test** `test/services/navigation/nav_track_progress_route_switch_test.dart`:

```dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:wanderer/models/trail.dart';
import 'package:wanderer/services/navigation/nav_session_persistence.dart';
import 'package:wanderer/services/navigation/nav_track_progress_controller.dart';
import 'package:wanderer/util/geo/polyline.dart';
import 'package:wanderer/util/navigation/dem_tile_grid.dart';
import 'package:wanderer/util/navigation/off_trail_alert_gate.dart';

class _FakeValhallaAdapter implements HttpClientAdapter {
  _FakeValhallaAdapter(this._handler);
  final Future<ResponseBody> Function(RequestOptions options) _handler;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) {
    calls++;
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

const double _east = 0.00508; // 400 m at 45°N

Trail _trail() {
  final gpx = Gpx()
    ..trks = <Trk>[
      Trk(trksegs: <Trkseg>[
        Trkseg(trkpts: <Wpt>[
          for (var i = 0; i <= 60; i++) Wpt(lat: 45.0 + i * 0.0009, lon: 25.0, ele: 1000.0),
        ]),
      ]),
    ];
  return Trail.empty().copyWith(id: 't1', name: 'Start - Cabana Test - Capăt', expand: TrailExpand(gpx: gpx));
}

String _parallelShape(double fromLat) => PolylineUtil.encode(<ml.Geographic>[
  for (var lat = fromLat; lat <= 45.054; lat += 0.0009) ml.Geographic(lat: lat, lon: 25.0 + _east),
  const ml.Geographic(lat: 45.054, lon: 25.0 + _east / 2),
  const ml.Geographic(lat: 45.054, lon: 25.0),
], precision: 6);

geo.Position _pos(double lat, double lon, DateTime t) => geo.Position(
  latitude: lat, longitude: lon, timestamp: t, accuracy: 5.0, altitude: 1000.0,
  altitudeAccuracy: 3.0, heading: 0.0, headingAccuracy: 5.0, speed: 1.3, speedAccuracy: 0.3,
);

void main() {
  late Directory docs;
  late DateTime now;
  late bool online;
  late _FakeValhallaAdapter adapter;
  late List<OffTrailAlert> alerts;
  ml.Geographic? lastFix;

  NavTrackProgressController build() {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.invalid/api/v1'))..httpClientAdapter = adapter;
    return NavTrackProgressController(
      isRecording: false,
      // An unresolvable tile host: DEM prefetches fail at once, no network.
      demGrid: DemTileGrid(
        tileUrlTemplate: 'https://unconfigured.invalid/{z}/{x}/{y}.webp',
        cacheRootProvider: () async => docs,
      ),
      isActive: () => true,
      isFrozen: () => false,
      isOnline: () => online,
      isLiveConfigured: () => true,
      localeCode: () => 'ro',
      userAltitudeM: () => 1000.0,
      currentGeoFix: () => lastFix,
      lastInterpolatedPosition: () => null,
      onAnimateMarkerTo: (_, _, _) {},
      onPushOffTrailSource: (_) {},
      onPushOffTrailGeoJson: (_) {},
      onOffTrailAlert: (a, _) => alerts.add(a),
      resolveDio: () => dio,
      resolveDocumentsDirPath: () async => docs.path,
      clock: () => now,
    );
  }

  Future<void> walkParallel(NavTrackProgressController c, {required int fixes, double startLat = 45.010}) async {
    for (var i = 0; i < fixes; i++) {
      final fix = ml.Geographic(lat: startLat + i * 0.000719, lon: 25.0 + _east);
      lastFix = fix;
      c.handleNavMatchFix(_pos(fix.lat, fix.lon, now), fix, effectiveAccuracy: 5.0, nowMs: now.millisecondsSinceEpoch);
      await c.pendingAlternateFetch;
      now = now.add(const Duration(seconds: 61));
    }
  }

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('route_switch_');
    now = DateTime.utc(2026, 11, 22, 10);
    online = true;
    alerts = <OffTrailAlert>[];
    lastFix = null;
    ActiveRouteOverrideStore.debugResetProcessState();
    adapter = _FakeValhallaAdapter((o) async {
      final body = o.data as Map<String, Object?>;
      final from = ((body['locations'] as List).first as Map)['lat'] as double;
      return ResponseBody.fromString(
        jsonEncode({'trip': {'legs': [{'shape': _parallelShape(from)}], 'summary': {'time': 3600}}}),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    });
  });

  tearDown(() async {
    if (await docs.exists()) await docs.delete(recursive: true);
  });

  Future<NavTrackProgressController> started() async {
    final c = build();
    c.initTrailNavigation(_trail(), isCycling: false, localDemArchives: const <String>[], spawnWorker: false);
    await c.pendingRestore;
    return c;
  }

  test('online: walking a parallel path towards the end offers „Schimbă ruta”', () async {
    final c = await started();
    addTearDown(c.dispose);
    await walkParallel(c, fixes: 6);
    final offer = c.routeSwitchOffer.value;
    expect(offer, isNotNull);
    expect(offer!.destinationName, 'Capăt');
    expect(offer.extraM, inInclusiveRange(200.0, 700.0));
    expect(adapter.calls, 1);

    // More fixes while the offer is shown → no new request.
    await walkParallel(c, fixes: 4, startLat: 45.0145);
    expect(adapter.calls, 1);

    await c.acceptRouteSwitch();
    expect(c.routeSwitchOffer.value, isNull);
    expect(c.activeRouteReplaced, isTrue);
    expect(c.navTrackPoints.first.lon, closeTo(25.0 + _east, 1e-5));
    expect(c.isOffTrailAlerting, isFalse);
  });

  test('declined: no new request for 15 min', () async {
    final c = await started();
    addTearDown(c.dispose);
    await walkParallel(c, fixes: 6);
    expect(c.routeSwitchOffer.value, isNotNull);
    c.declineRouteSwitch();
    expect(c.routeSwitchOffer.value, isNull);
    await walkParallel(c, fixes: 13, startLat: 45.0145); // 13 min 13 s
    expect(adapter.calls, 1);
  });

  test('offline: asks to stop alerts; „Da” mutes alerts for 30 min', () async {
    online = false;
    final c = await started();
    addTearDown(c.dispose);
    await walkParallel(c, fixes: 6);
    expect(adapter.calls, 0);
    expect(c.routeSwitchOfflineOffer.value?.destinationName, 'Capăt');

    c.acceptOfflineAlternate();
    expect(c.routeSwitchOfflineOffer.value, isNull);
    final before = alerts.length;
    await walkParallel(c, fixes: 20, startLat: 45.0145); // ~20 min, still off-trail
    expect(alerts.length, before, reason: 'no checkIn while muted');
  });

  test('an offer expires after 10 min', () async {
    final c = await started();
    addTearDown(c.dispose);
    await walkParallel(c, fixes: 6);
    expect(c.routeSwitchOffer.value, isNotNull);
    await walkParallel(c, fixes: 11, startLat: 45.0145);
    expect(c.routeSwitchOffer.value, isNull);
  });
}
```

The parallel shape ends with a 400 m leg west to the trail's end, so the candidate is the remaining length + ~400 m: well inside DF-3. `OffTrailAlertGate` escalates to `checkIn` after its own dwell; the mute test asserts that nothing at all is emitted while muted.

- [ ] **Step 3: run both, expect compile failures**

Run: `cd app && flutter test test/components/navigation/route_switch_banner_test.dart test/services/navigation/nav_track_progress_route_switch_test.dart`
Expected: FAIL — `Error when reading 'lib/components/navigation/route_switch_banner.dart'`, `The getter 'routeSwitchOffer' isn't defined for the type 'NavTrackProgressController'`.

- [ ] **Step 4: banner widgets** `lib/components/navigation/route_switch_banner.dart`:

```dart
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:wanderer/components/map/trail_layer.dart' show kTrailRouteColor;
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/util/navigation/alternate_route_detector.dart';

/// „Schimbă ruta” (T6 / DF-3). Same slot as the off-trail banner.
class RouteSwitchBanner extends StatelessWidget {
  const RouteSwitchBanner({
    super.key,
    required this.offer,
    required this.onAccept,
    required this.onKeep,
  });

  final RouteSwitchOffer offer;
  final VoidCallback onAccept;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final destination = offer.destinationName.isEmpty
        ? l10n.route_switch_destination_fallback
        : offer.destinationName;
    final km = NumberFormat('0.0', l10n.localeName);
    final body = offer.extraM < 0
        ? l10n.route_switch_body_shorter(km.format(-offer.extraM / 1000.0))
        : l10n.route_switch_body(
            km.format(offer.extraM / 1000.0),
            math.max(0, offer.extraMin),
          );
    return _BannerShell(
      key: const ValueKey('route-switch-banner'),
      icon: Icons.alt_route_rounded,
      title: l10n.route_switch_title(destination),
      body: body,
      primaryKey: const ValueKey('route-switch-accept'),
      primaryLabel: l10n.route_switch_accept,
      onPrimary: onAccept,
      secondaryKey: const ValueKey('route-switch-keep'),
      secondaryLabel: l10n.route_switch_keep,
      onSecondary: onKeep,
      theme: theme,
    );
  }
}

/// Offline variant: no route can be computed, only „stop the alerts?”.
class RouteSwitchOfflineBanner extends StatelessWidget {
  const RouteSwitchOfflineBanner({
    super.key,
    required this.offer,
    required this.onStopAlerts,
    required this.onKeepAlerts,
  });

  final RouteSwitchOfflineOffer offer;
  final VoidCallback onStopAlerts;
  final VoidCallback onKeepAlerts;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final destination = offer.destinationName.isEmpty
        ? l10n.route_switch_destination_fallback
        : offer.destinationName;
    return _BannerShell(
      key: const ValueKey('route-switch-offline-banner'),
      icon: Icons.alt_route_rounded,
      title: l10n.route_switch_offline(destination),
      body: null,
      primaryKey: const ValueKey('route-switch-offline-yes'),
      primaryLabel: l10n.route_switch_offline_yes,
      onPrimary: onStopAlerts,
      secondaryKey: const ValueKey('route-switch-offline-no'),
      secondaryLabel: l10n.route_switch_offline_no,
      onSecondary: onKeepAlerts,
      theme: Theme.of(context),
    );
  }
}

class _BannerShell extends StatelessWidget {
  const _BannerShell({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.primaryKey,
    required this.primaryLabel,
    required this.onPrimary,
    required this.secondaryKey,
    required this.secondaryLabel,
    required this.onSecondary,
    required this.theme,
  });

  final IconData icon;
  final String title;
  final String? body;
  final Key primaryKey;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final Key secondaryKey;
  final String secondaryLabel;
  final VoidCallback onSecondary;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        decoration: BoxDecoration(
          color: kTrailRouteColor,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 3))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: Colors.white, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                      ),
                      if (body != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          body!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.94),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 6,
              children: [
                TextButton(
                  key: secondaryKey,
                  onPressed: onSecondary,
                  style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(48, 48)),
                  child: Text(secondaryLabel),
                ),
                FilledButton(
                  key: primaryKey,
                  onPressed: onPrimary,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: kTrailRouteColor,
                    minimumSize: const Size(48, 48),
                  ),
                  child: Text(primaryLabel, style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 5: sheet.** In `off_trail_sheet.dart`:

```dart
import 'package:wanderer/components/navigation/route_switch_banner.dart';
import 'package:wanderer/util/navigation/alternate_route_detector.dart';
```

Result class (`:29-35`) becomes:

```dart
class OffTrailSheetResult {
  const OffTrailSheetResult.route(this.choice)
    : snoozed = false,
      acceptedAlternate = false;
  const OffTrailSheetResult.snooze()
    : choice = null,
      snoozed = true,
      acceptedAlternate = false;
  const OffTrailSheetResult.alternate()
    : choice = null,
      snoozed = false,
      acceptedAlternate = true;

  final OffTrailReturnChoice? choice;
  final bool snoozed;
  final bool acceptedAlternate;
}
```

`showOffTrailSheet` gets two optional parameters and passes them on:

```dart
Future<OffTrailSheetResult?> showOffTrailSheet(
  BuildContext context, {
  required ValueListenable<OffTrailOptionsSnapshot> optionsListenable,
  String unit = 'metric',
  OffTrailReturnChoice? initialChoice,
  ValueChanged<OffTrailReturnChoice>? onPreviewChoice,
  ValueListenable<RouteSwitchOffer?>? routeSwitchOffer,
  VoidCallback? onDeclineRouteSwitch,
}) {
  return showModalBottomSheet<OffTrailSheetResult>(
    // … unchanged arguments …
    builder: (sheetCtx) => OffTrailSheet(
      optionsListenable: optionsListenable,
      unit: unit,
      initialChoice: initialChoice,
      onPreviewChoice: onPreviewChoice,
      onConfirmRoute: (choice) =>
          Navigator.of(sheetCtx).pop(OffTrailSheetResult.route(choice)),
      onSnooze: () =>
          Navigator.of(sheetCtx).pop(const OffTrailSheetResult.snooze()),
      routeSwitchOffer: routeSwitchOffer,
      onAcceptRouteSwitch: () =>
          Navigator.of(sheetCtx).pop(const OffTrailSheetResult.alternate()),
      onDeclineRouteSwitch: onDeclineRouteSwitch,
    ),
  );
}
```

`OffTrailSheet` gets the fields `final ValueListenable<RouteSwitchOffer?>? routeSwitchOffer; final VoidCallback? onAcceptRouteSwitch; final VoidCallback? onDeclineRouteSwitch;` (optional, default null, added to the constructor). In `build`, the red-banner `Container(key: const ValueKey('offtrail-sheet-banner'), …)` (`:199-246`) is wrapped, unchanged inside:

```dart
                _offerOrRedBanner(
                  redBanner: Container(
                    key: const ValueKey('offtrail-sheet-banner'),
                    // … the existing red banner, unchanged …
                  ),
                ),
```

with the helper in `_OffTrailSheetState`:

```dart
  Widget _offerOrRedBanner({required Widget redBanner}) {
    final offers = widget.routeSwitchOffer;
    if (offers == null) return redBanner;
    return ValueListenableBuilder<RouteSwitchOffer?>(
      valueListenable: offers,
      child: redBanner,
      builder: (context, offer, red) => offer == null
          ? red!
          : RouteSwitchBanner(
              offer: offer,
              onAccept: widget.onAcceptRouteSwitch ?? () {},
              onKeep: widget.onDeclineRouteSwitch ?? () {},
            ),
    );
  }
```

Add to `route_switch_banner_test.dart`:

```dart
  testWidgets('off-trail sheet shows the offer in place of the red banner', (tester) async {
    final offers = ValueNotifier<RouteSwitchOffer?>(null);
    addTearDown(offers.dispose);
    var accepted = 0;
    await tester.pumpWidget(_wrapRo(OffTrailSheet(
      optionsListenable: ValueNotifier(const OffTrailOptionsSnapshot()),
      routeSwitchOffer: offers,
      onAcceptRouteSwitch: () => accepted++,
    )));
    expect(find.byKey(const ValueKey('offtrail-sheet-banner')), findsOneWidget);
    offers.value = const RouteSwitchOffer(route: _route, extraM: 500, extraMin: 7, destinationName: 'Azuga');
    await tester.pump();
    expect(find.byKey(const ValueKey('offtrail-sheet-banner')), findsNothing);
    expect(find.byKey(const ValueKey('route-switch-banner')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('route-switch-accept')));
    expect(accepted, 1);
  });
```

(imports `package:wanderer/components/navigation/off_trail_sheet.dart`).

- [ ] **Step 6: controller.** In `nav_track_progress_controller.dart`:

(a) import `package:wanderer/util/navigation/alternate_route_detector.dart';`.

(b) fields (with the C3 fields):

```dart
  static const Duration routeSwitchOfferTtl = Duration(minutes: 10);
  static const Duration offlineAlertMute = Duration(minutes: 30);

  late final AlternateRouteDetector _alternateDetector = AlternateRouteDetector(clock: _clock);
  final ValueNotifier<RouteSwitchOffer?> _routeSwitchOffer = ValueNotifier<RouteSwitchOffer?>(null);
  final ValueNotifier<RouteSwitchOfflineOffer?> _routeSwitchOfflineOffer =
      ValueNotifier<RouteSwitchOfflineOffer?>(null);
  DateTime? _offerShownAt;
  DateTime? _offTrailMutedUntil;
  int _altRequestSeq = 0;
  CancelToken? _altCancelToken;
  Future<void>? _alternateFetch;

  ValueListenable<RouteSwitchOffer?> get routeSwitchOffer => _routeSwitchOffer;
  ValueListenable<RouteSwitchOfflineOffer?> get routeSwitchOfflineOffer => _routeSwitchOfflineOffer;
  @visibleForTesting
  Future<void>? get pendingAlternateFetch => _alternateFetch;
```

(c) in `applyNavMatchDetail`, right after the `handleOffTrailAlert(...)` call (`:511-514`):

```dart
    _feedAlternateDetector(
      fix: fix,
      offTrailConfirmed: effectiveOffTrail && _offTrailAlertGate.isAlerting,
      crossTrackM: detail.crossTrackMeters,
    );
```

(d) `handleOffTrailAlert` (`:601`), insert after the far-preview `return` (`:607`):

```dart
    final mutedUntil = _offTrailMutedUntil;
    if (mutedUntil != null) {
      if (!effectiveOffTrail || !_clock().isBefore(mutedUntil)) {
        _offTrailMutedUntil = null; // back on the trail, or the 30 min are over
      } else {
        return;
      }
    }
```

(e) new methods (after `snoozeOffTrail`, `:631`):

```dart
  void _feedAlternateDetector({
    required ml.Geographic fix,
    required bool offTrailConfirmed,
    required double crossTrackM,
  }) {
    if (isRecording || _navTrackPoints.length < 2) return;
    _expireRouteSwitchOffers();
    if (!offTrailConfirmed) {
      _routeSwitchOffer.value = null;
      _routeSwitchOfflineOffer.value = null;
    }
    if (_routeSwitchOffer.value != null || _routeSwitchOfflineOffer.value != null) return;
    final fire = _alternateDetector.observe(
      user: fix,
      offTrailConfirmed: offTrailConfirmed,
      crossTrackM: crossTrackM,
      destination: _navTrackPoints.last.geographic,
    );
    if (fire) _alternateFetch = _fetchAlternate(fix);
  }

  void _expireRouteSwitchOffers() {
    final shownAt = _offerShownAt;
    if (shownAt == null) return;
    if (_clock().difference(shownAt) < routeSwitchOfferTtl) return;
    _offerShownAt = null;
    if (_routeSwitchOffer.value != null || _routeSwitchOfflineOffer.value != null) {
      _routeSwitchOffer.value = null;
      _routeSwitchOfflineOffer.value = null;
      _alternateDetector.declined();
    }
  }

  Future<void> _fetchAlternate(ml.Geographic user) async {
    final seq = ++_altRequestSeq;
    final routeGen = _routeGeneration;
    final dest = _navTrackPoints.last;
    final destinationName = destinationNameFromTrailName(_trailName ?? '');

    ValhallaRouteToPoint res;
    if (!_isOnline() || !_isLiveConfigured()) {
      res = const ValhallaRouteToPoint(ValhallaRouteStatus.offline);
    } else {
      final worker = _terrainWorker;
      if (worker != null && !worker.isDisposed) {
        res = await worker.computeAltRoute(
          userPos: user,
          userEleM: _userAltitudeM(),
          destination: dest.geographic,
          destinationEleM: dest.ele,
          localeCode: _localeCode(),
        );
      } else {
        _altCancelToken?.cancel('superseded');
        final token = CancelToken();
        _altCancelToken = token;
        res = await OffTrailRouter.computeValhallaRouteToPoint(
          dio: _resolveDio?.call(),
          userPos: user,
          userEleM: _userAltitudeM(),
          target: dest.geographic,
          targetEleM: dest.ele,
          sampler: demGrid.sampleElevation,
          localeCode: _localeCode(),
          isCycling: isCycling,
          cancelToken: token,
          prefetchElevation: demGrid.prefetchCorridor,
        );
      }
    }

    if (!_isActive() || seq != _altRequestSeq || routeGen != _routeGeneration) return;
    if (!_offTrailAlertGate.isAlerting) {
      _alternateDetector.candidateUnavailable();
      return;
    }
    switch (res.status) {
      case ValhallaRouteStatus.offline:
        _alternateDetector.candidateUnavailable();
        _routeSwitchOfflineOffer.value = RouteSwitchOfflineOffer(destinationName: destinationName);
        _offerShownAt = _clock();
      case ValhallaRouteStatus.none:
        _alternateDetector.candidateUnavailable();
      case ValhallaRouteStatus.ok:
        final calc = _etaCalculator;
        if (calc == null) {
          _alternateDetector.candidateUnavailable();
          return;
        }
        final total = calc.totalDistanceM;
        final along = (_lastMatchedAlongTrackM ?? 0.0).clamp(0.0, total);
        final offer = _alternateDetector.evaluateCandidate(
          candidate: res.points,
          remainingPlannedM: total - along,
          remainingPlannedBaseSec: calc.baseSecondsAt(total) - calc.baseSecondsAt(along),
          paceFactor: calc.paceFactor,
          destinationName: destinationName,
          isCycling: isCycling,
        );
        if (offer != null) {
          _routeSwitchOffer.value = offer;
          _offerShownAt = _clock();
        }
    }
  }

  /// „Schimbă ruta”.
  Future<void> acceptRouteSwitch() async {
    final offer = _routeSwitchOffer.value;
    if (offer == null) return;
    _routeSwitchOffer.value = null;
    _offerShownAt = null;
    await replaceActiveRoute(offer.route, reason: RouteReplaceReason.alternatePath);
    _alternateDetector.accepted();
  }

  /// „Rămân pe traseu”.
  void declineRouteSwitch() {
    if (_routeSwitchOffer.value == null) return;
    _routeSwitchOffer.value = null;
    _offerShownAt = null;
    _alternateDetector.declined();
  }

  /// Offline „Da”: stop off-trail alerts for 30 min (or until back on a trail).
  void acceptOfflineAlternate() {
    _routeSwitchOfflineOffer.value = null;
    _offerShownAt = null;
    _offTrailMutedUntil = _clock().add(offlineAlertMute);
    _alternateDetector.snoozeFor(offlineAlertMute);
  }

  /// Offline „Nu”.
  void declineOfflineAlternate() {
    if (_routeSwitchOfflineOffer.value == null) return;
    _routeSwitchOfflineOffer.value = null;
    _offerShownAt = null;
    _alternateDetector.declined();
  }
```

(f) in `replaceActiveRoute` (C3), right after `clearOffTrailState();` add:

```dart
    _alternateDetector.reset();
    _altRequestSeq++;
    _altCancelToken?.cancel('route replaced');
    _altCancelToken = null;
    _routeSwitchOffer.value = null;
    _routeSwitchOfflineOffer.value = null;
    _offerShownAt = null;
    _offTrailMutedUntil = null;
```

(g) `dispose()`: `_altCancelToken?.cancel('dispose');`, `_routeSwitchOffer.dispose();`, `_routeSwitchOfflineOffer.dispose();`.

- [ ] **Step 7: screen (owned block only).** In `navigation_screen.dart`, imports `package:wanderer/components/navigation/route_switch_banner.dart'` and `package:wanderer/util/navigation/alternate_route_detector.dart'`. In the `leftTrail` case (`:910-914`) replace:

```dart
        if (_uiVisible) {
          unawaited(_openOffTrailSheet());
        } else {
          _pendingOpenOffTrailSheetOnResume = true;
        }
```

with:

```dart
        final offerShown =
            _trackProgress.routeSwitchOffer.value != null ||
            _trackProgress.routeSwitchOfflineOffer.value != null;
        if (offerShown) {
          // The banner already asks; don't stack the sheet on top of it.
        } else if (_uiVisible) {
          unawaited(_openOffTrailSheet());
        } else {
          _pendingOpenOffTrailSheetOnResume = true;
        }
```

In `_openOffTrailSheet` (`:960-976`) pass the offer and handle the new result:

```dart
      final result = await showOffTrailSheet(
        context,
        optionsListenable: _trackProgress.offTrailOptions,
        unit: _cachedUnit,
        initialChoice: _trackProgress.selectedOffTrailChoice,
        onPreviewChoice: (choice) => _trackProgress.selectOffTrailReturnChoice(
          choice,
          recomputeIfMissing: false,
        ),
        routeSwitchOffer: _trackProgress.routeSwitchOffer,
        onDeclineRouteSwitch: _onRouteSwitchKept,
      );
      if (!mounted) return;
      if (result?.acceptedAlternate == true) {
        _onRouteSwitchAccepted();
      } else if (result?.snoozed == true) {
        _trackProgress.snoozeOffTrail();
        unawaited(_navAlertNotificationService.clearOffTrail());
      } else if (result?.choice != null) {
        _trackProgress.selectOffTrailReturnChoice(result!.choice!);
      }
```

New handlers, right after `_onOffTrailNotificationAction` (`:1023`), still inside the off-trail block:

```dart
  void _onRouteSwitchAccepted() {
    _pendingOpenOffTrailSheetOnResume = false;
    unawaited(HapticFeedback.selectionClick());
    unawaited(_navAlertNotificationService.clearOffTrail());
    unawaited(_trackProgress.acceptRouteSwitch());
  }

  void _onRouteSwitchKept() => _trackProgress.declineRouteSwitch();

  void _onOfflineAlternateYes() {
    _pendingOpenOffTrailSheetOnResume = false;
    _trackProgress.acceptOfflineAlternate();
    unawaited(_navAlertNotificationService.clearOffTrail());
  }

  void _onOfflineAlternateNo() => _trackProgress.declineOfflineAlternate();
```

Banner mount (`:3398-3420`): replace the single `NavBanner(...)` child with:

```dart
                                  ValueListenableBuilder<RouteSwitchOffer?>(
                                    valueListenable: _trackProgress.routeSwitchOffer,
                                    builder: (context, offer, _) =>
                                        ValueListenableBuilder<RouteSwitchOfflineOffer?>(
                                          valueListenable: _trackProgress.routeSwitchOfflineOffer,
                                          builder: (context, offlineOffer, _) {
                                            if (offer != null) {
                                              return RouteSwitchBanner(
                                                offer: offer,
                                                onAccept: _onRouteSwitchAccepted,
                                                onKeep: _onRouteSwitchKept,
                                              );
                                            }
                                            if (offlineOffer != null) {
                                              return RouteSwitchOfflineBanner(
                                                offer: offlineOffer,
                                                onStopAlerts: _onOfflineAlternateYes,
                                                onKeepAlerts: _onOfflineAlternateNo,
                                              );
                                            }
                                            return ValueListenableBuilder<List<NavTrackPoint>?>(
                                              valueListenable: _trackProgress.activeRouteOverride,
                                              builder: (context, override, _) => NavBanner(
                                                // Turn-by-turn steps belong to the GPX route;
                                                // after a switch they would be wrong.
                                                maneuvers: override != null
                                                    ? const <NavigateManeuver>[]
                                                    : maneuvers,
                                                currentIndex: currentIndex,
                                                isArrived: isArrived,
                                                unit: unit,
                                                isRo: _isRo,
                                                farPreviewDistanceListenable:
                                                    _trackProgress.farPreviewDistanceM,
                                                offTrailListenable:
                                                    _trackProgress.offTrailListenable,
                                                headingListenable:
                                                    _cameraFollow.headingNotifier,
                                                fallbackHeading:
                                                    _cameraFollow.smoothedHeading,
                                                hasSavableTrack: _hasSavableTrack(),
                                                savingTrack: _savingTrack,
                                                onSaveRecordedTrack: () =>
                                                    _saveRecordedTrack(context),
                                                onLeaveNavigation: () {
                                                  _sessionPersistence.clear();
                                                  if (context.mounted) context.pop();
                                                },
                                              ),
                                            );
                                          },
                                        ),
                                  ),
```

`NavBanner`'s `_ActiveBannerContent` already renders nothing for an empty maneuver list; the off-trail and far-preview parts still work. `NavTrackPoint` and `NavigateManeuver` are already imported in this file; if analyze says otherwise, add `package:wanderer/util/navigation/eta_calculator.dart'` / `package:wanderer/models/navigate_response.dart'`. While an offer is visible the banner's leave/save buttons are hidden for at most 10 min (expiry); the bottom bar's stop button stays.

- [ ] **Step 8: run, expect a pass**

Run: `cd app && flutter test test/components/navigation/route_switch_banner_test.dart test/services/navigation/nav_track_progress_route_switch_test.dart test/components/navigation/off_trail_sheet_test.dart test/services/navigation/nav_track_progress_controller_test.dart`
Expected: `All tests passed!`

- [ ] **Step 9: analyze**

Run: `cd app && flutter analyze lib/components/navigation/route_switch_banner.dart lib/components/navigation/off_trail_sheet.dart lib/services/navigation/nav_track_progress_controller.dart lib/routes/navigation_screen.dart test/components/navigation/route_switch_banner_test.dart test/services/navigation/nav_track_progress_route_switch_test.dart`
Expected: `No issues found!`

**References:** Flutter `ValueListenableBuilder` (child parameter for the unchanged subtree) — api.flutter.dev; intl `NumberFormat('0.0', locale)` — pub.dev/documentation/intl/latest/intl/NumberFormat-class.html; Material 3 minimum touch target 48 dp — m3.material.io/foundations/designing/structure.

## Task C5: fusion during recording + reroute along paths offline

**Files:** `lib/services/navigation/nav_track_progress_controller.dart` (`:314` guard, new `resolvePreferredPaths` parameter), `lib/util/navigation/off_trail_router.dart` (`preferredPaths`), `lib/services/navigation/nav_terrain_worker_isolate.dart` (paths in the `'reroute'` message), `lib/services/navigation/nav_map_sources_controller.dart` (rendered-feature query); new tests `test/util/navigation/off_trail_router_paths_test.dart`, `test/services/navigation/nav_track_progress_fusion_recording_test.dart`.

**Interfaces:**
- `OffTrailRouter.compute({…, List<List<Geographic>> preferredPaths = const []})`; `static const double OffTrailRouter.pathCostFactor = 0.35`.
- `NavTerrainWorkerIsolate.computeReroute({…, List<List<Geographic>> preferredPaths = const []})`; wire message gains `raw[10]` (`TransferableTypedData?`, flat `[lat, lon, lat, lon, …]` of all lines) and `raw[11]` (`List<int>?`, vertex count of each line).
- `NavTrackProgressController({…, List<List<ml.Geographic>> Function(ml.Geographic around)? resolvePreferredPaths})`.
- `NavMapSourcesController.pathLayerIds`, `static List<List<ml.Geographic>> pathsFromRenderedFeatures(List<ml.RenderedFeature> features, ml.Geographic around, {double radiusM = 3000, int maxVertices = 6000})`, `List<List<ml.Geographic>> collectPathsAround(ml.Geographic around)`.

**Current code:** `lib/services/navigation/nav_track_progress_controller.dart:312-321`:

```dart
    final peers =
        _resolvePeerObservations?.call(nowMs) ?? const <PeerGpsObservation>[];
    final fused = isRecording
        ? null
        : CooperativeGpsFusion.fuse(
            selfFix: selfFix,
            peers: peers,
            lastCoLocatedPeerIds: _lastCoLocatedPeerIds,
            nowMs: nowMs,
          );
```

Router heuristic and edge cost, `lib/util/navigation/off_trail_router.dart:524-590`:

```dart
    final maxOffTrailSpeedMs =
        0.6 * (isCycling ? 32.0 : 7.5) / 3.6; // fastest possible Tobler off-trail
    final minCostPerMeter = mode == OffTrailMode.minClimb
        ? (1.0 / maxOffTrailSpeedMs)
        : 1.0;
    ...
      if (mode == OffTrailMode.minClimb) {
        final vMs = 0.6 * toblerSpeedKmh(s, isCycling: isCycling) / 3.6;
        final baseSec = distM / math.max(0.15, vMs);
        final climbPenalty = 6.5 * math.max(0.0, dEle);
        final steepDescPenalty = s < -0.20 ? 2.0 * dEle.abs() : 0.0;
        return (baseSec + climbPenalty + steepDescPenalty) * hazardMult;
      } else {
        return (distM + 1.0 * math.max(0.0, dEle)) * hazardMult;
      }
```

Smoothing calls `:688-719` (`_smoothPathSafely(...)` then `_chaikinSmoothSafely(..., passes: 2, ...)`), `_canShortcut` `:1540-1590`, worker `'reroute'` decode `:594-602` and `OffTrailRouter.compute(...)` call `:612-623`; sync fallback in the controller `:893-916`.

**Constants:**

| Constant | Value | Why |
|---|---|---|
| `pathCostFactor` | 0.35 | main plan; a path cell costs 35 % of open ground, so a path 2.5× longer than the straight line still wins — about what a person does on a steep, brushy slope |
| path raster step | `cellSize × 0.5` | every crossed cell is marked (Nyquist on a 15–35 m grid) |
| heuristic scale | `minCostPerMeter × 0.35` when any path cell exists | keeps A* admissible (never over-estimates) so the result is still optimal |
| `radiusM` | 3 000 m | main plan's „3 km box”, as a cache radius |
| `maxVertices` | 6 000 | caps the message size (6 000 × 16 bytes ≈ 94 kB) and rasterising time |
| path layers | `roads_other`, `roads_tunnels_other`, `roads_bridges_other`, `roads_minor` | Protomaps schema of the app's style (Correction 4) |
| kept kinds | `kind == 'path'`; `kind == 'other'` except `kind_detail == 'pier'`; `kind == 'minor_road' && kind_detail == 'track'` | footpaths and forest tracks; not service roads, not piers |

**Edge cases:** paths only apply offline (`tryValhalla == false`); online stays Valhalla (main plan). Paths that are entirely outside the grid are skipped; blocked (obstacle) cells are never marked as path. Chaikin corner-cutting is skipped when the smoothed line has a vertex on a path, otherwise it would cut the corner where a path turns (up to 25 % of each leg). String-pulling may only shortcut across path vertices when the whole chord stays on path cells. No map (backgrounded, style not loaded) → the last cache is used. `featuresInRect` throws (layer id missing in a style) → caught, cache used.

**Must NOT change:** behaviour with `preferredPaths` empty (identical results, the existing router tests prove it); `computeHybridWithValhalla`; the online reroute.

- [ ] **Step 1: failing router test** `test/util/navigation/off_trail_router_paths_test.dart`:

```dart
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:wanderer/services/navigation/nav_map_sources_controller.dart';
import 'package:wanderer/util/navigation/eta_calculator.dart';
import 'package:wanderer/util/navigation/off_trail_router.dart';

// Local metric frame around a synthetic origin (45.0, 25.0), same projection
// as OffTrailRouter.compute uses.
const _lat0 = 45.0;
const _lon0 = 25.0;
final _mPerDegLon = 111320.0 * math.cos(_lat0 * math.pi / 180.0);

Geographic _geo(double x, double y) => Geographic(lat: _lat0 + y / 111320.0, lon: _lon0 + x / _mPerDegLon);
({double x, double y}) _xy(double lat, double lon) => (x: (lon - _lon0) * _mPerDegLon, y: (lat - _lat0) * 111320.0);

double _distToSeg(({double x, double y}) p, ({double x, double y}) a, ({double x, double y}) b) {
  final dx = b.x - a.x, dy = b.y - a.y;
  final len2 = dx * dx + dy * dy;
  final t = len2 == 0 ? 0.0 : (((p.x - a.x) * dx + (p.y - a.y) * dy) / len2).clamp(0.0, 1.0);
  final qx = a.x + t * dx, qy = a.y + t * dy;
  return math.sqrt((p.x - qx) * (p.x - qx) + (p.y - qy) * (p.y - qy));
}

void main() {
  // Trail: straight north-south line 600 m east of the user, y = -100 … 320.
  final trail = <NavTrackPoint>[
    for (var y = -100.0; y <= 320.0; y += 20.0)
      NavTrackPoint(
        lat: _geo(600, y).lat,
        lon: _geo(600, y).lon,
        ele: 1000.0,
        distanceM: y + 100.0,
        gradePct: 0.0,
      ),
  ];
  // Path: north 300 m from the user, then east 620 m (crosses the trail at y = 300).
  final pathXY = <({double x, double y})>[(x: 0, y: 0), (x: 0, y: 300), (x: 620, y: 300)];
  final path = [for (final p in pathXY) _geo(p.x, p.y)];

  OffTrailRerouteResult? route({List<List<Geographic>> paths = const []}) => OffTrailRouter.compute(
    userPos: _geo(0, 0),
    userEleM: 1000.0,
    trailPoints: trail,
    lastAlongTrackM: 100.0,
    sampler: (_, _) => 1000.0,
    mode: OffTrailMode.shortestSafe,
    preferredPaths: paths,
  );

  test('with a mapped path the route walks to the path and follows it', () {
    final r = route(paths: [path]);
    expect(r, isNotNull);
    final pts = [for (final p in r!.points) _xy(p.lat, p.lon)];
    final nearCorner = pts.map((p) => math.sqrt(p.x * p.x + (p.y - 300) * (p.y - 300))).reduce(math.min);
    expect(nearCorner, lessThan(40.0));
    final onPath = pts.where((p) {
      final d = math.min(_distToSeg(p, pathXY[0], pathXY[1]), _distToSeg(p, pathXY[1], pathXY[2]));
      return d <= 30.0;
    }).length;
    expect(onPath / pts.length, greaterThanOrEqualTo(0.7));
    expect(r.rejoinAlongTrackM, closeTo(400.0, 40.0));
  });

  test('without paths the route goes straight across (never near the path corner)', () {
    final r = route();
    expect(r, isNotNull);
    final pts = [for (final p in r!.points) _xy(p.lat, p.lon)];
    final nearCorner = pts.map((p) => math.sqrt(p.x * p.x + (p.y - 300) * (p.y - 300))).reduce(math.min);
    expect(nearCorner, greaterThan(150.0));
  });

  test('NaN path vertices are ignored', () {
    final r = route(paths: [
      [const Geographic(lat: double.nan, lon: 25.0), _geo(0, 300)],
    ]);
    expect(r, isNotNull);
  });

  group('pathsFromRenderedFeatures', () {
    RenderedFeature line(Map<String, Object?> props, List<List<double>> coords, {String type = 'LineString'}) =>
        RenderedFeature(
          id: null,
          properties: props,
          geometry: <String, Object?>{
            'type': type,
            'coordinates': type == 'LineString' ? coords : <Object?>[coords],
          },
        );

    final around = _geo(0, 0);
    final near = [
      [_geo(0, 0).lon, _geo(0, 0).lat],
      [_geo(0, 300).lon, _geo(0, 300).lat],
    ];
    final far = [
      [_geo(0, 5000).lon, _geo(0, 5000).lat],
      [_geo(0, 5300).lon, _geo(0, 5300).lat],
    ];

    test('keeps paths, "other" and tracks; drops piers, service roads and far lines', () {
      final out = NavMapSourcesController.pathsFromRenderedFeatures([
        line({'kind': 'path'}, near),
        line({'kind': 'other', 'kind_detail': 'pier'}, near),
        line({'kind': 'minor_road', 'kind_detail': 'service'}, near),
        line({'kind': 'minor_road', 'kind_detail': 'track'}, near, type: 'MultiLineString'),
        line({'kind': 'path'}, far),
      ], around);
      expect(out.length, 1, reason: 'the two kept near lines are the same geometry → deduped');
      expect(out.single.length, 2);
      expect(out.single.first.lat, closeTo(_lat0, 1e-9));
    });

    test('skips malformed geometry', () {
      final out = NavMapSourcesController.pathsFromRenderedFeatures([
        RenderedFeature(id: 1, properties: const {'kind': 'path'}, geometry: null),
        RenderedFeature(id: 2, properties: const {'kind': 'path'}, geometry: const {'type': 'LineString', 'coordinates': 'x'}),
        line({'kind': 'path'}, [
          [double.nan, 45.0],
          [25.0, 95.0],
        ]),
      ], around);
      expect(out, isEmpty);
    });
  });
}
```

- [ ] **Step 2: failing recording-fusion test** `test/services/navigation/nav_track_progress_fusion_recording_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/services/navigation/nav_track_progress_controller.dart';
import 'package:wanderer/util/navigation/cooperative_gps_fusion.dart';
import 'package:wanderer/util/navigation/dem_tile_grid.dart';

void main() {
  test('a recording fuses with a co-located group member (B4 feeds recordings too)', () {
    final now = DateTime.utc(2026, 11, 22, 10);
    final nowMs = now.millisecondsSinceEpoch;
    final c = NavTrackProgressController(
      isRecording: true,
      demGrid: DemTileGrid(),
      isActive: () => true,
      isFrozen: () => false,
      isOnline: () => false,
      isLiveConfigured: () => false,
      localeCode: () => 'ro',
      userAltitudeM: () => null,
      currentGeoFix: () => null,
      lastInterpolatedPosition: () => null,
      onAnimateMarkerTo: (_, _, _) {},
      onPushOffTrailSource: (_) {},
      onPushOffTrailGeoJson: (_) {},
      onOffTrailAlert: (_, _) {},
      resolvePeerObservations: (_) => <PeerGpsObservation>[
        PeerGpsObservation(memberId: 'peer-1', lat: 45.00009, lon: 25.0, accuracy: 5.0, updatedAtMs: nowMs - 2000),
      ],
      clock: () => now,
    );
    addTearDown(c.dispose);
    final fused = c.fuseIncomingFix(
      SelfGpsObservation(lat: 45.0, lon: 25.0, accuracy: 20.0, timestampMs: nowMs),
      rawAccuracy: 20.0,
      nowMs: nowMs,
    );
    expect(fused, isNotNull);
    expect(fused!.source, FusedGpsSource.cooperative);
    expect(c.effectiveGpsAccuracy.value, lessThan(20.0));
  });
}
```

- [ ] **Step 3: run both, expect failures**

Run: `cd app && flutter test test/util/navigation/off_trail_router_paths_test.dart test/services/navigation/nav_track_progress_fusion_recording_test.dart`
Expected: FAIL — `No named parameter with the name 'preferredPaths'`, `Member not found: 'pathsFromRenderedFeatures'`; the fusion test fails with `Expected: not null  Actual: <null>` (today's `isRecording ? null` guard).

- [ ] **Step 4: fusion guard.** `nav_track_progress_controller.dart:314-321` becomes:

```dart
    final fused = CooperativeGpsFusion.fuse(
      selfFix: selfFix,
      peers: peers,
      lastCoLocatedPeerIds: _lastCoLocatedPeerIds,
      nowMs: nowMs,
    );
```

The screen already gives the fused fix to the breadcrumb (`_navNotifier.onPosition(fix, …)`, `navigation_screen.dart:798`) and the raw `pos` to stats (`:814`), so with the guard gone the GPX stores the fused fix and the raw fix stays available for stats — no screen edit.

- [ ] **Step 5: router.** In `off_trail_router.dart`:

(a) class constant next to `_obstacleHaloMeters` (`:174`): `static const double pathCostFactor = 0.35;`

(b) `compute` parameter after `obstacles` (`:205`): `List<List<Geographic>> preferredPaths = const [],`

(c) after the obstacle mask block (after `:485`):

```dart
    // Optional preferred paths (mapped footpaths/tracks, offline only): cells a
    // path crosses cost [pathCostFactor] of open ground.
    Uint8List? pathMask;
    if (preferredPaths.isNotEmpty) {
      final mask = Uint8List(totalCells);
      var anyPathCell = false;
      final rasterStep = cellSize * 0.5;
      for (final line in preferredPaths) {
        for (var i = 0; i + 1 < line.length; i++) {
          final a = line[i];
          final b = line[i + 1];
          if (!a.lat.isFinite || !a.lon.isFinite || !b.lat.isFinite || !b.lon.isFinite) continue;
          final ax = toX(a.lon);
          final ay = toY(a.lat);
          final bx = toX(b.lon);
          final by = toY(b.lat);
          if (math.max(ax, bx) < minX ||
              math.min(ax, bx) > maxX ||
              math.max(ay, by) < minY ||
              math.min(ay, by) > maxY) {
            continue;
          }
          final dx = bx - ax;
          final dy = by - ay;
          final n = math.max(1, (math.sqrt(dx * dx + dy * dy) / rasterStep).ceil());
          for (var k = 0; k <= n; k++) {
            final x = ax + dx * k / n;
            final y = ay + dy * k / n;
            if (x < minX || x > maxX || y < minY || y > maxY) continue;
            final idx = yToRow(y) * cols + xToCol(x);
            if (blockedMask != null && blockedMask[idx] != 0) continue;
            mask[idx] = 1;
            anyPathCell = true;
          }
        }
      }
      if (anyPathCell) pathMask = mask;
    }
    bool onPathXY(double x, double y) =>
        pathMask != null && pathMask[yToRow(y) * cols + xToCol(x)] != 0;
```

(d) heuristic scale (`:526-528`):

```dart
    final minCostPerMeter =
        (mode == OffTrailMode.minClimb ? (1.0 / maxOffTrailSpeedMs) : 1.0) *
        (pathMask != null ? pathCostFactor : 1.0);
```

(e) `edgeCost` tail (`:581-589`):

```dart
      final pathFactor =
          (pathMask != null && pathMask[r0 * cols + c0] != 0 && pathMask[r1 * cols + c1] != 0)
          ? pathCostFactor
          : 1.0;
      if (mode == OffTrailMode.minClimb) {
        final vMs = 0.6 * toblerSpeedKmh(s, isCycling: isCycling) / 3.6;
        final baseSec = distM / math.max(0.15, vMs);
        final climbPenalty = 6.5 * math.max(0.0, dEle);
        final steepDescPenalty = s < -0.20 ? 2.0 * dEle.abs() : 0.0;
        return (baseSec + climbPenalty + steepDescPenalty) * hazardMult * pathFactor;
      } else {
        return (distM + 1.0 * math.max(0.0, dEle)) * hazardMult * pathFactor;
      }
```

(f) smoothing (`:688-719`): pass `onPathXY: pathMask != null ? onPathXY : null` to `_smoothPathSafely`, and replace the Chaikin assignment with:

```dart
    final followsPath =
        pathMask != null && smoothedCoords.any((p) => onPathXY(p.x, p.y));
    final curvedCoords = followsPath
        ? smoothedCoords
        : _chaikinSmoothSafely(
            smoothedCoords,
            passes: 2,
            stepM: math.max(6.0, cellSize * 0.4),
            eleAtXY: (x, y) => sampleWithFallback(toLat(y), toLon(x)),
            obstacles: projectedObstacles,
          );
```

(g) `_smoothPathSafely` gets `bool Function(double x, double y)? onPathXY,` and passes it to `_canShortcut`, which gets the same optional parameter and, right after the obstacle check:

```dart
    if (onPathXY != null) {
      var crossesPathVertex = false;
      for (var i = fromIdx + 1; i < toIdx; i++) {
        if (onPathXY(path[i].x, path[i].y)) {
          crossesPathVertex = true;
          break;
        }
      }
      if (crossesPathVertex) {
        final dx = b.x - a.x;
        final dy = b.y - a.y;
        final steps = math.max(2, (math.sqrt(dx * dx + dy * dy) / stepM).ceil());
        for (var i = 1; i < steps; i++) {
          final t = i / steps;
          if (!onPathXY(a.x + dx * t, a.y + dy * t)) return false;
        }
      }
    }
```

- [ ] **Step 6: worker.** `computeReroute` gets `List<List<Geographic>> preferredPaths = const [],` and the message gains two entries after `tryValhalla`:

```dart
    TransferableTypedData? packedPaths;
    List<int>? pathLengths;
    if (preferredPaths.isNotEmpty) {
      final total = preferredPaths.fold<int>(0, (n, l) => n + l.length);
      final flat = Float64List(total * 2);
      var o = 0;
      pathLengths = <int>[];
      for (final line in preferredPaths) {
        pathLengths.add(line.length);
        for (final g in line) {
          flat[o++] = g.lat;
          flat[o++] = g.lon;
        }
      }
      packedPaths = TransferableTypedData.fromList(<TypedData>[flat]);
    }
    _workerPort.send(<Object?>[
      reqId,
      'reroute',
      generation,
      userPos.lat,
      userPos.lon,
      userEleM,
      alongTrackM,
      mode.index,
      localeCode,
      tryValhalla,
      packedPaths,
      pathLengths,
    ]);
```

Worker side, after `final tryValhalla = raw[9] as bool;` (`:602`):

```dart
        final preferredPaths = <List<Geographic>>[];
        if (raw.length > 11 && raw[10] is TransferableTypedData && raw[11] is List) {
          final flat = (raw[10] as TransferableTypedData).materialize().asFloat64List();
          var o = 0;
          for (final n in (raw[11] as List).cast<int>()) {
            if (o + n * 2 > flat.length) break;
            preferredPaths.add(<Geographic>[
              for (var i = 0; i < n; i++) Geographic(lat: flat[o + i * 2], lon: flat[o + i * 2 + 1]),
            ]);
            o += n * 2;
          }
        }
```

and `preferredPaths: preferredPaths,` in the `OffTrailRouter.compute(...)` call (`:612-623`).

- [ ] **Step 7: controller.** New constructor parameter `List<List<ml.Geographic>> Function(ml.Geographic around)? resolvePreferredPaths,` (field `_resolvePreferredPaths`). In `recomputeOffTrailReroute`, after `final tryValhalla = …;` (`:854`):

```dart
    final preferredPaths = tryValhalla
        ? const <List<ml.Geographic>>[]
        : (_resolvePreferredPaths?.call(userPos) ?? const <List<ml.Geographic>>[]);
```

pass `preferredPaths: preferredPaths,` to `worker.computeReroute(...)` (`:870-878`) and to the synchronous `OffTrailRouter.compute(...)` (`:896-906`).

- [ ] **Step 8: map query.** In `nav_map_sources_controller.dart` (add `import 'package:flutter/widgets.dart' show Offset, WidgetsBinding;` — if the file already imports `package:flutter/foundation.dart`/`material.dart`, extend that import instead; `debugPrint` is already used):

```dart
  static const List<String> pathLayerIds = <String>[
    'roads_other',
    'roads_tunnels_other',
    'roads_bridges_other',
    'roads_minor',
  ];
  static const double pathCacheRadiusM = 3000.0;
  static const int maxPathVertices = 6000;

  final Map<String, List<ml.Geographic>> _pathCache = <String, List<ml.Geographic>>{};

  /// Mapped footpaths/tracks around [around] for the offline A* (C5): the
  /// rendered features on screen now, merged into a rolling cache so lines
  /// seen earlier (up to 3 km away) still count.
  List<List<ml.Geographic>> collectPathsAround(ml.Geographic around) {
    final controller = _mapController();
    if (controller != null && _isUiVisible()) {
      try {
        final view = WidgetsBinding.instance.platformDispatcher.views.first;
        final size = view.physicalSize / view.devicePixelRatio;
        final features = controller.featuresInRect(Offset.zero & size, layerIds: pathLayerIds);
        for (final line in pathsFromRenderedFeatures(features, around, maxVertices: maxPathVertices * 2)) {
          _pathCache[_lineKey(line)] = line;
        }
      } catch (e) {
        debugPrint('NavigationScreen: path query failed — $e');
      }
    }
    final kept = pathsFromRenderedFeatures(
      const <ml.RenderedFeature>[],
      around,
      extraLines: _pathCache.values,
    );
    _pathCache
      ..clear()
      ..addEntries(kept.map((l) => MapEntry(_lineKey(l), l)));
    return kept;
  }

  static String _lineKey(List<ml.Geographic> l) {
    String k(ml.Geographic g) => '${g.lat.toStringAsFixed(6)},${g.lon.toStringAsFixed(6)}';
    final a = k(l.first);
    final b = k(l.last);
    return a.compareTo(b) <= 0 ? '$a|$b|${l.length}' : '$b|$a|${l.length}';
  }

  static bool _keepPathFeature(Map<String, Object?> p) {
    final kind = p['kind'];
    final detail = p['kind_detail'];
    if (kind == 'path') return true;
    if (kind == 'other') return detail != 'pier';
    if (kind == 'minor_road') return detail == 'track';
    return false;
  }

  /// Pure parser (tested): LineString / MultiLineString in lon/lat, kept
  /// kinds only, valid vertices only, lines with a vertex within [radiusM],
  /// deduplicated (tiles split lines), nearest lines first up to
  /// [maxVertices] vertices in total.
  static List<List<ml.Geographic>> pathsFromRenderedFeatures(
    List<ml.RenderedFeature> features,
    ml.Geographic around, {
    double radiusM = pathCacheRadiusM,
    int maxVertices = maxPathVertices,
    Iterable<List<ml.Geographic>> extraLines = const <List<ml.Geographic>>[],
  }) {
    final candidates = <String, (double, List<ml.Geographic>)>{};
    void consider(List<ml.Geographic> line) {
      if (line.length < 2) return;
      var best = double.infinity;
      for (final g in line) {
        final d = ml.SphericalGreatCircle(around).distanceTo(g);
        if (d < best) best = d;
      }
      if (best > radiusM) return;
      candidates[_lineKey(line)] = (best, line);
    }

    List<ml.Geographic>? parseLine(Object? coords) {
      if (coords is! List) return null;
      final out = <ml.Geographic>[];
      for (final c in coords) {
        if (c is! List || c.length < 2 || c[0] is! num || c[1] is! num) continue;
        final lon = (c[0] as num).toDouble();
        final lat = (c[1] as num).toDouble();
        if (!lat.isFinite || !lon.isFinite || lat.abs() > 85.05 || lon.abs() > 180.0) continue;
        out.add(ml.Geographic(lat: lat, lon: lon));
      }
      return out.length >= 2 ? out : null;
    }

    for (final f in features) {
      if (!_keepPathFeature(f.properties)) continue;
      final geom = f.geometry;
      if (geom == null) continue;
      final type = geom['type'];
      final coords = geom['coordinates'];
      if (type == 'LineString') {
        final l = parseLine(coords);
        if (l != null) consider(l);
      } else if (type == 'MultiLineString' && coords is List) {
        for (final part in coords) {
          final l = parseLine(part);
          if (l != null) consider(l);
        }
      }
    }
    extraLines.forEach(consider);

    final sorted = candidates.values.toList()..sort((a, b) => a.$1.compareTo(b.$1));
    final out = <List<ml.Geographic>>[];
    var vertices = 0;
    for (final (_, line) in sorted) {
      if (vertices + line.length > maxVertices) break;
      out.add(line);
      vertices += line.length;
    }
    return out;
  }
```


- [ ] **Step 9: run, expect a pass**

Run: `cd app && flutter test test/util/navigation/off_trail_router_paths_test.dart test/services/navigation/nav_track_progress_fusion_recording_test.dart test/util/navigation/smart_navigation_test.dart test/services/navigation/nav_terrain_worker_isolate_test.dart test/services/navigation/nav_track_progress_controller_test.dart`
Expected: `All tests passed!`

- [ ] **Step 10: analyze**

Run: `cd app && flutter analyze lib/util/navigation/off_trail_router.dart lib/services/navigation/nav_terrain_worker_isolate.dart lib/services/navigation/nav_track_progress_controller.dart lib/services/navigation/nav_map_sources_controller.dart test/util/navigation/off_trail_router_paths_test.dart test/services/navigation/nav_track_progress_fusion_recording_test.dart`
Expected: `No issues found!`

**References:** maplibre 0.3.7 `MapController.featuresInRect(Rect, {List<String>? layerIds})` and `RenderedFeature {id, properties, geometry}` (`maplibre_platform_interface-0.3.7/lib/src/map_controller.dart:136`, `queried_layer.dart:8-30`); Protomaps basemap layer schema (`roads` source-layer, `kind` / `kind_detail`) — docs.protomaps.com/basemaps/layers; A* admissibility — Hart, Nilsson, Raphael 1968 (any heuristic ≤ the true cost keeps A* optimal).

## Task C6: no coasting or tether while you stand still (T9)

**Files:** `lib/services/navigation/nav_track_progress_controller.dart`; new test `test/services/navigation/nav_track_progress_coaster_test.dart`.

**Interfaces:**
- New optional constructor parameters: `int? Function(Duration window)? recentSteps` (contract C-3, wired to `_powerEngine.recentSteps` at Integration) and `bool Function()? isUserStill` (wired to `() => _powerEngine.isStatsFrozen`, Contract notes).
- New public `SelfGpsObservation? positionForReports({int? nowMs})` — the last own fix when ≤ 60 s old, else null (reports, photos, SOS; Integration).
- Constants on `NavTrackProgressController`: `motionWindow`, `tetherMinOwnFixAgeMs`, `tetherCoLocatedM`, `tetherCoLocatedWindowMs`, `tetherDriftBaseM`, `tetherDriftMps`, `metersPerStep`, `reportFixMaxAgeMs`.

**Current code:** `lib/services/navigation/nav_track_progress_controller.dart:352-405`:

```dart
  void onCoasterTick() {
    if (!_isActive() || isRecording || _paceCoaster == null) return;
    final nowMs = _clock().millisecondsSinceEpoch;
    final rawSelf = _latestRawSelfFix?.call();

    // Only activate groupTether / autonomous coasting when own GPS fix is >6s old.
    if (rawSelf != null &&
        (nowMs - rawSelf.timestampMs) <= CooperativeGpsFusion.maxOwnFixAgeMs) {
      return;
    }

    final peers =
        _resolvePeerObservations?.call(nowMs) ?? const <PeerGpsObservation>[];
    final tethered = CooperativeGpsFusion.fuse(
      selfFix: rawSelf,
      peers: peers,
      lastCoLocatedPeerIds: _lastCoLocatedPeerIds,
      nowMs: nowMs,
    );

    if (tethered != null && tethered.source == FusedGpsSource.groupTether) {
      _lastCoLocatedPeerIds = tethered.coLocatedPeerIds;
      _effectiveGpsAccuracy.value = tethered.accuracy;
      _gpsSignalState.value = GpsSignalState.cooperative;
      _onAnimateMarkerTo(tethered.lat, tethered.lon, tethered.accuracy);
      final matcher = _trackMatcher;
      if (matcher != null) {
        final detail = matcher.matchDetailed(
          tethered.geographic,
          accuracy: tethered.accuracy,
        );
        if (detail != null) {
          _lastMatchedAlongTrackM = detail.alongTrackMeters;
          _liveTrackMeters.value = detail.alongTrackMeters;
          _etaNotifier.value = _etaCalculator?.compute(detail.alongTrackMeters);
        }
      }
      return;
    }

    final coast = _paceCoaster!.tickCoasting(
      nowMs,
      _etaCalculator?.paceFactor ?? 1.0,
      _isFrozen(),
    );
    if (coast == null) return;

    _gpsSignalState.value = GpsSignalState.coasting;
    _effectiveGpsAccuracy.value = coast.effectiveAccuracyM;
    _lastMatchedAlongTrackM = coast.effectiveAlongM;
    _liveTrackMeters.value = coast.effectiveAlongM;
    _etaNotifier.value = _etaCalculator?.compute(coast.effectiveAlongM);
    _onAnimateMarkerTo(coast.lat, coast.lon, coast.effectiveAccuracyM);
  }
```

`fuseIncomingFix` `:307-329` (verbatim in C5's Current code). `GpsPaceCoaster.interpolateAt(double alongM)` returns `({double lat, double lon, double ele, double slopeRatio})` (`util/navigation/gps_pace_coaster.dart:247`).

**Constants:**

| Constant | Value | Why |
|---|---|---|
| `motionWindow` | 15 s | main plan („steps in the last 15 s > 0”); ≈ 20 steps when walking |
| `tetherMinOwnFixAgeMs` | 30 000 | main plan (≥ 30 s, not 6 s): short gaps are bridged by coasting on the trail |
| `tetherCoLocatedM` | 30 m | main plan (peer within 30 m of the user at the last own fix) |
| `tetherCoLocatedWindowMs` | 30 000 | the peer's sample must be from within 30 s of that own fix (G2 raises peer freshness to 30 s) |
| `tetherDriftBaseM` + `tetherDriftMps` | 30 m + 1.5 m/s × own-fix age | two people walking together at ≤ 5.4 km/h can't be further apart than this; a peer beyond it has walked away and is not my position |
| `metersPerStep` | 0.9 m | main plan; a long mountain stride is 0.6–0.8 m, 0.9 m is a ceiling |
| `reportFixMaxAgeMs` | 60 000 | main plan (≤ 60 s) |

**Edge cases:** no step counter and no `isUserStill` (tests, old wiring) → legacy behaviour (tether/coast as today, coasting still stops when frozen). No own fix yet → never tether (no co-location known). `recentSteps` returns a negative or absurd value → treated as moving only when `> 0`; the cap uses `max(0, steps)`. Cap below the coaster's own along → the marker is drawn at the cap; the coaster's internal along keeps running (it is reconciled at the next real fix, Open questions).

**Must NOT change:** `GpsPaceCoaster`, `CooperativeGpsFusion`, the per-fix path (`applyNavMatchDetail` behaviour on a real fix), `syncCoasterTimer`.

- [ ] **Step 1: write the failing test** `test/services/navigation/nav_track_progress_coaster_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:wanderer/models/trail.dart';
import 'package:wanderer/services/navigation/nav_track_progress_controller.dart';
import 'package:wanderer/util/navigation/cooperative_gps_fusion.dart';
import 'package:wanderer/util/navigation/dem_tile_grid.dart';
import 'package:wanderer/util/navigation/gps_pace_coaster.dart';

// Synthetic trail: straight north from (45.0, 25.0), 21 points ~100 m apart.
Trail _trail() {
  final gpx = Gpx()
    ..trks = <Trk>[
      Trk(trksegs: <Trkseg>[
        Trkseg(trkpts: <Wpt>[
          for (var i = 0; i <= 20; i++) Wpt(lat: 45.0 + i * 0.0009, lon: 25.0, ele: 1000.0),
        ]),
      ]),
    ];
  return Trail.empty().copyWith(id: 'c6', name: 'A - B', expand: TrailExpand(gpx: gpx));
}

const _terrace = ml.Geographic(lat: 45.0045, lon: 25.0); // ~501 m along

class _Rig {
  _Rig({required this.steps, this.still}) {
    controller = NavTrackProgressController(
      isRecording: false,
      demGrid: DemTileGrid(),
      isActive: () => true,
      isFrozen: () => false,
      isOnline: () => false,
      isLiveConfigured: () => false,
      localeCode: () => 'ro',
      userAltitudeM: () => 1000.0,
      currentGeoFix: () => _terrace,
      lastInterpolatedPosition: () => null,
      onAnimateMarkerTo: (lat, lon, _) => markerMoves.add(ml.Geographic(lat: lat, lon: lon)),
      onPushOffTrailSource: (_) {},
      onPushOffTrailGeoJson: (_) {},
      onOffTrailAlert: (_, _) {},
      latestRawSelfFix: () => lastRaw,
      resolvePeerObservations: (_) => peers,
      recentSteps: steps,
      isUserStill: still,
      clock: () => now,
    );
    controller.initTrailNavigation(_trail(), isCycling: false, localDemArchives: const <String>[], spawnWorker: false);
  }

  final int? Function(Duration window)? steps;
  final bool Function()? still;
  late final NavTrackProgressController controller;
  DateTime now = DateTime.utc(2026, 11, 22, 12, 15);
  SelfGpsObservation? lastRaw;
  List<PeerGpsObservation> peers = const <PeerGpsObservation>[];
  final markerMoves = <ml.Geographic>[];

  int get nowMs => now.millisecondsSinceEpoch;

  void ownFix(ml.Geographic g, {double accuracy = 9.0}) {
    lastRaw = SelfGpsObservation(lat: g.lat, lon: g.lon, accuracy: accuracy, timestampMs: nowMs);
    controller.fuseIncomingFix(lastRaw!, rawAccuracy: accuracy, nowMs: nowMs);
    controller.handleNavMatchFix(
      geo.Position(
        latitude: g.lat, longitude: g.lon, timestamp: now, accuracy: accuracy, altitude: 1000.0,
        altitudeAccuracy: 3.0, heading: 0.0, headingAccuracy: 5.0, speed: 0.0, speedAccuracy: 0.3,
      ),
      g,
      effectiveAccuracy: accuracy,
      nowMs: nowMs,
    );
  }

  PeerGpsObservation peerAt(double northM) => PeerGpsObservation(
    memberId: 'peer-1',
    lat: _terrace.lat + northM / 111320.0,
    lon: _terrace.lon,
    accuracy: 6.0,
    updatedAtMs: nowMs - 1000,
  );

  void ticks(int n) {
    for (var i = 0; i < n; i++) {
      now = now.add(const Duration(seconds: 1));
      controller.onCoasterTick();
    }
  }
}

void main() {
  test('12:15 replay: still at the terrace, no fix for 5 min, peer 300 m away → dot stays, state good', () {
    final rig = _Rig(steps: (_) => 0);
    addTearDown(rig.controller.dispose);
    rig.peers = [rig.peerAt(5.0)]; // co-located when the last fix arrives
    rig.ownFix(_terrace, accuracy: 9.0);
    rig.markerMoves.clear();
    final stateBefore = rig.controller.gpsSignalState.value;

    rig.ticks(1);
    rig.peers = [rig.peerAt(300.0)];
    for (var i = 0; i < 299; i++) {
      rig.peers = [rig.peerAt(300.0)]; // fresh sample each second
      rig.ticks(1);
    }

    expect(rig.markerMoves, isEmpty);
    expect(rig.controller.gpsSignalState.value, stateBefore);
    expect(rig.controller.gpsSignalState.value, GpsSignalState.good);
    expect(rig.controller.lastMatchedAlongTrackM, closeTo(500.9, 30.0));
  });

  test('walking without fixes: coasting distance is capped by steps × 0.9 m', () {
    final rig = _Rig(steps: (_) => 10);
    addTearDown(rig.controller.dispose);
    rig.ownFix(_terrace);
    final anchorAlong = rig.controller.lastMatchedAlongTrackM!;
    rig.ticks(60);
    expect(rig.controller.gpsSignalState.value, GpsSignalState.coasting);
    expect(rig.markerMoves, isNotEmpty);
    final movedM = (rig.markerMoves.last.lat - _terrace.lat) * 111320.0;
    expect(movedM, lessThanOrEqualTo(10.0 * 0.9 + 1.0));
    expect(rig.controller.lastMatchedAlongTrackM!, lessThanOrEqualTo(anchorAlong + 9.0 + 3.0));
  });

  test('tether only after 30 s and only to the peer that was next to me', () {
    final rig = _Rig(steps: (_) => 12);
    addTearDown(rig.controller.dispose);
    rig.peers = [rig.peerAt(8.0)];
    rig.ownFix(_terrace);
    for (var i = 0; i < 10; i++) {
      rig.peers = [rig.peerAt(8.0 + i * 1.2)];
      rig.ticks(1);
    }
    expect(rig.controller.gpsSignalState.value, GpsSignalState.coasting, reason: '10 s: coast, not tether');
    for (var i = 10; i < 40; i++) {
      rig.peers = [rig.peerAt(8.0 + i * 1.2)];
      rig.ticks(1);
    }
    expect(rig.controller.gpsSignalState.value, GpsSignalState.cooperative, reason: '40 s, peer ~56 m ≤ 30 + 1.5×40');
  });

  test('a co-located peer that walked away is not a tether target', () {
    final rig = _Rig(steps: (_) => 12);
    addTearDown(rig.controller.dispose);
    rig.peers = [rig.peerAt(5.0)];
    rig.ownFix(_terrace);
    for (var i = 0; i < 40; i++) {
      rig.peers = [rig.peerAt(300.0)];
      rig.ticks(1);
    }
    expect(rig.controller.gpsSignalState.value, GpsSignalState.coasting);
  });

  test('no step counter: falls back to isUserStill', () {
    var still = true;
    final rig = _Rig(steps: (_) => null, still: () => still);
    addTearDown(rig.controller.dispose);
    rig.ownFix(_terrace);
    rig.markerMoves.clear();
    rig.ticks(60);
    expect(rig.markerMoves, isEmpty);
    still = false;
    rig.ticks(5);
    expect(rig.markerMoves, isNotEmpty);
    expect(rig.controller.gpsSignalState.value, GpsSignalState.coasting);
  });

  test('positionForReports: the raw own fix while ≤ 60 s old', () {
    final rig = _Rig(steps: (_) => 0);
    addTearDown(rig.controller.dispose);
    rig.ownFix(_terrace, accuracy: 9.0);
    rig.ticks(30);
    final p = rig.controller.positionForReports();
    expect(p, isNotNull);
    expect(p!.lat, _terrace.lat);
    expect(p.accuracy, 9.0);
    rig.ticks(31);
    expect(rig.controller.positionForReports(), isNull);
  });
}
```

`GpsSignalState` comes from `gps_pace_coaster.dart`; if it lives elsewhere, import that file instead (the controller exposes `ValueListenable<GpsSignalState>`).

- [ ] **Step 2: run it, expect a failure**

Run: `cd app && flutter test test/services/navigation/nav_track_progress_coaster_test.dart`
Expected: FAIL — `No named parameter with the name 'recentSteps'` / `The method 'positionForReports' isn't defined`. (With those two lines removed, the 12:15 test fails on `expect(rig.markerMoves, isEmpty)`: today's coaster walks the dot up the trail at Tobler pace — the bug.)

- [ ] **Step 3: implement.** In `nav_track_progress_controller.dart`:

(a) constructor parameters after `resolveDio` (and after C3's `resolveDocumentsDirPath` if present):

```dart
    int? Function(Duration window)? recentSteps,
    bool Function()? isUserStill,
```

initializers `_recentSteps = recentSteps, _isUserStill = isUserStill,` and fields:

```dart
  final int? Function(Duration window)? _recentSteps;
  final bool Function()? _isUserStill;

  static const Duration motionWindow = Duration(seconds: 15);
  static const int tetherMinOwnFixAgeMs = 30000;
  static const double tetherCoLocatedM = 30.0;
  static const int tetherCoLocatedWindowMs = 30000;
  static const double tetherDriftBaseM = 30.0;
  static const double tetherDriftMps = 1.5;
  static const double metersPerStep = 0.9;
  static const int reportFixMaxAgeMs = 60000;

  SelfGpsObservation? _lastOwnFix;
  Set<String> _peersNearLastOwnFix = <String>{};
  double? _alongAtLastOwnFix;
```

(b) `fuseIncomingFix` — after `final peers = …` (`:313`) and before the fuse call, record the own fix and who was next to it:

```dart
    if (selfFix.lat.isFinite && selfFix.lon.isFinite) {
      _lastOwnFix = selfFix;
      final selfGeo = ml.Geographic(lat: selfFix.lat, lon: selfFix.lon);
      _peersNearLastOwnFix = <String>{
        for (final p in peers)
          if (p.lat.isFinite &&
              p.lon.isFinite &&
              (selfFix.timestampMs - p.updatedAtMs).abs() <= tetherCoLocatedWindowMs &&
              ml.SphericalGreatCircle(selfGeo).distanceTo(ml.Geographic(lat: p.lat, lon: p.lon)) <=
                  tetherCoLocatedM)
            p.memberId,
      };
    }
```

(c) `applyNavMatchDetail` — first line of the body:

```dart
    if (fusedSource != FusedGpsSource.groupTether && detail.alongTrackMeters.isFinite) {
      _alongAtLastOwnFix = detail.alongTrackMeters;
    }
```

(d) `onCoasterTick` (`:352-405`) becomes:

```dart
  void onCoasterTick() {
    if (!_isActive() || isRecording || _paceCoaster == null) return;
    final nowMs = _clock().millisecondsSinceEpoch;
    final rawSelf = _latestRawSelfFix?.call();

    // Own fix still fresh (≤ 6 s): nothing to bridge.
    if (rawSelf != null &&
        (nowMs - rawSelf.timestampMs) <= CooperativeGpsFusion.maxOwnFixAgeMs) {
      return;
    }

    // T9: a missing fix while standing still is not a weak signal — the
    // last position is still right. Do nothing.
    if (!_userIsMoving()) return;

    if (rawSelf != null && nowMs - rawSelf.timestampMs >= tetherMinOwnFixAgeMs) {
      final tethered = _tetherToCoLocatedPeer(rawSelf, nowMs);
      if (tethered != null) {
        _lastCoLocatedPeerIds = tethered.coLocatedPeerIds;
        _effectiveGpsAccuracy.value = tethered.accuracy;
        _gpsSignalState.value = GpsSignalState.cooperative;
        _onAnimateMarkerTo(tethered.lat, tethered.lon, tethered.accuracy);
        final matcher = _trackMatcher;
        if (matcher != null) {
          final detail = matcher.matchDetailed(
            tethered.geographic,
            accuracy: tethered.accuracy,
          );
          if (detail != null) {
            _lastMatchedAlongTrackM = detail.alongTrackMeters;
            _publishAlong(detail.alongTrackMeters);
            _etaNotifier.value = _etaCalculator?.compute(detail.alongTrackMeters);
          }
        }
        return;
      }
    }

    final coast = _paceCoaster!.tickCoasting(
      nowMs,
      _etaCalculator?.paceFactor ?? 1.0,
      _isFrozen(),
    );
    if (coast == null) return;

    var alongM = coast.effectiveAlongM;
    var lat = coast.lat;
    var lon = coast.lon;
    final cap = _coastCapAlongM(nowMs);
    if (cap != null && alongM > cap) {
      alongM = cap;
      final p = _paceCoaster!.interpolateAt(cap);
      lat = p.lat;
      lon = p.lon;
    }

    _gpsSignalState.value = GpsSignalState.coasting;
    _effectiveGpsAccuracy.value = coast.effectiveAccuracyM;
    _lastMatchedAlongTrackM = alongM;
    _publishAlong(alongM);
    _etaNotifier.value = _etaCalculator?.compute(alongM);
    _onAnimateMarkerTo(lat, lon, coast.effectiveAccuracyM);
  }

  /// Steps in the last 15 s when a counter exists; else the hardware
  /// still/moving flag; else (old wiring, tests) assume moving as before.
  bool _userIsMoving() {
    final steps = _recentSteps?.call(motionWindow);
    if (steps != null) return steps > 0;
    final still = _isUserStill?.call();
    if (still != null) return !still;
    return true;
  }

  /// Only peers that were within 30 m of me at my last own fix, and that are
  /// still within the distance two people walking together can drift apart.
  FusedGpsResult? _tetherToCoLocatedPeer(SelfGpsObservation self, int nowMs) {
    if (_peersNearLastOwnFix.isEmpty) return null;
    final ageS = (nowMs - self.timestampMs) / 1000.0;
    final maxDriftM = tetherDriftBaseM + tetherDriftMps * ageS;
    final selfGeo = ml.Geographic(lat: self.lat, lon: self.lon);
    final all =
        _resolvePeerObservations?.call(nowMs) ?? const <PeerGpsObservation>[];
    final candidates = <PeerGpsObservation>[
      for (final p in all)
        if (_peersNearLastOwnFix.contains(p.memberId) &&
            p.lat.isFinite &&
            p.lon.isFinite &&
            ml.SphericalGreatCircle(selfGeo).distanceTo(ml.Geographic(lat: p.lat, lon: p.lon)) <=
                maxDriftM)
          p,
    ];
    if (candidates.isEmpty) return null;
    final fused = CooperativeGpsFusion.fuse(
      selfFix: self,
      peers: candidates,
      lastCoLocatedPeerIds: _peersNearLastOwnFix,
      nowMs: nowMs,
    );
    return (fused != null && fused.source == FusedGpsSource.groupTether) ? fused : null;
  }

  /// Along-track ceiling for coasting: where the last own fix was matched
  /// plus the steps walked since × 0.9 m. Null without a step counter.
  double? _coastCapAlongM(int nowMs) {
    final anchor = _alongAtLastOwnFix;
    final own = _lastOwnFix;
    if (anchor == null || own == null) return null;
    final steps = _recentSteps?.call(Duration(milliseconds: max(0, nowMs - own.timestampMs)));
    if (steps == null) return null;
    return anchor + max(0, steps) * metersPerStep;
  }

  /// Contract for reports, photos and SOS (C6): the last raw own fix with
  /// its accuracy when ≤ 60 s old; null → the caller keeps its fallback.
  SelfGpsObservation? positionForReports({int? nowMs}) {
    final f = _lastOwnFix;
    if (f == null) return null;
    final now = nowMs ?? _clock().millisecondsSinceEpoch;
    if (now - f.timestampMs > reportFixMaxAgeMs) return null;
    return f;
  }
```

If C3 is not done yet, add `void _publishAlong(double alongM) => _liveTrackMeters.value = alongM;` now; C3 replaces its body. `max` is already imported from `dart:math` (`:2`).

- [ ] **Step 4: run, expect a pass**

Run: `cd app && flutter test test/services/navigation/nav_track_progress_coaster_test.dart test/services/navigation/nav_track_progress_controller_test.dart test/util/navigation/smart_navigation_test.dart`
Expected: `All tests passed!`

- [ ] **Step 5: analyze**

Run: `cd app && flutter analyze lib/services/navigation/nav_track_progress_controller.dart test/services/navigation/nav_track_progress_coaster_test.dart`
Expected: `No issues found!`

**References:** contract C-3 (`recentSteps`), main plan T9 and DF-2; `CooperativeGpsFusion.fuse` tether branch (`util/navigation/cooperative_gps_fusion.dart:80-140`).

## Task C7: a saved session can never brick the app (T5, Samsung)

**Files:** `lib/services/navigation/nav_session_persistence.dart` (validator, sink, restore + save validation); `lib/services/navigation/nav_track_progress_controller.dart` uses `NavSessionValidator.sanitizeRoute` (C3); new test `test/services/navigation/nav_session_restore_validation_test.dart`. The „Continui tura?” dialog is in `main.dart` (G4's file) → Integration notes, with exact code.

**Interfaces:**
- `typedef NavSessionIssueSink = void Function(String kind, String message, Map<String, Object?> data);` and top-level `NavSessionIssueSink navSessionIssueSink` (default → `CrashLog.instance.record(kind, message, data: data)`, contract C-7; tests replace it).
- `class NavSessionValidator` (static): `isValidLatLon`, `validEle`, `validTime`, `validMeters`, `validElapsedSeconds`, `validManeuverIndex`, `sanitizeWpt`, `cleanWaypoints`, `sanitizeRoute`, `isUsableRoute`.
- `NavResumeSeeds` gains `final List<String> issues` (default `const []`) and `final int droppedPoints` (default 0); `NavResumeSeeds.decode` gains `DateTime Function()? clock`.

**Current code:** `lib/services/navigation/nav_session_persistence.dart:56-92` (restore):

```dart
    final List<Wpt>? breadcrumb;
    if (slabPts.isNotEmpty) {
      breadcrumb = slabPts;
    } else {
      final resumePos =
          (resumeSession?.breadcrumbPolyline != null &&
              resumeSession!.breadcrumbPolyline!.isNotEmpty)
          ? PolylineUtil.decode(resumeSession.breadcrumbPolyline!)
          : null;
      final resumeElevations = resumeSession?.elevations;
      final resumeTimestamps = resumeSession?.timestampsUtc;
      breadcrumb = resumePos
          ?.mapIndexed(
            (i, pos) => Wpt(
              lat: pos.lat,
              lon: pos.lon,
              ele: (resumeElevations != null && i < resumeElevations.length)
                  ? resumeElevations[i]
                  : null,
              time: (resumeTimestamps != null && i < resumeTimestamps.length)
                  ? DateTime.fromMillisecondsSinceEpoch(resumeTimestamps[i])
                  : null,
            ),
          )
          .toList();
    }

    final statsSeed = resumeSession != null
        ? NavigationStatsSeed(
            distanceMeters: resumeSession.distanceMeters,
            elevationGainMeters: resumeSession.elevationGainMeters,
            elevationLossMeters: resumeSession.elevationLossMeters,
            elapsed: Duration(seconds: resumeSession.currentElapsedSeconds),
            pausedAccum: Duration(seconds: resumeSession.pausedAccumSeconds),
            isPaused: resumeSession.isPaused,
          )
        : null;
```

Save, `:222-260`:

```dart
    final slab = _slab;
    final usedSlab = slab != null;
    if (usedSlab) {
      slab.appendFromBreadcrumb(snapshot.breadcrumb);
    }

    final nowUtc = _clock().toUtc();
    final entity = ActiveNavigationEntity(
      ...
      breadcrumbPolyline: usedSlab
          ? ''
          : PolylineUtil.encode(
              snapshot.breadcrumb
                  .map((wpt) => ml.Geographic(lon: wpt.lon!, lat: wpt.lat!))
                  .toList(),
            ),
      elevations: usedSlab
          ? null
          : snapshot.breadcrumb.map((wpt) => wpt.ele ?? 0.0).toList(),
      timestampsUtc: usedSlab
          ? null
          : snapshot.breadcrumb
                .map(
                  (wpt) => (wpt.time ?? nowUtc).toUtc().millisecondsSinceEpoch,
                )
                .toList(),
      distanceMeters: snapshot.distanceMeters,
      elevationGainMeters: snapshot.elevationGainMeters,
      elevationLossMeters: snapshot.elevationLossMeters,
      currentElapsedSeconds: elapsedSec,
      pausedAccumSeconds: snapshot.pausedAccumSeconds,
      isPaused: snapshot.isPaused,
      updatedAtUtc: nowUtc,
    );
```

**Every saved number, and its rule (restore and save):**

| Saved value | Where | Valid when | Invalid on restore | Invalid on save |
|---|---|---|---|---|
| breadcrumb polyline | `breadcrumbPolyline` | decodes | try/catch → no polyline breadcrumb, issue `breadcrumb_polyline_unreadable` | encoded only from valid points (never throws) |
| breadcrumb lat / lon | polyline or slab record | finite, `|lat| ≤ 85.05`, `|lon| ≤ 180` | point dropped | point dropped (polyline) / written as NaN, which the slab already skips |
| breadcrumb elevation | `elevations[i]` / slab float32 | finite, −500…9 000 m | `ele = null` | `null` (slab) / `0.0` (polyline arrays, today's convention) |
| breadcrumb time | `timestampsUtc[i]` / slab uint32 | 2020-01-01 … now + 1 day, and `|ms| ≤ 8.64e15` (`DateTime` limit) | `time = null` | `null` → today's `nowUtc` fallback |
| `currentManeuverIndex` | entity | `0 ≤ i < maneuvers.length` | 0 (no maneuvers → null), issue | unchanged (int from the provider) |
| `distanceMeters` | entity | finite, 0…2 000 000 | 0, issue | last good value |
| `elevationGainMeters` / `LossMeters` | entity | finite, 0…200 000 | 0, issue | last good value |
| `currentElapsedSeconds` | entity | 0…2 592 000 (30 days) | 0, issue | last good value |
| `pausedAccumSeconds` | entity | 0…elapsed | clamped | clamped |
| route (`navResponseJson`) | entity | `isUsableRoute`: ≥ 2 shape points, every point valid, ≥ 1 maneuver, every `beginShapeIndex` in range, every `length` finite ≥ 0 | main.dart treats it as „no route” (silent drop, Integration) | not written here |
| route override | `active_route_override.json` | C3 `ActiveRouteOverride.fromJson` | file deleted, issue | `sanitizeRoute` before save |
| last position / along-track / camera | not saved (Correction 6) | — | camera starts from the route's first point, which `isUsableRoute` guarantees is valid | — |

**Constants:** `maxAbsLat = 85.05` (Web-Mercator limit; MapLibre throws/asserts beyond it, same as C-7 `isValidLatLon`), `maxAbsLon = 180`, `minEleM = −500` / `maxEleM = 9000` (Dead Sea to above Everest), `maxDistanceM = 2e6` (2 000 km: no hike), `maxGainLossM = 2e5`, `maxElapsedSeconds = 2 592 000` (30 days), `minTime = 2020-01-01 UTC` (older than the app), future slack 1 day (clock skew).

**Edge cases:** an all-invalid breadcrumb → empty list (the session continues with stats); the sink itself throwing → caught, never breaks restore; a slab whose file is unreadable → `readAllWaypoints` already returns `[]`; repeated invalid saves report once per session (`_reportedSaveIssue`).

**Must NOT change:** the entity schema (no ObjectBox change), the slab format, the dirty check, `clear`/`clearAndStop`.

- [ ] **Step 1: write the failing test** `test/services/navigation/nav_session_restore_validation_test.dart`:

```dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:wanderer/entities/active_navigation_entity.dart';
import 'package:wanderer/models/navigate_response.dart';
import 'package:wanderer/services/navigation/nav_session_persistence.dart';
import 'package:wanderer/store/breadcrumb_slab_store.dart';
import 'package:wanderer/util/geo/polyline.dart';

final _now = DateTime.utc(2026, 11, 22, 10);
final _response = NavigateResponse(
  maneuvers: const [
    NavigateManeuver(instruction: 'a', length: 0.1, beginShapeIndex: 0),
    NavigateManeuver(instruction: 'b', length: 0.0, beginShapeIndex: 1),
  ],
  shape: const [
    [45.0, 25.0],
    [45.001, 25.0],
  ],
);

ActiveNavigationEntity _row({
  String? polyline,
  List<double>? elevations,
  List<int>? timestamps,
  double distance = 1200,
  double gain = 80,
  double loss = 20,
  int elapsed = 1800,
  int paused = 60,
  int? maneuver = 1,
}) => ActiveNavigationEntity(
  obxId: 7,
  trailId: 't',
  currentManeuverIndex: maneuver,
  breadcrumbPolyline: polyline,
  elevations: elevations,
  timestampsUtc: timestamps,
  navResponseJson: jsonEncode(_response.toJson()),
  distanceMeters: distance,
  elevationGainMeters: gain,
  elevationLossMeters: loss,
  currentElapsedSeconds: elapsed,
  pausedAccumSeconds: paused,
  updatedAtUtc: _now,
);

void main() {
  late List<(String, String, Map<String, Object?>)> issues;
  late NavSessionIssueSink previousSink;

  setUp(() {
    issues = [];
    previousSink = navSessionIssueSink;
    navSessionIssueSink = (kind, message, data) => issues.add((kind, message, data));
  });

  tearDown(() => navSessionIssueSink = previousSink);

  NavResumeSeeds decode(ActiveNavigationEntity row, {BreadcrumbSlabStore? slab}) => NavResumeSeeds.decode(
    isRecording: false,
    response: _response,
    resumeSession: row,
    slab: slab,
    clock: () => _now,
  );

  final goodPts = <ml.Geographic>[
    for (var i = 0; i < 6; i++) ml.Geographic(lat: 45.0 + i * 0.0002, lon: 25.0),
  ];

  test('truncated polyline → no throw, no breadcrumb, one bad_session line', () {
    final enc = PolylineUtil.encode(goodPts);
    final seeds = decode(_row(polyline: enc.substring(0, enc.length - 2)));
    expect(seeds.breadcrumb ?? const <Wpt>[], isEmpty);
    expect(seeds.issues, contains('breadcrumb_polyline_unreadable'));
    expect(issues.where((i) => i.$1 == 'bad_session'), hasLength(1));
    expect(seeds.statsSeed!.distanceMeters, 1200);
  });

  test('NaN / infinite / absurd elevations become null, times out of range become null', () {
    final seeds = decode(_row(
      polyline: PolylineUtil.encode(goodPts),
      elevations: [1000, double.nan, double.infinity, -9999, 1004, 1005],
      timestamps: [
        _now.millisecondsSinceEpoch,
        0,
        _now.add(const Duration(days: 3)).millisecondsSinceEpoch,
        9000000000000000,
        _now.millisecondsSinceEpoch,
        _now.millisecondsSinceEpoch,
      ],
    ));
    final b = seeds.breadcrumb!;
    expect(b, hasLength(6));
    expect(b.map((w) => w.ele).toList(), [1000, null, null, null, 1004, 1005]);
    expect(b[1].time, isNull);
    expect(b[2].time, isNull);
    expect(b[3].time, isNull);
    expect(b[0].time, isNotNull);
  });

  test('out-of-range latitude in the polyline is dropped', () {
    final pts = [...goodPts, const ml.Geographic(lat: 89.5, lon: 25.0)];
    final seeds = decode(_row(polyline: PolylineUtil.encode(pts)));
    expect(seeds.breadcrumb, hasLength(6));
    expect(seeds.droppedPoints, 1);
    expect(issues, hasLength(1));
  });

  test('out-of-range latitude in the slab is dropped', () async {
    final dir = await Directory.systemTemp.createTemp('slab_');
    addTearDown(() => dir.delete(recursive: true));
    final slab = BreadcrumbSlabStore.forDirectory(dir);
    slab.appendFromBreadcrumb([
      Wpt(lat: 45.0, lon: 25.0, ele: 1000, time: _now),
      Wpt(lat: 120.0, lon: 25.0, ele: 1000, time: _now),
      Wpt(lat: 45.0002, lon: 25.0, ele: 1001, time: _now),
    ]);
    final seeds = decode(_row(polyline: ''), slab: slab);
    expect(seeds.breadcrumb, hasLength(2));
    expect(seeds.droppedPoints, 1);
  });

  test('NaN / negative / huge stats become 0; paused is clamped to elapsed', () {
    final seeds = decode(_row(distance: double.nan, gain: double.infinity, loss: -5, elapsed: 99999999, paused: 500));
    final s = seeds.statsSeed!;
    expect(s.distanceMeters, 0);
    expect(s.elevationGainMeters, 0);
    expect(s.elevationLossMeters, 0);
    expect(s.elapsed, Duration.zero);
    expect(s.pausedAccum, Duration.zero);
    expect(issues, hasLength(1));
  });

  test('maneuver index out of range → 0', () {
    expect(decode(_row(maneuver: 99)).maneuverIndex, 0);
    expect(decode(_row(maneuver: -3)).maneuverIndex, 0);
    expect(decode(_row(maneuver: 1)).maneuverIndex, 1);
  });

  test('a clean row reports nothing', () {
    final seeds = decode(_row(polyline: PolylineUtil.encode(goodPts)));
    expect(seeds.issues, isEmpty);
    expect(issues, isEmpty);
  });

  group('save', () {
    NavPersistSnapshot snap(List<Wpt> pts, {double distance = 100, int elapsed = 60}) => NavPersistSnapshot(
      breadcrumb: pts,
      currentManeuverIndex: 0,
      distanceMeters: distance,
      elevationGainMeters: 1,
      elevationLossMeters: 1,
      elapsedSeconds: elapsed,
      pausedAccumSeconds: 0,
      isPaused: false,
    );

    test('NaN points and stats never reach the row (polyline mode)', () {
      final saved = <ActiveNavigationEntity>[];
      final p = NavSessionPersistence(
        isRecording: false,
        trailId: 't',
        recordingCosting: null,
        sessionNavJson: null,
        saveSession: (e) {
          saved.add(e);
          return 1;
        },
        clearSession: () {},
        clock: () => _now,
      );
      p.persistNow(snap([Wpt(lat: 45.0, lon: 25.0, ele: 1000, time: _now)], distance: 250));
      expect(
        () => p.persistNow(snap([
          Wpt(lat: 45.0, lon: 25.0, ele: 1000, time: _now),
          Wpt(lat: double.nan, lon: 25.0, ele: 1000, time: _now),
          Wpt(lat: 45.0002, lon: 25.0, ele: double.nan, time: _now),
        ], distance: double.nan, elapsed: 61)),
        returnsNormally,
      );
      final row = saved.last;
      expect(PolylineUtil.decode(row.breadcrumbPolyline!), hasLength(2));
      expect(row.elevations, [1000, 0.0]);
      expect(row.distanceMeters, 250, reason: 'last good value');
      expect(issues, hasLength(1));
    });

    test('slab mode: invalid points are skipped, valid ones kept, cursor intact', () async {
      final dir = await Directory.systemTemp.createTemp('slab_save_');
      addTearDown(() => dir.delete(recursive: true));
      final slab = BreadcrumbSlabStore.forDirectory(dir);
      final p = NavSessionPersistence(
        isRecording: false,
        trailId: 't',
        recordingCosting: null,
        sessionNavJson: null,
        saveSession: (_) => 1,
        clearSession: () {},
        slab: slab,
        clock: () => _now,
      );
      final pts = <Wpt>[
        Wpt(lat: 45.0, lon: 25.0, ele: 1000, time: _now),
        Wpt(lat: 100.0, lon: 25.0, ele: 1000, time: _now),
      ];
      p.persistNow(snap(pts));
      pts.add(Wpt(lat: 45.0002, lon: 25.0, ele: 1001, time: _now));
      p.persistNow(snap(pts, elapsed: 61));
      final back = slab.readAllWaypoints();
      expect(back.map((w) => w.lat), [45.0, 45.0002]);
    });
  });

  group('isUsableRoute', () {
    test('valid route', () => expect(NavSessionValidator.isUsableRoute(_response), isTrue));

    test('NaN or out-of-range shape point', () {
      expect(
        NavSessionValidator.isUsableRoute(_response.copyWith(shape: const [
          [45.0, 25.0],
          [double.nan, 25.0],
        ])),
        isFalse,
      );
      expect(
        NavSessionValidator.isUsableRoute(_response.copyWith(shape: const [
          [45.0, 25.0],
          [91.0, 25.0],
        ])),
        isFalse,
      );
    });

    test('maneuver pointing outside the shape', () {
      expect(
        NavSessionValidator.isUsableRoute(_response.copyWith(maneuvers: const [
          NavigateManeuver(instruction: 'x', length: 0.1, beginShapeIndex: 5),
        ])),
        isFalse,
      );
    });
  });

  group('route override file', () {
    late Directory docs;
    setUp(() async {
      docs = await Directory.systemTemp.createTemp('override_');
      ActiveRouteOverrideStore.debugResetProcessState();
    });
    tearDown(() => docs.delete(recursive: true));

    File file() => File('${docs.path}/${ActiveRouteOverrideStore.fileName}');

    test('truncated JSON → null and deleted', () async {
      file().writeAsStringSync('{"reason":"alternatePath","points":[[45.0,25.0,1000],[45.0');
      expect(await ActiveRouteOverrideStore(directoryPath: docs.path).load(), isNull);
      expect(file().existsSync(), isFalse);
      expect(issues, hasLength(1));
    });

    test('out-of-range point → null and deleted', () async {
      file().writeAsStringSync(jsonEncode({
        'reason': 'alternatePath',
        'points': [
          [45.0, 25.0, 1000],
          [95.0, 25.0, 1000],
        ],
      }));
      expect(await ActiveRouteOverrideStore(directoryPath: docs.path).load(), isNull);
      expect(file().existsSync(), isFalse);
    });

    test('NaN-like elevation is repaired, not fatal', () async {
      file().writeAsStringSync(jsonEncode({
        'reason': 'alternatePath',
        'points': [
          [45.0, 25.0, 1000],
          [45.001, 25.0, null],
          [45.002, 25.0, 1010],
        ],
      }));
      final o = await ActiveRouteOverrideStore(directoryPath: docs.path).load();
      expect(o, isNotNull);
      expect(o!.points.every((p) => p.ele.isFinite && p.distanceM.isFinite), isTrue);
      expect(o.points[1].ele, closeTo(1005, 0.01));
    });
  });
}
```

`NavigateResponse` is a freezed class, so `copyWith` exists.

- [ ] **Step 2: run it, expect a failure**

Run: `cd app && flutter test test/services/navigation/nav_session_restore_validation_test.dart`
Expected: FAIL — compile errors (`Undefined name 'navSessionIssueSink'`, `No named parameter with the name 'clock'` on `decode`, `Undefined name 'NavSessionValidator'`). With only those added, the first test throws `RangeError (index): Invalid value` from `PolylineUtil.decode` — the brick.

- [ ] **Step 3: implement** in `nav_session_persistence.dart` (imports to add: `dart:collection' show ListBase`, `package:flutter/foundation.dart' show debugPrint, visibleForTesting`, `package:wanderer/util/crash_log.dart'`, `package:wanderer/util/navigation/eta_calculator.dart'`):

```dart
typedef NavSessionIssueSink = void Function(
  String kind,
  String message,
  Map<String, Object?> data,
);

void _defaultIssueSink(String kind, String message, Map<String, Object?> data) {
  CrashLog.instance.record(kind, message, data: data);
}

/// Where restore/save problems are reported (contract C-7). Tests replace it.
NavSessionIssueSink navSessionIssueSink = _defaultIssueSink;

void _report(String message, Map<String, Object?> data) {
  try {
    navSessionIssueSink('bad_session', message, data);
  } catch (e) {
    debugPrint('nav session issue sink failed — $e');
  }
}

/// Plausibility rules for everything a navigation session saves (C7).
class NavSessionValidator {
  const NavSessionValidator._();

  static const double maxAbsLat = 85.05;
  static const double maxAbsLon = 180.0;
  static const double minEleM = -500.0;
  static const double maxEleM = 9000.0;
  static const double maxDistanceM = 2e6;
  static const double maxGainLossM = 2e5;
  static const int maxElapsedSeconds = 30 * 24 * 3600;
  static const int _maxDateMs = 8640000000000000;
  static final DateTime minTime = DateTime.utc(2020);

  static bool isValidLatLon(double? lat, double? lon) =>
      lat != null &&
      lon != null &&
      lat.isFinite &&
      lon.isFinite &&
      lat.abs() <= maxAbsLat &&
      lon.abs() <= maxAbsLon;

  static double? validEle(double? e) =>
      (e != null && e.isFinite && e >= minEleM && e <= maxEleM) ? e : null;

  static DateTime? validTime(DateTime? t, DateTime now) {
    if (t == null) return null;
    if (t.isBefore(minTime) || t.isAfter(now.add(const Duration(days: 1)))) return null;
    return t;
  }

  static DateTime? validTimeMs(int? ms, DateTime now) {
    if (ms == null || ms.abs() > _maxDateMs) return null;
    return validTime(DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true), now);
  }

  static bool validMeters(double v, double max) => v.isFinite && v >= 0.0 && v <= max;

  static bool validElapsedSeconds(int s) => s >= 0 && s <= maxElapsedSeconds;

  static int? validManeuverIndex(int? index, int maneuverCount) {
    if (index == null) return null;
    if (maneuverCount <= 0) return null;
    return (index < 0 || index >= maneuverCount) ? 0 : index;
  }

  /// Null when the position is unusable; otherwise a copy with bad
  /// elevation/time removed.
  static Wpt? sanitizeWpt(Wpt w, DateTime now) {
    if (!isValidLatLon(w.lat, w.lon)) return null;
    return Wpt(lat: w.lat, lon: w.lon, ele: validEle(w.ele), time: validTime(w.time, now));
  }

  static List<Wpt> cleanWaypoints(List<Wpt> pts, DateTime now) => <Wpt>[
    for (final w in pts)
      if (sanitizeWpt(w, now) case final ok?) ok,
  ];

  /// Drops invalid vertices, repairs elevation (neighbour interpolation),
  /// recomputes cumulative distance from 0 and grade. < 2 points → [].
  static List<NavTrackPoint> sanitizeRoute(List<NavTrackPoint> route) {
    final pts = <NavTrackPoint>[
      for (final p in route)
        if (isValidLatLon(p.lat, p.lon)) p,
    ];
    if (pts.length < 2) return const <NavTrackPoint>[];
    final eles = <double?>[for (final p in pts) validEle(p.ele)];
    final known = <int>[for (var i = 0; i < eles.length; i++) if (eles[i] != null) i];
    final cum = List<double>.filled(pts.length, 0.0);
    for (var i = 1; i < pts.length; i++) {
      cum[i] = cum[i - 1] + ml.SphericalGreatCircle(pts[i - 1].geographic).distanceTo(pts[i].geographic);
    }
    double eleAt(int i) {
      final e = eles[i];
      if (e != null) return e;
      if (known.isEmpty) return 0.0;
      int? before;
      int? after;
      for (final k in known) {
        if (k < i) before = k;
        if (k > i) {
          after = k;
          break;
        }
      }
      if (before == null) return eles[after!]!;
      if (after == null) return eles[before]!;
      final span = cum[after] - cum[before];
      final t = span > 0 ? (cum[i] - cum[before]) / span : 0.0;
      return eles[before]! + (eles[after]! - eles[before]!) * t;
    }

    final out = <NavTrackPoint>[];
    for (var i = 0; i < pts.length; i++) {
      final ele = eleAt(i);
      final seg = i == 0 ? 0.0 : cum[i] - cum[i - 1];
      final grade = i == 0
          ? 0.0
          : ((ele - out[i - 1].ele) / (seg > 1.0 ? seg : 1.0) * 100.0).clamp(-100.0, 100.0);
      out.add(NavTrackPoint(lat: pts[i].lat, lon: pts[i].lon, ele: ele, distanceM: cum[i], gradePct: grade));
    }
    return out;
  }

  /// Safe to open the navigation screen with (camera starts at shape.first).
  static bool isUsableRoute(NavigateResponse r) {
    if (r.shape.length < 2 || r.maneuvers.isEmpty) return false;
    for (final p in r.shape) {
      if (p.length < 2 || !isValidLatLon(p[0], p[1])) return false;
    }
    for (final m in r.maneuvers) {
      if (m.beginShapeIndex < 0 || m.beginShapeIndex >= r.shape.length) return false;
      if (!m.length.isFinite || m.length < 0) return false;
    }
    return true;
  }
}

/// Same length as [_source] (the slab's cursor counts positions), invalid
/// points replaced by a NaN point the slab already skips.
class _SanitizedWaypoints extends ListBase<Wpt> {
  _SanitizedWaypoints(this._source, this._now);
  final List<Wpt> _source;
  final DateTime _now;
  static final Wpt _skip = Wpt(lat: double.nan, lon: double.nan);

  @override
  int get length => _source.length;

  @override
  set length(int newLength) => throw UnsupportedError('read-only view');

  @override
  Wpt operator [](int index) => NavSessionValidator.sanitizeWpt(_source[index], _now) ?? _skip;

  @override
  void operator []=(int index, Wpt value) => throw UnsupportedError('read-only view');
}
```

`NavResumeSeeds`: add to the constructor `this.issues = const <String>[], this.droppedPoints = 0,` and the fields `final List<String> issues; final int droppedPoints;`. `decode` (`:34-102`) becomes:

```dart
  static NavResumeSeeds decode({
    required bool isRecording,
    required NavigateResponse response,
    ActiveNavigationEntity? resumeSession,
    String? freshRecordingCosting,
    BreadcrumbSlabStore? slab,
    DateTime Function()? clock,
  }) {
    final now = (clock ?? DateTime.now)().toUtc();
    final issues = <String>[];
    var dropped = 0;

    final sessionNavJson = isRecording
        ? null
        : (resumeSession?.navResponseJson ?? jsonEncode(response.toJson()));
    final rawManeuver = resumeSession?.currentManeuverIndex;
    final maneuverIndex = NavSessionValidator.validManeuverIndex(rawManeuver, response.maneuvers.length);
    if (rawManeuver != null && maneuverIndex != rawManeuver) issues.add('maneuver_index');
    final activeRowObxId = resumeSession?.obxId ?? 0;
    final recordingCosting = resumeSession?.recordingCosting ?? freshRecordingCosting;

    final slabPts = resumeSession != null
        ? (slab?.readAllWaypoints() ?? const <Wpt>[])
        : const <Wpt>[];
    if (resumeSession == null) {
      slab?.clear();
    }

    List<Wpt>? breadcrumb;
    if (slabPts.isNotEmpty) {
      breadcrumb = NavSessionValidator.cleanWaypoints(slabPts, now);
      dropped += slabPts.length - breadcrumb.length;
      if (dropped > 0) {
        // The slab's append cursor counts records; rewrite it so the cursor
        // matches the cleaned breadcrumb (else new points would be skipped).
        slab?.clear();
        slab?.appendFromBreadcrumb(breadcrumb);
      }
    } else {
      final poly = resumeSession?.breadcrumbPolyline;
      List<ml.Geographic>? resumePos;
      if (poly != null && poly.isNotEmpty) {
        try {
          resumePos = PolylineUtil.decode(poly);
        } catch (_) {
          issues.add('breadcrumb_polyline_unreadable');
          resumePos = null;
        }
      }
      final resumeElevations = resumeSession?.elevations;
      final resumeTimestamps = resumeSession?.timestampsUtc;
      if (resumePos != null) {
        final raw = resumePos
            .mapIndexed(
              (i, pos) => Wpt(
                lat: pos.lat,
                lon: pos.lon,
                ele: (resumeElevations != null && i < resumeElevations.length)
                    ? NavSessionValidator.validEle(resumeElevations[i])
                    : null,
                time: (resumeTimestamps != null && i < resumeTimestamps.length)
                    ? NavSessionValidator.validTimeMs(resumeTimestamps[i], now)
                    : null,
              ),
            )
            .toList();
        breadcrumb = NavSessionValidator.cleanWaypoints(raw, now);
        dropped += raw.length - breadcrumb.length;
      }
    }

    NavigationStatsSeed? statsSeed;
    if (resumeSession != null) {
      double meters(double v, double max, String name) {
        if (NavSessionValidator.validMeters(v, max)) return v;
        issues.add(name);
        return 0.0;
      }

      final distance = meters(resumeSession.distanceMeters, NavSessionValidator.maxDistanceM, 'distance');
      final gain = meters(resumeSession.elevationGainMeters, NavSessionValidator.maxGainLossM, 'gain');
      final loss = meters(resumeSession.elevationLossMeters, NavSessionValidator.maxGainLossM, 'loss');
      var elapsed = resumeSession.currentElapsedSeconds;
      if (!NavSessionValidator.validElapsedSeconds(elapsed)) {
        issues.add('elapsed');
        elapsed = 0;
      }
      final paused = resumeSession.pausedAccumSeconds.clamp(0, elapsed);
      statsSeed = NavigationStatsSeed(
        distanceMeters: distance,
        elevationGainMeters: gain,
        elevationLossMeters: loss,
        elapsed: Duration(seconds: elapsed),
        pausedAccum: Duration(seconds: paused),
        isPaused: resumeSession.isPaused,
      );
    }

    if (issues.isNotEmpty || dropped > 0) {
      _report('restore dropped invalid values', <String, Object?>{
        'issues': List<String>.from(issues),
        'droppedPoints': dropped,
      });
    }

    return NavResumeSeeds(
      sessionNavJson: sessionNavJson,
      maneuverIndex: maneuverIndex,
      breadcrumb: breadcrumb,
      statsSeed: statsSeed,
      activeRowObxId: activeRowObxId,
      recordingCosting: recordingCosting,
      issues: List<String>.unmodifiable(issues),
      droppedPoints: dropped,
    );
  }
```

`NavSessionPersistence`: fields `double _goodDistance = 0, _goodGain = 0, _goodLoss = 0; int _goodElapsed = 0; bool _reportedSaveIssue = false;` and `persistNow` from `final slab = _slab;` (`:222`) to the end of the entity becomes:

```dart
    final now = _clock();
    final nowUtc = now.toUtc();
    var saveIssues = 0;

    final slab = _slab;
    final usedSlab = slab != null;
    if (usedSlab) {
      slab.appendFromBreadcrumb(_SanitizedWaypoints(snapshot.breadcrumb, now));
    }

    List<Wpt> validPts = const <Wpt>[];
    if (!usedSlab) {
      validPts = NavSessionValidator.cleanWaypoints(snapshot.breadcrumb, now);
      saveIssues += snapshot.breadcrumb.length - validPts.length;
    }

    double goodMeters(double v, double max, double last) {
      if (NavSessionValidator.validMeters(v, max)) return v;
      saveIssues++;
      return last;
    }

    _goodDistance = goodMeters(snapshot.distanceMeters, NavSessionValidator.maxDistanceM, _goodDistance);
    _goodGain = goodMeters(snapshot.elevationGainMeters, NavSessionValidator.maxGainLossM, _goodGain);
    _goodLoss = goodMeters(snapshot.elevationLossMeters, NavSessionValidator.maxGainLossM, _goodLoss);
    if (NavSessionValidator.validElapsedSeconds(elapsedSec)) {
      _goodElapsed = elapsedSec;
    } else {
      saveIssues++;
    }
    final paused = snapshot.pausedAccumSeconds.clamp(0, _goodElapsed);

    if (saveIssues > 0 && !_reportedSaveIssue) {
      _reportedSaveIssue = true;
      _report('save skipped invalid values', <String, Object?>{'count': saveIssues});
    }

    final entity = ActiveNavigationEntity(
      obxId: _activeRowObxId,
      sessionType: isRecording ? ActiveSessionType.rec : ActiveSessionType.nav,
      trailId: isRecording ? null : trailId,
      recordingCosting: isRecording ? recordingCosting : null,
      navResponseJson: sessionNavJson,
      currentManeuverIndex: snapshot.currentManeuverIndex,
      breadcrumbPolyline: usedSlab
          ? ''
          : PolylineUtil.encode(
              validPts.map((wpt) => ml.Geographic(lon: wpt.lon!, lat: wpt.lat!)).toList(),
            ),
      elevations: usedSlab ? null : validPts.map((wpt) => wpt.ele ?? 0.0).toList(),
      timestampsUtc: usedSlab
          ? null
          : validPts.map((wpt) => (wpt.time ?? nowUtc).toUtc().millisecondsSinceEpoch).toList(),
      distanceMeters: _goodDistance,
      elevationGainMeters: _goodGain,
      elevationLossMeters: _goodLoss,
      currentElapsedSeconds: _goodElapsed,
      pausedAccumSeconds: paused,
      isPaused: snapshot.isPaused,
      updatedAtUtc: nowUtc,
    );
```

If `lib/util/crash_log.dart` (G5) does not exist yet: replace the `CrashLog.instance.record(...)` line by `debugPrint('[$kind] $message $data');`, drop that import, and leave `// TODO(wave-f-integration): route to CrashLog.instance.record (C-7)` above `_defaultIssueSink`.

- [ ] **Step 4: run, expect a pass**

Run: `cd app && flutter test test/services/navigation/nav_session_restore_validation_test.dart test/services/navigation/nav_session_persistence_test.dart`
Expected: `All tests passed!` (the second file is the existing persistence test; it proves dirty-check and clear are unchanged).

- [ ] **Step 5: analyze**

Run: `cd app && flutter analyze lib/services/navigation/nav_session_persistence.dart test/services/navigation/nav_session_restore_validation_test.dart`
Expected: `No issues found!`

**References:** contract C-7 (`CrashLog`, `CrashLoopGuard`, `isValidLatLon` limits); Web-Mercator latitude limit ±85.0511° — maplibre.org/maplibre-native docs (`LatLng` / projection); Dart `DateTime` range ±8.64e15 ms — api.dart.dev `DateTime`.

## Task C8: dot on the trail when the match is sure (DF-8)

**Files:** `lib/services/navigation/nav_track_progress_controller.dart`; new test `test/services/navigation/nav_display_snap_test.dart`.

**Interfaces (contract C-8):** `class DisplayPosition {lat, lon, accuracyM, snapped}` exactly as in the contract; `ValueListenable<DisplayPosition?> get displayPosition`; `void onFilteredFix(FilteredFix fix)`. Public helper `class DisplaySnapper` (same file) with `DisplayPosition update({required TrackMatchDetail detail, required ml.Geographic fix, required double accuracyM})`, `bool get isSnapped`, `void reset()`.

**Current code:** the matcher output used, `lib/util/route/track_position_matcher.dart:9-25`:

```dart
class TrackMatchDetail {
  const TrackMatchDetail({
    required this.isOffTrail,
    required this.alongTrackMeters,
    required this.crossTrackMeters,
    required this.matchedPoint,
    required this.segmentIndex,
    required this.consecutiveOffTrailFixes,
  });
```

`applyNavMatchDetail` start, `nav_track_progress_controller.dart:470-477`:

```dart
  void applyNavMatchDetail(
    TrackMatchDetail detail, {
    required ml.Geographic fix,
    required double effectiveAccuracy,
    required FusedGpsSource fusedSource,
    required int nowMs,
    EtaSnapshot? workerEta,
  }) {
```

**What „sure” means (Correction 5):** a fix counts as *consistent* when the matcher says not off-trail, `consecutiveOffTrailFixes == 0`, and the committed along-track advance since the previous fix is ≤ ground movement + 2 × accuracy + 10 m (no jump to another leg of a switchback). Three consistent fixes in a row **and** the fix within `max(15 m, accuracy)` of `matchedPoint` → snap. While snapped: leave immediately when the matcher says off-trail; otherwise leave after **2** fixes in a row farther than `max(25 m, 1.5 × accuracy)`.

**Constants:**

| Constant | Value | Why |
|---|---|---|
| `confirmFixes` | 3 | main plan (≥ 3 fixes) |
| `snapMinM` | 15 m | main plan `max(15 m, accuracy)` |
| `leaveMinM` / `leaveAccFactor` | 25 m / 1.5 | main plan hysteresis `max(25 m, 1.5 × accuracy)` |
| `leaveAfterFixes` | 2 | main plan |
| `jumpSlackM` | 10 m | matcher rounding on vertex changes |
| default accuracy | 15 m | when the fix carries none / NaN |

**Who feeds it:** every real matched fix (`applyNavMatchDetail`) → `DisplaySnapper.update`; coasting → `snapped: true` at the coaster's point (it IS on the trail); group tether → `snapped: false` at the tether point; `onFilteredFix` → direct unsnapped position when recording or before any matcher exists (otherwise the match path publishes). Non-finite values are never published. Breadcrumb, stats and pings keep the filtered fix (they don't read this).

**Must NOT change:** the matcher, `alongTrackMeters` / ETA, `_onAnimateMarkerTo` calls (kept until Integration switches the camera to this stream).

- [ ] **Step 1: failing test** `test/services/navigation/nav_display_snap_test.dart`:

```dart
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:wanderer/services/navigation/nav_track_progress_controller.dart';
import 'package:wanderer/util/route/track_position_matcher.dart';

// Straight synthetic trail north along lon 25.0; 1 m north = 1/111320 deg.
const _lon = 25.0;
final _mPerDegLon = 111320.0 * math.cos(45.0 * math.pi / 180.0);

ml.Geographic _at(double northM, {double eastM = 0}) =>
    ml.Geographic(lat: 45.0 + northM / 111320.0, lon: _lon + eastM / _mPerDegLon);

TrackMatchDetail _detail(double northM, double eastM, {bool offTrail = false, int consecutiveOff = 0}) =>
    TrackMatchDetail(
      isOffTrail: offTrail,
      alongTrackMeters: northM,
      crossTrackMeters: eastM.abs(),
      matchedPoint: _at(northM),
      segmentIndex: (northM / 100).floor(),
      consecutiveOffTrailFixes: consecutiveOff,
    );

void main() {
  test('±12 m zig-zag along the trail: after 3 fixes the dot stays on the line', () {
    final s = DisplaySnapper();
    final out = <DisplayPosition>[];
    for (var i = 0; i < 20; i++) {
      final north = i * 10.0;
      final east = i.isEven ? 12.0 : -12.0;
      out.add(s.update(detail: _detail(north, east), fix: _at(north, eastM: east), accuracyM: 10.0));
    }
    expect(out.take(2).every((p) => !p.snapped), isTrue);
    for (final p in out.skip(2)) {
      expect(p.snapped, isTrue);
      expect((p.lon - _lon).abs() * _mPerDegLon, lessThan(0.01));
    }
  });

  test('a real 60 m side step leaves the line after 2 fixes', () {
    final s = DisplaySnapper();
    for (var i = 0; i < 5; i++) {
      s.update(detail: _detail(i * 10.0, 3.0), fix: _at(i * 10.0, eastM: 3.0), accuracyM: 8.0);
    }
    expect(s.isSnapped, isTrue);
    final first = s.update(detail: _detail(50, 60), fix: _at(50, eastM: 60), accuracyM: 8.0);
    expect(first.snapped, isTrue, reason: 'one fix beyond 25 m is not enough');
    final second = s.update(detail: _detail(52, 61), fix: _at(52, eastM: 61), accuracyM: 8.0);
    expect(second.snapped, isFalse);
    expect((second.lon - _lon) * _mPerDegLon, closeTo(61.0, 0.5));
  });

  test('matcher off-trail leaves at once', () {
    final s = DisplaySnapper();
    for (var i = 0; i < 4; i++) {
      s.update(detail: _detail(i * 10.0, 2.0), fix: _at(i * 10.0, eastM: 2.0), accuracyM: 5.0);
    }
    final p = s.update(detail: _detail(40, 20, offTrail: true, consecutiveOff: 1), fix: _at(40, eastM: 20), accuracyM: 5.0);
    expect(p.snapped, isFalse);
  });

  test('an along-track jump (switchback leg change) resets the confidence', () {
    final s = DisplaySnapper();
    s.update(detail: _detail(0, 2), fix: _at(0, eastM: 2), accuracyM: 5.0);
    s.update(detail: _detail(10, 2), fix: _at(10, eastM: 2), accuracyM: 5.0);
    // Ground moved 10 m but along jumped 400 m.
    final p = s.update(detail: _detail(410, 2), fix: _at(20, eastM: 2), accuracyM: 5.0);
    expect(p.snapped, isFalse);
  });

  test('NaN accuracy uses 15 m and never publishes NaN', () {
    final s = DisplaySnapper();
    final p = s.update(detail: _detail(0, 5), fix: _at(0, eastM: 5), accuracyM: double.nan);
    expect(p.accuracyM, 15.0);
    expect(p.lat.isFinite && p.lon.isFinite, isTrue);
  });
}
```

- [ ] **Step 2: run it, expect a compile failure**

Run: `cd app && flutter test test/services/navigation/nav_display_snap_test.dart`
Expected: FAIL — `Undefined name 'DisplaySnapper'` / `'DisplayPosition' isn't a type`.

- [ ] **Step 3: implement.** In `nav_track_progress_controller.dart`, above the controller class:

```dart
/// Contract C-8: where the dot is drawn.
class DisplayPosition {
  const DisplayPosition({
    required this.lat,
    required this.lon,
    required this.accuracyM,
    required this.snapped,
  });
  final double lat;
  final double lon;
  final double accuracyM;
  final bool snapped; // true = projected on the trail
}

/// DF-8 hysteresis: snap the dot to the trail after 3 consistent matches
/// within max(15 m, accuracy); leave after 2 fixes beyond
/// max(25 m, 1.5 × accuracy), or at once when the matcher says off-trail.
class DisplaySnapper {
  static const int confirmFixes = 3;
  static const double snapMinM = 15.0;
  static const double leaveMinM = 25.0;
  static const double leaveAccFactor = 1.5;
  static const int leaveAfterFixes = 2;
  static const double jumpSlackM = 10.0;
  static const double defaultAccuracyM = 15.0;

  int _consistent = 0;
  int _beyond = 0;
  bool _snapped = false;
  double? _lastAlong;
  ml.Geographic? _lastFix;

  bool get isSnapped => _snapped;

  void reset() {
    _consistent = 0;
    _beyond = 0;
    _snapped = false;
    _lastAlong = null;
    _lastFix = null;
  }

  DisplayPosition update({
    required TrackMatchDetail detail,
    required ml.Geographic fix,
    required double accuracyM,
  }) {
    final acc = (accuracyM.isFinite && accuracyM > 0) ? accuracyM : defaultAccuracyM;
    final mp = detail.matchedPoint;
    final matchUsable = mp.lat.isFinite && mp.lon.isFinite && detail.alongTrackMeters.isFinite;
    final distToMatch = matchUsable ? ml.SphericalGreatCircle(fix).distanceTo(mp) : double.infinity;

    final prevFix = _lastFix;
    final prevAlong = _lastAlong;
    final stepM = prevFix == null ? 0.0 : ml.SphericalGreatCircle(prevFix).distanceTo(fix);
    final alongJump = (prevAlong == null || !matchUsable) ? 0.0 : (detail.alongTrackMeters - prevAlong).abs();
    final consistent = matchUsable &&
        !detail.isOffTrail &&
        detail.consecutiveOffTrailFixes == 0 &&
        alongJump <= stepM + 2.0 * acc + jumpSlackM;
    _lastFix = fix;
    _lastAlong = matchUsable ? detail.alongTrackMeters : null;
    _consistent = consistent ? _consistent + 1 : 0;

    if (_snapped) {
      final leaveM = math.max(leaveMinM, leaveAccFactor * acc);
      if (!matchUsable || detail.isOffTrail) {
        _leave();
      } else if (distToMatch > leaveM) {
        _beyond++;
        if (_beyond >= leaveAfterFixes) _leave();
      } else {
        _beyond = 0;
      }
    } else if (_consistent >= confirmFixes && distToMatch <= math.max(snapMinM, acc)) {
      _snapped = true;
      _beyond = 0;
    }

    return _snapped
        ? DisplayPosition(lat: mp.lat, lon: mp.lon, accuracyM: acc, snapped: true)
        : DisplayPosition(lat: fix.lat, lon: fix.lon, accuracyM: acc, snapped: false);
  }

  void _leave() {
    _snapped = false;
    _beyond = 0;
    _consistent = 0;
  }
}
```

Add `import 'dart:math' as math;` — the file already imports `dart:math show cos, max, min, pi, sqrt` (`:2`); use `max` there instead of `math.max` if you prefer one import (then write `max(leaveMinM, …)`).

In the controller:

```dart
  final DisplaySnapper _displaySnapper = DisplaySnapper();
  final ValueNotifier<DisplayPosition?> _displayPosition = ValueNotifier<DisplayPosition?>(null);

  /// Contract C-8: where the dot is drawn. Null before the first fix.
  ValueListenable<DisplayPosition?> get displayPosition => _displayPosition;

  void _publishDisplay(double lat, double lon, double accuracyM, {required bool snapped}) {
    if (!lat.isFinite || !lon.isFinite || lat.abs() > 85.05 || lon.abs() > 180.0) return;
    final acc = accuracyM.isFinite && accuracyM > 0 ? accuracyM : DisplaySnapper.defaultAccuracyM;
    _displayPosition.value = DisplayPosition(lat: lat, lon: lon, accuracyM: acc, snapped: snapped);
  }
```

Feed points:
- `applyNavMatchDetail`, right after the C6 `_alongAtLastOwnFix` lines:

```dart
    if (fix.lat.isFinite && fix.lon.isFinite) {
      final shown = _displaySnapper.update(detail: detail, fix: fix, accuracyM: effectiveAccuracy);
      _publishDisplay(shown.lat, shown.lon, shown.accuracyM, snapped: shown.snapped);
    }
```

- `onCoasterTick` tether branch, next to `_onAnimateMarkerTo(tethered.lat, …)`: `_publishDisplay(tethered.lat, tethered.lon, tethered.accuracy, snapped: false);`
- `onCoasterTick` coast branch, next to `_onAnimateMarkerTo(lat, lon, …)`: `_publishDisplay(lat, lon, coast.effectiveAccuracyM, snapped: true);`
- `replaceActiveRoute` (C3), after `_offTrailAlertGate = OffTrailAlertGate();`: `_displaySnapper.reset();`
- `dispose()`: `_displayPosition.dispose();`

- [ ] **Step 4: run, expect a pass**

Run: `cd app && flutter test test/services/navigation/nav_display_snap_test.dart test/services/navigation/nav_track_progress_controller_test.dart test/services/navigation/nav_track_progress_coaster_test.dart`
Expected: `All tests passed!`

- [ ] **Step 5: `onFilteredFix` (needs G1's `lib/util/navigation/nav_fix.dart`).** If that file exists, add `import 'package:wanderer/util/navigation/nav_fix.dart';` and:

```dart
  /// Contract C-8 feed, called by the per-fix handler (G1) with every
  /// FilteredFix. When navigating with a matcher the match path publishes
  /// the (possibly snapped) dot; recordings and the time before the trail
  /// loads get the filtered fix as it is.
  void onFilteredFix(FilteredFix fix) {
    if (!isRecording && _trackMatcher != null) return;
    _publishDisplay(fix.lat, fix.lon, fix.accuracyM, snapped: false);
  }
```

and append to `nav_display_snap_test.dart` (with `import 'package:wanderer/util/navigation/nav_fix.dart';` and `import 'package:wanderer/util/navigation/dem_tile_grid.dart';`):

```dart
  test('recording: onFilteredFix publishes the filtered fix unsnapped', () {
    final c = NavTrackProgressController(
      isRecording: true,
      demGrid: DemTileGrid(),
      isActive: () => true,
      isFrozen: () => false,
      isOnline: () => false,
      isLiveConfigured: () => false,
      localeCode: () => 'ro',
      userAltitudeM: () => null,
      currentGeoFix: () => null,
      lastInterpolatedPosition: () => null,
      onAnimateMarkerTo: (_, _, _) {},
      onPushOffTrailSource: (_) {},
      onPushOffTrailGeoJson: (_) {},
      onOffTrailAlert: (_, _) {},
    );
    addTearDown(c.dispose);
    c.onFilteredFix(FilteredFix(
      lat: 45.0,
      lon: 25.0,
      accuracyM: 6.0,
      time: DateTime.utc(2026, 11, 22),
      speedMps: 1.0,
      stationary: false,
    ));
    expect(c.displayPosition.value?.snapped, isFalse);
    expect(c.displayPosition.value?.lat, 45.0);
    c.onFilteredFix(FilteredFix(
      lat: double.nan,
      lon: 25.0,
      accuracyM: 6.0,
      time: DateTime.utc(2026, 11, 22),
      speedMps: 0.0,
      stationary: true,
    ));
    expect(c.displayPosition.value?.lat, 45.0, reason: 'NaN never published');
  });
```

If `nav_fix.dart` does not exist yet, skip this step; the exact method is in Integration notes.

- [ ] **Step 6: run and analyze**

Run: `cd app && flutter test test/services/navigation/nav_display_snap_test.dart && flutter analyze lib/services/navigation/nav_track_progress_controller.dart test/services/navigation/nav_display_snap_test.dart`
Expected: `All tests passed!` then `No issues found!`

**References:** main plan DF-8; HMM map matching (Newson & Krumm 2009) — why `matchedPoint` is a good snap target once the state is stable; contract C-8.

## Integration notes

Each item is a `// TODO(wave-f-integration)` the stream leaves at the named place (as a comment only; G3 does not edit those lines), with the exact code to apply at Integration.

1. **Constructor wiring** — `lib/routes/navigation_screen.dart`, the `NavTrackProgressController(` call (`:445-475`). Add after `resolveDio: () => ref.read(apiProvider),`:

```dart
      // Closures, not tear-offs: _powerEngine is created later (:528).
      recentSteps: (window) => _powerEngine.recentSteps(window),
      isUserStill: () => _powerEngine.isStatsFrozen,
      resolvePreferredPaths: _mapSources.collectPathsAround,
```

`recentSteps` exists once G1 A4 lands (contract C-3); until then pass only `isUserStill`. If G1 adds `bool get isHardwareMoving`, use `isUserStill: () => !_powerEngine.isHardwareMoving` instead.

2. **New route on the map** — `navigation_screen.dart` `initState`, right after the controller is built (`:475`):

```dart
    _trackProgress.activeRouteOverride.addListener(_onActiveRouteOverrideChanged);
```

new method next to `_initTrailNavigation` (`:850`):

```dart
  void _onActiveRouteOverrideChanged() {
    unawaited(_mapSources.setActiveRouteOverride(_trackProgress.activeRouteOverride.value));
  }
```

and in `dispose()` before `_trackProgress.dispose();` (`:2852`): `_trackProgress.activeRouteOverride.removeListener(_onActiveRouteOverrideChanged);`. Also the lock-screen / notification trail name: where the screen sets `location_tracking_notification_text_navigating(name)` (`:745-747`), use `_trackProgress.activeTrailName ?? trail.name` after a `switchTrail` (G6).

3. **Dot and camera from `displayPosition` (C8, owner G1)** — apply together with item 4, never alone (recordings would lose their dot):
   - controller construction: `onAnimateMarkerTo: (_, _, _) {},` (the controller still calls it; the stream drives the marker instead);
   - `initState`: `_trackProgress.displayPosition.addListener(_onDisplayPositionChanged);` with

```dart
  void _onDisplayPositionChanged() {
    final p = _trackProgress.displayPosition.value;
    if (p == null) return;
    _cameraFollow.animateMarkerTo(p.lat, p.lon, p.accuracyM);
  }
```

   and the matching `removeListener` in `dispose()`;
   - `NavCameraFollowController.onFix` (`services/navigation/nav_camera_follow_controller.dart:128-152`) gets `bool moveMarker = true,` and its `animateMarkerTo(lat, lon, accuracy);` line becomes `if (moveMarker) animateMarkerTo(lat, lon, accuracy);`; the per-fix handler calls `_cameraFollow.onFix(…, moveMarker: false)` (`navigation_screen.dart:815-822`).

4. **`onFilteredFix` feed (owner G1)** — in the per-fix handler, right after G1 has the `FilteredFix filtered` for this fix and before `_cameraFollow.onFix(`: `_trackProgress.onFilteredFix(filtered);`. If C8 Step 5 was skipped (no `nav_fix.dart` then), add the method from C8 Step 5 to the controller now.

5. **Reports, photos and SOS use the raw own fix (C6)** — `navigation_screen.dart`:
   - new helper next to `_currentGeoFix` (`:1174`):

```dart
  /// Reports, photos and SOS: the last raw accepted own fix (≤ 60 s), never
  /// the snapped / coasted dot.
  ml.Geographic? _reportGeoFix() {
    final raw = _trackProgress.positionForReports();
    if (raw != null) return ml.Geographic(lat: raw.lat, lon: raw.lon);
    return _currentGeoFix();
  }
```

   - `_openWazeReportSheet` (`:1736`): `final pos = _currentGeoFix();` → `final pos = _reportGeoFix();`; same in the photo/landmark capture path if it reads `_currentGeoFix()`.
   - `_sosLiveCandidates` (owner G4): its first candidate is the camera dot (`_cameraFollow.latestLat/Lon`); put the raw fix first:

```dart
    final report = _trackProgress.positionForReports();
    if (report != null) {
      out.add(
        SosFixCandidate(
          lat: report.lat,
          lon: report.lon,
          accuracy: report.accuracy,
          ele: report.ele ?? _lastKnownAltitudeM,
          at: DateTime.fromMillisecondsSinceEpoch(report.timestampMs),
          isLive: true,
        ),
      );
    } else if (camLat != null && camLon != null) {
      // … the existing camera candidate, unchanged …
    }
```

6. **„Continui tura?” after two crashes (C7, owner G4, needs G5's `CrashLoopGuard`)** — `lib/main.dart`, imports `package:wanderer/util/crash_loop_guard.dart'` and `package:wanderer/services/navigation/nav_session_persistence.dart' show ActiveRouteOverrideStore, NavSessionValidator;`.
   - `_maybeResume`, the no-route check (`:678-680`) becomes:

```dart
    if (response == null ||
        response.maneuvers.isEmpty ||
        response.shape.isEmpty ||
        !NavSessionValidator.isUsableRoute(response)) {
```

   - first statements of `_maybeResumeNavigation` (before `:710`):

```dart
    if (CrashLoopGuard.instance.isSafeStart) {
      final keep = await _askContinueAfterCrashes();
      if (keep == null) return; // no navigator yet: leave the row, ask next launch
      if (!keep) {
        await _clearSavedSessionAfterCrashes(store);
        return;
      }
      await _pushNavigationResume(row, response);
      return;
    }
```

   - the same block as the first statements of `_maybeResumeRecording` (before `:881`), with `await _pushRecordingResume(row);` in place of `_pushNavigationResume`;
   - the declined branch of the existing resume dialog (`:743-745`) gets `ActiveRouteOverrideStore.clearDocumentsInBackground();`;
   - new methods in the same `State` class:

```dart
  /// „Continui tura?” — shown instead of a silent resume when the two
  /// previous launches died within 30 s (CrashLoopGuard, C-7). Null when
  /// there is no navigator to ask on.
  Future<bool?> _askContinueAfterCrashes() async {
    final ctx = navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return null;
    return showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      builder: (dialogCtx) {
        final l10n = AppLocalizations.of(dialogCtx)!;
        return AlertDialog(
          title: Text(l10n.nav_continue_session_title),
          content: Text(l10n.nav_continue_session_body),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: Text(l10n.nav_continue_session_no),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: Text(l10n.nav_continue_session_yes),
            ),
          ],
        );
      },
    );
  }

  /// „Nu”: drop the saved session completely (no reinstall needed).
  Future<void> _clearSavedSessionAfterCrashes(Store store) async {
    active_nav.clear(store);
    ref.read(breadcrumbSlabStoreProvider)?.clear();
    ActiveRouteOverrideStore.clearDocumentsInBackground();
    unawaited(TraceletPositionSource.stopOrphanedTracking());
    await CrashLoopGuard.instance.markSessionCleared();
  }
```

7. **CrashLog sink** — if C7 shipped with the `debugPrint` default (G5's `crash_log.dart` was not there yet): in `nav_session_persistence.dart` replace the body of `_defaultIssueSink` by `CrashLog.instance.record(kind, message, data: data);` and add the import.

8. **Same validation for the group file and the nav trace (C7 bullet 4)** — G2's `group_session_store.dart` load and G1's nav-trace reader call `NavSessionValidator.isValidLatLon(lat, lon)` on every stored position and `NavSessionValidator.validTimeMs(ms, DateTime.now().toUtc())` on every timestamp; an invalid record is dropped and reported with `navSessionIssueSink('bad_session', '<file> dropped invalid values', {'dropped': n})`. Owners add this in their own load methods.

9. **G5's reroute guard** — if G5 wraps the synchronous reroute fallback (`recomputeOffTrailReroute`, `:893-917`) in a try/catch, keep C5's `preferredPaths:` argument inside the wrapped call.

## Verification checklist

Commands (from `app/`):

```bash
flutter test test/util/navigation/alternate_route_detector_test.dart \
  test/util/navigation/valhalla_route_to_point_test.dart \
  test/util/navigation/off_trail_router_paths_test.dart \
  test/services/navigation/nav_track_progress_worker_alt_route_test.dart \
  test/services/navigation/nav_track_progress_replace_route_test.dart \
  test/services/navigation/nav_track_progress_route_switch_test.dart \
  test/services/navigation/nav_track_progress_fusion_recording_test.dart \
  test/services/navigation/nav_track_progress_coaster_test.dart \
  test/services/navigation/nav_session_restore_validation_test.dart \
  test/services/navigation/nav_display_snap_test.dart \
  test/components/navigation/route_switch_banner_test.dart \
  test/services/navigation/nav_track_progress_controller_test.dart \
  test/services/navigation/nav_terrain_worker_isolate_test.dart \
  test/services/navigation/nav_session_persistence_test.dart \
  test/components/navigation/off_trail_sheet_test.dart \
  test/util/navigation/smart_navigation_test.dart
```

Expected: `All tests passed!`

```bash
flutter analyze lib/util/navigation/alternate_route_detector.dart \
  lib/util/navigation/off_trail_router.dart \
  lib/services/navigation/nav_terrain_worker_isolate.dart \
  lib/services/navigation/nav_track_progress_controller.dart \
  lib/services/navigation/nav_map_sources_controller.dart \
  lib/services/navigation/nav_session_persistence.dart \
  lib/components/navigation/route_switch_banner.dart \
  lib/components/navigation/off_trail_sheet.dart \
  lib/routes/navigation_screen.dart
```

Expected: `No issues found!`

- [ ] `git diff --stat` touches only G3's files (Ownership row) plus the new test files.
- [ ] `grep -n "isRo ?" lib/components/navigation/route_switch_banner.dart` → nothing (all copy via AppLocalizations).
- [ ] Simulator (after Integration), with the simulator's location set to a GPX that walks a parallel path 400 m beside a test trail (synthetic file, not field data):
  - after ~3 min off the trail, the blue „Altă potecă spre …” banner appears in place of the red one; „Schimbă ruta” draws the new line, the old trail turns faded, the turn-by-turn strip disappears, the off-trail alert stops;
  - kill the app and relaunch: the resumed session shows the new line again;
  - airplane mode: the offline question appears; „Da” → no off-trail notification for 30 min;
  - stand still (location fixed, no simulated movement) for 5 min: the dot does not move, the signal chip stays „good”;
  - walk straight along the trail with a ±12 m zig-zag GPX: the dot sits on the line; step 60 m aside: it leaves after two fixes;
  - offline reroute near a mapped footpath: the dashed suggestion follows the path instead of cutting across;
- [ ] Crash-loop dialog: with G5's guard, force two quick crashes during navigation (debug-only crash button or `kill -9` within 30 s of start, twice), relaunch → „Continui tura?”; „Nu” → the app opens on the map, no session; relaunch → no dialog.
- [ ] Corrupt-session drill: in a debug build, write NaN into `distanceMeters` and a truncated `breadcrumbPolyline` of the active row (ObjectBox admin or a test hook), relaunch → navigation opens, breadcrumb empty, stats 0, one `bad_session` line in the crash log.

## Open questions for the owner

**Answered by the owner on 2026-11-22:** question 2 — no turn-by-turn steps after „Schimbă ruta”, only the line, distance and ETA (default). Questions 1, 3, 4, 5 — defaults kept.

1. **Drop the „`candidate < rejoinCost + remaining`” rule?** It would reject exactly the T6 case (Correction 13). **Default:** drop it; DF-3 alone decides.
2. **Turn-by-turn steps after „Schimbă ruta”.** The Valhalla request uses `directions_type: none`, so the new route has no maneuvers and the strip is hidden. **Default:** hidden (the map line and the distance/ETA are enough); a later wave can request `directions_type: maneuvers` and feed them.
3. **ETA pace after a switch.** A new `EtaCalculator` starts with pace factor 1.0, losing the user's measured pace. **Default:** keep it simple (1.0); it re-learns within ~10 min. Alternative: copy `paceFactor` into the new calculator (needs a setter in `eta_calculator.dart`, not G3's file).
4. **Group along-track pings after a switch.** Members' „km on trail” is measured on each member's own active route, so after one member switches, distances are no longer comparable. **Default:** accept it (the group map shows positions, which stay correct); G2 can hide the km for members whose `trailId` differs.
5. **Coasting cap vs. the coaster's own position.** When steps cap the dot, `GpsPaceCoaster` keeps advancing internally until the next real fix reconciles it (≤ 3 fixes). **Default:** accept (only the drawn dot and ETA use the capped value); a clean fix needs a `capAlong` parameter in `gps_pace_coaster.dart` (G1's area).
