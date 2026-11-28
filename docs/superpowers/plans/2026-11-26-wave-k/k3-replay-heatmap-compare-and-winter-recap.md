# Sub-Val K3 — 3D Replay cu Speed/Slope Heatmap, Compare Runs Side-by-Side & Winter Recap Card

> **Precondiții:** Sub-Valurile `K1` și `K2` trecute + [`00-contracts-and-decisions.md`](./00-contracts-and-decisions.md) (`DK-8..DK-10`, `CK-8..CK-9`). Rulează **Step 0 (K3)** pe un singur fir. Apoi **Batch A** (`K3-1`, `K3-3`, `K3-4`) rulează în paralel pe fișiere complet disjuncte, urmat de **Batch B** (`K3-2` integrare în `TrailDetailMapScreen`).

---

## Step 0 (K3) — ARB Lot K3 + Rută `/journal/compare` (Secvențial, Primul)

**Fișiere deținute:**
- `app/lib/i18n/app_en.arb`
- `app/lib/i18n/app_ro.arb`
- `app/lib/provider/router_provider.dart` *(înregistrare `/journal/compare`)*
- `app/lib/routes/compare_activities_screen.dart` *(schelet compilabil cu `CompareActivitiesSeed`, completat în `K3-3`)*

**Specificație Step 0:**
1. Adaugă cele **22 de chei ARB** din **Lot Step 0 — Sub-Val K3** (`replayTitle` .. `winterRecapSpeedBadge`) în `app/lib/i18n/app_en.arb` și `app/lib/i18n/app_ro.arb` (placeholders: `rate: String`, `kmh: String`, `delta: String`, `runs: int`, `meters: int`).
2. Creează scheletul compilabil `CompareActivitiesScreen` (+ `CompareActivitiesSeed`) și înregistrează `GoRoute(path: '/journal/compare', ...)` în `app/lib/provider/router_provider.dart`.
3. Rulează:
   ```bash
   cd app && flutter gen-l10n && flutter analyze lib/provider/router_provider.dart lib/routes/compare_activities_screen.dart
   ```

---

## Task `K3-1`: `TrackReplayEngine` (`Skip Lifts & Pauses`) & `TrackReplayHeatmapLayer`

**Scop:** `TrailFlyoverController` (`app/lib/util/map/trail_flyover_controller.dart`) oferă un tur uniform de 15 s pe geometria traseului, fără viteză reală, segmente colorate sau sărit peste pauze/telescaune. Construim `TrackReplayEngine` (`DK-8`, `CK-8`) care compune parametrii 3D existenți (`flyoverCameraForProgress`) peste segmentele clasificate din `K1-1`, și stratul `TrackReplayHeatmapLayer` colorat după viteză sau pantă.

**Fișiere deținute (Batch A — paralel cu `K3-3`, `K3-4`):**
- `app/lib/util/map/track_replay_engine.dart` *(nou)*
- `app/lib/components/map/track_replay_heatmap_layer.dart` *(nou)*
- `app/test/util/map/track_replay_engine_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. **`skipLiftsAndPauses == true`:** pe o listă de segmente `[ascentSkinning(0..10), lift(10..20), descentRun(20..30)]`, progresul `[0..1]` trece exclusiv prin indicii `[0..10]` și `[20..30]`, sărind peste `lift` (`10..20`); când `skipLiftsAndPauses == false`, parcurge tot traseul `0..30`.
2. **Multiplicator viteză (`1×`, `2×`, `4×`):** la `playbackSpeed == 2.0`, progresul avansează de două ori mai repede.
3. **`buildHeatmapGeoJson(mode: speed vs slope)`:** împarte polilinia în feature-uri colorate semantic (`#22C55E -> #F59E0B -> #EF4444 -> #8B5CF6`) în funcție de viteză (`km/h`) sau pantă (`gradePct`).

### Pași exacți de implementare
1. Implementează `TrackReplayEngine` (`CK-8`, fără a modifica `trail_flyover_controller.dart`, importând doar funcția pură `flyoverCameraForProgress`).
2. Implementează `TrackReplayHeatmapLayer` (`GeoJsonSource` + `LineStyleLayer` cu expresie `['get', 'color']`).
3. Rulează:
   ```bash
   cd app && flutter test test/util/map/track_replay_engine_test.dart test/util/map/trail_flyover_controller_test.dart
   ```

---

## Task `K3-3`: `ActivityCompareEngine`, `TugOfWarStatBar` & `CompareActivitiesScreen`

**Scop:** Compararea vizuală side-by-side (`Slopes CompareRunsFragment` / `VsTugOfWarLine`) între două ture salvate sau înregistrate (ex. aceeași creastă făcută anul trecut vs azi, sau două ture diferite) cu bară comparativă „Tug-of-War” și suprapunerea profilelor în `fl_chart`.

**Fișiere deținute (Batch A — paralel cu `K3-1`, `K3-4`):**
- `app/lib/util/journal/activity_compare_engine.dart` *(nou)*
- `app/lib/components/journal/tug_of_war_stat_bar.dart` *(nou — reutilizat și în `K4-3`)*
- `app/lib/routes/compare_activities_screen.dart` *(completare peste scheletul din Step 0)*
- `app/test/util/journal/activity_compare_engine_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. Compararea a două `HikeSummary` (`12.4 km / +850 m` vs `10.1 km / +920 m`) calculează corect delta-urile (`+2.3 km`, `-70 m`), proporțiile `[0..1]` ale `TugOfWarStatBar` și resamblează ambele curbe în `60` puncte normalizate `[0..100%]`.
2. Widget test pentru `CompareActivitiesScreen` la `320px` fără overflow.

### Pași exacți de implementare
1. Implementează `ActivityCompareEngine` (`CK-9`).
2. Creează widget-ul reutilizabil `TugOfWarStatBar` (`OutdoorTokens`: contrast clar tură A vs tură B).
3. Completează `CompareActivitiesScreen` cu pickere pentru tura A / tura B (din `myHikesProvider`), `TugOfWarStatBar` pentru 5 metrici (`compareDistanceMetric`, `compareVerticalGainMetric`, `compareVerticalLossMetric`, `compareTopSpeedMetric`, `compareActiveTimeMetric`) și `LineChart` dual (`fl_chart`).
4. Rulează:
   ```bash
   cd app && flutter test test/util/journal/activity_compare_engine_test.dart
   ```

---

## Task `K3-4`: Mod Iarnă / Speed Heatmap în `HikeRecapCard`

**Scop:** Cardurile de share `HikeRecapCard` (`app/lib/components/trail/hike_recap_card.dart`) să suporte afișarea statisticilor de schi/iarnă (`winterRecapRunsBadge`, `winterRecapVerticalDropBadge`, `winterRecapSpeedBadge`) și track-ul miniatură colorat după viteză, **păstrând neapărat `trimTrackEndsForPrivacy` (`500 m` `DI-14`)**.

**Fișiere deținute (Batch A — paralel cu `K3-1`, `K3-3`):**
- `app/lib/components/trail/hike_recap_card.dart`
- `app/test/components/trail/winter_hike_recap_card_test.dart` *(nou)*

### TDD First — Teste & Pași
1. Teste în `winter_hike_recap_card_test.dart`: când `HikeRecapData` primește `isWinterActivity = true`, `runsCount = 6`, `verticalDropM = 1850`, `topSpeedKmh = 61.4`, cardul afișează cele 3 badge-uri iarnă, iar `trimTrackEndsForPrivacy` continuă să taie capetele la înregistrări neoficiale (`<= 1000 m -> empty`).
2. Extinde non-breaking `HikeRecapData` și `CustomPainter`-ul din `hike_recap_card.dart` cu parametri opționali pentru modul iarnă + segmente colorate după viteză.
3. Rulează:
   ```bash
   cd app && flutter test test/components/trail/winter_hike_recap_card_test.dart test/components/trail/
   ```

---

## Task `K3-2` (Batch B — Secvențial după `K3-1`): `TrackReplayPlayerSheet` în `TrailDetailMapScreen`

**Fișiere deținute:**
- `app/lib/components/map/track_replay_player_sheet.dart` *(nou)*
- `app/lib/routes/trail_detail_map_screen.dart` *(slot K3-2)*
- `app/test/components/map/track_replay_player_sheet_test.dart` *(nou)*

### Specificație
1. Creează `TrackReplayPlayerSheet` cu slider/scrubbable `TimelineMovementStrip`, Play/Pause (`replayPlayAction`/`replayPauseAction`), selector `1×/2×/4×`, comutator `replaySkipLiftsAndPauses` (persistat în `SmartOutdoorPrefsStore.replaySkipPausesAndLifts`) și comutator `replayColorBySpeed` vs `replayColorBySlope`.
2. Montează butonul/modul Replay în `TrailDetailMapScreen` lângă `flyoverStartButton` (păstrând butonul 3D flyover simplu funcțional!).
3. Rulează:
   ```bash
   cd app && flutter test test/components/map/track_replay_player_sheet_test.dart test/util/map/track_replay_engine_test.dart
   ```

---

## Verificare Finală Sub-Val K3 (Obligatorie înainte de K4)

```bash
cd app
flutter analyze lib/util/map/track_replay_engine.dart lib/components/map/track_replay_heatmap_layer.dart lib/components/map/track_replay_player_sheet.dart lib/util/journal/activity_compare_engine.dart lib/components/journal/tug_of_war_stat_bar.dart lib/routes/compare_activities_screen.dart lib/components/trail/hike_recap_card.dart lib/routes/trail_detail_map_screen.dart
flutter test test/util/map/track_replay_engine_test.dart test/components/map/track_replay_player_sheet_test.dart test/util/journal/activity_compare_engine_test.dart test/components/trail/winter_hike_recap_card_test.dart test/util/map/trail_flyover_controller_test.dart
```
