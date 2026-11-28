# Adversarial Verification — Batch 20 (`XDEAD-19`..`XDUP-07`)

```yaml
id: XDEAD-19
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/trail_nearby_places_service.dart:370-385)"
proof_check: "git grep -n --untracked -w fetchPlannerBbox -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 3 matches: app/lib/services/trail_nearby_places_service.dart:370 (definition) and app/test/services/planner_poi_service_test.dart:146,163."
guards_checked: "Checked app/lib/services/planner_poi_service.dart:586,638 which call tryFetchPlannerBbox directly; no production callers of fetchPlannerBbox anywhere in app/lib or other layers."
wrong_part: ""
reason: "Verbatim quote and grep proof match: fetchPlannerBbox is a trivial wrapper around tryFetchPlannerBbox with zero production callers and only one test caller. Low severity test-only wrapper; 0 net removable lines counted under test-only L1 rule."
verified_removable_lines: 0
```

```yaml
id: XDEAD-20
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/navigation/climb_segment_detector.dart:225-233)"
proof_check: "git grep -n --untracked -w detectFromGpx -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 3 matches: app/lib/util/navigation/climb_segment_detector.dart:225 (definition) and app/test/util/navigation/climb_segment_detector_test.dart:614,633."
guards_checked: "Verified no production callers across Dart, native plugins, or scripts; only referenced in climb_segment_detector_test.dart."
wrong_part: ""
reason: "Verbatim quote and grep proof match: ClimbSegmentDetector.detectFromGpx is a 9-line convenience wrapper used only in unit tests. Low severity test-only helper; 0 net removable lines counted under test-only L1 rule."
verified_removable_lines: 0
```

```yaml
id: XDEAD-21
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/src/lib/live/live_client.ts:383-387)"
proof_check: "git grep -n --untracked -w hasVotedOnReport -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 4 matches: web/src/lib/live/live_client.ts:383 (definition) and web/src/lib/live/live_client.test.ts:51,413,417. Also grepped live_client imports across web/ to confirm no barrel re-exports."
guards_checked: "Checked all imports of live_client.ts across web/src (Svelte routes/components and TS modules); none import hasVotedOnReport."
wrong_part: ""
reason: "Verbatim quote and grep proof match: hasVotedOnReport is exported from live_client.ts and called only in live_client.test.ts. Low severity test-only export; 0 net removable lines counted under test-only L1 rule."
verified_removable_lines: 0
```

```yaml
id: XDEAD-22
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/src/lib/server/live/vapid_push.ts:274)"
proof_check: "git grep -n --untracked -w isAllowedWebPushEndpoint -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 5 matches: web/src/lib/server/live/vapid_push.ts:274 (alias export) and web/src/lib/server/live/vapid_push.test.ts:22,28,29,30. Also grepped vapid_push imports across web/ to verify no barrel re-exports."
guards_checked: "Checked all importers of vapid_push.ts in web/src (routes and tests); production routes only use getVapidPublicKey / dispatchSosPushNotifications / isPublicHttpsPushEndpoint."
wrong_part: ""
reason: "Verbatim quote and grep proof match: isAllowedWebPushEndpoint is an alias for isPublicHttpsPushEndpoint tested solely for reference equality in vapid_push.test.ts. Low severity test-only alias; 0 net removable lines counted under test-only L1 rule."
verified_removable_lines: 0
```

```yaml
id: XDEAD-23
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (app/lib/theme/theme.dart:8-9, app/lib/main.dart:1075-1078)"
proof_check: "git grep -n --untracked -w lightTheme -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 18 matches: app/lib/theme/theme.dart:9 (definition) and 17 test usages across 8 files in app/test/ (map_layers_sheet_max_overlays_test.dart, airplane_battery_tip_banner_test.dart, hold_to_finish_button_test.dart, peak_finder_sheet_test.dart, elevation_profile_scrub_sync_test.dart, trail_sticky_cta_bar_test.dart, massif_delta_sync_test.dart, massif_offline_pack_service_test.dart, outdoor_tokens_test.dart)."
guards_checked: "Verified main.dart:1075 calls AppTheme.createTheme(Brightness.light, sunMode: sunMode) directly rather than AppTheme.lightTheme, while darkTheme and sunTheme remain on AppTheme."
wrong_part: ""
reason: "Verbatim quote and grep proof confirm AppTheme.lightTheme has zero production callers and is used purely as a test fixture across 8+ widget/unit tests. Info-level observation; 0 removable lines."
verified_removable_lines: 0
```

```yaml
id: XDEAD-24
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/navigation/nav_session_persistence.dart:732-736,435)"
proof_check: "git grep -n --untracked -w markClearedAndDelete -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 2 matches: app/lib/services/navigation/nav_session_persistence.dart:734 and app/test/services/navigation/nav_track_progress_replace_route_test.dart:227."
guards_checked: "Verified NavSessionPersistence.documents at line 435 wires clearRouteOverride: ActiveRouteOverrideStore.clearDocumentsInBackground instead of markClearedAndDelete."
wrong_part: ""
reason: "Verbatim quote and grep proof match: ActiveRouteOverrideStore.markClearedAndDelete was superseded in production by clearDocumentsInBackground and has only one test caller. Low severity test-only helper; 0 net removable lines counted under test-only L1 rule."
verified_removable_lines: 0
```

```yaml
id: XDEAD-25
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (db/services/live/rate_limiter.go:226-235, db/services/live/vapid_push.go:75-78)"
proof_check: "git grep -n --untracked -w TotalTrackedKeys -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 5 matches (rate_limiter.go:226,227, device_identity_test.go:152, rate_limiter_test.go:164,165). git grep -n --untracked -w GenerateTestSubscriberKeys -- app web db plugins scripts Makefile .github contracts fixtures deploy -> 9 matches (vapid_push.go:75,76, vapid_push_test.go:93,179, db/routes/trail_live_body_cap_test.go:171,173, trail_live_public_test.go:117,119, trail_live_push_test.go:492,494)."
guards_checked: "Checked Go package declarations: db/routes/*_test.go are in package routes, which cannot import symbols from db/services/live/*_test.go; GenerateTestSubscriberKeys is intentionally exported in package live for cross-package route tests. device_identity_test.go is in package live."
wrong_part: ""
reason: "Both exports live in production .go files and have only *_test.go callers. Severity is info because GenerateTestSubscriberKeys is an explicit cross-package test helper for package routes tests; 0 removable lines."
verified_removable_lines: 0
```

```yaml
id: XDUP-01
verdict: REJECTED
verified_severity: info
quote_check: "FAIL (app/lib/util/navigation/nav_fix.dart:92 defines `double navDistanceM(double lat1, double lon1, double lat2, double lon2)`, NOT `double haversineMeters(...)` as quoted; `haversineMeters` does not exist in nav_fix.dart)"
proof_check: "git grep -n --untracked '6371' -- app/lib web/src db scripts confirms Earth radii 6371000.0, 6371008.8, and 6371.0 across files; git grep -n --untracked 'haversineMeters' -- app web db scripts shows haversineMeters in app/lib is in app/lib/util/gpx/conversion.dart:105 (taking Wpt a, Wpt b), not nav_fix.dart."
guards_checked: "Inspected all 7 cited files; also noted 6371008.8 vs 6371000.0 differs by 0.00014% (~1.4 mm/km) and Dart/TS/Go/Python cannot share a single runtime helper across languages."
wrong_part: ""
reason: "Automatic REJECTED per verification protocol rule 1: the quoted signature `double haversineMeters(double lat1, double lon1, double lat2, double lon2)` at app/lib/util/navigation/nav_fix.dart:88-93 does not exist verbatim (actual function is `navDistanceM`), and the proposed fix also references the nonexistent `nav_fix.dart:haversineMeters`."
verified_removable_lines: 0
```

```yaml
id: XDUP-02
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/navigation/nav_track_progress_controller.dart:1431-1449, app/lib/util/route/track_position_matcher.dart:360-365)"
proof_check: "git grep -n --untracked -E '111320|LocalFrame|projectOntoSegment' -- app/lib web/src db -> confirmed 111320.0 tangent-plane projections across nav_track_progress_controller.dart (lines 1431, 1457), track_position_matcher.dart:62, map_matcher.dart:493, off_trail_router.dart (lines 240, 996, 1929), photo_window.dart:115, post_tour_highlight_scanner.dart:290, multi_day_stage_splitter.dart:1086, alongside LocalFrame in nav_fix.dart:107 (_kEarthRadiusM * pi / 180 = 111195.08) and Go pointToSegmentProjectionMeters in db/plugins/importer/importer.go:376 (6371000 * pi / 180 = 111194.93)."
guards_checked: "Verified web/src/lib/navigation already canonicalized on geo_math.ts:projectOntoSegment, and TrackPositionMatcher precomputes _segCosMidLat/_segAbX/_segAbY/_segLenSq for hot-path matching; the remaining 5+ Dart files duplicate ad-hoc tangent-plane segment projections with divergent constants (111320.0 vs 6371008.8*pi/180, cos(lat) vs cosMidLat)."
wrong_part: ""
reason: "Verbatim quotes and grep proof hold across all 8 cited files. Six+ ad-hoc Dart tangent-plane polyline projection loops duplicate geometry math with slightly divergent scale constants and clamping thresholds. Medium severity; ~40 net lines removable in Dart after extracting one shared segment projection helper."
verified_removable_lines: 40
```

```yaml
id: XDUP-03
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/util/navigation/nav_fix_pipeline.dart:448-457, app/lib/services/tile_proxy_server.dart:551-555, app/lib/services/route_weather_timeline_service.dart:991-993)"
proof_check: "git grep -n --untracked '\\.rename' -- app/lib -> 25 .rename/.renameSync calls across 16 files in app/lib (plus 4 non-file-rename hits in list_detail_screen.dart / navigation_screen.dart and 1 non-atomic direct write at trail_live_service.dart:64)."
guards_checked: "Checked all cited sites: planner_poi_service.dart:752-755 uses unique .tmp.<us> + flush: true + dir.create + orphan cleanup; nav_fix_pipeline.dart:448-457 and smart_outdoor_prefs_store.dart:294-299 reuse static $fileName.tmp without cleanup; tile_proxy_server.dart:554 omits flush: true; nav_fix_pipeline.dart omits dir.create(recursive: true); route_weather_timeline_service.dart:991-993 uses sync write/rename; trail_live_service.dart:64 writes directly without temp+rename."
wrong_part: ""
reason: "All quotes match verbatim and 15+ files duplicate atomic write-and-rename logic with inconsistent durability (flush, dir creation, unique temp names, orphan cleanup). Medium severity; ~45 net lines removable by consolidating into a shared atomicWriteString/atomicWriteBytes helper."
verified_removable_lines: 45
```

```yaml
id: XDUP-04
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/provider/navigation_stats_provider.dart:392-413, app/lib/util/navigation/weighted_gps_altitude_filter.dart:46-51)"
proof_check: "git grep -n --untracked -w 'elevationGainM' -- app/lib/util/navigation app/lib/provider app/lib/services/navigation && git grep -n --untracked -w 'elevationLossM' -- app/lib/util/navigation app/lib/provider app/lib/services/navigation -> only weighted_gps_altitude_filter.dart:50,51 (and weighted_gps_altitude_filter_test.dart in app/test/)."
guards_checked: "Inspected weighted_gps_altitude_filter.dart:1-126 and navigation_stats_provider.dart:380-429. Note _lastCommittedEle/_lastCommittedDistM are still used via committedAltitudeM, and because NavigationStatsNotifier reads only committedAltitudeM and applies kAltitudeNoiseFloorMeters itself, _elevationGainM/_elevationLossM are write-only in production (read only in weighted_gps_altitude_filter_test.dart:115-151)."
wrong_part: ""
reason: "Verbatim quote and grep proof match: WeightedGpsAltitudeFilter maintains _elevationGainM/_elevationLossM hysteresis accumulators with 0 production callers while NavigationStatsNotifier performs gain/loss accumulation. Downgraded from medium to low because the redundant accumulators are write-only in production (cannot desync any production consumer) and represent ~11 lines of dead accumulation."
verified_removable_lines: 11
```

```yaml
id: XDUP-05
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (web/src/lib/navigation/nav_terrain_codec.ts:116-143, web/src/lib/navigation/geo_math.ts:274-309, web/src/lib/navigation/trail_maneuver_synthesizer.ts:34-62)"
proof_check: "git grep -n --untracked -E 'smoothFivePoint|smoothElevations|radius = Math.min\\(2' -- web/src/lib -> confirmed 4 occurrences in web/src/lib/navigation/: geo_math.ts:274-309 (15m chord, run>0.5, clamped [-100,100]), trail_maneuver_synthesizer.ts:34-62 (20m chord, run>1, unclamped), and two copies in nav_terrain_codec.ts at lines 116-143 (15m chord, run>0.5, unclamped) and 254-280 (15m chord, run>0.5, clamped [-100,100])."
guards_checked: "Verified vendor/maplibre-elevation-profile/tools.ts:smoothElevations is a distinct configurable-window Position[] helper, whereas the 3 cited modules in web/src/lib/navigation/ implement the exact same 5-point symmetric smoothing + chord-based grade logic with drifted parameters."
wrong_part: ""
reason: "Verbatim quotes and proof match (even finding a 4th copy at nav_terrain_codec.ts:254-280). Three+ duplicated smoothing/grade implementations in web/src/lib/navigation with divergent chord lengths (15m vs 20m), min run thresholds (0.5 vs 1), and clamping behavior. Medium severity; ~45 net lines removable."
verified_removable_lines: 45
```

```yaml
id: XDUP-06
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/services/navigation/nav_track_progress_controller.dart:1430-1436, web/src/lib/navigation/route_map_matcher.ts:132,536-539, app/lib/util/route/track_position_matcher.dart:353-356)"
proof_check: "git grep -n --untracked -E '_crossTrackToTrailM|_nearestAlongTrackM|findGlobalNearest|_nearestInWindow|computeBacktrackRoute' -- app/lib web/src -> confirmed RouteMapMatcher.update calls findGlobalNearest (linear 0..points.length-1) on every fix at route_map_matcher.ts:132; TrackPositionMatcher._nearestInWindow loops 0.._shape.length-1 linearly at track_position_matcher.dart:353 (called per off-trail fix <=3km via _advanceCorridorAlong); NavTrackProgressController._crossTrackToTrailM and _nearestAlongTrackM scan 0.._navTrackPoints.length-1 linearly (with computeBacktrackRoute calling _crossTrackToTrailM per breadcrumb in last 1000m, O(B*N)); OffTrailRouter.compute scans 0..trailPoints.length-1 linearly at off_trail_router.dart:257."
guards_checked: "Checked TrackPositionMatcher._globalNearest (lines 398-474), which DOES use a 200m spatial grid, yet _nearestInWindow (lines 347-390) still loops linearly over all _shape segments instead of binary-searching _cumulative, and NavTrackProgressController re-implements _crossTrackToTrailM/_nearestAlongTrackM instead of reusing TrackPositionMatcher."
wrong_part: ""
reason: "All quotes and O(N) per-GPS-fix (and O(B*N) backtrack) loops are verified in source: TS RouteMapMatcher.findGlobalNearest runs O(N) on every single GPS fix, Dart TrackPositionMatcher._nearestInWindow runs O(N) on off-trail fixes instead of binary-searching _cumulative, and NavTrackProgressController duplicates O(N) loops. High severity per §6 rubric (O(n) per-GPS-fix work growing with track length on long hikes); ~45 net lines removable for the duplicated Dart loops."
verified_removable_lines: 45
```

```yaml
id: XDUP-07
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/routes/navigation_screen.dart:5523-5531, app/lib/theme/outdoor_tokens.dart:243-246, app/lib/util/navigation/smart_outdoor_prefs_store.dart:294-299)"
proof_check: "git grep -n --untracked -E 'SmartOutdoorPrefsStore|smartOutdoorPrefsProvider|_outdoorPrefsStore' -- app/lib -> confirmed 6 independent writers: SmartOutdoorPrefsNotifier (settings_tab.dart:35-47), SunModeNotifier (outdoor_tokens.dart:239-249), WifiAutoDownloadSavedNotifier (massif_offline_pack_service.dart:1035-1045), SettingsNotificationsScreen (settings_notifications_screen.dart:60-80), PeakFinderSheet (peak_finder_sheet.dart:108-120), and NavigationScreen (navigation_screen.dart:1385-1397,5513-5535)."
guards_checked: "Checked synchronization and provider invalidation across all 6 writers: SunModeNotifier, WifiAutoDownloadSavedNotifier, and PeakFinderSheet each use separate or no _writeChain and never invalidate smartOutdoorPrefsProvider; NavigationScreen writes its stale in-memory _outdoorPrefs without re-loading from disk (and _toggleVoiceCoach does not invalidate smartOutdoorPrefsProvider); SmartOutdoorPrefsStore.save uses a fixed '$fileName.tmp' path without locking, allowing concurrent writers to collide on the same temp file and silently clobber each other's persisted settings."
wrong_part: ""
reason: "Verbatim quotes and all 6 independent writers verified. Toggling Sun Mode, Wi-Fi auto-download, or PeakFinder offset and then toggling Voice Coach or Screen Timeout Mode in NavigationScreen writes stale _outdoorPrefs over disk and silently reverts those persisted settings; concurrent saves also race on the shared .tmp filename. High severity behavior bug hit in normal use; ~25 net lines removable by centralizing read-modify-write locking in SmartOutdoorPrefsStore/Notifier."
verified_removable_lines: 25
```
