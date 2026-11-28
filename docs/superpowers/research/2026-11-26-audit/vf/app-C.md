# Audit app vs canvas, slice C (boards H, E, G)

Date 2026-11-27. Simulator hiiko-audit-C (iPhone, Romanian, guest). Canvas PNGs: `vf/shots/C/<Board>_canvas.png`. App PNGs (live): `AppEu_app.png`, `AppEu_app_scrolled.png`, `AppReels_app.png`, `G02Salvate_app.png`, `G03ListaWeekend_app_colectii.png`, `G04TureleMele_app.png` (this is Salvate > Ale mele, the row "Turele mele" opens it), `G04TureleMele_app_jurnal.png`, `G05HartiFaraNet_app.png`, `G06Setari_app.png`, `G07ContactUrgenta_app.png`, `G10Creeaza_app.png`, `G11ExtraEu_app_bagaj.png`, `E07Notificari_app.png`.

Status legend: Matches / Partial / Different / Missing / Not reachable as guest / Code-only. "(code)" means the screen was reviewed from source only (SOS, alerts, anything needing data, an account or a trail). Nothing was posted, sent, or downloaded. No SOS, alert, SMS, report, like, comment, group or upload was triggered.

Caveats seen live: the map shows no tiles and "Niciun traseu găsit" in this simulator (no network data for guest), so any screen that needs a trail or a post could not be opened. Several canvas boards render with `??r.t` / `{{x}}` placeholders in the headless render (G06, E07, G03); for those the canvas copy was taken from `canvas-board-texts.md`.

Global findings (apply to every board below)
- Bottom nav: app = dark `#2A3633`-ish pill with icons + labels, active tab = teal filled pill (white icon + text). Canvas = dark pill, text only (no icons), active tab = white pill with dark text. See `AppEu`, `AppReels`, `H03`.
- Icons: FontAwesome icons still used in Settings, Profile, Moderation, Community error state (`FontAwesomeIcons.*` in settings_screen.dart 9x, profile_screen.dart 9x, moderation_sheets.dart, community_screen.dart:607, emergency_contact_screen, saved_screen, etc.); canvas uses thin outline line icons. Material default icons (`Icons.*_rounded`, `ListTile`) in many places.
- Header: canvas uses a round white back button (40 px, with the screen title next to it); app uses a bare arrow `<-` and, on G05/G07/G06, a centred title. Status bar differs only because the canvas fakes it.
- Raw English error text reaches the UI (G05).
- Colour leftovers: `HiikoTokens.info` `#0369A1` (blue) used for the freezing chip; `statusWarning` amber in low battery.

---

## H · Hiker alerts (all code-only except where noted)

### H01 Alertă în față (code-only)
Files: `components/navigation/waze_nearby_prompt.dart` (lines ~400-720), `components/navigation/nav_live_overlays.dart:268`.
Status: Partial.
| Item | Canvas | App | Fix |
|---|---|---|---|
| Card | white, radius 20, no coloured border, soft shadow, close X in grey circle | `Card` elevation 4, radius 16, border 1.4 px in category colour | radius 20, remove category border, shadow 0 4 16 rgba(20,36,32,.12), X inside 32 px `#F4F6F3` circle |
| Title/meta | "Urs în față" 17 bold; meta "la 400 m · acum 25 min · confirmat de 3 drumeți" (2 lines) | same copy (`report_ahead_title`, `report_ahead_meta`) | OK; icon well 40 px pink radius 12 (app 34) |
| Note quote | grey `#F4F6F3` box with the user note in quotes | not shown as a quote box (note only used for lock-screen body) | add the report note in „…" inside a `#F4F6F3` radius 12 box |
| Advice | grey info row: (i) icon + "Nu fugi. Retrage-te încet…" ink text | `palette.bg` tinted (pink) box, red text, no icon | grey box `#F4F6F3`, ink text 13, `info_outline` 16 grey icon |
| Bear guide link | not in canvas | extra "Ce faci dacă vezi un urs" row | remove from card (keep as secondary action in details) |
| Buttons | two equal pill buttons, `#F4F6F3` fill, 44 high, "Încă e acolo" / "Nu mai e" | tonal mint + outlined, compact 8 px padding | both `FilledButton` `#F4F6F3`, ink text 700, height 44, radius 22, 8 px gap |
| Thanks state | "Mulțumim! Ai ajutat 3 drumeți din spate." | `report_vote_thanks` "Mulțumim, confirmarea ta ajută comunitatea." | change copy |
| Map | label pill "Urs · 400 m" red on white next to pink marker; "+25 min" pill | marker has no label pill | add white pill label with red text next to the marker (see H03) |

### H02 Raportează (code-only)
Files: `components/navigation/waze_report_sheet.dart`, i18n `report_*`.
Status: Partial (structure matches, copy and order differ).
- Title: canvas "Ce ai văzut?" + "Îi ajuți pe cei care vin din spate."; app `report_title` "Ce ai observat?" + `report_subtitle` "Ceilalți îl văd pe hartă și primesc o alertă când se apropie." Fix: change both ro strings to canvas copy.
- Order: canvas Urs, Câini de stână, Gheață / noroi, Copac căzut, Zăpadă, Animale, Izvor, Priveliște, Adăpost. App `_kReportBoardOrder` = bear, deer, shepherdDogs, iceMud, fallenTree, snow, spring, viewpoint, shelter. Fix: reorder to bear, shepherdDogs, iceMud, fallenTreeTerrain, snow, deer, spring, viewpoint, shelter.
- Tiles: canvas 3x3, white tiles radius 16, icon in 36 px well (pink for hazards, mint for neutral), label 700 13, TTL chip below ("3 h", "Rămâne"), selected = 2 px forest border. App: sage tiles radius 14, well 30, label 11 px (too small). Fix: tile white `#FFFFFF`, radius 16, label 13, well 36, chip 11.
- Note row: canvas single row pencil icon + "Adaugă un detaliu (opțional)" in a white radius-16 field, no photo buttons; app has label "Câteva cuvinte (opțional)", hint, plus two round camera/gallery buttons. Fix: label removed, placeholder `Adaugă un detaliu (opțional)` with `edit_outlined`; move photo to a secondary action or remove from this sheet.
- Submit: canvas always-on forest pill "Trimite" 52 high; app disabled with "Alege ce ai văzut" and "Trimite: {kind}" after selection. Fix: label "Trimite", disabled style only when nothing selected (keep light forest at 40%).
- Footer: canvas wifi icon + "Se trimite și fără semnal, când prinzi net."; app `cloud_done_outlined` + same copy. Fix: icon `wifi`.
- Header: canvas X is a 32 px grey circle on the right of the title row, title centred; app title left-aligned with bare X.

### H03 Alerte pe hartă (code-only; map empty in simulator)
Files: `components/map/selected_trail_map_card.dart`, `selected_trail_report_markers.dart`, `components/trail/active_hikers_badge.dart`, `map_screen.dart`.
Status: Partial.
- Card: canvas 84 px thumbnail left, title "Bușteni – Vf. Omu pe Valea Cerbului", meta "★ 4,8 · Greu · 12,4 km · 6 h 10", red-tint pill "⚠ 2 alerte pe traseu", divider, "12 drumeți pe traseu acum" + "ultimele 30 min". App has the alerts chip (`selected_trail_alerts_count`) and hikers badge (`active_hikers_count`) but also a train chip, pager chevrons, an offline/download button, and "ultimele 30 min" caption is missing. Fix: drop pager/train chip from this card (move to list), add right-aligned "ultimele 30 min" grey caption, bookmark icon top right as 36 px sage circle.
- Alert markers: canvas 36 px pink circle, white 2.5 px ring, plus a dark red label pill ("Gheață") on the first marker. App 38 px circle with 2.5 px coloured border and no label. Fix: border white, add label pill (`Gheață` etc.) for the nearest alert.
- Search bar and layers button: canvas pill search with magnifier + round layers button; app has extra filter icon and profile button (see map boards in slice A/B).
- SOS button: canvas red 56 px circle on the right edge above locate button; app red circle bottom-left (live shot). Fix: move to right column.

### H04 Acum pe traseu (code-only)
Files: `components/trail/page/now_on_trail_section.dart`, `crowd_conditions_card.dart`.
Status: Different (embedded section, not the dedicated screen).
- Canvas is a standalone page: back button + trail name in header, big heading "Acum pe traseu", card with giant "12" (green, 56 px) + "drumeți / în ultima jumătate de oră" + pill "• acum", bar chart "Când e aglomerat" with hour labels 7–19 and "azi", "Alerte active" card, "Puncte utile" two-up chips. App renders it as a section inside the trail page with green dot + title, `active_hikers_count` sentence, caption `now_on_trail_anonymous_note` ("Număr anonim — …"), `_HourlyCrowdChart` 54 px high, caption "Media ultimelor 14 zile…".
- Copy: "Puncte pe traseu" (`now_on_trail_permanent_points`) vs canvas "Puncte utile"; "expiră în" matches; votes summary "{c} confirmări · {d} nu mai e" vs canvas "expiră în 45 h · 5 confirmări".
- Fix spec: create `NowOnTrailScreen` route (opened from "Acum pe traseu" row in trail page): header row (round back + trail name 1 line), H1 "Acum pe traseu" 28/800, summary card (number 56/800 `#1F5A4E`, label two lines, pill `#E3EEE9` "• acum"), chart card with 13 bars (highlight current hour `#1F5A4E`, rest `#CFE0D2`, 12 px label row, "azi" right), alert card rows with 40 px pink icon well, two pills "Încă e acolo"/"Nu mai e" (sage), points card with two sage chips (icon well + title + sub), sticky bottom forest button "+ Raportează ceva" (opens H02). Rename string to "Puncte utile".

### H05 Vântul pe creastă (code-only)
Files: `components/navigation/nav_ridge_wind_card.dart`, `routes/navigation_screen.dart:6013, 6042`.
Status: Partial.
- Icon: canvas white 40 px radius 12 tile with red wind glyph; app red-tint tile with `Icons.air_rounded` (Material default). Fix: white tile, custom thin wind icon in `#8F2219`.
- Body: canvas "Rafale de 65 km/h după ora 14. Ești la 40 min de creastă."; app `nav_ridge_wind_body` "Rafale de {kmh} km/h pe creastă în ~{minutes} min." Fix: new string "Rafale de {kmh} km/h după ora {hour}. Ești la {minutes} min de creastă."; pass the hour of the peak.
- Buttons: canvas two buttons side by side filling the width: primary forest pill "Ocolește creasta" (white text) and white pill "Am înțeles" (ink text), 44 high. App: red-filled "Ocolește creasta" + red-outlined "Am înțeles", right-aligned Wrap. Fix: forest `#1F5A4E` filled flex 2, white filled flex 1.4, both radius 22, no red.
- Card: canvas has no border, radius 20, pink `#F8E5E2` fill; app has 1.2 px red border and a black shadow. Fix: remove border.
- Freezing chip (`NavFreezingTrailChip`): canvas white pill, pink circle with red snowflake, text "Îngheț pe traseu · ia colțari" in ink; app blue (`HiikoTokens.info` `#0369A1`) tinted pill with `ac_unit_rounded`. Fix: white fill, ink text, pink circle (`#F8E5E2`) with `#8F2219` snowflake, drop blue.
- Top banner, "+30 min" pill, stats row (4,2 km / 2 h 40 / 1 610 m + Pauză / Termină) belong to the navigation boards (D); not re-audited here.

### H06 Alertă pe ecranul blocat (code-only)
Files: `services/nav_alert_notification_service.dart`, `services/navigation/nav_lock_screen_presenter.dart`, `routes/navigation_screen.dart:2895-2910`.
Status: Missing.
- Canvas: a hiiko notification (small forest app icon, "hiiko  acum", pink icon + "Gheață / noroi în față", "la 300 m · confirmat de 5 drumeți. Mergi încet pe porțiunea cu lanțuri.") plus a Live Activity card (progress line "Spre Vf. Omu", 1 610 m, "2 h 40 până sus", "4,2 km", next turn "În 350 m, la dreapta").
- App: only a local notification (`showHazardAhead`, title `lock_hazard_title`, body = user note or "{kind} în față"); no iOS Live Activity / ActivityKit target (`grep ActivityKit` finds nothing in `ios/`), no advice sentence in the body.
- Fix: (1) body = "{distance} · confirmat de N drumeți. {advice}" using `report_advice_*`; set notification category icon to the forest app icon; (2) add a Live Activity widget extension (iOS 16.2+) fed by `NavLockSnapshot` (instruction, remaining distance, eta, progress, summit elevation). Needs Xcode target; scope as a separate wave.

---

## E · Safety, group, community

### E1 AppSos (code-only)
Files: `routes/sos_send_screen.dart` `_buildActivePhase`, `components/navigation/sos_banner_and_dialog.dart` (`SosActiveCoordsBlock`, `SosNearestSalvamontCard`, `SosEmergencyPhoneButtonsRow`).
Status: Different.
- Canvas: white page, "SOS" in red 28/800 left, X in grey circle right; sage card "Citește-le la telefon salvatorului" + coordinates 28/800 "45.4053° N · 25.4621° E" + "Altitudine 1 840 m · lângă Cabana Mălăiești · acum 20 s"; mini map card with "Vin spre tine" pill and responders (name · ETA pills, dashed lines); red "Sună 112" 56 px pill; row: outlined "Salvamont 0725 826 668" + dark `#142420` "Fluier" button; sage card "Ce se întâmplă acum" with checklist (green checks, last item red arrow "Semnal pentru 112: încearcă 300 m mai sus").
- App: whole screen red `#B62F24` (Scaffold `backgroundColor: HiikoTokens.sos`), white text, header with `Icons.sos_rounded` + "Ce se întâmplă acum" (`sos_steps_header`), translucent black cards, step rows with `Icons.check_circle_outline`/`bluetooth_*`, SMS button, "Ajutorul vine" block, resolve button, 112 + Salvamont buttons. No mini map, no Fluier (whistle) action, no signal-hint step.
- Fix spec: after the countdown, switch Scaffold to `#F4F6F3` white-card layout as in the canvas: header (SOS red title + X), coordinates card, `SosResponderMap` (static MapLibre card 190 px high, radius 20, responder pills), `FilledButton` red 112, row Salvamont outlined + Fluier (plays loud tone / flashes torch), checklist card. Keep red only for the 112 button and the title. Add signal-hint step ("mergi 300 m în sus") when `no signal` and terrain estimate is available.

### E2 SOS numărătoare (code-only)
File: `routes/sos_send_screen.dart` `_buildCountdownPhase` (lines ~300-500).
Status: Different.
- Title: canvas "Trimitem SOS în" centred 28/800 white, no icon, no X; app `Icons.sos_rounded` + "Trimitem alerta SOS" + X.
- Ring: canvas 150 px hollow white ring (stroke 8) with the number 120 px 900 inside, no progress arc; app 128 px progress ring with 48 px number.
- Caption: canvas "La zero anunțăm telefoanele hiiko din jur și grupul" (bold 17, centred) + "Poziția ta: 45.4053° N · 25.4621° E" (13); app "Se trimite în N s".
- Buttons: canvas primary = white pill "Mai repede, trimite acum" (red text, 56 high), secondary = outlined white "Anulează"; app is reversed (white "Anulează" first, outlined "Trimite acum") and adds direct-call buttons under them.
- Fix: new copy strings, reorder, remove the call buttons from countdown (they stay on E1), ring 150/number 120.
- "SOS trimis" state in E2 canvas (second frame): white-text on red "SOS trimis", "Acum câteva secunde · coords", "Am făcut deja, automat" list (3 checks), "Stai pe loc dacă poți…", "Sună 112" white, "Anulează SOS" outlined. App has no equivalent intermediate frame (jumps to E1 layout).

### E3 Ajutorul vine (code-only)
Files: `routes/sos_send_screen.dart` (active phase "Ajutorul vine" block lines ~780-830), `components/navigation/sos_banner_and_dialog.dart` (`MyActiveSosBanner`).
Status: Different.
- Canvas: red status bar strip "● SOS activ · 6 min", white body, H1 "Ajutorul e pe drum", vertical timeline with 3 green checked steps ("Te-au auzit 3 telefoane hiiko din jur / acum 6 min", "Grupul știe / Ana și Mihai au poziția ta", "Ai trimis SMS către Mama / acum 5 min · cu locul tău") and an active outlined step "Mihai vine spre tine · 4 min / la 310 m, coboară pe potecă", map card with "Tu" and "Mihai · 4 min", grey tip "Stai pe loc dacă poți. Păstrează bateria: ecranul se stinge, alerta rămâne.", red "Sună 112", outlined forest "Sunt bine, opresc SOS".
- App: red screen with a "Ajutorul vine" card (`sos_help_coming_title`, responder count, `~N min`), resolve button "Am rezolvat / Anulează SOS" (`sos_banner_resolve`). No timeline, no map, no tip.
- Fix: timeline widget (22 px circles `#1F5A4E` with check; connector 2 px `#CFE0D2`), copy as canvas, resolve label "Sunt bine, opresc SOS".

### E4 Alertă primită (AppSosAlerta) (code-only)
Files: `routes/incoming_sos_screen.dart`, `components/map/incoming_sos_map_popup.dart`.
Status: Different.
- Canvas: map behind, "Ana · SOS" red pill on the marker with dotted line to the user, white bottom sheet with red header strip "⚠ Cineva din apropiere cere ajutor", "Ana, la 420 m de tine" 22/800, detail line "Pe Valea Cerbului, mai sus cu 110 m. Alerta a venit prin Bluetooth, acum 1 min.", sage card "Coordonatele ei / 45.4071° N · 25.4655° E", mint card "Tu ai semnal. Sună la 112 și spune coordonatele ei.", buttons "Du-mă la ea" (sage) + "Sună 112" (red).
- App: full-screen red (`backgroundColor: _red`), `Icons.sos` 80, `incoming_sos_title` "{name} are nevoie de ajutor", `incoming_sos_distance` "La X de tine", `_CoordsRow` with copy icon, big buttons Navigate / "Vin" / 112 / "Am văzut". The map popup (`IncomingSosMapPopup`) is another variant with `sos_incoming_popup_*` strings.
- Fix: replace by a bottom sheet over the map (route to Ana drawn dotted red), copy as canvas, two buttons only; keep "Vin" / "Am văzut" as small text links below. Copy: "Du-mă la ea" (app uses masculine "Du-mă la el" `incoming_sos_navigate`; add gender-neutral/name-aware variant), "Ana, la {distance} de tine".

### E01 Grupul pe hartă (code-only; no group can be created as guest)
File: `components/navigation/group_sheet.dart` (`LiveGroupSheet`, 2341 lines).
Status: Partial.
- Canvas: map with member markers (round avatar initials, name · distance label pill, dotted ring when stale), bottom sheet "Grupul tău / 3 pe traseu", member rows (avatar, "la 380 m în față · ajunge la cabană în 12 min", battery icon + 64%, signal bars "semnal bun"), forest button "Cheamă grupul" with a vibrate icon.
- App: member list uses `group_member_ahead/behind/eta_to_me/last_seen/off_trail` strings (same idea), title `group_members_title` "În grup ({count})", Material icons (`Icons.bluetooth_*`, `visibility_rounded`, `history_rounded`, `group_add_rounded`). Battery/signal row and "Cheamă grupul" action not found in code (no string).
- Fix: title "Grupul tău" + right label "3 pe traseu"; add battery% + signal-bars row per member; add bottom CTA "Cheamă grupul" (sends a push/vibrate ping to members); replace Material icons by outline set; top pill "Valea Cerbului · grupul" with round back button.

### E02 Locație live (code-only)
File: `group_sheet.dart` ~1440-1740 (`group_live_share_*`, `group_family_link_*`).
Status: Partial.
- Canvas sheet: H1 "Arată-le celor de acasă unde ești", "Primesc un link. Îl deschid fără cont.", three bullet rows in mint 40 px circles (pin, signal bars, flag: "Unde ești pe traseu / Când a fost ultima dată pe hartă / Când estimezi că termini"), card with "Trimit la / Mama" + "Schimbă" and "Cât timp / Până termin tura" row, forest CTA "● Pornește locația live".
- App: title `group_live_share_title` "Locație live", 3 bullets with Material icons (`my_location`, `schedule`, `link_off`) and copy "Unde ești pe hartă în timp real / Ora estimată… / Linkul se oprește…". No recipient picker ("Trimit la Mama") and no duration row; extend button "more_time" exists on the active state.
- Fix: replace title and bullets with canvas copy; add recipient row pre-filled from emergency contact (`emergencyContactProvider`) and duration row (until finish / 2 h / 8 h); CTA "Pornește locația live" with a record-dot icon; map above with X round button, marker "Tu · 1 840 m".

### AppReels (E7 Comunitate)
Files: `routes/community_screen.dart`, `components/community/reel_page.dart`, `post_card.dart`.
Status: Different. Live shot `AppReels_app.png`.
- Canvas: full-bleed photo reel, status bar over image, tabs "Prieteni / Lângă mine / Recente" overlaid in white (active underlined), right rail: heart + count, "Trimite" paper-plane; bottom-left avatar "I" + "Ioana M. · acum 2 h", caption 15, white pill "↗ Vezi traseul" + "Piatra Craiului · 6 h", floating nav pill.
- App (guest, nothing in the area): white app bar "Comunitate" with a list-toggle icon and a bell, tabs "Prieteni / Lângă mine / Toată țara", grey hint "Arătăm ce e în jurul hărții.", centred empty text "Încă nu sunt fotografii din ture aici." (no illustration, no action). Reel code: rail has like, comment (`chat_bubble_outline`), share, more (`more_horiz`); "Vezi traseul" button forest fill with `route_outlined` icon and 1 px light border.
- Fix: (1) third tab label "Recente" (`community_tab_country`); (2) default view = reel with photos; empty state should be a centred card with icon + "Nu e nimeni pe aproape încă" + button "Vezi toată țara"; (3) rail: heart+count, "Trimite" (label under icon), drop comment/more from the rail (comment count goes into caption row, more under "…" on the header); (4) CTA = white pill, ink text, 700, with `trending_up` line icon; trail name + duration text to its right in white 13; (5) hide app bar over reels, tabs float over the photo with 40% black gradient behind.

### E06 Comentarii (code-only)
Files: `components/community/reel_page.dart` (`_ReelCommentsSheet`, `showReelCommentsSheet`), `components/trail/comment_list.dart`.
Status: Different.
- Canvas: sheet titled "24 de comentarii" centred with X circle, list of comments (36 px coloured initial avatar, "Ioana M.  acum 1 h", text, "Răspunde", heart + count on the right, red heart when liked), bottom composer row: "G" avatar + rounded `#EEF3F0` input "Scrie un comentariu…" + sage send circle.
- App: `_ReelCommentsSheet` shows heading `community_reel_comments` "Comentarii" and embeds `CommentList(trail: trail)` — the trail-review comments, not post comments; no per-comment likes, no "Răspunde", no composer visible in code.
- Fix: dedicated `PostCommentsSheet` (title "{n} de comentarii"), item widget as above, composer pinned above keyboard. Needs a post-comments API; until then hide the comment button rather than show trail reviews.

### AppVeziTraseul (E9) (code-only)
File: `components/community/reel_route_sheet.dart`.
Status: Partial.
- Canvas: sheet over the photo: 56 px photo thumb + "Poza lui Andrei P. e de aici" + trail name 20/800, route map card with photo marker and "Start: gara Bușteni" pill, stats row "12,4 km distanță / ↑1 420 m urcare / 6 h 10 timp / Greu nivel", description paragraph, buttons "Salvează" (outlined forest) + "Deschide traseul" (forest).
- App has `community_reel_see_trail`, `_open_trail_page`, `_start_trail` ("Pornește pe traseul ăsta"), stats `community_stat_distance/ascent/time`. No "Poza lui … e de aici" line, no difficulty stat, no Save button; primary and secondary CTAs differ (Start / Open).
- Fix: add origin line, 4th stat "Greu / nivel", description (first 2 lines of trail description), CTAs Salvează + "Deschide traseul" (rename `community_reel_open_trail_page`); keep "Pornește" inside the trail page.

### E05 Profil drumet
Files: `routes/profile_screen.dart` (1802 lines), `profile_follow_screen.dart`.
Status: Not reachable as guest (needs another user's profile; own profile shows `account_needed_profile` sign-in prompt). Code review: Partial.
- Canvas: round back + share buttons, 84 px avatar (teal) centred, name 24/800, city grey, "312 urmăritori · 148 urmărește", forest pill "+ Urmărește", two sage stat cards (Ture 86, Vârfuri 31), tabs Ture/Poze/Recenzii with forest underline, 3-col photo grid radius 12, link "Vezi toate cele 214 poze".
- App has tabs `profile_tab_hikes` (Ture) / `profile_tab_photos` (Poze) / `profile_tab_reviews` (Recenzii), FontAwesome icons (9 uses), `joined`, `add_bio`/`no_bio_yet` lines (not in canvas). Stat cards and "Vezi toate cele N poze" link not confirmed in code.
- Fix: header centred as canvas, remove bio/joined lines, add the two stat cards, photo grid 3 columns, link under grid; swap FA icons.

### E07 Notificări
File: `routes/notifications_screen.dart`.
Status: Not reachable as guest (bell opens sheet "Ai nevoie de un cont"). Code review: Partial.
- Live defect (`E07Notificari_app.png`): the guest gate bottom sheet ("Ai nevoie de un cont", "Creează cont", "Intră în cont", "Nu acum") is drawn under the floating nav pill; the second and third buttons are hidden behind the nav bar. Fix: show the sheet with `useRootNavigator: true` above the shell, or add `MediaQuery.padding.bottom + navHeight` bottom padding.
- Canvas: round back button + H1 "Notificări", group labels "Azi" / "Săptămâna asta", rows with 36 px initial avatar + small action badge (heart/check/plus/route), bold name + text + grey time.
- App: AppBar title, groups `notifications_group_today` "Astăzi", `_week` "Săptămâna aceasta", `_earlier` "Mai devreme"; `ActorAvatar` (image), unread tint mint 45%, bold title. Fix: group labels "Azi" / "Săptămâna asta" / "Mai devreme", add badge icon on avatar, initials fallback, big left-aligned title.

### E12 Raportează postarea (code-only)
File: `components/community/moderation_sheets.dart`.
Status: Different.
- Canvas: bottom sheet, three rows with 36 px sage circles: flag "Raportează postarea", block "Blochează pe Andrei M.", eye-off "Ascunde postarea", then full-width sage pill "Anulează".
- App: Material `ListTile`s with `Icons.flag_outlined` / `Icons.block_outlined` (error-red), labels "Raportează" (`moderation_report`) and "Blochează pe {name}", no Hide action, no Cancel button; report form uses `FontAwesomeIcons.ban/circleExclamation/check/clock` and radio list.
- Fix: custom row widget (circle icon 36, label 700 15), labels "Raportează postarea", "Ascunde postarea" (local hide), "Anulează" pill, all ink colour (no red); replace FA icons.

### E13 Unde prinzi semnal
Status: Missing. No screen, route or string (`grep` for "Aici e cel mai probabil", "Urcă pe creastă, spre semnal", "Cum vede cine vine spre tine" finds nothing). Canvas: red SOS banner "SOS activ · se trimite când prinzi semnal / Te-au auzit 2 telefoane hiiko din jur", white card "Aici e cel mai probabil să prinzi semnal / 300 m · 6 min, urcare 40 m", map with dotted path to a green target ("300 m") and "Tu", bottom sheet "Urcă pe creastă, spre semnal" + "Acolo poți suna tu la 112. Mergi încet, pe unde e sigur." + "(i) Estimare din relief. Nu e garantat." + buttons "Rămân aici" / "Du-mă acolo" + link "Cum vede cine vine spre tine". Fix: new `SignalSpotScreen` using DEM + coverage hint from `sos_flow`; entry from E1 checklist step. Large feature.

### E14 Grup cod QR
File: `group_sheet.dart` (`group_show_qr`, `group_code_share`, `group_qr_hint`, `qr_flutter`).
Status: Different (code-only).
- Canvas full page "Cheamă-i în grup": big QR with hiiko mark in the centre, "sau spune codul" + "BUC-4821" 28/800, hint "Ceilalți scanează codul. Merge și fără semnal, prin Bluetooth, dacă sunteți aproape.", segmented "Cu semnal | Doar Bluetooth", "Link pentru familie" card (link icon circle, "Familia vede grupul până la 20:00", "hiiko.ro/unde/bcx4 · îl trimiți tu", buttons "Prelungește 2 h" sage + "Oprește linkul" outlined).
- App: QR and code inside the group sheet (button "Arată cod QR" opens dialog), code format "K7P4 2X9M" (`group_join_hint`) vs canvas "BUC-4821"; mode strings `group_mode_ble/online`; family link `group_family_link_*` present.
- Fix: dedicated page, QR centre logo, code format `AAA-0000`, segmented control, family-link card copy "Familia vede grupul până la {time}" (add string) and buttons as canvas.

---

## G · Me

### AppEu (G0) (live)
File: `routes/me_screen.dart`, `components/me/*`. Shots `AppEu_app.png`, `AppEu_app_scrolled.png`.
Status: Different.
| Item | Canvas | App |
|---|---|---|
| Header | 56 px teal avatar "G", "Grigore" 22/800, "14 ture · 186 km · 11 vârfuri", sun icon round button | 64 px dark `#142420` avatar with person icon, "Fără cont", teal pill "Intră în cont", gear round button |
| Block 1 | white card "Hărți fără net / 412 MB" with 3 rows (Gata / Se descarcă · 64%) + sage button "Adaugă un masiv" | card "2026 pe munte" (0 ture, 0 m pe jos, 0 m urcați), then "Masivele mele 0 din 32" grid of 8 tiles, "O tură pe lună" strip Aug–Feb (all empty), none of which is in the canvas |
| Block 2 | two photo tiles: "Salvate / 9 trasee", "Turele mele / Ultima: Ciucaș" | none |
| Block 3 | white list: "Grupul meu / Ana, Mihai · 2 pe hartă", "Contact de urgență / Mama · 0722 *** 418" (2 rows) | 8-row list: Salvate, Creează, Turele mele, Hărți fără net, Contact de urgență ("Nesetat"), Jurnalul meu, Ce iau cu mine, Setări; plus pills "Harta mea de dru…" (truncated) and "Pașaport Carpați …" (truncated) |
| Nav | text-only pill | icon+text, teal active |
- Fix spec: rebuild `MeScreen` as: header (avatar 56 + name + stats line; guest = name "Oaspete" + "Intră în cont" text link), card `Hărți fără net` (sum MB, up to 3 packs, sage "Adaugă un masiv" button), two photo tiles (Salvate / Turele mele; use latest photo, fallback `hiiko` logo placeholder), list card with "Grupul meu" and "Contact de urgență" (subtitle "Nesetat" → "Adaugă un contact"). Move Creează, Jurnal, Ce iau cu mine (→ "Mai mult"), Setări (gear in header), Pașaport, Harta mea under G11 "Mai mult". Remove 2026 card, massif grid and month strip from this screen (or move to Jurnal). Fix truncated pills (single column, full width).
- Icons: row icons are FA-solid/Material mix in mint circles; canvas rows have no icons.

### G01 Profilul meu
Files: `routes/profile_screen.dart`, `routes/account_profile_screen.dart` (edit form: city/phone/language/experience).
Status: Not reachable as guest (no account). Code review: Different.
- Canvas: 84 px avatar + "Grigore / ◎ Brașov" + share and sun/settings round buttons, "38 urmăritori · 41 urmărești", two stat cards (14 Ture →, 9 Salvate →), card "2026 pe munte  Vezi tot" with 3 stats (186 km / ↑ 9 840 m / 11 vârfuri) + 12-month bar chart, tabs Ture/Poze/Recenzii, tour rows with 64 px thumbnail.
- App `profile_screen.dart` has the tabs and `share_profile`, FA icons; year card, stat cards missing. Fix: add stat cards and year card with 12 monthly bars (letters I F M A M I I A S O N D, current month highlighted), tour rows with 64 px photo.

### G02 Salvate (live)
File: `routes/saved_screen.dart`. Shot `G02Salvate_app.png`.
Status: Different.
- Canvas: round back, H1 "Salvate", "20 de trasee în 4 liste", dashed-border tile "+ Listă nouă", list card with 3 rows (56 px photo thumb, "Weekend cu trenul", "6 trasee · Publică", chevron).
- App: bare back arrow, H1 "Salvate", segmented control "Descărcate | Favorite | Colecții | Ale mele" (square-cornered, active mint), search field "Caută în bibliotecă…", chips "Sortează / Cu trenul / Categorii / …" (cut off at right edge), centred empty state (hiker FA icon in mint circle, "Ale mele"). Opens on "Ale mele" tab. Guest on Colecții: card with "Intră în cont ca să-ți păstrezi favoritele și colecțiile pe orice telefon." (button "Intră în cont").
- Fix: default tab "Colecții" showing lists as in canvas (list rows with thumbnail, count, visibility); demote "Descărcate / Favorite / Ale mele" to rows inside the list ("Favorite", "Descărcate") or a small segmented control; remove search and filter chips from the top; subtitle "N trasee în M liste"; add "Listă nouă" dashed tile. Guests: local lists without account (Colecții currently requires sign-in; consider local lists).

### G03 O listă (Weekend cu trenul)
File: `routes/list_detail_screen.dart`.
Status: Not reachable as guest (Colecții requires account). Code review: Different (list detail has rename/delete/public toggle strings).
- Canvas: round back + share + "…" buttons, title 28/800, owner avatar + "Grigore · 6 trasee · Publică", large trail cards (hero photo 150 px, difficulty chip top-left "Greu" red / "Mediu" green, bookmark round button, route mini-map inset bottom-right, title, "★ 4.7 · Bucegi · din gara Bușteni", 3 stats Lungime/Urcare/Timp). Note: the canvas board itself renders broken text (`??s.k`) in the headless render, so confirm against the .dc.html before building.
- Fix: use `TrailCard` variant with photo hero + inset route preview (exists: `track_inset_painter.dart`), difficulty chip in `dangerBg`/`mint`, stats row.

### G04 Turele mele (live)
Files: `routes/saved_screen.dart` (Ale mele), `routes/journal_screen.dart`. Shots `G04TureleMele_app.png`... actually named `G04TureleMele_app_jurnal.png` and `G02Salvate_app.png` (Ale mele).
Status: Different.
- Canvas: segmented "Săptămână | Lună | An" (An active forest), three big stats "186 km distanță / ↑ 9 840 m urcare / 62 h pe munte", card "Kilometri pe lună · 14 ture în 2026" with 12 bars + top value label "34", card "Vârfurile mele / Vezi lista" with Romania outline, "11 vârfuri urcate / Moldoveanu cel mai sus, 2544 m", list of tours with date on the right.
- App: "Turele mele" row opens Salvate > Ale mele (empty state "Turele înregistrate, desenate sau importate apar aici."). Separate "Jurnalul meu" (guest: "Încă n-ai nicio tură. Pornește una din Explorează.") has cards: today stats, km by year (`journal_km_year`), peaks, massifs checklist, map of tracks.
- Fix: make "Turele mele" open a new `MyToursScreen` (G04 layout) fed by local recordings (works as guest); merge Jurnal into it (peaks card, map, massifs) and delete the separate row. Add period segmented control; bars per month with the top bar value label; tour rows "Vf. Ciucaș din Cheia / 13,2 km · ↑ 780 m · 5 h 05 / 16 nov".

### G05 Hărți fără net (live)
Files: `routes/settings_offline_regions_screen.dart`, `components/me/offline_download_progress_banner.dart`. Shot `G05HartiFaraNet_app.png`.
Status: Different. Download not attempted (catalog failed).
- Live defect: as guest the screen shows an illustration "Ceva nu a mers bine" and a raw exception: `RegionCatalogException: failed to fetch region catalog (cause: DioException [bad response]: … status code of 401 …)` in English with a developer URL. Fix: map `RegionCatalogException`/401 to l10n "Nu pot încărca lista de hărți acum. Încearcă din nou când ai semnal." with a retry button; never show `error.toString()`; make the catalog endpoint public for guests (401 is a server/auth bug for guests).
- Canvas: round back + centred title "Hărți fără net", storage card ("412 MB din 64 GB · 26 GB liberi", stacked bar, legend ● hiiko ● Alte aplicații), section "Pe telefon" with rows (map thumbnail, name, "120 MB · actualizat acum 3 zile", "…" menu; downloading row with progress bar "Se descarcă · 64% · 205 din 320 MB" + X), row "Actualizări automate / Doar pe Wi-Fi", section "Sugerate pentru tine" (photo thumbnails, "38 MB · ai 2 trasee salvate aici", download circle), sticky forest button "+ Descarcă alt masiv".
- App: search field "Caută regiuni" at top next to bare back arrow; sections (`offlineAutoUpdateTitle` etc.), regions list, DEM tile, delete confirm. Fix: restructure to canvas layout; storage card uses `offline_storage_summary` + stacked bar; suggested massifs from saved trails; sticky bottom CTA.

### G06 Setări (live)
File: `routes/settings_screen.dart`. Shot `G06Setari_app.png`.
Status: Different.
- Canvas (copy from board texts): single white card per group; group labels "Cont" (Profil → name; Email → Confirmat), "Pe munte" (Unități → km și m; Hartă implicită → Topo; Alerte pe traseu → Pornite), "Siguranță" (Contact de urgență → Mama, Andrei; SOS: ce se trimite → Locația, ora), "Confidențialitate" (Cine îmi vede turele → Prietenii), "Ajutor" (Întrebări), then red "Ieși din cont" and grey "hiiko 2.0 (210)". Rows have no leading icons; value on the right in grey; chevron.
- App: groups "Cont" (Contul meu, Confidențialitate), "Hartă și aplicație" (Hărți offline, Urcări pe traseu, Categorii, Limbă și Unități de măsură, Notificări, Aspect), "Despre", then outlined forest button "Deconectare" (shown even for a guest). Every row has a mint 44 px circle with a solid FontAwesome icon (lock, mountain, layers, globe, bell, palette, info) — old-app leftover. No values, no Siguranță group, no version line seen.
- Fix: regroup as canvas (new strings "Pe munte", "Siguranță", "Ajutor", "Ieși din cont"), remove leading icon circles, add trailing value text, move Hărți offline to Eu, "Ieși din cont" as red text button (hidden for guests), add version line `hiiko {version} ({build})`, add "SOS: ce se trimite" row.

### G07 Contact de urgență (live)
File: `routes/emergency_contact_screen.dart`. Shot `G07ContactUrgenta_app.png`.
Status: Different.
- Canvas: description "Când apeși SOS, îți pregătim un SMS cu locul tău către ei. Îl trimiți tu, dintr-o apăsare.", list of contacts (drag handle, avatar initial, "Mama [principal]", "0722 *** 418", chevron), "+ Adaugă un contact" outlined circle, section "Ce primesc" with an SMS bubble preview ("Grigore a apăsat SOS pe munte. Coordonate: 45.4053, 25.4621. Hartă: hiiko.ro/s/x7k2 / Voia să se întoarcă până la 18:00."), toggle "Trimite și ora la care plănuiesc să mă întorc / O luăm din tura pe care ai pornit-o."
- App: form with 3 text fields (name, phone, relation), consent checkbox "Sunt de acord ca aceste informații să fie păstrate — le vezi tu și le poți arăta salvatorilor.", optional medical info text area, big forest "Salvează", info box "Datele sunt salvate pe telefon…". One contact only; no preview; no toggle; centred title with bare arrow; fields have heavy grey borders.
- Fix: multi-contact list (primary first, reorderable), "Adaugă un contact" opens a small sheet (name, phone), preview bubble built from `sos_step_sms_body_coords`, toggle for return time; move consent + medical info into "Informații medicale (opțional)" sub-page. Header copy as canvas.

### G08 Baterie mică (code-only)
File: `routes/low_battery_screen.dart` (full page; `lowBatteryScreen`), `nav_*` battery saver banner.
Status: Different.
- Canvas: bottom sheet over the map (map + SOS button visible), red-tint 52 px battery icon well, "Baterie 18%" 24/800, "Ține cam 1 h 20. Până la cabană mai ai 1 h 50.", sage card with 3 savings rows each with a "+20 min / +45 min / +15 min" gain (Ecran mai întunecat, GPS la 30 s, Oprim pozele în fundal), mint info "SOS și locația rămân pornite. Cu toate trei, ține cam 2 h 40.", forest CTA "Pornește modul economic", text link "Nu acum".
- App: separate screen "Baterie mică" with subtitle "Sugestii ca să-ți ajungă bateria până jos:" and three tip cards (brightness, offline map, share location) with `statusWarning` amber icon, actions "Hărți fără net" and "Trimite locația". No percentage, no time estimates, no economy-mode action.
- Fix: bottom sheet triggered at ≤20% with live battery %, estimated hours left (use `power` service), the three savings rows with gains and per-row toggles, CTA applying all three (dim 20%, GPS 30 s, pause photo upload) and confirming. Replace amber with `#B62F24` for icon on `#F8E5E2` well.

### G09 Descărcare în fundal (code-only)
Files: `components/me/offline_download_progress_banner.dart`, `services/massif_offline_pack_service.dart`, `settings_offline_regions_screen.dart`.
Status: Different.
- Canvas: header with round back + "Hărți fără net", wifi caption "Actualizare automată: doar pe Wi-Fi · ultima verificare azi, 08:12", card for the running download (thumb, "Bucegi", "182 MB · 64%", progress bar, "Continuă și dacă ieși din aplicație.", sage button "⏸ Pune pe pauză"), card for the paused one ("Piatra Craiului", "Oprită: nu mai ai semnal", partial bar, toggle "Reia când am semnal"), done row ("Făgăraș · gata · actualizată azi" + green check), sticky "+ Descarcă alt masiv".
- App: a small banner on Eu (`OfflineDownloadProgressBanner`): `download_for_offline_outlined` icon, "Se descarcă {massif} · {percent}%", hint "Continuă în fundal chiar dacă schimbi ecranul.", close X (cancel). No pause, no auto-resume toggle, no "Oprită: nu mai ai semnal" state.
- Fix: replace by full download cards as G05 canvas, add pause/resume + "Reia când am semnal" (persist flag in `ResumableArchiveDownloader`), show offline state text.

### G10 Creează (live)
File: `components/base/plus_menu_sheet.dart`. Shot `G10Creeaza_app.png`.
Status: Different.
- Canvas: a full page: round "G" avatar + "Eu", card with 3 shortcuts (Salvate 12 trasee · 2 liste, Turele mele 14 ture · 186 km, Hărți fără net 3 masive · 412 MB), H2 "Creează", big cards "Desenează un traseu / Pui puncte pe hartă, noi legăm potecile." (map thumbnail), "Importă un fișier GPX / Din Strava, Garmin sau un fișier primit." (icon tile), small row "Pornește o înregistrare liberă / Mergi pe unde vrei, noi notăm drumul." (red dot), footnote "Ce creezi găsești apoi în Salvate."
- App: bottom sheet "Ce vrei să faci?" with 4 rows: "Înregistrează o tură / Pornește acum, fără traseu ales" (red dot), "Desenează un traseu / Alegi punctele pe hartă", "Mergi cu prietenii / Creezi un grup sau intri cu un cod", "Adaugă un fișier / GPX, KML sau FIT de pe telefon". Copy differs ("Înregistrează o tură" vs "Pornește o înregistrare liberă", "Adaugă un fișier" vs "Importă un fișier GPX"), order differs (record first vs last), group row not in canvas.
- Fix: keep sheet (acceptable) but reorder: Desenează, Importă GPX, Înregistrare liberă, copy as canvas, add footnote; move "Mergi cu prietenii" to Eu > Grupul meu. Or build canvas page as the Eu "Creează" entry.

### G11 Mai mult (live)
Files: `routes/packing_list_screen.dart`, `routes/journal_screen.dart` (map), `compare_activities_screen.dart`. Shot `G11ExtraEu_app_bagaj.png`.
Status: Different.
- Canvas: single page "Mai mult" with 3 cards: "Listă de bagaj" (checkbox list with progress "5 din 12"), "Harta turelor tale" (Romania silhouette with density dots, "Cele mai multe în Bucegi · 9 ture", lock "Rămâne doar pe telefonul tău."), "Compară două ture" (two bars with durations, "-45 min mai repede a doua oară").
- App: three separate entries ("Ce iau cu mine" page with chips Anotimp / Cât stai / Cât de sus and ~7 checkbox rows in a plain list; "Harta mea de drumeți" pill; compare screen). "Ce iau cu mine" is a form of chip groups (mint selected with check, white unselected) plus 20+ checkbox rows with Material square checkboxes, no progress bar, no "5 din 12". The page title "Ce iau cu mine" is centred with a bare arrow.
- Fix: new `MoreScreen` with the three summary cards linking to details; packing checklist shows a forest progress bar and "N din M", checkboxes rounded 8 px forest when checked; chips move to a "Personalizează" sheet.

---

## Ranked fix list (most visible first)

1. **Eu screen (AppEu/G0) is a different layout**: header, "Hărți fără net" card, Salvate/Turele mele photo tiles, Grupul meu / Contact de urgență list (spec above). Remove year card, massif grid, month strip and the 8-row list.
2. **G05 shows a raw English exception (401 RegionCatalogException) for guests**; replace with Romanian message + retry; fix catalog endpoint for guests; then restructure to canvas layout.
3. **SOS screens (E1-E4) all differ**: red-background send screen vs white card layout; countdown copy and button order; no timeline, no mini map, no Fluier; incoming alert is a full-screen red page instead of a bottom sheet over the map.
4. **Bottom nav pill**: canvas is text-only with a white active pill; app has icons and a teal active pill (affects all screens).
5. **Settings (G06)**: regroup (Cont / Pe munte / Siguranță / Confidențialitate / Ajutor), remove FontAwesome icon circles, add values, red "Ieși din cont", version line, hide Deconectare for guests.
6. **Salvate (G02/G03)**: lists-with-thumbnails layout, default to lists, drop search and filter chips from the top; local lists for guests.
7. **Reels (AppReels)**: third tab "Recente", white "Vezi traseul" pill, rail with heart + "Trimite" only, real empty state; comments sheet (E06) should show post comments with per-comment likes and composer.
8. **Alert cards H01/H05**: grey advice box, equal sage buttons (H01); forest + white buttons, white icon tile, new body copy (H05); blue freezing chip to white/red.
9. **H02 report sheet**: copy ("Ce ai văzut?"), tile order (Câini de stână third, Animale sixth), note row, always-on "Trimite".
10. **Notifications gate sheet is hidden behind the nav bar** (E07 live), and group labels "Azi / Săptămâna asta".
11. **G07 contact**: multi-contact list + SMS preview bubble + return-time toggle instead of the form.
12. **G08 battery**: bottom sheet with % and +min gains and "Pornește modul economic"; **G09** full download cards with pause and "Reia când am semnal".
13. **G04 Turele mele**: new stats screen (period segment, big stats, km per month, peaks) instead of Salvate > Ale mele; merge with Jurnal.
14. **G10 Creează**: reorder and rename the sheet rows, add footnote; **G11** "Mai mult" page with 3 cards.
15. **H04**: standalone "Acum pe traseu" screen with big number and hour chart; rename "Puncte pe traseu" to "Puncte utile".
16. **H06**: lock-screen notification body with advice + iOS Live Activity (needs a new Xcode target).
17. **E13** (Unde prinzi semnal) missing entirely; **E14** QR page and code format; **E01/E02** group sheet details (battery/signal row, "Cheamă grupul", recipient and duration pickers); **E12** custom moderation rows with "Ascunde postarea" and "Anulează".
18. **E05/G01/G03/AppVeziTraseul**: add stat cards, year card, hero trail cards, difficulty stat and Save button; swap FontAwesome icons for the outline set across profile and settings.
