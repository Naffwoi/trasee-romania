# Sub-Val J1 — Routing Surface/WayType, Dificultate SAC/MTB, Fitness 5 Trepte & Recuperare Off-Grid/Sens Invers

> **Precondiții:** Citește [`00-contracts-and-decisions.md`](./00-contracts-and-decisions.md) (`DJ-1..DJ-5`, `CJ-1..CJ-4`). Rulează mai întâi **Step 0 (J1)** pe un singur fir. După Step 0, **Batch A** (`J1-1`, `J1-2`, `J1-4`) rulează în paralel pe fișiere complet disjuncte, apoi **Batch B** (`J1-3`) rulează secvențial pe integrările de UI din `RoutePlannerScreen` și `VoiceCuePlanner`.

---

## Step 0 (J1) — ARB Lot J1 + Extensie `SmartOutdoorPrefsStore` (Secvențial, Primul)

**Fișiere deținute:**
- `app/lib/i18n/app_en.arb`
- `app/lib/i18n/app_ro.arb`
- `app/lib/util/navigation/smart_outdoor_prefs_store.dart`
- `app/test/util/navigation/smart_outdoor_prefs_store_test.dart`

**Specificație Step 0:**
1. Adaugă cele 25 de chei ARB din **Lot Step 0 — Sub-Val J1** (`plannerTabAnchors` .. `navWrongDirectionReversedToast`) din `00-contracts-and-decisions.md` în `app/lib/i18n/app_en.arb` și `app/lib/i18n/app_ro.arb`.
2. Extinde `SmartOutdoorPrefs` în `app/lib/util/navigation/smart_outdoor_prefs_store.dart` conform `CJ-2` (non-breaking, fără modificarea `objectbox-model.json`):
   - `fitnessPaceLevel` (string enum name, default `'moderate'`);
   - `maxSacGrade` (string nullable `'t1'..'t6'`, default `null`);
   - `avoidSteepHills` (`bool`, default `false`);
   - `screenTimeoutMode` (default `'systemDefault'` — pregătit și pentru `J4-1`);
   - `climbsAutoSwitchMode` (default `'climbsOnly'` — pregătit și pentru `J4-2`);
   - `offlineIncludeDem` (`true`), `offlineIncludePhotos` (`false`), `offlineIncludeHighlights` (`true`).
   - `fromJson()` trebuie să accepte JSON-uri vechi (din Wave I) fără niciunul din aceste câmpuri, întorcând valorile default fără excepții.
3. Extinde `app/test/util/navigation/smart_outdoor_prefs_store_test.dart` cu teste de roundtrip pentru noile câmpuri + deserializare retro-compatibilă din JSON Wave I, apoi rulează:
   ```bash
   cd app && flutter gen-l10n && flutter test test/util/navigation/smart_outdoor_prefs_store_test.dart
   ```

---

## Task `J1-1`: `RouteSurfaceWaytypeAnalyzer`, `SAC T1–T6` / `MTB S0–S5` & `/api/v1/valhalla/trace-attributes`

**Scop:** În starea curentă, `route_anchor_provider.dart:244` cere `/valhalla/route` cu `'directions_type': 'none'` și nu preia atributele drumului, iar `SurfaceBreakdownBar` (`app/lib/components/trail/surface_breakdown_bar.dart:88-147`) randează `SizedBox.shrink()` pe aproape toate rutele desenate în planner. Împrumutăm clean-room inteligența de suprafețe/waytypes/dificultate din Komoot (`WayType`, `SurfaceType`, `RouteDifficulty`), mapată direct pe proxy-ul nostru Valhalla + fallback 100% offline pe DEM.

**Fișiere deținute (Batch A — paralel cu `J1-2`, `J1-4`):**
- `web/src/lib/models/api/valhalla_trace_attributes_schema.ts` *(nou)*
- `web/src/routes/api/v1/valhalla/trace-attributes/+server.ts` *(nou)*
- `web/src/routes/api/v1/valhalla/trace-attributes/trace_attributes.test.ts` *(nou)*
- `app/lib/util/route/route_surface_waytype_analyzer.dart` *(nou)*
- `app/lib/components/trail/surface_breakdown_bar.dart`
- `app/lib/models/route_anchor.dart` *(adaugă `List<RouteTypedSpan>? typedSpans` pe `RouteSegment` + regenerare freezed)*
- `app/lib/provider/route_anchor_provider.dart` *(slot J1-1: fetch `/valhalla/trace-attributes` asincron + fallback local)*
- `app/test/util/route/route_surface_waytype_analyzer_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. În `web/src/routes/api/v1/valhalla/trace-attributes/trace_attributes.test.ts`:
   - Request valid `{ shape: [{lat: 45.4, lon: 25.4}, {lat: 45.41, lon: 25.41}], costing: 'pedestrian' }` trimite către `${VALHALLA_URL}/trace_attributes` filtrul exact pe `edge.surface`, `edge.use`, `edge.sac_scale`, `edge.length` și returnează HTTP `200` cu span-urile normalizate.
   - Request cu `< 2` puncte sau `> 500` puncte returnează `400`; când `VALHALLA_URL` lipsește returnează `400`; eșec upstream returnează `502`.
2. În `app/test/util/route/route_surface_waytype_analyzer_test.dart`:
   - **Mapare Valhalla `trace_attributes` -> `RouteTypedSpan`:** edge-urile `paved_smooth` / `road` -> `RouteSurfaceKind.asphalt`, `gravel` / `track` -> `forestRoad` + `forestTrack`, `dirt` + `hiking` + `sac_scale: alpine_hiking` -> `alpinePath` + `SacHikingGrade.t4`, `mtb_scale: 3` -> `MtbSingletrackGrade.s3`.
   - **Fallback determinist offline (fără rețea / segment `straight`):** un segment între `1700 m` și `2150 m` cu pantă `24%` și zero răspuns Valhalla este clasificat automat `screeRock` / `alpinePath` cu `SacHikingGrade.t4` (nu returnează date goale!), iar un drum forestier cu pantă `4%` sub `1200 m` devine `forestRoad` / `forestTrack`.
   - **Calcul `DualRouteDifficulty`:** un traseu de `14 km`, `+1150 m D+` cu span maxim `SacHikingGrade.t4` produce `FitnessEffortLevel.f3` + `maxSacGrade: SacHikingGrade.t4`.
   - **Compatibilitate `SurfaceBreakdown.fromTypedSpans`:** sumează proporțiile exact pe `trail / forestRoad / rock / asphalt` și respectă `roundedPercentages()` cu sumă exact `100%`.

### Pași exacți de implementare
1. **Endpoint Valhalla `trace-attributes` (`web/`):**
   - Creează schema Zod în `valhalla_trace_attributes_schema.ts` și handler-ul `POST` în `web/src/routes/api/v1/valhalla/trace-attributes/+server.ts` după modelul din `web/src/routes/api/v1/valhalla/trace-route/+server.ts:72-124`.
2. **Implementează `RouteSurfaceWaytypeAnalyzer`** (`app/lib/util/route/route_surface_waytype_analyzer.dart`) conform `CJ-1`:
   - `parseValhallaEdges(Map<String, dynamic> json, {required bool isCycling}) -> List<RouteTypedSpan>` (fuzionează edge-urile consecutive cu același `(surface, wayType, sacGrade, mtbGrade)`).
   - `inferFromGeometry(List<({double lat, double lon, double? ele})> points, {bool isOffGrid = false, bool isCycling = false}) -> List<RouteTypedSpan>`.
   - `classifyDualDifficulty({required double distanceM, required double elevationGainM, required List<RouteTypedSpan> spans, bool isCycling = false}) -> DualRouteDifficulty`:
     - Index efort `E = (distanceM / 1000.0) + (elevationGainM / 100.0)`: `E < 14 -> f1`, `14 <= E < 26 -> f2`, `E >= 26 -> f3`.
3. **Extinde `RouteSegment` & `RouteAnchors`** (`app/lib/models/route_anchor.dart`, `app/lib/provider/route_anchor_provider.dart`):
   - Adaugă `List<RouteTypedSpan>? typedSpans` pe `RouteSegment` (și rulează `build_runner` la implementare).
   - În `_applySegment` / `_resolveElevation` din `RouteAnchors`, pornește fire-and-forget `_resolveTraceAttributes(key, points)` (cu `CancelToken` + counter de generație exact ca `_resolveElevation` la `:353-393`); dacă e offline sau eșuează, populează `typedSpans` local cu `inferFromGeometry` imediat ce elevațiile sunt disponibile.
4. **Extinde `SurfaceBreakdownBar`** (`app/lib/components/trail/surface_breakdown_bar.dart`):
   - Adaugă `SurfaceBreakdown.fromTypedSpans(List<RouteTypedSpan> spans)`, `WaytypeBreakdownBar` (compact, cu același limbaj vizual `OutdoorTokens`) și callback opțional `ValueChanged<TrailSurfaceKind?>? onHighlightSurface` pentru evidențierea pe hartă a segmentelor selectate prin tap pe legendă.
5. Verifică:
   ```bash
   cd web && npx vitest run src/routes/api/v1/valhalla/trace-attributes/trace_attributes.test.ts
   cd ../app && dart run build_runner build --delete-conflicting-outputs && flutter test test/util/route/route_surface_waytype_analyzer_test.dart test/components/trail/
   ```

---

## Task `J1-2`: `FitnessPaceLevel` (5 Trepte), Plafon Tehnic SAC/Pantă & Localizare Planner

**Scop:** Rezolvă problema estimărilor fixe de timp (`_defaultWalkingSpeedKmh = 5.1` în `app/lib/util/route/valhalla.dart:14` și `RouteTravelBucket` hardcodat în `app/lib/models/route_travel_bucket.dart:25-75`) și elimină etichetele engleze hardcodate din `SettingsTab` și `RouteAnchorSheet` (`route_anchor_sheet.dart:140-153`). Conectează cele 5 trepte de ritm (`Relaxed` .. `Very Fast`) în planner, calculul de apus (`TrailTimeCard`), `TripAssistantScorer` și ca prior inițial în `EtaCalculator`.

**Fișiere deținute (Batch A — paralel cu `J1-1`, `J1-4`):**
- `app/lib/models/route_travel_bucket.dart`
- `app/lib/components/route_planner/settings_tab.dart`
- `app/lib/components/route_planner/route_anchor_sheet.dart`
- `app/lib/util/route/route_intelligence_analyzer.dart`
- `app/lib/util/route/trip_assistant_scorer.dart`
- `app/lib/util/navigation/eta_calculator.dart`
- `app/lib/components/trail/page/trail_time_card.dart`
- `app/test/util/route/fitness_pace_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/util/route/fitness_pace_test.dart`:
1. **Scalare durată pe cele 5 trepte (`CJ-2`, `DJ-3`):** pentru un segment cu timp de bază `3600 s` (`moderate = 1.00`):
   - `FitnessPaceLevel.relaxed` -> `4608 s` (`1.28×`);
   - `FitnessPaceLevel.veryFast` -> `2808 s` (`0.78×`);
   - `RouteIntelligenceAnalyzer.analyzeSegments(..., paceLevel: FitnessPaceLevel.relaxed)` reflectă exact multiplicatorul `1.28×` fără a modifica `RouteSegment.durationSeconds` brut.
2. **Impact direct pe siguranța solară (`TrailTimeCard`):** o tură de 4h la plecarea `13:30` este `ok` pe `fast` (`3h31m`, finish `17:01`), dar devine `tight`/`late` pe `relaxed` (`5h07m`, finish `18:37` după apus).
3. **Prior inițial în `EtaCalculator`:** `EtaCalculator.fromGpx(gpx, initialPaceFactor: FitnessPaceLevel.steady.durationMultiplier)` pornește cu `_paceFactor = 1.11` (în `[0.55, 1.85]`) și apoi se adaptează normal prin EMA `recordProgress`.
4. **Opțiuni Valhalla pentru plafon SAC & evitare pante (`RouteTravelBucket`):** `costingOptionsFor(bucket, maxSacGrade: SacHikingGrade.t3, avoidSteepHills: true)` generează `'max_hiking_difficulty': 3` și `'use_hills': 0.15` (când `hiking`, respectiv `'use_hills': 0.15` pentru bicicletă).
5. **Localizare `RouteAnchorSheet`:** toate cele 3 tab-uri (`plannerTabAnchors`, `plannerTabElevation`, `plannerTabSettings`) și cardurile `RouteTravelBucket` folosesc cheile ARB `l10n` (fără texte engleze hardcodate).

### Pași exacți de implementare
1. **Extinde `RouteTravelBucket` (`app/lib/models/route_travel_bucket.dart`):**
   - Adaugă helper-e `localizedLabel(AppLocalizations l10n)` și `localizedDescription(AppLocalizations l10n)` + `buildCostingOptions(RouteTravelBucket bucket, {FitnessPaceLevel pace = FitnessPaceLevel.moderate, SacHikingGrade? maxSac, bool avoidSteepHills = false})`.
2. **Creează `fitnessPaceProvider` (`NotifierProvider<FitnessPaceNotifier, FitnessPaceLevel>`)** (în `settings_tab.dart` sau importat din `smart_outdoor_prefs_store.dart` fără `StateProvider`) hidratat din `SmartOutdoorPrefsStore`.
3. **Actualizează `SettingsTab` & `RouteAnchorSheet`:**
   - În `route_anchor_sheet.dart:140-153`: înlocuiește `'Route Anchors'`, `'Elevation'`, `'Settings'` cu `l10n.plannerTabAnchors`, `l10n.plannerTabElevation`, `l10n.plannerTabSettings`.
   - În `settings_tab.dart`: adaugă selectorul segmentat/chip-uri cu cele 5 trepte `plannerFitnessLabel`, selectorul opțional `plannerMaxSacLabel` (`T1..T6` când profilul e drumeție) și switch-ul `plannerAvoidSteepLabel`.
4. **Conectează ritmul în algoritmi:**
   - `RouteIntelligenceAnalyzer.analyzeSegments` & `analyzePoints`: adaugă parametru opțional `{FitnessPaceLevel paceLevel = FitnessPaceLevel.moderate}` (default retro-compatibil `moderate`).
   - `EtaCalculator`: adaugă parametru opțional `{double initialPaceFactor = 1.0}` în `.fromGpx` / `.fromPoints` inițializând `_paceFactor = initialPaceFactor.clamp(0.55, 1.85)`.
   - `TrailTimeCard` & `TripAssistantScorer`: pasează `paceFactor` curent la calculul duratei estimate și al orei de sosire.
5. Rulează testele:
   ```bash
   cd app && flutter test test/util/route/fitness_pace_test.dart test/util/route/route_intelligence_analyzer_test.dart test/util/route/trip_assistant_scorer_test.dart
   ```

---

## Task `J1-4`: `WrongDirectionDetector` & Banner Inversare 1-Tap în Navigație

**Scop:** Pe munte, la intersecții neclare sau ceață, drumețul pornește uneori pe varianta inversă a buclei sau se întoarce involuntar pe un drum greșit. Komoot detectează mersul în sens invers (`map_navigation_wrong_direction_question_reverse`) și oferă inversarea traseului din 1 tap. Implementăm detectorul anti-fals-pozitiv (cu protecție hairpin) în `NavTrackProgressController` + banner non-blocant în `NavigationScreen` + anunț vocal `VoiceCueKind.wrongDirection`.

**Fișiere deținute (Batch A — paralel cu `J1-1`, `J1-2`):**
- `app/lib/util/navigation/wrong_direction_detector.dart` *(nou)*
- `app/lib/components/navigation/route_reverse_banner.dart` *(nou)*
- `app/lib/services/navigation/nav_track_progress_controller.dart`
- `app/lib/routes/navigation_screen.dart` *(slot J1-4)*
- `app/lib/util/navigation/voice_cue_planner.dart` *(slot J1-4: adaugă `wrongDirection`)*
- `app/test/util/navigation/wrong_direction_detector_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. În `app/test/util/navigation/wrong_direction_detector_test.dart`:
   - **Detecție reală sens invers (`DJ-5`):** 4 fix-uri consecutive valide pe potecă (`isOffTrail == false`, `crossTrackM <= 20 m`) la `alongTrackM = 1200, 1182, 1164, 1135 m` (`-65 m` cumulativ și deplasare liniară `> 25 m`) -> `isWrongDirection == true`, `cumulativeReverseMeters ≈ 65`.
   - **Protecție hairpin / ac-de-păr:** progres aparent negativ `-35 m` într-o rază `< 25 m` de la punctul de ancorare (ex. serpentină sau pauză foto cu plimbare locală) -> **NU** declanșează (`isWrongDirection == false`).
   - **Reset la progres pozitiv & suppress per sesiune:** 2 fix-uri înapoi urmate de 1 fix `+15 m` înainte resetează contorul la 0. După `suppressForSession()`, nu mai declanșează pentru restul sesiunii (sau până la `reset()`).
   - **Inversare curată `reverseActiveNavigationTrack`:** inversează punctele GPX, recalculează `Waypoint.distanceFromStart = totalDist - oldDist`, și păstrează intact `rawBreadcrumb` deja înregistrat!
2. Widget test pentru `RouteReverseBanner`: afișează `navWrongDirectionTitle`, `navWrongDirectionBody(meters)` și apelează `onReverse` / `onKeep`.

### Pași exacți de implementare
1. **Implementează `WrongDirectionDetector`** (`app/lib/util/navigation/wrong_direction_detector.dart`) conform `CJ-4`:
   - Păstrează `_anchorLat`, `_anchorLon`, `_anchorAlongM`, `_prevAlongM`, `_consecutiveReverseFixes`.
   - Când `isOffTrail == true` -> pauzează fără a incrementă. Când `alongTrackM > _prevAlongM + 4.0` -> resetează ancora la poziția curentă.
   - Când `alongTrackM < _prevAlongM - 3.0`: dacă `haversine(_anchor, user) >= hairpinGuardRadiusM` (`25.0 m`), increment `_consecutiveReverseFixes`. Declanșează când `_consecutiveReverseFixes >= 4` și `(_anchorAlongM - alongTrackM) >= 60.0` (respectând `cooldown = 120 s` după dismiss).
   - Adaugă funcția pură `reverseActiveNavigationTrack(Gpx source, List<Waypoint> waypoints)` care inversează punctele `<trkpt>`/`<rtept>`, actualizează `distanceFromStart`, și regenerează `NavigateResponse` prin `TrailManeuverSynthesizer.fromGpx(...)`.
2. **Extinde `VoiceCuePlanner`** (`app/lib/util/navigation/voice_cue_planner.dart`): adaugă `VoiceCueKind.wrongDirection` (prioritate `3`, o singură dată per episod).
3. **Creează `RouteReverseBanner`** (`app/lib/components/navigation/route_reverse_banner.dart`) urmând stilul vizual al `RouteSwitchBanner` (`OutdoorTokens`, `liveRegion: true`, `Semantics`).
4. **Integrează în `NavTrackProgressController` & `NavigationScreen`:**
   - Evaluează `WrongDirectionDetector` după `TrackPositionMatcher.matchDetailed`; la acceptul `"Inversează"`, apelează `reverseActiveNavigationTrack`, actualizează `EtaCalculator`, `TrackPositionMatcher` și `TrailManeuverSynthesizer`, lăsând `rawBreadcrumb` complet neatins.
5. Rulează testele:
   ```bash
   cd app && flutter test test/util/navigation/wrong_direction_detector_test.dart test/util/navigation/voice_cue_planner_test.dart
   ```

---

## Task `J1-3`: Segmente Off-Grid în Planner (`OffGridSegmentSheet`) & Anunț Vocal (Batch B — Secvențial)

> **Precondiție Batch B:** Rulează **după** finalizarea `J1-1`, `J1-2` și `J1-4` (preia `route_anchor.dart`, `route_anchor_provider.dart` și `voice_cue_planner.dart` fără conflicte).

**Scop:** Când un drumeț pune un punct pe un vârf nemarcat, într-o poiană sau pe o creastă fără linie OSM, Valhalla returnează eroare și planner-ul actual arată un toast englez hardcodat (`route_planner_screen.dart:234-235, 484`) lăsând o linie roșie blocată. Introducem modelul explicit `SegmentState.offGrid` (`DJ-4`, `CJ-3`), un bottom sheet cu 3 alegeri clare, randare chihlimbar punctată în `RouteSegmentLayer`, și anunț vocal dedicat în navigație.

**Fișiere deținute (Batch B):**
- `app/lib/components/route_planner/off_grid_segment_sheet.dart` *(nou)*
- `app/lib/components/map/route_segment_layer.dart`
- `app/lib/util/route/segment.dart`
- `app/lib/routes/route_planner_screen.dart` *(elimină și toast-urile engleze hardcodate `:234-235, :484` + leagă `fitnessPaceProvider` din `J1-2`)*
- `app/lib/models/route_anchor.dart` *(slot J1-3: adaugă `SegmentState.offGrid`)*
- `app/lib/provider/route_anchor_provider.dart` *(slot J1-3: `acceptOffGridSegment` + `routeSegmentToNearestTrail` + re-resolve la schimbarea `fitnessPace` / `maxSacGrade`)*
- `app/lib/util/navigation/voice_cue_planner.dart` *(slot J1-3: `offGridApproach` + `offGridEntered`)*
- `app/test/components/route_planner/off_grid_segment_sheet_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. În `app/test/components/route_planner/off_grid_segment_sheet_test.dart`:
   - `OffGridSegmentSheet` afișează `plannerOffGridTitle`, `plannerOffGridBody` și toate 3 butoanele (`plannerOffGridRouteNearest`, `plannerOffGridContinueDirect`, `plannerOffGridMoveAnchor`) cu returnarea exactă a `OffGridResolutionChoice`.
   - `buildSegmentsGeoJson` (`segment.dart`) serializează `state: 'offGrid'` corect, iar `segmentsRenderIdentically` detectează tranziția `blocked -> offGrid`.
   - `RouteAnchors.acceptOffGridSegment(beforeId, afterId)` transformă segmentul în `SegmentState.offGrid`, menține undo stack-ul funcțional (`undo()` îl readuce la starea anterioară) și apelează `_resolveElevation` pentru profilul de altitudine.
   - `VoiceCuePlanner.plan` emite `VoiceCueKind.offGridApproach` la `<= 120 m` înainte de un segment marcat `offGrid` și `VoiceCueKind.offGridEntered` la intrare.

### Pași exacți de implementare
1. **Extinde `SegmentState` (`route_anchor.dart`):** adaugă `offGrid` în `enum SegmentState`.
2. **Extinde `RouteSegmentLayer` (`route_segment_layer.dart`) & `segment.dart`:**
   - Adaugă un `LineStyleLayer` dedicat `'route-segments-offgrid'` cu `filter: ['==', ['get', 'state'], 'offGrid']`, `line-color: '#D97706'` (chihlimbar outdoor), `line-width: 3.5`, `line-dasharray: [2.0, 2.0]`.
   - Actualizează `RouteAnchorMarks` / `serializePlannedRoute` să marcheze segmentul cu `wanderer:offgrid="1"` în GPX astfel încât `TrailManeuverSynthesizer` și `VoiceCuePlanner` să recunoască segmentele off-grid în navigație!
3. **Creează `OffGridSegmentSheet`** (`app/lib/components/route_planner/off_grid_segment_sheet.dart`) și conectează-l în `RoutePlannerScreen`:
   - Când un segment devine `SegmentState.blocked` la interacțiunea utilizatorului sau la tap pe segmentul blocat, deschide `OffGridSegmentSheet` în locul toast-ului englez hardcodat.
   - `routeToNearest`: mută ancora țintă pe cel mai apropiat punct rutabil via `/valhalla/locate` (sau snap pe cel mai apropiat segment mapat) și re-rutează.
   - `continueOffGrid`: apelează `notifier.acceptOffGridSegment(...)`.
   - `moveAnchor`: focalizează harta pe ancora respectivă cu un hint vizual să o tragă pe potecă.
   - Înlocuiește toast-ul `'Retrying route…'` (`route_planner_screen.dart:484`) cu `l10n.plannerOffGridRetryingToast`.
4. **Conectează `VoiceCuePlanner`** (`voice_cue_planner.dart`): adaugă suport pentru `offGridRanges` (`List<({double startM, double endM})>`), emițând avertismentul la `120 m` înainte și la intrare.
5. Rulează testele:
   ```bash
   cd app && flutter test test/components/route_planner/off_grid_segment_sheet_test.dart test/util/route/segment_test.dart test/util/navigation/voice_cue_planner_test.dart
   ```

---

## Verificare Finală Sub-Val J1 (Obligatorie înainte de J2)

```bash
cd web && npx vitest run src/routes/api/v1/valhalla/trace-attributes/trace_attributes.test.ts
cd ../app
flutter analyze lib/models/route_anchor.dart lib/models/route_travel_bucket.dart lib/provider/route_anchor_provider.dart lib/routes/route_planner_screen.dart lib/util/route lib/util/navigation lib/components/route_planner
flutter test test/util/navigation/smart_outdoor_prefs_store_test.dart test/util/route/route_surface_waytype_analyzer_test.dart test/util/route/fitness_pace_test.dart test/util/navigation/wrong_direction_detector_test.dart test/components/route_planner/off_grid_segment_sheet_test.dart test/util/route/segment_test.dart test/util/navigation/voice_cue_planner_test.dart
```
