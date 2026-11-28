# Wave L Read-Only Code Audit — Finder F-GO (`db/**` & `plugins/**`)

Scope: `db/**` (excluding `db/migrations/1742167087_collections_snapshot.go`; migrations never flagged as dead code) and `plugins/**`.
Total findings: 32 (cap: 40).

---

```yaml
id: GO-01
lens: L3
title: "God file db/routes/trail_live.go (2238 lines) mixes 6 independent domains and handlers"
where:
  - "db/routes/trail_live.go:1-2238"
quote: |
  // db/routes/trail_live.go:135-146
  type TrailLiveHandler struct {
  	Hub           *live.TrailLiveHub
  	Store         *live.LiveMemoryStore
  	Now           func() time.Time
  	RateLimiters  *live.LiveRateLimiterSet
  	Vapid         *live.VapidDispatcher
  	ActorCache    *ActorIDCache
  	EnvService    *env.EnvironmentService
  	StreetService *env.StreetPreviewService
  	Ancpi         *AncpiProxyHandler
  	vapidOnce     sync.Once
proof:
  - cmd: "wc -l db/routes/trail_live.go"
    out: "2238 db/routes/trail_live.go"
checked: "Read entire db/routes/trail_live.go (lines 1-2238) and sibling trail_live_*.go files."
cost: "2238-line god file couples heartbeat/SSE, trail reports, SOS lifecycle, push subscriptions, and background GC in one file, creating merge conflicts and obscuring domain invariants."
fix: |
  Split db/routes/trail_live.go by domain inside package routes (0 behavior change):
  - db/routes/trail_live.go (lines 1-289, 425-619, 2022-2068): TrailLiveHandler, NewTrailLiveHandler, RegisterTrailLiveRoutes, request/validation guards, queryLiveSnapshotFromStore, Heartbeat, ClearHeartbeat, TrailSummary, Stream.
  - db/routes/trail_live_reports.go (lines 29-59, 76-98, 291-360, 621-977): reportCategories, allowedReportVotes, TrailReportDto, reportPhotoURLs, toTrailReportDto, parseCreateReportPayload, CreateReport, VoteReport, applyReportVote.
  - db/routes/trail_live_sos.go (lines 61-72, 100-131, 362-423, 451-471, 979-1808): SosAlertDto, PushTargetDto, toSosAlertDto, sosRecordLastSeen, loadActiveRespondersMap, publicSosRateLimit, reservePublicSosRateLimit, CreateSos, GetSosStatus, sosTombstoneExistsForClientID, selectSosPushTargetsFromStore, UpdateSos, RespondSos, recomputeSosResponderStats, broadcastSosRecord.
  - db/routes/trail_live_push.go (lines 1810-2020): PushSubscribe, PushUnsubscribe, ReportStalePushEndpoints.
  - db/routes/trail_live_gc.go (lines 2070-2238): pushSubscriptionMaxIdle, purgeIdlePushSubscriptions, purgeDisallowedPushSubscriptions, RunTrailLiveGC.
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-02
lens: L3
title: "Large files trailmerge/service.go (1642), trail_highlights.go (1380), and memory_store.go (1339) lack domain file boundaries"
where:
  - "db/services/trailmerge/service.go:1-1642"
  - "db/routes/trail_highlights.go:1-1380"
  - "db/services/live/memory_store.go:1-1339"
quote: |
  // db/services/trailmerge/service.go:153-165
  func Suggest(app core.App, actorID string, request SuggestRequest) (*SuggestResponse, error) {
  	switch request.Mode {
  	case SuggestModeManualSelection:
  		return suggestForManualSelection(app, actorID, request.TrailIDs)
  	case SuggestModeAutoDiscovery:
  		return suggestForAutoDiscovery(app, actorID, request.SourceTrailID)
  	default:
  		return nil, ErrUnknownSuggestMode
  	}
  }
proof:
  - cmd: "wc -l db/services/trailmerge/service.go db/routes/trail_highlights.go db/services/live/memory_store.go"
    out: |
      1642 db/services/trailmerge/service.go
      1380 db/routes/trail_highlights.go
      1339 db/services/live/memory_store.go
checked: "Read all three files in full."
cost: "Three 1300-1650 line monoliths mix unrelated sub-domains (ranking vs graph clustering vs DB merging; HTTP handlers vs GPX verification vs binary EXIF parsers; presence grid vs groups vs reports/SOS vs push)."
fix: |
  - db/services/trailmerge/: split into types.go (22-151), target_selection.go (281-609), suggest.go (153-177, 611-1166, 1459-1523), merge.go (179-279, 1168-1457, 1525-1642).
  - db/routes/trail_highlights.go: move EXIF/PNG/WebP stripping (1213-1380) to db/util/image_exif_strip.go and GPX proximity verification (364-474) to db/routes/trail_highlights_geo.go.
  - db/services/live/memory_store.go: split by lock domain into memory_store.go (1-527, presence+grid), memory_store_groups.go (529-879, corridor LRU+groups+watch), memory_store_reports_sos.go (881-1112), memory_store_push.go (1114-1339).
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-03
lens: L5
title: "TrailLiveHandler.rateLimiters() allocates a fresh LiveRateLimiterSet per call when h.RateLimiters is nil"
where:
  - "db/routes/trail_live.go:166-171"
  - "db/routes/trail_highlights.go:112-122"
quote: |
  // db/routes/trail_live.go:166-171
  func (h *TrailLiveHandler) rateLimiters() *live.LiveRateLimiterSet {
  	if h != nil && h.RateLimiters != nil {
  		return h.RateLimiters
  	}
  	return live.NewDefaultLiveRateLimiterSet()
  }
proof:
  - cmd: "git grep -n --untracked -w 'rateLimiters' -- db"
    out: |
      db/routes/trail_live.go:166:func (h *TrailLiveHandler) rateLimiters() *live.LiveRateLimiterSet {
      db/routes/trail_live.go:1013:	lim := h.rateLimiters().Sos
      db/routes/trail_live_groups.go:52:	set := h.rateLimiters()
      db/routes/trail_live_public.go:186:			limiters := h.rateLimiters()
      db/routes/trail_live_public.go:200:			if lim := policy.selectIPLimiter(h.rateLimiters()); lim != nil {
checked: "Read db/routes/trail_live.go:152-205, db/routes/trail_highlights.go:91-122, and db/services/live/rate_limiter.go:270-298."
cost: "Any zero-value or nil TrailLiveHandler silently gets a brand-new 20-limiter set (640 maps) on every HTTP request, bypassing rate limiting entirely and inserting a leaked entry into highlightLimitersBySet sync.Map on highlight requests."
fix: "Hold a package-level defaultLiveRateLimiterSet = live.NewDefaultLiveRateLimiterSet() (matching live.DefaultHub() and live.DefaultMemoryStore()) and return it in rateLimiters()."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-04
lens: L4
title: "watchEtaByTokenH global map in trail_live_watch.go leaks memory and LeaveGroup omits cleanup"
where:
  - "db/routes/trail_live_watch.go:35-66"
  - "db/routes/trail_live_groups.go:804-812"
quote: |
  // db/routes/trail_live_watch.go:35-38
  var (
  	watchEtaMu       sync.RWMutex
  	watchEtaByTokenH = make(map[string]watchEtaState)
  )

  // db/routes/trail_live_groups.go:804-812
  	// Last member left: revoke the family watch link so it stops working.
  	if store.GroupMemberCount(code) == 0 {
  		if _, dbErr := e.App.DB().NewQuery(
  			"UPDATE trail_groups SET watch_token_hash = '', watch_created_at = '' WHERE code = {:code}",
  		).Bind(dbx.Params{"code": code}).Execute(); dbErr != nil {
  			e.App.Logger().Warn("leave group: failed to revoke watch token", "code", code, "error", dbErr)
  		}
  		store.SetGroupWatchToken(code, "", time.Time{})
  	}
proof:
  - cmd: "git grep -n --untracked -w 'deleteWatchEtaState\\|watchEtaByTokenH' -- db"
    out: |
      db/routes/trail_live_watch.go:37:	watchEtaByTokenH = make(map[string]watchEtaState)
      db/routes/trail_live_watch.go:45:	st, ok := watchEtaByTokenH[tokenHash]
      db/routes/trail_live_watch.go:55:	watchEtaByTokenH[tokenHash] = st
      db/routes/trail_live_watch.go:64:	delete(watchEtaByTokenH, tokenHash)
      db/routes/trail_live_watch.go:376:		deleteWatchEtaState(activeWatchHash)
      db/routes/trail_live_watch.go:442:	deleteWatchEtaState(meta.WatchTokenHash)
checked: "Read db/routes/trail_live_watch.go:1-537 and db/routes/trail_live_groups.go:785-851."
cost: "watchEtaByTokenH has no TTL or GC sweep: entries created via POST /groups/{code}/watch with eta_at/extendMinutes remain in RAM forever when groups expire naturally in cleanTrailGroupsGC/SweepGroupsGC or when LeaveGroup revokes the last member's watch token."
fix: "Move watch ETA state onto LiveMemoryStore's group bucket (CachedGroup) or add a GC sweep in cleanTrailGroupsGC / SweepGroupsGC and call deleteWatchEtaState in LeaveGroup when revoking the watch token."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-05
lens: L5
title: "HydrateLiveMemoryStore swallows all SQLite errors and marks store permanently hydrated"
where:
  - "db/routes/trail_live_store_bridge.go:190-271"
  - "db/routes/trail_live_sos_tombstone.go:148-150"
quote: |
  // db/routes/trail_live_store_bridge.go:190-203
  func HydrateLiveMemoryStore(app core.App, store *live.LiveMemoryStore) error {
  	return store.EnsureHydrated(func(s *live.LiveMemoryStore) error {
  		if reports, err := app.FindRecordsByFilter(
  			"trail_reports",
  			"condition_status = 'active' || condition_status = 'dry_or_closed'",
  			"",
  			0,
  			0,
  			nil,
  		); err == nil {
  			for _, rec := range reports {
  				s.UpsertReport(recordToCachedReport(rec))
  			}
  		}
proof:
  - cmd: "git grep -n --untracked -w 'HydrateLiveMemoryStore' -- db"
    out: |
      db/routes/trail_live.go:208:	_ = HydrateLiveMemoryStore(app, st)
      db/routes/trail_live.go:2162:	_ = HydrateLiveMemoryStore(app, store)
      db/routes/trail_live_sos_tombstone.go:148:	if err := HydrateLiveMemoryStore(e.App, h.memoryStore()); err != nil {
      db/routes/trail_live_store_bridge.go:190:func HydrateLiveMemoryStore(app core.App, store *live.LiveMemoryStore) error {
      db/sqlite_tuning.go:58:	if err := routes.HydrateLiveMemoryStore(app, store); err != nil {
checked: "Read db/routes/trail_live_store_bridge.go:188-271, db/services/live/memory_store.go:291-308, and db/routes/trail_live_sos_tombstone.go:140-151."
cost: "If any startup SQLite query in HydrateLiveMemoryStore fails (e.g. transient busy/IO error), the callback still returns nil, causing EnsureHydrated to set hydrated=true with missing reports/SOS alerts/push subscriptions; MySos's 503 guard on line 148 is also unreachable."
fix: "Return non-sql.ErrNoRows errors from HydrateLiveMemoryStore (handling missing optional tables gracefully only if collection lookup fails) so EnsureHydrated retries on transient failures."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-06
lens: L4
title: "CountActiveNearbyUsers allocates full trail bbox grid slice and projects every candidate across full polyline per heartbeat"
where:
  - "db/services/live/memory_store.go:464-527"
  - "db/routes/trail_live_store_bridge.go:273-303"
quote: |
  // db/services/live/memory_store.go:485-496
  	cells := GridCellsForBBox(minLat, maxLat, minLon, maxLon, PresenceCorridorRadiusMeters+250.0)
  	candidates := make([]string, 0, 16)

  	s.gridMu.RLock()
  	for _, ck := range cells {
  		for dh := range s.grid[ck] {
  			if dh != "" && dh != callerDeviceHash {
  				candidates = append(candidates, dh)
  			}
  		}
  	}
  	s.gridMu.RUnlock()
proof:
  - cmd: "git grep -n --untracked -w 'CountActiveNearbyUsers\\|resolveTrailCorridorCached' -- db"
    out: |
      db/routes/trail_live.go:434:	corridor := resolveTrailCorridorCached(app, store, trailID, refLat, refLon, hasRefCoords)
      db/routes/trail_live.go:435:	activeHikers := store.CountActiveNearbyUsers(corridor, callerDeviceHash, now)
      db/services/live/memory_store.go:464:func (s *LiveMemoryStore) CountActiveNearbyUsers(corridor [][2]float64, callerDeviceHash string, now time.Time) int {
checked: "Read db/services/live/memory_store.go:462-527, db/services/live/spatial_grid.go:60-129, and db/routes/trail_live_store_bridge.go:273-303."
cost: "On every POST /live/heartbeat and GET /live/trail/{id}/summary, long trails generate thousands of bbox cells in GridCellsForBBox even when the trail is a narrow diagonal, and every candidate is tested against all corridor polyline segments; also, resolveTrailCorridorCached does not cache missing/empty trails, hitting SQLite on every heartbeat for unknown trailIds."
fix: "Precompute and cache the deduplicated corridor cell set (or simplified corridor + cell set) inside PutTrailCorridor (plus negative-caching empty/missing trailIDs with a short TTL or invalidation hook)."
effort: M
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-07
lens: L4
title: "QueryActiveSos allocates responder maps for every active SOS alert on every heartbeat"
where:
  - "db/services/live/memory_store.go:1073-1112"
quote: |
  // db/services/live/memory_store.go:1079-1102
  	for _, rec := range s.sosByID {
  		if rec.Status != "active" {
  			continue
  		}
  		rmap := s.responders[rec.ID]
  		activeResp := make(map[string]bool, len(rmap))
  		for dh, r := range rmap {
  			if r.Status == "coming" && !r.LastSeen.Before(cutoff) {
  				activeResp[dh] = true
  			}
  		}
proof:
  - cmd: "git grep -n --untracked -w 'QueryActiveSos' -- db"
    out: |
      db/routes/trail_live.go:443:	cachedSos, respBySos := store.QueryActiveSos(trailID, refLat, refLon, hasRefCoords, callerDeviceHash, now)
      db/services/live/memory_store.go:1073:func (s *LiveMemoryStore) QueryActiveSos(trailID string, lat, lon float64, hasCoords bool, callerDeviceHash string, now time.Time) ([]CachedSosAlert, map[string]map[string]bool) {
checked: "Read db/services/live/memory_store.go:1072-1112 and db/routes/trail_live.go:425-449."
cost: "On every heartbeat and summary request, QueryActiveSos allocates a new activeResp map for every active SOS nationwide before checking whether the alert is within 5 km or matches trailID/callerDeviceHash."
fix: "Check caller ownership, trailID, and 5 km Haversine match first (scanning rmap[callerDeviceHash] in O(1) for the responder match), and only allocate activeResp when matched is true."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-08
lens: L4
title: "purgeIdlePushSubscriptions defeats last_seen index with COALESCE and performs N+1 queries; purgeDisallowedPushSubscriptions scans full table every 2 min"
where:
  - "db/routes/trail_live.go:2078-2154"
  - "db/routes/trail_live.go:1996-2015"
quote: |
  // db/routes/trail_live.go:2087-2092
  	if err := app.DB().NewQuery(
  		"SELECT id, endpoint FROM push_subscriptions " +
  			"WHERE COALESCE(NULLIF(last_seen, ''), NULLIF(updated, ''), created) < {:cutoff}",
  	).Bind(dbx.Params{"cutoff": toPBDateTime(cutoff).String()}).All(&rows); err != nil {
  		return err
  	}

  // db/routes/trail_live.go:2137
  	if err := app.DB().NewQuery("SELECT id, endpoint FROM push_subscriptions").All(&rows); err != nil {
proof:
  - cmd: "git grep -n --untracked 'idx_push_subscriptions_last_seen\\|trail-live-gc' -- db"
    out: |
      db/main.go:522:	app.Cron().MustAdd("trail-live-gc", "*/2 * * * *", func() {
      db/migrations/1793610000_push_subscriptions_last_seen.go:22:		if col.GetIndex("idx_push_subscriptions_last_seen") == "" {
      db/migrations/1793610000_push_subscriptions_last_seen.go:23:			col.AddIndex("idx_push_subscriptions_last_seen", false, "`last_seen`", "")
checked: "Read db/routes/trail_live.go:1954-2238 and db/migrations/1793610000_push_subscriptions_last_seen.go."
cost: "Every 2 minutes, trail-live-gc runs two full-table scans on push_subscriptions (COALESCE prevents using idx_push_subscriptions_last_seen despite migration 1793610000 backfilling last_seen) and executes N+1 UPDATE/DELETE statements; ReportStalePushEndpoints likewise executes up to 100 individual DELETE queries in a loop."
fix: "Query `last_seen < {:cutoff}` directly (migration 1793610000 already backfilled last_seen), batch DELETEs in ReportStalePushEndpoints/purgeIdlePushSubscriptions inside a transaction, and run purgeDisallowedPushSubscriptions on startup/hourly rather than every 2 minutes."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-09
lens: L4
title: "TrailLeaderboard XML-parses the full trail GPX from disk and loads all verified summit_logs on every request"
where:
  - "db/routes/trail_leaderboard.go:179-188"
  - "db/routes/trail_leaderboard.go:202-272"
quote: |
  // db/routes/trail_leaderboard.go:179-188
  	var summit *leaderboardSummitDto
  	if trailPts, gpxErr := hooks.ReadRecordGPXPoints(e.App, trailRec); gpxErr == nil && len(trailPts) > 0 {
  		if sPt, _, ok := hooks.FindTrailSummit(trailPts); ok {
  			summit = &leaderboardSummitDto{
  				Lat: sPt.Lat,
  				Lon: sPt.Lon,
  				Ele: sPt.Ele,
  			}
  		}
  	}
proof:
  - cmd: "git grep -n --untracked -w 'ReadRecordGPXPoints' -- db"
    out: |
      db/hooks/summit_log_ascent.go:300:func ReadRecordGPXPoints(app core.App, r *core.Record) ([]Pt, error) {
      db/hooks/summit_log_ascent.go:408:				trailPts, errTrail := ReadRecordGPXPoints(e.App, trail)
      db/hooks/summit_log_ascent.go:409:				logPts, errLog := ReadRecordGPXPoints(e.App, e.Record)
      db/routes/trail_highlights.go:387:	if pts, gpxErr := hooks.ReadRecordGPXPoints(app, trailRec); gpxErr == nil && len(pts) > 0 {
      db/routes/trail_leaderboard.go:180:	if trailPts, gpxErr := hooks.ReadRecordGPXPoints(e.App, trailRec); gpxErr == nil && len(trailPts) > 0 {
checked: "Read db/routes/trail_leaderboard.go:132-383 and db/hooks/summit_log_ascent.go:300-357."
cost: "Every GET /trail/{id}/leaderboard request opens the filesystem, parses the entire GPX XML into []Pt, and loads all verified summit_logs rows before filtering month/friends in Go."
fix: "Cache the derived summit coordinate per trailID (e.g. in LiveMemoryStore or a bounded LRU invalidated on trail update) and push month date bounds / friend author IN(...) filters into the SQL query."
effort: M
severity: high
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-10
lens: L4
title: "GetTrailHighlights loads unbounded tips per trail into RAM and evaluateTrailGpsVerification XML-parses GPX on every write"
where:
  - "db/routes/trail_highlights.go:379-452"
  - "db/routes/trail_highlights.go:541-558"
quote: |
  // db/routes/trail_highlights.go:387-397
  	if pts, gpxErr := hooks.ReadRecordGPXPoints(app, trailRec); gpxErr == nil && len(pts) > 0 {
  		out := make([][2]float64, 0, len(pts))
  		for _, p := range pts {
  			if !math.IsNaN(p.Lat) && !math.IsInf(p.Lat, 0) && !math.IsNaN(p.Lon) && !math.IsInf(p.Lon, 0) {
  				out = append(out, [2]float64{p.Lat, p.Lon})
  			}
  		}

  // db/routes/trail_highlights.go:543-547
  		var tipRecords []*core.Record
  		tipErr := e.App.RecordQuery("trail_highlight_tips").
  			AndWhere(dbx.In("highlight_id", hlIDs...)).
  			AndWhere(dbx.NewExp("hidden = 0")).
  			All(&tipRecords)
proof:
  - cmd: "git grep -n --untracked -w 'loadTrailTrackCoords\\|projectPointOntoTrack' -- db"
    out: |
      db/routes/trail_highlights.go:379:func loadTrailTrackCoords(app core.App, trailID string) [][2]float64 {
      db/routes/trail_highlights.go:410:func projectPointOntoTrack(pts [][2]float64, lat, lon float64) (minDistM float64, alongTrackM float64, ok bool) {
      db/routes/trail_highlights.go:463:		if trackPts := loadTrailTrackCoords(app, trailID); len(trackPts) > 0 {
checked: "Read db/routes/trail_highlights.go:379-590."
cost: "Every highlight/tip/photo POST opens and XML-parses the full GPX file instead of using the cached trail polyline (plus running two Haversine calls per GPX segment in projectPointOntoTrack); GetTrailHighlights fetches all hidden=0 tips for up to 500 highlights before discarding all but 10 per highlight."
fix: "Prefer trails.polyline (via resolveTrailCorridorCached) before GPX fallback in loadTrailTrackCoords, and bound tips per highlight in SQL using ROW_NUMBER() OVER (PARTITION BY highlight_id ORDER BY upvotes DESC, created DESC)."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-11
lens: L4
title: "trailmerge/service.go performs O(n^2) redundant GPX/polyline loads in manual selection and N+1 SQL queries"
where:
  - "db/services/trailmerge/service.go:659-668"
  - "db/services/trailmerge/service.go:346-365"
  - "db/services/trailmerge/service.go:980-993"
  - "db/services/trailmerge/service.go:1548-1561"
quote: |
  // db/services/trailmerge/service.go:660-667
  	for _, candidate := range trails {
  		warnings := make([]string, 0)
  		for _, other := range trails {
  			if candidate.Id == other.Id {
  				continue
  			}
  			warnings = appendUniqueStrings(warnings, geometryWarnings(app, other, candidate)...)
  		}
proof:
  - cmd: "git grep -n --untracked -w 'geometryWarnings\\|buildMergedCommentText' -- db"
    out: |
      db/services/trailmerge/service.go:666:			warnings = appendUniqueStrings(warnings, geometryWarnings(app, other, candidate)...)
      db/services/trailmerge/service.go:1389:			"text":   buildMergedCommentText(ctx.App, sourceComment),
      db/services/trailmerge/service.go:1459:func geometryWarnings(app core.App, source *core.Record, target *core.Record) []string {
      db/services/trailmerge/service.go:1548:func buildMergedCommentText(app core.App, comment *core.Record) string {
checked: "Read db/services/trailmerge/service.go:285-690, 950-1010, 1275-1565."
cost: "suggestForManualSelection re-opens and re-parses GPX/polylines O(n^2) times even though chooseTargetTrail already loaded coordsByTrailID; buildTargetSelectionStats issues 5 CountRecords queries per trail; findMaintenanceCandidateTrails and buildMergedCommentText execute N+1 FindRecordById queries in loops."
fix: "Pass cached coordsByTrailID into geometryWarnings (returning from chooseTargetTrail), batch trail_share/actor lookups with FindRecordsByIds, and move FindCollectionByNameOrId outside loops using FindCachedCollectionByNameOrId."
effort: M
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-12
lens: L4
title: "computeLiveStateHash allocates and sorts index slices on already-sorted reports and SOS alerts every heartbeat"
where:
  - "db/routes/trail_live_store_bridge.go:306-387"
quote: |
  // db/routes/trail_live_store_bridge.go:306-322
  func computeLiveStateHash(reports []TrailReportDto, sosAlerts []SosAlertDto) string {
  	repIdx := make([]int, len(reports))
  	for i := range repIdx {
  		repIdx[i] = i
  	}
  	slices.SortFunc(repIdx, func(a, b int) int {
  		return cmp.Compare(reports[a].ID, reports[b].ID)
  	})
proof:
  - cmd: "git grep -n --untracked -w 'computeLiveStateHash' -- db"
    out: |
      db/routes/trail_live.go:539:	stateHash := computeLiveStateHash(reports, sosAlerts)
      db/routes/trail_live.go:600:	stateHash := computeLiveStateHash(reports, sosAlerts)
      db/routes/trail_live_store_bridge.go:306:func computeLiveStateHash(reports []TrailReportDto, sosAlerts []SosAlertDto) string {
checked: "Read db/routes/trail_live_store_bridge.go:305-387 and db/services/live/memory_store.go:990-1110."
cost: "Every Heartbeat and TrailSummary allocates two index slices, sorts them by ID, and hashes string allocations even though QueryVisibleReports and QueryActiveSos already return canonically sorted slices (CreatedAt DESC, ID DESC)."
fix: "Hash reports and sosAlerts directly in their deterministic QueryVisibleReports/QueryActiveSos order without allocating or sorting repIdx/sosIdx."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-13
lens: L4
title: "FIRMS wildfire sync deduplicates detections in O(n^2) Haversine and loads full public trail records every 30 min"
where:
  - "db/services/env/firms_ingestor.go:108-119"
  - "db/services/env/types.go:64-96"
quote: |
  // db/services/env/firms_ingestor.go:108-114
  		duplicate := false
  		for _, existing := range *cluster {
  			if util.HaversineDistanceMeters(lat, lon, existing.Lat, existing.Lon) <= 500.0 {
  				duplicate = true
  				break
  			}
  		}
proof:
  - cmd: "git grep -n --untracked -w 'LoadPublicTrailCorridors' -- db"
    out: |
      db/services/env/firms_ingestor.go:150:	corridors, err := LoadPublicTrailCorridors(app)
      db/services/env/gfw_disturbance_scanner.go:77:	corridors, err := LoadPublicTrailCorridors(app)
      db/services/env/types.go:64:func LoadPublicTrailCorridors(app core.App) ([]TrailCorridor, error) {
checked: "Read db/services/env/firms_ingestor.go:63-171 and db/services/env/types.go:64-96."
cost: "firms-wildfire-sync runs every 30 minutes, fetching 3 Europe-wide 24h CSVs (up to 16 MiB each), performing O(n^2) Haversine checks against *cluster, and executing app.RecordQuery('trails').All(&records) which hydrates all columns of every public trail."
fix: "Bucket FIRMS detections into a ~500m grid map (matching live.GridCellKey) for O(1) neighbor dedup, and query only `SELECT id, polyline FROM trails WHERE public = TRUE AND polyline != ''` in LoadPublicTrailCorridors."
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-14
lens: L2
title: "Duplicated TrailReportDto and SosAlertDto mappers between Core record and Cached memory structs"
where:
  - "db/routes/trail_live.go:301-412"
  - "db/routes/trail_live_store_bridge.go:77-186"
quote: |
  // db/routes/trail_live.go:301-320
  func toTrailReportDto(rec *core.Record) TrailReportDto {
  	createdDT := rec.GetDateTime("created")
  ...
  // db/routes/trail_live_store_bridge.go:77-94
  func cachedReportToDto(rep live.CachedReport) TrailReportDto {
  	createdStr := rep.CreatedAt.UTC().Format(time.RFC3339)
proof:
  - cmd: "git grep -n --untracked -w 'toTrailReportDto\\|cachedReportToDto\\|toSosAlertDto\\|cachedSosToDto' -- db"
    out: |
      db/routes/trail_live.go:301:func toTrailReportDto(rec *core.Record) TrailReportDto {
      db/routes/trail_live.go:362:func toSosAlertDto(rec *core.Record, callerDeviceHash string, respondingDevices map[string]bool) SosAlertDto {
      db/routes/trail_live.go:440:		reports[i] = cachedReportToDto(r)
      db/routes/trail_live.go:446:		sosAlerts[i] = cachedSosToDto(s, callerDeviceHash, respBySos[s.ID])
      db/routes/trail_live_store_bridge.go:77:func cachedReportToDto(rep live.CachedReport) TrailReportDto {
      db/routes/trail_live_store_bridge.go:148:func cachedSosToDto(alert live.CachedSosAlert, callerDeviceHash string, respondingDevices map[string]bool) SosAlertDto {
checked: "Read db/routes/trail_live.go:301-412 and db/routes/trail_live_store_bridge.go:34-186."
cost: "Every DTO field rule (PhotoVerified guard, AlongTrackM >= 0, permanent expires_at nulling, NearestEta/Dist gating) is implemented twice; drift risks inconsistent API responses between SSE/write and snapshot reads."
fix: "Have toTrailReportDto(rec) delegate to cachedReportToDto(recordToCachedReport(rec)) and toSosAlertDto(rec, ...) delegate to cachedSosToDto(recordToCachedSos(rec), ...)."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-15
lens: L2
title: "Duplicated EXIF/metadata stripping in trail_highlights.go vs db/util/image_exif_strip.go"
where:
  - "db/routes/trail_highlights.go:1213-1380"
  - "db/util/image_exif_strip.go:23-147"
quote: |
  // db/routes/trail_highlights.go:1252-1255
  func stripHighlightJPEGSegments(raw []byte) ([]byte, error) {
  	if len(raw) < 4 || raw[0] != 0xFF || raw[1] != 0xD8 {
  		return nil, errTrailViewCorruptContainer
  	}

  // db/util/image_exif_strip.go:50-53
  func stripJPEGSegments(raw []byte) ([]byte, error) {
  	if len(raw) < 4 || raw[0] != 0xFF || raw[1] != 0xD8 {
  		return nil, ErrCorruptContainer
  	}
proof:
  - cmd: "git grep -n --untracked 'StripImageMetadata\\|stripTrailViewPhotoMetadata' -- db"
    out: |
      db/routes/trail_highlights.go:1021:	cleanBytes, ext, _, sErr := stripTrailViewPhotoMetadata(rawBytes)
      db/routes/trail_highlights.go:1213:func stripTrailViewPhotoMetadata(raw []byte) (clean []byte, ext string, mimeType string, err error) {
      db/routes/trail_live.go:684:			cleanBytes, ext, _, sErr := util.StripImageMetadata(rawBytes)
      db/util/image_exif_strip.go:23:func StripImageMetadata(raw []byte) (clean []byte, ext string, mimeType string, err error) {
checked: "Read db/routes/trail_highlights.go:1213-1380 and db/util/image_exif_strip.go:1-147."
cost: "167 lines of binary JPEG/WebP segment parsing are copy-pasted in trail_highlights.go; security fixes to EXIF/metadata stripping must be applied in two places."
fix: "Extend util.StripImageMetadata (or add util.StripImageMetadataWithOptions(raw, maxBytes, allowPNG, verifyDecode)) in db/util/image_exif_strip.go and remove the duplicate JPEG/WebP parsers from trail_highlights.go."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-16
lens: L2
title: "Redundant verifyLiveInternalSecret calls inside 29 live handlers already guarded by group middleware"
where:
  - "db/routes/trail_live_public.go:285-307"
  - "db/routes/trail_live.go:219-238"
  - "db/routes/trail_highlights.go:495-498"
quote: |
  // db/routes/trail_live_public.go:287-288, 302-307
  	internal := rtr.Group("/live")
  	internal.BindFunc(RequireLiveInternalProxy)
  ...
  	internal.GET("/map/ancpi-status", func(e *core.RequestEvent) error {
  		if err := verifyLiveInternalSecret(e); err != nil {
  			return err
  		}
  		return handler.Ancpi.Status(e)
  	})
proof:
  - cmd: "git grep -n --untracked -w 'verifyLiveInternalSecret' -- db/routes"
    out: "(31 matches: 1 func def, 1 in RequireLiveInternalProxy, 1 in internal /map/ancpi-status wrapper, and 28 at the top of TrailLiveHandler methods)"
checked: "Read db/routes/trail_live_public.go:285-447 and checked all TrailLiveHandler callers in db/."
cost: "Every /live/* route already runs RequireLiveInternalProxy via internal.BindFunc and every /api/v1/live/* route runs wrapPublicLiveRoute; repeating verifyLiveInternalSecret 29 times adds boilerplate and obscures which routes are actually auth-gated by middleware."
fix: "Keep RequireLiveInternalProxy on the /live group, register internal.GET('/map/ancpi-status', handler.Ancpi.Status) directly, and remove the redundant inline verifyLiveInternalSecret checks from handlers (updating any direct unit-test calls to invoke RequireLiveInternalProxy or route through mux)."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-17
lens: L2
title: "Duplicate Haversine and corridor distance helpers across util, live, env, and importer"
where:
  - "db/util/geo.go:5-14"
  - "db/util/distance.go:5-18"
  - "db/services/live/spatial_grid.go:89-129"
  - "db/services/env/types.go:98-125"
quote: |
  // db/util/geo.go:5-14
  func HaversineDistance(lat1 float64, lon1 float64, lat2 float64, lon2 float64) float64 {
  	const earthRadiusKm = 6371
  ...
  	return earthRadiusKm * c * 1000
  }

  // db/util/distance.go:5-18
  func HaversineDistanceMeters(lat1 float64, lon1 float64, lat2 float64, lon2 float64) float64 {
  	const earthRadius = 6371000.0
proof:
  - cmd: "git grep -n --untracked -w 'HaversineDistance\\|DistanceToCorridorMeters' -- db"
    out: "db/util/geo.go:5, db/util/distance.go:5, db/services/live/spatial_grid.go:89, db/services/env/types.go:98, plus callers in hooks, util, routes, services"
checked: "Read db/util/geo.go, db/util/distance.go, db/services/live/spatial_grid.go:88-129, db/services/env/types.go:98-125, and db/plugins/importer/importer.go:376-402."
cost: "Two identical Haversine-in-meters functions live in package util (HaversineDistance vs HaversineDistanceMeters), and identical planar point-to-polyline projection loops live in services/live, services/env, and plugins/importer."
fix: "Remove db/util/geo.go (redirecting callers to util.HaversineDistanceMeters) and consolidate DistanceToCorridorMeters / point-to-segment projection into db/util/distance.go."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-18
lens: L2
title: "Duplicated sliding-window rate limiters in account.go and device_session.go, plus sidecar sync.Map in trail_highlights.go"
where:
  - "db/routes/account.go:102-162"
  - "db/routes/device_session.go:90-169"
  - "db/routes/trail_highlights.go:91-122"
quote: |
  // db/routes/account.go:102-108
  type accountDeleteRateLimiter struct {
  	mu       sync.Mutex
  	max      int
  	window   time.Duration
  	now      func() time.Time
  	attempts map[string][]time.Time
  }

  // db/routes/device_session.go:90-96
  type deviceSessionFailLimiter struct {
  	mu       sync.Mutex
  	max      int
  	window   time.Duration
  	now      func() time.Time
  	attempts map[string][]time.Time
  }
proof:
  - cmd: "git grep -n --untracked -w 'accountDeleteRateLimiter\\|deviceSessionFailLimiter\\|highlightLimitersBySet' -- db"
    out: |
      db/routes/account.go:102:type accountDeleteRateLimiter struct {
      db/routes/device_session.go:90:type deviceSessionFailLimiter struct {
      db/routes/trail_highlights.go:99:	highlightLimitersBySet sync.Map // map[*live.LiveRateLimiterSet]*highlightRateLimiterGroup
checked: "Read db/routes/account.go:101-162, db/routes/device_session.go:90-169, db/routes/trail_highlights.go:91-122, and db/services/live/rate_limiter.go:29-298."
cost: "Three separate sliding-window rate-limiter implementations/registries exist; highlightLimitersBySet also retains entries forever for every LiveRateLimiterSet created in tests."
fix: "Reuse live.SlidingWindowLimiter (adding an optional now func or using Check/Peek with injected clock) for accountDeleteRateLimiter and deviceSessionFailLimiter, and add HighlightsRead/ReadIP/Write/Vote directly onto live.LiveRateLimiterSet."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-19
lens: L2
title: "Duplicate local actor lookup in trail_leaderboard.go vs live_actor_auth.go and uncached lookups in other routes"
where:
  - "db/routes/trail_leaderboard.go:98-130"
  - "db/routes/live_actor_auth.go:310-343"
  - "db/routes/trail_merge_routes.go:24,57"
quote: |
  // db/routes/trail_leaderboard.go:98-129
  func resolveLeaderboardCallerActorID(e *core.RequestEvent, cache *ActorIDCache) string {
  ...
  	actors, err := e.App.FindRecordsByFilter(
  		"activitypub_actors",
  		"user = {:uid}",
  		"-is_local",
  		1,
  		0,
  		dbx.Params{"uid": userRec.Id},
  	)
proof:
  - cmd: "git grep -n --untracked -w 'resolveLeaderboardCallerActorID\\|ResolveOptionalActorID' -- db"
    out: |
      db/routes/live_actor_auth.go:310:func ResolveOptionalActorID(e *core.RequestEvent, cache *ActorIDCache) string {
      db/routes/trail_highlights.go:200:		actorID = ResolveOptionalActorID(e, h.ActorCache)
      db/routes/trail_leaderboard.go:98:func resolveLeaderboardCallerActorID(e *core.RequestEvent, cache *ActorIDCache) string {
      db/routes/trail_leaderboard.go:172:	callerActorID := resolveLeaderboardCallerActorID(e, h.ActorCache)
      db/routes/trail_live_public.go:215:			if actorID := ResolveOptionalActorID(e, h.ActorCache); actorID != "" {
checked: "Read db/routes/trail_leaderboard.go:98-130, db/routes/live_actor_auth.go:310-343, and db/routes/trail_merge_routes.go:19-65."
cost: "resolveLeaderboardCallerActorID duplicates ResolveOptionalActorID while querying a slightly different filter (user={:uid} vs is_local=1 && user={:uid}) into the same shared ActorIDCache."
fix: "Use ResolveOptionalActorID(e, h.ActorCache) in TrailLeaderboard (or add a single shared helper in live_actor_auth.go) and reuse it across routes."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-20
lens: L2
title: "Duplicated WatchMemberDto mapping in trail_live_watch.go vs cachedMemberToDto in trail_live_groups.go"
where:
  - "db/routes/trail_live_watch.go:484-513"
  - "db/routes/trail_live_groups.go:349-379"
quote: |
  // db/routes/trail_live_watch.go:495-512
  		displayName := strings.TrimSpace(m.DisplayName)
  		if displayName == "" {
  			displayName = groupDefaultDisplayName
  		}
  		colorHex := m.ColorHex
  		if colorHex == "" {
  			colorHex = groupMemberPalette[0]
  		}
  		members = append(members, WatchMemberDto{
  			DisplayName:  displayName,
  			ColorHex:     colorHex,
proof:
  - cmd: "git grep -n --untracked -w 'groupDefaultDisplayName\\|groupMemberPalette' -- db"
    out: |
      db/routes/trail_live_groups.go:33:	groupDefaultDisplayName  = "Drumeț"
      db/routes/trail_live_groups.go:99:var groupMemberPalette = []string{
      db/routes/trail_live_groups.go:356:		displayName = groupDefaultDisplayName
      db/routes/trail_live_groups.go:360:		colorHex = groupMemberPalette[0]
      db/routes/trail_live_watch.go:497:			displayName = groupDefaultDisplayName
      db/routes/trail_live_watch.go:501:			colorHex = groupMemberPalette[0]
checked: "Read db/routes/trail_live_watch.go:480-515 and db/routes/trail_live_groups.go:349-380."
cost: "Fallback displayName/colorHex/timestamp normalization for CachedGroupMember is duplicated across two files."
fix: "Extract normalizedGroupMemberFields(m, now) or cachedMemberToWatchDto(m, now) in trail_live_groups.go / trail_live_watch.go."
effort: S
severity: info
confidence: verified
uncommitted: "yes"
```

```yaml
id: GO-21
lens: L2
title: "Duplicated fail() error-marshaling helper across all three WASM plugins"
where:
  - "plugins/hammerhead/main.go:178-186"
  - "plugins/komoot/main.go:96-104"
  - "plugins/strava/main.go:118-126"
quote: |
  // plugins/hammerhead/main.go:178-186
  func fail(code string, message string) int32 {
  	data, err := json.Marshal(pluginError{Code: code, Message: message})
  	if err != nil {
  		pdk.SetErrorString(message)
  		return 1
  	}
  	pdk.SetErrorString(string(data))
  	return 1
  }
proof:
  - cmd: "git grep -n --untracked 'func fail(' -- plugins"
    out: |
      plugins/hammerhead/main.go:178:func fail(code string, message string) int32 {
      plugins/komoot/main.go:96:func fail(code string, message string) int32 {
      plugins/strava/main.go:118:func fail(code string, message string) int32 {
checked: "Read plugins/hammerhead/main.go:175-188, plugins/komoot/main.go:94-104, plugins/strava/main.go:116-126, and plugins/sdk/host_http.go:1-154."
cost: "Identical Extism error-formatting helper is copied into every plugin binary instead of living in plugins/sdk."
fix: "Move Fail(code, message string) int32 into plugins/sdk/host_http.go (//go:build tinygo) and call sdk.Fail in the three plugins."
effort: S
severity: info
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-22
lens: L1
title: "dead: ComputePolyline in db/util/polyline.go has zero callers"
where:
  - "db/util/polyline.go:175-181"
quote: |
  // db/util/polyline.go:175-181
  func ComputePolyline(app core.App, r *core.Record) (string, error) {
  	geometry, err := ComputeTrailGeometry(app, r)
  	if err != nil {
  		return "", err
  	}
  	return geometry.Polyline, nil
  }
proof:
  - cmd: "git grep -n --untracked -w 'ComputePolyline' -- db plugins"
    out: "db/util/polyline.go:175:func ComputePolyline(app core.App, r *core.Record) (string, error) {"
checked: "Searched all db/ and plugins/ Go files (including tests) via git grep -w."
cost: "Dead exported wrapper left over after ComputeTrailGeometry / ApplyGeometryFields replaced it."
fix: "Delete ComputePolyline from db/util/polyline.go."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-23
lens: L1
title: "dead: GenerateHTML in db/util/email_templates.go has zero callers"
where:
  - "db/util/email_templates.go:63-65"
quote: |
  // db/util/email_templates.go:63-65
  func GenerateHTML(appUrl string, recipientName string, authorName string, notificationType NotificationType, metadata map[string]string) (string, error) {
  	return GenerateLocalizedHTML("en", appUrl, recipientName, authorName, notificationType, metadata)
  }
proof:
  - cmd: "git grep -n --untracked -w 'GenerateHTML' -- db plugins"
    out: "db/util/email_templates.go:63:func GenerateHTML(appUrl string, recipientName string, authorName string, notificationType NotificationType, metadata map[string]string) (string, error) {"
checked: "Searched all db/ and plugins/ files via git grep -w."
cost: "Dead exported wrapper superseded by GenerateLocalizedHTML."
fix: "Delete GenerateHTML from db/util/email_templates.go."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-24
lens: L1
title: "dead: ValidateConnectorStorageRedirect and TrackTransferPlan in db/pluginsystem/"
where:
  - "db/pluginsystem/policy.go:226-229"
  - "db/pluginsystem/protocol.go:194-197"
quote: |
  // db/pluginsystem/policy.go:226-229
  func ValidateConnectorStorageRedirect(connector ResolvedConnectorTarget, initial *url.URL, redirected *url.URL) error {
  	_, err := ConnectorStorageRedirectOrigin(connector, initial, redirected)
  	return err
  }

  // db/pluginsystem/protocol.go:194-197
  type TrackTransferPlan struct {
  	Format   string          `json:"format"`
  	Transfer HostRequestSpec `json:"transfer"`
  }
proof:
  - cmd: "git grep -n --untracked -w 'ValidateConnectorStorageRedirect' -- db plugins && git grep -n --untracked -w 'TrackTransferPlan' -- db plugins"
    out: |
      db/pluginsystem/policy.go:226:func ValidateConnectorStorageRedirect(connector ResolvedConnectorTarget, initial *url.URL, redirected *url.URL) error {
      db/pluginsystem/protocol.go:194:type TrackTransferPlan struct {
checked: "Searched all db/ and plugins/ files via git grep -w."
cost: "Dead exported function and struct in pluginsystem add unused surface area."
fix: "Remove ValidateConnectorStorageRedirect from db/pluginsystem/policy.go and TrackTransferPlan from db/pluginsystem/protocol.go."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-25
lens: L1
title: "dead: prepareRemoteTrailMedia and prepareRemoteListMedia in db/routes/remote_media_prefetch.go"
where:
  - "db/routes/remote_media_prefetch.go:123-126"
  - "db/routes/remote_media_prefetch.go:145-149"
quote: |
  // db/routes/remote_media_prefetch.go:123-126
  func prepareRemoteTrailMedia(app core.App, ctx context.Context, trail *core.Record, origin, remoteID string, data map[string]any, canonical map[string]canonicalRemoteSummitLog) (context.Context, func(), error) {
  	c := collectRemoteTrailMedia(app, trail, origin, remoteID, data)
  	return prepareCollectedRemoteTrailMedia(app, ctx, c, canonical)
  }
proof:
  - cmd: "git grep -n --untracked -w 'prepareRemoteTrailMedia' -- db plugins && git grep -n --untracked -w 'prepareRemoteListMedia' -- db plugins"
    out: |
      db/routes/remote_media_prefetch.go:123:func prepareRemoteTrailMedia(app core.App, ctx context.Context, trail *core.Record, origin, remoteID string, data map[string]any, canonical map[string]canonicalRemoteSummitLog) (context.Context, func(), error) {
      db/routes/remote_media_prefetch.go:145:func prepareRemoteListMedia(app core.App, ctx context.Context, list *core.Record, origin, remoteID string, data map[string]any) (context.Context, func(), error) {
checked: "Searched all db/ and plugins/ files via git grep -w."
cost: "Dead unexported helpers in remote_media_prefetch.go with zero callers."
fix: "Delete prepareRemoteTrailMedia and prepareRemoteListMedia from db/routes/remote_media_prefetch.go."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-26
lens: L1
title: "dead: categoryIDForActivityType in importer.go; test-only categoryIDForImport and CategoryFromProviderMapping"
where:
  - "db/plugins/importer/importer.go:935-937"
  - "db/plugins/importer/importer.go:948-951"
  - "db/plugins/importer/importer.go:971-973"
quote: |
  // db/plugins/importer/importer.go:935-937, 948-951, 971-973
  func categoryIDForImport(app core.App, item pluginsystem.TrailImport, mapping map[string]CategoryMappingValue) string {
  	return CategoryTargetForImport(app, item, mapping).CategoryID
  }
  ...
  func CategoryFromProviderMapping(app core.App, providerCategory string, mapping map[string]CategoryMappingValue) (string, bool) {
  	target, matched := CategoryTargetFromProviderMapping(app, providerCategory, mapping)
  	return target.CategoryID, matched
  }
  ...
  func categoryIDForActivityType(app core.App, activityType string) string {
  	return categoryTargetForActivityType(app, activityType).CategoryID
  }
proof:
  - cmd: "git grep -n --untracked -w 'categoryIDForActivityType\\|categoryIDForImport\\|CategoryFromProviderMapping' -- db plugins"
    out: |
      db/plugins/importer/importer.go:935:func categoryIDForImport(...)
      db/plugins/importer/importer_test.go:271:	if got := categoryIDForImport(...)
      db/plugins/importer/importer.go:948:func CategoryFromProviderMapping(...)
      db/plugins/importer/importer_test.go:317:	got, matched := CategoryFromProviderMapping(...)
      db/plugins/importer/importer.go:971:func categoryIDForActivityType(...)
checked: "Searched all db/ and plugins/ files via git grep -w."
cost: "categoryIDForActivityType is completely dead; categoryIDForImport and CategoryFromProviderMapping are test-only wrappers around CategoryTargetForImport / CategoryTargetFromProviderMapping (tests are still valuable if switched to call the real *Target* functions directly)."
fix: "Delete categoryIDForActivityType, and inline CategoryTargetForImport / CategoryTargetFromProviderMapping in importer_test.go so categoryIDForImport and CategoryFromProviderMapping can be removed."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-27
lens: L1
title: "test-only: processUnfollowActivity, processUnlikeActivity, SyncFirmsActiveFires, ScanDisturbanceTiles"
where:
  - "db/federation/undo.go:177-179,254-256"
  - "db/services/env/firms_ingestor.go:124-132"
  - "db/services/env/gfw_disturbance_scanner.go:52-60"
quote: |
  // db/federation/undo.go:177-179
  func processUnfollowActivity(app core.App, actor *core.Record, activity pub.Activity) error {
  	return undoFollow(app, actor, activity, nil)
  }

  // db/services/env/firms_ingestor.go:124-132
  func SyncFirmsActiveFires(ctx context.Context, app core.App, client *http.Client, feedURLs []string, now time.Time) (int, error) {
  	return SyncFirmsActiveFiresWithBroadcast(ctx, app, client, feedURLs, now, nil)
  }
proof:
  - cmd: "git grep -n --untracked -w 'processUnfollowActivity\\|processUnlikeActivity\\|SyncFirmsActiveFires\\|ScanDisturbanceTiles' -- db plugins"
    out: |
      db/federation/inbox_object_test.go:46:		{"follow", processUnfollowActivity},
      db/federation/inbox_object_test.go:47:		{"like", processUnlikeActivity},
      db/services/env/hazards_scanner_test.go:78:	count, err := env.SyncFirmsActiveFires(...)
      db/services/env/hazards_scanner_test.go:140:	created, err := env.ScanDisturbanceTiles(...)
checked: "Searched all db/ and plugins/ files via git grep -w."
cost: "Four 1-line wrapper functions exist solely for tests (the underlying tests in inbox_object_test.go and hazards_scanner_test.go remain valuable and can pass nil directly)."
fix: "Delete the 4 wrappers and update the two test files to call undoFollow/undoLike(..., nil) and *WithBroadcast(..., nil)."
effort: S
severity: info
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-28
lens: L1
title: "dead: unused instanceRef type alias in all 3 plugins and unused BoolOption in plugins/sdk"
where:
  - "plugins/hammerhead/types.go:5"
  - "plugins/komoot/types.go:9"
  - "plugins/strava/types.go:5"
  - "plugins/sdk/sync.go:22-24"
quote: |
  // plugins/hammerhead/types.go:5
  type instanceRef = sdk.InstanceRef

  // plugins/sdk/sync.go:22-24
  func BoolOption(options map[string]any, key string, fallback bool) bool {
  	return boolValue(options, key, fallback)
  }
proof:
  - cmd: "git grep -n --untracked -w 'instanceRef' -- plugins && git grep -n --untracked -w 'BoolOption' -- plugins"
    out: |
      plugins/hammerhead/types.go:5:type instanceRef = sdk.InstanceRef
      plugins/komoot/types.go:9:type instanceRef = sdk.InstanceRef
      plugins/strava/types.go:5:type instanceRef = sdk.InstanceRef
      plugins/sdk/sync.go:22:func BoolOption(options map[string]any, key string, fallback bool) bool {
checked: "Searched all plugins/ files (including READMEs and tests) via git grep -w."
cost: "Unused type aliases across 3 plugin packages and an undocumented unused SDK helper."
fix: "Remove unused instanceRef aliases from the 3 plugins (and remove BoolOption or document/test it if intended as part of the public SDK)."
effort: S
severity: info
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-29
lens: L1
title: "dead parameter: deleteSource bool in trailmerge.CanMerge is unused"
where:
  - "db/services/trailmerge/service.go:264-279"
quote: |
  // db/services/trailmerge/service.go:264-279
  func CanMerge(app core.App, actorID string, source *core.Record, target *core.Record, deleteSource bool) bool {
  	if actorID == "" || source == nil || target == nil {
  		return false
  	}
  	if source.Id == target.Id {
  		return false
  	}
  	if !canEditTrail(app, target, actorID) {
  		return false
  	}
  	if !canDeleteTrail(source, actorID) {
  		return false
  	}

  	return true
  }
proof:
  - cmd: "git grep -n --untracked -w 'CanMerge' -- db"
    out: |
      db/routes/trail_merge_routes.go:76:		if !trailmerge.CanMerge(e.App, userActor.Id, source, target, request.Settings.Delete) {
      db/services/trailmerge/service.go:203:		if !CanMerge(txApp, actor.Id, source, target, settings.Delete) {
      db/services/trailmerge/service.go:264:func CanMerge(app core.App, actorID string, source *core.Record, target *core.Record, deleteSource bool) bool {
checked: "Read db/services/trailmerge/service.go:200-280 and db/routes/trail_merge_routes.go:65-90."
cost: "deleteSource is accepted at every call site (including settings.Delete) but ignored inside CanMerge, which unconditionally enforces canDeleteTrail(source, actorID)."
fix: "Either remove deleteSource from CanMerge if deleting/merging always requires source ownership, or gate canDeleteTrail on deleteSource if non-destructive merges are permitted."
effort: S
severity: info
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-30
lens: L5
title: "TrailMerge route silently discards error from util.GetSafeActorContext"
where:
  - "db/routes/trail_merge_routes.go:80-84"
quote: |
  // db/routes/trail_merge_routes.go:80-84
  		ctx, err := util.GetSafeActorContext(e.Request, userActor)

  		if err := trailmerge.Merge(e.App, client, ctx, userActor, request.SourceTrailID, request.TargetTrailID, request.Settings); err != nil {
  			return apis.NewBadRequestError(err.Error(), err)
  		}
proof:
  - cmd: "git grep -n --untracked -w 'GetSafeActorContext' -- db"
    out: |
      db/routes/trail_merge_routes.go:80:		ctx, err := util.GetSafeActorContext(e.Request, userActor)
      db/util/activitypub.go:103:func GetSafeActorContext(r *http.Request, actor *core.Record) (context.Context, error) {
checked: "Read db/routes/trail_merge_routes.go:51-90."
cost: "err from util.GetSafeActorContext is immediately shadowed/overwritten on line 82; if GetSafeActorContext returns an error and nil ctx, trailmerge.Merge receives a nil context for ActivityPub delivery."
fix: "Check `if err != nil { return apis.NewBadRequestError(\"trail_merge_invalid_context\", err) }` before calling trailmerge.Merge."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-31
lens: L6
title: "Duplicated Europe/Bucharest timezone loader in trail_leaderboard.go and mountain_weather.go"
where:
  - "db/routes/trail_leaderboard.go:20-34"
  - "db/services/env/mountain_weather.go:76-82"
quote: |
  // db/routes/trail_leaderboard.go:25-34
  func bucharestLocation() *time.Location {
  	bucharestOnce.Do(func() {
  		loc, err := time.LoadLocation("Europe/Bucharest")
  		if err != nil {
  			loc = time.FixedZone("EET", 2*3600)
  		}
  		bucharestZone = loc
  	})
  	return bucharestZone
  }
proof:
  - cmd: "git grep -n --untracked 'Europe/Bucharest' -- db"
    out: |
      db/routes/trail_leaderboard.go:27:		loc, err := time.LoadLocation("Europe/Bucharest")
      db/services/env/mountain_weather.go:77:	loc, err := time.LoadLocation("Europe/Bucharest")
      db/services/env/mountain_weather.go:367:		"%s?latitude=%.4f&longitude=%.4f&elevation=%.0f&...&timezone=Europe%%2FBucharest",
checked: "Read db/routes/trail_leaderboard.go:20-35 and db/services/env/mountain_weather.go:76-83."
cost: "Minor duplication of tzdata-backed Bucharest location initialization across two packages."
fix: "Expose util.BucharestLocation() (embedding _ 'time/tzdata' once) and reuse it in routes and services/env."
effort: S
severity: info
confidence: verified
uncommitted: "no"
```

```yaml
id: GO-32
lens: L6
title: "Uncached FindCollectionByNameOrId calls on hot hooks and merge paths"
where:
  - "db/hooks/trail_reviews.go:155,163"
  - "db/services/trailmerge/service.go:1233,1294,1380,1434"
quote: |
  // db/hooks/trail_reviews.go:155,163
  		if actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors"); err == nil && actorsCol != nil {
  ...
  	if logsCol, err := app.FindCollectionByNameOrId("summit_logs"); err != nil || logsCol == nil {

  // db/services/trailmerge/service.go:1294
  	for _, sourceLog := range logs {
  ...
  		collection, err := ctx.App.FindCollectionByNameOrId("summit_logs")
proof:
  - cmd: "git grep -n --untracked 'FindCollectionByNameOrId' -- db/hooks/trail_reviews.go db/services/trailmerge/service.go"
    out: |
      db/hooks/trail_reviews.go:155:		if actorsCol, err := app.FindCollectionByNameOrId("activitypub_actors"); err == nil && actorsCol != nil {
      db/hooks/trail_reviews.go:163:	if logsCol, err := app.FindCollectionByNameOrId("summit_logs"); err != nil || logsCol == nil {
      db/services/trailmerge/service.go:1233:	collection, err := ctx.App.FindCollectionByNameOrId("summit_logs")
      db/services/trailmerge/service.go:1294:		collection, err := ctx.App.FindCollectionByNameOrId("summit_logs")
      db/services/trailmerge/service.go:1380:	collection, err := ctx.App.FindCollectionByNameOrId("comments")
      db/services/trailmerge/service.go:1434:	collection, err := ctx.App.FindCollectionByNameOrId("trail_like")
checked: "Read db/hooks/trail_reviews.go:154-166 and db/services/trailmerge/service.go:1232-1438."
cost: "Uncached collection metadata SQL queries run on every comment create/update and inside mergeExistingSummitLogs loops."
fix: "Switch to app.FindCachedCollectionByNameOrId and hoist collection lookup out of the mergeExistingSummitLogs loop."
effort: S
severity: info
confidence: verified
uncommitted: "yes"
```
