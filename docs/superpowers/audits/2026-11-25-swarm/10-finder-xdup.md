# Cross-Cutting Duplication & Drift Audit — Finder X-DUP

Scope: `app/lib`, `web/src`, `db`, `scripts`, `app/assets/data`, `web/src/lib/data`, `web/static/data`.
Focus: **L2** (Duplication & Redundant State) and **L5** (Cross-Language Drift: Dart vs TypeScript vs Go vs Python).

---

## Findings

```yaml
id: XDUP-01
lens: L2
title: "Incompatible Haversine distance helpers and Earth radii across Dart, TypeScript, Go, and Python"
where:
  - app/lib/util/navigation/nav_fix.dart:88-103
  - app/lib/services/massif_offline_pack_service.dart:80-91
  - web/src/lib/emergency/rescue_coordinates.ts:89-97
  - web/src/lib/models/gpx/utils.ts:36-53
  - db/util/distance.go:5-18
  - db/util/geo.go:5-14
  - scripts/extract_romania_osm_trails.py:116-123
quote: |
  // app/lib/util/navigation/nav_fix.dart:88-93
  const double _kEarthRadiusM = 6371008.8;
  double haversineMeters(double lat1, double lon1, double lat2, double lon2) {
    ...
    return 2 * _kEarthRadiusM * math.asin(math.min(1.0, math.sqrt(a)));

  // app/lib/services/massif_offline_pack_service.dart:80-90
  double _approxDistanceKm(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371.0;
    ...
    return 2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a));

  // web/src/lib/emergency/rescue_coordinates.ts:89-97
  function haversineM(lat1: number, lon1: number, lat2: number, lon2: number): number {
    const R = 6_371_000.0;
    ...
    return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)));

  // db/util/distance.go:6 & db/util/geo.go:6
  const earthRadius = 6371000.0
  const earthRadiusKm = 6371

  // web/src/lib/models/gpx/utils.ts:43
  const R = 6371; // Radius of the Earth in km
proof:
  - cmd: "git grep -n --untracked '6371' -- app/lib web/src db scripts"
    out: |
      17 matches in app/lib (13x 6371000.0, 2x 6371008.8, 2x 6371.0),
      2 matches in db/util (distance.go:6 6371000.0, geo.go:6 6371),
      4 matches in scripts/ (6371000.0),
      6 matches in web/src (geo_math.ts:6 6371000, models/gpx/utils.ts:43 6371, off_trail_router.ts:21 6371000, tests)
checked: "Also inspected web/src/lib/navigation/geo_math.ts, web/src/lib/emergency/gsm_viewshed.ts, web/src/lib/live/exif_photo_verifier.ts, and 15 Dart haversine helpers; 5 TS modules bypass geo_math.ts:haversineMeters and Go defines two sibling functions in db/util."
cost: "Three different Earth radii (6371008.8 m vs 6371000.0 m vs 6371.0 km) produce minor boundary drift, and unclamped `math.sqrt(1 - a)` / `math.Sqrt(1-a)` in massif_offline_pack_service.dart, trip_assistant_scorer.dart, trail_flyover_controller.dart, db/util/distance.go, and db/util/geo.go can return NaN at antipodal rounding overflow (`a > 1.0`)."
fix: "Canonicalize Dart on `nav_fix.dart:haversineMeters` (or shared `geo_math.dart` using clamped `math.max(0.0, 1.0 - a)`), TS on `web/src/lib/navigation/geo_math.ts:haversineMeters`, and Go on `db/util/distance.go:HaversineDistanceMeters` (deleting or wrapping `db/util/geo.go:HaversineDistance`)."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-02
lens: L2
title: "Local equirectangular tangent-plane and point-to-segment polyline projection duplicated across 8 files with divergent scale constants"
where:
  - app/lib/util/navigation/nav_fix.dart:107-122
  - app/lib/services/navigation/nav_track_progress_controller.dart:1429-1452
  - app/lib/util/route/track_position_matcher.dart:353-372
  - app/lib/util/route/map_matcher.dart:493-539
  - app/lib/util/navigation/off_trail_router.dart:240-282
  - app/lib/util/tour/photo_window.dart:104-149
  - app/lib/util/tour/post_tour_highlight_scanner.dart:290-331
  - db/plugins/importer/importer.go:376-400
quote: |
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
proof:
  - cmd: "git grep -n --untracked -E '111320|LocalFrame|projectOntoSegment' -- app/lib web/src db"
    out: "Checked nav_fix.dart:107 (`LocalFrame` using 6371008.8 * pi / 180), nav_track_progress_controller.dart:1431 (111320.0), track_position_matcher.dart:364 (`_kMetersPerDegree`), and web/src/lib/navigation/geo_math.ts (`projectOntoSegment`)."
checked: "Also verified map_matcher.dart, off_trail_router.dart, photo_window.dart, post_tour_highlight_scanner.dart, and db/plugins/importer/importer.go implement their own segment-projection loops."
cost: "Every route-projection module carries 20-50 lines of duplicate flat-Earth math using inconsistent latitude scales (`111320.0` vs `6371000 * pi/180` vs `6371008.8 * pi/180`) and slightly different degenerate-segment guards."
fix: "Keep `nav_fix.dart:LocalFrame` + a single `projectPointOntoSegmentMeters` helper in `app/lib/util/navigation/nav_fix.dart` (Dart) and `web/src/lib/navigation/geo_math.ts:projectOntoSegment` (TS) as the single sources of truth, replacing the 6 ad-hoc Dart loops."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-03
lens: L2
title: "13+ ad-hoc .rename atomic file write patterns in Dart with inconsistent durability, directory creation, and isolate behavior"
where:
  - app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301
  - app/lib/util/navigation/nav_fix_pipeline.dart:445-459
  - app/lib/services/tile_proxy_server.dart:551-556
  - app/lib/services/route_weather_timeline_service.dart:991-994
  - app/lib/services/trail_live_service.dart:64
  - app/lib/services/planner_poi_service.dart:752-755
quote: |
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
proof:
  - cmd: "git grep -n --untracked '\\.rename' -- app/lib"
    out: |
      25 matches across 15 files (sos_crypto_and_outbox.dart, group_session_store.dart,
      nav_session_persistence.dart, live_outbox_store.dart, planner_poi_service.dart,
      route_weather_timeline_service.dart, tile_proxy_server.dart, tile_repository_manager.dart,
      trail_highlights_repository.dart, trail_live_service.dart, trail_nearby_places_service.dart,
      crash_log.dart, crash_loop_guard.dart, nav_fix_pipeline.dart, nav_trace.dart,
      smart_outdoor_prefs_store.dart, multi_day_plan_store.dart).
checked: "Compared all 15 Dart file-rename implementations plus LiveDeviceTokenStore in trail_live_service.dart."
cost: "`tile_proxy_server.dart:554` omits `flush: true` before rename; `StrideStore.save` (`nav_fix_pipeline.dart:448`) omits `dir.create(recursive: true)`; `route_weather_timeline_service.dart:992` blocks the UI isolate with synchronous I/O and fixed `.tmp`; `LiveDeviceTokenStore` (`trail_live_service.dart:64`) writes `device_token` directly without temp-file rename; only `planner_poi_service.dart` and `trail_nearby_places_service.dart` use unique `.tmp.<us>` names and cleanup on failure."
fix: "Keep the `.tmp.<timestamp>` + `flush: true` + `dir.create(recursive: true)` + `catch` cleanup pattern from `planner_poi_service.dart` extracted into a shared `atomicWriteString`/`atomicWriteBytes` utility in `app/lib/util/`."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-04
lens: L2
title: "WeightedGpsAltitudeFilter duplicates elevation gain/loss hysteresis accumulators with 0 production callers while NavigationStatsNotifier applies a second hysteresis pass"
where:
  - app/lib/util/navigation/weighted_gps_altitude_filter.dart:46-51
  - app/lib/provider/navigation_stats_provider.dart:390-417
quote: |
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
proof:
  - cmd: "git grep -n --untracked -w 'elevationGainM' -- app/lib/util/navigation app/lib/provider app/lib/services/navigation && git grep -n --untracked -w 'elevationLossM' -- app/lib/util/navigation app/lib/provider app/lib/services/navigation"
    out: |
      app/lib/util/navigation/weighted_gps_altitude_filter.dart:50:  double get elevationGainM => _elevationGainM;
      app/lib/util/navigation/weighted_gps_altitude_filter.dart:51:  double get elevationLossM => _elevationLossM;
checked: "Also ran workspace-wide `git grep -n --untracked -w 'elevationGainM'` and `'elevationLossM'` across `app/lib`: zero production readers of `WeightedGpsAltitudeFilter.elevationGainM` or `elevationLossM`."
cost: "`WeightedGpsAltitudeFilter` computes `_elevationGainM`/`_elevationLossM` (`2.0m` hysteresis + `5.0m` distance gate) whose getters are unused in production (`test-only`), while `NavigationStatsNotifier` reads `committedAltitudeM` and runs a second independent `kAltitudeNoiseFloorMeters = 2.0m` hysteresis loop, leaving baro vs GPS gain/loss accounting split."
fix: "Keep `NavigationStatsNotifier` as the single elevation gain/loss accumulator (needed for baro-mode parity) and remove `_elevationGainM`/`_elevationLossM` accumulation from `WeightedGpsAltitudeFilter` (updating `weighted_gps_altitude_filter_test.dart` if it asserts them)."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-05
lens: L2
title: "TypeScript 5-point elevation smoothing and local grade calculation duplicated 3 times with divergent chord lengths and grade clamping"
where:
  - web/src/lib/navigation/geo_math.ts:274-309
  - web/src/lib/navigation/nav_terrain_codec.ts:116-143
  - web/src/lib/navigation/trail_maneuver_synthesizer.ts:34-62
quote: |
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
proof:
  - cmd: "git grep -n --untracked -E 'smoothFivePoint|smoothElevations|radius = Math.min\\(2' -- web/src/lib"
    out: "Checked geo_math.ts:274-309, nav_terrain_codec.ts:116-143, and trail_maneuver_synthesizer.ts:34-62."
checked: "Verified all three files implement the same 5-point boxcar elevation filter (`radius = Math.min(2, i, n - 1 - i)`) followed by a symmetric chord grade lookup."
cost: "`geo_math.ts` uses a 15m chord and clamps grades to `[-100, 100]`, `nav_terrain_codec.ts` uses a 15m chord with `run > 0.5` and no clamp (allowing multi-hundred-percent terrain worker grades on noisy DEM steps), and `trail_maneuver_synthesizer.ts` uses a 20m chord with `run > 1` and no clamp."
fix: "Keep `web/src/lib/navigation/geo_math.ts` (`smoothFivePoint` and `computeSmoothedGrades`, parameterized by `chordM = 15`) as the single source of truth and import them in `nav_terrain_codec.ts` and `trail_maneuver_synthesizer.ts`."
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: XDUP-06
lens: L2
title: "Route trackers re-walk entire route polyline linearly O(N) per GPS fix (and O(B*N) for backtrack)"
where:
  - app/lib/services/navigation/nav_track_progress_controller.dart:1429-1452
  - app/lib/util/route/track_position_matcher.dart:347-372
  - web/src/lib/navigation/route_map_matcher.ts:132,527-546
  - app/lib/util/navigation/off_trail_router.dart:257-282
quote: |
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
proof:
  - cmd: "git grep -n --untracked -E '_crossTrackToTrailM|_nearestAlongTrackM|findGlobalNearest|_nearestInWindow' -- app/lib web/src"
    out: "Verified linear `0 .. length - 1` loops in NavTrackProgressController._crossTrackToTrailM, NavTrackProgressController._nearestAlongTrackM, TrackPositionMatcher._nearestInWindow, TS RouteMapMatcher.findGlobalNearest (called on every fix in update() at line 132), and OffTrailRouter.compute()."
checked: "Also verified TrackPositionMatcher builds a 200m spatial grid for `_globalNearest`, yet `_nearestInWindow` does not binary-search `_cumulative` and `NavTrackProgressController` has `_trackMatcher` on the instance while re-scanning `_navTrackPoints` linearly."
cost: "Every GPS fix runs full-route linear scans (`O(N)` per fix) on long alpine/multi-day tracks, and `NavTrackProgressController.computeBacktrackRoute` calls `_crossTrackToTrailM` inside a loop over breadcrumbs (`O(B * N)`)."
fix: "Keep `TrackPositionMatcher` (`_globalNearest` spatial grid + binary-searched `_cumulative` window) as canonical in Dart, expose its `nearestMatch` to `NavTrackProgressController` / `computeBacktrackRoute`, and add spatial-grid + binary-search bounds to TS `RouteMapMatcher.findGlobalNearest`."
effort: M
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-07
lens: L2
title: "SmartOutdoorPrefsStore read-modify-write race and stale field overwrite across 6 independent writers"
where:
  - app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301
  - app/lib/routes/navigation_screen.dart:5479,5523-5531
  - app/lib/theme/outdoor_tokens.dart:239-249
  - app/lib/services/massif_offline_pack_service.dart:1015-1051
  - app/lib/routes/settings_notifications_screen.dart:75
quote: |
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
proof:
  - cmd: "git grep -n --untracked 'smartOutdoorPrefsProvider' -- app/lib"
    out: |
      app/lib/components/route_planner/settings_tab.dart:62:final smartOutdoorPrefsProvider =
      app/lib/routes/navigation_screen.dart:5479:    final initialPrefs = ref.read(smartOutdoorPrefsProvider);
      app/lib/routes/navigation_screen.dart:5508:      smartOutdoorPrefsProvider,
      app/lib/routes/navigation_screen.dart:5530:        ref.invalidate(smartOutdoorPrefsProvider);
      app/lib/routes/settings_notifications_screen.dart:75:          ref.invalidate(smartOutdoorPrefsProvider);
checked: "Also checked PeakFinderSheet (`peak_finder_sheet.dart`) and WifiAutoDownloadSavedNotifier (`massif_offline_pack_service.dart`)."
cost: "1) `navigation_screen.dart:5479` snapshots `ref.read(smartOutdoorPrefsProvider)` before async load completes (`SmartOutdoorPrefs.defaults` if unloaded) and `_toggleScreenTimeoutMode` (`:5523`) saves `_outdoorPrefs.copyWith(...)` WITHOUT loading disk first, silently overwriting `sunModeEnabled`, `fitnessPaceLevel`, or `wifiAutoDownloadSaved` changed concurrently; 2) `SunModeNotifier` and `WifiAutoDownloadSavedNotifier` have separate `_writeChain` queues and never invalidate `smartOutdoorPrefsProvider`; 3) `SmartOutdoorPrefsStore.save` uses a fixed `.tmp` filename with no shared mutex."
fix: "Keep `SmartOutdoorPrefsNotifier` (`smartOutdoorPrefsProvider` in `settings_tab.dart`) + a single serialized `update((current) => ...)` mutex inside `SmartOutdoorPrefsStore` (using unique `.tmp.<us>`) as the single read-modify-write coordinator for all 6 UI/service callers."
effort: M
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-08
lens: L2
title: "Weather icon mapping and ridge wind severity thresholds duplicated across Dart and Go while flood cache bypasses injected clock"
where:
  - app/lib/components/trail/trail_environment_section.dart:126-138,182-187
  - app/lib/components/trail/route_weather_strip.dart:272-284
  - db/services/env/mountain_weather.go:129-137,640-646
  - app/lib/services/route_weather_timeline_service.dart:797
quote: |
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
proof:
  - cmd: "git grep -n --untracked -E '_weatherIcon|85\\.0|60\\.0|ridgeWindSeverity' -- app/lib/components/trail db/services/env"
    out: "Verified `_weatherIcon(int code)` verbatim in both `trail_environment_section.dart:126-138` and `route_weather_strip.dart:272-284`, and `>= 85.0` / `>= 60.0` in both `mountain_weather.go:130-135` and `trail_environment_section.dart:183-187`."
checked: "Also checked `route_weather_timeline_service.dart` (fetches Open-Meteo `wind_speed_10m` only, no `wind_gusts_10m` or pressure-level winds, and `route_weather_strip.dart` applies no wind severity coloring) and `trail_environment_card.svelte` (consumes Go `ridgeWindSeverity` directly without re-deriving thresholds)."
cost: "WMO `_weatherIcon` mapping is duplicated in two trail widgets; ridge wind danger/warning thresholds live in both Go and Dart (`trail_environment_section.dart` duplicates `85.0`/`60.0` instead of trusting `w.ridgeWindSeverity` like Svelte); and `FetchGorgeFloodRisk` uses `time.Now()` (`:643`, `:715`) bypassing `s.currentTime()`."
fix: "Keep `db/services/env/mountain_weather.go` as single authority for `ridgeWindSeverity` (and fix `FetchGorgeFloodRisk` to use `s.currentTime()`), drop hardcoded `85.0`/`60.0` fallback checks in `trail_environment_section.dart` (or extract a shared `wmoWeatherIcon` helper used by both `trail_environment_section.dart` and `route_weather_strip.dart`)."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-09
lens: L2
title: "Offline download flows duplicate vector/DEM download pipelines, bbox overlap checks, and diverge 1.15x vs 1.75x on disk safety margin"
where:
  - app/lib/services/tile_repository_manager.dart:308-342,406-435
  - app/lib/services/massif_offline_pack_service.dart:402-403,469-476,494-507
  - app/lib/util/region/disk_space.dart:113-120
quote: |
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
proof:
  - cmd: "git grep -n --untracked -E 'diskSafetyMultiplier|safetyMultiplier|28 \\* 1024 \\* 1024' -- app/lib"
    out: "Verified `diskSafetyMultiplier = 1.15` (`>=`) in massif_offline_pack_service.dart:402, `safetyMultiplier = 1.75` (`>`) in disk_space.dart:116, and `28 * 1024 * 1024` fallback in both massif_offline_pack_service.dart:403 and tile_repository_manager.dart:176."
checked: "Also verified `tile_repository_manager.dart` duplicates `startVectorDownload` (`:267-361`) and `startDemDownload` (`:368-443`), and `massif_offline_pack_service.dart` duplicates `overlappingRegionsForMassif` (`:494-507`, vs `bboxOverlaps` in `tile_repository_manager.dart:24-35`) and the Romanian low-disk guard (`:671-691` vs `:793-812`)."
cost: "Resuming a massif pack passes `hasEnoughMassifDiskSpace` at `1.15x` free disk space only to fail inside `TileRepositoryManager` / `ResumableArchiveDownloader` which enforce `hasEnoughSpace` at `1.75x`, while bugfixes to download validation or error handling must be applied twice in `TileRepositoryManager` and `MassifOfflinePackService`."
fix: "Keep `disk_space.dart:hasEnoughSpace` as the canonical disk check (passing `safetyMultiplier` explicitly if massif packs allow a lower margin when files are downloaded sequentially), keep `bboxOverlaps` in `tile_repository_manager.dart`, and extract `_startPackageDownload(isDem: ...)` in `TileRepositoryManager`."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-10
lens: L2
title: "Byte-identical Salvamont, 112 emergency, and Romanian peak JSON datasets duplicated between app/assets/data and web/"
where:
  - app/assets/data/salvamont_ro.json:1
  - web/src/lib/data/salvamont_ro.json:1
  - app/assets/data/romania_emergency_112.json:1
  - web/static/data/romania_emergency_112.json:1
  - app/assets/data/romania_peaks_v1.json:1
  - web/static/data/romania_peaks_v1.json:1
quote: |
  # No Makefile sync/verification target exists; each generator must be kept synced manually across app/ and web/:
  # - app/assets/data/salvamont_ro.json (67,118 B) == web/src/lib/data/salvamont_ro.json
  # - app/assets/data/romania_emergency_112.json (255,856 B) == web/static/data/romania_emergency_112.json
  # - app/assets/data/romania_peaks_v1.json (274,154 B) == web/static/data/romania_peaks_v1.json
proof:
  - cmd: "shasum -a 256 app/assets/data/salvamont_ro.json web/src/lib/data/salvamont_ro.json app/assets/data/romania_emergency_112.json web/static/data/romania_emergency_112.json app/assets/data/romania_peaks_v1.json web/static/data/romania_peaks_v1.json && wc -c app/assets/data/salvamont_ro.json app/assets/data/romania_emergency_112.json app/assets/data/romania_peaks_v1.json"
    out: |
      f8fb50425a282a3d5ab2fefb17c88917cc4fe5d23f47e35cd13ff4c00f999a83  app/assets/data/salvamont_ro.json
      f8fb50425a282a3d5ab2fefb17c88917cc4fe5d23f47e35cd13ff4c00f999a83  web/src/lib/data/salvamont_ro.json
      9e16e4e50046f86b3c3cf35ec6d27fc90603296e51c0af82eb9baae0563db600  app/assets/data/romania_emergency_112.json
      9e16e4e50046f86b3c3cf35ec6d27fc90603296e51c0af82eb9baae0563db600  web/static/data/romania_emergency_112.json
      2989aac1971c12776c7d1248e7d799a0fec0062baa3a7d5070794c8ddf39409b  app/assets/data/romania_peaks_v1.json
      2989aac1971c12776c7d1248e7d799a0fec0062baa3a7d5070794c8ddf39409b  web/static/data/romania_peaks_v1.json
      67118 app/assets/data/salvamont_ro.json / 255856 app/assets/data/romania_emergency_112.json / 274154 app/assets/data/romania_peaks_v1.json (597,128 B duplicated)
checked: "Verified all 3 pairs have identical SHA-256 digests and reviewed Makefile (no dataset copy/drift-check target)."
cost: "597,128 bytes of curated emergency and peak JSON are committed in duplicate with no automated sync or CI drift check; updating a Salvamont phone number or 112 boundary in one copy silently leaves the other platform stale."
fix: "Keep `app/assets/data/*.json` as canonical generated outputs and add a `Makefile` target/check (e.g. `sync-ro-data` / SHA-256 verification) or symlink/copy step in web build so `app/assets/data/` and `web/` cannot diverge."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: XDUP-11
lens: L2
title: "Four Python data pipeline scripts duplicate SSL context, Haversine, atomic write, and diacritic helpers"
where:
  - scripts/build_salvamont_ro.py:1-120
  - scripts/extract_romania_peaks.py:1-120
  - scripts/extract_romania_cell_towers.py:720-769
  - scripts/extract_romania_osm_trails.py:116-123
quote: |
  # scripts/extract_romania_osm_trails.py:116-123
  def haversine_meters(lon1: float, lat1: float, lon2: float, lat2: float) -> float:
      r = 6371000.0
      phi1 = math.radians(lat1)
      phi2 = math.radians(lat2)
      dphi = math.radians(lat2 - lat1)
      dlambda = math.radians(lon2 - lon1)
      a = math.sin(dphi / 2.0) ** 2 + math.cos(phi1) * math.cos(phi2) * math.sin(dlambda / 2.0) ** 2
      return 2.0 * r * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))
proof:
  - cmd: "git grep -n --untracked -E 'def (_make_ssl_context|haversine_|_write_text_atomic|strip_diacritics)' -- scripts"
    out: "Checked build_salvamont_ro.py, extract_romania_peaks.py, extract_romania_cell_towers.py, and extract_romania_osm_trails.py."
checked: "Verified all four scripts implement independent copies of `haversine_meters`/`haversine_km`, SSL context creation, atomic file writes, and Romanian text normalization."
cost: "Fixes to TLS CA bundle handling or Romanian normalization in `scripts/` must be duplicated across four standalone ETL scripts."
fix: "Keep the cleanest implementations in a small local `scripts/_geo_io.py` helper module imported by the four `scripts/*.py` CLI entry points."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-12
lens: L2
title: "Romanian diacritic stripping chain copy-pasted identically across 6 Dart files"
where:
  - app/lib/routes/multi_day_planner_screen.dart:114-124
  - app/lib/routes/settings_offline_regions_screen.dart:1316-1327
  - app/lib/util/gpx/watch_gpx_exporter.dart:33-44
  - app/lib/services/massif_offline_pack_service.dart:71
  - app/lib/util/emergency/rescue_coordinates.dart:79
  - app/lib/util/route/trip_assistant_scorer.dart:674
quote: |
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
proof:
  - cmd: "git grep -n --untracked \"replaceAll('ă', 'a')\" -- app/lib"
    out: |
      app/lib/routes/multi_day_planner_screen.dart:116:        .replaceAll('ă', 'a')
      app/lib/routes/settings_offline_regions_screen.dart:1320:      .replaceAll('ă', 'a')
      app/lib/services/massif_offline_pack_service.dart:71:      .replaceAll('ă', 'a')
      app/lib/util/emergency/rescue_coordinates.dart:79:      .replaceAll('ă', 'a')
      app/lib/util/gpx/watch_gpx_exporter.dart:36:        .replaceAll('ă', 'a')
      app/lib/util/route/trip_assistant_scorer.dart:674:        .replaceAll('ă', 'a')
checked: "Also verified `multi_day_planner_screen.dart:113-127` duplicates the full slugifier body of `WatchGpxExporter._slugifyFileName` (`watch_gpx_exporter.dart:33-47`)."
cost: "Six separate files carry the same 7-replacement Romanian diacritic chain, and `multi_day_planner_screen.dart` duplicates `WatchGpxExporter._slugifyFileName` inline with a 40-char vs 48-char cap."
fix: "Keep a single `stripRomanianDiacritics(String)` (and `slugifyFileName` on `WatchGpxExporter`) in `app/lib/util/app_locale.dart` (or a small string helper) and call it from all 6 Dart files."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-13
lens: L5
title: "CooperativeGpsFusion Dart vs TS drift on peer freshness window (30s + skew guard vs 12s) and fallback tether mode"
where:
  - app/lib/util/navigation/cooperative_gps_fusion.dart:282-301
  - web/src/lib/navigation/cooperative_gps_fusion.ts:10-12,67-85
quote: |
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
proof:
  - cmd: "git grep -n --untracked -E 'maxPeerAgeMs|MAX_PEER_AGE_MS|GROUP_FORMATION_VARIANCE' -- app/lib web/src"
    out: "Checked cooperative_gps_fusion.dart (`maxPeerAgeMs = 30000`, `-5000` future skew guard, `p.stale`, multi-peer weighted `groupTether`) and cooperative_gps_fusion.ts (`MAX_PEER_AGE_MS = 12_000`, no `stale`/future skew guard, single `bestPeer` fallback)."
checked: "Read full `cooperative_gps_fusion.dart` and `cooperative_gps_fusion.ts`."
cost: "On the same hiking group, a peer heartbeat aged 13-30s (or marked `stale`, or up to 5s clock-skewed) is accepted by Flutter and rejected (or accepted despite `stale` / clock-ahead) by the web PWA; when own GPS drops, Dart computes a multi-peer inverse-variance tether whereas TS picks only one peer without checking `peer.accuracy <= MAX_PEER_ACCURACY_M` or clock skew."
fix: "Keep Dart `CooperativeGpsFusion` (`maxPeerAgeMs = 30000` aligned with live radio cadence, `stale` + `-5000ms` clock-skew guard, `peer.accuracy <= MAX_PEER_ACCURACY_M`, multi-peer `groupTether`) as canonical and port those checks/constants to `cooperative_gps_fusion.ts`."
effort: M
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-14
lens: L5
title: "TrackPositionMatcher+MapMatcher (Dart) vs RouteMapMatcher (TS) drift on off-trail confirmation, warm window, recovery lookahead, and corridor bearing"
where:
  - app/lib/util/route/track_position_matcher.dart:225-233
  - app/lib/util/route/map_matcher.dart:72-80
  - web/src/lib/navigation/route_map_matcher.ts:63-68,240-248,447-452
quote: |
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
proof:
  - cmd: "git grep -n --untracked -E 'warmWindow|recoveryLookAhead|immediateOffTrailThreshold' -- app/lib web/src"
    out: "Verified Dart `track_position_matcher.dart` + `map_matcher.dart` vs TS `route_map_matcher.ts`."
checked: "Also compared `computeThreshold`: Dart `track_position_matcher.dart:221-223` omits the `75m` cap when `accuracy <= 25`, while TS `route_map_matcher.ts:425` caps at `Math.min(75, 1.5 * acc)`."
cost: "Web users get immediate 1-fix off-trail alerts at `> 90m` (even on a single canyon multipath spike), whereas Android/iOS users always require `offTrailConfirmFixes` (`3`) consecutive fixes; HMM switchback tracking also diverges (`20..150m` / `400m` recovery / `80deg` strict bearing vs `25..180m` / `600m` / `95deg` fallback)."
fix: "Keep Dart `TrackPositionMatcher` + `MapMatcher` (already aligned with field-replay 3-fix canyon protection) as canonical for off-trail hysteresis, or document and synchronize `immediateOffTrailThreshold`, `warmWindow`, `recoveryLookAhead`, and corridor bearing cutoff identically across Dart and TS."
effort: M
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-15
lens: L5
title: "EtaCalculator & GpsPaceCoaster Dart vs TS drift on off-trail coasting suppression, pace clamp, re-anchor threshold, and Tobler floor"
where:
  - app/lib/util/navigation/eta_calculator.dart:266-279,459-469
  - web/src/lib/navigation/eta_calculator.ts:182-200
  - app/lib/util/navigation/gps_pace_coaster.dart:111-125,230-232
  - web/src/lib/navigation/gps_pace_coaster.ts:74-100,198
  - app/lib/util/route/route_intelligence_analyzer.dart:243-248
  - app/lib/util/emergency/gsm_viewshed.dart:171
quote: |
  // app/lib/util/navigation/eta_calculator.dart:266-278 vs web/src/lib/navigation/eta_calculator.ts:182-198
  // Dart: if (expectedBaseSec > 1.0) ... else if (deltaDist < 0.0) { _lastRecordedAtd = clamped; }
  // TS:   if (deltaM < -30) { ... } ... if (expectedSec > 0.5)

  // app/lib/util/navigation/gps_pace_coaster.dart:230-232
    final safePace = (paceFactor.isFinite && paceFactor > 0.0)
        ? paceFactor.clamp(0.55, 1.85)
        : 1.0;

  // web/src/lib/navigation/gps_pace_coaster.ts:198
  		return Math.min(2.5, Math.max(0.4, paceFactor));
proof:
  - cmd: "git grep -n --untracked -E 'tobler|0\\.55|2\\.5|genuinelyOffTrail' -- app/lib web/src"
    out: "Verified `eta_calculator.dart` vs `eta_calculator.ts`, `gps_pace_coaster.dart` vs `gps_pace_coaster.ts`, `gsm_viewshed.dart` (0.8 km/h min Tobler vs 0.7 km/h in `eta_calculator.dart`), and `route_intelligence_analyzer.dart` (4.5 km/h vs `valhalla.dart` 5.1 km/h)."
checked: "Also compared off-trail suppression, staleness fallback, Tobler bounds, and peak detection across both Dart and TS ETA/Coaster implementations and Dart route analyzers."
cost: "`gps_pace_coaster.ts` returns `null` when `genuinelyOffTrail` or gap > `180_000ms` (single-step Euler, `[0.4, 2.5]` pace clamp), whereas `gps_pace_coaster.dart` holds `_effectiveAlongM` forever past 180s, coasts during good-accuracy off-trail fixes, sub-steps every 5s, and clamps pace to `[0.55, 1.85]`; `eta_calculator.dart` re-anchors at `deltaDist < 0`, triggers `observedFactor` at `> 1.0s`, and deduplicates peaks within 100m + terminal summit (vs `deltaM < -30`, `> 0.5s`, and no 100m dedupe in `eta_calculator.ts`); `gsm_viewshed.dart` uses `0.8 km/h` min Tobler vs `0.7 km/h` in `eta_calculator.dart`, and `route_intelligence_analyzer.dart` uses `4.5 km/h` vs `5.1 km/h` in `valhalla.dart`."
fix: "Keep Dart `EtaCalculator` + `GpsPaceCoaster` (5s sub-stepping, `[0.55, 1.85]` pace clamp consistent with `EtaCalculator`, 100m peak dedupe + terminal summit) as canonical, and add TS's `genuinelyOffTrail` coast guard if needed while unifying TS coaster bounds and `EtaCalculator` re-anchor/peak rules."
effort: M
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-16
lens: L5
title: "MountainPowerEngine (Dart) vs PwaPowerGovernor (TS) stationary radius, speed, wake-fix count, and sleep-timer drift"
where:
  - app/lib/services/power/mountain_power_engine.dart:40-43,94
  - web/src/lib/navigation/pwa_power_governor.ts:13-17,86-96
quote: |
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
proof:
  - cmd: "git grep -n --untracked -E 'stationaryAnchorRadiusMeters|STATIONARY_RADIUS_M|STATIONARY_SPEED_MPS|gpsMoveConsistentFixes' -- app/lib web/src"
    out: "Verified `mountain_power_engine.dart:40-43,94` vs `pwa_power_governor.ts:13-17,86-96`."
checked: "Checked full stationary/wake transitions in both files."
cost: "Web PWA sleeps after `45s` in expedition mode (`90s` in Dart), considers `< 0.25 m/s` stationary (`0.4 m/s` in Dart), and wakes from sleep on a single GPS jump `> 15m` whereas native Dart requires `3` mutually consistent fixes (`gpsMoveConsistentFixes = 3`) or steps/motion confirmation to avoid GPS multipath waking a sleeping phone."
fix: "Keep Dart `MountainPowerEngine` thresholds (`8.5m`, `0.4 m/s`, 3-fix wake hysteresis) as canonical mountain behavior and align `pwa_power_governor.ts` wake-fix confirmation / speed threshold."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-17
lens: L5
title: "TrailManeuverSynthesizer Dart vs TS turn detection drift (30m vs 20m margin, missing apex search and <8m segment filter in Dart)"
where:
  - app/lib/util/navigation/trail_maneuver_synthesizer.dart:221-244
  - web/src/lib/navigation/trail_maneuver_synthesizer.ts:196-232
quote: |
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
proof:
  - cmd: "git grep -n --untracked -E 'isApex|currDist < 30|cumDist\\[i\\] < 20' -- app/lib web/src"
    out: "Verified `trail_maneuver_synthesizer.dart:224-280` omits `inDist < 8 || outDist < 8` and `+-25m` apex selection, and skips `30m` at route endpoints vs TS `20m`."
checked: "Read turn detection loops in both Dart and TS `TrailManeuverSynthesizer`."
cost: "Given the exact same GPX trail, mobile and web emit different turn maneuver locations and instructions: Dart triggers at the first point crossing `32deg` rather than the `+-25m` turn apex (shifting sharp-turn placement when a switchback curve ramps up), and lacks the `< 8m` short-chord noise filter."
fix: "Keep TS `trail_maneuver_synthesizer.ts`'s apex selection + `8m` chord minimum (which produces cleaner switchback cues) as canonical and port both plus aligned `30m`/`20m` endpoint margin into `trail_maneuver_synthesizer.dart`."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-18
lens: L5
title: "SOS request timeout and packet-age / 6h expiry contract drift across Dart, TypeScript, and Go"
where:
  - app/lib/services/sos/sos_sender.dart:115,447-460
  - app/lib/services/trail_live_service.dart:1110-1113
  - web/src/lib/live/live_client.ts:807
  - web/src/lib/emergency/sos_actions.ts:119
  - db/routes/trail_live.go:994-996
quote: |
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
proof:
  - cmd: "git grep -n --untracked -E 'SOS_REQUEST_TIMEOUT_MS|SOS_ATTEMPT_MAX_AGE_MS|PacketAgeSec|packetAgeSec' -- app/lib web/src db"
    out: "Verified `sos_sender.dart` (`20s` timeout + `server.status == 'expired'`), `trail_live_service.dart:1110` (`6 h` comment), `live_client.ts:807` (`12_000ms`), `sos_actions.ts:119` (`10 * 60_000ms`), and `trail_live.go:994-996` (owner `PacketAgeSec` ignored; relay cutoff 24h)."
checked: "Also checked `db/routes/trail_live_sos_relay.go` and `web/src/routes/api/v1/live/sos/+server.ts`."
cost: "1) `SosSender` waits `20s` per SOS HTTP attempt whereas `live_client.ts` aborts at `12s`; 2) `trail_live_service.dart` assumes the Go server enforces a `6h` owner expiry returning `status: 'expired'`, whereas `trail_live.go` ignores owner `PacketAgeSec` completely (never returning `expired` for age on owner creates, only rejecting relays `> 24h`), while `sos_actions.ts` silently rotates web retry `clientSosId` after `10min`."
fix: "Keep Go `trail_live.go` as the single server-side TTL authority (owner SOS never silently expired; relay cutoff 24h), fix the stale `6h` comment/assumption in `trail_live_service.dart` / `sos_sender.dart`, and align `SOS_REQUEST_TIMEOUT_MS` across Dart (`20s`) and web (`12s`)."
effort: M
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-19
lens: L5
title: "Emergency GsmViewshed terrain-gap rejection and SalvamontResolver gendarmerie/cardinal drift between Dart and TypeScript"
where:
  - app/lib/util/emergency/gsm_viewshed.dart:513-516
  - web/src/lib/emergency/gsm_viewshed.ts:440-443
  - app/lib/util/emergency/salvamont_resolver.dart:123,138-247
  - web/src/lib/emergency/salvamont_resolver.ts:157,221-244
  - app/lib/util/emergency/rescue_coordinates.dart:296
quote: |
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
proof:
  - cmd: "git grep -n --untracked -E 'ro-bz-jandarmerie|gendarmerieAdvisory|~/ 45' -- app/lib web/src"
    out: "0 matches for `ro-bz-jandarmerie` or `gendarmerieAdvisory` in `app/lib`; `salvamont_resolver.dart:123` uses `(bearingDeg.round() % 360) ~/ 45` (flooring 45-degree sectors instead of `round()` used in `rescue_coordinates.dart:296` and `salvamont_resolver.ts:157`)."
checked: "Also verified `gsm_viewshed.dart` (`skippedSamples > 0` rejects any LOS spot if DEM coverage gaps exist) vs `gsm_viewshed.ts` (counts `terrain_unknown` and accepts `clear_los`/`grazing_los` when DEM coverage `>= 25%`)."
cost: "In mountain zones near Nehoiu (Buzau), web shows the `ro-bz-jandarmerie` advisory while the native Flutter app silently omits it; cardinal direction for Salvamont base orientation shifts by up to 22.5deg between `salvamont_resolver.dart` (`~/ 45`) and `rescue_coordinates.dart` / TS (`round()`); and on partially-downloaded DEM tiles, Flutter can discard valid GSM signal spots that web reports."
fix: "Keep `web/src/lib/emergency/salvamont_resolver.ts` (`ro-bz-jandarmerie` advisory + `round()` cardinal) and `web/src/lib/emergency/gsm_viewshed.ts` (`>= 25%` partial-DEM LOS) as canonical, porting `gendarmerieAdvisory`, `round()` cardinal (via `rescue_coordinates.dart`), and partial-DEM parity to Dart."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-20
lens: L5
title: "OffTrailRouter Dart vs TS algorithmic divergence (cost factors, obstacle intersection, span limit, knight-move bug)"
where:
  - app/lib/util/navigation/off_trail_router.dart:197,426,645-651,669
  - web/src/lib/navigation/off_trail_router.ts:25,31,525,900,916,1092,1221
quote: |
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
proof:
  - cmd: "git grep -n --untracked -E 'pathCostFactor|PREFERRED_PATH_COST_MULT|segmentHitsObstaclesXY|MIN_OBSTACLE_CELL_SIZE_M' -- app/lib web/src"
    out: "Verified `off_trail_router.dart` vs `off_trail_router.ts` across cost formulas, grid bounds, obstacle checks, and knight-move checks."
checked: "Read full `off_trail_router.dart` and `off_trail_router.ts`."
cost: "Dart and TS choose fundamentally different off-trail rejoin paths for the same hiker: 1) `pathCostFactor` is `0.35` in Dart vs `0.65` in TS; 2) `shortestSafe` cost is `dist + 1.0*climb` in Dart vs `2.0*dist + 0.5*climb` in TS (ignoring `pathMask` in `shortest-safe`); 3) Dart leaves `padM` uncapped and lets `cellSize` grow beyond 35m whereas TS caps `detourPad` to `300..500m` and drops rejoin targets outside `6265m`; 4) TS refines grids to `8m` and checks segment-obstacle intersections (`segmentHitsObstaclesXY`) whereas Dart only checks two grid midpoints and has a knight-move bug (`sMid1` and `sMid2` both compare against `e0` instead of `e1`, and `(1,1)` diagonal cliff midpoints are not checked)."
fix: "Keep TS `off_trail_router.ts` obstacle/cliff midpoint checks (`eleMid` + `segmentHitsObstaclesXY` + `8m` obstacle cell floor + bounded span) as canonical safety baseline, fix the `sMid2` (`e1` vs `mid`) + `(1,1)` diagonal check in Dart `off_trail_router.dart`, and synchronize `pathCostFactor` and `shortestSafe` weights."
effort: L
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: XDUP-21
lens: L5
title: "GPS accuracy and canopy-corridor thresholds split across 6 unshared Dart and TS gate classes"
where:
  - app/lib/util/navigation/cold_start_warmup_gate.dart:11
  - app/lib/util/navigation/fix_plausibility_gate.dart:26,34
  - app/lib/util/navigation/gps_health_watchdog.dart:100
  - web/src/lib/navigation/route_map_matcher.ts:422-425
  - web/src/lib/navigation/gps_pace_coaster.ts:69,77,121
quote: |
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
proof:
  - cmd: "git grep -n --untracked -E 'maxWarmupAccuracyM|maxAccuracyM|tierChangeMaxAccuracyM|2\\.2 \\* acc' -- app/lib web/src"
    out: "Verified Dart `cold_start_warmup_gate.dart` (12m), `fix_plausibility_gate.dart` (50m/35m/15m), `gps_health_watchdog.dart` (150m excursion), TS `route_map_matcher.ts` (25m/75m/140m), and TS `gps_pace_coaster.ts` (25m/95m/35m/140m) each hardcode distinct accuracy ceilings."
checked: "Also verified `gps_pace_coaster.ts:69,121` uses `Math.max(95, 2.2*acc)` for canopy suppression vs `Math.max(35, Math.min(140, 1.5*acc))` for `genuinelyOffTrail`, slightly diverging from `route_map_matcher.ts`'s `Math.min(140, 2.2*acc)` and `Math.min(75, 1.5*acc)` inside the same TS pipeline."
cost: "Inside TS alone, `RouteMapMatcher` and `GpsPaceCoaster` use different off-trail/canopy threshold formulas (`min(140, 2.2*acc)` vs `max(95, 2.2*acc)` and `min(75, 1.5*acc)` vs `max(35, min(140, 1.5*acc))`), causing `GpsPaceCoaster` to freeze or treat a fix as `genuinelyOffTrail` differently from `RouteMapMatcher`, while Dart splits accuracy gates across 4 files with no shared constants."
fix: "Keep `route_map_matcher.ts:computeThreshold` (TS) and `track_position_matcher.dart` (Dart) as canonical canopy-threshold calculators and pass the matcher's `threshold` / `isOffTrail` directly into `GpsPaceCoaster` instead of recomputing a conflicting formula at `gps_pace_coaster.ts:69,121`."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

---

## Duplication Summary Matrix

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
