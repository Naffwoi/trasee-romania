# Wave M — Fixes from the swarm audit (Wave L) — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax. **Tests first** for every behaviour change: write the test, see it fail for the reason the step predicts, then fix. Pure deletions don't need a new test, but the suites listed for that stream must stay green.
>
> **Execution in this repo:** Antigravity orchestrates; Claude Code verifies afterwards. Run the waves **in order: M1 → M2 → M3 → M4**. Inside a wave, the streams touch disjoint files and run **in parallel**. Run the full suite between waves (§ Final verification). Pick each subagent's model from the triage tables.
>
> **Deviations are allowed** (a better fix, a plan error, a file outside the Ownership row that must change). Rules: never let two subagents edit the same file at once; keep tests-first; at the end write a **„Wave M — Deviations”** section at the bottom of this file: task ID, what you did instead, why, files touched. List skipped tasks and failing tests too.
>
> **Hard limits (no deviation):** nobody commits, pushes, deploys, runs `pod install`, touches `app/ios/Podfile.lock`, or sends an SOS to `trasee.skillfy.ro`. `flutter pub get`, `npm install` (lock-file updates only), `flutter gen-l10n` and `dart run build_runner build --delete-conflicting-outputs` are allowed where a task says so.
>
> **Precondition:** Waves F–K are in the working tree on `feat/accounts` (uncommitted, HEAD `a522f128`). **Recommended to the owner before starting: commit Waves F–K**, so that Wave M is a reviewable diff on its own. Line numbers were read on 2026-11-25; re-read each file before editing.

**Goal:** Fix the verified defects from the swarm audit and delete the verified dead code, without changing product behaviour that the owner decided on.

**Spec and evidence:**
- `docs/superpowers/audits/2026-11-25-swarm/99-report.md`: §3.1 has the quote and proof for every ID; §4 is dead code.
- `docs/superpowers/audits/2026-11-25-swarm/verification-claude.md`: Claude's independent re-check, with corrected severities and corrected consequences.
- **Where they differ, `verification-claude.md` wins, and this file wins over both.**

## Global Constraints

- **Re-verify before you fix.** Only the IDs in Wave M1 and the dead-code list in Wave M2 were re-checked by Claude. For every other ID, first reproduce the finding in today's code: quote it and run the proof command. If it doesn't reproduce, skip it and list it under Deviations.
- **Not doing in this wave:**
  - god-file splits (`CORE-05`, `GO-01`, `GO-02`, `MAP-18`, `MAP-19`, `PLAN-06`, `PLAN-07`, `SAFE-03`, `SAFE-04`, `TRAIL-09..13`, `WEB-01..04`). They get their own plan after Wave M is committed.
  - `OPS-01`: removing `flutter_rotation_sensor` needs `pod install`.
  - `OPS-34`: the policy for generated files.
- **Do not align `pathCostFactor`** between Dart (0.35) and TS (0.65). The difference is deliberate (G3, `docs/superpowers/plans/2026-11-21-wave-f/g3-route-switch.md`).
- **App ↔ web drift:** where they disagree on off-trail, group fusion or coasting, the **app is the reference**, except `XDUP-15` (the app gets the TS guard) and `XDUP-20` (the app gets the TS cliff check).
- **Dependencies:** no new runtime dependencies. User-facing text goes only into `.arb` files (`en` + `ro`, with correct diacritics), via `flutter gen-l10n`.
- **Baselines to keep:**
  - `flutter analyze`: 0 errors, 0 warnings, infos ≤ 138;
  - `flutter test`: 0 failures;
  - `npm run check`: 0 errors and 0 warnings;
  - `npx vitest run`: only the timing-sensitive `slope_aspect.test.ts` may fail, and only under parallel load;
  - `go vet ./...` and `go test ./...`: green;
  - `make scripts-test`: green.
- **Dead-code proof rule (M2):** before deleting a symbol, run `git grep -n --untracked -w <symbol>` over the whole repo: `app web db plugins scripts deploy .github`. A plain `git grep` misses the many untracked files. Keep only deletions where the sole hit is the definition itself, plus tests you are rewriting in the same task.

## Owner decisions (answered by the owner on 2026-11-25; final)

| # | Question (report §11) | Owner's answer |
|---|---|---|
| D1 | Massif delta sync (`XDEAD-02`, `MAP-10`): wire it or delete it? | **Leave untouched** in this wave; decide later. |
| D2 | The „Include Highlights offline” toggle saves a value but downloads nothing (`MAP-09`) | **Make it work**: a massif download with the toggle on must also download the highlights of its trails (task M1-15). |
| D2b | `shouldSuggestSunMode` isn't wired | **Leave untouched**: it will be redone in the redesign. Don't delete it as dead code. |
| D3 | `LibraryScreen` (`CORE-18`), `LikeButton` (`TRAIL-25`) | **Delete**, together with their tests. |
| D4 | `assets/images/carpathians/` (8 JPEG, 2.1 MB, `OPS-04`) | **Delete** the files and the `pubspec.yaml` entry. |
| D5 | The 49 unused ARB keys (`CORE-16`) | **Delete** them from every `app_*.arb` and regenerate. |

---

## Wave M1 — Real defects (data loss, lost user work, wrong behaviour)

### Triage

| Task | Stream | Verified severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| M1-1 `CORE-01` Outbox deletes queued items when the token expires | A | **high** | S | strong | 30 min |
| M1-2 `PLAN-02` SAC/steep toggles wipe undo and re-route off-grid legs | B | **high** | S | mid | 25 min |
| M1-3 `PLAN-01` Pace applied twice to Valhalla legs | B | medium | M | strong | 45 min |
| M1-4 `TRAIL-01` + `TRAIL-17` Highlights sync overwrites actions queued meanwhile | C | medium | S | strong | 40 min |
| M1-5 `TRAIL-06` Wizard: title field not wired; highlights sent on a local id | C | medium | S | mid | 30 min |
| M1-6 `XDUP-07` + `CORE-02` Navigation saves a stale prefs copy; fixed `.tmp` name | D | medium | S | mid | 35 min |
| M1-7 `NAV-02` minClimb cancels shortestSafe's Valhalla request | E | medium | S | strong | 35 min |
| M1-8 `XDUP-15` (Dart) Coasting keeps sliding along the trail while off-trail | E | medium | S | strong | 30 min |
| M1-9 `XDUP-20` (Dart) Weaker cliff check on knight/diagonal moves | E2 | medium | M | strong | 45 min |
| M1-10 `XDUP-13` + `XDUP-14` (web) Group fusion and off-trail lag behind the app | F | medium | M | strong | 50 min |
| M1-11 `WEB-05`, `WEB-06`, `WEB-09` Small web fixes | G | low–medium | S | light | 35 min |
| M1-12 `PLAN-03` Multi-day planner never gets huts, water or DEM | H | medium | M | mid | 50 min |
| M1-13 `MAP-03` Massif pack: no cancel, jumpy progress, stale region list | I | medium | M | mid | 50 min |
| M1-14 `TRAIL-08` Watch GPX: `<rte>`-only files export empty; no error feedback | I2 | low–medium | S | light | 25 min |
| M1-15 `MAP-09` / D2 Make „Include Highlights offline” actually download highlights | I (after M1-13, same files) | medium | M | mid | 50 min |

### Ownership

| Stream | Files |
|---|---|
| A | `app/lib/services/outbox/live_outbox.dart`, `app/test/services/outbox/live_outbox_test.dart` |
| B | `app/lib/components/route_planner/settings_tab.dart`, `app/lib/models/route_travel_bucket.dart`, `app/lib/util/route/route_intelligence_analyzer.dart`, `app/lib/provider/route_anchor_provider.dart` (read-mostly; edit only if M1-3 needs it), tests under `app/test/components/route_planner/`, `app/test/util/route/`, `app/test/provider/` |
| C | `app/lib/services/trail_highlights_repository.dart`, `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart`, `app/lib/routes/tour_done_screen.dart`, their tests |
| D | `app/lib/util/navigation/smart_outdoor_prefs_store.dart`, `app/lib/routes/navigation_screen.dart` (**only** `_toggleVoiceCoach`, `_toggleScreenTimeoutMode` and the prefs field), tests |
| E | `app/lib/services/navigation/nav_track_progress_controller.dart`, `app/lib/services/navigation/nav_terrain_worker_isolate.dart`, `app/lib/util/navigation/gps_pace_coaster.dart`, tests |
| E2 | `app/lib/util/navigation/off_trail_router.dart`, `app/test/util/navigation/off_trail_router*_test.dart` |
| F | `web/src/lib/navigation/cooperative_gps_fusion.ts`, `web/src/lib/navigation/route_map_matcher.ts`, their `.test.ts` |
| G | `web/src/lib/stores/trail_store.ts`, `web/src/lib/stores/category_preference_store.ts`, `web/src/lib/stores/subcategory_preference_store.ts`, `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte` (**only** the `gatherCorridorObstacles` call site), tests |
| H | `app/lib/routes/multi_day_planner_screen.dart`, `app/lib/components/route_planner/route_anchor_list_tab.dart`, tests |
| I | `app/lib/services/massif_offline_pack_service.dart`, `app/lib/services/tile_repository_manager.dart`, `app/lib/components/trail/page/trail_getting_there_card.dart`, `app/lib/routes/settings_offline_regions_screen.dart` (**only** the `MassifOfflinePackService(...)` construction sites, ~1414 and ~1478), tests. M1-13 first, then M1-15. `app/lib/services/trail_highlights_repository.dart` is **read-only** here: stream C owns it in M1. |
| I2 | `app/lib/util/gpx/watch_gpx_exporter.dart`, `app/lib/components/trail/trail_panel.dart` (**only** the export button handler), tests |

### M1-1 — `CORE-01`: the outbox must not delete a user's queue when their token expires
**Problem:** `_flushOnce` (`live_outbox.dart` ~746-757) deletes, with their files, every item whose `owner != currentUser`.
- On a 401, `_expireSession` empties `UserEntity` (`app/lib/provider/auth_provider.dart` ~409, ~504). `_currentUserId()` then returns `null`.
- The next flush permanently deletes the expired user's summit logs, edits and photos.
- Explicit sign-out uses `purgeAccountScopedData` and never touches the outbox, so the deletion isn't a privacy design.
- [x] **Test first.** Add a test to `app/test/services/outbox/live_outbox_test.dart`: queue items owned by `userA`, make `_currentUserId()` return `null`, then flush. Expected: items and files are **kept**, nothing is dispatched. Second case: `userA → userB` still drops `userA`'s items, as the existing tests already assert. See the new test fail.
- [x] **Fix.** In `_flushOnce`:
  - if `owner != null && currentUser == null`: `continue` (keep, don't dispatch);
  - delete only when `currentUser != null && owner != null && owner != currentUser`.
- [x] Run `flutter test test/services/outbox/` → green.

### M1-2 — `PLAN-02`: the SAC and steep-hills toggles must not call `switchProfile`
**Problem:** `onMaxSacSelected` and `onAvoidSteepChanged` (`settings_tab.dart` ~156-186) call `notifier.switchProfile(...)`.
- `switchProfile` (`route_anchor_provider.dart:674`) clears undo/redo and calls `resolveAllSegments()` without `preserveOffGrid`.
- The correct path already exists: `route_planner_screen.dart` ~400-428 listens to `maxSacGradeProvider` and `avoidSteepHillsProvider` and calls `updateRoutingConstraints(..., reResolveExisting: ...)`, which preserves off-grid legs.
- [x] **Test first.** Mount `RoutePlannerScreen`, or the provider plus the listener; the existing `test/components/route_planner/` tests show how. Build a route with an off-grid leg and one undo entry, then toggle SAC. Expected: the off-grid leg is unchanged and undo is still available. Fails today.
- [x] **Fix.** In both handlers keep only the prefs write. Delete the `if (selectedBucket != null) { notifier.switchProfile(...) }` blocks; the screen listener re-routes. Leave `onPaceSelected` alone (it only acts when `segments.isEmpty`), but see M1-3.
- [x] Fix any existing test (e.g. `fitness_pace_test.dart`) that depended on the removed calls: mount the listener or call `updateRoutingConstraints` directly. Note it under Deviations.

### M1-3 — `PLAN-01`: apply the pace multiplier exactly once
**Problem:** `costingOptionsFor` (`route_travel_bucket.dart` ~332) scales Valhalla's `walking_speed` by the pace level. Then `RouteIntelligenceAnalyzer` (~237-253) multiplies the returned duration by `durationMultiplier` again: „relaxed” ≈ 1.28² ≈ 1.64×. Meanwhile `RouteAnchorsState.estimatedDurationSeconds` sums durations without scaling, so the tabs disagree. This only happens after the user changes pace in Settings.
- [x] **Test first.** A unit test: for each `FitnessPaceLevel`, the duration shown by the analyzer and the one from `estimatedDurationSeconds` for the same route are equal and equal `baseline × durationMultiplier` (± 1 s). Fails for non-moderate levels today.
- [x] **Fix (single source):** keep Valhalla `costing_options` at baseline speed (remove the pace scaling from `costingOptionsFor`, keep SAC/steep), and apply `durationMultiplier` in **one** place that both the analyzer and the anchor stats read. Don't change the `DJ-3` multipliers.

### M1-4 — `TRAIL-01` + `TRAIL-17`: Highlights sync must not erase actions queued during the sync
**Problem:** `_runSyncPending` (`trail_highlights_repository.dart` ~870-921) reads the outbox under a short lock, awaits the network **without** the lock, then overwrites the whole file with `_serialized(() => _writeOutboxUnlocked(remaining))` (~919). Anything `_enqueuePending` adds meanwhile (~373-378) is lost. Before editing, also reproduce `TRAIL-17` from §3.1 of the report, which is in the same file.
- [x] **Test first.** Start a sync whose first network call blocks on a `Completer`, enqueue a tip while it's blocked, release it. Expected: the tip is still in the outbox (or was sent). Fails today.
- [x] **Fix.** Track the processed action ids and the id map during the run. In the final `_serialized` block, **re-read** the outbox, remove only the processed or permanently rejected ids, rewrite mapped ids on the remaining items, and keep new actions.

### M1-5 — `TRAIL-06`: the wizard's title, and no highlights on a device-local trail id
**Problem:**
- `titleController` in `post_tour_highlight_wizard_sheet.dart` is never attached to a text field, so every title falls back to the category label.
- `tour_done_screen.dart` ~488 passes `widget.args.localId` for free hikes. The server accepts it, since `trail_id` is plain text, and the highlights never appear anywhere. That is silent loss.
- [x] **Test first.**
  - A widget test: typing a title in the wizard ends up in the created highlight's title.
  - A test that a free hike with no server trail id does **not** offer the wizard, or offers it disabled with an explanation. Pick the simpler option: hide the entry point.
- [x] **Fix.**
  - Add a `TextFormField` bound to `titleController` in the proposal card. The ARB key goes in `en` + `ro`; reuse an existing „Titlu” key if one exists.
  - Open the wizard only when a server trail id exists.

### M1-6 — `XDUP-07` + `CORE-02`: stop the navigation screen overwriting newer preferences
**Problem:**
- `NavigationScreen` keeps an in-memory `SmartOutdoorPrefs` copy (~5480). `_toggleVoiceCoach` (~1386-1390) and `_toggleScreenTimeoutMode` (~5523-5528) save that copy without re-reading the file. That silently undoes a Sun Mode or Peak Finder offset change made from a sheet during the same navigation.
- `SmartOutdoorPrefsStore` also writes through a fixed `.tmp` name and has no write serialization (~288-301).
- [x] **Test first.**
  - Store test: two `update` calls in parallel both land (no lost field).
  - A test for the navigation toggles: change `sunModeEnabled` through the store, then toggle voice through the screen's method. Expected: `sunModeEnabled` is still true.
- [x] **Fix.**
  - Add `Future<SmartOutdoorPrefs> update(SmartOutdoorPrefs Function(SmartOutdoorPrefs) transform)` to the store. It does load → transform → atomic save inside one FIFO queue, same pattern as `LiveOutboxStore._serialized`, and uses a unique temp name.
  - Make the two navigation toggles use `update((p) => p.copyWith(...))` instead of saving the cached copy.
  - Don't consolidate the other providers here; that is M3-1.

### M1-7 — `NAV-02`: double-mode reroute must not cancel its own Valhalla refinement
**Problem:**
- While the off-trail sheet is open, `shortestSafe` and `minClimb` are both sent with the **same** generation (`nav_track_progress_controller.dart` ~1663-1690).
- In the worker (`nav_terrain_worker_isolate.dart` ~699-707, ~768-770), the second message passes the `gen < latestGen` check and cancels the active Valhalla request, which is the first mode's.
- [x] **Test first.** A worker-level test with a fake Valhalla that completes after a delay: send `shortestSafe` then `minClimb` with the same generation. Expected: both modes get their Valhalla result. Fails today for `shortestSafe`.
- [x] **Fix.** Key the cancellation by `(mode, generation)`. Cancel only a request of the **same mode** with an older generation.

### M1-8 — `XDUP-15` (Dart): stop coasting along the trail when the hiker is off it
**Problem:**
- Dart `tickCoasting` (`gps_pace_coaster.dart` ~174-186) only stops beyond 3 km.
- Its caller (`nav_track_progress_controller.dart` ~815-866) never checks off-trail. With no GPS while off the trail, the marker keeps sliding along the trail; the step-count cap (~873) only helps when steps are available.
- TS stops when `genuinelyOffTrail` (`web/src/lib/navigation/gps_pace_coaster.ts` ~147).
- [x] **Test first.** Controller test: put the matcher in the confirmed off-trail state, stop fixes, advance time by 30 s. Expected: along-track progress doesn't advance. Fails today.
- [x] **Fix.** Pass the confirmed off-trail state into coasting and return early, same rule as TS. Don't touch the pace clamps.

### M1-9 — `XDUP-20` (Dart): check both halves of knight and diagonal moves for cliffs
**Problem:** In both Dart edge-cost functions (`off_trail_router.dart` ~645-651 and ~2055-2057), `sMid1` and `sMid2` are both measured from `e0`. The slope from the middle cell to `e1` is never checked, and diagonal `(1,1)` moves have no middle check at all. A one-cell cliff right before `e1` is seen at about half its real steepness. TS checks both halves against an interpolated middle point (`off_trail_router.ts` ~509-513, ~1100).
- [x] **Test first.** A synthetic DEM with a one-cell vertical step just before the target cell of a knight move and of a diagonal move, steeper than `cliffSlopeRatioThreshold`. Expected: the edge is rejected (or costed as a cliff). Fails today.
- [x] **Fix.** Compute `sMid2` between the middle point and `e1`. Add the same two-half check for diagonal moves. Change **nothing else** in the router: no `pathCostFactor`, no weights. Run every `off_trail_router*` test and the field-replay tests under `app/test/field_replay/`.

### M1-10 — `XDUP-13` + `XDUP-14` (web): bring group fusion and off-trail up to the app's rules
**Problem:**
- `XDUP-13`:
  - Web `cooperative_gps_fusion.ts` uses `MAX_PEER_AGE_MS = 12_000`; the app uses 30 s since Wave F/G2 (`g2-group.md` ~2980).
  - The web tether fallback (~79) only rejects `accuracy <= 0`, so it accepts the app's 99 m „stale” marker (`kGroupStaleWireAccuracyM`).
- `XDUP-14`: web `route_map_matcher.ts` (~131, ~242) declares off-trail on **one** fix more than 90 m away. The app needs 3 bad fixes in a row (`track_position_matcher.dart` ~226-229), because of the 60–400 m standstill jumps measured in the field.
- [x] **Test first (vitest).**
  - A peer 20 s old is used; a peer with accuracy 99 m is rejected for tether.
  - One 120 m spike does not flip off-trail; three consecutive bad fixes do.
- [x] **Fix.**
  - Set the age to 30 s, add the app's accuracy cap and stale-marker rejection, and mirror the clock-skew guard.
  - Add the 3-fix confirmation to the TS matcher.
  - Leave the warm-window and look-ahead constants alone (low impact); list them under Deviations if you think they matter.

### M1-11 — Small web fixes
- **`WEB-05`:** `trails_index` (`trail_store.ts` ~32-38) calls `r.json()` before checking `r.ok`, then again on error. Use `await ensureOk(r)` (or the repo's equivalent helper) before parsing. Test: a 500 response with a JSON body raises `APIError` with the server message.
- **`WEB-06`:** in `navigate/+page.svelte` ~1135-1142, move `gatherCorridorObstacles()` **below** the 15 m move gate. Test: if the page logic is extractable, a unit test that the gather function isn't called when movement < 15 m; otherwise note under Deviations and verify by reading.
- **`WEB-09`:** `category_preference_store.ts` and `subcategory_preference_store.ts` call `.set()` on module-level stores during SSR (universal `+page.ts` loaders). Guard the `.set()` with `if (browser)`; SSR consumers read the loader's returned data. **Leave `list_store.ts` alone**: verified as not leaking.

### M1-12 — `PLAN-03`: give the multi-day planner real huts, water and DEM
**Problem:**
- The only `MultiDayItinerarySeed` builder (`route_anchor_list_tab.dart` ~329-339) passes no POIs.
- `MultiDayPlannerScreen` falls back to `const []` (~197-227) and never queries POIs or the DEM, so „snap to huts” (on by default, ~67) does nothing.
- [x] **Test first.** Widget test: with a fake `PlannerPoiService` that returns a hut 500 m from a stage end, the planner snaps that stage to the hut. Fails today.
- [x] **Fix.**
  - When building the seed (or on screen init when the seed POIs are empty), query `PlannerPoiService` for the route bounding box. Convert hut/refuge and water items to `StagePoiAnchor`.
  - Pass the tile proxy's terrain DEM grid to `RidgeSunsetCalculator` when available.
  - Offline must still work with the bundled catalogs.

### M1-13 — `MAP-03`: a cancellable, honest massif download
**Problem:**
- `downloadMassifPack` (`massif_offline_pack_service.dart` ~829-863) calls `startVectorDownload(region.path)` with no cancel token and no progress callback; the manager creates its own token (`tile_repository_manager.dart` ~300).
- So Cancel only takes effect after the current archive finishes, and progress jumps per region.
- It also bypasses the in-flight guard in `TileRepositoryStatus` (`tile_repository_provider.dart` ~69).
- And `TrailGettingThereCard` doesn't refresh `regionListNotifierProvider` afterwards.
- [x] **Test first.**
  - Cancelling mid-archive stops the download within one progress tick.
  - Progress reported during one archive is monotonic and fractional.
- [x] **Fix.**
  - Thread a `CancelToken` and an `onProgress` callback through `TileRepositoryManager.startVectorDownload` (optional parameters, defaults unchanged).
  - Go through the same in-flight guard.
  - Invalidate `regionListNotifierProvider` after completion in the card.

### M1-14 — `TRAIL-08`: Watch GPX
- [x] **Test first.**
  - A GPX that has only `<rte>`/`<rtept>` exports a non-empty track.
  - A failing export calls the error callback.
- [x] **Fix.**
  - In `buildWatchGpxXml` fall back to `source.rtes` when `trks` have no usable points.
  - In `trail_panel.dart`, `await` the export and show the existing generic error toast on failure.
  - Don't move the XML build to an isolate; it is capped at 10k points.

### M1-15 — D2: make „Include Highlights offline” actually download highlights
**Problem:**
- The switch (`settings_offline_regions_screen.dart` ~662, ARB `offlineProfileIncludeHighlights`) saves `offlineIncludeHighlights`, default `true`.
- `MassifOfflinePackService` counts highlights in the size estimate (~440) and calls `downloadHighlights` (~748, ~911) only when that callback is non-null. **None of the 5 construction sites passes it**: `trail_getting_there_card.dart` ~103 and ~209, `settings_offline_regions_screen.dart` ~1414 and ~1478, `massif_offline_pack_service.dart` ~1092. So nothing is downloaded, while the size shown includes it.
- `TrailHighlightsRepository.fetchHighlights(trailId)` (~395) already writes a per-trail disk cache and falls back to it offline (~430-445). So „download” means warming that cache for each trail of the massif.
- [x] **Test first (service level).** Build `MassifOfflinePackService` the way production does (through the new factory below), with a fake repository. Then:
  - Download a massif pack with `includeHighlights: true`. Expected: `fetchHighlights` is called once per trail that has a **server** id. Trails with only a local id are skipped.
  - With `includeHighlights: false`, it is never called.
  - Cancelling stops before the next trail.
  - One trail failing (network error) doesn't fail the pack; the error is counted and the next trail continues.

  Fails today, because the callback is null.
- [x] **Test first (offline read).** After the warm-up, with the network fake throwing, `fetchHighlights` for one of those trails returns the cached highlights. This may already pass; keep it as a regression guard.
- [x] **Fix.**
  - Add one factory: a static `MassifOfflinePackService.fromRef(Ref/WidgetRef ref, ...)` or a provider. It wires `downloadHighlights` to a function that loops over the trails in order and checks the `CancelToken` before each trail. It calls `ref.read(trailHighlightsRepositoryProvider).fetchHighlights(trail.id)` (use the existing provider name) and catches per-trail errors.
  - Use that factory at **all 5 construction sites**, so none can forget the callback again.
  - Run at most 2 trails concurrently, or sequentially; no unbounded `Future.wait`.
  - **Highlights only**, not Trail View photos: `offlineIncludePhotos` is a separate switch and out of scope; note under Deviations if it has the same gap.
- [x] **Progress text:** if the pack's progress UI shows phases, add a „Highlights” phase using an existing ARB key if one fits. Otherwise add `massifPackPhaseHighlights` (`en`: „Trail tips”, `ro`: „Sfaturi de pe traseu”) and regenerate l10n.
- [x] Run `flutter test test/services/massif_offline_pack_service_test.dart test/services/massif_delta_sync_test.dart` and the card and settings-screen tests → green. **Don't wire `syncMassifDelta` to UI** (D1); just keep its existing call to `downloadHighlights` working.

---

## Wave M2 — Delete verified dead code (after M1 is green)

Apply the **dead-code proof rule** before each deletion. Items marked *test-only* need the test rewritten or removed in the same task.

### Triage and ownership

| Task | Stream | Files | Model tier |
|---|---|---|---|
| M2-1 Core | A | `app/lib/theme/icons.dart` (`CORE-06`: delete **only** `iconsMap`, ~lines 4-992, plus its now-unused import; keep `fontAwesomeIconsMap`), `app/lib/provider/list/list_search_provider.dart` (+ `.g.dart`/`.freezed.dart`, `CORE-17`), `app/lib/models/settings.dart` (`CORE-19`), `app/lib/routes/library_screen.dart` + its tests including `library_screen_remove_guard_test.dart` (`CORE-18`, D3), `LikeButton` + tests (`TRAIL-25`, D3), `app/lib/util/format.dart` `formatSpeed` + its test group (`CORE-20`, test-only) | light |
| M2-2 ARB | A2 | all `app/lib/i18n/app_*.arb` (`CORE-16`: the 49 keys and their `@` blocks), then `flutter gen-l10n` (D5) | light |
| M2-3 Nav/Map/Trail/Plan | B | `NAV-15`, `NAV-16`, `NAV-17`, `NAV-18`, `NAV-19`, `XDEAD-05`, `XDEAD-06`, `XDEAD-07`, `XDEAD-12`, `XDEAD-13`/`MAP-12`, `XDEAD-14`, `XDEAD-15`/`TRAIL-28`, `PLAN-24`, `PLAN-27`, `PLAN-28`, `PLAN-29`. Test-only, rewrite tests: `PLAN-23`, `PLAN-25`, `PLAN-26`. Files as cited in report §4.1; **skip any file M1 stream D or E touched if a conflict appears, and note it**. | mid |
| M2-4 Safety (dead only) | C | `SAFE-10`, `SAFE-11`, `SAFE-12`, `SAFE-13`, `SAFE-15`, `SAFE-16`, `SAFE-17` (dead parts only; `sosSecretBytes`/`sosClaimHashBytes` are test-only, so leave them), `SAFE-21`, `XDEAD-04`. **No behaviour change in SOS/BLE**: pure removals of unreferenced members. Run every test under `app/test/services/sos/`, `app/test/services/ble/` and `app/test/routes/*sos*`. | strong |
| M2-5 Web | D | `WEB-22` (6 components + the `empty_state_waypoint_*` SVGs they alone use), `WEB-24`/`XDEAD-10` (9 store exports + `TrailTag`), `XDEAD-11`, `WEB-25` (drop needless `export`s only) | light |
| M2-6 Go | E | `GO-22`, `GO-23`, `GO-24`, `GO-25`, `GO-26` (dead parts only), `GO-28`, `GO-29` (remove the unused parameter), `XDEAD-09` (`ActiveRespondersMap`; `PresenceCount` is test-only, so keep it) | light |
| M2-7 Ops & deps | F | `OPS-04` (D4: delete `app/assets/images/carpathians/` and its `pubspec.yaml` line; update `nearby_trail_row_test.dart` only if it reads the folder), `OPS-10` (`deploy/nginx.trasee.conf`), `OPS-02` (`latlong2`), `OPS-03` (`json_to_arb`), `OPS-05`/`OPS-06`/`OPS-07` (web deps), `OPS-08`, `OPS-09`, `OPS-11` (fix the stale `deploy/README` reference). Then `flutter pub get` and `npm install`. **Not `OPS-01`.** Before removing a web dependency, also check `vite.config`, `svelte.config.js`, `tailwind` config and `package.json` scripts. | light |

**Out of M2** (decisions or wiring, not deletions): `XDEAD-01` (`resetWatchEta` is never called, so maybe wire it in M4-3; reproduce first), `XDEAD-02` (D1), `XDEAD-03` (`shouldSuggestSunMode`, D2b: kept for the redesign), `XDEAD-16`, `MAP-09` (done in M1-15), `MAP-11`, `PLAN-22`, `SAFE-14`, `SAFE-18`.

---

## Wave M3 — One source of truth (after M2 is green)

Each task: reproduce the duplication with quotes of every copy, then write a test against the **kept** helper with the values each old copy produced, then switch the callers and delete the copies. If two copies give different results, stop and list the case under Deviations: that difference may be a bug or a deliberate choice.

| Task | Stream | IDs | Scope | Model tier |
|---|---|---|---|---|
| M3-1 One `smartOutdoorPrefsProvider` | A | `CORE-14`, `CORE-03`, `NAV-08` | Move the notifier from `components/route_planner/settings_tab.dart` to `app/lib/provider/smart_outdoor_prefs_provider.dart`; derive `sunModeProvider`, `fitnessPaceProvider`, etc. with `.select`; route all writes through `store.update` (from M1-6). Fix the Sun Mode cold-start flash (`CORE-03`) by loading prefs before `runApp` (or `ProviderScope` override), same as `WelcomeSeenStore`. | strong |
| M3-2 One atomic-write helper (Dart) | B | `XDUP-03`, `SAFE-08`, `TRAIL-17` (if not fully closed in M1-4) | `app/lib/util/io/atomic_write.dart` with `atomicWriteString`/`atomicWriteBytes` (unique temp name + rename + optional fsync); replace the `.rename(` copies. Leave the SOS/BLE outbox's own implementation if it has extra guarantees, and note that under Deviations. | mid |
| M3-3 One geo kernel per language | C | `CORE-12`, `XDUP-02`, `XDUP-05`, `WEB-14`, `PLAN-18`, `TRAIL-18`, `GO-15`, `GO-18`, `OPS-12`, `OPS-15`, `OPS-16` | Dart `app/lib/util/geo/geo_math.dart` (haversine, bearing), TS `web/src/lib/navigation/geo_math.ts` (keep), Go `db/util/geo.go`, Python `scripts/_geo_io.py`. Add a shared golden file `fixtures/geo/distance_vectors.json` (10 coordinate pairs with expected metres) and test it in Dart, TS, Go and Python. | mid |
| M3-4 Catalogs and small duplicates | D | `CORE-08`, `MAP-14`, `MAP-15`, `PLAN-11`, `PLAN-12`, `PLAN-13`, `PLAN-14`, `PLAN-15`, `TRAIL-02`, `TRAIL-03`, `TRAIL-07`, `TRAIL-19`, `TRAIL-21`, `TRAIL-22`, `NAV-04`, `SAFE-07`, `XDUP-09`, `WEB-13`, `WEB-15`, `OPS-18`, `OPS-19`, `OPS-21` | One task per ID, each reproduced first. | mid |

---

## Wave M4 — Performance and robustness (after M3 is green)

Reproduce each finding first. Don't add caches without a bound and an invalidation rule. No claims of speed without a measurement.

| Task | Stream | IDs | Model tier |
|---|---|---|---|
| M4-1 App navigation | A | `NAV-01` (duplicate listener attach), `NAV-05`, `NAV-07` (heavy work on the UI isolate: move to the existing terrain worker), `XDUP-06`/`PLAN-16` (optional low: binary-search window), `XDUP-16`, `XDUP-17`, `XDUP-21`, `NAV-11` | strong |
| M4-2 App map, trail and planner | B | `MAP-01`, `MAP-02`, `MAP-04`, `MAP-05`, `MAP-07`, `MAP-08`, `MAP-21`, `MAP-22`, `MAP-24`, `TRAIL-04`, `TRAIL-05`, `TRAIL-14`, `TRAIL-15`, `TRAIL-16`, `TRAIL-23`, `TRAIL-24`, `PLAN-04`, `PLAN-05`, `PLAN-10`, `PLAN-17`, `PLAN-19`, `PLAN-20`, `PLAN-21`, `CORE-10`, `CORE-21`, `XDUP-19` | mid |
| M4-3 Go | C | `GO-04` (+ `XDEAD-01` if reproduced), `GO-05`, `GO-06`, `GO-08`, `GO-09`, `GO-10`, `GO-11`, `GO-13`; run `go test -race ./services/live/... ./routes/...` | mid |
| M4-4 Web | D | `WEB-07`, `WEB-08`, `WEB-10`, `WEB-11`, `WEB-12` | mid |
| M4-5 CI | E | `OPS-25`, `OPS-26`, `OPS-27`, `OPS-29`, `OPS-30`, `OPS-31`, `OPS-32`. YAML/Docker only; no secrets; don't change release or signing steps. | light |
| M4-6 Native (Android) | F | `SAFE-01` (`MountainMotionPlugin.kt` batching). Behaviour must stay identical for the SOS lock-screen path. | strong |

Low and info findings not named above are **backlog**. Don't do them in Wave M.

---

## Final verification (Antigravity, after each wave and at the end)

- [x] `cd app && flutter analyze` → 0 errors, 0 warnings, infos ≤ 138 (`137` infos at Wave M end).
- [x] `cd app && flutter test` → 0 failures (`+3949 ~1`, `FLUTTER_TEST_EXIT=0` at Wave M end).
- [x] `cd web && npm run check` → 0 / 0; `npx vitest run` → **183 passed | 1 skipped (184)** files (**1,702 passed | 11 skipped**) at Wave M end (`slope_aspect.test.ts` passed inside the full M4 run and isolated in 26 ms under M3).
- [x] `cd db && go vet ./... && go test ./...` → green (`GO_EXIT=0`, plus targeted `-race` green; see Deviations below for the full 522-test `-race ./routes/...` 15m wall-clock timeout).
- [x] `make scripts-test` → green (`98/98` tests passed).
- [x] After M2: `git status` shows the deletions, and `rg`/`git grep --untracked -w` for each deleted symbol returns nothing.
- [x] Write **„Wave M — Deviations”** below. Include:
  - IDs skipped because they didn't reproduce;
  - IDs that conflicted between streams;
  - the final line counts removed in M2 (`git diff --shortstat` for M2 alone if possible).

## Wave M — Deviations

### 1. Skipped IDs & Intentional Preservations
- **`OPS-26` (M4-5):** Reproduced (`ios-latest` tag collision, per-workflow `GITHUB_RUN_NUMBER`, `ios_ipa.yaml:70` description) in `.github/workflows/{android_apk,ios_ipa,app_beta_release}.yaml`, **skipped** per hard limit (*do not change release or signing steps*; renaming `ios-latest` would also break live AltStore/SideStore URLs).
- **`OPS-30` (M4-5):** Reproduced (unpinned `curl`/tarball downloads and root `USER`) in `deploy/Dockerfile.{db,web}` & `{db,web}/Dockerfile`, **skipped** to avoid external upstream checksum fetches and `EACCES` on existing VPS host mounts (`./data/pb_data`, `./data/uploads`).
- **`NAV-11` (M4-1):** `MAX_PEER_AGE_MS = 30_000` was already aligned in M1-10 (`XDUP-13`); completed IVW multi-peer `group-tether` and ported `GroupConsensusGuard` into `web/src/lib/navigation/cooperative_gps_fusion.ts`, leaving `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte` / `types.ts` wiring unedited (owned by `m4-d-web`, and web lacks a hardware step counter).
- **`M1-15` (`offlineIncludePhotos` check):** Inspected alongside `D2`; `offlineIncludePhotos` does **not** share the `MAP-09` gap because `MassifOfflinePackService` + `TrailDownloadService.downloadTrail(..., includePhotos: ...)` already handle trail/waypoint photos (refined in `MAP-22`).
- **`XDUP-09` (M3-4):** Unified disk-space checks in `tile_repository_manager.dart` via `hasEnoughSpace(..., safetyMultiplier, inclusive)` while preserving the intentional distinction between `1.15x >= ceil` (CI-11 massif contract) and `1.75x >` (single-region `.part` coexistence).
- **`SAFE-08` (M3-2):** Left `app/lib/services/ble/sos_crypto_and_outbox.dart` (`SosOutboxAndRelayStore`) on its own persistence layer instead of `app/lib/util/io/atomic_write.dart` because it carries custom SOS durability guarantees (`.corrupt` quarantine, `_readFailed` write-inhibition guard, synchronous `.tmps` emergency write); also left `live_outbox_store.dart:396` (`source.copy`+`rename` to avoid buffering media in RAM), `:597` (`_quarantine`), `nav_trace.dart:157` (log rotation), and `list_detail_screen.dart:115` untouched.
- **`OPS-18` (M3-4):** Synced `web/Dockerfile` runtime `CMD` to `node --max-old-space-size=512 server.js`, and kept `deploy/Dockerfile.{db,web}` (`deploy/docker-compose.prod.yml`, low-RAM host-prebuilt VPS deploy) separate from multi-arch CI/release `{db,web}/Dockerfile`.
- **`TRAIL-19` (M3-4):** Localized `TrailQuickFilterBar` difficulty labels with `l10n.easy`/`moderate`/`difficult` and extracted `HighlightCategoryUi` reusing existing ARB keys (`report_kind_viewpoint`, `report_kind_spring`, `report_kind_shelter`); remaining category labels lacking ARB keys (`summit`, `scrambling`, `exposedRidge`, `photoSpot`, `hazard`) were centralized in `highlight_category_ui.dart` (and non-ARB strings in `route_weather_strip`, `surface_breakdown_bar`, `tour_done_screen`, `hike_recap_card` left untouched) to keep `.arb` edits single-threaded.
- **`XDUP-19` (M4-2):** Fixed partial-DEM coverage (`>= 25%`) in `gsm_viewshed.dart` and Nehoiu `ro-bz-jandarmerie` advisory in `salvamont_resolver.dart`; left Dart cardinal rounding untouched (verified already equivalent to `round()` per `20-verify-21.md`).
- **`SAFE-01` (M4-6):** Fixed `MountainMotionPlugin.kt` unbatched `wakeSentinelMode` -> batched `startStepMonitoringInternal` transition (SOS lock-screen path untouched), verified via `gradlew :app:compileDebugKotlin --no-daemon --offline` + `flutter test --no-pub test/services/power/` (**34/34**). No Android JVM unit tests were added because `app/android/app/src/test/` does not exist and offline Gradle cache/build config has no JUnit/Mockito/Robolectric deps.

### 2. Stream Adjustments & Cross-Stream Preventative Splits
- **Step 0 ARB (`M1-5`):** Coordinator added `postTourHighlightTitleLabel` (`"Title"` / `"Titlu"`) to `app_en.arb`/`app_ro.arb` and ran `flutter gen-l10n` before M1 launched; M4 `PLAN-21` reused existing `AppLocalizations` keys via `bucket.localizedLabel(l10n)`.
- **`M1-6` compile dependency:** `m1-d-prefs` added `@override update(...)` on `_InMemoryPrefsStore` in `app/test/util/navigation/voice_cue_planner_test.dart` (outside its initial ownership row) to satisfy `SmartOutdoorPrefsStore.update`; `m3-a-prefs` later added `@override update(...)` across all 13 `extends SmartOutdoorPrefsStore` test doubles when migrating to `smart_outdoor_prefs_provider.dart` and retained narrow re-exports in `settings_tab.dart`, `outdoor_tokens.dart`, `settings_appearance_screen.dart`, and `massif_offline_pack_service.dart`.
- **`M1-11` (`WEB-06`):** Imported `browser` from `$app/env`; `WEB-06` (`gatherCorridorObstacles()` moved below 15 m gate in `navigate/+page.svelte`) verified by code inspection + `svelte-check`.
- **`M1-12` (`PLAN-03`):** Loaded POIs on `MultiDayPlannerScreen` init/build (covering both seeded and direct `/planner/multi-day` routes) using `app/test/routes/multi_day_planner_screen_test.dart`.
- **`M1-13` / `M1-15`:** Added both `MassifOfflinePackService.fromRef(Ref)` and `fromWidgetRef(WidgetRef)` (Riverpod 3 `Ref`/`WidgetRef` have no shared supertype).
- **`M2-3` / `M2-4` / `M3-3` / `M3-4`:** `m2-b-app-dead` ran with 0 conflicts against M1 streams D/E; `m2-c-safe-dead` kept live `_airSubs`/`watchAir()` in `SAFE-11` per `20-verify-13.md` and wired `SosRadioRouter.dispose()`; `m3-c-geo` unified `nav_fix.dart` from `6371008.8` to `kEarthRadiusM = 6371000.0` (+1.38 ppm), preserved `NaN` propagation in web `haversineDistance`, and parameterized `XDUP-05` chord lengths (`20m` vs `15m`); `m3-d2-plan-trail` fixed ONLY `TRAIL-02` category/subcategory divergence (`offlineOnly` untouched per `20-verify-15.md`).
- **Wave M4 `M4-2` disjoint split (`m4-b1-map-core` & `m4-b2-trail-plan`):** Assigned `TRAIL-05`, `TRAIL-14`, `CORE-10`, `CORE-21`, `XDUP-19` to `m4-b1-map-core` and `MAP-02` to `m4-b2-trail-plan` so `trail_detail_map_screen.dart`, `trail_getting_there_card.dart`, and `route_planner_screen.dart` never had two writers at once. `M1-10` left TS `RouteMapMatcher` warm-window/look-ahead constants wider than Dart untouched (documented in `m1-f-web-nav`). `M3-4`/`M4-3` inspected `1793610000_push_subscriptions_last_seen.go` and kept the migration unchanged while fixing `GO-08` query/batching/throttle in `trail_live.go`.

### 3. Existing Tests Updated to Match Fixed Contracts
- `M1-2` / `M1-3`: `app/test/util/route/fitness_pace_test.dart` updated for baseline `walking_speed == 5.1` on `relaxed`/`fast` and listener-driven `updateRoutingConstraints`.
- `M1-10`: `web/src/lib/navigation/smart_gps_engine.test.ts` (13 s -> 31 s stale cutoff) and `web/src/lib/navigation/navigation.test.ts` (single-fix >90 m -> 3-fix off-trail confirmation).
- `M2-1` / `M2-3` / `M2-4`: Deleted dead `LibraryScreen`/`LikeButton` tests (`D3`, incl. `library_screen_remove_guard_test.dart` and `LikeButton` block in `guest_account_gates_test.dart`); rewrote/updated `nav_controls_layout_test.dart`, `nav_sheet_layout_and_sunset_test.dart`, `nav_sheet_no_overlap_test.dart`, `gsm_no_terrain_test.dart`, `BleSosResolvedPacket` status assertions, and `PLAN-23`/`25`/`26`/`28` tests.
- `M3-4`: `app/test/services/route_weather_timeline_service_test.dart` updated for async disk I/O (`PLAN-11`).
- `M4-2` (`m4-b1` / `m4-b2`): Updated `route_segment_layer_test.dart` style-reload assertions (`addSource == 1, addLayer == 6`); updated 3 `TrailDownloadService` test fakes for `bool includePhotos = true` and `app/test/services/massif_delta_sync_test.dart:275` (`includePhotosCalls == [false, false]` with `photos` retained on model per `MAP-22`); added synchronous `tourPhotoReadBytesProvider` override in `app/test/util/tour/post_tour_highlight_scanner_test.dart` so `XFile` reads settle inside `FakeAsync` (`TRAIL-04`). Note: `test/services/tile_proxy_server_test.dart` and `test/services/trail_download_service_test.dart` do not exist under those names — ran `tile_proxy_redirect_test.dart`, `tile_proxy_identity_test.dart`, and `trail_download_service_carry_forward_test.dart` instead.

### 4. Wave M2 Line-Removal Delta & Dead-Code Search Proof
- `git diff --shortstat` across the working tree changed from `245 files changed, 53563 insertions(+), 3649 deletions(-)` (immediately pre-M2) to `327 files changed, 53257 insertions(+), 10807 deletions(-)` (immediately post-M2) — a net delta of **-306 insertions, +7,158 deletions** across `M2-1..M2-7` (note the diff includes generated `app_localizations*.dart` from removing the 49 unused ARB keys across 16 `.arb` files, `pubspec.lock`/`package-lock.json` updates, and 8 binary JPEGs under `app/assets/images/carpathians/`).
- `git grep -n --untracked -w` verified **0 remaining live references** for every deleted symbol across `app web db plugins scripts deploy .github` (`rg` was not installed on this machine, so `git grep -n --untracked -w` was used as specified).

### 5. Final Verification Gate Results
- `app/ios/Podfile.lock` SHA-256 (`fb3c25f090f898aff0fd3db287486f50dfab903401eedc3ab63a0fdf61683ef0`): **unchanged (`OK`)** after every wave and at completion.
- `cd app && flutter analyze --no-pub --no-fatal-infos`: **0 errors, 0 warnings, 137 infos** (≤ 138 baseline).
- `cd app && flutter test --no-pub`: M1 `3894+ ~1 -0`; M2 `3878+ ~1 -0`; M3 `3919+ ~1 -0`; M4 final **`3,949 passed, 1 skipped, 0 failed`** (`FLUTTER_TEST_EXIT=0`).
- `cd web && npm run check && npx vitest run`: **0 errors, 0 warnings**; M4 final **`183 passed | 1 skipped (184)` files (`1,702 passed | 11 skipped`)**, `WEB_EXIT=0` (under M3 parallel CPU load, `slope_aspect.test.ts` flaked once at `44.5ms < 35ms` and passed `3/3` in `26ms` isolated; `request_body.node.test.ts` flaked once on socket `EPIPE` in M3-4 and passed `10/10` isolated).
- `cd db && go vet ./... && go test ./...`: **all packages green (`GO_EXIT=0`)**.
- `cd db && go test -race`: `./services/live/...` **PASS (`2.713s`)**; full 522-test `./routes/...` hit `-timeout 15m` in `TestRemoteTopLevelSyncProtectsCurrentAndHistoricalLocalOwners` with **0 `DATA RACE`** and **0 `--- FAIL`** in logs; targeted `go test -race -timeout 10m ./routes/... -run "TestTrailLive|TestTrailHighlights|TestGetTrailHighlights|TestTrailLeaderboard|TestHydrateLiveMemoryStore|TestGCPurges|TestPurgeIdlePush|TestReportStalePush|TestPushSubscribe|TestPushUnsubscribe|TestLive|TestSos|TestMySos|TestRemoteTopLevelSyncProtectsCurrentAndHistoricalLocalOwners|TestInboxKnownKeyWaitingDeletionSharesConfirmation"` **PASS (`130.004s`, 0 failures, 0 race warnings)**.
- `make scripts-test`: M1 `88/88`; M2 `88/88`; M3 `96/96`; M4 final **`98/98 passed`**.
