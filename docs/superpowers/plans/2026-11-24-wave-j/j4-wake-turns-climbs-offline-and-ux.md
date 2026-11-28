# Sub-Val J4 — Wake-for-Turns, Live Climbs Drawer, Offline Granular/Delta, Wearables & Pin Discovery

> **Precondiții:** Sub-Valurile `J1`, `J2` și `J3` trecute + [`00-contracts-and-decisions.md`](./00-contracts-and-decisions.md) (`DJ-11..DJ-16`, `CJ-10..CJ-12`). Rulează **Step 0 (J4)** mai întâi pe un singur fir. Apoi **`J4-1`**, **`J4-3`** și **`J4-4`** pot rula în paralel pe fișiere complet disjuncte, iar **`J4-2`** rulează secvențial imediat după `J4-1` (doar din cauza integrării în `navigation_screen.dart` — logica pură a `J4-2` poate fi dezvoltată și testată în paralel!).

---

## Step 0 (J4) — ARB Lot J4 (Secvențial, Primul)

**Fișiere deținute:**
- `app/lib/i18n/app_en.arb`
- `app/lib/i18n/app_ro.arb`

**Specificație Step 0:**
1. Adaugă cele 27 de chei ARB din **Lot Step 0 — Sub-Val J4** (`navScreenTimeoutTitle` .. `mapDropPinEmpty`) în `app/lib/i18n/app_en.arb` și `app/lib/i18n/app_ro.arb`.
2. Rulează:
   ```bash
   cd app && flutter gen-l10n
   ```

---

## Task `J4-1`: `ScreenTimeoutMode.wakeForTurns` & `TurnScreenWakeController`

**Scop:** Să păstrăm ecranul stins între intersecții (economisind 35–50% baterie pe ture lungi de vară/iarnă) și să îl aprindem automat cu `120 m` înainte de fiecare bifurcație, alertă off-trail sau alertă de sens invers (`ScreenTimeoutMode` din Komoot). **Constrângere critică:** `MainActivity.kt:119-129` gestionează deja `applySosLockScreen` pentru alarmele SOS — noua funcționalitate trebuie izolată 100% astfel încât să nu slăbească sau să suprascrie vreodată lock-screen-ul SOS!

**Fișiere deținute (paralel cu `J4-3`, `J4-4`):**
- `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt`
- `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt` *(STRICT fără modificarea `applySosLockScreen` sau a canalului `SOS_ALARM_CHANNEL`)*
- `app/ios/Runner/MountainMotionPlugin.swift`
- `app/lib/services/power/mountain_motion_channel.dart`
- `app/lib/util/navigation/turn_screen_wake_controller.dart` *(nou)*
- `app/lib/routes/settings_notifications_screen.dart`
- `app/lib/components/navigation/nav_status_strip.dart`
- `app/lib/routes/navigation_screen.dart` *(slot J4-1)*
- `app/test/util/navigation/turn_screen_wake_controller_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/util/navigation/turn_screen_wake_controller_test.dart`:
1. **Mod `keepOn`:** la pornirea sesiunii apelează `setScreenKeepOn(true)` o singură dată și nu mai declanșează impulsuri redundante; la `dispose()`/`stop()` apelează `setScreenKeepOn(false)`.
2. **Mod `systemDefault`:** nu modifică flag-ul de ecran și nu emite niciun `pulseWakeScreenForTurn`.
3. **Mod `wakeForTurns` (`DJ-11`, `CJ-10`):**
   - La `distToNextManeuverM = 180 m`: NU aprinde ecranul.
   - La `distToNextManeuverM = 115 m` (`<= 120 m`): apelează `pulseWakeScreenForTurn(durationMs: 15000)` o singură dată pentru manevra curentă.
   - După trecerea virajului (`+30 m` past maneuver) sau la expirarea timeout-ului de `18 s`, eliberează wake-ul și respectă cooldown minim `15 s` înainte de următorul impuls.
   - La alertă `offTrail` sau `wrongDirection`: bypass cooldown și aprinde imediat (sau trimite fallback notificare time-sensitive când platforma raportează `false`, ex. iOS background).

### Pași exacți de implementare
1. **Bridge nativ Android (`MountainMotionPlugin.kt` & `MainActivity.kt`):**
   - În `MountainMotionPlugin.kt:366-407` (`onMethodCall`): adaugă `"setScreenKeepOn"` și `"pulseWakeScreenForTurn"`.
   - `setScreenKeepOn`: rulează pe `activity?.runOnUiThread` cu `window.addFlags/clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)`.
   - `pulseWakeScreenForTurn(durationMs)`: folosește `PowerManager` (`@Suppress("DEPRECATION")` `SCREEN_BRIGHT_WAKE_LOCK | ACQUIRE_CAUSES_WAKEUP` dacă `isInteractive == false`, cu tag `"wanderer:turn_wake"`) și un `Runnable` garantat pe `mainHandler` după `durationMs.clamp(3000, 18000)` care face `release()` în bloc `try/catch` + `stopAllInternal()` la detach.
   - În `MainActivity.kt`: expune doar `setShowWhenLocked` pentru navigație *doar dacă nu este deja activ SOS* (sau păstrează `applySosLockScreen` intact și lasă `WakeLock` pe `MountainMotionPlugin` fără a atinge `SOS_ALARM_CHANNEL`).
2. **Bridge nativ iOS (`MountainMotionPlugin.swift`):**
   - Adaugă `"setScreenKeepOn"` -> `DispatchQueue.main.async { UIApplication.shared.isIdleTimerDisabled = keepOn }` și reset `false` la `stopInternal()`.
   - Adaugă `"pulseWakeScreenForTurn"` -> dacă `UIApplication.shared.applicationState == .active`, setează `isIdleTimerDisabled = true` pentru `durationMs`, apoi revine la starea modului; dacă e în `.background`, returnează `false` (iOS nu permite wake programatic al ecranului în background, deci controller-ul Dart declanșează o notificare locală `timeSensitive` prin `NavAlertNotificationService`).
3. **Implementează `TurnScreenWakeController`** (`app/lib/util/navigation/turn_screen_wake_controller.dart`) + metodele pe `MountainMotionChannel`.
4. **Integrează UI:** selector `navScreenTimeoutTitle` în `SettingsNotificationsScreen` + chip rapid `navScreenTimeoutWakeShort` în `NavStatusStrip` + wiring în `NavigationScreen` (și reset sigur în `dispose()`).
5. Rulează testele:
   ```bash
   cd app && flutter test test/util/navigation/turn_screen_wake_controller_test.dart
   ```

---

## Task `J4-2`: `ClimbSegmentDetector`, Auto-Drawer Urcări Live & `ReturnToStartDetector`

**Scop:** Când urci o pantă lungă pe Făgăraș sau o cățărare MTB, vrei să știi exact cât mai ai din urcarea curentă, ce pantă medie urmează și ce puncte importante (izvor, șa, cabană) vin imediat după (`ClimbsAutoSwitchMode` + `Upcoming Waypoints`). Iar la finalul turei, dacă te-ai oprit la mașină/cabană lângă start fără să închizi aplicația, primești o reamintire automată (`ReturnToStartDetector`).

**Fișiere deținute:**
- **Logică & UI pur (paralel cu `J4-1`, `J4-3`, `J4-4`):**
  - `app/lib/util/navigation/climb_segment_detector.dart` *(nou)*
  - `app/lib/util/navigation/return_to_start_detector.dart` *(nou)*
  - `app/lib/components/navigation/nav_live_climb_card.dart` *(nou — card urcare activă + `NavUpcomingWaypointsRow`)*
  - `app/test/util/navigation/climb_segment_detector_test.dart` *(nou)*
  - `app/test/util/navigation/return_to_start_detector_test.dart` *(nou)*
- **Integrare ecrane (secvențial după `J4-1`):**
  - `app/lib/components/navigation/nav_elevation_panel.dart`
  - `app/lib/components/navigation/nav_stats_sheet.dart`
  - `app/lib/routes/navigation_screen.dart` *(slot J4-2 după J4-1)*

### TDD First — Teste de scris înainte de implementare
1. În `app/test/util/navigation/climb_segment_detector_test.dart`:
   - **Filtrare zgomot vs urcare reală (`DJ-12`, `CJ-11`):** o movilă de `250 m` cu `+35 m D+` este ignorată; o urcare de `1.800 m` cu `+210 m D+` (`11.6%` pantă medie) împărțită de o terasă plată scurtă de `90 m` este detectată ca **un singur** `DetectedClimbSegment` (`score ≈ 1800 * 11.6^1.5 ≈ 71.1k -> ClimbDifficultyGrade.hard`).
   - **Progres live pe urcare:** la `alongTrackM` în interiorul urcării #2 din 3, `activeClimbProgress(...)` returnează `navClimbsPositionLabel(2, 3)`, `remainingAscentM` și `remainingDistanceM`.
   - **Auto-switch hook:** cu `ClimbsAutoSwitchMode.climbsOnly`, intrarea în intervalul urcării emite un singur trigger `shouldOpenClimbView = true` per urcare; coborârile nu deschid drawer-ul decât pe `ClimbsAutoSwitchMode.both`.
2. În `app/test/util/navigation/return_to_start_detector_test.dart`:
   - **Protecție anti-fals-pozitiv la start (`DJ-13`):** stai `5 min` la start (`dist = 20 m`) -> `false`. Mergi `2.2 km` (depărtare max `900 m`), revii la `35 m` de start și stai `180 s` -> `true` o singură dată per sesiune.

### Pași exacți de implementare
1. **Implementează `ClimbSegmentDetector`** (`app/lib/util/navigation/climb_segment_detector.dart`) conform `CJ-11` + helper `activeClimbAt(double alongTrackM)` + `upcomingWaypointsAhead(List<Waypoint> waypoints, double alongTrackM, {int limit = 3})`.
2. **Implementează `ReturnToStartDetector`** (`app/lib/util/navigation/return_to_start_detector.dart`) conform `CJ-11` (`armDistanceM: 1500.0`, `minExcursionM: 300.0`, `returnRadiusM: 60.0`, `stationaryDuration: 180s`).
3. **Creează `NavLiveClimbCard` & `NavUpcomingWaypointsRow`** (`app/lib/components/navigation/nav_live_climb_card.dart`):
   - Afișează `Urcarea X din Y`, grad culoare (`OutdoorTokens`), mini-sparkline pentru panta urcării curente și `+m` rămași, urmat de următoarele `<= 3` waypoint-uri (apă/cabană/vârf) cu distanța până la ele.
4. **Integrează în `NavElevationPage`, `NavStatsSheet` și `NavigationScreen`:**
   - Montează `NavLiveClimbCard` în `NavElevationPage` (`nav_elevation_panel.dart`); când `ClimbsAutoSwitchMode` declanșează intrarea pe o urcare, expandează lin sheet-ul pe tab-ul de elevație (dacă utilizatorul nu l-a închis manual pe această urcare).
   - Când `ReturnToStartDetector` se declanșează, afișează snackbar/banner neintruziv `returnToStartReminderTitle` + `returnToStartStopNowAction` (deschide exit/finish) și notifică local dacă aplicația e în background.
5. Rulează testele:
   ```bash
   cd app && flutter test test/util/navigation/climb_segment_detector_test.dart test/util/navigation/return_to_start_detector_test.dart
   ```

---

## Task `J4-3`: Offline Granular (`OfflineDownloadProfile`), Delta Sync, Watch GPX `<rte>` & Wear OS

**Scop:** Komoot (`MapDownloadOptionsActivity`) permite alegerea exactă a straturilor descărcate ca să nu umpli telefonul, plus actualizarea în bloc a regiunilor învechite. Extindem `MassifOfflinePackService` (`app/lib/services/massif_offline_pack_service.dart`) cu `OfflineDownloadProfile` și sincronizare delta pe masiv, adăugăm „Actualizează regiunile vechi” în `SettingsOfflineRegionsScreen`, și îmbogățim `WatchGpxExporter` (`<rte>` + `<sym>`) + Wear OS (`WearableExtender`) fără nicio cheie API proprietară.

**Fișiere deținute (paralel cu `J4-1`, `J4-4`):**
- `app/lib/services/massif_offline_pack_service.dart`
- `app/lib/services/tile_repository_manager.dart`
- `app/lib/routes/settings_offline_regions_screen.dart`
- `app/lib/util/gpx/watch_gpx_exporter.dart`
- `app/lib/services/navigation/nav_lock_screen_presenter.dart`
- `app/test/services/massif_delta_sync_test.dart` *(nou)*
- `app/test/util/gpx/watch_gpx_exporter_course_points_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. În `app/test/services/massif_delta_sync_test.dart`:
   - **`OfflineDownloadProfile`:** pentru același masiv (`Bucegi`), `estimateMassifPack(..., profile: OfflineDownloadProfile(includeDem: false, includePhotos: false))` scade `estimatedDemBytes` la `0` și reduce `estimatedGpxBytes` eliminând `_avgTrailPhotoBytes` (economisind zeci de MB pe telefoane cu memorie mică!).
   - **`computeMassifDeltaPlan(...)`:** identifică strict traseele a căror dată `trail.updated` este mai nouă decât timestamp-ul local din snapshot și regiunile cu `region.version > region.lastDownloadedVersion` (exact câmpul deja existent în `TileRepositoryManager` la `tile_repository_manager.dart:247`!). Traseele și regiunile la zi NU sunt re-descărcate.
   - **Batch update all:** când există 2 regiuni cu `RegionStatus.updateAvailable`, `updateAllOutdatedRegions()` apelează descărcarea strict pe acele 2 regiuni.
2. În `app/test/util/gpx/watch_gpx_exporter_course_points_test.dart`:
   - `WatchGpxExporter.buildWatchGpxXml(...)` generează GPX 1.1 valid cu:
     - **un singur `<trkseg>` continuu** în `<trk>` (respectând regula Garmin din `route_anchor_marks.dart:32-34`);
     - `<wpt>` cu `<sym>` standard (`Drinking Water`, `Lodge`, `Summit`, `Danger`);
     - bloc `<rte>` (`includeRouteCoursePoints: true`) cu `<rtept>` sintetizate din viraje majore (`Left`, `Right`, `Summit`) compatibile cu ceasurile Garmin/COROS/Suunto.
   - `NavLockProgressPayload.toNotificationDetails()` include acțiuni/conținut concis Wear OS (`WearableExtender` hint / compact action label) fără erori pe unit test.

### Pași exacți de implementare
1. **Extinde `MassifOfflinePackService` (`app/lib/services/massif_offline_pack_service.dart`):**
   - Adaugă `OfflineDownloadProfile` (citit implicit din `SmartOutdoorPrefs`) în `estimateMassifPack` și `downloadMassifPack`.
   - Adaugă `computeMassifDeltaPlan(...)` și `syncMassifDelta(...)` pentru a actualiza exclusiv GPX-urile schimbate și regiunile `updateAvailable`.
2. **Extinde `TileRepositoryManager` (`app/lib/services/tile_repository_manager.dart`):**
   - Adaugă helper `outdatedRegions(List<RegionEntity>)` și `updateAllOutdatedRegions(...)` reutilizând `startVectorDownload` cu `ResumableArchiveDownloader`.
3. **Actualizează `SettingsOfflineRegionsScreen` (`app/lib/routes/settings_offline_regions_screen.dart`):**
   - Adaugă cardul colapsabil `offlineProfileTitle` cu cele 3 toggle-uri (`offlineProfileIncludeDem`, `offlineProfileIncludePhotos`, `offlineProfileIncludeHighlights`).
   - Adaugă banner-ul/butonul `offlineDeltaUpdateAllButton(count, sizeMb)` sus lângă rezumatul de spațiu când există regiuni/masive cu actualizări disponibile (altfel `offlineDeltaUpToDateBadge`).
4. **Upgrade `WatchGpxExporter` & `NavLockScreenPresenter`:**
   - În `watch_gpx_exporter.dart`: adaugă generarea opțională `<rte>` cu `<rtept>` (folosind `TrailManeuverSynthesizer.fromGpx` + waypoint-urile traseului) păstrând `<trkseg>` unic.
   - În `nav_lock_screen_presenter.dart`: formatează un mesaj scurt cu 2 câmpuri (`"↱ 120m · +180m · ETA 15:20"`) optimizat pentru ceasuri Wear OS / notificări mirror pe Apple Watch (`iosSubtitle`).
5. Rulează testele:
   ```bash
   cd app && flutter test test/services/massif_delta_sync_test.dart test/util/gpx/watch_gpx_exporter_course_points_test.dart test/services/navigation/nav_lock_screen_presenter_test.dart
   ```

---

## Task `J4-4`: Descoperire Pin pe Hartă („Trasee de Aici”), Badge Dual-Difficulty & Polish UX

**Scop:** Închidem bucla de descoperire și lizibilitate inspirată de Komoot:
1. Când pui degetul oriunde pe hartă în `MapScreen` (`map_screen.dart:1570-1630`), lângă „Planifică traseu de aici” ai și **„Trasee care pornesc de aici (5 km)”** (`atlas_point_search_button_hikes`) cu extindere la `15 km` și badge pentru acces gară CFR (`<= 3 km`).
2. Afișăm dificultatea duală (`F1..F3 · T1..T6`) și chip-ul interactiv de ritm (`Relaxat..Sportiv`) pe `TrailPanel` / `RouteAnchorSheet`, recalibrând durata pe loc.

**Fișiere deținute (paralel cu `J4-1`, `J4-3`):**
- `app/lib/components/map/drop_pin_nearby_trails_sheet.dart` *(nou)*
- `app/lib/routes/map_screen.dart` *(`_buildSelectedLocationPanel` la `:1539-1615`)*
- `app/lib/components/trail/page/trail_stats_row.dart`
- `app/lib/components/trail/trail_panel.dart` *(slot J4-4: badge `DualRouteDifficulty` + chip ritm)*
- `app/lib/components/route_planner/route_anchor_sheet.dart` *(slot J4-4: audit final etichete localizate)*
- `app/test/components/map/drop_pin_nearby_trails_sheet_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/components/map/drop_pin_nearby_trails_sheet_test.dart`:
1. **Filtrare pe rază `5 km` -> extindere `15 km`:** dintr-o listă cu 3 trasee la distanțe `1.8 km`, `4.2 km` și `9.5 km` față de pin:
   - La deschidere (`5 km`) afișează primele 2 trasee ordonate crescător după distanța până la trailhead.
   - Dacă niciun traseu nu e în `5 km`, afișează `mapDropPinEmpty` cu buton `15 km`; tap pe `15 km` include și traseul de la `9.5 km`.
2. **Badge gară CFR:** un traseu cu `trainAccessible == true` afișează chip-ul `mapDropPinTrainBadge`.
3. **Tap pe traseu:** apelează navigarea către pagina de detalii a traseului respectiv.

### Pași exacți de implementare
1. **Creează `DropPinNearbyTrailsSheet`** (`app/lib/components/map/drop_pin_nearby_trails_sheet.dart`):
   - Filtrează imediat traseele din bibliotecă / cache local (`trailLibraryProvider` / `mapClusterSearchProvider`) în raza `5 km` (cu comutator `5 km / 15 km`), arătând distanța până la start, D+, durată ajustată la `FitnessPaceLevel`, și chip `mapDropPinTrainBadge`.
2. **Actualizează `_buildSelectedLocationPanel` în `MapScreen`** (`app/lib/routes/map_screen.dart:1570-1615`):
   - Adaugă `FilledButton.tonalIcon` cu `mapDropPinTrailsNearbyAction` chiar lângă `plan_route_from_here`.
3. **Actualizează `TrailStatsRow` & `TrailPanel`:**
   - Adaugă pill-ul `plannerDifficultyDualBadge(fitness, tech)` calculat cu `RouteSurfaceWaytypeAnalyzer.classifyDualDifficulty` din GPX-ul traseului și permite schimbarea rapidă a ritmului (`FitnessPaceLevel`) dintr-un dialog/chip compact care actualizează durata estimată pe `TrailStatsRow` și `TrailTimeCard`.
4. **Audit curățenie i18n în `RouteAnchorSheet`:** verifică zero string-uri hardcodate rămase în planner.
5. Rulează testele:
   ```bash
   cd app && flutter test test/components/map/drop_pin_nearby_trails_sheet_test.dart test/components/trail/
   ```

---

## Verificare Finală Sub-Val J4 & Regresie Completă Wave J

```bash
cd app
flutter analyze lib/
flutter test test/util/navigation/turn_screen_wake_controller_test.dart test/util/navigation/climb_segment_detector_test.dart test/util/navigation/return_to_start_detector_test.dart test/services/massif_delta_sync_test.dart test/util/gpx/watch_gpx_exporter_course_points_test.dart test/components/map/drop_pin_nearby_trails_sheet_test.dart
# Verificare non-regresie SOS/BLE:
flutter test test/services/sos/ test/components/navigation/sos_dialog_no_location_test.dart test/components/navigation/my_sos_active_info_test.dart
cd ../db && go test ./...
cd ../web && npm run test:unit
```
