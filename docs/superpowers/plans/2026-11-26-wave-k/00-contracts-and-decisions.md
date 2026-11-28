# Wave K — Contracte, Decizii Owner & Inventar ARB

> Document de referință unic pentru sub-valurile `K1`, `K2`, `K3` și `K4`. Niciun agent nu modifică semnăturile contractelor `CK-*`, cheile ARB sau structurile persistente fără actualizarea prealabilă a acestui fișier. Toate deciziile presupun execuție **clean-room** raportată la codebase-ul **Wanderer (post-Wave J)**, pornind de la punctele forte identificate în `Slopes v2026.18` (`com.consumedbycode.slopes`, SHA-256 `925ce208b11baa2ac9910e88046ab7ff9c72a26d277864e9fb9fb071fd8862eb`) fără copiere de cod, resurse, chei API sau endpoint-uri private.

---

## 1. Constrângeri Globale de Inginerie

1. **Zero dependențe noi `pubspec.yaml`:** întreaga implementare folosește pachetele deja prezente în `app/pubspec.yaml` (`flutter_riverpod: ^3.3.1`, `maplibre: 0.3.7`, `fl_chart: ^1.2.0`, `gpx: ^2.3.0`, `dio: ^5.9.2`, `go_router`, `flutter_local_notifications: ^18.0.0`, `share_plus: ^12.0.2`, `intl`, `font_awesome_flutter`).
2. **Offline-first absolut:** clasificarea automată a segmentelor (`K1-1`), Timeline Editor (`K1-2`), detectorul drive-away (`K1-4`), expunerea pe pantele de avalanșă `DEM` (`K2-4`), Track Replay 3D (`K3-1`, `K3-2`), compararea activităților (`K3-3`) și statisticile Year-to-Date (`K4-3`) rulează 100% offline. Acțiunile comunitare fără semnal (`trail_surface_votes` în `K2-1`) folosesc coadă JSON atomică dedicată (`surface_verdict_outbox.json`, `tmp + rename`), fără a modifica `LiveOutbox` existent.
3. **Siguranță SOS/BLE absolut neatinsă:** `app/lib/services/sos/**` și `app/lib/services/ble/**` sunt strict **read-only**. `applySosLockScreen` / `SOS_ALARM_CHANNEL` din `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt:119-129` rămân complet neatinse.
4. **Compatibilitate Go PocketBase (migrare unică `1793900000`):** migrarea `db/migrations/1793900000_snow_firmness_and_trips.go` urmează după `1793800000_trail_highlights_and_trailview.go` și adaugă exclusiv colecții noi (`trail_surface_votes`, `planned_trips`, `planned_trip_members`) fără `image/svg+xml` și fără alterarea colecțiilor existente (`trail_live_groups`, `summit_logs`, `trail_highlights`).
5. **Zero ObjectBox schema churn:** nu se modifică `app/lib/entities/local_settings_entity.dart` sau `app/lib/objectbox-model.json`. Preferințele noi Wave K (`preferredSportMode`, `replaySkipPausesAndLifts`, `offlineAutoUpdatePolicy`, `offlineLastAutoUpdateAtMs`) se adaugă non-breaking cu default-uri safe în `SmartOutdoorPrefsStore` (`smart_outdoor_prefs.json`). Planurile de trip-uri se cache-uiesc atomic în `planned_trips_cache.json`.
6. **Convenții Riverpod 3 & Notificări:** orice provider nou folosește `Notifier` / `NotifierProvider` / `Provider` simplu (zero `StateProvider`). Notificarea de avertizare condus (`K1`) primește ID dedicat **`51`** (`driveAwayNotificationId = 51`) în `NavAlertNotificationService` (distinct de `42` download, `43..47` alerte existente, `48` lock-screen progress, `49` wake-for-turns, `50` return-to-start, `1000+` regiuni).
7. **Zero dublări Wave I / Wave J:** refolosim direct `GpsTrackCropper` (`TimedNavTrackPoint`, `cropGpx`), `TrailFlyoverController`, `HikeRecapCard` (inclusiv `trimTrackEndsForPrivacy` `500 m` `DI-14`), `MountainWeatherDto` (`FreezingOnTrail`, `SnowDepthCm`, `Rain3dMm`, `RidgeWindSeverity`), `TerrainRasterRenderer` (`avalancheSlopeColorRgba`, `DemTileGrid`), `RouteWeatherStrip`, `TrailTodayStrip`, `TrailPanel`, `JournalScreen`, `MassifOfflinePackService` (`syncMassifDelta`), `TileRepositoryManager` (`updateAllOutdatedRegions`), `trail_live_groups.go` (`CreateGroup`, `JoinGroup`).

---

## 2. Decizii Owner (`DK-1` .. `DK-14`)

Toate valorile **[DEFAULT RECOMANDAT]** sunt alese pentru utilitatea maximă a montaniardului / schiorului de tură în Carpați.

| ID | Întrebare / Compromis tehnic | Opțiuni | Default Recomandat |
|---|---|---|---|
| `DK-1` | Modurile de sport și iarnă suportate (`K1-1`, `K1-3`) | A) Doar boolean generic „Winter” · B) **`enum ActivitySportMode { hiking, skiTouring, alpineSki, snowboard, snowshoe }` persistat în `SmartOutdoorPrefs`, folosit pentru pragurile segmentării (`foci` vs `instalație` vs `coborâre`), calorii (`1.8×` pe zăpadă) și mod Recap iarnă** | **B** |
| `DK-2` | Algoritmul de segmentare automată Urcare / Coborâre / Instalație / Mașină (`K1-1`) | A) Doar viteza de capăt din `VehicleTailSuggestion` · B) **Detector hibrid pe fereastră alunecătoare (`>= 30 s` / `>= 40 m` D+ sau D-): separă `ascentHike`, `ascentSkinning`, `descentRun` (`speed >= 3.2 m/s` + `D- >= 25 m`), `lift` (`speed 2.0..7.5 m/s` + urcare constantă `>= 25 m` + liniaritate `>= 0.92`) și `vehicleDrive` (`speed >= 9.5 m/s` timp `>= 30 s` și pantă joasă, chiar și la mijlocul zilei!)** | **B** |
| `DK-3` | Editarea non-distructivă în Timeline Editor (`K1-2`) | A) Editare distructivă direct pe GPX-ul original · B) **`List<TimelineSegmentOverride>` (`splitAtIndex`, `reclassify`, `exclude`) aplicată peste `TrackCropSheet` / `GpsTrackCropper` astfel încât recalcularea statisticilor și exportul elimină segmentele `vehicleDrive`/`exclude` fără a corupe segmentarea inițială și suportă Reset** | **B** |
| `DK-4` | Alerta „Ai plecat cu mașina fără să oprești” (`DriveAwayReminderDetector`, `K1-4`) | A) Folosim același timer cu `ReturnToStartDetector` (ratează plecarea imediată din alt trailhead) · B) **Detector separat de mișcare susținută `>= 10.0 m/s` (`36 km/h`) timp de `>= 45 s` (fără cerință de revenire la start!), declanșat o singură dată per sesiune cu banner + notificare locală ID `51`** | **B** |
| `DK-5` | Modelul „Cum se parcurge” / `SnowFirmness` (`K2-1`, `K2-3`) | A) Doar text liber în comentarii · B) **Fuziune hibridă: voturi comunitare cu decay exponențial `72 h` (`1 vot / actor / 24 h`) + reguli deterministe din `MountainWeatherDto` (`FreezingOnTrail`, `SnowDepthCm`, `Rain3dMm`, `RidgeWindSeverity`) -> enum `SurfaceFirmness { powder, packed, granular, icy, wet, mud }` + badge `cramponsRecommended`** | **B** |
| `DK-6` | Ferestrele operative meteo (`DayPeriodWeatherAggregator`, `K2-2`) | A) Listă brută de 24 ore greu de scanat pe creastă · B) **4 blocuri fixe zilnice: `Noapte (16–06)`, `Dimineață (06–10)`, `Prânz (10–13)`, `După-amiază (13–16)` agregând `T min/max`, vânt rafală creastă, precipitații și alertă dedicată pentru `îngheț nocturn -> gheață matinală` + `risc vânt instalatii/creastă (>= 55 km/h)`** | **B** |
| `DK-7` | Expunerea pe pante de avalanșă în Planner & Detalii (`K2-4`) | A) Doar stratul vizual raster fără cifre pe rută · B) **`RouteAvalancheExposureAnalyzer` eșantionează `DemTileGrid` la max `25 m` de-a lungul rutei, refolosește pragurile `27–29° / 30–34° / 35–44° / 45°+` din `TerrainRasterRenderer` și calculează `metersIn30To45Deg`, `maxSlopeDeg` și expoziția dominantă (`N/NE/E/...`) — 100% offline** | **B** |
| `DK-8` | Replay 3D & Skip Pauses/Lifts (`K3-1`, `K3-2`) | A) Alterăm `TrailFlyoverController` existent (risc de regresie pe `I4-2`) · B) **Compunere: `TrackReplayEngine` nou orchestrează redarea cronologică (`1× / 2× / 4×`, skip `lift`/`pause`, cursor viteză/pantă/altitudine) + `TrackReplayHeatmapLayer` GeoJSON și delegă camera 3D către parametrii `flyoverCameraForProgress` păstrând `TrailFlyoverController` 100% intact** | **B** |
| `DK-9` | Comparația „Tug-of-War” între ture (`K3-3`) | A) Tabel simplu fără grafic · B) **Bată vizuală duală (`TugOfWarStatBar`) + suprapunere curbe altitudine/viteză pe axa distanței normalizate (`fl_chart`), accesibilă din `JournalScreen` și `TourDoneScreen`** | **B** |
| `DK-10` | Privacy în Winter Recap Card (`K3-4`) | A) Hartă completă din parcare · B) **Păstrăm obligatoriu `trimTrackEndsForPrivacy` (`500 m` `DI-14`) și afișăm badge-urile de iarnă (`Coborâri`, `D-`, `Viteză max`) + culoare heatmap viteză pe track-ul miniatură** | **B** |
| `DK-11` | „Trips” planificate vs Grup live (`K4-1`, `K4-2`) | A) Sistem paralel separat de live-sharing · B) **Planificare trip-uri persistate (`planned_trips` + `planned_trip_members`) cu legătură 1-tap `POST /trips/{id}/activate-group` care creează automat grupul live din `trail_live_groups.go` și notifică/invită participanții cu codul comun** | **B** |
| `DK-12` | Comparația de sezon Year-to-Date (`K4-3`) | A) Comparare an complet `2026` vs `2025` (înșelător în noiembrie/ianuarie) · B) **Implicit „Până la data de azi (`Through today`)” între sezonul curent și sezonul precedent (cu comutator către „Tot sezonul”), plus `longestStreakDays`, zile de iarnă și top parteneri (`Rode With`)** | **B** |
| `DK-13` | Politica Auto-Update Offline (`K4-4`) | A) Doar buton manual · B) **`enum OfflineAutoUpdatePolicy { wifiOnly, wifiAndCellular, manual }` (default `wifiOnly`) verificat maxim o dată la `24 h` (`OfflineAutoUpdateCoordinator`) care declanșează `syncMassifDelta` + `updateAllOutdatedRegions` silențios când condiția de rețea e îndeplinită** | **B** |
| `DK-14` | Prag iarnă pentru recomandarea de colțari (`K2-1`, `K2-2`) | A) Mereu afișat iarna · B) **Declanșat determinist când (`firmness == icy`) SAU (`freezingOnTrail && slopeMaxDeg >= 25`) SAU (`overnightFreezeAlert && snowDepthCm >= 5`)** | **B** |

---

## 3. Contracte Tehnice Exacte (`CK-1` .. `CK-12`)

### `CK-1`: Preferințe Non-Breaking Wave K (`Step 0 K1`)
Fișier existent: `app/lib/util/navigation/smart_outdoor_prefs_store.dart`
```dart
enum ActivitySportMode {
  hiking,
  skiTouring,
  alpineSki,
  snowboard,
  snowshoe;

  bool get isWinterSnow => this != ActivitySportMode.hiking;
}

enum OfflineAutoUpdatePolicy { wifiOnly, wifiAndCellular, manual }
```
Câmpuri noi în `SmartOutdoorPrefs` (toate retro-compatibile în `fromJson` cu fișiere Wave I/J):
- `ActivitySportMode preferredSportMode` (default `ActivitySportMode.hiking`)
- `bool replaySkipPausesAndLifts` (default `true`)
- `OfflineAutoUpdatePolicy offlineAutoUpdatePolicy` (default `OfflineAutoUpdatePolicy.wifiOnly`)
- `int? offlineLastAutoUpdateAtMs` (default `null`)

Extensie `app/lib/services/nav_alert_notification_service.dart` (`Step 0 K1`):
- `static const int driveAwayNotificationId = 51;`
- `Future<void> showDriveAwayReminder({required String title, required String body})` (canal `nav_alerts`, `Importance.high`, `Priority.high`, `autoCancel: true`).

---

### `CK-2`: `ActivitySegmentClassifier` (`K1-1`)
Fișier nou: `app/lib/util/gpx/activity_segment_classifier.dart`
```dart
enum ActivitySegmentKind {
  ascentHike,
  ascentSkinning,
  descentRun,
  lift,
  pause,
  vehicleDrive,
}

class ClassifiedActivitySegment {
  const ClassifiedActivitySegment({
    required this.id,
    required this.kind,
    required this.startIndex,
    required this.endIndex, // inclusive
    required this.startDistanceM,
    required this.endDistanceM,
    required this.elevationGainM,
    required this.elevationLossM,
    required this.duration,
    required this.avgSpeedMps,
    required this.maxSpeedMps,
  });
  // ...
}

class ActivitySegmentSummary {
  const ActivitySegmentSummary({
    required this.segments,
    required this.runCount,
    required this.liftCount,
    required this.totalRunDescentM,
    required this.totalAscentM,
    required this.topSpeedKmh,
    required this.activeDuration,
    required this.vehicleDuration,
  });
  // ...
}
```
*Reguli deterministe pe puncte `List<TimedNavTrackPoint>`:*
1. Fără timestamps valide -> fallback bazat doar pe pantă și distanță (`ascentHike`/`descentRun`, `topSpeedKmh = 0`, fără false `vehicleDrive`).
2. Cu timestamps: calculează viteza netezită pe ferestre de 3 puncte `v_i`.
   - `pause`: `v_i < 0.45 m/s` susținut `>= 45 s`.
   - `vehicleDrive`: `v_i >= 9.5 m/s` (`34.2 km/h`) susținut `>= 30 s` și rată urcare `< 12%` (inclusiv în mijlocul track-ului, tolerând opriri la semafor `<= 30 s`).
   - `lift` (doar când `sportMode.isWinterSnow`): `v_i` în `[2.0, 7.5] m/s`, `dElev >= +25 m`, `|gradePct| >= 8%`, `straightness = chordM / pathM >= 0.92`.
   - `descentRun`: `sportMode.isWinterSnow && dElev <= -25 m && v_i >= 3.0 m/s` (între puncte consecutive cu netezire scurte platouri `< 15 s`).
   - `ascentSkinning` vs `ascentHike`: `ascentSkinning` când `sportMode == skiTouring || sportMode == alpineSki` și `v_i >= 0.45 m/s` cu progres ascendent; altfel `ascentHike`.

---

### `CK-3`: `TrackTimelineEditorEngine` (`K1-2`)
Fișier nou: `app/lib/util/gpx/track_timeline_editor.dart`
```dart
enum TimelineOverrideAction { split, reclassify, exclude }

class TimelineSegmentOverride {
  const TimelineSegmentOverride({
    required this.targetSegmentId,
    required this.action,
    this.splitAtPointIndex,
    this.newKind,
  });
  // ...
}
```
- `applyOverrides(List<ClassifiedActivitySegment> base, List<TimedNavTrackPoint> points, List<TimelineSegmentOverride> overrides)`: aplică `split` (împarte un segment în două la `splitAtPointIndex` recalculând elevație/durată/viteze), `reclassify` (`Lift <-> Run <-> Hike`), `exclude` (elimină segmentul `vehicleDrive` / greșit din summary și din `buildEditedGpx(source, keptSegments)`).

---

### `CK-4`: `DriveAwayReminderDetector` (`K1-4`)
Fișier nou: `app/lib/util/navigation/drive_away_reminder_detector.dart`
- Praguri: `minDriveSpeedMps = 10.0` (`36 km/h`), `sustainedDuration = Duration(seconds: 45)`, `maxSpeedSpikeMps = 55.0` (ignoră glitch GPS imposibil).
- Reset contor dacă `speedMps < 6.0` timp de `> 10 s`. Emite un singur eveniment `shouldPromptStopRecording = true` per sesiune (distinct de `ReturnToStartDetector`).

---

### `CK-5`: `SnowFirmness` & Verdict „Cum se parcurge” (`K2-1`, `K2-3`)
Migrare Go nouă: `db/migrations/1793900000_snow_firmness_and_trips.go`
- **`trail_surface_votes`:** `trail_id` (text), `actor_key` (text), `firmness` (`powder|packed|granular|icy|wet|mud`), `snow_depth_cm` (number optional), `crampons_needed` (bool), `voted_day` (`YYYY-MM-DD`), `created`, `updated`; index unic `(trail_id, actor_key, voted_day)` (1 vot/zi/traseu).
- **`planned_trips`:** `title` (max 120), `trail_id` (text optional), `massif_id` (text optional), `start_date` (text ISO date), `end_date` (text ISO date), `owner_actor` (text), `invite_code` (text unique 8 chars), `live_group_code` (text optional), `sport_mode` (text), `notes` (max 500), `created`, `updated`.
- **`planned_trip_members`:** `trip_id` (text), `actor_key` (text), `display_name` (text max 32), `status` (`going|invited`), `created`; index unic `(trip_id, actor_key)`.

Endpoint-uri Go (`db/routes/trail_surface_verdict.go`, înregistrate pe `/live/...` și `/api/v1/live/...`):
- `GET /api/v1/live/trail/{id}/ride-verdict` -> agregă voturile din ultimele `72 h` ponderate cu decay `exp(-ageHours / 36.0)` + `MountainWeatherDto` (`FreezingOnTrail`, `SnowDepthCm`, `Rain3dMm`, `RidgeWindSeverity`) și întoarce `TrailRideVerdict`.
- `POST /api/v1/live/trail/{id}/ride-verdict` -> `{ firmness, snowDepthCm?, cramponsNeeded }` cu validare enum + limitare rate (`Votes`) + deduplicare pe `(trail_id, actor_key, voted_day)`.

---

### `CK-6`: `DayPeriodWeatherAggregator` (`K2-2`)
Fișier nou: `app/lib/util/weather/day_period_weather_aggregator.dart`
```dart
enum MountainDayPeriod { overnight, morning, midday, afternoon }

class DayPeriodWeatherSummary {
  const DayPeriodWeatherSummary({
    required this.period,
    required this.tempMinC,
    required this.tempMaxC,
    required this.maxWindGustKmh,
    required this.precipMm,
    required this.precipProbabilityPct,
    required this.overnightFreezeWarning,
    required this.windHoldWarning, // maxWindGustKmh >= 55.0
  });
  // ...
}
```
- `overnightFreezeWarning == true` când `period == overnight` (sau `morning` după noapte `<= 0°C` cu zăpadă/ploaie anterioară) și `tempMinC <= 0.0`. `windHoldWarning == true` când `maxWindGustKmh >= 55.0`.

---

### `CK-7`: `RouteAvalancheExposureAnalyzer` (`K2-4`)
Fișier nou: `app/lib/util/navigation/route_avalanche_exposure_analyzer.dart`
```dart
class RouteAvalancheExposureReport {
  const RouteAvalancheExposureReport({
    required this.totalDistanceM,
    required this.meters27To29Deg,
    required this.meters30To34Deg,
    required this.meters35To44Deg,
    required this.meters45PlusDeg,
    required this.maxSlopeDeg,
    required this.dominantHighExposureAspect, // 'N'|'NE'|...|'NW'|null
    required this.hasDemCoverage,
  });

  double get metersIn30PlusDeg =>
      meters30To34Deg + meters35To44Deg + meters45PlusDeg;
}
```
- Refolosește pantele și expoziția din `DemTileGrid` (`computeSlopeAndAspectDeg` sau gradient central `3×3` pe grila DEM) eșantionând polilinia la pas `<= 25 m`. Offline 100%; când lipsește DEM-ul, setează `hasDemCoverage = false` (fără erori).

---

### `CK-8`: `TrackReplayEngine` & Heatmap (`K3-1`, `K3-2`)
Fișier nou: `app/lib/util/map/track_replay_engine.dart`
- Stări: `replayIndex`, `progress` `[0..1]`, `playbackSpeed` (`1.0`, `2.0`, `4.0`), `skipLiftsAndPauses` (`bool`), `colorMode` (`speed | slope`), `activePoint` (`eleM`, `speedKmh`, `gradePct`, `segmentKind`).
- Dacă `skipLiftsAndPauses == true`, avansarea sare lin peste intervalele `lift` și `pause`, recalculând curba de progres exclusiv peste segmentele active (`descentRun`, `ascentHike`, `ascentSkinning`).

---

### `CK-9`: `ActivityCompareEngine` & `TugOfWarStatBar` (`K3-3`)
Fișier nou: `app/lib/util/journal/activity_compare_engine.dart`
- Normalizează două ture (`ActivityComparisonResult`) cu câmpuri: `distanceDeltaM`, `gainDeltaM`, `lossDeltaM`, `topSpeedDeltaKmh`, `activeDurationDelta`, `runsDelta`, plus profile suprapuse resample-uite în `N = 60` eșantioane `[0%..100%]` pentru `fl_chart`.

---

### `CK-10`: `PlannedTrips` Backend & Repo (`K4-1`, `K4-2`)
Rute Go (`db/routes/planned_trips.go` înregistrate pe `/live/...` și `/api/v1/live/...`):
- `GET /api/v1/live/trips` (trip-uri create sau la care actorul e membru)
- `POST /api/v1/live/trips` (creează trip cu `invite_code` unic 8 chars base32 fără ambiguități + adaugă owner în `planned_trip_members`)
- `POST /api/v1/live/trips/{id}/join` (după `invite_code`, idempotent pe `(trip_id, actor_key)`)
- `DELETE /api/v1/live/trips/{id}` (doar `owner_actor`)
- `POST /api/v1/live/trips/{id}/activate-group` (creează/reutilizează grup live cu TTL 12h prin mecanismul `trail_live_groups.go` și salvează `live_group_code` pe trip)

---

### `CK-11`: `SeasonComparisonCalculator` Year-to-Date (`K4-3`)
Fișier nou: `app/lib/util/journal/season_comparison_calculator.dart`
- Primește `List<HikeSummary>` + `DateTime referenceDate` (`now`) + `SeasonCompareMode { yearToDate, fullSeason }`.
- În `yearToDate`, filtrează atât anul curent `Y` cât și anul precedent `Y-1` strict cu `monthDay <= (referenceDate.month, referenceDate.day)` („Până la data de azi”), calculând `km`, `elevationGainM`, `activityCount`, `winterDays` (decembrie-martie sau trasee marcate winter), `longestStreakDays`.

---

### `CK-12`: `OfflineAutoUpdateCoordinator` (`K4-4`)
Fișier nou: `app/lib/services/offline_auto_update_coordinator.dart`
- Verifică `OfflineAutoUpdatePolicy` (`wifiOnly`, `wifiAndCellular`, `manual`), conectivitatea curentă (`Connectivity` / `onlineStatusProvider`) și intervalul de la ultimul check (`>= 24 h` vs `offlineLastAutoUpdateAtMs`).
- Când condițiile sunt întrunite, execută `syncMassifDelta(...)` pe masivele descărcate + `updateAllOutdatedRegions(...)`, apoi actualizează `offlineLastAutoUpdateAtMs` atomic în `SmartOutdoorPrefsStore`.

---

## 4. Inventar Complet Chei ARB (Step 0 per Sub-Val)

> Toate cheile se adaugă exclusiv în `app/lib/i18n/app_en.arb` și `app/lib/i18n/app_ro.arb` în Step 0 al fiecărui sub-val, urmat de `flutter gen-l10n`. Zero coliziuni cu cheile existente (Wave A–J). Diacritice românești complete (`ă, â, î, ș, ț`) și ton natural.

### Lot Step 0 — Sub-Val K1 (22 chei)
- `winterSportModeLabel`: `"Tip activitate"` / `"Activity mode"`
- `winterSportHiking`: `"Drumeție"` / `"Hiking"`
- `winterSportSkiTouring`: `"Schi de tură"` / `"Ski touring"`
- `winterSportAlpineSki`: `"Schi alpin"` / `"Alpine skiing"`
- `winterSportSnowboard`: `"Snowboard"` / `"Snowboarding"`
- `winterSportSnowshoe`: `"Rachete de zăpadă"` / `"Snowshoeing"`
- `winterStatsRunsCount`: `"{count} coborâri"` / `"{count} runs"`
- `winterStatsDescentM`: `"-{meters} m D-"` / `"-{meters} m vertical"`
- `winterStatsTopSpeed`: `"Viteză max. {kmh} km/h"` / `"Top speed {kmh} km/h"`
- `winterLiftAutoDetectTip`: `"Nu pune pauză pe telescaun — detectăm instalația automat."` / `"No need to pause on lifts — detected automatically."`
- `timelineEditorTitle`: `"Editor segmente tură"` / `"Timeline editor"`
- `timelineEditorSplitAction`: `"Împarte segmentul"` / `"Split segment"`
- `timelineEditorRemoveSegment`: `"Elimină porțiunea"` / `"Remove segment"`
- `timelineEditorReclassifyAction`: `"Schimbă tipul"` / `"Reclassify"`
- `timelineEditorVehicleBanner`: `"Am detectat {minutes} min cu mașina — le poți elimina din statistici."` / `"Detected {minutes} min in a vehicle — remove from stats."`
- `timelineEditorSegHike`: `"Urcare / mers"` / `"Hike / skinning"`
- `timelineEditorSegSkiRun`: `"Coborâre schi"` / `"Ski run"`
- `timelineEditorSegLift`: `"Telescaun / telegondolă"` / `"Chairlift / gondola"`
- `timelineEditorSegPause`: `"Pauză"` / `"Pause"`
- `timelineEditorSegVehicle`: `"Drum auto"` / `"Vehicle drive"`
- `driveAwayReminderTitle`: `"Ai plecat cu mașina?"` / `"Still recording in a vehicle?"`
- `driveAwayReminderBody`: `"Pare că ești pe șosea. Oprește înregistrarea ca să nu strici statisticile."` / `"Looks like you're driving. Stop recording to keep your stats clean."`

### Lot Step 0 — Sub-Val K2 (22 chei)
- `rideVerdictTitle`: `"Cum se parcurge azi"` / `"How it rides"`
- `rideVerdictVoteAction`: `"Spune cum e zăpada"` / `"Report snow surface"`
- `rideVerdictVotesCount`: `"{count} raportări recente"` / `"{count} recent reports"`
- `rideVerdictNotEnoughData`: `"Prea puține date încă — afișăm estimarea meteo."` / `"Not enough votes yet — showing weather estimate."`
- `rideVerdictFirmnessPowder`: `"Pulver / afânată"` / `"Powder"`
- `rideVerdictFirmnessPacked`: `"Bătătorită"` / `"Packed"`
- `rideVerdictFirmnessGranular`: `"Granulară / transformată"` / `"Granular"`
- `rideVerdictFirmnessIcy`: `"Înghețată / sticlă"` / `"Icy"`
- `rideVerdictFirmnessWet`: `"Umedă / grea"` / `"Wet / heavy"`
- `rideVerdictCramponsAdvisory`: `"Recomandat: colțari sau gheare pe porțiunile înclinate."` / `"Recommended: crampons or microspikes on steep slopes."`
- `rideVerdictOvernightFreezeAlert`: `"Îngheț la noapte: dimineața devreme risc ridicat de gheață."` / `"Overnight freeze: expect icy crust early morning."`
- `rideVerdictWindHoldRisk`: `"Vânt puternic pe creastă — posibile opriri la instalații."` / `"Strong ridge winds — lift wind-hold risk."`
- `dayPeriodTitle`: `"Ferestre meteo pe ore"` / `"Conditions by day period"`
- `dayPeriodOvernight`: `"Noapte (16–06)"` / `"Overnight (4p–6a)"`
- `dayPeriodMorning`: `"Dimineață (06–10)"` / `"Morning (6–10a)"`
- `dayPeriodMidday`: `"Prânz (10–13)"` / `"Midday (10a–1p)"`
- `dayPeriodAfternoon`: `"După-amiază (13–16)"` / `"Afternoon (1–4p)"`
- `avalancheExposureTitle`: `"Expunere pante avalanșă"` / `"Avalanche slope exposure"`
- `avalancheExposureSteepSummary`: `"{meters} m pe pante >= 30° (max {deg}°)"` / `"{meters} m over slopes >= 30° (max {deg}°)"`
- `avalancheExposureAspectLabel`: `"Orientare dominantă: {aspect}"` / `"Dominant aspect: {aspect}"`
- `avalancheExposureSafeLowAngle`: `"Fără sectoare >= 30° pe traseu (pantă max {deg}°)"` / `"No sectors >= 30° along route (max {deg}°)"`
- `avalancheExposureOfflineHint`: `"Descarcă relieful DEM pentru analiza pantelor pe această zonă."` / `"Download DEM terrain for slope exposure analysis here."`

### Lot Step 0 — Sub-Val K3 (22 chei)
- `replayTitle`: `"Replay 3D traseu"` / `"3D track replay"`
- `replayPlayAction`: `"Pornește replay"` / `"Play replay"`
- `replayPauseAction`: `"Pauză replay"` / `"Pause replay"`
- `replaySkipLiftsAndPauses`: `"Sari peste pauze și instalații"` / `"Skip pauses & lifts"`
- `replaySpeedMultiplier`: `"Viteză {rate}×"` / `"{rate}× speed"`
- `replayColorBySpeed`: `"După viteză"` / `"By speed"`
- `replayColorBySlope`: `"După pantă"` / `"By slope"`
- `replayTopSpeedLabel`: `"Max: {kmh} km/h"` / `"Peak: {kmh} km/h"`
- `compareTitle`: `"Compară două ture"` / `"Compare activities"`
- `comparePickActivityA`: `"Alege tura A"` / `"Pick activity A"`
- `comparePickActivityB`: `"Alege tura B"` / `"Pick activity B"`
- `compareDistanceMetric`: `"Distanță"` / `"Distance"`
- `compareVerticalGainMetric`: `"Urcare (D+)"` / `"Elevation gain"`
- `compareVerticalLossMetric`: `"Coborâre (D-)"` / `"Vertical drop"`
- `compareTopSpeedMetric`: `"Viteză maximă"` / `"Top speed"`
- `compareActiveTimeMetric`: `"Timp activ"` / `"Active time"`
- `compareRunsMetric`: `"Coborâri"` / `"Runs"`
- `compareDeltaFaster`: `"Avantaj: {delta}"` / `"Lead: {delta}"`
- `compareOpenButton`: `"Compară ture"` / `"Compare hikes"`
- `winterRecapRunsBadge`: `"{runs} coborâri"` / `"{runs} runs"`
- `winterRecapVerticalDropBadge`: `"-{meters} m D-"` / `"-{meters} m vertical"`
- `winterRecapSpeedBadge`: `"{kmh} km/h"` / `"{kmh} km/h"`

### Lot Step 0 — Sub-Val K4 (22 chei)
- `plannedTripTitle`: `"Ieșiri planificate"` / `"Planned trips"`
- `plannedTripCreateButton`: `"Planifică o ieșire"` / `"Create trip"`
- `plannedTripUpcomingSection`: `"Urmează"` / `"Upcoming"`
- `plannedTripPastSection`: `"Trecute"` / `"Past trips"`
- `plannedTripDatesLabel`: `"Perioada: {dates}"` / `"Dates: {dates}"`
- `plannedTripInviteShareAction`: `"Trimite invitație"` / `"Share invite"`
- `plannedTripActivateLiveGroup`: `"Activează grup live"` / `"Start live group"`
- `plannedTripGroupActiveToast`: `"Grup live activ ({code})"` / `"Live group active ({code})"`
- `plannedTripCompanionsLabel`: `"{count} participanți"` / `"{count} companions"`
- `plannedTripEmptyState`: `"Nicio ieșire planificată încă. Invită prietenii pe o tură viitoare."` / `"No planned trips yet. Invite friends to an upcoming mountain day."`
- `seasonCompareTitle`: `"Comparație de sezon"` / `"Season comparison"`
- `seasonCompareYtdLabel`: `"Până la {date}"` / `"Through {date}"`
- `seasonCompareFullSeasonLabel`: `"Tot sezonul"` / `"Full season"`
- `seasonCompareStreakDays`: `"Cel mai lung șir: {days} zile"` / `"Longest streak: {days} days"`
- `seasonCompareWinterDays`: `"Zile de iarnă: {days}"` / `"Winter days: {days}"`
- `seasonCompareRodeWithTitle`: `"Parteneri de tură"` / `"Went with"`
- `offlineAutoUpdateTitle`: `"Actualizare automată hărți offline"` / `"Automatic offline updates"`
- `offlineAutoUpdateWifiOnly`: `"Doar pe Wi-Fi"` / `"Wi-Fi only"`
- `offlineAutoUpdateWifiAndCellular`: `"Wi-Fi și date mobile"` / `"Wi-Fi + Cellular"`
- `offlineAutoUpdateManual`: `"Doar manual"` / `"Manual only"`
- `offlineAutoUpdateFooter`: `"Actualizează automat delta pachetele de masive și regiunile vectoriale când ești online."` / `"Automatically syncs outdated massif packs and vector regions."`
- `offlineAutoUpdateLastChecked`: `"Ultima verificare: {when}"` / `"Last checked: {when}"`
