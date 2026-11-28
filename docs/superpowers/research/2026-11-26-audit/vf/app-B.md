# Visual-fidelity audit B: trail page, trail sheets, navigation, after-tour (2026-11-26)

Scope: 30 canvas boards (C0, C01-C10, M01, M03-M06, D01, D2, D02, D4, D03-D11, D14).
Method: debug iOS build on simulator "hiiko-audit-B" (iPhone, Romanian, guest, Bușteni). Canvas rendered with `board2png.sh` at 390x844. Report only: no repo file changed.
Screenshots: `docs/superpowers/research/2026-11-26-audit/vf/shots/B/<Board>_canvas.png` and `<Board>_app.png` (extra files: `AppTraseu_app_scroll1.png`, `AppTraseu_app_withphoto.png`, `D03IesitDePePoteca_app_exitsheet_not_offtrail.png`).
Trails used: "Cabana Omu - Muntele Strungile - Cabana Padina" (no photo), "Bușteni - Cabana Padina - Pietroșița" (train + 1 photo), "Valea Mălăiești - Șaua Brâna Caprelor" (hero photo).

Limits of the run (be honest about what was verified live):
- Guest: review composer, save-to-list and group creation are gated or must not be sent, so those were read from code.
- The simulator never delivered GPS updates to the navigation session (banner "Semnal GPS înghețat de 30s..." rose to 120 s, `simctl location set/start` had no effect). So every state that needs real movement (off-trail, summit, tour summary, publish, save) was read from code only.
- No trail on the server has reviews, "Ce zic drumeții", crowd data or start-photos, so C02, C01 AI summary, M01, M06 were checked in code plus their empty states.

## Status summary

| Status | Count | Boards |
|---|---|---|
| Matches | 0 | |
| Partial | 6 | C02, C08, C09, D02, D11, M03 |
| Different | 11 | C0 (AppTraseu), C01, C04, C05, C06, D01, D2 (AppNavigare), D4 (AppSchimbi), D04, D06, D08 |
| Missing | 3 | C07, D05, D10 |
| Not reachable as guest/sim (code read) | 10 | C03, C10, M01, M04, M05, M06, D03, D07, D09, D14 |

## Cross-cutting findings (apply to many boards; fix once)

| # | Finding | Evidence | Fix spec |
|---|---|---|---|
| X1 | Distances use a dot and two decimals: "9.45 km", "33.46 km", "1.72 km", chart axis "2.00 km / 10.00 km", search "5.88 km". The map sheet already prints "9,5 km", so two formatters disagree. Durations come in four shapes: "2h, 37min", "2 h 38 min", "7h 02m", "8h, 50min". | `app/lib/util/format.dart` `formatDistance` default `fractionDigits = 2`, no locale; `elevation_profile.dart` axis labels; trail stats row; nav stats sheet | One formatter: km with `NumberFormat('0.#', 'ro')` ("9,5 km", "33,5 km"), metres with thin-space thousands ("1 420 m"); duration always `H h MM` ("2 h 38", "7 h 02"). Route every call (trail page, nav, search, chart axes) through it. |
| X2 | Trail line on every mini-map and the nav map is bright blue `0xff3549bb`; start marker is a mint target, finish a red chequered flag. Canvas: forest line with white casing, start = white ring + forest dot, finish = black triangle with serif label. | `app/lib/components/map/trail_layer.dart:13` (`kTrailRouteColor`), `trail_endpoint_markers.dart` | Default `routeColor = HiikoTokens.forest`, add 2 px white casing layer; start marker = 14 px white-ring forest dot, summit marker = dark triangle + serif label ("Vf. Omu 2505"). Remove the red flag. |
| X3 | Elevation profile is a rainbow: blue/cyan line, yellow, orange and purple bands behind it, axis label "m" wraps to a second line ("2400 / m"). Canvas: single forest line, mint fill, two labels "880 m" and "2 505 m". | `app/lib/components/trail/elevation_profile.dart` (~816-930) | Forest 2 px line, `mint` 40 % fill, no surface/slope bands on the trail page (keep them behind a toggle), y labels "880 m" and "2 505 m" at start and peak only. |
| X4 | Floating red SOS circle sits on top of trail-page content (it covers the weather rows and map card) and in navigation it overlaps the 3D button and the sheet. | `trail_detail_screen.dart` Positioned(right:16, bottom:16) | Canvas shows SOS only on map and navigation, above the sheet, never over cards. On the trail page move it into the three-dot menu or dock it above the sticky bar with a bottom spacer in the scroll view. |
| X5 | Mixed icon sets: FontAwesome (`FontAwesomeIcons.train`, `upRightAndDownLeftFromCenter`, toast icons) and Material `Icons.download_outlined`, `Icons.navigation`, star icons, `FilterChip` check marks. Canvas icons are thin line icons (train, drop, chain, camera). | `trail_getting_there_card.dart:355`, `trail_route_preview_card.dart:180`, `trail_sticky_cta_bar.dart`, `review_fields.dart`, toasts | One line-icon set (the canvas `hk` icons). Sticky bar: icon-only 48 px outlined download button, bookmark button, "Pornește" with no icon. |
| X6 | Scroll AppBar is a Material AppBar: back arrow, trail name truncated with "...", three-dot menu. Canvas C01: round glass back, two-line title (name + "Greu · 12,4 km · ★ 4,8 (312)") and bookmark. | `trail_detail_screen.dart` AppBar (opacity fade) | Replace with canvas header: 40 px round `surfaceCard` back button, title 15 px bold, subtitle 12 px `inkSecondary`, bookmark at right; share and overflow move into the hero buttons only. |
| X7 | Toasts and warnings use blue triangle/info icons (old palette). | C07 toast screenshot | `HiikoTokens.info` retint (already planned VF-0). |
| X8 | Navigation map base style is the generic light road map (grey roads, POI icons, "Oficiul poștal", shop icons), canvas uses the soft green relief with contour lines and no POIs. | `AppNavigare_app.png`, `D01..` | Use the hiiko map style (same as the map home) in navigation, POIs off except cabins, water, summits. |

## Board tables

Legend for fix specs: token names are from `app/lib/theme/hiiko_tokens.dart`.

### AppTraseu (C0): trail page header
Status: **Different**. Shots: `AppTraseu_canvas.png`, `AppTraseu_app.png`, `AppTraseu_app_withphoto.png`.
Files: `app/lib/routes/trail_detail_screen.dart`, `app/lib/components/trail/trail_panel.dart` (lines ~480-830), `components/trail/page/trail_hero.dart`, `trail_stats_row.dart`, `trail_time_card.dart`, `trail_sticky_cta_bar.dart`, `trail_marking_badge.dart`, `trail_route_preview_card.dart`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Full-bleed photo, pill "1 / 24 poze" bottom right, glass round back / share / save | Trail without photo: grey gradient with a 144 px forest square holding a white mountain mark (reads like an app icon). With photo: two dark chips bottom left, "1 poză de la drumeți" and "Foto: Cristi Mitan · CC0" | Counter chip bottom right, text "1 / N poze" (N = photos incl. start/hiker photos), `rgba(0,0,0,.5)` bg, white 12 px bold. Credit goes under the photo in the gallery, not on the hero. No-photo fallback: soft relief illustration in `mint`/`forest` with the continuous-line logo at 24 % opacity (plan VF-2). |
| 2 | Chip "Greu" (rust tint) + "Bucegi · ★ 4,8 (312)" on one line | Chip "Mediu" + second green outlined chip "Efort F1 · Tehnic T4" (jargon, plus a bright green) and no massif/rating | Remove the F/T chip from the header (move to "Detalii tehnice"). Add `Bucegi` (massif) and `★ 4,8 (312)` after the chip, `inkSecondary` 13 px. Hide rating when 0 reviews. |
| 3 | 26 px bold title, 2 lines, no side button | Title 2 lines OK, but a 44 px bordered "group" icon button sits right of the title | Move the group action into the sticky bar overflow or the C09 entry on D01; title uses the full width. |
| 4 | Stats box: label above value ("Distanță / 12,4 km", "Urcare / 1 420 m", "Timp / 6 h 10"), thin dividers, 14 px radius | Value above label ("9.45 km / lungime", "↑ 159 m / urcare", "2 h 38 min / estimat"), centred, arrow glyph in front of climb | Label 12 px `inkSecondary` left aligned above a 18 px bold value, no arrow glyph; labels "Distanță · Urcare · Timp"; X1 formats. |
| 5 | Three fact rows with round mint icon: train ("Gara Bușteni e la 900 m de start"), marking ("Marcaj: bandă albastră, apoi cruce roșie"), water ("Fără apă după Cabana Mălăiești. Ia 2 litri.") | Marking badge (red rectangle) next to start name, pace dropdown "Ritmul tău: Moderat" and "Timp de mers, fără pauze" before everything else; train/water facts are further down in other cards | Order: stats box, three fact rows (build from getting-there, marking and water data; hide a row if no data), elevation profile. Pace selector moves into the "Timp" cell tap sheet. |
| 6 | Elevation profile directly under the facts | Map card first (blue line, mint target start, red flag end), "i" and expand button, then rainbow profile | See X2/X3. Put the profile before the mini map; mini map card without inner card (T-card-in-card, audit O16). |
| 7 | Sticky bar: round outlined download (icon only) + big forest "Pornește" | Two wide buttons "Hărți fără net" (download icon) and "Pornește navigarea" (navigation arrow) | Per canvas C0 the left button is the text "Hărți fără net" outlined; keep text, drop the icons, label right button "Pornește". 48 px height, 24 px radius, forest fill. |
| 8 | No SOS on this page | SOS circle floats over map card/weather | X4. |
| 9 | Rest of page not shown | Weather card has lightning icon in blue, droplet in blue, "Ferestre meteo pe ore" blue/rose boxes, seasonality bars in saturated green + rust, text description "Lungime: ... Altitudine: ..." in a long unstyled block, "Mai mult" link | Out of scope for C0; see C01/C06. Replace the generated "Lungime/Altitudine/Diferență" block by the canvas "Despre traseu" paragraph or hide it. |

### C01 TraseuDetalii: scrolled trail page
Status: **Different** (most sections absent). Shots: `C01TraseuDetalii_canvas.png`, `C01TraseuDetalii_app.png` (the app's scroll position at the weather block).
Files: `trail_panel.dart`, `components/trail/page/trail_tag_chips.dart`, `trail_weather_light_card.dart`, `crowd_conditions_card.dart`, `review_summary_card.dart`, `trail_seasonality_card.dart`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Compact top bar with name + "Greu · 12,4 km · ★ 4,8 (312)" and bookmark | Material AppBar, name truncated, three-dot menu | X6 |
| 2 | "Despre traseu" heading + 3-line description | Description is a generated list ("Lungime: 9.45 km / Altitudine: 2497 m → 1906 m (Vârf: 2497 m) / Diferență de nivel: +1... Mai mult"), no heading | Show `trail.description` under heading "Despre traseu" (17 px bold + 15 px body, `inkSecondary` 80 %); remove the generated block, or fold it into "Detalii". |
| 3 | Pill chips with line icons: Priveliști, Cu trenul, Apă până la cabană, Lanțuri scurte | `TrailTagChips` only if derived tags exist (none on the two trails) | Always derive at least train, water, chains, views; outlined pill 36 px, 13 px bold, line icon 16 px. |
| 4 | Mint card "Ce zic drumeții" with avatar stack (A, I, M) and 3 bullets + "Rezumat din 312 recenzii" | Not present (card exists in `review_summary_card.dart` `reviews_hikers_say_title` but only when reviews exist). Reviews block is "Recenzii" + a half-width card with 5 empty stars | Show the summary card whenever >= 3 reviews; with 0 reviews replace the stars card by a one-line invite "Fii primul care scrie o recenzie" (no empty stars). |
| 5 | "Vremea" + "Pe ore" link, 7-day strip (Azi selected mint, Vin, Sâm...; icon; bold max; min below) | "Vremea pe traseu" card: day names, snowflake icons, single temp ("-3°"), ridge-wind line, sunset line, brown "Noroi probabil" line | Day cell 48 px, selected day `mint` pill, line weather icon, max bold 15 px, min `inkSecondary` 13 px; "Pe ore" opens C06. |
| 6 | "Când e aglomerat" bar chart 6-19 h, current hour dark, "Acum: puțină lume" | `CrowdConditionsCard` not shown (needs data); instead "Acum pe traseu / Nimeni acum / Număr anonim ..." | Render the hourly bars from the same data (min 5 hours, bars `mint`, current hour `forest`), label "Acum: puțină lume / aglomerat". Drop "Număr anonim - nu arătăm cine e pe traseu." |
| 7 | Sticky bar: download icon, "Salvează", "Pornește" | "Hărți fără net" + "Pornește navigarea" | Three-element bar per canvas: 48 px outlined icon button (download), tonal "Salvează" (bookmark icon), forest "Pornește". |
| 8 | n/a | Extra cards the canvas does not have: "Trimite GPX pe ceas", "Sezonalitate recomandată" (saturated green bars), "Fereste meteo pe ore" (blue/rose), "Pante peste 30°", "Salvamont" with yellow badge "DB / BV / PH", "Jurnalul urcărilor" with 0 data and an unstyled tab pair | Keep Salvamont (safety) but restyle: `surfaceCard`, forest "Sună" button, red 112 outline; hide "Jurnalul urcărilor" and "Pante peste 30°" when empty; seasonality bars `mint`/`forest` only. |

### C02 Recenzii
Status: **Partial** (code read; empty state seen). Shots: `C02Recenzii_canvas.png`, `C02Recenzii_app.png` (trail-page review block).
Files: `app/lib/routes/trail_reviews_screen.dart`, `components/trail/page/review_summary_card.dart`, `trail_reviews_section.dart`, `components/trail/comment_card.dart`, `comment_list.dart`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Header: round back + "Recenzii" + trail name | Material AppBar with title "Recenzii" | X6 style header with subtitle = trail name |
| 2 | Left: huge "4,8", five stars, "312 recenzii". Right: five horizontal bars 5..1 with counts (254, 41, 11, 4, 2) | `ReviewSummaryCard`: average, stars, "reviews_summary" text and "Ce zic drumeții"; code uses `Icons.star_rounded` and `tokens.actionPrimary` | Implement the 5-row histogram: 6 px bars, `forest` on `surfaceMuted`, count right aligned 12 px. Needs rating distribution from the API (`comments` aggregate). |
| 3 | "Toate recenziile" + pill "Cele mai noi" (sort) | No sort control | Add sort pill (Cele mai noi / Cele mai utile) opening a 2-row sheet. |
| 4 | Row: coloured initial avatar, name bold, five small stars, "· acum 2 zile", then condition chips (mint, 12 px), text, "Vezi tura lui Andrei >" | `CommentCard` uses `ActorAvatar` (photo/grey initial), condition chips, date | Avatar 40 px circle in `forest`/`teal`/`ink` rotation with white initial; chips `mint` bg, `forest` text, no border; link "Vezi tura lui <prenume> >" in forest bold when the review is linked to a verified ascent. |
| 5 | Sticky full-width forest "Scrie o recenzie" with pencil icon | Sticky `FilledButton` 48 px radius 14, label OK (`tokens.actionPrimary`), no icon | Radius 28, 52 px, add 16 px line pencil icon. |
| 6 | n/a | Section on the trail page: "Recenzii" title, small card "0 recenzii · 0 ture făcute" with 5 empty stars, outlined "Scrie o recenzie" | With 0 reviews hide stars and counts; one forest-text link "Scrie prima recenzie". |

### C03 ScrieRecenzie
Status: **Not reachable as guest**; implemented **Partial** (sheet, not a screen). Shots: `C03ScrieRecenzie_canvas.png`, `C03ScrieRecenzie_app.png` (guest gate).
Files: `components/trail/page/review_composer_sheet.dart`, `review_fields.dart`; guest gate in `trail_reviews_section.dart` / `openReviewComposer`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Full screen: round X, "Recenzie", trail name | Modal bottom sheet, title "Scrie o recenzie" (`reviews_write`) | Full-screen route with header as canvas. |
| 2 | "Cum a fost tura?" 5 big outline stars, helper "Atinge o stea" | Question text is "Ce notă îi dai traseului?" (`review_rating_q`); `IconButton`s 32 px | Copy: "Cum a fost tura?", helper line "Atinge o stea"; stars 40 px, `forest` when selected. |
| 3 | "Cum era poteca?" 8 chips: Potecă bună, Marcaj bun, Noroi, Gheață, Zăpadă, Copaci căzuți, Vânt tare, Aglomerat; selected = forest fill + check | "Cum a fost azi?" (`review_today_q`); Material `FilterChip` with 9 values (marcaj bun, marcaj șters, noroi, gheață, zăpadă, copac căzut, izvorul curge, aglomerat, liniște); `TrailCondition` enum | Copy "Cum era poteca?". Replace `FilterChip` with a custom chip (forest fill, white text, 14 px check). Align the list: add "Potecă bună", "Vânt tare"; drop "marcaj șters", "izvorul curge", "liniște" or rename. Needs enum + PocketBase option change (`comments.conditions`). |
| 4 | "Povestește pe scurt", 4-line field with the hint "Ce le-ai spune prietenilor? De exemplu: cât ți-a luat, unde ai făcut pauză, dacă era apă." | `TextField` hint "Un sfat pentru cei care vin după tine", character counter "0/500" visible, `OutlineInputBorder` | Use canvas hint, hide the counter until > 400 chars, 16 px radius, `hairline` border. |
| 5 | "Poze" row: dashed "+ Adaugă" tile and thumbnails | No photo row in the composer | Add `TourPhotoSelector`-style row (max 4). Do not upload in test. |
| 6 | Disabled "Publică" pill until a rating | Button "Publică recenzia" (`review_publish`) | Label "Publică"; same enabled rule. |
| 7 | n/a | Guest tapping "Scrie o recenzie" gets a sheet "Ai nevoie de un cont / Creează un cont ca să-ți publici tura." (wrong noun: it is a review) plus filled/outlined/"Nu acum" | Copy "Creează un cont ca să scrii o recenzie." Reuse the same sheet for other gates with a parameter. |

### C04 Galerie
Status: **Different**. Shots: `C04Galerie_canvas.png`, `C04Galerie_app.png`.
Files: `app/lib/routes/photo_gallery_screen.dart` (447 lines), `components/trail/page/trail_photo_strip.dart`, `google_place_photos_strip.dart`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Light header: round X, "Poze · 186", subtitle "Valea Cerbului, de la drumeți", camera button right | Black screen, white back arrow, title = truncated trail name, counter "1 / 1" | Light canvas header; title "Poze · N"; camera button opens add-photo (auth gate for guests). |
| 2 | 2-column masonry grid of rounded photos with date chips ("24 oct") | Full-screen pager showing one photo, bottom caption "Foto: xulescu_g · CC BY-SA 2.0" | Grid view (2 columns, 14 px gutters, 20 px radius, date pill bottom left); tap opens the pager. Keep licence text inside the pager only. |
| 3 | Floating filter pill: Recente · Priveliști · Iarna · Traseul (selected forest) | None | Add segmented floating pill 52 px high, forest selected, based on photo tags/season. |
| 4 | "Poze de pe traseu" section on the trail page | Header "Poze de pe traseu" + "Toate 1" in plain text, one 120 px photo; below "Fotografii comunitate" with pill "Google Maps", "★ 4.0 (589)" (dot decimal), underlined author links | Section title "Poze" with "Toate" in forest bold; remove the Google pill and underline links (put attribution in the viewer); star rating comma "4,0". Google-sourced photos must keep legally required attribution; check before removing. |

### C05 CumAjungi
Status: **Different** (inline card instead of a screen). Shots: `C05CumAjungi_canvas.png`, `C05CumAjungi_app.png`.
Files: `components/trail/page/trail_getting_there_card.dart` (+ `trailhead_street_preview_strip.dart`), `trail_connections_card.dart`, `trail_cabins_card.dart`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Own screen: header "Cum ajungi" / "Start: Bușteni, lângă Telecabină · 880 m" | Card "Cum ajungi la start" inside the trail page | Add route `/trail/:id/getting-there`; the card becomes a 3-line summary with a "Vezi cum ajungi >" link. |
| 2 | Map strip: Gara Bușteni -> start dotted 900 m walk, P marker | None | 160 px map with the walk polyline (dotted forest) and station/parking markers. |
| 3 | "Cu trenul" card with 3 departures table (București Nord / Bușteni / Durată) and "Orele sunt după mersul CFR. Verifică înainte să pleci." | "Gara Pietroșița · 311 m pe jos" + link "Vezi mersul trenurilor" | Show next 3 departures when timetable data exists, else keep link. FontAwesome train icon -> line train icon in a 44 px mint circle. |
| 4 | "Cu mașina" card: parking, "Gratuit.", "Se umple pe la 9, în weekend." | Not shown (`parking` only inside the strip text) | Add card, data from `nearbyPlaces.parking` (free/paid/capacity). |
| 5 | "Taxi din Bușteni" row with chevron | None | Optional; hide if no data. |
| 6 | Sticky "Deschide în Hărți" with direction icon | None here (sticky is the trail bar) | Add on the new screen; opens `map_app_sheet`. |
| 7 | n/a | Card also contains a pill "Descarcă masivul (47 MB)" and massif name "Bucegi" with a mountain icon (Material) | Move the massif download to Eu > Hărți fără net; keep the card to access only. |

### C06 Vremea
Status: **Different** (inline card instead of a screen). Shots: `C06Vremea_canvas.png`, `C06Vremea_app.png` (seasonality + start of weather), weather detail seen live (rows "Vremea pe traseu", "Ferestre meteo pe ore").
Files: `components/trail/page/trail_weather_light_card.dart`, `trail_today_strip.dart`, `route_weather_strip.dart`, `trail_day_periods_card.dart`, `trail_conditions_strip.dart`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Screen "Vremea și lumina" with day tabs Azi / Sâmbătă / Duminică | Card title "Vremea și lumina" with the sunrise icon, nested white cards: "Astăzi pe traseu" (lightning icon in blue), "Vremea pe traseu" 7-day, "Ferestre meteo pe ore", "Vremea pe traseu" again with chips "Acum / Mâine 07:00 / Alege ora" | New screen with three pill tabs (selected forest); remove nesting (3 levels). |
| 2 | "Ora cu ora" strip 8-15 h: line weather icon, temp bold, wind km/h below, ridge hours >= 50 km/h tinted red | Time windows as cards "Noapte (16-06) -8° / -3°C, 75 km/h, 98 % 1.2 mm" with red/blue borders, snowflake icons, blue droplet | Horizontal 8-column strip; wind row red-tinted when > 50; drop the "Noapte/Dimineață/Prânz" cards or keep them in a "Detalii" expander. Numbers: "1,2 mm". |
| 3 | Red card "Vânt 55 km/h pe creastă după 14:00 / Pe porțiunea de sus te poate dezechilibra. Încearcă să fii la Cabana Omu înainte de 14." | Pink box "Vânt puternic pe creastă - posibile opriri la instalații." (cable-car wording) | Generate the canvas text from wind + route timing; remove the cable-car sentence. |
| 4 | "Lumina pe munte" with 8:00 / 13:00 / 16:30 chips and a sun/shade profile drawing, caption, Răsărit / Apus / Ultima lumină pe creastă | "Apus 16:39" one line | New card; at minimum three numbers (Răsărit, Apus, Ultima lumină pe creastă) in a 3-col grid; the sun-shade drawing is a later phase. |
| 5 | Mint callout "Pleacă până la 8:30 ca să cobori pe lumină." | Orange line "apus 16:39 · grăbește-te" | Same callout on trail page and D01. |
| 6 | Footer "Prognoză actualizată acum 20 de minute" | None | Add `updatedAt` text. |
| 7 | Language/format | "-3°", "Se simte ca -8°", "ploaie 15 mm", "0.2 mm", "(16-06)", "Alege ora" Material chip | Comma decimals, 24 h, hiiko chips; units "mm" with thin space. |

### C07 DescarcaTraseu
Status: **Missing**. Shots: `C07DescarcaTraseu_canvas.png`, `C07DescarcaTraseu_app.png`.
Files: `trail_sticky_cta_bar.dart`, `trail_detail_screen.dart` (`onDownloadOffline` -> `downloadingTrailIdsProvider.notifier.download`), `provider/.../downloading_trail_ids`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Tap on download opens sheet "Descarcă traseul / Harta merge și sus, unde nu ai semnal." | Tapping "Hărți fără net" starts the download directly (spinner in the button), here it showed a dark toast "O parte din traseu nu este acoperită de nicio regiune disponibilă." with a blue warning triangle | Build the sheet: title, subtitle, 130 px map preview with dashed download rectangle, line "Traseul + 2 km în jur · 38 MB", progress bar "Se descarcă... 64 %" + "24 din 38 MB", row "Merge și pe date mobile", toggle "Doar pe Wi-Fi / Așteaptă să fii pe Wi-Fi", buttons "Oprește" (tonal) and "Continuă în fundal" (forest). Size from region tile count. |
| 2 | n/a | Error toast uses blue icon, long sentence | Short RO text "Harta nu e încă disponibilă pentru zona asta", `warning` token, toast icon from line set. |

### C08 InainteSaPleci
Status: **Partial**. Shots: `C08InainteSaPleci_canvas.png`, `C08InainteSaPleci_app.png`.
Files: `components/trail/page/before_you_go_sheet.dart`, called from `trail_detail_screen.dart` (`showBeforeYouGoSheet`, only when `!alreadySeen`).

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Full screen: back button, big title "Înainte să pleci", subtitle "Valea Cerbului · 6 h 10 · fără apă după cabană", progress "4 din 6 / gata de drum" with bar | Bottom sheet titled "Înainte să pleci" + X | Full-screen route (or 90 % sheet) with subtitle and progress bar. |
| 2 | Six checklist rows with round check circle: Apă 2 litri, Lanternă, Baterie peste 70 % ("automat"), Harta descărcată ("automat"), Geacă de vânt, Trimite cuiva traseul ("Schimbă") | Five status rows: map not downloaded (rust cloud icon + "Descarcă"), battery "100 % - suficientă" (green check), "Niciun contact de urgență setat" (rust id icon + "Setează"), "Fără sursă de apă confirmată - ia apă suficientă" (rust drop), "Trimite cuiva traseul..." ("Trimite") | Convert to checklist: auto-ticked items get a mint "automat" pill; manual items toggle on tap (store per trail in `beforeYouGoSeenStore`); add Lanternă and Geacă (wind > 40 km/h) rows; replace rust warning icons with an empty circle + secondary text. |
| 3 | Footer note "Poți porni și fără toate bifele." and CTA "Pornește traseul" | "Pornește oricum" | CTA "Pornește traseul"; note under it. |
| 4 | n/a | Sheet is shown only the first time per trail (seen store) | Fine; keep, but show again if battery < 30 % or map missing. |

### C09 PornesteCuGrup
Status: **Partial** (post-create state not tested: creating a group is a server write). Shots: `C09PornesteCuGrup_canvas.png`, `C09PornesteCuGrup_app.png` (pre-create state).
Files: `components/navigation/group_sheet.dart` (2341 lines: `_buildCreate` ~1083-1170, session view ~1192-1400, QR ~1366), opened by `openGlobalGroupSheet`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Screen "Mergi cu grupul / Vă vedeți unul pe altul pe hartă" | Sheet "Mergi cu prietenii" with a back arrow and X, 2-line intro | Rename "Mergi cu grupul" + canvas subtitle. |
| 2 | Pre-create step does not exist; code card "Codul grupului" with six white letter tiles (MUNTE7) and QR 130 px | Pre-create: field "Numele tău în grup", a forest block holding a white "Creează grup" button (a heavy 32 px forest frame around a white button), "Link pentru familie" card, "Locație live" card with 3 bullets, "Ai primit un cod?" field + "Intră", Bluetooth note, "Programează o tură" title only | Keep create step but remove the forest frame: forest filled "Creează grup" 52 px. After create show canvas layout: letter tiles (6 x 40 px, `surfaceCard` border), QR (`qr_flutter`, already there), caption "Prietenii scanează sau scriu codul în hiiko". |
| 3 | Buttons "Trimite pe WhatsApp" (outlined) + "Copiază link" (tonal) | Session view has "Trimite codul" (share icon) + copy icon button | Two buttons per canvas; WhatsApp via share intent. |
| 4 | "În grup · 3" list: avatar, name, status dots (gata / conectată / așteptăm) | Members title `group_members_title`, status text such as "cu tine 120 m", "în față", "în urmă" | Status dot + word; keep distances as secondary text. |
| 5 | Sticky forest "Pornim" | None in sheet | Add; closes sheet and starts nav with group on. |
| 6 | Old traces | `Colors.white`, `_kGroupAlertRed`, Material `Icons.*_rounded` | Tokens + line icons. |

### C10 SalveazaInLista
Status: **Not reachable as guest**; implemented **Partial**. Shots: `C10SalveazaInLista_canvas.png`, `C10SalveazaInLista_app.png` (guest variant).
Files: `components/saved/save_trail_sheet.dart`, `create_collection_dialog.dart`, `saved_guest_card.dart`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Sheet "Salvează în listă": three list rows with 52 px photo, name, "6 trasee", right checkbox (forest check), "Listă nouă" dashed tile, "Gata"; toast "Salvat în Weekend cu trenul · Anulează" above | Guest sees "Salvează în..." with trail name, a row "Intră în cont ca să-ți păstrezi favoritele și colecțiile pe orice telefon." + "Intră în cont", then "Descarcă pentru offline". No list for guests | Title "Salvează în listă". Guests: allow a local "Salvate" list (device only) with the same sheet; show the login nudge as a footer line. Row checkbox 28 px rounded 8, photo thumbnail from the first trail. After tapping, show the dark toast with "Anulează". |
| 2 | Hero behind shows trail header with photo | Same | n/a |

### M01 LoculDePlecare
Status: **Not reachable** (no start photos on the 3 trails tried); implemented **Partial** as a strip inside "Cum ajungi la start". Shot: `M01LoculDePlecare_canvas.png` only.
Files: `components/trail/trailhead_street_preview_strip.dart` (983 lines, strings `start_photo_section_title` "Locul de plecare", hiker/mapillary credits, report action), `page/trail_getting_there_card.dart:157`, `trail_start_photo_prompt_sheet.dart`.

| # | Canvas | App today (code) | Fix spec |
|---|---|---|---|
| 1 | Own screen: header with trail + "Bucegi · 12,4 km · 6 h 10"; "Locul de plecare" + "la 20 m de start"; photo with "1 / 14" and "Vezi locul de plecare" button; credit "Poză de pe Mapillary · andrei_ph · iulie 2025"; 3 numbered steps in mint circles; "Locul de sosire" card with thumbnail; sticky "Cum ajungi" + "Pornește" | Strip with photo, credit lines, "Raportează poza" confirm, "Deschide pe Mapillary"; no numbered steps, no arrival card, no own screen | New screen reached from the trail page ("Vezi locul de plecare"); steps need an editable field `startSteps` (3 short strings) written by contributors or generated from parking + marking data; arrival card from the end photo. |
| 2 | Credit format "Poză de pe Mapillary · andrei_ph · iulie 2025" | `start_photo_mapillary_credit` "Poză de pe Mapillary · {creator} · {date}" | Matches; keep. |

### M03 StratPozeTeren
Status: **Partial** (layer exists, canvas interaction missing). Shots: `M03StratPozeTeren_canvas.png`, `M03StratPozeTeren_app.png`.
Files: `components/map/layers sheet` (Extra tab), `util/map/mapillary_tiles.dart`, `layers_field_photos` strings.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Map mode with pill "Poze de pe teren x" (camera icon) + back; green lines show where photos exist; camera pins on the trail; bottom sheet "Lângă start / 14 poze de-a lungul drumului, până la intrarea pe potecă / Mapillary · iulie 2025", button "Vezi pozele", note "Pe potecă sunt puține poze. Liniile verzi arată unde există." | Toggle "Poze din teren (Trail View)" in Straturi > Extra (off by default), no pill, no sheet. "Trail View" is English | Rename toggle "Poze de pe teren", subtitle "Poze de la drumeți și Mapillary (zoom apropiat)"; when on, show the pill on the map with an X that turns it off; tap on a green line/pin opens the bottom sheet; also add the Straturi row for Mapillary coverage lines (forest/teal `0.8`). Fix `trailViewTitle` ("Poze din teren (Trail View)") and `offlineProfileIncludePhotos` ("Poze Trail View & repere"). |

### M04 TraseuNemarcat
Status: **Not reachable** (no unmarked trail among those found); implemented **Partial**. Shot: `M04TraseuNemarcat_canvas.png` only.
Files: `components/trail/trail_panel.dart:504-830` (`isUnmarkedTrail` = category name "nemarcat"; notice `unmarked_trail_notice` "Potecă nemarcată. Ai harta descărcată înainte să pleci." in a small box with `Icons.explore_off_outlined`).

| # | Canvas | App today (code) | Fix spec |
|---|---|---|---|
| 1 | Dedicated layout: dashed forest line on map, chip "Nemarcat" + "Bucegi · adăugat azi", stats box, mint callout with map icon, 3 bullets (forest road, no signs, no water), attribution "Traseu din OpenStreetMap · © contributorii OpenStreetMap", sticky "Descarcă harta" (filled) + "Pornește" (outlined) | Same page as marked trails with a notice below the chips; no bullets, no attribution line, no dashed line, sticky bar unchanged | Draw unmarked trails dashed (line-dasharray [2,2]) in all map views and mini map; chip text "Nemarcat"; show callout full-width mint; bullets from OSM tags (surface, track type, water); attribution footer mandatory for OSM-derived trails; in the sticky bar swap emphasis (download filled, start outlined) when the map is not downloaded. |

### M05 FaPozaLaStart
Status: **Not reachable** (needs real navigation start and a trail without start photo); implemented **Partial**. Shot: `M05FaPozaLaStart_canvas.png` only.
Files: `components/navigation/trail_start_photo_prompt_sheet.dart` (568 lines; strings `start_photo_prompt_*`).

| # | Canvas | App today (code) | Fix spec |
|---|---|---|---|
| 1 | Sheet over the map at the start: mint camera icon, title "Nu avem încă o poză cu locul de plecare", text "Fă una acum. Cine vine după tine găsește mai ușor parcarea și intrarea pe potecă.", bullets "Cu indicatorul sau intrarea pe potecă în cadru" / "Fără oameni în prim-plan", buttons "Nu acum" (tonal) + "Fă poza" (forest) | Title "Faci o poză la intrarea în traseu?", body "Îi ajuți pe drumeții care vin după tine să găsească ușor plecarea. Datele GPS sunt șterse automat.", buttons "Nu acum" / "Fă o poză", then "Refă" / "Trimite și pornește"; EXIF note | Replace copy with the canvas copy; add the two bullets; keep EXIF note as small print under the bullets. Button labels "Nu acum" + "Fă poza". Do not block start. |

### M06 PozeDrumeti
Status: **Not reachable** (no hiker photos with positions); implemented **Different**. Shot: `M06PozeDrumeti_canvas.png` only.
Files: `components/trail/trail_view_viewer_sheet.dart` (modal, 78 % height, season filter, upvote, report), `trail_highlights_section.dart`.

| # | Canvas | App today (code) | Fix spec |
|---|---|---|---|
| 1 | Map with round photo markers on the trail, pill "Poze de la drumeți", bottom card: photo "2 din 3", arrows, X, avatar "AM / Andrei M. / acum 3 zile · la km 4,2", outlined "Utilă (12)" and "Raportează" | Trail View viewer opened from a highlights list: season chips (Toate/Primăvară/...), carousel, upvote, report reason dialog; no map markers; copy "Trail View" | Add photo markers (28 px circles with white ring) to the trail mini map and full map; selecting one opens the bottom card as canvas; show "la km X" computed from projection on the track; rename to "Poze de la drumeți". Report must stay a confirm dialog. |

### D01 GataDePlecare
Status: **Different**. Shots: `D01GataDePlecare_canvas.png`, `D01GataDePlecare_app.png`.
Files: `components/navigation/nav_ready_card.dart` (243 lines), `nav_stats_sheet.dart`, `nav_status_strip.dart`, `routes/navigation_screen.dart`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Clean map (relief, trail forest, start dot, "Vf. Omu 2505" label) with round back + "GPS bun" pill + round layers button | Road map with POIs; top banner "Ține crucea albastră peste 317 m"; red chip "Apus creastă 16:39 · frontala pregătită"; dark chip "Calibrăm semnalul GPS (0/6)..." and a sunset popup, all before the walk starts | Before start show only the GPS pill ("GPS bun" / "GPS slab"). Suppress instruction banner and sunset alerts until "Start". |
| 2 | Bottom sheet: big "0:00 timp" and "0,0 km distanță" | Sheet: "Rămas 33.46 km / Sosire 06:56 / Apus 16:39" + chips "Economisire baterie", "Wake viraje", "±15 m", orange "apus 16:39 · grăbește-te", second stat row "Rămas 7h 02m / Sosire / Distanță / Urcare rămasă", third row "8h, 50min · 33.46 km · 330 m · 1497 m", full elevation chart, then the "Gata de plecare" card | Delete the three duplicated stat rows; pre-start sheet = two big numbers only. Put chips into the "..." menu. |
| 3 | Trail card with 56 px photo, name 2 lines, "12,4 km · ↑1 420 m · 6 h 10", chevron | Inner card "Gata de plecare" + X, name, "33.19 km · +330 m", chips "GPS activ (±15 m)" and "Baterie 100 %", forest "Începe" | Card = photo + name + stats + chevron (opens trail page); title "Gata de plecare" not needed. |
| 4 | Mint pill "Baterie 82 % · ajunge pentru ~9 h" with battery icon | Grey chip "Baterie 100 %" | Mint pill with autonomy estimate (battery % / drain rate). |
| 5 | CTA "Start" with play icon, 56 px, forest, full width | "Începe" without icon, in a white card above the stats (two levels of cards) | Single sheet, CTA "Start" with play icon. |
| 6 | SOS at right above sheet | SOS overlapping 3D button | X4. |

### AppNavigare (D2): navigation in progress
Status: **Different**. Shots: `AppNavigare_canvas.png`, `AppNavigare_app.png`.
Files: `routes/navigation_screen.dart` (7 543 lines), `components/navigation/nav_banner.dart`, `nav_stats_sheet.dart` (1 047), `nav_button_row.dart`, `nav_right_controls.dart`, `nav_status_strip.dart`, `nav_elevation_panel.dart`, `nav_junction_pills.dart`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Top: dark rounded banner "În 350 m, la dreapta" + "Spre Cabana Mălăiești · cruce roșie" with white turn arrow in a forest square | White card "Ține crucea albastră / peste 317 m" with a forest square holding a Material navigation arrow, then up to 3 stacked chips (red "Apus creastă...", dark "Calibrăm semnalul GPS...", red "Semnal GPS înghețat de 60s - încercăm repornirea...") | Banner dark `ink` (#14201C-like token `HiikoTokens.ink`), white text, turn icon from the canvas set (turn-right, straight, u-turn). Collapse chips: only one status chip at a time, priority SOS/GPS lost > sunset > calibration; chips move into the sheet header, never on the map. |
| 2 | Map: relief style, forest trail with white casing, junction dots with detour labels "+40 min", "+25 min", summit pill "Vf. Omu" | Road map style, thin trail, no junction pills visible, scale bar "100 m" | X2, X8; `nav_junction_pills` should show "+N min" on branches; remove scale bar. |
| 3 | Right: round white SOS and a round "Grup" icon button | Right: "3D" round, SOS, three-dot box; left bottom: close X circle, "+ waypoint" FAB and "Grup" pill overlapping the buttons row | One column: SOS, Grup (icon only). Move 3D, layers, waypoint to the "..." menu (D02). |
| 4 | Sheet: three big numbers "4,2 km rămași / 2 h 40 până sus / 1 610 m altitudine" | Rămas / Sosire / Apus (labels above), then 2nd row Rămas/Sosire/Distanță/Urcare rămasă (duplicate), then 3rd row, elevation chart, 4 tabs "Pauză / Profil de alt... / Straturi har... / Ce vârf e ac..." (truncated labels), "Fă un reper" bar | Three numbers: remaining distance, time to summit, current altitude; labels below, `inkSecondary`. Remove duplicates, remove the four-tab row (labels truncated at 390 px) and the wide "Marchează reper" button (covered by a FAB). |
| 5 | Mint note "Apus la 17:48. Ajungi la vârf la 14:20, ai timp de coborâre." | Orange chip "apus 16:39 · grăbește-te" | Mint note with computed arrival and margin; orange only when margin < 60 min. |
| 6 | Buttons "Pauză" (tonal) + "Termină" (dark `ink`) | Pause is a tab; finish is an X circle at left; "Termină" only inside the pause dialog | Two 52 px buttons at the sheet bottom; "Termină" asks D08. |
| 7 | Battery 64 %, no extra | Status bar text clashes with the white banner (time over map) | Keep status bar light/dark per map. |

### D02 MeniuTura
Status: **Partial** (closest board). Shots: `D02MeniuTura_canvas.png`, `D02MeniuTura_app.png`.
Files: `components/navigation/nav_menu_sheet.dart` (299 lines; `nav_menu_*` strings).

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Header card "Spre Vf. Omu · 2 h 40" + "acum 1 610 m" with mini profile, "Bușteni 935 m" / "Vf. Omu 2 505 m" | Title "Meniul turei" + X | Replace title by the profile card (reuse `nav_elevation_panel` compact). Remove X (drag to close). |
| 2 | Rows: Locație live (value "Pornită"), Grupul ("2 pe hartă"), Alerte ("Ieșire de pe potecă · Apus"), Schimbă traseul, Adaugă un punct, Detalii GPS ("±4 m"), each with a 40 px mint icon and chevron, hairline dividers | Rows in individual rounded boxes with grey borders: Activitate (Pauză), Condiții, Locație live, Alerte, Schimbă traseul, Adaugă punct, Detalii GPS; no values, no Grupul row | Flat list with dividers, value text right in forest bold, chevron `inkMuted`. Remove "Activitate" row (Pauză becomes the bottom button) and move "Condiții" to a trail-page action; add "Grupul". |
| 3 | Bottom: dark "Pauză" button 52 px | None | Add dark `ink` pill "Pauză". |
| 4 | Plain, relief map behind | The sheet is open while three status chips and GPS banner are still visible on the dimmed map | Dim and hide transient chips while a sheet is open. |

### AppSchimbi (D4): switch route prompt
Status: **Different**. Shots: `AppSchimbi_canvas.png`, `AppSchimbi_app.png` (result of "Schimbă traseul" in the menu).
Files: `components/navigation/route_switch_banner.dart` (316 lines), `route_reverse_banner.dart`, `nav_junction_pills.dart`, `navigation_screen.dart`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Contextual sheet when the hiker enters a branch: "Schimbi traseul? / Ai luat-o pe poteca spre Babele. Ajungi tot la Vf. Omu, cu 25 de minute mai târziu." + two radio cards "Traseul tău 2 h 40 · 4,2 km" / "Prin Babele 3 h 05 · 5,1 km" + "Rămân pe al meu" / "Da, schimb" | Menu row "Schimbă traseul" closes navigation to the map home (full map UI with search, +/-, scale bar, 3D, record, list sheet "Trasee în zonă") and shows a green top bar "În tură · Bușteni - Cabana Padina - ... / Înapoi la tură >" | Keep the menu row but open a bottom sheet "Alege alt traseu" with nearby routes from the junction, same two-card layout; the automatic prompt (banner exists in code, not seen) must use the canvas card layout, 24 px radius, `forest` primary, mint selected card. Never exit to the map home. |
| 2 | Map behind: junction, dotted alternative with "+25 min" | n/a | X2. |

### D03 IesitDePePoteca
Status: **Not reachable** (no GPS movement in simulator). Implemented **Partial**. Shots: `D03IesitDePePoteca_canvas.png`; `..._app_exitsheet_not_offtrail.png` is the exit sheet "Termini tura?", not this board.
Files: `components/navigation/off_trail_sheet.dart` (593 lines, strings `off_trail_title` "Ai ieșit de pe traseu", `nav_offtrail_hero` "Ești la {meters} m · Poteca e spre {direction}", `nav_offtrail_take_back` "Du-mă înapoi", `nav_offtrail_know_way` "Știu, merg așa", `off_trail_how_back` options).

| # | Canvas | App (code) | Fix spec |
|---|---|---|---|
| 1 | Top dark card with red left rule, warning icon, "Ai ieșit de pe potecă / Ești la 60 m de traseu", row "← Poteca e spre stânga, la 60 m", buttons "Știu, merg așa" (dark tonal) + "Du-mă înapoi" (forest) | Sheet with options "Cum te întorci?" (Cel mai sigur / Cel mai scurt / Plat), snooze subtitle, check-in "Sunt bine / Cer ajutor" | Collapse to the canvas card: one direction row, two buttons. Move the three back-route options behind "Du-mă înapoi". Copy "Ai ieșit de pe potecă" (not "traseu"). |
| 2 | Map: dashed 60 m line to nearest trail point with label "60 m", red dotted line | n/a | Draw the return line and the distance pill on the map. |
| 3 | Locate button (arrow icon) above SOS | n/a | Keep a single "centrează" button here. |

### D04 Pauza
Status: **Different**. Shots: `D04Pauza_canvas.png`, `D04Pauza_app.png`.
Files: `components/navigation/nav_pause_overlay.dart` (186 lines).

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Map stays visible; dark pill at the top "‖ Pauză · 0:12"; sheet greyed stats "2 h 18 timp / 5,4 km / ↑ 640 m"; info box "Timpul e oprit. Locația live merge mai departe."; buttons "Termină" (tonal) + "Continuă" (forest, play icon) | Centred white modal over a blurred screen: pause icon in a mint circle, "Pauză · 00:04", "Timpul în mișcare e oprit", forest "Continuă", red outlined "Termină" with square icon | Replace the dialog with the canvas state: pill + dimmed stats sheet + two buttons. "Termină" tonal (not red). Add info line. |

### D05 EcranBlocat
Status: **Missing** on iOS (nothing like it). Shot: `D05EcranBlocat_canvas.png` only.
Files: `services/navigation/nav_lock_screen_presenter.dart` (local notifications via `flutter_local_notifications`, Wear/Watch mirror text). `app/ios` has only Runner and a Share Extension; no ActivityKit / widget extension.

| # | Canvas | App (code) | Fix spec |
|---|---|---|---|
| 1 | Lock screen card: forest icon "Spre Vf. Omu", altitude "1 610 m", progress line with start/summit markers, "2 h 40 până sus", "4,2 km", row "In 350 m, la dreapta" with turn arrow | A persistent local notification with text lines (`instruction`, `distanceLabel`, `remainingLabel`, `etaLabel`, `sunsetLabel`) | iOS: add an ActivityKit Live Activity (WidgetKit extension "NavLiveActivity", Dynamic Island compact = turn arrow + distance). Android: custom `RemoteViews` notification with progress bar. Data: the same `NavLockSnapshot`. Needs Xcode target (no `pod install` change needed). |

### D06 AlertaApus
Status: **Different**. Shots: `D06AlertaApus_canvas.png`, `D06AlertaApus_app.png`.
Files: `components/navigation/nav_sunset_alert_card.dart` (229 lines), `nav_status_strip.dart`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Bottom card: red-tint icon, title "Apune în 1 h 10.", "Până jos ai nevoie de 2 h 20.", mint box with advice ("Întoarce-te acum sau coboară pe drumul cel mai scurt, prin Babele."), buttons "Arată coborârea" (forest) and "Am lanternă, continui" (tonal) | Top card with red outline: "Tura trece de apus / Apusul e la 16:38. Aprinde frontala și fii atent la marcaje." + "Amână 30 min" + red "Am înțeles". Also the red chip "Apus creastă 16:39 · frontala pregătită" and the orange chip "apus 16:39 · grăbește-te" repeat the same fact (also 16:38 vs 16:39 disagree) | One alert only; bottom card as canvas; both times from one source. Buttons: "Arată coborârea" draws the shortest descent route; "Am lanternă, continui" snoozes 30 min. Use `warning` tint, not red fill. Remove the two chips. |
| 2 | Sky tint at the top (peach gradient) | n/a | Optional: peach 8 % overlay on the top banner area when sunset margin < 90 min. |

### D07 AiAjunsSus
Status: **Not reachable** (needs GPS at summit); implemented **Different**. Shot: `D07AiAjunsSus_canvas.png` only.
Files: `components/navigation/nav_summit_card.dart` (172 lines): small floating card, mint 42 px tile with `Icons.landscape_rounded`, title `nav_summit_title` "Ai ajuns pe vârf!", subtitle "{name} · {altitude}", X, button "Fă o poză" (`nav_summit_take_photo`).

| # | Canvas | App (code) | Fix spec |
|---|---|---|---|
| 1 | Full-screen takeover: summit photo (or illustration) with confetti triangles, flag pill "Ai ajuns sus", H1 "Vf. Omu", "2 505 m", "Ai urcat 1 420 m în 4 h 52. Bravo!", buttons "Fă o poză" (white) + "Coborâm" (forest), X top right | Card over the map | Full-screen route, background = hero photo of the summit or relief illustration; triangle confetti (12 forest/mint triangles, one-shot animation, off when reduce-motion); stats from the live session; "Coborâm" closes and focuses the descent view. |

### D08 AiTerminat
Status: **Different**. Shots: `D08AiTerminat_canvas.png`, `D08AiTerminat_app.png`.
Files: `components/navigation/nav_exit_sheet.dart` (329 lines, strings `nav_exit_title` "Termini tura?"), `hold_to_finish_button.dart`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Sheet over the route map: mint check circle, "Ai terminat tura?", trail name, 3-stat mint box (12,6 km / ↑1 430 m / 7 h 05), row "Tip de activitate / Drumeție >" (boot icon), dark "Da, am terminat", tonal "Continuă" | Sheet "Termini tura?" with a big red "Ieși din navigare" and text link "Continuă tura". The red button exits navigation (it discarded my 0 m recording without any summary or confirmation of what happens to the data) | Copy per canvas: "Ai terminat tura?" / "Da, am terminat". Primary button `ink`, not red. Show the three stats and activity type row. If distance < 100 m offer "Renunț la tură" as a text button with a confirm. |
| 2 | Pause dialog "Termină" leads here | Pause dialog "Termină" opens this sheet on top of the dialog (two layers visible at once) | Close the pause dialog before opening the sheet. |
| 3 | Terminology | The tab bar/sheet use "navigare" while the title says "tura" | Use "tură" everywhere in this flow. |

### D09 RezumatTura
Status: **Not reachable** (finishing needs distance); implemented **Partial** (merged into one screen). Shot: `D09RezumatTura_canvas.png` only.
Files: `routes/tour_done_screen.dart` (2 470 lines; `_TourDoneHeroHeader` 1827, `_TourDoneStatsGrid` 2147, `_TourDoneStickyBottomBar` 2296).

| # | Canvas | App (code) | Fix spec |
|---|---|---|---|
| 1 | Photo hero with round back + mini route thumbnail top right; "Sâmbătă, 26 iulie · Drumeție"; title "Valea Cerbului până pe Omu"; five stars + word "Superbă"; condition chips (Uscat, Noroi pe alocuri, Vânt sus) | Hero header with congrats ("Felicitări! / Ai terminat tura"), trail name, activity chip, peak label, route painter; then rating + `ReviewFields` card (Material `FilterChip`, `OutlineInputBorder` hint "Un sfat...") | Replace "Felicitări!" header with date/activity line + title; stars with caption; chips non-interactive here (edit via tap); `ReviewFields` fix per C03. |
| 2 | 6-cell stats card: Distanță, Urcare, Timp în mișcare, Timp total, Viteză medie, Cel mai sus | `_TourDoneStatsGrid`: distance, time, climbed, loss, speed, max altitude, calories | Match six cells and order, X1 formats ("2,2 km/h"), drop calories from the grid (move to details). |
| 3 | "Traseul tău" card: route vs planned trail overlay, "Pe hartă" link, elevation profile below | Route hero painter only | Add overlay of planned trail (lighter forest) + profile (X3). |
| 4 | "Pozele tale · 3" row with + tile | `TourPhotoSelector` (toggle grid, `tour_done_photos_title`) | Reskin to thumbnails 76 px + dashed add tile. |
| 5 | Sticky "Publică în comunitate" | Sticky bar with "Publică în comunitate" + "Doar salvează pentru mine" (text) | Keep second action as tonal "Salvează" only; both on one row if width allows. |
| 6 | Old traces | `FontAwesomeIcons.mountain` (line 2022), `FontAwesomeIcons.circleExclamation`, `cloudArrowUp` toasts | Line icons. |

### D10 Publica
Status: **Missing** (no publish composer). Shot: `D10Publica_canvas.png` only.
Files: `routes/tour_done_screen.dart` `_onPublish` (line 1068) publishes directly from the summary; no caption, no per-photo selection screen, no audience.

| # | Canvas | App (code) | Fix spec |
|---|---|---|---|
| 1 | Screen "Publică în comunitate": swipeable photo strip with check circles and index badges, caption field with counter "92 / 500", mint card "Traseul se atașează automat / <trail>", privacy row "Locația exactă din poză se șterge / Primii și ultimii 200 m nu se văd.", segmented "Cine vede postarea: Toți · Prietenii · Doar eu", sticky "Publică" | None of caption, attached-trail card, audience; only the "Arată și startul" switch | Add a `PublishTourScreen` between D09 and the server call: photo carousel (select/deselect), caption (max 500), attached trail card, privacy note (EXIF stripped, already done server-side?), audience segmented control (needs `visibility` field in the `tours` PocketBase collection: public / followers / private), "Publică". Do not call the API until the user taps Publică. |

### D11 InregistrareLibera
Status: **Partial**. Shots: `D11InregistrareLibera_canvas.png`, `D11InregistrareLibera_app.png`.
Files: `routes/navigation_screen.dart` (free-record mode), `components/navigation/nav_stats_sheet.dart`, `hold_to_finish_button.dart`, `nav_right_controls.dart`; start from the round red record button in `map_screen.dart`.

| # | Canvas | App today | Fix spec |
|---|---|---|---|
| 1 | Dark pill top "● Se înregistrează · 1:24:10" | Thin dark chip "Calibrăm semnalul GPS (0/6)..." top left; recording status inside the sheet ("● Se înregistrează · 00:00") | Dark `ink` pill centred top with red dot and the timer; GPS calibration goes inside it as a secondary line. |
| 2 | Map right: round layers, locate, SOS; left: round "+ pin" | Right column: map icon, sound-off icon, "3D", locate, SOS; bottom left small "i" attribution button | Keep layers, locate, SOS only; others to the menu. Remove sound button when voice is off. |
| 3 | Sheet: "5,8 km distanță / ↑410 m urcare / 3,9 km/h viteză acum", buttons "Pauză" (tonal) + "Termină" (dark) | Sheet: "Distanță 0 m / Urcare 0 m / Viteză —" (units spelled "0 m"), buttons: red circle with square (hold to finish), green round "+ pin", "Grup" pill, three-dot box | Same three stats with canvas labels below; buttons "Pauză" + "Termină"; move "Grup", "+ pin" to the menu. The red square without a label is unclear. |
| 4 | Relief map, forest trace | Relief renders, but tiles were mostly blank grey/green blobs at this zoom (no contours, no labels) | Use the hiiko style at zoom 15; verify tiles in the simulator offline. |

### D14 DupaTura
Status: **Not reachable** (needs a finished tour); implemented **Partial** (pieces exist, flow differs). Shot: `D14DupaTura_canvas.png` only.
Files: `routes/tour_done_screen.dart` (switch `tour-done-show-start-toggle` line ~1794, default `_showStart = true`), `components/trail/track_crop_sheet.dart` (`cropTrackTitle` "Taie capetele traseului"), `track_timeline_editor_sheet.dart` (`timelineEditorTitle` "Editor segmente tură"), `tour/tour_photo_selector.dart`, `post_tour_highlight_wizard_sheet.dart`.

| # | Canvas | App (code) | Fix spec |
|---|---|---|---|
| 1 | Screen "Înainte să salvezi" with map of the track and two dashed circles at both ends labelled "ascuns · 200 m", toggle "Ascunde primii și ultimii 200 m / Ceilalți nu văd de unde pleci și unde ajungi." (default ON) | Switch "Arată și startul" (default ON = start visible, i.e. privacy off by default), hint "Când e oprit, ascundem primii și ultimii 200 m din traseul public." Inverted meaning vs canvas | Invert the control to "Ascunde primii și ultimii 200 m" default ON; add the map with dashed circles. Privacy default is a product decision: canvas says hidden by default. |
| 2 | "Cât a durat tura" double-handle slider with chips "Început 08:12" / "Sfârșit 15:40", pause segment in teal ("pauză la cabană"), caption "Taie ce nu face parte din tură (drumul cu mașina, pauza de la cabană)." | Two separate sheets: "Taie capetele traseului" and "Editor segmente tură" (vehicle banners) | Single slider component on this screen; open the two existing sheets only from "Mai multe" for advanced editing. |
| 3 | "Momente" photo row with "Alege" link | Photo selector (toggle grid) | Reskin; "Alege" opens the selector. |
| 4 | Sticky: outlined "Card de distribuit" (chart icon) + forest "Salvează" | "Exportă card recap" (`hikeRecapShareButton`) inside the screen, "Doar salvează pentru mine" text in sticky bar | Two sticky buttons per canvas; "Salvează" = save locally (guest) or to account. |
| 5 | n/a | Recap share card still prints "Wanderer · Carpați" footer and violet card (audit O11/O14) | See audit O11, O14. |

## Ranked fix list (all 30 boards)

Ranking = visual impact on the screens people see most x number of boards fixed.

1. **Navigation sheet and banners (D01, D2, D06, D11, D04)**: delete duplicated stat rows (three rows of the same numbers), unify to three big numbers; one status chip at a time; dark turn banner; Pauză/Termină buttons; remove floating X/+ overlap. Files: `navigation_screen.dart`, `nav_stats_sheet.dart`, `nav_banner.dart`, `nav_status_strip.dart`, `nav_button_row.dart`. ~2 days.
2. **Hiiko map style in navigation and mini-maps (X2, X8)**: forest trail with white casing, remove POIs/scale bar, start/summit markers, no blue/mint/red flag. Files: `trail_layer.dart`, `trail_endpoint_markers.dart`, map style provider. ~0.5-1 day.
3. **One distance and duration formatter, Romanian (X1)**: "9,5 km", "1 420 m", "2 h 38". Files: `util/format.dart` + ~80 call sites. ~0.5 day.
4. **Trail page re-ordering to C0/C01 (C0, C01)**: hero counter, chip + massif + rating, label-above-value stats, three fact rows, clean profile (X3), sticky bar without icons, canvas header (X6), remove F/T chip and generated "Lungime/Altitudine" block, SOS off the content. ~2 days.
5. **Weather as its own screen with the canvas hourly strip and light card (C06, C01 weather)**. ~1.5 days.
6. **Download sheet (C07)** with progress, size, Wi-Fi-only; today the button silently downloads or shows a blue-icon toast. ~1 day.
7. **After-tour flow (D08, D09, D10, D14)**: "Ai terminat tura?/Da, am terminat", merge hero per canvas, new publish composer with caption and audience, privacy default hidden 200 m. Needs `visibility` field on tours. ~3 days.
8. **Review flow (C02, C03)**: histogram, sort pill, canvas chips with consistent condition list, photo row, copy fixes ("Cum a fost tura?", guest gate wording). ~1.5 days.
9. **Gallery as grid with filters (C04) and photo section cleanup on the trail page**. ~1 day.
10. **Before-you-go as checklist (C08)** and group screen after create (C09) with letter tiles, QR, WhatsApp. ~1.5 days.
11. **Getting-there screen (C05)**, start photo screen (M01), field-photos map mode (M03), hiker photo pins (M06), unmarked layout (M04), start-photo prompt copy (M05). ~4 days together.
12. **Menu (D02), switch route prompt (D4), off-trail card (D03), summit takeover (D07), lock-screen Live Activity (D05)**. D05 needs a new Xcode extension target (do not run `pod install`). ~3 days.

## Bugs and oddities found while driving the app (not in the canvas)

- Map home list sheet shows a raw error: a sad-clipboard illustration, a debug "DioException [bad response]" text and a "BOTTOM OVERFLOWED BY 267 PIXELS" overflow strip (backend answered with an error while 4 simulators were hitting it). The error state needs a short RO message and a retry button, and must not overflow.
- First tap on "Pornește navigarea" asks for notifications; the first "Pornește oricum" then asked for "always" location and the app process disappeared to the home screen (a `Runner` SIGABRT with a C++ exception inside MapLibre was written to DiagnosticReports at 23:50:44; I could not confirm it was this simulator, because other audit simulators run the same app). Worth reproducing on a clean install.
- Trail page "Hărți fără net" with a trail outside any offline region shows a toast with a blue warning triangle and no way forward.
- Pause dialog "Termină" and the X button both lead to a sheet whose red button says "Ieși din navigare" and, for a 0 m recording, discards it silently.
- Notification permission and location "always" prompts appear in the middle of the start flow; ask them earlier (D01 pre-start) with a one-line explanation.
- Group sheet "Creează grup" sits inside a 32 px forest frame (reads as a thick border on the button).
- Guest gate copy for reviews says "ca să-ți publici tura".
