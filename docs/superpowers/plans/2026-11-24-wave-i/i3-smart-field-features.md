# Sub-Val I3 — Voice Coach Offline, Verificare 75%/35m, Masive Offline & AR

> **Precondiții:** Sub-Valurile `I1` & `I2` trecute + [`00-contracts-and-decisions.md`](./00-contracts-and-decisions.md) (`DI-5..DI-7`, `DI-12`, `CI-9..CI-11`). Rulează **Step 0 (I3)** mai întâi pe un singur fir, apoi rulează în paralel `I3-1`, `I3-3`, `I3-4`, `I3-5` și secvențial `I3-2` (singurul task cu migrare Go).

---

## Step 0 (I3) — ARB Lot I3 + `flutter_tts` Dependency Gate (Secvențial, Primul)

**Fișiere deținute:**
- `app/lib/i18n/app_en.arb`
- `app/lib/i18n/app_ro.arb`
- `app/pubspec.yaml` (adăugare `flutter_tts` conform `DI-5`)
- `app/android/app/src/main/AndroidManifest.xml` (bloc `<queries><intent><action android:name="android.intent.action.TTS_SERVICE" /></intent></queries>` pentru Android 11+)

**Specificație:**
1. Adaugă cele 15 chei ARB din **Lot Step 0 — Sub-Val I3** (`voiceCoachToggleLabel` .. `peakFinderExportPanorama`) în `app/lib/i18n/app_en.arb` și `app/lib/i18n/app_ro.arb`.
2. Adaugă `flutter_tts: ^4.2.0` (sau ultima versiune compatibilă cu Flutter `^3.13.0` și Dart SDK din `app/pubspec.yaml` fără conflict Gradle AGP) + query-ul Android `TTS_SERVICE` în `app/android/app/src/main/AndroidManifest.xml`.
   - **Atenție:** NU rula `pod install` automat (vezi regulile master); doar `flutter pub get && flutter gen-l10n`.
   - Verifică:
     ```bash
     cd app && flutter pub get && flutter gen-l10n
     ```

---

## Task `I3-1`: Offline Voice Coach (`VoiceCuePlanner` + `flutter_tts` + Ducking Audio)

**Scop:** Să nu scoți telefonul din buzunar la fiecare bifurcație prin ceață sau ploaie. Wanderer are deja `TrailManeuverSynthesizer` (`app/lib/util/navigation/trail_maneuver_synthesizer.dart:32-100`) care sintetizează 100% offline manevrele RO/EN din GPX! Peste el punem un planificator determinist cu anti-spam, anunț de marcaj turistic și reducere temporară a muzicii (audio focus ducking).

**Fișiere deținute:**
- `app/lib/util/navigation/voice_cue_planner.dart` *(nou)*
- `app/lib/services/navigation/offline_voice_coach.dart` *(nou)*
- `app/lib/util/navigation/trail_maneuver_synthesizer.dart` (helper public formatare marcaj pentru voce)
- `app/lib/routes/settings_notifications_screen.dart` (setări voce, test voce, toggle marcaj)
- `app/lib/routes/navigation_screen.dart` *(slot I3-1: buton rapid mute/unmute + hook către `_trackProgress` și `OffTrailAlertGate`)*
- `app/test/util/navigation/voice_cue_planner_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/util/navigation/voice_cue_planner_test.dart`:
1. **Trigger viraj la 150m & <= 35m fără duplicat:** pe un `NavigateResponse` cu viraj dreapta la `500 m`:
   - La `345 m` (`155 m` rămași): `plan()` NU emite încă.
   - La `355 m` (`145 m` rămași): emite `VoiceCueKind.turnApproach` (`"Peste 150 de metri, virează la dreapta"`).
   - La `365 m`: **NU** repetă `turnApproach` (id manevră deja marcat!).
   - La `470 m` (`30 m` rămași): emite `VoiceCueKind.turnNow` (`"Acum virează la dreapta. Urmează Bandă Roșie"` dacă `announceMarkings == true`).
2. **Prioritate siguranță + Cooldown (`20 s`):** dacă în secunda următoare unui `turnApproach` (`priority 2`), `OffTrailAlertGate` emite `OffTrailAlert.leftTrail` (`priority 3`), `VoiceCuePlanner` **NU** așteaptă 20s și vorbește imediat alerta de ieșire de pe traseu! Dacă după 5s vine alt `turnApproach` (`priority 2`), respectă cooldown-ul de `20s`.
3. **Alertă solară integrată (avantaj unic Wanderer):** când `RidgeSunsetCalculator` raportează `< 60 min` până la umbra/apusul după creastă, emite o singură dată pe sesiune `VoiceCueKind.solarWarning`.
4. **Silence când `enabled == false` (`DI-6`):** nu produce niciun `VoiceCueEvent`.

### Pași exacți de implementare
1. **Implementează `VoiceCuePlanner`** (`app/lib/util/navigation/voice_cue_planner.dart` — Dart pur, testabil unitar fără platform channel!):
   - Primește starea curentă: `alongTrackM`, `maneuvers` (`NavigateResponse`), `offTrailAlert`, `trailMarkingLabel` (ex. `"Bandă Roșie"` / `"Triunghi Albastru"`), `minutesToRidgeSunset`, `gpsHealthIssue`, `now`, și `SmartOutdoorPrefs`.
   - Ține `Set<String> _announcedKeys` (`turnApproach:{idx}`, `turnNow:{idx}`, `solar_60m`) + `DateTime? _lastSpokenAt`.
   - Adaugă și helper RO pentru `TrailManeuverSynthesizer` care traduce marcajul brut (`banda_rosie` -> `"Bandă Roșie"`, `triunghi_galben` -> `"Triunghi Galben"`, `cruce_albastra` -> `"Cruce Albastră"`, `punct_rosu` -> `"Punct Roșu"`).
2. **Implementează `OfflineVoiceCoach`** (`app/lib/services/navigation/offline_voice_coach.dart`):
   - Wrapper subțire peste `FlutterTts` cu interfață abstractă `TtsDriver` (injectabilă cu mock în teste!).
   - La `init(localeCode)`: încearcă setarea limbii (`ro-RO` sau `en-US`). Dacă `await tts.isLanguageAvailable("ro-RO")` e fals (ex. telefon fără pachet vocal românesc instalat), face fallback grațios pe `en-US` SAU pe ton audio / snackbar unic `"Instalează vocea română în setările telefonului"` — NU crapă niciodată offline!
   - Pe Android: configurează `setAudioAttributesForNavigation()` / `AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK` suportat nativ de `flutter_tts` pentru a reduce temporar muzica/podcastul cât durează fraza. Pe iOS: `setIosAudioCategory(Playback, [duckOthers, interruptSpokenAudioAndMixWithOthers])`.
3. **Integrează în `SettingsNotificationsScreen` & `NavigationScreen`:**
   - În `app/lib/routes/settings_notifications_screen.dart`: adaugă switch `voiceCoachToggleLabel`, switch `voiceCoachMarkingsToggle`, și buton `voiceCoachTestButton` (citește `"Traseu verificat. Urmează Bandă Roșie."`).
   - În `app/lib/routes/navigation_screen.dart`: adaugă icon compact mute/unmute (`Icons.volume_up` / `Icons.volume_off`) în controalele secundare; la fiecare tick de progres pasează starea la `VoiceCuePlanner`.
4. Rulează testele:
   ```bash
   cd app && flutter test test/util/navigation/voice_cue_planner_test.dart
   ```

---

## Task `I3-2`: `TrailCompletionVerifier` (75% / 35m), Auto-Matcher & Migrare Go `1793700000`

**Scop:** Să creștem încrederea comunității exact ca „Verified Completed” din AllTrails (`MapVerifier` + `zfp.a`: `>= 75%` în coridor `<= 35 m`), dar **fără să rupem** verificarea de vârf existentă în `db/hooks/summit_log_ascent.go` (`ascentTrailheadRadiusM=150m`, `ascentSummitRadiusM=60m`). Plus **Auto-Matcher**: când înregistrezi o tură liberă (Free Hike) fără să selectezi traseul înainte, `TourDoneScreen` detectează automat ce traseu din bibliotecă/catalog ai parcurs!

**Fișiere deținute:**
- `app/lib/util/route/trail_completion_verifier.dart` *(nou)*
- `app/lib/util/route/trail_auto_matcher.dart` *(nou)*
- `app/lib/models/comment.dart`
- `app/lib/models/summit_log.dart`
- `app/lib/components/trail/comment_card.dart`
- `app/lib/components/trail/summit_log_card.dart`
- `app/lib/components/trail/page/review_composer_sheet.dart`
- `app/lib/routes/tour_done_screen.dart` *(slot I3-2)*
- `db/migrations/1793700000_verified_ascents_and_reviews.go` *(nou — după `1793610000`)*
- `db/hooks/trail_reviews.go`
- `db/hooks/summit_log_ascent.go`
- `app/test/util/route/trail_completion_verifier_test.dart` *(nou)*
- `db/hooks/trail_reviews_test.go` *(extindere)*

### TDD First — Teste de scris înainte de implementare
1. În `app/test/util/route/trail_completion_verifier_test.dart`:
   - **Parcurs complet (82% în coridor `<= 35 m`):** trail de `4000 m` împărțit în segmente, track GPS care acoperă `3280 m` la distanță `12 m` de axă -> `verified == true`, `coverageRatio ≈ 0.82`.
   - **Parcurs parțial (62%):** track GPS doar pe primii `2480 m` -> `verified == false`, `coverageRatio ≈ 0.62`.
   - **Track dus-întors pe aceeași jumătate (anti-cheat!):** dacă mergi 10 km în zig-zag DOAR pe primul segment de 500 m al unui traseu de 4 km, `coveredMeters` se calculează pe **segmentele distincte ale traseului oficial acoperite**, deci `coverageRatio` rămâne `0.125`, NU `2.5`!
   - **`TrailAutoMatcher`:** dat un catalog de 3 trasee locale cu bounding-box-uri apropiate și un track înregistrat, întoarce traseul cu `coverageRatio` maxim dacă depășește `0.75` (altfel `null`).
2. În `db/hooks/trail_reviews_test.go`:
   - Clientul trimite un comment (`rating: 5`, `trail: t1`) ÎNCERCÂND să injecteze `gps_verified: true` fără să aibă niciun `summit_logs` verificat -> hook-ul Go suprascrie forțat `gps_verified = false`, `coverage_ratio = 0`.
   - Clientul are un `summit_logs` recent (`<= 30 zile`) pe `t1` cu `gps_verified = true, coverage_ratio = 0.88` (sau `ascent_verified = true`) -> hook-ul setează automat pe comment `gps_verified = true`, `coverage_ratio = 0.88`!
   - Verificare back-compat `summit_log_ascent_test.go`: toate testele existente cu `ascent_verified` (`150m`/`60m`) continuă să treacă neschimbate.

### Pași exacți de implementare
1. **Implementează `TrailCompletionVerifier`** (`app/lib/util/route/trail_completion_verifier.dart` — conform `CI-10`):
   - Resamplează `trailPoints` la pași uniformi de max `25 m` (`seg_0 .. seg_{k-1}`).
   - Pentru fiecare segment `i`, verifică dacă există cel puțin un punct din `recordedPoints` (filtrat fără `isWarmup`, din `rawBreadcrumb`) la distanță Haversine `<= corridorM` (`35.0 m`). (Folosind grilă spațială ~`100 m` sau bbox pre-filter pentru `O(N)` rapid pe 50 km).
   - `coveredMeters = sum(segLen[i] unde segCovered[i] == true)`; `coverageRatio = totalTrailMeters > 0 ? coveredMeters / totalTrailMeters : 0`.
2. **Implementează `TrailAutoMatcher`** (`app/lib/util/route/trail_auto_matcher.dart`):
   - Pre-filtrează traseele al căror bbox se intersectează cu bbox-ul track-ului (`+50 m` buffer), apoi rulează `TrailCompletionVerifier.verify`, returnând cel mai bun rezultat `>= 0.75`.
3. **Creează migrarea Go `db/migrations/1793700000_verified_ascents_and_reviews.go`:**
   - Adaugă pe `comments`: `gps_verified` (`BoolField`), `coverage_ratio` (`NumberField`, Min `0`, Max `1`), `verified_summit_log_id` (`TextField`, max `64`).
   - Adaugă pe `summit_logs`: `gps_verified` (`BoolField`), `coverage_ratio` (`NumberField`, Min `0`, Max `1`).
4. **Actualizează hook-urile Go:**
   - `db/hooks/summit_log_ascent.go`: păstrează integral algoritmul de summit (`ascent_verified`), și dacă clientul urcă GPX/track pe `summit_logs`, calculează sau validează `coverage_ratio` server-side peste track-ul traseului când GPX-ul e disponibil (plafonat strict `[0, 1]`), setând `gps_verified = coverage_ratio >= 0.75 || ascent_verified`.
   - `db/hooks/trail_reviews.go`: suprascrie întotdeauna `gps_verified` și `coverage_ratio` din DB (verificând `summit_logs` ale autorului pe acel `trail` în ultimele 30 zile), respingând spoofing-ul din payload!
5. **UI & Modele Flutter:**
   - Extinde `Comment` (`app/lib/models/comment.dart`) și `SummitLog` (`app/lib/models/summit_log.dart`) cu `bool gpsVerified` (default `false`) și `double? coverageRatio`.
   - Pe `CommentCard` (`app/lib/components/trail/comment_card.dart`) și `SummitLogCard`: afișează pill verde `verifiedReviewBadge(pct)` când `gpsVerified == true`.
   - În `TourDoneScreen`: dacă ai mers Free Hike și `TrailAutoMatcher` găsește o potrivire, arată cardul `matchedTrailBanner(trailName, pct)` cu buton 1-tap „Asociază și publică recenzie verificată”; în `ReviewComposerSheet`, dacă utilizatorul are log verificat local/server pe acest traseu, afișează bifa `verifiedCompletionBadge`.
6. Rulează testele Flutter + Go:
   ```bash
   cd app && flutter test test/util/route/trail_completion_verifier_test.dart
   cd ../db && go test ./migrations/... ./hooks/...
   ```

---

## Task `I3-3`: Lock-Screen Progress Bar, Airplane Mode Tip & Live Check-in `+30 min`

**Scop:** Reducem dramatic consumul de baterie pe munte și anxietatea celor de acasă fără a atinge sistemul SOS:
1. Bara de progres + distanță/D+ rămasă vizibilă direct pe notificarea persistentă de ecran blocat (`NavLockScreenPresenter`).
2. Sfat ne-intruziv „Mod Avion” o singură dată per tură când lipsește semnalul celular >= 5 minute.
3. Un singur tap **`+30 min ETA`** în `GroupSheet` și pe Live Share astfel încât familia care urmărește link-ul tău public (`trail_live_watch.go`) să vadă ora actualizată de sosire fără să declanșeze alarme false.

**Fișiere deținute:**
- `app/lib/services/navigation/nav_lock_screen_presenter.dart`
- `app/lib/components/navigation/airplane_battery_tip_banner.dart` *(nou)*
- `app/lib/services/navigation/nav_live_sync_controller.dart`
- `app/lib/components/navigation/group_sheet.dart`
- `db/routes/trail_live_watch.go`
- `app/test/services/navigation/nav_lock_screen_presenter_test.dart` *(nou / extindere)*
- `db/routes/trail_live_watch_test.go` *(extindere)*

### TDD First — Teste de scris înainte de implementare
1. În `app/test/services/navigation/nav_lock_screen_presenter_test.dart`:
   - Când navighezi un traseu de `10 km` și ești la `4 km`, payload-ul de notificare Android conține `progress = 40`, `maxProgress = 100`, `indeterminate = false` și subtitlu formatat clar: `"4.0 / 10.0 km · +320m · ETA 16:40"`.
   - Când ești în Free Hike (fără traseu țintă), `showProgress = false` (fără bară falsă 0%).
2. În test `airplane_battery_tip_banner_test.dart`:
   - Trigger doar după `>= 5 minute` continue fără conexiune date/celular în timpul navigării + se poate închide cu `X` și **NU** mai reapare în aceeași sesiune.
3. În `db/routes/trail_live_watch_test.go`:
   - Endpoint-ul / payload-ul de prelungire ETA adaugă `30 minutes` peste `eta_at` curent al sesiunii de share activă (cu validare max `+240 min` extinderi cumulate și autentificare strict pe proprietarul sesiunii!). Watcher-ii publici (`trail_live_watch`) primesc noul `eta_at` și banner-ul de status actualizat.

### Pași exacți de implementare
1. **Extinde `NavLockScreenPresenter`** (`app/lib/services/navigation/nav_lock_screen_presenter.dart`):
   - Adaugă progres numeric `[0..100]` (`AndroidNotificationDetails.showProgress`, `maxProgress: 100`, `progress: pct`) și o singură linie compactă cu `rămas km`, `D+`, `ETA estimat`.
   - Pe iOS: actualizează `subtitle` pe notificarea de progres / background cue.
2. **Creează `AirplaneBatteryTipBanner`** (`app/lib/components/navigation/airplane_battery_tip_banner.dart`):
   - Observă starea de conectivitate + durata continuă fără rețea (`>= 5 min`).
   - Afișează card subțire informativ `airplaneTipBannerTitle` + `airplaneTipBannerBody` (NU cere automat activarea Modului Avion — utilizatorul o face din Control Center/Quick Settings pentru că aplicațiile terțe nu au voie pe Android/iOS).
3. **Adaugă `+30 min ETA` în Live Check-in:**
   - Backend (`db/routes/trail_live_watch.go` și structura sesiunii watch): acceptă câmp `eta_at` (RFC3339) și endpoint `POST /api/wanderer/live/watch/extend` (sau update în `NavLiveSyncController` heartbeat cu `+1800s` pe `eta_at`, verificat owner-only!).
   - Frontend (`NavLiveSyncController` + `GroupSheet` în `app/lib/components/navigation/group_sheet.dart`): buton compact `liveCheckInExtend30m` care adaugă `30 min` local instant și trimite actualizarea la primul burst disponibil (inclusiv outbox dacă offline temporar!), afișând toast-ul `liveCheckInExtendedToast`.
4. Rulează testele:
   ```bash
   cd app && flutter test test/services/navigation/nav_lock_screen_presenter_test.dart
   cd ../db && go test ./routes -run TestTrailLiveWatch
   ```

---

## Task `I3-4`: `MassifOfflinePackService` (1-Tap per Masiv) & Auto-Download Wi-Fi Favorite

**Scop:** Să nu fii nevoit să descarci 18 trasee unul câte unul înainte să pleci în Bucegi sau Piatra Craiului. Alegi masivul -> vezi exact MB necesari -> un tap descarcă pachetul complet (trasee + DEM + tile-uri + ape/Salvamont), iar lista de „Favorite” se poate sincroniza automat doar când ești acasă pe Wi-Fi (`DI-12`, `CI-11`).

**Fișiere deținute:**
- `app/lib/services/massif_offline_pack_service.dart` *(nou)*
- `app/lib/services/trail_download_service.dart` (expune batch queue + anulare curată)
- `app/lib/routes/settings_offline_regions_screen.dart`
- `app/lib/components/trail/page/trail_getting_there_card.dart` (chip/buton „Descarcă tot masivul”)
- `app/lib/routes/saved_screen.dart` (switch `wifiAutoDownloadSavedToggle`)
- `app/test/services/massif_offline_pack_service_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/services/massif_offline_pack_service_test.dart`:
1. **Estimare dimensiune (`estimateMassifPack`):** pentru `"Bucegi"` cu 12 trasee și DEM/tiles asociate, calculează `MassifPackEstimate` cu `trailCount = 12`, total bytes deterministic și verificare `disk_space_2` (`hasEnoughSpace = freeBytes >= totalEstimatedBytes * 1.15` — rezervă de siguranță 15%!).
2. **Protecție spațiu insuficient:** dacă spațiul liber pe disc `< totalEstimatedBytes * 1.15`, refuză pornirea descărcării cu o eroare lizibilă în română (`"Nu e destul spațiu liber..."`) înainte de a descărca un singur byte.
3. **Auto-download Wi-Fi Favorite (`DI-12`):** când `wifiAutoDownloadSaved == true`:
   - pe conexiune celulară (`ConnectivityResult.mobile`) -> NU pornește nicio descărcare (returnează `skippedCellular`).
   - pe `ConnectivityResult.wifi` -> pune în coadă maxim `3` descărcări concurente pentru traseele salvate care nu sunt încă offline (`availableOffline == false`).

### Pași exacți de implementare
1. **Implementează `MassifOfflinePackService`** (`app/lib/services/massif_offline_pack_service.dart`):
   - Folosește cele 32 de masive din `kDefaultRomanianMassifs` (`app/lib/components/me/massif_catalog.dart:9-42`) și serviciul existent `TrailDownloadService` + `TileRepositoryManager` (`app/lib/services/tile_repository_manager.dart`).
   - Adaugă `Stream<MassifDownloadProgress>` cu progres aggregat (`completedTrails / totalTrails`, `bytesDone`) și `CancelToken` partajat.
   - Verifică spațiul liber cu `disk_space_2` (`>= estimated * 1.15`) înainte de start.
2. **Integrează UI-ul:**
   - `SettingsOfflineRegionsScreen`: secțiune sus „Pachete pe Masive” cu căutare rapidă în cele 32 masive, badge `massifPackReadyBadge` pentru masivele complet offline și buton `massifPackDownloadButton(sizeMb)`.
   - `TrailGettingThereCard`: arată numele masivului curent + link direct către descărcarea pachetului de masiv.
   - `SavedScreen`: adaugă un switch compact sus `wifiAutoDownloadSavedToggle` persistat în `SmartOutdoorPrefsStore`; când devine `true` pe Wi-Fi, pornește sincronizarea în fundal pentru traseele din Favorite.
3. Rulează testele:
   ```bash
   cd app && flutter test test/services/massif_offline_pack_service_test.dart
   ```

---

## Task `I3-5`: AR `PeakFinderSheet` Calibrare Persistentă & Export Panoramă Etichetată

**Scop:** Magnetometrul telefonului deviază frecvent `±5..15°` față de nordul real lângă bețe de aluminiu sau stâncă feruginoasă. Astăzi `_manualOffsetDeg` din `peak_finder_sheet.dart:38` se resetează la 0 la fiecare deschidere! Persistăm calibrarea în `SmartOutdoorPrefsStore` și adăugăm buton de export imagine cu vârfurile etichetate (ca un recap instant de pe creastă).

**Fișiere deținute:**
- `app/lib/components/navigation/peak_finder_sheet.dart` (`:38-44`, `:154-180`)
- `app/lib/util/navigation/peak_finder_engine.dart`
- `app/test/components/navigation/peak_finder_sheet_test.dart` *(extindere)*

### TDD First — Teste de scris înainte de implementare
În `app/test/components/navigation/peak_finder_sheet_test.dart`:
1. La deschiderea `PeakFinderSheet`, citește `peakFinderCompassOffsetDeg` din `SmartOutdoorPrefsStore`; dacă a fost salvat `-12.5°`, începe direct cu `_manualOffsetDeg = -12.5`.
2. După drag orizontal (`onHorizontalDragUpdate` -> `onHorizontalDragEnd`), persistă noul offset în `SmartOutdoorPrefsStore` și afișează scurt badge-ul `peakFinderCalibrationSaved(deg)`. Buton mic „Reset 0°” resetează offset-ul la `0.0` și șterge din store (`null`).
3. Eroarea de busolă din `:162, :169` folosește acum noul `theme.colorScheme.error` (`#B91C1C` reparat în `I2-1`), fiind perfect lizibilă.
4. Butonul `peakFinderExportPanorama` declanșează capturarea `RepaintBoundary` în PNG temporar + `SharePlus` (injectabil în test) fără crash dacă nu există rețea.

### Pași exacți de implementare
1. Încapsulează zona de panoramă AR/Canvas din `PeakFinderSheet` într-un `RepaintBoundary(key: _panoramaBoundaryKey)` care conține silueta munților + etichetele vârfurilor + linia de orizont + timestamp/altitudine curentă (fără butoanele de jos!).
2. La `initState`, încarcă `SmartOutdoorPrefsStore.load()` și aplică `peakFinderCompassOffsetDeg ?? 0.0` cu normalizare în `[-180, +180]`.
3. În `GestureDetector.onHorizontalDragEnd`, salvează `_manualOffsetDeg` debounce-uit prin `SmartOutdoorPrefsStore.save(...)`.
4. Adaugă în `peak_finder_engine.dart` un formatter pur `formatPanoramaCaption(PeakCandidate? mainPeak, double? altM)` pentru watermark-ul discret din colțul imaginii exportate.
5. Adaugă buton icon „Share” (`peakFinderExportPanorama`) în bara superioară a `PeakFinderSheet`: randează `RenderRepaintBoundary.toImage(pixelRatio: 2.0)`, salvează PNG în cache temporar și deschide share sheet OS.
6. Rulează testele:
   ```bash
   cd app && flutter test test/components/navigation/peak_finder_sheet_test.dart test/util/navigation/peak_finder_engine_test.dart
   ```

---

## Verificare Finală Sub-Val I3 (Obligatorie înainte de I4)

```bash
cd app
flutter analyze lib/util/navigation lib/services/navigation lib/util/route lib/services/massif_offline_pack_service.dart lib/components/trail lib/components/navigation/peak_finder_sheet.dart lib/routes/tour_done_screen.dart
flutter test test/util/navigation/voice_cue_planner_test.dart test/util/route/trail_completion_verifier_test.dart test/services/navigation/ test/services/massif_offline_pack_service_test.dart test/components/navigation/peak_finder_sheet_test.dart
cd ../db
go test ./...
```
