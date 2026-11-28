# Wave L Audit — F-WEB (`web/src/**`)

Scope: `web/src/**` (excluding `web/src/lib/vendor/**`).  
Total findings: **26** (9 `high`, 7 `medium`, 8 `low`, 2 `info`).

---

```yaml
id: WEB-01
lens: L3
title: "God-file split seam for navigate/+page.svelte (3116 lines)"
where:
  - "web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:141-170"
  - "web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:508-551"
  - "web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:668-1240"
  - "web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1242-2163"
quote: |
  function ensureBaseNavSourcesAndLayers() {
      if (!map || !isStyleReady()) return;
      try {
          if (!map.getSource(SRC_ROUTE)) {
              map.addSource(SRC_ROUTE, {
                  type: "geojson",
                  data: buildFullRouteGeoJson(),
                  lineMetrics: true,
              });
  ...
  function handleGpsFix(raw: NavFixInput) {
      if (!Number.isFinite(raw.lat) || !Number.isFinite(raw.lon)) return;
proof:
  - cmd: "wc -l web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte"
    out: "3116 web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte"
checked: "Read script structure, helper functions, GPS/live/map handlers, onMount/onDestroy, and template markup across lines 1-3116."
cost: "Single 3116-line Svelte component mixes MapLibre source/layer management, reroute orchestration, live SOS/group/report networking, session storage, GPS sensor fusion, and UI bindings, making isolated unit testing and safe edits slow and error-prone."
fix: |
  Extract five cohesive modules and keep only reactive page state, lifecycle wiring, and markup (~600 lines) in +page.svelte:
  1. web/src/lib/navigation/nav_session_persistence.ts (lines 141-148, 508-551): PersistedNavSession load/save/clear helpers.
  2. web/src/lib/navigation/nav_map_layers.ts (lines 149-170, 668-1091): GeoJSON source/layer setup, progress line-gradient, off-trail/access/rescue/GSM-LOS layer sync, and start/end markers.
  3. web/src/lib/navigation/nav_reroute_controller.ts (lines 1093-1240): gatherCorridorObstacles and local/hybrid off-trail reroute sequencing.
  4. web/src/lib/live/nav_live_coordinator.ts (lines 1242-1711, 2477-2538): live summary, heartbeat, reports, SOS trigger/resolve/respond, rescue route computation, group session actions, and SSE stream callbacks.
  5. web/src/lib/navigation/nav_gps_pipeline.ts (lines 1738-2163): runCoastingTick, handleGpsFix, and handleReverseDirection state transitions.
effort: L
severity: high
confidence: verified
uncommitted: yes
```

```yaml
id: WEB-02
lens: L3
title: "God-file split seam for trail/edit/[id]/+page.svelte (2720 lines)"
where:
  - "web/src/routes/trail/edit/[id]/+page.svelte:204-270"
  - "web/src/routes/trail/edit/[id]/+page.svelte:615-863"
  - "web/src/routes/trail/edit/[id]/+page.svelte:938-1654"
  - "web/src/routes/trail/edit/[id]/+page.svelte:1713-2213"
quote: |
  async function recalculateRouteFromAnchors(fromIndex: number, toIndex: number) {
      const anchors = valhallaStore.anchors;
      const N = anchors.length;
  ...
  async function cloneDuplicateLegacyPhotos(
      target: Trail,
  ): Promise<DuplicateLegacyPhotoClones> {
proof:
  - cmd: "wc -l web/src/routes/trail/edit/[id]/+page.svelte"
    out: "2720 web/src/routes/trail/edit/[id]/+page.svelte"
checked: "Read script sections, Felte/Zod form schemas, anchor/Valhalla editing, crop preview, waypoint EXIF clustering, and duplicate photo cloning across lines 1-2720."
cost: "Five unrelated workflows (Zod client schemas, Valhalla anchor routing, GPX crop preview, EXIF waypoint clustering/merging, and legacy photo cloning) share 2720 lines with implicit closure access to $formData and map refs."
fix: |
  Extract five focused modules and leave Felte form bindings, page layout, and modals (~650 lines) in +page.svelte:
  1. web/src/lib/trail_edit/trail_edit_schemas.ts (lines 204-270): PhotoCloneSourceSchema, ClientSummitLogCreateSchema, ClientWaypointCreateSchema, ClientTrailCreateSchema.
  2. web/src/lib/trail_edit/waypoint_merge_controller.ts (lines 615-863, 1997-2181): waypoint CRUD, marker drag, EXIF GPS extraction, /api/v1/waypoint/cluster calls, and merge modal state.
  3. web/src/lib/trail_edit/route_drawing_controller.ts (lines 938-1508, 2183-2213): Valhalla anchor markers, drag/split/recalculate, undo/redo, reverse, reset/replace, and elevation recalc.
  4. web/src/lib/trail_edit/route_crop_controller.ts (lines 1520-1654): crop marker visibility, range interpolation, preview totals, and confirmCrop.
  5. web/src/lib/trail_edit/duplicate_photo_cloner.ts (lines 1713-1921): prepareDuplicateLegacyPhotos and File cloning helpers.
effort: L
severity: high
confidence: verified
uncommitted: yes
```

```yaml
id: WEB-03
lens: L3
title: "God-file split seam for web/src/lib/live/live_client.ts (1854 lines)"
where:
  - "web/src/lib/live/live_client.ts:1-268"
  - "web/src/lib/live/live_client.ts:270-614"
  - "web/src/lib/live/live_client.ts:616-1080"
  - "web/src/lib/live/live_client.ts:1115-1854"
quote: |
  export async function subscribeWebPushIfSupported(
  ...
  export function connectLiveStream(params: {
proof:
  - cmd: "wc -l web/src/lib/live/live_client.ts"
    out: "1854 web/src/lib/live/live_client.ts"
checked: "Read all sections of web/src/lib/live/live_client.ts (lines 1-1854) and checked external callers via git grep."
cost: "One 1854-line file mixes wire DTOs, category metadata, device-token/localStorage state, fetch transport, presence/reports/SOS REST calls, Web Push/WebAudio, group sessions, and EventSource SSE reconnection, pulling Web Push and WebAudio into non-push callers."
fix: |
  Split into six modules with live_client.ts temporarily re-exporting public symbols for backward compatibility:
  1. web/src/lib/live/live_types.ts (lines 1-268): DTO interfaces, GROUP_CODE_RE, REPORT_CATEGORIES, SOS_REASON_META, getReportCategoryMeta.
  2. web/src/lib/live/live_wire.ts (lines 270-450, 578-614): module wire state, device token, voted-report storage, liveJsonFetch/liveJsonFetchWithStatus, time/visibility helpers.
  3. web/src/lib/live/live_reports_sos.ts (lines 452-576, 616-929, 1082-1113): DTO normalizers, sendHeartbeat, clearHeartbeat, fetchTrailLiveSummary, createReport, voteReport, triggerSos, updateSos, respondToSos.
  4. web/src/lib/live/live_web_push.ts (lines 931-1080): urlBase64ToUint8Array, subscribeWebPushIfSupported, playSosTone.
  5. web/src/lib/live/live_groups.ts (lines 1115-1569): group DTO normalizers, saved session storage, create/fetch/join/ping/leave group APIs, member list helpers.
  6. web/src/lib/live/live_stream.ts (lines 1571-1854): connectLiveStream SSE client and backoff loop.
effort: M
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: WEB-04
lens: L3
title: "God-file split seam for web/src/lib/navigation/off_trail_router.ts (1823 lines)"
where:
  - "web/src/lib/navigation/off_trail_router.ts:61-378"
  - "web/src/lib/navigation/off_trail_router.ts:380-569"
  - "web/src/lib/navigation/off_trail_router.ts:571-767"
  - "web/src/lib/navigation/off_trail_router.ts:774-1823"
quote: |
  export function computeOffTrailReroute(params: {
  ...
  export function computeDirectRescueRoute(params: {
proof:
  - cmd: "wc -l web/src/lib/navigation/off_trail_router.ts"
    out: "1823 web/src/lib/navigation/off_trail_router.ts"
checked: "Read all sections of web/src/lib/navigation/off_trail_router.ts (lines 1-1823)."
cost: "1823 lines combine a binary heap, 2D obstacle polygon intersection geometry, DEM/Tobler cost evaluation, Chaikin path smoothing, multi-target off-trail A*, curved connector routing, and single-target direct SOS rescue routing (including ~150 duplicated metric lines)."
fix: |
  Split into five modules (re-exporting public APIs from off_trail_router.ts or navigation/index.ts):
  1. web/src/lib/navigation/off_trail_geometry.ts (lines 61-378): MinHeap, buildLocalPolygons, buildLocalCorridors, pointInPolyXY, distSqPointToSegmentXY, isPointBlockedXY, segmentsIntersectXY, segmentHitsObstaclesXY.
  2. web/src/lib/navigation/off_trail_terrain_cost.ts (lines 380-569): rasterizePreferredCorridors, precomputeCumTrailSeconds, interpolateArrayAtDistance, createElevationSampler, evaluateEdgeCost, segmentMaxSlopeRatio.
  3. web/src/lib/navigation/off_trail_smoothing.ts (lines 571-767): subdivideCornersForChaikin, smoothOffTrailPath.
  4. web/src/lib/navigation/off_trail_metrics.ts (deduplicating lines 1157-1319 and 1652-1805): shared post-smoothing slope/Tobler/bearing/instruction finalizer.
  5. web/src/lib/navigation/direct_rescue_router.ts (lines 1393-1823): DirectRescueRouteResult and computeDirectRescueRoute.
  Keep computeOffTrailReroute and computeLocalCurvedConnector in off_trail_router.ts.
effort: M
severity: medium
confidence: verified
uncommitted: no
```

```yaml
id: WEB-05
lens: L5
title: "Double r.json() call in trails_index crashes with Body-already-read TypeError on HTTP errors"
where:
  - "web/src/lib/stores/trail_store.ts:32-38"
quote: |
  const response: ListResult<Trail> = await r.json()

  if (!r.ok) {
      const response = await r.json();
      throw new APIError(r.status, response.message, response.detail)
  }
proof:
  - cmd: "git grep -n --untracked -w 'trails_index' -- web/src"
    out: |
      web/src/lib/stores/trail_store.ts:24:export async function trails_index(...)
      web/src/routes/settings/export/+page.svelte:9:    import { fetchGPX, trails_index, trails_upload } from "#lib/stores/trail_store.ts";
      web/src/routes/settings/export/+page.svelte:71:            const trails = await trails_index(-1);
checked: "Read web/src/lib/stores/trail_store.ts:24-41 and scanned all stores for double .json() calls."
cost: "When /api/v1/trail returns any 4xx/5xx status during export, line 32 consumes the Response body stream before line 34 checks !r.ok, so line 35 throws TypeError ('Body has already been read') instead of a structured APIError."
fix: "Replace lines 32-39 in trails_index with `await ensureOk(r); const response: ListResult<Trail> = await r.json(); return response.items;`."
effort: S
severity: high
confidence: verified
uncommitted: yes
```

```yaml
id: WEB-06
lens: L4
title: "Per-fix querySourceFeatures scans run in navigate/+page.svelte before the 15m move gate"
where:
  - "web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1135-1143"
  - "web/src/lib/navigation/hybrid_rejoin_router.ts:138-197"
quote: |
  const { obstacles, preferredPaths } = gatherCorridorObstacles(fix.lat, fix.lon, matched);

  const shouldRunLocal =
      force ||
      !reroute ||
      !lastReroutePos ||
      haversineMeters(lastReroutePos.lat, lastReroutePos.lon, fix.lat, fix.lon) >= 15;
  if (!shouldRunLocal) return;
proof:
  - cmd: "git grep -n --untracked 'gatherCorridorObstacles' -- web/src"
    out: |
      web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1093:    function gatherCorridorObstacles(userLat: number, userLon: number, matched: NavMatchResult) {
      web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1135:        const { obstacles, preferredPaths } = gatherCorridorObstacles(fix.lat, fix.lon, matched);
checked: "Read recomputeRerouteForFix in navigate/+page.svelte:1111-1160 and extractMapLibreObstacles in hybrid_rejoin_router.ts:112-203."
cost: "Every GPS fix while off-trail (even stationary or moving < 15m) calls gatherCorridorObstacles(), which executes three unfiltered map.querySourceFeatures('openmaptiles', { sourceLayer }) queries ('building', 'water', 'transportation') and builds polygon sets only to immediately discard them at line 1142."
fix: "Move the shouldRunLocal check above gatherCorridorObstacles() so vector tile feature extraction only runs when a local reroute will actually execute."
effort: S
severity: high
confidence: verified
uncommitted: yes
```

```yaml
id: WEB-07
lens: L4
title: "live_elevation_sheet.svelte runs O(S*N) Salvamont scan and full canvas redraw on every GPS fix"
where:
  - "web/src/lib/components/navigation/live_elevation_sheet.svelte:354-369"
  - "web/src/lib/components/navigation/live_elevation_sheet.svelte:414-431"
  - "web/src/lib/components/navigation/live_elevation_sheet.svelte:707-725"
quote: |
  $effect(() => {
      // Track reactive inputs explicitly
      const canvas = canvasEl;
      ...
      const alongM = rescueActive ? 0 : alongTrackMeters;
  ...
      if (!rescueActive && pts.length >= 2) {
          const salvamontPts = getSalvamontDataset().points;
          for (const sp of salvamontPts) {
              ...
              for (let i = 0; i < pts.length; i++) {
                  const dy = (pts[i].lat - sp.lat) * 111132;
proof:
  - cmd: "python3 -c 'import json; d=json.load(open(\"web/src/lib/data/salvamont_ro.json\")); print(len(d[\"points\"]))'"
    out: "108"
checked: "Read live_elevation_sheet.svelte:354-849 and inspected web/src/lib/data/salvamont_ro.json."
cost: "Because alongTrackMeters updates on every GPS fix and 1Hz coasting tick, the canvas $effect re-runs at >=1Hz and performs 108 * pts.length equirectangular distance comparisons for Salvamont points (over 1,000,000 iterations per fix on a 10,000-point trail), plus full min/max scans, two sliceWindow passes, and full Path2D stroke redraws."
fix: "Precompute Salvamont along-track projections in a $derived keyed only on (points, isRescueMode), binary-search sliceWindow using sorted distanceM, and separate static profile rendering from the position dot or throttle redraws to >=1px movement."
effort: M
severity: high
confidence: verified
uncommitted: no
```

```yaml
id: WEB-08
lens: L4
title: "Unbounded breadcrumbCoords array and full GeoJSON setData on every 5m step in navigate/+page.svelte"
where:
  - "web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1016-1037"
  - "web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1889-1897"
quote: |
  if (!paused) {
      const lastBc = breadcrumbCoords[breadcrumbCoords.length - 1];
      if (
          !lastBc ||
          haversineMeters(lastBc[1], lastBc[0], effLat, effLon) >= 5
      ) {
          breadcrumbCoords.push([effLon, effLat]);
      }
  }
  ...
  (map.getSource(SRC_BREADCRUMB) as M.GeoJSONSource | undefined)?.setData(
      breadcrumbData,
  );
proof:
  - cmd: "git grep -n --untracked 'breadcrumbCoords' -- web/src/routes/map/trail"
    out: |
      web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:381:    let breadcrumbCoords: [number, number][] = [];
      web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1016:            if (breadcrumbCoords.length !== lastSyncedBreadcrumbLen) {
      web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1019:                    breadcrumbCoords.length >= 2
      web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1028:                                          coordinates: breadcrumbCoords,
      web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1890:            const lastBc = breadcrumbCoords[breadcrumbCoords.length - 1];
      web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1895:                breadcrumbCoords.push([effLon, effLat]);
checked: "Read syncNavGeoJson (1003-1069) and handleGpsFix (1889-1897) in navigate/+page.svelte."
cost: "On a long hike (e.g., 30-50 km = 6,000-10,000 points at 5m spacing), every new 5m sample re-serializes and re-tessellates the entire O(n) GeoJSON LineString on the MapLibre worker via setData()."
fix: "Thin older breadcrumb segments with Douglas-Peucker / angular tolerance once breadcrumbCoords exceeds a cap (e.g., 500 points) or split completed chunks into frozen GeoJSON features and only call setData() on the active tail."
effort: M
severity: high
confidence: verified
uncommitted: yes
```

```yaml
id: WEB-09
lens: L5
title: "SSR cross-request store leaks in list_store, category_preference_store, and subcategory_preference_store"
where:
  - "web/src/lib/stores/list_store.ts:12-14"
  - "web/src/lib/stores/list_store.ts:109"
  - "web/src/lib/stores/category_preference_store.ts:20-21"
  - "web/src/lib/stores/subcategory_preference_store.ts:19-20"
quote: |
  let lists: List[] = []
  let listSearchRevision = 0;
  export const list: Writable<List | null> = writable(null)
  ...
  list.set(response);
  ---
  const response = (await r.json()) as UserCategoryPreference[];
  categoryPreferences.set(response);
proof:
  - cmd: "git grep -n --untracked 'category_preferences_index\\|subcategory_preferences_index\\|lists_show' -- web/src/routes"
    out: |
      web/src/routes/lists/[[handle]]/[[id]]/+page.ts:3:import { lists_search_filter, lists_show } from "#lib/stores/list_store.ts";
      web/src/routes/profile/[handle]/trails/+page.ts:4:import { subcategory_preferences_index } from "#lib/stores/subcategory_preference_store.ts";
      web/src/routes/settings/categories/+page.ts:2:import { category_preferences_index } from "#lib/stores/category_preference_store.ts";
      web/src/routes/settings/profile/+page.ts:2:import { category_preferences_index } from "#lib/stores/category_preference_store.ts";
      web/src/routes/trail/edit/[id]/+page.ts:9:import { category_preferences_index } from "#lib/stores/category_preference_store.ts";
checked: "Read list_store.ts, category_preference_store.ts, subcategory_preference_store.ts, trail_store.ts:386, and their universal +page.ts callers."
cost: "Universal +page.ts load() functions run on the Node SSR server; unlike trail_store.ts:386 (which guards trail.set(response) with if (browser)), these stores unconditionally write user-specific preferences and private/shared lists into module-level singletons across concurrent requests."
fix: "Guard store .set() writes and module cache updates with if (browser) in list_store.ts, category_preference_store.ts, and subcategory_preference_store.ts, relying on SvelteKit load() return data for SSR."
effort: S
severity: high
confidence: verified
uncommitted: no
```

```yaml
id: WEB-10
lens: L4
title: "Non-type maplibre-gl value imports in stores, models, and non-map components pull ~1MB runtime"
where:
  - "web/src/lib/stores/trail_store.ts:13"
  - "web/src/lib/models/valhalla.ts:1"
  - "web/src/lib/models/waypoint.ts:2"
  - "web/src/lib/components/trail/trail_info_panel.svelte:41"
  - "web/src/lib/components/summit_log/summit_log_table.svelte:10"
  - "web/src/routes/lists/[[handle]]/[[id]]/+page.svelte:23"
  - "web/src/routes/map/+page.svelte:30"
quote: |
  // trail_store.ts:13 (only used for M.LngLat types at lines 197-198)
  import * as M from "maplibre-gl";
  // valhalla.ts:1 (only used for marker?: M.Marker at line 142)
  import * as M from "maplibre-gl";
  // waypoint.ts:2 (only used for M.Marker at lines 12, 20)
  import * as M from "maplibre-gl";
  // trail_info_panel.svelte:41 (only used for M.Marker at lines 85, 193-203)
  import * as M from "maplibre-gl";
  // routes/map/+page.svelte:30 (only used for new LngLat(...) plain {lat, lng} objects)
  import { LngLat } from "maplibre-gl";
proof:
  - cmd: "git grep -n --untracked 'import.*\\* as M from \"maplibre-gl\"' -- web/src/lib/stores web/src/lib/models web/src/lib/components/trail/trail_info_panel.svelte web/src/lib/components/summit_log/summit_log_table.svelte web/src/routes/lists"
    out: |
      web/src/lib/stores/trail_store.ts:13:import * as M from "maplibre-gl";
      web/src/lib/models/valhalla.ts:1:import * as M from "maplibre-gl";
      web/src/lib/models/waypoint.ts:2:import * as M from "maplibre-gl";
      web/src/lib/components/trail/trail_info_panel.svelte:41:import * as M from "maplibre-gl";
      web/src/lib/components/summit_log/summit_log_table.svelte:10:import * as M from "maplibre-gl";
      web/src/routes/lists/[[handle]]/[[id]]/+page.svelte:23:    import * as M from "maplibre-gl";
checked: "Inspected every M.* reference in all 6 files plus LngLat in routes/map/+page.svelte."
cost: "Because trail_store.ts is imported on the home page (/), /trails, /trail/view, and SSR routes, a value import of maplibre-gl prevents tree-shaking/code-splitting of the ~1 MB WebGL map runtime from non-map routes and SSR chunks."
fix: "Change `import * as M from \"maplibre-gl\"` to `import type * as M from \"maplibre-gl\"` in all 6 files, accept structural `{ lat: number; lng: number }` in trails_search_map_data, and pass plain `{ lng, lat }` objects in routes/map/+page.svelte:320-321."
effort: S
severity: high
confidence: verified
uncommitted: yes
```

```yaml
id: WEB-11
lens: L4
title: "waypoint_schema.ts imports 1390-entry icons array from icon_util.ts instead of isSafeFontAwesomeSlug"
where:
  - "web/src/lib/models/api/waypoint_schema.ts:3"
  - "web/src/lib/models/api/waypoint_schema.ts:12"
  - "web/src/lib/models/api/waypoint_schema.ts:24"
quote: |
  import { icons } from "#lib/util/icon_util.ts";
  ...
  icon: z.enum(icons).optional(),
  ...
  icon: z.enum(icons).default("circle").optional(),
proof:
  - cmd: "wc -l web/src/lib/util/icon_util.ts && git grep -n --untracked -w 'waypoint_schema' -- web/src"
    out: |
      1397 web/src/lib/util/icon_util.ts
      web/src/lib/components/waypoint/waypoint_modal.svelte:4:    import { WaypointCreateSchema } from "#lib/models/api/waypoint_schema.ts";
      web/src/routes/api/v1/waypoint/+server.ts:1:import { WaypointCreateSchema } from '#lib/models/api/waypoint_schema.ts';
      web/src/routes/api/v1/waypoint/[id]/+server.ts:1:import { WaypointUpdateSchema } from "#lib/models/api/waypoint_schema.ts";
      web/src/routes/trail/edit/[id]/+page.svelte:20:    import { WaypointCreateSchema } from "#lib/models/api/waypoint_schema.ts";
checked: "Read waypoint_schema.ts, icon_util.ts, location_icon_util.ts, and bundle_split_guards.test.ts."
cost: "Every route or API endpoint importing WaypointCreateSchema or WaypointUpdateSchema bundles and initializes a 1,390-entry Zod enum from icon_util.ts, despite maplibre_util.ts and gpx_util.ts already migrating to isSafeFontAwesomeSlug (guarded by bundle_split_guards.test.ts)."
fix: "Validate icon in waypoint_schema.ts with `z.string().refine(isSafeFontAwesomeSlug)` (plus `import type { icons }` if needed for typing) and keep the full icon list lazy-loaded only inside waypoint_modal.svelte's picker."
effort: S
severity: high
confidence: verified
uncommitted: no
```

```yaml
id: WEB-12
lens: L4
title: "Sequential independent await waterfalls in SvelteKit load(), hooks.server.ts, and list_store.ts"
where:
  - "web/src/routes/+page.ts:10-15"
  - "web/src/routes/trail/edit/[id]/+page.ts:26-30"
  - "web/src/routes/profile/[handle]/trails/+page.ts:41-44"
  - "web/src/routes/settings/profile/+page.ts:6-7"
  - "web/src/hooks.server.ts:248-259"
  - "web/src/hooks.server.ts:526-527"
  - "web/src/lib/stores/list_store.ts:104-107"
quote: |
  // routes/+page.ts:10-15
  await categories_index(fetch)
  await subcategories_index(fetch)
  const feed = await feed_index(1, 10, fetch);
  const trails: Trail[] = await trails_recommend(4, fetch)
  // hooks.server.ts:526-527
  settings = await pb.collection('settings').getFirstListItem<Settings>(`user="${pb.authStore.record.id}"`, { requestKey: null, signal })
  const actor = await pb.collection("activitypub_actors").getFirstListItem<Actor>(`is_local=1&&user='${pb.authStore.record.id}'`, { requestKey: null, signal })
  // list_store.ts:104-107
  for (const trail of response.expand?.trails ?? []) {
      const gpxData: string = await fetchGPX(trail, f);
      trail.expand.gpx_data = gpxData;
  }
proof:
  - cmd: "git grep -n --untracked 'await categories_index\\|await subcategories_index' -- web/src/routes"
    out: |
      web/src/routes/+page.ts:10:        await categories_index(fetch)
      web/src/routes/+page.ts:11:        await subcategories_index(fetch)
      web/src/routes/profile/[handle]/trails/+page.ts:41:        await categories_index(fetch)
      web/src/routes/profile/[handle]/trails/+page.ts:42:        await subcategories_index(fetch)
      web/src/routes/settings/categories/+page.ts:19:        categories_index(fetch),
      web/src/routes/settings/categories/+page.ts:21:        subcategories_index(fetch),
      web/src/routes/settings/profile/+page.ts:6:    const categories = await categories_index(fetch);
      web/src/routes/trail/edit/[id]/+page.ts:26:    const categories = await categories_index(fetch)
      web/src/routes/trail/edit/[id]/+page.ts:28:    await subcategories_index(fetch)
checked: "Read +page.ts files, hooks.server.ts:248-259 & 526-527, and list_store.ts:104-107."
cost: "Independent network fetches run serially (2-5 RTTs per navigation and 2 sequential PocketBase queries on every auth cache miss in hooks.server.ts; plus N sequential GPX downloads in lists_show)."
fix: "Batch independent fetches with Promise.all([...]) in +page.ts, hooks.server.ts, and list_store.ts (lists_show)."
effort: S
severity: medium
confidence: verified
uncommitted: no
```

```yaml
id: WEB-13
lens: L2
title: "23 store/API modules duplicate manual !r.ok json() parsing instead of ensureOk() in api_util.ts"
where:
  - "web/src/lib/util/api_util.ts:23-60"
  - "web/src/lib/stores/trail_store.ts:50-53"
  - "web/src/lib/stores/list_store.ts:32-35"
  - "web/src/lib/stores/search_store.ts:96-99"
  - "web/src/lib/stores/trail_merge_api.ts:44-47"
  - "web/src/lib/stores/valhalla_store.svelte.ts:103-106"
quote: |
  // api_util.ts:55-60
  export async function ensureOk(response: Response): Promise<Response> {
      if (!response.ok) {
          throw await apiErrorFromResponse(response);
      }
      return response;
  }
  // trail_merge_api.ts:44-47 (repeated across 23 store/API modules)
  if (!response.ok) {
      const error = await response.json();
      throw new APIError(response.status, error.message, error.detail);
  }
proof:
  - cmd: "git grep -c --untracked 'if (!.*\\.ok)' -- web/src/lib/stores/"
    out: "21 files (75 occurrences) manually check !r.ok; only 3 stores (api_token_store, settings_store, user_store) use ensureOk()."
checked: "Scanned all files in web/src/lib/stores/ for ensureOk vs manual !r.ok checks."
cost: "75 duplicated error-handling blocks across 21 store files bypass apiErrorFromResponse()'s try/catch guard, crashing with JSON SyntaxError whenever a proxy or edge returns an HTML/empty 413/502/504 error body."
fix: "Replace manual `if (!r.ok) { const ... = await r.json(); throw new APIError(...); }` blocks in stores with `await ensureOk(r)` from api_util.ts."
effort: M
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: WEB-14
lens: L2
title: "Six duplicated Haversine (6371) and bearing/cardinal implementations instead of geo_math.ts"
where:
  - "web/src/lib/navigation/geo_math.ts:6-54"
  - "web/src/lib/emergency/gsm_viewshed.ts:72-93"
  - "web/src/lib/emergency/rescue_coordinates.ts:89-111"
  - "web/src/lib/live/exif_photo_verifier.ts:14-24"
  - "web/src/lib/live/report_markers.ts:436-446"
  - "web/src/lib/models/gpx/utils.ts:32-53"
  - "web/src/lib/navigation/off_trail_router.ts:21-22"
quote: |
  // gsm_viewshed.ts:72-79 & rescue_coordinates.ts:89-97 (identical copies)
  function haversineM(lat1: number, lon1: number, lat2: number, lon2: number): number {
      const R = 6_371_000.0;
      const dLat = toRad(lat2 - lat1);
      ...
      return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)));
  }
  // models/gpx/utils.ts:43-52 (misleading km comment, returns meters)
  const R = 6371; // Radius of the Earth in km
  ...
  const distance = R * c * 1000; // Distance in km
proof:
  - cmd: "python3 -c 'import os,re; [print(f\"{p}:{i}: {l.strip()}\") for r,_,fs in os.walk(\"web/src\") if \"vendor\" not in r for fn in sorted(fs) if fn.endswith((\".ts\",\".svelte\")) for p in [os.path.join(r,fn)] for i,l in enumerate(open(p),1) if re.search(r\"atan2\\s*\\(\\s*Math\\.sqrt\",l)]'"
    out: |
      web/src/lib/navigation/geo_math.ts:52: const c = 2 * Math.atan2(Math.sqrt(clampedA), Math.sqrt(1 - clampedA));
      web/src/lib/emergency/gsm_viewshed.ts:78: return 2 * R_EARTH_M * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)));
      web/src/lib/emergency/rescue_coordinates.ts:96: return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)));
      web/src/lib/models/gpx/utils.ts:50: const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
      web/src/lib/live/exif_photo_verifier.ts:23: return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)));
      web/src/lib/live/report_markers.ts:445: return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)));
checked: "Read geo_math.ts, gsm_viewshed.ts, rescue_coordinates.ts, exif_photo_verifier.ts, report_markers.ts, models/gpx/utils.ts, and off_trail_router.ts."
cost: "Six separate Haversine copies (plus three copies of bearing/cardinal8Ro in geo_math, gsm_viewshed, and rescue_coordinates) omit NaN/clamp guards inconsistently and fix a misleading 'Distance in km' comment in models/gpx/utils.ts."
fix: "Import haversineMeters, bearingDegrees, cardinalDirection, and EARTH_RADIUS_M from web/src/lib/navigation/geo_math.ts (or extract a pure-math geo primitive file with zero GPX imports so models/gpx/utils.ts can share it without circular deps)."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: WEB-15
lens: L2
title: "150-line post-smoothing metrics, Tobler ETA, bearing, and instruction builder duplicated in off_trail_router.ts"
where:
  - "web/src/lib/navigation/off_trail_router.ts:1157-1319"
  - "web/src/lib/navigation/off_trail_router.ts:1652-1805"
quote: |
  // computeOffTrailReroute (1193-1244) vs computeDirectRescueRoute (1691-1740)
  for (let i = 0; i < smoothedCoords.length; i++) {
      const c = smoothedCoords[i];
      if (i > 0) {
          const prev = smoothedCoords[i - 1];
          const d = haversineMeters(prev.lat, prev.lon, c.lat, c.lon);
          cumDist += d;
          ...
          const v = toblerHikingSpeedKmh(s, false);
          estimatedSeconds += d > 0 ? d / ((0.6 * v) / 3.6) : 0;
      }
proof:
  - cmd: "git grep -n --untracked 'safeSmoothThreshold' -- web/src/lib/navigation/off_trail_router.ts"
    out: |
      web/src/lib/navigation/off_trail_router.ts:1169:	const safeSmoothThreshold =
      web/src/lib/navigation/off_trail_router.ts:1664:	const safeSmoothThreshold =
checked: "Read lines 1157-1338 and 1652-1823 of web/src/lib/navigation/off_trail_router.ts."
cost: "Both computeOffTrailReroute and computeDirectRescueRoute duplicate rawMaxAbsSlope scanning, safeSmoothThreshold clamping, OutPoint array construction, Tobler ETA integration, 35m lookahead bearing, and bilingual slopeAdvice formatting; changes to one risk silent divergence in the other."
fix: "Extract a shared finalizeOffTrailMetrics helper (taking smoothedCoords, eles, evalEle, origin, directMaxSlope, isRo, targetNoun) used by both functions."
effort: S
severity: medium
confidence: verified
uncommitted: no
```

```yaml
id: WEB-16
lens: L2
title: "gsm_viewshed.ts duplicates Tobler speed formula with diverged floor (0.8 vs 0.7 km/h)"
where:
  - "web/src/lib/emergency/gsm_viewshed.ts:115-120"
  - "web/src/lib/navigation/eta_calculator.ts:18-26"
quote: |
  // gsm_viewshed.ts:115-120
  function toblerSeconds(distM: number, deltaEleM: number): number {
      if (distM <= 1) return 0;
      const slope = deltaEleM / distM;
      const speedKmh = Math.max(0.8, 6.0 * Math.exp(-3.5 * Math.abs(slope + 0.05)));
      return distM / (speedKmh / 3.6);
  }
  // eta_calculator.ts:24-25
  const raw = 6 * Math.exp(-3.5 * Math.abs(s + 0.05));
  return Math.min(7.5, Math.max(0.7, raw));
proof:
  - cmd: "git grep -n --untracked 'Math.exp(-3.5' -- web/src"
    out: |
      web/src/lib/emergency/gsm_viewshed.ts:118:	const speedKmh = Math.max(0.8, 6.0 * Math.exp(-3.5 * Math.abs(slope + 0.05)));
      web/src/lib/navigation/eta_calculator.ts:24:	const raw = 6 * Math.exp(-3.5 * Math.abs(s + 0.05));
checked: "Read gsm_viewshed.ts:115-120 and eta_calculator.ts:18-26."
cost: "Steep-slope signal-spot walking time estimates in gsm_viewshed.ts diverge from navigation Tobler speed clamping (0.8 km/h min and no 7.5 km/h cap vs [0.7, 7.5] km/h in eta_calculator.ts)."
fix: "Import toblerHikingSpeedKmh from #lib/navigation/eta_calculator.ts in gsm_viewshed.ts."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: WEB-17
lens: L2
title: "Three duplicated O(N) nearest-track-point scans inside live_elevation_sheet.svelte"
where:
  - "web/src/lib/components/navigation/live_elevation_sheet.svelte:201-217"
  - "web/src/lib/components/navigation/live_elevation_sheet.svelte:243-263"
  - "web/src/lib/components/navigation/live_elevation_sheet.svelte:709-723"
quote: |
  const cosLat = Math.cos((report.lat * Math.PI) / 180);
  for (let i = 0; i < pts.length; i++) {
      const dy = (pts[i].lat - report.lat) * 111132;
      const dx = (pts[i].lon - report.lon) * 111132 * cosLat;
      const d2 = dx * dx + dy * dy;
      if (d2 < bestDistSq) {
          bestDistSq = d2;
          bestIdx = i;
      }
  }
proof:
  - cmd: "git grep -n --untracked '111132' -- web/src/lib/components/navigation/live_elevation_sheet.svelte"
    out: |
      web/src/lib/components/navigation/live_elevation_sheet.svelte:206:                const dy = (pts[i].lat - report.lat) * 111132;
      web/src/lib/components/navigation/live_elevation_sheet.svelte:207:                const dx = (pts[i].lon - report.lon) * 111132 * cosLat;
      web/src/lib/components/navigation/live_elevation_sheet.svelte:252:                const dy = (pts[i].lat - member.lat) * 111132;
      web/src/lib/components/navigation/live_elevation_sheet.svelte:253:                const dx = (pts[i].lon - member.lon) * 111132 * cosLat;
      web/src/lib/components/navigation/live_elevation_sheet.svelte:714:                    const dy = (pts[i].lat - sp.lat) * 111132;
      web/src/lib/components/navigation/live_elevation_sheet.svelte:715:                    const dx = (pts[i].lon - sp.lon) * 111132 * cosLat;
checked: "Read lines 184-265 and 707-725 of live_elevation_sheet.svelte."
cost: "Three nearly identical O(N) nearest-point scans (reports, group members, Salvamont bases) are maintained separately inside the same component."
fix: "Extract a single findNearestTrackDistanceM(lat, lon, pts, maxDistM = 300) helper and reuse it across all three callers."
effort: S
severity: low
confidence: verified
uncommitted: no
```

```yaml
id: WEB-18
lens: L2
title: "Valhalla proxy endpoints duplicate URL/guard/fetch boilerplate with inconsistent null checks"
where:
  - "web/src/routes/api/v1/valhalla/route/+server.ts:38-43"
  - "web/src/routes/api/v1/valhalla/height/+server.ts:39-44"
  - "web/src/routes/api/v1/valhalla/trace-route/+server.ts:80-84"
  - "web/src/routes/api/v1/valhalla/trace-attributes/+server.ts:75-79"
quote: |
  // height/+server.ts:39-44 (and route/+server.ts:38-43, trace-route/+server.ts:80-84)
  const valhallaUrl = getValhallaUrl();
  const heightUrl = valhallaUrl + '/height';
  const data = await event.request.json()
  if (!valhallaUrl) {
      return json({ message: "VALHALLA_URL not set" }, { status: 400 })
  }
proof:
  - cmd: "git grep -n --untracked 'VALHALLA_URL not set' -- web/src/routes/api/v1/valhalla"
    out: |
      web/src/routes/api/v1/valhalla/height/+server.ts:43:        return json({ message: "VALHALLA_URL not set" }, { status: 400 })
      web/src/routes/api/v1/valhalla/route/+server.ts:42:        return json({ message: "VALHALLA_URL not set" }, { status: 400 })
      web/src/routes/api/v1/valhalla/trace-attributes/+server.ts:77:      return json({ message: 'VALHALLA_URL not set' }, { status: 400 });
      web/src/routes/api/v1/valhalla/trace-route/+server.ts:83:      return json({ message: "VALHALLA_URL not set" }, { status: 400 });
checked: "Read route/+server.ts, height/+server.ts, trace-route/+server.ts, and trace-attributes/+server.ts."
cost: "Four endpoints duplicate Valhalla URL resolution, 400 VALHALLA_URL error handling, upstream fetch try/catch, and 502 error formatting, with three of them concatenating 'null/...' and parsing request JSON before checking !valhallaUrl."
fix: "Add a small postValhallaJson(event, path, body) helper in web/src/lib/server/valhalla.ts that checks getValhallaUrl() first and standardizes 400/502 handling."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: WEB-19
lens: L2
title: "Duplicated extractOuterRing and extractOuterRingForLine in hybrid_rejoin_router.ts"
where:
  - "web/src/lib/navigation/hybrid_rejoin_router.ts:98-106"
  - "web/src/lib/navigation/hybrid_rejoin_router.ts:205-213"
quote: |
  function extractOuterRing(rawRing: unknown): [number, number][] | null {
      if (!Array.isArray(rawRing) || rawRing.length < 3) return null;
      const out: [number, number][] = [];
      for (const pt of rawRing) {
          const pair = toCoordPair(pt);
          if (pair) out.push(pair);
      }
      return out.length >= 3 ? out : null;
  }
proof:
  - cmd: "git grep -n --untracked 'extractOuterRing' -- web/src/lib/navigation/hybrid_rejoin_router.ts"
    out: |
      web/src/lib/navigation/hybrid_rejoin_router.ts:98:function extractOuterRing(rawRing: unknown): [number, number][] | null {
      web/src/lib/navigation/hybrid_rejoin_router.ts:145:					pushRingIfInBbox(extractOuterRing(geom.coordinates[0]));
      web/src/lib/navigation/hybrid_rejoin_router.ts:149:							pushRingIfInBbox(extractOuterRing(poly[0]));
      web/src/lib/navigation/hybrid_rejoin_router.ts:162:		const coords = extractOuterRingForLine(rawLine);
      web/src/lib/navigation/hybrid_rejoin_router.ts:205:function extractOuterRingForLine(rawLine: unknown): [number, number][] | null {
checked: "Read lines 98-106 and 205-213 of hybrid_rejoin_router.ts."
cost: "Two identical coordinate-pair filtering loops differing only in minimum length (3 vs 2)."
fix: "Collapse into a single `extractCoordPairs(raw: unknown, minLen: number)` helper."
effort: S
severity: low
confidence: verified
uncommitted: no
```

```yaml
id: WEB-20
lens: L2
title: "Copy-paste double appendChild of icon element in maplibre_util.ts"
where:
  - "web/src/lib/util/maplibre_util.ts:108-126"
  - "web/src/lib/util/maplibre_util.ts:157-164"
quote: |
  const deleteButtonIcon = document.createElement("i")
  deleteButtonIcon.classList.add("fa", "fa-trash", "mr-2")
  deleteButton.appendChild(deleteButtonIcon)
  const deleteButtonText = document.createElement("span")
  deleteButtonText.textContent = get(_)("delete")
  deleteButton.appendChild(deleteButtonIcon)
  deleteButton.appendChild(deleteButtonText)
proof:
  - cmd: "git grep -n --untracked 'appendChild(' -- web/src/lib/util/maplibre_util.ts"
    out: "Lines 110 & 113, 121 & 124, 159 & 162 each append the same <i> node twice."
checked: "Read web/src/lib/util/maplibre_util.ts:105-166."
cost: "Redundant DOM re-parenting across three button builders (createAnchorMarker delete/loop and createEditTrailMapPopup)."
fix: "Remove the first redundant appendChild call in each of the three button builders (or extract a small makeIconButton helper)."
effort: S
severity: low
confidence: verified
uncommitted: no
```

```yaml
id: WEB-21
lens: L2
title: "Duplicated SHORT_REASON_RO map and formatCompactDistance helper in live UI"
where:
  - "web/src/lib/components/navigation/sos_modal_and_banner.svelte:89-94"
  - "web/src/lib/live/live_client.ts:256-268"
  - "web/src/lib/live/report_markers.ts:428-434"
  - "web/src/lib/util/format_util.ts:52-81"
quote: |
  // sos_modal_and_banner.svelte:89-94 (alongside imported SOS_REASON_META)
  const SHORT_REASON_RO: Record<SosReason, string> = {
      lost: "Rătăcit",
      injury: "Accidentare",
      exhaustion: "Epuizat",
      other: "Altul",
  };
  // report_markers.ts:428-434 (alongside formatDistance(..., { compact: true }))
  function formatCompactDistance(meters: number): string {
      const absM = Math.abs(Math.round(meters));
      if (absM >= 1000) {
          return `${(absM / 1000).toFixed(1)} km`;
      }
      return `${absM} m`;
  }
proof:
  - cmd: "git grep -n --untracked 'SHORT_REASON_RO\\|formatCompactDistance' -- web/src"
    out: |
      web/src/lib/components/navigation/sos_modal_and_banner.svelte:89:    const SHORT_REASON_RO: Record<SosReason, string> = {
      web/src/lib/live/report_markers.ts:428:function formatCompactDistance(meters: number): string {
checked: "Read sos_modal_and_banner.svelte:1-140, live_client.ts:256-268, report_markers.ts:425-435, and format_util.ts:52-81."
cost: "Maintains a second Romanian SOS reason label table in sos_modal_and_banner.svelte and a metric-only distance formatter in report_markers.ts that ignores user imperial unit preferences."
fix: "Add shortLabelRo to SOS_REASON_META (or read SOS_REASON_META) and replace formatCompactDistance with formatDistance(meters, { compact: true }) if page settings are available or keep unit-aware formatting shared."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: WEB-22
lens: L1
title: "Dead: Six unused Svelte components with zero references across the repository"
where:
  - "web/src/lib/components/profile/activity_card.svelte:1-135"
  - "web/src/lib/components/create_menu.svelte:1-105"
  - "web/src/lib/components/base/drawer.svelte:1-53"
  - "web/src/lib/components/empty_states/empty_state_waypoint.svelte:1-23"
  - "web/src/lib/components/base/file_input.svelte:1-35"
  - "web/src/lib/components/logo/logo_text_light.svelte:1-100"
quote: |
  // activity_card.svelte:32 (also has broken class `ounded-xl`)
  <div class="activity-card p-6 ounded-xl border border-input-border">
  // file_input.svelte:2-4 (still imports svelte/legacy createBubbler)
  import { createBubbler } from 'svelte/legacy';
proof:
  - cmd: "for sym in activity_card.svelte create_menu.svelte drawer.svelte empty_state_waypoint.svelte file_input.svelte logo_text_light.svelte; do echo \"=== $sym ===\"; git grep -n --untracked \"$sym\" -- web/; done"
    out: |
      === activity_card.svelte ===
      === create_menu.svelte ===
      === drawer.svelte ===
      === empty_state_waypoint.svelte ===
      === file_input.svelte ===
      === logo_text_light.svelte ===
checked: "Searched all files in web/ (including routes, tests, vendor) via git grep --untracked; 0 matches for all six filenames."
cost: "390+ lines of unreferenced Svelte components (including legacy Svelte-4 compatibility wrappers and typoed markup) add maintenance noise."
fix: "Delete these six unreferenced Svelte components."
effort: S
severity: low
confidence: verified
uncommitted: no
```

```yaml
id: WEB-23
lens: L1
title: "Test-only: footer.svelte and notification_dropdown.svelte are only imported by tests/fixtures"
where:
  - "web/src/lib/components/footer.svelte:1-45"
  - "web/src/lib/components/notification/notification_dropdown.svelte:1-200"
quote: |
  // account_i18n.test.ts:96
  "lib/components/footer.svelte",
  // dropdown-escape.spec.ts:8
  import Notifications from '#lib/components/notification/notification_dropdown.svelte';
proof:
  - cmd: "for sym in footer.svelte notification_dropdown.svelte; do echo \"=== $sym ===\"; git grep -n --untracked \"$sym\" -- web/; done"
    out: |
      === footer.svelte ===
      web/src/lib/i18n/account_i18n.test.ts:96:        "lib/components/footer.svelte",
      web/tests/playwright/components/map-page-fixture.ts:62:                    import Footer from ${JSON.stringify(resolve(root, 'src/lib/components/footer.svelte'))};
      === notification_dropdown.svelte ===
      web/tests/playwright/components/dropdown-escape.spec.ts:8:    import Notifications from '#lib/components/notification/notification_dropdown.svelte';
checked: "Searched all files in web/ via git grep --untracked. Neither component is mounted by any route or layout."
cost: "Both components are unmounted in production (likely replaced by nav_bar/account layouts), yet tests still assert their Escape/i18n behavior; dropdown-escape.spec.ts still tests Escape-key behavior on a component no user sees."
fix: "Verify whether footer.svelte and notification_dropdown.svelte were intentionally retired from +layout.svelte; if retired, remove the components and migrate/delete their obsolete test fixtures."
effort: S
severity: low
confidence: verified
uncommitted: no
```

```yaml
id: WEB-24
lens: L1
title: "Dead: Nine unused store exports and dead TrailTag class with zero external callers"
where:
  - "web/src/lib/stores/trail_store.ts:193"
  - "web/src/lib/stores/list_store.ts:15"
  - "web/src/lib/stores/follow_store.ts:60-70"
  - "web/src/lib/stores/plugin_instance_store.ts:133-148"
  - "web/src/lib/stores/settings_store.ts:5-12"
  - "web/src/lib/stores/settings_store.ts:32-41"
  - "web/src/lib/stores/settings_store.ts:55-63"
  - "web/src/lib/stores/trail_like_store.ts:5-28"
  - "web/src/lib/stores/trail_link_share_store.ts:45-55"
  - "web/src/lib/models/tag.ts:13-22"
quote: |
  // trail_store.ts:193 & list_store.ts:15
  export const editTrail: Writable<Trail> = writable(new Trail(""));
  export const listTrail: Writable<Trail | null> = writable(null);
  // tag.ts:13-22
  export class TrailTag {
      id?: string;
      tag: Tag;
      trail: Trail;
proof:
  - cmd: "for sym in editTrail listTrail follows_update plugin_oauth_revoke settings_show settings_create settings_delete trail_like_index trail_link_share_update TrailTag; do echo \"=== $sym ===\"; git grep -n --untracked -w \"$sym\" -- web/src; done"
    out: "Only the defining line in each file matched (0 external callers and 0 test callers across web/src)."
checked: "Verified each symbol with git grep -n --untracked -w across web/src."
cost: "Unused writable stores (allocating unused Trail objects on import) and uncalled CRUD wrappers inflate store modules and obscure active API surface."
fix: "Remove the 9 dead store exports and the unused TrailTag class."
effort: S
severity: low
confidence: verified
uncommitted: no
```

```yaml
id: WEB-25
lens: L1
title: "Unused export modifiers and 10 unused exported types in live_client.ts"
where:
  - "web/src/lib/live/live_client.ts:1-22"
  - "web/src/lib/live/live_client.ts:68-123"
  - "web/src/lib/live/live_client.ts:296-452"
  - "web/src/lib/live/live_client.ts:946"
  - "web/src/lib/live/live_client.ts:1115-1156"
  - "web/src/lib/live/live_client.ts:1571"
quote: |
  export function quantizeMeter1(value: number): number {
  ...
  export function generateRandomDeviceToken(): string {
  ...
  export function recordLocalReportVote(reportId: string, vote: ReportVoteType): void {
proof:
  - cmd: "for sym in quantizeMeter1 generateRandomDeviceToken recordLocalReportVote normalizeReportDto normalizeGroupMemberDto normalizeGroupSessionDto; do echo \"=== $sym ===\"; git grep -n --untracked -w \"$sym\" -- web/src; done"
    out: "All 6 functions are called only inside live_client.ts; 0 external or test callers."
checked: "Verified all 6 functions and 10 exported types across web/src via git grep --untracked."
cost: "Over-exported internal wire helpers and types inflate live_client.ts's public surface before splitting it."
fix: "Drop the `export` keyword from internal helpers (`quantizeMeter1`, `generateRandomDeviceToken`, `recordLocalReportVote`, `normalizeReportDto`, `normalizeGroupMemberDto`, `normalizeGroupSessionDto`) and unused intermediate types when splitting live_client.ts (WEB-03)."
effort: S
severity: info
confidence: verified
uncommitted: yes
```

```yaml
id: WEB-26
lens: L6
title: "Unconditional window.__wandererNavTest hook in navigate/+page.svelte and commented dead code in trail/edit"
where:
  - "web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:2654-2729"
  - "web/src/routes/trail/edit/[id]/+page.svelte:536-551"
quote: |
  // navigate/+page.svelte:2654-2658
  if (typeof window !== "undefined") {
      (window as unknown as Record<string, unknown>).__wandererNavTest = {
          getMap: () => map,
          pushFix: (fix: NavFixInput) => handleGpsFix(fix),
  // trail/edit/[id]/+page.svelte:536-539
  // const log = new SummitLog(parseResult.trail.date as string, {
  //     distance: $formData.distance,
proof:
  - cmd: "git grep -n --untracked '__wandererNavTest' -- web/"
    out: "Matched only in navigate/+page.svelte (2655, 2789) and E2E tests."
checked: "Read navigate/+page.svelte:2653-2730 and trail/edit/[id]/+page.svelte:536-551, 651, 862, 927."
cost: "Exposes internal navigation state mutators (pushFix, injectLiveState, injectGroupSession, getMap) on window in production builds, and leaves commented-out SummitLog creation blocks in trail/edit."
fix: "Delete the commented-out blocks in trail/edit/[id]/+page.svelte (lines 536-551, 651, 862, 927) and gate __wandererNavTest behind a build/test flag if E2E runs against dev/test builds."
effort: S
severity: info
confidence: verified
uncommitted: yes
```
