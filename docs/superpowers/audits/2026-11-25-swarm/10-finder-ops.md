# Wave L Read-Only Audit — F-OPS Findings

Scope: `scripts/**`, `.github/workflows/**`, `Makefile`, `deploy/**`, `docker-compose.yml`, `app/pubspec.yaml`, `web/package.json`, `db/go.mod`, `app/analysis_options.yaml`, `contracts/**`, `fixtures/**`.

---

```yaml
id: OPS-01
lens: L1
title: "Dead dependency `flutter_rotation_sensor` still in `app/pubspec.yaml` and iOS Podfile.lock"
where:
  - "app/pubspec.yaml:31-31"
  - "app/lib/provider/compass_heading_stream_provider.dart:41-42"
quote: |
  # app/pubspec.yaml:31
    flutter_rotation_sensor: ^0.2.0
  # app/lib/provider/compass_heading_stream_provider.dart:41-42
  /// Native attitude rate: 20 Hz, same as the old flutter_rotation_sensor setup.
  const Duration kCompassSamplePeriod = Duration(milliseconds: 50);
proof:
  - cmd: "git grep -n --untracked -w 'flutter_rotation_sensor' -- app/lib app/test app/android app/ios"
    out: |
      app/ios/Podfile.lock:5:  - flutter_rotation_sensor (0.0.1):
      app/ios/Podfile.lock:11:  - flutter_rotation_sensor (from `.symlinks/plugins/flutter_rotation_sensor/ios`)
      app/ios/Podfile.lock:18:  flutter_rotation_sensor:
      app/ios/Podfile.lock:19:    :path: ".symlinks/plugins/flutter_rotation_sensor/ios"
      app/ios/Podfile.lock:24:  flutter_rotation_sensor: bf55ead3f64f27207dacc5972fe8ebe932f3de0b
      app/lib/provider/compass_heading_stream_provider.dart:41:/// Native attitude rate: 20 Hz, same as the old flutter_rotation_sensor setup.
checked: "Searched all Dart, Android, and iOS directories under app/ for package imports or symbol uses."
cost: "dead dependency: native plugin code remains compiled into Android/iOS builds and iOS Podfile.lock despite replacement by MountainMotionChannel."
fix: "Remove `flutter_rotation_sensor: ^0.2.0` from `app/pubspec.yaml` and regenerate lockfiles (`flutter pub get` / `pod install` by owner)."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-02
lens: L1
title: "Dead dependency `latlong2` in `app/pubspec.yaml`"
where:
  - "app/pubspec.yaml:48-48"
quote: |
  # app/pubspec.yaml:48
    latlong2: ^0.9.1
proof:
  - cmd: "git grep -n --untracked -w 'latlong2' -- app ':!app/pubspec.yaml' ':!app/pubspec.lock'"
    out: "0 matches"
checked: "Word-boundary grep across all of app/ excluding pubspec.yaml and pubspec.lock."
cost: "dead dependency: unnecessary transitive package resolution and maintenance surface in pubspec.lock."
fix: "Remove `latlong2: ^0.9.1` from `app/pubspec.yaml`."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-03
lens: L1
title: "Dead devDependency `json_to_arb` in `app/pubspec.yaml`"
where:
  - "app/pubspec.yaml:87-87"
quote: |
  # app/pubspec.yaml:87
    json_to_arb: ^0.1.14
proof:
  - cmd: "git grep -n --untracked -w 'json_to_arb' -- app ':!app/pubspec.yaml' ':!app/pubspec.lock'"
    out: "0 matches"
checked: "Searched all of app/ including scripts, README, and workflows for any invocation or import of json_to_arb."
cost: "dead devDependency: adds unreferenced dependency resolution to `flutter pub get`."
fix: "Remove `json_to_arb: ^0.1.14` from `app/pubspec.yaml` dev_dependencies."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-04
lens: L1
title: "Dead asset directory `assets/images/carpathians/` (~2.18 MB) bundled in `app/pubspec.yaml`"
where:
  - "app/pubspec.yaml:95-100"
quote: |
  # app/pubspec.yaml:95-100
    assets:
      - assets/svgs/
      - assets/map/
      - assets/data/
      - assets/images/carpathians/
proof:
  - cmd: "git grep -n --untracked 'assets/images\\|curatedCarpathian\\|CarpathianPhoto' -- app"
    out: |
      app/pubspec.yaml:99:    - assets/images/carpathians/
  - cmd: "ls -lh app/assets/images/carpathians/"
    out: |
      total 4392
      -rw-r--r--@ 1 grigoreursu  staff   230K Nov 18 21:28 cabana_carpati.jpg
      -rw-r--r--@ 1 grigoreursu  staff   334K Nov 18 21:28 canionul_7_scari.jpg
      -rw-r--r--@ 1 grigoreursu  staff   322K Nov 18 21:28 cascada_tamina.jpg
      -rw-r--r--@ 1 grigoreursu  staff   289K Nov 18 21:28 piatra_craiului.jpg
      -rw-r--r--@ 1 grigoreursu  staff    92K Nov 18 21:28 postavarul.jpg
      -rw-r--r--@ 1 grigoreursu  staff   228K Nov 18 21:28 predeal_clabucet.jpg
      -rw-r--r--@ 1 grigoreursu  staff   346K Nov 18 21:28 varful_ciucas.jpg
      -rw-r--r--@ 1 grigoreursu  staff   342K Nov 18 21:28 varful_piatra_mare.jpg
checked: "Searched app/ for asset path references and checked each JPEG filename across app/lib and app/test."
cost: "dead assets: 8 unreferenced JPEGs (~2.18 MB) are packaged into every Android APK/AAB and iOS IPA."
fix: "Remove `- assets/images/carpathians/` from `app/pubspec.yaml` and delete `app/assets/images/carpathians/` if curated photos are served from PocketBase."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-05
lens: L1
title: "Dead dependency `canvg` in `web/package.json`"
where:
  - "web/package.json:67-67"
  - "web/package.json:80-80"
quote: |
  # web/package.json:67 & 80
      "canvg": "^4.0.3",
      "jspdf": "^4.2.1",
proof:
  - cmd: "git grep -n --untracked 'canvg' -- web ':!web/package.json' ':!web/package-lock.json' || echo '0 matches'"
    out: "0 matches"
  - cmd: "git grep -n --untracked 'canvg' -- web/package-lock.json"
    out: |
      web/package-lock.json:30:        "canvg": "^4.0.3",
      web/package-lock.json:4292:        "canvg": "^3.0.11",
      web/package-lock.json:4298:    "node_modules/jspdf/node_modules/canvg": {
      web/package-lock.json:4300:      "resolved": "https://registry.npmjs.org/canvg/-/canvg-3.0.11.tgz",
checked: "Searched web/ for static or dynamic imports of canvg and checked print/+page.svelte jsPDF usage."
cost: "dead dependency: `canvg@^4.0.3` has zero imports and does not even deduplicate `jspdf`'s nested `canvg@^3.0.11`."
fix: "Remove `canvg` from `web/package.json` `dependencies`."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-06
lens: L1
title: "Dead/redundant dependencies `instead`, `@tiptap/extension-heading`, and `@tiptap/pm` in `web/package.json`"
where:
  - "web/package.json:52-57"
  - "web/package.json:76-76"
quote: |
  # web/package.json:52-57
      "@tiptap/extension-heading": "^3.31.0",
      "@tiptap/extension-link": "^3.31.0",
      "@tiptap/extension-mention": "^3.32.0",
      "@tiptap/extension-placeholder": "^3.32.0",
      "@tiptap/pm": "^3.32.0",
      "@tiptap/starter-kit": "^3.32.0",
  # web/package.json:76
      "instead": "^1.0.3",
proof:
  - cmd: "git grep -n --untracked -E 'from [\"\\x27]instead[\"\\x27]|require\\([\"\\x27]instead[\"\\x27]\\)' -- web || echo '0 matches'"
    out: "0 matches"
  - cmd: "git grep -n --untracked '@tiptap/extension-heading\\|@tiptap/pm' -- web ':!web/package.json' ':!web/package-lock.json' || echo '0 matches'"
    out: "0 matches"
checked: "Verified imports in web/src/lib/components/base/editor.svelte and across all JS/TS/Svelte files under web/."
cost: "dead dependencies: `instead` is completely unreferenced, while `@tiptap/extension-heading` and `@tiptap/pm` are already transitive dependencies of `@tiptap/starter-kit` and `@tiptap/core`."
fix: "Remove `instead`, `@tiptap/extension-heading`, and `@tiptap/pm` from `web/package.json` `dependencies`."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-07
lens: L1
title: "Dead runtime dependency `@types/chart.js` in `web/package.json`"
where:
  - "web/package.json:61-61"
  - "web/package.json:68-68"
quote: |
  # web/package.json:61 & 68
      "@types/chart.js": "^4.0.1",
      "chart.js": "^4.6.1",
proof:
  - cmd: "git grep -n --untracked '@types/chart\\.js' -- web ':!web/package.json' ':!web/package-lock.json' || echo '0 matches'"
    out: "0 matches"
checked: "Searched web/ for direct references to `@types/chart.js`; `chart.js` v4 bundles its own TypeScript declarations."
cost: "dead dependency: `@types/chart.js` is both obsolete for `chart.js` v4 and misplaced in runtime `dependencies`."
fix: "Remove `@types/chart.js` from `web/package.json`."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-08
lens: L1
title: "Dead constant `SKADI_URL_TEMPLATE` in `scripts/dem_elevation.py`"
where:
  - "scripts/dem_elevation.py:28-31"
  - "scripts/dem_elevation.py:40-48"
quote: |
  # scripts/dem_elevation.py:28-31
  SKADI_URL_TEMPLATE = (
      "https://s3.amazonaws.com/elevation-tiles-prod/skadi/"
      "{ns}{lat:02d}/{ns}{lat:02d}{ew}{lon:03d}.hgt.gz"
  )
  # scripts/dem_elevation.py:45-48
      return (
          f"https://s3.amazonaws.com/elevation-tiles-prod/skadi/"
          f"{ns}{lat_abs:02d}/{ns}{lat_abs:02d}{ew}{lon_abs:03d}.hgt.gz"
      )
proof:
  - cmd: "git grep -n --untracked -w 'SKADI_URL_TEMPLATE' -- scripts"
    out: |
      scripts/dem_elevation.py:28:SKADI_URL_TEMPLATE = (
checked: "Searched all scripts/ files for uses of `SKADI_URL_TEMPLATE`; `tile_url()` duplicates the URL string instead."
cost: "dead code: unused template constant risks diverging from `tile_url()` if URL changes."
fix: "Either format `SKADI_URL_TEMPLATE.format(...)` inside `tile_url()` or remove `SKADI_URL_TEMPLATE`."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-09
lens: L1
title: "Dead helper `fetch_trails_needing_photos` in `scripts/enrich_trail_photos_commons.py`"
where:
  - "scripts/enrich_trail_photos_commons.py:551-559"
quote: |
  # scripts/enrich_trail_photos_commons.py:551-559
  def fetch_trails_needing_photos(base_url: str, limit: int = 0) -> list[dict[str, Any]]:
      trails: list[dict[str, Any]] = []
      for item in fetch_public_trails(base_url):
          photos = item.get("photos") or []
          if all(is_placeholder_photo(p) for p in photos):
              trails.append(item)
              if limit > 0 and len(trails) >= limit:
                  return trails
      return trails
proof:
  - cmd: "git grep -n --untracked -w 'fetch_trails_needing_photos' -- scripts"
    out: |
      scripts/enrich_trail_photos_commons.py:551:def fetch_trails_needing_photos(base_url: str, limit: int = 0) -> list[dict[str, Any]]:
checked: "Searched all scripts/ and tests for callers; `main()` at lines 1039-1046 re-implements the same filter inline."
cost: "dead code: duplicates the placeholder filtering logic in `main()` without being called or tested."
fix: "Remove `fetch_trails_needing_photos` or call it from `main()`."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-10
lens: L1
title: "Dead/drifted reverse proxy config `deploy/nginx.trasee.conf` alongside canonical `deploy/Caddyfile`"
where:
  - "deploy/nginx.trasee.conf:24-36"
  - "deploy/Caddyfile:11-26"
quote: |
  # deploy/nginx.trasee.conf:24-28 & 36
      ssl_protocols       TLSv1.3;
      ssl_early_data      on;

      add_header Alt-Svc 'h3=":443"; ma=86400' always;
      client_max_body_size 512m;
  # ...
          proxy_set_header X-Real-IP $remote_addr;
  # deploy/Caddyfile:11-12 & 25-26
  		trusted_proxies static 173.245.48.0/20 ...
  		client_ip_headers CF-Connecting-IP
  # ...
  	header /api/* X-Min-App-Version "{$MIN_APP_VERSION:0.2.0}"
  	header /api/* +Access-Control-Expose-Headers "X-Min-App-Version"
proof:
  - cmd: "git grep -n --untracked 'nginx.trasee.conf' -- .github Makefile deploy docker-compose.yml db web app || echo '0 matches'"
    out: "0 matches"
checked: "Searched workflows, Makefile, deploy/, docker-compose.yml, db/, web/, app/ for references to `nginx.trasee.conf`."
cost: "dead/drifted deploy config: if someone deploys `nginx.trasee.conf`, `ssl_early_data on` enables TLS 1.3 0-RTT replay on mutations, `$remote_addr` collapses all Cloudflare visitors to edge IPs for rate limiting, and `X-Min-App-Version` is missing."
fix: "Delete `deploy/nginx.trasee.conf` if Caddy is canonical, or align it with `deploy/Caddyfile` (disable `ssl_early_data`, add `real_ip_header CF-Connecting-IP`, add `X-Min-App-Version`)."
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-11
lens: L1
title: "Stale reference to non-existent `deploy/README` in `db/main.go`"
where:
  - "db/main.go:45-49"
quote: |
  # db/main.go:45-49
  	if len(encryptionKey) != 32 {
  		// terminate if the encryption key is not set or is not exactly 32 bytes long,
  		// as this is a requirement for PocketBase to function properly.
  		log.Fatal("POCKETBASE_ENCRYPTION_KEY must be exactly 32 bytes long (see deploy/README)")
  	}
proof:
  - cmd: "ls -la deploy/"
    out: |
      Caddyfile
      Dockerfile.db
      Dockerfile.web
      docker-compose.prod.yml
      nginx.trasee.conf
checked: "Listed `deploy/` directory and verified no `deploy/README*` file exists."
cost: "Operator startup error points to a non-existent documentation path."
fix: "Add `deploy/README.md` documenting production env/proxy setup or update `db/main.go:48` to point to `.env.example` / `deploy/docker-compose.prod.yml`."
effort: S
severity: info
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-12
lens: L2
title: "Five duplicated Haversine distance functions across `scripts/` with inverted parameter orders"
where:
  - "scripts/build_salvamont_ro.py:66-72"
  - "scripts/extract_romania_cell_towers.py:137-143"
  - "scripts/extract_romania_peaks.py:50-57"
  - "scripts/extract_romania_osm_trails.py:116-123"
  - "scripts/enrich_trail_photos_commons.py:143-148"
quote: |
  # scripts/build_salvamont_ro.py:66-72
  def haversine_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
      r = 6_371_000.0
  # ...
      return 2.0 * r * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))
  # scripts/extract_romania_osm_trails.py:116-123
  def haversine_meters(lon1: float, lat1: float, lon2: float, lat2: float) -> float:
      r = 6371000.0
  # ...
      return 2.0 * r * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))
  # scripts/enrich_trail_photos_commons.py:143-148
  def _distance_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
  # ...
      return 2 * r * math.asin(min(1.0, math.sqrt(a)))
proof:
  - cmd: "git grep -n --untracked -w 'haversine_meters\\|haversine_m\\|_distance_m' -- scripts | grep 'def '"
    out: |
      scripts/build_salvamont_ro.py:66:def haversine_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
      scripts/enrich_trail_photos_commons.py:143:def _distance_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
      scripts/extract_romania_cell_towers.py:137:def haversine_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
      scripts/extract_romania_osm_trails.py:116:def haversine_meters(lon1: float, lat1: float, lon2: float, lat2: float) -> float:
      scripts/extract_romania_peaks.py:50:def haversine_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
checked: "Read all 5 definitions in scripts/ and verified parameter order and formula."
cost: "5x duplicated geo math where `extract_romania_osm_trails.py` swaps `(lon, lat)` vs `(lat, lon)` under the identical function name `haversine_meters`, creating a latent call-site bug."
fix: "Extract a single `haversine_meters(lat1, lon1, lat2, lon2)` (and optional `haversine_lonlat`) into `scripts/_common.py` and import it."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-13
lens: L2
title: "Duplicated `_make_ssl_context()` across 4 scripts (and omitted in `enrich_trail_photos_commons.py`)"
where:
  - "scripts/build_salvamont_ro.py:26-38"
  - "scripts/dem_elevation.py:14-26"
  - "scripts/extract_romania_cell_towers.py:32-44"
  - "scripts/extract_romania_peaks.py:21-33"
quote: |
  # scripts/build_salvamont_ro.py:26-35 (identical in dem_elevation.py, extract_romania_cell_towers.py, extract_romania_peaks.py)
  def _make_ssl_context() -> ssl.SSLContext:
      try:
          import certifi

          return ssl.create_default_context(cafile=certifi.where())
      except ImportError:
          for ca_path in ("/etc/ssl/cert.pem", "/etc/ssl/certs/ca-certificates.crt"):
              if Path(ca_path).exists():
                  return ssl.create_default_context(cafile=ca_path)
          return ssl.create_default_context()
proof:
  - cmd: "git grep -n --untracked 'def _make_ssl_context' -- scripts"
    out: |
      scripts/build_salvamont_ro.py:26:def _make_ssl_context() -> ssl.SSLContext:
      scripts/dem_elevation.py:14:def _make_ssl_context() -> ssl.SSLContext:
      scripts/extract_romania_cell_towers.py:32:def _make_ssl_context() -> ssl.SSLContext:
      scripts/extract_romania_peaks.py:21:def _make_ssl_context() -> ssl.SSLContext:
checked: "Verified all 4 implementations are identical line-for-line, while `enrich_trail_photos_commons.py` lacks it."
cost: "4x duplicated SSL/certifi bootstrap boilerplate."
fix: "Move `make_ssl_context()` to `scripts/_common.py` and reuse it across all 5 HTTP-fetching scripts."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-14
lens: L2
title: "Duplicated `_write_text_atomic()` across 3 dataset builder scripts"
where:
  - "scripts/build_salvamont_ro.py:687-712"
  - "scripts/extract_romania_cell_towers.py:613-638"
  - "scripts/extract_romania_peaks.py:448-473"
quote: |
  # scripts/build_salvamont_ro.py:687-698 (identical in extract_romania_cell_towers.py and extract_romania_peaks.py)
  def _write_text_atomic(out_path: Path, content: str) -> None:
      out_path.parent.mkdir(parents=True, exist_ok=True)
      mode = (out_path.stat().st_mode & 0o777) if out_path.exists() else 0o644
      tmp_path: Path | None = None
      try:
          with tempfile.NamedTemporaryFile(
              mode="w",
              encoding="utf-8",
              dir=out_path.parent,
              prefix=f".{out_path.name}.",
              suffix=".tmp",
              delete=False,
          ) as fh:
proof:
  - cmd: "git grep -n --untracked 'def _write_text_atomic' -- scripts"
    out: |
      scripts/build_salvamont_ro.py:687:def _write_text_atomic(out_path: Path, content: str) -> None:
      scripts/extract_romania_cell_towers.py:613:def _write_text_atomic(out_path: Path, content: str) -> None:
      scripts/extract_romania_peaks.py:448:def _write_text_atomic(out_path: Path, content: str) -> None:
checked: "Compared all 3 implementations line-by-line; all 26 lines are identical."
cost: "3x duplicated atomic temp-file + fsync + chmod + replace writer."
fix: "Extract `write_text_atomic()` into `scripts/_common.py`."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-15
lens: L2
title: "Duplicated Romanian diacritic folding across 4 scripts with inconsistent normalization"
where:
  - "scripts/enrich_trail_photos_commons.py:113-125"
  - "scripts/extract_romania_osm_trails.py:136-149"
  - "scripts/build_salvamont_ro.py:184-188"
  - "scripts/extract_romania_peaks.py:115-124"
quote: |
  # scripts/enrich_trail_photos_commons.py:113-125
  def fold_diacritics(text: str) -> str:
      replaced = (
          text.lower()
          .replace("ă", "a")
  # ...
      decomposed = unicodedata.normalize("NFKD", replaced)
      return "".join(ch for ch in decomposed if not unicodedata.combining(ch))
  # scripts/extract_romania_osm_trails.py:147-149
      decomposed = unicodedata.normalize("NFKD", replaced)
      ascii_only = "".join(ch for ch in decomposed if not unicodedata.combining(ch))
      return " ".join(ascii_only.split())
  # scripts/extract_romania_peaks.py:116-117
      tr = str.maketrans("ăâîșțĂÂÎȘȚşţŞŢ", "aaistAAISTstST")
      s = name.translate(tr).lower().strip()
proof:
  - cmd: "git grep -n --untracked 'def fold_diacritics\\|maketrans' -- scripts"
    out: |
      scripts/build_salvamont_ro.py:185:    tr = str.maketrans("ăâîșțĂÂÎȘȚşţŞŢ", "aaistAAISTstST")
      scripts/build_salvamont_ro.py:393:    tr = str.maketrans("ăâîșțşţ", "aaistst")
      scripts/enrich_trail_photos_commons.py:113:def fold_diacritics(text: str) -> str:
      scripts/extract_romania_osm_trails.py:136:def fold_diacritics(text: str) -> str:
      scripts/extract_romania_peaks.py:116:    tr = str.maketrans("ăâîșțĂÂÎȘȚşţŞŢ", "aaistAAISTstST")
checked: "Compared all 5 diacritic normalization blocks across the 4 scripts."
cost: "5 implementations across 4 scripts; `extract_romania_peaks.py` and `build_salvamont_ro.py` miss non-Romanian Latin accents (e.g. Hungarian `é`, `á` in Transylvanian names like `menedék`), and two `fold_diacritics` functions differ in whitespace collapsing."
fix: "Consolidate a single `fold_diacritics()` in `scripts/_common.py` using NFKD decomposition."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-16
lens: L2
title: "Duplicated PocketBase auth and HTTP/multipart upload boilerplate across 3 scripts"
where:
  - "scripts/enrich_trail_photos_commons.py:610-686"
  - "scripts/import_trails_pocketbase.py:52-147"
  - "scripts/unpublish_long_trails.py:128-138"
quote: |
  # scripts/enrich_trail_photos_commons.py:610-616
  def authenticate_pocketbase(
      base_url: str,
      email: str,
      password: str,
  ) -> str:
      url = f"{base_url.rstrip('/')}/api/collections/users/auth-with-password"
  # scripts/import_trails_pocketbase.py:121-126
          auth = json_request(
              base_url,
              "POST",
              "/api/collections/users/auth-with-password",
              {"identity": email, "password": password},
          )
proof:
  - cmd: "git grep -n --untracked 'auth-with-password\\|http.client.HTTPSConnection' -- scripts"
    out: |
      scripts/enrich_trail_photos_commons.py:615:    url = f"{base_url.rstrip('/')}/api/collections/users/auth-with-password"
      scripts/enrich_trail_photos_commons.py:657:        http.client.HTTPSConnection
      scripts/import_trails_pocketbase.py:79:    conn_cls = http.client.HTTPSConnection if parsed.scheme == "https" else http.client.HTTPConnection
      scripts/import_trails_pocketbase.py:124:            "/api/collections/users/auth-with-password",
      scripts/import_trails_pocketbase.py:144:            "/api/collections/users/auth-with-password",
      scripts/unpublish_long_trails.py:131:            "/api/collections/users/auth-with-password",
checked: "Verified auth, JSON PATCH/GET, and raw `http.client` multipart/form-data upload code across all 3 PB scripts."
cost: "3x auth + 2x raw multipart HTTP client duplication; fixes (timeouts, SSL context, MIME headers) don't propagate across scripts."
fix: "Share a small PocketBase stdlib client helper (`json_request`, `authenticate_pocketbase`, `multipart_patch`) in `scripts/_pb_client.py`."
effort: M
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-17
lens: L2
title: "`sys.path.insert` hack repeated across 6 files in `scripts/`"
where:
  - "scripts/unpublish_long_trails.py:17-21"
  - "scripts/test_build_salvamont_ro.py:17-20"
  - "scripts/test_extract_romania_cell_towers.py:17-20"
  - "scripts/test_extract_romania_osm_trails.py:10-12"
  - "scripts/test_extract_romania_peaks.py:15-18"
  - "scripts/test_unpublish_long_trails.py:11-13"
quote: |
  # scripts/unpublish_long_trails.py:17-21
  SCRIPTS_DIR = Path(__file__).resolve().parent
  if str(SCRIPTS_DIR) not in sys.path:
      sys.path.insert(0, str(SCRIPTS_DIR))

  from import_trails_pocketbase import ensure_curator_account, json_request  # noqa: E402
proof:
  - cmd: "git grep -n --untracked 'sys\\.path\\.insert' -- scripts"
    out: |
      scripts/test_build_salvamont_ro.py:20:    sys.path.insert(0, str(SCRIPTS_DIR))
      scripts/test_extract_romania_cell_towers.py:20:    sys.path.insert(0, str(SCRIPTS_DIR))
      scripts/test_extract_romania_osm_trails.py:12:    sys.path.insert(0, str(SCRIPTS_DIR))
      scripts/test_extract_romania_peaks.py:18:    sys.path.insert(0, str(SCRIPTS_DIR))
      scripts/test_unpublish_long_trails.py:13:    sys.path.insert(0, str(SCRIPTS_DIR))
      scripts/unpublish_long_trails.py:19:    sys.path.insert(0, str(SCRIPTS_DIR))
checked: "Verified all 6 occurrences in scripts/ and Makefile `scripts-test` target (`PYTHONPATH=scripts ...`)."
cost: "6 files mutate `sys.path` with `# noqa: E402` workarounds instead of standard package imports, while `test_enrich_trail_photos_commons.py` relies on `PYTHONPATH=scripts`."
fix: "Keep `PYTHONPATH=scripts` in `Makefile` (or add `scripts/__init__.py` + package imports) and remove the 6 `sys.path.insert` shims."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-18
lens: L2
title: "Duplicate drifted Dockerfiles (`db/Dockerfile` vs `deploy/Dockerfile.db`, `web/Dockerfile` vs `deploy/Dockerfile.web`)"
where:
  - "db/Dockerfile:1-15"
  - "deploy/Dockerfile.db:1-21"
  - "web/Dockerfile:1-35"
  - "deploy/Dockerfile.web:1-17"
quote: |
  # web/Dockerfile:7-9 & 35
  COPY . .
  RUN npm run build
  # ...
  CMD ["npm", "run", "start"]
  # deploy/Dockerfile.web:7 & 17
  COPY build ./build
  # ...
  CMD ["/bin/sh", "-c", "if [ -n \"${UPLOAD_FOLDER:-}\" ] && { [ -n \"${UPLOAD_USER:-}\" ] || [ \"${ENABLE_UPLOAD_WATCHER:-}\" = \"true\" ]; }; then node watcher.js & fi; exec node --max-old-space-size=512 server.js"]
proof:
  - cmd: "git grep -n --untracked 'Dockerfile\\.' -- .github Makefile deploy docker-compose.yml"
    out: |
      deploy/docker-compose.prod.yml:36:      dockerfile: ../deploy/Dockerfile.db
      deploy/docker-compose.prod.yml:66:      dockerfile: ../deploy/Dockerfile.web
  - cmd: "git grep -n --untracked 'docker buildx build' -- .github Makefile"
    out: |
      .github/workflows/release.yaml:64:          docker buildx build db/ --no-cache -t flomp/wanderer-db:$VERSION -t flomp/wanderer-db:latest --platform=linux/amd64,linux/arm64 --push
      .github/workflows/release.yaml:67:          docker buildx build web/ --no-cache -t flomp/wanderer-web:$VERSION -t flomp/wanderer-web:latest --platform=linux/amd64,linux/arm64 --push
      .github/workflows/release.yaml:70:          docker buildx build ./docs --no-cache -t flomp/wanderer-docs:$VERSION -t flomp/wanderer-docs:latest --platform=linux/amd64,linux/arm64 --push
      .github/workflows/release_dev.yaml:49:          docker buildx build db/ --no-cache -t ghcr.io/open-wanderer/wanderer-db:dev --push
      .github/workflows/release_dev.yaml:50:          docker buildx build web/ --no-cache -t ghcr.io/open-wanderer/wanderer-web:dev --push
      Makefile:25:	docker buildx build db/ --no-cache -t flomp/wanderer-db:latest
      Makefile:47:	docker buildx build web/ --no-cache -t flomp/wanderer-web:latest
checked: "Read all 4 Dockerfiles, Makefile, release workflows, and deploy/docker-compose.prod.yml."
cost: "CI (`release.yaml`, `release_dev.yaml`, `web.yaml`) builds `db/Dockerfile` and `web/Dockerfile`, while `deploy/docker-compose.prod.yml` builds `deploy/Dockerfile.db` (amd64-only, `GOMAXPROCS=1`) and `deploy/Dockerfile.web` (assumes pre-built host `web/build/`, different entrypoint & `--max-old-space-size=512` memory cap)."
fix: "Unify into a single `db/Dockerfile` and `web/Dockerfile` (using build-args or multi-stage targets if VPS needs host-free builds), and point `deploy/docker-compose.prod.yml` at them."
effort: M
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-19
lens: L3
title: "Curated Carpathian summit coordinates drift up to 2.6 km between `extract_romania_peaks.py` and `extract_romania_cell_towers.py`"
where:
  - "scripts/extract_romania_peaks.py:210-225"
  - "scripts/extract_romania_cell_towers.py:109-118"
quote: |
  # scripts/extract_romania_peaks.py:218,220,225
          (1012, "Vârful Coștila", 45.42925, 25.48836, 2490, "peak", 170),
          (1010, "Vârful Retezat", 45.38228, 22.85294, 2482, "peak", 260),
          (1017, "Vârful La Om (Piscul Baciului)", 45.52453, 25.21453, 2238, "peak", 960),
  # scripts/extract_romania_cell_towers.py:109,115,116
          [4542339, 2548811, 2498, 1, "Vf. Coștila"],
          [4554028, 2522250, 2238, 1, "Vf. La Om (Piatra Craiului)"],
          [4536611, 2287694, 2482, 1, "Vf. Retezat"],
proof:
  - cmd: "python3 -c 'import math,sys; sys.path.insert(0,\"scripts\"); import extract_romania_peaks as p, extract_romania_cell_towers as c; hav=lambda a,b,x,y: 2*6371000*math.atan2(math.sqrt(math.sin(math.radians(x-a)/2)**2+math.cos(math.radians(a))*math.cos(math.radians(x))*math.sin(math.radians(y-b)/2)**2), math.sqrt(1-(math.sin(math.radians(x-a)/2)**2+math.cos(math.radians(a))*math.cos(math.radians(x))*math.sin(math.radians(y-b)/2)**2))); ps={n.name:n for n in p.curated_carpathian_seed_peaks()}; [print(f\"{pn.name} vs {r[4]}: {hav(pn.lat,pn.lon,r[0]/1e5,r[1]/1e5):.1f}m ele={pn.ele}v{r[2]}\") for r in c.CURATED_CARPATHIAN_SEED[\"peaks\"] for pn in ps.values() if r[4].replace(\"Vf. \",\"\").split(\" (\")[0].lower() in pn.name.lower() and hav(pn.lat,pn.lon,r[0]/1e5,r[1]/1e5)>50]'"
    out: |
      Vârful Coștila vs Vf. Coștila: 651.9m ele=2490v2498
      Vârful Negoiu vs Vf. Negoiu: 206.6m ele=2535v2535
      Vârful La Om (Piscul Baciului) vs Vf. La Om (Piatra Craiului): 1858.1m ele=2238v2238
      Vârful Păpușa (Retezat) vs Vf. Retezat: 2477.0m ele=2508v2482
      Vârful Retezat vs Vf. Retezat: 2597.6m ele=2482v2482
      Vârful Peleaga vs Vf. Peleaga: 801.8m ele=2509v2509
      Vârful Parângul Mare vs Vf. Parângul Mare: 148.5m ele=2519v2519
      Vârful Postăvaru vs Vf. Postăvaru: 69.1m ele=1799v1799
      Vârful Pietrosul Rodnei vs Vf. Pietrosul Rodnei: 311.2m ele=2303v2303
checked: "Compared all overlapping peaks between curated seeds in both scripts."
cost: "Peak Finder (`romania_peaks_v1.json`) and Emergency 112 landmarks (`romania_emergency_112.json`) disagree by up to 2.6 km on the same Carpathian summits."
fix: "Share a single verified summit table in `scripts/` (or have `extract_romania_cell_towers.py` import summit coordinates from `extract_romania_peaks.py`)."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-20
lens: L3
title: "Three divergent Romania bounding-box definitions across 5 scripts"
where:
  - "scripts/build_salvamont_ro.py:42-43"
  - "scripts/enrich_trail_photos_commons.py:46-49"
  - "scripts/extract_romania_cell_towers.py:46-47"
  - "scripts/extract_romania_osm_trails.py:34-35"
  - "scripts/extract_romania_peaks.py:35-36"
quote: |
  # scripts/build_salvamont_ro.py:42-43
  RO_LAT_MIN, RO_LAT_MAX = 43.5, 48.3
  RO_LON_MIN, RO_LON_MAX = 20.2, 29.8
  # scripts/enrich_trail_photos_commons.py:46-49
  RO_LAT_MIN = 43.6
  RO_LAT_MAX = 48.3
  RO_LON_MIN = 20.2
  RO_LON_MAX = 29.7
  # scripts/extract_romania_cell_towers.py:46-47
  RO_LAT_MIN, RO_LAT_MAX = 43.4, 48.5
  RO_LON_MIN, RO_LON_MAX = 20.0, 30.0
proof:
  - cmd: "git grep -n --untracked 'RO_LAT_MIN\\|RO_LON_MIN' -- scripts"
    out: |
      scripts/build_salvamont_ro.py:42:RO_LAT_MIN, RO_LAT_MAX = 43.5, 48.3
      scripts/build_salvamont_ro.py:43:RO_LON_MIN, RO_LON_MAX = 20.2, 29.8
      scripts/enrich_trail_photos_commons.py:46:RO_LAT_MIN = 43.6
      scripts/enrich_trail_photos_commons.py:48:RO_LON_MIN = 20.2
      scripts/extract_romania_cell_towers.py:46:RO_LAT_MIN, RO_LAT_MAX = 43.4, 48.5
      scripts/extract_romania_cell_towers.py:47:RO_LON_MIN, RO_LON_MAX = 20.0, 30.0
      scripts/extract_romania_osm_trails.py:34:RO_LAT_MIN, RO_LAT_MAX = 43.4, 48.5
      scripts/extract_romania_osm_trails.py:35:RO_LON_MIN, RO_LON_MAX = 20.0, 30.0
      scripts/extract_romania_peaks.py:35:RO_LAT_MIN, RO_LAT_MAX = 43.4, 48.5
      scripts/extract_romania_peaks.py:36:RO_LON_MIN, RO_LON_MAX = 20.0, 30.0
checked: "Inspected all 5 scripts defining `RO_LAT_MIN..RO_LON_MAX`."
cost: "Border-zone trails/photos/bases near Danube Delta (>29.7E) or southern Dobrogea (<43.6N) are inconsistently filtered across scripts."
fix: "Define canonical `RO_LAT_MIN, RO_LAT_MAX, RO_LON_MIN, RO_LON_MAX` once in `scripts/_common.py`."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-21
lens: L3
title: "`extract_romania_cell_towers.py` `--online` vs `--pbf` modes diverge on peak threshold, area huts, and Overpass fallback"
where:
  - "scripts/extract_romania_cell_towers.py:356-360"
  - "scripts/extract_romania_cell_towers.py:484-489"
  - "scripts/extract_romania_cell_towers.py:519-538"
  - "scripts/extract_romania_cell_towers.py:556-561"
quote: |
  # scripts/extract_romania_cell_towers.py:359-360 & 487
      """Fetch all Romania OSM telecom masts/towers and mountain landmarks via QLever SPARQL (or Overpass)."""
      endpoint = "https://qlever.dev/api/osm-planet"
  # ...
          if ele_val >= 650 or kind == 3:
  # scripts/extract_romania_cell_towers.py:519-525 & 559
          def area(self, a: osmium.osm.Area) -> None:
              if not a.tags or a.from_way() is False:
                  return
              tags = {t.k: t.v for t in a.tags}
              tc = classify_osm_telecom_feature(tags)
  # ...
          if ele_val >= 350 or kind == 3:
proof:
  - cmd: "git grep -n --untracked 'ele_val >=' -- scripts/extract_romania_cell_towers.py"
    out: |
      scripts/extract_romania_cell_towers.py:487:        if ele_val >= 650 or kind == 3:
      scripts/extract_romania_cell_towers.py:559:        if ele_val >= 350 or kind == 3:
checked: "Read both `fetch_online_romania_towers_and_landmarks` and `extract_from_pbf` in `scripts/extract_romania_cell_towers.py`."
cost: "Rebuilding `romania_emergency_112.json` via `--online` vs `--pbf` yields mismatched peak sets (350-649 m peaks dropped online, area huts dropped in PBF, and QLever lacks the documented Overpass/secondary QLever failover)."
fix: "Unify the landmark elevation threshold (`>= 350` or parameter), handle `classify_osm_landmark` in `EmergencyHandler.area()`, and align QLever/Overpass failover with `build_salvamont_ro.py`."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-22
lens: L3
title: "`app/pubspec.yaml` misplaces `flutter_launcher_icons` in `dependencies`, leaves `intl: any`, and duplicates `meta` in `dependency_overrides`"
where:
  - "app/pubspec.yaml:26-26"
  - "app/pubspec.yaml:46-50"
  - "app/pubspec.yaml:75-76"
quote: |
  # app/pubspec.yaml:26, 46, 50, 75-76
    flutter_launcher_icons: ^0.14.4
  # ...
    intl: any
  # ...
    meta: ^1.18.0
  # ...
  dependency_overrides:
    meta: ^1.18.0
proof:
  - cmd: "git grep -n --untracked 'flutter_launcher_icons' -- app ':!app/pubspec.yaml' ':!app/pubspec.lock'"
    out: |
      app/flutter_launcher_icons.yaml:1:flutter_launcher_icons:
checked: "Verified `flutter_launcher_icons` is only used via CLI config `flutter_launcher_icons.yaml`, `intl` has unpinned constraint `any`, and `meta` has identical `^1.18.0` in both `dependencies` and `dependency_overrides`."
cost: "Dev-only icon generator is bundled into runtime dependencies, `intl: any` allows breaking major upgrades on `pub upgrade`, and `dependency_overrides: meta` forces transitive conflict resolution."
fix: "Move `flutter_launcher_icons` to `dev_dependencies`, pin `intl: ^0.20.2` (matching `pubspec.lock`), and drop redundant `dependency_overrides: meta` if unnecessary."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-23
lens: L3
title: "`web/package.json` puts `@types/*` in runtime `dependencies` and ships 4 overlapping XML/HTML parsers"
where:
  - "web/package.json:62-64"
  - "web/package.json:75-78"
  - "web/package.json:89-89"
  - "deploy/Dockerfile.web:6-6"
quote: |
  # web/package.json:62-64, 75, 78, 89
      "@types/supercluster": "^7.1.3",
      "@types/three": "^0.186.0",
      "@xmldom/xmldom": "^0.9.12",
  # ...
      "htmlparser2": "^12.0.0",
  # ...
      "isomorphic-xml2js": "^0.1.3",
  # ...
      "sax": "^1.6.0",
  # deploy/Dockerfile.web:6
  RUN npm ci --omit=dev
proof:
  - cmd: "git grep -n --untracked '@xmldom/xmldom\\|htmlparser2\\|isomorphic-xml2js\\|from \"sax\"' -- web/src"
    out: |
      web/src/lib/models/gpx/gpx.ts:1:import * as xml2js from 'isomorphic-xml2js';
      web/src/lib/models/gpx/parse-xml.ts:1:import { Parser } from 'isomorphic-xml2js';
      web/src/lib/util/format_util.ts:2:import { Parser } from "htmlparser2";
      web/src/lib/util/gpx_util.test.ts:8:import { DOMParser as XMLDOMParser } from "@xmldom/xmldom";
      web/src/lib/util/gpx_util.ts:292:            : import("@xmldom/xmldom").then((m) => new m.DOMParser()),
      web/src/lib/util/tcx_stream.test.ts:2:import { DOMParser } from "@xmldom/xmldom";
      web/src/lib/util/tcx_stream.ts:2:import sax from "sax";
checked: "Verified all imports of `@types/*` and XML/HTML parsers across `web/src/` and `deploy/Dockerfile.web`."
cost: "`@types/supercluster` and `@types/three` are installed into production Docker images by `npm ci --omit=dev`; 4 XML/HTML parsers (`@xmldom/xmldom`, `isomorphic-xml2js`, `sax`, `htmlparser2`) inflate bundle and maintenance surface."
fix: "Move `@types/supercluster` and `@types/three` to `devDependencies`; evaluate unifying `sax` / `@xmldom/xmldom` or `isomorphic-xml2js`."
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-24
lens: L3
title: "`db/go.mod` mixes direct and `// indirect` dependencies inside a third `require` block"
where:
  - "db/go.mod:35-68"
quote: |
  # db/go.mod:42-46
  	github.com/ganigeorgiev/fexpr v0.5.0 // indirect
  	github.com/go-ap/activitypub v0.0.0-20250905102448-e9df599e4528
  	github.com/go-fed/httpsig v1.1.0
  	github.com/go-ozzo/ozzo-validation/v4 v4.3.0
  	github.com/google/uuid v1.6.0 // indirect
proof:
  - cmd: "git grep -n --untracked '^require (' -- db/go.mod"
    out: |
      db/go.mod:5:require (
      db/go.mod:17:require (
      db/go.mod:35:require (
checked: "Verified all 20 direct entries in `db/go.mod` are genuinely imported in `db/*.go`, and the 3rd `require` block mixes direct and `// indirect` modules."
cost: "Manual `go.mod` edits leave `go.mod` untidy, causing noisy diffs on any future `go mod tidy` run."
fix: "Run `cd db && go mod tidy` during a maintenance commit so direct and indirect blocks are cleanly separated."
effort: S
severity: info
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-25
lens: L3
title: "Config drift between `docker-compose.yml` and `deploy/docker-compose.prod.yml`"
where:
  - "docker-compose.yml:18-19"
  - "docker-compose.yml:67-81"
  - "deploy/docker-compose.prod.yml:17-18"
  - "deploy/docker-compose.prod.yml:77-93"
quote: |
  # docker-compose.yml:18-19, 67, 77
      ports:
        - 7700:7700
  # ...
        BODY_SIZE_LIMIT: ${BODY_SIZE_LIMIT:-2G}
  # ...
        test: ["CMD", "curl", "--fail", "http://localhost:3000/"]
  # deploy/docker-compose.prod.yml:17-18, 77, 89
      ports:
        - "127.0.0.1:7700:7700"
  # ...
        BODY_SIZE_LIMIT: ${BODY_SIZE_LIMIT:-512M}
  # ...
        test: ["CMD", "curl", "--fail", "http://localhost:3000/api/v1/health"]
proof:
  - cmd: "git grep -n --untracked '7700:7700\\|BODY_SIZE_LIMIT\\|localhost:3000' -- docker-compose.yml deploy/docker-compose.prod.yml"
    out: |
      deploy/docker-compose.prod.yml:18:      - "127.0.0.1:7700:7700"
      deploy/docker-compose.prod.yml:77:      BODY_SIZE_LIMIT: ${BODY_SIZE_LIMIT:-512M}
      deploy/docker-compose.prod.yml:89:      test: ["CMD", "curl", "--fail", "http://localhost:3000/api/v1/health"]
      docker-compose.yml:19:      - 7700:7700
      docker-compose.yml:67:      BODY_SIZE_LIMIT: ${BODY_SIZE_LIMIT:-2G}
      docker-compose.yml:77:      test: ["CMD", "curl", "--fail", "http://localhost:3000/"]
checked: "Read both compose files and `.github/workflows/web.yaml` (which uses root `docker-compose.yml`)."
cost: "Root `docker-compose.yml` binds Meilisearch `:7700` and web `:3000` on `0.0.0.0` (anyone running it on a public host exposes Meilisearch), uses `/` instead of `/api/v1/health` (missing PocketBase readiness check), and defaults `BODY_SIZE_LIMIT` to `2G` vs `512M`."
fix: "Bind `127.0.0.1:7700:7700` in root `docker-compose.yml` too, use `/api/v1/health` in the web healthcheck, and document `BODY_SIZE_LIMIT`/memory overrides in `.env.example`."
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-26
lens: L3
title: "Mobile release workflows collide on `ios-latest` tag, diverge on build numbers, and hardcode stale `altstore.json` description"
where:
  - ".github/workflows/android_apk.yaml:44-46"
  - ".github/workflows/android_apk.yaml:60-76"
  - ".github/workflows/ios_ipa.yaml:42-45"
  - ".github/workflows/ios_ipa.yaml:69-71"
  - ".github/workflows/app_beta_release.yaml:53-56"
quote: |
  # .github/workflows/android_apk.yaml:45-46 & 65
          BASE_BUILD=${PUBSPEC_VERSION#*+}
          BUILD=$((BASE_BUILD + GITHUB_RUN_NUMBER))
  # ...
          TAG="ios-latest"
  # .github/workflows/ios_ipa.yaml:70
          desc = f"v{version}: Grup Live 1-tap + Planificare tură & cod QR, poze reale din Carpați, card Salvamont compact, UI fără suprapuneri și fără date 1 ian. 1."
proof:
  - cmd: "git grep -n --untracked 'BASE_BUILD + \\|TAG=\"ios-latest\"' -- .github/workflows"
    out: |
      .github/workflows/android_apk.yaml:46:          BUILD=$((BASE_BUILD + GITHUB_RUN_NUMBER))
      .github/workflows/android_apk.yaml:65:          TAG="ios-latest"
      .github/workflows/app_beta_release.yaml:56:          BUILD=$((BASE_BUILD + RUN_NUMBER))
      .github/workflows/ios_ipa.yaml:45:          BUILD=$((BASE_BUILD + GITHUB_RUN_NUMBER))
      .github/workflows/ios_ipa.yaml:109:          TAG="ios-latest"
checked: "Read `android_apk.yaml`, `ios_ipa.yaml`, `app_beta_release.yaml`, `altstore.json`, and `app/android/app/build.gradle.kts`."
cost: "`android_apk.yaml` and `ios_ipa.yaml` race on creating/editing the same `ios-latest` release on `main` pushes; 3 separate workflows generate 3 incompatible `BUILD` numbers for the same commit via independent `GITHUB_RUN_NUMBER` counters; `ios_ipa.yaml:70` stamps a hardcoded `v0.2.1` release note into every future `altstore.json`."
fix: "Use a dedicated tag or single combined `mobile-latest` release job (or `app-latest` tag), derive `BUILD` from `BASE_BUILD` or commit count (`git rev-list --count HEAD`), and read release notes from `CHANGELOG.md` or git log instead of hardcoding `ios_ipa.yaml:70`."
effort: M
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-27
lens: L4
title: "`unpublish_long_trails.py` lacks `--max-hours > 0` validation (`--max-hours 0 --apply` unpublishes all OSM trails)"
where:
  - "scripts/unpublish_long_trails.py:112-125"
  - "scripts/unpublish_long_trails.py:139-162"
quote: |
  # scripts/unpublish_long_trails.py:112-124
      parser.add_argument(
          "--max-hours",
          type=float,
          default=12.0,
          help="Maximum allowed day-hike duration in hours (default: 12)",
      )
  # ...
      max_seconds = int(round(args.max_hours * 3600))
proof:
  - cmd: "git grep -n --untracked 'max_hours\\|max_seconds' -- scripts/unpublish_long_trails.py"
    out: |
      scripts/unpublish_long_trails.py:54:def select_long_trails(rows: list[dict[str, Any]], max_seconds: int | float) -> list[dict[str, Any]]:
      scripts/unpublish_long_trails.py:61:        if duration is None or float(duration) <= max_seconds:
      scripts/unpublish_long_trails.py:70:def fetch_candidate_trails(base_url: str, token: str, max_seconds: int) -> list[dict[str, Any]]:
      scripts/unpublish_long_trails.py:73:    filter_q = urllib.parse.quote(f"(duration>{max_seconds}&&public=true)")
      scripts/unpublish_long_trails.py:124:    max_seconds = int(round(args.max_hours * 3600))
checked: "Read all of `scripts/unpublish_long_trails.py` and `scripts/test_unpublish_long_trails.py`."
cost: "Passing `--max-hours 0` or negative values builds `duration>0` and unpublishes every public OSM-imported trail in production when `--apply` is passed."
fix: "Validate `if not math.isfinite(args.max_hours) or args.max_hours <= 0: parser.error('--max-hours must be positive')` and add a unit test."
effort: S
severity: high
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-28
lens: L4
title: "`enrich_trail_photos_commons.py` hardcodes `image/jpeg` for PNG/WebP, skips `_SSL_CTX`, and hardcodes `/usr/bin/curl`"
where:
  - "scripts/enrich_trail_photos_commons.py:375-398"
  - "scripts/enrich_trail_photos_commons.py:628-642"
quote: |
  # scripts/enrich_trail_photos_commons.py:375 & 387
          with urllib.request.urlopen(req, timeout=timeout) as resp:
  # ...
          cmd = ["/usr/bin/curl", "-fsSL", "--http1.1", "-A", user_agent, "--max-time", str(timeout)]
  # scripts/enrich_trail_photos_commons.py:636-638
          (
              f'Content-Disposition: form-data; name="photos+"; filename="{filename}"\r\n'
              "Content-Type: image/jpeg\r\n\r\n"
          ).encode("utf-8"),
proof:
  - cmd: "git grep -n --untracked 'image/jpeg\\|/usr/bin/curl' -- scripts"
    out: |
      scripts/enrich_trail_photos_commons.py:387:        cmd = ["/usr/bin/curl", "-fsSL", "--http1.1", "-A", user_agent, "--max-time", str(timeout)]
      scripts/enrich_trail_photos_commons.py:637:            "Content-Type: image/jpeg\r\n\r\n"
checked: "Verified `is_acceptable_commons_title` accepts `.png` and `.webp` at line 99 while `build_photo_upload_body` hardcodes `image/jpeg`, and `urlopen` omits `_SSL_CTX`."
cost: "Uploading `.png`/`.webp` photos from Commons/Openverse labels them `image/jpeg` in multipart body; `urlopen` fails on macOS/Python without system CA bundle if `curl` is not at `/usr/bin/curl`."
fix: "Use `mimetypes.guess_type(filename)[0] or 'application/octet-stream'` in `build_photo_upload_body`, pass `context=make_ssl_context()`, and use `shutil.which('curl')` in fallback."
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-29
lens: L4
title: "`.github/workflows/web.yaml` uses mutable `npm install` (`make web-install`) and lacks `concurrency` and `permissions`"
where:
  - ".github/workflows/web.yaml:14-46"
  - "Makefile:30-31"
quote: |
  # .github/workflows/web.yaml:43
        - run: make web-install
  # Makefile:30-31
  .PHONY: web-install
  web-install:
  	cd web && npm install
proof:
  - cmd: "git grep -n --untracked 'concurrency:\\|permissions:' -- .github/workflows/web.yaml .github/workflows/go.yml || echo '0 matches'"
    out: "0 matches"
checked: "Read `.github/workflows/web.yaml`, `go.yml`, `app_ci.yaml`, `scripts.yml`, and `Makefile`."
cost: "CI runs `npm install` instead of `npm ci` (non-reproducible builds, slower, can drift from `package-lock.json`); without `concurrency`, rapid PR pushes waste 45-min runner slots; without `permissions: contents: read`, the job inherits broader default token scopes."
fix: "Use `npm --prefix web ci` in `web.yaml` (or add `web-ci: cd web && npm ci` in `Makefile`), and add `concurrency` + `permissions: contents: read` to `web.yaml` and `go.yml`."
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-30
lens: L4
title: "`deploy/Dockerfile.db` and `db/Dockerfile` download `curl` & `pmtiles` without SHA256 verification and run as root"
where:
  - "deploy/Dockerfile.db:4-12"
  - "deploy/Dockerfile.db:22-35"
  - "db/Dockerfile:12-59"
  - "db/Dockerfile:84-102"
quote: |
  # deploy/Dockerfile.db:4-12 & 22
  RUN set -eux ; \
      curl --connect-timeout 10 --fail --location --max-time 300 --output /tmp/curl.tar.xz --proto '=https' --show-error --silent --tlsv1.2 \
        "https://github.com/stunnel/static-curl/releases/download/${CURL_VERSION}/curl-linux-x86_64-glibc-${CURL_VERSION}.tar.xz" ; \
      tar -xJf /tmp/curl.tar.xz -C /tmp ; \
      chmod +x /tmp/curl ; \
      curl --connect-timeout 10 --fail --location --max-time 300 --output /tmp/pmtiles.tar.gz --proto '=https' --show-error --silent --tlsv1.2 \
        "https://github.com/protomaps/go-pmtiles/releases/download/v${PMTILES_VERSION}/go-pmtiles_${PMTILES_VERSION}_Linux_x86_64.tar.gz" ; \
      tar -xzf /tmp/pmtiles.tar.gz -C /tmp pmtiles ; \
      chmod +x /tmp/pmtiles
  # ...
  FROM scratch
proof:
  - cmd: "git grep -n --untracked 'sha256\\|USER ' -- deploy/Dockerfile* db/Dockerfile web/Dockerfile || echo '0 matches'"
    out: "0 matches"
checked: "Inspected all 4 Dockerfiles (`db/Dockerfile`, `deploy/Dockerfile.db`, `web/Dockerfile`, `deploy/Dockerfile.web`)."
cost: "Unverified third-party release tarballs during image build and root UID 0 execution in `db` and `web` containers."
fix: "Pin SHA256 checksums for `static-curl` and `go-pmtiles` downloads (`sha256sum -c`) and add a non-root `USER` in `Dockerfile.db`/`Dockerfile.web` (ensuring volume ownership compatibility)."
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-31
lens: L5
title: "CI workflows miss `contracts/**`, `fixtures/gpx-corpus/**`, and `db/**` path triggers"
where:
  - ".github/workflows/app_ci.yaml:3-15"
  - ".github/workflows/go.yml:3-17"
  - ".github/workflows/web.yaml:3-13"
quote: |
  # .github/workflows/app_ci.yaml:6-9
      paths:
        - '.github/workflows/app_ci.yaml'
        - 'app/**'
        - 'fixtures/gpx-corpus/**'
  # .github/workflows/web.yaml:6-8
      paths:
        - '.github/**'
        - 'web/**'
  # .github/workflows/go.yml:6-10
      paths:
        - '.github/**'
        - 'db/**'
        - 'plugins/**'
        - 'Makefile'
proof:
  - cmd: "git grep -n --untracked 'contracts/\\|fixtures/gpx-corpus' -- .github/workflows"
    out: |
      .github/workflows/app_ci.yaml:9:      - 'fixtures/gpx-corpus/**'
      .github/workflows/app_ci.yaml:14:      - 'fixtures/gpx-corpus/**'
checked: "Verified `app/test/contract/error_envelope_contract_test.dart`, `db/routes/contract_fixtures_test.go`, and `web/src/hooks.contract_fixtures.test.ts` all read `contracts/fixtures/`, and `web/src/lib/models/gpx/gpx-corpus.test.ts` reads `fixtures/gpx-corpus/`."
cost: "PRs changing `contracts/fixtures/**` trigger zero CI workflows; PRs changing `fixtures/gpx-corpus/**` skip Web Vitest (`gpx-corpus.test.ts`); PRs changing `db/**` skip `web.yaml`'s full-stack Playwright tests even though `web.yaml` builds `db`."
fix: "Add `'contracts/**'` to `paths:` in `app_ci.yaml`, `go.yml`, and `web.yaml`; add `'fixtures/gpx-corpus/**'` and `'db/**'` to `web.yaml` `paths:`."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-32
lens: L5
title: "`.github/workflows/scripts.yml` skips runs when generated `web/`/`app/` data JSONs change and runs no Python lint/syntax check"
where:
  - ".github/workflows/scripts.yml:3-15"
  - ".github/workflows/scripts.yml:24-31"
quote: |
  # .github/workflows/scripts.yml:6-9 & 27-31
      paths:
        - '.github/workflows/scripts.yml'
        - 'scripts/**'
        - 'Makefile'
  # ...
      steps:
        - uses: actions/checkout@v7

        - name: Run Python script unit tests
          run: make scripts-test
proof:
  - cmd: "git grep -n --untracked 'salvamont_ro\\.json\\|romania_peaks_v1\\.json\\|romania_emergency_112\\.json' -- .github Makefile || echo '0 matches'"
    out: "0 matches"
checked: "Verified `scripts/test_build_salvamont_ro.py:189`, `test_extract_romania_peaks.py:75`, and `test_extract_romania_cell_towers.py:124` assert byte-identity between `web/` and `app/` copies of those 3 JSON datasets."
cost: "Modifying only `app/assets/data/salvamont_ro.json` or `web/static/data/romania_*.json` will not trigger `scripts.yml`'s byte-parity tests; also `scripts.yml` omits `actions/setup-python` and static lint/compile checks."
fix: "Add `web/src/lib/data/salvamont_ro.json`, `app/assets/data/salvamont_ro.json`, `web/static/data/romania_*.json`, and `app/assets/data/romania_*.json` to `scripts.yml` `paths:`, pin Python via `actions/setup-python@v5`, and add `python3 -m compileall -q scripts`."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-33
lens: L5
title: "`.github/workflows/go.yml` formats and vets `db/` only, skipping `plugins/` Go modules"
where:
  - ".github/workflows/go.yml:34-46"
  - "Makefile:51-56"
quote: |
  # .github/workflows/go.yml:34-46
        - run: make db-fmt
        - name: Ensure formatting
          run: |
            if [ -n "$(gofmt -l .)" ]; then
              echo "Go files are not formatted"
              exit 1
            fi
            git diff --exit-code
          working-directory: db
        - run: make db-vet
        - run: make db-test
        - run: make plugins-test
        - run: make plugins-build
proof:
  - cmd: "git grep -n --untracked 'gofmt\\|go vet' -- .github/workflows Makefile"
    out: |
      .github/workflows/go.yml:37:          if [ -n "$(gofmt -l .)" ]; then
      Makefile:9:	cd db && go vet ./...
checked: "Checked `go.yml` and `Makefile` for formatting/vet targets across `plugins/sdk`, `plugins/hammerhead`, `plugins/komoot`, `plugins/strava`."
cost: "Unformatted or `go vet`-failing code in `plugins/` passes CI unnoticed."
fix: "Add `plugins-fmt` and `plugins-vet` targets to `Makefile` (looping over `plugins/{sdk,hammerhead,komoot,strava}`) and invoke them in `.github/workflows/go.yml`."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-34
lens: L5
title: "No CI drift check for committed generated files (`*.g.dart`, `*.freezed.dart`, `app_localizations*.dart`, OpenAPI spec)"
where:
  - ".github/workflows/app_ci.yaml:42-48"
  - "Makefile:95-97"
  - "web/package.json:9-9"
quote: |
  # .github/workflows/app_ci.yaml:42-48
        - run: flutter pub get

        - name: Analyze
          run: flutter analyze --no-fatal-infos

        - name: Test
          run: flutter test
proof:
  - cmd: "git grep -n --untracked 'build_runner\\|gen-l10n\\|openapi:generate' -- .github/workflows Makefile"
    out: |
      .github/workflows/release.yaml:66:          npm --prefix web run openapi:generate
checked: "Searched all `.github/workflows/*` and `Makefile` for `build_runner`, `gen-l10n`, and `openapi:generate`."
cost: "Hand-editing `*.g.dart` / `*.freezed.dart` / `app_localizations*.dart` or changing `.arb` / `@freezed` / `@riverpod` sources without regenerating passes `app_ci.yaml` unless tests catch it; `openapi:generate` is only run during release builds, never in `web.yaml` PR CI."
fix: "Add a CI drift job/step running `flutter gen-l10n && dart run build_runner build --delete-conflicting-outputs && git diff --exit-code` in `app_ci.yaml` (or a dedicated lightweight job) and `npm --prefix web run openapi:generate` in `web.yaml`."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-35
lens: L6
title: "`app/analysis_options.yaml` enables only baseline `flutter_lints` with zero custom safety rules, and CI runs `--no-fatal-infos`"
where:
  - "app/analysis_options.yaml:1-14"
  - ".github/workflows/app_ci.yaml:44-45"
quote: |
  # app/analysis_options.yaml:1-14
  include: package:flutter_lints/flutter.yaml

  analyzer:
    exclude:
      - "**/*.g.dart"
      - "**/*.freezed.dart"
      - "lib/i18n/app_localizations*.dart"
      - "vendor/**"
      - build/**
      - android/**
      - ios/**

  plugins:
    riverpod_lint: ^3.1.3
proof:
  - cmd: "git grep -n --untracked 'unawaited_futures\\|discarded_futures\\|cancel_subscriptions\\|close_sinks' -- app/analysis_options.yaml || echo '0 matches'"
    out: "0 matches"
checked: "Read `app/analysis_options.yaml` and `.github/workflows/app_ci.yaml`."
cost: "Dropped async futures (`unawaited_futures`, `discarded_futures`), leaked `StreamSubscription`s (`cancel_subscriptions`), and unclosed `StreamController`s (`close_sinks`) are not flagged by `flutter analyze`, and `--no-fatal-infos` ignores all info diagnostics in CI."
fix: "Add `linter: rules:` in `app/analysis_options.yaml` (`unawaited_futures`, `cancel_subscriptions`, `close_sinks`, `avoid_print` in `lib/`) starting with existing debt cleaned incrementally, and remove `--no-fatal-infos` once clean."
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: OPS-36
lens: L6
title: "Missing cross-language golden vectors in `fixtures/` for 6 shared Dart/TS algorithms, plus stale paths in `fixtures/gpx-corpus/README.md`"
where:
  - "fixtures/gpx-corpus/README.md:44-45"
  - "fixtures/gpx-corpus/README.md:195-196"
quote: |
  # fixtures/gpx-corpus/README.md:44-45 & 195-196
  └── 12-dense-switchback/
      └── ... (same three files)
  # ...
  5. Run both suites: `cd web && npx vitest run src/lib/models/gpx/gpx-corpus.test.ts` and (once
     34-04 lands) `cd app && flutter test test/util/gpx_corpus_test.dart`.
proof:
  - cmd: "ls -d fixtures/gpx-corpus/*/ app/test/util/gpx/corpus_test.dart"
    out: |
      app/test/util/gpx/corpus_test.dart
      fixtures/gpx-corpus/01-two-point-segment/
      ...
      fixtures/gpx-corpus/16-out-of-range-coordinates/
  - cmd: "git grep -n --untracked 'fixtures/' -- app web db || echo '0 matches'"
    out: |
      app/test/contract/error_envelope_contract_test.dart:11:  final fromApp = Directory('../contracts/fixtures');
      app/test/contract/error_envelope_contract_test.dart:13:  final fromRoot = Directory('contracts/fixtures');
      app/test/contract/error_envelope_contract_test.dart:16:    'contracts/fixtures directory not found from ${Directory.current.path}',
      app/test/util/gpx/corpus_test.dart:17:final Directory _corpusRoot = Directory('../fixtures/gpx-corpus');
      web/src/lib/models/gpx/gpx-corpus.test.ts:10:const corpusRoot = path.resolve(process.cwd(), "..", "fixtures", "gpx-corpus");
checked: "Verified `fixtures/` contains only `gpx-corpus` (16 dirs), while `off_trail_router`, `eta_calculator`, `peak_finder_engine`, `gsm_viewshed`, `salvamont_resolver`, and `polyline` exist in both Dart and TS without shared golden fixtures."
cost: "Algorithmic drift between Dart and TS ports of off-trail routing, Tobler ETA, peak projection, GSM viewshed, Salvamont resolution, and polyline encoding goes undetected by unit tests; `README.md` also points contributors to non-existent `test/util/gpx_corpus_test.dart`."
fix: "Update `fixtures/gpx-corpus/README.md` (`16` fixtures and `app/test/util/gpx/corpus_test.dart`), and add shared JSON golden vectors under `fixtures/` (e.g. `fixtures/eta-tobler/`, `fixtures/off-trail-router/`, `fixtures/peak-finder/`, `fixtures/emergency-viewshed/`) consumed by both Vitest and `flutter test`."
effort: M
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-37
lens: L6
title: "`contracts/fixtures/` covers only error envelopes (with Go/Web schema drift) and lacks live SSE, SOS, and header contracts"
where:
  - "contracts/fixtures/go_consent_required.json:1-11"
  - "contracts/fixtures/web_consent_required.json:1-17"
  - "contracts/fixtures/web_backend_unavailable.json:1-4"
quote: |
  # contracts/fixtures/go_consent_required.json:1-11
  {
    "code": "consent_required",
    "details": { "missing": ["privacy", "terms"] },
    "error": "consent_required",
    "message": "Required legal consents missing"
  }
  # contracts/fixtures/web_consent_required.json:1-17
  {
    "error": "consent_required",
    "code": "consent_required",
    "message": "Required legal consents missing",
    "details": { "missing": ["privacy", "terms"] },
    "detail": { "missing": ["privacy", "terms"] }
  }
proof:
  - cmd: "ls contracts/fixtures/"
    out: |
      go_already_exists.json
      go_bad_request.json
      go_conflict.json
      go_consent_required.json
      go_id_taken.json
      go_rate_limited.json
      go_session_revoked.json
      web_backend_unavailable.json
      web_bad_request.json
      web_consent_required.json
      web_method_not_allowed.json
      web_not_found.json
      web_session_revoked.json
checked: "Read all 13 JSON fixtures in `contracts/fixtures/` plus their Go, Web, and Dart contract tests."
cost: "Only HTTP error envelopes have cross-language contract fixtures; live SSE frames (`/api/v1/live/stream`), SOS alert JSON, `X-Min-App-Version` compatibility headers, and `X-Device-Token` auth errors have no shared contract fixtures, and `web_*` fixtures still carry legacy `detail` / omit `error` vs `go_*`."
fix: "Add golden contract fixtures under `contracts/fixtures/` for live SSE events (`sos`, `presence`, `report`, `group`), SOS create/relay responses, and `X-Min-App-Version` headers tested by Go, Web, and Flutter."
effort: M
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: OPS-38
lens: L6
title: "`scripts/dem_elevation.py` uses a simpler hysteresis accumulator than the GPX-corpus `finalElevationGain` state machine"
where:
  - "scripts/dem_elevation.py:230-256"
  - "fixtures/gpx-corpus/README.md:111-116"
quote: |
  # scripts/dem_elevation.py:230-248
      # Hysteresis accumulation per segment matching Wanderer's 5m noise filter.
      gain = 0.0
      loss = 0.0
      for seg in enriched_segments:
          anchor: float | None = None
          for _, _, ele in seg:
              if ele is None:
                  continue
              if anchor is None:
                  anchor = ele
                  continue
              diff = ele - anchor
              if diff >= threshold_z_m:
                  gain += diff
                  anchor = ele
              elif diff <= -threshold_z_m:
                  loss += -diff
                  anchor = ele
proof:
  - cmd: "git grep -n --untracked 'enrich_segments_with_elevation' -- scripts"
    out: |
      scripts/dem_elevation.py:187:def enrich_segments_with_elevation(
      scripts/extract_romania_osm_trails.py:32:from dem_elevation import DemTileCache, enrich_segments_with_elevation
      scripts/extract_romania_osm_trails.py:710:    segments, ele_metrics = enrich_segments_with_elevation(segments_2d, dem)
checked: "Compared `dem_elevation.py:230-256` against `fixtures/gpx-corpus/README.md:111-116` and `148-151`."
cost: "OSM trails imported by `extract_romania_osm_trails.py` store `elevation_gain`/`elevation_loss` computed with immediate `diff >= 5m` hysteresis on 5-tap smoothed DEM heights instead of the GPX-corpus `finalElevationGain` defer-then-publish state machine used in Web and Flutter."
fix: "Optionally add a Python corpus test against `fixtures/gpx-corpus/` or align `dem_elevation.py` with the documented `finalElevationGain` algorithm."
effort: M
severity: low
confidence: verified
uncommitted: "no"
```
