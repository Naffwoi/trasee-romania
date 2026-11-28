# Wave L Audit — F-MAP Findings

Scope: `app/lib/routes/map_screen.dart`, `app/lib/routes/settings_offline_regions_screen.dart`, `app/lib/routes/settings_offline_regions_map_screen.dart`, `app/lib/components/map/**`, `app/lib/components/base/**`, `app/lib/util/map/**`, `app/lib/util/region/**`, `app/lib/services/{tile_proxy_server,tile_proxy_identity,tile_repository_manager,map_source_persistence,trail_download_service,massif_offline_pack_service,resumable_archive_downloader,download_notification_service}.dart`, `app/lib/provider/map_*`, `app/lib/provider/region/**`.

---

```yaml
id: MAP-01
lens: L5
title: "TrailMap.build synchronously decodes/encodes ~270 KB style JSON three times on every rebuild"
where:
  - "app/lib/components/base/trail_map.dart:109-149"
  - "app/lib/components/base/trail_map.dart:293-299"
  - "app/lib/util/region/proxy_style_rewriter.dart:41-55"
  - "app/lib/routes/trail_detail_map_screen.dart:347-351"
quote: |
  // app/lib/components/base/trail_map.dart:109-115, 134-149
      final baseAsync = ref.watch(mapStyleJsonProvider);
      final baseJson = baseAsync.value;
      final error = baseAsync.error;

      final composed = _composeStyle(baseJson);
      if (composed != null) _lastStyleJson = composed;
      final styleJson = _lastStyleJson;
  ...
    String? _composeStyle(String? baseJson) {
      if (baseJson == null) return null;
      try {
        final decoded = jsonDecode(baseJson) as Map<String, dynamic>;
        final offlineStyle = rewriteStyleForProxy(
          decoded,
          proxyBaseUrl: ref.read(tileProxyBaseUrlProvider),
          dark:
              effectiveBrightness(ref.read(themeModeProvider)) == Brightness.dark,
        );
        return jsonEncode(offlineStyle);

  // app/lib/components/base/trail_map.dart:298
            extraAttributions: overlayAttributionsFromStyleJson(styleJson),

  // app/lib/util/region/proxy_style_rewriter.dart:54
    final out = jsonDecode(jsonEncode(style)) as Map<String, dynamic>;
proof:
  - cmd: "git grep -n --untracked -w 'TrailMap' -- app/lib/routes/trail_detail_map_screen.dart"
    out: |
      app/lib/routes/trail_detail_map_screen.dart:347:              child: TrailMap(
checked:
  - "app/lib/components/base/trail_map.dart"
  - "app/lib/util/region/proxy_style_rewriter.dart"
  - "app/lib/util/map/overlay_style_diff.dart"
  - "app/lib/routes/trail_detail_map_screen.dart"
cost: "Every parent rebuild of TrailMap — including every 60 fps elevation-profile scrub tick in TrailDetailMapScreen (which passes elevationMarkerPosition) or waypoint selection — synchronously runs 3 jsonDecode calls and 2 jsonEncode calls on the ~270 KB MapLibre style JSON on the UI isolate."
fix: "Cache the rewritten styleJson and parsed overlayAttributions in _TrailMapState keyed by (identical/equality of baseJson, proxyBaseUrl, brightness), only recomputing inside a memoized helper or ref.listen when inputs change, and pass a flag/mutate-in-place option to rewriteStyleForProxy so it does not double-serialize an already freshly decoded Map."
effort: S
severity: high
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-02
lens: L4
title: "RouteSegmentLayer.update skips re-adding source and layers on a new StyleController after style swap"
where:
  - "app/lib/components/map/route_segment_layer.dart:63-85"
  - "app/lib/components/map/route_segment_layer.dart:215-225"
  - "app/lib/routes/route_planner_screen.dart:882-892"
quote: |
  // app/lib/components/map/route_segment_layer.dart:63-85, 218-225
      final shown =
          _added &&
          identical(style, _style) &&
          _segments != null &&
          _data != null;
      ...
      if (!_added) {
        await style.addSource(ml.GeoJsonSource(id: sourceId, data: data));
        ...
      }
      ...
      try {
        await style.updateGeoJsonSource(id: sourceId, data: data);
      } catch (_) {
        _forget();
        rethrow;
      }

  // app/lib/routes/route_planner_screen.dart:882-891
    void _onStyleLoaded(ml.StyleController style) {
      ...
      _resolvedStyle = style;
      _segmentLayer
          .update(style, ref.read(routeAnchorsProvider).segments)
          .ignore();
proof:
  - cmd: "git grep -n --untracked -w 'RouteSegmentLayer' -- app/lib"
    out: |
      app/lib/components/map/route_segment_layer.dart:14:class RouteSegmentLayer {
      app/lib/components/map/route_segment_layer.dart:15:  RouteSegmentLayer({
      app/lib/routes/route_planner_screen.dart:112:  final _segmentLayer = RouteSegmentLayer();
checked:
  - "app/lib/components/map/route_segment_layer.dart"
  - "app/lib/routes/route_planner_screen.dart"
  - "app/lib/components/map/trail_view_layer.dart"
cost: "When the user toggles theme or map overlay in RoutePlannerScreen, MapLibre fires onStyleLoaded with a new StyleController that has no route-segments source/layers; RouteSegmentLayer.update sees _added == true, skips addSource/addLayer, calls updateGeoJsonSource on a nonexistent source, throws (swallowed by .ignore()), and all planned route lines disappear."
fix: "Change `if (!_added)` at route_segment_layer.dart:84 to `if (!_added || !identical(style, _style))` (matching TrailViewLayer.update at trail_view_layer.dart:240-247) so any fresh StyleController re-adds the source and six layers."
effort: S
severity: high
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-03
lens: L4
title: "MassifOfflinePackService bypasses TileRepositoryStatus and drops cancelToken/progress for region archives"
where:
  - "app/lib/services/massif_offline_pack_service.dart:829-863"
  - "app/lib/services/tile_repository_manager.dart:267-305"
  - "app/lib/routes/settings_offline_regions_screen.dart:1414-1436"
  - "app/lib/components/trail/page/trail_getting_there_card.dart:103-122"
quote: |
  // app/lib/services/massif_offline_pack_service.dart:829-863
      final vectorDownloader =
          downloadRegionVector ?? tileRepositoryManager?.startVectorDownload;
      final demDownloader =
          downloadRegionDem ?? tileRepositoryManager?.startDemDownload;

      for (final region in overlapping) {
        if (sharedToken.isCancelled) {
          ...
          return;
        }
        final vectorDone =
            region.vectorPackage.target?.status == PackageStatus.downloaded;
        if (!vectorDone && region.vectorUrl != null && vectorDownloader != null) {
          await vectorDownloader(region.path);
          bytesDone += region.vectorSize ?? _defaultFallbackVectorBytes;
        }
        if (sharedToken.isCancelled) return;
        final demDone =
            region.demPackage.target?.status == PackageStatus.downloaded;
        if (effectiveProfile.includeDem &&
            !demDone &&
            region.demUrl != null &&
            demDownloader != null) {
          await demDownloader(region.path);

  // app/lib/components/trail/page/trail_getting_there_card.dart:118-122
        if (mounted) {
          try {
            ref.invalidate(trailLibraryProvider);
          } catch (_) {}
        }
proof:
  - cmd: "git grep -n --untracked -w 'startVectorDownload' -- app/lib"
    out: |
      app/lib/provider/region/tile_repository_provider.dart:88:        .startVectorDownload(
      app/lib/services/massif_offline_pack_service.dart:702:        downloadRegionVector ?? tileRepositoryManager?.startVectorDownload;
      app/lib/services/massif_offline_pack_service.dart:830:        downloadRegionVector ?? tileRepositoryManager?.startVectorDownload;
      app/lib/services/tile_repository_manager.dart:247:        (String path) => startVectorDownload(path);
      app/lib/services/tile_repository_manager.dart:267:  Future<void> startVectorDownload(
checked:
  - "app/lib/services/massif_offline_pack_service.dart"
  - "app/lib/services/tile_repository_manager.dart"
  - "app/lib/provider/region/tile_repository_provider.dart"
  - "app/lib/routes/settings_offline_regions_screen.dart"
  - "app/lib/components/trail/page/trail_getting_there_card.dart"
cost: "Three coupled defects: (1) TileRepositoryManager.startVectorDownload/startDemDownload mint an internal CancelToken and MassifOfflinePackService does not forward cancelToken or onProgress, so tapping Cancel on a massif pack leaves an in-flight multi-MB .pmtiles transfer running to completion with frozen progress; (2) bypassing TileRepositoryStatus leaves tileRepositoryStatusProvider empty so tapping the same region in the list starts a concurrent second download writing to the same .part file; (3) TrailGettingThereCard never invalidates regionListNotifierProvider after massif download."
fix: "Pass RegionArchiveDownloader callbacks backed by tileRepositoryStatusProvider.notifier.downloadVector/downloadDem (or thread CancelToken + onProgress through TileRepositoryManager + TileRepositoryStatus), hook cancellation into cancelVector/cancelDem for the active region, and invalidate regionListNotifierProvider in TrailGettingThereCard."
effort: M
severity: high
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-04
lens: L5
title: "MassifPacksSection recomputes massif estimates and trail/region matches for all 32 cards on every build"
where:
  - "app/lib/routes/settings_offline_regions_screen.dart:1475-1481"
  - "app/lib/routes/settings_offline_regions_screen.dart:1556-1573"
  - "app/lib/services/massif_offline_pack_service.dart:135-169"
  - "app/lib/services/massif_offline_pack_service.dart:479-589"
quote: |
  // app/lib/routes/settings_offline_regions_screen.dart:1477-1480, 1556-1571
      const estimatorService = _NoopMassifTrailDownloader();
      final estimator = MassifOfflinePackService(
        trailDownloadService: estimatorService,
      );
  ...
                  itemBuilder: (context, index) {
                    final massif = filteredMassifs[index];
                    final estimate = estimator.estimateMassifPack(
                      massif: massif,
                      trails: trails,
                      regions: widget.regions,
                      alreadyDownloadedTrailIds: downloadedIds,
                      profile: widget.profile,
                    );
                    final isReady = estimator.isMassifReadyOffline(
                      massif: massif,
                      trails: trails,
                      downloadedTrailIds: downloadedIds,
                      regions: widget.regions,
                      profile: widget.profile,
                    );
proof:
  - cmd: "git grep -n --untracked -w 'estimateMassifPack' -- app/lib"
    out: |
      app/lib/components/trail/page/trail_getting_there_card.dart:212:      massifEstimate = estimator.estimateMassifPack(
      app/lib/routes/settings_offline_regions_screen.dart:1558:                  final estimate = estimator.estimateMassifPack(
      app/lib/services/massif_offline_pack_service.dart:542:  MassifPackEstimate estimateMassifPack({
checked:
  - "app/lib/routes/settings_offline_regions_screen.dart"
  - "app/lib/services/massif_offline_pack_service.dart"
cost: "Every rebuild of _MassifPacksSection (including every search keystroke and every massif download progress tick) invokes estimateMassifPack + isMassifReadyOffline per visible card, each scanning all trails via resolveMassifForTrail (RegExp split + diacritic stripping + Haversine) and all regions twice (up to 64 full passes across trails and regions per frame)."
fix: "Pre-index trails-by-massif once when (trails, massifs) identity changes, and memoize per-massif (estimate, isReady) keyed by (trails, regions, downloadedIds, profile) rather than recomputing inside itemBuilder."
effort: M
severity: high
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-05
lens: L4
title: "SettingsOfflineRegionsMapScreen never resets _polygonAdded on style reload, dropping region outline on theme change"
where:
  - "app/lib/routes/settings_offline_regions_map_screen.dart:75-84"
  - "app/lib/routes/settings_offline_regions_map_screen.dart:170-177"
quote: |
  // app/lib/routes/settings_offline_regions_map_screen.dart:75-84
    Future<void> _maybeDrawPolygon() async {
      if (_polygonAdded) return;
      final style = _style;
      if (style == null) return;

      final geometry = ref.read(regionGeometryProvider(widget.path)).value;
      if (geometry == null) return;

      _polygonAdded = true;

  // app/lib/routes/settings_offline_regions_map_screen.dart:172-176
          onStyleLoaded: (style) {
            _style = style;
            _fitToBbox();
            _maybeDrawPolygon();
          },
proof:
  - cmd: "git grep -n --untracked '_polygonAdded' -- app/lib"
    out: |
      app/lib/routes/settings_offline_regions_map_screen.dart:39:  bool _polygonAdded = false;
      app/lib/routes/settings_offline_regions_map_screen.dart:76:    if (_polygonAdded) return;
      app/lib/routes/settings_offline_regions_map_screen.dart:83:    _polygonAdded = true;
checked:
  - "app/lib/routes/settings_offline_regions_map_screen.dart"
  - "app/lib/components/base/trail_collection_map.dart"
cost: "A theme toggle (or style reload) calls controller.setStyle(json), which drops all custom sources/layers and invokes onStyleLoaded with a new StyleController; because _polygonAdded remains true, _maybeDrawPolygon() returns immediately and the region boundary fill/line disappears."
fix: "Track `ml.StyleController? _polygonStyle` instead of `bool _polygonAdded` (or reset `_polygonAdded = false` whenever `!identical(style, _style)` inside `onStyleLoaded` before calling `_maybeDrawPolygon()`)."
effort: S
severity: medium
confidence: verified
uncommitted: no
```

```yaml
id: MAP-06
lens: L5
title: "MapScreen._syncSelectedLine removes and re-adds 3 layers, source, and arrow icon instead of updateGeoJsonSource"
where:
  - "app/lib/routes/map_screen.dart:142-156"
  - "app/lib/components/map/trail_layer.dart:90-169"
  - "app/lib/components/map/trail_layer.dart:217-254"
quote: |
  // app/lib/routes/map_screen.dart:142-155
    void _syncSelectedLine() {
      final style = _style;
      if (style == null) return;
      final pts = _selectedPolyline;
      _lineSync = _lineSync.then((_) async {
        if (!mounted || !identical(_style, style)) return;
        await _exploreTrailLayer.remove(style);
        if (!mounted || !identical(_style, style)) return;
        if (pts != null && pts.length >= 2 && identical(_selectedPolyline, pts)) {
          await _exploreTrailLayer.addPoints(style, pts);
        }
      })

  // app/lib/components/map/trail_layer.dart:229-234
      await style.addImageFromIconData(
        id: _kTrailArrowImageId,
        iconData: Icons.arrow_right,
        size: 32,
        color: Colors.white,
      );
proof:
  - cmd: "git grep -n --untracked -w '_syncSelectedLine' -- app/lib"
    out: |
      app/lib/routes/map_screen.dart:142:  void _syncSelectedLine() {
      app/lib/routes/map_screen.dart:421:    _syncSelectedLine();
      app/lib/routes/map_screen.dart:455:      _syncSelectedLine();
      app/lib/routes/map_screen.dart:670:      _syncSelectedLine();
      app/lib/routes/map_screen.dart:791:                _syncSelectedLine();
      app/lib/routes/map_screen.dart:881:                        _syncSelectedLine();
      app/lib/routes/map_screen.dart:910:                    _syncSelectedLine();
      app/lib/routes/map_screen.dart:1419:                _syncSelectedLine();
      app/lib/routes/map_screen.dart:1432:                  _syncSelectedLine();
checked:
  - "app/lib/routes/map_screen.dart"
  - "app/lib/components/map/trail_layer.dart"
  - "app/lib/components/map/cluster_layer.dart"
cost: "Every trail tap or dismissal tears down 3 native style layers + 1 GeoJsonSource and re-adds them plus re-rasterizes/uploads the arrow sprite via addImageFromIconData over JNI, causing layer churn and sprite upload overhead."
fix: "Keep the explore-trail GeoJsonSource + layers mounted per StyleController (empty FeatureCollection when unselected) and swap coordinates via style.updateGeoJsonSource, caching whether _kTrailArrowImageId has been registered on the current StyleController."
effort: M
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-07
lens: L4
title: "MapScreen.build mutates controller/sheet fields directly and rebuilds unclustered markers on every rebuild"
where:
  - "app/lib/routes/map_screen.dart:627"
  - "app/lib/routes/map_screen.dart:695-716"
  - "app/lib/routes/map_screen.dart:1029-1031"
quote: |
  // app/lib/routes/map_screen.dart:627, 695-716
      sheetMinSize = (shellBottom + 80) / MediaQuery.sizeOf(context).height;
  ...
      final unclusteredMarkers = buildUnclusteredTrailMarkers(
        features: features,
        trails: _markerLookupTrails(
          features: features,
          trails: trails,
          categories: allCategories,
          subcategories: allSubcategories,
        ),
        categories: allCategories,
        subcategories: allSubcategories,
        context: context,
        onTrailTap: _selectTrail,
      );

      final isNavHibernating = ref.watch(navScreenVisibleProvider);
      if (isNavHibernating && _controller != null) {
        _controller = null;
        _style = null;
        _initialSearchDone = false;
        _lastSearchedBounds = null;
        _lastSearchedZoom = null;
      }
proof:
  - cmd: "git grep -n --untracked -w 'buildUnclusteredTrailMarkers' -- app/lib"
    out: |
      app/lib/components/map/trail_markers.dart:25:List<ml.Marker> buildUnclusteredTrailMarkers({
      app/lib/routes/map_screen.dart:695:    final unclusteredMarkers = buildUnclusteredTrailMarkers(
      app/lib/routes/profile_trail_map_screen.dart:519:    final unclusteredMarkers = buildUnclusteredTrailMarkers(
checked:
  - "app/lib/routes/map_screen.dart"
  - "app/lib/components/map/trail_markers.dart"
cost: "Clearing _controller/_style inside build() violates pure build semantics (if hibernation flickers mid-build or parent aborts, state is already mutated), and _markerLookupTrails + buildUnclusteredTrailMarkers reconstruct up to 60 ml.Marker + MapMarkerGestures widget subtrees on every unrelated MapScreen rebuild (selection, activeGroup, SOS state, filter badge)."
fix: "Move the hibernation reset into `ref.listen(navScreenVisibleProvider, ...)` and memoize `unclusteredMarkers` on `(features, trails, categories, subcategories, primaryColor)`."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-08
lens: L5
title: "TileProxyServer scans regions and calls existsSync per tile request, lacks cache invalidation, and catchError can double-write headers"
where:
  - "app/lib/services/tile_proxy_server.dart:169-177"
  - "app/lib/services/tile_proxy_server.dart:249-259"
  - "app/lib/services/tile_proxy_server.dart:534-567"
  - "app/lib/services/tile_proxy_server.dart:740-751"
quote: |
  // app/lib/services/tile_proxy_server.dart:169-177
      _server.listen(
        (request) {
          unawaited(
            _handle(request).catchError((Object _) {
              request.response.statusCode = HttpStatus.internalServerError;
              return request.response.close();
            }),
          );
        },

  // app/lib/services/tile_proxy_server.dart:250-259, 740-744
        final region = resolveRegionForTile(
          _regions(),
          LngLatBounds(...),
          dem: kind == 'dem',
        );
  ...
    Future<PmTilesArchive?> forPath(String path) async {
      if (!File(path).existsSync()) {
        await _evict(path);
        return null;
      }
proof:
  - cmd: "git grep -n --untracked -w 'resolveRegionForTile' -- app/lib"
    out: |
      app/lib/services/tile_proxy_server.dart:250:      final region = resolveRegionForTile(
      app/lib/services/tile_repository_manager.dart:102:RegionEntity? resolveRegionForTile(
checked:
  - "app/lib/services/tile_proxy_server.dart"
  - "app/lib/services/tile_repository_manager.dart"
cost: "During a map pan, every tile request performs a linear filter + sort over all regions (dereferencing ToOne relations), synchronous File.existsSync() on the UI isolate, and if an updated region archive replaces finalPath via renameSync, _ArchiveCache keeps serving the stale open PmTilesArchive handle until LRU eviction; additionally, _serve's catchError throws StateError if headers/bytes were already flushed, and _downloadAndWriteThrough/ _resolveDemTemplate create unpooled HttpClient instances without connectionTimeout."
fix: "Expose `invalidateRegion(String? filePath)` on TileProxyServer and invoke it from TileRepositoryStatus/TileRepositoryManager on download completion and deletion; use async `File.exists()`; reuse a single shared `HttpClient` with `connectionTimeout`; guard `catchError` with a response-written flag or try/catch around `statusCode`."
effort: M
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-09
lens: L1
title: "offlineIncludeHighlights toggle and MassifOfflinePackService.downloadHighlights are write-only / unwired"
where:
  - "app/lib/services/massif_offline_pack_service.dart:397"
  - "app/lib/services/massif_offline_pack_service.dart:417-418"
  - "app/lib/services/massif_offline_pack_service.dart:747-751"
  - "app/lib/services/massif_offline_pack_service.dart:910-914"
  - "app/lib/routes/settings_offline_regions_screen.dart:661-675"
quote: |
  // app/lib/services/massif_offline_pack_service.dart:417-418, 910-914
    final Future<void> Function(List<Trail> trails, {CancelToken? cancelToken})?
    downloadHighlights;
  ...
          if (effectiveProfile.includeHighlights &&
              downloadHighlights != null &&
              !sharedToken.isCancelled) {
            await downloadHighlights!(missingTrails, cancelToken: sharedToken);
          }

  // app/lib/routes/settings_offline_regions_screen.dart:661-675
              SwitchListTile.adaptive(
                key: const ValueKey('offline-profile-include-highlights'),
                ...
                value: _outdoorPrefs.offlineIncludeHighlights,
                onChanged: (v) => _updateOutdoorPrefs(
                  (p) => p.copyWith(offlineIncludeHighlights: v),
                ),
              ),
proof:
  - cmd: "git grep -n --untracked -w 'downloadHighlights' -- app/lib app/test"
    out: |
      app/lib/services/massif_offline_pack_service.dart:397:    this.downloadHighlights,
      app/lib/services/massif_offline_pack_service.dart:418:  downloadHighlights;
      app/lib/services/massif_offline_pack_service.dart:748:          downloadHighlights != null &&
      app/lib/services/massif_offline_pack_service.dart:750:        await downloadHighlights!(changedTrails, cancelToken: sharedToken);
      app/lib/services/massif_offline_pack_service.dart:911:            downloadHighlights != null &&
      app/lib/services/massif_offline_pack_service.dart:913:          await downloadHighlights!(missingTrails, cancelToken: sharedToken);
checked:
  - "app/lib/services/massif_offline_pack_service.dart"
  - "app/lib/routes/settings_offline_regions_screen.dart"
  - "app/lib/services/trail_download_service.dart"
  - "app/lib/components/trail/page/trail_getting_there_card.dart"
cost: "Neither SettingsOfflineRegionsScreen nor TrailGettingThereCard nor any provider passes `downloadHighlights` to MassifOfflinePackService (and TrailDownloadService does not fetch highlights), so toggling `offlineIncludeHighlights` in Settings only alters the estimated MB number while downloading zero highlights."
fix: "Wire a real highlights-cache fetcher into MassifOfflinePackService.downloadHighlights at both production instantiation sites (settings_offline_regions_screen.dart:1414 and trail_getting_there_card.dart:103), or remove the dead toggle until highlights offline caching exists."
effort: M
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-10
lens: L1
title: "MassifDeltaPlan, computeMassifDeltaPlan, and syncMassifDelta are test-only (never wired into UI or background sync)"
where:
  - "app/lib/services/massif_offline_pack_service.dart:222-237"
  - "app/lib/services/massif_offline_pack_service.dart:595-643"
  - "app/lib/services/massif_offline_pack_service.dart:647-768"
quote: |
  // app/lib/services/massif_offline_pack_service.dart:222-228, 595, 647
  class MassifDeltaPlan {
    const MassifDeltaPlan({
      required this.massifId,
      required this.changedTrailIds,
      required this.outdatedRegionPaths,
      required this.estimatedDeltaBytes,
    });
  ...
    MassifDeltaPlan computeMassifDeltaPlan({
  ...
    Future<MassifDeltaPlan> syncMassifDelta({
proof:
  - cmd: "git grep -n --untracked -w 'syncMassifDelta' -- app/lib app/test"
    out: |
      app/lib/services/massif_offline_pack_service.dart:647:  Future<MassifDeltaPlan> syncMassifDelta({
      app/test/services/massif_delta_sync_test.dart:317:      'syncMassifDelta re-downloads strictly changed trails and outdated regions',
      app/test/services/massif_delta_sync_test.dart:353:        final plan = await service.syncMassifDelta(
  - cmd: "git grep -n --untracked -w 'computeMassifDeltaPlan' -- app/lib app/test"
    out: |
      app/lib/services/massif_offline_pack_service.dart:595:  MassifDeltaPlan computeMassifDeltaPlan({
      app/lib/services/massif_offline_pack_service.dart:646:  /// by [computeMassifDeltaPlan], enforcing the `1.15x` free-disk guard.
      app/lib/services/massif_offline_pack_service.dart:660:    final plan = computeMassifDeltaPlan(
      app/test/services/massif_delta_sync_test.dart:273:      'computeMassifDeltaPlan selects only trails with updated > local snapshot and regions with version > lastDownloadedVersion',
      app/test/services/massif_delta_sync_test.dart:299:        final plan = service.computeMassifDeltaPlan(
checked:
  - "app/lib/services/massif_offline_pack_service.dart"
  - "app/lib/routes/settings_offline_regions_screen.dart"
cost: "Test-only code (~190 lines) in massif_offline_pack_service.dart. The unit tests in massif_delta_sync_test.dart still have value for validating the incremental delta-plan contract, but no production screen or sync runner ever calls syncMassifDelta or computeMassifDeltaPlan."
fix: "Wire `syncMassifDelta` into `_MassifPacksSection` / Wi-Fi auto-sync for downloaded massifs with outdated regions or updated trails, or delete/defer until the UI trigger is built."
effort: M
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-11
lens: L1
title: "withTerrain is flag-dead in production because mapStyleJson gates it behind kTerrain3dSupported == false"
where:
  - "app/lib/provider/map_style_json_provider.dart:147-156"
  - "app/lib/util/map/terrain_3d.dart:11"
  - "app/lib/util/map/terrain_3d.dart:62-90"
quote: |
  // app/lib/provider/map_style_json_provider.dart:147-156
    if (kTerrain3dSupported) {
      final is3d = ref.watch(map3dProvider);
      if (is3d) {
        styleJson = withTerrain(
          styleJson,
          on: true,
          terrainSupported: kTerrain3dSupported,
        );
      }
    }

  // app/lib/util/map/terrain_3d.dart:11, 62-89
  const bool kTerrain3dSupported = false;
  ...
  String withTerrain(
    String styleJson, {
    required bool on,
    required bool terrainSupported,
  }) {
    if (!on) return styleJson;
    final doc = jsonDecode(styleJson) as Map<String, dynamic>;
    if (terrainSupported) {
      ...
    } else {
      ...
          paint['hillshade-exaggeration'] = 0.8;
proof:
  - cmd: "git grep -n --untracked -w 'withTerrain' -- app/lib app/test"
    out: |
      app/lib/provider/map_style_json_provider.dart:150:      styleJson = withTerrain(
      app/lib/util/map/terrain_3d.dart:62:String withTerrain(
      app/test/util/map/terrain_3d_test.dart:48:  group('withTerrain', () {
      app/test/util/map/terrain_3d_test.dart:51:        withTerrain(sampleStyle, on: false, terrainSupported: true),
      app/test/util/map/terrain_3d_test.dart:55:        withTerrain(sampleStyle, on: false, terrainSupported: false),
      app/test/util/map/terrain_3d_test.dart:61:      final result = withTerrain(sampleStyle, on: true, terrainSupported: true);
      app/test/util/map/terrain_3d_test.dart:72:        final result = withTerrain(
      app/test/util/map/trail_flyover_controller_test.dart:107:      final fallbackStyle = withTerrain(
checked:
  - "app/lib/provider/map_style_json_provider.dart"
  - "app/lib/util/map/terrain_3d.dart"
cost: "Flag-dead in production: `withTerrain` has an explicit `else` branch setting `hillshade-exaggeration = 0.8` for 2.5D tilted relief (`DI-13`), but `if (kTerrain3dSupported)` at map_style_json_provider.dart:147 prevents `withTerrain` from ever executing when 3D is toggled on."
fix: "Remove the outer `if (kTerrain3dSupported)` guard in `map_style_json_provider.dart` (watching `map3dProvider` directly so `withTerrain(..., terrainSupported: kTerrain3dSupported)` applies the 2.5D hillshade exaggeration when 3D mode is enabled), or remove `withTerrain` if hillshade exaggeration is unwanted."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-12
lens: L1
title: "lerpBearingShortestArc in trail_flyover_controller.dart is dead code"
where:
  - "app/lib/util/map/trail_flyover_controller.dart:31-38"
  - "app/lib/util/map/heading_math.dart:23-26"
quote: |
  // app/lib/util/map/trail_flyover_controller.dart:33-38
  double lerpBearingShortestArc(double fromDeg, double toDeg, double t) {
    final a = ((fromDeg % 360.0) + 360.0) % 360.0;
    final b = ((toDeg % 360.0) + 360.0) % 360.0;
    final delta = ((b - a + 540.0) % 360.0) - 180.0;
    return ((a + delta * t) % 360.0 + 360.0) % 360.0;
  }

  // app/lib/util/map/heading_math.dart:24-26
  double lerpBearing(double fromDeg, double toDeg, double t) {
    return normalizeHeading(fromDeg + shortestAngleDelta(fromDeg, toDeg) * t);
  }
proof:
  - cmd: "git grep -n --untracked -w 'lerpBearingShortestArc' -- app/lib app/test"
    out: |
      app/lib/util/map/trail_flyover_controller.dart:33:double lerpBearingShortestArc(double fromDeg, double toDeg, double t) {
checked:
  - "app/lib/util/map/trail_flyover_controller.dart"
  - "app/lib/util/map/heading_math.dart"
cost: "Dead top-level function (0 production callers, 0 test callers) that duplicates `lerpBearing` in `heading_math.dart`."
fix: "Delete `lerpBearingShortestArc` from `trail_flyover_controller.dart`."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-13
lens: L2
title: "TileRepositoryManager duplicates ~75-line archive download lifecycle and file cleanup across Vector and DEM methods"
where:
  - "app/lib/services/tile_repository_manager.dart:267-361"
  - "app/lib/services/tile_repository_manager.dart:368-443"
  - "app/lib/services/tile_repository_manager.dart:507-567"
quote: |
  // app/lib/services/tile_repository_manager.dart:280-326 (vector) vs 381-427 (DEM)
      final root = (await getApplicationDocumentsDirectory()).path;
      final finalPath = regionVectorPath(root, path);
      final partPath = '$finalPath.part';

      final free = await freeDiskSpaceBytes(regionStorageDir(root, path));
      if (!hasEnoughSpace(
        freeBytes: free,
        declaredSizeBytes: region.vectorSize ?? 0,
      )) {
        final package = _getOrCreatePackage(region, dem: false);
        _updatePackageStatus(package, status: PackageStatus.error);
        return;
      }

  // app/lib/services/tile_repository_manager.dart:512-520 vs 559-566
        for (final candidate in [
          finalPath,
          '$finalPath.part',
          '$finalPath.part.etag',
        ]) {
          final file = File(candidate);
          if (file.existsSync()) file.deleteSync();
        }
proof:
  - cmd: "git grep -n --untracked -w 'deleteArchivePartAndEtag' -- app/lib"
    out: |
      app/lib/services/resumable_archive_downloader.dart:7:void deleteArchivePartAndEtag(String partPath) {
      app/lib/services/resumable_archive_downloader.dart:73:      deleteArchivePartAndEtag(partPath);
      app/lib/services/resumable_archive_downloader.dart:112:        deleteArchivePartAndEtag(partPath);
      app/lib/services/resumable_archive_downloader.dart:188:        deleteArchivePartAndEtag(partPath);
      app/lib/services/resumable_archive_downloader.dart:208:        deleteArchivePartAndEtag(partPath);
      app/lib/services/tile_repository_manager.dart:314:        deleteArchivePartAndEtag(partPath);
      app/lib/services/tile_repository_manager.dart:345:        deleteArchivePartAndEtag(partPath);
      app/lib/services/tile_repository_manager.dart:415:        deleteArchivePartAndEtag(partPath);
      app/lib/services/tile_repository_manager.dart:430:        deleteArchivePartAndEtag(partPath);
checked:
  - "app/lib/services/tile_repository_manager.dart"
  - "app/lib/services/resumable_archive_downloader.dart"
cost: "Any fix to disk-space checks, `.part` validation, `CancelToken` cleanup, or `lastDownloadedVersion` / file deletion must be applied twice across `startVectorDownload` / `startDemDownload` and `deleteRegion` / `deleteDemPackage`."
fix: "Extract `_startPackageDownload(String regionPath, {required bool dem, ...})` and `_deletePackageFiles(String finalPath)` (reusing `deleteArchivePartAndEtag`) inside `TileRepositoryManager`."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-14
lens: L2
title: "Massif download orchestration and _NoopTrailDownloader stub duplicated between SettingsOfflineRegionsScreen and TrailGettingThereCard, with profile drift"
where:
  - "app/lib/routes/settings_offline_regions_screen.dart:1329-1453"
  - "app/lib/components/trail/page/trail_getting_there_card.dart:82-139"
  - "app/lib/components/trail/page/trail_getting_there_card.dart:209-224"
  - "app/lib/components/trail/page/trail_getting_there_card.dart:471-483"
quote: |
  // app/lib/routes/settings_offline_regions_screen.dart:1329-1340
  class _NoopMassifTrailDownloader implements TrailDownloadService {
    const _NoopMassifTrailDownloader();

    @override
    Future<void> downloadTrail( ... ) async {}
  }

  // app/lib/components/trail/page/trail_getting_there_card.dart:209-223, 471-474
        final estimator = MassifOfflinePackService(
          trailDownloadService: _NoopTrailDownloader.instance,
        );
        massifEstimate = estimator.estimateMassifPack(
          massif: massif,
          trails: knownTrails,
          regions: regions,
          alreadyDownloadedTrailIds: downloadedIds,
        );
        massifReady = estimator.isMassifReadyOffline(
          massif: massif,
          trails: knownTrails,
          downloadedTrailIds: downloadedIds,
          regions: regions,
        );
proof:
  - cmd: "git grep -n --untracked 'implements TrailDownloadService' -- app/lib"
    out: |
      app/lib/components/trail/page/trail_getting_there_card.dart:471:class _NoopTrailDownloader implements TrailDownloadService {
      app/lib/routes/settings_offline_regions_screen.dart:1329:class _NoopMassifTrailDownloader implements TrailDownloadService {
checked:
  - "app/lib/routes/settings_offline_regions_screen.dart"
  - "app/lib/components/trail/page/trail_getting_there_card.dart"
  - "app/lib/services/massif_offline_pack_service.dart"
cost: "Both screens duplicate 50 lines of MassifOfflinePackService download/progress/cancel/InsufficientMassifDiskSpaceException handling and a private `_Noop*TrailDownloader` stub; worse, `TrailGettingThereCard` omits `profile:` so if a user disables DEM in OfflineProfile, Settings marks the massif ready offline while TrailGettingThereCard marks it incomplete and downloads DEM anyway."
fix: "Make `estimateMassifPack` and `isMassifReadyOffline` static/pure functions (or make `trailDownloadService` optional on `MassifOfflinePackService` for estimation), and extract a shared Riverpod massif-download controller/provider that reads `OfflineDownloadProfile` from `SmartOutdoorPrefsStore`."
effort: M
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-15
lens: L2
title: "Romanian diacritic stripping duplicated in 7 places across map, offline, and route files"
where:
  - "app/lib/routes/settings_offline_regions_screen.dart:1316-1327"
  - "app/lib/services/massif_offline_pack_service.dart:68-78"
  - "app/lib/components/map/train_access_sheet.dart:12-72"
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

  // app/lib/services/massif_offline_pack_service.dart:68-78
  String _stripDiacritics(String input) {
    return input
        .toLowerCase()
        .replaceAll('ă', 'a')
        ...
        .replaceAll('ţ', 't');
  }
proof:
  - cmd: "git grep -n --untracked 'replaceAll.*ă' -- app/lib"
    out: |
      app/lib/routes/multi_day_planner_screen.dart:116:        .replaceAll('ă', 'a')
      app/lib/routes/settings_offline_regions_screen.dart:1320:      .replaceAll('ă', 'a')
      app/lib/services/massif_offline_pack_service.dart:71:      .replaceAll('ă', 'a')
      app/lib/util/emergency/rescue_coordinates.dart:79:      .replaceAll('ă', 'a')
      app/lib/util/gpx/watch_gpx_exporter.dart:36:        .replaceAll('ă', 'a')
      app/lib/util/route/trip_assistant_scorer.dart:674:        .replaceAll('ă', 'a')
checked:
  - "app/lib/routes/settings_offline_regions_screen.dart"
  - "app/lib/services/massif_offline_pack_service.dart"
  - "app/lib/components/map/train_access_sheet.dart"
cost: "Seven separate diacritic-normalization implementations (including cedilla vs comma `ș`/`ş` and `ț`/`ţ` handling) must be kept consistent manually."
fix: "Consolidate into one `stripRomanianDiacritics` / `stripDiacritics` helper in `app/lib/util/format.dart` (or a small text util) and call it from all 7 sites."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-16
lens: L2
title: "Train-accessibility predicate is duplicated and inconsistent across DropPinNearbyTrailsSheet, SelectedTrailMapCard, and rail_station_layer"
where:
  - "app/lib/components/map/drop_pin_nearby_trails_sheet.dart:85-108"
  - "app/lib/components/map/selected_trail_map_card.dart:136-140"
  - "app/lib/components/map/rail_station_layer.dart:129-163"
quote: |
  // app/lib/components/map/drop_pin_nearby_trails_sheet.dart:85-94
  bool _hasNearbyTrainAccess(
    Trail trail,
    ({double lat, double lon}) trailhead,
  ) {
    if (trail.trainAccessible) return true;
    if (trail.railStationDistanceM > 0 &&
        trail.railStationDistanceM <= kDropPinTrainMaxDistanceM) {
      return true;
    }

  // app/lib/components/map/selected_trail_map_card.dart:136-140
      final showTrainChip =
          trail.trainAccessible &&
          trail.railStationName.isNotEmpty &&
          trail.railStationLat != null &&
          trail.railStationLon != null;
proof:
  - cmd: "git grep -n --untracked -w 'trainAccessible' -- app/lib/components/map"
    out: |
      app/lib/components/map/drop_pin_nearby_trails_sheet.dart:89:  if (trail.trainAccessible) return true;
      app/lib/components/map/rail_station_layer.dart:132:  if (!t.trainAccessible ||
      app/lib/components/map/rail_station_layer.dart:149:  if (!t.trainAccessible ||
      app/lib/components/map/selected_trail_map_card.dart:137:        trail.trainAccessible &&
checked:
  - "app/lib/components/map/drop_pin_nearby_trails_sheet.dart"
  - "app/lib/components/map/selected_trail_map_card.dart"
  - "app/lib/components/map/rail_station_layer.dart"
cost: "A trail flagged `trainAccessible == true` without station coordinates shows the train badge in DropPinNearbyTrailsSheet, then hides the train chip in SelectedTrailMapCard and omits station markers in rail_station_layer."
fix: "Extract a shared `hasTrainStationCoordinates(trail)` / `hasTrainAccess(trail)` helper (e.g. on `Trail` or `rail_station_layer.dart`) with explicit parameters for whether station coords are required."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-17
lens: L2
title: "Duplicate axis-aligned bounding-box overlap functions in tile_repository_manager and coverage"
where:
  - "app/lib/services/tile_repository_manager.dart:24-35"
  - "app/lib/util/region/coverage.dart:24-38"
quote: |
  // app/lib/services/tile_repository_manager.dart:24-35
  bool bboxOverlaps({
    required double minLon,
    required double minLat,
    required double maxLon,
    required double maxLat,
    required LngLatBounds query,
  }) {
    return !(maxLon < query.longitudeWest ||
        minLon > query.longitudeEast ||
        maxLat < query.latitudeSouth ||
        minLat > query.latitudeNorth);
  }

  // app/lib/util/region/coverage.dart:24-38
  bool bboxesOverlap({
    required double aMinLon,
    required double aMinLat,
    required double aMaxLon,
    required double aMaxLat,
    required double bMinLon,
    required double bMinLat,
    required double bMaxLon,
    required double bMaxLat,
  }) {
    return aMinLon <= bMaxLon &&
        aMaxLon >= bMinLon &&
        aMinLat <= bMaxLat &&
        aMaxLat >= bMinLat;
  }
proof:
  - cmd: "git grep -n --untracked -w 'bboxesOverlap' -- app/lib"
    out: |
      app/lib/util/region/coverage.dart:24:bool bboxesOverlap({
      app/lib/util/region/coverage.dart:44:    return bboxesOverlap(
  - cmd: "git grep -n --untracked -w 'bboxOverlaps' -- app/lib"
    out: |
      app/lib/services/tile_repository_manager.dart:24:bool bboxOverlaps({
      app/lib/services/tile_repository_manager.dart:61:    if (!bboxOverlaps(
      app/lib/services/tile_repository_manager.dart:110:    return bboxOverlaps(
checked:
  - "app/lib/services/tile_repository_manager.dart"
  - "app/lib/util/region/coverage.dart"
  - "app/lib/services/massif_offline_pack_service.dart"
cost: "Three separate places implement the same 4-double bbox intersection check (also inline in `massif_offline_pack_service.dart:499-506`)."
fix: "Keep `bboxesOverlap` in `util/region/coverage.dart` and have `bboxOverlaps` (and `overlappingRegionsForMassif`) delegate to it."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-18
lens: L3
title: "God file map_screen.dart (1851 lines, 932-line build) mixes map events, GPS seed, model mappers, sheet UI, and overlays"
where:
  - "app/lib/routes/map_screen.dart:106-1805"
  - "app/lib/routes/map_screen.dart:606-1538"
quote: |
  // app/lib/routes/map_screen.dart:106-107, 606-607
  class _MapScreenState extends ConsumerState<MapScreen>
      with TickerProviderStateMixin {
  ...
    @override
    Widget build(BuildContext context) { // lines 607-1538 (932 lines)
proof:
  - cmd: "wc -l app/lib/routes/map_screen.dart"
    out: |
          1851 app/lib/routes/map_screen.dart
checked:
  - "app/lib/routes/map_screen.dart"
cost: "A 932-line build() mixing map controller/style/cluster-tap logic, GPS-seed lifecycle, Trail<->TrailSearchResult conversion, DraggableScrollableSheet list, top search/group bar, and SOS/3D/layer overlays makes isolated widget testing and safe edits difficult. Concrete split seams:\n  1. `app/lib/util/map/trail_search_mapper.dart` — lines 459-502 (`_trailToSearchResult`), 1650-1690 (`_searchResultToTrail`), 1726-1777 (`_markerLookupTrails`), 1779-1804 (`_countActiveFilters`).\n  2. `app/lib/components/map/explore_trail_sheet.dart` — lines 523-593 (`_buildSheetEmptyState`, `_buildSheetOfflineState`) + lines 1017-1183 (`DraggableScrollableSheet` trail list + animated `Map` pill at 1370-1393).\n  3. `app/lib/components/map/explore_top_bar.dart` — lines 1185-1368 (top gradient, search pill, filter count badge, active group session pill).\n  4. `app/lib/components/map/explore_right_controls.dart` — lines 1451-1535, 1707-1724, 1807-1851 (zoom buttons, layers/3D/location/SOS column, `_MapRightTile`).\n  5. `app/lib/components/map/selected_location_panel.dart` — lines 1540-1648 (`_buildSelectedLocationPanel`, `_openDropPinNearbyTrails`, `_planRouteFrom`).\n  6. Retain lines 108-457 & 606-1015 in `map_screen.dart` as the thin map/sheet coordinator (~500 lines)."
fix: "Extract the 5 focused files along the exact seams above, leaving MapScreen as a ~500-line coordinator between TrailCollectionMap, cluster/trail providers, and the extracted child widgets."
effort: L
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-19
lens: L3
title: "God file settings_offline_regions_screen.dart (1712 lines) embeds the 396-line MassifPacksSection and region tile builders"
where:
  - "app/lib/routes/settings_offline_regions_screen.dart:52-1314"
  - "app/lib/routes/settings_offline_regions_screen.dart:1316-1712"
quote: |
  // app/lib/routes/settings_offline_regions_screen.dart:52, 1345
  class SettingsOfflineRegionsScreen extends ConsumerStatefulWidget {
  ...
  class _MassifPacksSection extends ConsumerStatefulWidget { // lines 1345-1712
proof:
  - cmd: "wc -l app/lib/routes/settings_offline_regions_screen.dart"
    out: |
          1712 app/lib/routes/settings_offline_regions_screen.dart
checked:
  - "app/lib/routes/settings_offline_regions_screen.dart"
cost: "Combines catalog fetch/tree state, disk-usage + update-all header, offline profile card, skeletonizer, Vector/DEM package tiles, and the entire 396-line Massif Packs horizontal carousel in one file. Concrete split seams:\n  1. `app/lib/components/region/massif_packs_section.dart` — lines 1316-1712 (`_normalizeMassifSearch`, `_NoopMassifTrailDownloader`, `_MassifPacksSection`, `_MassifPacksSectionState`).\n  2. `app/lib/components/region/region_package_card.dart` — lines 823-1207 (`_buildRegionRow`, `_buildDisabledRow`, `_buildActiveRow`, `_buildVectorTile`, `_buildVectorTrailing`, `_buildDemTile`, `_buildDemTrailing`, `_tileLeadingIcon`, `_tileSubtitle`).\n  3. `app/lib/components/region/offline_profile_card.dart` — lines 489-680 (`_buildDiskUsageSummary`, `_buildOfflineProfileCard`).\n  4. Retain lines 52-487, 682-821, 1209-1314 (~650 lines) in `settings_offline_regions_screen.dart`."
fix: "Extract those 3 cohesive components along the line seams above so massif packs, region package cards, and the profile/disk-usage cards can be tested and modified independently."
effort: M
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-20
lens: L5
title: "TrailViewLayer.buildSegmentsGeoJson rescans the full track and computes great-circle distances per segment highlight"
where:
  - "app/lib/components/map/trail_view_layer.dart:87-131"
  - "app/lib/components/map/trail_view_layer.dart:180-217"
quote: |
  // app/lib/components/map/trail_view_layer.dart:87-103, 188-194
    static List<ml.Geographic> _sliceTrackRange(
      List<ml.Geographic> track,
      double startM,
      double endM,
    ) {
      ...
      for (var i = 1; i < track.length; i++) {
        final a = track[i - 1];
        final b = track[i];
        final segLen = ml.SphericalGreatCircle(a).distanceTo(b);
  ...
      for (final hl in highlights) {
        if (hl.kind != TrailHighlightKind.segment) continue;
        final sliced = _sliceTrackRange(
          track,
          hl.alongTrackStartM,
          hl.alongTrackEndM,
        );
proof:
  - cmd: "git grep -n --untracked -w 'buildSegmentsGeoJson' -- app/lib app/test"
    out: |
      app/lib/components/map/trail_view_layer.dart:180:  static String buildSegmentsGeoJson({
      app/lib/components/map/trail_view_layer.dart:234:    final segmentsData = buildSegmentsGeoJson(
      app/test/components/trail/trail_view_viewer_sheet_test.dart:339:                TrailViewLayer.buildSegmentsGeoJson(
checked:
  - "app/lib/components/map/trail_view_layer.dart"
cost: "On a long trail with H segment highlights and N trackpoints (thousands of points), buildSegmentsGeoJson performs O(H * N) trig-heavy SphericalGreatCircle.distanceTo calls synchronously on the UI isolate instead of precomputing cumulative distances once in O(N)."
fix: "Compute `cumDist` array once per `track` in `buildSegmentsGeoJson` and binary-search `lo` in `_sliceTrackRange`."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-21
lens: L5
title: "TrailFlyoverController._smoothedBearingAt scans _vertices from index 0 on every animation frame"
where:
  - "app/lib/util/map/trail_flyover_controller.dart:227-256"
quote: |
  // app/lib/util/map/trail_flyover_controller.dart:227-245
    double _smoothedBearingAt(double centerDistM) {
      if (_vertices.length < 2 || totalDistanceM <= 0) return 0.0;
      final winStart = math.max(0.0, centerDistM - bearingSmoothingHalfWindowM);
      final winEnd = math.min(
        totalDistanceM,
        centerDistM + bearingSmoothingHalfWindowM,
      );

      var sumCos = 0.0;
      var sumSin = 0.0;
      for (var i = 0; i < _vertices.length - 1; i++) {
        final segStart = _vertices[i].cumDistM;
        final segEnd = _vertices[i + 1].cumDistM;
        if (segEnd <= winStart) continue;
        if (segStart >= winEnd) break;
proof:
  - cmd: "git grep -n --untracked -w 'TrailFlyoverController' -- app/lib"
    out: |
      app/lib/routes/trail_detail_map_screen.dart:62:  TrailFlyoverController? _flyoverController;
      app/lib/routes/trail_detail_map_screen.dart:131:    final controller = TrailFlyoverController(
      app/lib/util/map/trail_flyover_controller.dart:83:class TrailFlyoverController {
      app/lib/util/map/trail_flyover_controller.dart:84:  TrailFlyoverController({
checked:
  - "app/lib/util/map/trail_flyover_controller.dart"
cost: "During a 15 s flyover (~900 ticks at 60 fps), `_smoothedBearingAt` linearly iterates from `i = 0` to `winStart` on every frame (`O(N)` per tick) even though `_vertices` is monotonically sorted by `cumDistM` and `_interpolatePosition` already binary-searches it."
fix: "Binary-search the first index where `_vertices[i + 1].cumDistM > winStart` before starting the window loop."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-22
lens: L4
title: "_prepareTrailsForProfile strips waypoint photo names, overwriting ObjectBox waypoint photos when includePhotos is false"
where:
  - "app/lib/services/massif_offline_pack_service.dart:449-465"
  - "app/lib/services/trail_download_service.dart:147-152"
  - "app/lib/services/trail_download_service.dart:202-218"
quote: |
  // app/lib/services/massif_offline_pack_service.dart:449-464
    static List<Trail> _prepareTrailsForProfile(
      List<Trail> trails,
      OfflineDownloadProfile profile,
    ) {
      if (profile.includePhotos) return trails;
      return [
        for (final trail in trails)
          trail.copyWith(
            photos: const <String>[],
            expand: trail.expand?.copyWith(
              waypointsViaTrail: trail.expand?.waypointsViaTrail
                  ?.map((w) => w.copyWith(photos: const <String>[]))
                  .toList(growable: false),
            ),
          ),
      ];
    }

  // app/lib/services/trail_download_service.dart:147-152
      final entity = TrailEntity.fromModel(trail, store: _store);
      entity.photos = localPaths;
      for (final waypointEntity in entity.waypoints) {
        final paths = waypointLocalPhotos[waypointEntity.id];
        if (paths != null) waypointEntity.localPhotos = paths;
      }
proof:
  - cmd: "git grep -n --untracked -w '_prepareTrailsForProfile' -- app/lib"
    out: |
      app/lib/services/massif_offline_pack_service.dart:449:  static List<Trail> _prepareTrailsForProfile(
      app/lib/services/massif_offline_pack_service.dart:724:      final preparedTrails = _prepareTrailsForProfile(
      app/lib/services/massif_offline_pack_service.dart:878:    final preparedTrails = _prepareTrailsForProfile(
checked:
  - "app/lib/services/massif_offline_pack_service.dart"
  - "app/lib/services/trail_download_service.dart"
  - "app/lib/entities/trail_entity.dart"
cost: "Passing a photo-stripped Trail into TrailDownloadService.downloadTrail persists `WaypointEntity.photos = []` into ObjectBox and replaces `TrailEntity.waypoints` via `TrailEntity.fromModel`, erasing remote photo references (and existing `waypoint.localPhotos` if re-downloaded with `includePhotos: false`)."
fix: "Add an `includePhotos` flag on `TrailDownloadService.downloadTrail` / `downloadBatch` to skip photo HTTP downloads without stripping `trail.photos` / `waypoint.photos` on the persisted model, and carry forward existing `waypointEntity.localPhotos` inside the transaction when skipping."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-23
lens: L4
title: "MassifOfflinePackService.downloadMassifPack reports completedTrails: 0 on cancellation"
where:
  - "app/lib/services/massif_offline_pack_service.dart:887-946"
quote: |
  // app/lib/services/massif_offline_pack_service.dart:894-906, 928-941
            onTrailCompleted: (completed, total, _) {
              bytesDone += perTrailBytes;
              if (!controller.isClosed) {
                controller.add(
                  MassifDownloadProgress(
                    ...
                    completedTrails: completed,
  ...
        } on DioException catch (e) {
          if (CancelToken.isCancel(e)) {
            if (!controller.isClosed) {
              controller.add(
                MassifDownloadProgress(
                  massifId: massif.id,
                  massifName: massif.name,
                  completedTrails: 0,
                  totalTrails: missingTrails.length,
                  bytesDone: bytesDone,
                  totalEstimatedBytes: estimate.totalEstimatedBytes,
                  isCancelled: true,
                ),
              );
            }
proof:
  - cmd: "git grep -n --untracked 'isCancelled: true' -- app/lib/services/massif_offline_pack_service.dart"
    out: |
      app/lib/services/massif_offline_pack_service.dart:843:          isCancelled: true,
      app/lib/services/massif_offline_pack_service.dart:939:                isCancelled: true,
checked:
  - "app/lib/services/massif_offline_pack_service.dart"
cost: "Cancelling a massif pack after N trails have already finished emits `completedTrails: 0` in the terminal cancelled event instead of N, misleading any progress observer."
fix: "Track `var completedCount = 0;` updated in `onTrailCompleted` and emit `completedTrails: completedCount` in the `CancelToken.isCancel(e)` branch."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-24
lens: L4
title: "trailPolylineProvider future lacks onError handler in MapScreen._selectTrail and ProfileTrailMapScreen._selectTrail"
where:
  - "app/lib/routes/map_screen.dart:423-456"
  - "app/lib/routes/profile_trail_map_screen.dart:231-241"
quote: |
  // app/lib/routes/map_screen.dart:439-456
      ref.read(trailPolylineProvider(trailId).future).then((polyline) {
        if (!mounted || _selectingTrailId != trailId) return;
        if (polyline != null) {
          final media = MediaQuery.paddingOf(context);
          _controller?.fitBoundsKeepingRotation(...);
        }
        setState(() => _selectedPolyline = polyline);
        _syncSelectedLine();
      });

  // app/lib/routes/profile_trail_map_screen.dart:231-241
      ref.read(trailPolylineProvider(trailId).future).then((polyline) {
        if (!mounted || _selectedTrail?.id != trailId) return;
        if (polyline != null) {
          _controller?.fitBoundsKeepingRotation(...);
        }
        setState(() => _selectedPolyline = polyline);
      });
proof:
  - cmd: "git grep -n --untracked 'trailPolylineProvider(' -- app/lib"
    out: |
      app/lib/routes/map_screen.dart:439:    ref.read(trailPolylineProvider(trailId).future).then((polyline) {
      app/lib/routes/profile_trail_map_screen.dart:231:    ref.read(trailPolylineProvider(trailId).future).then((polyline) {
checked:
  - "app/lib/routes/map_screen.dart"
  - "app/lib/routes/profile_trail_map_screen.dart"
cost: "Unlike the adjacent `trailProvider(trailId).future` call at map_screen.dart:424-436 (which handles `onError`), a failed polyline fetch rejects an unhandled Future."
fix: "Add `onError: (Object e, StackTrace _) => debugPrint(...)` to both `trailPolylineProvider(trailId).future.then(...)` chains."
effort: S
severity: medium
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-25
lens: L5
title: "SelectedTrailMapCard.build calls File.existsSync() synchronously on the UI thread"
where:
  - "app/lib/components/map/selected_trail_map_card.dart:115-122"
quote: |
  // app/lib/components/map/selected_trail_map_card.dart:115-122
      final String? localPath = trail.localPhotos.isNotEmpty
          ? trail.localPhotos.first
          : null;
      final String? localFile =
          trail.isLocal && localPath != null && File(localPath).existsSync()
          ? localPath
          : null;
proof:
  - cmd: "git grep -n --untracked 'existsSync()' -- app/lib/components"
    out: |
      app/lib/components/base/wanderer_photo.dart:46:          if (!File(localPath!).existsSync()) {
      app/lib/components/map/selected_trail_map_card.dart:119:        trail.isLocal && localPath != null && File(localPath).existsSync()
checked:
  - "app/lib/components/map/selected_trail_map_card.dart"
cost: "Every rebuild of SelectedTrailMapCard performs synchronous filesystem stat on the UI thread."
fix: "Use `WandererPhoto`'s `errorBuilder`/fallback or check local file existence asynchronously in a `StatefulWidget`/cached `Future` instead of `existsSync()` inside `build()`."
effort: S
severity: low
confidence: verified
uncommitted: no
```

```yaml
id: MAP-26
lens: L5
title: "mapStyleJson decodes ~270 KB JSON and composeSatelliteAndRasterOverlays immediately deep-copies it via jsonEncode+jsonDecode"
where:
  - "app/lib/provider/map_style_json_provider.dart:137-145"
  - "app/lib/util/map/raster_layer_composer.dart:58-78"
quote: |
  // app/lib/provider/map_style_json_provider.dart:137-145
      final composed = composeSatelliteAndRasterOverlays(
        jsonDecode(substituted) as Map<String, dynamic>,
        baseMode: baseMode,
        activeOverlays: activeOverlays,
        rainViewerTileTemplate: rainViewerTpl,
        satelliteDate: satelliteDate,
      );
      styleJson = jsonEncode(composed);

  // app/lib/util/map/raster_layer_composer.dart:70
    final out = jsonDecode(jsonEncode(baseStyle)) as Map<String, dynamic>;
proof:
  - cmd: "git grep -n --untracked -w 'composeSatelliteAndRasterOverlays' -- app/lib"
    out: |
      app/lib/provider/map_style_json_provider.dart:137:    final composed = composeSatelliteAndRasterOverlays(
      app/lib/util/map/raster_layer_composer.dart:58:Map<String, dynamic> composeSatelliteAndRasterOverlays(
checked:
  - "app/lib/provider/map_style_json_provider.dart"
  - "app/lib/util/map/raster_layer_composer.dart"
cost: "When any base style or raster overlay is active, `mapStyleJson` encodes and decodes the full ~270 KB style JSON twice unnecessarily on the UI isolate before encoding it a third time."
fix: "Shallow-copy top-level map + `sources` map + `layers` list in `composeSatelliteAndRasterOverlays` (it only mutates `out['sources']` keys and `out['layers']` list, never deep nested layer properties) or add a `clone: false` flag when passed a freshly decoded map."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-27
lens: L4
title: "LocationFollowController and Map3dHint schedule stream rebinding and timers inside build()"
where:
  - "app/lib/components/map/location_follow_controller.dart:210-226"
  - "app/lib/components/map/location_follow_controller.dart:302-305"
  - "app/lib/components/map/rail_station_layer.dart:193-216"
quote: |
  // app/lib/components/map/location_follow_controller.dart:302-305
    @override
    Widget build(BuildContext context) {
      _bindStreams();

  // app/lib/components/map/rail_station_layer.dart:203-216
      if (!is3d) {
        if (_hasShown) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              ref.read(map3dHintDismissedProvider.notifier).markDismissed();
            }
          });
        }
        return const SizedBox.shrink();
      }

      _hasShown = true;
      _scheduleAutoHide();
proof:
  - cmd: "git grep -n --untracked -w 'Map3dHint' -- app/lib"
    out: |
      app/lib/components/map/rail_station_layer.dart:168:class Map3dHint extends ConsumerStatefulWidget {
      app/lib/routes/map_screen.dart:1531:                child: Map3dHint(),
checked:
  - "app/lib/components/map/location_follow_controller.dart"
  - "app/lib/components/map/rail_station_layer.dart"
cost: "Side effects (`Stream.listen`/`cancel`, `Timer` creation, and `_hasShown` mutation) inside `build()` depend on rebuild timing rather than explicit state transitions."
fix: "Move `Map3dHint` timer/dismissal triggers into `ref.listen(map3dProvider, ...)` and move `LocationFollowController`'s stream binding into `ref.listen(liveLocationProvider, ...)` / `ref.listen(liveCompassProvider, ...)` (or `didChangeDependencies`)."
effort: S
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-28
lens: L6
title: "resumable_archive_downloader has off-by-one retry limit on HTTP 416 and leaves stale .etag on 200 OK without ETag"
where:
  - "app/lib/services/resumable_archive_downloader.dart:110-135"
  - "app/lib/services/resumable_archive_downloader.dart:192-220"
quote: |
  // app/lib/services/resumable_archive_downloader.dart:111-128
        if (statusCode == HttpStatus.requestedRangeNotSatisfiable) {
          deleteArchivePartAndEtag(partPath);
          if (attempt <= maxAutoRetries) {
            attempt++;
            continue;
          }
  ...
        final respEtag =
            response.headers.value(HttpHeaders.etagHeader)?.trim() ?? '';
        if (respEtag.isNotEmpty) {
          await etagFile.writeAsString(respEtag, flush: true);
        }
proof:
  - cmd: "git grep -n --untracked 'maxAutoRetries' -- app/lib/services/resumable_archive_downloader.dart"
    out: |
      app/lib/services/resumable_archive_downloader.dart:51:  ///   times from `partFile.lengthSync()`.
      app/lib/services/resumable_archive_downloader.dart:63:  int maxAutoRetries = 2,
      app/lib/services/resumable_archive_downloader.dart:113:        if (attempt <= maxAutoRetries) {
      app/lib/services/resumable_archive_downloader.dart:192:      if (_isTransientNetworkFailure(e) && attempt < maxAutoRetries) {
      app/lib/services/resumable_archive_downloader.dart:217:        if (attempt < maxAutoRetries) {
checked:
  - "app/lib/services/resumable_archive_downloader.dart"
cost: "HTTP 416 allows `maxAutoRetries + 1` retries instead of `maxAutoRetries`, and if a server replies `200 OK` without an `ETag` header after an `If-Range` mismatch, the old `.etag` file persists until completion."
fix: "Use `attempt < maxAutoRetries` on line 113 and delete `etagFile` whenever `!isPartial && respEtag.isEmpty`."
effort: S
severity: low
confidence: verified
uncommitted: no
```

```yaml
id: MAP-29
lens: L2
title: "MapScreen and ProfileTrailMapScreen duplicate sheet animation/Offstage boilerplate and Trail<->TrailSearchResult mappers"
where:
  - "app/lib/routes/map_screen.dart:175-205"
  - "app/lib/routes/map_screen.dart:459-502"
  - "app/lib/routes/map_screen.dart:1650-1690"
  - "app/lib/routes/profile_trail_map_screen.dart:110-171"
  - "app/lib/routes/profile_trail_map_screen.dart:357-420"
quote: |
  // app/lib/routes/map_screen.dart:459-461, 1650-1653
    TrailSearchResult _trailToSearchResult(Trail trail) { ... } // 44 lines
    Trail _searchResultToTrail(TrailSearchResult r) { ... } // 41 lines

  // app/lib/routes/profile_trail_map_screen.dart:158-171
    void _onSheetSizeChanged() {
      _sheetSize.value = _sheetController.size;
      _mapCovered.value = _sheetController.size >= sheetMaxSize;
      if (_sheetController.size >= sheetMaxSize) { ... }
proof:
  - cmd: "git grep -n --untracked '_mapCovered' -- app/lib/routes"
    out: |
      app/lib/routes/map_screen.dart:183:  final ValueNotifier<bool> _mapCovered = ValueNotifier<bool>(false);
      app/lib/routes/map_screen.dart:317:    _mapCovered.value = size >= sheetMaxSize;
      app/lib/routes/map_screen.dart:360:    _mapCovered.dispose();
      app/lib/routes/map_screen.dart:771:            valueListenable: _mapCovered,
      app/lib/routes/profile_trail_map_screen.dart:118:  final ValueNotifier<bool> _mapCovered = ValueNotifier<bool>(false);
      app/lib/routes/profile_trail_map_screen.dart:160:    _mapCovered.value = _sheetController.size >= sheetMaxSize;
      app/lib/routes/profile_trail_map_screen.dart:184:    _mapCovered.dispose();
      app/lib/routes/profile_trail_map_screen.dart:548:          valueListenable: _mapCovered,
checked:
  - "app/lib/routes/map_screen.dart"
  - "app/lib/routes/profile_trail_map_screen.dart"
cost: "Both map screens duplicate the `DraggableScrollableController` + `_mapCovered` `Offstage` + `_mapButtonController` + `_buildSheetEmptyState`/`_buildSheetOfflineState`/`_retryOnline` scaffolding, and `map_screen.dart` carries 85 lines of manual `Trail` <-> `TrailSearchResult` field copying that drifts whenever a field like `isLoop` or `isWaterGorge` is added."
fix: "Move `toTrail()` / `TrailSearchResult.fromTrail()` onto `TrailSearchResult` and extract a shared `MapDraggableSheetHost` widget/controller for the sheet + `Offstage` + `Map` button animation."
effort: M
severity: low
confidence: verified
uncommitted: yes
```

```yaml
id: MAP-30
lens: L6
title: "TrailMap and TrailCollectionMap duplicate MapOptions caching and Android composition mode selection"
where:
  - "app/lib/components/base/trail_map.dart:185-231"
  - "app/lib/components/base/trail_collection_map.dart:216-238"
quote: |
  // app/lib/components/base/trail_map.dart:185-190, 226-230
      if (_mapOptions == null || _mapOptionsDisabled != widget.disabled) {
        _mapOptionsDisabled = widget.disabled;
        _mapOptions = ml.MapOptions(
          ...
          androidTextureMode: widget.embedded,
          androidMode: widget.embedded
              ? ml.AndroidPlatformViewMode.tlhc_hc
              : ml.AndroidPlatformViewMode.hc,
        );
      }

  // app/lib/components/base/trail_collection_map.dart:216-237
      if (_mapOptions == null || _mapOptionsDisabled != widget.disabled) {
        _mapOptionsDisabled = widget.disabled;
        _mapOptions = ml.MapOptions(
          ...
          androidTextureMode: widget.embedded,
          androidMode: widget.embedded
              ? ml.AndroidPlatformViewMode.tlhc_hc
              : ml.AndroidPlatformViewMode.hc,
        );
      }
proof:
  - cmd: "git grep -n --untracked 'AndroidPlatformViewMode.tlhc_hc' -- app/lib"
    out: |
      app/lib/components/base/trail_collection_map.dart:235:            ? ml.AndroidPlatformViewMode.tlhc_hc
      app/lib/components/base/trail_map.dart:228:            ? ml.AndroidPlatformViewMode.tlhc_hc
checked:
  - "app/lib/components/base/trail_map.dart"
  - "app/lib/components/base/trail_collection_map.dart"
cost: "Shared MapLibre platform-view composition rules and `MapOptions` caching are maintained in two separate host widgets."
fix: "Extract a shared `buildWandererMapOptions(...)` helper in `app/lib/util/map/` used by both `TrailMap` and `TrailCollectionMap`."
effort: S
severity: info
confidence: verified
uncommitted: yes
```
