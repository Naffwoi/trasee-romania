# Verification Batch 08 (`NAV-18`..`OPS-11`)

```yaml
id: NAV-18
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/tracelet_position_source.dart:63,88-90,483-486)"
proof_check: "git grep -n --untracked -w isMovingStream -- app db web plugins scripts -> only app/lib/services/tracelet_position_source.dart:90; _movingController and _onSpeedMotionChange appear only inside TraceletPositionSource (lines 63, 90, 245, 483-485, 499)."
guards_checked: "Checked app/lib, app/test, plugins, and TraceletPositionSource.detach()/dispose(); comments at lines 88-89 and 481-482 explicitly note nothing listens to isMovingStream and speedStationaryDelay=86400 prevents stationary transitions. Not covered by any §3 known decision."
wrong_part: ""
reason: "isMovingStream, _movingController, _onSpeedMotionChange, and _motionSub have zero listeners anywhere in the codebase and actively maintain an unused broadcast stream and native onSpeedMotionChange subscription."
verified_removable_lines: 15
```

```yaml
id: NAV-19
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/navigation/nav_lock_screen_presenter.dart:13-15)"
proof_check: "git grep -n --untracked -w NavLockScreenSnapshot -- app db web plugins scripts -> only app/lib/services/navigation/nav_lock_screen_presenter.dart:13-14."
guards_checked: "Checked app/lib, app/test, db, web, plugins, and scripts; active snapshot classes in the same file are NavLockSnapshot and NavWearableCuePayload, leaving NavLockScreenSnapshot completely unreferenced."
wrong_part: ""
reason: "Empty private-constructor placeholder class NavLockScreenSnapshot has zero references anywhere in the repo."
verified_removable_lines: 3
```

```yaml
id: NAV-20
verdict: REJECTED
verified_severity: low
quote_check: "FAIL (app/lib/util/navigation/climb_segment_detector.dart:225-228 has signature `static List<DetectedClimbSegment> detectFromGpx(Gpx gpx, {bool includeDescents = false})`, NOT `double minVerticalM = defaultMinVerticalM,` — `defaultMinVerticalM` does not exist anywhere in app/)"
proof_check: "git grep -n --untracked -w detectFromGpx -- app -> app/lib/util/navigation/climb_segment_detector.dart:225 and app/test/util/navigation/climb_segment_detector_test.dart:614,633; git grep -n --untracked -w computeDirectRescueRoute -- app -> also called unqualified inside class OffTrailRouter at off_trail_router.dart:941,966 (resolving to static OffTrailRouter.computeDirectRescueRoute at 1911), and top-level wrapper at 2318 is called in app/test/services/trail_live_models_test.dart:319,339."
guards_checked: "Checked app/lib and app/test for both wrappers and verified verbatim source of climb_segment_detector.dart:1-235."
wrong_part: ""
reason: "Automatic REJECTED under verification protocol rule 1: the quoted parameter `double minVerticalM = defaultMinVerticalM` in ClimbSegmentDetector.detectFromGpx does not exist in app/lib/util/navigation/climb_segment_detector.dart."
verified_removable_lines: 0
```

```yaml
id: NAV-21
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/util/navigation/lookahead_trail_smoother.dart:74-81; app/lib/routes/navigation_screen.dart:1717-1721)"
proof_check: "git grep -n --untracked -w _activeTrailSegmentHint -- app -> navigation_screen.dart:1101,1717; git grep -n --untracked -w LookaheadTrailSmoother -- app -> nav_fix_pipeline.dart:143 and lookahead_trail_smoother_test.dart."
guards_checked: "Checked navigation_screen.dart:1079-1131,1280-1296,1702-1732 and nav_track_progress_controller.dart:344,671,852,883,1098. _trailContext is populated at _initTrailNavigation (1702) while _lastMatchedAlongTrackM starts null until the first handleNavMatchFix/applyNavMatchDetail completes (or _commitRouteGeometry runs) and is never reset to null afterward. So the full 0..maxSeg O(n) fallback only runs on early fixes before the first match resolves (e.g. while async terrain worker matchFix is in flight) rather than continuously on every fix of a long hike."
wrong_part: ""
reason: "Quote and call chain hold verbatim: when activeSegmentHintIndex is null (before the first track match resolves), LookaheadTrailSmoother.smooth scans all trailPolyline segments 0..maxSeg; severity stays low because _lastMatchedAlongTrackM stays non-null once set."
verified_removable_lines: 0
```

```yaml
id: OPS-01
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/pubspec.yaml:31; app/lib/provider/compass_heading_stream_provider.dart:41-42)"
proof_check: "git grep -n --untracked -w flutter_rotation_sensor -- app db web plugins scripts .github Makefile -> only app/pubspec.yaml:31, app/pubspec.lock:534,537, app/ios/Podfile.lock:5,11,18-19,24, and comment at compass_heading_stream_provider.dart:41."
guards_checked: "Checked app/lib, app/test, app/android, app/ios, app/macos, app/linux, app/windows. Compass attitude now comes from MountainMotionChannel (compass_heading_stream_provider.dart:52). Downgraded from medium to low because no measurable startup/bundle cost was demonstrated beyond a dead small sensor plugin registration."
wrong_part: ""
reason: "flutter_rotation_sensor is unused in Dart and native source, remaining only in pubspec.yaml, pubspec.lock, Podfile.lock, and a historical comment."
verified_removable_lines: 1
```

```yaml
id: OPS-02
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/pubspec.yaml:48)"
proof_check: "git grep -n --untracked -w latlong2 -- app db web plugins scripts .github Makefile -> only app/pubspec.yaml:48 and app/pubspec.lock:960,963."
guards_checked: "Checked all Dart/config files in app, db, web, plugins, scripts, .github, and Makefile; zero imports or usages."
wrong_part: ""
reason: "latlong2 is declared in app/pubspec.yaml dependencies with zero references anywhere in the codebase."
verified_removable_lines: 1
```

```yaml
id: OPS-03
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/pubspec.yaml:87)"
proof_check: "git grep -n --untracked -w json_to_arb -- app db web plugins scripts .github Makefile -> only app/pubspec.yaml:87 and app/pubspec.lock:952,955."
guards_checked: "Checked app, scripts, Makefile, and .github workflows; localization uses Flutter gen-l10n ARB files directly with no json_to_arb invocation."
wrong_part: ""
reason: "json_to_arb is declared in app/pubspec.yaml dev_dependencies with zero references in scripts, CI, or code."
verified_removable_lines: 1
```

```yaml
id: OPS-04
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/pubspec.yaml:95-99)"
proof_check: "git grep -n --untracked 'assets/images' -- app db web scripts -> only app/pubspec.yaml:99; filename grep confirms the 8 slug names exist only in massif/trail data, scripts/enrich_trail_photos_commons.py (PocketBase upload), and app/test/components/trail/nearby_trail_row_test.dart:74; ls -lh app/assets/images/carpathians/ shows 8 JPEGs totaling ~2.18 MB (4392 512B blocks)."
guards_checked: "Checked nearby_trail_row_test.dart:60-78, which explicitly asserts bundled 'carpathians' AssetImage widgets are NOT rendered (logo placeholder is used when no PocketBase photo exists)."
wrong_part: ""
reason: "Bundling app/assets/images/carpathians/ adds ~2.18 MB of dead JPEG assets to every mobile app build with zero production references."
verified_removable_lines: 1
```

```yaml
id: OPS-05
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/package.json:67,80)"
proof_check: "git grep -n --untracked 'canvg' -- web/ -> only web/package.json:67 and web/package-lock.json:30,3083,4292,4298,4300."
guards_checked: "Inspected web/src/routes/map/trail/[handle]/[id]/print/+page.svelte (the only jsPDF caller) and web/vite.config.ts; print page only uses doc.addImage/text/rect/circle/line (never doc.svg() or doc.html()), and web/package-lock.json:4292-4298 shows jspdf@4.2.1 specifies optional canvg@^3.0.11 and resolves its own nested node_modules/jspdf/node_modules/canvg@3.0.11 anyway."
wrong_part: ""
reason: "Root dependency canvg@^4.0.3 in web/package.json is unused by application code and does not even satisfy jspdf's optional ^3.0.11 range."
verified_removable_lines: 1
```

```yaml
id: OPS-06
verdict: PARTLY
verified_severity: low
quote_check: "PASS (web/package.json:52-57,76)"
proof_check: "git grep -n --untracked -E 'from [\"\\x27]instead[\"\\x27]|require\\([\"\\x27]instead[\"\\x27]\\)|import\\([\"\\x27]instead[\"\\x27]\\)' -- web -> 0 matches; git grep -n --untracked '@tiptap/extension-heading' -- web ':!web/package.json' ':!web/package-lock.json' -> 0 matches; web/package-lock.json:2410 shows @tiptap/starter-kit depends on @tiptap/extension-heading@3.32.0, while lines 2042-2044, 2217-2220, and 2271-2275 show @tiptap/core, @tiptap/extension-link, and @tiptap/extension-mention declare @tiptap/pm@3.32.0 in peerDependencies."
guards_checked: "Checked web/src/lib/components/base/editor.svelte and web/package-lock.json peerDependencies/dependencies."
wrong_part: "@tiptap/pm is not dead or safely removable as unused: @tiptap/core, @tiptap/extension-link, and @tiptap/extension-mention explicitly declare \"@tiptap/pm\": \"3.32.0\" in peerDependencies (web/package-lock.json:2042-2044,2217-2220,2271-2275)."
reason: "instead@^1.0.3 is unused (and not a transitive dependency) and @tiptap/extension-heading is redundant with @tiptap/starter-kit, whereas @tiptap/pm is an explicit peerDependency required by the directly imported Tiptap packages."
verified_removable_lines: 2
```

```yaml
id: OPS-07
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/package.json:61,68)"
proof_check: "git grep -n --untracked '@types/chart\\.js' -- web ':!web/package.json' ':!web/package-lock.json' -> 0 matches; web/package-lock.json:2526-2534 confirms @types/chart.js@4.0.1 is a deprecated stub package."
guards_checked: "Checked web/tsconfig.json and all chart.js imports in web/src; chart.js@4.6.1 ships its own TypeScript declarations and @types/chart.js is explicitly marked deprecated as an unnecessary stub."
wrong_part: ""
reason: "@types/chart.js in web/package.json dependencies is an unreferenced, deprecated stub package since chart.js v4 bundles its own types."
verified_removable_lines: 1
```

```yaml
id: OPS-08
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (scripts/dem_elevation.py:28-31,45-48)"
proof_check: "git grep -n --untracked -w 'SKADI_URL_TEMPLATE' -- . -> only scripts/dem_elevation.py:28 (and audit docs)."
guards_checked: "Checked scripts/dem_elevation.py:1-256 and all other files in scripts/ and repo; tile_url() at lines 40-48 hardcodes an identical f-string instead of using SKADI_URL_TEMPLATE."
wrong_part: ""
reason: "SKADI_URL_TEMPLATE is defined at module scope in scripts/dem_elevation.py and never read anywhere."
verified_removable_lines: 4
```

```yaml
id: OPS-09
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (scripts/enrich_trail_photos_commons.py:551-559)"
proof_check: "git grep -n --untracked -w 'fetch_trails_needing_photos' -- . -> only scripts/enrich_trail_photos_commons.py:551 (and plan/audit docs)."
guards_checked: "Checked scripts/enrich_trail_photos_commons.py:900-1078 and scripts/test_enrich_trail_photos_commons.py; main() filters all_trails inline at lines 1039-1044 instead of calling fetch_trails_needing_photos()."
wrong_part: ""
reason: "fetch_trails_needing_photos in scripts/enrich_trail_photos_commons.py has zero callers in scripts or tests."
verified_removable_lines: 9
```

```yaml
id: OPS-10
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (deploy/nginx.trasee.conf:24-28,36; deploy/Caddyfile:11-12,25-26)"
proof_check: "git grep -n --untracked 'nginx\\.trasee\\.conf' -- .github Makefile deploy docker-compose.yml db web app scripts -> 0 matches; deploy/docker-compose.prod.yml:78 and web/src/routes/api/v1/live/stream/+server.ts:12 reference Caddy/deploy/Caddyfile."
guards_checked: "Compared deploy/nginx.trasee.conf (89 lines) against deploy/Caddyfile (87 lines) and deploy/docker-compose.prod.yml:78-79. Caddyfile is canonical and sets X-Real-IP from CF-Connecting-IP (with Cloudflare trusted_proxies), injects X-Min-App-Version, and omits 0-RTT; nginx.trasee.conf is unreferenced and has drifted (enables ssl_early_data, passes $remote_addr as X-Real-IP instead of CF-Connecting-IP, and omits X-Min-App-Version)."
wrong_part: ""
reason: "deploy/nginx.trasee.conf is an unreferenced, drifted duplicate reverse proxy config alongside canonical deploy/Caddyfile, creating concrete misconfiguration/security drift if used."
verified_removable_lines: 89
```

```yaml
id: OPS-11
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (db/main.go:45-49)"
proof_check: "ls -la deploy/ -> Caddyfile, Dockerfile.db, Dockerfile.web, docker-compose.prod.yml, nginx.trasee.conf (no README or README.md); git grep -n --untracked 'deploy/README' -- . -> only db/main.go:48 (and plan doc)."
guards_checked: "Checked deploy/ directory and repository root for any deploy/README* file."
wrong_part: ""
reason: "db/main.go:48 log.Fatal message directs operators to deploy/README, which does not exist in deploy/."
verified_removable_lines: 0
```
