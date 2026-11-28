# Wave I — Contracte, Decizii Owner & Inventar ARB

> Document de referință unic pentru sub-valurile `I1`, `I2`, `I3` și `I4`. Niciun agent nu schimbă semnăturile contractelor `CI-*`, cheile ARB sau stările persistente fără actualizarea acestui fișier.

---

## 1. Constrângeri Globale de Inginerie

1. **Zero dependențe noi fără gate explicit:** singurele pachete externe evaluate sunt `flutter_tts` (`DI-5`, I3) și `health` (`DI-15`, I4). Orice alt feature folosește stiva existentă din `app/pubspec.yaml` (`fl_chart`, `maplibre`, `geolocator`, `tracelet`, `gpx`, `flutter_local_notifications`, `background_downloader`, `share_plus`, `flutter_rotation_sensor`).
2. **Offline-first absolut:** niciun drum critic (`I1-1..I1-5`, `I2-1..I2-5`, `I3-1`, `I3-3`, `I3-5`, `I4-1`, `I4-2`, `I4-4`) nu are voie să blocheze UI-ul sau să eșueze fără rețea. `I3-2` salvează dovada de verificare local și o atașează în coada de sincronizare dacă nu există semnal.
3. **Siguranță SOS/BLE neatinsă:** `app/lib/services/sos/**` și `app/lib/services/ble/**` sunt read-only pe tot parcursul Wave I.
4. **Compatibilitate Go PocketBase:** migrarea `db/migrations/1793700000_verified_ascents_and_reviews.go` adaugă câmpuri opționale/nullable sau cu default fals (`gps_verified`, `coverage_ratio`, `matched_trail_distance_m`) păstrând intact câmpul existent `ascent_verified` din `db/hooks/summit_log_ascent.go`.
5. **Convenții Riverpod & ObjectBox:** fără `StateProvider`, fără modificare a `app/lib/entities/local_settings_entity.dart` sau `objectbox-model.json` — toate setările noi din Wave I stau în `SmartOutdoorPrefsStore` (`smart_outdoor_prefs.json`, atomic tmp+rename la fel ca `StrideStore` în `app/lib/util/navigation/nav_fix_pipeline.dart:354-403`).

---

## 2. Decizii Owner (`DI-1` .. `DI-16`)

Valorile marcate cu **\[DEFAULT RECOMANDAT\]** sunt cele folosite în specificațiile task-urilor dacă nu ceri altfel înainte de startul execuției.

| ID | Întrebare / Compromis tehnic | Opțiuni | Default Recomandat |
|---|---|---|---|
| `DI-1` | Pragul de warm-up GPS la startul turei (`I1-1`) | A) Strict AllTrails (`10` fix-uri cu `hAcc < 8 m`) · B) Adaptat montan (canion/pădure): **`6` fix-uri cu `hAcc <= 12 m` sau timeout hard `15 s`** | **B** (evită pierderea primelor 2–3 min de start în pădure densă) |
| `DI-2` | Prag minim de mișcare între breadcrumb-uri (`I1-1`) | A) Fix `5.0 m` · B) **Dinamic `max(3.0, horizontalAccuracyM * 0.75)` plafonat la `[3.0, 20.0] m`** cu reset la `stationary == true` sau gap `> 10s` | **B** |
| `DI-3` | Politica de netezire pe hartă vs fișierul GPX salvat (`I1-3`) | A) Suprascrie GPX-ul brut cu linia netezită · B) **Dual-path: `rawBreadcrumb` fidel în GPX/verificare, `displayFix` cu lookahead 3 puncte + amortizare coridor pe hartă** | **B** (protejează integritatea GPX și ascensiunile) |
| `DI-4` | Număr maxim de reporniri automate GPS de către `GpsHealthWatchdog` (`I1-4`) | A) Nelimitat · B) **Maxim `3` reporniri per sesiune cu cooldown crescător (`10s, 30s, 60s`), apoi doar alertă UI „Repornește GPS / Verifică modul baterie”** | **B** (protejează bateria în ture lungi) |
| `DI-5` | Librărie TTS offline pentru `I3-1` (`VoiceCuePlanner`) | A) Doar tonuri/beeps locale fără voce · B) **Adăugare `flutter_tts` în `app/pubspec.yaml`** cu voci locale RO/EN de pe dispozitiv | **B** (necesită verificare voci RO/EN preinstalate pe Android/iOS în `Step 0 I3`) |
| `DI-6` | Când vorbește ghidul vocal `VoiceCuePlanner` implicit (`I3-1`) | A) Pornit implicit · B) **Opt-in explicit din `NavButtonRow` / Setări (default `false`), cu switch rapid în bara de navigare** | **B** (respectă liniștea pe munte dacă utilizatorul nu cere voce) |
| `DI-7` | Criteriul „Parcurs / Recenzie Verificată” (`I3-2`) | A) Doar summit `<= 60 m` (existent în `summit_log_ascent.go`) · B) **Complementar: `TrailCompletionVerifier` cu `coverage_ratio >= 0.75` în coridor `<= 35.0 m`**, păstrând `ascent_verified` neatins | **B** |
| `DI-8` | Limita de overlay-uri active simultane pe hartă (`I2-3`) | A) Fără limită (actual) · B) **Maxim `3` overlay-uri simultan** (plus stratul de bază), cu snackbar blând la a 4-a încercare | **B** (evită supraîncărcarea GPU și ilizibilitatea în soare) |
| `DI-9` | Acțiunea „Oprește tura” din HUD (`I2-3`) | A) Tap unic + sheet · B) **Hold-to-Finish `1.5 s` pe butonul `rec-stop-btn` cu feedback haptic** + suport „Activare tap-uri accesibilitate” în dialog | **B** |
| `DI-10` | Sun Mode (contrast maxim pe soare puternic, `I2-1`) | A) Doar Manual în Setări & HUD · B) **Toggle rapid în HUD/Setări + sugestie automată (non-forțată) când lux/oră zi + mod navigare activ** | **B** |
| `DI-11` | Declanșator auto-detecție „Ai uitat să oprești tura în mașină?” (`I1-5`) | A) Doar buton manual „Taie traseul” · B) **Buton manual mereu disponibil + banner automat în `TourDoneScreen` dacă ultimele fix-uri au `speed > 5.5 m/s` (`~20 km/h`) cel puțin `90 s` la final** | **B** |
| `DI-12` | Dimensiunea descărcării per masiv (`I3-4`) | A) Tile-uri până la zoom 17 (foarte mare) · B) **Implicit zoom offline optim montan (max z15 raster/vector + DEM + toate traseele GPX și POI Salvamont/ape din masiv)** cu afișare MB exactă și verificare `disk_space_2` înainte de start | **B** |
| `DI-13` | `TrailFlyoverController` pe harta MapLibre (`I4-2`) | A) Blocat cât timp `kTerrain3dSupported == false` · B) **Animație cameră `15 s` (`pitch: 60°`, `bearing` orientat pe tangentă + `hillshade-exaggeration: 0.8` fallback 2.5D când `kTerrain3dSupported == false`, DEM 3D nativ când va fi activat)** | **B** |
| `DI-14` | Coordonate expuse în `ActivityHeatmapScreen` & Recap (`I4-3`) | A) Toate traseele publice cu start exact · B) **Heatmap strict local pe dispozitiv (nu se urcă public); Recap-ul respectă Privacy Zone existente (`200m`/`500m`/`1km` trim la start/final dacă nu e traseu public oficial)** | **B** |
| `DI-15` | Integrare Health Connect / Apple HealthKit (`I4-4`) | A) Obligatorie în `I4-4` · B) **Integrată ca adaptor opțional cu `health` doar după verificare permisiuni Android 14 & fără `pod install` automat; exportul GPX Watch & `CalorieEstimator` funcționează 100% independent** | **B** |
| `DI-16` | Export GPX pentru ceasuri Garmin / COROS / Suunto (`I4-4`) | A) OAuth API proprietar · B) **Clean-room universal: generare GPX 1.1 validat cu `<wpt>` (surse apă, refugii, vârfuri, marcaj) + `<rte>`/`<trk>` compatibil Garmin Connect / COROS / Suunto share intent OS (zero chei API necesare)** | **B** |

---

## 3. Contracte Tehnice Exacte (`CI-1` .. `CI-12`)

### `CI-1`: Extensie non-breaking `NavFix` & `FilteredFix` (`I1-1`, `I1-2`, `I1-3`)
Fișier: `app/lib/util/navigation/nav_fix.dart`
```dart
class NavFix {
  const NavFix({
    required this.lat,
    required this.lon,
    required this.accuracyM,
    required this.time,
    this.speedMps,
    this.courseDeg,
    this.altitudeM,
    this.verticalAccuracyM, // NOU (nullable, default null -> retro-compatibil 100%)
  });

  final double lat;
  final double lon;
  final double accuracyM;
  final DateTime time;
  final double? speedMps;
  final double? courseDeg;
  final double? altitudeM;
  final double? verticalAccuracyM;
}

class FilteredFix {
  // câmpurile existente +
  final double? verticalAccuracyM;
  final bool isWarmup; // true cât timp ColdStartWarmupGate nu a confirmat lock stabil
  final double? displayLat; // coordonată netezită strict vizual (`I1-3`), null -> folosește lat
  final double? displayLon; // coordonată netezită strict vizual (`I1-3`), null -> folosește lon
}
```
*Invariant:* Toate instanțierile existente `NavFix(...)` / `FilteredFix(...)` din teste rămân valide cu valorile default `verticalAccuracyM = null`, `isWarmup = false`, `displayLat = null`, `displayLon = null`.

---

### `CI-2`: `FixRejectReason` & `ColdStartWarmupGate` (`I1-1`)
Fișiere: `app/lib/util/navigation/fix_plausibility_gate.dart`, `app/lib/util/navigation/cold_start_warmup_gate.dart`
```dart
enum FixRejectReason {
  invalid,
  poorAccuracy,
  afterTierChange,
  tooFast,
  moreThanSteps,
  outOfOrderTimestamp, // NOU: fix.time <= lastAcceptedTime (sau diff <= 0 ms)
  belowMinDistance,    // NOU: stepM < max(3.0, min(20.0, fix.accuracyM * 0.75)) când nu e staționar
}

class ColdStartWarmupGate {
  ColdStartWarmupGate({
    this.requiredGoodFixes = 6,
    this.maxWarmupAccuracyM = 12.0,
    this.maxWarmupWait = const Duration(seconds: 15),
  });

  /// Returnează `true` după ce s-au acumulat [requiredGoodFixes] cu
  /// `accuracyM <= maxWarmupAccuracyM` SAU a expirat [maxWarmupWait] de la [sessionStart].
  bool evaluate(NavFix fix, {required DateTime sessionStart});
  int get acceptedWarmupFixes;
  bool get isLocked;
  void reset();
}
```

---

### `CI-3`: `WeightedGpsAltitudeFilter` (`I1-2`)
Fișier nou: `app/lib/util/navigation/weighted_gps_altitude_filter.dart`
```dart
class AltitudeEwmaConfig {
  const AltitudeEwmaConfig({
    this.windowSize = 8,
    this.accuracyWeightingStrength = 1.5,
    this.recencyWeightingStrength = 0.35,
    this.elevationChangeThresholdM = 2.0,
    this.distanceThresholdM = 5.0,
    this.maxVerticalAccuracyM = 100.0,
  });
  // ...
}

class WeightedGpsAltitudeFilter {
  WeightedGpsAltitudeFilter({this.config = const AltitudeEwmaConfig()});

  /// Returnează altitudinea netezită sau `null` dacă verticalAccuracy <= 0 sau > maxVerticalAccuracyM.
  /// Folosit când dispozitivul NU are barometru activ (`BaroAltitudeFilter.hasBaroSamples == false`)
  /// sau ca referință secundară la ancorele DEM.
  double? push({
    required double altitudeM,
    required double? verticalAccuracyM,
    required double horizontalAccuracyM,
    required double cumulativeDistanceM,
    required DateTime time,
  });

  void reset();
}
```
*Formulă ponderi pentru fereastra `k = 0..n-1` (`k = n-1` cel mai recent):*
- `effVAcc = (vAcc != null && vAcc > 0) ? vAcc : max(hAcc * 1.5, 6.0)`
- `wAcc_k = 1.0 / pow(effVAcc_k, config.accuracyWeightingStrength)`
- `wRec_k = exp(-config.recencyWeightingStrength * (n - 1 - k))`
- `eleFiltered = sum(ele_k * wAcc_k * wRec_k) / sum(wAcc_k * wRec_k)`
- Actualizare ascensiune/coborâre doar dacă `|eleFiltered - lastCommittedEle| >= elevationChangeThresholdM` ȘI `distanceSinceLastCommit >= distanceThresholdM`.

---

### `CI-4`: `LookaheadTrailSmoother` (`I1-3`)
Fișier nou: `app/lib/util/navigation/lookahead_trail_smoother.dart`
```dart
class LookaheadTrailSmoother {
  LookaheadTrailSmoother({
    this.minLookaheadCount = 3,
    this.maxSnapCorridorM = 28.0,
    this.softPullFactor = 0.55,
  });

  /// Reține o fereastră mică de 3 fix-uri brute și calculează coordonata vizuală netezită.
  /// NU afectează `rawBreadcrumb`; folosit exclusiv pentru `FilteredFix.displayLat/displayLon`
  /// și marker-ul/camera de pe hartă.
  ({double lat, double lon})? smooth({
    required NavFix fix,
    List<({double lat, double lon})>? trailPolyline,
    int? activeSegmentHintIndex,
  });

  void reset();
}
```
*Regulă anti-telepoarte pe bucle (switchback protection):* Caută cel mai apropiat punct de pe `trailPolyline` doar într-o fereastră locală `[hint - 12 .. hint + 25]` de segmente (dacă `activeSegmentHintIndex != null`) pentru a nu sări peste o buclă paralelă apropiată pe munte!

---

### `CI-5`: Bridge Baterie & `GpsHealthWatchdog` (`I1-4`)
Metode noi pe MethodChannel `"com.openwanderer.wanderer/mountain_motion"` (`MountainMotionPlugin.kt` & `MountainMotionPlugin.swift` & `mountain_motion_channel.dart`):
- `getBatteryHealthStatus()` -> `{ "batteryLevel": int, "isCharging": bool, "isPowerSaveMode": bool, "isIgnoringBatteryOptimizations": bool }` (pe iOS: `isPowerSaveMode = ProcessInfo.processInfo.isLowPowerModeEnabled`, `isIgnoringBatteryOptimizations = true`).
- `requestIgnoreBatteryOptimizations()` -> `bool` (deschide `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` / setările aplicației dacă refuzat).

Fișier nou: `app/lib/util/navigation/gps_health_watchdog.dart`
```dart
enum GpsHealthIssueKind {
  healthy,
  noLocation,         // 0 fix-uri noi > 30s (când nu e staționar / sleepy intentional)
  oldLocation,        // fix.time mai vechi de 90s față de wall clock în mod activ
  accuracyExcursion,  // >= 10 respingeri consecutive sau hAcc > 150m repetat
  duplicateLocation,  // >= 30 fix-uri identice consecutive în timpul mișcării (pas detectat)
  batterySaverBlocking, // isPowerSaveMode == true && !isIgnoringBatteryOptimizations
}

class GpsHealthSnapshot {
  final GpsHealthIssueKind issue;
  final int warningCount;
  final int autoRecoveryAttempts;
  final int consecutiveDrops;
  final int consecutiveDuplicates;
  final double? lastAccuracyM;
  final DateTime? lastFixAgeAt;
  final bool isPowerSaveMode;
  final bool isIgnoringBatteryOptimizations;
  // ...
}
```

---

### `CI-6`: `GpsTrackCropper` (`I1-5`)
Fișier nou: `app/lib/util/gpx/gps_track_cropper.dart`
```dart
class VehicleTailSuggestion {
  const VehicleTailSuggestion({
    required this.suggestedEndIndex,
    required this.vehicleDuration,
    required this.maxDetectedSpeedMps,
  });
  final int suggestedEndIndex;
  final Duration vehicleDuration;
  final double maxDetectedSpeedMps;
}

class TrackCropPreview {
  final int startIndex;
  final int endIndex;
  final double distanceM;
  final double elevationGainM;
  final Duration duration;
  // ...
}

class GpsTrackCropper {
  static VehicleTailSuggestion? detectVehicleTail(
    List<NavTrackPoint> points, {
    double speedThresholdMps = 5.5, // ~20 km/h
    Duration minSustainedDuration = const Duration(seconds: 90),
  });

  static TrackCropPreview preview(List<NavTrackPoint> points, int startIndex, int endIndex);
  static Gpx cropGpx(Gpx source, int startIndex, int endIndex);
}
```

---

### `CI-7`: `SmartOutdoorPrefsStore` (`Step 0 I1` -> folosit în `I1..I4`)
Fișier nou: `app/lib/util/navigation/smart_outdoor_prefs_store.dart` (pattern atomic tmp+rename din `StrideStore`):
```dart
class SmartOutdoorPrefs {
  final bool sunModeEnabled;
  final bool voiceCoachEnabled;
  final int voiceMinIntervalSeconds; // default 20
  final bool voiceAnnounceMarkings;  // default true
  final double? peakFinderCompassOffsetDeg; // null => necalibrat
  final bool wifiAutoDownloadSaved;  // default false
  final double? userWeightKg;        // opțional pentru Pandolf I4-4 (default 75.0)
  final double? packWeightKg;        // opțional rucsac (default 6.0)
  // JSON serialize + copyWith
}
```

---

### `CI-8`: `OutdoorTokens` (`I2-1`)
Fișier nou: `app/lib/theme/outdoor_tokens.dart` (`ThemeExtension<OutdoorTokens>`)
```dart
class OutdoorTokens extends ThemeExtension<OutdoorTokens> {
  final Color canvas;
  final Color surfaceCard;
  final Color surfaceElevated;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color actionPrimary;     // Verde pădure clar, contrast >= 4.5:1
  final Color onActionPrimary;
  final Color statusSafe;        // GPS bun / pe traseu / ușor
  final Color statusWarning;     // Chihlimbar / off-trail atenție / mediu
  final Color statusDanger;      // Roșu WCAG AAA >= 7:1 pe alb și dark
  final Color statusInfo;        // Albastru apă / marcaj / GPS fix
  final Color hairlineBorder;
  final bool isSunMode;
}
```
*Valori fixe pentru `error` în `app/lib/theme/theme.dart:23`:* Light `error = Color(0xFFB91C1C)` (`onError = Colors.white`), Dark `error = Color(0xFFF87171)` (`onError = Color(0xFF450A0A)`).

---

### `CI-9`: `VoiceCuePlanner` & `OfflineVoiceCoach` (`I3-1`)
Fișiere noi: `app/lib/util/navigation/voice_cue_planner.dart`, `app/lib/services/navigation/offline_voice_coach.dart`
```dart
enum VoiceCueKind {
  turnApproach,     // 150m înainte de viraj / bifurcație
  turnNow,          // <= 35m de viraj
  offTrailWarning,  // prima ieșire > threshold
  backOnTrail,      // revenire pe potecă
  summitOrPass,     // atingere vârf / șa / izvor din waypoints
  solarWarning,     // < 60 min până la apusul local după creastă
  gpsLostWarning,   // GPS health `noLocation` persistent
}

class VoiceCueEvent {
  final String id;
  final VoiceCueKind kind;
  final String spokenText;
  final int priority; // 1 = info, 2 = maneuver, 3 = safety (offTrail/solar/gps)
  final DateTime createdAt;
}
```

---

### `CI-10`: `TrailCompletionVerifier` & Schema DB `1793700000` (`I3-2`)
Fișier nou Dart: `app/lib/util/route/trail_completion_verifier.dart`
```dart
class TrailCompletionVerification {
  const TrailCompletionVerification({
    required this.verified,
    required this.coverageRatio,
    required this.corridorMeters,
    required this.coveredMeters,
    required this.totalTrailMeters,
  });
  final bool verified;          // coverageRatio >= 0.75
  final double coverageRatio;   // [0.0 .. 1.0]
  final double corridorMeters;  // 35.0
  final double coveredMeters;
  final double totalTrailMeters;
}

class TrailCompletionVerifier {
  static const double defaultCorridorM = 35.0;
  static const double defaultMinCoverageRatio = 0.75;

  static TrailCompletionVerification verify({
    required List<({double lat, double lon})> trailPoints,
    required List<({double lat, double lon})> recordedPoints,
    double corridorM = defaultCorridorM,
    double minCoverageRatio = defaultMinCoverageRatio,
  });
}
```
Schema DB nouă `db/migrations/1793700000_verified_ascents_and_reviews.go`:
- Pe colecția `comments`: adaugă câmpurile bool `gps_verified` (default `false`), number `coverage_ratio` (`0..1`), relation/text optional `verified_summit_log_id`.
- Pe colecția `summit_logs`: păstrează `ascent_verified` + `ascent_seconds` intacte, și adaugă `gps_verified` (bool) + `coverage_ratio` (number, `0..1`).
- Hook server-side (`db/hooks/trail_reviews.go`): la crearea/actualizarea unui comentariu cu `rating > 0` sau `conditions` nesecret, dacă utilizatorul are un `summit_logs` pe același `trail` cu `(ascent_verified == true || gps_verified == true)` în ultimele 30 de zile (sau atașează `verified_summit_log_id` valid aparținând lui), serverul setează `comments.gps_verified = true` și `coverage_ratio` (anti-spoofing: clientul NU poate seta `gps_verified = true` fără dovadă server-side!).

---

### `CI-11`: `MassifOfflinePackService` (`I3-4`) & `TripAssistantScorer` (`I4-1`)
```dart
// app/lib/services/massif_offline_pack_service.dart
class MassifPackEstimate {
  final String massifName; // din kDefaultRomanianMassifs (32 masive)
  final int trailCount;
  final int estimatedTileBytes;
  final int estimatedDemBytes;
  final int estimatedGpxBytes;
  int get totalEstimatedBytes => estimatedTileBytes + estimatedDemBytes + estimatedGpxBytes;
}
```
```dart
// app/lib/util/route/trip_assistant_scorer.dart
class TripAssistantQuery {
  final String? massifName;
  final double? maxDistanceKm;
  final double? maxElevationGainM;
  final int? maxDurationMinutes;
  final String? preferredDifficulty; // easy, moderate, hard
  final DateTime departureTime;
  final bool requireFamilyFriendlyOrWater;
  final bool requireSunsetSafe;
}
```

---

### `CI-12`: `CalorieEstimator` (`I4-4`)
Fișier nou: `app/lib/util/health/calorie_estimator.dart`
- Ecuația Pandolf (1977) modificată pentru coborâri (Santee et al., 2001):
  - `M_watts = 1.5 * W + 2.0 * (W + L) * pow(L / W, 2) + eta * (W + L) * (1.5 * pow(V, 2) + 0.35 * V * G)`
  - cu corecție pantă negativă (`G < 0`) ca să nu scadă artificial sub repaus (`max(BMR_watts, M_corrected)`), `W = bodyWeightKg`, `L = packWeightKg`, `V = viteza (m/s)`, `G = panta (%)`, `eta = factor teren` (`1.0` asfalt, `1.2` potecă bătută, `1.5` grohotiș/noroi, `1.8` zăpadă).
  - `kcal = sum(M_watts_seg * dt_seconds) / 4184.0`.

---

## 4. Inventar Complet Chei ARB (Step 0 per Sub-Val)

Toate cheile merg în `app/lib/i18n/app_en.arb` și `app/lib/i18n/app_ro.arb`, apoi `flutter gen-l10n` din `app/`. (Zero chei inventate pe parcursul task-urilor; toate cheile trebuie să respecte ICU placeholders stricte).

### Lot Step 0 — Sub-Val I1
- `gpsWarmupBanner`: `"Calibrăm semnalul GPS ({count}/{total})…"` / `"Stabilizing GPS lock ({count}/{total})…"`
- `gpsHealthBatteryWarningTitle`: `"Mod economisire activ — GPS poate fi întrerupt"` / `"Battery saver active — GPS may pause"`
- `gpsHealthBatteryWarningBody`: `"Exclude Wanderer din optimizarea bateriei ca să nu pierzi track-ul în buzunar."` / `"Allow unrestricted battery use so your track doesn't pause in your pocket."`
- `gpsHealthFixBatteryButton`: `"Permite rulare fără limite"` / `"Allow unrestricted"`
- `gpsHealthOldLocationBanner`: `"Semnal GPS înghețat de {seconds}s — încercăm repornirea…"` / `"GPS signal stalled for {seconds}s — restarting…"`
- `gpsHealthExcursionBanner`: `"Precizie GPS slabă ({accuracy} m) — ține telefonul mai sus în rucsac"` / `"Weak GPS accuracy ({accuracy} m) — keep phone near top of pack"`
- `gpsHealthRestartedToast`: `"Am repornit receptoarele GPS pentru a recupera semnalul."` / `"Restarted GPS receiver to recover signal."`
- `gpsHealthManualRecoveryHint`: `"Semnalul nu răspunde automat. Verifică GPS-ul și bateria telefonului."` / `"Auto-recovery exhausted. Check phone GPS and battery settings."`
- `cropTrackTitle`: `"Taie capetele traseului"` / `"Crop track ends"`
- `cropTrackVehicleBanner`: `"Pare că ai plecat cu mașina ultimele {minutes} min. Tăiem porțiunea?"` / `"Looks like you drove the last {minutes} min. Trim that part?"`
- `cropTrackTrimAction`: `"Taie automat"` / `"Trim driving tail"`
- `cropTrackStartLabel`: `"Start"` / `"Start"`
- `cropTrackEndLabel`: `"Final"` / `"End"`
- `cropTrackApplyButton`: `"Aplică tăierea"` / `"Apply crop"`

### Lot Step 0 — Sub-Val I2
- `sunModeToggleLabel`: `"Mod Soare (contrast maxim)"` / `"Sun Mode (high contrast)"`
- `trailStickyStartNav`: `"Pornește navigarea"` / `"Start navigation"`
- `trailStickyDownload`: `"Descarcă offline"` / `"Download offline"`
- `trailStickyDownloaded`: `"Salvat offline"` / `"Saved offline"`
- `trailTodayConditionsTitle`: `"Astăzi pe traseu"` / `"Today on the trail"`
- `trailTodayNoReports`: `"Nicio raportare recentă. Fii primul care anunță starea potecii."` / `"No recent reports. Be the first to report trail conditions."`
- `hudHoldToFinishHint`: `"Ține apăsat 1.5s pentru a opri"` / `"Hold 1.5s to finish"`
- `hudHoldToFinishAccessibilityHint`: `"Activare confirmare clasică"` / `"Open finish dialog"`
- `gpsDiagnosticsTitle`: `"Stare senzor GPS & Barometru"` / `"GPS & Barometer status"`
- `gpsDiagnosticsAccuracy`: `"Acuratețe orizontală / verticală"` / `"Horizontal / vertical accuracy"`
- `gpsDiagnosticsBatteryOpt`: `"Optimizare baterie"` / `"Battery optimization"`
- `gpsDiagnosticsRecoveryCount`: `"Reporniri automate"` / `"Auto-recoveries"`
- `mapLayersMaxOverlaysToast`: `"Poți activa maxim {max} straturi suplimentare simultan."` / `"You can enable up to {max} overlays at once."`
- `mapLayersLegendTitle`: `"Legendă rapidă"` / `"Quick legend"`
- `surfaceBreakdownTitle`: `"Suprafață estimată"` / `"Estimated surface"`
- `surfaceTrail`: `"Potecă"` / `"Trail"`
- `surfaceForestRoad`: `"Drum forestier"` / `"Forest road"`
- `surfaceAsphalt`: `"Asfalt"` / `"Asphalt"`
- `surfaceRock`: `"Stâncă / grohotiș"` / `"Rock / scree"`
- `exploreClearAllFilters`: `"Șterge filtrele"` / `"Clear all"`
- `exploreShowResultsCount`: `"Arată {count} trasee"` / `"Show {count} trails"`

### Lot Step 0 — Sub-Val I3
- `voiceCoachToggleLabel`: `"Ghidaj vocal offline"` / `"Offline voice coach"`
- `voiceCoachTestButton`: `"Testează vocea"` / `"Test voice"`
- `voiceCoachMarkingsToggle`: `"Anunță marcajul turistic"` / `"Announce trail markings"`
- `verifiedCompletionBadge`: `"Parcurs verificat GPS"` / `"GPS-verified completion"`
- `verifiedReviewBadge`: `"Recenzie verificată ({pct}%)"` / `"Verified hiker ({pct}%)"`
- `matchedTrailBanner`: `"Traseu potrivit automat: {trailName} ({pct}%)"` / `"Auto-matched trail: {trailName} ({pct}%)"`
- `airplaneTipBannerTitle`: `"Sfat montan: economisește 40% baterie"` / `"Mountain tip: save ~40% battery"`
- `airplaneTipBannerBody`: `"Fără semnal, Modul Avion oprește căutarea inutilă de rețea. GPS-ul și harta offline merg mai departe."` / `"With no signal, Airplane Mode stops battery drain. GPS and offline maps keep working."`
- `liveCheckInExtend30m`: `"+30 min ETA"` / `"+30 min ETA"`
- `liveCheckInExtendedToast`: `"Am anunțat contactele că mai durează ~30 min."` / `"Notified watchers of a ~30 min extension."`
- `massifPackDownloadButton`: `"Descarcă masivul ({sizeMb} MB)"` / `"Download massif ({sizeMb} MB)"`
- `massifPackReadyBadge`: `"Masiv complet offline"` / `"Massif ready offline"`
- `wifiAutoDownloadSavedToggle`: `"Descarcă automat Favorite pe Wi-Fi"` / `"Auto-download Saved on Wi-Fi"`
- `peakFinderCalibrationSaved`: `"Calibrare busolă salvată ({deg}°)"` / `"Compass calibration saved ({deg}°)"`
- `peakFinderExportPanorama`: `"Salvează panoramă etichetată"` / `"Save labeled panorama"`

### Lot Step 0 — Sub-Val I4
- `tripAssistantEntryTitle`: `"Găsește-mi traseul"` / `"Trip Assistant"`
- `tripAssistantTitle`: `"Asistent de tură"` / `"Trip Assistant"`
- `tripAssistantRunButton`: `"Recomandă trasee"` / `"Find my trail"`
- `tripAssistantSafetyBadge`: `"Întoarcere pe lumină: {status}"` / `"Daylight margin: {status}"`
- `routeIntelligenceGradeWarning`: `"Pantă medie abruptă ({pct}%) pe {segmentKm} km"` / `"Steep grade ({pct}%) over {segmentKm} km"`
- `routeIntelligenceExposureNote`: `"Expunere ridicată pe creastă fără copaci"` / `"Exposed alpine ridge"`
- `flyoverStartButton`: `"Tur 3D (15s)"` / `"3D Flyover (15s)"`
- `flyoverStopButton`: `"Oprește turul"` / `"Stop flyover"`
- `activityHeatmapTitle`: `"Harta mea de drumeții"` / `"My Hike Heatmap"`
- `carpathianPassportTitle`: `"Pașaport Carpați ({done}/32)"` / `"Carpathian Passport ({done}/32)"`
- `hikeRecapShareButton`: `"Exportă card recap"` / `"Share recap card"`
- `caloriesEstimatedLabel`: `"Consum estimat"` / `"Estimated burn"`
- `exportWatchGpxButton`: `"Trimite GPX pe ceas"` / `"Export GPX to watch"`
- `healthSyncConnectTitle`: `"Health Connect / Apple Health"` / `"Health Connect / Apple Health"`
