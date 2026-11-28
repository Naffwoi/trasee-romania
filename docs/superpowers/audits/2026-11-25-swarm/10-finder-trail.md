# Wave L Read-Only Audit — F-TRAIL Findings

Scope: `app/lib/components/trail/**`, `app/lib/routes/trail_*`, `app/lib/routes/tour_done_screen.dart`, `app/lib/components/tour/**`, `app/lib/util/trail/**`, `app/lib/util/tour/**`, `app/lib/util/gpx/**`, `app/lib/services/trail_highlights_repository.dart`, `app/lib/services/trail_nearby_places_service.dart`, `app/lib/services/trail_live_service.dart`.

---

```yaml
id: TRAIL-01
lens: L2
title: "TrailHighlightsRepository._runSyncPending overwrites concurrent offline outbox mutations"
where:
  - "app/lib/services/trail_highlights_repository.dart:882-921"
  - "app/lib/services/trail_highlights_repository.dart:373-378"
quote: |
  // app/lib/services/trail_highlights_repository.dart:882-921
  Future<int> _runSyncPending() async {
    final queue = await loadPendingActions();
    if (queue.isEmpty) return 0;
    ...
      } catch (e) {
        if (_shouldQueueOfflineError(e)) {
          for (var j = i; j < queue.length; j++) {
            remaining.add(_rewriteMappedIds(queue[j], idMap));
          }
          break;
        }
        ...
      }
    }
    await _serialized(() => _writeOutboxUnlocked(remaining));
    return syncedCount;
  }
proof:
  - cmd: "Read app/lib/services/trail_highlights_repository.dart:370-378, 882-921"
    out: "_runSyncPending snapshots queue via loadPendingActions() outside _serialized, awaits network calls, then calls _serialized(() => _writeOutboxUnlocked(remaining)), overwriting any item added via _enqueuePending during the flush."
checked: "Also checked _inFlightSync deduplication (lines 872-880); that only coalesces concurrent syncPending() calls, not _enqueuePending()."
cost: "Data loss: any highlight, tip, Trail View photo, or vote queued offline while a syncPending() flush is in flight is silently erased when _writeOutboxUnlocked(remaining) overwrites the outbox file."
fix: "Track processed action IDs (and idMap) during _runSyncPending(), then inside the final _serialized() block re-read _readOutboxUnlocked(), remove only the processed/permanently-rejected IDs, rewrite mapped IDs on trailing items, and preserve newly appended actions."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-02
lens: L2
title: "TrailFilterScreen._matchesTrailSearchFilter diverges from applyTrailFilter and toFilterText on categories and offlineOnly"
where:
  - "app/lib/routes/trail_filter_screen.dart:108-127"
  - "app/lib/util/trail/filter.dart:58-67"
quote: |
  // app/lib/routes/trail_filter_screen.dart:109-117
  if (filter.category.isNotEmpty || filter.subcategory.isNotEmpty) {
    final catIds = filter.category.map((c) => c.id).toSet();
    final subIds = filter.subcategory.map((s) => s.id).toSet();
    final matchesCat =
        trail.categoryId != null && catIds.contains(trail.categoryId);
    final matchesSub =
        trail.subcategoryId != null && subIds.contains(trail.subcategoryId);
    if (!matchesCat && !matchesSub) return false;
  }

  // app/lib/util/trail/filter.dart:58-65
  final selectedSubcategoryParentIds = filter.subcategory
      .map((s) => s.category)
      .toSet();
  final categoryIdsWithoutSub = filter.category
      .where((c) => !selectedSubcategoryParentIds.contains(c.id))
      .map((c) => c.id)
      .toSet();
proof:
  - cmd: "git grep -n --untracked -A 10 'selectedSubCategoryParentIds' -- app/lib/models/trail.dart"
    out: "app/lib/models/trail.dart:453-454: toFilterText() also excludes parent category IDs when any of their subcategories are selected."
checked: "Read trail_filter_screen.dart:68-145, filter.dart:49-135, models/trail.dart:447-460."
cost: "Behavior bug: selecting a category plus one of its subcategories causes TrailFilterScreen's live result count button ('Show N results') to over-count the entire parent category, while the actual map/list results narrow to the subcategory; offlineOnly/dates/liked/visibility/author are also ignored in _matchesTrailSearchFilter."
fix: "Extract a shared category/subcategory predicate helper used by both applyTrailFilter and TrailFilterScreen._matchesTrailSearchFilter (excluding parent categories present in selectedSubcategoryParentIds), and pass offlineOnly/date clauses when available."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-03
lens: L2
title: "TrailQuickFilterBar._showElevationSheet displays Distance instead of Elevation in its sheet header"
where:
  - "app/lib/components/trail/trail_quick_filter_bar.dart:551-568"
quote: |
  // app/lib/components/trail/trail_quick_filter_bar.dart:551-568
  Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        l10n.distance,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      IconButton(
        onPressed: () => Navigator.of(context).pop(),
        icon: FaIcon(FontAwesomeIcons.xmark, size: 18),
      ),
    ],
  ),
  const SizedBox(height: 12),
  Text(
    l10n.elevation_gain,
proof:
  - cmd: "Read app/lib/components/trail/trail_quick_filter_bar.dart:518-570"
    out: "Line 555 renders l10n.distance inside _showElevationSheet while lines 566 and 595 render elevationGain and elevationLoss sliders."
checked: "Verified adjacent _showDistanceSheet (line 671) also uses l10n.distance."
cost: "User-facing bug: tapping the Elevation quick-filter chip opens a bottom sheet titled 'Distance' above the elevation gain/loss sliders."
fix: "Replace l10n.distance at line 555 with l10n.elevation_gain (matching the chip label at line 1118) or an elevation header ARB key."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-04
lens: L4
title: "TourDoneScreen parses GPX and reads photo bytes + EXIF synchronously on the UI isolate and loads full ObjectBox TrailEntity table"
where:
  - "app/lib/routes/tour_done_screen.dart:57-118"
  - "app/lib/routes/tour_done_screen.dart:319-347"
  - "app/lib/routes/tour_done_screen.dart:460-477"
  - "app/lib/routes/tour_done_screen.dart:626-638"
  - "app/lib/util/tour/tour_peak.dart:85-101"
quote: |
  // app/lib/routes/tour_done_screen.dart:58, 104
  final allRows = store.box<TrailEntity>().getAll();
  ...
  final gpx = parseGpxSafely(entity.gpxData!);

  // app/lib/routes/tour_done_screen.dart:464-466 & 629-632
  if (ioFile.existsSync()) {
    return ioFile.readAsBytesSync();
  }
  ...
  final exif = await extractTourPhotoExif(bytes);
proof:
  - cmd: "Read app/lib/routes/tour_done_screen.dart:56-127, 319-347, 460-477, 624-640 and app/lib/util/tour/tour_peak.dart:85-101"
    out: "initState calls _parseTrackPoints() (parseGpxSafely) then _resolvePeak() -> findTourPeakForGpxData(_effectiveGpxData) which calls parseGpxSafely again; _resolveAutoMatch calls store.box<TrailEntity>().getAll() + parseGpxSafely per overlapping trail; _onAddPhotos and _scanHighlightProposals each call readAsBytesSync + readExifFromBytes twice for every picked photo."
checked: "Verified conversion.dart provides compute()-friendly helpers, and tour_peak.dart exposes matchTourPeakFromGpx(Gpx, OfflinePeakFinder)."
cost: "UI jank / OOM risk on long hikes or large offline libraries: loading every TrailEntity with full gpxData strings and running multiple synchronous XML/EXIF parses freezes the UI thread on TourDoneScreen open and photo selection."
fix: "Pass already-parsed _sourceGpx to matchTourPeakFromGpx instead of re-parsing XML in _resolvePeak; move auto-match GPX parsing + TrailAutoMatcher.findBestMatch off the UI isolate via compute() after projecting minimal DB fields; extract EXIF once per picked photo in an isolate and pass pre-parsed TourPhotoExif into PostTourHighlightScanner."
effort: M
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-05
lens: L4
title: "TrailDetailMapScreen schedules MapLibre TrailView GeoJSON updates on every build and re-walks GPX on every map tap"
where:
  - "app/lib/routes/trail_detail_map_screen.dart:331-338"
  - "app/lib/routes/trail_detail_map_screen.dart:356-364"
quote: |
  // app/lib/routes/trail_detail_map_screen.dart:331-338
  if (canShowTrailView && _showTrailView) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_showTrailView) return;
      unawaited(
        _syncTrailViewLayer(trail, trailViewPhotos, trailHighlights),
      );
    });
  }
  // app/lib/routes/trail_detail_map_screen.dart:356-363
  final gpx = trail.expand?.gpx;
  if (gpx == null) return;
  final rawPoints = buildRawTrackPoints(gpx);
  final hit = nearestPointAlongTrack(
    rawPoints,
    lat: point.lat,
    lon: point.lon,
  );
proof:
  - cmd: "Read app/lib/routes/trail_detail_map_screen.dart:134-152, 331-380"
    out: "Flyover frames and elevation scrub callbacks call setState(), triggering _buildMap(), which unconditionally schedules _syncTrailViewLayer when _showTrailView is true; map onTap calls buildRawTrackPoints(gpx) synchronously on every tap."
checked: "Verified _syncTrailViewLayer calls _trailViewLayer.update(style, photos: ..., highlights: ..., trackGpx: ...) with no equality guard."
cost: "During flyover playback (frame ticks) or scrubbing with Trail View enabled, MapLibre GeoJSON sources are rebuilt and pushed across platform channels every frame; every map tap also re-walks the entire GPX track."
fix: "Only call _syncTrailViewLayer when photos, highlights, trail.id, or _showTrailView actually change (via ref.listen / state comparison), and memoize buildRawTrackPoints(gpx) keyed by identical(gpx) instead of recomputing on each tap."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-06
lens: L2
title: "PostTourHighlightWizardSheet titleController is never wired to UI and TourDoneScreen passes localId as server trailId for free hikes"
where:
  - "app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:15-32"
  - "app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:157-163"
  - "app/lib/routes/tour_done_screen.dart:486-493"
quote: |
  // app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:20, 157-163
  }) : titleController = TextEditingController(text: initialTitle),
       tipController = TextEditingController();
  ...
  final rawTitle = draft.titleController.text.trim();
  final resolvedTitle = rawTitle.isNotEmpty
      ? rawTitle
      : PostTourHighlightWizardSheet.categoryLabel(draft.category, isRo: isRo);

  // app/lib/routes/tour_done_screen.dart:488-492
  final targetTrailId = _effectiveOriginalTrailId ?? widget.args.localId;
  final published = await PostTourHighlightWizardSheet.show(
    context,
    trailId: targetTrailId,
    proposals: _highlightProposals,
  );
proof:
  - cmd: "git grep -n --untracked -w 'titleController' -- app/lib/components/tour/post_tour_highlight_wizard_sheet.dart"
    out: "Lines 20, 26, 30, 157: constructed with '', disposed, and read on publish, but never bound to any TextFormField."
checked: "Read post_tour_highlight_wizard_sheet.dart:110-509 and tour_done_screen.dart:486-498."
cost: "Users cannot edit highlight titles in the wizard; additionally, on unassociated free hikes (_effectiveOriginalTrailId == null), publishing highlights sends a device-local UUID (args.localId) to /live/trail/<localId>/highlights, where no server trail exists."
fix: "Either bind titleController to a TextFormField in _buildProposalCard or remove the dead controller; guard _openHighlightWizard (or defer highlight publishing) until an official/associated server trail ID exists."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-07
lens: L2
title: "TrailCreateScreen.build mutates trail without updating _originalTrail, falsely marking untouched trails dirty"
where:
  - "app/lib/routes/trail_create_screen.dart:90-94"
  - "app/lib/routes/trail_create_screen.dart:1344-1345"
  - "app/lib/routes/trail_create_screen.dart:1370-1391"
quote: |
  // app/lib/routes/trail_create_screen.dart:1344-1345, 1380-1391
  bool get _hasUnsavedChanges =>
      trail != _originalTrail || _formKey.currentState?.isDirty == true;
  ...
  if (defaultCategory != null) {
    trail = trail.copyWith(category: defaultCategory, subcategory: '');
  }
  ...
  if (!_privacyDefaulted && trail.id.isEmpty && settings != null) {
    _privacyDefaulted = true;
    trail = trail.copyWith(public: settings.privacy?.trails == 'public');
  }
proof:
  - cmd: "Read app/lib/routes/trail_create_screen.dart:90-94, 1344-1345, 1368-1392"
    out: "_originalTrail is initialized to widget.trail at line 94 and never updated when category/privacy defaults are applied during build()."
checked: "Checked all assignments to _originalTrail (lines 94, 952, 1160, 1321); none occur in build()."
cost: "Opening a new GPX import or recorded trail immediately trips trail != _originalTrail on first build, so tapping Back without editing anything triggers the 'discard changes' confirmation dialog; if providers resolve after frame 1, FormBuilderField initialValue also misses the update."
fix: "Apply default category/privacy cleanly via post-frame initialization or update _originalTrail alongside trail for initial defaults (and update FormBuilder field values via didChange if already mounted)."
effort: S
severity: high
confidence: verified
uncommitted: "no"
```

```yaml
id: TRAIL-08
lens: L2
title: "WatchGpxExporter ignores <rte> planned tracks, serializes XML on UI isolate, and TrailPanel fires exportAndShare unawaited without locale or error feedback"
where:
  - "app/lib/util/gpx/watch_gpx_exporter.dart:303-315"
  - "app/lib/util/gpx/watch_gpx_exporter.dart:355-375"
  - "app/lib/components/trail/trail_panel.dart:590-592"
quote: |
  // app/lib/util/gpx/watch_gpx_exporter.dart:303-314
  final allPts = <Wpt>[
    for (final trk in source.trks)
      for (final seg in trk.trksegs)
        for (final pt in seg.trkpts)
          if (pt.lat != null && pt.lon != null)
            Wpt(lat: pt.lat, lon: pt.lon, ele: pt.ele, time: pt.time),
  ];

  // app/lib/components/trail/trail_panel.dart:590-592
  onPressed: () {
    WatchGpxExporter.exportAndShare(trail: trail);
  },
proof:
  - cmd: "Read app/lib/util/gpx/watch_gpx_exporter.dart:292-397 and app/lib/components/trail/trail_panel.dart:573-605"
    out: "buildWatchGpxXml only iterates source.trks (skipping source.rtes unlike trail_stats_row.dart and trail_time_card.dart) and calls GpxWriter().asString(out, pretty: true) synchronously; TrailPanel does not await exportAndShare, pass localeCode, or catch errors."
checked: "Verified no other callers of exportAndShare exist in app/lib via git grep -n --untracked -w 'exportAndShare'."
cost: "GPX files containing only <rte>/<rtept> (planned routes) export an empty <trkseg> to Garmin/COROS watches; large 10,000-point tracks block the UI thread during pretty XML formatting; share/write failures are silent."
fix: "Fall back to source.rtes when source.trks yields no usable points; run buildWatchGpxXml inside compute(); await WatchGpxExporter.exportAndShare with localeCode and show an error toast on failure."
effort: M
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-09
lens: L3
title: "God file: trail_create_screen.dart (1934 lines) mixes Map/Form UI, EXIF waypoint creation, and full local/network/outbox/conflict save orchestration"
where:
  - "app/lib/routes/trail_create_screen.dart:1-1934"
quote: |
  // app/lib/routes/trail_create_screen.dart:481-483, 843-845, 1572-1575
  Future<void> _onSave(BuildContext context) async {
  ...
  Future<void> _saveViaNetwork(
  ...
  class TrailForm extends ConsumerWidget {
proof:
  - cmd: "wc -l app/lib/routes/trail_create_screen.dart"
    out: "1934 app/lib/routes/trail_create_screen.dart"
checked: "Read all 1934 lines of trail_create_screen.dart."
cost: "Screen state owns ObjectBox stores, photo directory reconciliation, sync-drain race handling, offline outbox enqueueing, 409 conflict sheets, EXIF GPS extraction, and FormBuilder layout in one 1934-line file, blocking isolated testing of save routing."
fix: "Split along 3 concrete seams: (1) app/lib/util/trail/trail_save_coordinator.dart (lines 481-1342: save mode resolution, _copyPhotosForLocalSave, _finishLocalSave, _saveViaNetwork, _resolveOnlineEditConflict, _invalidateOwnTrailsList); (2) app/lib/components/trail/trail_form.dart (lines 1572-1934: TrailForm and _TrackTransformSwitches); (3) keep app/lib/routes/trail_create_screen.dart (lines 1-480 and 1344-1570: map/sheet scaffold, waypoint CRUD, route edit, transform dispatch)."
effort: L
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: TRAIL-10
lens: L3
title: "God file: trail_live_service.dart (1611 lines) combines token persistence, SOS local notifications, SOS closure tracking, and live/group REST+SSE client"
where:
  - "app/lib/services/trail_live_service.dart:1-1611"
quote: |
  // app/lib/services/trail_live_service.dart:38, 134, 310
  class LiveDeviceTokenStore {
  ...
  class SosLocalNotificationHelper {
  ...
  class TrailLiveService {
proof:
  - cmd: "wc -l app/lib/services/trail_live_service.dart"
    out: "1611 app/lib/services/trail_live_service.dart"
checked: "Read all 1611 lines of trail_live_service.dart."
cost: "Four separate responsibilities share one 1611-line file with file-private state (_quietTimers, _notifiedSosIds, _onlineNotifiedSosKeys, _cachedGroupSessions), slowing navigation and SOS notification changes."
fix: "Split into: (1) app/lib/services/live/live_device_token_store.dart (lines 24-75); (2) app/lib/services/live/sos_local_notification_helper.dart (lines 77-260); (3) app/lib/services/live/sos_notification_tracker.dart (lines 265-512, 594-695, 795-945: MySosServerEntry + dedupe persistence & absent-SOS closure checks); (4) keep TrailLiveService (lines 513-592, 697-794, 947-1611) as the HTTP/SSE/group client."
effort: L
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-11
lens: L3
title: "God file: elevation_profile.dart (1309 lines) embeds pure GPX track math/sampling alongside fl_chart widget rendering"
where:
  - "app/lib/components/trail/elevation_profile.dart:1-1309"
quote: |
  // app/lib/components/trail/elevation_profile.dart:41, 1050, 1133
  class ElevationProfile extends ConsumerStatefulWidget {
  ...
  List<TrackPoint> buildRawTrackPoints(Gpx gpx) {
  ...
  List<TrackPoint> buildElevationTrackPoints(Gpx gpx, int windowSize) {
proof:
  - cmd: "wc -l app/lib/components/trail/elevation_profile.dart"
    out: "1309 app/lib/components/trail/elevation_profile.dart"
checked: "Read all 1309 lines of elevation_profile.dart."
cost: "Non-UI modules (navigation_screen.dart, trail_detail_map_screen.dart) must import a 1309-line fl_chart Widget file to call buildRawTrackPoints or nearestPointAlongTrack."
fix: "Extract lines 20-39, 864-939, and 974-1309 (ElevationScrubSample, TrackPoint, smoothing, simplification, buildRawTrackPoints, buildElevationTrackPoints, elevationAtDistance, sampleElevationAtDistance, nearestPointAlongTrack) into app/lib/util/gpx/elevation_track_math.dart, leaving lines 41-862 and 944-972 as the chart widget in elevation_profile.dart (re-exporting symbols if needed)."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-12
lens: L3
title: "God file: tour_done_screen.dart (1265 lines) combines ObjectBox auto-match loader, highlight/crop/EXIF orchestration, and post-tour UI"
where:
  - "app/lib/routes/tour_done_screen.dart:1-1265"
quote: |
  // app/lib/routes/tour_done_screen.dart:47, 167, 898
  final tourAutoMatchProvider =
  ...
  class TourDoneScreen extends ConsumerStatefulWidget {
  ...
  if (!_isNavigatedTrail && autoMatch != null) ...[
proof:
  - cmd: "wc -l app/lib/routes/tour_done_screen.dart"
    out: "1265 app/lib/routes/tour_done_screen.dart"
checked: "Read all 1265 lines of tour_done_screen.dart."
cost: "Screen file couples ObjectBox entity queries, calorie/peak/crop/EXIF logic, and large inline banner widgets in 1265 lines."
fix: "Split into: (1) app/lib/util/tour/tour_auto_match_loader.dart (lines 46-129: tourAutoMatchProvider & candidate GPX loading); (2) app/lib/components/tour/tour_done_banners.dart (lines 898-1136: auto-match banner, vehicle tail banner, calories/health card, recap/crop button row); (3) keep TourDoneScreen (lines 131-897, 1137-1265) as the post-tour coordinator."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-13
lens: L3
title: "God files: trail_highlights_repository.dart (1246 lines) and trail_quick_filter_bar.dart (1158 lines) bundle outbox/cache serialization and 6 duplicated filter sheets"
where:
  - "app/lib/services/trail_highlights_repository.dart:1-1246"
  - "app/lib/components/trail/trail_quick_filter_bar.dart:1-1158"
quote: |
  // app/lib/services/trail_highlights_repository.dart:183, 872, 1035
  class TrailHighlightsRepository {
  ...
  Future<int> syncPending() {
  ...
  loadCachedInBounds({

  // app/lib/components/trail/trail_quick_filter_bar.dart:92, 194, 437, 518, 634, 721, 812
  void _showSortSheet(...)
  void _showCategorySheet(...)
  void _showDifficultySheet(...)
  void _showElevationSheet(...)
  void _showDistanceSheet(...)
  void _showDateSheet(...)
  void _showCompletionSheet(...)
proof:
  - cmd: "wc -l app/lib/services/trail_highlights_repository.dart app/lib/components/trail/trail_quick_filter_bar.dart"
    out: "1246 app/lib/services/trail_highlights_repository.dart\n1158 app/lib/components/trail/trail_quick_filter_bar.dart"
checked: "Read both files in full."
cost: "trail_highlights_repository.dart mixes HTTP API calls, disk cache, and FIFO outbox replay/ID-remapping; trail_quick_filter_bar.dart repeats 700+ lines of modal bottom sheet scaffolding."
fix: "Extract highlights outbox models/persistence/replay (lines 89-179, 272-290, 335-378, 872-1015) into app/lib/services/highlights_outbox_store.dart; extract a shared _showQuickFilterSheet wrapper and reusable sheet bodies in app/lib/components/trail/quick_filter_sheets.dart."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-14
lens: L4
title: "TrailGettingThereCard remounts TrailheadStreetPreviewStrip on photo arrival, swallows download errors, and runs massif estimation in build"
where:
  - "app/lib/components/trail/page/trail_getting_there_card.dart:123-131"
  - "app/lib/components/trail/page/trail_getting_there_card.dart:177-224"
  - "app/lib/components/trail/trailhead_street_preview_strip.dart:27-64"
quote: |
  // app/lib/components/trail/page/trail_getting_there_card.dart:129-130, 177-189, 208-224
  } catch (_) {
    // Best-effort offline/test fallback.
  }
  ...
  final strip = TrailheadStreetPreviewStrip(
    lat: trail.lat,
    lon: trail.lon,
    onPhotosAvailableChanged: (available) {
      if (mounted && _hasStreetPhotos != available) {
        setState(() => _hasStreetPhotos = available);
      }
    },
  );
  if (!hasTrain && !hasParking && !_hasStreetPhotos && massif == null) {
    return strip;
  }
proof:
  - cmd: "Read app/lib/components/trail/page/trail_getting_there_card.dart:82-225, 461-466 and app/lib/components/trail/trailhead_street_preview_strip.dart:27-64"
    out: "When hasTrain/hasParking/massif are false/null, TrailGettingThereCard returns strip directly, then switches to Container->Column->strip once _hasStreetPhotos becomes true, unmounting and remounting TrailheadStreetPreviewStrip without a GlobalKey."
checked: "Also verified _startMassifDownload catch(_) swallows non-disk-space download failures silently, and MassifOfflinePackService.estimateMassifPack + isMassifReadyOffline run inside build()."
cost: "Duplicate /live/street-preview network request on trails without train/parking/massif; silent failure on massif pack download errors; repeated massif pack calculations on every rebuild."
fix: "Attach a GlobalKey to TrailheadStreetPreviewStrip (or always keep the same wrapper depth with Visibility/Offstage); surface a SnackBar/toast on massif download failure; memoize massifEstimate/massifReady across rebuilds when inputs haven't changed."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-15
lens: L4
title: "Unbounded disk and in-memory caches in TrailHighlightsRepository, TrailNearbyPlacesService, and TrailLiveService"
where:
  - "app/lib/services/trail_highlights_repository.dart:1049-1091"
  - "app/lib/services/trail_nearby_places_service.dart:805-810"
  - "app/lib/services/trail_live_service.dart:535-536"
  - "app/lib/services/trail_live_service.dart:1387-1395"
quote: |
  // app/lib/services/trail_highlights_repository.dart:1062-1066
  await for (final entity in dir.list()) {
    if (entity is! File || !entity.path.endsWith('.json')) continue;
    try {
      final decoded = jsonDecode(await entity.readAsString());

  // app/lib/services/trail_live_service.dart:535-536, 1387-1395
  final Map<String, GroupSessionModel> _cachedGroupSessions =
      <String, GroupSessionModel>{};
  ...
  Future<void> leaveGroup(String code) async {
    ...
    await _dio.post<Object?>(...);
  }
proof:
  - cmd: "Read app/lib/services/trail_highlights_repository.dart:1035-1093, app/lib/services/trail_nearby_places_service.dart:805-873, app/lib/services/trail_live_service.dart:535-536, 1279-1395"
    out: "highlights_cache/*.json and trail_nearby_places/*.json have no entry count cap or pruning pass; loadCachedInBounds reads and jsonDecodes every cached trail file sequentially; _cachedGroupSessions never removes entries on leaveGroup."
checked: "Searched all three files for delete/prune/evict; only pending outbox photo cleanup exists."
cost: "Both disk caches grow monotonically with every viewed trail, slowing RoutePlannerScreen loadCachedInBounds over time; _cachedGroupSessions retains stale group sessions in memory after leaving."
fix: "Prune expired/oldest cache files beyond a max entry count (e.g., 100 trails) on write, parse loadCachedInBounds files in an isolate or maintain a spatial index file, and remove _cachedGroupSessions[normalized] in leaveGroup."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-16
lens: L4
title: "Heavy GPX/metric/calorie computations run unmemoized inside widget build() methods"
where:
  - "app/lib/components/trail/trail_panel.dart:225-270"
  - "app/lib/components/trail/page/trail_stats_row.dart:408-410"
  - "app/lib/components/trail/elevation_profile.dart:202-204"
  - "app/lib/routes/tour_done_screen.dart:1027"
  - "app/lib/components/trail/hike_recap_card.dart:217-218"
  - "app/lib/components/trail/trail_salvamont_card.dart:176-182"
quote: |
  // app/lib/components/trail/trail_panel.dart:243-244, 267-269
  final dualDifficulty = !isSkeleton
      ? TrailStatsRow.computeDualDifficulty(trail, gpx: trail.expand?.gpx)
      : null;
  ...
  maxElevationM: TrailSeasonalityCalculator.maxElevationFromTrail(trail),

  // app/lib/components/trail/page/trail_stats_row.dart:408-410
  final dualResult = (showDualDifficultyPill && !isSkeleton)
      ? computeDualDifficulty(trail, gpx: effectiveGpx)
      : null;
proof:
  - cmd: "Read trail_panel.dart:216-271, trail_stats_row.dart:408-410, elevation_profile.dart:195-205, tour_done_screen.dart:1025-1028, hike_recap_card.dart:212-222, trail_salvamont_card.dart:171-185"
    out: "Each widget walks the full GPX track or computes polyline simplification/calories/Salvamont summary directly inside build()."
checked: "Verified TrailPanel already uses Expando for _metricsMemo and _weatherPointsMemo, but not for computeDualDifficulty, maxElevationFromTrail, or _extractTrackCoords; TrailStatsRow recomputes computeDualDifficulty a second time in the same tree."
cost: "Every parent rebuild (scroll/provider tick/slider drag/typing) re-iterates thousands of trackpoints on the UI thread."
fix: "Memoize computeDualDifficulty, maxElevationFromTrail, and track coords via Expando<T> keyed on Gpx/Trail (or pass precomputed dualResult into TrailStatsRow); cache ElevationProfile's GpxTrailMetrics in State.didUpdateWidget, TourDoneScreen's calorieEstimate on crop/weight change, and HikeRecapCard/TrailSalvamontCard derived results."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-17
lens: L5
title: "Atomic .tmp + rename file persistence duplicated 3 times in owned services, with 2 leaving orphan .tmp files on write failure"
where:
  - "app/lib/services/trail_highlights_repository.dart:278-290"
  - "app/lib/services/trail_live_service.dart:504-508"
  - "app/lib/services/trail_nearby_places_service.dart:900-912"
quote: |
  // app/lib/services/trail_highlights_repository.dart:278-283
  static Future<void> _atomicWriteJson(File file, Object jsonValue) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(jsonValue), flush: true);
    await tmp.rename(file.path);
  }

  // app/lib/services/trail_live_service.dart:504-506
  final tmp = File('${file.path}.tmp');
  await tmp.writeAsString(jsonEncode(snapshot), flush: true);
  await tmp.rename(file.path);
proof:
  - cmd: "git grep -n --untracked '\\.rename(' -- app/lib/services/trail_*"
    out: "trail_highlights_repository.dart:282, 289; trail_live_service.dart:506; trail_nearby_places_service.dart:905 (plus 10+ copies in other services/utils)."
checked: "Read all three write sites; only TrailNearbyPlacesService deletes tmpFile on error, while TrailHighlightsRepository and TrailLiveService leave orphan .tmp files if write/rename fails."
cost: "Repeated boilerplate with inconsistent error cleanup across three services (and 10+ other stores repo-wide)."
fix: "Extract a shared atomicWriteString / atomicWriteBytes utility in app/lib/util/atomic_file.dart that creates parent dirs, writes to a unique .tmp.<micros> file, renames, and deletes the temp file in catch/finally."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-18
lens: L5
title: "Duplicated _haversineM and equirectangular point-to-polyline projection across trail/tour utilities, with NaN risk and double scan"
where:
  - "app/lib/components/trail/page/trail_stats_row.dart:363-380"
  - "app/lib/util/tour/photo_window.dart:90-149"
  - "app/lib/util/tour/post_tour_highlight_scanner.dart:117-137"
  - "app/lib/util/tour/post_tour_highlight_scanner.dart:290-348"
  - "app/lib/util/trail/trail_connections.dart:51-62"
  - "app/lib/components/trail/elevation_profile.dart:1265-1309"
quote: |
  // app/lib/util/trail/trail_connections.dart:51-62
  double _haversineM(double lat1, double lon1, double lat2, double lon2) {
    const earthRadiusM = 6371000.0;
    ...
    return earthRadiusM * 2.0 * math.atan2(math.sqrt(a), math.sqrt(1.0 - a));
  }

  // app/lib/util/tour/post_tour_highlight_scanner.dart:117-136
  if (!isExifInTourWindow(..., trackPoints: trackPoints, ...)) { continue; }
  ...
  final proj = _projectOntoTrack(lat: lat, lon: lon, trackPoints: trackPoints, ...);
proof:
  - cmd: "git grep -n --untracked -w '_haversineM' -- app/lib/components/trail app/lib/util/trail app/lib/util/tour"
    out: "trail_stats_row.dart:363, photo_window.dart:90, post_tour_highlight_scanner.dart:333, trail_connections.dart:51."
checked: "Read all 5 files; conversion.dart already exports haversineMeters, while trail_connections.dart omits math.max(0.0, 1.0 - a) in math.sqrt(1.0 - a). PostTourHighlightScanner.scan also runs the segment projection loop twice per photo (once inside isExifInTourWindow, then again in _projectOntoTrack)."
cost: "Four private haversine copies, three copies of equirectangular polyline projection, double track scan per photo in PostTourHighlightScanner, and potential NaN if floating-point rounding pushes a > 1.0 in trail_connections.dart."
fix: "Add a shared haversineCoordsMeters(lat1, lon1, lat2, lon2) and projectPointOntoTrack() helper in app/lib/util/gpx/conversion.dart (or geo_math.dart) with math.max(0.0, 1.0 - a) clamping, and reuse it in all 5 sites."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-19
lens: L2
title: "Hardcoded Romanian/English UI strings (isRo ? ... : ...) and duplicated HighlightCategory labels bypass ARB across 8 files"
where:
  - "app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:90-102"
  - "app/lib/components/trail/trail_highlights_section.dart:630-642"
  - "app/lib/components/trail/route_weather_strip.dart:338-342"
  - "app/lib/components/trail/surface_breakdown_bar.dart:490-502"
  - "app/lib/components/trail/trail_quick_filter_bar.dart:949-959"
  - "app/lib/routes/tour_done_screen.dart:1101-1105"
  - "app/lib/components/trail/hike_recap_card.dart:221,329,341"
  - "app/lib/services/trail_live_service.dart:1256"
quote: |
  // app/lib/components/trail/trail_quick_filter_bar.dart:949-959
  final isRo = Localizations.localeOf(context).languageCode == 'ro';
  String diffName(int d) => switch (d) {
    0 => isRo ? 'Ușoară' : l10n.easy,
    1 => isRo ? 'Medie' : (AppLocalizations.of(context)?.moderate ?? 'Moderate'),
    2 => isRo ? 'Grea' : (AppLocalizations.of(context)?.difficult ?? 'Difficult'),
    _ => '?',
  };

  // app/lib/components/trail/route_weather_strip.dart:338-342
  final nowChipLabel = isRo ? 'Acum' : 'Now';
  final tomorrowChipLabel = isRo ? 'Mâine 07:00' : 'Tomorrow 07:00';
  final pickTimeLabel = _mode == _DepartureMode.custom
      ? _hhMm(_departureTime)
      : (isRo ? 'Alege ora' : 'Pick time');
proof:
  - cmd: "Read all 8 files at cited line ranges"
    out: "PostTourHighlightWizardSheet.categoryLabel and TrailHighlightsSection._categoryLabel duplicate an 8-arm RO/EN switch; trail_quick_filter_bar even overrides existing l10n.easy/moderate/difficult with hardcoded Romanian; trail_live_service:1256 sends 'Drumeț' as fallback displayName; hike_recap_card hardcodes 'Tură montană', 'TIMP', 'Wanderer · Carpați', and metric km/m; surface_breakdown_bar and tour_done_screen hardcode RO/EN labels."
checked: "Verified ARB AppLocalizations already supports multiple locales (e.g., DE, FR, IT, ES) and already has l10n.easy/moderate/difficult."
cost: "Non-Romanian/non-English users receive English or Romanian strings (e.g. 'TIMP', 'Drumeț', 'Belvedere', 'Acum'); HighlightCategory icon+label mapping is duplicated across two highlight widgets."
fix: "Move all user-visible labels to ARB localization keys (using l10n.easy/moderate/difficult in TrailQuickFilterBar) and extract a shared HighlightCategoryUi extension (icon + localized label) reused by PostTourHighlightWizardSheet and TrailHighlightsSection."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-20
lens: L2
title: "TrailStatsRow wraps non-throwing GPX helpers in dead UnimplementedError catches, masks unitProvider errors by string match, and has identical ternary branches"
where:
  - "app/lib/components/trail/page/trail_stats_row.dart:190-195"
  - "app/lib/components/trail/page/trail_stats_row.dart:222-224"
  - "app/lib/components/trail/page/trail_stats_row.dart:348-360"
  - "app/lib/components/trail/page/trail_stats_row.dart:382-389"
quote: |
  // app/lib/components/trail/page/trail_stats_row.dart:222-224, 382-389
  surface: isCycling
      ? RouteSurfaceKind.singletrack
      : RouteSurfaceKind.singletrack,
  ...
  String _resolveUnit(WidgetRef ref) {
    try {
      return ref.watch(unitProvider);
    } catch (e) {
      if (!e.toString().contains('UnimplementedError')) rethrow;
      return 'metric';
    }
  }
proof:
  - cmd: "Read app/lib/components/trail/page/trail_stats_row.dart:188-233, 345-390, app/lib/util/trail/trail_shape.dart:21-26, app/lib/util/gpx/conversion.dart:392-452"
    out: "Neither computeTrailMetrics nor isLoop throws UnimplementedError; lines 192-194 and 350-360 (which re-implements _haversineM) are dead exception handlers. Line 223-224 has identical branches."
checked: "Verified local_settings_provider.dart:32 watches objectBoxProvider, which throws UnimplementedError in headless widget tests without ProviderScope overrides."
cost: "Dead fallback code (including a duplicated _haversineM) and a brittle string-substring exception filter in _resolveUnit, plus an unintended identical-branch ternary for cycling fallback surface."
fix: "Remove the dead on UnimplementedError blocks around computeTrailMetrics and isLoop; pass unit explicitly or override unitProvider in widget tests instead of catching UnimplementedError in production UI; set cycling fallback surface to gravel or forestRoad if intended, or drop the ternary."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-21
lens: L2
title: "TrailHighlightsSection and TrailViewViewerSheet send duplicate vote requests on double-tap and never roll back optimistic state or handle tip errors"
where:
  - "app/lib/components/trail/trail_highlights_section.dart:104-183"
  - "app/lib/components/trail/trail_view_viewer_sheet.dart:125-130"
quote: |
  // app/lib/components/trail/trail_highlights_section.dart:142-161
  Future<void> _handleUpvoteHighlight(
    TrailHighlight highlight,
    WidgetRef? ref,
  ) async {
    if (!_upvotedHighlightIds.contains(highlight.id)) {
      setState(() => _upvotedHighlightIds.add(highlight.id));
    }
    if (widget.onUpvoteHighlight != null) {
      await widget.onUpvoteHighlight!(highlight);
    } else if (ref != null) {
      await ref
          .read(trailHighlightsRepositoryProvider)
          .vote(targetType: 'highlight', targetId: highlight.id, vote: 'up', trailId: widget.trailId);
    }
  }
proof:
  - cmd: "Read app/lib/components/trail/trail_highlights_section.dart:104-183 and app/lib/components/trail/trail_view_viewer_sheet.dart:125-130"
    out: "Both _handleUpvoteHighlight, _handleUpvoteTip, and TrailViewViewerSheet._handleUpvote check !_upvotedIds.contains(...) only around setState, not around returning early or guarding network dispatch; _submitTip has try/finally with no catch."
checked: "Checked trail_highlights_repository.dart:820-868: vote() rethrows 4xx DioExceptions."
cost: "Tapping an already-upvoted highlight, tip, or photo fires extra POST /highlights/vote requests; failed votes leave the UI permanently green/incremented; failed _submitTip calls produce unhandled futures with no user error message."
fix: "Return early when the ID is already in _upvoted*Ids (or track in-flight IDs), wrap vote/addTip calls in try/catch to roll back optimistic state on error, and show feedback."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-22
lens: L2
title: "TrailDetailMapScreen leaves _isLaunching stuck on launch error and drops vote callbacks from highlight Trail View sheet; TrailDetailScreen calls context.pop() unguarded"
where:
  - "app/lib/routes/trail_detail_map_screen.dart:245-250"
  - "app/lib/routes/trail_detail_map_screen.dart:589-612"
  - "app/lib/routes/trail_detail_screen.dart:141,249"
quote: |
  // app/lib/routes/trail_detail_map_screen.dart:591-612
  : () async {
      setState(() => _isLaunching = true);
      switch (navAction) {
        case TrailPageNavAction.start:
          await launchNavigation(context: context, ref: ref, trail: trail);
        ...
      }
      if (mounted) setState(() => _isLaunching = false);
    },

  // app/lib/routes/trail_detail_screen.dart:247-250
  leading: IconButton(
    icon: const BackButtonIcon(),
    onPressed: () => context.pop(),
  ),
proof:
  - cmd: "Read app/lib/routes/trail_detail_map_screen.dart:238-255, 588-612 and app/lib/routes/trail_detail_screen.dart:138-143, 246-251, 309-332"
    out: "trail_detail_screen.dart wraps launchNavigation in try/finally, whereas trail_detail_map_screen.dart does not; trail_detail_map_screen:246 omits onUpvote/onReport; trail_detail_screen:141,249 call context.pop() without checking context.canPop()."
checked: "Verified trail_hero.dart:289 and trail_create_screen.dart:1407 guard with context.canPop()."
cost: "If launchNavigation throws, the Navigate button on TrailDetailMapScreen remains permanently disabled; opening Trail View from a highlight marker disables upvoting/reporting; deep-linking directly to /trail/:id and tapping AppBar back throws GoError."
fix: "Wrap TrailDetailMapScreen navigation launch in try/finally; pass the same onUpvote/onReport handlers at line 246; guard context.pop() in TrailDetailScreen with context.canPop()."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-23
lens: L5
title: "Duplicated category/subcategory chip picker across TrailQuickFilterBar and TrailFilterScreen; TrailQuickFilterBar leaks ValueNotifier and shows unlocalized names"
where:
  - "app/lib/components/trail/trail_quick_filter_bar.dart:194-435"
  - "app/lib/components/trail/trail_quick_filter_bar.dart:984-1008"
  - "app/lib/routes/trail_filter_screen.dart:229-342"
quote: |
  // app/lib/components/trail/trail_quick_filter_bar.dart:199, 984-986
  final focusedCategoryId = ValueNotifier<String?>(null);
  ...
  for (final cat in filter.category) {
    activeFilterItems.add((
      label: cat.name,
  // app/lib/components/trail/trail_quick_filter_bar.dart:996-998
  for (final sub in filter.subcategory) {
    activeFilterItems.add((
      label: sub.name,
proof:
  - cmd: "Read app/lib/components/trail/trail_quick_filter_bar.dart:194-435, 984-1008 and app/lib/routes/trail_filter_screen.dart:229-342"
    out: "Both files implement identical category/subcategory visibility filtering, chip styling, badgeCountBuilder, onChanged subcategory pruning, and onLongPress removal; focusedCategoryId is never disposed; activeFilterItems use raw cat.name/sub.name instead of displayName(locale)."
checked: "Checked _showCategorySheet return value; showModalBottomSheet's Future is not awaited to dispose focusedCategoryId."
cost: "Active filter pills display raw canonical DB category/subcategory names instead of localized names; ValueNotifier leaks per open of category sheet; category/subcategory chip logic must be updated in two places."
fix: "Extract a shared TrailCategorySubcategoryPicker ConsumerStatefulWidget (which owns and disposes _focusedCategoryId) used by both TrailFilterScreen and TrailQuickFilterBar, and use cat.displayName(locale)/sub.displayName(locale) in activeFilterItems."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-24
lens: L4
title: "Synchronous File.existsSync() in widget build() across 4 trail/tour widgets, and hardcoded kDefaultServerUrl in TrailCard and NearbyTrailRow"
where:
  - "app/lib/components/trail/trail_card.dart:46-58"
  - "app/lib/components/trail/trail_list_item.dart:42-50"
  - "app/lib/components/trail/nearby_trail_row.dart:66-78"
  - "app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:518-532"
quote: |
  // app/lib/components/trail/trail_card.dart:46-57
  if (trail.isLocal && localPath != null) {
    if (File(localPath).existsSync()) {
      photo = WandererPhoto.file(localPath, errorBuilder: _buildPlaceholder);
    }
  }
  if (photo == null && !isPlaceholderPhotoName(trail.summaryThumbnail)) {
    final networkUrl = trail.getFileUrl(kDefaultServerUrl, ...);
proof:
  - cmd: "Read trail_card.dart:40-64, trail_list_item.dart:34-54, nearby_trail_row.dart:62-88, post_tour_highlight_wizard_sheet.dart:518-534"
    out: "All 4 widgets call File(...).existsSync() synchronously inside build() even though WandererPhoto.file and Image.file already specify errorBuilder; TrailCard and NearbyTrailRow ignore authProvider.value?.serverUrl."
checked: "Verified trail_list_item.dart:35 reads ref.watch(authProvider).value?.serverUrl ?? kDefaultServerUrl."
cost: "Main-thread stat() syscalls during list scrolling and redundant photo-resolution duplication across card/row widgets; custom-server users get broken thumbnail URLs in TrailCard and NearbyTrailRow."
fix: "Extract a shared TrailThumbnail widget using authProvider.serverUrl (with Image/WandererPhoto errorBuilder handling missing local files without existsSync() in build())."
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: TRAIL-25
lens: L1
title: "LikeButton widget is test-only (unused in production; replaced by TrailHero/TrailPanel)"
where:
  - "app/lib/components/trail/like_button.dart:10-129"
quote: |
  // app/lib/components/trail/like_button.dart:10-13
  class LikeButton extends ConsumerWidget {
    const LikeButton({super.key, required this.trail});

    final Trail trail;
proof:
  - cmd: "git grep -n --untracked -w 'LikeButton' -- app/lib"
    out: "app/lib/components/trail/like_button.dart:10:class LikeButton extends ConsumerWidget {\napp/lib/components/trail/like_button.dart:11:  const LikeButton({super.key, required this.trail});"
checked: "Also ran git grep -n --untracked 'like_button' -- app/: only matched app/test/components/guest_account_gates_test.dart and app/test/components/trail/like_button_gate_test.dart."
cost: "129 lines of unrendered production widget code and two test files exercising a component that no screen mounts."
fix: "Delete app/lib/components/trail/like_button.dart and move any still-relevant guest-gate assertions to the active TrailHero/TrailPanel/comment/review like flows."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: TRAIL-26
lens: L1
title: "WatchGpxExporter.buildRouteCoursePoints and includeRouteCoursePoints are flag-dead / test-only in production"
where:
  - "app/lib/util/gpx/watch_gpx_exporter.dart:145-297"
  - "app/lib/util/gpx/watch_gpx_exporter.dart:317-323"
  - "app/lib/components/trail/trail_panel.dart:591"
quote: |
  // app/lib/util/gpx/watch_gpx_exporter.dart:292-298, 317-323
  static String buildWatchGpxXml({
    required Trail trail,
    Gpx? gpxOverride,
    int maxTrackPoints = defaultMaxWatchPoints,
    bool includeRouteCoursePoints = false,
    String localeCode = 'en',
  }) {
  ...
    final coursePoints = includeRouteCoursePoints
        ? buildRouteCoursePoints(
  ...
  // app/lib/components/trail/trail_panel.dart:591
  WatchGpxExporter.exportAndShare(trail: trail);
proof:
  - cmd: "git grep -n --untracked -w 'includeRouteCoursePoints\\|buildRouteCoursePoints' -- app/"
    out: "Only referenced in watch_gpx_exporter.dart (default false) and watch_gpx_exporter_course_points_test.dart; trail_panel.dart:591 omits includeRouteCoursePoints."
checked: "Read watch_gpx_exporter.dart in full."
cost: "~140 lines of turn/POI course-point synthesis (J4-3) are unreachable in production while the flag defaults to false."
fix: "Either pass includeRouteCoursePoints: true (and localeCode) from TrailPanel when exporting, or remove the unused branch if watch firmware course points are not shipped."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-27
lens: L1
title: "TrailNearbyPlaces.springs, transitStops, TrailWaterPoint, and TrailTransitStop are test-only (never queried or read in production)"
where:
  - "app/lib/services/trail_nearby_places_service.dart:52-120"
  - "app/lib/services/trail_nearby_places_service.dart:151-158"
  - "app/lib/services/trail_nearby_places_service.dart:302-305"
  - "app/lib/services/trail_nearby_places_service.dart:742-777"
quote: |
  // app/lib/services/trail_nearby_places_service.dart:302-305
  return '[out:json][timeout:15];('
      'nwr["tourism"~"^(alpine_hut|wilderness_hut)\$"](around:${_kCabinSearchRadiusM.toInt()},$polylineCoords);'
      'nwr["amenity"="parking"](around:${_kParkingSearchRadiusM.toInt()},$thCoord);'
      ');out center tags;';
proof:
  - cmd: "git grep -n --untracked -w 'springs\\|transitStops' -- app/lib/ | grep -v 'trail_nearby_places_service.dart'"
    out: "Only comment/ARB matches in route_alerts_banner.dart:48 and app_en.arb:4595; zero code references outside trail_nearby_places_service.dart and planner_poi_service_test.dart."
checked: "Also checked TrailWaterPoint and TrailTransitStop across app/lib/; only used inside trail_nearby_places_service.dart (planner uses TrailPlannerOverpassPlace)."
cost: "~130 lines of model, Overpass parsing, and disk cache serialization for springs and transitStops are dead in production because buildOverpassQuery never requests them."
fix: "Remove TrailWaterPoint, TrailTransitStop, and the springs/transitStops branches from TrailNearbyPlaces and its cache (or add the Overpass clauses and wire them to UI if intended)."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-28
lens: L1
title: "PostTourHighlightScanner.prepareUploadBytes is dead code; selectPhotosInTourWindow and isPhotoBytesInTourWindow are test-only"
where:
  - "app/lib/util/tour/post_tour_highlight_scanner.dart:80-82"
  - "app/lib/util/tour/photo_window.dart:222-273"
quote: |
  // app/lib/util/tour/post_tour_highlight_scanner.dart:81-82
  static Future<Uint8List> prepareUploadBytes(Uint8List rawBytes) =>
      stripTourPhotoBytes(rawBytes);

  // app/lib/util/tour/photo_window.dart:244-252
  Future<List<T>> selectPhotosInTourWindow<T>({
    required List<T> candidates,
    required Future<Uint8List> Function(T item) readBytes,
proof:
  - cmd: "git grep -n --untracked -w 'prepareUploadBytes' -- app/ && echo '---' && git grep -n --untracked -w 'selectPhotosInTourWindow\\|isPhotoBytesInTourWindow' -- app/"
    out: "prepareUploadBytes appears only at its declaration in post_tour_highlight_scanner.dart:81; selectPhotosInTourWindow/isPhotoBytesInTourWindow appear only in photo_window.dart and photo_window_test.dart."
checked: "Verified tour_done_screen.dart calls extractTourPhotoExif and isExifInTourWindow directly instead of selectPhotosInTourWindow."
cost: "Dead static wrapper prepareUploadBytes and test-only batch helper selectPhotosInTourWindow (its unit test still validates the time+distance window logic, though isExifInTourWindow is the production entry point)."
fix: "Remove PostTourHighlightScanner.prepareUploadBytes; either adopt selectPhotosInTourWindow in TourDoneScreen or migrate photo_window_test.dart onto isExifInTourWindow and delete the unused wrappers."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-29
lens: L5
title: "Duplicated GPX route->trk normalization between TrailTimeCard and TrailTimeCheck, double EtaCalculator parse, and duplicated SSE dispatch in TrailLiveService"
where:
  - "app/lib/components/trail/page/trail_time_card.dart:38-80"
  - "app/lib/util/trail/trail_time_check.dart:46-63"
  - "app/lib/services/trail_live_service.dart:1456-1481"
  - "app/lib/services/trail_live_service.dart:1507-1530"
quote: |
  // app/lib/components/trail/page/trail_time_card.dart:38-44 & trail_time_check.dart:46-52
  static Gpx _normalizeForEta(Gpx gpx) {
    final hasTrackPts = gpx.trks
        .expand((t) => t.trksegs)
        .expand((s) => s.trkpts)
        .any(hasUsablePosition);
    if (hasTrackPts) return gpx;

  // app/lib/services/trail_live_service.dart:1457-1476 & 1508-1526
  final parsed = TrailLiveSseEvent.tryParse(
    eventName: currentEvent,
    eventId: currentEventId,
    data: dataLines.join('\n'),
  );
  if (parsed != null) {
    if (parsed.type == TrailLiveSseEvent.resyncRequired) {
      _lastHeartbeatSummary = null;
    }
    if (parsed.sos != null) { ... }
proof:
  - cmd: "Read trail_time_card.dart:38-88, trail_time_check.dart:46-63,118-161, trail_live_service.dart:1455-1531"
    out: "_normalizeForEta and _normalizeTrackGpx are identical; when paceLevel != moderate and displayDurationSec == null, TrailTimeCard.safeEvaluate runs EtaCalculator.fromGpx once before computeTrailTimeCheck runs it a second time; connectStream repeats the same SSE parse/notify/yield block on stream close."
checked: "Verified both functions construct identical synthetic Trk(trksegs: [Trkseg(trkpts: rtePts)])."
cost: "Repeated GPX normalization and double EtaCalculator construction on non-moderate pace levels; duplicated SSE event emission logic."
fix: "Expose normalizeTrackGpx in trail_time_check.dart and accept an optional pace multiplier in computeTrailTimeCheck so EtaCalculator.fromGpx runs once; extract a helper in TrailLiveService.connectStream for SSE event parsing and SOS notification."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: TRAIL-30
lens: L5
title: "Duplicated EXIF _dmsToDecimal (missing zero-denominator guard in exif.dart), _weatherIcon, and _resolveL10n helpers"
where:
  - "app/lib/util/exif.dart:30-48"
  - "app/lib/util/tour/photo_window.dart:72-88"
  - "app/lib/components/trail/route_weather_strip.dart:272-284,301-311"
  - "app/lib/components/trail/trail_environment_section.dart:126-138,158-166"
  - "app/lib/components/trail/active_hikers_badge.dart:41-51"
quote: |
  // app/lib/util/exif.dart:39-43 (no denominator == 0 or isFinite guard)
  if (degrees is! Ratio || minutes is! Ratio || seconds is! Ratio) return null;

  var dd =
      degrees.toDouble() + minutes.toDouble() / 60 + seconds.toDouble() / 3600;

  // app/lib/util/tour/photo_window.dart:79-87
  if (d is! Ratio || m is! Ratio || s is! Ratio) return null;
  if (d.denominator == 0 || m.denominator == 0 || s.denominator == 0) {
    return null;
  }
proof:
  - cmd: "Read exif.dart:30-48, photo_window.dart:72-88, route_weather_strip.dart:272-311, trail_environment_section.dart:126-166, active_hikers_badge.dart:41-51"
    out: "exif.dart omits the denominator==0 / isFinite check present in photo_window.dart and exif_photo_verifier.dart; _weatherIcon and _resolveL10n are copy-pasted across 3 trail widgets."
checked: "Also checked trail_create_screen.dart:233, which checks coords.lat.isNaN || coords.lon.isNaN specifically because exif.dart can return NaN/Infinity."
cost: "Malformed EXIF rational denominators produce NaN/Infinity in readGpsFromImage; weather icon mapping and locale fallback must be maintained in 3 places."
fix: "Export a shared dmsToDecimal helper in exif.dart with denominator == 0 and isFinite guards; share resolveTrailL10n(context) and wmoWeatherIcon(code) utilities."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: TRAIL-31
lens: L2
title: "Minor UI/data edge cases: silent authorId return in TrailCreateScreen, RouteWeatherStrip ignores unitProvider, TrailSalvamontCard ignores gpx.rtes, TrailSeasonalityCard hardcodes RO/EN month initials"
where:
  - "app/lib/routes/trail_create_screen.dart:768-771"
  - "app/lib/components/trail/route_weather_strip.dart:578-601"
  - "app/lib/components/trail/trail_salvamont_card.dart:72-89"
  - "app/lib/components/trail/page/trail_seasonality_card.dart:19-47,102-103"
quote: |
  // app/lib/routes/trail_create_screen.dart:768-771
  if (outcome == LocalUpdateOutcome.alreadySynced ||
      outcome == LocalUpdateOutcome.missing ||
      outcome == LocalUpdateOutcome.alreadyUploaded) {
    if (authorId == null) return;

  // app/lib/components/trail/route_weather_strip.dart:578, 600
  '${checkpoint.temperatureC!.round()}°C',
  ...
  '${(checkpoint.windKmh ?? 0).round()} km/h',
proof:
  - cmd: "Read trail_create_screen.dart:760-775, route_weather_strip.dart:570-605, trail_salvamont_card.dart:72-89, trail_seasonality_card.dart:19-47,101-104"
    out: "TrailCreateScreen returns silently with no toast when authorId==null in updateLocal fallback; RouteWeatherStrip hardcodes °C and km/h ignoring unitProvider; TrailSalvamontCard._extractPoints only reads gpx.trks; TrailSeasonalityCard hardcodes _roMonthInitials/_enMonthInitials despite using DateFormat.MMM(localeStr) in formatBestMonths."
checked: "Verified _saving is reset in finally at trail_create_screen.dart:820, so the spinner stops but no message explains why the save did nothing."
cost: "Guest save race gives silent no-op; imperial users see °C and km/h in RouteWeatherStrip; planned <rte> GPX trails degrade to single-point unknown signal in TrailSalvamontCard; non-RO/EN locales get English month initials in seasonality chart."
fix: "Show account gate or error toast when authorId == null in TrailCreateScreen's updateLocal fallback; format RouteWeatherStrip temp/wind via unitProvider; fall back to gpx.rtes in TrailSalvamontCard._extractPoints; derive month initials via intl DateFormat.MMMMM(localeStr)."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```
