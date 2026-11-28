# Web design/UX audit (report-only) - 2026-11-25

Scope: /Volumes/SSD extern/Proiecte/Maps/web (SvelteKit 3, Svelte 5, Tailwind 4 via @tailwindcss/vite, MapLibre, Threlte). Paths below are relative to `web/` unless noted. Line numbers verified at audit time.

Headline: the web is a fork of "wanderer" (self-hosted trail manager) re-skinned partially as "Trasee Romania". It is an app-shell (bottom tab bar, full-screen map) with NO marketing layer. The home page is a wanderer-branded English template ("Home | wanderer", "Signup or Login", about.md in English). Palette is neutral navy/grey (#242734). Nothing resembles the Cabinet HUB palette yet.

---------------------------------------------------------------------
## 1. Inventory

### 1.1 Routes (src/routes), user-facing only (api/v1 = ~150 +server.ts endpoints, ignored)

| Route | File | Purpose / main components |
|---|---|---|
| `/` | routes/+page.svelte (+page.ts, +page.server.ts) | Logged-out: hero + Search + 3D Threlte diorama (lg only) + about.md + 4 recommended trails + "Signup or Login". Logged-in: hero + feed (FeedCard, EmptyStateFeed) with infinite scroll. |
| `/map` | routes/map/+page.svelte (548 lines) | Full-screen MapLibre explorer: trail_map_results, mobile_shell/mobile_trails_sheet, filter, "Grup Live" (L424), chips. |
| `/map/trail/[handle]/[id]` | routes/map/trail/[handle]/[id]/+page.svelte (563) | Trail on map + trail_info_panel, elevation (map_with_elevation_maplibre), Salvamont card, environment card, street preview. |
| `.../navigate` | same dir /navigate/+page.svelte | Live navigation (GPS, SOS modal, group sheet, peak finder, live elevation). Navbar hidden here (+layout.svelte L~278 `isNavigateRoute`). |
| `.../print` | same dir /print/+page.svelte | Printable trail sheet. |
| `/trail/view/[handle]/[id]` | routes/trail/view/.../+page.svelte (42 lines) | Thin wrapper/redirect to map trail view. |
| `/trail/edit/[id]` (`new`) | routes/trail/edit/[id]/+page.svelte | Trail editor (route_editor, waypoints, photos, Valhalla). |
| `/trails` ("Library") | routes/trails/+page.svelte (291) | Table/list/search of own+shared trails. |
| `/lists/[[handle]]/[[id]]`, `/lists/edit/[id]` | routes/lists/... | List index/detail, list editor. |
| `/profile/[handle]` (+ `/trails`, `/stats`, `/users/[type]`) | routes/profile/[handle]/ | Public profile, feed, stats, followers/following. Has own +layout and +error. |
| `/settings/*` | routes/settings/{profile,account,privacy,notifications,language,map,search,categories,plugins,export,maintenance/similar-trails}/ | 12 settings pages under routes/settings/+layout.svelte. |
| `/login`, `/register`, `/login/redirect`, `/auth/reset`, `/auth/confirm-reset/[token]`, `/auth/confirm-verification/[token]`, `/consent` | routes/... | Auth + GDPR consent. |
| `/install` | routes/install/+page.svelte (332) | iOS (AltStore/IPA) / Android APK / PWA install page, GitHub-release links hardcoded L11-18. The ONLY "App tab" precursor. |
| `/privacy`, `/terms` | routes/privacy, routes/terms | Legal (fetched from /api/v1/legal/[doc]). |
| `/unde/[token]` | routes/unde/[token]/+page.svelte | Shared-location ("where are you") page, 18 raw tailwind palette classes. |
| `+error.svelte` | routes/+error.svelte | Global error (uses `$theme` svg). |

Misc: `.well-known/{nodeinfo,webfinger}` (ActivityPub, fediverse leftovers from upstream wanderer), `service-worker.ts`, `static/md/about.md`.

### 1.2 Navigation structure
- Single global `lib/components/nav_bar.svelte` (383 lines), **fixed bottom tab bar on all widths** (L~78: `fixed bottom-0 inset-x-0 z-45 ... max-w-3xl`). No top header. No desktop nav. Tabs: Trails `/map` (L86), Lists `/lists` (L101), center "+" FAB (create trail/list/import menu L135-155), Library `/trails` (L179), Profile/auth menu (L~190-300: login, theme toggle, "Instaleaza pe telefon" -> `/install` L266).
- Mounted in routes/+layout.svelte (last lines) except `/navigate`; content gets `pb-20` except on map routes (`isFullScreenMapRoute`).
- Footer: `lib/components/footer.svelte` has placeholder `[CONTACT_EMAIL]` (L28-29) and is, as far as the layout goes, not rendered by +layout.svelte (grep: only referenced from pages individually; home page does not render it).
- The home hero says "Welcome to wanderer" - branding conflict with manifest "Trasee Romania" (static/manifest.json L2-3), apple title "Trasee RO" (app.html L13), page titles "| wanderer" (routes/+page.svelte L168, map L378, +error L9).

### 1.3 Design tokens
- **Tailwind 4**: real config is in `src/css/app.css` (`@theme` L12-34), tokens map to `rgba(var(--x))` RGB-triplet CSS vars. **`tailwind.config.js` is a dead v3 leftover** (Tailwind 4 ignores it unless `@config` is declared; not declared) - delete or migrate.
- Vars defined in `src/css/theme.css` (62 lines) under `.light` / `.dark` classes (class strategy; `@custom-variant dark` app.css L10): `--primary` (36,39,52 = #242734, same in both themes!), `--primary-hover`, `--background` (white / 18,20,28), `--content`, `--input-*`, `--menu-*`, `--footer-background`, `--separator`, `--toggle-active`. Only ~20 tokens: **no secondary/accent/gold, no success/warning/danger, no radius/shadow/blur/motion tokens, no type scale.**
- Missing token: `--secondary-hover-inverse`, `--toggle-active` used but not in tailwind.config.js (only in @theme).
- Font: IBM Plex Sans self-hosted (app.css L40-80, woff2 ~55-59KB x5). Icons: FontAwesome 7 free (solid+regular CSS = full webfont, ~100+KB; also used in `<i class=fa-...>` strings built dynamically so it cannot be tree-shaken).
- Components CSS: `src/css/components.css` (141 lines): `.btn-primary/.btn-secondary/.btn-danger/.btn-icon/.tab/.tooltip/.spinner`. `.btn-danger` uses red-500/600 raw; tooltip bg `rgba(36,39,52,.75)` L8.
- Theme switching: `lib/stores/theme_store.ts`; pre-hydration script in app.html L16-26; `<meta name="color-scheme" content="light">` static; **no `<meta name="theme-color">`**; manifest `theme_color #1e2327`, `background_color #ffffff` (manifest.json L8-9).

### 1.4 Hardcoded colors (scan of routes + lib, *.svelte/*.ts, tests excluded)
- **341** `#rrggbb` literals; **453** raw Tailwind palette utilities (`bg-red-500`, `text-emerald-600`, ...); **191** inline `rgb()/rgba()` in .svelte; **64** `dark:` variants (dark mode is token-driven mostly, but palette classes bypass it); **67** inline `style="..."`.
- Top offenders, hex: `lib/live/report_markers.ts` (44), `lib/vendor/maplibre-layer-manager/salvamont-layer.ts` (28), `lib/components/navigation/live_elevation_sheet.svelte` (28), `routes/map/trail/[handle]/[id]/navigate/+page.svelte` (27), `lib/components/navigation/group_sheet.svelte` (25), `lib/components/trail/map_with_elevation_maplibre.svelte` (24; trail palette L170-177 `#3549bb #ff7f0e #2ca02c #d62728 #9467bd #8c564b #e377c2 #373642` = matplotlib defaults), logo svgs `logo_text_two_line_light.svelte` / `logo_text_light_with_version.svelte` (21 each), `lib/vendor/maplibre-elevation-profile/elevationprofile.ts` (14), `lib/live/live_client.ts` (11), `routes/profile/[handle]/stats/+page.svelte` (9), `mobile_selected_trail_card.svelte` (9).
- Top offenders, palette classes: `routes/install/+page.svelte` (29), `routes/settings/account/+page.svelte` (28), `lib/components/navigation/sos_modal_and_banner.svelte` (26), `live_elevation_sheet.svelte` (20), `routes/unde/[token]/+page.svelte` (18), `trail_environment_card.svelte` (17), `waze_nearby_prompt.svelte` (17), `nav_bar.svelte` (16), `settings/maintenance/similar-trails/+page.svelte` (13), `profile/[handle]/stats/+page.svelte` (11).
- Hardcoded brand navy `#242734` as arbitrary Tailwind value in `routes/map/+page.svelte` L309, L320 (`bg-[#242734]`, `focus-visible:outline-[#242734]`) and L522 (CSS `color`). Must become `--primary`.
- Map overlay colors: `vendor/maplibre-layer-manager/layers.ts` L372-412 (`bg:'#000000'`), L440-460 (`bg:'#e6c100'` - yellow); `maplibre_util.ts` L38 `#6b7280`; trail-layer.ts L23 casing `#ffffff`, L36 line `color` param (from the 8-color matplotlib palette above).

---------------------------------------------------------------------
## 2. Feature parity matrix (app/lib vs web)

Legend: OK = present, PART = partial, MISSING.

| App feature (app/lib/routes or components) | Web | Notes |
|---|---|---|
| Welcome / onboarding / tour (welcome_screen, tour_done, components/welcome, tour) | MISSING | No marketing/welcome; `/` is a wanderer template. |
| Map explorer + filters + clusters + chips (map_screen, trail_filter_screen, components/map, search) | OK | routes/map/+page.svelte, trail_search_*. Filter is a modal/sheet, chips present. |
| Global/location search (global_search_screen, location_search_screen) | OK | Search on `/` (+page.svelte L~86-135) with Meilisearch; not in map header on all pages. |
| Trail detail (trail_detail_screen, trail_detail_map_screen, reviews, ascents) | PART | map/trail/... + info panel; `trail_reviews`, `trail_ascents` partly via summit_log/comment; no dedicated pages. |
| Trail create/edit + waypoint create (trail_create_screen, waypoint_create_screen, trail_source_select) | OK | trail/edit/[id] (more powerful than app: bulk edit, merge, duplicate). |
| Navigation (navigation_screen) incl. SOS, group live, peak finder, off-trail alerts | OK | map/.../navigate (large; PWA oriented). SOS: `incoming_sos_screen` equivalent in navigation/sos_modal_and_banner.svelte. |
| Route planner + multi-day planner + trip assistant + packing list (route_planner_screen, multi_day_planner_screen, trip_assistant_screen, packing_list_screen, components/route_planner) | PART / MISSING | route_editor + Valhalla = single-route planner; **no multi-day planner, trip assistant, packing list** (0 grep hits). |
| Saved / lists (saved_screen, list_detail*, components/list, saved) | OK | `/lists`. |
| Community feed with photos, "bravo" (community_screen, components/community: post_card, bravo_pill) | PART | Feed exists only for logged-in users on `/` (FeedCard) - no public "Comunitate" page, no photo-grid, no bravo (likes exist on trails: like_button). |
| "Eu" / me_screen: Carpathian Passport, massif catalog/grid, year card, month strip (components/me) | MISSING | `/profile/[handle]/stats` has charts only; no passport/massifs gamification. |
| Journal (journal_screen), Activity heatmap (activity_heatmap_screen) | MISSING | 0 grep hits. |
| Photo gallery (photo_gallery_screen) | PART | photo_gallery.svelte component in trail panel; no standalone gallery. |
| Notifications (notifications_screen, settings_notifications) | OK | notification components + settings/notifications. |
| Profile + follow + share (profile_*, profile_follow, profile_share) | OK | routes/profile/[handle]/... |
| Settings: account, appearance, categories/subcategories, language, privacy, about, offline regions (settings_*) | PART | Account/privacy/language/categories/map/search/plugins/export OK; **offline regions UI absent** (only `regions` API). No "appearance" page (theme is only a menu toggle). No "about" page. |
| Emergency contact (emergency_contact_screen) | PART | API `/api/v1/account/emergency` exists; UI buried in settings/account. |
| Connected devices (connected_devices_screen) | OK | API `/account/devices`; shown in settings/account (verify). |
| Legal docs (legal_document_screen, consent_screen) | OK | /privacy /terms /consent. |
| Login/register, OAuth (login_screen, register_screen, oauth_provider_buttons) | OK | |
| Update required / server compatibility | N/A | |
| Web-only extras | - | ActivityPub, plugins, API tokens, print view, GPX/TCX conversion, trail merge/duplicate, similar-trails maintenance. Several are "wanderer admin" features that clutter a consumer marketing site. |

Net: Web has ~85% of functional breadth in the *app shell*, but **0% of the marketing/storytelling layer** and is missing: Passport/massifs, journal, heatmap, multi-day planner, trip assistant, packing list, offline regions UI, public Community, About/Download/Why pages.

---------------------------------------------------------------------
## 3. Problems ranked by severity

### Critical
1. **No marketing site / wrong first impression.** `/` is "Welcome to wanderer" + English `about.md` ("self-hosted service ... ActivityPub/Fediverse", static/md/about.md) + "Signup or Login" (+page.svelte L293 untranslated). Brand conflict wanderer vs Trasee Romania (see 1.2). No "De ce?", no screenshots, no store/download CTA on home (only buried in profile menu -> `/install`).
2. **Palette/identity mismatch.** `--primary` is #242734 in both themes (theme.css L2, L33) - dark button on dark background in dark mode (btn-primary invisible-ish; `--primary-hover` 55,60,80). No accent. Brand navy hardcoded in routes/map/+page.svelte L309/320/522. 341 hex + 453 palette classes will not follow a re-theme through tokens alone.
3. **Mobile-style bottom bar on desktop.** Nav is bottom-fixed, `max-w-3xl` at every width (nav_bar.svelte L~78). On a 1440px monitor it is a small centred pill-less bar; unsuitable for a premium multi-section site; hides primary CTAs; no logo/header; contact for SEO crawlers: links are in a bottom bar and the profile menu only.
4. **Home hero layout depends on hard-coded 112px offsets** (`calc(100vh - 112px)`, `top:112px` at +page.svelte L174-180, L212) though there is no 112px header (leftover from upstream top navbar) -> hero is mis-sized / 100vh with a fixed bottom bar; on iOS Safari `100vh` overflows behind URL bar. `lg:max-w-1/2` sections (L240, 250, 286) leave right half empty or overlapped by `fixed -z-10` 3D canvas.

### High
5. **Performance.** Home eagerly (lg, logged-out) imports Threlte+three+3 GLBs (`import("@threlte/core")` L56-58) and two diorama PNGs: `static/models/wanderer_diorama_dark.png` 3.4 MB + `_light.png` 2.0 MB (enhanced:img processes them, but source is huge; LCP candidate). Built client = 37 MB; chunks > 1 MB: `nodes/18.*.js` 1.45 MB, `chunks/Dppstvx0.js` 1.35 MB, `Dn21Dj5S.js` 1.13 MB, `Nem288BM.js` 0.76 MB, maplibre worker 0.52 MB, draco_decoder 0.72 MB (build/client/_app/immutable). `static/images/carpathians/*.jpg` 8 files 94-354 KB each (already deleted in git status -> app assets, fine). `about.md` fetched client-side after mount (L66) + `marked` bundled just for 1 file -> empty "About" on SSR and CLS; should be prerendered/inlined. FontAwesome full webfont CSS (app.css L1-3). `+page.ts` blocks SSR on categories+subcategories+feed+recommend (Promise.all L16-29) for a landing page.
6. **SEO/meta.** `app.html` hardcodes `<html lang="en">` (L2) though default locale is RO (15 locales) - no dynamic lang; no `og:*`, `twitter:*`, canonical, description on `/` (uses bare `<title>Home | wanderer</title>`), `/map`, `/trails`, `/lists`; `MetaTags` component exists (lib/components/base/meta_tags.svelte) but used on only a handful of pages (install, trail view). No `robots.txt`, `sitemap.xml` in static/ or as routes; no JSON-LD (SportsActivityLocation/MobileApplication/Article). `/map` is client-rendered; trail pages are not in a sitemap. `PUBLIC_PRIVATE_INSTANCE` flips whole site behind login (authorization_util.ts L37-45).
7. **Accessibility.** Hardcoded English aria-labels ("Primary navigation" L~76, "Open user menu", "Grup Live" map L424, "Close" in layout) mixed with RO; `<meta color-scheme content="light">`(app.html L14) flipped by script (L24) but SSR flash; `focus-visible:outline-[#242734]` low contrast on dark; text `text-[11px]` tab labels (nav_bar) and `text-content/55` inactive tabs (~3:1 contrast on white) fail WCAG AA; `alt="Empty state"` / `alt="wanderer Diorama"` generic; decorative 3D canvas not `aria-hidden`; no skip link; no `prefers-reduced-motion` handling anywhere (grep) - important before adding motion; heading order `h2` then `h5` in hero (L176-185) skips levels.
8. **Footer is unusable**: placeholder `[CONTACT_EMAIL]` (footer.svelte L28-29), only 2 legal links, not rendered globally; `rounded-t-3xl` w/ `mt-12` plus the fixed navbar overlaps it (pb-20 only).

### Medium
9. **Visual inconsistency**: three button systems (`.btn-primary` rounded-lg, pill chips on /map rounded-full, install page raw `bg-emerald-*`), three iconography sources (FontAwesome `<i>`, inline SVG logos, empty-state SVGs), `rounded-lg/xl/2xl/3xl` mixed with no radius token, shadows ad hoc (`shadow-[0_-2px_16px_rgba(0,0,0,0.08)]` nav_bar L~78). Emerald green appears only on install/nav menu (`text-emerald-600`, nav_bar L~270) - an accidental half-brand.
10. **Clutter**: Map top bar (routes/map/+page.svelte L300-430) stacks search, chips, filter, group-live, layers; Settings has 12 sub-pages incl. plugins/API tokens/maintenance exposed to every user; "+" menu mixes create trail/list/import/from-URL.
11. **Responsive**: Layout assumes phone widths (`max-w-3xl` nav, `max-w-xl` on /install L~57, hero grid only `lg:`). No `md`/`xl` breakpoints for content; map sheet (`mobile_trails_sheet`) is mobile-only so desktop uses a different path; no container max width system (`max-w-7xl`) across pages. Footer grid `grid-cols-2 md:grid-cols-3` with p-12 is cramped at 360px.
12. **Empty/loading/error states**: Good primitives exist (skeleton_card/list_item/table, empty_states/*, page_loading_bar, +error.svelte, profile +error) but home trails block shows an "Empty state" svg (L265) with no copy/CTA and backend outage returns silent `[]` (+page.ts L33-38) -> a landing page that looks broken. Map has `markerError` flag (map L293) - verify it is rendered. Feed infinite scroll has no end-of-list/loading indicator (+page.svelte L~140-165, `onScroll` polling `offsetHeight`).
13. Install page (routes/install/+page.svelte): 16 KB single file, 29 palette classes, GitHub URLs hardcoded L11-18 (should be config/env), `TEST_TRAIL_URL` debug constant L19 shipped to prod, iOS "unsigned IPA"/AltStore flow explained inline - will need to be re-skinned as the App tab, with real store badges once available.

### Low
14. Dead `tailwind.config.js`; `<meta apple-mobile-web-app-status-bar-style=black-translucent>` with light content; manifest `theme_color` #1e2327 not tied to palette; Dicebear avatar fallback fetched from third party on search (+page.svelte L~96, privacy + latency); i18n keys with RO text embedded as `default:` fallbacks in nav (e.g., "Instaleaza pe telefon") bypass locale files.

---------------------------------------------------------------------
## 4. Proposed site map / IA

### 4.1 Top navigation (desktop top header, glass; mobile = existing bottom bar retained for the "app" routes only)
`Acasa` | `Harta` | `Aplicatia` | `Comunitate` | `Trasee` (library/search) | (right) `Cont/Autentificare`, theme toggle, language, primary CTA `Descarca aplicatia`.
Secondary (footer): De ce?, Functii, Siguranta (SOS/Salvamont), Cum functioneaza, Blog/Ghiduri (later), Contact, Confidentialitate, Termeni, Despre.

### 4.2 URL map
```
/                 Landing (marketing)
/harta            (alias of current /map; keep /map as canonical -> add redirect)
/aplicatia        App tab: features, screenshots, download (absorbs /install)
/comunitate       Public photo feed
/de-ce            (optional deep page of "De ce?" for SEO; same content as landing section)
/siguranta        SOS, Salvamont, live group, off-trail alerts
/trasee, /lists, /profile/*, /settings/*, /trail/*  unchanged (product area)
/despre, /contact new small pages
/sitemap.xml, /robots.txt   new server routes
```
Route groups to split chrome: `routes/(site)/` (marketing, top header + footer, SSR/prerender) vs `routes/(app)/` (map, trail, settings; keeps bottom bar + full-screen map). Use `+layout.svelte` per group instead of the single global one (currently +layout.svelte decides via `isFullScreenMapRoute`/`isNavigateRoute`).

### 4.3 Landing sections (order) and implementation
| # | Section | Content | Files to create/change |
|---|---|---|---|
| 1 | Hero | Headline RO ("Muntii Romaniei, in buzunar"), subline, 2 CTAs (Descarca / Deschide harta), search box, background = real photo or MapLibre flyover with new style; phone mockup with app screenshot | `routes/(site)/+page.svelte` (replace routes/+page.svelte), `lib/components/site/hero.svelte`, reuse `base/search.svelte`; drop Threlte diorama or lazy-load only on `(min-width:1280px)` + `prefers-reduced-motion: no-preference` |
| 2 | **De ce?** (why hike) | 4-6 benefit cards: sanatate/minte, liniste, siguranta (Salvamont/SOS), comunitate, descoperire, offline. Gold accent numbers/icons | `lib/components/site/why_section.svelte`; copy in `lib/i18n/locales/ro.json` (+en) under `site.why.*`; no external data |
| 3 | Product tour | 3-4 alternating feature rows (Harta+filtre, Navigare+SOS, Planificator, Pasaportul Carpatic) with app screenshots / short loops | `lib/components/site/feature_row.svelte`; screenshots in `static/site/` (webp/avif via `enhanced:img`) |
| 4 | Live map teaser | Interactive map (non-scroll-hijacking, "Click to explore") with trail clusters using new style | `lib/components/site/map_teaser.svelte` wrapping `trail_map_results.svelte`/`maplibre_util.ts`; lazy-import maplibre via IntersectionObserver |
| 5 | Popular trails | 4-6 `TrailCard`s from `trails_recommend` (already loaded in +page.ts) with skeleton + error fallback (prerendered cache) | reuse `trail/trail_card.svelte`; fix `+page.ts` to not block on feed/categories |
| 6 | Community preview | 6-9 photo masonry from public feed | `lib/components/site/photo_wall.svelte` using `feed_store.feed_index`, `photo_card.svelte` |
| 7 | Safety | SOS, Salvamont resolver, group live, off-trail | `lib/components/site/safety_band.svelte` |
| 8 | Stats / social proof | Counters (trails, km, users) from API, testimonials later | `routes/api/v1/...` small `/stats` endpoint or static JSON |
| 9 | Download CTA | Platforms (iOS/Android/PWA), QR, version | shared `lib/components/site/download_cta.svelte` (reuse logic from routes/install/+page.svelte; move URLs to `lib/config/downloads.ts`) |
| 10 | FAQ + footer | Accordion (JSON-LD FAQPage), real footer | `lib/components/site/faq.svelte`, rewrite `footer.svelte` |

### 4.4 Per-tab implementation
- **Harta (/map)**: keep engine (routes/map/+page.svelte, trail_map_results.svelte). Change: add a slim glass top bar on desktop (logo + tabs) overlaying the map; move chips/filter to a floating glass panel; restyle `mobile_trails_sheet` with new tokens; swap hardcoded navy (L309/320/522) for `bg-primary`; use new map style (section 5); desktop: left side panel (trail list) replacing bottom sheet at >=lg.
- **Aplicatia (/aplicatia)**: new `routes/(site)/aplicatia/+page.svelte`; move 332-line install page content into components (`platform_tabs.svelte`, `install_steps.svelte`), keep `/install` as 301 to `/aplicatia#descarca`. Sections: hero w/ device mockup, feature grid (from parity matrix), screenshots carousel (CSS scroll-snap), download block, changelog/version (read from GitHub release API server-side with cache in `+page.server.ts`), FAQ. Add `SoftwareApplication` JSON-LD.
- **Comunitate (/comunitate)**: `routes/(site)/comunitate/+page.svelte` + `+page.ts` calling `feed_index` (public, SSR for SEO) -> responsive masonry (CSS columns 1/2/3/4), lightbox via `photo_gallery.svelte`, author chip -> `/profile/@handle`, bravo/like (`like_button.svelte`), CTA to download/login for posting. Needs API check: `/api/v1/feed` may require auth (feed currently shown only when `page.data.user` at +page.svelte L202) -> add public `scope=public` filter in `routes/api/v1/feed/+server.ts`. Empty/loading: reuse `empty_state_feed.svelte`, `skeleton_card.svelte`.
- **Siguranta, Despre, Contact**: static `(site)` pages composed from the same section components.
- **Profile/"Eu" parity** (later): Passport/massifs page under `routes/profile/[handle]/passport/` reusing `static/data/romania_peaks_v1.json`.

### 4.5 Cross-cutting implementation
1. **Tokens first** (`src/css/theme.css`, `src/css/app.css` @theme): replace navy triplets with the Cabinet palette as RGB triplets:
   - `--primary: 74,145,131` (#4A9183), `--primary-hover: 39,104,93` (#27685D forest), `--surface-sage: 231,240,237`, `--background: 247,250,249` (cream), `--accent: 201,169,110` (gold), `--content: 28,48,44` (ink), `--muted: 95,111,107`.
   - Dark ("warm, slightly dark"): background ~`19,31,28`, surface `27,44,40`, content `231,240,237`, primary `98,176,160` (lighter green for contrast), accent gold unchanged; keep primary != background in dark (current bug).
   - Add tokens: `--accent`, `--success/--warning/--danger` (replace raw red/emerald/amber), `--glass-bg` (`rgba(var(--background),.72)`), `--glass-blur` (14px), `--radius-card` (20px), `--shadow-soft`, `--ease-out`, `--dur-*`, display font (serif/humanist e.g. "Fraunces" or "Bricolage" self-hosted) + keep IBM Plex for UI.
   - Expose in `@theme` (`--color-accent`, `--color-muted`, `--color-surface`, `--radius-*`, `--shadow-*`). Delete `tailwind.config.js`.
2. **Utility classes** in `components.css`: `.glass` (backdrop-blur + 1px border + inner highlight), `.card`, `.btn-gold`, `.section`, `.container-site`, `.reveal` (IntersectionObserver fade/translate) wrapped in `@media (prefers-reduced-motion: no-preference)`; Svelte `use:reveal` action in `lib/actions/reveal.ts`.
3. **Codemod hard-coded colors** (order by offender list in 1.4): map `bg-red-*`->`danger`, `emerald/green`->`primary`, `amber/yellow`->`accent`; hex in navigation sheets/logo SVGs -> `currentColor`/CSS vars; `report_markers.ts`/`salvamont-layer.ts` keep semantic hexes but move to `lib/config/map_colors.ts`.
4. **Chrome split**: new `lib/components/site/site_header.svelte` (glass, sticky, mobile hamburger sheet) used by `(site)` group; keep `nav_bar.svelte` for `(app)` routes only, add desktop variant (left rail at `lg:`) so desktop users of the product are not stuck with a phone bar.
5. **SEO**: new `routes/sitemap.xml/+server.ts` (static pages + public trails), `routes/robots.txt/+server.ts`; `<html lang>` set in `hooks.server.ts` via `transformPageChunk` replace `%lang%`; per-page `MetaTags` with og:image (generate 1200x630), twitter card, canonical, hreflang for ro/en; JSON-LD components; prerender `(site)` pages (`export const prerender = true` + hydrate dynamic bits client-side).
6. **Perf**: lazy-load maplibre/three behind IntersectionObserver; convert diorama PNGs (5.4 MB) to AVIF/WebP <200 KB or drop; replace `about.md` fetch with static i18n; use `enhanced:img` + `loading=lazy`; subset FontAwesome to used icons (or Lucide inline SVG); preload display font only; `+page.ts` for landing: `prerender` + client-side hydration of dynamic cards.
7. **A11y**: add skip link, `lang` attr, i18n all aria-labels, contrast-check gold on cream (#C9A96E on #F7FAF9 ~2.2:1 - use gold only for decoration/large text, ink for text), min 12-13px labels, focus ring token `--ring` = forest, `prefers-reduced-motion` global guard.
8. **Branding**: choose one name (Trasee Romania vs wanderer) and update `<title>` templates (+page L168, map L378, +error L9), manifest, logos (`lib/components/logo/*`, `static/imgs`, `static/svgs`), `[CONTACT_EMAIL]`.

---------------------------------------------------------------------
## 5. Map style on web

- Registry: `lib/vendor/maplibre-layer-manager/layers.ts` L52 `baseMapStyles`: `"OpenFreeMap": "/styles/ofm.json"` (default, `defaultMapState.base` L597), plus inline raster specs OpenTopoMap, OpenHikingMap, CyclOSM, (and satellite/others further down). Switcher UI: `lib/components/map/style_switcher.svelte` + `vendor/maplibre-style-switcher/style-switcher-control.ts`; user default via settings/map page. `static/styles/otm.json` (555 B) is an unused/legacy raster stub.
- Default vector style: `static/styles/ofm.json` (90 KB, 209 layers, OpenMapTiles schema, source `https://tiles.openfreemap.org/planet`, hillshade DEM `https://tiles.mapterhorn.com/tilejson.json` L7-12, glyphs `tiles.openfreemap.org/fonts`). It is a minified copy of the OSM "Liberty"-like classic style with OSM-standard colors. Size guard test: `lib/util/static_assets_budget.test.ts` (ofm.json < 95 KB; keep under budget, minify).
- Current key colors to replace (from the file): `background` #f1f3f0; `landcover_park` #c5e0b0; `water` #aad3df; `national_parks` line rgba(154,199,136,1); `building` #dad5cf..#d9d0c9, outline #9A918A; `landuse_*` greys/pinks (`#ebdbe8`, `#e0dfdf`, `#ffd6d1`, ...); `hillshade` exaggeration 0 at z7.5 -> 0.5 at z9.5; road/path/label layers unchanged OSM defaults.
- **What to change for the new palette** (create `static/styles/trasee.json` derived from ofm.json, then point `baseMapStyles` default to it; keep ofm.json as fallback):
  - `background` -> cream-sage `#EEF3F0` (between #F7FAF9 and #E7F0ED).
  - Landcover wood/grass/park (`landcover_classes`, `landcover_park`, `landcover_subclasses`, `national_parks*`) -> sage/green ramp: grass `#DDEAD9`, wood `#C9DDCB`, park `#CFE3D2`, protected-area line `#4A9183` @ .6.
  - `water`/waterways -> desaturated teal `#BFDAD8` (river line `#9CC7C4`) to harmonise with #4A9183.
  - `landuse_residential/commercial/industrial` -> warm greys/cream `#EDEBE4` / `#E8E4DA`; buildings `#E3DDD0` outline `#CFC6B4`.
  - Roads: motorway/trunk/primary fill warm gold-tinted `#E8D7B0`/casing `#C9A96E` (use gold sparingly); secondary/tertiary `#FFFFFF` casing `#D9D4C7`; paths/tracks (hiking relevant) dashed `#8A6F3B` / forest `#27685D` at z>=13 and slightly thicker - this is the most valuable change for a hiking product.
  - Labels: text `#1c302c` ink, halo `#F7FAF9`; place/peak labels muted `#5f6f6b`; mountain peak symbol/ele labels in forest.
  - Hillshade: increase presence (`hillshade-exaggeration` 0.35 at z6 -> 0.6 at z11), `hillshade-shadow-color` `#27685D`@low alpha / `#3B4A45`, highlight `#FFFFFF`; add `contour` lines if available.
  - **Dark map variant** (`trasee-dark.json`) for `.dark`: background `#142320`, water `#1E3A3A`, wood `#1B3329`, roads `#2F4A44`, labels `#E7F0ED`, paths `#C9A96E`. Hook into theme: in `style-switcher-control.ts`/`layers.ts` choose by `$theme` (currently the style does NOT follow dark mode at all -> bright map in dark UI).
- Overlays/markers to restyle with tokens: trail polylines (`trail-layer.ts` L23 white casing, L36 color; palette array in `map_with_elevation_maplibre.svelte` L170-177 -> forest `#27685D`, green `#4A9183`, gold `#C9A96E`, ink, plus 4 harmonised accents), cluster circles (`cluster-layer.ts`), Salvamont (`salvamont-layer.ts` 28 hex), live report markers (`live/report_markers.ts` 44 hex), elevation profile (`elevationprofile.ts` 14 hex), user-location puck (`vendor/maplibre-user-location`), POI overlays `layers.ts` L372-460 (`#000000`, `#e6c100`). MapLibre canvases cannot read CSS vars -> read tokens via `getComputedStyle(document.documentElement)` once in a `lib/config/map_colors.ts` and rebuild on theme change.
- Controls (zoom, fullscreen, reset-view, style switcher) are in `lib/vendor/maplibre-*`: add `.glass` class and token colors to their injected DOM/CSS (maplibre-gl CSS `.maplibregl-ctrl-group` override in `components.css`).
- Mobile app parity: app uses its own style (look at `app/lib/components/map` and app map style asset) - generate both from one JSON source to keep web/app identical; recommended single source `design/map/trasee.style.json` + build script writing `web/static/styles/trasee.json` and the app asset.
- Perf notes: ofm.json is fetched same-origin (good, cacheable); tile hosts are third-party (openfreemap, mapterhorn) - consider self-hosting/pmtiles for Romania extract for reliability + branding; set `maxzoom`/`maxTileCacheSize`; remove unused `otm.json`.
