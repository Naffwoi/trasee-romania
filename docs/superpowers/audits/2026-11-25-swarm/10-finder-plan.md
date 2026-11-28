# Wave L Audit — F-PLAN (Route Planner, Multi-Day, Trip Assistant, Route Utilities)

Scope audited:
- `app/lib/routes/route_planner_screen.dart` (1860 lines)
- `app/lib/routes/multi_day_planner_screen.dart` (981 lines)
- `app/lib/routes/trip_assistant_screen.dart` (536 lines)
- `app/lib/components/route_planner/**` (8 files)
- `app/lib/util/route/**` (15 files)
- `app/lib/provider/route_anchor_provider.dart` (1837 lines)
- `app/lib/services/planner_poi_service.dart` (772 lines)
- `app/lib/services/route_weather_timeline_service.dart` (998 lines)

Total findings: 35 (`high`: 3, `medium`: 18, `low`: 12, `info`: 2).

---

```yaml
id: PLAN-01
lens: L4
title: "FitnessPaceLevel is double-applied to Valhalla-routed segments and desyncs duration readouts across planner tabs"
where:
  - "app/lib/components/route_planner/settings_tab.dart:140-186"
  - "app/lib/provider/route_anchor_provider.dart:111-165"
  - "app/lib/util/route/route_intelligence_analyzer.dart:75-85"
  - "app/lib/util/route/route_intelligence_analyzer.dart:237-254"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'costingOptionsFor' -- app/lib"
    out: |
      app/lib/components/route_planner/settings_tab.dart:146:          costingOptionsFor(
      app/lib/components/route_planner/settings_tab.dart:162:          costingOptionsFor(
      app/lib/components/route_planner/settings_tab.dart:178:          costingOptionsFor(
      app/lib/components/route_planner/settings_tab.dart:234:                      costingOptionsFor(
checked: "Read settings_tab.dart, route_travel_bucket.dart, route_anchor_provider.dart, route_intelligence_analyzer.dart, route_planner_screen.dart"
cost: "After switching bucket or toggling SAC/steep in SettingsTab, costingOptionsFor scales walking_speed/cycling_speed by paceLevel.speedMultiplier so Valhalla returns an already-scaled segment.durationSeconds; RouteIntelligenceAnalyzer then multiplies by paceLevel.durationMultiplier a second time (e.g., 1.28 * 1.28 = 1.64x for relaxed), while RouteAnchorsState.estimatedDurationSeconds and cumulativeStatsByAnchorId do not, causing RouteIntelligenceBar, RouteAnchorListTab, and ElevationTab to show conflicting durations."
fix: "Keep Valhalla costing_options at baseline (moderate) speed so segment.durationSeconds is always unscaled, and apply paceLevel.durationMultiplier in one place (both RouteIntelligenceAnalyzer and RouteAnchorsState.estimatedDurationSeconds / cumulativeStatsByAnchorId)."
effort: M
severity: high
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-02
lens: L4
title: "SettingsTab calls switchProfile on SAC/steep toggles, wiping undo/redo history and overwriting off-grid and edit-mode segments"
where:
  - "app/lib/components/route_planner/settings_tab.dart:156-186"
  - "app/lib/provider/route_anchor_provider.dart:674-689"
  - "app/lib/routes/route_planner_screen.dart:399-425"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'updateRoutingConstraints\\|switchProfile' -- app/lib"
    out: |
      app/lib/components/route_planner/settings_tab.dart:144:        notifier.switchProfile(
      app/lib/components/route_planner/settings_tab.dart:160:        notifier.switchProfile(
      app/lib/components/route_planner/settings_tab.dart:176:        notifier.switchProfile(
      app/lib/components/route_planner/settings_tab.dart:232:                  : () => notifier.switchProfile(
      app/lib/provider/route_anchor_provider.dart:674:  void switchProfile(String profile, Map<String, dynamic> opts) {
      app/lib/provider/route_anchor_provider.dart:937:  Future<void> updateRoutingConstraints({
      app/lib/routes/route_planner_screen.dart:253:            .updateRoutingConstraints(
      app/lib/routes/route_planner_screen.dart:404:          .updateRoutingConstraints(
      app/lib/routes/route_planner_screen.dart:418:          .updateRoutingConstraints(
checked: "Read settings_tab.dart, route_anchor_provider.dart, route_planner_screen.dart, fitness_pace_test.dart"
cost: "Changing maxSacGrade or avoidSteepHills in SettingsTab invokes switchProfile before RoutePlannerScreen's ref.listen(maxSacGradeProvider/avoidSteepHillsProvider) runs updateRoutingConstraints. This permanently clears undoStack/redoStack, re-routes SegmentState.offGrid legs via Valhalla (losing user off-grid choices), and in edit mode re-routes unedited GPX segments onto roads."
fix: "Call notifier.updateRoutingConstraints(maxSacGrade: ..., avoidSteepHills: ..., reResolveExisting: ...) from SettingsTab (or remove the duplicate switchProfile calls and update fitness_pace_test.dart to mount the listener or call updateRoutingConstraints directly)."
effort: S
severity: high
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-03
lens: L4
title: "Multi-day planner never receives huts, shelters, water points, or DEM grid in production"
where:
  - "app/lib/components/route_planner/route_anchor_list_tab.dart:329-339"
  - "app/lib/routes/multi_day_planner_screen.dart:197-228"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'hutsAndShelters' -- app/lib app/test"
    out: |
      app/lib/routes/multi_day_planner_screen.dart:32:    this.hutsAndShelters = const [],
      app/lib/routes/multi_day_planner_screen.dart:40:  final List<StagePoiAnchor> hutsAndShelters;
      app/lib/routes/multi_day_planner_screen.dart:88:        hutsAndShelters: seed.hutsAndShelters,
      app/lib/routes/multi_day_planner_screen.dart:202:      huts = seed.hutsAndShelters;
      app/lib/routes/multi_day_planner_screen.dart:226:      hutsAndShelters: huts,
      app/lib/util/route/multi_day_stage_splitter.dart:441:    List<StagePoiAnchor> hutsAndShelters = const [],
checked: "Read route_anchor_list_tab.dart, multi_day_planner_screen.dart, multi_day_stage_splitter.dart, planner_poi_service.dart"
cost: "The Snap-to-huts switch in MultiDayPlannerScreen defaults to ON, but RouteAnchorListTab leaves hutsAndShelters and waterPoints empty on MultiDayItinerarySeed and MultiDayPlannerScreen never queries PlannerPoiService for the route bbox or passes terrainDemGrid. Real users never get hut-snapping, water-source stage bonuses, or DEM ridge-sunset checks."
fix: "Have MultiDayPlannerScreen query PlannerPoiService for the route's bounding box on init when seed POIs are empty (converting hutRefuge/water items to StagePoiAnchor) and pass tileProxyServerProvider?.terrainDemGrid into RidgeSunsetCalculator."
effort: M
severity: high
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-04
lens: L4
title: "Inserting an anchor on a routed segment discards Valhalla trace-attributes spans and segment duration"
where:
  - "app/lib/util/route/segment.dart:84-122"
  - "app/lib/provider/route_anchor_provider.dart:1238-1292"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w '_resolveTraceAttributes' -- app/lib"
    out: |
      app/lib/provider/route_anchor_provider.dart:372:      _resolveTraceAttributes(key, points).ignore();
      app/lib/provider/route_anchor_provider.dart:476:  Future<void> _resolveTraceAttributes(
      app/lib/provider/route_anchor_provider.dart:1121:        _resolveTraceAttributes(key, segment.polyline).ignore();
checked: "Read segment.dart and route_anchor_provider.dart"
cost: "Tapping an existing SegmentState.routed line to insert an anchor splits the polyline without cancelling in-flight fetches for key, clears durationSeconds and typedSpans, and never calls _resolveTraceAttributes on the two new routed halves — silently replacing OSM surface/waytype/SAC metadata with DEM geometry guesses and falling back to flat-speed ETA."
fix: "Call _cancelSegmentFetchesForKey(key) in insertAnchorOnSegment, call _resolveTraceAttributes for both halves when targetSegment.state == SegmentState.routed, and apportion targetSegment.durationSeconds by polyline length ratio."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-05
lens: L4
title: "TripAssistantScreen omits user fitnessPaceProvider and terrainDemGrid from TripAssistantScorer.evaluate"
where:
  - "app/lib/routes/trip_assistant_screen.dart:54-62"
  - "app/lib/routes/trip_assistant_screen.dart:102-108"
  - "app/lib/util/route/trip_assistant_scorer.dart:145-163"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'fitnessPaceProvider\\|terrainDemGrid' -- app/lib/routes/trip_assistant_screen.dart"
    out: "(0 matches)"
checked: "Read trip_assistant_screen.dart and trip_assistant_scorer.dart"
cost: "Trip Assistant always evaluates durations and sunset safety at moderate pace (ignoring the user's saved FitnessPaceLevel) and allocates a fresh empty DemTileGrid() on every rebuild instead of passing tileProxyServerProvider?.terrainDemGrid, degrading ridge-sunset warnings to astro sunset."
fix: "Watch fitnessPaceProvider in TripAssistantScreen, pass paceLevel into TripAssistantQuery / evaluate, pass ref.read(tileProxyServerProvider)?.terrainDemGrid as dem, and trigger evaluation in an event handler rather than recomputing inside build()."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-06
lens: L3
title: "God file route_planner_screen.dart (1860 lines) mixes MapLibre orchestration, POI/TrailView overlays, off-grid modals, and analytics"
where:
  - "app/lib/routes/route_planner_screen.dart:105-1860"
quote: |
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
proof:
  - cmd: "wc -l app/lib/routes/route_planner_screen.dart"
    out: "    1860 app/lib/routes/route_planner_screen.dart"
checked: "Read all 1860 lines of app/lib/routes/route_planner_screen.dart"
cost: "Six independent concerns share one mutable State class and trigger full-screen rebuilds (including analytics recomputation) on any sub-feature state change."
fix: |
  Split along 4 concrete seams:
  1. app/lib/components/route_planner/planner_poi_controller.dart — lines 140-153, 937-1194 (_selectedPoiCategories, _allViewportPois, _visiblePois, _selectedPoi, _discoveredWaterById, _syncPoiLayer, _queryPoisForCurrentViewport, _includePoiOnRoute).
  2. app/lib/components/route_planner/planner_trail_view_controller.dart — lines 155-160, 1196-1398 (_trailViewLayer, _showTrailView, _queryTrailViewForCurrentViewport, _openPlannerTrailViewHit, _buildTrailViewToggle).
  3. app/lib/components/route_planner/planner_off_grid_coordinator.dart — lines 124-136, 301-385, 440-480 (_retryAttempted, _blockedNotified, _offGridSheetOpen, _openOffGridSheetForSegment).
  4. app/lib/components/route_planner/route_intelligence_bar.dart — lines 270-299, 1400-1461, 1650-1860 (_collectOrderedSpans, _openWeatherSheet, _RouteIntelligenceBar).
  Keep map host, edit-mode lifecycle, search/undo/redo/finish actions in route_planner_screen.dart (~650 lines).
effort: L
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-07
lens: L3
title: "God file route_anchor_provider.dart (1837 lines) bundles state/stats models, 4 async request pipelines, nearest-trail snapping, and anchor graph mutations"
where:
  - "app/lib/provider/route_anchor_provider.dart:19-1837"
quote: |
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
proof:
  - cmd: "wc -l app/lib/provider/route_anchor_provider.dart"
    out: "    1837 app/lib/provider/route_anchor_provider.dart"
checked: "Read all 1837 lines of app/lib/provider/route_anchor_provider.dart"
cost: "Four distinct Dio CancelToken/generation state machines live alongside 12 graph-mutation methods in one 1837-line class, making cancellation and elevation/trace-attr invariants easy to miss on new mutations (see PLAN-04, PLAN-17)."
fix: |
  Split along 4 concrete seams:
  1. app/lib/provider/route_anchors_state.dart — lines 19-180 (kLoopClosedThresholdMeters, isRouteLoopClosable, RouteAnchorsState, AnchorRouteStats).
  2. app/lib/services/route_segment_resolver.dart — lines 196-216, 231-645, 994-1023, 1294-1302 (unified CancelToken+generation helper for route/height/trace-attributes/reverse-geocode and _inferSpansForSegment).
  3. app/lib/services/route_snap_helper.dart — lines 780-932 (routeSegmentToNearestTrail, _snapViaTraceAttributes, _findNearestRoutedPolylinePoint).
  4. Keep anchor-graph mutations, constraint updates, and undo/redo in app/lib/provider/route_anchor_provider.dart (~600 lines) delegating network resolution to RouteSegmentResolver.
effort: L
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-08
lens: L5
title: "App-wide outdoor preference providers live inside UI widget file settings_tab.dart"
where:
  - "app/lib/components/route_planner/settings_tab.dart:15-90"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'fitnessPaceProvider' -- app/lib"
    out: |
      app/lib/components/map/drop_pin_nearby_trails_sheet.dart:8:    show fitnessPaceProvider;
      app/lib/components/route_planner/route_anchor_list_tab.dart:8:    show fitnessPaceProvider;
      app/lib/components/route_planner/settings_tab.dart:78:final fitnessPaceProvider =
      app/lib/components/trail/page/trail_stats_row.dart:8:    show fitnessPaceProvider;
      app/lib/components/trail/page/trail_time_card.dart:7:    show fitnessPaceProvider;
      app/lib/components/trail/route_weather_strip.dart:9:    show fitnessPaceProvider;
      app/lib/components/trail/trail_panel.dart:10:    show fitnessPaceProvider;
      app/lib/routes/multi_day_planner_screen.dart:13:    show fitnessPaceProvider;
checked: "Read settings_tab.dart and checked imports across app/lib"
cost: "Six non-planner trail/map/weather components import components/route_planner/settings_tab.dart (which transitively pulls route_anchor_provider.dart and category/subcategory providers) solely to read fitnessPaceProvider."
fix: "Move SmartOutdoorPrefsNotifier, smartOutdoorPrefsProvider, fitnessPaceProvider, maxSacGradeProvider, and avoidSteepHillsProvider to app/lib/provider/smart_outdoor_prefs_provider.dart and re-export or update imports."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-09
lens: L4
title: "RouteAnchorsState.estimatedDurationSeconds sums raw segments instead of walking orderedSegments"
where:
  - "app/lib/provider/route_anchor_provider.dart:92-123"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'estimatedDurationSeconds' -- app/lib"
    out: |
      app/lib/components/route_planner/elevation_tab.dart:29:      seconds: ref.watch(routeAnchorsProvider).estimatedDurationSeconds.round(),
      app/lib/provider/route_anchor_provider.dart:111:  double get estimatedDurationSeconds {
      app/lib/util/route/planner_handoff.dart:675:    durationSeconds: anchorsState.estimatedDurationSeconds,
checked: "Read route_anchor_provider.dart, elevation_tab.dart, planner_handoff.dart"
cost: "While orderedSegments and cumulativeStatsByAnchorId explicitly guard against detached/orphaned segments by walking anchors.first -> beforeAnchorId -> afterAnchorId, estimatedDurationSeconds iterates raw segments, so any orphaned segment leaks into ElevationTab and finishPlanning's draft trail duration."
fix: "Iterate orderedSegments instead of segments in RouteAnchorsState.estimatedDurationSeconds."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-10
lens: L4
title: "Planner POI query drops offline Salvamont/peaks below zoom 11.5, ignores category filter, and leaks _discoveredWaterById"
where:
  - "app/lib/routes/route_planner_screen.dart:153-154"
  - "app/lib/routes/route_planner_screen.dart:937-963"
  - "app/lib/routes/route_planner_screen.dart:988-1012"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w '_discoveredWaterById' -- app/lib"
    out: |
      app/lib/routes/route_planner_screen.dart:153:  final Map<String, ({double lat, double lon})> _discoveredWaterById = {};
      app/lib/routes/route_planner_screen.dart:629:                        waterPoints: _discoveredWaterById.values.toList(
      app/lib/routes/route_planner_screen.dart:1008:          !_discoveredWaterById.containsKey(poi.id)) {
      app/lib/routes/route_planner_screen.dart:1009:        _discoveredWaterById[poi.id] = (lat: poi.lat, lon: poi.lon);
checked: "Read route_planner_screen.dart and planner_poi_service.dart"
cost: "Offline Salvamont bases and Romanian peaks in PlannerPoiService never show below zoom 11.5 even though queryViewport explicitly supports them offline; filtering to Salvamont at zoom >= 11.5 still triggers Overpass queries because categories is not forwarded; and _discoveredWaterById grows unboundedly across pans (and stays empty until zoom >= 11.5, causing false 'no water' alerts on long routes planned at zoom 10-11)."
fix: "Let queryViewport handle zoom < kMinOverpassZoom (offline bundled POIs only), pass _selectedPoiCategories when non-empty (or query water separately for RouteAlertsBanner along route bounds), and cap/prune _discoveredWaterById or query cached water cells for route bounds."
effort: M
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-11
lens: L2
title: "RouteWeatherTimelineService has an unbounded _memoryCache and performs synchronous file I/O on the UI isolate"
where:
  - "app/lib/services/route_weather_timeline_service.dart:291"
  - "app/lib/services/route_weather_timeline_service.dart:778-807"
  - "app/lib/services/route_weather_timeline_service.dart:935-997"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w '_memoryCache' -- app/lib/services/route_weather_timeline_service.dart"
    out: |
      app/lib/services/route_weather_timeline_service.dart:291:  final Map<String, _CachedForecastEntry> _memoryCache = {};
      app/lib/services/route_weather_timeline_service.dart:778:    final memHit = _memoryCache[key];
      app/lib/services/route_weather_timeline_service.dart:786:      _memoryCache[key] = diskHit;
      app/lib/services/route_weather_timeline_service.dart:805:      _memoryCache[key] = parsed;
checked: "Read all 998 lines of route_weather_timeline_service.dart"
cost: "_writeDiskCache caps disk persistence at 32 entries, but _memoryCache never evicts expired or excess entries; meanwhile _readDiskCache and _writeDiskCache call Sync filesystem APIs (including flush: true) on the UI isolate on every cache miss/read."
fix: "Evict expired entries and enforce _maxCacheEntries on _memoryCache (matching _writeDiskCache), switch to async await file.exists() / readAsString() / writeAsString() / rename(), and share a Riverpod provider instance across RouteWeatherStrip."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-12
lens: L2
title: "MultiDayPlannerScreen.build() synchronously runs track extraction, DP splitting, and sunset calculation on every slider tick"
where:
  - "app/lib/routes/multi_day_planner_screen.dart:213-235"
quote: |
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
proof:
  - cmd: "git grep -n --untracked 'MultiDayStageSplitter\\.split' -- app/lib"
    out: |
      app/lib/routes/multi_day_planner_screen.dart:78:      final autoPlan = MultiDayStageSplitter.split(
      app/lib/routes/multi_day_planner_screen.dart:216:    final itinerary = MultiDayStageSplitter.split(
checked: "Read multi_day_planner_screen.dart and multi_day_stage_splitter.dart"
cost: "Every slider drag pixel triggers setState and re-runs extractTrackPointsFromSegments + 500m densification + O(k * m^2) DP + per-stage computeLocalRidgeSunset synchronously on the UI thread, and changing stage count recreates the entire Scaffold via DefaultTabController(key: ValueKey(tabCount))."
fix: "Cache extracted trackPoints in state (recomputing only when segments change), recompute MultiDayStageSplitter.split on parameter change (or onChangeEnd for the slider), and keep Scaffold outside the TabController."
effort: M
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-13
lens: L2
title: "RoutePlannerScreen.build() and RouteAlertsBanner.build() recompute route analytics and O(E*W) dry-stretch checks on every UI tap"
where:
  - "app/lib/routes/route_planner_screen.dart:486-502"
  - "app/lib/components/route_planner/route_alerts_banner.dart:64-121"
  - "app/lib/components/route_planner/route_alerts_banner.dart:242-246"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'analyzeSegments\\|maxDryStretchMeters' -- app/lib"
    out: |
      app/lib/components/route_planner/route_alerts_banner.dart:64:  static double maxDryStretchMeters(
      app/lib/components/route_planner/route_alerts_banner.dart:243:      final maxDryM = RouteAlertsBanner.maxDryStretchMeters(
      app/lib/routes/route_planner_screen.dart:487:        ? RouteIntelligenceAnalyzer.analyzeSegments(
      app/lib/util/route/route_intelligence_analyzer.dart:54:  static RouteIntelligenceReport analyzeSegments(
checked: "Read route_planner_screen.dart, route_alerts_banner.dart, route_intelligence_analyzer.dart"
cost: "Tapping a POI, selecting an anchor, toggling Trail View, or tapping RouteAlertsBanner to expand/collapse re-runs full polyline analysis, span collection, difficulty classification, and O(polyline_edges * waterPoints) great-circle projection on the UI thread."
fix: "Memoize intelligenceReport/orderedSpans/dualDifficulty via derived Riverpod providers keyed on (segments, travelProfile, fitnessPace), and cache maxDryM in _RouteAlertsBannerState.didUpdateWidget instead of computing in build()."
effort: M
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-14
lens: L2
title: "PlannerPoiService uses O(N^2) POI deduplication and reads up to 36 disk cache files sequentially per camera pan"
where:
  - "app/lib/services/planner_poi_service.dart:147-176"
  - "app/lib/services/planner_poi_service.dart:603-616"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'deduplicatePlannerPois\\|_readCellCache' -- app/lib"
    out: |
      app/lib/services/planner_poi_service.dart:147:List<PlannerPoiItem> deduplicatePlannerPois(
      app/lib/services/planner_poi_service.dart:557:    final deduped = deduplicatePlannerPois(combined);
      app/lib/services/planner_poi_service.dart:606:        final cached = await _readCellCache(cell, now);
      app/lib/services/planner_poi_service.dart:699:  Future<({List<PlannerPoiItem> items, bool isFresh})?> _readCellCache(
checked: "Read all 772 lines of planner_poi_service.dart"
cost: "Every camera pan at zoom >= 11.5 serially opens and JSON-decodes up to 36 cell files (no in-memory LRU cache) and runs an O(N^2) pairwise haversine scan over all bundled + Overpass POIs in the viewport."
fix: "Add a bounded in-memory LRU map of decoded Overpass cells, batch missing cell reads with Future.wait, and bucket deduplicatePlannerPois by ~40m spatial grid cells before distance checks."
effort: M
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-15
lens: L2
title: "_queryTrailViewForCurrentViewport fires up to 10 sequential HTTP awaits inside a loop"
where:
  - "app/lib/routes/route_planner_screen.dart:1311-1321"
quote: |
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
proof:
  - cmd: "git grep -n --untracked 'fetchTrailView' -- app/lib/routes/route_planner_screen.dart"
    out: "app/lib/routes/route_planner_screen.dart:1317:        final tvPhotos = await repo.fetchTrailView(trailId);"
checked: "Read route_planner_screen.dart lines 1258-1345"
cost: "Every map pan with Trail View active waits through up to 10 serial network round-trips before updating the map layer, increasing latency and stale-query churn."
fix: "Dispatch fetchHighlights and fetchTrailView across trailIds.take(5) concurrently via Future.wait."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-16
lens: L2
title: "TrackPositionMatcher._nearestInWindow scans the entire track polyline linearly during off-trail movement"
where:
  - "app/lib/util/route/track_position_matcher.dart:347-390"
quote: |
  // track_position_matcher.dart:353-357
  for (var i = 0; i < _shape.length - 1; i++) {
    final segStart = _cumulative[i];
    final segEnd = _cumulative[i + 1];
    if (segEnd < minAlong || segStart > maxAlong) continue;
proof:
  - cmd: "git grep -n --untracked -w '_nearestInWindow' -- app/lib"
    out: |
      app/lib/util/route/track_position_matcher.dart:320:    final forwardCand = _nearestInWindow(pos, windowMin, windowMax);
      app/lib/util/route/track_position_matcher.dart:347:  ({double alongTrackMeters, int segmentIndex, Geographic point})?
      app/lib/util/route/track_position_matcher.dart:348:  _nearestInWindow(Geographic pos, double minAlong, double maxAlong) {
checked: "Read track_position_matcher.dart and map_matcher.dart"
cost: "On every GPS fix while off-trail (crossTrackMeters > entryThreshold), _advanceCorridorAlong calls _nearestInWindow which scans all 0.._shape.length-2 segments on every fix instead of binary-searching _cumulative."
fix: "Binary-search _cumulative for minAlong to pick the start index and break once _cumulative[i] > maxAlong (matching RouteMapMatcher._candidatesInWindow)."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-17
lens: L4
title: "RouteAnchors leaks in-flight segment requests and bookkeeping map entries on delete, reorder, reverse, and clear"
where:
  - "app/lib/provider/route_anchor_provider.dart:1432-1582"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w '_cancelPendingSegmentFetches\\|_cancelSegmentFetchesForKey' -- app/lib"
    out: |
      app/lib/provider/route_anchor_provider.dart:994:  void _cancelPendingSegmentFetches() {
      app/lib/provider/route_anchor_provider.dart:1014:    _cancelPendingSegmentFetches();
      app/lib/provider/route_anchor_provider.dart:1294:  void _cancelSegmentFetchesForKey(String key) {
      app/lib/provider/route_anchor_provider.dart:1343:      _cancelSegmentFetchesForKey(oldKey);
      app/lib/provider/route_anchor_provider.dart:1804:    _cancelPendingSegmentFetches();
      app/lib/provider/route_anchor_provider.dart:1824:    _cancelPendingSegmentFetches();
checked: "Read route_anchor_provider.dart lines 994-1837"
cost: "deleteAnchor, reorderAnchors, deleteAllAnchors, and reverseRoute never cancel pending /valhalla/route, /height, or /trace-attributes requests for removed segment keys or prune _inFlight/_generation/_elevationInFlight/_traceAttrInFlight/_valhallaTypedSpansKeys, wasting network requests and retaining entries in the keepAlive provider for the app's lifetime."
fix: "Call _cancelSegmentFetchesForKey for dropped segment keys in deleteAnchor and reorderAnchors, and call _cancelPendingSegmentFetches() in deleteAllAnchors and reverseRoute."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-18
lens: L3
title: "Equirectangular point-to-segment projection duplicated across 4 owned route files"
where:
  - "app/lib/util/route/segment.dart:127-150"
  - "app/lib/util/route/multi_day_stage_splitter.dart:1080-1102"
  - "app/lib/components/route_planner/route_alerts_banner.dart:123-168"
  - "app/lib/util/route/map_matcher.dart:500-525"
quote: |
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
proof:
  - cmd: "git grep -n --untracked '111320' -- app/lib/util/route app/lib/components/route_planner"
    out: |
      app/lib/components/route_planner/route_alerts_banner.dart:130:    const metersPerDegree = 111320.0;
      app/lib/util/route/map_matcher.dart:493:    const metersPerDegree = 111320.0;
      app/lib/util/route/multi_day_stage_splitter.dart:1086:    const metersPerDegree = 111320.0;
      app/lib/util/route/segment.dart:128:  const metersPerDegree = 111320.0;
      app/lib/util/route/track_position_matcher.dart:62:  static const double _kMetersPerDegree = 111320.0;
      app/lib/util/route/trail_auto_matcher.dart:55:    const metersPerDegLat = 111320.0;
      app/lib/util/route/trail_completion_verifier.dart:111:    const metersPerDegLat = 111320.0;
checked: "Read segment.dart, multi_day_stage_splitter.dart, route_alerts_banner.dart, map_matcher.dart"
cost: "Four copies of the same planar projection math, with subtle differences in cosMidLat clamping (some clamp at 0.05, others don't clamp)."
fix: "Extract a shared projectPointOntoSegment helper returning ({double lat, double lon, double t, double crossTrackM}) in util/geo/ and call it from all four sites."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-19
lens: L3
title: "Four divergent ETA formulas across route intelligence, multi-day splitter, trip assistant, and valhalla fallback"
where:
  - "app/lib/util/route/route_intelligence_analyzer.dart:241-250"
  - "app/lib/util/route/multi_day_stage_splitter.dart:726-739"
  - "app/lib/util/route/trip_assistant_scorer.dart:506-538"
  - "app/lib/util/route/valhalla.dart:22-45"
quote: |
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
proof:
  - cmd: "git grep -n --untracked '600\\.0\\|1800\\.0' -- app/lib/util/route"
    out: |
      app/lib/util/route/multi_day_stage_splitter.dart:735:    final vertClimbSec = (elevationGainM / 600.0) * 3600.0;
      app/lib/util/route/multi_day_stage_splitter.dart:736:    final vertDescentSec = (elevationLossM / 1800.0) * 3600.0;
      app/lib/util/route/route_intelligence_analyzer.dart:247:          : (gainM / 600.0) * 3600.0;
      app/lib/util/route/route_intelligence_analyzer.dart:248:      final vertDescentSec = isCycling ? 0.0 : (lossM / 1800.0) * 3600.0;
      app/lib/util/route/trip_assistant_scorer.dart:526:          ? (trail.elevationGain / 600.0) * 3600.0
      app/lib/util/route/trip_assistant_scorer.dart:533:          ? (trail.elevationGain / 600.0) * 3600.0
checked: "Read route_intelligence_analyzer.dart, multi_day_stage_splitter.dart, trip_assistant_scorer.dart, valhalla.dart"
cost: "RouteIntelligenceAnalyzer and MultiDayStageSplitter duplicate the same Naismith/Munter formula verbatim, while TripAssistantScorer uses two different flat speeds (5.1 km/h with polyline vs 4.8 km/h without) and omits descent, and off-grid/straight fallback in RouteAnchorsState uses flat 5.1 km/h with zero climb penalty."
fix: "Extract a shared mountainMovingDurationSeconds helper (with optional cycling flag, elevation gain/loss, and FitnessPaceLevel) in util/route/ or eta_calculator.dart and reuse it across all three analyzers."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-20
lens: L3
title: "Romanian diacritic stripping duplicated in trip_assistant_scorer.dart and multi_day_planner_screen.dart"
where:
  - "app/lib/util/route/trip_assistant_scorer.dart:671-681"
  - "app/lib/routes/multi_day_planner_screen.dart:113-127"
quote: |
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
proof:
  - cmd: "git grep -n --untracked \"replaceAll('ă'\" -- app/lib"
    out: |
      app/lib/routes/multi_day_planner_screen.dart:116:        .replaceAll('ă', 'a')
      app/lib/routes/settings_offline_regions_screen.dart:1320:      .replaceAll('ă', 'a')
      app/lib/services/massif_offline_pack_service.dart:71:      .replaceAll('ă', 'a')
      app/lib/util/emergency/rescue_coordinates.dart:79:      .replaceAll('ă', 'a')
      app/lib/util/gpx/watch_gpx_exporter.dart:36:        .replaceAll('ă', 'a')
      app/lib/util/route/trip_assistant_scorer.dart:674:        .replaceAll('ă', 'a')
checked: "Read trip_assistant_scorer.dart and multi_day_planner_screen.dart"
cost: "Six independent copies of Romanian diacritic normalization across app/lib, two of which are inside owned route files."
fix: "Consolidate into one shared foldRomanianDiacritics helper (e.g., in util/format.dart) and call it from TripAssistantScorer and MultiDayPlannerScreen."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-21
lens: L4
title: "showTravelProfileSheet shows hardcoded English bucket labels and descriptions instead of localized strings"
where:
  - "app/lib/components/route_planner/travel_profile_sheet.dart:40-53"
  - "app/lib/components/route_planner/settings_tab.dart:383-395"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'localizedLabel\\|localizedDescription' -- app/lib"
    out: |
      app/lib/components/route_planner/settings_tab.dart:384:                      bucket.localizedLabel(l10n),
      app/lib/components/route_planner/settings_tab.dart:391:                      bucket.localizedDescription(l10n),
      app/lib/models/route_travel_bucket.dart:75:  String localizedLabel(AppLocalizations l10n) {
      app/lib/models/route_travel_bucket.dart:92:  String localizedDescription(AppLocalizations l10n) {
checked: "Read travel_profile_sheet.dart, settings_tab.dart, route_travel_bucket.dart"
cost: "Romanian users see English-only travel profile cards when starting a route/recording from the map or trail picker, even though localizedLabel/localizedDescription already exist and are used in SettingsTab."
fix: "Resolve AppLocalizations.of(context) inside showTravelProfileSheet (with fallback to bucket.label/description if null in headless tests) and pass bucket.localizedLabel(l10n) and bucket.localizedDescription(l10n)."
effort: S
severity: medium
confidence: verified
uncommitted: no
```

```yaml
id: PLAN-22
lens: L1
title: "MultiDayPlanStore is write-only in production: loadAll (external) and delete have zero app/lib callers"
where:
  - "app/lib/util/route/multi_day_plan_store.dart:21-73"
  - "app/lib/routes/multi_day_planner_screen.dart:136"
quote: |
  // multi_day_plan_store.dart:21-24 & 63-66
  Future<List<MultiDayItinerary>> loadAll() async {
    try {
      final dir = await _directory();
  ...
  Future<void> delete(String id) {
    final next = _writeChain.then((_) async {
      final existing = await loadAll();
proof:
  - cmd: "git grep -n --untracked -w 'MultiDayPlanStore\\|multiDayPlanStoreProvider' -- app/lib app/test"
    out: |
      app/lib/routes/multi_day_planner_screen.dart:136:      await ref.read(multiDayPlanStoreProvider).save(itinerary);
      app/lib/util/route/multi_day_plan_store.dart:11:class MultiDayPlanStore {
      app/lib/util/route/multi_day_plan_store.dart:89:final multiDayPlanStoreProvider = Provider<MultiDayPlanStore>(
      app/test/util/route/multi_day_stage_splitter_test.dart:450:  group('MultiDayPlanStore atomic persistence', () {
checked: "Read multi_day_plan_store.dart and multi_day_planner_screen.dart"
cost: "Every export appends a full MultiDayItinerary (including all stage points) to multi_day_plans.json, but no screen in app/lib ever loads, displays, or deletes saved plans — creating unbounded write-only disk growth."
fix: "Either surface saved plans with delete/open actions in MultiDayPlannerScreen or Me/Library, or remove MultiDayPlanStore if GPX file export was the intended output."
effort: M
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-23
lens: L1
title: "PlannerPoiOverlay composite widget is test-only"
where:
  - "app/lib/components/route_planner/planner_poi_overlay.dart:10-55"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'PlannerPoiOverlay' -- app"
    out: |
      app/lib/components/route_planner/planner_poi_overlay.dart:10:class PlannerPoiOverlay extends StatelessWidget {
      app/lib/components/route_planner/planner_poi_overlay.dart:11:  const PlannerPoiOverlay({
      app/test/services/planner_poi_service_test.dart:703:  group('PlannerPoiOverlay & PlannerPoiMiniCard widgets', () {
      app/test/services/planner_poi_service_test.dart:717:          PlannerPoiOverlay(
      app/test/services/planner_poi_service_test.dart:739:          PlannerPoiOverlay(
      app/test/services/planner_poi_service_test.dart:767:          PlannerPoiOverlay(
checked: "Read planner_poi_overlay.dart and route_planner_screen.dart"
cost: "test-only wrapper class: RoutePlannerScreen mounts PlannerPoiFilterBar (top) and PlannerPoiMiniCard (bottom) separately, so PlannerPoiOverlay has zero production callers; the test in planner_poi_service_test.dart remains valuable if rewritten against PlannerPoiFilterBar + PlannerPoiMiniCard directly."
fix: "Delete PlannerPoiOverlay and test PlannerPoiFilterBar and PlannerPoiMiniCard directly in planner_poi_service_test.dart."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-24
lens: L1
title: "TripAssistantQuery.userLat and userLon are dead (unread) fields"
where:
  - "app/lib/util/route/trip_assistant_scorer.dart:26-27"
  - "app/lib/util/route/trip_assistant_scorer.dart:40-41"
quote: |
  // trip_assistant_scorer.dart:26-28 & 40-42
      this.userLat,
      this.userLon,
      this.paceLevel,
    });
  ...
    final double? userLat;
    final double? userLon;
    final FitnessPaceLevel? paceLevel;
proof:
  - cmd: "git grep -n --untracked -w 'userLat\\|userLon' -- app/lib/util/route/trip_assistant_scorer.dart app/lib/routes/trip_assistant_screen.dart app/test/util/route/trip_assistant_scorer_test.dart app/test/util/route/fitness_pace_test.dart"
    out: |
      app/lib/util/route/trip_assistant_scorer.dart:26:    this.userLat,
      app/lib/util/route/trip_assistant_scorer.dart:27:    this.userLon,
      app/lib/util/route/trip_assistant_scorer.dart:40:  final double? userLat;
      app/lib/util/route/trip_assistant_scorer.dart:41:  final double? userLon;
checked: "Read trip_assistant_scorer.dart and trip_assistant_screen.dart"
cost: "dead API parameters on TripAssistantQuery that imply proximity-based scoring/tie-breaking that is never implemented."
fix: "Remove userLat/userLon from TripAssistantQuery or implement proximity preference scoring when provided."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-25
lens: L1
title: "snapShapeToRoads wrapper in planner_handoff.dart is test-only"
where:
  - "app/lib/util/route/planner_handoff.dart:239-252"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'snapShapeToRoads' -- app"
    out: |
      app/lib/util/route/planner_handoff.dart:239:Future<List<Map<String, double>>> snapShapeToRoads(
      app/lib/util/route/planner_handoff.dart:254:/// [snapShapeToRoads]'s underlying implementation, additionally reporting
      app/lib/util/route/planner_handoff.dart:307:/// [snapShapeToRoads]'s silent-fallback precedent.
      app/test/util/route/planner_handoff_test.dart:1540:  group('snapShapeToRoads fallback', () {
      app/test/util/route/planner_handoff_test.dart:1631:        () => snapShapeToRoads(ref, hint, 'pedestrian'),
checked: "Read planner_handoff.dart and track_transforms.dart"
cost: "test-only thin wrapper; production code (track_transforms.dart) uses snapShapeToRoadsResult directly. The fallback tests in planner_handoff_test.dart remain valuable and should target snapShapeToRoadsResult."
fix: "Remove snapShapeToRoads and update planner_handoff_test.dart to call snapShapeToRoadsResult."
effort: S
severity: low
confidence: verified
uncommitted: no
```

```yaml
id: PLAN-26
lens: L1
title: "TrackPositionMatcher.update is test-only"
where:
  - "app/lib/util/route/track_position_matcher.dart:166-188"
quote: |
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
proof:
  - cmd: "git grep -n --untracked 'matcher\\.update\\|trackMatcher.*\\.update' -- app/lib app/test"
    out: |
      app/lib/provider/navigation_provider.dart:184:    final result = _matcher.update(
      app/lib/util/route/track_position_matcher.dart:175:    final result = _matcher.update(
      app/lib/util/route/track_position_matcher.dart:208:    final hmm = _matcher.update(
      app/test/util/route/track_position_matcher_test.dart:40:          final result = matcher.update(shape[i]);
checked: "Read track_position_matcher.dart and checked all nav_track_progress_controller/nav_terrain_worker_isolate call sites"
cost: "test-only legacy method superseded by matchDetailed and projectAlongTrack; track_position_matcher_test.dart remains valuable for testing HMM along-track gating and can call matchDetailed directly."
fix: "Remove TrackPositionMatcher.update and port track_position_matcher_test.dart to matchDetailed."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-27
lens: L1
title: "RouteAnchorsState.canCloseLoop getter is dead"
where:
  - "app/lib/provider/route_anchor_provider.dart:81"
quote: |
  // route_anchor_provider.dart:79-81
  /// Whether [RouteAnchors.closeLoop] can append a closing leg from the last
  /// anchor back to the first.
  bool get canCloseLoop => isRouteLoopClosable(anchors);
proof:
  - cmd: "git grep -n --untracked -w 'canCloseLoop' -- app"
    out: |
      app/lib/components/route_planner/route_anchor_list_tab.dart:265:    final canCloseLoop = isRouteLoopClosable(anchors);
      app/lib/components/route_planner/route_anchor_list_tab.dart:302:              color: canCloseLoop ? enabledIconColor : disabledIconColor,
      app/lib/components/route_planner/route_anchor_list_tab.dart:305:            onPressed: canCloseLoop ? notifier.closeLoop : null,
      app/lib/provider/route_anchor_provider.dart:81:  bool get canCloseLoop => isRouteLoopClosable(anchors);
checked: "Read route_anchor_provider.dart and route_anchor_list_tab.dart"
cost: "dead getter duplicated alongside top-level isRouteLoopClosable."
fix: "Either delete RouteAnchorsState.canCloseLoop or use routeState.canCloseLoop in RouteAnchorListTab."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-28
lens: L1
title: "RouteTypedSpan.maxGradePct is write-only in production (test-only)"
where:
  - "app/lib/util/route/route_surface_waytype_analyzer.dart:70-80"
  - "app/lib/util/route/route_surface_waytype_analyzer.dart:196"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'maxGradePct' -- app/lib app/test"
    out: |
      app/lib/provider/route_anchor_provider.dart:1789:          maxGradePct: span.maxGradePct,
      app/lib/routes/route_planner_screen.dart:292:            maxGradePct: span.maxGradePct,
      app/lib/util/route/route_surface_waytype_analyzer.dart:70:    this.maxGradePct = 0.0,
      app/lib/util/route/route_surface_waytype_analyzer.dart:79:  final double maxGradePct;
      app/lib/util/route/route_surface_waytype_analyzer.dart:196:        maxGradePct: 0.0,
      app/lib/util/route/route_surface_waytype_analyzer.dart:292:        maxGradePct: gradePct,
      app/test/util/route/route_surface_waytype_analyzer_test.dart:202:      expect(spans.single.maxGradePct, closeTo(24.0, 0.5));
checked: "Read route_surface_waytype_analyzer.dart, route_anchor_provider.dart, route_planner_screen.dart"
cost: "write-only field in production (only read in route_surface_waytype_analyzer_test.dart; ClimbSegment.maxGradePct is an unrelated class). Note that parseValhallaEdges also always sets it to 0.0."
fix: "Remove maxGradePct from RouteTypedSpan (or consume it in RouteIntelligenceAnalyzer/UI if intended for steep-span display)."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-29
lens: L1
title: "PlannerPoiService._loadBundledAssets catch retry branch is dead (unreachable)"
where:
  - "app/lib/services/planner_poi_service.dart:338-350"
  - "app/lib/services/planner_poi_service.dart:395-397"
  - "app/lib/services/planner_poi_service.dart:447-449"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w '_loadBundledAssets\\|_loadSalvamontAsset\\|_loadPeaksAsset' -- app/lib"
    out: |
      app/lib/services/planner_poi_service.dart:334:    _loadFuture ??= _loadBundledAssets();
      app/lib/services/planner_poi_service.dart:338:  Future<void> _loadBundledAssets() async {
      app/lib/services/planner_poi_service.dart:341:        _loadSalvamontAsset(),
      app/lib/services/planner_poi_service.dart:342:        _loadPeaksAsset(),
      app/lib/services/planner_poi_service.dart:352:  Future<void> _loadSalvamontAsset() async {
      app/lib/services/planner_poi_service.dart:400:  Future<void> _loadPeaksAsset() async {
checked: "Read planner_poi_service.dart lines 332-450"
cost: "dead error-recovery branch: _loadSalvamontAsset and _loadPeaksAsset catch all errors internally and never rethrow, so Future.wait never throws and _loadFuture = null is unreachable; if either asset fails once, _bundledLoaded becomes true permanently."
fix: "Have _loadSalvamontAsset and _loadPeaksAsset return bool (loaded successfully), set _bundledLoaded = salvamontOk && peaksOk, or remove the dead catch block."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-30
lens: L4
title: "Hardcoded inline Romanian/English UI strings bypass AppLocalizations across 4 planner components"
where:
  - "app/lib/routes/route_planner_screen.dart:1218"
  - "app/lib/routes/route_planner_screen.dart:1693"
  - "app/lib/components/route_planner/route_alerts_banner.dart:227-230"
  - "app/lib/components/route_planner/planner_poi_overlay.dart:439-440"
  - "app/lib/routes/trip_assistant_screen.dart:121"
quote: |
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
proof:
  - cmd: "git grep -n --untracked \"'Trail View'\\|'Off-grid'\\|segmente off-grid\" -- app/lib"
    out: |
      app/lib/components/route_planner/route_alerts_banner.dart:229:          ? (count == 1 ? '1 segment off-grid' : '$count segmente off-grid')
      app/lib/routes/route_planner_screen.dart:1218:        'Trail View',
      app/lib/routes/route_planner_screen.dart:1693:                  ? 'Off-grid'
checked: "Read route_planner_screen.dart, route_alerts_banner.dart, planner_poi_overlay.dart, trip_assistant_screen.dart"
cost: "Untranslated English strings ('Trail View', 'Off-grid') appear in Romanian mode, and inline isRo branches in TripAssistantScreen, RouteAlertsBanner, and PlannerPoiFilterBar bypass ARB localization files."
fix: "Move all user-visible strings to app_en.arb / app_ro.arb and read via AppLocalizations."
effort: M
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-31
lens: L5
title: "RouteAnchorSheet passes shared DraggableScrollableSheet controller to SettingsTab and ElevationTab despite SettingsTab doc contract"
where:
  - "app/lib/components/route_planner/settings_tab.dart:97-105"
  - "app/lib/components/route_planner/settings_tab.dart:188-189"
  - "app/lib/components/route_planner/route_anchor_sheet.dart:167-185"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'scrollController' -- app/lib/components/route_planner"
    out: |
      app/lib/components/route_planner/elevation_tab.dart:17:  final ScrollController? scrollController;
      app/lib/components/route_planner/elevation_tab.dart:33:      controller: scrollController,
      app/lib/components/route_planner/route_anchor_list_tab.dart:43:  final ScrollController? scrollController;
      app/lib/components/route_planner/route_anchor_list_tab.dart:124:            scrollController: widget.scrollController,
      app/lib/components/route_planner/route_anchor_sheet.dart:172:                          ? scrollController
      app/lib/components/route_planner/route_anchor_sheet.dart:177:                          ? scrollController
      app/lib/components/route_planner/route_anchor_sheet.dart:182:                          ? scrollController
      app/lib/components/route_planner/settings_tab.dart:102:  final ScrollController? scrollController;
      app/lib/components/route_planner/settings_tab.dart:189:      controller: scrollController,
checked: "Read settings_tab.dart, elevation_tab.dart, route_anchor_sheet.dart, route_anchor_list_tab.dart"
cost: "Code and docs disagree on whether SettingsTab/ElevationTab accept the sheet's scrollController; swapping the single ScrollController on _activeIndex transitions forces Flutter to detach/reattach across TabBarView children."
fix: "Remove scrollController from SettingsTab and ElevationTab (matching SettingsTab's docstring) or update the docstring to document the _activeIndex handoff if sheet-scroll drag from those tabs is required."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-32
lens: L2
title: "RouteMapMatcher._candidatesInWindow recomputes great-circle distance per candidate instead of using _cumulative"
where:
  - "app/lib/util/route/map_matcher.dart:526-528"
quote: |
  // map_matcher.dart:526-528
  final segmentMeters = SphericalGreatCircle(a).distanceTo(b);
  final atd = _cumulative[i] + t * segmentMeters;
  final bearing = SphericalGreatCircle(a).initialBearingTo(b);
proof:
  - cmd: "git grep -n --untracked 'segmentMeters' -- app/lib/util/route/map_matcher.dart"
    out: |
      app/lib/util/route/map_matcher.dart:526:      final segmentMeters = SphericalGreatCircle(a).distanceTo(b);
      app/lib/util/route/map_matcher.dart:527:      final atd = _cumulative[i] + t * segmentMeters;
checked: "Read map_matcher.dart lines 480-541"
cost: "On every GPS fix, for every candidate segment in the active Viterbi window, _candidatesInWindow computes a spherical distanceTo even though _cumulative[i + 1] - _cumulative[i] already holds the exact segment length."
fix: "Replace SphericalGreatCircle(a).distanceTo(b) with _cumulative[i + 1] - _cumulative[i]."
effort: S
severity: low
confidence: verified
uncommitted: no
```

```yaml
id: PLAN-33
lens: L4
title: "RouteAnchorsState.orderedSegments walks beforeAnchorId -> afterAnchorId without a visited-id cycle guard"
where:
  - "app/lib/provider/route_anchor_provider.dart:92-106"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'orderedSegments' -- app/lib/provider/route_anchor_provider.dart"
    out: |
      app/lib/provider/route_anchor_provider.dart:92:  List<RouteSegment> get orderedSegments {
      app/lib/provider/route_anchor_provider.dart:146:    for (final seg in orderedSegments) {
checked: "Read route_anchor_provider.dart lines 83-165"
cost: "If segments ever contain a cycle (e.g., from a future anchor/segment bug or test fixture), orderedSegments loops forever until OOM."
fix: "Track visited anchor IDs (`final visited = <String>{}; while (visited.add(currentId) && ...)`)."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-34
lens: L5
title: "Local adapter class RidgeSunsetCalculator in multi_day_stage_splitter.dart shadows naming of ridge_sunset_calculator.dart"
where:
  - "app/lib/util/route/multi_day_stage_splitter.dart:90-126"
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'RidgeSunsetCalculator' -- app/lib"
    out: |
      app/lib/services/route_weather_timeline_service.dart:49:  /// Local/UTC ridge sunset timestamp computed offline via [RidgeSunsetCalculator].
      app/lib/services/route_weather_timeline_service.dart:259:  /// and 100% offline fallback to [RidgeSunsetCalculator] (`CJ-7`, `DJ-9`).
      app/lib/services/route_weather_timeline_service.dart:314:  /// with elevation, pace-shifted arrival clocks, and [RidgeSunsetCalculator]
      app/lib/util/route/multi_day_stage_splitter.dart:93:class RidgeSunsetCalculator {
      app/lib/util/route/multi_day_stage_splitter.dart:443:    RidgeSunsetCalculator? sunsetCalculator,
      app/lib/util/route/multi_day_stage_splitter.dart:587:    final calc = sunsetCalculator ?? const RidgeSunsetCalculator();
      app/lib/util/route/trip_assistant_scorer.dart:100:/// - 25% daylight safety margin (`RidgeSunsetCalculator`)
      app/lib/util/route/trip_assistant_scorer.dart:310:    // 3. Daylight safety margin (25%) using RidgeSunsetCalculator.
checked: "Read multi_day_stage_splitter.dart and ridge_sunset_calculator.dart"
cost: "Docstrings in route_weather_timeline_service.dart and trip_assistant_scorer.dart reference [RidgeSunsetCalculator] meaning ridge_sunset_calculator.dart, while the only class with that name is a local adapter inside multi_day_stage_splitter.dart."
fix: "Rename the adapter in multi_day_stage_splitter.dart to StageSunsetEvaluator (or accept a DemTileGrid + callback directly on MultiDayStageSplitter.split) and reuse one empty DemTileGrid sentinel."
effort: S
severity: info
confidence: verified
uncommitted: yes
```

```yaml
id: PLAN-35
lens: L6
title: "TabBar.onTap in RouteAnchorSheet returns a Set<void> literal instead of a block statement"
where:
  - "app/lib/components/route_planner/route_anchor_sheet.dart:122-131"
quote: |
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
proof:
  - cmd: "git grep -n --untracked 'onTap: (_) => {' -- app/lib/components/route_planner/route_anchor_sheet.dart"
    out: "app/lib/components/route_planner/route_anchor_sheet.dart:122:                      onTap: (_) => {"
checked: "Read route_anchor_sheet.dart lines 120-132"
cost: "Uses => { ... } which constructs and discards a Dart Set literal on every tab tap."
fix: "Replace => { ... } with a block body (_) { if (...) { ... } }."
effort: S
severity: info
confidence: verified
uncommitted: yes
```
