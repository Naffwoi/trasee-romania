# 11a — Code verification of reports 02, 07, 08

**Date:** 2026-11-26 · **Verifier:** Claude (report-only, no source edits) · **Repo state:** branch `feat/accounts`, working tree as of today.
**Method:** every claim below was checked by opening the cited file at the cited line (`sed -n`, `grep -n`) or by re-counting with grep/Python over `app/lib` (600 Dart files, excluding `theme/`, `*.g.dart`, `*.freezed.dart`, `app_localizations*.dart`, comments stripped, same scope the audit claims to use).

Verdicts: **Correct** (line within ±1 and claim true) · **Correct, cond.** (code reading right, but the effect only happens in some states) · **Partial** (right file/line, claim overstated or partly false) · **Wrong line** · **Wrong claim** · **File does not exist**.

Accuracy % = (Correct + Correct-cond. + 0.5 × Partial) / claims checked.

---

## Summary

| Report | Claims checked | Correct | Correct, cond. | Partial | Wrong | Accuracy |
|---|---:|---:|---:|---:|---:|---:|
| 02-app-audit | 50 | 39 | 3 | 4 | 4 | **88 %** |
| 07-navigation-alternatives | 36 | 35 | 0 | 1 | 0 | **99 %** (code); design numbers largely unsourced |
| 08-community-feed | 33 | 29 | 0 | 2 | 2 | **91 %** |

No cited file was missing. Line references are very good (almost all exact or ±1). Errors are in **counts**, in **severity/impact framing**, and in **two privacy claims in 08**. The bigger risk is not the code reading, it's the **design proposals**: 07 and 08 propose large new systems where much smaller ones would meet the owner's "dead simple" goal, and the three reports contradict each other on architecture.

---

## 1. Coverage against the brief

### R1 → 02-app-audit.md

| Brief step | Status | Note |
|---|---|---|
| 1. Screen inventory (routes + every sheet/dialog/push) | Covered | 55 routes, 74 modal call sites, table with entry, controls, primary action |
| 2. Theme tokens light/dark | Covered | Includes Sun Mode and `OutdoorTokens`; correctly spots the navy-vs-green split |
| 3. Theme bypasses + top 15 + i18n bypasses | Covered | Headline counts mostly right (see recount) |
| 4. Problems by severity, all 8 categories | Covered | Severity of C1 and overlap "confirmed" wording overstated |
| 5. Goals 2–4 (routing, community model, BackdropFilter) | Covered | Good; Goal 2 approach conflicts with 07 |
| 6. Map style today | Covered | 72 layers, Protomaps v4 vs web OpenFreeMap verified |
| 7. Two IA options + argument | Covered | Recommends 3 tabs; 08 assumes 5-slot bar (contradiction) |
| 15-line executive summary | Covered | |

### R4 → 07-navigation-alternatives.md

| Brief step | Status | Note |
|---|---|---|
| 1. Read code: planning, router, on-device vs backend, alternatives, time formula, off-route | Covered | Excellent, almost every threshold verified |
| 2. Research 9 named apps | Covered | All 9 present with URLs |
| 3a. Which adjacent paths | Covered | |
| 3b. "+N min" model with justification, −N min, 5-min rounding > 30 | Covered | DIN 33466 recommended; ramp/segment variant is invented (see §5) |
| 3c. Glass pill placement, max 2–3 | Covered | Conflicts with 02 on Android blur |
| 3d. "Schimbi traseul?" flow, "Da, schimb"/"Nu, mă întorc", off-any-path | Covered | |
| 3e. Thresholds, hysteresis, battery | Covered | Values unvalidated |
| 3f. Offline | Covered | Depends on new `.rograph` |
| 4. Files + data + backend endpoint | Covered | |
| 5. Risks / open questions | Covered | |

### R5 → 08-community-feed.md

| Brief step | Status | Note |
|---|---|---|
| 1. Data model: post, photos, author, trail link, walked track, likes, **comments**, moderation, privacy | Partial | Comments model not documented; EXIF finding partly wrong (§4) |
| 2. Pattern research (Reels, TikTok, Shorts, BeReal, Strava, komoot, AllTrails) | Covered | |
| 3a. Page layout | Covered | Rail has 4 controls (brief: heart, Vezi traseul, share) — acceptable |
| 3b. "Vezi traseul" sheet + "Mergi și tu" | Covered | |
| 3c. Ordering + simple no-ML ranking | Covered | Ranking is not "simple"; SQL ≠ stated formula |
| 3d. Performance (PageView, prefetch 2, sizes, memory, offline) | Covered | Thumb sizing based on wrong original-size assumption |
| 3e. Safety, moderation, 200 m trim | Covered | |
| 3f. Empty state | Covered | |
| 4. Backend fields, indexes, endpoints, cursor; web Comunitate | Covered | |
| 5. Files | Covered | |

---

## 2. Headline re-counts (my numbers)

| Headline | Report | My count | Verdict |
|---|---|---:|---|
| Screen files in `app/lib/routes/` | 55 | **55** | Correct |
| `showModalBottomSheet` / `showDialog` | 41 / 29 | **41 / 29** | Correct |
| `Color(0x…)` | 322 | **322** | Correct |
| `Colors.*` | 427 | **427** | Correct |
| `TextStyle(...)` containing `fontSize:` | 161 | **161** | Correct |
| `EdgeInsets.{all,symmetric,only,fromLTRB,fromSTEB}(` | 681 (non-zero) | **685** (incl. zero) | Correct |
| Combined theme bypasses | 1,591 | **≈1,595** | Correct |
| ARB keys en / ro | 1,126 / 1,126 | **1,126 / 1,126** | Correct |
| `isRo ?` branches | 141 in 22 files | **146 in 27 files** | Approx. correct (definition differs) |
| `IconButton`s without `tooltip:` | 90 of 126 | **114 of 150** | **Wrong number** (direction right: ~76 % lack tooltip) |
| `AnimationController`s | 23 | **11 constructors** (23 = word occurrences incl. type annotations) | **Wrong number** |
| `Card` refs | 169 | **19 `Card(`** | **Wrong number** |
| Button refs (Filled/Outlined/Text/Wanderer/Elevated) | 116/65/101/35/8 | 116/65/101/34/8 (word refs, incl. `styleFrom`) | Correct as "refs", not as widget instances (Filled `(` = 45+6 tonal) |
| `Hero` / `BackdropFilter` / `ImageFilter.blur` | 0 / 0 | **0 / 0 / 0** | Correct |
| `disableAnimationsOf` sites | 2 | **2** | Correct |
| "195 hardcoded strings" | 141 + 54 | 146 `isRo ?`; direct literals spot-checked (3/3 found) | Plausible |
| "7 overlaps" | 7 confirmed | 3 always-possible (nav) + 4 conditional (map) | **Overstated** — see table |
| Map style layers | 72 (1/15/41/1/14), 266,389 B | **72, same split, 266,389 B** | Correct |

---

## 3. 02-app-audit.md — claim table

| # | Claim | file:line | Verdict | Note |
|---|---|---|---|---|
| 1 | `onSecondary` inverted, 1.24:1 light / 1.64:1 dark | `app/lib/theme/theme.dart:67` | Correct (severity overstated) | Math verified. But **no app code reads `colorScheme.onSecondary`** (grep: only `onSecondaryContainer`); M3 widgets rarely use it. Latent bug → Medium, not Critical. |
| 2 | `primaryDark #3E435B` on `#12141C` = 1.89:1 | `app/lib/theme/colors.dart:12,14` | Correct | |
| 3 | Bar 64 px + 38 px overhang + 68 px FAB | `app/lib/components/base/wanderer_layout.dart:299-304` | Correct | |
| 4 | 84 px center "+" hump | `wanderer_layout.dart:301` | Correct | `bumpSize = 84` |
| 5 | Unselected tab `onSurface@50%` = 3.95:1 | `wanderer_layout.dart:267` | Correct | |
| 6 | `extendBody: true` | `wanderer_layout.dart:320` | Correct | |
| 7 | ShellRoute / `NoTransitionPage` tabs | `app/lib/provider/router_provider.dart:372`, `:92` | Correct | |
| 8 | 55 screens, 74 modal sites | `app/lib/routes/` | Correct | |
| 9 | 322 `Color(0x`, 427 `Colors.*`, 161 TextStyle, 681 EdgeInsets, 1,591 | scan | Correct | |
| 10 | 141 `isRo` branches / 22 files | scan | Partial | 146 / 27 by my count |
| 11 | 90 of 126 IconButtons lack tooltip | scan | Wrong claim (number) | 114 of 150 |
| 12 | 23 AnimationControllers, 2 honor reduced motion | scan | Wrong claim (number) | 11 controllers; the "2" is right |
| 13 | `Card` 169 refs | scan | Wrong claim (number) | 19 `Card(` instances |
| 14 | 0 `Hero`, 0 `BackdropFilter` | scan | Correct | |
| 15 | Reduced-motion only at `home_screen.dart:79`, `topography_background.dart:93`; `accessibleNavigationOf` at `hold_to_finish_button.dart:170` | those lines | Correct | |
| 16 | ARB brand/jargon leaks: lines 59, 197, 437, 622, 947, 1202, 1338, 1341, 1372, 1387, 1445, 1510, 1540, 322 | `app/lib/i18n/app_ro.arb` | Correct | All 14 lines match quoted text |
| 17 | `'Înghețat (oldLocation)'` | `components/navigation/gps_diagnostics_sheet.dart:111` | Correct | |
| 18 | `'Missing offline map coverage'` English in RO app | `components/trail/missing_coverage_sheet.dart:174` | Correct | literal on :175 |
| 19 | `'Wanderer · Carpați'` | `components/trail/hike_recap_card.dart:371` | Correct | literal on :372 |
| 20 | `'Region group placeholder'` in prod | `routes/settings_offline_regions_screen.dart:745` | Correct | :746 |
| 21 | Compass (topInset+354) collides with `Map3dHint` | `routes/map_screen.dart:979`, `:1490-1553` | Correct, cond. | Math right; compass has `hideIfRotatedNorth: true`, hint is dismissible → only when map rotated before hint dismissed |
| 22 | SOS overlaps trail sheet at medium snap | `map_screen.dart:195`, `:1489` | Partial | True on short screens, but **intentional** (code comment DD-1.5: "painted after the sheet so nothing can cover it"). Example uses topInset 44 on a 667 pt device (real: 20) |
| 23 | `MySosOverlay` covers `SatelliteZoomHint` | `map_screen.dart:1416`, `:1009` | Correct, cond. | Only when own SOS active AND satellite hint shown |
| 24 | Scalebar `top: 124` ignores topInset | `map_screen.dart:996` | Correct, cond. | Collides only when group pill visible or topInset > ~68 |
| 25 | Nav right controls ignore 5 unmeasured banners | `routes/navigation_screen.dart:5000`, `:5128-5157`, `:5340-5342` | Correct | Real bug |
| 26 | Nav scalebar `top: 128` | `navigation_screen.dart:4973` | Correct | `widget.isRecording ? 8 : 128` |
| 27 | Terrain overlays and Waze prompt share bottom slot | `navigation_screen.dart:5164`, `:5182` | Correct | |
| 28 | File sizes 6,103 / 1,926 / 1,940 / 1,869 lines | routes | Correct | |
| 29 | SOS dialog 1,744 lines, imperative push, red `#C8261B`, `shrinkWrap` | `components/navigation/sos_banner_and_dialog.dart:89,125,144` | Correct | |
| 30 | Text scaling hard-clamped to 1.15× | `components/navigation/nav_status_strip.dart:130-132` | Partial | Clamp applies only to `compactBadgeScaler` (GPS badge), not the whole strip |
| 31 | Small tap targets | `saved_screen.dart:127`, `nav_stats_sheet.dart:453`, `trail_hero.dart:394`, `post_card.dart:412`, `bravo_pill.dart:167` | Correct | |
| 32 | Group/Planner duplicated entries | `plus_menu_sheet.dart:85,87`, `trail_source_select_screen.dart:81,89` | Correct | |
| 33 | `AlternateRouteDetector` 120 m / 250 m / 60 s / 3 samples | `app/lib/util/navigation/alternate_route_detector.dart:42-45` | Correct | |
| 34 | DF-3 + `extraMin` via EtaCalculator | `alternate_route_detector.dart:125-156` | Correct | |
| 35 | Red `OffTrailSheet` opens before switch offer | `navigation_screen.dart:1801-1802` | Correct | Unless an offer is already shown (`:1796-1800`) |
| 36 | Steps dropped after `alternatePath` | `navigation_screen.dart:211`, `:5063-5073` | Correct | |
| 37 | Trail switch synthesizes steps | `util/navigation/trail_switch_route.dart:379` | Correct | |
| 38 | Valhalla proxy | `web/src/routes/api/v1/valhalla/route/+server.ts:35-54` | Correct | |
| 39 | Valhalla calls from nav | `services/navigation/nav_track_progress_controller.dart:1391,1832` | Correct | |
| 40 | Summit-log polyline substitution | `app/lib/models/community_post.dart:274` | Correct | |
| 41 | Summit logs hardcode `likeCount: 0`; Bravo hidden | `community_post.dart:286-287`, `components/community/post_card.dart:306` | Correct | |
| 42 | Meilisearch hits `photos: const []` | `community_post.dart:366` | Correct | |
| 43 | Tour publish strips EXIF | `provider/trail/tour_publish_provider.dart:311-321` | Correct | (08 contradicts this — 02 is right) |
| 44 | 76 % CPU texture-copy cost | `components/base/platform_view_pop_guard.dart:8` | Correct | It is a code comment, not a measurement by the report |
| 45 | "Every full-screen map" uses `hc` at `trail_collection_map.dart:234-236`, `trail_map.dart:251-253` | those files | Partial | Lines ±1; these two use **texture mode when `embedded`** — so embedded maps (trail detail preview, a future "Vezi traseul" sheet) *can* be blurred. Nav/planner/heatmap are `hc` (verified) |
| 46 | Mobile 72 layers, 2 sources, file sizes | `app/assets/map/wanderer_{light,dark}.json` | Correct | |
| 47 | Web uses OpenFreeMap `ofm.json` | `web/src/lib/vendor/maplibre-layer-manager/layers.ts:52` | Correct | |
| 48 | Cobalt route color | `components/map/trail_layer.dart:13` | Correct | |
| 49 | `summit_logs` hook never computes polyline | `db/hooks/summit_logs.go` | Correct | only `trails.go:21-51` does |
| 50 | "`app_ro.arb:700` / `global_search_screen.dart:236` uses raw `Colors.grey`" | `app/lib/i18n/app_ro.arb:700` | Wrong claim | ARB line 700 is a `description` string; an ARB file cannot hold colors |

---

## 4. 07-navigation-alternatives.md — claim table

| # | Claim | file:line | Verdict | Note |
|---|---|---|---|---|
| 1 | 5 Valhalla endpoints (route, navigate, height, trace-attributes, trace-route) | `web/src/routes/api/v1/valhalla/` | Correct | |
| 2 | Route proxy forwards any JSON, so `alternates` would pass | `.../valhalla/route/+server.ts:35-54` | Correct | |
| 3 | No app caller sends `alternates` | grep `app/lib` | Correct | |
| 4 | Planner uses `directions_type: 'none'` | `app/lib/provider/route_anchor_provider.dart:292` | Correct | |
| 5 | Nav fallback: `readCachedNav` then synthesizer | `app/lib/actions/launch_navigation.dart:41,261` | Correct | |
| 6 | Manual switch: direct join ≤ 50 m, approach ≤ 3 km | `util/navigation/trail_switch_route.dart:13,18` | Correct | |
| 7 | `planTrailSwitch` called from nav | `routes/navigation_screen.dart:2252` | Correct | |
| 8 | Switch dialog "Schimbi traseul?" is a blocking AlertDialog | `actions/launch_navigation.dart:397-400` | Correct | |
| 9 | Detector thresholds 120 m, 250 m/60 s, 3 samples, 20 m shrink, 35° | `alternate_route_detector.dart:42-48` | Correct | |
| 10 | DF-3 = remaining + max(25 %, 1000 m) | `alternate_route_detector.dart:69-79` | Correct | |
| 11 | Requires `offTrailConfirmed` | `alternate_route_detector.dart:91-95` | Correct | |
| 12 | Fires "3–4 min and 300–750 m after" the red alarm | derived | Partial | Gate fires on 250 m **or** 60 s, so ≈2 min after reaching 120 m cross-track (+30 s dwell); "750 m" is an upper bound, not typical |
| 13 | Banner is solid blue | `components/navigation/route_switch_banner.dart:120` | Correct | `kTrailRouteColor` |
| 14 | Offline banner text "…Oprim alertele?" | `app_ro.arb:1343` | Correct | |
| 15 | Steps hidden after `alternatePath` | `navigation_screen.dart:211,5063-5073` | Correct | |
| 16 | Chart marker hidden after replace | `services/navigation/nav_track_progress_controller.dart:1002-1005` | Correct | `_routeReplaced ? null : alongM` |
| 17 | `collectPathsAround`, 4 layer ids, 6000 vertices, `featuresInRect` | `services/navigation/nav_map_sources_controller.dart:681-709` | Correct | |
| 18 | WrongDirection: 60 m, 25 m hairpin, 120 s | `util/navigation/wrong_direction_detector.dart:31-34` | Correct | |
| 19 | Planner/static: 4.5 km/h + 600 m/h + 1800 m/h, pace multipliers 1.28…0.78 | `util/route/valhalla.dart:51-77`; `util/navigation/smart_outdoor_prefs_store.dart:10-24` | Correct | |
| 20 | Valhalla default 5.1 km/h | `util/route/valhalla.dart:17` | Correct | ±1 line |
| 21 | Tobler 6·e^(−3.5·|s+0.05|), clamp 0.7–7.5 | `util/navigation/eta_calculator.dart:80` | Correct | |
| 22 | EMA α 0.2, clamp 0.55–1.85 | `eta_calculator.dart:267-268` | Correct | |
| 23 | **`initialPaceFactor` never passed** (fitness tier ignored in live nav) | `eta_calculator.dart:184,213,225`; grep repo | Correct | Real, cheap bug — only `eta_calculator.dart` mentions it |
| 24 | Off-trail entry `max(35, 1.5·acc)` / `max(35, min(140, 2.2·acc))`, rejoin 22 m, 3 fixes | `util/route/track_position_matcher.dart:11-17,55-57` | Correct | |
| 25 | HMM topK 3, floor 8 m, σ 12 m, heading 35°, 40 m | `util/route/map_matcher.dart:67-78` | Correct | |
| 26 | Alert gate 30 s / 15 s urgent / 10 min / 500 m / 15 min snooze | `util/navigation/off_trail_alert_gate.dart:12-17` | Correct | |
| 27 | A* cliff 0.75, path factor 0.35, far preview 3000 m | `util/navigation/off_trail_router.dart:189,192,197` | Correct | |
| 28 | Backtrack ≤ 1000 m | `util/navigation/backtrack_route.dart:65` | Correct | |
| 29 | Region packs: vector z14, DEM z12 | `db/services/regions/builder.go:23,28` | Correct | |
| 30 | `download-dem` endpoint pattern | `app/lib/services/tile_repository_manager.dart:602` | Correct | |
| 31 | No routing graph in massif packs | `services/massif_offline_pack_service.dart` | Correct | Packs **do** carry trail GPX (`:579-590`) — important for the simpler alternative below |
| 32 | OSM pipeline uses pyosmium + `DemTileCache` | `scripts/extract_romania_osm_trails.py:25,36` | Correct | |
| 33 | `recentSteps` | `services/power/mountain_power_engine.dart:185` | Correct | |
| 34 | Power tiers `foreground3m…stationarySleep` | `mountain_power_engine.dart:10-20` | Correct | |
| 35 | Location puck 96×96; `ScreenMarkerLayer` uses `projectBatched` + `Flow.unwrapped` | `components/navigation/nav_map_marker_layers.dart:131`; `components/map/screen_marker_layer.dart:44,120,129` | Correct | |
| 36 | `isDryOrClosed` used for report markers | `nav_map_marker_layers.dart:288` | Correct | |

**Unsourced / likely invented numbers in 07 (not code claims, but they drive decisions):** HDX "~219k track + ~103k footway"; Bucegi "2,500–4,500 km of paths" (probably 2–3× too high for 35×35 km); `.rograph` 0.4–0.9 MB/massif and "18–26 MB for 32 massifs"; "3–18 ms per junction"; "~0.2 s CPU per 6-h hike"; Jepii Mici signpost "4 h – 4 h 30" (no citation; many signs say 3–4 h); BRouter `.rd5` "15–40 MB". Formula arithmetic in the comparison table is correct (I re-derived Naismith/Munter 174 min, Tobler 130 min, DIN 261.8 min for Jepii Mici; DIN −8 % = 39.6 min).

---

## 5. 08-community-feed.md — claim table

| # | Claim | file:line | Verdict | Note |
|---|---|---|---|---|
| 1 | Bar = 102 px + inset, `extendBody` | `wanderer_layout.dart:299-304,320` | Correct | |
| 2 | Default tab friends if following > 0 else nearby | `app/lib/routes/community_screen.dart:65-68` | Correct | |
| 3 | `ListView.separated` | `community_screen.dart:343` | Correct | |
| 4 | Offset paging at `maxScrollExtent - 300` | `community_screen.dart:334` | Correct | |
| 5 | Offline = hard wall | `community_screen.dart:131` | Correct | |
| 6 | 230 px photo block, 4-line caption | `components/community/post_card.dart:203,293` | Correct | |
| 7 | Bravo only for `trail` kind | `post_card.dart:306` | Correct | |
| 8 | Bravo → `PUT /trail-like`, `POST /trail-like/delete` | `components/community/bravo_pill.dart:118-127` | Correct | |
| 9 | Summit-log polyline = catalog trail's | `app/lib/models/community_post.dart:274` | Correct | |
| 10 | `likeCount: 0, likedByMe: false` | `community_post.dart:286-287` | Correct | |
| 11 | Search hits `photos: const []` | `community_post.dart:366` | Correct | |
| 12 | Nearby = `_geoRadius(…, 50000)`, `created:desc` | `app/lib/provider/community/community_feed_providers.dart:28,303,337` | Correct | |
| 13 | `lastKnownPositionProvider` | `community_feed_providers.dart:33` | Correct | |
| 14 | `feed.listRule = actor.user = @request.auth.id` | `db/migrations/1752233467_updated_feed.go:19` | Correct | |
| 15 | `author` removed from `feed` but still set | `db/migrations/1752324970_updated_feed.go:16`; `db/util/feed.go:57` | Correct | |
| 16 | Web store drops summit logs | `web/src/lib/stores/feed_store.ts:18` | Correct | |
| 17 | `GET /trail-like` lists `trail_share`, missing `return` | `web/src/routes/api/v1/trail-like/+server.ts:48,51` | Correct | Real bug |
| 18 | `trails.photos` thumbs only `600x0` | `db/migrations/1749894936_updated_trails.go:37-39` | Correct | |
| 19 | `summit_logs.photos` thumbs `300x300`,`600x0` | `db/migrations/1790240000_register_thumb_sizes.go:18` | Correct | |
| 20 | Server stripper only at 2 call sites | `db/routes/trail_highlights.go:1246`, `db/routes/trail_live.go:684` | Correct | |
| 21 | JPEG stripper drops APP1 without baking orientation | `db/util/image_exif_strip.go:165-171` | Partial | Code reading right; impact overstated — both call sites receive app photos already baked by `img.bakeOrientation` (`app/lib/util/live/exif_photo_verifier.dart:112`). Only web/API uploads would rotate |
| 22 | `trails.photos` / `summit_logs.photos` "stored raw with GPS" | `db/main.go` (no hook) | Partial | No **server** hook (true). But the app's main publish path strips client-side: `tour_publish_provider.dart:73-105` (free recording, `sanitizePhotoFilesToTemp`) and `:311-321` (summit log). Leak remains for `trail_create_screen` uploads, web and raw API |
| 23 | Summit-log outbox upload "bypasses EXIF stripping completely" | `app/lib/services/outbox/live_outbox.dart:649-655,1057-1066` | Wrong claim | Caller passes pre-stripped `photoBytesList` and `photoPaths: const []` (`tour_publish_provider.dart:343`) |
| 24 | Client stripper: bake orientation, 1280 px, `exif.clear()`, q82 | `exif_photo_verifier.dart:9,112,129` | Correct | |
| 25 | Highlight auto-hide at 3 reports | `db/routes/trail_highlights.go:31,1216` | Correct | |
| 26 | Hardcoded `?thumb=600x0` | `trail_highlights.go:277` | Correct | |
| 27 | No `user_blocks` / `community_reports` | `db/migrations/` | Correct | |
| 28 | No `massif` column | `db/migrations/` | Correct | |
| 29 | 32 massifs list | `app/lib/util/journal/massifs.dart:14` | Correct | `kDefaultRomaniaMassifs` |
| 30 | `share_plus` | `app/pubspec.yaml:60` | Correct | |
| 31 | `summit_logs` hook has no polyline | `db/hooks/summit_logs.go` | Correct | |
| 32 | `1080x0`/`480x0` not registered | migrations | Correct | |
| 33 | Feed must handle "4–8 MB camera originals" | — | Wrong claim | App-published photos are capped at **1280 px JPEG q82** (≈200–400 KB). Serving the original is already Reels-quality; new `1080x0` thumbs and BlurHash are optional |

**Unsourced / invented numbers in 08:** "40–60 % of Carpathian photos are landscape"; "80 % of weekend hikes finish Sunday evening"; ImageCache 80 MiB "safe on 3–4 GB devices" (reasonable, untested). The ranking SQL uses `1/(1 + age/halfLife)` while the text formula says `exp(−ln2·a/H)` — **the SQL does not implement the stated formula**.

---

## 6. Technical feasibility of the big proposals

| Proposal (report) | Verdict | Why | Simpler alternative |
|---|---|---|---|
| Offline `.rograph` per-massif graph + Python builder + Dart CSR A* in worker isolate (07) | **Sound but over-engineered for v1** | New file format, new build pipeline step, new download artifact, new A* engine, new junction engine. Size/latency numbers unsourced. It does solve unmarked OSM forks offline, which nobody else does. | **Phase 1:** massif packs already download every catalog trail's GPX (`massif_offline_pack_service.dart:579-590`). Junctions = where the active route crosses another *marked catalog trail* (bbox query on `TrailEntity`, as 07's own Tier 2). "+N min" = same time function over both GPX pieces. "Schimbi traseul?" = when the matcher snaps to another downloaded trail → reuse `planTrailSwitch` (already offline). Unmarked paths keep today's off-trail flow. Online Valhalla `alternates` optional. Revisit `.rograph` only if field tests show unmarked forks matter. |
| Segment-additive DIN 33466 with gentle-descent ramp (07) | **Partly sound, partly invented** | DIN 33466 itself is a recognised standard and fits Carpathian signposts better than raw Tobler. But applying `max + ½·min` per 25 m DEM segment changes the formula's meaning (it was built for whole legs) and amplifies DEM noise; the −10…−15 % ramp is the report's invention. Switching will lengthen every ETA noticeably — a UX change, not a bug fix. | (1) Wire `initialPaceFactor` from `FitnessPaceLevel` (real bug, a few lines). (2) Use **one** function everywhere (cards, planner, nav). (3) For "+N min" only consistency matters, since both branches go through the same function. Pick DIN on whole legs between junctions if the owner wants signpost-like times; validate against 5–10 real Salvamont signposts first. |
| 7-state `RouteSwitchStateMachine`, prompt at 40 m / 20 s, 6 simultaneous conditions, pedometer, baro veto (07) | **Over-engineered; thresholds unvalidated** | 28 m "off planned" is *below* the existing 35 m off-trail floor and inside canopy GPS error (10–30 m) → false prompts at Y-forks with parallel paths, exactly what it tries to avoid. 6 AND-conditions + 3 accuracy tiers + baro veto are hard to test and tune. | 3 states: **on route / on another known trail → ask "Schimbi traseul?" / off any path → existing red sheet**. Reuse today's off-trail confirmation (35 m, 3 fixes, 30 s); at the moment the red sheet would open, check if the hiker is within ~25 m of another downloaded trail and heading along it — if yes, show the calm prompt instead. Proactive pills are a separate, display-only feature. |
| `community_posts` collection + `community_likes`, `community_reports`, `user_blocks`, BlurHash, trust tiers, moderation dashboard, SQL ranking (08) | **Workable but heavy; duplicates data** | One row per photo means copying files out of `trails`/`summit_logs` (backfill duplicates storage). Ranking with `POWER`/`LN` depends on SQLite math functions in PocketBase's build; SQL ≠ stated formula. 02 proposes a much lighter path for the same goal. | v1: Go handler that reads public `summit_logs` + `trails` with photos, **flattens photos in memory**, orders by `created DESC` with optional massif/near filter and "max 2 per author per page". Add `polyline` to `summit_logs` (02's plan), add a likes table for summit logs, add `community_reports` + `user_blocks` (App Store needs them). Skip BlurHash/new thumbs (originals are 1280 px). Add `community_posts` later only if per-photo captions/likes become necessary. |
| 200 m start/end privacy trim with trailhead exemption (08) | **Sound** | Matches Strava practice; server-side trim before publishing the polyline is right. | Keep, but default the exemption on (most Romanian hikes start at trailheads/stations) and reuse the existing manual crop (`track_crop_sheet.dart`, `gps_track_cropper.dart`) rather than a new settings page with 0/200/500/1000 + privacy zones in v1. |
| `BackdropFilter` cannot blur MapLibre `SurfaceView` on Android `hc` (02) | **Correct** | Flutter cannot sample native platform-view pixels under Hybrid Composition; nav, planner, heatmap and full-screen maps are `hc` (verified). 02's tiered fallback (frosted solid fill over Android maps) is right. Caveat: iOS blur over a `UiKitView` map should be **tested on device** before promising "real Liquid Glass" there. Embedded maps run in texture mode (blur works, but costs the copy). | Translucent frosted fill (no blur) over maps on Android; real blur only over Flutter-only surfaces (feed, sheets). |
| Glass "+N min" pills with `BackdropFilter(σ12)` over the nav map, "negligible GPU cost" (07 §3.3) | **Wrong on Android** | Contradicts 02: on Android 12+ the nav map is `hc` (`navigation_screen.dart:4899-4900`), so the blur samples nothing. 07 only falls back on API < 31. | Same frosted solid pill on all Android; never claim blur over the map there. |

---

## 7. Contradictions between the three reports

| Topic | 02 says | 07 says | 08 says |
|---|---|---|---|
| Goal 2 engine | Online Valhalla `alternates: 2` + lower `minCrossTrackM` to 40–50 m using `collectPathsAround` | Valhalla is "optional enhancer only"; `collectPathsAround` "insufficient as primary"; on-device `.rograph` primary | — |
| Glass over map on Android | Never blur over `hc` map (Tier 3 frosted) | `BackdropFilter` pills over map on API ≥ 31 | Glass rail over feed (fine, no map) |
| Community backend | Add `summit_logs.polyline` + one reels endpoint over existing collections | — | New `community_posts` + 3 more collections |
| Photo privacy | Tour photos are EXIF-stripped (correct) | — | Trail/summit photos stored raw (only partly true) |
| Tab bar | 3 tabs, no center "+" | — | Mock shows 5-slot capsule `Hartă · Comunitate · + · Salvate · Eu` |
| Feed scopes | `Prieteni · Lângă mine · Toată țara` or `Toți / Prieteni` | — | `Aproape · Recente · Urmăriți` |
| Prompt copy | `Da, merg pe aici` / `Rămân pe al meu` | `Da, schimb` / `Nu, mă întorc` (brief's wording) | — |
| Dark ink / canvas | `#101B19` | `#1c302c` glass | `#131F1C` |
| Detector delay | "~3 min / 750 m" | "3–4 min, 300–750 m" | — (both overstate; real ≈2 min after 120 m) |

---

## 8. Must-fix before planning

1. **Pick one Goal 2 architecture.** Reconcile 02 vs 07. Recommended: phase 1 = catalog-trail junctions from massif-pack GPX + reuse `planTrailSwitch` + 3-state prompt; `.rograph` deferred to a later wave behind field data.
2. **Fix the Android glass contradiction** in 07 §3.3/§5.1: no `BackdropFilter` over `hc` MapLibre on any Android version; frosted solid pills only. Add "test iOS blur over `UiKitView` on device" as an explicit gate.
3. **Correct 08's privacy finding:** the app's tour-publish path already strips EXIF and bakes orientation (`tour_publish_provider.dart:73-105,311-321`, `exif_photo_verifier.dart:112-129`). Scope the server-side strip hook to defence-in-depth for `trail_create_screen`, web and API uploads; it is still worth doing, but not "critical, every photo leaks".
4. **Pick one community backend:** 02's light plan (polyline on `summit_logs`, flatten photos in a handler, summit-log likes, reports/blocks) vs 08's `community_posts`. Recommended: light plan for v1. If 08's ranking is kept, make the SQL match the formula.
5. **Fix the time-model step order:** first wire `initialPaceFactor` (confirmed bug) and use one function everywhere; then decide DIN vs current with real signpost data (Jepii Mici "4 h–4 h 30" is uncited).
6. **Replace 07's 28 m / 40 m / 20 s thresholds** with values at or above the existing 35 m / 3-fix / 30 s off-trail gate, or justify with recorded tracks (the repo has field-test data sources).
7. **Correct 02's numbers:** IconButtons 114/150 without tooltip; 11 AnimationControllers; 19 `Card(`; drop the `app_ro.arb:700` color claim; downgrade C1 `onSecondary` to Medium (never read directly); mark map overlaps (a), (c), (d) as conditional and (b) as intentional design; note embedded maps use texture mode.
8. **Unify IA, labels and palette across reports** before the plan names files: number of tabs (3 vs 5), feed scope names, prompt button copy (use the brief's `Da, schimb` / `Nu, mă întorc`), dark ink hex.
9. **Remove or source invented figures** used in decisions: `.rograph` sizes/latency, HDX road counts, "40–60 % landscape photos", "80 % Sunday evening", "4–8 MB originals".
