# Adversarial Verification — Batch 03 (`GO-05`..`GO-19`)

```yaml
id: GO-05
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (db/routes/trail_live_store_bridge.go:190-203)"
proof_check: "git grep -n --untracked -w 'HydrateLiveMemoryStore' -- db -> 5 matches: db/routes/trail_live.go:208,2162; db/routes/trail_live_sos_tombstone.go:148; db/routes/trail_live_store_bridge.go:190; db/sqlite_tuning.go:58"
guards_checked: "EnsureHydrated (db/services/live/memory_store.go:292-308) skips hydrated.Store(true) only if loader returns an error, but HydrateLiveMemoryStore ignores errors on all 4 queries (if ...; err == nil) and returns nil unconditionally. Callers MySos (trail_live_sos_tombstone.go:148-150) and startLiveMemoryLifecycle (sqlite_tuning.go:58-60) have unreachable err != nil branches; MySos lines 152-162 still re-query sos_alerts directly and return 503 on SQLite failure, whereas LiveMemoryStore-backed Heartbeat/State/Summary permanently serve empty cached SOS/reports if hydration fails silently."
wrong_part: ""
reason: "Verbatim quotes and callers verified. Downgraded from high to medium per §6 rubric because SQLite hydration failure is a latent error-path trigger (not hit in normal error-free use) that permanently desyncs RAM state from SQLite and renders caller error checks dead."
verified_removable_lines: 0
```

```yaml
id: GO-06
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (db/services/live/memory_store.go:485-496)"
proof_check: "git grep -n --untracked -w 'CountActiveNearbyUsers\\|resolveTrailCorridorCached' -- db -> matches db/routes/trail_live.go:434,435; db/routes/trail_live_store_bridge.go:273; db/services/live/memory_store.go:10,462,464; plus memory_store_test.go:84,91,97,233"
guards_checked: "PutTrailCorridor caches decoded trails.polyline in a 512-trail LRU (memory_store.go:541-561), and trails.polyline is Douglas-Peucker simplified on save via SimplifyLatLonMeters (db/util/polyline.go:150). However, CountActiveNearbyUsers runs on every Heartbeat and State (trail_live.go:538,599), allocates GridCellsForBBox over the full rectangular trail bounding box, scans every cell under gridMu.RLock(), and runs DistanceToCorridorMeters over all polyline segments for each candidate. resolveTrailCorridorCached also lacks negative caching for missing/empty trailIDs."
wrong_part: ""
reason: "Verbatim quote and hot-path callers verified. Downgraded from high to medium because trails.polyline is already simplified (not unbounded raw 1Hz GPX growing per GPS fix), making this server-side per-heartbeat bbox allocation and segment projection waste."
verified_removable_lines: 0
```

```yaml
id: GO-07
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/services/live/memory_store.go:1079-1089)"
proof_check: "git grep -n --untracked -w 'QueryActiveSos' -- db -> 2 matches: db/routes/trail_live.go:443; db/services/live/memory_store.go:1073"
guards_checked: "QueryActiveSos is called on every Heartbeat and State via queryLiveSnapshotFromStore. When s.sosByID is non-empty, lines 1083-1089 allocate activeResp := make(map[string]bool, len(rmap)) and iterate rmap for every active SOS before checking callerDeviceHash, trailID, or 5km Haversine proximity, discarding activeResp if matched is false. Mitigated when 0 SOS alerts are active globally."
wrong_part: ""
reason: "Verified verbatim; downgraded from medium to low because zero work/allocations occur when no SOS is active and active SOS count is small, making this a clean hot-path allocation optimization."
verified_removable_lines: 0
```

```yaml
id: GO-08
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (db/routes/trail_live.go:2087-2092, 2137)"
proof_check: "git grep -n --untracked 'idx_push_subscriptions_last_seen\\|trail-live-gc' -- db -> db/main.go:522,524; db/migrations/1793610000_push_subscriptions_last_seen.go:22,23,40; plus migration test"
guards_checked: "Migration 1793610000 added idx_push_subscriptions_last_seen on `last_seen` and backfilled empty last_seen rows; PushSubscribe sets last_seen. Wrapping last_seen in COALESCE(NULLIF(last_seen, ''), NULLIF(updated, ''), created) defeats the index on the 2-min cron (*/2 * * * *), purgeIdlePushSubscriptions and ReportStalePushEndpoints issue per-row UPDATE/DELETE statements outside a transaction, and purgeDisallowedPushSubscriptions performs a full table scan every 2 minutes."
wrong_part: ""
reason: "Verified verbatim; real recurring DB scan and N+1 write waste on a 2-minute cron job."
verified_removable_lines: 0
```

```yaml
id: GO-09
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (db/routes/trail_leaderboard.go:179-188)"
proof_check: "git grep -n --untracked -w 'ReadRecordGPXPoints' -- db -> 5 matches: db/hooks/summit_log_ascent.go:300,408,409; db/routes/trail_highlights.go:387; db/routes/trail_leaderboard.go:180"
guards_checked: "Public GET /api/v1/live/trail/{id}/leaderboard is rate-limited by s.Leaderboard/s.LeaderboardIP (trail_live_public.go:343-347), but has no summit-coordinate or query-result cache. Note that callerChronological (me.lastSeconds/previousSeconds) uses caller's all-time verified logs even for period=month/friends, so SQL filtering for rows requires keeping a small caller-specific query."
wrong_part: ""
reason: "Verified verbatim. Downgraded from high to medium because this is a rate-limited read endpoint rather than per-GPS-fix work or a behavior bug, while per-request GPX XML parsing and full verified summit_logs loading remain concrete waste."
verified_removable_lines: 0
```

```yaml
id: GO-10
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (db/routes/trail_highlights.go:387-397, 543-547)"
proof_check: "git grep -n --untracked -w 'loadTrailTrackCoords\\|projectPointOntoTrack' -- db -> db/routes/trail_highlights.go:379,410,463"
guards_checked: "GetTrailHighlights caps highlights at 500 and slices tips to maxTipsPerHighlight in Go (line 577), but loads all hidden=0 trail_highlight_tips rows via All(&tipRecords) and resolves all tip author names before truncating. evaluateTrailGpsVerification is invoked on 3 write endpoints (lines 671, 819, 1033) and loadTrailTrackCoords calls ReadRecordGPXPoints before checking trails.polyline (note: if switching to polyline, check PolylineToleranceMeters against the 50m verification radius)."
wrong_part: ""
reason: "Verified verbatim; unbounded tip fetch + author lookup before Go-side slicing and repeated GPX disk XML parsing on highlight/tip/photo writes."
verified_removable_lines: 0
```

```yaml
id: GO-11
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (db/services/trailmerge/service.go:660-667)"
proof_check: "git grep -n --untracked -w 'geometryWarnings\\|buildMergedCommentText' -- db -> db/services/trailmerge/service.go:666,1389,1459,1548"
guards_checked: "suggestForManualSelection has no cap on trailIDs and calls geometryWarnings(app, other, candidate) in an O(n^2) loop, re-parsing/re-loading coordinates 2*n*(n-1) times despite chooseTargetTrail already loading coordsByTrailID (lines 344, 367). Confirmed N+1 queries in buildTargetSelectionStats (lines 346-365, 5 CountRecords per trail), sharedTrails loop (lines 980-993, FindRecordById per share), and buildMergedCommentText (lines 1548-1561, FindRecordById per comment). Note: FindCollectionByNameOrId calls at lines 1233, 1294, 1380, 1434 are outside loops."
wrong_part: ""
reason: "Verified verbatim across all 4 cited regions; concrete O(n^2) geometry reload and N+1 SQL queries in trail merge suggest/execute paths."
verified_removable_lines: 0
```

```yaml
id: GO-12
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/routes/trail_live_store_bridge.go:306-322)"
proof_check: "git grep -n --untracked -w 'computeLiveStateHash' -- db -> db/routes/trail_live.go:539,600; db/routes/trail_live_store_bridge.go:306"
guards_checked: "QueryVisibleReports (memory_store.go:990-995) and QueryActiveSos (memory_store.go:1105-1110) already sort deterministically (CreatedAt desc, ID desc). Only Heartbeat and State call computeLiveStateHash (via queryLiveSnapshotFromStore), and tests (trail_live_test.go:354-374) only assert 16-char hex length and equality across matching heartbeats. Note: inputs are sorted by CreatedAt desc then ID desc rather than ID asc, so removing repIdx/sosIdx changes hash order once per client cache."
wrong_part: ""
reason: "Verified verbatim; allocating and sorting index slices on already deterministically sorted slices is a small redundant per-heartbeat cost."
verified_removable_lines: 0
```

```yaml
id: GO-13
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (db/services/env/firms_ingestor.go:108-114)"
proof_check: "git grep -n --untracked -w 'LoadPublicTrailCorridors' -- db -> db/services/env/firms_ingestor.go:150; db/services/env/gfw_disturbance_scanner.go:77; db/services/env/types.go:64"
guards_checked: "firms-wildfire-sync runs every 30 min (db/main.go:568, */30 * * * *) under a 45s timeout; fetchFirmsFeedCSV caps CSV body at 16MB and filters to Romania bbox, but deduplicates *cluster via O(n^2) Haversine; LoadPublicTrailCorridors loads full *core.Record rows for all public trails with polyline != '' instead of selecting only id and polyline."
wrong_part: ""
reason: "Verified verbatim; O(n^2) detection dedup and full-record trail table load on a 30-min cron with a 45s timeout."
verified_removable_lines: 0
```

```yaml
id: GO-14
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/routes/trail_live.go:301-320; db/routes/trail_live_store_bridge.go:77-94)"
proof_check: "git grep -n --untracked -w 'toTrailReportDto\\|cachedReportToDto\\|toSosAlertDto\\|cachedSosToDto' -- db -> 18 matches: 4 defs (trail_live.go:301,362; trail_live_store_bridge.go:77,148) + 14 call sites in trail_live.go and trail_live_sos_relay.go"
guards_checked: "Field-by-field comparison confirms toTrailReportDto (trail_live.go:301-360) and toSosAlertDto (trail_live.go:362-412) are behaviorally identical to cachedReportToDto(recordToCachedReport(rec)) and cachedSosToDto(recordToCachedSos(rec), ...)."
wrong_part: ""
reason: "Verified verbatim. Downgraded from medium to low because this is 2 duplicated mapper pairs with identical current behavior (not 3+ places or active drift)."
verified_removable_lines: 100
```

```yaml
id: GO-15
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (db/routes/trail_highlights.go:1252-1255; db/util/image_exif_strip.go:50-53)"
proof_check: "git grep -n --untracked 'StripImageMetadata\\|stripTrailViewPhotoMetadata' -- db -> 24 matches: trail_highlights.go:1021,1213; trail_live.go:684; util/image_exif_strip.go:23; plus unit tests"
guards_checked: "stripHighlightJPEGSegments (51 lines) and stripHighlightWebPChunks (41 lines) duplicate util/image_exif_strip.go's stripJPEGSegments and stripWebPChunks verbatim aside from error values; trail_highlights.go additionally accepts PNG, 5MB cap, and runs jpeg/png.DecodeConfig (already drifted from util/image_exif_strip.go)."
wrong_part: ""
reason: "Verified verbatim; security-sensitive EXIF/GPS metadata stripping binary parsers are duplicated across two files with existing DecodeConfig drift inside a 1380-line route file."
verified_removable_lines: 95
```

```yaml
id: GO-16
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/routes/trail_live_public.go:287-288, 302-307)"
proof_check: "git grep -n --untracked -w 'verifyLiveInternalSecret' -- db/routes -> 34 matches: 1 def (trail_live.go:219), 1 in RequireLiveInternalProxy (trail_live.go:234), 1 in /live/map/ancpi-status wrapper (trail_live_public.go:303), and 31 at the top of TrailLiveHandler methods (trail_live.go, trail_highlights.go, trail_env.go, trail_leaderboard.go, trail_live_groups.go, trail_live_sos_relay.go, trail_live_sos_tombstone.go, trail_live_watch.go)"
guards_checked: "All /live/* routes sit under internal.BindFunc(RequireLiveInternalProxy) and all /api/v1/live/* routes wrap handlers with wrapPublicLiveRoute (which sets trusted context so verifyLiveInternalSecret returns nil). Direct unit tests (e.g. TestTrailLiveInternalSecretProtectionAndCollectionRules in trail_live_test.go:110) invoke handler methods directly without router middleware and must be updated to route through mux or RequireLiveInternalProxy if inline checks are removed. Actual redundant count is 32 (31 handler methods + 1 /map/ancpi-status wrapper) rather than 29."
wrong_part: ""
reason: "Verified verbatim; all 32 inline checks duplicate group/wrapper middleware (with minor count note 32 vs 29)."
verified_removable_lines: 95
```

```yaml
id: GO-17
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/util/geo.go:5-14; db/util/distance.go:5-18)"
proof_check: "git grep -n --untracked -w 'HaversineDistance\\|DistanceToCorridorMeters' -- db -> matches db/util/geo.go:5, db/util/distance.go:5, db/services/live/spatial_grid.go:89, db/services/env/types.go:98, plus callers in hooks, util, routes, services; plus pointToSegmentProjectionMeters in db/plugins/importer/importer.go:376"
guards_checked: "HaversineDistance and HaversineDistanceMeters compute the exact same earthRadius=6371000m formula. live.DistanceToCorridorMeters ([][2]float64) and env.DistanceToCorridorMeters ([][]float64) compute the same planar point-to-polyline distance."
wrong_part: ""
reason: "Verified verbatim; clean consolidation of duplicate Haversine and polyline projection helpers."
verified_removable_lines: 40
```

```yaml
id: GO-18
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (db/routes/account.go:102-108; db/routes/device_session.go:90-96)"
proof_check: "git grep -n --untracked -w 'accountDeleteRateLimiter\\|deviceSessionFailLimiter\\|highlightLimitersBySet' -- db -> db/routes/account.go:102; db/routes/device_session.go:90; db/routes/trail_highlights.go:99"
guards_checked: "live.SlidingWindowLimiter (db/services/live/rate_limiter.go:29-227) already implements 32-shard Check(key, now) and Peek(key, now) with bounded eviction, and live.LiveRateLimiterSet holds endpoint limiters. accountDeleteRateLimiter and deviceSessionFailLimiter duplicate sliding-window slice tracking with 4096-entry pruning, while highlightLimitersBySet retains *live.LiveRateLimiterSet pointers in an unbounded package-level sync.Map."
wrong_part: ""
reason: "Verified verbatim; 3 duplicated/sidecar rate-limiter implementations across routes instead of reusing live.SlidingWindowLimiter and LiveRateLimiterSet."
verified_removable_lines: 130
```

```yaml
id: GO-19
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/routes/trail_leaderboard.go:98-129)"
proof_check: "git grep -n --untracked -w 'resolveLeaderboardCallerActorID\\|ResolveOptionalActorID' -- db -> 14 matches: live_actor_auth.go:310; trail_leaderboard.go:98,172; trail_highlights.go:200; trail_live_public.go:215; plus live_actor_auth_test.go"
guards_checked: "resolveLeaderboardCallerActorID duplicates ResolveOptionalActorID (live_actor_auth.go:310-343) except for sorting -is_local instead of filtering is_local = 1 (trail_leaderboard_test.go:63 sets is_local = true). In trail_merge_routes.go, line 24 (TrailMergeSuggest) needs only userActor.Id while line 57 (TrailMerge) requires the full *core.Record for GetSafeActorContext and trailmerge.Merge."
wrong_part: ""
reason: "Verified verbatim; clean removal of resolveLeaderboardCallerActorID in favor of ResolveOptionalActorID (and caching actor ID lookup in TrailMergeSuggest)."
verified_removable_lines: 32
```
