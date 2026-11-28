# Wave J — Komoot Routing, Planning & Field Intelligence Upgrade (Master Plan)

> **For agentic workers:** Acest master plan coordonează 4 sub-valuri executabile (`J1 -> J2 -> J3 -> J4`) împărțite în 16 task-uri atomice. Citește obligatoriu [`00-contracts-and-decisions.md`](./2026-11-24-wave-j/00-contracts-and-decisions.md) înainte de orice modificare și respectă strict Ownership Tables și Step 0 ARB pentru fiecare sub-val. **Restricții absolute:** nu modifica fișiere sub `app/lib/services/sos/**` sau `app/lib/services/ble/**`, nu atinge `applySosLockScreen` în `MainActivity.kt`, nu rula `pod install` și nu face `git commit` / `git push` fără acord explicit.

**Goal:** Evoluția aplicației **Wanderer** de la un catalog montan cu siguranță de vârf (BLE Mesh SOS, Salvamont local, GSM Viewshed, DEM solar, Offline Off-Trail A* — consolidate prin `Wave I`) la **cel mai inteligent planner și navigator montan din Carpați**, integrând clean-room punctele forte unde **Komoot `v2026.42.2`** excelează față de AllTrails: inteligență de suprafață/waytype și gradare duală `SAC T1–T6` / `MTB S0–S5`, calibrare pe 5 niveluri de ritm, segmente off-grid și detecție sens invers, planificare cu buclă/POI-uri/Multi-Day DP/meteo decalat, Highlights & Trail View pe sezoane, Wake-for-Turns, Live Climbs Drawer și sync offline granular/incremental.

**Architecture:** Reimplementare clean-room în 4 straturi secvențiale (zero dublări din Wave I, zero pachete `pubspec.yaml` noi):
1. **`J1` (Routing, Surface/WayType Intelligence, Ritm 5 Trepte & Recuperare):** proxy `/api/v1/valhalla/trace-attributes` + `RouteSurfaceWaytypeAnalyzer` (`SAC T1–T6` / `MTB S0–S5` + fallback offline DEM/pantă) care alimentează real `SurfaceBreakdownBar`/`WaytypeBreakdownBar`; 5 trepte de ritm `FitnessPaceLevel` (`relaxed..veryFast`) + plafon `maxSacGrade` / `avoidSteepHills` + localizarea tab-urilor din planner; segmente explicite `SegmentState.offGrid` (`OffGridSegmentSheet` + linii chihlimbar + voce); `WrongDirectionDetector` cu protecție hairpin și inversare 1-tap în navigație.
2. **`J2` (Planner Avansat, Multi-Day DP & Meteo Decalat):** închidere buclă (`closeLoop`) + dus-întors (`makeOutAndBack`) + `RouteAlertsBanner`; `PlannerPoiService` (fuziune offline `salvamont_ro.json` + `romania_peaks_v1.json` + Overpass extins pentru cabane, refugii, izvoare, gări CFR/autobuz, parcări) cu inserare la ocol minim; `MultiDayStageSplitter` DP pe efort echivalent cu snap la cabane/refugii + verificare apus (`MultiDayPlannerScreen`); `RouteWeatherTimelineService` cu 4 checkpoint-uri decalate temporal după ritm + degradare offline solară.
3. **`J3` (Highlights Comunitare, Trail View pe Sezoane & Sezonalitate):** migrare unică Go `1793800000` + rute `/api/v1/live/trail/{id}/highlights` & `/trail-view` cu anti-spoofing `gps_verified` server-side și moderare automată la 3 raportări; `TrailViewLayer` (puncte foto verzi pe hartă) + viewer filtrabil pe sezon + secțiune Highlights pe `TrailPanel`; `PostTourHighlightScanner` (EXIF `<= 50 m`, clusterizare, strip EXIF privat) în `TourDoneScreen` + pin rapid în navigație; `TrailSeasonalityCalculator` pe 12 luni cu prior Bayesian altitudinal Carpați.
4. **`J4` (Wake-for-Turns, Live Climbs, Offline Granular/Delta, Wearables & Pin Discovery):** `ScreenTimeoutMode.wakeForTurns` pe Android/iOS (izolat strict de SOS) + `TurnScreenWakeController`; `ClimbSegmentDetector` (`>= 80 m`, `>= 5%`, `>= 400 m`, scor & 4 grade) + `NavLiveClimbCard` auto-switch + `NavUpcomingWaypointsRow` + `ReturnToStartDetector`; `OfflineDownloadProfile` granular (DEM / Poze / Highlights) + `syncMassifDelta` + batch update regiuni vechi + `<rte>`/`<sym>` în `WatchGpxExporter` + Wear OS `WearableExtender`; „Trasee care pornesc de aici” (`5/15 km`) pe pinul din `MapScreen` + badge dual-difficulty.

**Tech Stack:** Flutter `^3.13.0` (`flutter_riverpod: ^3.3.1` exclusiv cu `Notifier`/`NotifierProvider` simple pentru stări noi, `maplibre: 0.3.7`, `fl_chart: ^1.2.0`, `gpx: ^2.3.0`, `dio: ^5.9.2`, `exif: ^3.3.0`, `image: ^4.8.0`, `flutter_tts: ^4.2.0`, `flutter_local_notifications: ^18.0.0`, `background_downloader: ^9.6.6`, `share_plus: ^12.0.2`, `pmtiles: ^1.2.0`), Kotlin (`MountainMotionPlugin.kt`), Swift (`MountainMotionPlugin.swift`), Go PocketBase (`db/migrations/`, `db/routes/`), SvelteKit TypeScript proxy (`web/src/routes/api/v1/valhalla/`).

**Sursă clean-room analizată (audit static read-only REA, fără copiere de cod, chei, resurse sau endpoint-uri private):**
- APK: `/Users/grigoreursu/Downloads/Komoot v2026.42.2 (Premium).apk` (`de.komoot.android`, `versionName: "2026.42.2"`, SHA-256 `56a807cc55d0599b424a4465bf01689727afe912812d6e6489bd66914ff6caf5`).
- Inventar static verificat: `33.873` clase DEX (`2.349` sub `de.komoot.*`), `218` componente manifest (`175` activity, `24` service, `10` receiver, `5` provider, `4` activity-alias), `7.156` resurse decodate, `8.369` string-uri EN, biblioteci native `libmaplibre.so` și `libonnxruntime.so`.

---

## 1. Matrice Comparativă: Komoot `v2026.42.2` vs Wanderer (Post-Wave I)

| Domeniu | Ce are Komoot `v2026.42.2` (evidență statică REA) | Ce are Wanderer post-Wave I (verificat în cod) | Avantaj unic Wanderer (Carpați) | Ce aduce Wave J (depășire clean-room) |
|---|---|---|---|---|
| **1. Surface, WayType & Dificultate `SAC`/`MTB`** | `WayType` (40+ valori: `HIKE_D2..D9`, `TRAIL_D1..D7`, `ALPINE_HIKING_PATH`, `OFF_GRID`), `SurfaceType` (16 tipuri: `ALPIN`, `GRAVEL`, `STONE`, `UNPAVED`), `RouteDifficulty` dual (`d#c1..3` + `dh#t1..3` / `dr#t1..3`) | `SurfaceBreakdownBar` (`surface_breakdown_bar.dart:88-147`) citește doar tag-uri GPX rare -> randare goală pe rutele din planner; `route_anchor_provider.dart:244` cere `/valhalla/route` cu `directions_type: 'none'`; doar `Easy/Moderate/Difficult` | Model de rutare Valhalla configurabil per categorie (`valhalla.dart:72-115`) + fallback local 100% offline | Proxy `/api/v1/valhalla/trace-attributes` + `RouteSurfaceWaytypeAnalyzer` (`SAC T1–T6` / `MTB S0–S5`, `F1–F3`, `WayType`) + fallback determinist offline DEM (`J1-1`) |
| **2. Ritm / Fitness & Estimare Timp** | `planner_fitness_level_1..5` (*Relaxed -> Very Fast*) recalibrează durata rutei în planner și pe detalii | Viteză fixă în `RouteTravelBucket` (`walking_speed: 5.1`, `route_travel_bucket.dart:70-75`), `EtaCalculator` folosește implicit `1.0` Tobler până la adaptarea EMA, etichete EN hardcodate | `EtaCalculator` EMA adaptiv live + `MountainPowerEngine` (detecție pași vs vehicul) + `CalorieEstimator` Pandolf | 5 trepte `FitnessPaceLevel` (`1.28×..0.78×`) propagate în planner, `TrailTimeCard` (apus), `TripAssistantScorer`, `EtaCalculator` prior + plafon `maxSacGrade` / `avoidSteepHills` (`J1-2`) |
| **3. Segmente Off-Grid, Off-Route & Sens Invers** | `WayType.OFF_GRID` (`Route to nearest` / `Continue off-grid` / `Move`), `BackRouteCase`, `map_navigation_wrong_direction_question_reverse`; **limitare:** `map_replanning_not_available_offline` | `SegmentState` (`routed`, `straight`, `blocked`) fără `offGrid`; toast-uri engleze hardcodate la `route_planner_screen.dart:234-235, 484`; fără detector de sens invers | **`OffTrailRouter`** (`off_trail_router.dart:180-790`): Multi-Target A* offline pe DEM (16 vecini, barieră stâncă `36.87°`, poteci `0.35×`) — **superior Komoot offline!** | Sheet explicit `OffGridSegmentSheet` cu `SegmentState.offGrid` + voce (`J1-3`); `WrongDirectionDetector` cu gardă hairpin `25 m` și inversare 1-tap fără pierdere breadcrumb (`J1-4`) |
| **4. Planificare Avansată, POI & Multi-Day** | `map_marker_round_trip_v2`, căutare POI (`T12..T26`, `highlight_category_hut_or_shelter`), `ui.multiday.*` (împărțire etape pe zile/ore + cazări + alertă D+) | `RouteAnchorListTab` (`route_anchor_list_tab.dart:250-282`) are doar `reverse_direction` + `delete_all`; planner fără POI-uri montane; zero împărțire multi-day | Baze Salvamont bundled (`salvamont_ro.json`), 4.633 vârfuri (`romania_peaks_v1.json`), acces tren CFR (`TrailGettingThereCard`) | `closeLoop` & `makeOutAndBack` + `RouteAlertsBanner` (`J2-1`); `PlannerPoiService` cu inserare la ocol minim (`J2-2`); `MultiDayStageSplitter` DP cu snap cabane + check apus (`J2-3`) |
| **5. Meteo & Siguranță Solară pe Rută** | `WeatherSegment` decalat temporal de-a lungul rutei (`weather_component_search_start`, temperatură, vânt, UV) | `TrailEnvironmentSection` + `mountain_weather.go` cer meteo doar pentru 1 punct (`topPoint`); `RoutePlannerScreen` nu are meteo | **`RidgeSunsetCalculator`** (calcul apus local după relief DEM) + alertă viitură chei (`is_water_gorge` în `trail_env.go:154`) | `RouteWeatherTimelineService` pe 4 checkpoint-uri decalate temporal cu `FitnessPaceLevel`, cache 6h și degradare offline la `RidgeSunsetCalculator` (`J2-4`) |
| **6. Highlights & Trail View pe Sezoane** | `UserHighlight` (puncte & segmente), tips `>= 4` cuvinte, `HighlightRatingCounter`, `Trail View` filtrabil pe sezon, moderare comunitară, `HighlightsAfterTourWizardActivity` | `Waypoint` static pe trail + `trail_reports` Waze temporare + `/live/street-preview` (strict șosea trailhead, `trailhead_street_preview_strip.dart`); `TourPhotoExif` există în `photo_window.dart` | Anti-fraudă verificat în Go (`summit_log_ascent.go` + `1793700000` 75%/35m) + strip EXIF `verifyAndStripReportPhotoBytes` | Colecții Go + repo offline-first `J3-1`; `TrailViewLayer` + viewer filtrat pe sezon + `TrailHighlightsSection` (`J3-2`); `PostTourHighlightScanner` `<= 50 m` (`J3-3`) |
| **7. Sezonalitate 12 Luni** | `Seasonality` (12 luni `LOW/MEDIUM/HIGH`, `highlight_info_section_title_seasonality`) | `TrailTodayStrip` arată doar rapoartele din ultimele `<= 14 zile`; lipsește profilul anual pe 12 luni | Cunoaștere altitudinală Carpați (`romania_peaks_v1.json` + `kDefaultRomanianMassifs` 32 masive) | `TrailSeasonalityCalculator` (histogramă 12 luni + prior Bayesian altitudinal + avertisment iarnă `> 1.800 m`, `J3-4`) |
| **8. Wake-for-Turns, Live Climbs & Return-to-Start** | `ScreenTimeoutMode.WAKE_FOR_TURNS`, `ClimbsAutoSwitchMode` (`OFF/CLIMBS_ONLY/BOTH`), `nav_climbs_*`, `ReturnToStartDetector` + `FinishRecordingReminderPlugin` | `MainActivity.kt:119-129` are `setTurnScreenOn` strict pentru SOS; fără auto-switch urcări sau upcoming waypoints; doar auto-detecție mașină la final (`I1-5`) | `MountainMotionPlugin` (DSP `TYPE_SIGNIFICANT_MOTION`, barometru, busolă), `HoldToFinishButton`, `OfflineVoiceCoach` (`flutter_tts` + marcaje) | `ScreenTimeoutMode` + `TurnScreenWakeController` izolat de SOS (`J4-1`); `ClimbSegmentDetector` (4 grade) + `NavLiveClimbCard` + `ReturnToStartDetector` (`J4-2`) |
| **9. Offline Granular, Delta Sync & Wearables** | `MapDownloadOptionsActivity` (toggle straturi topo/heatmap), `Update all (%d regions)`, `GarminConnectActivity` + `core.wear` | `MassifOfflinePackService` descarcă tot blocul fără toggle pe straturi/poze; `ResumableArchiveDownloader` + `lastDownloadedVersion` există, dar fără delta sync masiv / batch UI; `WatchGpxExporter` are doar `<trk>` + `<wpt>` | **1-tap pack pe masiv Carpați** (`32` masive) + auto-download Wi-Fi Favorite + verificare spațiu `1.15×` (`I3-4`) | `OfflineDownloadProfile` (DEM/Poze/Highlights) + `syncMassifDelta` + batch „Actualizează regiunile vechi” + `<rte>`/`<sym>` ceas + Wear OS `WearableExtender` (`J4-3`) |
| **10. Descoperire & UX Outdoor** | Atlas drop-pin (`atlas_point_search_button_hikes`), filtru gară start, chip-uri structurate pe rute, butoane zoom pentru mănuși | `MapScreen` pin (`map_screen.dart:1570-1630`) are doar „Planifică traseu de aici”; `OutdoorTokens` + Sun Mode + Max 3 layere + `ExploreQuickChips` | Radar GSM Viewshed, ortofoto ANCPI (`AncpiProxyHandler`), Salvamont județean + 112, BLE Mesh SOS (read-only) | Drop-pin „Trasee care pornesc de aici (`5/15 km`)” + badge gară CFR + header dual-difficulty `F2 · T3` + chip ritm interactiv (`J4-4`) |
| **11. Siguranță Montană Carpați (Diferențiator Propriu)** | Rețea generală outdoor + live tracking + asigurare AXA parteneră (nu are mesh offline sau date locale RO) | **BLE Mesh SOS** (`ble/**`, `sos/**`), **Salvamont RO**, **GSM Viewshed**, **DEM solar creastă**, **ANCPI ortofoto**, **Marcaje RO vocale**, **Viituri chei** | **Net superior Komoot & AllTrails** în Carpați fără acoperire GSM | Wave J păstrează intacte `sos/**` și `ble/**` și cuplează inteligent toate modulele noi cu `RidgeSunsetCalculator`, `salvamont_ro.json` și trenul CFR |

---

## 2. Defecte & Gap-uri Concrete Descoperite în Codebase (Post-Wave I)

1. **`app/lib/provider/route_anchor_provider.dart:244` & `app/lib/components/trail/surface_breakdown_bar.dart:88-147`**: `RouteAnchors._resolveSegment` cere `/valhalla/route` cu `'directions_type': 'none'` și nu solicită atributele drumului; în consecință, `SurfaceBreakdown.fromTrail` nu găsește tag-uri `surface:` și returnează `SurfaceBreakdown.empty` (`SizedBox.shrink()`) pe aproape toate rutele noi. **Rezolvat în `J1-1`.**
2. **`app/lib/models/route_travel_bucket.dart:25-75`**: `RouteTravelBucketData` conține etichete și descrieri hardcodate în engleză (`'Hiking'`, `'On-foot routing over trails and footpaths.'`) și opțiuni statice fără suport pentru ritmul utilizatorului (`FitnessPaceLevel`) sau plafon tehnic `SAC`. **Rezolvat în `J1-2`.**
3. **`app/lib/components/route_planner/route_anchor_sheet.dart:140-153` & `app/lib/routes/route_planner_screen.dart:234-235, 484`**: tab-urile planner-ului (`'Route Anchors'`, `'Elevation'`, `'Settings'`) și toast-urile de segment blocat (`"Couldn't find a route..."`, `'Retrying route…'`) sunt scrise direct în engleză în cod, iar un punct pus în afara drumurilor OSM blochează segmentul fără opțiune `offGrid`. **Rezolvat în `J1-2` și `J1-3`.**
4. **`app/lib/components/route_planner/route_anchor_list_tab.dart:250-282`**: oferă doar `reverse_direction` și `delete_all`; lipsesc acțiunile 1-tap `Închide bucla`, `Dus-întors`, căutarea POI montane pe hartă și împărțirea Multi-Day. **Rezolvat în `J2-1`, `J2-2`, `J2-3`.**
5. **`app/lib/services/navigation/nav_track_progress_controller.dart` & `app/lib/routes/navigation_screen.dart`**: nu există detecție a mersului în sens invers (`WrongDirectionDetector`), nu există `ClimbSegmentDetector` cu auto-switch pe urcări, și nu există reminder la revenirea în punctul de start (`ReturnToStartDetector`). **Rezolvat în `J1-4` și `J4-2`.**
6. **`app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt:119-129` & `MountainMotionPlugin.kt/swift`**: `setTurnScreenOn` este legat exclusiv de notificările SOS; lipsește modul de economisire `ScreenTimeoutMode.wakeForTurns` pentru manevre normale în navigație. **Rezolvat în `J4-1`.**
7. **`app/lib/components/trail/trailhead_street_preview_strip.dart` & `db/routes/trail_env.go:185-200`**: `/live/street-preview` acoperă doar imagini stradale la trailhead; lipsesc punctele comunitare de interes (`trail_highlights`) ancorate pe potecă, pozele Trail View filtrabile pe sezon și graficul de sezonalitate pe 12 luni. **Rezolvat în `J3-1..J3-4`.**
8. **`app/lib/services/massif_offline_pack_service.dart` & `app/lib/routes/map_screen.dart:1570-1630`**: pachetele offline nu au toggle granular pe straturi (DEM / Poze / Highlights) și sincronizare delta; pin-ul de pe hartă în `MapScreen` are doar „Planifică traseu de aici”, fără „Trasee care pornesc de aici”. **Rezolvat în `J4-3` și `J4-4`.**

---

## 3. Ordine de Execuție & Strategie `/swarm` pe `workspace:"inherit"`

Ordinea la nivel de sub-val este strict secvențială:

```text
[J1: Surface/WayType, SAC/MTB, Ritm 5 Trepte, Off-Grid & Sens Invers]
        │  (furnizează /valhalla/trace-attributes, RouteTypedSpan, FitnessPaceLevel,
        │   SegmentState.offGrid, WrongDirectionDetector)
        ▼
[J2: Buclă, POI Montane în Planner, Multi-Day DP & Meteo Decalat]
        │  (adaugă closeLoop/outAndBack, PlannerPoiService, MultiDayStageSplitter,
        │   RouteWeatherTimelineService integrat cu FitnessPaceLevel)
        ▼
[J3: Migrare Go 1793800000, Highlights, Trail View Sezonier & Sezonalitate]
        │  (adaugă colecțiile & rutele Go, TrailViewLayer, EXIF <= 50m post-tură,
        │   TrailSeasonalityCalculator pe 12 luni)
        ▼
[J4: Wake-for-Turns, Live Climbs, Offline Granular/Delta, Wearables & Pin Discovery]
           (adaugă ScreenTimeoutMode izolat de SOS, ClimbSegmentDetector,
            ReturnToStartDetector, OfflineDownloadProfile + <rte> + Drop-Pin Trails)
```

**Reguli pentru execuția cu `/swarm` pe `workspace:"inherit"`:**
- **Step 0** al fiecărui sub-val rulează întotdeauna **primul, pe un singur worker** (ARB-uri + `flutter gen-l10n` + eventuală migrare Go / model Freezed / rută GoRouter).
- În interiorul fiecărui sub-val, doar task-urile din **Batch A** (cu fișiere complet disjuncte) rulează în paralel (max 3 workeri simultan).
- Orice fișier partajat între task-uri (`route_planner_screen.dart`, `route_anchor_provider.dart`, `route_anchor_list_tab.dart`, `navigation_screen.dart`, `trail_panel.dart`, `voice_cue_planner.dart`) are **sloturi secvențiale explicite** în **Batch B** ca să nu existe niciodată editări concurente pe același fișier în `workspace:"inherit"`.

---

## 4. Task Triage Table (16 Task-uri)

| Task ID | Sub-val | Titlu | Complexitate | Model Swarm | Risc | Dependențe | Estimare |
|---|---|---|---|---|---|---|---|
| `J1-1` | J1 | `RouteSurfaceWaytypeAnalyzer`, `SAC T1–T6`/`MTB S0–S5` & `/valhalla/trace-attributes` | L | `high` | Mediu | `Step 0 (J1)` | 4–5h |
| `J1-2` | J1 | `FitnessPaceLevel` (5 trepte), Plafon `maxSacGrade` & Localizare Planner | M | `std` | Scăzut | `Step 0 (J1)` | 3h |
| `J1-3` | J1 | `SegmentState.offGrid`, `OffGridSegmentSheet` & Anunț Vocal Off-Grid | L | `high` | Mediu | `J1-1`, `J1-2`, `J1-4` | 4h |
| `J1-4` | J1 | `WrongDirectionDetector` (anti-hairpin) & Inversare 1-Tap în Navigație | L | `high` | Mediu | `Step 0 (J1)` | 4h |
| `J2-1` | J2 | `closeLoop()`, `makeOutAndBack()` & `RouteAlertsBanner` | M | `std` | Scăzut | `Step 0 (J2)` | 2.5–3h |
| `J2-2` | J2 | `PlannerPoiService` (Cabane, Izvoare, CFR, Salvamont) & Inserare Ocol Minim | L | `std` | Mediu | `Step 0 (J2)` (+ slot după `J2-1`) | 4h |
| `J2-3` | J2 | `MultiDayStageSplitter` DP, `MultiDayPlanStore` & `MultiDayPlannerScreen` | XL | `high` | Ridicat | `Step 0 (J2)` (+ slot după `J2-1`) | 5–6h |
| `J2-4` | J2 | `RouteWeatherTimelineService` (4 Checkpoint-uri Decalate) & `RouteWeatherStrip` | M | `std` | Scăzut | `Step 0 (J2)`, `J1-2` (+ slot după `J2-2`) | 3h |
| `J3-1` | J3 | Backend Go `trail_highlights.go` + `TrailHighlightsRepository` Offline-First | XL | `high` | Ridicat | `Step 0 (J3)` | 5–6h |
| `J3-2` | J3 | `TrailViewLayer`, `TrailViewViewerSheet` pe Sezoane & `TrailHighlightsSection` | L | `std` | Mediu | `J3-1` | 4h |
| `J3-3` | J3 | `PostTourHighlightScanner` (EXIF `<= 50 m`) & Wizard Post-Tură / Pin Rapid | M | `std` | Scăzut | `J3-1` | 3h |
| `J3-4` | J3 | `TrailSeasonalityCalculator` (12 Luni + Prior Alpin) & `TrailSeasonalityCard` | M | `std` | Scăzut | `Step 0 (J3)` (+ slot `trail_panel` după `J3-2`) | 2.5–3h |
| `J4-1` | J4 | `ScreenTimeoutMode.wakeForTurns` (Kotlin/Swift izolat de SOS) & `TurnScreenWakeController` | L | `high` | Ridicat | `Step 0 (J4)` | 4–5h |
| `J4-2` | J4 | `ClimbSegmentDetector`, `NavLiveClimbCard` Auto-Drawer & `ReturnToStartDetector` | L | `high` | Mediu | `Step 0 (J4)` (+ slot nav după `J4-1`) | 4–5h |
| `J4-3` | J4 | `OfflineDownloadProfile` Granular, `syncMassifDelta`, Watch `<rte>` & Wear OS | L | `std` | Mediu | `Step 0 (J4)` | 4h |
| `J4-4` | J4 | Drop-Pin „Trasee de Aici” (`MapScreen`), Badge Dual-Difficulty & Polish UX | M | `std` | Scăzut | `Step 0 (J4)`, `J1-1`, `J1-2` | 3h |

---

## 5. Ownership Tables Disjuncte per Sub-Val (Pregătite pentru `/swarm` pe `workspace:"inherit"`)

### Sub-Val J1 (Routing, Surface/WayType, Ritm & Recuperare)
- **Step 0 (unic înainte de J1):** `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`, `app/lib/util/navigation/smart_outdoor_prefs_store.dart`, `app/test/util/navigation/smart_outdoor_prefs_store_test.dart`.
- **Batch A (paralel: `J1-1`, `J1-2`, `J1-4`):**
  - **`J1-1` (`high`):** `web/src/lib/models/api/valhalla_trace_attributes_schema.ts` *(nou)*, `web/src/routes/api/v1/valhalla/trace-attributes/+server.ts` *(nou)*, `web/src/routes/api/v1/valhalla/trace-attributes/trace_attributes.test.ts` *(nou)*, `app/lib/util/route/route_surface_waytype_analyzer.dart` *(nou)*, `app/lib/components/trail/surface_breakdown_bar.dart`, `app/lib/models/route_anchor.dart`, `app/lib/provider/route_anchor_provider.dart`, `app/test/util/route/route_surface_waytype_analyzer_test.dart` *(nou)*.
  - **`J1-2` (`std`):** `app/lib/models/route_travel_bucket.dart`, `app/lib/components/route_planner/settings_tab.dart`, `app/lib/components/route_planner/route_anchor_sheet.dart`, `app/lib/util/route/route_intelligence_analyzer.dart`, `app/lib/util/route/trip_assistant_scorer.dart`, `app/lib/util/navigation/eta_calculator.dart`, `app/lib/components/trail/page/trail_time_card.dart`, `app/test/util/route/fitness_pace_test.dart` *(nou)*.
  - **`J1-4` (`high`):** `app/lib/util/navigation/wrong_direction_detector.dart` *(nou)*, `app/lib/components/navigation/route_reverse_banner.dart` *(nou)*, `app/lib/services/navigation/nav_track_progress_controller.dart`, `app/lib/routes/navigation_screen.dart`, `app/lib/util/navigation/voice_cue_planner.dart`, `app/test/util/navigation/wrong_direction_detector_test.dart` *(nou)*.
- **Batch B (secvențial după Batch A):**
  - **`J1-3` (`high`):** `app/lib/components/route_planner/off_grid_segment_sheet.dart` *(nou)*, `app/lib/components/map/route_segment_layer.dart`, `app/lib/util/route/segment.dart`, `app/lib/routes/route_planner_screen.dart`, `app/lib/models/route_anchor.dart` *(slot J1-3)*, `app/lib/provider/route_anchor_provider.dart` *(slot J1-3)*, `app/lib/util/navigation/voice_cue_planner.dart` *(slot J1-3)*, `app/test/components/route_planner/off_grid_segment_sheet_test.dart` *(nou)*.

### Sub-Val J2 (Planner Avansat, POI, Multi-Day & Meteo)
- **Step 0 (unic înainte de J2):** `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`, `app/lib/provider/router_provider.dart` *(rută `/planner/multi-day`)*.
- **Batch A (paralel: `J2-1` complet + core-urile disjuncte `J2-2`, `J2-3`, `J2-4`):**
  - **`J2-1` (`std`):** `app/lib/provider/route_anchor_provider.dart`, `app/lib/components/route_planner/route_anchor_list_tab.dart`, `app/lib/components/route_planner/route_alerts_banner.dart` *(nou)*, `app/lib/routes/route_planner_screen.dart` *(slot J2-1)*, `app/test/provider/route_anchor_loop_test.dart` *(nou)*.
  - **`J2-2` (core, `std`):** `app/lib/services/trail_nearby_places_service.dart`, `app/lib/services/planner_poi_service.dart` *(nou)*, `app/lib/components/route_planner/planner_poi_overlay.dart` *(nou)*, `app/test/services/planner_poi_service_test.dart` *(nou)*.
  - **`J2-3` (core, `high`):** `app/lib/util/route/multi_day_stage_splitter.dart` *(nou)*, `app/lib/util/route/multi_day_plan_store.dart` *(nou)*, `app/lib/routes/multi_day_planner_screen.dart` *(nou)*, `app/test/util/route/multi_day_stage_splitter_test.dart` *(nou)*.
  - **`J2-4` (core, `std`):** `app/lib/services/route_weather_timeline_service.dart` *(nou)*, `app/lib/components/trail/route_weather_strip.dart` *(nou)*, `app/lib/components/trail/trail_panel.dart` *(slot J2-4)*, `app/test/services/route_weather_timeline_service_test.dart` *(nou)*.
- **Batch B (paralel după `J2-1`):**
  - **`J2-2` (slot după `J2-1`):** `app/lib/provider/route_anchor_provider.dart` *(slot J2-2: `insertAnchorAtIndex`)*, `app/lib/routes/route_planner_screen.dart` *(slot J2-2)*.
  - **`J2-3` (slot după `J2-1`):** `app/lib/components/route_planner/route_anchor_list_tab.dart` *(slot J2-3)*.
- **Batch C (secvențial după `J2-2`):**
  - **`J2-4` (slot după `J2-2`):** `app/lib/routes/route_planner_screen.dart` *(slot J2-4)*.

### Sub-Val J3 (Highlights, Trail View & Sezonalitate)
- **Step 0 (unic înainte de J3):** `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`, `db/migrations/1793800000_trail_highlights_and_trailview.go` *(nou)*, `db/migrations/1793800000_trail_highlights_and_trailview_test.go` *(nou)*.
- **Batch A (după Step 0):**
  - **`J3-1` (`high`):** `db/routes/trail_highlights.go` *(nou)*, `db/routes/trail_highlights_test.go` *(nou)*, `db/routes/trail_live_public.go`, `app/lib/models/trail_highlight.dart` *(nou)*, `app/lib/services/trail_highlights_repository.dart` *(nou)*, `app/test/services/trail_highlights_repository_test.dart` *(nou)*.
  - **`J3-4` (core paralel, `std`):** `app/lib/util/trail/trail_seasonality_calculator.dart` *(nou)*, `app/lib/components/trail/page/trail_seasonality_card.dart` *(nou)*, `app/test/util/trail/trail_seasonality_calculator_test.dart` *(nou)*.
- **Batch B (paralel după `J3-1`: `J3-2` și `J3-3`):**
  - **`J3-2` (`std`):** `app/lib/components/map/trail_view_layer.dart` *(nou)*, `app/lib/components/trail/trail_view_viewer_sheet.dart` *(nou)*, `app/lib/components/trail/trail_highlights_section.dart` *(nou)*, `app/lib/routes/trail_detail_map_screen.dart`, `app/lib/routes/route_planner_screen.dart` *(slot J3-2)*, `app/lib/components/trail/trail_panel.dart` *(slot J3-2)*, `app/test/components/trail/trail_view_viewer_sheet_test.dart` *(nou)*.
  - **`J3-3` (`std`):** `app/lib/util/tour/post_tour_highlight_scanner.dart` *(nou)*, `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart` *(nou)*, `app/lib/routes/tour_done_screen.dart` *(slot J3-3)*, `app/lib/routes/navigation_screen.dart` *(slot J3-3)*, `app/test/util/tour/post_tour_highlight_scanner_test.dart` *(nou)*.
- **Batch C (secvențial după `J3-2`):**
  - **`J3-4` (slot montare):** `app/lib/components/trail/trail_panel.dart` *(slot J3-4)*.

### Sub-Val J4 (Wake-for-Turns, Live Climbs, Offline Granular/Delta & Pin Discovery)
- **Step 0 (unic înainte de J4):** `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`.
- **Batch A (paralel: `J4-1`, `J4-2` core, `J4-3`, `J4-4`):**
  - **`J4-1` (`high`):** `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt`, `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt` *(fără `applySosLockScreen`)*, `app/ios/Runner/MountainMotionPlugin.swift`, `app/lib/services/power/mountain_motion_channel.dart`, `app/lib/util/navigation/turn_screen_wake_controller.dart` *(nou)*, `app/lib/routes/settings_notifications_screen.dart`, `app/lib/components/navigation/nav_status_strip.dart`, `app/lib/routes/navigation_screen.dart` *(slot J4-1)*, `app/test/util/navigation/turn_screen_wake_controller_test.dart` *(nou)*.
  - **`J4-2` (core, `high`):** `app/lib/util/navigation/climb_segment_detector.dart` *(nou)*, `app/lib/util/navigation/return_to_start_detector.dart` *(nou)*, `app/lib/components/navigation/nav_live_climb_card.dart` *(nou)*, `app/test/util/navigation/climb_segment_detector_test.dart` *(nou)*, `app/test/util/navigation/return_to_start_detector_test.dart` *(nou)*.
  - **`J4-3` (`std`):** `app/lib/services/massif_offline_pack_service.dart`, `app/lib/services/tile_repository_manager.dart`, `app/lib/routes/settings_offline_regions_screen.dart`, `app/lib/util/gpx/watch_gpx_exporter.dart`, `app/lib/services/navigation/nav_lock_screen_presenter.dart`, `app/test/services/massif_delta_sync_test.dart` *(nou)*, `app/test/util/gpx/watch_gpx_exporter_course_points_test.dart` *(nou)*.
  - **`J4-4` (`std`):** `app/lib/components/map/drop_pin_nearby_trails_sheet.dart` *(nou)*, `app/lib/routes/map_screen.dart`, `app/lib/components/trail/page/trail_stats_row.dart`, `app/lib/components/trail/trail_panel.dart` *(slot J4-4)*, `app/lib/components/route_planner/route_anchor_sheet.dart` *(slot J4-4)*, `app/test/components/map/drop_pin_nearby_trails_sheet_test.dart` *(nou)*.
- **Batch B (secvențial după `J4-1`):**
  - **`J4-2` (slot integrare nav):** `app/lib/components/navigation/nav_elevation_panel.dart`, `app/lib/components/navigation/nav_stats_sheet.dart`, `app/lib/routes/navigation_screen.dart` *(slot J4-2 după J4-1)*.

---

## 6. Sumar Decizii Owner (`DJ-1..DJ-16`) & Contracte (`CJ-1..CJ-12`)

Toate specificațiile de interfețe, enum-uri, formule matematice, endpoint-uri și compromisuri tehnice sunt în [`00-contracts-and-decisions.md`](./2026-11-24-wave-j/00-contracts-and-decisions.md):
- **Decizii cheie (default-uri recomandate):**
  - `DJ-1`/`DJ-2`: Surface/WayType/SAC hibrid (`/valhalla/trace-attributes` + fallback DEM offline) cu dificultate duală `F1–F3` + `SAC T1–T6` / `MTB S0–S5`.
  - `DJ-3`: 5 niveluri `FitnessPaceLevel` (`1.28× / 1.11× / 1.00× / 0.88× / 0.78×`) propagate și în calculul apusului + `EtaCalculator`.
  - `DJ-4`: Segment blocat -> sheet cu 3 alegeri explicite (`Pe poteca apropiată`, `Continuă direct off-grid`, `Mută punctul`).
  - `DJ-5`: Sens invers detectat după `>= 4` fix-uri și `<= -60 m` progres cu gardă anti-hairpin `25 m`.
  - `DJ-8`: Multi-Day DP pe efort echivalent (`distKm + gainM/100`) cu snap prioritar la cabane/refugii (`<= 1.2 km`, `±25%`).
  - `DJ-10`: `gps_verified` setat exclusiv server-side în Go, tips `>= 4` cuvinte, auto-hide la `3` raportări, strip EXIF pe client.
  - `DJ-11`: `ScreenTimeoutMode.wakeForTurns` Android (WakeLock `<= 18 s` izolat de SOS) / iOS (`isIdleTimerDisabled` + notificare time-sensitive background).
  - `DJ-12`/`DJ-13`: Urcări `>= 80 m D+`, `>= 5%`, `>= 400 m`; Return-to-Start armat după `>= 1.5 km` și declanșat la `<= 60 m` + `180 s` staționare.
  - `DJ-14`/`DJ-15`: `OfflineDownloadProfile` granular + delta sync + `<rte>`/`<sym>` Garmin/COROS/Suunto + Wear OS `WearableExtender`.

---

## 7. Reguli Obligatorii de Execuție

1. **ARB-urile se editează exclusiv în Step 0** al fiecărui sub-val (`app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`), urmat de `flutter gen-l10n` din `app/`. Zero coliziuni de chei și zero diacritice omise în `app_ro.arb`.
2. **Stare Riverpod 3:** orice provider NOU se scrie ca `Notifier` / `NotifierProvider` / `Provider` simplu (zero `StateProvider`).
3. **Zero ObjectBox schema churn:** toate setările noi se salvează în `SmartOutdoorPrefsStore` (`smart_outdoor_prefs.json`), iar itinerariile Multi-Day în `MultiDayPlanStore` (`multi_day_plans.json`, atomic `tmp + rename`).
4. **Hard Boundaries:** `app/lib/services/sos/**` și `app/lib/services/ble/**` sunt read-only; `applySosLockScreen` din `MainActivity.kt` rămâne neatins; nu se rulează `pod install`; fără `git commit` / `git push`.
5. **TDD-First obligatoriu:** fiecare task scrie mai întâi testele unitare / widget / Go / Vitest și rulează suita completă la final de task și sub-val.

---

## 8. Progress Taskbar & Sub-Documente

```text
Wave J Progress:
[x] J1 Routing & Recovery   [████] (J1-1 .. J1-4) -> ./2026-11-24-wave-j/j1-routing-waytypes-fitness-and-recovery.md
[x] J2 Planner & Multi-Day  [████] (J2-1 .. J2-4) -> ./2026-11-24-wave-j/j2-advanced-planner-multiday-and-weather.md
[x] J3 Highlights & TrailVw [████] (J3-1 .. J3-4) -> ./2026-11-24-wave-j/j3-highlights-trailview-and-seasonality.md
[x] J4 Wake, Climbs & Sync  [████] (J4-1 .. J4-4) -> ./2026-11-24-wave-j/j4-wake-turns-climbs-offline-and-ux.md
```

### Navigare directă
- [00. Contracte, Decizii Owner & Inventar ARB](./2026-11-24-wave-j/00-contracts-and-decisions.md)
- [Sub-Val J1: Routing Surface/WayType, SAC/MTB, Ritm 5 Trepte & Recuperare](./2026-11-24-wave-j/j1-routing-waytypes-fitness-and-recovery.md)
- [Sub-Val J2: Planificare Avansată, POI, Multi-Day DP & Meteo Decalat](./2026-11-24-wave-j/j2-advanced-planner-multiday-and-weather.md)
- [Sub-Val J3: Highlights Comunitare, Trail View pe Sezoane & Sezonalitate](./2026-11-24-wave-j/j3-highlights-trailview-and-seasonality.md)
- [Sub-Val J4: Wake-for-Turns, Live Climbs, Offline Granular/Delta & Pin Discovery](./2026-11-24-wave-j/j4-wake-turns-climbs-offline-and-ux.md)
