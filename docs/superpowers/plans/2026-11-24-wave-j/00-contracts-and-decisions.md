# Wave J — Contracte, Decizii Owner & Inventar ARB

> Document de referință unic pentru sub-valurile `J1`, `J2`, `J3` și `J4`. Niciun agent nu schimbă semnăturile contractelor `CJ-*`, cheile ARB sau structurile persistente fără actualizarea prealabilă a acestui fișier. Toate deciziile presupun execuție clean-room raportată la codebase-ul **Wanderer (post-Wave I)**.

---

## 1. Constrângeri Globale de Inginerie

1. **Zero dependențe noi `pubspec.yaml` fără gate explicit:** toată stiva necesară pentru `Wave J` există deja în `app/pubspec.yaml` (`maplibre: 0.3.7`, `fl_chart: ^1.2.0`, `gpx: ^2.3.0`, `dio: ^5.9.2`, `exif: ^3.3.0`, `image: ^4.8.0`, `flutter_tts: ^4.2.0`, `flutter_local_notifications: ^18.0.0`, `background_downloader: ^9.6.6`, `share_plus: ^12.0.2`, `pmtiles: ^1.2.0`).
2. **Offline-first absolut:** nicio funcție critică de teren sau planificare (`J1-1..J1-4`, `J2-1..J2-3`, `J3-3`, `J4-1..J4-4`) nu are voie să blocheze UI-ul fără rețea. Analiza surface/waytype/SAC folosește fallback local pe DEM + tag-uri GPX când nu există internet; rutarea off-grid funcționează nativ offline; planner-ul POI se bazează pe cataloagele bundled (`salvamont_ro.json`, `romania_peaks_v1.json`) + cache Overpass local 30 zile; post-tură și Highlights folosesc `LiveOutbox` (`app/lib/services/outbox/live_outbox.dart`) pentru trimitere asincronă la revenirea semnalului.
3. **Siguranță SOS/BLE absolut neatinsă:** `app/lib/services/sos/**` și `app/lib/services/ble/**` sunt strict **read-only** pe tot parcursul `Wave J`. În `MainActivity.kt` (`app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt:119-129`), flag-urile de lock-screen SOS (`applySosLockScreen`) rămân complet izolate de logica `ScreenTimeoutMode.wakeForTurns` (`J4-1`).
4. **Compatibilitate Go PocketBase (migrare unică `1793800000`):** migrarea `db/migrations/1793800000_trail_highlights_and_trailview.go` vine după `1793700000_verified_ascents_and_reviews.go` și adaugă exclusiv colecții noi (`trail_highlights`, `trail_highlight_tips`, `trail_highlight_votes`, `trail_view_photos`) fără a altera tabelele/hook-urile existente `summit_logs`, `comments` sau `trail_reports`.
5. **Zero ObjectBox schema churn:** nu se modifică `app/lib/entities/local_settings_entity.dart` sau `app/lib/objectbox-model.json`. Preferințele noi din Wave J (`fitnessPaceLevel`, `maxSacGrade`, `avoidSteepHills`, `screenTimeoutMode`, `climbsAutoSwitchMode`, `offlineIncludeDem`, `offlineIncludePhotos`, `offlineIncludeHighlights`) se adaugă non-breaking cu valori default în `SmartOutdoorPrefsStore` (`smart_outdoor_prefs.json`), iar itinerariile Multi-Day se persistă atomic (`tmp + rename`) în `multi_day_plans.json` (`MultiDayPlanStore`).
6. **Convenții Riverpod 3 & i18n:** orice provider nou folosește `Notifier` / `NotifierProvider` / `Provider` simplu (zero `StateProvider`). Toate cheile ARB se introduc exclusiv în **Step 0** al fiecărui sub-val, cu diacritice românești corecte (`ă, â, î, ș, ț`) și ton uman, natural montan.
7. **Fără dublări din Wave I:** nu se re-implementează warm-up GPS, EWMA altitudine, lookahead smoother, watchdog baterie, track cropper, Sun Mode, Hold-to-Finish, profil bidirecțional, Voice Coach offline, verificare 75%/35m, pachete pe masiv, Trip Assistant, flyover 3D/2.5D, Heatmap, calorii Pandolf sau structura de bază `WatchGpxExporter`. De asemenea, chip-urile din `app/lib/models/trail_condition.dart` (`marcaj_bun`, `marcaj_sters`, `noroi`, `gheata`, `zapada`, `copac_cazut`, `izvorul_curge`, `aglomerat`, `liniste`) sunt păstrate ca atare.

---

## 2. Decizii Owner (`DJ-1` .. `DJ-16`)

Valorile marcate cu **\[DEFAULT RECOMANDAT\]** sunt cele pe care se bazează specificațiile task-urilor `J1..J4` dacă nu se solicită modificări înainte de execuție.

| ID | Întrebare / Compromis tehnic | Opțiuni | Default Recomandat |
|---|---|---|---|
| `DJ-1` | Sursa metadatelor de suprafață, waytype și grad tehnic (`SAC`/`MTB`) pe rutele din `RoutePlannerScreen` (`J1-1`) | A) Doar local din GPX/DEM (imprecis pentru asfalt vs macadam) · B) **Hibrid: `/api/v1/valhalla/trace-attributes` când e online (mapând `surface`, `use`, `sac_scale`, `bicycle_network`) + fallback determinist local (pantă DEM + altitudine + extensii GPX) offline** | **B** |
| `DJ-2` | Modelul de clasificare a dificultății (`J1-1`) | A) Păstrăm doar 3 etichete generice (`Easy / Moderate / Difficult`) · B) **Model dual complementar: Condiție fizică (`F1..F3`, efort km + D+) + Dificultate tehnică (`SAC T1..T6` pentru drumeție, `MTB S0..S5` pentru cicloturism/MTB)**, păstrând `TrailDifficulty` existent neatins | **B** |
| `DJ-3` | Calibrarea celor 5 niveluri de ritm/fitness (`FitnessPaceLevel`, `J1-2`) | A) Modificare permanentă a `walking_speed` în DB · B) **5 trepte locale (`relaxed = 1.28× durată`, `steady = 1.11×`, `moderate = 1.00×`, `fast = 0.88×`, `veryFast = 0.78×`) persistate în `SmartOutdoorPrefs` și injectate în planner, `TrailTimeCard`, `TripAssistantScorer` și ca prior inițial în `EtaCalculator`** | **B** |
| `DJ-4` | Rezolvarea segmentelor blocate (`SegmentState.blocked`) în `RoutePlannerScreen` (`J1-3`) | A) Retry loop sau linie dreaptă automată · B) **Sheet explicit cu 3 acțiuni: „Pe poteca cea mai apropiată”, „Continuă direct (off-grid)” (`SegmentState.offGrid`), „Mută punctul”**, cu linie punctată chihlimbar + anunț vocal dedicat în navigație | **B** |
| `DJ-5` | Detecția mersului în sens invers (`WrongDirectionDetector`, `J1-4`) | A) Alertă la primul fix înapoi (fals pozitiv la ac-de-păr / foto) · B) **Minim `4` fix-uri consecutive valide cu progres cumulativ `<= -60 m` și gardă anti-hairpin (`rază >= 25 m`), urmată de banner non-blocant cu 1-tap „Inversează traseul” + opțiune „Păstrează”** | **B** |
| `DJ-6` | Acțiuni rapide de buclă în `RouteAnchorListTab` (`J2-1`) | A) Doar buton manual pe ultimul punct · B) **Două chip-uri explicite: „Închide bucla” (`closeLoop`, rutează de la ultimul punct la #1) și „Dus-întors” (`makeOutAndBack`, oglindește ancorele `n-2..0` păstrând traseul)** | **B** |
| `DJ-7` | Sursa POI-urilor montane afișate în planner (`J2-2`) | A) Cerere live separată la fiecare pan · B) **Fuziune offline-first: date bundled (`salvamont_ro.json`, `romania_peaks_v1.json`) + `TrailNearbyPlacesService` Overpass extins cu izvoare (`natural=spring\|amenity=drinking_water`), refugii (`amenity=shelter`), gări/stații (`railway=station\|halt\|highway=bus_stop`) cu cache 30 zile și inserare la ocol minim** | **B** |
| `DJ-8` | Algoritmul Multi-Day Stage Splitter (`J2-3`) | A) Împărțire rigidă `totalDist / N` (te lasă în gol alpin fără apă) · B) **Optimizator DP pe efort echivalent (`distKm + gainM / 100`) în fereastră `±25%`, cu snap prioritar la cabane deschise / refugii / localități în `<= 1.2 km` și verificare automată apus + prag `> 1200 m D+/zi`** | **B** |
| `DJ-9` | Prognoza meteo de-a lungul rutei (`RouteWeatherTimelineService`, `J2-4`) | A) Doar vremea de la start · B) **4 checkpoint-uri decalate temporal (`Start`, `35%`, `Altitudine maximă`, `Final`) conform orei de plecare + `FitnessPaceLevel`, refolosind `MountainWeatherService` / Open-Meteo cu cache 6h și degradare offline la `RidgeSunsetCalculator`** | **B** |
| `DJ-10` | Politica anti-spam, încredere și confidențialitate pentru Highlights & Trail View (`J3-1..J3-3`) | A) Orice text/poză publicat direct · B) **`gps_verified` calculat strict server-side în Go (`summit_logs` verificat pe traseu SAU EXIF la `<= 50 m`), tips min `4` cuvinte / max `280` caractere, auto-ascundere la `3` raportări distincte, strip EXIF sensibil prin `verifyAndStripReportPhotoBytes` înainte de upload** | **B** |
| `DJ-11` | `ScreenTimeoutMode.wakeForTurns` pe Android vs iOS (`J4-1`) | A) `FLAG_KEEP_SCREEN_ON` mereu pornit · B) **Android: `MountainMotionPlugin.kt` gestionează keep-on sau wake temporar `<= 18 s` la `<= 120 m` înainte de viraj/off-trail, strict separat de SOS; iOS: `isIdleTimerDisabled` în foreground + notificare time-sensitive când e blocat** | **B** |
| `DJ-12` | Pragurile de detecție urcări live (`ClimbSegmentDetector`, `J4-2`) | A) Orice pantă > 3% · B) **Minim `+80 m` D+, pantă medie `>= 5.0%`, lungime `>= 400 m` (fuzionând coborâri `< 20 m` sau `< 150 m`), scor `S = lengthM * pow(avgGradePct, 1.5)` -> 4 grade (`Ușoară`, `Medie`, `Grea`, `Alpină`), auto-switch default `climbsOnly`** | **B** |
| `DJ-13` | Reminder revenire la start (`ReturnToStartDetector`, `J4-2`) | A) Alertă imediat ce ești lângă start · B) **Armat doar după `>= 1.500 m` parcurși și depărtare `>= 300 m`; declanșează o singură dată pe sesiune la revenirea `<= 60 m` de start + staționare `>= 180 s`** | **B** |
| `DJ-14` | Granularitate descărcări offline & delta sync (`J4-3`) | A) Re-descărcare completă a întregului masiv · B) **`OfflineDownloadProfile` (vector + GPX obligatorii; DEM / Poze Trail View / Highlights toggle-abile) + `syncMassifDelta` pe `updated` și buton batch „Actualizează regiunile vechi”** | **B** |
| `DJ-15` | Integrare ceasuri Garmin / COROS / Suunto / Wear OS (`J4-3`) | A) OAuth API proprietar sau BLE proprietary · B) **Clean-room universal: extindere `WatchGpxExporter` cu `<rte>`/`<rtept>` course-points + `<sym>` standard + notificare Wear OS live prin `WearableExtender` în `NavLockScreenPresenter`** | **B** |
| `DJ-16` | Descoperire din pin pe hartă în `MapScreen` (`J4-4`) | A) Doar „Planifică traseu de aici” · B) **Adăugare buton companion „Trasee care pornesc de aici (5 km)” cu expansiune la `15 km`, filtrare offline-first în bibliotecă + badge „Acces tren CFR” dacă există gară la `<= 3 km`** | **B** |

---

## 3. Contracte Tehnice Exacte (`CJ-1` .. `CJ-12`)

### `CJ-1`: Clasificare Surface, WayType, `SAC T1–T6` & `MTB S0–S5` (`J1-1`)
Fișier nou: `app/lib/util/route/route_surface_waytype_analyzer.dart`
```dart
enum RouteSurfaceKind {
  asphalt,
  paved,
  gravel,
  forestRoad,
  singletrack,
  alpinePath,
  screeRock,
  offGrid,
}

enum RouteWayType {
  road,
  cycleway,
  forestTrack,
  footpath,
  hikingPath,
  mountainPath,
  alpinePath,
  offGrid,
}

enum SacHikingGrade { t1, t2, t3, t4, t5, t6 }
enum MtbSingletrackGrade { s0, s1, s2, s3, s4, s5 }
enum FitnessEffortLevel { f1, f2, f3 }

class RouteTypedSpan {
  const RouteTypedSpan({
    required this.startDistanceM,
    required this.endDistanceM,
    required this.surface,
    required this.wayType,
    this.sacGrade,
    this.mtbGrade,
    this.maxGradePct = 0.0,
  });

  final double startDistanceM;
  final double endDistanceM;
  final RouteSurfaceKind surface;
  final RouteWayType wayType;
  final SacHikingGrade? sacGrade;
  final MtbSingletrackGrade? mtbGrade;
  final double maxGradePct;

  double get lengthM => (endDistanceM - startDistanceM).clamp(0.0, double.infinity);
}

class DualRouteDifficulty {
  const DualRouteDifficulty({
    required this.fitnessLevel,
    this.maxSacGrade,
    this.maxMtbGrade,
  });

  final FitnessEffortLevel fitnessLevel;
  final SacHikingGrade? maxSacGrade;
  final MtbSingletrackGrade? maxMtbGrade;
}
```
*Endpoint proxy SvelteKit nou (`web/src/routes/api/v1/valhalla/trace-attributes/+server.ts`):*
- `POST /api/v1/valhalla/trace-attributes`: primește `{ shape: [{lat, lon}], costing: 'pedestrian'|'bicycle', costing_options? }` (max 500 puncte via `buildNavShape`), apelează Valhalla `/trace_attributes` cu `shape_match: "map_snap"` și `filters: { attributes: ["edge.surface", "edge.use", "edge.sac_scale", "edge.bicycle_network", "edge.length", "edge.mean_elevation", "matched.point", "matched.distance_from_trace_point"], action: "include" }`.
- *Fallback offline determinist (`RouteSurfaceWaytypeAnalyzer.inferFromGeometry`):* când nu există răspuns Valhalla sau segmentul e `SegmentState.offGrid`:
  - `offGrid` -> `RouteSurfaceKind.offGrid`, `RouteWayType.offGrid`;
  - `ele >= 1950 m && |grade| >= 22%` -> `screeRock` + `alpinePath` + `SacHikingGrade.t4`;
  - `ele >= 1650 m && |grade| >= 14%` -> `alpinePath` + `mountainPath` + `SacHikingGrade.t3`;
  - `|grade| < 6% && ele < 1300 m` (fără tag potecă) -> `forestRoad` + `forestTrack` + `SacHikingGrade.t1`;
  - implicit montan -> `singletrack` + `hikingPath` + `SacHikingGrade.t2`.
- *Compatibilitate `SurfaceBreakdown`:* `SurfaceBreakdown` din `app/lib/components/trail/surface_breakdown_bar.dart` se extinde cu constructor `SurfaceBreakdown.fromTypedSpans(List<RouteTypedSpan>)` care agregă în cele 4 categorii vizuale (`trail`, `forestRoad`, `rock`, `asphalt`) păstrând 100% testele Wave I.

---

### `CJ-2`: `FitnessPaceLevel` & Extensie Non-Breaking `SmartOutdoorPrefs` (`Step 0 J1`)
Fișier existent: `app/lib/util/navigation/smart_outdoor_prefs_store.dart`
```dart
enum FitnessPaceLevel {
  relaxed(1.28, 0.78),
  steady(1.11, 0.90),
  moderate(1.00, 1.00),
  fast(0.88, 1.14),
  veryFast(0.78, 1.28);

  const FitnessPaceLevel(this.durationMultiplier, this.speedMultiplier);
  final double durationMultiplier;
  final double speedMultiplier;
}
```
Câmpuri noi în `SmartOutdoorPrefs` (toate cu default-uri safe la `fromJson` pentru compatibilitate totală cu fișiere JSON din Wave I):
- `FitnessPaceLevel fitnessPaceLevel` (default `FitnessPaceLevel.moderate`)
- `SacHikingGrade? maxSacGrade` (default `null` = fără limită)
- `bool avoidSteepHills` (default `false`)
- `ScreenTimeoutMode screenTimeoutMode` (default `ScreenTimeoutMode.systemDefault`)
- `ClimbsAutoSwitchMode climbsAutoSwitchMode` (default `ClimbsAutoSwitchMode.climbsOnly`)
- `bool offlineIncludeDem` (default `true`)
- `bool offlineIncludePhotos` (default `false`)
- `bool offlineIncludeHighlights` (default `true`)

---

### `CJ-3`: Segmente Off-Grid în Planner & Voce (`J1-3`)
Fișier existent: `app/lib/models/route_anchor.dart`
```dart
enum SegmentState {
  routed,
  straight,
  blocked,
  offGrid, // NOU: segment acceptat explicit în afara rețelei OSM (linie directă sau A* DEM)
}

enum OffGridResolutionChoice {
  routeToNearest,
  continueOffGrid,
  moveAnchor,
}
```
Extensie `VoiceCueKind` în `app/lib/util/navigation/voice_cue_planner.dart`:
- Adaugă valorile: `offGridApproach` (120 m înainte de un segment marcat off-grid), `offGridEntered`, `wrongDirection` (prioritate 3 — bypass cooldown manevră).

---

### `CJ-4`: `WrongDirectionDetector` & Inversare Traseu Activ (`J1-4`)
Fișier nou: `app/lib/util/navigation/wrong_direction_detector.dart`
```dart
class WrongDirectionSnapshot {
  const WrongDirectionSnapshot({
    required this.isWrongDirection,
    required this.consecutiveReverseFixes,
    required this.cumulativeReverseMeters,
  });
  final bool isWrongDirection;
  final int consecutiveReverseFixes;
  final double cumulativeReverseMeters;
}

class WrongDirectionDetector {
  WrongDirectionDetector({
    this.minReverseMeters = 60.0,
    this.minConsecutiveFixes = 4,
    this.hairpinGuardRadiusM = 25.0,
    this.cooldown = const Duration(seconds: 120),
  });

  final double minReverseMeters;
  final int minConsecutiveFixes;
  final double hairpinGuardRadiusM;
  final Duration cooldown;

  WrongDirectionSnapshot evaluate({
    required double alongTrackM,
    required double crossTrackM,
    required bool isOffTrail,
    required double userLat,
    required double userLon,
    required DateTime timestamp,
  });

  void suppressForSession();
  void reset();
}
```
*Invariant hairpin:* Dacă distanța euclidiană de la punctul de întoarcere inițial până la poziția curentă este `< hairpinGuardRadiusM` (`25 m`) sau `isOffTrail == true`, progresul negativ pe proiecție NU incrementă contorul de sens invers (evită alerte false la serpentine strânse). Helper-ul `reverseActiveNavigationTrack(Gpx, List<Waypoint>)` inversează lista de puncte GPX și recalculează `distanceFromStart` pe waypoint-uri fără a pierde `rawBreadcrumb`-ul deja înregistrat.

---

### `CJ-5`: POI-uri Montane în Planner & Inserare la Ocol Minim (`J2-2`)
Fișier nou: `app/lib/services/planner_poi_service.dart`
```dart
enum PlannerPoiCategory {
  hutRefuge,
  water,
  trainBus,
  parking,
  salvamont,
  peakPass,
}

class PlannerPoiItem {
  const PlannerPoiItem({
    required this.id,
    required this.name,
    required this.category,
    required this.lat,
    required this.lon,
    this.elevationM,
    this.openNow,
    this.phone,
    this.isOfflineBundled = false,
  });
  // ...
}
```
*Algoritm `insertAnchorOptimalDetourIndex(List<RouteAnchor> anchors, double lat, double lon)`:*
- Pentru 0 sau 1 ancore: adaugă la final.
- Pentru `>= 2` ancore: evaluează fiecare inserție între `(i, i+1)` minimizând costul `dist(anchor[i], poi) + dist(poi, anchor[i+1]) - dist(anchor[i], anchor[i+1])` (Haversine) și compară cu extensia de capăt `dist(anchor.last, poi)`. Returnează indexul optim `0..anchors.length`.

---

### `CJ-6`: `MultiDayStageSplitter` & `MultiDayPlanStore` (`J2-3`)
Fișier nou: `app/lib/util/route/multi_day_stage_splitter.dart`
```dart
class MultiDaySplitRequest {
  const MultiDaySplitRequest({
    this.targetDays,          // null -> calculat automat din targetHoursPerDay
    this.targetHoursPerDay = 6.0,
    this.fitnessPace = FitnessPaceLevel.moderate,
    this.snapToHuts = true,
    this.maxHutSnapDetourM = 1200.0,
    this.departureDate,
  });
  // ...
}

class MultiDayStage {
  const MultiDayStage({
    required this.dayNumber,
    required this.startDistanceM,
    required this.endDistanceM,
    required this.distanceM,
    required this.elevationGainM,
    required this.elevationLossM,
    required this.estimatedDurationSeconds,
    this.endAccommodation,
    this.hasDailyClimbWarning = false, // > 1200 m D+
    this.hasSunsetRisk = false,
    required this.points,
  });
  // ...
}

class MultiDayItinerary {
  const MultiDayItinerary({
    required this.id,
    required this.title,
    required this.stages,
    required this.totalDistanceM,
    required this.totalGainM,
  });
  // ...
}
```
*Formula de partiționare DP (`MultiDayStageSplitter.split`):*
- Efort echivalent per punct cumulat `E(i) = distKm(i) + gainM(i) / 100.0` (regula clasică alpină `100 m D+ ≈ 1 km`).
- Când `targetDays` este setat (`K` zile): ținta pe etapă este `E_target = E_total / K`; când e setat `targetHoursPerDay` (`H` ore): `E_target = H * 4.5 / fitnessPace.durationMultiplier`.
- Programare dinamică pe indici candidați (interval `[0.75 * E_target, 1.25 * E_target]`): costul tranziției `(i -> j)` este `pow((E(j) - E(i)) - E_target, 2) - hutBonus(j) - waterBonus(j)`, unde `hutBonus = 6.0` dacă există o cabană deschisă / refugiu la `<= maxHutSnapDetourM` de punctul `j`, `waterBonus = 2.0` dacă există izvor, penalizare `+12.0` dacă etapă depășește `1200 m D+`.
- `MultiDayPlanStore` (`app/lib/util/route/multi_day_plan_store.dart`): persistență atomică `tmp + rename` în `multi_day_plans.json` în `ApplicationSupportDirectory`.

---

### `CJ-7`: `RouteWeatherTimelineService` (`J2-4`)
Fișier nou: `app/lib/services/route_weather_timeline_service.dart`
```dart
class RouteWeatherCheckpoint {
  const RouteWeatherCheckpoint({
    required this.labelKey, // 'start' | 'mid' | 'peak' | 'finish'
    required this.distanceM,
    required this.elevationM,
    required this.estimatedTime,
    this.temperatureC,
    this.windKmh,
    this.precipProbabilityPct,
    this.weatherCode,
    this.isAfterRidgeSunset = false,
  });
  // ...
}

class RouteWeatherTimeline {
  const RouteWeatherTimeline({
    required this.checkpoints,
    required this.isOfflineFallback,
    required this.generatedAt,
  });
  // ...
}
```
*Contract calcul ore:* pentru fiecare checkpoint la distanța cumulată `d_k` și urcare cumulată `g_k`, `estimatedTime = departureTime + Duration(seconds: baseSeconds(d_k, g_k) * fitnessPace.durationMultiplier)`. Offline (sau la eșec rețea) construiește timeline-ul complet cu `elevationM`, `estimatedTime` și `isAfterRidgeSunset` din `RidgeSunsetCalculator` (`isOfflineFallback = true`).

---

### `CJ-8`: Highlights, Tips, Voturi & Trail View (`J3-1` .. `J3-3`)
Migrare Go nouă: `db/migrations/1793800000_trail_highlights_and_trailview.go`
- **`trail_highlights`:** `trail_id` (text), `kind` (`point` | `segment`), `category` (`summit`, `viewpoint`, `spring`, `shelter`, `scrambling`, `exposed_ridge`, `photo_spot`, `hazard`), `title` (max 100), `description` (max 400), `lat` (number), `lon` (number), `ele` (number), `along_track_start_m` (number), `along_track_end_m` (number), `author` (relation/text), `upvotes` (number), `gps_verified` (bool), `private_land_warning` (bool), `report_count` (number), `hidden` (bool), `created`, `updated`.
- **`trail_highlight_tips`:** `highlight_id` (text), `author` (text), `tip` (text, min 4 cuvinte, max 280), `season_tag` (`spring`|`summer`|`autumn`|`winter`|`all`), `upvotes` (number), `gps_verified` (bool), `created`, `updated`.
- **`trail_highlight_votes`:** `target_type` (`highlight`|`tip`|`photo`), `target_id` (text), `actor_key` (text — user id sau `device_hash`), `vote` (`up`|`report`), index unic `(target_type, target_id, actor_key)`.
- **`trail_view_photos`:** `trail_id` (text), `highlight_id` (text opțional), `photo` (file max 5 MB, fără SVG!), `caption` (max 160), `lat` (number), `lon` (number), `ele` (number), `along_track_m` (number), `captured_month` (number `1..12`), `gps_verified` (bool), `upvotes` (number), `report_count` (number), `hidden` (bool), `author` (text), `created`, `updated`.

Endpoint-uri Go (`db/routes/trail_highlights.go` înregistrate atât pe `/live/...` cât și pe `/api/v1/live/...`):
- `GET /api/v1/live/trail/{id}/highlights` -> returnează highlights vizibile (`hidden == false`) + top tips + `trailViewCount`
- `POST /api/v1/live/trail/{id}/highlights` -> creează highlight + tip opțional; **server-side verifică** `summit_logs` verificat pe `trail_id` sau distanța coordonate `<= 50 m` de traseu pentru a seta `gps_verified`
- `POST /api/v1/live/highlights/{id}/tips` -> validare min 4 cuvinte (`len(strings.Fields(tip)) >= 4`) + sanitizare strictă `bluemonday.StrictPolicy()`
- `GET /api/v1/live/trail/{id}/trail-view?season=spring|summer|autumn|winter|all` -> poze Trail View ordonate după `along_track_m` și `upvotes`
- `POST /api/v1/live/trail/{id}/trail-view` -> multipart JPEG/PNG/WebP validat; strip/verify server-side; `captured_month` `1..12`
- `POST /api/v1/live/highlights/vote` -> `{ targetType, targetId, vote: "up"|"report", reason? }`; la `report_count >= 3` din actori unici, `hidden = true` automat.

---

### `CJ-9`: `TrailSeasonalityProfile` & `PostTourPhotoCandidate` (`J3-3`, `J3-4`)
Fișier nou: `app/lib/util/trail/trail_seasonality_calculator.dart`
```dart
enum SeasonPopularity { low, medium, high }

class SeasonalityMonthBucket {
  const SeasonalityMonthBucket({
    required this.month, // 1..12
    required this.popularity,
    required this.score, // 0..1
  });
  final int month;
  final SeasonPopularity popularity;
  final double score;
}

class TrailSeasonalityProfile {
  const TrailSeasonalityProfile({
    required this.months, // exact 12 intrări (Ian..Dec)
    required this.bestMonths,
    required this.alpineWinterAdvisory,
  });
  final List<SeasonalityMonthBucket> months;
  final List<int> bestMonths;
  final bool alpineWinterAdvisory; // true când maxElevationM >= 1800 m
}
```
*Regulă fallback Carpați:* când un traseu are `< 5` ascensiuni logate, `TrailSeasonalityCalculator` nu lasă graficul gol — sintetizează priorul altitudinal (`>= 1800 m`: Iun–Sep `HIGH`, Mai/Oct `MEDIUM`, Nov–Apr `LOW` cu `alpineWinterAdvisory = true`; `< 1200 m`: Apr–Nov `HIGH/MEDIUM`) și îl combină progresiv (ponderare Bayesiană) pe măsură ce sosesc `summit_logs` și `trail_view_photos`.

---

### `CJ-10`: `ScreenTimeoutMode` & `TurnScreenWakeController` (`J4-1`)
Fișiere native: `MountainMotionPlugin.kt`, `MainActivity.kt`, `MountainMotionPlugin.swift`, `mountain_motion_channel.dart`
```dart
enum ScreenTimeoutMode {
  keepOn,
  systemDefault,
  wakeForTurns,
}
```
Metode noi pe MethodChannel `"com.openwanderer.wanderer/mountain_motion"`:
- `setScreenKeepOn({required bool keepOn})` -> `Future<bool>`
  - Android: rulează pe `activity?.runOnUiThread`: adaugă/scoate `WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON`.
  - iOS: setează `UIApplication.shared.isIdleTimerDisabled = keepOn`.
- `pulseWakeScreenForTurn({int durationMs = 15000})` -> `Future<bool>`
  - Android: obține temporar `PowerManager.PARTIAL_WAKE_LOCK` / `SCREEN_BRIGHT_WAKE_LOCK | ACQUIRE_CAUSES_WAKEUP` (cu release determinist prin `mainHandler.postDelayed` la `durationMs.clamp(3000, 18000)` + `FLAG_KEEP_SCREEN_ON` temporar cât durează fereastra virajului, **fără** a atinge `setShowWhenLocked` al SOS-ului!).
  - iOS: dacă aplicația e în foreground, setează temporar `isIdleTimerDisabled = true` pentru `durationMs`; în background, returnează `false` ca `TurnScreenWakeController` să trimită o notificare locală `timeSensitive` via `NavAlertNotificationService`.

Fișier nou Dart: `app/lib/util/navigation/turn_screen_wake_controller.dart`
- Pure state machine cu timer injectabil: aprinde ecranul când `distToNextManeuverM <= 120.0` sau la alertă `offTrail` / `wrongDirection`; stinge după trecerea virajului (`+30 m`) sau timeout maxim `18 s`, cu cooldown minim `15 s` între impulsuri.

---

### `CJ-11`: `ClimbSegmentDetector`, `ClimbsAutoSwitchMode` & `ReturnToStartDetector` (`J4-2`)
Fișier nou: `app/lib/util/navigation/climb_segment_detector.dart`
```dart
enum ClimbDifficultyGrade { easy, moderate, hard, alpine }
enum ClimbsAutoSwitchMode { off, climbsOnly, both }

class DetectedClimbSegment {
  const DetectedClimbSegment({
    required this.index, // 1-based
    required this.startDistanceM,
    required this.endDistanceM,
    required this.lengthM,
    required this.elevationGainM,
    required this.avgGradePct,
    required this.maxGradePct,
    required this.score,
    required this.grade,
    required this.isDescent,
  });
  // ...
}
```
*Algoritm `ClimbSegmentDetector.detect(List<NavTrackPoint> points)`:*
- Parcurge punctele netezite, identifică secvențe ascendente (`grade >= 3.0%`), fuzionează văile intermediare scurte (`descent < 20 m` și `gap < 150 m`), reține urcările cu `lengthM >= 400.0`, `elevationGainM >= 80.0` și `avgGradePct >= 5.0`.
- `score = lengthM * pow(avgGradePct, 1.5)`: `< 15000 -> easy`, `< 45000 -> moderate`, `< 110000 -> hard`, `>= 110000 -> alpine`.
- `ReturnToStartDetector` (`app/lib/util/navigation/return_to_start_detector.dart`): `armDistanceM = 1500.0`, `minExcursionFromStartM = 300.0`, `returnRadiusM = 60.0`, `stationaryConfirmDuration = Duration(seconds: 180)`. Emite un singur event per tură.

---

### `CJ-12`: `OfflineDownloadProfile`, `MassifDeltaPlan` & `WatchCoursePoint` (`J4-3`)
Extensie `app/lib/services/massif_offline_pack_service.dart`:
```dart
class OfflineDownloadProfile {
  const OfflineDownloadProfile({
    this.includeDem = true,
    this.includePhotos = false,
    this.includeHighlights = true,
  });
  final bool includeDem;
  final bool includePhotos;
  final bool includeHighlights;
}

class MassifDeltaPlan {
  const MassifDeltaPlan({
    required this.massifId,
    required this.changedTrailIds,
    required this.outdatedRegionPaths,
    required this.estimatedDeltaBytes,
  });
  // ...
}
```
Extensie `app/lib/util/gpx/watch_gpx_exporter.dart`:
- Adaugă generarea `<rte>` cu `<rtept>` sintetizate pentru viraje majore + puncte cheie (apă, refugiu, vârf, off-grid), păstrând `<trk>` ca **un singur `<trkseg>` continuu** conform regulii Garmin din `route_anchor_marks.dart:32-34`.
- Adaugă `NavWearableCuePayload` în `NavLockScreenPresenter` (Android `NotificationCompat.WearableExtender` hint / acțiune rapidă fără dependențe Wear SDK suplimentare).

---

## 4. Inventar Complet Chei ARB (Step 0 per Sub-Val)

> Toate cheile se adaugă exclusiv în `app/lib/i18n/app_en.arb` și `app/lib/i18n/app_ro.arb` în Step 0 al fiecărui sub-val, urmat de `flutter gen-l10n`. Zero coliziuni cu cheile existente. Diacritice complete (`ă, â, î, ș, ț`).

### Lot Step 0 — Sub-Val J1 (25 chei)
- `plannerTabAnchors`: `"Puncte"` / `"Waypoints"`
- `plannerTabElevation`: `"Altitudine"` / `"Elevation"`
- `plannerTabSettings`: `"Profil și ritm"` / `"Profile & pace"`
- `plannerFitnessLabel`: `"Ritmul tău"` / `"Your pace"`
- `plannerFitnessRelaxed`: `"Relaxat"` / `"Relaxed"`
- `plannerFitnessSteady`: `"Constant"` / `"Steady"`
- `plannerFitnessModerate`: `"Moderat"` / `"Moderate"`
- `plannerFitnessFast`: `"Alert"` / `"Fast"`
- `plannerFitnessVeryFast`: `"Sportiv"` / `"Very fast"`
- `plannerMaxSacLabel`: `"Limită dificultate montană (SAC)"` / `"Max alpine grade (SAC)"`
- `plannerAvoidSteepLabel`: `"Evită pantele foarte abrupte"` / `"Avoid steep slopes"`
- `plannerWaytypeBreakdownTitle`: `"Tipuri de drum"` / `"Way types"`
- `plannerDifficultyDualBadge`: `"Efort {fitness} · Tehnic {tech}"` / `"Fitness {fitness} · Tech {tech}"`
- `plannerOffGridTitle`: `"Punctul nu este pe o potecă marcată"` / `"Point isn't on a mapped trail"`
- `plannerOffGridBody`: `"Cum vrei să legăm acest segment?"` / `"How would you like to connect this segment?"`
- `plannerOffGridRouteNearest`: `"Pe poteca cea mai apropiată"` / `"Route to nearest trail"`
- `plannerOffGridContinueDirect`: `"Continuă direct (off-grid)"` / `"Continue off-grid"`
- `plannerOffGridMoveAnchor`: `"Mută punctul"` / `"Move waypoint"`
- `plannerOffGridRetry`: `"Încearcă din nou"` / `"Retry segment"`
- `plannerOffGridRetryingToast`: `"Recalculăm segmentul…"` / `"Retrying route…"`
- `navWrongDirectionTitle`: `"Mergi în sens invers față de traseu"` / `"Heading in the wrong direction"`
- `navWrongDirectionBody`: `"Ai mers {meters} m înapoi. Vrei să inversăm navigația?"` / `"You've moved {meters} m back along the route. Reverse navigation?"`
- `navWrongDirectionReverseAction`: `"Inversează"` / `"Reverse"`
- `navWrongDirectionKeepAction`: `"Păstrează"` / `"Keep original"`
- `navWrongDirectionReversedToast`: `"Am inversat sensul traseului."` / `"Navigation direction reversed."`

### Lot Step 0 — Sub-Val J2 (27 chei)
- `plannerCloseLoopAction`: `"Închide bucla"` / `"Close loop"`
- `plannerOutAndBackAction`: `"Dus-întors"` / `"Out & back"`
- `plannerAlertBannerTitle`: `"Atenționări pe traseu ({count})"` / `"Route alerts ({count})"`
- `plannerAlertNoWater`: `"Fără sursă de apă cunoscută pe {km} km"` / `"No known water source for {km} km"`
- `plannerPoiFilterAll`: `"Toate"` / `"All"`
- `plannerPoiHutRefuge`: `"Cabane & refugii"` / `"Huts & shelters"`
- `plannerPoiWater`: `"Izvoare"` / `"Water"`
- `plannerPoiTrainBus`: `"Tren & autobuz"` / `"Train & bus"`
- `plannerPoiParking`: `"Parcări"` / `"Parking"`
- `plannerPoiSalvamont`: `"Salvamont"` / `"Mountain rescue"`
- `plannerPoiIncludeOnRoute`: `"Include în traseu"` / `"Include on route"`
- `plannerPoiAddedToast`: `"Am adăugat „{name}” în traseu."` / `"Added \"{name}\" to route."`
- `multiDayOpenPlannerButton`: `"Împarte pe zile"` / `"Multi-day split"`
- `multiDayTitle`: `"Itinerariu pe zile"` / `"Multi-day itinerary"`
- `multiDayDaysLabel`: `"Număr de zile: {days}"` / `"Number of days: {days}"`
- `multiDayHoursPerDayLabel`: `"Ore pe zi: {hours} h"` / `"Hours per day: {hours} h"`
- `multiDaySnapToHutsLabel`: `"Oprește la cabane sau refugii"` / `"Snap stages to huts & shelters"`
- `multiDayDayTab`: `"Ziua {day}"` / `"Day {day}"`
- `multiDaySummaryTab`: `"Sumar"` / `"Summary"`
- `multiDayClimbWarning`: `"Zi solicitantă: peste {gainM} m D+"` / `"Heavy climb day: over {gainM} m gain"`
- `multiDaySunsetWarning`: `"Risc de întuneric după apusul local ({time})"` / `"Risk of darkness after ridge sunset ({time})"`
- `multiDayExportBundleButton`: `"Salvează etapele (GPX)"` / `"Export stages (GPX)"`
- `routeWeatherTitle`: `"Vremea pe traseu"` / `"Weather along route"`
- `routeWeatherOfflineFallback`: `"Fără semnal: afișăm altitudinea și orele estimate până la apus."` / `"Offline: showing elevation and sunset safety times."`
- `routeWeatherCheckpointStart`: `"Start"` / `"Start"`
- `routeWeatherCheckpointMid`: `"Mijloc"` / `"Mid"`
- `routeWeatherCheckpointPeak`: `"Altitudine max."` / `"High point"`
- `routeWeatherCheckpointFinish`: `"Final"` / `"Finish"`

### Lot Step 0 — Sub-Val J3 (25 chei)
- `trailHighlightsTitle`: `"Repere din teren"` / `"Trail highlights"`
- `trailHighlightsEmpty`: `"Niciun reper încă. Adaugă un sfat util la finalul turei."` / `"No highlights yet. Share a useful spot after your hike."`
- `trailHighlightsAddTipButton`: `"Adaugă sfat"` / `"Add tip"`
- `trailHighlightTipHint`: `"Sfaturi despre potecă, apă, pasaje expuse…"` / `"Tips on terrain, water, exposed sections…"`
- `trailHighlightTipTooShort`: `"Scrie cel puțin 4 cuvinte ca sfatul să fie util."` / `"Please write at least 4 words so your tip is helpful."`
- `trailHighlightHelpfulCount`: `"Util ({count})"` / `"Helpful ({count})"`
- `trailHighlightGpsVerifiedLabel`: `"Verificat GPS din teren"` / `"GPS-verified on trail"`
- `trailHighlightPrivateLandWarning`: `"Atenție: zonă cu acces restricționat sau teren privat."` / `"Note: restricted access or private land."`
- `trailViewTitle`: `"Poze din teren (Trail View)"` / `"Trail View photos"`
- `trailViewFilterSeasonAll`: `"Toate sezoanele"` / `"All seasons"`
- `trailViewFilterSpring`: `"Primăvară"` / `"Spring"`
- `trailViewFilterSummer`: `"Vară"` / `"Summer"`
- `trailViewFilterAutumn`: `"Toamnă"` / `"Autumn"`
- `trailViewFilterWinter`: `"Iarnă"` / `"Winter"`
- `trailViewReportTitle`: `"Raportează fotografia"` / `"Report photo"`
- `trailViewReportOutdated`: `"Nu mai reflectă terenul actual"` / `"Outdated conditions"`
- `trailViewReportWrongPosition`: `"Poziție greșită pe hartă"` / `"Wrong position on map"`
- `trailViewReportAccessBlocked`: `"Acces interzis sau proprietate privată"` / `"Access not permitted"`
- `postTourHighlightsTitle`: `"Propune repere din fotografiile tale"` / `"Suggest highlights from your photos"`
- `postTourHighlightsSubtitle`: `"Am găsit {count} poze realizate chiar pe potecă."` / `"Found {count} photos taken right along the trail."`
- `postTourHighlightsPublishButton`: `"Publică reperele selectate"` / `"Publish selected highlights"`
- `postTourPinHighlightButton`: `"Marchează reper"` / `"Pin highlight"`
- `seasonalityTitle`: `"Sezonalitate recomandată"` / `"Best time to go"`
- `seasonalityBestMonthsLabel`: `"Luni optime: {months}"` / `"Peak months: {months}"`
- `seasonalityWinterAdvisory`: `"Peste 1.800 m: iarna necesită colțari, piolet și verificare avalanșă."` / `"Above 1,800 m: winter requires crampons, ice axe, and avalanche check."`

### Lot Step 0 — Sub-Val J4 (27 chei)
- `navScreenTimeoutTitle`: `"Comportament ecran în navigare"` / `"Navigation screen timeout"`
- `navScreenTimeoutKeepOn`: `"Mereu aprins"` / `"Keep screen on"`
- `navScreenTimeoutSystem`: `"Setarea telefonului"` / `"System default"`
- `navScreenTimeoutWakeForTurns`: `"Aprinde doar înainte de viraje"` / `"Wake for approaching turns"`
- `navScreenTimeoutWakeShort`: `"Wake viraje"` / `"Turn wake"`
- `navClimbsTitle`: `"Urcări pe traseu"` / `"Upcoming climbs"`
- `navClimbsAutoSwitchLabel`: `"Deschide automat la urcări"` / `"Auto-open on climbs"`
- `navClimbsAutoSwitchOff`: `"Oprit"` / `"Off"`
- `navClimbsAutoSwitchClimbs`: `"Doar urcări"` / `"Climbs only"`
- `navClimbsAutoSwitchBoth`: `"Urcări și coborâri"` / `"Climbs & descents"`
- `navClimbsPositionLabel`: `"Urcarea {current} din {total}"` / `"Climb {current} of {total}"`
- `navClimbsRemainingAscent`: `"Rămas de urcat: +{meters} m"` / `"Ascent left: +{meters} m"`
- `navClimbsUpcomingWaypoints`: `"Puncte următoare"` / `"Upcoming waypoints"`
- `returnToStartReminderTitle`: `"Ai ajuns înapoi la punctul de start"` / `"Back at your starting point"`
- `returnToStartReminderBody`: `"Ești oprit de câteva minute lângă start. Încheiem înregistrarea?"` / `"You've stopped near the start. Finish recording this activity?"`
- `returnToStartStopNowAction`: `"Finalizează tura"` / `"Finish activity"`
- `returnToStartKeepGoingAction`: `"Continuă"` / `"Keep recording"`
- `offlineProfileTitle`: `"Ce includem în descărcările offline"` / `"Offline download layers"`
- `offlineProfileIncludeDem`: `"Relief DEM & pante (~18 MB/regiune)"` / `"Terrain DEM & slope (~18 MB/region)"`
- `offlineProfileIncludePhotos`: `"Poze Trail View & repere"` / `"Trail View & highlight photos"`
- `offlineProfileIncludeHighlights`: `"Sfaturi & repere text din teren"` / `"Trail highlight tips & text"`
- `offlineDeltaUpdateAllButton`: `"Actualizează {count} regiuni ({sizeMb} MB)"` / `"Update {count} regions ({sizeMb} MB)"`
- `offlineDeltaUpToDateBadge`: `"Hărțile offline sunt la zi"` / `"Offline maps up to date"`
- `mapDropPinTrailsNearbyAction`: `"Trasee care pornesc de aici"` / `"Trails starting nearby"`
- `mapDropPinNearbySheetTitle`: `"Trasee pe o rază de {km} km"` / `"Trails within {km} km"`
- `mapDropPinTrainBadge`: `"Gară CFR aproape"` / `"Train access nearby"`
- `mapDropPinEmpty`: `"Niciun traseu salvat în rază. Încearcă la 15 km sau planifică unul nou."` / `"No trails found nearby. Expand to 15 km or plan a new route."`
