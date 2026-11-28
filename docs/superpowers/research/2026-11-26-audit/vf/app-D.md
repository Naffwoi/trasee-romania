# app-D: boards S01-S09 and I01-I08, plus old-app leftovers (iOS simulator, guest, Romanian, light + dark)

Audit date 2026-11-26/27. Simulator `hiiko-audit-D`, app build from `app/build/ios/iphonesimulator/Runner.app`, guest only. Report only, no repo edits. Nothing was sent to the server. One local recording was started and stopped (no upload). SOS never pressed.

Shots: `vf/shots/D/<Board>_canvas.png` for all 17 boards. `_app.png` exists only where the screen is reachable: `S01Jurnal_app.png` (empty guest state) and `I08ActualizareHarti_app.png` (error page). Other boards have no app shot because the screen cannot be opened (see "Reach" column). Extra shots: `extra_*.png`, `dark_*.png`.

Status words: **Different** = reachable, other layout. **Partial** = code exists and is wired, but is gated by data or differs from the board. **Not reachable** = widget exists but nothing in the app opens it. **Missing** = no code.

## 1. Boards

| Board | Status | Flutter file(s) | Reach (guest) |
|---|---|---|---|
| S01 Jurnal | Different | `routes/journal_screen.dart` | Eu > "Jurnalul meu". Guest sees only an empty text. |
| S02 Plan de tură | Not reachable | `routes/planned_trips_screen.dart` (no route, no caller; `/trips` redirects to `/map`, `router_provider.dart:273`) | none |
| S03 Ce zic drumeții | Partial | `components/trail/page/crowd_conditions_card.dart`, used in `trail_panel.dart:1037` | trail page; card hidden until 3+ reports in 7 days, so not seen |
| S04 Prieteni aproape | Missing | none (only a "Prieteni" tab in `community_screen.dart`) | none |
| S05 Porțiune | Not reachable | `components/trail/segment_sheet.dart`; `showSegmentSheet` (line 247) has no caller | none |
| S06 Statistici azi | Partial | `JournalTodayStatsCard` in `routes/journal_screen.dart:77` | only inside Jurnal, only with hikes |
| S07 Masiv și comunitate | Not reachable | `routes/massif_screen.dart`; route `/massif/:id` exists, nothing pushes it. Eu "Masivele mele" chips open `/journal`. | none |
| S08 Harta oficială | Missing | none | none |
| S09 Cu cine ai urcat | Missing | `compare_activities_screen.dart` is a different feature | none |
| I01 Alege activitatea | Not reachable | `components/navigation/activity_type_sheet.dart`; `showActivityTypeSheet` has no caller | The red record button on the map starts recording at once, no picker |
| I02 Schi de tură | Partial | activity type in `nav_stats_sheet.dart`, `smart_outdoor_prefs_store.dart`; no ski-specific record screen seen | not verifiable |
| I03 Cum se parcurge | Partial | `components/trail/trail_how_it_rides_card.dart` (shown from `trail_panel.dart:1245`) | only when the verdict has data; not seen |
| I04 Ziua pe zăpadă | Missing | only `util/gpx/activity_segment_classifier.dart`, no UI | none |
| I05 Reluare 3D | Partial | `components/map/track_replay_player_sheet.dart` from `trail_detail_map_screen.dart:1013` | not opened in sim |
| I06 Sezonul | Partial | `components/journal/journal_season_comparison_card.dart` + `/journal/compare` | needs hikes; no "Sezonul 2026" screen, "Masive noi" list or "Recap-ul sezonului" |
| I07 Pârtii | Missing | none | none |
| I08 Actualizări hărți | Partial | `routes/settings_offline_regions_screen.dart:792-850` | Settings > Hărți offline. **Guest gets a raw exception dump** |

Counts: Different 1, Partial 7, Not reachable 4, Missing 5, Matches 0.

### Differences and fix specs

**S01 Jurnal.** Canvas: Romania map on top with massif blobs and dots; white floating sheet (radius 24, inset 8) with a round search button, title "Jurnal", round "+" button. Then a forest "G" avatar and "↑ 9 840 m urcați · 14 zile pe munte". Then "Urmează" card (date block "în 9 zile", name, dates, friends, chevron). Then "Sezonul 2026" card with 4 stats (zile, km, urcare, vârfuri). Then day cards with date block (26 iul), title, "↑ 1 420 m · 12,4 km" and friend avatars.
App: full-page Material `AppBar` (`journal_screen.dart:349`), then a `ListView` of cards: today, 220 px map, km per year, season comparison, peaks, massifs checklist. No sheet over a map, no search or "+", no "Urmează", no list of past days. Guest text "Pornește una din Explorează" names a tab that no longer exists (`app_ro.arb:1259`).
Fix: rebuild `JournalScreen` as a Stack: top map (the existing `_JournalTracksMap`, light style, forest dots), floating sheet with the board's order. Add a `_DayRow` widget (date block 52x52 `#E3EEE9`, title 800, meta with arrow icons, avatar stack). Change `journal_empty` to "Încă n-ai nicio tură. Apasă înregistrare pe hartă." Keep the empty state inside the same sheet.

**S02.** Wire `PlannedTripsScreen` to a route `/trips` (remove the redirect at `router_provider.dart:273`) and make it match the board: header "Plan de tură", date line "6–7 decembrie · 2 zile · 19,8 km", "Cine vine" avatar row with "Invită", itinerary per day, "Condiții acum" card, weather strip. Change the share link `planned_trips_screen.dart:73` from `maps.skillfy.ro` to the hiiko domain.

**S03.** Board is a screen: title with trail, "Ce zic drumeții · ultimele 7 zile", six vertical-bar condition columns with icons (Uscat, Noroi, Zăpadă, Gheață, Vânt, Ceață), a one-line summary, "Ultimele păreri" list and a "Toate 23" link. App has the card but it needs 3 reports (`kCrowdConditionsMinReports`). Fix: show a hiiko empty card ("Încă nu sunt păreri. Spune tu cum e.") with the bar columns greyed, so the section is always visible and teaches the feature.

**S04, S08, S09, I04, I07.** Missing. Build from the boards. S04: radar arcs with friend dots, privacy toggle "Arată-mă prietenilor din apropiere", button "Pornește înregistrarea de pe ceas". S08: pinch-zoom image viewer, caption "Harta Salvamont Bucegi, ediția 2025", offline note. S09: tag friends, ranking list, "Compară turele", "Gata". I04: list of auto-split segments with a "⋯" menu (Împarte aici / E urcare / E coborâre / Șterge porțiunea), terracotta `#D98B5F` for downs, "Salvează ziua". I07: slope list by colour (verde `#3C8D5A`, albastră `#2F6DB5`, roșie `#C24A3A`, neagră `#142420`), stats, "Navighează până la start".

**S05.** Add a caller: long-press or tap-drag on the elevation profile of the trail page (`elevation_profile.dart`) opens `showSegmentSheet`. Board shows the title "Hornul Mălăiești", chip "Porțiune grea", 3 stats, coloured profile (sub 20°, 20–30°, 30–35°, peste 35°) and a note. Check the colours of the profile legend against the board.

**S06.** Move the "Statistici azi" content out of the Jurnal list into its own page with: date line "Sâmbătă, 22 noiembrie · Bucegi", 3 big stats, "Pe porțiuni" rows (name, time, pace), "Ritmul tău vs. estimat −25 min" bars, and "Problemă cu înregistrarea?" link. The existing card has only totals.

**S07.** Add navigation: Eu "Masivele mele" chip (and the Massif card on the map) should `context.push('/massif/<id>')` instead of `/journal`. Add the missing blocks to `massif_screen.dart`: "Cine a fost aici" (avatar + date), "Medii pe zi" stats, "Salvamont Prahova 0725 826 668" call row, "Sugerează o corectură".

**I01.** `showActivityTypeSheet` must be called when the user taps record (`map_screen.dart:1893` currently does `context.push('/record')`). Then start with the chosen mode and button "Pornește". The record screen also shows "Termini tura?" with a red "Ieși din navigare" button: board D03 wants "Ai terminat?" with 3 stats and a forest primary pill, not a red one.

**I02, I03, I05, I06.** Not verifiable as guest. For I03 show a placeholder card when there is no verdict. For I06 add a screen "Sezonul 2026" ("față de 2025, până la 26 noiembrie") with rows of stat + "2025: …", "Masive noi anul ăsta", and the "Recap-ul sezonului" card.

**I08.** Board: three radio cards with icons (Doar pe Wi-Fi: Recomandat / Pe Wi-Fi și date mobile / Doar când aleg eu), "Ultima verificare: azi, 08:12" + "Verifică acum", a "Pe telefon" list per massif ("Bucegi · 120 MB · la zi", "Făgăraș · 320 MB · actualizare 12 MB"), footer and a primary "Actualizează tot · 12 MB". App has a card with three small chips (`settings_offline_regions_screen.dart:792-850`, `_buildAutoUpdatePolicyChip`), no "Verifică acum", no "Actualizează tot". Fix: replace the chips with `_PolicyRadioCard` (56 px tall, radius 16, 1.5 px forest border when selected, Lucide-style icon), add the check row and the bottom primary pill. The guest 401 error is in section 2 (L1).

## 2. Old-app leftovers seen in the running app

| # | Where seen | What | Source |
|---|---|---|---|
| L1 | Settings > Hărți offline (guest) | Raw `RegionCatalogException ... status code of 401 ... developer.mozilla.org` text under the old grey-clipboard sad illustration, English title style. Guest cannot use offline maps at all. | `components/base/wanderer_error.dart:20-45` (`err.toString()`, `assets/svgs/error_*.svg`, English `semanticsLabel`); thrown by `provider/region/region_provider.dart:16-37`. Fix: friendly one-line message "Nu am putut încărca hărțile. Încearcă din nou." + a retry pill; hide stack details; allow guest catalog or show "Intră în cont". |
| L2 | Settings > Cont (guest) | Page opens for a guest: avatar "NU" with a teal-to-red gradient, "Despre null", endless spinner, pen icon in FontAwesome | `routes/settings_account_screen.dart:272` (DiceBear gradient avatar, seed `null`), `:310-317` (FaIcon pen, `Colors.black/white`), `:519` `Colors.red`; `components/base/actor_avatar.dart:105,234`. Fix: hide the row for guests; use a forest circle with initials, no third-party avatar host. |
| L3 | Comunitate > bell (guest) | Sheet "Ai nevoie de un cont": the dark tab capsule covers the "Intră în cont" and "Nu acum" buttons | `util/account_gate.dart:123-126` (`showModalBottomSheet` without `useRootNavigator`, default Material look with drag handle). Fix: root navigator sheet, `padding.bottom` safe area, radius 24, forest pill. |
| L4 | Search | Outlined text field with black 1 px border, grey hint, "Scanare text" chip, Material result rows with bright red "RO" circles, FontAwesome route/layer icons, grey avatars | `routes/global_search_screen.dart:57-69,238-242`, `components/search/search_result_tiles.dart:79,108,139-145,177,224`, `search_history_list.dart:38,66,105-111` (`Colors.red`, trash FaIcon). Fix: board B01 field (fill `#F4F6F3`, no border, radius 28), forest result thumbnails, line icons, delete = `HiikoTokens.sos`. |
| L5 | Trail page | Blue (`#3549bb`) trail line on the mini map | `components/map/trail_layer.dart:13`, `components/map/route_segment_layer.dart:119` |
| L6 | Trail page | Rainbow (purple, orange, blue) elevation profile, "8h, 18min" header and "20.33 km" / "5.00 km" with dots | `components/trail/elevation_profile.dart:816-820,918-930`; `util/format.dart:42-59` (fractionDigits 2, no locale) |
| L7 | Trail page | Seasonality: bright green and brick-red bars, red warning box with snowflake | `components/trail/page/trail_seasonality_card.dart:88` (`statusSafe`) |
| L8 | Trail page | Weather card holds nested white cards and a second set of cards (card inside card); "Marcaj turistic / Traseu / Lungime" plain Material text block repeats stats already shown; stats show "20.33 km" while the map list shows "20,3 km" | `components/trail/trail_panel.dart`, `trail_weather_light_card.dart` |
| L9 | Trail page | SOS floating button covers content and is on the page twice in effect (map and trail) | `routes/trail_detail_screen.dart` (SOS overlay) |
| L10 | Map | `+/-` zoom pair, scale bar "50 km", round red record button with white ring | `routes/map_screen.dart:1807-1815` (`MapZoomButtons`), `:1888-1899`; `components/map/map_ui_controls.dart:154,167` (`Colors.red`) |
| L11 | Map (dark) | Dark chrome over a light map style | `assets/map/wanderer_light.json` has no dark twin. Fix: add a dark hiiko style. |
| L12 | Recording | Blurry grey terrain with white patches before the first fix; two dark pills "Calibrăm semnalul GPS", brick-red GPS banner | `routes/navigation_screen.dart` (calibration and GPS banners) |
| L13 | Settings > Despre | Old file name in code; GitHub + Discord rows with FontAwesome brand icons, links to `open-wanderer`, version line fine | `routes/settings_about_screen.dart:16` (`_githubUrl`), `:149-198` (7 `FaIcon`) |
| L14 | Settings > Aspect | Bare Material `RadioListTile` list, no cards; jargon "Mod Soare (contrast maxim)" | `routes/settings_appearance_screen.dart:38-57`, `app_ro.arb:1399` |
| L15 | Settings > Notificări | Plain list with Material switches; "Web" / "E-mail" jargon; voice guidance mixed under notifications | `routes/settings_notifications_screen.dart` |
| L16 | Settings > Limbă | Empty dropdown (current language not shown), "Metric / Imperial" radio | `routes/settings_language_screen.dart` |
| L17 | Settings > Categorii | Dense old chip lists with sailing and bike icons, long explainer paragraph | `routes/settings_categories_screen.dart`, `settings_subcategories_screen.dart` |
| L18 | Settings > Confidențialitate / Urcări | Material radio lists, long English-translated paragraphs | `routes/settings_privacy_screen.dart`, `settings_climbs_screen.dart` |
| L19 | Settings (guest) | "Deconectare" button shown to a guest; no version line | `routes/settings_screen.dart:170` |
| L20 | Filters | Full-page old form: Material checkboxes, outlined text fields, "Autor", "Stare vizibilitate", funnel-x FontAwesome icon; board B02 is a sheet | `routes/trail_filter_screen.dart` |
| L21 | Welcome / Login | Login says "Traseele tale. Datele tale. Serverul tău." (self-host jargon), no "Am uitat parola" or create-account link | `routes/login_screen.dart`, `app_ro.arb` |
| L22 | Code (not seen) | Old URL scheme `wanderer://` in `ios/Runner/Info.plist:74`; server `trasee.skillfy.ro` in `util/app_config.dart:2`; invite link `maps.skillfy.ro/trips` in `planned_trips_screen.dart:73`; package name `package:wanderer` |
| L23 | Offline maps | FontAwesome arrows, trash, download icons next to Material icons | `routes/settings_offline_regions_screen.dart:406,965-1031,1080,1346-1528` |
| L24 | Everywhere | Material `AppBar` with a centred title on every pushed page (Setări, Cont, Aspect, Despre, Jurnal, Filtre, Salvate) | e.g. `journal_screen.dart:349`, `settings_offline_regions_screen.dart:227` |

Seen and OK: welcome screen (hiiko wordmark), Eu tab (light and dark), Comunitate (light and dark), Settings list, layers sheet (Hartă · Detalii · Extra), Salvate tabs, trail page in dark.

## 3. Ranked fix list

1. Make guest-safe error handling (L1): no raw exception text, new illustration, retry. Guest currently cannot use offline maps.
2. Wire the orphaned screens: record button → I01 picker; masiv chips → `/massif/:id`; `/trips` → Plan de tură; segment sheet from the elevation profile (S02, S05, S07, I01).
3. Rebuild Jurnal as the board's floating sheet on a map, with Urmează, season stats, day rows (S01), and split out "Statistici azi" (S06).
4. Sheet over the tab capsule in `account_gate.dart` (L3).
5. Guest Cont page: hide it or fix "NU / null" avatar and remove DiceBear (L2).
6. Trail page colours: blue line, rainbow profile, bright-green seasonality (L5-L7) and 2-decimal dot distances (L6).
7. Map controls: replace `+/-`, red record button, add dark map style (L10, L11).
8. Build the five missing boards: S04, S08, S09, I04, I07.
9. Settings pages restyled as grouped cards, remove FontAwesome in About and Offline, fix Language dropdown, hide "Deconectare" for guests (L13-L19, L23).
10. Search and Filters restyled to B01/B02 (L4, L20); I08 radio cards + "Actualizează tot" (I08).
