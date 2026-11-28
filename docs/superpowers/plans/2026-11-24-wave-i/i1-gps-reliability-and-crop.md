# Sub-Val I1 — Motor GPS, Barometru EWMA, Watchdog & Offline Crop

> **Precondiții:** Citește [`00-contracts-and-decisions.md`](./00-contracts-and-decisions.md) (`DI-1..DI-4`, `DI-11`, `CI-1..CI-7`). Rulează mai întâi **Step 0 (I1)** pe un singur fir înainte de a porni în paralel `I1-1` și `I1-2`.

---

## Step 0 (I1) — ARB + `SmartOutdoorPrefsStore` (Secvențial, Primul)

**Fișiere deținute:**
- `app/lib/i18n/app_en.arb`
- `app/lib/i18n/app_ro.arb`
- `app/lib/util/navigation/smart_outdoor_prefs_store.dart` *(nou — stil `StrideStore`)*
- `app/test/util/navigation/smart_outdoor_prefs_store_test.dart` *(nou)*

**Specificație Step 0:**
1. Adaugă cele 14 chei ARB din secțiunea **Lot Step 0 — Sub-Val I1** (`gpsWarmupBanner` .. `cropTrackApplyButton`) din `00-contracts-and-decisions.md` în `app/lib/i18n/app_en.arb` și `app/lib/i18n/app_ro.arb`.
2. Creează `SmartOutdoorPrefsStore` în `app/lib/util/navigation/smart_outdoor_prefs_store.dart` urmând exact pattern-ul atomic `tmp + rename` din `StrideStore` (`app/lib/util/navigation/nav_fix_pipeline.dart:354-403`), persistând fișierul `smart_outdoor_prefs.json` în `ApplicationSupportDirectory`.
   - Câmpuri (`CI-7`): `sunModeEnabled` (`false`), `voiceCoachEnabled` (`false`), `voiceMinIntervalSeconds` (`20`), `voiceAnnounceMarkings` (`true`), `peakFinderCompassOffsetDeg` (`null`), `wifiAutoDownloadSaved` (`false`), `userWeightKg` (`75.0`), `packWeightKg` (`6.0`).
   - Dacă fișierul lipsește sau e corupt JSON, `load()` returnează `const SmartOutdoorPrefs()` fără să arunce excepție.
3. Scrie `smart_outdoor_prefs_store_test.dart` (save/load roundtrip + corupt JSON fallback) și rulează:
   ```bash
   cd app && flutter gen-l10n && flutter test test/util/navigation/smart_outdoor_prefs_store_test.dart
   ```

---

## Task `I1-1`: Cold-Start Warm-Up Gate & Accuracy-Scaled Breadcrumb Filter

**Scop:** Elimină „păianjenul” GPS din primele secunde la trailhead (cold-start deasupra văilor/pădurii), previne salturile înapoi în timp pe ceas și filtrează zgomotul de staționare atunci când acuratețea orizontală variază. (Bazat clean-room pe comportamentul `cgf.e` și `bw10.k`, adaptat montan conform `DI-1` și `DI-2`).

**Fișiere deținute:**
- `app/lib/util/navigation/nav_fix.dart` (doar adăugare câmp opțional `isWarmup` în `FilteredFix` dacă nu e adăugat deja în `I1-2`, vezi Ownership)
- `app/lib/util/navigation/cold_start_warmup_gate.dart` *(nou)*
- `app/lib/util/navigation/fix_plausibility_gate.dart`
- `app/test/util/navigation/fix_plausibility_gate_test.dart` *(extindere)*

**Verificare starea actuală în cod (`app/lib/util/navigation/fix_plausibility_gate.dart:3-97`):**
- `FixRejectReason` conține `invalid, poorAccuracy, afterTierChange, tooFast, moreThanSteps`.
- `FixPlausibilityGate({maxAccuracyM = 50.0, maxSpeedMps = 3.5})` nu verifică timestamp invers (`fix.time <= lastTime`) și nu aplică prag de deplasare minim scalat cu `accuracyM`.

### TDD First — Teste de scris înainte de implementare
În `app/test/util/navigation/fix_plausibility_gate_test.dart`:
1. **Cold-start warm-up normal:** primele 5 fix-uri cu `accuracyM = 9.0` (sub `12.0 m`) într-un interval `< 15s` trebuie marcate `isLocked == false`; al 6-lea fix bun face `evaluate()` să returneze `true` (`isLocked == true`). Fix-urile cu `accuracyM = 22.0` nu cresc contorul de warm-up.
2. **Cold-start canion / pădure fallback timeout (`DI-1`):** dacă în `15s` de la `sessionStart` au sosit doar fix-uri cu `accuracyM = 18.0` (acceptable sub `maxAccuracyM = 50.0`, dar peste `12.0 m`), după `>= 15s` `ColdStartWarmupGate.evaluate()` devine `true` ca să nu piardă toată tura într-o vale adâncă!
3. **Timestamp non-monoton (`outOfOrderTimestamp`):** un fix cu `time == lastAccepted.time` sau `time.isBefore(lastAccepted.time)` este respins cu `FixRejectReason.outOfOrderTimestamp` și NU avansează starea internă a gate-ului.
4. **Accuracy-scaled distance gate (`DI-2`):** când ultimul punct acceptat e la `(45.5, 25.5)` și noul fix are `accuracyM = 16.0`, pragul dinamic este `max(3.0, min(20.0, 16.0 * 0.75)) = 12.0 m`. O deplasare de `9.5 m` (non-stationary, timp scurs `3s < 10s`) e respinsă cu `FixRejectReason.belowMinDistance`; o deplasare de `12.5 m` e acceptată.
5. **Excepții obligatorii la distance gate:** dacă fix-ul are `elapsed >= 10s` (keep-alive heartbeat / staționare lungă necesară pentru profilul de timp), pragul `belowMinDistance` NU blochează fix-ul ca să nu apară „găuri” artificiale de 5–10 minute în înregistrare.

### Pași exacți de implementare
1. **Implementează `ColdStartWarmupGate`** (`app/lib/util/navigation/cold_start_warmup_gate.dart`) conform contractului `CI-2`:
   - `requiredGoodFixes = 6`, `maxWarmupAccuracyM = 12.0`, `maxWarmupWait = Duration(seconds: 15)`.
   - Dacă `_isLocked` e deja `true`, returnează imediat `true` (ratchet ireversibil până la `reset()`).
   - Altfel: dacă `fix.accuracyM <= maxWarmupAccuracyM && fix.accuracyM.isFinite`, increment `_acceptedWarmupFixes`.
   - Verifică `fix.time.difference(sessionStart) >= maxWarmupWait`: dacă da sau `_acceptedWarmupFixes >= requiredGoodFixes`, setează `_isLocked = true`.
2. **Extinde `FixRejectReason` și `FixPlausibilityGate`** (`app/lib/util/navigation/fix_plausibility_gate.dart`):
   - Adaugă `outOfOrderTimestamp` și `belowMinDistance` în enum `FixRejectReason`.
   - În `evaluate(...)`, după verificarea coordonatelor valide (`invalid`) și `poorAccuracy`:
     - Dacă `_lastAccepted != null && !fix.time.isAfter(_lastAccepted!.time)` -> reject `FixRejectReason.outOfOrderTimestamp`.
     - Verifică `tooFast` și `moreThanSteps` ca până acum (nemodificat!).
     - Aplică distance gate doar când `_lastAccepted != null` și nu e heartbeat lent (`dt.inSeconds < 10`): `final minStepM = math.max(3.0, math.min(20.0, fix.accuracyM * 0.75));` — dacă `stepM < minStepM` și nu am primit `stepCountDelta > 3`, reject `FixRejectReason.belowMinDistance`.
   - **Important:** `NavigationScreen` păstrează banner-ul non-blocant `gpsWarmupBanner` cât timp `!warmupGate.isLocked` (fix-urile din warm-up nu intră în `rawBreadcrumb` decât după lock sau fallback 15s, prevenind spike-ul inițial de distanță de +200 m).
3. Verifică regresia pe fixture-ul real:
   ```bash
   cd app && flutter test test/util/navigation/fix_plausibility_gate_test.dart test/util/navigation/nav_fix_pipeline_test.dart
   ```
   Confirmă că pe `app/test/fixtures/field/2026-11-21/strava_stream_10s.json` (2.428 pts, 13.277 m) deviația rămâne în intervalul sănătos (<= 3% față de baseline Wave F).

---

## Task `I1-2`: `verticalAccuracyM` & `WeightedGpsAltitudeFilter` (EWMA)

**Scop:** Pe telefoane fără barometru (sau când barometrul e bruiat de schimbări de presiune meteo), altitudinea brută GPS sare ±15–30 m și umflă fals D+ cu 300–600 m. Preluăm `verticalAccuracyMeters` nativ din platformă și introducem netezirea EWMA ponderată pe acuratețe verticală + recență (`CI-3`).

**Fișiere deținute:**
- `app/lib/util/navigation/nav_fix.dart` (`NavFix.verticalAccuracyM`, `FilteredFix.verticalAccuracyM`, `isWarmup`)
- `app/lib/services/tracelet_position_source.dart` (propagare `verticalAccuracyM` dacă SDK-ul/Geolocator o expune)
- `app/lib/util/navigation/weighted_gps_altitude_filter.dart` *(nou)*
- `app/lib/util/navigation/baro_altitude_filter.dart` (expune `bool get hasBaroSamples`)
- `app/lib/provider/navigation_stats_provider.dart` (folosește `WeightedGpsAltitudeFilter` când nu există eșantioane barometrice valide)
- `app/test/util/navigation/weighted_gps_altitude_filter_test.dart` *(nou)*

**Verificare starea actuală în cod (`app/lib/provider/navigation_stats_provider.dart:140-390`, `baro_altitude_filter.dart:1-135`):**
- `BaroAltitudeFilter` are `tau=10m`, `maxAnchorAccuracyM=10.0`, `outlierM=50.0`, `smoothSamples=5`.
- `NavigationStatsNotifier` folosește `kAltitudeNoiseFloorMeters = 2.0`, `kBaroHysteresisMeters = 3.0`, `minDistanceStepM = 5.0`.

### TDD First — Teste de scris înainte de implementare
În `app/test/util/navigation/weighted_gps_altitude_filter_test.dart`:
1. **Rejecție `verticalAccuracy` invalidă:** `verticalAccuracyM <= 0` sau `verticalAccuracyM > 100.0` (când `> maxVerticalAccuracyM`) -> returnează `null` sau folosește fallback estimat `max(hAcc * 1.5, 6.0)` DOAR când `verticalAccuracyM == null`. Dacă `verticalAccuracyM` este explicit prezent dar `<= 0` ori `> 100.0`, e respins!
2. **Ponderare pe acuratețe:** o serie de 4 puncte: `[1000m @ vAcc 3m, 1025m @ vAcc 45m, 1002m @ vAcc 4m, 1001m @ vAcc 3m]` produce o altitudine netezită în intervalul `[1000.0, 1002.5] m` — vârful fals de `+25 m` cu `vAcc = 45 m` abia influențează media!
3. **Prag dublu de acumulare (elevation + distance threshold):** oscilații statice de `±1.5 m` (sub `2.0 m`) sau distanță cumulată `3.0 m` (`< 5.0 m`) produc `0 m` urcare falsă; o urcare reală de `+20 m` în `100 m` distanță este capturată integral (eroare `< 1.5 m`).
4. **Handoff Barometru -> GPS EWMA:** în `navigation_stats_baro_test.dart`, dacă telefonul NU are barometru (`hasBaroSamples == false`), `onFilteredFix` folosește `WeightedGpsAltitudeFilter` în locul saltului brut; când există barometru activ, `BaroAltitudeFilter` rămâne sursa primară!

### Pași exacți de implementare
1. **Actualizează `NavFix` și `FilteredFix`** în `app/lib/util/navigation/nav_fix.dart` cu câmpul opțional `final double? verticalAccuracyM;` (fără a sparge constructorii existenți). Actualizează `navFixFromPosition` în `nav_fix_pipeline.dart` / `tracelet_position_source.dart` pentru a citi `altitudeAccuracy` din `geolocator` (`Position.altitudeAccuracy`) sau `verticalAccuracy` din Tracelet `Location` (dacă proprietatea e disponibilă și `> 0`; altfel `null`).
2. **Implementează `WeightedGpsAltitudeFilter`** (`app/lib/util/navigation/weighted_gps_altitude_filter.dart`) exact după formula `CI-3`:
   - Reține fereastră circulară `List<_AltSample>` cu maxim `config.windowSize` (`8`) eșantioane.
   - Guard explicit: `if (!altitudeM.isFinite) return null; if (verticalAccuracyM != null && (verticalAccuracyM <= 0 || verticalAccuracyM > config.maxVerticalAccuracyM)) return null;`.
   - Calculează `effVAcc`, `wAcc = 1 / pow(effVAcc, 1.5)`, `wRec = exp(-0.35 * ageIndex)`, media ponderată `eleFiltered`.
   - Aplică histerezis dual (`|eleFiltered - _lastCommittedEle| >= 2.0 && (cumulativeDistanceM - _lastCommittedDistM) >= 5.0`).
3. **Integrează în `NavigationStatsNotifier`** (`app/lib/provider/navigation_stats_provider.dart`):
   - Adaugă un membru privat `final WeightedGpsAltitudeFilter _gpsAltFilter = WeightedGpsAltitudeFilter();`.
   - Când `_baroFilter.hasBaroSamples == false` și sosește `onFilteredFix`, filtrează `fix.altitudeM` prin `_gpsAltFilter.push(...)` înainte de `_accumulate(...)` (respectând `kAltitudeNoiseFloorMeters = 2.0`).
   - La `reset()` resetează și `_gpsAltFilter.reset()`.
4. Rulează testele:
   ```bash
   cd app && flutter test test/util/navigation/weighted_gps_altitude_filter_test.dart test/provider/navigation_stats_baro_test.dart test/provider/navigation_stats_filtered_fix_test.dart
   ```

---

## Task `I1-3`: Dual-Path Lookahead Smoother (3 Puncte) & Corridor Snapper

**Scop:** Harta nu trebuie să arate o linie zimțată ca un ferăstrău, DAR fișierul GPX salvat și algoritmii de ascensiune/verificare NU trebuie falsificați prin tragere forțată pe traseu! Soluția (`DI-3`, `CI-4`): **separare dual-path** între `rawBreadcrumb` (punctul Kalman real) și `displayLat/displayLon` (netezit cu fereastră de 3 puncte + pull blând spre coridorul traseului, protejat împotriva săriturilor pe bucle/serpentine).

**Fișiere deținute:**
- `app/lib/util/navigation/nav_fix.dart` (`FilteredFix.displayLat`, `FilteredFix.displayLon`)
- `app/lib/util/navigation/lookahead_trail_smoother.dart` *(nou)*
- `app/lib/util/navigation/nav_fix_pipeline.dart` (leagă `ColdStartWarmupGate` + `LookaheadTrailSmoother` fără a altera `rawBreadcrumb`)
- `app/lib/services/navigation/nav_track_progress_controller.dart` (`DisplaySnapper` folosește `displayLat/displayLon` când sunt disponibile)
- `app/test/util/navigation/lookahead_trail_smoother_test.dart` *(nou)*
- `app/test/util/navigation/nav_fix_pipeline_test.dart` *(extindere)*

### TDD First — Teste de scris înainte de implementare
În `app/test/util/navigation/lookahead_trail_smoother_test.dart`:
1. **Atenuare zig-zag urban/pădure (fără traseu încărcat):** 5 puncte de-a lungul unei linii drepte cu zgomot lateral alternant `±7 m` (`+7, -7, +7, -7`). `rawBreadcrumb` păstrează traiectoria Kalman; `displayLat/displayLon` reduce eroarea RMS laterală cu cel puțin `35%` datorită ponderării `[0.2, 0.5, 0.3]` peste fereastra de 3 puncte.
2. **Pull blând pe traseu în coridor `<= 28 m`:** un traseu nord-sud la `lon = 25.0000`, hiker la `10 m` est (`accuracyM = 8 m`). `displayLon` este tras `softPullFactor = 0.55` spre `25.0000` (la `~4.5 m` est), în timp ce la distanță de `45 m` (`> maxSnapCorridorM = 28 m`) NU trage spre traseu (arată real că ești off-trail!).
3. **Protecție switchback / serpentină paralelă (`activeSegmentHintIndex`):** traseu în ac de păr cu segment dus (`idx 0..10`) și segment întors paralel la `22 m` distanță (`idx 40..50`). Cu `activeSegmentHintIndex = 44`, smoother-ul proiectează exclusiv pe fereastra `[32 .. 69]` și NU sare înapoi pe segmentul `idx 5`!
4. **Zero falsificare a `rawBreadcrumb`:** test în `nav_fix_pipeline_test.dart` confirmă că atunci când hiker-ul merge `50 m` în afara traseului, `NavFixResult.filteredFix.lat/lon` rămâne la `~50 m` distanță (iar `OffTrailAlertGate` se declanșează normal!).

### Pași exacți de implementare
1. **Adaugă `displayLat`, `displayLon`, `isWarmup`** pe `FilteredFix` în `app/lib/util/navigation/nav_fix.dart`.
2. **Implementează `LookaheadTrailSmoother`** (`app/lib/util/navigation/lookahead_trail_smoother.dart`):
   - Păstrează buffer maxim de `minLookaheadCount = 3` (`_window`).
   - Pas 1 (Smooth geometric în `LocalFrame`): când `_window.length == 3`, ponderi invers-proporționale cu `accuracyM` combinate cu kernel temporal `[0.25, 0.50, 0.25]` pe coordonate locale `(x, y)` relativ la punctul din mijloc.
   - Pas 2 (Corridor pull dacă `trailPolyline != null`): proiectează `(lat, lon)` doar pe segmentele `[max(0, hint - 12) .. min(len-2, hint + 25)]` (sau pe toate dacă `hint == null`). Dacă proiecția e la distanță `d <= maxSnapCorridorM` (`28.0 m`):
     - `alpha = softPullFactor * (1.0 - (d / maxSnapCorridorM) * 0.4)` -> cu cât ești mai aproape de traseu și acuratețea e mai mică (`hAcc` mare), cu atât aderența vizuală e mai fermă, dar dispare complet peste `28 m`.
3. **Leagă în `NavFixPipeline`** (`app/lib/util/navigation/nav_fix_pipeline.dart`):
   - Adaugă parametru opțional în constructor: `List<({double lat, double lon})>? trailContext` și `int? Function()? activeSegmentHint`.
   - `NavFixPipeline` rulează `ColdStartWarmupGate` -> `FixPlausibilityGate` -> `StepKalmanFilter` (`rawBreadcrumb` / `FilteredFix.lat/lon`) -> `LookaheadTrailSmoother` (`displayLat/displayLon`).
   - `NavigationStatsNotifier` consumă EXCLUSIV `fix.lat/fix.lon` (niciodată `displayLat`), deci distanța și ascensiunea nu sunt umflate/ciuntite de netezirea vizuală.
   - `_cameraFollow.onFix` / `NavTrackProgressController` folosesc `fix.displayLat ?? fix.lat`.
4. Rulează testele:
   ```bash
   cd app && flutter test test/util/navigation/lookahead_trail_smoother_test.dart test/util/navigation/nav_fix_pipeline_test.dart
   ```

---

## Task `I1-4`: `MountainMotionPlugin` Battery Bridge & `GpsHealthWatchdog`

**Scop:** În munții noștri, principala cauză de track întrerupt nu e bug în Dart — e Android Doze / Battery Saver care taie locația după 3–5 minute cu ecranul stins, sau GPS-ul care „îngheață” trimițând același fix de 30+ ori. Reimplementăm clean-room `ATWatchdog` (`CI-5`, `DI-4`) integrat nativ în `MountainMotionPlugin.kt`/`.swift` și cu notificare non-intruzivă.

**Fișiere deținute:**
- `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt` (linia `363-398` `onMethodCall`)
- `app/ios/Runner/MountainMotionPlugin.swift` (linia `86-120` `handle`)
- `app/lib/services/power/mountain_motion_channel.dart`
- `app/lib/util/navigation/gps_health_watchdog.dart` *(nou)*
- `app/lib/services/nav_alert_notification_service.dart` (ID alertă watchdog `47`, după `43..46`)
- `app/lib/routes/navigation_screen.dart` *(slot unic I1 în `_positionStream.listen` și `initState`/`dispose`)*
- `app/test/util/navigation/gps_health_watchdog_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/util/navigation/gps_health_watchdog_test.dart`:
1. **`noLocation` în mișcare activă:** niciun fix timp de `> 30s` când `powerState != stationary` -> emite `GpsHealthIssueKind.noLocation` după 2 tick-uri de verificare și solicită `onRestartLocationRequested()`, crescând `autoRecoveryAttempts` de la `0` la `1`.
2. **`oldLocation` (`> 90s` stale timestamp):** fix primit cu `now.difference(fix.time) > Duration(seconds: 90)` în mod activ (`high` tier) -> emite `oldLocation`.
3. **`accuracyExcursion`:** `>= 10` respingeri consecutive de tip `poorAccuracy` SAU 3 fix-uri consecutive cu `accuracyM > 150.0` -> emite `accuracyExcursion` și sugerează sfatul prietenos `gpsHealthExcursionBanner`.
4. **`duplicateLocation`:** `>= 30` fix-uri consecutive cu exact același `(lat, lon)` (Δ < `0.05 m`) în timp ce pedometrul raportează pași noi (`stepsDelta >= 15`) -> emite `duplicateLocation` și declanșează restart GPS! Dacă NU sunt pași (hiker-ul stă la cabană), NU este `duplicateLocation`! *(depășește AllTrails care nu are gate pedometric!)*.
5. **Limită maxim 3 reporniri (`DI-4`) & cooldown:** repornirile respectă backoff `10s, 30s, 60s`; la a 4-a defecțiune NU mai apelează restart și setează `exhaustedAutoRecovery = true`, afișând banner-ul `gpsHealthManualRecoveryHint`.
6. **`batterySaverBlocking`:** `isPowerSaveMode == true && !isIgnoringBatteryOptimizations` -> notifică o singură dată per sesiune (`notificationId = 47`) și oferă callback pentru `requestIgnoreBatteryOptimizations`.

### Pași exacți de implementare
1. **Extinde `MountainMotionPlugin.kt`** (`app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:363-398`):
   - Adaugă case `"getBatteryHealthStatus"`:
     - Folosește `PowerManager` (`context.getSystemService(Context.POWER_SERVICE) as PowerManager`):
       - `isPowerSaveMode = powerManager.isPowerSaveMode`
       - `isIgnoringBatteryOptimizations = if (Build.VERSION.SDK_INT >= 23) powerManager.isIgnoringBatteryOptimizations(context.packageName) else true`
     - Combinează cu snapshot-ul existent de baterie (`level`, `isCharging`) și returnează `Map<String, Any>`.
   - Adaugă case `"requestIgnoreBatteryOptimizations"`:
     - Pe Android M+ (`>= 23`), lansează `Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)` (safe fără a necesita `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` dacă Play policy nu permite dialog direct; sau `Settings.ACTION_APPLICATION_DETAILS_SETTINGS` pe URI `package:<pkg>` ca fallback garantat), returnează `true`/`false`. **Atenție:** NU adăugăm permisiuni restricționate inutile în `AndroidManifest.xml`; folosim setările de aplicație / ignore battery optimization settings standard!
2. **Extinde `MountainMotionPlugin.swift`** (`app/ios/Runner/MountainMotionPlugin.swift:86-120`):
   - Adaugă `"getBatteryHealthStatus"` -> `ProcessInfo.processInfo.isLowPowerModeEnabled` + `UIDevice.current.batteryLevel`/`batteryState`, `isIgnoringBatteryOptimizations: true`.
   - Adaugă `"requestIgnoreBatteryOptimizations"` -> returnează `false` (iOS nu are Whitelist Doze per app).
3. **Extinde `MountainMotionChannel`** (`app/lib/services/power/mountain_motion_channel.dart`):
   - Adaugă `BatteryHealthStatus` model + metode `getBatteryHealthStatus()` și `requestIgnoreBatteryOptimizations()`.
4. **Implementează `GpsHealthWatchdog`** (`app/lib/util/navigation/gps_health_watchdog.dart`) cu `Timer.periodic(Duration(seconds: 15))` injectabil cu `clock` determinist pentru teste și callback-uri:
   - `onRawFix(NavFix fix)`
   - `onRejectedFix(FixRejectReason reason, double? accuracyM, int recentStepsDelta)`
   - `onBatteryStatus(BatteryHealthStatus status)`
   - `evaluateTick()` -> returnează `GpsHealthSnapshot` + indică dacă trebuie notificat / repornit stream-ul Tracelet/Geolocator.
5. **Adaugă notificarea Android/iOS ID `47`** în `app/lib/services/nav_alert_notification_service.dart` (canalul existent `nav_alerts`, trimisă cel mult 1 dată per sesiune pentru `batterySaverBlocking`).
6. **Conectează în `app/lib/routes/navigation_screen.dart` (`_positionStream.listen`, `_initNavigation`)**:
   - La `onRestartLocationRequested`, oprește și repornește subscriptia `_positionStream` cu `TraceletPositionSource` re-seeded.
   - Expune `ValueNotifier<GpsHealthSnapshot>` pe controller/state astfel încât `I2-3` (`GpsDiagnosticsSheet`) să îl citească direct fără a crea dependențe circulare.
7. Rulează testele:
   ```bash
   cd app && flutter test test/util/navigation/gps_health_watchdog_test.dart
   ```

---

## Task `I1-5`: `GpsTrackCropper` Offline & Auto-Detecție Sfârșit în Vehicul

**Scop:** Cel mai frecvent regret pe munte: „Am coborât la mașină la ora 17, dar am uitat înregistrarea pornită încă 45 de minute până în oraș și mi-a stricat viteza medie și track-ul”. Oferim **Crop Track 100% offline** înainte de salvare + detectare automată a finalului cu mașina (`DI-11`, `CI-6`).

**Fișiere deținute:**
- `app/lib/util/gpx/gps_track_cropper.dart` *(nou)*
- `app/lib/components/trail/track_crop_sheet.dart` *(nou)*
- `app/lib/routes/tour_done_screen.dart` *(slot I1)*
- `app/test/util/gpx/gps_track_cropper_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/util/gpx/gps_track_cropper_test.dart`:
1. **Auto-detecție coadă vehicul (`detectVehicleTail`):** track simulat: `4.0 km` la `1.1 m/s` (`~4 km/h`), urmat de `2.5 km` în `150 s` la `16.6 m/s` (`~60 km/h`). `detectVehicleTail()` returnează un `VehicleTailSuggestion` cu `suggestedEndIndex` plasat exact înaintea tranziției peste `5.5 m/s` (`~20 km/h`), cu toleranță `±2` puncte!
2. **Alergare/bicicletă montană scurtă să NU fie fals pozitiv:** un sprint la vale de `40 s` la `6.0 m/s` (`< minSustainedDuration = 90s`) -> `detectVehicleTail()` returnează `null`!
3. **Recalculare metrici la crop (`preview` & `cropGpx`):** tăierea ultimului 30% din track recalculează exact `distanceM`, `elevationGainM` (respectând pragul 2m hysteresis) și `duration`, păstrează `<metadata>`, `<name>` și `<trkpt>`/`<ele>`/`<time>` valide GPX 1.1; blochează tăierea dacă rămân `< 2` puncte!

### Pași exacți de implementare
1. **Implementează `GpsTrackCropper`** (`app/lib/util/gpx/gps_track_cropper.dart`):
   - `detectVehicleTail`: parcurge segmentele de la sfârșit spre început (cu media alunecătoare pe 3 puncte pentru a ignora 1 spike GPS izolat); caută cel mai devreme index după care viteza medie rămâne `> 5.5 m/s` pentru cel puțin `90 s`. Dacă acel bloc atinge ultimul minut al înregistrării, întoarce `VehicleTailSuggestion`.
   - `preview(points, startIndex, endIndex)`: clamp indici cu `startIndex < endIndex - 1`, recalculează distanță haversine cumulată, urcare cumulată și durată.
   - `cropGpx(source, startIndex, endIndex)`: clonează `Gpx`, înlocuiește segmentele din primul `<trk>` cu sublista `[startIndex .. endIndex]`.
2. **Creează `TrackCropSheet`** (`app/lib/components/trail/track_crop_sheet.dart`):
   - Previzualizare mică profil altimetric (`fl_chart` simplu read-only) cu zonele tăiate hașurate semi-transparent.
   - `RangeSlider` cu capete Start / Final + afișare live în colțuri (`Dist`, `D+`, `Timp` noi).
   - Dacă există `VehicleTailSuggestion`, afișează sus cardul cu icon mașină: `"Pare că ai plecat cu mașina ultimele X min. Tăiem porțiunea?"` + buton `"Taie automat"` care mută direct capătul la `suggestedEndIndex`.
   - Buton `"Aplică tăierea"` -> întoarce `(startIndex, endIndex)` către `TourDoneScreen`.
3. **Integrează în `app/lib/routes/tour_done_screen.dart`:**
   - Adaugă buton secundar `"Taie capetele"` (`Icons.content_cut`) lângă metricile turei + banner automat dacă `detectVehicleTail != null` la intrarea pe ecran.
   - Aplicarea tăierii actualizează obiectul `Gpx` / punctele înainte de `TourPublishRequest` sau salvarea locală în `TrailEntity`, **înainte** ca `I3-2` (`TrailCompletionVerifier`) să calculeze procentul de parcurgere!
4. Rulează testele:
   ```bash
   cd app && flutter test test/util/gpx/gps_track_cropper_test.dart
   ```

---

## Verificare Finală Sub-Val I1 (Obligatorie înainte de I2)

```bash
cd app
flutter analyze lib/util/navigation lib/util/gpx lib/services/tracelet_position_source.dart lib/services/power/mountain_motion_channel.dart lib/services/nav_alert_notification_service.dart lib/provider/navigation_stats_provider.dart lib/routes/tour_done_screen.dart
flutter test test/util/navigation/ test/util/gpx/ test/provider/navigation_stats_baro_test.dart test/provider/navigation_stats_filtered_fix_test.dart
```
Android Kotlin compile sanity (fără semnătură release, doar compilare debug):
```bash
cd app/android && ./gradlew :app:compileDebugKotlin
```
