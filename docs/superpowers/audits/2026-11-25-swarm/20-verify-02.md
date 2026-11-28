# Verification Batch 02 (`CORE-16`..`GO-04`)

## CORE-16
```yaml
id: CORE-16
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/i18n/app_en.arb:7,126,242,611,1189,1276,4846; app/lib/i18n/app_ro.arb:7,126,242,611,907,949,1606)"
proof_check: "Re-ran Python token scan over app/lib and app/test (excluding app_localizations*.dart) -> 1174 total keys, 49 unused (same 15 leading keys); git ls-files scan across app/ and scripts/ outside app/lib/i18n/ -> other_hits: {}"
guards_checked: "Checked app_localizations*.dart, untranslated_messages.json, app/integration_test, app/android, app/ios, plugins, and scripts; zero references outside app/lib/i18n/*.arb and generated localization files."
wrong_part: ""
reason: "All 49 ARB keys have zero usages in Dart source, tests, native files, or scripts, and cleanly remove 517 lines across the 16 .arb files (158 in app_en.arb, 79 in app_ro.arb, 20 each in 14 sibling .arb files)."
verified_removable_lines: 517
```

## CORE-17
```yaml
id: CORE-17
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/provider/list/list_search_provider.dart:12-35)"
proof_check: "git grep -n --untracked -w 'ListSearchNotifier' / 'ListSearchState' / 'listSearchProvider' -- app web db plugins scripts -> matches only app/lib/provider/list/list_search_provider.dart and its generated .freezed.dart / .g.dart files."
guards_checked: "Checked all production code, tests, plugins, and scripts; zero callers or test references exist."
wrong_part: ""
reason: "listSearchProvider, ListSearchNotifier, and ListSearchState are completely unused dead code (86 hand-written lines in list_search_provider.dart plus generated files)."
verified_removable_lines: 86
```

## CORE-18
```yaml
id: CORE-18
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/routes/library_screen.dart:12-19; app/lib/provider/router_provider.dart:454-457)"
proof_check: "git grep -n --untracked -w 'LibraryScreen' -- app web db plugins scripts and git grep -n --untracked 'library_screen\\.dart' -- app -> matches only app/lib/routes/library_screen.dart, doc comments in library_trail_list.dart / trail_dropdown.dart / local_trail_provider.dart, and tests (library_screen_guest_section_test.dart, library_screen_remove_guard_test.dart, trail_dropdown_delete_gate_test.dart comment)."
guards_checked: "Checked router_provider.dart:262-264 and 454-457 (both redirect /library -> /saved?tab=mine) and app/test/routes/library_screen_remove_guard_test.dart (source-reading test on lib/routes/library_screen.dart that must be updated/retired alongside deletion)."
wrong_part: ""
reason: "LibraryScreen is unreachable from production navigation because /library redirects to /saved?tab=mine, leaving library_screen.dart (100 lines) used only by widget/guard tests."
verified_removable_lines: 100
```

## CORE-19
```yaml
id: CORE-19
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/models/settings.dart:39-43,117)"
proof_check: "git grep -n --untracked -w 'NotificationType' -- app web db plugins scripts -> only app/lib/models/settings.dart:39 in app/ (hits in db/ and web/ are separate Go/TS types)."
guards_checked: "Checked app/lib/models/settings.freezed.dart and settings.g.dart (0 references to NotificationType); notification UI uses AppNotificationType in app/lib/models/app_notification.dart."
wrong_part: ""
reason: "enum NotificationType (lines 39-58) in app/lib/models/settings.dart has zero references in Dart production, generated, or test code."
verified_removable_lines: 20
```

## CORE-20
```yaml
id: CORE-20
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/format.dart:84-95)"
proof_check: "git grep -n --untracked -w 'formatSpeed' -- app web db plugins scripts -> in app/, matches only app/lib/util/format.dart:84 and app/test/util/format_test.dart:6,35-58 (web/ hits are an independent TS function)."
guards_checked: "Checked app/test/util/format_test.dart:35-60; it only unit-tests formatSpeed itself, with zero production callers or other test usages."
wrong_part: ""
reason: "formatSpeed in app/lib/util/format.dart (12 body lines 84-95) is dead production code covered only by its own unit test group."
verified_removable_lines: 12
```

## CORE-21
```yaml
id: CORE-21
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/provider/trail/trail_sync_provider.dart:1632-1638,1654-1656)"
proof_check: "git grep -n --untracked -w 'localTrailProvider' -- app/lib/provider/trail/trail_sync_provider.dart app/lib/components/trail/trail_dropdown.dart -> invalidated at lines 518,564,584,607,1002,1018,1037,1057,1080,1189,1458,1655 in trail_sync_provider.dart and line 197 in trail_dropdown.dart, but omitted in deleteUnsynced's signed-in return path (1632-1638)."
guards_checked: "Checked trail_dropdown.dart:574-589 (pops Navigator if canPop() without invalidating localTrailProvider), sync_status_section.dart:333 (discardDraft -> deleteUnsynced), and local_trail_provider.dart:27-56 (synchronous @riverpod providers watching only objectBoxProvider, which retain stale cached Trail/bool while mounted or on demotedStillHeld)."
wrong_part: ""
reason: "deleteUnsynced's signed-in delete path invalidates trailLibraryProvider and profileTrailsProvider but omits localTrailProvider(localId) (unlike _deleteGuestUnsynced at line 1655 and _finalizeUploadedTrail at line 1080) and ownLiveCaptureProvider(localId), risking stale provider state if a listener remains mounted or the row is demoted."
verified_removable_lines: 0
```

## CORE-22
```yaml
id: CORE-22
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/store/account_data_purge.dart:94-103; app/lib/main.dart:719-720,817-820)"
proof_check: "git grep -n --untracked 'active_breadcrumb_v1\\.bin\\|BreadcrumbSlabStore\\|breadcrumbSlabStoreProvider' -- app/lib -> active_nav.clear(store) is paired with breadcrumbSlabStoreProvider?.clear() in main.dart and NavSessionPersistence.clear(), but neither account_data_purge.dart nor auth_provider.dart clears BreadcrumbSlabStore or active_breadcrumb_v1.bin."
guards_checked: "Checked main.dart:700-708 (_maybeResume returns early when active_nav.read(store) == null), nav_session_persistence.dart:261-266 (NavResumeSeeds.decode calls slab?.clear() whenever resumeSession == null), and auth_provider.dart:818,856."
wrong_part: ""
reason: "purgeAccountScopedBoxes removes ActiveNavigationEntity without deleting active_breadcrumb_v1.bin or resetting BreadcrumbSlabStore._persistedCount; downgraded to low because _maybeResume and NavResumeSeeds.decode prevent any cross-account UI data exposure, leaving only an orphaned slab file on disk until the next session starts."
verified_removable_lines: 0
```

## CORE-23
```yaml
id: CORE-23
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/provider/router_provider.dart:262-267,454-461)"
proof_check: "git grep -n --untracked \"'/library'\\|'/list'\" -- app/lib/provider/router_provider.dart -> lines 262, 265, 455, 459."
guards_checked: "Checked app/test/provider/router_tabs_redirect_test.dart:100-101, which directly unit-tests resolveRouterRedirect for '/library' -> '/saved?tab=mine' and '/list' -> '/saved?tab=collections', confirming resolveRouterRedirect is the canonical redirect site (making GoRoute lines 454-461 redundant except during the initial auth-loading null return at line 232)."
wrong_part: ""
reason: "Both resolveRouterRedirect (lines 262-267) and the GoRoute table (lines 454-461) define identical '/library' and '/list' redirects."
verified_removable_lines: 6
```

## CORE-24
```yaml
id: CORE-24
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/store/local_trail_store.dart:1016-1037,1113-1133)"
proof_check: "git grep -n --untracked -w 'shouldDeleteUploadedRow' -- app/lib/store/local_trail_store.dart -> lines 134, 976, 1016, 1045, 1113."
guards_checked: "Checked app/test/store/local_trail_retirement_gate_test.dart:128-165 and local_trail_scoping_gate_test.dart:60-140 — both parse the source bodies of retireUploadedLocalTrail and deleteLocalTrailRow for inline tokens ('shouldDeleteUploadedRow(', 'waypointBox.remove(', 'entity.owner = null'), so those source-gate tests must be updated if the duplicate block is extracted."
wrong_part: ""
reason: "deleteLocalTrailRow (lines 1016-1037) and retireUploadedLocalTrail (lines 1113-1133) duplicate the same ~18-line demote-or-delete trail and waypoints block."
verified_removable_lines: 18
```

## CORE-25
```yaml
id: CORE-25
verdict: PARTLY
verified_severity: info
quote_check: "PASS (app/lib/store/local_trail_store.dart:1058-1061; app/lib/provider/trail/trail_sync_provider.dart:315; app/lib/provider/saved/favorite_trails_provider.dart:25-29)"
proof_check: "git grep -n --untracked -w '_bgForegroundOnlyLocalIds' -- app/lib/provider/trail/trail_sync_provider.dart -> lines 315, 510 (_bgForegroundOnlyLocalIds.remove(meta.localId)), 561 (_bgForegroundOnlyLocalIds.add(meta.localId)), 957 (!_bgForegroundOnlyLocalIds.contains(localId)); finder's proof lines 519 and 1132 did not reproduce. git grep -n --untracked -w 'lastFetchedFavoriteIdsProvider' -- app/lib app/test -> 0 calls to .clear()."
guards_checked: "Checked app/lib/provider/trail/trail_library_provider.dart:248-262 (now deletes entity.waypoints before box.remove(entity.obxId), confirming local_trail_store.dart:1058-1061 is stale) and trail_sync_provider.dart:510,561,957,1070-1094,1518-1639 (line 510 prunes _bgForegroundOnlyLocalIds on background completion, while _finalizeUploadedTrail and deleteUnsynced do not)."
wrong_part: "Finder's proof output lines 519 and 1132 for _bgForegroundOnlyLocalIds do not reproduce (actual hits are 315, 510, 561, 957), and line 510 already prunes _bgForegroundOnlyLocalIds on background completion (only foreground retirement and deletion omit .remove)."
reason: "The stale leak comment in local_trail_store.dart, dead LastFetchedFavoriteIdsNotifier.clear, and missing _bgForegroundOnlyLocalIds pruning on foreground retirement/deletion hold at info severity, while the proof lines 519/1132 and claim of zero pruning are corrected."
verified_removable_lines: 0
```

## CORE-26
```yaml
id: CORE-26
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (app/lib/main.dart:1058-1063; app/lib/routes/settings_notifications_screen.dart:88-93)"
proof_check: "git grep -n --untracked -w 'setLocalNotificationsAppLocale' -- app/lib -> app/lib/main.dart:1063, app/lib/actions/request_start_permissions.dart:174, app/lib/provider/foreground_position_stream_provider.dart:160, and app/lib/services/local_notifications_bootstrap.dart:57 (line drift from 70)."
guards_checked: "Checked local_notifications_bootstrap.dart:52-59 (mutates top-level _chosenLocale), connected_devices_screen.dart:357-370 (hardcoded Romanian/English health sync status strings), connected_devices_screen.dart:53-60 (timeago locale fallback 'ro'/'en'), and settings_notifications_screen.dart:88-98 (hardcoded Romanian/English snackbar and voice test sample)."
wrong_part: ""
reason: "MainApp.build invokes side-effecting setLocalNotificationsAppLocale(chosenLocale) directly during build(), and ConnectedDevicesScreen (lines 357-370) / SettingsNotificationsScreen (lines 88-98) hardcode Romanian/English strings via isRo checks."
verified_removable_lines: 0
```

## GO-01
```yaml
id: GO-01
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (db/routes/trail_live.go:135-145)"
proof_check: "wc -l db/routes/trail_live.go -> 2238 db/routes/trail_live.go"
guards_checked: "Inspected top-level declarations in db/routes/trail_live.go: mixes handler setup/route guards, presence/heartbeat/SSE stream, trail reports/voting, SOS create/update/respond/push-targets, push subscriptions, and RunTrailLiveGC, whereas sibling domains are already split into separate files."
wrong_part: ""
reason: "db/routes/trail_live.go is a 2238-line god file mixing 6 distinct backend domains in a single file."
verified_removable_lines: 0
```

## GO-02
```yaml
id: GO-02
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (db/services/trailmerge/service.go:153-165)"
proof_check: "wc -l db/services/trailmerge/service.go db/routes/trail_highlights.go db/services/live/memory_store.go -> 1642, 1380, 1339 (6599 total)"
guards_checked: "Inspected top-level declarations across all 3 files; each mixes unrelated domain boundaries (types/selection/suggest/merge in service.go; handlers/GPX math/EXIF+PNG+WebP stripping in trail_highlights.go; presence+grid/groups+corridor LRU/reports+SOS/push subs in memory_store.go)."
wrong_part: ""
reason: "All three files exceed 1300 lines and mix multiple separable domain responsibilities without file boundaries."
verified_removable_lines: 0
```

## GO-03
```yaml
id: GO-03
verdict: REJECTED
verified_severity: info
quote_check: "PASS (db/routes/trail_live.go:166-171)"
proof_check: "git grep -n --untracked -w 'rateLimiters' -- db reproduces the 5 hits; git grep -n --untracked 'TrailLiveHandler{\\|RateLimiters' -- db shows zero direct &TrailLiveHandler{} literals outside NewTrailLiveHandler and zero nil assignments."
guards_checked: "Checked db/routes/trail_live.go:153-164 (NewTrailLiveHandler always initializes RateLimiters: live.NewDefaultLiveRateLimiterSet()), db/main.go:517 (RegisterTrailLiveRoutes -> NewTrailLiveHandler), and every test file in db/routes/ (all construct handlers via NewTrailLiveHandler)."
wrong_part: ""
reason: "Every production and test instantiation of TrailLiveHandler goes through NewTrailLiveHandler, which always populates RateLimiters; the h == nil || h.RateLimiters == nil fallback branch is unreachable in the current codebase, so no concrete trigger or allocation leak exists."
verified_removable_lines: 0
```

## GO-04
```yaml
id: GO-04
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (db/routes/trail_live_watch.go:35-38; db/routes/trail_live_groups.go:804-812)"
proof_check: "git grep -n --untracked -w 'deleteWatchEtaState\\|watchEtaByTokenH' -- db -> exact 7 hits (init at line 37, read 45, write 55, delete 64, callers at lines 376 and 442 only)."
guards_checked: "Checked LeaveGroup (db/routes/trail_live_groups.go:805-812), cleanTrailGroupsGC (db/routes/trail_live_groups.go:827-851), and LiveMemoryStore.SweepGroupsGC (db/services/live/memory_store.go:842-879); none delete from watchEtaByTokenH when revoking on last-member leave or sweeping expired groups. Downgraded from high to medium per §6 rubric because it is an unbounded server memory leak on normal expiry/leave rather than a wrong hiker safety/behavior bug or O(n) per-GPS-fix work."
wrong_part: ""
reason: "watchEtaByTokenH is only deleted on token rotation and DeleteGroupWatch, leaking an entry on every group TTL expiration in GC and every last-member LeaveGroup revocation."
verified_removable_lines: 0
```
