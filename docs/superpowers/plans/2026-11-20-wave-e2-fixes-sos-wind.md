# Wave E2 — Fixes after the Wave E verification, SOS info, start permissions, ridge wind Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **Execution in this repo:** Antigravity orchestrates; Claude Code verifies afterwards. Do **Step 0** serially, then run the six streams **in parallel**, each subagent editing ONLY the files its Ownership row gives it, tests written before code; then the **Integration** block. Nobody commits, pushes, deploys, runs `pod install` or touches `app/ios/Podfile.lock`. Nobody runs the Data run of the Wave E plan or sends anything to `trasee.skillfy.ro`.

**Goal:** Fix what the verification of Wave E found (one confirmed regression, three data-run blockers, a dozen smaller defects) and add the four things the owner asked for on 2026-11-20: coordinates and the Salvamont number stay visible after SOS is sent, the high-power Bluetooth SOS really stays high power, the app asks for notifications at start, and the ridge wind shows a believable number.

**Architecture:** Small targeted changes over Wave E's working tree (uncommitted on `feat/accounts`). No new dependency, no new migration, no new collection. The weather endpoint keeps its JSON shape and gains four fields.

**Tech Stack:** Flutter (Riverpod, `maplibre: 0.3.7`, `flutter_local_notifications 18.0.1`, `geolocator`), Kotlin/Swift BLE plugin, Go PocketBase v0.38, SvelteKit, Python 3 scripts.

**Spec:** `docs/superpowers/plans/2026-11-20-wave-e-map-data-polish.md` (still the reference for everything not changed here) plus the owner's message of 2026-11-20: „aș vrea când apeși SOS să apară în continuare coordonatele și numărul salvamontiștilor, și verifică dacă funcționează high BT, și când intri să solicite și notificările. De asemenea verifică vântul pe creastă, apar niște valori care nu coincid cu realitatea.”

## What the verification of Wave E found (2026-11-20)

Passed: `flutter analyze` 0 issues; `flutter test` 2789 passed, 1 skipped; `go vet` clean; Go packages `util`, `hooks`, `migrations` and the root search tests pass; web vitest (4 files) and `svelte-check` 0 errors; 18 Python script tests pass. Simulator (iPhone 17): zoom pill works (one tap = 2 levels), „Circuit” chip present, Salvamont badges small, the selected line has arrows and start/finish markers, satellite imagery of yesterday loads and toggles without a reload, the Romania lock holds at zoom 5, the trail page shows the photo credit and „Poți continua”, the author row is gone.

Findings, numbered for this plan:

| # | Severity | Finding | Fixed in |
|---|---|---|---|
| V1 | **Regression (confirmed on the simulator, two trails)** | On iOS neither the small map on the trail page nor the full-screen trail map frames the trail any more: both stay at zoom 18 on an empty patch (scale bar „20 m”). Cause: `minZoom`/`maxBounds` added to `TrailMap` (`trail_map.dart:186-187`) together with the success test of `fitBoundsReliably` (`reliable_fit_bounds.dart`, `if (controller.getCamera() != before) return;`). Measured with a temporary log line: after the first `fitBounds` the zoom is still 18.0 but the centre has moved (45.44547, 25.45640 → 45.45394, 25.44613), so the helper believes the fit applied and stops; the second attempt is the one that applies (zoom 17.03 and falling). Two temporary experiments, both files restored byte-identical afterwards: without the two options the map frames the trail; **with the options kept and the test changed to „the zoom moved”, it frames the trail too.** | F-A |
| V2 | **Blocks the Data run** | `scripts/enrich_trail_photos_commons.py:492` uploads with the form key `photos`, which **replaces** the whole field in PocketBase and deletes the old files. The new manual-manifest pass targets trails that already have photos, so it would wipe them. Appending needs `photos+`. | F-F |
| V3 | **Blocks the Data run** | `stitch_ways` lost the rule that turned the first way around when the second way attaches at its start, so routes whose first way is drawn backwards come out end-to-start (start pin, climb/descent, duration and arrows swapped). `keep_main_chain` returns the pieces in input order instead of walking order, so a GPX can still have its pieces out of order. | F-F |
| V4 | **Blocks the Data run** | `is_loop` is computed from the first and last point of the whole GPX, not of the kept chain: the plan's own example `am9qd3mslzxpuco` (second piece ends where the first starts) would be indexed as a Circuit. The server chain rule also has no minimum share: a recording with two 400 m pauses keeps only its longest third. | F-F |
| V5 | Important | Overlay stacking depends on the order of toggling: each layer added by the diff path goes right under the labels, above overlays that are already on, so „Poză din satelit” turned on after „Zăpadă” covers the snow. | F-A |
| V6 | Important | The Explore zoom pill is painted over the active-SOS banner (left part of the „112” row) and over the list when the sheet is pulled up. On the trail map the pill is not centre-left; it sits under the Navigate button on short screens. | F-A |
| V7 | Important | A GPS fix or saved location outside the Romania box makes Explore open on an arbitrary strip of the border at zoom 13. | F-A |
| V8 | Important | On Android 8–11 the Bluetooth permission is the location permission, so the start prompt asks for location a second time right after a refusal; on Android 11 the second refusal is permanent. | F-B |
| V9 | Important | `trailConnectionsProvider` is keyed by the whole `Trail`: a like/unlike creates a new key, refetches and makes the card collapse and reopen. | F-B |
| V10 | Important | Photos opened from the „Poze” strip show no credit. `source_url` is opened without checking it is http(s) (app and web); a non-string value in `photo_credits` breaks the trail page. | F-B, F-F |
| V11 | Important | `unpublish_long_trails.py` writes the list of unpublished ids only at the end; an error at trail 40 leaves 39 unpublished and no list. Its dry run can create the curator secret file. | F-F |
| V12 | Minor | „Circuit” before the server is redeployed: the list is empty (correct) but the map pins stay unfiltered, and the filter badge does not count the chip. | F-A |
| V13 | Minor | Fast taps on + add up to less than 2 levels each; the satellite hint covers the scale bar; the duration tile on the trail page truncates („3 h 24 …”); RainViewer failures are retried on every toggle and a malformed answer would break the style. | F-A |
| V14 | Minor | `data/trail_photos/` is ignored by git (`.gitignore:14`), so the manifest and its README never reach the repo; `trail-layer.ts:24, 37` still draws 9/5 px on the web trail page; the migration swallows save errors. | F-F |
| V15 | Correction to the Wave E plan | The „29,6 km · 3 h 52 min” trail is not a stale duration: it is a `route=mtb` relation and 3 h 52 min is the cycling time. Many trails on the server also start at the wrong end („Bușteni – Poiana Pichetul Roșu – Cabana Mălăiești” starts at 1742 m and descends to Bușteni), which is why several „Bran – …” and „Bușteni – …” trails all report „26 m de tine” when you stand at the hut. | F-F (direction), owner note (MTB) |

New requests, investigated:

- **SOS (N1).** Coordinates and Salvamont numbers exist only in the form shown before sending (`SosTriggerDialog`). „Sună 112” and „Anunță pe cei din apropiere” both close it. What stays on screen is `MyActiveSosBanner`: a status line, „112” and „Am rezolvat / Anulează SOS”. No coordinates, no Salvamont number, and the SOS button does nothing while an alert is active (`sos_flow.dart:32-33`, `navigation_screen.dart:1877`). The sending card and the failed card do not show them either.
- **High-power Bluetooth (N2), by reading the code; BLE cannot run in a simulator.** The first 3 minutes are right: Android advertises at `LOW_LATENCY` + `TX_POWER_HIGH`. After that the Dart side sends `group_normal`, which is `BALANCED` + **`TX_POWER_MEDIUM`**; the native mode `sos_sustained` (`BALANCED` + `TX_POWER_HIGH`, `BleProximityPlugin.kt:901-904`) is never selected, and a test pins the wrong value (`test/services/ble_mesh_engine_test.dart:149-155`). The burst restarts only when a peer writes a frame, not when a peer is merely seen. When the SOS is cancelled from navigation the radio drops to `LOW_POWER` while the 3-minute cancel broadcast is still running. An advertiser that takes more than 2 s to start is reported as a failure. Range on real phones needs the two-phone script at the end of this plan.
- **Notifications at start (N3).** Nothing asks at start today. iOS asks when the first notification is shown; Android 13+ when navigation or recording starts.
- **Ridge wind (N4), measured today at Vârful Omu (2505 m).** The server answered „Vânt pe creastă 109,9 km/h”. At that moment the forecast model gave 19 km/h at 10 m, gusts 46 km/h, 32 km/h at 800 hPa (1900 m) and 55 km/h at 700 hPa (2956 m), i.e. about 45 km/h at summit height. 109,9 was the 700 hPa wind at 01:00, 450 m above the summit: the code takes the **maximum of the whole day**, past hours included, from a fixed pressure level (`mountain_weather.go:361-371`). The „Sus la {time}” line uses another formula (`max(800 hPa, 700 hPa)`, `:426-428`), so the two numbers on the card disagree. After sunset the app sends no summit point at all, so the weather is fetched at the trailhead.

## Global Constraints

- All Global Constraints of the Wave E plan still apply, with **one exception**: stream **F-D** may edit `app/lib/services/ble/ble_mesh_engine.dart`, the BLE lines of `app/lib/routes/navigation_screen.dart` and `app/ios/Runner/BleProximityPlugin.swift`. `app/lib/services/sos/**` stays untouched by every stream.
- Only Step 0 edits arb files and annotated models and runs `flutter gen-l10n` / `build_runner`.
- No new dependency, no new permission, no migration, no ObjectBox change.
- Tests first. `flutter analyze` 0 issues, `go vet ./...`, `npx svelte-check --threshold error` clean at Integration.
- **The Data run of the Wave E plan must not be started before stream F-F is merged and verified.**
- No SOS is ever sent to the production server during tests or simulator passes. SOS screens are checked with widget tests and with the form opened but not submitted.

## Owner decisions (defaults in bold)

> **Confirmed by the owner on 2026-11-20: every default below, DF-1 through DF-6.** Streams treat every DF as decided. The two owner notes under the table (MTB badge, minimum zoom) are still open and are not built in this wave.

| # | Decision |
|---|---|
| DF-1 | **After an SOS is sent, the red banner also shows „Ești aici” with the coordinates (same format and copy button as the form), the altitude when known, the nearest Salvamont base with its phone, and a button „Salvamont 0725 826 668” next to „112”.** The same two phone buttons and the coordinates appear on the „Se trimite SOS…” card and on the failed card. Wave C's rule stays: „Sună 112” still sends the alert and closes the form. |
| DF-2 | **Ridge wind = wind at the height of the highest point of the trail** (interpolated between forecast levels), for the hour you arrive there, shown with the gusts: „Vânt pe creastă la 14:00: 45 km/h, rafale 46”. A second line appears only when a stronger hour is still ahead today: „Mai tare la 17:00: 60 km/h”. Past hours are never shown. The orange/red warning uses the larger of the two (thresholds stay 60 and 85 km/h). |
| DF-3 | **Order of the start prompts: location → notifications → Bluetooth**, each waiting for the previous answer. On Android 11 and older the Bluetooth step is skipped at start (there it is the location permission again); it is still asked when navigation or SOS needs it. |
| DF-4 | **The SOS broadcast keeps high transmit power for as long as the SOS is active** (after the first 3 minutes the interval relaxes, the power does not). It costs more battery; range matters more for someone waiting for help. |
| DF-5 | **Trail direction follows the OSM `from` → `to` tags** when the extractor can find the `from` place (a village, hut, peak, saddle or station with that name) near one end of the route; otherwise the order of the relation is kept. |
| DF-6 | **The map camera is free on the small, non-interactive trail-page map** (it only frames the trail); the Romania lock stays on every map the user can move. |

Owner notes, not built in this wave: (a) MTB routes are listed among hiking trails with cycling times; say if you want a „Bicicletă” badge or to hide them from Explore by default. (b) At the lowest zoom the iPhone shows Romania with a lot of Ukraine above it; `kRomaniaMinZoom` can be raised to 5.5 if that feels too loose.

## Contract changes

| What | Change |
|---|---|
| `GET /api/v1/live/trail/{id}/environment` → `weather` | `atArrival` gains `ridgeGustKmh` (number). `weather` gains `ridgeWindNowKmh`, `ridgeGustNowKmh` (the current hour) and `ridgeWindPeakTime` (`"HH:MM"`, Bucharest time, empty when no later hour is stronger). `ridgeWindPeakKmh` keeps its name but now means: the highest ridge wind (or gust) from the current hour to the end of today. `atArrival.ridgeWindKmh` keeps its name and now uses the interpolated value. Old apps keep working. |
| Open-Meteo request (server) | `hourly` += `wind_speed_850hPa, wind_gusts_10m, geopotential_height_850hPa, geopotential_height_800hPa, geopotential_height_700hPa`. |
| App → environment | `topLat`, `topLon`, `topEle` are sent whenever the highest point is known, also after sunset (then without `arriveAt`). |
| BLE MethodChannel `mode` | New wire value `sos_sustained` from Dart (Android already implements it; iOS treats it like `group_normal` for scanning). |

---

## Step 0 — orchestrator, serial

- [ ] **0.1 Baseline:** `cd app && flutter analyze && flutter test 2>&1 | tail -3`; `cd db && go vet ./... && go test ./services/env/... -count=1`; save the outputs.
- [ ] **0.2 arb keys** (`app_en.arb` template + `app_ro.arb`, then `flutter gen-l10n`):

| Key | EN | RO |
|---|---|---|
| `sos_active_here` | You are here | Ești aici |
| `sos_active_salvamont_national` (`{phone}`) | Salvamont {phone} | Salvamont {phone} |
| `sos_active_nearest_base` (`{name}`, `{phone}`) | Nearest base: {name} · {phone} | Cea mai apropiată bază: {name} · {phone} |
| `trail_weather_ridge_now` (`{time}`, `{wind}`, `{gust}`) | Ridge wind at {time}: {wind} km/h, gusts {gust} | Vânt pe creastă la {time}: {wind} km/h, rafale {gust} |
| `trail_weather_ridge_later` (`{time}`, `{wind}`) | Stronger at {time}: {wind} km/h | Mai tare la {time}: {wind} km/h |

  Change `trail_weather_at_top` to drop the wind (it moves to the ridge line): EN "At the top at {time}: {temp}° · rain {rain}%" / RO „Sus la {time}: {temp}° · ploaie {rain}%” (remove the `wind` placeholder from the template metadata). `trail_weather_ridge_wind` stays for old layouts but is no longer used.
- [ ] **0.3 Models.** In `app/lib/models/live/trail_environment_models.dart` add `ridgeGustKmh` (default 0) to the at-arrival model and `ridgeWindNowKmh`, `ridgeGustNowKmh` (default 0), `ridgeWindPeakTime` (default `''`) to the weather model, with the JSON names of the Contract table; if the file is freezed/json-annotated run `dart run build_runner build --delete-conflicting-outputs --build-filter="lib/models/live/trail_environment_models*.dart"`, otherwise edit the hand-written `fromJson`.
- [ ] **0.4** `cd app && flutter analyze` → 0 issues. Start the streams.

## Ownership

| Stream | Owns |
|---|---|
| **F-A** Map fixes | `app/lib/util/map/reliable_fit_bounds.dart`, `components/base/trail_map.dart`, `components/base/trail_collection_map.dart`, `util/map/overlay_style_diff.dart`, `routes/map_screen.dart`, `routes/trail_detail_map_screen.dart`, `provider/map_style_json_provider.dart`, `provider/trail/map_cluster_search_provider.dart`, `components/trail/page/trail_stats_row.dart`, `components/base/wanderer_attribution.dart`; tests under `test/util/map/`, `test/components/map/`, `test/routes/map_screen_sheet_gating_test.dart`, `test/provider/trail/map_cluster_tile_mode_test.dart` |
| **F-B** Trail page + start permissions | `provider/trail/trail_connections_provider.dart`, `components/trail/page/trail_connections_card.dart`, `models/photo_credit.dart`, `components/trail/page/trail_hero.dart`, `routes/photo_gallery_screen.dart`, `components/trail/page/trail_photo_strip.dart`, `actions/request_bluetooth_at_start.dart` (renamed, see B3), `components/base/wanderer_layout.dart`; tests `test/actions/`, `test/models/photo_credit_test.dart`, `test/components/trail/page/`, `test/provider/trail/trail_connections_provider_test.dart` |
| **F-C** SOS info stays visible | `components/navigation/sos_banner_and_dialog.dart`, `components/navigation/my_sos_overlay.dart`, `components/navigation/nav_live_overlays.dart`, `components/navigation/rescue_coordinates_and_signal_card.dart`; tests `test/components/navigation/my_sos_overlay_sending_test.dart`, `my_sos_expired_banner_test.dart`, new `my_sos_active_info_test.dart`, `test/routes/sos_shared_state_test.dart` |
| **F-D** Bluetooth SOS power | `app/lib/services/ble/ble_mesh_engine.dart`, `app/lib/routes/navigation_screen.dart` (`_syncBleRadioMode` only), `app/ios/Runner/BleProximityPlugin.swift` (`normalizeMode` only); tests `test/services/ble_mesh_engine_test.dart`, `test/services/sos/ble_shared_engine_test.dart` |
| **F-E** Ridge wind | `db/services/env/mountain_weather.go`, `db/services/env/weather_and_street_test.go`, new `db/services/env/ridge_wind.go` + `ridge_wind_test.go`, `app/lib/components/trail/trail_environment_section.dart`, `app/lib/util/trail/trail_time_check.dart`, `app/lib/components/trail/trail_panel.dart` (the arguments passed to the environment section only), `web/src/lib/components/trail/trail_environment_card.svelte`; tests `app/test/components/trail/trail_environment_section_test.dart`, `app/test/util/trail/trail_time_check_test.dart` |
| **F-F** Data scripts, Go and web fixes | `scripts/extract_romania_osm_trails.py`, `scripts/enrich_trail_photos_commons.py`, `scripts/unpublish_long_trails.py`, the three script test files, `db/util/polyline.go`, `db/util/polyline_tolerance_test.go`, `db/migrations/1793500000_trail_loop_photo_credits.go` (+ test), `web/src/lib/components/trail/trail_info_panel.svelte`, `web/src/lib/vendor/maplibre-layer-manager/trail-layer.ts`, `.gitignore`, `docs/superpowers/plans/2026-11-20-wave-e-map-data-polish.md` (Data run text only) |

---

## F-A — Map fixes (V1, V5, V6, V7, V12, V13)

### Task A1: the trail-page map frames the trail again (V1)

**Files:** `util/map/reliable_fit_bounds.dart`, `components/base/trail_map.dart`; Test new `test/util/map/reliable_fit_bounds_test.dart`.

- [ ] **Test first** — a fake controller that reproduces what was measured: its first `fitBounds` call moves only the centre (zoom stays 18), the second call applies the fit (zoom 11):

```dart
  test('a first call that only moves the centre is not taken for success', () async {
    final c = PartialFitController(centreOnlyFits: 1, fittedZoom: 11);
    await fitBoundsReliably(c, bounds: bounds);
    expect(c.fitCalls, 2);
    expect(c.getCamera().zoom, 11);
  });
  test('one attempt is enough when the first fit applies', () async {
    final c = PartialFitController(centreOnlyFits: 0, fittedZoom: 11);
    await fitBoundsReliably(c, bounds: bounds);
    expect(c.fitCalls, 1);
  });
  test('gives up after the attempt limit without throwing', () async {
    final c = PartialFitController(centreOnlyFits: 99, fittedZoom: 11);
    await fitBoundsReliably(c, bounds: bounds);
    expect(c.fitCalls, 8);
  });
```

  `PartialFitController implements ml.MapController` with `noSuchMethod` for everything but `getCamera`, `fitBounds` (count the call; for the first `centreOnlyFits` calls shift the centre by 0.01° and keep the zoom; afterwards set the zoom to `fittedZoom` and the centre to the middle of the bounds).
- [ ] Run → FAIL (today the loop returns after the first call because the camera "changed").
- [ ] **Implement** in `reliable_fit_bounds.dart`: `_kMaxAttempts` 5 → 8 and replace the success test with a zoom test:

```dart
  final startZoom = controller.getCamera().zoom;

  for (var attempt = 0; attempt < _kMaxAttempts; attempt++) {
    await controller.fitBoundsKeepingRotation(
      bounds: bounds,
      padding: padding,
      nativeDuration: nativeDuration,
    );
    await Future<void>.delayed(_kRetryDelay);

    // A fit that applied always changes the zoom of these maps (they start at
    // zoom 18 or at the country view). A centre-only move is what iOS does on
    // the first call when camera bounds are set, and is not a fit.
    if ((controller.getCamera().zoom - startZoom).abs() > 0.01) return;
  }
```

  Update the doc comment of the function to say this. A re-fit to bounds the camera already shows now costs the full 8 × 100 ms of harmless retries; that is acceptable (it happens off-screen, after a style reload).
- [ ] In `trail_map.dart:186-187` apply DF-6: `minZoom: widget.disabled ? 0 : kRomaniaMinZoom, maxBounds: widget.disabled ? null : romaniaCameraBounds(),`. The interactive full-screen map keeps the lock and relies on the fixed helper.
- [ ] Check the other callers of `fitBoundsReliably` listed in its header comment (`list_detail_map_screen.dart`, `list_detail_screen.dart`, `route_planner_screen.dart`, `settings_offline_regions_map_screen.dart`, `profile_trail_map_screen.dart`): they need no change, but run their tests.
- [ ] Run `cd app && flutter test test/util/map test/components/map` → PASS.

### Task A2: overlays keep the designed order (V5) and their credits

**Files:** `util/map/overlay_style_diff.dart`, `components/base/trail_collection_map.dart`, `components/base/wanderer_attribution.dart`; Tests `test/util/map/overlay_style_diff_test.dart`, `test/components/map/overlay_diff_swap_test.dart`.

- [ ] **Test first:** `overlayStyleDiff(old: withSnow, new: withSnowAndTrueColor)` → the added `gibsTrueColor` layer has `belowLayerId == 'gibsSnowCover'` (the composer puts true colour under snow); adding `waymarkedHiking` to a style that has snow → `belowLayerId` is the first symbol layer. In the swap test: after a diff toggle the attribution widget lists „NASA EOSDIS GIBS”.
- [ ] Run → FAIL.
- [ ] **Implement:** replace the single `belowLayerId` of `OverlayStyleDiff` with one anchor per added layer: for each added layer, the id of the next layer after it in the NEW style's layer list that is present on the map after the diff (an overlay that stays or one added earlier in this diff), else the first symbol layer. Add layers in the order of the new list from top to bottom so each anchor already exists. In `_applyOverlayDiff` pass that anchor. For credits: `WandererAttribution` caches per style object (`:50`); give it a `refreshToken` (an `int` the map host increments after every successful diff) that clears the cache, and build the extra credits from the composed JSON's overlay sources (`attribution` field) instead of from the native style, because sources added at runtime lose `attribution` on Android.
- [ ] Run → PASS.

### Task A3: zoom pill placement (V6), fast taps, hint and tile (V13)

**Files:** `routes/map_screen.dart`, `routes/trail_detail_map_screen.dart`, `components/trail/page/trail_stats_row.dart`; Test `test/routes/map_screen_sheet_gating_test.dart`, `test/components/map/map_zoom_buttons_test.dart`.

- [ ] **Test first:** (a) with `mySosProvider` overridden to an active SOS, `find.byKey(ValueKey('map-zoom-in'))` finds nothing; (b) with the sheet above its medium snap the pill is absent; (c) two quick taps on + (no pump of the animation between them) end with `lastAnimatedZoom == start + 4`; (d) the hint and the scale bar do not overlap (`tester.getRect` of both); (e) `TrailStatsRow` at 320 px width shows the full text „3 h 24 min” (no ellipsis: `find.text('3 h 24 min')`).
- [ ] Run → FAIL.
- [ ] **Implement:** in `map_screen.dart` build the pill only when `!isSosOverlayVisible && _sheetSize.value <= sheetMediumSize` (wrap it in the `ValueListenableBuilder` of `_sheetSize` the right column already uses; SOS state from `ref.watch(mySosProvider)` as `MySosOverlay` does, `:1335-1340`). Keep a field `double? _zoomTarget`; `_zoomBy` uses `_zoomTarget ?? controller.getCamera().zoom` as its base and clears `_zoomTarget` on `MapEventCameraIdle`. Move the satellite hint to `top: topInset + 126 + 44` (under the scale bar). In `trail_detail_map_screen.dart` take the pill out of `controls:` and place it as `Positioned(left: 16, top: MediaQuery.paddingOf(context).top + 120, …)` in the screen's own `Stack`, hidden while the elevation sheet covers it (same listenable the screen uses for the sheet). In `trail_stats_row.dart` wrap the value text of every tile in `FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.center, …)`.
- [ ] Run → PASS.

### Task A4: a position outside the box (V7), „Circuit” pins (V12), RainViewer (V13)

**Files:** `routes/map_screen.dart`, `provider/trail/map_cluster_search_provider.dart`, `provider/map_style_json_provider.dart`; Tests as owned.

- [ ] **Test first:** (a) a GPS seed fix at lat 52.52, lon 13.40 does not move the camera (`lastAnimatedZoom` stays null) and the country view stays; a fix at 45.44, 25.45 still animates to zoom 13. (b) the cluster provider, when the POST answers `invalid_search_filter` and the filter has `isLoop`, retries once without the `is_loop` clause and returns an empty cluster set (extend the existing rail case in `map_cluster_tile_mode_test.dart:358`). (c) `_countActiveFilters` counts `isLoop`. (d) the style provider returns a style without radar when the RainViewer call throws a `FormatException`, and a second read within 60 s does not call the network again.
- [ ] Run → FAIL.
- [ ] **Implement:** in `map_screen.dart:246-273` and `:588-601` use a GPS/saved centre only when `isInsideRomania(lat, lon)`; otherwise keep the country fallback (`45.9, 25.0`, zoom 6.5). Cluster provider (`:490-547`): the same retry shape as `map_trail_search_provider.dart:236-276`; when the retry was needed and `isLoop` is set, return no clusters (the server cannot filter yet). `_countActiveFilters` (`:1640`): `+ (f.isLoop ? 1 : 0)`. Style provider (`:19-51`): `catch (e)` instead of `on DioException`, keep the last good template when a refresh fails, and remember a failure for 60 s (`DateTime? _rainViewerFailedAt`).
- [ ] Run `cd app && flutter analyze && flutter test test/util/map test/components/map test/routes/map_screen_sheet_gating_test.dart test/provider/trail` → PASS.

---

## F-B — Trail page and start permissions (V8, V9, V10, N3)

### Task B1: a stable key for „Poți continua” (V9)

- [ ] **Test first** (new `test/provider/trail/trail_connections_provider_test.dart`, Dio mock adapter as in `trail_page_layout_test.dart`): the request has four bbox clauses, `polyline` in `attributesToRetrieve`, no `map` query parameter; a network error yields `[]`; reading the provider for `trail` and for `trail.copyWith(likeCount: 9)` performs **one** request.
- [ ] Run → FAIL (two requests).
- [ ] **Implement:** `class TrailConnectionsRequest { const TrailConnectionsRequest({required this.trailId, required this.endLat, required this.endLon}); … }` with `==`/`hashCode` on the three fields (coordinates rounded to 5 decimals); the family takes this object; the card computes it once from the trail (GPX last point, else polyline last point) and renders nothing when there is no end point. The end-point helper stays in the provider file (`util/trail/trail_connections.dart` is not owned by this stream).
- [ ] Run → PASS.

### Task B2: credits everywhere, safe links (V10)

- [ ] **Test first** (`photo_credit_test.dart`): `PhotoCredit.fromJson({'file': 1, 'author': null})` does not throw and yields empty strings; two credits with the same five fields are `==`; `safeCreditUri('javascript:alert(1)')`, `safeCreditUri('tel:112')` and `safeCreditUri('')` are null, `safeCreditUri('https://commons.wikimedia.org/x')` is a `Uri`; `creditLabel(author: 'Ana', license: '', sourceName: '')` is „Ana” (no trailing „ · ”). Widget test: the gallery opened from `TrailPhotoStrip` shows the credit chip for a photo that has one.
- [ ] Run → FAIL.
- [ ] **Implement** in `photo_credit.dart`: `fromJson` reads each field with `json[k] is String ? json[k] as String : ''`; add `==`/`hashCode`; add `Uri? safeCreditUri(String url)` (parse, accept only `http`/`https` with a host) and `String creditLabel(...)`. `trail_hero.dart` and `photo_gallery_screen.dart` use both and share one small widget `PhotoCreditChip` (new private-to-package widget placed in `photo_gallery_screen.dart` and imported by the hero) instead of two copies; the chip also shows when only the licence or the source is known. `trail_photo_strip.dart:19` takes `List<PhotoCredit> credits` and builds `PhotoSource.network(url, credit: creditForPhotoUrl(url, credits))`; its caller in `trail_panel.dart` is F-E's file, so add the parameter with a default `const []` and leave a note for Integration to pass `trail.photoCredits` at `trail_panel.dart:530`.
- [ ] Run → PASS.

### Task B3: start prompts in order: location → notifications → Bluetooth (N3, V8)

**Files:** rename `actions/request_bluetooth_at_start.dart` → `actions/request_start_permissions.dart` (update the import in `wanderer_layout.dart`), test renamed likewise.

- [ ] **Test first**

```dart
  test('order is location, then notifications, then Bluetooth', () async {
    final calls = <String>[];
    await runStartPermissions(
      checkLocation: () async { calls.add('loc'); return LocationPermission.whileInUse; },
      notificationsEnabled: () async { calls.add('notif?'); return false; },
      requestNotifications: () async { calls.add('notif!'); },
      bluetoothPromptAllowed: () async => true,
      checkBluetooth: () async { calls.add('bt?'); return false; },
      requestBluetooth: () async { calls.add('bt!'); return true; },
      pollInterval: Duration.zero,
    );
    expect(calls, ['loc', 'notif?', 'notif!', 'bt?', 'bt!']);
  });
  test('a notifications error does not stop the Bluetooth step', () async { /* requestNotifications throws → 'bt!' still recorded */ });
  test('no notifications request when already enabled', () async { /* 'notif!' absent */ });
  test('Bluetooth is not requested at start when the platform maps it to location', () async {
    /* bluetoothPromptAllowed: () async => false → neither 'bt?' nor 'bt!' */
  });
  test('Bluetooth is not requested when location is still undecided after the wait', () async {
    /* checkLocation always denied, maxWait 5 ms → 'bt!' absent, 'notif!' present */
  });
  test('the public entry point runs once per start and swallows plugin errors', () async {
    /* resetStartPermissionsForTest(); call twice with a throwing checkLocation → no uncaught error, body ran once */
  });
```

- [ ] Run → FAIL.
- [ ] **Implement** `runStartPermissions` with the parameters above (`maxWait` default 20 s). After the location wait: `if (!await notificationsEnabled()) { try { await requestNotifications(); } catch (e) { debugPrint(…); } }`; then, only when `await bluetoothPromptAllowed()` and the location state is not `LocationPermission.denied`: `if (!await checkBluetooth()) await requestBluetooth();`. The public `requestStartPermissions(WidgetRef ref)` wraps everything in `try/catch`, keeps the once-per-start flag and exposes `@visibleForTesting void resetStartPermissionsForTest()`. Real implementations: `notificationsEnabled` = on Android `AndroidFlutterLocalNotificationsPlugin.areNotificationsEnabled()`, on iOS `IOSFlutterLocalNotificationsPlugin.checkPermissions()` → `isEnabled` (both exist in 18.0.1, `platform_flutter_local_notifications.dart:559, 888`); `requestNotifications` = `ensureLocalNotificationsInitialized(FlutterLocalNotificationsPlugin())` from `services/local_notifications_bootstrap.dart` (the shared once-only path; it prompts on both platforms); `bluetoothPromptAllowed` = `true` on iOS; on Android it is `true` only when `Geolocator.checkPermission()` is `whileInUse` or `always`. That one rule covers V8 without knowing the Android version: on Android 11 and older a granted location means `checkBluetooth()` is already true and no dialog appears, and a refused location means the step is skipped; on Android 12+ the real Bluetooth dialog appears after location was granted. (The app has no device-info plugin and must not gain one for this.)
- [ ] Run `cd app && flutter analyze && flutter test test/actions test/components/base` → PASS.

---

## F-C — Coordinates and Salvamont stay on screen after SOS (N1)

Read first: `sos_banner_and_dialog.dart:660-972` (`MyActiveSosBanner`, `_buildExpired`), `my_sos_overlay.dart:12-211`, `nav_live_overlays.dart:60-105`, `rescue_coordinates_and_signal_card.dart:20-240` (`SosHereCard`, `_formatCoordPair`), `util/emergency/salvamont_resolver.dart:127-247`, `util/emergency/phone_dialer.dart`. Do not edit `services/sos/**`.

- [ ] **Test first** (new `test/components/navigation/my_sos_active_info_test.dart`, same pump helpers as `my_sos_expired_banner_test.dart`), with an active SOS at lat 45.4457, lon 25.4563, ele 2507 and a Salvamont dataset override containing „Refugiul Salvamont Mălăiești” with phone 0723 350 697:
  - active banner: shows „Ești aici”, the text `45,4457 · 25,4563` (RO) and the copy button (key `sos-active-copy-coords`); tapping it puts the coordinates on the clipboard;
  - shows a button with text „Salvamont 0725 826 668” (key `sos-active-salvamont-btn`) that calls the injected dialer with `+40725826668`, next to the existing „112” button, and neither overflows at 320 px width;
  - shows „Cea mai apropiată bază: Refugiul Salvamont Mălăiești · 0723 350 697” (key `sos-active-nearest-base`), tappable, dialling that number;
  - the same coordinates block and both phone buttons are present in the expired state, on the „Se trimite SOS…” card and on the failed card (which today says „Sună Salvamont” without the number);
  - an SOS without coordinates (`lat == 0 && lon == 0`) shows the phone buttons and no coordinates block;
  - the banner still shows the status line and „Am rezolvat / Anulează SOS”.
- [ ] Run → FAIL.
- [ ] **Implement:**
  - `rescue_coordinates_and_signal_card.dart`: make the coordinate formatter public (`String formatSosCoordPair(double lat, double lon, {required String localeName})`), keep the private name as a one-line forwarder.
  - New private widget `_SosActiveInfo` in `sos_banner_and_dialog.dart`: title `l10n.sos_active_here`; a row with the formatted pair (bold, 18 px, `FittedBox` scale-down) and the copy `IconButton` (copies the same full text the form copies when available, else the pair); altitude line when `sos.ele > 0`; the nearest-base line when a `SalvamontResolution` with a base and phone is given; then the row of two buttons: the existing „112” button and an `OutlinedButton` `l10n.sos_active_salvamont_national(kSalvamontNationalDisplay)` calling `dialPhone(kSalvamontNationalPhone)`. `MyActiveSosBanner` gets two optional parameters, `SalvamontResolution? salvamont` and `Future<void> Function(String)? dialer` (default `dialPhone`), and renders `_SosActiveInfo` in `build` (above the action buttons) and in `_buildExpired`.
  - `my_sos_overlay.dart`: `MySosOverlay` already is a `ConsumerWidget`; compute `final ds = ref.watch(salvamontDatasetProvider).value; final res = ds == null || sos.active == null ? null : resolveNearestSalvamont(ds, sos.active!.lat, sos.active!.lon);` and pass it. Add the coordinates line (when the pending submission has a position) and the two phone buttons to `_SosSubmittingCard`; make `SosSendFailedCard` label its Salvamont button with the number.
  - `nav_live_overlays.dart:69-100`: pass the same resolution (the navigation screen already resolves one for the form; reuse the provider read here).
  - The banner grows: check `test/components/navigation/nav_sheet_no_overlap_test.dart` and `nav_controls_layout_test.dart` still pass; on Explore the overlay is scrollable if taller than 60 % of the screen (`ConstrainedBox` + `SingleChildScrollView`).
- [ ] Run `cd app && flutter analyze && flutter test test/components/navigation test/components/sos_calm_screen_test.dart test/components/sos_112_and_waze_photo_test.dart test/routes/sos_shared_state_test.dart test/routes/sos_outside_navigation_test.dart` → PASS.

---

## F-D — The SOS broadcast stays at high power (N2)

Read first: `ble_mesh_engine.dart:28-60, 270-290, 495-545, 745-765, 805-865`, `navigation_screen.dart:1205-1225`, `BleProximityPlugin.kt:895-922` (read only), `BleProximityPlugin.swift:380-395` (`normalizeMode`).

- [ ] **Test first** (`test/services/ble_mesh_engine_test.dart`):
  - after the burst timer fires, the mode sent to native is **`sos_sustained`** (change the expectation at `:149-155` from `group_normal`);
  - a `peerSeen` event during the sustained phase re-enters the burst (`sos_emergency`) for 60 s, as a `frame` event does today;
  - `setRadioMode(passiveTrailGuard)` while a cancel/resolved frame is still being broadcast keeps `sos_sustained` until that broadcast ends, then goes passive;
  - `publishLocalSosAlert` returns `true` when the native `advertiseState {advertising: true}` event arrives 3 s after the start (today: `false` after the 2 s poll).
- [ ] Run → FAIL.
- [ ] **Implement:**
  - `_nativeModeWireString()` (`:283-286`): the sustained phase returns `'sos_sustained'`.
  - `_onPeerActivityDetected` is also called from the `'peerSeen'` branch (`:819`), throttled to once per 30 s so a crowd does not pin the radio in burst.
  - Keep a `DateTime? _sosResolvedBroadcastUntil` set by `publishLocalSosResolved` (`:632-657`) to now + its broadcast duration; `setRadioMode` to a lower mode while `now < _sosResolvedBroadcastUntil` stores the wish and applies it when the timer ends. `navigation_screen.dart` `_syncBleRadioMode` needs no change if the engine defers; if it reads the phase directly, leave it and rely on the engine.
  - `_confirmAdvertising` (`:518-542`): also complete with `true` when a native `advertiseState {advertising: true}` event arrives within 6 s (listen to the same stream handled at `:805-815`), `false` on an error event or after 6 s.
  - `BleProximityPlugin.swift` `normalizeMode`: map `"sos_sustained"` to the group profile for scanning (no duplicates, 5 s cooldown) so an iPhone victim does not scan at emergency rate for hours; advertising on iOS is unchanged (iOS ignores power and interval).
- [ ] Run `cd app && flutter analyze && flutter test test/services/ble_mesh_engine_test.dart test/services/ble test/services/sos` → PASS.

---

## F-E — A believable ridge wind (N4)

### Task E1: the formula (Go)

**Files:** new `db/services/env/ridge_wind.go`, `ridge_wind_test.go`.

- [ ] **Test first** — numbers measured on 2026-11-20 15:00 at Vârful Omu:

```go
func TestRidgeWindAtInterpolatesBetweenLevels(t *testing.T) {
	levels := []windLevel{{heightM: 1409, speedKmh: 18.3}, {heightM: 1900, speedKmh: 32.0}, {heightM: 2956, speedKmh: 55.1}}
	got := ridgeWindAt(2505, levels)
	if math.Abs(got-45.2) > 0.3 {
		t.Fatalf("want about 45.2 km/h at 2505 m, got %.1f", got)
	}
}

func TestRidgeWindAtClampsOutsideTheLevels(t *testing.T) {
	levels := []windLevel{{1409, 18.3}, {1900, 32.0}, {2956, 55.1}}
	if got := ridgeWindAt(900, levels); got != 18.3 { t.Fatalf("below the lowest level: want 18.3, got %.1f", got) }
	if got := ridgeWindAt(3200, levels); got != 55.1 { t.Fatalf("above the highest level: want 55.1, got %.1f", got) }
}

func TestRidgeWindAtIgnoresMissingLevels(t *testing.T) {
	// A level with height 0 (the model did not return it) is skipped.
	levels := []windLevel{{0, 0}, {1900, 32.0}, {2956, 55.1}}
	if got := ridgeWindAt(1900, levels); got != 32.0 { t.Fatalf("want 32.0, got %.1f", got) }
	if got := ridgeWindAt(2000, nil); got != 0 { t.Fatalf("no levels: want 0, got %.1f", got) }
}
```

- [ ] Run `cd db && go test ./services/env -run RidgeWind -count=1` → FAIL.
- [ ] **Implement**

```go
package env

import "sort"

type windLevel struct {
	heightM  float64
	speedKmh float64
}

// ridgeWindAt estimates the free-air wind at eleM by linear interpolation
// between the pressure levels that bracket it. Outside the range it returns
// the nearest level. Levels with a non-positive height are ignored.
func ridgeWindAt(eleM float64, levels []windLevel) float64 {
	usable := make([]windLevel, 0, len(levels))
	for _, l := range levels {
		if l.heightM > 0 {
			usable = append(usable, l)
		}
	}
	if len(usable) == 0 {
		return 0
	}
	sort.Slice(usable, func(i, j int) bool { return usable[i].heightM < usable[j].heightM })
	if eleM <= usable[0].heightM {
		return usable[0].speedKmh
	}
	last := usable[len(usable)-1]
	if eleM >= last.heightM {
		return last.speedKmh
	}
	for i := 1; i < len(usable); i++ {
		lo, hi := usable[i-1], usable[i]
		if eleM <= hi.heightM {
			f := (eleM - lo.heightM) / (hi.heightM - lo.heightM)
			return lo.speedKmh + f*(hi.speedKmh-lo.speedKmh)
		}
	}
	return last.speedKmh
}
```

- [ ] Run → PASS.

### Task E2: use it for every wind number (Go)

**Files:** `db/services/env/mountain_weather.go`, `weather_and_street_test.go`.

- [ ] **Test first:** rewrite the three expectations that pin the old behaviour (`weather_and_street_test.go:33-34/68`, `:229-230/310`, `:237-238/343`) and add cases with a fixed "now" injected (add a `now func() time.Time` field to the service if it has none):
  - hourly 700 hPa = 99 at 01:00 and 55 at 15:00, now = 15:00, elevation 2505 with level heights as above → `ridgeWindNowKmh ≈ 45.2`, `ridgeWindPeakKmh` is the largest value among hours ≥ 15:00 (never 99), `ridgeWindPeakTime` empty when no later hour beats the arrival hour;
  - a later hour stronger than the arrival hour → `ridgeWindPeakTime == "17:00"` and its value;
  - `atArrival.ridgeWindKmh` and `ridgeWindNowKmh` are equal when the arrival hour is the current hour (one formula);
  - `atArrival.ridgeGustKmh` and `ridgeGustNowKmh` come from the hourly `wind_gusts_10m` of that hour;
  - severity: `danger` when max(peak wind, peak gust) ≥ 85, `warning` when ≥ 60;
  - a pressure-level series containing JSON `null` does not turn into 0 km/h wind (decode with `[]*float64` or skip non-finite values).
- [ ] Run → FAIL.
- [ ] **Implement:** add the five hourly variables of the Contract table to the request (`:237-239`) and to the raw struct (`:270-278`); build, per hourly index, `levels := []windLevel{{h850, w850}, {h800, w800}, {h700, w700}}` and `ridge := ridgeWindAt(eleParam, levels)`; the hourly slot stores `ridgeWindKmh` (rounded to 0.1) and `gustKmh`. Replace `:361-384`: peak = the maximum of `max(ridge, gust)` over the hourly indices of today whose time is ≥ the start of the current hour (Bucharest); `ridgeWindPeakTime` only when that hour is later than the arrival (or current) hour and stronger by at least 5 km/h. Replace `:426-428` with the slot value. Fill `RidgeWindNowKmh`, `RidgeGustNowKmh`, `RidgeWindPeakTime`, `AtArrival.RidgeGustKmh` in the DTOs (`:16-50`). The cache key (`:228`) already contains the rounded elevation; add nothing. Keep `WindSpeed10mKmh` / `WindGustsKmh` as they are.
- [ ] Run `cd db && go vet ./... && go test ./services/env/... -count=1` → PASS.

### Task E3: the card and the summit point (app + web)

**Files:** `components/trail/trail_environment_section.dart`, `util/trail/trail_time_check.dart`, `components/trail/trail_panel.dart`, `web/src/lib/components/trail/trail_environment_card.svelte`.

- [ ] **Test first:** `trail_environment_section_test.dart`: with `atArrival {time 14:00, ridgeWindKmh 45.2, ridgeGustKmh 46}` the card shows „Vânt pe creastă la 14:00: 45 km/h, rafale 46” and „Sus la 14:00: -3° · ploaie 0%” (no wind in that line); with `ridgeWindPeakTime: '17:00', ridgeWindPeakKmh: 60` it also shows „Mai tare la 17:00: 60 km/h”; without `atArrival` it uses `ridgeWindNowKmh`/`ridgeGustNowKmh` and the current hour; a server that sends none of the new fields (old server) falls back to today's single line with `ridgeWindPeakKmh`. `trail_time_check_test.dart`: after sunset the result still carries `topLat`, `topLon`, `topEle` (and no arrival time).
- [ ] Run → FAIL.
- [ ] **Implement:** in `trail_time_check.dart:107` do not return `null` after sunset: return the check with the top point filled and the time fields null (adapt the type: split the top point into its own small value object if the current class requires non-null times). `trail_panel.dart:192, 492-497` passes the top point whenever it exists. The section sends `topLat/topLon/topEle` always and `arriveAt` only when known, reloads when any of them changes (`didUpdateWidget` compares all four, not only null → value), and renders the lines above. Web card: show `ridgeWindNowKmh` and `ridgeGustNowKmh` when present („Vânt creastă acum: 45 km/h, rafale 46”), else the old field; add the two i18n keys to `web/src/lib/i18n/locales/en.json` + `ro.json`.
- [ ] Run `cd app && flutter analyze && flutter test test/components/trail test/util/trail` and `cd web && npm run check` → PASS.

---

## F-F — Data scripts, Go and web fixes (V2, V3, V4, V10, V11, V14, V15)

### Task F1: enrichment never deletes photos (V2)

- [ ] **Test first** (`test_enrich_trail_photos_commons.py`): extract the multipart builder into `build_photo_upload_body(filename, photo_bytes, boundary)` and assert the body contains `name="photos+"` and not `name="photos";`. `plan_manual_entries(entries, existing_credits)` skips an entry whose `source_url` already appears in the trail's credits (idempotent re-run) and keeps the others. `should_retry_credit(trail)` is true for a trail that has a real photo and no credit for it.
- [ ] Run → FAIL.
- [ ] **Implement:** form key `photos+` at `:492`; the manual pass (`:663-711`) filters with `plan_manual_entries`; a failed credits PATCH (`:636-660`) is retried once and, if it still fails, the trail id is printed in a final „credits missing” list; Openverse (`:259-283, 767`): request the thumbnail/`url` of at most 2000 px and skip files over 8 MB, and skip a result whose title shares no word of 4+ letters (diacritics folded) with the trail name or location.
- [ ] Run → PASS.

### Task F2: route direction and piece order (V3, V15)

- [ ] **Test first** (`test_extract_romania_osm_trails.py`, `(lon, lat)` tuples):
  - `stitch_ways([[b, a], [b, c]])` → one segment `[a, b, c]` (the first way is turned, as before Wave E), and `stitch_ways([[a, b], [c, b], [c, d]])` → `[a, b, c, d]`;
  - `keep_main_chain([A, B])` where `B` ends 100 m from `A`'s start returns `[B, A]` (walking order), and returns a piece reversed when its far end is the one that joins;
  - `orient_route(points, from_name='Bușteni', to_name='Cabana Mălăiești', gazetteer={'busteni': [(25.54, 45.41)], 'cabana malaiesti': [(25.47, 45.45)]})` for points that run from the hut to Bușteni returns them reversed; with an empty gazetteer or no `from` tag it returns them unchanged; a match further than 3 km from both ends is ignored.
- [ ] Run → FAIL.
- [ ] **Implement:**
  - `stitch_ways` (`:203-279`): for the **first** way only, keep the old rule: when the second way attaches at the first way's start (either end of the second way within `STITCH_GAP_METERS`), reverse the first way and append; prepending stays for later ways.
  - `keep_main_chain` (`:296-331`): build chains by walking (the algorithm written in the Wave E plan, Task H1b step 3), so each chain is a list of pieces in walking order with pieces reversed where needed.
  - Gazetteer: in the PBF pass that already collects rail stops (`:334-377`), also collect named nodes with `place` in (`city, town, village, hamlet, locality`), `tourism` in (`alpine_hut, wilderness_hut, chalet`), `natural` in (`peak, saddle`), `mountain_pass=yes`, and stations, into `dict[folded_name] -> list[(lon, lat)]` (`fold_diacritics` + lowercase, also without the prefixes „cabana ”, „vârful ”, „vf. ”, „șaua ”).
  - `orient_route(points, from_name, to_name, gazetteer, max_m=3000)`: distance from each end to the nearest `from` candidate; if the END is nearer to `from` than the START (and within `max_m`), reverse. If `from` has no match, do the mirror test with `to`. Call it after `keep_main_chain`, before elevation enrichment, using the relation's `from`/`to` tags (the description line „Traseu: X → Y” at `:503-504` already reads them). Print in the summary: `routes reversed by from/to: N`, `no from/to match: M`.
- [ ] Run → PASS.

### Task F3: loops and chains on the server (V4)

- [ ] **Test first** (`polyline_tolerance_test.go`): two segments where the second ENDS at the first's start (the `am9qd3mslzxpuco` shape, 2.7 km apart the other way) → `IsLoop == false`; three segments of 4, 5 and 4 km with two 400 m gaps → the polyline contains **all three** (the longest chain is under 70 % of the total, so nothing is dropped); a 9 km segment plus a 300 m fragment 2 km away → only the 9 km segment; a real loop in one segment → `IsLoop == true`.
- [ ] Run → FAIL.
- [ ] **Implement** in `db/util/polyline.go:108-152`: `const PolylineMinMainChainShare = 0.7`; when the longest chain carries less than that share of the summed length, encode every segment as before Wave E; compute `IsLoop` from the first and last point of **what is encoded** (the kept chain, or all segments), and only when it is a single chain with no internal gap over `PolylineMaxJoinGapMeters`. In the migration (`:46-48, :61-63`): return the error of a failed `Save` (a database error must fail the migration, not be counted), and log each trail whose geometry could not be recomputed.
- [ ] Run `cd db && go vet ./... && go test ./util ./hooks ./migrations -count=1` → PASS.

### Task F4: unpublish safely (V11), web links and widths (V10, V14), repo hygiene

- [ ] **Test first:** `test_unpublish_long_trails.py`: `apply_unpublish(rows, patch, log)` with a `patch` that raises on the third row has written the first two ids to `log` before the exception leaves; `resolve_secret(path, dry_run=True)` raises a clear error when the file is missing instead of creating it. Web: a vitest for a new helper `safeCreditHref(url)` in `web/src/lib/util/` (http/https only, else `undefined`).
- [ ] Run → FAIL.
- [ ] **Implement:** the unpublish script opens `unpublished_<date>.txt` before the loop and writes + flushes each id right after its PATCH succeeds; in dry-run it reads the secret only if the file exists and never registers an account. `trail_info_panel.svelte:581-589, 1019-1027`: iterate `(trail.photo_credits ?? []).filter(Boolean)`, render the author as a link only when `safeCreditHref(c.source_url)` is defined. `trail-layer.ts:24, 37`: 9 → 7 and 5 → 4. `.gitignore`: add `!data/trail_photos/`, `!data/trail_photos/README.md`, `!data/trail_photos/manifest.jsonl` after line 14 and check `git status` now lists the two files. In the Wave E plan's Data run, step 3: replace the sentence about the Zărnești–Curmătura trail with „check three trails you know: the start is at the end named first, and the duration matches `distance / 4 km/h + climb / 600 m/h`”, and add at the top of that section: „Do not start before Wave E2 stream F-F is merged and verified.”
- [ ] Run `PYTHONPATH=scripts python3 -m unittest scripts/test_extract_romania_osm_trails.py scripts/test_enrich_trail_photos_commons.py scripts/test_unpublish_long_trails.py -v` and `cd web && npx vitest run src/lib/util && npm run check` → PASS.

---

## Integration (orchestrator)

- [ ] Pass `trail.photoCredits` to `TrailPhotoStrip` at `trail_panel.dart:530` (note left by Task B2).
- [ ] `cd app && flutter gen-l10n && flutter analyze` (0 issues) `&& flutter test` (compare with the Step 0 baseline).
- [ ] `cd db && go vet ./... && go test ./util ./hooks ./migrations ./services/env/... -count=1 && go test . -run "SearchIndexSettings|EnvRail" -count=1`.
- [ ] `cd web && npx vitest run && npm run check`; the three Python test files.
- [ ] `git status --short app/lib/services/sos` → empty. `git diff --stat -- app/lib/services/ble` → only `ble_mesh_engine.dart`.
- [ ] **Simulator pass (iPhone, then an Android emulator; never submit an SOS):**
  1. Trail page of two trails: the small map frames the whole trail with start and finish (V1); the duration tile is not cut.
  2. Straturi: „Zăpadă” then „Poză din satelit” → snow stays visible on top; the credit list mentions NASA after the toggle.
  3. Explore with the sheet pulled up: no zoom pill over the list; trail map: pill at centre-left, clear of the Navigate button.
  4. Simulator location set to Berlin: Explore opens on the country view.
  5. Cold start on a fresh install: location dialog, then notifications dialog, then Bluetooth dialog, one at a time; a second start shows none.
  6. Open the SOS form at a mountain location and close it without sending; the widget tests cover the active banner.
  7. Trail page weather for a trail to Vârful Omu against a local server: the ridge line shows a value close to the model's wind at 2500 m for that hour, with gusts, and no number from the past night.
- [ ] Report per stream. **Stop for review.**

## Two-phone Bluetooth check (owner, with two real phones; cannot be automated)

1. Install the new build on phone A (victim) and phone B (responder). Grant location, notifications and Bluetooth on both. On B open the map.
2. Phones 20–30 m apart, outdoors. On A press SOS → „Anunță pe cei din apropiere”. B should show the nearby-SOS alert within about a minute; A's banner should say the alert went out by Bluetooth.
3. Leave both for 5 minutes (past the 3-minute burst). Walk B away until the alert would no longer arrive, note the distance, cancel on A, come back.
4. Repeat step 3 with the old build if one is still installed on another phone: the new build should reach further after minute 3 (that is the high-power sustained mode).
5. Lock B's screen and repeat step 2 once: the alert should still arrive (slower on an iPhone).
6. Cancel on A: B's alert should clear within about 3 minutes.
7. Optional, Android 12+: turn Location off on B and repeat step 2; note whether the alert still arrives.

## Out of scope / deferred

- A „Bicicletă” badge or hiding MTB routes (owner note a).
- Showing the wind direction, or wind from a nearby weather station: the forecast model is the only source wired today.
- iOS state restoration for Bluetooth (an SOS advert dies if iOS kills the app) and a foreground service for BLE on Android outside navigation: both are larger changes with battery and review implications; decide after the two-phone check.
- Re-running the Wave E Data run: unchanged in content, to be done by the owner (or Claude on request) after this wave is verified.
