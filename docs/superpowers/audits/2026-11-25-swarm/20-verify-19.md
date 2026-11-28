# Verification Report — Batch 19 (`XDEAD-05`..`XDEAD-18`)

```yaml
id: XDEAD-05
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/navigation/offline_voice_coach.dart:101-106,134-145)"
proof_check: "git grep -n --untracked -w activeLanguage -- app web db plugins scripts Makefile .github contracts fixtures deploy -> only line 106; git grep -n --untracked -w _activeLanguage -> lines 101, 106, 113, 136, 142 (declaration, getter, 3 writes in init); git grep across ':!docs/' -> same."
guards_checked: "Checked entire OfflineVoiceCoach class (lines 88-184) and all importers (navigation_screen.dart, settings_notifications_screen.dart, voice_cue_planner_test.dart); speak() never reads _activeLanguage or activeLanguage."
wrong_part: ""
reason: "OfflineVoiceCoach.activeLanguage has zero readers anywhere and _activeLanguage is strictly write-only in init(). Low-severity dead code."
verified_removable_lines: 5
```

```yaml
id: XDEAD-06
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/navigation/gps_health_watchdog.dart:230-233)"
proof_check: "git grep -n --untracked -w onStepsDelta -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> only app/lib/util/navigation/gps_health_watchdog.dart:230."
guards_checked: "Checked all GpsHealthWatchdog callers in navigation_screen.dart and gps_health_watchdog_test.dart; only onStepsTotal, onPowerStateChanged, onRawFix, onAcceptedFix, onRejectedFix, and onBatteryStatus are called. onRejectedFix already updates _explicitStepsDeltaDuringDuplicate."
wrong_part: ""
reason: "GpsHealthWatchdog.onStepsDelta has zero callers in production or tests. Low-severity dead code."
verified_removable_lines: 4
```

```yaml
id: XDEAD-07
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/routes/navigation_screen.dart:455-457)"
proof_check: "git grep -n --untracked -w gpsHealthNotifier -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> only app/lib/routes/navigation_screen.dart:456."
guards_checked: "Checked _NavigationScreenState and ActiveNavigationSessionHandle interface (active_navigation_host.dart); gpsHealthNotifier is on private _NavigationScreenState, not part of ActiveNavigationSessionHandle, and all internal listeners/builders (lines 984, 1504, 4388, 5217) read _gpsWatchdog.snapshotNotifier directly."
wrong_part: ""
reason: "The gpsHealthNotifier getter on _NavigationScreenState has zero callers anywhere. Low-severity dead code."
verified_removable_lines: 2
```

```yaml
id: XDEAD-08
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/hooks/trail_reviews.go:19-20, db/main.go:229)"
proof_check: "git grep -n --untracked -w ClientIDCreateGuardCollections -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> definition at db/hooks/trail_reviews.go:19-20 and test assertion at db/hooks/trail_reviews_test.go:391-392."
guards_checked: "Checked db/main.go:229 which hardcodes (\"trails\", \"waypoints\", \"summit_logs\", \"comments\") instead of referencing hooks.ClientIDCreateGuardCollections..., and all callers of ClientIDCreateGuard across db/."
wrong_part: ""
reason: "ClientIDCreateGuardCollections is only referenced by a unit test while db/main.go duplicates the collection slice inline. Low-severity test-only drift risk; not directly dead-deletable without updating the test or wiring it in main.go."
verified_removable_lines: 0
```

```yaml
id: XDEAD-09
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/services/live/memory_store.go:1057-1070,420-429)"
proof_check: "git grep -n --untracked -w ActiveRespondersMap -> only db/services/live/memory_store.go:1057-1058; git grep -n --untracked -w PresenceCount -> db/services/live/memory_store.go:420-421 plus 4 test files (trail_live_sos_tombstone_test.go, trail_live_test.go, memory_store_test.go, sqlite_tuning_test.go)."
guards_checked: "Checked LiveMemoryStore methods and callers across db/; LiveMemoryStore is a concrete struct (no interface requires ActiveRespondersMap) and QueryActiveSos builds responder maps inline. PresenceCount has no production callers, only test callers."
wrong_part: ""
reason: "ActiveRespondersMap (14 lines) is completely dead with zero callers, while PresenceCount is test-only across 4 test files. Low-severity L1 finding; only ActiveRespondersMap is dead-removable."
verified_removable_lines: 14
```

```yaml
id: XDEAD-10
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/src/lib/stores/trail_store.ts:191-193)"
proof_check: "git grep -n --untracked -w editTrail -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> only web/src/lib/stores/trail_store.ts:193."
guards_checked: "Checked all files importing trail_store in web/ to rule out namespace or dynamic imports; all use named imports and none reference editTrail."
wrong_part: ""
reason: "Exported writable store editTrail in trail_store.ts has zero imports or references in production or tests. Low-severity dead code."
verified_removable_lines: 1
```

```yaml
id: XDEAD-11
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/src/lib/models/api/valhalla_trace_attributes_schema.ts:17-22)"
proof_check: "git grep -n --untracked -w TraceAttributesRequest -> only line 17; git grep -n --untracked -w TraceAttributesShapePoint -> only line 19 (same across ':!docs/')."
guards_checked: "Checked the sole importer web/src/routes/api/v1/valhalla/trace-attributes/+server.ts, which imports only TraceAttributesRequestSchema and TraceAttributesResponse."
wrong_part: ""
reason: "Both exported TypeScript types TraceAttributesRequest and TraceAttributesShapePoint have zero external or internal references. Low-severity dead code."
verified_removable_lines: 5
```

```yaml
id: XDEAD-12
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/health/calorie_estimator.dart:197-228)"
proof_check: "git grep -n --untracked -w estimateFromGpx -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> only app/lib/util/health/calorie_estimator.dart:198."
guards_checked: "Checked production callers and tests of CalorieEstimator; callers use estimateFromSamples / estimateFromSummary instead of estimateFromGpx."
wrong_part: ""
reason: "CalorieEstimator.estimateFromGpx (lines 197-228) has zero callers in production or tests. Low-severity dead code."
verified_removable_lines: 31
```

```yaml
id: XDEAD-13
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/map/trail_flyover_controller.dart:33-38,109)"
proof_check: "git grep -n --untracked -w lerpBearingShortestArc -> only line 33; git grep -n --untracked -w isPlayingListenable -> only line 109 (same across ':!docs/')."
guards_checked: "Checked trail_detail_map_screen.dart and trail_flyover_controller_test.dart; both read controller.isPlaying rather than isPlayingListenable, and _smoothedBearingAt uses vector cos/sin integration instead of lerpBearingShortestArc."
wrong_part: ""
reason: "Top-level lerpBearingShortestArc and getter isPlayingListenable have zero references anywhere. Low-severity dead code."
verified_removable_lines: 7
```

```yaml
id: XDEAD-14
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/navigation/return_to_start_detector.dart:62-69)"
proof_check: "git grep -n --untracked -w maxWalkedDistanceM -> only line 62; git grep -n --untracked -w setStartPosition -> only line 65 (same across ':!docs/')."
guards_checked: "Checked ReturnToStartDetector usages in navigation_screen.dart and return_to_start_detector_test.dart; _maxWalkedDistanceM is used internally by evaluate() and reset(), while the public maxWalkedDistanceM getter and setStartPosition() method have zero callers."
wrong_part: ""
reason: "ReturnToStartDetector.maxWalkedDistanceM getter and setStartPosition method have zero callers in production or tests. Low-severity dead code."
verified_removable_lines: 7
```

```yaml
id: XDEAD-15
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/tour/post_tour_highlight_scanner.dart:80-82)"
proof_check: "git grep -n --untracked -w prepareUploadBytes -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> only app/lib/util/tour/post_tour_highlight_scanner.dart:81."
guards_checked: "Checked PostTourPhotoCandidate.prepareStrippedBytes (lines 40-43) and tour_publish_provider.dart / photo_window_test.dart; callers invoke prepareStrippedBytes or stripTourPhotoBytes directly."
wrong_part: ""
reason: "PostTourHighlightScanner.prepareUploadBytes is an unused 3-line forwarding wrapper around stripTourPhotoBytes. Low-severity dead code."
verified_removable_lines: 3
```

```yaml
id: XDEAD-16
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/trail_live_service.dart:380-394,345-346)"
proof_check: "git grep -n --untracked -w resetOnlineNotifiedSosKeysForTest -> only app/lib/services/trail_live_service.dart:381; git grep -n --untracked -w \"chosenLocaleForTest|onlineNotifiedSosCountForTest|flushPendingSosClosureChecksForTest\" -- app/lib -> only their declarations in trail_live_service.dart (all callers are in app/test/)."
guards_checked: "Checked all test files under app/test/services/; chosenLocaleForTest, onlineNotifiedSosCountForTest, and flushPendingSosClosureChecksForTest are actively used in tests, whereas resetOnlineNotifiedSosKeysForTest has zero callers even in tests."
wrong_part: ""
reason: "resetOnlineNotifiedSosKeysForTest (lines 380-384) is completely unused even in tests, while the 3 sibling @visibleForTesting hooks are active test-only helpers. Low-severity dead code."
verified_removable_lines: 5
```

```yaml
id: XDEAD-17
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/models/route_travel_bucket.dart:366-377)"
proof_check: "git grep -n --untracked -w buildCostingOptions -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> doc comment at line 16, definition at line 367, and single test call at app/test/util/route/fitness_pace_test.dart:435."
guards_checked: "Checked all callers of costingOptionsFor (settings_tab.dart, fitness_pace_test.dart); production exclusively calls costingOptionsFor while buildCostingOptions duplicates it with different parameter names for 1 test assertion."
wrong_part: ""
reason: "buildCostingOptions is test-only (1 caller in fitness_pace_test.dart) and duplicates costingOptionsFor. Low-severity test-only wrapper."
verified_removable_lines: 0
```

```yaml
id: XDEAD-18
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/navigation/trail_maneuver_synthesizer.dart:49-58)"
proof_check: "git grep -n --untracked -w formatMarkingForVoice -- app web db plugins scripts Makefile .github contracts fixtures deploy (and ':!docs/') -> definition at line 49 and 5 test calls in app/test/util/navigation/voice_cue_planner_test.dart:95,99,103,107,111."
guards_checked: "Checked production callers in navigation_screen.dart (lines 1698, 2412), which exclusively call TrailManeuverSynthesizer.formatMarkingFromTags."
wrong_part: ""
reason: "TrailManeuverSynthesizer.formatMarkingForVoice is only called in voice_cue_planner_test.dart while production uses formatMarkingFromTags. Low-severity test-only method."
verified_removable_lines: 0
```
