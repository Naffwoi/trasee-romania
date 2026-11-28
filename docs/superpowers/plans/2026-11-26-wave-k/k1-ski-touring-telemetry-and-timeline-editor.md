# Sub-Val K1 — Mod Schi de Tură / Iarnă, Segmentare Automată & Timeline Editor

> **Precondiții:** Citește [`00-contracts-and-decisions.md`](./00-contracts-and-decisions.md) (`DK-1..DK-4`, `CK-1..CK-4`). Rulează **Step 0 (K1)** pe un singur fir. După Step 0, **Batch A** (`K1-1`, `K1-3`, `K1-4 core`) rulează în paralel pe fișiere complet disjuncte, urmat de **Batch B** (`K1-2` și `K1-4 nav`).

---

## Step 0 (K1) — ARB Lot K1 + `SmartOutdoorPrefsStore` + Notificare ID `51` (Secvențial, Primul)

**Fișiere deținute:**
- `app/lib/i18n/app_en.arb`
- `app/lib/i18n/app_ro.arb`
- `app/lib/util/navigation/smart_outdoor_prefs_store.dart`
- `app/lib/services/nav_alert_notification_service.dart`
- `app/test/util/navigation/smart_outdoor_prefs_store_test.dart`

**Specificație Step 0:**
1. Adaugă cele **22 de chei ARB** din **Lot Step 0 — Sub-Val K1** (`winterSportModeLabel` .. `driveAwayReminderBody`) în `app/lib/i18n/app_en.arb` și `app/lib/i18n/app_ro.arb` (diacritice `ă, â, î, ș, ț`, placeholder metadata: `count: int`, `meters: int`, `kmh: String`, `minutes: int`).
2. Extinde non-breaking `SmartOutdoorPrefs` (`smart_outdoor_prefs_store.dart`) conform `CK-1`:
   - `enum ActivitySportMode { hiking, skiTouring, alpineSki, snowboard, snowshoe }`
   - `enum OfflineAutoUpdatePolicy { wifiOnly, wifiAndCellular, manual }`
   - Câmpuri noi: `preferredSportMode` (default `hiking`), `replaySkipPausesAndLifts` (`true`), `offlineAutoUpdatePolicy` (`wifiOnly`), `offlineLastAutoUpdateAtMs` (`null`).
   - `fromJson` trebuie să accepte JSON-uri vechi Wave I/J fără excepții.
3. Adaugă în `app/lib/services/nav_alert_notification_service.dart` ID-ul **`driveAwayNotificationId = 51`** și metoda `showDriveAwayReminder({required String title, required String body})` (fără a atinge ID-urile `43..50`).
4. Extinde `app/test/util/navigation/smart_outdoor_prefs_store_test.dart` pentru roundtrip și deserializare retro-compatibilă, apoi rulează:
   ```bash
   cd app && flutter gen-l10n && flutter test test/util/navigation/smart_outdoor_prefs_store_test.dart
   ```

---

## Task `K1-1`: `ActivitySegmentClassifier` (Urcare, Coborâre Schi, Telescaun, Pauză & Mașină)

**Scop:** `GpsTrackCropper` (`app/lib/util/gpx/gps_track_cropper.dart`) detectează doar o coadă auto la finalul traseului (`VehicleTailSuggestion`), fără a separa coborârile pe schiuri de instalațiile pe cablu sau segmentele auto de la mijlocul zilei. Implementăm clasificatorul determinist `ActivitySegmentClassifier` inspirat clean-room din pipeline-ul Slopes (`SegmentProcessor` / `DriveDetector` / `LiftMatchData`).

**Fișiere deținute (Batch A — paralel cu `K1-3`, `K1-4 core`):**
- `app/lib/util/gpx/activity_segment_classifier.dart` *(nou)*
- `app/test/util/gpx/activity_segment_classifier_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/util/gpx/activity_segment_classifier_test.dart`:
1. **Separare Urcare Foci (`ascentSkinning`) -> Coborâre (`descentRun`):** un track GPX sintetic `skiTouring` cu `+450 m D+` la `1.1 m/s` urmat de `-450 m D-` la `9.5 m/s` (`~34 km/h`) produce exact `1` `ascentSkinning` + `1` `descentRun`, `runCount == 1`, `totalRunDescentM ≈ 450`, `topSpeedKmh >= 33`.
2. **Detecție Telescaun / Telegondolă (`lift`):** o urcare liniară (`straightness >= 0.92`) cu `4.2 m/s` și `+320 m` urmată de coborâre în mode `alpineSki` separă corect `lift` (`liftCount == 1`) de `descentRun`, fără a adăuga verticalul telescaunului la `totalAscentM` activ!
3. **Detecție Mașină la mijlocul zilei (`vehicleDrive`):** `42 km/h` (`11.6 m/s`) pe teren plat timp de `90 s` între două coborâri este clasificat `ActivitySegmentKind.vehicleDrive` (`vehicleDuration >= 90 s`), nu `descentRun`.
4. **Track fără timestamps (`ele`-only):** clasifică sigur în `ascentHike`/`descentRun` fără crash și fără fals pozitiv `vehicleDrive`.

### Pași exacți de implementare
1. Implementează `ActivitySegmentClassifier.classify(List<TimedNavTrackPoint> points, {ActivitySportMode sportMode = ActivitySportMode.hiking})` conform `CK-2` (folosind netezire pe 3 puncte și fuziune segmente adiacente scurte `< 15 s`).
2. Expune `classifyFromGpx(Gpx gpx, {ActivitySportMode sportMode = ActivitySportMode.hiking})` refolosind `GpsTrackCropper.extractTrackPoints(gpx)`.
3. Rulează:
   ```bash
   cd app && flutter test test/util/gpx/activity_segment_classifier_test.dart
   ```

---

## Task `K1-3`: `WinterSportMode` în Start Tură, Calorii Zăpadă & `SkiTouringStatsStrip`

**Scop:** Utilizatorul să poată selecta sportul de iarnă înainte de pornire (`Drumeție`, `Schi de tură`, `Schi alpin`, `Snowboard`, `Rachete de zăpadă`), să primească calcul caloric adaptat zăpezii (`TerrainFactor.snow = 1.8` din `CalorieEstimator`), și să vadă live coborârile, verticalul negativ `D-` și viteza maximă, plus sfatul anti-pauză greșită la telescaun (`winterLiftAutoDetectTip`).

**Fișiere deținute (Batch A — paralel cu `K1-1`, `K1-4 core`):**
- `app/lib/components/navigation/ski_touring_stats_strip.dart` *(nou)*
- `app/lib/routes/trail_source_select_screen.dart`
- `app/lib/util/health/calorie_estimator.dart`
- `app/test/components/navigation/ski_touring_stats_strip_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/components/navigation/ski_touring_stats_strip_test.dart`:
1. `SkiTouringStatsStrip` randat cu `3` coborâri, `-1240 m D-` și `54.2 km/h` afișează `winterStatsRunsCount(3)`, `winterStatsDescentM(1240)` și `winterStatsTopSpeed('54.2')`, iar când `onLiftDetected == true` afișează bannerul calm `winterLiftAutoDetectTip`.
2. `CalorieEstimator.estimate(sportMode: ActivitySportMode.skiTouring, ...)` folosește automat multiplicatorul de zăpadă (`TerrainFactor.snow`) chiar și când nu s-a pasat manual `TerrainFactor`.
3. Selectorul din `TrailSourceSelectScreen` actualizează `preferredSportMode` în `SmartOutdoorPrefs`.

### Pași exacți de implementare
1. Creează `SkiTouringStatsStrip` (`OutdoorTokens`, compact pe `320px` la `1.3×` text scale).
2. Adaugă chip-ul/selectorul `winterSportModeLabel` în `trail_source_select_screen.dart` și suport opțional `ActivitySportMode` în `calorie_estimator.dart` păstrând 100% testele existente.
3. Rulează:
   ```bash
   cd app && flutter test test/components/navigation/ski_touring_stats_strip_test.dart test/util/health/
   ```

---

## Task `K1-4 (Core)`: `DriveAwayReminderDetector` (Alertă Plecare cu Mașina)

**Scop:** Spre deosebire de `ReturnToStartDetector` (`J4-2`, care se declanșează doar dacă ai revenit `<= 60 m` lângă start), dacă ai terminat traversarea la un alt capăt de vale și ai urcat în autobuz sau mașină fără să oprești înregistrarea, `DriveAwayReminderDetector` te atenționează după `45 s` la `>= 36 km/h`.

**Fișiere deținute (Batch A — paralel cu `K1-1`, `K1-3`):**
- `app/lib/util/navigation/drive_away_reminder_detector.dart` *(nou)*
- `app/test/util/navigation/drive_away_reminder_detector_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. Alergare sau coborâre rapidă pe schi (`9.0 m/s` timp de `20 s`) sau un singur spike GPS (`45 m/s` pentru `3 s`) -> **NU** declanșează (`shouldPrompt == false`).
2. Viteză constantă `11.5 m/s` (`41.4 km/h`) timp de `46 s` -> `shouldPrompt == true` o singură dată per sesiune (`dismiss()` oprește repetarea).

### Pași exacți de implementare
1. Implementează `DriveAwayReminderDetector` conform `CK-4`.
2. Rulează:
   ```bash
   cd app && flutter test test/util/navigation/drive_away_reminder_detector_test.dart
   ```

---

## Task `K1-2` (Batch B — Secvențial după `K1-1`): `TrackTimelineEditorEngine` & `TrackTimelineEditorSheet`

**Fișiere deținute:**
- `app/lib/util/gpx/track_timeline_editor.dart` *(nou)*
- `app/lib/components/trail/track_timeline_editor_sheet.dart` *(nou)*
- `app/lib/components/trail/track_crop_sheet.dart` *(buton/tab secundar „Editor segmente”)*
- `app/lib/routes/tour_done_screen.dart` *(slot K1-2: banner automat când `ActivitySegmentSummary.vehicleDuration >= 30s` + deschidere `TrackTimelineEditorSheet`)*
- `app/test/util/gpx/track_timeline_editor_test.dart` *(nou)*

### TDD First — Teste & Pași
1. Teste în `track_timeline_editor_test.dart`: `splitAtIndex` împarte un segment fără pierdere de puncte; `reclassify(lift -> descentRun)` actualizează `runCount` și `totalRunDescentM`; `exclude(vehicleDrive)` produce un `Gpx` exportabil fără punctele din mașină și recalculează `distanceM`/`duration` curat.
2. Creează `TrackTimelineEditorEngine` (`CK-3`) și `TrackTimelineEditorSheet` (bandă vizuală segmente colorate semantic cu `OutdoorTokens`, acțiuni `timelineEditorSplitAction`, `timelineEditorReclassifyAction`, `timelineEditorRemoveSegment`).
3. Integrează în `TrackCropSheet` și `TourDoneScreen` (fără a strica fluxul existent de privacy crop / recap / post-tour highlights).

---

## Task `K1-4 (Nav Slot)` (Batch B — Secvențial după `K1-1`, `K1-3`, `K1-4 Core`)

**Fișiere deținute:**
- `app/lib/routes/navigation_screen.dart` *(slot K1)*
- `app/lib/components/navigation/nav_stats_sheet.dart` *(slot K1)*

### Specificație
1. Când modul activ este `ActivitySportMode.isWinterSnow`, evaluează incrementul de segmente (via `ActivitySegmentClassifier`) și afișează `SkiTouringStatsStrip` în `NavStatsSheet`.
2. Conectează `DriveAwayReminderDetector` în loop-ul GPS: la declanșare, afișează banner/snackbar `driveAwayReminderTitle` + acțiune rapidă Finish și apelează `NavAlertNotificationService.showDriveAwayReminder` (ID `51`) când aplicația e în background.

---

## Verificare Finală Sub-Val K1 (Obligatorie înainte de K2)

```bash
cd app
flutter analyze lib/util/navigation/smart_outdoor_prefs_store.dart lib/services/nav_alert_notification_service.dart lib/util/gpx/activity_segment_classifier.dart lib/util/gpx/track_timeline_editor.dart lib/components/trail/track_timeline_editor_sheet.dart lib/components/navigation/ski_touring_stats_strip.dart lib/util/navigation/drive_away_reminder_detector.dart lib/routes/trail_source_select_screen.dart lib/routes/tour_done_screen.dart lib/routes/navigation_screen.dart
flutter test test/util/navigation/smart_outdoor_prefs_store_test.dart test/util/gpx/activity_segment_classifier_test.dart test/util/gpx/track_timeline_editor_test.dart test/components/navigation/ski_touring_stats_strip_test.dart test/util/navigation/drive_away_reminder_detector_test.dart test/util/gpx/gps_track_cropper_test.dart test/routes/tour_done_screen_test.dart test/services/nav_alert_notification_ids_test.dart
```
