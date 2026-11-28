# Simplify audit: web (SvelteKit) and db (Go/PocketBase)

Date: 2026-11-26. Report only, no source edited. Baseline: commit 0ee76f54 plus uncommitted diff
(`git diff --stat 0ee76f54 -- web/src db`: 115 files in web/src, 18 in db; web +4943/-3580, db +2158/-164).
SOS code (db/routes/trail_live*.go, web/src/routes/api/v1/live/sos) is only flagged, never proposed for change.
Hours are rough, one developer, including tests.

## Measurements

| Metric | Value |
|---|---|
| Tailwind default-palette classes (gray/blue/emerald/amber/yellow/indigo/slate/zinc/neutral, 2-3 digit shades) | 338 uses; a further 111 for red/green/sky/rose/orange/teal/etc. |
| Hex literals (6 digit) outside web/src/css, excluding tests | top: report_markers.ts 29, live_elevation_sheet.svelte 25, navigate/+page.svelte 24, map_with_elevation_maplibre.svelte 21, salvamont-layer.ts 18, group_sheet.svelte 17, elevationprofile.ts 14 |
| Old navy #242734 | ~78 occurrences in 24 files (group_sheet 17, live_elevation_sheet 8, mobile_selected_trail_card 5, trail_salvamont_card 4, map/trail/[id]/+page 4, navigate/+page 3, trail_search_bar 3, map_with_elevation 3, report_markers 3, rest 1-2; 7 of those are tests) |
| FontAwesome | 107 files, 144 distinct `fa-*` icons; `@fortawesome/fontawesome-free` still imported in web/src/css/app.css:1-3 plus `lib/assets/fonts/fa-solid-900-normal.js` (PDF font). No new icon set exists in web yet. |
| Largest svelte files | navigate/+page.svelte 3097 lines, map_with_elevation_maplibre 1735, trail_info_panel 1328, live_elevation_sheet 1281, trail_dropdown 1115 |
| Go handlers over 500 lines | none. Biggest functions: CommunityReelsList 352 (community_feed.go), TrailLeaderboard 330, RelaySos 320 and CreateSos 290 (SOS, flag only). Largest non-test files: trail_live.go 2366 (SOS), trail_highlights.go 1267, account.go 1038, community_feed.go 988. |
| Migrations | 266 files; no unused private helper found (every non-init func is referenced twice or more). |

Top 20 files by palette-class count: install/+page 15, profile/[handle]/stats 11, unde/[token] 10, settings/account 8,
route_editor 8, settings/maintenance/similar-trails 7, trail_category_filter 7, lists/edit/[id] 6, trail_anchor_list 6,
upload_dialog 6, feed_card 6, settings/categories 5, trail_list_item 5, trail_environment_card 5, trail_card 5,
moderation_menu 5, trail/edit/[id] 4, maplibre_util.ts 4, trail_merge_modal 4, category_picker 4.

Map-page bundle (web/build, built Nov 26, brotli sizes): maplibre-gl chunk `chunks/ujQV5Ela.js` 1.13 MB raw / 250 KB br
(shared by map, trail, navigate nodes 17/19/20/41/44); worker 518 KB (separate file); `chunks/-XBAg4ky.js` 420 KB raw / 113 KB br
(tiptap/ProseMirror editor); map page node 19 only 138 KB / 37 KB br. `chunks/Dd1Z79mz.js` 1.35 MB is heic2any, lazy
(`import("heic2any")` in photo_picker.svelte and exif_photo_verifier.ts), fine. `nodes/20` 1.07 MB is the print route
(jsPDF + html2canvas + canvg), route-isolated, fine. Conclusion: the map page itself is not bloated; the cost is maplibre
(unavoidable) and an editor chunk to check is not pulled by the map route.

## Ranked list (impact x ease)

### 1. Google Places photos: no cache, no rate limit, no-store on a billable API (db). Impact high, ease high
- db/routes/trail_google_photos.go:68-93 (`List`) and :95-139 (`Media`); db/services/env/google_places_photos.go:174 (`FetchPlacePhotos`), :280 (`ResolvePhotoMediaURI`).
- Both routes are public (no auth), set `Cache-Control: no-store` (lines 76, 108, 136), and the service has no cache at all (grep for cache/ttl in the file returns nothing). Every page view of a trail calls Google Place Details; every thumbnail calls the Photos media endpoint then 302s. The only guards are place-id/name validation and a response-size limit. Cost and quota are directly exposed to anonymous traffic.
- Do: (a) in-memory TTL map per (trailID, placeID) for metadata, 6-24 h, reuse `cachedEntry` + `storeMemo` + `memoMaxEntries` from services/env/mountain_weather.go:280-286 (already used by street_preview); (b) same for resolved media URI keyed by (placeID, photoName, width), a few minutes (Google photo URIs expire); (c) change `Cache-Control` to `public, max-age=300` on `Media` and `public, max-age=3600` on `List`; (d) per-IP sliding window using `live.SlidingWindowLimiter` (see routes/trail_live_public.go:131-210 pattern) or PocketBase's built-in rate limit rules; (e) singleflight to collapse concurrent fetches.
- Risk: low. Stale photo URIs if TTL too long; keep media TTL short. Not SOS.
- Hours: 4-5.

### 2. Remove dead or unused dependencies and files (web). Impact medium, ease very high
- web/package.json:49-50,61,88: `@threlte/core`, `@threlte/extras`, `@types/three`, `three` have no import in web/src (only a negative assertion in a test, bundle_split_guards.test.ts:60 and rd9_layout_home.test.ts). These are old-brand 3D leftovers. Removal shrinks `npm ci` and the Docker image.
- web/package.json:68 `chokidar` is used only by web/watcher.js (keep if watcher still ships; otherwise remove both).
- web/static/styles/otm.json (555 B): no reference anywhere; the OpenTopoMap style is inlined in `lib/vendor/maplibre-layer-manager/layers.ts:57-75`.
- web/src/lib/components/logo/logo_text_light_with_version.svelte: 0 importers. The other three logo components are the old wordmark (6, 5, 5 importers); `web/static/brand/hiiko_wordmark.svg` exists, so these should collapse into one `<Wordmark />`.
- Do: delete after `grep` confirms, run `npm run check && npm test`. Also `lib/assets/svgs/empty_states` vs `components/empty_states` (5 components, 1-3 importers each): decide if the new brand keeps them, otherwise merge into one `empty_state.svelte` with a `kind` prop.
- Risk: low; tests that assert absence must be kept in sync.
- Hours: 2.

### 3. Single design-token pass: palette classes and hex out of components (web). Impact high, ease medium
- 338 default-palette classes in ~60 files (list above) and ~78 `#242734` navy uses. web/tailwind.config.js:6-26 and web/src/css/tokens.test.ts already define semantic tokens (`bg-background`, `text-content`, `bg-primary`, `border-separator`). The redesign (routes/+page.svelte, login, register) uses them; the old files do not, so light/dark and the hiiko palette break there.
- Do: map once (gray-* to content/background/separator opacities, blue/indigo to primary, emerald to a `success` token, amber/yellow to `warning`, slate to content/60). Add `success`, `warning`, `danger` tokens to tailwind.config.js and css/theme.css. Order: install/+page, stats, unde/[token], settings/account, route_editor (about 60 uses in 5 files = 70% of visual drift per line). Then the navy: group_sheet.svelte (17), live_elevation_sheet (8), mobile_selected_trail_card (5), trail_salvamont_card (4), report_markers.ts (3, lines 531, 588, 591). For JS-injected map HTML (report_markers.ts, trailhead_marker.ts, cluster-layer.ts) read the CSS variable through one `cssVar("--content")` helper instead of hex.
- Add an ESLint or vitest guard: fail on `(text|bg|border)-(gray|blue|emerald|amber|yellow|indigo|slate)-\d` outside an allow-list (extend css/tokens.test.ts).
- Risk: visual regressions; screenshot the Playwright suite before and after. navigate/+page.svelte (3097 lines, 24 hex) is SOS-adjacent; restyle only, no behaviour.
- Hours: 14-18 (half of it the guard + screenshots).

### 4. One distance formatter, one stat chip (web). Impact medium, ease high
- web/src/lib/util/format_util.ts:52-80 `formatDistance` is the canonical one (metric km with toFixed(2), compact 0/1/2 decimals, miles toFixed(2)). Re-implementations: routes/comunitate/+page.svelte:55-58 (`km >= 10 ? toFixed(1) : toFixed(2)`, which is identical to `formatDistance(m, {compact:true})` for under 100 km), lib/live/report_markers.ts:432, lib/components/navigation/live_elevation_sheet.svelte:521, lib/emergency/rescue_coordinates.ts:348, lib/emergency/gsm_viewshed.ts:400,458,553,587, lib/server/live/vapid_push.ts:174-182 (server side, cannot import `$app/state`; extract a pure `formatMeters(m, unit, opts)` in a file with no `page` import and let `formatDistance` call it). SOS files (vapid_push, rescue_coordinates, report_markers): flag only, leave as is or do last.
- Stat chips: `mobile_shell/stat_chip.svelte` (15 lines, `inline-flex rounded-full bg-content/[0.07]`, slate-500 icon) vs `base/chip.svelte` (30 lines, different style, 3 users) vs inline `<i class="fa fa-left-right mr-2">` spans repeated in trail_card.svelte:254-270, trail_list_item.svelte:219-235, feed_card.svelte:176-195, list_card.svelte:79-96. Four near-identical "distance / gain / loss" strips. Extract `trail_stats.svelte` taking `{distance, gain, loss, duration}` and use `stat_chip` inside; saves about 120 lines and fixes the 5 palette classes in trail_card and trail_list_item at the same time.
- Risk: low. Hours: 4.

### 5. Card duplication: trail_card, trail_list_item, mobile_selected_trail_card, feed_card, list_card (web). Impact high, ease low
- 289 + 255 + 226 + 284 + 120 lines (1,174 total). Each has its own photo-or-logo fallback (`isPlaceholderPhotoName`), like button, title block and stats strip. After item 4 the shared parts are `trail_cover.svelte` (photo, video, logo fallback, aspect), `trail_stats.svelte`, `trail_title_row`. The cards remain thin layout shells.
- Risk: medium (map popups, feed, search all use them; many Playwright snapshots). Do after item 3 so styles are settled.
- Hours: 10-14.

### 6. Basemap styles: ofm.json is the stock OpenFreeMap style, not hiiko (web). Impact medium, ease medium
- web/static/styles/ofm.json (90 KB, name "OSM OpenMapTiles") loaded from layers.ts:56 and navigate/+page.svelte:2268; the app ships its own `app/assets/map/wanderer_light.json` and `wanderer_dark.json` (266 KB each, still named wanderer). The two clients therefore show different cartography and the web has no dark style. Hillshade and trail colours are baked into each.
- Do: derive one hiiko style source of truth (script that generates web `hiiko_light/dark.json` and the app files from one palette file, tile/glyph/sprite URL parameterised), rename wanderer_* assets, delete otm.json. Do not ship 266 KB twice to the app; check whether the app style can drop unused layers (Romania only) and use gzip.
- Risk: medium (tile source and glyph compatibility; app style uses its own sprites?). Hours: 8-10.

### 7. FontAwesome to the new icon set (web). Impact medium, ease low
- 107 files, 144 distinct icons, loaded through app.css:1-3 (fontawesome + solid + regular CSS plus webfont binaries) and `lib/assets/fonts/fa-solid-900-normal.js` for jsPDF. The web has no replacement icon set yet (the brief's "new icon set" lives only in the app). Cheapest path: an `Icon.svelte` wrapper with inline SVG sprite of the 144 icons actually used (about 20-30 KB instead of the full webfont, ~150 KB for solid alone), then sed `fa fa-X` to `<Icon name="X" />`. Top icons: fa-arrow-trend-up/down 36, fa-location-dot 17, fa-check 17, fa-clock 16, fa-left-right 14, fa-close 14.
- Interim win in 15 min: drop `regular.min.css` if only a handful of `fa-regular` icons are used (97 uses of `fa-solid`; verify `fa-regular` count first).
- Risk: medium (icon names via string props, e.g. `StatChip icon="fa-ruler"`, `maplibre_util.ts:240`). Hours: 12-16.

### 8. Overlong web files: split navigate page and map component (web). Impact medium, ease low
- routes/map/trail/[handle]/[id]/navigate/+page.svelte (3097 lines, SOS-adjacent: restructuring only, do not touch SOS flow), lib/components/trail/map_with_elevation_maplibre.svelte (1735), trail_info_panel.svelte (1328), live_elevation_sheet.svelte (1281), trail_dropdown.svelte (1115). Extract pure logic to `lib/navigation/*.ts` (already the pattern: peak_finder_engine.ts) and sheets to subcomponents.
- Risk: high for navigate (live GPS); medium for others. Hours: 20+. Defer; not simplification-critical.

### 9. db: duplicated dual-path route registration and error mapping (db). Impact medium, ease medium
- 13 routes registered under `/api/v1/...` and 15 under legacy `/...` with identical handler (e.g. trail_google_photos.go:44-49, trail_start_photos.go:48-55). Add `registerBoth(se, method, path, handler, ...bind)` helper and call once; fewer lines, no drift. 
- Error handling copy-paste: 48 `apierr.Write(e, 400, "bad_request", ...)` and 11 `StatusInternalServerError` calls inline; the `switch errors.Is` ladder in trail_google_photos.go:116-128 is repeated in trail_env.go. A small `apierr.FromServiceErr(e, err, table)` (sentinel to status/code map) removes 40-50 lines. `findPublicTrailForGooglePhotos` (trail_google_photos.go:52) duplicates "find public trail or 404" that exists in trail_env.go and trail_start_photos.go; promote one `requirePublicTrail(e)` into routes/ shared file.
- Also `Cache-Control` is set by hand in 21 places; wrap `noStore(e)`/`cacheFor(e, d)`.
- Risk: low-medium (route tests are extensive; contract_fixtures_test.go guards error envelopes). SOS routes: flag only (trail_live*.go repeat the same patterns, 2366-line trail_live.go with CreateSos 290 lines and RelaySos 320 lines; do not touch).
- Hours: 6.

### 10. db: long handlers worth splitting (db). Impact low-medium, ease medium
- routes/community_feed.go `CommunityReelsList` 352 lines (new in redesign): split into parse, query, hydrate, DTO. routes/trail_leaderboard.go `TrailLeaderboard` 330 lines. routes/remote_trail_comment.go `syncRemoteComments` 166 lines (grew 67 lines in this diff). Tests exist (community_feed_test.go).
- Hours: 5-6.

### 11. Street preview and weather caches: bounded already, but external calls unguarded by auth (db). Impact low, ease high
- services/env/street_preview.go:107,150,451,516 use `memo` with `memoMaxEntries=512` (good). The route is behind the internal secret (trail_live_public.go:304, `verifyLiveInternalSecret`), so no extra rate limit needed. Only add: negative-result TTL check and singleflight for Mapillary (rate limited at the provider). No action unless Mapillary quota hits.
- Hours: 1.

### 12. Small cleanups (web). Impact low, ease high
- `base/chip.svelte:21` uses `text-white hover:bg-primary-hover` fine; only 3 users, merge with stat_chip into one `chip.svelte` with `variant` prop (counted in item 4).
- 314 raw `<button` elements vs 17 imports of `base/button.svelte`: standardise only in touched files, no sweep.
- Remove the two dead `service-worker.ts:97` `/styles/` cache entry for otm after item 2 (harmless).
- Hours: 1-2.

## Totals

- 12 items, estimated 90-110 hours if all done; "quick wins" (items 1, 2, 4, 9, 11, 12): 18-21 h, remove most waste and the one real cost exposure.
- Highest ROI order: 1 (Google Places cache/rate limit), 2 (dead deps/files), 4 (formatter + stat strip), 3 (tokens + guard), 9 (route helpers), 5 (cards), 6 (map style), 7 (icons), 10, 8.
- Nothing in SOS paths is proposed for change. Flagged only: db/routes/trail_live.go (2366 lines, CreateSos 290, UpdateSos 174, RespondSos 157), trail_live_sos_relay.go (RelaySos 320), web navigate/+page.svelte (3097 lines, 24 hex, 3 navy), vapid_push.ts:174 and rescue_coordinates.ts:348 (own distance formatters), report_markers.ts navy hex.
