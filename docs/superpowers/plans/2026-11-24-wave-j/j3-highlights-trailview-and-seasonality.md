# Sub-Val J3 — Highlights Comunitare, Trail View pe Sezoane & Sezonalitate Carpați

> **Precondiții:** Sub-Valurile `J1` și `J2` trecute + [`00-contracts-and-decisions.md`](./00-contracts-and-decisions.md) (`DJ-10`, `CJ-8..CJ-9`). Rulează **Step 0 (J3)** mai întâi pe un singur fir (ARB + migrare Go unică). Apoi execută **`J3-1`** (API Go + repository Dart) urmat în paralel de **`J3-2`**, **`J3-3`** și logica **`J3-4`** (montajul `J3-4` în `trail_panel.dart` rulează secvențial imediat după `J3-2`).

---

## Step 0 (J3) — ARB Lot J3 + Migrare Go `1793800000` (Secvențial, Primul)

**Fișiere deținute:**
- `app/lib/i18n/app_en.arb`
- `app/lib/i18n/app_ro.arb`
- `db/migrations/1793800000_trail_highlights_and_trailview.go` *(nou — după `1793700000_verified_ascents_and_reviews.go`)*
- `db/migrations/1793800000_trail_highlights_and_trailview_test.go` *(nou)*

**Specificație Step 0:**
1. Adaugă cele 25 de chei ARB din **Lot Step 0 — Sub-Val J3** (`trailHighlightsTitle` .. `seasonalityWinterAdvisory`) în `app/lib/i18n/app_en.arb` și `app/lib/i18n/app_ro.arb`.
2. Creează `db/migrations/1793800000_trail_highlights_and_trailview.go` cu cele 4 colecții din `CJ-8`:
   - `trail_highlights` (index pe `trail_id`, `hidden`)
   - `trail_highlight_tips` (index pe `highlight_id`)
   - `trail_highlight_votes` (index unic pe `target_type, target_id, actor_key`)
   - `trail_view_photos` (câmp `FileField` `photo` cu `MaxSize: 5242880`, MIME strict `image/jpeg`, `image/png`, `image/webp` — fără SVG, index pe `trail_id, captured_month, hidden`).
   - Implementează și funcția `down` completă (drop colecții în ordine inversă).
3. Scrie testul de migrare `1793800000_trail_highlights_and_trailview_test.go` (up/down idempotent + verificare constrângeri MIME fără `image/svg+xml`) și rulează:
   ```bash
   cd app && flutter gen-l10n
   cd ../db && go test ./migrations/...
   ```

---

## Task `J3-1`: Backend Go Highlights/TrailView & Repository Offline-First Dart

**Scop:** Să mutăm aplicația dincolo de comentariile generale de final de tură: fiecare intersecție critică, pasaj cu lanțuri, izvor sau punct panoramic capătă propria entitate ancorată pe traseu (`trail_highlights`), sfaturi scurte votabile (`>= 4 cuvinte`) și galerie foto geolocalizată (`trail_view_photos`), cu protecție anti-spoofing server-side a insignei `gps_verified` și moderare automată.

**Fișiere deținute (după Step 0):**
- `db/routes/trail_highlights.go` *(nou)*
- `db/routes/trail_highlights_test.go` *(nou)*
- `db/routes/trail_live_public.go` *(înregistrare rute noi în `registerTrailLiveRouterGroups`)*
- `app/lib/models/trail_highlight.dart` *(nou)*
- `app/lib/services/trail_highlights_repository.dart` *(nou)*
- `app/test/services/trail_highlights_repository_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. În `db/routes/trail_highlights_test.go`:
   - **Tip minim 4 cuvinte & sanitizare HTML (`DJ-10`):** un tip cu 2 cuvinte (`"Super fain"`) primește HTTP `400`; un tip cu `<script>alert(1)</script> Izvor rece chiar la bifurcație` are tag-urile șterse via `bluemonday.StrictPolicy()` și e salvat curat.
   - **Anti-spoofing `gps_verified` server-side:** clientul trimite `gpsVerified: true` în payload, dar nu are `summit_logs` verificat pe traseu -> serverul setează `gps_verified = false`. Când autorul are `summit_logs` verificat pe acel `trail_id` sau distanța față de track GPX e `<= 50 m`, serverul setează `gps_verified = true`.
   - **Vot unic & auto-ascundere la 3 raportări:** același actor nu poate vota `"up"` de două ori (`upvotes` crește o singură dată); `3` voturi `"report"` de la `3` actori unici setează `hidden = true` și elementul dispare automat din răspunsurile `GET`.
   - **Filtrare Trail View pe sezon:** `GET /api/v1/live/trail/{id}/trail-view?season=winter` returnează exclusiv pozele cu `captured_month` în `{12, 1, 2}` sortate după `along_track_m` și `upvotes`.
2. În `app/test/services/trail_highlights_repository_test.dart`:
   - **Cache offline JSON + coadă `LiveOutbox`:** la fetch reușit salvează local în cache; când e offline returnează highlights & Trail View din cache fără erori; la adăugarea unui tip/highlight offline îl pune în `LiveOutbox` și returnează un item optimist marcat `isPendingSync = true`.

### Pași exacți de implementare
1. **Implementează `db/routes/trail_highlights.go`:**
   - Urmează pattern-ul de handler + rate limiting din `db/routes/trail_live.go` și `db/routes/trail_live_public.go:285-360` (înregistrând atât `/live/...` intern cât și `/api/v1/live/...` public cu `resolveActor: true` și `SlidingWindowLimiter`).
   - Validează `lat`/`lon`, sanitizare text (`strictTextPolicy`), min 4 cuvinte pe `tips`, deduplicare voturi pe `(target_type, target_id, actor_key)`, calcul `along_track_m` și `gps_verified` server-side peste GPX-ul traseului.
2. **Creează modelele Dart (`app/lib/models/trail_highlight.dart`):**
   - `TrailHighlight`, `TrailHighlightTip`, `TrailViewPhoto`, `TrailHighlightKind` (`point`, `segment`), `HighlightCategory`, `TrailSeasonFilter` (`all`, `spring`, `summer`, `autumn`, `winter`).
3. **Implementează `TrailHighlightsRepository`** (`app/lib/services/trail_highlights_repository.dart`):
   - Cache atomic JSON per `trailId` în `ApplicationSupportDirectory/highlights_cache/`.
   - Integrare cu `LiveOutbox` (`app/lib/services/outbox/live_outbox.dart`) pentru acțiunile create fără semnal.
4. Rulează testele:
   ```bash
   cd db && go test ./routes -run TestTrailHighlights
   cd ../app && flutter test test/services/trail_highlights_repository_test.dart
   ```

---

## Task `J3-2`: `TrailViewLayer` pe Hartă, `TrailViewViewerSheet` & `TrailHighlightsSection`

**Scop:** Să aducem pe harta Wanderer „punctele verzi Trail View” (poze din teren la intersecții/stânci/traversări de râuri, cu filtrare pe sezon ca să vezi cum arată creasta iarna vs vara) și cardurile de Highlights comunitare pe `TrailPanel` și în `RoutePlannerScreen` (diferit de `/live/street-preview`, care afișează doar imagini stradale la punctul de plecare!).

**Fișiere deținute (după `J3-1`, paralel cu `J3-3`):**
- `app/lib/components/map/trail_view_layer.dart` *(nou)*
- `app/lib/components/trail/trail_view_viewer_sheet.dart` *(nou)*
- `app/lib/components/trail/trail_highlights_section.dart` *(nou)*
- `app/lib/routes/trail_detail_map_screen.dart`
- `app/lib/routes/route_planner_screen.dart` *(slot J3-2: layer opțional Trail View / Highlights în planner)*
- `app/lib/components/trail/trail_panel.dart` *(slot J3-2: montare `TrailHighlightsSection`)*
- `app/test/components/trail/trail_view_viewer_sheet_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/components/trail/trail_view_viewer_sheet_test.dart`:
1. **Filtrare sezon în viewer:** cu 4 poze (`martie`, `iulie`, `octombrie`, `ianuarie`), selectarea chip-ului `trailViewFilterWinter` filtrează imediat la poza din `ianuarie`; `trailViewFilterSeasonAll` le arată pe toate 4.
2. **Badge GPS-verificat & acțiuni upvote/raport:** poza cu `gpsVerified == true` afișează `trailHighlightGpsVerifiedLabel`; tap pe butonul de raportare deschide dialogul cu cele 3 motive (`outdated`, `wrongPosition`, `accessBlocked`) și apelează `onReport`.
3. **Secțiunea `TrailHighlightsSection`:** afișează maxim 3 highlights inițial (puncte + segmente cu interval `km start–km end`), badge de teren privat (`trailHighlightPrivateLandWarning`) când `privateLandWarning == true`, și validator de minim 4 cuvinte pe formularul de adăugare sfat (`trailHighlightTipTooShort`).

### Pași exacți de implementare
1. **Creează `TrailViewLayer`** (`app/lib/components/map/trail_view_layer.dart`):
   - Layer MapLibre `GeoJsonSource` (`trail-view-points`) + `CircleStyleLayer` verde (`#16A34A` / `OutdoorTokens.statusSafe`) cu cerc alb 2px și layer `trail-highlights-segments` pentru highlights tip segment (`line-color: '#0EA5E9'`).
   - Tap handler returnează highlight-ul sau poza selectată.
2. **Creează `TrailViewViewerSheet`** (`app/lib/components/trail/trail_view_viewer_sheet.dart`):
   - Carusel foto + bară chip-uri sezon (`All`, `Primăvară`, `Vară`, `Toamnă`, `Iarnă`), etichetă lună captură, kilometru & altitudine pe traseu, badge `gpsVerified`, buton `trailHighlightHelpfulCount`, și meniu raportare (`trailViewReportTitle`).
3. **Creează `TrailHighlightsSection`** (`app/lib/components/trail/trail_highlights_section.dart`):
   - Listă compactă pe `TrailPanel` cu categorii, sfaturi votabile și buton inline `trailHighlightsAddTipButton` (cu validare `words.length >= 4`).
4. **Integrează în `TrailDetailMapScreen`, `RoutePlannerScreen` și `TrailPanel`:**
   - În `TrailDetailMapScreen`: comutator discret „Trail View” lângă butonul 3D/flyover; tap pe punct verde deschide `TrailViewViewerSheet`.
   - În `RoutePlannerScreen`: toggle discret pentru a inspecta pozele Trail View din zonă înainte de a alege varianta de creastă.
5. Rulează testele:
   ```bash
   cd app && flutter test test/components/trail/trail_view_viewer_sheet_test.dart
   ```

---

## Task `J3-3`: `PostTourHighlightScanner` (EXIF) & Wizard Post-Tură / Pin Rapid

**Scop:** Komoot (`HighlightsAfterTourWizardActivity` + `atw_highlight_recommend_photo_contribution`) face contribuția fără efort: scanează automat pozele făcute în timpul turei și propune transformarea lor în repere/Trail View fix la locul lor real! Refolosim utilitarele existente `extractTourPhotoExif` și `verifyAndStripReportPhotoBytes` (`app/lib/util/tour/photo_window.dart` și `app/lib/util/live/exif_photo_verifier.dart`) cu o regulă mai strictă (`<= 50 m` de traseu) și adăugăm și buton rapid de pin în timpul navigației.

**Fișiere deținute (după `J3-1`, paralel cu `J3-2` și `J3-4`):**
- `app/lib/util/tour/post_tour_highlight_scanner.dart` *(nou)*
- `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart` *(nou)*
- `app/lib/routes/tour_done_screen.dart` *(slot J3-3)*
- `app/lib/routes/navigation_screen.dart` *(slot J3-3: acțiune rapidă `postTourPinHighlightButton` în sheet/meniu)*
- `app/test/util/tour/post_tour_highlight_scanner_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/util/tour/post_tour_highlight_scanner_test.dart`:
1. **Filtrare strictă `<= 50 m` & asociere `alongTrackM`:** dintr-un set de 3 poze cu EXIF în fereastra turei (`[startedAt, endedAt]`):
   - Poza A la `18 m` de km `3.4` al track-ului -> inclusă cu `alongTrackM ≈ 3400 m`, `gpsVerified = true`, `capturedMonth = startedAt.month`.
   - Poza B la `220 m` de track (ex. făcută ulterior din parcare/cabana îndepărtată) -> **exclusă** (peste pragul `50 m`).
   - Poza C fără GPS EXIF -> **exclusă** din candidații automați (nu inventăm poziții).
2. **Clusterizare la `<= 80 m`:** 3 poze făcute în același punct panoramic (la 15 m distanță între ele) sunt grupate într-un singur `PostTourHighlightProposal` cu toate cele 3 fotografii atașate, nu 3 repere duplicate.
3. **Strip EXIF privat înainte de trimitere:** bytes pregătiți pentru upload trec prin `stripTourPhotoBytes` (`photo_window.dart:282`) păstrând coordonatele salvate doar în payload-ul structurat al punctului pe traseu.

### Pași exacți de implementare
1. **Implementează `PostTourHighlightScanner`** (`app/lib/util/tour/post_tour_highlight_scanner.dart`):
   - Folosește `extractTourPhotoExif` și `isExifInTourWindow(..., maxDistanceM: 50.0)` din `photo_window.dart`, calculează `alongTrackM` și altitudinea interpolată pe breadcrumb, și grupează candidații apropiați (`<= 80 m`).
2. **Creează `PostTourHighlightWizardSheet`** (`app/lib/components/tour/post_tour_highlight_wizard_sheet.dart`):
   - Carduri bifabile cu preview foto, categorie (`Vârf`, `Belvedere`, `Izvor`, `Refugiu`, `Pasaj tehnic`), câmp scurt pentru sfat (min 4 cuvinte), și buton `postTourHighlightsPublishButton` care trimite prin `TrailHighlightsRepository` (cu coadă `LiveOutbox` offline!).
3. **Integrează în `TourDoneScreen` (`slot J3-3`) & `NavigationScreen` (`slot J3-3`):**
   - În `TourDoneScreen`: când `_photos` are candidați validați (`<= 50 m`), afișează cardul compact `postTourHighlightsTitle` + `postTourHighlightsSubtitle(count)` sub `HikeRecapCard`.
   - În `NavigationScreen`: buton rapid „Marchează reper” care capturează coordonatele curente exacte pentru un reper instant (ex. izvor nou descoperit pe potecă).
4. Rulează testele:
   ```bash
   cd app && flutter test test/util/tour/post_tour_highlight_scanner_test.dart
   ```

---

## Task `J3-4`: `TrailSeasonalityCalculator` & `TrailSeasonalityCard`

**Scop:** Să răspundă vizual și instant la întrebarea „Când e cel mai bun moment să fac traseul ăsta?” exact ca graficul pe 12 luni (`Seasonality`) din Komoot, dar adaptat inteligent pentru Carpați (inclusiv avertisment automat pentru turele peste `1.800 m` pe timp de iarnă chiar dacă există ascensiuni de iarnă ale alpiniștilor).

**Fișiere deținute:**
- **Paralel cu `J3-1..J3-3`:**
  - `app/lib/util/trail/trail_seasonality_calculator.dart` *(nou)*
  - `app/lib/components/trail/page/trail_seasonality_card.dart` *(nou)*
  - `app/test/util/trail/trail_seasonality_calculator_test.dart` *(nou)*
- **Secvențial după `J3-2`:**
  - `app/lib/components/trail/trail_panel.dart` *(slot J3-4: montare `TrailSeasonalityCard` lângă `TrailTimeCard`)*

### TDD First — Teste de scris înainte de implementare
În `app/test/util/trail/trail_seasonality_calculator_test.dart`:
1. **Agregare 12 luni cu date reale:** cu `15` `summit_logs` și `10` `trail_view_photos` concentrate în `Iul–Sep`, lunile `7, 8, 9` au `SeasonPopularity.high` și apar în `bestMonths`, iar lunile `1, 2` au `low`.
2. **Prior altitudinal Bayesian când `< 5` ascensiuni:** un traseu cu `0` log-uri și `maxElevationM = 2250 m` (ex. creastă Făgăraș) NU afișează bară goală — produce `high` pe `Iul–Aug`, `medium` pe `Iun, Sep`, `low` pe `Nov–Apr`, și `alpineWinterAdvisory == true`. Un traseu de `850 m` altitudine maximă primește `alpineWinterAdvisory == false` și sezonalitate extinsă `Apr–Nov`.

### Pași exacți de implementare
1. **Implementează `TrailSeasonalityCalculator`** (`app/lib/util/trail/trail_seasonality_calculator.dart`) conform `CJ-9`:
   - Combină ponderat ascensiunile (`weight 1.0`), pozele Trail View (`weight 0.6`) și priorul altitudinal (`weight 4.0` eșantioane virtuale, deci dispare natural când comunitatea acumulează date).
2. **Creează `TrailSeasonalityCard`** (`app/lib/components/trail/page/trail_seasonality_card.dart`):
   - 12 coloane rotunjite (`I F M A M I I A S O N D`) colorate semantic cu `OutdoorTokens` (`statusSafe` = high, `statusWarning` = medium, neutru = low), subtitlu `seasonalityBestMonthsLabel` și banner de atenție `seasonalityWinterAdvisory` când `alpineWinterAdvisory == true`.
3. **Integrează în `TrailPanel`** *(slot secvențial după `J3-2`)* lângă `TrailTodayStrip` / `TrailTimeCard`.
4. Rulează testele:
   ```bash
   cd app && flutter test test/util/trail/trail_seasonality_calculator_test.dart
   ```

---

## Verificare Finală Sub-Val J3 (Obligatorie înainte de J4)

```bash
cd db && go test ./migrations/... ./routes/...
cd ../app
flutter analyze lib/models/trail_highlight.dart lib/services/trail_highlights_repository.dart lib/components/map/trail_view_layer.dart lib/components/trail/trail_view_viewer_sheet.dart lib/components/trail/trail_highlights_section.dart lib/util/tour/post_tour_highlight_scanner.dart lib/components/tour/post_tour_highlight_wizard_sheet.dart lib/util/trail/trail_seasonality_calculator.dart lib/components/trail/page/trail_seasonality_card.dart
flutter test test/services/trail_highlights_repository_test.dart test/components/trail/trail_view_viewer_sheet_test.dart test/util/tour/post_tour_highlight_scanner_test.dart test/util/trail/trail_seasonality_calculator_test.dart
```
