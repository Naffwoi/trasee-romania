# Verification Batch 04 (`GO-20`..`MAP-02`)

```yaml
id: GO-20
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (db/routes/trail_live_watch.go:495-505)"
proof_check: "git grep -n --untracked -w 'groupDefaultDisplayName\\|groupMemberPalette' -- db app web plugins scripts -> matched db/routes/trail_live_groups.go:33,99,161,288,356,360, db/routes/trail_live_watch.go:497,501, and doc comment app/lib/services/ble/sos_crypto_and_outbox.dart:18"
guards_checked: "Checked db/routes/trail_live_watch.go:484-513 and db/routes/trail_live_groups.go:349-379; both compute identical updatedStr, trimmed displayName fallback (groupDefaultDisplayName), and colorHex fallback (groupMemberPalette[0]), with WatchMemberDto intentionally omitting PII/device fields"
wrong_part: ""
reason: "Both WatchMemberDto and GroupMemberDto mapping loops duplicate the same timestamp, displayName, and colorHex normalization; extracting a small shared helper is a clean info-level simplification."
verified_removable_lines: 6
```

```yaml
id: GO-21
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (plugins/hammerhead/main.go:178-186, plugins/komoot/main.go:96-104, plugins/strava/main.go:118-126)"
proof_check: "git grep -n --untracked 'func fail(' -- plugins db -> matched exactly plugins/hammerhead/main.go:178, plugins/komoot/main.go:96, and plugins/strava/main.go:118; git grep -n --untracked -w 'fail' -- plugins -> all callers are inside //go:build tinygo main.go files"
guards_checked: "Checked plugins/sdk/host_http.go (already //go:build tinygo, imports encoding/json and extism/go-pdk) and plugins/sdk/types.go (PluginError already defined and aliased as pluginError in all 3 plugins); no non-tinygo callers exist"
wrong_part: ""
reason: "All three WASM plugins duplicate the exact 9-line fail(code, message) helper; moving sdk.Fail into plugins/sdk/host_http.go removes two duplicate copies cleanly at info severity."
verified_removable_lines: 18
```

```yaml
id: GO-22
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/util/polyline.go:175-181)"
proof_check: "git grep -n --untracked -w 'ComputePolyline' -- app web db plugins scripts Makefile .github -> matched only db/util/polyline.go:175"
guards_checked: "Checked db/ and plugins/ including tests and ApplyGeometryFields in db/util/polyline.go:184; callers use ComputeTrailGeometry or ApplyGeometryFields directly and ComputePolyline has zero callers"
wrong_part: ""
reason: "ComputePolyline is an unreferenced dead wrapper around ComputeTrailGeometry with zero callers anywhere in the repository."
verified_removable_lines: 7
```

```yaml
id: GO-23
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/util/email_templates.go:63-65)"
proof_check: "git grep -n --untracked -w 'GenerateHTML' -- app web db plugins scripts Makefile .github -> matched only db/util/email_templates.go:63"
guards_checked: "Checked all callers across db/, plugins/, scripts/, Makefile, and .github; callers use GenerateLocalizedHTML directly and GenerateHTML has zero callers"
wrong_part: ""
reason: "GenerateHTML is an unreferenced dead wrapper around GenerateLocalizedHTML(\"en\", ...) with zero callers."
verified_removable_lines: 3
```

```yaml
id: GO-24
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/pluginsystem/policy.go:226-229, db/pluginsystem/protocol.go:194-197)"
proof_check: "git grep -n --untracked -w 'ValidateConnectorStorageRedirect' -- app web db plugins scripts -> matched only db/pluginsystem/policy.go:226; git grep -n --untracked -w 'TrackTransferPlan' -- app web db plugins scripts -> matched only db/pluginsystem/protocol.go:194"
guards_checked: "Checked plugins/sdk/types.go and db/pluginsystem/* including tests; callers use ConnectorStorageRedirectOrigin directly, and TrackTransferPlan is absent from plugins/sdk/types.go and unused on the host side"
wrong_part: ""
reason: "Both ValidateConnectorStorageRedirect and TrackTransferPlan have zero references across the repository."
verified_removable_lines: 8
```

```yaml
id: GO-25
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/routes/remote_media_prefetch.go:123-126)"
proof_check: "git grep -n --untracked -w 'prepareRemoteTrailMedia' -- app web db plugins scripts -> matched only db/routes/remote_media_prefetch.go:123; git grep -n --untracked -w 'prepareRemoteListMedia' -- app web db plugins scripts -> matched only db/routes/remote_media_prefetch.go:145"
guards_checked: "Checked db/routes/remote_media_prefetch.go:123-149 and callers across db/; callers use prepareCollectedRemoteTrailMedia / prepareRemoteMedia directly, leaving both wrapper helpers unreferenced"
wrong_part: ""
reason: "Both prepareRemoteTrailMedia (4 lines) and prepareRemoteListMedia (5 lines) in db/routes/remote_media_prefetch.go have zero callers."
verified_removable_lines: 9
```

```yaml
id: GO-26
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/plugins/importer/importer.go:935-937,948-951,971-973)"
proof_check: "git grep -n --untracked -w 'categoryIDForActivityType\\|categoryIDForImport\\|CategoryFromProviderMapping' -- app web db plugins scripts -> matched importer.go:935,948,971 and importer_test.go:271,317,322"
guards_checked: "Checked db/plugins/importer/importer.go and db/plugins/importer/importer_test.go:271,317; categoryIDForActivityType has zero callers (even in tests), while categoryIDForImport and CategoryFromProviderMapping are called only in importer_test.go"
wrong_part: ""
reason: "categoryIDForActivityType is completely dead (3 removable lines), and categoryIDForImport / CategoryFromProviderMapping are thin wrappers used only by importer_test.go."
verified_removable_lines: 3
```

```yaml
id: GO-27
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (db/federation/undo.go:177-179, db/services/env/firms_ingestor.go:124-132)"
proof_check: "git grep -n --untracked -w 'processUnfollowActivity\\|processUnlikeActivity\\|SyncFirmsActiveFires\\|ScanDisturbanceTiles' -- app web db plugins scripts -> matched definitions in undo.go:177,254, firms_ingestor.go:124, gfw_disturbance_scanner.go:52 and test-only callers in inbox_object_test.go:46,47 and hazards_scanner_test.go:78,140"
guards_checked: "Checked db/federation/undo.go:254-256 and db/services/env/gfw_disturbance_scanner.go:52-60 as well; production callers invoke undoFollow, undoLike, SyncFirmsActiveFiresWithBroadcast, and ScanDisturbanceTilesWithBroadcast directly"
wrong_part: ""
reason: "All four nil-callback wrappers have zero production callers and are referenced exclusively in unit tests; info severity with 0 dead-only removable lines per L1 rules."
verified_removable_lines: 0
```

```yaml
id: GO-28
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (plugins/hammerhead/types.go:5, plugins/sdk/sync.go:22-24)"
proof_check: "git grep -n --untracked -w 'instanceRef' -- plugins -> matched only hammerhead/types.go:5, komoot/types.go:9, strava/types.go:5; git grep -n --untracked -w 'BoolOption' -- plugins db -> matched only plugins/sdk/sync.go:22"
guards_checked: "Checked plugins/hammerhead/types.go:5, plugins/komoot/types.go:9, plugins/strava/types.go:5, and plugins/sdk/sync.go:22-24; none are referenced anywhere in production or test code"
wrong_part: ""
reason: "The three unexported instanceRef aliases and sdk.BoolOption have zero callers across plugins and db."
verified_removable_lines: 6
```

```yaml
id: GO-29
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (db/services/trailmerge/service.go:264-279)"
proof_check: "git grep -n --untracked -w 'CanMerge' -- db app web plugins scripts -> matched trail_merge_routes.go:76, service.go:203,264, trail_merge_permissions_test.go:36, and trail_merge_shared_target_test.go:19"
guards_checked: "Checked db/trail_merge_permissions_test.go:35-38, which loops deleteSource in [false, true] and asserts CanMerge returns false when source is owned by another actor regardless of deleteSource"
wrong_part: ""
reason: "deleteSource bool in trailmerge.CanMerge is never read in the function body, and permissions tests confirm source ownership is always enforced even when deleteSource is false."
verified_removable_lines: 0
```

```yaml
id: GO-30
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (db/routes/trail_merge_routes.go:80-84)"
proof_check: "git grep -n --untracked -w 'GetSafeActorContext' -- db -> matched trail_merge_routes.go:80 and 22 other call sites; db/routes/trail_merge_routes.go:80-82 confirms err is overwritten on line 82 without checking"
guards_checked: "Checked db/util/network.go:382-399 and db/routes/trail_merge_routes.go:57-85; userActor is non-nil after line 57-60 FindFirstRecordByData succeeds, so GetSafeActorContext will not error in normal HTTP calls, though silently discarding err violates error-checking invariants and would pass nil ctx into trailmerge.Merge if userActor were ever nil"
wrong_part: ""
reason: "util.GetSafeActorContext's error is silently discarded before shadowing err in trailmerge.Merge; mitigated to low severity because line 57 ensures userActor is non-nil on valid requests."
verified_removable_lines: 0
```

```yaml
id: GO-31
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (db/routes/trail_leaderboard.go:25-34)"
proof_check: "git grep -n --untracked 'Europe/Bucharest' -- db plugins scripts -> matched db/routes/trail_leaderboard.go:27, db/services/env/mountain_weather.go:77 (plus URL query at 367 and test helpers)"
guards_checked: "Checked db/routes/trail_leaderboard.go:20-34 and db/services/env/mountain_weather.go:76-82; both load Europe/Bucharest with identical time.FixedZone(\"EET\", 2*3600) fallback, and only trail_leaderboard.go imports _ \"time/tzdata\""
wrong_part: ""
reason: "Two separate packages duplicate the Europe/Bucharest loader with EET fallback; consolidating into a shared util helper with embedded tzdata is a clean info-level improvement."
verified_removable_lines: 0
```

```yaml
id: GO-32
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (db/hooks/trail_reviews.go:155,163, db/services/trailmerge/service.go:1289-1294)"
proof_check: "git grep -n --untracked 'FindCollectionByNameOrId' -- db/hooks/trail_reviews.go db/services/trailmerge/service.go -> matched all 6 cited lines (trail_reviews.go:155,163 and service.go:1233,1294,1380,1434)"
guards_checked: "Checked ResolveCommentVerification callers (db/hooks/trail_reviews.go:236 on comment hooks) and FindCachedCollectionByNameOrId usage across db/routes and db/hooks; service.go:1294 sits inside the for _, sourceLog := range logs loop"
wrong_part: ""
reason: "All six collection lookups use uncached FindCollectionByNameOrId instead of FindCachedCollectionByNameOrId, including inside the mergeExistingSummitLogs loop."
verified_removable_lines: 0
```

```yaml
id: MAP-01
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/base/trail_map.dart:109-115,134-144,298, app/lib/util/region/proxy_style_rewriter.dart:54, app/lib/routes/trail_detail_map_screen.dart:347)"
proof_check: "git grep -n --untracked -w 'TrailMap' -- app/lib/routes/trail_detail_map_screen.dart -> matched line 347; ls -lh app/assets/map/ -> wanderer_dark.json 262K, wanderer_light.json 260K"
guards_checked: "Checked app/lib/components/base/trail_map.dart:103-149 (no memoization on _composeStyle or overlayAttributionsFromStyleJson), app/lib/util/map/overlay_style_diff.dart:54-61 (calls jsonDecode again), and app/lib/routes/trail_detail_map_screen.dart:694-700 (elevation profile onScrubChanged calls setState on every drag update, rebuilding TrailMap)"
wrong_part: ""
reason: "Confirmed: every TrailMap.build synchronously performs 3 jsonDecode and 2 jsonEncode passes over ~260 KB style JSON (unlike TrailCollectionMap which caches attributions), triggered on every elevation scrub frame and sheet drag; calibrated to medium per rubric (real CPU/GC waste with concrete trigger, not O(n) per-GPS-fix track growth or functional wrong-behavior bug)."
verified_removable_lines: 0
```

```yaml
id: MAP-02
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/map/route_segment_layer.dart:63-85,218-225, app/lib/routes/route_planner_screen.dart:882-891)"
proof_check: "git grep -n --untracked -w 'RouteSegmentLayer' -- app/lib -> matched route_segment_layer.dart:14,15 and route_planner_screen.dart:112; git grep -n --untracked 'setStyle' -- app/lib/routes/route_planner_screen.dart -> 0 matches"
guards_checked: "Checked route_segment_layer.dart:61-85, trail_view_layer.dart:240-247, route_segment_layer_test.dart:174-184 (asserts reloaded.count('upload')==1 instead of addSource/addLayer), and maplibre_android/maplibre_ios didUpdateWidget (does not reload initStyle); RoutePlannerScreen currently has no setStyle() call"
wrong_part: ""
reason: "Confirmed latent bug in RouteSegmentLayer.update: line 84 checks (!_added) instead of (!_added || !identical(style, _style)), contradicting lines 61-62 and failing to re-add the source and 6 layers on a fresh StyleController (masked by a flawed unit test assertion at route_segment_layer_test.dart:182). Downgraded from high to medium because RoutePlannerScreen does not currently call setStyle() in normal use."
verified_removable_lines: 0
```
