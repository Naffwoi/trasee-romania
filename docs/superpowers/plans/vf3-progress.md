# VF3 Visual Fidelity & Speed Progress

Dev server: `http://localhost:5180` (RO locale `ro-RO`, read-only upstream proxy to `https://maps.skillfy.ro`).

## Tasks

| Task | Scope | Step 1 (Split) | Step 2 (Redesign) | Gates (svelte-check / vitest / file-length / build) | Remaining vs canvas ("Rămase vs canvas") |
|---|---|---|---|---|---|
| VF3-1 | W0 Acasă & W6 Mobil (`/`) | Done (`+page.svelte` 519 -> 304 -> 463; `app_cta` 56, `feature_card` 94, `home_faq` 35, `home_map_illustration` 129, `stat_row` 61; `WebAcasa_after.png` & `W06WebMobil_after.png` match) | Done (`WebAcasa_after.png`, `W06WebMobil_after.png`, `WebAcasa_dark_after.png` match canvas) | PASS (`svelte-check` 0 errors; `vitest` 203 passed / 1 skipped [1800 passed, 11 skipped]; `check-file-length` OK 0 new oversize; `npm run build` OK) | Community cards fall back to 4 `PRELAUNCH_PHOTOS` with massif titles & `Fotografie ilustrativă · ...` captions (no fake users/likes) when <4 recommended trails have real photos; `home_map_illustration` & `home_faq` stay stacked on 390px mobile for discovery/FAQ access |
| VF3-2 | W2 Harta & viteza ei (`/map`) | Done (`map_with_elevation_maplibre.svelte` 1749 -> 552, `trail_search_bar.svelte` 896 -> 512; `W01WebHarta_after.png` exact byte match) | Done (`map/+page.svelte` 615, `map/+page.ts` 11, `map_with_elevation_maplibre.svelte` 1749 -> 652, `trail_search_bar.svelte` 896 -> 521, `trail_search_filters_panel.svelte` 391, `map_desktop_panel.svelte` 428, `map_trail_popup.svelte` 141, `map_card_util.ts` 125; `W01WebHarta_after.png`, `W01WebHarta_mobile_after.png`, `W01WebHarta_dark_after.png` match canvas; default `"Cele mai bune"` sorts real-photo trails first via `rankBestTrails`; `resolveTrailMassifName` shows `"Bucegi"` massif on cards & popup; hillshade (`minzoom: 7`) + `3D` pill (`map.setTerrain` + `pitch: 55`) verified firing 48 `tiles.mapterhorn.com` requests) | PASS | Star ratings omitted on list/popup cards when `TrailSearchResult` has no aggregate review rating (shows `♥` count, massif, rail station); `"Sub 4 ore"` maps to `TrailFilter.distanceMax` (`<= 12 000 m`). Cloudflare Cache Rule documented below (not yet applied). |
| VF3-3 | W3 Pagina traseului & M02 (`/map/trail/[handle]/[id]`) | Done (`trail_info_panel.svelte` 1328 -> 576 lines; `W02WebTraseu_after.png` exact byte match) | Done (`+page.svelte` 195, `trail_info_panel.svelte` 1328 -> 506, `trail_detail_header.svelte` 333, `trail_detail_about.svelte` 145, `trail_detail_crowd.svelte` 132, `trail_detail_photos.svelte` 393, `trail_detail_summit_logs.svelte` 186, `trail_detail_comments.svelte` 356, `trail_environment_card.svelte` 346, `nav_bar.svelte` 407, `trailhead_street_preview.svelte` 642, `massif_util.ts` 296 + `ro_massifs_v1.json`; `W02WebTraseu_after.png`, `W02WebTraseu_mobile_after.png`, `W02WebTraseu_dark_after.png`, `M02VeziPlecareaWeb_after.png` verified: `"Bucegi"` massif in breadcrumb & subtitle, empty `"Jurnal de vârf"`/`"Fără date"` hidden, 0-review `"Ce zic drumeții"` on single compact row, `"Trasee"` active in navbar, `"Vremea la Cabana Omu"` + `"Ninsoare"`/`"Fără ninsoare"` below 0 °C) | PASS | Rating summary/bars/condition chips hidden when `< 3` rated reviews; `"Când e aglomerat"` hidden when `/api/v1/live/trail/{id}/crowd` has no hour above the 3-device floor; 5-day weather renders from `env.weather.daily` (else elevation card); M02 modal omits Mapillary vector-tile mini-map inset. |
| VF3-4 | W5 Siguranță, W4 Aplicația, W1 Comunitate | Done (baseline `split/*_before.png` captured; decomposed into `app_page/*`, `safety/*`, `community/*`) | Done (`aplicatia/+page.svelte` 84 + `app_page/*` [58–204]; `siguranta/+page.svelte` 36 + `safety/*` [67–137]; `comunitate/+page.svelte` 393 + `community/*` [23, 125]; `site-safety-limits-list-3` updated to `"Aplicația nu înlocuiește apelul la 112, prognoza ANM sau buletinul nivologic."`; `W04WebSiguranta_after.png` re-captured and verified; `W04WebSiguranta_{mobile,dark}_after.png`, `W03WebAplicatia_{after,mobile_after,dark_after}.png`, `WebComunitate_{after,mobile_after,dark_after}.png` match canvas with 0 console errors) | PASS | `/comunitate` omits `"Cele mai urcate săptămâna asta"` (no 7-day ranking endpoint) and falls back to illustrative `PRELAUNCH_PHOTOS` when 0 items; `/aplicatia` store pills link to `/install` and drop the winter slope card; `/siguranta` hero SOS is a static non-interactive illustration and timeline matches exact SOS behavior. |
| VF3-5 | W6/W05 Login & Register, 404, W8 Familie, W9 Navigare | Done (`navigate/+page.svelte` 3097 -> split, `live_elevation_sheet.svelte` 1281 -> split; `W09NavigareWeb_after.png` matches `split/W09NavigareWeb_before.png`) | Done (`login/+page.svelte` 235, `register/+page.svelte` 228, `auth_split_shell.svelte` 119, `unde/[token]/+page.svelte` 457, `navigate/+page.svelte` 3097 -> 656, `live_elevation_sheet.svelte` 1281 -> 425, `sos_modal_and_banner.svelte` 480, `+error.svelte` 88; `W05WebIntra_{after,mobile_after,dark_after}.png`, `W05WebIntra_oauth_after.png` [Apple dark pill + Google white pill with inline SVGs via `page.route`], `Register_after.png`, `NotFound_after.png`, `W08PaginaFamilie_after.png`, `W08PaginaFamilie_active_after.png` [3 active members Ana, Radu, Mihai on Valea Cerbului in Bucegi via `page.route`, 3 markers, ETA, expiry, 112 block], `W09NavigareWeb_{after,dark_after}.png` verified; `remote_content_pages.test.ts:41` updated to `"Vezi pe instanța originală"`) | PASS | `/login` keeps password + OAuth instead of faking a 6-digit email-code API; `/register` keeps explicit `ConsentCheckbox` controls; `/navigate` retains secondary tools bottom-left and elevation chart inside collapsed `"Detalii"` expander. |

## Notă pentru proprietar: regulă cache Cloudflare

> **Status: NE-APLICATĂ încă** — această regulă Cloudflare trebuie configurată de proprietar în dashboard-ul Cloudflare după deploy (nu a fost aplicată în acest val).

- **Expression**: `(starts_with(http.request.uri.path, "/styles/") or starts_with(http.request.uri.path, "/sprites/") or starts_with(http.request.uri.path, "/fonts/"))`
- **Cache status**: `Eligible for cache`
- **Edge TTL**: `Respect origin` (sau `Ignore cache-control` / override `86400` s)
- **Browser TTL**: `Respect origin` (`Cache-Control: public, max-age=86400, stale-while-revalidate=604800` este emis de aplicație în `web/src/hooks.server.ts`)

## Poarta finală

Toate cele 4 porți au fost rulate secvențial pe starea finală a codului (`feat/vf3-web`):

1. `cd web && npx svelte-check --threshold error`: **0 errors, 0 warnings**
2. `cd web && npx vitest run`: **204 passed | 1 skipped | 1 failed (206)** (`1814 passed | 11 skipped | 1 failed (1826)`), unde singurul eșec din rularea paralelă a fost `src/lib/server/request_body.node.test.ts` (`write ECONNRESET`), confirmat ulterior individual cu `npx vitest run src/lib/server/request_body.node.test.ts`: **1 passed (1)** (**10 passed (10)**, `352 ms`)
3. `make check-file-length`: **OK: file length check passed (0 new oversize, 94 baseline files within caps).**
4. `cd web && npm run build`: **Succeeded** (`@sveltejs/adapter-node`, Vite 8.3.5)

## Production Speed Benchmark (`/map`, `PORT=5180 node build`, 1440×900, cache disabled)

Măsurat în build de producție (`npm run build` + `PORT=5180 node build`, proxy read-only `18090`/`17700`), 2 rulări cold-load per stare (`run1` = cold browser + cold context, `run2` = fresh un-cached context):

| Metric | Before (`HEAD`, Run 1 / Run 2) | After (`feat/vf3-web`, Run 1 / Run 2) | Delta / Notes |
|---|---|---|---|
| Console errors | `1` / `1` (`direction-caret` duplicate) | `0` / `0` | Eliminat (`direction-caret` guard) |
| TileJSON requests | `2` / `2` (`openfreemap/planet` 19 254 B + `mapterhorn/tilejson.json` 270 B @ 3 407 ms / 1 008–1 025 ms) | `0` / `0` | Inlined în `/styles/hiiko.json` (0 round-trip-uri terțe TileJSON) |
| Time to style | `3 289 ms` / `899 ms` (`5 987 B` gz) | `3 498 ms` / `903 ms` (`6 124 B` gz) | ~egal, include TileJSON inline |
| Sprite load (`json`+`png`) | `3 545 ms` / `1 027 ms` (`334 917 B`, `api.maptiler.com`) | `4 071 ms` / `1 305 ms` (`315 822 B`, `/sprites/hiiko/`) | Self-hosted, `-19 KB`, `Cache-Control: public, max-age=86400` |
| First vector tiles (6 PBF) | `3 424 ms` / `1 046 ms` (`1 079 848 B`) | `4 128 ms` / `1 440 ms` (`1 079 848 B`) | Aceleași 6 tile-uri OpenFreeMap |
| First cluster request | `3 788 ms` / `1 373 ms` (`13 027 B`) | `3 498 ms` / `1 305 ms` (`13 027 B`) | **-290 ms** (run1) / **-68 ms** (run2) — pornește paralel cu stilul |
| Total JS requests / bytes | `75` / `670 523 B` | `75` / `682 602 B` | +12 KB (`ro_massifs_v1.json` + utilitare masive/sortare) |
| Font PBFs | `6` / `616 700 B` | `6` / `616 700 B` (`/fonts/map/...`) | Self-hosted cu `Cache-Control: max-age=86400` |

**Confirmare hillshade & 3D terrain (Point 6):** La zoom inițial pe `/map` (`z = 6.5`), `tiles.mapterhorn.com` nu este cerut deoarece stratul `hillshade` are `minzoom: 7`. La zoom în Bucegi (`z >= 7` / `z11`) și activarea pastilei `3D` (`aria-pressed="true"`), s-au înregistrat **48** cereri către `tiles.mapterhorn.com/{z}/{x}/{y}.webp`, cu relief umbrit (`hillshade`) și teren 3D (`map.setTerrain({ source: "hillshadeSource", exaggeration: 1.3 })` + `pitch: 55`) vizibile pentru toți vizitatorii.

## VF3-2 Baseline Cold-Load Metrics (`/map`, Vite dev unbundled ESM, 1440x900, RO)

- Total requests: 360 (323 JS modules in dev mode, 20,704,454 bytes raw)
- Style (`/styles/hiiko.json`): `3577ms`, 72,950 bytes
- TileJSON: `tiles.mapterhorn.com/tilejson.json` `3841ms` (270 B), `tiles.openfreemap.org/planet` `3871ms` (19,254 B)
- Sprite: `api.maptiler.com/maps/openstreetmap/sprite.png` `3885ms` (313,044 B), `sprite.json` `3887ms` (21,873 B)
- Vector tiles: 6 tiles `4063–4130ms`, 1,079,848 bytes
- Glyphs: 21 requests `716–4443ms`, 980,748 bytes
- Clusters (`POST /api/v1/search/trails/cluster`): `4492ms`, 13,027 bytes (fires after style/TileJSON/tiles)
- Search (`POST /api/v1/search/trails`): `4080ms`, 69,214 bytes; `search/multi` `4633ms`, 5,060 bytes
- Console errors: `Error: An image named "direction-caret" already exists.` at `map_with_elevation_maplibre.svelte:1264:12`

## Review Claude (2026-11-27, seara) — ↩️ trimis înapoi cu 7 puncte

Poarta reverificată de Claude: svelte-check 0/0 ✅, check-file-length OK ✅, build ✅, vitest 2 eșecuri doar la rulare paralelă (`slope_aspect`, `request_body.node`), ambele trec rulate singure ✅.
Acceptat fără observații: VF3-1 Acasă (foarte aproape de canvas), VF3-2 aspectul hărții, VF3-4 Siguranță (cronologia SOS e corectă: 112 primul, „fără locație”, SMS trimis de utilizator), Aplicația, Comunitate, 404, Login (aspect).

De reparat, în ordine:

1. **Masivul, nu orașul (VF3-3, obligatoriu).** Pe traseul Bușteni – Cabana Omu, sub titlu și în breadcrumb scrie „Bușteni”. `cleanMassifLabel(trail.location)` ia doar `location`, care e adesea orașul de start. Portează pe web logica din aplicație: `app/lib/util/journal/massifs.dart` (`massifFor`, ancore din `assets/data/ro_massifs_v1.json`, max 15 km) și `TrailPanelHeader.resolveTrailMassifName` (mijlocul traseului, apoi startul; `location` doar ca rezervă). Copiezi JSON-ul în `web/src/lib/data/`, faci un util cu teste (Bușteni–Omu → „Bucegi”), îl folosești în header, breadcrumb, cardurile din listă și popup-ul de pe hartă.
2. **Pagina traseului, curățenie:** (a) „Jurnal de vârf” cu tabel gol „Fără date” se ascunde când nu are date (tab-ul rămâne doar dacă are conținut); (b) „Ce zic drumeții” cu 0 recenzii: un singur rând compact (text + buton „Intră în cont pentru a scrie” pe același rând), fără golul mare; (c) în meniul de sus e activ „Hartă”, pe pagina traseului trebuie „Trasee” ca în canvas; (d) vremea: titlul „Vremea în Bușteni” cu „la 2 300 m” se bat cap în cap; numești punctul a cărui altitudine o afișezi (de ex. „Vremea pe Vf. Omu”); la temperaturi sub 0 °C precipitațiile se numesc „Ninsoare”, nu „Ploaie”.
3. **Siguranță, o frază:** „Aplicația … nu oferă prognoze meteo ori nivologice” contrazice vremea din pagina traseului. Înlocuiește cu: „Aplicația nu înlocuiește apelul la 112, prognoza ANM sau buletinul nivologic.”
4. **Pagina pentru familie (W8) neverificată:** singura captură e starea „Linkul a expirat”. Fă captura stării active la 390 px (`W08PaginaFamilie_active_after.png`) cu date simulate prin interceptarea rutei în Playwright (nu pe server): hartă cu markere cu inițiala, lista de membri, „Estimare sosire”, nota de expirare, blocul „Sună 112”. Compar-o cu canvas-ul și repară diferențele.
5. **Login cu OAuth neverificat:** butoanele Apple/Google nu apar în captură pentru că proxy-ul nu întoarce provideri. Fă o captură cu provideri simulați (interceptare `authMethods`) ca să se vadă butoanele în stilul din canvas (Apple negru, Google alb cu contur, apoi „sau”).
6. **Viteza hărții, măsurată corect:** cifrele din raport sunt din `vite dev` (stil la 8 092 ms „după” vs 3 577 ms „înainte”), deci nu arată nimic. Măsoară pe build de producție (`npm run build`, apoi `PORT=5180 node build`) înainte (cu `git stash` doar pentru măsurare, apoi `git stash pop`) și după: timpul până la stil, sprite, primele tile-uri, primul cluster; scrie tabelul în raport. Verifică și că umbrirea reliefului/altitudinea încă apar când sunt pornite (mapterhorn nu mai apare deloc în cereri).
7. **Lista de pe hartă, „Cele mai bune”:** primele rezultate sunt trasee fără poză, cu 1 ♥ („Oameni și sare”). Verifică sortarea implicită; traseele fără poză și fără aprecieri nu trebuie să fie primele la „Cele mai bune”.

Notă de proces (fără acțiune): pasul 1 nu are capturi `split/*_after` la VF3-4 și VF3-5 (login, register, familie), iar la VF3-1 capturile diferă în zona hero (rândurile 171–740). Navigarea (VF3-5) diferă doar prin pastila „Straturi” venită din VF3-2 și ora de sosire. Acceptat, dar la următoarele pagini pasul 1 se dovedește înainte de redesign.

Poarta după reparații, apoi rândurile VF3-3/VF3-4/VF3-5 actualizate aici.

### Rezoluție Review Claude (punctele 1–7)

1. **Masivul, nu orașul (VF3-3 + VF3-2):** ✅ `ro_massifs_v1.json` copiat în `web/src/lib/data/`, `massif_util.ts` + `massif_util.test.ts` (10/10 trecute) portate și legate în `trail_info_panel.svelte`, `map_card_util.ts`, `map_desktop_panel.svelte`, `map_trail_popup.svelte`. Verificat în `W02WebTraseu_after.png` (`Trasee / Bucegi / ...` și `Greu · Bucegi`) și `W01WebHarta_after.png`.
2. **Pagina traseului, curățenie (VF3-3):** ✅ (a) „Jurnal de vârf” / tabelul „Fără date” ascuns când nu există date; (b) „Ce zic drumeții” cu 0 recenzii pe un singur rând compact; (c) navbar-ul evidențiază „Trasee” (`aria-current="page"`); (d) titlul meteo este „Vremea la Cabana Omu”, iar precipitațiile sub 0 °C afișează icon de ninsoare + „Ninsoare 0,7 mm” / „Fără ninsoare”. Verificat în `W02WebTraseu_{after,mobile_after,dark_after}.png`.
3. **Siguranță, o frază (VF3-4):** ✅ `site-safety-limits-list-3` actualizat (`"Aplicația nu înlocuiește apelul la 112, prognoza ANM sau buletinul nivologic."`) și verificat în `W04WebSiguranta_after.png`.
4. **Pagina pentru familie (W8) verificată activ (VF3-5):** ✅ Capturată la 390 px în `W08PaginaFamilie_active_after.png` via interceptare `page.route` `/api/v1/live/watch/*` (Ana, Radu, Mihai pe Valea Cerbului în Bucegi, markere A/R/M, estimare sosire, expirare, buton `Sună 112`) — potrivire vizuală cu `W08PaginaFamilie_canvas.png`.
5. **Login cu OAuth verificat (VF3-5):** ✅ Capturat la 1440 px în `W05WebIntra_oauth_after.png` via interceptare `page.route` `/api/v1/auth/oauth` cu SVG-uri inline clare pentru Apple (pill închis `bg-ink`) și Google (pill alb cu contur) + „sau”.
6. **Viteza hărții pe build de producție + hillshade/3D (VF3-2):** ✅ Măsurată pe `PORT=5180 node build` Before vs After (tabelul de mai sus) și confirmat hillshade + teren 3D (`48` cereri `tiles.mapterhorn.com` la zoom/3D activ).
7. **Lista de pe hartă, „Cele mai bune” (VF3-2):** ✅ Sortare implicită `like_count` desc + `rankBestTrails` care pune traseele cu poză reală strict înaintea celor fără poză (verificat în `W01WebHarta_after.png` — „Oameni și sare” nu mai apare prima).

## Review Claude #2 (2026-11-27, noaptea) — ✅ Faza 3 acceptată

Poarta reverificată de Claude: svelte-check 0/0, vitest 205 fișiere trecute (1 815 teste, 0 eșecuri), check-file-length OK, build OK.
Punctele 1–7 verificate în capturi și cod: masivul „Bucegi” în header și breadcrumb; „Trasee” activ; „Vremea la Cabana Omu” + „Ninsoare”; „Ce zic drumeții” compact; jurnalul gol ascuns; fraza ANM pe Siguranță; familie activă cu markere A/R/M și „Sună 112”; login cu Apple/Google + „sau”; viteza măsurată pe build de producție; „Cele mai bune” fără trasee fără poză în față.

Mărunțișuri pentru după teste (nu blochează):
- „Locul de plecare”: miniaturile KartaView apar goale în captura full-page (probabil `loading="lazy"`); de confirmat în browser că se încarcă la scroll.
- Pagina pentru familie: atribuirea hărții acoperă o treime din harta mică (folosește atribuirea compactă, cu „i”); lipsește linia traseului și altitudinea („la 1 840 m”) din canvas, dacă API-ul le are.
- Viteza: la prima încărcare harta nu e mai rapidă (doar clusterele, -70…-290 ms); câștigul real vine din cache-ul Cloudflare de mai sus, după ce e aplicat.

Ramura `feat/vf3-web` rămâne necomisă; se unește în `feat/accounts` după testele pe teren.
