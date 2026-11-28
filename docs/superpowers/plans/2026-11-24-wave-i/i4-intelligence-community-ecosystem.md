# Sub-Val I4 — Trip Assistant, 3D Flyover, Heatmap & Health/Watch Ecosystem

> **Precondiții:** Sub-Valurile `I1`, `I2` și `I3` trecute + [`00-contracts-and-decisions.md`](./00-contracts-and-decisions.md) (`DI-13..DI-16`, `CI-11..CI-12`). Rulează **Step 0 (I4)** mai întâi pe un singur fir, apoi `I4-1..I4-4` pot rula în paralel (toate sloturile din `tour_done_screen.dart` să fie combinate la final pe un singur fir sau să nu se suprapună liniile).

---

## Step 0 (I4) — ARB Lot I4 + Rute GoRouter + `health` Gate (Secvențial, Primul)

**Fișiere deținute:**
- `app/lib/i18n/app_en.arb`
- `app/lib/i18n/app_ro.arb`
- `app/lib/provider/router_provider.dart` (înregistrare rute noi `/trip-assistant` și `/me/heatmap`)
- `app/pubspec.yaml` (opțional `health` strict conform `DI-15`, vezi nota de mai jos)

**Specificație:**
1. Adaugă cele 14 chei ARB din **Lot Step 0 — Sub-Val I4** (`tripAssistantEntryTitle` .. `healthSyncConnectTitle`).
2. În `app/lib/provider/router_provider.dart`, rezervă rutele cu shell/transition matching stilului existent:
   - `/trip-assistant` -> `TripAssistantScreen`
   - `/me/heatmap` -> `ActivityHeatmapScreen`
3. **Gate `DI-15` pentru pachetul `health`:** înainte de a adăuga `health` în `app/pubspec.yaml`, verifică compatibilitatea cu `compileSdk` / Gradle din `app/android/app/build.gradle.kts` (`Health Connect` cere de obicei `minSdk >= 26`, `compileSdk >= 34`). Dacă `minSdk < 26` sau necesită editări nevalidate iOS Podfile, **implementează `HealthSyncService` cu interfață curată + adapter opțional behind compile/runtime flag**, fără a bloca livrarea `CalorieEstimator` și `WatchGpxExporter`!
4. Rulează:
   ```bash
   cd app && flutter gen-l10n
   ```

---

## Task `I4-1`: `TripAssistantScorer` (`/trip-assistant`) & `RouteIntelligenceAnalyzer`

**Scop:** Să răspunzi cu adevărat inteligent la „Unde mergem sâmbătă cu 6 ore la dispoziție ca să nu ne prindă noaptea pe creastă și să avem apă pe traseu?”. Preluăm ideea `TripAssistantActivity` + `CustomRouteEditorActivity` din AllTrails, dar o facem **100% locală/deterministă (zero costuri LLM per căutare, funcționează și offline pe traseele din cache!)** și o îmbinăm cu punctele forte unice Wanderer: `RidgeSunsetCalculator` (lumină solară) + `TrailTodayStrip` (rapoarte recente de gheață/noroi) + surse de apă + acces tren.

**Fișiere deținute:**
- `app/lib/util/route/trip_assistant_scorer.dart` *(nou)*
- `app/lib/routes/trip_assistant_screen.dart` *(nou)*
- `app/lib/util/route/route_intelligence_analyzer.dart` *(nou)*
- `app/lib/routes/route_planner_screen.dart`
- `app/lib/components/map/explore_quick_chips.dart` *(buton compact intrare `tripAssistantEntryTitle`)*
- `app/test/util/route/trip_assistant_scorer_test.dart` *(nou)*
- `app/test/util/route/route_intelligence_analyzer_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. În `app/test/util/route/trip_assistant_scorer_test.dart`:
   - **Scorare constrângeri durată + lumină (`RidgeSunsetCalculator`):** dată fiind ora plecării `14:00` și două trasee similare ca lungime (unul cu durată estimată `4h` care termină la `18:00` când `sunset = 17:15`, și unul cu durată `2h30` care termină la `16:30`), traseul `2h30` primește punctaj pozitiv la lumină (`LightSafetyStatus.safe`), iar celălalt este penalizat sever sau retrogradat cu badge galben/roșu `tripAssistantSafetyBadge`.
   - **Filtru masiv + condiții hazard:** un traseu cu `gheata` raportată în ultimele 5 zile scade în scor dacă utilizatorul a selectat `easy / familyFriendly`.
   - **Fallback explicabil fără listă goală bruscă:** dacă niciun traseu nu respectă strict toate filtrele (ex. `<= 5 km` în Făgăraș), returnează lista goală pe secțiunea exactă + top 3 alternative cele mai apropiate marcate clar „Puțin peste limită (+1.2 km)”.
2. În `app/test/util/route/route_intelligence_analyzer_test.dart`:
   - **Detecție segment abrupt + timp estimat Naismith/Munter:** pe un traseu desenat de utilizator în `RoutePlannerScreen` cu un segment de `1.2 km` care urcă `+320 m` (panta medie `~26.6%`), `analyze()` întoarce `steepWarnings` cu intervalul `[distStart, distEnd]`, grad `26.6%`, plus avertisment de expunere peste `1850 m` altitudine dacă lipsesc zone împădurite/refugii apropiate.

### Pași exacți de implementare
1. **Implementează `TripAssistantScorer`** (`app/lib/util/route/trip_assistant_scorer.dart`):
   - Model `TripCandidateScore(Trail trail, double score, List<String> reasons, LightSafetyStatus? solarStatus)`.
   - Formula deterministă de scor `[0..100]`:
     - `35%` potrivire timp & distanță față de bugetul ales (`estimateSegmentDurationSeconds` din `app/lib/util/route/valhalla.dart`);
     - `25%` marjă de siguranță lumină folosind `RidgeSunsetCalculator` (`+25` safe, `+10` limită, `0` risc întuneric);
     - `20%` calitate & prospețime condiții (`marcaj_bun`, `izvorul_curge` pozitiv; `gheata`/`copac_cazut` negativ în ultimele 7 zile);
     - `20%` matching preferințe (`requireFamilyFriendlyOrWater`, dificultate, acces tren).
2. **Construiește `TripAssistantScreen`** (`app/lib/routes/trip_assistant_screen.dart`):
   - Wizard compact pe un singur ecran scrollabil (3 secțiuni scurte fără pași inutile):
     1. *Unde?* (Orice masiv sau alegere din `kDefaultRomanianMassifs` / Lângă mine).
     2. *Cât timp și ce nivel?* (2h / jumătate de zi / toată ziua + oră plecare + nivel).
     3. *Siguranță & Preferințe* (Să ajung pe lumină, Să aibă apă/refugiu, Acces cu trenul).
   - Afișează rezultatele ordonate după scor cu explicația transparentă sub formă de 2–3 tag-uri („Întoarcere la 16:20 pe lumină”, „Izvor verificat”, „420m D+”).
3. **Implementează `RouteIntelligenceAnalyzer`** (`app/lib/util/route/route_intelligence_analyzer.dart`) și conectează-l în `RoutePlannerScreen`:
   - Pe măsură ce utilizatorul adaugă puncte în `RoutePlannerScreen`, afișează un rezumat inteligent jos: timp real estimat de mers (urcare + coborâre), punct maxim, semnalare automată dacă are segmente `> 20%` pantă susținută peste `400 m` sau urcă în gol alpin `> 1800 m`.
4. Rulează testele:
   ```bash
   cd app && flutter test test/util/route/trip_assistant_scorer_test.dart test/util/route/route_intelligence_analyzer_test.dart
   ```

---

## Task `I4-2`: `TrailFlyoverController` 15s 3D/2.5D Sincronizat cu Profilul

**Scop:** O previzualizare video/cameră de `15 secunde` care zboară lin de-a lungul potecii pe `TrailDetailMapScreen`, sincronizată live cu un cursor pe `ElevationProfile` (ca „Immersive Trail Preview” din AllTrails, dar 100% pe hărțile locale vector/raster fără a descărca scene `libfilament` separate de zeci de MB). Respectă `DI-13` când `kTerrain3dSupported == false`.

**Fișiere deținute:**
- `app/lib/util/map/trail_flyover_controller.dart` *(nou)*
- `app/lib/util/map/terrain_3d.dart` (helper `flyoverCameraForProgress` / pitch `60°`)
- `app/lib/routes/trail_detail_map_screen.dart`
- `app/test/util/map/trail_flyover_controller_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/util/map/trail_flyover_controller_test.dart`:
1. **Resample uniform pe arc-length & bearing netezit:** pe o polilinie în unghi de 90° (`Nord 1km -> Est 1km`), la `t = 0.0` camera stă la start cu bearing ~`0°`; la `t = 0.5` (cotitură), bearing-ul este interpolat **pe cel mai scurt arc** (`45°`, NU `315°` peste 360°!) ca camera să nu facă spin violent!
2. **Stop curat la interacțiune manuală (`pauseOnUserGesture`):** dacă utilizatorul atinge harta în timp ce `isPlaying == true`, controller-ul oprește imediat ticker-ul fără erori și emite `isPlaying = false`.
3. **Final automat după `15 s`:** la `progress >= 1.0`, revine lin la `apply3dCamera(..., false)` sau rămâne oprit curat la punctul final.

### Pași exacți de implementare
1. **Implementează `TrailFlyoverController`** (`app/lib/util/map/trail_flyover_controller.dart` — pur matematic/stateful, `MapController` abstractizat prin callback `onCameraFrame(lat, lon, bearingDeg, pitchDeg, zoom, distanceM)`):
   - Pre-calculează cumulativ distanțele pe traseu și vectorul de bearing netezit (medie pe fereastră de `±120 m` în față/spate pentru zbor cinematografic lin, fără tremurat la colțuri GPX!).
   - La fiecare frame al `AnimationController(duration: Duration(seconds: 15))`:
     - calculează `center` interpolat pe `progress * totalDistM`;
     - setează `pitch = terrainSupported ? 62.0 : 58.0` (conform `DI-13` și `terrain_3d.dart`), `zoom = 14.3` ajustat ușor cu lungimea traseului (`clamp(12.8, 15.2)`);
     - actualizează simultan markerul + `highlightedDistanceM` din `ElevationProfile` (`I2-4`)!
2. **Conectează în `TrailDetailMapScreen`** (`app/lib/routes/trail_detail_map_screen.dart`):
   - Buton floating compact `flyoverStartButton` / `flyoverStopButton` (`Icons.flight_takeoff`).
   - Dacă `!kTerrain3dSupported`, activează automat shader-ul/opacitatea hillshade din `withTerrain(..., on: true, terrainSupported: kTerrain3dSupported)` cât rulează flyover-ul pentru aspect 2.5D bogat.
   - Orice `onMoveStarted` cu `reason == CameraChangeReason.apiGesture` (user drag/pinch) apelează `stop()`.
3. Rulează testele:
   ```bash
   cd app && flutter test test/util/map/trail_flyover_controller_test.dart
   ```

---

## Task `I4-3`: Personal `ActivityHeatmapScreen`, Pașaport Carpați (32) & Recap 9:16/1:1

**Scop:** Să transformi jurnalul de ture într-o experiență memorabilă personală și partajabilă:
1. O singură hartă cu **toate traseele tale suprapuse** (`Heatmap` local strict privat conform `DI-14`).
2. **Pașaport Carpați (`x / 32`)**: cele 32 de masive din `app/lib/components/me/massif_catalog.dart:9-42` devin un joc real de explorare montană (colorate în funcție de traseele/log-urile parcurse în fiecare masiv, chiar și cu 0 rețea).
3. **Hike Recap Card (`9:16` Story & `1:1` Post)** în `TourDoneScreen` cu polilinia traseului + profil altimetric mini + Dist/D+/Timp/Data/Masiv renderate în PNG prin `RepaintBoundary`.

**Fișiere deținute:**
- `app/lib/services/journal/activity_heatmap_aggregator.dart` *(nou)*
- `app/lib/routes/activity_heatmap_screen.dart` *(nou)*
- `app/lib/components/me/carpathian_passport_sheet.dart` *(nou)*
- `app/lib/components/trail/hike_recap_card.dart` *(nou)*
- `app/lib/routes/me_screen.dart`
- `app/lib/routes/tour_done_screen.dart` *(slot I4-3)*
- `app/test/services/journal/activity_heatmap_aggregator_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/services/journal/activity_heatmap_aggregator_test.dart`:
1. **Agregare GeoJSON + Privacy Zone (`DI-14`):** dat 3 ture locale (una plecând din fața casei cu `privacyTrimM = 500.0` aplicată când nu e traseu oficial):
   - GeoJSON FeatureCollection generat conține liniile simplificate (`polyline_simplify.dart`) cu capetele trim-uite când `applyPrivacyTrim == true`!
   - Când există suprapunere pe același segment în `2` ture diferite, atributul `density` reflectă agregarea, iar totalul agregat (`totalKm`, `totalElevationGainM`, `visitedMassifIds`) numără exact masivele unice!
2. **Calcul `CarpathianPassport`:** pentru `kDefaultRomanianMassifs` (32 intrări), marchează exact acele masive pentru care există cel puțin 1 tură locală/log în masivul respectiv și întoarce `completedCount / 32`.

### Pași exacți de implementare
1. **Implementează `ActivityHeatmapAggregator`** (`app/lib/services/journal/activity_heatmap_aggregator.dart`):
   - Citește turele înregistrate local din `MyHikesRepository` (`app/lib/services/journal/my_hikes_repository.dart`) + log-urile de vârf salvate offline.
   - Folosește `polyline_simplify.dart` pentru performanță fluidă MapLibre chiar și cu 150 de ture suprapuse (FeatureCollection cu `line-opacity: 0.45`, `line-color` contrastant `OutdoorTokens.actionPrimary`).
   - Grupează după cele 32 de masive din `kDefaultRomanianMassifs` (`massif_catalog.dart`).
2. **Creează `ActivityHeatmapScreen`** (`app/lib/routes/activity_heatmap_screen.dart`):
   - Hartă pe toată România (`romania_bounds.dart`), card sus flotant cu `totalKm`, `totalD+`, `visitedMassifs / 32`, tap pe orice masiv deschide `CarpathianPassportSheet` cu lista turelor tale din acel masiv.
3. **Creează `CarpathianPassportSheet` & leagă `MeScreen`:**
   - În `app/lib/routes/me_screen.dart`: adaugă banner-ul/butonul `activityHeatmapTitle` + `carpathianPassportTitle(done)` chiar deasupra sau în header-ul `MassifGrid`.
4. **Creează `HikeRecapCard` (`9:16` / `1:1`) & integrează în `TourDoneScreen`:**
   - Widget cu switcher format `9:16 Stories` / `1:1 Square` + temă `Transparent Dark / Mountain Slate / Light`.
   - Randează curba GPX simplificată + profil mini + 3 metrici mari tabelare (`tabularMetricStyle`) + watermark discret `Wanderer · Carpați`.
   - Captură cu `RepaintBoundary.toImage(pixelRatio: 3.0)` -> `SharePlus`.
5. Rulează testele:
   ```bash
   cd app && flutter test test/services/journal/activity_heatmap_aggregator_test.dart
   ```

---

## Task `I4-4`: `CalorieEstimator` Pandolf/ACSM, Health Sync & Export GPX Ceas

**Scop:** Mulți drumeți poartă un ceas Garmin / COROS / Suunto / Apple Watch sau vor caloriile arse în Apple Health / Health Connect:
1. Calcul științific local al caloriilor (ecuația Pandolf + corecție Santee pentru coborâri, care ține cont real de greutatea rucsacului + panta traseului!).
2. Export GPX curat 1-tap pe ceas (via share intent Android/iOS către Garmin Connect / COROS / Suunto App, incluzând `<wpt>` cu izvoare, refugii și vârfuri — **zero API key necesar** per `DI-16`).
3. Adapter opțional pentru Health Connect / HealthKit în `ConnectedDevicesScreen` (`DI-15`).

**Fișiere deținute:**
- `app/lib/util/health/calorie_estimator.dart` *(nou)*
- `app/lib/services/health/health_sync_service.dart` *(nou)*
- `app/lib/util/gpx/watch_gpx_exporter.dart` *(nou)*
- `app/lib/routes/connected_devices_screen.dart`
- `app/lib/routes/tour_done_screen.dart` *(slot I4-4)*
- `app/lib/components/trail/trail_panel.dart` *(buton secundar `exportWatchGpxButton`)*
- `app/test/util/health/calorie_estimator_test.dart` *(nou)*
- `app/test/util/gpx/watch_gpx_exporter_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. În `app/test/util/health/calorie_estimator_test.dart`:
   - **Mers plat 1h (`75 kg`, rucsac `6 kg`, `4.0 km/h`, pantă `0%`, teren potecă `eta = 1.2`):** estimarea este în intervalul fiziologic `[290, 410] kcal`.
   - **Urcare abruptă 1h (+15% pantă) vs mers plat:** caloriile urcării sunt de cel puțin `2.0x` mai mari decât pe plat!
   - **Rucsac mai greu (18 kg vs 0 kg) la aceeași pantă:** produce consum mai mare; coborâre `-18%` nu scade niciodată sub rata metabolică bazală (`> 70 kcal/h`, datorită corecției Santee/clamp).
2. În `app/test/util/gpx/watch_gpx_exporter_test.dart`:
   - Generează un XML GPX 1.1 valid (`gpx.dart` / `XmlDocument.parse` succes!):
     - Nume traseu curat ASCII/UTF-8 safe fără caractere de control;
     - Cel mult N puncte simplificate dacă ceasul cere limită (`<= 10.000` puncte);
     - Waypoint-urile oficiale (izvor, cabană, vârf, intersecție) au tag `<sym>` standard recunoscut de ceasurile Garmin (`Drinking Water`, `Lodge`, `Summit`, `Flag, Blue`) pentru afișare ca *Course Points* pe ceas!

### Pași exacți de implementare
1. **Implementează `CalorieEstimator`** (`app/lib/util/health/calorie_estimator.dart` — conform `CI-12`):
   - Iterează peste punctele consecutive `(p[i], p[i+1])`: calculează `dt`, distanță orizontală `ds`, pantă `G = (dEle / ds) * 100` clampată în `[-45, +45]` pentru protecție la spike GPS.
   - Aplică Pandolf (1977) pentru `G >= 0` și corecția Santee (2001) pentru `G < 0`:
     `M_corrected = M_level_and_incline - eta * ( (W+L)*V*|G|/3.5 - ((W+L)*pow(|G|+6, 2)/W) ... )`, clampat la minim `1.2 * BMR_watts`.
   - Adaugă `dt` invalid / staționări (`speed < 0.25 m/s` -> rata ușoară de pauză `~1.3 * BMR`, NU 0!).
2. **Implementează `WatchGpxExporter`** (`app/lib/util/gpx/watch_gpx_exporter.dart`):
   - Folosește `package:gpx/gpx.dart` (deja în `app/pubspec.yaml`) pentru a construi GPX 1.1 cu `<trk>` + `<wpt>` mapate pe simbolurile Garmin/COROS (`Drinking Water`, `Summit`, `Shelter` -> `Lodge`).
   - Scrie într-un fișier `.gpx` cu nume curat (`p.join(tmpDir, '${slug}_watch.gpx')`) și deschide `SharePlus` (`shareXFiles`) — pe telefon, Garmin Connect / COROS / Suunto apar automat ca destinații directe de import!
3. **Implementează `HealthSyncService`** (`app/lib/services/health/health_sync_service.dart`) și conectează `ConnectedDevicesScreen`:
   - Definește interfața curată `HealthWorkoutWriteRequest(start, end, distanceM, elevationGainM, caloriesKcal, title)`.
   - Dacă plugin-ul `health` nu e activat încă (`DI-15` gradle gate), afișează clar starea „Disponibil după configurare Health Connect” fără buton mort/crash; dacă e activat, cere permisiuni read/write workout și scrie tipul `HIKING`.
   - În `ConnectedDevicesScreen`: adaugă câmpul opțional `userWeightKg` & `packWeightKg` (persistat în `SmartOutdoorPrefsStore` pentru `CalorieEstimator`!) și toggle Health Connect / Apple Health.
4. **Conectează în `TourDoneScreen` și `TrailPanel`:**
   - `TourDoneScreen`: afișează `caloriesEstimatedLabel` (`~{kcal} kcal`) calculat din `CalorieEstimator` + buton „Salvează în Health” (când `HealthSyncService` este conectat).
   - `TrailPanel`: adaugă buton secundar compact `exportWatchGpxButton` în zona acțiunilor rapide / getting there.
5. Rulează testele:
   ```bash
   cd app && flutter test test/util/health/calorie_estimator_test.dart test/util/gpx/watch_gpx_exporter_test.dart
   ```

---

## Verificare Finală Sub-Val I4 & Verificare End-to-End Wave I

```bash
cd app
flutter analyze
flutter test test/util/navigation/ test/util/gpx/ test/util/route/ test/util/map/ test/util/health/ test/theme/ test/components/trail/ test/components/navigation/ test/components/map/ test/services/
cd ../db
go test ./...
```
