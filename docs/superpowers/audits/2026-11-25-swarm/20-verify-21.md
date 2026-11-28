# Verification Batch 21 (`XDUP-08`..`XDUP-21`)

```yaml
id: XDUP-08
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/trail/trail_environment_section.dart:182-187; db/services/env/mountain_weather.go:129-137,643)"
proof_check: "git grep -n --untracked -E '_weatherIcon|85\\.0|60\\.0|ridgeWindSeverity' -- app/lib/components/trail db/services/env -> identical _weatherIcon in trail_environment_section.dart:126-138 and route_weather_strip.dart:272-284, >= 85.0 / >= 60.0 in mountain_weather.go:130,133 and trail_environment_section.dart:183,187; git grep -n --untracked -w 'currentTime' -- db/services/env -> only FetchMountainWeather uses s.currentTime(), FetchGorgeFloodRisk at lines 643,715 uses time.Now()"
guards_checked: "Checked trail_environment_section.dart:182-187 (checks w?.ridgeWindSeverity first with maxShownWind >= 85.0/60.0 as defensive fallback), route_weather_timeline_service.dart:797 (only fetches weather_code), weather_and_street_test.go:87-94 (no s.Now clock test for FetchGorgeFloodRisk)."
wrong_part: ""
reason: "_weatherIcon is duplicated identically across two Dart trail widgets (13 lines each), ridgeWindSeverity thresholds (85.0/60.0) are duplicated as a defensive UI fallback in Dart alongside Go, and FetchGorgeFloodRisk uses time.Now() instead of s.currentTime(), affecting injected-clock tests. Scope is small (2 copies, currently aligned, test-clock only for flood cache), so severity is low."
verified_removable_lines: 13
```

```yaml
id: XDUP-09
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/massif_offline_pack_service.dart:402,469-476; app/lib/util/region/disk_space.dart:113-120)"
proof_check: "git grep -n --untracked -E 'diskSafetyMultiplier|safetyMultiplier|28 \\* 1024 \\* 1024' -- app/lib -> diskSafetyMultiplier = 1.15 in massif_offline_pack_service.dart:402,474,672,794; safetyMultiplier = 1.75 in disk_space.dart:116,119; 28 * 1024 * 1024 in both massif_offline_pack_service.dart:403 and tile_repository_manager.dart:176"
guards_checked: "Checked TileRepositoryManager.startVectorDownload (267-361) and startDemDownload (368-443) calling hasEnoughSpace (1.75x) vs MassifOfflinePackService.updateMassifPack/downloadMassifPack (672-691,794-812) checking 1.15x before calling startVectorDownload; checked bboxOverlaps in tile_repository_manager.dart vs overlappingRegionsForMassif in massif_offline_pack_service.dart:494-507."
wrong_part: ""
reason: "Confirmed real desync and duplication: MassifOfflinePackService gates packs at 1.15x free disk space, then delegates region archives to TileRepositoryManager.startVectorDownload/startDemDownload which gate at 1.75x via hasEnoughSpace, causing packs with 1.15x-1.75x free space to pass pre-check and fail during archive download. Vector/DEM download pipelines and bbox overlap logic are also duplicated."
verified_removable_lines: 60
```

```yaml
id: XDUP-10
verdict: REJECTED
verified_severity: info
quote_check: "FAIL (synthetic '#' summary comment does not exist verbatim in any cited file)"
proof_check: "shasum -a 256 confirmed byte-identical pairs (67118, 255856, 274154 bytes), and git grep -n --untracked -E 'salvamont_ro\\.json|romania_emergency_112\\.json|romania_peaks_v1\\.json' -- Makefile scripts app web .github found generator dual-output flags and byte-identity unit tests"
guards_checked: "scripts/build_salvamont_ro.py:730,735 and scripts/extract_romania_cell_towers.py:664-665 target both app/ and web/ directly; Makefile:100-103 (scripts-test) runs scripts/test_build_salvamont_ro.py:189, scripts/test_extract_romania_cell_towers.py:124, and scripts/test_extract_romania_peaks.py:75, all asserting assertEqual(web_bytes, app_bytes)."
wrong_part: ""
reason: "Rejected because the quote is synthetic (not verbatim in any cited file) and the claim that sync is manual without verification is refuted by existing generator multi-target outputs and Makefile scripts-test assertions enforcing byte-identity across the separate Flutter and SvelteKit static asset directories."
verified_removable_lines: 0
```

```yaml
id: XDUP-11
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (scripts/extract_romania_osm_trails.py:116-123)"
proof_check: "git grep -n --untracked -E 'def (_make_ssl_context|haversine_|_write_text_atomic|strip_diacritics)' -- scripts -> _make_ssl_context in build_salvamont_ro.py:26, extract_romania_peaks.py:21, extract_romania_cell_towers.py:32, dem_elevation.py:14; haversine_* in all 4 cited scripts; _write_text_atomic in 3 cited scripts; diacritic maketrans/fold_diacritics in build_salvamont_ro.py:185,393, extract_romania_peaks.py:116, extract_romania_osm_trails.py:136"
guards_checked: "Verified scripts/extract_romania_osm_trails.py:116 takes (lon1, lat1, lon2, lat2) whereas the other 3 take (lat1, lon1, lat2, lon2); no shared helper module exists under scripts/."
wrong_part: ""
reason: "All four offline Python pipeline scripts copy-paste _make_ssl_context, haversine helpers (even with swapped lat/lon parameter order in extract_romania_osm_trails.py), _write_text_atomic, and Romanian diacritic folding."
verified_removable_lines: 80
```

```yaml
id: XDUP-12
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/routes/settings_offline_regions_screen.dart:1316-1327; app/lib/routes/multi_day_planner_screen.dart:114-122)"
proof_check: "git grep -n --untracked \"replaceAll('ă', 'a')\" -- app/lib -> 6 exact matches at multi_day_planner_screen.dart:116, settings_offline_regions_screen.dart:1320, massif_offline_pack_service.dart:71, rescue_coordinates.dart:79, watch_gpx_exporter.dart:36, trip_assistant_scorer.dart:674"
guards_checked: "app/lib/util/emergency/rescue_coordinates.dart:77 already exports public stripRomanianDiacritics(String input) handling both cases; the other 5 files define private copies."
wrong_part: ""
reason: "The 7-line Romanian diacritic replacement chain is duplicated in 5 private helpers despite rescue_coordinates.dart already exporting stripRomanianDiacritics (and _slugify/_slugifyFileName are also duplicated between multi_day_planner_screen.dart and watch_gpx_exporter.dart)."
verified_removable_lines: 40
```

```yaml
id: XDUP-13
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/util/navigation/cooperative_gps_fusion.dart:283-301; web/src/lib/navigation/cooperative_gps_fusion.ts:10,80-83)"
proof_check: "git grep -n --untracked -E 'maxPeerAgeMs|MAX_PEER_AGE_MS|GROUP_FORMATION_VARIANCE' -- app/lib web/src -> maxPeerAgeMs = 30000 and ageMs >= -5000 in cooperative_gps_fusion.dart:283,300 vs MAX_PEER_AGE_MS = 12_000 in cooperative_gps_fusion.ts:10,46,80,114"
guards_checked: "Checked web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:1588-1603,1744-1745,1836-1842 (live callers of fuseCooperativeGps and buildPeerObservations) and cooperative_gps_fusion.dart:27-30,43-44 (kGroupStaleWireAccuracyM = 99.0 relies on receivers rejecting accuracy > 60 m)."
wrong_part: ""
reason: "Verified behavioral drift in live production code: TS group-tether fallback (cooperative_gps_fusion.ts:79) checks only peer.accuracy <= 0 and omits <= MAX_PEER_ACCURACY_M (60 m), accepting stale 99 m peers; TS also drops peers after 12 s vs Dart 30 s, lacks stale and -5000 ms clock-skew guards, and picks a single bestPeer instead of inverse-variance-weighted multi-peer tether."
verified_removable_lines: 0
```

```yaml
id: XDUP-14
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/util/route/track_position_matcher.dart:226-230; web/src/lib/navigation/route_map_matcher.ts:131,240-248)"
proof_check: "git grep -n --untracked -E 'warmWindow|recoveryLookAhead|immediateOffTrailThreshold' -- app/lib web/src -> Dart map_matcher.dart:72-73,80 (warmWindowFloor=20, Cap=150, recoveryLookAhead=400) vs TS route_map_matcher.ts:63-64,68,131,242 (warmWindowFloor=25, Cap=180, recoveryLookAhead=600, immediateOffTrailThreshold = Math.max(90, threshold))"
guards_checked: "Checked track_position_matcher.dart:225-230,335 (requires offTrailConfirmFixes=3 even for large spikes; 80 deg hard corridor cutoff) vs route_map_matcher.ts:242,449-452 (immediate off-trail on >90 m single fix; 95 deg soft filter with fallback)."
wrong_part: ""
reason: "Confirmed live off-trail and HMM drift between Dart and TS: a single >90 m multipath GPS spike immediately trips TS into off-trail mode whereas Dart enforces 3-fix canyon confirmation, alongside divergent HMM windows and corridor bearing cutoffs."
verified_removable_lines: 0
```

```yaml
id: XDUP-15
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/util/navigation/gps_pace_coaster.dart:230-232; web/src/lib/navigation/gps_pace_coaster.ts:198; parameter drift confirmed at eta_calculator.dart:266-278 vs eta_calculator.ts:182-198)"
proof_check: "git grep -n --untracked -i 'tobler' -- app/lib web/src and grep on 0.55/2.5/genuinelyOffTrail -> confirmed genuinelyOffTrail in gps_pace_coaster.ts:120,147 absent from gps_pace_coaster.dart:183, pace clamp [0.55, 1.85] vs [0.4, 2.5], re-anchor deltaDist < 0.0 vs deltaM < -30, gsm_viewshed.dart:171 0.8 km/h floor vs 0.7 km/h"
guards_checked: "Checked nav_track_progress_controller.dart:863 (calls _paceCoaster!.tickCoasting without checking isOffTrail), eta_calculator.dart:459-480 vs eta_calculator.ts:250-304, route_intelligence_analyzer.dart:243 (deliberate Naismith 4.5 km/h model, not Tobler)."
wrong_part: ""
reason: "Confirmed behavioral drift: Dart GpsPaceCoaster.tickCoasting keeps advancing along-trail during GPS blackouts while genuinely off-trail (up to 3000 m), Dart EtaCalculator.recordProgress re-anchors on any negative GPS jitter (< 0 vs -30 m), and TS GpsPaceCoaster uses a wider [0.4, 2.5] pace clamp without 5 s sub-stepping."
verified_removable_lines: 0
```

```yaml
id: XDUP-16
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/power/mountain_power_engine.dart:40-44,94; web/src/lib/navigation/pwa_power_governor.ts:13-17,86-89)"
proof_check: "git grep -n --untracked -E 'stationaryAnchorRadiusMeters|STATIONARY_RADIUS_M|STATIONARY_SPEED_MPS|gpsMoveConsistentFixes' -- app/lib web/src -> Dart 8.5 m, 0.4 m/s, gpsMoveConsistentFixes = 3 at mountain_power_engine.dart:42-43,94,317,328 vs TS 8 m, 0.25 m/s, 15 m WAKE_DRIFT_M, single-fix wake at pwa_power_governor.ts:13-15,87-89"
guards_checked: "Checked pwa_power_governor.ts:89 (no accuracy gate and no multi-fix wake confirmation, unlike ingestLinearAcceleration which documents 2-step cabin-table guard) vs mountain_power_engine.dart:91-97,317-328."
wrong_part: ""
reason: "TS PwaPowerGovernor wakes from stationary sleep on a single fix with speed >= 0.25 m/s (without accuracy check) or drift > 15 m, drifting from Dart MountainPowerEngine's 3-fix confirmation, 0.4 m/s threshold, and accuracy-scaled 8.5 m anchor radius."
verified_removable_lines: 0
```

```yaml
id: XDUP-17
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/util/navigation/trail_maneuver_synthesizer.dart:222-228; web/src/lib/navigation/trail_maneuver_synthesizer.ts:199-201,213,215)"
proof_check: "git grep -n --untracked -E 'isApex|currDist < 30|cumDist\\[i\\] < 20' -- app/lib web/src -> Dart currDist < 30.0 at line 224 vs TS cumDist[i] < 20 and +-25m isApex at lines 213,216-230"
guards_checked: "Checked trail_maneuver_synthesizer.dart:222-292 (only replaces previous turn within 60 m if turn tier increases, not for sharper angle within same tier, and has no inDist/outDist >= 8 m chord guard) vs trail_maneuver_synthesizer.ts:199-232."
wrong_part: ""
reason: "Dart TrailManeuverSynthesizer omits TS's +-25 m turning-apex search and 8 m minimum chord filter and uses a 30 m vs 20 m endpoint margin, causing premature switchback turn placement before the true apex."
verified_removable_lines: 0
```

```yaml
id: XDUP-18
verdict: PARTLY
verified_severity: info
quote_check: "PASS (app/lib/services/sos/sos_sender.dart:115; app/lib/services/trail_live_service.dart:1110-1113; web/src/lib/live/live_client.ts:807; web/src/lib/emergency/sos_actions.ts:119; db/routes/trail_live.go:994-996)"
proof_check: "git grep -n --untracked -E 'SOS_REQUEST_TIMEOUT_MS|SOS_ATTEMPT_MAX_AGE_MS|PacketAgeSec|packetAgeSec' -- app/lib web/src db -> confirmed 20 s vs 12 s timeout, 10 min SOS_ATTEMPT_MAX_AGE_MS in sos_actions.ts:119, 6 h comments in trail_live_service.dart:1111 and sos_sender.dart:464, and Go 24 h relay-only PacketAgeSec in trail_live.go:994-996 and trail_live_sos_tombstone.go:17,20"
guards_checked: "Checked sos_sender.dart:447,580-617 (never rejects locally at 6 h), sos_crypto_and_outbox.dart:319-321 (notes server no longer expires alerts by itself), sos_actions.test.ts:421-442 (SOS_ATTEMPT_MAX_AGE_MS is browser sessionStorage modal retry ID reuse TTL), and live_client_sos_timeout.test.ts:93 (asserts 12_000 ms web timeout)."
wrong_part: "Drop the claim that SOS_ATTEMPT_MAX_AGE_MS (10 min) or Dart's stale 6 h comments cause packet-age/6 h expiry contract drift at runtime; owner SOS is never expired by Dart or Go, and SOS_ATTEMPT_MAX_AGE_MS is an unrelated UI modal retry-ID reuse window."
reason: "Only the stale '6 h' comments in trail_live_service.dart:1111 / sos_sender.dart:464 and the intentional/tested 12 s (web) vs 20 s (Dart) request timeout difference exist; no SOS is dropped or expired at 6 h or 10 min."
verified_removable_lines: 0
```

```yaml
id: XDUP-19
verdict: PARTLY
verified_severity: medium
quote_check: "PASS (web/src/lib/emergency/gsm_viewshed.ts:440-443; web/src/lib/emergency/salvamont_resolver.ts:221-232)"
proof_check: "git grep -n --untracked -E 'ro-bz-jandarmerie|gendarmerieAdvisory|~/ 45' -- app/lib web/src -> 0 matches for ro-bz-jandarmerie/gendarmerieAdvisory in app/lib; salvamont_resolver.dart:123 uses ((bearing + 22.5) % 360.0) ~/ 45 (NOT (bearingDeg.round() % 360) ~/ 45 as claimed)"
guards_checked: "Checked gsm_viewshed.dart:386,513 (evaluateTowerLos allows >= 25% terrain coverage, but evalSpot at line 513 rejects any tower with res.terrainGap == true i.e. skippedSamples > 0) vs gsm_viewshed.ts:442; checked salvamont_resolver.dart:120-125 (adds 22.5 before ~/ 45, mathematically centered like round())."
wrong_part: "Drop the claim that salvamont_resolver.dart:123 floors 45-degree sectors without rounding; line 123 uses ((bearing + 22.5) % 360.0) ~/ 45, which centers 45-degree sectors identically to round()."
reason: "Confirmed that gsm_viewshed.dart:513 rejects partial-DEM LOS towers whenever any ray sample is missing (unlike TS's >= 25% coverage rule) and salvamont_resolver.dart omits TS's ro-bz-jandarmerie advisory near Nehoiu; the cardinal-rounding claim is refuted by source inspection."
verified_removable_lines: 0
```

```yaml
id: XDUP-20
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/util/navigation/off_trail_router.dart:645-651,669; web/src/lib/navigation/off_trail_router.ts:31,525,900,1092)"
proof_check: "git grep -n --untracked -E 'pathCostFactor|PREFERRED_PATH_COST_MULT|segmentHitsObstaclesXY|MIN_OBSTACLE_CELL_SIZE_M' -- app/lib web/src -> pathCostFactor=0.35 vs PREFERRED_PATH_COST_MULT=0.65; segmentHitsObstaclesXY and MIN_OBSTACLE_CELL_SIZE_M=8 only in off_trail_router.ts"
guards_checked: "Checked off_trail_router.dart:435-438,635-652,669 vs off_trail_router.ts:25,31,525,897-920,1092-1104; confirmed Dart knight-move check computes both sMid1 and sMid2 from e0 (ignoring e1-mid), skips (1,1) diagonal midpoints, lacks segmentHitsObstaclesXY and maxAllowedSpan cap, and diverges on shortestSafe weights."
wrong_part: ""
reason: "Confirmed algorithmic and safety-check divergence in off-trail routing: Dart's knight-move cliff check omits the second half-segment slope against e1 and skips (1,1) diagonal midpoints, lacks TS's segment-vs-obstacle intersection and 8 m obstacle cell floor, and diverges on shortestSafe and preferred-path weights."
verified_removable_lines: 0
```

```yaml
id: XDUP-21
verdict: PARTLY
verified_severity: medium
quote_check: "PASS (app/lib/util/navigation/cold_start_warmup_gate.dart:11; app/lib/util/navigation/fix_plausibility_gate.dart:26,34; web/src/lib/navigation/route_map_matcher.ts:422-425; web/src/lib/navigation/gps_pace_coaster.ts:69,121)"
proof_check: "git grep -n --untracked -E 'maxWarmupAccuracyM|maxAccuracyM|tierChangeMaxAccuracyM|2\\.2 \\* acc' -- app/lib web/src -> confirmed gps_pace_coaster.ts:69 (max(95, 2.2 * acc)) and 121 (max(35, min(140, 1.5 * acc))) conflict with route_map_matcher.ts:422-425 (max(35, min(140, 2.2 * acc)))"
guards_checked: "Checked cold_start_warmup_gate.dart (DI-1 initial lock), fix_plausibility_gate.dart (physical jump plausibility), and gps_health_watchdog.dart:100 (150 m GNSS health excursion detector) — distinct pipeline stages, not canopy-corridor formulas; checked navigate/+page.svelte:2144 combining coasterRes.suppressOffTrail and matched.isOffTrail."
wrong_part: "Drop the claim that ColdStartWarmupGate (12 m), FixPlausibilityGate (50 m/35 m/15 m), and GpsHealthWatchdog (150 m) are duplicated or conflicting canopy-corridor thresholds; those are distinct GNSS pipeline stages."
reason: "Confirmed that GpsPaceCoaster (TS lines 69,121 and Dart lines 112-115) duplicates and conflicts with RouteMapMatcher/TrackPositionMatcher's canopy-corridor formula (95 m uncapped floor vs 35 m..140 m cap, and 1.5*acc vs 2.2*acc for genuinelyOffTrail when acc > 25), while the other three Dart gate classes are unrelated pipeline stages."
verified_removable_lines: 0
```
