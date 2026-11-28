# Adversarial Verification — Batch 05 (`MAP-03` .. `MAP-17`)

```yaml
id: MAP-03
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/services/massif_offline_pack_service.dart:829-860, app/lib/components/trail/page/trail_getting_there_card.dart:118-122)"
proof_check: "git grep -n --untracked -w 'startVectorDownload' -- app/lib web db plugins scripts -> 12 hits (only production callers are tile_repository_provider.dart:88, tile_repository_manager.dart:247, and massif_offline_pack_service.dart:702,830); downloadRegionVector has 0 production callers; downloadVector is used by settings_offline_regions_screen.dart and trail_download_state_provider.dart"
guards_checked: "Checked TileRepositoryManager.startVectorDownload/startDemDownload (app/lib/services/tile_repository_manager.dart:267-443), TileRepositoryStatus (app/lib/provider/region/tile_repository_provider.dart:61-215), SettingsOfflineRegionsScreen._downloadMassif (1414-1436), and TrailGettingThereCard._startMassifDownload (103-122). Neither production MassifOfflinePackService caller passes downloadRegionVector/downloadRegionDem, startVectorDownload/startDemDownload accept no CancelToken (creating internal tokens only), onProgress is never passed, and TrailGettingThereCard never invalidates regionListNotifierProvider."
wrong_part: ""
reason: "Verified behavior bug in normal use: cancelling a massif pack download during a multi-MB region download cannot cancel the underlying Dio transfer (it keeps running in the background while UI resets), region download progress is never surfaced, TileRepositoryStatus state/notifications/re-entry guard are bypassed, and TrailGettingThereCard leaves regionListNotifierProvider stale after completion so the pack still appears un-downloaded."
verified_removable_lines: 0
```

```yaml
id: MAP-04
verdict: PARTLY
verified_severity: medium
quote_check: "PASS (app/lib/routes/settings_offline_regions_screen.dart:1477-1480,1556-1571)"
proof_check: "git grep -n --untracked -w 'estimateMassifPack' -- app/lib web db plugins scripts -> 10 hits (production call sites: trail_getting_there_card.dart:212, settings_offline_regions_screen.dart:1558, massif_offline_pack_service.dart:785)"
guards_checked: "Checked ListView.separated in settings_offline_regions_screen.dart:1550-1574 and massif_offline_pack_service.dart:135-169,479-589. ListView.separated builds lazily only for visible horizontal viewport cards (~2-4 cards), not all 32 cards at once. However, every visible card's itemBuilder calls both estimateMassifPack and isMassifReadyOffline, each scanning all trails via resolveMassifForTrail (32 massifs with _stripDiacritics, RegExp split, and haversine) and all regions on every rebuild (including search typing and progress ticks)."
wrong_part: "Recomputes for 'all 32 cards on every build' — ListView.separated lazily invokes itemBuilder only for visible cards in the horizontal viewport, not all 32."
reason: "Per-visible-card double recomputation of trailsForMassif and overlappingRegionsForMassif inside itemBuilder causes avoidable CPU work on every progress tick and search keystroke, though lazy ListView rendering bounds it to visible cards rather than all 32."
verified_removable_lines: 0
```

```yaml
id: MAP-05
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/settings_offline_regions_map_screen.dart:75-83,172-176)"
proof_check: "git grep -n --untracked -w '_polygonAdded' -- app/lib web db plugins scripts -> 3 hits (lines 39, 76, 83 in settings_offline_regions_map_screen.dart)"
guards_checked: "Checked TrailCollectionMap._swapStyle (app/lib/components/base/trail_collection_map.dart:118-139): theme/style changes call controller.setStyle(json), which drops native runtime sources/layers and fires onStyleLoaded(style) again. Nothing in SettingsOfflineRegionsMapScreen resets _polygonAdded."
wrong_part: ""
reason: "When the theme or map style reloads while viewing SettingsOfflineRegionsMapScreen, onStyleLoaded invokes _maybeDrawPolygon() which immediately exits on `if (_polygonAdded) return;`, silently dropping the region boundary polygon."
verified_removable_lines: 0
```

```yaml
id: MAP-06
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/routes/map_screen.dart:142-155, app/lib/components/map/trail_layer.dart:229-234)"
proof_check: "git grep -n --untracked -w '_syncSelectedLine' -- app/lib web db plugins scripts -> 9 hits (1 definition + 8 call sites in map_screen.dart); git grep -n --untracked 'updateGeoJsonSource' -- app/lib -> 15 hits confirming StyleController.updateGeoJsonSource is available and used elsewhere"
guards_checked: "Checked TrailLayer.remove (trail_layer.dart:155-169) and addPoints (90-148). remove() deliberately leaves _kTrailArrowImageId registered on the style, yet addPoints() -> _addArrowSymbolLayer() unconditionally re-calls style.addImageFromIconData and recreates the source and 3 layers on every trail selection."
wrong_part: ""
reason: "Only runs on discrete trail-selection/deselection taps rather than per-frame or per-GPS-fix, so impact is minor platform-channel churn and brief line flicker rather than a major bottleneck; clean simplification via updateGeoJsonSource."
verified_removable_lines: 0
```

```yaml
id: MAP-07
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/map_screen.dart:627,695-716,1029-1030)"
proof_check: "git grep -n --untracked -w 'buildUnclusteredTrailMarkers' -- app/lib web db plugins scripts -> 3 hits (trail_markers.dart:25, map_screen.dart:695, profile_trail_map_screen.dart:559)"
guards_checked: "Checked _kMaxUnclusteredMarkers = 60 cap in trail_markers.dart:17 and TrailCollectionMap unmounting when isNavHibernating is true (map_screen.dart:767). While the controller reset aligns with the unmount, mutating State fields directly in build() and running _markerLookupTrails (calling TrailSearchResult.mock().copyWith and scanning categories/subcategories) + building up to 60 ml.Marker widgets on every unrelated MapScreen rebuild is unguarded."
wrong_part: ""
reason: "Unrelated rebuilds (trail tap, 3D toggle, group/SOS updates) re-synthesize missing trail lookup entries and reconstruct up to 60 WidgetLayer markers, while build() directly mutates controller/sheet fields instead of using ref.listen."
verified_removable_lines: 0
```

```yaml
id: MAP-08
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/tile_proxy_server.dart:169-177,250-259,740-744)"
proof_check: "git grep -n --untracked -w 'resolveRegionForTile' -- app/lib web db plugins scripts -> 13 hits (production call only at tile_proxy_server.dart:250); git grep -n --untracked 'TileProxyServer' -- app/lib -> no cache-invalidation calls from TileRepositoryManager or TileRepositoryStatus"
guards_checked: "Checked _regionCacheTtl = Duration(seconds: 5) (tile_proxy_server.dart:70), which avoids per-tile ObjectBox queries, though resolveRegionForTile still iterates/allocates/sorts the cached region list per tile request. _ArchiveCache.forPath calls synchronous File(path).existsSync() per tile request and has no invalidation hook when an archive is updated at the same path (serving the stale open PmTilesArchive handle). _serve()'s catchError writes response.statusCode without checking if headers were already sent, and _downloadAndWriteThrough / _resolveDemTemplate instantiate un-timed-out HttpClient per request."
wrong_part: ""
reason: "Lack of archive/region cache invalidation can serve stale tiles after an in-place region update, existsSync runs synchronously on the UI isolate per tile, and catchError can throw an uncaught StateError if a client disconnects after headers are written."
verified_removable_lines: 0
```

```yaml
id: MAP-09
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/massif_offline_pack_service.dart:417-418,910-914, app/lib/routes/settings_offline_regions_screen.dart:661-675)"
proof_check: "git grep -n --untracked -w 'downloadHighlights' -- app/lib app/test -> 6 hits, all inside massif_offline_pack_service.dart (0 callers in production or tests); offlineIncludeHighlights is toggled in settings_offline_regions_screen.dart and persisted in SmartOutdoorPrefsStore"
guards_checked: "Checked all MassifOfflinePackService instantiations (settings_offline_regions_screen.dart:1414,1478, trail_getting_there_card.dart:103,209, massif_offline_pack_service.dart:1092) and _estimateTrailBytes (massif_offline_pack_service.dart:440-442). None pass downloadHighlights."
wrong_part: ""
reason: "Toggling offlineIncludeHighlights in Settings persists the preference and alters the displayed MB estimate by 24 KB/trail, but downloadHighlights is never wired in production so no highlights are ever downloaded."
verified_removable_lines: 13
```

```yaml
id: MAP-10
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/massif_offline_pack_service.dart:222-228,595,647)"
proof_check: "git grep -n --untracked -w 'syncMassifDelta' -- app/lib app/test -> 3 hits (definition + massif_delta_sync_test.dart); git grep -n --untracked -w 'computeMassifDeltaPlan' -- app/lib app/test -> 5 hits (service + massif_delta_sync_test.dart); git grep -n --untracked -w 'MassifDeltaPlan' -- app/lib app/test -> 6 hits all inside massif_offline_pack_service.dart"
guards_checked: "Checked settings_offline_regions_screen.dart, which calls TileRepositoryManager.updateAllOutdatedRegions rather than syncMassifDelta. Unit-tested in app/test/services/massif_delta_sync_test.dart."
wrong_part: ""
reason: "MassifDeltaPlan, computeMassifDeltaPlan, and syncMassifDelta have zero production callers and are exercised only by massif_delta_sync_test.dart; marked 0 removable lines as test-only pending UI wiring."
verified_removable_lines: 0
```

```yaml
id: MAP-11
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/provider/map_style_json_provider.dart:147-156, app/lib/util/map/terrain_3d.dart:11,62-89)"
proof_check: "git grep -n --untracked -w 'withTerrain' -- app/lib app/test -> 8 hits (only production call is map_style_json_provider.dart:150 inside `if (kTerrain3dSupported)`)"
guards_checked: "Checked Known Decision DI-13 (docs/superpowers/plans/2026-11-24-wave-i/00-contracts-and-decisions.md:35) and tests (terrain_3d_test.dart:70-89, trail_flyover_controller_test.dart:87-121). DI-13 intentionally sets kTerrain3dSupported = false while explicitly specifying `hillshade-exaggeration: 0.8` 2.5D fallback when kTerrain3dSupported == false. Yet map_style_json_provider.dart:147 wraps withTerrain(..., terrainSupported: kTerrain3dSupported) in `if (kTerrain3dSupported)`, making withTerrain unreachable in production even for its DI-13 fallback branch."
wrong_part: ""
reason: "Outer `if (kTerrain3dSupported)` guard in mapStyleJson makes withTerrain flag-dead in production and prevents the DI-13 2.5D hillshade-exaggeration fallback from applying when 3D mode is enabled."
verified_removable_lines: 0
```

```yaml
id: MAP-12
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/map/trail_flyover_controller.dart:33-38, app/lib/util/map/heading_math.dart:24-26)"
proof_check: "git grep -n --untracked -w 'lerpBearingShortestArc' -- app/lib web db plugins scripts -> 1 hit (trail_flyover_controller.dart:33)"
guards_checked: "Checked entire trail_flyover_controller.dart and app/test; zero callers anywhere, and heading_math.dart already provides lerpBearing."
wrong_part: ""
reason: "Unused helper function with zero production or test callers."
verified_removable_lines: 8
```

```yaml
id: MAP-13
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/tile_repository_manager.dart:280-292,381-393,512-520,559-566)"
proof_check: "git grep -n --untracked -w 'deleteArchivePartAndEtag' -- app/lib web db plugins scripts -> 9 hits (resumable_archive_downloader.dart + tile_repository_manager.dart:314,345,415,430)"
guards_checked: "Checked startVectorDownload (267-361) vs startDemDownload (368-443) and deleteRegion (507-526) vs deleteDemPackage (556-567). Only 2 copies inside the same file and no active behavioral drift between Vector and DEM paths."
wrong_part: ""
reason: "Substantial (~75 lines) duplicate download/disk-check/validation/cleanup lifecycle between Vector and DEM methods in TileRepositoryManager; downgraded from medium to low under §6 rubric since it is 2 copies in one file with no observed behavioral drift."
verified_removable_lines: 65
```

```yaml
id: MAP-14
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/settings_offline_regions_screen.dart:1329-1340, app/lib/components/trail/page/trail_getting_there_card.dart:209-223)"
proof_check: "git grep -n --untracked 'implements TrailDownloadService' -- app/lib web db plugins scripts -> 2 production stubs (trail_getting_there_card.dart:471, settings_offline_regions_screen.dart:1329) plus 3 test fakes"
guards_checked: "Checked TrailGettingThereCard (lines 103-114, 209-223) vs _MassifPacksSection (settings_offline_regions_screen.dart:1414-1436, 1477-1480, 1558-1571). TrailGettingThereCard omits `profile:` in estimateMassifPack/isMassifReadyOffline (defaulting to const OfflineDownloadProfile()), while downloadMassifPack loads SmartOutdoorPrefs asynchronously via _resolveProfile(null)."
wrong_part: ""
reason: "Duplicated _Noop*TrailDownloader stub and massif download orchestration across the two screens caused profile drift: TrailGettingThereCard estimates size and ready status with the hardcoded default profile while downloading with the user's saved SmartOutdoorPrefs profile."
verified_removable_lines: 40
```

```yaml
id: MAP-15
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/settings_offline_regions_screen.dart:1316-1327, app/lib/services/massif_offline_pack_service.dart:68-78)"
proof_check: "git grep -n --untracked 'replaceAll.*ă' -- app/lib web db plugins scripts -> 6 hits (multi_day_planner_screen.dart:116, settings_offline_regions_screen.dart:1320, massif_offline_pack_service.dart:71, rescue_coordinates.dart:79, watch_gpx_exporter.dart:36, trip_assistant_scorer.dart:674) plus _diacriticMap in train_access_sheet.dart:12-72 (7 total)"
guards_checked: "Checked rescue_coordinates.dart:77-96 (which also strips em/en dashes and non-ASCII) and train_access_sheet.dart:12-75 (which preserves case and strips other European accents); shared helper must retain those site-specific extras where needed."
wrong_part: ""
reason: "Romanian diacritic stripping is duplicated across 7 files in app/lib despite rescue_coordinates.dart already defining stripRomanianDiacritics."
verified_removable_lines: 42
```

```yaml
id: MAP-16
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/map/drop_pin_nearby_trails_sheet.dart:85-94, app/lib/components/map/selected_trail_map_card.dart:136-140)"
proof_check: "git grep -n --untracked -w 'trainAccessible' -- app/lib/components/map -> 6 hits (drop_pin_nearby_trails_sheet.dart:89, explore_quick_chips.dart:227,318, rail_station_layer.dart:132,149, selected_trail_map_card.dart:137)"
guards_checked: "Checked selected_trail_map_card.dart:136-140, rail_station_layer.dart:129-163, map_screen.dart:734-739, and drop_pin_nearby_trails_sheet.dart:85-108. SelectedTrailMapCard and rail_station_layer (x2) duplicate the exact 4-clause TrailSearchResult predicate; DropPinNearbyTrailsSheet operates on Trail and intentionally allows distance <= 3000m for its badge without needing station coordinates for routing."
wrong_part: ""
reason: "Small 4-clause train-station-coordinates predicate is duplicated 3 times across SelectedTrailMapCard and rail_station_layer (with map_screen.dart checking != 0 separately), while DropPinNearbyTrailsSheet uses a different distance-based rule for its Trail pill; downgraded to low as a minor duplication/consistency cleanup."
verified_removable_lines: 8
```

```yaml
id: MAP-17
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/tile_repository_manager.dart:24-35, app/lib/util/region/coverage.dart:24-38)"
proof_check: "git grep -n --untracked -w 'bboxesOverlap' -- app/lib web db plugins scripts -> 2 hits in coverage.dart (+ 5 in coverage_test.dart); git grep -n --untracked -w 'bboxOverlaps' -- app/lib web db plugins scripts -> 6 hits in tile_repository_manager.dart (+ 3 in tile_repository_manager_test.dart)"
guards_checked: "Checked algebraic equivalence (identical for all finite coordinates; bboxesOverlap additionally returns false on NaN whereas negated-disjoint bboxOverlaps returns true) and unit tests in tile_repository_manager_test.dart that call bboxOverlaps directly."
wrong_part: ""
reason: "Small 12-line AABB overlap helper duplicated between tile_repository_manager.dart and util/region/coverage.dart; 0 net removable lines if bboxOverlaps is kept as a @visibleForTesting delegating wrapper for existing tests."
verified_removable_lines: 0
```
