# Verification Batch 12 (`PLAN-19`..`PLAN-33`)

```yaml
id: PLAN-19
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/util/route/route_intelligence_analyzer.dart:243-248, app/lib/util/route/multi_day_stage_splitter.dart:733-736, app/lib/util/route/trip_assistant_scorer.dart:531-534)"
proof_check: "git grep -n --untracked '600\\.0\\|1800\\.0' -- app/lib/util/route -> matches multi_day_stage_splitter.dart:735-736, route_intelligence_analyzer.dart:52,246-248, trip_assistant_scorer.dart:526,531,533"
guards_checked: "Checked route_intelligence_analyzer.dart:235-255, multi_day_stage_splitter.dart:726-739, trip_assistant_scorer.dart:233-240,506-538, valhalla.dart:14-45, and route_anchor_provider.dart:111-164. Note valhalla.dart:22-45 intentionally mirrors Valhalla server-side flat walking/cycling speed (5.1 / 18.0 km/h) when a segment has no Valhalla duration, but route_anchor_provider uses it directly for ElevationTab ETA while trip_assistant_scorer:521 adds +gain/600 on top of it (and uses 4.8 km/h when only trail.distance exists, with no descent term), and route_intelligence_analyzer/multi_day_stage_splitter duplicate 4.5 km/h + gain/600 + loss/1800 (and route_intelligence_analyzer:242 comment says 1200 m/h descent while code uses 1800.0)."
wrong_part: ""
reason: "Verified across all four files: three different pedestrian horizontal speeds (4.5, 4.8, 5.1 km/h), two different cycling speeds (15.0, 18.0 km/h), inconsistent descent handling, and direct duplication of the Naismith/Munter calculation between RouteIntelligenceAnalyzer and MultiDayStageSplitter."
verified_removable_lines: 8
```

```yaml
id: PLAN-20
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/util/route/trip_assistant_scorer.dart:671-681, app/lib/routes/multi_day_planner_screen.dart:113-122)"
proof_check: "git grep -n --untracked \"replaceAll('ă'\" -- app/lib -> 6 matches: multi_day_planner_screen.dart:116, settings_offline_regions_screen.dart:1320, massif_offline_pack_service.dart:71, rescue_coordinates.dart:79, watch_gpx_exporter.dart:36, trip_assistant_scorer.dart:674"
guards_checked: "Inspected all 6 files in app/lib. rescue_coordinates.dart:77 exports stripRomanianDiacritics (which also strips uppercase and non-ASCII), while the other 5 sites duplicate the identical 7-line lowercase .replaceAll('ă','a')..replaceAll('ţ','t') chain."
wrong_part: ""
reason: "Verbatim duplication of the 7-line Romanian diacritic folding chain in TripAssistantScorer and MultiDayPlannerScreen, and in fact duplicated across 5+ files in app/lib (3+ duplicated places -> medium severity)."
verified_removable_lines: 8
```

```yaml
id: PLAN-21
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/route_planner/travel_profile_sheet.dart:41-50, app/lib/components/route_planner/settings_tab.dart:383-391)"
proof_check: "git grep -n --untracked -w 'localizedLabel\\|localizedDescription' -- app -> only called in settings_tab.dart:384,391, defined in route_travel_bucket.dart:75,92, and tested in fitness_pace_test.dart"
guards_checked: "Checked travel_profile_sheet.dart:14-61, route_travel_bucket.dart:41-107, callers of showTravelProfileSheet (new_hike_actions.dart:34,109, map_screen.dart:1693), and travel_profile_sheet_test.dart:54-127 (note widget tests wrap MaterialApp without localizationsDelegates, so AppLocalizations.of(context) may be null in headless tests)."
wrong_part: ""
reason: "showTravelProfileSheet is used in production entry points (new_hike_actions, map_screen) and renders hardcoded English bucket.label/bucket.description instead of bucket.localizedLabel(l10n)/bucket.localizedDescription(l10n) already implemented in RouteTravelBucketData and used by SettingsTab."
verified_removable_lines: 0
```

```yaml
id: PLAN-22
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/route/multi_day_plan_store.dart:21-24,63-66)"
proof_check: "git grep -n --untracked -w 'MultiDayPlanStore\\|multiDayPlanStoreProvider' -- app web db plugins scripts; also git grep -n --untracked -w 'multi_day_plans\\.json' -- app -> only multi_day_planner_screen.dart:136 calls save(itinerary); multi_day_plan_store.dart defines class and provider; multi_day_stage_splitter_test.dart tests persistence"
guards_checked: "Checked all callers across app, web, db, plugins, scripts. MultiDayPlanStore.save is called in multi_day_planner_screen.dart:136 before GPX export, loadAll is only called internally by save/delete, and delete has zero app/lib callers. multi_day_plans.json is never read in production."
wrong_part: ""
reason: "MultiDayPlanStore is write-only in production: saved itineraries are never loaded back in app/lib, and delete() has zero production callers."
verified_removable_lines: 10
```

```yaml
id: PLAN-23
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/route_planner/planner_poi_overlay.dart:10-20)"
proof_check: "git grep -n --untracked -w 'PlannerPoiOverlay' -- app web db plugins scripts -> only planner_poi_overlay.dart:10-11 and test/services/planner_poi_service_test.dart:703,717,739,767"
guards_checked: "Checked PlannerPoiFilterBar and PlannerPoiMiniCard callers: route_planner_screen.dart:572,610 uses PlannerPoiMiniCard and PlannerPoiFilterBar directly instead of the composite PlannerPoiOverlay wrapper."
wrong_part: ""
reason: "PlannerPoiOverlay has zero production callers in app/lib and is instantiated only in planner_poi_service_test.dart."
verified_removable_lines: 48
```

```yaml
id: PLAN-24
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/route/trip_assistant_scorer.dart:26-28,40-42)"
proof_check: "git grep -n --untracked -w 'userLat\\|userLon' -- app/lib/util/route/trip_assistant_scorer.dart app/lib/routes/trip_assistant_screen.dart app/test/util/route/trip_assistant_scorer_test.dart app/test/util/route/fitness_pace_test.dart -> only lines 26,27,40,41 in trip_assistant_scorer.dart"
guards_checked: "Checked all TripAssistantQuery usages and full-repo userLat/userLon grep; other matches are unrelated SOS/live-sync/GSM viewshed code. TripAssistantQuery.userLat and userLon are never passed or read anywhere."
wrong_part: ""
reason: "TripAssistantQuery.userLat and userLon are declared constructor parameters and fields that are never read in TripAssistantScorer or passed by TripAssistantScreen or tests."
verified_removable_lines: 4
```

```yaml
id: PLAN-25
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/route/planner_handoff.dart:239-252)"
proof_check: "git grep -n --untracked -w 'snapShapeToRoads' -- app web db plugins scripts -> planner_handoff.dart:239 (def), 254,307 (doc comments), and test/util/route/planner_handoff_test.dart:1540,1631"
guards_checked: "Checked all callers across app, web, db, plugins, scripts. Production callers use snapShapeToRoadsResult instead; snapShapeToRoads is only invoked in planner_handoff_test.dart."
wrong_part: ""
reason: "snapShapeToRoads is a thin wrapper over snapShapeToRoadsResult with zero production callers, kept alive solely by unit tests."
verified_removable_lines: 14
```

```yaml
id: PLAN-26
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/route/track_position_matcher.dart:166-176)"
proof_check: "git grep -n --untracked -w 'TrackPositionMatcher' -- app/lib and git grep -n --untracked '\\.update(' -- app/lib/services/navigation app/lib/util/route/track_position_matcher.dart app/lib/routes/navigation_screen.dart -> zero TrackPositionMatcher.update callers in app/lib; nav_track_progress_controller.dart:1009 and nav_terrain_worker_isolate.dart:607 call matchDetailed"
guards_checked: "Checked every TrackPositionMatcher reference in app/lib (nav_track_progress_controller.dart, nav_terrain_worker_isolate.dart, nav_live_sync_controller.dart) and all .update( calls in navigation code; only track_position_matcher_test.dart calls TrackPositionMatcher.update."
wrong_part: ""
reason: "TrackPositionMatcher.update has zero production callers (production uses matchDetailed) and is only exercised by track_position_matcher_test.dart."
verified_removable_lines: 23
```

```yaml
id: PLAN-27
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/provider/route_anchor_provider.dart:79-81)"
proof_check: "git grep -n --untracked -w 'canCloseLoop' -- app web db plugins scripts -> route_anchor_provider.dart:81 (getter definition) and route_anchor_list_tab.dart:265,302,305 (local variable final canCloseLoop = isRouteLoopClosable(anchors);)"
guards_checked: "Checked all occurrences of canCloseLoop across the entire repo including generated *.g.dart files and tests; RouteAnchorsState.canCloseLoop has zero callers."
wrong_part: ""
reason: "RouteAnchorsState.canCloseLoop getter is completely unused; RouteAnchorListTab computes a local canCloseLoop via isRouteLoopClosable(anchors) directly."
verified_removable_lines: 3
```

```yaml
id: PLAN-28
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/route/route_surface_waytype_analyzer.dart:69-80,196)"
proof_check: "git grep -n --untracked -w 'maxGradePct' -- app web db plugins scripts -> on RouteTypedSpan it appears only in route_surface_waytype_analyzer.dart (def, ==, hashCode, toString, inferFromGeometry, _appendOrMergeSpan), route_anchor_provider.dart:1789 (copy), route_planner_screen.dart:292 (copy), and route_surface_waytype_analyzer_test.dart:202,274; other matches are ClimbSegment.maxGradePct in climb_segment_detector.dart"
guards_checked: "Checked all RouteTypedSpan usages in app/lib and app/test. Production code populates and copies span.maxGradePct when merging/reversing spans, but never reads it for display, alerts, or scoring."
wrong_part: ""
reason: "RouteTypedSpan.maxGradePct is write-only in app/lib (populated in analyzer and copied during reverse/merge, never consumed in UI or intelligence logic) and only asserted in tests."
verified_removable_lines: 8
```

```yaml
id: PLAN-29
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/planner_poi_service.dart:338-350)"
proof_check: "git grep -n --untracked -w '_loadBundledAssets\\|_loadSalvamontAsset\\|_loadPeaksAsset' -- app web db plugins scripts -> only planner_poi_service.dart:334,338,341,342,352,400"
guards_checked: "Inspected _loadBundledAssets (lines 338-350), _loadSalvamontAsset (lines 352-398), and _loadPeaksAsset (lines 400-450). Both inner methods wrap their entire async body in try { ... } catch (_) {}, so neither can throw or reject Future.wait."
wrong_part: ""
reason: "Because _loadSalvamontAsset and _loadPeaksAsset catch and swallow all Errors/Exceptions internally, Future.wait in _loadBundledAssets never throws, making the catch (_) { _loadFuture = null; } retry branch unreachable and setting _bundledLoaded = true even if asset loading fails."
verified_removable_lines: 5
```

```yaml
id: PLAN-30
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/routes/route_planner_screen.dart:1218,1693, app/lib/components/route_planner/route_alerts_banner.dart:227-230, app/lib/components/route_planner/planner_poi_overlay.dart:439-440, app/lib/routes/trip_assistant_screen.dart:121)"
proof_check: "git grep -n --untracked \"'Trail View'\\|'Off-grid'\\|segmente off-grid\" -- app/lib -> matches route_alerts_banner.dart:229, route_planner_screen.dart:1218,1693 (plus surface_breakdown_bar.dart:500 and trail_detail_map_screen.dart:516); direct reads confirmed planner_poi_overlay.dart:439-440 and trip_assistant_screen.dart:121"
guards_checked: "Inspected all 4 cited files. Trail View and Off-grid in route_planner_screen.dart have no Romanian translation at all; route_alerts_banner.dart, planner_poi_overlay.dart, and trip_assistant_screen.dart use inline l10n.localeName.startsWith('ro') / isRo ternaries instead of AppLocalizations ARB keys."
wrong_part: ""
reason: "All cited UI strings bypass AppLocalizations (either untranslated English literals or inline isRo ternaries)."
verified_removable_lines: 0
```

```yaml
id: PLAN-31
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/route_planner/settings_tab.dart:97-105,188-189, app/lib/components/route_planner/route_anchor_sheet.dart:170-185)"
proof_check: "git grep -n --untracked -w 'scrollController' -- app/lib/components/route_planner -> matches elevation_tab.dart:17,33, route_anchor_list_tab.dart:43,124, route_anchor_sheet.dart:74,171-182, settings_tab.dart:102,189"
guards_checked: "Checked route_anchor_sheet.dart:14-22,44-49,164-187, elevation_tab.dart:16-35, and settings_tab.dart:97-105,188-189. Because _activeIndex is mutually exclusive (0, 1, or 2), at most one tab receives scrollController per build, avoiding a runtime multi-attachment exception, but both route_anchor_sheet.dart:17-18 and settings_tab.dart:97-100 docstrings explicitly claim scrollController is NEVER passed to SettingsTab/ElevationTab and only wired to RouteAnchorListTab."
wrong_part: ""
reason: "Implementation (SettingsTab/ElevationTab accepting scrollController and RouteAnchorSheet handing it off via _activeIndex) directly contradicts the explicit doc contracts on SettingsTab and RouteAnchorSheet."
verified_removable_lines: 0
```

```yaml
id: PLAN-32
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/route/map_matcher.dart:526-528)"
proof_check: "git grep -n --untracked 'segmentMeters' -- app/lib/util/route/map_matcher.dart -> lines 526 and 527"
guards_checked: "Checked RouteMapMatcher callers (navigation_provider.dart:95,123, track_position_matcher.dart:51) and map_matcher.dart:83,496-540. _cumulative is already passed in and indexed as _cumulative[i] and _cumulative[i + 1] at lines 497-498; using _cumulative[i + 1] - _cumulative[i] avoids per-candidate SphericalGreatCircle.distanceTo trig inside the window loop and guarantees atd stays within [_cumulative[i], _cumulative[i + 1]]."
wrong_part: ""
reason: "Recomputing SphericalGreatCircle(a).distanceTo(b) per candidate segment inside _candidatesInWindow is redundant work when _cumulative[i + 1] - _cumulative[i] is already available."
verified_removable_lines: 0
```

```yaml
id: PLAN-33
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/provider/route_anchor_provider.dart:92-106)"
proof_check: "git grep -n --untracked -w 'orderedSegments' -- app/lib/provider/route_anchor_provider.dart -> lines 92 and 146 (plus 8 more call sites across app/lib)"
guards_checked: "Checked all segment-producing methods in route_anchor_provider.dart (closeLoop at 1590 creates a fresh UniqueKey anchor rather than pointing back to anchors.first.id; makeOutAndBack, reorder, insert, reverse also use fresh IDs or linear index chains). However, RouteAnchorsState is a public immutable class with no invariant check, and orderedSegments has no visited-id guard, so any cycle in segments triggers an infinite loop."
wrong_part: ""
reason: "Defensive bug: orderedSegments walks beforeAnchorId -> afterAnchorId without a visited-id set; while current RouteAnchors mutators maintain acyclic chains, any cycle in segments causes an infinite loop/OOM."
verified_removable_lines: 0
```
