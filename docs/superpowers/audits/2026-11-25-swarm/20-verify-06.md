# Adversarial Verification Batch 06 (`MAP-18` .. `NAV-02`)

```yaml
id: MAP-18
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/map_screen.dart:106-107, 606-607, 1538, 1805)"
proof_check: "wc -l app/lib/routes/map_screen.dart -> 1851 app/lib/routes/map_screen.dart"
guards_checked: "Inspected app/lib/routes/map_screen.dart (106-1851); no §3 known decision exempts map_screen.dart."
wrong_part: ""
reason: "map_screen.dart is 1851 lines with a 932-line build() method (607-1538) mixing camera/GPS seed, model mappers, sheet state, and overlays; matches medium god-file severity."
verified_removable_lines: 0
```

```yaml
id: MAP-19
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/settings_offline_regions_screen.dart:52, 1345-1712)"
proof_check: "wc -l app/lib/routes/settings_offline_regions_screen.dart -> 1712 app/lib/routes/settings_offline_regions_screen.dart"
guards_checked: "Inspected app/lib/routes/settings_offline_regions_screen.dart (52-1712); _MassifPacksSection itself is 368 lines (1345-1712) and the bottom massif helper block starts at 1316 (397 lines). No §3 exemption applies."
wrong_part: ""
reason: "settings_offline_regions_screen.dart is a 1712-line god file embedding _MassifPacksSection and region tile/disk-usage UI; matches medium severity."
verified_removable_lines: 0
```

```yaml
id: MAP-20
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/map/trail_view_layer.dart:87-103, 188-194)"
proof_check: "git grep -n --untracked -w 'buildSegmentsGeoJson' -- app/lib app/test -> TrailViewLayer.buildSegmentsGeoJson defined at trail_view_layer.dart:180, called at trail_view_layer.dart:234 and trail_view_viewer_sheet_test.dart:339 (plus unrelated top-level buildSegmentsGeoJson in app/lib/util/route/segment.dart)."
guards_checked: "Checked callers via git grep -n --untracked -w 'TrailViewLayer' -- app/lib; TrailViewLayer.update is called on Trail View load/toggle in trail_detail_map_screen.dart:186 and route_planner_screen.dart:898,1336 (not per frame or per GPS fix)."
wrong_part: ""
reason: "_sliceTrackRange does rescan the full track and recompute SphericalGreatCircle distances per segment highlight, but buildSegmentsGeoJson only runs on Trail View layer updates rather than per frame or GPS fix, calibrating severity to low."
verified_removable_lines: 0
```

```yaml
id: MAP-21
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/util/map/trail_flyover_controller.dart:227-241)"
proof_check: "git grep -n --untracked -w 'TrailFlyoverController' -- app/lib -> trail_detail_map_screen.dart:62,131 and trail_flyover_controller.dart:83,84"
guards_checked: "Checked _buildArcTable (trail_flyover_controller.dart:116-161) and trail_detail_map_screen.dart:123-133; buildRawTrackPoints(gpx) passes un-downsampled points into _vertices, and _onTick invokes frameAtProgress -> _smoothedBearingAt on every animation frame while _interpolatePosition already uses binary search."
wrong_part: ""
reason: "_smoothedBearingAt linearly scans _vertices from index 0 on every 60fps flyover animation tick on full-resolution GPX tracks; matches medium severity."
verified_removable_lines: 0
```

```yaml
id: MAP-22
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/massif_offline_pack_service.dart:449-464; app/lib/services/trail_download_service.dart:147-152)"
proof_check: "git grep -n --untracked -w '_prepareTrailsForProfile' -- app/lib -> massif_offline_pack_service.dart:449,724,878"
guards_checked: "Checked TrailEntity.fromModel (trail_entity.dart:267-334), WaypointEntity.fromModel (waypoint_entity.dart:60-81), and TrailDownloadService.downloadTrail transaction (trail_download_service.dart:187-218). While trail.localPhotos is carried forward on line 215, waypoint photos and waypointEntity.localPhotos are not carried forward and WaypointEntity has @Unique(onConflict: replace) on id, so box.put(entity) overwrites existing waypoint photos with [] when _prepareTrailsForProfile strips photos."
wrong_part: ""
reason: "Stripping photos in _prepareTrailsForProfile causes TrailEntity.fromModel + box.put(entity) to overwrite persisted WaypointEntity.photos and WaypointEntity.localPhotos in ObjectBox when includePhotos is false; matches medium severity."
verified_removable_lines: 0
```

```yaml
id: MAP-23
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/massif_offline_pack_service.dart:894-906, 928-941)"
proof_check: "git grep -n --untracked 'isCancelled: true' -- app/lib/services/massif_offline_pack_service.dart -> lines 843, 939"
guards_checked: "Checked TrailDownloadBatchQueue.downloadBatch (trail_download_service.dart:343-386); on cancel it throws DioException.requestCancelled which enters catch block at massif_offline_pack_service.dart:928-942, emitting hardcoded completedTrails: 0 even if onTrailCompleted had already incremented bytesDone."
wrong_part: ""
reason: "Cancellation during downloadBatch emits completedTrails: 0 instead of the number of trails already completed prior to cancellation; low UI/progress bug."
verified_removable_lines: 0
```

```yaml
id: MAP-24
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/map_screen.dart:439-456; app/lib/routes/profile_trail_map_screen.dart:231-241)"
proof_check: "git grep -n --untracked 'trailPolylineProvider(' -- app/lib -> map_screen.dart:439 and profile_trail_map_screen.dart:231"
guards_checked: "Checked app/lib/provider/trail/trail_polyline_provider.dart:10-21; trailPolyline executes await api.get('/trail/$trailId') with no try/catch, so network errors reject the future. Unlike trailProvider(trailId).future.then(..., onError: ...) at map_screen.dart:424-436, both trailPolylineProvider(trailId).future.then(...) chains lack onError/catchError."
wrong_part: ""
reason: "Both trailPolylineProvider(trailId).future.then(...) calls leave network/API rejections unhandled, causing uncaught async errors when tapping a trail on an offline or flaky connection; matches medium severity."
verified_removable_lines: 0
```

```yaml
id: MAP-25
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/map/selected_trail_map_card.dart:115-121)"
proof_check: "git grep -n --untracked 'existsSync()' -- app/lib/components -> selected_trail_map_card.dart:119, post_tour_highlight_wizard_sheet.dart:520, nearby_trail_row.dart:66, trail_card.dart:47, trail_list_item.dart:43"
guards_checked: "Checked SelectedTrailMapCard.build (selected_trail_map_card.dart:108-125); no async cache or guard wraps File(localPath).existsSync()."
wrong_part: ""
reason: "SelectedTrailMapCard.build executes synchronous File.existsSync() stat I/O on the UI thread for local trails on rebuild; low severity."
verified_removable_lines: 0
```

```yaml
id: MAP-26
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/provider/map_style_json_provider.dart:137-144; app/lib/util/map/raster_layer_composer.dart:70)"
proof_check: "git grep -n --untracked -w 'composeSatelliteAndRasterOverlays' -- app/lib -> map_style_json_provider.dart:137, raster_layer_composer.dart:58 (plus 9 calls in app/test)"
guards_checked: "Checked app/assets/map/wanderer_light.json (260K) and wanderer_dark.json (262K), and inspected raster_layer_composer.dart:58-255; composeSatelliteAndRasterOverlays only mutates top-level sources/layers collections, yet deep-copies the freshly jsonDecode-d ~260 KB style via jsonDecode(jsonEncode(baseStyle))."
wrong_part: ""
reason: "Unnecessary ~260 KB JSON encode+decode round-trip on every non-default map style composition; low severity."
verified_removable_lines: 0
```

```yaml
id: MAP-27
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/map/location_follow_controller.dart:302-304; app/lib/components/map/rail_station_layer.dart:203-215)"
proof_check: "git grep -n --untracked -w 'Map3dHint' -- app/lib -> rail_station_layer.dart:168 and map_screen.dart:1531"
guards_checked: "Checked location_follow_controller.dart:210-305 (guarded against duplicate subscription via identical(posStream, _boundPosStream) / identical(compassStream, _boundCompassStream), though stream binding/cancellation and _bearingTicker.stop() occur inside build()) and rail_station_layer.dart:193-216 (Map3dHint.build mutates _hasShown, cancels/starts Timer, and schedules addPostFrameCallback)."
wrong_part: ""
reason: "Both widgets perform side effects (stream management / timers and post-frame provider writes) inside build(); low severity."
verified_removable_lines: 0
```

```yaml
id: MAP-28
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/resumable_archive_downloader.dart:111-116, 124-128)"
proof_check: "git grep -n --untracked 'maxAutoRetries' -- app/lib/services/resumable_archive_downloader.dart -> lines 51, 63, 113, 192, 217"
guards_checked: "Inspected resumable_archive_downloader.dart:70-232; lines 192 and 217 guard retries with attempt < maxAutoRetries (2 retries), while HTTP 416 at line 113 uses attempt <= maxAutoRetries (3 retries). On 200 OK without an ETag header (respEtag.isEmpty), etagFile is not deleted, leaving any prior .etag on disk for future If-Range headers."
wrong_part: ""
reason: "Both the off-by-one HTTP 416 retry condition and the stale .etag retention on ETag-less 200 OK responses are present; low edge-case severity."
verified_removable_lines: 0
```

```yaml
id: MAP-29
verdict: PARTLY
verified_severity: low
quote_check: "PASS (app/lib/routes/profile_trail_map_screen.dart:158-171; app/lib/routes/map_screen.dart:459, 1650 signatures only)"
proof_check: "git grep -n --untracked '_mapCovered' -- app/lib/routes -> map_screen.dart:183,317,360,771 and profile_trail_map_screen.dart:118,160,184,607; git grep -n --untracked '_trailToSearchResult\\|_searchResultToTrail' -- app/lib/routes/ -> only map_screen.dart:428,459,1641,1650"
guards_checked: "Inspected map_screen.dart:175-205, 314-365, 459-502, 1650-1690 and profile_trail_map_screen.dart:110-185, 357-425, 606-610; sheet animation/_mapCovered/Offstage/_retryOnline/_buildSheetOfflineState boilerplate is duplicated (even noted in comments at lines 359, 376), but _trailToSearchResult and _searchResultToTrail exist only in map_screen.dart."
wrong_part: "Trail<->TrailSearchResult mappers (_trailToSearchResult and _searchResultToTrail) exist only in map_screen.dart and are not duplicated in profile_trail_map_screen.dart."
reason: "The sheet animation, _mapCovered/Offstage, _retryOnline, and offline/empty sheet state boilerplate is genuinely duplicated between MapScreen and ProfileTrailMapScreen (line drift to 607 in profile_trail_map_screen.dart), while the Trail<->TrailSearchResult mapper claim applies only to map_screen.dart."
verified_removable_lines: 70
```

```yaml
id: MAP-30
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (app/lib/components/base/trail_map.dart:185-190, 226-230; app/lib/components/base/trail_collection_map.dart:216-237)"
proof_check: "git grep -n --untracked 'AndroidPlatformViewMode.tlhc_hc' -- app/lib -> trail_collection_map.dart:235 and trail_map.dart:228"
guards_checked: "Inspected trail_map.dart:185-231 and trail_collection_map.dart:216-238; both cache _mapOptions keyed by _mapOptionsDisabled != widget.disabled with identical AndroidPlatformViewMode selection."
wrong_part: ""
reason: "Small 2-place MapOptions caching and Android composition mode boilerplate; info-level L6 simplification."
verified_removable_lines: 0
```

```yaml
id: NAV-01
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/navigation_screen.dart:733-734, 874-880, 989-990, 2149-2156; app/lib/services/navigation/nav_track_progress_controller.dart:1098-1137)"
proof_check: "git grep -n --untracked -w '_syncLockScreenSnapshot' -- app/lib/routes/navigation_screen.dart -> lines 874,1742,1804,1842,1996,2144,2400,2442,4778"
guards_checked: "Checked nav_track_progress_controller.dart:956-958, 1098-1137 and navigation_screen.dart:1399-1456, 2144-2204, 2425-2443, 5618-5651. Every applyNavMatchDetail calls _publishAlong (firing liveTrackMeters) and sets _etaNotifier.value (firing etaListenable), invoking _syncSwitchedManeuverIndex, _lockScreenSyncListener, and _onProgressVoiceTick twice per GPS fix. Work is bounded by maneuver count rather than O(n) track length and voice/climb checks deduplicate state, so severity is medium rather than high."
wrong_part: ""
reason: "Registering all three listeners on both liveTrackMeters and etaListenable runs lock-screen provider reads/updates and voice/climb ticks twice per GPS fix; calibrated to medium under §6 since it is 2x bounded per-fix waste rather than O(n) track-length scaling or wrong safety behavior."
verified_removable_lines: 0
```

```yaml
id: NAV-02
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/services/navigation/nav_track_progress_controller.dart:1646-1659; app/lib/services/navigation/nav_terrain_worker_isolate.dart:699-708)"
proof_check: "git grep -n --untracked activeValhallaCancel -- app/lib/services/navigation/nav_terrain_worker_isolate.dart -> lines 498,590,591,595,706,707,770"
guards_checked: "Inspected nav_track_progress_controller.dart:1646-1679 and nav_terrain_worker_isolate.dart:699-790; no guard checks mode or gen > latestGen before cancelling activeValhallaCancel."
wrong_part: ""
reason: "When the off-trail sheet is open, shortestSafe and minClimb reroute requests are sent with the same generation; the worker handles minClimb with gen == latestGen and cancels activeValhallaCancel from shortestSafe, dropping shortestSafe's Valhalla hybrid route in normal online off-trail use (high severity)."
verified_removable_lines: 0
```
