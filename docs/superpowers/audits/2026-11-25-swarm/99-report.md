# Wave L — Audit complet read-only (2026-11-25)

## 1. Rezumat

**Verdict general:** Codul de producție este funcțional și trece verificările statice (`flutter analyze` 0 erori/0 avertismente, `svelte-check` 0 erori, `go vet` curat), dar valurile recente F–J (~90k linii într-o săptămână) au lăsat **0 constatări critice**, **21 probleme de severitate ridicată**, **118 medii**, **142 scăzute** și **23 info** (**304 confirmate/parțial** din **312** propuse; **8 respinse** = 2,6%).

**Top 5 cele mai valoroase remedieri:**
1. **`CORE-01` — Protecția cozii offline (`LiveOutboxNotifier`):** oprirea ștergerii definitive a datelor utilizatorului când sesiunea expiră sau utilizatorul este delogat.
2. **`NAV-02` — Rutare off-trail în navigație:** repararea anulării accidentale a rutei `shortestSafe` de către `minClimb` în worker-ul de teren când foaia „Abatere” este deschisă.
3. **`PLAN-01` / `PLAN-02` / `PLAN-03` — Corectitudinea planner-ului:** eliminarea dublei scalări a ritmului (`FitnessPaceLevel`), păstrarea istoricului/segmentelor `offGrid` la schimbarea pragului SAC și conectarea cabanelor/izvoarelor/DEM în planner-ul Multi-Day.
4. **`TRAIL-01` / `TRAIL-06` — Pierdere de date la Highlights:** serializarea scrierilor în outbox-ul `TrailHighlightsRepository` și conectarea titlului / `trailId` în wizard-ul post-tură.
5. **`WEB-05` / `WEB-09` + `XDUP-20` — Stabilitate Web & aliniere off-trail:** repararea crash-ului `r.json()` dublu în `trails_index`, eliminarea scurgerilor SSR între utilizatori în 3 store-uri web și alinierea algoritmului `OffTrailRouter` (Dart vs TS).

**Cât cod poate fi șters realist:** **4,771 linii** net din cod mort + duplicări (`L1`: 2,765 linii brute, `L2`: 2,242 linii brute, minus `236` linii suprapuse între rapoarte), sau **5,062 linii** incluzând `291` linii din deduplicări raportate în `L3/L4/L5`, plus **~2,18 MB** de imagini nefolosite (`assets/images/carpathians/`).

## 2. Ce am rulat

### Verificări statice și instrumente (Phase 0 — vezi [00-baseline.md](file:///Volumes/SSD%20extern/Proiecte/Maps/docs/superpowers/audits/2026-11-25-swarm/00-baseline.md))
- **Branch & commit:** `feat/accounts` @ `a522f1283e75077e6cedd4d2a4ec7aa0988f108a` (`460` intrări în `git status --porcelain`: `234 M`, `226 ??`; `224` fișiere de producție scrise de mână necomise).
- **`cd app && flutter analyze --no-pub`:** `0 errors, 0 warnings, 138 infos` (8,9s; `app/analysis_options.yaml` activ cu `flutter_lints` + `riverpod_lint`). *Conform regulilor auditului, cele 138 de info-uri de stil nu sunt listate individual.*
- **`cd web && npm run check`:** `svelte-check found 0 errors and 0 warnings`.
- **`cd db && go vet ./...`:** ieșire `0` (curat).
- **Instrumente externe:** `rg`, `staticcheck`, `deadcode`, `knip`, `ts-prune` și `dcm` **nu** sunt instalate pe mașină; nu s-a instalat nimic. Căutările au folosit `git grep -n --untracked -w` (evitând bug-ul BSD `grep -E` `\b` pe macOS) și scripturi `python3` read-only.
- **Suitele complete de teste (`flutter test`, `vitest`, `go test`) nu au fost rulate**, conform regulii de audit.

### Agenți și contabilitate Phase 1 → Phase 2
- **Faza 1 (11 finders paraleli):** `F-NAV`, `F-PLAN`, `F-TRAIL`, `F-MAP`, `F-CORE`, `F-SAFE`, `F-WEB`, `F-GO`, `F-OPS`, `X-DUP`, `X-DEAD`.
- **Faza 2 (21 verificatori adversari paraleli):** `20-verify-01.md` .. `20-verify-21.md` (batch-uri de 14–15 constatări cu raționamentul finder-ului eliminat mecanic; `0` erori YAML, `312/312` verificate).

| Finder | Zonă acoperită | Găsite | Invalide / Dedup | Trimise | CONFIRMED | PARTLY | REJECTED | Rată respingere |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| **F-CORE** | `app/lib/main.dart`, `store/`, `provider/`, `theme/`, ARB | 26 | 0 / 0 | 26 | 23 | 2 | 1 | 3.8% |
| **F-GO** | `db/**` (fără snapshot), `plugins/**` | 32 | 0 / 0 | 32 | 31 | 0 | 1 | 3.1% |
| **F-MAP** | `map_screen.dart`, `components/map/`, `offline`, `tile_proxy` | 30 | 0 / 0 | 30 | 28 | 2 | 0 | 0.0% |
| **F-NAV** | `navigation_screen.dart`, `services/navigation/`, `util/navigation/` | 21 | 0 / 0 | 21 | 17 | 1 | 3 | 14.3% |
| **F-OPS** | `scripts/**`, `.github/workflows/**`, `Makefile`, `deploy/`, deps | 38 | 0 / 0 | 38 | 36 | 2 | 0 | 0.0% |
| **F-PLAN** | `route_planner_screen.dart`, `multi_day*`, `trip_assistant*`, `route/` | 35 | 0 / 0 | 35 | 35 | 0 | 0 | 0.0% |
| **F-SAFE** | `sos/**`, `ble/**`, `incoming_sos_screen.dart`, native Kotlin/Swift | 27 | 0 / 0 | 27 | 26 | 1 | 0 | 0.0% |
| **F-TRAIL** | `trail_*`, `tour_done_screen.dart`, `components/trail/`, `gpx/` | 31 | 0 / 0 | 31 | 30 | 1 | 0 | 0.0% |
| **F-WEB** | `web/src/**` (fără `vendor/`) | 26 | 0 / 0 | 26 | 23 | 2 | 1 | 3.8% |
| **X-DEAD** | Sweep global cod mort (217 fișiere necomise) | 25 | 0 / 0 | 25 | 25 | 0 | 0 | 0.0% |
| **X-DUP** | Duplicări și drift cross-language Dart/TS/Go/Python | 21 | 0 / 0 | 21 | 16 | 3 | 2 | 9.5% |
| **TOTAL** | **Toate cele 11 zone** | **312** | **0 / 0** | **312** | **290** | **14** | **8** | **2.6%** |

Distribuția pe severități verificate (`CONFIRMED + PARTLY` = **304**): **critical: 0**, **high: 21**, **medium: 118**, **low: 142**, **info: 23**.

## 3. Tabelul constatărilor confirmate

Toate cele **304** constatări validate (`CONFIRMED` și `PARTLY` rescrise fără partea greșită), sortate după severitatea verificată de Faza 2, apoi după ID. Constatările care ating aceeași cauză rădăcină au legătura notată explicit (pentru a evita dubla numărare).

| ID | Lens | Severitate | Fișier:linii | Problemă | Remediere | Efort | Încredere | Necomis |
|---|---|---|---|---|---|---|---|---|
| **CORE-01** | L5 | high | `app/lib/services/outbox/live_outbox.dart:746-757` (+2) | LiveOutboxNotifier._flushOnce permanently deletes a signed-out or expired user's queued items | When `currentUser == null`, skip dispatching owned items (`if (owner != null && currentUser == null) continue;`) instead of deleting them; only delete items when `currentUser != null && owner != null && owner != currentUser`. | S | verified | no |
| **MAP-03** | L4 | high | `app/lib/services/massif_offline_pack_service.dart:829-863` (+3) | MassifOfflinePackService bypasses TileRepositoryStatus and drops cancelToken/progress for region archives | Pass RegionArchiveDownloader callbacks backed by tileRepositoryStatusProvider.notifier.downloadVector/downloadDem (or thread CancelToken + onProgress through TileRepositoryManager + TileRepositoryStatus), hook cancellation into cancelVector/cancelDem for the active region, and invalidate regionListNotifierProvider in TrailGettingThereCard. | M | verified | yes |
| **NAV-02** | L5 | high | `app/lib/services/navigation/nav_track_progress_controller.dart:1646-1679` (+1) | Double-mode off-trail reroute sends shortestSafe then minClimb with same generation, cancelling shortestSafe's Valhalla request in the worker | Only cancel activeValhallaCancel when gen > latestGen (a genuinely newer position/recompute generation), or include mode in the cancellation/concurrency key (or compute both modes inside a single worker request per generation). | S | verified | yes |
| **PLAN-01** | L4 | high | `app/lib/components/route_planner/settings_tab.dart:140-186` (+3) | FitnessPaceLevel is double-applied to Valhalla-routed segments and desyncs duration readouts across planner tabs | Keep Valhalla costing_options at baseline (moderate) speed so segment.durationSeconds is always unscaled, and apply paceLevel.durationMultiplier in one place (both RouteIntelligenceAnalyzer and RouteAnchorsState.estimatedDurationSeconds / cumulativeStatsByAnchorId). | M | verified | yes |
| **PLAN-02** | L4 | high | `app/lib/components/route_planner/settings_tab.dart:156-186` (+2) | SettingsTab calls switchProfile on SAC/steep toggles, wiping undo/redo history and overwriting off-grid and edit-mode segments | Call notifier.updateRoutingConstraints(maxSacGrade: ..., avoidSteepHills: ..., reResolveExisting: ...) from SettingsTab (or remove the duplicate switchProfile calls and update fitness_pace_test.dart to mount the listener or call updateRoutingConstraints directly). | S | verified | yes |
| **PLAN-03** | L4 | high | `app/lib/components/route_planner/route_anchor_list_tab.dart:329-339` (+1) | Multi-day planner never receives huts, shelters, water points, or DEM grid in production | Have MultiDayPlannerScreen query PlannerPoiService for the route's bounding box on init when seed POIs are empty (converting hutRefuge/water items to StagePoiAnchor) and pass tileProxyServerProvider?.terrainDemGrid into RidgeSunsetCalculator. | M | verified | yes |
| **PLAN-16** | L2 | high | `app/lib/util/route/track_position_matcher.dart:347-390` | TrackPositionMatcher._nearestInWindow scans the entire track polyline linearly during off-trail movement *[inclus în `XDUP-06`]* | Binary-search _cumulative for minAlong to pick the start index and break once _cumulative[i] > maxAlong (matching RouteMapMatcher._candidatesInWindow). | S | verified | yes |
| **TRAIL-01** | L2 | high | `app/lib/services/trail_highlights_repository.dart:882-921` (+1) | TrailHighlightsRepository._runSyncPending overwrites concurrent offline outbox mutations | Track processed action IDs (and idMap) during _runSyncPending(), then inside the final _serialized() block re-read _readOutboxUnlocked(), remove only the processed/permanently-rejected IDs, rewrite mapped IDs on trailing items, and preserve newly appended actions. | S | verified | yes |
| **TRAIL-06** | L2 | high | `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:15-32` (+2) | PostTourHighlightWizardSheet titleController is never wired to UI and TourDoneScreen passes localId as server trailId for free hikes | Either bind titleController to a TextFormField in _buildProposalCard or remove the dead controller; guard _openHighlightWizard (or defer highlight publishing) until an official/associated server trail ID exists. | S | verified | yes |
| **TRAIL-08** | L2 | high | `app/lib/util/gpx/watch_gpx_exporter.dart:303-315` (+2) | WatchGpxExporter ignores <rte> planned tracks, serializes XML on UI isolate, and TrailPanel fires exportAndShare unawaited without locale or error feedback | Fall back to source.rtes when source.trks yields no usable points; run buildWatchGpxXml inside compute(); await WatchGpxExporter.exportAndShare with localeCode and show an error toast on failure. | M | verified | yes |
| **WEB-05** | L5 | high | `web/src/lib/stores/trail_store.ts:32-38` | Double r.json() call in trails_index crashes with Body-already-read TypeError on HTTP errors | Replace lines 32-39 in trails_index with `await ensureOk(r); const response: ListResult<Trail> = await r.json(); return response.items;`. | S | verified | yes |
| **WEB-06** | L4 | high | `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1135-1143` (+1) | Per-fix querySourceFeatures scans run in navigate/+page.svelte before the 15m move gate | Move the shouldRunLocal check above gatherCorridorObstacles() so vector tile feature extraction only runs when a local reroute will actually execute. | S | verified | yes |
| **WEB-07** | L4 | high | `web/src/lib/components/navigation/live_elevation_sheet.svelte:354-369` (+2) | live_elevation_sheet.svelte runs O(S*N) Salvamont scan and full canvas redraw on every GPS fix | Precompute Salvamont along-track projections in a $derived keyed only on (points, isRescueMode), binary-search sliceWindow using sorted distanceM, and separate static profile rendering from the position dot or throttle redraws to >=1px movement. | M | verified | no |
| **WEB-08** | L4 | high | `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1016-1037` (+1) | Unbounded breadcrumbCoords array and full GeoJSON setData on every 5m step in navigate/+page.svelte | Thin older breadcrumb segments with Douglas-Peucker / angular tolerance once breadcrumbCoords exceeds a cap (e.g., 500 points) or split completed chunks into frozen GeoJSON features and only call setData() on the active tail. | M | verified | yes |
| **WEB-09** | L5 | high | `web/src/lib/stores/list_store.ts:12-14` (+3) | SSR cross-request store leaks in list_store, category_preference_store, and subcategory_preference_store | Guard store .set() writes and module cache updates with if (browser) in list_store.ts, category_preference_store.ts, and subcategory_preference_store.ts, relying on SvelteKit load() return data for SSR. | S | verified | no |
| **XDUP-06** | L2 | high | `app/lib/services/navigation/nav_track_progress_controller.dart:1429-1452` (+3) | Route trackers re-walk entire route polyline linearly O(N) per GPS fix (and O(B*N) for backtrack) *[include `PLAN-16` (`TrackPositionMatcher`)]* | Keep `TrackPositionMatcher` (`_globalNearest` spatial grid + binary-searched `_cumulative` window) as canonical in Dart, expose its `nearestMatch` to `NavTrackProgressController` / `computeBacktrackRoute`, and add spatial-grid + binary-search bounds to TS `RouteMapMatcher.findGlobalNearest`. | M | verified | yes |
| **XDUP-07** | L2 | high | `app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301` (+4) | SmartOutdoorPrefsStore read-modify-write race and stale field overwrite across 6 independent writers *[suprapus cu `CORE-14` și `CORE-02` (`SmartOutdoorPrefsStore`)]* | Keep `SmartOutdoorPrefsNotifier` (`smartOutdoorPrefsProvider` in `settings_tab.dart`) + a single serialized `update((current) => ...)` mutex inside `SmartOutdoorPrefsStore` (using unique `.tmp.<us>`) as the single read-modify-write coordinator for all 6 UI/service callers. | M | verified | yes |
| **XDUP-13** | L5 | high | `app/lib/util/navigation/cooperative_gps_fusion.dart:282-301` (+1) | CooperativeGpsFusion Dart vs TS drift on peer freshness window (30s + skew guard vs 12s) and fallback tether mode *[același drift ca `NAV-11`]* | Keep Dart `CooperativeGpsFusion` (`maxPeerAgeMs = 30000` aligned with live radio cadence, `stale` + `-5000ms` clock-skew guard, `peer.accuracy <= MAX_PEER_ACCURACY_M`, multi-peer `groupTether`) as canonical and port those checks/constants to `cooperative_gps_fusion.ts`. | M | verified | yes |
| **XDUP-14** | L5 | high | `app/lib/util/route/track_position_matcher.dart:225-233` (+2) | TrackPositionMatcher+MapMatcher (Dart) vs RouteMapMatcher (TS) drift on off-trail confirmation, warm window, recovery lookahead, and corridor bearing | Keep Dart `TrackPositionMatcher` + `MapMatcher` (already aligned with field-replay 3-fix canyon protection) as canonical for off-trail hysteresis, or document and synchronize `immediateOffTrailThreshold`, `warmWindow`, `recoveryLookAhead`, and corridor bearing cutoff identically across Dart and TS. | M | verified | yes |
| **XDUP-15** | L5 | high | `app/lib/util/navigation/eta_calculator.dart:266-279,459-469` (+5) | EtaCalculator & GpsPaceCoaster Dart vs TS drift on off-trail coasting suppression, pace clamp, re-anchor threshold, and Tobler floor | Keep Dart `EtaCalculator` + `GpsPaceCoaster` (5s sub-stepping, `[0.55, 1.85]` pace clamp consistent with `EtaCalculator`, 100m peak dedupe + terminal summit) as canonical, and add TS's `genuinelyOffTrail` coast guard if needed while unifying TS coaster bounds and `EtaCalculator` re-anchor/peak rules. | M | verified | yes |
| **XDUP-20** | L5 | high | `app/lib/util/navigation/off_trail_router.dart:197,426,645-651,669` (+1) | OffTrailRouter Dart vs TS algorithmic divergence (cost factors, obstacle intersection, span limit, knight-move bug) | Keep TS `off_trail_router.ts` obstacle/cliff midpoint checks (`eleMid` + `segmentHitsObstaclesXY` + `8m` obstacle cell floor + bounded span) as canonical safety baseline, fix the `sMid2` (`e1` vs `mid`) + `(1,1)` diagonal check in Dart `off_trail_router.dart`, and synchronize `pathCostFactor` and `shortestSafe` weights. | L | verified | yes |
| **CORE-02** | L5 | medium | `app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301` (+4) | SmartOutdoorPrefsStore lacks process-wide write serialization and reuses a fixed .tmp file, causing lost updates across writers | Serialize `update(transform)` inside `SmartOutdoorPrefsStore` with a single FIFO `_opQueue` (mirroring `LiveOutboxStore._serialized`) and use a unique temp filename (or serialized write queue) so all `load -> transform -> save` cycles execute atomically in order. | S | verified | yes |
| **CORE-03** | L5 | medium | `app/lib/main.dart:1060-1080` (+3) | SunModeNotifier (async JSON file) and themeModeProvider (sync ObjectBox) split theme state and flash wrong theme on cold start | Pre-load `SmartOutdoorPrefsStore` (or read `sunModeEnabled` synchronously before `runApp`, or store `sunModeEnabled` on `LocalSettingsEntity` / inject initial `SmartOutdoorPrefs` via `ProviderScope.overrides` alongside `WelcomeSeenStore`). | S | verified | yes |
| **CORE-05** | L3 | medium | `app/lib/store/local_trail_store.dart:1-2288` | God file app/lib/store/local_trail_store.dart (2,288 lines) mixes 5 distinct domains | Split along the file's existing section seams and re-export from `local_trail_store.dart` as a barrel so existing imports remain unchanged: 1. `app/lib/store/local_trail_decisions.dart` (lines 69-405: enums `LocalSaveMode`, `ServerDeleteOutcome`, `DrainFailureOutcome`, and pure predicates/resolvers `resolveLocalSaveMode*`, `resolveServerDeleteOutcome`, `isDrainDue`, `hasKeylessPendingWaypoint`, `resolveDrainFailureOutcome`). 2. `app/lib/store/local_trail_writes.dart` (lines 406-1135: `saveNewLocalTrail`, `persistDraftThenClearSession`, `promoteDraftToPending`, `updateLocalTrail`, `applyNetworkEditToLocalRow`, `applyServerTrailToLibraryRow`, `deleteLocalTrailRow`, `retireUploadedLocalTrail`). 3. `app/lib/store/local_trail_queries.dart` (lines 1137-1452: `readLocalTrail`, `readOwnLocalTrail`, `readLocalTrailServerId`, `isLiveCaptureRow`, `isOwnLiveCapture`, `isOwnDraftRow`, `readOwnLocalTrails`, `countUnsyncedTrails`, `unsyncedLocalIds`, `selectDrainCandidates`). 4. `app/lib/store/local_trail_drain_bookkeeping.dart` (lines 1454-1929: `ensurePendingServerIds`, `remint*PendingServerId`, `mark*PhotoUploaded`, `isLocalPhotoOnServer`, `writeServer*Id`, `markTrailUploading`, `revertTrailUploadingToPending`, `recordDrainFailure`, `resetDrainBackoff`). 5. `app/lib/store/guest_trail_store.dart` (lines 36-68 and 1930-2288: `kGuestPhotoBucket`, `resolveGuestPhotoBucket`, `isGuest*`, `guestLocalIdsReleasedFromOtherAccount`, `readGuestLocalTrail*`, `deleteGuestLocalTrailRow`, `releaseUnsynced*`, `reassignGuest*`). | M | verified | yes |
| **CORE-08** | L2 | medium | `app/lib/components/me/massif_catalog.dart:9-60` (+2) | kDefaultRomanianMassifs (empty anchors, drifted names) duplicates and drifts from kDefaultRomaniaMassifs | Remove `kDefaultRomanianMassifs` and have `massifCatalogProvider` delegate to `loadMassifs()`, using `kDefaultRomaniaMassifs` as the single fallback catalog everywhere. | S | verified | no |
| **CORE-10** | L4 | medium | `app/lib/services/journal/my_hikes_repository.dart:48-61` (+1) | MyHikesRepository executes N+1 ObjectBox queries and synchronous GPX XML parsing per local trail | Query `TrailEntity` once with the same predicates in `MyHikesRepository` (or return `(Trail, TrailEntity)` / needed columns from a dedicated store query) so no second per-row query is needed, and move GPX XML parsing off the UI isolate when tracks lack encoded polylines. | M | verified | no |
| **CORE-12** | L2 | medium | `app/lib/util/emergency/gsm_viewshed.dart:103-124` (+3) | 4 duplicated private _haversineM and 3 duplicated _bearingDeg helpers in util/emergency and util/live | Extract shared pure `haversineMetersRaw(lat1, lon1, lat2, lon2)` and `bearingDeg(lat1, lon1, lat2, lon2)` into `app/lib/util/geo/geo_math.dart` and reuse across `gsm_viewshed.dart`, `rescue_coordinates.dart`, `salvamont_resolver.dart`, and `exif_photo_verifier.dart`. | S | verified | yes |
| **CORE-14** | L2 | medium | `app/lib/theme/outdoor_tokens.dart:219-252` (+4) | 5 duplicated SmartOutdoorPrefsStore hydration/write-chain implementations fail to invalidate sibling consumers on write *[suprapus cu `XDUP-07`]* | Consolidate all `SmartOutdoorPrefs` reads/mutations into a single `smartOutdoorPrefsProvider` (in `app/lib/provider/` rather than inside `components/route_planner/settings_tab.dart`), and derive `sunModeProvider`, `wifiAutoDownloadSavedProvider`, `fitnessPaceProvider`, etc. via `ref.watch(smartOutdoorPrefsProvider.select(...))` or delegate updates through that single notifier. | M | verified | yes |
| **CORE-21** | L5 | medium | `app/lib/provider/trail/trail_sync_provider.dart:1632-1657` (+1) | TrailSync.deleteUnsynced omits localTrailProvider(localId) invalidation on the signed-in delete path | Add `ref.invalidate(localTrailProvider(localId));` and `ref.invalidate(ownLiveCaptureProvider(localId));` right after `ref.invalidate(trailLibraryProvider);` in `deleteUnsynced`. | S | verified | no |
| **GO-01** | L3 | medium | `db/routes/trail_live.go:1-2238` | God file db/routes/trail_live.go (2238 lines) mixes 6 independent domains and handlers | Split db/routes/trail_live.go by domain inside package routes (0 behavior change): - db/routes/trail_live.go (lines 1-289, 425-619, 2022-2068): TrailLiveHandler, NewTrailLiveHandler, RegisterTrailLiveRoutes, request/validation guards, queryLiveSnapshotFromStore, Heartbeat, ClearHeartbeat, TrailSummary, Stream. - db/routes/trail_live_reports.go (lines 29-59, 76-98, 291-360, 621-977): reportCategories, allowedReportVotes, TrailReportDto, reportPhotoURLs, toTrailReportDto, parseCreateReportPayload, CreateReport, VoteReport, applyReportVote. - db/routes/trail_live_sos.go (lines 61-72, 100-131, 362-423, 451-471, 979-1808): SosAlertDto, PushTargetDto, toSosAlertDto, sosRecordLastSeen, loadActiveRespondersMap, publicSosRateLimit, reservePublicSosRateLimit, CreateSos, GetSosStatus, sosTombstoneExistsForClientID, selectSosPushTargetsFromStore, UpdateSos, RespondSos, recomputeSosResponderStats, broadcastSosRecord. - db/routes/trail_live_push.go (lines 1810-2020): PushSubscribe, PushUnsubscribe, ReportStalePushEndpoints. - db/routes/trail_live_gc.go (lines 2070-2238): pushSubscriptionMaxIdle, purgeIdlePushSubscriptions, purgeDisallowedPushSubscriptions, RunTrailLiveGC. | M | verified | yes |
| **GO-02** | L3 | medium | `db/services/trailmerge/service.go:1-1642` (+2) | Large files trailmerge/service.go (1642), trail_highlights.go (1380), and memory_store.go (1339) lack domain file boundaries | - db/services/trailmerge/: split into types.go (22-151), target_selection.go (281-609), suggest.go (153-177, 611-1166, 1459-1523), merge.go (179-279, 1168-1457, 1525-1642). - db/routes/trail_highlights.go: move EXIF/PNG/WebP stripping (1213-1380) to db/util/image_exif_strip.go and GPX proximity verification (364-474) to db/routes/trail_highlights_geo.go. - db/services/live/memory_store.go: split by lock domain into memory_store.go (1-527, presence+grid), memory_store_groups.go (529-879, corridor LRU+groups+watch), memory_store_reports_sos.go (881-1112), memory_store_push.go (1114-1339). | M | verified | yes |
| **GO-04** | L4 | medium | `db/routes/trail_live_watch.go:35-66` (+1) | watchEtaByTokenH global map in trail_live_watch.go leaks memory and LeaveGroup omits cleanup | Move watch ETA state onto LiveMemoryStore's group bucket (CachedGroup) or add a GC sweep in cleanTrailGroupsGC / SweepGroupsGC and call deleteWatchEtaState in LeaveGroup when revoking the watch token. | S | verified | yes |
| **GO-05** | L5 | medium | `db/routes/trail_live_store_bridge.go:190-271` (+1) | HydrateLiveMemoryStore swallows all SQLite errors and marks store permanently hydrated | Return non-sql.ErrNoRows errors from HydrateLiveMemoryStore (handling missing optional tables gracefully only if collection lookup fails) so EnsureHydrated retries on transient failures. | S | verified | yes |
| **GO-06** | L4 | medium | `db/services/live/memory_store.go:464-527` (+1) | CountActiveNearbyUsers allocates full trail bbox grid slice and projects every candidate across full polyline per heartbeat | Precompute and cache the deduplicated corridor cell set (or simplified corridor + cell set) inside PutTrailCorridor (plus negative-caching empty/missing trailIDs with a short TTL or invalidation hook). | M | verified | yes |
| **GO-08** | L4 | medium | `db/routes/trail_live.go:2078-2154` (+1) | purgeIdlePushSubscriptions defeats last_seen index with COALESCE and performs N+1 queries; purgeDisallowedPushSubscriptions scans full table every 2 min | Query `last_seen < {:cutoff}` directly (migration 1793610000 already backfilled last_seen), batch DELETEs in ReportStalePushEndpoints/purgeIdlePushSubscriptions inside a transaction, and run purgeDisallowedPushSubscriptions on startup/hourly rather than every 2 minutes. | S | verified | yes |
| **GO-09** | L4 | medium | `db/routes/trail_leaderboard.go:179-188` (+1) | TrailLeaderboard XML-parses the full trail GPX from disk and loads all verified summit_logs on every request | Cache the derived summit coordinate per trailID (e.g. in LiveMemoryStore or a bounded LRU invalidated on trail update) and push month date bounds / friend author IN(...) filters into the SQL query. | M | verified | no |
| **GO-10** | L4 | medium | `db/routes/trail_highlights.go:379-452` (+1) | GetTrailHighlights loads unbounded tips per trail into RAM and evaluateTrailGpsVerification XML-parses GPX on every write | Prefer trails.polyline (via resolveTrailCorridorCached) before GPX fallback in loadTrailTrackCoords, and bound tips per highlight in SQL using ROW_NUMBER() OVER (PARTITION BY highlight_id ORDER BY upvotes DESC, created DESC). | M | verified | yes |
| **GO-11** | L4 | medium | `db/services/trailmerge/service.go:659-668` (+3) | trailmerge/service.go performs O(n^2) redundant GPX/polyline loads in manual selection and N+1 SQL queries | Pass cached coordsByTrailID into geometryWarnings (returning from chooseTargetTrail), batch trail_share/actor lookups with FindRecordsByIds, and move FindCollectionByNameOrId outside loops using FindCachedCollectionByNameOrId. | M | verified | no |
| **GO-13** | L4 | medium | `db/services/env/firms_ingestor.go:108-119` (+1) | FIRMS wildfire sync deduplicates detections in O(n^2) Haversine and loads full public trail records every 30 min | Bucket FIRMS detections into a ~500m grid map (matching live.GridCellKey) for O(1) neighbor dedup, and query only `SELECT id, polyline FROM trails WHERE public = TRUE AND polyline != ''` in LoadPublicTrailCorridors. | S | verified | no |
| **GO-15** | L2 | medium | `db/routes/trail_highlights.go:1213-1380` (+1) | Duplicated EXIF/metadata stripping in trail_highlights.go vs db/util/image_exif_strip.go | Extend util.StripImageMetadata (or add util.StripImageMetadataWithOptions(raw, maxBytes, allowPNG, verifyDecode)) in db/util/image_exif_strip.go and remove the duplicate JPEG/WebP parsers from trail_highlights.go. | S | verified | yes |
| **GO-18** | L2 | medium | `db/routes/account.go:102-162` (+2) | Duplicated sliding-window rate limiters in account.go and device_session.go, plus sidecar sync.Map in trail_highlights.go | Reuse live.SlidingWindowLimiter (adding an optional now func or using Check/Peek with injected clock) for accountDeleteRateLimiter and deviceSessionFailLimiter, and add HighlightsRead/ReadIP/Write/Vote directly onto live.LiveRateLimiterSet. | S | verified | yes |
| **MAP-01** | L5 | medium | `app/lib/components/base/trail_map.dart:109-149` (+3) | TrailMap.build synchronously decodes/encodes ~270 KB style JSON three times on every rebuild | Cache the rewritten styleJson and parsed overlayAttributions in _TrailMapState keyed by (identical/equality of baseJson, proxyBaseUrl, brightness), only recomputing inside a memoized helper or ref.listen when inputs change, and pass a flag/mutate-in-place option to rewriteStyleForProxy so it does not double-serialize an already freshly decoded Map. | S | verified | yes |
| **MAP-02** | L4 | medium | `app/lib/components/map/route_segment_layer.dart:63-85` (+2) | RouteSegmentLayer.update skips re-adding source and layers on a new StyleController after style swap | Change `if (!_added)` at route_segment_layer.dart:84 to `if (!_added \|\| !identical(style, _style))` (matching TrailViewLayer.update at trail_view_layer.dart:240-247) so any fresh StyleController re-adds the source and six layers. | S | verified | yes |
| **MAP-04** | L5 | medium | `app/lib/routes/settings_offline_regions_screen.dart:1475-1481` (+3) | MassifPacksSection recomputes massif estimates and trail/region matches for all 32 cards on every build *(Parțial — exclus: Recomputes for 'all 32 cards on every build' — ListView.separated lazily invokes itemBuilder only for visible cards in the horizontal viewport, not all 32.)* | Pre-index trails-by-massif once when (trails, massifs) identity changes, and memoize per-massif (estimate, isReady) keyed by (trails, regions, downloadedIds, profile) rather than recomputing inside itemBuilder. | M | verified | yes |
| **MAP-05** | L4 | medium | `app/lib/routes/settings_offline_regions_map_screen.dart:75-84` (+1) | SettingsOfflineRegionsMapScreen never resets _polygonAdded on style reload, dropping region outline on theme change | Track `ml.StyleController? _polygonStyle` instead of `bool _polygonAdded` (or reset `_polygonAdded = false` whenever `!identical(style, _style)` inside `onStyleLoaded` before calling `_maybeDrawPolygon()`). | S | verified | no |
| **MAP-07** | L4 | medium | `app/lib/routes/map_screen.dart:627` (+2) | MapScreen.build mutates controller/sheet fields directly and rebuilds unclustered markers on every rebuild | Move the hibernation reset into `ref.listen(navScreenVisibleProvider, ...)` and memoize `unclusteredMarkers` on `(features, trails, categories, subcategories, primaryColor)`. | S | verified | yes |
| **MAP-08** | L5 | medium | `app/lib/services/tile_proxy_server.dart:169-177` (+3) | TileProxyServer scans regions and calls existsSync per tile request, lacks cache invalidation, and catchError can double-write headers | Expose `invalidateRegion(String? filePath)` on TileProxyServer and invoke it from TileRepositoryStatus/TileRepositoryManager on download completion and deletion; use async `File.exists()`; reuse a single shared `HttpClient` with `connectionTimeout`; guard `catchError` with a response-written flag or try/catch around `statusCode`. | M | verified | yes |
| **MAP-09** | L1 | medium | `app/lib/services/massif_offline_pack_service.dart:397` (+4) | offlineIncludeHighlights toggle and MassifOfflinePackService.downloadHighlights are write-only / unwired | Wire a real highlights-cache fetcher into MassifOfflinePackService.downloadHighlights at both production instantiation sites (settings_offline_regions_screen.dart:1414 and trail_getting_there_card.dart:103), or remove the dead toggle until highlights offline caching exists. | M | verified | yes |
| **MAP-11** | L1 | medium | `app/lib/provider/map_style_json_provider.dart:147-156` (+2) | withTerrain is flag-dead in production because mapStyleJson gates it behind kTerrain3dSupported == false | Remove the outer `if (kTerrain3dSupported)` guard in `map_style_json_provider.dart` (watching `map3dProvider` directly so `withTerrain(..., terrainSupported: kTerrain3dSupported)` applies the 2.5D hillshade exaggeration when 3D mode is enabled), or remove `withTerrain` if hillshade exaggeration is unwanted. | S | verified | yes |
| **MAP-14** | L2 | medium | `app/lib/routes/settings_offline_regions_screen.dart:1329-1453` (+3) | Massif download orchestration and _NoopTrailDownloader stub duplicated between SettingsOfflineRegionsScreen and TrailGettingThereCard, with profile drift | Make `estimateMassifPack` and `isMassifReadyOffline` static/pure functions (or make `trailDownloadService` optional on `MassifOfflinePackService` for estimation), and extract a shared Riverpod massif-download controller/provider that reads `OfflineDownloadProfile` from `SmartOutdoorPrefsStore`. | M | verified | yes |
| **MAP-15** | L2 | medium | `app/lib/routes/settings_offline_regions_screen.dart:1316-1327` (+2) | Romanian diacritic stripping duplicated in 7 places across map, offline, and route files *[suprapus cu `XDUP-12` și `PLAN-20`]* | Consolidate into one `stripRomanianDiacritics` / `stripDiacritics` helper in `app/lib/util/format.dart` (or a small text util) and call it from all 7 sites. | S | verified | yes |
| **MAP-18** | L3 | medium | `app/lib/routes/map_screen.dart:106-1805` (+1) | God file map_screen.dart (1851 lines, 932-line build) mixes map events, GPS seed, model mappers, sheet UI, and overlays | Extract the 5 focused files along the exact seams above, leaving MapScreen as a ~500-line coordinator between TrailCollectionMap, cluster/trail providers, and the extracted child widgets. | L | verified | yes |
| **MAP-19** | L3 | medium | `app/lib/routes/settings_offline_regions_screen.dart:52-1314` (+1) | God file settings_offline_regions_screen.dart (1712 lines) embeds the 396-line MassifPacksSection and region tile builders | Extract those 3 cohesive components along the line seams above so massif packs, region package cards, and the profile/disk-usage cards can be tested and modified independently. | M | verified | yes |
| **MAP-21** | L5 | medium | `app/lib/util/map/trail_flyover_controller.dart:227-256` | TrailFlyoverController._smoothedBearingAt scans _vertices from index 0 on every animation frame | Binary-search the first index where `_vertices[i + 1].cumDistM > winStart` before starting the window loop. | S | verified | yes |
| **MAP-22** | L4 | medium | `app/lib/services/massif_offline_pack_service.dart:449-465` (+2) | _prepareTrailsForProfile strips waypoint photo names, overwriting ObjectBox waypoint photos when includePhotos is false | Add an `includePhotos` flag on `TrailDownloadService.downloadTrail` / `downloadBatch` to skip photo HTTP downloads without stripping `trail.photos` / `waypoint.photos` on the persisted model, and carry forward existing `waypointEntity.localPhotos` inside the transaction when skipping. | S | verified | yes |
| **MAP-24** | L4 | medium | `app/lib/routes/map_screen.dart:423-456` (+1) | trailPolylineProvider future lacks onError handler in MapScreen._selectTrail and ProfileTrailMapScreen._selectTrail | Add `onError: (Object e, StackTrace _) => debugPrint(...)` to both `trailPolylineProvider(trailId).future.then(...)` chains. | S | verified | yes |
| **NAV-01** | L5 | medium | `app/lib/routes/navigation_screen.dart:733-734` (+4) | Double listener registration on liveTrackMeters and etaListenable runs lock-screen ref.reads and voice/climb ticks twice per GPS fix | Attach _syncSwitchedManeuverIndex, _lockScreenSyncListener, and _onProgressVoiceTick only to _trackProgress.etaListenable (updated once at the end of applyNavMatchDetail after _lastMatchedAlongTrackM is committed), and cache current Trail? / currentManeuverIndex instead of calling ref.read(_navProviderInstance) inside _syncLockScreenSnapshot. | S | verified | yes |
| **NAV-04** | L2 | medium | `app/lib/routes/navigation_screen.dart:1131-1190` (+3) | Barometer DEM anchoring happens after NavFixPipeline reads baroAltitudeM, and >10s baro dropout skips WeightedGpsAltitudeFilter | Anchor _demGrid -> _statsNotifier.onTerrainElevation before _fixPipeline.onPosition (or before reading _fusedAltitudeM when pos.accuracy <= maxAnchorAccuracyM), and change line 333 to `useGpsEwma: !_baro.hasBaro(fix.time)`. | S | verified | yes |
| **NAV-05** | L5 | medium | `app/lib/util/navigation/backtrack_route.dart:68-96` (+3) | computeBacktrackRoute allocates full breadcrumb O(B) and linear-scans all n trail segments O(k*n) on UI isolate per off-trail trigger/reroute | Iterate breadcrumb backward directly (stopping once cumDistM > maxBackM without copying earlier points) and pass `_trackMatcher?.matchDetailed(Geographic(lat: lat, lon: lon))?.crossTrackMeters ?? _crossTrackToTrailM(lat, lon)` as crossTrackM. | S | verified | yes |
| **NAV-07** | L5 | medium | `app/lib/routes/navigation_screen.dart:4038-4061` | PeakFinderSheet initial open runs synchronous 720-ray DEM computePanorama on UI isolate despite computePanoramaInBackground helper right below | Initialize the panorama ValueNotifier with a lightweight empty/placeholder HorizonPanorama (or compute via computePanoramaInBackground immediately before/as the sheet opens) instead of blocking the UI thread with synchronous computePanorama. | S | verified | yes |
| **NAV-08** | L2 | medium | `app/lib/routes/navigation_screen.dart:987-988` (+2) | SmartOutdoorPrefsStore concurrent un-reloaded saves and missing smartOutdoorPrefsProvider invalidation in _toggleVoiceCoach | Route both NavigationScreen preference updates through a serialized read-modify-write helper that loads latest prefs from _outdoorPrefsStore before applying the toggle, awaits save(), invalidates smartOutdoorPrefsProvider, and relies on smartOutdoorPrefsProvider hydration instead of duplicate _loadOutdoorPrefs(). | S | verified | yes |
| **NAV-11** | L4 | medium | `app/lib/util/navigation/cooperative_gps_fusion.dart:282-286` (+1) | CooperativeGpsFusion peer freshness window drifted 2.5x between Dart (30s) and TypeScript (12s) while GroupConsensusGuard exists only in Dart *[același drift ca `XDUP-13`]* | Align MAX_PEER_AGE_MS / maxPeerAgeMs (e.g. both 30_000 ms for BLE/radio intervals or both 12_000 ms if intentional) and document any deliberate mobile/web difference alongside the constant. | S | verified | yes |
| **OPS-04** | L1 | medium | `app/pubspec.yaml:95-100` | Dead asset directory `assets/images/carpathians/` (~2.18 MB) bundled in `app/pubspec.yaml` | Remove `- assets/images/carpathians/` from `app/pubspec.yaml` and delete `app/assets/images/carpathians/` if curated photos are served from PocketBase. | S | verified | yes |
| **OPS-10** | L1 | medium | `deploy/nginx.trasee.conf:24-36` (+1) | Dead/drifted reverse proxy config `deploy/nginx.trasee.conf` alongside canonical `deploy/Caddyfile` | Delete `deploy/nginx.trasee.conf` if Caddy is canonical, or align it with `deploy/Caddyfile` (disable `ssl_early_data`, add `real_ip_header CF-Connecting-IP`, add `X-Min-App-Version`). | S | verified | no |
| **OPS-12** | L2 | medium | `scripts/build_salvamont_ro.py:66-72` (+4) | Five duplicated Haversine distance functions across `scripts/` with inverted parameter orders *[agregat în `XDUP-11`]* | Extract a single `haversine_meters(lat1, lon1, lat2, lon2)` (and optional `haversine_lonlat`) into `scripts/_common.py` and import it. | S | verified | yes |
| **OPS-15** | L2 | medium | `scripts/enrich_trail_photos_commons.py:113-125` (+3) | Duplicated Romanian diacritic folding across 4 scripts with inconsistent normalization *[agregat în `XDUP-11`]* | Consolidate a single `fold_diacritics()` in `scripts/_common.py` using NFKD decomposition. | S | verified | yes |
| **OPS-16** | L2 | medium | `scripts/enrich_trail_photos_commons.py:610-686` (+2) | Duplicated PocketBase auth and HTTP/multipart upload boilerplate across 3 scripts | Share a small PocketBase stdlib client helper (`json_request`, `authenticate_pocketbase`, `multipart_patch`) in `scripts/_pb_client.py`. | M | verified | no |
| **OPS-18** | L2 | medium | `db/Dockerfile:1-15` (+3) | Duplicate drifted Dockerfiles (`db/Dockerfile` vs `deploy/Dockerfile.db`, `web/Dockerfile` vs `deploy/Dockerfile.web`) | Unify into a single `db/Dockerfile` and `web/Dockerfile` (using build-args or multi-stage targets if VPS needs host-free builds), and point `deploy/docker-compose.prod.yml` at them. | M | verified | no |
| **OPS-19** | L3 | medium | `scripts/extract_romania_peaks.py:210-225` (+1) | Curated Carpathian summit coordinates drift up to 2.6 km between `extract_romania_peaks.py` and `extract_romania_cell_towers.py` | Share a single verified summit table in `scripts/` (or have `extract_romania_cell_towers.py` import summit coordinates from `extract_romania_peaks.py`). | S | verified | yes |
| **OPS-21** | L3 | medium | `scripts/extract_romania_cell_towers.py:356-360` (+3) | `extract_romania_cell_towers.py` `--online` vs `--pbf` modes diverge on peak threshold, area huts, and Overpass fallback | Unify the landmark elevation threshold (`>= 350` or parameter), handle `classify_osm_landmark` in `EmergencyHandler.area()`, and align QLever/Overpass failover with `build_salvamont_ro.py`. | M | verified | yes |
| **OPS-25** | L3 | medium | `docker-compose.yml:18-19` (+3) | Config drift between `docker-compose.yml` and `deploy/docker-compose.prod.yml` | Bind `127.0.0.1:7700:7700` in root `docker-compose.yml` too, use `/api/v1/health` in the web healthcheck, and document `BODY_SIZE_LIMIT`/memory overrides in `.env.example`. | S | verified | no |
| **OPS-26** | L3 | medium | `.github/workflows/android_apk.yaml:44-46` (+4) | Mobile release workflows collide on `ios-latest` tag, diverge on build numbers, and hardcode stale `altstore.json` description | Use a dedicated tag or single combined `mobile-latest` release job (or `app-latest` tag), derive `BUILD` from `BASE_BUILD` or commit count (`git rev-list --count HEAD`), and read release notes from `CHANGELOG.md` or git log instead of hardcoding `ios_ipa.yaml:70`. | M | verified | no |
| **OPS-27** | L4 | medium | `scripts/unpublish_long_trails.py:112-125` (+1) | `unpublish_long_trails.py` lacks `--max-hours > 0` validation (`--max-hours 0 --apply` unpublishes all OSM trails) | Validate `if not math.isfinite(args.max_hours) or args.max_hours <= 0: parser.error('--max-hours must be positive')` and add a unit test. | S | verified | no |
| **OPS-29** | L4 | medium | `.github/workflows/web.yaml:14-46` (+1) | `.github/workflows/web.yaml` uses mutable `npm install` (`make web-install`) and lacks `concurrency` and `permissions` | Use `npm --prefix web ci` in `web.yaml` (or add `web-ci: cd web && npm ci` in `Makefile`), and add `concurrency` + `permissions: contents: read` to `web.yaml` and `go.yml`. | S | verified | no |
| **OPS-30** | L4 | medium | `deploy/Dockerfile.db:4-12` (+3) | `deploy/Dockerfile.db` and `db/Dockerfile` download `curl` & `pmtiles` without SHA256 verification and run as root | Pin SHA256 checksums for `static-curl` and `go-pmtiles` downloads (`sha256sum -c`) and add a non-root `USER` in `Dockerfile.db`/`Dockerfile.web` (ensuring volume ownership compatibility). | S | verified | no |
| **OPS-31** | L5 | medium | `.github/workflows/app_ci.yaml:3-15` (+2) | CI workflows miss `contracts/**`, `fixtures/gpx-corpus/**`, and `db/**` path triggers | Add `'contracts/**'` to `paths:` in `app_ci.yaml`, `go.yml`, and `web.yaml`; add `'fixtures/gpx-corpus/**'` and `'db/**'` to `web.yaml` `paths:`. | S | verified | yes |
| **OPS-32** | L5 | medium | `.github/workflows/scripts.yml:3-15` (+1) | `.github/workflows/scripts.yml` skips runs when generated `web/`/`app/` data JSONs change and runs no Python lint/syntax check | Add `web/src/lib/data/salvamont_ro.json`, `app/assets/data/salvamont_ro.json`, `web/static/data/romania_*.json`, and `app/assets/data/romania_*.json` to `scripts.yml` `paths:`, pin Python via `actions/setup-python@v5`, and add `python3 -m compileall -q scripts`. | S | verified | yes |
| **OPS-34** | L5 | medium | `.github/workflows/app_ci.yaml:42-48` (+2) | No CI drift check for committed generated files (`*.g.dart`, `*.freezed.dart`, `app_localizations*.dart`, OpenAPI spec) | Add a CI drift job/step running `flutter gen-l10n && dart run build_runner build --delete-conflicting-outputs && git diff --exit-code` in `app_ci.yaml` (or a dedicated lightweight job) and `npm --prefix web run openapi:generate` in `web.yaml`. | M | verified | yes |
| **PLAN-04** | L4 | medium | `app/lib/util/route/segment.dart:84-122` (+1) | Inserting an anchor on a routed segment discards Valhalla trace-attributes spans and segment duration | Call _cancelSegmentFetchesForKey(key) in insertAnchorOnSegment, call _resolveTraceAttributes for both halves when targetSegment.state == SegmentState.routed, and apportion targetSegment.durationSeconds by polyline length ratio. | S | verified | yes |
| **PLAN-05** | L4 | medium | `app/lib/routes/trip_assistant_screen.dart:54-62` (+2) | TripAssistantScreen omits user fitnessPaceProvider and terrainDemGrid from TripAssistantScorer.evaluate | Watch fitnessPaceProvider in TripAssistantScreen, pass paceLevel into TripAssistantQuery / evaluate, pass ref.read(tileProxyServerProvider)?.terrainDemGrid as dem, and trigger evaluation in an event handler rather than recomputing inside build(). | S | verified | yes |
| **PLAN-06** | L3 | medium | `app/lib/routes/route_planner_screen.dart:105-1860` | God file route_planner_screen.dart (1860 lines) mixes MapLibre orchestration, POI/TrailView overlays, off-grid modals, and analytics | Split along 4 concrete seams: 1. app/lib/components/route_planner/planner_poi_controller.dart — lines 140-153, 937-1194 (_selectedPoiCategories, _allViewportPois, _visiblePois, _selectedPoi, _discoveredWaterById, _syncPoiLayer, _queryPoisForCurrentViewport, _includePoiOnRoute). 2. app/lib/components/route_planner/planner_trail_view_controller.dart — lines 155-160, 1196-1398 (_trailViewLayer, _showTrailView, _queryTrailViewForCurrentViewport, _openPlannerTrailViewHit, _buildTrailViewToggle). 3. app/lib/components/route_planner/planner_off_grid_coordinator.dart — lines 124-136, 301-385, 440-480 (_retryAttempted, _blockedNotified, _offGridSheetOpen, _openOffGridSheetForSegment). 4. app/lib/components/route_planner/route_intelligence_bar.dart — lines 270-299, 1400-1461, 1650-1860 (_collectOrderedSpans, _openWeatherSheet, _RouteIntelligenceBar). Keep map host, edit-mode lifecycle, search/undo/redo/finish actions in route_planner_screen.dart (~650 lines). | L | verified | yes |
| **PLAN-07** | L3 | medium | `app/lib/provider/route_anchor_provider.dart:19-1837` | God file route_anchor_provider.dart (1837 lines) bundles state/stats models, 4 async request pipelines, nearest-trail snapping, and anchor graph mutations | Split along 4 concrete seams: 1. app/lib/provider/route_anchors_state.dart — lines 19-180 (kLoopClosedThresholdMeters, isRouteLoopClosable, RouteAnchorsState, AnchorRouteStats). 2. app/lib/services/route_segment_resolver.dart — lines 196-216, 231-645, 994-1023, 1294-1302 (unified CancelToken+generation helper for route/height/trace-attributes/reverse-geocode and _inferSpansForSegment). 3. app/lib/services/route_snap_helper.dart — lines 780-932 (routeSegmentToNearestTrail, _snapViaTraceAttributes, _findNearestRoutedPolylinePoint). 4. Keep anchor-graph mutations, constraint updates, and undo/redo in app/lib/provider/route_anchor_provider.dart (~600 lines) delegating network resolution to RouteSegmentResolver. | L | verified | yes |
| **PLAN-10** | L4 | medium | `app/lib/routes/route_planner_screen.dart:153-154` (+2) | Planner POI query drops offline Salvamont/peaks below zoom 11.5, ignores category filter, and leaks _discoveredWaterById | Let queryViewport handle zoom < kMinOverpassZoom (offline bundled POIs only), pass _selectedPoiCategories when non-empty (or query water separately for RouteAlertsBanner along route bounds), and cap/prune _discoveredWaterById or query cached water cells for route bounds. | M | verified | yes |
| **PLAN-11** | L2 | medium | `app/lib/services/route_weather_timeline_service.dart:291` (+2) | RouteWeatherTimelineService has an unbounded _memoryCache and performs synchronous file I/O on the UI isolate | Evict expired entries and enforce _maxCacheEntries on _memoryCache (matching _writeDiskCache), switch to async await file.exists() / readAsString() / writeAsString() / rename(), and share a Riverpod provider instance across RouteWeatherStrip. | S | verified | yes |
| **PLAN-12** | L2 | medium | `app/lib/routes/multi_day_planner_screen.dart:213-235` | MultiDayPlannerScreen.build() synchronously runs track extraction, DP splitting, and sunset calculation on every slider tick | Cache extracted trackPoints in state (recomputing only when segments change), recompute MultiDayStageSplitter.split on parameter change (or onChangeEnd for the slider), and keep Scaffold outside the TabController. | M | verified | yes |
| **PLAN-13** | L2 | medium | `app/lib/routes/route_planner_screen.dart:486-502` (+2) | RoutePlannerScreen.build() and RouteAlertsBanner.build() recompute route analytics and O(E*W) dry-stretch checks on every UI tap | Memoize intelligenceReport/orderedSpans/dualDifficulty via derived Riverpod providers keyed on (segments, travelProfile, fitnessPace), and cache maxDryM in _RouteAlertsBannerState.didUpdateWidget instead of computing in build(). | M | verified | yes |
| **PLAN-14** | L2 | medium | `app/lib/services/planner_poi_service.dart:147-176` (+1) | PlannerPoiService uses O(N^2) POI deduplication and reads up to 36 disk cache files sequentially per camera pan | Add a bounded in-memory LRU map of decoded Overpass cells, batch missing cell reads with Future.wait, and bucket deduplicatePlannerPois by ~40m spatial grid cells before distance checks. | M | verified | yes |
| **PLAN-15** | L2 | medium | `app/lib/routes/route_planner_screen.dart:1311-1321` | _queryTrailViewForCurrentViewport fires up to 10 sequential HTTP awaits inside a loop | Dispatch fetchHighlights and fetchTrailView across trailIds.take(5) concurrently via Future.wait. | S | verified | yes |
| **PLAN-17** | L4 | medium | `app/lib/provider/route_anchor_provider.dart:1432-1582` | RouteAnchors leaks in-flight segment requests and bookkeeping map entries on delete, reorder, reverse, and clear | Call _cancelSegmentFetchesForKey for dropped segment keys in deleteAnchor and reorderAnchors, and call _cancelPendingSegmentFetches() in deleteAllAnchors and reverseRoute. | S | verified | yes |
| **PLAN-18** | L3 | medium | `app/lib/util/route/segment.dart:127-150` (+3) | Equirectangular point-to-segment projection duplicated across 4 owned route files *[suprapus parțial cu `XDUP-02`]* | Extract a shared projectPointOntoSegment helper returning ({double lat, double lon, double t, double crossTrackM}) in util/geo/ and call it from all four sites. | S | verified | yes |
| **PLAN-19** | L3 | medium | `app/lib/util/route/route_intelligence_analyzer.dart:241-250` (+3) | Four divergent ETA formulas across route intelligence, multi-day splitter, trip assistant, and valhalla fallback | Extract a shared mountainMovingDurationSeconds helper (with optional cycling flag, elevation gain/loss, and FitnessPaceLevel) in util/route/ or eta_calculator.dart and reuse it across all three analyzers. | S | verified | yes |
| **PLAN-20** | L3 | medium | `app/lib/util/route/trip_assistant_scorer.dart:671-681` (+1) | Romanian diacritic stripping duplicated in trip_assistant_scorer.dart and multi_day_planner_screen.dart *[suprapus cu `MAP-15` și `XDUP-12`]* | Consolidate into one shared foldRomanianDiacritics helper (e.g., in util/format.dart) and call it from TripAssistantScorer and MultiDayPlannerScreen. | S | verified | yes |
| **PLAN-21** | L4 | medium | `app/lib/components/route_planner/travel_profile_sheet.dart:40-53` (+1) | showTravelProfileSheet shows hardcoded English bucket labels and descriptions instead of localized strings | Resolve AppLocalizations.of(context) inside showTravelProfileSheet (with fallback to bucket.label/description if null in headless tests) and pass bucket.localizedLabel(l10n) and bucket.localizedDescription(l10n). | S | verified | no |
| **SAFE-01** | L4 | medium | `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:443-459` (+2) | MountainMotionPlugin.kt wakeSentinelMode leaves accelerometer unbatched forever after step_wake | In onSensorChanged when wakeSentinelMode triggers (line 670), call `sensorManager?.let(::unregisterAccelSafe)` and `startStepMonitoringInternal()` (matching significantTriggerListener at line 218), or unregister before re-registering when switching between batched and unbatched modes. | S | verified | yes |
| **SAFE-02** | L4 | medium | `app/lib/services/ble/sos_crypto_and_outbox.dart:1659-1664` (+1) | SosOutboxAndRelayStore.applyVerifiedResolution bypasses kRelayQueueMax = 200 cap | Call `if (!_makeRelayRoom()) return false;` before inserting into `_relayById[normId]` in the `else` branch of `applyVerifiedResolution`. | S | verified | no |
| **SAFE-03** | L3 | medium | `app/lib/services/ble/sos_crypto_and_outbox.dart:1-1883` | God file sos_crypto_and_outbox.dart (1883 lines) bundles crypto, 4 outbox models, JSON coercers, and disk store | Split along 3 exact seams (keeping sos_crypto_and_outbox.dart as a thin barrel export or updating imports): 1. `app/lib/services/ble/ble_sos_crypto.dart` (lines 14-270): constants, hex/constant-time helpers, Lamport claim hash/preimage functions, responder/group key derivation, and `SosOriginCredentials`. 2. `app/lib/services/ble/sos_outbox_models.dart` (lines 272-817 + 1822-1883): `PendingMySosEntry`, `PendingSosResolve`, `RelayedSosEntry`, `PendingResponderAction`, and shared JSON coercers. 3. `app/lib/services/ble/sos_outbox_store.dart` (lines 819-1820): `SosOutboxAndRelayStore`. | M | verified | no |
| **SAFE-04** | L3 | medium | `app/lib/components/navigation/sos_banner_and_dialog.dart:1-1750` | God file sos_banner_and_dialog.dart (1750 lines) bundles shared SOS UI primitives, trigger dialog, and status banners | Split along 3 exact seams (re-exported from `sos_banner_and_dialog.dart` for zero-breakage migration): 1. `app/lib/components/navigation/sos_ui_helpers.dart` (lines 26-67, 665-987, 1662-1750): `sosL10nOf`, `sosReasonLabel`, `SosTriggerSubmission`, `SosSignalTarget`, `SosActiveCoordsBlock`, `SosPhoneButtonsLayout`, `SosEmergencyPhoneButtonsRow`, `_SosActiveInfo`, `sosLastSignText`, `SosLastSignLine`. 2. `app/lib/components/navigation/sos_trigger_dialog.dart` (lines 69-663, 1519-1660): `showSosTriggerDialog`, `SosFloatingButton`, `SosTriggerDialog`, `_SosNearestSalvamontCard`. 3. `app/lib/components/navigation/sos_status_banners.dart` (lines 989-1517): `MyActiveSosBanner`, `NearbySosResponderBanner`. | M | verified | yes |
| **SAFE-05** | L3 | medium | `app/lib/services/sos/sos_controller.dart:17-79` (+1) | God file sos_controller.dart (1472 lines) combines Riverpod wiring, dual-lane scheduler, send/cancel/resend FSM, keepalives, and BLE ack handling | Split along 3 seams: 1. `app/lib/services/sos/sos_providers.dart` (lines 17-79): `sosOutboxProvider`, `bleMeshEngineProvider`, `sosBleBroadcasterProvider`, `sosRadioProvider`, `sosClockProvider`, `sosSenderProvider`. 2. `app/lib/services/sos/sos_keepalive_scheduler.dart`: extract server polling (`_pollOp`, `_pollDue`, `_lastPollAt`) and owner keepalive backoff (`_keepaliveOp`, `_keepaliveFailures`, `_keepaliveRetryAt`) + BLE keepalive (`_bleKeepaliveOp`, `_nextPacket`). 3. Keep `MySosState` and the core send/cancel/observe lane coordinator in `sos_controller.dart`. | M | verified | no |
| **SAFE-07** | L2 | medium | `app/lib/components/navigation/sos_banner_and_dialog.dart:1142-1146` (+5) | Duplicated distance formatting in sos_banner_and_dialog.dart (4 open-coded copies) and incoming_sos_bus.dart instead of util/format.dart | Route the 4 inline formatters in `sos_banner_and_dialog.dart` through `formatSosDistance` (for locale-aware 1-decimal SOS cards) or `formatDistance` in `util/format.dart` with an optional `localeName` / `isFinite` guard, so all SOS surfaces share one guarded helper. | S | verified | yes |
| **SAFE-08** | L2 | medium | `app/lib/services/ble/sos_crypto_and_outbox.dart:1092-1117` (+3) | Duplicated atomic temp-file+rename persistence and corrupt-file quarantine in sos_crypto_and_outbox.dart and sibling stores *[agregat în `XDUP-03`]* | Extract a shared `atomicWriteString` / `atomicWriteStringSync` and `quarantineCorruptFile` helper under `app/lib/util/io/` (or `services/outbox/`) and call it from `SosOutboxAndRelayStore`, `LiveOutboxStore`, and `GroupSessionStore`. | S | verified | yes |
| **TRAIL-02** | L2 | medium | `app/lib/routes/trail_filter_screen.dart:108-127` (+1) | TrailFilterScreen._matchesTrailSearchFilter diverges from applyTrailFilter and toFilterText on categories and offlineOnly *(Parțial — exclus: Claim that _matchesTrailSearchFilter diverges on offlineOnly: TrailFilterScreen does not expose an offlineOnly toggle, TrailSearchResult carries no downloaded-trail flag, and mapTrailSearchProvider already applies offlineOnly on the server.)* | Extract a shared category/subcategory predicate helper used by both applyTrailFilter and TrailFilterScreen._matchesTrailSearchFilter (excluding parent categories present in selectedSubcategoryParentIds), and pass offlineOnly/date clauses when available. | S | verified | yes |
| **TRAIL-03** | L2 | medium | `app/lib/components/trail/trail_quick_filter_bar.dart:551-568` | TrailQuickFilterBar._showElevationSheet displays Distance instead of Elevation in its sheet header | Replace l10n.distance at line 555 with l10n.elevation_gain (matching the chip label at line 1118) or an elevation header ARB key. | S | verified | yes |
| **TRAIL-04** | L4 | medium | `app/lib/routes/tour_done_screen.dart:57-118` (+4) | TourDoneScreen parses GPX and reads photo bytes + EXIF synchronously on the UI isolate and loads full ObjectBox TrailEntity table | Pass already-parsed _sourceGpx to matchTourPeakFromGpx instead of re-parsing XML in _resolvePeak; move auto-match GPX parsing + TrailAutoMatcher.findBestMatch off the UI isolate via compute() after projecting minimal DB fields; extract EXIF once per picked photo in an isolate and pass pre-parsed TourPhotoExif into PostTourHighlightScanner. | M | verified | yes |
| **TRAIL-05** | L4 | medium | `app/lib/routes/trail_detail_map_screen.dart:331-338` (+1) | TrailDetailMapScreen schedules MapLibre TrailView GeoJSON updates on every build and re-walks GPX on every map tap | Only call _syncTrailViewLayer when photos, highlights, trail.id, or _showTrailView actually change (via ref.listen / state comparison), and memoize buildRawTrackPoints(gpx) keyed by identical(gpx) instead of recomputing on each tap. | S | verified | yes |
| **TRAIL-07** | L2 | medium | `app/lib/routes/trail_create_screen.dart:90-94` (+2) | TrailCreateScreen.build mutates trail without updating _originalTrail, falsely marking untouched trails dirty | Apply default category/privacy cleanly via post-frame initialization or update _originalTrail alongside trail for initial defaults (and update FormBuilder field values via didChange if already mounted). | S | verified | no |
| **TRAIL-09** | L3 | medium | `app/lib/routes/trail_create_screen.dart:1-1934` | God file: trail_create_screen.dart (1934 lines) mixes Map/Form UI, EXIF waypoint creation, and full local/network/outbox/conflict save orchestration | Split along 3 concrete seams: (1) app/lib/util/trail/trail_save_coordinator.dart (lines 481-1342: save mode resolution, _copyPhotosForLocalSave, _finishLocalSave, _saveViaNetwork, _resolveOnlineEditConflict, _invalidateOwnTrailsList); (2) app/lib/components/trail/trail_form.dart (lines 1572-1934: TrailForm and _TrackTransformSwitches); (3) keep app/lib/routes/trail_create_screen.dart (lines 1-480 and 1344-1570: map/sheet scaffold, waypoint CRUD, route edit, transform dispatch). | L | verified | no |
| **TRAIL-10** | L3 | medium | `app/lib/services/trail_live_service.dart:1-1611` | God file: trail_live_service.dart (1611 lines) combines token persistence, SOS local notifications, SOS closure tracking, and live/group REST+SSE client | Split into: (1) app/lib/services/live/live_device_token_store.dart (lines 24-75); (2) app/lib/services/live/sos_local_notification_helper.dart (lines 77-260); (3) app/lib/services/live/sos_notification_tracker.dart (lines 265-512, 594-695, 795-945: MySosServerEntry + dedupe persistence & absent-SOS closure checks); (4) keep TrailLiveService (lines 513-592, 697-794, 947-1611) as the HTTP/SSE/group client. | L | verified | yes |
| **TRAIL-11** | L3 | medium | `app/lib/components/trail/elevation_profile.dart:1-1309` | God file: elevation_profile.dart (1309 lines) embeds pure GPX track math/sampling alongside fl_chart widget rendering | Extract lines 20-39, 864-939, and 974-1309 (ElevationScrubSample, TrackPoint, smoothing, simplification, buildRawTrackPoints, buildElevationTrackPoints, elevationAtDistance, sampleElevationAtDistance, nearestPointAlongTrack) into app/lib/util/gpx/elevation_track_math.dart, leaving lines 41-862 and 944-972 as the chart widget in elevation_profile.dart (re-exporting symbols if needed). | M | verified | yes |
| **TRAIL-12** | L3 | medium | `app/lib/routes/tour_done_screen.dart:1-1265` | God file: tour_done_screen.dart (1265 lines) combines ObjectBox auto-match loader, highlight/crop/EXIF orchestration, and post-tour UI | Split into: (1) app/lib/util/tour/tour_auto_match_loader.dart (lines 46-129: tourAutoMatchProvider & candidate GPX loading); (2) app/lib/components/tour/tour_done_banners.dart (lines 898-1136: auto-match banner, vehicle tail banner, calories/health card, recap/crop button row); (3) keep TourDoneScreen (lines 131-897, 1137-1265) as the post-tour coordinator. | M | verified | yes |
| **TRAIL-13** | L3 | medium | `app/lib/services/trail_highlights_repository.dart:1-1246` (+1) | God files: trail_highlights_repository.dart (1246 lines) and trail_quick_filter_bar.dart (1158 lines) bundle outbox/cache serialization and 6 duplicated filter sheets | Extract highlights outbox models/persistence/replay (lines 89-179, 272-290, 335-378, 872-1015) into app/lib/services/highlights_outbox_store.dart; extract a shared _showQuickFilterSheet wrapper and reusable sheet bodies in app/lib/components/trail/quick_filter_sheets.dart. | M | verified | yes |
| **TRAIL-14** | L4 | medium | `app/lib/components/trail/page/trail_getting_there_card.dart:123-131` (+2) | TrailGettingThereCard remounts TrailheadStreetPreviewStrip on photo arrival, swallows download errors, and runs massif estimation in build | Attach a GlobalKey to TrailheadStreetPreviewStrip (or always keep the same wrapper depth with Visibility/Offstage); surface a SnackBar/toast on massif download failure; memoize massifEstimate/massifReady across rebuilds when inputs haven't changed. | S | verified | yes |
| **TRAIL-15** | L4 | medium | `app/lib/services/trail_highlights_repository.dart:1049-1091` (+3) | Unbounded disk and in-memory caches in TrailHighlightsRepository, TrailNearbyPlacesService, and TrailLiveService | Prune expired/oldest cache files beyond a max entry count (e.g., 100 trails) on write, parse loadCachedInBounds files in an isolate or maintain a spatial index file, and remove _cachedGroupSessions[normalized] in leaveGroup. | M | verified | yes |
| **TRAIL-16** | L4 | medium | `app/lib/components/trail/trail_panel.dart:225-270` (+5) | Heavy GPX/metric/calorie computations run unmemoized inside widget build() methods | Memoize computeDualDifficulty, maxElevationFromTrail, and track coords via Expando<T> keyed on Gpx/Trail (or pass precomputed dualResult into TrailStatsRow); cache ElevationProfile's GpxTrailMetrics in State.didUpdateWidget, TourDoneScreen's calorieEstimate on crop/weight change, and HikeRecapCard/TrailSalvamontCard derived results. | M | verified | yes |
| **TRAIL-17** | L5 | medium | `app/lib/services/trail_highlights_repository.dart:278-290` (+2) | Atomic .tmp + rename file persistence duplicated 3 times in owned services, with 2 leaving orphan .tmp files on write failure *[agregat în `XDUP-03`]* | Extract a shared atomicWriteString / atomicWriteBytes utility in app/lib/util/atomic_file.dart that creates parent dirs, writes to a unique .tmp.<micros> file, renames, and deletes the temp file in catch/finally. | S | verified | yes |
| **TRAIL-18** | L5 | medium | `app/lib/components/trail/page/trail_stats_row.dart:363-380` (+5) | Duplicated _haversineM and equirectangular point-to-polyline projection across trail/tour utilities, with NaN risk and double scan | Add a shared haversineCoordsMeters(lat1, lon1, lat2, lon2) and projectPointOntoTrack() helper in app/lib/util/gpx/conversion.dart (or geo_math.dart) with math.max(0.0, 1.0 - a) clamping, and reuse it in all 5 sites. | M | verified | yes |
| **TRAIL-19** | L2 | medium | `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:90-102` (+7) | Hardcoded Romanian/English UI strings (isRo ? ... : ...) and duplicated HighlightCategory labels bypass ARB across 8 files | Move all user-visible labels to ARB localization keys (using l10n.easy/moderate/difficult in TrailQuickFilterBar) and extract a shared HighlightCategoryUi extension (icon + localized label) reused by PostTourHighlightWizardSheet and TrailHighlightsSection. | M | verified | yes |
| **TRAIL-21** | L2 | medium | `app/lib/components/trail/trail_highlights_section.dart:104-183` (+1) | TrailHighlightsSection and TrailViewViewerSheet send duplicate vote requests on double-tap and never roll back optimistic state or handle tip errors | Return early when the ID is already in _upvoted*Ids (or track in-flight IDs), wrap vote/addTip calls in try/catch to roll back optimistic state on error, and show feedback. | S | verified | yes |
| **TRAIL-22** | L2 | medium | `app/lib/routes/trail_detail_map_screen.dart:245-250` (+2) | TrailDetailMapScreen leaves _isLaunching stuck on launch error and drops vote callbacks from highlight Trail View sheet; TrailDetailScreen calls context.pop() unguarded | Wrap TrailDetailMapScreen navigation launch in try/finally; pass the same onUpvote/onReport handlers at line 246; guard context.pop() in TrailDetailScreen with context.canPop(). | S | verified | yes |
| **TRAIL-23** | L5 | medium | `app/lib/components/trail/trail_quick_filter_bar.dart:194-435` (+2) | Duplicated category/subcategory chip picker across TrailQuickFilterBar and TrailFilterScreen; TrailQuickFilterBar leaks ValueNotifier and shows unlocalized names | Extract a shared TrailCategorySubcategoryPicker ConsumerStatefulWidget (which owns and disposes _focusedCategoryId) used by both TrailFilterScreen and TrailQuickFilterBar, and use cat.displayName(locale)/sub.displayName(locale) in activeFilterItems. | M | verified | yes |
| **TRAIL-24** | L4 | medium | `app/lib/components/trail/trail_card.dart:46-58` (+3) | Synchronous File.existsSync() in widget build() across 4 trail/tour widgets, and hardcoded kDefaultServerUrl in TrailCard and NearbyTrailRow | Extract a shared TrailThumbnail widget using authProvider.serverUrl (with Image/WandererPhoto errorBuilder handling missing local files without existsSync() in build()). | S | verified | no |
| **WEB-01** | L3 | medium | `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:141-170` (+3) | God-file split seam for navigate/+page.svelte (3116 lines) | Extract five cohesive modules and keep only reactive page state, lifecycle wiring, and markup (~600 lines) in +page.svelte: 1. web/src/lib/navigation/nav_session_persistence.ts (lines 141-148, 508-551): PersistedNavSession load/save/clear helpers. 2. web/src/lib/navigation/nav_map_layers.ts (lines 149-170, 668-1091): GeoJSON source/layer setup, progress line-gradient, off-trail/access/rescue/GSM-LOS layer sync, and start/end markers. 3. web/src/lib/navigation/nav_reroute_controller.ts (lines 1093-1240): gatherCorridorObstacles and local/hybrid off-trail reroute sequencing. 4. web/src/lib/live/nav_live_coordinator.ts (lines 1242-1711, 2477-2538): live summary, heartbeat, reports, SOS trigger/resolve/respond, rescue route computation, group session actions, and SSE stream callbacks. 5. web/src/lib/navigation/nav_gps_pipeline.ts (lines 1738-2163): runCoastingTick, handleGpsFix, and handleReverseDirection state transitions. | L | verified | yes |
| **WEB-02** | L3 | medium | `web/src/routes/trail/edit/[id]/+page.svelte:204-270` (+3) | God-file split seam for trail/edit/[id]/+page.svelte (2720 lines) | Extract five focused modules and leave Felte form bindings, page layout, and modals (~650 lines) in +page.svelte: 1. web/src/lib/trail_edit/trail_edit_schemas.ts (lines 204-270): PhotoCloneSourceSchema, ClientSummitLogCreateSchema, ClientWaypointCreateSchema, ClientTrailCreateSchema. 2. web/src/lib/trail_edit/waypoint_merge_controller.ts (lines 615-863, 1997-2181): waypoint CRUD, marker drag, EXIF GPS extraction, /api/v1/waypoint/cluster calls, and merge modal state. 3. web/src/lib/trail_edit/route_drawing_controller.ts (lines 938-1508, 2183-2213): Valhalla anchor markers, drag/split/recalculate, undo/redo, reverse, reset/replace, and elevation recalc. 4. web/src/lib/trail_edit/route_crop_controller.ts (lines 1520-1654): crop marker visibility, range interpolation, preview totals, and confirmCrop. 5. web/src/lib/trail_edit/duplicate_photo_cloner.ts (lines 1713-1921): prepareDuplicateLegacyPhotos and File cloning helpers. | L | verified | yes |
| **WEB-03** | L3 | medium | `web/src/lib/live/live_client.ts:1-268` (+3) | God-file split seam for web/src/lib/live/live_client.ts (1854 lines) | Split into six modules with live_client.ts temporarily re-exporting public symbols for backward compatibility: 1. web/src/lib/live/live_types.ts (lines 1-268): DTO interfaces, GROUP_CODE_RE, REPORT_CATEGORIES, SOS_REASON_META, getReportCategoryMeta. 2. web/src/lib/live/live_wire.ts (lines 270-450, 578-614): module wire state, device token, voted-report storage, liveJsonFetch/liveJsonFetchWithStatus, time/visibility helpers. 3. web/src/lib/live/live_reports_sos.ts (lines 452-576, 616-929, 1082-1113): DTO normalizers, sendHeartbeat, clearHeartbeat, fetchTrailLiveSummary, createReport, voteReport, triggerSos, updateSos, respondToSos. 4. web/src/lib/live/live_web_push.ts (lines 931-1080): urlBase64ToUint8Array, subscribeWebPushIfSupported, playSosTone. 5. web/src/lib/live/live_groups.ts (lines 1115-1569): group DTO normalizers, saved session storage, create/fetch/join/ping/leave group APIs, member list helpers. 6. web/src/lib/live/live_stream.ts (lines 1571-1854): connectLiveStream SSE client and backoff loop. | M | verified | yes |
| **WEB-04** | L3 | medium | `web/src/lib/navigation/off_trail_router.ts:61-378` (+3) | God-file split seam for web/src/lib/navigation/off_trail_router.ts (1823 lines) | Split into five modules (re-exporting public APIs from off_trail_router.ts or navigation/index.ts): 1. web/src/lib/navigation/off_trail_geometry.ts (lines 61-378): MinHeap, buildLocalPolygons, buildLocalCorridors, pointInPolyXY, distSqPointToSegmentXY, isPointBlockedXY, segmentsIntersectXY, segmentHitsObstaclesXY. 2. web/src/lib/navigation/off_trail_terrain_cost.ts (lines 380-569): rasterizePreferredCorridors, precomputeCumTrailSeconds, interpolateArrayAtDistance, createElevationSampler, evaluateEdgeCost, segmentMaxSlopeRatio. 3. web/src/lib/navigation/off_trail_smoothing.ts (lines 571-767): subdivideCornersForChaikin, smoothOffTrailPath. 4. web/src/lib/navigation/off_trail_metrics.ts (deduplicating lines 1157-1319 and 1652-1805): shared post-smoothing slope/Tobler/bearing/instruction finalizer. 5. web/src/lib/navigation/direct_rescue_router.ts (lines 1393-1823): DirectRescueRouteResult and computeDirectRescueRoute. Keep computeOffTrailReroute and computeLocalCurvedConnector in off_trail_router.ts. | M | verified | no |
| **WEB-10** | L4 | medium | `web/src/lib/stores/trail_store.ts:13` (+6) | Non-type maplibre-gl value imports in stores, models, and non-map components pull ~1MB runtime | Change `import * as M from "maplibre-gl"` to `import type * as M from "maplibre-gl"` in all 6 files, accept structural `{ lat: number; lng: number }` in trails_search_map_data, and pass plain `{ lng, lat }` objects in routes/map/+page.svelte:320-321. | S | verified | yes |
| **WEB-11** | L4 | medium | `web/src/lib/models/api/waypoint_schema.ts:3` (+2) | waypoint_schema.ts imports 1390-entry icons array from icon_util.ts instead of isSafeFontAwesomeSlug | Validate icon in waypoint_schema.ts with `z.string().refine(isSafeFontAwesomeSlug)` (plus `import type { icons }` if needed for typing) and keep the full icon list lazy-loaded only inside waypoint_modal.svelte's picker. | S | verified | no |
| **WEB-12** | L4 | medium | `web/src/routes/+page.ts:10-15` (+6) | Sequential independent await waterfalls in SvelteKit load(), hooks.server.ts, and list_store.ts *(Parțial — exclus: trails_recommend in web/src/routes/+page.ts:15 and profile_trails_index in web/src/routes/profile/[handle]/trails/+page.ts:44 are not independent of categories_index/subcategories_index because searchResultToTrailList reads get(categories) and get(subcategories))* | Batch independent fetches with Promise.all([...]) in +page.ts, hooks.server.ts, and list_store.ts (lists_show). | S | verified | no |
| **WEB-13** | L2 | medium | `web/src/lib/util/api_util.ts:23-60` (+5) | 23 store/API modules duplicate manual !r.ok json() parsing instead of ensureOk() in api_util.ts | Replace manual `if (!r.ok) { const ... = await r.json(); throw new APIError(...); }` blocks in stores with `await ensureOk(r)` from api_util.ts. | M | verified | yes |
| **WEB-14** | L2 | medium | `web/src/lib/navigation/geo_math.ts:6-54` (+6) | Six duplicated Haversine (6371) and bearing/cardinal implementations instead of geo_math.ts | Import haversineMeters, bearingDegrees, cardinalDirection, and EARTH_RADIUS_M from web/src/lib/navigation/geo_math.ts (or extract a pure-math geo primitive file with zero GPX imports so models/gpx/utils.ts can share it without circular deps). | S | verified | yes |
| **WEB-15** | L2 | medium | `web/src/lib/navigation/off_trail_router.ts:1157-1319` (+1) | 150-line post-smoothing metrics, Tobler ETA, bearing, and instruction builder duplicated in off_trail_router.ts | Extract a shared finalizeOffTrailMetrics helper (taking smoothedCoords, eles, evalEle, origin, directMaxSlope, isRo, targetNoun) used by both functions. | S | verified | no |
| **XDEAD-01** | L1 | medium | `app/lib/services/navigation/nav_live_sync_controller.dart:461-467` (+1) | dead: NavLiveSyncController.resetWatchEta is never called, leaving watch ETA extensions stale across group sessions | Call _liveSync.resetWatchEta() inside _handleLeaveGroup (navigation_screen.dart:3014) and when groupSession transitions to null or watch link revocation occurs. | S | verified | yes |
| **XDUP-02** | L2 | medium | `app/lib/util/navigation/nav_fix.dart:107-122` (+7) | Local equirectangular tangent-plane and point-to-segment polyline projection duplicated across 8 files with divergent scale constants *[suprapus parțial cu `PLAN-18`]* | Keep `nav_fix.dart:LocalFrame` + a single `projectPointOntoSegmentMeters` helper in `app/lib/util/navigation/nav_fix.dart` (Dart) and `web/src/lib/navigation/geo_math.ts:projectOntoSegment` (TS) as the single sources of truth, replacing the 6 ad-hoc Dart loops. | M | verified | yes |
| **XDUP-03** | L2 | medium | `app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301` (+5) | 13+ ad-hoc .rename atomic file write patterns in Dart with inconsistent durability, directory creation, and isolate behavior *[agregă `SAFE-08` și `TRAIL-17` (`.rename`)]* | Keep the `.tmp.<timestamp>` + `flush: true` + `dir.create(recursive: true)` + `catch` cleanup pattern from `planner_poi_service.dart` extracted into a shared `atomicWriteString`/`atomicWriteBytes` utility in `app/lib/util/`. | M | verified | yes |
| **XDUP-05** | L2 | medium | `web/src/lib/navigation/geo_math.ts:274-309` (+2) | TypeScript 5-point elevation smoothing and local grade calculation duplicated 3 times with divergent chord lengths and grade clamping | Keep `web/src/lib/navigation/geo_math.ts` (`smoothFivePoint` and `computeSmoothedGrades`, parameterized by `chordM = 15`) as the single source of truth and import them in `nav_terrain_codec.ts` and `trail_maneuver_synthesizer.ts`. | S | verified | no |
| **XDUP-09** | L2 | medium | `app/lib/services/tile_repository_manager.dart:308-342,406-435` (+2) | Offline download flows duplicate vector/DEM download pipelines, bbox overlap checks, and diverge 1.15x vs 1.75x on disk safety margin *[suprapus parțial cu `MAP-13`]* | Keep `disk_space.dart:hasEnoughSpace` as the canonical disk check (passing `safetyMultiplier` explicitly if massif packs allow a lower margin when files are downloaded sequentially), keep `bboxOverlaps` in `tile_repository_manager.dart`, and extract `_startPackageDownload(isDem: ...)` in `TileRepositoryManager`. | M | verified | yes |
| **XDUP-16** | L5 | medium | `app/lib/services/power/mountain_power_engine.dart:40-43,94` (+1) | MountainPowerEngine (Dart) vs PwaPowerGovernor (TS) stationary radius, speed, wake-fix count, and sleep-timer drift | Keep Dart `MountainPowerEngine` thresholds (`8.5m`, `0.4 m/s`, 3-fix wake hysteresis) as canonical mountain behavior and align `pwa_power_governor.ts` wake-fix confirmation / speed threshold. | S | verified | yes |
| **XDUP-17** | L5 | medium | `app/lib/util/navigation/trail_maneuver_synthesizer.dart:221-244` (+1) | TrailManeuverSynthesizer Dart vs TS turn detection drift (30m vs 20m margin, missing apex search and <8m segment filter in Dart) | Keep TS `trail_maneuver_synthesizer.ts`'s apex selection + `8m` chord minimum (which produces cleaner switchback cues) as canonical and port both plus aligned `30m`/`20m` endpoint margin into `trail_maneuver_synthesizer.dart`. | S | verified | yes |
| **XDUP-19** | L5 | medium | `app/lib/util/emergency/gsm_viewshed.dart:513-516` (+4) | Emergency GsmViewshed terrain-gap rejection and SalvamontResolver gendarmerie/cardinal drift between Dart and TypeScript *(Parțial — exclus: Drop the claim that salvamont_resolver.dart:123 floors 45-degree sectors without rounding; line 123 uses ((bearing + 22.5) % 360.0) ~/ 45, which centers 45-degree sectors identically to round().)* | Keep `web/src/lib/emergency/salvamont_resolver.ts` (`ro-bz-jandarmerie` advisory + `round()` cardinal) and `web/src/lib/emergency/gsm_viewshed.ts` (`>= 25%` partial-DEM LOS) as canonical, porting `gendarmerieAdvisory`, `round()` cardinal (via `rescue_coordinates.dart`), and partial-DEM parity to Dart. | S | verified | yes |
| **XDUP-21** | L5 | medium | `app/lib/util/navigation/cold_start_warmup_gate.dart:11` (+4) | GPS accuracy and canopy-corridor thresholds split across 6 unshared Dart and TS gate classes *(Parțial — exclus: Drop the claim that ColdStartWarmupGate (12 m), FixPlausibilityGate (50 m/35 m/15 m), and GpsHealthWatchdog (150 m) are duplicated or conflicting canopy-corridor thresholds; those are distinct GNSS pipeline stages.)* | Keep `route_map_matcher.ts:computeThreshold` (TS) and `track_position_matcher.dart` (Dart) as canonical canopy-threshold calculators and pass the matcher's `threshold` / `isOffTrail` directly into `GpsPaceCoaster` instead of recomputing a conflicting formula at `gps_pace_coaster.ts:69,121`. | S | verified | yes |
| **CORE-04** | L4 | low | `app/lib/main.dart:68-112` (+4) | main() awaits 8 sequential I/O, IPC, and ObjectBox steps before runApp with 4x redundant getApplicationDocumentsDirectory() calls *(Parțial — exclus: installCrashLogging() and CrashLoopGuard.instance.onLaunch() cannot safely run concurrently with/after trustUserCaCertificates() or openStore() because Wave F E1/E0b deliberately initializes crash logging first before anything that can crash; trustUserCaCertificates() must precede TileProxyServer; and resetStaleServerUsers() already early-returns at line 146 when no stale rows exist.)* | Resolve `appDocDir` and `appSupportDir` once in parallel via `Future.wait` alongside `trustUserCaCertificates()`, `installCrashLogging()`, and `CrashLoopGuard.instance.onLaunch()`, then run `openStore`, `cookieDir.create`, `TileProxyServer.start`, and `resetStaleServerUsers` (skipping `resetStaleServerUsers` write/cookie clear unless stale rows exist, and moving `BreadcrumbSlabStore` cursor check off the pre-frame path if no active session row exists). | M | verified | yes |
| **CORE-06** | L1 | low | `app/lib/theme/icons.dart:4-992` | Dead 989-line iconsMap (987 Material Icons entries) in app/lib/theme/icons.dart | Delete `iconsMap` (lines 4-992) and remove the unused `package:flutter/material.dart` import if no longer needed after splitting `icons.dart`. | S | verified | no |
| **CORE-09** | L5 | low | `app/lib/provider/list/list_filter_provider.dart:8-26` (+1) | ListFilterNotifier assigns late final defaultFilter inside build(), throwing LateInitializationError on rebuild | Replace `late final ListFilter defaultFilter;` with `static const ListFilter defaultFilter = ListFilter(...);` initialized at declaration. | S | verified | no |
| **CORE-11** | L4 | low | `app/lib/services/outbox/live_outbox.dart:735-801` | LiveOutboxNotifier._flushOnce reloads store and emits Riverpod state on every loop item plus finally | Track a `bool mutated` flag inside `_flushOnce` and refresh once after the loop (or rely on `_runFlushLoop`'s `finally` `_refreshStateFromStore(flushing: false)` when no conflict sheet needs immediate incremental surfacing). | S | verified | no |
| **CORE-13** | L2 | low | `app/lib/models/live/trail_live_models.dart:4-91` (+1) | Duplicated JSON primitive parsers copied verbatim between trail_live_models.dart and trail_highlight.dart | Move `parseOptionalDate`, `parseOptionalString`, `parseDouble`, `parseOptionalDouble`, `parseInt`, `parseOptionalInt`, and `parseBool` into `app/lib/models/json_parse.dart` and import from both `trail_live_models.dart` and `trail_highlight.dart`. | S | verified | yes |
| **CORE-15** | L2 | low | `app/lib/main.dart:758-824` (+1) | _maybeResumeNavigation and _maybeResumeRecording in main.dart duplicate crash-loop, tracking-check, dialog, and decline-cleanup flows | Extract a shared `_confirmAndResumeSession(Store store, {required String Function(AppLocalizations) promptBuilder, required Future<void> Function() pushResume})` helper called by both `_maybeResumeNavigation` and `_maybeResumeRecording`. | S | verified | yes |
| **CORE-16** | L1 | low | `app/lib/i18n/app_en.arb:7` (+13) | 49 dead ARB keys in app_en.arb and app_ro.arb have zero usages in app/lib or app/test | Remove the 49 unused keys (and their `@` metadata blocks) from `app_en.arb`, `app_ro.arb`, and sibling `.arb` files, then regenerate `app_localizations*.dart`. | S | verified | yes |
| **CORE-17** | L1 | low | `app/lib/provider/list/list_search_provider.dart:13-86` | Dead provider listSearchProvider and ListSearchState with zero callers | Delete `app/lib/provider/list/list_search_provider.dart` and its generated `.freezed.dart`/`.g.dart` artifacts. | S | verified | no |
| **CORE-18** | L1 | low | `app/lib/routes/library_screen.dart:13-100` (+1) | Route screen LibraryScreen is unreachable in production (test-only wrapper) | Update `library_screen_guest_section_test.dart` to mount `LibraryTrailList(segment: LibrarySegment.all)` directly (or `SavedScreen(initialTab: 'mine')`), then delete `app/lib/routes/library_screen.dart`. | S | verified | no |
| **CORE-19** | L1 | low | `app/lib/models/settings.dart:39-58` (+1) | Dead enum NotificationType in app/lib/models/settings.dart | Remove `NotificationType` from `app/lib/models/settings.dart` (no generated code depends on it). | S | verified | no |
| **CORE-20** | L1 | low | `app/lib/util/format.dart:84-95` | Test-only helper formatSpeed in app/lib/util/format.dart | Remove `formatSpeed` from `app/lib/util/format.dart` and the `formatSpeed` test group from `app/test/util/format_test.dart`. | S | verified | no |
| **CORE-22** | L5 | low | `app/lib/store/account_data_purge.dart:94-103` (+2) | purgeAccountScopedBoxes removes ActiveNavigationEntity without clearing BreadcrumbSlabStore on disk | Clear `active_breadcrumb_v1.bin` inside `purgeAccountScopedData` (resolving `getApplicationSupportDirectory()`) or invalidate/clear `breadcrumbSlabStoreProvider` at the logout/account-switch chokepoints in `Auth`. | S | verified | no |
| **CORE-23** | L2 | low | `app/lib/provider/router_provider.dart:262-267` (+1) | Duplicate /library and /list redirects in resolveRouterRedirect and GoRoute table | Keep the canonical redirects in one place (in `resolveRouterRedirect` so deep links are normalized early, or on the `GoRoute` entries if post-auth/splash logic doesn't need them) and remove the duplicate pair. | S | verified | yes |
| **CORE-24** | L2 | low | `app/lib/store/local_trail_store.dart:1016-1037` (+1) | Duplicate demote-or-delete trail+waypoints block in deleteLocalTrailRow and retireUploadedLocalTrail | Extract a private `_demoteOrDeleteTrailEntity(Store store, TrailEntity entity)` helper returning `bool` (`rowRemoved`), shared by `deleteLocalTrailRow` and `retireUploadedLocalTrail` (plus a `_removeTrailWithWaypoints` helper also used by `deleteGuestLocalTrailRow`). | S | verified | yes |
| **GO-07** | L4 | low | `db/services/live/memory_store.go:1073-1112` | QueryActiveSos allocates responder maps for every active SOS alert on every heartbeat | Check caller ownership, trailID, and 5 km Haversine match first (scanning rmap[callerDeviceHash] in O(1) for the responder match), and only allocate activeResp when matched is true. | S | verified | yes |
| **GO-12** | L4 | low | `db/routes/trail_live_store_bridge.go:306-387` | computeLiveStateHash allocates and sorts index slices on already-sorted reports and SOS alerts every heartbeat | Hash reports and sosAlerts directly in their deterministic QueryVisibleReports/QueryActiveSos order without allocating or sorting repIdx/sosIdx. | S | verified | yes |
| **GO-14** | L2 | low | `db/routes/trail_live.go:301-412` (+1) | Duplicated TrailReportDto and SosAlertDto mappers between Core record and Cached memory structs | Have toTrailReportDto(rec) delegate to cachedReportToDto(recordToCachedReport(rec)) and toSosAlertDto(rec, ...) delegate to cachedSosToDto(recordToCachedSos(rec), ...). | S | verified | yes |
| **GO-16** | L2 | low | `db/routes/trail_live_public.go:285-307` (+2) | Redundant verifyLiveInternalSecret calls inside 29 live handlers already guarded by group middleware | Keep RequireLiveInternalProxy on the /live group, register internal.GET('/map/ancpi-status', handler.Ancpi.Status) directly, and remove the redundant inline verifyLiveInternalSecret checks from handlers (updating any direct unit-test calls to invoke RequireLiveInternalProxy or route through mux). | S | verified | yes |
| **GO-17** | L2 | low | `db/util/geo.go:5-14` (+3) | Duplicate Haversine and corridor distance helpers across util, live, env, and importer | Remove db/util/geo.go (redirecting callers to util.HaversineDistanceMeters) and consolidate DistanceToCorridorMeters / point-to-segment projection into db/util/distance.go. | S | verified | no |
| **GO-19** | L2 | low | `db/routes/trail_leaderboard.go:98-130` (+2) | Duplicate local actor lookup in trail_leaderboard.go vs live_actor_auth.go and uncached lookups in other routes | Use ResolveOptionalActorID(e, h.ActorCache) in TrailLeaderboard (or add a single shared helper in live_actor_auth.go) and reuse it across routes. | S | verified | no |
| **GO-22** | L1 | low | `db/util/polyline.go:175-181` | dead: ComputePolyline in db/util/polyline.go has zero callers | Delete ComputePolyline from db/util/polyline.go. | S | verified | no |
| **GO-23** | L1 | low | `db/util/email_templates.go:63-65` | dead: GenerateHTML in db/util/email_templates.go has zero callers | Delete GenerateHTML from db/util/email_templates.go. | S | verified | no |
| **GO-24** | L1 | low | `db/pluginsystem/policy.go:226-229` (+1) | dead: ValidateConnectorStorageRedirect and TrackTransferPlan in db/pluginsystem/ | Remove ValidateConnectorStorageRedirect from db/pluginsystem/policy.go and TrackTransferPlan from db/pluginsystem/protocol.go. | S | verified | no |
| **GO-25** | L1 | low | `db/routes/remote_media_prefetch.go:123-126` (+1) | dead: prepareRemoteTrailMedia and prepareRemoteListMedia in db/routes/remote_media_prefetch.go | Delete prepareRemoteTrailMedia and prepareRemoteListMedia from db/routes/remote_media_prefetch.go. | S | verified | no |
| **GO-26** | L1 | low | `db/plugins/importer/importer.go:935-937` (+2) | dead: categoryIDForActivityType in importer.go; test-only categoryIDForImport and CategoryFromProviderMapping | Delete categoryIDForActivityType, and inline CategoryTargetForImport / CategoryTargetFromProviderMapping in importer_test.go so categoryIDForImport and CategoryFromProviderMapping can be removed. | S | verified | no |
| **GO-30** | L5 | low | `db/routes/trail_merge_routes.go:80-84` | TrailMerge route silently discards error from util.GetSafeActorContext | Check `if err != nil { return apis.NewBadRequestError("trail_merge_invalid_context", err) }` before calling trailmerge.Merge. | S | verified | no |
| **MAP-06** | L5 | low | `app/lib/routes/map_screen.dart:142-156` (+2) | MapScreen._syncSelectedLine removes and re-adds 3 layers, source, and arrow icon instead of updateGeoJsonSource | Keep the explore-trail GeoJsonSource + layers mounted per StyleController (empty FeatureCollection when unselected) and swap coordinates via style.updateGeoJsonSource, caching whether _kTrailArrowImageId has been registered on the current StyleController. | M | verified | yes |
| **MAP-10** | L1 | low | `app/lib/services/massif_offline_pack_service.dart:222-237` (+2) | MassifDeltaPlan, computeMassifDeltaPlan, and syncMassifDelta are test-only (never wired into UI or background sync) *[aceeași cauză cu `XDEAD-02`]* | Wire `syncMassifDelta` into `_MassifPacksSection` / Wi-Fi auto-sync for downloaded massifs with outdated regions or updated trails, or delete/defer until the UI trigger is built. | M | verified | yes |
| **MAP-12** | L1 | low | `app/lib/util/map/trail_flyover_controller.dart:31-38` (+1) | lerpBearingShortestArc in trail_flyover_controller.dart is dead code *[suprapus parțial cu `XDEAD-13`]* | Delete `lerpBearingShortestArc` from `trail_flyover_controller.dart`. | S | verified | yes |
| **MAP-13** | L2 | low | `app/lib/services/tile_repository_manager.dart:267-361` (+2) | TileRepositoryManager duplicates ~75-line archive download lifecycle and file cleanup across Vector and DEM methods *[suprapus parțial cu `XDUP-09`]* | Extract `_startPackageDownload(String regionPath, {required bool dem, ...})` and `_deletePackageFiles(String finalPath)` (reusing `deleteArchivePartAndEtag`) inside `TileRepositoryManager`. | S | verified | yes |
| **MAP-16** | L2 | low | `app/lib/components/map/drop_pin_nearby_trails_sheet.dart:85-108` (+2) | Train-accessibility predicate is duplicated and inconsistent across DropPinNearbyTrailsSheet, SelectedTrailMapCard, and rail_station_layer | Extract a shared `hasTrainStationCoordinates(trail)` / `hasTrainAccess(trail)` helper (e.g. on `Trail` or `rail_station_layer.dart`) with explicit parameters for whether station coords are required. | S | verified | yes |
| **MAP-17** | L2 | low | `app/lib/services/tile_repository_manager.dart:24-35` (+1) | Duplicate axis-aligned bounding-box overlap functions in tile_repository_manager and coverage | Keep `bboxesOverlap` in `util/region/coverage.dart` and have `bboxOverlaps` (and `overlappingRegionsForMassif`) delegate to it. | S | verified | yes |
| **MAP-20** | L5 | low | `app/lib/components/map/trail_view_layer.dart:87-131` (+1) | TrailViewLayer.buildSegmentsGeoJson rescans the full track and computes great-circle distances per segment highlight | Compute `cumDist` array once per `track` in `buildSegmentsGeoJson` and binary-search `lo` in `_sliceTrackRange`. | S | verified | yes |
| **MAP-23** | L4 | low | `app/lib/services/massif_offline_pack_service.dart:887-946` | MassifOfflinePackService.downloadMassifPack reports completedTrails: 0 on cancellation | Track `var completedCount = 0;` updated in `onTrailCompleted` and emit `completedTrails: completedCount` in the `CancelToken.isCancel(e)` branch. | S | verified | yes |
| **MAP-25** | L5 | low | `app/lib/components/map/selected_trail_map_card.dart:115-122` | SelectedTrailMapCard.build calls File.existsSync() synchronously on the UI thread | Use `WandererPhoto`'s `errorBuilder`/fallback or check local file existence asynchronously in a `StatefulWidget`/cached `Future` instead of `existsSync()` inside `build()`. | S | verified | no |
| **MAP-26** | L5 | low | `app/lib/provider/map_style_json_provider.dart:137-145` (+1) | mapStyleJson decodes ~270 KB JSON and composeSatelliteAndRasterOverlays immediately deep-copies it via jsonEncode+jsonDecode | Shallow-copy top-level map + `sources` map + `layers` list in `composeSatelliteAndRasterOverlays` (it only mutates `out['sources']` keys and `out['layers']` list, never deep nested layer properties) or add a `clone: false` flag when passed a freshly decoded map. | S | verified | yes |
| **MAP-27** | L4 | low | `app/lib/components/map/location_follow_controller.dart:210-226` (+2) | LocationFollowController and Map3dHint schedule stream rebinding and timers inside build() | Move `Map3dHint` timer/dismissal triggers into `ref.listen(map3dProvider, ...)` and move `LocationFollowController`'s stream binding into `ref.listen(liveLocationProvider, ...)` / `ref.listen(liveCompassProvider, ...)` (or `didChangeDependencies`). | S | verified | yes |
| **MAP-28** | L6 | low | `app/lib/services/resumable_archive_downloader.dart:110-135` (+1) | resumable_archive_downloader has off-by-one retry limit on HTTP 416 and leaves stale .etag on 200 OK without ETag | Use `attempt < maxAutoRetries` on line 113 and delete `etagFile` whenever `!isPartial && respEtag.isEmpty`. | S | verified | no |
| **MAP-29** | L2 | low | `app/lib/routes/map_screen.dart:175-205` (+4) | MapScreen and ProfileTrailMapScreen duplicate sheet animation/Offstage boilerplate and Trail<->TrailSearchResult mappers *(Parțial — exclus: Trail<->TrailSearchResult mappers (_trailToSearchResult and _searchResultToTrail) exist only in map_screen.dart and are not duplicated in profile_trail_map_screen.dart.)* | Move `toTrail()` / `TrailSearchResult.fromTrail()` onto `TrailSearchResult` and extract a shared `MapDraggableSheetHost` widget/controller for the sheet + `Offstage` + `Map` button animation. | M | verified | yes |
| **NAV-06** | L5 | low | `app/lib/routes/navigation_screen.dart:5653-5670` (+2) | _programmaticClimbExpandDepth decrements in first postFrameCallback before toggle()'s sheet animation starts, prematurely dismissing active climb *(Parțial — exclus: prematurely dismissing active climb during normal stats -> elevation expansion)* | Hold _programmaticClimbExpandDepth > 0 across the Future returned by toggle() (or add an optional onAnimationComplete callback on NavSheetElevationToggleController.toggle) so it decrements only when animateTo settles, matching the branch on lines 5680-5684. | S | verified | yes |
| **NAV-09** | L5 | low | `app/lib/routes/navigation_screen.dart:4788-4795` | NavigationScreen.build schedules addPostFrameCallback(host.renameSession) on every widget rebuild | Use ref.listen(trailProvider(_activeTrailId), ...) or compare against a cached _lastRenamedTrailTitle so renameSession is scheduled only when loadedTrailName actually changes. | S | verified | yes |
| **NAV-10** | L5 | low | `app/lib/services/navigation/nav_track_progress_controller.dart:611-616` (+2) | _spawnWorker completion never triggers a pending off-trail reroute if off-trail started during isolate startup | Record a pending `(userPos, alongTrackM)` (or only record _rerouteGate once a worker/sync compute actually starts) and invoke `recomputeOffTrailReroute` immediately after `_terrainWorker = worker` when `_lastCrossTrackM != null` and `_offTrailAlertGate.isAlerting` (or `_offTrailNotifier.value == null` with off-trail active). | S | verified | yes |
| **NAV-13** | L4 | low | `app/lib/util/navigation/off_trail_router.dart:1338-1371` (+3) | Binary-search and linear interpolation over List<NavTrackPoint> duplicated in four navigation utilities | Extract a single shared `interpolateNavTrackPoint(List<NavTrackPoint> pts, double alongM)` helper in `eta_calculator.dart` (already imported by all three other files) and delegate all four call sites to it. | S | verified | yes |
| **NAV-14** | L4 | low | `app/lib/routes/navigation_screen.dart:2029-2060` (+1) | Maneuver cumulative start-distance builder duplicated between NavigationScreen and VoiceCuePlanner | Reuse `computeManeuverStartMeters(NavigateResponse response)` from `voice_cue_planner.dart` inside `NavigationScreen` and pass `_baseManeuverStarts` into `_voicePlanner.plan(maneuverStartMeters: ...)`. | S | verified | yes |
| **NAV-15** | L1 | low | `app/lib/routes/navigation_screen.dart:5251` (+2) | Write-only callback onSelectOffTrailMode wired through NavigationScreen -> NavStatsSheet -> NavStatusStrip and never read | Remove `onSelectOffTrailMode` from `NavStatusStrip`, `NavStatsSheet`, `NavigationScreen`, and the three widget test constructors. | S | verified | yes |
| **NAV-16** | L1 | low | `app/lib/components/navigation/gps_diagnostics_sheet.dart:13-15,162-165` (+1) | Dead provider gpsHealthListenableProvider defaults to null and has zero override sites | Remove `gpsHealthListenableProvider` and read `widget.snapshotListenable` / `gpsHealthListenable` directly. | S | verified | yes |
| **NAV-17** | L1 | low | `app/lib/components/navigation/nav_button_row.dart:102-125` (+1) | Dead constructor parameters on NavButtonRow (showingElevation, statsProviderInstance, onTogglePause, onToggleElevation) are never read in build | Remove the 4 unused parameters from `NavButtonRow` and drop the unneeded `ListenableBuilder(listenable: _sheetElevationToggle)` around `NavButtonRow` in `navigation_screen.dart:5289-5305`. | S | verified | yes |
| **NAV-18** | L1 | low | `app/lib/services/tracelet_position_source.dart:63,88-90,483-499` | Dead TraceletPositionSource.isMovingStream keeps a broadcast StreamController and speedMotion subscription active with zero listeners | Delete `isMovingStream`, `_movingController`, `_onSpeedMotionChange`, and the `onSpeedMotionChange` subscription (`_motionSub`) from `TraceletPositionSource`. | S | verified | yes |
| **NAV-19** | L1 | low | `app/lib/services/navigation/nav_lock_screen_presenter.dart:13-15` | Dead empty class NavLockScreenSnapshot left in nav_lock_screen_presenter.dart | Delete `NavLockScreenSnapshot`. | S | verified | yes |
| **NAV-21** | L5 | low | `app/lib/util/navigation/lookahead_trail_smoother.dart:71-90` (+1) | LookaheadTrailSmoother.smooth falls back to O(n) full-trail polyline projection per fix whenever activeSegmentHintIndex is null | Pass a cheap distance/anchor gate into `LookaheadTrailSmoother.smooth` or skip polyline projection when `activeSegmentHintIndex == null` (letting the worker/matcher supply the initial trail segment first). | S | verified | yes |
| **OPS-01** | L1 | low | `app/pubspec.yaml:31-31` (+1) | Dead dependency `flutter_rotation_sensor` still in `app/pubspec.yaml` and iOS Podfile.lock | Remove `flutter_rotation_sensor: ^0.2.0` from `app/pubspec.yaml` and regenerate lockfiles (`flutter pub get` / `pod install` by owner). | S | verified | yes |
| **OPS-02** | L1 | low | `app/pubspec.yaml:48-48` | Dead dependency `latlong2` in `app/pubspec.yaml` | Remove `latlong2: ^0.9.1` from `app/pubspec.yaml`. | S | verified | yes |
| **OPS-03** | L1 | low | `app/pubspec.yaml:87-87` | Dead devDependency `json_to_arb` in `app/pubspec.yaml` | Remove `json_to_arb: ^0.1.14` from `app/pubspec.yaml` dev_dependencies. | S | verified | yes |
| **OPS-05** | L1 | low | `web/package.json:67-67` (+1) | Dead dependency `canvg` in `web/package.json` | Remove `canvg` from `web/package.json` `dependencies`. | S | verified | no |
| **OPS-06** | L1 | low | `web/package.json:52-57` (+1) | Dead/redundant dependencies `instead`, `@tiptap/extension-heading`, and `@tiptap/pm` in `web/package.json` *(Parțial — exclus: @tiptap/pm is not dead or safely removable as unused: @tiptap/core, @tiptap/extension-link, and @tiptap/extension-mention explicitly declare "@tiptap/pm": "3.32.0" in peerDependencies (web/package-lock.json:2042-2044,2217-2220,2271-2275).)* | Remove `instead`, `@tiptap/extension-heading`, and `@tiptap/pm` from `web/package.json` `dependencies`. | S | verified | no |
| **OPS-07** | L1 | low | `web/package.json:61-61` (+1) | Dead runtime dependency `@types/chart.js` in `web/package.json` | Remove `@types/chart.js` from `web/package.json`. | S | verified | no |
| **OPS-08** | L1 | low | `scripts/dem_elevation.py:28-31` (+1) | Dead constant `SKADI_URL_TEMPLATE` in `scripts/dem_elevation.py` | Either format `SKADI_URL_TEMPLATE.format(...)` inside `tile_url()` or remove `SKADI_URL_TEMPLATE`. | S | verified | no |
| **OPS-09** | L1 | low | `scripts/enrich_trail_photos_commons.py:551-559` | Dead helper `fetch_trails_needing_photos` in `scripts/enrich_trail_photos_commons.py` | Remove `fetch_trails_needing_photos` or call it from `main()`. | S | verified | no |
| **OPS-13** | L2 | low | `scripts/build_salvamont_ro.py:26-38` (+3) | Duplicated `_make_ssl_context()` across 4 scripts (and omitted in `enrich_trail_photos_commons.py`) *[agregat în `XDUP-11`]* | Move `make_ssl_context()` to `scripts/_common.py` and reuse it across all 5 HTTP-fetching scripts. | S | verified | yes |
| **OPS-14** | L2 | low | `scripts/build_salvamont_ro.py:687-712` (+2) | Duplicated `_write_text_atomic()` across 3 dataset builder scripts *[agregat în `XDUP-11`]* | Extract `write_text_atomic()` into `scripts/_common.py`. | S | verified | yes |
| **OPS-17** | L2 | low | `scripts/unpublish_long_trails.py:17-21` (+5) | `sys.path.insert` hack repeated across 6 files in `scripts/` | Keep `PYTHONPATH=scripts` in `Makefile` (or add `scripts/__init__.py` + package imports) and remove the 6 `sys.path.insert` shims. | S | verified | yes |
| **OPS-20** | L3 | low | `scripts/build_salvamont_ro.py:42-43` (+4) | Three divergent Romania bounding-box definitions across 5 scripts | Define canonical `RO_LAT_MIN, RO_LAT_MAX, RO_LON_MIN, RO_LON_MAX` once in `scripts/_common.py`. | S | verified | yes |
| **OPS-22** | L3 | low | `app/pubspec.yaml:26-26` (+2) | `app/pubspec.yaml` misplaces `flutter_launcher_icons` in `dependencies`, leaves `intl: any`, and duplicates `meta` in `dependency_overrides` *(Parțial — exclus: Drop claims that 'intl: any' should be pinned to '^0.20.2' (standard with flutter_localizations and pubspec.lock resolves 0.20.3) and that 'dependency_overrides: meta' is redundant without verifying SDK solver constraints.)* | Move `flutter_launcher_icons` to `dev_dependencies`, pin `intl: ^0.20.2` (matching `pubspec.lock`), and drop redundant `dependency_overrides: meta` if unnecessary. | S | verified | yes |
| **OPS-23** | L3 | low | `web/package.json:62-64` (+3) | `web/package.json` puts `@types/*` in runtime `dependencies` and ships 4 overlapping XML/HTML parsers | Move `@types/supercluster` and `@types/three` to `devDependencies`; evaluate unifying `sax` / `@xmldom/xmldom` or `isomorphic-xml2js`. | S | verified | no |
| **OPS-28** | L4 | low | `scripts/enrich_trail_photos_commons.py:375-398` (+1) | `enrich_trail_photos_commons.py` hardcodes `image/jpeg` for PNG/WebP, skips `_SSL_CTX`, and hardcodes `/usr/bin/curl` | Use `mimetypes.guess_type(filename)[0] or 'application/octet-stream'` in `build_photo_upload_body`, pass `context=make_ssl_context()`, and use `shutil.which('curl')` in fallback. | S | verified | no |
| **OPS-33** | L5 | low | `.github/workflows/go.yml:34-46` (+1) | `.github/workflows/go.yml` formats and vets `db/` only, skipping `plugins/` Go modules | Add `plugins-fmt` and `plugins-vet` targets to `Makefile` (looping over `plugins/{sdk,hammerhead,komoot,strava}`) and invoke them in `.github/workflows/go.yml`. | S | verified | yes |
| **PLAN-08** | L5 | low | `app/lib/components/route_planner/settings_tab.dart:15-90` | App-wide outdoor preference providers live inside UI widget file settings_tab.dart | Move SmartOutdoorPrefsNotifier, smartOutdoorPrefsProvider, fitnessPaceProvider, maxSacGradeProvider, and avoidSteepHillsProvider to app/lib/provider/smart_outdoor_prefs_provider.dart and re-export or update imports. | S | verified | yes |
| **PLAN-09** | L4 | low | `app/lib/provider/route_anchor_provider.dart:92-123` | RouteAnchorsState.estimatedDurationSeconds sums raw segments instead of walking orderedSegments | Iterate orderedSegments instead of segments in RouteAnchorsState.estimatedDurationSeconds. | S | verified | yes |
| **PLAN-22** | L1 | low | `app/lib/util/route/multi_day_plan_store.dart:21-73` (+1) | MultiDayPlanStore is write-only in production: loadAll (external) and delete have zero app/lib callers | Either surface saved plans with delete/open actions in MultiDayPlannerScreen or Me/Library, or remove MultiDayPlanStore if GPX file export was the intended output. | M | verified | yes |
| **PLAN-23** | L1 | low | `app/lib/components/route_planner/planner_poi_overlay.dart:10-55` | PlannerPoiOverlay composite widget is test-only | Delete PlannerPoiOverlay and test PlannerPoiFilterBar and PlannerPoiMiniCard directly in planner_poi_service_test.dart. | S | verified | yes |
| **PLAN-24** | L1 | low | `app/lib/util/route/trip_assistant_scorer.dart:26-27` (+1) | TripAssistantQuery.userLat and userLon are dead (unread) fields | Remove userLat/userLon from TripAssistantQuery or implement proximity preference scoring when provided. | S | verified | yes |
| **PLAN-25** | L1 | low | `app/lib/util/route/planner_handoff.dart:239-252` | snapShapeToRoads wrapper in planner_handoff.dart is test-only | Remove snapShapeToRoads and update planner_handoff_test.dart to call snapShapeToRoadsResult. | S | verified | no |
| **PLAN-26** | L1 | low | `app/lib/util/route/track_position_matcher.dart:166-188` | TrackPositionMatcher.update is test-only | Remove TrackPositionMatcher.update and port track_position_matcher_test.dart to matchDetailed. | S | verified | yes |
| **PLAN-27** | L1 | low | `app/lib/provider/route_anchor_provider.dart:81` | RouteAnchorsState.canCloseLoop getter is dead | Either delete RouteAnchorsState.canCloseLoop or use routeState.canCloseLoop in RouteAnchorListTab. | S | verified | yes |
| **PLAN-28** | L1 | low | `app/lib/util/route/route_surface_waytype_analyzer.dart:70-80` (+1) | RouteTypedSpan.maxGradePct is write-only in production (test-only) | Remove maxGradePct from RouteTypedSpan (or consume it in RouteIntelligenceAnalyzer/UI if intended for steep-span display). | S | verified | yes |
| **PLAN-29** | L1 | low | `app/lib/services/planner_poi_service.dart:338-350` (+2) | PlannerPoiService._loadBundledAssets catch retry branch is dead (unreachable) | Have _loadSalvamontAsset and _loadPeaksAsset return bool (loaded successfully), set _bundledLoaded = salvamontOk && peaksOk, or remove the dead catch block. | S | verified | yes |
| **PLAN-30** | L4 | low | `app/lib/routes/route_planner_screen.dart:1218` (+4) | Hardcoded inline Romanian/English UI strings bypass AppLocalizations across 4 planner components | Move all user-visible strings to app_en.arb / app_ro.arb and read via AppLocalizations. | M | verified | yes |
| **PLAN-31** | L5 | low | `app/lib/components/route_planner/settings_tab.dart:97-105` (+2) | RouteAnchorSheet passes shared DraggableScrollableSheet controller to SettingsTab and ElevationTab despite SettingsTab doc contract | Remove scrollController from SettingsTab and ElevationTab (matching SettingsTab's docstring) or update the docstring to document the _activeIndex handoff if sheet-scroll drag from those tabs is required. | S | verified | yes |
| **PLAN-32** | L2 | low | `app/lib/util/route/map_matcher.dart:526-528` | RouteMapMatcher._candidatesInWindow recomputes great-circle distance per candidate instead of using _cumulative | Replace SphericalGreatCircle(a).distanceTo(b) with _cumulative[i + 1] - _cumulative[i]. | S | verified | no |
| **PLAN-33** | L4 | low | `app/lib/provider/route_anchor_provider.dart:92-106` | RouteAnchorsState.orderedSegments walks beforeAnchorId -> afterAnchorId without a visited-id cycle guard | Track visited anchor IDs (`final visited = <String>{}; while (visited.add(currentId) && ...)`). | S | verified | yes |
| **SAFE-06** | L3 | low | `app/lib/services/ble/ble_mesh_protocol.dart:17-269` (+2) | God file ble_mesh_protocol.dart (1411 lines) mixes wire framing, 4 packet codecs, and 256-slot deduplicator | Split into `ble_sync_framing.dart` (lines 17-269 + 1056-1075), `ble_packet_codecs.dart` (lines 271-1054), and `ble_packet_deduplicator.dart` (lines 1077-1411), re-exported from `ble_mesh_protocol.dart`. | M | verified | no |
| **SAFE-09** | L2 | low | `app/lib/components/navigation/sos_signal_card.dart:24-34` (+3) | Duplicated geo haversine in sos_signal_card.dart and incoming_sos_bus.dart instead of canonical haversineMeters / navDistanceM | Replace `_signalHaversineM` with `navDistanceM` (or `sosDistanceMeters` backed by `navDistanceM`), removing the extra `maplibre` import from `incoming_sos_bus.dart`. | S | verified | yes |
| **SAFE-10** | L1 | low | `app/lib/components/navigation/sos_signal_card.dart:43-53` (+1) | SosSignalCard.elevationM is write-only (passed by SosTriggerDialog, never read in _SosSignalCardState) | Remove the unused `elevationM` field from `SosSignalCard` (and its argument in `sos_banner_and_dialog.dart:285`), or pass it through if `findBestGsm112SignalSpot` needs a fallback elevation when DEM is absent. | S | verified | yes |
| **SAFE-11** | L1 | low | `app/lib/services/sos/sos_radio.dart:31-75` | SosRadioRouter.register, unregister, _override, and _airSubs are dead; _air StreamController also has no dispose *(Parțial — exclus: Drop the claim that `_airSubs` is dead: `_airSubs` stores the active `StreamSubscription<bool>` for `_fallback.airState` created by `watchAir()` -> `_watch(_fallback)` (`sos_controller.dart:301`, `sos_radio.dart:65-75`).)* | Remove `SosRadioRouter` (point `sosRadioProvider` directly at `sosBleBroadcasterProvider` implementing `SosRadio` & `SosRadioHealth`) or add `dispose()` if override support is still planned. | S | verified | no |
| **SAFE-12** | L1 | low | `app/lib/services/ble/ble_mesh_engine.dart:143-146` (+1) | BleMeshEngine constructor callbacks (onGroupPosCallback, onSosAlertCallback, onSosAckCallback, onSosResolvedCallback) are dead | Delete the 4 dead callback fields, constructor parameters, and `.call(decoded)` invocations in `BleMeshEngine`. | S | verified | yes |
| **SAFE-13** | L1 | low | `app/lib/services/ble/ble_mesh_engine.dart:274-277` (+1) | BleMeshEngine.radioModeListenable, sosPowerPhaseListenable, and clearLocalSosAlert are dead | Remove `radioModeListenable`, `sosPowerPhaseListenable`, and `clearLocalSosAlert` from `BleMeshEngine`. | S | verified | yes |
| **SAFE-14** | L1 | low | `app/lib/services/power/mountain_motion_channel.dart:7-14` (+2) | MountainMotionEventKind.battery handler is dead on the Android/iOS native bridge (never emitted by either plugin) | Either emit battery-change events from `MountainMotionPlugin.kt`/`MountainMotionPlugin.swift` if push updates are desired, or remove `MountainMotionEventKind.battery` and its switch branch. | S | verified | yes |
| **SAFE-15** | L1 | low | `app/lib/services/sos/sos_sender.dart:725-726` | SosSender.isStillActiveOnServer is dead (superseded by serverStatusOf) | Remove `isStillActiveOnServer` and update the doc comment on `serverStatusOf`. | S | verified | no |
| **SAFE-16** | L1 | low | `app/lib/services/sos/incoming_sos_bus.dart:18-20` | IncomingSosSource.sse enum variant is dead (never constructed anywhere) | Remove `sse` from `IncomingSosSource` until an actual SSE-only consumer distinction exists. | S | verified | yes |
| **SAFE-17** | L1 | low | `app/lib/services/ble/sos_crypto_and_outbox.dart:212-214` (+1) | SosOriginCredentials.verifyPreimage, verifyBytes, and clientSosIdBytes are dead; sosSecretBytes and sosClaimHashBytes are test-only | Delete `verifyPreimage`, `verifyBytes`, `clientSosIdBytes` / `_clientSosIdBytes`; optionally annotate `sosSecretBytes`/`sosClaimHashBytes` `@visibleForTesting` or decode via `tryHexToBytes` in the test. | S | verified | no |
| **SAFE-18** | L1 | low | `app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:375-420` | RescueCoordinatesAndSignalCard is test-only and silently drops its trailPoints parameter | Update `sos_112_and_waze_photo_test.dart` to construct `SosHereCard` directly and delete `RescueCoordinatesAndSignalCard`. | S | verified | no |
| **SAFE-19** | L1 | low | `app/lib/services/ble/ble_mesh_engine.dart:80-83` (+1) | BleNativeState.advertiseError is test-only (parsed from native getState, never read in production Dart) | Log `state.advertiseError` in `_confirmAdvertising` when `!state.advertising`, or drop the unused field if `advertiseState` event logging suffices. | S | verified | yes |
| **SAFE-20** | L1 | low | `app/lib/services/ble/ble_mesh_protocol.dart:566-589` (+1) | BleSosAlertPacket.batteryCritical wire flag is test-only (never set in production) | Keep wire-bit test coverage if reserved in protocol spec, or wire `MountainBatterySnapshot` <= 15% into `SosSendRequest` / `BleSosAlertPacket`. | S | verified | no |
| **SAFE-21** | L1 | low | `app/lib/services/ble/ble_mesh_protocol.dart:958-960` | BleSosResolvedPacket.statusCancelled constant is dead (never constructed in app/lib or app/test) | Either pass `statusCancelled` on self-cancel in `_broadcastResolvedPacket` (if rescuers distinguish cancel vs resolved) or document `0x02` as reserved. | S | verified | no |
| **SAFE-22** | L4 | low | `app/lib/services/ble/nearby_peer_counter.dart:26-48` (+1) | NearbyPeerCounter runs two full-map scans on every BLE event and has no max-peer cap | Move `_evictExpiredAt(now)` to the 15s timer tick (or throttle it inside `record`), replace `updateAll` with a single clamp check during eviction, and cap `_lastSeenByPeer` (e.g. 256 entries, evicting oldest). | S | verified | no |
| **SAFE-23** | L4 | low | `app/lib/services/sos/incoming_sos_bus.dart:198-200` (+3) | Unbounded session-lifetime collections in IncomingSosBus, IncomingSosBleBridge, and SosSender | Cap `_resolved` / `_resolvedKeys` / `_known` (e.g. LRU or 6h TTL matching `kBleTombstoneWindowSec`), and stop/remove `_watches[clientSosId]` when `clearMyPendingSos` / `moveMySosToPendingResolve` completes. | S | verified | yes |
| **SAFE-24** | L4 | low | `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt:133-146` (+1) | MainActivity.kt leaks AssetFileDescriptor on MediaPlayer failure, and MountainMotionPlugin.kt returns false when only stepCounterSensor succeeds | Wrap `afd` in `resources.openRawResourceFd(R.raw.sos_alarm).use { afd -> ... }` in `MainActivity.kt`, and return `accelRegistered \|\| stepRegistered` from `startStepMonitoringInternal()` in `MountainMotionPlugin.kt`. | S | verified | yes |
| **SAFE-25** | L2 | low | `app/lib/services/ble/sos_crypto_and_outbox.dart:1822-1883` (+3) | Duplicated JSON coercion helpers (sos_crypto_and_outbox.dart vs trail_live_models.dart) and battery-status readers (Android & iOS plugins) | Share public `jsonOptStr`/`jsonNumDouble`/`jsonOptDouble`/`jsonNumInt`/`jsonOptInt`/`jsonBoolVal` helpers across `sos_outbox_models.dart` and `trail_live_models.dart`, and have `readBatterySnapshot` delegate to a shared battery-percent helper in each native plugin. | S | verified | yes |
| **SAFE-26** | L2 | low | `app/lib/components/navigation/sos_banner_and_dialog.dart:797-809` (+3) | Duplicated clipboard-copy + SnackBar feedback in 3 SOS widgets and trivial _formatCoordPair wrapper | Extract `copyTextWithFeedback(BuildContext context, String text, String message)` in `sos_ui_helpers.dart` and call `formatSosCoordPair` directly in `SosHereCard`. | S | verified | yes |
| **SAFE-27** | L4 | low | `app/lib/components/navigation/my_sos_overlay.dart:187-214` | MySosOverlay.build recomputes resolveNearestSalvamont on every Riverpod rebuild | Memoize `resolveNearestSalvamont` in a Riverpod `Provider.family` keyed by rounded `(lat, lon, ele, langCode)` or in a `ConsumerStatefulWidget` when `(lat, lon, ele, langCode, ds)` changes. | S | verified | yes |
| **TRAIL-20** | L2 | low | `app/lib/components/trail/page/trail_stats_row.dart:190-195` (+3) | TrailStatsRow wraps non-throwing GPX helpers in dead UnimplementedError catches, masks unitProvider errors by string match, and has identical ternary branches | Remove the dead on UnimplementedError blocks around computeTrailMetrics and isLoop; pass unit explicitly or override unitProvider in widget tests instead of catching UnimplementedError in production UI; set cycling fallback surface to gravel or forestRoad if intended, or drop the ternary. | S | verified | yes |
| **TRAIL-25** | L1 | low | `app/lib/components/trail/like_button.dart:10-129` | LikeButton widget is test-only (unused in production; replaced by TrailHero/TrailPanel) | Delete app/lib/components/trail/like_button.dart and move any still-relevant guest-gate assertions to the active TrailHero/TrailPanel/comment/review like flows. | S | verified | no |
| **TRAIL-26** | L1 | low | `app/lib/util/gpx/watch_gpx_exporter.dart:145-297` (+2) | WatchGpxExporter.buildRouteCoursePoints and includeRouteCoursePoints are flag-dead / test-only in production | Either pass includeRouteCoursePoints: true (and localeCode) from TrailPanel when exporting, or remove the unused branch if watch firmware course points are not shipped. | S | verified | yes |
| **TRAIL-27** | L1 | low | `app/lib/services/trail_nearby_places_service.dart:52-120` (+3) | TrailNearbyPlaces.springs, transitStops, TrailWaterPoint, and TrailTransitStop are test-only (never queried or read in production) | Remove TrailWaterPoint, TrailTransitStop, and the springs/transitStops branches from TrailNearbyPlaces and its cache (or add the Overpass clauses and wire them to UI if intended). | S | verified | yes |
| **TRAIL-28** | L1 | low | `app/lib/util/tour/post_tour_highlight_scanner.dart:80-82` (+1) | PostTourHighlightScanner.prepareUploadBytes is dead code; selectPhotosInTourWindow and isPhotoBytesInTourWindow are test-only *[aceeași cauză cu `XDEAD-15`]* | Remove PostTourHighlightScanner.prepareUploadBytes; either adopt selectPhotosInTourWindow in TourDoneScreen or migrate photo_window_test.dart onto isExifInTourWindow and delete the unused wrappers. | S | verified | yes |
| **TRAIL-29** | L5 | low | `app/lib/components/trail/page/trail_time_card.dart:38-80` (+3) | Duplicated GPX route->trk normalization between TrailTimeCard and TrailTimeCheck, double EtaCalculator parse, and duplicated SSE dispatch in TrailLiveService | Expose normalizeTrackGpx in trail_time_check.dart and accept an optional pace multiplier in computeTrailTimeCheck so EtaCalculator.fromGpx runs once; extract a helper in TrailLiveService.connectStream for SSE event parsing and SOS notification. | S | verified | yes |
| **TRAIL-30** | L5 | low | `app/lib/util/exif.dart:30-48` (+4) | Duplicated EXIF _dmsToDecimal (missing zero-denominator guard in exif.dart), _weatherIcon, and _resolveL10n helpers | Export a shared dmsToDecimal helper in exif.dart with denominator == 0 and isFinite guards; share resolveTrailL10n(context) and wmoWeatherIcon(code) utilities. | S | verified | no |
| **TRAIL-31** | L2 | low | `app/lib/routes/trail_create_screen.dart:768-771` (+3) | Minor UI/data edge cases: silent authorId return in TrailCreateScreen, RouteWeatherStrip ignores unitProvider, TrailSalvamontCard ignores gpx.rtes, TrailSeasonalityCard hardcodes RO/EN month initials | Show account gate or error toast when authorId == null in TrailCreateScreen's updateLocal fallback; format RouteWeatherStrip temp/wind via unitProvider; fall back to gpx.rtes in TrailSalvamontCard._extractPoints; derive month initials via intl DateFormat.MMMMM(localeStr). | S | verified | yes |
| **WEB-17** | L2 | low | `web/src/lib/components/navigation/live_elevation_sheet.svelte:201-217` (+2) | Three duplicated O(N) nearest-track-point scans inside live_elevation_sheet.svelte | Extract a single findNearestTrackDistanceM(lat, lon, pts, maxDistM = 300) helper and reuse it across all three callers. | S | verified | no |
| **WEB-18** | L2 | low | `web/src/routes/api/v1/valhalla/route/+server.ts:38-43` (+3) | Valhalla proxy endpoints duplicate URL/guard/fetch boilerplate with inconsistent null checks | Add a small postValhallaJson(event, path, body) helper in web/src/lib/server/valhalla.ts that checks getValhallaUrl() first and standardizes 400/502 handling. | S | verified | yes |
| **WEB-19** | L2 | low | `web/src/lib/navigation/hybrid_rejoin_router.ts:98-106` (+1) | Duplicated extractOuterRing and extractOuterRingForLine in hybrid_rejoin_router.ts | Collapse into a single `extractCoordPairs(raw: unknown, minLen: number)` helper. | S | verified | no |
| **WEB-20** | L2 | low | `web/src/lib/util/maplibre_util.ts:108-126` (+1) | Copy-paste double appendChild of icon element in maplibre_util.ts | Remove the first redundant appendChild call in each of the three button builders (or extract a small makeIconButton helper). | S | verified | no |
| **WEB-21** | L2 | low | `web/src/lib/components/navigation/sos_modal_and_banner.svelte:89-94` (+3) | Duplicated SHORT_REASON_RO map and formatCompactDistance helper in live UI *(Parțial — exclus: The formatCompactDistance sub-claim (report_markers.ts:428-434 vs format_util.ts:52-81): format_util.ts imports SvelteKit $app/state (which is absent in pure-TS Vitest unit tests like report_markers.test.ts), lacks Math.abs() required for negative behind-deltas at report_markers.ts:475, and formats distances <10 km to 2 decimal places instead of 1.)* | Add shortLabelRo to SOS_REASON_META (or read SOS_REASON_META) and replace formatCompactDistance with formatDistance(meters, { compact: true }) if page settings are available or keep unit-aware formatting shared. | S | verified | yes |
| **WEB-22** | L1 | low | `web/src/lib/components/profile/activity_card.svelte:1-135` (+5) | Dead: Six unused Svelte components with zero references across the repository | Delete these six unreferenced Svelte components. | S | verified | no |
| **WEB-23** | L1 | low | `web/src/lib/components/footer.svelte:1-45` (+1) | Test-only: footer.svelte and notification_dropdown.svelte are only imported by tests/fixtures | Verify whether footer.svelte and notification_dropdown.svelte were intentionally retired from +layout.svelte; if retired, remove the components and migrate/delete their obsolete test fixtures. | S | verified | no |
| **WEB-24** | L1 | low | `web/src/lib/stores/trail_store.ts:193` (+9) | Dead: Nine unused store exports and dead TrailTag class with zero external callers *[include `XDEAD-10`]* | Remove the 9 dead store exports and the unused TrailTag class. | S | verified | no |
| **XDEAD-02** | L1 | low | `app/lib/services/massif_offline_pack_service.dart:222-237` (+2) | test-only / dead: Massif incremental delta-sync API (MassifDeltaPlan, computeMassifDeltaPlan, syncMassifDelta, hasChanges) is never wired to production UI *[aceeași cauză cu `MAP-10` (`syncMassifDelta`)]* | Either wire syncMassifDelta into settings_offline_regions_screen.dart for outdated massifs (and drop unused hasChanges), or remove the un-wired delta-sync API and its test. | M | verified | yes |
| **XDEAD-03** | L1 | low | `app/lib/theme/outdoor_tokens.dart:198-210` | test-only: DI-10 shouldSuggestSunMode evaluator is implemented and unit-tested but never wired into production navigation UI | Wire shouldSuggestSunMode into navigation_screen.dart to surface a dismissible Sun Mode suggestion chip, or delete the un-wired helper and its test block. | S | verified | yes |
| **XDEAD-04** | L1 | low | `app/lib/services/ble/ble_mesh_engine.dart:25-29` | dead: Four BLE mesh GATT UUID/ServiceData constants in ble_mesh_engine.dart have zero Dart references *[extinde zona `ble_mesh_engine.dart` (`SAFE-12`/`13`)]* | Remove the 4 unused Dart constants (5 lines) or pass them over bleProximityMethodChannel if single-source config is desired. | S | verified | yes |
| **XDEAD-05** | L1 | low | `app/lib/services/navigation/offline_voice_coach.dart:101-106` (+1) | dead + write-only: OfflineVoiceCoach.activeLanguage is dead and _activeLanguage is write-only | Delete _activeLanguage and activeLanguage from OfflineVoiceCoach. | S | verified | yes |
| **XDEAD-06** | L1 | low | `app/lib/util/navigation/gps_health_watchdog.dart:230-233` | dead: GpsHealthWatchdog.onStepsDelta is never called in production or tests | Delete onStepsDelta; onRejectedFix already handles recentStepsDelta directly. | S | verified | yes |
| **XDEAD-07** | L1 | low | `app/lib/routes/navigation_screen.dart:455-457` | dead: NavigationScreenState.gpsHealthNotifier getter is unused because callers read _gpsWatchdog.snapshotNotifier directly | Delete gpsHealthNotifier. | S | verified | yes |
| **XDEAD-08** | L1 | low | `db/hooks/trail_reviews.go:19-20` (+1) | test-only: ClientIDCreateGuardCollections is only checked in a test while db/main.go hardcodes the collection list | Pass hooks.ClientIDCreateGuardCollections... into app.OnRecordCreateRequest(...) in db/main.go:229. | S | verified | yes |
| **XDEAD-09** | L1 | low | `db/services/live/memory_store.go:1057-1070` (+1) | dead + test-only: LiveMemoryStore.ActiveRespondersMap is completely dead; PresenceCount is test-only | Delete ActiveRespondersMap from LiveMemoryStore; keep PresenceCount as a test helper (or move to test file in package live). | S | verified | yes |
| **XDEAD-10** | L1 | low | `web/src/lib/stores/trail_store.ts:191-193` | dead: Exported Svelte store editTrail in trail_store.ts is never imported or referenced *[inclus în `WEB-24` (`editTrail`)]* | Remove export const editTrail from web/src/lib/stores/trail_store.ts. | S | verified | yes |
| **XDEAD-11** | L1 | low | `web/src/lib/models/api/valhalla_trace_attributes_schema.ts:17-22` | dead: Exported TypeScript types TraceAttributesRequest and TraceAttributesShapePoint are never imported *[în schema nouă `J1-1`]* | Remove unused exports TraceAttributesRequest and TraceAttributesShapePoint. | S | verified | yes |
| **XDEAD-12** | L1 | low | `app/lib/util/health/calorie_estimator.dart:197-228` | dead: CalorieEstimator.estimateFromGpx (31 lines) has zero callers in production or tests | Delete CalorieEstimator.estimateFromGpx. | S | verified | yes |
| **XDEAD-13** | L1 | low | `app/lib/util/map/trail_flyover_controller.dart:33-38` (+1) | dead: lerpBearingShortestArc and TrailFlyoverController.isPlayingListenable have zero references *[suprapus parțial cu `MAP-12` (`lerpBearingShortestArc`)]* | Remove lerpBearingShortestArc and isPlayingListenable. | S | verified | yes |
| **XDEAD-14** | L1 | low | `app/lib/util/navigation/return_to_start_detector.dart:62-69` | dead: ReturnToStartDetector.maxWalkedDistanceM and setStartPosition have zero callers | Remove maxWalkedDistanceM getter and setStartPosition method. | S | verified | yes |
| **XDEAD-15** | L1 | low | `app/lib/util/tour/post_tour_highlight_scanner.dart:80-82` | dead: PostTourHighlightScanner.prepareUploadBytes is an unused forwarding wrapper around stripTourPhotoBytes *[aceeași cauză cu `TRAIL-28` (`prepareUploadBytes`)]* | Delete PostTourHighlightScanner.prepareUploadBytes. | S | verified | yes |
| **XDEAD-16** | L1 | low | `app/lib/services/trail_live_service.dart:380-394` (+1) | dead + test-only: TrailLiveService.resetOnlineNotifiedSosKeysForTest is unused even in tests; 3 sibling test hooks are test-only | Delete resetOnlineNotifiedSosKeysForTest; keep the 3 active @visibleForTesting hooks. | S | verified | yes |
| **XDEAD-17** | L1 | low | `app/lib/models/route_travel_bucket.dart:366-377` | test-only: buildCostingOptions duplicates costingOptionsFor with different parameter names and only has 1 test caller | Remove buildCostingOptions and its test assertion in fitness_pace_test.dart:435, updating the doc comment on line 16. | S | verified | yes |
| **XDEAD-18** | L1 | low | `app/lib/util/navigation/trail_maneuver_synthesizer.dart:49-58` | test-only: TrailManeuverSynthesizer.formatMarkingForVoice is only called in voice_cue_planner_test.dart while production uses formatMarkingFromTags | Switch voice_cue_planner_test.dart to formatMarkingFromTags([tag]) and remove formatMarkingForVoice. | S | verified | yes |
| **XDEAD-19** | L1 | low | `app/lib/services/trail_nearby_places_service.dart:370-385` | test-only: TrailNearbyPlacesService.fetchPlannerBbox is unused in production (planner_poi_service.dart calls tryFetchPlannerBbox) | Update planner_poi_service_test.dart:163 to call tryFetchPlannerBbox and remove fetchPlannerBbox. | S | verified | yes |
| **XDEAD-20** | L1 | low | `app/lib/util/navigation/climb_segment_detector.dart:225-233` | test-only: ClimbSegmentDetector.detectFromGpx is never called in production | Inline detect(extractNavTrackPoints(gpx)) in climb_segment_detector_test.dart:633 and remove detectFromGpx. | S | verified | yes |
| **XDEAD-21** | L1 | low | `web/src/lib/live/live_client.ts:383-387` | test-only: hasVotedOnReport in web live_client.ts is unused in production web UI | Replace hasVotedOnReport assertions in live_client.test.ts with getVotedReportsMap() and remove hasVotedOnReport. | S | verified | yes |
| **XDEAD-22** | L1 | low | `web/src/lib/server/live/vapid_push.ts:274` | test-only: isAllowedWebPushEndpoint is a redundant alias of isPublicHttpsPushEndpoint tested only for reference equality | Remove isAllowedWebPushEndpoint and its alias test in vapid_push.test.ts:29-31. | S | verified | yes |
| **XDEAD-24** | L1 | low | `app/lib/services/navigation/nav_session_persistence.dart:732-736` (+1) | test-only: ActiveRouteOverrideStore.markClearedAndDelete was superseded by clearDocumentsInBackground in production | Update nav_track_progress_replace_route_test.dart:227 to invoke ActiveRouteOverrideStore(directoryPath: docs.path).clear() directly (wrapped in unawaited) and delete markClearedAndDelete. | S | verified | yes |
| **XDUP-04** | L2 | low | `app/lib/util/navigation/weighted_gps_altitude_filter.dart:46-51` (+1) | WeightedGpsAltitudeFilter duplicates elevation gain/loss hysteresis accumulators with 0 production callers while NavigationStatsNotifier applies a second hysteresis pass | Keep `NavigationStatsNotifier` as the single elevation gain/loss accumulator (needed for baro-mode parity) and remove `_elevationGainM`/`_elevationLossM` accumulation from `WeightedGpsAltitudeFilter` (updating `weighted_gps_altitude_filter_test.dart` if it asserts them). | S | verified | yes |
| **XDUP-08** | L2 | low | `app/lib/components/trail/trail_environment_section.dart:126-138,182-187` (+3) | Weather icon mapping and ridge wind severity thresholds duplicated across Dart and Go while flood cache bypasses injected clock | Keep `db/services/env/mountain_weather.go` as single authority for `ridgeWindSeverity` (and fix `FetchGorgeFloodRisk` to use `s.currentTime()`), drop hardcoded `85.0`/`60.0` fallback checks in `trail_environment_section.dart` (or extract a shared `wmoWeatherIcon` helper used by both `trail_environment_section.dart` and `route_weather_strip.dart`). | S | verified | yes |
| **XDUP-11** | L2 | low | `scripts/build_salvamont_ro.py:1-120` (+3) | Four Python data pipeline scripts duplicate SSL context, Haversine, atomic write, and diacritic helpers *[agregă `OPS-12`..`OPS-15` (scripturi Python)]* | Keep the cleanest implementations in a small local `scripts/_geo_io.py` helper module imported by the four `scripts/*.py` CLI entry points. | S | verified | yes |
| **XDUP-12** | L2 | low | `app/lib/routes/multi_day_planner_screen.dart:114-124` (+5) | Romanian diacritic stripping chain copy-pasted identically across 6 Dart files *[suprapus cu `MAP-15` și `PLAN-20` (diacritice RO)]* | Keep a single `stripRomanianDiacritics(String)` (and `slugifyFileName` on `WatchGpxExporter`) in `app/lib/util/app_locale.dart` (or a small string helper) and call it from all 6 Dart files. | S | verified | yes |
| **CORE-25** | L6 | info | `app/lib/store/local_trail_store.dart:1058-1063` (+2) | Stale leak comment in local_trail_store.dart, unpruned _bgForegroundOnlyLocalIds in TrailSync, and dead LastFetchedFavoriteIdsNotifier.clear *(Parțial — exclus: Finder's proof output lines 519 and 1132 for _bgForegroundOnlyLocalIds do not reproduce (actual hits are 315, 510, 561, 957), and line 510 already prunes _bgForegroundOnlyLocalIds on background completion (only foreground retirement and deletion omit .remove).)* | Update the stale comment in `local_trail_store.dart`, prune `_bgForegroundOnlyLocalIds.remove(localId)` on trail retirement/deletion, and remove/merge the duplicate fallback and unused `clear` in `favorite_trails_provider.dart`. | S | verified | no |
| **CORE-26** | L6 | info | `app/lib/main.dart:1058-1064` (+3) | MainApp.build calls setLocalNotificationsAppLocale inside build() and settings screens hardcode lang == 'ro' strings | Move `setLocalNotificationsAppLocale` into a `ref.listen<Locale?>(localeProvider, ...)` in `_MainAppState.initState`, and move the hardcoded Romanian/English strings in `ConnectedDevicesScreen` and `SettingsNotificationsScreen` into `app_en.arb`/`app_ro.arb`. | S | verified | yes |
| **GO-20** | L2 | info | `db/routes/trail_live_watch.go:484-513` (+1) | Duplicated WatchMemberDto mapping in trail_live_watch.go vs cachedMemberToDto in trail_live_groups.go | Extract normalizedGroupMemberFields(m, now) or cachedMemberToWatchDto(m, now) in trail_live_groups.go / trail_live_watch.go. | S | verified | yes |
| **GO-21** | L2 | info | `plugins/hammerhead/main.go:178-186` (+2) | Duplicated fail() error-marshaling helper across all three WASM plugins | Move Fail(code, message string) int32 into plugins/sdk/host_http.go (//go:build tinygo) and call sdk.Fail in the three plugins. | S | verified | no |
| **GO-27** | L1 | info | `db/federation/undo.go:177-179,254-256` (+2) | test-only: processUnfollowActivity, processUnlikeActivity, SyncFirmsActiveFires, ScanDisturbanceTiles | Delete the 4 wrappers and update the two test files to call undoFollow/undoLike(..., nil) and *WithBroadcast(..., nil). | S | verified | no |
| **GO-28** | L1 | info | `plugins/hammerhead/types.go:5` (+3) | dead: unused instanceRef type alias in all 3 plugins and unused BoolOption in plugins/sdk | Remove unused instanceRef aliases from the 3 plugins (and remove BoolOption or document/test it if intended as part of the public SDK). | S | verified | no |
| **GO-29** | L1 | info | `db/services/trailmerge/service.go:264-279` | dead parameter: deleteSource bool in trailmerge.CanMerge is unused | Either remove deleteSource from CanMerge if deleting/merging always requires source ownership, or gate canDeleteTrail on deleteSource if non-destructive merges are permitted. | S | verified | no |
| **GO-31** | L6 | info | `db/routes/trail_leaderboard.go:20-34` (+1) | Duplicated Europe/Bucharest timezone loader in trail_leaderboard.go and mountain_weather.go | Expose util.BucharestLocation() (embedding _ 'time/tzdata' once) and reuse it in routes and services/env. | S | verified | no |
| **GO-32** | L6 | info | `db/hooks/trail_reviews.go:155,163` (+1) | Uncached FindCollectionByNameOrId calls on hot hooks and merge paths | Switch to app.FindCachedCollectionByNameOrId and hoist collection lookup out of the mergeExistingSummitLogs loop. | S | verified | yes |
| **MAP-30** | L6 | info | `app/lib/components/base/trail_map.dart:185-231` (+1) | TrailMap and TrailCollectionMap duplicate MapOptions caching and Android composition mode selection | Extract a shared `buildWandererMapOptions(...)` helper in `app/lib/util/map/` used by both `TrailMap` and `TrailCollectionMap`. | S | verified | yes |
| **OPS-11** | L1 | info | `db/main.go:45-49` | Stale reference to non-existent `deploy/README` in `db/main.go` | Add `deploy/README.md` documenting production env/proxy setup or update `db/main.go:48` to point to `.env.example` / `deploy/docker-compose.prod.yml`. | S | verified | yes |
| **OPS-24** | L3 | info | `db/go.mod:35-68` | `db/go.mod` mixes direct and `// indirect` dependencies inside a third `require` block | Run `cd db && go mod tidy` during a maintenance commit so direct and indirect blocks are cleanly separated. | S | verified | no |
| **OPS-35** | L6 | info | `app/analysis_options.yaml:1-14` (+1) | `app/analysis_options.yaml` enables only baseline `flutter_lints` with zero custom safety rules, and CI runs `--no-fatal-infos` | Add `linter: rules:` in `app/analysis_options.yaml` (`unawaited_futures`, `cancel_subscriptions`, `close_sinks`, `avoid_print` in `lib/`) starting with existing debt cleaned incrementally, and remove `--no-fatal-infos` once clean. | M | verified | yes |
| **OPS-36** | L6 | info | `fixtures/gpx-corpus/README.md:44-45` (+1) | Missing cross-language golden vectors in `fixtures/` for 6 shared Dart/TS algorithms, plus stale paths in `fixtures/gpx-corpus/README.md` | Update `fixtures/gpx-corpus/README.md` (`16` fixtures and `app/test/util/gpx/corpus_test.dart`), and add shared JSON golden vectors under `fixtures/` (e.g. `fixtures/eta-tobler/`, `fixtures/off-trail-router/`, `fixtures/peak-finder/`, `fixtures/emergency-viewshed/`) consumed by both Vitest and `flutter test`. | M | verified | no |
| **OPS-37** | L6 | info | `contracts/fixtures/go_consent_required.json:1-11` (+2) | `contracts/fixtures/` covers only error envelopes (with Go/Web schema drift) and lacks live SSE, SOS, and header contracts | Add golden contract fixtures under `contracts/fixtures/` for live SSE events (`sos`, `presence`, `report`, `group`), SOS create/relay responses, and `X-Min-App-Version` headers tested by Go, Web, and Flutter. | M | verified | no |
| **OPS-38** | L6 | info | `scripts/dem_elevation.py:230-256` (+1) | `scripts/dem_elevation.py` uses a simpler hysteresis accumulator than the GPX-corpus `finalElevationGain` state machine | Optionally add a Python corpus test against `fixtures/gpx-corpus/` or align `dem_elevation.py` with the documented `finalElevationGain` algorithm. | M | verified | no |
| **PLAN-34** | L5 | info | `app/lib/util/route/multi_day_stage_splitter.dart:90-126` | Local adapter class RidgeSunsetCalculator in multi_day_stage_splitter.dart shadows naming of ridge_sunset_calculator.dart | Rename the adapter in multi_day_stage_splitter.dart to StageSunsetEvaluator (or accept a DemTileGrid + callback directly on MultiDayStageSplitter.split) and reuse one empty DemTileGrid sentinel. | S | verified | yes |
| **PLAN-35** | L6 | info | `app/lib/components/route_planner/route_anchor_sheet.dart:122-131` | TabBar.onTap in RouteAnchorSheet returns a Set<void> literal instead of a block statement | Replace => { ... } with a block body (_) { if (...) { ... } }. | S | verified | yes |
| **WEB-25** | L1 | info | `web/src/lib/live/live_client.ts:1-22` (+5) | Unused export modifiers and 10 unused exported types in live_client.ts | Drop the `export` keyword from internal helpers (`quantizeMeter1`, `generateRandomDeviceToken`, `recordLocalReportVote`, `normalizeReportDto`, `normalizeGroupMemberDto`, `normalizeGroupSessionDto`) and unused intermediate types when splitting live_client.ts (WEB-03). | S | verified | yes |
| **WEB-26** | L6 | info | `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:2654-2729` (+1) | Unconditional window.__wandererNavTest hook in navigate/+page.svelte and commented dead code in trail/edit | Delete the commented-out blocks in trail/edit/[id]/+page.svelte (lines 536-551, 651, 862, 927) and gate __wandererNavTest behind a build/test flag if E2E runs against dev/test builds. | S | verified | yes |
| **XDEAD-23** | L1 | info | `app/lib/theme/theme.dart:9` (+1) | test-only: AppTheme.lightTheme is bypassed in main.dart and only used as a test fixture | Keep lightTheme as a canonical shorthand (or use AppTheme.lightTheme in main.dart when sunMode is false). | S | verified | yes |
| **XDEAD-25** | L1 | info | `db/services/live/rate_limiter.go:226-235` (+1) | test-only: SlidingWindowLimiter.TotalTrackedKeys and GenerateTestSubscriberKeys are test-only exports in db/services/live | Keep TotalTrackedKeys only if exposed on a test-build helper (or guard with //go:build test), and move GenerateTestSubscriberKeys into a shared test helper or call webpush.GenerateVAPIDKeys() directly in tests. | S | verified | yes |
| **XDUP-18** | L5 | info | `app/lib/services/sos/sos_sender.dart:115,447-460` (+4) | SOS request timeout and packet-age / 6h expiry contract drift across Dart, TypeScript, and Go *(Parțial — exclus: Drop the claim that SOS_ATTEMPT_MAX_AGE_MS (10 min) or Dart's stale 6 h comments cause packet-age/6 h expiry contract drift at runtime; owner SOS is never expired by Dart or Go, and SOS_ATTEMPT_MAX_AGE_MS is an unrelated UI modal retry-ID reuse window.)* | Keep Go `trail_live.go` as the single server-side TTL authority (owner SOS never silently expired; relay cutoff 24h), fix the stale `6h` comment/assumption in `trail_live_service.dart` / `sos_sender.dart`, and align `SOS_REQUEST_TIMEOUT_MS` across Dart (`20s`) and web (`12s`). | M | verified | yes |

### 3.1 Dovezi verificate (verdict, citat verbatim, dovadă)

Fiecare constatare confirmată sau parțial confirmată din tabelul de mai sus are mai jos verdictul verificatorului din `20-verify-*.md`, citatul verbatim din cod și comanda+rezultatul verificat:

#### CORE-01 — `CONFIRMED` (20-verify-01.md), severitate `high`
- **Locație:** `app/lib/services/outbox/live_outbox.dart:746-757`, `app/lib/provider/auth_provider.dart:330-339`, `app/lib/provider/auth_provider.dart:407-410`
- **Notă verificator:** When a session expires in Auth.build (335) or _expireSession (409), box.removeAll() clears UserEntity so currentAccountId(store) returns null while Auth deliberately preserves unsynced trails via releaseStaleTrailsToGuestProvider. Any subsequent LiveOutboxNotifier._flushOnce (on app resume, connectivity return, or 5m timer) evaluates owner != null && owner != currentUser as true and permanently deletes the expired user's queued items and photo files before they can sign back in. *(Quote check: PASS (app/lib/services/outbox/live_outbox.dart:746-757; app/lib/provider/auth_provider.dart:334-335); Guards: Checked LiveOutboxNotifier.flush/_runFlushLoop/_initialize/onAppResumed, liveOutboxCurrentUserIdProvider (delegates to currentAccountId(store)), Auth.build/_expireSession/logout in auth_provider.dart, and live_outbox_test.dart (992-1037). No guard skips owned items when currentUser == null, and tests only cover userA->userB and null->userA.)*
- **Citat verbatim:**
```text
// app/lib/services/outbox/live_outbox.dart:746-757
    final currentUser = _currentUserId();
    for (final item in snapshot) {
      if (!ref.mounted) return;
      final owner = item.ownerUserId;
      if (owner != null && owner != currentUser) {
        debugPrint(
          'LiveOutboxNotifier: dropping ${item.kind.wireValue} item '
          '${item.id} queued by another account',
        );
        await _store.remove(item.id, deleteFiles: true);
        continue;
      }
// app/lib/provider/auth_provider.dart:334-335
      _writeLastAccountId(store, savedUserEntity.id);
      box.removeAll();
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'ownerUserId' -- app/lib/services/outbox`
```text
app/lib/services/outbox/live_outbox.dart:447:      ownerUserId: _currentUserId(),
app/lib/services/outbox/live_outbox.dart:471:      ownerUserId: _currentUserId(),
app/lib/services/outbox/live_outbox.dart:557:      ownerUserId: _currentUserId(),
app/lib/services/outbox/live_outbox.dart:604:      ownerUserId: _currentUserId(),
app/lib/services/outbox/live_outbox.dart:697:      ownerUserId: _currentUserId(),
app/lib/services/outbox/live_outbox.dart:749:      final owner = item.ownerUserId;
```
  - Verificare Faza 2: `git grep -n --untracked -w 'ownerUserId' -- app/lib/services/outbox -> 7 matches in live_outbox.dart (447, 469, 506, 558, 605, 698, 749) and 7 in live_outbox_store.dart (74, 90, 119, 133, 148, 196, 208)`

#### MAP-03 — `CONFIRMED` (20-verify-05.md), severitate `high`
- **Locație:** `app/lib/services/massif_offline_pack_service.dart:829-863`, `app/lib/services/tile_repository_manager.dart:267-305`, `app/lib/routes/settings_offline_regions_screen.dart:1414-1436`, `app/lib/components/trail/page/trail_getting_there_card.dart:103-122`
- **Notă verificator:** Verified behavior bug in normal use: cancelling a massif pack download during a multi-MB region download cannot cancel the underlying Dio transfer (it keeps running in the background while UI resets), region download progress is never surfaced, TileRepositoryStatus state/notifications/re-entry guard are bypassed, and TrailGettingThereCard leaves regionListNotifierProvider stale after completion so the pack still appears un-downloaded. *(Quote check: PASS (app/lib/services/massif_offline_pack_service.dart:829-860, app/lib/components/trail/page/trail_getting_there_card.dart:118-122); Guards: Checked TileRepositoryManager.startVectorDownload/startDemDownload (app/lib/services/tile_repository_manager.dart:267-443), TileRepositoryStatus (app/lib/provider/region/tile_repository_provider.dart:61-215), SettingsOfflineRegionsScreen._downloadMassif (1414-1436), and TrailGettingThereCard._startMassifDownload (103-122). Neither production MassifOfflinePackService caller passes downloadRegionVector/downloadRegionDem, startVectorDownload/startDemDownload accept no CancelToken (creating internal tokens only), onProgress is never passed, and TrailGettingThereCard never invalidates regionListNotifierProvider.)*
- **Citat verbatim:**
```text
// app/lib/services/massif_offline_pack_service.dart:829-863
    final vectorDownloader =
        downloadRegionVector ?? tileRepositoryManager?.startVectorDownload;
    final demDownloader =
        downloadRegionDem ?? tileRepositoryManager?.startDemDownload;

    for (final region in overlapping) {
      if (sharedToken.isCancelled) {
        ...
        return;
      }
      final vectorDone =
          region.vectorPackage.target?.status == PackageStatus.downloaded;
      if (!vectorDone && region.vectorUrl != null && vectorDownloader != null) {
        await vectorDownloader(region.path);
        bytesDone += region.vectorSize ?? _defaultFallbackVectorBytes;
      }
      if (sharedToken.isCancelled) return;
      final demDone =
          region.demPackage.target?.status == PackageStatus.downloaded;
      if (effectiveProfile.includeDem &&
          !demDone &&
          region.demUrl != null &&
          demDownloader != null) {
        await demDownloader(region.path);

// app/lib/components/trail/page/trail_getting_there_card.dart:118-122
      if (mounted) {
        try {
          ref.invalidate(trailLibraryProvider);
        } catch (_) {}
      }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'startVectorDownload' -- app/lib`
```text
app/lib/provider/region/tile_repository_provider.dart:88:        .startVectorDownload(
app/lib/services/massif_offline_pack_service.dart:702:        downloadRegionVector ?? tileRepositoryManager?.startVectorDownload;
app/lib/services/massif_offline_pack_service.dart:830:        downloadRegionVector ?? tileRepositoryManager?.startVectorDownload;
app/lib/services/tile_repository_manager.dart:247:        (String path) => startVectorDownload(path);
app/lib/services/tile_repository_manager.dart:267: 
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'startVectorDownload' -- app/lib web db plugins scripts -> 12 hits (only production callers are tile_repository_provider.dart:88, tile_repository_manager.dart:247, and massif_offline_pack_service.dart:702,830); downloadRegionVector has 0 production callers; downloadVector is used by settings_offline_regions_screen.dart and trail_download_state_provider.dart`

#### NAV-02 — `CONFIRMED` (20-verify-06.md), severitate `high`
- **Locație:** `app/lib/services/navigation/nav_track_progress_controller.dart:1646-1679`, `app/lib/services/navigation/nav_terrain_worker_isolate.dart:699-737`
- **Notă verificator:** When the off-trail sheet is open, shortestSafe and minClimb reroute requests are sent with the same generation; the worker handles minClimb with gen == latestGen and cancels activeValhallaCancel from shortestSafe, dropping shortestSafe's Valhalla hybrid route in normal online off-trail use (high severity). *(Quote check: PASS (app/lib/services/navigation/nav_track_progress_controller.dart:1646-1659; app/lib/services/navigation/nav_terrain_worker_isolate.dart:699-708); Guards: Inspected nav_track_progress_controller.dart:1646-1679 and nav_terrain_worker_isolate.dart:699-790; no guard checks mode or gen > latestGen before cancelling activeValhallaCancel.)*
- **Citat verbatim:**
```text
// app/lib/services/navigation/nav_track_progress_controller.dart:1646-1660
    final modesToCompute = _offTrailSheetOpen
        ? const <OffTrailMode>[OffTrailMode.shortestSafe, OffTrailMode.minClimb]
        : <OffTrailMode>[_offTrailMode];
    if (worker != null && !worker.isDisposed) {
      for (final mode in modesToCompute) {
        unawaited(
          worker
              .computeReroute(
                generation: myGen,
// app/lib/services/navigation/nav_terrain_worker_isolate.dart:699-708
      if (cmd == 'reroute') {
        final gen = raw[2] as int;
        if (gen < latestGen) {
          out.send(<Object?>[reqId, 'null']);
          return;
        }
        latestGen = gen;
        activeValhallaCancel?.cancel('superseded');
        activeValhallaCancel = null;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked activeValhallaCancel -- app/lib/services/navigation/nav_terrain_worker_isolate.dart`
```text
app/lib/services/navigation/nav_terrain_worker_isolate.dart:498:  CancelToken? activeValhallaCancel;
app/lib/services/navigation/nav_terrain_worker_isolate.dart:590:      activeValhallaCancel?.cancel('superseded');
app/lib/services/navigation/nav_terrain_worker_isolate.dart:591:      activeValhallaCancel = null;
app/lib/services/navigation/nav_terrain_worker_isolate.dart:595:      activeValhallaCancel?.cancel('dispose');
app/lib/services/navigation/nav_terrain_worker_isolate.dart:706:        act
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked activeValhallaCancel -- app/lib/services/navigation/nav_terrain_worker_isolate.dart -> lines 498,590,591,595,706,707,770`

#### PLAN-01 — `CONFIRMED` (20-verify-10.md), severitate `high`
- **Locație:** `app/lib/components/route_planner/settings_tab.dart:140-186`, `app/lib/provider/route_anchor_provider.dart:111-165`, `app/lib/util/route/route_intelligence_analyzer.dart:75-85`, `app/lib/util/route/route_intelligence_analyzer.dart:237-254`
- **Notă verificator:** Confirmed double-application of FitnessPaceLevel to Valhalla-routed segments in RouteIntelligenceAnalyzer and desync between the intelligence banner and ElevationTab/RouteAnchorListTab duration readouts. *(Quote check: PASS (app/lib/components/route_planner/settings_tab.dart:144-152, app/lib/provider/route_anchor_provider.dart:111-123, app/lib/util/route/route_intelligence_analyzer.dart:75-84, 251-254); Guards: settings_tab.dart:140-241, route_travel_bucket.dart:322-377, route_anchor_provider.dart:111-165, 280-308, route_intelligence_analyzer.dart:60-267, elevation_tab.dart:28-30, route_anchor_list_tab.dart:90-103, route_planner_screen.dart:486-492, 1414-1417, 1672. _resolveSegment sends costingOptions (with walking_speed/cycling_speed scaled by paceLevel.speedMultiplier) to Valhalla and stores summary['time'] in segment.durationSeconds; RouteIntelligenceAnalyzer.analyzeSegments then multiplies that already-scaled valhallaDurationSeconds by paceLevel.durationMultiplier again, while ElevationTab and RouteAnchorListTab read un-multiplied estimatedDurationSeconds/cumulativeStatsByAnchorId.)*
- **Citat verbatim:**
```text
// settings_tab.dart:144-152
notifier.switchProfile(
  selectedBucket.costing,
  costingOptionsFor(
    selectedBucket,
    paceLevel: nextPace,
    maxSacGrade: maxSacGrade,
    avoidSteepHills: avoidSteepHills,
  ),
);

// route_anchor_provider.dart:111-123
double get estimatedDurationSeconds {
  var total = 0.0;
  for (final segment in segments) {
    total +=
        segment.durationSeconds ??
        estimateSegmentDurationSeconds(
          polyline: segment.polyline,
          travelProfile: travelProfile,
          costingOptions: costingOptions,
        );
  }
  return total;
}

// route_intelligence_analyzer.dart:75-84 & 251-254
for (final seg in segments) {
  if (seg.durationSeconds != null && seg.durationSeconds! > 0) {
    totalValhallaDurationS += seg.durationSeconds!;
    hasAnyValhallaDuration = true;
  } ...
}
...
final estSec = math.max(
  0,
  (baseEstSec * paceLevel.durationMultiplier).round(),
);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'costingOptionsFor' -- app/lib`
```text
app/lib/components/route_planner/settings_tab.dart:146:          costingOptionsFor(
app/lib/components/route_planner/settings_tab.dart:162:          costingOptionsFor(
app/lib/components/route_planner/settings_tab.dart:178:          costingOptionsFor(
app/lib/components/route_planner/settings_tab.dart:234:                      costingOptionsFor(
```
  - Verificare Faza 2: `git grep -n --untracked -w 'costingOptionsFor' -- app/lib -> 4 call sites in settings_tab.dart (lines 146, 162, 178, 234) and definitions/docs in route_travel_bucket.dart (lines 16, 27, 354, 366)`

#### PLAN-02 — `CONFIRMED` (20-verify-10.md), severitate `high`
- **Locație:** `app/lib/components/route_planner/settings_tab.dart:156-186`, `app/lib/provider/route_anchor_provider.dart:674-689`, `app/lib/routes/route_planner_screen.dart:399-425`
- **Notă verificator:** Confirmed SettingsTab's SAC/steep handlers call switchProfile, clearing undo/redo history and overwriting off-grid and edit-mode segments in normal planner use. *(Quote check: PASS (app/lib/components/route_planner/settings_tab.dart:156-170, app/lib/provider/route_anchor_provider.dart:674-682); Guards: settings_tab.dart:156-186, route_anchor_provider.dart:674-715, 937-990, route_planner_screen.dart:399-425, and app/test/util/route/fitness_pace_test.dart:546-673. RoutePlannerScreen listens to maxSacGradeProvider and avoidSteepHillsProvider and calls updateRoutingConstraints (preserving undo/redo, offGrid, and edit-mode straight segments), but SettingsTab synchronously calls switchProfile first, wiping undoStack/redoStack, firing resolveAllSegments(preserveOffGrid: false), and making RoutePlannerScreen's updateRoutingConstraints short-circuit at line 964.)*
- **Citat verbatim:**
```text
// settings_tab.dart:156-170
void onMaxSacSelected(SacHikingGrade? nextGrade) {
  if (maxSacGrade == nextGrade) return;
  ref.read(smartOutdoorPrefsProvider.notifier).setMaxSacGrade(nextGrade);
  if (selectedBucket != null) {
    notifier.switchProfile(
      selectedBucket.costing,
      costingOptionsFor(
        selectedBucket,
        paceLevel: paceLevel,
        maxSacGrade: nextGrade,
        avoidSteepHills: avoidSteepHills,
      ),
    );
  }
}

// route_anchor_provider.dart:674-682
void switchProfile(String profile, Map<String, dynamic> opts) {
  state = state.copyWith(
    travelProfile: profile,
    costingOptions: opts,
    undoStack: const [],
    redoStack: const [],
  );
  resolveAllSegments();
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'updateRoutingConstraints\|switchProfile' -- app/lib`
```text
app/lib/components/route_planner/settings_tab.dart:144:        notifier.switchProfile(
app/lib/components/route_planner/settings_tab.dart:160:        notifier.switchProfile(
app/lib/components/route_planner/settings_tab.dart:176:        notifier.switchProfile(
app/lib/components/route_planner/settings_tab.dart:232:                  : () => notifier.switchProfile(
app/lib/provider/route_anchor_provider.dart:674:  void switchProfile(String profile, Map<String, dynamic> opts) {
app/lib/provider/rou
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'updateRoutingConstraints\|switchProfile' -- app/lib -> switchProfile called at settings_tab.dart:144, 160, 176, 232 and defined at route_anchor_provider.dart:674; updateRoutingConstraints defined at route_anchor_provider.dart:937 and called at route_planner_screen.dart:253, 404, 418`

#### PLAN-03 — `CONFIRMED` (20-verify-10.md), severitate `high`
- **Locație:** `app/lib/components/route_planner/route_anchor_list_tab.dart:329-339`, `app/lib/routes/multi_day_planner_screen.dart:197-228`
- **Notă verificator:** Confirmed that the sole production entry point (/planner/multi-day in RouteAnchorListTab) never passes hutsAndShelters or waterPoints, and MultiDayPlannerScreen neither fetches POIs nor passes terrainDemGrid to RidgeSunsetCalculator. *(Quote check: PASS (app/lib/components/route_planner/route_anchor_list_tab.dart:330-339, app/lib/routes/multi_day_planner_screen.dart:204-211); Guards: route_anchor_list_tab.dart:319-341, multi_day_planner_screen.dart:26-95, 197-228, router_provider.dart:579-584, multi_day_stage_splitter.dart:441-443, 587. Not covered by any §3 exemption: MultiDayPlannerScreen exposes _snapToHuts = true in UI and MultiDayStageSplitter supports huts, water points, and DEM ridge-sunset, but none of those inputs are ever supplied in production.)*
- **Citat verbatim:**
```text
// route_anchor_list_tab.dart:330-338
onPressed: () {
  context.push(
    '/planner/multi-day',
    extra: MultiDayItinerarySeed(
      title: l10n.multiDayTitle,
      segments: segments,
      fitnessPace: fitnessPace,
    ),
  );
},

// multi_day_planner_screen.dart:204-211
} else {
  segments = ref.watch(routeAnchorsProvider).orderedSegments;
  routeTitle = l10n.multiDayTitle;
  pace = ref.watch(fitnessPaceProvider);
  departureDate = null;
  huts = const [];
  waters = const [];
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'hutsAndShelters' -- app/lib app/test`
```text
app/lib/routes/multi_day_planner_screen.dart:32:    this.hutsAndShelters = const [],
app/lib/routes/multi_day_planner_screen.dart:40:  final List<StagePoiAnchor> hutsAndShelters;
app/lib/routes/multi_day_planner_screen.dart:88:        hutsAndShelters: seed.hutsAndShelters,
app/lib/routes/multi_day_planner_screen.dart:202:      huts = seed.hutsAndShelters;
app/lib/routes/multi_day_planner_screen.dart:226:      hutsAndShelters: huts,
app/lib/util/route/multi_day_stage_splitter.dart:441:    List<St
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'hutsAndShelters' -- app/lib app/test -> production references only in multi_day_planner_screen.dart (32, 40, 88, 202, 226) and multi_day_stage_splitter.dart (441, 463, 531); RouteAnchorListTab omits hutsAndShelters and waterPoints, and MultiDayPlannerScreen never passes sunsetCalculator with DEM`

#### PLAN-16 — `CONFIRMED` (20-verify-11.md), severitate `high`
- **Locație:** `app/lib/util/route/track_position_matcher.dart:347-390`
- **Notă verificator:** TrackPositionMatcher._nearestInWindow linearly scans the entire undownsampled GPX polyline (0 .. _shape.length - 1) on every off-trail GPS fix via matchDetailed -> _advanceCorridorAlong. Re-graded from medium to high per §6 rubric ('O(n) per-GPS-fix work growing with track length on long hikes'). *(Quote check: PASS (app/lib/util/route/track_position_matcher.dart:353-357); Guards: Checked TrackPositionMatcher (33-36: runs on the GPX's own raw undownsampled polyline), matchDetailed (193-282), _advanceCorridorAlong (293-344), _nearestInWindow (347-390), and _globalNearest (398-474, which uses _spatialBuckets). Unlike _globalNearest and RouteMapMatcher._candidatesInWindow, _nearestInWindow iterates i = 0 .. _shape.length - 2 linearly on every off-trail GPS fix (within 3000m).)*
- **Citat verbatim:**
```text
// track_position_matcher.dart:353-357
for (var i = 0; i < _shape.length - 1; i++) {
  final segStart = _cumulative[i];
  final segEnd = _cumulative[i + 1];
  if (segEnd < minAlong || segStart > maxAlong) continue;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_nearestInWindow' -- app/lib`
```text
app/lib/util/route/track_position_matcher.dart:320:    final forwardCand = _nearestInWindow(pos, windowMin, windowMax);
app/lib/util/route/track_position_matcher.dart:347:  ({double alongTrackMeters, int segmentIndex, Geographic point})?
app/lib/util/route/track_position_matcher.dart:348:  _nearestInWindow(Geographic pos, double minAlong, double maxAlong) {
```
  - Verificare Faza 2: `git grep -n --untracked -w '_nearestInWindow' -- app/lib -> 3 matches (track_position_matcher.dart:320, 347, 348); git grep -n --untracked -w 'matchDetailed' -- app/lib -> called per GPS fix in nav_track_progress_controller.dart:847,1009 and nav_terrain_worker_isolate.dart:607`

#### TRAIL-01 — `CONFIRMED` (20-verify-14.md), severitate `high`
- **Locație:** `app/lib/services/trail_highlights_repository.dart:882-921`, `app/lib/services/trail_highlights_repository.dart:373-378`
- **Notă verificator:** Classic TOCTOU outbox overwrite: _runSyncPending snapshots the outbox, awaits network I/O outside _serialized, and blindly overwrites the entire outbox file with remaining, silently dropping any offline actions enqueued via _enqueuePending during the flush. High severity (silent user data loss in normal flaky-connectivity use). *(Quote check: PASS (app/lib/services/trail_highlights_repository.dart:373-378, 882-921); Guards: Checked _serialized (only serializes individual disk ops, released immediately after loadPendingActions() at line 883) and _inFlightSync (only deduplicates concurrent syncPending() calls, does not block _enqueuePending in addHighlight/addTip/uploadTrailViewPhoto/vote). Also note addTip (line 674) and vote (line 834) on pending-hl-* IDs skip network calls and immediately call _enqueuePending without waiting, and trailHighlightsRepositoryProvider auto-triggers syncPending() on onlineStatusProvider false->true.)*
- **Citat verbatim:**
```text
// app/lib/services/trail_highlights_repository.dart:882-921
Future<int> _runSyncPending() async {
  final queue = await loadPendingActions();
  if (queue.isEmpty) return 0;
  ...
    } catch (e) {
      if (_shouldQueueOfflineError(e)) {
        for (var j = i; j < queue.length; j++) {
          remaining.add(_rewriteMappedIds(queue[j], idMap));
        }
        break;
      }
      ...
    }
  }
  await _serialized(() => _writeOutboxUnlocked(remaining));
  return syncedCount;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read app/lib/services/trail_highlights_repository.dart:370-378, 882-921`
```text
_runSyncPending snapshots queue via loadPendingActions() outside _serialized, awaits network calls, then calls _serialized(() => _writeOutboxUnlocked(remaining)), overwriting any item added via _enqueuePending during the flush.
```
  - Verificare Faza 2: `Direct read of trail_highlights_repository.dart:42-59, 214-224, 370-378, 635-643, 703-715, 790-799, 849-857, 872-921.`

#### TRAIL-06 — `CONFIRMED` (20-verify-15.md), severitate `high`
- **Locație:** `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:15-32`, `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:157-163`, `app/lib/routes/tour_done_screen.dart:486-493`
- **Notă verificator:** Verified behavior bug hit in normal use: titleController is dead UI state so highlight titles can never be edited, and for free hikes (_effectiveOriginalTrailId == null) TourDoneScreen passes localId as trailId to POST /trail/<id>/highlights, causing immediate 4xx failure online or silent drop on offline outbox replay. *(Quote check: PASS (app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:20-21, 157-163; app/lib/routes/tour_done_screen.dart:488-492); Guards: Checked _isNavigatedTrail gating in tour_done_screen.dart:1137 (the highlights card is shown for free hikes too) and _shouldQueueOfflineError in trail_highlights_repository.dart:1095-1103 (4xx errors are not queued online, and syncPending drops items that fail with permanent 4xx on replay).)*
- **Citat verbatim:**
```text
// app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:20, 157-163
}) : titleController = TextEditingController(text: initialTitle),
     tipController = TextEditingController();
...
final rawTitle = draft.titleController.text.trim();
final resolvedTitle = rawTitle.isNotEmpty
    ? rawTitle
    : PostTourHighlightWizardSheet.categoryLabel(draft.category, isRo: isRo);

// app/lib/routes/tour_done_screen.dart:488-492
final targetTrailId = _effectiveOriginalTrailId ?? widget.args.localId;
final published = await PostTourHighlightWizardSheet.show(
  context,
  trailId: targetTrailId,
  proposals: _highlightProposals,
);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'titleController' -- app/lib/components/tour/post_tour_highlight_wizard_sheet.dart`
```text
Lines 20, 26, 30, 157: constructed with '', disposed, and read on publish, but never bound to any TextFormField.
```
  - Verificare Faza 2: `git grep -n --untracked -w 'titleController' -- app/lib/components/tour/post_tour_highlight_wizard_sheet.dart -> lines 20, 26, 30, 157 (constructed with '', disposed, and read, never attached to a TextFormField). Read tour_done_screen.dart:486-498, 1137-1213 and trail_highlights_repository.dart:546-605, 909-915.`

#### TRAIL-08 — `CONFIRMED` (20-verify-15.md), severitate `high`
- **Locație:** `app/lib/util/gpx/watch_gpx_exporter.dart:303-315`, `app/lib/util/gpx/watch_gpx_exporter.dart:355-375`, `app/lib/components/trail/trail_panel.dart:590-592`
- **Notă verificator:** Verified behavior bug hit in normal use: exporting a planned <rte>-only trail from TrailPanel produces a GPX file with an empty <trkseg>, runs XML serialization on the UI isolate, omits localeCode, and drops async errors without user feedback. *(Quote check: PASS (app/lib/util/gpx/watch_gpx_exporter.dart:303-314; app/lib/components/trail/trail_panel.dart:590-592); Guards: Checked WatchGpxExporter.exportAndShare callers (only trail_panel.dart:591 in app/lib): it does not await the Future, pass localeCode, or catch errors, and buildWatchGpxXml serializes XML synchronously via GpxWriter().asString(out, pretty: true).)*
- **Citat verbatim:**
```text
// app/lib/util/gpx/watch_gpx_exporter.dart:303-314
final allPts = <Wpt>[
  for (final trk in source.trks)
    for (final seg in trk.trksegs)
      for (final pt in seg.trkpts)
        if (pt.lat != null && pt.lon != null)
          Wpt(lat: pt.lat, lon: pt.lon, ele: pt.ele, time: pt.time),
];

// app/lib/components/trail/trail_panel.dart:590-592
onPressed: () {
  WatchGpxExporter.exportAndShare(trail: trail);
},
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read app/lib/util/gpx/watch_gpx_exporter.dart:292-397 and app/lib/components/trail/trail_panel.dart:573-605`
```text
buildWatchGpxXml only iterates source.trks (skipping source.rtes unlike trail_stats_row.dart and trail_time_card.dart) and calls GpxWriter().asString(out, pretty: true) synchronously; TrailPanel does not await exportAndShare, pass localeCode, or catch errors.
```
  - Verificare Faza 2: `Read watch_gpx_exporter.dart:292-397 and trail_panel.dart:573-607; git grep -n --untracked -w 'rtes' -- app/lib confirms trail_stats_row.dart, trail_time_card.dart, and trail_panel.dart:74 fall back to gpx.rtes whereas buildWatchGpxXml only reads source.trks.`

#### WEB-05 — `CONFIRMED` (20-verify-17.md), severitate `high`
- **Locație:** `web/src/lib/stores/trail_store.ts:32-38`
- **Notă verificator:** trails_index() awaits r.json() unconditionally at line 32 before checking if (!r.ok) at line 34, so any HTTP error response causes the second await r.json() at line 35 to throw a body-already-read TypeError instead of APIError. *(Quote check: PASS (web/src/lib/stores/trail_store.ts:32-37); Guards: Checked settings/export/+page.svelte:71 inside try/catch; no wrapper or body clone prevents r.json() on line 32 from consuming the Response stream before !r.ok on line 34)*
- **Citat verbatim:**
```text
const response: ListResult<Trail> = await r.json()

if (!r.ok) {
    const response = await r.json();
    throw new APIError(r.status, response.message, response.detail)
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'trails_index' -- web/src`
```text
web/src/lib/stores/trail_store.ts:24:export async function trails_index(...)
web/src/routes/settings/export/+page.svelte:9:    import { fetchGPX, trails_index, trails_upload } from "#lib/stores/trail_store.ts";
web/src/routes/settings/export/+page.svelte:71:            const trails = await trails_index(-1);
```
  - Verificare Faza 2: `git grep -n --untracked -w 'trails_index' -- web/src -> web/src/lib/stores/trail_store.ts:24 and web/src/routes/settings/export/+page.svelte:9,71`

#### WEB-06 — `CONFIRMED` (20-verify-17.md), severitate `high`
- **Locație:** `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1135-1143`, `web/src/lib/navigation/hybrid_rejoin_router.ts:138-197`
- **Notă verificator:** While off-trail within 3 km, handleGpsFix invokes recomputeRerouteForFix on every GPS fix, which runs three map.querySourceFeatures('openmaptiles', ...) vector-tile scans in gatherCorridorObstacles() before checking the 15 m movement gate (shouldRunLocal). *(Quote check: PASS (web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1135-1142); Guards: Checked recomputeRerouteForFix caller at navigate/+page.svelte:1963 inside handleGpsFix and extractMapLibreObstacles in hybrid_rejoin_router.ts:138-203; obstacles and preferredPaths are unused before the early return at line 1142)*
- **Citat verbatim:**
```text
const { obstacles, preferredPaths } = gatherCorridorObstacles(fix.lat, fix.lon, matched);

const shouldRunLocal =
    force ||
    !reroute ||
    !lastReroutePos ||
    haversineMeters(lastReroutePos.lat, lastReroutePos.lon, fix.lat, fix.lon) >= 15;
if (!shouldRunLocal) return;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'gatherCorridorObstacles' -- web/src`
```text
web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1093:    function gatherCorridorObstacles(userLat: number, userLon: number, matched: NavMatchResult) {
web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1135:        const { obstacles, preferredPaths } = gatherCorridorObstacles(fix.lat, fix.lon, matched);
```
  - Verificare Faza 2: `git grep -n --untracked 'gatherCorridorObstacles' -- web/src -> web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1093,1135`

#### WEB-07 — `CONFIRMED` (20-verify-17.md), severitate `high`
- **Locație:** `web/src/lib/components/navigation/live_elevation_sheet.svelte:354-369`, `web/src/lib/components/navigation/live_elevation_sheet.svelte:414-431`, `web/src/lib/components/navigation/live_elevation_sheet.svelte:707-725`
- **Notă verificator:** Because expanded defaults to true and alongTrackMeters updates on every GPS fix (navigate/+page.svelte:1923), the $effect at live_elevation_sheet.svelte:354 triggers a full canvas redraw and an uncached O(108 * N) Salvamont-to-track distance scan on every fix. *(Quote check: PASS (web/src/lib/components/navigation/live_elevation_sheet.svelte:354-361, 707-714); Guards: Checked expanded = $bindable(true) at line 60 and LiveElevationSheet usage at navigate/+page.svelte:3030-3055; reportDistanceCache exists at lines 180-224 for reports and resolveGroupMemberDistanceAlong uses alongTrackM first, whereas Salvamont has no cache and sliceWindow scans pts linearly)*
- **Citat verbatim:**
```text
$effect(() => {
    // Track reactive inputs explicitly
    const canvas = canvasEl;
    ...
    const alongM = rescueActive ? 0 : alongTrackMeters;
...
    if (!rescueActive && pts.length >= 2) {
        const salvamontPts = getSalvamontDataset().points;
        for (const sp of salvamontPts) {
            ...
            for (let i = 0; i < pts.length; i++) {
                const dy = (pts[i].lat - sp.lat) * 111132;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `python3 -c 'import json; d=json.load(open("web/src/lib/data/salvamont_ro.json")); print(len(d["points"]))'`
```text
108
```
  - Verificare Faza 2: `python3 -c 'import json; d=json.load(open("web/src/lib/data/salvamont_ro.json")); print(len(d["points"]))' -> 108`

#### WEB-08 — `CONFIRMED` (20-verify-17.md), severitate `high`
- **Locație:** `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1016-1037`, `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1889-1897`
- **Notă verificator:** handleGpsFix appends to an unbounded breadcrumbCoords array every 5 m and calls syncNavGeoJson() at line 2075, re-serializing and calling GeoJSONSource.setData() on the entire growing LineString on every step. *(Quote check: PASS (web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1889-1896, 1034-1036); Guards: Checked syncNavGeoJson() call at the end of handleGpsFix (line 2075); breadcrumbCoords is never capped or chunked anywhere in navigate/+page.svelte)*
- **Citat verbatim:**
```text
if (!paused) {
    const lastBc = breadcrumbCoords[breadcrumbCoords.length - 1];
    if (
        !lastBc ||
        haversineMeters(lastBc[1], lastBc[0], effLat, effLon) >= 5
    ) {
        breadcrumbCoords.push([effLon, effLat]);
    }
}
...
(map.getSource(SRC_BREADCRUMB) as M.GeoJSONSource | undefined)?.setData(
    breadcrumbData,
);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'breadcrumbCoords' -- web/src/routes/map/trail`
```text
web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:381:    let breadcrumbCoords: [number, number][] = [];
web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1016:            if (breadcrumbCoords.length !== lastSyncedBreadcrumbLen) {
web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1019:                    breadcrumbCoords.length >= 2
web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1028:                                          coordinates: breadcrumbC
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked 'breadcrumbCoords' -- web/src/routes/map/trail -> lines 381, 1016, 1019, 1028, 1890, 1895 (no cap, thinning, or pruning)`

#### WEB-09 — `CONFIRMED` (20-verify-17.md), severitate `high`
- **Locație:** `web/src/lib/stores/list_store.ts:12-14`, `web/src/lib/stores/list_store.ts:109`, `web/src/lib/stores/category_preference_store.ts:20-21`, `web/src/lib/stores/subcategory_preference_store.ts:19-20`
- **Notă verificator:** Universal +page.ts load functions run on the Node SSR server and call lists_show/lists_index, category_preferences_index, and subcategory_preferences_index, which write user-specific data into shared module-level Svelte writables and variables without if (browser) guards. *(Quote check: PASS (web/src/lib/stores/list_store.ts:12-14,109; category_preference_store.ts:20-21; subcategory_preference_store.ts:19-20); Guards: Checked +layout.server.ts / hooks.server.ts (Node SSR) and Svelte template subscribers ($categoryPreferences and $subcategoryPreferences are read in category_picker.svelte, trail_category_filter.svelte, trail_search_bar.svelte, and settings/categories/+page.svelte); trail_store.ts uses if (browser) guards at line 386, while these three stores do not)*
- **Citat verbatim:**
```text
let lists: List[] = []
let listSearchRevision = 0;
export const list: Writable<List | null> = writable(null)
...
list.set(response);
---
const response = (await r.json()) as UserCategoryPreference[];
categoryPreferences.set(response);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'category_preferences_index\|subcategory_preferences_index\|lists_show' -- web/src/routes`
```text
web/src/routes/lists/[[handle]]/[[id]]/+page.ts:3:import { lists_search_filter, lists_show } from "#lib/stores/list_store.ts";
web/src/routes/profile/[handle]/trails/+page.ts:4:import { subcategory_preferences_index } from "#lib/stores/subcategory_preference_store.ts";
web/src/routes/settings/categories/+page.ts:2:import { category_preferences_index } from "#lib/stores/category_preference_store.ts";
web/src/routes/settings/profile/+page.ts:2:import { category_preferences_index } from "#lib/store
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked 'category_preferences_index\|subcategory_preferences_index\|lists_show' -- web/src/routes -> matches SSR-executed +page.ts loaders in lists/[[handle]]/[[id]]/+page.ts, lists/edit/[id]/+page.ts, profile/[handle]/stats/+page.ts, profile/[handle]/trails/+page.ts, settings/categories/+page.ts, settings/plugins/+page.ts, settings/profile/+page.ts, and trail/edit/[id]/+page.ts`

#### XDUP-06 — `CONFIRMED` (20-verify-20.md), severitate `high`
- **Locație:** `app/lib/services/navigation/nav_track_progress_controller.dart:1429-1452`, `app/lib/util/route/track_position_matcher.dart:347-372`, `web/src/lib/navigation/route_map_matcher.ts:132,527-546`, `app/lib/util/navigation/off_trail_router.dart:257-282`
- **Notă verificator:** All quotes and O(N) per-GPS-fix (and O(B*N) backtrack) loops are verified in source: TS RouteMapMatcher.findGlobalNearest runs O(N) on every single GPS fix, Dart TrackPositionMatcher._nearestInWindow runs O(N) on off-trail fixes instead of binary-searching _cumulative, and NavTrackProgressController duplicates O(N) loops. High severity per §6 rubric (O(n) per-GPS-fix work growing with track length on long hikes); ~45 net lines removable for the duplicated Dart loops. *(Quote check: PASS (app/lib/services/navigation/nav_track_progress_controller.dart:1430-1436, web/src/lib/navigation/route_map_matcher.ts:132,536-539, app/lib/util/route/track_position_matcher.dart:353-356); Guards: Checked TrackPositionMatcher._globalNearest (lines 398-474), which DOES use a 200m spatial grid, yet _nearestInWindow (lines 347-390) still loops linearly over all _shape segments instead of binary-searching _cumulative, and NavTrackProgressController re-implements _crossTrackToTrailM/_nearestAlongTrackM instead of reusing TrackPositionMatcher.)*
- **Citat verbatim:**
```text
// app/lib/services/navigation/nav_track_progress_controller.dart:1430-1436
  if (_navTrackPoints.length < 2) return double.infinity;
  const mPerDegLat = 111320.0;
  final mPerDegLon = 111320.0 * max(0.05, cos(lat * pi / 180.0));
  var bestSq = double.infinity;
  for (var i = 0; i < _navTrackPoints.length - 1; i++) {

// web/src/lib/navigation/route_map_matcher.ts:132,536-539
		const globalNearest = this.findGlobalNearest(fix.lat, fix.lon);
...
		for (let i = 0; i < this.points.length - 1; i++) {
			const a = this.points[i];
			const b = this.points[i + 1];
			const proj = projectOntoSegment(lat, lon, a.lat, a.lon, b.lat, b.lon);

// app/lib/util/route/track_position_matcher.dart:353-356
  for (var i = 0; i < _shape.length - 1; i++) {
    final segStart = _cumulative[i];
    final segEnd = _cumulative[i + 1];
    if (segEnd < minAlong || segStart > maxAlong) continue;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E '_crossTrackToTrailM|_nearestAlongTrackM|findGlobalNearest|_nearestInWindow' -- app/lib web/src`
```text
Verified linear `0 .. length - 1` loops in NavTrackProgressController._crossTrackToTrailM, NavTrackProgressController._nearestAlongTrackM, TrackPositionMatcher._nearestInWindow, TS RouteMapMatcher.findGlobalNearest (called on every fix in update() at line 132), and OffTrailRouter.compute().
```
  - Verificare Faza 2: `git grep -n --untracked -E '_crossTrackToTrailM|_nearestAlongTrackM|findGlobalNearest|_nearestInWindow|computeBacktrackRoute' -- app/lib web/src -> confirmed RouteMapMatcher.update calls findGlobalNearest (linear 0..points.length-1) on every fix at route_map_matcher.ts:132; TrackPositionMatcher._nearestInWindow loops 0.._shape.length-1 linearly at track_position_matcher.dart:353 (called per off-trail fix <=3km via _advanceCorridorAlong); NavTrackProgressController._crossTrackToTrailM and _nearestAlongTrackM scan 0.._navTrackPoints.length-1 linearly (with computeBacktrackRoute calling _crossTrackToTrailM per breadcrumb in last 1000m, O(B*N)); OffTrailRouter.compute scans 0..trailPoints.length-1 linearly at off_trail_router.dart:257.`

#### XDUP-07 — `CONFIRMED` (20-verify-20.md), severitate `high`
- **Locație:** `app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301`, `app/lib/routes/navigation_screen.dart:5479,5523-5531`, `app/lib/theme/outdoor_tokens.dart:239-249`, `app/lib/services/massif_offline_pack_service.dart:1015-1051`, `app/lib/routes/settings_notifications_screen.dart:75`
- **Notă verificator:** Verbatim quotes and all 6 independent writers verified. Toggling Sun Mode, Wi-Fi auto-download, or PeakFinder offset and then toggling Voice Coach or Screen Timeout Mode in NavigationScreen writes stale _outdoorPrefs over disk and silently reverts those persisted settings; concurrent saves also race on the shared .tmp filename. High severity behavior bug hit in normal use; ~25 net lines removable by centralizing read-modify-write locking in SmartOutdoorPrefsStore/Notifier. *(Quote check: PASS (app/lib/routes/navigation_screen.dart:5523-5531, app/lib/theme/outdoor_tokens.dart:243-246, app/lib/util/navigation/smart_outdoor_prefs_store.dart:294-299); Guards: Checked synchronization and provider invalidation across all 6 writers: SunModeNotifier, WifiAutoDownloadSavedNotifier, and PeakFinderSheet each use separate or no _writeChain and never invalidate smartOutdoorPrefsProvider; NavigationScreen writes its stale in-memory _outdoorPrefs without re-loading from disk (and _toggleVoiceCoach does not invalidate smartOutdoorPrefsProvider); SmartOutdoorPrefsStore.save uses a fixed '$fileName.tmp' path without locking, allowing concurrent writers to collide on the same temp file and silently clobber each other's persisted settings.)*
- **Citat verbatim:**
```text
// app/lib/routes/navigation_screen.dart:5523-5531
    final nextPrefs = _outdoorPrefs.copyWith(screenTimeoutMode: nextMode);
    _outdoorPrefs = nextPrefs;
    _screenTimeoutModeNotifier.value = nextMode;
    unawaited(_turnWakeController.setMode(nextMode));
    _evaluateTurnWake();
    await _outdoorPrefsStore.save(nextPrefs);
    if (mounted) {
      ref.invalidate(smartOutdoorPrefsProvider);
    }

// app/lib/theme/outdoor_tokens.dart:243-246
  final next = _writeChain.then((_) async {
    final current = await store.load();
    await store.save(current.copyWith(sunModeEnabled: enabled));
  });

// app/lib/util/navigation/smart_outdoor_prefs_store.dart:294-299
    final tmp = File('${dir.path}/$fileName.tmp');
    await tmp.writeAsString(
      jsonEncode(prefs.toJson()),
      flush: true,
    );
    await tmp.rename('${dir.path}/$fileName');
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'smartOutdoorPrefsProvider' -- app/lib`
```text
app/lib/components/route_planner/settings_tab.dart:62:final smartOutdoorPrefsProvider =
app/lib/routes/navigation_screen.dart:5479:    final initialPrefs = ref.read(smartOutdoorPrefsProvider);
app/lib/routes/navigation_screen.dart:5508:      smartOutdoorPrefsProvider,
app/lib/routes/navigation_screen.dart:5530:        ref.invalidate(smartOutdoorPrefsProvider);
app/lib/routes/settings_notifications_screen.dart:75:          ref.invalidate(smartOutdoorPrefsProvider);
```
  - Verificare Faza 2: `git grep -n --untracked -E 'SmartOutdoorPrefsStore|smartOutdoorPrefsProvider|_outdoorPrefsStore' -- app/lib -> confirmed 6 independent writers: SmartOutdoorPrefsNotifier (settings_tab.dart:35-47), SunModeNotifier (outdoor_tokens.dart:239-249), WifiAutoDownloadSavedNotifier (massif_offline_pack_service.dart:1035-1045), SettingsNotificationsScreen (settings_notifications_screen.dart:60-80), PeakFinderSheet (peak_finder_sheet.dart:108-120), and NavigationScreen (navigation_screen.dart:1385-1397,5513-5535).`

#### XDUP-13 — `CONFIRMED` (20-verify-21.md), severitate `high`
- **Locație:** `app/lib/util/navigation/cooperative_gps_fusion.dart:282-301`, `web/src/lib/navigation/cooperative_gps_fusion.ts:10-12,67-85`
- **Notă verificator:** Verified behavioral drift in live production code: TS group-tether fallback (cooperative_gps_fusion.ts:79) checks only peer.accuracy <= 0 and omits <= MAX_PEER_ACCURACY_M (60 m), accepting stale 99 m peers; TS also drops peers after 12 s vs Dart 30 s, lacks stale and -5000 ms clock-skew guards, and picks a single bestPeer instead of inverse-variance-weighted multi-peer tether. *(Quote check: PASS (app/lib/util/navigation/cooperative_gps_fusion.dart:283-301; web/src/lib/navigation/cooperative_gps_fusion.ts:10,80-83); Guards: Checked web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1588-1603,1744-1745,1836-1842 (live callers of fuseCooperativeGps and buildPeerObservations) and cooperative_gps_fusion.dart:27-30,43-44 (kGroupStaleWireAccuracyM = 99.0 relies on receivers rejecting accuracy > 60 m).)*
- **Citat verbatim:**
```text
// app/lib/util/navigation/cooperative_gps_fusion.dart:283-301
static const int maxPeerAgeMs = 30000;
...
static bool isPeerFresh(PeerGpsObservation p, int nowMs) {
  if (p.stale) return false;
  ...
  final ageMs = nowMs - p.updatedAtMs;
  return ageMs <= maxPeerAgeMs && ageMs >= -5000;
}

// web/src/lib/navigation/cooperative_gps_fusion.ts:10,80-83
const MAX_PEER_AGE_MS = 12_000;
...
			if (nowMs - peer.updatedAtMs > MAX_PEER_AGE_MS) continue;
			if (bestPeer === null || peer.accuracy < bestPeer.accuracy) {
				bestPeer = peer;
			}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'maxPeerAgeMs|MAX_PEER_AGE_MS|GROUP_FORMATION_VARIANCE' -- app/lib web/src`
```text
Checked cooperative_gps_fusion.dart (`maxPeerAgeMs = 30000`, `-5000` future skew guard, `p.stale`, multi-peer weighted `groupTether`) and cooperative_gps_fusion.ts (`MAX_PEER_AGE_MS = 12_000`, no `stale`/future skew guard, single `bestPeer` fallback).
```
  - Verificare Faza 2: `git grep -n --untracked -E 'maxPeerAgeMs|MAX_PEER_AGE_MS|GROUP_FORMATION_VARIANCE' -- app/lib web/src -> maxPeerAgeMs = 30000 and ageMs >= -5000 in cooperative_gps_fusion.dart:283,300 vs MAX_PEER_AGE_MS = 12_000 in cooperative_gps_fusion.ts:10,46,80,114`

#### XDUP-14 — `CONFIRMED` (20-verify-21.md), severitate `high`
- **Locație:** `app/lib/util/route/track_position_matcher.dart:225-233`, `app/lib/util/route/map_matcher.dart:72-80`, `web/src/lib/navigation/route_map_matcher.ts:63-68,240-248,447-452`
- **Notă verificator:** Confirmed live off-trail and HMM drift between Dart and TS: a single >90 m multipath GPS spike immediately trips TS into off-trail mode whereas Dart enforces 3-fix canyon confirmation, alongside divergent HMM windows and corridor bearing cutoffs. *(Quote check: PASS (app/lib/util/route/track_position_matcher.dart:226-230; web/src/lib/navigation/route_map_matcher.ts:131,240-248); Guards: Checked track_position_matcher.dart:225-230,335 (requires offTrailConfirmFixes=3 even for large spikes; 80 deg hard corridor cutoff) vs route_map_matcher.ts:242,449-452 (immediate off-trail on >90 m single fix; 95 deg soft filter with fallback).)*
- **Citat verbatim:**
```text
// app/lib/util/route/track_position_matcher.dart:226-230
    if (nearest.crossTrackMeters > entryThreshold) {
      _consecutiveOffTrailFixes++;
      if (_consecutiveOffTrailFixes >= offTrailConfirmFixes) {
        _isOffTrail = true;
      }

// web/src/lib/navigation/route_map_matcher.ts:131,240-248
		const immediateOffTrailThreshold = Math.max(90, threshold);
...
				const entersOffTrail =
					globalNearest.crossTrackMeters > immediateOffTrailThreshold ||
					(globalNearest.crossTrackMeters > threshold &&
						nextConsecutive >= this.offTrailConfirmFixes);

// Dart map_matcher.dart:72-80 vs TS route_map_matcher.ts:63-68,449-452
// Dart: warmWindowFloor=20, warmWindowCap=150, recoveryLookAhead=400, 80deg hard corridor bearing
// TS:   warmWindowFloor=25, warmWindowCap=180, recoveryLookAhead=600, 95deg corridor bearing + fallback
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'warmWindow|recoveryLookAhead|immediateOffTrailThreshold' -- app/lib web/src`
```text
Verified Dart `track_position_matcher.dart` + `map_matcher.dart` vs TS `route_map_matcher.ts`.
```
  - Verificare Faza 2: `git grep -n --untracked -E 'warmWindow|recoveryLookAhead|immediateOffTrailThreshold' -- app/lib web/src -> Dart map_matcher.dart:72-73,80 (warmWindowFloor=20, Cap=150, recoveryLookAhead=400) vs TS route_map_matcher.ts:63-64,68,131,242 (warmWindowFloor=25, Cap=180, recoveryLookAhead=600, immediateOffTrailThreshold = Math.max(90, threshold))`

#### XDUP-15 — `CONFIRMED` (20-verify-21.md), severitate `high`
- **Locație:** `app/lib/util/navigation/eta_calculator.dart:266-279,459-469`, `web/src/lib/navigation/eta_calculator.ts:182-200`, `app/lib/util/navigation/gps_pace_coaster.dart:111-125,230-232`, `web/src/lib/navigation/gps_pace_coaster.ts:74-100,198`, `app/lib/util/route/route_intelligence_analyzer.dart:243-248`, `app/lib/util/emergency/gsm_viewshed.dart:171`
- **Notă verificator:** Confirmed behavioral drift: Dart GpsPaceCoaster.tickCoasting keeps advancing along-trail during GPS blackouts while genuinely off-trail (up to 3000 m), Dart EtaCalculator.recordProgress re-anchors on any negative GPS jitter (< 0 vs -30 m), and TS GpsPaceCoaster uses a wider [0.4, 2.5] pace clamp without 5 s sub-stepping. *(Quote check: PASS (app/lib/util/navigation/gps_pace_coaster.dart:230-232; web/src/lib/navigation/gps_pace_coaster.ts:198; parameter drift confirmed at eta_calculator.dart:266-278 vs eta_calculator.ts:182-198); Guards: Checked nav_track_progress_controller.dart:863 (calls _paceCoaster!.tickCoasting without checking isOffTrail), eta_calculator.dart:459-480 vs eta_calculator.ts:250-304, route_intelligence_analyzer.dart:243 (deliberate Naismith 4.5 km/h model, not Tobler).)*
- **Citat verbatim:**
```text
// app/lib/util/navigation/eta_calculator.dart:266-278 vs web/src/lib/navigation/eta_calculator.ts:182-198
// Dart: if (expectedBaseSec > 1.0) ... else if (deltaDist < 0.0) { _lastRecordedAtd = clamped; }
// TS:   if (deltaM < -30) { ... } ... if (expectedSec > 0.5)

// app/lib/util/navigation/gps_pace_coaster.dart:230-232
  final safePace = (paceFactor.isFinite && paceFactor > 0.0)
      ? paceFactor.clamp(0.55, 1.85)
      : 1.0;

// web/src/lib/navigation/gps_pace_coaster.ts:198
		return Math.min(2.5, Math.max(0.4, paceFactor));
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'tobler|0\.55|2\.5|genuinelyOffTrail' -- app/lib web/src`
```text
Verified `eta_calculator.dart` vs `eta_calculator.ts`, `gps_pace_coaster.dart` vs `gps_pace_coaster.ts`, `gsm_viewshed.dart` (0.8 km/h min Tobler vs 0.7 km/h in `eta_calculator.dart`), and `route_intelligence_analyzer.dart` (4.5 km/h vs `valhalla.dart` 5.1 km/h).
```
  - Verificare Faza 2: `git grep -n --untracked -i 'tobler' -- app/lib web/src and grep on 0.55/2.5/genuinelyOffTrail -> confirmed genuinelyOffTrail in gps_pace_coaster.ts:120,147 absent from gps_pace_coaster.dart:183, pace clamp [0.55, 1.85] vs [0.4, 2.5], re-anchor deltaDist < 0.0 vs deltaM < -30, gsm_viewshed.dart:171 0.8 km/h floor vs 0.7 km/h`

#### XDUP-20 — `CONFIRMED` (20-verify-21.md), severitate `high`
- **Locație:** `app/lib/util/navigation/off_trail_router.dart:197,426,645-651,669`, `web/src/lib/navigation/off_trail_router.ts:25,31,525,900,916,1092,1221`
- **Notă verificator:** Confirmed algorithmic and safety-check divergence in off-trail routing: Dart's knight-move cliff check omits the second half-segment slope against e1 and skips (1,1) diagonal midpoints, lacks TS's segment-vs-obstacle intersection and 8 m obstacle cell floor, and diverges on shortestSafe and preferred-path weights. *(Quote check: PASS (app/lib/util/navigation/off_trail_router.dart:645-651,669; web/src/lib/navigation/off_trail_router.ts:31,525,900,1092); Guards: Checked off_trail_router.dart:435-438,635-652,669 vs off_trail_router.ts:25,31,525,897-920,1092-1104; confirmed Dart knight-move check computes both sMid1 and sMid2 from e0 (ignoring e1-mid), skips (1,1) diagonal midpoints, lacks segmentHitsObstaclesXY and maxAllowedSpan cap, and diverges on shortestSafe weights.)*
- **Citat verbatim:**
```text
// app/lib/util/navigation/off_trail_router.dart:645-651,669
      final halfDist = distM * 0.5;
      final sMid1 = ((cellEle(midC1, midR1) - e0) / halfDist).abs();
      final sMid2 = ((cellEle(midC2, midR2) - e0) / halfDist).abs();
      if (sMid1 > cliffSlopeRatioThreshold ||
          sMid2 > cliffSlopeRatioThreshold) {
        hazardMult = math.max(hazardMult, 40.0);
      }
...
      return (distM + 1.0 * math.max(0.0, dEle)) * hazardMult * pathFactor;

// web/src/lib/navigation/off_trail_router.ts:31,525,900,1092
const PREFERRED_PATH_COST_MULT = 0.65;
const base = 2.0 * d + 0.5 * Math.max(0, dEle);
const detourPad = Math.min(500, Math.max(300, 0.5 * baseDist));
if (segmentHitsObstaclesXY(wFrom.x, wFrom.y, wTo.x, wTo.y, localPolys, 4)) continue;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'pathCostFactor|PREFERRED_PATH_COST_MULT|segmentHitsObstaclesXY|MIN_OBSTACLE_CELL_SIZE_M' -- app/lib web/src`
```text
Verified `off_trail_router.dart` vs `off_trail_router.ts` across cost formulas, grid bounds, obstacle checks, and knight-move checks.
```
  - Verificare Faza 2: `git grep -n --untracked -E 'pathCostFactor|PREFERRED_PATH_COST_MULT|segmentHitsObstaclesXY|MIN_OBSTACLE_CELL_SIZE_M' -- app/lib web/src -> pathCostFactor=0.35 vs PREFERRED_PATH_COST_MULT=0.65; segmentHitsObstaclesXY and MIN_OBSTACLE_CELL_SIZE_M=8 only in off_trail_router.ts`

#### CORE-02 — `CONFIRMED` (20-verify-01.md), severitate `medium`
- **Locație:** `app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301`, `app/lib/theme/outdoor_tokens.dart:239-249`, `app/lib/components/route_planner/settings_tab.dart:35-47`, `app/lib/services/massif_offline_pack_service.dart:1035-1045`, `app/lib/routes/connected_devices_screen.dart:335-350`
- **Notă verificator:** SmartOutdoorPrefsStore.save uses a single fixed smart_outdoor_prefs.json.tmp path with no store-level FIFO queue and swallows exceptions. Separate writers either maintain per-widget _writeChain instances or have no serialization at all, so concurrent load->save cycles can clobber sibling fields or collide on the shared .tmp rename. Downgraded from high to medium because overlapping writes across separate screens are a concurrency risk/desync rather than guaranteed on every single-screen tap. *(Quote check: PASS (app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301; app/lib/routes/connected_devices_screen.dart:338-341); Guards: Checked SmartOutdoorPrefsStore (no queue/mutex; fixed $fileName.tmp), SunModeNotifier/SmartOutdoorPrefsNotifier/WifiAutoDownloadSavedNotifier/SettingsNotificationsScreen/SettingsOfflineRegionsScreen (each maintains its own independent _writeChain), ConnectedDevicesScreen._saveWeights (no write chain), PeakFinderSheet._persistOffset (no write chain), NavigationScreen._toggleScreenTimeoutMode (saves cached _outdoorPrefs without reloading). Known decision SmartOutdoorPrefsStore-avoids-ObjectBox-schema-churn justifies JSON storage, not unserialized concurrent writes.)*
- **Citat verbatim:**
```text
// app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301
  Future<void> save(SmartOutdoorPrefs prefs) async {
    try {
      final dir = await _directory();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final tmp = File('${dir.path}/$fileName.tmp');
      await tmp.writeAsString(
        jsonEncode(prefs.toJson()),
        flush: true,
      );
      await tmp.rename('${dir.path}/$fileName');
    } catch (_) {}
  }
// app/lib/routes/connected_devices_screen.dart:338-341
    final store = ref.read(smartOutdoorPrefsStoreProvider);
    final current = await store.load();
    await store.save(
      current.copyWith(
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'SmartOutdoorPrefsStore' -- app/lib`
```text
app/lib/components/navigation/peak_finder_sheet.dart:45:  final SmartOutdoorPrefsStore? prefsStore;
app/lib/components/route_planner/settings_tab.dart:27:  Future<void> _hydrate(SmartOutdoorPrefsStore store, int epochAtStart) async {
app/lib/routes/navigation_screen.dart:466:  late final SmartOutdoorPrefsStore _outdoorPrefsStore;
app/lib/routes/settings_notifications_screen.dart:27:  final SmartOutdoorPrefsStore? prefsStore;
app/lib/services/massif_offline_pack_service.dart:398:  }) : _prefsStor
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'SmartOutdoorPrefsStore' -- app/lib -> matches in peak_finder_sheet.dart, settings_tab.dart, navigation_screen.dart, settings_notifications_screen.dart, massif_offline_pack_service.dart, outdoor_tokens.dart, smart_outdoor_prefs_store.dart`

#### CORE-03 — `CONFIRMED` (20-verify-01.md), severitate `medium`
- **Locație:** `app/lib/main.dart:1060-1080`, `app/lib/theme/outdoor_tokens.dart:219-237`, `app/lib/routes/settings_appearance_screen.dart:17-22`, `app/lib/entities/local_settings_entity.dart:8-9`
- **Notă verificator:** themeModeProvider reads ObjectBox synchronously on the first frame while SunModeNotifier.build() returns false and hydrates from smart_outdoor_prefs.json asynchronously. When dark/system theme and Sun Mode are both enabled, MaterialApp.router renders dark theme on initial frame(s) then flashes to ThemeMode.light/sunTheme after _hydrate completes. Downgraded from high to medium because it is a brief visual cold-start theme flash / split-state desync rather than a functional failure. *(Quote check: PASS (app/lib/main.dart:1060-1079; app/lib/theme/outdoor_tokens.dart:223-229); Guards: Checked main() pre-runApp setup (pre-loads WelcomeSeenStore but NOT SmartOutdoorPrefsStore), LocalSettingsNotifier (sync ObjectBox read in build()), and SunModeNotifier (returns false synchronously and hydrates asynchronously via _hydrate). Known decision justifies SmartOutdoorPrefsStore over ObjectBox schema churn, not async post-runApp hydration.)*
- **Citat verbatim:**
```text
// app/lib/main.dart:1060-1080
    final chosenLocale = ref.watch(localeProvider);
    final configuredThemeMode = ref.watch(themeModeProvider);
    final sunMode = ref.watch(sunModeProvider);
    setLocalNotificationsAppLocale(chosenLocale);

    return MaterialApp.router(
      ...
      theme: AppTheme.createTheme(Brightness.light, sunMode: sunMode),
      darkTheme: sunMode
          ? AppTheme.sunTheme
          : AppTheme.createTheme(Brightness.dark),
      themeMode: sunMode ? ThemeMode.light : configuredThemeMode,
// app/lib/theme/outdoor_tokens.dart:223-229
  @override
  bool build() {
    final store = ref.watch(smartOutdoorPrefsStoreProvider);
    final epochAtStart = _mutationEpoch;
    unawaited(_hydrate(store, epochAtStart));
    return false;
  }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'sunModeProvider\|themeModeProvider' -- app/lib`
```text
app/lib/main.dart:1061:    final configuredThemeMode = ref.watch(themeModeProvider);
app/lib/main.dart:1062:    final sunMode = ref.watch(sunModeProvider);
app/lib/routes/settings_appearance_screen.dart:17:    final currentMode = ref.watch(themeModeProvider);
app/lib/routes/settings_appearance_screen.dart:18:    final sunMode = ref.watch(sunModeProvider);
app/lib/routes/settings_appearance_screen.dart:69:                  ref.read(sunModeProvider.notifier).setEnabled(enabled);
app/lib/theme/outd
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'sunModeProvider\|themeModeProvider' -- app/lib -> matches in main.dart (1061-1062), settings_appearance_screen.dart (9, 17, 18, 69), outdoor_tokens.dart (254), trail_map.dart, gps_diagnostics_sheet.dart, activity_heatmap_screen.dart, navigation_screen.dart, map_style_json_provider.dart, local_settings_provider.g.dart`

#### CORE-05 — `CONFIRMED` (20-verify-01.md), severitate `medium`
- **Locație:** `app/lib/store/local_trail_store.dart:1-2288`
- **Notă verificator:** local_trail_store.dart is a 2,288-line god file combining 5 distinct domains along clean existing comment boundaries. Splitting along those seams with a barrel re-export preserves all existing imports and improves maintainability and safe modification. *(Quote check: PASS (app/lib/store/local_trail_store.dart:70, 407, 1138, 1455, 1934); Guards: Inspected section boundaries in local_trail_store.dart: pure decisions (69-405), write path (406-1135), owner-scoped reads (1137-1452), drain bookkeeping (1454-1929), and guest store helpers (36-68, 1930-2288).)*
- **Citat verbatim:**
```text
// app/lib/store/local_trail_store.dart:69-74, 406-408, 1137-1139, 1454-1456, 1930-1934
// Pure decisions (no Store, unit-testable)
...
// Write path
...
// Reads -- every one of them owner-scoped
...
// Drain bookkeeping -- each one its own small write transaction
...
bool isGuestTrailEligibleForAccount(TrailEntity entity, String accountId) {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/store/local_trail_store.dart`
```text
2288 app/lib/store/local_trail_store.dart
```
  - Verificare Faza 2: `wc -l app/lib/store/local_trail_store.dart -> 2288 app/lib/store/local_trail_store.dart`

#### CORE-08 — `CONFIRMED` (20-verify-01.md), severitate `medium`
- **Locație:** `app/lib/components/me/massif_catalog.dart:9-60`, `app/lib/util/journal/massifs.dart:14-381`, `app/lib/services/journal/activity_heatmap_aggregator.dart:96-113`
- **Notă verificator:** Two nearly identically named massif catalogs exist in production: kDefaultRomaniaMassifs (tested 1:1 against ro_massifs_v1.json with anchors) and kDefaultRomanianMassifs (drifted names, empty anchors), forcing downstream services like ActivityHeatmapAggregator and MassifOfflinePackService to patch empty anchors at runtime. *(Quote check: PASS (app/lib/components/me/massif_catalog.dart:9-12, 41-42; app/lib/util/journal/massifs.dart:368-371; app/lib/services/journal/activity_heatmap_aggregator.dart:96-103); Guards: Checked massifs_test.dart:113 (verifies kDefaultRomaniaMassifs matches ro_massifs_v1.json 1:1) vs massif_catalog.dart (kDefaultRomanianMassifs has empty anchors and drifted names such as 'Penteleu' vs 'Siriu-Penteleu'), plus ActivityHeatmapAggregator.resolveMassifsWithAnchors workaround specifically patching empty anchors.)*
- **Citat verbatim:**
```text
// app/lib/components/me/massif_catalog.dart:9-12, 41-42
const List<Massif> kDefaultRomanianMassifs = [
  Massif(id: 'bucegi', name: 'Bucegi', anchors: []),
  ...
  Massif(id: 'penteleu', name: 'Penteleu', anchors: []),
];
// app/lib/util/journal/massifs.dart:368-371
  Massif(
    id: 'penteleu',
    name: 'Siriu-Penteleu',
    anchors: [
// app/lib/services/journal/activity_heatmap_aggregator.dart:96-103
  static List<Massif> resolveMassifsWithAnchors(List<Massif> catalogMassifs) {
    final anchorById = <String, List<MassifAnchor>>{
      for (final m in kDefaultRomaniaMassifs) m.id: m.anchors,
    };
    final source = catalogMassifs.isNotEmpty
        ? catalogMassifs
        : kDefaultRomaniaMassifs;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'kDefaultRomaniaMassifs\|kDefaultRomanianMassifs' -- app/lib`
```text
app/lib/components/me/massif_catalog.dart:9:const List<Massif> kDefaultRomanianMassifs = [
app/lib/provider/community/community_feed_providers.dart:63:    massifs = kDefaultRomaniaMassifs;
app/lib/routes/journal_screen.dart:81:        ref.watch(massifCatalogProvider).value ?? kDefaultRomanianMassifs;
app/lib/routes/me_screen.dart:46:    totalMassifs: kDefaultRomanianMassifs.length,
app/lib/routes/me_screen.dart:67:        ref.watch(massifCatalogProvider).value ?? kDefaultRomanianMassifs;
app/lib
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'kDefaultRomaniaMassifs\|kDefaultRomanianMassifs' -- app/lib app/test -> 35 matches across massif_catalog.dart, massifs.dart, massif_grid.dart, community_feed_providers.dart, journal_screen.dart, me_screen.dart, settings_offline_regions_screen.dart, trip_assistant_screen.dart, activity_heatmap_aggregator.dart, massif_offline_pack_service.dart, and 4 test files`

#### CORE-10 — `CONFIRMED` (20-verify-01.md), severitate `medium`
- **Locație:** `app/lib/services/journal/my_hikes_repository.dart:48-61`, `app/lib/services/journal/my_hikes_repository.dart:242-286`
- **Notă verificator:** Both loadGuest() and _readOwnLocalCandidates() perform N+1 ObjectBox queries per local trail to re-fetch TrailEntity rows already queried by readGuestLocalTrails/readOwnLocalTrails, and synchronously parse GPX XML on the main isolate when polylines are missing. *(Quote check: PASS (app/lib/services/journal/my_hikes_repository.dart:48-60, 242-258); Guards: Inspected MyHikesRepository.loadGuest, _readOwnLocalCandidates, _findEntityByLocalId, _findEntityById, and _extractTrackFromTrailOrEntity/parseGpxSafely. Each loop builds, runs, and closes a separate ObjectBox Query per trail and calls parseGpxSafely synchronously on the calling UI isolate when polyline is absent.)*
- **Citat verbatim:**
```text
// app/lib/services/journal/my_hikes_repository.dart:48-60
  final guestTrails = readGuestLocalTrails(_store, includeGpx: false);
  final box = _store.box<TrailEntity>();
  final hikes = <HikeSummary>[];

  for (final trail in guestTrails) {
    final localId = trail.localId;
    if (localId == null || localId.isEmpty) continue;
    ...
    final entity = _findEntityByLocalId(box, localId);
    final track = _extractTrackFromTrailOrEntity(trail, entity);
// app/lib/services/journal/my_hikes_repository.dart:242-258
  final ownTrails = readOwnLocalTrails(
    _store,
    accountId: accountId,
    authorActorId: actorId.isNotEmpty ? actorId : null,
  );
  final box = _store.box<TrailEntity>();
  final results = <_LocalHikeCandidate>[];

  for (final trail in ownTrails) {
    final localId = trail.localId;
    TrailEntity? entity;
    if (localId != null && localId.isNotEmpty) {
      entity = _findEntityByLocalId(box, localId);
    } else if (trail.id.isNotEmpty) {
      entity = _findEntityById(box, trail.id);
    }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_findEntityByLocalId\|_findEntityById' -- app/lib/services/journal`
```text
app/lib/services/journal/my_hikes_repository.dart:59:      final entity = _findEntityByLocalId(box, localId);
app/lib/services/journal/my_hikes_repository.dart:254:        entity = _findEntityByLocalId(box, localId);
app/lib/services/journal/my_hikes_repository.dart:256:        entity = _findEntityById(box, trail.id);
app/lib/services/journal/my_hikes_repository.dart:308:  TrailEntity? _findEntityByLocalId(Box<TrailEntity> box, String localId) {
app/lib/services/journal/my_hikes_repository.dart:
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w '_findEntityByLocalId\|_findEntityById' -- app/lib/services/journal -> 5 matches in my_hikes_repository.dart (59, 254, 256, 308, 315)`

#### CORE-12 — `CONFIRMED` (20-verify-01.md), severitate `medium`
- **Locație:** `app/lib/util/emergency/gsm_viewshed.dart:103-124`, `app/lib/util/emergency/rescue_coordinates.dart:272-292`, `app/lib/util/emergency/salvamont_resolver.dart:98-118`, `app/lib/util/live/exif_photo_verifier.dart:66-76`
- **Notă verificator:** Four private copies of _haversineM and three private copies of _bearingDeg are duplicated across util/emergency and util/live (3+ duplicated places). *(Quote check: PASS (app/lib/util/emergency/rescue_coordinates.dart:272-282; app/lib/util/live/exif_photo_verifier.dart:66-76); Guards: Checked known decision on SOS/BLE isolation from navigation; placing a pure Dart geo_math helper in util/geo/ keeps util/emergency decoupled from navigation while consolidating all 4 _haversineM and 3 _bearingDeg copies (which all use r=6371000.0).)*
- **Citat verbatim:**
```text
// app/lib/util/emergency/rescue_coordinates.dart:272-282
double _haversineM(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  final dLat = _toRad(lat2 - lat1);
  final dLon = _toRad(lon2 - lon1);
  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(_toRad(lat1)) *
          math.cos(_toRad(lat2)) *
          math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.atan2(math.sqrt(a), math.sqrt(math.max(0.0, 1.0 - a)));
}
// app/lib/util/live/exif_photo_verifier.dart:66-76
double _haversineM(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  final dLat = (lat2 - lat1) * math.pi / 180.0;
  final dLon = (lon2 - lon1) * math.pi / 180.0;
  final a = ...
  return 2 * r * math.atan2(math.sqrt(a), math.sqrt(math.max(0.0, 1.0 - a)));
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_haversineM\|_bearingDeg' -- app/lib/util/emergency app/lib/util/live`
```text
app/lib/util/emergency/gsm_viewshed.dart:103:double _haversineM(double lat1, double lon1, double lat2, double lon2) {
app/lib/util/emergency/gsm_viewshed.dart:116:double _bearingDeg(double lat1, double lon1, double lat2, double lon2) {
app/lib/util/emergency/rescue_coordinates.dart:272:double _haversineM(double lat1, double lon1, double lat2, double lon2) {
app/lib/util/emergency/rescue_coordinates.dart:284:double _bearingDeg(double lat1, double lon1, double lat2, double lon2) {
app/lib/util/eme
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w '_haversineM\|_bearingDeg' -- app/lib/util/emergency app/lib/util/live -> 7 helper definitions (_haversineM in gsm_viewshed.dart:103, rescue_coordinates.dart:272, salvamont_resolver.dart:98, exif_photo_verifier.dart:66; _bearingDeg in gsm_viewshed.dart:116, rescue_coordinates.dart:284, salvamont_resolver.dart:110) plus 14 call sites`

#### CORE-14 — `CONFIRMED` (20-verify-01.md), severitate `medium`
- **Locație:** `app/lib/theme/outdoor_tokens.dart:219-252`, `app/lib/components/route_planner/settings_tab.dart:15-60`, `app/lib/services/massif_offline_pack_service.dart:1015-1046`, `app/lib/routes/settings_notifications_screen.dart:39-80`, `app/lib/routes/settings_offline_regions_screen.dart:98-146`
- **Notă verificator:** Five separate hydration/write-chain implementations (plus 3 direct store writers) manage overlapping slices of SmartOutdoorPrefsStore without notifying sibling consumers, causing desynced state across screens and notifiers. *(Quote check: PASS (app/lib/routes/settings_notifications_screen.dart:67-77; app/lib/routes/settings_offline_regions_screen.dart:140-145); Guards: Inspected all 5 consumers in where plus NavigationScreen, ConnectedDevicesScreen, and PeakFinderSheet. Each maintains separate local state / _hydrate / _writeChain; only SettingsNotificationsScreen and NavigationScreen invalidate smartOutdoorPrefsProvider, and none invalidate sibling SunModeNotifier or WifiAutoDownloadSavedNotifier or screen-local _outdoorPrefs state.)*
- **Citat verbatim:**
```text
// app/lib/routes/settings_notifications_screen.dart:67-77
  final nextWrite = _writeChain.then((_) async {
    final current = await store.load();
    await store.save(transform(current));
  });
  _writeChain = nextWrite.catchError((_) {});
  if (widget.prefsStore == null) {
    return nextWrite.whenComplete(() {
      if (mounted) {
        ref.invalidate(smartOutdoorPrefsProvider);
      }
    });
  }
// app/lib/routes/settings_offline_regions_screen.dart:140-145
  _prefsWriteChain = _prefsWriteChain
      .then((_) async {
        final disk = await store.load();
        await store.save(transform(disk));
      })
      .catchError((_) {});
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'smartOutdoorPrefsProvider' -- app/lib`
```text
app/lib/components/route_planner/settings_tab.dart:62:final smartOutdoorPrefsProvider =
app/lib/components/route_planner/settings_tab.dart:72:      ref.watch(smartOutdoorPrefsProvider.select((p) => p.fitnessPaceLevel));
app/lib/components/route_planner/settings_tab.dart:84:      ref.watch(smartOutdoorPrefsProvider.select((p) => p.maxSacGrade));
app/lib/components/route_planner/settings_tab.dart:94:      ref.watch(smartOutdoorPrefsProvider.select((p) => p.avoidSteepHills));
app/lib/routes/navigat
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked 'smartOutdoorPrefsProvider' -- app/lib -> 14 matches across settings_tab.dart, navigation_screen.dart, and settings_notifications_screen.dart`

#### CORE-21 — `CONFIRMED` (20-verify-02.md), severitate `medium`
- **Locație:** `app/lib/provider/trail/trail_sync_provider.dart:1632-1657`, `app/lib/provider/trail/trail_sync_provider.dart:1079-1080`
- **Notă verificator:** deleteUnsynced's signed-in delete path invalidates trailLibraryProvider and profileTrailsProvider but omits localTrailProvider(localId) (unlike _deleteGuestUnsynced at line 1655 and _finalizeUploadedTrail at line 1080) and ownLiveCaptureProvider(localId), risking stale provider state if a listener remains mounted or the row is demoted. *(Quote check: PASS (app/lib/provider/trail/trail_sync_provider.dart:1632-1638,1654-1656); Guards: Checked trail_dropdown.dart:574-589 (pops Navigator if canPop() without invalidating localTrailProvider), sync_status_section.dart:333 (discardDraft -> deleteUnsynced), and local_trail_provider.dart:27-56 (synchronous @riverpod providers watching only objectBoxProvider, which retain stale cached Trail/bool while mounted or on demotedStillHeld).)*
- **Citat verbatim:**
```text
// app/lib/provider/trail/trail_sync_provider.dart:1632-1638
    ref.invalidate(trailLibraryProvider);
    final userEntity = store.box<UserEntity>().getAll().firstOrNull;
    if (userEntity != null) {
      ref.invalidate(profileTrailsProvider('@${userEntity.preferredUsername}'));
    }

    return UnsyncedDeleteResult.deleted;
// app/lib/provider/trail/trail_sync_provider.dart:1654-1656
    ref.invalidate(trailLibraryProvider);
    ref.invalidate(localTrailProvider(localId));
    return UnsyncedDeleteResult.deleted;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'localTrailProvider' -- app/lib/provider/trail/trail_sync_provider.dart app/lib/components/trail/trail_dropdown.dart`
```text
app/lib/provider/trail/trail_sync_provider.dart:1080:    ref.invalidate(localTrailProvider(localId));
app/lib/provider/trail/trail_sync_provider.dart:1458:    ref.invalidate(localTrailProvider(localId));
app/lib/provider/trail/trail_sync_provider.dart:1655:    ref.invalidate(localTrailProvider(localId));
```
  - Verificare Faza 2: `git grep -n --untracked -w 'localTrailProvider' -- app/lib/provider/trail/trail_sync_provider.dart app/lib/components/trail/trail_dropdown.dart -> invalidated at lines 518,564,584,607,1002,1018,1037,1057,1080,1189,1458,1655 in trail_sync_provider.dart and line 197 in trail_dropdown.dart, but omitted in deleteUnsynced's signed-in return path (1632-1638).`

#### GO-01 — `CONFIRMED` (20-verify-02.md), severitate `medium`
- **Locație:** `db/routes/trail_live.go:1-2238`
- **Notă verificator:** db/routes/trail_live.go is a 2238-line god file mixing 6 distinct backend domains in a single file. *(Quote check: PASS (db/routes/trail_live.go:135-145); Guards: Inspected top-level declarations in db/routes/trail_live.go: mixes handler setup/route guards, presence/heartbeat/SSE stream, trail reports/voting, SOS create/update/respond/push-targets, push subscriptions, and RunTrailLiveGC, whereas sibling domains are already split into separate files.)*
- **Citat verbatim:**
```text
// db/routes/trail_live.go:135-146
type TrailLiveHandler struct {
	Hub           *live.TrailLiveHub
	Store         *live.LiveMemoryStore
	Now           func() time.Time
	RateLimiters  *live.LiveRateLimiterSet
	Vapid         *live.VapidDispatcher
	ActorCache    *ActorIDCache
	EnvService    *env.EnvironmentService
	StreetService *env.StreetPreviewService
	Ancpi         *AncpiProxyHandler
	vapidOnce     sync.Once
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l db/routes/trail_live.go`
```text
2238 db/routes/trail_live.go
```
  - Verificare Faza 2: `wc -l db/routes/trail_live.go -> 2238 db/routes/trail_live.go`

#### GO-02 — `CONFIRMED` (20-verify-02.md), severitate `medium`
- **Locație:** `db/services/trailmerge/service.go:1-1642`, `db/routes/trail_highlights.go:1-1380`, `db/services/live/memory_store.go:1-1339`
- **Notă verificator:** All three files exceed 1300 lines and mix multiple separable domain responsibilities without file boundaries. *(Quote check: PASS (db/services/trailmerge/service.go:153-165); Guards: Inspected top-level declarations across all 3 files; each mixes unrelated domain boundaries (types/selection/suggest/merge in service.go; handlers/GPX math/EXIF+PNG+WebP stripping in trail_highlights.go; presence+grid/groups+corridor LRU/reports+SOS/push subs in memory_store.go).)*
- **Citat verbatim:**
```text
// db/services/trailmerge/service.go:153-165
func Suggest(app core.App, actorID string, request SuggestRequest) (*SuggestResponse, error) {
	switch request.Mode {
	case SuggestModeManualSelection:
		return suggestForManualSelection(app, actorID, request.TrailIDs)
	case SuggestModeAutoDiscovery:
		return suggestForAutoDiscovery(app, actorID, request.SourceTrailID)
	default:
		return nil, ErrUnknownSuggestMode
	}
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l db/services/trailmerge/service.go db/routes/trail_highlights.go db/services/live/memory_store.go`
```text
1642 db/services/trailmerge/service.go
1380 db/routes/trail_highlights.go
1339 db/services/live/memory_store.go
```
  - Verificare Faza 2: `wc -l db/services/trailmerge/service.go db/routes/trail_highlights.go db/services/live/memory_store.go -> 1642, 1380, 1339 (6599 total)`

#### GO-04 — `CONFIRMED` (20-verify-02.md), severitate `medium`
- **Locație:** `db/routes/trail_live_watch.go:35-66`, `db/routes/trail_live_groups.go:804-812`
- **Notă verificator:** watchEtaByTokenH is only deleted on token rotation and DeleteGroupWatch, leaking an entry on every group TTL expiration in GC and every last-member LeaveGroup revocation. *(Quote check: PASS (db/routes/trail_live_watch.go:35-38; db/routes/trail_live_groups.go:804-812); Guards: Checked LeaveGroup (db/routes/trail_live_groups.go:805-812), cleanTrailGroupsGC (db/routes/trail_live_groups.go:827-851), and LiveMemoryStore.SweepGroupsGC (db/services/live/memory_store.go:842-879); none delete from watchEtaByTokenH when revoking on last-member leave or sweeping expired groups. Downgraded from high to medium per §6 rubric because it is an unbounded server memory leak on normal expiry/leave rather than a wrong hiker safety/behavior bug or O(n) per-GPS-fix work.)*
- **Citat verbatim:**
```text
// db/routes/trail_live_watch.go:35-38
var (
	watchEtaMu       sync.RWMutex
	watchEtaByTokenH = make(map[string]watchEtaState)
)

// db/routes/trail_live_groups.go:804-812
	// Last member left: revoke the family watch link so it stops working.
	if store.GroupMemberCount(code) == 0 {
		if _, dbErr := e.App.DB().NewQuery(
			"UPDATE trail_groups SET watch_token_hash = '', watch_created_at = '' WHERE code = {:code}",
		).Bind(dbx.Params{"code": code}).Execute(); dbErr != nil {
			e.App.Logger().Warn("leave group: failed to revoke watch token", "code", code, "error", dbErr)
		}
		store.SetGroupWatchToken(code, "", time.Time{})
	}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'deleteWatchEtaState\|watchEtaByTokenH' -- db`
```text
db/routes/trail_live_watch.go:37:	watchEtaByTokenH = make(map[string]watchEtaState)
db/routes/trail_live_watch.go:45:	st, ok := watchEtaByTokenH[tokenHash]
db/routes/trail_live_watch.go:55:	watchEtaByTokenH[tokenHash] = st
db/routes/trail_live_watch.go:64:	delete(watchEtaByTokenH, tokenHash)
db/routes/trail_live_watch.go:376:		deleteWatchEtaState(activeWatchHash)
db/routes/trail_live_watch.go:442:	deleteWatchEtaState(meta.WatchTokenHash)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'deleteWatchEtaState\|watchEtaByTokenH' -- db -> exact 7 hits (init at line 37, read 45, write 55, delete 64, callers at lines 376 and 442 only).`

#### GO-05 — `CONFIRMED` (20-verify-03.md), severitate `medium`
- **Locație:** `db/routes/trail_live_store_bridge.go:190-271`, `db/routes/trail_live_sos_tombstone.go:148-150`
- **Notă verificator:** Verbatim quotes and callers verified. Downgraded from high to medium per §6 rubric because SQLite hydration failure is a latent error-path trigger (not hit in normal error-free use) that permanently desyncs RAM state from SQLite and renders caller error checks dead. *(Quote check: PASS (db/routes/trail_live_store_bridge.go:190-203); Guards: EnsureHydrated (db/services/live/memory_store.go:292-308) skips hydrated.Store(true) only if loader returns an error, but HydrateLiveMemoryStore ignores errors on all 4 queries (if ...; err == nil) and returns nil unconditionally. Callers MySos (trail_live_sos_tombstone.go:148-150) and startLiveMemoryLifecycle (sqlite_tuning.go:58-60) have unreachable err != nil branches; MySos lines 152-162 still re-query sos_alerts directly and return 503 on SQLite failure, whereas LiveMemoryStore-backed Heartbeat/State/Summary permanently serve empty cached SOS/reports if hydration fails silently.)*
- **Citat verbatim:**
```text
// db/routes/trail_live_store_bridge.go:190-203
func HydrateLiveMemoryStore(app core.App, store *live.LiveMemoryStore) error {
	return store.EnsureHydrated(func(s *live.LiveMemoryStore) error {
		if reports, err := app.FindRecordsByFilter(
			"trail_reports",
			"condition_status = 'active' || condition_status = 'dry_or_closed'",
			"",
			0,
			0,
			nil,
		); err == nil {
			for _, rec := range reports {
				s.UpsertReport(recordToCachedReport(rec))
			}
		}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'HydrateLiveMemoryStore' -- db`
```text
db/routes/trail_live.go:208:	_ = HydrateLiveMemoryStore(app, st)
db/routes/trail_live.go:2162:	_ = HydrateLiveMemoryStore(app, store)
db/routes/trail_live_sos_tombstone.go:148:	if err := HydrateLiveMemoryStore(e.App, h.memoryStore()); err != nil {
db/routes/trail_live_store_bridge.go:190:func HydrateLiveMemoryStore(app core.App, store *live.LiveMemoryStore) error {
db/sqlite_tuning.go:58:	if err := routes.HydrateLiveMemoryStore(app, store); err != nil {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'HydrateLiveMemoryStore' -- db -> 5 matches: db/routes/trail_live.go:208,2162; db/routes/trail_live_sos_tombstone.go:148; db/routes/trail_live_store_bridge.go:190; db/sqlite_tuning.go:58`

#### GO-06 — `CONFIRMED` (20-verify-03.md), severitate `medium`
- **Locație:** `db/services/live/memory_store.go:464-527`, `db/routes/trail_live_store_bridge.go:273-303`
- **Notă verificator:** Verbatim quote and hot-path callers verified. Downgraded from high to medium because trails.polyline is already simplified (not unbounded raw 1Hz GPX growing per GPS fix), making this server-side per-heartbeat bbox allocation and segment projection waste. *(Quote check: PASS (db/services/live/memory_store.go:485-496); Guards: PutTrailCorridor caches decoded trails.polyline in a 512-trail LRU (memory_store.go:541-561), and trails.polyline is Douglas-Peucker simplified on save via SimplifyLatLonMeters (db/util/polyline.go:150). However, CountActiveNearbyUsers runs on every Heartbeat and State (trail_live.go:538,599), allocates GridCellsForBBox over the full rectangular trail bounding box, scans every cell under gridMu.RLock(), and runs DistanceToCorridorMeters over all polyline segments for each candidate. resolveTrailCorridorCached also lacks negative caching for missing/empty trailIDs.)*
- **Citat verbatim:**
```text
// db/services/live/memory_store.go:485-496
	cells := GridCellsForBBox(minLat, maxLat, minLon, maxLon, PresenceCorridorRadiusMeters+250.0)
	candidates := make([]string, 0, 16)

	s.gridMu.RLock()
	for _, ck := range cells {
		for dh := range s.grid[ck] {
			if dh != "" && dh != callerDeviceHash {
				candidates = append(candidates, dh)
			}
		}
	}
	s.gridMu.RUnlock()
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'CountActiveNearbyUsers\|resolveTrailCorridorCached' -- db`
```text
db/routes/trail_live.go:434:	corridor := resolveTrailCorridorCached(app, store, trailID, refLat, refLon, hasRefCoords)
db/routes/trail_live.go:435:	activeHikers := store.CountActiveNearbyUsers(corridor, callerDeviceHash, now)
db/services/live/memory_store.go:464:func (s *LiveMemoryStore) CountActiveNearbyUsers(corridor [][2]float64, callerDeviceHash string, now time.Time) int {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'CountActiveNearbyUsers\|resolveTrailCorridorCached' -- db -> matches db/routes/trail_live.go:434,435; db/routes/trail_live_store_bridge.go:273; db/services/live/memory_store.go:10,462,464; plus memory_store_test.go:84,91,97,233`

#### GO-08 — `CONFIRMED` (20-verify-03.md), severitate `medium`
- **Locație:** `db/routes/trail_live.go:2078-2154`, `db/routes/trail_live.go:1996-2015`
- **Notă verificator:** Verified verbatim; real recurring DB scan and N+1 write waste on a 2-minute cron job. *(Quote check: PASS (db/routes/trail_live.go:2087-2092, 2137); Guards: Migration 1793610000 added idx_push_subscriptions_last_seen on `last_seen` and backfilled empty last_seen rows; PushSubscribe sets last_seen. Wrapping last_seen in COALESCE(NULLIF(last_seen, ''), NULLIF(updated, ''), created) defeats the index on the 2-min cron (*/2 * * * *), purgeIdlePushSubscriptions and ReportStalePushEndpoints issue per-row UPDATE/DELETE statements outside a transaction, and purgeDisallowedPushSubscriptions performs a full table scan every 2 minutes.)*
- **Citat verbatim:**
```text
// db/routes/trail_live.go:2087-2092
	if err := app.DB().NewQuery(
		"SELECT id, endpoint FROM push_subscriptions " +
			"WHERE COALESCE(NULLIF(last_seen, ''), NULLIF(updated, ''), created) < {:cutoff}",
	).Bind(dbx.Params{"cutoff": toPBDateTime(cutoff).String()}).All(&rows); err != nil {
		return err
	}

// db/routes/trail_live.go:2137
	if err := app.DB().NewQuery("SELECT id, endpoint FROM push_subscriptions").All(&rows); err != nil {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'idx_push_subscriptions_last_seen\|trail-live-gc' -- db`
```text
db/main.go:522:	app.Cron().MustAdd("trail-live-gc", "*/2 * * * *", func() {
db/migrations/1793610000_push_subscriptions_last_seen.go:22:		if col.GetIndex("idx_push_subscriptions_last_seen") == "" {
db/migrations/1793610000_push_subscriptions_last_seen.go:23:			col.AddIndex("idx_push_subscriptions_last_seen", false, "`last_seen`", "")
```
  - Verificare Faza 2: `git grep -n --untracked 'idx_push_subscriptions_last_seen\|trail-live-gc' -- db -> db/main.go:522,524; db/migrations/1793610000_push_subscriptions_last_seen.go:22,23,40; plus migration test`

#### GO-09 — `CONFIRMED` (20-verify-03.md), severitate `medium`
- **Locație:** `db/routes/trail_leaderboard.go:179-188`, `db/routes/trail_leaderboard.go:202-272`
- **Notă verificator:** Verified verbatim. Downgraded from high to medium because this is a rate-limited read endpoint rather than per-GPS-fix work or a behavior bug, while per-request GPX XML parsing and full verified summit_logs loading remain concrete waste. *(Quote check: PASS (db/routes/trail_leaderboard.go:179-188); Guards: Public GET /api/v1/live/trail/{id}/leaderboard is rate-limited by s.Leaderboard/s.LeaderboardIP (trail_live_public.go:343-347), but has no summit-coordinate or query-result cache. Note that callerChronological (me.lastSeconds/previousSeconds) uses caller's all-time verified logs even for period=month/friends, so SQL filtering for rows requires keeping a small caller-specific query.)*
- **Citat verbatim:**
```text
// db/routes/trail_leaderboard.go:179-188
	var summit *leaderboardSummitDto
	if trailPts, gpxErr := hooks.ReadRecordGPXPoints(e.App, trailRec); gpxErr == nil && len(trailPts) > 0 {
		if sPt, _, ok := hooks.FindTrailSummit(trailPts); ok {
			summit = &leaderboardSummitDto{
				Lat: sPt.Lat,
				Lon: sPt.Lon,
				Ele: sPt.Ele,
			}
		}
	}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'ReadRecordGPXPoints' -- db`
```text
db/hooks/summit_log_ascent.go:300:func ReadRecordGPXPoints(app core.App, r *core.Record) ([]Pt, error) {
db/hooks/summit_log_ascent.go:408:				trailPts, errTrail := ReadRecordGPXPoints(e.App, trail)
db/hooks/summit_log_ascent.go:409:				logPts, errLog := ReadRecordGPXPoints(e.App, e.Record)
db/routes/trail_highlights.go:387:	if pts, gpxErr := hooks.ReadRecordGPXPoints(app, trailRec); gpxErr == nil && len(pts) > 0 {
db/routes/trail_leaderboard.go:180:	if trailPts, gpxErr := hooks.ReadRecordGPXPoi
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'ReadRecordGPXPoints' -- db -> 5 matches: db/hooks/summit_log_ascent.go:300,408,409; db/routes/trail_highlights.go:387; db/routes/trail_leaderboard.go:180`

#### GO-10 — `CONFIRMED` (20-verify-03.md), severitate `medium`
- **Locație:** `db/routes/trail_highlights.go:379-452`, `db/routes/trail_highlights.go:541-558`
- **Notă verificator:** Verified verbatim; unbounded tip fetch + author lookup before Go-side slicing and repeated GPX disk XML parsing on highlight/tip/photo writes. *(Quote check: PASS (db/routes/trail_highlights.go:387-397, 543-547); Guards: GetTrailHighlights caps highlights at 500 and slices tips to maxTipsPerHighlight in Go (line 577), but loads all hidden=0 trail_highlight_tips rows via All(&tipRecords) and resolves all tip author names before truncating. evaluateTrailGpsVerification is invoked on 3 write endpoints (lines 671, 819, 1033) and loadTrailTrackCoords calls ReadRecordGPXPoints before checking trails.polyline (note: if switching to polyline, check PolylineToleranceMeters against the 50m verification radius).)*
- **Citat verbatim:**
```text
// db/routes/trail_highlights.go:387-397
	if pts, gpxErr := hooks.ReadRecordGPXPoints(app, trailRec); gpxErr == nil && len(pts) > 0 {
		out := make([][2]float64, 0, len(pts))
		for _, p := range pts {
			if !math.IsNaN(p.Lat) && !math.IsInf(p.Lat, 0) && !math.IsNaN(p.Lon) && !math.IsInf(p.Lon, 0) {
				out = append(out, [2]float64{p.Lat, p.Lon})
			}
		}

// db/routes/trail_highlights.go:543-547
		var tipRecords []*core.Record
		tipErr := e.App.RecordQuery("trail_highlight_tips").
			AndWhere(dbx.In("highlight_id", hlIDs...)).
			AndWhere(dbx.NewExp("hidden = 0")).
			All(&tipRecords)
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'loadTrailTrackCoords\|projectPointOntoTrack' -- db`
```text
db/routes/trail_highlights.go:379:func loadTrailTrackCoords(app core.App, trailID string) [][2]float64 {
db/routes/trail_highlights.go:410:func projectPointOntoTrack(pts [][2]float64, lat, lon float64) (minDistM float64, alongTrackM float64, ok bool) {
db/routes/trail_highlights.go:463:		if trackPts := loadTrailTrackCoords(app, trailID); len(trackPts) > 0 {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'loadTrailTrackCoords\|projectPointOntoTrack' -- db -> db/routes/trail_highlights.go:379,410,463`

#### GO-11 — `CONFIRMED` (20-verify-03.md), severitate `medium`
- **Locație:** `db/services/trailmerge/service.go:659-668`, `db/services/trailmerge/service.go:346-365`, `db/services/trailmerge/service.go:980-993`, `db/services/trailmerge/service.go:1548-1561`
- **Notă verificator:** Verified verbatim across all 4 cited regions; concrete O(n^2) geometry reload and N+1 SQL queries in trail merge suggest/execute paths. *(Quote check: PASS (db/services/trailmerge/service.go:660-667); Guards: suggestForManualSelection has no cap on trailIDs and calls geometryWarnings(app, other, candidate) in an O(n^2) loop, re-parsing/re-loading coordinates 2*n*(n-1) times despite chooseTargetTrail already loading coordsByTrailID (lines 344, 367). Confirmed N+1 queries in buildTargetSelectionStats (lines 346-365, 5 CountRecords per trail), sharedTrails loop (lines 980-993, FindRecordById per share), and buildMergedCommentText (lines 1548-1561, FindRecordById per comment). Note: FindCollectionByNameOrId calls at lines 1233, 1294, 1380, 1434 are outside loops.)*
- **Citat verbatim:**
```text
// db/services/trailmerge/service.go:660-667
	for _, candidate := range trails {
		warnings := make([]string, 0)
		for _, other := range trails {
			if candidate.Id == other.Id {
				continue
			}
			warnings = appendUniqueStrings(warnings, geometryWarnings(app, other, candidate)...)
		}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'geometryWarnings\|buildMergedCommentText' -- db`
```text
db/services/trailmerge/service.go:666:			warnings = appendUniqueStrings(warnings, geometryWarnings(app, other, candidate)...)
db/services/trailmerge/service.go:1389:			"text":   buildMergedCommentText(ctx.App, sourceComment),
db/services/trailmerge/service.go:1459:func geometryWarnings(app core.App, source *core.Record, target *core.Record) []string {
db/services/trailmerge/service.go:1548:func buildMergedCommentText(app core.App, comment *core.Record) string {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'geometryWarnings\|buildMergedCommentText' -- db -> db/services/trailmerge/service.go:666,1389,1459,1548`

#### GO-13 — `CONFIRMED` (20-verify-03.md), severitate `medium`
- **Locație:** `db/services/env/firms_ingestor.go:108-119`, `db/services/env/types.go:64-96`
- **Notă verificator:** Verified verbatim; O(n^2) detection dedup and full-record trail table load on a 30-min cron with a 45s timeout. *(Quote check: PASS (db/services/env/firms_ingestor.go:108-114); Guards: firms-wildfire-sync runs every 30 min (db/main.go:568, */30 * * * *) under a 45s timeout; fetchFirmsFeedCSV caps CSV body at 16MB and filters to Romania bbox, but deduplicates *cluster via O(n^2) Haversine; LoadPublicTrailCorridors loads full *core.Record rows for all public trails with polyline != '' instead of selecting only id and polyline.)*
- **Citat verbatim:**
```text
// db/services/env/firms_ingestor.go:108-114
		duplicate := false
		for _, existing := range *cluster {
			if util.HaversineDistanceMeters(lat, lon, existing.Lat, existing.Lon) <= 500.0 {
				duplicate = true
				break
			}
		}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'LoadPublicTrailCorridors' -- db`
```text
db/services/env/firms_ingestor.go:150:	corridors, err := LoadPublicTrailCorridors(app)
db/services/env/gfw_disturbance_scanner.go:77:	corridors, err := LoadPublicTrailCorridors(app)
db/services/env/types.go:64:func LoadPublicTrailCorridors(app core.App) ([]TrailCorridor, error) {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'LoadPublicTrailCorridors' -- db -> db/services/env/firms_ingestor.go:150; db/services/env/gfw_disturbance_scanner.go:77; db/services/env/types.go:64`

#### GO-15 — `CONFIRMED` (20-verify-03.md), severitate `medium`
- **Locație:** `db/routes/trail_highlights.go:1213-1380`, `db/util/image_exif_strip.go:23-147`
- **Notă verificator:** Verified verbatim; security-sensitive EXIF/GPS metadata stripping binary parsers are duplicated across two files with existing DecodeConfig drift inside a 1380-line route file. *(Quote check: PASS (db/routes/trail_highlights.go:1252-1255; db/util/image_exif_strip.go:50-53); Guards: stripHighlightJPEGSegments (51 lines) and stripHighlightWebPChunks (41 lines) duplicate util/image_exif_strip.go's stripJPEGSegments and stripWebPChunks verbatim aside from error values; trail_highlights.go additionally accepts PNG, 5MB cap, and runs jpeg/png.DecodeConfig (already drifted from util/image_exif_strip.go).)*
- **Citat verbatim:**
```text
// db/routes/trail_highlights.go:1252-1255
func stripHighlightJPEGSegments(raw []byte) ([]byte, error) {
	if len(raw) < 4 || raw[0] != 0xFF || raw[1] != 0xD8 {
		return nil, errTrailViewCorruptContainer
	}

// db/util/image_exif_strip.go:50-53
func stripJPEGSegments(raw []byte) ([]byte, error) {
	if len(raw) < 4 || raw[0] != 0xFF || raw[1] != 0xD8 {
		return nil, ErrCorruptContainer
	}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'StripImageMetadata\|stripTrailViewPhotoMetadata' -- db`
```text
db/routes/trail_highlights.go:1021:	cleanBytes, ext, _, sErr := stripTrailViewPhotoMetadata(rawBytes)
db/routes/trail_highlights.go:1213:func stripTrailViewPhotoMetadata(raw []byte) (clean []byte, ext string, mimeType string, err error) {
db/routes/trail_live.go:684:			cleanBytes, ext, _, sErr := util.StripImageMetadata(rawBytes)
db/util/image_exif_strip.go:23:func StripImageMetadata(raw []byte) (clean []byte, ext string, mimeType string, err error) {
```
  - Verificare Faza 2: `git grep -n --untracked 'StripImageMetadata\|stripTrailViewPhotoMetadata' -- db -> 24 matches: trail_highlights.go:1021,1213; trail_live.go:684; util/image_exif_strip.go:23; plus unit tests`

#### GO-18 — `CONFIRMED` (20-verify-03.md), severitate `medium`
- **Locație:** `db/routes/account.go:102-162`, `db/routes/device_session.go:90-169`, `db/routes/trail_highlights.go:91-122`
- **Notă verificator:** Verified verbatim; 3 duplicated/sidecar rate-limiter implementations across routes instead of reusing live.SlidingWindowLimiter and LiveRateLimiterSet. *(Quote check: PASS (db/routes/account.go:102-108; db/routes/device_session.go:90-96); Guards: live.SlidingWindowLimiter (db/services/live/rate_limiter.go:29-227) already implements 32-shard Check(key, now) and Peek(key, now) with bounded eviction, and live.LiveRateLimiterSet holds endpoint limiters. accountDeleteRateLimiter and deviceSessionFailLimiter duplicate sliding-window slice tracking with 4096-entry pruning, while highlightLimitersBySet retains *live.LiveRateLimiterSet pointers in an unbounded package-level sync.Map.)*
- **Citat verbatim:**
```text
// db/routes/account.go:102-108
type accountDeleteRateLimiter struct {
	mu       sync.Mutex
	max      int
	window   time.Duration
	now      func() time.Time
	attempts map[string][]time.Time
}

// db/routes/device_session.go:90-96
type deviceSessionFailLimiter struct {
	mu       sync.Mutex
	max      int
	window   time.Duration
	now      func() time.Time
	attempts map[string][]time.Time
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'accountDeleteRateLimiter\|deviceSessionFailLimiter\|highlightLimitersBySet' -- db`
```text
db/routes/account.go:102:type accountDeleteRateLimiter struct {
db/routes/device_session.go:90:type deviceSessionFailLimiter struct {
db/routes/trail_highlights.go:99:	highlightLimitersBySet sync.Map // map[*live.LiveRateLimiterSet]*highlightRateLimiterGroup
```
  - Verificare Faza 2: `git grep -n --untracked -w 'accountDeleteRateLimiter\|deviceSessionFailLimiter\|highlightLimitersBySet' -- db -> db/routes/account.go:102; db/routes/device_session.go:90; db/routes/trail_highlights.go:99`

#### MAP-01 — `CONFIRMED` (20-verify-04.md), severitate `medium`
- **Locație:** `app/lib/components/base/trail_map.dart:109-149`, `app/lib/components/base/trail_map.dart:293-299`, `app/lib/util/region/proxy_style_rewriter.dart:41-55`, `app/lib/routes/trail_detail_map_screen.dart:347-351`
- **Notă verificator:** Confirmed: every TrailMap.build synchronously performs 3 jsonDecode and 2 jsonEncode passes over ~260 KB style JSON (unlike TrailCollectionMap which caches attributions), triggered on every elevation scrub frame and sheet drag; calibrated to medium per rubric (real CPU/GC waste with concrete trigger, not O(n) per-GPS-fix track growth or functional wrong-behavior bug). *(Quote check: PASS (app/lib/components/base/trail_map.dart:109-115,134-144,298, app/lib/util/region/proxy_style_rewriter.dart:54, app/lib/routes/trail_detail_map_screen.dart:347); Guards: Checked app/lib/components/base/trail_map.dart:103-149 (no memoization on _composeStyle or overlayAttributionsFromStyleJson), app/lib/util/map/overlay_style_diff.dart:54-61 (calls jsonDecode again), and app/lib/routes/trail_detail_map_screen.dart:694-700 (elevation profile onScrubChanged calls setState on every drag update, rebuilding TrailMap))*
- **Citat verbatim:**
```text
// app/lib/components/base/trail_map.dart:109-115, 134-149
    final baseAsync = ref.watch(mapStyleJsonProvider);
    final baseJson = baseAsync.value;
    final error = baseAsync.error;

    final composed = _composeStyle(baseJson);
    if (composed != null) _lastStyleJson = composed;
    final styleJson = _lastStyleJson;
...
  String? _composeStyle(String? baseJson) {
    if (baseJson == null) return null;
    try {
      final decoded = jsonDecode(baseJson) as Map<String, dynamic>;
      final offlineStyle = rewriteStyleForProxy(
        decoded,
        proxyBaseUrl: ref.read(tileProxyBaseUrlProvider),
        dark:
            effectiveBrightness(ref.read(themeModeProvider)) == Brightness.dark,
      );
      return jsonEncode(offlineStyle);

// app/lib/components/base/trail_map.dart:298
          extraAttributions: overlayAttributionsFromStyleJson(styleJson),

// app/lib/util/region/proxy_style_rewriter.dart:54
  final out = jsonDecode(jsonEncode(style)) as Map<String, dynamic>;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'TrailMap' -- app/lib/routes/trail_detail_map_screen.dart`
```text
app/lib/routes/trail_detail_map_screen.dart:347:              child: TrailMap(
```
  - Verificare Faza 2: `git grep -n --untracked -w 'TrailMap' -- app/lib/routes/trail_detail_map_screen.dart -> matched line 347; ls -lh app/assets/map/ -> wanderer_dark.json 262K, wanderer_light.json 260K`

#### MAP-02 — `CONFIRMED` (20-verify-04.md), severitate `medium`
- **Locație:** `app/lib/components/map/route_segment_layer.dart:63-85`, `app/lib/components/map/route_segment_layer.dart:215-225`, `app/lib/routes/route_planner_screen.dart:882-892`
- **Notă verificator:** Confirmed latent bug in RouteSegmentLayer.update: line 84 checks (!_added) instead of (!_added || !identical(style, _style)), contradicting lines 61-62 and failing to re-add the source and 6 layers on a fresh StyleController (masked by a flawed unit test assertion at route_segment_layer_test.dart:182). Downgraded from high to medium because RoutePlannerScreen does not currently call setStyle() in normal use. *(Quote check: PASS (app/lib/components/map/route_segment_layer.dart:63-85,218-225, app/lib/routes/route_planner_screen.dart:882-891); Guards: Checked route_segment_layer.dart:61-85, trail_view_layer.dart:240-247, route_segment_layer_test.dart:174-184 (asserts reloaded.count('upload')==1 instead of addSource/addLayer), and maplibre_android/maplibre_ios didUpdateWidget (does not reload initStyle); RoutePlannerScreen currently has no setStyle() call)*
- **Citat verbatim:**
```text
// app/lib/components/map/route_segment_layer.dart:63-85, 218-225
    final shown =
        _added &&
        identical(style, _style) &&
        _segments != null &&
        _data != null;
    ...
    if (!_added) {
      await style.addSource(ml.GeoJsonSource(id: sourceId, data: data));
      ...
    }
    ...
    try {
      await style.updateGeoJsonSource(id: sourceId, data: data);
    } catch (_) {
      _forget();
      rethrow;
    }

// app/lib/routes/route_planner_screen.dart:882-891
  void _onStyleLoaded(ml.StyleController style) {
    ...
    _resolvedStyle = style;
    _segmentLayer
        .update(style, ref.read(routeAnchorsProvider).segments)
        .ignore();
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'RouteSegmentLayer' -- app/lib`
```text
app/lib/components/map/route_segment_layer.dart:14:class RouteSegmentLayer {
app/lib/components/map/route_segment_layer.dart:15:  RouteSegmentLayer({
app/lib/routes/route_planner_screen.dart:112:  final _segmentLayer = RouteSegmentLayer();
```
  - Verificare Faza 2: `git grep -n --untracked -w 'RouteSegmentLayer' -- app/lib -> matched route_segment_layer.dart:14,15 and route_planner_screen.dart:112; git grep -n --untracked 'setStyle' -- app/lib/routes/route_planner_screen.dart -> 0 matches`

#### MAP-04 — `PARTLY` (20-verify-05.md), severitate `medium`
- **Locație:** `app/lib/routes/settings_offline_regions_screen.dart:1475-1481`, `app/lib/routes/settings_offline_regions_screen.dart:1556-1573`, `app/lib/services/massif_offline_pack_service.dart:135-169`, `app/lib/services/massif_offline_pack_service.dart:479-589`
- **Parte exclusă la verificare:** Recomputes for 'all 32 cards on every build' — ListView.separated lazily invokes itemBuilder only for visible cards in the horizontal viewport, not all 32.
- **Notă verificator:** Per-visible-card double recomputation of trailsForMassif and overlappingRegionsForMassif inside itemBuilder causes avoidable CPU work on every progress tick and search keystroke, though lazy ListView rendering bounds it to visible cards rather than all 32. *(Quote check: PASS (app/lib/routes/settings_offline_regions_screen.dart:1477-1480,1556-1571); Guards: Checked ListView.separated in settings_offline_regions_screen.dart:1550-1574 and massif_offline_pack_service.dart:135-169,479-589. ListView.separated builds lazily only for visible horizontal viewport cards (~2-4 cards), not all 32 cards at once. However, every visible card's itemBuilder calls both estimateMassifPack and isMassifReadyOffline, each scanning all trails via resolveMassifForTrail (32 massifs with _stripDiacritics, RegExp split, and haversine) and all regions on every rebuild (including search typing and progress ticks).)*
- **Citat verbatim:**
```text
// app/lib/routes/settings_offline_regions_screen.dart:1477-1480, 1556-1571
    const estimatorService = _NoopMassifTrailDownloader();
    final estimator = MassifOfflinePackService(
      trailDownloadService: estimatorService,
    );
...
                itemBuilder: (context, index) {
                  final massif = filteredMassifs[index];
                  final estimate = estimator.estimateMassifPack(
                    massif: massif,
                    trails: trails,
                    regions: widget.regions,
                    alreadyDownloadedTrailIds: downloadedIds,
                    profile: widget.profile,
                  );
                  final isReady = estimator.isMassifReadyOffline(
                    massif: massif,
                    trails: trails,
                    downloadedTrailIds: downloadedIds,
                    regions: widget.regions,
                    profile: widget.profile,
                  );
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'estimateMassifPack' -- app/lib`
```text
app/lib/components/trail/page/trail_getting_there_card.dart:212:      massifEstimate = estimator.estimateMassifPack(
app/lib/routes/settings_offline_regions_screen.dart:1558:                  final estimate = estimator.estimateMassifPack(
app/lib/services/massif_offline_pack_service.dart:542:  MassifPackEstimate estimateMassifPack({
```
  - Verificare Faza 2: `git grep -n --untracked -w 'estimateMassifPack' -- app/lib web db plugins scripts -> 10 hits (production call sites: trail_getting_there_card.dart:212, settings_offline_regions_screen.dart:1558, massif_offline_pack_service.dart:785)`

#### MAP-05 — `CONFIRMED` (20-verify-05.md), severitate `medium`
- **Locație:** `app/lib/routes/settings_offline_regions_map_screen.dart:75-84`, `app/lib/routes/settings_offline_regions_map_screen.dart:170-177`
- **Notă verificator:** When the theme or map style reloads while viewing SettingsOfflineRegionsMapScreen, onStyleLoaded invokes _maybeDrawPolygon() which immediately exits on `if (_polygonAdded) return;`, silently dropping the region boundary polygon. *(Quote check: PASS (app/lib/routes/settings_offline_regions_map_screen.dart:75-83,172-176); Guards: Checked TrailCollectionMap._swapStyle (app/lib/components/base/trail_collection_map.dart:118-139): theme/style changes call controller.setStyle(json), which drops native runtime sources/layers and fires onStyleLoaded(style) again. Nothing in SettingsOfflineRegionsMapScreen resets _polygonAdded.)*
- **Citat verbatim:**
```text
// app/lib/routes/settings_offline_regions_map_screen.dart:75-84
  Future<void> _maybeDrawPolygon() async {
    if (_polygonAdded) return;
    final style = _style;
    if (style == null) return;

    final geometry = ref.read(regionGeometryProvider(widget.path)).value;
    if (geometry == null) return;

    _polygonAdded = true;

// app/lib/routes/settings_offline_regions_map_screen.dart:172-176
        onStyleLoaded: (style) {
          _style = style;
          _fitToBbox();
          _maybeDrawPolygon();
        },
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked '_polygonAdded' -- app/lib`
```text
app/lib/routes/settings_offline_regions_map_screen.dart:39:  bool _polygonAdded = false;
app/lib/routes/settings_offline_regions_map_screen.dart:76:    if (_polygonAdded) return;
app/lib/routes/settings_offline_regions_map_screen.dart:83:    _polygonAdded = true;
```
  - Verificare Faza 2: `git grep -n --untracked -w '_polygonAdded' -- app/lib web db plugins scripts -> 3 hits (lines 39, 76, 83 in settings_offline_regions_map_screen.dart)`

#### MAP-07 — `CONFIRMED` (20-verify-05.md), severitate `medium`
- **Locație:** `app/lib/routes/map_screen.dart:627`, `app/lib/routes/map_screen.dart:695-716`, `app/lib/routes/map_screen.dart:1029-1031`
- **Notă verificator:** Unrelated rebuilds (trail tap, 3D toggle, group/SOS updates) re-synthesize missing trail lookup entries and reconstruct up to 60 WidgetLayer markers, while build() directly mutates controller/sheet fields instead of using ref.listen. *(Quote check: PASS (app/lib/routes/map_screen.dart:627,695-716,1029-1030); Guards: Checked _kMaxUnclusteredMarkers = 60 cap in trail_markers.dart:17 and TrailCollectionMap unmounting when isNavHibernating is true (map_screen.dart:767). While the controller reset aligns with the unmount, mutating State fields directly in build() and running _markerLookupTrails (calling TrailSearchResult.mock().copyWith and scanning categories/subcategories) + building up to 60 ml.Marker widgets on every unrelated MapScreen rebuild is unguarded.)*
- **Citat verbatim:**
```text
// app/lib/routes/map_screen.dart:627, 695-716
    sheetMinSize = (shellBottom + 80) / MediaQuery.sizeOf(context).height;
...
    final unclusteredMarkers = buildUnclusteredTrailMarkers(
      features: features,
      trails: _markerLookupTrails(
        features: features,
        trails: trails,
        categories: allCategories,
        subcategories: allSubcategories,
      ),
      categories: allCategories,
      subcategories: allSubcategories,
      context: context,
      onTrailTap: _selectTrail,
    );

    final isNavHibernating = ref.watch(navScreenVisibleProvider);
    if (isNavHibernating && _controller != null) {
      _controller = null;
      _style = null;
      _initialSearchDone = false;
      _lastSearchedBounds = null;
      _lastSearchedZoom = null;
    }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'buildUnclusteredTrailMarkers' -- app/lib`
```text
app/lib/components/map/trail_markers.dart:25:List<ml.Marker> buildUnclusteredTrailMarkers({
app/lib/routes/map_screen.dart:695:    final unclusteredMarkers = buildUnclusteredTrailMarkers(
app/lib/routes/profile_trail_map_screen.dart:519:    final unclusteredMarkers = buildUnclusteredTrailMarkers(
```
  - Verificare Faza 2: `git grep -n --untracked -w 'buildUnclusteredTrailMarkers' -- app/lib web db plugins scripts -> 3 hits (trail_markers.dart:25, map_screen.dart:695, profile_trail_map_screen.dart:559)`

#### MAP-08 — `CONFIRMED` (20-verify-05.md), severitate `medium`
- **Locație:** `app/lib/services/tile_proxy_server.dart:169-177`, `app/lib/services/tile_proxy_server.dart:249-259`, `app/lib/services/tile_proxy_server.dart:534-567`, `app/lib/services/tile_proxy_server.dart:740-751`
- **Notă verificator:** Lack of archive/region cache invalidation can serve stale tiles after an in-place region update, existsSync runs synchronously on the UI isolate per tile, and catchError can throw an uncaught StateError if a client disconnects after headers are written. *(Quote check: PASS (app/lib/services/tile_proxy_server.dart:169-177,250-259,740-744); Guards: Checked _regionCacheTtl = Duration(seconds: 5) (tile_proxy_server.dart:70), which avoids per-tile ObjectBox queries, though resolveRegionForTile still iterates/allocates/sorts the cached region list per tile request. _ArchiveCache.forPath calls synchronous File(path).existsSync() per tile request and has no invalidation hook when an archive is updated at the same path (serving the stale open PmTilesArchive handle). _serve()'s catchError writes response.statusCode without checking if headers were already sent, and _downloadAndWriteThrough / _resolveDemTemplate instantiate un-timed-out HttpClient per request.)*
- **Citat verbatim:**
```text
// app/lib/services/tile_proxy_server.dart:169-177
    _server.listen(
      (request) {
        unawaited(
          _handle(request).catchError((Object _) {
            request.response.statusCode = HttpStatus.internalServerError;
            return request.response.close();
          }),
        );
      },

// app/lib/services/tile_proxy_server.dart:250-259, 740-744
      final region = resolveRegionForTile(
        _regions(),
        LngLatBounds(...),
        dem: kind == 'dem',
      );
...
  Future<PmTilesArchive?> forPath(String path) async {
    if (!File(path).existsSync()) {
      await _evict(path);
      return null;
    }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'resolveRegionForTile' -- app/lib`
```text
app/lib/services/tile_proxy_server.dart:250:      final region = resolveRegionForTile(
app/lib/services/tile_repository_manager.dart:102:RegionEntity? resolveRegionForTile(
```
  - Verificare Faza 2: `git grep -n --untracked -w 'resolveRegionForTile' -- app/lib web db plugins scripts -> 13 hits (production call only at tile_proxy_server.dart:250); git grep -n --untracked 'TileProxyServer' -- app/lib -> no cache-invalidation calls from TileRepositoryManager or TileRepositoryStatus`

#### MAP-09 — `CONFIRMED` (20-verify-05.md), severitate `medium`
- **Locație:** `app/lib/services/massif_offline_pack_service.dart:397`, `app/lib/services/massif_offline_pack_service.dart:417-418`, `app/lib/services/massif_offline_pack_service.dart:747-751`, `app/lib/services/massif_offline_pack_service.dart:910-914`, `app/lib/routes/settings_offline_regions_screen.dart:661-675`
- **Notă verificator:** Toggling offlineIncludeHighlights in Settings persists the preference and alters the displayed MB estimate by 24 KB/trail, but downloadHighlights is never wired in production so no highlights are ever downloaded. *(Quote check: PASS (app/lib/services/massif_offline_pack_service.dart:417-418,910-914, app/lib/routes/settings_offline_regions_screen.dart:661-675); Guards: Checked all MassifOfflinePackService instantiations (settings_offline_regions_screen.dart:1414,1478, trail_getting_there_card.dart:103,209, massif_offline_pack_service.dart:1092) and _estimateTrailBytes (massif_offline_pack_service.dart:440-442). None pass downloadHighlights.)*
- **Citat verbatim:**
```text
// app/lib/services/massif_offline_pack_service.dart:417-418, 910-914
  final Future<void> Function(List<Trail> trails, {CancelToken? cancelToken})?
  downloadHighlights;
...
        if (effectiveProfile.includeHighlights &&
            downloadHighlights != null &&
            !sharedToken.isCancelled) {
          await downloadHighlights!(missingTrails, cancelToken: sharedToken);
        }

// app/lib/routes/settings_offline_regions_screen.dart:661-675
            SwitchListTile.adaptive(
              key: const ValueKey('offline-profile-include-highlights'),
              ...
              value: _outdoorPrefs.offlineIncludeHighlights,
              onChanged: (v) => _updateOutdoorPrefs(
                (p) => p.copyWith(offlineIncludeHighlights: v),
              ),
            ),
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'downloadHighlights' -- app/lib app/test`
```text
app/lib/services/massif_offline_pack_service.dart:397:    this.downloadHighlights,
app/lib/services/massif_offline_pack_service.dart:418:  downloadHighlights;
app/lib/services/massif_offline_pack_service.dart:748:          downloadHighlights != null &&
app/lib/services/massif_offline_pack_service.dart:750:        await downloadHighlights!(changedTrails, cancelToken: sharedToken);
app/lib/services/massif_offline_pack_service.dart:911:            downloadHighlights != null &&
app/lib/services/mass
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'downloadHighlights' -- app/lib app/test -> 6 hits, all inside massif_offline_pack_service.dart (0 callers in production or tests); offlineIncludeHighlights is toggled in settings_offline_regions_screen.dart and persisted in SmartOutdoorPrefsStore`

#### MAP-11 — `CONFIRMED` (20-verify-05.md), severitate `medium`
- **Locație:** `app/lib/provider/map_style_json_provider.dart:147-156`, `app/lib/util/map/terrain_3d.dart:11`, `app/lib/util/map/terrain_3d.dart:62-90`
- **Notă verificator:** Outer `if (kTerrain3dSupported)` guard in mapStyleJson makes withTerrain flag-dead in production and prevents the DI-13 2.5D hillshade-exaggeration fallback from applying when 3D mode is enabled. *(Quote check: PASS (app/lib/provider/map_style_json_provider.dart:147-156, app/lib/util/map/terrain_3d.dart:11,62-89); Guards: Checked Known Decision DI-13 (docs/superpowers/plans/2026-11-24-wave-i/00-contracts-and-decisions.md:35) and tests (terrain_3d_test.dart:70-89, trail_flyover_controller_test.dart:87-121). DI-13 intentionally sets kTerrain3dSupported = false while explicitly specifying `hillshade-exaggeration: 0.8` 2.5D fallback when kTerrain3dSupported == false. Yet map_style_json_provider.dart:147 wraps withTerrain(..., terrainSupported: kTerrain3dSupported) in `if (kTerrain3dSupported)`, making withTerrain unreachable in production even for its DI-13 fallback branch.)*
- **Citat verbatim:**
```text
// app/lib/provider/map_style_json_provider.dart:147-156
  if (kTerrain3dSupported) {
    final is3d = ref.watch(map3dProvider);
    if (is3d) {
      styleJson = withTerrain(
        styleJson,
        on: true,
        terrainSupported: kTerrain3dSupported,
      );
    }
  }

// app/lib/util/map/terrain_3d.dart:11, 62-89
const bool kTerrain3dSupported = false;
...
String withTerrain(
  String styleJson, {
  required bool on,
  required bool terrainSupported,
}) {
  if (!on) return styleJson;
  final doc = jsonDecode(styleJson) as Map<String, dynamic>;
  if (terrainSupported) {
    ...
  } else {
    ...
        paint['hillshade-exaggeration'] = 0.8;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'withTerrain' -- app/lib app/test`
```text
app/lib/provider/map_style_json_provider.dart:150:      styleJson = withTerrain(
app/lib/util/map/terrain_3d.dart:62:String withTerrain(
app/test/util/map/terrain_3d_test.dart:48:  group('withTerrain', () {
app/test/util/map/terrain_3d_test.dart:51:        withTerrain(sampleStyle, on: false, terrainSupported: true),
app/test/util/map/terrain_3d_test.dart:55:        withTerrain(sampleStyle, on: false, terrainSupported: false),
app/test/util/map/terrain_3d_test.dart:61:      final result = withTer
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'withTerrain' -- app/lib app/test -> 8 hits (only production call is map_style_json_provider.dart:150 inside `if (kTerrain3dSupported)`)`

#### MAP-14 — `CONFIRMED` (20-verify-05.md), severitate `medium`
- **Locație:** `app/lib/routes/settings_offline_regions_screen.dart:1329-1453`, `app/lib/components/trail/page/trail_getting_there_card.dart:82-139`, `app/lib/components/trail/page/trail_getting_there_card.dart:209-224`, `app/lib/components/trail/page/trail_getting_there_card.dart:471-483`
- **Notă verificator:** Duplicated _Noop*TrailDownloader stub and massif download orchestration across the two screens caused profile drift: TrailGettingThereCard estimates size and ready status with the hardcoded default profile while downloading with the user's saved SmartOutdoorPrefs profile. *(Quote check: PASS (app/lib/routes/settings_offline_regions_screen.dart:1329-1340, app/lib/components/trail/page/trail_getting_there_card.dart:209-223); Guards: Checked TrailGettingThereCard (lines 103-114, 209-223) vs _MassifPacksSection (settings_offline_regions_screen.dart:1414-1436, 1477-1480, 1558-1571). TrailGettingThereCard omits `profile:` in estimateMassifPack/isMassifReadyOffline (defaulting to const OfflineDownloadProfile()), while downloadMassifPack loads SmartOutdoorPrefs asynchronously via _resolveProfile(null).)*
- **Citat verbatim:**
```text
// app/lib/routes/settings_offline_regions_screen.dart:1329-1340
class _NoopMassifTrailDownloader implements TrailDownloadService {
  const _NoopMassifTrailDownloader();

  @override
  Future<void> downloadTrail( ... ) async {}
}

// app/lib/components/trail/page/trail_getting_there_card.dart:209-223, 471-474
      final estimator = MassifOfflinePackService(
        trailDownloadService: _NoopTrailDownloader.instance,
      );
      massifEstimate = estimator.estimateMassifPack(
        massif: massif,
        trails: knownTrails,
        regions: regions,
        alreadyDownloadedTrailIds: downloadedIds,
      );
      massifReady = estimator.isMassifReadyOffline(
        massif: massif,
        trails: knownTrails,
        downloadedTrailIds: downloadedIds,
        regions: regions,
      );
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'implements TrailDownloadService' -- app/lib`
```text
app/lib/components/trail/page/trail_getting_there_card.dart:471:class _NoopTrailDownloader implements TrailDownloadService {
app/lib/routes/settings_offline_regions_screen.dart:1329:class _NoopMassifTrailDownloader implements TrailDownloadService {
```
  - Verificare Faza 2: `git grep -n --untracked 'implements TrailDownloadService' -- app/lib web db plugins scripts -> 2 production stubs (trail_getting_there_card.dart:471, settings_offline_regions_screen.dart:1329) plus 3 test fakes`

#### MAP-15 — `CONFIRMED` (20-verify-05.md), severitate `medium`
- **Locație:** `app/lib/routes/settings_offline_regions_screen.dart:1316-1327`, `app/lib/services/massif_offline_pack_service.dart:68-78`, `app/lib/components/map/train_access_sheet.dart:12-72`
- **Notă verificator:** Romanian diacritic stripping is duplicated across 7 files in app/lib despite rescue_coordinates.dart already defining stripRomanianDiacritics. *(Quote check: PASS (app/lib/routes/settings_offline_regions_screen.dart:1316-1327, app/lib/services/massif_offline_pack_service.dart:68-78); Guards: Checked rescue_coordinates.dart:77-96 (which also strips em/en dashes and non-ASCII) and train_access_sheet.dart:12-75 (which preserves case and strips other European accents); shared helper must retain those site-specific extras where needed.)*
- **Citat verbatim:**
```text
// app/lib/routes/settings_offline_regions_screen.dart:1316-1327
String _normalizeMassifSearch(String input) {
  return input
      .trim()
      .toLowerCase()
      .replaceAll('ă', 'a')
      .replaceAll('â', 'a')
      .replaceAll('î', 'i')
      .replaceAll('ș', 's')
      .replaceAll('ş', 's')
      .replaceAll('ț', 't')
      .replaceAll('ţ', 't');
}

// app/lib/services/massif_offline_pack_service.dart:68-78
String _stripDiacritics(String input) {
  return input
      .toLowerCase()
      .replaceAll('ă', 'a')
      ...
      .replaceAll('ţ', 't');
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'replaceAll.*ă' -- app/lib`
```text
app/lib/routes/multi_day_planner_screen.dart:116:        .replaceAll('ă', 'a')
app/lib/routes/settings_offline_regions_screen.dart:1320:      .replaceAll('ă', 'a')
app/lib/services/massif_offline_pack_service.dart:71:      .replaceAll('ă', 'a')
app/lib/util/emergency/rescue_coordinates.dart:79:      .replaceAll('ă', 'a')
app/lib/util/gpx/watch_gpx_exporter.dart:36:        .replaceAll('ă', 'a')
app/lib/util/route/trip_assistant_scorer.dart:674:        .replaceAll('ă', 'a')
```
  - Verificare Faza 2: `git grep -n --untracked 'replaceAll.*ă' -- app/lib web db plugins scripts -> 6 hits (multi_day_planner_screen.dart:116, settings_offline_regions_screen.dart:1320, massif_offline_pack_service.dart:71, rescue_coordinates.dart:79, watch_gpx_exporter.dart:36, trip_assistant_scorer.dart:674) plus _diacriticMap in train_access_sheet.dart:12-72 (7 total)`

#### MAP-18 — `CONFIRMED` (20-verify-06.md), severitate `medium`
- **Locație:** `app/lib/routes/map_screen.dart:106-1805`, `app/lib/routes/map_screen.dart:606-1538`
- **Notă verificator:** map_screen.dart is 1851 lines with a 932-line build() method (607-1538) mixing camera/GPS seed, model mappers, sheet state, and overlays; matches medium god-file severity. *(Quote check: PASS (app/lib/routes/map_screen.dart:106-107, 606-607, 1538, 1805); Guards: Inspected app/lib/routes/map_screen.dart (106-1851); no §3 known decision exempts map_screen.dart.)*
- **Citat verbatim:**
```text
// app/lib/routes/map_screen.dart:106-107, 606-607
class _MapScreenState extends ConsumerState<MapScreen>
    with TickerProviderStateMixin {
...
  @override
  Widget build(BuildContext context) { // lines 607-1538 (932 lines)
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/routes/map_screen.dart`
```text
1851 app/lib/routes/map_screen.dart
```
  - Verificare Faza 2: `wc -l app/lib/routes/map_screen.dart -> 1851 app/lib/routes/map_screen.dart`

#### MAP-19 — `CONFIRMED` (20-verify-06.md), severitate `medium`
- **Locație:** `app/lib/routes/settings_offline_regions_screen.dart:52-1314`, `app/lib/routes/settings_offline_regions_screen.dart:1316-1712`
- **Notă verificator:** settings_offline_regions_screen.dart is a 1712-line god file embedding _MassifPacksSection and region tile/disk-usage UI; matches medium severity. *(Quote check: PASS (app/lib/routes/settings_offline_regions_screen.dart:52, 1345-1712); Guards: Inspected app/lib/routes/settings_offline_regions_screen.dart (52-1712); _MassifPacksSection itself is 368 lines (1345-1712) and the bottom massif helper block starts at 1316 (397 lines). No §3 exemption applies.)*
- **Citat verbatim:**
```text
// app/lib/routes/settings_offline_regions_screen.dart:52, 1345
class SettingsOfflineRegionsScreen extends ConsumerStatefulWidget {
...
class _MassifPacksSection extends ConsumerStatefulWidget { // lines 1345-1712
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/routes/settings_offline_regions_screen.dart`
```text
1712 app/lib/routes/settings_offline_regions_screen.dart
```
  - Verificare Faza 2: `wc -l app/lib/routes/settings_offline_regions_screen.dart -> 1712 app/lib/routes/settings_offline_regions_screen.dart`

#### MAP-21 — `CONFIRMED` (20-verify-06.md), severitate `medium`
- **Locație:** `app/lib/util/map/trail_flyover_controller.dart:227-256`
- **Notă verificator:** _smoothedBearingAt linearly scans _vertices from index 0 on every 60fps flyover animation tick on full-resolution GPX tracks; matches medium severity. *(Quote check: PASS (app/lib/util/map/trail_flyover_controller.dart:227-241); Guards: Checked _buildArcTable (trail_flyover_controller.dart:116-161) and trail_detail_map_screen.dart:123-133; buildRawTrackPoints(gpx) passes un-downsampled points into _vertices, and _onTick invokes frameAtProgress -> _smoothedBearingAt on every animation frame while _interpolatePosition already uses binary search.)*
- **Citat verbatim:**
```text
// app/lib/util/map/trail_flyover_controller.dart:227-245
  double _smoothedBearingAt(double centerDistM) {
    if (_vertices.length < 2 || totalDistanceM <= 0) return 0.0;
    final winStart = math.max(0.0, centerDistM - bearingSmoothingHalfWindowM);
    final winEnd = math.min(
      totalDistanceM,
      centerDistM + bearingSmoothingHalfWindowM,
    );

    var sumCos = 0.0;
    var sumSin = 0.0;
    for (var i = 0; i < _vertices.length - 1; i++) {
      final segStart = _vertices[i].cumDistM;
      final segEnd = _vertices[i + 1].cumDistM;
      if (segEnd <= winStart) continue;
      if (segStart >= winEnd) break;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'TrailFlyoverController' -- app/lib`
```text
app/lib/routes/trail_detail_map_screen.dart:62:  TrailFlyoverController? _flyoverController;
app/lib/routes/trail_detail_map_screen.dart:131:    final controller = TrailFlyoverController(
app/lib/util/map/trail_flyover_controller.dart:83:class TrailFlyoverController {
app/lib/util/map/trail_flyover_controller.dart:84:  TrailFlyoverController({
```
  - Verificare Faza 2: `git grep -n --untracked -w 'TrailFlyoverController' -- app/lib -> trail_detail_map_screen.dart:62,131 and trail_flyover_controller.dart:83,84`

#### MAP-22 — `CONFIRMED` (20-verify-06.md), severitate `medium`
- **Locație:** `app/lib/services/massif_offline_pack_service.dart:449-465`, `app/lib/services/trail_download_service.dart:147-152`, `app/lib/services/trail_download_service.dart:202-218`
- **Notă verificator:** Stripping photos in _prepareTrailsForProfile causes TrailEntity.fromModel + box.put(entity) to overwrite persisted WaypointEntity.photos and WaypointEntity.localPhotos in ObjectBox when includePhotos is false; matches medium severity. *(Quote check: PASS (app/lib/services/massif_offline_pack_service.dart:449-464; app/lib/services/trail_download_service.dart:147-152); Guards: Checked TrailEntity.fromModel (trail_entity.dart:267-334), WaypointEntity.fromModel (waypoint_entity.dart:60-81), and TrailDownloadService.downloadTrail transaction (trail_download_service.dart:187-218). While trail.localPhotos is carried forward on line 215, waypoint photos and waypointEntity.localPhotos are not carried forward and WaypointEntity has @Unique(onConflict: replace) on id, so box.put(entity) overwrites existing waypoint photos with [] when _prepareTrailsForProfile strips photos.)*
- **Citat verbatim:**
```text
// app/lib/services/massif_offline_pack_service.dart:449-464
  static List<Trail> _prepareTrailsForProfile(
    List<Trail> trails,
    OfflineDownloadProfile profile,
  ) {
    if (profile.includePhotos) return trails;
    return [
      for (final trail in trails)
        trail.copyWith(
          photos: const <String>[],
          expand: trail.expand?.copyWith(
            waypointsViaTrail: trail.expand?.waypointsViaTrail
                ?.map((w) => w.copyWith(photos: const <String>[]))
                .toList(growable: false),
          ),
        ),
    ];
  }

// app/lib/services/trail_download_service.dart:147-152
    final entity = TrailEntity.fromModel(trail, store: _store);
    entity.photos = localPaths;
    for (final waypointEntity in entity.waypoints) {
      final paths = waypointLocalPhotos[waypointEntity.id];
      if (paths != null) waypointEntity.localPhotos = paths;
    }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_prepareTrailsForProfile' -- app/lib`
```text
app/lib/services/massif_offline_pack_service.dart:449:  static List<Trail> _prepareTrailsForProfile(
app/lib/services/massif_offline_pack_service.dart:724:      final preparedTrails = _prepareTrailsForProfile(
app/lib/services/massif_offline_pack_service.dart:878:    final preparedTrails = _prepareTrailsForProfile(
```
  - Verificare Faza 2: `git grep -n --untracked -w '_prepareTrailsForProfile' -- app/lib -> massif_offline_pack_service.dart:449,724,878`

#### MAP-24 — `CONFIRMED` (20-verify-06.md), severitate `medium`
- **Locație:** `app/lib/routes/map_screen.dart:423-456`, `app/lib/routes/profile_trail_map_screen.dart:231-241`
- **Notă verificator:** Both trailPolylineProvider(trailId).future.then(...) calls leave network/API rejections unhandled, causing uncaught async errors when tapping a trail on an offline or flaky connection; matches medium severity. *(Quote check: PASS (app/lib/routes/map_screen.dart:439-456; app/lib/routes/profile_trail_map_screen.dart:231-241); Guards: Checked app/lib/provider/trail/trail_polyline_provider.dart:10-21; trailPolyline executes await api.get('/trail/$trailId') with no try/catch, so network errors reject the future. Unlike trailProvider(trailId).future.then(..., onError: ...) at map_screen.dart:424-436, both trailPolylineProvider(trailId).future.then(...) chains lack onError/catchError.)*
- **Citat verbatim:**
```text
// app/lib/routes/map_screen.dart:439-456
    ref.read(trailPolylineProvider(trailId).future).then((polyline) {
      if (!mounted || _selectingTrailId != trailId) return;
      if (polyline != null) {
        final media = MediaQuery.paddingOf(context);
        _controller?.fitBoundsKeepingRotation(...);
      }
      setState(() => _selectedPolyline = polyline);
      _syncSelectedLine();
    });

// app/lib/routes/profile_trail_map_screen.dart:231-241
    ref.read(trailPolylineProvider(trailId).future).then((polyline) {
      if (!mounted || _selectedTrail?.id != trailId) return;
      if (polyline != null) {
        _controller?.fitBoundsKeepingRotation(...);
      }
      setState(() => _selectedPolyline = polyline);
    });
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'trailPolylineProvider(' -- app/lib`
```text
app/lib/routes/map_screen.dart:439:    ref.read(trailPolylineProvider(trailId).future).then((polyline) {
app/lib/routes/profile_trail_map_screen.dart:231:    ref.read(trailPolylineProvider(trailId).future).then((polyline) {
```
  - Verificare Faza 2: `git grep -n --untracked 'trailPolylineProvider(' -- app/lib -> map_screen.dart:439 and profile_trail_map_screen.dart:231`

#### NAV-01 — `CONFIRMED` (20-verify-06.md), severitate `medium`
- **Locație:** `app/lib/routes/navigation_screen.dart:733-734`, `app/lib/routes/navigation_screen.dart:875-880`, `app/lib/routes/navigation_screen.dart:989-990`, `app/lib/routes/navigation_screen.dart:2144-2156`, `app/lib/services/navigation/nav_track_progress_controller.dart:1098-1137`
- **Notă verificator:** Registering all three listeners on both liveTrackMeters and etaListenable runs lock-screen provider reads/updates and voice/climb ticks twice per GPS fix; calibrated to medium under §6 since it is 2x bounded per-fix waste rather than O(n) track-length scaling or wrong safety behavior. *(Quote check: PASS (app/lib/routes/navigation_screen.dart:733-734, 874-880, 989-990, 2149-2156; app/lib/services/navigation/nav_track_progress_controller.dart:1098-1137); Guards: Checked nav_track_progress_controller.dart:956-958, 1098-1137 and navigation_screen.dart:1399-1456, 2144-2204, 2425-2443, 5618-5651. Every applyNavMatchDetail calls _publishAlong (firing liveTrackMeters) and sets _etaNotifier.value (firing etaListenable), invoking _syncSwitchedManeuverIndex, _lockScreenSyncListener, and _onProgressVoiceTick twice per GPS fix. Work is bounded by maneuver count rather than O(n) track length and voice/climb checks deduplicate state, so severity is medium rather than high.)*
- **Citat verbatim:**
```text
// app/lib/routes/navigation_screen.dart:733-734
    _trackProgress.liveTrackMeters.addListener(_syncSwitchedManeuverIndex);
    _trackProgress.etaListenable.addListener(_syncSwitchedManeuverIndex);
// app/lib/routes/navigation_screen.dart:874-880
    _lockScreenSyncListener = _syncLockScreenSnapshot;
    _trackProgress.etaListenable.addListener(_lockScreenSyncListener!);
    _trackProgress.liveTrackMeters.addListener(_lockScreenSyncListener!);
    _trackProgress.offTrailListenable.addListener(_lockScreenSyncListener!);
    _trackProgress.solarForecastListenable.addListener(
      _lockScreenSyncListener!,
    );
// app/lib/routes/navigation_screen.dart:989-990
    _trackProgress.liveTrackMeters.addListener(_onProgressVoiceTick);
    _trackProgress.etaListenable.addListener(_onProgressVoiceTick);
// app/lib/routes/navigation_screen.dart:2149-2156
    final trail = ref.read(trailProvider(_activeTrailId)).value;
    final markedManeuvers = applyTrailMarkingToManeuvers(
      _activeResponse.maneuvers,
      l10n,
      trail,
    );
    final navState = ref.read(_navProviderInstance);
    final eta = _trackProgress.etaListenable.value;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w _syncLockScreenSnapshot -- app/lib/routes/navigation_screen.dart`
```text
app/lib/routes/navigation_screen.dart:874:    _lockScreenSyncListener = _syncLockScreenSnapshot;
app/lib/routes/navigation_screen.dart:1742:    _syncLockScreenSnapshot();
app/lib/routes/navigation_screen.dart:1804:        _syncLockScreenSnapshot();
app/lib/routes/navigation_screen.dart:1842:        _syncLockScreenSnapshot();
app/lib/routes/navigation_screen.dart:1996:    _syncLockScreenSnapshot();
app/lib/routes/navigation_screen.dart:2144:  void _syncLockScreenSnapshot() {
app/lib/routes/naviga
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w '_syncLockScreenSnapshot' -- app/lib/routes/navigation_screen.dart -> lines 874,1742,1804,1842,1996,2144,2400,2442,4778`

#### NAV-04 — `CONFIRMED` (20-verify-07.md), severitate `medium`
- **Locație:** `app/lib/routes/navigation_screen.dart:1131-1190`, `app/lib/util/navigation/nav_fix_pipeline.dart:299-302`, `app/lib/provider/navigation_stats_provider.dart:333-336`, `app/lib/provider/navigation_stats_provider.dart:385-402`
- **Notă verificator:** Both defects exist: _fixPipeline.onPosition reads baroAltitudeM before onTerrainElevation anchors DEM (leaving result.filtered.altitudeM unanchored on fix #1, though usableAlt re-reads baroAltitudeM at line 1180), and _baro.hasBaroSamples stays true permanently after any baro sample, so >10s baro dropouts skip WeightedGpsAltitudeFilter and feed raw GPS altitude into gain/loss. Re-graded high -> medium because downstream consumers use post-anchor usableAlt and EWMA skip triggers only after a >10s barometer dropout. *(Quote check: PASS (app/lib/routes/navigation_screen.dart:1131,1168-1174,1180,1189; app/lib/provider/navigation_stats_provider.dart:333,385-392); Guards: navigation_screen.dart:1180-1244 re-reads baroAltitudeM into usableAlt after onTerrainElevation and passes usableAlt to _navNotifier and _liveSync; navigation_stats_provider.dart:385-417 uses raw altitudeM when _baro.hasBaro(at) is false and useGpsEwma is false; baro_altitude_filter.dart:58-64 keeps _relM non-null forever once any baro sample arrives)*
- **Citat verbatim:**
```text
// app/lib/routes/navigation_screen.dart:1131, 1168-1189
      final result = _fixPipeline.onPosition(pos);
...
        final demEle = _demGrid.sampleElevation(pos.latitude, pos.longitude);
        if (demEle != null) {
          _statsNotifier.onTerrainElevation(demEle, accuracyM: pos.accuracy, at: f.time);
        }
...
      final baroAlt = _statsNotifier.baroAltitudeM;
...
      final usableAlt = baroAlt ?? f.altitudeM ?? result.raw.altitudeM;
// app/lib/provider/navigation_stats_provider.dart:333, 385-392
    useGpsEwma: !_baro.hasBaroSamples,
...
    if (_baro.hasBaro(at)) {
      _lastAltitude = null;
    } else if (altitudeM != null && altitudeM.isFinite) {
      double? effectiveAlt = altitudeM;
      if (useGpsEwma) {
        final smoothed = _gpsAltFilter.push(
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w hasBaroSamples -- app/lib`
```text
app/lib/provider/navigation_stats_provider.dart:192:  /// on [onFilteredFix] when [_baro.hasBaroSamples] is false.
app/lib/provider/navigation_stats_provider.dart:333:    useGpsEwma: !_baro.hasBaroSamples,
app/lib/util/navigation/baro_altitude_filter.dart:58:  bool get hasBaroSamples => _relM != null;
app/lib/util/navigation/weighted_gps_altitude_filter.dart:37:/// (`BaroAltitudeFilter.hasBaroSamples == false`) or as a secondary reference.
```
  - Verificare Faza 2: `git grep -n --untracked -w hasBaroSamples -- app/lib -> 4 matches (navigation_stats_provider.dart:192,333; baro_altitude_filter.dart:58; weighted_gps_altitude_filter.dart:37)`

#### NAV-05 — `CONFIRMED` (20-verify-07.md), severitate `medium`
- **Locație:** `app/lib/util/navigation/backtrack_route.dart:68-96`, `app/lib/services/navigation/nav_track_progress_controller.dart:1429-1453`, `app/lib/services/navigation/nav_track_progress_controller.dart:1485-1496`, `app/lib/services/navigation/nav_track_progress_controller.dart:1635`
- **Notă verificator:** computeBacktrackRoute allocates a filtered copy of the entire breadcrumb O(B) before walking backward up to maxBackM (1 km), and _crossTrackToTrailM linear-scans all _navTrackPoints segments O(n) per hop O(k*n) on the UI isolate. Triggered on off-trail entry, sheet open, and reroutes (every 10s/20m, or every GPS fix while _offTrailNotifier.value == null). Re-graded high -> medium as it runs only while off-trail (normally gated by _rerouteGate). Note: the proposed fix using matchDetailed is unsafe because matchDetailed mutates matcher state. *(Quote check: PASS (app/lib/util/navigation/backtrack_route.dart:68-96; app/lib/services/navigation/nav_track_progress_controller.dart:1434-1436, 6 lines above cited 1440-1450); Guards: nav_track_progress_controller.dart:329-332 (_rerouteGate 20m/10s), 1157-1164 (recompute runs every GPS fix if _offTrailNotifier.value == null), track_position_matcher.dart:193-291 (matchDetailed mutates HMM/hysteresis state so a stateless query like _globalNearest/projectAlongTrack must be used instead))*
- **Citat verbatim:**
```text
// app/lib/util/navigation/backtrack_route.dart:68-95
  final valid = <Wpt>[
    for (final w in breadcrumb)
      if (w.lat != null && w.lon != null && w.lat!.isFinite && w.lon!.isFinite) w,
  ];
  if (valid.length < 2) return null;
  for (var i = valid.length - 2; i >= 0; i--) {
    ...
    if (cumDistM > maxBackM) return null;
    final ct = crossTrackM(curr.lat, curr.lon);
    if (ct.isFinite && ct <= onTrailM) { rejoinIdx = i; break; }
  }
// app/lib/services/navigation/nav_track_progress_controller.dart:1440-1450
    for (var i = 0; i < _navTrackPoints.length - 1; i++) {
      final a = _navTrackPoints[i];
      final b = _navTrackPoints[i + 1];
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w _refreshBacktrackCandidate -- app/lib`
```text
app/lib/services/navigation/nav_track_progress_controller.dart:1218:        _refreshBacktrackCandidate();
app/lib/services/navigation/nav_track_progress_controller.dart:1485:  void _refreshBacktrackCandidate() {
app/lib/services/navigation/nav_track_progress_controller.dart:1635:    _refreshBacktrackCandidate();
app/lib/services/navigation/nav_track_progress_controller.dart:1734:      _refreshBacktrackCandidate();
```
  - Verificare Faza 2: `git grep -n --untracked -w _refreshBacktrackCandidate -- app/lib -> 4 matches (nav_track_progress_controller.dart:1218,1485,1635,1734)`

#### NAV-07 — `CONFIRMED` (20-verify-07.md), severitate `medium`
- **Locație:** `app/lib/routes/navigation_screen.dart:4038-4061`
- **Notă verificator:** _openPeakFinderSheet synchronously executes _peakFinder.computePanorama (720-ray DEM raymarch + peak LOS occlusion checks) on the UI isolate on initial open even though computePanoramaInBackground is used for recomputes right below. *(Quote check: PASS (app/lib/routes/navigation_screen.dart:4038-4046,4054-4061); Guards: app/lib/util/navigation/peak_finder_engine.dart:40-185 (720 azimuth bins up to 35 km plus peak line-of-sight loops); computePanoramaInBackground uses Isolate.run)*
- **Citat verbatim:**
```text
// app/lib/routes/navigation_screen.dart:4038-4046
    final panorama = ValueNotifier<HorizonPanorama>(
      _peakFinder.computePanorama(
        _demGrid, center.lat, center.lon,
        _statsNotifier.baroAltitudeM, localeCode: _localeCode,
      ),
    );
// app/lib/routes/navigation_screen.dart:4054-4061
      final at = observer();
      final next = await _peakFinder.computePanoramaInBackground(
        _demGrid.terrainSnapshotAround(at.lat, at.lon),
        at.lat, at.lon, _statsNotifier.baroAltitudeM, localeCode: _localeCode,
      );
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w computePanorama -- app/lib`
```text
app/lib/routes/navigation_screen.dart:4039:      _peakFinder.computePanorama(
app/lib/util/navigation/peak_finder_engine.dart:345:  HorizonPanorama computePanorama(
app/lib/util/navigation/peak_finder_engine.dart:364:  /// Same as [computePanorama], off the UI isolate, on a terrain snapshot.
```
  - Verificare Faza 2: `git grep -n --untracked -w computePanorama -- app/lib -> 3 matches (navigation_screen.dart:4039; peak_finder_engine.dart:345,364)`

#### NAV-08 — `CONFIRMED` (20-verify-07.md), severitate `medium`
- **Locație:** `app/lib/routes/navigation_screen.dart:987-988`, `app/lib/routes/navigation_screen.dart:1385-1397`, `app/lib/routes/navigation_screen.dart:5513-5534`
- **Notă verificator:** _loadOutdoorPrefs lacks an epoch guard against early toggles, _toggleVoiceCoach fires unawaited _outdoorPrefsStore.save(next) sharing the single .tmp file without reloading from disk or invalidating smartOutdoorPrefsProvider, and _toggleScreenTimeoutMode saves local _outdoorPrefs without reloading disk state first. *(Quote check: PASS (app/lib/routes/navigation_screen.dart:987-988,1385-1391,5523-5531); Guards: app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301 (writes to fixed smart_outdoor_prefs.json.tmp with no write lock); settings_notifications_screen.dart:53-79 and settings_tab.dart:35-47 serialize via _writeChain + store.load() + ref.invalidate(smartOutdoorPrefsProvider), whereas navigation_screen.dart does not)*
- **Citat verbatim:**
```text
// app/lib/routes/navigation_screen.dart:987-988
    _initSmartOutdoorFeatures();
    unawaited(_loadOutdoorPrefs());
// app/lib/routes/navigation_screen.dart:1385-1391
  Future<void> _toggleVoiceCoach() async {
    final nextEnabled = !_outdoorPrefs.voiceCoachEnabled;
    final next = _outdoorPrefs.copyWith(voiceCoachEnabled: nextEnabled);
    _outdoorPrefs = next;
    _voiceCoachEnabledNotifier.value = nextEnabled;
    unawaited(_outdoorPrefsStore.save(next));
// app/lib/routes/navigation_screen.dart:5523-5531
      final nextPrefs = _outdoorPrefs.copyWith(screenTimeoutMode: nextMode);
      _outdoorPrefs = nextPrefs;
      _screenTimeoutModeNotifier.value = nextMode;
      unawaited(_turnWakeController.setMode(nextMode));
      _evaluateTurnWake();
      await _outdoorPrefsStore.save(nextPrefs);
      if (mounted) {
        ref.invalidate(smartOutdoorPrefsProvider);
      }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w smartOutdoorPrefsProvider -- app/lib`
```text
app/lib/components/route_planner/settings_tab.dart:62:final smartOutdoorPrefsProvider =
app/lib/components/route_planner/settings_tab.dart:68:/// [smartOutdoorPrefsProvider].
app/lib/components/route_planner/settings_tab.dart:72:      ref.watch(smartOutdoorPrefsProvider.select((p) => p.fitnessPaceLevel));
app/lib/components/route_planner/settings_tab.dart:75:      ref.read(smartOutdoorPrefsProvider.notifier).setFitnessPaceLevel(level);
app/lib/components/route_planner/settings_tab.dart:84:  (ref
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w smartOutdoorPrefsProvider -- app/lib -> 14 matches across settings_tab.dart, navigation_screen.dart, and settings_notifications_screen.dart`

#### NAV-11 — `CONFIRMED` (20-verify-07.md), severitate `medium`
- **Locație:** `app/lib/util/navigation/cooperative_gps_fusion.dart:282-286`, `web/src/lib/navigation/cooperative_gps_fusion.ts:10-12`
- **Notă verificator:** Verified parameter drift between the Dart and TypeScript CooperativeGpsFusion ports (30s vs 12s peer freshness window with no documentation of intentional divergence), and GroupConsensusGuard exists only in Dart. *(Quote check: PASS (app/lib/util/navigation/cooperative_gps_fusion.dart:282-286; web/src/lib/navigation/cooperative_gps_fusion.ts:10-12); Guards: app/test/util/navigation/cooperative_gps_fusion_test.dart:344 tests 30s; web/src/lib/navigation/smart_gps_engine.test.ts:64 tests 12s; git grep -i consensus -- web/src/lib/navigation -> 0 matches)*
- **Citat verbatim:**
```text
// app/lib/util/navigation/cooperative_gps_fusion.dart:282-286
  static const int maxOwnFixAgeMs = 6000;
  static const int maxPeerAgeMs = 30000;
  static const double minProximityGateMeters = 35.0;
  static const double maxPeerAccuracyMeters = 60.0;
  static const double tetherLastKnownMaxDistM = 45.0;
// web/src/lib/navigation/cooperative_gps_fusion.ts:10-12
const MAX_PEER_AGE_MS = 12_000;
const MAX_PEER_ACCURACY_M = 60;
const GROUP_FORMATION_VARIANCE_M2 = 64; // 8m natural trail spacing variance
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'MAX_PEER_AGE_MS\|maxPeerAgeMs' -- app/lib/util/navigation web/src/lib/navigation`
```text
app/lib/util/navigation/cooperative_gps_fusion.dart:283:  static const int maxPeerAgeMs = 30000;
app/lib/util/navigation/cooperative_gps_fusion.dart:290:  /// [maxPeerAgeMs] and at most 5 s in the future (clock skew).
app/lib/util/navigation/cooperative_gps_fusion.dart:300:    return ageMs <= maxPeerAgeMs && ageMs >= -5000;
web/src/lib/navigation/cooperative_gps_fusion.ts:10:const MAX_PEER_AGE_MS = 12_000;
web/src/lib/navigation/cooperative_gps_fusion.ts:46:		if (nowMs - peer.updatedAtMs > MAX_P
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -e 'MAX_PEER_AGE_MS' -e 'maxPeerAgeMs' -- app/lib/util/navigation web/src/lib/navigation -> 7 matches (Dart 30000 at line 283, TS 12_000 at line 10)`

#### OPS-04 — `CONFIRMED` (20-verify-08.md), severitate `medium`
- **Locație:** `app/pubspec.yaml:95-100`
- **Notă verificator:** Bundling app/assets/images/carpathians/ adds ~2.18 MB of dead JPEG assets to every mobile app build with zero production references. *(Quote check: PASS (app/pubspec.yaml:95-99); Guards: Checked nearby_trail_row_test.dart:60-78, which explicitly asserts bundled 'carpathians' AssetImage widgets are NOT rendered (logo placeholder is used when no PocketBase photo exists).)*
- **Citat verbatim:**
```text
# app/pubspec.yaml:95-100
  assets:
    - assets/svgs/
    - assets/map/
    - assets/data/
    - assets/images/carpathians/
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'assets/images\|curatedCarpathian\|CarpathianPhoto' -- app`
```text
app/pubspec.yaml:99:    - assets/images/carpathians/
```
  - Cmd: `ls -lh app/assets/images/carpathians/`
```text
total 4392
-rw-r--r--@ 1 grigoreursu  staff   230K Nov 18 21:28 cabana_carpati.jpg
-rw-r--r--@ 1 grigoreursu  staff   334K Nov 18 21:28 canionul_7_scari.jpg
-rw-r--r--@ 1 grigoreursu  staff   322K Nov 18 21:28 cascada_tamina.jpg
-rw-r--r--@ 1 grigoreursu  staff   289K Nov 18 21:28 piatra_craiului.jpg
-rw-r--r--@ 1 grigoreursu  staff    92K Nov 18 21:28 postavarul.jpg
-rw-r--r--@ 1 grigoreursu  staff   228K Nov 18 21:28 predeal_clabucet.jpg
-rw-r--r--@ 1 grigoreursu  staff   346K Nov 18 21:28 var
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked 'assets/images' -- app db web scripts -> only app/pubspec.yaml:99; filename grep confirms the 8 slug names exist only in massif/trail data, scripts/enrich_trail_photos_commons.py (PocketBase upload), and app/test/components/trail/nearby_trail_row_test.dart:74; ls -lh app/assets/images/carpathians/ shows 8 JPEGs totaling ~2.18 MB (4392 512B blocks).`

#### OPS-10 — `CONFIRMED` (20-verify-08.md), severitate `medium`
- **Locație:** `deploy/nginx.trasee.conf:24-36`, `deploy/Caddyfile:11-26`
- **Notă verificator:** deploy/nginx.trasee.conf is an unreferenced, drifted duplicate reverse proxy config alongside canonical deploy/Caddyfile, creating concrete misconfiguration/security drift if used. *(Quote check: PASS (deploy/nginx.trasee.conf:24-28,36; deploy/Caddyfile:11-12,25-26); Guards: Compared deploy/nginx.trasee.conf (89 lines) against deploy/Caddyfile (87 lines) and deploy/docker-compose.prod.yml:78-79. Caddyfile is canonical and sets X-Real-IP from CF-Connecting-IP (with Cloudflare trusted_proxies), injects X-Min-App-Version, and omits 0-RTT; nginx.trasee.conf is unreferenced and has drifted (enables ssl_early_data, passes $remote_addr as X-Real-IP instead of CF-Connecting-IP, and omits X-Min-App-Version).)*
- **Citat verbatim:**
```text
# deploy/nginx.trasee.conf:24-28 & 36
    ssl_protocols       TLSv1.3;
    ssl_early_data      on;

    add_header Alt-Svc 'h3=":443"; ma=86400' always;
    client_max_body_size 512m;
# ...
        proxy_set_header X-Real-IP $remote_addr;
# deploy/Caddyfile:11-12 & 25-26
		trusted_proxies static 173.245.48.0/20 ...
		client_ip_headers CF-Connecting-IP
# ...
	header /api/* X-Min-App-Version "{$MIN_APP_VERSION:0.2.0}"
	header /api/* +Access-Control-Expose-Headers "X-Min-App-Version"
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'nginx.trasee.conf' -- .github Makefile deploy docker-compose.yml db web app || echo '0 matches'`
```text
0 matches
```
  - Verificare Faza 2: `git grep -n --untracked 'nginx\.trasee\.conf' -- .github Makefile deploy docker-compose.yml db web app scripts -> 0 matches; deploy/docker-compose.prod.yml:78 and web/src/routes/api/v1/live/stream/+server.ts:12 reference Caddy/deploy/Caddyfile.`

#### OPS-12 — `CONFIRMED` (20-verify-09.md), severitate `medium`
- **Locație:** `scripts/build_salvamont_ro.py:66-72`, `scripts/extract_romania_cell_towers.py:137-143`, `scripts/extract_romania_peaks.py:50-57`, `scripts/extract_romania_osm_trails.py:116-123`, `scripts/enrich_trail_photos_commons.py:143-148`
- **Notă verificator:** Five duplicated Haversine implementations across scripts/ with inverted (lon, lat) vs (lat, lon) parameter order under the same haversine_meters name; fits >=3 duplicated places with signature-inversion risk. *(Quote check: PASS (scripts/build_salvamont_ro.py:66-72, scripts/extract_romania_osm_trails.py:116-123, scripts/enrich_trail_photos_commons.py:143-148; also scripts/extract_romania_cell_towers.py:137-143, scripts/extract_romania_peaks.py:50-57); Guards: Checked all callers across scripts/: extract_romania_osm_trails.py callers pass (lon, lat) consistently with its inverted signature, while the other 4 take (lat, lon). No scripts/_common.py exists yet.)*
- **Citat verbatim:**
```text
# scripts/build_salvamont_ro.py:66-72
def haversine_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    r = 6_371_000.0
# ...
    return 2.0 * r * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))
# scripts/extract_romania_osm_trails.py:116-123
def haversine_meters(lon1: float, lat1: float, lon2: float, lat2: float) -> float:
    r = 6371000.0
# ...
    return 2.0 * r * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))
# scripts/enrich_trail_photos_commons.py:143-148
def _distance_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
# ...
    return 2 * r * math.asin(min(1.0, math.sqrt(a)))
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'haversine_meters\|haversine_m\|_distance_m' -- scripts | grep 'def '`
```text
scripts/build_salvamont_ro.py:66:def haversine_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
scripts/enrich_trail_photos_commons.py:143:def _distance_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
scripts/extract_romania_cell_towers.py:137:def haversine_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
scripts/extract_romania_osm_trails.py:116:def haversine_meters(lon1: float, lat1: float, lon2: float, lat2: float) -> float:
scripts/extr
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'haversine_meters\|haversine_m\|_distance_m' -- scripts | grep 'def ' -> 5 matches: build_salvamont_ro.py:66 (lat,lon), enrich_trail_photos_commons.py:143 (lat,lon), extract_romania_cell_towers.py:137 (lat,lon), extract_romania_osm_trails.py:116 (lon,lat), extract_romania_peaks.py:50 (lat,lon)`

#### OPS-15 — `CONFIRMED` (20-verify-09.md), severitate `medium`
- **Locație:** `scripts/enrich_trail_photos_commons.py:113-125`, `scripts/extract_romania_osm_trails.py:136-149`, `scripts/build_salvamont_ro.py:184-188`, `scripts/extract_romania_peaks.py:115-124`
- **Notă verificator:** Five diacritic-folding implementations across 4 scripts with inconsistent normalization (NFKD vs Romanian-only maketrans, whitespace collapsing vs none). *(Quote check: PASS (scripts/enrich_trail_photos_commons.py:113-125, scripts/extract_romania_osm_trails.py:136-149, scripts/extract_romania_peaks.py:115-124; also scripts/build_salvamont_ro.py:184-188,393-394); Guards: Checked callers in all 4 scripts; enrich_trail_photos_commons and extract_romania_osm_trails use replace+NFKD (with only the latter collapsing whitespace), while build_salvamont_ro and extract_romania_peaks use Romanian-only str.maketrans tables.)*
- **Citat verbatim:**
```text
# scripts/enrich_trail_photos_commons.py:113-125
def fold_diacritics(text: str) -> str:
    replaced = (
        text.lower()
        .replace("ă", "a")
# ...
    decomposed = unicodedata.normalize("NFKD", replaced)
    return "".join(ch for ch in decomposed if not unicodedata.combining(ch))
# scripts/extract_romania_osm_trails.py:147-149
    decomposed = unicodedata.normalize("NFKD", replaced)
    ascii_only = "".join(ch for ch in decomposed if not unicodedata.combining(ch))
    return " ".join(ascii_only.split())
# scripts/extract_romania_peaks.py:116-117
    tr = str.maketrans("ăâîșțĂÂÎȘȚşţŞŢ", "aaistAAISTstST")
    s = name.translate(tr).lower().strip()
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'def fold_diacritics\|maketrans' -- scripts`
```text
scripts/build_salvamont_ro.py:185:    tr = str.maketrans("ăâîșțĂÂÎȘȚşţŞŢ", "aaistAAISTstST")
scripts/build_salvamont_ro.py:393:    tr = str.maketrans("ăâîșțşţ", "aaistst")
scripts/enrich_trail_photos_commons.py:113:def fold_diacritics(text: str) -> str:
scripts/extract_romania_osm_trails.py:136:def fold_diacritics(text: str) -> str:
scripts/extract_romania_peaks.py:116:    tr = str.maketrans("ăâîșțĂÂÎȘȚşţŞŢ", "aaistAAISTstST")
```
  - Verificare Faza 2: `git grep -n --untracked 'def fold_diacritics\|maketrans' -- scripts -> 5 matches: build_salvamont_ro.py:185 & 393, enrich_trail_photos_commons.py:113, extract_romania_osm_trails.py:136, extract_romania_peaks.py:116`

#### OPS-16 — `CONFIRMED` (20-verify-09.md), severitate `medium`
- **Locație:** `scripts/enrich_trail_photos_commons.py:610-686`, `scripts/import_trails_pocketbase.py:52-147`, `scripts/unpublish_long_trails.py:128-138`
- **Notă verificator:** Three PocketBase utility scripts duplicate auth-with-password and raw http.client multipart PATCH/POST boilerplate instead of sharing a common client helper. *(Quote check: PASS (scripts/enrich_trail_photos_commons.py:610-616, scripts/import_trails_pocketbase.py:121-126; also scripts/unpublish_long_trails.py:128-138); Guards: Checked unpublish_long_trails.py:21 (already imports ensure_curator_account and json_request from import_trails_pocketbase, yet duplicates auth-with-password POST at 128-134) and enrich_trail_photos_commons.py:610-686 (duplicates auth + raw http.client multipart PATCH).)*
- **Citat verbatim:**
```text
# scripts/enrich_trail_photos_commons.py:610-616
def authenticate_pocketbase(
    base_url: str,
    email: str,
    password: str,
) -> str:
    url = f"{base_url.rstrip('/')}/api/collections/users/auth-with-password"
# scripts/import_trails_pocketbase.py:121-126
        auth = json_request(
            base_url,
            "POST",
            "/api/collections/users/auth-with-password",
            {"identity": email, "password": password},
        )
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'auth-with-password\|http.client.HTTPSConnection' -- scripts`
```text
scripts/enrich_trail_photos_commons.py:615:    url = f"{base_url.rstrip('/')}/api/collections/users/auth-with-password"
scripts/enrich_trail_photos_commons.py:657:        http.client.HTTPSConnection
scripts/import_trails_pocketbase.py:79:    conn_cls = http.client.HTTPSConnection if parsed.scheme == "https" else http.client.HTTPConnection
scripts/import_trails_pocketbase.py:124:            "/api/collections/users/auth-with-password",
scripts/import_trails_pocketbase.py:144:            "/api/coll
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked 'auth-with-password\|http.client.HTTPSConnection' -- scripts -> 6 matches across enrich_trail_photos_commons.py:615,657, import_trails_pocketbase.py:79,124,144, unpublish_long_trails.py:131`

#### OPS-18 — `CONFIRMED` (20-verify-09.md), severitate `medium`
- **Locație:** `db/Dockerfile:1-15`, `deploy/Dockerfile.db:1-21`, `web/Dockerfile:1-35`, `deploy/Dockerfile.web:1-17`
- **Notă verificator:** Two duplicated Dockerfile pairs (db/ vs deploy/Dockerfile.db and web/ vs deploy/Dockerfile.web) with drifted build and runtime CMD behavior requiring manual synchronization. *(Quote check: PASS (web/Dockerfile:8-9,35 and deploy/Dockerfile.web:7,17; also db/Dockerfile:1-102 and deploy/Dockerfile.db:1-35); Guards: Checked deploy/docker-compose.prod.yml, .github/workflows/release.yaml, release_dev.yaml, and Makefile. deploy/Dockerfile.db pins single-arch amd64/GOMAXPROCS=1 and deploy/Dockerfile.web uses host-built ./build for low-RAM VPS, but deploy/Dockerfile.web also diverges on runtime CMD (conditional watcher.js + --max-old-space-size=512 vs unconditional npm run start).)*
- **Citat verbatim:**
```text
# web/Dockerfile:7-9 & 35
COPY . .
RUN npm run build
# ...
CMD ["npm", "run", "start"]
# deploy/Dockerfile.web:7 & 17
COPY build ./build
# ...
CMD ["/bin/sh", "-c", "if [ -n \"${UPLOAD_FOLDER:-}\" ] && { [ -n \"${UPLOAD_USER:-}\" ] || [ \"${ENABLE_UPLOAD_WATCHER:-}\" = \"true\" ]; }; then node watcher.js & fi; exec node --max-old-space-size=512 server.js"]
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'Dockerfile\.' -- .github Makefile deploy docker-compose.yml`
```text
deploy/docker-compose.prod.yml:36:      dockerfile: ../deploy/Dockerfile.db
deploy/docker-compose.prod.yml:66:      dockerfile: ../deploy/Dockerfile.web
```
  - Cmd: `git grep -n --untracked 'docker buildx build' -- .github Makefile`
```text
.github/workflows/release.yaml:64:          docker buildx build db/ --no-cache -t flomp/wanderer-db:$VERSION -t flomp/wanderer-db:latest --platform=linux/amd64,linux/arm64 --push
.github/workflows/release.yaml:67:          docker buildx build web/ --no-cache -t flomp/wanderer-web:$VERSION -t flomp/wanderer-web:latest --platform=linux/amd64,linux/arm64 --push
.github/workflows/release.yaml:70:          docker buildx build ./docs --no-cache -t flomp/wanderer-docs:$VERSION -t flomp/wanderer-docs:la
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked 'Dockerfile\.' -- .github Makefile deploy docker-compose.yml -> 2 matches in deploy/docker-compose.prod.yml:36,66; git grep -n --untracked 'docker buildx build' -- .github Makefile -> 7 matches building db/ and web/`

#### OPS-19 — `CONFIRMED` (20-verify-09.md), severitate `medium`
- **Locație:** `scripts/extract_romania_peaks.py:210-225`, `scripts/extract_romania_cell_towers.py:109-118`
- **Notă verificator:** Curated Carpathian summit coordinates and elevations drift up to 2.6 km between extract_romania_peaks.py and extract_romania_cell_towers.py, causing inconsistent landmark coordinates and duplicate landmarks beyond the 90m merge radius. *(Quote check: PASS (scripts/extract_romania_peaks.py:218,220,225 and scripts/extract_romania_cell_towers.py:109,115,116); Guards: Checked consumers: extract_romania_peaks.py feeds romania_peaks_v1.json (checked against ro_massifs_v1.json in app/test/util/journal/massifs_test.dart), while extract_romania_cell_towers.py feeds romania_emergency_112.json (used by app/web gsm_viewshed). Co-located curated peaks >90m from real OSM summits also bypass deduplicate_landmarks(radius_m=90.0).)*
- **Citat verbatim:**
```text
# scripts/extract_romania_peaks.py:218,220,225
        (1012, "Vârful Coștila", 45.42925, 25.48836, 2490, "peak", 170),
        (1010, "Vârful Retezat", 45.38228, 22.85294, 2482, "peak", 260),
        (1017, "Vârful La Om (Piscul Baciului)", 45.52453, 25.21453, 2238, "peak", 960),
# scripts/extract_romania_cell_towers.py:109,115,116
        [4542339, 2548811, 2498, 1, "Vf. Coștila"],
        [4554028, 2522250, 2238, 1, "Vf. La Om (Piatra Craiului)"],
        [4536611, 2287694, 2482, 1, "Vf. Retezat"],
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `python3 -c 'import math,sys; sys.path.insert(0,"scripts"); import extract_romania_peaks as p, extract_romania_cell_towers as c; hav=lambda a,b,x,y: 2*6371000*math.atan2(math.sqrt(math.sin(math.radians(x-a)/2)**2+math.cos(math.radians(a))*math.cos(math.radians(x))*math.sin(math.radians(y-b)/2)**2), math.sqrt(1-(math.sin(math.radians(x-a)/2)**2+math.cos(math.radians(a))*math.cos(math.radians(x))*math.sin(math.radians(y-b)/2)**2))); ps={n.name:n for n in p.curated_carpathian_seed_peaks()}; [print(f"{pn.name} vs {r[4]}: {hav(pn.lat,pn.lon,r[0]/1e5,r[1]/1e5):.1f}m ele={pn.ele}v{r[2]}") for r in c.CURATED_CARPATHIAN_SEED["peaks"] for pn in ps.values() if r[4].replace("Vf. ","").split(" (")[0].lower() in pn.name.lower() and hav(pn.lat,pn.lon,r[0]/1e5,r[1]/1e5)>50]'`
```text
Vârful Coștila vs Vf. Coștila: 651.9m ele=2490v2498
Vârful Negoiu vs Vf. Negoiu: 206.6m ele=2535v2535
Vârful La Om (Piscul Baciului) vs Vf. La Om (Piatra Craiului): 1858.1m ele=2238v2238
Vârful Păpușa (Retezat) vs Vf. Retezat: 2477.0m ele=2508v2482
Vârful Retezat vs Vf. Retezat: 2597.6m ele=2482v2482
Vârful Peleaga vs Vf. Peleaga: 801.8m ele=2509v2509
Vârful Parângul Mare vs Vf. Parângul Mare: 148.5m ele=2519v2519
Vârful Postăvaru vs Vf. Postăvaru: 69.1m ele=1799v1799
Vârful Pietrosul Rodnei vs 
  ... (truncated)
```
  - Verificare Faza 2: `Re-ran python3 comparison script -> identical output; note 'Vârful Păpușa (Retezat) vs Vf. Retezat: 2477.0m' is a substring artifact in the proof filter, but same-summit pairs genuinely drift up to 2597.6m (Vârful Retezat: 2597.6m, Vârful La Om: 1858.1m, Vârful Peleaga: 801.8m, Vârful Coștila: 651.9m & ele 2490 vs 2498, Vârful Pietrosul Rodnei: 311.2m, Vârful Negoiu: 206.6m, Vârful Parângul Mare: 148.5m, Vârful Postăvaru: 69.1m).`

#### OPS-21 — `CONFIRMED` (20-verify-09.md), severitate `medium`
- **Locație:** `scripts/extract_romania_cell_towers.py:356-360`, `scripts/extract_romania_cell_towers.py:484-489`, `scripts/extract_romania_cell_towers.py:519-538`, `scripts/extract_romania_cell_towers.py:556-561`
- **Notă verificator:** extract_romania_cell_towers.py diverges between --online and --pbf on elevation cutoff (650m vs 350m), area-mapped huts (dropped in PBF EmergencyHandler.area), and omits the Overpass fallback documented in its docstring. *(Quote check: PASS (scripts/extract_romania_cell_towers.py:359-360, 487, 519-525, 559); Guards: Checked scripts/extract_romania_cell_towers.py:519-538 (area() checks classify_osm_telecom_feature and returns without calling classify_osm_landmark), lines 359-360 (docstring says 'via QLever SPARQL (or Overpass)' but only queries qlever.dev/api/osm-planet with no mirror or Overpass fallback, unlike build_salvamont_ro.py:243-351), and test_extract_romania_cell_towers.py (no test locks 650 vs 350).)*
- **Citat verbatim:**
```text
# scripts/extract_romania_cell_towers.py:359-360 & 487
    """Fetch all Romania OSM telecom masts/towers and mountain landmarks via QLever SPARQL (or Overpass)."""
    endpoint = "https://qlever.dev/api/osm-planet"
# ...
        if ele_val >= 650 or kind == 3:
# scripts/extract_romania_cell_towers.py:519-525 & 559
        def area(self, a: osmium.osm.Area) -> None:
            if not a.tags or a.from_way() is False:
                return
            tags = {t.k: t.v for t in a.tags}
            tc = classify_osm_telecom_feature(tags)
# ...
        if ele_val >= 350 or kind == 3:
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'ele_val >=' -- scripts/extract_romania_cell_towers.py`
```text
scripts/extract_romania_cell_towers.py:487:        if ele_val >= 650 or kind == 3:
scripts/extract_romania_cell_towers.py:559:        if ele_val >= 350 or kind == 3:
```
  - Verificare Faza 2: `git grep -n --untracked 'ele_val >=' -- scripts/extract_romania_cell_towers.py -> line 487 (if ele_val >= 650 or kind == 3:) and line 559 (if ele_val >= 350 or kind == 3:)`

#### OPS-25 — `CONFIRMED` (20-verify-09.md), severitate `medium`
- **Locație:** `docker-compose.yml:18-19`, `docker-compose.yml:67-81`, `deploy/docker-compose.prod.yml:17-18`, `deploy/docker-compose.prod.yml:77-93`
- **Notă verificator:** Sample docker-compose.yml binds Meilisearch on 0.0.0.0:7700 (while prod binds 127.0.0.1:7700), probes / instead of /api/v1/health for web healthcheck, and defaults BODY_SIZE_LIMIT to 2G vs 512M in prod. *(Quote check: PASS (docker-compose.yml:18-19, 67, 77 and deploy/docker-compose.prod.yml:17-18, 77, 89); Guards: Checked CHANGELOG.md:5-6 (PocketBase was updated to 127.0.0.1:8090:8090 in docker-compose.yml:41 and BODY_SIZE_LIMIT=2G documented), web/src/routes/api/v1/health/+server.ts (verifies PocketBase reachability), and .env.example (does not document BODY_SIZE_LIMIT).)*
- **Citat verbatim:**
```text
# docker-compose.yml:18-19, 67, 77
    ports:
      - 7700:7700
# ...
      BODY_SIZE_LIMIT: ${BODY_SIZE_LIMIT:-2G}
# ...
      test: ["CMD", "curl", "--fail", "http://localhost:3000/"]
# deploy/docker-compose.prod.yml:17-18, 77, 89
    ports:
      - "127.0.0.1:7700:7700"
# ...
      BODY_SIZE_LIMIT: ${BODY_SIZE_LIMIT:-512M}
# ...
      test: ["CMD", "curl", "--fail", "http://localhost:3000/api/v1/health"]
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked '7700:7700\|BODY_SIZE_LIMIT\|localhost:3000' -- docker-compose.yml deploy/docker-compose.prod.yml`
```text
deploy/docker-compose.prod.yml:18:      - "127.0.0.1:7700:7700"
deploy/docker-compose.prod.yml:77:      BODY_SIZE_LIMIT: ${BODY_SIZE_LIMIT:-512M}
deploy/docker-compose.prod.yml:89:      test: ["CMD", "curl", "--fail", "http://localhost:3000/api/v1/health"]
docker-compose.yml:19:      - 7700:7700
docker-compose.yml:67:      BODY_SIZE_LIMIT: ${BODY_SIZE_LIMIT:-2G}
docker-compose.yml:77:      test: ["CMD", "curl", "--fail", "http://localhost:3000/"]
```
  - Verificare Faza 2: `git grep -n --untracked '7700:7700\|BODY_SIZE_LIMIT\|localhost:3000' -- docker-compose.yml deploy/docker-compose.prod.yml -> 6 exact matches`

#### OPS-26 — `CONFIRMED` (20-verify-09.md), severitate `medium`
- **Locație:** `.github/workflows/android_apk.yaml:44-46`, `.github/workflows/android_apk.yaml:60-76`, `.github/workflows/ios_ipa.yaml:42-45`, `.github/workflows/ios_ipa.yaml:69-71`, `.github/workflows/app_beta_release.yaml:53-56`
- **Notă verificator:** Mobile release workflows collide on the shared 'ios-latest' tag, compute divergent BUILD numbers from separate per-workflow run counters, and hardcode stale v0.2.1 release notes in ios_ipa.yaml. *(Quote check: PASS (.github/workflows/android_apk.yaml:45-46, 65 and .github/workflows/ios_ipa.yaml:70; also .github/workflows/ios_ipa.yaml:45, 109 and .github/workflows/app_beta_release.yaml:56); Guards: Checked all 3 workflow files, altstore.json:24, and CHANGELOG.md: both android_apk.yaml and ios_ipa.yaml trigger on push to main under app/** and mutate the same 'ios-latest' GitHub release (competing release edit/create), each uses its own per-workflow GITHUB_RUN_NUMBER for BUILD, and ios_ipa.yaml:70 hardcodes v0.2.1's Romanian changelog line.)*
- **Citat verbatim:**
```text
# .github/workflows/android_apk.yaml:45-46 & 65
        BASE_BUILD=${PUBSPEC_VERSION#*+}
        BUILD=$((BASE_BUILD + GITHUB_RUN_NUMBER))
# ...
        TAG="ios-latest"
# .github/workflows/ios_ipa.yaml:70
        desc = f"v{version}: Grup Live 1-tap + Planificare tură & cod QR, poze reale din Carpați, card Salvamont compact, UI fără suprapuneri și fără date 1 ian. 1."
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'BASE_BUILD + \|TAG="ios-latest"' -- .github/workflows`
```text
.github/workflows/android_apk.yaml:46:          BUILD=$((BASE_BUILD + GITHUB_RUN_NUMBER))
.github/workflows/android_apk.yaml:65:          TAG="ios-latest"
.github/workflows/app_beta_release.yaml:56:          BUILD=$((BASE_BUILD + RUN_NUMBER))
.github/workflows/ios_ipa.yaml:45:          BUILD=$((BASE_BUILD + GITHUB_RUN_NUMBER))
.github/workflows/ios_ipa.yaml:109:          TAG="ios-latest"
```
  - Verificare Faza 2: `git grep -n --untracked 'BASE_BUILD + \|TAG="ios-latest"' -- .github/workflows -> 5 exact matches across android_apk.yaml:46,65, app_beta_release.yaml:56, ios_ipa.yaml:45,109`

#### OPS-27 — `CONFIRMED` (20-verify-10.md), severitate `medium`
- **Locație:** `scripts/unpublish_long_trails.py:112-125`, `scripts/unpublish_long_trails.py:139-162`
- **Notă verificator:** Confirmed missing validation on --max-hours in unpublish_long_trails.py. Downgraded from high to medium under §6 because it is an admin maintenance CLI triggered only by explicit invalid flag input (--max-hours <= 0 with --apply), not normal-use runtime behavior. *(Quote check: PASS (scripts/unpublish_long_trails.py:112-116, 124); Guards: scripts/unpublish_long_trails.py:1-167 and scripts/test_unpublish_long_trails.py:1-119. Dry-run is default (requires --apply to PATCH) and open_revert_log records unpublished IDs, but --max-hours 0 --apply (or negative/NaN) sets max_seconds <= 0 and unpublishes all public OSM trails with duration > 0.)*
- **Citat verbatim:**
```text
# scripts/unpublish_long_trails.py:112-124
    parser.add_argument(
        "--max-hours",
        type=float,
        default=12.0,
        help="Maximum allowed day-hike duration in hours (default: 12)",
    )
# ...
    max_seconds = int(round(args.max_hours * 3600))
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'max_hours\|max_seconds' -- scripts/unpublish_long_trails.py`
```text
scripts/unpublish_long_trails.py:54:def select_long_trails(rows: list[dict[str, Any]], max_seconds: int | float) -> list[dict[str, Any]]:
scripts/unpublish_long_trails.py:61:        if duration is None or float(duration) <= max_seconds:
scripts/unpublish_long_trails.py:70:def fetch_candidate_trails(base_url: str, token: str, max_seconds: int) -> list[dict[str, Any]]:
scripts/unpublish_long_trails.py:73:    filter_q = urllib.parse.quote(f"(duration>{max_seconds}&&public=true)")
scripts/unpublish_
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked 'max_hours\|max_seconds' -- scripts/unpublish_long_trails.py -> 9 matches (lines 54, 55, 61, 70, 73, 124, 139, 140, 146); no positivity or finiteness check on args.max_hours`

#### OPS-29 — `CONFIRMED` (20-verify-10.md), severitate `medium`
- **Locație:** `.github/workflows/web.yaml:14-46`, `Makefile:30-31`
- **Notă verificator:** Confirmed mutable npm install in Web CI and missing concurrency/permissions blocks in both web.yaml and go.yml, matching medium severity for CI supply-chain/token-scope and redundant-run risk. *(Quote check: PASS (.github/workflows/web.yaml:43, Makefile:29-31); Guards: .github/workflows/web.yaml:1-57, .github/workflows/go.yml:1-56, Makefile:29-31, .github/workflows/app_ci.yaml:16-21, .github/workflows/scripts.yml:16-21, and web/Dockerfile:6. web.yaml runs make web-install (npm install instead of npm ci), and neither web.yaml nor go.yml defines concurrency or least-privilege permissions.)*
- **Citat verbatim:**
```text
# .github/workflows/web.yaml:43
      - run: make web-install
# Makefile:30-31
.PHONY: web-install
web-install:
	cd web && npm install
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'concurrency:\|permissions:' -- .github/workflows/web.yaml .github/workflows/go.yml || echo '0 matches'`
```text
0 matches
```
  - Verificare Faza 2: `git grep -n --untracked 'concurrency:\|permissions:' -- .github/workflows/web.yaml .github/workflows/go.yml || echo '0 matches' -> 0 matches`

#### OPS-30 — `CONFIRMED` (20-verify-10.md), severitate `medium`
- **Locație:** `deploy/Dockerfile.db:4-12`, `deploy/Dockerfile.db:22-35`, `db/Dockerfile:12-59`, `db/Dockerfile:84-102`
- **Notă verificator:** Confirmed missing SHA256 verification for downloaded binaries in deploy/Dockerfile.db and db/Dockerfile and missing non-root USER directives across DB/Web Dockerfiles. *(Quote check: PASS (deploy/Dockerfile.db:4-12, 22); Guards: deploy/Dockerfile.db:1-35, db/Dockerfile:1-102, deploy/Dockerfile.web:1-17, web/Dockerfile:1-35, deploy/docker-compose.prod.yml:1-97. Both DB Dockerfiles curl static-curl and go-pmtiles over HTTPS without SHA256 verification and ship FROM scratch with no USER directive; web Dockerfiles also omit USER.)*
- **Citat verbatim:**
```text
# deploy/Dockerfile.db:4-12 & 22
RUN set -eux ; \
    curl --connect-timeout 10 --fail --location --max-time 300 --output /tmp/curl.tar.xz --proto '=https' --show-error --silent --tlsv1.2 \
      "https://github.com/stunnel/static-curl/releases/download/${CURL_VERSION}/curl-linux-x86_64-glibc-${CURL_VERSION}.tar.xz" ; \
    tar -xJf /tmp/curl.tar.xz -C /tmp ; \
    chmod +x /tmp/curl ; \
    curl --connect-timeout 10 --fail --location --max-time 300 --output /tmp/pmtiles.tar.gz --proto '=https' --show-error --silent --tlsv1.2 \
      "https://github.com/protomaps/go-pmtiles/releases/download/v${PMTILES_VERSION}/go-pmtiles_${PMTILES_VERSION}_Linux_x86_64.tar.gz" ; \
    tar -xzf /tmp/pmtiles.tar.gz -C /tmp pmtiles ; \
    chmod +x /tmp/pmtiles
# ...
FROM scratch
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'sha256\|USER ' -- deploy/Dockerfile* db/Dockerfile web/Dockerfile || echo '0 matches'`
```text
0 matches
```
  - Verificare Faza 2: `git grep -n --untracked 'sha256\|USER ' -- deploy/Dockerfile* db/Dockerfile web/Dockerfile -> only base-image digest matches (db/Dockerfile:63 and deploy/Dockerfile.db:14 FROM golang:1.26@sha256:...); 0 download checksum verifications and 0 USER directives`

#### OPS-31 — `CONFIRMED` (20-verify-10.md), severitate `medium`
- **Locație:** `.github/workflows/app_ci.yaml:3-15`, `.github/workflows/go.yml:3-17`, `.github/workflows/web.yaml:3-13`
- **Notă verificator:** Confirmed CI path-filter gaps for contracts/**, fixtures/gpx-corpus/**, and db/**. Downgraded from high to medium under §6 because it is a CI trigger omission risk rather than a runtime behavior bug hit in normal app use. *(Quote check: PASS (.github/workflows/app_ci.yaml:6-9, .github/workflows/web.yaml:6-8, .github/workflows/go.yml:6-10); Guards: .github/workflows/app_ci.yaml:3-15, .github/workflows/go.yml:3-17, .github/workflows/web.yaml:3-13, app/test/contract/error_envelope_contract_test.dart, db/routes/contract_fixtures_test.go, web/src/hooks.contract_fixtures.test.ts, web/src/lib/models/gpx/gpx-corpus.test.ts. web.yaml also runs make db-build-docker and Playwright tests against db without triggering on db/**.)*
- **Citat verbatim:**
```text
# .github/workflows/app_ci.yaml:6-9
    paths:
      - '.github/workflows/app_ci.yaml'
      - 'app/**'
      - 'fixtures/gpx-corpus/**'
# .github/workflows/web.yaml:6-8
    paths:
      - '.github/**'
      - 'web/**'
# .github/workflows/go.yml:6-10
    paths:
      - '.github/**'
      - 'db/**'
      - 'plugins/**'
      - 'Makefile'
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'contracts/\|fixtures/gpx-corpus' -- .github/workflows`
```text
.github/workflows/app_ci.yaml:9:      - 'fixtures/gpx-corpus/**'
.github/workflows/app_ci.yaml:14:      - 'fixtures/gpx-corpus/**'
```
  - Verificare Faza 2: `git grep -n --untracked 'contracts/\|fixtures/gpx-corpus' -- .github/workflows -> matches only app_ci.yaml:9 and :14 (fixtures/gpx-corpus/**); git grep -n --untracked 'contracts' -- app web db confirms app, db, and web tests all read contracts/fixtures`

#### OPS-32 — `CONFIRMED` (20-verify-10.md), severitate `medium`
- **Locație:** `.github/workflows/scripts.yml:3-15`, `.github/workflows/scripts.yml:24-31`
- **Notă verificator:** Confirmed that scripts.yml omits the generated web/app JSON bundle paths covered by scripts byte-parity tests and runs no Python compileall/lint check. *(Quote check: PASS (.github/workflows/scripts.yml:6-9, 27-31); Guards: .github/workflows/scripts.yml:1-31, Makefile:100-103, scripts/test_build_salvamont_ro.py, scripts/test_extract_romania_cell_towers.py, scripts/test_extract_romania_peaks.py. Those three test suites assert byte-identity between web and app JSON copies, so edits solely to the JSON bundles bypass scripts.yml; scripts without unit tests also have no syntax/compileall check.)*
- **Citat verbatim:**
```text
# .github/workflows/scripts.yml:6-9 & 27-31
    paths:
      - '.github/workflows/scripts.yml'
      - 'scripts/**'
      - 'Makefile'
# ...
    steps:
      - uses: actions/checkout@v7

      - name: Run Python script unit tests
        run: make scripts-test
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'salvamont_ro\.json\|romania_peaks_v1\.json\|romania_emergency_112\.json' -- .github Makefile || echo '0 matches'`
```text
0 matches
```
  - Verificare Faza 2: `git grep -n --untracked 'salvamont_ro\.json\|romania_peaks_v1\.json\|romania_emergency_112\.json' -- .github Makefile || echo '0 matches' -> 0 matches`

#### OPS-34 — `CONFIRMED` (20-verify-10.md), severitate `medium`
- **Locație:** `.github/workflows/app_ci.yaml:42-48`, `Makefile:95-97`, `web/package.json:9-9`
- **Notă verificator:** Confirmed absence of CI drift checks for committed codegen outputs in app_ci.yaml and web.yaml. *(Quote check: PASS (.github/workflows/app_ci.yaml:42-48); Guards: .github/workflows/app_ci.yaml:1-48, .github/workflows/web.yaml:1-57, .github/workflows/release.yaml:60-71, Makefile:95-97, web/package.json:9. Neither app_ci.yaml nor web.yaml verifies that committed generated Dart files (*.g.dart, *.freezed.dart, app_localizations*.dart) or generated OpenAPI outputs match source.)*
- **Citat verbatim:**
```text
# .github/workflows/app_ci.yaml:42-48
      - run: flutter pub get

      - name: Analyze
        run: flutter analyze --no-fatal-infos

      - name: Test
        run: flutter test
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'build_runner\|gen-l10n\|openapi:generate' -- .github/workflows Makefile`
```text
.github/workflows/release.yaml:66:          npm --prefix web run openapi:generate
```
  - Verificare Faza 2: `git grep -n --untracked 'build_runner\|gen-l10n\|openapi:generate' -- .github/workflows Makefile -> matches only .github/workflows/release.yaml:66 (npm --prefix web run openapi:generate)`

#### PLAN-04 — `CONFIRMED` (20-verify-11.md), severitate `medium`
- **Locație:** `app/lib/util/route/segment.dart:84-122`, `app/lib/provider/route_anchor_provider.dart:1238-1292`
- **Notă verificator:** splitSegmentAt drops durationSeconds, elevationProfile, elevations, and typedSpans when splitting a segment. insertAnchorOnSegment calls _resolveElevation for both halves without calling _cancelSegmentFetchesForKey(key) or _resolveTraceAttributes when targetSegment.state == SegmentState.routed, causing _resolveElevation to overwrite Valhalla OSM surface/waytype/SAC tags with local geometry inference and leaving durationSeconds null. *(Quote check: PASS (app/lib/util/route/segment.dart:109-121, app/lib/provider/route_anchor_provider.dart:1282-1291); Guards: Checked splitSegmentAt in segment.dart:84-122, insertAnchorOnSegment in route_anchor_provider.dart:1238-1292, _resolveElevation in route_anchor_provider.dart:388-470, insertAnchorAtIndex:1343 (_cancelSegmentFetchesForKey), and segment_test.dart:19-75 (only checks anchor IDs, state, and polyline).)*
- **Citat verbatim:**
```text
// segment.dart:109-121
final first = RouteSegment(
  beforeAnchorId: segment.beforeAnchorId,
  afterAnchorId: newAnchorId,
  polyline: [...points.sublist(0, bestIndex), splitPoint],
  state: segment.state,
);
final second = RouteSegment(
  beforeAnchorId: newAnchorId,
  afterAnchorId: segment.afterAnchorId,
  polyline: [splitPoint, ...points.sublist(bestIndex)],
  state: segment.state,
);

// route_anchor_provider.dart:1282-1291
state = state.copyWith(anchors: anchors, segments: segments);
_resolveAnchorLocation(newAnchor.id, newAnchor).ignore();
_resolveElevation(
  segmentKey(first.beforeAnchorId, first.afterAnchorId),
  first.polyline,
).ignore();
_resolveElevation(
  segmentKey(second.beforeAnchorId, second.afterAnchorId),
  second.polyline,
).ignore();
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_resolveTraceAttributes' -- app/lib`
```text
app/lib/provider/route_anchor_provider.dart:372:      _resolveTraceAttributes(key, points).ignore();
app/lib/provider/route_anchor_provider.dart:476:  Future<void> _resolveTraceAttributes(
app/lib/provider/route_anchor_provider.dart:1121:        _resolveTraceAttributes(key, segment.polyline).ignore();
```
  - Verificare Faza 2: `git grep -n --untracked -w '_resolveTraceAttributes' -- app/lib -> 3 matches (route_anchor_provider.dart:372 in _applySegment, :476 definition, :1121 in seedFromTrack; absent in insertAnchorOnSegment)`

#### PLAN-05 — `CONFIRMED` (20-verify-11.md), severitate `medium`
- **Locație:** `app/lib/routes/trip_assistant_screen.dart:54-62`, `app/lib/routes/trip_assistant_screen.dart:102-108`, `app/lib/util/route/trip_assistant_scorer.dart:145-163`
- **Notă verificator:** TripAssistantScreen omits fitnessPaceProvider (always defaulting paceLevel to FitnessPaceLevel.moderate in TripAssistantScorer.evaluate) and omits terrainDemGrid, skewing estimated hike durations and ridge-sunset safety statuses for non-moderate hikers. It also runs TripAssistantScorer.evaluate synchronously inside build() whenever _hasEvaluated is true. *(Quote check: PASS (app/lib/routes/trip_assistant_screen.dart:54-62, 102-108); Guards: Checked TripAssistantScreen (trip_assistant_screen.dart:30-350), TripAssistantScorer.evaluate (trip_assistant_scorer.dart:145-164), tile_proxy_server.dart:325, and trip_assistant_scorer_test.dart:274-310. Note: tileProxyServerProvider?.terrainDemGrid is only populated while NavigationScreen is mounted, so it is null outside navigation, whereas fitnessPaceProvider is always active via SmartOutdoorPrefsStore.)*
- **Citat verbatim:**
```text
// trip_assistant_screen.dart:54-62
TripAssistantQuery _buildQuery() => TripAssistantQuery(
  massifName: _selectedMassifName,
  maxDurationMinutes: _maxDurationMinutes,
  preferredDifficulty: _preferredDifficulty,
  departureTime: _resolveDepartureTime(),
  requireFamilyFriendlyOrWater: _requireFamilyOrWater,
  requireSunsetSafe: _requireSunsetSafe,
  requireTrainAccessible: _requireTrain,
);

// trip_assistant_screen.dart:102-108
final evaluation = _hasEvaluated
    ? TripAssistantScorer.evaluate(
        query: _buildQuery(),
        candidates: candidates,
        isRo: isRo,
      )
    : null;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'fitnessPaceProvider\|terrainDemGrid' -- app/lib/routes/trip_assistant_screen.dart`
```text
(0 matches)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'fitnessPaceProvider\|terrainDemGrid' -- app/lib/routes/trip_assistant_screen.dart -> 0 matches; git grep -n --untracked -w 'terrainDemGrid' -- app/lib -> 8 matches (set only in navigation_screen.dart:683/4426, read in route_planner_screen.dart:1418 and trail_panel.dart:659,721)`

#### PLAN-06 — `CONFIRMED` (20-verify-11.md), severitate `medium`
- **Locație:** `app/lib/routes/route_planner_screen.dart:105-1860`
- **Notă verificator:** route_planner_screen.dart is 1860 lines and couples MapLibre controller/layer lifecycle, off-grid modal coordination, Overpass POI querying/filtering, TrailView photo/highlight overlays, and route intelligence analytics/weather sheet assembly in a single StatefulWidget. *(Quote check: PASS (app/lib/routes/route_planner_screen.dart:105-155); Guards: Inspected route_planner_screen.dart sections: off-grid retry/sheet coordinator (124-136, 301-385, 440-480), POI overlay/query/layer (140-153, 937-1194), TrailView overlay/query (155-160, 1196-1398), and route intelligence/weather sheet (270-299, 1400-1461, 1650-1860). No §3 known decision exempts this god file.)*
- **Citat verbatim:**
```text
// route_planner_screen.dart:105-165
class _RoutePlannerScreenState extends ConsumerState<RoutePlannerScreen> {
  final _segmentLayer = RouteSegmentLayer();
  ml.MapController? _mapController;
  ml.StyleController? _pendingStyle;
  ml.StyleController? _resolvedStyle;
  final Set<String> _retryAttempted = {};
  final Set<String> _blockedNotified = {};
  bool _offGridSheetOpen = false;
  String? _selectedAnchorId;
  ...
  Timer? _poiDebounceTimer;
  ...
  final _trailViewLayer = TrailViewLayer();
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/routes/route_planner_screen.dart`
```text
1860 app/lib/routes/route_planner_screen.dart
```
  - Verificare Faza 2: `wc -l app/lib/routes/route_planner_screen.dart -> 1860 lines`

#### PLAN-07 — `CONFIRMED` (20-verify-11.md), severitate `medium`
- **Locație:** `app/lib/provider/route_anchor_provider.dart:19-1837`
- **Notă verificator:** route_anchor_provider.dart is 1837 lines combining immutable state/stats classes, 4 manually synchronized CancelToken/generation request maps (whose manual bookkeeping already leaked bugs in PLAN-04 and PLAN-17), trace-attributes trail snapping, and graph mutations. *(Quote check: PASS (app/lib/provider/route_anchor_provider.dart:192-216); Guards: Inspected route_anchor_provider.dart: state/stats models (19-180), 4 parallel CancelToken+generation async pipelines (_inFlight, _locationInFlight, _elevationInFlight, _traceAttrInFlight at 196-216 and 246-644), nearest-trail snapping (780-932), and anchor-graph mutations/undo/redo (937-1837).)*
- **Citat verbatim:**
```text
// route_anchor_provider.dart:192-217
@Riverpod(keepAlive: true)
class RouteAnchors extends _$RouteAnchors {
  final Map<String, CancelToken> _inFlight = {};
  final Map<String, int> _generation = {};
  final Map<String, CancelToken> _locationInFlight = {};
  final Map<String, int> _locationGeneration = {};
  final Map<String, CancelToken> _elevationInFlight = {};
  final Map<String, int> _elevationGeneration = {};
  final Map<String, CancelToken> _traceAttrInFlight = {};
  final Map<String, int> _traceAttrGeneration = {};
  final Map<String, bool> _valhallaTypedSpansKeys = {};
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/provider/route_anchor_provider.dart`
```text
1837 app/lib/provider/route_anchor_provider.dart
```
  - Verificare Faza 2: `wc -l app/lib/provider/route_anchor_provider.dart -> 1837 lines`

#### PLAN-10 — `CONFIRMED` (20-verify-11.md), severitate `medium`
- **Locație:** `app/lib/routes/route_planner_screen.dart:153-154`, `app/lib/routes/route_planner_screen.dart:937-963`, `app/lib/routes/route_planner_screen.dart:988-1012`
- **Notă verificator:** RoutePlannerScreen short-circuits and clears _allViewportPois/_visiblePois below zoom 11.5 (dropping offline bundled Salvamont and peak/pass POIs that PlannerPoiService.queryViewport supports at all zooms), omits categories when calling queryViewport (triggering Overpass grid-cache/network work even when only offline categories are selected), and inserts into _discoveredWaterById without bound or pruning, feeding an ever-growing waterPoints list into RouteAlertsBanner. *(Quote check: PASS (app/lib/routes/route_planner_screen.dart:943-960, 989-995, 1005-1012); Guards: Checked PlannerPoiService.queryViewport (planner_poi_service.dart:491-566), which explicitly supports zoom < kMinOverpassZoom by returning bundled Salvamont/peaks without Overpass, and RoutePlannerScreen._filterPoisByCategories (1036-1045) + _onPoiCategoriesChanged (1047-1068). Note: UI display filters locally via _filterPoisByCategories at line 1004, while queryViewport receives categories: null.)*
- **Citat verbatim:**
```text
// route_planner_screen.dart:943-960
if (zoom < PlannerPoiService.kMinOverpassZoom) {
  _poiDebounceTimer?.cancel();
  _poiDebounceTimer = null;
  _poiQuerySeq++;
  if (_allViewportPois.isNotEmpty ||
      _visiblePois.isNotEmpty ||
      _selectedPoi != null) {
    setState(() {
      _allViewportPois = const [];
      _visiblePois = const [];
      _selectedPoi = null;
    });
    ...
  }
  return;
}

// route_planner_screen.dart:989-995 & 1005-1012
final pois = await ref.read(plannerPoiServiceProvider).queryViewport(
  minLat: bounds.latitudeSouth,
  minLon: bounds.longitudeWest,
  maxLat: bounds.latitudeNorth,
  maxLon: bounds.longitudeEast,
  zoom: camera.zoom,
);
...
for (final poi in pois) {
  if (poi.category == PlannerPoiCategory.water &&
      !_discoveredWaterById.containsKey(poi.id)) {
    _discoveredWaterById[poi.id] = (lat: poi.lat, lon: poi.lon);
    waterChanged = true;
  }
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_discoveredWaterById' -- app/lib`
```text
app/lib/routes/route_planner_screen.dart:153:  final Map<String, ({double lat, double lon})> _discoveredWaterById = {};
app/lib/routes/route_planner_screen.dart:629:                        waterPoints: _discoveredWaterById.values.toList(
app/lib/routes/route_planner_screen.dart:1008:          !_discoveredWaterById.containsKey(poi.id)) {
app/lib/routes/route_planner_screen.dart:1009:        _discoveredWaterById[poi.id] = (lat: poi.lat, lon: poi.lon);
```
  - Verificare Faza 2: `git grep -n --untracked -w '_discoveredWaterById' -- app/lib -> 4 matches (route_planner_screen.dart:153, 629, 1008, 1009)`

#### PLAN-11 — `CONFIRMED` (20-verify-11.md), severitate `medium`
- **Locație:** `app/lib/services/route_weather_timeline_service.dart:291`, `app/lib/services/route_weather_timeline_service.dart:778-807`, `app/lib/services/route_weather_timeline_service.dart:935-997`
- **Notă verificator:** RouteWeatherTimelineService performs synchronous file I/O (existsSync, readAsStringSync, createSync, writeAsStringSync with flush: true, renameSync) on the UI isolate on cache lookup/write, and never evicts expired entries or enforces _maxCacheEntries on _memoryCache (only on disk). *(Quote check: PASS (app/lib/services/route_weather_timeline_service.dart:291, 935-940, 991-993); Guards: Checked _loadOrFetchForecast (769-811), _readDiskCache (935-957), _writeDiskCache (959-997), and RouteWeatherStrip (route_weather_strip.dart:60, 214, which instantiates a per-widget _cachedService rather than a shared provider).)*
- **Citat verbatim:**
```text
// route_weather_timeline_service.dart:291 & 935-940
final Map<String, _CachedForecastEntry> _memoryCache = {};
...
Future<Map<String, _CachedForecastEntry>> _readDiskCache() async {
  try {
    final dir = await _cacheDirProvider();
    final file = File(p.join(dir.path, cacheFileName));
    if (!file.existsSync()) return const {};
    final raw = jsonDecode(file.readAsStringSync());

// route_weather_timeline_service.dart:991-993
final tmpFile = File(p.join(dir.path, '$cacheFileName.tmp'));
tmpFile.writeAsStringSync(jsonEncode(payload), flush: true);
tmpFile.renameSync(p.join(dir.path, cacheFileName));
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_memoryCache' -- app/lib/services/route_weather_timeline_service.dart`
```text
app/lib/services/route_weather_timeline_service.dart:291:  final Map<String, _CachedForecastEntry> _memoryCache = {};
app/lib/services/route_weather_timeline_service.dart:778:    final memHit = _memoryCache[key];
app/lib/services/route_weather_timeline_service.dart:786:      _memoryCache[key] = diskHit;
app/lib/services/route_weather_timeline_service.dart:805:      _memoryCache[key] = parsed;
```
  - Verificare Faza 2: `git grep -n --untracked -w '_memoryCache' -- app/lib/services/route_weather_timeline_service.dart -> 4 matches (lines 291, 778, 786, 805)`

#### PLAN-12 — `CONFIRMED` (20-verify-11.md), severitate `medium`
- **Locație:** `app/lib/routes/multi_day_planner_screen.dart:213-235`
- **Notă verificator:** MultiDayPlannerScreen.build() synchronously runs extractTrackPointsFromSegments and MultiDayStageSplitter.split (including densification, DP partitioning, and sunset computation) on every slider drag tick via onChanged -> setState, and wraps Scaffold in a ValueKey(tabCount)-keyed DefaultTabController. *(Quote check: PASS (app/lib/routes/multi_day_planner_screen.dart:213-234); Guards: Checked _SplitControlsHeader (multi_day_planner_screen.dart:402-418: Slider.onChanged invokes setState on every drag tick) and MultiDayStageSplitter.split (multi_day_stage_splitter.dart:437-684: cleans/densifies polyline, projects huts, runs O(N*W) water lookup, DP partitioning, and RidgeSunsetCalculator per stage).)*
- **Citat verbatim:**
```text
// multi_day_planner_screen.dart:213-234
final trackPoints = MultiDayStageSplitter.extractTrackPointsFromSegments(
  segments,
);
final itinerary = MultiDayStageSplitter.split(
  title: routeTitle,
  trackPoints: trackPoints,
  request: MultiDaySplitRequest(
    targetDays: _useDaysMode ? _targetDays : null,
    targetHoursPerDay: _targetHoursPerDay,
    fitnessPace: pace,
    snapToHuts: _snapToHuts,
    departureDate: departureDate,
  ),
  hutsAndShelters: huts,
  waterPoints: waters,
);

final tabCount = 1 + itinerary.stages.length;

return DefaultTabController(
  key: ValueKey(tabCount),
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'MultiDayStageSplitter\.split' -- app/lib`
```text
app/lib/routes/multi_day_planner_screen.dart:78:      final autoPlan = MultiDayStageSplitter.split(
app/lib/routes/multi_day_planner_screen.dart:216:    final itinerary = MultiDayStageSplitter.split(
```
  - Verificare Faza 2: `git grep -n --untracked 'MultiDayStageSplitter\.split' -- app/lib -> 2 matches (multi_day_planner_screen.dart:78 in initState, :216 in build)`

#### PLAN-13 — `CONFIRMED` (20-verify-11.md), severitate `medium`
- **Locație:** `app/lib/routes/route_planner_screen.dart:486-502`, `app/lib/components/route_planner/route_alerts_banner.dart:64-121`, `app/lib/components/route_planner/route_alerts_banner.dart:242-246`
- **Notă verificator:** RoutePlannerScreen.build() recomputes analyzeSegments, _collectOrderedSpans, and classifyDualDifficulty on every widget rebuild (e.g. POI tap or UI state toggle), and RouteAlertsBanner.build() recomputes O(E*W) great-circle dry-stretch intervals on every rebuild including its own expand/collapse tap (worsened by unbounded _discoveredWaterById from PLAN-10). *(Quote check: PASS (app/lib/routes/route_planner_screen.dart:486-502, app/lib/components/route_planner/route_alerts_banner.dart:242-246); Guards: Checked RoutePlannerScreen.build() (486-502), _RouteAlertsBannerState.build() (264-270) and _collectAlerts() (193-261), where tapping the banner toggles _expanded via setState (line 292) and re-runs maxDryStretchMeters across all polyline edges and all waterPoints (O(E*W)).)*
- **Citat verbatim:**
```text
// route_planner_screen.dart:486-502
final intelligenceReport = state.segments.isNotEmpty
    ? RouteIntelligenceAnalyzer.analyzeSegments(
        state.segments,
        travelProfile: state.travelProfile,
        paceLevel: fitnessPace,
      )
    : null;
final orderedSpans = _collectOrderedSpans(state.orderedSegments);
final dualDifficulty =
    intelligenceReport != null && orderedSpans.isNotEmpty
    ? RouteSurfaceWaytypeAnalyzer.classifyDualDifficulty( ... )
    : null;

// route_alerts_banner.dart:242-246
if (widget.polylines.isNotEmpty) {
  final maxDryM = RouteAlertsBanner.maxDryStretchMeters(
    widget.polylines,
    widget.waterPoints,
  );
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'analyzeSegments\|maxDryStretchMeters' -- app/lib`
```text
app/lib/components/route_planner/route_alerts_banner.dart:64:  static double maxDryStretchMeters(
app/lib/components/route_planner/route_alerts_banner.dart:243:      final maxDryM = RouteAlertsBanner.maxDryStretchMeters(
app/lib/routes/route_planner_screen.dart:487:        ? RouteIntelligenceAnalyzer.analyzeSegments(
app/lib/util/route/route_intelligence_analyzer.dart:54:  static RouteIntelligenceReport analyzeSegments(
```
  - Verificare Faza 2: `git grep -n --untracked -w 'analyzeSegments\|maxDryStretchMeters' -- app/lib -> 4 matches (route_alerts_banner.dart:64, 243; route_planner_screen.dart:487; route_intelligence_analyzer.dart:54)`

#### PLAN-14 — `CONFIRMED` (20-verify-11.md), severitate `medium`
- **Locație:** `app/lib/services/planner_poi_service.dart:147-176`, `app/lib/services/planner_poi_service.dart:603-616`
- **Notă verificator:** PlannerPoiService._queryOverpassWithGridCache sequentially awaits _readCellCache across up to 36 disk JSON files per viewport query without an in-memory cell cache or Future.wait batching, and deduplicatePlannerPois runs an O(N^2) nested loop computing Haversine distance across same-category items. *(Quote check: PASS (app/lib/services/planner_poi_service.dart:147-169, 603-606); Guards: Checked PlannerPoiService._kMaxGridCellsPerQuery (36 at line 315), _queryOverpassWithGridCache (568-668), _readCellCache (699-735), and deduplicatePlannerPois (147-176). Only bundled Salvamont/peaks are cached in memory (_bundledBuckets); Overpass cells have no in-memory cache and are read sequentially in a nested for-loop.)*
- **Citat verbatim:**
```text
// planner_poi_service.dart:147-169
List<PlannerPoiItem> deduplicatePlannerPois(
  Iterable<PlannerPoiItem> items, {
  double maxDistanceM = 40.0,
}) {
  final kept = <PlannerPoiItem>[];

  for (final candidate in items) {
    var mergedIntoExisting = false;
    for (var i = 0; i < kept.length; i++) {
      final existing = kept[i];
      if (existing.category != candidate.category) continue;
      if (_haversineMeters( ... ) <= maxDistanceM) { ... }

// planner_poi_service.dart:603-616
for (var li = minLatCell; li <= maxLatCell; li++) {
  for (var lj = minLonCell; lj <= maxLonCell; lj++) {
    final cell = (li, lj);
    final cached = await _readCellCache(cell, now);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'deduplicatePlannerPois\|_readCellCache' -- app/lib`
```text
app/lib/services/planner_poi_service.dart:147:List<PlannerPoiItem> deduplicatePlannerPois(
app/lib/services/planner_poi_service.dart:557:    final deduped = deduplicatePlannerPois(combined);
app/lib/services/planner_poi_service.dart:606:        final cached = await _readCellCache(cell, now);
app/lib/services/planner_poi_service.dart:699:  Future<({List<PlannerPoiItem> items, bool isFresh})?> _readCellCache(
```
  - Verificare Faza 2: `git grep -n --untracked -w 'deduplicatePlannerPois\|_readCellCache' -- app/lib -> 4 matches (planner_poi_service.dart:147, 557, 606, 699)`

#### PLAN-15 — `CONFIRMED` (20-verify-11.md), severitate `medium`
- **Locație:** `app/lib/routes/route_planner_screen.dart:1311-1321`
- **Notă verificator:** _queryTrailViewForCurrentViewport serializes up to 10 HTTP awaits (fetchHighlights followed by fetchTrailView for each of up to 5 trail IDs) sequentially inside a for-loop instead of dispatching them concurrently via Future.wait. *(Quote check: PASS (app/lib/routes/route_planner_screen.dart:1311-1321); Guards: Checked _queryTrailViewForCurrentViewport (route_planner_screen.dart:1258-1345). After awaiting /search/trails, it sequentially awaits repo.fetchHighlights(trailId) and repo.fetchTrailView(trailId) inside a loop over trailIds.take(5) (up to 10 sequential awaits).)*
- **Citat verbatim:**
```text
// route_planner_screen.dart:1311-1321
for (final trailId in trailIds.take(5)) {
  if (!mounted || !_showTrailView || seq != _trailViewQuerySeq) return;
  final hlRes = await repo.fetchHighlights(trailId);
  for (final hl in hlRes.highlights) {
    highlightsById[hl.id] = hl;
  }
  final tvPhotos = await repo.fetchTrailView(trailId);
  for (final ph in tvPhotos) {
    photosById[ph.id] = ph;
  }
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'fetchTrailView' -- app/lib/routes/route_planner_screen.dart`
```text
app/lib/routes/route_planner_screen.dart:1317:        final tvPhotos = await repo.fetchTrailView(trailId);
```
  - Verificare Faza 2: `git grep -n --untracked 'fetchTrailView' -- app/lib/routes/route_planner_screen.dart -> 1 match (line 1317)`

#### PLAN-17 — `CONFIRMED` (20-verify-11.md), severitate `medium`
- **Locație:** `app/lib/provider/route_anchor_provider.dart:1432-1582`
- **Notă verificator:** deleteAnchor, reorderAnchors, deleteAllAnchors, and reverseRoute do not cancel in-flight segment route/height/trace-attributes requests or clean up the 4 segment bookkeeping maps via _cancelSegmentFetchesForKey / _cancelPendingSegmentFetches(), leaking active HTTP requests and stale map entries in a keepAlive provider. *(Quote check: PASS (app/lib/provider/route_anchor_provider.dart:1541-1553); Guards: Checked deleteAnchor (1432-1485), reorderAnchors (1493-1533), deleteAllAnchors (1541-1553), reverseRoute (1564-1582), _cancelPendingSegmentFetches (994-1011), and _cancelSegmentFetchesForKey (1294-1302). Although late responses for dropped keys no-op when writing to state.segments, Dio requests are never cancelled and _generation/_elevationGeneration/_traceAttrGeneration/_valhallaTypedSpansKeys retain stale entries on the keepAlive provider.)*
- **Citat verbatim:**
```text
// route_anchor_provider.dart:1541-1553
void deleteAllAnchors() {
  if (state.anchors.isEmpty && state.segments.isEmpty) return;

  _pushUndo();

  for (final token in _locationInFlight.values) {
    token.cancel();
  }
  _locationInFlight.clear();
  _locationGeneration.clear();

  state = state.copyWith(anchors: const [], segments: const []);
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_cancelPendingSegmentFetches\|_cancelSegmentFetchesForKey' -- app/lib`
```text
app/lib/provider/route_anchor_provider.dart:994:  void _cancelPendingSegmentFetches() {
app/lib/provider/route_anchor_provider.dart:1014:    _cancelPendingSegmentFetches();
app/lib/provider/route_anchor_provider.dart:1294:  void _cancelSegmentFetchesForKey(String key) {
app/lib/provider/route_anchor_provider.dart:1343:      _cancelSegmentFetchesForKey(oldKey);
app/lib/provider/route_anchor_provider.dart:1804:    _cancelPendingSegmentFetches();
app/lib/provider/route_anchor_provider.dart:1824:   
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w '_cancelPendingSegmentFetches\|_cancelSegmentFetchesForKey' -- app/lib -> 6 matches (994, 1014, 1294, 1343, 1804, 1824; none in deleteAnchor, reorderAnchors, deleteAllAnchors, or reverseRoute)`

#### PLAN-18 — `CONFIRMED` (20-verify-11.md), severitate `medium`
- **Locație:** `app/lib/util/route/segment.dart:127-150`, `app/lib/util/route/multi_day_stage_splitter.dart:1080-1102`, `app/lib/components/route_planner/route_alerts_banner.dart:123-168`, `app/lib/util/route/map_matcher.dart:500-525`
- **Notă verificator:** Identical equirectangular point-to-segment projection math (metersPerDegree = 111320.0, cosMidLat, abX/abY, apX/apY, clamped t) is duplicated across 4 owned route files (matching the §6 threshold of 3+ duplicated places for medium severity). *(Quote check: PASS (app/lib/util/route/segment.dart:127-137, app/lib/util/route/multi_day_stage_splitter.dart:1086-1096); Guards: Inspected all 4 cited sites (segment.dart:127-150, multi_day_stage_splitter.dart:1080-1102, route_alerts_banner.dart:123-168, map_matcher.dart:493-525) and listed app/lib/util/geo/ (no shared point-to-segment projection helper exists).)*
- **Citat verbatim:**
```text
// segment.dart:127-137
Geographic _closestPointOnSegment(Geographic a, Geographic b, Geographic p) {
  const metersPerDegree = 111320.0;
  final midLatRad = ((a.lat + b.lat) / 2.0) * math.pi / 180.0;
  final cosMidLat = math.cos(midLatRad);

  final abX = (b.lon - a.lon) * metersPerDegree * cosMidLat;
  final abY = (b.lat - a.lat) * metersPerDegree;
  final apX = (p.lon - a.lon) * metersPerDegree * cosMidLat;
  final apY = (p.lat - a.lat) * metersPerDegree;

// multi_day_stage_splitter.dart:1086-1096
const metersPerDegree = 111320.0;
final cosMidLat = math.max(
  0.05,
  math.cos(((a.lat + b.lat) * 0.5) * math.pi / 180.0),
);
final abX = (b.lon - a.lon) * metersPerDegree * cosMidLat;
final abY = (b.lat - a.lat) * metersPerDegree;
final apX = (pLon - a.lon) * metersPerDegree * cosMidLat;
final apY = (pLat - a.lat) * metersPerDegree;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked '111320' -- app/lib/util/route app/lib/components/route_planner`
```text
app/lib/components/route_planner/route_alerts_banner.dart:130:    const metersPerDegree = 111320.0;
app/lib/util/route/map_matcher.dart:493:    const metersPerDegree = 111320.0;
app/lib/util/route/multi_day_stage_splitter.dart:1086:    const metersPerDegree = 111320.0;
app/lib/util/route/segment.dart:128:  const metersPerDegree = 111320.0;
app/lib/util/route/track_position_matcher.dart:62:  static const double _kMetersPerDegree = 111320.0;
app/lib/util/route/trail_auto_matcher.dart:55:    const 
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked '111320' -- app/lib/util/route app/lib/components/route_planner -> 7 matches (including all 4 cited sites: route_alerts_banner.dart:130, map_matcher.dart:493, multi_day_stage_splitter.dart:1086, segment.dart:128)`

#### PLAN-19 — `CONFIRMED` (20-verify-12.md), severitate `medium`
- **Locație:** `app/lib/util/route/route_intelligence_analyzer.dart:241-250`, `app/lib/util/route/multi_day_stage_splitter.dart:726-739`, `app/lib/util/route/trip_assistant_scorer.dart:506-538`, `app/lib/util/route/valhalla.dart:22-45`
- **Notă verificator:** Verified across all four files: three different pedestrian horizontal speeds (4.5, 4.8, 5.1 km/h), two different cycling speeds (15.0, 18.0 km/h), inconsistent descent handling, and direct duplication of the Naismith/Munter calculation between RouteIntelligenceAnalyzer and MultiDayStageSplitter. *(Quote check: PASS (app/lib/util/route/route_intelligence_analyzer.dart:243-248, app/lib/util/route/multi_day_stage_splitter.dart:733-736, app/lib/util/route/trip_assistant_scorer.dart:531-534); Guards: Checked route_intelligence_analyzer.dart:235-255, multi_day_stage_splitter.dart:726-739, trip_assistant_scorer.dart:233-240,506-538, valhalla.dart:14-45, and route_anchor_provider.dart:111-164. Note valhalla.dart:22-45 intentionally mirrors Valhalla server-side flat walking/cycling speed (5.1 / 18.0 km/h) when a segment has no Valhalla duration, but route_anchor_provider uses it directly for ElevationTab ETA while trip_assistant_scorer:521 adds +gain/600 on top of it (and uses 4.8 km/h when only trail.distance exists, with no descent term), and route_intelligence_analyzer/multi_day_stage_splitter duplicate 4.5 km/h + gain/600 + loss/1800 (and route_intelligence_analyzer:242 comment says 1200 m/h descent while code uses 1800.0).)*
- **Citat verbatim:**
```text
// route_intelligence_analyzer.dart:243-249
final flatSpeedMps = isCycling ? 15.0 * 1000 / 3600 : 4.5 * 1000 / 3600;
final horizSec = effectiveDistM / flatSpeedMps;
final vertClimbSec = isCycling
    ? (gainM / 900.0) * 3600.0
    : (gainM / 600.0) * 3600.0;
final vertDescentSec = isCycling ? 0.0 : (lossM / 1800.0) * 3600.0;

// multi_day_stage_splitter.dart:733-738
const flatSpeedMps = 4.5 * 1000 / 3600;
final horizSec = distanceM / flatSpeedMps;
final vertClimbSec = (elevationGainM / 600.0) * 3600.0;
final vertDescentSec = (elevationLossM / 1800.0) * 3600.0;

// trip_assistant_scorer.dart:521-535
final flatSec = trail.distance / (4.8 * 1000.0 / 3600.0);
final climbSec = trail.elevationGain > 0
    ? (trail.elevationGain / 600.0) * 3600.0
    : 0.0;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked '600\.0\|1800\.0' -- app/lib/util/route`
```text
app/lib/util/route/multi_day_stage_splitter.dart:735:    final vertClimbSec = (elevationGainM / 600.0) * 3600.0;
app/lib/util/route/multi_day_stage_splitter.dart:736:    final vertDescentSec = (elevationLossM / 1800.0) * 3600.0;
app/lib/util/route/route_intelligence_analyzer.dart:247:          : (gainM / 600.0) * 3600.0;
app/lib/util/route/route_intelligence_analyzer.dart:248:      final vertDescentSec = isCycling ? 0.0 : (lossM / 1800.0) * 3600.0;
app/lib/util/route/trip_assistant_scorer.dart:5
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked '600\.0\|1800\.0' -- app/lib/util/route -> matches multi_day_stage_splitter.dart:735-736, route_intelligence_analyzer.dart:52,246-248, trip_assistant_scorer.dart:526,531,533`

#### PLAN-20 — `CONFIRMED` (20-verify-12.md), severitate `medium`
- **Locație:** `app/lib/util/route/trip_assistant_scorer.dart:671-681`, `app/lib/routes/multi_day_planner_screen.dart:113-127`
- **Notă verificator:** Verbatim duplication of the 7-line Romanian diacritic folding chain in TripAssistantScorer and MultiDayPlannerScreen, and in fact duplicated across 5+ files in app/lib (3+ duplicated places -> medium severity). *(Quote check: PASS (app/lib/util/route/trip_assistant_scorer.dart:671-681, app/lib/routes/multi_day_planner_screen.dart:113-122); Guards: Inspected all 6 files in app/lib. rescue_coordinates.dart:77 exports stripRomanianDiacritics (which also strips uppercase and non-ASCII), while the other 5 sites duplicate the identical 7-line lowercase .replaceAll('ă','a')..replaceAll('ţ','t') chain.)*
- **Citat verbatim:**
```text
// trip_assistant_scorer.dart:671-681
static String _stripDiacritics(String input) {
  return input
      .toLowerCase()
      .replaceAll('ă', 'a')
      .replaceAll('â', 'a')
      .replaceAll('î', 'i')
      .replaceAll('ș', 's')
      .replaceAll('ş', 's')
      .replaceAll('ț', 't')
      .replaceAll('ţ', 't');
}

// multi_day_planner_screen.dart:113-123
String _slugify(String raw) {
  final ascii = WatchGpxExporter.sanitizeTrackName(raw)
      .toLowerCase()
      .replaceAll('ă', 'a')
      .replaceAll('â', 'a')
      .replaceAll('î', 'i')
      .replaceAll('ș', 's')
      .replaceAll('ş', 's')
      .replaceAll('ț', 't')
      .replaceAll('ţ', 't')
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked "replaceAll('ă'" -- app/lib`
```text
app/lib/routes/multi_day_planner_screen.dart:116:        .replaceAll('ă', 'a')
app/lib/routes/settings_offline_regions_screen.dart:1320:      .replaceAll('ă', 'a')
app/lib/services/massif_offline_pack_service.dart:71:      .replaceAll('ă', 'a')
app/lib/util/emergency/rescue_coordinates.dart:79:      .replaceAll('ă', 'a')
app/lib/util/gpx/watch_gpx_exporter.dart:36:        .replaceAll('ă', 'a')
app/lib/util/route/trip_assistant_scorer.dart:674:        .replaceAll('ă', 'a')
```
  - Verificare Faza 2: `git grep -n --untracked "replaceAll('ă'" -- app/lib -> 6 matches: multi_day_planner_screen.dart:116, settings_offline_regions_screen.dart:1320, massif_offline_pack_service.dart:71, rescue_coordinates.dart:79, watch_gpx_exporter.dart:36, trip_assistant_scorer.dart:674`

#### PLAN-21 — `CONFIRMED` (20-verify-12.md), severitate `medium`
- **Locație:** `app/lib/components/route_planner/travel_profile_sheet.dart:40-53`, `app/lib/components/route_planner/settings_tab.dart:383-395`
- **Notă verificator:** showTravelProfileSheet is used in production entry points (new_hike_actions, map_screen) and renders hardcoded English bucket.label/bucket.description instead of bucket.localizedLabel(l10n)/bucket.localizedDescription(l10n) already implemented in RouteTravelBucketData and used by SettingsTab. *(Quote check: PASS (app/lib/components/route_planner/travel_profile_sheet.dart:41-50, app/lib/components/route_planner/settings_tab.dart:383-391); Guards: Checked travel_profile_sheet.dart:14-61, route_travel_bucket.dart:41-107, callers of showTravelProfileSheet (new_hike_actions.dart:34,109, map_screen.dart:1693), and travel_profile_sheet_test.dart:54-127 (note widget tests wrap MaterialApp without localizationsDelegates, so AppLocalizations.of(context) may be null in headless tests).)*
- **Citat verbatim:**
```text
// travel_profile_sheet.dart:41-52
for (final bucket in RouteTravelBucket.values) ...[
  _TravelProfileCard(
    icon: bucketIcon(
      bucket,
      categories,
      ref.watch(subcategoryProvider),
    ),
    title: bucket.label,
    description: bucket.description,
    onTap: () => Navigator.pop(context, bucket),
  ),

// settings_tab.dart:383-395
Text(
  bucket.localizedLabel(l10n),
  ...
),
const SizedBox(height: 4),
Text(
  bucket.localizedDescription(l10n),
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'localizedLabel\|localizedDescription' -- app/lib`
```text
app/lib/components/route_planner/settings_tab.dart:384:                      bucket.localizedLabel(l10n),
app/lib/components/route_planner/settings_tab.dart:391:                      bucket.localizedDescription(l10n),
app/lib/models/route_travel_bucket.dart:75:  String localizedLabel(AppLocalizations l10n) {
app/lib/models/route_travel_bucket.dart:92:  String localizedDescription(AppLocalizations l10n) {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'localizedLabel\|localizedDescription' -- app -> only called in settings_tab.dart:384,391, defined in route_travel_bucket.dart:75,92, and tested in fitness_pace_test.dart`

#### SAFE-01 — `CONFIRMED` (20-verify-13.md), severitate `medium`
- **Locație:** `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:443-459`, `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:480-489`, `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:667-685`
- **Notă verificator:** When armStationaryWakeInternal falls back to wakeSentinelMode with accelRegistered == false (e.g., requestTriggerSensor returns false or accel was not yet registered without significantMotionSensor), it registers accel without BATCH_REPORT_LATENCY_US. On step_wake, wakeSentinelMode clears without unregistering, so subsequent startStepMonitoringInternal() skips registration because accelRegistered is still true, leaving accel unbatched. Downgraded from high to medium per §6 rubric: rare-device/trigger-failure fallback causing state desync and battery waste rather than normal-use bug, O(n) GPS work, or lost SOS. *(Quote check: PASS (app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:449-458,480-487,670-680); Guards: Checked navigation_screen.dart:767-771 (state != stationaryCabanaSleep calls _motionChannel.startStepMonitoring()); checked significantTriggerListener (line 218 calls startStepMonitoringInternal() after sigMotionArmed resets accelRegistered=false at line 468); checked BATCH_REPORT_LATENCY_US = 5_000_000 at line 935)*
- **Citat verbatim:**
```text
// MountainMotionPlugin.kt:449-458
        val accel = accelSensor ?: return false
        if (!accelRegistered) {
            accelRegistered = sm.registerListener(
                this,
                accel,
                SensorManager.SENSOR_DELAY_NORMAL,
                BATCH_REPORT_LATENCY_US,
            )
        }
        return accelRegistered
// MountainMotionPlugin.kt:480-487
        val accel = accelSensor ?: return false
        if (!accelRegistered) {
            accelRegistered = sm.registerListener(
                this,
                accel,
                SensorManager.SENSOR_DELAY_NORMAL,
            )
        }
// MountainMotionPlugin.kt:670-680
                if (consecutiveImpactSamples >= 2) {
                    wakeSentinelMode = false
                    consecutiveImpactSamples = 0
                    emitOnMain(
                        mapOf(
                            "kind" to "step_wake",
                            "stepBandVariance" to (linear * linear),
                            "isMovingHardware" to true,
                        ),
                    )
                }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'accelRegistered' -- app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt`
```text
app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:95:    private var accelRegistered = false
app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:450:        if (!accelRegistered) {
app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:451:            accelRegistered = sm.registerListener(
app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:481:        if (!accelRegistered) {
ap
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'accelRegistered' -- app web db plugins scripts .github Makefile -> only MountainMotionPlugin.kt:95,450,451,458,481,482,488,636,638; unregisterAccelSafe (lines 635-640) is called only in armStationaryWakeInternal (when significantMotionSensor != null, line 468) and stopAllInternal (line 494)`

#### SAFE-02 — `CONFIRMED` (20-verify-13.md), severitate `medium`
- **Locație:** `app/lib/services/ble/sos_crypto_and_outbox.dart:1659-1664`, `app/lib/services/ble/sos_crypto_and_outbox.dart:1751-1763`
- **Notă verificator:** Verbatim quotes and search proof confirmed; concrete path via incoming PKT_SOS_RESOLVED for unknown clientSosId bypasses the kRelayQueueMax = 200 cap. Severity medium per §6 rubric. *(Quote check: PASS (app/lib/services/ble/sos_crypto_and_outbox.dart:1661-1664,1751-1762); Guards: Checked navigation_screen.dart:3707-3732 (_onBleSosResolvedReceived calls applyVerifiedResolution without expectedClaimHashHex) and ble_mesh_engine.dart:1183-1189; checked sos_mule_hold_test.dart (only tests upsertRelayedAlert eviction). When existing == null and expectedClaimHashHex == null, applyVerifiedResolution skips claim-hash verification and inserts directly into _relayById, bypassing kRelayQueueMax = 200 until 6h expiry.)*
- **Citat verbatim:**
```text
// upsertRelayedAlert (1661-1664):
    if (!_makeRelayRoom()) return null;
    _relayById[normId] = created;
    await _persist();
    return created;
// applyVerifiedResolution (1751-1763):
    } else {
      _relayById[normId] = RelayedSosEntry(
        clientSosId: normId,
        sosClaimHash: derivedHash,
        status: 'resolved',
        sosClaimSecret: normSecret,
        lat: 0.0,
        lon: 0.0,
        packetEpochSec: resolvedEpochSec,
        receivedAtEpochSec: nowSec,
      );
    }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_makeRelayRoom' -- app/lib/services/ble/sos_crypto_and_outbox.dart`
```text
app/lib/services/ble/sos_crypto_and_outbox.dart:1661:    if (!_makeRelayRoom()) return null;
app/lib/services/ble/sos_crypto_and_outbox.dart:1684:  bool _makeRelayRoom() {
```
  - Verificare Faza 2: `git grep -n --untracked -w '_makeRelayRoom' -- app web db plugins scripts .github Makefile -> only sos_crypto_and_outbox.dart:1660,1661,1684; applyVerifiedResolution (lines 1716-1765) writes _relayById[normId] at line 1752 without calling _makeRelayRoom()`

#### SAFE-03 — `CONFIRMED` (20-verify-13.md), severitate `medium`
- **Locație:** `app/lib/services/ble/sos_crypto_and_outbox.dart:1-1883`
- **Notă verificator:** 1883-line safety-critical SOS god file mixing crypto, data models, atomic disk I/O, and relay queue eviction; medium per §6 rubric. *(Quote check: PASS (app/lib/services/ble/sos_crypto_and_outbox.dart:193,274,824,1822); Guards: Verified file mixes SosOriginCredentials/Lamport crypto (lines 14-270), 4 model classes (lines 272-817), disk store SosOutboxAndRelayStore (lines 824-1820), and JSON coercers (lines 1822-1883); houses both SAFE-02 and SAFE-08)*
- **Citat verbatim:**
```text
// sos_crypto_and_outbox.dart:193-194 (crypto)
class SosOriginCredentials {
// sos_crypto_and_outbox.dart:274 (models)
class PendingMySosEntry {
// sos_crypto_and_outbox.dart:824 (disk store)
class SosOutboxAndRelayStore {
// sos_crypto_and_outbox.dart:1822 (JSON coercers)
String? _optStr(Object? raw) {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/services/ble/sos_crypto_and_outbox.dart`
```text
1883 app/lib/services/ble/sos_crypto_and_outbox.dart
```
  - Verificare Faza 2: `wc -l app/lib/services/ble/sos_crypto_and_outbox.dart -> 1883 lines`

#### SAFE-04 — `CONFIRMED` (20-verify-13.md), severitate `medium`
- **Locație:** `app/lib/components/navigation/sos_banner_and_dialog.dart:1-1750`
- **Notă verificator:** 1750-line SOS UI god file bundling distinct dialogs, banners, and shared primitives; medium per §6 rubric. *(Quote check: PASS (app/lib/components/navigation/sos_banner_and_dialog.dart:167,667,991,1304); Guards: Verified file combines SOS trigger dialog, floating SOS button, nearest Salvamont card, shared coords/phone blocks, and both active and responder banners; houses 4 open-coded distance formatters (SAFE-07))*
- **Citat verbatim:**
```text
// sos_banner_and_dialog.dart:167 (trigger dialog)
class SosTriggerDialog extends StatefulWidget {
// sos_banner_and_dialog.dart:667 (shared active-coords block)
class SosActiveCoordsBlock extends StatefulWidget {
// sos_banner_and_dialog.dart:991 (owner banner)
class MyActiveSosBanner extends StatelessWidget {
// sos_banner_and_dialog.dart:1304 (responder banner)
class NearbySosResponderBanner extends StatelessWidget {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/components/navigation/sos_banner_and_dialog.dart`
```text
1750 app/lib/components/navigation/sos_banner_and_dialog.dart
```
  - Verificare Faza 2: `wc -l app/lib/components/navigation/sos_banner_and_dialog.dart -> 1750 lines`

#### SAFE-05 — `CONFIRMED` (20-verify-13.md), severitate `medium`
- **Locație:** `app/lib/services/sos/sos_controller.dart:17-79`, `app/lib/services/sos/sos_controller.dart:140-1472`
- **Notă verificator:** 1472-line SOS state-machine god file combining Riverpod wiring with concurrency lanes, timers, and network/BLE orchestration; medium per §6 rubric. *(Quote check: PASS (app/lib/services/sos/sos_controller.dart:22,59,140); Guards: Verified file combines 6 top-level Riverpod providers (lines 22-79), MySosState (lines 81-118), and MySosController dual-lane FSM, polling, HTTP/BLE keepalives, and BLE ack handling (lines 140-1472))*
- **Citat verbatim:**
```text
// sos_controller.dart:22-59
final sosOutboxProvider = Provider<SosOutboxAndRelayStore>((ref) {
...
final sosSenderProvider = Provider<SosSender>((ref) {
// sos_controller.dart:140
class MySosController extends Notifier<MySosState> {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/services/sos/sos_controller.dart`
```text
1472 app/lib/services/sos/sos_controller.dart
```
  - Verificare Faza 2: `wc -l app/lib/services/sos/sos_controller.dart -> 1472 lines; git grep confirmed _pollOp (1147), _keepaliveOp (1183), _bleKeepaliveOp (1243), applyBleAck (1428), cancel (590)`

#### SAFE-07 — `CONFIRMED` (20-verify-13.md), severitate `medium`
- **Locație:** `app/lib/components/navigation/sos_banner_and_dialog.dart:1142-1146`, `app/lib/components/navigation/sos_banner_and_dialog.dart:1339-1343`, `app/lib/components/navigation/sos_banner_and_dialog.dart:1535-1537`, `app/lib/components/navigation/sos_banner_and_dialog.dart:1602-1602`, `app/lib/services/sos/incoming_sos_bus.dart:309-312`, `app/lib/util/format.dart:42-64`
- **Notă verificator:** 5 duplicated distance formatters across SOS UI/bus alongside util/format.dart:formatDistance with decimal-precision, locale, and finite-guard drift; medium per §6 rubric (3+ duplicated places). *(Quote check: PASS (app/lib/components/navigation/sos_banner_and_dialog.dart:1142-1146,1339-1343,1535-1537,1602; app/lib/services/sos/incoming_sos_bus.dart:309-312; app/lib/util/format.dart:42-56); Guards: Checked formatSosDistance callers (incoming_sos_screen.dart:351, trail_live_service.dart:211, incoming_sos_bus_test.dart:232-235); note formatSosDistance uses locale-aware NumberFormat('0.0', localeName) whereas the 4 inline copies hardcode toStringAsFixed(1)/(2) and 3 omit isFinite guards)*
- **Citat verbatim:**
```text
// sos_banner_and_dialog.dart:1142-1146
        final distText = (distM != null && distM > 0)
            ? (distM >= 1000
                  ? '${(distM / 1000.0).toStringAsFixed(1)} km'
                  : '${distM.round()} m')
            : null;
// sos_banner_and_dialog.dart:1339-1343
    final distLabel = (effectiveDistM != null && effectiveDistM.isFinite)
        ? (effectiveDistM >= 1000
              ? '${(effectiveDistM / 1000.0).toStringAsFixed(2)} km'
              : '${effectiveDistM.round()} m')
        : null;
// sos_banner_and_dialog.dart:1535-1537
    final distStr = primary.distanceM >= 1000
        ? '${(primary.distanceM / 1000.0).toStringAsFixed(1)} km'
        : '${primary.distanceM.round()} m';
// incoming_sos_bus.dart:309-312
String formatSosDistance(double meters, String localeName) {
  if (meters < 1000) return '${meters.round()} m';
  return '${NumberFormat('0.0', localeName).format(meters / 1000.0)} km';
}
// util/format.dart:42-56
String formatDistance(
  double? meters, {
  String unit = 'metric',
  int fractionDigits = 2,
}) {
  if (meters == null) {
    return "-";
  }
  if (unit == "metric") {
    if (meters >= 1000) {
      return "${(meters / 1000).toStringAsFixed(fractionDigits)} km";
    } else {
      return meters % 1 == 0 ? "${meters.toInt()} m" : "${meters.round()} m";
    }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'toStringAsFixed\([12]\).*km|formatSosDistance' -- app/lib/components/navigation/sos_banner_and_dialog.dart app/lib/services/sos/incoming_sos_bus.dart`
```text
app/lib/components/navigation/sos_banner_and_dialog.dart:1144:                  ? '${(distM / 1000.0).toStringAsFixed(1)} km'
app/lib/components/navigation/sos_banner_and_dialog.dart:1341:              ? '${(effectiveDistM / 1000.0).toStringAsFixed(2)} km'
app/lib/components/navigation/sos_banner_and_dialog.dart:1536:        ? '${(primary.distanceM / 1000.0).toStringAsFixed(1)} km'
app/lib/components/navigation/sos_banner_and_dialog.dart:1602:                    '${resolution.nearestRefuge!.poin
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -E 'toStringAsFixed\([12]\).*km|formatSosDistance' -- app/lib/components/navigation/sos_banner_and_dialog.dart app/lib/services/sos/incoming_sos_bus.dart -> exact 5 matches (4 inline in sos_banner_and_dialog.dart:1144,1341,1536,1602 + formatSosDistance at incoming_sos_bus.dart:309)`

#### SAFE-08 — `CONFIRMED` (20-verify-13.md), severitate `medium`
- **Locație:** `app/lib/services/ble/sos_crypto_and_outbox.dart:1092-1117`, `app/lib/services/ble/sos_crypto_and_outbox.dart:1340-1373`, `app/lib/services/outbox/live_outbox_store.dart:574-617`, `app/lib/services/group_session_store.dart:225-237`
- **Notă verificator:** Atomic temp-file+rename and corrupt-file quarantine logic duplicated across 3+ persistence stores; medium per §6 rubric. *(Quote check: PASS (app/lib/services/ble/sos_crypto_and_outbox.dart:1342-1345,1363-1366; app/lib/services/outbox/live_outbox_store.dart:579-586; app/lib/services/group_session_store.dart:231-234); Guards: Inspected all 4 cited blocks plus both 26-line _quarantine implementations; nearly identical atomic write-tmp-rename and .corrupt quarantine logic)*
- **Citat verbatim:**
```text
// sos_crypto_and_outbox.dart:1342-1345 (async)
        await file.parent.create(recursive: true);
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(jsonEncode(_snapshotPayload()), flush: true);
        await tmp.rename(file.path);
// sos_crypto_and_outbox.dart:1363-1366 (sync)
      file.parent.createSync(recursive: true);
      final tmp = File('${file.path}.tmps');
      tmp.writeAsStringSync(jsonEncode(_snapshotPayload()), flush: true);
      tmp.renameSync(file.path);
// live_outbox_store.dart:579-586
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      final payload = jsonEncode(<String, dynamic>{
        'version': 1,
        'items': _items.map((e) => e.toJson()).toList(growable: false),
      });
      await tmp.writeAsString(payload, flush: true);
      await tmp.rename(file.path);
// group_session_store.dart:231-234
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(json), flush: true);
      await tmp.rename(file.path);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'writeAsString.*flush: true' -- app/lib/services/ble app/lib/services/outbox app/lib/services/group_session_store.dart`
```text
app/lib/services/ble/sos_crypto_and_outbox.dart:1344:          await tmp.writeAsString(jsonEncode(_snapshotPayload()), flush: true);
app/lib/services/group_session_store.dart:233:      await tmp.writeAsString(jsonEncode(json), flush: true);
app/lib/services/outbox/live_outbox_store.dart:585:      await tmp.writeAsString(payload, flush: true);
```
  - Verificare Faza 2: `git grep -n --untracked -E 'writeAsString.*flush: true' -- app web db plugins scripts .github Makefile -> 18 matches including sos_crypto_and_outbox.dart:1344,1365, group_session_store.dart:233, live_outbox_store.dart:585 (plus nav_session_persistence.dart:700, planner_poi_service.dart:754, route_weather_timeline_service.dart:992, trail_highlights_repository.dart:281, trail_live_service.dart:505, trail_nearby_places_service.dart:904); _quarantine duplicated at sos_crypto_and_outbox.dart:1092-1117 and live_outbox_store.dart:592-617`

#### TRAIL-02 — `PARTLY` (20-verify-15.md), severitate `medium`
- **Locație:** `app/lib/routes/trail_filter_screen.dart:108-127`, `app/lib/util/trail/filter.dart:58-67`
- **Parte exclusă la verificare:** Claim that _matchesTrailSearchFilter diverges on offlineOnly: TrailFilterScreen does not expose an offlineOnly toggle, TrailSearchResult carries no downloaded-trail flag, and mapTrailSearchProvider already applies offlineOnly on the server.
- **Notă verificator:** Category/subcategory filtering in _matchesTrailSearchFilter genuinely ignores subcategory narrowing whenever a parent category is also selected, causing stale live counts on the Apply button before the server search resolves (or in allTrails tests). Downgraded to medium because mapTrailSearchProvider re-queries Meilisearch with toFilterText() and offlineOnly is not controlled on this screen. *(Quote check: PASS (app/lib/routes/trail_filter_screen.dart:109-117; app/lib/util/trail/filter.dart:58-65); Guards: Checked TrailFilterScreen UI (trail_filter_screen.dart:294-337), TrailSearchResult (global_search_models.dart:22-119), and MapTrailSearch (map_trail_search_provider.dart:51-58, 102-170). Subcategories are only rendered when their parent category is selected, so f.category always contains the parent whenever a subcategory is selected, breaking _matchesTrailSearchFilter during the 400ms search debounce/in-flight window or when widget.allTrails is passed. However, TrailFilterScreen has no offlineOnly control, TrailSearchResult has no offline flag (isLocal => false), and mapTrailSearchProvider already enforces offlineOnly server-side via offlineTrailIdsForMapSearch -> toFilterText().)*
- **Citat verbatim:**
```text
// app/lib/routes/trail_filter_screen.dart:109-117
if (filter.category.isNotEmpty || filter.subcategory.isNotEmpty) {
  final catIds = filter.category.map((c) => c.id).toSet();
  final subIds = filter.subcategory.map((s) => s.id).toSet();
  final matchesCat =
      trail.categoryId != null && catIds.contains(trail.categoryId);
  final matchesSub =
      trail.subcategoryId != null && subIds.contains(trail.subcategoryId);
  if (!matchesCat && !matchesSub) return false;
}

// app/lib/util/trail/filter.dart:58-65
final selectedSubcategoryParentIds = filter.subcategory
    .map((s) => s.category)
    .toSet();
final categoryIdsWithoutSub = filter.category
    .where((c) => !selectedSubcategoryParentIds.contains(c.id))
    .map((c) => c.id)
    .toSet();
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -A 10 'selectedSubCategoryParentIds' -- app/lib/models/trail.dart`
```text
app/lib/models/trail.dart:453-454: toFilterText() also excludes parent category IDs when any of their subcategories are selected.
```
  - Verificare Faza 2: `git grep -n --untracked -A 10 'selectedSubCategoryParentIds' -- app/lib/models/trail.dart -> lines 453-470 exclude parent category IDs from category_id IN [...] when any of their subcategories are selected, matching applyTrailFilter at filter.dart:58-67.`

#### TRAIL-03 — `CONFIRMED` (20-verify-15.md), severitate `medium`
- **Locație:** `app/lib/components/trail/trail_quick_filter_bar.dart:551-568`
- **Notă verificator:** Copy-paste bug from _showDistanceSheet leaves 'Distance' as the modal header for the Elevation filter sheet in normal use. Medium rather than high because filtering behavior and slider values remain intact. *(Quote check: PASS (app/lib/components/trail/trail_quick_filter_bar.dart:551-568); Guards: Checked TrailQuickFilterBar callers (library_trail_list.dart:218, profile_trail_map_screen.dart:924, profile_trail_screen.dart:113) and ARB keys (app_en.arb:146-148 has elevation_gain/elevation_loss). Sliders still mutate elevationGainMin/Max and elevationLossMin/Max correctly; only the modal header text is wrong.)*
- **Citat verbatim:**
```text
// app/lib/components/trail/trail_quick_filter_bar.dart:551-568
Row(
  mainAxisAlignment: MainAxisAlignment.spaceBetween,
  children: [
    Text(
      l10n.distance,
      style: Theme.of(context).textTheme.titleMedium,
    ),
    IconButton(
      onPressed: () => Navigator.of(context).pop(),
      icon: FaIcon(FontAwesomeIcons.xmark, size: 18),
    ),
  ],
),
const SizedBox(height: 12),
Text(
  l10n.elevation_gain,
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read app/lib/components/trail/trail_quick_filter_bar.dart:518-570`
```text
Line 555 renders l10n.distance inside _showElevationSheet while lines 566 and 595 render elevationGain and elevationLoss sliders.
```
  - Verificare Faza 2: `Read app/lib/components/trail/trail_quick_filter_bar.dart:518-630, 1117-1124 -> _showElevationSheet renders l10n.distance at line 555 as the sheet title while lines 566 and 595 render elevation_gain and elevation_loss sliders and line 1118 labels the chip l10n.elevation_gain.`

#### TRAIL-04 — `CONFIRMED` (20-verify-15.md), severitate `medium`
- **Locație:** `app/lib/routes/tour_done_screen.dart:57-118`, `app/lib/routes/tour_done_screen.dart:319-347`, `app/lib/routes/tour_done_screen.dart:460-477`, `app/lib/routes/tour_done_screen.dart:626-638`, `app/lib/util/tour/tour_peak.dart:85-101`
- **Notă verificator:** Confirmed UI-isolate DB table load, duplicate GPX XML parsing, and duplicate synchronous file reads + EXIF parsing on TourDoneScreen. Medium rather than high as it is a screen-entry/photo-pick jank issue rather than per-GPS-fix O(n) work or a functional bug. *(Quote check: PASS (app/lib/routes/tour_done_screen.dart:58, 104, 464-466, 629-632); Guards: Checked bounding-box prefilter at tour_done_screen.dart:88-102 (skips non-overlapping GPX parsing, but getAll() still materializes all TrailEntity rows including gpxData on the UI isolate) and extractTourPhotoExif at photo_window.dart:152-185 (async wrapper around in-isolate readExifFromBytes).)*
- **Citat verbatim:**
```text
// app/lib/routes/tour_done_screen.dart:58, 104
final allRows = store.box<TrailEntity>().getAll();
...
final gpx = parseGpxSafely(entity.gpxData!);

// app/lib/routes/tour_done_screen.dart:464-466 & 629-632
if (ioFile.existsSync()) {
  return ioFile.readAsBytesSync();
}
...
final exif = await extractTourPhotoExif(bytes);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read app/lib/routes/tour_done_screen.dart:56-127, 319-347, 460-477, 624-640 and app/lib/util/tour/tour_peak.dart:85-101`
```text
initState calls _parseTrackPoints() (parseGpxSafely) then _resolvePeak() -> findTourPeakForGpxData(_effectiveGpxData) which calls parseGpxSafely again; _resolveAutoMatch calls store.box<TrailEntity>().getAll() + parseGpxSafely per overlapping trail; _onAddPhotos and _scanHighlightProposals each call readAsBytesSync + readExifFromBytes twice for every picked photo.
```
  - Verificare Faza 2: `Read tour_done_screen.dart:56-127, 319-347, 460-477, 624-640 and tour_peak.dart:85-101 -> initState parses GPX via parseGpxSafely in _parseTrackPoints(), then _resolvePeak() calls findTourPeakForGpxData which re-parses the same XML; _resolveAutoMatch() calls store.box<TrailEntity>().getAll() and parseGpxSafely per overlapping candidate on the UI isolate; _onAddPhotos() and _scanHighlightProposals() each call readAsBytesSync() and extractTourPhotoExif() (readExifFromBytes) on the UI isolate.`

#### TRAIL-05 — `CONFIRMED` (20-verify-15.md), severitate `medium`
- **Locație:** `app/lib/routes/trail_detail_map_screen.dart:331-338`, `app/lib/routes/trail_detail_map_screen.dart:356-364`
- **Notă verificator:** Every build while TrailView is active schedules GeoJSON reconstruction and GPX segment slicing on the UI isolate, and every map tap re-walks GPX via buildRawTrackPoints. Downgraded to medium because TrailViewLayer.update guards native MapLibre updates and the work only occurs when TrailView is toggled on or the map is tapped. *(Quote check: PASS (app/lib/routes/trail_detail_map_screen.dart:331-338, 356-363); Guards: Checked TrailViewLayer.update (trail_view_layer.dart:230-245): it compares built GeoJSON strings against _lastPointsJson/_lastSegmentsJson and skips native style.updateGeoJsonSource when unchanged, preventing redundant MapLibre native calls, but buildPointsGeoJson and buildSegmentsGeoJson (full GPX walk + JSON encode) still execute on every flyover frame.)*
- **Citat verbatim:**
```text
// app/lib/routes/trail_detail_map_screen.dart:331-338
if (canShowTrailView && _showTrailView) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_showTrailView) return;
    unawaited(
      _syncTrailViewLayer(trail, trailViewPhotos, trailHighlights),
    );
  });
}
// app/lib/routes/trail_detail_map_screen.dart:356-363
final gpx = trail.expand?.gpx;
if (gpx == null) return;
final rawPoints = buildRawTrackPoints(gpx);
final hit = nearestPointAlongTrack(
  rawPoints,
  lat: point.lat,
  lon: point.lon,
);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read app/lib/routes/trail_detail_map_screen.dart:134-152, 331-380`
```text
Flyover frames and elevation scrub callbacks call setState(), triggering _buildMap(), which unconditionally schedules _syncTrailViewLayer when _showTrailView is true; map onTap calls buildRawTrackPoints(gpx) synchronously on every tap.
```
  - Verificare Faza 2: `Read trail_detail_map_screen.dart:134-152, 176-193, 331-380 and trail_view_layer.dart:220-245 -> flyover frames and scrub callbacks call setState(), rebuilding _buildMap(), which schedules _syncTrailViewLayer via addPostFrameCallback on every build when _showTrailView is true; map onTap calls buildRawTrackPoints(gpx) synchronously on every tap.`

#### TRAIL-07 — `CONFIRMED` (20-verify-15.md), severitate `medium`
- **Locație:** `app/lib/routes/trail_create_screen.dart:90-94`, `app/lib/routes/trail_create_screen.dart:1344-1345`, `app/lib/routes/trail_create_screen.dart:1370-1391`
- **Notă verificator:** Desynced redundant state (_originalTrail vs trail) causes untouched trails to report unsaved changes and prompt confirmDiscardTrail on Back. Calibrated to medium per rubric (desyncing redundant state with concrete trigger). *(Quote check: PASS (app/lib/routes/trail_create_screen.dart:1344-1345, 1380-1391); Guards: Checked PopScope (line 1396) and AppBar back button (line 1405): both gate discard confirmation on _hasUnsavedChanges (trail != _originalTrail || _formKey.currentState?.isDirty == true). Opening a categoryless/GPX-imported trail or a new trail whose public flag differs from settings.privacy?.trails immediately desyncs trail from _originalTrail.)*
- **Citat verbatim:**
```text
// app/lib/routes/trail_create_screen.dart:1344-1345, 1380-1391
bool get _hasUnsavedChanges =>
    trail != _originalTrail || _formKey.currentState?.isDirty == true;
...
if (defaultCategory != null) {
  trail = trail.copyWith(category: defaultCategory, subcategory: '');
}
...
if (!_privacyDefaulted && trail.id.isEmpty && settings != null) {
  _privacyDefaulted = true;
  trail = trail.copyWith(public: settings.privacy?.trails == 'public');
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read app/lib/routes/trail_create_screen.dart:90-94, 1344-1345, 1368-1392`
```text
_originalTrail is initialized to widget.trail at line 94 and never updated when category/privacy defaults are applied during build().
```
  - Verificare Faza 2: `git grep -n --untracked -w '_originalTrail' -- app/lib/routes/trail_create_screen.dart -> initialized at line 94 to widget.trail and updated only on save/conflict resolution (lines 952, 1140, 1160, 1321), never when build() mutates trail at lines 1381 or 1390.`

#### TRAIL-09 — `CONFIRMED` (20-verify-15.md), severitate `medium`
- **Locație:** `app/lib/routes/trail_create_screen.dart:1-1934`
- **Notă verificator:** Confirmed 1934-line god file mixing UI, waypoint CRUD, and multi-path save/conflict orchestration along clear extraction seams. *(Quote check: PASS (app/lib/routes/trail_create_screen.dart:481, 843, 1572); Guards: Inspected file structure at lines 81-120, 481-510, 843-870, 1344-1410, 1572-1600 confirming mixed responsibilities (map/sheet UI, form widget, EXIF waypoint creation, local/network/outbox/conflict save logic).)*
- **Citat verbatim:**
```text
// app/lib/routes/trail_create_screen.dart:481-483, 843-845, 1572-1575
Future<void> _onSave(BuildContext context) async {
...
Future<void> _saveViaNetwork(
...
class TrailForm extends ConsumerWidget {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/routes/trail_create_screen.dart`
```text
1934 app/lib/routes/trail_create_screen.dart
```
  - Verificare Faza 2: `wc -l app/lib/routes/trail_create_screen.dart -> 1934 lines.`

#### TRAIL-10 — `CONFIRMED` (20-verify-15.md), severitate `medium`
- **Locație:** `app/lib/services/trail_live_service.dart:1-1611`
- **Notă verificator:** Confirmed 1611-line god file combining token persistence, local SOS notification helpers, SOS closure tracking, and live/group REST+SSE client. *(Quote check: PASS (app/lib/services/trail_live_service.dart:38, 134, 310); Guards: Inspected LiveDeviceTokenStore (line 38), SosLocalNotificationHelper (line 134), MySosServerEntry / SOS closure tracking, and TrailLiveService REST/SSE/group client (lines 310-1611).)*
- **Citat verbatim:**
```text
// app/lib/services/trail_live_service.dart:38, 134, 310
class LiveDeviceTokenStore {
...
class SosLocalNotificationHelper {
...
class TrailLiveService {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/services/trail_live_service.dart`
```text
1611 app/lib/services/trail_live_service.dart
```
  - Verificare Faza 2: `wc -l app/lib/services/trail_live_service.dart -> 1611 lines.`

#### TRAIL-11 — `CONFIRMED` (20-verify-15.md), severitate `medium`
- **Locație:** `app/lib/components/trail/elevation_profile.dart:1-1309`
- **Notă verificator:** Confirmed 1309-line god file bundling pure GPX track math/smoothing/simplification utilities alongside the fl_chart widget. *(Quote check: PASS (app/lib/components/trail/elevation_profile.dart:41, 1050, 1133); Guards: Inspected ElevationProfile widget (lines 41-862) and top-level GPX track math functions buildRawTrackPoints / buildElevationTrackPoints (lines 1050-1309).)*
- **Citat verbatim:**
```text
// app/lib/components/trail/elevation_profile.dart:41, 1050, 1133
class ElevationProfile extends ConsumerStatefulWidget {
...
List<TrackPoint> buildRawTrackPoints(Gpx gpx) {
...
List<TrackPoint> buildElevationTrackPoints(Gpx gpx, int windowSize) {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/components/trail/elevation_profile.dart`
```text
1309 app/lib/components/trail/elevation_profile.dart
```
  - Verificare Faza 2: `wc -l app/lib/components/trail/elevation_profile.dart -> 1309 lines.`

#### TRAIL-12 — `CONFIRMED` (20-verify-15.md), severitate `medium`
- **Locație:** `app/lib/routes/tour_done_screen.dart:1-1265`
- **Notă verificator:** Confirmed 1265-line god file combining ObjectBox auto-match loading, crop/EXIF/highlight orchestration, and post-tour UI. *(Quote check: PASS (app/lib/routes/tour_done_screen.dart:47, 167, 898); Guards: Inspected tourAutoMatchProvider (lines 47-129), TourDoneScreen coordinator/state (lines 167-897), and post-tour banner/card UI (lines 898-1265).)*
- **Citat verbatim:**
```text
// app/lib/routes/tour_done_screen.dart:47, 167, 898
final tourAutoMatchProvider =
...
class TourDoneScreen extends ConsumerStatefulWidget {
...
if (!_isNavigatedTrail && autoMatch != null) ...[
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/routes/tour_done_screen.dart`
```text
1265 app/lib/routes/tour_done_screen.dart
```
  - Verificare Faza 2: `wc -l app/lib/routes/tour_done_screen.dart -> 1265 lines.`

#### TRAIL-13 — `CONFIRMED` (20-verify-15.md), severitate `medium`
- **Locație:** `app/lib/services/trail_highlights_repository.dart:1-1246`, `app/lib/components/trail/trail_quick_filter_bar.dart:1-1158`
- **Notă verificator:** Confirmed two god files >1150 lines with clear extraction seams (outbox store and shared quick-filter sheet wrapper). *(Quote check: PASS (app/lib/services/trail_highlights_repository.dart:183, 872, 1035; app/lib/components/trail/trail_quick_filter_bar.dart:92, 194, 437, 518, 634, 721, 812); Guards: Verified _showSortSheet + 6 filter sheets duplicate DraggableScrollableSheet/Consumer/header boilerplate (even harboring the TRAIL-03 copy-paste header bug) and TrailHighlightsRepository mixes outbox JSON serialization/replay with HTTP/cache logic.)*
- **Citat verbatim:**
```text
// app/lib/services/trail_highlights_repository.dart:183, 872, 1035
class TrailHighlightsRepository {
...
Future<int> syncPending() {
...
loadCachedInBounds({

// app/lib/components/trail/trail_quick_filter_bar.dart:92, 194, 437, 518, 634, 721, 812
void _showSortSheet(...)
void _showCategorySheet(...)
void _showDifficultySheet(...)
void _showElevationSheet(...)
void _showDistanceSheet(...)
void _showDateSheet(...)
void _showCompletionSheet(...)
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/services/trail_highlights_repository.dart app/lib/components/trail/trail_quick_filter_bar.dart`
```text
1246 app/lib/services/trail_highlights_repository.dart
1158 app/lib/components/trail/trail_quick_filter_bar.dart
```
  - Verificare Faza 2: `wc -l app/lib/services/trail_highlights_repository.dart app/lib/components/trail/trail_quick_filter_bar.dart -> 1246 and 1158 lines respectively; git grep -n --untracked 'void _show.*Sheet' -- app/lib/components/trail/trail_quick_filter_bar.dart lists all 7 sheet methods.`

#### TRAIL-14 — `CONFIRMED` (20-verify-15.md), severitate `medium`
- **Locație:** `app/lib/components/trail/page/trail_getting_there_card.dart:123-131`, `app/lib/components/trail/page/trail_getting_there_card.dart:177-224`, `app/lib/components/trail/trailhead_street_preview_strip.dart:27-64`
- **Notă verificator:** Changing tree depth without a GlobalKey remounts TrailheadStreetPreviewStrip and triggers a duplicate /live/street-preview HTTP call when street photos arrive on trails without train/parking/massif; download errors are silently swallowed and massif estimation runs in build(). *(Quote check: PASS (app/lib/components/trail/page/trail_getting_there_card.dart:129-130, 177-189); Guards: Checked for GlobalKey on strip (none) and error handling in _startMassifDownload (only InsufficientMassifDiskSpaceException shows a SnackBar; other exceptions hit catch (_) {} at lines 129-130). Lines 208-224 run estimateMassifPack and isMassifReadyOffline inside build().)*
- **Citat verbatim:**
```text
// app/lib/components/trail/page/trail_getting_there_card.dart:129-130, 177-189, 208-224
} catch (_) {
  // Best-effort offline/test fallback.
}
...
final strip = TrailheadStreetPreviewStrip(
  lat: trail.lat,
  lon: trail.lon,
  onPhotosAvailableChanged: (available) {
    if (mounted && _hasStreetPhotos != available) {
      setState(() => _hasStreetPhotos = available);
    }
  },
);
if (!hasTrain && !hasParking && !_hasStreetPhotos && massif == null) {
  return strip;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read app/lib/components/trail/page/trail_getting_there_card.dart:82-225, 461-466 and app/lib/components/trail/trailhead_street_preview_strip.dart:27-64`
```text
When hasTrain/hasParking/massif are false/null, TrailGettingThereCard returns strip directly, then switches to Container->Column->strip once _hasStreetPhotos becomes true, unmounting and remounting TrailheadStreetPreviewStrip without a GlobalKey.
```
  - Verificare Faza 2: `Read trail_getting_there_card.dart:82-225, 461-466 and trailhead_street_preview_strip.dart:27-64 -> when hasTrain/hasParking/massif are false/null, build() returns strip directly, then switches to Container -> Column -> strip once _hasStreetPhotos becomes true, unmounting/remounting TrailheadStreetPreviewStrip.`

#### TRAIL-15 — `CONFIRMED` (20-verify-15.md), severitate `medium`
- **Locație:** `app/lib/services/trail_highlights_repository.dart:1049-1091`, `app/lib/services/trail_nearby_places_service.dart:805-810`, `app/lib/services/trail_live_service.dart:535-536`, `app/lib/services/trail_live_service.dart:1387-1395`
- **Notă verificator:** Confirmed unbounded disk caches in ApplicationSupportDirectory, sequential full-directory JSON decode in loadCachedInBounds, and unreleased entries in _cachedGroupSessions on leaveGroup. *(Quote check: PASS (app/lib/services/trail_highlights_repository.dart:1062-1065; app/lib/services/trail_live_service.dart:535-536, 1387-1395); Guards: Checked _writeTrailCache (highlights_repository) and _writeCacheAtomic (nearby_places_service): both write into ApplicationSupportDirectory with no file count cap or LRU/TTL pruning; loadCachedInBounds reads and jsonDecodes every .json file sequentially; leaveGroup posts /leave without evicting _cachedGroupSessions[normalized].)*
- **Citat verbatim:**
```text
// app/lib/services/trail_highlights_repository.dart:1062-1066
await for (final entity in dir.list()) {
  if (entity is! File || !entity.path.endsWith('.json')) continue;
  try {
    final decoded = jsonDecode(await entity.readAsString());

// app/lib/services/trail_live_service.dart:535-536, 1387-1395
final Map<String, GroupSessionModel> _cachedGroupSessions =
    <String, GroupSessionModel>{};
...
Future<void> leaveGroup(String code) async {
  ...
  await _dio.post<Object?>(...);
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read app/lib/services/trail_highlights_repository.dart:1035-1093, app/lib/services/trail_nearby_places_service.dart:805-873, app/lib/services/trail_live_service.dart:535-536, 1279-1395`
```text
highlights_cache/*.json and trail_nearby_places/*.json have no entry count cap or pruning pass; loadCachedInBounds reads and jsonDecodes every cached trail file sequentially; _cachedGroupSessions never removes entries on leaveGroup.
```
  - Verificare Faza 2: `Read trail_highlights_repository.dart:292-333, 1035-1093; trail_nearby_places_service.dart:805-916; trail_live_service.dart:535-536, 1279-1395; git grep -n --untracked -w '_cachedGroupSessions' -- app/lib/services/trail_live_service.dart -> only writes/reads, no remove().`

#### TRAIL-16 — `CONFIRMED` (20-verify-15.md), severitate `medium`
- **Locație:** `app/lib/components/trail/trail_panel.dart:225-270`, `app/lib/components/trail/page/trail_stats_row.dart:408-410`, `app/lib/components/trail/elevation_profile.dart:202-204`, `app/lib/routes/tour_done_screen.dart:1027`, `app/lib/components/trail/hike_recap_card.dart:217-218`, `app/lib/components/trail/trail_salvamont_card.dart:176-182`
- **Notă verificator:** All six widgets execute unmemoized GPX/track/metric/calorie/Salvamont computations inside build() on rebuilds. *(Quote check: PASS (app/lib/components/trail/trail_panel.dart:243-245, 267-269 [collapsed whitespace]; app/lib/components/trail/page/trail_stats_row.dart:408-410); Guards: Checked ElevationProfileState (elevation_profile.dart:101-125): it caches _rawPoints/_points in initState/didUpdateWidget, but line 202 still calls computeTrailMetrics(widget.gpx) inside build() when widget.trail == null and activeScrub == null. TrailPanel calls computeDualDifficulty in build() and renders TrailStatsRow which calls it a second time. HikeRecapData.privacySafeSimplifiedTrack and resolvedMassifName are uncached getters called in build().)*
- **Citat verbatim:**
```text
// app/lib/components/trail/trail_panel.dart:243-244, 267-269
final dualDifficulty = !isSkeleton
    ? TrailStatsRow.computeDualDifficulty(trail, gpx: trail.expand?.gpx)
    : null;
...
maxElevationM: TrailSeasonalityCalculator.maxElevationFromTrail(trail),

// app/lib/components/trail/page/trail_stats_row.dart:408-410
final dualResult = (showDualDifficultyPill && !isSkeleton)
    ? computeDualDifficulty(trail, gpx: effectiveGpx)
    : null;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read trail_panel.dart:216-271, trail_stats_row.dart:408-410, elevation_profile.dart:195-205, tour_done_screen.dart:1025-1028, hike_recap_card.dart:212-222, trail_salvamont_card.dart:171-185`
```text
Each widget walks the full GPX track or computes polyline simplification/calories/Salvamont summary directly inside build().
```
  - Verificare Faza 2: `Read trail_panel.dart:216-271, trail_stats_row.dart:400-416, elevation_profile.dart:195-205, tour_done_screen.dart:256-287 & 1025-1028, hike_recap_card.dart:117-136 & 212-222, trail_salvamont_card.dart:171-185.`

#### TRAIL-17 — `CONFIRMED` (20-verify-16.md), severitate `medium`
- **Locație:** `app/lib/services/trail_highlights_repository.dart:278-290`, `app/lib/services/trail_live_service.dart:504-508`, `app/lib/services/trail_nearby_places_service.dart:900-912`
- **Notă verificator:** Atomic write-to-temp + rename is duplicated across 3 trail services (and 5 utils), with trail_highlights_repository and trail_live_service leaving orphan .tmp files on write/rename failure. *(Quote check: PASS (app/lib/services/trail_highlights_repository.dart:278-283, app/lib/services/trail_live_service.dart:504-506); Guards: Checked app/lib/util/ via git grep for atomicWrite/atomic_file (none exists). trail_highlights_repository.dart:278-290 has no try/catch cleanup of .tmp; trail_live_service.dart:500-510 catches errors without deleting .tmp or using a unique suffix; only trail_nearby_places_service.dart:900-912 uses .tmp.<micros> and deletes on failure.)*
- **Citat verbatim:**
```text
// app/lib/services/trail_highlights_repository.dart:278-283
static Future<void> _atomicWriteJson(File file, Object jsonValue) async {
  await file.parent.create(recursive: true);
  final tmp = File('${file.path}.tmp');
  await tmp.writeAsString(jsonEncode(jsonValue), flush: true);
  await tmp.rename(file.path);
}

// app/lib/services/trail_live_service.dart:504-506
final tmp = File('${file.path}.tmp');
await tmp.writeAsString(jsonEncode(snapshot), flush: true);
await tmp.rename(file.path);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked '\.rename(' -- app/lib/services/trail_*`
```text
trail_highlights_repository.dart:282, 289; trail_live_service.dart:506; trail_nearby_places_service.dart:905 (plus 10+ copies in other services/utils).
```
  - Verificare Faza 2: `git grep -n --untracked '\.rename(' -- app/lib/services/trail_* app/lib/util/ -> trail_highlights_repository.dart:282,289; trail_live_service.dart:506; trail_nearby_places_service.dart:905; plus 5 copies in app/lib/util/.`

#### TRAIL-18 — `CONFIRMED` (20-verify-16.md), severitate `medium`
- **Locație:** `app/lib/components/trail/page/trail_stats_row.dart:363-380`, `app/lib/util/tour/photo_window.dart:90-149`, `app/lib/util/tour/post_tour_highlight_scanner.dart:117-137`, `app/lib/util/tour/post_tour_highlight_scanner.dart:290-348`, `app/lib/util/trail/trail_connections.dart:51-62`, `app/lib/components/trail/elevation_profile.dart:1265-1309`
- **Notă verificator:** 4 duplicate _haversineM copies and 3 equirectangular polyline projections exist across trail/tour utilities, causing a double track scan per candidate photo and an unguarded sqrt(1.0 - a) NaN edge case in trail_connections.dart. *(Quote check: PASS (app/lib/util/trail/trail_connections.dart:51-62, app/lib/util/tour/post_tour_highlight_scanner.dart:117-136); Guards: Checked app/lib/util/gpx/conversion.dart:105 (haversineMeters(Wpt, Wpt) exists). Confirmed trail_connections.dart:61 uses math.sqrt(1.0 - a) without math.max(0.0, 1.0 - a) clamping, and post_tour_highlight_scanner.dart:117-136 scans trackPoints in isExifInTourWindow and immediately re-scans in _projectOntoTrack.)*
- **Citat verbatim:**
```text
// app/lib/util/trail/trail_connections.dart:51-62
double _haversineM(double lat1, double lon1, double lat2, double lon2) {
  const earthRadiusM = 6371000.0;
  ...
  return earthRadiusM * 2.0 * math.atan2(math.sqrt(a), math.sqrt(1.0 - a));
}

// app/lib/util/tour/post_tour_highlight_scanner.dart:117-136
if (!isExifInTourWindow(..., trackPoints: trackPoints, ...)) { continue; }
...
final proj = _projectOntoTrack(lat: lat, lon: lon, trackPoints: trackPoints, ...);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_haversineM' -- app/lib/components/trail app/lib/util/trail app/lib/util/tour`
```text
trail_stats_row.dart:363, photo_window.dart:90, post_tour_highlight_scanner.dart:333, trail_connections.dart:51.
```
  - Verificare Faza 2: `git grep -n --untracked -w '_haversineM' -- app/lib/components/trail app/lib/util/trail app/lib/util/tour -> 4 copies (trail_stats_row.dart:363, photo_window.dart:90, post_tour_highlight_scanner.dart:333, trail_connections.dart:51); elevation_profile.dart:1265-1309 adds a 3rd equirectangular projection alongside photo_window.dart:104-149 and post_tour_highlight_scanner.dart:266-331.`

#### TRAIL-19 — `CONFIRMED` (20-verify-16.md), severitate `medium`
- **Locație:** `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:90-102`, `app/lib/components/trail/trail_highlights_section.dart:630-642`, `app/lib/components/trail/route_weather_strip.dart:338-342`, `app/lib/components/trail/surface_breakdown_bar.dart:490-502`, `app/lib/components/trail/trail_quick_filter_bar.dart:949-959`, `app/lib/routes/tour_done_screen.dart:1101-1105`, `app/lib/components/trail/hike_recap_card.dart:221,329,341`, `app/lib/services/trail_live_service.dart:1256`
- **Notă verificator:** Hardcoded RO/EN UI strings and a duplicated 8-arm HighlightCategory label switch bypass ARB localization across 8 files, including overriding existing l10n difficulty labels in TrailQuickFilterBar. *(Quote check: PASS (app/lib/components/trail/trail_quick_filter_bar.dart:949-959, app/lib/components/trail/route_weather_strip.dart:338-342); Guards: Verified l10n keys (l10n.easy, moderate, difficult) are already available in trail_quick_filter_bar.dart:940 yet bypassed for 'ro'. Note trail_live_service.dart:1256 has no BuildContext (would need a passed fallback).)*
- **Citat verbatim:**
```text
// app/lib/components/trail/trail_quick_filter_bar.dart:949-959
final isRo = Localizations.localeOf(context).languageCode == 'ro';
String diffName(int d) => switch (d) {
  0 => isRo ? 'Ușoară' : l10n.easy,
  1 => isRo ? 'Medie' : (AppLocalizations.of(context)?.moderate ?? 'Moderate'),
  2 => isRo ? 'Grea' : (AppLocalizations.of(context)?.difficult ?? 'Difficult'),
  _ => '?',
};

// app/lib/components/trail/route_weather_strip.dart:338-342
final nowChipLabel = isRo ? 'Acum' : 'Now';
final tomorrowChipLabel = isRo ? 'Mâine 07:00' : 'Tomorrow 07:00';
final pickTimeLabel = _mode == _DepartureMode.custom
    ? _hhMm(_departureTime)
    : (isRo ? 'Alege ora' : 'Pick time');
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read all 8 files at cited line ranges`
```text
PostTourHighlightWizardSheet.categoryLabel and TrailHighlightsSection._categoryLabel duplicate an 8-arm RO/EN switch; trail_quick_filter_bar even overrides existing l10n.easy/moderate/difficult with hardcoded Romanian; trail_live_service:1256 sends 'Drumeț' as fallback displayName; hike_recap_card hardcodes 'Tură montană', 'TIMP', 'Wanderer · Carpați', and metric km/m; surface_breakdown_bar and tour_done_screen hardcode RO/EN labels.
```
  - Verificare Faza 2: `Direct reads of all 8 cited files confirmed: post_tour_highlight_wizard_sheet.dart:90-102 and trail_highlights_section.dart:630-642 duplicate the 8-arm RO/EN HighlightCategory switch; trail_quick_filter_bar.dart:949-959 overrides l10n.easy/moderate/difficult with hardcoded RO; route_weather_strip.dart:338-342, surface_breakdown_bar.dart:490-502, tour_done_screen.dart:1101-1105, hike_recap_card.dart:221,329,341, and trail_live_service.dart:1256 hardcode UI strings.`

#### TRAIL-21 — `CONFIRMED` (20-verify-16.md), severitate `medium`
- **Locație:** `app/lib/components/trail/trail_highlights_section.dart:104-183`, `app/lib/components/trail/trail_view_viewer_sheet.dart:125-130`
- **Notă verificator:** Double-tapping upvotes dispatches duplicate network requests, and server/validation errors reject unhandled without rolling back optimistic UI state or informing the user. *(Quote check: PASS (app/lib/components/trail/trail_highlights_section.dart:142-161); Guards: Confirmed TrailHighlightsRepository.vote() performs no client-side deduplication and rethrows non-offline errors (line 845). _handleUpvoteHighlight, _handleUpvoteTip, and TrailViewViewerSheet._handleUpvote only gate setState on !_upvoted*Ids.contains(id), so double-taps send duplicate requests and errors never roll back optimistic state; _submitTip has try/finally with no catch.)*
- **Citat verbatim:**
```text
// app/lib/components/trail/trail_highlights_section.dart:142-161
Future<void> _handleUpvoteHighlight(
  TrailHighlight highlight,
  WidgetRef? ref,
) async {
  if (!_upvotedHighlightIds.contains(highlight.id)) {
    setState(() => _upvotedHighlightIds.add(highlight.id));
  }
  if (widget.onUpvoteHighlight != null) {
    await widget.onUpvoteHighlight!(highlight);
  } else if (ref != null) {
    await ref
        .read(trailHighlightsRepositoryProvider)
        .vote(targetType: 'highlight', targetId: highlight.id, vote: 'up', trailId: widget.trailId);
  }
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read app/lib/components/trail/trail_highlights_section.dart:104-183 and app/lib/components/trail/trail_view_viewer_sheet.dart:125-130`
```text
Both _handleUpvoteHighlight, _handleUpvoteTip, and TrailViewViewerSheet._handleUpvote check !_upvotedIds.contains(...) only around setState, not around returning early or guarding network dispatch; _submitTip has try/finally with no catch.
```
  - Verificare Faza 2: `Read trail_highlights_section.dart:104-183, trail_view_viewer_sheet.dart:125-130, and trail_highlights_repository.dart:820-860.`

#### TRAIL-22 — `CONFIRMED` (20-verify-16.md), severitate `medium`
- **Locație:** `app/lib/routes/trail_detail_map_screen.dart:245-250`, `app/lib/routes/trail_detail_map_screen.dart:589-612`, `app/lib/routes/trail_detail_screen.dart:141,249`
- **Notă verificator:** All three UI/navigation state bugs hold directly against the source and router configuration. *(Quote check: PASS (app/lib/routes/trail_detail_map_screen.dart:591-612, app/lib/routes/trail_detail_screen.dart:247-250); Guards: Confirmed trail_detail_screen.dart:309-332 wraps launchNavigation in try/finally whereas trail_detail_map_screen.dart:591-612 does not (leaving _isLaunching stuck true on throw). TrailDetailMapScreen:202-219 passes onUpvote/onReport to showTrailViewViewerSheet while line 246 omits them (silently dropping upvotes/reports). GoRoute '/trail/:id' is top-level (and /trail/:id/navigate falls back to it), so context.pop() at trail_detail_screen.dart:141,249 throws when there is no back stack.)*
- **Citat verbatim:**
```text
// app/lib/routes/trail_detail_map_screen.dart:591-612
: () async {
    setState(() => _isLaunching = true);
    switch (navAction) {
      case TrailPageNavAction.start:
        await launchNavigation(context: context, ref: ref, trail: trail);
      ...
    }
    if (mounted) setState(() => _isLaunching = false);
  },

// app/lib/routes/trail_detail_screen.dart:247-250
leading: IconButton(
  icon: const BackButtonIcon(),
  onPressed: () => context.pop(),
),
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read app/lib/routes/trail_detail_map_screen.dart:238-255, 588-612 and app/lib/routes/trail_detail_screen.dart:138-143, 246-251, 309-332`
```text
trail_detail_screen.dart wraps launchNavigation in try/finally, whereas trail_detail_map_screen.dart does not; trail_detail_map_screen:246 omits onUpvote/onReport; trail_detail_screen:141,249 call context.pop() without checking context.canPop().
```
  - Verificare Faza 2: `Read trail_detail_map_screen.dart:195-258,588-612; trail_detail_screen.dart:138-143,246-251,309-332; router_provider.dart:672-722.`

#### TRAIL-23 — `CONFIRMED` (20-verify-16.md), severitate `medium`
- **Locație:** `app/lib/components/trail/trail_quick_filter_bar.dart:194-435`, `app/lib/components/trail/trail_quick_filter_bar.dart:984-1008`, `app/lib/routes/trail_filter_screen.dart:229-342`
- **Notă verificator:** ValueNotifier leaks on every category sheet open, active filter chips display unlocalized raw names, and ~150 lines of category/subcategory picker logic are duplicated across two screens. *(Quote check: PASS (app/lib/components/trail/trail_quick_filter_bar.dart:199,984-986,996-998); Guards: Checked _showCategorySheet in trail_quick_filter_bar.dart:199-434 (no .whenComplete(() => focusedCategoryId.dispose()) or StatefulWidget ownership) and Category/Subcategory displayName(locale) used in the picker at lines 295,385 but omitted in activeFilterItems at lines 986,998.)*
- **Citat verbatim:**
```text
// app/lib/components/trail/trail_quick_filter_bar.dart:199, 984-986
final focusedCategoryId = ValueNotifier<String?>(null);
...
for (final cat in filter.category) {
  activeFilterItems.add((
    label: cat.name,
// app/lib/components/trail/trail_quick_filter_bar.dart:996-998
for (final sub in filter.subcategory) {
  activeFilterItems.add((
    label: sub.name,
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read app/lib/components/trail/trail_quick_filter_bar.dart:194-435, 984-1008 and app/lib/routes/trail_filter_screen.dart:229-342`
```text
Both files implement identical category/subcategory visibility filtering, chip styling, badgeCountBuilder, onChanged subcategory pruning, and onLongPress removal; focusedCategoryId is never disposed; activeFilterItems use raw cat.name/sub.name instead of displayName(locale).
```
  - Verificare Faza 2: `Read trail_quick_filter_bar.dart:194-435,984-1008 and trail_filter_screen.dart:229-342. Confirmed identical category/subcategory filtering, badgeCountBuilder, onChanged subcategory pruning, and onLongPress logic; focusedCategoryId ValueNotifier is never disposed; activeFilterItems use raw cat.name/sub.name.`

#### TRAIL-24 — `CONFIRMED` (20-verify-16.md), severitate `medium`
- **Locație:** `app/lib/components/trail/trail_card.dart:46-58`, `app/lib/components/trail/trail_list_item.dart:42-50`, `app/lib/components/trail/nearby_trail_row.dart:66-78`, `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:518-532`
- **Notă verificator:** Synchronous disk stat calls inside build() of list/card widgets and hardcoded kDefaultServerUrl breaking custom-server thumbnails in TrailCard and NearbyTrailRow are verified. *(Quote check: PASS (app/lib/components/trail/trail_card.dart:46-57); Guards: Confirmed TrailListItem:34-35 reads ref.watch(authProvider).value?.serverUrl ?? kDefaultServerUrl whereas TrailCard and NearbyTrailRow hardcode kDefaultServerUrl. Note that replacing existsSync() in TrailCard/TrailListItem/NearbyTrailRow must still fall back from a missing local file to networkUrl when summaryThumbnail is non-placeholder.)*
- **Citat verbatim:**
```text
// app/lib/components/trail/trail_card.dart:46-57
if (trail.isLocal && localPath != null) {
  if (File(localPath).existsSync()) {
    photo = WandererPhoto.file(localPath, errorBuilder: _buildPlaceholder);
  }
}
if (photo == null && !isPlaceholderPhotoName(trail.summaryThumbnail)) {
  final networkUrl = trail.getFileUrl(kDefaultServerUrl, ...);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read trail_card.dart:40-64, trail_list_item.dart:34-54, nearby_trail_row.dart:62-88, post_tour_highlight_wizard_sheet.dart:518-534`
```text
All 4 widgets call File(...).existsSync() synchronously inside build() even though WandererPhoto.file and Image.file already specify errorBuilder; TrailCard and NearbyTrailRow ignore authProvider.value?.serverUrl.
```
  - Verificare Faza 2: `Read trail_card.dart:35-65, trail_list_item.dart:30-55, nearby_trail_row.dart:60-90, post_tour_highlight_wizard_sheet.dart:510-540. All 4 invoke File(...).existsSync() synchronously in build(); TrailCard:54 and NearbyTrailRow:75 pass kDefaultServerUrl instead of authProvider.value?.serverUrl.`

#### WEB-01 — `CONFIRMED` (20-verify-17.md), severitate `medium`
- **Locație:** `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:141-170`, `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:508-551`, `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:668-1240`, `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1242-2163`
- **Notă verificator:** navigate/+page.svelte is a 3116-line god file mixing session persistence, MapLibre GeoJSON layer sync, off-trail reroute sequencing, live SSE/SOS/group coordination, and the GPS/coasting pipeline; downgraded from high to medium per §6 rubric. *(Quote check: PASS (web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:724-732, 1798-1799); Guards: Checked cohesive module boundaries at lines 141-170, 508-551, 668-1240, 1242-2163, and 2477-2538; §6 rubric classifies god file blocking safe change as medium rather than high)*
- **Citat verbatim:**
```text
function ensureBaseNavSourcesAndLayers() {
    if (!map || !isStyleReady()) return;
    try {
        if (!map.getSource(SRC_ROUTE)) {
            map.addSource(SRC_ROUTE, {
                type: "geojson",
                data: buildFullRouteGeoJson(),
                lineMetrics: true,
            });
...
function handleGpsFix(raw: NavFixInput) {
    if (!Number.isFinite(raw.lat) || !Number.isFinite(raw.lon)) return;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte`
```text
3116 web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte
```
  - Verificare Faza 2: `wc -l web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte -> 3116 lines`

#### WEB-02 — `CONFIRMED` (20-verify-17.md), severitate `medium`
- **Locație:** `web/src/routes/trail/edit/[id]/+page.svelte:204-270`, `web/src/routes/trail/edit/[id]/+page.svelte:615-863`, `web/src/routes/trail/edit/[id]/+page.svelte:938-1654`, `web/src/routes/trail/edit/[id]/+page.svelte:1713-2213`
- **Notă verificator:** trail/edit/[id]/+page.svelte is a 2720-line god file mixing Zod schemas, waypoint CRUD/merge, Valhalla route drawing, crop preview/confirmation, and legacy duplicate photo cloning; downgraded from high to medium per §6 rubric. *(Quote check: PASS (web/src/routes/trail/edit/[id]/+page.svelte:1206-1208, 1741-1743); Guards: Checked split seams at lines 204-270, 615-863, 938-1654, and 1713-2213; §6 rubric classifies god file blocking safe change as medium rather than high)*
- **Citat verbatim:**
```text
async function recalculateRouteFromAnchors(fromIndex: number, toIndex: number) {
    const anchors = valhallaStore.anchors;
    const N = anchors.length;
...
async function cloneDuplicateLegacyPhotos(
    target: Trail,
): Promise<DuplicateLegacyPhotoClones> {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l web/src/routes/trail/edit/[id]/+page.svelte`
```text
2720 web/src/routes/trail/edit/[id]/+page.svelte
```
  - Verificare Faza 2: `wc -l web/src/routes/trail/edit/[id]/+page.svelte -> 2720 lines`

#### WEB-03 — `CONFIRMED` (20-verify-17.md), severitate `medium`
- **Locație:** `web/src/lib/live/live_client.ts:1-268`, `web/src/lib/live/live_client.ts:270-614`, `web/src/lib/live/live_client.ts:616-1080`, `web/src/lib/live/live_client.ts:1115-1854`
- **Notă verificator:** live_client.ts is an 1854-line god file coupling DTOs/constants, wire/device-token helpers, heartbeat/reports/SOS APIs, WebPush/WebAudio, group sessions, and SSE reconnection. *(Quote check: PASS (web/src/lib/live/live_client.ts:948, 1588); Guards: Checked module structure across lines 1-268, 270-614, 616-1080, 1082-1113, 1115-1569, and 1571-1854; confirms clean domain boundaries)*
- **Citat verbatim:**
```text
export async function subscribeWebPushIfSupported(
...
export function connectLiveStream(params: {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l web/src/lib/live/live_client.ts`
```text
1854 web/src/lib/live/live_client.ts
```
  - Verificare Faza 2: `wc -l web/src/lib/live/live_client.ts -> 1854 lines`

#### WEB-04 — `CONFIRMED` (20-verify-17.md), severitate `medium`
- **Locație:** `web/src/lib/navigation/off_trail_router.ts:61-378`, `web/src/lib/navigation/off_trail_router.ts:380-569`, `web/src/lib/navigation/off_trail_router.ts:571-767`, `web/src/lib/navigation/off_trail_router.ts:774-1823`
- **Notă verificator:** off_trail_router.ts is an 1823-line god file bundling 2D polygon/corridor geometry, terrain cost/elevation sampling, Chaikin smoothing, multi-target off-trail routing, and direct SOS rescue routing. *(Quote check: PASS (web/src/lib/navigation/off_trail_router.ts:774, 1415); Guards: Checked cohesive boundaries at lines 61-378, 380-569, 571-767, 774-1338, 1344-1391, and 1393-1823)*
- **Citat verbatim:**
```text
export function computeOffTrailReroute(params: {
...
export function computeDirectRescueRoute(params: {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l web/src/lib/navigation/off_trail_router.ts`
```text
1823 web/src/lib/navigation/off_trail_router.ts
```
  - Verificare Faza 2: `wc -l web/src/lib/navigation/off_trail_router.ts -> 1823 lines`

#### WEB-10 — `CONFIRMED` (20-verify-17.md), severitate `medium`
- **Locație:** `web/src/lib/stores/trail_store.ts:13`, `web/src/lib/models/valhalla.ts:1`, `web/src/lib/models/waypoint.ts:2`, `web/src/lib/components/trail/trail_info_panel.svelte:41`, `web/src/lib/components/summit_log/summit_log_table.svelte:10`, `web/src/routes/lists/[[handle]]/[[id]]/+page.svelte:23`, `web/src/routes/map/+page.svelte:30`
- **Notă verificator:** Six non-map modules import maplibre-gl as a namespace value for type annotations only, and routes/map/+page.svelte imports LngLat only to construct {lat, lng} objects; downgraded from high to medium per §6 rubric. *(Quote check: PASS (trail_store.ts:13, valhalla.ts:1, waypoint.ts:2, trail_info_panel.svelte:41, summit_log_table.svelte:10, lists/[[handle]]/[[id]]/+page.svelte:23, map/+page.svelte:30); Guards: Verified all M. references in the 6 files are type-only (M.LngLat, M.Marker, M.Map), and trails_search_map_data in trail_store.ts:226-227 only reads .lat and .lng; §6 rubric grades measurable bundle cost as medium rather than high)*
- **Citat verbatim:**
```text
// trail_store.ts:13 (only used for M.LngLat types at lines 197-198)
import * as M from "maplibre-gl";
// valhalla.ts:1 (only used for marker?: M.Marker at line 142)
import * as M from "maplibre-gl";
// waypoint.ts:2 (only used for M.Marker at lines 12, 20)
import * as M from "maplibre-gl";
// trail_info_panel.svelte:41 (only used for M.Marker at lines 85, 193-203)
import * as M from "maplibre-gl";
// routes/map/+page.svelte:30 (only used for new LngLat(...) plain {lat, lng} objects)
import { LngLat } from "maplibre-gl";
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'import.*\* as M from "maplibre-gl"' -- web/src/lib/stores web/src/lib/models web/src/lib/components/trail/trail_info_panel.svelte web/src/lib/components/summit_log/summit_log_table.svelte web/src/routes/lists`
```text
web/src/lib/stores/trail_store.ts:13:import * as M from "maplibre-gl";
web/src/lib/models/valhalla.ts:1:import * as M from "maplibre-gl";
web/src/lib/models/waypoint.ts:2:import * as M from "maplibre-gl";
web/src/lib/components/trail/trail_info_panel.svelte:41:import * as M from "maplibre-gl";
web/src/lib/components/summit_log/summit_log_table.svelte:10:import * as M from "maplibre-gl";
web/src/routes/lists/[[handle]]/[[id]]/+page.svelte:23:    import * as M from "maplibre-gl";
```
  - Verificare Faza 2: `git grep -n --untracked 'import.*\* as M from "maplibre-gl"' -- web/src/lib/stores web/src/lib/models web/src/lib/components/trail/trail_info_panel.svelte web/src/lib/components/summit_log/summit_log_table.svelte web/src/routes/lists -> exact 6 matches; git grep -n --untracked 'LngLat' -- web/src/routes/map/+page.svelte -> lines 30, 320-321`

#### WEB-11 — `CONFIRMED` (20-verify-17.md), severitate `medium`
- **Locație:** `web/src/lib/models/api/waypoint_schema.ts:3`, `web/src/lib/models/api/waypoint_schema.ts:12`, `web/src/lib/models/api/waypoint_schema.ts:24`
- **Notă verificator:** waypoint_schema.ts imports the 1397-line icons tuple from icon_util.ts for z.enum(icons), pulling the full icon list into client bundles via waypoint_modal.svelte and trail/edit/[id]/+page.svelte instead of using isSafeFontAwesomeSlug; downgraded from high to medium per §6 rubric. *(Quote check: PASS (web/src/lib/models/api/waypoint_schema.ts:3, 12, 24); Guards: Checked isSafeFontAwesomeSlug in location_icon_util.ts:5 and bundle_split_guards.test.ts:14-22 (explicit guard intent to avoid importing the 1,390-entry icon_util array); §6 rubric grades measurable bundle cost as medium rather than high)*
- **Citat verbatim:**
```text
import { icons } from "#lib/util/icon_util.ts";
...
icon: z.enum(icons).optional(),
...
icon: z.enum(icons).default("circle").optional(),
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l web/src/lib/util/icon_util.ts && git grep -n --untracked -w 'waypoint_schema' -- web/src`
```text
1397 web/src/lib/util/icon_util.ts
web/src/lib/components/waypoint/waypoint_modal.svelte:4:    import { WaypointCreateSchema } from "#lib/models/api/waypoint_schema.ts";
web/src/routes/api/v1/waypoint/+server.ts:1:import { WaypointCreateSchema } from '#lib/models/api/waypoint_schema.ts';
web/src/routes/api/v1/waypoint/[id]/+server.ts:1:import { WaypointUpdateSchema } from "#lib/models/api/waypoint_schema.ts";
web/src/routes/trail/edit/[id]/+page.svelte:20:    import { WaypointCreateSchema } from
  ... (truncated)
```
  - Verificare Faza 2: `wc -l web/src/lib/util/icon_util.ts -> 1397; git grep -n --untracked -w 'waypoint_schema' -- web/src -> matches waypoint_modal.svelte:4, api/v1/waypoint/+server.ts:1, api/v1/waypoint/[id]/+server.ts:1, trail/edit/[id]/+page.svelte:20`

#### WEB-12 — `PARTLY` (20-verify-17.md), severitate `medium`
- **Locație:** `web/src/routes/+page.ts:10-15`, `web/src/routes/trail/edit/[id]/+page.ts:26-30`, `web/src/routes/profile/[handle]/trails/+page.ts:41-44`, `web/src/routes/settings/profile/+page.ts:6-7`, `web/src/hooks.server.ts:248-259`, `web/src/hooks.server.ts:526-527`, `web/src/lib/stores/list_store.ts:104-107`
- **Parte exclusă la verificare:** trails_recommend in web/src/routes/+page.ts:15 and profile_trails_index in web/src/routes/profile/[handle]/trails/+page.ts:44 are not independent of categories_index/subcategories_index because searchResultToTrailList reads get(categories) and get(subcategories)
- **Notă verificator:** Sequential independent await waterfalls are confirmed in trail/edit/[id]/+page.ts, settings/profile/+page.ts, hooks.server.ts, list_store.ts, and for categories_index/subcategories_index/feed_index/subcategory_preferences_index in +page.ts and profile/[handle]/trails/+page.ts, but trails_recommend and profile_trails_index depend on categories/subcategories stores being populated first. *(Quote check: PASS (web/src/routes/+page.ts:10-15, hooks.server.ts:526-527, list_store.ts:104-107); Guards: Checked searchResultToTrailList in trail_store.ts:704-709, which synchronously reads get(categories) and get(subcategories); trails_recommend (routes/+page.ts:15) and profile_trails_index (profile/[handle]/trails/+page.ts:44) both call searchResultToTrailList, whereas all other cited awaits are genuinely independent)*
- **Citat verbatim:**
```text
// routes/+page.ts:10-15
await categories_index(fetch)
await subcategories_index(fetch)
const feed = await feed_index(1, 10, fetch);
const trails: Trail[] = await trails_recommend(4, fetch)
// hooks.server.ts:526-527
settings = await pb.collection('settings').getFirstListItem<Settings>(`user="${pb.authStore.record.id}"`, { requestKey: null, signal })
const actor = await pb.collection("activitypub_actors").getFirstListItem<Actor>(`is_local=1&&user='${pb.authStore.record.id}'`, { requestKey: null, signal })
// list_store.ts:104-107
for (const trail of response.expand?.trails ?? []) {
    const gpxData: string = await fetchGPX(trail, f);
    trail.expand.gpx_data = gpxData;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'await categories_index\|await subcategories_index' -- web/src/routes`
```text
web/src/routes/+page.ts:10:        await categories_index(fetch)
web/src/routes/+page.ts:11:        await subcategories_index(fetch)
web/src/routes/profile/[handle]/trails/+page.ts:41:        await categories_index(fetch)
web/src/routes/profile/[handle]/trails/+page.ts:42:        await subcategories_index(fetch)
web/src/routes/settings/categories/+page.ts:19:        categories_index(fetch),
web/src/routes/settings/categories/+page.ts:21:        subcategories_index(fetch),
web/src/routes/settings
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked 'await categories_index\|await subcategories_index' -- web/src/routes -> matches +page.ts:10-11, profile/[handle]/trails/+page.ts:41-42, settings/profile/+page.ts:6, trail/edit/[id]/+page.ts:26,28; git grep -n --untracked 'get(categories)\|get(subcategories)' -- web/src/lib/stores/ -> trail_store.ts:706,708`

#### WEB-13 — `CONFIRMED` (20-verify-17.md), severitate `medium`
- **Locație:** `web/src/lib/util/api_util.ts:23-60`, `web/src/lib/stores/trail_store.ts:50-53`, `web/src/lib/stores/list_store.ts:32-35`, `web/src/lib/stores/search_store.ts:96-99`, `web/src/lib/stores/trail_merge_api.ts:44-47`, `web/src/lib/stores/valhalla_store.svelte.ts:103-106`
- **Notă verificator:** 23 store/API modules (94 occurrences, slightly more than the 21 files / 75 occurrences in the finder's proof output) duplicate manual !ok response.json() + throw new APIError(...) blocks instead of calling ensureOk(). *(Quote check: PASS (web/src/lib/util/api_util.ts:55-60, web/src/lib/stores/trail_merge_api.ts:44-47); Guards: Verified ensureOk() and apiErrorFromResponse() in api_util.ts:23-60 safely handle non-JSON error bodies from proxies, whereas manual response.json() throws SyntaxError on HTML/empty error bodies)*
- **Citat verbatim:**
```text
// api_util.ts:55-60
export async function ensureOk(response: Response): Promise<Response> {
    if (!response.ok) {
        throw await apiErrorFromResponse(response);
    }
    return response;
}
// trail_merge_api.ts:44-47 (repeated across 23 store/API modules)
if (!response.ok) {
    const error = await response.json();
    throw new APIError(response.status, error.message, error.detail);
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -c --untracked 'if (!.*\.ok)' -- web/src/lib/stores/`
```text
21 files (75 occurrences) manually check !r.ok; only 3 stores (api_token_store, settings_store, user_store) use ensureOk().
```
  - Verificare Faza 2: `git grep -c --untracked 'if (!.*\.ok)' -- web/src/lib/stores/ -> 23 files (96 occurrences; 23 files / 94 occurrences match the manual !*.ok json() + throw APIError pattern); git grep -c --untracked 'ensureOk' -- web/src/lib/stores/ -> only 3 stores (api_token_store, settings_store, user_store)`

#### WEB-14 — `CONFIRMED` (20-verify-17.md), severitate `medium`
- **Locație:** `web/src/lib/navigation/geo_math.ts:6-54`, `web/src/lib/emergency/gsm_viewshed.ts:72-93`, `web/src/lib/emergency/rescue_coordinates.ts:89-111`, `web/src/lib/live/exif_photo_verifier.ts:14-24`, `web/src/lib/live/report_markers.ts:436-446`, `web/src/lib/models/gpx/utils.ts:32-53`, `web/src/lib/navigation/off_trail_router.ts:21-22`
- **Notă verificator:** Six files duplicate Haversine distance (and two duplicate bearing/cardinal helpers) instead of sharing pure geo math primitives. *(Quote check: PASS (rescue_coordinates.ts:89-97, models/gpx/utils.ts:43-51; gsm_viewshed.ts:72-79 uses module-level R_EARTH_M instead of local const R); Guards: Checked geo_math.ts:1-3 which imports GPX/parseElevation/Waypoint, confirming the fix note that a pure-math geo module is needed to avoid circular imports with models/gpx/utils.ts; also verified duplicated bearingDeg/cardinal8Ro in gsm_viewshed.ts and rescue_coordinates.ts and EARTH_RADIUS_M in off_trail_router.ts:21)*
- **Citat verbatim:**
```text
// gsm_viewshed.ts:72-79 & rescue_coordinates.ts:89-97 (identical copies)
function haversineM(lat1: number, lon1: number, lat2: number, lon2: number): number {
    const R = 6_371_000.0;
    const dLat = toRad(lat2 - lat1);
    ...
    return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)));
}
// models/gpx/utils.ts:43-52 (misleading km comment, returns meters)
const R = 6371; // Radius of the Earth in km
...
const distance = R * c * 1000; // Distance in km
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `python3 -c 'import os,re; [print(f"{p}:{i}: {l.strip()}") for r,_,fs in os.walk("web/src") if "vendor" not in r for fn in sorted(fs) if fn.endswith((".ts",".svelte")) for p in [os.path.join(r,fn)] for i,l in enumerate(open(p),1) if re.search(r"atan2\s*\(\s*Math\.sqrt",l)]'`
```text
web/src/lib/navigation/geo_math.ts:52: const c = 2 * Math.atan2(Math.sqrt(clampedA), Math.sqrt(1 - clampedA));
web/src/lib/emergency/gsm_viewshed.ts:78: return 2 * R_EARTH_M * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)));
web/src/lib/emergency/rescue_coordinates.ts:96: return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)));
web/src/lib/models/gpx/utils.ts:50: const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
web/src/lib/live/exif_photo_verifier.ts:23: return 2 
  ... (truncated)
```
  - Verificare Faza 2: `python3 walk of web/src for atan2(Math.sqrt -> exact 6 files (geo_math.ts:52, gsm_viewshed.ts:78, rescue_coordinates.ts:96, models/gpx/utils.ts:50, exif_photo_verifier.ts:23, report_markers.ts:445)`

#### WEB-15 — `CONFIRMED` (20-verify-17.md), severitate `medium`
- **Locație:** `web/src/lib/navigation/off_trail_router.ts:1157-1319`, `web/src/lib/navigation/off_trail_router.ts:1652-1805`
- **Notă verificator:** computeOffTrailReroute and computeDirectRescueRoute duplicate ~150 lines of slope-threshold computation, Tobler ETA integration, initial bearing calculation, and localized instruction/advice formatting. *(Quote check: PASS (web/src/lib/navigation/off_trail_router.ts:1202-1223, 1698-1719); Guards: Compared computeOffTrailReroute (1157-1319) and computeDirectRescueRoute (1652-1805); differences are limited to hazard check inputs (winningTarget + nearest vs target only) and target noun ('trail'/'potecă' vs 'SOS'))*
- **Citat verbatim:**
```text
// computeOffTrailReroute (1193-1244) vs computeDirectRescueRoute (1691-1740)
for (let i = 0; i < smoothedCoords.length; i++) {
    const c = smoothedCoords[i];
    if (i > 0) {
        const prev = smoothedCoords[i - 1];
        const d = haversineMeters(prev.lat, prev.lon, c.lat, c.lon);
        cumDist += d;
        ...
        const v = toblerHikingSpeedKmh(s, false);
        estimatedSeconds += d > 0 ? d / ((0.6 * v) / 3.6) : 0;
    }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'safeSmoothThreshold' -- web/src/lib/navigation/off_trail_router.ts`
```text
web/src/lib/navigation/off_trail_router.ts:1169:	const safeSmoothThreshold =
web/src/lib/navigation/off_trail_router.ts:1664:	const safeSmoothThreshold =
```
  - Verificare Faza 2: `git grep -n --untracked 'safeSmoothThreshold' -- web/src/lib/navigation/off_trail_router.ts -> lines 1169, 1187, 1664, 1669`

#### XDEAD-01 — `CONFIRMED` (20-verify-18.md), severitate `medium`
- **Locație:** `app/lib/services/navigation/nav_live_sync_controller.dart:461-467`, `app/lib/routes/navigation_screen.dart:3014-3026`
- **Notă verificator:** resetWatchEta() was implemented specifically to clear local watch ETA extension state when a group session ends or watch link is revoked, but it has zero callers anywhere. Leaving or losing a group session during navigation leaves watchExtendedMinutes and pending deltas active across subsequent group sessions. *(Quote check: PASS (app/lib/services/navigation/nav_live_sync_controller.dart:461-467); Guards: Checked nav_live_sync_controller.dart:195-202, 421-475, 1231-1232 and navigation_screen.dart:3014-3026, 3080-3086; neither _handleLeaveGroup nor _handleGroupNotFound clears watchEtaAt, watchExtendedMinutes, or _pendingWatchExtendMinutes)*
- **Citat verbatim:**
```text
/// Clears local watch ETA extension state when a watch link is revoked or
/// the group session ends.
void resetWatchEta() {
  watchEtaAt.value = null;
  watchExtendedMinutes.value = 0;
  _pendingWatchExtendMinutes = 0;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w resetWatchEta -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/services/navigation/nav_live_sync_controller.dart:463:  void resetWatchEta() {
```
  - Cmd: `git grep -n --untracked -w 'watchEtaAt|watchExtendedMinutes' -- app/lib`
```text
app/lib/routes/navigation_screen.dart:3080:      watchExtendedMinutesListenable: _liveSync.watchExtendedMinutes,
app/lib/services/navigation/nav_live_sync_controller.dart:195:  final ValueNotifier<DateTime?> watchEtaAt = ValueNotifier<DateTime?>(null);
app/lib/services/navigation/nav_live_sync_controller.dart:198:  final ValueNotifier<int> watchExtendedMinutes = ValueNotifier<int>(0);
app/lib/services/navigation/nav_live_sync_controller.dart:450:    watchExtendedMinutes.value += 30;
app/lib/serv
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w resetWatchEta -- app web db plugins scripts Makefile .github contracts fixtures deploy -> matched only nav_live_sync_controller.dart:463; git grep on watchEtaAt, watchExtendedMinutes, and _pendingWatchExtendMinutes across app/ confirms no other reset path exists`

#### XDUP-02 — `CONFIRMED` (20-verify-20.md), severitate `medium`
- **Locație:** `app/lib/util/navigation/nav_fix.dart:107-122`, `app/lib/services/navigation/nav_track_progress_controller.dart:1429-1452`, `app/lib/util/route/track_position_matcher.dart:353-372`, `app/lib/util/route/map_matcher.dart:493-539`, `app/lib/util/navigation/off_trail_router.dart:240-282`, `app/lib/util/tour/photo_window.dart:104-149`, `app/lib/util/tour/post_tour_highlight_scanner.dart:290-331`, `db/plugins/importer/importer.go:376-400`
- **Notă verificator:** Verbatim quotes and grep proof hold across all 8 cited files. Six+ ad-hoc Dart tangent-plane polyline projection loops duplicate geometry math with slightly divergent scale constants and clamping thresholds. Medium severity; ~40 net lines removable in Dart after extracting one shared segment projection helper. *(Quote check: PASS (app/lib/services/navigation/nav_track_progress_controller.dart:1431-1449, app/lib/util/route/track_position_matcher.dart:360-365); Guards: Verified web/src/lib/navigation already canonicalized on geo_math.ts:projectOntoSegment, and TrackPositionMatcher precomputes _segCosMidLat/_segAbX/_segAbY/_segLenSq for hot-path matching; the remaining 5+ Dart files duplicate ad-hoc tangent-plane segment projections with divergent constants (111320.0 vs 6371008.8*pi/180, cos(lat) vs cosMidLat).)*
- **Citat verbatim:**
```text
// app/lib/services/navigation/nav_track_progress_controller.dart:1431-1449
  const mPerDegLat = 111320.0;
  final mPerDegLon = 111320.0 * max(0.05, cos(lat * pi / 180.0));
  var bestSq = double.infinity;
  for (var i = 0; i < _navTrackPoints.length - 1; i++) {
    final a = _navTrackPoints[i];
    final b = _navTrackPoints[i + 1];
    ...
    final t = lenSq > 0.0
        ? ((-ax * abx - ay * aby) / lenSq).clamp(0.0, 1.0)
        : 0.0;

// app/lib/util/route/track_position_matcher.dart:360-365
    final cosMidLat = _segCosMidLat[i];
    final abX = _segAbX[i];
    final abY = _segAbY[i];
    final segLenSq = _segLenSq[i];
    final apX = (pos.lon - a.lon) * _kMetersPerDegree * cosMidLat;
    final apY = (pos.lat - a.lat) * _kMetersPerDegree;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E '111320|LocalFrame|projectOntoSegment' -- app/lib web/src db`
```text
Checked nav_fix.dart:107 (`LocalFrame` using 6371008.8 * pi / 180), nav_track_progress_controller.dart:1431 (111320.0), track_position_matcher.dart:364 (`_kMetersPerDegree`), and web/src/lib/navigation/geo_math.ts (`projectOntoSegment`).
```
  - Verificare Faza 2: `git grep -n --untracked -E '111320|LocalFrame|projectOntoSegment' -- app/lib web/src db -> confirmed 111320.0 tangent-plane projections across nav_track_progress_controller.dart (lines 1431, 1457), track_position_matcher.dart:62, map_matcher.dart:493, off_trail_router.dart (lines 240, 996, 1929), photo_window.dart:115, post_tour_highlight_scanner.dart:290, multi_day_stage_splitter.dart:1086, alongside LocalFrame in nav_fix.dart:107 (_kEarthRadiusM * pi / 180 = 111195.08) and Go pointToSegmentProjectionMeters in db/plugins/importer/importer.go:376 (6371000 * pi / 180 = 111194.93).`

#### XDUP-03 — `CONFIRMED` (20-verify-20.md), severitate `medium`
- **Locație:** `app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301`, `app/lib/util/navigation/nav_fix_pipeline.dart:445-459`, `app/lib/services/tile_proxy_server.dart:551-556`, `app/lib/services/route_weather_timeline_service.dart:991-994`, `app/lib/services/trail_live_service.dart:64`, `app/lib/services/planner_poi_service.dart:752-755`
- **Notă verificator:** All quotes match verbatim and 15+ files duplicate atomic write-and-rename logic with inconsistent durability (flush, dir creation, unique temp names, orphan cleanup). Medium severity; ~45 net lines removable by consolidating into a shared atomicWriteString/atomicWriteBytes helper. *(Quote check: PASS (app/lib/util/navigation/nav_fix_pipeline.dart:448-457, app/lib/services/tile_proxy_server.dart:551-555, app/lib/services/route_weather_timeline_service.dart:991-993); Guards: Checked all cited sites: planner_poi_service.dart:752-755 uses unique .tmp.<us> + flush: true + dir.create + orphan cleanup; nav_fix_pipeline.dart:448-457 and smart_outdoor_prefs_store.dart:294-299 reuse static $fileName.tmp without cleanup; tile_proxy_server.dart:554 omits flush: true; nav_fix_pipeline.dart omits dir.create(recursive: true); route_weather_timeline_service.dart:991-993 uses sync write/rename; trail_live_service.dart:64 writes directly without temp+rename.)*
- **Citat verbatim:**
```text
// app/lib/util/navigation/nav_fix_pipeline.dart:448-457
    final dir = await _directory();
    final tmp = File('${dir.path}/$fileName.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'strideM': double.parse(strideM.toStringAsFixed(3)),
        'savedAt': _clock().toUtc().toIso8601String(),
      }),
      flush: true,
    );
    await tmp.rename('${dir.path}/$fileName');

// app/lib/services/tile_proxy_server.dart:551-555
    final file = File(localPath);
    await file.parent.create(recursive: true);
    final partialFile = File(partialPath);
    await partialFile.writeAsBytes(bytes);
    await partialFile.rename(localPath);

// app/lib/services/route_weather_timeline_service.dart:991-993
    final tmpFile = File(p.join(dir.path, '$cacheFileName.tmp'));
    tmpFile.writeAsStringSync(jsonEncode(payload), flush: true);
    tmpFile.renameSync(p.join(dir.path, cacheFileName));
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked '\.rename' -- app/lib`
```text
25 matches across 15 files (sos_crypto_and_outbox.dart, group_session_store.dart,
nav_session_persistence.dart, live_outbox_store.dart, planner_poi_service.dart,
route_weather_timeline_service.dart, tile_proxy_server.dart, tile_repository_manager.dart,
trail_highlights_repository.dart, trail_live_service.dart, trail_nearby_places_service.dart,
crash_log.dart, crash_loop_guard.dart, nav_fix_pipeline.dart, nav_trace.dart,
smart_outdoor_prefs_store.dart, multi_day_plan_store.dart).
```
  - Verificare Faza 2: `git grep -n --untracked '\.rename' -- app/lib -> 25 .rename/.renameSync calls across 16 files in app/lib (plus 4 non-file-rename hits in list_detail_screen.dart / navigation_screen.dart and 1 non-atomic direct write at trail_live_service.dart:64).`

#### XDUP-05 — `CONFIRMED` (20-verify-20.md), severitate `medium`
- **Locație:** `web/src/lib/navigation/geo_math.ts:274-309`, `web/src/lib/navigation/nav_terrain_codec.ts:116-143`, `web/src/lib/navigation/trail_maneuver_synthesizer.ts:34-62`
- **Notă verificator:** Verbatim quotes and proof match (even finding a 4th copy at nav_terrain_codec.ts:254-280). Three+ duplicated smoothing/grade implementations in web/src/lib/navigation with divergent chord lengths (15m vs 20m), min run thresholds (0.5 vs 1), and clamping behavior. Medium severity; ~45 net lines removable. *(Quote check: PASS (web/src/lib/navigation/nav_terrain_codec.ts:116-143, web/src/lib/navigation/geo_math.ts:274-309, web/src/lib/navigation/trail_maneuver_synthesizer.ts:34-62); Guards: Verified vendor/maplibre-elevation-profile/tools.ts:smoothElevations is a distinct configurable-window Position[] helper, whereas the 3 cited modules in web/src/lib/navigation/ implement the exact same 5-point symmetric smoothing + chord-based grade logic with drifted parameters.)*
- **Citat verbatim:**
```text
// web/src/lib/navigation/nav_terrain_codec.ts:116-143
	const smoothEles = new Float64Array(count);
	for (let i = 0; i < count; i++) {
		const radius = Math.min(2, i, count - 1 - i);
		...
		smoothEles[i] = sum / (2 * radius + 1);
	}
	...
		out[i * TRACK_STRIDE + 4] = run > 0.5 ? ((smoothEles[i1] - smoothEles[i0]) / run) * 100 : 0;

// web/src/lib/navigation/trail_maneuver_synthesizer.ts (20m chord, run > 1, unclamped)
// vs web/src/lib/navigation/geo_math.ts (`smoothFivePoint`, `computeSmoothedGrades`, 15m chord, clamped [-100, 100])
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'smoothFivePoint|smoothElevations|radius = Math.min\(2' -- web/src/lib`
```text
Checked geo_math.ts:274-309, nav_terrain_codec.ts:116-143, and trail_maneuver_synthesizer.ts:34-62.
```
  - Verificare Faza 2: `git grep -n --untracked -E 'smoothFivePoint|smoothElevations|radius = Math.min\(2' -- web/src/lib -> confirmed 4 occurrences in web/src/lib/navigation/: geo_math.ts:274-309 (15m chord, run>0.5, clamped [-100,100]), trail_maneuver_synthesizer.ts:34-62 (20m chord, run>1, unclamped), and two copies in nav_terrain_codec.ts at lines 116-143 (15m chord, run>0.5, unclamped) and 254-280 (15m chord, run>0.5, clamped [-100,100]).`

#### XDUP-09 — `CONFIRMED` (20-verify-21.md), severitate `medium`
- **Locație:** `app/lib/services/tile_repository_manager.dart:308-342,406-435`, `app/lib/services/massif_offline_pack_service.dart:402-403,469-476,494-507`, `app/lib/util/region/disk_space.dart:113-120`
- **Notă verificator:** Confirmed real desync and duplication: MassifOfflinePackService gates packs at 1.15x free disk space, then delegates region archives to TileRepositoryManager.startVectorDownload/startDemDownload which gate at 1.75x via hasEnoughSpace, causing packs with 1.15x-1.75x free space to pass pre-check and fail during archive download. Vector/DEM download pipelines and bbox overlap logic are also duplicated. *(Quote check: PASS (app/lib/services/massif_offline_pack_service.dart:402,469-476; app/lib/util/region/disk_space.dart:113-120); Guards: Checked TileRepositoryManager.startVectorDownload (267-361) and startDemDownload (368-443) calling hasEnoughSpace (1.75x) vs MassifOfflinePackService.updateMassifPack/downloadMassifPack (672-691,794-812) checking 1.15x before calling startVectorDownload; checked bboxOverlaps in tile_repository_manager.dart vs overlappingRegionsForMassif in massif_offline_pack_service.dart:494-507.)*
- **Citat verbatim:**
```text
// app/lib/services/massif_offline_pack_service.dart:402,469-476
static const double diskSafetyMultiplier = 1.15;
...
static bool hasEnoughMassifDiskSpace({
  required int? freeBytes,
  required int totalEstimatedBytes,
}) {
  if (freeBytes == null) return false;
  final requiredBytes = (totalEstimatedBytes * diskSafetyMultiplier).ceil();
  return freeBytes >= requiredBytes;
}

// app/lib/util/region/disk_space.dart:113-120
bool hasEnoughSpace({
  required int? freeBytes,
  required int declaredSizeBytes,
  double safetyMultiplier = 1.75,
}) {
  if (freeBytes == null) return false;
  return freeBytes > declaredSizeBytes * safetyMultiplier;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'diskSafetyMultiplier|safetyMultiplier|28 \* 1024 \* 1024' -- app/lib`
```text
Verified `diskSafetyMultiplier = 1.15` (`>=`) in massif_offline_pack_service.dart:402, `safetyMultiplier = 1.75` (`>`) in disk_space.dart:116, and `28 * 1024 * 1024` fallback in both massif_offline_pack_service.dart:403 and tile_repository_manager.dart:176.
```
  - Verificare Faza 2: `git grep -n --untracked -E 'diskSafetyMultiplier|safetyMultiplier|28 \* 1024 \* 1024' -- app/lib -> diskSafetyMultiplier = 1.15 in massif_offline_pack_service.dart:402,474,672,794; safetyMultiplier = 1.75 in disk_space.dart:116,119; 28 * 1024 * 1024 in both massif_offline_pack_service.dart:403 and tile_repository_manager.dart:176`

#### XDUP-16 — `CONFIRMED` (20-verify-21.md), severitate `medium`
- **Locație:** `app/lib/services/power/mountain_power_engine.dart:40-43,94`, `web/src/lib/navigation/pwa_power_governor.ts:13-17,86-96`
- **Notă verificator:** TS PwaPowerGovernor wakes from stationary sleep on a single fix with speed >= 0.25 m/s (without accuracy check) or drift > 15 m, drifting from Dart MountainPowerEngine's 3-fix confirmation, 0.4 m/s threshold, and accuracy-scaled 8.5 m anchor radius. *(Quote check: PASS (app/lib/services/power/mountain_power_engine.dart:40-44,94; web/src/lib/navigation/pwa_power_governor.ts:13-17,86-89); Guards: Checked pwa_power_governor.ts:89 (no accuracy gate and no multi-fix wake confirmation, unlike ingestLinearAcceleration which documents 2-step cabin-table guard) vs mountain_power_engine.dart:91-97,317-328.)*
- **Citat verbatim:**
```text
// app/lib/services/power/mountain_power_engine.dart:40-44,94
  this.stationarySleepThreshold = const Duration(seconds: 90),
  this.statsFreezeGrace = const Duration(seconds: 15),
  this.stationaryAnchorRadiusMeters = 8.5,
  this.movingSpeedThresholdMps = 0.4,
...
static const int gpsMoveConsistentFixes = 3;

// web/src/lib/navigation/pwa_power_governor.ts:13-17,86-89
const STATIONARY_RADIUS_M = 8;
const STATIONARY_SPEED_MPS = 0.25;
const WAKE_DRIFT_M = 15;
const DEFAULT_SLEEP_AFTER_MS = 90_000;
const EXPEDITION_SLEEP_AFTER_MS = 45_000;
...
		const wakeThresholdM =
			this.state === "stationary_cabana_sleep" ? WAKE_DRIFT_M : STATIONARY_RADIUS_M;
		if (speedMps >= STATIONARY_SPEED_MPS || distFromAnchorM > wakeThresholdM) {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'stationaryAnchorRadiusMeters|STATIONARY_RADIUS_M|STATIONARY_SPEED_MPS|gpsMoveConsistentFixes' -- app/lib web/src`
```text
Verified `mountain_power_engine.dart:40-43,94` vs `pwa_power_governor.ts:13-17,86-96`.
```
  - Verificare Faza 2: `git grep -n --untracked -E 'stationaryAnchorRadiusMeters|STATIONARY_RADIUS_M|STATIONARY_SPEED_MPS|gpsMoveConsistentFixes' -- app/lib web/src -> Dart 8.5 m, 0.4 m/s, gpsMoveConsistentFixes = 3 at mountain_power_engine.dart:42-43,94,317,328 vs TS 8 m, 0.25 m/s, 15 m WAKE_DRIFT_M, single-fix wake at pwa_power_governor.ts:13-15,87-89`

#### XDUP-17 — `CONFIRMED` (20-verify-21.md), severitate `medium`
- **Locație:** `app/lib/util/navigation/trail_maneuver_synthesizer.dart:221-244`, `web/src/lib/navigation/trail_maneuver_synthesizer.ts:196-232`
- **Notă verificator:** Dart TrailManeuverSynthesizer omits TS's +-25 m turning-apex search and 8 m minimum chord filter and uses a 30 m vs 20 m endpoint margin, causing premature switchback turn placement before the true apex. *(Quote check: PASS (app/lib/util/navigation/trail_maneuver_synthesizer.dart:222-228; web/src/lib/navigation/trail_maneuver_synthesizer.ts:199-201,213,215); Guards: Checked trail_maneuver_synthesizer.dart:222-292 (only replaces previous turn within 60 m if turn tier increases, not for sharper angle within same tier, and has no inDist/outDist >= 8 m chord guard) vs trail_maneuver_synthesizer.ts:199-232.)*
- **Citat verbatim:**
```text
// app/lib/util/navigation/trail_maneuver_synthesizer.dart:222-228
  for (var i = 1; i < n - 1; i++) {
    final currDist = points[i].distanceM;
    if (currDist < 30.0 || totalDistM - currDist < 30.0) continue;
    final backIdx = _indexBehindBy(points, i, 25.0);
    final fwdIdx = _indexAheadBy(points, i, 25.0);
    if (backIdx == i || fwdIdx == i) continue;

// web/src/lib/navigation/trail_maneuver_synthesizer.ts:199-232
		const inDist = cumDist[i] - cumDist[inIdx];
		const outDist = cumDist[outIdx] - cumDist[i];
		if (inDist < 8 || outDist < 8) continue;
...
		if (cumDist[i] < 20 || totalDist - cumDist[i] < 20) continue;
		// Ensure this point is the local turning apex within +-25m.
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'isApex|currDist < 30|cumDist\[i\] < 20' -- app/lib web/src`
```text
Verified `trail_maneuver_synthesizer.dart:224-280` omits `inDist < 8 || outDist < 8` and `+-25m` apex selection, and skips `30m` at route endpoints vs TS `20m`.
```
  - Verificare Faza 2: `git grep -n --untracked -E 'isApex|currDist < 30|cumDist\[i\] < 20' -- app/lib web/src -> Dart currDist < 30.0 at line 224 vs TS cumDist[i] < 20 and +-25m isApex at lines 213,216-230`

#### XDUP-19 — `PARTLY` (20-verify-21.md), severitate `medium`
- **Locație:** `app/lib/util/emergency/gsm_viewshed.dart:513-516`, `web/src/lib/emergency/gsm_viewshed.ts:440-443`, `app/lib/util/emergency/salvamont_resolver.dart:123,138-247`, `web/src/lib/emergency/salvamont_resolver.ts:157,221-244`, `app/lib/util/emergency/rescue_coordinates.dart:296`
- **Parte exclusă la verificare:** Drop the claim that salvamont_resolver.dart:123 floors 45-degree sectors without rounding; line 123 uses ((bearing + 22.5) % 360.0) ~/ 45, which centers 45-degree sectors identically to round().
- **Notă verificator:** Confirmed that gsm_viewshed.dart:513 rejects partial-DEM LOS towers whenever any ray sample is missing (unlike TS's >= 25% coverage rule) and salvamont_resolver.dart omits TS's ro-bz-jandarmerie advisory near Nehoiu; the cardinal-rounding claim is refuted by source inspection. *(Quote check: PASS (web/src/lib/emergency/gsm_viewshed.ts:440-443; web/src/lib/emergency/salvamont_resolver.ts:221-232); Guards: Checked gsm_viewshed.dart:386,513 (evaluateTowerLos allows >= 25% terrain coverage, but evalSpot at line 513 rejects any tower with res.terrainGap == true i.e. skippedSamples > 0) vs gsm_viewshed.ts:442; checked salvamont_resolver.dart:120-125 (adds 22.5 before ~/ 45, mathematically centered like round()).)*
- **Citat verbatim:**
```text
// web/src/lib/emergency/gsm_viewshed.ts:440-443
			const res = evaluateTowerLos(sLat, sLon, sEle, t, dem);
			if (res.losClass === "terrain_unknown") unknownCount++;
			if (res.losClass === "clear_los" || res.losClass === "grazing_los") {

// web/src/lib/emergency/salvamont_resolver.ts:221-232
	let gendarmerieAdvisory: ResolvedSalvamontService | null = null;
	const bzSvc = dataset.services["ro-bz-jandarmerie"];
	if (bzSvc && isMountainZone && primary) {
		const distNehoiu = haversineMeters(lat, lon, 45.4239, 26.2961);
		if (distNehoiu <= 25_000) {
			gendarmerieAdvisory = {
				service: bzSvc,
				nearestPoint: primary.point,
				distanceM: distNehoiu,
			};
		}
	}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'ro-bz-jandarmerie|gendarmerieAdvisory|~/ 45' -- app/lib web/src`
```text
0 matches for `ro-bz-jandarmerie` or `gendarmerieAdvisory` in `app/lib`; `salvamont_resolver.dart:123` uses `(bearingDeg.round() % 360) ~/ 45` (flooring 45-degree sectors instead of `round()` used in `rescue_coordinates.dart:296` and `salvamont_resolver.ts:157`).
```
  - Verificare Faza 2: `git grep -n --untracked -E 'ro-bz-jandarmerie|gendarmerieAdvisory|~/ 45' -- app/lib web/src -> 0 matches for ro-bz-jandarmerie/gendarmerieAdvisory in app/lib; salvamont_resolver.dart:123 uses ((bearing + 22.5) % 360.0) ~/ 45 (NOT (bearingDeg.round() % 360) ~/ 45 as claimed)`

#### XDUP-21 — `PARTLY` (20-verify-21.md), severitate `medium`
- **Locație:** `app/lib/util/navigation/cold_start_warmup_gate.dart:11`, `app/lib/util/navigation/fix_plausibility_gate.dart:26,34`, `app/lib/util/navigation/gps_health_watchdog.dart:100`, `web/src/lib/navigation/route_map_matcher.ts:422-425`, `web/src/lib/navigation/gps_pace_coaster.ts:69,77,121`
- **Parte exclusă la verificare:** Drop the claim that ColdStartWarmupGate (12 m), FixPlausibilityGate (50 m/35 m/15 m), and GpsHealthWatchdog (150 m) are duplicated or conflicting canopy-corridor thresholds; those are distinct GNSS pipeline stages.
- **Notă verificator:** Confirmed that GpsPaceCoaster (TS lines 69,121 and Dart lines 112-115) duplicates and conflicts with RouteMapMatcher/TrackPositionMatcher's canopy-corridor formula (95 m uncapped floor vs 35 m..140 m cap, and 1.5*acc vs 2.2*acc for genuinelyOffTrail when acc > 25), while the other three Dart gate classes are unrelated pipeline stages. *(Quote check: PASS (app/lib/util/navigation/cold_start_warmup_gate.dart:11; app/lib/util/navigation/fix_plausibility_gate.dart:26,34; web/src/lib/navigation/route_map_matcher.ts:422-425; web/src/lib/navigation/gps_pace_coaster.ts:69,121); Guards: Checked cold_start_warmup_gate.dart (DI-1 initial lock), fix_plausibility_gate.dart (physical jump plausibility), and gps_health_watchdog.dart:100 (150 m GNSS health excursion detector) — distinct pipeline stages, not canopy-corridor formulas; checked navigate/+page.svelte:2144 combining coasterRes.suppressOffTrail and matched.isOffTrail.)*
- **Citat verbatim:**
```text
// app/lib/util/navigation/cold_start_warmup_gate.dart:11 & fix_plausibility_gate.dart:26,34
this.maxWarmupAccuracyM = 12.0,
this.maxAccuracyM = 50.0, // 35.0 while recording
static const double tierChangeMaxAccuracyM = 15.0;

// web/src/lib/navigation/route_map_matcher.ts:422-425
		if (acc > 25) {
			return Math.max(this.offTrailThresholdMeters, Math.min(140, 2.2 * acc));
		}
		return Math.max(this.offTrailThresholdMeters, Math.min(75, 1.5 * acc));

// web/src/lib/navigation/gps_pace_coaster.ts:69,121
			accuracy > 25 && crossTrackM <= Math.max(95, 2.2 * accuracy);
		const genuinelyOffTrail =
			!suppressOffTrail && crossTrackM > Math.max(35, Math.min(140, 1.5 * accuracy));
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'maxWarmupAccuracyM|maxAccuracyM|tierChangeMaxAccuracyM|2\.2 \* acc' -- app/lib web/src`
```text
Verified Dart `cold_start_warmup_gate.dart` (12m), `fix_plausibility_gate.dart` (50m/35m/15m), `gps_health_watchdog.dart` (150m excursion), TS `route_map_matcher.ts` (25m/75m/140m), and TS `gps_pace_coaster.ts` (25m/95m/35m/140m) each hardcode distinct accuracy ceilings.
```
  - Verificare Faza 2: `git grep -n --untracked -E 'maxWarmupAccuracyM|maxAccuracyM|tierChangeMaxAccuracyM|2\.2 \* acc' -- app/lib web/src -> confirmed gps_pace_coaster.ts:69 (max(95, 2.2 * acc)) and 121 (max(35, min(140, 1.5 * acc))) conflict with route_map_matcher.ts:422-425 (max(35, min(140, 2.2 * acc)))`

#### CORE-04 — `PARTLY` (20-verify-01.md), severitate `low`
- **Locație:** `app/lib/main.dart:68-112`, `app/lib/util/crash_log.dart:191-196`, `app/lib/util/crash_loop_guard.dart:87-94`, `app/lib/store/breadcrumb_slab_store.dart:29-65`, `app/lib/provider/welcome/welcome_seen_provider.dart:20-29`
- **Parte exclusă la verificare:** installCrashLogging() and CrashLoopGuard.instance.onLaunch() cannot safely run concurrently with/after trustUserCaCertificates() or openStore() because Wave F E1/E0b deliberately initializes crash logging first before anything that can crash; trustUserCaCertificates() must precede TileProxyServer; and resetStaleServerUsers() already early-returns at line 146 when no stale rows exist.
- **Notă verificator:** main() does make 4 redundant getApplicationDocumentsDirectory() platform-channel calls and awaits getApplicationSupportDirectory() + cookieDir checks sequentially instead of resolving appDocDir/appSupportDir once in parallel. However, the crash-safety/TLS/ObjectBox/proxy ordering is deliberate and resetStaleServerUsers already skips work when clean, making the remaining improvement a small startup micro-optimization (low). *(Quote check: PASS (app/lib/main.dart:68-110; lines 92-101 CookieJar and comment omitted between line 90 and line 102); Guards: Checked main.dart:68-125, CrashLog.init, CrashLoopGuard.onLaunch, trustUserCaCertificates, TileProxyServer.start, resetStaleServerUsers (line 146 early-returns if staleUsers.isEmpty), BreadcrumbSlabStore.forDirectory, WelcomeSeenStore.forDirectory.)*
- **Citat verbatim:**
```text
// app/lib/main.dart:68-111
  WidgetsFlutterBinding.ensureInitialized();
  await installCrashLogging();
  await CrashLoopGuard.instance.onLaunch();
  await trustUserCaCertificates();
  final appDocDir = await getApplicationDocumentsDirectory();
  final dbPath = p.join(appDocDir.path, "objectbox");
  final store = await openStore(directory: dbPath);
  final proxyServer = await TileProxyServer.start(store);
  ...
  if (!await cookieDir.exists()) {
    await cookieDir.create(recursive: true);
  }
  await resetStaleServerUsers(store, jar);
  unawaited(_raiseAmbientTileCacheSize());
  final appSupportDir = await getApplicationSupportDirectory();
  final breadcrumbSlabStore = BreadcrumbSlabStore.forDirectory(appSupportDir);
  final welcomeSeenStore = WelcomeSeenStore.forDirectory(appSupportDir);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'getApplicationDocumentsDirectory' -- app/lib/main.dart app/lib/util/crash_log.dart app/lib/util/crash_loop_guard.dart app/lib/services/tile_proxy_server.dart app/lib/provider/glyph_sprite_cache_provider.dart`
```text
app/lib/main.dart:80:  final appDocDir = await getApplicationDocumentsDirectory();
app/lib/util/crash_loop_guard.dart:60:  }) : _directory = directory ?? getApplicationDocumentsDirectory,
app/lib/util/crash_log.dart:194:  final log = CrashLog.instance;
app/lib/services/tile_proxy_server.dart:127:    final cachePaths = await resolveGlyphSpriteCachePaths();
```
  - Verificare Faza 2: `git grep -n --untracked -w 'getApplicationDocumentsDirectory' -- app/lib/main.dart app/lib/util/crash_log.dart app/lib/util/crash_loop_guard.dart app/lib/services/tile_proxy_server.dart app/lib/provider/glyph_sprite_cache_provider.dart -> 4 call sites (main.dart:80, glyph_sprite_cache_provider.dart:42 via TileProxyServer.start, crash_log.dart:34, crash_loop_guard.dart:60)`

#### CORE-06 — `CONFIRMED` (20-verify-01.md), severitate `low`
- **Locație:** `app/lib/theme/icons.dart:4-992`
- **Notă verificator:** 989 lines of unused Material Icons map (iconsMap) in app/lib/theme/icons.dart:4-992 with zero references across the repository. *(Quote check: PASS (app/lib/theme/icons.dart:4-10, 989-992); Guards: Searched entire repository (app, web, db, plugins, scripts) including tests and generated files; zero callers reference iconsMap anywhere.)*
- **Citat verbatim:**
```text
// app/lib/theme/icons.dart:4-10, 989-992
/// Icon data map for Material Icons
const Map<String, IconData> iconsMap = <String, IconData>{
  'ac_unit': Icons.ac_unit,
  'access_alarm': Icons.access_alarm,
...
  'zoom_in': Icons.zoom_in,
  'zoom_out': Icons.zoom_out,
  'zoom_out_map': Icons.zoom_out_map,
};
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'iconsMap' -- app/lib app/test`
```text
app/lib/theme/icons.dart:5:const Map<String, IconData> iconsMap = <String, IconData>{
```
  - Verificare Faza 2: `git grep -n --untracked -w 'iconsMap' -- app web db plugins scripts -> single match: app/lib/theme/icons.dart:5:const Map<String, IconData> iconsMap = <String, IconData>{`

#### CORE-09 — `CONFIRMED` (20-verify-01.md), severitate `low`
- **Locație:** `app/lib/provider/list/list_filter_provider.dart:8-26`, `app/lib/provider/account_scope_invalidation.dart:71-75`
- **Notă verificator:** ListFilterNotifier assigns a `late final ListFilter defaultFilter` inside build(), matching the exact pattern documented as a Riverpod rebuild trap in TrailFilterNotifier (where ref.invalidate/rebuild reuses the Notifier instance and throws LateInitializationError). Downgraded from medium to low because no current production caller invalidates or rebuilds listFilterProvider while mounted. *(Quote check: PASS (app/lib/provider/list/list_filter_provider.dart:8-22); Guards: Checked all callers of listFilterProvider (list_quick_filter_bar.dart, list_search_provider.dart, profile_lists_provider.dart) and account_scope_invalidation.dart. listFilterProvider is not currently in accountScopedProviders, build() watches no providers, and no caller currently invokes ref.invalidate(listFilterProvider).)*
- **Citat verbatim:**
```text
// app/lib/provider/list/list_filter_provider.dart:8-22
@riverpod
class ListFilterNotifier extends _$ListFilterNotifier {
  late final ListFilter defaultFilter;

  @override
  Future<ListFilter> build(String filterId) async {
    defaultFilter = const ListFilter(
      q: "",
      author: "",
      public: true,
      shared: true,
      sort: ListFilterSort.created,
      sortOrder: SortOrder.desc,
    );
    return defaultFilter;
  }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'late final' -- app/lib/provider/list app/lib/provider/trail/trail_filter_provider.dart`
```text
app/lib/provider/list/list_filter_provider.dart:9:  late final ListFilter defaultFilter;
app/lib/provider/trail/trail_filter_provider.dart:61:  /// Initialised at declaration, NOT `late` and NOT `late final`.
app/lib/provider/trail/trail_filter_provider.dart:63:  /// It was `late final` once: Riverpod keeps one Notifier instance alive
app/lib/provider/trail/trail_filter_provider.dart:64:  /// across rebuilds — only `build()` re-runs — so a `late final` field
```
  - Verificare Faza 2: `git grep -n --untracked 'late final' -- app/lib/provider/list app/lib/provider/trail/trail_filter_provider.dart -> matches list_filter_provider.dart:9 (plus generated _$args in .g.dart) and comment in trail_filter_provider.dart:61-79`

#### CORE-11 — `CONFIRMED` (20-verify-01.md), severitate `low`
- **Locație:** `app/lib/services/outbox/live_outbox.dart:735-801`
- **Notă verificator:** _flushOnce reloads the entire outbox JSON store and emits a Riverpod state update after every single item in the loop, in addition to _runFlushLoop's finally block calling _refreshStateFromStore(flushing: false). Downgraded from medium to low because the outbox typically holds a small number of offline items and flushing runs infrequently. *(Quote check: PASS (app/lib/services/outbox/live_outbox.dart:742-743, 795-801); Guards: Checked _runFlushLoop (calls _refreshStateFromStore(flushing: false) in finally at 737), _flushOnce (calls _refreshStateFromStore() at 799 after every dispatched/errored item), and WandererLayout (only reads firstConflict from liveOutboxProvider).)*
- **Citat verbatim:**
```text
// app/lib/services/outbox/live_outbox.dart:742-747, 795-801
Future<void> _flushOnce({required bool ignoreBackoff}) async {
  final snapshot = await _store.loadItems();
  ...
    } catch (e) {
      await _handleDispatchError(item, e);
    }
    if (ref.mounted) {
      await _refreshStateFromStore();
    }
  }
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_refreshStateFromStore' -- app/lib/services/outbox`
```text
app/lib/services/outbox/live_outbox.dart:451:    await _refreshStateFromStore();
app/lib/services/outbox/live_outbox.dart:475:    await _refreshStateFromStore();
app/lib/services/outbox/live_outbox.dart:561:    await _refreshStateFromStore();
app/lib/services/outbox/live_outbox.dart:608:    await _refreshStateFromStore();
app/lib/services/outbox/live_outbox.dart:701:    await _refreshStateFromStore();
app/lib/services/outbox/live_outbox.dart:737:        await _refreshStateFromStore(flushing: fal
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w '_refreshStateFromStore' -- app/lib/services/outbox -> 11 matches in live_outbox.dart (451, 475, 561, 608, 701, 737, 799, 822, 852, 864, 1287)`

#### CORE-13 — `CONFIRMED` (20-verify-01.md), severitate `low`
- **Locație:** `app/lib/models/live/trail_live_models.dart:4-91`, `app/lib/models/trail_highlight.dart:24-71`
- **Notă verificator:** Five small JSON primitive parser functions are duplicated identically between trail_live_models.dart and trail_highlight.dart. Downgraded from medium to low because it is a small duplication across only 2 files with no behavioral drift. *(Quote check: PASS (app/lib/models/live/trail_live_models.dart:36-46; app/lib/models/trail_highlight.dart:43-53; note line label 36-61 also spans _parseOptionalDouble); Guards: Inspected both files' parser implementations (identical behavior, differing only in local variable name val vs v). No other files in app/lib/models define these helpers.)*
- **Citat verbatim:**
```text
// app/lib/models/live/trail_live_models.dart:36-61
double _parseDouble(Object? raw, [double fallback = 0.0]) {
  if (raw is num) {
    final val = raw.toDouble();
    return val.isFinite ? val : fallback;
  }
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return fallback;
}
// app/lib/models/trail_highlight.dart:43-53
double _parseDouble(Object? raw, [double fallback = 0.0]) {
  if (raw is num) {
    final v = raw.toDouble();
    return v.isFinite ? v : fallback;
  }
  if (raw is String) {
    final v = double.tryParse(raw.trim());
    if (v != null && v.isFinite) return v;
  }
  return fallback;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_parseOptionalDate\|_parseOptionalString\|_parseDouble\|_parseInt\|_parseBool' -- app/lib/models`
```text
app/lib/models/live/trail_live_models.dart:4:DateTime? _parseOptionalDate(Object? raw) {
app/lib/models/live/trail_live_models.dart:12:String? _parseOptionalString(Object? raw) {
app/lib/models/live/trail_live_models.dart:36:double _parseDouble(Object? raw, [double fallback = 0.0]) {
app/lib/models/live/trail_live_models.dart:63:int _parseInt(Object? raw, [int fallback = 0]) {
app/lib/models/live/trail_live_models.dart:82:bool _parseBool(Object? raw, [bool fallback = false]) {
app/lib/models/tra
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w '_parseOptionalDate\|_parseOptionalString\|_parseDouble\|_parseInt\|_parseBool' -- app/lib/models -> 5 definitions in trail_live_models.dart (4, 12, 36, 63, 82) and 5 definitions in trail_highlight.dart (24, 37, 43, 55, 62)`

#### CORE-15 — `CONFIRMED` (20-verify-01.md), severitate `low`
- **Locație:** `app/lib/main.dart:758-824`, `app/lib/main.dart:958-1016`
- **Notă verificator:** Both resume methods duplicate the same ~45-line crash-loop, tracking-check, confirmation dialog, and decline-cleanup flow in main.dart. Downgraded from medium to low because it is a clean simplification across 2 methods in one file with no active bug. *(Quote check: PASS (app/lib/main.dart:766-784, 963-980); Guards: Inspected _maybeResumeNavigation (758-824) and _maybeResumeRecording (958-1016). Both run identical CrashLoopGuard safe-start, TraceletPositionSource.isTracking, AlertDialog, and decline-cleanup flows (only difference is ActiveRouteOverrideStore.clearDocumentsInBackground on nav decline, which _clearSavedSessionAfterCrashes already calls unconditionally).)*
- **Citat verbatim:**
```text
// app/lib/main.dart:766-784
  if (CrashLoopGuard.instance.isSafeStart) {
    final keep = await _askContinueAfterCrashes();
    if (keep == null) {
      _sosPresenter.releaseColdStart();
      return;
    }
    if (!keep) {
      await _clearSavedSessionAfterCrashes(store);
      return;
    }
    await _pushNavigationResume(row, response);
    return;
  }

  if (await TraceletPositionSource.isTracking()) {
    await _pushNavigationResume(row, response);
    return;
  }
// app/lib/main.dart:963-980
  if (CrashLoopGuard.instance.isSafeStart) {
    final keep = await _askContinueAfterCrashes();
    if (keep == null) {
      _sosPresenter.releaseColdStart();
      return;
    }
    if (!keep) {
      await _clearSavedSessionAfterCrashes(store);
      return;
    }
    await _pushRecordingResume(row);
    return;
  }

  if (await TraceletPositionSource.isTracking()) {
    await _pushRecordingResume(row);
    return;
  }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_askContinueAfterCrashes\|_clearSavedSessionAfterCrashes' -- app/lib/main.dart`
```text
app/lib/main.dart:767:      final keep = await _askContinueAfterCrashes();
app/lib/main.dart:774:        await _clearSavedSessionAfterCrashes(store);
app/lib/main.dart:964:      final keep = await _askContinueAfterCrashes();
app/lib/main.dart:970:        await _clearSavedSessionAfterCrashes(store);
app/lib/main.dart:1021:  Future<bool?> _askContinueAfterCrashes() async {
app/lib/main.dart:1048:  Future<void> _clearSavedSessionAfterCrashes(Store store) async {
```
  - Verificare Faza 2: `git grep -n --untracked -w '_askContinueAfterCrashes\|_clearSavedSessionAfterCrashes' -- app/lib/main.dart -> 6 matches at lines 767, 774, 964, 970, 1021, 1048`

#### CORE-16 — `CONFIRMED` (20-verify-02.md), severitate `low`
- **Locație:** `app/lib/i18n/app_en.arb:7`, `app/lib/i18n/app_en.arb:126`, `app/lib/i18n/app_en.arb:242`, `app/lib/i18n/app_en.arb:611`, `app/lib/i18n/app_en.arb:1189`, `app/lib/i18n/app_en.arb:1276`, `app/lib/i18n/app_en.arb:4846`, `app/lib/i18n/app_ro.arb:7`, `app/lib/i18n/app_ro.arb:126`, `app/lib/i18n/app_ro.arb:242`, `app/lib/i18n/app_ro.arb:611`, `app/lib/i18n/app_ro.arb:907`, `app/lib/i18n/app_ro.arb:949`, `app/lib/i18n/app_ro.arb:1606`
- **Notă verificator:** All 49 ARB keys have zero usages in Dart source, tests, native files, or scripts, and cleanly remove 517 lines across the 16 .arb files (158 in app_en.arb, 79 in app_ro.arb, 20 each in 14 sibling .arb files). *(Quote check: PASS (app/lib/i18n/app_en.arb:7,126,242,611,1189,1276,4846; app/lib/i18n/app_ro.arb:7,126,242,611,907,949,1606); Guards: Checked app_localizations*.dart, untranslated_messages.json, app/integration_test, app/android, app/ios, plugins, and scripts; zero references outside app/lib/i18n/*.arb and generated localization files.)*
- **Citat verbatim:**
```text
// app/lib/i18n/app_en.arb:7, 126, 242, 611, 1189, 1276, 4846
  "about_changelog": "What's new",
  "delete_account": "Delete Account",
  "trail_source_record": "Record trail",
  "regions_dem_toggle_label": "Download elevation data (DEM)",
  "sos_dialog_title": "SOS Emergency",
  "community_soon_title": "Community",
  "navClimbsTitle": "Upcoming climbs",
// app/lib/i18n/app_ro.arb:7, 126, 242, 611, 907, 949, 1606
  "about_changelog": "Noutăți",
  "delete_account": "Șterge contul",
  "trail_source_record": "Înregistrează traseu",
  "regions_dem_toggle_label": "Descarcă date de altitudine (DEM)",
  "sos_dialog_title": "SOS",
  "community_soon_title": "Comunitate",
  "navClimbsTitle": "Urcări pe traseu",
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `python3 -c 'import json, os, re; en=json.load(open("app/lib/i18n/app_en.arb")); keys={k for k in en if not k.startswith("@")}; corpus="\n".join(open(os.path.join(dp,fn),errors="ignore").read() for r in ["app/lib","app/test"] for dp,_,fns in os.walk(r) for fn in fns if fn.endswith(".dart") and not os.path.join(dp,fn).startswith("app/lib/i18n/app_localizations")); toks=set(re.findall(r"\b[a-zA-Z_][a-zA-Z0-9_]*\b", corpus)); unused=sorted(k for k in keys if k not in toks); print(len(keys), len(unused), unused[:15])'`
```text
1174 49 ['about_changelog', 'average_speed', 'community_soon_body', 'community_soon_title', 'confirm_deletion', 'delete_account', 'group_next_to_you', 'group_sheet_subtitle', 'group_tab_now', 'map_2d', 'map_mode_a11y', 'me_title', 'navClimbsAutoSwitchBoth', 'navClimbsAutoSwitchClimbs', 'navClimbsAutoSwitchLabel']
```
  - Cmd: `git grep -n --untracked -w 'about_changelog\|navClimbsTitle\|sos_dialog_title\|delete_account\|trail_source_record\|community_soon_title\|regions_dem_toggle_label' -- app/lib app/test`
```text
(matches only in app/lib/i18n/*.arb, app/lib/i18n/app_localizations*.dart, and app/lib/i18n/untranslated_messages.json; 0 matches in app/lib outside i18n and 0 in app/test)
```
  - Verificare Faza 2: `Re-ran Python token scan over app/lib and app/test (excluding app_localizations*.dart) -> 1174 total keys, 49 unused (same 15 leading keys); git ls-files scan across app/ and scripts/ outside app/lib/i18n/ -> other_hits: {}`

#### CORE-17 — `CONFIRMED` (20-verify-02.md), severitate `low`
- **Locație:** `app/lib/provider/list/list_search_provider.dart:13-86`
- **Notă verificator:** listSearchProvider, ListSearchNotifier, and ListSearchState are completely unused dead code (86 hand-written lines in list_search_provider.dart plus generated files). *(Quote check: PASS (app/lib/provider/list/list_search_provider.dart:12-35); Guards: Checked all production code, tests, plugins, and scripts; zero callers or test references exist.)*
- **Citat verbatim:**
```text
// app/lib/provider/list/list_search_provider.dart:12-40
@freezed
abstract class ListSearchState with _$ListSearchState implements PagedState {
  const factory ListSearchState({
    required List<ListSearchResult> lists,
    required int page,
    required int perPage,
    required int totalPages,
  }) = _ListSearchState;
...
@riverpod
class ListSearchNotifier extends _$ListSearchNotifier
    with PagedLoadMore<ListSearchState> {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'listSearchProvider\|ListSearchNotifier\|ListSearchState' -- app/lib app/test`
```text
app/lib/provider/list/list_search_provider.dart:13:abstract class ListSearchState with _$ListSearchState implements PagedState {
app/lib/provider/list/list_search_provider.dart:34:class ListSearchNotifier extends _$ListSearchNotifier
app/lib/provider/list/list_search_provider.g.dart:13:final listSearchProvider = ListSearchNotifierProvider._();
(plus generated .freezed.dart/.g.dart declarations only)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'ListSearchNotifier' / 'ListSearchState' / 'listSearchProvider' -- app web db plugins scripts -> matches only app/lib/provider/list/list_search_provider.dart and its generated .freezed.dart / .g.dart files.`

#### CORE-18 — `CONFIRMED` (20-verify-02.md), severitate `low`
- **Locație:** `app/lib/routes/library_screen.dart:13-100`, `app/lib/provider/router_provider.dart:454-457`
- **Notă verificator:** LibraryScreen is unreachable from production navigation because /library redirects to /saved?tab=mine, leaving library_screen.dart (100 lines) used only by widget/guard tests. *(Quote check: PASS (app/lib/routes/library_screen.dart:12-19; app/lib/provider/router_provider.dart:454-457); Guards: Checked router_provider.dart:262-264 and 454-457 (both redirect /library -> /saved?tab=mine) and app/test/routes/library_screen_remove_guard_test.dart (source-reading test on lib/routes/library_screen.dart that must be updated/retired alongside deletion).)*
- **Citat verbatim:**
```text
// app/lib/routes/library_screen.dart:12-20
/// Thin wrapper around [LibraryTrailList] preserved for existing routes/tests.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}
// app/lib/provider/router_provider.dart:454-457
        GoRoute(
          path: '/library',
          redirect: (context, state) => '/saved?tab=mine',
        ),
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'LibraryScreen' -- app/lib app/test`
```text
app/lib/components/saved/library_trail_list.dart:26:  /// Legacy full library view used by [LibraryScreen].
app/lib/components/saved/library_trail_list.dart:80:  /// Optional override for long-pressing a trail card (used by [LibraryScreen]).
app/lib/components/saved/library_trail_list.dart:150:    // "Ture fără cont" + upload button ONLY in Ale mele (and legacy LibraryScreen).
app/lib/routes/library_screen.dart:13:class LibraryScreen extends ConsumerStatefulWidget {
app/test/routes/library_scree
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'LibraryScreen' -- app web db plugins scripts and git grep -n --untracked 'library_screen\.dart' -- app -> matches only app/lib/routes/library_screen.dart, doc comments in library_trail_list.dart / trail_dropdown.dart / local_trail_provider.dart, and tests (library_screen_guest_section_test.dart, library_screen_remove_guard_test.dart, trail_dropdown_delete_gate_test.dart comment).`

#### CORE-19 — `CONFIRMED` (20-verify-02.md), severitate `low`
- **Locație:** `app/lib/models/settings.dart:39-58`, `app/lib/models/settings.dart:117`
- **Notă verificator:** enum NotificationType (lines 39-58) in app/lib/models/settings.dart has zero references in Dart production, generated, or test code. *(Quote check: PASS (app/lib/models/settings.dart:39-43,117); Guards: Checked app/lib/models/settings.freezed.dart and settings.g.dart (0 references to NotificationType); notification UI uses AppNotificationType in app/lib/models/app_notification.dart.)*
- **Citat verbatim:**
```text
// app/lib/models/settings.dart:39-44, 117
enum NotificationType {
  @JsonValue('trail_share')
  trailShare,
  @JsonValue('trail_like')
  trailLike,
...
    Map<String, NotificationPreference>? notifications,
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'NotificationType' -- app/lib app/test`
```text
app/lib/models/settings.dart:39:enum NotificationType {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'NotificationType' -- app web db plugins scripts -> only app/lib/models/settings.dart:39 in app/ (hits in db/ and web/ are separate Go/TS types).`

#### CORE-20 — `CONFIRMED` (20-verify-02.md), severitate `low`
- **Locație:** `app/lib/util/format.dart:84-95`
- **Notă verificator:** formatSpeed in app/lib/util/format.dart (12 body lines 84-95) is dead production code covered only by its own unit test group. *(Quote check: PASS (app/lib/util/format.dart:84-95); Guards: Checked app/test/util/format_test.dart:35-60; it only unit-tests formatSpeed itself, with zero production callers or other test usages.)*
- **Citat verbatim:**
```text
// app/lib/util/format.dart:84-95
String formatSpeed(double? kmh, {String unit = 'metric'}) {
  if (kmh == null || kmh.isNaN || kmh < 0) {
    return "-";
  }

  if (unit == "metric") {
    return "${kmh.toStringAsFixed(1)} km/h";
  } else {
    const double mphConversion = 0.621371;
    return "${(kmh * mphConversion).toStringAsFixed(1)} mph";
  }
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'formatSpeed' -- app/lib app/test`
```text
app/lib/util/format.dart:84:String formatSpeed(double? kmh, {String unit = 'metric'}) {
app/test/util/format_test.dart:6:// Tests for formatSpeed and formatElapsed (stats formatters).
app/test/util/format_test.dart:35:  group('formatSpeed', () {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'formatSpeed' -- app web db plugins scripts -> in app/, matches only app/lib/util/format.dart:84 and app/test/util/format_test.dart:6,35-58 (web/ hits are an independent TS function).`

#### CORE-22 — `CONFIRMED` (20-verify-02.md), severitate `low`
- **Locație:** `app/lib/store/account_data_purge.dart:94-103`, `app/lib/main.dart:718-721`, `app/lib/main.dart:817-820`
- **Notă verificator:** purgeAccountScopedBoxes removes ActiveNavigationEntity without deleting active_breadcrumb_v1.bin or resetting BreadcrumbSlabStore._persistedCount; downgraded to low because _maybeResume and NavResumeSeeds.decode prevent any cross-account UI data exposure, leaving only an orphaned slab file on disk until the next session starts. *(Quote check: PASS (app/lib/store/account_data_purge.dart:94-103; app/lib/main.dart:719-720,817-820); Guards: Checked main.dart:700-708 (_maybeResume returns early when active_nav.read(store) == null), nav_session_persistence.dart:261-266 (NavResumeSeeds.decode calls slab?.clear() whenever resumeSession == null), and auth_provider.dart:818,856.)*
- **Citat verbatim:**
```text
// app/lib/store/account_data_purge.dart:94-103
void purgeAccountScopedBoxes(Store store) {
  try {
    store.runInTransaction(TxMode.write, () {
      store.box<SettingsEntity>().removeAll();
      store.box<ActiveNavigationEntity>().removeAll();
    });
  } catch (_) {
// app/lib/main.dart:719-720
      active_nav.clear(store);
      ref.read(breadcrumbSlabStoreProvider)?.clear();
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'active_breadcrumb_v1\.bin\|BreadcrumbSlabStore' -- app/lib/store`
```text
app/lib/store/breadcrumb_slab_store.dart:24:class BreadcrumbSlabStore {
app/lib/store/breadcrumb_slab_store.dart:36:  static const String fileName = 'active_breadcrumb_v1.bin';
```
  - Verificare Faza 2: `git grep -n --untracked 'active_breadcrumb_v1\.bin\|BreadcrumbSlabStore\|breadcrumbSlabStoreProvider' -- app/lib -> active_nav.clear(store) is paired with breadcrumbSlabStoreProvider?.clear() in main.dart and NavSessionPersistence.clear(), but neither account_data_purge.dart nor auth_provider.dart clears BreadcrumbSlabStore or active_breadcrumb_v1.bin.`

#### CORE-23 — `CONFIRMED` (20-verify-02.md), severitate `low`
- **Locație:** `app/lib/provider/router_provider.dart:262-267`, `app/lib/provider/router_provider.dart:454-461`
- **Notă verificator:** Both resolveRouterRedirect (lines 262-267) and the GoRoute table (lines 454-461) define identical '/library' and '/list' redirects. *(Quote check: PASS (app/lib/provider/router_provider.dart:262-267,454-461); Guards: Checked app/test/provider/router_tabs_redirect_test.dart:100-101, which directly unit-tests resolveRouterRedirect for '/library' -> '/saved?tab=mine' and '/list' -> '/saved?tab=collections', confirming resolveRouterRedirect is the canonical redirect site (making GoRoute lines 454-461 redundant except during the initial auth-loading null return at line 232).)*
- **Citat verbatim:**
```text
// app/lib/provider/router_provider.dart:262-267
  if (path == '/library') {
    return '/saved?tab=mine';
  }
  if (path == '/list') {
    return '/saved?tab=collections';
  }
// app/lib/provider/router_provider.dart:454-461
        GoRoute(
          path: '/library',
          redirect: (context, state) => '/saved?tab=mine',
        ),
        GoRoute(
          path: '/list',
          redirect: (context, state) => '/saved?tab=collections',
        ),
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked "'/library'\|'/list'" -- app/lib/provider/router_provider.dart`
```text
app/lib/provider/router_provider.dart:262:  if (path == '/library') {
app/lib/provider/router_provider.dart:265:  if (path == '/list') {
app/lib/provider/router_provider.dart:455:          path: '/library',
app/lib/provider/router_provider.dart:459:          path: '/list',
```
  - Verificare Faza 2: `git grep -n --untracked "'/library'\|'/list'" -- app/lib/provider/router_provider.dart -> lines 262, 265, 455, 459.`

#### CORE-24 — `CONFIRMED` (20-verify-02.md), severitate `low`
- **Locație:** `app/lib/store/local_trail_store.dart:1016-1037`, `app/lib/store/local_trail_store.dart:1113-1133`
- **Notă verificator:** deleteLocalTrailRow (lines 1016-1037) and retireUploadedLocalTrail (lines 1113-1133) duplicate the same ~18-line demote-or-delete trail and waypoints block. *(Quote check: PASS (app/lib/store/local_trail_store.dart:1016-1037,1113-1133); Guards: Checked app/test/store/local_trail_retirement_gate_test.dart:128-165 and local_trail_scoping_gate_test.dart:60-140 — both parse the source bodies of retireUploadedLocalTrail and deleteLocalTrailRow for inline tokens ('shouldDeleteUploadedRow(', 'waypointBox.remove(', 'entity.owner = null'), so those source-gate tests must be updated if the duplicate block is extracted.)*
- **Citat verbatim:**
```text
// app/lib/store/local_trail_store.dart:1016-1037
    if (!shouldDeleteUploadedRow(entity.savedByUserIds)) {
      entity.owner = null;
      entity.localId = null;
      entity.pendingServerId = null;
      entity.syncState = TrailSyncState.synced;
      entity.syncAttempts = 0;
      entity.syncNextAttemptAt = null;
      entity.localPhotos = [];
      trailBox.put(entity);
      return LocalRowDeleteOutcome.demotedStillHeld;
    }

    final waypointBox = store.box<WaypointEntity>();
    for (final waypoint in entity.waypoints) {
      waypointBox.remove(waypoint.obxId);
    }
    trailBox.remove(entity.obxId);
    return LocalRowDeleteOutcome.removed;
// app/lib/store/local_trail_store.dart:1113-1133
    if (!shouldDeleteUploadedRow(entity.savedByUserIds)) {
      entity.owner = null;
      entity.localId = null;
      entity.pendingServerId = null;
      entity.syncState = TrailSyncState.synced;
      entity.syncAttempts = 0;
      entity.syncNextAttemptAt = null;
      entity.localPhotos = [];
      trailBox.put(entity);
      return (serverId: serverId, rowRemoved: false);
    }
    ...
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'shouldDeleteUploadedRow' -- app/lib/store/local_trail_store.dart`
```text
app/lib/store/local_trail_store.dart:134:bool shouldDeleteUploadedRow(List<String> savedByUserIds) =>
app/lib/store/local_trail_store.dart:1016:    if (!shouldDeleteUploadedRow(entity.savedByUserIds)) {
app/lib/store/local_trail_store.dart:1113:    if (!shouldDeleteUploadedRow(entity.savedByUserIds)) {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'shouldDeleteUploadedRow' -- app/lib/store/local_trail_store.dart -> lines 134, 976, 1016, 1045, 1113.`

#### GO-07 — `CONFIRMED` (20-verify-03.md), severitate `low`
- **Locație:** `db/services/live/memory_store.go:1073-1112`
- **Notă verificator:** Verified verbatim; downgraded from medium to low because zero work/allocations occur when no SOS is active and active SOS count is small, making this a clean hot-path allocation optimization. *(Quote check: PASS (db/services/live/memory_store.go:1079-1089); Guards: QueryActiveSos is called on every Heartbeat and State via queryLiveSnapshotFromStore. When s.sosByID is non-empty, lines 1083-1089 allocate activeResp := make(map[string]bool, len(rmap)) and iterate rmap for every active SOS before checking callerDeviceHash, trailID, or 5km Haversine proximity, discarding activeResp if matched is false. Mitigated when 0 SOS alerts are active globally.)*
- **Citat verbatim:**
```text
// db/services/live/memory_store.go:1079-1102
	for _, rec := range s.sosByID {
		if rec.Status != "active" {
			continue
		}
		rmap := s.responders[rec.ID]
		activeResp := make(map[string]bool, len(rmap))
		for dh, r := range rmap {
			if r.Status == "coming" && !r.LastSeen.Before(cutoff) {
				activeResp[dh] = true
			}
		}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'QueryActiveSos' -- db`
```text
db/routes/trail_live.go:443:	cachedSos, respBySos := store.QueryActiveSos(trailID, refLat, refLon, hasRefCoords, callerDeviceHash, now)
db/services/live/memory_store.go:1073:func (s *LiveMemoryStore) QueryActiveSos(trailID string, lat, lon float64, hasCoords bool, callerDeviceHash string, now time.Time) ([]CachedSosAlert, map[string]map[string]bool) {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'QueryActiveSos' -- db -> 2 matches: db/routes/trail_live.go:443; db/services/live/memory_store.go:1073`

#### GO-12 — `CONFIRMED` (20-verify-03.md), severitate `low`
- **Locație:** `db/routes/trail_live_store_bridge.go:306-387`
- **Notă verificator:** Verified verbatim; allocating and sorting index slices on already deterministically sorted slices is a small redundant per-heartbeat cost. *(Quote check: PASS (db/routes/trail_live_store_bridge.go:306-322); Guards: QueryVisibleReports (memory_store.go:990-995) and QueryActiveSos (memory_store.go:1105-1110) already sort deterministically (CreatedAt desc, ID desc). Only Heartbeat and State call computeLiveStateHash (via queryLiveSnapshotFromStore), and tests (trail_live_test.go:354-374) only assert 16-char hex length and equality across matching heartbeats. Note: inputs are sorted by CreatedAt desc then ID desc rather than ID asc, so removing repIdx/sosIdx changes hash order once per client cache.)*
- **Citat verbatim:**
```text
// db/routes/trail_live_store_bridge.go:306-322
func computeLiveStateHash(reports []TrailReportDto, sosAlerts []SosAlertDto) string {
	repIdx := make([]int, len(reports))
	for i := range repIdx {
		repIdx[i] = i
	}
	slices.SortFunc(repIdx, func(a, b int) int {
		return cmp.Compare(reports[a].ID, reports[b].ID)
	})
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'computeLiveStateHash' -- db`
```text
db/routes/trail_live.go:539:	stateHash := computeLiveStateHash(reports, sosAlerts)
db/routes/trail_live.go:600:	stateHash := computeLiveStateHash(reports, sosAlerts)
db/routes/trail_live_store_bridge.go:306:func computeLiveStateHash(reports []TrailReportDto, sosAlerts []SosAlertDto) string {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'computeLiveStateHash' -- db -> db/routes/trail_live.go:539,600; db/routes/trail_live_store_bridge.go:306`

#### GO-14 — `CONFIRMED` (20-verify-03.md), severitate `low`
- **Locație:** `db/routes/trail_live.go:301-412`, `db/routes/trail_live_store_bridge.go:77-186`
- **Notă verificator:** Verified verbatim. Downgraded from medium to low because this is 2 duplicated mapper pairs with identical current behavior (not 3+ places or active drift). *(Quote check: PASS (db/routes/trail_live.go:301-320; db/routes/trail_live_store_bridge.go:77-94); Guards: Field-by-field comparison confirms toTrailReportDto (trail_live.go:301-360) and toSosAlertDto (trail_live.go:362-412) are behaviorally identical to cachedReportToDto(recordToCachedReport(rec)) and cachedSosToDto(recordToCachedSos(rec), ...).)*
- **Citat verbatim:**
```text
// db/routes/trail_live.go:301-320
func toTrailReportDto(rec *core.Record) TrailReportDto {
	createdDT := rec.GetDateTime("created")
...
// db/routes/trail_live_store_bridge.go:77-94
func cachedReportToDto(rep live.CachedReport) TrailReportDto {
	createdStr := rep.CreatedAt.UTC().Format(time.RFC3339)
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'toTrailReportDto\|cachedReportToDto\|toSosAlertDto\|cachedSosToDto' -- db`
```text
db/routes/trail_live.go:301:func toTrailReportDto(rec *core.Record) TrailReportDto {
db/routes/trail_live.go:362:func toSosAlertDto(rec *core.Record, callerDeviceHash string, respondingDevices map[string]bool) SosAlertDto {
db/routes/trail_live.go:440:		reports[i] = cachedReportToDto(r)
db/routes/trail_live.go:446:		sosAlerts[i] = cachedSosToDto(s, callerDeviceHash, respBySos[s.ID])
db/routes/trail_live_store_bridge.go:77:func cachedReportToDto(rep live.CachedReport) TrailReportDto {
db/routes/t
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'toTrailReportDto\|cachedReportToDto\|toSosAlertDto\|cachedSosToDto' -- db -> 18 matches: 4 defs (trail_live.go:301,362; trail_live_store_bridge.go:77,148) + 14 call sites in trail_live.go and trail_live_sos_relay.go`

#### GO-16 — `CONFIRMED` (20-verify-03.md), severitate `low`
- **Locație:** `db/routes/trail_live_public.go:285-307`, `db/routes/trail_live.go:219-238`, `db/routes/trail_highlights.go:495-498`
- **Notă verificator:** Verified verbatim; all 32 inline checks duplicate group/wrapper middleware (with minor count note 32 vs 29). *(Quote check: PASS (db/routes/trail_live_public.go:287-288, 302-307); Guards: All /live/* routes sit under internal.BindFunc(RequireLiveInternalProxy) and all /api/v1/live/* routes wrap handlers with wrapPublicLiveRoute (which sets trusted context so verifyLiveInternalSecret returns nil). Direct unit tests (e.g. TestTrailLiveInternalSecretProtectionAndCollectionRules in trail_live_test.go:110) invoke handler methods directly without router middleware and must be updated to route through mux or RequireLiveInternalProxy if inline checks are removed. Actual redundant count is 32 (31 handler methods + 1 /map/ancpi-status wrapper) rather than 29.)*
- **Citat verbatim:**
```text
// db/routes/trail_live_public.go:287-288, 302-307
	internal := rtr.Group("/live")
	internal.BindFunc(RequireLiveInternalProxy)
...
	internal.GET("/map/ancpi-status", func(e *core.RequestEvent) error {
		if err := verifyLiveInternalSecret(e); err != nil {
			return err
		}
		return handler.Ancpi.Status(e)
	})
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'verifyLiveInternalSecret' -- db/routes`
```text
(31 matches: 1 func def, 1 in RequireLiveInternalProxy, 1 in internal /map/ancpi-status wrapper, and 28 at the top of TrailLiveHandler methods)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'verifyLiveInternalSecret' -- db/routes -> 34 matches: 1 def (trail_live.go:219), 1 in RequireLiveInternalProxy (trail_live.go:234), 1 in /live/map/ancpi-status wrapper (trail_live_public.go:303), and 31 at the top of TrailLiveHandler methods (trail_live.go, trail_highlights.go, trail_env.go, trail_leaderboard.go, trail_live_groups.go, trail_live_sos_relay.go, trail_live_sos_tombstone.go, trail_live_watch.go)`

#### GO-17 — `CONFIRMED` (20-verify-03.md), severitate `low`
- **Locație:** `db/util/geo.go:5-14`, `db/util/distance.go:5-18`, `db/services/live/spatial_grid.go:89-129`, `db/services/env/types.go:98-125`
- **Notă verificator:** Verified verbatim; clean consolidation of duplicate Haversine and polyline projection helpers. *(Quote check: PASS (db/util/geo.go:5-14; db/util/distance.go:5-18); Guards: HaversineDistance and HaversineDistanceMeters compute the exact same earthRadius=6371000m formula. live.DistanceToCorridorMeters ([][2]float64) and env.DistanceToCorridorMeters ([][]float64) compute the same planar point-to-polyline distance.)*
- **Citat verbatim:**
```text
// db/util/geo.go:5-14
func HaversineDistance(lat1 float64, lon1 float64, lat2 float64, lon2 float64) float64 {
	const earthRadiusKm = 6371
...
	return earthRadiusKm * c * 1000
}

// db/util/distance.go:5-18
func HaversineDistanceMeters(lat1 float64, lon1 float64, lat2 float64, lon2 float64) float64 {
	const earthRadius = 6371000.0
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'HaversineDistance\|DistanceToCorridorMeters' -- db`
```text
db/util/geo.go:5, db/util/distance.go:5, db/services/live/spatial_grid.go:89, db/services/env/types.go:98, plus callers in hooks, util, routes, services
```
  - Verificare Faza 2: `git grep -n --untracked -w 'HaversineDistance\|DistanceToCorridorMeters' -- db -> matches db/util/geo.go:5, db/util/distance.go:5, db/services/live/spatial_grid.go:89, db/services/env/types.go:98, plus callers in hooks, util, routes, services; plus pointToSegmentProjectionMeters in db/plugins/importer/importer.go:376`

#### GO-19 — `CONFIRMED` (20-verify-03.md), severitate `low`
- **Locație:** `db/routes/trail_leaderboard.go:98-130`, `db/routes/live_actor_auth.go:310-343`, `db/routes/trail_merge_routes.go:24,57`
- **Notă verificator:** Verified verbatim; clean removal of resolveLeaderboardCallerActorID in favor of ResolveOptionalActorID (and caching actor ID lookup in TrailMergeSuggest). *(Quote check: PASS (db/routes/trail_leaderboard.go:98-129); Guards: resolveLeaderboardCallerActorID duplicates ResolveOptionalActorID (live_actor_auth.go:310-343) except for sorting -is_local instead of filtering is_local = 1 (trail_leaderboard_test.go:63 sets is_local = true). In trail_merge_routes.go, line 24 (TrailMergeSuggest) needs only userActor.Id while line 57 (TrailMerge) requires the full *core.Record for GetSafeActorContext and trailmerge.Merge.)*
- **Citat verbatim:**
```text
// db/routes/trail_leaderboard.go:98-129
func resolveLeaderboardCallerActorID(e *core.RequestEvent, cache *ActorIDCache) string {
...
	actors, err := e.App.FindRecordsByFilter(
		"activitypub_actors",
		"user = {:uid}",
		"-is_local",
		1,
		0,
		dbx.Params{"uid": userRec.Id},
	)
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'resolveLeaderboardCallerActorID\|ResolveOptionalActorID' -- db`
```text
db/routes/live_actor_auth.go:310:func ResolveOptionalActorID(e *core.RequestEvent, cache *ActorIDCache) string {
db/routes/trail_highlights.go:200:		actorID = ResolveOptionalActorID(e, h.ActorCache)
db/routes/trail_leaderboard.go:98:func resolveLeaderboardCallerActorID(e *core.RequestEvent, cache *ActorIDCache) string {
db/routes/trail_leaderboard.go:172:	callerActorID := resolveLeaderboardCallerActorID(e, h.ActorCache)
db/routes/trail_live_public.go:215:			if actorID := ResolveOptionalActorID(e
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'resolveLeaderboardCallerActorID\|ResolveOptionalActorID' -- db -> 14 matches: live_actor_auth.go:310; trail_leaderboard.go:98,172; trail_highlights.go:200; trail_live_public.go:215; plus live_actor_auth_test.go`

#### GO-22 — `CONFIRMED` (20-verify-04.md), severitate `low`
- **Locație:** `db/util/polyline.go:175-181`
- **Notă verificator:** ComputePolyline is an unreferenced dead wrapper around ComputeTrailGeometry with zero callers anywhere in the repository. *(Quote check: PASS (db/util/polyline.go:175-181); Guards: Checked db/ and plugins/ including tests and ApplyGeometryFields in db/util/polyline.go:184; callers use ComputeTrailGeometry or ApplyGeometryFields directly and ComputePolyline has zero callers)*
- **Citat verbatim:**
```text
// db/util/polyline.go:175-181
func ComputePolyline(app core.App, r *core.Record) (string, error) {
	geometry, err := ComputeTrailGeometry(app, r)
	if err != nil {
		return "", err
	}
	return geometry.Polyline, nil
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'ComputePolyline' -- db plugins`
```text
db/util/polyline.go:175:func ComputePolyline(app core.App, r *core.Record) (string, error) {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'ComputePolyline' -- app web db plugins scripts Makefile .github -> matched only db/util/polyline.go:175`

#### GO-23 — `CONFIRMED` (20-verify-04.md), severitate `low`
- **Locație:** `db/util/email_templates.go:63-65`
- **Notă verificator:** GenerateHTML is an unreferenced dead wrapper around GenerateLocalizedHTML("en", ...) with zero callers. *(Quote check: PASS (db/util/email_templates.go:63-65); Guards: Checked all callers across db/, plugins/, scripts/, Makefile, and .github; callers use GenerateLocalizedHTML directly and GenerateHTML has zero callers)*
- **Citat verbatim:**
```text
// db/util/email_templates.go:63-65
func GenerateHTML(appUrl string, recipientName string, authorName string, notificationType NotificationType, metadata map[string]string) (string, error) {
	return GenerateLocalizedHTML("en", appUrl, recipientName, authorName, notificationType, metadata)
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'GenerateHTML' -- db plugins`
```text
db/util/email_templates.go:63:func GenerateHTML(appUrl string, recipientName string, authorName string, notificationType NotificationType, metadata map[string]string) (string, error) {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'GenerateHTML' -- app web db plugins scripts Makefile .github -> matched only db/util/email_templates.go:63`

#### GO-24 — `CONFIRMED` (20-verify-04.md), severitate `low`
- **Locație:** `db/pluginsystem/policy.go:226-229`, `db/pluginsystem/protocol.go:194-197`
- **Notă verificator:** Both ValidateConnectorStorageRedirect and TrackTransferPlan have zero references across the repository. *(Quote check: PASS (db/pluginsystem/policy.go:226-229, db/pluginsystem/protocol.go:194-197); Guards: Checked plugins/sdk/types.go and db/pluginsystem/* including tests; callers use ConnectorStorageRedirectOrigin directly, and TrackTransferPlan is absent from plugins/sdk/types.go and unused on the host side)*
- **Citat verbatim:**
```text
// db/pluginsystem/policy.go:226-229
func ValidateConnectorStorageRedirect(connector ResolvedConnectorTarget, initial *url.URL, redirected *url.URL) error {
	_, err := ConnectorStorageRedirectOrigin(connector, initial, redirected)
	return err
}

// db/pluginsystem/protocol.go:194-197
type TrackTransferPlan struct {
	Format   string          `json:"format"`
	Transfer HostRequestSpec `json:"transfer"`
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'ValidateConnectorStorageRedirect' -- db plugins && git grep -n --untracked -w 'TrackTransferPlan' -- db plugins`
```text
db/pluginsystem/policy.go:226:func ValidateConnectorStorageRedirect(connector ResolvedConnectorTarget, initial *url.URL, redirected *url.URL) error {
db/pluginsystem/protocol.go:194:type TrackTransferPlan struct {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'ValidateConnectorStorageRedirect' -- app web db plugins scripts -> matched only db/pluginsystem/policy.go:226; git grep -n --untracked -w 'TrackTransferPlan' -- app web db plugins scripts -> matched only db/pluginsystem/protocol.go:194`

#### GO-25 — `CONFIRMED` (20-verify-04.md), severitate `low`
- **Locație:** `db/routes/remote_media_prefetch.go:123-126`, `db/routes/remote_media_prefetch.go:145-149`
- **Notă verificator:** Both prepareRemoteTrailMedia (4 lines) and prepareRemoteListMedia (5 lines) in db/routes/remote_media_prefetch.go have zero callers. *(Quote check: PASS (db/routes/remote_media_prefetch.go:123-126); Guards: Checked db/routes/remote_media_prefetch.go:123-149 and callers across db/; callers use prepareCollectedRemoteTrailMedia / prepareRemoteMedia directly, leaving both wrapper helpers unreferenced)*
- **Citat verbatim:**
```text
// db/routes/remote_media_prefetch.go:123-126
func prepareRemoteTrailMedia(app core.App, ctx context.Context, trail *core.Record, origin, remoteID string, data map[string]any, canonical map[string]canonicalRemoteSummitLog) (context.Context, func(), error) {
	c := collectRemoteTrailMedia(app, trail, origin, remoteID, data)
	return prepareCollectedRemoteTrailMedia(app, ctx, c, canonical)
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'prepareRemoteTrailMedia' -- db plugins && git grep -n --untracked -w 'prepareRemoteListMedia' -- db plugins`
```text
db/routes/remote_media_prefetch.go:123:func prepareRemoteTrailMedia(app core.App, ctx context.Context, trail *core.Record, origin, remoteID string, data map[string]any, canonical map[string]canonicalRemoteSummitLog) (context.Context, func(), error) {
db/routes/remote_media_prefetch.go:145:func prepareRemoteListMedia(app core.App, ctx context.Context, list *core.Record, origin, remoteID string, data map[string]any) (context.Context, func(), error) {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'prepareRemoteTrailMedia' -- app web db plugins scripts -> matched only db/routes/remote_media_prefetch.go:123; git grep -n --untracked -w 'prepareRemoteListMedia' -- app web db plugins scripts -> matched only db/routes/remote_media_prefetch.go:145`

#### GO-26 — `CONFIRMED` (20-verify-04.md), severitate `low`
- **Locație:** `db/plugins/importer/importer.go:935-937`, `db/plugins/importer/importer.go:948-951`, `db/plugins/importer/importer.go:971-973`
- **Notă verificator:** categoryIDForActivityType is completely dead (3 removable lines), and categoryIDForImport / CategoryFromProviderMapping are thin wrappers used only by importer_test.go. *(Quote check: PASS (db/plugins/importer/importer.go:935-937,948-951,971-973); Guards: Checked db/plugins/importer/importer.go and db/plugins/importer/importer_test.go:271,317; categoryIDForActivityType has zero callers (even in tests), while categoryIDForImport and CategoryFromProviderMapping are called only in importer_test.go)*
- **Citat verbatim:**
```text
// db/plugins/importer/importer.go:935-937, 948-951, 971-973
func categoryIDForImport(app core.App, item pluginsystem.TrailImport, mapping map[string]CategoryMappingValue) string {
	return CategoryTargetForImport(app, item, mapping).CategoryID
}
...
func CategoryFromProviderMapping(app core.App, providerCategory string, mapping map[string]CategoryMappingValue) (string, bool) {
	target, matched := CategoryTargetFromProviderMapping(app, providerCategory, mapping)
	return target.CategoryID, matched
}
...
func categoryIDForActivityType(app core.App, activityType string) string {
	return categoryTargetForActivityType(app, activityType).CategoryID
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'categoryIDForActivityType\|categoryIDForImport\|CategoryFromProviderMapping' -- db plugins`
```text
db/plugins/importer/importer.go:935:func categoryIDForImport(...)
db/plugins/importer/importer_test.go:271:	if got := categoryIDForImport(...)
db/plugins/importer/importer.go:948:func CategoryFromProviderMapping(...)
db/plugins/importer/importer_test.go:317:	got, matched := CategoryFromProviderMapping(...)
db/plugins/importer/importer.go:971:func categoryIDForActivityType(...)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'categoryIDForActivityType\|categoryIDForImport\|CategoryFromProviderMapping' -- app web db plugins scripts -> matched importer.go:935,948,971 and importer_test.go:271,317,322`

#### GO-30 — `CONFIRMED` (20-verify-04.md), severitate `low`
- **Locație:** `db/routes/trail_merge_routes.go:80-84`
- **Notă verificator:** util.GetSafeActorContext's error is silently discarded before shadowing err in trailmerge.Merge; mitigated to low severity because line 57 ensures userActor is non-nil on valid requests. *(Quote check: PASS (db/routes/trail_merge_routes.go:80-84); Guards: Checked db/util/network.go:382-399 and db/routes/trail_merge_routes.go:57-85; userActor is non-nil after line 57-60 FindFirstRecordByData succeeds, so GetSafeActorContext will not error in normal HTTP calls, though silently discarding err violates error-checking invariants and would pass nil ctx into trailmerge.Merge if userActor were ever nil)*
- **Citat verbatim:**
```text
// db/routes/trail_merge_routes.go:80-84
		ctx, err := util.GetSafeActorContext(e.Request, userActor)

		if err := trailmerge.Merge(e.App, client, ctx, userActor, request.SourceTrailID, request.TargetTrailID, request.Settings); err != nil {
			return apis.NewBadRequestError(err.Error(), err)
		}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'GetSafeActorContext' -- db`
```text
db/routes/trail_merge_routes.go:80:		ctx, err := util.GetSafeActorContext(e.Request, userActor)
db/util/activitypub.go:103:func GetSafeActorContext(r *http.Request, actor *core.Record) (context.Context, error) {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'GetSafeActorContext' -- db -> matched trail_merge_routes.go:80 and 22 other call sites; db/routes/trail_merge_routes.go:80-82 confirms err is overwritten on line 82 without checking`

#### MAP-06 — `CONFIRMED` (20-verify-05.md), severitate `low`
- **Locație:** `app/lib/routes/map_screen.dart:142-156`, `app/lib/components/map/trail_layer.dart:90-169`, `app/lib/components/map/trail_layer.dart:217-254`
- **Notă verificator:** Only runs on discrete trail-selection/deselection taps rather than per-frame or per-GPS-fix, so impact is minor platform-channel churn and brief line flicker rather than a major bottleneck; clean simplification via updateGeoJsonSource. *(Quote check: PASS (app/lib/routes/map_screen.dart:142-155, app/lib/components/map/trail_layer.dart:229-234); Guards: Checked TrailLayer.remove (trail_layer.dart:155-169) and addPoints (90-148). remove() deliberately leaves _kTrailArrowImageId registered on the style, yet addPoints() -> _addArrowSymbolLayer() unconditionally re-calls style.addImageFromIconData and recreates the source and 3 layers on every trail selection.)*
- **Citat verbatim:**
```text
// app/lib/routes/map_screen.dart:142-155
  void _syncSelectedLine() {
    final style = _style;
    if (style == null) return;
    final pts = _selectedPolyline;
    _lineSync = _lineSync.then((_) async {
      if (!mounted || !identical(_style, style)) return;
      await _exploreTrailLayer.remove(style);
      if (!mounted || !identical(_style, style)) return;
      if (pts != null && pts.length >= 2 && identical(_selectedPolyline, pts)) {
        await _exploreTrailLayer.addPoints(style, pts);
      }
    })

// app/lib/components/map/trail_layer.dart:229-234
    await style.addImageFromIconData(
      id: _kTrailArrowImageId,
      iconData: Icons.arrow_right,
      size: 32,
      color: Colors.white,
    );
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_syncSelectedLine' -- app/lib`
```text
app/lib/routes/map_screen.dart:142:  void _syncSelectedLine() {
app/lib/routes/map_screen.dart:421:    _syncSelectedLine();
app/lib/routes/map_screen.dart:455:      _syncSelectedLine();
app/lib/routes/map_screen.dart:670:      _syncSelectedLine();
app/lib/routes/map_screen.dart:791:                _syncSelectedLine();
app/lib/routes/map_screen.dart:881:                        _syncSelectedLine();
app/lib/routes/map_screen.dart:910:                    _syncSelectedLine();
app/lib/routes/map_scree
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w '_syncSelectedLine' -- app/lib web db plugins scripts -> 9 hits (1 definition + 8 call sites in map_screen.dart); git grep -n --untracked 'updateGeoJsonSource' -- app/lib -> 15 hits confirming StyleController.updateGeoJsonSource is available and used elsewhere`

#### MAP-10 — `CONFIRMED` (20-verify-05.md), severitate `low`
- **Locație:** `app/lib/services/massif_offline_pack_service.dart:222-237`, `app/lib/services/massif_offline_pack_service.dart:595-643`, `app/lib/services/massif_offline_pack_service.dart:647-768`
- **Notă verificator:** MassifDeltaPlan, computeMassifDeltaPlan, and syncMassifDelta have zero production callers and are exercised only by massif_delta_sync_test.dart; marked 0 removable lines as test-only pending UI wiring. *(Quote check: PASS (app/lib/services/massif_offline_pack_service.dart:222-228,595,647); Guards: Checked settings_offline_regions_screen.dart, which calls TileRepositoryManager.updateAllOutdatedRegions rather than syncMassifDelta. Unit-tested in app/test/services/massif_delta_sync_test.dart.)*
- **Citat verbatim:**
```text
// app/lib/services/massif_offline_pack_service.dart:222-228, 595, 647
class MassifDeltaPlan {
  const MassifDeltaPlan({
    required this.massifId,
    required this.changedTrailIds,
    required this.outdatedRegionPaths,
    required this.estimatedDeltaBytes,
  });
...
  MassifDeltaPlan computeMassifDeltaPlan({
...
  Future<MassifDeltaPlan> syncMassifDelta({
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'syncMassifDelta' -- app/lib app/test`
```text
app/lib/services/massif_offline_pack_service.dart:647:  Future<MassifDeltaPlan> syncMassifDelta({
app/test/services/massif_delta_sync_test.dart:317:      'syncMassifDelta re-downloads strictly changed trails and outdated regions',
app/test/services/massif_delta_sync_test.dart:353:        final plan = await service.syncMassifDelta(
```
  - Cmd: `git grep -n --untracked -w 'computeMassifDeltaPlan' -- app/lib app/test`
```text
app/lib/services/massif_offline_pack_service.dart:595:  MassifDeltaPlan computeMassifDeltaPlan({
app/lib/services/massif_offline_pack_service.dart:646:  /// by [computeMassifDeltaPlan], enforcing the `1.15x` free-disk guard.
app/lib/services/massif_offline_pack_service.dart:660:    final plan = computeMassifDeltaPlan(
app/test/services/massif_delta_sync_test.dart:273:      'computeMassifDeltaPlan selects only trails with updated > local snapshot and regions with version > lastDownloadedVersion',
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'syncMassifDelta' -- app/lib app/test -> 3 hits (definition + massif_delta_sync_test.dart); git grep -n --untracked -w 'computeMassifDeltaPlan' -- app/lib app/test -> 5 hits (service + massif_delta_sync_test.dart); git grep -n --untracked -w 'MassifDeltaPlan' -- app/lib app/test -> 6 hits all inside massif_offline_pack_service.dart`

#### MAP-12 — `CONFIRMED` (20-verify-05.md), severitate `low`
- **Locație:** `app/lib/util/map/trail_flyover_controller.dart:31-38`, `app/lib/util/map/heading_math.dart:23-26`
- **Notă verificator:** Unused helper function with zero production or test callers. *(Quote check: PASS (app/lib/util/map/trail_flyover_controller.dart:33-38, app/lib/util/map/heading_math.dart:24-26); Guards: Checked entire trail_flyover_controller.dart and app/test; zero callers anywhere, and heading_math.dart already provides lerpBearing.)*
- **Citat verbatim:**
```text
// app/lib/util/map/trail_flyover_controller.dart:33-38
double lerpBearingShortestArc(double fromDeg, double toDeg, double t) {
  final a = ((fromDeg % 360.0) + 360.0) % 360.0;
  final b = ((toDeg % 360.0) + 360.0) % 360.0;
  final delta = ((b - a + 540.0) % 360.0) - 180.0;
  return ((a + delta * t) % 360.0 + 360.0) % 360.0;
}

// app/lib/util/map/heading_math.dart:24-26
double lerpBearing(double fromDeg, double toDeg, double t) {
  return normalizeHeading(fromDeg + shortestAngleDelta(fromDeg, toDeg) * t);
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'lerpBearingShortestArc' -- app/lib app/test`
```text
app/lib/util/map/trail_flyover_controller.dart:33:double lerpBearingShortestArc(double fromDeg, double toDeg, double t) {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'lerpBearingShortestArc' -- app/lib web db plugins scripts -> 1 hit (trail_flyover_controller.dart:33)`

#### MAP-13 — `CONFIRMED` (20-verify-05.md), severitate `low`
- **Locație:** `app/lib/services/tile_repository_manager.dart:267-361`, `app/lib/services/tile_repository_manager.dart:368-443`, `app/lib/services/tile_repository_manager.dart:507-567`
- **Notă verificator:** Substantial (~75 lines) duplicate download/disk-check/validation/cleanup lifecycle between Vector and DEM methods in TileRepositoryManager; downgraded from medium to low under §6 rubric since it is 2 copies in one file with no observed behavioral drift. *(Quote check: PASS (app/lib/services/tile_repository_manager.dart:280-292,381-393,512-520,559-566); Guards: Checked startVectorDownload (267-361) vs startDemDownload (368-443) and deleteRegion (507-526) vs deleteDemPackage (556-567). Only 2 copies inside the same file and no active behavioral drift between Vector and DEM paths.)*
- **Citat verbatim:**
```text
// app/lib/services/tile_repository_manager.dart:280-326 (vector) vs 381-427 (DEM)
    final root = (await getApplicationDocumentsDirectory()).path;
    final finalPath = regionVectorPath(root, path);
    final partPath = '$finalPath.part';

    final free = await freeDiskSpaceBytes(regionStorageDir(root, path));
    if (!hasEnoughSpace(
      freeBytes: free,
      declaredSizeBytes: region.vectorSize ?? 0,
    )) {
      final package = _getOrCreatePackage(region, dem: false);
      _updatePackageStatus(package, status: PackageStatus.error);
      return;
    }

// app/lib/services/tile_repository_manager.dart:512-520 vs 559-566
      for (final candidate in [
        finalPath,
        '$finalPath.part',
        '$finalPath.part.etag',
      ]) {
        final file = File(candidate);
        if (file.existsSync()) file.deleteSync();
      }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'deleteArchivePartAndEtag' -- app/lib`
```text
app/lib/services/resumable_archive_downloader.dart:7:void deleteArchivePartAndEtag(String partPath) {
app/lib/services/resumable_archive_downloader.dart:73:      deleteArchivePartAndEtag(partPath);
app/lib/services/resumable_archive_downloader.dart:112:        deleteArchivePartAndEtag(partPath);
app/lib/services/resumable_archive_downloader.dart:188:        deleteArchivePartAndEtag(partPath);
app/lib/services/resumable_archive_downloader.dart:208:        deleteArchivePartAndEtag(partPath);
app/l
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'deleteArchivePartAndEtag' -- app/lib web db plugins scripts -> 9 hits (resumable_archive_downloader.dart + tile_repository_manager.dart:314,345,415,430)`

#### MAP-16 — `CONFIRMED` (20-verify-05.md), severitate `low`
- **Locație:** `app/lib/components/map/drop_pin_nearby_trails_sheet.dart:85-108`, `app/lib/components/map/selected_trail_map_card.dart:136-140`, `app/lib/components/map/rail_station_layer.dart:129-163`
- **Notă verificator:** Small 4-clause train-station-coordinates predicate is duplicated 3 times across SelectedTrailMapCard and rail_station_layer (with map_screen.dart checking != 0 separately), while DropPinNearbyTrailsSheet uses a different distance-based rule for its Trail pill; downgraded to low as a minor duplication/consistency cleanup. *(Quote check: PASS (app/lib/components/map/drop_pin_nearby_trails_sheet.dart:85-94, app/lib/components/map/selected_trail_map_card.dart:136-140); Guards: Checked selected_trail_map_card.dart:136-140, rail_station_layer.dart:129-163, map_screen.dart:734-739, and drop_pin_nearby_trails_sheet.dart:85-108. SelectedTrailMapCard and rail_station_layer (x2) duplicate the exact 4-clause TrailSearchResult predicate; DropPinNearbyTrailsSheet operates on Trail and intentionally allows distance <= 3000m for its badge without needing station coordinates for routing.)*
- **Citat verbatim:**
```text
// app/lib/components/map/drop_pin_nearby_trails_sheet.dart:85-94
bool _hasNearbyTrainAccess(
  Trail trail,
  ({double lat, double lon}) trailhead,
) {
  if (trail.trainAccessible) return true;
  if (trail.railStationDistanceM > 0 &&
      trail.railStationDistanceM <= kDropPinTrainMaxDistanceM) {
    return true;
  }

// app/lib/components/map/selected_trail_map_card.dart:136-140
    final showTrainChip =
        trail.trainAccessible &&
        trail.railStationName.isNotEmpty &&
        trail.railStationLat != null &&
        trail.railStationLon != null;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'trainAccessible' -- app/lib/components/map`
```text
app/lib/components/map/drop_pin_nearby_trails_sheet.dart:89:  if (trail.trainAccessible) return true;
app/lib/components/map/rail_station_layer.dart:132:  if (!t.trainAccessible ||
app/lib/components/map/rail_station_layer.dart:149:  if (!t.trainAccessible ||
app/lib/components/map/selected_trail_map_card.dart:137:        trail.trainAccessible &&
```
  - Verificare Faza 2: `git grep -n --untracked -w 'trainAccessible' -- app/lib/components/map -> 6 hits (drop_pin_nearby_trails_sheet.dart:89, explore_quick_chips.dart:227,318, rail_station_layer.dart:132,149, selected_trail_map_card.dart:137)`

#### MAP-17 — `CONFIRMED` (20-verify-05.md), severitate `low`
- **Locație:** `app/lib/services/tile_repository_manager.dart:24-35`, `app/lib/util/region/coverage.dart:24-38`
- **Notă verificator:** Small 12-line AABB overlap helper duplicated between tile_repository_manager.dart and util/region/coverage.dart; 0 net removable lines if bboxOverlaps is kept as a @visibleForTesting delegating wrapper for existing tests. *(Quote check: PASS (app/lib/services/tile_repository_manager.dart:24-35, app/lib/util/region/coverage.dart:24-38); Guards: Checked algebraic equivalence (identical for all finite coordinates; bboxesOverlap additionally returns false on NaN whereas negated-disjoint bboxOverlaps returns true) and unit tests in tile_repository_manager_test.dart that call bboxOverlaps directly.)*
- **Citat verbatim:**
```text
// app/lib/services/tile_repository_manager.dart:24-35
bool bboxOverlaps({
  required double minLon,
  required double minLat,
  required double maxLon,
  required double maxLat,
  required LngLatBounds query,
}) {
  return !(maxLon < query.longitudeWest ||
      minLon > query.longitudeEast ||
      maxLat < query.latitudeSouth ||
      minLat > query.latitudeNorth);
}

// app/lib/util/region/coverage.dart:24-38
bool bboxesOverlap({
  required double aMinLon,
  required double aMinLat,
  required double aMaxLon,
  required double aMaxLat,
  required double bMinLon,
  required double bMinLat,
  required double bMaxLon,
  required double bMaxLat,
}) {
  return aMinLon <= bMaxLon &&
      aMaxLon >= bMinLon &&
      aMinLat <= bMaxLat &&
      aMaxLat >= bMinLat;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'bboxesOverlap' -- app/lib`
```text
app/lib/util/region/coverage.dart:24:bool bboxesOverlap({
app/lib/util/region/coverage.dart:44:    return bboxesOverlap(
```
  - Cmd: `git grep -n --untracked -w 'bboxOverlaps' -- app/lib`
```text
app/lib/services/tile_repository_manager.dart:24:bool bboxOverlaps({
app/lib/services/tile_repository_manager.dart:61:    if (!bboxOverlaps(
app/lib/services/tile_repository_manager.dart:110:    return bboxOverlaps(
```
  - Verificare Faza 2: `git grep -n --untracked -w 'bboxesOverlap' -- app/lib web db plugins scripts -> 2 hits in coverage.dart (+ 5 in coverage_test.dart); git grep -n --untracked -w 'bboxOverlaps' -- app/lib web db plugins scripts -> 6 hits in tile_repository_manager.dart (+ 3 in tile_repository_manager_test.dart)`

#### MAP-20 — `CONFIRMED` (20-verify-06.md), severitate `low`
- **Locație:** `app/lib/components/map/trail_view_layer.dart:87-131`, `app/lib/components/map/trail_view_layer.dart:180-217`
- **Notă verificator:** _sliceTrackRange does rescan the full track and recompute SphericalGreatCircle distances per segment highlight, but buildSegmentsGeoJson only runs on Trail View layer updates rather than per frame or GPS fix, calibrating severity to low. *(Quote check: PASS (app/lib/components/map/trail_view_layer.dart:87-103, 188-194); Guards: Checked callers via git grep -n --untracked -w 'TrailViewLayer' -- app/lib; TrailViewLayer.update is called on Trail View load/toggle in trail_detail_map_screen.dart:186 and route_planner_screen.dart:898,1336 (not per frame or per GPS fix).)*
- **Citat verbatim:**
```text
// app/lib/components/map/trail_view_layer.dart:87-103, 188-194
  static List<ml.Geographic> _sliceTrackRange(
    List<ml.Geographic> track,
    double startM,
    double endM,
  ) {
    ...
    for (var i = 1; i < track.length; i++) {
      final a = track[i - 1];
      final b = track[i];
      final segLen = ml.SphericalGreatCircle(a).distanceTo(b);
...
    for (final hl in highlights) {
      if (hl.kind != TrailHighlightKind.segment) continue;
      final sliced = _sliceTrackRange(
        track,
        hl.alongTrackStartM,
        hl.alongTrackEndM,
      );
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'buildSegmentsGeoJson' -- app/lib app/test`
```text
app/lib/components/map/trail_view_layer.dart:180:  static String buildSegmentsGeoJson({
app/lib/components/map/trail_view_layer.dart:234:    final segmentsData = buildSegmentsGeoJson(
app/test/components/trail/trail_view_viewer_sheet_test.dart:339:                TrailViewLayer.buildSegmentsGeoJson(
```
  - Verificare Faza 2: `git grep -n --untracked -w 'buildSegmentsGeoJson' -- app/lib app/test -> TrailViewLayer.buildSegmentsGeoJson defined at trail_view_layer.dart:180, called at trail_view_layer.dart:234 and trail_view_viewer_sheet_test.dart:339 (plus unrelated top-level buildSegmentsGeoJson in app/lib/util/route/segment.dart).`

#### MAP-23 — `CONFIRMED` (20-verify-06.md), severitate `low`
- **Locație:** `app/lib/services/massif_offline_pack_service.dart:887-946`
- **Notă verificator:** Cancellation during downloadBatch emits completedTrails: 0 instead of the number of trails already completed prior to cancellation; low UI/progress bug. *(Quote check: PASS (app/lib/services/massif_offline_pack_service.dart:894-906, 928-941); Guards: Checked TrailDownloadBatchQueue.downloadBatch (trail_download_service.dart:343-386); on cancel it throws DioException.requestCancelled which enters catch block at massif_offline_pack_service.dart:928-942, emitting hardcoded completedTrails: 0 even if onTrailCompleted had already incremented bytesDone.)*
- **Citat verbatim:**
```text
// app/lib/services/massif_offline_pack_service.dart:894-906, 928-941
          onTrailCompleted: (completed, total, _) {
            bytesDone += perTrailBytes;
            if (!controller.isClosed) {
              controller.add(
                MassifDownloadProgress(
                  ...
                  completedTrails: completed,
...
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) {
          if (!controller.isClosed) {
            controller.add(
              MassifDownloadProgress(
                massifId: massif.id,
                massifName: massif.name,
                completedTrails: 0,
                totalTrails: missingTrails.length,
                bytesDone: bytesDone,
                totalEstimatedBytes: estimate.totalEstimatedBytes,
                isCancelled: true,
              ),
            );
          }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'isCancelled: true' -- app/lib/services/massif_offline_pack_service.dart`
```text
app/lib/services/massif_offline_pack_service.dart:843:          isCancelled: true,
app/lib/services/massif_offline_pack_service.dart:939:                isCancelled: true,
```
  - Verificare Faza 2: `git grep -n --untracked 'isCancelled: true' -- app/lib/services/massif_offline_pack_service.dart -> lines 843, 939`

#### MAP-25 — `CONFIRMED` (20-verify-06.md), severitate `low`
- **Locație:** `app/lib/components/map/selected_trail_map_card.dart:115-122`
- **Notă verificator:** SelectedTrailMapCard.build executes synchronous File.existsSync() stat I/O on the UI thread for local trails on rebuild; low severity. *(Quote check: PASS (app/lib/components/map/selected_trail_map_card.dart:115-121); Guards: Checked SelectedTrailMapCard.build (selected_trail_map_card.dart:108-125); no async cache or guard wraps File(localPath).existsSync().)*
- **Citat verbatim:**
```text
// app/lib/components/map/selected_trail_map_card.dart:115-122
    final String? localPath = trail.localPhotos.isNotEmpty
        ? trail.localPhotos.first
        : null;
    final String? localFile =
        trail.isLocal && localPath != null && File(localPath).existsSync()
        ? localPath
        : null;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'existsSync()' -- app/lib/components`
```text
app/lib/components/base/wanderer_photo.dart:46:          if (!File(localPath!).existsSync()) {
app/lib/components/map/selected_trail_map_card.dart:119:        trail.isLocal && localPath != null && File(localPath).existsSync()
```
  - Verificare Faza 2: `git grep -n --untracked 'existsSync()' -- app/lib/components -> selected_trail_map_card.dart:119, post_tour_highlight_wizard_sheet.dart:520, nearby_trail_row.dart:66, trail_card.dart:47, trail_list_item.dart:43`

#### MAP-26 — `CONFIRMED` (20-verify-06.md), severitate `low`
- **Locație:** `app/lib/provider/map_style_json_provider.dart:137-145`, `app/lib/util/map/raster_layer_composer.dart:58-78`
- **Notă verificator:** Unnecessary ~260 KB JSON encode+decode round-trip on every non-default map style composition; low severity. *(Quote check: PASS (app/lib/provider/map_style_json_provider.dart:137-144; app/lib/util/map/raster_layer_composer.dart:70); Guards: Checked app/assets/map/wanderer_light.json (260K) and wanderer_dark.json (262K), and inspected raster_layer_composer.dart:58-255; composeSatelliteAndRasterOverlays only mutates top-level sources/layers collections, yet deep-copies the freshly jsonDecode-d ~260 KB style via jsonDecode(jsonEncode(baseStyle)).)*
- **Citat verbatim:**
```text
// app/lib/provider/map_style_json_provider.dart:137-145
    final composed = composeSatelliteAndRasterOverlays(
      jsonDecode(substituted) as Map<String, dynamic>,
      baseMode: baseMode,
      activeOverlays: activeOverlays,
      rainViewerTileTemplate: rainViewerTpl,
      satelliteDate: satelliteDate,
    );
    styleJson = jsonEncode(composed);

// app/lib/util/map/raster_layer_composer.dart:70
  final out = jsonDecode(jsonEncode(baseStyle)) as Map<String, dynamic>;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'composeSatelliteAndRasterOverlays' -- app/lib`
```text
app/lib/provider/map_style_json_provider.dart:137:    final composed = composeSatelliteAndRasterOverlays(
app/lib/util/map/raster_layer_composer.dart:58:Map<String, dynamic> composeSatelliteAndRasterOverlays(
```
  - Verificare Faza 2: `git grep -n --untracked -w 'composeSatelliteAndRasterOverlays' -- app/lib -> map_style_json_provider.dart:137, raster_layer_composer.dart:58 (plus 9 calls in app/test)`

#### MAP-27 — `CONFIRMED` (20-verify-06.md), severitate `low`
- **Locație:** `app/lib/components/map/location_follow_controller.dart:210-226`, `app/lib/components/map/location_follow_controller.dart:302-305`, `app/lib/components/map/rail_station_layer.dart:193-216`
- **Notă verificator:** Both widgets perform side effects (stream management / timers and post-frame provider writes) inside build(); low severity. *(Quote check: PASS (app/lib/components/map/location_follow_controller.dart:302-304; app/lib/components/map/rail_station_layer.dart:203-215); Guards: Checked location_follow_controller.dart:210-305 (guarded against duplicate subscription via identical(posStream, _boundPosStream) / identical(compassStream, _boundCompassStream), though stream binding/cancellation and _bearingTicker.stop() occur inside build()) and rail_station_layer.dart:193-216 (Map3dHint.build mutates _hasShown, cancels/starts Timer, and schedules addPostFrameCallback).)*
- **Citat verbatim:**
```text
// app/lib/components/map/location_follow_controller.dart:302-305
  @override
  Widget build(BuildContext context) {
    _bindStreams();

// app/lib/components/map/rail_station_layer.dart:203-216
    if (!is3d) {
      if (_hasShown) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ref.read(map3dHintDismissedProvider.notifier).markDismissed();
          }
        });
      }
      return const SizedBox.shrink();
    }

    _hasShown = true;
    _scheduleAutoHide();
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'Map3dHint' -- app/lib`
```text
app/lib/components/map/rail_station_layer.dart:168:class Map3dHint extends ConsumerStatefulWidget {
app/lib/routes/map_screen.dart:1531:                child: Map3dHint(),
```
  - Verificare Faza 2: `git grep -n --untracked -w 'Map3dHint' -- app/lib -> rail_station_layer.dart:168 and map_screen.dart:1531`

#### MAP-28 — `CONFIRMED` (20-verify-06.md), severitate `low`
- **Locație:** `app/lib/services/resumable_archive_downloader.dart:110-135`, `app/lib/services/resumable_archive_downloader.dart:192-220`
- **Notă verificator:** Both the off-by-one HTTP 416 retry condition and the stale .etag retention on ETag-less 200 OK responses are present; low edge-case severity. *(Quote check: PASS (app/lib/services/resumable_archive_downloader.dart:111-116, 124-128); Guards: Inspected resumable_archive_downloader.dart:70-232; lines 192 and 217 guard retries with attempt < maxAutoRetries (2 retries), while HTTP 416 at line 113 uses attempt <= maxAutoRetries (3 retries). On 200 OK without an ETag header (respEtag.isEmpty), etagFile is not deleted, leaving any prior .etag on disk for future If-Range headers.)*
- **Citat verbatim:**
```text
// app/lib/services/resumable_archive_downloader.dart:111-128
      if (statusCode == HttpStatus.requestedRangeNotSatisfiable) {
        deleteArchivePartAndEtag(partPath);
        if (attempt <= maxAutoRetries) {
          attempt++;
          continue;
        }
...
      final respEtag =
          response.headers.value(HttpHeaders.etagHeader)?.trim() ?? '';
      if (respEtag.isNotEmpty) {
        await etagFile.writeAsString(respEtag, flush: true);
      }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'maxAutoRetries' -- app/lib/services/resumable_archive_downloader.dart`
```text
app/lib/services/resumable_archive_downloader.dart:51:  ///   times from `partFile.lengthSync()`.
app/lib/services/resumable_archive_downloader.dart:63:  int maxAutoRetries = 2,
app/lib/services/resumable_archive_downloader.dart:113:        if (attempt <= maxAutoRetries) {
app/lib/services/resumable_archive_downloader.dart:192:      if (_isTransientNetworkFailure(e) && attempt < maxAutoRetries) {
app/lib/services/resumable_archive_downloader.dart:217:        if (attempt < maxAutoRetries) {
```
  - Verificare Faza 2: `git grep -n --untracked 'maxAutoRetries' -- app/lib/services/resumable_archive_downloader.dart -> lines 51, 63, 113, 192, 217`

#### MAP-29 — `PARTLY` (20-verify-06.md), severitate `low`
- **Locație:** `app/lib/routes/map_screen.dart:175-205`, `app/lib/routes/map_screen.dart:459-502`, `app/lib/routes/map_screen.dart:1650-1690`, `app/lib/routes/profile_trail_map_screen.dart:110-171`, `app/lib/routes/profile_trail_map_screen.dart:357-420`
- **Parte exclusă la verificare:** Trail<->TrailSearchResult mappers (_trailToSearchResult and _searchResultToTrail) exist only in map_screen.dart and are not duplicated in profile_trail_map_screen.dart.
- **Notă verificator:** The sheet animation, _mapCovered/Offstage, _retryOnline, and offline/empty sheet state boilerplate is genuinely duplicated between MapScreen and ProfileTrailMapScreen (line drift to 607 in profile_trail_map_screen.dart), while the Trail<->TrailSearchResult mapper claim applies only to map_screen.dart. *(Quote check: PASS (app/lib/routes/profile_trail_map_screen.dart:158-171; app/lib/routes/map_screen.dart:459, 1650 signatures only); Guards: Inspected map_screen.dart:175-205, 314-365, 459-502, 1650-1690 and profile_trail_map_screen.dart:110-185, 357-425, 606-610; sheet animation/_mapCovered/Offstage/_retryOnline/_buildSheetOfflineState boilerplate is duplicated (even noted in comments at lines 359, 376), but _trailToSearchResult and _searchResultToTrail exist only in map_screen.dart.)*
- **Citat verbatim:**
```text
// app/lib/routes/map_screen.dart:459-461, 1650-1653
  TrailSearchResult _trailToSearchResult(Trail trail) { ... } // 44 lines
  Trail _searchResultToTrail(TrailSearchResult r) { ... } // 41 lines

// app/lib/routes/profile_trail_map_screen.dart:158-171
  void _onSheetSizeChanged() {
    _sheetSize.value = _sheetController.size;
    _mapCovered.value = _sheetController.size >= sheetMaxSize;
    if (_sheetController.size >= sheetMaxSize) { ... }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked '_mapCovered' -- app/lib/routes`
```text
app/lib/routes/map_screen.dart:183:  final ValueNotifier<bool> _mapCovered = ValueNotifier<bool>(false);
app/lib/routes/map_screen.dart:317:    _mapCovered.value = size >= sheetMaxSize;
app/lib/routes/map_screen.dart:360:    _mapCovered.dispose();
app/lib/routes/map_screen.dart:771:            valueListenable: _mapCovered,
app/lib/routes/profile_trail_map_screen.dart:118:  final ValueNotifier<bool> _mapCovered = ValueNotifier<bool>(false);
app/lib/routes/profile_trail_map_screen.dart:160:    _ma
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked '_mapCovered' -- app/lib/routes -> map_screen.dart:183,317,360,771 and profile_trail_map_screen.dart:118,160,184,607; git grep -n --untracked '_trailToSearchResult\|_searchResultToTrail' -- app/lib/routes/ -> only map_screen.dart:428,459,1641,1650`

#### NAV-06 — `PARTLY` (20-verify-07.md), severitate `low`
- **Locație:** `app/lib/routes/navigation_screen.dart:5653-5670`, `app/lib/routes/navigation_screen.dart:5700-5714`, `app/lib/components/navigation/nav_button_row.dart:41-54`
- **Parte exclusă la verificare:** prematurely dismissing active climb during normal stats -> elevation expansion
- **Notă verificator:** _programmaticClimbExpandDepth indeed decrements in the first postFrameCallback before toggle()'s 300ms animateTo runs/completes (unlike lines 5680-5684 which await animateTo.whenComplete), rendering the depth guard ineffective during toggle(). However, in normal stats -> elevation expansion _elevationSheetWasExpanded is false until size >= snaps.elevation - 0.04, so _onSheetExtentChanged does not prematurely dismiss the active climb. Re-graded high -> low. *(Quote check: PASS (app/lib/routes/navigation_screen.dart:5657-5670; app/lib/components/navigation/nav_button_row.dart:41-54); Guards: app/lib/routes/navigation_screen.dart:484, 5700-5714 (_onSheetExtentChanged sets _elevationSheetWasExpanded = true only when showingElevation && size >= snaps.elevation - 0.04, and clears it when size <= snaps.stats + 0.02))*
- **Citat verbatim:**
```text
// app/lib/routes/navigation_screen.dart:5657-5670
    _programmaticClimbExpandDepth++;
    if (!_sheetElevationToggle.showingElevation) {
      _sheetElevationToggle.toggle(
        sheetController: _sheetController,
        elevationSheetSize: elevationSnap,
        statsSnapSize: statsSnap,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_programmaticClimbExpandDepth > 0) _programmaticClimbExpandDepth--;
      });
      return;
    }
// app/lib/components/navigation/nav_button_row.dart:41-52
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed &&
            generation == _toggleGeneration &&
            _showingElevation &&
            sheetController.isAttached) {
          unawaited(
            sheetController.animateTo(elevationSheetSize, ...),
          );
        }
      });
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w _programmaticClimbExpandDepth -- app/lib/routes/navigation_screen.dart`
```text
app/lib/routes/navigation_screen.dart:485:  int _programmaticClimbExpandDepth = 0;
app/lib/routes/navigation_screen.dart:5657:    _programmaticClimbExpandDepth++;
app/lib/routes/navigation_screen.dart:5665:        if (_programmaticClimbExpandDepth > 0) {
app/lib/routes/navigation_screen.dart:5666:          _programmaticClimbExpandDepth--;
app/lib/routes/navigation_screen.dart:5681:              if (_programmaticClimbExpandDepth > 0) {
app/lib/routes/navigation_screen.dart:5682:                _p
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w _programmaticClimbExpandDepth -- app/lib/routes/navigation_screen.dart -> 9 matches (485, 5657, 5665, 5666, 5681, 5682, 5688, 5689, 5709)`

#### NAV-09 — `CONFIRMED` (20-verify-07.md), severitate `low`
- **Locație:** `app/lib/routes/navigation_screen.dart:4788-4795`
- **Notă verificator:** NavigationScreen.build schedules an addPostFrameCallback calling host?.renameSession(loadedTrailName) on every widget rebuild. Re-graded medium -> low because ActiveNavigationHost.renameSession guards `if (s == null || trailName.isEmpty || s.trailName == trailName) return;`, preventing redundant state updates or rebuilds. *(Quote check: PASS (app/lib/routes/navigation_screen.dart:4788-4795); Guards: app/lib/services/navigation/active_navigation_host.dart:140-144 (renameSession early-returns when s.trailName == trailName))*
- **Citat verbatim:**
```text
// app/lib/routes/navigation_screen.dart:4788-4795
    final trailAsync = ref.watch(trailProvider(_activeTrailId));
    final loadedTrailName = trailAsync.value?.name;
    if (loadedTrailName != null && loadedTrailName.isNotEmpty) {
      final host = _hostController;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        host?.renameSession(loadedTrailName);
      });
    }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w renameSession -- app/lib`
```text
app/lib/routes/navigation_screen.dart:4793:        host?.renameSession(loadedTrailName);
app/lib/services/navigation/active_navigation_host.dart:140:  void renameSession(String trailName) {
```
  - Verificare Faza 2: `git grep -n --untracked -w renameSession -- app/lib -> 2 matches (navigation_screen.dart:4793; active_navigation_host.dart:140)`

#### NAV-10 — `CONFIRMED` (20-verify-07.md), severitate `low`
- **Locație:** `app/lib/services/navigation/nav_track_progress_controller.dart:611-616`, `app/lib/services/navigation/nav_track_progress_controller.dart:1632`, `app/lib/services/navigation/nav_track_progress_controller.dart:1685-1697`
- **Notă verificator:** If off-trail triggers while _spawnWorker is still starting (_terrainWorker == null), recomputeOffTrailReroute records _rerouteGate and returns without scheduling a follow-up on worker ready. Re-graded medium -> low because if no backtrack exists (_offTrailNotifier.value == null) the next GPS fix (~1s) retries immediately, and otherwise _rerouteGate retries after 10s/20m. *(Quote check: PASS (app/lib/services/navigation/nav_track_progress_controller.dart:611-616,1685-1697); Guards: app/lib/services/navigation/nav_track_progress_controller.dart:1157-1163 (_offTrailNotifier.value == null triggers recompute on next GPS fix; otherwise _rerouteGate fires after 10s/20m), 1730-1747 (setOffTrailSheetOpen))*
- **Citat verbatim:**
```text
// app/lib/services/navigation/nav_track_progress_controller.dart:611-616
        _terrainWorker = worker;
        _terrainWorkerFailedAt = null;
        await worker.prefetchCorridor(corridorGeos);
        if (_isActive()) {
          updateSolarForecast();
        }
// app/lib/services/navigation/nav_track_progress_controller.dart:1685-1697
    if (_terrainWorkerRequested) {
      final failedAt = _terrainWorkerFailedAt;
      if (failedAt != null &&
          _clock().difference(failedAt) >= _kWorkerRetryInterval) {
        _terrainWorkerFailedAt = null;
        _retryTerrainWorkerSpawn?.call();
      }
      _publishOffTrailOptions();
      if (_latestBacktrack != null) _syncChosenVisualsAndEta();
      return;
    }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w _terrainWorkerRequested -- app/lib`
```text
app/lib/services/navigation/nav_track_progress_controller.dart:297:  bool _terrainWorkerRequested = false;
app/lib/services/navigation/nav_track_progress_controller.dart:573:    _terrainWorkerRequested = true;
app/lib/services/navigation/nav_track_progress_controller.dart:1685:    if (_terrainWorkerRequested) {
```
  - Verificare Faza 2: `git grep -n --untracked -w _terrainWorkerRequested -- app/lib -> 3 matches (nav_track_progress_controller.dart:297,573,1685)`

#### NAV-13 — `CONFIRMED` (20-verify-07.md), severitate `low`
- **Locație:** `app/lib/util/navigation/off_trail_router.dart:1338-1371`, `app/lib/util/navigation/gps_pace_coaster.dart:251-290`, `app/lib/util/navigation/eta_calculator.dart:391-430`, `app/lib/util/navigation/ridge_sunset_calculator.dart:224-248`
- **Notă verificator:** The binary search and linear interpolation over List<NavTrackPoint>.distanceM is duplicated across 4 utilities (with minor span-threshold drift: >0.0 vs >1e-6). Re-graded medium -> low because each copy is small (~15 lines) and eta_calculator only shares the segment-index/t calculation rather than a full NavTrackPoint return. *(Quote check: PASS (app/lib/util/navigation/off_trail_router.dart:1350-1365; app/lib/util/navigation/ridge_sunset_calculator.dart:227-240); Guards: eta_calculator.dart is imported by all three other files; eta_calculator._segmentIndexFor returns segment index for separate List<double> series while the other three interpolate distinct projections)*
- **Citat verbatim:**
```text
// app/lib/util/navigation/off_trail_router.dart:1350-1365
    var lo = 0;
    var hi = trailPoints.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (trailPoints[mid].distanceM <= alongM) { lo = mid; } else { hi = mid; }
    }
    final a = trailPoints[lo]; final b = trailPoints[hi];
    final span = b.distanceM - a.distanceM;
    final t = span > 0.0 ? ((alongM - a.distanceM) / span).clamp(0.0, 1.0) : 0.0;
// app/lib/util/navigation/ridge_sunset_calculator.dart:227-240
  var lo = 0;
  var hi = pts.length - 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) >> 1;
    if (pts[mid].distanceM <= distM) { lo = mid; } else { hi = mid; }
  }
  final a = pts[lo]; final b = pts[hi];
  final span = b.distanceM - a.distanceM;
  final t = span > 1e-6 ? ((distM - a.distanceM) / span).clamp(0.0, 1.0) : 0.0;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'while (hi - lo > 1)' -- app/lib/util/navigation`
```text
app/lib/util/navigation/eta_calculator.dart:394:    while (hi - lo > 1) {
app/lib/util/navigation/gps_pace_coaster.dart:280:    while (hi - lo > 1) {
app/lib/util/navigation/off_trail_router.dart:1352:    while (hi - lo > 1) {
app/lib/util/navigation/ridge_sunset_calculator.dart:229:  while (hi - lo > 1) {
```
  - Verificare Faza 2: `git grep -n --untracked 'while (hi - lo > 1)' -- app/lib/util/navigation -> 4 matches (eta_calculator.dart:394, gps_pace_coaster.dart:280, off_trail_router.dart:1352, ridge_sunset_calculator.dart:229)`

#### NAV-14 — `CONFIRMED` (20-verify-07.md), severitate `low`
- **Locație:** `app/lib/routes/navigation_screen.dart:2029-2060`, `app/lib/util/navigation/voice_cue_planner.dart:382-425`
- **Notă verificator:** _maneuverStartMetersForResponse in NavigationScreen and _resolveManeuverStartMeters in VoiceCuePlanner duplicate the same ~30-line cumulative-distance builder. Re-graded medium -> low (only 2 copies, small pure computation, no drift). *(Quote check: PASS (app/lib/routes/navigation_screen.dart:2032-2049; app/lib/util/navigation/voice_cue_planner.dart:391-409); Guards: navigation_screen.dart:1981,2029,5482 and voice_cue_planner.dart:382-425)*
- **Citat verbatim:**
```text
// app/lib/routes/navigation_screen.dart:2032-2049
    if (response.shape.length >= 2) {
      final cumM = List<double>.filled(response.shape.length, 0.0);
      for (var i = 1; i < response.shape.length; i++) {
        final prev = response.shape[i - 1];
        final cur = response.shape[i];
        if (prev.length >= 2 && cur.length >= 2) {
          final d = ml.SphericalGreatCircle(
            ml.Geographic(lat: prev[0], lon: prev[1]),
          ).distanceTo(ml.Geographic(lat: cur[0], lon: cur[1]));
          cumM[i] = cumM[i - 1] + (d.isFinite ? d : 0.0);
        } else { cumM[i] = cumM[i - 1]; }
      }
// app/lib/util/navigation/voice_cue_planner.dart:391-409
    if (response.shape.length >= 2) {
      final cumM = List<double>.filled(response.shape.length, 0.0);
      for (var i = 1; i < response.shape.length; i++) {
        final prev = response.shape[i - 1];
        final cur = response.shape[i];
        if (prev.length >= 2 && cur.length >= 2) {
          final d = SphericalGreatCircle(
            Geographic(lat: prev[0], lon: prev[1]),
          ).distanceTo(Geographic(lat: cur[0], lon: cur[1]));
          cumM[i] = cumM[i - 1] + (d.isFinite ? d : 0.0);
        } else { cumM[i] = cumM[i - 1]; }
      }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'cumM\[' -- app/lib/routes/navigation_screen.dart app/lib/util/navigation/voice_cue_planner.dart`
```text
app/lib/routes/navigation_screen.dart:2041:          cumM[i] = cumM[i - 1] + (d.isFinite ? d : 0.0);
app/lib/routes/navigation_screen.dart:2043:          cumM[i] = cumM[i - 1];
app/lib/routes/navigation_screen.dart:2048:          cumM[m.beginShapeIndex.clamp(0, response.shape.length - 1).toInt()],
app/lib/util/navigation/voice_cue_planner.dart:400:          cumM[i] = cumM[i - 1] + (d.isFinite ? d : 0.0);
app/lib/util/navigation/voice_cue_planner.dart:402:          cumM[i] = cumM[i - 1];
app/lib/
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked 'cumM\[' -- app/lib/routes/navigation_screen.dart app/lib/util/navigation/voice_cue_planner.dart -> 6 matches (2041,2043,2048 and 400,402,409)`

#### NAV-15 — `CONFIRMED` (20-verify-07.md), severitate `low`
- **Locație:** `app/lib/routes/navigation_screen.dart:5251`, `app/lib/components/navigation/nav_stats_sheet.dart:128,187,276`, `app/lib/components/navigation/nav_status_strip.dart:36,58`
- **Notă verificator:** onSelectOffTrailMode is write-only callback plumbing from NavigationScreen through NavStatsSheet into NavStatusStrip and is never read. *(Quote check: PASS (app/lib/routes/navigation_screen.dart:5251; app/lib/components/navigation/nav_stats_sheet.dart:128,187,276; app/lib/components/navigation/nav_status_strip.dart:36,58); Guards: nav_status_strip.dart (full file has no reads of onSelectOffTrailMode); 3 widget tests pass no-op `(_) {}`)*
- **Citat verbatim:**
```text
// app/lib/routes/navigation_screen.dart:5251
                        onSelectOffTrailMode: _trackProgress.selectOffTrailMode,
// app/lib/components/navigation/nav_stats_sheet.dart:187, 276
  final ValueChanged<OffTrailMode>? onSelectOffTrailMode;
...
                      onSelectOffTrailMode: onSelectOffTrailMode,
// app/lib/components/navigation/nav_status_strip.dart:36, 58
    this.onSelectOffTrailMode,
...
  final ValueChanged<OffTrailMode>? onSelectOffTrailMode;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w onSelectOffTrailMode -- app`
```text
app/lib/components/navigation/nav_stats_sheet.dart:128:    this.onSelectOffTrailMode,
app/lib/components/navigation/nav_stats_sheet.dart:187:  final ValueChanged<OffTrailMode>? onSelectOffTrailMode;
app/lib/components/navigation/nav_stats_sheet.dart:276:                      onSelectOffTrailMode: onSelectOffTrailMode,
app/lib/components/navigation/nav_status_strip.dart:36:    this.onSelectOffTrailMode,
app/lib/components/navigation/nav_status_strip.dart:58:  final ValueChanged<OffTrailMode>? onS
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w onSelectOffTrailMode -- app web db plugins scripts -> 9 matches (6 in nav_stats_sheet/nav_status_strip/navigation_screen, 3 in widget tests; zero reads)`

#### NAV-16 — `CONFIRMED` (20-verify-07.md), severitate `low`
- **Locație:** `app/lib/components/navigation/gps_diagnostics_sheet.dart:13-15,162-165`, `app/lib/components/navigation/nav_status_strip.dart:97-98`
- **Notă verificator:** gpsHealthListenableProvider always evaluates to null and has zero override sites in production or test code. *(Quote check: PASS (app/lib/components/navigation/gps_diagnostics_sheet.dart:13-15,162-165; app/lib/components/navigation/nav_status_strip.dart:97-98); Guards: Entire repository checked for overrideWith/overrideWithValue; zero overrides exist)*
- **Citat verbatim:**
```text
// app/lib/components/navigation/gps_diagnostics_sheet.dart:13-15
final gpsHealthListenableProvider = Provider<ValueListenable<GpsHealthSnapshot>?>(
  (ref) => null,
);
// app/lib/components/navigation/gps_diagnostics_sheet.dart:162-165
    final listenable =
        widget.snapshotListenable ??
        ref.watch(gpsHealthListenableProvider) ??
        _defaultSnapshot;
// app/lib/components/navigation/nav_status_strip.dart:97-98
    final effectiveHealthListenable =
        gpsHealthListenable ?? ref.watch(gpsHealthListenableProvider);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w gpsHealthListenableProvider -- app`
```text
app/lib/components/navigation/gps_diagnostics_sheet.dart:13:final gpsHealthListenableProvider = Provider<ValueListenable<GpsHealthSnapshot>?>(
app/lib/components/navigation/gps_diagnostics_sheet.dart:164:        ref.watch(gpsHealthListenableProvider) ??
app/lib/components/navigation/nav_status_strip.dart:98:        gpsHealthListenable ?? ref.watch(gpsHealthListenableProvider);
```
  - Verificare Faza 2: `git grep -n --untracked -w gpsHealthListenableProvider -- app web db plugins scripts -> 3 matches (gps_diagnostics_sheet.dart:13,164; nav_status_strip.dart:98)`

#### NAV-17 — `CONFIRMED` (20-verify-07.md), severitate `low`
- **Locație:** `app/lib/components/navigation/nav_button_row.dart:102-125`, `app/lib/routes/navigation_screen.dart:5292-5303`
- **Notă verificator:** showingElevation, statsProviderInstance, onTogglePause, and onToggleElevation on NavButtonRow are never read in build(), and the ListenableBuilder(listenable: _sheetElevationToggle) in navigation_screen.dart:5289-5305 only exists to pass the unused showingElevation parameter. *(Quote check: PASS (app/lib/components/navigation/nav_button_row.dart:102-107,117-120,122; app/lib/routes/navigation_screen.dart:5292-5298); Guards: Checked nav_button_row.dart:127-265 and app/test/components/navigation/* (3 test files pass unused arguments to NavButtonRow))*
- **Citat verbatim:**
```text
// app/lib/components/navigation/nav_button_row.dart:102-122
    this.showingElevation = false,
    this.statsProviderInstance,
    this.groupSessionListenable,
    this.onTogglePause,
    required this.onConfirmExit,
    this.onToggleElevation,
  final bool showingElevation;
  final NavigationStatsNotifierProvider? statsProviderInstance;
  final ValueListenable<GroupSessionModel?>? groupSessionListenable;
  final VoidCallback? onTogglePause;
  final VoidCallback? onToggleElevation;
// app/lib/routes/navigation_screen.dart:5292-5298
                        return NavButtonRow(
                          isRecording: widget.isRecording,
                          savingTrack: _savingTrack,
                          showingElevation:
                              _sheetElevationToggle.showingElevation,
                          statsProviderInstance: _statsProviderInstance,
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'showingElevation\|statsProviderInstance\|onTogglePause\|onToggleElevation' -- app/lib/components/navigation/nav_button_row.dart`
```text
app/lib/components/navigation/nav_button_row.dart:19:    : _showingElevation = initialShowingElevation,
app/lib/components/navigation/nav_button_row.dart:22:  bool _showingElevation;
app/lib/components/navigation/nav_button_row.dart:27:  bool get showingElevation => _showingElevation;
app/lib/components/navigation/nav_button_row.dart:36:    if (!_showingElevation) {
app/lib/components/navigation/nav_button_row.dart:39:      _showingElevation = true;
app/lib/components/navigation/nav_button_row.d
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -e 'showingElevation' -e 'statsProviderInstance' -e 'onTogglePause' -e 'onToggleElevation' -- app/lib/components/navigation/nav_button_row.dart -> only NavSheetElevationToggleController (lines 19-72) and NavButtonRow constructor/fields (lines 102-122); zero reads in build()`

#### NAV-18 — `CONFIRMED` (20-verify-08.md), severitate `low`
- **Locație:** `app/lib/services/tracelet_position_source.dart:63,88-90,483-499`
- **Notă verificator:** isMovingStream, _movingController, _onSpeedMotionChange, and _motionSub have zero listeners anywhere in the codebase and actively maintain an unused broadcast stream and native onSpeedMotionChange subscription. *(Quote check: PASS (app/lib/services/tracelet_position_source.dart:63,88-90,483-486); Guards: Checked app/lib, app/test, plugins, and TraceletPositionSource.detach()/dispose(); comments at lines 88-89 and 481-482 explicitly note nothing listens to isMovingStream and speedStationaryDelay=86400 prevents stationary transitions. Not covered by any §3 known decision.)*
- **Citat verbatim:**
```text
// app/lib/services/tracelet_position_source.dart:63, 88-90
  final _movingController = StreamController<bool>.broadcast();
...
  /// Still exposed for compatibility; nothing in the app listens to it.
  /// The power engine (`MountainPowerEngine`) is the only motion authority.
  Stream<bool> get isMovingStream => _movingController.stream;
// app/lib/services/tracelet_position_source.dart:483-486
  void _onSpeedMotionChange(tl.SpeedMotionEvent event) {
    if (_movingController.isClosed) return;
    _movingController.add(event.state != tl.SpeedMotionState.stationary);
  }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w isMovingStream -- app`
```text
app/lib/services/tracelet_position_source.dart:90:  Stream<bool> get isMovingStream => _movingController.stream;
```
  - Verificare Faza 2: `git grep -n --untracked -w isMovingStream -- app db web plugins scripts -> only app/lib/services/tracelet_position_source.dart:90; _movingController and _onSpeedMotionChange appear only inside TraceletPositionSource (lines 63, 90, 245, 483-485, 499).`

#### NAV-19 — `CONFIRMED` (20-verify-08.md), severitate `low`
- **Locație:** `app/lib/services/navigation/nav_lock_screen_presenter.dart:13-15`
- **Notă verificator:** Empty private-constructor placeholder class NavLockScreenSnapshot has zero references anywhere in the repo. *(Quote check: PASS (app/lib/services/navigation/nav_lock_screen_presenter.dart:13-15); Guards: Checked app/lib, app/test, db, web, plugins, and scripts; active snapshot classes in the same file are NavLockSnapshot and NavWearableCuePayload, leaving NavLockScreenSnapshot completely unreferenced.)*
- **Citat verbatim:**
```text
// app/lib/services/navigation/nav_lock_screen_presenter.dart:13-15
class NavLockScreenSnapshot {
  const NavLockScreenSnapshot._();
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w NavLockScreenSnapshot -- app`
```text
app/lib/services/navigation/nav_lock_screen_presenter.dart:13:class NavLockScreenSnapshot {
app/lib/services/navigation/nav_lock_screen_presenter.dart:14:  const NavLockScreenSnapshot._();
```
  - Verificare Faza 2: `git grep -n --untracked -w NavLockScreenSnapshot -- app db web plugins scripts -> only app/lib/services/navigation/nav_lock_screen_presenter.dart:13-14.`

#### NAV-21 — `CONFIRMED` (20-verify-08.md), severitate `low`
- **Locație:** `app/lib/util/navigation/lookahead_trail_smoother.dart:71-90`, `app/lib/routes/navigation_screen.dart:1717-1721`
- **Notă verificator:** Quote and call chain hold verbatim: when activeSegmentHintIndex is null (before the first track match resolves), LookaheadTrailSmoother.smooth scans all trailPolyline segments 0..maxSeg; severity stays low because _lastMatchedAlongTrackM stays non-null once set. *(Quote check: PASS (app/lib/util/navigation/lookahead_trail_smoother.dart:74-81; app/lib/routes/navigation_screen.dart:1717-1721); Guards: Checked navigation_screen.dart:1079-1131,1280-1296,1702-1732 and nav_track_progress_controller.dart:344,671,852,883,1098. _trailContext is populated at _initTrailNavigation (1702) while _lastMatchedAlongTrackM starts null until the first handleNavMatchFix/applyNavMatchDetail completes (or _commitRouteGeometry runs) and is never reset to null afterward. So the full 0..maxSeg O(n) fallback only runs on early fixes before the first match resolves (e.g. while async terrain worker matchFix is in flight) rather than continuously on every fix of a long hike.)*
- **Citat verbatim:**
```text
// app/lib/util/navigation/lookahead_trail_smoother.dart:74-81
    if (activeSegmentHintIndex != null) {
      final hint = activeSegmentHintIndex.clamp(0, maxSeg);
      startSeg = math.max(0, hint - 12);
      endSeg = math.min(maxSeg, hint + 25);
    } else {
      startSeg = 0;
      endSeg = maxSeg;
    }
// app/lib/routes/navigation_screen.dart:1717-1721
  int? _activeTrailSegmentHint() {
    final alongM = _trackProgress.lastMatchedAlongTrackM;
    final pts = _trackProgress.navTrackPoints;
    if (alongM == null || pts.length < 2) return null;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w _activeTrailSegmentHint -- app/lib`
```text
app/lib/routes/navigation_screen.dart:1101:      activeSegmentHint: _activeTrailSegmentHint,
app/lib/routes/navigation_screen.dart:1717:  int? _activeTrailSegmentHint() {
```
  - Verificare Faza 2: `git grep -n --untracked -w _activeTrailSegmentHint -- app -> navigation_screen.dart:1101,1717; git grep -n --untracked -w LookaheadTrailSmoother -- app -> nav_fix_pipeline.dart:143 and lookahead_trail_smoother_test.dart.`

#### OPS-01 — `CONFIRMED` (20-verify-08.md), severitate `low`
- **Locație:** `app/pubspec.yaml:31-31`, `app/lib/provider/compass_heading_stream_provider.dart:41-42`
- **Notă verificator:** flutter_rotation_sensor is unused in Dart and native source, remaining only in pubspec.yaml, pubspec.lock, Podfile.lock, and a historical comment. *(Quote check: PASS (app/pubspec.yaml:31; app/lib/provider/compass_heading_stream_provider.dart:41-42); Guards: Checked app/lib, app/test, app/android, app/ios, app/macos, app/linux, app/windows. Compass attitude now comes from MountainMotionChannel (compass_heading_stream_provider.dart:52). Downgraded from medium to low because no measurable startup/bundle cost was demonstrated beyond a dead small sensor plugin registration.)*
- **Citat verbatim:**
```text
# app/pubspec.yaml:31
  flutter_rotation_sensor: ^0.2.0
# app/lib/provider/compass_heading_stream_provider.dart:41-42
/// Native attitude rate: 20 Hz, same as the old flutter_rotation_sensor setup.
const Duration kCompassSamplePeriod = Duration(milliseconds: 50);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'flutter_rotation_sensor' -- app/lib app/test app/android app/ios`
```text
app/ios/Podfile.lock:5:  - flutter_rotation_sensor (0.0.1):
app/ios/Podfile.lock:11:  - flutter_rotation_sensor (from `.symlinks/plugins/flutter_rotation_sensor/ios`)
app/ios/Podfile.lock:18:  flutter_rotation_sensor:
app/ios/Podfile.lock:19:    :path: ".symlinks/plugins/flutter_rotation_sensor/ios"
app/ios/Podfile.lock:24:  flutter_rotation_sensor: bf55ead3f64f27207dacc5972fe8ebe932f3de0b
app/lib/provider/compass_heading_stream_provider.dart:41:/// Native attitude rate: 20 Hz, same as the old f
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w flutter_rotation_sensor -- app db web plugins scripts .github Makefile -> only app/pubspec.yaml:31, app/pubspec.lock:534,537, app/ios/Podfile.lock:5,11,18-19,24, and comment at compass_heading_stream_provider.dart:41.`

#### OPS-02 — `CONFIRMED` (20-verify-08.md), severitate `low`
- **Locație:** `app/pubspec.yaml:48-48`
- **Notă verificator:** latlong2 is declared in app/pubspec.yaml dependencies with zero references anywhere in the codebase. *(Quote check: PASS (app/pubspec.yaml:48); Guards: Checked all Dart/config files in app, db, web, plugins, scripts, .github, and Makefile; zero imports or usages.)*
- **Citat verbatim:**
```text
# app/pubspec.yaml:48
  latlong2: ^0.9.1
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'latlong2' -- app ':!app/pubspec.yaml' ':!app/pubspec.lock'`
```text
0 matches
```
  - Verificare Faza 2: `git grep -n --untracked -w latlong2 -- app db web plugins scripts .github Makefile -> only app/pubspec.yaml:48 and app/pubspec.lock:960,963.`

#### OPS-03 — `CONFIRMED` (20-verify-08.md), severitate `low`
- **Locație:** `app/pubspec.yaml:87-87`
- **Notă verificator:** json_to_arb is declared in app/pubspec.yaml dev_dependencies with zero references in scripts, CI, or code. *(Quote check: PASS (app/pubspec.yaml:87); Guards: Checked app, scripts, Makefile, and .github workflows; localization uses Flutter gen-l10n ARB files directly with no json_to_arb invocation.)*
- **Citat verbatim:**
```text
# app/pubspec.yaml:87
  json_to_arb: ^0.1.14
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'json_to_arb' -- app ':!app/pubspec.yaml' ':!app/pubspec.lock'`
```text
0 matches
```
  - Verificare Faza 2: `git grep -n --untracked -w json_to_arb -- app db web plugins scripts .github Makefile -> only app/pubspec.yaml:87 and app/pubspec.lock:952,955.`

#### OPS-05 — `CONFIRMED` (20-verify-08.md), severitate `low`
- **Locație:** `web/package.json:67-67`, `web/package.json:80-80`
- **Notă verificator:** Root dependency canvg@^4.0.3 in web/package.json is unused by application code and does not even satisfy jspdf's optional ^3.0.11 range. *(Quote check: PASS (web/package.json:67,80); Guards: Inspected web/src/routes/map/trail/[handle]/[id]/print/+page.svelte (the only jsPDF caller) and web/vite.config.ts; print page only uses doc.addImage/text/rect/circle/line (never doc.svg() or doc.html()), and web/package-lock.json:4292-4298 shows jspdf@4.2.1 specifies optional canvg@^3.0.11 and resolves its own nested node_modules/jspdf/node_modules/canvg@3.0.11 anyway.)*
- **Citat verbatim:**
```text
# web/package.json:67 & 80
    "canvg": "^4.0.3",
    "jspdf": "^4.2.1",
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'canvg' -- web ':!web/package.json' ':!web/package-lock.json' || echo '0 matches'`
```text
0 matches
```
  - Cmd: `git grep -n --untracked 'canvg' -- web/package-lock.json`
```text
web/package-lock.json:30:        "canvg": "^4.0.3",
web/package-lock.json:4292:        "canvg": "^3.0.11",
web/package-lock.json:4298:    "node_modules/jspdf/node_modules/canvg": {
web/package-lock.json:4300:      "resolved": "https://registry.npmjs.org/canvg/-/canvg-3.0.11.tgz",
```
  - Verificare Faza 2: `git grep -n --untracked 'canvg' -- web/ -> only web/package.json:67 and web/package-lock.json:30,3083,4292,4298,4300.`

#### OPS-06 — `PARTLY` (20-verify-08.md), severitate `low`
- **Locație:** `web/package.json:52-57`, `web/package.json:76-76`
- **Parte exclusă la verificare:** @tiptap/pm is not dead or safely removable as unused: @tiptap/core, @tiptap/extension-link, and @tiptap/extension-mention explicitly declare "@tiptap/pm": "3.32.0" in peerDependencies (web/package-lock.json:2042-2044,2217-2220,2271-2275).
- **Notă verificator:** instead@^1.0.3 is unused (and not a transitive dependency) and @tiptap/extension-heading is redundant with @tiptap/starter-kit, whereas @tiptap/pm is an explicit peerDependency required by the directly imported Tiptap packages. *(Quote check: PASS (web/package.json:52-57,76); Guards: Checked web/src/lib/components/base/editor.svelte and web/package-lock.json peerDependencies/dependencies.)*
- **Citat verbatim:**
```text
# web/package.json:52-57
    "@tiptap/extension-heading": "^3.31.0",
    "@tiptap/extension-link": "^3.31.0",
    "@tiptap/extension-mention": "^3.32.0",
    "@tiptap/extension-placeholder": "^3.32.0",
    "@tiptap/pm": "^3.32.0",
    "@tiptap/starter-kit": "^3.32.0",
# web/package.json:76
    "instead": "^1.0.3",
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'from ["\x27]instead["\x27]|require\(["\x27]instead["\x27]\)' -- web || echo '0 matches'`
```text
0 matches
```
  - Cmd: `git grep -n --untracked '@tiptap/extension-heading\|@tiptap/pm' -- web ':!web/package.json' ':!web/package-lock.json' || echo '0 matches'`
```text
0 matches
```
  - Verificare Faza 2: `git grep -n --untracked -E 'from ["\x27]instead["\x27]|require\(["\x27]instead["\x27]\)|import\(["\x27]instead["\x27]\)' -- web -> 0 matches; git grep -n --untracked '@tiptap/extension-heading' -- web ':!web/package.json' ':!web/package-lock.json' -> 0 matches; web/package-lock.json:2410 shows @tiptap/starter-kit depends on @tiptap/extension-heading@3.32.0, while lines 2042-2044, 2217-2220, and 2271-2275 show @tiptap/core, @tiptap/extension-link, and @tiptap/extension-mention declare @tiptap/pm@3.32.0 in peerDependencies.`

#### OPS-07 — `CONFIRMED` (20-verify-08.md), severitate `low`
- **Locație:** `web/package.json:61-61`, `web/package.json:68-68`
- **Notă verificator:** @types/chart.js in web/package.json dependencies is an unreferenced, deprecated stub package since chart.js v4 bundles its own types. *(Quote check: PASS (web/package.json:61,68); Guards: Checked web/tsconfig.json and all chart.js imports in web/src; chart.js@4.6.1 ships its own TypeScript declarations and @types/chart.js is explicitly marked deprecated as an unnecessary stub.)*
- **Citat verbatim:**
```text
# web/package.json:61 & 68
    "@types/chart.js": "^4.0.1",
    "chart.js": "^4.6.1",
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked '@types/chart\.js' -- web ':!web/package.json' ':!web/package-lock.json' || echo '0 matches'`
```text
0 matches
```
  - Verificare Faza 2: `git grep -n --untracked '@types/chart\.js' -- web ':!web/package.json' ':!web/package-lock.json' -> 0 matches; web/package-lock.json:2526-2534 confirms @types/chart.js@4.0.1 is a deprecated stub package.`

#### OPS-08 — `CONFIRMED` (20-verify-08.md), severitate `low`
- **Locație:** `scripts/dem_elevation.py:28-31`, `scripts/dem_elevation.py:40-48`
- **Notă verificator:** SKADI_URL_TEMPLATE is defined at module scope in scripts/dem_elevation.py and never read anywhere. *(Quote check: PASS (scripts/dem_elevation.py:28-31,45-48); Guards: Checked scripts/dem_elevation.py:1-256 and all other files in scripts/ and repo; tile_url() at lines 40-48 hardcodes an identical f-string instead of using SKADI_URL_TEMPLATE.)*
- **Citat verbatim:**
```text
# scripts/dem_elevation.py:28-31
SKADI_URL_TEMPLATE = (
    "https://s3.amazonaws.com/elevation-tiles-prod/skadi/"
    "{ns}{lat:02d}/{ns}{lat:02d}{ew}{lon:03d}.hgt.gz"
)
# scripts/dem_elevation.py:45-48
    return (
        f"https://s3.amazonaws.com/elevation-tiles-prod/skadi/"
        f"{ns}{lat_abs:02d}/{ns}{lat_abs:02d}{ew}{lon_abs:03d}.hgt.gz"
    )
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'SKADI_URL_TEMPLATE' -- scripts`
```text
scripts/dem_elevation.py:28:SKADI_URL_TEMPLATE = (
```
  - Verificare Faza 2: `git grep -n --untracked -w 'SKADI_URL_TEMPLATE' -- . -> only scripts/dem_elevation.py:28 (and audit docs).`

#### OPS-09 — `CONFIRMED` (20-verify-08.md), severitate `low`
- **Locație:** `scripts/enrich_trail_photos_commons.py:551-559`
- **Notă verificator:** fetch_trails_needing_photos in scripts/enrich_trail_photos_commons.py has zero callers in scripts or tests. *(Quote check: PASS (scripts/enrich_trail_photos_commons.py:551-559); Guards: Checked scripts/enrich_trail_photos_commons.py:900-1078 and scripts/test_enrich_trail_photos_commons.py; main() filters all_trails inline at lines 1039-1044 instead of calling fetch_trails_needing_photos().)*
- **Citat verbatim:**
```text
# scripts/enrich_trail_photos_commons.py:551-559
def fetch_trails_needing_photos(base_url: str, limit: int = 0) -> list[dict[str, Any]]:
    trails: list[dict[str, Any]] = []
    for item in fetch_public_trails(base_url):
        photos = item.get("photos") or []
        if all(is_placeholder_photo(p) for p in photos):
            trails.append(item)
            if limit > 0 and len(trails) >= limit:
                return trails
    return trails
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'fetch_trails_needing_photos' -- scripts`
```text
scripts/enrich_trail_photos_commons.py:551:def fetch_trails_needing_photos(base_url: str, limit: int = 0) -> list[dict[str, Any]]:
```
  - Verificare Faza 2: `git grep -n --untracked -w 'fetch_trails_needing_photos' -- . -> only scripts/enrich_trail_photos_commons.py:551 (and plan/audit docs).`

#### OPS-13 — `CONFIRMED` (20-verify-09.md), severitate `low`
- **Locație:** `scripts/build_salvamont_ro.py:26-38`, `scripts/dem_elevation.py:14-26`, `scripts/extract_romania_cell_towers.py:32-44`, `scripts/extract_romania_peaks.py:21-33`
- **Notă verificator:** Four identical 10-line _make_ssl_context() helpers are duplicated across offline scripts while enrich_trail_photos_commons.py omits the custom certifi/CA fallback. *(Quote check: PASS (scripts/build_salvamont_ro.py:26-35; identical in scripts/dem_elevation.py:14-23, scripts/extract_romania_cell_towers.py:32-41, scripts/extract_romania_peaks.py:21-30); Guards: Checked all HTTP/HTTPS calls in scripts/enrich_trail_photos_commons.py and verified no shared scripts/_common.py exists yet.)*
- **Citat verbatim:**
```text
# scripts/build_salvamont_ro.py:26-35 (identical in dem_elevation.py, extract_romania_cell_towers.py, extract_romania_peaks.py)
def _make_ssl_context() -> ssl.SSLContext:
    try:
        import certifi

        return ssl.create_default_context(cafile=certifi.where())
    except ImportError:
        for ca_path in ("/etc/ssl/cert.pem", "/etc/ssl/certs/ca-certificates.crt"):
            if Path(ca_path).exists():
                return ssl.create_default_context(cafile=ca_path)
        return ssl.create_default_context()
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'def _make_ssl_context' -- scripts`
```text
scripts/build_salvamont_ro.py:26:def _make_ssl_context() -> ssl.SSLContext:
scripts/dem_elevation.py:14:def _make_ssl_context() -> ssl.SSLContext:
scripts/extract_romania_cell_towers.py:32:def _make_ssl_context() -> ssl.SSLContext:
scripts/extract_romania_peaks.py:21:def _make_ssl_context() -> ssl.SSLContext:
```
  - Verificare Faza 2: `git grep -n --untracked 'def _make_ssl_context' -- scripts -> 4 matches at build_salvamont_ro.py:26, dem_elevation.py:14, extract_romania_cell_towers.py:32, extract_romania_peaks.py:21; enrich_trail_photos_commons.py:375,586,623,657 omits context=_SSL_CTX`

#### OPS-14 — `CONFIRMED` (20-verify-09.md), severitate `low`
- **Locație:** `scripts/build_salvamont_ro.py:687-712`, `scripts/extract_romania_cell_towers.py:613-638`, `scripts/extract_romania_peaks.py:448-473`
- **Notă verificator:** Three identical 26-line atomic temp-file-and-replace helpers duplicated across dataset builder scripts. *(Quote check: PASS (scripts/build_salvamont_ro.py:687-712, scripts/extract_romania_cell_towers.py:613-638, scripts/extract_romania_peaks.py:448-473); Guards: Verified all 3 implementations are identical 26-line functions and no shared scripts/_common.py exists.)*
- **Citat verbatim:**
```text
# scripts/build_salvamont_ro.py:687-698 (identical in extract_romania_cell_towers.py and extract_romania_peaks.py)
def _write_text_atomic(out_path: Path, content: str) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    mode = (out_path.stat().st_mode & 0o777) if out_path.exists() else 0o644
    tmp_path: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            dir=out_path.parent,
            prefix=f".{out_path.name}.",
            suffix=".tmp",
            delete=False,
        ) as fh:
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'def _write_text_atomic' -- scripts`
```text
scripts/build_salvamont_ro.py:687:def _write_text_atomic(out_path: Path, content: str) -> None:
scripts/extract_romania_cell_towers.py:613:def _write_text_atomic(out_path: Path, content: str) -> None:
scripts/extract_romania_peaks.py:448:def _write_text_atomic(out_path: Path, content: str) -> None:
```
  - Verificare Faza 2: `git grep -n --untracked 'def _write_text_atomic' -- scripts -> 3 matches at build_salvamont_ro.py:687, extract_romania_cell_towers.py:613, extract_romania_peaks.py:448`

#### OPS-17 — `CONFIRMED` (20-verify-09.md), severitate `low`
- **Locație:** `scripts/unpublish_long_trails.py:17-21`, `scripts/test_build_salvamont_ro.py:17-20`, `scripts/test_extract_romania_cell_towers.py:17-20`, `scripts/test_extract_romania_osm_trails.py:10-12`, `scripts/test_extract_romania_peaks.py:15-18`, `scripts/test_unpublish_long_trails.py:11-13`
- **Notă verificator:** Six scripts/ files repeat the same sys.path.insert(0, str(SCRIPTS_DIR)) + noqa: E402 shim despite Makefile already passing PYTHONPATH=scripts. *(Quote check: PASS (scripts/unpublish_long_trails.py:17-21; also scripts/test_build_salvamont_ro.py:17-20, scripts/test_extract_romania_cell_towers.py:17-20, scripts/test_extract_romania_osm_trails.py:10-12, scripts/test_extract_romania_peaks.py:15-18, scripts/test_unpublish_long_trails.py:11-13); Guards: Checked Makefile:103 which already runs unittest with PYTHONPATH=scripts; direct invocation of python3 scripts/unpublish_long_trails.py also puts scripts/ on sys.path[0] automatically, though running unittest on a single test file without PYTHONPATH=scripts would need either PYTHONPATH or scripts/__init__.py + package imports.)*
- **Citat verbatim:**
```text
# scripts/unpublish_long_trails.py:17-21
SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from import_trails_pocketbase import ensure_curator_account, json_request  # noqa: E402
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'sys\.path\.insert' -- scripts`
```text
scripts/test_build_salvamont_ro.py:20:    sys.path.insert(0, str(SCRIPTS_DIR))
scripts/test_extract_romania_cell_towers.py:20:    sys.path.insert(0, str(SCRIPTS_DIR))
scripts/test_extract_romania_osm_trails.py:12:    sys.path.insert(0, str(SCRIPTS_DIR))
scripts/test_extract_romania_peaks.py:18:    sys.path.insert(0, str(SCRIPTS_DIR))
scripts/test_unpublish_long_trails.py:13:    sys.path.insert(0, str(SCRIPTS_DIR))
scripts/unpublish_long_trails.py:19:    sys.path.insert(0, str(SCRIPTS_DIR))
```
  - Verificare Faza 2: `git grep -n --untracked 'sys\.path\.insert' -- scripts -> 6 matches in test_build_salvamont_ro.py:20, test_extract_romania_cell_towers.py:20, test_extract_romania_osm_trails.py:12, test_extract_romania_peaks.py:18, test_unpublish_long_trails.py:13, unpublish_long_trails.py:19`

#### OPS-20 — `CONFIRMED` (20-verify-09.md), severitate `low`
- **Locație:** `scripts/build_salvamont_ro.py:42-43`, `scripts/enrich_trail_photos_commons.py:46-49`, `scripts/extract_romania_cell_towers.py:46-47`, `scripts/extract_romania_osm_trails.py:34-35`, `scripts/extract_romania_peaks.py:35-36`
- **Notă verificator:** Three slightly different Romania bounding-box constant sets are defined across 5 scripts instead of one shared canonical definition. *(Quote check: PASS (scripts/build_salvamont_ro.py:42-43, scripts/enrich_trail_photos_commons.py:46-49, scripts/extract_romania_cell_towers.py:46-47, scripts/extract_romania_osm_trails.py:34-35, scripts/extract_romania_peaks.py:35-36); Guards: Checked all 5 scripts and confirmed no shared scripts/_common.py exists; all 3 bounding boxes cover mainland Romania with differing margins.)*
- **Citat verbatim:**
```text
# scripts/build_salvamont_ro.py:42-43
RO_LAT_MIN, RO_LAT_MAX = 43.5, 48.3
RO_LON_MIN, RO_LON_MAX = 20.2, 29.8
# scripts/enrich_trail_photos_commons.py:46-49
RO_LAT_MIN = 43.6
RO_LAT_MAX = 48.3
RO_LON_MIN = 20.2
RO_LON_MAX = 29.7
# scripts/extract_romania_cell_towers.py:46-47
RO_LAT_MIN, RO_LAT_MAX = 43.4, 48.5
RO_LON_MIN, RO_LON_MAX = 20.0, 30.0
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'RO_LAT_MIN\|RO_LON_MIN' -- scripts`
```text
scripts/build_salvamont_ro.py:42:RO_LAT_MIN, RO_LAT_MAX = 43.5, 48.3
scripts/build_salvamont_ro.py:43:RO_LON_MIN, RO_LON_MAX = 20.2, 29.8
scripts/enrich_trail_photos_commons.py:46:RO_LAT_MIN = 43.6
scripts/enrich_trail_photos_commons.py:48:RO_LON_MIN = 20.2
scripts/extract_romania_cell_towers.py:46:RO_LAT_MIN, RO_LAT_MAX = 43.4, 48.5
scripts/extract_romania_cell_towers.py:47:RO_LON_MIN, RO_LON_MAX = 20.0, 30.0
scripts/extract_romania_osm_trails.py:34:RO_LAT_MIN, RO_LAT_MAX = 43.4, 48.5
scripts/e
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked 'RO_LAT_MIN\|RO_LON_MIN' -- scripts -> 3 distinct bbox bounds across 5 scripts (43.5..48.3/20.2..29.8 in build_salvamont_ro.py; 43.6..48.3/20.2..29.7 in enrich_trail_photos_commons.py; 43.4..48.5/20.0..30.0 in the other 3)`

#### OPS-22 — `PARTLY` (20-verify-09.md), severitate `low`
- **Locație:** `app/pubspec.yaml:26-26`, `app/pubspec.yaml:46-50`, `app/pubspec.yaml:75-76`
- **Parte exclusă la verificare:** Drop claims that 'intl: any' should be pinned to '^0.20.2' (standard with flutter_localizations and pubspec.lock resolves 0.20.3) and that 'dependency_overrides: meta' is redundant without verifying SDK solver constraints.
- **Notă verificator:** flutter_launcher_icons: ^0.14.4 is genuinely misplaced in runtime dependencies instead of dev_dependencies (low pubspec hygiene issue), whereas the intl and meta claims do not hold up. *(Quote check: PASS (app/pubspec.yaml:26, 46, 50, 75-76); Guards: Checked app/lib/ imports (no runtime import of flutter_launcher_icons; intl used with flutter_localizations: sdk: flutter; meta used in dem_tile_grid.dart and disk_space.dart). intl: any is standard Flutter practice with flutter_localizations (which pins intl in the SDK, currently 0.20.3 rather than 0.20.2), and dependency_overrides: meta: ^1.18.0 is commonly required to reconcile flutter_test SDK pins against freezed/build_runner.)*
- **Citat verbatim:**
```text
# app/pubspec.yaml:26, 46, 50, 75-76
  flutter_launcher_icons: ^0.14.4
# ...
  intl: any
# ...
  meta: ^1.18.0
# ...
dependency_overrides:
  meta: ^1.18.0
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'flutter_launcher_icons' -- app ':!app/pubspec.yaml' ':!app/pubspec.lock'`
```text
app/flutter_launcher_icons.yaml:1:flutter_launcher_icons:
```
  - Verificare Faza 2: `git grep -n --untracked 'flutter_launcher_icons' -- app ':!app/pubspec.yaml' ':!app/pubspec.lock' -> app/flutter_launcher_icons.yaml:1; app/pubspec.lock shows flutter_launcher_icons 0.14.4, intl 0.20.3, meta 1.18.3`

#### OPS-23 — `CONFIRMED` (20-verify-09.md), severitate `low`
- **Locație:** `web/package.json:62-64`, `web/package.json:75-78`, `web/package.json:89-89`, `deploy/Dockerfile.web:6-6`
- **Notă verificator:** Dev-only @types/* packages (@types/supercluster, @types/three, plus @types/chart.js) sit in runtime dependencies and get installed in production Docker images via npm ci --omit=dev; the 4 XML/HTML parsers have distinct roles (only minor image-size overhead, hence low). *(Quote check: PASS (web/package.json:62-64, 75, 78, 89 and deploy/Dockerfile.web:6); Guards: Checked web/src callers and bundle_split_guards.test.ts: each parser serves a distinct documented purpose (htmlparser2 for HTML sanitization/formatting, sax for heap-safe streaming TCX, @xmldom/xmldom dynamically imported server-side for toGeoJSON.kml, isomorphic-xml2js for GPX object parsing/building). @types/* packages are TypeScript-only and unused at runtime even though installed by npm ci --omit=dev.)*
- **Citat verbatim:**
```text
# web/package.json:62-64, 75, 78, 89
    "@types/supercluster": "^7.1.3",
    "@types/three": "^0.186.0",
    "@xmldom/xmldom": "^0.9.12",
# ...
    "htmlparser2": "^12.0.0",
# ...
    "isomorphic-xml2js": "^0.1.3",
# ...
    "sax": "^1.6.0",
# deploy/Dockerfile.web:6
RUN npm ci --omit=dev
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked '@xmldom/xmldom\|htmlparser2\|isomorphic-xml2js\|from "sax"' -- web/src`
```text
web/src/lib/models/gpx/gpx.ts:1:import * as xml2js from 'isomorphic-xml2js';
web/src/lib/models/gpx/parse-xml.ts:1:import { Parser } from 'isomorphic-xml2js';
web/src/lib/util/format_util.ts:2:import { Parser } from "htmlparser2";
web/src/lib/util/gpx_util.test.ts:8:import { DOMParser as XMLDOMParser } from "@xmldom/xmldom";
web/src/lib/util/gpx_util.ts:292:            : import("@xmldom/xmldom").then((m) => new m.DOMParser()),
web/src/lib/util/tcx_stream.test.ts:2:import { DOMParser } from "@xml
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked '@xmldom/xmldom\|htmlparser2\|isomorphic-xml2js\|from "sax"' -- web/src -> 7 matches across gpx.ts, parse-xml.ts, format_util.ts, gpx_util.ts, tcx_stream.ts, and unit tests; also web/package.json:61 has @types/chart.js`

#### OPS-28 — `CONFIRMED` (20-verify-10.md), severitate `low`
- **Locație:** `scripts/enrich_trail_photos_commons.py:375-398`, `scripts/enrich_trail_photos_commons.py:628-642`
- **Notă verificator:** Confirmed hardcoded image/jpeg Content-Type, missing SSL context helper, and hardcoded /usr/bin/curl path. Downgraded from medium to low because it is an offline manual curation script with a curl fallback on download SSL errors and no production runtime impact. *(Quote check: PASS (scripts/enrich_trail_photos_commons.py:375, 387, 636-638); Guards: scripts/enrich_trail_photos_commons.py:97-100, 367-398, 567-591, 610-642, 720-769 and scripts/test_enrich_trail_photos_commons.py. http_get_bytes catches ssl.SSLError and falls back to /usr/bin/curl, while authenticate_pocketbase (623) and patch_trail_photo_credits (586) call urlopen without context= or curl fallback; build_photo_upload_body hardcodes image/jpeg even though .png/.webp are accepted.)*
- **Citat verbatim:**
```text
# scripts/enrich_trail_photos_commons.py:375 & 387
        with urllib.request.urlopen(req, timeout=timeout) as resp:
# ...
        cmd = ["/usr/bin/curl", "-fsSL", "--http1.1", "-A", user_agent, "--max-time", str(timeout)]
# scripts/enrich_trail_photos_commons.py:636-638
        (
            f'Content-Disposition: form-data; name="photos+"; filename="{filename}"\r\n'
            "Content-Type: image/jpeg\r\n\r\n"
        ).encode("utf-8"),
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'image/jpeg\|/usr/bin/curl' -- scripts`
```text
scripts/enrich_trail_photos_commons.py:387:        cmd = ["/usr/bin/curl", "-fsSL", "--http1.1", "-A", user_agent, "--max-time", str(timeout)]
scripts/enrich_trail_photos_commons.py:637:            "Content-Type: image/jpeg\r\n\r\n"
```
  - Verificare Faza 2: `git grep -n --untracked 'image/jpeg\|/usr/bin/curl' -- scripts -> matches at lines 387 and 637; git grep -n --untracked '_SSL_CTX\|make_ssl_context\|ssl' -- scripts confirms sibling scripts define _make_ssl_context() while enrich_trail_photos_commons.py omits it`

#### OPS-33 — `CONFIRMED` (20-verify-10.md), severitate `low`
- **Locație:** `.github/workflows/go.yml:34-46`, `Makefile:51-56`
- **Notă verificator:** Confirmed plugins/ Go modules are excluded from gofmt and go vet checks in go.yml and Makefile. Downgraded from medium to low as minor CI lint hygiene since plugins-test and plugins-build already run. *(Quote check: PASS (.github/workflows/go.yml:34-46); Guards: .github/workflows/go.yml:18-47 and Makefile:3-75. plugins-test and plugins-build still run in go.yml, but gofmt and go vet only cover db/ and skip plugins/{sdk,hammerhead,komoot,strava}.)*
- **Citat verbatim:**
```text
# .github/workflows/go.yml:34-46
      - run: make db-fmt
      - name: Ensure formatting
        run: |
          if [ -n "$(gofmt -l .)" ]; then
            echo "Go files are not formatted"
            exit 1
          fi
          git diff --exit-code
        working-directory: db
      - run: make db-vet
      - run: make db-test
      - run: make plugins-test
      - run: make plugins-build
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'gofmt\|go vet' -- .github/workflows Makefile`
```text
.github/workflows/go.yml:37:          if [ -n "$(gofmt -l .)" ]; then
Makefile:9:	cd db && go vet ./...
```
  - Verificare Faza 2: `git grep -n --untracked 'gofmt\|go vet' -- .github/workflows Makefile -> matches only .github/workflows/go.yml:37 (working-directory: db) and Makefile:9 (cd db && go vet ./...)`

#### PLAN-08 — `CONFIRMED` (20-verify-11.md), severitate `low`
- **Locație:** `app/lib/components/route_planner/settings_tab.dart:15-90`
- **Notă verificator:** App-wide Riverpod preference providers (smartOutdoorPrefsProvider, fitnessPaceProvider, maxSacGradeProvider, avoidSteepHillsProvider) are defined inside the route-planner UI widget file settings_tab.dart, forcing unrelated screens and trail widgets to import a planner tab widget. Re-graded to low under §6 as a clean layering simplification with no runtime bug or measurable bundle cost. *(Quote check: PASS (app/lib/components/route_planner/settings_tab.dart:62-90); Guards: Checked settings_tab.dart:15-91 and all cross-feature consumers (navigation_screen.dart, settings_notifications_screen.dart, multi_day_planner_screen.dart, trail_panel.dart, trail_stats_row.dart, trail_time_card.dart, route_weather_strip.dart, drop_pin_nearby_trails_sheet.dart). §3 notes SmartOutdoorPrefsStore avoids ObjectBox schema churn, which does not require hosting Riverpod providers inside a UI tab widget.)*
- **Citat verbatim:**
```text
// settings_tab.dart:62-90
final smartOutdoorPrefsProvider =
    NotifierProvider<SmartOutdoorPrefsNotifier, SmartOutdoorPrefs>(
      SmartOutdoorPrefsNotifier.new,
    );
...
final fitnessPaceProvider =
    NotifierProvider<FitnessPaceNotifier, FitnessPaceLevel>(
      FitnessPaceNotifier.new,
    );

final maxSacGradeProvider = Provider<SacHikingGrade?>(
  (ref) => ref.watch(smartOutdoorPrefsProvider.select((p) => p.maxSacGrade)),
);

final avoidSteepHillsProvider = Provider<bool>(
  (ref) =>
      ref.watch(smartOutdoorPrefsProvider.select((p) => p.avoidSteepHills)),
);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'fitnessPaceProvider' -- app/lib`
```text
app/lib/components/map/drop_pin_nearby_trails_sheet.dart:8:    show fitnessPaceProvider;
app/lib/components/route_planner/route_anchor_list_tab.dart:8:    show fitnessPaceProvider;
app/lib/components/route_planner/settings_tab.dart:78:final fitnessPaceProvider =
app/lib/components/trail/page/trail_stats_row.dart:8:    show fitnessPaceProvider;
app/lib/components/trail/page/trail_time_card.dart:7:    show fitnessPaceProvider;
app/lib/components/trail/route_weather_strip.dart:9:    show fitnessPac
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'fitnessPaceProvider' -- app/lib -> 20 matches across 9 files (including navigation/trail/multi-day screens); git grep -n --untracked -w 'smartOutdoorPrefsProvider' -- app/lib -> also imported by navigation_screen.dart:41 and settings_notifications_screen.dart:14 from settings_tab.dart`

#### PLAN-09 — `CONFIRMED` (20-verify-11.md), severitate `low`
- **Locație:** `app/lib/provider/route_anchor_provider.dart:92-123`
- **Notă verificator:** RouteAnchorsState.estimatedDurationSeconds sums raw segments instead of walking orderedSegments (contradicting orderedSegments' own doc comment and cumulativeStatsByAnchorId). Re-graded to low under §6 because all RouteAnchors mutations keep segments synchronized with anchors, so no detached/orphaned segment occurs in normal app flows unless constructed directly. *(Quote check: PASS (app/lib/provider/route_anchor_provider.dart:108-123); Guards: Checked RouteAnchorsState.orderedSegments (92-106), cumulativeStatsByAnchorId (131-165), and all RouteAnchors mutation methods in route_anchor_provider.dart (resetForSession, seedFromTrack, appendAnchor, dragAnchor, insertAnchorOnSegment, insertAnchorAtIndex, deleteAnchor, reorderAnchors, deleteAllAnchors, reverseRoute, closeLoop, makeOutAndBack). All mutations maintain segments 1:1 with anchors.)*
- **Citat verbatim:**
```text
// route_anchor_provider.dart:108-123
/// Total estimated travel time across every segment, in seconds: uses each
/// routed segment's Valhalla `durationSeconds`, falling back to a
/// distance/speed estimate for any segment that never resolved one.
double get estimatedDurationSeconds {
  var total = 0.0;
  for (final segment in segments) {
    total +=
        segment.durationSeconds ??
        estimateSegmentDurationSeconds(
          polyline: segment.polyline,
          travelProfile: travelProfile,
          costingOptions: costingOptions,
        );
  }
  return total;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'estimatedDurationSeconds' -- app/lib`
```text
app/lib/components/route_planner/elevation_tab.dart:29:      seconds: ref.watch(routeAnchorsProvider).estimatedDurationSeconds.round(),
app/lib/provider/route_anchor_provider.dart:111:  double get estimatedDurationSeconds {
app/lib/util/route/planner_handoff.dart:675:    durationSeconds: anchorsState.estimatedDurationSeconds,
```
  - Verificare Faza 2: `git grep -n --untracked -w 'estimatedDurationSeconds' -- app/lib -> callers at elevation_tab.dart:29, planner_handoff.dart:675, and trail_create_screen.dart:379`

#### PLAN-22 — `CONFIRMED` (20-verify-12.md), severitate `low`
- **Locație:** `app/lib/util/route/multi_day_plan_store.dart:21-73`, `app/lib/routes/multi_day_planner_screen.dart:136`
- **Notă verificator:** MultiDayPlanStore is write-only in production: saved itineraries are never loaded back in app/lib, and delete() has zero production callers. *(Quote check: PASS (app/lib/util/route/multi_day_plan_store.dart:21-24,63-66); Guards: Checked all callers across app, web, db, plugins, scripts. MultiDayPlanStore.save is called in multi_day_planner_screen.dart:136 before GPX export, loadAll is only called internally by save/delete, and delete has zero app/lib callers. multi_day_plans.json is never read in production.)*
- **Citat verbatim:**
```text
// multi_day_plan_store.dart:21-24 & 63-66
Future<List<MultiDayItinerary>> loadAll() async {
  try {
    final dir = await _directory();
...
Future<void> delete(String id) {
  final next = _writeChain.then((_) async {
    final existing = await loadAll();
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'MultiDayPlanStore\|multiDayPlanStoreProvider' -- app/lib app/test`
```text
app/lib/routes/multi_day_planner_screen.dart:136:      await ref.read(multiDayPlanStoreProvider).save(itinerary);
app/lib/util/route/multi_day_plan_store.dart:11:class MultiDayPlanStore {
app/lib/util/route/multi_day_plan_store.dart:89:final multiDayPlanStoreProvider = Provider<MultiDayPlanStore>(
app/test/util/route/multi_day_stage_splitter_test.dart:450:  group('MultiDayPlanStore atomic persistence', () {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'MultiDayPlanStore\|multiDayPlanStoreProvider' -- app web db plugins scripts; also git grep -n --untracked -w 'multi_day_plans\.json' -- app -> only multi_day_planner_screen.dart:136 calls save(itinerary); multi_day_plan_store.dart defines class and provider; multi_day_stage_splitter_test.dart tests persistence`

#### PLAN-23 — `CONFIRMED` (20-verify-12.md), severitate `low`
- **Locație:** `app/lib/components/route_planner/planner_poi_overlay.dart:10-55`
- **Notă verificator:** PlannerPoiOverlay has zero production callers in app/lib and is instantiated only in planner_poi_service_test.dart. *(Quote check: PASS (app/lib/components/route_planner/planner_poi_overlay.dart:10-20); Guards: Checked PlannerPoiFilterBar and PlannerPoiMiniCard callers: route_planner_screen.dart:572,610 uses PlannerPoiMiniCard and PlannerPoiFilterBar directly instead of the composite PlannerPoiOverlay wrapper.)*
- **Citat verbatim:**
```text
// planner_poi_overlay.dart:10-21
class PlannerPoiOverlay extends StatelessWidget {
  const PlannerPoiOverlay({
    super.key,
    required this.selectedCategories,
    required this.onCategoriesChanged,
    this.selectedPoi,
    this.onIncludePoi,
    this.onDismissPoi,
    this.onCallPhone,
    this.showFilterBar = true,
  });
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'PlannerPoiOverlay' -- app`
```text
app/lib/components/route_planner/planner_poi_overlay.dart:10:class PlannerPoiOverlay extends StatelessWidget {
app/lib/components/route_planner/planner_poi_overlay.dart:11:  const PlannerPoiOverlay({
app/test/services/planner_poi_service_test.dart:703:  group('PlannerPoiOverlay & PlannerPoiMiniCard widgets', () {
app/test/services/planner_poi_service_test.dart:717:          PlannerPoiOverlay(
app/test/services/planner_poi_service_test.dart:739:          PlannerPoiOverlay(
app/test/services/plann
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'PlannerPoiOverlay' -- app web db plugins scripts -> only planner_poi_overlay.dart:10-11 and test/services/planner_poi_service_test.dart:703,717,739,767`

#### PLAN-24 — `CONFIRMED` (20-verify-12.md), severitate `low`
- **Locație:** `app/lib/util/route/trip_assistant_scorer.dart:26-27`, `app/lib/util/route/trip_assistant_scorer.dart:40-41`
- **Notă verificator:** TripAssistantQuery.userLat and userLon are declared constructor parameters and fields that are never read in TripAssistantScorer or passed by TripAssistantScreen or tests. *(Quote check: PASS (app/lib/util/route/trip_assistant_scorer.dart:26-28,40-42); Guards: Checked all TripAssistantQuery usages and full-repo userLat/userLon grep; other matches are unrelated SOS/live-sync/GSM viewshed code. TripAssistantQuery.userLat and userLon are never passed or read anywhere.)*
- **Citat verbatim:**
```text
// trip_assistant_scorer.dart:26-28 & 40-42
    this.userLat,
    this.userLon,
    this.paceLevel,
  });
...
  final double? userLat;
  final double? userLon;
  final FitnessPaceLevel? paceLevel;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'userLat\|userLon' -- app/lib/util/route/trip_assistant_scorer.dart app/lib/routes/trip_assistant_screen.dart app/test/util/route/trip_assistant_scorer_test.dart app/test/util/route/fitness_pace_test.dart`
```text
app/lib/util/route/trip_assistant_scorer.dart:26:    this.userLat,
app/lib/util/route/trip_assistant_scorer.dart:27:    this.userLon,
app/lib/util/route/trip_assistant_scorer.dart:40:  final double? userLat;
app/lib/util/route/trip_assistant_scorer.dart:41:  final double? userLon;
```
  - Verificare Faza 2: `git grep -n --untracked -w 'userLat\|userLon' -- app/lib/util/route/trip_assistant_scorer.dart app/lib/routes/trip_assistant_screen.dart app/test/util/route/trip_assistant_scorer_test.dart app/test/util/route/fitness_pace_test.dart -> only lines 26,27,40,41 in trip_assistant_scorer.dart`

#### PLAN-25 — `CONFIRMED` (20-verify-12.md), severitate `low`
- **Locație:** `app/lib/util/route/planner_handoff.dart:239-252`
- **Notă verificator:** snapShapeToRoads is a thin wrapper over snapShapeToRoadsResult with zero production callers, kept alive solely by unit tests. *(Quote check: PASS (app/lib/util/route/planner_handoff.dart:239-252); Guards: Checked all callers across app, web, db, plugins, scripts. Production callers use snapShapeToRoadsResult instead; snapShapeToRoads is only invoked in planner_handoff_test.dart.)*
- **Citat verbatim:**
```text
// planner_handoff.dart:239-252
Future<List<Map<String, double>>> snapShapeToRoads(
  WidgetRef ref,
  List<Map<String, double>> shape,
  String costing, {
  List<Map<String, double>>? fallbackShape,
}) async {
  final result = await snapShapeToRoadsResult(
    ref,
    shape,
    costing,
    fallbackShape: fallbackShape,
  );
  return result.shape;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'snapShapeToRoads' -- app`
```text
app/lib/util/route/planner_handoff.dart:239:Future<List<Map<String, double>>> snapShapeToRoads(
app/lib/util/route/planner_handoff.dart:254:/// [snapShapeToRoads]'s underlying implementation, additionally reporting
app/lib/util/route/planner_handoff.dart:307:/// [snapShapeToRoads]'s silent-fallback precedent.
app/test/util/route/planner_handoff_test.dart:1540:  group('snapShapeToRoads fallback', () {
app/test/util/route/planner_handoff_test.dart:1631:        () => snapShapeToRoads(ref, hint, 'pe
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'snapShapeToRoads' -- app web db plugins scripts -> planner_handoff.dart:239 (def), 254,307 (doc comments), and test/util/route/planner_handoff_test.dart:1540,1631`

#### PLAN-26 — `CONFIRMED` (20-verify-12.md), severitate `low`
- **Locație:** `app/lib/util/route/track_position_matcher.dart:166-188`
- **Notă verificator:** TrackPositionMatcher.update has zero production callers (production uses matchDetailed) and is only exercised by track_position_matcher_test.dart. *(Quote check: PASS (app/lib/util/route/track_position_matcher.dart:166-176); Guards: Checked every TrackPositionMatcher reference in app/lib (nav_track_progress_controller.dart, nav_terrain_worker_isolate.dart, nav_live_sync_controller.dart) and all .update( calls in navigation code; only track_position_matcher_test.dart calls TrackPositionMatcher.update.)*
- **Citat verbatim:**
```text
// track_position_matcher.dart:166-188
double? update(
  Geographic pos, {
  double? heading,
  double? headingAccuracy,
  double? speed,
  double? accuracy,
}) {
  if (_shape.length < 2) return null;

  final result = _matcher.update(
    pos: pos, ...
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'matcher\.update\|trackMatcher.*\.update' -- app/lib app/test`
```text
app/lib/provider/navigation_provider.dart:184:    final result = _matcher.update(
app/lib/util/route/track_position_matcher.dart:175:    final result = _matcher.update(
app/lib/util/route/track_position_matcher.dart:208:    final hmm = _matcher.update(
app/test/util/route/track_position_matcher_test.dart:40:          final result = matcher.update(shape[i]);
```
  - Verificare Faza 2: `git grep -n --untracked -w 'TrackPositionMatcher' -- app/lib and git grep -n --untracked '\.update(' -- app/lib/services/navigation app/lib/util/route/track_position_matcher.dart app/lib/routes/navigation_screen.dart -> zero TrackPositionMatcher.update callers in app/lib; nav_track_progress_controller.dart:1009 and nav_terrain_worker_isolate.dart:607 call matchDetailed`

#### PLAN-27 — `CONFIRMED` (20-verify-12.md), severitate `low`
- **Locație:** `app/lib/provider/route_anchor_provider.dart:81`
- **Notă verificator:** RouteAnchorsState.canCloseLoop getter is completely unused; RouteAnchorListTab computes a local canCloseLoop via isRouteLoopClosable(anchors) directly. *(Quote check: PASS (app/lib/provider/route_anchor_provider.dart:79-81); Guards: Checked all occurrences of canCloseLoop across the entire repo including generated *.g.dart files and tests; RouteAnchorsState.canCloseLoop has zero callers.)*
- **Citat verbatim:**
```text
// route_anchor_provider.dart:79-81
/// Whether [RouteAnchors.closeLoop] can append a closing leg from the last
/// anchor back to the first.
bool get canCloseLoop => isRouteLoopClosable(anchors);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'canCloseLoop' -- app`
```text
app/lib/components/route_planner/route_anchor_list_tab.dart:265:    final canCloseLoop = isRouteLoopClosable(anchors);
app/lib/components/route_planner/route_anchor_list_tab.dart:302:              color: canCloseLoop ? enabledIconColor : disabledIconColor,
app/lib/components/route_planner/route_anchor_list_tab.dart:305:            onPressed: canCloseLoop ? notifier.closeLoop : null,
app/lib/provider/route_anchor_provider.dart:81:  bool get canCloseLoop => isRouteLoopClosable(anchors);
```
  - Verificare Faza 2: `git grep -n --untracked -w 'canCloseLoop' -- app web db plugins scripts -> route_anchor_provider.dart:81 (getter definition) and route_anchor_list_tab.dart:265,302,305 (local variable final canCloseLoop = isRouteLoopClosable(anchors);)`

#### PLAN-28 — `CONFIRMED` (20-verify-12.md), severitate `low`
- **Locație:** `app/lib/util/route/route_surface_waytype_analyzer.dart:70-80`, `app/lib/util/route/route_surface_waytype_analyzer.dart:196`
- **Notă verificator:** RouteTypedSpan.maxGradePct is write-only in app/lib (populated in analyzer and copied during reverse/merge, never consumed in UI or intelligence logic) and only asserted in tests. *(Quote check: PASS (app/lib/util/route/route_surface_waytype_analyzer.dart:69-80,196); Guards: Checked all RouteTypedSpan usages in app/lib and app/test. Production code populates and copies span.maxGradePct when merging/reversing spans, but never reads it for display, alerts, or scoring.)*
- **Citat verbatim:**
```text
// route_surface_waytype_analyzer.dart:69-80
  this.mtbGrade,
  this.maxGradePct = 0.0,
});
...
final double maxGradePct;

// route_surface_waytype_analyzer.dart:196
  mtbGrade: mtbGrade,
  maxGradePct: 0.0,
);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'maxGradePct' -- app/lib app/test`
```text
app/lib/provider/route_anchor_provider.dart:1789:          maxGradePct: span.maxGradePct,
app/lib/routes/route_planner_screen.dart:292:            maxGradePct: span.maxGradePct,
app/lib/util/route/route_surface_waytype_analyzer.dart:70:    this.maxGradePct = 0.0,
app/lib/util/route/route_surface_waytype_analyzer.dart:79:  final double maxGradePct;
app/lib/util/route/route_surface_waytype_analyzer.dart:196:        maxGradePct: 0.0,
app/lib/util/route/route_surface_waytype_analyzer.dart:292:      
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'maxGradePct' -- app web db plugins scripts -> on RouteTypedSpan it appears only in route_surface_waytype_analyzer.dart (def, ==, hashCode, toString, inferFromGeometry, _appendOrMergeSpan), route_anchor_provider.dart:1789 (copy), route_planner_screen.dart:292 (copy), and route_surface_waytype_analyzer_test.dart:202,274; other matches are ClimbSegment.maxGradePct in climb_segment_detector.dart`

#### PLAN-29 — `CONFIRMED` (20-verify-12.md), severitate `low`
- **Locație:** `app/lib/services/planner_poi_service.dart:338-350`, `app/lib/services/planner_poi_service.dart:395-397`, `app/lib/services/planner_poi_service.dart:447-449`
- **Notă verificator:** Because _loadSalvamontAsset and _loadPeaksAsset catch and swallow all Errors/Exceptions internally, Future.wait in _loadBundledAssets never throws, making the catch (_) { _loadFuture = null; } retry branch unreachable and setting _bundledLoaded = true even if asset loading fails. *(Quote check: PASS (app/lib/services/planner_poi_service.dart:338-350); Guards: Inspected _loadBundledAssets (lines 338-350), _loadSalvamontAsset (lines 352-398), and _loadPeaksAsset (lines 400-450). Both inner methods wrap their entire async body in try { ... } catch (_) {}, so neither can throw or reject Future.wait.)*
- **Citat verbatim:**
```text
// planner_poi_service.dart:338-350
Future<void> _loadBundledAssets() async {
  try {
    await Future.wait([
      _loadSalvamontAsset(),
      _loadPeaksAsset(),
    ]);
    _bundledLoaded = true;
  } catch (_) {
    // Allow retry if initial load failed unexpectedly, while preserving any
    // items that succeeded.
    _loadFuture = null;
  }
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_loadBundledAssets\|_loadSalvamontAsset\|_loadPeaksAsset' -- app/lib`
```text
app/lib/services/planner_poi_service.dart:334:    _loadFuture ??= _loadBundledAssets();
app/lib/services/planner_poi_service.dart:338:  Future<void> _loadBundledAssets() async {
app/lib/services/planner_poi_service.dart:341:        _loadSalvamontAsset(),
app/lib/services/planner_poi_service.dart:342:        _loadPeaksAsset(),
app/lib/services/planner_poi_service.dart:352:  Future<void> _loadSalvamontAsset() async {
app/lib/services/planner_poi_service.dart:400:  Future<void> _loadPeaksAsset() as
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w '_loadBundledAssets\|_loadSalvamontAsset\|_loadPeaksAsset' -- app web db plugins scripts -> only planner_poi_service.dart:334,338,341,342,352,400`

#### PLAN-30 — `CONFIRMED` (20-verify-12.md), severitate `low`
- **Locație:** `app/lib/routes/route_planner_screen.dart:1218`, `app/lib/routes/route_planner_screen.dart:1693`, `app/lib/components/route_planner/route_alerts_banner.dart:227-230`, `app/lib/components/route_planner/planner_poi_overlay.dart:439-440`, `app/lib/routes/trip_assistant_screen.dart:121`
- **Notă verificator:** All cited UI strings bypass AppLocalizations (either untranslated English literals or inline isRo ternaries). *(Quote check: PASS (app/lib/routes/route_planner_screen.dart:1218,1693, app/lib/components/route_planner/route_alerts_banner.dart:227-230, app/lib/components/route_planner/planner_poi_overlay.dart:439-440, app/lib/routes/trip_assistant_screen.dart:121); Guards: Inspected all 4 cited files. Trail View and Off-grid in route_planner_screen.dart have no Romanian translation at all; route_alerts_banner.dart, planner_poi_overlay.dart, and trip_assistant_screen.dart use inline l10n.localeName.startsWith('ro') / isRo ternaries instead of AppLocalizations ARB keys.)*
- **Citat verbatim:**
```text
// route_planner_screen.dart:1218 & 1693
label: Text(
  'Trail View',
...
(spans.any((s) => s.surface == RouteSurfaceKind.offGrid)
    ? 'Off-grid'
    : '-'));

// route_alerts_banner.dart:227-230
final isRo = l10n.localeName.toLowerCase().startsWith('ro');
final offGridText = isRo
    ? (count == 1 ? '1 segment off-grid' : '$count segmente off-grid')
    : (count == 1 ? '1 off-grid segment' : '$count off-grid segments');
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked "'Trail View'\|'Off-grid'\|segmente off-grid" -- app/lib`
```text
app/lib/components/route_planner/route_alerts_banner.dart:229:          ? (count == 1 ? '1 segment off-grid' : '$count segmente off-grid')
app/lib/routes/route_planner_screen.dart:1218:        'Trail View',
app/lib/routes/route_planner_screen.dart:1693:                  ? 'Off-grid'
```
  - Verificare Faza 2: `git grep -n --untracked "'Trail View'\|'Off-grid'\|segmente off-grid" -- app/lib -> matches route_alerts_banner.dart:229, route_planner_screen.dart:1218,1693 (plus surface_breakdown_bar.dart:500 and trail_detail_map_screen.dart:516); direct reads confirmed planner_poi_overlay.dart:439-440 and trip_assistant_screen.dart:121`

#### PLAN-31 — `CONFIRMED` (20-verify-12.md), severitate `low`
- **Locație:** `app/lib/components/route_planner/settings_tab.dart:97-105`, `app/lib/components/route_planner/settings_tab.dart:188-189`, `app/lib/components/route_planner/route_anchor_sheet.dart:167-185`
- **Notă verificator:** Implementation (SettingsTab/ElevationTab accepting scrollController and RouteAnchorSheet handing it off via _activeIndex) directly contradicts the explicit doc contracts on SettingsTab and RouteAnchorSheet. *(Quote check: PASS (app/lib/components/route_planner/settings_tab.dart:97-105,188-189, app/lib/components/route_planner/route_anchor_sheet.dart:170-185); Guards: Checked route_anchor_sheet.dart:14-22,44-49,164-187, elevation_tab.dart:16-35, and settings_tab.dart:97-105,188-189. Because _activeIndex is mutually exclusive (0, 1, or 2), at most one tab receives scrollController per build, avoiding a runtime multi-attachment exception, but both route_anchor_sheet.dart:17-18 and settings_tab.dart:97-100 docstrings explicitly claim scrollController is NEVER passed to SettingsTab/ElevationTab and only wired to RouteAnchorListTab.)*
- **Citat verbatim:**
```text
// settings_tab.dart:97-105
/// Never accepts the sheet's shared `scrollController` (flutter#55388):
/// `TabBarView` keeps every page mounted simultaneously, so only
/// [RouteAnchorListTab] may hold that controller. This tab manages its own
/// scroll via a plain [SingleChildScrollView].
class SettingsTab extends ConsumerWidget {
  final ScrollController? scrollController;

// route_anchor_sheet.dart:170-185
RouteAnchorListTab(
  scrollController: _activeIndex == 0 ? scrollController : null,
),
ElevationTab(
  scrollController: _activeIndex == 1 ? scrollController : null,
),
SettingsTab(
  scrollController: _activeIndex == 2 ? scrollController : null,
),
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'scrollController' -- app/lib/components/route_planner`
```text
app/lib/components/route_planner/elevation_tab.dart:17:  final ScrollController? scrollController;
app/lib/components/route_planner/elevation_tab.dart:33:      controller: scrollController,
app/lib/components/route_planner/route_anchor_list_tab.dart:43:  final ScrollController? scrollController;
app/lib/components/route_planner/route_anchor_list_tab.dart:124:            scrollController: widget.scrollController,
app/lib/components/route_planner/route_anchor_sheet.dart:172:                       
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'scrollController' -- app/lib/components/route_planner -> matches elevation_tab.dart:17,33, route_anchor_list_tab.dart:43,124, route_anchor_sheet.dart:74,171-182, settings_tab.dart:102,189`

#### PLAN-32 — `CONFIRMED` (20-verify-12.md), severitate `low`
- **Locație:** `app/lib/util/route/map_matcher.dart:526-528`
- **Notă verificator:** Recomputing SphericalGreatCircle(a).distanceTo(b) per candidate segment inside _candidatesInWindow is redundant work when _cumulative[i + 1] - _cumulative[i] is already available. *(Quote check: PASS (app/lib/util/route/map_matcher.dart:526-528); Guards: Checked RouteMapMatcher callers (navigation_provider.dart:95,123, track_position_matcher.dart:51) and map_matcher.dart:83,496-540. _cumulative is already passed in and indexed as _cumulative[i] and _cumulative[i + 1] at lines 497-498; using _cumulative[i + 1] - _cumulative[i] avoids per-candidate SphericalGreatCircle.distanceTo trig inside the window loop and guarantees atd stays within [_cumulative[i], _cumulative[i + 1]].)*
- **Citat verbatim:**
```text
// map_matcher.dart:526-528
final segmentMeters = SphericalGreatCircle(a).distanceTo(b);
final atd = _cumulative[i] + t * segmentMeters;
final bearing = SphericalGreatCircle(a).initialBearingTo(b);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'segmentMeters' -- app/lib/util/route/map_matcher.dart`
```text
app/lib/util/route/map_matcher.dart:526:      final segmentMeters = SphericalGreatCircle(a).distanceTo(b);
app/lib/util/route/map_matcher.dart:527:      final atd = _cumulative[i] + t * segmentMeters;
```
  - Verificare Faza 2: `git grep -n --untracked 'segmentMeters' -- app/lib/util/route/map_matcher.dart -> lines 526 and 527`

#### PLAN-33 — `CONFIRMED` (20-verify-12.md), severitate `low`
- **Locație:** `app/lib/provider/route_anchor_provider.dart:92-106`
- **Notă verificator:** Defensive bug: orderedSegments walks beforeAnchorId -> afterAnchorId without a visited-id set; while current RouteAnchors mutators maintain acyclic chains, any cycle in segments causes an infinite loop/OOM. *(Quote check: PASS (app/lib/provider/route_anchor_provider.dart:92-106); Guards: Checked all segment-producing methods in route_anchor_provider.dart (closeLoop at 1590 creates a fresh UniqueKey anchor rather than pointing back to anchors.first.id; makeOutAndBack, reorder, insert, reverse also use fresh IDs or linear index chains). However, RouteAnchorsState is a public immutable class with no invariant check, and orderedSegments has no visited-id guard, so any cycle in segments triggers an infinite loop.)*
- **Citat verbatim:**
```text
// route_anchor_provider.dart:92-106
List<RouteSegment> get orderedSegments {
  if (anchors.isEmpty) return const [];

  final segByBefore = {for (final s in segments) s.beforeAnchorId: s};
  final ordered = <RouteSegment>[];
  var currentId = anchors.first.id;

  while (segByBefore.containsKey(currentId)) {
    final seg = segByBefore[currentId]!;
    ordered.add(seg);
    currentId = seg.afterAnchorId;
  }

  return ordered;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'orderedSegments' -- app/lib/provider/route_anchor_provider.dart`
```text
app/lib/provider/route_anchor_provider.dart:92:  List<RouteSegment> get orderedSegments {
app/lib/provider/route_anchor_provider.dart:146:    for (final seg in orderedSegments) {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'orderedSegments' -- app/lib/provider/route_anchor_provider.dart -> lines 92 and 146 (plus 8 more call sites across app/lib)`

#### SAFE-06 — `CONFIRMED` (20-verify-13.md), severitate `low`
- **Locație:** `app/lib/services/ble/ble_mesh_protocol.dart:17-269`, `app/lib/services/ble/ble_mesh_protocol.dart:271-1075`, `app/lib/services/ble/ble_mesh_protocol.dart:1077-1411`
- **Notă verificator:** 1411-line file with 3 clear cohesive seams (framing, codecs, deduplicator); low severity per §6 rubric. *(Quote check: PASS (app/lib/services/ble/ble_mesh_protocol.dart:127,277,1137); Guards: Verified wire sync framing/digest (lines 17-269), GroupBleCipher + 4 packet codecs + _computeIntegrity4B (lines 271-1075), and BlePacketDeduplicator (lines 1077-1411))*
- **Citat verbatim:**
```text
// ble_mesh_protocol.dart:127
Uint8List packSyncBuffer(
// ble_mesh_protocol.dart:277
class GroupBleCipher {
// ble_mesh_protocol.dart:1137
class BlePacketDeduplicator {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `wc -l app/lib/services/ble/ble_mesh_protocol.dart`
```text
1411 app/lib/services/ble/ble_mesh_protocol.dart
```
  - Verificare Faza 2: `wc -l app/lib/services/ble/ble_mesh_protocol.dart -> 1411 lines`

#### SAFE-09 — `CONFIRMED` (20-verify-13.md), severitate `low`
- **Locație:** `app/lib/components/navigation/sos_signal_card.dart:24-34`, `app/lib/services/sos/incoming_sos_bus.dart:289-306`, `app/lib/util/gpx/conversion.dart:105-112`, `app/lib/util/navigation/nav_fix.dart:88-103`
- **Notă verificator:** Verbatim quotes and proof confirmed; small geo-distance duplication and removable maplibre import in incoming_sos_bus.dart. Low severity per §6 rubric. *(Quote check: PASS (app/lib/components/navigation/sos_signal_card.dart:24-34; app/lib/services/sos/incoming_sos_bus.dart:289-305); Guards: Checked util/navigation/nav_fix.dart:92-103 (pure-Dart navDistanceM); sosDistanceMeters has 3 callers (incoming_sos_screen.dart:192, incoming_sos_bus.dart:489, trail_live_service.dart:671) so keeping a null/finite-guarded sosDistanceMeters backed by navDistanceM drops the maplibre import, while _signalHaversineM is directly replaceable by navDistanceM)*
- **Citat verbatim:**
```text
// sos_signal_card.dart:24-34
double _signalHaversineM(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  final dLat = (lat2 - lat1) * math.pi / 180.0;
  final dLon = (lon2 - lon1) * math.pi / 180.0;
  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(lat1 * math.pi / 180.0) *
          math.cos(lat2 * math.pi / 180.0) *
          math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.atan2(math.sqrt(a), math.sqrt(math.max(0.0, 1.0 - a)));
}
// incoming_sos_bus.dart:289-305
double? sosDistanceMeters(
  double? fromLat,
  double? fromLon,
  double toLat,
  double toLon,
) {
  if (fromLat == null ||
      fromLon == null ||
      !fromLat.isFinite ||
      !fromLon.isFinite ||
      !toLat.isFinite ||
      !toLon.isFinite) {
    return null;
  }
  final d = ml.SphericalGreatCircle(ml.Geographic(lat: fromLat, lon: fromLon))
      .distanceTo(ml.Geographic(lat: toLat, lon: toLon));
  return d.isFinite ? d : null;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E '6371000|SphericalGreatCircle' -- app/lib/components/navigation/sos_signal_card.dart app/lib/services/sos/incoming_sos_bus.dart app/lib/util/gpx/conversion.dart`
```text
app/lib/components/navigation/sos_signal_card.dart:25:  const r = 6371000.0;
app/lib/services/sos/incoming_sos_bus.dart:303:  final d = ml.SphericalGreatCircle(ml.Geographic(lat: fromLat, lon: fromLon))
app/lib/util/gpx/conversion.dart:109:  return SphericalGreatCircle(
```
  - Verificare Faza 2: `git grep -n --untracked -E '6371000|SphericalGreatCircle' -- app/lib/components/navigation/sos_signal_card.dart app/lib/services/sos/incoming_sos_bus.dart app/lib/util/gpx/conversion.dart -> 5 matches (lines 25, 303, 70, 83, 109); git grep -w 'ml' -- app/lib/services/sos/incoming_sos_bus.dart -> only lines 10, 303, 304`

#### SAFE-10 — `CONFIRMED` (20-verify-13.md), severitate `low`
- **Locație:** `app/lib/components/navigation/sos_signal_card.dart:43-53`, `app/lib/components/navigation/sos_banner_and_dialog.dart:282-286`
- **Notă verificator:** SosSignalCard.elevationM is accepted in constructor and passed by SosTriggerDialog (and 2 tests) but never read anywhere in SosSignalCard or _SosSignalCardState; low severity per §6 rubric. *(Quote check: PASS (app/lib/components/navigation/sos_signal_card.dart:40-54; app/lib/components/navigation/sos_banner_and_dialog.dart:282-286); Guards: Read _SosSignalCardState (lines 64-200) and confirmed findBestGsm112SignalSpot (lines 134-140) does not accept elevationM; field is write-only)*
- **Citat verbatim:**
```text
// sos_signal_card.dart:40-54
  const SosSignalCard({
    super.key,
    required this.lat,
    required this.lon,
    this.elevationM,
    this.demGrid,
    this.trailPoints = const <Geographic>[],
    this.spatialIndex,
    this.recommendationOverride,
    this.onGoToSignal,
  });

  final double lat;
  final double lon;
  final double? elevationM;
// sos_banner_and_dialog.dart:282-286
        SosSignalCard(
          lat: effectiveLat,
          lon: effectiveLon,
          elevationM: widget.userEle,
          demGrid: widget.demGrid,
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'elevationM' -- app/lib/components/navigation/sos_signal_card.dart`
```text
app/lib/components/navigation/sos_signal_card.dart:43:    this.elevationM,
app/lib/components/navigation/sos_signal_card.dart:53:  final double? elevationM;
```
  - Verificare Faza 2: `git grep -n --untracked -w 'elevationM' -- app/lib/components/navigation/sos_signal_card.dart -> only lines 43 and 53; also checked app/test (passed in sos_calm_screen_test.dart:237 and gsm_no_terrain_test.dart:54, never read)`

#### SAFE-11 — `PARTLY` (20-verify-13.md), severitate `low`
- **Locație:** `app/lib/services/sos/sos_radio.dart:31-75`
- **Parte exclusă la verificare:** Drop the claim that `_airSubs` is dead: `_airSubs` stores the active `StreamSubscription<bool>` for `_fallback.airState` created by `watchAir()` -> `_watch(_fallback)` (`sos_controller.dart:301`, `sos_radio.dart:65-75`).
- **Notă verificator:** register, unregister, and _override are dead (0 callers in production or tests), and SosRadioRouter._air / _airSubs lack dispose(), but _airSubs IS used in production for _fallback.airState forwarding. Downgraded from medium to low per §6 rubric: dead override API and cleanup on a singleton provider. *(Quote check: PASS (app/lib/services/sos/sos_radio.dart:31-55); Guards: Checked sos_controller.dart:50-52 (sosRadioProvider has no ref.onDispose and SosRadioRouter has no dispose() to close _air or cancel _airSubs) and sos_controller.dart:298-307 (_watchAir calls radio.watchAir() which populates _airSubs[_fallback]); sosRadioProvider is a non-autoDispose singleton Provider)*
- **Citat verbatim:**
```text
class SosRadioRouter implements SosRadio, SosRadioHealth {
  SosRadioRouter({required SosRadio fallback}) : _fallback = fallback;

  final SosRadio _fallback;
  SosRadio? _override;

  SosRadio get current => _override ?? _fallback;

  /// The navigation screen takes the radio while it is mounted. The shared
  /// broadcaster is silenced first so two advertisers never run at once.
  Future<void> register(SosRadio radio, {String? silenceClientSosId}) async {
    if (identical(_override, radio)) return;
    _override = radio;
    if (_airSubs.isNotEmpty) _watch(radio);
    if (silenceClientSosId != null) {
      try {
        await _fallback.stopAlert(silenceClientSosId);
      } catch (_) {}
    }
  }

  /// Gives the radio back to the shared broadcaster.
  void unregister(SosRadio radio) {
    if (identical(_override, radio)) _override = null;
  }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'sosRadioProvider|SosRadioRouter' -- app/lib app/test && git grep -n --untracked -w 'unregister' -- app/lib app/test`
```text
app/lib/services/sos/sos_controller.dart:50:final sosRadioProvider = Provider<SosRadioRouter>(
app/lib/services/sos/sos_controller.dart:51:  (ref) => SosRadioRouter(fallback: ref.watch(sosBleBroadcasterProvider)),
app/lib/services/sos/sos_controller.dart:60:  final radio = ref.watch(sosRadioProvider);
app/lib/services/sos/sos_controller.dart:282:  SosRadio get _radio => ref.read(sosRadioProvider);
app/lib/services/sos/sos_controller.dart:300:      final radio = ref.read(sosRadioProvider);
app/li
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -E 'sosRadioProvider|SosRadioRouter' -- app web db plugins scripts .github Makefile -> sos_controller.dart:50,51,60,282,300, sos_radio.dart:31,32, sos_single_owner_test.dart:319; git grep -w 'unregister' -- app web db plugins scripts .github Makefile -> only sos_radio.dart:53 (plus unrelated vendor tiptap_flutter); git grep -w 'register' -- app/lib app/test -> only sos_radio.dart:41 for SosRadioRouter; git grep -w '_airSubs' -> used at sos_radio.dart:44,62,66,67 via watchAir() called at sos_controller.dart:301`

#### SAFE-12 — `CONFIRMED` (20-verify-13.md), severitate `low`
- **Locație:** `app/lib/services/ble/ble_mesh_engine.dart:143-146`, `app/lib/services/ble/ble_mesh_engine.dart:196-199`
- **Notă verificator:** All 4 constructor callbacks and fields in BleMeshEngine have zero callers anywhere in app/lib or app/test; dead code, low severity per §6 rubric. *(Quote check: PASS (app/lib/services/ble/ble_mesh_engine.dart:143-146,196-199); Guards: Checked all BleMeshEngine(...) constructor call sites across app/lib and app/test; none pass any of the 4 callbacks (all consumers listen to on*Received streams))*
- **Citat verbatim:**
```text
// ble_mesh_engine.dart:143-146 & 196-199
    this.onGroupPosCallback,
    this.onSosAlertCallback,
    this.onSosAckCallback,
    this.onSosResolvedCallback,
  })
  ...
  final ValueChanged<BleGroupPosPacket>? onGroupPosCallback;
  final ValueChanged<BleSosAlertPacket>? onSosAlertCallback;
  final ValueChanged<BleSosAckPacket>? onSosAckCallback;
  final ValueChanged<BleSosResolvedPacket>? onSosResolvedCallback;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'onGroupPosCallback|onSosAlertCallback|onSosAckCallback|onSosResolvedCallback' -- app/lib app/test`
```text
app/lib/services/ble/ble_mesh_engine.dart:143:    this.onGroupPosCallback,
app/lib/services/ble/ble_mesh_engine.dart:144:    this.onSosAlertCallback,
app/lib/services/ble/ble_mesh_engine.dart:145:    this.onSosAckCallback,
app/lib/services/ble/ble_mesh_engine.dart:146:    this.onSosResolvedCallback,
app/lib/services/ble/ble_mesh_engine.dart:196:  final ValueChanged<BleGroupPosPacket>? onGroupPosCallback;
app/lib/services/ble/ble_mesh_engine.dart:197:  final ValueChanged<BleSosAlertPacket>? onSos
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -E 'onGroupPosCallback|onSosAlertCallback|onSosAckCallback|onSosResolvedCallback' -- app web db plugins scripts .github Makefile -> all 12 matches are internal to ble_mesh_engine.dart (143-146, 196-199, 1065, 1115, 1151, 1200)`

#### SAFE-13 — `CONFIRMED` (20-verify-13.md), severitate `low`
- **Locație:** `app/lib/services/ble/ble_mesh_engine.dart:274-277`, `app/lib/services/ble/ble_mesh_engine.dart:657-665`
- **Notă verificator:** Dead public getters and method in BleMeshEngine with zero callers across repository; low severity per §6 rubric. *(Quote check: PASS (app/lib/services/ble/ble_mesh_engine.dart:274-277,657-665); Guards: Checked all BleMeshEngine references across app/lib and app/test; zero callers use radioModeListenable, sosPowerPhaseListenable, or clearLocalSosAlert (stopLocalSosAlert is used instead))*
- **Citat verbatim:**
```text
// ble_mesh_engine.dart:274-277
  ValueListenable<BleRadioMode> get radioModeListenable => _radioMode;

  ValueListenable<BleSosPowerPhase> get sosPowerPhaseListenable =>
      _sosPowerPhase;
// ble_mesh_engine.dart:657-665
  /// Clears the locally originated active SOS alert without emitting `0x04`.
  Future<void> clearLocalSosAlert() async {
    _localSosAlert = null;
    _localSosAlertFrame = null;
    if (!_disposed &&
        _isSupportedPlatform &&
        _radioMode.value != BleRadioMode.idleOff) {
      await _syncOrStartNative();
    }
  }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'radioModeListenable|sosPowerPhaseListenable|clearLocalSosAlert' -- app/lib app/test`
```text
app/lib/services/ble/ble_mesh_engine.dart:274:  ValueListenable<BleRadioMode> get radioModeListenable => _radioMode;
app/lib/services/ble/ble_mesh_engine.dart:276:  ValueListenable<BleSosPowerPhase> get sosPowerPhaseListenable =>
app/lib/services/ble/ble_mesh_engine.dart:657:  Future<void> clearLocalSosAlert() async {
```
  - Verificare Faza 2: `git grep -n --untracked -E 'radioModeListenable|sosPowerPhaseListenable|clearLocalSosAlert' -- app web db plugins scripts .github Makefile -> only their 3 definitions in ble_mesh_engine.dart:274,276,657`

#### SAFE-14 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/lib/services/power/mountain_motion_channel.dart:7-14`, `app/lib/services/power/mountain_motion_channel.dart:208-212`, `app/lib/services/power/mountain_power_engine.dart:246-256`
- **Notă verificator:** Verbatim quotes and zero-emitter proofs hold across Dart, Kotlin, Swift, and tests. Dead enum/switch/case branch is safe to remove or implement; low severity. *(Quote check: PASS (app/lib/services/power/mountain_motion_channel.dart:7-14, 208-212; app/lib/services/power/mountain_power_engine.dart:246-256); Guards: Checked Android MountainMotionPlugin.kt, iOS MountainMotionPlugin.swift, navigation_screen.dart:993-1016, and app/test/services/power/mountain_motion_channel_test.dart. Battery updates are polled via getBatterySnapshot() every 15s; no native push event with kind=='battery' exists.)*
- **Citat verbatim:**
```text
// mountain_motion_channel.dart:208-212
    final kind = switch (kindStr) {
      'step_wake' => MountainMotionEventKind.stepWake,
      'battery' => MountainMotionEventKind.battery,
      _ => MountainMotionEventKind.motionSample,
    };
// mountain_power_engine.dart:246-256
      case MountainMotionEventKind.battery:
        final pct = event.batteryPercent;
        if (pct != null) {
          ingestBatterySnapshot(
            MountainBatterySnapshot(
              batteryPercent: pct,
              osLowPowerMode: event.osLowPowerMode ?? false,
            ),
          );
        }
        return;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked '"battery"' -- app/android app/ios`
```text
(0 matches)
```
  - Cmd: `git grep -n --untracked -E 'MountainMotionEventKind\.battery' -- app/lib app/test`
```text
app/lib/services/power/mountain_motion_channel.dart:210:      'battery' => MountainMotionEventKind.battery,
app/lib/services/power/mountain_power_engine.dart:246:      case MountainMotionEventKind.battery:
```
  - Verificare Faza 2: `git grep -n --untracked '"battery"' -- app/android app/ios -> empty; git grep -n --untracked -w 'battery' -- app/lib/services/power -> only channel enum/switch (lines 10, 210) and engine case (line 246); git grep -n --untracked 'battery' -- app/android app/ios app/test/services/power -> native plugins only emit batteryPercent in getBatterySnapshot/getBatteryHealthStatus, and tests only test getBatterySnapshot.`

#### SAFE-15 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/lib/services/sos/sos_sender.dart:725-726`
- **Notă verificator:** Method has zero callers in production or test code; verbatim quote matches. *(Quote check: PASS (app/lib/services/sos/sos_sender.dart:725-726); Guards: Checked entire repo including tests; superseded by serverStatusOf.)*
- **Citat verbatim:**
```text
Future<bool> isStillActiveOnServer(PendingMySosEntry mine) async =>
    await serverStatusOf(mine) == 'active';
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'isStillActiveOnServer' -- app/lib app/test`
```text
app/lib/services/sos/sos_sender.dart:725:  Future<bool> isStillActiveOnServer(PendingMySosEntry mine) async =>
app/lib/services/sos/sos_sender.dart:731:  /// caller must change nothing. Throws like [isStillActiveOnServer].
```
  - Verificare Faza 2: `git grep -n --untracked -w 'isStillActiveOnServer' -- app web db plugins scripts -> only definition at sos_sender.dart:725 and doc-comment ref [isStillActiveOnServer] at sos_sender.dart:731.`

#### SAFE-16 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/lib/services/sos/incoming_sos_bus.dart:18-20`
- **Notă verificator:** IncomingSosSource.sse is documented as not produced yet and has zero constructors or switch branches anywhere. Removing ', sse' does not remove a full line. *(Quote check: PASS (app/lib/services/sos/incoming_sos_bus.dart:18-20); Guards: Checked all references to IncomingSosSource across app/lib and app/test; tryParsePayload falls back to IncomingSosSource.server and nothing produces 'sse'. Not listed in §3 known decisions.)*
- **Citat verbatim:**
```text
/// Where an incoming SOS was heard. `sse` is not produced yet (see the G4
/// plan, Contract notes): server alerts from SSE and heartbeats are `server`.
enum IncomingSosSource { server, sse, ble }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'IncomingSosSource\.sse' -- app/lib app/test`
```text
(0 matches)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'sse' -- app/lib/services/sos app/test/services/sos -> only comment line 18 and enum line 20; git grep -n --untracked 'IncomingSosSource' -- app web db plugins scripts -> only .ble and .server constructed or tested.`

#### SAFE-17 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/lib/services/ble/sos_crypto_and_outbox.dart:212-214`, `app/lib/services/ble/sos_crypto_and_outbox.dart:265-269`
- **Notă verificator:** verifyPreimage, verifyBytes, and clientSosIdBytes (plus _clientSosIdBytes backing field/param) are completely dead (~9 removable lines); sosSecretBytes and sosClaimHashBytes are test-only (excluded from removable count). *(Quote check: PASS (app/lib/services/ble/sos_crypto_and_outbox.dart:212-214, 265-269); Guards: Also checked _clientSosIdBytes, _sosSecretBytes, _sosClaimHashBytes fields in sos_crypto_and_outbox.dart:196-214,257-260; they are only written in the private constructor and read by those getters.)*
- **Citat verbatim:**
```text
// sos_crypto_and_outbox.dart:212-214 & 265-269
  Uint8List get clientSosIdBytes => Uint8List.fromList(_clientSosIdBytes);
  Uint8List get sosSecretBytes => Uint8List.fromList(_sosSecretBytes);
  Uint8List get sosClaimHashBytes => Uint8List.fromList(_sosClaimHashBytes);
...
  static bool verifyPreimage(String secretHex32, String expectedHashHex16) =>
      verifyPreimageHex(secretHex32, expectedHashHex16);

  static bool verifyBytes(Uint8List reveal16B, Uint8List expectedHash8B) =>
      verifyPreimageBytes(reveal16B, expectedHash8B);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'verifyPreimage\(|verifyBytes\(|clientSosIdBytes|sosSecretBytes|sosClaimHashBytes' -- app/lib app/test`
```text
app/lib/services/ble/sos_crypto_and_outbox.dart:212:  Uint8List get clientSosIdBytes => Uint8List.fromList(_clientSosIdBytes);
app/lib/services/ble/sos_crypto_and_outbox.dart:213:  Uint8List get sosSecretBytes => Uint8List.fromList(_sosSecretBytes);
app/lib/services/ble/sos_crypto_and_outbox.dart:214:  Uint8List get sosClaimHashBytes => Uint8List.fromList(_sosClaimHashBytes);
app/lib/services/ble/sos_crypto_and_outbox.dart:265:  static bool verifyPreimage(String secretHex32, String expectedHashH
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -E 'verifyPreimage\(|verifyBytes\(|clientSosIdBytes|sosSecretBytes|sosClaimHashBytes' -- app/lib app/test -> verifyPreimage, verifyBytes, clientSosIdBytes have 0 callers; sosSecretBytes and sosClaimHashBytes are read only in app/test/services/ble_mesh_protocol_test.dart:26,27,34,39,41.`

#### SAFE-18 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:375-420`
- **Notă verificator:** Dart wrapper RescueCoordinatesAndSignalCard has zero production callers and silently drops trailPoints; only its unused trailPoints param/field (2 lines) are dead without updating the test. *(Quote check: PASS (app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:375-420); Guards: Checked SosHereCard in rescue_coordinates_and_signal_card.dart:32-62 (does not accept trailPoints) and sos_112_and_waze_photo_test.dart:10-25 (does not pass trailPoints).)*
- **Citat verbatim:**
```text
/// Backward-compatible alias wrapper delegating to [SosHereCard].
class RescueCoordinatesAndSignalCard extends StatelessWidget {
  const RescueCoordinatesAndSignalCard({
    super.key = const ValueKey('rescue-coordinates-card'),
    ...
    this.trailPoints = const <Geographic>[],
...
  @override
  Widget build(BuildContext context) {
    return SosHereCard(
      key: key,
      lat: lat,
      lon: lon,
      elevationM: elevationM,
      accuracyM: accuracyM,
      reasonRo: reasonRo,
      demGrid: demGrid,
      isApproximate: isApproximate,
      locatingText: locatingText,
      approximateText: approximateText,
      initiallyExpandedFormats: initiallyExpandedFormats,
    );
  }
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'RescueCoordinatesAndSignalCard' -- app/lib app/test`
```text
app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:376:class RescueCoordinatesAndSignalCard extends StatelessWidget {
app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:377:  const RescueCoordinatesAndSignalCard({
app/test/components/sos_112_and_waze_photo_test.dart:10:    'RescueCoordinatesAndSignalCard renders offline WGS84, DMS, UTM 35T, Plus Code and SMS 113',
app/test/components/sos_112_and_waze_photo_test.dart:15:            body: RescueCoordinatesAndS
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'RescueCoordinatesAndSignalCard' -- app web db plugins scripts -> in Dart only defined at rescue_coordinates_and_signal_card.dart:376-377 and constructed in app/test/components/sos_112_and_waze_photo_test.dart:15 (web/ match is an unrelated Svelte component).`

#### SAFE-19 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/lib/services/ble/ble_mesh_engine.dart:80-83`, `app/lib/services/ble/ble_mesh_engine.dart:95-97`
- **Notă verificator:** Verbatim quotes and test-only status in Dart hold; low severity cleanup or diagnostic logging opportunity. *(Quote check: PASS (app/lib/services/ble/ble_mesh_engine.dart:80-83, 95-97); Guards: Checked _confirmAdvertising and advertiseState handling in ble_mesh_engine.dart; production Dart never reads BleNativeState.advertiseError.)*
- **Citat verbatim:**
```text
// ble_mesh_engine.dart:80-83 & 95-97
  /// Last advertiser failure code the native side saw (Android
  /// `AdvertiseCallback.ADVERTISE_FAILED_*`, iOS error code), or `null` when
  /// the last start worked / none was reported.
  final int? advertiseError;
...
      advertiseError: map['advertiseError'] is num
          ? (map['advertiseError'] as num).toInt()
          : null,
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'advertiseError' -- app/lib app/test`
```text
app/lib/services/ble/ble_mesh_engine.dart:60:    this.advertiseError,
app/lib/services/ble/ble_mesh_engine.dart:83:  final int? advertiseError;
app/lib/services/ble/ble_mesh_engine.dart:95:      advertiseError: map['advertiseError'] is num
app/lib/services/ble/ble_mesh_engine.dart:96:          ? (map['advertiseError'] as num).toInt()
app/test/services/sos/ble_shared_engine_test.dart:21:  int? advertiseError;
app/test/services/sos/ble_shared_engine_test.dart:42:          if (advertiseError != nul
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'advertiseError' -- app web db plugins scripts -> populated by BleProximityPlugin.kt:229 and BleProximityPlugin.swift:130-140, parsed in BleNativeState.fromMap at ble_mesh_engine.dart:95-96, and only read in app/test/services/sos/ble_shared_engine_test.dart:266,268.`

#### SAFE-20 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/lib/services/ble/ble_mesh_protocol.dart:566-589`, `app/lib/services/ble/ble_mesh_protocol.dart:609-610`
- **Notă verificator:** Wire bit is implemented and unit-tested in BleSosAlertPacket but never wired or read in production Dart; low severity. *(Quote check: PASS (app/lib/services/ble/ble_mesh_protocol.dart:566-589, 609-610); Guards: Checked SosSender.blePacketFor (sos_sender.dart:160-175) and all BleSosAlertPacket constructions; batteryCritical is never passed or read in production.)*
- **Citat verbatim:**
```text
// ble_mesh_protocol.dart:566-589 & 609
  this.batteryCritical = false,
  this.isStationary = false,
...
  final bool batteryCritical;
  final bool isStationary;
...
  if (batteryCritical) out |= flagBatteryCritical;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'batteryCritical' -- app/lib app/test`
```text
app/lib/services/ble/ble_mesh_protocol.dart:566:    this.batteryCritical = false,
app/lib/services/ble/ble_mesh_protocol.dart:589:  final bool batteryCritical;
app/lib/services/ble/ble_mesh_protocol.dart:609:    if (batteryCritical) out |= flagBatteryCritical;
app/lib/services/ble/ble_mesh_protocol.dart:752:      batteryCritical: (rf & flagBatteryCritical) != 0,
app/test/services/ble_mesh_protocol_test.dart:185:        batteryCritical: true,
app/test/services/ble_mesh_protocol_test.dart:210:    
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'batteryCritical' -- app web db plugins scripts -> only protocol class (566, 589, 609, 752) and app/test/services/ble_mesh_protocol_test.dart:185,210.`

#### SAFE-21 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/lib/services/ble/ble_mesh_protocol.dart:958-960`
- **Notă verificator:** BleSosResolvedPacket.statusCancelled (0x02) is only referenced in encode/decode validation and never constructed in production or tests; low severity. *(Quote check: PASS (app/lib/services/ble/ble_mesh_protocol.dart:958-960); Guards: Checked MySosController._broadcastResolvedPacket (sos_controller.dart:707) and all BleSosResolvedPacket call sites across app/lib and app/test; only default statusResolved (0x01) is ever constructed.)*
- **Citat verbatim:**
```text
static const int statusResolved = 0x01;
static const int statusCancelled = 0x02;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'statusCancelled' -- app/lib app/test`
```text
app/lib/services/ble/ble_mesh_protocol.dart:959:  static const int statusCancelled = 0x02;
app/lib/services/ble/ble_mesh_protocol.dart:983:    if (status != statusResolved && status != statusCancelled) {
app/lib/services/ble/ble_mesh_protocol.dart:987:        'Must be statusResolved (0x01) or statusCancelled (0x02)',
app/lib/services/ble/ble_mesh_protocol.dart:1025:    if (wireStatus != statusResolved && wireStatus != statusCancelled) {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'statusCancelled' -- app web db plugins scripts -> only ble_mesh_protocol.dart:959, 983, 987, 1025.`

#### SAFE-22 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/lib/services/ble/nearby_peer_counter.dart:26-48`, `app/lib/services/ble/nearby_peer_counter.dart:78-87`
- **Notă verificator:** Mechanics and quotes are exact, but severity is re-graded from medium to low because native 10s peerSeen throttling and the 2-minute TTL keep normal mountain peer counts tiny; still a valid simplification/defensive cap. *(Quote check: PASS (app/lib/services/ble/nearby_peer_counter.dart:26, 39-48, 78-87); Guards: Checked BleProximityPlugin.kt:1278-1292 and BleProximityPlugin.swift:22,765-770: native plugins throttle peerSeen to once per 10s per peerId (and Android caps peerLastSeenEmitMs at 256), and NearbyPeerCounter has a 2-minute TTL with a 15s cleanup timer. However, frame/packet and syncBuffer events call record() without throttling, rotating MACs can grow _lastSeenByPeer within the 2-min window without a cap, and _evictExpiredAt unconditionally runs both removeWhere and updateAll on every record() call.)*
- **Citat verbatim:**
```text
// nearby_peer_counter.dart:26, 39-48, 78-87
  final Map<String, DateTime> _lastSeenByPeer = <String, DateTime>{};
...
  void record(String peerId) {
    if (_disposed) return;
    final id = peerId.trim();
    if (id.isEmpty) return;

    final now = _clock();
    _evictExpiredAt(now);
    _lastSeenByPeer[id] = now;
    _syncCountAndTimer();
  }
...
  void _evictExpiredAt(DateTime now) {
    if (_lastSeenByPeer.isEmpty) return;
    _lastSeenByPeer.removeWhere((_, seenAt) {
      if (now.isBefore(seenAt)) return false;
      return now.difference(seenAt) >= window;
    });
    _lastSeenByPeer.updateAll(
      (_, seenAt) => now.isBefore(seenAt) ? now : seenAt,
    );
  }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'record' -- app/lib/services/ble/ble_mesh_engine.dart`
```text
app/lib/services/ble/ble_mesh_engine.dart:962:          _nearbyPeerCounter.record(peerId);
app/lib/services/ble/ble_mesh_engine.dart:973:          _nearbyPeerCounter.record(peerId);
app/lib/services/ble/ble_mesh_engine.dart:984:          _nearbyPeerCounter.record(peerId);
```
  - Verificare Faza 2: `git grep -n --untracked -w 'record' -- app/lib/services/ble/ble_mesh_engine.dart -> called at lines 962 (peerSeen), 973 (frame/packet), 984 (syncBuffer).`

#### SAFE-23 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/lib/services/sos/incoming_sos_bus.dart:198-200`, `app/lib/services/sos/incoming_sos_bus.dart:244-255`, `app/lib/services/sos/incoming_sos_bus.dart:376-376`, `app/lib/services/sos/sos_sender.dart:145-157`
- **Notă verificator:** All four session-lifetime collections lack pruning/cleanup; per-session SOS volume is small, so low severity. *(Quote check: PASS (app/lib/services/sos/incoming_sos_bus.dart:198-200, 244-255, 376; app/lib/services/sos/sos_sender.dart:145-157); Guards: Checked all mutations of _known, _resolved, _resolvedKeys in incoming_sos_bus.dart and _watches in sos_sender.dart; no TTL or cap exists on any of them.)*
- **Citat verbatim:**
```text
// incoming_sos_bus.dart:198-200 & 244-255
  final Map<String, IncomingSos> _known = <String, IncomingSos>{};
  final List<String> _open = <String>[];
  final Set<String> _resolved = <String>{};
...
  void dismiss(String id) {
    if (_open.remove(id)) notifyListeners();
  }
// incoming_sos_bus.dart:376
  final Set<String> _resolvedKeys = <String>{};
// sos_sender.dart:145
  final Map<String, Stopwatch> _watches = <String, Stopwatch>{};
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E '_known|_resolved|_resolvedKeys|_watches' -- app/lib/services/sos/incoming_sos_bus.dart app/lib/services/sos/sos_sender.dart`
```text
app/lib/services/sos/incoming_sos_bus.dart:198:  final Map<String, IncomingSos> _known = <String, IncomingSos>{};
app/lib/services/sos/incoming_sos_bus.dart:200:  final Set<String> _resolved = <String>{};
app/lib/services/sos/incoming_sos_bus.dart:376:  final Set<String> _resolvedKeys = <String>{};
app/lib/services/sos/sos_sender.dart:145:  final Map<String, Stopwatch> _watches = <String, Stopwatch>{};
```
  - Verificare Faza 2: `git grep -n --untracked -E '_known|_resolved|_resolvedKeys|_watches' -- app/lib/services/sos/incoming_sos_bus.dart app/lib/services/sos/sos_sender.dart -> confirmed all usages; dismiss() never removes from _known, _resolved and _resolvedKeys have no eviction/cap, and _watches.putIfAbsent at sos_sender.dart:319 has no corresponding stop/remove.`

#### SAFE-24 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt:133-146`, `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:443-459`
- **Notă verificator:** Both resource-leak on exception in MainActivity.kt and misleading false return when stepCounterSensor succeeds without accelSensor in MountainMotionPlugin.kt are verified; low severity since callers currently ignore the bool and R.raw.sos_alarm failures are rare. *(Quote check: PASS (app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt:133-146; app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:443-459); Guards: Checked MainActivity.stopSosAlarm() (lines 181-192, only closes sosPlayer/sosVibrator, not afd on throw) and MountainMotionPlugin.ensureStepCounterRegistered() (lines 367-381, sets stepRegistered=true before startStepMonitoringInternal returns accelRegistered).)*
- **Citat verbatim:**
```text
// MainActivity.kt:134-144
        val afd = resources.openRawResourceFd(R.raw.sos_alarm)
        val player = MediaPlayer()
        player.setAudioAttributes(...)
        player.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
        afd.close()
// MountainMotionPlugin.kt:443-458
    private fun startStepMonitoringInternal(): Boolean {
        ensureStepCounterRegistered()
        val sm = sensorManager ?: return false
        cancelSignificantMotionSafe(sm)
        wakeSentinelMode = false
        resetWindow()
        val accel = accelSensor ?: return false
        if (!accelRegistered) {
            accelRegistered = sm.registerListener(...)
        }
        return accelRegistered
    }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'openRawResourceFd|ensureStepCounterRegistered' -- app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt`
```text
app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt:134:            val afd = resources.openRawResourceFd(R.raw.sos_alarm)
app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:367:    private fun ensureStepCounterRegistered() {
app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:444:        ensureStepCounterRegistered()
app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:462:        ens
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -E 'openRawResourceFd|ensureStepCounterRegistered' -- app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt -> exact matches; git grep -n --untracked -w 'startStepMonitoring' -- app/lib -> callers at navigation_screen.dart:770,1003 and step_permission_prompt.dart:16,42 ignore the returned Boolean.`

#### SAFE-25 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/lib/services/ble/sos_crypto_and_outbox.dart:1822-1883`, `app/lib/models/live/trail_live_models.dart:12-48`, `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:722-754`, `app/ios/Runner/MountainMotionPlugin.swift:482-506`
- **Notă verificator:** All 6 JSON coercion helpers (~62 lines) are duplicated verbatim between sos_crypto_and_outbox.dart and trail_live_models.dart, and both native plugins duplicate battery level/low-power reads across two methods; low severity. *(Quote check: PASS (app/lib/services/ble/sos_crypto_and_outbox.dart:1822-1883; app/lib/models/live/trail_live_models.dart:12-91; app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:722-754; app/ios/Runner/MountainMotionPlugin.swift:482-506); Guards: Checked imports of trail_live_models.dart (only dart:convert and dart:math); extracting shared JSON coercion helpers introduces no circular dependency.)*
- **Citat verbatim:**
```text
// sos_crypto_and_outbox.dart:1822-1838
String? _optStr(Object? raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  return s.isEmpty ? null : s;
}
double _numDouble(Object? raw, [double fallback = 0.0]) {
  if (raw is num) {
    final d = raw.toDouble();
    return d.isFinite ? d : fallback;
  }
  if (raw is String) {
    final d = double.tryParse(raw.trim());
    if (d != null && d.isFinite) return d;
  }
  return fallback;
}
// trail_live_models.dart:12-46
String? _parseOptionalString(Object? raw) {
  if (raw == null) return null;
  final text = raw.toString().trim();
  return text.isEmpty ? null : text;
}
double _parseDouble(Object? raw, [double fallback = 0.0]) {
  if (raw is num) {
    final val = raw.toDouble();
    return val.isFinite ? val : fallback;
  }
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return fallback;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'readBatterySnapshot|readBatteryHealthStatus' -- app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt app/ios/Runner/MountainMotionPlugin.swift`
```text
app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:406:                result.success(readBatterySnapshot())
app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:409:                result.success(readBatteryHealthStatus())
app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:722:    private fun readBatterySnapshot(): Map<String, Any> {
app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotion
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -E 'readBatterySnapshot|readBatteryHealthStatus' -- app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt app/ios/Runner/MountainMotionPlugin.swift -> exact matches; direct inspection confirms 6 identical JSON coercion helpers across sos_crypto_and_outbox.dart and trail_live_models.dart.`

#### SAFE-26 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/lib/components/navigation/sos_banner_and_dialog.dart:797-809`, `app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:99-100`, `app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:187-200`, `app/lib/routes/incoming_sos_screen.dart:525-541`
- **Notă verificator:** Identical Clipboard.setData + context.mounted + hideCurrentSnackBar/showSnackBar pattern in 3 SOS widgets and trivial 2-line _formatCoordPair wrapper; low severity. *(Quote check: PASS (app/lib/components/navigation/sos_banner_and_dialog.dart:797-809; app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:99-100, 187-200; app/lib/routes/incoming_sos_screen.dart:525-541); Guards: Checked _formatCoordPair usages in rescue_coordinates_and_signal_card.dart (only called once at line 218, forwarding straight to formatSosCoordPair).)*
- **Citat verbatim:**
```text
// sos_banner_and_dialog.dart:798-808
                final copyText = _clipboardText(eleM, pair);
                await Clipboard.setData(ClipboardData(text: copyText));
                if (!context.mounted) return;
                ScaffoldMessenger.maybeOf(context)
                  ?..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(l10n.sos_copied),
                      duration: const Duration(seconds: 2),
                    ),
                  );
// rescue_coordinates_and_signal_card.dart:99-100 & 188-199
  String _formatCoordPair(double lat, double lon, String localeName) =>
      formatSosCoordPair(lat, lon, localeName: localeName);
...
                await Clipboard.setData(
                  ClipboardData(text: bundle.clipboardFullCardRo),
                );
                if (!context.mounted) return;
                ScaffoldMessenger.maybeOf(context)
                  ?..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(l10n.sos_copied),
                      duration: const Duration(seconds: 2),
                    ),
                  );
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'hideCurrentSnackBar' -- app/lib/components/navigation app/lib/routes/incoming_sos_screen.dart`
```text
app/lib/components/navigation/sos_banner_and_dialog.dart:802:                    ?..hideCurrentSnackBar()
app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:193:                    ?..hideCurrentSnackBar()
app/lib/routes/incoming_sos_screen.dart:534:                ?..hideCurrentSnackBar()
```
  - Verificare Faza 2: `git grep -n --untracked 'hideCurrentSnackBar' -- app/lib/components/navigation app/lib/routes/incoming_sos_screen.dart -> matches all 3 SOS widgets (plus group_sheet.dart:674).`

#### SAFE-27 — `CONFIRMED` (20-verify-14.md), severitate `low`
- **Locație:** `app/lib/components/navigation/my_sos_overlay.dart:187-214`
- **Notă verificator:** Short-circuit prevents work when idle, but during an active SOS resolveNearestSalvamont runs synchronously on every Riverpod rebuild instead of being memoized; low severity. *(Quote check: PASS (app/lib/components/navigation/my_sos_overlay.dart:187-214); Guards: Checked salvamont_ro.json (108 points, 42 services) and MySosOverlay.build (lines 189-191 short-circuit with SizedBox.shrink when sos.active == null && !sos.failed && !sos.submitting). While an SOS is active/submitting/failed, any rebuild from mySosProvider, onlineStatusProvider, localeProvider, or salvamontDatasetProvider recomputes resolveNearestSalvamont.)*
- **Citat verbatim:**
```text
@override
Widget build(BuildContext context, WidgetRef ref) {
  final sos = ref.watch(mySosProvider);
  if (sos.active == null && !sos.failed && !sos.submitting) {
    return const SizedBox.shrink();
  }
  final isOnline = ref.watch(onlineStatusProvider);
  ...
  final ds = ref.watch(salvamontDatasetProvider).value;
  final active = sos.active;
  final hasCoords = SosActiveCoordsBlock.hasValidCoordinates(
    active?.lat,
    active?.lon,
  );
  final res = (ds == null || !hasCoords)
      ? null
      : resolveNearestSalvamont(
          ds,
          active!.lat,
          active.lon,
          userEle: active.ele > 0 ? active.ele : null,
          localeCode: langCode,
        );
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'resolveNearestSalvamont' -- app/lib/components/navigation/my_sos_overlay.dart`
```text
app/lib/components/navigation/my_sos_overlay.dart:208:        : resolveNearestSalvamont(
```
  - Verificare Faza 2: `git grep -n --untracked -w 'resolveNearestSalvamont' -- app/lib/components/navigation/my_sos_overlay.dart -> line 208 inside Widget build().`

#### TRAIL-20 — `CONFIRMED` (20-verify-16.md), severitate `low`
- **Locație:** `app/lib/components/trail/page/trail_stats_row.dart:190-195`, `app/lib/components/trail/page/trail_stats_row.dart:222-224`, `app/lib/components/trail/page/trail_stats_row.dart:348-360`, `app/lib/components/trail/page/trail_stats_row.dart:382-389`
- **Notă verificator:** All claims hold verbatim, downgraded from medium to low under §6 rubric because the UnimplementedError handlers around computeTrailMetrics/isLoop and _haversineM are dead code, the cycling surface fallback ternary is minor, and _resolveUnit only swallows UnimplementedError test omissions. *(Quote check: PASS (app/lib/components/trail/page/trail_stats_row.dart:222-224,382-389); Guards: Checked unitProvider usage in app/test/ (trail_stats_row imported by 4 test files where unitProvider may not be overridden, explaining the _resolveUnit workaround; any non-UnimplementedError is rethrown). Still, on UnimplementedError around computeTrailMetrics/isLoop is completely dead.)*
- **Citat verbatim:**
```text
// app/lib/components/trail/page/trail_stats_row.dart:222-224, 382-389
surface: isCycling
    ? RouteSurfaceKind.singletrack
    : RouteSurfaceKind.singletrack,
...
String _resolveUnit(WidgetRef ref) {
  try {
    return ref.watch(unitProvider);
  } catch (e) {
    if (!e.toString().contains('UnimplementedError')) rethrow;
    return 'metric';
  }
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read app/lib/components/trail/page/trail_stats_row.dart:188-233, 345-390, app/lib/util/trail/trail_shape.dart:21-26, app/lib/util/gpx/conversion.dart:392-452`
```text
Neither computeTrailMetrics nor isLoop throws UnimplementedError; lines 192-194 and 350-360 (which re-implements _haversineM) are dead exception handlers. Line 223-224 has identical branches.
```
  - Verificare Faza 2: `Read trail_stats_row.dart:188-233,345-390, trail_shape.dart:21-26, conversion.dart:392-452: neither computeTrailMetrics nor isLoop throws UnimplementedError; lines 192-194 and 350-380 (including _haversineM) are dead; lines 222-224 have identical ternary branches; lines 382-389 match 'UnimplementedError' via toString().`

#### TRAIL-25 — `CONFIRMED` (20-verify-16.md), severitate `low`
- **Locație:** `app/lib/components/trail/like_button.dart:10-129`
- **Notă verificator:** LikeButton has no production callers and is only exercised by two widget test files. *(Quote check: PASS (app/lib/components/trail/like_button.dart:10-13); Guards: Searched entire app/ tree including tests and generated files; zero production callers exist.)*
- **Citat verbatim:**
```text
// app/lib/components/trail/like_button.dart:10-13
class LikeButton extends ConsumerWidget {
  const LikeButton({super.key, required this.trail});

  final Trail trail;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'LikeButton' -- app/lib`
```text
app/lib/components/trail/like_button.dart:10:class LikeButton extends ConsumerWidget {
app/lib/components/trail/like_button.dart:11:  const LikeButton({super.key, required this.trail});
```
  - Verificare Faza 2: `git grep -n --untracked -w 'LikeButton' -- app/ -> only app/lib/components/trail/like_button.dart:10-11, app/test/components/guest_account_gates_test.dart:103,139,188, and app/test/components/trail/like_button_gate_test.dart:72,112,167,187,224,236.`

#### TRAIL-26 — `CONFIRMED` (20-verify-16.md), severitate `low`
- **Locație:** `app/lib/util/gpx/watch_gpx_exporter.dart:145-297`, `app/lib/util/gpx/watch_gpx_exporter.dart:317-323`, `app/lib/components/trail/trail_panel.dart:591`
- **Notă verificator:** Course-point export (buildRouteCoursePoints / includeRouteCoursePoints) is flag-dead in production and only exercised by watch_gpx_exporter_course_points_test.dart (kept at 0 removable lines as test-covered pending product decision to wire or drop J4-3). *(Quote check: PASS (app/lib/util/gpx/watch_gpx_exporter.dart:292-298,317-323, app/lib/components/trail/trail_panel.dart:591); Guards: Checked all WatchGpxExporter callers across app/lib and app/test.)*
- **Citat verbatim:**
```text
// app/lib/util/gpx/watch_gpx_exporter.dart:292-298, 317-323
static String buildWatchGpxXml({
  required Trail trail,
  Gpx? gpxOverride,
  int maxTrackPoints = defaultMaxWatchPoints,
  bool includeRouteCoursePoints = false,
  String localeCode = 'en',
}) {
...
  final coursePoints = includeRouteCoursePoints
      ? buildRouteCoursePoints(
...
// app/lib/components/trail/trail_panel.dart:591
WatchGpxExporter.exportAndShare(trail: trail);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'includeRouteCoursePoints\|buildRouteCoursePoints' -- app/`
```text
Only referenced in watch_gpx_exporter.dart (default false) and watch_gpx_exporter_course_points_test.dart; trail_panel.dart:591 omits includeRouteCoursePoints.
```
  - Verificare Faza 2: `git grep -n --untracked -w 'includeRouteCoursePoints\|buildRouteCoursePoints' -- app/ and git grep -n --untracked 'WatchGpxExporter\|buildWatchGpxXml\|exportAndShare' -- app/ -> sole production caller is trail_panel.dart:591 (WatchGpxExporter.exportAndShare(trail: trail)), leaving includeRouteCoursePoints at default false; only watch_gpx_exporter_course_points_test.dart passes true.`

#### TRAIL-27 — `CONFIRMED` (20-verify-16.md), severitate `low`
- **Locație:** `app/lib/services/trail_nearby_places_service.dart:52-120`, `app/lib/services/trail_nearby_places_service.dart:151-158`, `app/lib/services/trail_nearby_places_service.dart:302-305`, `app/lib/services/trail_nearby_places_service.dart:742-777`
- **Notă verificator:** TrailNearbyPlaces.springs, transitStops, TrailWaterPoint, and TrailTransitStop are never queried by buildOverpassQuery or read in production, only tested in planner_poi_service_test.dart. *(Quote check: PASS (app/lib/services/trail_nearby_places_service.dart:302-305); Guards: Confirmed buildOverpassQuery (lines 302-305) only queries huts and parking, while _parseOverpassResponse (742-777) and cache persistence (849-897) parse/store springs and transitStops that no production caller reads (planner uses fetchPlannerBbox -> TrailPlannerOverpassPlace).)*
- **Citat verbatim:**
```text
// app/lib/services/trail_nearby_places_service.dart:302-305
return '[out:json][timeout:15];('
    'nwr["tourism"~"^(alpine_hut|wilderness_hut)\$"](around:${_kCabinSearchRadiusM.toInt()},$polylineCoords);'
    'nwr["amenity"="parking"](around:${_kParkingSearchRadiusM.toInt()},$thCoord);'
    ');out center tags;';
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'springs\|transitStops' -- app/lib/ | grep -v 'trail_nearby_places_service.dart'`
```text
Only comment/ARB matches in route_alerts_banner.dart:48 and app_en.arb:4595; zero code references outside trail_nearby_places_service.dart and planner_poi_service_test.dart.
```
  - Verificare Faza 2: `git grep -n --untracked -w 'springs\|transitStops\|TrailWaterPoint\|TrailTransitStop' -- app/ -> only trail_nearby_places_service.dart, planner_poi_service_test.dart, and unrelated comment/ARB descriptions (route_alerts_banner.dart:48, app_en.arb:4595).`

#### TRAIL-28 — `CONFIRMED` (20-verify-16.md), severitate `low`
- **Locație:** `app/lib/util/tour/post_tour_highlight_scanner.dart:80-82`, `app/lib/util/tour/photo_window.dart:222-273`
- **Notă verificator:** PostTourHighlightScanner.prepareUploadBytes has zero callers anywhere (3 removable lines), while selectPhotosInTourWindow and isPhotoBytesInTourWindow are test-only. *(Quote check: PASS (app/lib/util/tour/post_tour_highlight_scanner.dart:81-82, app/lib/util/tour/photo_window.dart:244-252); Guards: Checked entire app/ directory including tests; prepareUploadBytes is completely dead, and the two photo_window wrappers are test-only.)*
- **Citat verbatim:**
```text
// app/lib/util/tour/post_tour_highlight_scanner.dart:81-82
static Future<Uint8List> prepareUploadBytes(Uint8List rawBytes) =>
    stripTourPhotoBytes(rawBytes);

// app/lib/util/tour/photo_window.dart:244-252
Future<List<T>> selectPhotosInTourWindow<T>({
  required List<T> candidates,
  required Future<Uint8List> Function(T item) readBytes,
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'prepareUploadBytes' -- app/ && echo '---' && git grep -n --untracked -w 'selectPhotosInTourWindow\|isPhotoBytesInTourWindow' -- app/`
```text
prepareUploadBytes appears only at its declaration in post_tour_highlight_scanner.dart:81; selectPhotosInTourWindow/isPhotoBytesInTourWindow appear only in photo_window.dart and photo_window_test.dart.
```
  - Verificare Faza 2: `git grep -n --untracked -w 'prepareUploadBytes\|selectPhotosInTourWindow\|isPhotoBytesInTourWindow' -- app/ -> prepareUploadBytes appears only at post_tour_highlight_scanner.dart:81 (zero callers anywhere); selectPhotosInTourWindow and isPhotoBytesInTourWindow appear only in photo_window.dart and photo_window_test.dart.`

#### TRAIL-29 — `CONFIRMED` (20-verify-16.md), severitate `low`
- **Locație:** `app/lib/components/trail/page/trail_time_card.dart:38-80`, `app/lib/util/trail/trail_time_check.dart:46-63`, `app/lib/services/trail_live_service.dart:1456-1481`, `app/lib/services/trail_live_service.dart:1507-1530`
- **Notă verificator:** Small localized duplications and redundant EtaCalculator work in non-hot UI/SSE close paths. *(Quote check: PASS (app/lib/components/trail/page/trail_time_card.dart:38-44, app/lib/util/trail/trail_time_check.dart:46-52, app/lib/services/trail_live_service.dart:1457-1476,1508-1526); Guards: Confirmed _normalizeForEta and _normalizeTrackGpx are identical 18-line GPX rte->trk normalizers, EtaCalculator.fromGpx runs twice when paceLevel != moderate && displayDurationSec == null && timeCheckFn == null, and TrailLiveService.connectStream repeats the 23-line SSE parse/resync/SOS/yield block on stream close.)*
- **Citat verbatim:**
```text
// app/lib/components/trail/page/trail_time_card.dart:38-44 & trail_time_check.dart:46-52
static Gpx _normalizeForEta(Gpx gpx) {
  final hasTrackPts = gpx.trks
      .expand((t) => t.trksegs)
      .expand((s) => s.trkpts)
      .any(hasUsablePosition);
  if (hasTrackPts) return gpx;

// app/lib/services/trail_live_service.dart:1457-1476 & 1508-1526
final parsed = TrailLiveSseEvent.tryParse(
  eventName: currentEvent,
  eventId: currentEventId,
  data: dataLines.join('\n'),
);
if (parsed != null) {
  if (parsed.type == TrailLiveSseEvent.resyncRequired) {
    _lastHeartbeatSummary = null;
  }
  if (parsed.sos != null) { ... }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read trail_time_card.dart:38-88, trail_time_check.dart:46-63,118-161, trail_live_service.dart:1455-1531`
```text
_normalizeForEta and _normalizeTrackGpx are identical; when paceLevel != moderate and displayDurationSec == null, TrailTimeCard.safeEvaluate runs EtaCalculator.fromGpx once before computeTrailTimeCheck runs it a second time; connectStream repeats the same SSE parse/notify/yield block on stream close.
```
  - Verificare Faza 2: `Read trail_time_card.dart:38-88, trail_time_check.dart:46-63,118-161, trail_live_service.dart:1455-1531.`

#### TRAIL-30 — `CONFIRMED` (20-verify-16.md), severitate `low`
- **Locație:** `app/lib/util/exif.dart:30-48`, `app/lib/util/tour/photo_window.dart:72-88`, `app/lib/components/trail/route_weather_strip.dart:272-284,301-311`, `app/lib/components/trail/trail_environment_section.dart:126-138,158-166`, `app/lib/components/trail/active_hikers_badge.dart:41-51`
- **Notă verificator:** Duplicate EXIF DMS conversion (lacking zero-denominator/finite guards in exif.dart), _weatherIcon, and _resolveL10n helpers across trail/tour utilities and widgets. *(Quote check: PASS (app/lib/util/exif.dart:39-43, app/lib/util/tour/photo_window.dart:79-87); Guards: Confirmed exif.dart:15-48 calls _dmsToDecimal without denominator == 0 or isFinite checks (unlike photo_window.dart:80-87); _weatherIcon is duplicated across 2 trail widgets and _resolveL10n across 3.)*
- **Citat verbatim:**
```text
// app/lib/util/exif.dart:39-43 (no denominator == 0 or isFinite guard)
if (degrees is! Ratio || minutes is! Ratio || seconds is! Ratio) return null;

var dd =
    degrees.toDouble() + minutes.toDouble() / 60 + seconds.toDouble() / 3600;

// app/lib/util/tour/photo_window.dart:79-87
if (d is! Ratio || m is! Ratio || s is! Ratio) return null;
if (d.denominator == 0 || m.denominator == 0 || s.denominator == 0) {
  return null;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read exif.dart:30-48, photo_window.dart:72-88, route_weather_strip.dart:272-311, trail_environment_section.dart:126-166, active_hikers_badge.dart:41-51`
```text
exif.dart omits the denominator==0 / isFinite check present in photo_window.dart and exif_photo_verifier.dart; _weatherIcon and _resolveL10n are copy-pasted across 3 trail widgets.
```
  - Verificare Faza 2: `Read exif.dart:1-48, photo_window.dart:72-88, route_weather_strip.dart:272-284,301-311, trail_environment_section.dart:126-138,158-166, active_hikers_badge.dart:41-51.`

#### TRAIL-31 — `CONFIRMED` (20-verify-16.md), severitate `low`
- **Locație:** `app/lib/routes/trail_create_screen.dart:768-771`, `app/lib/components/trail/route_weather_strip.dart:578-601`, `app/lib/components/trail/trail_salvamont_card.dart:72-89`, `app/lib/components/trail/page/trail_seasonality_card.dart:19-47,102-103`
- **Notă verificator:** All four minor UI/data edge cases are directly observable in the cited files. *(Quote check: PASS (app/lib/routes/trail_create_screen.dart:768-771, app/lib/components/trail/route_weather_strip.dart:578,600); Guards: Confirmed trail_create_screen.dart:771 resets _saving via finally (819-821) but returns silently with no error/gate toast when authorId == null in updateLocal fallback; route_weather_strip ignores unitProvider; trail_salvamont_card:72-89 ignores gpx.rtes so route-only GPXs have < 2 pts and show unknown GSM signal; trail_seasonality_card:19-47,102-103 hardcodes RO/EN month initials.)*
- **Citat verbatim:**
```text
// app/lib/routes/trail_create_screen.dart:768-771
if (outcome == LocalUpdateOutcome.alreadySynced ||
    outcome == LocalUpdateOutcome.missing ||
    outcome == LocalUpdateOutcome.alreadyUploaded) {
  if (authorId == null) return;

// app/lib/components/trail/route_weather_strip.dart:578, 600
'${checkpoint.temperatureC!.round()}°C',
...
'${(checkpoint.windKmh ?? 0).round()} km/h',
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `Read trail_create_screen.dart:760-775, route_weather_strip.dart:570-605, trail_salvamont_card.dart:72-89, trail_seasonality_card.dart:19-47,101-104`
```text
TrailCreateScreen returns silently with no toast when authorId==null in updateLocal fallback; RouteWeatherStrip hardcodes °C and km/h ignoring unitProvider; TrailSalvamontCard._extractPoints only reads gpx.trks; TrailSeasonalityCard hardcodes _roMonthInitials/_enMonthInitials despite using DateFormat.MMM(localeStr) in formatBestMonths.
```
  - Verificare Faza 2: `Read trail_create_screen.dart:755-821, route_weather_strip.dart:570-610, trail_salvamont_card.dart:65-110, trail_seasonality_card.dart:15-115; git grep -n --untracked 'unitProvider' -- app/lib/components/trail/route_weather_strip.dart returned no matches.`

#### WEB-17 — `CONFIRMED` (20-verify-18.md), severitate `low`
- **Locație:** `web/src/lib/components/navigation/live_elevation_sheet.svelte:201-217`, `web/src/lib/components/navigation/live_elevation_sheet.svelte:243-263`, `web/src/lib/components/navigation/live_elevation_sheet.svelte:709-723`
- **Notă verificator:** Three identical ~15-line O(N) nearest-track-point scans (report, group member, and Salvamont point) are duplicated inside live_elevation_sheet.svelte and can share one local helper. Severity stays low as small intra-file duplication. *(Quote check: PASS (web/src/lib/components/navigation/live_elevation_sheet.svelte:204-213, 250-259, 712-721); Guards: Checked all three blocks in live_elevation_sheet.svelte:190-265 and 706-724; all three scan pts with identical equirectangular dx/dy and 300 m threshold)*
- **Citat verbatim:**
```text
const cosLat = Math.cos((report.lat * Math.PI) / 180);
for (let i = 0; i < pts.length; i++) {
    const dy = (pts[i].lat - report.lat) * 111132;
    const dx = (pts[i].lon - report.lon) * 111132 * cosLat;
    const d2 = dx * dx + dy * dy;
    if (d2 < bestDistSq) {
        bestDistSq = d2;
        bestIdx = i;
    }
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked '111132' -- web/src/lib/components/navigation/live_elevation_sheet.svelte`
```text
web/src/lib/components/navigation/live_elevation_sheet.svelte:206:                const dy = (pts[i].lat - report.lat) * 111132;
web/src/lib/components/navigation/live_elevation_sheet.svelte:207:                const dx = (pts[i].lon - report.lon) * 111132 * cosLat;
web/src/lib/components/navigation/live_elevation_sheet.svelte:252:                const dy = (pts[i].lat - member.lat) * 111132;
web/src/lib/components/navigation/live_elevation_sheet.svelte:253:                const dx = (pts[i].lon
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked '111132' -- web/src/lib/components/navigation/live_elevation_sheet.svelte -> matched lines 206, 207, 252, 253, 714, 715`

#### WEB-18 — `CONFIRMED` (20-verify-18.md), severitate `low`
- **Locație:** `web/src/routes/api/v1/valhalla/route/+server.ts:38-43`, `web/src/routes/api/v1/valhalla/height/+server.ts:39-44`, `web/src/routes/api/v1/valhalla/trace-route/+server.ts:80-84`, `web/src/routes/api/v1/valhalla/trace-attributes/+server.ts:75-79`
- **Notă verificator:** All four Valhalla endpoints duplicate getValhallaUrl(), the 400 guard, event.fetch, and 502 error handling, with inconsistent ordering of the !valhallaUrl check relative to URL concatenation and body parsing. Low severity because runtime 400 behavior is already guarded and tested. *(Quote check: PASS (web/src/routes/api/v1/valhalla/height/+server.ts:39-44; route/+server.ts:38-43; trace-route/+server.ts:80-84; trace-attributes/+server.ts:75-79); Guards: Checked web/src/lib/server/valhalla.ts:1-9 and valhalla_url.test.ts:19-34; !valhallaUrl is checked before event.fetch in all four routes (tests pass 400), though height, route, and trace-route concatenate valhallaUrl + path (and height/route await event.request.json()) before checking !valhallaUrl)*
- **Citat verbatim:**
```text
// height/+server.ts:39-44 (and route/+server.ts:38-43, trace-route/+server.ts:80-84)
const valhallaUrl = getValhallaUrl();
const heightUrl = valhallaUrl + '/height';
const data = await event.request.json()
if (!valhallaUrl) {
    return json({ message: "VALHALLA_URL not set" }, { status: 400 })
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'VALHALLA_URL not set' -- web/src/routes/api/v1/valhalla`
```text
web/src/routes/api/v1/valhalla/height/+server.ts:43:        return json({ message: "VALHALLA_URL not set" }, { status: 400 })
web/src/routes/api/v1/valhalla/route/+server.ts:42:        return json({ message: "VALHALLA_URL not set" }, { status: 400 })
web/src/routes/api/v1/valhalla/trace-attributes/+server.ts:77:      return json({ message: 'VALHALLA_URL not set' }, { status: 400 });
web/src/routes/api/v1/valhalla/trace-route/+server.ts:83:      return json({ message: "VALHALLA_URL not set" }, { 
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked 'VALHALLA_URL not set' -- web/src/routes/api/v1/valhalla -> matched height/+server.ts:43, route/+server.ts:42, trace-route/+server.ts:83, trace-attributes/+server.ts:77, plus trace_attributes.test.ts and valhalla_url.test.ts`

#### WEB-19 — `CONFIRMED` (20-verify-18.md), severitate `low`
- **Locație:** `web/src/lib/navigation/hybrid_rejoin_router.ts:98-106`, `web/src/lib/navigation/hybrid_rejoin_router.ts:205-213`
- **Notă verificator:** extractOuterRing and extractOuterRingForLine in hybrid_rejoin_router.ts are exact 9-line duplicates differing only in minimum length (3 vs 2) and can be collapsed into one helper. *(Quote check: PASS (web/src/lib/navigation/hybrid_rejoin_router.ts:98-106, 205-213); Guards: Checked callers at lines 145, 149, 162 in hybrid_rejoin_router.ts; the two 9-line functions are identical except minimum coordinate count (3 vs 2))*
- **Citat verbatim:**
```text
function extractOuterRing(rawRing: unknown): [number, number][] | null {
    if (!Array.isArray(rawRing) || rawRing.length < 3) return null;
    const out: [number, number][] = [];
    for (const pt of rawRing) {
        const pair = toCoordPair(pt);
        if (pair) out.push(pair);
    }
    return out.length >= 3 ? out : null;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'extractOuterRing' -- web/src/lib/navigation/hybrid_rejoin_router.ts`
```text
web/src/lib/navigation/hybrid_rejoin_router.ts:98:function extractOuterRing(rawRing: unknown): [number, number][] | null {
web/src/lib/navigation/hybrid_rejoin_router.ts:145:					pushRingIfInBbox(extractOuterRing(geom.coordinates[0]));
web/src/lib/navigation/hybrid_rejoin_router.ts:149:							pushRingIfInBbox(extractOuterRing(poly[0]));
web/src/lib/navigation/hybrid_rejoin_router.ts:162:		const coords = extractOuterRingForLine(rawLine);
web/src/lib/navigation/hybrid_rejoin_router.ts:205:function
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked 'extractOuterRing' -- web/src/lib/navigation/hybrid_rejoin_router.ts -> matched lines 98, 145, 149, 162, 205`

#### WEB-20 — `CONFIRMED` (20-verify-18.md), severitate `low`
- **Locație:** `web/src/lib/util/maplibre_util.ts:108-126`, `web/src/lib/util/maplibre_util.ts:157-164`
- **Notă verificator:** All three popup button builders (deleteButton, loopButton, createWaypointButton) append the same <i> element twice (the third even retains the copy-pasted variable name deleteButtonIcon). *(Quote check: PASS (web/src/lib/util/maplibre_util.ts:108-114, 119-125, 157-163); Guards: Checked lines 106-165 of maplibre_util.ts; DOM appendChild moves the existing node so no duplicate element renders, making the first appendChild in each of the three builders dead copy-paste)*
- **Citat verbatim:**
```text
const deleteButtonIcon = document.createElement("i")
deleteButtonIcon.classList.add("fa", "fa-trash", "mr-2")
deleteButton.appendChild(deleteButtonIcon)
const deleteButtonText = document.createElement("span")
deleteButtonText.textContent = get(_)("delete")
deleteButton.appendChild(deleteButtonIcon)
deleteButton.appendChild(deleteButtonText)
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'appendChild(' -- web/src/lib/util/maplibre_util.ts`
```text
Lines 110 & 113, 121 & 124, 159 & 162 each append the same <i> node twice.
```
  - Verificare Faza 2: `git grep -n --untracked 'appendChild(' -- web/src/lib/util/maplibre_util.ts -> matched duplicate icon appends at lines 110 & 113, 121 & 124, and 159 & 162`

#### WEB-21 — `PARTLY` (20-verify-18.md), severitate `low`
- **Locație:** `web/src/lib/components/navigation/sos_modal_and_banner.svelte:89-94`, `web/src/lib/live/live_client.ts:256-268`, `web/src/lib/live/report_markers.ts:428-434`, `web/src/lib/util/format_util.ts:52-81`
- **Parte exclusă la verificare:** The formatCompactDistance sub-claim (report_markers.ts:428-434 vs format_util.ts:52-81): format_util.ts imports SvelteKit $app/state (which is absent in pure-TS Vitest unit tests like report_markers.test.ts), lacks Math.abs() required for negative behind-deltas at report_markers.ts:475, and formats distances <10 km to 2 decimal places instead of 1.
- **Notă verificator:** SHORT_REASON_RO in sos_modal_and_banner.svelte:89-94 genuinely duplicates SOS_REASON_META (already imported on line 3) and can be folded into a shortLabelRo property on SOS_REASON_META. However, formatCompactDistance in report_markers.ts has different semantics (Math.abs, 1-decimal km) and must stay decoupled from SvelteKit's $app/state. *(Quote check: PASS (web/src/lib/components/navigation/sos_modal_and_banner.svelte:89-94; web/src/lib/live/report_markers.ts:428-434); Guards: Checked sos_modal_and_banner.svelte:2-6 (already imports SOS_REASON_META from live_client.ts), live_client.ts:256-268, format_util.ts:1, 52-81, and report_markers.test.ts:1-30)*
- **Citat verbatim:**
```text
// sos_modal_and_banner.svelte:89-94 (alongside imported SOS_REASON_META)
const SHORT_REASON_RO: Record<SosReason, string> = {
    lost: "Rătăcit",
    injury: "Accidentare",
    exhaustion: "Epuizat",
    other: "Altul",
};
// report_markers.ts:428-434 (alongside formatDistance(..., { compact: true }))
function formatCompactDistance(meters: number): string {
    const absM = Math.abs(Math.round(meters));
    if (absM >= 1000) {
        return `${(absM / 1000).toFixed(1)} km`;
    }
    return `${absM} m`;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'SHORT_REASON_RO\|formatCompactDistance' -- web/src`
```text
web/src/lib/components/navigation/sos_modal_and_banner.svelte:89:    const SHORT_REASON_RO: Record<SosReason, string> = {
web/src/lib/live/report_markers.ts:428:function formatCompactDistance(meters: number): string {
```
  - Verificare Faza 2: `git grep -n --untracked -E 'SHORT_REASON_RO|formatCompactDistance' -- web/src -> matched sos_modal_and_banner.svelte:89, 418, 444 and report_markers.ts:428, 469, 470, 475, 476, 489`

#### WEB-22 — `CONFIRMED` (20-verify-18.md), severitate `low`
- **Locație:** `web/src/lib/components/profile/activity_card.svelte:1-135`, `web/src/lib/components/create_menu.svelte:1-105`, `web/src/lib/components/base/drawer.svelte:1-53`, `web/src/lib/components/empty_states/empty_state_waypoint.svelte:1-23`, `web/src/lib/components/base/file_input.svelte:1-35`, `web/src/lib/components/logo/logo_text_light.svelte:1-100`
- **Notă verificator:** All six Svelte components have zero imports or references in production code or tests and are completely dead. *(Quote check: PASS (web/src/lib/components/profile/activity_card.svelte:32; web/src/lib/components/base/file_input.svelte:2-4); Guards: Checked all 6 files directly (135 + 105 + 53 + 23 + 35 + 100 = 451 lines) and grepped both filenames and component stems across the repo)*
- **Citat verbatim:**
```text
// activity_card.svelte:32 (also has broken class `ounded-xl`)
<div class="activity-card p-6 ounded-xl border border-input-border">
// file_input.svelte:2-4 (still imports svelte/legacy createBubbler)
import { createBubbler } from 'svelte/legacy';
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `for sym in activity_card.svelte create_menu.svelte drawer.svelte empty_state_waypoint.svelte file_input.svelte logo_text_light.svelte; do echo "=== $sym ==="; git grep -n --untracked "$sym" -- web/; done`
```text
=== activity_card.svelte ===
=== create_menu.svelte ===
=== drawer.svelte ===
=== empty_state_waypoint.svelte ===
=== file_input.svelte ===
=== logo_text_light.svelte ===
```
  - Verificare Faza 2: `git grep -n --untracked '<sym>' -- . for all 6 filenames -> zero references anywhere in web/, app/, scripts/, or .github/ (only mentioned in prior audit/plan markdown)`

#### WEB-23 — `CONFIRMED` (20-verify-18.md), severitate `low`
- **Locație:** `web/src/lib/components/footer.svelte:1-45`, `web/src/lib/components/notification/notification_dropdown.svelte:1-200`
- **Notă verificator:** footer.svelte (41 lines) and notification_dropdown.svelte (166 lines) have zero production callers and are only imported by tests/fixtures. Kept verified_removable_lines at 0 per the test-only rule until fixture migration/retirement is confirmed. *(Quote check: PASS (web/src/lib/i18n/account_i18n.test.ts:96; web/tests/playwright/components/dropdown-escape.spec.ts:8); Guards: Checked web/src/routes/+layout.svelte:1-100 and grepped web/src/routes/ and web/src/lib/components/; neither component is imported in any production route or component (footer.svelte even contains placeholder mailto:[CONTACT_EMAIL]))*
- **Citat verbatim:**
```text
// account_i18n.test.ts:96
"lib/components/footer.svelte",
// dropdown-escape.spec.ts:8
import Notifications from '#lib/components/notification/notification_dropdown.svelte';
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `for sym in footer.svelte notification_dropdown.svelte; do echo "=== $sym ==="; git grep -n --untracked "$sym" -- web/; done`
```text
=== footer.svelte ===
web/src/lib/i18n/account_i18n.test.ts:96:        "lib/components/footer.svelte",
web/tests/playwright/components/map-page-fixture.ts:62:                    import Footer from ${JSON.stringify(resolve(root, 'src/lib/components/footer.svelte'))};
=== notification_dropdown.svelte ===
web/tests/playwright/components/dropdown-escape.spec.ts:8:    import Notifications from '#lib/components/notification/notification_dropdown.svelte';
```
  - Verificare Faza 2: `git grep -n --untracked '<sym>' -- . -> footer.svelte matched only account_i18n.test.ts:96 and map-page-fixture.ts:62; notification_dropdown.svelte matched only dropdown-escape.spec.ts:8`

#### WEB-24 — `CONFIRMED` (20-verify-18.md), severitate `low`
- **Locație:** `web/src/lib/stores/trail_store.ts:193`, `web/src/lib/stores/list_store.ts:15`, `web/src/lib/stores/follow_store.ts:60-70`, `web/src/lib/stores/plugin_instance_store.ts:133-148`, `web/src/lib/stores/settings_store.ts:5-12`, `web/src/lib/stores/settings_store.ts:32-41`, `web/src/lib/stores/settings_store.ts:55-63`, `web/src/lib/stores/trail_like_store.ts:5-28`, `web/src/lib/stores/trail_link_share_store.ts:45-55`, `web/src/lib/models/tag.ts:13-22`
- **Notă verificator:** All 9 exported store symbols (editTrail, listTrail, follows_update, plugin_oauth_revoke, settings_show, settings_create, settings_delete, trail_like_index, trail_link_share_update) and the TrailTag class have zero callers anywhere in web/. *(Quote check: PASS (web/src/lib/stores/trail_store.ts:193; web/src/lib/stores/list_store.ts:15; web/src/lib/models/tag.ts:13-22); Guards: Opened all 8 files (trail_store.ts, list_store.ts, follow_store.ts, plugin_instance_store.ts, settings_store.ts, trail_like_store.ts, trail_link_share_store.ts, tag.ts) and verified zero callers across web/)*
- **Citat verbatim:**
```text
// trail_store.ts:193 & list_store.ts:15
export const editTrail: Writable<Trail> = writable(new Trail(""));
export const listTrail: Writable<Trail | null> = writable(null);
// tag.ts:13-22
export class TrailTag {
    id?: string;
    tag: Tag;
    trail: Trail;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `for sym in editTrail listTrail follows_update plugin_oauth_revoke settings_show settings_create settings_delete trail_like_index trail_link_share_update TrailTag; do echo "=== $sym ==="; git grep -n --untracked -w "$sym" -- web/src; done`
```text
Only the defining line in each file matched (0 external callers and 0 test callers across web/src).
```
  - Verificare Faza 2: `git grep -n --untracked -w '<sym>' -- web/ for all 10 symbols -> only the single defining line matched in each file (0 callers in web/src or web/tests)`

#### XDEAD-02 — `CONFIRMED` (20-verify-18.md), severitate `low`
- **Locație:** `app/lib/services/massif_offline_pack_service.dart:222-237`, `app/lib/services/massif_offline_pack_service.dart:595-643`, `app/lib/services/massif_offline_pack_service.dart:647-768`
- **Notă verificator:** The massif delta-sync API (MassifDeltaPlan, computeMassifDeltaPlan, syncMassifDelta) is only exercised by unit tests and never wired to production UI, while MassifDeltaPlan.hasChanges (1 line) has zero callers anywhere. Downgraded from medium to low because it causes no runtime bug or desync (and only the 1 dead getter line counts toward verified_removable_lines since the rest is test-only). *(Quote check: PASS (app/lib/services/massif_offline_pack_service.dart:222-228); Guards: Checked all MassifOfflinePackService callers in app/lib/routes/settings_offline_regions_screen.dart:1414-1480 and trail_getting_there_card.dart:103-210; production UI only calls downloadMassifPack and estimateMassifPack. Not covered by §3 known decisions (DI-1/3/7/13, DJ-1..15))*
- **Citat verbatim:**
```text
class MassifDeltaPlan {
  const MassifDeltaPlan({
    required this.massifId,
    required this.changedTrailIds,
    required this.outdatedRegionPaths,
    required this.estimatedDeltaBytes,
  });
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w syncMassifDelta -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/services/massif_offline_pack_service.dart:647:  Future<MassifDeltaPlan> syncMassifDelta({
app/test/services/massif_delta_sync_test.dart:317:      'syncMassifDelta re-downloads strictly changed trails and outdated regions',
app/test/services/massif_delta_sync_test.dart:353:        final plan = await service.syncMassifDelta(
```
  - Cmd: `git grep -n --untracked -w hasChanges -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/services/massif_offline_pack_service.dart:236:  bool get hasChanges => !isEmpty;
```
  - Verificare Faza 2: `git grep -n --untracked -w syncMassifDelta / computeMassifDeltaPlan / MassifDeltaPlan / hasChanges -- app web db plugins scripts Makefile .github contracts fixtures deploy -> MassifDeltaPlan, computeMassifDeltaPlan, syncMassifDelta matched only massif_offline_pack_service.dart and app/test/services/massif_delta_sync_test.dart; hasChanges matched only massif_offline_pack_service.dart:236`

#### XDEAD-03 — `CONFIRMED` (20-verify-18.md), severitate `low`
- **Locație:** `app/lib/theme/outdoor_tokens.dart:198-210`
- **Notă verificator:** shouldSuggestSunMode (13 lines) is implemented and unit-tested in outdoor_tokens_test.dart but never called by navigation_screen.dart or any production widget. Downgraded from medium to low as a small test-only helper with no runtime failure. *(Quote check: PASS (app/lib/theme/outdoor_tokens.dart:198-210); Guards: Checked SunMode/sunMode references across app/lib/; manual Sun Mode toggle is wired in gps_diagnostics_sheet.dart and settings_appearance_screen.dart, while shouldSuggestSunMode has zero production callers. DI-10 is not in §3 known-decisions list)*
- **Citat verbatim:**
```text
bool shouldSuggestSunMode({
  required DateTime localTime,
  required bool isNavigationActive,
  required bool sunModeEnabled,
  double? ambientLux,
}) {
  if (sunModeEnabled || !isNavigationActive) return false;
  if (ambientLux != null) {
    return ambientLux >= 10000.0;
  }
  final hour = localTime.hour;
  return hour >= 10 && hour <= 16;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w shouldSuggestSunMode -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/theme/outdoor_tokens.dart:198:bool shouldSuggestSunMode({
app/test/theme/outdoor_tokens_test.dart:170:    test('DI-10 shouldSuggestSunMode suggests non-forced sun mode during daytime/bright nav', () {
app/test/theme/outdoor_tokens_test.dart:172:        shouldSuggestSunMode(
app/test/theme/outdoor_tokens_test.dart:180:        shouldSuggestSunMode(
app/test/theme/outdoor_tokens_test.dart:188:        shouldSuggestSunMode(
app/test/theme/outdoor_tokens_test.dart:197:        shouldSuggestSunM
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w shouldSuggestSunMode -- app web db plugins scripts Makefile .github contracts fixtures deploy -> matched only app/lib/theme/outdoor_tokens.dart:198 and app/test/theme/outdoor_tokens_test.dart:170-205`

#### XDEAD-04 — `CONFIRMED` (20-verify-18.md), severitate `low`
- **Locație:** `app/lib/services/ble/ble_mesh_engine.dart:25-29`
- **Notă verificator:** All four BLE GATT UUID / 16-bit ServiceData constants in ble_mesh_engine.dart have zero references anywhere in Dart (production or tests), as native plugins hardcode their own copies. *(Quote check: PASS (app/lib/services/ble/ble_mesh_engine.dart:24-29); Guards: Checked Android Kotlin (BleProximityPlugin.kt:1902-1908), iOS Swift (BleProximityPlugin.swift:14-17), and Dart (ble_mesh_protocol.dart:206); none reference the 4 Dart constants)*
- **Citat verbatim:**
```text
/// Canonical GATT UUIDs & 16-bit ServiceData alias shared across Android, iOS, and Dart.
const String kTraseeMeshServiceUuid = '7a4e0001-8c3b-4f2d-9e1a-5b6c7d8e9f00';
const String kTraseeCharSyncReadUuid = '7a4e0002-8c3b-4f2d-9e1a-5b6c7d8e9f00';
const String kTraseeCharMeshIngressUuid =
    '7a4e0003-8c3b-4f2d-9e1a-5b6c7d8e9f00';
const int kTraseeServiceDataUuid16 = 0x7A4E;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w kTraseeMeshServiceUuid -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/services/ble/ble_mesh_engine.dart:25:const String kTraseeMeshServiceUuid = '7a4e0001-8c3b-4f2d-9e1a-5b6c7d8e9f00';
```
  - Cmd: `git grep -n --untracked -w kTraseeServiceDataUuid16 -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/services/ble/ble_mesh_engine.dart:29:const int kTraseeServiceDataUuid16 = 0x7A4E;
```
  - Verificare Faza 2: `git grep -n --untracked -w on kTraseeMeshServiceUuid, kTraseeCharSyncReadUuid, kTraseeCharMeshIngressUuid, and kTraseeServiceDataUuid16 across app web db plugins scripts Makefile .github contracts fixtures deploy -> matched only ble_mesh_engine.dart:25-29; native BleProximityPlugin.kt and BleProximityPlugin.swift define their own literal UUIDs`

#### XDEAD-05 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `app/lib/services/navigation/offline_voice_coach.dart:101-106`, `app/lib/services/navigation/offline_voice_coach.dart:134-145`
- **Notă verificator:** OfflineVoiceCoach.activeLanguage has zero readers anywhere and _activeLanguage is strictly write-only in init(). Low-severity dead code. *(Quote check: PASS (app/lib/services/navigation/offline_voice_coach.dart:101-106,134-145); Guards: Checked entire OfflineVoiceCoach class (lines 88-184) and all importers (navigation_screen.dart, settings_notifications_screen.dart, voice_cue_planner_test.dart); speak() never reads _activeLanguage or activeLanguage.)*
- **Citat verbatim:**
```text
String? _activeLanguage;

bool get isInitialized => _initialized;
bool get isAvailable => _isAvailable;
bool get missingPreferredVoice => _missingPreferredVoice;
String? get activeLanguage => _activeLanguage;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w activeLanguage -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/services/navigation/offline_voice_coach.dart:106:  String? get activeLanguage => _activeLanguage;
```
  - Cmd: `git grep -n --untracked -w _activeLanguage -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/services/navigation/offline_voice_coach.dart:101:  String? _activeLanguage;
app/lib/services/navigation/offline_voice_coach.dart:106:  String? get activeLanguage => _activeLanguage;
app/lib/services/navigation/offline_voice_coach.dart:113:    _activeLanguage = null;
app/lib/services/navigation/offline_voice_coach.dart:136:        _activeLanguage = preferred;
app/lib/services/navigation/offline_voice_coach.dart:142:          _activeLanguage = 'en-US';
```
  - Verificare Faza 2: `git grep -n --untracked -w activeLanguage -- app web db plugins scripts Makefile .github contracts fixtures deploy -> only line 106; git grep -n --untracked -w _activeLanguage -> lines 101, 106, 113, 136, 142 (declaration, getter, 3 writes in init); git grep across ':!docs/' -> same.`

#### XDEAD-06 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `app/lib/util/navigation/gps_health_watchdog.dart:230-233`
- **Notă verificator:** GpsHealthWatchdog.onStepsDelta has zero callers in production or tests. Low-severity dead code. *(Quote check: PASS (app/lib/util/navigation/gps_health_watchdog.dart:230-233); Guards: Checked all GpsHealthWatchdog callers in navigation_screen.dart and gps_health_watchdog_test.dart; only onStepsTotal, onPowerStateChanged, onRawFix, onAcceptedFix, onRejectedFix, and onBatteryStatus are called. onRejectedFix already updates _explicitStepsDeltaDuringDuplicate.)*
- **Citat verbatim:**
```text
void onStepsDelta(int delta) {
  if (delta <= 0) return;
  _explicitStepsDeltaDuringDuplicate += delta;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w onStepsDelta -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/util/navigation/gps_health_watchdog.dart:230:  void onStepsDelta(int delta) {
```
  - Verificare Faza 2: `git grep -n --untracked -w onStepsDelta -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> only app/lib/util/navigation/gps_health_watchdog.dart:230.`

#### XDEAD-07 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `app/lib/routes/navigation_screen.dart:455-457`
- **Notă verificator:** The gpsHealthNotifier getter on _NavigationScreenState has zero callers anywhere. Low-severity dead code. *(Quote check: PASS (app/lib/routes/navigation_screen.dart:455-457); Guards: Checked _NavigationScreenState and ActiveNavigationSessionHandle interface (active_navigation_host.dart); gpsHealthNotifier is on private _NavigationScreenState, not part of ActiveNavigationSessionHandle, and all internal listeners/builders (lines 984, 1504, 4388, 5217) read _gpsWatchdog.snapshotNotifier directly.)*
- **Citat verbatim:**
```text
late final GpsHealthWatchdog _gpsWatchdog;
ValueNotifier<GpsHealthSnapshot> get gpsHealthNotifier =>
    _gpsWatchdog.snapshotNotifier;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w gpsHealthNotifier -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/routes/navigation_screen.dart:456:  ValueNotifier<GpsHealthSnapshot> get gpsHealthNotifier =>
```
  - Verificare Faza 2: `git grep -n --untracked -w gpsHealthNotifier -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> only app/lib/routes/navigation_screen.dart:456.`

#### XDEAD-08 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `db/hooks/trail_reviews.go:19-20`, `db/main.go:229`
- **Notă verificator:** ClientIDCreateGuardCollections is only referenced by a unit test while db/main.go duplicates the collection slice inline. Low-severity test-only drift risk; not directly dead-deletable without updating the test or wiring it in main.go. *(Quote check: PASS (db/hooks/trail_reviews.go:19-20, db/main.go:229); Guards: Checked db/main.go:229 which hardcodes ("trails", "waypoints", "summit_logs", "comments") instead of referencing hooks.ClientIDCreateGuardCollections..., and all callers of ClientIDCreateGuard across db/.)*
- **Citat verbatim:**
```text
// ClientIDCreateGuardCollections lists the collections protected by ClientIDCreateGuard.
var ClientIDCreateGuardCollections = []string{"trails", "waypoints", "summit_logs", "comments"}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w ClientIDCreateGuardCollections -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
db/hooks/trail_reviews.go:19:// ClientIDCreateGuardCollections lists the collections protected by ClientIDCreateGuard.
db/hooks/trail_reviews.go:20:var ClientIDCreateGuardCollections = []string{"trails", "waypoints", "summit_logs", "comments"}
db/hooks/trail_reviews_test.go:391:	if !slices.Contains(ClientIDCreateGuardCollections, "comments") {
db/hooks/trail_reviews_test.go:392:		t.Fatalf("ClientIDCreateGuardCollections missing comments: %v", ClientIDCreateGuardCollections)
```
  - Verificare Faza 2: `git grep -n --untracked -w ClientIDCreateGuardCollections -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> definition at db/hooks/trail_reviews.go:19-20 and test assertion at db/hooks/trail_reviews_test.go:391-392.`

#### XDEAD-09 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `db/services/live/memory_store.go:1057-1070`, `db/services/live/memory_store.go:420-429`
- **Notă verificator:** ActiveRespondersMap (14 lines) is completely dead with zero callers, while PresenceCount is test-only across 4 test files. Low-severity L1 finding; only ActiveRespondersMap is dead-removable. *(Quote check: PASS (db/services/live/memory_store.go:1057-1070,420-429); Guards: Checked LiveMemoryStore methods and callers across db/; LiveMemoryStore is a concrete struct (no interface requires ActiveRespondersMap) and QueryActiveSos builds responder maps inline. PresenceCount has no production callers, only test callers.)*
- **Citat verbatim:**
```text
// ActiveRespondersMap returns the active 'coming' responder deviceHashes within 30m for sosID.
func (s *LiveMemoryStore) ActiveRespondersMap(sosID string, now time.Time) map[string]bool {
	cutoff := now.Add(-PresenceRetentionWindow)
	s.sosMu.RLock()
	defer s.sosMu.RUnlock()
	rmap := s.responders[sosID]
	out := make(map[string]bool, len(rmap))
	for dh, r := range rmap {
		if r.Status == "coming" && !r.LastSeen.Before(cutoff) {
			out[dh] = true
		}
	}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w ActiveRespondersMap -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
db/services/live/memory_store.go:1057:// ActiveRespondersMap returns the active 'coming' responder deviceHashes within 30m for sosID.
db/services/live/memory_store.go:1058:func (s *LiveMemoryStore) ActiveRespondersMap(sosID string, now time.Time) map[string]bool {
```
  - Cmd: `git grep -n --untracked -w PresenceCount -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
db/routes/trail_live_sos_tombstone_test.go:256:	presenceBefore := h.memoryStore().PresenceCount()
db/routes/trail_live_sos_tombstone_test.go:277:	if h.memoryStore().PresenceCount() != presenceBefore {
db/routes/trail_live_test.go:295:	if gotRam := handler.memoryStore().PresenceCount(); gotRam != 1 {
db/services/live/memory_store.go:420:// PresenceCount returns the total number of retained presence entries across all 32 shards.
db/services/live/memory_store.go:421:func (s *LiveMemoryStore) Presen
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w ActiveRespondersMap -> only db/services/live/memory_store.go:1057-1058; git grep -n --untracked -w PresenceCount -> db/services/live/memory_store.go:420-421 plus 4 test files (trail_live_sos_tombstone_test.go, trail_live_test.go, memory_store_test.go, sqlite_tuning_test.go).`

#### XDEAD-10 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `web/src/lib/stores/trail_store.ts:191-193`
- **Notă verificator:** Exported writable store editTrail in trail_store.ts has zero imports or references in production or tests. Low-severity dead code. *(Quote check: PASS (web/src/lib/stores/trail_store.ts:191-193); Guards: Checked all files importing trail_store in web/ to rule out namespace or dynamic imports; all use named imports and none reference editTrail.)*
- **Citat verbatim:**
```text
export const trail: Writable<Trail> = writable(new Trail(""));

export const editTrail: Writable<Trail> = writable(new Trail(""));
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w editTrail -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
web/src/lib/stores/trail_store.ts:193:export const editTrail: Writable<Trail> = writable(new Trail(""));
```
  - Verificare Faza 2: `git grep -n --untracked -w editTrail -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> only web/src/lib/stores/trail_store.ts:193.`

#### XDEAD-11 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `web/src/lib/models/api/valhalla_trace_attributes_schema.ts:17-22`
- **Notă verificator:** Both exported TypeScript types TraceAttributesRequest and TraceAttributesShapePoint have zero external or internal references. Low-severity dead code. *(Quote check: PASS (web/src/lib/models/api/valhalla_trace_attributes_schema.ts:17-22); Guards: Checked the sole importer web/src/routes/api/v1/valhalla/trace-attributes/+server.ts, which imports only TraceAttributesRequestSchema and TraceAttributesResponse.)*
- **Citat verbatim:**
```text
export type TraceAttributesRequest = z.infer<typeof TraceAttributesRequestSchema>;

export type TraceAttributesShapePoint = {
  lat: number;
  lon: number;
};
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w TraceAttributesRequest -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
web/src/lib/models/api/valhalla_trace_attributes_schema.ts:17:export type TraceAttributesRequest = z.infer<typeof TraceAttributesRequestSchema>;
```
  - Cmd: `git grep -n --untracked -w TraceAttributesShapePoint -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
web/src/lib/models/api/valhalla_trace_attributes_schema.ts:19:export type TraceAttributesShapePoint = {
```
  - Verificare Faza 2: `git grep -n --untracked -w TraceAttributesRequest -> only line 17; git grep -n --untracked -w TraceAttributesShapePoint -> only line 19 (same across ':!docs/').`

#### XDEAD-12 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `app/lib/util/health/calorie_estimator.dart:197-228`
- **Notă verificator:** CalorieEstimator.estimateFromGpx (lines 197-228) has zero callers in production or tests. Low-severity dead code. *(Quote check: PASS (app/lib/util/health/calorie_estimator.dart:197-228); Guards: Checked production callers and tests of CalorieEstimator; callers use estimateFromSamples / estimateFromSummary instead of estimateFromGpx.)*
- **Citat verbatim:**
```text
/// Convenience estimator directly over a [Gpx] track.
static CalorieEstimateResult estimateFromGpx(
  Gpx gpx, {
  double bodyWeightKg = 75.0,
  double packWeightKg = 6.0,
  TerrainSurfaceFactor terrain = TerrainSurfaceFactor.trail,
  Duration? fallbackTotalDuration,
}) {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w estimateFromGpx -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/util/health/calorie_estimator.dart:198:  static CalorieEstimateResult estimateFromGpx(
```
  - Verificare Faza 2: `git grep -n --untracked -w estimateFromGpx -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> only app/lib/util/health/calorie_estimator.dart:198.`

#### XDEAD-13 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `app/lib/util/map/trail_flyover_controller.dart:33-38`, `app/lib/util/map/trail_flyover_controller.dart:109`
- **Notă verificator:** Top-level lerpBearingShortestArc and getter isPlayingListenable have zero references anywhere. Low-severity dead code. *(Quote check: PASS (app/lib/util/map/trail_flyover_controller.dart:33-38,109); Guards: Checked trail_detail_map_screen.dart and trail_flyover_controller_test.dart; both read controller.isPlaying rather than isPlayingListenable, and _smoothedBearingAt uses vector cos/sin integration instead of lerpBearingShortestArc.)*
- **Citat verbatim:**
```text
double lerpBearingShortestArc(double fromDeg, double toDeg, double t) {
  final a = ((fromDeg % 360.0) + 360.0) % 360.0;
  final b = ((toDeg % 360.0) + 360.0) % 360.0;
  final delta = ((b - a + 540.0) % 360.0) - 180.0;
  return ((a + delta * t) % 360.0 + 360.0) % 360.0;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w lerpBearingShortestArc -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/util/map/trail_flyover_controller.dart:33:double lerpBearingShortestArc(double fromDeg, double toDeg, double t) {
```
  - Cmd: `git grep -n --untracked -w isPlayingListenable -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/util/map/trail_flyover_controller.dart:109:  ValueListenable<bool> get isPlayingListenable => _isPlaying;
```
  - Verificare Faza 2: `git grep -n --untracked -w lerpBearingShortestArc -> only line 33; git grep -n --untracked -w isPlayingListenable -> only line 109 (same across ':!docs/').`

#### XDEAD-14 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `app/lib/util/navigation/return_to_start_detector.dart:62-69`
- **Notă verificator:** ReturnToStartDetector.maxWalkedDistanceM getter and setStartPosition method have zero callers in production or tests. Low-severity dead code. *(Quote check: PASS (app/lib/util/navigation/return_to_start_detector.dart:62-69); Guards: Checked ReturnToStartDetector usages in navigation_screen.dart and return_to_start_detector_test.dart; _maxWalkedDistanceM is used internally by evaluate() and reset(), while the public maxWalkedDistanceM getter and setStartPosition() method have zero callers.)*
- **Citat verbatim:**
```text
double get maxWalkedDistanceM => _maxWalkedDistanceM;

/// Explicitly sets or overrides the trailhead start coordinate.
void setStartPosition(double lat, double lon) {
  if (!_isValidCoord(lat, lon)) return;
  _startLat = lat;
  _startLon = lon;
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w maxWalkedDistanceM -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/util/navigation/return_to_start_detector.dart:62:  double get maxWalkedDistanceM => _maxWalkedDistanceM;
```
  - Cmd: `git grep -n --untracked -w setStartPosition -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/util/navigation/return_to_start_detector.dart:65:  void setStartPosition(double lat, double lon) {
```
  - Verificare Faza 2: `git grep -n --untracked -w maxWalkedDistanceM -> only line 62; git grep -n --untracked -w setStartPosition -> only line 65 (same across ':!docs/').`

#### XDEAD-15 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `app/lib/util/tour/post_tour_highlight_scanner.dart:80-82`
- **Notă verificator:** PostTourHighlightScanner.prepareUploadBytes is an unused 3-line forwarding wrapper around stripTourPhotoBytes. Low-severity dead code. *(Quote check: PASS (app/lib/util/tour/post_tour_highlight_scanner.dart:80-82); Guards: Checked PostTourPhotoCandidate.prepareStrippedBytes (lines 40-43) and tour_publish_provider.dart / photo_window_test.dart; callers invoke prepareStrippedBytes or stripTourPhotoBytes directly.)*
- **Citat verbatim:**
```text
/// Strips private EXIF metadata from [rawBytes] via [stripTourPhotoBytes].
static Future<Uint8List> prepareUploadBytes(Uint8List rawBytes) =>
    stripTourPhotoBytes(rawBytes);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w prepareUploadBytes -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/util/tour/post_tour_highlight_scanner.dart:81:  static Future<Uint8List> prepareUploadBytes(Uint8List rawBytes) =>
```
  - Verificare Faza 2: `git grep -n --untracked -w prepareUploadBytes -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> only app/lib/util/tour/post_tour_highlight_scanner.dart:81.`

#### XDEAD-16 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `app/lib/services/trail_live_service.dart:380-394`, `app/lib/services/trail_live_service.dart:345-346`
- **Notă verificator:** resetOnlineNotifiedSosKeysForTest (lines 380-384) is completely unused even in tests, while the 3 sibling @visibleForTesting hooks are active test-only helpers. Low-severity dead code. *(Quote check: PASS (app/lib/services/trail_live_service.dart:380-394,345-346); Guards: Checked all test files under app/test/services/; chosenLocaleForTest, onlineNotifiedSosCountForTest, and flushPendingSosClosureChecksForTest are actively used in tests, whereas resetOnlineNotifiedSosKeysForTest has zero callers even in tests.)*
- **Citat verbatim:**
```text
@visibleForTesting
void resetOnlineNotifiedSosKeysForTest() {
  _onlineNotifiedSosKeys.clear();
  _inFlightClosureKeys.clear();
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w resetOnlineNotifiedSosKeysForTest -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/services/trail_live_service.dart:381:  void resetOnlineNotifiedSosKeysForTest() {
```
  - Verificare Faza 2: `git grep -n --untracked -w resetOnlineNotifiedSosKeysForTest -> only app/lib/services/trail_live_service.dart:381; git grep -n --untracked -w "chosenLocaleForTest|onlineNotifiedSosCountForTest|flushPendingSosClosureChecksForTest" -- app/lib -> only their declarations in trail_live_service.dart (all callers are in app/test/).`

#### XDEAD-17 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `app/lib/models/route_travel_bucket.dart:366-377`
- **Notă verificator:** buildCostingOptions is test-only (1 caller in fitness_pace_test.dart) and duplicates costingOptionsFor. Low-severity test-only wrapper. *(Quote check: PASS (app/lib/models/route_travel_bucket.dart:366-377); Guards: Checked all callers of costingOptionsFor (settings_tab.dart, fitness_pace_test.dart); production exclusively calls costingOptionsFor while buildCostingOptions duplicates it with different parameter names for 1 test assertion.)*
- **Citat verbatim:**
```text
/// Delegates to [costingOptionsFor] with J1 plan parameter names.
Map<String, dynamic> buildCostingOptions(
  RouteTravelBucket bucket, {
  FitnessPaceLevel pace = FitnessPaceLevel.moderate,
  SacHikingGrade? maxSac,
  bool avoidSteepHills = false,
}) => _computeCostingOptions(
  bucket,
  paceLevel: pace,
  maxSacGrade: maxSac,
  avoidSteepHills: avoidSteepHills,
);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w buildCostingOptions -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/models/route_travel_bucket.dart:16:/// Use [costingOptionsFor] / [buildCostingOptions] to derive options adjusted
app/lib/models/route_travel_bucket.dart:367:Map<String, dynamic> buildCostingOptions(
app/test/util/route/fitness_pace_test.dart:435:        final delegated = buildCostingOptions(
```
  - Verificare Faza 2: `git grep -n --untracked -w buildCostingOptions -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> doc comment at line 16, definition at line 367, and single test call at app/test/util/route/fitness_pace_test.dart:435.`

#### XDEAD-18 — `CONFIRMED` (20-verify-19.md), severitate `low`
- **Locație:** `app/lib/util/navigation/trail_maneuver_synthesizer.dart:49-58`
- **Notă verificator:** TrailManeuverSynthesizer.formatMarkingForVoice is only called in voice_cue_planner_test.dart while production uses formatMarkingFromTags. Low-severity test-only method. *(Quote check: PASS (app/lib/util/navigation/trail_maneuver_synthesizer.dart:49-58); Guards: Checked production callers in navigation_screen.dart (lines 1698, 2412), which exclusively call TrailManeuverSynthesizer.formatMarkingFromTags.)*
- **Citat verbatim:**
```text
static String? formatMarkingForVoice(
  String? rawTag, {
  String localeCode = 'ro',
}) {
  if (rawTag == null || rawTag.trim().isEmpty) return null;
  final normalized = rawTag.replaceAll('_', ' ').replaceAll('-', ' ');
  final marking = trailMarkingFromTags(<String>[normalized]);
  if (marking == null) return null;
  return formatTrailMarkingObjectForVoice(marking, localeCode: localeCode);
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w formatMarkingForVoice -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/util/navigation/trail_maneuver_synthesizer.dart:49:  static String? formatMarkingForVoice(
app/test/util/navigation/voice_cue_planner_test.dart:95:        TrailManeuverSynthesizer.formatMarkingForVoice('banda_rosie'),
app/test/util/navigation/voice_cue_planner_test.dart:99:        TrailManeuverSynthesizer.formatMarkingForVoice('triunghi_galben'),
app/test/util/navigation/voice_cue_planner_test.dart:103:        TrailManeuverSynthesizer.formatMarkingForVoice('cruce_albastra'),
app/test/uti
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w formatMarkingForVoice -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> definition at line 49 and 5 test calls in app/test/util/navigation/voice_cue_planner_test.dart:95,99,103,107,111.`

#### XDEAD-19 — `CONFIRMED` (20-verify-20.md), severitate `low`
- **Locație:** `app/lib/services/trail_nearby_places_service.dart:370-385`
- **Notă verificator:** Verbatim quote and grep proof match: fetchPlannerBbox is a trivial wrapper around tryFetchPlannerBbox with zero production callers and only one test caller. Low severity test-only wrapper; 0 net removable lines counted under test-only L1 rule. *(Quote check: PASS (app/lib/services/trail_nearby_places_service.dart:370-385); Guards: Checked app/lib/services/planner_poi_service.dart:586,638 which call tryFetchPlannerBbox directly; no production callers of fetchPlannerBbox anywhere in app/lib or other layers.)*
- **Citat verbatim:**
```text
Future<List<TrailPlannerOverpassPlace>> fetchPlannerBbox({
  required Dio api,
  required double minLat,
  required double minLon,
  required double maxLat,
  required double maxLon,
}) async {
  final res = await tryFetchPlannerBbox(
    api: api,
    minLat: minLat,
    minLon: minLon,
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w fetchPlannerBbox -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/services/trail_nearby_places_service.dart:370:  Future<List<TrailPlannerOverpassPlace>> fetchPlannerBbox({
app/test/services/planner_poi_service_test.dart:146:    test('fetchPlannerBbox parses springs, shelters, transit stops, parking and openNow', () async {
app/test/services/planner_poi_service_test.dart:163:      final places = await service.fetchPlannerBbox(
```
  - Verificare Faza 2: `git grep -n --untracked -w fetchPlannerBbox -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 3 matches: app/lib/services/trail_nearby_places_service.dart:370 (definition) and app/test/services/planner_poi_service_test.dart:146,163.`

#### XDEAD-20 — `CONFIRMED` (20-verify-20.md), severitate `low`
- **Locație:** `app/lib/util/navigation/climb_segment_detector.dart:225-233`
- **Notă verificator:** Verbatim quote and grep proof match: ClimbSegmentDetector.detectFromGpx is a 9-line convenience wrapper used only in unit tests. Low severity test-only helper; 0 net removable lines counted under test-only L1 rule. *(Quote check: PASS (app/lib/util/navigation/climb_segment_detector.dart:225-233); Guards: Verified no production callers across Dart, native plugins, or scripts; only referenced in climb_segment_detector_test.dart.)*
- **Citat verbatim:**
```text
static List<DetectedClimbSegment> detectFromGpx(
  Gpx gpx, {
  bool includeDescents = false,
}) {
  return detect(
    extractNavTrackPoints(gpx),
    includeDescents: includeDescents,
  );
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w detectFromGpx -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/util/navigation/climb_segment_detector.dart:225:  static List<DetectedClimbSegment> detectFromGpx(
app/test/util/navigation/climb_segment_detector_test.dart:614:  group('ClimbSegmentDetector.detectFromGpx', () {
app/test/util/navigation/climb_segment_detector_test.dart:633:      final climbs = ClimbSegmentDetector.detectFromGpx(gpx);
```
  - Verificare Faza 2: `git grep -n --untracked -w detectFromGpx -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 3 matches: app/lib/util/navigation/climb_segment_detector.dart:225 (definition) and app/test/util/navigation/climb_segment_detector_test.dart:614,633.`

#### XDEAD-21 — `CONFIRMED` (20-verify-20.md), severitate `low`
- **Locație:** `web/src/lib/live/live_client.ts:383-387`
- **Notă verificator:** Verbatim quote and grep proof match: hasVotedOnReport is exported from live_client.ts and called only in live_client.test.ts. Low severity test-only export; 0 net removable lines counted under test-only L1 rule. *(Quote check: PASS (web/src/lib/live/live_client.ts:383-387); Guards: Checked all imports of live_client.ts across web/src (Svelte routes/components and TS modules); none import hasVotedOnReport.)*
- **Citat verbatim:**
```text
export function hasVotedOnReport(reportId: string): boolean {
	if (memoryVotes.has(reportId)) return true;
	const map = getVotedReportsMap();
	return Boolean(map[reportId]);
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w hasVotedOnReport -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
web/src/lib/live/live_client.test.ts:51:	hasVotedOnReport,
web/src/lib/live/live_client.test.ts:413:		expect(hasVotedOnReport("rep-bear-1")).toBe(true);
web/src/lib/live/live_client.test.ts:417:		expect(hasVotedOnReport("rep-1")).toBe(true);
web/src/lib/live/live_client.ts:383:export function hasVotedOnReport(reportId: string): boolean {
```
  - Verificare Faza 2: `git grep -n --untracked -w hasVotedOnReport -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 4 matches: web/src/lib/live/live_client.ts:383 (definition) and web/src/lib/live/live_client.test.ts:51,413,417. Also grepped live_client imports across web/ to confirm no barrel re-exports.`

#### XDEAD-22 — `CONFIRMED` (20-verify-20.md), severitate `low`
- **Locație:** `web/src/lib/server/live/vapid_push.ts:274`
- **Notă verificator:** Verbatim quote and grep proof match: isAllowedWebPushEndpoint is an alias for isPublicHttpsPushEndpoint tested solely for reference equality in vapid_push.test.ts. Low severity test-only alias; 0 net removable lines counted under test-only L1 rule. *(Quote check: PASS (web/src/lib/server/live/vapid_push.ts:274); Guards: Checked all importers of vapid_push.ts in web/src (routes and tests); production routes only use getVapidPublicKey / dispatchSosPushNotifications / isPublicHttpsPushEndpoint.)*
- **Citat verbatim:**
```text
export const isAllowedWebPushEndpoint = isPublicHttpsPushEndpoint;
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w isAllowedWebPushEndpoint -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
web/src/lib/server/live/vapid_push.test.ts:22:	isAllowedWebPushEndpoint,
web/src/lib/server/live/vapid_push.test.ts:28:describe("isPublicHttpsPushEndpoint / isAllowedWebPushEndpoint", () => {
web/src/lib/server/live/vapid_push.test.ts:29:	it("exports isAllowedWebPushEndpoint alias", () => {
web/src/lib/server/live/vapid_push.test.ts:30:		expect(isAllowedWebPushEndpoint).toBe(isPublicHttpsPushEndpoint);
web/src/lib/server/live/vapid_push.ts:274:export const isAllowedWebPushEndpoint = isPublicHttp
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w isAllowedWebPushEndpoint -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 5 matches: web/src/lib/server/live/vapid_push.ts:274 (alias export) and web/src/lib/server/live/vapid_push.test.ts:22,28,29,30. Also grepped vapid_push imports across web/ to verify no barrel re-exports.`

#### XDEAD-24 — `CONFIRMED` (20-verify-20.md), severitate `low`
- **Locație:** `app/lib/services/navigation/nav_session_persistence.dart:732-736`, `app/lib/services/navigation/nav_session_persistence.dart:435`
- **Notă verificator:** Verbatim quote and grep proof match: ActiveRouteOverrideStore.markClearedAndDelete was superseded in production by clearDocumentsInBackground and has only one test caller. Low severity test-only helper; 0 net removable lines counted under test-only L1 rule. *(Quote check: PASS (app/lib/services/navigation/nav_session_persistence.dart:732-736,435); Guards: Verified NavSessionPersistence.documents at line 435 wires clearRouteOverride: ActiveRouteOverrideStore.clearDocumentsInBackground instead of markClearedAndDelete.)*
- **Citat verbatim:**
```text
/// Sync entry point for [NavSessionPersistence.clear]: marks cleared now,
/// deletes in the background.
static void markClearedAndDelete(String directoryPath) {
  unawaited(ActiveRouteOverrideStore(directoryPath: directoryPath).clear());
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w markClearedAndDelete -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/services/navigation/nav_session_persistence.dart:734:  static void markClearedAndDelete(String directoryPath) {
app/test/services/navigation/nav_track_progress_replace_route_test.dart:227:      clearRouteOverride: () => ActiveRouteOverrideStore.markClearedAndDelete(docs.path),
```
  - Verificare Faza 2: `git grep -n --untracked -w markClearedAndDelete -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 2 matches: app/lib/services/navigation/nav_session_persistence.dart:734 and app/test/services/navigation/nav_track_progress_replace_route_test.dart:227.`

#### XDUP-04 — `CONFIRMED` (20-verify-20.md), severitate `low`
- **Locație:** `app/lib/util/navigation/weighted_gps_altitude_filter.dart:46-51`, `app/lib/provider/navigation_stats_provider.dart:390-417`
- **Notă verificator:** Verbatim quote and grep proof match: WeightedGpsAltitudeFilter maintains _elevationGainM/_elevationLossM hysteresis accumulators with 0 production callers while NavigationStatsNotifier performs gain/loss accumulation. Downgraded from medium to low because the redundant accumulators are write-only in production (cannot desync any production consumer) and represent ~11 lines of dead accumulation. *(Quote check: PASS (app/lib/provider/navigation_stats_provider.dart:392-413, app/lib/util/navigation/weighted_gps_altitude_filter.dart:46-51); Guards: Inspected weighted_gps_altitude_filter.dart:1-126 and navigation_stats_provider.dart:380-429. Note _lastCommittedEle/_lastCommittedDistM are still used via committedAltitudeM, and because NavigationStatsNotifier reads only committedAltitudeM and applies kAltitudeNoiseFloorMeters itself, _elevationGainM/_elevationLossM are write-only in production (read only in weighted_gps_altitude_filter_test.dart:115-151).)*
- **Citat verbatim:**
```text
// app/lib/provider/navigation_stats_provider.dart:392-413
      final smoothed = _gpsAltFilter.push(
        altitudeM: altitudeM,
        verticalAccuracyM: verticalAccuracyM,
        horizontalAccuracyM: accuracyM,
        cumulativeDistanceM: dist,
        time: at,
      );
      effectiveAlt = smoothed != null
          ? _gpsAltFilter.committedAltitudeM
          : null;
    }
    if (effectiveAlt != null && effectiveAlt.isFinite) {
      if (_lastAltitude != null) {
        final delta = effectiveAlt - _lastAltitude!;
        if (delta.abs() >= kAltitudeNoiseFloorMeters) {
          if (delta > 0) {
            gain += delta;
          } else {
            loss += -delta;
          }
          _lastAltitude = effectiveAlt;
        }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'elevationGainM' -- app/lib/util/navigation app/lib/provider app/lib/services/navigation && git grep -n --untracked -w 'elevationLossM' -- app/lib/util/navigation app/lib/provider app/lib/services/navigation`
```text
app/lib/util/navigation/weighted_gps_altitude_filter.dart:50:  double get elevationGainM => _elevationGainM;
app/lib/util/navigation/weighted_gps_altitude_filter.dart:51:  double get elevationLossM => _elevationLossM;
```
  - Verificare Faza 2: `git grep -n --untracked -w 'elevationGainM' -- app/lib/util/navigation app/lib/provider app/lib/services/navigation && git grep -n --untracked -w 'elevationLossM' -- app/lib/util/navigation app/lib/provider app/lib/services/navigation -> only weighted_gps_altitude_filter.dart:50,51 (and weighted_gps_altitude_filter_test.dart in app/test/).`

#### XDUP-08 — `CONFIRMED` (20-verify-21.md), severitate `low`
- **Locație:** `app/lib/components/trail/trail_environment_section.dart:126-138,182-187`, `app/lib/components/trail/route_weather_strip.dart:272-284`, `db/services/env/mountain_weather.go:129-137,640-646`, `app/lib/services/route_weather_timeline_service.dart:797`
- **Notă verificator:** _weatherIcon is duplicated identically across two Dart trail widgets (13 lines each), ridgeWindSeverity thresholds (85.0/60.0) are duplicated as a defensive UI fallback in Dart alongside Go, and FetchGorgeFloodRisk uses time.Now() instead of s.currentTime(), affecting injected-clock tests. Scope is small (2 copies, currently aligned, test-clock only for flood cache), so severity is low. *(Quote check: PASS (app/lib/components/trail/trail_environment_section.dart:182-187; db/services/env/mountain_weather.go:129-137,643); Guards: Checked trail_environment_section.dart:182-187 (checks w?.ridgeWindSeverity first with maxShownWind >= 85.0/60.0 as defensive fallback), route_weather_timeline_service.dart:797 (only fetches weather_code), weather_and_street_test.go:87-94 (no s.Now clock test for FetchGorgeFloodRisk).)*
- **Citat verbatim:**
```text
// app/lib/components/trail/trail_environment_section.dart:182-187
  final ridgeDanger =
      w?.ridgeWindSeverity == 'danger' || maxShownWind >= 85.0;
  final ridgeWarning =
      !ridgeDanger &&
      w != null &&
      (w.ridgeWindSeverity != 'none' || maxShownWind >= 60.0);

// db/services/env/mountain_weather.go:129-137
func ridgeWindSeverity(peakKmh float64) string {
	if peakKmh >= 85.0 {
		return "danger"
	}
	if peakKmh >= 60.0 {
		return "warning"
	}
	return "none"
}

// db/services/env/mountain_weather.go:643
	if hit, ok := s.floodMemo[cacheKey]; ok && time.Now().Before(hit.expiresAt) {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E '_weatherIcon|85\.0|60\.0|ridgeWindSeverity' -- app/lib/components/trail db/services/env`
```text
Verified `_weatherIcon(int code)` verbatim in both `trail_environment_section.dart:126-138` and `route_weather_strip.dart:272-284`, and `>= 85.0` / `>= 60.0` in both `mountain_weather.go:130-135` and `trail_environment_section.dart:183-187`.
```
  - Verificare Faza 2: `git grep -n --untracked -E '_weatherIcon|85\.0|60\.0|ridgeWindSeverity' -- app/lib/components/trail db/services/env -> identical _weatherIcon in trail_environment_section.dart:126-138 and route_weather_strip.dart:272-284, >= 85.0 / >= 60.0 in mountain_weather.go:130,133 and trail_environment_section.dart:183,187; git grep -n --untracked -w 'currentTime' -- db/services/env -> only FetchMountainWeather uses s.currentTime(), FetchGorgeFloodRisk at lines 643,715 uses time.Now()`

#### XDUP-11 — `CONFIRMED` (20-verify-21.md), severitate `low`
- **Locație:** `scripts/build_salvamont_ro.py:1-120`, `scripts/extract_romania_peaks.py:1-120`, `scripts/extract_romania_cell_towers.py:720-769`, `scripts/extract_romania_osm_trails.py:116-123`
- **Notă verificator:** All four offline Python pipeline scripts copy-paste _make_ssl_context, haversine helpers (even with swapped lat/lon parameter order in extract_romania_osm_trails.py), _write_text_atomic, and Romanian diacritic folding. *(Quote check: PASS (scripts/extract_romania_osm_trails.py:116-123); Guards: Verified scripts/extract_romania_osm_trails.py:116 takes (lon1, lat1, lon2, lat2) whereas the other 3 take (lat1, lon1, lat2, lon2); no shared helper module exists under scripts/.)*
- **Citat verbatim:**
```text
# scripts/extract_romania_osm_trails.py:116-123
def haversine_meters(lon1: float, lat1: float, lon2: float, lat2: float) -> float:
    r = 6371000.0
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    dphi = math.radians(lat2 - lat1)
    dlambda = math.radians(lon2 - lon1)
    a = math.sin(dphi / 2.0) ** 2 + math.cos(phi1) * math.cos(phi2) * math.sin(dlambda / 2.0) ** 2
    return 2.0 * r * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'def (_make_ssl_context|haversine_|_write_text_atomic|strip_diacritics)' -- scripts`
```text
Checked build_salvamont_ro.py, extract_romania_peaks.py, extract_romania_cell_towers.py, and extract_romania_osm_trails.py.
```
  - Verificare Faza 2: `git grep -n --untracked -E 'def (_make_ssl_context|haversine_|_write_text_atomic|strip_diacritics)' -- scripts -> _make_ssl_context in build_salvamont_ro.py:26, extract_romania_peaks.py:21, extract_romania_cell_towers.py:32, dem_elevation.py:14; haversine_* in all 4 cited scripts; _write_text_atomic in 3 cited scripts; diacritic maketrans/fold_diacritics in build_salvamont_ro.py:185,393, extract_romania_peaks.py:116, extract_romania_osm_trails.py:136`

#### XDUP-12 — `CONFIRMED` (20-verify-21.md), severitate `low`
- **Locație:** `app/lib/routes/multi_day_planner_screen.dart:114-124`, `app/lib/routes/settings_offline_regions_screen.dart:1316-1327`, `app/lib/util/gpx/watch_gpx_exporter.dart:33-44`, `app/lib/services/massif_offline_pack_service.dart:71`, `app/lib/util/emergency/rescue_coordinates.dart:79`, `app/lib/util/route/trip_assistant_scorer.dart:674`
- **Notă verificator:** The 7-line Romanian diacritic replacement chain is duplicated in 5 private helpers despite rescue_coordinates.dart already exporting stripRomanianDiacritics (and _slugify/_slugifyFileName are also duplicated between multi_day_planner_screen.dart and watch_gpx_exporter.dart). *(Quote check: PASS (app/lib/routes/settings_offline_regions_screen.dart:1316-1327; app/lib/routes/multi_day_planner_screen.dart:114-122); Guards: app/lib/util/emergency/rescue_coordinates.dart:77 already exports public stripRomanianDiacritics(String input) handling both cases; the other 5 files define private copies.)*
- **Citat verbatim:**
```text
// app/lib/routes/settings_offline_regions_screen.dart:1316-1327
String _normalizeMassifSearch(String input) {
  return input
      .trim()
      .toLowerCase()
      .replaceAll('ă', 'a')
      .replaceAll('â', 'a')
      .replaceAll('î', 'i')
      .replaceAll('ș', 's')
      .replaceAll('ş', 's')
      .replaceAll('ț', 't')
      .replaceAll('ţ', 't');
}

// app/lib/routes/multi_day_planner_screen.dart:114-124 & app/lib/util/gpx/watch_gpx_exporter.dart:34-43
  final ascii = WatchGpxExporter.sanitizeTrackName(raw)
      .toLowerCase()
      .replaceAll('ă', 'a')
      .replaceAll('â', 'a')
      .replaceAll('î', 'i')
      .replaceAll('ș', 's')
      .replaceAll('ş', 's')
      .replaceAll('ț', 't')
      .replaceAll('ţ', 't')
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked "replaceAll('ă', 'a')" -- app/lib`
```text
app/lib/routes/multi_day_planner_screen.dart:116:        .replaceAll('ă', 'a')
app/lib/routes/settings_offline_regions_screen.dart:1320:      .replaceAll('ă', 'a')
app/lib/services/massif_offline_pack_service.dart:71:      .replaceAll('ă', 'a')
app/lib/util/emergency/rescue_coordinates.dart:79:      .replaceAll('ă', 'a')
app/lib/util/gpx/watch_gpx_exporter.dart:36:        .replaceAll('ă', 'a')
app/lib/util/route/trip_assistant_scorer.dart:674:        .replaceAll('ă', 'a')
```
  - Verificare Faza 2: `git grep -n --untracked "replaceAll('ă', 'a')" -- app/lib -> 6 exact matches at multi_day_planner_screen.dart:116, settings_offline_regions_screen.dart:1320, massif_offline_pack_service.dart:71, rescue_coordinates.dart:79, watch_gpx_exporter.dart:36, trip_assistant_scorer.dart:674`

#### CORE-25 — `PARTLY` (20-verify-02.md), severitate `info`
- **Locație:** `app/lib/store/local_trail_store.dart:1058-1063`, `app/lib/provider/trail/trail_sync_provider.dart:315`, `app/lib/provider/saved/favorite_trails_provider.dart:25-29`
- **Parte exclusă la verificare:** Finder's proof output lines 519 and 1132 for _bgForegroundOnlyLocalIds do not reproduce (actual hits are 315, 510, 561, 957), and line 510 already prunes _bgForegroundOnlyLocalIds on background completion (only foreground retirement and deletion omit .remove).
- **Notă verificator:** The stale leak comment in local_trail_store.dart, dead LastFetchedFavoriteIdsNotifier.clear, and missing _bgForegroundOnlyLocalIds pruning on foreground retirement/deletion hold at info severity, while the proof lines 519/1132 and claim of zero pruning are corrected. *(Quote check: PASS (app/lib/store/local_trail_store.dart:1058-1061; app/lib/provider/trail/trail_sync_provider.dart:315; app/lib/provider/saved/favorite_trails_provider.dart:25-29); Guards: Checked app/lib/provider/trail/trail_library_provider.dart:248-262 (now deletes entity.waypoints before box.remove(entity.obxId), confirming local_trail_store.dart:1058-1061 is stale) and trail_sync_provider.dart:510,561,957,1070-1094,1518-1639 (line 510 prunes _bgForegroundOnlyLocalIds on background completion, while _finalizeUploadedTrail and deleteUnsynced do not).)*
- **Citat verbatim:**
```text
// app/lib/store/local_trail_store.dart:1058-1061
/// The waypoint children are removed with the row on purpose.
/// `TrailLibraryNotifier.deleteTrail` (`trail_library_provider.dart`)
/// is a bare `box.remove(entity.obxId)` that leaks them; copying
/// that shortcut here would leak a set of waypoints on every
// app/lib/provider/trail/trail_sync_provider.dart:315
  final Set<String> _bgForegroundOnlyLocalIds = {};
// app/lib/provider/saved/favorite_trails_provider.dart:25-29
  void clear(String actorId) {
    if (!state.containsKey(actorId)) return;
    final next = <String, Set<String>>{...state}..remove(actorId);
    state = next;
  }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w '_bgForegroundOnlyLocalIds' -- app/lib/provider/trail/trail_sync_provider.dart`
```text
app/lib/provider/trail/trail_sync_provider.dart:315:  final Set<String> _bgForegroundOnlyLocalIds = {};
app/lib/provider/trail/trail_sync_provider.dart:519:          _bgForegroundOnlyLocalIds.add(localId);
app/lib/provider/trail/trail_sync_provider.dart:1132:    if (_bgForegroundOnlyLocalIds.contains(localId)) return false;
```
  - Verificare Faza 2: `git grep -n --untracked -w '_bgForegroundOnlyLocalIds' -- app/lib/provider/trail/trail_sync_provider.dart -> lines 315, 510 (_bgForegroundOnlyLocalIds.remove(meta.localId)), 561 (_bgForegroundOnlyLocalIds.add(meta.localId)), 957 (!_bgForegroundOnlyLocalIds.contains(localId)); finder's proof lines 519 and 1132 did not reproduce. git grep -n --untracked -w 'lastFetchedFavoriteIdsProvider' -- app/lib app/test -> 0 calls to .clear().`

#### CORE-26 — `CONFIRMED` (20-verify-02.md), severitate `info`
- **Locație:** `app/lib/main.dart:1058-1064`, `app/lib/routes/connected_devices_screen.dart:53-60`, `app/lib/routes/connected_devices_screen.dart:357-366`, `app/lib/routes/settings_notifications_screen.dart:88-94`
- **Notă verificator:** MainApp.build invokes side-effecting setLocalNotificationsAppLocale(chosenLocale) directly during build(), and ConnectedDevicesScreen (lines 357-370) / SettingsNotificationsScreen (lines 88-98) hardcode Romanian/English strings via isRo checks. *(Quote check: PASS (app/lib/main.dart:1058-1063; app/lib/routes/settings_notifications_screen.dart:88-93); Guards: Checked local_notifications_bootstrap.dart:52-59 (mutates top-level _chosenLocale), connected_devices_screen.dart:357-370 (hardcoded Romanian/English health sync status strings), connected_devices_screen.dart:53-60 (timeago locale fallback 'ro'/'en'), and settings_notifications_screen.dart:88-98 (hardcoded Romanian/English snackbar and voice test sample).)*
- **Citat verbatim:**
```text
// app/lib/main.dart:1058-1063
  @override
  Widget build(BuildContext context) {
    final goRouter = ref.watch(routerProvider);
    final chosenLocale = ref.watch(localeProvider);
    final configuredThemeMode = ref.watch(themeModeProvider);
    final sunMode = ref.watch(sunModeProvider);
    setLocalNotificationsAppLocale(chosenLocale);
// app/lib/routes/settings_notifications_screen.dart:88-93
      final isRo = l10n.localeName.toLowerCase().startsWith('ro');
      if (_voiceCoach.missingPreferredVoice && isRo) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Instalează vocea română în setările telefonului'),
          ),
        );
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'setLocalNotificationsAppLocale' -- app/lib`
```text
app/lib/main.dart:1063:    setLocalNotificationsAppLocale(chosenLocale);
app/lib/services/local_notifications_bootstrap.dart:70:void setLocalNotificationsAppLocale(Locale? locale) {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'setLocalNotificationsAppLocale' -- app/lib -> app/lib/main.dart:1063, app/lib/actions/request_start_permissions.dart:174, app/lib/provider/foreground_position_stream_provider.dart:160, and app/lib/services/local_notifications_bootstrap.dart:57 (line drift from 70).`

#### GO-20 — `CONFIRMED` (20-verify-04.md), severitate `info`
- **Locație:** `db/routes/trail_live_watch.go:484-513`, `db/routes/trail_live_groups.go:349-379`
- **Notă verificator:** Both WatchMemberDto and GroupMemberDto mapping loops duplicate the same timestamp, displayName, and colorHex normalization; extracting a small shared helper is a clean info-level simplification. *(Quote check: PASS (db/routes/trail_live_watch.go:495-505); Guards: Checked db/routes/trail_live_watch.go:484-513 and db/routes/trail_live_groups.go:349-379; both compute identical updatedStr, trimmed displayName fallback (groupDefaultDisplayName), and colorHex fallback (groupMemberPalette[0]), with WatchMemberDto intentionally omitting PII/device fields)*
- **Citat verbatim:**
```text
// db/routes/trail_live_watch.go:495-512
		displayName := strings.TrimSpace(m.DisplayName)
		if displayName == "" {
			displayName = groupDefaultDisplayName
		}
		colorHex := m.ColorHex
		if colorHex == "" {
			colorHex = groupMemberPalette[0]
		}
		members = append(members, WatchMemberDto{
			DisplayName:  displayName,
			ColorHex:     colorHex,
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'groupDefaultDisplayName\|groupMemberPalette' -- db`
```text
db/routes/trail_live_groups.go:33:	groupDefaultDisplayName  = "Drumeț"
db/routes/trail_live_groups.go:99:var groupMemberPalette = []string{
db/routes/trail_live_groups.go:356:		displayName = groupDefaultDisplayName
db/routes/trail_live_groups.go:360:		colorHex = groupMemberPalette[0]
db/routes/trail_live_watch.go:497:			displayName = groupDefaultDisplayName
db/routes/trail_live_watch.go:501:			colorHex = groupMemberPalette[0]
```
  - Verificare Faza 2: `git grep -n --untracked -w 'groupDefaultDisplayName\|groupMemberPalette' -- db app web plugins scripts -> matched db/routes/trail_live_groups.go:33,99,161,288,356,360, db/routes/trail_live_watch.go:497,501, and doc comment app/lib/services/ble/sos_crypto_and_outbox.dart:18`

#### GO-21 — `CONFIRMED` (20-verify-04.md), severitate `info`
- **Locație:** `plugins/hammerhead/main.go:178-186`, `plugins/komoot/main.go:96-104`, `plugins/strava/main.go:118-126`
- **Notă verificator:** All three WASM plugins duplicate the exact 9-line fail(code, message) helper; moving sdk.Fail into plugins/sdk/host_http.go removes two duplicate copies cleanly at info severity. *(Quote check: PASS (plugins/hammerhead/main.go:178-186, plugins/komoot/main.go:96-104, plugins/strava/main.go:118-126); Guards: Checked plugins/sdk/host_http.go (already //go:build tinygo, imports encoding/json and extism/go-pdk) and plugins/sdk/types.go (PluginError already defined and aliased as pluginError in all 3 plugins); no non-tinygo callers exist)*
- **Citat verbatim:**
```text
// plugins/hammerhead/main.go:178-186
func fail(code string, message string) int32 {
	data, err := json.Marshal(pluginError{Code: code, Message: message})
	if err != nil {
		pdk.SetErrorString(message)
		return 1
	}
	pdk.SetErrorString(string(data))
	return 1
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'func fail(' -- plugins`
```text
plugins/hammerhead/main.go:178:func fail(code string, message string) int32 {
plugins/komoot/main.go:96:func fail(code string, message string) int32 {
plugins/strava/main.go:118:func fail(code string, message string) int32 {
```
  - Verificare Faza 2: `git grep -n --untracked 'func fail(' -- plugins db -> matched exactly plugins/hammerhead/main.go:178, plugins/komoot/main.go:96, and plugins/strava/main.go:118; git grep -n --untracked -w 'fail' -- plugins -> all callers are inside //go:build tinygo main.go files`

#### GO-27 — `CONFIRMED` (20-verify-04.md), severitate `info`
- **Locație:** `db/federation/undo.go:177-179,254-256`, `db/services/env/firms_ingestor.go:124-132`, `db/services/env/gfw_disturbance_scanner.go:52-60`
- **Notă verificator:** All four nil-callback wrappers have zero production callers and are referenced exclusively in unit tests; info severity with 0 dead-only removable lines per L1 rules. *(Quote check: PASS (db/federation/undo.go:177-179, db/services/env/firms_ingestor.go:124-132); Guards: Checked db/federation/undo.go:254-256 and db/services/env/gfw_disturbance_scanner.go:52-60 as well; production callers invoke undoFollow, undoLike, SyncFirmsActiveFiresWithBroadcast, and ScanDisturbanceTilesWithBroadcast directly)*
- **Citat verbatim:**
```text
// db/federation/undo.go:177-179
func processUnfollowActivity(app core.App, actor *core.Record, activity pub.Activity) error {
	return undoFollow(app, actor, activity, nil)
}

// db/services/env/firms_ingestor.go:124-132
func SyncFirmsActiveFires(ctx context.Context, app core.App, client *http.Client, feedURLs []string, now time.Time) (int, error) {
	return SyncFirmsActiveFiresWithBroadcast(ctx, app, client, feedURLs, now, nil)
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'processUnfollowActivity\|processUnlikeActivity\|SyncFirmsActiveFires\|ScanDisturbanceTiles' -- db plugins`
```text
db/federation/inbox_object_test.go:46:		{"follow", processUnfollowActivity},
db/federation/inbox_object_test.go:47:		{"like", processUnlikeActivity},
db/services/env/hazards_scanner_test.go:78:	count, err := env.SyncFirmsActiveFires(...)
db/services/env/hazards_scanner_test.go:140:	created, err := env.ScanDisturbanceTiles(...)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'processUnfollowActivity\|processUnlikeActivity\|SyncFirmsActiveFires\|ScanDisturbanceTiles' -- app web db plugins scripts -> matched definitions in undo.go:177,254, firms_ingestor.go:124, gfw_disturbance_scanner.go:52 and test-only callers in inbox_object_test.go:46,47 and hazards_scanner_test.go:78,140`

#### GO-28 — `CONFIRMED` (20-verify-04.md), severitate `info`
- **Locație:** `plugins/hammerhead/types.go:5`, `plugins/komoot/types.go:9`, `plugins/strava/types.go:5`, `plugins/sdk/sync.go:22-24`
- **Notă verificator:** The three unexported instanceRef aliases and sdk.BoolOption have zero callers across plugins and db. *(Quote check: PASS (plugins/hammerhead/types.go:5, plugins/sdk/sync.go:22-24); Guards: Checked plugins/hammerhead/types.go:5, plugins/komoot/types.go:9, plugins/strava/types.go:5, and plugins/sdk/sync.go:22-24; none are referenced anywhere in production or test code)*
- **Citat verbatim:**
```text
// plugins/hammerhead/types.go:5
type instanceRef = sdk.InstanceRef

// plugins/sdk/sync.go:22-24
func BoolOption(options map[string]any, key string, fallback bool) bool {
	return boolValue(options, key, fallback)
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'instanceRef' -- plugins && git grep -n --untracked -w 'BoolOption' -- plugins`
```text
plugins/hammerhead/types.go:5:type instanceRef = sdk.InstanceRef
plugins/komoot/types.go:9:type instanceRef = sdk.InstanceRef
plugins/strava/types.go:5:type instanceRef = sdk.InstanceRef
plugins/sdk/sync.go:22:func BoolOption(options map[string]any, key string, fallback bool) bool {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'instanceRef' -- plugins -> matched only hammerhead/types.go:5, komoot/types.go:9, strava/types.go:5; git grep -n --untracked -w 'BoolOption' -- plugins db -> matched only plugins/sdk/sync.go:22`

#### GO-29 — `CONFIRMED` (20-verify-04.md), severitate `info`
- **Locație:** `db/services/trailmerge/service.go:264-279`
- **Notă verificator:** deleteSource bool in trailmerge.CanMerge is never read in the function body, and permissions tests confirm source ownership is always enforced even when deleteSource is false. *(Quote check: PASS (db/services/trailmerge/service.go:264-279); Guards: Checked db/trail_merge_permissions_test.go:35-38, which loops deleteSource in [false, true] and asserts CanMerge returns false when source is owned by another actor regardless of deleteSource)*
- **Citat verbatim:**
```text
// db/services/trailmerge/service.go:264-279
func CanMerge(app core.App, actorID string, source *core.Record, target *core.Record, deleteSource bool) bool {
	if actorID == "" || source == nil || target == nil {
		return false
	}
	if source.Id == target.Id {
		return false
	}
	if !canEditTrail(app, target, actorID) {
		return false
	}
	if !canDeleteTrail(source, actorID) {
		return false
	}

	return true
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'CanMerge' -- db`
```text
db/routes/trail_merge_routes.go:76:		if !trailmerge.CanMerge(e.App, userActor.Id, source, target, request.Settings.Delete) {
db/services/trailmerge/service.go:203:		if !CanMerge(txApp, actor.Id, source, target, settings.Delete) {
db/services/trailmerge/service.go:264:func CanMerge(app core.App, actorID string, source *core.Record, target *core.Record, deleteSource bool) bool {
```
  - Verificare Faza 2: `git grep -n --untracked -w 'CanMerge' -- db app web plugins scripts -> matched trail_merge_routes.go:76, service.go:203,264, trail_merge_permissions_test.go:36, and trail_merge_shared_target_test.go:19`

#### GO-31 — `CONFIRMED` (20-verify-04.md), severitate `info`
- **Locație:** `db/routes/trail_leaderboard.go:20-34`, `db/services/env/mountain_weather.go:76-82`
- **Notă verificator:** Two separate packages duplicate the Europe/Bucharest loader with EET fallback; consolidating into a shared util helper with embedded tzdata is a clean info-level improvement. *(Quote check: PASS (db/routes/trail_leaderboard.go:25-34); Guards: Checked db/routes/trail_leaderboard.go:20-34 and db/services/env/mountain_weather.go:76-82; both load Europe/Bucharest with identical time.FixedZone("EET", 2*3600) fallback, and only trail_leaderboard.go imports _ "time/tzdata")*
- **Citat verbatim:**
```text
// db/routes/trail_leaderboard.go:25-34
func bucharestLocation() *time.Location {
	bucharestOnce.Do(func() {
		loc, err := time.LoadLocation("Europe/Bucharest")
		if err != nil {
			loc = time.FixedZone("EET", 2*3600)
		}
		bucharestZone = loc
	})
	return bucharestZone
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'Europe/Bucharest' -- db`
```text
db/routes/trail_leaderboard.go:27:		loc, err := time.LoadLocation("Europe/Bucharest")
db/services/env/mountain_weather.go:77:	loc, err := time.LoadLocation("Europe/Bucharest")
db/services/env/mountain_weather.go:367:		"%s?latitude=%.4f&longitude=%.4f&elevation=%.0f&...&timezone=Europe%%2FBucharest",
```
  - Verificare Faza 2: `git grep -n --untracked 'Europe/Bucharest' -- db plugins scripts -> matched db/routes/trail_leaderboard.go:27, db/services/env/mountain_weather.go:77 (plus URL query at 367 and test helpers)`

#### GO-32 — `CONFIRMED` (20-verify-04.md), severitate `info`
- **Locație:** `db/hooks/trail_reviews.go:155,163`, `db/services/trailmerge/service.go:1233,1294,1380,1434`
- **Notă verificator:** All six collection lookups use uncached FindCollectionByNameOrId instead of FindCachedCollectionByNameOrId, including inside the mergeExistingSummitLogs loop. *(Quote check: PASS (db/hooks/trail_reviews.go:155,163, db/services/trailmerge/service.go:1289-1294); Guards: Checked ResolveCommentVerification callers (db/hooks/trail_reviews.go:236 on comment hooks) and FindCachedCollectionByNameOrId usage across db/routes and db/hooks; service.go:1294 sits inside the for _, sourceLog := range logs loop)*
- **Citat verbatim:**
```text
// db/hooks/trail_reviews.go:155,163
		if actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors"); err == nil && actorsCol != nil {
...
	if logsCol, err := app.FindCollectionByNameOrId("summit_logs"); err != nil || logsCol == nil {

// db/services/trailmerge/service.go:1294
	for _, sourceLog := range logs {
...
		collection, err := ctx.App.FindCollectionByNameOrId("summit_logs")
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'FindCollectionByNameOrId' -- db/hooks/trail_reviews.go db/services/trailmerge/service.go`
```text
db/hooks/trail_reviews.go:155:		if actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors"); err == nil && actorsCol != nil {
db/hooks/trail_reviews.go:163:	if logsCol, err := app.FindCollectionByNameOrId("summit_logs"); err != nil || logsCol == nil {
db/services/trailmerge/service.go:1233:	collection, err := ctx.App.FindCollectionByNameOrId("summit_logs")
db/services/trailmerge/service.go:1294:		collection, err := ctx.App.FindCollectionByNameOrId("summit_logs")
db/services/trailmerg
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked 'FindCollectionByNameOrId' -- db/hooks/trail_reviews.go db/services/trailmerge/service.go -> matched all 6 cited lines (trail_reviews.go:155,163 and service.go:1233,1294,1380,1434)`

#### MAP-30 — `CONFIRMED` (20-verify-06.md), severitate `info`
- **Locație:** `app/lib/components/base/trail_map.dart:185-231`, `app/lib/components/base/trail_collection_map.dart:216-238`
- **Notă verificator:** Small 2-place MapOptions caching and Android composition mode boilerplate; info-level L6 simplification. *(Quote check: PASS (app/lib/components/base/trail_map.dart:185-190, 226-230; app/lib/components/base/trail_collection_map.dart:216-237); Guards: Inspected trail_map.dart:185-231 and trail_collection_map.dart:216-238; both cache _mapOptions keyed by _mapOptionsDisabled != widget.disabled with identical AndroidPlatformViewMode selection.)*
- **Citat verbatim:**
```text
// app/lib/components/base/trail_map.dart:185-190, 226-230
    if (_mapOptions == null || _mapOptionsDisabled != widget.disabled) {
      _mapOptionsDisabled = widget.disabled;
      _mapOptions = ml.MapOptions(
        ...
        androidTextureMode: widget.embedded,
        androidMode: widget.embedded
            ? ml.AndroidPlatformViewMode.tlhc_hc
            : ml.AndroidPlatformViewMode.hc,
      );
    }

// app/lib/components/base/trail_collection_map.dart:216-237
    if (_mapOptions == null || _mapOptionsDisabled != widget.disabled) {
      _mapOptionsDisabled = widget.disabled;
      _mapOptions = ml.MapOptions(
        ...
        androidTextureMode: widget.embedded,
        androidMode: widget.embedded
            ? ml.AndroidPlatformViewMode.tlhc_hc
            : ml.AndroidPlatformViewMode.hc,
      );
    }
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'AndroidPlatformViewMode.tlhc_hc' -- app/lib`
```text
app/lib/components/base/trail_collection_map.dart:235:            ? ml.AndroidPlatformViewMode.tlhc_hc
app/lib/components/base/trail_map.dart:228:            ? ml.AndroidPlatformViewMode.tlhc_hc
```
  - Verificare Faza 2: `git grep -n --untracked 'AndroidPlatformViewMode.tlhc_hc' -- app/lib -> trail_collection_map.dart:235 and trail_map.dart:228`

#### OPS-11 — `CONFIRMED` (20-verify-08.md), severitate `info`
- **Locație:** `db/main.go:45-49`
- **Notă verificator:** db/main.go:48 log.Fatal message directs operators to deploy/README, which does not exist in deploy/. *(Quote check: PASS (db/main.go:45-49); Guards: Checked deploy/ directory and repository root for any deploy/README* file.)*
- **Citat verbatim:**
```text
# db/main.go:45-49
	if len(encryptionKey) != 32 {
		// terminate if the encryption key is not set or is not exactly 32 bytes long,
		// as this is a requirement for PocketBase to function properly.
		log.Fatal("POCKETBASE_ENCRYPTION_KEY must be exactly 32 bytes long (see deploy/README)")
	}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `ls -la deploy/`
```text
Caddyfile
Dockerfile.db
Dockerfile.web
docker-compose.prod.yml
nginx.trasee.conf
```
  - Verificare Faza 2: `ls -la deploy/ -> Caddyfile, Dockerfile.db, Dockerfile.web, docker-compose.prod.yml, nginx.trasee.conf (no README or README.md); git grep -n --untracked 'deploy/README' -- . -> only db/main.go:48 (and plan doc).`

#### OPS-24 — `CONFIRMED` (20-verify-09.md), severitate `info`
- **Locație:** `db/go.mod:35-68`
- **Notă verificator:** db/go.mod has a third require block mixing direct dependencies and // indirect dependencies, tidyable with go mod tidy. *(Quote check: PASS (db/go.mod:42-46); Guards: Checked db/go.mod lines 1-68; purely cosmetic module formatting with no functional impact.)*
- **Citat verbatim:**
```text
# db/go.mod:42-46
	github.com/ganigeorgiev/fexpr v0.5.0 // indirect
	github.com/go-ap/activitypub v0.0.0-20250905102448-e9df599e4528
	github.com/go-fed/httpsig v1.1.0
	github.com/go-ozzo/ozzo-validation/v4 v4.3.0
	github.com/google/uuid v1.6.0 // indirect
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked '^require (' -- db/go.mod`
```text
db/go.mod:5:require (
db/go.mod:17:require (
db/go.mod:35:require (
```
  - Verificare Faza 2: `git grep -n --untracked '^require (' -- db/go.mod -> 3 matches at lines 5, 17, 35`

#### OPS-35 — `CONFIRMED` (20-verify-10.md), severitate `info`
- **Locație:** `app/analysis_options.yaml:1-14`, `.github/workflows/app_ci.yaml:44-45`
- **Notă verificator:** Confirmed app/analysis_options.yaml enables only package:flutter_lints/flutter.yaml plus riverpod_lint and CI runs --no-fatal-infos. Re-graded from medium to info per §6 (L6 suggestion). *(Quote check: PASS (app/analysis_options.yaml:1-14); Guards: app/analysis_options.yaml:1-14 and .github/workflows/app_ci.yaml:44-45. §3 notes style-only flutter analyze infos are ignored, and adding stricter linter rules is an L6 hygiene suggestion.)*
- **Citat verbatim:**
```text
# app/analysis_options.yaml:1-14
include: package:flutter_lints/flutter.yaml

analyzer:
  exclude:
    - "**/*.g.dart"
    - "**/*.freezed.dart"
    - "lib/i18n/app_localizations*.dart"
    - "vendor/**"
    - build/**
    - android/**
    - ios/**

plugins:
  riverpod_lint: ^3.1.3
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'unawaited_futures\|discarded_futures\|cancel_subscriptions\|close_sinks' -- app/analysis_options.yaml || echo '0 matches'`
```text
0 matches
```
  - Verificare Faza 2: `git grep -n --untracked 'unawaited_futures\|discarded_futures\|cancel_subscriptions\|close_sinks' -- app/analysis_options.yaml || echo '0 matches' -> 0 matches`

#### OPS-36 — `CONFIRMED` (20-verify-10.md), severitate `info`
- **Locație:** `fixtures/gpx-corpus/README.md:44-45`, `fixtures/gpx-corpus/README.md:195-196`
- **Notă verificator:** Confirmed stale paths/count in fixtures/gpx-corpus/README.md and absence of cross-language golden vectors beyond GPX and error envelopes. Re-graded from medium to info per §6 (L6 suggestion and doc tidy-up; §3 states Dart<->TS ports are deliberate). *(Quote check: PASS (fixtures/gpx-corpus/README.md:44-45, 195-196); Guards: fixtures/gpx-corpus/README.md:1-204, web/src/lib/emergency/, web/src/lib/navigation/, app/lib/util/emergency/, app/lib/util/navigation/. Multiple shared Dart/TS algorithm ports exist (gsm_viewshed, rescue_coordinates, salvamont_resolver, eta_calculator, off_trail_router, peak_finder_engine, etc.) with no shared golden fixtures; README still lists 12-dense-switchback as last and test/util/gpx_corpus_test.dart.)*
- **Citat verbatim:**
```text
# fixtures/gpx-corpus/README.md:44-45 & 195-196
└── 12-dense-switchback/
    └── ... (same three files)
# ...
5. Run both suites: `cd web && npx vitest run src/lib/models/gpx/gpx-corpus.test.ts` and (once
   34-04 lands) `cd app && flutter test test/util/gpx_corpus_test.dart`.
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `ls -d fixtures/gpx-corpus/*/ app/test/util/gpx/corpus_test.dart`
```text
app/test/util/gpx/corpus_test.dart
fixtures/gpx-corpus/01-two-point-segment/
...
fixtures/gpx-corpus/16-out-of-range-coordinates/
```
  - Cmd: `git grep -n --untracked 'fixtures/' -- app web db || echo '0 matches'`
```text
app/test/contract/error_envelope_contract_test.dart:11:  final fromApp = Directory('../contracts/fixtures');
app/test/contract/error_envelope_contract_test.dart:13:  final fromRoot = Directory('contracts/fixtures');
app/test/contract/error_envelope_contract_test.dart:16:    'contracts/fixtures directory not found from ${Directory.current.path}',
app/test/util/gpx/corpus_test.dart:17:final Directory _corpusRoot = Directory('../fixtures/gpx-corpus');
web/src/lib/models/gpx/gpx-corpus.test.ts:10:co
  ... (truncated)
```
  - Verificare Faza 2: `ls -d fixtures/gpx-corpus/*/ app/test/util/gpx/corpus_test.dart -> 16 fixture dirs (01-..16-) and app/test/util/gpx/corpus_test.dart; git grep -n --untracked 'fixtures/' -- app web db shows only contracts/fixtures, fixtures/gpx-corpus, app/test/fixtures/field/2026-11-21, and web/tests/playwright/fixtures/avatar.webp`

#### OPS-37 — `CONFIRMED` (20-verify-10.md), severitate `info`
- **Locație:** `contracts/fixtures/go_consent_required.json:1-11`, `contracts/fixtures/web_consent_required.json:1-17`, `contracts/fixtures/web_backend_unavailable.json:1-4`
- **Notă verificator:** Confirmed contracts/fixtures/ only pins error envelopes (with minor Go/Web schema differences) and lacks SSE, SOS, and X-Min-App-Version header fixtures. Re-graded from medium to info per §6 (L6 contract-expansion suggestion). *(Quote check: PASS (contracts/fixtures/go_consent_required.json:1-11, contracts/fixtures/web_consent_required.json:1-17); Guards: contracts/fixtures/*, db/routes/contract_fixtures_test.go, web/src/hooks.contract_fixtures.test.ts, app/test/contract/error_envelope_contract_test.dart. web_consent_required.json emits both details and legacy detail, web_backend_unavailable.json omits error, and no SSE/SOS/header fixtures exist.)*
- **Citat verbatim:**
```text
# contracts/fixtures/go_consent_required.json:1-11
{
  "code": "consent_required",
  "details": { "missing": ["privacy", "terms"] },
  "error": "consent_required",
  "message": "Required legal consents missing"
}
# contracts/fixtures/web_consent_required.json:1-17
{
  "error": "consent_required",
  "code": "consent_required",
  "message": "Required legal consents missing",
  "details": { "missing": ["privacy", "terms"] },
  "detail": { "missing": ["privacy", "terms"] }
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `ls contracts/fixtures/`
```text
go_already_exists.json
go_bad_request.json
go_conflict.json
go_consent_required.json
go_id_taken.json
go_rate_limited.json
go_session_revoked.json
web_backend_unavailable.json
web_bad_request.json
web_consent_required.json
web_method_not_allowed.json
web_not_found.json
web_session_revoked.json
```
  - Verificare Faza 2: `ls contracts/fixtures/ -> exact 13 go_*.json and web_*.json error envelope fixtures`

#### OPS-38 — `CONFIRMED` (20-verify-10.md), severitate `info`
- **Locație:** `scripts/dem_elevation.py:230-256`, `fixtures/gpx-corpus/README.md:111-116`
- **Notă verificator:** Confirmed simpler hysteresis accumulator in scripts/dem_elevation.py compared to the GPX corpus finalElevationGain algorithm. Re-graded from low to info per §6 (L6 alignment/test suggestion on an offline OSM script). *(Quote check: PASS (scripts/dem_elevation.py:230-248); Guards: scripts/dem_elevation.py:180-256 and fixtures/gpx-corpus/README.md:108-116. dem_elevation.py is used only by extract_romania_osm_trails.py on smoothed DEM-sampled OSM segments (not GPX track files), where it drops unconfirmed <5 m end-of-segment excursions instead of using the GPX finalElevationGain state machine.)*
- **Citat verbatim:**
```text
# scripts/dem_elevation.py:230-248
    # Hysteresis accumulation per segment matching Wanderer's 5m noise filter.
    gain = 0.0
    loss = 0.0
    for seg in enriched_segments:
        anchor: float | None = None
        for _, _, ele in seg:
            if ele is None:
                continue
            if anchor is None:
                anchor = ele
                continue
            diff = ele - anchor
            if diff >= threshold_z_m:
                gain += diff
                anchor = ele
            elif diff <= -threshold_z_m:
                loss += -diff
                anchor = ele
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'enrich_segments_with_elevation' -- scripts`
```text
scripts/dem_elevation.py:187:def enrich_segments_with_elevation(
scripts/extract_romania_osm_trails.py:32:from dem_elevation import DemTileCache, enrich_segments_with_elevation
scripts/extract_romania_osm_trails.py:710:    segments, ele_metrics = enrich_segments_with_elevation(segments_2d, dem)
```
  - Verificare Faza 2: `git grep -n --untracked 'enrich_segments_with_elevation' -- scripts -> scripts/dem_elevation.py:187 and scripts/extract_romania_osm_trails.py:32, 710`

#### PLAN-34 — `CONFIRMED` (20-verify-13.md), severitate `info`
- **Locație:** `app/lib/util/route/multi_day_stage_splitter.dart:90-126`
- **Notă verificator:** Verbatim quotes and grep match. Local adapter RidgeSunsetCalculator in multi_day_stage_splitter.dart creates naming confusion with ridge_sunset_calculator.dart and allocates DemTileGrid() per call when dem is null; appropriate as info L5 naming cleanup. *(Quote check: PASS (app/lib/util/route/multi_day_stage_splitter.dart:93-97,118-125); Guards: Checked app/lib/util/navigation/ridge_sunset_calculator.dart (exports top-level computeLocalRidgeSunset and RidgeSunsetResult, no RidgeSunsetCalculator class); checked route_weather_timeline_service.dart and trip_assistant_scorer.dart (both call computeLocalRidgeSunset directly despite [RidgeSunsetCalculator] docstrings))*
- **Citat verbatim:**
```text
// multi_day_stage_splitter.dart:93-97 & 118-125
class RidgeSunsetCalculator {
  const RidgeSunsetCalculator({
    this.dem,
    this.computeOverride,
  });
...
  return computeLocalRidgeSunset(
    dem ?? DemTileGrid(),
    lat,
    lon,
    eleM,
    refDate,
  );
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w 'RidgeSunsetCalculator' -- app/lib`
```text
app/lib/services/route_weather_timeline_service.dart:49:  /// Local/UTC ridge sunset timestamp computed offline via [RidgeSunsetCalculator].
app/lib/services/route_weather_timeline_service.dart:259:  /// and 100% offline fallback to [RidgeSunsetCalculator] (`CJ-7`, `DJ-9`).
app/lib/services/route_weather_timeline_service.dart:314:  /// with elevation, pace-shifted arrival clocks, and [RidgeSunsetCalculator]
app/lib/util/route/multi_day_stage_splitter.dart:93:class RidgeSunsetCalculator {
app/lib
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w 'RidgeSunsetCalculator' -- app web db plugins scripts .github Makefile -> 13 matches: adapter class + usage in multi_day_stage_splitter.dart:93,94,443,587, doc comments in route_weather_timeline_service.dart:49,259,314 and trip_assistant_scorer.dart:100,310, plus 4 test lines`

#### PLAN-35 — `CONFIRMED` (20-verify-13.md), severitate `info`
- **Locație:** `app/lib/components/route_planner/route_anchor_sheet.dart:122-131`
- **Notă verificator:** Verbatim quote confirmed at lines 122-131. Replacing => { ... } with a block body (_) { ... } avoids allocating a temporary set literal; severity info per rubric. *(Quote check: PASS (app/lib/components/route_planner/route_anchor_sheet.dart:122-131); Guards: Checked TabBar.onTap signature (void Function(int)?); the arrow + set-literal evaluates the collection-if and calls _sheetController.animateTo(...) before discarding the constructed Set<Set<Future<void>>>, so behavior still works and this is a pure L6 style cleanup)*
- **Citat verbatim:**
```text
// route_anchor_sheet.dart:122-131
onTap: (_) => {
  if (_sheetController.size == sheetMinSize)
    {
      _sheetController.animateTo(
        sheetMaxSize,
        duration: Duration(milliseconds: 250),
        curve: Curves.easeOut,
      ),
    },
},
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked 'onTap: (_) => {' -- app/lib/components/route_planner/route_anchor_sheet.dart`
```text
app/lib/components/route_planner/route_anchor_sheet.dart:122:                      onTap: (_) => {
```
  - Verificare Faza 2: `git grep -n --untracked 'onTap: (_) => {' -- app/lib/components/route_planner/route_anchor_sheet.dart -> 1 match at line 122`

#### WEB-25 — `CONFIRMED` (20-verify-18.md), severitate `info`
- **Locație:** `web/src/lib/live/live_client.ts:1-22`, `web/src/lib/live/live_client.ts:68-123`, `web/src/lib/live/live_client.ts:296-452`, `web/src/lib/live/live_client.ts:946`, `web/src/lib/live/live_client.ts:1115-1156`, `web/src/lib/live/live_client.ts:1571`
- **Notă verificator:** All 6 helper functions and 10 types have zero external imports outside live_client.ts, so dropping unnecessary export modifiers (especially on the 6 internal functions) is a safe L6 tidy-up. *(Quote check: PASS (web/src/lib/live/live_client.ts:296, 328, 389); Guards: Checked all exported functions and types in live_client.ts across web/src and web/tests; all 16 symbols are only referenced inside live_client.ts (note several of the 10 types appear in signatures of other exported symbols in live_client.ts))*
- **Citat verbatim:**
```text
export function quantizeMeter1(value: number): number {
...
export function generateRandomDeviceToken(): string {
...
export function recordLocalReportVote(reportId: string, vote: ReportVoteType): void {
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `for sym in quantizeMeter1 generateRandomDeviceToken recordLocalReportVote normalizeReportDto normalizeGroupMemberDto normalizeGroupSessionDto; do echo "=== $sym ==="; git grep -n --untracked -w "$sym" -- web/src; done`
```text
All 6 functions are called only inside live_client.ts; 0 external or test callers.
```
  - Verificare Faza 2: `git grep -n --untracked -w '<sym>' -- web/ for all 6 functions and all 18 exported types -> the 6 functions (quantizeMeter1, generateRandomDeviceToken, recordLocalReportVote, normalizeReportDto, normalizeGroupMemberDto, normalizeGroupSessionDto) and 10 types (TemporaryReportCategory, PermanentLandmarkCategory, ReportKind, ReportConditionStatus, SosStatus, TrailLiveSummaryDto, SavedGroupSession, ReportCategoryMeta, WebPushSubscribeResult, LiveStreamCallbacks) matched only inside live_client.ts`

#### WEB-26 — `CONFIRMED` (20-verify-18.md), severitate `info`
- **Locație:** `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:2654-2729`, `web/src/routes/trail/edit/[id]/+page.svelte:536-551`
- **Notă verificator:** Commented-out code in trail/edit/[id]/+page.svelte can be removed cleanly, and __wandererNavTest is attached unconditionally in production builds (requires checking E2E build config before gating). Appropriate info/L6 tidy-up. *(Quote check: PASS (web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:2654-2658; web/src/routes/trail/edit/[id]/+page.svelte:536-539); Guards: Checked navigate/+page.svelte:2653-2729, 2788-2790 and trail/edit/[id]/+page.svelte:536-551, 651, 862, 927; all four commented-out blocks exist as claimed and __wandererNavTest is unconditionally attached whenever window is defined)*
- **Citat verbatim:**
```text
// navigate/+page.svelte:2654-2658
if (typeof window !== "undefined") {
    (window as unknown as Record<string, unknown>).__wandererNavTest = {
        getMap: () => map,
        pushFix: (fix: NavFixInput) => handleGpsFix(fix),
// trail/edit/[id]/+page.svelte:536-539
// const log = new SummitLog(parseResult.trail.date as string, {
//     distance: $formData.distance,
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked '__wandererNavTest' -- web/`
```text
Matched only in navigate/+page.svelte (2655, 2789) and E2E tests.
```
  - Verificare Faza 2: `git grep -n --untracked '__wandererNavTest' -- web/ -> matched navigate/+page.svelte:2655, 2789 and Playwright specs (perf-phase4-web-maplibre.spec.ts, trail-live-navigation.spec.ts, trail-waze-sos-live.spec.ts, terrain-solar-peaks.spec.ts)`

#### XDEAD-23 — `CONFIRMED` (20-verify-20.md), severitate `info`
- **Locație:** `app/lib/theme/theme.dart:9`, `app/lib/main.dart:1075-1078`
- **Notă verificator:** Verbatim quote and grep proof confirm AppTheme.lightTheme has zero production callers and is used purely as a test fixture across 8+ widget/unit tests. Info-level observation; 0 removable lines. *(Quote check: PASS (app/lib/theme/theme.dart:8-9, app/lib/main.dart:1075-1078); Guards: Verified main.dart:1075 calls AppTheme.createTheme(Brightness.light, sunMode: sunMode) directly rather than AppTheme.lightTheme, while darkTheme and sunTheme remain on AppTheme.)*
- **Citat verbatim:**
```text
class AppTheme {
  static ThemeData get lightTheme => createTheme(Brightness.light);
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w lightTheme -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
app/lib/theme/theme.dart:9:  static ThemeData get lightTheme => createTheme(Brightness.light);
app/test/components/map/map_layers_sheet_max_overlays_test.dart:69:            theme: AppTheme.lightTheme,
app/test/components/navigation/airplane_battery_tip_banner_test.dart:9:    theme: AppTheme.lightTheme,
app/test/components/navigation/hold_to_finish_button_test.dart:38:      theme: AppTheme.lightTheme,
app/test/components/navigation/peak_finder_sheet_test.dart:216:              theme: AppTheme.li
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w lightTheme -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 18 matches: app/lib/theme/theme.dart:9 (definition) and 17 test usages across 8 files in app/test/ (map_layers_sheet_max_overlays_test.dart, airplane_battery_tip_banner_test.dart, hold_to_finish_button_test.dart, peak_finder_sheet_test.dart, elevation_profile_scrub_sync_test.dart, trail_sticky_cta_bar_test.dart, massif_delta_sync_test.dart, massif_offline_pack_service_test.dart, outdoor_tokens_test.dart).`

#### XDEAD-25 — `CONFIRMED` (20-verify-20.md), severitate `info`
- **Locație:** `db/services/live/rate_limiter.go:226-235`, `db/services/live/vapid_push.go:75-78`
- **Notă verificator:** Both exports live in production .go files and have only *_test.go callers. Severity is info because GenerateTestSubscriberKeys is an explicit cross-package test helper for package routes tests; 0 removable lines. *(Quote check: PASS (db/services/live/rate_limiter.go:226-235, db/services/live/vapid_push.go:75-78); Guards: Checked Go package declarations: db/routes/*_test.go are in package routes, which cannot import symbols from db/services/live/*_test.go; GenerateTestSubscriberKeys is intentionally exported in package live for cross-package route tests. device_identity_test.go is in package live.)*
- **Citat verbatim:**
```text
// TotalTrackedKeys returns the total active keys across all shards.
func (l *SlidingWindowLimiter) TotalTrackedKeys() int {
	total := 0
	for i := range l.shards {
		l.shards[i].mu.Lock()
		total += len(l.shards[i].buckets)
		l.shards[i].mu.Unlock()
	}
	return total
}
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -w TotalTrackedKeys -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
db/services/live/device_identity_test.go:152:	if got := lim.TotalTrackedKeys(); got > maxTrackedDevicesTotal {
db/services/live/rate_limiter.go:226:// TotalTrackedKeys returns the total active keys across all shards.
db/services/live/rate_limiter.go:227:func (l *SlidingWindowLimiter) TotalTrackedKeys() int {
db/services/live/rate_limiter_test.go:164:	if got := lim.TotalTrackedKeys(); got != 0 {
db/services/live/rate_limiter_test.go:165:		t.Fatalf("TotalTrackedKeys after full refund = %d, want 0"
  ... (truncated)
```
  - Cmd: `git grep -n --untracked -w GenerateTestSubscriberKeys -- app web db plugins scripts Makefile .github contracts fixtures deploy`
```text
db/routes/trail_live_body_cap_test.go:171:	_, subPub, err := live.GenerateTestSubscriberKeys()
db/routes/trail_live_public_test.go:117:	_, subPub, err := live.GenerateTestSubscriberKeys()
db/routes/trail_live_push_test.go:492:	_, subPub, err := live.GenerateTestSubscriberKeys()
db/services/live/vapid_push.go:75:// GenerateTestSubscriberKeys generates a valid base64url P-256 keypair for unit tests.
db/services/live/vapid_push.go:76:func GenerateTestSubscriberKeys() (privateKey, publicKey string, 
  ... (truncated)
```
  - Verificare Faza 2: `git grep -n --untracked -w TotalTrackedKeys -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 5 matches (rate_limiter.go:226,227, device_identity_test.go:152, rate_limiter_test.go:164,165). git grep -n --untracked -w GenerateTestSubscriberKeys -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 9 matches (vapid_push.go:75,76, vapid_push_test.go:93,179, db/routes/trail_live_body_cap_test.go:171,173, trail_live_public_test.go:117,119, trail_live_push_test.go:492,494).`

#### XDUP-18 — `PARTLY` (20-verify-21.md), severitate `info`
- **Locație:** `app/lib/services/sos/sos_sender.dart:115,447-460`, `app/lib/services/trail_live_service.dart:1110-1113`, `web/src/lib/live/live_client.ts:807`, `web/src/lib/emergency/sos_actions.ts:119`, `db/routes/trail_live.go:994-996`
- **Parte exclusă la verificare:** Drop the claim that SOS_ATTEMPT_MAX_AGE_MS (10 min) or Dart's stale 6 h comments cause packet-age/6 h expiry contract drift at runtime; owner SOS is never expired by Dart or Go, and SOS_ATTEMPT_MAX_AGE_MS is an unrelated UI modal retry-ID reuse window.
- **Notă verificator:** Only the stale '6 h' comments in trail_live_service.dart:1111 / sos_sender.dart:464 and the intentional/tested 12 s (web) vs 20 s (Dart) request timeout difference exist; no SOS is dropped or expired at 6 h or 10 min. *(Quote check: PASS (app/lib/services/sos/sos_sender.dart:115; app/lib/services/trail_live_service.dart:1110-1113; web/src/lib/live/live_client.ts:807; web/src/lib/emergency/sos_actions.ts:119; db/routes/trail_live.go:994-996); Guards: Checked sos_sender.dart:447,580-617 (never rejects locally at 6 h), sos_crypto_and_outbox.dart:319-321 (notes server no longer expires alerts by itself), sos_actions.test.ts:421-442 (SOS_ATTEMPT_MAX_AGE_MS is browser sessionStorage modal retry ID reuse TTL), and live_client_sos_timeout.test.ts:93 (asserts 12_000 ms web timeout).)*
- **Citat verbatim:**
```text
// app/lib/services/sos/sos_sender.dart:115 & app/lib/services/trail_live_service.dart:1110-1113
  this.requestTimeout = const Duration(seconds: 20),
...
      // Age measured entirely on this phone's clock (retries only); the
      // server answers `expired` above 6 h. Absent on the first attempt.
      if (packetAgeSec != null && packetAgeSec > 0)
        'packetAgeSec': packetAgeSec,

// web/src/lib/live/live_client.ts:807 & web/src/lib/emergency/sos_actions.ts:119
export const SOS_REQUEST_TIMEOUT_MS = 12_000;
export const SOS_ATTEMPT_MAX_AGE_MS = 10 * 60_000;

// db/routes/trail_live.go:994-996
	// PacketAgeSec is ignored for owner creates (an owner SOS is never rejected
	// for age); only relay uploads are refused when it exceeds 24 h.
	PacketAgeSec *int64 `json:"packetAgeSec"`
```
- **Dovadă (comandă + rezultat verificat):**
  - Cmd: `git grep -n --untracked -E 'SOS_REQUEST_TIMEOUT_MS|SOS_ATTEMPT_MAX_AGE_MS|PacketAgeSec|packetAgeSec' -- app/lib web/src db`
```text
Verified `sos_sender.dart` (`20s` timeout + `server.status == 'expired'`), `trail_live_service.dart:1110` (`6 h` comment), `live_client.ts:807` (`12_000ms`), `sos_actions.ts:119` (`10 * 60_000ms`), and `trail_live.go:994-996` (owner `PacketAgeSec` ignored; relay cutoff 24h).
```
  - Verificare Faza 2: `git grep -n --untracked -E 'SOS_REQUEST_TIMEOUT_MS|SOS_ATTEMPT_MAX_AGE_MS|PacketAgeSec|packetAgeSec' -- app/lib web/src db -> confirmed 20 s vs 12 s timeout, 10 min SOS_ATTEMPT_MAX_AGE_MS in sos_actions.ts:119, 6 h comments in trail_live_service.dart:1111 and sos_sender.dart:464, and Go 24 h relay-only PacketAgeSec in trail_live.go:994-996 and trail_live_sos_tombstone.go:17,20`

## 4. Cod mort (L1 & `X-DEAD`)

### Rezumat sweep global `X-DEAD` (fișiere de producție necomise)
- **Fișiere scanate:** `217` fișiere noi/modificate în `git status --porcelain` (`.dart`, `.ts`, `.svelte`, `.go`, `.py`, excluzând testele, fișierele generate, `vendor/`, `db/migrations/`).
- **Simboluri publice verificate:** `1.676` (`1.175` top-level + `501` membri publici Dart adăugați) + `1` câmp privat write-only (`OfflineVoiceCoach._activeLanguage`).
- **Active (live):** `1.609` simboluri. **Ne-active:** `68` (`20 dead`, `1 write-only`, `47 test-only`, `0 flag-dead` în afara `kTerrain3dSupported` care este intenționat conform `DI-13`).

### 4.1 Cod mort, write-only și flag-dead (eliminabil în producție)

| ID | Simbol / Element | Fișier:linii | Clasă | Linii eliminabile | Note / Acțiune |
|---|---|---|---|---:|---|
| **MAP-09** | offlineIncludeHighlights toggle and MassifOfflinePackService.downloadHighlights are write-only / unwired | `app/lib/services/massif_offline_pack_service.dart:397` (+4) | `write-only` | 13 | Wire a real highlights-cache fetcher into MassifOfflinePackService.downloadHighlights at both production instantiation sites (settings_offline_regions_screen.dart:1414 and trail_getting_there_card.dart:103), or remove the dead toggle until highlights offline caching exists. |
| **MAP-11** | withTerrain is flag-dead in production because mapStyleJson gates it behind kTerrain3dSupported == false | `app/lib/provider/map_style_json_provider.dart:147-156` (+2) | `flag-dead` | 0 | Remove the outer `if (kTerrain3dSupported)` guard in `map_style_json_provider.dart` (watching `map3dProvider` directly so `withTerrain(..., terrainSupported: kTerrain3dSupported)` applies the 2.5D hillshade exaggeration when 3D mode is enabled), or remove `withTerrain` if hillshade exaggeration is unwanted. |
| **OPS-04** | Dead asset directory `assets/images/carpathians/` (~2.18 MB) bundled in `app/pubspec.yaml` | `app/pubspec.yaml:95-100` | `dead` | 1 | Remove `- assets/images/carpathians/` from `app/pubspec.yaml` and delete `app/assets/images/carpathians/` if curated photos are served from PocketBase. |
| **OPS-10** | Dead/drifted reverse proxy config `deploy/nginx.trasee.conf` alongside canonical `deploy/Caddyfile` | `deploy/nginx.trasee.conf:24-36` (+1) | `dead` | 89 | Delete `deploy/nginx.trasee.conf` if Caddy is canonical, or align it with `deploy/Caddyfile` (disable `ssl_early_data`, add `real_ip_header CF-Connecting-IP`, add `X-Min-App-Version`). |
| **XDEAD-01** | dead: NavLiveSyncController.resetWatchEta is never called, leaving watch ETA extensions stale across group sessions | `app/lib/services/navigation/nav_live_sync_controller.dart:461-467` (+1) | `dead` | 0 | Call _liveSync.resetWatchEta() inside _handleLeaveGroup (navigation_screen.dart:3014) and when groupSession transitions to null or watch link revocation occurs. |
| **CORE-06** | Dead 989-line iconsMap (987 Material Icons entries) in app/lib/theme/icons.dart | `app/lib/theme/icons.dart:4-992` | `dead` | 989 | Delete `iconsMap` (lines 4-992) and remove the unused `package:flutter/material.dart` import if no longer needed after splitting `icons.dart`. |
| **CORE-16** | 49 dead ARB keys in app_en.arb and app_ro.arb have zero usages in app/lib or app/test | `app/lib/i18n/app_en.arb:7` (+13) | `dead` | 517 | Remove the 49 unused keys (and their `@` metadata blocks) from `app_en.arb`, `app_ro.arb`, and sibling `.arb` files, then regenerate `app_localizations*.dart`. |
| **CORE-17** | Dead provider listSearchProvider and ListSearchState with zero callers | `app/lib/provider/list/list_search_provider.dart:13-86` | `dead` | 86 | Delete `app/lib/provider/list/list_search_provider.dart` and its generated `.freezed.dart`/`.g.dart` artifacts. |
| **CORE-18** | Route screen LibraryScreen is unreachable in production (test-only wrapper) | `app/lib/routes/library_screen.dart:13-100` (+1) | `dead` | 100 | Update `library_screen_guest_section_test.dart` to mount `LibraryTrailList(segment: LibrarySegment.all)` directly (or `SavedScreen(initialTab: 'mine')`), then delete `app/lib/routes/library_screen.dart`. |
| **CORE-19** | Dead enum NotificationType in app/lib/models/settings.dart | `app/lib/models/settings.dart:39-58` (+1) | `dead` | 20 | Remove `NotificationType` from `app/lib/models/settings.dart` (no generated code depends on it). |
| **CORE-20** | Test-only helper formatSpeed in app/lib/util/format.dart | `app/lib/util/format.dart:84-95` | `dead` | 12 | Remove `formatSpeed` from `app/lib/util/format.dart` and the `formatSpeed` test group from `app/test/util/format_test.dart`. |
| **GO-22** | dead: ComputePolyline in db/util/polyline.go has zero callers | `db/util/polyline.go:175-181` | `dead` | 7 | Delete ComputePolyline from db/util/polyline.go. |
| **GO-23** | dead: GenerateHTML in db/util/email_templates.go has zero callers | `db/util/email_templates.go:63-65` | `dead` | 3 | Delete GenerateHTML from db/util/email_templates.go. |
| **GO-24** | dead: ValidateConnectorStorageRedirect and TrackTransferPlan in db/pluginsystem/ | `db/pluginsystem/policy.go:226-229` (+1) | `dead` | 8 | Remove ValidateConnectorStorageRedirect from db/pluginsystem/policy.go and TrackTransferPlan from db/pluginsystem/protocol.go. |
| **GO-25** | dead: prepareRemoteTrailMedia and prepareRemoteListMedia in db/routes/remote_media_prefetch.go | `db/routes/remote_media_prefetch.go:123-126` (+1) | `dead` | 9 | Delete prepareRemoteTrailMedia and prepareRemoteListMedia from db/routes/remote_media_prefetch.go. |
| **GO-26** | dead: categoryIDForActivityType in importer.go; test-only categoryIDForImport and CategoryFromProviderMapping | `db/plugins/importer/importer.go:935-937` (+2) | `dead` | 3 | Delete categoryIDForActivityType, and inline CategoryTargetForImport / CategoryTargetFromProviderMapping in importer_test.go so categoryIDForImport and CategoryFromProviderMapping can be removed. |
| **MAP-12** | lerpBearingShortestArc in trail_flyover_controller.dart is dead code | `app/lib/util/map/trail_flyover_controller.dart:31-38` (+1) | `dead` | 8 | suprapus parțial cu `XDEAD-13` |
| **NAV-15** | Write-only callback onSelectOffTrailMode wired through NavigationScreen -> NavStatsSheet -> NavStatusStrip and never read | `app/lib/routes/navigation_screen.dart:5251` (+2) | `write-only` | 9 | Remove `onSelectOffTrailMode` from `NavStatusStrip`, `NavStatsSheet`, `NavigationScreen`, and the three widget test constructors. |
| **NAV-16** | Dead provider gpsHealthListenableProvider defaults to null and has zero override sites | `app/lib/components/navigation/gps_diagnostics_sheet.dart:13-15,162-165` (+1) | `dead` | 6 | Remove `gpsHealthListenableProvider` and read `widget.snapshotListenable` / `gpsHealthListenable` directly. |
| **NAV-17** | Dead constructor parameters on NavButtonRow (showingElevation, statsProviderInstance, onTogglePause, onToggleElevation) are never read in build | `app/lib/components/navigation/nav_button_row.dart:102-125` (+1) | `dead` | 15 | Remove the 4 unused parameters from `NavButtonRow` and drop the unneeded `ListenableBuilder(listenable: _sheetElevationToggle)` around `NavButtonRow` in `navigation_screen.dart:5289-5305`. |
| **NAV-18** | Dead TraceletPositionSource.isMovingStream keeps a broadcast StreamController and speedMotion subscription active with zero listeners | `app/lib/services/tracelet_position_source.dart:63,88-90,483-499` | `dead` | 15 | Delete `isMovingStream`, `_movingController`, `_onSpeedMotionChange`, and the `onSpeedMotionChange` subscription (`_motionSub`) from `TraceletPositionSource`. |
| **NAV-19** | Dead empty class NavLockScreenSnapshot left in nav_lock_screen_presenter.dart | `app/lib/services/navigation/nav_lock_screen_presenter.dart:13-15` | `dead` | 3 | Delete `NavLockScreenSnapshot`. |
| **OPS-01** | Dead dependency `flutter_rotation_sensor` still in `app/pubspec.yaml` and iOS Podfile.lock | `app/pubspec.yaml:31-31` (+1) | `dead` | 1 | Remove `flutter_rotation_sensor: ^0.2.0` from `app/pubspec.yaml` and regenerate lockfiles (`flutter pub get` / `pod install` by owner). |
| **OPS-02** | Dead dependency `latlong2` in `app/pubspec.yaml` | `app/pubspec.yaml:48-48` | `dead` | 1 | Remove `latlong2: ^0.9.1` from `app/pubspec.yaml`. |
| **OPS-03** | Dead devDependency `json_to_arb` in `app/pubspec.yaml` | `app/pubspec.yaml:87-87` | `dead` | 1 | Remove `json_to_arb: ^0.1.14` from `app/pubspec.yaml` dev_dependencies. |
| **OPS-05** | Dead dependency `canvg` in `web/package.json` | `web/package.json:67-67` (+1) | `dead` | 1 | Remove `canvg` from `web/package.json` `dependencies`. |
| **OPS-06** | Dead/redundant dependencies `instead`, `@tiptap/extension-heading`, and `@tiptap/pm` in `web/package.json` | `web/package.json:52-57` (+1) | `dead` | 2 | Remove `instead`, `@tiptap/extension-heading`, and `@tiptap/pm` from `web/package.json` `dependencies`. |
| **OPS-07** | Dead runtime dependency `@types/chart.js` in `web/package.json` | `web/package.json:61-61` (+1) | `dead` | 1 | Remove `@types/chart.js` from `web/package.json`. |
| **OPS-08** | Dead constant `SKADI_URL_TEMPLATE` in `scripts/dem_elevation.py` | `scripts/dem_elevation.py:28-31` (+1) | `dead` | 4 | Either format `SKADI_URL_TEMPLATE.format(...)` inside `tile_url()` or remove `SKADI_URL_TEMPLATE`. |
| **OPS-09** | Dead helper `fetch_trails_needing_photos` in `scripts/enrich_trail_photos_commons.py` | `scripts/enrich_trail_photos_commons.py:551-559` | `dead` | 9 | Remove `fetch_trails_needing_photos` or call it from `main()`. |
| **PLAN-22** | MultiDayPlanStore is write-only in production: loadAll (external) and delete have zero app/lib callers | `app/lib/util/route/multi_day_plan_store.dart:21-73` (+1) | `write-only` | 10 | Either surface saved plans with delete/open actions in MultiDayPlannerScreen or Me/Library, or remove MultiDayPlanStore if GPX file export was the intended output. |
| **PLAN-23** | PlannerPoiOverlay composite widget is test-only | `app/lib/components/route_planner/planner_poi_overlay.dart:10-55` | `dead` | 48 | Delete PlannerPoiOverlay and test PlannerPoiFilterBar and PlannerPoiMiniCard directly in planner_poi_service_test.dart. |
| **PLAN-24** | TripAssistantQuery.userLat and userLon are dead (unread) fields | `app/lib/util/route/trip_assistant_scorer.dart:26-27` (+1) | `dead` | 4 | Remove userLat/userLon from TripAssistantQuery or implement proximity preference scoring when provided. |
| **PLAN-25** | snapShapeToRoads wrapper in planner_handoff.dart is test-only | `app/lib/util/route/planner_handoff.dart:239-252` | `dead` | 14 | Remove snapShapeToRoads and update planner_handoff_test.dart to call snapShapeToRoadsResult. |
| **PLAN-26** | TrackPositionMatcher.update is test-only | `app/lib/util/route/track_position_matcher.dart:166-188` | `dead` | 23 | Remove TrackPositionMatcher.update and port track_position_matcher_test.dart to matchDetailed. |
| **PLAN-27** | RouteAnchorsState.canCloseLoop getter is dead | `app/lib/provider/route_anchor_provider.dart:81` | `dead` | 3 | Either delete RouteAnchorsState.canCloseLoop or use routeState.canCloseLoop in RouteAnchorListTab. |
| **PLAN-28** | RouteTypedSpan.maxGradePct is write-only in production (test-only) | `app/lib/util/route/route_surface_waytype_analyzer.dart:70-80` (+1) | `write-only` | 8 | Remove maxGradePct from RouteTypedSpan (or consume it in RouteIntelligenceAnalyzer/UI if intended for steep-span display). |
| **PLAN-29** | PlannerPoiService._loadBundledAssets catch retry branch is dead (unreachable) | `app/lib/services/planner_poi_service.dart:338-350` (+2) | `dead` | 5 | Have _loadSalvamontAsset and _loadPeaksAsset return bool (loaded successfully), set _bundledLoaded = salvamontOk && peaksOk, or remove the dead catch block. |
| **SAFE-10** | SosSignalCard.elevationM is write-only (passed by SosTriggerDialog, never read in _SosSignalCardState) | `app/lib/components/navigation/sos_signal_card.dart:43-53` (+1) | `write-only` | 3 | Remove the unused `elevationM` field from `SosSignalCard` (and its argument in `sos_banner_and_dialog.dart:285`), or pass it through if `findBestGsm112SignalSpot` needs a fallback elevation when DEM is absent. |
| **SAFE-11** | SosRadioRouter.register, unregister, _override, and _airSubs are dead; _air StreamController also has no dispose | `app/lib/services/sos/sos_radio.dart:31-75` | `dead` | 18 | Remove `SosRadioRouter` (point `sosRadioProvider` directly at `sosBleBroadcasterProvider` implementing `SosRadio` & `SosRadioHealth`) or add `dispose()` if override support is still planned. |
| **SAFE-12** | BleMeshEngine constructor callbacks (onGroupPosCallback, onSosAlertCallback, onSosAckCallback, onSosResolvedCallback) are dead | `app/lib/services/ble/ble_mesh_engine.dart:143-146` (+1) | `dead` | 12 | Delete the 4 dead callback fields, constructor parameters, and `.call(decoded)` invocations in `BleMeshEngine`. |
| **SAFE-13** | BleMeshEngine.radioModeListenable, sosPowerPhaseListenable, and clearLocalSosAlert are dead | `app/lib/services/ble/ble_mesh_engine.dart:274-277` (+1) | `dead` | 13 | Remove `radioModeListenable`, `sosPowerPhaseListenable`, and `clearLocalSosAlert` from `BleMeshEngine`. |
| **SAFE-14** | MountainMotionEventKind.battery handler is dead on the Android/iOS native bridge (never emitted by either plugin) | `app/lib/services/power/mountain_motion_channel.dart:7-14` (+2) | `dead` | 12 | Either emit battery-change events from `MountainMotionPlugin.kt`/`MountainMotionPlugin.swift` if push updates are desired, or remove `MountainMotionEventKind.battery` and its switch branch. |
| **SAFE-15** | SosSender.isStillActiveOnServer is dead (superseded by serverStatusOf) | `app/lib/services/sos/sos_sender.dart:725-726` | `dead` | 2 | Remove `isStillActiveOnServer` and update the doc comment on `serverStatusOf`. |
| **SAFE-16** | IncomingSosSource.sse enum variant is dead (never constructed anywhere) | `app/lib/services/sos/incoming_sos_bus.dart:18-20` | `dead` | 0 | Remove `sse` from `IncomingSosSource` until an actual SSE-only consumer distinction exists. |
| **SAFE-17** | SosOriginCredentials.verifyPreimage, verifyBytes, and clientSosIdBytes are dead; sosSecretBytes and sosClaimHashBytes are test-only | `app/lib/services/ble/sos_crypto_and_outbox.dart:212-214` (+1) | `dead` | 9 | Delete `verifyPreimage`, `verifyBytes`, `clientSosIdBytes` / `_clientSosIdBytes`; optionally annotate `sosSecretBytes`/`sosClaimHashBytes` `@visibleForTesting` or decode via `tryHexToBytes` in the test. |
| **SAFE-18** | RescueCoordinatesAndSignalCard is test-only and silently drops its trailPoints parameter | `app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:375-420` | `dead` | 2 | Update `sos_112_and_waze_photo_test.dart` to construct `SosHereCard` directly and delete `RescueCoordinatesAndSignalCard`. |
| **SAFE-21** | BleSosResolvedPacket.statusCancelled constant is dead (never constructed in app/lib or app/test) | `app/lib/services/ble/ble_mesh_protocol.dart:958-960` | `dead` | 1 | Either pass `statusCancelled` on self-cancel in `_broadcastResolvedPacket` (if rescuers distinguish cancel vs resolved) or document `0x02` as reserved. |
| **TRAIL-28** | PostTourHighlightScanner.prepareUploadBytes is dead code; selectPhotosInTourWindow and isPhotoBytesInTourWindow are test-only | `app/lib/util/tour/post_tour_highlight_scanner.dart:80-82` (+1) | `dead` | 3 | aceeași cauză cu `XDEAD-15` |
| **WEB-22** | Dead: Six unused Svelte components with zero references across the repository | `web/src/lib/components/profile/activity_card.svelte:1-135` (+5) | `dead` | 451 | Delete these six unreferenced Svelte components. |
| **WEB-24** | Dead: Nine unused store exports and dead TrailTag class with zero external callers | `web/src/lib/stores/trail_store.ts:193` (+9) | `dead` | 95 | include `XDEAD-10` |
| **XDEAD-02** | test-only / dead: Massif incremental delta-sync API (MassifDeltaPlan, computeMassifDeltaPlan, syncMassifDelta, hasChanges) is never wired to production UI | `app/lib/services/massif_offline_pack_service.dart:222-237` (+2) | `dead` | 1 | aceeași cauză cu `MAP-10` (`syncMassifDelta`) |
| **XDEAD-04** | dead: Four BLE mesh GATT UUID/ServiceData constants in ble_mesh_engine.dart have zero Dart references | `app/lib/services/ble/ble_mesh_engine.dart:25-29` | `dead` | 5 | extinde zona `ble_mesh_engine.dart` (`SAFE-12`/`13`) |
| **XDEAD-05** | dead + write-only: OfflineVoiceCoach.activeLanguage is dead and _activeLanguage is write-only | `app/lib/services/navigation/offline_voice_coach.dart:101-106` (+1) | `write-only` | 5 | Delete _activeLanguage and activeLanguage from OfflineVoiceCoach. |
| **XDEAD-06** | dead: GpsHealthWatchdog.onStepsDelta is never called in production or tests | `app/lib/util/navigation/gps_health_watchdog.dart:230-233` | `dead` | 4 | Delete onStepsDelta; onRejectedFix already handles recentStepsDelta directly. |
| **XDEAD-07** | dead: NavigationScreenState.gpsHealthNotifier getter is unused because callers read _gpsWatchdog.snapshotNotifier directly | `app/lib/routes/navigation_screen.dart:455-457` | `dead` | 2 | Delete gpsHealthNotifier. |
| **XDEAD-09** | dead + test-only: LiveMemoryStore.ActiveRespondersMap is completely dead; PresenceCount is test-only | `db/services/live/memory_store.go:1057-1070` (+1) | `dead` | 14 | Delete ActiveRespondersMap from LiveMemoryStore; keep PresenceCount as a test helper (or move to test file in package live). |
| **XDEAD-10** | dead: Exported Svelte store editTrail in trail_store.ts is never imported or referenced | `web/src/lib/stores/trail_store.ts:191-193` | `dead` | 1 | inclus în `WEB-24` (`editTrail`) |
| **XDEAD-11** | dead: Exported TypeScript types TraceAttributesRequest and TraceAttributesShapePoint are never imported | `web/src/lib/models/api/valhalla_trace_attributes_schema.ts:17-22` | `dead` | 5 | în schema nouă `J1-1` |
| **XDEAD-12** | dead: CalorieEstimator.estimateFromGpx (31 lines) has zero callers in production or tests | `app/lib/util/health/calorie_estimator.dart:197-228` | `dead` | 31 | Delete CalorieEstimator.estimateFromGpx. |
| **XDEAD-13** | dead: lerpBearingShortestArc and TrailFlyoverController.isPlayingListenable have zero references | `app/lib/util/map/trail_flyover_controller.dart:33-38` (+1) | `dead` | 7 | suprapus parțial cu `MAP-12` (`lerpBearingShortestArc`) |
| **XDEAD-14** | dead: ReturnToStartDetector.maxWalkedDistanceM and setStartPosition have zero callers | `app/lib/util/navigation/return_to_start_detector.dart:62-69` | `dead` | 7 | Remove maxWalkedDistanceM getter and setStartPosition method. |
| **XDEAD-15** | dead: PostTourHighlightScanner.prepareUploadBytes is an unused forwarding wrapper around stripTourPhotoBytes | `app/lib/util/tour/post_tour_highlight_scanner.dart:80-82` | `dead` | 3 | aceeași cauză cu `TRAIL-28` (`prepareUploadBytes`) |
| **XDEAD-16** | dead + test-only: TrailLiveService.resetOnlineNotifiedSosKeysForTest is unused even in tests; 3 sibling test hooks are test-only | `app/lib/services/trail_live_service.dart:380-394` (+1) | `dead` | 5 | Delete resetOnlineNotifiedSosKeysForTest; keep the 3 active @visibleForTesting hooks. |
| **GO-28** | dead: unused instanceRef type alias in all 3 plugins and unused BoolOption in plugins/sdk | `plugins/hammerhead/types.go:5` (+3) | `dead` | 6 | Remove unused instanceRef aliases from the 3 plugins (and remove BoolOption or document/test it if intended as part of the public SDK). |
| **GO-29** | dead parameter: deleteSource bool in trailmerge.CanMerge is unused | `db/services/trailmerge/service.go:264-279` | `dead` | 0 | Either remove deleteSource from CanMerge if deleting/merging always requires source ownership, or gate canDeleteTrail on deleteSource if non-destructive merges are permitted. |
| **OPS-11** | Stale reference to non-existent `deploy/README` in `db/main.go` | `db/main.go:45-49` | `dead` | 0 | Add `deploy/README.md` documenting production env/proxy setup or update `db/main.go:48` to point to `.env.example` / `deploy/docker-compose.prod.yml`. |
| **WEB-25** | Unused export modifiers and 10 unused exported types in live_client.ts | `web/src/lib/live/live_client.ts:1-22` (+5) | `dead` | 0 | Drop the `export` keyword from internal helpers (`quantizeMeter1`, `generateRandomDeviceToken`, `recordLocalReportVote`, `normalizeReportDto`, `normalizeGroupMemberDto`, `normalizeGroupSessionDto`) and unused intermediate types when splitting live_client.ts (WEB-03). |

### 4.2 Simboluri `test-only` (folosite exclusiv în teste — NU sunt cod mort)

Codul `test-only` nu este șters orb: mai jos este indicat dacă testul asociat rămâne valoros sau dacă trebuie mutat către API-ul real de producție.

| ID / Sursă | Simbol | Fișier:linii | Testul este încă valoros? / Recomandare |
|---|---|---|---|
| **CORE-18** | Route screen LibraryScreen is unreachable in production (test-only wrapper) | `app/lib/routes/library_screen.dart:13-100` (+1) | Update `library_screen_guest_section_test.dart` to mount `LibraryTrailList(segment: LibrarySegment.all)` directly (or `SavedScreen(initialTab: 'mine')`), then delete `app/lib/routes/library_screen.dart`. |
| **CORE-20** | Test-only helper formatSpeed in app/lib/util/format.dart | `app/lib/util/format.dart:84-95` | Remove `formatSpeed` from `app/lib/util/format.dart` and the `formatSpeed` test group from `app/test/util/format_test.dart`. |
| **GO-26** | dead: categoryIDForActivityType in importer.go; test-only categoryIDForImport and CategoryFromProviderMapping | `db/plugins/importer/importer.go:935-937` (+2) | Delete categoryIDForActivityType, and inline CategoryTargetForImport / CategoryTargetFromProviderMapping in importer_test.go so categoryIDForImport and CategoryFromProviderMapping can be removed. |
| **MAP-10** | MassifDeltaPlan, computeMassifDeltaPlan, and syncMassifDelta are test-only (never wired into UI or background sync) | `app/lib/services/massif_offline_pack_service.dart:222-237` (+2) | Wire `syncMassifDelta` into `_MassifPacksSection` / Wi-Fi auto-sync for downloaded massifs with outdated regions or updated trails, or delete/defer until the UI trigger is built. |
| **PLAN-23** | PlannerPoiOverlay composite widget is test-only | `app/lib/components/route_planner/planner_poi_overlay.dart:10-55` | Delete PlannerPoiOverlay and test PlannerPoiFilterBar and PlannerPoiMiniCard directly in planner_poi_service_test.dart. |
| **PLAN-25** | snapShapeToRoads wrapper in planner_handoff.dart is test-only | `app/lib/util/route/planner_handoff.dart:239-252` | Remove snapShapeToRoads and update planner_handoff_test.dart to call snapShapeToRoadsResult. |
| **PLAN-26** | TrackPositionMatcher.update is test-only | `app/lib/util/route/track_position_matcher.dart:166-188` | Remove TrackPositionMatcher.update and port track_position_matcher_test.dart to matchDetailed. |
| **PLAN-28** | RouteTypedSpan.maxGradePct is write-only in production (test-only) | `app/lib/util/route/route_surface_waytype_analyzer.dart:70-80` (+1) | Remove maxGradePct from RouteTypedSpan (or consume it in RouteIntelligenceAnalyzer/UI if intended for steep-span display). |
| **SAFE-17** | SosOriginCredentials.verifyPreimage, verifyBytes, and clientSosIdBytes are dead; sosSecretBytes and sosClaimHashBytes are test-only | `app/lib/services/ble/sos_crypto_and_outbox.dart:212-214` (+1) | Delete `verifyPreimage`, `verifyBytes`, `clientSosIdBytes` / `_clientSosIdBytes`; optionally annotate `sosSecretBytes`/`sosClaimHashBytes` `@visibleForTesting` or decode via `tryHexToBytes` in the test. |
| **SAFE-18** | RescueCoordinatesAndSignalCard is test-only and silently drops its trailPoints parameter | `app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:375-420` | Update `sos_112_and_waze_photo_test.dart` to construct `SosHereCard` directly and delete `RescueCoordinatesAndSignalCard`. |
| **SAFE-19** | BleNativeState.advertiseError is test-only (parsed from native getState, never read in production Dart) | `app/lib/services/ble/ble_mesh_engine.dart:80-83` (+1) | Log `state.advertiseError` in `_confirmAdvertising` when `!state.advertising`, or drop the unused field if `advertiseState` event logging suffices. |
| **SAFE-20** | BleSosAlertPacket.batteryCritical wire flag is test-only (never set in production) | `app/lib/services/ble/ble_mesh_protocol.dart:566-589` (+1) | Keep wire-bit test coverage if reserved in protocol spec, or wire `MountainBatterySnapshot` <= 15% into `SosSendRequest` / `BleSosAlertPacket`. |
| **TRAIL-25** | LikeButton widget is test-only (unused in production; replaced by TrailHero/TrailPanel) | `app/lib/components/trail/like_button.dart:10-129` | Delete app/lib/components/trail/like_button.dart and move any still-relevant guest-gate assertions to the active TrailHero/TrailPanel/comment/review like flows. |
| **TRAIL-26** | WatchGpxExporter.buildRouteCoursePoints and includeRouteCoursePoints are flag-dead / test-only in production | `app/lib/util/gpx/watch_gpx_exporter.dart:145-297` (+2) | Either pass includeRouteCoursePoints: true (and localeCode) from TrailPanel when exporting, or remove the unused branch if watch firmware course points are not shipped. |
| **TRAIL-27** | TrailNearbyPlaces.springs, transitStops, TrailWaterPoint, and TrailTransitStop are test-only (never queried or read in production) | `app/lib/services/trail_nearby_places_service.dart:52-120` (+3) | Remove TrailWaterPoint, TrailTransitStop, and the springs/transitStops branches from TrailNearbyPlaces and its cache (or add the Overpass clauses and wire them to UI if intended). |
| **TRAIL-28** | PostTourHighlightScanner.prepareUploadBytes is dead code; selectPhotosInTourWindow and isPhotoBytesInTourWindow are test-only | `app/lib/util/tour/post_tour_highlight_scanner.dart:80-82` (+1) | Remove PostTourHighlightScanner.prepareUploadBytes; either adopt selectPhotosInTourWindow in TourDoneScreen or migrate photo_window_test.dart onto isExifInTourWindow and delete the unused wrappers. |
| **WEB-23** | Test-only: footer.svelte and notification_dropdown.svelte are only imported by tests/fixtures | `web/src/lib/components/footer.svelte:1-45` (+1) | Verify whether footer.svelte and notification_dropdown.svelte were intentionally retired from +layout.svelte; if retired, remove the components and migrate/delete their obsolete test fixtures. |
| **XDEAD-02** | test-only / dead: Massif incremental delta-sync API (MassifDeltaPlan, computeMassifDeltaPlan, syncMassifDelta, hasChanges) is never wired to production UI | `app/lib/services/massif_offline_pack_service.dart:222-237` (+2) | Either wire syncMassifDelta into settings_offline_regions_screen.dart for outdated massifs (and drop unused hasChanges), or remove the un-wired delta-sync API and its test. |
| **XDEAD-03** | test-only: DI-10 shouldSuggestSunMode evaluator is implemented and unit-tested but never wired into production navigation UI | `app/lib/theme/outdoor_tokens.dart:198-210` | Wire shouldSuggestSunMode into navigation_screen.dart to surface a dismissible Sun Mode suggestion chip, or delete the un-wired helper and its test block. |
| **XDEAD-05** | dead + write-only: OfflineVoiceCoach.activeLanguage is dead and _activeLanguage is write-only | `app/lib/services/navigation/offline_voice_coach.dart:101-106` (+1) | Delete _activeLanguage and activeLanguage from OfflineVoiceCoach. |
| **XDEAD-08** | test-only: ClientIDCreateGuardCollections is only checked in a test while db/main.go hardcodes the collection list | `db/hooks/trail_reviews.go:19-20` (+1) | Pass hooks.ClientIDCreateGuardCollections... into app.OnRecordCreateRequest(...) in db/main.go:229. |
| **XDEAD-09** | dead + test-only: LiveMemoryStore.ActiveRespondersMap is completely dead; PresenceCount is test-only | `db/services/live/memory_store.go:1057-1070` (+1) | Delete ActiveRespondersMap from LiveMemoryStore; keep PresenceCount as a test helper (or move to test file in package live). |
| **XDEAD-16** | dead + test-only: TrailLiveService.resetOnlineNotifiedSosKeysForTest is unused even in tests; 3 sibling test hooks are test-only | `app/lib/services/trail_live_service.dart:380-394` (+1) | Delete resetOnlineNotifiedSosKeysForTest; keep the 3 active @visibleForTesting hooks. |
| **XDEAD-17** | test-only: buildCostingOptions duplicates costingOptionsFor with different parameter names and only has 1 test caller | `app/lib/models/route_travel_bucket.dart:366-377` | Remove buildCostingOptions and its test assertion in fitness_pace_test.dart:435, updating the doc comment on line 16. |
| **XDEAD-18** | test-only: TrailManeuverSynthesizer.formatMarkingForVoice is only called in voice_cue_planner_test.dart while production uses formatMarkingFromTags | `app/lib/util/navigation/trail_maneuver_synthesizer.dart:49-58` | Switch voice_cue_planner_test.dart to formatMarkingFromTags([tag]) and remove formatMarkingForVoice. |
| **XDEAD-19** | test-only: TrailNearbyPlacesService.fetchPlannerBbox is unused in production (planner_poi_service.dart calls tryFetchPlannerBbox) | `app/lib/services/trail_nearby_places_service.dart:370-385` | Update planner_poi_service_test.dart:163 to call tryFetchPlannerBbox and remove fetchPlannerBbox. |
| **XDEAD-20** | test-only: ClimbSegmentDetector.detectFromGpx is never called in production | `app/lib/util/navigation/climb_segment_detector.dart:225-233` | Inline detect(extractNavTrackPoints(gpx)) in climb_segment_detector_test.dart:633 and remove detectFromGpx. |
| **XDEAD-21** | test-only: hasVotedOnReport in web live_client.ts is unused in production web UI | `web/src/lib/live/live_client.ts:383-387` | Replace hasVotedOnReport assertions in live_client.test.ts with getVotedReportsMap() and remove hasVotedOnReport. |
| **XDEAD-22** | test-only: isAllowedWebPushEndpoint is a redundant alias of isPublicHttpsPushEndpoint tested only for reference equality | `web/src/lib/server/live/vapid_push.ts:274` | Remove isAllowedWebPushEndpoint and its alias test in vapid_push.test.ts:29-31. |
| **XDEAD-24** | test-only: ActiveRouteOverrideStore.markClearedAndDelete was superseded by clearDocumentsInBackground in production | `app/lib/services/navigation/nav_session_persistence.dart:732-736` (+1) | Update nav_track_progress_replace_route_test.dart:227 to invoke ActiveRouteOverrideStore(directoryPath: docs.path).clear() directly (wrapped in unawaited) and delete markClearedAndDelete. |
| **GO-27** | test-only: processUnfollowActivity, processUnlikeActivity, SyncFirmsActiveFires, ScanDisturbanceTiles | `db/federation/undo.go:177-179,254-256` (+2) | Delete the 4 wrappers and update the two test files to call undoFollow/undoLike(..., nil) and *WithBroadcast(..., nil). |
| **XDEAD-23** | test-only: AppTheme.lightTheme is bypassed in main.dart and only used as a test fixture | `app/lib/theme/theme.dart:9` (+1) | Keep lightTheme as a canonical shorthand (or use AppTheme.lightTheme in main.dart when sunMode is false). |
| **XDEAD-25** | test-only: SlidingWindowLimiter.TotalTrackedKeys and GenerateTestSubscriberKeys are test-only exports in db/services/live | `db/services/live/rate_limiter.go:226-235` (+1) | Keep TotalTrackedKeys only if exposed on a test-build helper (or guard with //go:build test), and move GenerateTestSubscriberKeys into a shared test helper or call webpush.GenerateVAPIDKeys() directly in tests. |

### 4.3 Tabel complet `X-DEAD` (68 simboluri ne-active din fișierele necomise)

| Symbol | File:Line | References | Class | Removable Lines | Notes |
| --- | --- | --- | --- | --- | --- |
| `NavLiveSyncController.resetWatchEta` | `app/lib/services/navigation/nav_live_sync_controller.dart:463` | 0 prod, 0 test | `dead` | 5 | Intended for group end / watch revoke; `_handleLeaveGroup` never calls it |
| `GpsHealthWatchdog.onStepsDelta` | `app/lib/util/navigation/gps_health_watchdog.dart:230` | 0 prod, 0 test | `dead` | 4 | `navigation_screen.dart` only calls `onStepsTotal` |
| `NavigationScreenState.gpsHealthNotifier` | `app/lib/routes/navigation_screen.dart:456` | 0 prod, 0 test | `dead` | 2 | Screen uses `_gpsWatchdog.snapshotNotifier` directly |
| `OfflineVoiceCoach.activeLanguage` | `app/lib/services/navigation/offline_voice_coach.dart:106` | 0 prod, 0 test | `dead` | 1 | Public getter never read |
| `OfflineVoiceCoach._activeLanguage` | `app/lib/services/navigation/offline_voice_coach.dart:101` | 3 internal writes, 0 reads | `write-only` | 4 | Set in `init()` (`113,136,142`), never read outside dead getter |
| `kTraseeMeshServiceUuid` | `app/lib/services/ble/ble_mesh_engine.dart:25` | 0 prod, 0 test | `dead` | 1 | Native Android/iOS plugins hardcode UUID literal |
| `kTraseeCharSyncReadUuid` | `app/lib/services/ble/ble_mesh_engine.dart:26` | 0 prod, 0 test | `dead` | 1 | Native Android/iOS plugins hardcode UUID literal |
| `kTraseeCharMeshIngressUuid` | `app/lib/services/ble/ble_mesh_engine.dart:27` | 0 prod, 0 test | `dead` | 2 | Native Android/iOS plugins hardcode UUID literal |
| `kTraseeServiceDataUuid16` | `app/lib/services/ble/ble_mesh_engine.dart:29` | 0 prod, 0 test | `dead` | 1 | Native Android plugin hardcodes `00007a4e-...` |
| `MassifDeltaPlan.hasChanges` | `app/lib/services/massif_offline_pack_service.dart:236` | 0 prod, 0 test | `dead` | 1 | Unused inverse of `isEmpty` |
| `TrailLiveService.resetOnlineNotifiedSosKeysForTest` | `app/lib/services/trail_live_service.dart:381` | 0 prod, 0 test | `dead` | 5 | Unused `@visibleForTesting` reset hook |
| `CalorieEstimator.estimateFromGpx` | `app/lib/util/health/calorie_estimator.dart:198` | 0 prod, 0 test | `dead` | 31 | `tour_done_screen.dart` calls `estimateFromSamples` / `estimateFromSummary` |
| `lerpBearingShortestArc` | `app/lib/util/map/trail_flyover_controller.dart:33` | 0 prod, 0 test | `dead` | 6 | Top-level flyover helper never invoked |
| `TrailFlyoverController.isPlayingListenable` | `app/lib/util/map/trail_flyover_controller.dart:109` | 0 prod, 0 test | `dead` | 1 | Only `isPlaying` is read |
| `ReturnToStartDetector.maxWalkedDistanceM` | `app/lib/util/navigation/return_to_start_detector.dart:62` | 0 prod, 0 test | `dead` | 1 | Public getter never read |
| `ReturnToStartDetector.setStartPosition` | `app/lib/util/navigation/return_to_start_detector.dart:65` | 0 prod, 0 test | `dead` | 5 | Detector auto-anchors on first `evaluate()` |
| `PostTourHighlightScanner.prepareUploadBytes` | `app/lib/util/tour/post_tour_highlight_scanner.dart:81` | 0 prod, 0 test | `dead` | 2 | Callers invoke `stripTourPhotoBytes` directly |
| `LiveMemoryStore.ActiveRespondersMap` | `db/services/live/memory_store.go:1058` | 0 prod, 0 test | `dead` | 14 | `QueryActiveSos` builds responder map inline |
| `editTrail` | `web/src/lib/stores/trail_store.ts:193` | 0 prod, 0 test | `dead` | 1 | Unused Svelte writable store |
| `TraceAttributesRequest` | `web/src/lib/models/api/valhalla_trace_attributes_schema.ts:17` | 0 prod, 0 test | `dead` | 1 | Unimported TS inferred type |
| `TraceAttributesShapePoint` | `web/src/lib/models/api/valhalla_trace_attributes_schema.ts:19` | 0 prod, 0 test | `dead` | 4 | Unimported TS helper type |
| `MassifDeltaPlan` | `app/lib/services/massif_offline_pack_service.dart:222` | 0 live prod, 0 direct test | `test-only` | 16 | Only used by test-only `computeMassifDeltaPlan` / `syncMassifDelta` |
| `MassifOfflinePackService.computeMassifDeltaPlan` | `app/lib/services/massif_offline_pack_service.dart:595` | 0 live prod, 2 test hits | `test-only` | 49 | Un-wired incremental delta planner (tests valuable if wired) |
| `MassifOfflinePackService.syncMassifDelta` | `app/lib/services/massif_offline_pack_service.dart:647` | 0 prod, 2 test hits | `test-only` | 122 | Un-wired incremental delta downloader (tests valuable if wired) |
| `shouldSuggestSunMode` | `app/lib/theme/outdoor_tokens.dart:198` | 0 prod, 6 test hits | `test-only` | 13 | DI-10 suggestion helper never wired to UI (test valuable if wired) |
| `buildCostingOptions` | `app/lib/models/route_travel_bucket.dart:367` | 0 prod, 1 test hit | `test-only` | 11 | Duplicate wrapper of `costingOptionsFor` (test redundant) |
| `TrailManeuverSynthesizer.formatMarkingForVoice` | `app/lib/util/navigation/trail_maneuver_synthesizer.dart:49` | 0 prod, 5 test hits | `test-only` | 10 | Prod only calls `formatMarkingFromTags`; test covers marking strings |
| `TrailNearbyPlacesService.fetchPlannerBbox` | `app/lib/services/trail_nearby_places_service.dart:370` | 0 prod, 2 test hits | `test-only` | 16 | Prod only calls `tryFetchPlannerBbox`; test should target prod method |
| `ClimbSegmentDetector.detectFromGpx` | `app/lib/util/navigation/climb_segment_detector.dart:225` | 0 prod, 2 test hits | `test-only` | 9 | Prod calls `detect`; test validates GPX extraction + detect |
| `ClientIDCreateGuardCollections` | `db/hooks/trail_reviews.go:20` | 0 prod, 2 test hits | `test-only` | 1 | `db/main.go:229` hardcodes list instead of using this slice |
| `hasVotedOnReport` | `web/src/lib/live/live_client.ts:383` | 0 prod, 3 test hits | `test-only` | 5 | Tested vote helper unused in Svelte UI |
| `isAllowedWebPushEndpoint` | `web/src/lib/server/live/vapid_push.ts:274` | 0 prod, 4 test hits | `test-only` | 1 | Alias of `isPublicHttpsPushEndpoint`; test only asserts equality |
| `AppTheme.lightTheme` | `app/lib/theme/theme.dart:9` | 0 prod, 17 test hits | `test-only` | 1 | `main.dart:1075` calls `createTheme(...)`; tests use getter as fixture |
| `NavLockNotificationPayload.compactMirrorText` | `app/lib/services/navigation/nav_lock_screen_presenter.dart:63` | 0 prod, 1 test hit | `test-only` | 1 | Alias of `summaryLine`; tested in lock-screen presenter test |
| `ActiveRouteOverrideStore.markClearedAndDelete` | `app/lib/services/navigation/nav_session_persistence.dart:734` | 0 prod, 1 test hit | `test-only` | 3 | Superseded by `clearDocumentsInBackground`; test covers override clear |
| `OfflineVoiceCoach.isAvailable` | `app/lib/services/navigation/offline_voice_coach.dart:104` | 0 prod, 2 test hits | `test-only` | 1 | Inspected only in `voice_cue_planner_test.dart` |
| `CrashLoopGuard.consecutiveShortLaunches` | `app/lib/util/crash_loop_guard.dart:81` | 0 prod, 9 test hits | `test-only` | 1 | Inspected only in `crash_loop_guard_test.dart` (valuable test state) |
| `DisplaySnapper.isSnapped` | `app/lib/services/navigation/nav_track_progress_controller.dart:68` | 0 prod, 1 test hit | `test-only` | 1 | Inspected only in snapper unit test |
| `NavTrackProgressController.activeRouteReplaced` | `app/lib/services/navigation/nav_track_progress_controller.dart:365` | 0 prod, 6 test hits | `test-only` | 1 | Inspected only in route-replace tests (valuable state assertion) |
| `NavTrackProgressController.activeTrailId` | `app/lib/services/navigation/nav_track_progress_controller.dart:369` | 0 prod, 4 test hits | `test-only` | 1 | Inspected only in trail-switch tests (valuable state assertion) |
| `CooperativeGpsConsensusGuard.isHolding` | `app/lib/util/navigation/cooperative_gps_fusion.dart:181` | 0 prod, 2 test hits | `test-only` | 1 | Inspected only in consensus hold test |
| `DemTileGrid.cachedTileCount` | `app/lib/util/navigation/dem_tile_grid.dart:200` | 0 prod, 2 test hits | `test-only` | 1 | Inspected only in offload tests |
| `DemTerrainSnapshot.tileCount` | `app/lib/util/navigation/dem_tile_grid.dart:906` | 0 prod, 1 test hit | `test-only` | 1 | Inspected only in coarse DEM test |
| `AlternateRouteDetector.isAwaitingCandidate` | `app/lib/util/navigation/alternate_route_detector.dart:67` | 0 prod, 1 test hit | `test-only` | 1 | Inspected only in detector test |
| `NavFixPipeline.lastAcceptedRaw` | `app/lib/util/navigation/nav_fix_pipeline.dart:163` | 0 prod, 1 test hit | `test-only` | 1 | Inspected only in pipeline test |
| `TurnScreenWakeController.isWakeActive` | `app/lib/util/navigation/turn_screen_wake_controller.dart:90` | 0 prod, 15 test hits | `test-only` | 1 | Inspected only in wake controller tests (valuable state assertion) |
| `NavLiveSyncController.pendingWatchExtendMinutes` | `app/lib/services/navigation/nav_live_sync_controller.dart:201` | 0 prod, 3 test hits | `test-only` | 1 | Inspected only in watch ETA queue tests |
| `LiveMemoryStore.PresenceCount` | `db/services/live/memory_store.go:421` | 0 prod, 6 test hits | `test-only` | 9 | Exported test observer (valuable in store/tombstone tests) |
| `SlidingWindowLimiter.TotalTrackedKeys` | `db/services/live/rate_limiter.go:227` | 0 prod, 3 test hits | `test-only` | 9 | Exported test observer (valuable in limiter cap tests) |
| `GenerateTestSubscriberKeys` | `db/services/live/vapid_push.go:76` | 0 prod, 8 test hits | `test-only` | 3 | Exported test-key helper used by 4 Go test files |
| `resetStartPermissionsForTest` | `app/lib/actions/request_start_permissions.dart:18` | 0 prod, 1 test hit | `test-only` | 3 | `@visibleForTesting` reset hook (test valuable) |
| `resolveLocalNotificationsL10nForTest` | `app/lib/services/local_notifications_bootstrap.dart:77` | 0 prod, 5 test hits | `test-only` | 7 | `@visibleForTesting` l10n test hook (valuable 16-locale test) |
| `localNotificationsInitCount` | `app/lib/services/local_notifications_bootstrap.dart:90` | 0 prod, 3 test hits | `test-only` | 1 | `@visibleForTesting` idempotency counter (test valuable) |
| `resetLocalNotificationsInitForTest` | `app/lib/services/local_notifications_bootstrap.dart:93` | 0 prod, 18 test hits | `test-only` | 5 | `@visibleForTesting` reset hook (test valuable) |
| `resetStepPermissionPromptForTest` | `app/lib/services/power/step_permission_prompt.dart:48` | 0 prod, 2 test hits | `test-only` | 1 | `@visibleForTesting` reset hook (test valuable) |
| `resetCrashLoggingForTest` | `app/lib/util/crash_log.dart:292` | 0 prod, 1 test hit | `test-only` | 14 | `@visibleForTesting` handler cleanup hook (test valuable) |
| `resetSafeCameraLog` | `app/lib/util/map/safe_camera.dart:147` | 0 prod, 2 test hits | `test-only` | 1 | `@visibleForTesting` throttle reset hook (test valuable) |
| `GlobalGroupSessionNotifier.restoreDone` | `app/lib/provider/group_session_provider.dart:74` | 0 prod, 12 test hits | `test-only` | 1 | `@visibleForTesting` future awaiter (test valuable) |
| `ActiveRouteOverrideStore.debugResetProcessState` | `app/lib/services/navigation/nav_session_persistence.dart:686` | 0 prod, 4 test hits | `test-only` | 4 | `@visibleForTesting` static state reset (test valuable) |
| `ActiveRouteOverrideStore.debugPendingDelete` | `app/lib/services/navigation/nav_session_persistence.dart:692` | 0 prod, 1 test hit | `test-only` | 1 | `@visibleForTesting` delete barrier awaiter (test valuable) |
| `NavTrackProgressController.pendingRestore` | `app/lib/services/navigation/nav_track_progress_controller.dart:372` | 0 prod, 3 test hits | `test-only` | 1 | `@visibleForTesting` restore awaiter (test valuable) |
| `NavTrackProgressController.pendingAlternateFetch` | `app/lib/services/navigation/nav_track_progress_controller.dart:398` | 0 prod, 1 test hit | `test-only` | 1 | `@visibleForTesting` fetch awaiter (test valuable) |
| `TrailLiveService.chosenLocaleForTest` | `app/lib/services/trail_live_service.dart:346` | 0 prod, 3 test hits | `test-only` | 1 | `@visibleForTesting` locale inspector (test valuable) |
| `TrailLiveService.onlineNotifiedSosCountForTest` | `app/lib/services/trail_live_service.dart:387` | 0 prod, 16 test hits | `test-only` | 1 | `@visibleForTesting` tracker count inspector (test valuable) |
| `TrailLiveService.flushPendingSosClosureChecksForTest` | `app/lib/services/trail_live_service.dart:390` | 0 prod, 24 test hits | `test-only` | 5 | `@visibleForTesting` async flush helper (test valuable) |
| `IncomingSosPresenter.showingIdsForTest` | `app/lib/routes/incoming_sos_screen.dart:582` | 0 prod, 4 test hits | `test-only` | 1 | `@visibleForTesting` visible-SOS inspector (test valuable) |
| `resetLiveWireStateForTests` | `web/src/lib/live/live_client.ts:313` | 0 prod, 4 test hits | `test-only` | 6 | Test-only state reset helper for `live_client.test.ts` (test valuable) |
| `resetVapidKeysCache` | `web/src/lib/server/live/vapid_push.ts:73` | 0 prod, 11 test hits | `test-only` | 4 | Test-only cache reset helper for `live_api.test.ts` (test valuable) |

## 5. Harta duplicărilor (L2 & `X-DUP`)

### 5.1 Matricea cross-cutting (`X-DUP`, verificată)

| Concept | Implementations (`file:line`) | Differences | Canonical Keeper |
| :--- | :--- | :--- | :--- |
| **Haversine distance & Earth radius** | `nav_fix.dart:88`, `massif_offline_pack_service.dart:80`, 14+ other Dart files; `geo_math.ts:6,27` + 5 bypassing TS files; `db/util/distance.go:6`, `db/util/geo.go:6`; 4 `scripts/*.py` | `6371008.8` vs `6371000.0` vs `6371.0`; several copies omit `max(0, 1 - a)` clamp (`NaN` risk) | `nav_fix.dart:haversineMeters` (Dart), `geo_math.ts:haversineMeters` (TS), `db/util/distance.go` (Go) |
| **Tangent-plane & segment projection** | `nav_fix.dart:107`, `nav_track_progress_controller.dart:1429`, `track_position_matcher.dart:353`, `map_matcher.dart:493`, `off_trail_router.dart:240`, `photo_window.dart:104`, `post_tour_highlight_scanner.dart:290`, `db/plugins/importer/importer.go:376` | `111320.0` vs `6371000*pi/180` vs `6371008.8*pi/180`; 6 ad-hoc Dart loops | `nav_fix.dart:LocalFrame` (Dart) & `geo_math.ts:projectOntoSegment` (TS) |
| **Atomic file writes (`.rename`)** | 15 Dart files (`smart_outdoor_prefs_store.dart:294`, `nav_fix_pipeline.dart:448`, `tile_proxy_server.dart:551`, `route_weather_timeline_service.dart:991`, `planner_poi_service.dart:752`, `trail_live_service.dart:64`, etc.) | Missing `flush: true`, missing `dir.create`, sync UI-thread I/O, fixed `.tmp` race, un-renamed token write | Shared `atomicWriteString`/`atomicWriteBytes` using `.tmp.<us>` + `flush` (`planner_poi_service.dart` pattern) |
| **GPS altitude gain/loss hysteresis** | `weighted_gps_altitude_filter.dart:46-51` vs `navigation_stats_provider.dart:392-413` | `WeightedGpsAltitudeFilter.elevationGainM`/`elevationLossM` have 0 prod callers; `NavigationStatsNotifier` re-runs 2.0m hysteresis | `NavigationStatsNotifier` (supports both baro and GPS inputs) |
| **TS 5-pt elevation smooth & grade** | `geo_math.ts:274-309`, `nav_terrain_codec.ts:116-143`, `trail_maneuver_synthesizer.ts:34-62` | `15m` vs `20m` chord; missing `[-100, 100]` grade clamp in codec & maneuver synthesizer | `geo_math.ts:smoothFivePoint` & `computeSmoothedGrades` |
| **Route polyline linear scans** | `nav_track_progress_controller.dart:1429-1496`, `track_position_matcher.dart:347`, `route_map_matcher.ts:132,527`, `off_trail_router.dart:257` | `O(N)` full-route scans per GPS fix (`O(B*N)` backtrack) bypassing grid / cumulative indices | `TrackPositionMatcher` spatial grid + binary search (`route_map_matcher.ts` upgraded to match) |
| **SmartOutdoorPrefsStore writers** | `smart_outdoor_prefs_store.dart:288`, `navigation_screen.dart:5523`, `outdoor_tokens.dart:243`, `massif_offline_pack_service.dart:1015`, `settings_notifications_screen.dart:75`, `settings_tab.dart:62` | `_toggleScreenTimeoutMode` writes stale snapshot without load; notifiers skip invalidation; fixed `.tmp` | `SmartOutdoorPrefsNotifier` + serialized `SmartOutdoorPrefsStore.update` mutex |
| **Weather icons, wind & clock** | `trail_environment_section.dart:126,182`, `route_weather_strip.dart:272`, `mountain_weather.go:129,643`, `route_weather_timeline_service.dart:797` | Duplicate `_weatherIcon`; Go/Dart wind thresholds (`85`/`60`); timeline lacks gusts; flood cache uses `time.Now()` | `db/services/env/mountain_weather.go` (using `s.currentTime()`) + shared Dart `_weatherIcon` |
| **Offline download flows & disk check** | `tile_repository_manager.dart:308,406`, `massif_offline_pack_service.dart:402,469,494`, `disk_space.dart:113` | `startVectorDownload`/`startDemDownload` clone; `1.15x` `>=` vs `1.75x` `>` disk multiplier; duplicate `bboxOverlaps` | `disk_space.dart:hasEnoughSpace` + unified `TileRepositoryManager._startPackageDownload` |
| **Static RO JSON datasets** | `app/assets/data/*.json` vs `web/src/lib/data/salvamont_ro.json` & `web/static/data/*.json` | 597,128 B byte-identical duplicates with no `Makefile` sync/verify step | `app/assets/data/*.json` synced to `web/` via `Makefile` |
| **Python ETL helpers** | `build_salvamont_ro.py`, `extract_romania_peaks.py`, `extract_romania_cell_towers.py`, `extract_romania_osm_trails.py` | 4x duplicate SSL, haversine, atomic write, and diacritic helpers | Shared `scripts/_geo_io.py` |
| **Dart diacritic stripping** | `multi_day_planner_screen.dart:116`, `settings_offline_regions_screen.dart:1320`, `watch_gpx_exporter.dart:36`, `massif_offline_pack_service.dart:71`, `rescue_coordinates.dart:79`, `trip_assistant_scorer.dart:674` | 6 identical `.replaceAll` chains + duplicate slugifier | Single `stripRomanianDiacritics` helper + `WatchGpxExporter.slugifyFileName` |
| **Cooperative GPS Fusion (Dart vs TS)** | `cooperative_gps_fusion.dart:282-301` vs `cooperative_gps_fusion.ts:10,67-85` | `30s` + `stale` + `-5s` skew + multi-peer tether vs `12s` + single `bestPeer` | `cooperative_gps_fusion.dart` (port guards & multi-peer tether to TS) |
| **Off-trail matcher & HMM (Dart vs TS)** | `track_position_matcher.dart:225` + `map_matcher.dart:72` vs `route_map_matcher.ts:63,240,449` | Dart 3-fix always, `20..150m`/`400m`/`80deg` vs TS immediate `>90m`, `25..180m`/`600m`/`95deg` + fallback | `track_position_matcher.dart` + `map_matcher.dart` (3-fix canyon protection) |
| **ETA & Pace Coaster (Dart vs TS)** | `eta_calculator.dart` + `gps_pace_coaster.dart` vs `eta_calculator.ts` + `gps_pace_coaster.ts` | Coaster pace `[0.55,1.85]` vs `[0.4,2.5]`; TS stops >180s & on `genuinelyOffTrail`; 100m peak dedupe in Dart only | `eta_calculator.dart` + `gps_pace_coaster.dart` (add optional off-trail guard) |
| **Stationary & wake thresholds** | `mountain_power_engine.dart:40-43,94` vs `pwa_power_governor.ts:13-17,86` | `8.5m`/`0.4 m/s`/3-fix wake/`90s` vs `8m`/`0.25 m/s`/1-fix `>15m`/`45s` | `mountain_power_engine.dart` (align TS wake/speed gates) |
| **Maneuver Synthesizer (Dart vs TS)** | `trail_maneuver_synthesizer.dart:222` vs `trail_maneuver_synthesizer.ts:196` | Dart lacks `+-25m` apex search & `<8m` short-chord filter; `30m` vs `20m` margin | `trail_maneuver_synthesizer.ts` (port apex & `<8m` filter to Dart) |
| **SOS timeouts & freshness/TTL** | `sos_sender.dart:115`, `trail_live_service.dart:1110`, `live_client.ts:807`, `sos_actions.ts:119`, `trail_live.go:994` | `20s` vs `12s` HTTP timeout; Dart expects 6h owner expiry while Go ignores owner `PacketAgeSec` | `db/routes/trail_live.go` (TTL authority); align client timeouts/comments |
| **Emergency Viewshed & Salvamont** | `gsm_viewshed.dart:513` vs `gsm_viewshed.ts:440`; `salvamont_resolver.dart:123` vs `salvamont_resolver.ts:157,221` | TS partial-DEM `>=25%` LOS vs Dart `skippedSamples>0` drop; `ro-bz-jandarmerie` missing in Dart; `~/ 45` vs `round()` | `gsm_viewshed.ts` & `salvamont_resolver.ts` (port to Dart) |
| **Off-Trail Router (Dart vs TS)** | `off_trail_router.dart:197,426,645,669` vs `off_trail_router.ts:25,31,525,900,1092` | `0.35` vs `0.65` path mult; `shortestSafe` weights; `detourPad`/span cap; segment-obstacle intersection; Dart knight-move slope bug | `off_trail_router.ts` safety/obstacle logic (fix Dart knight-move & weights) |
| **GPS accuracy / canopy thresholds** | `cold_start_warmup_gate.dart:11`, `fix_plausibility_gate.dart:26`, `gps_health_watchdog.dart:100`, `route_map_matcher.ts:422`, `gps_pace_coaster.ts:69,121` | `RouteMapMatcher` (`min(140, 2.2*acc)`/`min(75, 1.5*acc)`) vs `GpsPaceCoaster` (`max(95, 2.2*acc)`/`max(35, min(140, 1.5*acc))`) | `route_map_matcher.ts:computeThreshold` (TS) & `track_position_matcher.dart` (Dart) |

### 5.2 Duplicări suplimentare pe module (`CORE`, `GO`, `MAP`, `PLAN`, `SAFE`, `TRAIL`, `WEB`, `OPS`)

| ID | Concept | Locații | Ce diferă / Risc | Pe care o păstrăm |
|---|---|---|---|---|
| **PLAN-16** | TrackPositionMatcher._nearestInWindow scans the entire track polyline linearly during off-trail movement | `app/lib/util/route/track_position_matcher.dart:347-390` | On every GPS fix while off-trail (crossTrackMeters > entryThreshold), _advanceCorridorAlong calls _nearestInWindow which scans all 0.._shape.length-2 segments on every fix instead of binary-searching _cumulative. | Binary-search _cumulative for minAlong to pick the start index and break once _cumulative[i] > maxAlong (matching RouteMapMatcher._candidatesInWindow). |
| **TRAIL-01** | TrailHighlightsRepository._runSyncPending overwrites concurrent offline outbox mutations | `app/lib/services/trail_highlights_repository.dart:882-921` (+1) | Data loss: any highlight, tip, Trail View photo, or vote queued offline while a syncPending() flush is in flight is silently erased when _writeOutboxUnlocked(remaining) overwrites the outbox file. | Track processed action IDs (and idMap) during _runSyncPending(), then inside the final _serialized() block re-read _readOutboxUnlocked(), remove only the processed/permanently-rejected IDs, rewrite mapped IDs on trailing items, and preserve newly appended actions. |
| **TRAIL-06** | PostTourHighlightWizardSheet titleController is never wired to UI and TourDoneScreen passes localId as server trailId for free hikes | `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:15-32` (+2) | Users cannot edit highlight titles in the wizard; additionally, on unassociated free hikes (_effectiveOriginalTrailId == null), publishing highlights sends a device-local UUID (args.localId) to /live/trail/<localId>/highlights, where no server trail exists. | Either bind titleController to a TextFormField in _buildProposalCard or remove the dead controller; guard _openHighlightWizard (or defer highlight publishing) until an official/associated server trail ID exists. |
| **TRAIL-08** | WatchGpxExporter ignores <rte> planned tracks, serializes XML on UI isolate, and TrailPanel fires exportAndShare unawaited without locale or error feedback | `app/lib/util/gpx/watch_gpx_exporter.dart:303-315` (+2) | GPX files containing only <rte>/<rtept> (planned routes) export an empty <trkseg> to Garmin/COROS watches; large 10,000-point tracks block the UI thread during pretty XML formatting; share/write failures are silent. | Fall back to source.rtes when source.trks yields no usable points; run buildWatchGpxXml inside compute(); await WatchGpxExporter.exportAndShare with localeCode and show an error toast on failure. |
| **CORE-08** | kDefaultRomanianMassifs (empty anchors, drifted names) duplicates and drifts from kDefaultRomaniaMassifs | `app/lib/components/me/massif_catalog.dart:9-60` (+2) | Two hardcoded 32-massif catalogs exist side-by-side (`kDefaultRomanianMassifs` vs `kDefaultRomaniaMassifs`), already drifting on display names (`Penteleu` vs `Siriu-Penteleu`). Because `kDefaultRomanianMassifs` omits `anchors`, both `ActivityHeatmapAggregator.resolveMassifsWithAnchors` and `MassifOfflinePackService` have to patch anchors from `kDefaultRomaniaMassifs`, and `massifCatalogProvider` separately reads and decodes `assets/data/ro_massifs_v1.json` without reusing `loadMassifs()`'s `_cachedMassifs` cache. | Remove `kDefaultRomanianMassifs` and have `massifCatalogProvider` delegate to `loadMassifs()`, using `kDefaultRomaniaMassifs` as the single fallback catalog everywhere. |
| **CORE-12** | 4 duplicated private _haversineM and 3 duplicated _bearingDeg helpers in util/emergency and util/live | `app/lib/util/emergency/gsm_viewshed.dart:103-124` (+3) | 4 identical private haversine implementations (`R = 6371000.0`) and 3 identical forward-azimuth `_bearingDeg` helpers are copy-pasted across emergency and live utilities alongside `navDistanceM` (`R = 6371008.8`) and `haversineMeters` in `conversion.dart`. | Extract shared pure `haversineMetersRaw(lat1, lon1, lat2, lon2)` and `bearingDeg(lat1, lon1, lat2, lon2)` into `app/lib/util/geo/geo_math.dart` and reuse across `gsm_viewshed.dart`, `rescue_coordinates.dart`, `salvamont_resolver.dart`, and `exif_photo_verifier.dart`. |
| **CORE-14** | 5 duplicated SmartOutdoorPrefsStore hydration/write-chain implementations fail to invalidate sibling consumers on write | `app/lib/theme/outdoor_tokens.dart:219-252` (+4) | Every consumer re-implements `_hydrate`, `_mutationEpoch`, and `_writeChain`. `SettingsOfflineRegionsScreen` (which edits `offlineIncludeDem/Photos/Highlights` and `wifiAutoDownloadSaved`) and `ConnectedDevicesScreen` (which edits `userWeightKg` and `packWeightKg`) never invalidate `smartOutdoorPrefsProvider` or `wifiAutoDownloadSavedProvider`, and `WifiAutoDownloadSavedNotifier` does not invalidate `smartOutdoorPrefsProvider`. | Consolidate all `SmartOutdoorPrefs` reads/mutations into a single `smartOutdoorPrefsProvider` (in `app/lib/provider/` rather than inside `components/route_planner/settings_tab.dart`), and derive `sunModeProvider`, `wifiAutoDownloadSavedProvider`, `fitnessPaceProvider`, etc. via `ref.watch(smartOutdoorPrefsProvider.select(...))` or delegate updates through that single notifier. |
| **GO-15** | Duplicated EXIF/metadata stripping in trail_highlights.go vs db/util/image_exif_strip.go | `db/routes/trail_highlights.go:1213-1380` (+1) | 167 lines of binary JPEG/WebP segment parsing are copy-pasted in trail_highlights.go; security fixes to EXIF/metadata stripping must be applied in two places. | Extend util.StripImageMetadata (or add util.StripImageMetadataWithOptions(raw, maxBytes, allowPNG, verifyDecode)) in db/util/image_exif_strip.go and remove the duplicate JPEG/WebP parsers from trail_highlights.go. |
| **GO-18** | Duplicated sliding-window rate limiters in account.go and device_session.go, plus sidecar sync.Map in trail_highlights.go | `db/routes/account.go:102-162` (+2) | Three separate sliding-window rate-limiter implementations/registries exist; highlightLimitersBySet also retains entries forever for every LiveRateLimiterSet created in tests. | Reuse live.SlidingWindowLimiter (adding an optional now func or using Check/Peek with injected clock) for accountDeleteRateLimiter and deviceSessionFailLimiter, and add HighlightsRead/ReadIP/Write/Vote directly onto live.LiveRateLimiterSet. |
| **MAP-14** | Massif download orchestration and _NoopTrailDownloader stub duplicated between SettingsOfflineRegionsScreen and TrailGettingThereCard, with profile drift | `app/lib/routes/settings_offline_regions_screen.dart:1329-1453` (+3) | Both screens duplicate 50 lines of MassifOfflinePackService download/progress/cancel/InsufficientMassifDiskSpaceException handling and a private `_Noop*TrailDownloader` stub; worse, `TrailGettingThereCard` omits `profile:` so if a user disables DEM in OfflineProfile, Settings marks the massif ready offline while TrailGettingThereCard marks it incomplete and downloads DEM anyway. | Make `estimateMassifPack` and `isMassifReadyOffline` static/pure functions (or make `trailDownloadService` optional on `MassifOfflinePackService` for estimation), and extract a shared Riverpod massif-download controller/provider that reads `OfflineDownloadProfile` from `SmartOutdoorPrefsStore`. |
| **MAP-15** | Romanian diacritic stripping duplicated in 7 places across map, offline, and route files | `app/lib/routes/settings_offline_regions_screen.dart:1316-1327` (+2) | Seven separate diacritic-normalization implementations (including cedilla vs comma `ș`/`ş` and `ț`/`ţ` handling) must be kept consistent manually. | Consolidate into one `stripRomanianDiacritics` / `stripDiacritics` helper in `app/lib/util/format.dart` (or a small text util) and call it from all 7 sites. |
| **NAV-04** | Barometer DEM anchoring happens after NavFixPipeline reads baroAltitudeM, and >10s baro dropout skips WeightedGpsAltitudeFilter | `app/lib/routes/navigation_screen.dart:1131-1190` (+3) | Two altitude state bugs: (1) On the first DEM-anchored fix (or after tile load/re-anchor), _fixPipeline.onPosition reads _statsNotifier.baroAltitudeM before line 1170 anchors _baro, so FilteredFix.altitudeM receives raw GPS altitude while usableAlt (breadcrumb/live sync) gets the freshly anchored barometer altitude. (2) Once a barometer sample has ever arrived (_baro.hasBaroSamples == true), if the barometer stops delivering samples for >10s (_baro.hasBaro(at) == false), useGpsEwma stays false and raw unfiltered GPS altitude spikes feed straight into elevationGainMeters/elevationLossMeters. | Anchor _demGrid -> _statsNotifier.onTerrainElevation before _fixPipeline.onPosition (or before reading _fusedAltitudeM when pos.accuracy <= maxAnchorAccuracyM), and change line 333 to `useGpsEwma: !_baro.hasBaro(fix.time)`. |
| **NAV-08** | SmartOutdoorPrefsStore concurrent un-reloaded saves and missing smartOutdoorPrefsProvider invalidation in _toggleVoiceCoach | `app/lib/routes/navigation_screen.dart:987-988` (+2) | Toggling voice coach in NavigationScreen leaves smartOutdoorPrefsProvider out of sync until restart because ref.invalidate(smartOutdoorPrefsProvider) is omitted. In addition, both _toggleVoiceCoach and _toggleScreenTimeoutMode save _outdoorPrefs directly without reloading latest prefs from disk (unlike SettingsTab._persistUpdate and SettingsNotificationsScreen._updateOutdoorPrefs), so toggling voice and screen timeout—or changing climber/units elsewhere—overwrites concurrent fields, while initState loads the store twice. | Route both NavigationScreen preference updates through a serialized read-modify-write helper that loads latest prefs from _outdoorPrefsStore before applying the toggle, awaits save(), invalidates smartOutdoorPrefsProvider, and relies on smartOutdoorPrefsProvider hydration instead of duplicate _loadOutdoorPrefs(). |
| **OPS-12** | Five duplicated Haversine distance functions across `scripts/` with inverted parameter orders | `scripts/build_salvamont_ro.py:66-72` (+4) | 5x duplicated geo math where `extract_romania_osm_trails.py` swaps `(lon, lat)` vs `(lat, lon)` under the identical function name `haversine_meters`, creating a latent call-site bug. | Extract a single `haversine_meters(lat1, lon1, lat2, lon2)` (and optional `haversine_lonlat`) into `scripts/_common.py` and import it. |
| **OPS-15** | Duplicated Romanian diacritic folding across 4 scripts with inconsistent normalization | `scripts/enrich_trail_photos_commons.py:113-125` (+3) | 5 implementations across 4 scripts; `extract_romania_peaks.py` and `build_salvamont_ro.py` miss non-Romanian Latin accents (e.g. Hungarian `é`, `á` in Transylvanian names like `menedék`), and two `fold_diacritics` functions differ in whitespace collapsing. | Consolidate a single `fold_diacritics()` in `scripts/_common.py` using NFKD decomposition. |
| **OPS-16** | Duplicated PocketBase auth and HTTP/multipart upload boilerplate across 3 scripts | `scripts/enrich_trail_photos_commons.py:610-686` (+2) | 3x auth + 2x raw multipart HTTP client duplication; fixes (timeouts, SSL context, MIME headers) don't propagate across scripts. | Share a small PocketBase stdlib client helper (`json_request`, `authenticate_pocketbase`, `multipart_patch`) in `scripts/_pb_client.py`. |
| **OPS-18** | Duplicate drifted Dockerfiles (`db/Dockerfile` vs `deploy/Dockerfile.db`, `web/Dockerfile` vs `deploy/Dockerfile.web`) | `db/Dockerfile:1-15` (+3) | CI (`release.yaml`, `release_dev.yaml`, `web.yaml`) builds `db/Dockerfile` and `web/Dockerfile`, while `deploy/docker-compose.prod.yml` builds `deploy/Dockerfile.db` (amd64-only, `GOMAXPROCS=1`) and `deploy/Dockerfile.web` (assumes pre-built host `web/build/`, different entrypoint & `--max-old-space-size=512` memory cap). | Unify into a single `db/Dockerfile` and `web/Dockerfile` (using build-args or multi-stage targets if VPS needs host-free builds), and point `deploy/docker-compose.prod.yml` at them. |
| **PLAN-11** | RouteWeatherTimelineService has an unbounded _memoryCache and performs synchronous file I/O on the UI isolate | `app/lib/services/route_weather_timeline_service.dart:291` (+2) | _writeDiskCache caps disk persistence at 32 entries, but _memoryCache never evicts expired or excess entries; meanwhile _readDiskCache and _writeDiskCache call Sync filesystem APIs (including flush: true) on the UI isolate on every cache miss/read. | Evict expired entries and enforce _maxCacheEntries on _memoryCache (matching _writeDiskCache), switch to async await file.exists() / readAsString() / writeAsString() / rename(), and share a Riverpod provider instance across RouteWeatherStrip. |
| **PLAN-12** | MultiDayPlannerScreen.build() synchronously runs track extraction, DP splitting, and sunset calculation on every slider tick | `app/lib/routes/multi_day_planner_screen.dart:213-235` | Every slider drag pixel triggers setState and re-runs extractTrackPointsFromSegments + 500m densification + O(k * m^2) DP + per-stage computeLocalRidgeSunset synchronously on the UI thread, and changing stage count recreates the entire Scaffold via DefaultTabController(key: ValueKey(tabCount)). | Cache extracted trackPoints in state (recomputing only when segments change), recompute MultiDayStageSplitter.split on parameter change (or onChangeEnd for the slider), and keep Scaffold outside the TabController. |
| **PLAN-13** | RoutePlannerScreen.build() and RouteAlertsBanner.build() recompute route analytics and O(E*W) dry-stretch checks on every UI tap | `app/lib/routes/route_planner_screen.dart:486-502` (+2) | Tapping a POI, selecting an anchor, toggling Trail View, or tapping RouteAlertsBanner to expand/collapse re-runs full polyline analysis, span collection, difficulty classification, and O(polyline_edges * waterPoints) great-circle projection on the UI thread. | Memoize intelligenceReport/orderedSpans/dualDifficulty via derived Riverpod providers keyed on (segments, travelProfile, fitnessPace), and cache maxDryM in _RouteAlertsBannerState.didUpdateWidget instead of computing in build(). |
| **PLAN-14** | PlannerPoiService uses O(N^2) POI deduplication and reads up to 36 disk cache files sequentially per camera pan | `app/lib/services/planner_poi_service.dart:147-176` (+1) | Every camera pan at zoom >= 11.5 serially opens and JSON-decodes up to 36 cell files (no in-memory LRU cache) and runs an O(N^2) pairwise haversine scan over all bundled + Overpass POIs in the viewport. | Add a bounded in-memory LRU map of decoded Overpass cells, batch missing cell reads with Future.wait, and bucket deduplicatePlannerPois by ~40m spatial grid cells before distance checks. |
| **PLAN-15** | _queryTrailViewForCurrentViewport fires up to 10 sequential HTTP awaits inside a loop | `app/lib/routes/route_planner_screen.dart:1311-1321` | Every map pan with Trail View active waits through up to 10 serial network round-trips before updating the map layer, increasing latency and stale-query churn. | Dispatch fetchHighlights and fetchTrailView across trailIds.take(5) concurrently via Future.wait. |
| **SAFE-07** | Duplicated distance formatting in sos_banner_and_dialog.dart (4 open-coded copies) and incoming_sos_bus.dart instead of util/format.dart | `app/lib/components/navigation/sos_banner_and_dialog.dart:1142-1146` (+5) | 5 distance-formatting implementations disagree on precision (1 vs 2 decimals), locale decimal separator (NumberFormat vs '.' in toStringAsFixed), and non-finite guards (MyActiveSosBanner omits `distM.isFinite`, formatting Infinity as 'Infinity km'). | Route the 4 inline formatters in `sos_banner_and_dialog.dart` through `formatSosDistance` (for locale-aware 1-decimal SOS cards) or `formatDistance` in `util/format.dart` with an optional `localeName` / `isFinite` guard, so all SOS surfaces share one guarded helper. |
| **SAFE-08** | Duplicated atomic temp-file+rename persistence and corrupt-file quarantine in sos_crypto_and_outbox.dart and sibling stores | `app/lib/services/ble/sos_crypto_and_outbox.dart:1092-1117` (+3) | Atomic write (`mkdir -p` + temp file + flush + rename) and `_quarantine` (`*.corrupt` with timestamp collision fallback and rename->copy+delete fallback) are duplicated verbatim across `SosOutboxAndRelayStore` and `LiveOutboxStore`, plus internal async/sync duplication in `SosOutboxAndRelayStore` and atomic write in `GroupSessionStore`. | Extract a shared `atomicWriteString` / `atomicWriteStringSync` and `quarantineCorruptFile` helper under `app/lib/util/io/` (or `services/outbox/`) and call it from `SosOutboxAndRelayStore`, `LiveOutboxStore`, and `GroupSessionStore`. |
| **TRAIL-02** | TrailFilterScreen._matchesTrailSearchFilter diverges from applyTrailFilter and toFilterText on categories and offlineOnly | `app/lib/routes/trail_filter_screen.dart:108-127` (+1) | Behavior bug: selecting a category plus one of its subcategories causes TrailFilterScreen's live result count button ('Show N results') to over-count the entire parent category, while the actual map/list results narrow to the subcategory; offlineOnly/dates/liked/visibility/author are also ignored in _matchesTrailSearchFilter. | Extract a shared category/subcategory predicate helper used by both applyTrailFilter and TrailFilterScreen._matchesTrailSearchFilter (excluding parent categories present in selectedSubcategoryParentIds), and pass offlineOnly/date clauses when available. |
| **TRAIL-03** | TrailQuickFilterBar._showElevationSheet displays Distance instead of Elevation in its sheet header | `app/lib/components/trail/trail_quick_filter_bar.dart:551-568` | User-facing bug: tapping the Elevation quick-filter chip opens a bottom sheet titled 'Distance' above the elevation gain/loss sliders. | Replace l10n.distance at line 555 with l10n.elevation_gain (matching the chip label at line 1118) or an elevation header ARB key. |
| **TRAIL-07** | TrailCreateScreen.build mutates trail without updating _originalTrail, falsely marking untouched trails dirty | `app/lib/routes/trail_create_screen.dart:90-94` (+2) | Opening a new GPX import or recorded trail immediately trips trail != _originalTrail on first build, so tapping Back without editing anything triggers the 'discard changes' confirmation dialog; if providers resolve after frame 1, FormBuilderField initialValue also misses the update. | Apply default category/privacy cleanly via post-frame initialization or update _originalTrail alongside trail for initial defaults (and update FormBuilder field values via didChange if already mounted). |
| **TRAIL-19** | Hardcoded Romanian/English UI strings (isRo ? ... : ...) and duplicated HighlightCategory labels bypass ARB across 8 files | `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:90-102` (+7) | Non-Romanian/non-English users receive English or Romanian strings (e.g. 'TIMP', 'Drumeț', 'Belvedere', 'Acum'); HighlightCategory icon+label mapping is duplicated across two highlight widgets. | Move all user-visible labels to ARB localization keys (using l10n.easy/moderate/difficult in TrailQuickFilterBar) and extract a shared HighlightCategoryUi extension (icon + localized label) reused by PostTourHighlightWizardSheet and TrailHighlightsSection. |
| **TRAIL-21** | TrailHighlightsSection and TrailViewViewerSheet send duplicate vote requests on double-tap and never roll back optimistic state or handle tip errors | `app/lib/components/trail/trail_highlights_section.dart:104-183` (+1) | Tapping an already-upvoted highlight, tip, or photo fires extra POST /highlights/vote requests; failed votes leave the UI permanently green/incremented; failed _submitTip calls produce unhandled futures with no user error message. | Return early when the ID is already in _upvoted*Ids (or track in-flight IDs), wrap vote/addTip calls in try/catch to roll back optimistic state on error, and show feedback. |
| **TRAIL-22** | TrailDetailMapScreen leaves _isLaunching stuck on launch error and drops vote callbacks from highlight Trail View sheet; TrailDetailScreen calls context.pop() unguarded | `app/lib/routes/trail_detail_map_screen.dart:245-250` (+2) | If launchNavigation throws, the Navigate button on TrailDetailMapScreen remains permanently disabled; opening Trail View from a highlight marker disables upvoting/reporting; deep-linking directly to /trail/:id and tapping AppBar back throws GoError. | Wrap TrailDetailMapScreen navigation launch in try/finally; pass the same onUpvote/onReport handlers at line 246; guard context.pop() in TrailDetailScreen with context.canPop(). |
| **WEB-13** | 23 store/API modules duplicate manual !r.ok json() parsing instead of ensureOk() in api_util.ts | `web/src/lib/util/api_util.ts:23-60` (+5) | 75 duplicated error-handling blocks across 21 store files bypass apiErrorFromResponse()'s try/catch guard, crashing with JSON SyntaxError whenever a proxy or edge returns an HTML/empty 413/502/504 error body. | Replace manual `if (!r.ok) { const ... = await r.json(); throw new APIError(...); }` blocks in stores with `await ensureOk(r)` from api_util.ts. |
| **WEB-14** | Six duplicated Haversine (6371) and bearing/cardinal implementations instead of geo_math.ts | `web/src/lib/navigation/geo_math.ts:6-54` (+6) | Six separate Haversine copies (plus three copies of bearing/cardinal8Ro in geo_math, gsm_viewshed, and rescue_coordinates) omit NaN/clamp guards inconsistently and fix a misleading 'Distance in km' comment in models/gpx/utils.ts. | Import haversineMeters, bearingDegrees, cardinalDirection, and EARTH_RADIUS_M from web/src/lib/navigation/geo_math.ts (or extract a pure-math geo primitive file with zero GPX imports so models/gpx/utils.ts can share it without circular deps). |
| **WEB-15** | 150-line post-smoothing metrics, Tobler ETA, bearing, and instruction builder duplicated in off_trail_router.ts | `web/src/lib/navigation/off_trail_router.ts:1157-1319` (+1) | Both computeOffTrailReroute and computeDirectRescueRoute duplicate rawMaxAbsSlope scanning, safeSmoothThreshold clamping, OutPoint array construction, Tobler ETA integration, 35m lookahead bearing, and bilingual slopeAdvice formatting; changes to one risk silent divergence in the other. | Extract a shared finalizeOffTrailMetrics helper (taking smoothedCoords, eles, evalEle, origin, directMaxSlope, isRo, targetNoun) used by both functions. |
| **CORE-13** | Duplicated JSON primitive parsers copied verbatim between trail_live_models.dart and trail_highlight.dart | `app/lib/models/live/trail_live_models.dart:4-91` (+1) | All 5 defensive JSON parsers (`_parseOptionalDate`, `_parseOptionalString`, `_parseDouble`, `_parseInt`, `_parseBool`) are duplicated across the two hand-rolled model files, risking subtle parse divergence as server field coercions evolve. | Move `parseOptionalDate`, `parseOptionalString`, `parseDouble`, `parseOptionalDouble`, `parseInt`, `parseOptionalInt`, and `parseBool` into `app/lib/models/json_parse.dart` and import from both `trail_live_models.dart` and `trail_highlight.dart`. |
| **CORE-15** | _maybeResumeNavigation and _maybeResumeRecording in main.dart duplicate crash-loop, tracking-check, dialog, and decline-cleanup flows | `app/lib/main.dart:758-824` (+1) | Nearly identical 55-line blocks in `_maybeResumeNavigation` and `_maybeResumeRecording` duplicate the `CrashLoopGuard` safe-start check, `TraceletPositionSource.isTracking()` fast-path, `showDialog` prompt, and decline cleanup (`active_nav.clear`, `breadcrumbSlabStoreProvider.clear`, `stopOrphanedTracking`, `_sosPresenter.releaseColdStart`). | Extract a shared `_confirmAndResumeSession(Store store, {required String Function(AppLocalizations) promptBuilder, required Future<void> Function() pushResume})` helper called by both `_maybeResumeNavigation` and `_maybeResumeRecording`. |
| **CORE-23** | Duplicate /library and /list redirects in resolveRouterRedirect and GoRoute table | `app/lib/provider/router_provider.dart:262-267` (+1) | Both the top-level `redirect` (`resolveRouterRedirect`) and the route list define identical `/library` -> `/saved?tab=mine` and `/list` -> `/saved?tab=collections` redirects; the route-level `redirect` closures are shadowed whenever `resolveRouterRedirect` runs. | Keep the canonical redirects in one place (in `resolveRouterRedirect` so deep links are normalized early, or on the `GoRoute` entries if post-auth/splash logic doesn't need them) and remove the duplicate pair. |
| **CORE-24** | Duplicate demote-or-delete trail+waypoints block in deleteLocalTrailRow and retireUploadedLocalTrail | `app/lib/store/local_trail_store.dart:1016-1037` (+1) | 18 lines of entity-demotion and child-waypoint cleanup are copy-pasted identically between `deleteLocalTrailRow` and `retireUploadedLocalTrail` (and waypoint removal is also repeated in `deleteGuestLocalTrailRow`). | Extract a private `_demoteOrDeleteTrailEntity(Store store, TrailEntity entity)` helper returning `bool` (`rowRemoved`), shared by `deleteLocalTrailRow` and `retireUploadedLocalTrail` (plus a `_removeTrailWithWaypoints` helper also used by `deleteGuestLocalTrailRow`). |
| **GO-14** | Duplicated TrailReportDto and SosAlertDto mappers between Core record and Cached memory structs | `db/routes/trail_live.go:301-412` (+1) | Every DTO field rule (PhotoVerified guard, AlongTrackM >= 0, permanent expires_at nulling, NearestEta/Dist gating) is implemented twice; drift risks inconsistent API responses between SSE/write and snapshot reads. | Have toTrailReportDto(rec) delegate to cachedReportToDto(recordToCachedReport(rec)) and toSosAlertDto(rec, ...) delegate to cachedSosToDto(recordToCachedSos(rec), ...). |
| **GO-16** | Redundant verifyLiveInternalSecret calls inside 29 live handlers already guarded by group middleware | `db/routes/trail_live_public.go:285-307` (+2) | Every /live/* route already runs RequireLiveInternalProxy via internal.BindFunc and every /api/v1/live/* route runs wrapPublicLiveRoute; repeating verifyLiveInternalSecret 29 times adds boilerplate and obscures which routes are actually auth-gated by middleware. | Keep RequireLiveInternalProxy on the /live group, register internal.GET('/map/ancpi-status', handler.Ancpi.Status) directly, and remove the redundant inline verifyLiveInternalSecret checks from handlers (updating any direct unit-test calls to invoke RequireLiveInternalProxy or route through mux). |
| **GO-17** | Duplicate Haversine and corridor distance helpers across util, live, env, and importer | `db/util/geo.go:5-14` (+3) | Two identical Haversine-in-meters functions live in package util (HaversineDistance vs HaversineDistanceMeters), and identical planar point-to-polyline projection loops live in services/live, services/env, and plugins/importer. | Remove db/util/geo.go (redirecting callers to util.HaversineDistanceMeters) and consolidate DistanceToCorridorMeters / point-to-segment projection into db/util/distance.go. |
| **GO-19** | Duplicate local actor lookup in trail_leaderboard.go vs live_actor_auth.go and uncached lookups in other routes | `db/routes/trail_leaderboard.go:98-130` (+2) | resolveLeaderboardCallerActorID duplicates ResolveOptionalActorID while querying a slightly different filter (user={:uid} vs is_local=1 && user={:uid}) into the same shared ActorIDCache. | Use ResolveOptionalActorID(e, h.ActorCache) in TrailLeaderboard (or add a single shared helper in live_actor_auth.go) and reuse it across routes. |
| **MAP-13** | TileRepositoryManager duplicates ~75-line archive download lifecycle and file cleanup across Vector and DEM methods | `app/lib/services/tile_repository_manager.dart:267-361` (+2) | Any fix to disk-space checks, `.part` validation, `CancelToken` cleanup, or `lastDownloadedVersion` / file deletion must be applied twice across `startVectorDownload` / `startDemDownload` and `deleteRegion` / `deleteDemPackage`. | Extract `_startPackageDownload(String regionPath, {required bool dem, ...})` and `_deletePackageFiles(String finalPath)` (reusing `deleteArchivePartAndEtag`) inside `TileRepositoryManager`. |
| **MAP-16** | Train-accessibility predicate is duplicated and inconsistent across DropPinNearbyTrailsSheet, SelectedTrailMapCard, and rail_station_layer | `app/lib/components/map/drop_pin_nearby_trails_sheet.dart:85-108` (+2) | A trail flagged `trainAccessible == true` without station coordinates shows the train badge in DropPinNearbyTrailsSheet, then hides the train chip in SelectedTrailMapCard and omits station markers in rail_station_layer. | Extract a shared `hasTrainStationCoordinates(trail)` / `hasTrainAccess(trail)` helper (e.g. on `Trail` or `rail_station_layer.dart`) with explicit parameters for whether station coords are required. |
| **MAP-17** | Duplicate axis-aligned bounding-box overlap functions in tile_repository_manager and coverage | `app/lib/services/tile_repository_manager.dart:24-35` (+1) | Three separate places implement the same 4-double bbox intersection check (also inline in `massif_offline_pack_service.dart:499-506`). | Keep `bboxesOverlap` in `util/region/coverage.dart` and have `bboxOverlaps` (and `overlappingRegionsForMassif`) delegate to it. |
| **MAP-29** | MapScreen and ProfileTrailMapScreen duplicate sheet animation/Offstage boilerplate and Trail<->TrailSearchResult mappers | `app/lib/routes/map_screen.dart:175-205` (+4) | Both map screens duplicate the `DraggableScrollableController` + `_mapCovered` `Offstage` + `_mapButtonController` + `_buildSheetEmptyState`/`_buildSheetOfflineState`/`_retryOnline` scaffolding, and `map_screen.dart` carries 85 lines of manual `Trail` <-> `TrailSearchResult` field copying that drifts whenever a field like `isLoop` or `isWaterGorge` is added. | Move `toTrail()` / `TrailSearchResult.fromTrail()` onto `TrailSearchResult` and extract a shared `MapDraggableSheetHost` widget/controller for the sheet + `Offstage` + `Map` button animation. |
| **OPS-13** | Duplicated `_make_ssl_context()` across 4 scripts (and omitted in `enrich_trail_photos_commons.py`) | `scripts/build_salvamont_ro.py:26-38` (+3) | 4x duplicated SSL/certifi bootstrap boilerplate. | Move `make_ssl_context()` to `scripts/_common.py` and reuse it across all 5 HTTP-fetching scripts. |
| **OPS-14** | Duplicated `_write_text_atomic()` across 3 dataset builder scripts | `scripts/build_salvamont_ro.py:687-712` (+2) | 3x duplicated atomic temp-file + fsync + chmod + replace writer. | Extract `write_text_atomic()` into `scripts/_common.py`. |
| **OPS-17** | `sys.path.insert` hack repeated across 6 files in `scripts/` | `scripts/unpublish_long_trails.py:17-21` (+5) | 6 files mutate `sys.path` with `# noqa: E402` workarounds instead of standard package imports, while `test_enrich_trail_photos_commons.py` relies on `PYTHONPATH=scripts`. | Keep `PYTHONPATH=scripts` in `Makefile` (or add `scripts/__init__.py` + package imports) and remove the 6 `sys.path.insert` shims. |
| **PLAN-32** | RouteMapMatcher._candidatesInWindow recomputes great-circle distance per candidate instead of using _cumulative | `app/lib/util/route/map_matcher.dart:526-528` | On every GPS fix, for every candidate segment in the active Viterbi window, _candidatesInWindow computes a spherical distanceTo even though _cumulative[i + 1] - _cumulative[i] already holds the exact segment length. | Replace SphericalGreatCircle(a).distanceTo(b) with _cumulative[i + 1] - _cumulative[i]. |
| **SAFE-09** | Duplicated geo haversine in sos_signal_card.dart and incoming_sos_bus.dart instead of canonical haversineMeters / navDistanceM | `app/lib/components/navigation/sos_signal_card.dart:24-34` (+3) | Hand-rolled `_signalHaversineM` duplicates Earth-radius haversine (`6371000.0` vs `6371008.8` in `navDistanceM` vs `SphericalGreatCircle` in `conversion.dart` / `incoming_sos_bus.dart`), and `incoming_sos_bus.dart` pulls in `package:maplibre` solely for `SphericalGreatCircle`. | Replace `_signalHaversineM` with `navDistanceM` (or `sosDistanceMeters` backed by `navDistanceM`), removing the extra `maplibre` import from `incoming_sos_bus.dart`. |
| **SAFE-25** | Duplicated JSON coercion helpers (sos_crypto_and_outbox.dart vs trail_live_models.dart) and battery-status readers (Android & iOS plugins) | `app/lib/services/ble/sos_crypto_and_outbox.dart:1822-1883` (+3) | Two identical private JSON coercion suites and two pairs of native battery-read methods duplicate clamping and fallback rules. | Share public `jsonOptStr`/`jsonNumDouble`/`jsonOptDouble`/`jsonNumInt`/`jsonOptInt`/`jsonBoolVal` helpers across `sos_outbox_models.dart` and `trail_live_models.dart`, and have `readBatterySnapshot` delegate to a shared battery-percent helper in each native plugin. |
| **SAFE-26** | Duplicated clipboard-copy + SnackBar feedback in 3 SOS widgets and trivial _formatCoordPair wrapper | `app/lib/components/navigation/sos_banner_and_dialog.dart:797-809` (+3) | 3 copies of the identical clipboard + SnackBar sequence and a redundant 1-line `_formatCoordPair` wrapper. | Extract `copyTextWithFeedback(BuildContext context, String text, String message)` in `sos_ui_helpers.dart` and call `formatSosCoordPair` directly in `SosHereCard`. |
| **TRAIL-20** | TrailStatsRow wraps non-throwing GPX helpers in dead UnimplementedError catches, masks unitProvider errors by string match, and has identical ternary branches | `app/lib/components/trail/page/trail_stats_row.dart:190-195` (+3) | Dead fallback code (including a duplicated _haversineM) and a brittle string-substring exception filter in _resolveUnit, plus an unintended identical-branch ternary for cycling fallback surface. | Remove the dead on UnimplementedError blocks around computeTrailMetrics and isLoop; pass unit explicitly or override unitProvider in widget tests instead of catching UnimplementedError in production UI; set cycling fallback surface to gravel or forestRoad if intended, or drop the ternary. |
| **TRAIL-31** | Minor UI/data edge cases: silent authorId return in TrailCreateScreen, RouteWeatherStrip ignores unitProvider, TrailSalvamontCard ignores gpx.rtes, TrailSeasonalityCard hardcodes RO/EN month initials | `app/lib/routes/trail_create_screen.dart:768-771` (+3) | Guest save race gives silent no-op; imperial users see °C and km/h in RouteWeatherStrip; planned <rte> GPX trails degrade to single-point unknown signal in TrailSalvamontCard; non-RO/EN locales get English month initials in seasonality chart. | Show account gate or error toast when authorId == null in TrailCreateScreen's updateLocal fallback; format RouteWeatherStrip temp/wind via unitProvider; fall back to gpx.rtes in TrailSalvamontCard._extractPoints; derive month initials via intl DateFormat.MMMMM(localeStr). |
| **WEB-17** | Three duplicated O(N) nearest-track-point scans inside live_elevation_sheet.svelte | `web/src/lib/components/navigation/live_elevation_sheet.svelte:201-217` (+2) | Three nearly identical O(N) nearest-point scans (reports, group members, Salvamont bases) are maintained separately inside the same component. | Extract a single findNearestTrackDistanceM(lat, lon, pts, maxDistM = 300) helper and reuse it across all three callers. |
| **WEB-18** | Valhalla proxy endpoints duplicate URL/guard/fetch boilerplate with inconsistent null checks | `web/src/routes/api/v1/valhalla/route/+server.ts:38-43` (+3) | Four endpoints duplicate Valhalla URL resolution, 400 VALHALLA_URL error handling, upstream fetch try/catch, and 502 error formatting, with three of them concatenating 'null/...' and parsing request JSON before checking !valhallaUrl. | Add a small postValhallaJson(event, path, body) helper in web/src/lib/server/valhalla.ts that checks getValhallaUrl() first and standardizes 400/502 handling. |
| **WEB-19** | Duplicated extractOuterRing and extractOuterRingForLine in hybrid_rejoin_router.ts | `web/src/lib/navigation/hybrid_rejoin_router.ts:98-106` (+1) | Two identical coordinate-pair filtering loops differing only in minimum length (3 vs 2). | Collapse into a single `extractCoordPairs(raw: unknown, minLen: number)` helper. |
| **WEB-20** | Copy-paste double appendChild of icon element in maplibre_util.ts | `web/src/lib/util/maplibre_util.ts:108-126` (+1) | Redundant DOM re-parenting across three button builders (createAnchorMarker delete/loop and createEditTrailMapPopup). | Remove the first redundant appendChild call in each of the three button builders (or extract a small makeIconButton helper). |
| **WEB-21** | Duplicated SHORT_REASON_RO map and formatCompactDistance helper in live UI | `web/src/lib/components/navigation/sos_modal_and_banner.svelte:89-94` (+3) | Maintains a second Romanian SOS reason label table in sos_modal_and_banner.svelte and a metric-only distance formatter in report_markers.ts that ignores user imperial unit preferences. | Add shortLabelRo to SOS_REASON_META (or read SOS_REASON_META) and replace formatCompactDistance with formatDistance(meters, { compact: true }) if page settings are available or keep unit-aware formatting shared. |
| **GO-20** | Duplicated WatchMemberDto mapping in trail_live_watch.go vs cachedMemberToDto in trail_live_groups.go | `db/routes/trail_live_watch.go:484-513` (+1) | Fallback displayName/colorHex/timestamp normalization for CachedGroupMember is duplicated across two files. | Extract normalizedGroupMemberFields(m, now) or cachedMemberToWatchDto(m, now) in trail_live_groups.go / trail_live_watch.go. |
| **GO-21** | Duplicated fail() error-marshaling helper across all three WASM plugins | `plugins/hammerhead/main.go:178-186` (+2) | Identical Extism error-formatting helper is copied into every plugin binary instead of living in plugins/sdk. | Move Fail(code, message string) int32 into plugins/sdk/host_http.go (//go:build tinygo) and call sdk.Fail in the three plugins. |

## 6. Cele 15 fișiere mari (plus #16 `off_trail_router.ts`) și planul de spargere

Fiecare fișier are mai jos liniile exacte și modulele țintă în care se sparge fără a schimba comportamentul:

1. **`app/lib/routes/navigation_screen.dart` (6.102 linii — `F-NAV`):**
   - `162–261` (`applyTrailMarkingToManeuvers`, `buildNavLockSnapshot`) → `app/lib/services/navigation/nav_lock_screen_presenter.dart`
   - `1458–1677` (`_buildGpsHealthBanners`, `_gpsHealthPill`) → `app/lib/components/navigation/nav_gps_health_banners.dart`
   - `2249–2498`, `2029–2060` (trail switching + `_maneuverStartMetersForResponse`) → `app/lib/services/navigation/nav_trail_switch_controller.dart`
   - `2602–3956` (SOS outbox, BLE mesh handlers, responder routing, relay flush) → `app/lib/services/navigation/nav_sos_coordinator.dart`
   - `2819–3038` (Live Group create/join/leave + BLE merge) → `app/lib/services/navigation/nav_group_actions_controller.dart`
   - `1343–1456`, `5477–5842` (voice cues, turn wake, climbs, return-to-start) → `app/lib/services/navigation/smart_outdoor_coordinator.dart`
   - `4540–4688`, `5844–6102` (salvare GPX, pin highlight, exit modal) → `app/lib/components/navigation/nav_post_tour_actions.dart`
2. **`web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte` (3.116 linii — `WEB-01`):**
   - `141–148`, `508–551` → `web/src/lib/navigation/nav_session_persistence.ts`
   - `149–170`, `668–1091` (straturi MapLibre, progress gradient, off-trail/rescue/GSM) → `web/src/lib/navigation/nav_map_layers.ts`
   - `1093–1240` (`gatherCorridorObstacles` + reroute local/hybrid) → `web/src/lib/navigation/nav_reroute_controller.ts`
   - `1242–1711`, `2477–2538` (live, rapoarte, SOS, grupuri, SSE) → `web/src/lib/live/nav_live_coordinator.ts`
   - `1738–2163` (`runCoastingTick`, `handleGpsFix`, `handleReverseDirection`) → `web/src/lib/navigation/nav_gps_pipeline.ts` (rămân ~600 linii UI în `+page.svelte`).
3. **`app/lib/theme/icons.dart` (3.013 linii — `CORE-06`):**
   - Liniile `4–992` (`iconsMap`, 987 iconițe Material nefolosite) se **șterg complet** (`CORE-06`). Verificatorul a **respins (`CORE-07`)** spargerea `fontAwesomeIconsMap` (2.014 linii) deoarece tabela completă e necesară la runtime pentru categorii de pe server, GPX `<sym>` și paritate cu web-ul.
4. **`web/src/routes/trail/edit/[id]/+page.svelte` (2.720 linii — `WEB-02`):**
   - `204–270` → `web/src/lib/trail_edit/trail_edit_schemas.ts`
   - `615–863`, `1997–2181` → `web/src/lib/trail_edit/waypoint_merge_controller.ts`
   - `938–1508`, `2183–2213` → `web/src/lib/trail_edit/route_drawing_controller.ts`
   - `1520–1654` → `web/src/lib/trail_edit/route_crop_controller.ts`
   - `1713–1921` → `web/src/lib/trail_edit/duplicate_photo_cloner.ts` (rămân ~650 linii formular/layout).
5. **`app/lib/util/navigation/off_trail_router.dart` (2.338 linii — `F-NAV`):**
   - `1–183` (modele & `_IntMinHeap`) → `app/lib/util/navigation/off_trail_types.dart`
   - `219–851`, `1911–2338` (grid DEM + A* unic partajat între rejoin și rescue) → `app/lib/util/navigation/off_trail_astar_kernel.dart`
   - `852–1337` (Valhalla hybrid/access/point HTTP) → `app/lib/util/navigation/off_trail_valhalla_client.dart`
   - `1504–1910` (poligoane, tangent escape, Chaikin/LOS smoother) → `app/lib/util/navigation/off_trail_path_smoother.dart`
6. **`app/lib/store/local_trail_store.dart` (2.288 linii — `CORE-05`):**
   - `69–405` → `app/lib/store/local_trail_decisions.dart`
   - `406–1135` → `app/lib/store/local_trail_writes.dart`
   - `1137–1452` → `app/lib/store/local_trail_queries.dart`
   - `1454–1929` → `app/lib/store/local_trail_drain_bookkeeping.dart`
   - `36–68`, `1930–2288` → `app/lib/store/guest_trail_store.dart` (cu re-export barrel în `local_trail_store.dart`).
7. **`db/routes/trail_live.go` (2.238 linii — `GO-01`):**
   - `1–289`, `425–619`, `2022–2068` (router, `Heartbeat`, `TrailSummary`, `Stream`) → `db/routes/trail_live.go`
   - `29–59`, `76–98`, `291–360`, `621–977` → `db/routes/trail_live_reports.go`
   - `61–72`, `100–131`, `362–423`, `451–471`, `979–1808` → `db/routes/trail_live_sos.go`
   - `1810–2020` → `db/routes/trail_live_push.go`
   - `2070–2238` → `db/routes/trail_live_gc.go`
8. **`app/lib/components/navigation/group_sheet.dart` (2.092 linii — `F-NAV`):**
   - `31–164` → `app/lib/components/navigation/group_format_utils.dart`
   - `935–1588` → `app/lib/components/navigation/group_active_cards.dart`
   - `1589–1745`, `1929–2077` → `app/lib/components/navigation/group_join_and_members.dart`
   - `1746–1928` → `app/lib/components/navigation/group_plan_subpage.dart`
9. **`app/lib/routes/trail_create_screen.dart` (1.934 linii — `TRAIL-09`):**
   - `481–1342` (mod salvare, poze, network/conflict, invalidare) → `app/lib/util/trail/trail_save_coordinator.dart`
   - `1572–1934` (`TrailForm`, `_TrackTransformSwitches`) → `app/lib/components/trail/trail_form.dart`
   - `1–480`, `1344–1570` rămân ca scaffold hartă/sheet în `trail_create_screen.dart`.
10. **`app/lib/services/navigation/nav_track_progress_controller.dart` (1.912 linii — `F-NAV`):**
    - `37–150` (`DisplayPosition`, `DisplaySnapper`) → `app/lib/util/navigation/display_snapper.dart`
    - `524–627`, `1871–1885` (worker isolate & solar) → `app/lib/services/navigation/nav_worker_coordinator.dart`
    - `1190–1229`, `1429–1851` (off-trail gate, backtrack, reroute) → `app/lib/services/navigation/off_trail_coordinator.dart`
    - `1230–1428` (wrong-direction, alternate route, switch offers) → `app/lib/services/navigation/route_deviation_detectors.dart`
11. **`app/lib/services/ble/sos_crypto_and_outbox.dart` (1.883 linii — `SAFE-03`):**
    - `14–270` → `app/lib/services/ble/ble_sos_crypto.dart`
    - `272–817`, `1822–1883` → `app/lib/services/ble/sos_outbox_models.dart`
    - `819–1820` → `app/lib/services/ble/sos_outbox_store.dart`
12. **`app/lib/routes/route_planner_screen.dart` (1.860 linii — `PLAN-06`):**
    - `140–153`, `937–1194` → `app/lib/components/route_planner/planner_poi_controller.dart`
    - `155–160`, `1196–1398` → `app/lib/components/route_planner/planner_trail_view_controller.dart`
    - `124–136`, `301–385`, `440–480` → `app/lib/components/route_planner/planner_off_grid_coordinator.dart`
    - `270–299`, `1400–1461`, `1650–1860` → `app/lib/components/route_planner/route_intelligence_bar.dart`
13. **`web/src/lib/live/live_client.ts` (1.854 linii — `WEB-03`):**
    - `1–268` → `live_types.ts`; `270–450, 578–614` → `live_wire.ts`; `452–576, 616–929, 1082–1113` → `live_reports_sos.ts`; `931–1080` → `live_web_push.ts`; `1115–1569` → `live_groups.ts`; `1571–1854` → `live_stream.ts` (sub `web/src/lib/live/`).
14. **`app/lib/routes/map_screen.dart` (1.851 linii — `MAP-18`):**
    - Extrage 5 fișiere (controale hărți, evenimente cluster/pin, mapări search, sheet-uri de stare/offline, overlay-uri), lăsând `MapScreen` ca un coordonator de ~500 linii.
15. **`app/lib/provider/route_anchor_provider.dart` (1.837 linii — `PLAN-07`):**
    - `19–180` → `app/lib/provider/route_anchors_state.dart`
    - `196–216`, `231–645`, `994–1023`, `1294–1302` → `app/lib/services/route_segment_resolver.dart`
    - `780–932` → `app/lib/services/route_snap_helper.dart`
    - Mutațiile de graf și undo/redo (~600 linii) rămân în `route_anchor_provider.dart`.
16. **`web/src/lib/navigation/off_trail_router.ts` (1.823 linii — `WEB-04`):**
    - `61–378` → `off_trail_geometry.ts`; `380–569` → `off_trail_terrain_cost.ts`; `571–767` → `off_trail_smoothing.ts`; `1157–1319` + `1652–1805` → `off_trail_metrics.ts`; `1393–1823` → `direct_rescue_router.ts` (sub `web/src/lib/navigation/`).

*Alte fișiere mari cu plan concret de spargere confirmat în L3:* `sos_banner_and_dialog.dart` (1.750L, `SAFE-04`), `settings_offline_regions_screen.dart` (1.712L, `MAP-19`), `db/services/trailmerge/service.go` (1.642L), `db/routes/trail_highlights.go` (1.380L) și `db/services/live/memory_store.go` (1.339L, `GO-02`), `trail_live_service.dart` (1.611L, `TRAIL-10`), `sos_controller.dart` (1.472L, `SAFE-05`), `ble_mesh_protocol.dart` (1.411L, `SAFE-06`), `elevation_profile.dart` (1.309L, `TRAIL-11`), `tour_done_screen.dart` (1.265L, `TRAIL-12`), `trail_highlights_repository.dart` (1.246L) și `trail_quick_filter_bar.dart` (1.158L, `TRAIL-13`).

## 7. Optimizări (L4 & căi fierbinți per-GPS-fix)

### 7.1 Inventar complet per-GPS-fix în `navigation_screen.dart` și `nav_fix_pipeline.dart`

### 1. Synchronous Per-Fix Pipeline & Detectors (`NavFixPipeline.onPosition` + `_subscribeToPositionStream`)

Total per-GPS-fix detectors/stages executed on the stream path: **21 sequential stages** (`#1–#6` inside `NavFixPipeline.onPosition`, `#7–#21` inside `_subscribeToPositionStream` and downstream match handlers).

| # | Stage / Detector | Entry Call Site | Implementation Location | Thread / Isolate | Complexity | Notes |
|---|---|---|---|---|---|---|
| 1 | Raw `Position -> NavFix` & seed check | `nav_fix_pipeline.dart:199-233` | `nav_fix_pipeline.dart:45-64` | UI isolate | `O(1)` | Early-returns `isSeed: true` bypassing gates/Kalman/engine. |
| 2 | Cold-start warm-up gate (`DI-1`) | `nav_fix_pipeline.dart:239-244` | `cold_start_warmup_gate.dart` | UI isolate | `O(1)` | 6 fixes < 12 m or 15 s fallback. |
| 3 | Recent step lookup + `FixPlausibilityGate.evaluate` | `nav_fix_pipeline.dart:253-262` | `mountain_power_engine.dart`, `fix_plausibility_gate.dart` | UI isolate | `O(s)` | Linear scan over 5-min step queue in `_engine.recentSteps`, then `O(1)` gate. |
| 4 | `MountainPowerEngine.ingestGpsFix` | `nav_fix_pipeline.dart:265-273` | `mountain_power_engine.dart:284-340` | UI isolate | `O(s)` | `_cadenceAt` scans recent step window; updates vehicle & stationary state. |
| 5 | `StepKalmanFilter.update` | `nav_fix_pipeline.dart:282-287` | `step_kalman_filter.dart` | UI isolate | `O(1)` | Fixed 4×4 Kalman update (resets on gate re-anchor). |
| 6 | `LookaheadTrailSmoother.smooth` (`DI-3`) | `nav_fix_pipeline.dart:305-318` | `lookahead_trail_smoother.dart:71-110` | UI isolate | `O(log n)` w/ hint, **`O(n)` w/o hint** | `_activeTrailSegmentHint()` (`navigation_screen.dart:1717-1732`) is `O(log n)` when `lastMatchedAlongTrackM != null`; falls back to `O(n)` full-trail scan before first match (**NAV-21**). |
| 7 | `GpsHealthWatchdog` (`onRawFix`, `onAcceptedFix`/`onRejectedFix`) | `navigation_screen.dart:1141-1151` | `gps_health_watchdog.dart` | UI isolate | `O(1)` | Ring buffer of recent fix timestamps & accuracy verdicts. |
| 8 | DEM sampling + Baro anchor (`onTerrainElevation`) | `navigation_screen.dart:1167-1179` | `dem_tile_grid.dart:453-464`, `navigation_stats_provider.dart` | UI isolate | `O(1)` | Bilinear tile lookup in LRU map; enqueues async tile fetch if online & missing. Runs **after** stage 6 read `baroAltitudeM` (**NAV-04**). |
| 9 | `CooperativeGpsFusion.fuse` + `GroupConsensusGuard` | `navigation_screen.dart:1198-1202` | `nav_track_progress_controller.dart`, `cooperative_gps_fusion.dart:188-340` | UI isolate | `O(p)` | Scans peers for proximity/consensus; `O(1)` when not in a group. |
| 10 | `NavTrackProgressController.onFilteredFix` | `navigation_screen.dart:1228` | `nav_track_progress_controller.dart:433-468` | UI isolate | `O(1)` | No-op in nav mode if `_trackMatcher != null`; publishes recording dot directly. |
| 11 | `Navigation.onPosition` (`RouteMapMatcher` + breadcrumb) | `navigation_screen.dart:1233-1243` | `navigation_provider.dart:157-214` | UI isolate | `O(m)` amortized (`O(1)` windowed) | Appends `Wpt`, matches Valhalla `shape` (`<= 500` pts), triggers `ref.listen(_navProviderInstance)` (`4774`). |
| 12 | `NavigationStatsNotifier.onFilteredFix` (`WeightedGpsAltitudeFilter`) | `navigation_screen.dart:1244` | `navigation_stats_provider.dart:326-420`, `weighted_gps_altitude_filter.dart` | UI isolate | `O(1)` | Fixed 8-sample window EWMA; bypassed if baro stops > 10 s (**NAV-04**). |
| 13 | `ReturnToStartDetector.evaluate` | `navigation_screen.dart:1248-1253` | `return_to_start_detector.dart:90-180` | UI isolate | `O(1)` | Distance to `_startLat/_startLon` + excursion peak + stationary timer check. |
| 14 | `NavCameraFollowController.onFix` | `navigation_screen.dart:1254-1267` | `nav_camera_follow_controller.dart` | UI isolate | `O(1)` | Bearing/speed follow & optional camera animation. |
| 15 | `TrackPositionMatcher.matchDetailed` + `EtaCalculator` | `navigation_screen.dart:1282-1295` | `nav_track_progress_controller.dart:960-1026`, `track_position_matcher.dart` | Worker isolate (`_terrainWorker != null`) or UI isolate fallback | `O(1)` amortized (200 m bucket) + `O(log n)` ETA; **`O(n)`** if >3.2 km fallback | Dispatched off-UI when `_terrainWorker` is up; runs synchronously on UI isolate until worker spawn completes or in test mode. |
| 16 | `DisplaySnapper.update` + `GpsPaceCoaster.ingestFix` + `sideOfTrail` | `nav_track_progress_controller.dart:1043-1086` | `nav_track_progress_controller.dart:53-149`, `gps_pace_coaster.dart`, `off_trail_side.dart:14-54` | UI isolate | `O(log n)` | Runs inside `applyNavMatchDetail` after match returns. |
| 17 | `OffTrailAlertGate.update` (+ `_refreshBacktrackCandidate` on enter) | `nav_track_progress_controller.dart:1088-1091, 1190-1224` | `off_trail_alert_gate.dart`, `backtrack_route.dart:61-106`, `nav_track_progress_controller.dart:1429-1496` | UI isolate | `O(1)` steady; **`O(B + k*n)`** on `leftTrail` / reroute | Copies full breadcrumb `O(B)` and linear-scans all `n` trail points per hop (**NAV-05**). |
| 18 | `AlternateRouteDetector.observe` | `nav_track_progress_controller.dart:1092-1096, 1266-1287` | `alternate_route_detector.dart` | UI isolate | `O(1)` (async Valhalla HTTP on trigger) | Evaluates approach stability over 3 samples; triggers `_fetchAlternate` at most after 2 gated checks. |
| 19 | `WrongDirectionDetector.evaluate` | `nav_track_progress_controller.dart:1100-1106, 1230-1264` | `wrong_direction_detector.dart:60-138` | UI isolate | `O(1)` | Checks monotonic reverse fixes & 25 m hairpin guard (`DJ-4`). |
| 20 | `OffTrailRouter` (off-trail reroute when > threshold & gated) | `nav_track_progress_controller.dart:1157-1163, 1627-1729` | `off_trail_router.dart:219-850`, `nav_terrain_worker_isolate.dart:699-770` | Worker isolate (`_terrainWorker != null`) | **`O(n + G log G)`** (`G <= 32,400` grid cells) | Always runs `_refreshBacktrackCandidate` **`O(B + k*n)` on UI isolate** before sending `'reroute'` to worker; races when sheet open (**NAV-02**). |
| 21 | `NavLiveSyncController.onLiveCommunityFix` (Waze prompt, BLE group, group alerts, SOS responder rescue route) | `navigation_screen.dart:1297-1300` | `nav_live_sync_controller.dart:280-303`, `navigation_screen.dart:2602-2625, 3882` | UI isolate | `O(r + p)` steady; **`O(n + G log G)`** on SOS responder gate | `_onSosCommunityFix` calls `OffTrailRouter.computeDirectRescueRoute` **synchronously on UI isolate** when responding to SOS (**NAV-03**). |

*(Note: Stages 16–20 execute inside `applyNavMatchDetail` for every matched navigation fix.)*

### 2. Per-Fix Listeners & Subscriptions Attached in `NavigationScreen` / Widgets

Total active per-fix listener callbacks triggered synchronously/reactively per GPS fix: **14 distinct listener registrations** (resulting in **17 callback executions per matched fix** because 3 callbacks are double-registered on both `liveTrackMeters` and `etaListenable`, **NAV-01**).

| # | Observable / Provider | Listener Callback | Registration Location | Triggered Per Fix? | Complexity per Invocation | Issue |
|---|---|---|---|---|---|---|
| 1 | `_positionStream` | `_subscribeToPositionStream` body | `navigation_screen.dart:1125` | Every GPS fix | Sum of Stages #1–#21 | — |
| 2 | `_trackProgress.displayPosition` | `_onDisplayPositionChanged` -> `_cameraFollow.animateMarkerTo` | `navigation_screen.dart:681, 1749` | Every fix (or stationary hold) | `O(1)` | Updates map puck source. |
| 3 | `_trackProgress.etaListenable` | `syncMiniBarDistance` | `navigation_screen.dart:729` | Every matched fix | `O(1)` | Also fires on `_statsProviderInstance` (`730`). |
| 4 | `_trackProgress.liveTrackMeters` | `_syncSwitchedManeuverIndex` | `navigation_screen.dart:733, 2425` | Every matched fix | `O(log M)` / maneuver scan | **Double-fired** with #5 (**NAV-01**). |
| 5 | `_trackProgress.etaListenable` | `_syncSwitchedManeuverIndex` | `navigation_screen.dart:734, 2425` | Every matched fix | Same as #4 | **Double-fired** with #4 (**NAV-01**). |
| 6 | `_trackProgress.etaListenable` | `_lockScreenSyncListener` (`_syncLockScreenSnapshot`) | `navigation_screen.dart:875, 2144` | Every matched fix | `O(M + m)` (`ref.read(trailProvider)` + `ref.read(_navProviderInstance)` + `applyTrailMarkingToManeuvers`) | **Quad-attached** (#6–#9); runs **2×/fix** (`liveTrackMeters` + `etaListenable`), hashes full route shape via `ref.read` (**NAV-01**). |
| 7 | `_trackProgress.liveTrackMeters` | `_lockScreenSyncListener` (`_syncLockScreenSnapshot`) | `navigation_screen.dart:876, 2144` | Every matched fix | Same as #6 | Same (**NAV-01**). |
| 8 | `_trackProgress.offTrailListenable` | `_lockScreenSyncListener` (`_syncLockScreenSnapshot`) | `navigation_screen.dart:877, 2144` | On off-trail state transitions | Same as #6 | — |
| 9 | `_trackProgress.solarForecastListenable` | `_lockScreenSyncListener` (`_syncLockScreenSnapshot`) | `navigation_screen.dart:878, 2144` | On solar recompute | Same as #6 | — |
| 10 | `_trackProgress.liveTrackMeters` | `_onProgressVoiceTick` (`_evaluateVoiceCues`, `_evaluateTurnWake`, `_evaluateClimbsAndWaypoints`) | `navigation_screen.dart:989, 1399` | Every matched fix | `O(c + w log w)` | **Double-fired** with #11; scans climbs & sorts waypoints twice per fix (**NAV-01**). |
| 11 | `_trackProgress.etaListenable` | `_onProgressVoiceTick` | `navigation_screen.dart:990, 1399` | Every matched fix | `O(c + w log w)` | **Double-fired** with #10 (**NAV-01**). |
| 12 | `_trackProgress.offTrailListenable` | `_evaluateTurnWake` | `navigation_screen.dart:5500, 5537` | On off-trail transitions | `O(M)` bounded advance | Scans maneuvers when active. |
| 13 | `_trackProgress.wrongDirectionPrompt` | `_onWrongDirectionChanged` | `navigation_screen.dart:991, 1405` | On wrong-dir transitions | `O(1)` | Updates TTS / turn wake on state flip. |
| 14 | `_gpsWatchdog.snapshotNotifier` | `_onWatchdogSnapshotForVoice` | `navigation_screen.dart:984, 1413` | On watchdog issue changes | `O(1)` | — |
| 15 | `ref.listenManual(_statsProviderInstance)` | Frozen/walked-distance/baro mirror + `_syncCoasterTimer` | `navigation_screen.dart:797-805`, `730` | Every accepted non-frozen fix & 1 s tick | `O(1)` | `distanceMeters`/`elapsed` updates. |
| 16 | `ref.listen(_navProviderInstance)` (`build`) | `_syncLockScreenSnapshot` (maneuver change) + `_mapSources.pushBreadcrumbSources` (breadcrumb length change) | `navigation_screen.dart:4774-4783` | On breadcrumb append (`O(1)`), maneuver advance | `O(1)` per crumb; `O(B)` every 250 crumbs (`simplifyBreadcrumbForMap`) | Incremental GeoJSON push every crumb when `_mapShown`. |
| 17 | `_liveSync.nearbyPromptReport` | `_onNearbyPromptChanged` | `navigation_screen.dart:873, 2100` | When entering/leaving `< 150 m` of a report | `O(1)` | Posts/clears background proximity notification. |

### 7.2 Constatări de performanță grupate

#### Baterie / CPU / per-GPS-fix & UI
- **`MAP-03` (`high`, `app/lib/services/massif_offline_pack_service.dart:829-863` (+3)):** MassifOfflinePackService bypasses TileRepositoryStatus and drops cancelToken/progress for region archives — *Cost / complexitate:* Three coupled defects: (1) TileRepositoryManager.startVectorDownload/startDemDownload mint an internal CancelToken and MassifOfflinePackService does not forward cancelToken or onProgress, so tapping Cancel on a massif pack leaves an in-flight multi-MB .pmtiles transfer running to completion with frozen progress; (2) bypassing TileRepositoryStatus leaves tileRepositoryStatusProvider empty so tapping the same region in the list starts a concurrent second download writing to the same .part file; (3) TrailGettingThereCard never invalidates regionListNotifierProvider after massif download.
- **`PLAN-01` (`high`, `app/lib/components/route_planner/settings_tab.dart:140-186` (+3)):** FitnessPaceLevel is double-applied to Valhalla-routed segments and desyncs duration readouts across planner tabs — *Cost / complexitate:* After switching bucket or toggling SAC/steep in SettingsTab, costingOptionsFor scales walking_speed/cycling_speed by paceLevel.speedMultiplier so Valhalla returns an already-scaled segment.durationSeconds; RouteIntelligenceAnalyzer then multiplies by paceLevel.durationMultiplier a second time (e.g., 1.28 * 1.28 = 1.64x for relaxed), while RouteAnchorsState.estimatedDurationSeconds and cumulativeStatsByAnchorId do not, causing RouteIntelligenceBar, RouteAnchorListTab, and ElevationTab to show conflicting durations.
- **`PLAN-02` (`high`, `app/lib/components/route_planner/settings_tab.dart:156-186` (+2)):** SettingsTab calls switchProfile on SAC/steep toggles, wiping undo/redo history and overwriting off-grid and edit-mode segments — *Cost / complexitate:* Changing maxSacGrade or avoidSteepHills in SettingsTab invokes switchProfile before RoutePlannerScreen's ref.listen(maxSacGradeProvider/avoidSteepHillsProvider) runs updateRoutingConstraints. This permanently clears undoStack/redoStack, re-routes SegmentState.offGrid legs via Valhalla (losing user off-grid choices), and in edit mode re-routes unedited GPX segments onto roads.
- **`PLAN-03` (`high`, `app/lib/components/route_planner/route_anchor_list_tab.dart:329-339` (+1)):** Multi-day planner never receives huts, shelters, water points, or DEM grid in production — *Cost / complexitate:* The Snap-to-huts switch in MultiDayPlannerScreen defaults to ON, but RouteAnchorListTab leaves hutsAndShelters and waterPoints empty on MultiDayItinerarySeed and MultiDayPlannerScreen never queries PlannerPoiService for the route bbox or passes terrainDemGrid. Real users never get hut-snapping, water-source stage bonuses, or DEM ridge-sunset checks.
- **`PLAN-16` (`high`, `app/lib/util/route/track_position_matcher.dart:347-390`):** TrackPositionMatcher._nearestInWindow scans the entire track polyline linearly during off-trail movement — *Cost / complexitate:* On every GPS fix while off-trail (crossTrackMeters > entryThreshold), _advanceCorridorAlong calls _nearestInWindow which scans all 0.._shape.length-2 segments on every fix instead of binary-searching _cumulative.
- **`WEB-06` (`high`, `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1135-1143` (+1)):** Per-fix querySourceFeatures scans run in navigate/+page.svelte before the 15m move gate — *Cost / complexitate:* Every GPS fix while off-trail (even stationary or moving < 15m) calls gatherCorridorObstacles(), which executes three unfiltered map.querySourceFeatures('openmaptiles', { sourceLayer }) queries ('building', 'water', 'transportation') and builds polygon sets only to immediately discard them at line 1142.
- **`WEB-07` (`high`, `web/src/lib/components/navigation/live_elevation_sheet.svelte:354-369` (+2)):** live_elevation_sheet.svelte runs O(S*N) Salvamont scan and full canvas redraw on every GPS fix — *Cost / complexitate:* Because alongTrackMeters updates on every GPS fix and 1Hz coasting tick, the canvas $effect re-runs at >=1Hz and performs 108 * pts.length equirectangular distance comparisons for Salvamont points (over 1,000,000 iterations per fix on a 10,000-point trail), plus full min/max scans, two sliceWindow passes, and full Path2D stroke redraws.
- **`XDUP-06` (`high`, `app/lib/services/navigation/nav_track_progress_controller.dart:1429-1452` (+3)):** Route trackers re-walk entire route polyline linearly O(N) per GPS fix (and O(B*N) for backtrack) — *Cost / complexitate:* Every GPS fix runs full-route linear scans (`O(N)` per fix) on long alpine/multi-day tracks, and `NavTrackProgressController.computeBacktrackRoute` calls `_crossTrackToTrailM` inside a loop over breadcrumbs (`O(B * N)`).
- **`CORE-10` (`medium`, `app/lib/services/journal/my_hikes_repository.dart:48-61` (+1)):** MyHikesRepository executes N+1 ObjectBox queries and synchronous GPX XML parsing per local trail — *Cost / complexitate:* `readOwnLocalTrails` / `readGuestLocalTrails` already queries ObjectBox for all matching `TrailEntity` rows (`includeGpx: false`), and then `MyHikesRepository` runs an extra single-row ObjectBox query (`_findEntityByLocalId` or `_findEntityById`) for every single trail, plus synchronously parses `entity.gpxData` XML on the main isolate.

- **`MAP-01` (`medium`, `app/lib/components/base/trail_map.dart:109-149` (+3)):** TrailMap.build synchronously decodes/encodes ~270 KB style JSON three times on every rebuild — *Cost / complexitate:* Every parent rebuild of TrailMap — including every 60 fps elevation-profile scrub tick in TrailDetailMapScreen (which passes elevationMarkerPosition) or waypoint selection — synchronously runs 3 jsonDecode calls and 2 jsonEncode calls on the ~270 KB MapLibre style JSON on the UI isolate.
- **`MAP-02` (`medium`, `app/lib/components/map/route_segment_layer.dart:63-85` (+2)):** RouteSegmentLayer.update skips re-adding source and layers on a new StyleController after style swap — *Cost / complexitate:* When the user toggles theme or map overlay in RoutePlannerScreen, MapLibre fires onStyleLoaded with a new StyleController that has no route-segments source/layers; RouteSegmentLayer.update sees _added == true, skips addSource/addLayer, calls updateGeoJsonSource on a nonexistent source, throws (swallowed by .ignore()), and all planned route lines disappear.
- **`MAP-04` (`medium`, `app/lib/routes/settings_offline_regions_screen.dart:1475-1481` (+3)):** MassifPacksSection recomputes massif estimates and trail/region matches for all 32 cards on every build — *Cost / complexitate:* Every rebuild of _MassifPacksSection (including every search keystroke and every massif download progress tick) invokes estimateMassifPack + isMassifReadyOffline per visible card, each scanning all trails via resolveMassifForTrail (RegExp split + diacritic stripping + Haversine) and all regions twice (up to 64 full passes across trails and regions per frame).
- **`MAP-05` (`medium`, `app/lib/routes/settings_offline_regions_map_screen.dart:75-84` (+1)):** SettingsOfflineRegionsMapScreen never resets _polygonAdded on style reload, dropping region outline on theme change — *Cost / complexitate:* A theme toggle (or style reload) calls controller.setStyle(json), which drops all custom sources/layers and invokes onStyleLoaded with a new StyleController; because _polygonAdded remains true, _maybeDrawPolygon() returns immediately and the region boundary fill/line disappears.
- **`MAP-07` (`medium`, `app/lib/routes/map_screen.dart:627` (+2)):** MapScreen.build mutates controller/sheet fields directly and rebuilds unclustered markers on every rebuild — *Cost / complexitate:* Clearing _controller/_style inside build() violates pure build semantics (if hibernation flickers mid-build or parent aborts, state is already mutated), and _markerLookupTrails + buildUnclusteredTrailMarkers reconstruct up to 60 ml.Marker + MapMarkerGestures widget subtrees on every unrelated MapScreen rebuild (selection, activeGroup, SOS state, filter badge).
- **`MAP-21` (`medium`, `app/lib/util/map/trail_flyover_controller.dart:227-256`):** TrailFlyoverController._smoothedBearingAt scans _vertices from index 0 on every animation frame — *Cost / complexitate:* During a 15 s flyover (~900 ticks at 60 fps), `_smoothedBearingAt` linearly iterates from `i = 0` to `winStart` on every frame (`O(N)` per tick) even though `_vertices` is monotonically sorted by `cumDistM` and `_interpolatePosition` already binary-searches it.
- **`MAP-22` (`medium`, `app/lib/services/massif_offline_pack_service.dart:449-465` (+2)):** _prepareTrailsForProfile strips waypoint photo names, overwriting ObjectBox waypoint photos when includePhotos is false — *Cost / complexitate:* Passing a photo-stripped Trail into TrailDownloadService.downloadTrail persists `WaypointEntity.photos = []` into ObjectBox and replaces `TrailEntity.waypoints` via `TrailEntity.fromModel`, erasing remote photo references (and existing `waypoint.localPhotos` if re-downloaded with `includePhotos: false`).
- **`MAP-24` (`medium`, `app/lib/routes/map_screen.dart:423-456` (+1)):** trailPolylineProvider future lacks onError handler in MapScreen._selectTrail and ProfileTrailMapScreen._selectTrail — *Cost / complexitate:* Unlike the adjacent `trailProvider(trailId).future` call at map_screen.dart:424-436 (which handles `onError`), a failed polyline fetch rejects an unhandled Future.
- **`NAV-01` (`medium`, `app/lib/routes/navigation_screen.dart:733-734` (+4)):** Double listener registration on liveTrackMeters and etaListenable runs lock-screen ref.reads and voice/climb ticks twice per GPS fix — *Cost / complexitate:* Every matched GPS fix mutates both _liveTrackMeters (line 1099) and _etaNotifier.value (line 1135/1166), synchronously executing _syncSwitchedManeuverIndex, _syncLockScreenSnapshot (including ref.read(trailProvider) + ref.read(_navProviderInstance) + applyTrailMarkingToManeuvers, explicitly banned from the per-fix hot path by lines 1127-1130), and _onProgressVoiceTick (climb scan + waypoint sort) TWICE per GPS fix on the UI isolate.
- **`NAV-05` (`medium`, `app/lib/util/navigation/backtrack_route.dart:68-96` (+3)):** computeBacktrackRoute allocates full breadcrumb O(B) and linear-scans all n trail segments O(k*n) on UI isolate per off-trail trigger/reroute — *Cost / complexitate:* Every off-trail alert, Abatere sheet open, and off-trail reroute copies the entire session breadcrumb O(B) on the UI isolate (even when returning null after 1000 m), and each backward hop calls _crossTrackToTrailM which scans all n _navTrackPoints segments O(k*n) instead of using TrackPositionMatcher's 200 m spatial grid.
- **`NAV-11` (`medium`, `app/lib/util/navigation/cooperative_gps_fusion.dart:282-286` (+1)):** CooperativeGpsFusion peer freshness window drifted 2.5x between Dart (30s) and TypeScript (12s) while GroupConsensusGuard exists only in Dart — *Cost / complexitate:* A peer fix between 12 s and 30 s old is fused on mobile (Dart) yet rejected as stale on Web (TS), and mobile adds GroupConsensusGuard hold suppression absent on Web, producing divergent group-fused tracks and tether drops.
- **`OPS-27` (`medium`, `scripts/unpublish_long_trails.py:112-125` (+1)):** `unpublish_long_trails.py` lacks `--max-hours > 0` validation (`--max-hours 0 --apply` unpublishes all OSM trails) — *Cost / complexitate:* Passing `--max-hours 0` or negative values builds `duration>0` and unpublishes every public OSM-imported trail in production when `--apply` is passed.
- **`OPS-30` (`medium`, `deploy/Dockerfile.db:4-12` (+3)):** `deploy/Dockerfile.db` and `db/Dockerfile` download `curl` & `pmtiles` without SHA256 verification and run as root — *Cost / complexitate:* Unverified third-party release tarballs during image build and root UID 0 execution in `db` and `web` containers.
- **`PLAN-04` (`medium`, `app/lib/util/route/segment.dart:84-122` (+1)):** Inserting an anchor on a routed segment discards Valhalla trace-attributes spans and segment duration — *Cost / complexitate:* Tapping an existing SegmentState.routed line to insert an anchor splits the polyline without cancelling in-flight fetches for key, clears durationSeconds and typedSpans, and never calls _resolveTraceAttributes on the two new routed halves — silently replacing OSM surface/waytype/SAC metadata with DEM geometry guesses and falling back to flat-speed ETA.
- **`PLAN-05` (`medium`, `app/lib/routes/trip_assistant_screen.dart:54-62` (+2)):** TripAssistantScreen omits user fitnessPaceProvider and terrainDemGrid from TripAssistantScorer.evaluate — *Cost / complexitate:* Trip Assistant always evaluates durations and sunset safety at moderate pace (ignoring the user's saved FitnessPaceLevel) and allocates a fresh empty DemTileGrid() on every rebuild instead of passing tileProxyServerProvider?.terrainDemGrid, degrading ridge-sunset warnings to astro sunset.
- **`PLAN-12` (`medium`, `app/lib/routes/multi_day_planner_screen.dart:213-235`):** MultiDayPlannerScreen.build() synchronously runs track extraction, DP splitting, and sunset calculation on every slider tick — *Cost / complexitate:* Every slider drag pixel triggers setState and re-runs extractTrackPointsFromSegments + 500m densification + O(k * m^2) DP + per-stage computeLocalRidgeSunset synchronously on the UI thread, and changing stage count recreates the entire Scaffold via DefaultTabController(key: ValueKey(tabCount)).
- **`PLAN-13` (`medium`, `app/lib/routes/route_planner_screen.dart:486-502` (+2)):** RoutePlannerScreen.build() and RouteAlertsBanner.build() recompute route analytics and O(E*W) dry-stretch checks on every UI tap — *Cost / complexitate:* Tapping a POI, selecting an anchor, toggling Trail View, or tapping RouteAlertsBanner to expand/collapse re-runs full polyline analysis, span collection, difficulty classification, and O(polyline_edges * waterPoints) great-circle projection on the UI thread.
- **`PLAN-15` (`medium`, `app/lib/routes/route_planner_screen.dart:1311-1321`):** _queryTrailViewForCurrentViewport fires up to 10 sequential HTTP awaits inside a loop — *Cost / complexitate:* Every map pan with Trail View active waits through up to 10 serial network round-trips before updating the map layer, increasing latency and stale-query churn.
- **`PLAN-21` (`medium`, `app/lib/components/route_planner/travel_profile_sheet.dart:40-53` (+1)):** showTravelProfileSheet shows hardcoded English bucket labels and descriptions instead of localized strings — *Cost / complexitate:* Romanian users see English-only travel profile cards when starting a route/recording from the map or trail picker, even though localizedLabel/localizedDescription already exist and are used in SettingsTab.
- **`SAFE-01` (`medium`, `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:443-459` (+2)):** MountainMotionPlugin.kt wakeSentinelMode leaves accelerometer unbatched forever after step_wake — *Cost / complexitate:* On Android devices without TYPE_SIGNIFICANT_MOTION, armStationaryWakeInternal() registers the accelerometer without BATCH_REPORT_LATENCY_US (continuous wake-ups). Unlike significantTriggerListener (line 218), wakeSentinelMode only sets wakeSentinelMode = false without calling unregisterAccelSafe(sm) + startStepMonitoringInternal(). When Dart then calls startStepMonitoring() upon waking, `if (!accelRegistered)` is false, so the accelerometer stays unbatched at ~5 Hz for the rest of the hike instead of using the 5s hardware FIFO.
- **`TRAIL-04` (`medium`, `app/lib/routes/tour_done_screen.dart:57-118` (+4)):** TourDoneScreen parses GPX and reads photo bytes + EXIF synchronously on the UI isolate and loads full ObjectBox TrailEntity table — *Cost / complexitate:* UI jank / OOM risk on long hikes or large offline libraries: loading every TrailEntity with full gpxData strings and running multiple synchronous XML/EXIF parses freezes the UI thread on TourDoneScreen open and photo selection.
- **`TRAIL-14` (`medium`, `app/lib/components/trail/page/trail_getting_there_card.dart:123-131` (+2)):** TrailGettingThereCard remounts TrailheadStreetPreviewStrip on photo arrival, swallows download errors, and runs massif estimation in build — *Cost / complexitate:* Duplicate /live/street-preview network request on trails without train/parking/massif; silent failure on massif pack download errors; repeated massif pack calculations on every rebuild.
- **`TRAIL-16` (`medium`, `app/lib/components/trail/trail_panel.dart:225-270` (+5)):** Heavy GPX/metric/calorie computations run unmemoized inside widget build() methods — *Cost / complexitate:* Every parent rebuild (scroll/provider tick/slider drag/typing) re-iterates thousands of trackpoints on the UI thread.
- **`TRAIL-24` (`medium`, `app/lib/components/trail/trail_card.dart:46-58` (+3)):** Synchronous File.existsSync() in widget build() across 4 trail/tour widgets, and hardcoded kDefaultServerUrl in TrailCard and NearbyTrailRow — *Cost / complexitate:* Main-thread stat() syscalls during list scrolling and redundant photo-resolution duplication across card/row widgets; custom-server users get broken thumbnail URLs in TrailCard and NearbyTrailRow.
- **`CORE-11` (`low`, `app/lib/services/outbox/live_outbox.dart:735-801`):** LiveOutboxNotifier._flushOnce reloads store and emits Riverpod state on every loop item plus finally — *Cost / complexitate:* For a flush pass with N queued items, `_flushOnce` calls `_refreshStateFromStore()` after every item (even when `_dispatchItem` returned `false` and mutated nothing!) and `_runFlushLoop` calls `_refreshStateFromStore(flushing: false)` again in `finally`, causing N+1 serialized store snapshots, expired-item checks, and Riverpod rebuilds per pass.

- **`MAP-23` (`low`, `app/lib/services/massif_offline_pack_service.dart:887-946`):** MassifOfflinePackService.downloadMassifPack reports completedTrails: 0 on cancellation — *Cost / complexitate:* Cancelling a massif pack after N trails have already finished emits `completedTrails: 0` in the terminal cancelled event instead of N, misleading any progress observer.
- **`MAP-27` (`low`, `app/lib/components/map/location_follow_controller.dart:210-226` (+2)):** LocationFollowController and Map3dHint schedule stream rebinding and timers inside build() — *Cost / complexitate:* Side effects (`Stream.listen`/`cancel`, `Timer` creation, and `_hasShown` mutation) inside `build()` depend on rebuild timing rather than explicit state transitions.
- **`NAV-13` (`low`, `app/lib/util/navigation/off_trail_router.dart:1338-1371` (+3)):** Binary-search and linear interpolation over List<NavTrackPoint> duplicated in four navigation utilities — *Cost / complexitate:* Four copies of binary-search + linear interpolation over `NavTrackPoint.distanceM`, each with slightly different edge tolerances (`span > 0` vs `span > 1e-6`, NaN guards vs none) and separate point output shapes.
- **`OPS-28` (`low`, `scripts/enrich_trail_photos_commons.py:375-398` (+1)):** `enrich_trail_photos_commons.py` hardcodes `image/jpeg` for PNG/WebP, skips `_SSL_CTX`, and hardcodes `/usr/bin/curl` — *Cost / complexitate:* Uploading `.png`/`.webp` photos from Commons/Openverse labels them `image/jpeg` in multipart body; `urlopen` fails on macOS/Python without system CA bundle if `curl` is not at `/usr/bin/curl`.
- **`PLAN-30` (`low`, `app/lib/routes/route_planner_screen.dart:1218` (+4)):** Hardcoded inline Romanian/English UI strings bypass AppLocalizations across 4 planner components — *Cost / complexitate:* Untranslated English strings ('Trail View', 'Off-grid') appear in Romanian mode, and inline isRo branches in TripAssistantScreen, RouteAlertsBanner, and PlannerPoiFilterBar bypass ARB localization files.
- **`PLAN-33` (`low`, `app/lib/provider/route_anchor_provider.dart:92-106`):** RouteAnchorsState.orderedSegments walks beforeAnchorId -> afterAnchorId without a visited-id cycle guard — *Cost / complexitate:* If segments ever contain a cycle (e.g., from a future anchor/segment bug or test fixture), orderedSegments loops forever until OOM.
- **`SAFE-27` (`low`, `app/lib/components/navigation/my_sos_overlay.dart:187-214`):** MySosOverlay.build recomputes resolveNearestSalvamont on every Riverpod rebuild — *Cost / complexitate:* Rebuilds triggered by `onlineStatusProvider`, `submitting`, `viaBluetooth`, or `bleAckCount` changes re-run spatial Salvamont/refuge nearest-base resolution on the UI thread even when coordinates and locale are unchanged.

#### Pornire (startup)
- **`CORE-04` (`low`, `app/lib/main.dart:68-112` (+4)):** main() awaits 8 sequential I/O, IPC, and ObjectBox steps before runApp with 4x redundant getApplicationDocumentsDirectory() calls — *Cost / complexitate:* Every startup blocks the first frame on 8 sequential awaits: (1) `installCrashLogging` (`getApplicationDocumentsDirectory` + file init), (2) `CrashLoopGuard.onLaunch` (`getApplicationDocumentsDirectory` + read/write `launches.json`), (3) `trustUserCaCertificates` (Android MethodChannel IPC up to 2s timeout), (4) `getApplicationDocumentsDirectory`, (5) `openStore`, (6) `TileProxyServer.start` (`getApplicationDocumentsDirectory` + `HttpServer.bind`), (7) `resetStaleServerUsers` (`box<UserEntity>().getAll()`), (8) `getApplicationSupportDirectory` + synchronous `existsSync`/`lengthSync` in `BreadcrumbSlabStore` and `WelcomeSeenStore`.

- **`NAV-14` (`low`, `app/lib/routes/navigation_screen.dart:2029-2060` (+1)):** Maneuver cumulative start-distance builder duplicated between NavigationScreen and VoiceCuePlanner — *Cost / complexitate:* Both NavigationScreen (for TurnScreenWakeController) and VoiceCuePlanner independently compute the exact same cumulative shape distances for `widget.response` on startup/first voice cue, duplicating 35 lines of shape accumulation and fallback logic.

#### Memorie / creștere nelimitată
- **`WEB-08` (`high`, `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1016-1037` (+1)):** Unbounded breadcrumbCoords array and full GeoJSON setData on every 5m step in navigate/+page.svelte — *Cost / complexitate:* On a long hike (e.g., 30-50 km = 6,000-10,000 points at 5m spacing), every new 5m sample re-serializes and re-tessellates the entire O(n) GeoJSON LineString on the MapLibre worker via setData().
- **`MAP-08` (`medium`, `app/lib/services/tile_proxy_server.dart:169-177` (+3)):** TileProxyServer scans regions and calls existsSync per tile request, lacks cache invalidation, and catchError can double-write headers — *Cost / complexitate:* During a map pan, every tile request performs a linear filter + sort over all regions (dereferencing ToOne relations), synchronous File.existsSync() on the UI isolate, and if an updated region archive replaces finalPath via renameSync, _ArchiveCache keeps serving the stale open PmTilesArchive handle until LRU eviction; additionally, _serve's catchError throws StateError if headers/bytes were already flushed, and _downloadAndWriteThrough/ _resolveDemTemplate create unpooled HttpClient instances without connectionTimeout.
- **`NAV-07` (`medium`, `app/lib/routes/navigation_screen.dart:4038-4061`):** PeakFinderSheet initial open runs synchronous 720-ray DEM computePanorama on UI isolate despite computePanoramaInBackground helper right below — *Cost / complexitate:* When cached DEM tiles already exist, opening PeakFinderSheet executes 720 horizon azimuth marches up to 35 km plus line-of-sight peak visibility checks synchronously on the UI isolate before showing the sheet, stalling UI responsiveness even though computePanoramaInBackground is already wired on line 4055.
- **`PLAN-10` (`medium`, `app/lib/routes/route_planner_screen.dart:153-154` (+2)):** Planner POI query drops offline Salvamont/peaks below zoom 11.5, ignores category filter, and leaks _discoveredWaterById — *Cost / complexitate:* Offline Salvamont bases and Romanian peaks in PlannerPoiService never show below zoom 11.5 even though queryViewport explicitly supports them offline; filtering to Salvamont at zoom >= 11.5 still triggers Overpass queries because categories is not forwarded; and _discoveredWaterById grows unboundedly across pans (and stays empty until zoom >= 11.5, causing false 'no water' alerts on long routes planned at zoom 10-11).
- **`PLAN-11` (`medium`, `app/lib/services/route_weather_timeline_service.dart:291` (+2)):** RouteWeatherTimelineService has an unbounded _memoryCache and performs synchronous file I/O on the UI isolate — *Cost / complexitate:* _writeDiskCache caps disk persistence at 32 entries, but _memoryCache never evicts expired or excess entries; meanwhile _readDiskCache and _writeDiskCache call Sync filesystem APIs (including flush: true) on the UI isolate on every cache miss/read.
- **`PLAN-14` (`medium`, `app/lib/services/planner_poi_service.dart:147-176` (+1)):** PlannerPoiService uses O(N^2) POI deduplication and reads up to 36 disk cache files sequentially per camera pan — *Cost / complexitate:* Every camera pan at zoom >= 11.5 serially opens and JSON-decodes up to 36 cell files (no in-memory LRU cache) and runs an O(N^2) pairwise haversine scan over all bundled + Overpass POIs in the viewport.
- **`PLAN-17` (`medium`, `app/lib/provider/route_anchor_provider.dart:1432-1582`):** RouteAnchors leaks in-flight segment requests and bookkeeping map entries on delete, reorder, reverse, and clear — *Cost / complexitate:* deleteAnchor, reorderAnchors, deleteAllAnchors, and reverseRoute never cancel pending /valhalla/route, /height, or /trace-attributes requests for removed segment keys or prune _inFlight/_generation/_elevationInFlight/_traceAttrInFlight/_valhallaTypedSpansKeys, wasting network requests and retaining entries in the keepAlive provider for the app's lifetime.
- **`SAFE-02` (`medium`, `app/lib/services/ble/sos_crypto_and_outbox.dart:1659-1664` (+1)):** SosOutboxAndRelayStore.applyVerifiedResolution bypasses kRelayQueueMax = 200 cap — *Cost / complexitate:* When a BLE peer sends PKT_SOS_RESOLVED for an id not yet in _relayById (where expectedClaimHashHex is null so preimage check is skipped), applyVerifiedResolution inserts into _relayById without calling _makeRelayRoom(), allowing _relayById and wanderer_sos_relay_outbox.json to exceed the 200-entry cap.
- **`TRAIL-15` (`medium`, `app/lib/services/trail_highlights_repository.dart:1049-1091` (+3)):** Unbounded disk and in-memory caches in TrailHighlightsRepository, TrailNearbyPlacesService, and TrailLiveService — *Cost / complexitate:* Both disk caches grow monotonically with every viewed trail, slowing RoutePlannerScreen loadCachedInBounds over time; _cachedGroupSessions retains stale group sessions in memory after leaving.
- **`PLAN-09` (`low`, `app/lib/provider/route_anchor_provider.dart:92-123`):** RouteAnchorsState.estimatedDurationSeconds sums raw segments instead of walking orderedSegments — *Cost / complexitate:* While orderedSegments and cumulativeStatsByAnchorId explicitly guard against detached/orphaned segments by walking anchors.first -> beforeAnchorId -> afterAnchorId, estimatedDurationSeconds iterates raw segments, so any orphaned segment leaks into ElevationTab and finishPlanning's draft trail duration.
- **`SAFE-22` (`low`, `app/lib/services/ble/nearby_peer_counter.dart:26-48` (+1)):** NearbyPeerCounter runs two full-map scans on every BLE event and has no max-peer cap — *Cost / complexitate:* Every incoming `peerSeen`, `frame`, and `syncBuffer` event triggers `removeWhere` + `updateAll` across the entire `_lastSeenByPeer` map even though a 15s cleanup ticker already runs whenever `count > 0`, and `_lastSeenByPeer` has no upper bound against rotating BLE RPAs in crowded trailheads.
- **`SAFE-23` (`low`, `app/lib/services/sos/incoming_sos_bus.dart:198-200` (+3)):** Unbounded session-lifetime collections in IncomingSosBus, IncomingSosBleBridge, and SosSender — *Cost / complexitate:* `_known` retains every non-resolved `IncomingSos` payload for the process lifetime (`dismiss` only removes from `_open`), `_resolved` / `_resolvedKeys` are never pruned, and `SosSender._watches` never removes/stops completed SOS `Stopwatch`es.
- **`SAFE-24` (`low`, `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt:133-146` (+1)):** MainActivity.kt leaks AssetFileDescriptor on MediaPlayer failure, and MountainMotionPlugin.kt returns false when only stepCounterSensor succeeds — *Cost / complexitate:* If `setDataSource` throws in `startSosAlarm()`, `afd.close()` is skipped and the file descriptor leaks until GC; in `MountainMotionPlugin.kt`, if `accelSensor == null` but `stepCounterSensor` succeeded, `startStepMonitoring` returns `false` while still streaming `steps` events.

#### Rețea / Backend Go
- **`GO-04` (`medium`, `db/routes/trail_live_watch.go:35-66` (+1)):** watchEtaByTokenH global map in trail_live_watch.go leaks memory and LeaveGroup omits cleanup — *Cost / complexitate:* watchEtaByTokenH has no TTL or GC sweep: entries created via POST /groups/{code}/watch with eta_at/extendMinutes remain in RAM forever when groups expire naturally in cleanTrailGroupsGC/SweepGroupsGC or when LeaveGroup revokes the last member's watch token.
- **`GO-06` (`medium`, `db/services/live/memory_store.go:464-527` (+1)):** CountActiveNearbyUsers allocates full trail bbox grid slice and projects every candidate across full polyline per heartbeat — *Cost / complexitate:* On every POST /live/heartbeat and GET /live/trail/{id}/summary, long trails generate thousands of bbox cells in GridCellsForBBox even when the trail is a narrow diagonal, and every candidate is tested against all corridor polyline segments; also, resolveTrailCorridorCached does not cache missing/empty trails, hitting SQLite on every heartbeat for unknown trailIds.
- **`GO-08` (`medium`, `db/routes/trail_live.go:2078-2154` (+1)):** purgeIdlePushSubscriptions defeats last_seen index with COALESCE and performs N+1 queries; purgeDisallowedPushSubscriptions scans full table every 2 min — *Cost / complexitate:* Every 2 minutes, trail-live-gc runs two full-table scans on push_subscriptions (COALESCE prevents using idx_push_subscriptions_last_seen despite migration 1793610000 backfilling last_seen) and executes N+1 UPDATE/DELETE statements; ReportStalePushEndpoints likewise executes up to 100 individual DELETE queries in a loop.
- **`GO-09` (`medium`, `db/routes/trail_leaderboard.go:179-188` (+1)):** TrailLeaderboard XML-parses the full trail GPX from disk and loads all verified summit_logs on every request — *Cost / complexitate:* Every GET /trail/{id}/leaderboard request opens the filesystem, parses the entire GPX XML into []Pt, and loads all verified summit_logs rows before filtering month/friends in Go.
- **`GO-10` (`medium`, `db/routes/trail_highlights.go:379-452` (+1)):** GetTrailHighlights loads unbounded tips per trail into RAM and evaluateTrailGpsVerification XML-parses GPX on every write — *Cost / complexitate:* Every highlight/tip/photo POST opens and XML-parses the full GPX file instead of using the cached trail polyline (plus running two Haversine calls per GPX segment in projectPointOntoTrack); GetTrailHighlights fetches all hidden=0 tips for up to 500 highlights before discarding all but 10 per highlight.
- **`GO-11` (`medium`, `db/services/trailmerge/service.go:659-668` (+3)):** trailmerge/service.go performs O(n^2) redundant GPX/polyline loads in manual selection and N+1 SQL queries — *Cost / complexitate:* suggestForManualSelection re-opens and re-parses GPX/polylines O(n^2) times even though chooseTargetTrail already loaded coordsByTrailID; buildTargetSelectionStats issues 5 CountRecords queries per trail; findMaintenanceCandidateTrails and buildMergedCommentText execute N+1 FindRecordById queries in loops.
- **`GO-13` (`medium`, `db/services/env/firms_ingestor.go:108-119` (+1)):** FIRMS wildfire sync deduplicates detections in O(n^2) Haversine and loads full public trail records every 30 min — *Cost / complexitate:* firms-wildfire-sync runs every 30 minutes, fetching 3 Europe-wide 24h CSVs (up to 16 MiB each), performing O(n^2) Haversine checks against *cluster, and executing app.RecordQuery('trails').All(&records) which hydrates all columns of every public trail.
- **`OPS-29` (`medium`, `.github/workflows/web.yaml:14-46` (+1)):** `.github/workflows/web.yaml` uses mutable `npm install` (`make web-install`) and lacks `concurrency` and `permissions` — *Cost / complexitate:* CI runs `npm install` instead of `npm ci` (non-reproducible builds, slower, can drift from `package-lock.json`); without `concurrency`, rapid PR pushes waste 45-min runner slots; without `permissions: contents: read`, the job inherits broader default token scopes.
- **`TRAIL-05` (`medium`, `app/lib/routes/trail_detail_map_screen.dart:331-338` (+1)):** TrailDetailMapScreen schedules MapLibre TrailView GeoJSON updates on every build and re-walks GPX on every map tap — *Cost / complexitate:* During flyover playback (frame ticks) or scrubbing with Trail View enabled, MapLibre GeoJSON sources are rebuilt and pushed across platform channels every frame; every map tap also re-walks the entire GPX track.
- **`GO-07` (`low`, `db/services/live/memory_store.go:1073-1112`):** QueryActiveSos allocates responder maps for every active SOS alert on every heartbeat — *Cost / complexitate:* On every heartbeat and summary request, QueryActiveSos allocates a new activeResp map for every active SOS nationwide before checking whether the alert is within 5 km or matches trailID/callerDeviceHash.
- **`GO-12` (`low`, `db/routes/trail_live_store_bridge.go:306-387`):** computeLiveStateHash allocates and sorts index slices on already-sorted reports and SOS alerts every heartbeat — *Cost / complexitate:* Every Heartbeat and TrailSummary allocates two index slices, sorts them by ID, and hashes string allocations even though QueryVisibleReports and QueryActiveSos already return canonically sorted slices (CreatedAt DESC, ID DESC).

#### Bundle Web & Încărcare
- **`WEB-10` (`medium`, `web/src/lib/stores/trail_store.ts:13` (+6)):** Non-type maplibre-gl value imports in stores, models, and non-map components pull ~1MB runtime — *Cost / complexitate:* Because trail_store.ts is imported on the home page (/), /trails, /trail/view, and SSR routes, a value import of maplibre-gl prevents tree-shaking/code-splitting of the ~1 MB WebGL map runtime from non-map routes and SSR chunks.
- **`WEB-11` (`medium`, `web/src/lib/models/api/waypoint_schema.ts:3` (+2)):** waypoint_schema.ts imports 1390-entry icons array from icon_util.ts instead of isSafeFontAwesomeSlug — *Cost / complexitate:* Every route or API endpoint importing WaypointCreateSchema or WaypointUpdateSchema bundles and initializes a 1,390-entry Zod enum from icon_util.ts, despite maplibre_util.ts and gpx_util.ts already migrating to isSafeFontAwesomeSlug (guarded by bundle_split_guards.test.ts).
- **`WEB-12` (`medium`, `web/src/routes/+page.ts:10-15` (+6)):** Sequential independent await waterfalls in SvelteKit load(), hooks.server.ts, and list_store.ts — *Cost / complexitate:* Independent network fetches run serially (2-5 RTTs per navigation and 2 sequential PocketBase queries on every auth cache miss in hooks.server.ts; plus N sequential GPX downloads in lists_show).


## 8. Sugestii (L6 — idei de îmbunătățire, separate de defecte)

| ID | Ce propunem | De ce (ID-uri legate) | Câștig | Cost / Risc | Primul pas mic |
|---|---|---|---|---|---|
| **MAP-28** | resumable_archive_downloader has off-by-one retry limit on HTTP 416 and leaves stale .etag on 200 OK without ETag | ['app/lib/services/resumable_archive_downloader.dart'] | HTTP 416 allows `maxAutoRetries + 1` retries instead of `maxAutoRetries`, and if a server replies `200 OK` without an `ETag` header after an `If-Range` mismatch, the old `.etag` file persists until completion. | S (<1h) | Use `attempt < maxAutoRetries` on line 113 and delete `etagFile` whenever `!isPartial && respEtag.isEmpty`. |
| **CORE-25** | Stale leak comment in local_trail_store.dart, unpruned _bgForegroundOnlyLocalIds in TrailSync, and dead LastFetchedFavoriteIdsNotifier.clear | Verified `trail_library_provider.dart:257-261` already removes waypoints; searched `_bgForegroundOnlyLocalIds` and `LastFetchedFavoriteIdsNotifier.clear`. | Minor hygiene/housekeeping drift: (1) `local_trail_store.dart` describes a waypoint leak that `trail_library_provider.dart` already fixed, (2) `_bgForegroundOnlyLocalIds` on keepAlive `TrailSync` is never `.remove(localId)`'d in `_finalizeUploadedTrail` or `deleteUnsynced`, and (3) `LastFetchedFavoriteIdsNotifier.clear` is unused (`dead` method) and the `offlineFallback()`/`if (!isOnline)` logic in `favorite_trails_provider.dart:54-70` is duplicated. | S (<1h) | Update the stale comment in `local_trail_store.dart`, prune `_bgForegroundOnlyLocalIds.remove(localId)` on trail retirement/deletion, and remove/merge the duplicate fallback and unused `clear` in `favorite_trails_provider.dart`. |
| **CORE-26** | MainApp.build calls setLocalNotificationsAppLocale inside build() and settings screens hardcode lang == 'ro' strings | Read `main.dart:1058-1093`, `connected_devices_screen.dart:53-60, 357-370`, `settings_notifications_screen.dart:85-95`. | Calling `setLocalNotificationsAppLocale` inside `MainApp.build` triggers top-level mutable state updates on every root rebuild rather than only when `localeProvider` changes, and hardcoded `isRo ? ... : ...` strings in `ConnectedDevicesScreen` and `SettingsNotificationsScreen` bypass the 16-locale `AppLocalizations` pipeline. | S (<1h) | Move `setLocalNotificationsAppLocale` into a `ref.listen<Locale?>(localeProvider, ...)` in `_MainAppState.initState`, and move the hardcoded Romanian/English strings in `ConnectedDevicesScreen` and `SettingsNotificationsScreen` into `app_en.arb`/`app_ro.arb`. |
| **GO-31** | Duplicated Europe/Bucharest timezone loader in trail_leaderboard.go and mountain_weather.go | Read db/routes/trail_leaderboard.go:20-35 and db/services/env/mountain_weather.go:76-83. | Minor duplication of tzdata-backed Bucharest location initialization across two packages. | S (<1h) | Expose util.BucharestLocation() (embedding _ 'time/tzdata' once) and reuse it in routes and services/env. |
| **GO-32** | Uncached FindCollectionByNameOrId calls on hot hooks and merge paths | Read db/hooks/trail_reviews.go:154-166 and db/services/trailmerge/service.go:1232-1438. | Uncached collection metadata SQL queries run on every comment create/update and inside mergeExistingSummitLogs loops. | S (<1h) | Switch to app.FindCachedCollectionByNameOrId and hoist collection lookup out of the mergeExistingSummitLogs loop. |
| **MAP-30** | TrailMap and TrailCollectionMap duplicate MapOptions caching and Android composition mode selection | ['app/lib/components/base/trail_map.dart', 'app/lib/components/base/trail_collection_map.dart'] | Shared MapLibre platform-view composition rules and `MapOptions` caching are maintained in two separate host widgets. | S (<1h) | Extract a shared `buildWandererMapOptions(...)` helper in `app/lib/util/map/` used by both `TrailMap` and `TrailCollectionMap`. |
| **OPS-35** | `app/analysis_options.yaml` enables only baseline `flutter_lints` with zero custom safety rules, and CI runs `--no-fatal-infos` | Read `app/analysis_options.yaml` and `.github/workflows/app_ci.yaml`. | Dropped async futures (`unawaited_futures`, `discarded_futures`), leaked `StreamSubscription`s (`cancel_subscriptions`), and unclosed `StreamController`s (`close_sinks`) are not flagged by `flutter analyze`, and `--no-fatal-infos` ignores all info diagnostics in CI. | M (<1zi) | Add `linter: rules:` in `app/analysis_options.yaml` (`unawaited_futures`, `cancel_subscriptions`, `close_sinks`, `avoid_print` in `lib/`) starting with existing debt cleaned incrementally, and remove `--no-fatal-infos` once clean. |
| **OPS-36** | Missing cross-language golden vectors in `fixtures/` for 6 shared Dart/TS algorithms, plus stale paths in `fixtures/gpx-corpus/README.md` | Verified `fixtures/` contains only `gpx-corpus` (16 dirs), while `off_trail_router`, `eta_calculator`, `peak_finder_engine`, `gsm_viewshed`, `salvamont_resolver`, and `polyline` exist in both Dart and TS without shared golden fixtures. | Algorithmic drift between Dart and TS ports of off-trail routing, Tobler ETA, peak projection, GSM viewshed, Salvamont resolution, and polyline encoding goes undetected by unit tests; `README.md` also points contributors to non-existent `test/util/gpx_corpus_test.dart`. | M (<1zi) | Update `fixtures/gpx-corpus/README.md` (`16` fixtures and `app/test/util/gpx/corpus_test.dart`), and add shared JSON golden vectors under `fixtures/` (e.g. `fixtures/eta-tobler/`, `fixtures/off-trail-router/`, `fixtures/peak-finder/`, `fixtures/emergency-viewshed/`) consumed by both Vitest and `flutter test`. |
| **OPS-37** | `contracts/fixtures/` covers only error envelopes (with Go/Web schema drift) and lacks live SSE, SOS, and header contracts | Read all 13 JSON fixtures in `contracts/fixtures/` plus their Go, Web, and Dart contract tests. | Only HTTP error envelopes have cross-language contract fixtures; live SSE frames (`/api/v1/live/stream`), SOS alert JSON, `X-Min-App-Version` compatibility headers, and `X-Device-Token` auth errors have no shared contract fixtures, and `web_*` fixtures still carry legacy `detail` / omit `error` vs `go_*`. | M (<1zi) | Add golden contract fixtures under `contracts/fixtures/` for live SSE events (`sos`, `presence`, `report`, `group`), SOS create/relay responses, and `X-Min-App-Version` headers tested by Go, Web, and Flutter. |
| **OPS-38** | `scripts/dem_elevation.py` uses a simpler hysteresis accumulator than the GPX-corpus `finalElevationGain` state machine | Compared `dem_elevation.py:230-256` against `fixtures/gpx-corpus/README.md:111-116` and `148-151`. | OSM trails imported by `extract_romania_osm_trails.py` store `elevation_gain`/`elevation_loss` computed with immediate `diff >= 5m` hysteresis on 5-tap smoothed DEM heights instead of the GPX-corpus `finalElevationGain` defer-then-publish state machine used in Web and Flutter. | M (<1zi) | Optionally add a Python corpus test against `fixtures/gpx-corpus/` or align `dem_elevation.py` with the documented `finalElevationGain` algorithm. |
| **PLAN-35** | TabBar.onTap in RouteAnchorSheet returns a Set<void> literal instead of a block statement | Read route_anchor_sheet.dart lines 120-132 | Uses => { ... } which constructs and discards a Dart Set literal on every tab tap. | S (<1h) | Replace => { ... } with a block body (_) { if (...) { ... } }. |
| **WEB-26** | Unconditional window.__wandererNavTest hook in navigate/+page.svelte and commented dead code in trail/edit | Read navigate/+page.svelte:2653-2730 and trail/edit/[id]/+page.svelte:536-551, 651, 862, 927. | Exposes internal navigation state mutators (pushFix, injectLiveState, injectGroupSession, getMap) on window in production builds, and leaves commented-out SummitLog creation blocks in trail/edit. | S (<1h) | Delete the commented-out blocks in trail/edit/[id]/+page.svelte (lines 536-551, 651, 862, 927) and gate __wandererNavTest behind a build/test flag if E2E runs against dev/test builds. |

## 9. Plan de lucru propus (valuri paralele cu fișiere disjuncte)

Ordinea urmărește raportul maxim valoare/risc: **ștergerea codului mort prima** (micșorează fiecare val următor), apoi defectele `high` de corectitudine/siguranță a datelor, consolidarea surselor unice de adevăr, optimizările de baterie/UI și abia la final spargerea fișierelor mari.

### Val 1 — Ștergere cod mort, asset-uri și dependențe nefolosite (~4.771 linii + ~2,18 MB)
- **Stream 1A (Dart Theme/Core/ARB):** `app/lib/theme/icons.dart` (`CORE-06`), `app/lib/i18n/app_{en,ro}.arb` (`CORE-16`), `app/lib/provider/list/list_search_provider.dart` (`CORE-17`), `app/lib/routes/library_screen.dart` (`CORE-18`), `app/lib/models/settings.dart` (`CORE-19`), `app/lib/util/format.dart` (`CORE-20`). *Teste înainte:* rulare `flutter gen-l10n` + verificat că niciun test existent nu importă `iconsMap` / `listSearchProvider` / `NotificationType`.
- **Stream 1B (Dart Nav/Map/Trail/Plan/Safe L1):** `gps_diagnostics_sheet.dart` (`NAV-16`), `nav_button_row.dart` (`NAV-17`), `tracelet_position_source.dart` (`NAV-18`), `nav_lock_screen_presenter.dart` (`NAV-19`), `trail_flyover_controller.dart` (`MAP-12`/`XDEAD-13`), `calorie_estimator.dart` (`XDEAD-12`), `return_to_start_detector.dart` (`XDEAD-14`), `post_tour_highlight_scanner.dart` (`TRAIL-28`), `ble_mesh_engine.dart` (`SAFE-12`, `SAFE-13`, `XDEAD-04`), `sos_sender.dart` (`SAFE-15`), `sos_crypto_and_outbox.dart` (`SAFE-17`). *Teste înainte:* păstrate testele unitare valoroase (`ble_mesh_protocol_test.dart`, `massif_delta_sync_test.dart`) după decizia owner-ului privind `syncMassifDelta`.
- **Stream 1C (Web + Go + Ops deps):** `web/src/lib/components/*` (`WEB-22`), `web/src/lib/stores/trail_store.ts` (`WEB-24`), `web/package.json` (`OPS-05..07`), `app/pubspec.yaml` (`OPS-01..04`), `db/util/{polyline,email_templates}.go` & `db/services/live/memory_store.go:1057` (`GO-22..28`, `XDEAD-09`), `deploy/nginx.trasee.conf` (`OPS-10`). *Teste înainte:* `npm run check`, `vitest`, `go test ./...`, `flutter analyze`.

### Val 2 — Defecte `high` de corectitudine, pierdere de date și SSR
- **Stream 2A (Outbox & Highlights — Flutter):** `app/lib/services/outbox/live_outbox.dart` (`CORE-01`), `app/lib/services/trail_highlights_repository.dart` (`TRAIL-01`), `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart` + `tour_done_screen.dart` (`TRAIL-06`). *Teste înainte:* test unitar pentru `_flushOnce` cu `currentAccountId == null`; test de concurență `_runSyncPending` + `_enqueuePending`; test widget pentru `titleController`.
- **Stream 2B (Planner & Off-Trail Nav — Flutter):** `app/lib/components/route_planner/settings_tab.dart` + `route_intelligence_analyzer.dart` (`PLAN-01`, `PLAN-02`), `route_anchor_list_tab.dart` + `multi_day_planner_screen.dart` (`PLAN-03`), `nav_track_progress_controller.dart` + `nav_terrain_worker_isolate.dart` (`NAV-02`, `XDEAD-01`). *Teste înainte:* test unitar că `FitnessPaceLevel` se aplică o singură dată; test că `maxSacGrade` nu șterge `offGrid`; test worker cu `shortestSafe` + `minClimb`.
- **Stream 2C (Web SSR & Crash-uri):** `web/src/lib/stores/trail_store.ts` (`WEB-05`), `web/src/lib/stores/{list_store,category_preference_store,subcategory_preference_store}.ts` (`WEB-09`). *Teste înainte:* test Vitest pe răspuns HTTP 500 non-JSON și test de izolare SSR între cereri concurente.
- **Stream 2D (Offline Massif & Watch GPX):** `app/lib/services/massif_offline_pack_service.dart` + `tile_repository_manager.dart` (`MAP-03`), `app/lib/util/gpx/watch_gpx_exporter.dart` + `trail_panel.dart` (`TRAIL-08`). *Teste înainte:* test anulare `downloadMassifPack` + test export `<rte>` în `watch_gpx_exporter`.

### Val 3 — O singură sursă de adevăr (L2 & aliniere Dart ↔ TS ↔ Go)
- **Stream 3A (Atomic JSON & `SmartOutdoorPrefsStore`):** utilitar unic `atomicWriteString`/`Bytes` (`XDUP-03`/`SAFE-08`/`TRAIL-17`) și serializare/cache unic în `SmartOutdoorPrefsStore` (`CORE-02`/`CORE-14`/`XDUP-07`/`NAV-08`). *Teste înainte:* test concurență 2 scriitori simultani în `SmartOutdoorPrefsStore` + test `SunModeNotifier` cold-start (`CORE-03`).
- **Stream 3B (Geo kernel, Diacritice, Massif catalog & Golden vectors):** unificare `haversineMeters` / `LocalFrame` / `stripRomanianDiacritics` (`CORE-08`, `CORE-12`, `MAP-15`/`XDUP-12`, `PLAN-18`, `TRAIL-18`), fixare divergențe Dart ↔ TS în `OffTrailRouter` (`XDUP-20` knight-move bug), `CooperativeGpsFusion` (`XDUP-13`), `RouteMapMatcher` (`XDUP-14`), `EtaCalculator` (`XDUP-15`), plus vectori golden în `fixtures/` (`OPS-36`). *Teste înainte:* suite golden `flutter test` + `vitest` pe același JSON.
- **Stream 3C (Web `ensureOk` & `geo_math` + Go helpers + Python `scripts/lib`):** `web/src/lib/stores/*` (`WEB-13`, `WEB-14`), `db/routes/{trail_live,trail_highlights,account}.go` + `db/util/geo.go` (`GO-14..21`), `scripts/_geo_io.py` (`OPS-12..16`/`XDUP-11`). *Teste înainte:* `go test ./...`, `vitest`, `make scripts-test`.

### Val 4 — Optimizări per-fix, startup, memorie și bundle Web (L4)
- **Stream 4A (Flutter Nav & Map perf):** eliminarea dublei atașări `liveTrackMeters`/`etaListenable` (`NAV-01`), mutarea `computeBacktrackRoute` și `computePanorama` pe worker isolate (`NAV-05`, `NAV-07`), index `O(1)`/`O(log n)` în `TrackPositionMatcher` (`PLAN-16`/`XDUP-06`), memorare `proxiedMapStyleProvider` (`MAP-01`), fix `RouteSegmentLayer` style reload (`MAP-02`, `MAP-05`), `MountainMotionPlugin.kt` batching (`SAFE-01`). *Teste înainte:* benchmark unitar/widget fără blocare isolate și test style-reload.
- **Stream 4B (Web Nav perf & bundle):** mutarea `gatherCorridorObstacles` după pragul de 15m (`WEB-06`), optimizarea `live_elevation_sheet.svelte` (`WEB-07`), subțierea `breadcrumbCoords` (`WEB-08`), `import type` pentru `maplibre-gl` (`WEB-10`), `isSafeFontAwesomeSlug` (`WEB-11`), `Promise.all` (`WEB-12`). *Teste înainte:* test unitar pentru prag 15m și `npm run check`.
- **Stream 4C (Go hot paths & TTL):** TTL + curățare la `LeaveGroup` pentru `watchEtaByTokenH` (`GO-04`), propagare erori la `HydrateLiveMemoryStore` (`GO-05`), fix index `idx_push_subscriptions_last_seen` fără `COALESCE` (`GO-08`), cache leaderboard & bounds pe `trail_highlights` (`GO-09`, `GO-10`). *Teste înainte:* `go test -race ./...`.

### Val 5 — Spargerea fișierelor mari (L3, exclusiv mutări mecanice după Val 1–3)
- Câte un stream izolat per fișier (1–16 din §6), cu suita completă verde înainte și după fiecare spargere și fișiere barrel temporare pentru a nu rupe importurile.

## 10. Respinse (Phase 2 — menține auditul onest)

Din **312** constatări trimise spre verificare adversară, **8** au fost respinse (`2.6%`):

- **`CORE-07` (`L3`, `app/lib/theme/icons.dart:995-3013` (+1)) — RESPINSĂ (`20-verify-01.md`):** Refuted: fontAwesomeIconsMap is a single cohesive string<->FaIconData lookup table required at runtime for arbitrary server category icons, synced waypoints, GPX <sym> tags, and web-parity icon picking. Splitting it into gpx_category_icons.dart (which still keeps the full lookup map) and picker_icons.dart will NOT enable Flutter icon tree-shaking because CategoryIcon/WaypointEntity/FaIconDataConverter/conversion.dart keep the full map reachable; omitting brand/other icons would silently degrade server/web/GPX icons to circle; and in-memory filtering of 2,014 strings is sub-millisecond. The actual bloat in icons.dart is the dead iconsMap already covered by CORE-06.
- **`GO-03` (`L5`, `db/routes/trail_live.go:166-171` (+1)) — RESPINSĂ (`20-verify-02.md`):** Every production and test instantiation of TrailLiveHandler goes through NewTrailLiveHandler, which always populates RateLimiters; the h == nil || h.RateLimiters == nil fallback branch is unreachable in the current codebase, so no concrete trigger or allocation leak exists.
- **`NAV-03` (`L5`, `app/lib/routes/navigation_screen.dart:2343-2354` (+3)) — RESPINSĂ (`20-verify-07.md`):** Verbatim quote check failed at app/lib/routes/navigation_screen.dart:2617-2620 (`_rescueRouteNotifier.value == null ||` was omitted and `respondingSos` was paraphrased as `responding`); rejected automatically per Rule 1.
- **`NAV-12` (`L4`, `app/lib/util/navigation/off_trail_router.dart:285-830` (+1)) — RESPINSĂ (`20-verify-07.md`):** Verbatim quote check failed (`s.abs() > cliffSlopeRatioThreshold` does not exist in off_trail_router.dart, which assigns `final absS = s.abs();` at line 623); rejected automatically per Rule 1.
- **`NAV-20` (`L1`, `app/lib/util/navigation/climb_segment_detector.dart:225-245` (+1)) — RESPINSĂ (`20-verify-08.md`):** Automatic REJECTED under verification protocol rule 1: the quoted parameter `double minVerticalM = defaultMinVerticalM` in ClimbSegmentDetector.detectFromGpx does not exist in app/lib/util/navigation/climb_segment_detector.dart.
- **`WEB-16` (`L2`, `web/src/lib/emergency/gsm_viewshed.ts:115-120` (+1)) — RESPINSĂ (`20-verify-18.md`):** web/src/lib/emergency/gsm_viewshed.ts:115-120 is a direct 1:1 port of app/lib/util/emergency/gsm_viewshed.dart:168-173, which deliberately uses a 0.8 km/h floor without eta_calculator's 0.7 floor or 7.5 km/h upper clamp and stays decoupled from runtime navigation code. Replacing toblerSeconds with toblerHikingSpeedKmh from eta_calculator.ts would violate emergency/navigation isolation and introduce Dart<->TS drift with gsm_viewshed.dart.
- **`XDUP-01` (`L2`, `app/lib/util/navigation/nav_fix.dart:88-103` (+6)) — RESPINSĂ (`20-verify-20.md`):** Automatic REJECTED per verification protocol rule 1: the quoted signature `double haversineMeters(double lat1, double lon1, double lat2, double lon2)` at app/lib/util/navigation/nav_fix.dart:88-93 does not exist verbatim (actual function is `navDistanceM`), and the proposed fix also references the nonexistent `nav_fix.dart:haversineMeters`.
- **`XDUP-10` (`L2`, `app/assets/data/salvamont_ro.json:1` (+5)) — RESPINSĂ (`20-verify-21.md`):** Rejected because the quote is synthetic (not verbatim in any cited file) and the claim that sync is manual without verification is refuted by existing generator multi-target outputs and Makefile scripts-test assertions enforcing byte-identity across the separate Flutter and SvelteKit static asset directories.

## 11. Întrebări pentru owner (decizii de produs)

1. **`MassifOfflinePackService` delta sync (`XDEAD-02` / `MAP-10`):** ~187 linii pentru actualizarea incrementală pe masive (`computeMassifDeltaPlan` / `syncMassifDelta`) sunt implementate și testate, dar neconectate în UI. Le conectăm în `SettingsOfflineRegionsScreen` („Actualizează masivele vechi”) sau le ștergem?
2. **`offlineIncludeHighlights` (`MAP-09`) și `shouldSuggestSunMode` (`XDEAD-03`):** Toggle-ul „Include Highlights offline” se salvează fără să descarce nimic, iar detectorul automat pentru Sun Mode (`DI-10`) nu este legat la ecranul de navigație. Le finalizăm sau le scoatem?
3. **`LibraryScreen` (`CORE-18`) și `LikeButton` (`TRAIL-25`):** Mai aveți nevoie de ecranul vechi `LibraryScreen` (înlocuit de redirect-uri) și de `LikeButton` (înlocuit de butonul din hero), sau le ștergem împreună cu testele lor?
4. **Asset-uri `assets/images/carpathians/` (`OPS-04`, ~2,18 MB):** Cele 8 imagini din pachetul aplicației nu sunt referențiate nicăieri în cod. Le ștergem din `pubspec.yaml` și din repo pentru a reduce mărimea APK/IPA?
5. **Curățarea cheilor ARB nefolosite (`CORE-16`, 49 chei / 517 linii) și a imaginilor locale vs traduceri lipsă (`TRAIL-19`, `CORE-26`):** Ștergem cele 49 de chei moarte din `app_en.arb`/`app_ro.arb` odată cu migrarea string-urilor `isRo ? ...` hardcodate?
6. **Politica pentru fișierele generate (`OPS-34`, `*.g.dart`, `*.freezed.dart`, `app_localizations*.dart`):** Preferăm păstrarea lor în git cu o verificare în CI că regenerarea nu lasă diff murdar, sau scoaterea din git și generarea lor în CI?

## 12. Final `git status --porcelain` (comparat cu începutul)

- **La începutul auditului:** `460` linii în `git status --porcelain` (`?? docs/superpowers/audits/` era deja prezent ca director netracked din auditurile anterioare 2026-11-23).
- **La finalul auditului:** `460` linii în `git status --porcelain`; diferența față de început în afara `docs/superpowers/audits/`: **`0` adăugate, `0` eliminate** (zero fișiere sursă sau de configurare atinse).
- **Fișierele din `docs/superpowers/audits/` (`git status --porcelain --untracked-files=all -- docs/superpowers/audits/`):**
```text
?? docs/superpowers/audits/2026-11-23-external-audit-verification.md
?? docs/superpowers/audits/2026-11-23-external-audit.md
?? docs/superpowers/audits/2026-11-23-wave-h-verification.md
?? docs/superpowers/audits/2026-11-25-swarm/00-baseline.md
?? docs/superpowers/audits/2026-11-25-swarm/10-finder-core.md
?? docs/superpowers/audits/2026-11-25-swarm/10-finder-go.md
?? docs/superpowers/audits/2026-11-25-swarm/10-finder-map.md
?? docs/superpowers/audits/2026-11-25-swarm/10-finder-nav.md
?? docs/superpowers/audits/2026-11-25-swarm/10-finder-ops.md
?? docs/superpowers/audits/2026-11-25-swarm/10-finder-plan.md
?? docs/superpowers/audits/2026-11-25-swarm/10-finder-safe.md
?? docs/superpowers/audits/2026-11-25-swarm/10-finder-trail.md
?? docs/superpowers/audits/2026-11-25-swarm/10-finder-web.md
?? docs/superpowers/audits/2026-11-25-swarm/10-finder-xdead.md
?? docs/superpowers/audits/2026-11-25-swarm/10-finder-xdup.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-01.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-02.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-03.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-04.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-05.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-06.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-07.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-08.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-09.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-10.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-11.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-12.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-13.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-14.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-15.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-16.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-17.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-18.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-19.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-20.md
?? docs/superpowers/audits/2026-11-25-swarm/20-verify-21.md
?? docs/superpowers/audits/2026-11-25-swarm/99-report.md
```
