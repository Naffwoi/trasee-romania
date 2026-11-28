# Verification Batch 15

```yaml
id: TRAIL-02
verdict: PARTLY
verified_severity: medium
quote_check: "PASS (app/lib/routes/trail_filter_screen.dart:109-117; app/lib/util/trail/filter.dart:58-65)"
proof_check: "git grep -n --untracked -A 10 'selectedSubCategoryParentIds' -- app/lib/models/trail.dart -> lines 453-470 exclude parent category IDs from category_id IN [...] when any of their subcategories are selected, matching applyTrailFilter at filter.dart:58-67."
guards_checked: "Checked TrailFilterScreen UI (trail_filter_screen.dart:294-337), TrailSearchResult (global_search_models.dart:22-119), and MapTrailSearch (map_trail_search_provider.dart:51-58, 102-170). Subcategories are only rendered when their parent category is selected, so f.category always contains the parent whenever a subcategory is selected, breaking _matchesTrailSearchFilter during the 400ms search debounce/in-flight window or when widget.allTrails is passed. However, TrailFilterScreen has no offlineOnly control, TrailSearchResult has no offline flag (isLocal => false), and mapTrailSearchProvider already enforces offlineOnly server-side via offlineTrailIdsForMapSearch -> toFilterText()."
wrong_part: "Claim that _matchesTrailSearchFilter diverges on offlineOnly: TrailFilterScreen does not expose an offlineOnly toggle, TrailSearchResult carries no downloaded-trail flag, and mapTrailSearchProvider already applies offlineOnly on the server."
reason: "Category/subcategory filtering in _matchesTrailSearchFilter genuinely ignores subcategory narrowing whenever a parent category is also selected, causing stale live counts on the Apply button before the server search resolves (or in allTrails tests). Downgraded to medium because mapTrailSearchProvider re-queries Meilisearch with toFilterText() and offlineOnly is not controlled on this screen."
verified_removable_lines: 0
```

```yaml
id: TRAIL-03
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/trail/trail_quick_filter_bar.dart:551-568)"
proof_check: "Read app/lib/components/trail/trail_quick_filter_bar.dart:518-630, 1117-1124 -> _showElevationSheet renders l10n.distance at line 555 as the sheet title while lines 566 and 595 render elevation_gain and elevation_loss sliders and line 1118 labels the chip l10n.elevation_gain."
guards_checked: "Checked TrailQuickFilterBar callers (library_trail_list.dart:218, profile_trail_map_screen.dart:924, profile_trail_screen.dart:113) and ARB keys (app_en.arb:146-148 has elevation_gain/elevation_loss). Sliders still mutate elevationGainMin/Max and elevationLossMin/Max correctly; only the modal header text is wrong."
wrong_part: ""
reason: "Copy-paste bug from _showDistanceSheet leaves 'Distance' as the modal header for the Elevation filter sheet in normal use. Medium rather than high because filtering behavior and slider values remain intact."
verified_removable_lines: 0
```

```yaml
id: TRAIL-04
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/tour_done_screen.dart:58, 104, 464-466, 629-632)"
proof_check: "Read tour_done_screen.dart:56-127, 319-347, 460-477, 624-640 and tour_peak.dart:85-101 -> initState parses GPX via parseGpxSafely in _parseTrackPoints(), then _resolvePeak() calls findTourPeakForGpxData which re-parses the same XML; _resolveAutoMatch() calls store.box<TrailEntity>().getAll() and parseGpxSafely per overlapping candidate on the UI isolate; _onAddPhotos() and _scanHighlightProposals() each call readAsBytesSync() and extractTourPhotoExif() (readExifFromBytes) on the UI isolate."
guards_checked: "Checked bounding-box prefilter at tour_done_screen.dart:88-102 (skips non-overlapping GPX parsing, but getAll() still materializes all TrailEntity rows including gpxData on the UI isolate) and extractTourPhotoExif at photo_window.dart:152-185 (async wrapper around in-isolate readExifFromBytes)."
wrong_part: ""
reason: "Confirmed UI-isolate DB table load, duplicate GPX XML parsing, and duplicate synchronous file reads + EXIF parsing on TourDoneScreen. Medium rather than high as it is a screen-entry/photo-pick jank issue rather than per-GPS-fix O(n) work or a functional bug."
verified_removable_lines: 0
```

```yaml
id: TRAIL-05
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/trail_detail_map_screen.dart:331-338, 356-363)"
proof_check: "Read trail_detail_map_screen.dart:134-152, 176-193, 331-380 and trail_view_layer.dart:220-245 -> flyover frames and scrub callbacks call setState(), rebuilding _buildMap(), which schedules _syncTrailViewLayer via addPostFrameCallback on every build when _showTrailView is true; map onTap calls buildRawTrackPoints(gpx) synchronously on every tap."
guards_checked: "Checked TrailViewLayer.update (trail_view_layer.dart:230-245): it compares built GeoJSON strings against _lastPointsJson/_lastSegmentsJson and skips native style.updateGeoJsonSource when unchanged, preventing redundant MapLibre native calls, but buildPointsGeoJson and buildSegmentsGeoJson (full GPX walk + JSON encode) still execute on every flyover frame."
wrong_part: ""
reason: "Every build while TrailView is active schedules GeoJSON reconstruction and GPX segment slicing on the UI isolate, and every map tap re-walks GPX via buildRawTrackPoints. Downgraded to medium because TrailViewLayer.update guards native MapLibre updates and the work only occurs when TrailView is toggled on or the map is tapped."
verified_removable_lines: 0
```

```yaml
id: TRAIL-06
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:20-21, 157-163; app/lib/routes/tour_done_screen.dart:488-492)"
proof_check: "git grep -n --untracked -w 'titleController' -- app/lib/components/tour/post_tour_highlight_wizard_sheet.dart -> lines 20, 26, 30, 157 (constructed with '', disposed, and read, never attached to a TextFormField). Read tour_done_screen.dart:486-498, 1137-1213 and trail_highlights_repository.dart:546-605, 909-915."
guards_checked: "Checked _isNavigatedTrail gating in tour_done_screen.dart:1137 (the highlights card is shown for free hikes too) and _shouldQueueOfflineError in trail_highlights_repository.dart:1095-1103 (4xx errors are not queued online, and syncPending drops items that fail with permanent 4xx on replay)."
wrong_part: ""
reason: "Verified behavior bug hit in normal use: titleController is dead UI state so highlight titles can never be edited, and for free hikes (_effectiveOriginalTrailId == null) TourDoneScreen passes localId as trailId to POST /trail/<id>/highlights, causing immediate 4xx failure online or silent drop on offline outbox replay."
verified_removable_lines: 0
```

```yaml
id: TRAIL-07
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/trail_create_screen.dart:1344-1345, 1380-1391)"
proof_check: "git grep -n --untracked -w '_originalTrail' -- app/lib/routes/trail_create_screen.dart -> initialized at line 94 to widget.trail and updated only on save/conflict resolution (lines 952, 1140, 1160, 1321), never when build() mutates trail at lines 1381 or 1390."
guards_checked: "Checked PopScope (line 1396) and AppBar back button (line 1405): both gate discard confirmation on _hasUnsavedChanges (trail != _originalTrail || _formKey.currentState?.isDirty == true). Opening a categoryless/GPX-imported trail or a new trail whose public flag differs from settings.privacy?.trails immediately desyncs trail from _originalTrail."
wrong_part: ""
reason: "Desynced redundant state (_originalTrail vs trail) causes untouched trails to report unsaved changes and prompt confirmDiscardTrail on Back. Calibrated to medium per rubric (desyncing redundant state with concrete trigger)."
verified_removable_lines: 0
```

```yaml
id: TRAIL-08
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/util/gpx/watch_gpx_exporter.dart:303-314; app/lib/components/trail/trail_panel.dart:590-592)"
proof_check: "Read watch_gpx_exporter.dart:292-397 and trail_panel.dart:573-607; git grep -n --untracked -w 'rtes' -- app/lib confirms trail_stats_row.dart, trail_time_card.dart, and trail_panel.dart:74 fall back to gpx.rtes whereas buildWatchGpxXml only reads source.trks."
guards_checked: "Checked WatchGpxExporter.exportAndShare callers (only trail_panel.dart:591 in app/lib): it does not await the Future, pass localeCode, or catch errors, and buildWatchGpxXml serializes XML synchronously via GpxWriter().asString(out, pretty: true)."
wrong_part: ""
reason: "Verified behavior bug hit in normal use: exporting a planned <rte>-only trail from TrailPanel produces a GPX file with an empty <trkseg>, runs XML serialization on the UI isolate, omits localeCode, and drops async errors without user feedback."
verified_removable_lines: 0
```

```yaml
id: TRAIL-09
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/trail_create_screen.dart:481, 843, 1572)"
proof_check: "wc -l app/lib/routes/trail_create_screen.dart -> 1934 lines."
guards_checked: "Inspected file structure at lines 81-120, 481-510, 843-870, 1344-1410, 1572-1600 confirming mixed responsibilities (map/sheet UI, form widget, EXIF waypoint creation, local/network/outbox/conflict save logic)."
wrong_part: ""
reason: "Confirmed 1934-line god file mixing UI, waypoint CRUD, and multi-path save/conflict orchestration along clear extraction seams."
verified_removable_lines: 0
```

```yaml
id: TRAIL-10
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/trail_live_service.dart:38, 134, 310)"
proof_check: "wc -l app/lib/services/trail_live_service.dart -> 1611 lines."
guards_checked: "Inspected LiveDeviceTokenStore (line 38), SosLocalNotificationHelper (line 134), MySosServerEntry / SOS closure tracking, and TrailLiveService REST/SSE/group client (lines 310-1611)."
wrong_part: ""
reason: "Confirmed 1611-line god file combining token persistence, local SOS notification helpers, SOS closure tracking, and live/group REST+SSE client."
verified_removable_lines: 0
```

```yaml
id: TRAIL-11
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/trail/elevation_profile.dart:41, 1050, 1133)"
proof_check: "wc -l app/lib/components/trail/elevation_profile.dart -> 1309 lines."
guards_checked: "Inspected ElevationProfile widget (lines 41-862) and top-level GPX track math functions buildRawTrackPoints / buildElevationTrackPoints (lines 1050-1309)."
wrong_part: ""
reason: "Confirmed 1309-line god file bundling pure GPX track math/smoothing/simplification utilities alongside the fl_chart widget."
verified_removable_lines: 0
```

```yaml
id: TRAIL-12
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/tour_done_screen.dart:47, 167, 898)"
proof_check: "wc -l app/lib/routes/tour_done_screen.dart -> 1265 lines."
guards_checked: "Inspected tourAutoMatchProvider (lines 47-129), TourDoneScreen coordinator/state (lines 167-897), and post-tour banner/card UI (lines 898-1265)."
wrong_part: ""
reason: "Confirmed 1265-line god file combining ObjectBox auto-match loading, crop/EXIF/highlight orchestration, and post-tour UI."
verified_removable_lines: 0
```

```yaml
id: TRAIL-13
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/trail_highlights_repository.dart:183, 872, 1035; app/lib/components/trail/trail_quick_filter_bar.dart:92, 194, 437, 518, 634, 721, 812)"
proof_check: "wc -l app/lib/services/trail_highlights_repository.dart app/lib/components/trail/trail_quick_filter_bar.dart -> 1246 and 1158 lines respectively; git grep -n --untracked 'void _show.*Sheet' -- app/lib/components/trail/trail_quick_filter_bar.dart lists all 7 sheet methods."
guards_checked: "Verified _showSortSheet + 6 filter sheets duplicate DraggableScrollableSheet/Consumer/header boilerplate (even harboring the TRAIL-03 copy-paste header bug) and TrailHighlightsRepository mixes outbox JSON serialization/replay with HTTP/cache logic."
wrong_part: ""
reason: "Confirmed two god files >1150 lines with clear extraction seams (outbox store and shared quick-filter sheet wrapper)."
verified_removable_lines: 0
```

```yaml
id: TRAIL-14
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/trail/page/trail_getting_there_card.dart:129-130, 177-189)"
proof_check: "Read trail_getting_there_card.dart:82-225, 461-466 and trailhead_street_preview_strip.dart:27-64 -> when hasTrain/hasParking/massif are false/null, build() returns strip directly, then switches to Container -> Column -> strip once _hasStreetPhotos becomes true, unmounting/remounting TrailheadStreetPreviewStrip."
guards_checked: "Checked for GlobalKey on strip (none) and error handling in _startMassifDownload (only InsufficientMassifDiskSpaceException shows a SnackBar; other exceptions hit catch (_) {} at lines 129-130). Lines 208-224 run estimateMassifPack and isMassifReadyOffline inside build()."
wrong_part: ""
reason: "Changing tree depth without a GlobalKey remounts TrailheadStreetPreviewStrip and triggers a duplicate /live/street-preview HTTP call when street photos arrive on trails without train/parking/massif; download errors are silently swallowed and massif estimation runs in build()."
verified_removable_lines: 0
```

```yaml
id: TRAIL-15
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/trail_highlights_repository.dart:1062-1065; app/lib/services/trail_live_service.dart:535-536, 1387-1395)"
proof_check: "Read trail_highlights_repository.dart:292-333, 1035-1093; trail_nearby_places_service.dart:805-916; trail_live_service.dart:535-536, 1279-1395; git grep -n --untracked -w '_cachedGroupSessions' -- app/lib/services/trail_live_service.dart -> only writes/reads, no remove()."
guards_checked: "Checked _writeTrailCache (highlights_repository) and _writeCacheAtomic (nearby_places_service): both write into ApplicationSupportDirectory with no file count cap or LRU/TTL pruning; loadCachedInBounds reads and jsonDecodes every .json file sequentially; leaveGroup posts /leave without evicting _cachedGroupSessions[normalized]."
wrong_part: ""
reason: "Confirmed unbounded disk caches in ApplicationSupportDirectory, sequential full-directory JSON decode in loadCachedInBounds, and unreleased entries in _cachedGroupSessions on leaveGroup."
verified_removable_lines: 0
```

```yaml
id: TRAIL-16
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/trail/trail_panel.dart:243-245, 267-269 [collapsed whitespace]; app/lib/components/trail/page/trail_stats_row.dart:408-410)"
proof_check: "Read trail_panel.dart:216-271, trail_stats_row.dart:400-416, elevation_profile.dart:195-205, tour_done_screen.dart:256-287 & 1025-1028, hike_recap_card.dart:117-136 & 212-222, trail_salvamont_card.dart:171-185."
guards_checked: "Checked ElevationProfileState (elevation_profile.dart:101-125): it caches _rawPoints/_points in initState/didUpdateWidget, but line 202 still calls computeTrailMetrics(widget.gpx) inside build() when widget.trail == null and activeScrub == null. TrailPanel calls computeDualDifficulty in build() and renders TrailStatsRow which calls it a second time. HikeRecapData.privacySafeSimplifiedTrack and resolvedMassifName are uncached getters called in build()."
wrong_part: ""
reason: "All six widgets execute unmemoized GPX/track/metric/calorie/Salvamont computations inside build() on rebuilds."
verified_removable_lines: 0
```
