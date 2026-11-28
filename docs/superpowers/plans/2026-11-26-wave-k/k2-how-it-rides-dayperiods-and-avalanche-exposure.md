# Sub-Val K2 — Verdict Zăpadă „Cum se parcurge”, Ferestre Meteo & Expunere Pante Avalanșă

> **Precondiții:** Sub-Val `K1` trecut + [`00-contracts-and-decisions.md`](./00-contracts-and-decisions.md) (`DK-5..DK-7`, `DK-14`, `CK-5..CK-7`). Rulează **Step 0 (K2)** pe un singur fir (ARB + migrare Go unică `1793900000`). Apoi **Batch A** (`K2-1`, `K2-2`, `K2-4 core`) rulează în paralel, urmat de **Batch B** (`K2-3` integrare `TrailPanel`, `TourDoneScreen`, `RoutePlannerScreen`).

---

## Step 0 (K2) — ARB Lot K2 + Migrare Go `1793900000` (Secvențial, Primul)

**Fișiere deținute:**
- `app/lib/i18n/app_en.arb`
- `app/lib/i18n/app_ro.arb`
- `db/migrations/1793900000_snow_firmness_and_trips.go` *(nou — după `1793800000_trail_highlights_and_trailview.go`)*
- `db/migrations/1793900000_snow_firmness_and_trips_test.go` *(nou)*

**Specificație Step 0:**
1. Adaugă cele **22 de chei ARB** din **Lot Step 0 — Sub-Val K2** (`rideVerdictTitle` .. `avalancheExposureOfflineHint`) în `app/lib/i18n/app_en.arb` și `app/lib/i18n/app_ro.arb`.
2. Creează migrarea `1793900000_snow_firmness_and_trips.go` definind exact cele 3 colecții noi (`CJ/CK-5`):
   - `trail_surface_votes` (index unic pe `trail_id, actor_key, voted_day`);
   - `planned_trips` (index unic pe `invite_code`, index pe `owner_actor`);
   - `planned_trip_members` (index unic pe `trip_id, actor_key`).
   - Fără `FileField` cu `image/svg+xml`; include `Down()` complet în ordine inversă.
3. Rulează:
   ```bash
   cd app && flutter gen-l10n
   cd ../db && go test ./migrations/...
   ```

---

## Task `K2-1`: Backend `trail_surface_verdict.go` & `SurfaceVerdictRepository` Offline-First

**Scop:** În `db/services/env/mountain_weather.go:44-48` calculăm deja `FreezingOnTrail`, `SnowDepthCm`, `Rain3dMm` și `RidgeWindSeverity`, iar `TrailTodayStrip` agregă rapoarte generale din ultimele 14 zile. În Slopes, riderul vede instant un verdict sintetic **`How it Rides`** (`Powder / Packed / Granular / Icy / Wet`) fuzionat din voturi comunitare + vreme. Aducem exact acest sistem adaptat Carpaților (inclusiv avertisment colțari & gheață).

**Fișiere deținute (Batch A — paralel cu `K2-2`, `K2-4 core`):**
- `db/routes/trail_surface_verdict.go` *(nou)*
- `db/routes/trail_surface_verdict_test.go` *(nou)*
- `db/routes/trail_live_public.go` *(slot K2: înregistrare `GET/POST /trail/{id}/ride-verdict` pe `/live/...` și `/api/v1/live/...`)*
- `app/lib/models/surface_verdict.dart` *(nou)*
- `app/lib/services/surface_verdict_repository.dart` *(nou)*
- `app/test/services/surface_verdict_repository_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. În `db/routes/trail_surface_verdict_test.go`:
   - **Decay temporal `72 h` & vot unic/zi:** un vot de acum `2 h` (`icy`) are greutate net mai mare decât `2` voturi vechi de `68 h` (`powder`); al doilea vot din aceeași zi (`voted_day`) de la același `actor_key` face upsert curat (nu dublează contorul!).
   - **Fuziune meteo (`DK-14`):** fără voturi comunitare suficiente (`< 2`), când `FreezingOnTrail == true && Rain3dMm >= 5`, verdictul meteo sintetizează `icy` și `cramponsRecommended == true`!
2. În `app/test/services/surface_verdict_repository_test.dart`:
   - Cache atomic offline (`surface_verdict_cache/<trailId>.json`) + enqueue vot în coadă atomică dedicată (`surface_verdict_outbox.json`) când rețeaua lipsește, cu `flushPending()`.

### Pași exacți de implementare
1. Implementează `db/routes/trail_surface_verdict.go` conform `CK-5` (`wrapPublicLiveRoute`, `rateLimiters().Votes`).
2. Creează `app/lib/models/surface_verdict.dart` (`SurfaceFirmness`, `TrailRideVerdict`) și `app/lib/services/surface_verdict_repository.dart` (Riverpod 3 `Provider` — zero `StateProvider`; nu atinge `live_outbox.dart`).
3. Rulează:
   ```bash
   cd db && go test ./routes -run TestTrailSurfaceVerdict
   cd ../app && flutter test test/services/surface_verdict_repository_test.dart
   ```

---

## Task `K2-2`: `DayPeriodWeatherAggregator` & `TrailDayPeriodsCard`

**Scop:** Drumețul/schiorul are nevoie să vadă evoluția critică din 4 blocuri zilnice (`Noapte 16–06`, `Dimineață 06–10`, `Prânz 10–13`, `După-amiază 13–16`) pentru a decide plecarea devreme sau evitarea crustei înghețate / rafalelor de vânt pe creastă.

**Fișiere deținute (Batch A — paralel cu `K2-1`, `K2-4 core`):**
- `app/lib/util/weather/day_period_weather_aggregator.dart` *(nou)*
- `app/lib/components/trail/trail_day_periods_card.dart` *(nou)*
- `app/test/util/weather/day_period_weather_aggregator_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. Agregă corect 24 de sloturi orare (`tempC`, `windGustKmh`, `precipMm`, `precipProbPct`) în exact 4 `DayPeriodWeatherSummary`.
2. Dacă noaptea coboară la `-4 °C` și ziua urcă la `+5 °C`, `overnightFreezeWarning == true`; dacă rafala atinge `62 km/h` pe fereastra de prânz, `windHoldWarning == true`.
3. Widget test `TrailDayPeriodsCard` fără overflow la `320px`.

### Pași exacți de implementare
1. Implementează `DayPeriodWeatherAggregator` (`CK-6`) + `TrailDayPeriodsCard` folosind `OutdoorTokens` și cheile ARB `dayPeriod*` / `rideVerdictOvernightFreezeAlert` / `rideVerdictWindHoldRisk`.
2. Rulează:
   ```bash
   cd app && flutter test test/util/weather/day_period_weather_aggregator_test.dart
   ```

---

## Task `K2-4 (Core)`: `RouteAvalancheExposureAnalyzer` (Offline DEM `30°+`)

**Scop:** Avem deja overlay-ul vizual de pantă din `terrain_raster_renderer.dart:75-170`, dar pe ecranul traseului și în planner utilizatorul nu vede un rezumat numeric al expunerii pe traseul lui concret („câți metri trece ruta mea prin pante `>= 30°` și spre ce punct cardinal sunt orientate?”). Calculăm asta 100% offline pe `DemTileGrid`.

**Fișiere deținute (Batch A — paralel cu `K2-1`, `K2-2`):**
- `app/lib/util/navigation/route_avalanche_exposure_analyzer.dart` *(nou)*
- `app/lib/components/trail/avalanche_exposure_summary_banner.dart` *(nou)*
- `app/test/util/navigation/route_avalanche_exposure_analyzer_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. Polilinie sintetică peste un `DemTileGrid` mockat cu pantă `35°` orientată spre `'N'` pe `600 m` și plată (`8°`) pe `1.400 m` -> `metersIn30PlusDeg ≈ 600 m`, `maxSlopeDeg ≈ 35°`, `dominantHighExposureAspect == 'N'`.
2. Când `DemTileGrid == null` (zonă fără DEM offline) -> `hasDemCoverage == false`, bannerul afișează calm `avalancheExposureOfflineHint`.

### Pași exacți de implementare
1. Implementează `RouteAvalancheExposureAnalyzer` (`CK-7`) refolosind același calcul gradient pe `DemTileGrid` și pragurile exacte `27 / 30 / 35 / 45°`.
2. Creează `AvalancheExposureSummaryBanner` cu culorile semantice exacte (`0xFFEAB308`, `0xFFF97316`, `0xFFDC2626`, `0xFF9333EA`).
3. Rulează:
   ```bash
   cd app && flutter test test/util/navigation/route_avalanche_exposure_analyzer_test.dart
   ```

---

## Task `K2-3` (Batch B — Secvențial după `K2-1`, `K2-2`, `K2-4`): `TrailHowItRidesCard` & Integrare Ecrane

**Fișiere deținute:**
- `app/lib/components/trail/trail_how_it_rides_card.dart` *(nou)*
- `app/lib/components/trail/trail_panel.dart` *(slot K2: montează `TrailHowItRidesCard`, `TrailDayPeriodsCard`, `AvalancheExposureSummaryBanner` fără a afecta cardurile Wave I/J!)*
- `app/lib/routes/tour_done_screen.dart` *(slot K2: selector rapid `How Was the Snow?` la final de tură pentru vot `rideVerdict`)*
- `app/lib/routes/route_planner_screen.dart` *(slot K2: `AvalancheExposureSummaryBanner` compact când există segmente + `DemTileGrid`)*
- `app/test/components/trail/trail_how_it_rides_card_test.dart` *(nou)*

### Specificație
1. `TrailHowItRidesCard` afișează bara de fermitate (`Powder -> Packed -> Granular -> Icy -> Wet`), numărul de voturi (`rideVerdictVotesCount`), badge `rideVerdictCramponsAdvisory` dacă activ, și butonul `rideVerdictVoteAction`.
2. În `TourDoneScreen`, adaugă chip-uri de fermitate zăpadă când condiția sau sezonul de iarnă e activ (`trailHighlights` + `review` neafectate).
3. Rulează:
   ```bash
   cd app && flutter test test/components/trail/trail_how_it_rides_card_test.dart test/components/trail/ test/routes/tour_done_screen_test.dart test/routes/route_planner_screen_creation_test.dart
   ```

---

## Verificare Finală Sub-Val K2 (Obligatorie înainte de K3)

```bash
cd db && go test ./migrations/... ./routes/...
cd ../app
flutter analyze lib/models/surface_verdict.dart lib/services/surface_verdict_repository.dart lib/util/weather/day_period_weather_aggregator.dart lib/components/trail/trail_day_periods_card.dart lib/util/navigation/route_avalanche_exposure_analyzer.dart lib/components/trail/avalanche_exposure_summary_banner.dart lib/components/trail/trail_how_it_rides_card.dart lib/components/trail/trail_panel.dart
flutter test test/services/surface_verdict_repository_test.dart test/util/weather/day_period_weather_aggregator_test.dart test/util/navigation/route_avalanche_exposure_analyzer_test.dart test/components/trail/trail_how_it_rides_card_test.dart test/components/trail/
```
