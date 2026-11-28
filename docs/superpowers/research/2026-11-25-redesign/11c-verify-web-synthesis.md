# 11c — Verification of 10-website-research.md and 00-synthesis.md

Verifier: Claude (report-only). Date: 2026-11-26. Owner decisions applied: (a) the website "De ce?" section = why use THIS app (SOS and safety functions), not health benefits of hiking; (b) the name is `hiiko` (lowercase).

## Verdict

- 10 is solid on benchmarks, IA, SEO and SvelteKit technical notes, and its web code claims are accurate. But its "De ce?" section (§2) is the wrong content: 6 of 8 cards are health science, and the SOS/safety inventory, risk mapping and competitor safety comparison are missing. I did the gap-fill below.
- The Salvamont headline figures are correct (7,247 actions, 8,025 people saved). Three secondary figures in 10 differ from the official infographic (details in section 3).
- 00 is well built, but decisions 1, 2, 9 (the De ce? part) and 10, its Wave R5 and R6 file lists, and open questions 1, 2, 9, 10 are obsolete. Details in section 6.

---

## 1. Coverage of R7 and R8

| Step | Status | Notes |
|---|---|---|
| R7.1 Benchmark 10 sites | Covered (Lighthouse partial) | All 10 sites with hero, structure, app showcase, social proof, CTA. PageSpeed API returned 429, and 10 says so instead of inventing scores (honest). HTML-size and timing numbers are from its own GETs. Not re-verified by me. |
| R7.2a SOS/safety feature inventory from code (path:line, shipped/planned, offline) | **Missing** | No inventory. Card 7 cites mostly web files (`salvamont_ro.json`, `sos_modal_and_banner.svelte`) for BLE SOS, which exists only in the mobile app. Card 8 cites the `map/+page.svelte:10-22` and `trail/.../+page.svelte:12-28` import blocks as proof of "Grup Live", which is weak evidence. |
| R7.2b Map each feature to a Romanian-mountain risk with sources | **Partial** | Only Card 6 (Salvamont stats). Its cause claim "cele mai multe cauzate de echipament necorespunzător, rătăcire pe ceață sau întuneric" is not in either official 2025 report. The cited Agerpres 2026 page lists no causes. Agerpres 2022 says 80% of cases in one county (Harghita) were tourists without proper equipment, which is local, not national. |
| R7.2c Competitor safety comparison | **Missing** | Only a one-line "Strava Beacon → Grup Live + SOS" in §1.2. No AllTrails Lifeline, Garmin inReach, Apple/Pixel satellite, Salvamont app, or Apel 112 comparison. |
| R7.2d 6–8 SOS-focused "De ce?" cards | **Missing** | 6 health cards (mental health, heart, sleep, social, kids' eyes) plus 2 app cards (7, 8). The section H2 "Muntele îți face bine…" and the eyebrow "DE CE PE MUNTE?" ask why hike, not why use the app. |
| R7.3 Site map | Covered | Confirms and extends 03 (massifs, cu trenul, cabane, ghid, /siguranta). Footer item "De ce pe munte?" should go. |
| R7.4 SEO | Covered (partial on volumes) | Demand tiers instead of estimated volumes. Honest, since no free tool was used. |
| R7.5 Technical notes | Covered | Route groups, images, reduced motion, JSON-LD (6 schemas). |
| R8.1 Ten decisions | Covered | 10 decisions with recommendation and alternative. Now partly obsolete. |
| R8.2 Prioritised feature list | Covered | 14 items, impact/effort. |
| R8.3 Waves R1–R6 with files | Covered | Roadmap, not code. |
| R8.4 ≤10 open questions in Romanian | Covered | Exactly 10. Q1, Q2, Q9, Q10 are obsolete or need rewording. |

---

## 2. "De ce?" check: 10 is health-focused, so gap-fill follows

Answer: **health-focused.** I did the gap-fill. Evidence base: app code on `feat/accounts` (working tree), the five plans, the official Salvamont reports and live web checks.

### 2.1 SOS / safety feature inventory (from code)

"Shipped" means the code exists and is wired in `app/lib` on the current branch. Some files are still uncommitted (`services/sos/*`, `services/ble/*`, `incoming_sos_bus.dart`, `sos_passive_listen.dart` show as modified or untracked in git status). Plan checkboxes are all unticked even for built features, so I judged by code presence, not by the plans. I did not run the app, so "shipped" means present in code, not field-tested.

| # | Feature (one plain sentence) | Works without signal? | Status | Evidence |
|---|---|---|---|---|
| 1 | SOS dialog: pick why (lost / injured / can't go on / other), optional note, send. Also "Sună 112" from the same screen. | Dialog and coordinates yes. Server delivery needs data. | Shipped | `components/navigation/sos_banner_and_dialog.dart:168` (SosTriggerDialog), `:478` (call 112), `models/live/trail_live_models.dart:484` (SosReason) |
| 2 | Coordinates ready to read or send: decimal, DMS, UTM/MGRS, Plus Code, nearest named landmark + altitude, copy button, and prefilled SMS buttons ("SMS Coordonate", "SMS 113"). | Yes, fully offline | Shipped | `util/emergency/rescue_coordinates.dart:121,226,274,293-363`, `components/navigation/rescue_coordinates_and_signal_card.dart:330,352`, `sos_banner_and_dialog.dart:667` (SosActiveCoordsBlock) |
| 3 | Coordinates and Salvamont numbers stay on screen after SOS is sent (owner request, Wave E2). | Yes | Shipped | `components/navigation/my_sos_overlay.dart:14,143,256`, `sos_banner_and_dialog.dart:991` |
| 4 | SOS hops phone to phone over Bluetooth until it reaches someone with signal (multi-hop mesh, store-and-forward, hop/TTL header, dedup). Victim's banner shows "SOS fără semnal · trimis prin Bluetooth" and "Preluat prin Bluetooth de N drumeți". | **Yes. This is the no-signal feature.** Limit: needs other phones with the app nearby; nothing reaches Salvamont until some relay has data. | Shipped | `services/sos/sos_sender.dart:12-17,516` (`bluetoothOnly` outcome), `services/ble/ble_mesh_engine.dart:119`, `services/ble/ble_mesh_protocol.dart:66-69,561`, `services/sos/sos_ble_broadcaster.dart:12`, `sos_banner_and_dialog.dart:1132,1194` (l10n keys `sos_banner_ble_acks`) |
| 5 | Relay "mule" uploads other hikers' relayed SOS packets once they get signal. Anti-spoof: only the victim can cancel (claim hash). | Phone-to-phone yes. Upload needs data. | Shipped | `services/sos/sos_relay_flush.dart:33-41`, `services/ble/sos_crypto_and_outbox.dart:77-98`, `db/routes/trail_live_sos_relay.go` |
| 6 | Nearby hikers get a full-screen alert ("Ajutor solicitat în apropiere", "Vin să ajut"), with an offline rescue route on the map. Server fan-out radius 5 km. | BLE path yes. Server path needs data. | Shipped | `services/sos/incoming_sos_bus.dart:187,331`, `components/navigation/sos_banner_and_dialog.dart:1302`, `db/services/live/trail_live_hub.go:18` (`LiveRadiusMeters = 5000`) |
| 7 | App listens passively for nearby SOS in the foreground without extra permission. | Yes | Shipped | `services/sos/sos_passive_listen.dart:5-9`, `main.dart:529` |
| 8 | "Unde prinzi semnal": offline radio line-of-sight model against 2,251 cell towers and the terrain, suggests the nearest spot (50–400 m, slope-limited) where 112 should work. | **Yes, fully offline** | Shipped | `util/emergency/gsm_viewshed.dart:9-15,240`, `components/navigation/sos_signal_card.dart:28-45`, `web/static/data/romania_emergency_112.json` (2,251 towers) |
| 9 | Nearest Salvamont: 42 services, 108 points (73 bases, 17 posts, 17 refuges, 1 dispatch HQ), phone resolved by county/local plus 0-SALVAMONT (0725 826 668) and 112, map layer. | Yes, bundled dataset | Shipped | `util/emergency/salvamont_resolver.dart`, `components/map/salvamont_map_layer.dart:18`, `routes/map_screen.dart:975`, `app/assets/data/salvamont_ro.json` |
| 10 | "Ai ieșit de pe traseu" alert after 30 s off-trail (snooze 15 min), then "E totul bine?" check-in after 10 min / 500 m. Tighter after sunset or battery < 20% (15 s, 5 min / 250 m). | Yes (GPS + downloaded trail) | Shipped | `util/navigation/off_trail_alert_gate.dart:1-16`, `services/navigation/nav_track_progress_controller.dart:332`, `util/navigation/voice_cue_planner.dart:150`, `services/nav_alert_notification_service.dart:8-17` |
| 11 | Wrong-direction detection and "Pe unde ai venit" walk-back along your own breadcrumb. | Yes | Shipped | `util/navigation/wrong_direction_detector.dart:27-30`, `util/navigation/backtrack_route.dart:8-10,61`, `nav_track_progress_controller.dart:1521` |
| 12 | Grup Live: share a code, see members on the map, grey when not heard from, last-seen. Alerts if someone is ≥ 1 km behind for ≥ 2 min or goes off-trail. Offline BLE group mode exists. | Server group needs data. **Offline BLE group: yes** | Shipped | `components/navigation/group_sheet.dart:44,87`, `provider/group_session_provider.dart:135-167` (`isOfflineBleGroup`), `util/live/group_alert_watcher.dart:48-52`, `services/navigation/nav_live_sync_controller.dart:111`, `services/ble/ble_mesh_protocol.dart:334` (group position packet) |
| 13 | Offline massif packs (32 massifs) downloaded before the hike: maps, trails. | Yes after download | Shipped | `services/massif_offline_pack_service.dart:39,395`, `routes/settings_offline_regions_screen.dart:1352`, `app/assets/data/ro_massifs_v1.json` (32 entries) |
| 14 | Battery tip in SOS: "Mod Avion, păstrează Bluetooth și GPS". | Yes | Shipped | `sos_banner_and_dialog.dart:1274`, `components/navigation/airplane_battery_tip_banner.dart:11`, `routes/navigation_screen.dart:5154` |
| 15 | Hazard reports from other hikers (bear, shepherd dogs, snow, ice/mud, fallen trees, springs) with "hazard ahead" notification; photo EXIF check marks a report as verified. | **No** (needs data for new reports) | Shipped | `components/navigation/waze_report_sheet.dart:47-61,107`, `waze_nearby_prompt.dart:36`, `routes/navigation_screen.dart:2115`, `util/live/exif_photo_verifier.dart:73`, `util/live/trail_conditions.dart:22` |
| 16 | Ridge wind and weather along the route (Open-Meteo, 6 h cache, offline fallback to sun times). | Partly (cached forecast; sunset math offline) | Shipped (planning screen) | `services/route_weather_timeline_service.dart:258-261`, `components/trail/trail_environment_section.dart:173-178`, `components/trail/route_weather_strip.dart:196` |
| 17 | Sunset/darkness safety score at planning time (daylight / ridge shade / twilight / night). | Yes (math) | Shipped for the trip planner only; **no live "it will be dark before you finish" alert in navigation** | `util/navigation/ridge_sunset_calculator.dart:12-17`, `util/route/trip_assistant_scorer.dart:308-351` |
| 18 | Avalanche-slope colouring and solar-shadow scrubber (terrain layers, behind a setting). | Yes (DEM) | Shipped as a map layer. It is slope colouring, **not an avalanche forecast**; do not market it as one. | `util/navigation/terrain_raster_renderer.dart:75,107`, `components/navigation/nav_solar_overlays.dart:74`, `components/map/map_layers_sheet.dart:41,95` |
| 19 | Web: SOS modal with nearest Salvamont base, offline Salvamont dataset. | Dataset yes, sending needs data | Shipped (web) | `web/src/lib/components/navigation/sos_modal_and_banner.svelte`, `web/src/lib/emergency/salvamont_resolver.ts` |
| P1 | Valley-darkness and technical-footwear safety gate; calm 2-row SOS sheet (00 rank 6) | n/a | **Planned**, not in code | 00-synthesis rank 6 |
| P2 | Group "last seen" breadcrumb with SMS fallback (00 rank 10) | n/a | **Planned**: no SMS fallback in code (`grep sms` finds only the SOS prefilled-SMS link) | 00-synthesis rank 10 |
| P3 | Satellite messaging | n/a | Not in code, not planned in the reviewed plans | grep `app/lib` |
| P4 | Live "overdue" alert to a trusted contact when you do not return (what AllTrails Lifeline offers) | n/a | **Not in code** (the "E totul bine?" check-in is local to the phone) | grep `app/lib` |

### 2.2 Salvamont / 112 risk numbers I can stand behind

All from the official 2025 report (infographic https://www.salvamontromania.ro/upload/raport-activitate-2025.pdf and extended https://www.salvamontromania.ro/upload/raport-activitate-extins-2025.pdf):

- 7,247 rescue actions, 8,025 people saved (+738 / +463 vs 2024).
- 14,942 calls to the national dispatch, of which 6,018 reported mountain accidents (directly or via 112) and 8,547 asked for information.
- 162 cases evacuated by SMURD-IGAV helicopters.
- 5,048 winter actions: 3,910 on ski domains and 1,138 elsewhere in the mountains. 2,199 summer actions (extended report). Note the infographic splits these as 2,117 summer + 82 outside the mountain zone.
- National operational staffing "doar 18,75% din necesar" (extended report, p.3). This is the best argument for "help from people near you".
- No official cause split (lost, injured, dark, weather) is published in these two documents. Do not print "% rătăciți" or "% din cauza echipamentului" nationally.

### 2.3 Competitor safety comparison (verified by search 2026-11-26)

| Product | What it does for safety | Needs signal? | Cost | Gap vs this app |
|---|---|---|---|---|
| Strava Beacon | Shares your live location with up to 3 contacts by text link, updates about every 15 s. Free on the phone app, paid for Apple Watch and bike computers. https://www.androidauthority.com/strava-beacon-location-sharing-2741621/ | Yes (cell data; not in airplane mode) | Free on phone | No SOS, no coordinates formats, no Salvamont, no offline relay |
| AllTrails Lifeline | Shares planned route and live location with up to 5 contacts, alerts them if you are overdue. Plus-tier. Reviews say live location needs a data connection; contacts see the last known point after you lose coverage. https://www.digitaltrends.com/outdoors/alltrails-live-tracking-lifeline/ | Yes for live sharing (offline maps work on Plus) | AllTrails+ (paid) | We have no "overdue" alert to a contact (P4). We beat it on Salvamont numbers, 112 coordinates, BLE relay, signal finder |
| Garmin inReach | Two-way satellite messaging and SOS to a 24/7 response centre. Plans from about USD 7.99/month, USD 39.99 activation, plus the device. https://www.garmin.com/en-US/p/837461/ | **No, works anywhere** | Device (~USD 450 for Mini 3) + monthly plan | Only product here that works with zero ground signal and zero other users. We are free and need no device, but a Bluetooth SOS needs another phone nearby |
| Apple Emergency SOS via satellite | iPhone 14+ texts emergency services by satellite. Romania is not on the Apple support country lists I found (third-party guide lists only Andorra and Iceland as extra); not confirmed by Apple directly, so check before printing. https://support.apple.com/en-us/101573 | No (works without cell) | Free with device | If Romania is unsupported, iPhone users in RO have no satellite option |
| Google Pixel Satellite SOS | Dial 112, dialler offers satellite when there is no network. Pixel 9 and later (not 9a). Google's page lists Romania. https://support.google.com/pixelphone/answer/15254448?hl=en | No | Free with device | Only on recent Pixels. Most Romanian hikers do not have one |
| Apel 112 (STS, official) | Sends your location to the 112 system in AML format, also lets you request Salvamont among other services. Free; needs mobile data and GPS (location can still be given during the voice call without data). https://www.digi24.ro/stiri/actualitate/sts-a-lansat-aplicatia-apel-112-care-transmite-coordonatele-gps-la-initierea-apelului-de-urgenta-1082756 and https://gazarul.ro/2025/12/16/salvamontistii-indeamna-iubitorii-de-drumetii-sa-descarce-noua-aplicatie-apel-112-pentru-o-mai-buna-localizare-si-interventie/ | Yes | Free | This is the real competitor for "location to 112". We should not claim to replace it; we add offline coordinates, signal finder, BLE relay and local Salvamont numbers |
| Salvamont-Vodafone app | SOS with GPS, altitude, battery to the national dispatch; warnings; refuge numbers. https://www.salvamontromania.ro/aplicatia-salvamont.php (page exists) | Yes (data/SMS) | Free | Not a navigation app; no offline relay |
| komoot / Gaia GPS | No SOS or group safety in the sources already used by 01 (not re-checked by me) | n/a | n/a | n/a |

What this app does that the others do not (all shipped, see 2.1): read-aloud coordinates in 5 formats (#2), phone-to-phone Bluetooth SOS relay (#4), offline signal finder (#8), local Salvamont resolver (#9), off-trail check-in (#10), offline BLE group (#12).

What we must NOT claim: satellite messaging, guaranteed delivery without any other phone nearby, avalanche forecasting, live "overdue" alerts to contacts, a replacement for 112.

### 2.4 De ce? — SOS cards (gap-fill)

Section eyebrow: `DE CE APLICAȚIA`. H2: `Ca să nu te lase telefonul tocmai când ai nevoie.` Subhead: `Funcții de siguranță care merg și fără semnal. Pentru urgențe sună mereu 112.`
Layout: 8 cards (4×2 desktop, scroll-snap on mobile), each with one phone screenshot, a small `Merge fără semnal` badge where true, and an unobtrusive footnote with the source. Optional single closing line about hiking being good for you is allowed but not required.

Numbers shown are only the verified ones. "Screen" is what to photograph.

1. **Coordonatele tale, gata de citit la telefon**
   - Sentence: `Un ecran cu poziția ta în mai multe formate, altitudine și cel mai apropiat reper, plus SMS pregătit pentru 113.`
   - Risk: in 2025 Salvamont received 6,018 calls reporting mountain accidents, and rescuers must first learn where you are (source: Salvamont 2025 extended report, p.2).
   - Screen: SOS screen with coordinate block (`rescue_coordinates_and_signal_card.dart`, "Alte formate" open). Badge: merge fără semnal.
2. **Apeși o dată. Te aud cei din jur, chiar fără semnal**
   - Sentence: `Alerta sare din telefon în telefon prin Bluetooth până ajunge la cineva care are semnal.`
   - Risk: mountain rescue teams in Romania have only 18.75% of the staff they need, so people nearby matter (Salvamont 2025 extended report, p.4). Honest note under the card: `Funcționează dacă e în apropiere alt telefon cu aplicația.`
   - Screen: active SOS banner "SOS fără semnal · trimis prin Bluetooth" with "Preluat de 2 drumeți". Badge: merge fără semnal.
3. **Îți arătăm unde prinzi semnal pentru 112**
   - Sentence: `Aplicația ține minte unde sunt releele și îți spune în ce direcție să mergi sau să urci câțiva metri.`
   - Risk: the app ships 2,251 mapped cell towers; the dispatch received 14,942 calls in 2025 and every one needs a phone that connects (own dataset + Salvamont 2025).
   - Screen: "Unde prinzi semnal" card with "Urcă 120 m spre NE" and the "Du-mă acolo" button. Badge: merge fără semnal.
4. **Salvamontul potrivit, un tap distanță**
   - Sentence: `Vezi baza sau refugiul cel mai apropiat și suni echipa din zona ta, nu un număr general.`
   - Risk: 42 Salvamont structures in 25 counties cover the country; the app carries 108 points and the national 0-SALVAMONT number (own dataset; official report p.1).
   - Screen: map with Salvamont layer plus the point sheet with the call buttons. Badge: merge fără semnal.
5. **Te anunțăm dacă ieși de pe potecă**
   - Sentence: `Dacă te abați mai mult de câteva zeci de secunde, primești o alertă și apoi întrebarea „E totul bine?”.`
   - Risk: 1,138 winter actions in 2025 took place in the mountains outside ski areas (Salvamont 2025). No official national figure for "lost" is published, so do not print one.
   - Screen: off-trail sheet with "Pe unde ai venit" route back. Badge: merge fără semnal.
6. **Grupul tău, mereu pe hartă**
   - Sentence: `Vezi pe hartă unde e fiecare, cine a rămas în urmă și când l-ai văzut ultima dată, inclusiv prin Bluetooth.`
   - Risk: separations in a group; no official statistic, so use no number. Show the "≥ 1 km în urmă 2 minute" alert as the concrete behaviour.
   - Screen: group sheet with coloured members, one grey (not heard for N min). Badge: Bluetooth merge fără semnal; sharing over the internet needs data.
7. **Harta e deja în telefon când pleci**
   - Sentence: `Descarci masivul acasă și harta, traseul și poziția ta merg fără internet.`
   - Risk: of the 14,942 calls to the Salvamont dispatch in 2025, 8,547 only asked for information about the mountain zone (Salvamont 2025 extended report, p.2). Good planning removes many of them.
   - Screen: offline massif list with the size and "Descărcat". Badge: merge fără semnal.
8. **Aflii de pericole înainte să ajungi**
   - Sentence: `Alți drumeți semnalează urși, câini de stână, zăpadă sau noroi; vezi vântul pe creastă înainte de plecare.`
   - Risk: 162 helicopter evacuations in 2025 (Salvamont 2025). No official bear or sheepdog statistic was found; say "semnalări de la drumeți", never "pericol statistic".
   - Screen: "Pericol în față" notification and the trail environment strip with ridge wind. Badge: rapoartele noi au nevoie de semnal.

Tone check: no fear-mongering. Headlines are plain and friendly; the only alarming numbers are in the small print.

---

## 3. Salvamont figures

Source read and rendered locally from the official PDFs.

| Claim in 10 / 00 / 01 | Official figure | Verdict |
|---|---|---|
| 7,247 interventions in 2025 | 7,247 "acțiuni de salvare" | Correct |
| 8,025 people rescued | 8,025 persoane salvate | Correct |
| "+11.3%" | 738 / 6,509 = 11.3% for actions. People: +463 on 7,562 = +6.1% | Correct for interventions only. 00 writes "8,025 people … across 7,247 interventions (+11.3% YoY)", which reads as if people grew 11.3%. Reword. |
| +738 and +463 vs 2024 | Both printed in the extended 2025 report | Correct |
| 2024 baseline 6,509 actions / 7,562 people | Same in 2024 infographic | Correct. The "104 decese" in 10 is the 104 cases handed to forensic medicine, not necessarily all deaths. |
| 5,048 winter (3,910 ski + 1,138 other) | Same | Correct |
| Summer 2,199 | Extended report: 2,199. Infographic: 2,117 summer plus 82 outside the mountain zone (2,117 + 82 = 2,199) | The two official documents group it differently. Use 2,199 only with the extended report as source, and not as "summer hiking rescues" (01 wording). |
| 162 helicopter cases | 162 | Correct |
| 94 forensic cases | Extended report 94; infographic 97 | Official documents disagree. Avoid printing. |
| 14,942 calls, 6,018 accidents | Same | Correct |
| "under 18.75% of required staffing" (01) | "18,75% din necesar", extended report | Correct |
| Causes "echipament necorespunzător, rătăcire pe ceață sau întuneric, subestimarea traseului" attributed to Salvamont (10 card 6, 01 §4.2) | Not in either 2025 document. Agerpres 2022 gives only a county-level 80% equipment figure. Agerpres 2026 lists recommendations, not causes | **Unsupported as a national statement.** Remove or say "recomandări Salvamont". |

URLs that resolve: infographic 2025 (HTTP 200, 1 page, image only so text extraction fails; WebFetch also cannot read it), infographic 2024 (200), extended 2025 (200), extended 2024 (200; confirms 01's "2,029 deep-mountain" figure). Press: Digi24 and G4Media 2026 confirm 7,247 / 8,025 / 162.

---

## 4. External URL sampling (32 checked)

"Supports" = the page content supports the claim in the report. Some pages block automated fetches (403), which says nothing about whether the claim is true.

| # | URL | Result |
|---|---|---|
| 1 | alltrails.com/press/alltrails-community-reaches-100-million-members | Exists, supports "100M" (page dated Aug 2026). curl gets 403 but WebFetch read it. |
| 2 | business.strava.com/why-strava/audience | Exists but says **200 million users in 185 countries**, not "195M+". 10 and Benchmark row 3 are stale. |
| 3 | who.int …social-connection… | Exists, supports 1 in 6 and 871,000 deaths. |
| 4 | digi24 Salvamont 2025 bilanț | Exists, supports 7,247 / 8,025 / 162. |
| 5 | g4media Salvamont 2025 | Exists, supports. |
| 6 | libertatea 2024 deaths | Exists (HTTP 200); content not read (tool blocked), claim "100+ deaths" not verified by me. |
| 7 | agerpres 2026 minivacanță 1 mai | Exists but gives no accident causes (equipment advice only). Does not support the "top causes" claim. |
| 8 | agerpres 2022 Harghita | Exists; says 80% of cases were tourists without proper equipment. County-level, 2022. |
| 9 | be.dsu.mai.gov.ro DSU 2024 report PDF | Exists (file larger than 10 MB, so not parsed). |
| 10 | dcrainmaker komoot paywall (Mar 2025) | Exists, supports. |
| 11–19 | PubMed 26124129, 26372583, 28162893, 37555441, 31197192, 23910656, 25596964, 20668659, 15333318 | All exist (eutils metadata); titles match the studies named. Numbers inside (e.g. 69%, 15% per 1,000 steps) were not re-verified. |
| 20 | pmc.ncbi.nlm.nih.gov/articles/PMC2910600/ | Exists (200). |
| 21 | support.alltrails.com …premium-membership (cited in 00) | 403 to bots; not verified. |
| 22 | support.komoot.com Navigation FAQ (cited in 00) | 403 to bots; not verified. |
| 23 | powder.com Strava FATMAP (00) | 403; not verified. |
| 24 | reddit r/GaiaGPS (00) | 403; not verified. |
| 25 | help.vanmoof.com S6 (10) | 403; not verified. |
| 26 | basicagency.com Patagonia case study (10) | Exists (200). |
| 27 | academic.oup.com eurjpc (10) | 403; PubMed record exists. |
| 28 | doi.org/10.1089/eco.2014.0027 (10) | 403; not verified. |
| 29 | mobbin.com/screens/fb378b19… (00) | 200 (likely login-gated); not verified. |
| 30 | developer.apple.com HIG app-icons (00) | Exists. |
| 31 | w3.org WCAG 2.1 (00) | Exists. |
| 32 | **flutter-maplibre.pages.dev/getting-started/android-views/** (00 decision 5) | **404. Broken link** in the very decision that justifies the Android glass strategy. |
| 33 | tmdn.org/tmview/ (00) | Exists. |

Not checked: the 10 benchmark site H1s/HTML sizes (hero quotes), the Mobbin section links, Munții Noștri/Carpati/Mapy snapshots. Treat them as "reported by 10, not independently verified". Mapy.com and Salvamont home do respond (200).

---

## 5. Web code claims

Verified against the working tree.

| Claim | Result |
|---|---|
| `web/src/routes/+page.server.ts:4-6` 307 redirect to /map | Correct (`redirect(307, "/map")`). |
| `web/src/hooks.server.ts:449-476` blocks on PocketBase `/search/token` | Correct as code. **Overstated as "every request"**: the call is made only when there is no cached `meilisearch_token` cookie and no cache hit (`:435-449`). Anonymous crawlers and first-time visitors never have one, so SEO impact stands. Failure returns 503 via `backendUnavailable` (`:133-138`, `:468-470`): correct. |
| `hooks.server.ts:610-613` `transformPageChunk` replaces `<html lang="en">` | Correct; `resolvedLocale` at `:598-601` correct. |
| `hooks.server.ts:640-645` `removeLinkFromHeaders` | Correct. |
| `hooks.server.ts:57-80` `classifyFastPathRequest` | Correct (starts at `:57`). |
| `web/src/lib/models/trail.ts:59-63` `train_accessible`, `rail_station_*` | Correct. `:64` is_water_gorge and `:65` is_loop correct; `:29-36` distance/elevation/duration correct. |
| `web/src/lib/components/footer.svelte:31` `[CONTACT_EMAIL]` | Correct (mailto and visible text). |
| `web/src/routes/+page.svelte` is 297 lines; `:26` `marked` import; `:65-73` fetch `/md/about.md`; `:55-64` dynamic threlte import; `:226-237` diorama images; `:258-266` empty state | All correct. |
| Diorama PNGs 3.43 MB + 2.02 MB = 5.45 MB | Correct (3,431,908 + 2,019,313 bytes). |
| `web/src/routes/+layout.svelte:190-194,243-252` pathname checks, NavBar mounted unless navigate | Correct. |
| `web/src/css/app.css:1-3` FontAwesome imports | Correct. |
| `web/src/app.html:2` `<html lang="en">`, `:15` `color-scheme` light | Correct. |
| `web/vite.config.ts:18` enhancedImages, `:33` noExternal three; no `svelte.config.js` | Correct. |
| `web/package.json:21` enhanced-img, `:22` kit `^3.1.0`, `:84` qrcode | Correct. |
| `web/src/lib/components/base/meta_tags.svelte` 559 lines; `install/+page.svelte:60` passes only title | Correct. |
| Data counts: 32 massifs, 4,633 peaks, 42 services / 108 points, 2,251 towers | Correct. Detail: 108 points = 73 bases + 17 posts + 17 refuges + 1 HQ, so "108 baze/refugii" is loose. The "81 massifs" figure was not checked. `romania_emergency_112.json` also holds 4,708 peaks (a different file from the 4,633-peak list). |
| `app/.../massif_offline_pack_service.dart:39-76`, `trail_getting_there_card.dart:151-152`, `train_access_sheet.dart:67-70`, `trail_store.ts:844,859-860`, `trail_search_bar.svelte:475,652` | Correct. |
| Card 7 attributes SOS offline features to web files | Misleading: BLE SOS and signal finder are in the Flutter app only. |

No wrong path:line found in the web code claims. Their one inaccuracy is the "every request" wording.

---

## 6. 00-synthesis: obsolete decisions and contradictions

### 6.1 Obsolete because of the owner's choices

Name = `hiiko` (lowercase):
- Decision 1 (Urmea / Culmi / Urcăm, domains `urmea.*`, tagline "Pe urme bune") and open question 1. Replace with: confirm `hiiko`, then check domains (`hiiko.ro/.com/.app/.eu`), Play/App Store conflicts and TMview. 05 never checked `hiiko`, so those checks have not been done.
- Decision 2 (logo U2 "Urma de Urs / Peak Paw", U1 "Marcajul") and open question 2: both concepts are built on the Urmea/Ursu pun. A new brief for a lowercase wordmark is needed. The Titlecase `Fraunces` wordmark recommendation (wght 650, SOFT 60) conflicts with a lowercase name; open question 3 (font) should be re-asked for lowercase.
- Decision 10 and open question 10 (buy `urmea.*`, 301 `trasee.skillfy.ro` to `urmea.ro`).
- Wave R6 in full: file names `urmea-mark.svg`, `Urmea.icon`, "Point `urmea.ro` + `urmea.app`", and "to `Urmea` (or chosen backup)".
- Wave R5 file lists and JSON-LD in 10 use the placeholder "Trasee România" and `trasee.skillfy.ro`. This is fine until cutover, but all schema/OG names must come from one brand config.
- Executive Overview, feature rows and Wave R6 mention "Carpatch as an in-app badge": still possible, independent of the name.

"De ce?" = SOS and safety:
- Decision 9: "8 cited Romanian 'De ce?' cards" and Wave R5 deliverable "8 cited 'De ce?' cards with 2025 Salvamont stats" are wrong in content. Feature matrix rank 8 title ("Research-Backed 'De ce?'… 8 verified science/Salvamont cards") and its "Why it wins" text too. Content file `web/src/lib/content/why_cards.ts` and component `why_section.svelte` stay, the copy changes to section 2.4 above.
- 10 §3.1 footer column item "De ce pe munte?" and §3.2 row 2 (H2 "Muntele îți face bine…") are obsolete.
- Open question 9 mentions "Acasă cu 'De ce?'" which is still fine; keep it but update the description.
- Rank 6 (calm SOS sheet) and rank 10 (group last-seen) now carry website weight: the site promises what rank 6 and 10 plan, so cards must only claim what is shipped (section 2.1) until those land.

### 6.2 Contradictions with other reports and internal inconsistencies

1. 00 says 10 delivers "8 verified science/Salvamont 'De ce?' cards"; 10 actually has 6 science cards, 1 Salvamont card, and 1 mixed app card. And per the brief neither is the right content.
2. Salvamont causes: 00 and 10 imply a verified top-causes list; 01 §4.2 attributes it to "Salvamont Dispatch Analysis", but neither official 2025 document contains causes. 01's "2,199 summer hiking rescues" is the extended-report summer count; the infographic gives 2,117 plus 82 outside the mountain zone.
3. Theme colours: 10 §5.3 (theme-color) proposes `#F7FAF9` light and `#131F1C` dark; 00 decision 4 and 09 canonical tokens are `#F2F4F0` and `#101A17`. 10 predates or ignores 09.
4. Decision 3 (3 tabs, no centre hump) vs 10 §3.1 (mobile on `(app)` keeps a "floating Liquid Glass capsule bottom bar"): consistent in spirit; just make sure the web `(app)` capsule uses the 3-tab set.
5. 10 says Strava has 195M athletes; Strava's own page says 200M.
6. 00 decision 5 cites a dead link (flutter-maplibre.pages.dev, 404). It supports a core technical decision, so find a live source or cite the code comment in `platform_view_pop_guard.dart:5-12` only.
7. 00 headline "8,025 people … +11.3%" mixes the two growth rates (see section 3).
8. 00 Wave R5 says to "bypass `/search/token` blocking" with a skip on `(site)` routes. The code only fetches it when the cookie is absent; the fix is still right, but frame it as "do not fetch the token on marketing routes", not "remove blocking on every request".
9. 00 lists "Siguranță" in the Lean option and in Wave R5 but omits `/siguranta` from the full-option sentence in decision 9. Now that safety is the core message, `/siguranta` should be in the Phase-1 minimum, and the "Hartă, Aplicația, Comunitate" list should also include it.
10. 01/00 claim "Grup Live offline BLE/SMS relay" as upgrade (rank 10); code already has an offline BLE group (`group_session_provider.dart:135-167`), only the SMS fallback and "last seen with altitude/battery" breadcrumb are missing. Wording in rank 10 should say "upgrade", which it does, but 00's executive text lists "Grup Live" as shipped without that nuance.

### 6.3 What stays valid

Route groups `(site)` / `(app)`, removing the 307, fast path for marketing routes, image/font budgets, JSON-LD set, programmatic SEO hubs (`/masive/[slug]`, `/trasee/cu-trenul`), Wave R1–R4 content, and the waves order.

---

## 7. Recommended corrections (short)

1. Replace 10 §2 with the section 2.4 cards; add the section 2.1 inventory and 2.3 comparison as an appendix; re-point `why_cards.ts`.
2. Fix Salvamont wording (use 2,199 summer from the extended report, drop the cause claim, say "+11.3% interventions").
3. Update Strava to 200M; replace the dead maplibre link.
4. Re-run name/domain/logo work for `hiiko` before Wave R6; rewrite 00 decisions 1, 2, 10 and open questions 1, 2, 3, 10.
5. Only claim shipped features on the site; mark rank 6 and 10 items as planned until built.
