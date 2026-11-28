# Verification Batch 16 (`TRAIL-17`..`TRAIL-31`)

```yaml
id: TRAIL-17
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/trail_highlights_repository.dart:278-283, app/lib/services/trail_live_service.dart:504-506)"
proof_check: "git grep -n --untracked '\\.rename(' -- app/lib/services/trail_* app/lib/util/ -> trail_highlights_repository.dart:282,289; trail_live_service.dart:506; trail_nearby_places_service.dart:905; plus 5 copies in app/lib/util/."
guards_checked: "Checked app/lib/util/ via git grep for atomicWrite/atomic_file (none exists). trail_highlights_repository.dart:278-290 has no try/catch cleanup of .tmp; trail_live_service.dart:500-510 catches errors without deleting .tmp or using a unique suffix; only trail_nearby_places_service.dart:900-912 uses .tmp.<micros> and deletes on failure."
wrong_part: ""
reason: "Atomic write-to-temp + rename is duplicated across 3 trail services (and 5 utils), with trail_highlights_repository and trail_live_service leaving orphan .tmp files on write/rename failure."
verified_removable_lines: 10
```

```yaml
id: TRAIL-18
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/util/trail/trail_connections.dart:51-62, app/lib/util/tour/post_tour_highlight_scanner.dart:117-136)"
proof_check: "git grep -n --untracked -w '_haversineM' -- app/lib/components/trail app/lib/util/trail app/lib/util/tour -> 4 copies (trail_stats_row.dart:363, photo_window.dart:90, post_tour_highlight_scanner.dart:333, trail_connections.dart:51); elevation_profile.dart:1265-1309 adds a 3rd equirectangular projection alongside photo_window.dart:104-149 and post_tour_highlight_scanner.dart:266-331."
guards_checked: "Checked app/lib/util/gpx/conversion.dart:105 (haversineMeters(Wpt, Wpt) exists). Confirmed trail_connections.dart:61 uses math.sqrt(1.0 - a) without math.max(0.0, 1.0 - a) clamping, and post_tour_highlight_scanner.dart:117-136 scans trackPoints in isExifInTourWindow and immediately re-scans in _projectOntoTrack."
wrong_part: ""
reason: "4 duplicate _haversineM copies and 3 equirectangular polyline projections exist across trail/tour utilities, causing a double track scan per candidate photo and an unguarded sqrt(1.0 - a) NaN edge case in trail_connections.dart."
verified_removable_lines: 45
```

```yaml
id: TRAIL-19
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/trail/trail_quick_filter_bar.dart:949-959, app/lib/components/trail/route_weather_strip.dart:338-342)"
proof_check: "Direct reads of all 8 cited files confirmed: post_tour_highlight_wizard_sheet.dart:90-102 and trail_highlights_section.dart:630-642 duplicate the 8-arm RO/EN HighlightCategory switch; trail_quick_filter_bar.dart:949-959 overrides l10n.easy/moderate/difficult with hardcoded RO; route_weather_strip.dart:338-342, surface_breakdown_bar.dart:490-502, tour_done_screen.dart:1101-1105, hike_recap_card.dart:221,329,341, and trail_live_service.dart:1256 hardcode UI strings."
guards_checked: "Verified l10n keys (l10n.easy, moderate, difficult) are already available in trail_quick_filter_bar.dart:940 yet bypassed for 'ro'. Note trail_live_service.dart:1256 has no BuildContext (would need a passed fallback)."
wrong_part: ""
reason: "Hardcoded RO/EN UI strings and a duplicated 8-arm HighlightCategory label switch bypass ARB localization across 8 files, including overriding existing l10n difficulty labels in TrailQuickFilterBar."
verified_removable_lines: 12
```

```yaml
id: TRAIL-20
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/trail/page/trail_stats_row.dart:222-224,382-389)"
proof_check: "Read trail_stats_row.dart:188-233,345-390, trail_shape.dart:21-26, conversion.dart:392-452: neither computeTrailMetrics nor isLoop throws UnimplementedError; lines 192-194 and 350-380 (including _haversineM) are dead; lines 222-224 have identical ternary branches; lines 382-389 match 'UnimplementedError' via toString()."
guards_checked: "Checked unitProvider usage in app/test/ (trail_stats_row imported by 4 test files where unitProvider may not be overridden, explaining the _resolveUnit workaround; any non-UnimplementedError is rethrown). Still, on UnimplementedError around computeTrailMetrics/isLoop is completely dead."
wrong_part: ""
reason: "All claims hold verbatim, downgraded from medium to low under §6 rubric because the UnimplementedError handlers around computeTrailMetrics/isLoop and _haversineM are dead code, the cycling surface fallback ternary is minor, and _resolveUnit only swallows UnimplementedError test omissions."
verified_removable_lines: 32
```

```yaml
id: TRAIL-21
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/trail/trail_highlights_section.dart:142-161)"
proof_check: "Read trail_highlights_section.dart:104-183, trail_view_viewer_sheet.dart:125-130, and trail_highlights_repository.dart:820-860."
guards_checked: "Confirmed TrailHighlightsRepository.vote() performs no client-side deduplication and rethrows non-offline errors (line 845). _handleUpvoteHighlight, _handleUpvoteTip, and TrailViewViewerSheet._handleUpvote only gate setState on !_upvoted*Ids.contains(id), so double-taps send duplicate requests and errors never roll back optimistic state; _submitTip has try/finally with no catch."
wrong_part: ""
reason: "Double-tapping upvotes dispatches duplicate network requests, and server/validation errors reject unhandled without rolling back optimistic UI state or informing the user."
verified_removable_lines: 0
```

```yaml
id: TRAIL-22
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/routes/trail_detail_map_screen.dart:591-612, app/lib/routes/trail_detail_screen.dart:247-250)"
proof_check: "Read trail_detail_map_screen.dart:195-258,588-612; trail_detail_screen.dart:138-143,246-251,309-332; router_provider.dart:672-722."
guards_checked: "Confirmed trail_detail_screen.dart:309-332 wraps launchNavigation in try/finally whereas trail_detail_map_screen.dart:591-612 does not (leaving _isLaunching stuck true on throw). TrailDetailMapScreen:202-219 passes onUpvote/onReport to showTrailViewViewerSheet while line 246 omits them (silently dropping upvotes/reports). GoRoute '/trail/:id' is top-level (and /trail/:id/navigate falls back to it), so context.pop() at trail_detail_screen.dart:141,249 throws when there is no back stack."
wrong_part: ""
reason: "All three UI/navigation state bugs hold directly against the source and router configuration."
verified_removable_lines: 0
```

```yaml
id: TRAIL-23
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/trail/trail_quick_filter_bar.dart:199,984-986,996-998)"
proof_check: "Read trail_quick_filter_bar.dart:194-435,984-1008 and trail_filter_screen.dart:229-342. Confirmed identical category/subcategory filtering, badgeCountBuilder, onChanged subcategory pruning, and onLongPress logic; focusedCategoryId ValueNotifier is never disposed; activeFilterItems use raw cat.name/sub.name."
guards_checked: "Checked _showCategorySheet in trail_quick_filter_bar.dart:199-434 (no .whenComplete(() => focusedCategoryId.dispose()) or StatefulWidget ownership) and Category/Subcategory displayName(locale) used in the picker at lines 295,385 but omitted in activeFilterItems at lines 986,998."
wrong_part: ""
reason: "ValueNotifier leaks on every category sheet open, active filter chips display unlocalized raw names, and ~150 lines of category/subcategory picker logic are duplicated across two screens."
verified_removable_lines: 100
```

```yaml
id: TRAIL-24
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/trail/trail_card.dart:46-57)"
proof_check: "Read trail_card.dart:35-65, trail_list_item.dart:30-55, nearby_trail_row.dart:60-90, post_tour_highlight_wizard_sheet.dart:510-540. All 4 invoke File(...).existsSync() synchronously in build(); TrailCard:54 and NearbyTrailRow:75 pass kDefaultServerUrl instead of authProvider.value?.serverUrl."
guards_checked: "Confirmed TrailListItem:34-35 reads ref.watch(authProvider).value?.serverUrl ?? kDefaultServerUrl whereas TrailCard and NearbyTrailRow hardcode kDefaultServerUrl. Note that replacing existsSync() in TrailCard/TrailListItem/NearbyTrailRow must still fall back from a missing local file to networkUrl when summaryThumbnail is non-placeholder."
wrong_part: ""
reason: "Synchronous disk stat calls inside build() of list/card widgets and hardcoded kDefaultServerUrl breaking custom-server thumbnails in TrailCard and NearbyTrailRow are verified."
verified_removable_lines: 0
```

```yaml
id: TRAIL-25
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/trail/like_button.dart:10-13)"
proof_check: "git grep -n --untracked -w 'LikeButton' -- app/ -> only app/lib/components/trail/like_button.dart:10-11, app/test/components/guest_account_gates_test.dart:103,139,188, and app/test/components/trail/like_button_gate_test.dart:72,112,167,187,224,236."
guards_checked: "Searched entire app/ tree including tests and generated files; zero production callers exist."
wrong_part: ""
reason: "LikeButton has no production callers and is only exercised by two widget test files."
verified_removable_lines: 0
```

```yaml
id: TRAIL-26
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/gpx/watch_gpx_exporter.dart:292-298,317-323, app/lib/components/trail/trail_panel.dart:591)"
proof_check: "git grep -n --untracked -w 'includeRouteCoursePoints\\|buildRouteCoursePoints' -- app/ and git grep -n --untracked 'WatchGpxExporter\\|buildWatchGpxXml\\|exportAndShare' -- app/ -> sole production caller is trail_panel.dart:591 (WatchGpxExporter.exportAndShare(trail: trail)), leaving includeRouteCoursePoints at default false; only watch_gpx_exporter_course_points_test.dart passes true."
guards_checked: "Checked all WatchGpxExporter callers across app/lib and app/test."
wrong_part: ""
reason: "Course-point export (buildRouteCoursePoints / includeRouteCoursePoints) is flag-dead in production and only exercised by watch_gpx_exporter_course_points_test.dart (kept at 0 removable lines as test-covered pending product decision to wire or drop J4-3)."
verified_removable_lines: 0
```

```yaml
id: TRAIL-27
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/trail_nearby_places_service.dart:302-305)"
proof_check: "git grep -n --untracked -w 'springs\\|transitStops\\|TrailWaterPoint\\|TrailTransitStop' -- app/ -> only trail_nearby_places_service.dart, planner_poi_service_test.dart, and unrelated comment/ARB descriptions (route_alerts_banner.dart:48, app_en.arb:4595)."
guards_checked: "Confirmed buildOverpassQuery (lines 302-305) only queries huts and parking, while _parseOverpassResponse (742-777) and cache persistence (849-897) parse/store springs and transitStops that no production caller reads (planner uses fetchPlannerBbox -> TrailPlannerOverpassPlace)."
wrong_part: ""
reason: "TrailNearbyPlaces.springs, transitStops, TrailWaterPoint, and TrailTransitStop are never queried by buildOverpassQuery or read in production, only tested in planner_poi_service_test.dart."
verified_removable_lines: 0
```

```yaml
id: TRAIL-28
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/tour/post_tour_highlight_scanner.dart:81-82, app/lib/util/tour/photo_window.dart:244-252)"
proof_check: "git grep -n --untracked -w 'prepareUploadBytes\\|selectPhotosInTourWindow\\|isPhotoBytesInTourWindow' -- app/ -> prepareUploadBytes appears only at post_tour_highlight_scanner.dart:81 (zero callers anywhere); selectPhotosInTourWindow and isPhotoBytesInTourWindow appear only in photo_window.dart and photo_window_test.dart."
guards_checked: "Checked entire app/ directory including tests; prepareUploadBytes is completely dead, and the two photo_window wrappers are test-only."
wrong_part: ""
reason: "PostTourHighlightScanner.prepareUploadBytes has zero callers anywhere (3 removable lines), while selectPhotosInTourWindow and isPhotoBytesInTourWindow are test-only."
verified_removable_lines: 3
```

```yaml
id: TRAIL-29
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/trail/page/trail_time_card.dart:38-44, app/lib/util/trail/trail_time_check.dart:46-52, app/lib/services/trail_live_service.dart:1457-1476,1508-1526)"
proof_check: "Read trail_time_card.dart:38-88, trail_time_check.dart:46-63,118-161, trail_live_service.dart:1455-1531."
guards_checked: "Confirmed _normalizeForEta and _normalizeTrackGpx are identical 18-line GPX rte->trk normalizers, EtaCalculator.fromGpx runs twice when paceLevel != moderate && displayDurationSec == null && timeCheckFn == null, and TrailLiveService.connectStream repeats the 23-line SSE parse/resync/SOS/yield block on stream close."
wrong_part: ""
reason: "Small localized duplications and redundant EtaCalculator work in non-hot UI/SSE close paths."
verified_removable_lines: 30
```

```yaml
id: TRAIL-30
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/exif.dart:39-43, app/lib/util/tour/photo_window.dart:79-87)"
proof_check: "Read exif.dart:1-48, photo_window.dart:72-88, route_weather_strip.dart:272-284,301-311, trail_environment_section.dart:126-138,158-166, active_hikers_badge.dart:41-51."
guards_checked: "Confirmed exif.dart:15-48 calls _dmsToDecimal without denominator == 0 or isFinite checks (unlike photo_window.dart:80-87); _weatherIcon is duplicated across 2 trail widgets and _resolveL10n across 3."
wrong_part: ""
reason: "Duplicate EXIF DMS conversion (lacking zero-denominator/finite guards in exif.dart), _weatherIcon, and _resolveL10n helpers across trail/tour utilities and widgets."
verified_removable_lines: 35
```

```yaml
id: TRAIL-31
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/routes/trail_create_screen.dart:768-771, app/lib/components/trail/route_weather_strip.dart:578,600)"
proof_check: "Read trail_create_screen.dart:755-821, route_weather_strip.dart:570-610, trail_salvamont_card.dart:65-110, trail_seasonality_card.dart:15-115; git grep -n --untracked 'unitProvider' -- app/lib/components/trail/route_weather_strip.dart returned no matches."
guards_checked: "Confirmed trail_create_screen.dart:771 resets _saving via finally (819-821) but returns silently with no error/gate toast when authorId == null in updateLocal fallback; route_weather_strip ignores unitProvider; trail_salvamont_card:72-89 ignores gpx.rtes so route-only GPXs have < 2 pts and show unknown GSM signal; trail_seasonality_card:19-47,102-103 hardcodes RO/EN month initials."
wrong_part: ""
reason: "All four minor UI/data edge cases are directly observable in the cited files."
verified_removable_lines: 0
```
