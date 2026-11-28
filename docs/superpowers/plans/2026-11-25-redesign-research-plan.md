# Redesign research plan (for Antigravity)

> **Executor:** Antigravity (agent in the Antigravity app, not the CLI). Research and reporting ONLY.
> **Do NOT edit any source file** under `app/`, `web/`, `db/`, `scripts/` and do not commit. The only files you create are the Markdown reports listed below, in `docs/superpowers/research/2026-11-25-redesign/`.
> **Language of reports:** English (UI copy examples in Romanian).
> **Model suggestion:** Gemini 4 Carbon (High) for web research tasks (R2, R3, R5, R6, R7), Gemini 4 Neon (High) for code-reading tasks (R1, R4).
> **Citations:** every external claim gets a URL. Every code claim gets `path:line`.
> **Do not duplicate:** `01-market-research.md` (competitors, hiker groups, "why hike" benefits, 2026 trends) is being written by an earlier Antigravity run. Read it first if it exists; extend it, don't rewrite it. `03-web-audit.md` and `04-mobbin-patterns.md` are done; read them before starting, they are inputs.

---

## 0. Context you need

- Product: Romanian hiking / orientation app. Flutter mobile app in `app/` (code in `app/lib`: `routes/`, `components/`, `theme/`, `services/`, `i18n/*.arb`), SvelteKit web app in `web/` (`web/src/routes`, `web/src/lib`, `web/src/css`), backend PocketBase + Go. Currently branded "Wanderer RO" / "Trasee România", live at trasee.skillfy.ro.
- Owner profile: Romanian hiker, wants the app **dead simple**: plain Romanian words as you'd say them to a friend on the mountain, icon-only round main actions, one primary action per screen, no overlapping floating controls, minimal SOS.
- Owner's redesign goals (all research must serve these):
  1. Cleaner, minimalist UI; "you never get lost in it". The information architecture (tabs) may be **completely rethought**, do not assume the current tabs stay.
  2. During navigation, adjacent / alternative paths show **"+N min"** relative to the current route; if the hiker walks onto another path, ask **"Schimbi traseul?"** (confirm reroute) instead of silently rerouting or only alarming.
  3. **Community = vertical full-screen swipe feed** (Instagram Reels / TikTok): one photo per page, heart button, a "Vezi traseul" button that shows the track that was walked, caption at the bottom if the author wrote one.
  4. **Animations and Liquid Glass** (iOS 26 style translucent floating controls) with an Android equivalent.
  5. New palette inspired by the owner's other product **Cabinet HUB**: brand green `#4A9183`, forest `#27685D`, sage `#E7F0ED`, cream `#F7FAF9`, gold accent `#C9A96E` (dark `#A6874F`, light `#FDF9F2`), ink `#1c302c`, muted `#5f6f6b`. Warm and friendly but **a bit darker** than Cabinet HUB. The **map style must follow the same identity**.
  6. Become one of the best orientation apps (Romania first, then Europe).
  7. Website becomes **premium**: all app features, a **"De ce?"** section about **why use this app: its safety / SOS functions and what they concretely do for a hiker** (NOT general health benefits of hiking), tabs: Hartă, Aplicația, Comunitate, plus whatever else you recommend.
  8. New **name + logo**. Domain must be available. Owner's ideas: "Plisc", "Carpatch", something that feels Romanian and mountain-related, may be invented, may ironically reference the owner's surname **Ursu** (bear).
- Previous redesign canvas (reference only, old palette): screens Explorează, Traseu, Navigare, Termini tura?, SOS, Grup, Hartă 3D, Raportare, Alertă tip Waze, Pagina traseului, Tura gata, Comunitate, Eu, Ecran de blocare, Ai ieșit de pe traseu. Font used: IBM Plex Sans (also bundled in `app/assets/fonts`).

---

## Deliverables (one file per task)

| Task | Output file | Model |
|---|---|---|
| R1 Mobile app design audit | `02-app-audit.md` | Neon High |
| R2 Name + domains | `05-name-and-domains.md` | Carbon High |
| R3 Logo direction | `06-logo-direction.md` | Carbon High |
| R4 Navigation tech: alternatives, "+N min", reroute | `07-navigation-alternatives.md` | Neon High |
| R5 Community reels feed | `08-community-feed.md` | Carbon High |
| R6 Liquid Glass + motion + palette + map style | `09-visual-system.md` | Carbon High |
| R7 Premium website research | `10-website-research.md` | Carbon High |
| R8 Synthesis | `00-synthesis.md` | Carbon High |

Run R1 → R8 in that order; R8 last. If time is short, R1, R2, R4, R5 are the priority.

---

## R1 — Mobile app design audit (code reading, report-only)

Goal: a complete, file-referenced picture of today's app UI so the redesign plan can name exact files.

Steps:
1. **Screen inventory.** Walk `app/lib/routes/` and every `showModalBottomSheet` / `showDialog` / `Navigator.push` in `app/lib`. For each screen, tab, sheet and dialog record: file path, what it shows, how you reach it, count of visible controls/actions, and the primary action. Output as a table.
2. **Theme tokens.** Find where colors, typography, radii, spacing and elevation are defined (`app/lib/theme/`, `ThemeData`, `ColorScheme`). List every token with its value, light and dark.
3. **Theme bypasses.** Count hardcoded `Color(0x…)`, `Colors.*`, raw `TextStyle(fontSize:…)`, raw `EdgeInsets` numbers outside the theme. Give totals and the top 15 offender files with `path:line`. Same for hardcoded user-facing strings outside `.arb` files and `isRo ? … : …` patterns.
4. **Problems ranked by severity** (critical / high / medium / low), each with `path:line` and a one-line fix idea:
   - clutter (more than one primary action, more than ~5 floating controls over the map)
   - duplicated actions reachable from several places
   - inconsistent components (several button / card / sheet styles doing the same job)
   - jargon or awkward Romanian labels (quote the current text, propose plain text)
   - overlapping floating widgets (compute positions where possible: `Positioned`, `Align`, `SafeArea`)
   - missing states: empty, loading, error, offline, no-GPS, no-permission
   - accessibility: contrast (compute ratios for the new palette too), tap targets < 44 pt, text scaling breakage, missing `Semantics` labels on icon buttons
   - motion: abrupt transitions, no `Hero`, no reduced-motion handling
5. **Per owner goal (2–4):** what exists today, the gap, and an implementation approach:
   - Goal 2: does the routing service return alternatives today? Search `app/lib/services` for routing / GraphHopper / OSRM / Valhalla / BRouter / komoot-style code, off-route detection (look for words `offRoute`, `deviation`, `abatere`, `reroute`), and how the active route is stored. Name the files to change.
   - Goal 3: how is community content modeled and fetched (PocketBase collections, `db/` migrations, feed endpoints like `/api/v1/feed`)? Is the walked GPS track stored with the photo or the post? What is needed for "Vezi traseul"?
   - Goal 4: is `BackdropFilter` already used? Where would it sit over MapLibre? Performance risk on low-end Android (measure suggestion: frame times with Flutter DevTools on a Motorola-class device).
6. **Map style today:** how the MapLibre style is loaded (style JSON URL or asset, layer list, overlays drawn in Dart with hardcoded colors). List what must change for the new palette.
7. **Proposed IA.** Propose 2 alternative tab structures (for example 3 tabs vs 4 tabs) with the primary action per screen, and argue which is simpler for a non-technical hiker. The current structure is NOT a constraint.

Report format: dense, tables over prose, every finding has `path:line`. End with a 15-line executive summary.

---

## R2 — Name and domain availability

Goal: 3 strong name candidates with verified domain availability, one recommended.

Steps:
1. **Generate a long list (40+)** across these families, with a one-line meaning for each:
   - Romanian mountain words: plai, culme, creastă, potecă, cărare, brână, strungă, șa, muchie, zare, colț, jneapăn, stână, bocanc, marcaj, plisc, urcuș.
   - Verbs / calls to action: "Urcăm", "Hai sus", "Pe munte".
   - Bear / Ursu irony: urs, ursa (also Ursa Major, used for orientation by the stars), urmă (track, footprint), bârlog, ursuleț, labă (paw).
   - Invented / blended: Carpatch (Carpați + patch), Muntio, Potekka, Plaiu, Culmea ("the peak" and the Romanian exclamation "culmea!").
   - Owner's ideas must be in the list: Plisc, Carpatch.
2. **Filter** to 12 by: easy to say for Romanians AND foreigners, no diacritics needed in the domain, ≤ 8 letters preferred, not a negative meaning in RO/EN/HU/DE, not an existing outdoor brand.
3. **Check domains for the 12** — `.ro`, `.com`, `.app`, plus `.eu` for the top 5, using the registries' public web pages in the browser:
   - `.ro`: the ROTLD search at https://www.rotld.ro (official .ro registry). It limits frequent lookups: go slowly, and if it refuses, wait 10 minutes. Confirm every "free" result a second time; as a sanity check, `google.ro` must show as taken.
   - `.com`: open `https://rdap.verisign.com/com/v1/domain/<name>.com` (a JSON record = taken, "not found" = free), or ICANN lookup https://lookup.icann.org.
   - `.app`: open `https://pubapi.registry.google/rdap/domain/<name>.app` (record = taken, not found = free) or https://lookup.icann.org. "Too many requests" means retry later, not free.
   - `.eu`: the EURid search at https://eurid.eu.
   - Cross-check the final top 5 on a registrar search page (for example https://www.namecheap.com or a Romanian registrar such as https://www.rotld.ro partners) to see price and premium status.
   - For a taken `.com`, open it and note whether it is parked / for sale.
4. **Conflict check** for the top 5: search App Store and Google Play for the exact name, search EUIPO / OSIM trademark databases (https://euipo.europa.eu/eSearch/ and https://osim.ro), search Instagram/TikTok handle availability.
5. **Score** each of the top 5 (1–5) on: meaning, memorability, international pronunciation, domain set, trademark risk, fits a warm/friendly brand, room for a logo mark.
6. **Recommend one** with a short tagline in Romanian (for example "Urcăm împreună"), and 2 backups.

**DECIDED by the owner (2026-11-25): the name is "hiiko", always written in lowercase (wordmark, app name, copy, domains; never "Hiiko" or "HIIKO").** Skip steps 1, 2, 5 and 6 above (no long list, no scoring, no recommendation). Instead, for hiiko only:
- Full conflict check: App Store, Google Play, EUIPO, OSIM, existing companies/brands named Hiiko or Hiko (there may be an outdoor/climbing apparel brand "Hiko" in Central Europe — unverified, check it carefully and report the confusion risk), Instagram/TikTok/Facebook handles (@hiiko, @hiikoapp, @hiiko.ro).
- Meaning / pronunciation in RO, EN, HU, DE, JP (it looks Japanese) — any negative meaning?
- Who owns hiiko.com (registered 1999, nameservers dnbiz.com): is it used, parked, or for sale? Asking price if listed.
- 5 tagline proposals in Romanian (friendly, short) and 3 in English.
Domain status seen on 2026-11-25:
- hiiko.ro: free (ROTLD "No entries found")
- hiiko.app: free (RDAP 404)
- hiiko.com: taken since 1999
- hiikoapp.com, gethiiko.com and the same on .app: free
- hiiko.eu: not checked reliably, check it on eurid.eu
(Earlier favourite "Culmi" is dropped.)

Other names observed on 2026-11-25 (re-verify, the .ro results were unreliable because of rate limiting):
- plisc: .com taken, .app free(?)
- carpatch: .com taken, .app free(?)
- urcam: .com taken, .app free(?), .ro possibly free
- ursa, urma, poteca, plai, zare, barlog: .com and .app taken
- jneapan: .com free

Output: table of the 12 with every domain status and the check date/time, the scored top 5, the recommendation.

---

## R3 — Logo direction

Goal: a brief precise enough that the logo can be drawn as SVG in the next step. No image generation required; describe it and, if you can, provide a simple SVG sketch.

Steps:
1. Look at the current logo: `app/assets/svgs/logo_mark_light.svg`, `logo_text_light.svg`, `web/static/imgs/logo_text_light.png`. Describe it and what's wrong with it for the new brand.
2. Collect 10 reference logos of outdoor / navigation brands (AllTrails, komoot, Strava, Gaia GPS, Outdooractive, Mapy, PeakVisor, Patagonia, Arc'teryx, The North Face) — note shape language, how they work at 16 px favicon and app icon size, monochrome behaviour.
3. Propose **3 logo concepts for the recommended name** and 1 for each backup name. Ideas to explore:
   - a ridge line that is also a letter (for example the breve of "ă" in "Urcăm" drawn as a valley/ridge, or the "A" as a peak)
   - a trail marking (Romanian trail marks: red/yellow/blue stripe, cross, triangle, dot on a white square) turned into the mark, recolored to brand green and gold
   - a bear paw whose toes are peaks (Ursu irony), only if it stays clean at small size
   - a compass / North star (Ursa Major) for orientation
4. For each concept: construction (shapes, grid, stroke vs fill), colors from the palette, wordmark font recommendation (IBM Plex Sans is already bundled; consider a warmer display face from Google Fonts, give 3 options), app icon version (iOS 26 layered icon with light/dark/tinted variants), favicon version, monochrome version.
5. Recommend one concept.

Output: `06-logo-direction.md` with the concepts, optional inline SVG sketches, and the recommendation.

---

## R4 — Navigation: alternatives with "+N min" and reroute confirmation

Goal: a technical design the implementation plan can follow.

Steps:
1. **Read the code**: the routing/navigation services and UI in `app/lib/services`, `app/lib/components/navigation/*` (for example `nav_status_strip.dart`, `nav_button_row.dart`, `nav_elevation_panel.dart`, `route_segment_layer.dart`), `app/lib/components/map/*`. Document: how a route is planned, which router is used (and whether it runs on-device or on the backend), whether alternatives are requested, how time is estimated (hiking time formula: Naismith / Tobler / DIN 33466 / Swiss hiking time?), how off-route is detected and what happens then.
2. **Research how others do it**: Apple Maps, Google Maps, Waze (alternative route bubbles with "+N min"), komoot (route alternatives, "back on track"), Gaia GPS, AllTrails (off-route alert), Organic Maps, Locus Map, OsmAnd. Capture: when they show alternatives, how they label time deltas, how they ask before switching, how they avoid alert fatigue.
3. **Design the feature**:
   - Which adjacent paths to show: trail junctions within N meters ahead (from OSM `highway=path|footway|track` + marked trails `route=hiking`), computed alternatives to the same destination.
   - How to compute "+N min" for each: hiking time model that uses ascent/descent (recommend DIN 33466 or Tobler, justify), relative to the remaining time on the current route. Show "−N min" when faster. Round to 5 minutes above 30 min.
   - Where to show it on the map: a small glass pill at the start of each alternative path, only near junctions, maximum 2–3 at once.
   - **"Schimbi traseul?"** flow: trigger = user is on another known path for > X meters / Y seconds and moving away from the planned one; prompt = non-blocking sheet/toast with the new time delta, buttons "Da, schimb" / "Nu, mă întorc" (shows the way back); also cover "I'm off any path" (the existing "Ai ieșit de pe traseu" screen).
   - Thresholds with GPS noise in forests and canyons: propose values and a hysteresis to avoid false prompts; battery impact.
   - Offline behaviour: alternatives must work with downloaded data.
4. List the files to change/create and the data needed (does the backend need a new endpoint? can it run on-device?).
5. Risks and open questions.

Output: `07-navigation-alternatives.md`.

---

## R5 — Community vertical feed (Reels style)

Steps:
1. **Read the code** for the current Comunitate tab and feed (`app/lib/routes`, `app/lib/components` names containing `community`, `feed`, `comunitate`, `photo`, `post`), the PocketBase collections in `db/` (migrations, schema) and the web feed endpoint. Document the data model: post, photo(s), author, trail link, walked GPS track, likes, comments, moderation, privacy (EXIF / home location stripping).
2. **Research the pattern**: Instagram Reels, TikTok, YouTube Shorts, BeReal, Strava feed, komoot "highlights" and tour photos, AllTrails photos. Capture: gesture model, preloading, how actions sit on the right rail, how captions expand, double-tap to like, how they handle photos (not video) full screen, how they keep it from feeling addictive (we want inspiration, not doom-scrolling).
3. **Design**:
   - Page layout: full-bleed photo, gradient only behind text for legibility, right rail (heart + count, "Vezi traseul", share), bottom-left author + trail name + caption (2 lines, tap to expand).
   - "Vezi traseul": opens a sheet with the walked track on the map (in the new map style), stats (distance, ascent, time), and "Mergi și tu" (start navigation on this trail).
   - Ordering: near me, recent, from people I follow; filter by massif. Recommend a simple ranking that needs no ML.
   - Performance: `PageView` vertical with image prefetching (next 2), image sizes/CDN (thumbnails vs full), memory limits, offline caching.
   - Safety & moderation: report button, blur until approved?, location privacy (no exact live location, no home start points: trim the first/last 200 m of tracks?).
   - Empty state for regions with few photos.
4. Backend changes needed (fields, indexes, endpoints, pagination by cursor). Also what the web Comunitate tab needs (public, SEO-friendly).
5. Files to change/create.

Output: `08-community-feed.md`.

---

## R6 — Visual system: palette, Liquid Glass, motion, map style

Steps:
1. **Palette**: starting from Cabinet HUB values above, build a full token set for light and **dark** mode, "a bit darker and warmer" than Cabinet HUB: background, surface, surface-raised, glass fill, glass stroke, ink, ink-secondary, muted, primary, primary-pressed, on-primary, accent (gold), success, warning, danger (SOS red that still works with green), info, map-route, map-route-alt, map-user-location. **Compute WCAG contrast** for every text/background pair; gold on cream is ~2.2:1, so define where gold may and may not be used. Give hex values.
2. **Liquid Glass**:
   - Research Apple's iOS 26 Liquid Glass guidance (HIG, WWDC 2025 sessions) and how to approximate it in Flutter: `BackdropFilter` + `ImageFilter.blur`, tinted translucent fill, 1 px inner highlight stroke, shadow; packages that exist for Flutter (search pub.dev for "liquid glass", "glassmorphism") with maintenance status and performance notes.
   - Android equivalent (Material 3 Expressive: what Google recommends instead of blur; blur support and cost on Android 12+ / RenderEffect).
   - Rules: glass only on floating controls, tab bar, map overlays and sheets' headers; content stays opaque; fallback to solid surfaces when "Reduce transparency" (iOS) is on or on low-end devices.
   - Performance budget over MapLibre (blur area limits, number of glass layers).
3. **Motion**: a short motion spec — durations, curves (spring parameters), what animates (sheet snaps, tab changes, route drawing, like heart, feed swipe, "+N min" pills appearing), reduced-motion behaviour. Reference Apple HIG motion and Material 3 motion.
4. **Map style**:
   - Current style source on web: `web/static/styles/ofm.json` (OpenMapTiles, ~209 layers, registered in `web/src/lib/.../layers.ts`). Find the mobile equivalent in `app/`.
   - Propose a new light + dark style using the palette: landcover sage, forest darker green, water teal, rock/scree warm grey, contour lines, hillshade strength, labels in ink, peaks and huts with gold accents, marked trails drawn with their real Romanian marking colors but harmonized, the active route in forest green with a light casing, alternatives in muted green with "+N min" pills.
   - How to share ONE style source between web and mobile, and how overlays (trails, clusters, Salvamont, reports, elevation) read tokens instead of hardcoded colors.
   - Reference outdoor map styles for inspiration: komoot, Mapy.com outdoor, Outdooractive, swisstopo, OpenTopoMap, MapTiler Outdoor. Note what to borrow.
5. Typography: keep IBM Plex Sans or switch? Compare with 2–3 alternatives that support Romanian diacritics (ș, ț with comma below), check legibility outdoors in sunlight.

Output: `09-visual-system.md` with token tables (light/dark), contrast table, glass recipe, motion spec, map style spec.

---

## R7 — Premium website research

Inputs: `03-web-audit.md` (current site problems, proposed IA), `04-mobbin-patterns.md` (landing references), `01-market-research.md` (competitors, Salvamont figures to verify; its "why hike" health research is NOT what the "De ce?" section is about).

Steps:
1. **Benchmark 10 premium sites**: AllTrails, komoot, Strava, Gaia GPS, PeakVisor, Patagonia, Arc'teryx, Apple product pages (for scroll storytelling), Headspace (calm tone), VanMoof. For each: hero, structure, how they show the app (device frames, video, interactive map), social proof, download CTA, performance (Lighthouse scores if you can run PageSpeed Insights: https://pagespeed.web.dev).
2. **"De ce?" section content = the app's SOS and safety functions.** The owner does NOT want health-benefits-of-hiking content here. Steps:
   - **Inventory the SOS/safety features that exist in the code** (read `app/lib/components/navigation/my_sos_overlay.dart`, everything under `app/lib` matching `sos`, `salvamont`, `112`, `ble`, `group`, `offline`, `avalanche`, `weather`, `off_route`/`abatere`, and the plans `docs/superpowers/plans/2026-11-18-offline-ble-sos-group.md`, `2026-11-18-phase1-salvamont-map-and-phones.md`, `2026-11-18-phase2-sos-112-gsm-viewshed-exif.md`, `2026-11-17-trail-waze-alerts-sos-presence.md`). For each feature: what it does in one plain sentence, whether it works without mobile signal, whether it is shipped or only planned (`path:line`).
   - **Map each feature to a real risk** in Romanian mountains, with sources: official Salvamont România / IGSU numbers (interventions per year, top causes: getting lost, injuries, darkness, weather, bears, no signal), and real incident patterns. `01-market-research.md` already reports Salvamont 2025 figures (7,247 interventions, 8,025 people rescued): **verify them against the official source** and correct if wrong.
   - **Compare with competitors' safety features**: Strava Beacon, AllTrails Lifeline / off-route alerts, Garmin inReach / SOS, Apple Emergency SOS via satellite, Google Pixel satellite SOS, komoot / Gaia safety features, the official Salvamont / 112 apps in Romania. What does our app do that they don't (for example SOS with pinned coordinates readable over the phone, Salvamont numbers per massif, group "last seen" over Bluetooth, off-route alert, offline maps)?
   - **Write 6–8 "De ce?" cards**, each: Romanian headline (plain, friendly, no fear-mongering), one sentence on what the feature does, the risk it covers with a cited number, and an illustration idea (which screen to show). Example tone: "Te găsesc și fără semnal" / "Coordonatele tale, gata de citit la telefon".
   - Optionally 1 short line at the end of the section may mention why hiking is good for you, but it is not the focus.
3. **Site map** (confirm or improve the one in `03-web-audit.md`): Acasă (hero, De ce?, tur al funcțiilor, hartă teaser, trasee populare, perete comunitate, siguranță, descarcă, FAQ), Hartă, Aplicația, Comunitate, Trasee, Siguranță, Despre/Contact. Recommend extra sections that would help (for example "Ghid pentru începători", "Cabane", "Cu trenul la munte", blog/SEO pages per massif).
4. **SEO opportunity**: top Romanian search queries for hiking (for example "trasee montane", "trasee Bucegi", "traseu Omu", "cabane munte") — estimate volumes if a free tool allows, propose programmatic pages per massif / per trail.
5. **Technical notes**: SvelteKit route groups `(site)` vs `(app)`, image strategy, animations without hurting Core Web Vitals, `prefers-reduced-motion`, structured data (`SoftwareApplication`, `TouristTrip`, `Place`).

Output: `10-website-research.md`.

---

## R8 — Synthesis

Read all reports (01–10) and write `00-synthesis.md`:
1. One-page summary: the 10 decisions the owner must make (name, logo concept, IA option, palette, glass level, feed ranking, alternatives thresholds, website scope, etc.), each with your recommendation and the alternative.
2. A prioritized feature list (impact × effort) for "one of the best orientation apps".
3. A proposed implementation order in waves (Wave R1 visual system + tokens, R2 IA + navigation simplification, R3 alternatives & reroute, R4 community feed, R5 website, R6 name/logo rollout), each with the files most likely touched. Claude will turn this into the executable implementation plan; keep it as a roadmap, not code.
4. Open questions for the owner, in Romanian, maximum 10.

---

## Done criteria

- All files in the deliverables table exist in `docs/superpowers/research/2026-11-25-redesign/`.
- Every external claim has a URL; every code claim has `path:line`.
- Domain statuses have a check timestamp and were double-checked.
- No file outside that folder was modified (only new files in that folder).
- Print the list of files you created when finished.
