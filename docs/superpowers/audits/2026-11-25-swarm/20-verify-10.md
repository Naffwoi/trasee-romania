# Adversarial Verification — Batch 10 (`OPS-27`..`PLAN-03`)

## OPS-27
```yaml
id: OPS-27
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (scripts/unpublish_long_trails.py:112-116, 124)"
proof_check: "git grep -n --untracked 'max_hours\\|max_seconds' -- scripts/unpublish_long_trails.py -> 9 matches (lines 54, 55, 61, 70, 73, 124, 139, 140, 146); no positivity or finiteness check on args.max_hours"
guards_checked: "scripts/unpublish_long_trails.py:1-167 and scripts/test_unpublish_long_trails.py:1-119. Dry-run is default (requires --apply to PATCH) and open_revert_log records unpublished IDs, but --max-hours 0 --apply (or negative/NaN) sets max_seconds <= 0 and unpublishes all public OSM trails with duration > 0."
wrong_part: ""
reason: "Confirmed missing validation on --max-hours in unpublish_long_trails.py. Downgraded from high to medium under §6 because it is an admin maintenance CLI triggered only by explicit invalid flag input (--max-hours <= 0 with --apply), not normal-use runtime behavior."
verified_removable_lines: 0
```

## OPS-28
```yaml
id: OPS-28
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (scripts/enrich_trail_photos_commons.py:375, 387, 636-638)"
proof_check: "git grep -n --untracked 'image/jpeg\\|/usr/bin/curl' -- scripts -> matches at lines 387 and 637; git grep -n --untracked '_SSL_CTX\\|make_ssl_context\\|ssl' -- scripts confirms sibling scripts define _make_ssl_context() while enrich_trail_photos_commons.py omits it"
guards_checked: "scripts/enrich_trail_photos_commons.py:97-100, 367-398, 567-591, 610-642, 720-769 and scripts/test_enrich_trail_photos_commons.py. http_get_bytes catches ssl.SSLError and falls back to /usr/bin/curl, while authenticate_pocketbase (623) and patch_trail_photo_credits (586) call urlopen without context= or curl fallback; build_photo_upload_body hardcodes image/jpeg even though .png/.webp are accepted."
wrong_part: ""
reason: "Confirmed hardcoded image/jpeg Content-Type, missing SSL context helper, and hardcoded /usr/bin/curl path. Downgraded from medium to low because it is an offline manual curation script with a curl fallback on download SSL errors and no production runtime impact."
verified_removable_lines: 0
```

## OPS-29
```yaml
id: OPS-29
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (.github/workflows/web.yaml:43, Makefile:29-31)"
proof_check: "git grep -n --untracked 'concurrency:\\|permissions:' -- .github/workflows/web.yaml .github/workflows/go.yml || echo '0 matches' -> 0 matches"
guards_checked: ".github/workflows/web.yaml:1-57, .github/workflows/go.yml:1-56, Makefile:29-31, .github/workflows/app_ci.yaml:16-21, .github/workflows/scripts.yml:16-21, and web/Dockerfile:6. web.yaml runs make web-install (npm install instead of npm ci), and neither web.yaml nor go.yml defines concurrency or least-privilege permissions."
wrong_part: ""
reason: "Confirmed mutable npm install in Web CI and missing concurrency/permissions blocks in both web.yaml and go.yml, matching medium severity for CI supply-chain/token-scope and redundant-run risk."
verified_removable_lines: 0
```

## OPS-30
```yaml
id: OPS-30
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (deploy/Dockerfile.db:4-12, 22)"
proof_check: "git grep -n --untracked 'sha256\\|USER ' -- deploy/Dockerfile* db/Dockerfile web/Dockerfile -> only base-image digest matches (db/Dockerfile:63 and deploy/Dockerfile.db:14 FROM golang:1.26@sha256:...); 0 download checksum verifications and 0 USER directives"
guards_checked: "deploy/Dockerfile.db:1-35, db/Dockerfile:1-102, deploy/Dockerfile.web:1-17, web/Dockerfile:1-35, deploy/docker-compose.prod.yml:1-97. Both DB Dockerfiles curl static-curl and go-pmtiles over HTTPS without SHA256 verification and ship FROM scratch with no USER directive; web Dockerfiles also omit USER."
wrong_part: ""
reason: "Confirmed missing SHA256 verification for downloaded binaries in deploy/Dockerfile.db and db/Dockerfile and missing non-root USER directives across DB/Web Dockerfiles."
verified_removable_lines: 0
```

## OPS-31
```yaml
id: OPS-31
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (.github/workflows/app_ci.yaml:6-9, .github/workflows/web.yaml:6-8, .github/workflows/go.yml:6-10)"
proof_check: "git grep -n --untracked 'contracts/\\|fixtures/gpx-corpus' -- .github/workflows -> matches only app_ci.yaml:9 and :14 (fixtures/gpx-corpus/**); git grep -n --untracked 'contracts' -- app web db confirms app, db, and web tests all read contracts/fixtures"
guards_checked: ".github/workflows/app_ci.yaml:3-15, .github/workflows/go.yml:3-17, .github/workflows/web.yaml:3-13, app/test/contract/error_envelope_contract_test.dart, db/routes/contract_fixtures_test.go, web/src/hooks.contract_fixtures.test.ts, web/src/lib/models/gpx/gpx-corpus.test.ts. web.yaml also runs make db-build-docker and Playwright tests against db without triggering on db/**."
wrong_part: ""
reason: "Confirmed CI path-filter gaps for contracts/**, fixtures/gpx-corpus/**, and db/**. Downgraded from high to medium under §6 because it is a CI trigger omission risk rather than a runtime behavior bug hit in normal app use."
verified_removable_lines: 0
```

## OPS-32
```yaml
id: OPS-32
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (.github/workflows/scripts.yml:6-9, 27-31)"
proof_check: "git grep -n --untracked 'salvamont_ro\\.json\\|romania_peaks_v1\\.json\\|romania_emergency_112\\.json' -- .github Makefile || echo '0 matches' -> 0 matches"
guards_checked: ".github/workflows/scripts.yml:1-31, Makefile:100-103, scripts/test_build_salvamont_ro.py, scripts/test_extract_romania_cell_towers.py, scripts/test_extract_romania_peaks.py. Those three test suites assert byte-identity between web and app JSON copies, so edits solely to the JSON bundles bypass scripts.yml; scripts without unit tests also have no syntax/compileall check."
wrong_part: ""
reason: "Confirmed that scripts.yml omits the generated web/app JSON bundle paths covered by scripts byte-parity tests and runs no Python compileall/lint check."
verified_removable_lines: 0
```

## OPS-33
```yaml
id: OPS-33
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (.github/workflows/go.yml:34-46)"
proof_check: "git grep -n --untracked 'gofmt\\|go vet' -- .github/workflows Makefile -> matches only .github/workflows/go.yml:37 (working-directory: db) and Makefile:9 (cd db && go vet ./...)"
guards_checked: ".github/workflows/go.yml:18-47 and Makefile:3-75. plugins-test and plugins-build still run in go.yml, but gofmt and go vet only cover db/ and skip plugins/{sdk,hammerhead,komoot,strava}."
wrong_part: ""
reason: "Confirmed plugins/ Go modules are excluded from gofmt and go vet checks in go.yml and Makefile. Downgraded from medium to low as minor CI lint hygiene since plugins-test and plugins-build already run."
verified_removable_lines: 0
```

## OPS-34
```yaml
id: OPS-34
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (.github/workflows/app_ci.yaml:42-48)"
proof_check: "git grep -n --untracked 'build_runner\\|gen-l10n\\|openapi:generate' -- .github/workflows Makefile -> matches only .github/workflows/release.yaml:66 (npm --prefix web run openapi:generate)"
guards_checked: ".github/workflows/app_ci.yaml:1-48, .github/workflows/web.yaml:1-57, .github/workflows/release.yaml:60-71, Makefile:95-97, web/package.json:9. Neither app_ci.yaml nor web.yaml verifies that committed generated Dart files (*.g.dart, *.freezed.dart, app_localizations*.dart) or generated OpenAPI outputs match source."
wrong_part: ""
reason: "Confirmed absence of CI drift checks for committed codegen outputs in app_ci.yaml and web.yaml."
verified_removable_lines: 0
```

## OPS-35
```yaml
id: OPS-35
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (app/analysis_options.yaml:1-14)"
proof_check: "git grep -n --untracked 'unawaited_futures\\|discarded_futures\\|cancel_subscriptions\\|close_sinks' -- app/analysis_options.yaml || echo '0 matches' -> 0 matches"
guards_checked: "app/analysis_options.yaml:1-14 and .github/workflows/app_ci.yaml:44-45. §3 notes style-only flutter analyze infos are ignored, and adding stricter linter rules is an L6 hygiene suggestion."
wrong_part: ""
reason: "Confirmed app/analysis_options.yaml enables only package:flutter_lints/flutter.yaml plus riverpod_lint and CI runs --no-fatal-infos. Re-graded from medium to info per §6 (L6 suggestion)."
verified_removable_lines: 0
```

## OPS-36
```yaml
id: OPS-36
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (fixtures/gpx-corpus/README.md:44-45, 195-196)"
proof_check: "ls -d fixtures/gpx-corpus/*/ app/test/util/gpx/corpus_test.dart -> 16 fixture dirs (01-..16-) and app/test/util/gpx/corpus_test.dart; git grep -n --untracked 'fixtures/' -- app web db shows only contracts/fixtures, fixtures/gpx-corpus, app/test/fixtures/field/2026-11-21, and web/tests/playwright/fixtures/avatar.webp"
guards_checked: "fixtures/gpx-corpus/README.md:1-204, web/src/lib/emergency/, web/src/lib/navigation/, app/lib/util/emergency/, app/lib/util/navigation/. Multiple shared Dart/TS algorithm ports exist (gsm_viewshed, rescue_coordinates, salvamont_resolver, eta_calculator, off_trail_router, peak_finder_engine, etc.) with no shared golden fixtures; README still lists 12-dense-switchback as last and test/util/gpx_corpus_test.dart."
wrong_part: ""
reason: "Confirmed stale paths/count in fixtures/gpx-corpus/README.md and absence of cross-language golden vectors beyond GPX and error envelopes. Re-graded from medium to info per §6 (L6 suggestion and doc tidy-up; §3 states Dart<->TS ports are deliberate)."
verified_removable_lines: 0
```

## OPS-37
```yaml
id: OPS-37
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (contracts/fixtures/go_consent_required.json:1-11, contracts/fixtures/web_consent_required.json:1-17)"
proof_check: "ls contracts/fixtures/ -> exact 13 go_*.json and web_*.json error envelope fixtures"
guards_checked: "contracts/fixtures/*, db/routes/contract_fixtures_test.go, web/src/hooks.contract_fixtures.test.ts, app/test/contract/error_envelope_contract_test.dart. web_consent_required.json emits both details and legacy detail, web_backend_unavailable.json omits error, and no SSE/SOS/header fixtures exist."
wrong_part: ""
reason: "Confirmed contracts/fixtures/ only pins error envelopes (with minor Go/Web schema differences) and lacks SSE, SOS, and X-Min-App-Version header fixtures. Re-graded from medium to info per §6 (L6 contract-expansion suggestion)."
verified_removable_lines: 0
```

## OPS-38
```yaml
id: OPS-38
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (scripts/dem_elevation.py:230-248)"
proof_check: "git grep -n --untracked 'enrich_segments_with_elevation' -- scripts -> scripts/dem_elevation.py:187 and scripts/extract_romania_osm_trails.py:32, 710"
guards_checked: "scripts/dem_elevation.py:180-256 and fixtures/gpx-corpus/README.md:108-116. dem_elevation.py is used only by extract_romania_osm_trails.py on smoothed DEM-sampled OSM segments (not GPX track files), where it drops unconfirmed <5 m end-of-segment excursions instead of using the GPX finalElevationGain state machine."
wrong_part: ""
reason: "Confirmed simpler hysteresis accumulator in scripts/dem_elevation.py compared to the GPX corpus finalElevationGain algorithm. Re-graded from low to info per §6 (L6 alignment/test suggestion on an offline OSM script)."
verified_removable_lines: 0
```

## PLAN-01
```yaml
id: PLAN-01
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/components/route_planner/settings_tab.dart:144-152, app/lib/provider/route_anchor_provider.dart:111-123, app/lib/util/route/route_intelligence_analyzer.dart:75-84, 251-254)"
proof_check: "git grep -n --untracked -w 'costingOptionsFor' -- app/lib -> 4 call sites in settings_tab.dart (lines 146, 162, 178, 234) and definitions/docs in route_travel_bucket.dart (lines 16, 27, 354, 366)"
guards_checked: "settings_tab.dart:140-241, route_travel_bucket.dart:322-377, route_anchor_provider.dart:111-165, 280-308, route_intelligence_analyzer.dart:60-267, elevation_tab.dart:28-30, route_anchor_list_tab.dart:90-103, route_planner_screen.dart:486-492, 1414-1417, 1672. _resolveSegment sends costingOptions (with walking_speed/cycling_speed scaled by paceLevel.speedMultiplier) to Valhalla and stores summary['time'] in segment.durationSeconds; RouteIntelligenceAnalyzer.analyzeSegments then multiplies that already-scaled valhallaDurationSeconds by paceLevel.durationMultiplier again, while ElevationTab and RouteAnchorListTab read un-multiplied estimatedDurationSeconds/cumulativeStatsByAnchorId."
wrong_part: ""
reason: "Confirmed double-application of FitnessPaceLevel to Valhalla-routed segments in RouteIntelligenceAnalyzer and desync between the intelligence banner and ElevationTab/RouteAnchorListTab duration readouts."
verified_removable_lines: 0
```

## PLAN-02
```yaml
id: PLAN-02
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/components/route_planner/settings_tab.dart:156-170, app/lib/provider/route_anchor_provider.dart:674-682)"
proof_check: "git grep -n --untracked -w 'updateRoutingConstraints\\|switchProfile' -- app/lib -> switchProfile called at settings_tab.dart:144, 160, 176, 232 and defined at route_anchor_provider.dart:674; updateRoutingConstraints defined at route_anchor_provider.dart:937 and called at route_planner_screen.dart:253, 404, 418"
guards_checked: "settings_tab.dart:156-186, route_anchor_provider.dart:674-715, 937-990, route_planner_screen.dart:399-425, and app/test/util/route/fitness_pace_test.dart:546-673. RoutePlannerScreen listens to maxSacGradeProvider and avoidSteepHillsProvider and calls updateRoutingConstraints (preserving undo/redo, offGrid, and edit-mode straight segments), but SettingsTab synchronously calls switchProfile first, wiping undoStack/redoStack, firing resolveAllSegments(preserveOffGrid: false), and making RoutePlannerScreen's updateRoutingConstraints short-circuit at line 964."
wrong_part: ""
reason: "Confirmed SettingsTab's SAC/steep handlers call switchProfile, clearing undo/redo history and overwriting off-grid and edit-mode segments in normal planner use."
verified_removable_lines: 0
```

## PLAN-03
```yaml
id: PLAN-03
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/components/route_planner/route_anchor_list_tab.dart:330-339, app/lib/routes/multi_day_planner_screen.dart:204-211)"
proof_check: "git grep -n --untracked -w 'hutsAndShelters' -- app/lib app/test -> production references only in multi_day_planner_screen.dart (32, 40, 88, 202, 226) and multi_day_stage_splitter.dart (441, 463, 531); RouteAnchorListTab omits hutsAndShelters and waterPoints, and MultiDayPlannerScreen never passes sunsetCalculator with DEM"
guards_checked: "route_anchor_list_tab.dart:319-341, multi_day_planner_screen.dart:26-95, 197-228, router_provider.dart:579-584, multi_day_stage_splitter.dart:441-443, 587. Not covered by any §3 exemption: MultiDayPlannerScreen exposes _snapToHuts = true in UI and MultiDayStageSplitter supports huts, water points, and DEM ridge-sunset, but none of those inputs are ever supplied in production."
wrong_part: ""
reason: "Confirmed that the sole production entry point (/planner/multi-day in RouteAnchorListTab) never passes hutsAndShelters or waterPoints, and MultiDayPlannerScreen neither fetches POIs nor passes terrainDemGrid to RidgeSunsetCalculator."
verified_removable_lines: 0
```
