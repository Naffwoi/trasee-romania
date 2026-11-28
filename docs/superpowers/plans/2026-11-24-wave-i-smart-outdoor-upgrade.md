# Wave I — Smart Outdoor Upgrade (Master Plan)

> **For agentic workers:** Acest master plan coordonează 4 sub-valuri executabile (`I1 -> I2 -> I3 -> I4`) împărțite în 19 task-uri atomice. Citește obligatoriu [`00-contracts-and-decisions.md`](./2026-11-24-wave-i/00-contracts-and-decisions.md) înainte de orice modificare și respectă Ownership Tables și Step 0 ARB pentru fiecare sub-val. Nu modifica fișiere sub `app/lib/services/sos/**` sau `app/lib/services/ble/**`, nu rula `pod install`, și nu face `git commit` / `git push` fără acord explicit.

**Goal:** Transformarea aplicației Wanderer într-un companion montan de top prin combinarea avantajelor proprii de siguranță montană (BLE mesh SOS, Salvamont local, GSM Viewshed, DEM solar, Kalman pedometric/barometric) cu fiabilitatea GPS, ergonomia outdoor în soare puternic, funcțiile smart de teren și ecosistemul post-tură identificate prin analiza clean-room a AllTrails `v26.11.10`.

**Architecture:** Clean-room reimplementation în 4 straturi secvențiale:
1. **`I1` (Motor GPS, Barometru, Watchdog & Offline Crop):** extindere non-breaking a `NavFix` cu `verticalAccuracyM`, warm-up gate anti-derivație la pornire, netezire altitudine EWMA cu barometru, smoothing dual-path cu lookahead de 3 puncte și coridor de traseu fără telepoarte, watchdog nativ Android/iOS + `MountainMotionPlugin` cu detecție power-saver/battery optimization și autorecuperare (max 3), plus tăiere offline a pistei GPX la final (`CropRecording` + auto-detecție sfârșit cu mașina).
2. **`I2` (Design Outdoor & Ergonomie HUD):** paletă clară de contrast outdoor (`OutdoorTokens` inclusiv Sun Mode opțional) + fixarea bug-ului critic `colorScheme.error` din `app/lib/theme/theme.dart:23`, CTA fix jos pe pagina de traseu + card „Astăzi pe traseu”, Hold-to-Finish (1.5s) pe stop înregistrare, sheet de diagnostic GPS și limite de max 3 layere pe hartă, grafic de altitudine bidirecțional sincronizat cu harta + bară suprafață traseu, filtre rapide active/ștergibile în Explore.
3. **`I3` (Funcții Smart de Teren):** ghidaj vocal offline (`flutter_tts` + ducking audio peste `TrailManeuverSynthesizer` + marcaje românești), verificare automată GPS a parcurgerii (`>= 75%` din lungimea traseului în coridor `<= 35 m`) cu badge verificat pe recenzii și ascensiuni + migrare Go `1793700000`, progres live pe lock screen + avertisment Airplane Mode + prelungire `+30 min` ETA Check-in către familie, pachet offline 1-tap pe masiv montan (`kDefaultRomanianMassifs`, 32 masive) + auto-download Wi-Fi pentru Favorite, calibrare AR persistentă pentru vârfuri (`PeakFinderSheet`) + export panoramă etichetată.
4. **`I4` (Inteligență, Comunitate & Ecosistem):** Trip Assistant inteligent cu scor multi-criteriu (inclusiv lumină/solar + semnal GSM + stare meteo/condiții) și analiză automată a rutelor desenate în `RoutePlannerScreen`, flyover 3D de 15s (când suportul de teren 3D este activ sau simulare 2.5D fallback), hartă personală Heatmap + Pașaport Carpați (32 masive) + recap video/card 9:16 & 1:1 pentru share, estimare calorii Pandolf/ACSM + export opțional Health Connect / HealthKit + export GPX 1-tap pentru ceasuri Garmin/COROS/Suunto.

**Tech Stack:** Flutter `^3.13.0` (`flutter_riverpod: ^3.3.1` cu `Notifier`/`NotifierProvider` simple acolo unde adăugăm stare nouă, `maplibre: 0.3.7`, `tracelet: ^3.8.8`, `geolocator: ^14.0.0`, `fl_chart: ^1.2.0`, `gpx: ^2.3.0`, `background_downloader: ^9.6.6`, `flutter_local_notifications: ^18.0.0`, `flutter_tts` [nou sub gate `DI-5`], `health` [nou opțional sub gate `DI-15`]), Kotlin (`MountainMotionPlugin.kt`), Swift (`MountainMotionPlugin.swift`), Go PocketBase (`db/migrations/`, `db/hooks/`, `db/routes/`).

**Sursă clean-room analizată (audit static read-only, fără copiere de cod, chei sau resurse):**
- APK: `/Users/grigoreursu/Downloads/AllTrails v26.11.10 (Premium).apk` (`com.alltrails.alltrails`, `versionName 26.11.10`, `versionCode 60556`, SHA-256 `83db46ff3cad727df8189d7d4abebef05149eab4b669c64d7a86050382c8fc34`, 62.202 clase, 4.634 resurse).

---

## 1. Matrice Comparativă: AllTrails `v26.11.10` vs Wanderer (Stare Actuală Verificată)

| Domeniu | Ce are AllTrails `v26.11.10` (evidență REA) | Ce are Wanderer deja (verificat în cod) | Avantaj Wanderer actual | Ce aduce Wave I (depășire clean-room) |
|---|---|---|---|---|
| **Cold-start GPS & puncte false** | `cgf.e`: cere 10 fix-uri inițiale cu `horizontalAccuracy < 8.0 m` (`UNDER_LOCATION_COUNT_RECEIVED_THRESHOLD`) + ordine strictă a timestamp-urilor (`OUT_OF_ORDER`) | `FixPlausibilityGate` (`maxAccuracyM = 50.0`) fără warm-up gate și fără monotonic clock guard explicit pe stream | Pedometru + `StepKalmanFilter` + `afterTierChange` adaptiv | Warm-up gate (`< 12 m` sau min 6 fix-uri / fallback 15s) + blocare timestamp invers + prag minim de mișcare scalat `max(3.0, 0.75 * hAcc)` (`I1-1`) |
| **Altitudine GPS + Barometru** | `KalmanSmoother.getVerticalAccuracy` + `sib` (`ElevationWeightedMovingAverageConfig`) cu ponderare pe recență și acuratețe verticală | `BaroAltitudeFilter` (`tau=10m`, `maxAnchorAccuracyM=10.0`) + `NavigationStatsNotifier` (`kAltitudeNoiseFloorMeters=2.0`, `kBaroHysteresisMeters=3.0`); `NavFix` nu are `verticalAccuracyM` | Fuziune barometru Android/iOS + DEM `DemTileGrid` | Adăugare `verticalAccuracyM` din `geolocator`/`tracelet` + `WeightedGpsAltitudeFilter` (EWMA ponderat) pentru telefoane fără barometru (`I1-2`) |
| **Netezire traseu & Snap pe potecă** | `cgf.b` + `lzt$a.q`: `minLookaheadCount = 3` (`LookaheadActionData`) + `trailVarianceKDTree` local | `DisplaySnapper` / `RouteMapMatcher` + `StepKalmanFilter` (`qWalking=0.2`, `chiSquare2Dof99=9.21`) | Știe viteză din pași vs vehicul (`MountainPowerEngine`) | Filtru dual-path (`rawBreadcrumb` fidel + `displayFix` cu fereastră de 3 puncte + amortizare coridor traseu fără sărituri peste bucle/switchback-uri) (`I1-3`) |
| **Supraveghere GPS & Baterie OS** | `ATWatchdog` (`NoLocation`, `VendorFailed`, `OldLocation > 90s`, `AccuracyExcursion > 150m`, `DuplicateLocation >= 30`), `isPowerSaveMode`, `isIgnoringBatteryOptimization`, notif `22`, max 3 restartări | `MountainMotionPlugin.kt` are `getBatterySnapshot` (nivel + charging), `MountainPowerEngine` are 5 tier-uri | Economisire montană agresivă la staționare | Bridge Kotlin/Swift pentru `isPowerSaveMode` + `isIgnoringBatteryOptimization` + `requestIgnoreBatteryOptimizations`, plus `GpsHealthWatchdog` cu 5 diagnostice și max 3 reporniri automate (`I1-4`) |
| **Post-înregistrare (Uitai oprirea în mașină)** | `CropRecordingActivity` (trim start/end pe cloud/client) | `TourDoneScreen` salvează direct track-ul brut fără trimmer | Salvare 100% offline-first + `TrailEntity` local | `GpsTrackCropper` 100% offline + auto-detecție „Ai mers cu mașina la final?” (`> 20 km/h` ≥ 90s) cu 1 tap de tăiere (`I1-5`) |
| **Contrast soare & Temă** | Contrast ridicat outdoor, butoane clare, culori de stare fără ambiguități | `AppColors` alb/slate; **BUG în `theme.dart:23`**: `error` = `#FEF2F2` (roz pal aproape alb!) | Mod închis curat, `tabularFigures` parțial | `OutdoorTokens` (Light / Dark / Sun Mode contrast maxim), fix `theme.dart:23`, semantici clare verde/chihlimbar/roșu (`I2-1`) |
| **HUD Navigare & Prevenire oprire accidentală** | Stop cu confirmare clară / hold; diagnostic GPS vizibil; max 3 overlay-uri (`map_layer_menu_checkbox_group_toast`) | `nav_button_row.dart:145` (`rec-stop-btn`) oprește la 1 tap; `MapLayersSheet` fără limită/legendă clară | Chip expedition + Salvamont + SOS rapid integrat | **Hold-to-Finish 1.5s** cu inel de progres (`rec-stop-btn`), `GpsDiagnosticsSheet` pe tap chip GPS, limită 3 layere + legendă marcare (`I2-2`, `I2-3`) |
| **Profil altitudine & Preview traseu** | Scrubbing interactiv hartă <-> grafic + bandă suprafață/suprafață drum | `TrailRoutePreviewCard` (`disabled: true`, `enableLineTouch: false`) | `ElevationProfile` are deja suport de touch (`fl_chart`) | Cuplare bidirecțională scrub grafic <-> marker pe hartă + bară proporții suprafață + scrub și în `TrailRoutePreviewCard` (`I2-4`) |
| **Ghidaj vocal offline** | `navigator_audio_alerts_toggle` + `turn_by_turn_*` (online/TTS) | `TrailManeuverSynthesizer` sintetizează deja viraje RO/EN + urcări/vârfuri 100% offline! | Funcționează fără Valhalla server | `VoiceCuePlanner` + `flutter_tts` offline cu ducking peste muzică + anunțare marcaj montan (bandă/triunghi/cruce/punct) și alerte off-trail/solar (`I3-1`) |
| **Recenzii & Ascensiuni verificate** | `MapVerifier` (`>= 75%` la `<= 35 m`) marchează completări „Verified” | `summit_logs` are deja `ascent_verified` + `ascent_seconds` pe summit-uri (`60 m`/`150 m`), dar `comments` (recenzii) nu au dovadă de parcurgere | Anti-fraudă server-side în `summit_log_ascent.go` | `TrailCompletionVerifier` (`>= 75%` în `<= 35 m`) + auto-matching pe traseul parcurs + migrare Go `1793700000` (`gps_verified`, `coverage_ratio`) fără a rupe `ascent_verified` (`I3-2`) |
| **Siguranță pasivă & Offline pe masiv** | Live Share check-in (`+30 min`), notificări persistente, Smart Downloads per parc | `NavLockScreenPresenter`, `NavAlertNotificationService`, `TrailDownloadService`, `kDefaultRomanianMassifs` (32) | Radar GSM Viewshed + Salvamont + BLE SOS unic | Bară progres pe lock screen, sfat „Mod Avion montan”, prelungire `+30 min` Check-in familie, **1-tap download per masiv** + auto-download Wi-Fi Favorite (`I3-3`, `I3-4`) |
| **Peak Finder AR, AI/Trip Planner, Ecosystem** | `OutdoorLens` drag calibrate, `TripAssistant`, `3D Flyover` (`libfilament`), `ActivityMap` + `StampBook`, Health Connect + Garmin | `PeakFinderSheet` (`_manualOffsetDeg` efemer, se pierde la închidere), `terrain_3d.dart` (`kTerrain3dSupported = false`), `RoutePlannerScreen`, `MeScreen` (`MassifGrid`) | `RidgeSunsetCalculator` + acces tren + ape/izvoare reale | Calibrare persistentă pe sesiune/dispozitiv + export panoramă (`I3-5`); Trip Assistant scorat cu lumină/GSM (`I4-1`); Flyover 15s (`I4-2`); Heatmap + Pașaport Carpați + Recap 9:16 (`I4-3`); Calorii Pandolf + Health + GPX ceas (`I4-4`) |

---

## 2. Defecte & Gap-uri Critice Descoperite în Codebase (Verificate Direct)

1. **`app/lib/theme/theme.dart:23` (`colorScheme.error`)**: `error` este setat la `const Color(0xFFFEF2F2)` (roz aproape alb, intenționat probabil pentru container light, cu `onError` maro închis `#4C1111`). Efect direct observat: orice widget care randează text pe `colorScheme.error` (ex. `app/lib/components/navigation/peak_finder_sheet.dart:162, 169`) devine aproape invizibil pe fundal alb. **Rezolvat în `I2-1`.**
2. **`app/lib/components/navigation/nav_button_row.dart:133-161` (`rec-stop-btn`)**: în timpul înregistrării, un singur tap apelează imediat `onConfirmExit`. În buzunar sau cu mănuși ude pe ploaie, se oprește tura accidental. **Rezolvat în `I2-3` (Hold 1.5s + fallback accesibilitate/tap lung).**
3. **`app/lib/util/navigation/nav_fix.dart:4-66` & `fix_plausibility_gate.dart:3-97`**: `NavFix` nu captează `verticalAccuracyM`, iar `FixPlausibilityGate` nu are faza inițială de stabilizare (cold-start warm-up) nici respingerea timestamps non-monotone sau sub pragul `max(3.0, 0.75 * hAcc)`. **Rezolvat în `I1-1` & `I1-2`.**
4. **`app/lib/components/trail/page/trail_route_preview_card.dart:59-70, 100-108`**: atât mini-harta cât și graficul de altitudine sunt complet dezactivate (`disabled: true`, `enableLineTouch: false`), pierzând contextul vizual rapid pentru utilizator. **Rezolvat în `I2-4`.**
5. **`app/lib/components/navigation/peak_finder_sheet.dart:38, 154-180`**: offset-ul de compas `_manualOffsetDeg = 0.0` introdus prin drag orizontal dispare la închiderea sheet-ului, obligând recalibrarea manuală la fiecare vârf. **Rezolvat în `I3-5`.**
6. **`app/lib/util/map/terrain_3d.dart:6-19`**: `const bool kTerrain3dSupported = false;` blochează modul 3D chiar și pentru flyover; va fi gestionat explicit în **`I4-2`** cu capabilitate de runtime / fallback camera 2.5D (`pitch: 60°` + `hillshade-exaggeration: 0.8`) conform `DI-13`.

---

## 3. Ordine de Execuție & Strategia de Paralelism

Ordinea recomandată a sub-valurilor este strict secvențială la nivel de val:

```text
[I1: Motor GPS, Barometru, Watchdog & Crop]
        │  (furnizează NavFix.verticalAccuracyM, WeightedGpsAltitudeFilter,
        │   Dual-path smoother, WatchdogState, GpsTrackCropper)
        ▼
[I2: Design Outdoor, HUD, Siguranță Butoane & Profile Interactive]
        │  (fixează theme.dart:23, adaugă OutdoorTokens, Hold-to-Finish,
        │   GpsDiagnosticsSheet, Sticky CTA, Profil bidirecțional)
        ▼
[I3: Ghidaj Vocal Offline, Completări Verificate, Masiv Packs & AR]
        │  (adaugă VoiceCuePlanner/TTS, TrailCompletionVerifier + migrare Go,
        │   Lock screen progress + +30m check-in, MassifOfflinePack, AR persist)
        ▼
[I4: Trip Assistant, 3D Flyover, Heatmap & Health/Watch Ecosystem]
           (consumă completările verificate, preferințele smart, profilul interactiv
            și modelele de traseu pentru planificare, flyover, pașaport & watch GPX)
```

În interiorul fiecărui sub-val, **Step 0 (ARB & contracte partajate)** rulează primul pe un singur fir, apoi task-urile cu fișiere disjuncte rulează în paralel (max 3 agenți simultan). Task-urile care ating `navigation_screen.dart`, `trail_panel.dart`, `tour_done_screen.dart` sau `router_provider.dart` sunt serializate explicit în tabelele de ownership de mai jos.

---

## 4. Task Triage Table (19 Task-uri)

| Task ID | Sub-val | Titlu | Complexitate | Tier Model | Risc | Dependențe | Estimare |
|---|---|---|---|---|---|---|---|
| `I1-1` | I1 | Cold-start Warm-up Gate & Accuracy-scaled Breadcrumb Filter | M | std | Scăzut | `Step 0 (I1)` | 2–3h |
| `I1-2` | I1 | `verticalAccuracyM` & `WeightedGpsAltitudeFilter` (EWMA) | M | std | Mediu | `Step 0 (I1)` | 3h |
| `I1-3` | I1 | Dual-path Lookahead Smoother (3 pct) & Corridor Snapper | L | high | Mediu | `I1-1`, `I1-2` | 4–5h |
| `I1-4` | I1 | `MountainMotionPlugin` Battery Bridge & `GpsHealthWatchdog` | L | high | Mediu | `Step 0 (I1)`, `I1-1` | 4–5h |
| `I1-5` | I1 | `GpsTrackCropper` Offline & Auto-detecție sfârșit în vehicul | M | std | Scăzut | `I1-1`, `I1-3` | 3h |
| `I2-1` | I2 | `OutdoorTokens`, Sun Mode & Fix `theme.dart:23` `colorScheme.error` | M | std | Scăzut | `Step 0 (I2)` | 2–3h |
| `I2-2` | I2 | Trail Detail Sticky Bottom CTA & Card „Astăzi pe traseu” | M | std | Scăzut | `I2-1` | 2–3h |
| `I2-3` | I2 | HUD Hold-to-Finish (1.5s), `GpsDiagnosticsSheet` & Max 3 Layere | L | std | Mediu | `I1-4`, `I2-1` | 4h |
| `I2-4` | I2 | `ElevationProfile` Bidirecțional <-> Hartă & `SurfaceBreakdownBar` | M | std | Mediu | `I2-1`, `I2-2` | 3–4h |
| `I2-5` | I2 | Explore Dismissible Active Filter Chips & Live Hit Count | S | fast | Scăzut | `I2-1` | 1.5–2h |
| `I3-1` | I3 | Offline Voice Coach (`VoiceCuePlanner` + `flutter_tts` + Ducking) | L | high | Mediu | `I2-3`, `DI-5` | 4–5h |
| `I3-2` | I3 | `TrailCompletionVerifier` (75%/35m), Auto-Matcher & Go Migration `1793700000` | XL | high | Ridicat | `I1-5`, `Step 0 (I3)` | 5–6h |
| `I3-3` | I3 | Lock-screen Progress Bar, Airplane Mode Tip & Live Check-in `+30 min` | M | std | Mediu | `I1-4`, `I2-3` | 3–4h |
| `I3-4` | I3 | `MassifOfflinePackService` (1-tap per masiv) & Auto-Download Wi-Fi Favorite | L | std | Mediu | `Step 0 (I3)`, `I2-2` | 4h |
| `I3-5` | I3 | AR `PeakFinderSheet` Calibrare Persistentă & Export Panoramă | M | std | Scăzut | `I2-1` (`error` fix) | 2–3h |
| `I4-1` | I4 | `TripAssistantScorer` (`/trip-assistant`) & `RouteIntelligenceAnalyzer` | L | high | Scăzut | `Step 0 (I4)`, `I2-5` | 4–5h |
| `I4-2` | I4 | `TrailFlyoverController` 15s 3D/2.5D Sincronizat cu Profilul | M | std | Mediu | `I2-4`, `DI-13` | 3–4h |
| `I4-3` | I4 | Personal `ActivityHeatmapScreen`, Pașaport Carpați (32) & Recap 9:16/1:1 | L | std | Scăzut | `I3-2`, `I3-4` | 4–5h |
| `I4-4` | I4 | `CalorieEstimator` Pandolf/ACSM, Health Sync & Export GPX Ceas (Garmin/COROS) | M | std | Mediu | `I1-2`, `I3-2`, `DI-15` | 3–4h |

---

## 5. Ownership Tables (Disjunct per Sub-Val)

### Sub-Val I1 (Motor GPS & Crop)
- **Step 0 (unic înainte de I1):** `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`, `app/lib/util/navigation/smart_outdoor_prefs_store.dart` *(nou — stil `StrideStore`)*.
- **`I1-1`:** `app/lib/util/navigation/fix_plausibility_gate.dart`, `app/lib/util/navigation/cold_start_warmup_gate.dart` *(nou)*, `app/lib/util/navigation/nav_fix.dart` (secțiunea `NavFix`), `app/test/util/navigation/fix_plausibility_gate_test.dart` *(extins/nou)*.
- **`I1-2`:** `app/lib/util/navigation/weighted_gps_altitude_filter.dart` *(nou)*, `app/lib/util/navigation/baro_altitude_filter.dart`, `app/lib/services/tracelet_position_source.dart`, `app/lib/provider/navigation_stats_provider.dart` (doar ingest altitudine + `verticalAccuracyM`), `app/test/util/navigation/weighted_gps_altitude_filter_test.dart` *(nou)*.
- **`I1-3`:** `app/lib/util/navigation/lookahead_trail_smoother.dart` *(nou)*, `app/lib/util/navigation/nav_fix_pipeline.dart` (integrare lookahead + coridor), `app/lib/services/navigation/nav_track_progress_controller.dart` (`DisplaySnapper`), `app/test/util/navigation/lookahead_trail_smoother_test.dart` *(nou)*.
- **`I1-4`:** `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt`, `app/ios/Runner/MountainMotionPlugin.swift`, `app/lib/services/power/mountain_motion_channel.dart`, `app/lib/util/navigation/gps_health_watchdog.dart` *(nou)*, `app/lib/services/nav_alert_notification_service.dart` (ID alertă watchdog `47`), `app/lib/routes/navigation_screen.dart` *(slot I1 secvențial la final I1)*, `app/test/util/navigation/gps_health_watchdog_test.dart` *(nou)*.
- **`I1-5`:** `app/lib/util/gpx/gps_track_cropper.dart` *(nou)*, `app/lib/components/trail/track_crop_sheet.dart` *(nou)*, `app/lib/routes/tour_done_screen.dart` *(slot I1)*, `app/test/util/gpx/gps_track_cropper_test.dart` *(nou)*.

### Sub-Val I2 (Design Outdoor & HUD)
- **Step 0 (unic înainte de I2):** `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`.
- **`I2-1`:** `app/lib/theme/outdoor_tokens.dart` *(nou)*, `app/lib/theme/colors.dart`, `app/lib/theme/theme.dart` (fix `:23` `colorScheme.error` + `OutdoorThemeExtension`), `app/lib/routes/settings_appearance_screen.dart` (toggle Sun Mode).
- **`I2-2`:** `app/lib/components/trail/page/trail_today_strip.dart` *(nou)*, `app/lib/components/trail/page/trail_sticky_cta_bar.dart` *(nou)*, `app/lib/components/trail/trail_panel.dart`, `app/lib/routes/trail_detail_screen.dart`.
- **`I2-3`:** `app/lib/components/navigation/hold_to_finish_button.dart` *(nou)*, `app/lib/components/navigation/nav_button_row.dart`, `app/lib/components/navigation/gps_diagnostics_sheet.dart` *(nou)*, `app/lib/components/navigation/nav_status_strip.dart`, `app/lib/components/map/map_layers_sheet.dart` (limită 3 layere + legendă), `app/lib/util/map/raster_layer_composer.dart`.
- **`I2-4`:** `app/lib/components/trail/elevation_profile.dart`, `app/lib/components/trail/surface_breakdown_bar.dart` *(nou)*, `app/lib/components/trail/page/trail_route_preview_card.dart`, `app/lib/routes/trail_detail_map_screen.dart`, `app/lib/components/navigation/nav_elevation_panel.dart`.
- **`I2-5`:** `app/lib/components/map/explore_quick_chips.dart`, `app/lib/components/trail/trail_quick_filter_bar.dart`, `app/lib/routes/trail_filter_screen.dart`, `app/lib/routes/map_screen.dart`.

### Sub-Val I3 (Funcții Smart de Teren)
- **Step 0 (unic înainte de I3):** `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`, `app/pubspec.yaml` (`flutter_tts` conform `DI-5`), `app/android/app/src/main/AndroidManifest.xml` (TTS query intent dacă e necesar pe Android 11+).
- **`I3-1`:** `app/lib/util/navigation/voice_cue_planner.dart` *(nou)*, `app/lib/services/navigation/offline_voice_coach.dart` *(nou)*, `app/lib/util/navigation/trail_maneuver_synthesizer.dart` (expunere marcaj + helper enunț), `app/lib/routes/navigation_screen.dart` *(slot I3-1)*, `app/lib/routes/settings_notifications_screen.dart`.
- **`I3-2`:** `app/lib/util/route/trail_completion_verifier.dart` *(nou)*, `app/lib/util/route/trail_auto_matcher.dart` *(nou)*, `app/lib/models/comment.dart`, `app/lib/models/summit_log.dart`, `app/lib/components/trail/comment_card.dart`, `app/lib/components/trail/summit_log_card.dart`, `app/lib/components/trail/page/review_composer_sheet.dart`, `app/lib/routes/tour_done_screen.dart` *(slot I3-2)*, `db/migrations/1793700000_verified_ascents_and_reviews.go` *(nou)*, `db/hooks/trail_reviews.go`, `db/hooks/summit_log_ascent.go`.
- **`I3-3`:** `app/lib/services/navigation/nav_lock_screen_presenter.dart`, `app/lib/components/navigation/airplane_battery_tip_banner.dart` *(nou)*, `app/lib/services/navigation/nav_live_sync_controller.dart`, `app/lib/components/navigation/group_sheet.dart`, `db/routes/trail_live_watch.go`.
- **`I3-4`:** `app/lib/services/massif_offline_pack_service.dart` *(nou)*, `app/lib/services/trail_download_service.dart`, `app/lib/routes/settings_offline_regions_screen.dart`, `app/lib/components/trail/page/trail_getting_there_card.dart` (buton „Descarcă masivul” + stocare), `app/lib/routes/saved_screen.dart` (toggle auto-download Wi-Fi Favorite).
- **`I3-5`:** `app/lib/components/navigation/peak_finder_sheet.dart`, `app/lib/util/navigation/peak_finder_engine.dart` (helper etichetare export/snapshot).

### Sub-Val I4 (Inteligență, Comunitate & Ecosistem)
- **Step 0 (unic înainte de I4):** `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`, `app/lib/provider/router_provider.dart` (rute noi `/trip-assistant`, `/me/heatmap`), `app/pubspec.yaml` (`health` opțional sub `DI-15`).
- **`I4-1`:** `app/lib/util/route/trip_assistant_scorer.dart` *(nou)*, `app/lib/routes/trip_assistant_screen.dart` *(nou)*, `app/lib/util/route/route_intelligence_analyzer.dart` *(nou)*, `app/lib/routes/route_planner_screen.dart`, `app/lib/components/map/explore_quick_chips.dart` *(chip intrare „Găsește-mi traseul”)*.
- **`I4-2`:** `app/lib/util/map/trail_flyover_controller.dart` *(nou)*, `app/lib/util/map/terrain_3d.dart` (`flyoverStep`), `app/lib/routes/trail_detail_map_screen.dart` *(slot I4-2)*.
- **`I4-3`:** `app/lib/services/journal/activity_heatmap_aggregator.dart` *(nou)*, `app/lib/routes/activity_heatmap_screen.dart` *(nou)*, `app/lib/components/me/carpathian_passport_sheet.dart` *(nou)*, `app/lib/components/trail/hike_recap_card.dart` *(nou)*, `app/lib/routes/me_screen.dart`, `app/lib/routes/tour_done_screen.dart` *(slot I4-3)*.
- **`I4-4`:** `app/lib/util/health/calorie_estimator.dart` *(nou)*, `app/lib/services/health/health_sync_service.dart` *(nou)*, `app/lib/util/gpx/watch_gpx_exporter.dart` *(nou)*, `app/lib/routes/connected_devices_screen.dart`, `app/lib/routes/tour_done_screen.dart` *(slot I4-4)*, `app/lib/components/trail/trail_panel.dart` *(buton „Trimite pe ceas” în zona de acțiuni)*.

---

## 6. Sumar Decizii Owner (`DI-1..DI-16`) & Contracte (`CI-1..CI-12`)

Toate detaliile, justificările, structurile Dart/Kotlin/Swift/Go și alternativele sunt documentate în [`00-contracts-and-decisions.md`](./2026-11-24-wave-i/00-contracts-and-decisions.md):
- **Decizii critice cu impact cross-module (default-uri boldate):**
  - `DI-1`: Warm-up cold-start relaxat montan (`6 fix-uri < 12 m` sau fallback `15s`, nu rigid `< 8 m` / `10` ca AllTrails urban).
  - `DI-3`: Smoother dual-path separat strict (`rawBreadcrumb` fidel + `displayFix` cu lookahead de `3` puncte).
  - `DI-5`: Adăugare `flutter_tts` pentru ghidaj vocal offline + toggle Opt-in (implicit `false` în setări).
  - `DI-7`: Prag unificat `TrailCompletionVerifier` (`>= 75%` din traseu la `<= 35 m`) separat de `ascent_verified` (`150m` start + `60m` summit) pentru compatibilitate Go.
  - `DI-13`: Flyover 15s cu fallback automat 2.5D (`pitch 60°` + hillshade) cât timp `kTerrain3dSupported == false`.
  - `DI-15`: `health` plugin amânat/opțional în spate de flag (`ConnectedDevicesScreen`), activat doar după validare manifest Android 14 Health Connect.

---

## 7. Reguli Obligatorii de Execuție

1. **ARB-urile se editează exclusiv în Step 0** al fiecărui sub-val (`app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb`), urmat de `flutter gen-l10n` înainte ca agenții de UI/logică să pornească.
2. **Stare Riverpod:** orice provider NOU se scrie ca `Notifier` / `NotifierProvider` / `Provider` simplu (evită `StateProvider` eliminat în Riverpod 3 și evită `@riverpod` cu generare cod decât dacă extinzi un `@riverpod` existent precum `NavigationStatsNotifier`).
3. **Copy în română simplu și uman** (stil Wave D): „Ai intrat în mașină? Tăiem ultima porțiune?” în loc de „S-a detectat anomalie cinematică”. Zero diacritice omise în `app_ro.arb`.
4. **Persistență locală fără `object_box` schema churn:** preferințele noi (`Sun Mode`, `voice_coach_enabled`, `voice_cooldown_s`, `peak_finder_offset_deg`, `wifi_auto_download_saved`) merg în `SmartOutdoorPrefsStore` (JSON atomic tmp+rename în pattern-ul `StrideStore` din `app/lib/util/navigation/nav_fix_pipeline.dart:354-403`).
5. **Hard Boundaries:** nu se modifică `app/lib/services/sos/**` sau `app/lib/services/ble/**` (doar citire read-only pentru contracte); nu se rulează `pod install`; fără `git commit`/`push`/`deploy`.
6. **TDD obligatoriu:** fiecare task scrie testele unitare/widget/Go ÎNAINTE de implementare și le rulează după.

---

## 8. Progress Taskbar & Sub-Documente

```text
Wave I Progress:
[ ] I1 GPS & Crop     [░░░░░] (I1-1 .. I1-5) -> ./2026-11-24-wave-i/i1-gps-reliability-and-crop.md
[ ] I2 Outdoor Design [░░░░░] (I2-1 .. I2-5) -> ./2026-11-24-wave-i/i2-outdoor-design-and-hud.md
[ ] I3 Smart Field    [░░░░░] (I3-1 .. I3-5) -> ./2026-11-24-wave-i/i3-smart-field-features.md
[ ] I4 Intelligence   [░░░░]  (I4-1 .. I4-4) -> ./2026-11-24-wave-i/i4-intelligence-community-ecosystem.md
```

### Navigare directă
- [00. Contracte, Decizii Owner & Inventar ARB](./2026-11-24-wave-i/00-contracts-and-decisions.md)
- [Sub-Val I1: Motor GPS, Barometru EWMA, Watchdog & Offline Crop](./2026-11-24-wave-i/i1-gps-reliability-and-crop.md)
- [Sub-Val I2: Design Outdoor, Fix Error Color, HUD & Profile Interactive](./2026-11-24-wave-i/i2-outdoor-design-and-hud.md)
- [Sub-Val I3: Voice Coach Offline, Verificare 75%/35m, Masive Offline & AR](./2026-11-24-wave-i/i3-smart-field-features.md)
- [Sub-Val I4: Trip Assistant, 3D Flyover, Heatmap & Health/Watch GPX](./2026-11-24-wave-i/i4-intelligence-community-ecosystem.md)
