# Site vs canvas: visual fidelity audit (2026-11-26)

Scope: live site https://maps.skillfy.ro against the canvas boards W0-W9 and M02. Report only; no repo file was edited except this report and the screenshots.

How it was captured
- Canvas: `board2png.sh`, desktop boards at 1440 wide and the board's own height (the brief said 1280x1800, which crops the 1440 boards, so full size was used). W06/W08/W09 at 390 wide.
- Site: headless Chrome with `--accept-lang=ro-RO` (plain `--lang=ro-RO` is not enough, see issue 3) at 1440 wide, and Playwright with system Chrome for 390 px mobile emulation, dark mode and the map timing. Headless Chrome cannot go below 500 px window width, so mobile shots come from Playwright.
- Read-only: no sign-in, no form submitted, no `/live/sos` call. The family page was opened with an invalid token only.
- Screenshots: `docs/superpowers/research/2026-11-26-audit/vf/shots/W/<Board>_canvas.png` and `<Board>_site.png`. Extra files: `*_site_dark.png`, `*_site_mobile.png`, `W01WebHarta_site_t{1..12}s_run{1,2}.png` (load timeline), `W02WebTraseu_site_detalii.png`, `Register_site.png`, `NotFound_site.png`.
- The deployed site is older than the working tree: `web/static/svgs/logo_mark_light.svg` in the working tree is already the new green app icon, but the live file (Cloudflare HIT, `max-age=14400`) is the old one. All "Site today" notes describe what is live.

Summary of status (11 boards plus 5 extras = 16 items)

| Status | Count | Items |
|---|---|---|
| Matches | 0 | none |
| Partial | 5 | boards: W8 Familie, W9 Navigare, M02 Vezi plecarea; extras: header, dark mode |
| Different | 11 | boards: W0 Acasă, W1 Comunitate, W2 Hartă, W3 Traseu, W4 Aplicația, W5 Siguranță, W6 Intră, W7 Mobil; extras: /register, 404, footer |
| Missing | 0 | no page is missing, but many sections inside the pages are |

---|---|---|
| Matches | 0 | none |
| Partial | 5 | W8 Familie, W9 Navigare, M02 Vezi plecarea, header, dark mode |
| Different | 10 | W0 Acasă, W1 Comunitate, W2 Hartă, W3 Traseu, W4 Aplicația, W5 Siguranță, W6 Intră, W7 Mobil, /register, 404, footer (footer and 404 counted among extras) |
| Missing | 0 | no page is missing, but many sections inside the pages are |

(Boards: 8 Different, 3 Partial. Extras: register, 404, footer Different; header, dark mode Partial.)

---

## Global: header (all pages)

Files: `web/src/lib/components/nav_bar.svelte`, i18n keys `site-nav-*` in `web/src/lib/i18n/locales/ro.json:903-910`, mounted in `web/src/routes/+layout.svelte`.

| Item | Canvas | Site today | Fix |
|---|---|---|---|
| Logo | Hand-drawn wordmark "hiiko" (continuous line, ink `#142420`), about 90x36 px at 1440 | 28 px line-mountain icon + bold text "hiiko" (Figtree). Below 420 px the text is hidden and only the icon shows. On `/login` the card shows a very faint wordmark (almost white on white) | Replace icon+text with `web/static/brand/hiiko_wordmark.svg` (or `lib/components/logo/logo_text.svelte`), `currentColor` = ink, height 32. Keep it visible at 390 px (canvas W06 shows it). Fix the near-invisible wordmark on login/register |
| Nav labels | Hartă · Trasee · Comunitate · Siguranță · Aplicația, centred, 15 px/600, ink | Hartă · Aplicația · Comunitate, right-aligned. "Trasee" and "Siguranță" are missing (Siguranță is only in the footer / account menu) | Five links in the canvas order and centred. Hartă `/map`, Trasee `/trails` (or `/map` list if `/trails` needs login), Comunitate `/comunitate`, Siguranță `/siguranta`, Aplicația `/aplicatia`. Add i18n keys `site-nav-trails`, reuse `site-nav-safety` |
| Active state | Forest `#1F5A4E` text with 2 px underline | Mint pill `bg-mint` | Underline, no pill (`text-forest border-b-2 border-forest`) |
| Right side | "Intră în cont" (text link) + "Descarcă aplicația" (forest pill, white 700 text) | Moon toggle + "Intră" pill | Text link `site-nav-login` = "Intră în cont", pill "Descarcă aplicația" to `/aplicatia`. Move the theme toggle to the footer or account menu (canvas has none). Logged-in avatar menu can stay |
| Height | about 76 px | 64 px | `h-[76px]`; update `min-h-[calc(100dvh-4rem)]` in `+layout.svelte` and the map offsets |
| Mobile (390) | Wordmark left, round hamburger right | All three labels, moon and pill squeezed in one row at 13 px | Under `md`: wordmark + round 40 px hamburger button opening a sheet with the 5 links and the two actions |
| Old leftovers | none | Font Awesome in the account menu (`fa-solid fa-user`, `fa-route`, `fa-list`, `fa-book-atlas`, `fa-cog`...). English fallback strings `"Library"`, `"Dark mode"`, `"Light mode"` | Replace with the inline SVG line icons used elsewhere (stroke 2, round caps). Add RO keys for the three defaults |

## Global: footer

File: `web/src/lib/components/footer.svelte` (modified, uncommitted), mounted in `+layout.svelte`.

| Canvas | Site today | Fix |
|---|---|---|
| One slim row on white: left "hiiko · trasee și siguranță în Carpați", right "Urgențe: 112 · Salvamont: 0725 826 668", 1 px top border, 13-14 px `#5E6F69` | Dark 4-column block (`bg-footer-background`, ink `#142420`) with logo, tagline, Explorează, Legal, Contact. Contact shows the literal placeholder `[CONTACT_EMAIL]` (footer.svelte:100-103, also asserted in `rd9_layout_home.test.ts:76`) | Replace with the slim row. Keep Politica de confidențialitate and Termeni as small links in the middle or left. Remove the `[CONTACT_EMAIL]` placeholder now (use a real address or drop the Contact column); a literal bracket placeholder is visible to every visitor. `mt-16` gap above the footer should go (canvas has none) |

## Global: dark mode (`--force-dark-mode` equivalent via `colorScheme: dark`)

Files: `web/src/css/theme.css` (dark tokens, footer `15,26,23`). Status Partial: the canvas defines no dark theme, so there is nothing to match; the site dark theme works, the hiiko greens are kept and there is no gold or blue. Problems seen: trail cards without a photo still use the old navy round logo on `bg-[#2C2F3A]` (`trail_card.svelte:85`); the map is the same light map (no dark style). Fix: use the new green app icon on `bg-secondary-hover` for the placeholder; optional later: dark map style.

## Global: 404 / error page

File: `web/src/routes/+error.svelte`. Status Different.

| Canvas | Site today | Fix |
|---|---|---|
| No 404 board. Rules: plain Romanian, one primary action, no jargon | Grey clipboard-with-sad-face illustration (`assets/svgs/empty_states/error_light.svg`, old app art), big "404", English "Not Found" (message comes from SvelteKit), English link text "View on the original instance", alt "Default error img", `style="font-size: 4rem"` | Own copy: title "Nu am găsit pagina" + one line "Linkul poate fi vechi sau scris greșit." + primary forest pill "Înapoi la hartă" (`/map`) and a text link "Acasă". Use the hiiko relief illustration or just the app icon. Map status codes to RO strings (404, 403, 500) instead of `page.error.message`. Translate the "original instance" link |

---

## W0 WebAcasa, `/`  (status: Different)

Files: `web/src/routes/+page.svelte` (519 lines), `lib/components/prelaunch/prelaunch_banner.svelte`, `prelaunch_photos.ts`, `lib/components/trail/trail_card.svelte`, `lib/components/profile/feed_card.svelte`. Shots: `WebAcasa_canvas.png`, `WebAcasa_site.png`, `WebAcasa_site_dark.png`.

Canvas section order: header, rounded hero photo card, stats row, "De ce hiiko" 8 cards, "Toată harta, și pe web" mint card, "Ce au văzut alții săptămâna asta" 4 photo cards, dark "Ia muntele cu tine. Gratuit." app block, "Întrebări" FAQ, slim footer.
Site order: full-bleed dark hero with safety card, 3-photo strip, "De ce?" 5 cards, "Salvamont în cifre" box, "Aplicația mobilă" box, "Din comunitate" 4 trail cards, big empty gap (page min-height), dark footer.

| # | Difference | Fix spec |
|---|---|---|
| 1 | Hero. Canvas: inset rounded photo card (margin 32 px left/right, radius about 40 px, height 640), Bucegi ridge photo, headline "Găsește traseul. Întoarce-te acasă." 76 px/800/-0.02em white, sub "Trasee marcate din Carpați, cu hărți care merg fără semnal și un buton SOS care te ajută și când nu ai rețea.", pill search "Un munte, o cabană sau un oraș" with inner forest "Caută" button (52 px tall). Site: full-bleed sunset photo with dark gradient (`from-[#0F1A17]/85`), badge "Gratuit · Hărți offline", headline "Munții României, pe o hartă pe care te poți baza", square search box without button, two buttons "Deschide harta" / "Vezi aplicația", and a white safety card on the right | Rewrite hero to the canvas: `rounded-[40px] overflow-hidden mx-8 mt-6`, photo = the Bucegi ridge entry of `PRELAUNCH_PHOTOS` (338f... ridge), gradient only bottom (`from-black/55 via-transparent`), left-aligned text at the bottom. Remove badge, the two buttons and the safety card. Search: `rounded-full bg-white h-16 pl-14 pr-2`, search icon left, button "Caută" `bg-forest rounded-full h-12 px-6`; submit goes to `/map` with the query. Keep photos temporary as required |
| 2 | Stats row missing. Canvas: 4 columns, number 56 px/800 tabular + 15 px `#5E6F69` caption: "7 247 / intervenții Salvamont în 2025, cu 11% mai multe decât în 2024", "8 025 / oameni ajutați de salvamontiști într-un singur an", "112 / la un tap, cu coordonatele tale gata de citit", "0 semnal / de care ai nevoie ca să vezi unde ești pe hartă". Below: 1 px `#E1E7E3` line | New section under hero, `max-w-[1440] px-[88px] py-12 grid grid-cols-4`. Move the existing Salvamont numbers (keys `site-salvamont-*`) here; delete the "Salvamont în cifre" card. Keep the source link as small text under the row |
| 3 | "De ce hiiko". Canvas: eyebrow "DE CE HIIKO" (forest, 13 px, tracking), h2 "Ca să nu te lase telefonul tocmai când ai nevoie." 56 px, right-hand note "Funcții de siguranță care merg și fără semnal. Pentru urgențe sună mereu 112.", 8 cards in a 4x2 grid on `#F4F6F3` (radius 24, no border), 40 px white round icon chip with forest line icon, 22 px/800 title, 16 px body, pill chip "Merge fără semnal" (`#E3EEE9`, forest 700, 12.5 px) on 7 of 8 cards (card 4 has none). Site: eyebrow "SIGURANȚĂ PE MUNTE", h2 "De ce?", 5 white bordered cards in 3 columns, red/forest FA icons in square chips, no chips | Replace `safetyCards` (line 34-70) with the 8 canvas cards. Copy from `WebAcasa.dc.html` (titles: Coordonatele tale, gata de citit la telefon · Apeși o dată. Te aud cei din jur, chiar fără semnal · Îți arătăm unde prinzi semnal pentru 112 · Salvamontul potrivit, la un tap · Te anunțăm dacă ieși de pe potecă · Grupul tău, mereu pe hartă · Harta e deja în telefon când pleci · Afli de pericole înainte să ajungi). Card `bg-[#F4F6F3] rounded-3xl p-7`, no border. Icons as inline SVG (map-pin, volume, signal, phone, trend-up, users, download, alert-triangle), forest, in `w-12 h-12 rounded-full bg-white`. Not red: icons are forest in the canvas (red only for SOS). Remove `tone="sos"` pink chips |
| 4 | "Toată harta, și pe web" mint block missing (`#E3EEE9` rounded 40, text left "Planifiește de pe laptop, cu filtrele din aplicație: Lângă mine, Cu trenul, Ușor, Sub 4 ore. Salvezi aici, îl găsești în telefon.", dark pill "Deschide harta", right a map illustration with chips Cu trenul / Ușor / Sub 4 ore, forest clusters 18 and 6, forest route + dotted alt) | Add section. Build the illustration as an inline SVG from the canvas source (same SVG as app map screens: bg `#EEF2EC`, terrain `#DDE9DF/#CFE0D2`, route white casing 9 px + forest 5 px, dotted `#4A9183`) |
| 5 | "Ce au văzut alții săptămâna asta" 4 portrait photo cards (title bottom-left white, "Ioana M. · ♥ 128"), link "Toată comunitatea" top-right. Site has "Din comunitate": 4 trail cards (TrailCard) with route thumbnails and, for trails without photo, the OLD navy round logo (white mountains on `#242734`); the cards show raw tag chips, Drumeție/Greu rows with FA icons | Replace with the canvas photo cards. Data source: community photos (see W1). Until photos exist, use the 4 prelaunch photos. Heading + link "Toată comunitatea" to `/comunitate`. Trail placeholder: new green icon (see issue 4 of ranked list) |
| 6 | App block "Ia muntele cu tine. Gratuit." dark `#142420` rounded 40, green 56 px app icon, text, two white pills App Store / Google Play, phone mock with photo at the right. Site: white bordered "Aplicația mobilă" box "Ia harta cu tine pe munte" with 3 check rows and buttons "Descoperă aplicația" + raw i18n key `install-on-phone` shown as text | New dark block on the canvas model; same block reused on W4 and W1 (make it a component `app_cta.svelte`). Fix the missing key `install-on-phone` (not in ro.json or en.json) |
| 7 | FAQ "Întrebări": h2 left, 4 Q/A rows right (Costă ceva? / Merge fără semnal? / Înlocuiește 112? / Pot merge cu trenul?) with hairline separators. Missing on site | New section, `<details>`-free static list (canvas shows all answers open). Text in `WebAcasa.dc.html` |
| 8 | 3-photo strip under the hero is not in the canvas | Remove (the photos move into hero/community cards) |
| 9 | Big empty band above the footer when content is short (layout `min-h-[calc(100dvh-4rem)]`) | Fine once the page is full length; check on 1440x900 |
| 10 | FA icons (`fa-mountain-sun`, `fa-map-location-dot`, `fa-mobile-screen-button`, `fa-arrow-*`, `fa-tower-broadcast`, `fa-phone-volume`, `fa-house-medical`, `fa-comment-sms`, `fa-sun`, `fa-kit-medical`, `fa-check`, `fa-download`) | All to inline SVG |
| 11 | Buttons are `rounded-xl` rectangles (`min-h-12 px-6 rounded-xl`) | Pills: `rounded-full h-[52px]` |

## W1 WebComunitate, `/comunitate`  (status: Different)

Files: `web/src/routes/comunitate/+page.svelte` (470 lines), `lib/components/profile/feed_card.svelte`, `lib/components/photo_card.svelte`. Shots `WebComunitate_*`.

| # | Canvas | Site today | Fix |
|---|---|---|---|
| 1 | No banner. Title "Comunitate" 72 px/800, sub "Poze de pe munte, fiecare legată de traseul pe care a fost făcută." | Banner photo (Bucegi ridge, 170 px tall), title "Comunitate" 36 px, sub "Ture publicate și starea traseelor de la cei care au fost recent pe munte." | Remove banner; title 72 px; new sub copy |
| 2 | Filter chips on the right, aligned with the title: "Lângă mine" (dark `#142420` selected), "Recente", "Prieteni" | Chips under the sub: "Din țară" (forest selected), "Aproape", "Prieteni" | Rename to Lângă mine / Recente / Prieteni; selected = ink pill, others white with `#E1E7E3` border; right-aligned |
| 3 | Masonry of photo cards (3 columns, 284 px wide, radius 28, white "Vezi traseul" pill bottom-right on the photo, title + "♥ 342" row, caption "Andrei P.: Plecați devreme, la 6 e liniște.") | One trail card with a black route line on a grey-lilac relief thumbnail, then "Deschide pe hartă" | Make the page a photo feed: card = photo + `Vezi traseul` pill + title + likes + 2-line caption. Backing data: user photos tied to a trail (Wave M photos). If no photos exist yet, show the prelaunch photos (flagged temporary) so the page is not empty |
| 4 | Right column: card "Cele mai urcate săptămâna asta" (`#F4F6F3`, 4 ranked rows: number in `#4A9183`, trail name, "86 de ture · Bucegi") and dark card "Pune și tu o poză" with white pill "Descarcă aplicația" | Missing | Add both; the ranking comes from tour counts per trail over 7 days (needs a small query or a static placeholder labelled as sample until the data exists) |
| 5 | Layout: content 88 px from the left, right column 340 px at x=1012 | Single 6xl column | Grid `grid-cols-[1fr_340px] gap-10` |

## W01WebHarta, `/map`  (status: Different)

Files: `web/src/routes/map/+page.svelte`, `lib/components/trail/trail_map_results.svelte`, `trail_search_bar.svelte`, `trail_result_controls.svelte`, `lib/components/mobile_shell/mobile_trails_sheet.svelte`, `mobile_selected_trail_card.svelte`, `lib/vendor/maplibre-layer-manager/{layers,cluster-layer,trail-layer}.ts`, `web/static/styles/ofm.json`. Shots `W01WebHarta_canvas.png`, `W01WebHarta_site_t*s_run*.png`, `_site_dark`, `_site_mobile`, `_site_search`.

| # | Canvas | Site today | Fix |
|---|---|---|---|
| 1 | Left 420 px panel: search "Bucegi" with clear, chips (Lângă mine, Cu trenul selected forest, Ușor, Sub 4 ore), header "64 de trasee în Bucegi" + sort "Cele mai bune", list of cards (112x88 photo with difficulty chip Greu/Mediu/Ușor, title, "★ 4,8 (312) · din Bușteni", "12,4 km · ↑1 420 m · 6 h 10", bookmark icon) | Floating search pill over the map, chips Filtrează / Sorteazează / Grup, bottom sheet "48 Trasee" (desktop too). English-origin chips are the old ones the owner wants gone | Desktop (>=1024): left panel as in canvas, map on the right; list uses the trail card with photo thumb. Replace the three chips with the canvas quick filters: Lângă mine, Cu trenul, Ușor, Sub 4 ore (all map to existing filters). Move "Filtrează" to an icon button in the search field, drop "Grup" from this row (Grup is in navigation) |
| 2 | Map style: soft hiiko relief (bg `#EEF2EC`, terrain `#DDE9DF/#CFE0D2`, contours, serif labels for peaks), forest clusters (`#1F5A4E`, white ring, white number), route white casing + forest line, dotted alt route, peak = ink triangle + label | OpenFreeMap "liberty-like" colourful style (`/styles/ofm.json`, 209 layers): pink/purple country borders, grey forest patches, Hungarian/Serbian/Cyrillic labels (Magyarország, Србија), **near-black navy cluster bubbles `#242734`** (`cluster-layer.ts:57`), black hiker icon pins, black "50 km" scale box. Trail page uses OpenTopoMap/Mapterhorn topo with a **blue route** | Use the app style `app/assets/map/wanderer_light.json` (72 layers) as `web/static/styles/hiiko.json` with `__SPRITE_URL__/__GLYPH_URL__/__TILE_URL__` filled for the web (own domain), make it the default in `layers.ts:56`. Cluster circle `#1F5A4E`, `circle-stroke-color #fff` 2 px, text white 700. Pin icons forest. Route: white casing 9 px + `#1F5A4E` 5 px. Labels in Romanian (`name:ro` first, no `name:hu/sr` fallbacks; Latin only) |
| 3 | Floating buttons top-right: "Straturi", "3D" (white pills with icon+word), top-centre dark pill "Caută în zona asta"; bottom-left scale "1 km"; bottom-right zoom +/- and locate | Round icon-only controls top-right (north, locate, layers) with no labels; no "Caută în zona asta" pill; no zoom buttons | Add the labelled pills; add the dark pill `bg-[#142420] text-white rounded-full h-[42px]` that appears after a pan |
| 4 | Selected trail: popup card on map "1 din 2" (photo 130 px, Greu chip, title, rating line, "12,4 km ↑1 420 m 6 h 10", forest "Vezi traseul" + bookmark) | Not seen on desktop (bottom sheet) | Port the mobile selected-trail card layout to a map popup on desktop |
| 5 | Header: see global (5 labels) | Header shown | see global |
| 6 | Dark mode: not in canvas | Same light map in dark UI | Optional |
| 7 | Mobile (390): not in a W board; app map screen is the reference (`AppHarta`) | Works, search pill + 3 chips + bottom sheet "48 Trasee"; attribution pill very large (wraps to 2 lines) | Shrink attribution to the `compact` MapLibre control |

Map load time (cold, no HTTP cache, new Chrome context per run, 1440x900, wired connection, headless with software GL; two runs, screenshots every 1 s)
- Run 1: `ofm.json` requested 1.56 s after navigation start; TileJSON 1.74 s; first z6 tiles 1.82 s; `search/trails` 1.80 s; sprite from maptiler 1.87 s; glyphs 1.90-1.93 s; **cluster request 1.93 s**; `search/multi` 1.96 s.
- Run 2: `ofm.json` 0.45 s; TileJSON 0.60 s; tiles 0.67-0.70 s; sprite 0.63 s; glyphs 0.73-0.75 s; **cluster request 0.81 s**.
- Visible result: the screenshot taken about 1 s after load already shows the base map and all cluster bubbles; place labels (Cluj-Napoca, Moldova) finished by about 3-4 s (the `t2s` frame lacks some labels, `t4s` is complete). So **about 1.5-2.5 s to base map + clusters here**.
- I could not reproduce the owner's 8 s. On this machine the page is fast; the owner's slow case is therefore the device, not the network: JS parse of about 2.5 MB raw (578 KB compressed measured), the 209-layer style on a phone GPU, and the sequential request chain below. Re-test on the phone before declaring fixed.
- Total transferred on `/map` first paint: 2.77 MB (about 1.1 MB is six z6 vector tiles of 130-220 KB, 313 KB the maptiler sprite PNG, about 700 KB 14 glyph PBFs, about 578 KB JS compressed).

Causes visible in code
1. No bundle splitting: `web/vite.config.ts` has no `manualChunks`; MapLibre (one 251 KB br chunk `ujQV5Ela.js`, 1.35 MB raw) plus `map_with_elevation_maplibre.svelte`'s 30 imports (elevation profile, graticule, layer manager, three.js scene support, `ssr.noExternal: ['three']`) load on `/map`. Lazy-import the elevation/3D/graticule controls and only mount them on the trail page.
2. Wrong style: `/styles/ofm.json` (90 KB, 209 layers, planet-wide OpenMapTiles) instead of the 72-layer hiiko style; Europe-wide z6 tiles are 130-220 KB each because every global layer is requested.
3. Three third-party hosts each cost DNS+TLS and are chained: `tiles.openfreemap.org` (TileJSON `/planet` then tiles then 14 glyph files), `api.maptiler.com` (sprite.json + 313 KB sprite.png, an API host that needs a key and can be rate-limited), `tiles.mapterhorn.com` (TileJSON then DEM). The chain style.json -> TileJSON -> tiles -> glyphs is 4 serial round trips; vector tiles cannot start until the TileJSON returns. Put TileJSON inline (`tiles: [...]` instead of `url:`) and self-host sprite and glyphs.
4. `/styles/ofm.json` is `cf-cache-status: DYNAMIC` with no `Cache-Control` header at all, although `deploy/Caddyfile:70-72` says `/styles/*` gets `max-age=86400`. The live proxy is not applying that rule (or an older Caddyfile is deployed). So every visit re-downloads the style. Confirm the deployed Caddyfile, then add a Cloudflare Cache Rule for `/styles/*`, `/sprites/*`, `/fonts/*`.
5. Cluster request timing: in run 1 the cluster fetch (1.93 s) went out after the glyph batch, in run 2 before (0.81 s), so it sometimes waits for the style `load`. Start `search/trails/cluster` at mount, not on map load.
6. App-level console error on every map page: `Error: An image named "direction-caret" already exists` (`addImage` called twice from `CaretLayer`); on the trail page one XHR returns 500. Guard with `map.hasImage`.

## W02WebTraseu, trail page  (status: Different)

URL used: `/map/trail/@romania/4szcbdvd4b7q6xb` (Bușteni – Poiana Coștilei – Cabana Omu). Old route `/trail/view/...` only forwards here. Files: `web/src/routes/map/trail/[handle]/[id]/+page.svelte` (563 lines), `lib/components/trail/map_with_elevation_maplibre.svelte`, `trail_info_panel.svelte`, `trail_salvamont_card.svelte`, `trail_environment_card.svelte`, `trail_timeline.svelte`, `trailhead_street_preview.svelte`, `lib/components/summit_log/`, `lib/components/comment/`. Shots `W02WebTraseu_canvas.png`, `W02WebTraseu_site.png` (default), `_site_detalii.png`, `_site_mobile.png`.

Structure today: full-screen map, floating top-left and top-right controls, bottom sheet with two tabs "Profil altitudinal" / "Detalii". Canvas: a normal long page with breadcrumbs, photo grid, title, stats, text, reviews, weather, crowd chart, map.

| # | Canvas | Site today | Fix |
|---|---|---|---|
| 1 | Breadcrumb "Trasee / Bucegi / Valea Cerbului" | none | Add |
| 2 | 1 + 4 photo grid (big left 428x316, 4 tiles right), white pill "Toate cele 24 de poze" bottom-right, radius 28 | One 760x320 photo inside the Detalii sheet with "Foto: Andrei Stroe · CC BY-SA 4.0" | Build grid component; 1 photo = full width; none = relief illustration (not the logo) |
| 3 | Difficulty chip "Greu" (`#F8E5E2` / `#8F2219`), "Bucegi · pornești din Bușteni", H1 40 px/800, "★★★★★ 4,8 312 recenzii" link, buttons "Salvează" and "Trimite" (grey pills) | H1 in sheet 48 px, chips "România / Bandă Galbenă / Traseu Local / Cu trenul" as grey outline chips, "Greu" and "Nefinalizat" with FA icons, big heart "0", a green round "⋮" button | Use canvas header block. Drop "Nefinalizat" (internal state) and country chip. Heart -> "Salvează" pill, "⋮" -> "Trimite" |
| 4 | Tag chips: Priveliști, Cu trenul, Apă pe traseu, Cabană, Câini OK (`#E3EEE9`, forest) | grey outline chips | restyle |
| 5 | 4-cell stats box: Lungime 12,4 km · Urcare 1 420 m · Timp estimat 6 h 10 · Tip Dus (24 px/800) | In the profile tab: 5 grey pills (time, length, up, down, "Vârf: 2495 m"); decimal point instead of comma ("11.64 km", "05h 42m") | 4-cell box; RO number format (comma, "5 h 42"), no leading zero |
| 6 | "Despre traseu" paragraph + 3 icon rows (Marcaj / Apă / Iarna) with round tinted icons | Missing as such | Add (data: description + trail attributes) |
| 7 | "Ce zic drumeții": big 4,8, stars, 5->1 bars, "Pe potecă acum" condition chips (Uscat · 14, Noroi · 5, Vânt sus · 3, Ceață · 2), tabs "Cele mai noi / Cu poze", "Scrie o recenzie" outline pill, review cards with avatar, tag chips, "Vezi tura lui X". NOTE the canvas itself shows `??g` and `??r.first` placeholder glitches in the chips/links (board bug, do not copy) | Reviews/comments exist in `lib/components/comment` but are not on the map page | Add section to the Detalii content |
| 8 | "Vremea pe Vf. Omu": 5 day cards (Azi highlighted `#E3EEE9`) | "METEO LA ALTITUDINE & ALERTE SATELIT" block: 2300 m, Temperatură -2.3°C, "Plafon 0°C", "Model Open-Meteo" (dot decimals, mixed jargon) | 5 day cards, RO decimals (-2,3°), plain words ("Vânt pe creastă") |
| 9 | "Când e aglomerat" 14 bars 6-19 h | Missing | Add (needs hourly data; sample only if none) |
| 10 | Route map card with peak label, forest line | Whole page is the map; route is **blue** (`#2563eb`), basemap topo green/brown with hillshade | Forest route (`#1F5A4E` + white casing), hiiko style |
| 11 | Salvamont call row | `trail_salvamont_card.svelte`: bg `#242734` chips/buttons (lines 58, 101), "0-SALVAMONT (0725 826 668)", "Dispecerate locale (3)", "Traseu pe graniță montană" | Ink `#142420`/forest, red only for 112 |
| 12 | Header | The 64 px nav overlaps the map controls: top-left scale bar and top-right "Grup / Pornește" panel are cut off under the header | Offset the controls by header height (`top-[calc(76px+12px)]`) |
| 13 | Old leftovers | `#242734` in `+page.svelte:320` (button), `map_with_elevation_maplibre.svelte:466,1245,1473` (start marker, tooltip), `trailhead_marker.ts:11` (marker colour), `trail_map_results.svelte:356-358` (active tab); `bg-emerald-500` dot (`+page.svelte:312`); FA icons (19 in the page) | Tokens: ink `#142420` / forest `#1F5A4E` / `#E35A4C` only for record dot |
| 14 | Mobile | Map + bottom sheet; tabs work | Canvas has no mobile trail board; follow `AppTraseu` (long page) |

## M02VeziPlecareaWeb, trailhead viewer  (status: Partial)

Files: `web/src/lib/components/trail/trailhead_street_preview.svelte`, `web/src/lib/util/trailhead_marker.ts`. On the trail page the block "LOCUL DE PLECARE / Vezi locul de plecare" exists in the Detalii tab with KartaView thumbnails ("© KartaView contributors (CC BY-SA 4.0)", "10 m · 2017-11-28"). I did not open the modal (a click is a state change in the page, but harmless; skipped to stay strictly read-only), so the modal layout is unverified visually.

| Canvas | Site (from code and thumbnails) | Fix |
|---|---|---|
| White dialog on a grey scrim, title "Locul de plecare", subtitle "Bușteni, parcarea de la Telecabină · Bușteni – Vf. Omu pe Valea Cerbului", round close button; pill "1 / 3 · Parcarea de la Telecabină"; photo area with forest "Mergi înainte" + round back arrow; mini-map inset bottom-right with "Linii verzi subțiri: aici există poze"; credit line "© Mapillary · andrei_ph · iulie 2025 · CC BY-SA 4.0" and blur note | Source is KartaView (credit text differs); uses `bg-[#242734]/85` for the caption (line 422); marker colour `#242734` | Verify the modal at 1440x900 in the repair wave; replace `#242734`; use "Mapillary" credit if Mapillary is the real source (app uses Mapillary per `PUBLIC_MAPILLARY_TOKEN`), keep KartaView credit only where KartaView photos are shown |

## W03WebAplicatia, `/aplicatia`  (status: Different)

File: `web/src/routes/aplicatia/+page.svelte` (143 lines). Shots `W03WebAplicatia_*`.

| # | Canvas | Site today | Fix |
|---|---|---|---|
| 1 | Hero: mint `#E3EEE9` rounded card, eyebrow "APLICAȚIA HIIKO · IOS ȘI ANDROID", H1 "Harta muntelui în telefon, și fără semnal." 56 px, sub, dark pills "App Store" / "Google Play", two phone mockups on the right (map screen with "Vf. Omu · 1 h 20", photo screen "Piatra Craiului") | Photo banner (Piatra Craiului crop), badge "APLICAȚIA MOBILĂ", H1 "Aplicația hiiko pentru munte", sub, 3 buttons ("Instalează pe telefon", "Deschide harta web", "Vezi cum funcționează siguranța") | Rebuild hero; phone mockups as HTML/SVG using the canvas markup (320x640 radius 48, 8 px ink border) |
| 2 | 5 alternating feature rows, each with an illustration card and eyebrow/title/3 check bullets: 01 HĂRȚI "Hărți fără semnal", 02 NAVIGARE "Știi mereu cât mai ai", 03 GRUPUL "Grupul tău, pe hartă", 04 COMUNITATE "Poze pe tot ecranul, legate de traseu", 05 HARTĂ 3D "Muntele în 3D, cu soarele pe el" | 6 small white cards in a grid: Hărți offline, Navigație, SOS și mesaje Bluetooth, Alerte din teren, Alertă de apus, Hartă de iarnă (FA-style icons) | Replace the grid with the 5 rows. SOS has its own page (W5). Drop "Hartă de iarnă pentru pante" unless the owner wants it |
| 3 | Dark closing block "Ia muntele cu tine. Gratuit." with store pills | Mint box "Totul este gratuit, fără abonament" + "Instalează pe telefon" | Shared `app_cta.svelte` |
| 4 | Store badges are plain pills | There is no App Store / Google Play link anywhere (button is "Instalează pe telefon" to `/install`) | Link to real store URLs when published; until then keep a single "Vine curând" state, not a dead link |

## W04WebSiguranta, `/siguranta`  (status: Different)

File: `web/src/routes/siguranta/+page.svelte` (196 lines). Shots `W04WebSiguranta_*`.

| # | Canvas | Site today | Fix |
|---|---|---|---|
| 1 | Hero: dark photo card (Bucegi sunset), chip "Merge fără semnal", H1 "SOS care merge și când nu ai semnal", text "Un singur buton, ținut apăsat 3 secunde...", right white card with red SOS button 124 px, "Ține apăsat 3 secunde", coords "45,4053° N / 25,4612° E", "2 180 m · lângă Cabana Mălăiești" | Photo banner of clouds + pink pill "SIGURANȚĂ ȘI LIMITE", H1 "Cum funcționează siguranța în hiiko" | New hero. The SOS button on the web is a static illustration (not a link, no API call) |
| 2 | "Ce se întâmplă când apeși SOS": 5 numbered steps in a row (1 filled red, 2-5 outlined forest) joined by a line, with "Merge fără semnal" chips | "Instrumente pe traseu": 4 bordered cards (Releu Bluetooth, Coordonate exacte, SMS către contact, Avertizări) | Replace with the 5-step timeline (copy in `W04WebSiguranta.dc.html`) |
| 3 | "De ce contează" `#F4F6F3` block: "Câți oameni au avut nevoie de ajutor pe munte în 2025" 7 247 / 8 025 + source line | "Salvamont în cifre" white card with 2 smaller number boxes | Restyle to the canvas block |
| 4 | "Pregătește-te înainte": 8 checklist cards in 2 columns with checkbox squares (2 checked) | "Limite importante de știut" list with FA info icons | Add checklist (static, not stored). Keep the limits text as a short note under the timeline: it is a safety honesty item (no satellite messaging claims) |
| 5 | Pink 112 banner (`#F8E5E2`): red round phone icon, "Pentru urgențe sună mereu 112.", "Dispecerat Salvamont 0725 826 668" | "Numere de urgență" pink box with a red "Sună la 112" bar and a white Salvamont bar (this part is close) | Restyle to the single banner. Keep both `tel:` links |
| 6 | Footer slim | dark 4-col footer | global |

## W05WebIntra, `/login`  (status: Different)  and `/register`

Files: `web/src/routes/login/+page.svelte`, `register/+page.svelte`, `lib/components/base/button.svelte`. Shots `W05WebIntra_*`, `Register_site.png`.

| # | Canvas (login) | Site today | Fix |
|---|---|---|---|
| 1 | Split screen: left rounded photo card (Valea Cerbului, 696x852, white wordmark top-left, caption "Harta descărcată îți arată poteca și pe ceață, fără semnal." + "Valea Cerbului / Bucegi, în fotografie"), right form, "‹ Înapoi la site" top-right, **no site header** | Site header + grey page, card 448 px wide: green app-icon tile 80 px, faint wordmark, "Autentificare", "Nume de utilizator/E-mail", "Parolă", button **"Login" (English, hard-coded at `login/+page.svelte:143`)**, "Ai uitat parola?", "Nu ai încă un cont? Creează unul!" | Own layout without header/footer on `/login` and `/register` (`+layout.svelte` already special-cases map/navigate; add `isAuthRoute`). Two-column grid `grid-cols-[696px_1fr]` |
| 2 | "Intră în cont" 44 px/800, "Traseele salvate și turele tale, la fel pe telefon și pe site." Buttons "Continuă cu Apple" (ink pill 56 px) and "Continuă cu Google" (white, 1.5 px border), divider "sau", field "Email", forest "Trimite-mi un cod", "Fără parolă. Îți trimitem un cod de 6 cifre pe email.", terms line | Username/e-mail + password. `pageData.authMethods.oauth2.providers` already supports OAuth buttons (line 27) but none are shown | Product decision: the canvas is passwordless (email code). The backend supports OAuth2 and password today. Phase 1: restyle the current form (pill buttons, sizes), RO "Intră" label, add Apple/Google when the providers are configured. Phase 2: email-code flow when the API exists. Do not fake the code flow in the UI |
| 3 | Terms/Privacy links are forest 700, no underline | `/register` terms links render in default browser blue (`#0000EE`-like) underlined, i.e. default `<a>` colour (Tailwind blue default leakage): "Termenii", "Politica de confidențialitate" in `register/+page.svelte` | `class="text-forest font-semibold"` |
| 4 | Field radius full pill (56 px tall, `#D5DDD8` border, focus ring `#4A9183`) | 8 px radius boxes, 48 px tall | restyle `lib/components/base/input.svelte` |
| 5 | /register: no board | Header present, 3 fields + 2 checkboxes + disabled button (grey) | Follow the login look: same split layout; button "Creează contul" instead of "Înregistrare"; checkboxes -> a single line "Dacă intri, ești de acord cu Termenii și Confidențialitatea." as in the canvas (check legal requirement with the owner before dropping the explicit checkboxes) |

## W06WebMobil, `/` at 390  (status: Different)

Files same as W0. Shots `W06WebMobil_canvas.png` (3098 tall), `W06WebMobil_site.png`.

| # | Canvas | Site today | Fix |
|---|---|---|---|
| 1 | Header: wordmark + round hamburger | See global | hamburger |
| 2 | Hero: card with photo, 2-line headline (36 px), sub, search pill with round forest arrow button | Full-bleed dark hero, long English-style headline wrapping 3 lines, search box, two buttons, then the safety card stacked | Same hero as desktop, responsive |
| 3 | Stats as 2x2 grid | none | 2x2 |
| 4 | "De ce hiiko": 8 cards as full-width rows with the icon on the left (icon 40 px, text right, chip under) | 5 tall white cards, icon on top | Row layout < 640 px |
| 5 | "Ce au văzut alții": horizontal photo carousel with "Toate" link | "Din comunitate" vertical list with navy-logo placeholders | carousel |
| 6 | Dark app block, then slim footer | white app box, dark 4-col footer stacked | as desktop |

## W08PaginaFamilie, `/unde/[token]`  (status: Partial)

File: `web/src/routes/unde/[token]/+page.svelte` (336 lines), `lib/live/watch_view.ts`. Only the invalid-token state was opened (404 response, expected): card "Linkul a expirat sau a fost oprit." with an orange (amber) unlink icon. Live state judged from code. Shots `W08PaginaFamilie_canvas.png`, `W08PaginaFamilie_site.png`.

| # | Canvas | Site (code + shot) | Fix |
|---|---|---|---|
| 1 | Page = own header (wordmark + "actualizat acum 1 min"), title "Grupul Anei pe munte", sub "Valea Cerbului · Bucegi · 3 oameni", map card (radius 24) with lettered avatar markers A/R/M and a peak label, member list card (avatar letter, name, "pe traseu, la 1 840 m", "acum 2 min"), "Estimare sosire: în jur de 16:30", "Linkul expiră la 20:00. Nu păstrăm istoricul.", grey box "Dacă nu răspund și e o urgență, sună la 112." + forest "Sună 112" + link "Vezi starea SOS" | Standard site header on top; then a header strip with a pulsing green dot (`bg-emerald-500`), title = trail name, hint text, ETA chip (`bg-emerald-500/15 text-emerald-700`), amber error chip (`bg-amber-500/15`), map + 320 px side list on desktop; markers are FontAwesome `fa-person-hiking` on `bg-slate-800` with `colorHex` rings; status chips `bg-red-500/15`, `bg-emerald-500/15`; error icon orange | (a) Replace Tailwind emerald/amber/red/slate with tokens: dot and ETA chip forest on `#E3EEE9`, error chip `#F8E5E2`/`#8F2219` only for danger, neutral `#F4F6F3`. (b) Markers = round lettered avatars (initial), forest/`#4A9183`/`#8A9A94`, white ring; the hiking icon goes. (c) Add the "Sună 112" block (`tel:112`, forest pill 56 px) and the privacy line "Linkul expiră la HH:MM. Nu păstrăm istoricul." (d) Hide site header on this public page (canvas shows a minimal bar). (e) Expired state: keep copy, swap orange icon for forest/ink. (f) Map uses `baseMapStyles` = ofm (see W2) |
| 2 | Mobile first (390) | Responsive | ok |

## W09NavigareWeb, `/map/trail/.../navigate`  (status: Partial)

File: `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte` (3 097 lines), `lib/components/navigation/*` (`navigation_top_banner.svelte`, `live_elevation_sheet.svelte`, `sos_modal_and_banner.svelte`, `group_sheet.svelte`, `peak_finder_sheet.svelte`). Shots `W09NavigareWeb_*`.

| # | Canvas | Site today | Fix |
|---|---|---|---|
| 1 | Install banner at top: green icon, "Ai aplicația? **Deschide în hiiko**", close X | Missing | Add dismissible banner (deep link `hiiko://` fallback to `/aplicatia`) |
| 2 | Ink `#142420` banner "Spre Cabana Mălăiești · 2,1 km / Înainte, pe cruce roșie" with forest arrow tile | White glass banner "peste 38 m / Pornește spre NV pe traseu / Apoi → Virează la dreapta" with a **navy `#242734` arrow tile** (`navigation_top_banner.svelte:145`) and a grey "Se așteaptă semnalul GPS…" chip | Ink banner, forest arrow tile; keep the "Apoi" row |
| 3 | Map relief hiiko, route forest with white casing, dotted alt | Standard OSM-bright 3D-ish style with **blue route `#2563eb`**, English POI labels ("view on castle"), grey buildings | hiiko style; forest route; labels in RO |
| 4 | Round red SOS button (62 px) on the map | No SOS control visible when logged out (SOS is in `sos_modal_and_banner.svelte`, 15 Tailwind red/amber classes) | SOS = `#B62F24` round button, bottom-right above the sheet; check it is shown for guests too |
| 5 | Bottom sheet: 3 stats "2,1 km rămași · 11:35 sosire · 17:48 apus" (28 px/800), note "Ține ecranul pornit. În browser, navigarea se oprește când închizi pagina.", buttons "Pauză" (grey) + "Termină" (ink) | "4 h 22 min · Sosire 04:15 · 11.6 km · +1725 m", round icon buttons (pause, swap, chevron, X), chips (885 m · +4%, next peak), amber chip "Frontală necesară · apus creastă 16:38", tab "Următorii 2 km / Tot traseul", elevation chart in grey-blue with green/orange/red slope colours | Simplify to the canvas: 3 stats, wake-lock note, 2 labelled buttons. Keep the elevation chart under a "Detalii" expander. Amber chip -> `#F8E5E2`/`#8F2219` or ink; chart fill forest-tint. Hex palette in this file: `#2563eb #0284c7 #06b6d4 #10b981 #dc2626 #e11d48 #b45309 #94a3b8 #242734` must go |
| 6 | Status bar / url bar are device chrome | n/a | n/a |

---

## Console and content bugs seen (affect every page)

- `Error: An image named "direction-caret" already exists` on every map page.
- One 500 response on the trail page (a background request; not traced, read-only).
- Default locale falls back to **English** for any browser whose language list has no `ro`: `lib/i18n/locales.ts:25` sets `defaultLocale = "en"`. With plain `--lang=ro-RO` the whole site, including the homepage hero ("Romania's mountains, on a map you can rely on"), renders in English. For a Romanian-only product, make `ro` the default for the site and fall back to `ro`.
- `install-on-phone` key missing in both `ro.json` and `en.json` (raw key shown on `/`).
- Hard-coded English: "Login" (login button), "Library", "Dark mode", "Light mode" (nav defaults), "View on the original instance", "Default error img", demo banner text in `+layout.svelte`, origin warning text in `+layout.svelte`.
- 100 Svelte files use Tailwind default colour classes (gray/slate/blue/emerald/amber/red/...); worst: `routes/install` 16, `sos_modal_and_banner` 15, `settings/account` 12, `routes/unde` 11, `profile/.../stats` 11, `live_elevation_sheet` 10, `route_editor` 9, `upload_dialog` 9. 30 files use Font Awesome (`@fortawesome/fontawesome-free` imported in `css/app.css:1-3`; keep it only until the icon swap is done, then drop the package).
- `#242734` (old navy) still in: `trailhead_marker.ts`, `trail_map_results.svelte`, `trailhead_street_preview.svelte`, `trail_salvamont_card.svelte`, `map_with_elevation_maplibre.svelte`, `navigation_top_banner.svelte`, `peak_finder_sheet.svelte`, `group_sheet.svelte`, `cluster-layer.ts`, `navigate/+page.svelte`, `map/trail/.../+page.svelte`. `#2C2F3A` and `#EEF0F2` in `trail_card.svelte:85`.

---

## Ranked fix list

P0 (visible to every visitor, small)
1. Remove the `[CONTACT_EMAIL]` placeholder from the footer and replace the footer with the slim canvas row (`footer.svelte`, update `rd9_layout_home.test.ts:76`).
2. Make Romanian the default locale (`lib/i18n/locales.ts:25`) and add missing keys (`install-on-phone`, nav defaults); "Login" -> RO. Today a visitor with an English browser sees an English homepage.
3. Header to the canvas: wordmark, five labels (add Trasee, Siguranță), "Intră în cont" + "Descarcă aplicația", underline active state, 76 px, hamburger on mobile (`nav_bar.svelte`).
4. Navy `#242734` and the old logo placeholder: switch all listed files to forest/ink tokens; deploy the new `logo_mark_light.svg` (live copy is old and cached 4 h) and use the green app icon for trails without a photo.

P1 (page rebuilds, in order of traffic)
5. Home (W0/W6): hero card + search with "Caută", stats row, 8 "De ce hiiko" cards with chips, mint "Toată harta" block, photo cards, dark app block, FAQ, slim footer. Extract `app_cta.svelte`, `feature_card.svelte`, `stat_row.svelte`.
6. Map (W2): hiiko style as default, forest clusters (`cluster-layer.ts:57`), forest route, RO labels, left list panel on desktop, labelled "Straturi"/"3D" pills. Same style fixes the navigation, trail and family maps.
7. Map speed: lazy-load elevation/3D/graticule controls, inline TileJSON, self-host sprite and glyphs, cache `/styles/*` (currently DYNAMIC, no Cache-Control), Cloudflare Cache Rule, request clusters at mount, fix the `direction-caret` error. Re-measure on the owner's phone (could not reproduce the 8 s here; 1.5-2.5 s on desktop).
8. Trail page (W3): breadcrumb, photo grid, header block with Salvează/Trimite, 4-cell stats, Despre traseu, Ce zic drumeții, weather, crowd chart; fix controls hidden under the header; forest route.
9. Siguranță (W5): SOS hero card, 5-step timeline, "De ce contează", checklist, 112 banner.
10. Aplicația (W4): mint hero with phone mockups, 5 alternating feature rows.
11. Comunitate (W1): photo masonry, ranking card, "Pune și tu o poză" card, new chips.

P2
12. Login/Register (W6): split layout, no header, pill inputs, restyle; register links in forest (default blue now); OAuth buttons; passwordless flow is a product decision.
13. Family page (W8): tokens instead of emerald/amber/slate, lettered avatar markers, "Sună 112" block, expiry note.
14. Navigation web (W9): open-in-app banner, ink banner, forest route, SOS round button, 3-stat sheet.
15. M02 viewer: verify modal, credit text (Mapillary vs KartaView), `#242734`.
16. 404 page copy and illustration; map attribution compact; dark map style (optional).
17. Cleanup: Font Awesome to inline SVG, Tailwind default colours in 100 files (start with `routes/install`, `sos_modal_and_banner`, `settings/account`), then drop `@fortawesome/fontawesome-free`.
