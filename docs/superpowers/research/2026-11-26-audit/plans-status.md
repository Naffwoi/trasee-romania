# hiiko: status of all implementation plans (2026-11-17 → 2026-11-26)

Audit date 2026-11-26. Read-only. Repo `/Volumes/SSD extern/Proiecte/Maps`, branch `feat/accounts`, HEAD `a522f128` + ~740 uncommitted changes.
Method: "done" means the plan's files, classes, ARB keys, migrations and routes exist in the CURRENT working tree and are wired (imported or called somewhere). Commits were not used. Checkbox ticks inside the plans are unreliable (Waves I/J/K have none ticked although the code exists). Tests were not run. The baseline numbers come from the Wave M deviations (flutter analyze 0/0/137 infos; flutter test 3 949 passed; vitest green; go test green).
Detailed evidence per plan is in the appendices (parts A–E, written by 5 parallel read-only audits) and in section F (written by hand).

## 1. Summary table

| # | Plan (file) | Date | Scope | Status | Open tasks |
|---|---|---|---|---|---|
| 1 | google-maps-location-compass | 11-17 | Location puck, accuracy halo, compass, 3-state locate button (web and app) | done | 0 |
| 2 | trail-waze-alerts-sos-presence | 11-17 | Live reports, landmarks, SOS rescue, 30 m presence (short plan) | done (`trail_presence` table later dropped by Wave D; presence now kept in memory) | 0 |
| 3 | offline-ble-sos-group | 11-18 | BLE multi-hop SOS mesh, store-and-forward relay, group over Bluetooth | done | 0 (device test is owner work) |
| 4 | perf-phase1-go-ram-store-sqlite | 11-18 | Go `LiveMemoryStore`, SSE hub, SQLite tuning, streaming GPX, Meili token cache | done | 0 |
| 5 | perf-phase2-direct-go-sse-files-http3 | 11-18 | Go-direct live/files, VAPID in Go, Caddy HTTP/3, native HTTP/3, resumable pmtiles, split APK | mostly done | 3 |
| 6 | perf-phase3-mobile-battery-isolates | 11-18 | Stationary sleep, `MountainPowerEngine`, radio coalescing, `.dem16`, nav isolate, KML/FIT transcoder | done | 0 |
| 7 | perf-phase4-web-workers-maplibre-bundle | 11-18 | Web worker DEM, puck perf, PWA power governor, lazy bundles, fonts, SSR N+1 | done | 0 |
| 8 | phase1-salvamont-map-and-phones | 11-18 | Salvamont dataset, offline resolver, map layer, SOS card (web and app) | done | 0 |
| 9 | phase2-sos-112-gsm-viewshed-exif | 11-18 | 112 coordinates, SMS 113, GSM viewshed, EXIF strip, photo reports | done (EXIF file renamed to `db/util/image_exif_strip.go`) | 0 |
| 10 | phase3-solar-shadow-avalanche-peaks | 11-18 | Sun ephemeris, slope/shadow tiles, ridge sunset vs ETA, peak finder | done | 0 |
| 11 | phase4-satellite-snow-hazards-rail | 11-18 | Satellite/snow overlays, FIRMS/GFW hazards, weather, street preview, „Cu trenul” | done | 0 |
| 12 | smart-navigation-group-ui | 11-18 | Cooperative GPS, pace coasting, rejoin, live Group, „Deep Slate” look | done (its look is superseded by RD1) | 0 |
| 13 | accounts-guest-mode | 11-19 | Own accounts, guest mode, no wanderer.to | done | 0 |
| 14 | accounts-review-fixes | 11-19 | Review fixes F1–F4 | done | 0 |
| 15 | audit-wave-plan | 11-19 | Waves A, A2, B, A3, plus Wave C and D backlog | done; the backlog is superseded by plans 17 and 18 | 0 |
| 16 | ux-cleanup-phase1 | 11-19 | Cluster bbox, auto-load, glossary, Salvamont, end-hike sheet, off-trail alert | done | 0 |
| 17 | wave-c-protocols | 11-19 | Write protocol, device sessions, outbox, consent, cluster tiles, nav split | done | 0 (owner deploy flags only) |
| 18 | wave-d-redesign | 11-20 | 5-tab shell, trail page, safety screens, Comunitate and Eu | mostly done; shell superseded by RD2 | 5 |
| 19 | wave-e-map-data-polish | 11-20 | Zoom, Romania bounds, map layers, trail lines, credits, loops, data scripts | done in code; owner Data run pending | 0 (+ Data run) |
| 20 | wave-e2-fixes-sos-wind | 11-20 | Fixes from verification, SOS info, start-permission order, ridge wind | done | 0 (+ two-phone check) |
| 21 | wave-e3-small-fixes | 11-20 | SOS banner, burst, wind card, scripts | done | 0 |
| 22 | wave-f-field-test-fixes + folder (00, 01, 02, g1a–g6) | 11-21 | GPS pipeline, compass and barometer, group, route switch, SOS on screen, crashes, main map during a hike | done (all G1a–G6) | 0 (device checks pending) |
| 23 | bluetooth-power-prompt | 11-23 | „Pornești Bluetooth?” once a day at start | **not started** | 7 |
| 24 | wave-g-audit-simplify | 11-23 | Security, perf, DRY, file splits, dead code, guard backlog | partial (parts absorbed by Waves H and M) | ~19 line items |
| 25 | wave-h-unified-audit-fixes | 11-23 | Phase 1 security and SOS honesty (24 tasks) + Phase 2 backlog | Phase 1 done; Phase 2 mostly open | 11 |
| 26 | wave-h4-verification-fixes | 11-24 | SOS attempt identity, body caps, seed guard | done | 0 |
| 27 | wave-i-smart-outdoor-upgrade + folder (I1–I4) | 11-24 | GPS reliability, outdoor HUD, smart field features, trip assistant, heatmap, health | I1–I3 done, I4 mostly done | 1 |
| 28 | wave-j-komoot-routing-upgrade + folder (J1–J4) | 11-24 | Waytypes and SAC, fitness pace, planner, multi-day, highlights, wake-for-turns, climbs | J2 and J3 done; J1 and J4 mostly done | 2 |
| 29 | redesign-research-plan | 11-25 | Research tasks R1–R8 for Antigravity | done (16 reports in `research/2026-11-25-redesign/`; name and gold decisions overridden by 11-verification) | 0 |
| 30 | wave-k-integration-fixes | 11-25 | K-1 narrow overflow, K-2 TS test type, K-3 test hack | done (Deviations: „None”) | 0 |
| 31 | wave-m-swarm-audit-fixes | 11-25 | M1 defects, M2 dead code, M3 one source of truth, M4 perf | done (Deviations section filled in; OPS-26 and OPS-30 skipped on purpose) | 2 skipped + owner D1 |
| 32 | **hiiko-redesign-waves (RD1–RD12)** | 11-26 | Tokens and Figtree, 3 tabs, trail page, nav, SOS, reels, Eu, 3D/Slopes, website, brand, trail alerts, winter | **not started** (RD12 is largely pre-built by plan 33) | 73 tasks (≈64 after the RD12 overlap) |
| 33 | wave-k-slopes-winter-telemetry-upgrade + folder (K1–K4) | 11-26 | Ski touring segmentation, timeline editor, snow verdict, day periods, avalanche exposure, replay, compare, planned trips, season YTD, auto-update | mostly done | 1 (+ RD12 rework) |
| 34 | wave-m-mapillary-and-missing-trails | 11-26 | Mapillary trailhead photos, „Poze de pe teren” layer, missing-trail detector | not started (a street-preview strip from plan 11 already exists) | 7 |
| 35 | wave-p-trail-photo-sources | 11-26 | Stock and open photo sources, acceptance rule, credits | not started (only the owner's Flickr key is in place) | 11 |

Totals: 35 plan units (60 files counting folder sub-files). 26 are done, 6 are mostly done or partial, and 4 are not started (bluetooth-power-prompt, redesign RD1–RD12, Mapillary, Wave P).

## 2. Open tasks per plan (only plans with something open)

### perf-phase2 (3)
- T6: `deploy/nginx.trasee.conf` never created; only `deploy/Caddyfile` exists. This is fine if Caddy is the chosen proxy (owner).
- T6: `web/src/server_boot.test.ts` is missing.
- T6: `deploy/Dockerfile.web` still runs `npm ci` and can start `watcher.js` when the upload settings are on. `GOMEMLIMIT` is 1200MiB in `deploy/docker-compose.prod.yml`; the plan said 420MiB and no later plan records the change.

### wave-d-redesign (5)
- D3b / H11: native SOS push (FCM and APNs) not started. No `firebase_messaging`. Owner-blocked.
- H20: iOS Live Activity not started (`app/ios/TrailLiveActivity/` missing). Needs a Widget Extension target. The redesign lists it under „Not in this plan”.
- DD-4.5: „Provocarea lunii” deferred.
- DD-4.9: likes on summit logs deferred. Now owned by **RD6-2**.
- D4 cleanup: dead guest and own-profile branches still in `profile_screen.dart` (`_buildGuestProfile`). Now folds into RD7-2.

### bluetooth-power-prompt (7, not started)
- T1: 5 ARB keys `bluetooth_power_*`.
- T2: `AdapterPower` enum + `getAdapterPower()` / `requestEnableAdapter()` in `ble_mesh_engine.dart`.
- T3: `app/lib/services/ble/bluetooth_power_prompt.dart` (once a day, „Nu mai întreba”).
- T4: wire it as the last step of `runStartPermissions`.
- T5: Android `ACTION_REQUEST_ENABLE` in `BleProximityPlugin.kt`.
- T6: iOS power alert moved to a temporary `CBCentralManager`. `BleProximityPlugin.swift:305` still shows it on permission request.
- T7: checks.

Must be reconciled with RD7-1 onboarding.

### wave-g-audit-simplify (~19 items, partial)
P2 proxied map style provider · P3 `.select` on `localSettingsProvider` · P4, P6–P14 perf items (unverified) · P5 rescue route off the UI isolate · R1 one Earth radius and `scripts/lib/geo.py` · R3 shared `formatClock` · R5/R6 `verifyLiveInternalSecret` middleware (41 calls) · R7/R8 remove `isRo ?` (97 lines left) · R9 `scripts/lib/` · R10 one Salvamont JSON + hash check · X1–X12 god-file splits (`navigation_screen.dart` is now 6 375 lines) · G-DEAD leftovers (`flutter_rotation_sensor` needs `pod install`; npm `chartjs-plugin-zoom`, `@turf/distance`) · C1 SOS test vectors · C2 nav golden fixtures · C3 thresholds contract · C5 CI cap on `isRo` and untranslated keys · C6 generated-files policy · C7 no-6371 lint · C8 field replay in CI (conflicts with DF-7, see §4).

### wave-h-unified-audit-fixes (11)
- Phase 1 simulator pass never done: SOS button overlap, start → exit → start, approximate-location dialog, German locale.
- Phase 2:
  1. F-07: BLE SOS app-wide (`SosRelayFlusher` still owned by `NavigationScreen`).
  2. F-37: Android foreground service while my SOS is active.
  3. F-09: offline Explore map from `TileProxyServer`.
  4. F-41 / P5: rescue route and GSM spot off the UI isolate.
  5. Efficiency items (= Wave G P*).
  6. R1–R10 + golden fixtures (partial).
  7. Drop `isRo` + CI cap.
  8. Splits X1–X12.
  9. Dead code (mostly done).
  10. Abuse hardening F-21, F-22, F-08 (unverified).

### wave-i I4 (1)
- I4-4 / DI-15: no `health` package and no real Health Connect / HealthKit sync. RD12 lists Health as not in scope, so this is probably drop or defer.

### wave-j J1, J4 (2)
- J1-2: `EtaCalculator(initialPaceFactor:)` is never passed, so the fitness pace does not reach the live ETA. Owned by **RD4-3**.
- J4-2: no settings UI for `ClimbsAutoSwitchMode`; 5 ARB keys `navClimbs*` missing (Wave J ARB 100/105).

### wave-m-swarm (2 skipped + 1 decision)
- OPS-26: `ios-latest` tag collision / run number. Skipped under the hard limit on release workflows.
- OPS-30: unpinned downloads and root `USER` in the Dockerfiles. Skipped.
- D1 (owner): massif delta sync wire-or-delete was left „untouched, decide later”.

### hiiko-redesign-waves (73 tasks, not started)
Evidence it has not started:
- `app/lib/theme/hiiko_tokens.dart` does not exist and there is no Figtree font in `app/assets/fonts` or `web/static/fonts`.
- `grep -ri hiiko app/lib web/src` finds nothing.
- `sos_send_screen.dart`, `glass_map_button.dart`, `eta_to_me.dart`, `hazard_ahead.dart`, `snow_segmenter.dart`, `junction_alternatives.dart`, `db/hooks/community_feed.go`, `db/hooks/exif_strip.go` and the `summit_logs` polyline migration are all missing.
- `wanderer_layout.dart` still has 5 tabs + „+”.
- No „Wave RDn — Deviations” section and no `*-check-RDn.md` files.

Tasks:
- RD1-1…5: tokens, Figtree, radii and `onSecondary`, map style colours, web tokens.
- RD2-1…5: 3-tab capsule, „+” and Salvate moves, map home, layers sheet, selected-trail card.
- RD3-1…6: trail page order and hero, stats, reviews, sticky bar, „Înainte să pleci”, tags.
- RD4-1…7: dropped turn steps, „+N min” alternatives, pace factor (= J1-2), „Schimbi traseul?”, nav UI, sunset alert, summit/finish/recap.
- RD5-1…5: SOS countdown screen, incoming popup, „Ajutorul vine”, group ETA, emergency contact and low battery.
- RD6-1…7: `summit_logs.polyline`, likes, reports and blocks, server EXIF, reels UI, profile and notifications, 200 m trim.
- RD7-1…5: onboarding, Eu hub, saved and lists, offline manager, settings.
- RD8-1…6: sun scrubber, compass sheet, massif and cabin page, Slopes Jurnal and stats, 7-day conditions, trail portion.
- RD9-1…6: website nav, home, `/comunitate`, `/aplicatia` + `/siguranta`, map and trail, login and mobile.
- RD10-1…5: display name and ARB brand, icons and splash, web meta, remove IBMPlexSans, owner steps.
- RD11-1…7: line icons, hazard-ahead popup, report grid, „Acum pe traseu”, hazards on map home, ridge wind popup, crowd histogram.
- RD12-1…9: winter.

RD12 already exists in code from Wave K-ski, as follows:
- **Exists:** RD12-2 (`activity_segment_classifier.dart`), RD12-3 (`track_timeline_editor_sheet.dart`), RD12-4 (`trail_how_it_rides_card.dart`, `trail_day_periods_card.dart`, migration `1793900000`), RD12-6 (`track_replay_player_sheet.dart`, `track_replay_heatmap_layer.dart`), RD12-7 (`journal_season_comparison_card.dart`), RD12-9 (policy enum + UI in `settings_offline_regions_screen.dart`).
- **Partly exists:** RD12-5 (`ski_touring_stats_strip.dart` in `nav_stats_sheet.dart`).
- **Truly open:** RD12-1 (`activity_type` on recordings; K stores sport mode only in prefs) and RD12-8 (piste layer; 0 `piste` refs in the map style). RD12 also needs a restyle and renaming pass.

### wave-k-slopes K1–K4 (1)
- K4-4: `OfflineAutoUpdateCoordinator` (`app/lib/services/offline_auto_update_coordinator.dart`) is not imported or called anywhere. The policy can be set in settings, but nothing triggers the 24 h auto-update. Its test exists.

Everything else in K1–K4 exists and is wired:
- ARB K1–K4: 88/88 keys present.
- Migration `1793900000_snow_firmness_and_trips.go`.
- `db/routes/planned_trips.go` + `/trips/{id}/activate-group`.
- `planned_trips_screen.dart`, `compare_activities_screen.dart`, `route_avalanche_exposure_analyzer.dart` (used in the trail panel and the planner), `drive_away_reminder_detector.dart` (in the nav screen).

### wave-m-mapillary-and-missing-trails (7, not started)
- M-0 (owner): accept the Mapillary terms.
- M-1: `scripts/mapillary_trailhead_images.py`.
- M-2: site „Vezi locul de plecare”.
- M-3: app trailhead photo. A Mapillary street preview already exists from phase 4: `db/services/env/street_preview.go`, `app/lib/components/trail/trailhead_street_preview_strip.dart`, `trail_info_panel.svelte`. Reuse it, don't duplicate it.
- M-6: ask the hiker for a trailhead photo (canvas M5).
- M-4: „Poze de pe teren” layer.
- M-5: `scripts/find_missing_trails.py` + drafts, published directly after one dry-run review.

### wave-p-trail-photo-sources (11, not started)
- P-0 (owner keys; Flickr non-commercial key already saved in `~/.config/hiiko/flickr.env`).
- P-1 destination point per trail.
- P-2 acceptance rule (`scripts/photo_match.py`).
- P-3 Openverse needs coordinates.
- P-4S Unsplash, Pexels and Pixabay adapters (`scripts/photo_sources.py`).
- P-4 Flickr.
- P-5 Mapillary adapter. Shares the token and terms with plan 34; run them together.
- P-6 full credits + shared destination photo.
- P-7 review CSV + dry run.
- P-8 credits in app and web: `license_url`, `author_url` and `notice` are not in `photo_credit.dart`, and there is no „Imagine ilustrativă” label.
- P-9 owner run.

## 3. Duplicates and renames

| Clash | Plans | Proposed unique id |
|---|---|---|
| Two **Wave K** | `2026-11-25-wave-k-integration-fixes.md` (3 small fixes, done) and `2026-11-26-wave-k-slopes-winter-telemetry-upgrade.md` + `2026-11-26-wave-k/` (winter, K1–K4) | **K-INT** (11-25) and **WS** = „Winter/Slopes” with sub-waves **WS1–WS4** (11-26). Rename folder `2026-11-26-wave-k/` → `2026-11-26-wave-ws/`. The redesign's „narrow-screen test pattern from Wave K” means K-INT. |
| Two **Wave M** | `2026-11-25-wave-m-swarm-audit-fixes.md` (M1–M4, done) and `2026-11-26-wave-m-mapillary-and-missing-trails.md` (tasks M-0…M-6, so „M-1” vs „M1-1” is ambiguous) | **M** stays for the swarm-audit fixes. Mapillary becomes **MPL** (tasks MPL-0…MPL-6). Better still, merge MPL into Wave P (both need the Mapillary token and terms, and P-5 overlaps M-1). |
| „Phase 1–4” used twice | `phase1-salvamont…phase4-satellite` (features) vs `perf-phase1…perf-phase4` (performance), same day | **FEAT-1…4** and **PERF-1…4** |
| Task-prefix collisions | Wave E2 uses F-A…F-F (≠ Wave F); Wave E3 uses G-A…G-E (≠ Wave G); Wave F groups are G1–G6 (≠ Wave G); the audit-wave plan's backlog „Wave C/D” vs the real Wave C/D plans | Prefix tasks with the wave id in the master plan: E2-A…, E3-A…, F-G1a…F-G6, G-P1…, H-F07… |
| Missing letters | No plan file for Wave L (swarm audit report only), N or O; Wave H.3 exists only as a verification | Note this in the master index so nobody looks for them |
| Scope duplicates | **RD12 (winter) ≈ WS1–WS4.** **RD11-2** hazard-ahead overlaps live reports from plan 2 / Wave D3 (`trail_report` popups). **RD4-3 = J1-2.** **RD6-2 = Wave D DD-4.9.** **RD8-1** sun scrubber vs phase 3 `solar_time_scrubber`. **RD2-4** layers sheet vs phase 3/E-C `MapLayersSheet`. **Wave G ⊂ Wave H Phase 2.** **P-5 ≈ MPL-1.** | In the master plan, keep ONE owner per item: RD wins on UI; WS keeps engine code; Wave G is folded into H-Phase-2 as a single „Tech-debt” wave. |
| Plan title | `hiiko-redesign-waves.md` header says „RD1–RD10” but contains RD11 and RD12 | Retitle „RD1–RD12” |

## 4. Conflicts (and which wins)

Rule: the newest owner-approved plan, `2026-11-26-hiiko-redesign-waves.md` (RD), wins. Where RD is silent, the later plan wins.

1. **Shell.** Wave D gives 5 tabs (Explorează · Comunitate · + · Salvate · Eu); RD2 gives 3 tabs (Hartă · Comunitate · Eu), no „+”, Record on the map, Salvate inside Eu. **RD wins.** The code still has the Wave D shell.
2. **Visual identity.**
   - smart-nav and Wave D use „Deep Slate” navy `#242734`; research 00/09 use gold `#C9A96E` and IBM Plex. **RD1 wins:** green tokens, no gold, Figtree.
   - perf-phase4 bundled IBMPlexSans `.woff2`; it is removed in RD10-4.
   - SOS red: phase 2/3/4 and perf-phase4 reserve `#DC2626`; RD uses `sos #B62F24`. Keep the rule „red only for SOS/danger” with RD's hex.
3. **Brand.**
   - Old names: „Trasee România” (perf, smart-nav, `deploy/Caddyfile`, APK names, `/install`), „wanderer/Wanderer” (Info.plist, AndroidManifest, ARB, I/J strings), „Urmea” (research 00/05/06), „Culmi”.
   - **RD10 wins:** „hiiko”, lowercase, display name only. Bundle IDs, packages, collections and URLs stay.
   - Domain `trasee.skillfy.ro` stays the backend until the owner moves it.
4. **SOS flow.**
   - Wave C D12 and Wave D DD-3.10: 112 comes first, one tap dials, never an automatic SOS. RD5-1: a 5 s countdown that sends at 0, then an „automatic steps” list.
   - **RD wins on the flow.** The user still starts it; the countdown is cancellable, so it is not an „automatic SOS without user action”.
   - **RD's row „Am trimis locația la 112 / Salvamont” contradicts reality.** The app only opens the dialer (and SMS 113 only for registered numbers). The owner must approve honest wording before RD5 runs.
5. **„Schimbi traseul?” buttons.** RD's „Da, schimb” / „Rămân pe al meu” replace Wave F G3's „Nu, mă întorc”. RD wins.
6. **Community data model.** Research 08 wants a new `community_posts` collection. RD6 uses reels on `summit_logs` in v1. RD wins; `community_posts` moves to „needs owner decision”.
7. **Routing.** Research 07 wants a `.rograph` offline graph; RD defers it. RD4-2 uses massif-pack junctions. RD wins.
8. **Winter (RD12 vs WS).**
   - Activity types: RD12-1 uses drumeție / schi de tură / pârtie / rachete (4); WS uses `ActivitySportMode` hiking / skiTouring / alpineSki / snowboard / snowshoe (5, prefs only). **RD wins on labels.** Map alpineSki + snowboard to „pârtie” and store `activity_type` on the recording.
   - Policy names: RD12-9 `wifi` vs WS `wifiOnly`. Keep the code enum and only align labels.
   - RD12 says „friend tug-of-war comparisons” are out of scope, but WS3 shipped `TugOfWarStatBar` comparing **your own** two activities. That is compatible; just never extend it to friends without an owner decision.
   - RD Do-not-claim says „no avalanche forecast, we only colour slopes”, but WS2 `RouteAvalancheExposureAnalyzer` shows exposure numbers on the route and WS2 recommends crampons (DK-14). The copy must say „pante peste 30°”, never risk or forecast. Audit the strings in RD12/RD8.
9. **Pace levels.** RD4-3 names `slow`/`fast`; the code has `FitnessPaceLevel` relaxed…veryFast. Keep the code enum and map the labels.
10. **Sunset.** The Wave I voice coach already speaks sunset; RD4-6 adds a sunset alert. Only one may fire, and nothing may advertise a darkness alert until RD4-6 ships.
11. **Start permissions.**
    - Wave E's Bluetooth-at-start was replaced by E2's order: location → notifications → Bluetooth.
    - bluetooth-power-prompt adds an adapter-on step after that.
    - RD7-1 onboarding must keep this order and include the power prompt (or drop the prompt plan).
12. **Android permission.** perf-phase3 removed `ACTIVITY_RECOGNITION`; Wave F re-added it for the step counter. The later plan wins (Wave F). Owner must fill in Play Data safety.
13. **Memory limits.** perf-phase2 set 420MiB / 512m; compose has 1200MiB / 1536m (undocumented). Current config wins; record it in the master plan.
14. **Field replay in CI.** Wave G C8 wants real tracks in CI; Wave F DF-7 keeps them out of git for privacy. **DF-7 wins.** Use synthetic fixtures instead.
15. **Wave G helpers.** `util/persist/atomic_json_file.dart` and `scripts/lib/geo.py` were superseded by Wave M's `util/io/atomic_write.dart` and `util/geo/geo_math.dart`.
16. **Health.** I4-4 says gate Health Connect / HealthKit; RD12 says it is not in scope. RD wins (not in scope).
17. **Sun mode.** Wave M D2b says leave `shouldSuggestSunMode` for the redesign; RD1-1 keeps `sunTheme`. RD7 or RD8 should wire it or delete it explicitly.
18. **Trail photos.** Wave E bundled Carpathian photos; Wave M D4 deleted them (`assets/images/carpathians/` removed) and commit `a522f128` added a logo placeholder. Waves P and MPL take over.
19. **Deploy targets.** The early plans deploy to `vps-pub`, `laptop` and skillfy domains; later hard limits say nobody deploys or sends SOS to `trasee.skillfy.ro`. The later rule wins: deploys are owner-only.
20. **Clean-room sources.** Waves I, J and WS were built by statically auditing „(PREMIUM)” APKs (AllTrails, Komoot, Slopes) kept in `~/Downloads`. This is not a code conflict but a legal flag for the owner (see §5).

## 5. Owner decisions and blockers pending

**Legal / licences**
- Privacy and terms are still `0.1-draft` („Textul politicii este în lucru.”). The web footer still has `[CONTACT_EMAIL]`. Add a privacy line for the family link and the medical-notes consent.
- hiiko: buy `hiiko.ro` + `hiiko.app`; trademark search/filing (phonetic closeness to „Hiko”); store names, subtitles and account display names (RD10-5).
- Open-Meteo free tier is non-commercial + CC-BY. That works only while hiiko „earns no money” (Wave P decision); otherwise pay or self-host.
- Esri World Imagery terms; OpenCelliD (CC BY-SA); OSM/Overpass ODbL attribution.
- Mapillary terms (CC BY-SA, commercial-use limits, no re-identification). Accept before MPL / P-5.
- Unsplash production access; written OK from Pexels for ~1 400 picks; Pixabay key; Magnific commercial use unclear (keep it off).
- Flickr: non-commercial key in use. Switch to a commercial key if ads, sponsors or paid features ever appear.
- AGPL + closed ObjectBox native library and the `6.0.0-preview.5` pre-release (Wave H F-11).
- Clean-room analysis of PREMIUM APKs (I, J, WS): decide whether to keep the APKs, and how to document clean-room.
- Moderation: who handles takedowns for highlights, reports and reels (J3, RD6-3; App Store 1.2 requires report/block).

**Keys / config / deploy**
- `.env.example` is missing `FIRMS_MAP_KEY`, `MAPILLARY_CLIENT_TOKEN`/`MAPILLARY_TOKEN`, `ANCPI_ORTHO_URL_TEMPLATE`, `EOX_CLOUDLESS_YEAR`, `OPEN_METEO_API_KEY`.
- `POCKETBASE_PROXY_SECRET` must be identical in Go and web; migrate the VAPID keys.
- SMTP for confirmation mail; `CONSENT_ENFORCE_WRITES`; `MIN_APP_VERSION`; Cloudflare cache rule for cluster tiles.
- Redeploy with migrations through `1793900000` and the Meili settings.
- VPS firewall: TCP 80/443 + UDP 443 (HTTP/3). Choose Caddy vs Nginx; `TRASEE_DOMAIN`.
- Confirm the 1200MiB / 1536m memory limits fit the VPS.
- `pod install` (owner only): `flutter_secure_storage`, `background_downloader`, removal of `flutter_rotation_sensor`.
- **Commit Waves F–M** (every later plan assumes it; HEAD is still `a522f128`).

**Store / platform**
- SOS push (D3b): Firebase project, `google-services.json`, `GoogleService-Info.plist`, APNs `.p8`, Push and time-sensitive entitlements.
- Apple Critical Alerts entitlement request.
- Xcode Widget Extension target for the Live Activity (or drop it; RD lists it as not in plan).
- Play Console: full-screen intent declaration; Data safety for `ACTIVITY_RECOGNITION` (Fitness info).
- `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` is not in the manifest. Decide whether to add it.
- The wake lock used by wake-for-turns needs a Play policy check.

**Data runs / field tests**
- Wave E Data run on production. The import script's default secret path still points at the old `maps.skillfy.ro` folder.
- MPL dry run → `--apply`, which publishes missing trails directly, without per-trail review. The owner chose this; flag it as a quality and safety risk.
- Wave P owner run (13 popular massifs first).
- Re-verify the Salvamont phone directory with ANSMR before launch.
- Two-phone BLE: range, locked phone, Android ↔ locked iPhone, SOS relay smoke test. Measure the battery cost of always-on BLE listening.
- Device battery runs (stationary sleep on iOS); Cronet fallback on AOSP; compass and barometer on real phones; Samsung crash records; PWA background on iOS Safari and Android Chrome.
- Wave H simulator pass (SOS overlap, start/exit/start, approximate location, German).

**Product questions still open**
- RD5 SOS wording (see §4.4).
- Health integrations (drop?).
- Massif delta sync wire-or-delete (Wave M D1).
- MTB badge or hide MTB routes.
- Minimum zoom 5 vs 5.5.
- `pb_auth` httpOnly.
- Approximate location: block navigation or „Continuă oricum”.
- SOS button size (56 dp default).
- Generated-files policy (Wave G C6).
- Large media in git (LFS/CDN).
- Remove `profile_screen.dart` dead branches once Eu is confirmed.
- RD „Not in this plan” items: `.rograph`, 3D terrain mesh, iOS Live Activity, GSM coverage layer, satellite messaging, `community_posts`, Slopes S2/S4/S7/S8/S9, logo refinement, DESIGN.md after RD1–RD3.
- Live lift status, resort partnerships, Garmin/Strava/Health, friend comparisons (RD12 exclusions).

## 6. Do-not-claim and safety rules to keep in the master plan

**Copy / marketing (RD „Do not claim”, l.49–51; wins over all)**
- No satellite messaging.
- No automatic „overdue” alert to a contact (the +30 min check-in is manual).
- No live darkness alert until RD4-6 ships.
- No avalanche forecast: we only colour slope angle. The slope legend keeps the ~30 m DEM caution (phase 3 l.47). The label is angle, not risk; this applies to WS2 exposure numbers too.
- Bluetooth SOS reaches Salvamont **only if a nearby phone has signal**. Never call it a „baliză” (offline-ble l.48).
- Salvamont 2025: 7 247 interventions, 8 025 people helped; „+11,3%” is for interventions only; no cause percentages.
- No „1 200+ trasee” or any count not read from the DB at build time.
- No Salvamont ETA we don't have (RD5-3); responder ETA only from fresh positions (< 2 min) and rounded.
- Mapillary: no „Street View on trails” (≈5 % footpath coverage); no Google-style Live View. The peak camera view is our own GPS + compass feature.
- Canvas data (train times, reviews, cabin facts, distances) is example data. Never copy it into the app.
- Battery savings figures in perf-phase3 (28–38 %, ~160–220 mW) are estimates, not measurements.

**SOS / 112**
- 112 first: one tap dials, and nearby hikers are alerted in parallel (Wave C D12). Never block SOS or live features behind consent or account (Wave C D6/D9, Wave D l.20).
- Never send an SOS automatically without the user starting it. An active SOS never auto-expires (DD-3.10, Wave D l.21). The RD5 countdown is user-started and cancellable.
- „SMS la 113 (numai dacă numărul tău e înregistrat la 113)” (phase 2 l.50, DD-3.3).
- Bluetooth nearby count is a lower bound, shown only when ≥ 1 (DD-3.4). The button label is „Anunță pe cei din apropiere” (DD-1.9).
- No green „semnal bun” without terrain data; show „terrain unknown” (Wave H l.152–155, 215–218).
- A locked or silenced iPhone does not ring until Critical Alerts are approved, and a killed app can't be woken without FCM/APNs. Don't promise either (Wave F l.93–94).
- Bluetooth SOS outside navigation works in the foreground only, never prompts, and its battery cost is unmeasured (F amendments l.368–371).
- Never send an SOS to production in tests or agents (`trasee.skillfy.ro`): a hard limit in every plan from E2 on.
- Red is reserved for SOS/danger only (now `#B62F24`).
- National Salvamont number: 0725 826 668 (UX phase 1 l.24).

**Privacy**
- Report photos are zero-EXIF / zero-PII, server-side too (phase 2 l.49, RD6-4). „GPS verified” is decided server-side only (DJ-10).
- Never expose `device_hash` in group data (smart-nav l.46). Public live routes strip `X-Internal-Secret`, `X-Device-Hash` and `X-Actor-Id` and never return `pushTargets` (perf-phase2 l.52).
- Outside navigation, only a position rounded to about 1 km, never counted as presence (Wave C).
- The family link keeps no track history; every member sees „Familia vede grupul”; noindex and no-store (DD-3.12).
- Start and finish privacy trim: 500 m in recaps (DI-14 / DK-10), 200 m in reels (RD6-7). The heatmap stays on the phone (DI-14).
- Medical notes need explicit consent (accounts plan l.22).
- Mapillary/Wave P: store image ids, not files; tokens never in the repo, tests or logs; credits always shown („© Mapillary” + contributor; „Foto: {author} pe Unsplash” with UTM; Pexels link; „Imagine ilustrativă · Munții {masiv}” when not the exact place).
- A forum photo stays its author's; naming the source is not permission (Wave E l.75). No NC/ND licences and no AI images (Wave P).

**Data honesty**
- Ratings, marking symbols and photo counts stay hidden until the data exists; „km de tine” only from a real GPS fix (DD-1.4/1.5).
- Peaks beyond 25 km are labelled „neverificat” (G1b).
- Ridge wind is a forecast: never show past hours, warn at 60/85 km/h, and note it can read higher than what is felt on low trails (E2 l.62, E3).
- Health: show „Disponibil după configurare” rather than a dead button (DI-15).
- No ShadeMap and no GPL code copied; keep AGPL headers (phase 3 l.44–45, gmaps l.39).
- No R2/S3/`cdn.*` storage (perf-phase4 l.44, owner).

**Process hard limits (all waves since F)**
- Agents never commit, push, deploy, run `pod install` or touch `app/ios/Podfile.lock`.
- No production writes without `--dry-run` and the owner's yes.
- No domain purchase, store change or trademark filing by agents.
- Antigravity implements; Claude Code verifies report-only after each wave.

## 7. Recommended order for the master plan

0. Commit Waves F–M + WS (owner).
1. Small open code: K4-4 wiring, J4-2 climbs setting, perf-phase2 T6 leftovers (or close them as „Caddy chosen”).
2. RD1 → RD2 → RD3 → RD4 (absorbs J1-2) → RD5 (wording decision first) → RD11 → RD6 (absorbs DD-4.9) → RD7 (absorbs the profile cleanup, the BT power prompt and onboarding order) → RD8 → RD12, reduced to RD12-1, RD12-8 and restyle/copy over the WS code → RD9 → RD10.
3. Photos: Wave P + MPL merged, after the owner's licence OKs.
4. Tech-debt wave = Wave H Phase 2 + Wave G remainder (splits, `isRo`, contracts, perf), after RD lands, to avoid file clashes with the RD streams.
5. Owner-gated items: SOS push, Critical Alerts, Live Activity, Health.

---

# Appendices: detailed evidence per group
# Audit part A — plans 2026-11-17 / 2026-11-18 (location, live community, BLE, smart nav, Salvamont phases 1–4)

Method: headings, Global Constraints, and Create/Modify lists for each plan; checked that every `app|web|db|scripts/...` path named in the plans exists on disk (all exist except one renamed file); grepped 3–10 distinctive identifiers per task in app/lib, web/src, db, scripts, and the native Android/iOS code. This is read-only; no repo file was touched.

---

## 1. 2026-11-17-google-maps-location-compass.md
- Scope: Google-Maps-style blue location dot with compass cone, accuracy halo and a 3-state location button, on web (MapLibre) and Flutter. Task 1 also sets up the upstream git remote and opt-in dev HTTPS.
- Status: **done**
- Evidence:
  - web: `web/src/lib/vendor/maplibre-user-location/{heading-math,compass-sensor,user-location-control}.ts` (+ tests, `puck-visuals.test.ts`); `UserLocationControl` used in `web/src/lib/components/trail/map_with_elevation_maplibre.svelte`; `web/tests/playwright/components/user-location-compass.spec.ts`
  - app: `app/lib/provider/compass_heading_stream_provider.dart`, `app/lib/provider/location_tracking_mode_provider.dart`, `LocationPuck`/`AccuracyHalo` in `app/lib/components/map/location_marker_layer.dart`
  - T1: `git remote upstream` → open-wanderer/wanderer.git; `VITE_DEV_HTTPS` + `basicSsl` in `web/vite.config.ts`
- OPEN tasks: none

## 2. 2026-11-17-trail-waze-alerts-sos-presence.md (short 4.5 KB plan; references a spec)
- Scope: Waze-style trail reports, permanent landmarks, SOS to people within 5 km with DEM A* routing to the caller, a "hikers here in the last 30 min" counter, VAPID web push, and Flutter parity.
- Status: **done** (code). The presence storage was changed later.
- Evidence: `db/migrations/1792000000_created_trail_live_community.go`; `web/src/lib/server/live/vapid_push.ts`, `web/src/routes/api/v1/live/reports/server.test.ts`; `app/lib/services/trail_live_service.dart`, `app/lib/components/navigation/{waze_report_sheet,waze_nearby_prompt,sos_banner_and_dialog}.dart`, `app/lib/components/trail/active_hikers_badge.dart`; `web/tests/playwright/components/trail-waze-sos-live.spec.ts`
- OPEN tasks: none in code. T6 (deploy to `vps-pub` / `trasee.skillfy.ro`) is an ops step and cannot be verified from disk. Its target is outdated (see contradictions).
- Note: the `trail_presence` collection was dropped by `db/migrations/1793310000_drop_trail_presence.go`. The 30-minute counter still exists as `activeHikers30m` (in-memory, `db/routes/trail_live_test.go:195`). The storage change was planned in perf-phase1 / wave-d / audit-wave.

## 3. 2026-11-18-offline-ble-sos-group.md
- Scope: "SOS fără semnal" (SOS without signal) and "Grup prin Bluetooth" (group over Bluetooth). A BLE multi-hop mesh with a binary codec, HKDF, an LRU dedup, a store-and-forward outbox, Lamport ownership claims, a backend `POST /live/sos/relay`, and native dual-role BLE plugins.
- Status: **done**
- Evidence: `db/migrations/1792200000_add_sos_relay_fields.go`; `app/lib/services/ble/{ble_mesh_protocol,ble_mesh_engine,sos_crypto_and_outbox}.dart` (Lamport, HKDF); `app/android/.../BleProximityPlugin.kt`, `app/ios/Runner/BleProximityPlugin.swift`; `AndroidManifest.xml:13` has `BLUETOOTH_SCAN` **without** `neverForLocation`, as the plan requires; Info.plist has `bluetooth-central`/`bluetooth-peripheral`. The word "baliză" appears nowhere in the code (the plan bans it).
- OPEN tasks: none in code. T7 (CI builds and deploy to `laptop`, smoke test of `/live/sos/relay`) is ops/owner work.

## 4. 2026-11-18-smart-navigation-group-ui.md
- Scope: cooperative group GPS fusion (IVW), a 1 Hz pace coaster, a forward-only rejoin corridor matcher, obstacle-aware Chaikin curved A*, a hybrid Valhalla router, live groups (`/live/groups/*`, SSE GroupCode), GroupSheet, and the "Deep Slate" visual identity on web and Flutter.
- Status: **done** (engine + groups). The visual identity is **superseded**.
- Evidence: `web/src/lib/navigation/{cooperative_gps_fusion,gps_pace_coaster,hybrid_rejoin_router,off_trail_router}.ts`; `app/lib/util/navigation/{cooperative_gps_fusion,gps_pace_coaster,off_trail_router}.dart`; `db/migrations/1792100000_created_trail_groups.go`; `app/lib/components/navigation/group_sheet.dart`, `web/src/lib/components/navigation/group_sheet.svelte`, `web/src/lib/stores/group_store.ts`
- OPEN tasks: none. T9 (Playwright + CI + deploy to `laptop`) is ops. `ForwardRejoin` is not a symbol; the behaviour lives in `hybrid_rejoin_router` / `track_position_matcher`.

## 5. 2026-11-18-phase1-salvamont-map-and-phones.md
- Scope: an offline Salvamont map layer (bases, posts, refuges) and an offline phone resolver (local/county/national, ridge borders). It covers the ANSMR+OSM build script, the web and Flutter layers, and cards in SOS, navigation and the trail page.
- Status: **done**
- Evidence: `scripts/build_salvamont_ro.py`, `scripts/salvamont_curated_directory.json`, `scripts/test_build_salvamont_ro.py`; `app/assets/data/salvamont_ro.json` (has `generatedAt`); the web copy is at `web/src/lib/data/salvamont_ro.json`, not `web/static/data` (an acceptable deviation). `web/src/lib/emergency/salvamont_resolver.ts`; `app/lib/components/map/{salvamont_map_layer,salvamont_point_sheet}.dart`, `app/lib/components/trail/trail_salvamont_card.dart`, `showSalvamontLayer` in `local_settings_provider.dart`; `web/tests/playwright/components/salvamont-map-and-sos.spec.ts`
- OPEN tasks: none

## 6. 2026-11-18-phase2-sos-112-gsm-viewshed-exif.md
- Scope: offline rescue coordinates in several formats (DMS, Karney UTM, Plus Codes) with an SMS 113 link; an offline "where can I get GSM signal for 112" finder (4/3-Earth refraction plus Fresnel zone, over the DEM); and EXIF verification and stripping for Waze report photos, both client-side and with a Go binary sanitizer.
- Status: **done**
- Evidence: `scripts/extract_romania_cell_towers.py` (+ test); `web/static/data/romania_emergency_112.json`, `app/assets/data/romania_emergency_112.json`; `web/src/lib/emergency/{rescue_coordinates,gsm_viewshed}.ts`, `web/src/lib/live/exif_photo_verifier.ts`; `app/lib/util/emergency/{rescue_coordinates,gsm_viewshed}.dart`, `app/lib/util/live/exif_photo_verifier.dart`; `db/migrations/1792200000_add_trail_reports_photo.go`; the Go sanitizer was **renamed**: plan `db/util/image_sanitize.go` → actual `db/util/image_exif_strip.go` (+ test, `db/routes/trail_live_photo_test.go`); `web/tests/playwright/components/sos-112-gsm-exif.spec.ts`
- OPEN tasks: none

## 7. 2026-11-18-phase3-solar-shadow-avalanche-peaks.md
- Scope: a peaks extractor, solar ephemeris, DemTileGrid with Horn slope, avalanche-slope and cast-shadow raster tiles, a ridge-sunset-vs-ETA solver, and a compass peak finder, on web (`terrain-slope://`, `terrain-shade://` protocols) and Flutter (PNG tiles via TileProxyServer).
- Status: **done**
- Evidence: `scripts/extract_romania_peaks.py`, `web/static/data/romania_peaks_v1.json`; `web/src/lib/navigation/{sun_calc,dem_tile_grid,ridge_sunset_calculator,peak_finder_engine,slope_aspect}.ts`, `web/src/lib/map/terrain_intel_protocol.ts`; `app/lib/util/navigation/{dem_tile_grid,ridge_sunset_calculator,peak_finder_engine,sun_calc}.dart`, `app/lib/components/navigation/peak_finder_sheet.dart`; Flutter `/slope/{z}/{x}/{y}.png` in `app/lib/services/navigation/nav_map_sources_controller.dart:641`; `web/tests/playwright/e2e/terrain-solar-peaks.spec.ts`; DEM caution note present (`slope_legend_note` in `app/lib/i18n/app_ro.arb:947`)
- OPEN tasks: none. `TerrainOverlayControls` (T9) does not exist; its toggles live in `MapLayersSheet` (`showTerrainSafetyLayers`, `app/lib/components/map/map_layers_sheet.dart:41`), which is an accepted re-home.

## 8. 2026-11-18-phase4-satellite-snow-hazards-rail.md
- Scope: hybrid satellite and snow raster layers, a wildfire scanner (NASA FIRMS) and a forest-disturbance scanner (GFW), mountain weather (Open-Meteo), gorge flood risk (GloFAS), a trailhead street preview (KartaView/Mapillary), and rail-accessible trails ("Cu trenul" = "by train"). This spans migration 1792300000, Meilisearch, the web and Flutter UI, and the Flutter `rewriteStyleForProxy` fix.
- Status: **done**
- Evidence: `db/migrations/1792300000_add_env_hazards_and_rail_trails.go`; `db/services/env/{firms_ingestor,gfw_disturbance_scanner,mountain_weather,street_preview,ancpi}.go`; cron `firms-wildfire-sync` at `db/main.go:568`; `app/lib/util/region/proxy_style_rewriter.dart`, `app/lib/util/map/raster_layer_composer.dart`, `app/lib/components/trail/{trail_environment_section,trailhead_street_preview_strip}.dart`; `web/src/lib/components/trail/trail_environment_card.svelte`, `web/src/lib/stores/trail_rail_filter.test.ts`; `web/tests/playwright/e2e/satellite-env-rail.spec.ts`
- OPEN tasks: none in code. Minor: `.env.example` lists none of the optional keys (`FIRMS_MAP_KEY`, `MAPILLARY_CLIENT_TOKEN`, `ANCPI_ORTHO_URL_TEMPLATE`, `EOX_CLOUDLESS_YEAR`, `OPEN_METEO_API_KEY`).

---

## (a) Owner-side decisions and blockers
- **Optional API keys (phase4 L49):** `FIRMS_MAP_KEY`, `MAPILLARY_CLIENT_TOKEN`, `ANCPI_ORTHO_URL_TEMPLATE`, `EOX_CLOUDLESS_YEAR`, `OPEN_METEO_API_KEY`. The app runs without them, and they are not documented in `.env.example`.
- **Open-Meteo licensing (phase4 L1727):** the free tier is non-commercial. Commercial use of hiiko needs a paid key or a self-hosted instance, so the owner must decide.
- **Esri World Imagery (phase4 L3354; `web/.../layers.ts:123`):** the owner must check Esri's terms of use for production and commercial use.
- **OpenCelliD merge (phase2 L184):** optional and CC BY-SA 4.0, needing a CSV download and attribution. The owner decides whether to run it.
- **Device tests:** BLE between Android and a locked iPhone (offline-ble L50); the 3-state compass on real phones (gmaps); SOS relay smoke test (offline-ble T7 Step 3).
- **Deploys:** waze T6 (`vps-pub`, `trasee.skillfy.ro`), BLE T7 and smart-nav T9 (`laptop:/var/www/maps.skillfy.ro`). These are owner ops steps and are outdated relative to the hiiko domains.
- **Data checks:** the Salvamont phone directory (25 SPJ + 16 SPL + national `+40725826668`) is curated by hand. The owner should re-verify the numbers with ANSMR before launch (phase1 L250). Re-run the peaks and cell-tower extractors when OSM is refreshed.
- **VAPID keypair:** auto-persisted (waze L20). Make sure it survives redeploys and volumes.

## (b) Safety, legal and "never" rules
- phase2 L50: the SMS 113 text must be ≤160 pure ASCII characters and "menționează explicit condiția STS de înregistrare prealabilă pentru 113" (it must say that 113 only works if the number was registered with STS beforehand). It is implemented: `app_ro.arb:1079` reads "(numai dacă numărul tău e înregistrat la 113)" ("only if your number is registered with 113").
- phase2 L49: the "Zero-PII / Zero-EXIF" guarantee. Raw EXIF GPS, date and device data never leave the phone, and the backend strips JPEG APP1..APP15/COM and WebP EXIF/XMP.
- phase2 L45 and phase3 L48: red `#DC2626` is reserved exclusively for the 112 button and active SOS.
- phase1 L47: the Salvamont layer and resolver must "NU interoghează niciodată" (never query) Overpass at runtime; they are 100% offline.
- phase1 L48: Salvamont numbers must be strict E.164 `^\+40[237]\d{8}$`, and the national dispatch number is dialled in E.164.
- phase3 L47: the "DEM Resolution Safety Disclosure". The slope legend MUST show the ~30 m DEM micro-terrain caution (implemented, `slope_legend_note`). The avalanche label is "Pantă avalanșă (>27°)" ("Avalanche slope (>27°)", L2901). It shows slope angle only, not avalanche risk.
- phase3 L44–45: no ShadeMap or other paid or proprietary SDK; never copy code from GPL-3.0 projects (OsmAnd, PeakOrama); show © Mapterhorn attribution.
- gmaps L39: keep the AGPL-3.0 headers.
- offline-ble L48: never use the word "baliză" (beacon). Use only "SOS fără semnal", "trimis prin Bluetooth" ("sent via Bluetooth"), "Grup prin Bluetooth". The BLE plan makes no claim of guaranteed delivery.
- smart-nav L46: never expose `device_hash` in group JSON or SSE; derive `memberId` one-way.
- smart-nav L47: never propose rejoin points behind the user, and never draw an automatic detour line when the user is more than 3 km from the trail.
- phase4 L53: GFW must use `umd_glad_dist_alerts` with GET, never HEAD and never `gfw_integrated_alerts`.
- phase4: attribution for every source (Open-Meteo CC BY 4.0, GloFAS, KartaView and Mapillary CC BY-SA 4.0, NASA GIBS, ANCPI, Esri, EOX).
- None of these plans contain an explicit "do not claim certified rescue" or "no GSM guarantee" sentence. The GSM finder copy should still say "probabil" ("likely"); look for those rules in later plans (wave C/D/E).

## (c) Contradicted or outdated by later plans
- **Brand:** smart-nav L560 refers to the `TraseeRomania-Android.apk` / `TraseeRomania-iOS` artifacts and `maps.skillfy.ro`; waze T6 refers to `trasee.skillfy.ro`. Both are superseded by **hiiko** (`2026-11-26-hiiko-redesign-waves.md`, which scopes renaming `CFBundleDisplayName`, InfoPlist.strings and `android:label` at L534).
- **Current code still uses "wanderer":** `app/ios/Runner/Info.plist:29,54` has CFBundleDisplayName/Name = `wanderer`. The Bluetooth usage strings (`Info.plist:121`, `en.lproj` and `ro.lproj/InfoPlist.strings:1`) say "Wanderer folosește Bluetooth…". These are pending the hiiko rename. The Dart package and Android namespace `com.openwanderer.wanderer` are upstream identifiers and are not user-facing.
- **Visual identity:** the "Deep Slate #242734 & frosted glass" rules (smart-nav L45, phase2 L45, phase3 L48) are superseded by the hiiko green palette (AllTrails-style, no gold; hiiko-redesign-waves L13–29).
- **Presence:** the waze plan's `trail_presence` collection was dropped (`1793310000_drop_trail_presence.go`), and the counter moved to in-memory storage (perf-phase1 / wave-d).
- **Paths:** phase2 `db/util/image_sanitize.go` → `db/util/image_exif_strip.go`; phase1 web data in `web/src/lib/data/` not `web/static/data/`; phase3 `TerrainOverlayControls` → `MapLayersSheet`.
- **Deploy target:** the plans deploy to `laptop` / `vps-pub` under skillfy domains. Check against the current deploy docs.
# Audit Group B — perf phases 1–4 (2026-11-18)

Read-only audit of current code on disk (branch feat/accounts, ~740 uncommitted changes). Status judged from files/identifiers, not git log.

---

## B1. 2026-11-18-perf-phase1-go-ram-store-sqlite.md
- **Date:** 2026-11-18
- **Scope:** Go backend: sharded in-RAM `LiveMemoryStore` + atomic snapshot, indexed `TrailLiveHub` with `Last-Event-ID` ring buffer, zero-SQL `/live/*`, wire deltas (`stateHash`, `?ack=1`, `stationary`), SQLite dual-pool tuning, streaming GPX parser, Meili token cache, N+1 removal, migration `1792400000`.
- **Status:** done (one config value deliberately diverged, see contradictions)
- **Evidence:**
  - `db/services/live/{memory_store.go,spatial_grid.go,snapshot.go}`; `LiveMemoryStore` used in `db/routes/trail_live.go`, `trail_live_store_bridge.go`, `db/sqlite_tuning.go`
  - `db/services/live/trail_live_hub.go` handles `lastEventId`/`resync_required`; `db/routes/trail_live.go` `stateHash`; `db/routes/trail_live_groups.go` `ackOnly` + `Stationary`
  - `db/sqlite_tuning.go`: `DataMaxOpenConns: 16`, `mmap_size(134217728)`, `liveSnapshotInterval = 60s`; `db/main.go:378` `OnTerminate`
  - `db/util/gpx_stream.go` + `db/util/gpxstream/gpx_stream.go` (`StreamGPXData`, `SimplifyLatLonMeters`); `db/util/meilisearch.go:592` `GenerateMeilisearchToken` with `searchSigningKeyCache` + `db/util/meilisearch_token_cache_test.go`; `db/hooks/users.go:43-44` skips reindex when icon unchanged; `db/hooks/feed.go` batches via `FindRecordsByIds`
  - `db/migrations/1792400000_optimize_trails_filter_and_indexes.go`; test moved to `db/tests/trailsfilter/trails_filter_plan_test.go` (plan path `db/tests/trails_filter_plan_test.go` — renamed, not missing)
- **OPEN tasks:** none in code.
  - Note (Task 4): `deploy/docker-compose.prod.yml` now has `GOMEMLIMIT: ${GOMEMLIMIT:-1200MiB}` and `DB_MEM_LIMIT:-1536m` instead of plan's `420MiB`/`512m`. Not documented in any later plan (grep found GOMEMLIMIT only in perf phase 1/2). Looks like an intentional raise, but owner should confirm the VPS RAM budget.

## B2. 2026-11-18-perf-phase2-direct-go-sse-files-http3.md
- **Date:** 2026-11-18
- **Scope:** Go-direct `/api/v1/live/*` (HMAC device hash, sharded rate limiter, native VAPID push via `webpush-go`), zero-copy `/api/v1/files|regions/*`, SvelteKit hooks fast-path, single-process web container, Caddy/Nginx HTTP/3, PWA SSE resilience, Flutter `native_dio_adapter`, resumable `.pmtiles`, APK `--split-per-abi` + `/install`.
- **Status:** mostly done
- **Evidence:**
  - `db/services/live/{device_identity.go,rate_limiter.go,vapid_push.go}`, `db/go.mod:6 github.com/SherClockHolmes/webpush-go v1.4.0`, `db/routes/{live_actor_auth.go,trail_live_public.go,public_files_and_regions.go}` (`http.ServeContent`)
  - `web/src/hooks.server.ts:62,76` fast-path for `/api/v1/live` and `/api/v1/files/`; `web/src/hooks.fastpath.test.ts`; `web/src/lib/live/live_client.ts` (`computeJitteredBackoffMs`, `lastEventId`, `?ack=1`, `1200` m threshold, `stateHash` cache)
  - `app/lib/services/platform_http_adapter.dart` (`NativeAdapter`), `app/lib/services/resumable_archive_downloader.dart`, `app/lib/services/trail_live_service.dart:713+` (`stateHash`); tests `app/test/services/{platform_http_adapter,resumable_archive_downloader,trail_live_wire_protocol}_test.dart`
  - `deploy/Caddyfile` (h1 h2 h3, `flush_interval -1` on SSE, Cloudflare trusted proxies); `.github/workflows/android_apk.yaml:49` `--split-per-abi`; `web/src/routes/install/+page.svelte` (arm64 ~20 MB link)
- **OPEN tasks:**
  - T6: `deploy/nginx.trasee.conf` never created (Caddyfile only). Probably fine if Caddy is the chosen proxy — owner decision.
  - T6: `web/src/server_boot.test.ts` missing (boot test for single-process server.js).
  - T6: `deploy/Dockerfile.web` still runs `npm ci` at build and can start `node watcher.js &` when `UPLOAD_FOLDER`+`UPLOAD_USER`/`ENABLE_UPLOAD_WATCHER` are set. The watcher is now conditional (not removed). `GOMEMLIMIT` is 1200MiB, not 420MiB.
  - T7: Playwright spec lives at `web/tests/playwright/components/live-sse-resilience.spec.ts`, not `.../e2e/` (only a path difference, nothing missing).
  - T10: `app/dist/TraseeRomania-Android.apk` is a CI output, not a repo file. Artifact names are still the old brand (see contradictions).

## B3. 2026-11-18-perf-phase3-mobile-battery-isolates.md
- **Date:** 2026-11-18
- **Scope:** Flutter battery and FPS: back-stack route hibernation, `CompassRatePolicy`, native `MountainMotionPlugin` (Android significant-motion/accel, iOS CoreMotion), 4-state `MountainPowerEngine` (stationary sleep, expedition mode, SOS override), `RadioSyncScheduler`, `BreadcrumbSlabStore` (24 B/pt), `.dem16` `DemTileGrid` + 200 m matcher grid, persistent `NavTerrainWorkerIsolate`, offline KML/KMZ/FIT/TCX transcoder.
- **Status:** done (one constraint later reversed on purpose)
- **Evidence:**
  - `app/lib/provider/nav_session_hibernation_provider.dart`, `app/lib/util/map/compass_rate_policy.dart`, `app/android/.../MountainMotionPlugin.kt` (`TYPE_SIGNIFICANT_MOTION`), `app/ios/Runner/MountainMotionPlugin.swift` (`CMMotionActivityManager`)
  - `app/lib/services/power/{mountain_power_engine.dart,radio_sync_scheduler.dart}`, `app/lib/store/breadcrumb_slab_store.dart` (used in `main.dart`, `session_gap_backfill.dart`), `expeditionBatteryMode` in `local_settings_provider.dart` + objectbox model; wiring in `app/lib/routes/navigation_screen.dart:775-788`
  - `app/lib/util/navigation/dem_tile_grid.dart` (`dem16`), `app/lib/util/route/track_position_matcher.dart:76 _kGridCellMeters = 200.0`, `app/lib/services/navigation/nav_terrain_worker_isolate.dart` (spawned from `nav_track_progress_controller.dart:619`, not directly from NavigationScreen/main as planned; refactored, still works the same way), `app/lib/util/gpx/offline_trail_transcoder.dart`
  - All 9 verification test files in the plan's final matrix exist under `app/test/...`
- **OPEN tasks:** none in code. Device-level battery and FPS validation (10 h Carpathian outing) is not evidenced.

## B4. 2026-11-18-perf-phase4-web-workers-maplibre-bundle.md
- **Date:** 2026-11-18
- **Scope:** Web PWA: `.dem16` worker + `nav_terrain.worker.ts`, single A* in `hybrid_rejoin_router`, dirty-gated accuracy layer + keyed markers + Path2D elevation, deadband compass + `PwaPowerGovernor` + GPU `line-progress`, lazy code splitting, woff2 fonts and trimmed FA/ofm.json, SSR N+1 removal and allowlist service worker, Playwright perf spec.
- **Status:** done
- **Evidence:**
  - `web/src/lib/navigation/{nav_terrain.worker.ts,nav_terrain_client.ts,nav_terrain_codec.ts,dem_tile_grid.ts,pwa_power_governor.ts}` (+ tests)
  - `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte` (`PwaPowerGovernor`, `line-progress`, visibility handling); `web/src/lib/components/navigation/live_elevation_sheet.svelte` (`Path2D`); `compass-sensor.ts` deadband
  - `web/src/lib/components/base/lazy_editor.svelte`, `web/src/lib/util/{location_icon_util.ts,bundle_split_guards.test.ts,static_assets_budget.test.ts}`, `web/scripts/optimize-static-assets.mjs`, `web/static/fonts/IBMPlexSans/*.woff2`, `web/src/service-worker.ts:131,141` (SSE and `/api/` bypass), `web/src/lib/stores/trail_ssr_and_sw.test.ts`, `web/tests/playwright/components/perf-phase4-web-maplibre.spec.ts`
  - `web/src/lib/components/mountain.svelte` correctly deleted (plan said Delete). `scripts/generate-openapi.js` exists at `web/scripts/` (scan false positive).
- **OPEN tasks:** none in code. The bundle-size target (Node 15 < 1,900 KB) and the frame budget were not re-measured in this audit.

---

## (a) Owner-side decisions / blockers
- **VPS/Caddy (P2 T6):** deploy `deploy/Caddyfile`; open **TCP 80/443 + UDP 443** on the host firewall for HTTP/3 (Caddyfile:2). Refresh the Cloudflare IP list (fetched 2026-11-19). Set `TRASEE_DOMAIN` (defaults to `trasee.skillfy.ro`) and `TRASEE_DOWNLOADS_DIR` (defaults to `/var/www/maps.skillfy.ro/downloads`). Choose Caddy vs Nginx; the Nginx variant was never written.
- **Secrets (P2 T1/T2):** `POCKETBASE_PROXY_SECRET` must be identical in Go and web, or every device_hash changes. VAPID keys go in `VAPID_PUBLIC_KEY`/`VAPID_PRIVATE_KEY`, or migrate the legacy `/app/uploads/.vapid_keys.json` via `VAPID_LEGACY_KEY_FILE` to `/pb_data/.vapid_keys.json` (0600). Losing them breaks existing push subscriptions. `VAPID_SUBJECT` is optional.
- **Memory budget (P1 T4/P2 T6):** confirm `GOMEMLIMIT=1200MiB` / `DB_MEM_LIMIT=1536m` / `WEB_MEM_LIMIT=1024m` / `SEARCH_MEM_LIMIT=1536m` (current) against the plan's 420MiB/512m and the VPS RAM.
- **Play Store (P3 vs Wave F):** `ACTIVITY_RECOGNITION` is now declared (Wave F DF-1 step counter). The owner must fill in the Play Data-safety "Fitness info" entry and may need the declaration that Phase 3 was designed to avoid.
- **Device tests (P3/P4):** real-device battery (10 h stationary/expedition), iOS background-suspension check in stationary sleep, Android AOSP Cronet fallback, PWA visibility hibernation on iOS Safari/Android Chrome.
- **Release (P2 T10):** GitHub release artifacts and the `/install` links point to `github.com/Naffwoi/trasee-romania/releases/.../TraseeRomania-*.apk/.ipa`. The repo/brand rename to hiiko is up to the owner (RD10-5 in `2026-11-26-hiiko-redesign-waves.md:540`).

## (b) Safety / legal "do not" rules (quoted briefly)
- P2:52: Go `/api/v1/live/*` must strip `X-Internal-Secret`, `X-Device-Hash`, `X-Actor-Id`, and must never return `pushTargets` from `POST /api/v1/live/sos` or `/sos/relay`.
- P2:51: `ComputeDeviceHash` must stay "100% compatibil pe biți" with the TS version (otherwise groups, votes and SOS lose their identity).
- P3:57: "Zero `ACTIVITY_RECOGNITION` pe Android" (no Health Apps declaration). **Now violated on purpose by Wave F** (see c).
- P3:58: on iOS in stationary sleep "NU apelează niciodată `Tracelet.stop()`", and keeps `DesiredAccuracy.lowest` instead.
- P3:59 / P4:48: an active SOS (own or responding) must immediately override stationary sleep and expedition mode and force high accuracy. P4:48 also says to never call `clearWatch` while the page is hidden.
- P4:49: the service worker must never `respondWith` on `/api/*`, `text/event-stream`, non-GET requests or HTML navigations.
- P4:50: `#dc2626` is "reserved strictly for active SOS".
- P4:44 / P1:39 / P2:50: "Per explicit user decision" no R2/S3, presigned URLs, or `cdn.*`/object subdomains; single-VPS local disk only.
- P3:7286: the battery numbers (e.g. "28–38% baterie", "~160–220 mW") are in a column labelled "Măsurat / Estimat". They are not measured on a device, so don't claim them as measured savings.
- None of the 4 plans has an explicit marketing/legal "do not claim" clause.

## (c) Contradicted by later plans / current state
- **Old brand/domain:** `deploy/Caddyfile:1,16` ("Trasee România", `trasee.skillfy.ro`, `maps.skillfy.ro`); `.github/workflows/android_apk.yaml:50-68` (`TraseeRomania-Android*.apk`, release title "Trasee România"); `web/src/routes/install/+page.svelte:11-15,60-72,226-261`. P2 contains 34 old-brand mentions, P4 one. This conflicts with the hiiko rebrand (`2026-11-26-hiiko-redesign-waves.md`, which still uses `trasee.skillfy.ro` as the live SOS server not to touch, and lists buying `hiiko.ro/.app` as an owner task).
- **ACTIVITY_RECOGNITION:** P3:57 required removal. `app/android/app/src/main/AndroidManifest.xml:33-37` now declares it for the Wave F DF-1 step counter (`2026-11-21-wave-f/*`, `wave-m-swarm-audit-fixes.md`). The later plans supersede P3 on this point.
- **Memory caps:** P1:41 / P2 T6 (`mem_limit 512m`, `GOMEMLIMIT=420MiB`) vs current compose (1536m / 1200MiB). No later plan documents the change.
- **Proxy:** P2 T6 planned Caddy + Nginx; only Caddy exists.
- **NavTerrainWorkerIsolate wiring:** P3 T8 planned it inside NavigationScreen/main.dart. It now lives in `nav_track_progress_controller.dart` (later refactor; it does the same job).
# Audit part C — plans 2026-11-19 / 2026-11-20 (accounts, audit waves, UX phase 1, Wave C, Wave D)

Read-only audit of the code on disk on 2026-11-26, branch `feat/accounts`, with about 740 uncommitted changes. Status comes from grepping the code as it is now, not from git log. Paths are relative to `/Volumes/SSD extern/Proiecte/Maps`.

---

## 1. 2026-11-19-accounts-guest-mode.md

- **Scope:** our own PocketBase accounts with profile, emergency contact, consents, GDPR export and delete; guest mode; welcome screen and account gate; server pinned to `trasee.skillfy.ro`; every runtime use of wanderer.to removed. Streams S1–S6.
- **Status:** done.
- **Evidence:**
  - `db/migrations/1792500000_accounts_profile_consents.go` (+ test). It seeds the `0.1-draft` legal docs.
  - Go side: `db/routes/account.go` and `db/routes/legal.go`, and the `X-Consent-Required` header (tested in `account_test.go:1299`).
  - Web side: `web/src/routes/api/v1/account/{emergency,consents,export,delete}` and `web/src/routes/{register,privacy,terms,consent,settings/account}`.
  - App side: `app/lib/services/account_api.dart`, `guest_upload_service.dart`, `util/account_gate.dart`, and the screens `register/consent/emergency_contact/legal_document/account_profile/settings_account`. `kDefaultServerUrl` is in use and `server_selection_screen.dart` is gone, as planned.
  - The remaining `wanderer.to` hits are only the old GPX namespace reader, its tests and one comment, which the plan allows.
- **OPEN tasks:** none in code. Small leftover: `app/lib/components/welcome/server_compatibility_alert.dart` is still used by `login_screen.dart`, and ARB `server_incompatible` still mentions "wanderer" (S4 removes it only "if only used there", so this is allowed).
- **(a) Owner decisions / blockers:**
  - Real privacy and terms text is not written yet. The seed is still `0.1-draft` / `Textul politicii este în lucru.`
  - `footer.svelte:31` still has the placeholder `mailto:[CONTACT_EMAIL]`.
  - SMTP for confirmation emails and running the migration on the server are deploy notes (l.247).
- **(b) Do-not-claim / legal rules:**
  - l.21: guests can use map, trail pages, navigation, recording, SOS and offline maps; an account is needed only for social and publish features.
  - l.22: medical notes need explicit `emergency_data` consent, and "nothing else is collected".
  - l.23: every consent stores the document, the version and the server time.
  - l.24: legal pages show the placeholder text until the real text exists.
- **(c) Contradictions:**
  - Server `trasee.skillfy.ro`, the export file name `trasee-romania-date.zip` (`account.go:817`) and the GPX namespace `trasee.skillfy.ro/xmlns` are old brand names. The newest plan's RD10 says to keep URLs and only change display names.

## 2. 2026-11-19-accounts-review-fixes.md

- **Scope:** review fixes F1–F4 for accounts. Covers display_name mapping, delete through the actor cascade, re-auth for OAuth-only accounts, locked collection rules, the `version_mismatch` retry, the gate returning to where the user was, username slugs, `releaseToGuest`, guest trail filter defaults and the ICU plural.
- **Status:** done.
- **Evidence:**
  - `reauth_required` and `version_mismatch` in `db/routes/account.go:924,678`, plus the web helpers in `web/src/routes/settings/account/account_settings_helpers.ts`.
  - `gate=1` handling and the `releaseToGuest` seam in `app/lib/main.dart:147-202`.
  - ARB `guest_upload_body` is an ICU plural, `guest_trails_section_title` reads „Ture fără cont”, and `enter_server_url_hint` is removed.
  - `DELETE /api/v1/user/[id]` returns 410.
- **OPEN tasks:** none.
- **(a) Owner decisions:** OAuth-only delete through recent login, decided in the plan (later replaced by `last_strong_auth_at` in Wave A).
- **(b) Do-not-claim rules:** l.14, the re-auth copy „Pentru siguranță, intră din nou în cont și apoi șterge contul.”
- **(c) Contradictions:** the token-`iat` delete rule here was replaced by Wave A (`password_set` / `last_strong_auth_at`). The code follows Wave A.

## 3. 2026-11-19-audit-wave-plan.md (Waves A, A2, B, A3 + backlog C/D)

- **Scope:**
  - A/A2/A3: security and data fixes that had to land before deploy:
    - strong-auth tracking
    - API-key static tokens
    - `missing_consents`
    - group privacy
    - 8-character group codes
    - Cloudflare IP handling in Caddy
    - guest search fix
  - B: simplification and quick wins: Go G1–G15, web W1–W14, app A1–A16, navigation N1–N15, B5 H1/H2/H12/H19/P3/P12.
  - Backlog: lists for Wave C (protocols) and Wave D (hidden features).
- **Status:** done for A, A2, B and A3. The C and D backlog sections are superseded by `2026-11-19-wave-c-protocols.md` and `2026-11-20-wave-d-redesign.md`.
- **Evidence:**
  - Migration `db/migrations/1792600000_users_strong_auth.go` (`password_set`, `last_strong_auth_at`) and `1792700000_account_collections_lock.go`.
  - `api_key_not_allowed` and `account_bearer_case_test.go`.
  - `sessionValidatedProvider` in `app/lib/provider/auth_provider.dart`.
  - Group-code regex `[A-HJ-NP-Z2-9]{6}([…]{2})?` in `group_sheet.dart` and `group_session_store.dart`.
  - `deploy/Caddyfile:12,32` (`client_ip_headers CF-Connecting-IP`, `X-Real-IP`).
  - Wave B:
    - `db/internal/realschema` and `web/src/lib/server/backend_proxy.ts` (`withConsentRequiredHeader`).
    - `kUnconfiguredApiHost` and `IncompatibleServerException` are gone.
    - `nav_camera_follow_controller` and `nav_session_persistence` exist, as do `kSalvamontNationalPhone` and `MoveOrElapsedGate`.
    - `SosFloatingButton` is on `map_screen.dart:1740` and `trail_detail_screen.dart:392`.
    - ARB `active_hikers_none` = „Nimeni acum”.
    - `trail_create_screen.dart:75` uses `pickMultiImage(maxWidth…, imageQuality 85)`.
- **Missing paths, all legitimate:**
  - `library_screen.dart` became `saved_screen.dart` (Wave D1).
  - `like_button.dart`, `server_instance.dart` and `recent_servers.dart` were deleted by B3 A2.
  - `local_photo_store.dart` was renamed or removed.
- **OPEN tasks:** none for A to A3/B. The backlog items are tracked under plans 5 and 6.
- **(a) Owner decisions:**
  - Wave B needed the user's OK, which it got.
  - The A3 deploy of the Caddy `CF-Connecting-IP` trust is done in the Caddyfile. Deploying it is up to the owner.
- **(b) Do-not-claim rules:**
  - l.317, P14: SOS "112-first" with the honest label "Alertă drumeți din apropiere". Later replaced by „Anunță pe cei din apropiere”.
  - B5 H1: no „în ultimele 30 min” wording for live hikers, because the server window is 2–10 min.
- **(c) Contradictions:**
  - The P8 plan to remove the SSE query token was cancelled in A3, because a browser `EventSource` cannot send headers.
  - The SOS label was changed by Wave D DD-1.9.

## 4. 2026-11-19-ux-cleanup-phase1.md

- **Scope:** tasks 1–8:
  - cluster bbox from the server
  - one tap on a cluster frames it
  - trails load by themselves (no "Caută în zonă" button)
  - plain-language labels (Glosar)
  - Salvamont card and red map icon
  - „Termini tura?” exit sheet and reachable SOS in navigation
  - off-trail vibration and notification
  - icon-only action row on the trail page
- **Status:** done. Task 5's strings were later reworked by Waves D and E.
- **Evidence:**
  - `app/lib/util/map/cluster_tap_target.dart` (`clusterBoxFromProperties`), with `bbox_w` in `web/src/lib/server/cluster_tiles.ts`.
  - `search_this_area` and `_searchAreaController` are gone.
  - `app/lib/components/navigation/nav_exit_sheet.dart` (`showNavExitSheet`).
  - `app/lib/util/navigation/off_trail_alert_gate.dart`, plus the `nav_alerts` channel in `nav_alert_notification_service.dart`.
  - `Icons.local_hospital_rounded` in `salvamont_map_layer.dart`.
- **OPEN tasks:** none.
  - `salvamont_call_national` was replaced by `salvamont_call_short` „Sună · 0725 826 668”, plus a 112 button (`trail_salvamont_card.dart:344-363`). That is a later evolution, not a gap.
  - "Planifică Tură" is still in the web `group_sheet.svelte`, but the plan only covered `app/lib`.
- **(a) Owner decisions:** none.
- **(b) Do-not-claim rules:**
  - l.24: the national Salvamont number is `0725 826 668`, dialled as `+40725826668`.
  - l.19: Romanian copy must be exactly as written in the plan.
- **(c) Contradictions:**
  - The plan's "Out of scope" section (l.536) foresaw "4 tabs + raised +". Wave D made it 5 tabs, and the newest plan makes it 3 tabs.
  - The spec canvas is still named "Wanderer RO — redesign", an old brand.

## 5. 2026-11-19-wave-c-protocols.md (C1/C2/C3)

- **Scope:** protocol rewrites:
  - P1 idempotent split upload with client ids
  - P5 offline edits with `X-Expected-Updated` / 409 conflict
  - P7 coarse presence that is not counted
  - P9 device sessions `wds_` plus secure storage
  - P10 consent on writes, behind a flag
  - P11 cluster tiles
  - P13 live outbox
  - P14 SOS 112-first
  - P15 error envelope plus `X-Min-App-Version`
  - N7 controller split
  - P4 OS background uploads
- **Status:** done, including the optional C3-P4.
- **Evidence:**
  - `db/internal/apierr/`, `web/src/lib/server/api_errors.ts`, and `contracts/fixtures/go_*.json`.
  - `db/migrations/1793000000_device_sessions.go`, `db/hooks/write_protocol.go` (`X-Expected-Updated`, `CONSENT_ENFORCE_WRITES`).
  - `pendingServerId` in `objectbox-model.json`.
  - `app/lib/services/device_session_store.dart` with `flutter_secure_storage`.
  - `app/lib/services/background_upload/*` with `background_downloader`.
  - `app/lib/routes/update_required_screen.dart` and the `X-Min-App-Version` header in `deploy/Caddyfile:25`.
  - `presence: false` in `foreground_position_stream_provider.dart:167`.
  - `nav_live_sync_controller`, `nav_track_progress_controller` and `nav_map_sources_controller`.
- **OPEN tasks:** none in code.
  - The `sos_alert_nearby` text is now „Anunță pe cei din apropiere”, not „Alertă drumeți din apropiere”, on purpose per DD-1.9.
- **(a) Owner decisions and actions still to do:**
  - Turn on `CONSENT_ENFORCE_WRITES=true` after the app version with the interceptor is released. It is not set in `deploy/docker-compose.prod.yml`.
  - Set `MIN_APP_VERSION` in the Caddy env. Today only the Caddyfile default `0.2.0` exists, and it is not in the compose file.
  - Add a Cloudflare Cache Rule for `/api/v1/trails/clusters/*`.
  - Run `pod install` for `flutter_secure_storage` and `background_downloader`.
  - Host the update URL `https://trasee.skillfy.ro/downloads/` (D14).
- **(b) Do-not-claim rules:**
  - l.34, D6: outside navigation, only a position rounded to about 1 km is sent; it is never counted or stored.
  - l.37, D9: `/live/*` (SOS, reports, groups) is never blocked by consent.
  - l.40, D12: one tap on „Sună 112” opens the dialer and alerts nearby hikers in parallel. With no position it only dials.
  - l.42, D14: the update page can be dismissed, so SOS, offline maps and navigation always stay reachable.
- **(c) Contradictions:**
  - D12's label was replaced by Wave D DD-1.9.
  - The newest plan's RD5-1 (a 5 s countdown before SOS is sent) is in tension with D12's "one tap opens the dialer" flow. It needs an owner check that „Sună 112” stays instant.

## 6. 2026-11-20-wave-d-redesign.md (D1–D4)

- **Scope:**
  - D1: 5-tab shell (Explorează · Comunitate · + · Salvate · Eu), Home with nearby rows, chips, Cu trenul, 3D, map card, Salvate segments, auto names, one duration, Meili `_geo`/duration.
  - D2: trail page, reviews, ascents and leaderboard, weather, tour-done flow.
  - D3: calm SOS screen, Bluetooth peer count, Navigare restyle, Abatere, Grup and family link, Raport/snow, Android lock screen, env-hazards and `trail_presence` removal.
  - D4: Comunitate feed, Eu/MeScreen, journal, massifs, packing list, notifications inbox, settings restyle.
- **Status:** mostly done. The open part is the owner-gated work that was deferred on purpose.
- **Evidence:**
  - Shell and D1:
    - `wanderer_layout.dart:388-436` has 5 tabs plus the + button.
    - `router_provider.dart` registers `/community`, `/saved`, `/journal`, `/packing`, `/notifications` and `MeScreen`.
    - `app/lib/components/trail/nearby_trail_row.dart`, `train_access_sheet.dart` (mersultrenurilor) and `util/map/terrain_3d.dart`.
  - D2:
    - Migration `db/migrations/1793120000_reviews_ascents.go`.
    - `trail_leaderboard_provider.dart`, `trail_ascents_section.dart` and `tour_done_screen.dart`.
  - D3:
    - Migrations `1793300000_trail_groups_watch.go` (family link, `watchActive`) and `1793310000_drop_trail_presence.go`.
    - `env-hazards` is gone from the code.
    - `peerSeen` and `sosScreenScan` in `ble_mesh_engine.dart`.
    - `offline_since_provider.dart` and `nav_lock_screen_presenter.dart` (Android ongoing notification).
    - `markingFollow`.
  - D4:
    - `community_screen.dart`, `journal_screen.dart`, `packing_list_screen.dart`, `notifications_screen.dart` and `assets/data/ro_massifs_v1.json`.
    - `AccountReason.community`.
    - The `summit_log` filter in `web/src/lib/stores/feed_store.ts:18`.
- **OPEN tasks:**
  - D3b / H11: native SOS push (FCM + APNs) not started. No `firebase_messaging` and no `FCM_SERVICE_ACCOUNT_JSON`. Blocked on the owner.
  - H20 iOS: Live Activity not started. `app/ios/TrailLiveActivity/TrailLiveActivityWidget.swift` is missing and there is no `kLiveActivityEnabled`. It needs a Widget Extension target from the owner.
  - DD-4.5: „Provocarea lunii” is deferred (hidden in v1).
  - DD-4.9: likes on summit logs are deferred; they need a new collection.
  - D4 cleanup: the own-profile and guest dead branches in `profile_screen.dart` (`_buildGuestProfile`) are still there, waiting for the owner to confirm Eu works.
  - Deferred by design: web UI for ratings and the leaderboard (D2 §7), a routed walk from station to start, CFR live times, and the full H14 idle-phone beacon.
- **(a) Owner decisions:**
  - All DD defaults were confirmed on 2026-11-20 (l.42).
  - Owner actions still open (l.51):
    - Redeploy with the Meilisearch settings and the D2/D3/D4 migrations.
    - Add a privacy-policy line for the family link.
    - For D3b: Firebase project, `google-services.json`, `GoogleService-Info.plist`, APNs `.p8`, Push capability and the time-sensitive entitlement.
    - Add an Xcode Widget Extension target for the Live Activity.
- **(b) Do-not-claim rules:**
  - l.20: account-only actions never block map, navigation or SOS.
  - l.21: an active SOS never auto-expires.
  - l.96, DD-1.4: rating, marking symbol and photo count stay hidden until the data exists.
  - l.97, DD-1.5: „km de tine” only from a real GPS fix, never from the map centre.
  - l.514, DD-3.3: be honest about 113: „SMS la 113 (numai dacă numărul tău e înregistrat la 113)”.
  - l.515, DD-3.4: the Bluetooth count is a lower bound, shown only when it is at least 1.
  - l.521, DD-3.10: "Never an automatic SOS". The "Am nevoie de ajutor" button opens the SOS screen and sends nothing by itself.
  - l.523, DD-3.12: the family link has no track history, and every member sees „Familia vede grupul”. The page is noindex and no-store.
  - DD-3.6: native push is "not Critical Alerts".
- **(c) Contradictions with the newest plan `2026-11-26-hiiko-redesign-waves.md`:**
  - **Shell.** Wave D has 5 tabs: Explorează · Comunitate · + · Salvate · Eu. RD2-1 has a 3-tab floating dark capsule: **Hartă · Comunitate · Eu**.
    - The + sheet goes away: Record moves to the map's right column, and Draw/Import/Group move to Eu → Creează.
    - Salvate becomes a row inside Eu (RD2-2).
    - The code today still has the Wave D 5-tab shell (`tab_saved`, `explore` = „Explorează”). RD2 has not been done.
  - **Eu.** RD7-2 restructures Eu (rows Salvate · Turele mele · Hărți fără net · Contact de urgență · Creează · Setări). It keeps `YearCard` and `MassifGrid` from D4.
  - **Comunitate.** RD6 replaces the D4 feed with reels on existing data (summit_logs + photos). `community_posts` comes later.
  - **SOS.** RD5-1 adds a 5 s countdown screen, replacing D3's calm full-screen dialog. Its row „Am trimis locația la 112 / Salvamont” would claim something the app does not do: the app only opens the dialer for 112 (Wave C D12). This needs owner wording.
  - **Brand.** The canvas „Wanderer RO — redesign”, the code's display name `wanderer` (`Info.plist:29`, `AndroidManifest.xml:41`), and the "wanderer"/"Wanderer" values in ARB (`app_ro.arb` l.17/59/197/437/622/1387) are all old. RD10 says „hiiko” in lowercase, display name only, and keep bundle IDs, URLs and collections. RD10 has not been done.
  - **„Schimbi traseul?”.** The newest plan's buttons („Da, schimb” / „Rămân pe al meu”) override the older „Nu, mă întorc”.

---

## Cross-plan summary

| Plan | Status | Open (code) |
|---|---|---|
| accounts-guest-mode | done | 0 |
| accounts-review-fixes | done | 0 |
| audit-wave-plan (A/A2/B/A3) | done; C/D backlog superseded by wave-c / wave-d | 0 |
| ux-cleanup-phase1 | done | 0 |
| wave-c-protocols | done | 0 (owner deploy flags only) |
| wave-d-redesign | mostly done | 5 (H11 push D3b, iOS Live Activity, Provocarea lunii, summit-log likes, profile_screen dead code) |

**Owner-side blockers:**
- Legal and contract items:
  - Real privacy and terms text: the docs are still `0.1-draft`, and the footer still has `[CONTACT_EMAIL]`.
  - A privacy-policy line for the family link.
- Deploy and server settings:
  - SMTP for confirmation emails.
  - Turn on `CONSENT_ENFORCE_WRITES`.
  - Set `MIN_APP_VERSION` in the compose env.
  - A Cloudflare cache rule for cluster tiles.
  - Redeploy with the migrations and the Meilisearch settings.
- Device and build work:
  - Run `pod install` for `flutter_secure_storage` and `background_downloader`.
  - For D3b: Firebase, APNs `.p8`, Push and time-sensitive entitlements.
  - An Xcode Widget Extension target for the Live Activity.
# Audit part D: Waves E, E2, E3, F (G1a–G6), BT power prompt, G, H, H4

Read-only audit of the current working tree on `feat/accounts` (HEAD `a522f128` plus about 740 uncommitted changes), done 2026-11-26. "Done" means the identifiers were found in code on disk. Git log was not used as evidence. ARB files live in `app/lib/i18n/` (there is no `app/lib/l10n/`).

## Summary table

| Plan | Status | Open (code) |
|---|---|---|
| 2026-11-20 Wave E (map & trail-data polish) | done (code); Data run not confirmed | 0 code + Data run (owner) |
| 2026-11-20 Wave E2 (fixes, SOS info, wind) | done | 0 code + two-phone BLE check (owner) |
| 2026-11-20 Wave E3 (small fixes) | done | 0 |
| 2026-11-21 Wave F, G1a GPS pipeline | done | 0 (device checks pending) |
| Wave F, G1b compass/baro/peaks | done | 0 (device checks pending) |
| Wave F, G2 group | done | 0 |
| Wave F, G3 route switch | done | 0 |
| Wave F, G4 SOS on screen (+AM-5) | done | 0 code; Apple/Play owner actions |
| Wave F, G5 crashes | done | 0 |
| Wave F, G6 main map / switch trail | done | 0 |
| 2026-11-23 Bluetooth power prompt | **not started** | 7 (Tasks 1–7) |
| 2026-11-23 Wave G (audit: simplify) | partial (backlog; parts done via H and Wave M) | about 25 items |
| 2026-11-23 Wave H (unified audit fixes) | Phase 1 done; Phase 2 mostly not started | 1 (sim pass) + 10 Phase-2 items |
| 2026-11-24 Wave H4 (verification fixes) | done | 0 |

---

## 2026-11-20 Wave E: Map, trail data and on-trail polish

- **Scope:** zoom pill and Romania lock, small Salvamont markers, thinner trail lines with start/end markers, satellite layers that load ("Ieri" date, overlay diff), trail page ("Poți continua", photo credits, no author row), Circuit (`is_loop`), "Termină tura", migration `1793500000`, polyline tolerance 10 m, data scripts (12 h cap, stitching, Openverse photos, unpublish), Bluetooth at start.
- **Status:** done in code. The owner's Data run is not confirmed done: no `unpublished_*.txt` exists and `data/trail_photos/manifest.jsonl` is empty, so it was probably not run.
- **Evidence:**
  - `app/lib/util/map/zoom_step.dart`, `components/map/map_zoom_buttons.dart`, `util/map/romania_bounds.dart` (`kRomaniaMinZoom = 5`), `components/map/trail_endpoint_markers.dart`, `util/map/satellite_date.dart`, `util/map/overlay_style_diff.dart` (`kOverlayDiffEnabled` in `trail_collection_map.dart`).
  - `util/trail/trail_connections.dart`, `provider/trail/trail_connections_provider.dart`, `models/photo_credit.dart`; ARB `map_zoom_in_a11y`, `nav_finish_tour` ("Termină tura", used in `nav_banner.dart:379` and `nav_exit_sheet.dart:149`).
  - `db/migrations/1793500000_trail_loop_photo_credits.go` (+test); `db/util/polyline.go:12` `PolylineToleranceMeters = 10.0`; `db/util/meilisearch.go:133` `is_loop`, version comment "6 adds is_loop"; `db/main.go:715` filterable `is_loop`.
  - `scripts/extract_romania_osm_trails.py:41` `MAX_DAY_HIKE_SECONDS = 12*3600`; `scripts/enrich_trail_photos_commons.py:42` Openverse; `scripts/unpublish_long_trails.py`.
- **Missing paths (verified):**
  - `actions/request_bluetooth_at_start.dart` was renamed and merged into `actions/request_start_permissions.dart` by E2 B3.
  - `app/lib/util/trail/curated_carpathian_photos.dart` and `web/src/lib/util/curated_carpathian_photos.ts` were deleted on purpose (commit a522f128, "app logo for trails without a photo"; Wave M D4 deleted `assets/images/carpathians/`).
  - `db/util/distance.go` was only named as "read first" and never existed; distance code is in `db/util/geo.go`.
- **OPEN tasks:** none in code. Owner-only work:
  - Data run steps 1–6: backup and deploy db, re-extract, re-import with `--update-existing`, unpublish 64 multi-day routes, photo enrichment.
- **Deferred by the plan:**
  - Day stages for Via Transilvanica.
  - Stitched linked routes.
  - "Cu trenul" chip in Descărcate (needs an ObjectBox change).
  - Zoom buttons in navigation and on the web.

## 2026-11-20 Wave E2: Fixes after verification, SOS info, start permissions, ridge wind

- **Scope:**
  - V1–V15 regressions: trail-page fit, overlay order, pill placement, connections key, credits everywhere.
  - SOS banner keeps the coordinates and the Salvamont number on screen (DF-1).
  - BLE SOS stays at high power (DF-4).
  - Start prompts run location → notifications → Bluetooth (DF-3).
  - Ridge wind interpolated at the summit height (DF-2).
  - Script fixes: `photos+`, route direction, loops.
- **Status:** done.
- **Evidence:**
  - `db/services/env/ridge_wind.go` (+test); `mountain_weather.go:42-43` `RidgeGustNowKmh`, `RidgeWindPeakTime`; web `trail_environment_card.svelte:92` `ridgeWindPeakTime`.
  - `app/lib/services/ble/ble_mesh_engine.dart:282` `'sos_sustained'`; ARB `sos_active_here`, `sos_active_salvamont_national`, `trail_weather_ridge_now`, used in `my_sos_overlay.dart` and `sos_banner_and_dialog.dart`.
  - `scripts/enrich_trail_photos_commons.py:600` `("photos+", …)`; `extract_romania_osm_trails.py:681` `from_tag` (DF-5); `.gitignore:17-20` un-ignores `data/trail_photos/` README and manifest.
- **OPEN tasks:** none in code. Open owner items:
  - Two-phone Bluetooth range check.
  - Owner note (a): MTB "Bicicletă" badge or hide MTB routes. Still open: the extractor still imports `route=mtb`.
  - Owner note (b): raise `kRomaniaMinZoom` to 5.5? Still 5.
- **Deferred by the plan:**
  - iOS BLE state restoration.
  - Android BLE foreground service outside navigation.

## 2026-11-20 Wave E3: Small fixes after the E2 verification

- **Scope:**
  - W1: SOS banner fits small phones.
  - W2: every new SOS starts with the BLE burst.
  - W3, W8: the wind card explains itself.
  - W4, W5, W9: scripts the Data run can trust.
  - W6, W7: map details.
- **Status:** done.
- **Evidence:**
  - `ble_mesh_engine.dart:219,526` `_burstClientSosId` / `isNewSos`.
  - `scripts/unpublish_long_trails.py:90-96` `open_revert_log`, mode `"x"`; `enrich_trail_photos_commons.py:189,622` `plan_manual_entries`, `process_trail`; `extract_romania_osm_trails.py:499` `orient_route`.
  - `map_screen.dart:1007` `left: 16 + 44 + 12`; `reliable_fit_bounds.dart:106` `getVisibleRegion()`.
- **OPEN tasks:** none. Owner notes not built:
  - On trails below about 1400 m the ridge wind can read higher than what is felt.
  - With the list at full height, the right column floats over it.

---

## 2026-11-21 Wave F: Field-test fixes (overview + folder `2026-11-21-wave-f/`)

- **Scope:** fixes from the Predeal–Gârbova–Azuga 3-phone field test. Order of authority: `02-amendments` → stream file → `00-contracts` → overview.
- **Overall status:** done. All contract classes from `00-contracts.md` exist. Integration items found:
  - No `TODO(wave-f-integration)` is left.
  - I-A `consensusHold` is in `navigation_screen.dart:1199`.
  - `selfObservationFromFilteredFix` is at `:1186`.
  - `installCrashLogging()` and `CrashLoopGuard.instance.onLaunch()` are in `main.dart:72-73`.
- **Precondition still unmet:** Wave F is still **uncommitted**. Later plans (BT prompt, G, H) require "Wave F verified and committed first".

### G1a: GPS pipeline (A1–A5, A7, A9)
- **Status:** done.
- **Evidence:**
  - `app/lib/util/navigation/fix_plausibility_gate.dart` (`FixPlausibilityGate`, `GateVerdict`), `step_kalman_filter.dart`, `nav_fix.dart`, `nav_fix_pipeline.dart`, `nav_trace.dart`.
  - `services/tracelet_position_source.dart:99` `disabledStationaryDelayS = 86400`.
  - `app/test/field_replay/field_2026_11_21_test.dart` and `replay_harness.dart`. Fixtures exist locally and are gitignored (`.gitignore:45`).
  - `AndroidManifest.xml:37` `ACTIVITY_RECOGNITION`; `MountainMotionPlugin.kt:76` `TYPE_STEP_COUNTER`; iOS `CMPedometer`; ARB `steps_permission_reason`.
- **OPEN:** none in code. Device checks pending: 30-min sitting test, screen toggles, tunnel.

### G1b: Compass, barometer, peak finder (A6, A8, A10)
- **Status:** done.
- **Evidence:**
  - `util/map/heading_math.dart` `MatrixHeading`; `"kind": "rot"` in `MountainMotionPlugin.swift:397` and `.kt:163`.
  - `util/navigation/baro_altitude_filter.dart`; `peak_finder_engine.dart`; ARB `peak_unverified` = "neverificat".
  - `rawAzimuthDegreesStreamFactoryProvider` is gone.
- **OPEN:** none in code. Device checks pending:
  - iOS rotation-matrix convention vote.
  - Magnet / calibration SnackBar.
  - Barometer ±10 m.
  - Peak finder bearing within 5°.

### G2: Group that survives + consensus fusion (B1–B4)
- **Status:** done.
- **Evidence:**
  - `app/lib/services/group_session_store.dart` (`GroupSessionStore`, `StoredGroupSession`).
  - `util/navigation/cooperative_gps_fusion.dart:14` `consensusHold`, `:127` `ConsensusReason`; `nav_live_sync_controller.dart:407` 404 rejoin.
  - ARB `group_rejoin_last`, `group_expired`, `group_offline_fallback`, `group_member_last_seen`, `group_waiting_network`, all used in `group_sheet.dart`.
- **OPEN:** none.

### G3: "Schimbă ruta", reroute on paths, saved-session safety, dot on trail (C1–C8)
- **Status:** done.
- **Evidence:**
  - `util/navigation/alternate_route_detector.dart` (`RouteSwitchOffer`); `components/navigation/route_switch_banner.dart`.
  - `nav_track_progress_controller.dart:38` `DisplayPosition`, `:717` `replaceActiveRoute`; `nav_session_persistence.dart:37` `bad_session`.
  - All 11 G3 test files exist, for example `test/services/navigation/nav_session_restore_validation_test.dart` and `nav_display_snap_test.dart`.
- **OPEN:** none.

### G4: Incoming SOS on screen (D1–D4) + AM-5
- **Status:** done.
- **Evidence:**
  - `app/lib/services/sos/incoming_sos_bus.dart` (`IncomingSosBus`); `routes/incoming_sos_screen.dart` (route in `router_provider.dart:337`).
  - `ios/Runner/sos_alarm.caf` and `android/.../res/raw/sos_alarm.wav` (kept in `keep.xml:20`); `USE_FULL_SCREEN_INTENT` (`AndroidManifest.xml:38`); time-sensitive entitlement; `MainActivity.kt:121` `setShowWhenLocked`.
  - AM-5: `BleRadioFeature.appSosListen` (`ble_mesh_engine.dart:113`, retained in `main.dart:531`).
- **OPEN:** none in code. Owner actions:
  - Apple Critical Alerts entitlement request. Not present in `Runner.entitlements`.
  - Play Console "Full-screen intent" declaration.
  - Two-phone device checklist.
  - Measure the battery cost of AM-5.

### G5: Crashes, freezes, crash log, mock id (E0–E5)
- **Status:** done.
- **Evidence:**
  - `util/map/safe_camera.dart` (`safeAnimateCamera`) + `test/util/map/safe_camera_lint_test.dart`; `util/crash_log.dart`, `util/crash_loop_guard.dart`; `util/map/nav_resume_sequencer.dart`.
  - ARB `crash_log_share` "Trimite jurnalul de erori" + `test/routes/settings_about_error_log_test.dart`.
  - E4 guards in `comment_provider.dart:13` and `trail_leaderboard_provider.dart:14`.
- **Missing path:** `test/provider/trail/mock_trail_id_requests_test.dart` was replaced by `test/provider/trail/comment_provider_mock_test.dart` (the name in the Ownership row).
- **Minor:** the checklist's grep "mock-trail-id only in `trail.dart` + `kMockTrailId`" is not exact. Literals are also in `global_search_models.dart:122`, `feed_item.dart:38` and `trail_detail_screen.dart:191`. These are mock-skeleton guards, not requests.
- **OPEN:** none. Owner: collect Samsung `dumpsys dropbox` crash records.

### G6: Main map during a hike, mini bar, switch trail (Phase 2)
- **Status:** done.
- **Evidence:**
  - `services/navigation/active_navigation_host.dart` (`ActiveNavigationHostController`, `ActiveNavSession`); `components/navigation/nav_mini_bar.dart` (`navMiniBarSosActiveProvider`).
  - `util/navigation/trail_switch_route.dart:18` `kTrailSwitchMaxApproachM = 3000.0` (owner set 3 km).
  - ARB `nav_mini_bar_recording`, `trail_switch_too_far`, `trail_switch_to_this`, `nav_minimize_map`, `trail_switch_approach`, all used.
- **OPEN:** none. Device/simulator checklist pending.

---

## 2026-11-23 Bluetooth power prompt ("Pornești Bluetooth?")

- **Scope:** at cold start, after all start permissions, ask once per day to turn the Bluetooth adapter on. Adds a "Nu mai întreba" button and new channel methods `getAdapterPower` / `requestEnableAdapter` in `BleProximityPlugin` (Android and iOS).
- **Status:** **not started.**
- **Evidence (absence):**
  - No `app/lib/services/ble/bluetooth_power_prompt.dart`.
  - No `getAdapterPower`, `requestEnableAdapter` or `AdapterPower` anywhere in `app/lib`, `BleProximityPlugin.kt` or `.swift`.
  - No `bluetooth_power_*` ARB keys.
  - Neither test file exists.
  - The plan path `app/android/.../BleProximityPlugin.kt` is a placeholder; the real file exists at `app/android/app/src/main/kotlin/com/openwanderer/wanderer/BleProximityPlugin.kt`.
- **OPEN tasks:**
  - Task 1: 5 ARB keys (`bluetooth_power_title`, `_reason`, `_turn_on`, `_ios_hint`, `_never`).
  - Task 2: `AdapterPower` enum + `getAdapterPower()` / `requestEnableAdapter()` in `ble_mesh_engine.dart`.
  - Task 3: `bluetooth_power_prompt.dart` (daily store in a JSON file, decision, dialog).
  - Task 4: wire it as the last step of `runStartPermissions`.
  - Task 5: Android `isEnabled` + `ACTION_REQUEST_ENABLE` + `ActivityResultListener`.
  - Task 6: iOS temporary `CBCentralManager` with `ShowPowerAlertKey: true`; `requestPermissions` stops showing the power alert. Today `BleProximityPlugin.swift:305` still passes `showPowerAlert`.
  - Task 7: checks.
- **Owner decisions already taken (2026-11-23):** at most once per day, a third button "Nu mai întreba", asked after all other permissions.
- **Blocker:** precondition "Wave F committed". Must not run at the same time as Wave H3/H4.

## 2026-11-23 Wave G: Whole-repo audit (simplify / efficiency / prevention)

- **Scope:** backlog of findings by stream:
  - G-SEC S1–S8.
  - G-PERF P1–P14.
  - G-DRY R1–R10.
  - G-SPLIT X1–X12.
  - G-DEAD.
  - G-GUARD C1–C8.
- **Status:** partial. Not executed as its own wave. Wave H Phase 1 took S1–S8, P1, the scripts part of C4 and the "Dart lints" item. Wave M (2026-11-25) took parts of R1, R2, R4 and G-DEAD.
- **Evidence:**
  - Done via H: S1 `vapid_push.go:149` `SafeDeliveryClient`; S5 `trail_live_public.go:165` `MaxBytesReader`; S4 `app/lib/util/app_locale.dart`; P1 (H5.2); C4 `Makefile:101` `scripts-test` + `.github/workflows/scripts.yml`.
  - Done via Wave M: `app/lib/util/io/atomic_write.dart` (replaces the planned `util/persist/atomic_json_file.dart`); `app/lib/util/geo/geo_math.dart`; `iconsMap` deleted from `theme/icons.dart`; `list_search_provider.dart` deleted; `latlong2` removed; web `drawer.svelte` / `create_menu.svelte` gone; 27 web store files use `ensureOk`.
- **OPEN tasks (still in current code):**
  - **P2:** no `proxiedMapStyleProvider` (style JSON re-composed per rebuild).
  - **P3:** `map_style_json_provider.dart:93` still `ref.watch(localSettingsProvider)` without `.select`.
  - **P4, P6–P14:** not verified as done (startup `Future.wait`, lock-screen memo, backtrack, web navigate throttles, Promise.all, Go leaderboard/ping/heartbeat caching). Treat as open.
  - **P5:** `computeDirectRescueRoute` still called synchronously in `navigation_screen.dart` (`:2375, :3922, :4017, :4034`). Also listed as Wave H Phase 2 item 4.
  - **R1:** "6371" still appears in 10 Dart files outside `util/geo/geo_math.dart`. `scripts/lib/geo.py` was not created; 9 scripts still contain haversine code.
  - **R3:** no shared `formatClock`; only a private `_formatClock` in `eta_calculator.dart`.
  - **R5, R6:** 41 `verifyLiveInternalSecret(e)` calls remain in `db/routes`.
  - **R7, R8:** `isRo ?` is down to 97 lines in `app/lib` (was 203); not removed.
  - **R9:** no `scripts/lib/`.
  - **R10:** 3 Salvamont JSON copies remain. CI only path-triggers on them; no hash check verified.
  - **X1–X12 splits:** not done. The files grew: `navigation_screen.dart` 6375 lines (plan: 4651), `nav_track_progress_controller.dart` 1984, `trail_live.go` 2308, `group_sheet.dart` 2092, `off_trail_router.dart` 2353. Wave M deferred god-file splits to "their own plan".
  - **G-DEAD leftovers:** `flutter_rotation_sensor` is still in `pubspec.yaml:31` (needs `pod install`, owner). `chartjs-plugin-zoom` and `@turf/distance` are still in `web/package.json`. Other npm removals were not checked.
  - **C1:** no `contracts/sos/vectors.json`.
  - **C2:** no `fixtures/nav-golden`.
  - **C3:** no `contracts/thresholds.json`. Only `contracts/fixtures/*` error-shape files exist.
  - **C5:** no CI cap on `isRo` or untranslated keys.
  - **C6:** generated-files policy undecided.
  - **C7:** no "no-6371" lint.
  - **C8:** field-replay tests not in CI (the fixtures are gitignored by DF-7, so C8 contradicts DF-7).
- **Not in scope (owner):** large media in git (LFS/CDN).

## 2026-11-23 Wave H: Real issues from both 2026-11-23 audits

- **Scope:** Phase 1 streams:
  - H1: Go security (SSRF, XSS, hazards bbox, body cap, SOS quota, store locks, push TTL).
  - H2: web SOS failures shown; honest 112 status.
  - H3: navigation teardown, BLE resolve outside nav, matcher, SSE watchdog.
  - H4: 56 dp SOS button, one locale rule, approximate-location prompt.
  - H5: photo wipe, startup ids, Salvamont card with no fake terrain, script seed guard.
  - H6: lints and CI.
  - Phase 2 is a backlog list.
- **Status:** Phase 1 done (24/24 tasks, self-reported 100 % at 2026-11-23 14:11, confirmed in code). Phase 2 mostly not started.
- **Evidence:**
  - `db/migrations/1793600000_disallow_svg_uploads.go`; `db/migrations/1793610000_push_subscriptions_last_seen.go`.
  - `web/src/lib/emergency/sos_actions.ts`, `web/src/lib/components/navigation/sos_inline_error.svelte` and `gsm_signal_result.svelte`. **These exist; the "missing" note in the brief is wrong for this tree.**
  - `web/src/lib/emergency/gsm_viewshed.ts:326` `terrain_unknown`; `app/lib/util/emergency/gsm_viewshed.dart:17` `terrainUnknown`.
  - `app/test/lint/no_ref_in_dispose_test.dart`, `test/routes/map_screen_sos_button_test.dart`, `test/actions/launch_navigation_accuracy_test.dart`.
  - `Info.plist:126` `NSLocationTemporaryUsageDescriptionDictionary`; `app/analysis_options.yaml` (250 bytes, lints restored).
  - `trail_live_models.dart:1271` `keepaliveEvent`.
- **OPEN tasks:**
  - Phase 1 simulator pass: skipped by the implementer and covered only by widget tests. Still to do: SOS button overlap, start → exit → start, approximate-location dialog, German locale.
  - Phase 2 (in the plan's order):
    1. F-07: BLE SOS app-wide. **Open:** `SosRelayFlusher` is still owned by `NavigationScreen` (`navigation_screen.dart:450`).
    2. F-37: Android foreground service while my SOS is active. **Open:** no SOS keep-alive service found; only the tracelet location foreground-service permissions.
    3. F-09: offline Explore map from `TileProxyServer`. **Open:** `map_screen.dart:778` still shows `WandererOfflineState` when offline.
    4. F-41 / P5: rescue route and GSM spot off the UI isolate. **Open.**
    5. Efficiency P2–P4, P6–P14. **Open** (see Wave G).
    6. R1–R10 with golden fixtures C1, C2, C3, C7. **Partial** (Wave M).
    7. i18n: drop `isRo`, CI cap. **Open.**
    8. Splits X1–X12. **Open.**
    9. Dead code. **Mostly done** via Wave M.
    10. Abuse hardening F-21, F-22, F-08. **Not verified; treat as open.**
- **Owner questions (unanswered in the file):**
  - Licence F-11: AGPL with the closed ObjectBox native library, and the `6.0.0-preview.5` pre-release.
  - Make `pb_auth` httpOnly?
  - SOS button size (56 dp default).
  - Approximate location: block navigation or "Continuă oricum" (default)?
- **i18n debt:** H2.1 and H2.4 deviations kept the web SOS / GSM error text Romanian-only.

## 2026-11-24 Wave H4: Fixes from the Wave H.3 verification

- **Scope:**
  - H.4-1a/b: web SOS attempt identity scoped by trail and age, plus a closed-SOS retry.
  - H.4-2: body cap on internal `POST /live/push/stale`.
  - H.4-3: script seed guard compares counts.
  - H.4-4a: `reportStalePushEndpoint` logs failures.
  - H.4-4b: race fix in the app's background closure check.
  - H.4-4c: `fake_async` as a dev dependency.
- **Status:** done (self-reported 100 % at 2026-11-24 10:11, confirmed in code).
- **Evidence:**
  - `web/src/lib/emergency/sos_actions.ts:123,137` (`createdAt`, `currentOrCreate(trailId)`); navigate `+page.svelte:50` `sendSosWithAttempt`.
  - `db/routes/trail_live.go:1958` `MaxBytesReader` in `ReportStalePushEndpoints`.
  - `scripts/extract_romania_peaks.py:364-372` "refusing to overwrite".
  - `app/pubspec.yaml:79` `fake_async: ^1.3.3`; `trail_live_service.dart:875` `checkedAtByKey`.
  - `web/src/lib/server/live/device_identity.ts` `reportStalePushEndpoint`.
- **OPEN tasks:** none.
- **Out of scope by design:** `--seed-curated` without `--pbf` still overwrites.

---

## (a) Open owner-side decisions and blockers

1. **Commit Wave F (+E/E2/E3/H/H4).** Everything after Wave F is gated on "Wave F verified and committed first". The tree is still uncommitted on top of `a522f128`.
2. **Wave E Data run** (owner, or Claude on request; never Antigravity). It changes production data.
   - Backup, then deploy db: migration `1793500000` recomputes polylines at 10 m and backfills `is_loop`; Meili v6 rebuild.
   - Re-extract from `romania-latest.osm.pbf` with the DEM.
   - `import_trails_pocketbase.py --update-existing --secret-file …`. The script's default still points at the old `/var/www/maps.skillfy.ro/` path.
   - `unpublish_long_trails.py --apply` (64 trails expected; keep the revert file).
   - `enrich_trail_photos_commons.py` (the manual manifest is empty; `--allow-unlicensed` is the owner's legal choice).
   - No evidence on disk that it has run.
3. **Two-phone BLE checks:**
   - E2 §"Two-phone Bluetooth check": range after minute 3, locked screen, cancel clears within 3 min.
   - Wave F §"Two-phone field check": stand still, side path, locked phone rings.
   - G4 device checklist.
   - AM-5 battery measurement.
4. **Apple Critical Alerts entitlement:** owner to request it (DF-4 / AM-4). Not in `Runner.entitlements`; enable it in a later wave.
5. **Play Console declarations:**
   - "Full-screen intent" (Android 14+, before the first release with D3).
   - Data safety entry for `ACTIVITY_RECOGNITION` (DF-1: "Fitness info – not collected/not shared").
6. **Samsung crash records:** `adb shell dumpsys dropbox --print data_app_crash` / `data_app_native_crash` (G5 open question 3).
7. **Device verifications still pending (Wave F):** sitting test and trace, iOS rotation-matrix vote, barometer accuracy, peak finder bearing, safe-start after 2 crashes, resume less than 2 s, G6 back/minimise flows, approximate-location and German-locale simulator pass (Wave H).
8. **Product decisions:**
   - MTB routes: badge or hide (E2 owner note a).
   - `kRomaniaMinZoom` 5 vs 5.5 (E2 note b).
   - Splitting multi-day routes into stages (Wave E deferred).
   - Licence / ObjectBox pre-release (H F-11).
   - `pb_auth` httpOnly.
   - Approximate-location blocking.
   - Large media in git (Wave G).
9. **`pod install` by the owner** to remove `flutter_rotation_sensor` (Wave G DEAD / Wave M OPS-01).
10. **Bluetooth power prompt:** decisions already taken; only implementation is pending, after Wave F is committed.

## (b) Safety and legal "do not claim" rules (brief quotes)

- **SOS testing:** "No SOS is ever sent to the production server during tests or simulator passes" (E2:53; also F:81, H:10, H4:9, BT-prompt:5). G4 device checks use a "local or staging server … never an SOS on production" (g4-sos.md verification).
- **Locked, muted iPhone:** "on an iPhone with the ring switch on silent a Time Sensitive notification makes no sound" (F:93 DF-4). "iPhone, locked and on silent: banner and vibration only. No loud sound until Critical Alerts are approved" (02-amendments:239). Do not claim the SOS alarm rings on a muted iPhone.
- **Killed app:** "A killed app still can't be woken for an SOS; that needs FCM/APNs" (F:94 DF-5). The app still has no FCM/APNs dependency in `pubspec.yaml`.
- **Bluetooth SOS while the app is open (AM-5, 02-amendments:368-371):** "Open" means in the foreground. It never asks for the Bluetooth permission. Its battery cost "is not measured".
- **Bluetooth range:** "BLE cannot run in a simulator"; range "needs the two-phone script" (E2:42). Do not claim a range or a delivery time.
- **112 / GSM signal (H:152-155, 215-218):**
  - "unknown" instead of "clear" without terrain; "never a green 'semnal bun'".
  - The trail-page 112 card "with no DEM loaded never shows the 'semnal bun' state".
  - Implemented as `terrain_unknown` / `terrainUnknown`.
- **Salvamont card:** the fake flat-terrain sampler (`a.ele ?? 1200`) was removed (H5.3). Offline 112 data must not be silently replaced by the seed (H5.4, H.4-3).
- **Wind (E2:62 DF-2):**
  - The ridge wind is the wind at the trail's highest point for the arrival hour.
  - "Past hours are never shown."
  - Warning thresholds stay 60 / 85 km/h.
  - E3 owner note: below about 1400 m the free-air wind "can read higher than what is felt".
  - Do not present it as a measured wind.
- **Peaks / compass:** peaks beyond the 25 km terrain radius are listed up to 35 km "with the honest label" "neverificat" (g1b open question 5). The compass iOS matrix convention is unconfirmed until the device vote. Do not claim peak visibility or compass accuracy without the device check.
- **Avalanche:** nothing in group D. The avalanche-exposure rules live in Wave K (outside this part).
- **Photos (legal, E:75 DE-9):** "a forum photo stays its author's property; naming the source is not permission". Entries with `permission: "unknown"` upload only with `--allow-unlicensed` (the owner's explicit choice).
- **Upstream:** no request to `wanderer.to` (Wave E Global Constraints, inherited from Wave C/D).
- **Licences (Wave F overview, 01-references):** MIT, BSD, Apache-2.0 and GPL-3.0 code may be copied. GPL-2.0-only code and non-commercial artwork may not. The repo is AGPL-3.0, and the ObjectBox linking question is open (H F-11).
- **Field data privacy (DF-7):** real field tracks stay local and gitignored (`app/test/fixtures/field/`).

## (c) Items contradicted or superseded by later plans

- **Wave E E-I** `request_bluetooth_at_start.dart`: superseded by E2 B3/DF-3 (`request_start_permissions.dart`, order location → notifications → Bluetooth; skipped on Android ≤ 11).
- **Wave E D4** (bundled Carpathian photo credits, `curated_carpathian_photos.dart/.ts`): superseded. Commit a522f128 shows the app logo when a trail has no photo; Wave M D4/OPS-04 deleted `assets/images/carpathians/`. `scripts/enrich_trail_photos_commons.py:121-122` still has a comment naming the deleted Dart file (stale comment).
- **Wave E2 F-D BLE power:** E3 G-B refined the burst rule (a new `clientSosId` always re-bursts).
- **Wave E2 wind peak rule (DF-2 "second line only when a stronger hour is ahead"):** amended by E3 G-C (reference hour, a margin of at least 5 km/h, fallback to the raw pressure level).
- **Wave F G4 open question 2** (default: no Bluetooth listening outside navigation): overridden by the owner via AM-5 (listen whenever the app is open).
- **Wave F G6 Back behaviour:** the owner chose "Back hides the hike" (not the default "Termini tura?"). The switch limit is 3 km, not 5 km.
- **Wave F DF-7** (field fixtures gitignored) vs **Wave G C8** (field-replay tests in CI "with the real fixtures"): these conflict. C8 is not implementable without un-ignoring the owner's location data.
- **Wave F DF-5** (no server push this wave): Wave H added web VAPID push hardening. App push (FCM/APNs) is still absent, so DF-5's limitation stands.
- **Wave G R2** `util/persist/atomic_json_file.dart`: superseded by Wave M M3-2 `app/lib/util/io/atomic_write.dart`. Wave M deliberately left `sos_crypto_and_outbox.dart` on its own persistence.
- **Wave G R1** `scripts/lib/geo.py` and `db/util/distance.go`: the Go side already used `db/util/geo.go` (`distance.go` never existed). Wave M M3-3 "one geo kernel per language" did Dart, TS and Go but not a Python `scripts/lib`.
- **Wave G G-DEAD / X splits:** taken over by Wave M (M2-1 deleted `iconsMap` and `list_search_provider`; god-file splits deferred to "their own plan after Wave M is committed").
- **Wave G / Wave H order of authority:** Wave H wins over Wave G and the external audit. F-03, F-04, F-11, F-57, F-59, F-60, F-61 and F-64 were rejected or deferred on purpose.
- **Wave G S1** "use `util.SafeHTTPClient()`": deviated in H1.1 to `SafeDeliveryClient` (avoids the ActivityPub rate limiter on SOS fan-out).
- **Redesign (2026-11-26 hiiko-redesign-waves):** plans a new `sos_send_screen.dart` and `incoming_sos_map_popup.dart` on top of the Wave F `incoming_sos_screen.dart`, a ridge-wind popup during navigation (RD11-6), and onboarding changes to `request_start_permissions.dart`. Any of these could collide with the BT power prompt's Task 4. None of it is in code yet.
- **Brief vs disk:** `gsm_signal_result.svelte` and `sos_inline_error.svelte` were listed as missing in the brief but **exist**.

## Old brand names in these plans

- `skillfy`:
  - Server `trasee.skillfy.ro` appears in almost every plan: E, E2, E3, F, 02-amendments, BT prompt, G, H, H4.
  - `maps.skillfy.ro` appears in Wave E (old secret-file path `/var/www/maps.skillfy.ro/`, still the default in `import_trails_pocketbase.py` per the plan).
- `wanderer.to`: Wave E, as the upstream that must not be called.
- `openwanderer`: Android package id `com.openwanderer.wanderer` and the channel `com.openwanderer.wanderer/ble_proximity`. It appears in the F overview, g1a, g1b, g4 and the BT prompt. The Dart package is still `package:wanderer`, and `WandererOfflineState` / `wanderer_layout.dart` keep the upstream name.
- No "Culmi" or "hiiko" mentions in group D plans (they predate the rebrand).
# Audit part E — Wave I (Smart Outdoor) + Wave J (Komoot Routing)

Read-only audit of current on-disk code (2026-11-26, branch `feat/accounts`, uncommitted tree).
Method: existence check of every NEW file listed in the master-plan ownership tables, a cross-reference grep that each new class is used outside its own file, an ARB check of every key in the `00-contracts` inventories (both `app/lib/i18n/app_ro.arb` and `app_en.arb`; note the ARB folder is `app/lib/i18n`, not `l10n`), and spot greps for modified-file behaviour.

**Headline:** Wave I is done in code (19/19 tasks; only the DI-15 native Health adapter is gated, which the plan allows). Wave J is done apart from 2 small gaps (J1-2 ETA prior and the J4-2 climbs setting UI). The ARB check found Wave I 64/64 keys and Wave J 100/105 keys. The 5 missing keys are all `navClimbs*` setting keys from J4-2.

Plan checkboxes / taskbars inside the plan files were never ticked (`[ ] I1 ... [░░░░░]`), so ignore them: the code is ahead of the docs.

---

## Wave I — `2026-11-24-wave-i-smart-outdoor-upgrade.md` (date 2026-11-24)

### I1 — GPS reliability, barometer EWMA, watchdog & offline crop
- Scope: cold-start warm-up gate, `verticalAccuracyM` + weighted altitude, dual-path lookahead smoother, battery bridge + GPS watchdog, offline track crop + car-end detection.
- **Status: done**
- Evidence: `app/lib/util/navigation/cold_start_warmup_gate.dart` (used by `nav_fix.dart`, `nav_fix_pipeline.dart`); `app/lib/util/navigation/gps_health_watchdog.dart` (used by `navigation_screen.dart`, `gps_diagnostics_sheet.dart`); `MountainMotionPlugin.kt:412,752-762` + `.swift:112,503` (`isPowerSaveMode`, `isIgnoringBatteryOptimizations`, `requestIgnoreBatteryOptimizations`); `app/lib/util/gpx/gps_track_cropper.dart` + `components/trail/track_crop_sheet.dart` wired in `tour_done_screen.dart`; `nav_alert_notification_service.dart:43` ID 47.
- Tasks: Step 0 done (`smart_outdoor_prefs_store.dart` used in 7 lib files; ARB I1 keys present) · I1-1 done · I1-2 done (`WeightedGpsAltitudeFilter` in `navigation_stats_provider.dart`; `verticalAccuracyM` in 8 files) · I1-3 done (`LookaheadTrailSmoother` in `nav_fix_pipeline.dart`) · I1-4 done · I1-5 done.
- OPEN tasks: none.

### I2 — Outdoor design & HUD
- Scope: OutdoorTokens/Sun Mode + `colorScheme.error` fix, sticky CTA + "Astăzi pe traseu", Hold-to-Finish, GPS diagnostics, max 3 layers, bidirectional elevation profile + surface bar, dismissible Explore filters.
- **Status: done** (but see the RD1 conflict: RD1 will rebase OutdoorTokens on `HiikoTokens`)
- Evidence: `app/lib/theme/outdoor_tokens.dart` (52 lib refs); `theme.dart:70` error now `AppColors.errorLight/errorDark` (the pale-pink bug is gone), `theme.dart:17 applySunMode`; `settings_appearance_screen.dart:9-20` sunModeProvider; `hold_to_finish_button.dart` in `nav_button_row.dart`; `gps_diagnostics_sheet.dart` in `nav_status_strip.dart`; `map_layers_sheet.dart:39,63-69` `maxActiveOverlays` + toast + legend `:290`; `surface_breakdown_bar.dart` in `trail_route_preview_card.dart`/`nav_elevation_panel.dart`; `trail_quick_filter_bar.dart:760-810` onDeleted chips.
- Tasks: I2-1 done · I2-2 done (`TrailTodayStrip` in `trail_panel.dart`, `TrailStickyCtaBar` in `trail_detail_screen.dart`) · I2-3 done · I2-4 done · I2-5 done.
- OPEN tasks: none. (Live hit count in I2-5 was not verified line by line.)

### I3 — Smart field features
- Scope: offline voice coach (flutter_tts), 75%/35 m GPS completion verification + migration 1793700000, lock-screen progress + airplane tip + +30 min check-in, 1-tap massif offline pack + Wi-Fi auto-download of favourites, persistent AR calibration + panorama export.
- **Status: done**
- Evidence: `app/pubspec.yaml:34 flutter_tts: ^4.2.0`; `voice_cue_planner.dart` + `offline_voice_coach.dart` wired in `navigation_screen.dart` and `settings_notifications_screen.dart`; `db/migrations/1793700000_verified_ascents_and_reviews.go` (+test), `db/hooks/trail_reviews.go:130-221` (`gps_verified`, `coverage_ratio`), `models/comment.dart:27` + `summit_log.dart:29` `gpsVerified`; `TrailAutoMatcher` in `tour_done_screen.dart:1315`; `nav_live_sync_controller.dart:458 extendWatchEtaBy30m`, `group_sheet.dart:1422`; `nav_lock_screen_presenter.dart:62 NavLockProgressPayload`; `airplane_battery_tip_banner.dart` in nav screen; `massif_offline_pack_service.dart` + `settings_offline_regions_screen.dart:306 _MassifPacksSection`; `wifiAutoDownload` in `smart_outdoor_prefs_store.dart`; `peak_finder_sheet.dart:48-113` persisted offset (`peakFinderCompassOffsetDeg`) + share_plus PNG export.
- Tasks: I3-1 done · I3-2 done · I3-3 done · I3-4 done · I3-5 done.
- OPEN tasks: none.

### I4 — Intelligence, community & ecosystem
- Scope: Trip Assistant scorer + `/trip-assistant`, route intelligence analyzer, 15 s flyover (2.5D fallback), personal heatmap + Carpathian passport + 9:16/1:1 recap, Pandolf calories + Health sync + watch GPX.
- **Status: mostly done** (functionally done; the native Health adapter is deliberately gated)
- Evidence: `trip_assistant_screen.dart` in `router_provider.dart`, chip `explore_quick_chips.dart:362-366`; `route_intelligence_analyzer.dart` in `route_planner_screen.dart`; `trail_flyover_controller.dart` in `trail_detail_map_screen.dart`; `activity_heatmap_screen.dart` (router) + `carpathian_passport_sheet.dart` (me_screen) + `HikeRecapSheet.show` at `tour_done_screen.dart:860`; `calorie_estimator.dart` + `watch_gpx_exporter.dart` (trail_panel "Trimite pe ceas").
- Tasks: I4-1 done · I4-2 done · I4-3 done · I4-4 partial by design.
- OPEN tasks:
  - I4-4 / DI-15: the `health` package is NOT in `pubspec.yaml`. `health_sync_service.dart` only exposes `HealthSyncAvailability.unavailableByBuildGate`, so there is no real Health Connect / HealthKit write. This needs an owner decision, and RD12 now lists "Health integrations" as not in scope.

---

## Wave J — `2026-11-24-wave-j-komoot-routing-upgrade.md` (date 2026-11-24)

### J1 — Routing waytypes, fitness & recovery
- Scope: `/valhalla/trace-attributes` + surface/waytype + SAC T1–T6/MTB S0–S5, 5-level `FitnessPaceLevel` + `maxSacGrade`, off-grid segments + sheet + voice, wrong-direction detector + 1-tap reverse.
- **Status: mostly done**
- Evidence: `web/src/routes/api/v1/valhalla/trace-attributes/+server.ts` + `web/src/lib/models/api/valhalla_trace_attributes_schema.ts`; `route_anchor_provider.dart:492-528` calls `/valhalla/trace-attributes`; `route_surface_waytype_analyzer.dart` used in `trail_stats_row.dart`, `route_planner_screen.dart`; `FitnessPaceLevel`/`maxSacGrade` in prefs store, `trip_assistant_scorer.dart`, `trail_time_card.dart:7-36`; `off_grid_segment_sheet.dart` + `SegmentState.offGrid` in `route_planner_screen.dart`/`route_alerts_banner.dart`; `voice_cue_planner.dart:19-21` (`wrongDirection`, `offGridApproach`, `offGridEntered`); `wrong_direction_detector.dart` in `nav_track_progress_controller.dart`, `route_reverse_banner.dart` in nav screen.
- Tasks: J1-1 done · J1-2 partial · J1-3 done · J1-4 done.
- OPEN tasks:
  - J1-2: `EtaCalculator(initialPaceFactor:)` is never passed from outside `eta_calculator.dart:184-230`, so the `FitnessPaceLevel` prior does not reach live navigation ETA. This is now owned by redesign **RD4-3**, which cites it as an "11a §6" gap.

### J2 — Advanced planner, multi-day & weather
- Scope: close loop / out-and-back + alerts banner, planner POIs (cabins, springs, CFR, Salvamont) with minimal-detour insert, DP multi-day splitter + store + screen, 4-checkpoint route weather.
- **Status: done**
- Evidence: `route_anchor_provider.dart` `closeLoop`/`makeOutAndBack` + chips in `route_anchor_list_tab.dart`; `route_alerts_banner.dart` in planner; `planner_poi_service.dart` + `planner_poi_overlay.dart` (`PlannerPoiFilterBar`, `PlannerPoiMiniCard`) imported in `route_planner_screen.dart:20,143-156`; `multi_day_stage_splitter.dart`, `multi_day_plan_store.dart` (saved at `multi_day_planner_screen.dart:407`), `MultiDayPlannerScreen` in router; `route_weather_timeline_service.dart` + `route_weather_strip.dart` in `trail_panel.dart`/`route_planner_screen.dart`.
- Tasks: J2-1 done · J2-2 done · J2-3 done · J2-4 done.
- OPEN tasks: none.

### J3 — Highlights, Trail View & seasonality
- Scope: Go highlights/tips/votes/trail-view API + migration 1793800000 + offline-first repo, Trail View layer/viewer by season + highlights section, post-tour EXIF ≤ 50 m highlight wizard, 12-month seasonality card.
- **Status: done**
- Evidence: `db/migrations/1793800000_trail_highlights_and_trailview.go` (+test); `db/routes/trail_highlights.go` + test; `db/routes/trail_live_public.go:297-299` registers `/trail/{id}/highlights` and tips; `trail_highlights_repository.dart` used in nav screen, wizard and massif pack; `trail_view_layer.dart`/`trail_view_viewer_sheet.dart`/`trail_highlights_section.dart` in `trail_panel.dart`, `trail_detail_map_screen.dart`, `route_planner_screen.dart`; `post_tour_highlight_scanner.dart` + wizard in `tour_done_screen.dart`; `trail_seasonality_calculator.dart` + card in `trail_panel.dart`.
- Tasks: J3-1 done · J3-2 done · J3-3 done · J3-4 done.
- OPEN tasks: none.

### J4 — Wake-for-turns, live climbs, offline granular/delta, watch & pin discovery
- Scope: `ScreenTimeoutMode.wakeForTurns` (native, isolated from SOS) + controller, climb detector + live climb card + return-to-start, `OfflineDownloadProfile` + `syncMassifDelta` + watch `<rte>` course points + Wear OS cue, drop-pin "trails from here" + dual-difficulty badge.
- **Status: mostly done**
- Evidence: `MountainMotionPlugin.kt:435-532` + `.swift:147-263` `pulseWakeScreenForTurn`; `turn_screen_wake_controller.dart` in nav screen, `wakeForTurns` in `settings_notifications_screen.dart`/`nav_status_strip.dart`; `climb_segment_detector.dart` + `return_to_start_detector.dart` in nav screen, `nav_live_climb_card.dart` in `nav_elevation_panel.dart`; `OfflineDownloadProfile` in `settings_offline_regions_screen.dart`, `syncMassifDelta` in `offline_auto_update_coordinator.dart`; `watch_gpx_exporter.dart:140-192` course points; `nav_lock_screen_presenter.dart:39-43 NavWearableCuePayload`; `drop_pin_nearby_trails_sheet.dart` in `map_screen.dart` (CFR badge `:89`).
- Tasks: J4-1 done · J4-2 partial · J4-3 done (but true `WearableExtender` support was not verified, since flutter_local_notifications has no direct API; only a compact payload exists) · J4-4 done.
- OPEN tasks:
  - J4-2: there is no user setting for `ClimbsAutoSwitchMode`. The pref exists in `smart_outdoor_prefs_store.dart` and is read in `navigation_screen.dart`, but no settings UI exists, and the 5 ARB keys `navClimbsTitle`, `navClimbsAutoSwitchLabel`, `navClimbsAutoSwitchOff`, `navClimbsAutoSwitchClimbs` and `navClimbsAutoSwitchBoth` are missing from both ARBs. The default `climbsOnly` applies.

---

## (a) Open owner-side decisions / blockers (from 00-contracts files)

All DI-1..16 and DJ-1..16 have a recommended default B, and the code follows those defaults. Still owner-side:
- **DI-15 Health Connect / HealthKit**: the `health` package was never added. Adding it needs the Android 14 Health Connect manifest/permission declaration, a Play Health-apps declaration, the iOS HealthKit entitlement and `pod install`, which agents are forbidden to run. RD12 owner note: "Garmin/Strava/Health integrations" are not in scope. Decide whether to drop it or keep it gated.
- **I1-4 battery optimisation**: `requestIgnoreBatteryOptimizations` exists, but `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` is not in `AndroidManifest.xml`, so the code only falls back to the settings screen. Using the direct dialog would need a Play-policy justification (owner).
- **J4-1 wake-for-turns**: it uses deprecated `SCREEN_BRIGHT_WAKE_LOCK | ACQUIRE_CAUSES_WAKEUP` (j4 plan line 51). Needs a field test and a Play-review sanity check; it must stay isolated from `applySosLockScreen`.
- **DJ-1 routing**: it depends on the project's own Valhalla instance exposing `trace_attributes` (web proxy `/api/v1/valhalla/trace-attributes`). Server capacity/hosting is owner infra. No paid routing API is used.
- **DJ-7 POIs**: Overpass/OSM data needs ODbL attribution ("© OpenStreetMap contributors") wherever POIs are shown, plus fair-use rate limits on the public Overpass endpoint (or self-host).
- **DJ-9 weather**: it reuses Open-Meteo (`j2` plan lines 154-159, "fără nicio cheie API nouă"). The Open-Meteo free tier is non-commercial and needs CC-BY 4.0 attribution. A commercial/store app needs the owner to confirm the licence or a paid plan.
- **DJ-10 highlights moderation**: auto-hide after 3 reports and server-side `gps_verified` are coded. Human moderation and the takedown process are owner-side.
- **DI-16 / DJ-15 watches**: GPX share-intent only, no Garmin/COROS OAuth (no keys needed). Do not advertise a "Garmin integration".
- **Clean-room sources**: both plans were derived from static analysis of `AllTrails v26.11.10 (Premium).apk` and `Komoot v2026.42.2 (Premium).apk` in `~/Downloads` (master plans line 15-16). Legal risk sits with the owner: keep those APKs out of the repo, copy no assets, strings, endpoints or keys, and don't name competitors in store copy.

## (b) Safety / legal "do not claim" rules

- Redesign `2026-11-26-hiiko-redesign-waves.md` lines 49-51 ("Do not claim"):
  - no satellite messaging;
  - no automatic "overdue" alert to a contact;
  - no live darkness alert until RD4-6 ships;
  - no avalanche forecast;
  - BLE SOS reaches Salvamont "only if a nearby phone has signal";
  - Salvamont 2025 figures are 7 247 / 8 025, and "+11,3%" applies to interventions only;
  - no trail counts that are not read from the DB.
- Redesign RD4-6 (line ~321): "Only after this ships may the website mention a darkness alert".
- Wave I/J master plans lines 15-16: clean-room, "fără copiere de cod, chei sau resurse / endpoint-uri private".
- Wave I DI-14 (00-contracts line 36): the heatmap stays strictly on the device, and recaps respect the Privacy Zone trim (200 m/500 m/1 km).
- Wave J DJ-10 (00-contracts line 32): `gps_verified` is computed only server-side, and EXIF is stripped before upload.
- Wave I DI-15 (i4 plan line 188): when Health is off, show "Disponibil după configurare Health Connect", never a dead button.
- Wave J constraint 3 (00-contracts line 11): SOS/BLE is read-only, and `applySosLockScreen` stays isolated from wake-for-turns.

## (c) Conflicts with the redesign plan (newest, wins) / other waves

1. **Tokens (RD1-1)**: I2-1 made green `OutdoorTokens` a second colour system next to navy `AppColors`. RD1 replaces both with `HiikoTokens` while keeping public names, and pins `error == #B62F24`. `HiikoTokens` does not exist yet (0 refs). Sun Mode must stay (`sunTheme` primary `#0F3F35`).
2. **Pace factor (RD4-3)** takes over the open J1-2 ETA-prior gap. Its test uses `FitnessPaceLevel.slow`/`.fast`, but the J enum is `relaxed/steady/moderate/fast/veryFast`, so the names differ. RD4-3 must map them.
3. **Darkness/solar voice cue**: I3-1 `VoiceCuePlanner.solarWarning` (`voice_cue_planner.dart:17,53,105`) already speaks ridge-sunset warnings. Per the redesign "Do not claim", no marketing of a "darkness alert" until RD4-6's sunset alert ships. Also, RD4-6 must not double-fire with the voice coach.
4. **Family check-in (+30 min ETA, I3-3)**: this is manual extension only. Copy must not imply an automatic overdue alert to contacts (redesign do-not-claim).
5. **Layers sheet (RD2-4)** regroups `map_layers_sheet.dart` into Hartă/Detalii/Extra. It must keep I2-3's `maxActiveOverlays = 3` toast and legend, and RD2-4 says no "Semnal GSM" overlay.
6. **Sticky bar (RD3-4)** restyles I2-2 `TrailStickyCtaBar` ("Hărți fără net" + "Pornește") and adds RD3-5 "Înainte să pleci". The I2-2 "Astăzi pe traseu" strip is not mentioned in RD3, so there is a risk it gets dropped in the reorder.
7. **3D (RD8-1 vs DI-13/I4-2)**: both keep `kTerrain3dSupported = false`. RD8 adds a sun scrubber on the same 2.5D pitch mode, which is compatible. RD12-6/7 reuses `trail_flyover_controller.dart` and `hike_recap_card.dart`.
8. **Health / watch ecosystem (RD12 line 623)**: the owner says Garmin/Strava/Health integrations are not in RD12, which conflicts with the remaining I4-4 Health adapter. Watch GPX export is fine.
9. **Shell (RD2, 3 tabs Hartă · Comunitate · Eu)** replaces the Wave D 5-tab shell. Entry points added by I/J must be re-homed: the Trip Assistant chip in `ExploreQuickChips` (RD2-3 keeps the chip logic), the heatmap/passport in Eu (RD7 G0 explicitly keeps heatmap and `MassifGrid`), and the Multi-Day planner route (no redesign home specified).
10. **Offline manager (RD7 G5)** restyles the screen, with the logic staying in `MassifOfflinePackService`. It must keep J4-3 `OfflineDownloadProfile` toggles and the "Actualizează regiunile vechi" batch.
11. **Lock screen (RD4-5 D7)** restyles Android notification text. It must keep I3-3 `NavLockProgressPayload` progress and the J4-3 Wear cue, with no iOS Live Activity.
12. **Naming**: I/J copy says "Wanderer" (e.g. ARB `gpsHealthBatteryWarningBody` "Exclude Wanderer din optimizarea bateriei"). RD10 brand rollout must sweep these strings to "hiiko".
# Audit part F: plans 2026-11-25 / 2026-11-26 (written by hand)

- **redesign-research-plan (11-25).** Research R1–R8 only. **Done.** Evidence: `docs/superpowers/research/2026-11-25-redesign/00-synthesis.md` … `12-surse-poze-gratuite.md` (16 files), and `11-verification.md` with 11a/11b/11c verifying them. Overridden by owner decisions: name Urmea → hiiko, gold removed, „De ce?” = SOS. The synthesis wave R6 is obsolete.
- **wave-k-integration-fixes (11-25).** **Done.** Its Deviations section says „None”.
  - K-1: `trail_getting_there_card.dart` stacked row.
  - K-2: `web/src/routes/api/v1/valhalla/trace-attributes/trace_attributes.test.ts`.
  - K-3: `drop_pin_nearby_trails_sheet.dart`.
- **wave-m-swarm-audit-fixes (11-25).** **Done** (M1–M4). The Deviations section reports flutter analyze 0/0/137, flutter test 3 949 passed, web vitest 1 702 passed, go test green, and Podfile.lock unchanged.
  - Evidence: `app/lib/util/io/atomic_write.dart`, `app/lib/util/geo/geo_math.dart`, `assets/images/carpathians/*` deleted, `LibraryScreen`/`LikeButton` deleted.
  - Open: OPS-26 and OPS-30 skipped on purpose; owner D1 (massif delta sync) deferred.
- **hiiko-redesign-waves (11-26).** **Not started.**
  - Missing files: `hiiko_tokens.dart`, Figtree fonts, `sos_send_screen.dart`, `incoming_sos_map_popup.dart`, `eta_to_me.dart`, `hazard_ahead.dart`, `junction_alternatives.dart`, `path_change_state.dart`, `snow_segmenter.dart`, `report_category_icon.dart`, `glass_map_button.dart`, `reel_page.dart`, `db/hooks/community_feed.go`, `db/hooks/exif_strip.go`, the `summit_logs` polyline migration, `web/src/css/tokens.test.ts`, `web/src/routes/comunitate/`, `app/assets/brand/hiiko_wordmark.svg`.
  - No Deviations section and no `*-check-RDn.md` files.
  - 73 tasks are listed in the main body.
- **wave-k-slopes (WS) + folder (11-26).** **Mostly done.**
  - K1: `app/lib/util/gpx/activity_segment_classifier.dart`, `track_timeline_editor.dart`, `components/trail/track_timeline_editor_sheet.dart`, `util/navigation/drive_away_reminder_detector.dart` (wired in `navigation_screen.dart`), `components/navigation/ski_touring_stats_strip.dart`, and `ActivitySportMode` in `smart_outdoor_prefs_store.dart` and `trail_source_select_screen.dart`.
  - K2: `db/migrations/1793900000_snow_firmness_and_trips.go` (+ test), `services/surface_verdict_repository.dart`, `trail_how_it_rides_card.dart`, `trail_day_periods_card.dart`, and `route_avalanche_exposure_analyzer.dart` (in `trail_panel.dart` and `route_planner_screen.dart`).
  - K3: `track_replay_player_sheet.dart` + `track_replay_heatmap_layer.dart` in `trail_detail_map_screen.dart`, `compare_activities_screen.dart` (router), `hike_recap_card.dart`.
  - K4: `db/routes/planned_trips.go` + `/trips/{id}/activate-group` in `trail_live_public.go:333,481`, `planned_trips_screen.dart`, `planned_trips_repository.dart`, `journal_season_comparison_card.dart`, and `OfflineAutoUpdatePolicy` UI in `settings_offline_regions_screen.dart:756`.
  - ARB: 88/88 keys present.
  - **Open:** K4-4 coordinator never invoked.
  - The plan names the app „Wanderer (post-Wave J)” and is built from a static audit of `Slopes ski v2026.18 (PREMIUM).apk` (legal flag).
  - Its owner decisions DK-1…DK-14 all have recommended defaults (B) and appear implemented.
- **wave-m-mapillary-and-missing-trails (11-26).** **Not started.**
  - `scripts/mapillary_trailhead_images.py` and `scripts/find_missing_trails.py` are missing.
  - The existing Mapillary use is the phase-4 street preview (`db/services/env/street_preview.go`).
  - Owner: accept the terms. M-5 trails are published directly (decided 2026-11-26) after one dry-run review.
  - Its own do-not-claim rules: no Street View on trails, no Live View.
- **wave-p-trail-photo-sources (11-26).** **Not started.**
  - `scripts/photo_match.py`, `scripts/photo_sources.py` and their tests are missing.
  - `photo_credit.dart` has no `license_url`, `author_url` or `notice`.
  - The existing `scripts/enrich_trail_photos_commons.py` covers Commons + Openverse by name only.
  - Facts: 1 568 public trails, 112 with real photos.
  - Owner P-0: Unsplash production access, Pexels written OK, Pixabay key, Magnific unclear, Mapillary terms. Flickr non-commercial key done.
