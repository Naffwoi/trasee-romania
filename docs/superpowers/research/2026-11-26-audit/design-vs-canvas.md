# Design audit: app and site vs the canvas (2026-11-26)

Owner request: "designul nu arată deloc ca cel din canvas și încă sunt urme de la vechea aplicație, multe urme".

Method: the iOS debug build on the iPhone 17 simulator (iOS 27, phone language English), the live site maps.skillfy.ro, and the canvas boards rendered locally (AppHarta, AppTraseu, AppReels, AppEu, WebAcasa). Code sweep for old colours, old brand and old components in `app/lib` and `web/src` (section 4).

Severity: **P1** = the screen looks like a different product than the canvas, **P2** = a visible old trace, **P3** = polish.

## 1. App: map home (canvas B0 `AppHarta`)

| # | Canvas | App today | Sev |
|---|---|---|---|
| A1 | Soft relief base map: pale greens, contour lines, the trail as a forest line with white casing | Flat pale grey-green background with no relief at country zoom; clusters only | P1 |
| A2 | Top right: one round **Straturi** button next to the search | Profile button top right; Straturi, 3D, Locate and a red record dot stacked in a right column | P1 |
| A3 | No zoom buttons, no scale bar | Old MapLibre **+ / −** box and a **50 km** scale bar sit under the chips, partly covered by cluster bubbles | P1 |
| A4 | **Înregistrează** dark pill bottom left | Round white button with a red dot, right column | P2 |
| A5 | SOS red circle on the right, above the sheet | SOS bottom left, overlapping clusters | P2 |
| A6 | Sheet: "27 de trasee în zonă · Listă" and **horizontal photo cards** (photo, difficulty chip, name, km · urcare · timp) | Vertical list with the grey placeholder icon instead of a photo, "948 · closest first" | P1 |
| A7 | Chips: Lângă mine, Cu trenul, Ușor, Sub 4 ore | Near me, By train, Loop, Via Ferrata; the row overlaps the cluster bubbles | P3 |
| A8 | Cluster bubble: white ring, forest fill, small | Larger bubbles, many overlapping at country zoom (no collision spacing) | P3 |
| A9 | Tab bar: light-on-dark pill, text only ("Hartă · Comunitate · Eu"), active tab white | Dark bar with icons and a forest active pill | P3 (decide: keep icons or match canvas) |

## 2. App: trail page (canvas C0 `AppTraseu`)

| # | Canvas | App today | Sev |
|---|---|---|---|
| T1 | Full-width photo with "1 / 24 poze", glass back/share/save buttons | Grey gradient with the **old navy round logo** (mountains + river, colour `#242734`) when the trail has no photo | P1 |
| T2 | Difficulty chip + "Bucegi · ★ 4,8 (312)" | "Difficult" + "Fitness F3 · Tech T4" (jargon) | P2 |
| T3 | Stats box: Distanță 12,4 km · Urcare 1 420 m · Timp 6 h 10 | "20.33 km" (two decimals, dot), "1940 m" (no thin space) | P2 |
| T4 | Three icon lines (train, marking, water) then the elevation profile | Pace selector and "Walking time, no breaks" before everything else | P3 |
| T5 | Trail drawn in forest with white casing | Mini map draws the trail in **bright blue**, start marker **mint/teal** | P1 |
| T6 | Sticky bar: "Hărți fără net" outline + "Pornește" | "Offline maps" + "Start navigation" with icons (wording OK in English; check RO) | P3 |
| T7 | SOS sits above the sticky bar, never over content | SOS covers the map card and weather rows while scrolling | P2 |
| T8 | — | Loading skeleton is **lavender** (`#ECEBF5`-like), not the hiiko surface colour | P2 |
| T9 | — | Best-months bar chart uses **bright Material green** and rust, not the palette | P2 |
| T10 | — | Weather card: **blue** lightning and droplet icons; "Overnight (4p–6a)" US 12-hour format; card inside card inside card | P2 |

## 3. App: Comunitate and Eu (canvas E7 `AppReels`, G0 `AppEu`)

| # | Canvas | App today | Sev |
|---|---|---|---|
| C1 | Full-screen dark photo reel, tabs Prieteni · Lângă mine · Recente on the photo, like/share on the right, "Vezi traseul" pill | Light page with a big "Community" title, underlined tabs, a list/grid toggle and a bell; empty state is one grey line | P1 |
| C2 | Empty state should still look like the reel (photo placeholder, invite to post) | "No hike photos here yet." on a blank page | P2 |
| E1 | Eu starts with **Hărți fără net** (massifs with Gata / Se descarcă 64 %, "Adaugă un masiv") | Starts with "2026 in the mountains" stats, then a grid of 8 massif tiles and "One hike a month" | P1 |
| E2 | Two photo tiles: Salvate · Turele mele | Plain list rows (Saved, Create…) further down | P2 |
| E3 | Group and emergency-contact rows | Not on the first screen | P2 |
| E4 | Round theme button top right | Settings gear | P3 |

## 4. Old traces in code

Code sweep, 2026-11-26 (read-only). Counts: app 148 `Color(0x…)` + ~95 `Colors.*`; web ~450 Tailwind palette classes + 130 uses of the old navy `#242734`; ~30 old-brand spots and 6 old logo assets; FontAwesome in 116 app files and 105 web files; 2 distance formatters with dot decimals.

Most visible first:

| # | What the user sees | Where | Fix |
|---|---|---|---|
| O1 | Welcome and onboarding headline says **"Trasee România"** | `app/lib/util/app_config.dart:3` → `welcome_screen.dart:90`, `onboarding_flow_screen.dart:432` | "hiiko" + `assets/brand/hiiko_wordmark.svg` (exists, unused) |
| O2 | **Blue trail line** on the trail-page mini map | `TrailLayer.add` default `kTrailRouteColor = 0xff3549bb` (`components/map/trail_layer.dart:13`); only `map_screen.dart:167` passes forest. Web `#3549bb` in `map_with_elevation_maplibre.svelte:170,585,604,1005` | default `HiikoTokens.forest` with white casing |
| O3 | **Navy round logo** for trails without a photo, on a cool grey | `assets/svgs/logo_mark_light.svg` (`#242734`) via `trail_photo_placeholder.dart:18,29` (`#EEF0F2` / `#2C2F3A`); web `trail_card.svelte:85`, `trail_list_item.svelte:81`, `mobile_selected_trail_card.svelte:101` | VF-2 |
| O4 | **Bright green** best-months bars and start marker | `trail_seasonality_card.dart:88` (`statusSafe #15803D` / `#4ADE80`); `trail_endpoint_markers.dart:12` (`#16A34A`); web `:462`, `navigate/+page.svelte:1072` | `forest` / `darkPrimary` |
| O5 | **Blue** weather droplet and lightning (34 places) | token `HiikoTokens.info #0369A1` / `darkInfo #38BDF8`; `route_weather_strip.dart:614`, `trail_day_periods_card.dart:281`, `trail_conditions_strip.dart:57,71,78` | retint `info` toward `#4A9183` |
| O6 | Old map controls: +/−, scale bar, compass with a red N, round record button | `map_screen.dart:1812, 1207, 1194, 1888`; `map_ui_controls.dart:154,167` | VF-3 |
| O7 | "20.33 km" | `util/format.dart:42-59` (2 decimals, no locale), ≈80 calls; `toStringAsFixed(1)} km` in `group_sheet.dart:80`, `nav_lock_screen_presenter.dart:238`; web `format_util.ts:71`, `comunitate/+page.svelte:58` | `NumberFormat('0.#', 'ro')` → "20,3 km" |
| O8 | **FontAwesome back arrow on every screen**; FontAwesome mixed into map, trail page, Salvate, Comunitate | `theme/theme.dart:252`; web `nav_bar.svelte`, `trail_info_panel.svelte`, home `+page.svelte` | one icon set (the canvas line icons) |
| O9 | Navy pills and markers on the site trail panel and group sheet | `routes/map/trail/[handle]/[id]/+page.svelte:320,520-522`, `mobile_selected_trail_card.svelte:219`, `trailhead_marker.ts:11`, `group_sheet.svelte` (17) | `ink` / `forest` |
| O10 | Blue user dot (Google Maps blue), blue rail walk line `#2A56F1` | `location_marker_layer.dart:12`, `center_on_location_button.dart:65`, `rail_station_layer.dart:10`, `train_access_sheet.dart:135` | `forest` dot with white ring (board B0) |
| O11 | Purple / multicolour elevation gradient, violet recap card | `elevation_profile.dart:816-817, 918-930`, `hike_recap_card.dart:26,348-371` | forest → mint ramp |
| O12 | Yellow/amber boxes | `trail_salvamont_card.dart:280-289`, `trail_environment_section.dart:189-191,368-483`, `nav_elevation_panel.dart:189`; web `trail_category_filter.svelte:684`, `trail_merge_modal.svelte:411`, `sos_modal_and_banner.svelte:261` | `warning` tokens (keep real slope and marking colours) |
| O13 | Material greys, red delete | `stat_chip.dart:15,21`, `trail_list_item.dart:50,295`, `actor_avatar.dart`, `map_screen.dart:1949`; web 179 `text-gray-*` | `textMuted` / `border` / `sos` |
| O14 | Old brand text | recap image footer "Wanderer · Carpați" (`hike_recap_card.dart:638`); About: `applicationName: 'wanderer'`, open-wanderer GitHub, Discord (`settings_about_screen.dart:16,150,157,203`); Android channel "Wanderer Tracking" (`tracelet_position_source.dart:225`); GPX "Wanderer Trail" (`watch_gpx_exporter.dart:32,338`, `multi_day_stage_splitter.dart:711`, web `gpx.ts:18`); invite link `wanderer.ro` (`planned_trips_screen.dart:73`); screen-reader labels "wanderer logo" (5 places) and web alt text in `empty_states/*.svelte`; `web/static/altstore.json`, `web/static/md/about.md` | "hiiko", own links |
| O15 | Old logo images | `logo_text_*`, `logo_text_twoline_*`, `splash_logo_*` (login, register, about, welcome, splash `home_screen.dart:139`), `wanderer_diorama_light.webp`, web `imgs/logo_text_*.png` (print page) | wordmark + app icon |
| O16 | Card inside card; Material AppBar in 49 route files | `trail_route_preview_card.dart:123→168/214`, `trail_conditions_section.dart:62→125`, `trail_detail_screen.dart:149,271` | one level of cards |
| O17 | Hard-coded English | "Downloading…" (`missing_coverage_sheet.dart:282,321`), "Dark/Slate/Light" (`hike_recap_card.dart:1087-1099`), "Vector"/"Elevation data" (`settings_offline_regions_screen.dart:1078,1086`), "+X km over limit" (`trip_assistant_scorer.dart:281`) | ARB keys |

Note on T10: "4p–6a" comes only from `app_en.arb:4991-5003` (the simulator is in English). Romanian already says "Noapte (16–06)". Use 24-hour times in English too.

## 5. Site (canvas W0 `WebAcasa`, W1–W9)

| # | Canvas | Site today | Sev |
|---|---|---|---|
| W1 | Header: the **hiiko wordmark**; nav Hartă · Trasee · Comunitate · Siguranță · Aplicația; "Intră în cont" + "Descarcă" | Small icon + "hiiko"; nav Map · App · Community; theme toggle; "Sign in" | P1 |
| W2 | Hero = **rounded photo card** (Bucegi ridge), headline "Găsește traseul. Întoarce-te acasă.", search with a "Caută" button | Full-width photo (added tonight, sunset peak), old headline "Munții României, pe o hartă pe care te poți baza", a safety card on the right | P1 |
| W3 | Stats row: 7 247 intervenții Salvamont · 8 025 oameni ajutați · 112 · 0 semnal | Missing | P1 |
| W4 | "De ce hiiko" with 8 cards, each with a "Merge fără semnal" chip | Shorter "Why?" block, different cards | P2 |
| W5 | Section order and the rest of W0 (app preview, community, footer) | Partly matches, old components and spacing | P2 |
| W6 | Map page (W2): soft hiiko relief style, forest clusters, left trail list | Generic colourful OpenStreetMap style (`/styles/ofm.json`, MapTiler OSM sprite), **near-black cluster bubbles**, old Filter / Sort / Grup chips, English "Trails" sheet. The map stayed blank for more than 4 s on first load, until the first interaction | P1 |
| W7 | Trail page (W3): 1 + 4 photo grid, "Toate cele 24 de poze", tag chips, 4-cell stats box with "Tip: Dus", "Despre traseu", "Ce zic drumeții" with 5→1 bars and "Pe potecă acum" | To be checked against the live page in the repair wave (same components as the app page) | P2 |

## 6. Why the map loads slowly (owner: "harta nu se încarcă cum trebuie, cred că ar trebui făcut ceva cu Cloudflare")

Measured 2026-11-26 23:10 from the owner's network:

| What | Result |
|---|---|
| Site HTML through Cloudflare | 0.18 s |
| Big map JS chunk (1.35 MB raw) | served **br-compressed (262 KB) from the Cloudflare cache (HIT)** in 0.06 s |
| OpenFreeMap tiles z7 / z10 / z13 | 35–95 ms each, Cloudflare HIT on their side |
| Photos in `/images` | Cloudflare HIT, `max-age=14400` |
| Map page, cold reload, no interaction | blank for 2+ s, full map after about 8 s |

Delivery is fast, so Cloudflare is not the bottleneck. The time goes on the client:

1. The map page loads about **2.5 MB of JavaScript** before drawing: two chunks of 1.35 MB and 1.13 MB plus a 0.5 MB MapLibre worker. Splitting the map code away from the search, elevation and three.js code would roughly halve it.
2. The site uses a **different map style than the app**: `web/static/styles/ofm.json` has 209 layers on OpenFreeMap with a MapTiler OSM sprite. The app uses the hiiko style `app/assets/map/wanderer_light.json` (72 layers, soft relief, the colours from the canvas). Using the hiiko style on the site fixes the look (W6) and cuts the layers to a third.
3. The style waits for three outside hosts (OpenFreeMap, MapTiler sprite, Mapterhorn hillshade) before the first frame.
4. The cluster and search requests run in parallel and draw on top only once the style is ready.

Where Cloudflare does help, as part of the fix:

- Serve the hiiko style, sprite and glyphs from our own domain with `Cache-Control: public, max-age=86400` and a Cloudflare Cache Rule. Today `/styles/ofm.json` comes back `DYNAMIC` (not cached).
- Optionally host the Romania vector tiles (PMTiles) on Cloudflare R2 behind the same domain. Tiles are then cached at the edge in Bucharest and stop depending on OpenFreeMap's free service. The server already has an empty `tiles/` folder and a `TILE_SERVER_URL` setting for this.
- Turn on Early Hints and HTTP/3 in the Cloudflare dashboard (owner's account; we cannot do this from here).
