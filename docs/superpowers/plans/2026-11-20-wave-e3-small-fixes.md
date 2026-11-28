# Wave E3 — Small fixes after the Wave E2 verification Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **Execution in this repo:** five small streams with disjoint files, run in parallel, tests before code, then the Integration block. No Step 0 (no new strings, no model change). Nobody commits, pushes, deploys, runs `pod install`, touches `app/ios/Podfile.lock`, sends an SOS or contacts `trasee.skillfy.ro`. The Data run of the Wave E plan stays stopped until this wave is verified.

**Goal:** Close the six defects the verification of Wave E2 found, so the SOS banner is readable on small phones, a second SOS gets its full Bluetooth burst, the wind card explains its colour, and the two data scripts cannot mislead the Data run.

**Architecture:** Local fixes inside files Wave E2 already changed. No new dependency, string, migration or endpoint field.

**Tech Stack:** Flutter, Go, Python 3.

**Spec:** `docs/superpowers/plans/2026-11-20-wave-e2-fixes-sos-wind.md` (decisions DF-1 … DF-6 stay as confirmed).

## What the verification of Wave E2 found (2026-11-20)

Passed: `flutter analyze` 0 issues; `flutter test` 2843 passed, 1 skipped; `go vet` clean; Go `util`, `hooks`, `migrations`, `services/env` and the root search tests pass; `svelte-check` 0 errors; web vitest 467 passed (the one failing file is the known environment failure `sanitize_html.test.ts`, undici import); 28 Python tests pass. Simulator (iPhone 17): the small and the full-screen trail maps frame the trail again with the Romania lock on (V1 fixed); the notifications dialog appears at start after location; the zoom pill hides when the list is pulled up; the weather card falls back correctly against the old production server. The new wind service, run locally against the live forecast: Vârful Omu 46 km/h with gusts 52 and no warning (the old server shows 110 km/h). The three Data run blockers V2, V3, V4 are fixed. Nothing under `app/lib/services/sos` changed; the Dart mode string `sos_sustained` matches the Kotlin constant exactly.

| # | Severity | Finding | Stream |
|---|---|---|---|
| W1 | Important | **SOS banner on small screens.** The Salvamont number sits in a `FittedBox` inside half-width buttons: on the failed card (`my_sos_overlay.dart:125-147`) and on Explore, where the overlay is only 228 px wide at 320 dp (`map_screen.dart:1359-1364`), it shrinks to roughly 4–10 px. In navigation the grown banner has no height limit (`navigation_screen.dart:3381-3445`): offline it is about 410 px and its last row, „Am rezolvat / Anulează SOS”, ends under the bottom sheet; after a failed send the failed card and the banner show together, each with its own coordinates block, and overflow. On Explore the offline banner exceeds the 60 % cap and the cancel row is below the fold. The copied text lacks the landmark and accuracy lines the form copies. | G-A |
| W2 | Important | **A new SOS sent within 3 minutes of a cancel starts without the burst.** `publishLocalSosResolved` forces the sustained phase and cancels the burst timer (`ble_mesh_engine.dart:720-724`); `publishLocalSosAlert` only enters the burst when the mode is not already SOS (`:528-531`). Power stays high, but the 100 ms interval and the fast scan are lost until a peer is seen. A cooldown left from the previous alert can also block the first re-burst for up to 90 s. | G-B |
| W3 | Important | **The wind card can be orange with no number that explains it.** `ridgeWindPeakTime` is set only when the single strongest hour of the rest of the day lies after the arrival hour (`mountain_weather.go:218-247`). Now 10:00 at 70 km/h, arrival 14:00 at 45, 17:00 at 60: the peak is 70 at 10:00, so no „Mai tare la” line, the stronger 17:00 is never shown, and the arrival line is orange because of an hour already behind the hiker's arrival. | G-C |
| W4 | Important | **`orient_route` can reverse short routes near towns and near-loops.** When both ends are within 3 km of the `from` place it decides by the bare distance and never consults `to` (`extract_romania_osm_trails.py:467-474`). Verified: start 1561 m and end 1448 m from „Bușteni”, `to` matching the end exactly, and the route is still reversed. | G-D |
| W5 | Important | **A second `--apply` on the same day erases the revert list.** `unpublish_long_trails.py:141-142` opens `unpublished_<date>.txt` with mode `"w"`. | G-D |
| W6 | Important | **The zoom pill covers the start of the satellite hint.** Hint at `left: 16, top: topInset + 170` (`map_screen.dart:953-956`), pill at `left: 16, top: topInset + 180` painted later (`:1413-1416`). | G-E |
| W7 | Minor | The trail-map pill hides only when the sheet reaches it, not when the Navigate button does (`trail_detail_map_screen.dart:186-226`). On iOS a saved Explore camera whose centre is outside the tight Romania box but inside the iOS screen box is discarded (`map_screen.dart:587-595`). A style reload on the full-screen trail map with an unchanged zoom now issues 8 animated fits over 0.8 s (`trail_map.dart:309-310`). | G-E |
| W8 | Minor | Weather requests: `arriveAt` is rebuilt from the clock on every panel build, so a rebuild in a new minute refetches, and an older response can land last (`trail_environment_section.dart:67`). When no pressure level has a height the ridge wind becomes 0 with no fallback (`mountain_weather.go:480-492`). | G-C |
| W9 | Minor | Enrichment: two manifest lines with different images from one page upload only the first (`enrich_trail_photos_commons.py:171-179`); an upload error aborts the run before the „credits missing” list is printed (`:737-781, :958`). | G-D |

Owner notes, not built here: on trails lower than about 1400 m the ridge wind is the free-air wind of the lowest forecast level and can read higher than what is felt in a forest; with the trail list at full height the right-hand column (Straturi, 3D, Locația mea) still floats over the list (behaviour older than Wave E).

## Global Constraints

- All constraints of the Wave E2 plan apply. Stream G-B is the only one that may edit `app/lib/services/ble/ble_mesh_engine.dart`; nobody edits `app/lib/services/sos/**`.
- No new arb key: reuse the existing ones. No codegen.
- Tests first; `flutter analyze` 0 issues, `go vet ./...` clean at Integration.

## Ownership

| Stream | Owns |
|---|---|
| **G-A** SOS banner layout | `app/lib/components/navigation/sos_banner_and_dialog.dart`, `my_sos_overlay.dart`, `nav_live_overlays.dart`; tests `app/test/components/navigation/my_sos_active_info_test.dart`, `app/test/routes/sos_shared_state_test.dart` |
| **G-B** Bluetooth burst | `app/lib/services/ble/ble_mesh_engine.dart`; test `app/test/services/ble_mesh_engine_test.dart` |
| **G-C** Wind | `db/services/env/mountain_weather.go`, `db/services/env/weather_and_street_test.go`, `app/lib/components/trail/trail_environment_section.dart`, `app/test/components/trail/trail_environment_section_test.dart` |
| **G-D** Scripts | `scripts/extract_romania_osm_trails.py`, `scripts/unpublish_long_trails.py`, `scripts/enrich_trail_photos_commons.py` and their three test files |
| **G-E** Map details | `app/lib/routes/map_screen.dart`, `app/lib/routes/trail_detail_map_screen.dart`, `app/lib/components/base/trail_map.dart`, `app/lib/util/map/reliable_fit_bounds.dart`; tests `app/test/routes/map_screen_sheet_gating_test.dart`, `app/test/components/map/map_zoom_buttons_test.dart`, `app/test/util/map/reliable_fit_bounds_test.dart` |

---

## G-A — The SOS banner fits small phones (W1)

- [ ] **Test first** (`my_sos_active_info_test.dart`), each at the width the widget really gets:
  - banner in a 228 × 500 box (Explore at 320 dp): the text „Salvamont 0725 826 668” is rendered at a font size of at least 13 (read `tester.getSize` of the `Text` and compare its height with the same text laid out at 13 px; do not rely on `find.text` alone), the two phone buttons are stacked one under the other, and no overflow error is thrown;
  - failed card in a 328 × 600 box: the same font-size check for its Salvamont button;
  - failed send with `active` still set: exactly **one** coordinates block on screen (`find.byKey(ValueKey('sos-active-copy-coords'))` finds one widget);
  - offline banner inside a box 360 × 380 (60 % of a 640 dp screen): the „Am rezolvat / Anulează SOS” button is visible without scrolling (`tester.getRect` bottom ≤ 380);
  - navigation layout: pump `NavLiveSosOverlays` inside a `Column` in a 360 × 640 `Scaffold` exactly as `navigation_screen.dart:3381-3445` mounts it (no test-only scroll wrapper): no overflow error;
  - the clipboard text after tapping copy equals the text the form copies for the same position, landmark and accuracy (call the same builder the form uses and compare the two strings).
- [ ] Run → FAIL.
- [ ] **Implement:**
  - `SosEmergencyPhoneButtonsRow` (`sos_banner_and_dialog.dart:861`) and the failed card's buttons (`my_sos_overlay.dart:125-147`): `LayoutBuilder`; when the width is under 300, a `Column` of two full-width buttons; otherwise the row. Remove the `FittedBox` around the Salvamont label; use the theme's `labelLarge` with `maxLines: 1` (the stacked layout guarantees it fits).
  - Order inside `MyActiveSosBanner` (`build` and `_buildExpired`): status line → the action row („Am rezolvat / Anulează SOS”, „Retrimite”) → the „Ești aici” block → the phone buttons, so the cancel action is always in the first screenful. The whole banner body goes in a `SingleChildScrollView`.
  - `nav_live_overlays.dart:69-100`: wrap the SOS overlays in `ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6))` + `SingleChildScrollView`, the same cap `MySosOverlay` has. When the send failed, render the failed card only (it already carries the coordinates and both phones) and not the active banner beside it; do the same in `my_sos_overlay.dart`.
  - Copy: build the clipboard text with the form's builder (`clipboardFullCardRo` in `rescue_coordinates_and_signal_card.dart`, read-only here) passing the SOS position and whatever landmark/accuracy the overlay has; when it has none, the output is the form's output for those inputs.
- [ ] Run `cd app && flutter analyze && flutter test test/components/navigation test/routes/sos_shared_state_test.dart test/routes/sos_outside_navigation_test.dart` → PASS.

## G-B — Every new SOS starts with the burst (W2)

- [ ] **Test first** (`ble_mesh_engine_test.dart`): publish an alert, resolve it, and 10 s later (fake time) publish a **new** alert with another `clientSosId`: the mode sent to native is `sos_emergency`, the burst timer runs its full duration, and a `peerSeen` event in the following sustained phase re-bursts immediately (no cooldown inherited from the first alert). A periodic re-publish of the **same** `clientSosId` still does not restart the burst (existing behaviour, keep its test). `setRadioMode(idleOff)` during a cancel broadcast stops the radio at once.
- [ ] Run → FAIL.
- [ ] **Implement** in `publishLocalSosAlert` (`:520-540`): remember `_burstClientSosId`; when the incoming `clientSosId` differs from it, set it, clear `_sosResolvedBroadcastUntil`, `_peerSeenReburstCooldownUntil` and any deferred radio-mode wish, and call `_enterSosBurstPhase(sosBurstDuration)` whatever the current mode is.
- [ ] Run `cd app && flutter test test/services/ble_mesh_engine_test.dart test/services/ble test/services/sos` → PASS.

## G-C — The wind card explains itself (W3, W8)

- [ ] **Test first** (`weather_and_street_test.go`, fixed clock): now 10:00 with ridge 70, arrival 14:00 with 45 / gust 46, 17:00 with 60: `ridgeWindPeakTime == "17:00"`, `ridgeWindPeakKmh == 60` (within 0.5), severity `warning`; same data with arrival 18:00 → peak time empty and `ridgeWindPeakKmh` equals the arrival hour's own max(wind, gust). No `arriveAt`, now 10:00 → the reference hour is the current hour: peak time `""` (the strongest hour is now) and `ridgeWindPeakKmh == 70`. An hour whose three geopotential heights are all null but whose level winds exist → ridge wind is the level the old code used (700 hPa at or above 2100 m, else 800 hPa), not 0.
- [ ] **Test first** (`trail_environment_section_test.dart`): two builds one minute apart with the same trail and top point make **one** request; a slower first response arriving after a faster second one does not overwrite it.
- [ ] Run → FAIL.
- [ ] **Implement:** in `toDto` (`mountain_weather.go:198-247`) define the reference hour (arrival hour when given, else the current hour); `ridgeWindPeakKmh` and severity are the maximum of `max(wind, gust)` over the hours from the reference hour to the end of that day; `ridgeWindPeakTime` is the hour of that maximum when it is later than the reference hour and at least 5 km/h above the reference hour's own maximum, else `""`. In the slot builder (`:480-492`): when `ridgeWindAt` has no usable level, fall back to the raw level wind by elevation. App (`trail_environment_section.dart:59-91`): round `arriveAt` down to 10 minutes before it enters the request key and the query, and keep a request counter so only the latest response is applied.
- [ ] Run `cd db && go vet ./... && go test ./services/env/... -count=1` and `cd app && flutter test test/components/trail/trail_environment_section_test.dart` → PASS.

## G-D — Scripts the Data run can trust (W4, W5, W9)

- [ ] **Test first:**
  - `orient_route`: both ends within 3 km of `from` and `to` matching the END → unchanged; both ends within 3 km of `from`, no `to` match, distances 1561 m vs 1448 m → unchanged (no clear margin); a near-loop whose ends are 15 m apart → unchanged; the existing hut-to-Bușteni case still reverses.
  - `open_revert_log(directory, now)` returns a path that includes the time (`unpublished_20261120T142530Z.txt`) and two calls one second apart give two different files; an existing file is never truncated.
  - `plan_manual_entries`: two entries with the same `source_url` and different `image` are both kept; the same `image` twice is kept once.
  - A per-trail failure in the enrich loop is caught: extract the loop body into `process_trail(...)` and test that `run_all` continues after one trail raises and returns the „credits missing” ids together with the failed ones.
- [ ] Run → FAIL.
- [ ] **Implement:**
  - `orient_route` (`:443-502`): compute `d_start` and `d_end` to the nearest `from` candidate. Decide by `from` only when exactly one end is within `max_m`, or when both are and the nearer is closer by at least `max(500 m, 30 %)`. Otherwise decide by `to` with the same rule (mirrored). Otherwise leave the route as it is. Never reverse when the two ends are within 200 m of each other (a loop).
  - `unpublish_long_trails.py:141-142`: file name with the UTC time to the second, opened with mode `"x"`.
  - `plan_manual_entries` (`:163-180`): key on `(source_url, image)`.
  - Enrich main loop: `try/except Exception` per trail (print the trail id and the error, continue), and print the „credits missing” and „failed” lists in a `finally`.
- [ ] Run `PYTHONPATH=scripts python3 -m unittest scripts/test_extract_romania_osm_trails.py scripts/test_enrich_trail_photos_commons.py scripts/test_unpublish_long_trails.py -v` → PASS.

## G-E — Map details (W6, W7)

- [ ] **Test first:** the hint and the zoom pill do not overlap (`tester.getRect` of both, with snow on and zoom 12), and the hint is rendered with a non-empty rect; the trail-map pill is absent at body heights 480, 500 and 540 with the elevation profile open and present at 800; `fitBoundsReliably` called when the camera already shows the bounds (fake: every fit leaves the zoom where it is, and the visible bounds already contain the target) makes exactly **one** fit call; a saved Explore camera at 47.5 N, 19.1 E is kept on iOS (`debugDefaultTargetPlatformOverride = TargetPlatform.iOS`) and discarded on Android.
- [ ] Run → FAIL.
- [ ] **Implement:**
  - `map_screen.dart:953-956`: the hint starts to the right of the pill: `left: 16 + 44 + 12`.
  - `trail_detail_map_screen.dart:186-226`: `covered` also becomes true when the Navigate button's top is above the pill's bottom (use the same offsets the button is positioned with).
  - `reliable_fit_bounds.dart`: before the loop, read `controller.getVisibleRegion()` if the controller offers it (check `maplibre_platform_interface-0.3.7/lib/src/map_controller.dart`); when the region already contains the target bounds and is at most twice their size, do one fit and return. If the API is missing, keep the 8-attempt loop and in `trail_map.dart:309-310` skip the re-fit on a style reload when the map was already fitted once for the same trail (a bool field reset when the trail changes).
  - `map_screen.dart:587-595`: test the saved camera against the platform's camera bounds (`romaniaCameraBounds()` from `util/map/romania_bounds.dart`), not against `isInsideRomania`; GPS and the saved home location keep `isInsideRomania`.
- [ ] Run `cd app && flutter analyze && flutter test test/util/map test/components/map test/routes/map_screen_sheet_gating_test.dart` → PASS.

---

## Integration (orchestrator)

- [ ] `cd app && flutter analyze` (0 issues) `&& flutter test`; `cd db && go vet ./... && go test ./util ./hooks ./migrations ./services/env/... -count=1`; the three Python test files; `cd web && npm run check`.
- [ ] `git status --short app/lib/services/sos` → empty. `git diff --stat -- app/lib/services/ble` → only `ble_mesh_engine.dart`.
- [ ] Simulator (never submit an SOS): trail page map still frames the trail; with „Zăpadă” on at zoom 12 the hint is fully readable beside the zoom pill; the full-screen trail map on a small device shows no pill under the Navigate button.
- [ ] Report per stream. **Stop for review.** After Claude's verification the owner may start the Data run of the Wave E plan (backup first; deploy `db` before the scripts; run `unpublish` after the import; copy each revert file away).
