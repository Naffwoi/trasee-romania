# Phase 0 — Baseline (2026-11-25)

- **Timestamp:** 2026-11-25T16:59+02:00
- **Branch:** `feat/accounts`
- **HEAD:** `a522f1283e75077e6cedd4d2a4ec7aa0988f108a`
- **`git status --porcelain | wc -l`:** `460` (` M`: 234, `??`: 226)
- **Uncommitted hand-written production files (excluding tests, generated, vendor, snapshot):** `224` (`app`: 181, `db`: 20, `web`: 17, `scripts`: 6)
- **Baseline snapshot saved to:** `/Users/grigoreursu/.gemini/antigravity/brain/debc2a39-0b91-4ccc-a677-54b0be4c1941/scratch/git-status-start.txt`

## Tool Availability

- `rg` (ripgrep): **not installed**
- `staticcheck`: **not installed**
- `deadcode`: **not installed**
- `knip`: **not installed**
- `ts-prune`: **not installed**
- `dcm` (`dart_code_metrics`): **not installed**
- **Search method used (nothing installed):** `git grep -n --untracked -w '<Symbol>' -- app web db plugins scripts` (avoiding BSD `grep -E`/`git grep -E` `\b`, which fails on macOS) and read-only Python `re` scripts.

## Static Checks Baseline

| Check | Command | Result |
|---|---|---|
| Flutter analyze | `cd app && flutter analyze --no-pub` | **0 errors, 0 warnings, 138 infos** (ran in 8.9s; `app/analysis_options.yaml` has 14 lines: `package:flutter_lints/flutter.yaml` + `riverpod_lint`) |
| Web check | `cd web && npm run check` | **`svelte-check found 0 errors and 0 warnings`** |
| Go vet | `cd db && go vet ./...` | **exit 0** (clean) |

*(Per audit rules, full test suites were NOT run.)*

## Hand-Written Size & Top 30 Files per Package

*(Excluding `*.g.dart`, `*.freezed.dart`, `app/lib/i18n/app_localizations*.dart`, `app/lib/objectbox.g.dart`, `web/src/lib/vendor/**`, `db/migrations/1742167087_collections_snapshot.go`, `node_modules`, `build`, `.dart_tool`, `graphify-out`, `.svelte-kit`.)*

### `app/lib` (602 files, 181,493 lines)
1. `6102` `app/lib/routes/navigation_screen.dart`
2. `3013` `app/lib/theme/icons.dart`
3. `2338` `app/lib/util/navigation/off_trail_router.dart`
4. `2288` `app/lib/store/local_trail_store.dart`
5. `2092` `app/lib/components/navigation/group_sheet.dart`
6. `1934` `app/lib/routes/trail_create_screen.dart`
7. `1912` `app/lib/services/navigation/nav_track_progress_controller.dart`
8. `1883` `app/lib/services/ble/sos_crypto_and_outbox.dart`
9. `1860` `app/lib/routes/route_planner_screen.dart`
10. `1851` `app/lib/routes/map_screen.dart`
11. `1837` `app/lib/provider/route_anchor_provider.dart`
12. `1750` `app/lib/components/navigation/sos_banner_and_dialog.dart`
13. `1712` `app/lib/routes/settings_offline_regions_screen.dart`
14. `1682` `app/lib/provider/trail/trail_sync_provider.dart`
15. `1611` `app/lib/services/trail_live_service.dart`
16. `1472` `app/lib/services/sos/sos_controller.dart`
17. `1411` `app/lib/services/ble/ble_mesh_protocol.dart`
18. `1371` `app/lib/models/live/trail_live_models.dart`
19. `1320` `app/lib/services/outbox/live_outbox.dart`
20. `1309` `app/lib/components/trail/elevation_profile.dart`
21. `1270` `app/lib/services/ble/ble_mesh_engine.dart`
22. `1265` `app/lib/routes/tour_done_screen.dart`
23. `1246` `app/lib/services/trail_highlights_repository.dart`
24. `1240` `app/lib/services/navigation/nav_live_sync_controller.dart`
25. `1158` `app/lib/components/trail/trail_quick_filter_bar.dart`
26. `1110` `app/lib/util/route/multi_day_stage_splitter.dart`
27. `1108` `app/lib/services/massif_offline_pack_service.dart`
28. `1094` `app/lib/main.dart`
29. `998` `app/lib/services/route_weather_timeline_service.dart`
30. `981` `app/lib/routes/multi_day_planner_screen.dart`

### `web/src` (752 files, 113,401 lines)
1. `3116` `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte`
2. `2720` `web/src/routes/trail/edit/[id]/+page.svelte`
3. `1854` `web/src/lib/live/live_client.ts`
4. `1823` `web/src/lib/navigation/off_trail_router.ts`
5. `1758` `web/src/lib/server/live/live_api.test.ts`
6. `1735` `web/src/lib/components/trail/map_with_elevation_maplibre.svelte`
7. `1515` `web/src/lib/live/live_client.test.ts`
8. `1507` `web/src/lib/models/api/openapi_schemas.ts`
9. `1398` `web/src/lib/util/icon_util.ts`
10. `1248` `web/src/lib/components/navigation/live_elevation_sheet.svelte`
11. `1213` `web/src/routes/settings/categories/+page.svelte`
12. `1150` `web/src/lib/components/trail/trail_info_panel.svelte`
13. `1144` `web/src/routes/profile/[handle]/stats/+page.svelte`
14. `1115` `web/src/lib/components/trail/trail_dropdown.svelte`
15. `947` `web/src/lib/stores/trail_store.ts`
16. `903` `web/src/routes/settings/account/+page.svelte`
17. `872` `web/src/lib/components/trail/trail_search_bar.svelte`
18. `819` `web/src/lib/navigation/navigation.test.ts`
19. `814` `web/src/lib/components/settings/plugins/plugin_instance_settings_modal.svelte`
20. `727` `web/src/routes/map/trail/[handle]/[id]/print/+page.svelte`
21. `713` `web/src/lib/navigation/hybrid_rejoin_router.ts`
22. `693` `web/src/lib/components/trail/trail_category_filter.svelte`
23. `664` `web/src/lib/navigation/route_map_matcher.ts`
24. `658` `web/src/lib/components/trail/trail_anchor_list.svelte`
25. `649` `web/src/lib/live/report_markers.ts`
26. `643` `web/src/hooks.server.ts`
27. `636` `web/src/lib/util/gpx_util.test.ts`
28. `629` `web/src/lib/models/gpx/gpx.test.ts`
29. `603` `web/src/lib/util/gpx_util.ts`
30. `600` `web/src/routes/settings/plugins/+page.svelte`

### `db` (856 files, 155,205 lines incl. tests)
1. `2238` `db/routes/trail_live.go`
2. `1908` `db/routes/account_test.go`
3. `1642` `db/services/trailmerge/service.go`
4. `1601` `db/util/category_test.go`
5. `1380` `db/routes/trail_highlights.go`
6. `1339` `db/services/live/memory_store.go`
7. `1268` `db/routes/trail_live_groups_test.go`
8. `1211` `db/federation/delete_trail_test.go`
9. `1159` `db/migrations/1747064968_collections_snapshot.go`
10. `1120` `db/plugins/importer/importer.go`
11. `1080` `db/federation/create.go`
12. `1071` `db/routes/account.go`
13. `1058` `db/search_index.go`
14. `1033` `db/hooks/write_protocol_test.go`
15. `996` `db/routes/trail_highlights_test.go`
16. `986` `db/util/activitypub.go`
17. `949` `db/main_test.go`
18. `932` `db/routes/remote_list_reference_views_test.go`
19. `918` `db/search_repair_test.go`
20. `906` `db/routes/activitypub_order_test.go`
21. `905` `db/routes/trail_live_test.go`
22. `883` `db/federation/delete_recipients_test.go`
23. `864` `db/routes/trail_live_push_test.go`
24. `855` `db/routes/federation_admin_test.go`
25. `851` `db/routes/trail_live_groups.go`
26. `847` `db/routes/trail_live_sos_relay_test.go`
27. `830` `db/services/env/weather_and_street_test.go`
28. `824` `db/federation/actor.go`
29. `803` `db/migrations/1781000000_categories_redesign.go`
30. `800` `db/routes/remote_trail.go`

### `scripts` (14 files, 8,291 lines)
1. `1078` `scripts/enrich_trail_photos_commons.py`
2. `953` `scripts/extract_romania_osm_trails.py`
3. `935` `scripts/test_build_salvamont_ro.py`
4. `932` `scripts/test_extract_romania_cell_towers.py`
5. `800` `scripts/build_salvamont_ro.py`
6. `769` `scripts/extract_romania_cell_towers.py`
7. `626` `scripts/test_extract_romania_peaks.py`
8. `560` `scripts/extract_romania_peaks.py`
9. `372` `scripts/test_enrich_trail_photos_commons.py`
10. `369` `scripts/import_trails_pocketbase.py`
11. `355` `scripts/test_extract_romania_osm_trails.py`
12. `256` `scripts/dem_elevation.py`
13. `167` `scripts/unpublish_long_trails.py`
14. `119` `scripts/test_unpublish_long_trails.py`

## Top 15 (+ #16) Largest Hand-Written Production Files (for L3 Split Seams)

1. `6102` `app/lib/routes/navigation_screen.dart` — `F-NAV`
2. `3116` `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte` — `F-WEB`
3. `3013` `app/lib/theme/icons.dart` — `F-CORE`
4. `2720` `web/src/routes/trail/edit/[id]/+page.svelte` — `F-WEB`
5. `2338` `app/lib/util/navigation/off_trail_router.dart` — `F-NAV`
6. `2288` `app/lib/store/local_trail_store.dart` — `F-CORE`
7. `2238` `db/routes/trail_live.go` — `F-GO`
8. `2092` `app/lib/components/navigation/group_sheet.dart` — `F-NAV`
9. `1934` `app/lib/routes/trail_create_screen.dart` — `F-TRAIL`
10. `1912` `app/lib/services/navigation/nav_track_progress_controller.dart` — `F-NAV`
11. `1883` `app/lib/services/ble/sos_crypto_and_outbox.dart` — `F-SAFE`
12. `1860` `app/lib/routes/route_planner_screen.dart` — `F-PLAN`
13. `1854` `web/src/lib/live/live_client.ts` — `F-WEB`
14. `1851` `app/lib/routes/map_screen.dart` — `F-MAP`
15. `1837` `app/lib/provider/route_anchor_provider.dart` — `F-PLAN`
16. `1823` `web/src/lib/navigation/off_trail_router.ts` — `F-WEB`
