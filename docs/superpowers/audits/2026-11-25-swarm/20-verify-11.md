# Verification Batch 11 (`PLAN-04`..`PLAN-18`)

```yaml
id: PLAN-04
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/util/route/segment.dart:109-121, app/lib/provider/route_anchor_provider.dart:1282-1291)"
proof_check: "git grep -n --untracked -w '_resolveTraceAttributes' -- app/lib -> 3 matches (route_anchor_provider.dart:372 in _applySegment, :476 definition, :1121 in seedFromTrack; absent in insertAnchorOnSegment)"
guards_checked: "Checked splitSegmentAt in segment.dart:84-122, insertAnchorOnSegment in route_anchor_provider.dart:1238-1292, _resolveElevation in route_anchor_provider.dart:388-470, insertAnchorAtIndex:1343 (_cancelSegmentFetchesForKey), and segment_test.dart:19-75 (only checks anchor IDs, state, and polyline)."
wrong_part: ""
reason: "splitSegmentAt drops durationSeconds, elevationProfile, elevations, and typedSpans when splitting a segment. insertAnchorOnSegment calls _resolveElevation for both halves without calling _cancelSegmentFetchesForKey(key) or _resolveTraceAttributes when targetSegment.state == SegmentState.routed, causing _resolveElevation to overwrite Valhalla OSM surface/waytype/SAC tags with local geometry inference and leaving durationSeconds null."
verified_removable_lines: 0
```

```yaml
id: PLAN-05
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/trip_assistant_screen.dart:54-62, 102-108)"
proof_check: "git grep -n --untracked -w 'fitnessPaceProvider\\|terrainDemGrid' -- app/lib/routes/trip_assistant_screen.dart -> 0 matches; git grep -n --untracked -w 'terrainDemGrid' -- app/lib -> 8 matches (set only in navigation_screen.dart:683/4426, read in route_planner_screen.dart:1418 and trail_panel.dart:659,721)"
guards_checked: "Checked TripAssistantScreen (trip_assistant_screen.dart:30-350), TripAssistantScorer.evaluate (trip_assistant_scorer.dart:145-164), tile_proxy_server.dart:325, and trip_assistant_scorer_test.dart:274-310. Note: tileProxyServerProvider?.terrainDemGrid is only populated while NavigationScreen is mounted, so it is null outside navigation, whereas fitnessPaceProvider is always active via SmartOutdoorPrefsStore."
wrong_part: ""
reason: "TripAssistantScreen omits fitnessPaceProvider (always defaulting paceLevel to FitnessPaceLevel.moderate in TripAssistantScorer.evaluate) and omits terrainDemGrid, skewing estimated hike durations and ridge-sunset safety statuses for non-moderate hikers. It also runs TripAssistantScorer.evaluate synchronously inside build() whenever _hasEvaluated is true."
verified_removable_lines: 0
```

```yaml
id: PLAN-06
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/route_planner_screen.dart:105-155)"
proof_check: "wc -l app/lib/routes/route_planner_screen.dart -> 1860 lines"
guards_checked: "Inspected route_planner_screen.dart sections: off-grid retry/sheet coordinator (124-136, 301-385, 440-480), POI overlay/query/layer (140-153, 937-1194), TrailView overlay/query (155-160, 1196-1398), and route intelligence/weather sheet (270-299, 1400-1461, 1650-1860). No §3 known decision exempts this god file."
wrong_part: ""
reason: "route_planner_screen.dart is 1860 lines and couples MapLibre controller/layer lifecycle, off-grid modal coordination, Overpass POI querying/filtering, TrailView photo/highlight overlays, and route intelligence analytics/weather sheet assembly in a single StatefulWidget."
verified_removable_lines: 0
```

```yaml
id: PLAN-07
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/provider/route_anchor_provider.dart:192-216)"
proof_check: "wc -l app/lib/provider/route_anchor_provider.dart -> 1837 lines"
guards_checked: "Inspected route_anchor_provider.dart: state/stats models (19-180), 4 parallel CancelToken+generation async pipelines (_inFlight, _locationInFlight, _elevationInFlight, _traceAttrInFlight at 196-216 and 246-644), nearest-trail snapping (780-932), and anchor-graph mutations/undo/redo (937-1837)."
wrong_part: ""
reason: "route_anchor_provider.dart is 1837 lines combining immutable state/stats classes, 4 manually synchronized CancelToken/generation request maps (whose manual bookkeeping already leaked bugs in PLAN-04 and PLAN-17), trace-attributes trail snapping, and graph mutations."
verified_removable_lines: 0
```

```yaml
id: PLAN-08
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/route_planner/settings_tab.dart:62-90)"
proof_check: "git grep -n --untracked -w 'fitnessPaceProvider' -- app/lib -> 20 matches across 9 files (including navigation/trail/multi-day screens); git grep -n --untracked -w 'smartOutdoorPrefsProvider' -- app/lib -> also imported by navigation_screen.dart:41 and settings_notifications_screen.dart:14 from settings_tab.dart"
guards_checked: "Checked settings_tab.dart:15-91 and all cross-feature consumers (navigation_screen.dart, settings_notifications_screen.dart, multi_day_planner_screen.dart, trail_panel.dart, trail_stats_row.dart, trail_time_card.dart, route_weather_strip.dart, drop_pin_nearby_trails_sheet.dart). §3 notes SmartOutdoorPrefsStore avoids ObjectBox schema churn, which does not require hosting Riverpod providers inside a UI tab widget."
wrong_part: ""
reason: "App-wide Riverpod preference providers (smartOutdoorPrefsProvider, fitnessPaceProvider, maxSacGradeProvider, avoidSteepHillsProvider) are defined inside the route-planner UI widget file settings_tab.dart, forcing unrelated screens and trail widgets to import a planner tab widget. Re-graded to low under §6 as a clean layering simplification with no runtime bug or measurable bundle cost."
verified_removable_lines: 0
```

```yaml
id: PLAN-09
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/provider/route_anchor_provider.dart:108-123)"
proof_check: "git grep -n --untracked -w 'estimatedDurationSeconds' -- app/lib -> callers at elevation_tab.dart:29, planner_handoff.dart:675, and trail_create_screen.dart:379"
guards_checked: "Checked RouteAnchorsState.orderedSegments (92-106), cumulativeStatsByAnchorId (131-165), and all RouteAnchors mutation methods in route_anchor_provider.dart (resetForSession, seedFromTrack, appendAnchor, dragAnchor, insertAnchorOnSegment, insertAnchorAtIndex, deleteAnchor, reorderAnchors, deleteAllAnchors, reverseRoute, closeLoop, makeOutAndBack). All mutations maintain segments 1:1 with anchors."
wrong_part: ""
reason: "RouteAnchorsState.estimatedDurationSeconds sums raw segments instead of walking orderedSegments (contradicting orderedSegments' own doc comment and cumulativeStatsByAnchorId). Re-graded to low under §6 because all RouteAnchors mutations keep segments synchronized with anchors, so no detached/orphaned segment occurs in normal app flows unless constructed directly."
verified_removable_lines: 0
```

```yaml
id: PLAN-10
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/route_planner_screen.dart:943-960, 989-995, 1005-1012)"
proof_check: "git grep -n --untracked -w '_discoveredWaterById' -- app/lib -> 4 matches (route_planner_screen.dart:153, 629, 1008, 1009)"
guards_checked: "Checked PlannerPoiService.queryViewport (planner_poi_service.dart:491-566), which explicitly supports zoom < kMinOverpassZoom by returning bundled Salvamont/peaks without Overpass, and RoutePlannerScreen._filterPoisByCategories (1036-1045) + _onPoiCategoriesChanged (1047-1068). Note: UI display filters locally via _filterPoisByCategories at line 1004, while queryViewport receives categories: null."
wrong_part: ""
reason: "RoutePlannerScreen short-circuits and clears _allViewportPois/_visiblePois below zoom 11.5 (dropping offline bundled Salvamont and peak/pass POIs that PlannerPoiService.queryViewport supports at all zooms), omits categories when calling queryViewport (triggering Overpass grid-cache/network work even when only offline categories are selected), and inserts into _discoveredWaterById without bound or pruning, feeding an ever-growing waterPoints list into RouteAlertsBanner."
verified_removable_lines: 0
```

```yaml
id: PLAN-11
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/route_weather_timeline_service.dart:291, 935-940, 991-993)"
proof_check: "git grep -n --untracked -w '_memoryCache' -- app/lib/services/route_weather_timeline_service.dart -> 4 matches (lines 291, 778, 786, 805)"
guards_checked: "Checked _loadOrFetchForecast (769-811), _readDiskCache (935-957), _writeDiskCache (959-997), and RouteWeatherStrip (route_weather_strip.dart:60, 214, which instantiates a per-widget _cachedService rather than a shared provider)."
wrong_part: ""
reason: "RouteWeatherTimelineService performs synchronous file I/O (existsSync, readAsStringSync, createSync, writeAsStringSync with flush: true, renameSync) on the UI isolate on cache lookup/write, and never evicts expired entries or enforces _maxCacheEntries on _memoryCache (only on disk)."
verified_removable_lines: 0
```

```yaml
id: PLAN-12
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/multi_day_planner_screen.dart:213-234)"
proof_check: "git grep -n --untracked 'MultiDayStageSplitter\\.split' -- app/lib -> 2 matches (multi_day_planner_screen.dart:78 in initState, :216 in build)"
guards_checked: "Checked _SplitControlsHeader (multi_day_planner_screen.dart:402-418: Slider.onChanged invokes setState on every drag tick) and MultiDayStageSplitter.split (multi_day_stage_splitter.dart:437-684: cleans/densifies polyline, projects huts, runs O(N*W) water lookup, DP partitioning, and RidgeSunsetCalculator per stage)."
wrong_part: ""
reason: "MultiDayPlannerScreen.build() synchronously runs extractTrackPointsFromSegments and MultiDayStageSplitter.split (including densification, DP partitioning, and sunset computation) on every slider drag tick via onChanged -> setState, and wraps Scaffold in a ValueKey(tabCount)-keyed DefaultTabController."
verified_removable_lines: 0
```

```yaml
id: PLAN-13
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/route_planner_screen.dart:486-502, app/lib/components/route_planner/route_alerts_banner.dart:242-246)"
proof_check: "git grep -n --untracked -w 'analyzeSegments\\|maxDryStretchMeters' -- app/lib -> 4 matches (route_alerts_banner.dart:64, 243; route_planner_screen.dart:487; route_intelligence_analyzer.dart:54)"
guards_checked: "Checked RoutePlannerScreen.build() (486-502), _RouteAlertsBannerState.build() (264-270) and _collectAlerts() (193-261), where tapping the banner toggles _expanded via setState (line 292) and re-runs maxDryStretchMeters across all polyline edges and all waterPoints (O(E*W))."
wrong_part: ""
reason: "RoutePlannerScreen.build() recomputes analyzeSegments, _collectOrderedSpans, and classifyDualDifficulty on every widget rebuild (e.g. POI tap or UI state toggle), and RouteAlertsBanner.build() recomputes O(E*W) great-circle dry-stretch intervals on every rebuild including its own expand/collapse tap (worsened by unbounded _discoveredWaterById from PLAN-10)."
verified_removable_lines: 0
```

```yaml
id: PLAN-14
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/planner_poi_service.dart:147-169, 603-606)"
proof_check: "git grep -n --untracked -w 'deduplicatePlannerPois\\|_readCellCache' -- app/lib -> 4 matches (planner_poi_service.dart:147, 557, 606, 699)"
guards_checked: "Checked PlannerPoiService._kMaxGridCellsPerQuery (36 at line 315), _queryOverpassWithGridCache (568-668), _readCellCache (699-735), and deduplicatePlannerPois (147-176). Only bundled Salvamont/peaks are cached in memory (_bundledBuckets); Overpass cells have no in-memory cache and are read sequentially in a nested for-loop."
wrong_part: ""
reason: "PlannerPoiService._queryOverpassWithGridCache sequentially awaits _readCellCache across up to 36 disk JSON files per viewport query without an in-memory cell cache or Future.wait batching, and deduplicatePlannerPois runs an O(N^2) nested loop computing Haversine distance across same-category items."
verified_removable_lines: 0
```

```yaml
id: PLAN-15
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/route_planner_screen.dart:1311-1321)"
proof_check: "git grep -n --untracked 'fetchTrailView' -- app/lib/routes/route_planner_screen.dart -> 1 match (line 1317)"
guards_checked: "Checked _queryTrailViewForCurrentViewport (route_planner_screen.dart:1258-1345). After awaiting /search/trails, it sequentially awaits repo.fetchHighlights(trailId) and repo.fetchTrailView(trailId) inside a loop over trailIds.take(5) (up to 10 sequential awaits)."
wrong_part: ""
reason: "_queryTrailViewForCurrentViewport serializes up to 10 HTTP awaits (fetchHighlights followed by fetchTrailView for each of up to 5 trail IDs) sequentially inside a for-loop instead of dispatching them concurrently via Future.wait."
verified_removable_lines: 0
```

```yaml
id: PLAN-16
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/util/route/track_position_matcher.dart:353-357)"
proof_check: "git grep -n --untracked -w '_nearestInWindow' -- app/lib -> 3 matches (track_position_matcher.dart:320, 347, 348); git grep -n --untracked -w 'matchDetailed' -- app/lib -> called per GPS fix in nav_track_progress_controller.dart:847,1009 and nav_terrain_worker_isolate.dart:607"
guards_checked: "Checked TrackPositionMatcher (33-36: runs on the GPX's own raw undownsampled polyline), matchDetailed (193-282), _advanceCorridorAlong (293-344), _nearestInWindow (347-390), and _globalNearest (398-474, which uses _spatialBuckets). Unlike _globalNearest and RouteMapMatcher._candidatesInWindow, _nearestInWindow iterates i = 0 .. _shape.length - 2 linearly on every off-trail GPS fix (within 3000m)."
wrong_part: ""
reason: "TrackPositionMatcher._nearestInWindow linearly scans the entire undownsampled GPX polyline (0 .. _shape.length - 1) on every off-trail GPS fix via matchDetailed -> _advanceCorridorAlong. Re-graded from medium to high per §6 rubric ('O(n) per-GPS-fix work growing with track length on long hikes')."
verified_removable_lines: 0
```

```yaml
id: PLAN-17
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/provider/route_anchor_provider.dart:1541-1553)"
proof_check: "git grep -n --untracked -w '_cancelPendingSegmentFetches\\|_cancelSegmentFetchesForKey' -- app/lib -> 6 matches (994, 1014, 1294, 1343, 1804, 1824; none in deleteAnchor, reorderAnchors, deleteAllAnchors, or reverseRoute)"
guards_checked: "Checked deleteAnchor (1432-1485), reorderAnchors (1493-1533), deleteAllAnchors (1541-1553), reverseRoute (1564-1582), _cancelPendingSegmentFetches (994-1011), and _cancelSegmentFetchesForKey (1294-1302). Although late responses for dropped keys no-op when writing to state.segments, Dio requests are never cancelled and _generation/_elevationGeneration/_traceAttrGeneration/_valhallaTypedSpansKeys retain stale entries on the keepAlive provider."
wrong_part: ""
reason: "deleteAnchor, reorderAnchors, deleteAllAnchors, and reverseRoute do not cancel in-flight segment route/height/trace-attributes requests or clean up the 4 segment bookkeeping maps via _cancelSegmentFetchesForKey / _cancelPendingSegmentFetches(), leaking active HTTP requests and stale map entries in a keepAlive provider."
verified_removable_lines: 0
```

```yaml
id: PLAN-18
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/util/route/segment.dart:127-137, app/lib/util/route/multi_day_stage_splitter.dart:1086-1096)"
proof_check: "git grep -n --untracked '111320' -- app/lib/util/route app/lib/components/route_planner -> 7 matches (including all 4 cited sites: route_alerts_banner.dart:130, map_matcher.dart:493, multi_day_stage_splitter.dart:1086, segment.dart:128)"
guards_checked: "Inspected all 4 cited sites (segment.dart:127-150, multi_day_stage_splitter.dart:1080-1102, route_alerts_banner.dart:123-168, map_matcher.dart:493-525) and listed app/lib/util/geo/ (no shared point-to-segment projection helper exists)."
wrong_part: ""
reason: "Identical equirectangular point-to-segment projection math (metersPerDegree = 111320.0, cosMidLat, abX/abY, apX/apY, clamped t) is duplicated across 4 owned route files (matching the §6 threshold of 3+ duplicated places for medium severity)."
verified_removable_lines: 30
```
