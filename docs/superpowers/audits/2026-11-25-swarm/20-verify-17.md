# Verification Report — Batch 17 (`WEB-01`..`WEB-15`)

```yaml
id: WEB-01
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:724-732, 1798-1799)"
proof_check: "wc -l web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte -> 3116 lines"
guards_checked: "Checked cohesive module boundaries at lines 141-170, 508-551, 668-1240, 1242-2163, and 2477-2538; §6 rubric classifies god file blocking safe change as medium rather than high"
wrong_part: ""
reason: "navigate/+page.svelte is a 3116-line god file mixing session persistence, MapLibre GeoJSON layer sync, off-trail reroute sequencing, live SSE/SOS/group coordination, and the GPS/coasting pipeline; downgraded from high to medium per §6 rubric."
verified_removable_lines: 0
```

```yaml
id: WEB-02
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (web/src/routes/trail/edit/[id]/+page.svelte:1206-1208, 1741-1743)"
proof_check: "wc -l web/src/routes/trail/edit/[id]/+page.svelte -> 2720 lines"
guards_checked: "Checked split seams at lines 204-270, 615-863, 938-1654, and 1713-2213; §6 rubric classifies god file blocking safe change as medium rather than high"
wrong_part: ""
reason: "trail/edit/[id]/+page.svelte is a 2720-line god file mixing Zod schemas, waypoint CRUD/merge, Valhalla route drawing, crop preview/confirmation, and legacy duplicate photo cloning; downgraded from high to medium per §6 rubric."
verified_removable_lines: 0
```

```yaml
id: WEB-03
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (web/src/lib/live/live_client.ts:948, 1588)"
proof_check: "wc -l web/src/lib/live/live_client.ts -> 1854 lines"
guards_checked: "Checked module structure across lines 1-268, 270-614, 616-1080, 1082-1113, 1115-1569, and 1571-1854; confirms clean domain boundaries"
wrong_part: ""
reason: "live_client.ts is an 1854-line god file coupling DTOs/constants, wire/device-token helpers, heartbeat/reports/SOS APIs, WebPush/WebAudio, group sessions, and SSE reconnection."
verified_removable_lines: 0
```

```yaml
id: WEB-04
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (web/src/lib/navigation/off_trail_router.ts:774, 1415)"
proof_check: "wc -l web/src/lib/navigation/off_trail_router.ts -> 1823 lines"
guards_checked: "Checked cohesive boundaries at lines 61-378, 380-569, 571-767, 774-1338, 1344-1391, and 1393-1823"
wrong_part: ""
reason: "off_trail_router.ts is an 1823-line god file bundling 2D polygon/corridor geometry, terrain cost/elevation sampling, Chaikin smoothing, multi-target off-trail routing, and direct SOS rescue routing."
verified_removable_lines: 0
```

```yaml
id: WEB-05
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (web/src/lib/stores/trail_store.ts:32-37)"
proof_check: "git grep -n --untracked -w 'trails_index' -- web/src -> web/src/lib/stores/trail_store.ts:24 and web/src/routes/settings/export/+page.svelte:9,71"
guards_checked: "Checked settings/export/+page.svelte:71 inside try/catch; no wrapper or body clone prevents r.json() on line 32 from consuming the Response stream before !r.ok on line 34"
wrong_part: ""
reason: "trails_index() awaits r.json() unconditionally at line 32 before checking if (!r.ok) at line 34, so any HTTP error response causes the second await r.json() at line 35 to throw a body-already-read TypeError instead of APIError."
verified_removable_lines: 0
```

```yaml
id: WEB-06
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1135-1142)"
proof_check: "git grep -n --untracked 'gatherCorridorObstacles' -- web/src -> web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1093,1135"
guards_checked: "Checked recomputeRerouteForFix caller at navigate/+page.svelte:1963 inside handleGpsFix and extractMapLibreObstacles in hybrid_rejoin_router.ts:138-203; obstacles and preferredPaths are unused before the early return at line 1142"
wrong_part: ""
reason: "While off-trail within 3 km, handleGpsFix invokes recomputeRerouteForFix on every GPS fix, which runs three map.querySourceFeatures('openmaptiles', ...) vector-tile scans in gatherCorridorObstacles() before checking the 15 m movement gate (shouldRunLocal)."
verified_removable_lines: 0
```

```yaml
id: WEB-07
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (web/src/lib/components/navigation/live_elevation_sheet.svelte:354-361, 707-714)"
proof_check: "python3 -c 'import json; d=json.load(open(\"web/src/lib/data/salvamont_ro.json\")); print(len(d[\"points\"]))' -> 108"
guards_checked: "Checked expanded = $bindable(true) at line 60 and LiveElevationSheet usage at navigate/+page.svelte:3030-3055; reportDistanceCache exists at lines 180-224 for reports and resolveGroupMemberDistanceAlong uses alongTrackM first, whereas Salvamont has no cache and sliceWindow scans pts linearly"
wrong_part: ""
reason: "Because expanded defaults to true and alongTrackMeters updates on every GPS fix (navigate/+page.svelte:1923), the $effect at live_elevation_sheet.svelte:354 triggers a full canvas redraw and an uncached O(108 * N) Salvamont-to-track distance scan on every fix."
verified_removable_lines: 0
```

```yaml
id: WEB-08
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1889-1896, 1034-1036)"
proof_check: "git grep -n --untracked 'breadcrumbCoords' -- web/src/routes/map/trail -> lines 381, 1016, 1019, 1028, 1890, 1895 (no cap, thinning, or pruning)"
guards_checked: "Checked syncNavGeoJson() call at the end of handleGpsFix (line 2075); breadcrumbCoords is never capped or chunked anywhere in navigate/+page.svelte"
wrong_part: ""
reason: "handleGpsFix appends to an unbounded breadcrumbCoords array every 5 m and calls syncNavGeoJson() at line 2075, re-serializing and calling GeoJSONSource.setData() on the entire growing LineString on every step."
verified_removable_lines: 0
```

```yaml
id: WEB-09
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (web/src/lib/stores/list_store.ts:12-14,109; category_preference_store.ts:20-21; subcategory_preference_store.ts:19-20)"
proof_check: "git grep -n --untracked 'category_preferences_index\\|subcategory_preferences_index\\|lists_show' -- web/src/routes -> matches SSR-executed +page.ts loaders in lists/[[handle]]/[[id]]/+page.ts, lists/edit/[id]/+page.ts, profile/[handle]/stats/+page.ts, profile/[handle]/trails/+page.ts, settings/categories/+page.ts, settings/plugins/+page.ts, settings/profile/+page.ts, and trail/edit/[id]/+page.ts"
guards_checked: "Checked +layout.server.ts / hooks.server.ts (Node SSR) and Svelte template subscribers ($categoryPreferences and $subcategoryPreferences are read in category_picker.svelte, trail_category_filter.svelte, trail_search_bar.svelte, and settings/categories/+page.svelte); trail_store.ts uses if (browser) guards at line 386, while these three stores do not"
wrong_part: ""
reason: "Universal +page.ts load functions run on the Node SSR server and call lists_show/lists_index, category_preferences_index, and subcategory_preferences_index, which write user-specific data into shared module-level Svelte writables and variables without if (browser) guards."
verified_removable_lines: 0
```

```yaml
id: WEB-10
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (trail_store.ts:13, valhalla.ts:1, waypoint.ts:2, trail_info_panel.svelte:41, summit_log_table.svelte:10, lists/[[handle]]/[[id]]/+page.svelte:23, map/+page.svelte:30)"
proof_check: "git grep -n --untracked 'import.*\\* as M from \"maplibre-gl\"' -- web/src/lib/stores web/src/lib/models web/src/lib/components/trail/trail_info_panel.svelte web/src/lib/components/summit_log/summit_log_table.svelte web/src/routes/lists -> exact 6 matches; git grep -n --untracked 'LngLat' -- web/src/routes/map/+page.svelte -> lines 30, 320-321"
guards_checked: "Verified all M. references in the 6 files are type-only (M.LngLat, M.Marker, M.Map), and trails_search_map_data in trail_store.ts:226-227 only reads .lat and .lng; §6 rubric grades measurable bundle cost as medium rather than high"
wrong_part: ""
reason: "Six non-map modules import maplibre-gl as a namespace value for type annotations only, and routes/map/+page.svelte imports LngLat only to construct {lat, lng} objects; downgraded from high to medium per §6 rubric."
verified_removable_lines: 0
```

```yaml
id: WEB-11
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (web/src/lib/models/api/waypoint_schema.ts:3, 12, 24)"
proof_check: "wc -l web/src/lib/util/icon_util.ts -> 1397; git grep -n --untracked -w 'waypoint_schema' -- web/src -> matches waypoint_modal.svelte:4, api/v1/waypoint/+server.ts:1, api/v1/waypoint/[id]/+server.ts:1, trail/edit/[id]/+page.svelte:20"
guards_checked: "Checked isSafeFontAwesomeSlug in location_icon_util.ts:5 and bundle_split_guards.test.ts:14-22 (explicit guard intent to avoid importing the 1,390-entry icon_util array); §6 rubric grades measurable bundle cost as medium rather than high"
wrong_part: ""
reason: "waypoint_schema.ts imports the 1397-line icons tuple from icon_util.ts for z.enum(icons), pulling the full icon list into client bundles via waypoint_modal.svelte and trail/edit/[id]/+page.svelte instead of using isSafeFontAwesomeSlug; downgraded from high to medium per §6 rubric."
verified_removable_lines: 0
```

```yaml
id: WEB-12
verdict: PARTLY
verified_severity: medium
quote_check: "PASS (web/src/routes/+page.ts:10-15, hooks.server.ts:526-527, list_store.ts:104-107)"
proof_check: "git grep -n --untracked 'await categories_index\\|await subcategories_index' -- web/src/routes -> matches +page.ts:10-11, profile/[handle]/trails/+page.ts:41-42, settings/profile/+page.ts:6, trail/edit/[id]/+page.ts:26,28; git grep -n --untracked 'get(categories)\\|get(subcategories)' -- web/src/lib/stores/ -> trail_store.ts:706,708"
guards_checked: "Checked searchResultToTrailList in trail_store.ts:704-709, which synchronously reads get(categories) and get(subcategories); trails_recommend (routes/+page.ts:15) and profile_trails_index (profile/[handle]/trails/+page.ts:44) both call searchResultToTrailList, whereas all other cited awaits are genuinely independent"
wrong_part: "trails_recommend in web/src/routes/+page.ts:15 and profile_trails_index in web/src/routes/profile/[handle]/trails/+page.ts:44 are not independent of categories_index/subcategories_index because searchResultToTrailList reads get(categories) and get(subcategories)"
reason: "Sequential independent await waterfalls are confirmed in trail/edit/[id]/+page.ts, settings/profile/+page.ts, hooks.server.ts, list_store.ts, and for categories_index/subcategories_index/feed_index/subcategory_preferences_index in +page.ts and profile/[handle]/trails/+page.ts, but trails_recommend and profile_trails_index depend on categories/subcategories stores being populated first."
verified_removable_lines: 0
```

```yaml
id: WEB-13
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (web/src/lib/util/api_util.ts:55-60, web/src/lib/stores/trail_merge_api.ts:44-47)"
proof_check: "git grep -c --untracked 'if (!.*\\.ok)' -- web/src/lib/stores/ -> 23 files (96 occurrences; 23 files / 94 occurrences match the manual !*.ok json() + throw APIError pattern); git grep -c --untracked 'ensureOk' -- web/src/lib/stores/ -> only 3 stores (api_token_store, settings_store, user_store)"
guards_checked: "Verified ensureOk() and apiErrorFromResponse() in api_util.ts:23-60 safely handle non-JSON error bodies from proxies, whereas manual response.json() throws SyntaxError on HTML/empty error bodies"
wrong_part: ""
reason: "23 store/API modules (94 occurrences, slightly more than the 21 files / 75 occurrences in the finder's proof output) duplicate manual !ok response.json() + throw new APIError(...) blocks instead of calling ensureOk()."
verified_removable_lines: 250
```

```yaml
id: WEB-14
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (rescue_coordinates.ts:89-97, models/gpx/utils.ts:43-51; gsm_viewshed.ts:72-79 uses module-level R_EARTH_M instead of local const R)"
proof_check: "python3 walk of web/src for atan2(Math.sqrt -> exact 6 files (geo_math.ts:52, gsm_viewshed.ts:78, rescue_coordinates.ts:96, models/gpx/utils.ts:50, exif_photo_verifier.ts:23, report_markers.ts:445)"
guards_checked: "Checked geo_math.ts:1-3 which imports GPX/parseElevation/Waypoint, confirming the fix note that a pure-math geo module is needed to avoid circular imports with models/gpx/utils.ts; also verified duplicated bearingDeg/cardinal8Ro in gsm_viewshed.ts and rescue_coordinates.ts and EARTH_RADIUS_M in off_trail_router.ts:21"
wrong_part: ""
reason: "Six files duplicate Haversine distance (and two duplicate bearing/cardinal helpers) instead of sharing pure geo math primitives."
verified_removable_lines: 75
```

```yaml
id: WEB-15
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (web/src/lib/navigation/off_trail_router.ts:1202-1223, 1698-1719)"
proof_check: "git grep -n --untracked 'safeSmoothThreshold' -- web/src/lib/navigation/off_trail_router.ts -> lines 1169, 1187, 1664, 1669"
guards_checked: "Compared computeOffTrailReroute (1157-1319) and computeDirectRescueRoute (1652-1805); differences are limited to hazard check inputs (winningTarget + nearest vs target only) and target noun ('trail'/'potecă' vs 'SOS')"
wrong_part: ""
reason: "computeOffTrailReroute and computeDirectRescueRoute duplicate ~150 lines of slope-threshold computation, Tobler ETA integration, initial bearing calculation, and localized instruction/advice formatting."
verified_removable_lines: 115
```
