# Wave K — Slopes Winter, Ski-Touring & Telemetry Upgrade (Master Plan)

> **For agentic workers:** Acest master plan coordonează 4 sub-valuri secvențiale (`K1 -> K2 -> K3 -> K4`) împărțite în 16 task-uri atomice. Citește obligatoriu [`00-contracts-and-decisions.md`](./2026-11-26-wave-k/00-contracts-and-decisions.md) înainte de orice editare și respectă strict Ownership Tables și Step 0 ARB. **Restricții absolute:** nu modifica fișiere sub `app/lib/services/sos/**` sau `app/lib/services/ble/**`, nu atinge `applySosLockScreen` în `MainActivity.kt`, nu modifica `app/pubspec.yaml`, `local_settings_entity.dart` sau `objectbox-model.json`, nu rula `pod install` și nu face `git commit` / `git push` fără acord explicit.

**Goal:** Extinderea **Wanderer (post-Wave J)** pentru sezonul de iarnă, schi de tură/alpin și analiză post-tură de nivel premium — integrând **clean-room** avantajele reale ale **Slopes `v2026.18`** peste fundația noastră superioară de siguranță montană din Carpați (BLE Mesh SOS, Salvamont RO, GSM Viewshed, pante avalanșă offline DEM, `OffTrailRouter` A*, `RouteSurfaceWaytypeAnalyzer`, `MultiDayStageSplitter` DP).

**Architecture:** Reimplementare clean-room în 4 sub-valuri secvențiale (`K1..K4`), zero dublări Wave I/J, zero pachete noi `pubspec.yaml`:
1. **`K1` (Schi de Tură, Segmentare Automată & Timeline Editor):** `ActivitySegmentClassifier` (`ascentHike`, `ascentSkinning`, `descentRun`, `lift`, `pause`, `vehicleDrive` chiar și mid-track), `TrackTimelineEditorEngine`/`Sheet` (`Split`, `Reclassify`, `Remove`), `ActivitySportMode` (`Hiking/SkiTouring/AlpineSki/Snowboard/Snowshoe`, calorii `1.8×` pe zăpadă, `SkiTouringStatsStrip`), `DriveAwayReminderDetector` + notificare ID `51`.
2. **`K2` (Verdict Zăpadă „How It Rides”, Ferestre Meteo & Expunere Avalanșă):** migrare unică Go `1793900000` + `trail_surface_verdict.go` (`72h` decay + fuziune `MountainWeatherDto` + prag colțari `DK-14`), `DayPeriodWeatherAggregator` (`4` ferestre zilnice + alertă îngheț nocturn / vânt `>= 55 km/h`), `RouteAvalancheExposureAnalyzer` (`metersIn30PlusDeg`, `maxSlopeDeg`, expoziție cardinală pe `DemTileGrid` offline), `TrailHowItRidesCard`.
3. **`K3` (3D Track Replay, Compare Side-by-Side & Winter Recap Card):** `TrackReplayEngine` (`1×/2×/4×`, `skipLiftsAndPauses`) + `TrackReplayHeatmapLayer` (viteză/pantă) + `TrackReplayPlayerSheet` în `TrailDetailMapScreen`; `ActivityCompareEngine` + `TugOfWarStatBar` + `CompareActivitiesScreen` (`/journal/compare`); mod iarnă în `HikeRecapCard` păstrând `trimTrackEndsForPrivacy` `500 m`.
4. **`K4` (Planned Trips + Grup Live 1-Tap, Sezon Year-to-Date & Auto-Update Offline):** `planned_trips.go` + legătură 1-tap `activate-group` la `trail_live_groups.go` + `PlannedTripsScreen` (`/trips`), `SeasonComparisonCalculator` (implicit YTD `Până la <data>` vs Tot sezonul + streak + zile iarnă) + `JournalSeasonComparisonCard`, `OfflineAutoUpdateCoordinator` (`wifiOnly`/`wifiAndCellular`/`manual`, `>= 24h` throttle -> `syncMassifDelta` & `updateAllOutdatedRegions`).

**Tech Stack:** Flutter `^3.13.0` (`flutter_riverpod: ^3.3.1` exclusiv `Notifier`/`NotifierProvider`/`Provider` — zero `StateProvider`), `maplibre: 0.3.7`, `fl_chart: ^1.2.0`, `gpx: ^2.3.0`, `dio: ^5.9.2`, `go_router`, `flutter_local_notifications: ^18.0.0`, `share_plus: ^12.0.2`, Go PocketBase (`db/migrations/`, `db/routes/`).

**Sursă clean-room analizată (audit static read-only REA, fără copiere de cod, resurse, chei API sau endpoint-uri private):**
- APK: `/Users/grigoreursu/Downloads/Slopes ski v2026.18 (PREMIUM).apk` (`com.consumedbycode.slopes`, `versionName: "2026.18"`, `versionCode: 3466`, `minSdk: 26`, `targetSdk: 36`, SHA-256 `925ce208b11baa2ac9910e88046ab7ff9c72a26d277864e9fb9fb071fd8862eb`).
- Inventar static verificat: `4` fișiere DEX (`1.267` clase `com.consumedbycode.slopes.*`), `48` componente manifest (`17` activity, `1` alias, `17` service, `9` receiver, `4` provider), `2.445` resurse decodate, `libmapbox-common.so`, `libmapbox-maps.so`, `libnative-lib.so`, `librenderscript-toolkit.so`.

---

## 1. Matrice Comparativă: `Slopes v2026.18` vs `Wanderer (post-Wave J)`

| Domeniu | Ce are Slopes `v2026.18` (evidență statică clean-room) | Ce are Wanderer post-Wave J (verificat în cod) | Avantaj unic Wanderer (Carpați) | Ce aduce Wave K (depășire clean-room) |
|---|---|---|---|---|
| **1. Segmentare Urcare / Coborâre / Instalație / Mașină** | `location.vo` (`SegmentProcessor`, `ClusterDetector`, `DriveDetector`, `SegmentLiftMatchData`), avertisment telescaun + alertă condus | `GpsTrackCropper` (`gps_track_cropper.dart`) detectează doar `VehicleTailSuggestion` la final; fără clasificare `Run`/`Lift`/`VehicleDrive` mid-track | Funcționează 100% offline pe orice masiv, fără baze de stațiuni comerciale | **`K1-1` & `K1-4`**: `ActivitySegmentClassifier` (`ascentSkinning`, `descentRun`, `lift`, `pause`, `vehicleDrive`) + `DriveAwayReminderDetector` (notificare ID `51`) |
| **2. Timeline Editor post-tură** | `TimelineEditorFragment`, `SegmentOverride` (`Split`, elimină mașina, reclasifică `Lift <-> Run <-> Hike`) | `TrackCropSheet` (`track_crop_sheet.dart`) face doar crop simplu `[start..end]` | Crop privacy automat `500 m` (`trimTrackEndsForPrivacy`) în `HikeRecapCard` | **`K1-2`**: `TrackTimelineEditorEngine` + `TrackTimelineEditorSheet` (`Split`, `Reclassify`, `Exclude`, Reset non-distructiv) |
| **3. Sporturi de iarnă & Calorii zăpadă** | `Skiing`, `Snowboarding`, `Splitboard`, `Telemark`, `Backcountry`, `Snowshoe` | `CalorieEstimator` (`calorie_estimator.dart:12`) are `TerrainFactor.snow(1.8)` neexpus pe profil iarnă în `TrailSourceSelectScreen` | Calcul Pandolf cu greutate rucsac + profil viteză 5 trepte `FitnessPaceLevel` | **`K1-3`**: `ActivitySportMode` + `SkiTouringStatsStrip` (coborâri, `D-`, viteză max, sfat telescaun, calorii `1.8×`) |
| **4. Verdict zăpadă „How It Rides” & Ferestre Meteo** | `WeatherRides`, `FirmnessSliderView` (`Powder/Packed/Granular/Icy/Wet`), 4 ferestre (`Overnight/Morning/Midday/Afternoon`) — **limitat la stațiuni** | `MountainWeatherDto` (`mountain_weather.go:44-48`) calculează `FreezingOnTrail`, `SnowDepthCm`, `Rain3dMm`, `RidgeWindSeverity`; `TrailTodayStrip` are doar rapoarte generale | Funcționează pe **orice traseu montan sau gol alpin**, nu doar în stațiuni de schi | **`K2-1..K2-3`**: `trail_surface_verdict.go` (`72h` decay + vreme) + `TrailHowItRidesCard` (avertisment colțari `DK-14`) + `TrailDayPeriodsCard` |
| **5. Avalanșă & Expunere Pante** | Porți backcountry `GateItem` & `AmenityItem` în stațiuni, fără calcul DEM pe rută | Overlay raster `TerrainRasterRenderer` (`terrain_raster_renderer.dart:75-170`, benzi `27–50°+`) + simulator umbră solară (`terrain_overlay_controls.dart`) | **Offline 100% pe DEM** fără date proprietare de resort | **`K2-4`**: `RouteAvalancheExposureAnalyzer` & `AvalancheExposureSummaryBanner` (`metersIn30PlusDeg`, `maxSlopeDeg`, orientare `N/NE/...`) |
| **6. 3D Replay cu Speed Heatmap & Skip Lifts** | `TimelineMovementStripView` + replay 3D cu speed heatmap + `Skip Lifts in Playback Mode` | `TrailFlyoverController` (`trail_flyover_controller.dart`) face flyover fix de `15 s` fără viteză/pantă și fără skip pauze/instalații | Control smooth cameră 3D `flyoverCameraForProgress` independent de Mapbox comercial | **`K3-1` & `K3-2`**: `TrackReplayEngine` (`1×/2×/4×`, skip `lift`/`pause`) + `TrackReplayHeatmapLayer` + `TrackReplayPlayerSheet` |
| **7. Comparație Ture & Winter Recap** | `CompareRunsFragment` (`VsTugOfWarLine`, `FriendVersusStatItem`), `MadeWithSlopesView` | `HikeRecapCard` (`hike_recap_card.dart`) fără comparare între două ture și fără statistici iarnă (`coborâri`, `D-`, `max km/h`) | Protecție automată adresă/parcare (`trimTrackEndsForPrivacy` `500 m`) | **`K3-3` & `K3-4`**: `ActivityCompareEngine`, `TugOfWarStatBar`, `CompareActivitiesScreen` + mod iarnă în `HikeRecapCard` |
| **8. Planned Trips & Sezon Year-to-Date** | `CraftTripFragment` + activare automată location sharing, `SeasonComparisonItem` (`Through <date>`) | `trail_live_groups.go` are grupuri ad-hoc 12h; `journal_screen.dart` are doar `kmByYear` fără YTD sau streak | Grupuri compatibile și cu **BLE Mesh offline** (`offline_group_upgrade.dart`) | **`K4-1..K4-3`**: `planned_trips.go` + 1-tap `activate-group` + `PlannedTripsScreen` + `SeasonComparisonCalculator` (YTD + streak + zile iarnă) |
| **9. Auto-Update Hărți Offline** | `OfflineCheckForUpdatesWorker` cu politică `Wi-Fi Only` / `Wi-Fi + Cellular` / `Never` | `MassifOfflinePackService.syncMassifDelta` & `TileRepositoryManager.updateAllOutdatedRegions` necesită apăsare manuală | Pachete inteligente pe `32` masive Carpați + delta sync per traseu | **`K4-4`**: `OfflineAutoUpdateCoordinator` (verificare silențioasă `>= 24h` pe politica aleasă) în `SettingsOfflineRegionsScreen` |

---

## 2. Gap-uri Concrete Post-Wave J Acoperite în Wave K

1. **`app/lib/util/gpx/gps_track_cropper.dart` & `app/lib/components/trail/track_crop_sheet.dart`**: lipsește clasificarea intermediară (`lift`, `descentRun`, `ascentSkinning`, `vehicleDrive` mid-track) și posibilitatea de `Split` / `Reclassify` / `Remove` pe segmente individuale. **Rezolvat în `K1-1`, `K1-2`.**
2. **`app/lib/routes/trail_source_select_screen.dart` & `app/lib/util/health/calorie_estimator.dart`**: modul iarnă/schi și `TerrainFactor.snow(1.8)` nu au selector dedicat înainte de pornirea turei și lipsește detectorul de condus auto `>= 36 km/h` separat de `ReturnToStartDetector`. **Rezolvat în `K1-3`, `K1-4`.**
3. **`app/lib/components/trail/page/trail_today_strip.dart` & `db/services/env/mountain_weather.go`**: lipsesc scorul sintetic „Cum se parcurge” (`Powder..Icy`) cu decay `72h` + colțari, blocarea pe 4 ferestre zilnice (`Overnight/Morning/Midday/Afternoon`) și rezumatul numeric al pantelor `>= 30°` per traseu din `DemTileGrid`. **Rezolvat în `K2-1..K2-4`.**
4. **`app/lib/util/map/trail_flyover_controller.dart` & `app/lib/components/trail/hike_recap_card.dart`**: flyover-ul de 15 s nu redă viteză/pantă și nu sare peste pauze/telescaune; cardul recap nu are mod schi/iarnă; lipsește compararea side-by-side între două ture. **Rezolvat în `K3-1..K3-4`.**
5. **`db/routes/trail_live_groups.go`, `app/lib/routes/journal_screen.dart` & `app/lib/services/massif_offline_pack_service.dart`**: lipsesc ieșirile planificate în avans cu legătură 1-tap la grupul live, comparația de sezon Year-to-Date (`Până la azi`), și politica automată de update offline (`Wi-Fi Only` / `Wi-Fi + Date` / `Manual`). **Rezolvat în `K4-1..K4-4`.**

---

## 3. Ordine de Execuție & Strategie `/swarm` pe `workspace:"inherit"`

Ordinea la nivel de sub-val este strict secvențială (`K1 -> K2 -> K3 -> K4`):
- **Step 0** al fiecărui sub-val rulează întotdeauna **primul, pe un singur worker** (ARB + `flutter gen-l10n` + eventuală migrare Go / rută GoRouter / `SmartOutdoorPrefsStore`).
- **Batch A** conține doar task-uri cu fișiere 100% disjuncte (rulează paralel).
- **Batch B** integrează ecranele/fișierele partajate (`tour_done_screen.dart`, `navigation_screen.dart`, `trail_panel.dart`, `trail_detail_map_screen.dart`, `planned_trips_screen.dart`) secvențial după Batch A.

---

## 4. Task Triage Table (16 Task-uri)

| Task ID | Sub-val | Titlu | Complexitate | Model Swarm | Risc | Dependențe | Estimare |
|---|---|---|---|---|---|---|---|
| `K1-1` | K1 | `ActivitySegmentClassifier` (Run / Lift / Skinning / Pause / Vehicle) | L | `high` | Mediu | `Step 0 (K1)` | 4h |
| `K1-2` | K1 | `TrackTimelineEditorEngine` & `TrackTimelineEditorSheet` (`Split/Reclassify/Remove`) | L | `high` | Mediu | `K1-1` | 4h |
| `K1-3` | K1 | `WinterSportMode` în Start Tură, Calorii Zăpadă & `SkiTouringStatsStrip` | M | `std` | Scăzut | `Step 0 (K1)` | 2.5–3h |
| `K1-4` | K1 | `DriveAwayReminderDetector` (36 km/h `>= 45s`) & Integrare Nav `K1` | M | `std` | Scăzut | `Step 0 (K1)` (+ slot nav după `K1-1`, `K1-3`) | 3h |
| `K2-1` | K2 | Backend `trail_surface_verdict.go` (`72h` decay) & `SurfaceVerdictRepository` | XL | `high` | Ridicat | `Step 0 (K2)` | 5h |
| `K2-2` | K2 | `DayPeriodWeatherAggregator` (4 Ferestre) & `TrailDayPeriodsCard` | M | `std` | Scăzut | `Step 0 (K2)` | 2.5–3h |
| `K2-3` | K2 | `TrailHowItRidesCard` & Integrare `TrailPanel`/`TourDone`/`RoutePlanner` | M | `std` | Scăzut | `K2-1`, `K2-2`, `K2-4` | 3h |
| `K2-4` | K2 | `RouteAvalancheExposureAnalyzer` (`>= 30°` + aspect pe DEM) & Banner | L | `high` | Mediu | `Step 0 (K2)` | 3.5–4h |
| `K3-1` | K3 | `TrackReplayEngine` (`Skip Lifts & Pauses`) & `TrackReplayHeatmapLayer` | L | `high` | Mediu | `Step 0 (K3)`, `K1-1` | 4h |
| `K3-2` | K3 | `TrackReplayPlayerSheet` & Montare în `TrailDetailMapScreen` | M | `std` | Scăzut | `K3-1` | 3h |
| `K3-3` | K3 | `ActivityCompareEngine`, `TugOfWarStatBar` & `CompareActivitiesScreen` | L | `std` | Scăzut | `Step 0 (K3)` | 4h |
| `K3-4` | K3 | Mod Schi/Iarnă în `HikeRecapCard` (cu Privacy Crop `500 m` intact) | M | `std` | Scăzut | `Step 0 (K3)` | 2.5h |
| `K4-1` | K4 | Backend `planned_trips.go` (1-tap `activate-group`) & `PlannedTripsRepository` | XL | `high` | Ridicat | `Step 0 (K4)` | 5h |
| `K4-2` | K4 | `PlannedTripsScreen` (Upcoming/Past, Invitații, Activare Grup Live) | M | `std` | Scăzut | `K4-1` | 3h |
| `K4-3` | K4 | `SeasonComparisonCalculator` (Year-to-Date + Streak) & `JournalScreen` | L | `std` | Scăzut | `Step 0 (K4)`, `K3-3` | 3.5h |
| `K4-4` | K4 | `OfflineAutoUpdateCoordinator` (`Wi-Fi`/`Celular`/`Manual`) & Settings UI | M | `std` | Mediu | `Step 0 (K4)` | 3h |

---

## 5. Ownership Tables Disjuncte per Sub-Val (Pregătite pentru `/swarm` pe `workspace:"inherit"`)

### Sub-Val K1 (Mod Schi de Tură, Segmentare Automată & Timeline Editor)
- **Step 0 (unic înainte de K1):** `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`, `app/lib/util/navigation/smart_outdoor_prefs_store.dart`, `app/lib/services/nav_alert_notification_service.dart`, `app/test/util/navigation/smart_outdoor_prefs_store_test.dart`.
- **Batch A (paralel: `K1-1`, `K1-3`, `K1-4 core`):**
  - **`K1-1` (`high`):** `app/lib/util/gpx/activity_segment_classifier.dart` *(nou)*, `app/test/util/gpx/activity_segment_classifier_test.dart` *(nou)*.
  - **`K1-3` (`std`):** `app/lib/components/navigation/ski_touring_stats_strip.dart` *(nou)*, `app/lib/routes/trail_source_select_screen.dart`, `app/lib/util/health/calorie_estimator.dart`, `app/test/components/navigation/ski_touring_stats_strip_test.dart` *(nou)*.
  - **`K1-4` (core, `std`):** `app/lib/util/navigation/drive_away_reminder_detector.dart` *(nou)*, `app/test/util/navigation/drive_away_reminder_detector_test.dart` *(nou)*.
- **Batch B (paralel între ele după Batch A: `K1-2` și `K1-4 nav`):**
  - **`K1-2` (`high`):** `app/lib/util/gpx/track_timeline_editor.dart` *(nou)*, `app/lib/components/trail/track_timeline_editor_sheet.dart` *(nou)*, `app/lib/components/trail/track_crop_sheet.dart`, `app/lib/routes/tour_done_screen.dart` *(slot K1-2)*, `app/test/util/gpx/track_timeline_editor_test.dart` *(nou)*.
  - **`K1-4` (slot nav, `std`):** `app/lib/routes/navigation_screen.dart` *(slot K1)*, `app/lib/components/navigation/nav_stats_sheet.dart` *(slot K1)*.

### Sub-Val K2 (Verdict Zăpadă, Ferestre Meteo & Expunere Avalanșă)
- **Step 0 (unic înainte de K2):** `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`, `db/migrations/1793900000_snow_firmness_and_trips.go` *(nou)*, `db/migrations/1793900000_snow_firmness_and_trips_test.go` *(nou)*.
- **Batch A (paralel: `K2-1`, `K2-2`, `K2-4 core`):**
  - **`K2-1` (`high`):** `db/routes/trail_surface_verdict.go` *(nou)*, `db/routes/trail_surface_verdict_test.go` *(nou)*, `db/routes/trail_live_public.go` *(slot K2)*, `app/lib/models/surface_verdict.dart` *(nou)*, `app/lib/services/surface_verdict_repository.dart` *(nou)*, `app/test/services/surface_verdict_repository_test.dart` *(nou)*.
  - **`K2-2` (`std`):** `app/lib/util/weather/day_period_weather_aggregator.dart` *(nou)*, `app/lib/components/trail/trail_day_periods_card.dart` *(nou)*, `app/test/util/weather/day_period_weather_aggregator_test.dart` *(nou)*.
  - **`K2-4` (core, `high`):** `app/lib/util/navigation/route_avalanche_exposure_analyzer.dart` *(nou)*, `app/lib/components/trail/avalanche_exposure_summary_banner.dart` *(nou)*, `app/test/util/navigation/route_avalanche_exposure_analyzer_test.dart` *(nou)*.
- **Batch B (secvențial după Batch A):**
  - **`K2-3` (`std`):** `app/lib/components/trail/trail_how_it_rides_card.dart` *(nou)*, `app/lib/components/trail/trail_panel.dart` *(slot K2)*, `app/lib/routes/tour_done_screen.dart` *(slot K2)*, `app/lib/routes/route_planner_screen.dart` *(slot K2)*, `app/test/components/trail/trail_how_it_rides_card_test.dart` *(nou)*.

### Sub-Val K3 (3D Replay Heatmap, Compare Side-by-Side & Winter Recap)
- **Step 0 (unic înainte de K3):** `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`, `app/lib/provider/router_provider.dart` *(rută `/journal/compare`)*, `app/lib/routes/compare_activities_screen.dart` *(nou — schelet compilabil)*.
- **Batch A (paralel: `K3-1`, `K3-3`, `K3-4`):**
  - **`K3-1` (`high`):** `app/lib/util/map/track_replay_engine.dart` *(nou)*, `app/lib/components/map/track_replay_heatmap_layer.dart` *(nou)*, `app/test/util/map/track_replay_engine_test.dart` *(nou)*.
  - **`K3-3` (`std`):** `app/lib/util/journal/activity_compare_engine.dart` *(nou)*, `app/lib/components/journal/tug_of_war_stat_bar.dart` *(nou)*, `app/lib/routes/compare_activities_screen.dart` *(completare peste schelet Step 0)*, `app/test/util/journal/activity_compare_engine_test.dart` *(nou)*.
  - **`K3-4` (`std`):** `app/lib/components/trail/hike_recap_card.dart`, `app/test/components/trail/winter_hike_recap_card_test.dart` *(nou)*.
- **Batch B (secvențial după `K3-1`):**
  - **`K3-2` (`std`):** `app/lib/components/map/track_replay_player_sheet.dart` *(nou)*, `app/lib/routes/trail_detail_map_screen.dart` *(slot K3-2)*, `app/test/components/map/track_replay_player_sheet_test.dart` *(nou)*.

### Sub-Val K4 (Planned Trips, Sezon YTD & Auto-Update Offline)
- **Step 0 (unic înainte de K4):** `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`, `app/lib/provider/router_provider.dart` *(rută `/trips`)*, `app/lib/routes/planned_trips_screen.dart` *(nou — schelet compilabil)*.
- **Batch A (paralel: `K4-1`, `K4-3`, `K4-4`):**
  - **`K4-1` (`high`):** `db/routes/planned_trips.go` *(nou)*, `db/routes/planned_trips_test.go` *(nou)*, `db/routes/trail_live_public.go` *(slot K4)*, `app/lib/models/planned_trip.dart` *(nou)*, `app/lib/services/planned_trips_repository.dart` *(nou)*, `app/test/services/planned_trips_repository_test.dart` *(nou)*.
  - **`K4-3` (`std`):** `app/lib/util/journal/season_comparison_calculator.dart` *(nou)*, `app/lib/components/journal/journal_season_comparison_card.dart` *(nou)*, `app/lib/routes/journal_screen.dart` *(slot K4-3)*, `app/test/util/journal/season_comparison_calculator_test.dart` *(nou)*.
  - **`K4-4` (`std`):** `app/lib/services/offline_auto_update_coordinator.dart` *(nou)*, `app/lib/routes/settings_offline_regions_screen.dart` *(slot K4-4)*, `app/test/services/offline_auto_update_coordinator_test.dart` *(nou)*.
- **Batch B (secvențial după `K4-1`):**
  - **`K4-2` (`std`):** `app/lib/routes/planned_trips_screen.dart` *(completare peste schelet Step 0)*, `app/test/routes/planned_trips_screen_test.dart` *(nou)*.

---

## 6. Sumar Decizii Owner (`DK-1..DK-14`) & Contracte (`CK-1..CK-12`)

Detalierea completă este în [`00-contracts-and-decisions.md`](./2026-11-26-wave-k/00-contracts-and-decisions.md):
- `DK-1..DK-4` (`K1`): `ActivitySportMode` 5 moduri, segmentare `ascentSkinning/descentRun/lift/vehicleDrive` (inclusiv mid-track), editor non-distructiv `TimelineSegmentOverride`, detector drive-away `>= 36 km/h` `45 s` cu notificare ID `51`.
- `DK-5..DK-7` (`K2`): `SurfaceFirmness` hibrid (`72h` decay + `MountainWeatherDto` + colțari), 4 ferestre operative zilnice (`Overnight/Morning/Midday/Afternoon`), expunere avalanșă numerică pe `DemTileGrid` (`>= 30°` + orientare).
- `DK-8..DK-10` (`K3`): `TrackReplayEngine` prin compunere cu `flyoverCameraForProgress` (`Skip Lifts & Pauses`), `TugOfWarStatBar` + comparare 60 eșantioane, Winter Recap păstrând `500 m` privacy trim.
- `DK-11..DK-13` (`K4`): `planned_trips` cu `activate-group` 1-tap pe grupurile live existente, comparație sezon implicit `Year-to-Date` + `longestStreakDays`, auto-update offline `wifiOnly`/`wifiAndCellular`/`manual` cu throttle `24 h`.

---

## 7. Reguli Obligatorii de Execuție

1. **ARB-urile se editează exclusiv în Step 0** al fiecărui sub-val (`app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`), urmat de `cd app && flutter gen-l10n` (zero chei Wave K lipsă sub `"ro"` în `untranslated_messages.json`).
2. **Stare Riverpod 3:** exclusiv `Notifier` / `NotifierProvider` / `Provider` (zero `StateProvider`).
3. **Zero ObjectBox schema churn:** preferințele noi merg în `SmartOutdoorPrefsStore`; fără editări la `local_settings_entity.dart` sau `objectbox-model.json`.
4. **Hard Boundaries:** `app/lib/services/sos/**` și `app/lib/services/ble/**` sunt read-only; `applySosLockScreen` din `MainActivity.kt` rămâne neatins; fără `pod install`, fără `git commit`/`push`, și folosește `npx vitest run` (nu watch mode).
5. **TDD-First obligatoriu:** testele unitare / widget / Go se scriu înainte de implementare și toate porțile trec înainte de a trece la sub-valul următor.

---

## 8. Progress Taskbar & Sub-Documente

```text
Wave K Progress:
[x] K1 Ski Touring & Timeline [████] (K1-1 .. K1-4) -> ./2026-11-26-wave-k/k1-ski-touring-telemetry-and-timeline-editor.md
[x] K2 How It Rides & Aval.   [████] (K2-1 .. K2-4) -> ./2026-11-26-wave-k/k2-how-it-rides-dayperiods-and-avalanche-exposure.md
[x] K3 Replay & Compare       [████] (K3-1 .. K3-4) -> ./2026-11-26-wave-k/k3-replay-heatmap-compare-and-winter-recap.md
[x] K4 Trips, YTD & AutoUpd.  [████] (K4-1 .. K4-4) -> ./2026-11-26-wave-k/k4-planned-trips-season-ytd-and-auto-update.md
```

### Navigare directă
- [00. Contracte, Decizii Owner & Inventar ARB](./2026-11-26-wave-k/00-contracts-and-decisions.md)
- [Sub-Val K1: Mod Schi de Tură, Segmentare Automată & Timeline Editor](./2026-11-26-wave-k/k1-ski-touring-telemetry-and-timeline-editor.md)
- [Sub-Val K2: Verdict Zăpadă, Ferestre Meteo & Expunere Avalanșă](./2026-11-26-wave-k/k2-how-it-rides-dayperiods-and-avalanche-exposure.md)
- [Sub-Val K3: 3D Replay Heatmap, Compare Side-by-Side & Winter Recap](./2026-11-26-wave-k/k3-replay-heatmap-compare-and-winter-recap.md)
- [Sub-Val K4: Planned Trips, Sezon YTD & Auto-Update Offline](./2026-11-26-wave-k/k4-planned-trips-season-ytd-and-auto-update.md)
