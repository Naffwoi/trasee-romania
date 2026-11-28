# Wave G — Whole-repo audit: simplify, efficiency, problem prevention

> **Execution in this repo:** Antigravity implements; Claude Code verifies afterwards. Each stream edits ONLY the files in its Ownership row. Tests first where behaviour is touched; pure moves/splits need the existing suite green before and after. Nobody commits, pushes, deploys, runs `pod install` or sends an SOS to `trasee.skillfy.ro`.
>
> **Precondition:** Wave F (uncommitted on `feat/accounts`, 97 files, +14.4k lines) must be verified and committed first. This audit read the working tree including Wave F; line numbers refer to that tree.

**Source:** audit of 2026-11-23 — six read-only reviewers (Flutter navigation core, Flutter app rest, web, Go backend, cross-cutting, dead-code scan) using the /simplify, /simplify-code and /code-simplifier rubrics (reuse, simplification, efficiency, altitude). The top findings below were spot-checked by Claude against the source; the rest are reviewer reports, re-read the code before changing it.

Confidence: **V** = verified by Claude in source, **R** = reviewer-reported (read before acting).

---

## Stream G-SEC — Fix first (safety / correctness found in passing)

| # | Where | Problem | Fix | Conf |
|---|---|---|---|---|
| S1 | `db/routes/trail_live.go:179`, `db/services/live/vapid_push.go:141`, `PushSubscribe` ~`trail_live.go:1720-1770` | Push dispatcher uses a plain `http.Client`; any device-token holder can register any `endpoint`, then every SOS POSTs to it → SSRF to internal addresses. | Pass `util.SafeHTTPClient()` to `NewVapidDispatcher`; in `PushSubscribe` require `https` and reject private/loopback hosts (reuse `util/safe_fetch.go` checks). Test: http:// and 127.0.0.1 endpoints rejected. | V |
| S2 | `db/routes/trail_env.go:44-55` | `QueryActiveEnvHazards` takes the newest 200 hazards nationally, then filters by trail/radius in Go → hazards near the trail silently dropped once >200 are active (wildfire season). | Filter by lat/lon bounding box in SQL (`idx_env_hazards_coords` exists), then exact radius in Go. Test with 250 far hazards + 1 near. | V |
| S3 | `web/src/lib/stores/trail_store.ts:385` | `trails_show` calls module-level `trail.set(response)` also during SSR → module store shared across server requests (cross-request leak risk). | Only `trail.set` when `browser`; pages set the store from load data. | V |
| S4 | `app/lib/services/sos/sos_flow.dart:41-42`, `app/lib/provider/group_session_provider.dart:627-628` (+ `incoming_sos_bus.dart:424`, `salvamont_resolver.dart:136`, `local_notifications_bootstrap.dart:54`) | `isRo = !startsWith('en')` → German/French/… users get Romanian SOS and group text. Five different locale rules. | Pass `AppLocalizations` (via one `resolveL10n` / `lookupAppLocalizations(locale)`) instead of `isRo`; one rule. Strings to `.arb`. (Large; can be phased — fix the rule first, then remove `isRo`.) | V |
| S5 | `db/routes/trail_live_public.go:102-168` | JSON live routes (heartbeat, SOS, ping, subscribe) bind bodies without a size cap. | `http.MaxBytesReader(16 KiB)` in `wrapPublicLiveRoute` for non-multipart. | R |
| S6 | `db/routes/trail_live.go:1081-1252` (`CreateSos`) | Rate-limit consumed inside the tx; a rolled-back create still burns the user's SOS quota. | Count after commit (or refund on rollback). SOS must never be blocked by a failed earlier attempt. | R |
| S7 | `db/services/live/memory_store.go:314-355, 416-448` | Presence sweep deletes presence and grid under separate locks; a concurrent re-upsert in the gap leaves the hiker invisible to nearby counts. | One lock order (shard → grid) or re-check presence before the grid delete. Race test with `-race`. | R |
| S8 | `db/services/live/memory_store.go:1104-1138` | Push subscriptions never expire (RAM map + table grow forever). | `last_seen` + purge after 60 days in `RunTrailLiveGC`. | R |

## Stream G-PERF — Efficiency (hot paths)

| # | Where | Problem | Fix | Conf |
|---|---|---|---|---|
| P1 | `app/lib/main.dart:490` → `local_trail_store.dart:1404` | `unsyncedLocalIds` does `query.find()` before first frame, loading full entities incl. GPX/nav-cache strings of recorded hikes. | `query.property(TrailEntity_.localId).find()` and move inside the unawaited sweep. | V |
| P2 | `app/lib/components/base/trail_map.dart:109-127` | `_composeStyle` decodes/re-encodes the ~270 KB style JSON on every rebuild (sheet drags, scrubs). | Derived `proxiedMapStyleProvider` (keepAlive) shared by TrailMap, TrailCollectionMap and `nav_map_sources_controller.dart:67`. | R |
| P3 | `app/lib/provider/map_style_json_provider.dart:93` | Watches whole `localSettingsProvider` → reloads the 268 KB asset on any settings toggle. | `.select` on `mapBaseStyle`, `mapOverlaysJson`. | R |
| P4 | `app/lib/main.dart:67-108` | Startup before `runApp` fully sequential. | `Future.wait` the independent parts; keep CA-trust→proxy and guard→store ordering. Defer outbox/BLE passive listen to post-first-frame. | R |
| P5 | `app/lib/routes/navigation_screen.dart:1633, 3145, 3240, 3257, 1580` | `OffTrailRouter.computeDirectRescueRoute` (grid A*, up to 180×180) runs synchronously on the UI isolate, 5 call sites with the same 9-arg block — including during SOS. | One `_directRoute(from,to,{eleM})` helper running through the existing terrain worker / `Isolate.run`. | R |
| P6 | `navigation_screen.dart:1458, 785-790` | `_syncLockScreenSnapshot` runs up to 3× per GPS fix and re-marks all maneuvers each time; `build` also re-marks maneuvers and measures snaps. | Memoize marked maneuvers on (response, trail, locale); coalesce lock-screen sync with a dirty flag + microtask. | R |
| P7 | `nav_track_progress_controller.dart:1334,1360` + `backtrack_route.dart:91` | Backtrack does O(breadcrumb × track) projections on the UI isolate when the off-trail alert fires. | Shared `projectOnPolyline` (see R1) + reuse `TrackPositionMatcher` index. | R |
| P8 | `web/.../navigate/+page.svelte:1119` | `gatherCorridorObstacles` (`querySourceFeatures` over buildings/water) runs on every off-trail fix *before* the 15 m throttle. | Move `shouldRunLocal` check first; cache per ~50 m cell. | R |
| P9 | `web/src/routes/+page.ts:11-14`, `trail/edit/[id]/+page.ts:24-28`, `hooks.server.ts:526-527`, `trail_store.ts:396-403` | Independent requests awaited sequentially (4–5 round trips on home/edit; 2 per authed request). | `Promise.all`; cache cookie-auth lookups with a short TTL like the device-token path. | R |
| P10 | `web/.../live_elevation_sheet.svelte:184-520` | Canvas effect rescans all points ~1 Hz; group-member along-track not cached (members × points). | `lowerBound` windowing; cache `nearestAlong` per member; redraw only on ≥1 px change. | R |
| P11 | `db/routes/trail_live.go:485-557` + `memory_store.go:453-517` | Every heartbeat computes nearby count = hikers × trail points. | Cache per-trail count 5–10 s; bbox prefilter. | R |
| P12 | `db/routes/trail_leaderboard.go:202-206` | Loads all verified ascents per request (public route). | SQL `MIN` grouped by author or 60 s cache; index `(trail, ascent_verified, author)`. | R |
| P13 | `db/routes/trail_live_groups.go:700-783` | Every `PingGroup` returns the full session → n² serialisation per group. | Compact ack as default; SSE carries member state. (Check app client handles ack.) | R |
| P14 | `web/.../navigate/+page.svelte:1018` | Breadcrumb `setData` re-serialises whole line on each point → grows over a long hike. | Thin/simplify (reuse `polyline_simplify` idea) or cap. | R |

## Stream G-DRY — Reuse: one implementation per concept

| # | What | Where (examples) | Fix | Conf |
|---|---|---|---|---|
| R1 | Geo kernel | Dart: `nav_fix.dart:72`, `trail_switch_route.dart:45,88`, `sos_signal_card.dart:24`, `gsm_viewshed.dart:98`, `rescue_coordinates.dart:272`, `salvamont_resolver.dart:98`, `trail_connections.dart:51`, `alternate_route_detector.dart:224`; radii 6371000 vs 6371008.8. TS: 6 haversines beside `geo_math.ts`. Go: `util/geo.go` vs `util/distance.go`, two `DistanceToCorridorMeters`. Python: 5 copies. | One module per language (`app/lib/util/geo/`, `web/src/lib/navigation/geo_math.ts`, `db/util/geo`, `scripts/lib/geo.py`) with distance, bearing, cardinal, LocalFrame, `projectOnPolyline`. Golden table of ~20 point pairs in `fixtures/geo-golden.json` tested in all four. | R (count V) |
| R2 | Atomic JSON file write / coalescing writer / quarantine | Dart: `trail_live_service.dart:352`, `trail_nearby_places_service.dart:512`, `group_session_store.dart:233`, `live_outbox_store.dart:379-398,585`, `sos_crypto_and_outbox.dart:1344,1365`, `crash_loop_guard.dart:196`, `nav_session_persistence.dart:699`, `StrideStore.save` | `app/lib/util/persist/atomic_json_file.dart` (read, quarantine, coalesced write) + one app-directories provider. | R |
| R3 | Distance / clock formatting | `sos_banner_and_dialog.dart:1139,1338,1532,1598`, `waze_nearby_prompt.dart:136`, `group_sheet.dart:72`; HH:mm in 5 places | `formatDistance` (`util/format.dart:42`, respects unit pref) + new `formatClock`. | R |
| R4 | Web fetch error handling | 85 pasted `if (!r.ok) { await r.json(); throw new APIError }` in `web/src/lib/stores/*` | Codemod to `ensureOk(r)` (`api_util.ts:23`); one `Fetcher` type. Fixes `SyntaxError` on HTML error pages. | R |
| R5 | Go live DTO mappers | `trail_live.go:301-414` vs `trail_live_store_bridge.go:77-187` (~120 lines, already diverged on category override) | Build DTOs only from cached structs; apply override once. | R |
| R6 | Go handler boilerplate | 26 redundant `verifyLiveInternalSecret(e)` (group already has `RequireLiveInternalProxy`); 34 `BindBody` + 9 "Invalid JSON body"; ~27 uncached actor lookups; 4 rate limiters | `bindJSON[T]`, `requireActor`, `util.ActorForUser` (cached), one `SlidingWindowLimiter`. Remove per-handler secret checks only after confirming every `/live` route is under the bound group. | R |
| R7 | Network failure classification (Dart) | `resumable_archive_downloader.dart:18`, `trail_sync_provider.dart:100-135`, `group_session_store.dart:125`, `auth_provider.dart:62` | `isTransientHttpFailure(DioException)` in `util/connectivity.dart`. | R |
| R8 | Locale fallback helper | 4 copies (`sos_banner_and_dialog.dart:25`, `group_sheet.dart:67`, `waze_report_sheet.dart:103`, `rescue_coordinates_and_signal_card.dart:106`); `isRo` threaded through ~12 widgets | `resolveL10n(context)`; drop `isRo` params (pairs with S4). | R |
| R9 | Python scripts plumbing | haversine ×5, `fold_diacritics` ×2, urllib boilerplate ×6, PB auth ×2, sys.path hack in `unpublish_long_trails.py` | `scripts/lib/{geo,text,http,pb_client}.py`. | R |
| R10 | Salvamont data | 4 copies (`app/assets/data/salvamont_ro.json`, `web/src/lib/data/salvamont_ro.json`, `scripts/salvamont_curated_directory.json`, pipeline output) | Generate app+web copies from the pipeline; CI hash check. | R |

## Stream G-SPLIT — Simplification (pure moves, behaviour unchanged)

Do these only with the suite green before and after; one file per subagent.

| # | File (lines) | Seams |
|---|---|---|
| X1 | `app/lib/routes/navigation_screen.dart` (4651; initState 656, build 635) | `NavSosCoordinator` (~1983-3120), `NavTrailSwitchController`, lifecycle/lock-screen mixin, `_NavMapLayer`/`_NavSheet`/`_NavOverlays` widgets; `_Disposables` helper for the ~12 hand-mirrored listeners. |
| X2 | `nav_track_progress_controller.dart` (1816) | `DisplaySnapper`, `CoastingController`, `OffTrailController`, `RouteSwitchOfferController`; one `_buildMatcher`. Single `ActiveRoute` owned here (replaces the 4 `_switched*` fields in the screen). |
| X3 | `off_trail_router.dart` (2338) / `off_trail_router.ts` (1823) | Shared `_describeRoute`; router returns structured data, UI formats via `.arb`. TS: `buildOffTrailPath` replaces ~4 pasted loops. |
| X4 | `group_sheet.dart` (1959), `sos_banner_and_dialog.dart` (1744) | One widget per file; shared `SosDistanceEtaLine`. |
| X5 | `local_trail_store.dart` (2289) | `trail_sync_rules.dart`, `trail_persistence.dart`, `guest_trails.dart`, `pb_filename.dart`. |
| X6 | `trail_create_screen.dart` (1934) | Save orchestration → `TrailSaveController`/`trail_save_provider.dart`; `TrailForm` own file. |
| X7 | `sos_crypto_and_outbox.dart` (1883) | `sos_crypto.dart`, `sos_outbox_models.dart`, `sos_outbox_store.dart`. |
| X8 | `db/routes/trail_live.go` (1929) | `_reports`, `_sos`, `_push`, `_gc`, `_dto` files (same package, mechanical). |
| X9 | `web/.../navigate/+page.svelte` (3093), `trail/edit/[id]/+page.svelte` (2716), `live_client.ts` (1807) | navigate → `nav_map_layers.ts`, `nav_reroute_controller.ts`, `nav_live_session.svelte.ts`, GPS pipeline class; `live_client.ts` → types/storage/api/push/stream with re-export barrel. |
| X10 | `navigation_screen.dart:139-190` | `applyTrailMarkingToManeuvers` matches localized substrings ('Vârf', 'Summit'…) and magic types 0..22 → synthesizer sets a callout flag; named constants; move to `util/navigation`. (Behaviour-sensitive: tests first.) |
| X11 | `map_screen.dart:701-708` | State mutation in `build` on `navScreenVisibleProvider` → `ref.listen`. |
| X12 | `account_scope_invalidation.dart:56-85` | Hand-kept list of 14 providers → each provider watches `authProvider.select((a) => a.value?.id)`. |

## Stream G-DEAD — Delete (re-grep each before deleting)

- Dart: `app/lib/theme/icons.dart` `iconsMap` (~990 lines, no references — **V**); `app/lib/provider/list/list_search_provider.dart` (+ generated files).
- pubspec: remove `latlong2`, `flutter_rotation_sensor` (then `pod install` by the owner, not the agent); move `flutter_launcher_icons` to dev_dependencies; pin `intl`.
- Web components: `base/drawer.svelte`, `base/file_input.svelte`, `create_menu.svelte`, `empty_states/empty_state_waypoint.svelte`, `profile/activity_card.svelte`, `logo/logo_text_light.svelte` (check `notification_dropdown.svelte` and the fixture too); `getIconForLocation` wrapper in `icon_util.ts`.
- npm: `@turf/destination`, `@turf/distance`, `canvg`, `chartjs-plugin-crosshair`, `chartjs-plugin-zoom`, `instead`, `@tiptap/extension-heading`, `@types/chart.js`. Keep `@tiptap/pm`. Move `@types/*` to devDependencies.
- Web: `waypoint_schema.ts:3` `z.enum(icons)` pulls 1,390 icons into the edit bundle → `z.string().refine(isSafeFontAwesomeSlug)`. `import * as M from "maplibre-gl"` used only for types → `import type`.

## Stream G-GUARD — Problem prevention (CI, contracts, tests)

| # | Guard | Why |
|---|---|---|
| C1 | `contracts/sos/vectors.json` — key/nonce/plaintext → ciphertext/MAC, asserted by Dart, TS and Go tests | SOS crypto + payload exists in three languages with no shared vectors; a drift silently breaks a life-safety path. |
| C2 | `fixtures/nav-golden/*.json` for off-trail router, ETA, maneuver synthesis, rescue coordinates, viewshed; one runner per language | Dart and TS ports already diverge in text and guards. |
| C3 | `contracts/thresholds.json` (off-trail alert distance, GPS freshness, wind warning) read by app, web, db | Same field issue was patched three times (commit `0c8c9389`). |
| C4 | `make scripts-test`, `make app-test`, `make contracts`; workflow job on `scripts/**`, path-filtered job on `contracts/**` + `fixtures/**` | 6 Python test files never run in CI; contracts only run inside full suites. |
| C5 | CI cap: untranslated keys must not grow; no new `isRo ?` / Romanian literal outside `.arb` and data files (simple grep check) | 203 `isRo` lines + 216 hardcoded RO lines in app, 226 in web; non-RO locales ~80% English. |
| C6 | Generated files policy: either gitignore `*.freezed.dart`/`*.g.dart`/`app_localizations*` and generate in CI, or keep them and fail CI on a dirty diff after regeneration | 140 generated files tracked → noisy diffs (17 modified now). |
| C7 | Lint/test forbidding `6371` outside the geo module in each language | Keeps R1 from regrowing. |
| C8 | Field-replay tests (`app/test/field_replay/`, added in Wave F) in CI with the real 2026-11-21 fixtures | Locks in the GPS fixes against regressions. |

## Suggested order

1. G-SEC (S1–S4 first; small, high value).
2. G-DEAD + G-PERF P1–P4, P8, P9 (cheap, low risk).
3. G-DRY R1–R4 together with G-GUARD C1, C2, C7 (golden tests land with the consolidation).
4. G-SPLIT, one file per subagent, after G-DRY so the moved code is already deduplicated.
5. Remaining G-PERF and G-GUARD.

## Not in scope / skipped

- Large media in git (`docs/public/wanderer_trailer.*`, 261 MB `.git`) → LFS/CDN is an owner decision.
- Vendored code (`app/vendor/tiptap_flutter`, `web/src/lib/vendor/*`): only move the Salvamont layer out of `vendor/`.
- Bundle-size claims (Material icon font, maplibre in shared chunks) are unverified; measure with `vite build` + visualizer and `flutter build --analyze-size` before acting.
