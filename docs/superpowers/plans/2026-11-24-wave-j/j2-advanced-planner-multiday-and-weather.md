# Sub-Val J2 — Planificare Avansată (Buclă, POI Montane, Multi-Day DP & Meteo Decalată)

> **Precondiții:** Sub-Val `J1` trecut + [`00-contracts-and-decisions.md`](./00-contracts-and-decisions.md) (`DJ-6..DJ-9`, `CJ-5..CJ-7`). Rulează **Step 0 (J2)** pe un singur fir. Apoi **Batch A** (`J2-1`, `J2-2` core, `J2-3` core, `J2-4` core) rulează în paralel pe fișiere disjuncte, urmat de **Batch B** (sloturile secvențiale de integrare în `route_planner_screen.dart` și `route_anchor_list_tab.dart`).

---

## Step 0 (J2) — ARB Lot J2 + Rută `/planner/multi-day` (Secvențial, Primul)

**Fișiere deținute:**
- `app/lib/i18n/app_en.arb`
- `app/lib/i18n/app_ro.arb`
- `app/lib/provider/router_provider.dart` (înregistrare `/planner/multi-day` -> `MultiDayPlannerScreen`)

**Specificație Step 0:**
1. Adaugă cele 27 de chei ARB din **Lot Step 0 — Sub-Val J2** (`plannerCloseLoopAction` .. `routeWeatherCheckpointFinish`) în `app/lib/i18n/app_en.arb` și `app/lib/i18n/app_ro.arb`.
2. Înregistrează ruta `/planner/multi-day` în `app/lib/provider/router_provider.dart` (acceptând în `state.extra` un `MultiDayItinerarySeed` sau citind segmentul curent din `routeAnchorsProvider`).
3. Rulează:
   ```bash
   cd app && flutter gen-l10n
   ```

---

## Task `J2-1`: Închidere Buclă (`closeLoop`), Dus-Întors (`makeOutAndBack`) & `RouteAlertsBanner`

**Scop:** În `app/lib/components/route_planner/route_anchor_list_tab.dart:250-282` există doar „Inversează sensul” și „Șterge tot”. Drumeții au nevoie de 1 tap pentru a închide tura în cerc până la mașină/gară (`closeLoop`) sau pentru a face retur identic pe aceeași potecă (`makeOutAndBack`), plus un banner clar cu atenționări concrete de traseu (segmente off-grid, pante `> 20%`, creastă `> 1800 m`, distanțe lungi fără apă `> 6 km`).

**Fișiere deținute (Batch A — paralel cu core-urile `J2-2`, `J2-3`, `J2-4`):**
- `app/lib/provider/route_anchor_provider.dart` (`closeLoop()`, `makeOutAndBack()`)
- `app/lib/components/route_planner/route_anchor_list_tab.dart` *(slot J2-1)*
- `app/lib/components/route_planner/route_alerts_banner.dart` *(nou)*
- `app/lib/routes/route_planner_screen.dart` *(slot J2-1: montare `RouteAlertsBanner`)*
- `app/test/provider/route_anchor_loop_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/provider/route_anchor_loop_test.dart`:
1. **`closeLoop()`:**
   - Cu ancore `[A, B, C]` (`A != C`, distanță `> 15 m`), adaugă ancora finală la coordonatele lui `A` (cu ID nou unic) și inițiază rutarea segmentului `C -> A_end`.
   - Cu ancore `[A, B, A_end]` deja închise (`<= 15 m` între start și final), nu adaugă ancoră duplicat (no-op sigur).
   - `undo()` revine curat la `[A, B, C]`.
2. **`makeOutAndBack()`:**
   - Cu ancore `[A, B, C]`, construiește `[A, B, C, B_back, A_back]` (`2n - 1` ancore), reutilizând geometric segmentele inverse pentru `pedestrian` (sau re-rutând cu Valhalla când `autoRoutingEnabled` pe `bicycle` pentru sensuri unice!) și este complet undoable într-un singur pas.
3. **`RouteAlertsBanner`:**
   - Primește `RouteIntelligenceReport`, numărul de segmente `offGrid`, și lista de POI-uri cu apă din planner. Dacă există un segment `>= 6 km` fără nicio sursă de apă în rază `300 m`, adaugă alertă `plannerAlertNoWater(km)`. Banner-ul este colapsabil (arată 1 linie implicit + tap pentru detalii).

### Pași exacți de implementare
1. **Implementează `closeLoop()` și `makeOutAndBack()`** în `app/lib/provider/route_anchor_provider.dart`:
   - `closeLoop()`: verifică `state.anchors.length >= 2` și `haversine(first, last) > 15.0`. Pushes undo o singură dată (`_pushUndo()`), apoi adaugă copia lui `anchors.first` și rezolvă legătura `last -> newEnd`.
   - `makeOutAndBack()`: verifică `state.anchors.length >= 2`. Pushes undo o singură dată. Pentru `i = anchors.length - 2 .. 0`, creează ancore oglindite; pe `travelProfile == 'pedestrian'`, poate copia polilinia inversată imediat pentru feedback instant înainte ca re-evaluarea Valhalla opțională să ruleze.
2. **Adaugă chip-urile în `_AnchorActionChips` (`route_anchor_list_tab.dart:250-282`):** `plannerCloseLoopAction` și `plannerOutAndBackAction` cu stări `disabled` când `< 2` ancore sau bucla e deja închisă.
3. **Creează `RouteAlertsBanner` (`route_alerts_banner.dart`)** și montează-l compact în partea de sus sub AppBar-ul din `RoutePlannerScreen` (fără a acoperi lupa sau butonul Finish).
4. Rulează testele:
   ```bash
   cd app && flutter test test/provider/route_anchor_loop_test.dart
   ```

---

## Task `J2-2`: Căutare POI Montane în Planner & Inserare la Ocol Minim (`PlannerPoiService`)

**Scop:** `RoutePlannerScreen` are în prezent doar o lupă generică (`/location-search`) pentru localități/adrese. Când planifici o tură în Carpați, ai nevoie să vezi direct pe hartă **cabane, refugii, izvoare, gări CFR/autobuz, parcări și baze Salvamont**, să apeși pe unul și să îl incluzi automat în locul optim din rută (`insertAnchorOptimalDetourIndex`, inspirat de `highlight_info_button_add_to_tour` din Komoot).

**Fișiere deținute:**
- **Batch A (paralel):**
  - `app/lib/services/trail_nearby_places_service.dart` *(extinde query Overpass și parser-ul pentru `water`, `shelter`, `trainBus`)*
  - `app/lib/services/planner_poi_service.dart` *(nou — fuziune offline `salvamont_ro.json` + `romania_peaks_v1.json` + Overpass cache 30 zile + `insertAnchorOptimalDetourIndex`)*
  - `app/lib/components/route_planner/planner_poi_overlay.dart` *(nou — bară filtre POI + `PlannerPoiMiniCard` cu buton `plannerPoiIncludeOnRoute`)*
  - `app/test/services/planner_poi_service_test.dart` *(nou)*
- **Batch B (secvențial după `J2-1`):**
  - `app/lib/routes/route_planner_screen.dart` *(slot J2-2: layer `GeoJsonSource` cu POI-uri + tap handler -> `PlannerPoiMiniCard` + apel `insertAnchorAt`)*
  - `app/lib/provider/route_anchor_provider.dart` *(slot J2-2: metodă `insertAnchorAtIndex(int index, double lat, double lon, {String? customLabel})`)*

### TDD First — Teste de scris înainte de implementare
În `app/test/services/planner_poi_service_test.dart`:
1. **Fuziune 100% offline din bundled assets:** într-un apel fără rețea (mock `Dio` aruncă offline), `PlannerPoiService.queryViewport(...)` în Bucegi returnează instant bazele Salvamont din `salvamont_ro.json` și vârfurile din `romania_peaks_v1.json` aflate în bounding box.
2. **Extensie `TrailNearbyPlacesService` Overpass:** query-ul include `amenity=drinking_water|natural=spring`, `amenity=shelter`, `railway=station|halt`, `highway=bus_stop`, iar parser-ul mapează corect `open_now` și categoriile `PlannerPoiCategory`.
3. **Deduplicare pe coordonate (`<= 40 m`):** dacă același refugiu/vârf apare și în bundled și în Overpass, păstrează o singură intrare cu metadatele cele mai bogate (telefon/program).
4. **Inserare la ocol minim (`insertAnchorOptimalDetourIndex`):** pentru o rută vest->est `[A(45.40, 25.40), B(45.40, 25.50), C(45.40, 25.60)]` și un izvor `W(45.405, 25.45)` situat la mijloc între `A` și `B`, indexul optim returnat este `1` (între `A` și `B`), NU la capătul `3` (care ar adăuga un ocol inutil de 15 km înapoi!).

### Pași exacți de implementare
1. **Extinde `TrailNearbyPlacesService`** (`app/lib/services/trail_nearby_places_service.dart`): păstrează complet API-ul existent (`TrailCabin`, `TrailParking`, `TrailNearbyPlaces`), adăugând câmpuri opționale `springs` și `transitStops` + query helper pentru viewport rectangular în planner.
2. **Implementează `PlannerPoiService`** (`app/lib/services/planner_poi_service.dart`) conform `CJ-5`:
   - Încarcă lazy o singură dată `assets/data/salvamont_ro.json` și `assets/data/romania_peaks_v1.json`.
   - Când viewport-ul planner-ului se oprește la `zoom >= 11.5` (debounced `500 ms`), interoghează cache-ul pe grilă `~0.15°` (TTL 30 zile, atomic write) + Overpass dacă online.
   - Implementează `insertAnchorOptimalDetourIndex(List<RouteAnchor> anchors, double lat, double lon)`.
3. **Creează `PlannerPoiOverlay` & `PlannerPoiMiniCard`** (`app/lib/components/route_planner/planner_poi_overlay.dart`):
   - Bară orizontală compactă cu `FilterChip`-uri pentru cele 5 categorii (`Cabane`, `Izvoare`, `Tren & bus`, `Parcări`, `Salvamont`).
   - Card jos deasupra peek-ului cu nume, categorie, altitudine, stare deschis/închis și buton `plannerPoiIncludeOnRoute`.
4. **Leagă în `RouteAnchors` & `RoutePlannerScreen` (Batch B):**
   - Adaugă `insertAnchorAtIndex(int index, Geographic point, {ReverseLocationResult? presetLocation})` în `route_anchor_provider.dart` (re-rutează strict cele <=2 segmente adiacente noului punct!).
   - Adaugă source/layer `planner-pois` în `RoutePlannerScreen` și toast `plannerPoiAddedToast(name)` la includere.
5. Rulează testele:
   ```bash
   cd app && flutter test test/services/planner_poi_service_test.dart
   ```

---

## Task `J2-3`: `MultiDayStageSplitter` (Optimizator DP) & `MultiDayPlannerScreen`

**Scop:** Nici AllTrails, nici Wanderer curent nu pot împărți automat o tură lungă de creastă (ex. Creasta Făgărașului, Via Transilvanica, Circuitul Retezatului) pe mai multe zile cu oprire inteligentă lângă cabane/refugii/apă și avertisment de efort/lumină per etapă. Implementăm acest diferențiator major inspirat din `de.komoot.android.ui.multiday.*`, îmbogățit cu `RidgeSunsetCalculator` și catalogul nostru de cabane/refugii.

**Fișiere deținute:**
- **Batch A (paralel):**
  - `app/lib/util/route/multi_day_stage_splitter.dart` *(nou)*
  - `app/lib/util/route/multi_day_plan_store.dart` *(nou — JSON atomic `multi_day_plans.json`)*
  - `app/lib/routes/multi_day_planner_screen.dart` *(nou)*
  - `app/test/util/route/multi_day_stage_splitter_test.dart` *(nou)*
- **Batch B (secvențial după `J2-1`):**
  - `app/lib/components/route_planner/route_anchor_list_tab.dart` *(slot J2-3: buton `multiDayOpenPlannerButton` când distanța totală `>= 18 km` sau `gain >= 1400 m`)*

### TDD First — Teste de scris înainte de implementare
În `app/test/util/route/multi_day_stage_splitter_test.dart`:
1. **Împărțire după număr de zile (`targetDays = 4`) fără cabane:** o rută sintetică de `60 km` / `+2400 m D+` (efort total `84`) produce exact `4` etape cu lungimi echivalente în `[17..25]` și acoperire continuă (`stage[k].endDistanceM == stage[k+1].startDistanceM`, fără puncte pierdute sau dublate!).
2. **Snap inteligent la cabană / refugiu (`snapToHuts = true`):** pe un traseu de `40 km` (`targetDays = 2`), dacă la `km 17.8` există o cabană deschisă la `300 m` de traseu (încadrată în fereastra `±25%` a țintei de `20 km`), algoritmul alege split-ul la `km 17.8` și setează `stage[0].endAccommodation` la acea cabană, în locul unui split geometric orb în pădure la `km 20.0`.
3. **Avertismente automate per zi:** dacă o etapă are `elevationGainM > 1200.0`, `hasDailyClimbWarning == true`; dacă sosirea calculată pentru ziua `k` depășește apusul local (`RidgeSunsetCalculator`), `hasSunsetRisk == true`.
4. **Scalare cu `FitnessPaceLevel`:** în modul automat (`targetDays == null`, `targetHoursPerDay = 6.0`), același traseu de 42 km produce mai multe zile pentru `relaxed` decât pentru `fast`.
5. **Persistență `MultiDayPlanStore`:** roundtrip `save/load/delete` atomic pentru `MultiDayItinerary` + toleranță la fișier JSON corupt.

### Pași exacți de implementare
1. **Implementează `MultiDayStageSplitter`** (`app/lib/util/route/multi_day_stage_splitter.dart`) conform `CJ-6`:
   - Resamplează polilinia rutei la noduri candidate la max `500 m`, plus proiecțiile exacte ale tuturor cabanelor/refugiilor din `PlannerPoiService` aflate la `<= maxHutSnapDetourM` (`1200 m`).
   - Rulează DP peste `K` zile (sau `K = ceil(totalDuration / targetHoursPerDay)`), minimizând deviația pătratică de efort + penalizările pentru lipsă adăpost / D+ > 1200 m.
   - Exportă fiecare etapă ca `Gpx` individual valid (sau ZIP/multi-GPX share via `SharePlus`).
2. **Implementează `MultiDayPlanStore`** (`app/lib/util/route/multi_day_plan_store.dart`) cu atomic `tmp + rename` în `multi_day_plans.json`.
3. **Construiește `MultiDayPlannerScreen`** (`app/lib/routes/multi_day_planner_screen.dart`):
   - Controale sus: toggle `Zile` (`2..14`) vs `Ore/zi` (`3..10 h`) + switch `multiDaySnapToHutsLabel`.
   - Tab-uri orizontale: `Sumar` + `Ziua 1..N`.
   - Card hartă / profil elevație evidențiind etapa selectată, badge cazare/refugiu la finalul zilei, chip-uri `multiDayClimbWarning` / `multiDaySunsetWarning` și buton `multiDayExportBundleButton` (salvare în bibliotecă locală sau share GPX pe etape).
4. **Leagă în `RouteAnchorListTab` (Batch B):** afișează chip-ul `multiDayOpenPlannerButton` când ruta planificată are distanță `>= 18 km` sau `D+ >= 1400 m` (navigare `context.push('/planner/multi-day', extra: ...)`).
5. Rulează testele:
   ```bash
   cd app && flutter test test/util/route/multi_day_stage_splitter_test.dart
   ```

---

## Task `J2-4`: `RouteWeatherTimelineService` (Meteo Decalat Temporal pe Rută)

**Scop:** Komoot (`WeatherSegment`, `weather_component_search_start`) calculează vremea la ora exactă când ajungi în fiecare punct al rutei — nu doar la start. Noi avem deja `MountainWeatherDto` pe server (`db/services/env/mountain_weather.go`) și `TrailEnvironmentSection`, dar `RoutePlannerScreen` nu are meteo deloc, iar pe `TrailPanel` avem doar un punct unic (`topPoint`). Extindem cu 4 checkpoint-uri decalate temporal (`Start`, `Mijloc 35%`, `Altitudine maximă`, `Final`) folosind `FitnessPaceLevel` și degradare 100% offline la `RidgeSunsetCalculator`.

**Fișiere deținute:**
- **Batch A (paralel cu `J2-1..J2-3`):**
  - `app/lib/services/route_weather_timeline_service.dart` *(nou)*
  - `app/lib/components/trail/route_weather_strip.dart` *(nou)*
  - `app/lib/components/trail/trail_panel.dart` *(slot J2-4: integrează `RouteWeatherStrip` în secțiunea meteo)*
  - `app/test/services/route_weather_timeline_service_test.dart` *(nou)*
- **Batch B (secvențial după `J2-2`):**
  - `app/lib/routes/route_planner_screen.dart` *(slot J2-4: buton/chip meteo compact pe `_RouteIntelligenceBar` care deschide `RouteWeatherStrip` în sheet)*

### TDD First — Teste de scris înainte de implementare
În `app/test/services/route_weather_timeline_service_test.dart`:
1. **Calcul checkpoint-uri & ore de sosire:** pe o rută de `16 km` cu vârf la `km 9.5 (2100 m)` și durată estimată `5h`, plecarea `08:00` cu `FitnessPaceLevel.relaxed` (`1.28×`) produce exact `4` checkpoint-uri la orele decalate `08:00`, `~10:15`, `~11:50`, `~14:24`.
2. **Corecție adiabatică locală la altitudine + cache 6h:** când serviciul primește prognoza de bază Open-Meteo/server, păstrează temperatura și vântul per slot orar și scade/validează offline din cache timp de 6 ore fără cereri duplicate pentru aceeași oră rotunjită la `30 min`.
3. **Fallback 100% offline:** dacă rețeaua lipsește, `buildTimeline(...)` nu eșuează — returnează `isOfflineFallback: true` cu cele 4 checkpoint-uri populate cu altitudine, oră estimată și flag exact `isAfterRidgeSunset` din `RidgeSunsetCalculator`!

### Pași exacți de implementare
1. **Implementează `RouteWeatherTimelineService`** (`app/lib/services/route_weather_timeline_service.dart`) conform `CJ-7`:
   - Reutilizează clientul `Dio` existent (Open-Meteo hourly/environment proxy fără nicio cheie API nouă) cu cache JSON local (`route_weather_cache.json`, TTL 6 ore).
   - Selector oră plecare: implicit `DateTime.now()` (sau mâine `07:00` dacă e după `18:00`).
2. **Creează `RouteWeatherStrip`** (`app/lib/components/trail/route_weather_strip.dart`):
   - Selector compact oră plecare (`Acum`, `Mâine 07:00`, `Alege ora`) + 4 carduri orizontale (`Start`, `Mijloc`, `Alt. max`, `Final`) arătând ora sosirii, icon meteo, temperatură °C, vânt km/h, probabilitate ploaie % și badge roșu dacă `isAfterRidgeSunset == true`.
   - Când `isOfflineFallback == true`, afișează banda calmă `routeWeatherOfflineFallback` + orele solare offline.
3. **Integrează în `TrailPanel` (`Batch A`) și `RoutePlannerScreen` (`Batch B`):**
   - În `TrailPanel` (`trail_panel.dart:554-566`): atașează `RouteWeatherStrip` lângă `TrailEnvironmentSection`.
   - În `RoutePlannerScreen`: adaugă buton compact meteo pe `_RouteIntelligenceBar` care deschide un modal sheet cu `RouteWeatherStrip`.
4. Rulează testele:
   ```bash
   cd app && flutter test test/services/route_weather_timeline_service_test.dart
   ```

---

## Verificare Finală Sub-Val J2 (Obligatorie înainte de J3)

```bash
cd app
flutter analyze lib/provider/route_anchor_provider.dart lib/routes/route_planner_screen.dart lib/routes/multi_day_planner_screen.dart lib/services/planner_poi_service.dart lib/services/route_weather_timeline_service.dart lib/util/route/multi_day_stage_splitter.dart lib/components/route_planner lib/components/trail/route_weather_strip.dart
flutter test test/provider/route_anchor_loop_test.dart test/services/planner_poi_service_test.dart test/util/route/multi_day_stage_splitter_test.dart test/services/route_weather_timeline_service_test.dart
```
