# App audit A vs canvas (onboarding A01-A13, map home B0, B01-B14, Main, Structura)

Date 2026-11-26. Device: iPhone 17 Pro simulator "hiiko-audit-A", Romanian, guest only, fresh install. Shots: `docs/superpowers/research/2026-11-26-audit/vf/shots/A/<Board>_canvas.png` and `<Board>_app.png` (canvas 390x844; app is 1206x2622 native). Report only, no repo file edited.

Status key: Matches / Partial / Different / Missing / Not reachable. Paths below are relative to `app/lib/`.

## Global findings (affect every board)

| # | Leftover | Where | Fix |
|---|---|---|---|
| G1 | Tab capsule: icons (FontAwesome map/users/avatar) + 11.5 px label, translucent blur, forest pill for active tab. Canvas: text only "Hartă · Comunitate · Eu", dark `#142420`-ish capsule, active tab = white pill with ink text | `components/base/wanderer_layout.dart:350-431` (icons at :373-390, active fill `HiikoTokens.forest` at :~470) | Drop icons, `Text` only 15 px w700; active = `Colors.white` fill + `HiikoTokens.ink` text; inactive text white 70 %; capsule `HiikoTokens.ink` at ~0.92 alpha (opaque enough that list text never shows through, see Bug 2) |
| G2 | Blue everywhere on the map: user dot `kGoogleMapsBlue #4285F4`, trail line `kTrailRouteColor #3549BB` (trail detail map), rail walk line `#2A56F1` + blue "Gara" pill, train sheet icon `#2A56F1` on `#EEF2FF`/`#1E2A4A` | `components/map/location_marker_layer.dart:12`, `trail_layer.dart:13`, `rail_station_layer.dart:10,116,226`, `train_access_sheet.dart:50-56,129-135` | Dot: forest `#1F5A4E` + 3 px white ring + pale halo `#1F5A4E`@18 %. Trail: forest with white casing. Walk line: dotted `#4A9183` (canvas B13). Station pill: white fill, ink text, forest train icon. Icon tile `#E3EEE9` |
| G3 | Bright Material green start marker (`#16A34A`) and dark checkered finish | `components/map/trail_endpoint_markers.dart:12` | Start: white circle with forest ring + play glyph; finish: forest circle with white flag (canvas B07) |
| G4 | Old controls: +/- zoom box, native scale bar ("500 m"), round red record button | `routes/map_screen.dart:1207` (`WandererMapScalebar`), `:1803-1816` (`MapZoomButtons`), right column `:1822-1900` | Remove zoom box and scale bar (pinch is enough); right column becomes Straturi (+3D, Descarcă on trail views); record becomes the dark "Înregistrează" pill (B0) |
| G5 | FontAwesome and Material icons mixed (FA in capsule, filters, offline banner `map_screen.dart:~1640`, selected-location sheet; Material `Icons.close` on search) | many | One set of 2 px line icons with round caps (canvas SVG icons) |
| G6 | Dot decimals and no unit spacing: "1.75 km", "8.27 km", "2.03 km", "103 m" | `util/format.dart` (2 decimals, no locale), used by search tiles, location sheet, trail page | `NumberFormat('0.#','ro')` -> "1,8 km"; thin space in "1 171 m" already ok in list |
| G7 | iOS permission strings still English: "Your location is shown on the map to help you navigate trails." (seen in the real prompt), "hiiko needs your location at all times..." | `ios/Runner/Info.plist:124-132` | Ro text, e.g. "Îți arătăm unde ești pe hartă și te anunțăm dacă ieși de pe traseu." Add `ro.lproj/InfoPlist.strings` |
| G8 | Notification prompt fires cold on the first screen that registers push (seen when opening Filtre) with no explanation | push init in app start (not isolated) | Delay until after A11 pre-prompt is shown (see A11) |
| G9 | Base map: heavy grey hillshade, dark and busy at zoom 13-17; canvas = soft sage `#EEF2EC` terrain fills, 1 px contours, no hillshade | `assets/map/wanderer_light.json` (hillshade layer + Mapterhorn) | Cut hillshade `exaggeration` to ~0.15, lighten shadow colour to `#CFE0D2`, highlight white; hide road casing colours except white |

## Per board

### Main (reference board: logo, icon, palette) - Partial
Not a screen. App icon and tokens (`theme/hiiko_tokens.dart` forest/ink/sage/mint/cabinet) match the board. Leftovers against it: the native launch image draws a bare "M" stroke (see A01), `assets/svgs/logo_text_*` still used on Welcome and Login with a plain "hiiko" text under the wordmark (duplicate name), `HiikoTokens.safe #15803D`, `info #0369A1`, `warning #A63A14` are outside the canvas palette. Files: `theme/hiiko_tokens.dart`, `ios/Runner/Assets.xcassets`.

### Structura (information architecture) - Partial
Structure matches (3 tabs Hartă / Comunitate / Eu, no centre "+", SOS on the map). Visual spec of the capsule differs (G1). Eu tab starts with "Fără cont" avatar and stats rather than the canvas AppEu (other auditor).

### A01Splash - Different  (A01Splash_app.png)
| Canvas | App | Fix |
|---|---|---|
| Solid forest `#1F5A4E` background, white wordmark "hiiko" centred, tagline "Trasee și siguranță în Carpați" in white 70 %, home indicator | iOS launch: sage bg with a bare forest "M" stroke; then Flutter splash: sage bg, app-icon tile (forest rounded square with white peaks) above the dark wordmark, no tagline. Long (about 4-5 s) because router holds `splashRevealProvider` | `routes/home_screen.dart:104-121`: `backgroundColor: HiikoTokens.forest`, one white wordmark SVG (`assets/brand/hiiko_wordmark.svg`, recolour white), `Text('Trasee și siguranță în Carpați')` 15 px, white 0.75, 14 px below. Remove the icon tile. Match `ios/Runner/Base.lproj/LaunchScreen.storyboard` bg to forest and drop the "M" image. Cut the hold to <= 1.2 s |

### A02BunVenit - Different  (A02BunVenit_app.png = the real first screen)
| Canvas | App |
|---|---|
| Full-bleed Bucegi photo top 52 %, white rounded sheet with H1 "Muntele, mai aproape și mai sigur." (800), three icon rows (Hărți care merg fără semnal / SOS care merge și fără rețea / Trasee la care ajungi cu trenul), forest pill "Începe", text link "Am deja cont" | `WelcomeScreen` (`routes/welcome_screen.dart`): pale topographic gradient, big two-tone wordmark + a second plain "hiiko" headline, tagline "Trasee, navigare și SOS pentru munții din România" (old copy), white card with 3 stacked buttons "Continuă fără cont / Intră în cont / Creează cont" |
Fix spec: rebuild `WelcomeScreen.build` as Stack: top `Image.asset('assets/onboarding/bucegi.jpg')` (use the canvas photo), bottom sheet radius 28 top, padding 20: H1 28/32 w800 ink, 3 rows (40 px mint circle + 20 px line icon + 16 px w600 text), primary button 54 px "Începe" -> pace step, TextButton "Am deja cont" -> `/login`. Remove `TopographyBackground` use, the duplicate `kServerDisplayName` text (`:~90`), the old tagline ARB `welcome_tagline`. New ARB keys: `welcome_title`, `welcome_bullet_1..3`, `welcome_start`, `welcome_have_account`.

### A03Cont - Different  (A03Cont_app.png = same Welcome screen; canvas screen has no equivalent)
Canvas: app icon tile, H1 "Salvează-ți turele și grupul", sub "Le găsești pe orice telefon și vezi cine e cu tine pe munte.", black "Continuă cu Apple", outline "Continuă cu Google", outline "Continuă cu email", link "Mai târziu", small "Poți folosi harta și SOS fără cont." App: no such screen at first run; `components/welcome/oauth_provider_buttons.dart` exists but is not used on the welcome. In code `onboarding_flow_screen.dart:477-535` (account step) shows "Creează cont sau intră" with only an email button + sign in/create text buttons, Material icons, unreachable (nothing navigates to `/onboarding`; deep link `wanderer:///onboarding` was ignored). Fix: implement as step 2 of the flow with `OauthProviderButtons` restyled (dark Apple pill `HiikoTokens.ink`, outline Google/email), copy as canvas.

### A04Email - Missing
Canvas: 6-box code entry "Ți-am trimis un cod" with resend timer. App has no code login (password only; `onboarding_flow_screen.dart:552-590` is a placeholder "Confirmă adresa de email" with buttons). Not reachable. Needs backend OTP (out of scope for visual wave); if kept, build 6 boxes 48x56, radius 14, border `#D5DDD8`, active 1.5 px forest, filled boxes ink 24 px w800.

### A05Nivel - Partial (code only, unreachable)
`onboarding_flow_screen.dart:600-645`: title "Cum urci de obicei?" matches; subtitle differs ("Folosim ritmul tău ca să calculăm corect timpul rămas pe traseu." vs "Îți arătăm întâi trasee pe măsura ta."); options "Liniștit / Mediu / Rapid" with Material icons (`directions_walk/hiking/run`) vs canvas "Încep acum / Am mai urcat / Urc des" with mountain glyphs and sentences; selected card style (mint fill + 1.5 px forest) is close; missing "Vin mai mult cu trenul" toggle row; progress "Pasul 1 din 3" text (`onboarding_step_progress`) vs canvas 3-segment bar + round back button + "1 din 3". Fix: copy keys `onboarding_pace_*` to canvas text; add `Switch` row (forest track, thumb white); replace the progress text with a 3-segment `LinearProgress` row (4 px, forest/`#D5DDD8`).

### A06Locatie - Different (code only)
Canvas: illustration card (map with "Tu" dot) + H1 "Ca să te găsim pe hartă și în caz de SOS" + 3 check rows + "Permite locația" / "Nu acum". App `onboarding_flow_screen.dart:650-700`: one combined "Permisiuni pentru traseu și SOS" screen (location + notifications + Bluetooth reasons, Material icons `my_location_rounded`, `notifications_active_outlined`, `bluetooth_rounded`), button "Acordă permisiunile". Fix: split into 3 steps (location, notifications = A11, Bluetooth only when joining a group). Illustration: reuse the B07 map painter in a 358x270 rounded 24 card.

### A07Urgenta - Partial (code only)
`:700-735` Icon `health_and_safety_outlined`, title "Contact de urgență", subtitle about SMS shortcut; button "Configurează contactul" that opens a separate screen. Canvas: H1 "Pe cine anunțăm dacă ai nevoie de ajutor?", inline contact card (avatar M, name, masked number, x), "Alege din agendă" button, explanatory text, "Continuă" / "Sari peste". Fix: inline contact picker (reuse `emergency_contact_screen.dart` form in the step), copy per canvas.

### A08PrimaHarta - Partial (code only)
`:737-800` title "Descarcă prima hartă fără net" (canvas "Descarcă harta muntelui la care mergi"), suggests one massif, button "Deschide hărțile fără net" (leaves the flow). Canvas: radio list of 4 massifs with size and distance (Bucegi "Recomandat" chip), "Pe Wi-Fi, durează cam un minut.", primary "Descarcă Bucegi". Fix: inline radio cards (mint selected), start the download in place.

### A09Gata - Partial (code only)
`:805-850` check icon, title "Ești gata de drum", subtitle "Harta, navigația și alertele SOS sunt pregătite. Cărare bună!" button "Pornește pe hartă". Canvas: big forest check in mint ring, "Gata, ești pregătit", "Poți schimba oricând totul din Eu.", summary card (Locație pornită, Contact de urgență: Mama, Harta Bucegi 78 % progress), button "Mergi la harta". Fix: summary card reading provider state, progress bar 6 px forest on `#E1E7E3`.

### A10Acord - Missing
Canvas: first-run "Înainte să începi": app icon, two cards (Termeni, Confidențialitate with "Citește tot"), two checkboxes, "Accept și continuă" (disabled until both), "Nu accept", "Poți folosi harta și SOS fără cont." App: `consent_screen.dart` only appears after a policy change for signed-in users (`router_provider.dart:295`), title "Politicile noastre s-au schimbat", FontAwesome error icon `:86`, Material AppBar. Guests accept nothing. Fix: new first-run step before A02 using the canvas layout; reuse `legal_document_screen` for "Citește tot".

### A11Permisiuni (notifications) - Missing (Different at runtime)
Canvas pre-prompt: stacked notification previews, H1 "Notificări", copy, "Permite" / "Mai târziu". App: nothing; iOS prompt "„hiiko” ar dori să vă trimită notificări" appeared cold while opening Filtre (shot not saved, see G8). Fix: pre-prompt screen (or step 4 of the flow) that calls `requestPermission` only on "Permite".

### A12AmUitatParola - Different  (A12AmUitatParola_app.png)
| Canvas | App (`routes/login_screen.dart`, 262 lines) |
|---|---|
| Round grey back button, H1 "Intră în cont", sub "Turele și listele tale te așteaptă.", labels "Email" / "Parolă", fields 52 px radius 14, eye toggle, right-aligned link "Am uitat parola", forest pill "Intră", footer "N-ai cont? Fă-ți unul" | Card on topographic gradient, icon tile + wordmark, tagline "Traseele tale. Datele tale. Serverul tău." (self-host leftover, ARB `slogan`), labels "Nume de utilizator/E-mail" and "Parolă", no eye, no forgot link, button "Autentificare", plain arrow back, no footer |
Fix: drop the card + `TopographyBackground`, white page, 24 px margins; copy changes in `app_ro.arb`: `login` -> "Intră", new `login_title`, `login_subtitle`, `login_forgot`, `login_no_account`; label `'${l10n.username}/${l10n.email}'` (`login_screen.dart:201`) -> "Email"; add `suffixIcon` eye. Wire the forgot link only if the server supports reset (else hide).

### A13Actualizare (3 system messages) - Partial (code only)
`routes/update_required_screen.dart`: single screen with `Icons.system_update_outlined`, "Actualizează aplicația", "Există o versiune nouă. Unele funcții merg doar după actualizare.", buttons "Actualizează" / "Mai târziu". Canvas copy: "Versiunea ta nu mai merge cu serverul. Durează un minut." Session expired and server unreachable have no screens: session expiry is a toast (`session_expired_message`), `FaIcon circleExclamation` error blocks elsewhere (`consent_screen.dart:86`, `register_screen.dart:328`). Fix: build the three states as one `SystemMessageCard` (mint 40 px icon tile, title 17/w800, body, 48 px forest pill) and use it for update, session and server states; icons from canvas: download, log-in arrow, cloud-off.

### AppHarta (B0 map home) - Different  (AppHarta_app.png)
Canvas vs app, in screen order:
| # | Canvas | App | Fix (file) |
|---|---|---|---|
| 1 | Search pill (white 90 %), a single round Straturi button at its right | Search pill with a sliders icon inside (opens a full page of filters) + a round "Eu" profile button at right; layers button moves to the right column | `map_screen.dart:1470-1560`: remove profile button (Eu is a tab), put Straturi (`showMapLayersSheet`, now at :1835) in its place; filter sliders move to B02 chip row/button |
| 2 | Chips: Lângă mine, Cu trenul, Ușor, Sub 4 ore | Lângă mine, Cu trenul, Circuit, "V..." (Via ferrata) cut off at the edge, no fade | `components/map/explore_quick_chips.dart:343-410`: replace Circuit/Via ferrata with Ușor, Sub 4 ore; add right fade |
| 3 | No zoom box, no scale bar | Both present, scale bar overlaps the "Lângă mine" chip area | G4 |
| 4 | Dark pill "● Înregistrează" bottom-left, SOS red circle bottom-right above the sheet, "navigate" arrow button | Round white record button in the right column, SOS bottom-LEFT circle (`map_screen.dart:1918-1931`, `sosBottom` :859) | Move SOS to right (`right:16`), 56 px, color `HiikoTokens.sos #B62F24` (now `#DC2626`-like bright red); add Înregistrează pill bottom-left |
| 5 | Clusters: 36 px forest circle, white ring, number 14 w800 | Cluster circles radius 10-25 with 11 px text (looks like tiny dots when zoomed out), many overlap the search pill and chips | `components/map/cluster_layer.dart:46-60`: radius ramp 14/17/20/24, `circle-stroke-width` 3, text 13 w700; hide features whose screen y < top controls (use `ml` padding on query bounds) |
| 6 | Sheet header "27 de trasee în zonă" (bold) + green "Listă" link, then HORIZONTAL photo cards (photo 16:9, difficulty chip on photo, name 2 lines, "12,4 km · ↑1 420 m · 6 h 10") | Header "Trasee în zonă" + "8 · cele mai apropiate", then a VERTICAL list of small-thumbnail rows with difficulty badge at right (yellow "Mediu", pink "Greu"), grey placeholder tile with app mark when no photo | `map_screen.dart:1296-1420` + `components/trail/nearby_trail_row.dart`: header: `Text('${n} de trasee în zonă')` + `TextButton('Listă')` that expands the sheet; body = `ListView(scrollDirection: Axis.horizontal)` of `TrailPhotoCard` 236x(photo 150 + text); keep the vertical list only in the expanded state (B03). Difficulty chip colours: Ușor `#E3EEE9/#1F5A4E`, Mediu `#E3EEE9/#1F5A4E`, Greu `#F8E5E2/#8F2219` (no yellow) |
| 7 | Capsule sits over the white sheet bottom; cards end above it | Capsule overlays list rows | Bug 2 |
| 8 | Soft pale map | Dark relief map | G9 |
| 9 | Blue? no: forest dot with ring | Blue dot | G2 |

### B01Cautare - Different  (B01Cautare_app.png)
| Canvas | App (`routes/global_search_screen.dart`, 332 lines; tiles `components/search/search_result_tiles.dart`) |
|---|---|
| Pill with search icon, typed text, round grey clear, green "Anulează" at right | Plain back arrow, pill without search icon, `Icons.close` at far right (line 78) |
| Empty state: sections "Recente" (with "Șterge"), then grouped "Masive / Cabane / Gări" | Empty state: grey `Icons.search` 64 px (`:238`) and grey text "Caută trasee, liste, locuri" (`Colors.grey.shade300/500`, `:238-242`); hint colour `Colors.grey` (`:69`) |
| Results grouped by type, each row: 40 px mint circle icon, bold title, grey subline, distance at right | Filter chips "Toate / Trasee / Liste / Locații / Utilizatori" (forest filled active, white others), flat list; row = mint rounded square with a trail outline, title, "Drumeție · Mediu · 2.03 km" (dot decimal, "Drumeție" is an activity word), and a **red "RO" circle badge** (author/country avatar) at right which reads as an error badge |
Fix: remove the chip row (or keep only if >1 type matches); group sections with 16/w800 headings; row per canvas; replace the red RO badge with the distance; "Anulează" text button `HiikoTokens.forest` w700; colours from tokens (`textMuted`).

### B02Filtre - Different  (B02Filtre_app.png)
App opens a full page "Filtrează traseele" (`routes/trail_filter_screen.dart`, 585 lines): "Ordonează >" row, "Categorii" with FA activity chips (Drumeție, Plimbare, Alergare, Escaladă, Schi, Caiac/Canoe, Ciclism, Altele), "Etichete" input, "Autor" search, "Stare vizibilitate" with Public/Privat/Partajate checkboxes, button "Arată 8 trasee". Canvas = bottom sheet "Filtre": Dificultate chips (Ușor/Mediu/Greu with dots), three sliders (Durată sub 4 h, Lungime până la 12 km, Diferență de nivel), Tip (Dus-întors / Circuit / Doar dus), toggles (Pornește lângă o gară, Potrivit pentru copii, Câini OK), footer "Resetează" + "Arată 27 de trasee". Nothing in the app matches the content; categories like Caiac/Canoe/Schi are not in the Carpathian hiking scope and authoring-oriented fields (Autor, Stare vizibilitate, Etichete) are a leftover of the old trail manager.
Fix: replace screen with `showModalBottomSheet` (radius 28, drag handle, round close). Slider track forest 4 px, thumb 28 px white with 3 px forest border; labels right-aligned forest w700. Wire to `trailFilterProvider` fields difficulty/duration/length/elevation/loop/near-train/kids/dogs (add missing ones in the filter model + server). Footer count from `explore_count`.

### B03ListaTrasee - Different  (B03ListaTrasee_app.png)
Canvas: full list screen with search pill + filters button with badge "2", active-filter chips, "27 de trasee" + "Cele mai potrivite v" sort, big photo cards (photo 358x160 with mini map thumbnail bottom-left, round download + save buttons top-right, line "Mediu · ★ 4,7 (312)", title 18/w800, meta), dark "Hartă" pill centred above the capsule.
App (sheet dragged to full): the map's own controls (Straturi, 3D, locate, record) and the red SOS circle stay on top of the list and cover the difficulty chips of rows 1-3; no count/sort header (it scrolled away); rows with 64 px thumbnail; "Hartă" forest FAB pill with FA map icon; capsule overlays the bottom rows.
Fix: when `_sheetSize >= sheetMaxSize` hide the right column, SOS and zoom box (the existing `_mapCovered` notifier at `map_screen.dart:336` is already set: use it to wrap them with `Visibility`); pin the header (count + sort) with `SliverPersistentHeader`; card per canvas; FAB `HiikoTokens.ink` fill, white text; list `padding.bottom = capsuleClearance` (Bug 2).

### B04Straturi - Partial  (B04Straturi_app.png, B04Straturi_app_detalii.png)
Close in structure. Differences: title "Hartă și satelit" vs "Straturi"; segmented control has 3 tabs (Hartă · Detalii · Extra) in a bordered track with forest-filled active tab vs canvas 2 tabs, white active pill on `#F4F6F3` track; base tiles are a 2x2 grid with 4 options (Hartă, Satelit, Satelit fără nori, Topografică) drawn with dark-green stripes, vs canvas 3 across (Topo, Satelit, Teren with "3D" chip) with real thumbnails and the label under; Detalii tab = three **default green iOS switches** (`Switch` without theme: `#34C759`, not forest) with bare labels "Baze Salvamont / Marcaje turistice / Poze de pe teren" + "Legendă rapidă" accordion, vs canvas rows with a 40 px tinted icon square, bold label + grey one-line subtitle, forest switch: "Marcaje", "Pante peste 30° (Nu e prognoză de avalanșă)" with danger-tinted icon `#F8E5E2`, "Cabane și apă". Legend/overlay colours inside use `#DC2626` and `#2563EB` (`map_layers_sheet.dart:377-398`).
Fix: `components/map/map_layers_sheet.dart`: rename title (ARB `map_layers_title` = "Straturi"); 2 segments (Hartă, Detalii), merge Extra into Detalii; tiles 3 across 112x112 radius 16, selected = 2 px forest border + white check circle; `Switch` with `activeTrackColor: HiikoTokens.forest`, `inactiveTrackColor: #D5DDD8`, thumb white (set once in `theme.dart` `switchTheme`); section heading "Pe harta" 17/w800; replace `#DC2626`/`#2563EB` with `HiikoTokens.sos` / `HiikoTokens.cabinet`.

### B05Harta3D - Different  (B05Harta3D_app.png)
Canvas: stylised 3D ridge with the day's sun arc, round back + compass + "2D" buttons, bottom card "Soarele azi pe traseu / Acum 14:20 · soarele e spre SV · 205° / pădurea intră în umbră la 16:30 / Apus 17:48" with 4 time tiles (Acum, Ultima lumină pe creastă, Apus, Răsărit). App: pressing "3D" only pitches the same flat map (labels "Două degete în sus înclină harta." toast, forest filled 3D button), no sun card, no 2D label, cluster markers float at odd places because markers are not terrain-aware. A sun sheet exists (`components/map/sun_scrubber_sheet.dart`, terracotta `kSunScrubberTerracotta #D98B5F`, i.e. warm/orange not in canvas) but is reached only from navigation.
Fix: in 3D mode show the "Soarele azi" glass card (reuse `SunScrubberSheet` data, restyled: `#F4F6F3` tiles, active tile forest/white) at bottom, replace the control column with back / compass / "2D"; recolour `kSunScrubberTerracotta` -> `HiikoTokens.cabinet`.

### B06Busola - Not reachable (implemented partially)
Compass exists only inside navigation: `components/map/compass_sheet.dart` (753 lines, "Busolă" `compass_sheet_title`, peak bearing logic) and `components/navigation/peak_finder_sheet.dart` ("Ce vârf văd în față?"). No entry on the map home. Canvas shows a big compass rose card + "Ce vezi în față" list + "Arată pe hartă". Fix: add a compass button (appears when the map is rotated or in 3D) that opens the sheet; restyle `compass_sheet.dart` (uses `outdoor_tokens` and Material icons) to the canvas rose (ticks, N/E/S/W in ink w800, forest needle, "NE 42°" 40/w800).

### B07TraseuPeHarta - Partial  (B07TraseuPeHarta_app.png)
Canvas: forest trail with white casing, waypoint numbers 3/6/8, start play-dot, finish flag, "1 din 3" pager pill, card with photo 96x96, "Mediu · ★ 4,7", title, meta, bookmark round at right, capsule below, search shows the query with clear. App: forest trail line without white casing (`map_screen.dart:167`, `TrailLayer`), **bright green start dot** and dark checkered finish (G3), **blue dashed walk to "Gara Bușteni"** with blue-outlined pill (G2), card (`components/map/selected_trail_map_card.dart`): difficulty chip, title, "Mediu · 4,2 km · 1 h 24 min" (difficulty repeated), a "Cu trenul · 1,1 km" chip, bookmark and download as two round buttons at the bottom right, large empty white area under the text, no rating, no pager; the photo is blank for about 1 s then loads. The card has no "1 din N" when several trails share the tap.
Fix: casing layer (white 9 px under forest 5 px); card height 104, photo 80x80 radius 14, remove the duplicated difficulty text, put chip row in place "Mediu · ★ 4,7", bookmark top-right, download only in the right column; pager from `_unclusteredMarkersCache.nearby(trailId)` (already collects overlapping trails at `map_screen.dart:464`).

### B08Masiv - Not reachable (implemented, no entry point)
Route `/massif/:id` exists (`provider/router_provider.dart:437`, `routes/massif_screen.dart`, 796 lines) but nothing in the app navigates to it: the Eu "Masivele mele" tiles push `/journal#massifs` (`components/me/massif_grid.dart:64`) and open the Journal screen, which is an empty page "Încă n-ai nicio tură" (shot in session, not saved). Deep link ignored. Code vs canvas: Material AppBar with arrow + title (`:240-262`), header card, `_NoSignalBanner`, offline CTA card, list of trails; missing: photo header, stat chips (64 de trasee, 11 cabane, 3 gări), "Cele mai urcate" horizontal photo cards, "Ce să știi" tips, sticky "Descarcă harta Bucegi · 120 MB" button; Material icons `terrain_rounded`, `cloud_done_outlined`. Fix: push `/massif/<id>` from the Eu tile and from search results of type massif (B01); restructure per canvas.

### B09Cabana - Not reachable in this session (implemented, Partial)
`components/map/cabin_sheet.dart` is a full sheet ("Cabană", hours, phone, navigate, copy) with Material icons (`cabin_rounded`, `bed_outlined`, `call_rounded`, `navigation_outlined`) and no hut marker was visible around Bușteni to open it. Canvas: photo square 84, name, "Cabană · 1720 m · Bucegi", chip "Deschisă azi", rows Cazare / Mâncare caldă / Apă potabilă / Telefon / "La 1 h 50 de tine pe traseu", primary "Du-mă acolo" + round phone. Fix: align rows (40 px mint icon circle + label left + value right bold), swap Material icons for line set, add "Deschisă azi" chip, one primary + round call.

### B10FaraSemnal - Not reachable (cannot go offline on the simulator; code only, Partial)
Map home has a `map-offline-banner` (`routes/map_screen.dart:1618-1670`): white stadium pill, FA `linkSlash` icon, text "Fără semnal · harta din telefon" or "Fără semnal · doar poziția ta pe hartă" with retry icon; no top card with GPS accuracy ("GPS bun ±5 m"), no "În afara hărții descărcate" chip, no bottom green-check toast, no hatched out-of-map area. Fix: add `OfflineStatusCard` (icon tile, "Fără semnal." bold + "Harta Bucegi merge din telefon.", divider, GPS chip) and the hatched mask layer for tiles outside downloaded regions.

### B11HartaFaraSemnal - Not reachable (code only, Partial)
Sheet in offline mode: `_buildSheetOfflineDownloadedTrails` (`map_screen.dart:696`) vs canvas "Trasee descărcate în zonă: 18 · Listă" with horizontal photo cards each with a "Pe telefon" check chip. Fix: same card as B0 plus the chip; banner per B10.

### B12PunctPeHarta - Partial  (B12PunctPeHarta_app.png)
Tap on empty map gives the forest pin (good) and a card "Locație selectată / La 1.75 km de locația ta" (`map_screen.dart:1938 _buildSelectedLocationPanel`). Canvas: sheet "Punct ales · 1 840 m", coordinates line "45.4417, 25.4560", round close; full-width primary "Trasee lângă punct", outline "Planifică o rută până aici", chips "Copiază coordonatele" / "Trimite", list "3 trasee la sub 1 km" with colour dots and distances. App: wrong order (outline first, primary second), buttons are content-width pills (not full width), FontAwesome walking icon, no elevation, no coordinates, no copy/share, no list, dot decimal, card floats with 16 px margin and overlaps the SOS circle. Fix: rebuild the panel as a bottom sheet per canvas; elevation from `terrainElevationAt(lat, lon)`; copy via `Clipboard`; share via `Share.share('geo:lat,lon')`; list from `DropPinNearbyTrailsSheet` data (`components/map/drop_pin_nearby_trails_sheet.dart`).

### B13CuTrenul - Partial  (B13CuTrenul_app.png)
Opens from the "Cu trenul · 1,1 km" chip. App sheet (`components/map/train_access_sheet.dart`): periwinkle icon tile with blue train (G2), title "Cu trenul până la start", body "Gara Bușteni · 1,1 km pe jos · linia albastră" ("linia albastră" refers to the old blue line), buttons "Du-mă la gară" (forest, filled) and "Vezi trenurile" (outline), the tab capsule is drawn **over** the modal sheet (modal sheet is under the shell capsule), map behind with the blue dashed line. Canvas: floating inset sheet (radius 28) with trail name subtitle and round close, card with "Gara Bușteni / Cobori aici" and "1,2 km pe jos până la start / 15 min · urcare 60 m", info row "Orele trenurilor le vezi pe site-ul CFR.", primary "Deschide mersul trenurilor" with external icon, outline "Navighează până la start", no capsule. Fix: restyle per canvas; copy: drop "linia albastră"; show modal with `useRootNavigator: true` so it covers the capsule.

### B14SalvamontPunct - Different  (B14SalvamontPunct_app.png)
App (`components/map/salvamont_point_sheet.dart`): near-black chip "Bază Salvamont 24/7" (`salvamont_kind_base` is also wrong: canvas says "Punct de prim ajutor"), title "Post Salvamont (Bușteni)", sub "Munții Bucegi · 992 m", grey info box, **bright red `#DC2626` "112" button** (`:156`) next to a forest "Salvamont 0725…" button truncated, outline phone button "Salvamont Bușteni (0728 770 627)", double drag handle (a second sheet shows behind), no close button, Material icons (`phone_in_talk`, `terrain`, `call`, `route`), no distance/program rows. Canvas: round forest cross icon (56), "Salvamont Bușteni / Punct de prim ajutor", mint info bar "Pe munte, sună întâi 112.", rows Dispecerat: 0725 826 668 + round phone, Distanța de la tine: 3,4 km, Program afișat: zilnic 8-20 (verifică înainte), primary forest "Sună 112", outline "Sună dispeceratul". Never claim 24/7 when the data says opening hours. Fix: restyle; colour: use `HiikoTokens.forest` for call buttons (SOS red only on the SOS button); dismiss the underlying list sheet while a point sheet is open.

## Bug 1: tapping a cluster number zooms endlessly, then cluster/trail cannot be tapped

Reproduced on the simulator (shots `bug1_cluster_still_at_5m_scale.png`, B0 series): tap "28" (country) -> z~12 (3 km scale); tap "3" -> 500 m; tap "3" -> 50 m; tap "3" -> 5 m. The bubble "3" is still there at 5 m, still over the same junction.

Root cause (3 linked parts):
1. Tile zoom is clamped to 16 for the cluster query (`util/map/tile_math.dart:8` `kMaxClusterTileZoom = 16`, used at `:82`), and the server clusters with Supercluster `radius: 40, maxZoom: 16` (`web/src/lib/server/cluster_tiles.ts:273-274`, `web/src/routes/api/v1/search/trails/cluster/+server.ts:92-93`). Trailheads closer than about 40 px at z16 (about 100 m) are therefore one cluster at every camera zoom from 16 to 22. They never split.
2. The tap handler zooms in whenever `box != null` using `fitBoundsKeepingRotation` (`routes/map_screen.dart:1077-1112`) with no maximum zoom: the bbox of three trailheads 20 m apart fits at z~19-22. If all points coincide (`box == null`) it falls to `currentZoom + 3` (`:1109-1114`), with `kSafeCameraMaxZoom = 24` (`util/map/safe_camera.dart:25`) as the only cap. Each tap goes deeper and the camera ends up at the renderer limit (5 m scale) where the next tap changes nothing (no `MapEventCameraIdle`, no re-search).
3. Because a cluster of co-located trails never resolves into individual `point_count == 1` features (markers are only built for those, `components/map/trail_markers.dart`), the trails in it cannot be selected from the map at all. The only handler for the bubble is "zoom", so after the camera is stuck the "cluster/trail can't be tapped" symptom follows.

Concrete fix:
- `routes/map_screen.dart:1077-1135`: before fitting, compute `final z = controller.getCamera().zoom; final span = box == null ? 0.0 : max(box.east-box.west, box.north-box.south);`. If `z >= 14.5 || span < 0.0015` (about 150 m) then do not move the camera: `_clearSelectedTrail(clearLocation: true)`, open the sheet to medium (`_sheetController.animateTo(sheetMediumsize ...)`) and show a bottom "Alege traseul" picker with the cluster's trails (ids via the existing list search for the bbox, the sheet already shows them: result count equals `point_count`), tapping a row calls `_selectTrail`. Otherwise fit, but cap: compute the target camera with `controller.getCameraForBounds`-equivalent (or after `fitBounds` listen to `MapEventCameraIdle` once and if `zoom > 15.5` `safeAnimateCamera(zoom: 15.5)`).
- Replace the `currentZoom + 3` fallback with `min(currentZoom + 3, 15.5)`.
- `util/map/tile_math.dart:8`: raise `kMaxClusterTileZoom` to 17 and set Supercluster `maxZoom: 15` in the two server files so that at z>=16 every trail is a leaf; stack co-located leaves with a small angular offset (spiderfy) in `trail_markers.dart`.
- Add a widget test next to `test/util/map/cluster_tap_target_test.dart` for the "zoom capped / opens picker" branch.

## Bug 2: tab bar floats over the trail list sheet

Root cause: `components/base/wanderer_layout.dart:275-289` uses `Scaffold(extendBody: true, bottomNavigationBar: _FloatingNavCapsule)`. The body (map + sheet) is therefore laid out to the full screen height and the capsule (about 66 px high + `bottomInset + 10`, built at `:416-431`) is just painted above it. The sheet in `routes/map_screen.dart` is a `DraggableScrollableSheet` sized from the full height (`:380-398`, `sheetMinSize = (shellBottom + 80) / screenHeight`) and its `ListView` bottom padding is only `shellBottom + 24` where `shellBottom = MediaQuery.paddingOf(context).bottom` (home-indicator inset, 34 px, `:1303-1308`). Nothing reserves the capsule's height, so rows slide under it (capsule is semi-transparent with blur, so row text shows through, see every B0 shot). The same applies to the selected-trail card (`selected_trail_map_card.dart`) and SOS offset (`:859`).

Fix:
1. Add `const double kNavCapsuleHeight = 66;` and `double navClearance(BuildContext c) => MediaQuery.paddingOf(c).bottom + 10 + kNavCapsuleHeight + 12;` in `components/base/wanderer_layout.dart` (export).
2. `map_screen.dart:380`: `final shellBottom = navClearance(context);` (instead of `media.bottom`), so `minH`, `targetMediumH` and `sosBottom` (`:859`) all clear the capsule.
3. `map_screen.dart:1303-1308`: `padding: EdgeInsets.fromLTRB(16, 8, 16, navClearance(context))`; same at `_buildSheetOfflineDownloadedTrails` (`:696`) and `_buildSheetOfflineState` (`:770`).
4. Keep the capsule opaque enough: `capsuleColor` (`wanderer_layout.dart:350`) alpha >= 0.94 and drop the `BackdropFilter` (canvas capsule is solid).
5. Make full-screen modals cover the capsule: `showModalBottomSheet(useRootNavigator: true)` in `train_access_sheet.dart:100`, `salvamont_point_sheet`, `cabin_sheet`, `map_layers_sheet` (B13 shot shows the capsule over the sheet).
Verify: sheet at all three snaps, last row fully visible above the capsule, SOS never inside the capsule.

## Ranked fix list

1. Bug 2 (tab bar over list): small change, visible on every map screenshot (wanderer_layout.dart, map_screen.dart).
2. Bug 1 (cluster endless zoom, unreachable trails): map_screen.dart + tile/server radius.
3. Map home B0 restructure: remove zoom box/scale bar/profile button, SOS to the right, Înregistrează pill, chips Ușor / Sub 4 ore, horizontal photo cards with "Listă" (map_screen.dart, explore_quick_chips.dart, nearby_trail_row.dart).
4. Map colour sweep G2/G3/G9: blue dot/trail/walk line, bright green start, dark hillshade, Material greens in switches.
5. Filtre B02 rewrite as a bottom sheet with difficulty, duration, length, climb, type, toggles.
6. Onboarding: make the flow reachable (nothing routes to `/onboarding`), build A02 hero, A10 consent, A11 notification pre-prompt, A05-A09 per canvas; fix Welcome copy and Info.plist English strings.
7. Splash A01: forest background, white wordmark, tagline, shorter hold.
8. Login A12: new title/labels/copy, remove the self-host slogan and Autentificare wording.
9. Search B01: grouped results, remove red "RO" badge and chip row, Anulează.
10. Salvamont B14 and pin sheet B12: remove bright red `#DC2626`, restructure rows, add coordinates.
11. B07 card and markers; B13 train sheet colours and copy; B04 Straturi (title, tabs, switches, tiles).
12. B03 expanded list: hide map controls and SOS when the sheet is full, header pinned, photo cards.
13. B08 massif: add entry points and redesign; B06 compass entry; B09 cabin sheet restyle; B10/B11 offline status card.
14. Global: capsule restyle (text only, white active pill), FontAwesome to one icon set, `1,8 km` formatting.

## Counts

30 boards. Matches 0. Partial 12 (Main, Structura, A05, A07, A08, A09, A13, B04, B07, B09, B12, B13). Different 11 (A01, A02, A03, A06, A12, AppHarta, B01, B02, B03, B05, B14). Missing 3 (A04, A10, A11). Not reachable as guest 4 (B06, B08, B10, B11; B09 judged from code, hut marker not found). Onboarding A05-A09 judged from code: `/onboarding` has no entry point.
