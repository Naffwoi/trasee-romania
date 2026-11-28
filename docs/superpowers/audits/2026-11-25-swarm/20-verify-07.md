# Adversarial Verification Batch 07 (NAV-03 .. NAV-17)

```yaml
id: NAV-03
verdict: REJECTED
verified_severity: high
quote_check: "FAIL (app/lib/routes/navigation_screen.dart:2617-2620 has `if (_rescueRouteNotifier.value == null || _rescueRouteGate.shouldFire(fix, now)) {` and `_recomputeRescueRoute(fix, respondingSos, syncWithServer: true);`, not `if (_rescueRouteGate.shouldFire(fix, now)) {` and `responding`)"
proof_check: "git grep -n --untracked -w computeDirectRescueRoute -- app/lib -> matches 10 lines (navigation_screen.dart:2343,3882,3977,3994 and off_trail_router.dart:941,966,1911,2317,2318,2328)"
guards_checked: "app/lib/routes/navigation_screen.dart:2615-2624, 3859-3895, 421-424 (_rescueRouteGate 20m / 12s)"
wrong_part: ""
reason: "Verbatim quote check failed at app/lib/routes/navigation_screen.dart:2617-2620 (`_rescueRouteNotifier.value == null ||` was omitted and `respondingSos` was paraphrased as `responding`); rejected automatically per Rule 1."
verified_removable_lines: 0
```

```yaml
id: NAV-04
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/navigation_screen.dart:1131,1168-1174,1180,1189; app/lib/provider/navigation_stats_provider.dart:333,385-392)"
proof_check: "git grep -n --untracked -w hasBaroSamples -- app/lib -> 4 matches (navigation_stats_provider.dart:192,333; baro_altitude_filter.dart:58; weighted_gps_altitude_filter.dart:37)"
guards_checked: "navigation_screen.dart:1180-1244 re-reads baroAltitudeM into usableAlt after onTerrainElevation and passes usableAlt to _navNotifier and _liveSync; navigation_stats_provider.dart:385-417 uses raw altitudeM when _baro.hasBaro(at) is false and useGpsEwma is false; baro_altitude_filter.dart:58-64 keeps _relM non-null forever once any baro sample arrives"
wrong_part: ""
reason: "Both defects exist: _fixPipeline.onPosition reads baroAltitudeM before onTerrainElevation anchors DEM (leaving result.filtered.altitudeM unanchored on fix #1, though usableAlt re-reads baroAltitudeM at line 1180), and _baro.hasBaroSamples stays true permanently after any baro sample, so >10s baro dropouts skip WeightedGpsAltitudeFilter and feed raw GPS altitude into gain/loss. Re-graded high -> medium because downstream consumers use post-anchor usableAlt and EWMA skip triggers only after a >10s barometer dropout."
verified_removable_lines: 0
```

```yaml
id: NAV-05
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/util/navigation/backtrack_route.dart:68-96; app/lib/services/navigation/nav_track_progress_controller.dart:1434-1436, 6 lines above cited 1440-1450)"
proof_check: "git grep -n --untracked -w _refreshBacktrackCandidate -- app/lib -> 4 matches (nav_track_progress_controller.dart:1218,1485,1635,1734)"
guards_checked: "nav_track_progress_controller.dart:329-332 (_rerouteGate 20m/10s), 1157-1164 (recompute runs every GPS fix if _offTrailNotifier.value == null), track_position_matcher.dart:193-291 (matchDetailed mutates HMM/hysteresis state so a stateless query like _globalNearest/projectAlongTrack must be used instead)"
wrong_part: ""
reason: "computeBacktrackRoute allocates a filtered copy of the entire breadcrumb O(B) before walking backward up to maxBackM (1 km), and _crossTrackToTrailM linear-scans all _navTrackPoints segments O(n) per hop O(k*n) on the UI isolate. Triggered on off-trail entry, sheet open, and reroutes (every 10s/20m, or every GPS fix while _offTrailNotifier.value == null). Re-graded high -> medium as it runs only while off-trail (normally gated by _rerouteGate). Note: the proposed fix using matchDetailed is unsafe because matchDetailed mutates matcher state."
verified_removable_lines: 0
```

```yaml
id: NAV-06
verdict: PARTLY
verified_severity: low
quote_check: "PASS (app/lib/routes/navigation_screen.dart:5657-5670; app/lib/components/navigation/nav_button_row.dart:41-54)"
proof_check: "git grep -n --untracked -w _programmaticClimbExpandDepth -- app/lib/routes/navigation_screen.dart -> 9 matches (485, 5657, 5665, 5666, 5681, 5682, 5688, 5689, 5709)"
guards_checked: "app/lib/routes/navigation_screen.dart:484, 5700-5714 (_onSheetExtentChanged sets _elevationSheetWasExpanded = true only when showingElevation && size >= snaps.elevation - 0.04, and clears it when size <= snaps.stats + 0.02)"
wrong_part: "prematurely dismissing active climb during normal stats -> elevation expansion"
reason: "_programmaticClimbExpandDepth indeed decrements in the first postFrameCallback before toggle()'s 300ms animateTo runs/completes (unlike lines 5680-5684 which await animateTo.whenComplete), rendering the depth guard ineffective during toggle(). However, in normal stats -> elevation expansion _elevationSheetWasExpanded is false until size >= snaps.elevation - 0.04, so _onSheetExtentChanged does not prematurely dismiss the active climb. Re-graded high -> low."
verified_removable_lines: 0
```

```yaml
id: NAV-07
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/navigation_screen.dart:4038-4046,4054-4061)"
proof_check: "git grep -n --untracked -w computePanorama -- app/lib -> 3 matches (navigation_screen.dart:4039; peak_finder_engine.dart:345,364)"
guards_checked: "app/lib/util/navigation/peak_finder_engine.dart:40-185 (720 azimuth bins up to 35 km plus peak line-of-sight loops); computePanoramaInBackground uses Isolate.run"
wrong_part: ""
reason: "_openPeakFinderSheet synchronously executes _peakFinder.computePanorama (720-ray DEM raymarch + peak LOS occlusion checks) on the UI isolate on initial open even though computePanoramaInBackground is used for recomputes right below."
verified_removable_lines: 0
```

```yaml
id: NAV-08
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/navigation_screen.dart:987-988,1385-1391,5523-5531)"
proof_check: "git grep -n --untracked -w smartOutdoorPrefsProvider -- app/lib -> 14 matches across settings_tab.dart, navigation_screen.dart, and settings_notifications_screen.dart"
guards_checked: "app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301 (writes to fixed smart_outdoor_prefs.json.tmp with no write lock); settings_notifications_screen.dart:53-79 and settings_tab.dart:35-47 serialize via _writeChain + store.load() + ref.invalidate(smartOutdoorPrefsProvider), whereas navigation_screen.dart does not"
wrong_part: ""
reason: "_loadOutdoorPrefs lacks an epoch guard against early toggles, _toggleVoiceCoach fires unawaited _outdoorPrefsStore.save(next) sharing the single .tmp file without reloading from disk or invalidating smartOutdoorPrefsProvider, and _toggleScreenTimeoutMode saves local _outdoorPrefs without reloading disk state first."
verified_removable_lines: 0
```

```yaml
id: NAV-09
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/routes/navigation_screen.dart:4788-4795)"
proof_check: "git grep -n --untracked -w renameSession -- app/lib -> 2 matches (navigation_screen.dart:4793; active_navigation_host.dart:140)"
guards_checked: "app/lib/services/navigation/active_navigation_host.dart:140-144 (renameSession early-returns when s.trailName == trailName)"
wrong_part: ""
reason: "NavigationScreen.build schedules an addPostFrameCallback calling host?.renameSession(loadedTrailName) on every widget rebuild. Re-graded medium -> low because ActiveNavigationHost.renameSession guards `if (s == null || trailName.isEmpty || s.trailName == trailName) return;`, preventing redundant state updates or rebuilds."
verified_removable_lines: 0
```

```yaml
id: NAV-10
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/navigation/nav_track_progress_controller.dart:611-616,1685-1697)"
proof_check: "git grep -n --untracked -w _terrainWorkerRequested -- app/lib -> 3 matches (nav_track_progress_controller.dart:297,573,1685)"
guards_checked: "app/lib/services/navigation/nav_track_progress_controller.dart:1157-1163 (_offTrailNotifier.value == null triggers recompute on next GPS fix; otherwise _rerouteGate fires after 10s/20m), 1730-1747 (setOffTrailSheetOpen)"
wrong_part: ""
reason: "If off-trail triggers while _spawnWorker is still starting (_terrainWorker == null), recomputeOffTrailReroute records _rerouteGate and returns without scheduling a follow-up on worker ready. Re-graded medium -> low because if no backtrack exists (_offTrailNotifier.value == null) the next GPS fix (~1s) retries immediately, and otherwise _rerouteGate retries after 10s/20m."
verified_removable_lines: 0
```

```yaml
id: NAV-11
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/util/navigation/cooperative_gps_fusion.dart:282-286; web/src/lib/navigation/cooperative_gps_fusion.ts:10-12)"
proof_check: "git grep -n --untracked -e 'MAX_PEER_AGE_MS' -e 'maxPeerAgeMs' -- app/lib/util/navigation web/src/lib/navigation -> 7 matches (Dart 30000 at line 283, TS 12_000 at line 10)"
guards_checked: "app/test/util/navigation/cooperative_gps_fusion_test.dart:344 tests 30s; web/src/lib/navigation/smart_gps_engine.test.ts:64 tests 12s; git grep -i consensus -- web/src/lib/navigation -> 0 matches"
wrong_part: ""
reason: "Verified parameter drift between the Dart and TypeScript CooperativeGpsFusion ports (30s vs 12s peer freshness window with no documentation of intentional divergence), and GroupConsensusGuard exists only in Dart."
verified_removable_lines: 0
```

```yaml
id: NAV-12
verdict: REJECTED
verified_severity: medium
quote_check: "FAIL (app/lib/util/navigation/off_trail_router.dart:622-625 has `final absS = s.abs();` and `var hazardMult = absS > cliffSlopeRatioThreshold`, not `var hazardMult = s.abs() > cliffSlopeRatioThreshold`, and omits `heuristic(...)` and 13 loop lines without `...`)"
proof_check: "git grep -n --untracked -w _IntMinHeap -- app/lib/util/navigation/off_trail_router.dart -> 4 matches (122,126,688,2091)"
guards_checked: "app/lib/util/navigation/off_trail_router.dart:595-626, 2179-2215"
wrong_part: ""
reason: "Verbatim quote check failed (`s.abs() > cliffSlopeRatioThreshold` does not exist in off_trail_router.dart, which assigns `final absS = s.abs();` at line 623); rejected automatically per Rule 1."
verified_removable_lines: 0
```

```yaml
id: NAV-13
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/navigation/off_trail_router.dart:1350-1365; app/lib/util/navigation/ridge_sunset_calculator.dart:227-240)"
proof_check: "git grep -n --untracked 'while (hi - lo > 1)' -- app/lib/util/navigation -> 4 matches (eta_calculator.dart:394, gps_pace_coaster.dart:280, off_trail_router.dart:1352, ridge_sunset_calculator.dart:229)"
guards_checked: "eta_calculator.dart is imported by all three other files; eta_calculator._segmentIndexFor returns segment index for separate List<double> series while the other three interpolate distinct projections"
wrong_part: ""
reason: "The binary search and linear interpolation over List<NavTrackPoint>.distanceM is duplicated across 4 utilities (with minor span-threshold drift: >0.0 vs >1e-6). Re-graded medium -> low because each copy is small (~15 lines) and eta_calculator only shares the segment-index/t calculation rather than a full NavTrackPoint return."
verified_removable_lines: 35
```

```yaml
id: NAV-14
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/routes/navigation_screen.dart:2032-2049; app/lib/util/navigation/voice_cue_planner.dart:391-409)"
proof_check: "git grep -n --untracked 'cumM\\[' -- app/lib/routes/navigation_screen.dart app/lib/util/navigation/voice_cue_planner.dart -> 6 matches (2041,2043,2048 and 400,402,409)"
guards_checked: "navigation_screen.dart:1981,2029,5482 and voice_cue_planner.dart:382-425"
wrong_part: ""
reason: "_maneuverStartMetersForResponse in NavigationScreen and _resolveManeuverStartMeters in VoiceCuePlanner duplicate the same ~30-line cumulative-distance builder. Re-graded medium -> low (only 2 copies, small pure computation, no drift)."
verified_removable_lines: 28
```

```yaml
id: NAV-15
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/routes/navigation_screen.dart:5251; app/lib/components/navigation/nav_stats_sheet.dart:128,187,276; app/lib/components/navigation/nav_status_strip.dart:36,58)"
proof_check: "git grep -n --untracked -w onSelectOffTrailMode -- app web db plugins scripts -> 9 matches (6 in nav_stats_sheet/nav_status_strip/navigation_screen, 3 in widget tests; zero reads)"
guards_checked: "nav_status_strip.dart (full file has no reads of onSelectOffTrailMode); 3 widget tests pass no-op `(_) {}`"
wrong_part: ""
reason: "onSelectOffTrailMode is write-only callback plumbing from NavigationScreen through NavStatsSheet into NavStatusStrip and is never read."
verified_removable_lines: 9
```

```yaml
id: NAV-16
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/navigation/gps_diagnostics_sheet.dart:13-15,162-165; app/lib/components/navigation/nav_status_strip.dart:97-98)"
proof_check: "git grep -n --untracked -w gpsHealthListenableProvider -- app web db plugins scripts -> 3 matches (gps_diagnostics_sheet.dart:13,164; nav_status_strip.dart:98)"
guards_checked: "Entire repository checked for overrideWith/overrideWithValue; zero overrides exist"
wrong_part: ""
reason: "gpsHealthListenableProvider always evaluates to null and has zero override sites in production or test code."
verified_removable_lines: 6
```

```yaml
id: NAV-17
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/navigation/nav_button_row.dart:102-107,117-120,122; app/lib/routes/navigation_screen.dart:5292-5298)"
proof_check: "git grep -n --untracked -e 'showingElevation' -e 'statsProviderInstance' -e 'onTogglePause' -e 'onToggleElevation' -- app/lib/components/navigation/nav_button_row.dart -> only NavSheetElevationToggleController (lines 19-72) and NavButtonRow constructor/fields (lines 102-122); zero reads in build()"
guards_checked: "Checked nav_button_row.dart:127-265 and app/test/components/navigation/* (3 test files pass unused arguments to NavButtonRow)"
wrong_part: ""
reason: "showingElevation, statsProviderInstance, onTogglePause, and onToggleElevation on NavButtonRow are never read in build(), and the ListenableBuilder(listenable: _sheetElevationToggle) in navigation_screen.dart:5289-5305 only exists to pass the unused showingElevation parameter."
verified_removable_lines: 15
```
