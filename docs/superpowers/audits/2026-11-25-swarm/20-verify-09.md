# Verification Batch 09 (`OPS-12` .. `OPS-26`)

```yaml
id: OPS-12
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (scripts/build_salvamont_ro.py:66-72, scripts/extract_romania_osm_trails.py:116-123, scripts/enrich_trail_photos_commons.py:143-148; also scripts/extract_romania_cell_towers.py:137-143, scripts/extract_romania_peaks.py:50-57)"
proof_check: "git grep -n --untracked -w 'haversine_meters\\|haversine_m\\|_distance_m' -- scripts | grep 'def ' -> 5 matches: build_salvamont_ro.py:66 (lat,lon), enrich_trail_photos_commons.py:143 (lat,lon), extract_romania_cell_towers.py:137 (lat,lon), extract_romania_osm_trails.py:116 (lon,lat), extract_romania_peaks.py:50 (lat,lon)"
guards_checked: "Checked all callers across scripts/: extract_romania_osm_trails.py callers pass (lon, lat) consistently with its inverted signature, while the other 4 take (lat, lon). No scripts/_common.py exists yet."
wrong_part: ""
reason: "Five duplicated Haversine implementations across scripts/ with inverted (lon, lat) vs (lat, lon) parameter order under the same haversine_meters name; fits >=3 duplicated places with signature-inversion risk."
verified_removable_lines: 20
```

```yaml
id: OPS-13
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (scripts/build_salvamont_ro.py:26-35; identical in scripts/dem_elevation.py:14-23, scripts/extract_romania_cell_towers.py:32-41, scripts/extract_romania_peaks.py:21-30)"
proof_check: "git grep -n --untracked 'def _make_ssl_context' -- scripts -> 4 matches at build_salvamont_ro.py:26, dem_elevation.py:14, extract_romania_cell_towers.py:32, extract_romania_peaks.py:21; enrich_trail_photos_commons.py:375,586,623,657 omits context=_SSL_CTX"
guards_checked: "Checked all HTTP/HTTPS calls in scripts/enrich_trail_photos_commons.py and verified no shared scripts/_common.py exists yet."
wrong_part: ""
reason: "Four identical 10-line _make_ssl_context() helpers are duplicated across offline scripts while enrich_trail_photos_commons.py omits the custom certifi/CA fallback."
verified_removable_lines: 24
```

```yaml
id: OPS-14
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (scripts/build_salvamont_ro.py:687-712, scripts/extract_romania_cell_towers.py:613-638, scripts/extract_romania_peaks.py:448-473)"
proof_check: "git grep -n --untracked 'def _write_text_atomic' -- scripts -> 3 matches at build_salvamont_ro.py:687, extract_romania_cell_towers.py:613, extract_romania_peaks.py:448"
guards_checked: "Verified all 3 implementations are identical 26-line functions and no shared scripts/_common.py exists."
wrong_part: ""
reason: "Three identical 26-line atomic temp-file-and-replace helpers duplicated across dataset builder scripts."
verified_removable_lines: 45
```

```yaml
id: OPS-15
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (scripts/enrich_trail_photos_commons.py:113-125, scripts/extract_romania_osm_trails.py:136-149, scripts/extract_romania_peaks.py:115-124; also scripts/build_salvamont_ro.py:184-188,393-394)"
proof_check: "git grep -n --untracked 'def fold_diacritics\\|maketrans' -- scripts -> 5 matches: build_salvamont_ro.py:185 & 393, enrich_trail_photos_commons.py:113, extract_romania_osm_trails.py:136, extract_romania_peaks.py:116"
guards_checked: "Checked callers in all 4 scripts; enrich_trail_photos_commons and extract_romania_osm_trails use replace+NFKD (with only the latter collapsing whitespace), while build_salvamont_ro and extract_romania_peaks use Romanian-only str.maketrans tables."
wrong_part: ""
reason: "Five diacritic-folding implementations across 4 scripts with inconsistent normalization (NFKD vs Romanian-only maketrans, whitespace collapsing vs none)."
verified_removable_lines: 12
```

```yaml
id: OPS-16
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (scripts/enrich_trail_photos_commons.py:610-616, scripts/import_trails_pocketbase.py:121-126; also scripts/unpublish_long_trails.py:128-138)"
proof_check: "git grep -n --untracked 'auth-with-password\\|http.client.HTTPSConnection' -- scripts -> 6 matches across enrich_trail_photos_commons.py:615,657, import_trails_pocketbase.py:79,124,144, unpublish_long_trails.py:131"
guards_checked: "Checked unpublish_long_trails.py:21 (already imports ensure_curator_account and json_request from import_trails_pocketbase, yet duplicates auth-with-password POST at 128-134) and enrich_trail_photos_commons.py:610-686 (duplicates auth + raw http.client multipart PATCH)."
wrong_part: ""
reason: "Three PocketBase utility scripts duplicate auth-with-password and raw http.client multipart PATCH/POST boilerplate instead of sharing a common client helper."
verified_removable_lines: 25
```

```yaml
id: OPS-17
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (scripts/unpublish_long_trails.py:17-21; also scripts/test_build_salvamont_ro.py:17-20, scripts/test_extract_romania_cell_towers.py:17-20, scripts/test_extract_romania_osm_trails.py:10-12, scripts/test_extract_romania_peaks.py:15-18, scripts/test_unpublish_long_trails.py:11-13)"
proof_check: "git grep -n --untracked 'sys\\.path\\.insert' -- scripts -> 6 matches in test_build_salvamont_ro.py:20, test_extract_romania_cell_towers.py:20, test_extract_romania_osm_trails.py:12, test_extract_romania_peaks.py:18, test_unpublish_long_trails.py:13, unpublish_long_trails.py:19"
guards_checked: "Checked Makefile:103 which already runs unittest with PYTHONPATH=scripts; direct invocation of python3 scripts/unpublish_long_trails.py also puts scripts/ on sys.path[0] automatically, though running unittest on a single test file without PYTHONPATH=scripts would need either PYTHONPATH or scripts/__init__.py + package imports."
wrong_part: ""
reason: "Six scripts/ files repeat the same sys.path.insert(0, str(SCRIPTS_DIR)) + noqa: E402 shim despite Makefile already passing PYTHONPATH=scripts."
verified_removable_lines: 12
```

```yaml
id: OPS-18
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (web/Dockerfile:8-9,35 and deploy/Dockerfile.web:7,17; also db/Dockerfile:1-102 and deploy/Dockerfile.db:1-35)"
proof_check: "git grep -n --untracked 'Dockerfile\\.' -- .github Makefile deploy docker-compose.yml -> 2 matches in deploy/docker-compose.prod.yml:36,66; git grep -n --untracked 'docker buildx build' -- .github Makefile -> 7 matches building db/ and web/"
guards_checked: "Checked deploy/docker-compose.prod.yml, .github/workflows/release.yaml, release_dev.yaml, and Makefile. deploy/Dockerfile.db pins single-arch amd64/GOMAXPROCS=1 and deploy/Dockerfile.web uses host-built ./build for low-RAM VPS, but deploy/Dockerfile.web also diverges on runtime CMD (conditional watcher.js + --max-old-space-size=512 vs unconditional npm run start)."
wrong_part: ""
reason: "Two duplicated Dockerfile pairs (db/ vs deploy/Dockerfile.db and web/ vs deploy/Dockerfile.web) with drifted build and runtime CMD behavior requiring manual synchronization."
verified_removable_lines: 30
```

```yaml
id: OPS-19
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (scripts/extract_romania_peaks.py:218,220,225 and scripts/extract_romania_cell_towers.py:109,115,116)"
proof_check: "Re-ran python3 comparison script -> identical output; note 'Vârful Păpușa (Retezat) vs Vf. Retezat: 2477.0m' is a substring artifact in the proof filter, but same-summit pairs genuinely drift up to 2597.6m (Vârful Retezat: 2597.6m, Vârful La Om: 1858.1m, Vârful Peleaga: 801.8m, Vârful Coștila: 651.9m & ele 2490 vs 2498, Vârful Pietrosul Rodnei: 311.2m, Vârful Negoiu: 206.6m, Vârful Parângul Mare: 148.5m, Vârful Postăvaru: 69.1m)."
guards_checked: "Checked consumers: extract_romania_peaks.py feeds romania_peaks_v1.json (checked against ro_massifs_v1.json in app/test/util/journal/massifs_test.dart), while extract_romania_cell_towers.py feeds romania_emergency_112.json (used by app/web gsm_viewshed). Co-located curated peaks >90m from real OSM summits also bypass deduplicate_landmarks(radius_m=90.0)."
wrong_part: ""
reason: "Curated Carpathian summit coordinates and elevations drift up to 2.6 km between extract_romania_peaks.py and extract_romania_cell_towers.py, causing inconsistent landmark coordinates and duplicate landmarks beyond the 90m merge radius."
verified_removable_lines: 0
```

```yaml
id: OPS-20
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (scripts/build_salvamont_ro.py:42-43, scripts/enrich_trail_photos_commons.py:46-49, scripts/extract_romania_cell_towers.py:46-47, scripts/extract_romania_osm_trails.py:34-35, scripts/extract_romania_peaks.py:35-36)"
proof_check: "git grep -n --untracked 'RO_LAT_MIN\\|RO_LON_MIN' -- scripts -> 3 distinct bbox bounds across 5 scripts (43.5..48.3/20.2..29.8 in build_salvamont_ro.py; 43.6..48.3/20.2..29.7 in enrich_trail_photos_commons.py; 43.4..48.5/20.0..30.0 in the other 3)"
guards_checked: "Checked all 5 scripts and confirmed no shared scripts/_common.py exists; all 3 bounding boxes cover mainland Romania with differing margins."
wrong_part: ""
reason: "Three slightly different Romania bounding-box constant sets are defined across 5 scripts instead of one shared canonical definition."
verified_removable_lines: 0
```

```yaml
id: OPS-21
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (scripts/extract_romania_cell_towers.py:359-360, 487, 519-525, 559)"
proof_check: "git grep -n --untracked 'ele_val >=' -- scripts/extract_romania_cell_towers.py -> line 487 (if ele_val >= 650 or kind == 3:) and line 559 (if ele_val >= 350 or kind == 3:)"
guards_checked: "Checked scripts/extract_romania_cell_towers.py:519-538 (area() checks classify_osm_telecom_feature and returns without calling classify_osm_landmark), lines 359-360 (docstring says 'via QLever SPARQL (or Overpass)' but only queries qlever.dev/api/osm-planet with no mirror or Overpass fallback, unlike build_salvamont_ro.py:243-351), and test_extract_romania_cell_towers.py (no test locks 650 vs 350)."
wrong_part: ""
reason: "extract_romania_cell_towers.py diverges between --online and --pbf on elevation cutoff (650m vs 350m), area-mapped huts (dropped in PBF EmergencyHandler.area), and omits the Overpass fallback documented in its docstring."
verified_removable_lines: 0
```

```yaml
id: OPS-22
verdict: PARTLY
verified_severity: low
quote_check: "PASS (app/pubspec.yaml:26, 46, 50, 75-76)"
proof_check: "git grep -n --untracked 'flutter_launcher_icons' -- app ':!app/pubspec.yaml' ':!app/pubspec.lock' -> app/flutter_launcher_icons.yaml:1; app/pubspec.lock shows flutter_launcher_icons 0.14.4, intl 0.20.3, meta 1.18.3"
guards_checked: "Checked app/lib/ imports (no runtime import of flutter_launcher_icons; intl used with flutter_localizations: sdk: flutter; meta used in dem_tile_grid.dart and disk_space.dart). intl: any is standard Flutter practice with flutter_localizations (which pins intl in the SDK, currently 0.20.3 rather than 0.20.2), and dependency_overrides: meta: ^1.18.0 is commonly required to reconcile flutter_test SDK pins against freezed/build_runner."
wrong_part: "Drop claims that 'intl: any' should be pinned to '^0.20.2' (standard with flutter_localizations and pubspec.lock resolves 0.20.3) and that 'dependency_overrides: meta' is redundant without verifying SDK solver constraints."
reason: "flutter_launcher_icons: ^0.14.4 is genuinely misplaced in runtime dependencies instead of dev_dependencies (low pubspec hygiene issue), whereas the intl and meta claims do not hold up."
verified_removable_lines: 0
```

```yaml
id: OPS-23
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/package.json:62-64, 75, 78, 89 and deploy/Dockerfile.web:6)"
proof_check: "git grep -n --untracked '@xmldom/xmldom\\|htmlparser2\\|isomorphic-xml2js\\|from \"sax\"' -- web/src -> 7 matches across gpx.ts, parse-xml.ts, format_util.ts, gpx_util.ts, tcx_stream.ts, and unit tests; also web/package.json:61 has @types/chart.js"
guards_checked: "Checked web/src callers and bundle_split_guards.test.ts: each parser serves a distinct documented purpose (htmlparser2 for HTML sanitization/formatting, sax for heap-safe streaming TCX, @xmldom/xmldom dynamically imported server-side for toGeoJSON.kml, isomorphic-xml2js for GPX object parsing/building). @types/* packages are TypeScript-only and unused at runtime even though installed by npm ci --omit=dev."
wrong_part: ""
reason: "Dev-only @types/* packages (@types/supercluster, @types/three, plus @types/chart.js) sit in runtime dependencies and get installed in production Docker images via npm ci --omit=dev; the 4 XML/HTML parsers have distinct roles (only minor image-size overhead, hence low)."
verified_removable_lines: 0
```

```yaml
id: OPS-24
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (db/go.mod:42-46)"
proof_check: "git grep -n --untracked '^require (' -- db/go.mod -> 3 matches at lines 5, 17, 35"
guards_checked: "Checked db/go.mod lines 1-68; purely cosmetic module formatting with no functional impact."
wrong_part: ""
reason: "db/go.mod has a third require block mixing direct dependencies and // indirect dependencies, tidyable with go mod tidy."
verified_removable_lines: 0
```

```yaml
id: OPS-25
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (docker-compose.yml:18-19, 67, 77 and deploy/docker-compose.prod.yml:17-18, 77, 89)"
proof_check: "git grep -n --untracked '7700:7700\\|BODY_SIZE_LIMIT\\|localhost:3000' -- docker-compose.yml deploy/docker-compose.prod.yml -> 6 exact matches"
guards_checked: "Checked CHANGELOG.md:5-6 (PocketBase was updated to 127.0.0.1:8090:8090 in docker-compose.yml:41 and BODY_SIZE_LIMIT=2G documented), web/src/routes/api/v1/health/+server.ts (verifies PocketBase reachability), and .env.example (does not document BODY_SIZE_LIMIT)."
wrong_part: ""
reason: "Sample docker-compose.yml binds Meilisearch on 0.0.0.0:7700 (while prod binds 127.0.0.1:7700), probes / instead of /api/v1/health for web healthcheck, and defaults BODY_SIZE_LIMIT to 2G vs 512M in prod."
verified_removable_lines: 0
```

```yaml
id: OPS-26
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (.github/workflows/android_apk.yaml:45-46, 65 and .github/workflows/ios_ipa.yaml:70; also .github/workflows/ios_ipa.yaml:45, 109 and .github/workflows/app_beta_release.yaml:56)"
proof_check: "git grep -n --untracked 'BASE_BUILD + \\|TAG=\"ios-latest\"' -- .github/workflows -> 5 exact matches across android_apk.yaml:46,65, app_beta_release.yaml:56, ios_ipa.yaml:45,109"
guards_checked: "Checked all 3 workflow files, altstore.json:24, and CHANGELOG.md: both android_apk.yaml and ios_ipa.yaml trigger on push to main under app/** and mutate the same 'ios-latest' GitHub release (competing release edit/create), each uses its own per-workflow GITHUB_RUN_NUMBER for BUILD, and ios_ipa.yaml:70 hardcodes v0.2.1's Romanian changelog line."
wrong_part: ""
reason: "Mobile release workflows collide on the shared 'ios-latest' tag, compute divergent BUILD numbers from separate per-workflow run counters, and hardcode stale v0.2.1 release notes in ios_ipa.yaml."
verified_removable_lines: 0
```
