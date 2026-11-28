# Adversarial Verification — Batch 01 (`CORE-01`..`CORE-15`)

## CORE-01
```yaml
id: CORE-01
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/services/outbox/live_outbox.dart:746-757; app/lib/provider/auth_provider.dart:334-335)"
proof_check: "git grep -n --untracked -w 'ownerUserId' -- app/lib/services/outbox -> 7 matches in live_outbox.dart (447, 469, 506, 558, 605, 698, 749) and 7 in live_outbox_store.dart (74, 90, 119, 133, 148, 196, 208)"
guards_checked: "Checked LiveOutboxNotifier.flush/_runFlushLoop/_initialize/onAppResumed, liveOutboxCurrentUserIdProvider (delegates to currentAccountId(store)), Auth.build/_expireSession/logout in auth_provider.dart, and live_outbox_test.dart (992-1037). No guard skips owned items when currentUser == null, and tests only cover userA->userB and null->userA."
wrong_part: ""
reason: "When a session expires in Auth.build (335) or _expireSession (409), box.removeAll() clears UserEntity so currentAccountId(store) returns null while Auth deliberately preserves unsynced trails via releaseStaleTrailsToGuestProvider. Any subsequent LiveOutboxNotifier._flushOnce (on app resume, connectivity return, or 5m timer) evaluates owner != null && owner != currentUser as true and permanently deletes the expired user's queued items and photo files before they can sign back in."
verified_removable_lines: 0
```

## CORE-02
```yaml
id: CORE-02
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/util/navigation/smart_outdoor_prefs_store.dart:288-301; app/lib/routes/connected_devices_screen.dart:338-341)"
proof_check: "git grep -n --untracked -w 'SmartOutdoorPrefsStore' -- app/lib -> matches in peak_finder_sheet.dart, settings_tab.dart, navigation_screen.dart, settings_notifications_screen.dart, massif_offline_pack_service.dart, outdoor_tokens.dart, smart_outdoor_prefs_store.dart"
guards_checked: "Checked SmartOutdoorPrefsStore (no queue/mutex; fixed $fileName.tmp), SunModeNotifier/SmartOutdoorPrefsNotifier/WifiAutoDownloadSavedNotifier/SettingsNotificationsScreen/SettingsOfflineRegionsScreen (each maintains its own independent _writeChain), ConnectedDevicesScreen._saveWeights (no write chain), PeakFinderSheet._persistOffset (no write chain), NavigationScreen._toggleScreenTimeoutMode (saves cached _outdoorPrefs without reloading). Known decision SmartOutdoorPrefsStore-avoids-ObjectBox-schema-churn justifies JSON storage, not unserialized concurrent writes."
wrong_part: ""
reason: "SmartOutdoorPrefsStore.save uses a single fixed smart_outdoor_prefs.json.tmp path with no store-level FIFO queue and swallows exceptions. Separate writers either maintain per-widget _writeChain instances or have no serialization at all, so concurrent load->save cycles can clobber sibling fields or collide on the shared .tmp rename. Downgraded from high to medium because overlapping writes across separate screens are a concurrency risk/desync rather than guaranteed on every single-screen tap."
verified_removable_lines: 0
```

## CORE-03
```yaml
id: CORE-03
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/main.dart:1060-1079; app/lib/theme/outdoor_tokens.dart:223-229)"
proof_check: "git grep -n --untracked -w 'sunModeProvider\\|themeModeProvider' -- app/lib -> matches in main.dart (1061-1062), settings_appearance_screen.dart (9, 17, 18, 69), outdoor_tokens.dart (254), trail_map.dart, gps_diagnostics_sheet.dart, activity_heatmap_screen.dart, navigation_screen.dart, map_style_json_provider.dart, local_settings_provider.g.dart"
guards_checked: "Checked main() pre-runApp setup (pre-loads WelcomeSeenStore but NOT SmartOutdoorPrefsStore), LocalSettingsNotifier (sync ObjectBox read in build()), and SunModeNotifier (returns false synchronously and hydrates asynchronously via _hydrate). Known decision justifies SmartOutdoorPrefsStore over ObjectBox schema churn, not async post-runApp hydration."
wrong_part: ""
reason: "themeModeProvider reads ObjectBox synchronously on the first frame while SunModeNotifier.build() returns false and hydrates from smart_outdoor_prefs.json asynchronously. When dark/system theme and Sun Mode are both enabled, MaterialApp.router renders dark theme on initial frame(s) then flashes to ThemeMode.light/sunTheme after _hydrate completes. Downgraded from high to medium because it is a brief visual cold-start theme flash / split-state desync rather than a functional failure."
verified_removable_lines: 0
```

## CORE-04
```yaml
id: CORE-04
verdict: PARTLY
verified_severity: low
quote_check: "PASS (app/lib/main.dart:68-110; lines 92-101 CookieJar and comment omitted between line 90 and line 102)"
proof_check: "git grep -n --untracked -w 'getApplicationDocumentsDirectory' -- app/lib/main.dart app/lib/util/crash_log.dart app/lib/util/crash_loop_guard.dart app/lib/services/tile_proxy_server.dart app/lib/provider/glyph_sprite_cache_provider.dart -> 4 call sites (main.dart:80, glyph_sprite_cache_provider.dart:42 via TileProxyServer.start, crash_log.dart:34, crash_loop_guard.dart:60)"
guards_checked: "Checked main.dart:68-125, CrashLog.init, CrashLoopGuard.onLaunch, trustUserCaCertificates, TileProxyServer.start, resetStaleServerUsers (line 146 early-returns if staleUsers.isEmpty), BreadcrumbSlabStore.forDirectory, WelcomeSeenStore.forDirectory."
wrong_part: "installCrashLogging() and CrashLoopGuard.instance.onLaunch() cannot safely run concurrently with/after trustUserCaCertificates() or openStore() because Wave F E1/E0b deliberately initializes crash logging first before anything that can crash; trustUserCaCertificates() must precede TileProxyServer; and resetStaleServerUsers() already early-returns at line 146 when no stale rows exist."
reason: "main() does make 4 redundant getApplicationDocumentsDirectory() platform-channel calls and awaits getApplicationSupportDirectory() + cookieDir checks sequentially instead of resolving appDocDir/appSupportDir once in parallel. However, the crash-safety/TLS/ObjectBox/proxy ordering is deliberate and resetStaleServerUsers already skips work when clean, making the remaining improvement a small startup micro-optimization (low)."
verified_removable_lines: 0
```

## CORE-05
```yaml
id: CORE-05
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/store/local_trail_store.dart:70, 407, 1138, 1455, 1934)"
proof_check: "wc -l app/lib/store/local_trail_store.dart -> 2288 app/lib/store/local_trail_store.dart"
guards_checked: "Inspected section boundaries in local_trail_store.dart: pure decisions (69-405), write path (406-1135), owner-scoped reads (1137-1452), drain bookkeeping (1454-1929), and guest store helpers (36-68, 1930-2288)."
wrong_part: ""
reason: "local_trail_store.dart is a 2,288-line god file combining 5 distinct domains along clean existing comment boundaries. Splitting along those seams with a barrel re-export preserves all existing imports and improves maintainability and safe modification."
verified_removable_lines: 0
```

## CORE-06
```yaml
id: CORE-06
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/theme/icons.dart:4-10, 989-992)"
proof_check: "git grep -n --untracked -w 'iconsMap' -- app web db plugins scripts -> single match: app/lib/theme/icons.dart:5:const Map<String, IconData> iconsMap = <String, IconData>{"
guards_checked: "Searched entire repository (app, web, db, plugins, scripts) including tests and generated files; zero callers reference iconsMap anywhere."
wrong_part: ""
reason: "989 lines of unused Material Icons map (iconsMap) in app/lib/theme/icons.dart:4-992 with zero references across the repository."
verified_removable_lines: 989
```

## CORE-07
```yaml
id: CORE-07
verdict: REJECTED
verified_severity: info
quote_check: "PASS (app/lib/theme/icons.dart:995-1010, 3011-3013; app/lib/components/base/wanderer_icon_picker.dart:147-155)"
proof_check: "git grep -n --untracked -w 'fontAwesomeIconsMap\\|fontAwesomeIconsMapReversed' -- app/lib app/test -> 15 matches in app/lib (wanderer_icon_picker.dart, category_icon.dart, waypoint_entity.dart, fa_icon_data_converter.dart, icons.dart, conversion.dart) and 5 in app/test"
guards_checked: "Checked CategoryIcon, WaypointEntity, FaIconDataConverter, conversion.dart, and WandererIconPicker (comment at line 150 explicitly states it mirrors web's icon_util.ts combobox)."
wrong_part: ""
reason: "Refuted: fontAwesomeIconsMap is a single cohesive string<->FaIconData lookup table required at runtime for arbitrary server category icons, synced waypoints, GPX <sym> tags, and web-parity icon picking. Splitting it into gpx_category_icons.dart (which still keeps the full lookup map) and picker_icons.dart will NOT enable Flutter icon tree-shaking because CategoryIcon/WaypointEntity/FaIconDataConverter/conversion.dart keep the full map reachable; omitting brand/other icons would silently degrade server/web/GPX icons to circle; and in-memory filtering of 2,014 strings is sub-millisecond. The actual bloat in icons.dart is the dead iconsMap already covered by CORE-06."
verified_removable_lines: 0
```

## CORE-08
```yaml
id: CORE-08
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/me/massif_catalog.dart:9-12, 41-42; app/lib/util/journal/massifs.dart:368-371; app/lib/services/journal/activity_heatmap_aggregator.dart:96-103)"
proof_check: "git grep -n --untracked -w 'kDefaultRomaniaMassifs\\|kDefaultRomanianMassifs' -- app/lib app/test -> 35 matches across massif_catalog.dart, massifs.dart, massif_grid.dart, community_feed_providers.dart, journal_screen.dart, me_screen.dart, settings_offline_regions_screen.dart, trip_assistant_screen.dart, activity_heatmap_aggregator.dart, massif_offline_pack_service.dart, and 4 test files"
guards_checked: "Checked massifs_test.dart:113 (verifies kDefaultRomaniaMassifs matches ro_massifs_v1.json 1:1) vs massif_catalog.dart (kDefaultRomanianMassifs has empty anchors and drifted names such as 'Penteleu' vs 'Siriu-Penteleu'), plus ActivityHeatmapAggregator.resolveMassifsWithAnchors workaround specifically patching empty anchors."
wrong_part: ""
reason: "Two nearly identically named massif catalogs exist in production: kDefaultRomaniaMassifs (tested 1:1 against ro_massifs_v1.json with anchors) and kDefaultRomanianMassifs (drifted names, empty anchors), forcing downstream services like ActivityHeatmapAggregator and MassifOfflinePackService to patch empty anchors at runtime."
verified_removable_lines: 34
```

## CORE-09
```yaml
id: CORE-09
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/provider/list/list_filter_provider.dart:8-22)"
proof_check: "git grep -n --untracked 'late final' -- app/lib/provider/list app/lib/provider/trail/trail_filter_provider.dart -> matches list_filter_provider.dart:9 (plus generated _$args in .g.dart) and comment in trail_filter_provider.dart:61-79"
guards_checked: "Checked all callers of listFilterProvider (list_quick_filter_bar.dart, list_search_provider.dart, profile_lists_provider.dart) and account_scope_invalidation.dart. listFilterProvider is not currently in accountScopedProviders, build() watches no providers, and no caller currently invokes ref.invalidate(listFilterProvider)."
wrong_part: ""
reason: "ListFilterNotifier assigns a `late final ListFilter defaultFilter` inside build(), matching the exact pattern documented as a Riverpod rebuild trap in TrailFilterNotifier (where ref.invalidate/rebuild reuses the Notifier instance and throws LateInitializationError). Downgraded from medium to low because no current production caller invalidates or rebuilds listFilterProvider while mounted."
verified_removable_lines: 0
```

## CORE-10
```yaml
id: CORE-10
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/journal/my_hikes_repository.dart:48-60, 242-258)"
proof_check: "git grep -n --untracked -w '_findEntityByLocalId\\|_findEntityById' -- app/lib/services/journal -> 5 matches in my_hikes_repository.dart (59, 254, 256, 308, 315)"
guards_checked: "Inspected MyHikesRepository.loadGuest, _readOwnLocalCandidates, _findEntityByLocalId, _findEntityById, and _extractTrackFromTrailOrEntity/parseGpxSafely. Each loop builds, runs, and closes a separate ObjectBox Query per trail and calls parseGpxSafely synchronously on the calling UI isolate when polyline is absent."
wrong_part: ""
reason: "Both loadGuest() and _readOwnLocalCandidates() perform N+1 ObjectBox queries per local trail to re-fetch TrailEntity rows already queried by readGuestLocalTrails/readOwnLocalTrails, and synchronously parse GPX XML on the main isolate when polylines are missing."
verified_removable_lines: 0
```

## CORE-11
```yaml
id: CORE-11
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/outbox/live_outbox.dart:742-743, 795-801)"
proof_check: "git grep -n --untracked -w '_refreshStateFromStore' -- app/lib/services/outbox -> 11 matches in live_outbox.dart (451, 475, 561, 608, 701, 737, 799, 822, 852, 864, 1287)"
guards_checked: "Checked _runFlushLoop (calls _refreshStateFromStore(flushing: false) in finally at 737), _flushOnce (calls _refreshStateFromStore() at 799 after every dispatched/errored item), and WandererLayout (only reads firstConflict from liveOutboxProvider)."
wrong_part: ""
reason: "_flushOnce reloads the entire outbox JSON store and emits a Riverpod state update after every single item in the loop, in addition to _runFlushLoop's finally block calling _refreshStateFromStore(flushing: false). Downgraded from medium to low because the outbox typically holds a small number of offline items and flushing runs infrequently."
verified_removable_lines: 0
```

## CORE-12
```yaml
id: CORE-12
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/util/emergency/rescue_coordinates.dart:272-282; app/lib/util/live/exif_photo_verifier.dart:66-76)"
proof_check: "git grep -n --untracked -w '_haversineM\\|_bearingDeg' -- app/lib/util/emergency app/lib/util/live -> 7 helper definitions (_haversineM in gsm_viewshed.dart:103, rescue_coordinates.dart:272, salvamont_resolver.dart:98, exif_photo_verifier.dart:66; _bearingDeg in gsm_viewshed.dart:116, rescue_coordinates.dart:284, salvamont_resolver.dart:110) plus 14 call sites"
guards_checked: "Checked known decision on SOS/BLE isolation from navigation; placing a pure Dart geo_math helper in util/geo/ keeps util/emergency decoupled from navigation while consolidating all 4 _haversineM and 3 _bearingDeg copies (which all use r=6371000.0)."
wrong_part: ""
reason: "Four private copies of _haversineM and three private copies of _bearingDeg are duplicated across util/emergency and util/live (3+ duplicated places)."
verified_removable_lines: 50
```

## CORE-13
```yaml
id: CORE-13
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/models/live/trail_live_models.dart:36-46; app/lib/models/trail_highlight.dart:43-53; note line label 36-61 also spans _parseOptionalDouble)"
proof_check: "git grep -n --untracked -w '_parseOptionalDate\\|_parseOptionalString\\|_parseDouble\\|_parseInt\\|_parseBool' -- app/lib/models -> 5 definitions in trail_live_models.dart (4, 12, 36, 63, 82) and 5 definitions in trail_highlight.dart (24, 37, 43, 55, 62)"
guards_checked: "Inspected both files' parser implementations (identical behavior, differing only in local variable name val vs v). No other files in app/lib/models define these helpers."
wrong_part: ""
reason: "Five small JSON primitive parser functions are duplicated identically between trail_live_models.dart and trail_highlight.dart. Downgraded from medium to low because it is a small duplication across only 2 files with no behavioral drift."
verified_removable_lines: 38
```

## CORE-14
```yaml
id: CORE-14
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/settings_notifications_screen.dart:67-77; app/lib/routes/settings_offline_regions_screen.dart:140-145)"
proof_check: "git grep -n --untracked 'smartOutdoorPrefsProvider' -- app/lib -> 14 matches across settings_tab.dart, navigation_screen.dart, and settings_notifications_screen.dart"
guards_checked: "Inspected all 5 consumers in where plus NavigationScreen, ConnectedDevicesScreen, and PeakFinderSheet. Each maintains separate local state / _hydrate / _writeChain; only SettingsNotificationsScreen and NavigationScreen invalidate smartOutdoorPrefsProvider, and none invalidate sibling SunModeNotifier or WifiAutoDownloadSavedNotifier or screen-local _outdoorPrefs state."
wrong_part: ""
reason: "Five separate hydration/write-chain implementations (plus 3 direct store writers) manage overlapping slices of SmartOutdoorPrefsStore without notifying sibling consumers, causing desynced state across screens and notifiers."
verified_removable_lines: 85
```

## CORE-15
```yaml
id: CORE-15
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/main.dart:766-784, 963-980)"
proof_check: "git grep -n --untracked -w '_askContinueAfterCrashes\\|_clearSavedSessionAfterCrashes' -- app/lib/main.dart -> 6 matches at lines 767, 774, 964, 970, 1021, 1048"
guards_checked: "Inspected _maybeResumeNavigation (758-824) and _maybeResumeRecording (958-1016). Both run identical CrashLoopGuard safe-start, TraceletPositionSource.isTracking, AlertDialog, and decline-cleanup flows (only difference is ActiveRouteOverrideStore.clearDocumentsInBackground on nav decline, which _clearSavedSessionAfterCrashes already calls unconditionally)."
wrong_part: ""
reason: "Both resume methods duplicate the same ~45-line crash-loop, tracking-check, confirmation dialog, and decline-cleanup flow in main.dart. Downgraded from medium to low because it is a clean simplification across 2 methods in one file with no active bug."
verified_removable_lines: 38
```
