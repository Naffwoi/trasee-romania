# Sub-Val K4 — Planned Trips + Grup Live 1-Tap, Comparație Sezon YTD & Auto-Update Offline

> **Precondiții:** Sub-Valurile `K1`, `K2`, `K3` trecute + [`00-contracts-and-decisions.md`](./00-contracts-and-decisions.md) (`DK-11..DK-13`, `CK-10..CK-12`). Rulează **Step 0 (K4)** pe un singur fir. Apoi **Batch A** (`K4-1`, `K4-3`, `K4-4`) rulează în paralel pe fișiere complet disjuncte, urmat de **Batch B** (`K4-2` UI `PlannedTripsScreen`).

---

## Step 0 (K4) — ARB Lot K4 + Rută `/trips` (Secvențial, Primul)

**Fișiere deținute:**
- `app/lib/i18n/app_en.arb`
- `app/lib/i18n/app_ro.arb`
- `app/lib/provider/router_provider.dart` *(înregistrare `/trips`)*
- `app/lib/routes/planned_trips_screen.dart` *(schelet compilabil, completat în `K4-2`)*

**Specificație Step 0:**
1. Adaugă cele **22 de chei ARB** din **Lot Step 0 — Sub-Val K4** (`plannedTripTitle` .. `offlineAutoUpdateLastChecked`) în `app/lib/i18n/app_en.arb` și `app/lib/i18n/app_ro.arb` (placeholders: `dates: String`, `code: String`, `count: int`, `date: String`, `days: int`, `when: String`).
2. Creează scheletul compilabil `PlannedTripsScreen` și înregistrează `GoRoute(path: '/trips', ...)` în `app/lib/provider/router_provider.dart`.
3. Rulează:
   ```bash
   cd app && flutter gen-l10n && flutter analyze lib/provider/router_provider.dart lib/routes/planned_trips_screen.dart
   ```

---

## Task `K4-1`: Backend `planned_trips.go` & `PlannedTripsRepository` Offline-First

**Scop:** În `db/routes/trail_live_groups.go` avem grupuri live ad-hoc cu TTL de 12h. Utilizatorii au nevoie să planifice o ieșire de weekend cu prietenii din timp (`planned_trips`), să trimită un cod unic de invitație și, în dimineața plecării, să pornească grupul live (`POST /trips/{id}/activate-group`) din 1 tap pentru toți participanții.

**Fișiere deținute (Batch A — paralel cu `K4-3`, `K4-4`):**
- `db/routes/planned_trips.go` *(nou)*
- `db/routes/planned_trips_test.go` *(nou)*
- `db/routes/trail_live_public.go` *(slot K4: înregistrare `GET/POST/DELETE /trips`, `POST /trips/{id}/join`, `POST /trips/{id}/activate-group` pe `/live/...` și `/api/v1/live/...`)*
- `app/lib/models/planned_trip.dart` *(nou)*
- `app/lib/services/planned_trips_repository.dart` *(nou)*
- `app/test/services/planned_trips_repository_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. În `db/routes/planned_trips_test.go`:
   - `POST /trips` creează trip cu `invite_code` unic și adaugă automat owner-ul în `planned_trip_members`.
   - `POST /trips/{id}/join` este idempotent pe `(trip_id, actor_key)`.
   - `POST /trips/{id}/activate-group` creează un grup live valid compatibil `trail_live_groups.go` (`live_group_code` nenul), iar un non-membru primește `403`.
   - `DELETE /trips/{id}` permite ștergerea exclusiv owner-ului (`403` pentru alți actori).
2. În `app/test/services/planned_trips_repository_test.dart`:
   - Cache atomic local (`planned_trips_cache.json`) returnează trip-urile salvate offline, separând corect `upcoming` vs `past`.

### Pași exacți de implementare
1. Implementează `db/routes/planned_trips.go` (`CK-10`) refolosind sanitizarea `strictTextPolicy` și `wrapPublicLiveRoute` din `trail_live.go`/`trail_live_public.go`.
2. Creează `PlannedTrip`, `PlannedTripMember` (`app/lib/models/planned_trip.dart`) și `PlannedTripsRepository` (`app/lib/services/planned_trips_repository.dart`) cu Riverpod 3 `Provider` / `NotifierProvider` (zero `StateProvider`).
3. Rulează:
   ```bash
   cd db && go test ./routes -run TestPlannedTrips
   cd ../app && flutter test test/services/planned_trips_repository_test.dart
   ```

---

## Task `K4-3`: `SeasonComparisonCalculator` (Year-to-Date) & `JournalSeasonComparisonCard`

**Scop:** `JournalScreen` (`app/lib/routes/journal_screen.dart:131-152`) afișează doar totalul anual per an (`kmByYear`). Aducem comparația inteligentă din Slopes (`SeasonComparisonItem` + `RodeWithDaysItem`): comparația corectă **Year-to-Date (`Până la <data de azi>`)** între sezonul curent și sezonul precedent, cel mai lung șir (`longestStreakDays`), zile de iarnă și buton direct spre comparația a două ture (`/journal/compare`).

**Fișiere deținute (Batch A — paralel cu `K4-1`, `K4-4`):**
- `app/lib/util/journal/season_comparison_calculator.dart` *(nou)*
- `app/lib/components/journal/journal_season_comparison_card.dart` *(nou — reutilizează `TugOfWarStatBar` din `K3-3`)*
- `app/lib/routes/journal_screen.dart` *(slot K4-3)*
- `app/test/util/journal/season_comparison_calculator_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. În `season_comparison_calculator_test.dart`:
   - `referenceDate = 2026-02-15`, ture în `2026-01` (`40 km`), `2025-01` (`30 km`) și `2025-08` (`200 km`): în modul `yearToDate`, `2026` (`40 km`) conduce `2025 YTD` (`30 km`), în timp ce în `fullSeason`, `2025` are `230 km`!
   - `longestStreakDays`: 4 zile consecutive de ture (ex. 10..13 Ian) -> `4`; o pauză de o zi resetează șirul.
   - `winterDays`: numără distinct zilele unice din decembrie–martie.
2. Widget test în `JournalScreen` confirmă randarea cardului `seasonCompareTitle` și navigarea spre `/journal/compare`.

### Pași exacți de implementare
1. Implementează `SeasonComparisonCalculator` (`CK-11`).
2. Creează `JournalSeasonComparisonCard` folosind `TugOfWarStatBar` (`K3-3`) + comutator `YTD` vs `Tot sezonul` + buton `compareOpenButton`.
3. Montează cardul în `app/lib/routes/journal_screen.dart` între `_KmByYearCard` și `_PeaksCard`, și rulează:
   ```bash
   cd app && flutter test test/util/journal/season_comparison_calculator_test.dart test/routes/journal_screen_test.dart
   ```

---

## Task `K4-4`: `OfflineAutoUpdateCoordinator` (Wi-Fi Only / Celular / Manual)

**Scop:** Avem deja `syncMassifDelta` și `updateAllOutdatedRegions` (`J4-3`), dar utilizatorul trebuie să apese manual butonul din `SettingsOfflineRegionsScreen`. Adăugăm politica de actualizare automată configurabilă (`wifiOnly`, `wifiAndCellular`, `manual`, cu throttle `>= 24 h`), exact ca `OfflineMapsSettingsFragment` din Slopes.

**Fișiere deținute (Batch A — paralel cu `K4-1`, `K4-3`):**
- `app/lib/services/offline_auto_update_coordinator.dart` *(nou)*
- `app/lib/routes/settings_offline_regions_screen.dart` *(slot K4-4: card/selector `offlineAutoUpdateTitle` + `offlineAutoUpdateLastChecked`)*
- `app/test/services/offline_auto_update_coordinator_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. `wifiOnly` pe rețea celulară (`isWifi == false`) -> **NU** rulează update-ul; pe Wi-Fi (`isWifi == true`) și `> 24 h` de la `offlineLastAutoUpdateAtMs` -> apelează `syncOutdated` și actualizează `offlineLastAutoUpdateAtMs`.
2. Throttle `< 24 h` -> sare verificarea fără cereri inutile.
3. `manual` -> nu declanșează niciodată automat.

### Pași exacți de implementare
1. Implementează `OfflineAutoUpdateCoordinator` (`CK-12`) cu clock și connectivity checks injectabile pentru teste deterministe.
2. Adaugă selectorul `offlineAutoUpdateTitle` în `app/lib/routes/settings_offline_regions_screen.dart` (fără a afecta cardul `offlineProfileTitle` și butonul batch din `J4-3`).
3. Rulează:
   ```bash
   cd app && flutter test test/services/offline_auto_update_coordinator_test.dart test/services/massif_delta_sync_test.dart
   ```

---

## Task `K4-2` (Batch B — Secvențial după `K4-1`): `PlannedTripsScreen`

**Fișiere deținute:**
- `app/lib/routes/planned_trips_screen.dart` *(completare peste scheletul din Step 0)*
- `app/test/routes/planned_trips_screen_test.dart` *(nou)*
- `docs/superpowers/plans/2026-11-26-wave-k-slopes-winter-telemetry-upgrade.md` *(bifare `[x]` Progress Taskbar după trecerea tuturor porților)*

### Specificație
1. Construiește `PlannedTripsScreen`:
   - Secțiuni `plannedTripUpcomingSection` și `plannedTripPastSection` (+ empty state `plannedTripEmptyState`).
   - Dialog/sheet creare ieșire (`title`, `startDate..endDate`, `ActivitySportMode`, masiv/traseu opțional).
   - Card per trip cu `plannedTripCompanionsLabel(count)`, buton `plannedTripInviteShareAction` (`SharePlus`), și buton `plannedTripActivateLiveGroup` care apelează `activateGroup(trip.id)` afișând `plannedTripGroupActiveToast(code)`.
2. Scrie widget tests în `app/test/routes/planned_trips_screen_test.dart` (creare, share invite, activare grup live, empty state, offline fallback) și rulează:
   ```bash
   cd app && flutter test test/routes/planned_trips_screen_test.dart
   ```

---

## Verificare Finală Sub-Val K4 & Regresie Completă Wave K

```bash
cd db && go test ./...
cd ../app
flutter analyze lib/
flutter test test/util/navigation/smart_outdoor_prefs_store_test.dart test/util/gpx/activity_segment_classifier_test.dart test/util/gpx/track_timeline_editor_test.dart test/components/navigation/ski_touring_stats_strip_test.dart test/util/navigation/drive_away_reminder_detector_test.dart test/services/surface_verdict_repository_test.dart test/util/weather/day_period_weather_aggregator_test.dart test/util/navigation/route_avalanche_exposure_analyzer_test.dart test/components/trail/trail_how_it_rides_card_test.dart test/util/map/track_replay_engine_test.dart test/components/map/track_replay_player_sheet_test.dart test/util/journal/activity_compare_engine_test.dart test/components/trail/winter_hike_recap_card_test.dart test/services/planned_trips_repository_test.dart test/util/journal/season_comparison_calculator_test.dart test/services/offline_auto_update_coordinator_test.dart test/routes/planned_trips_screen_test.dart
# Verificare obligatorie non-regresie SOS/BLE:
flutter test test/services/sos/ test/components/navigation/sos_dialog_no_location_test.dart test/components/navigation/my_sos_active_info_test.dart test/services/trail_live_service_sos_notify_test.dart
cd ../web && npx vitest run src/routes/api/v1/valhalla/
```
