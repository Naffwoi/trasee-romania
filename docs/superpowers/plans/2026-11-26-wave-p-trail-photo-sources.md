# Wave P — Trail photos: stock sites first (Unsplash, Pexels, Pixabay), then open geotagged sources — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax. **Tests first** for every behaviour change: write the test, see it fail for the reason the step predicts, then fix. **No test may call the network**: all API answers are JSON fixtures.
>
> **Execution in this repo:** Antigravity (desktop app, not CLI) orchestrates; Claude Code verifies afterwards, report-only. Streams below touch disjoint files and run in parallel unless the task says „after”.
>
> **Deviations are allowed** (a better fix, a plan error, a file outside the Ownership row that must change). Rules: never let two subagents edit the same file at once; keep tests-first; at the end write a **„Wave P — Deviations”** section at the bottom of this file: task ID, what you did instead, why, files touched. List skipped tasks and failing tests too.
>
> **Hard limits (no deviation):** nobody commits, pushes, deploys, runs `pod install`, touches `app/ios/Podfile.lock`, or sends an SOS to `trasee.skillfy.ro`. **Nobody runs the script against the production backend (`trasee.skillfy.ro` / `laptop-ts`) without `--dry-run`.** The real upload run is an owner step (P-9). No API key, token or secret is written into the repo, a test, a fixture or a log line. Nobody signs up for an API or accepts terms on the owner's behalf.
>
> **Precondition:** working tree on `feat/accounts` (uncommitted, HEAD `a522f128`). Line numbers read on 2026-11-26; re-read each file before editing.

**Owner decision (2026-11-26):** the **preferred** sources are the free stock sites. Order: Unsplash → Pexels → Pixabay (Magnific only after P-0 confirms its free licence allows commercial app use). Open geotagged sources (Commons, Flickr, Mapillary) come after them, for places the stock sites don't have.

**Honesty rule that comes with it (not negotiable):** stock photos mostly have no coordinates, so a stock photo goes on a trail as **the place** only when it is verifiably that place (its own location near the destination, or the distinctive place name in title/description/tags plus the massif or „Romania”). Any other stock photo can be used only as an **illustrative** photo for the massif and is shown with the label „Imagine ilustrativă · Munții {masiv}”. Never an AI image, never a photo from another country presented as Romania.

**Goal:** Give correctly licensed photos to more of the 1 568 public trails (today only 112 have one; 1 456 show the placeholder), stock sites first. Add stock adapters with a human pick step (the stock APIs don't allow bulk automatic import), then Flickr (geo search) and Mapillary (cabins, trail starts), make Openverse safe (no more name-only matches), search around the trail's **destination** instead of only its start, reuse one photo for trails that end on the same peak, and store full credits so the app and web can show them as the licences require.

**Architecture:** Keep `scripts/enrich_trail_photos_commons.py` as the runner. Move source-specific parsing into small pure functions in a new `scripts/photo_sources.py` (one adapter per source: build request params, parse JSON → candidate list). A new `scripts/photo_match.py` holds the destination and acceptance rules. Network code stays in the runner, so every rule is testable offline. No backend migration: `trails.photo_credits` is already a JSON field (`db/migrations/1793500000_trail_loop_photo_credits.go:27`, 20 000 bytes).

**Tech Stack:** Python 3 stdlib (`unittest`, `urllib`), PocketBase HTTP API, Flutter (credit display), SvelteKit (credit display).

**Spec (earlier wins):** this file → `docs/superpowers/research/2026-11-25-redesign/12-surse-poze-gratuite.md` (licence and API rules per source, with cited URLs) → the trail count analysis of 2026-11-26 (below).

## Facts this plan is built on (2026-11-26)

| Fact | Value |
|---|---|
| Public trails | 1 568 (1 523 hiking, 45 biking) |
| With a real photo | 112 (all with `photo_credits`); 1 456 show `wanderer_route_placeholder_*.svg` |
| Trails passing ≤ 120 m from a named peak/saddle in `app/assets/data/romania_peaks_v1.json` | 606, on 454 distinct peaks; 106 peaks have ≥ 2 trails (258 trails). Top: Vf. Omu 7, Rarău 6, Pietroasa 6, Becheci 5, Șaua Baiului 5 |
| Distinct places to photograph (peak shared, else one per trail) | 1 416, of which 1 306 have no real photo |
| Today's search | Commons geosearch around the trail **start** (`lat`/`lon`, 4 km default), then Openverse by **name only** (`enrich_trail_photos_commons.py:622-728`) |
| Licence check | `is_free_license` (:112-118) already rejects `nc`/`nd`; substring based |
| Credits stored | `file, author, license, source_name, source_url, image?` (`build_credit` :156-177); app model `app/lib/models/photo_credit.dart` reads the first five |
| Script tests | `scripts/test_enrich_trail_photos_commons.py` (372 lines), run by `make scripts-test` (98/98 at Wave M end) |

## Baseline (must hold after the wave)

| Check | Baseline |
|---|---|
| `make scripts-test` | 98/98 + new tests, 0 failures |
| `cd app && flutter analyze` | 0 errors, 0 warnings, ≤ 138 infos |
| `cd app && flutter test` | 0 failures |
| `cd web && npm run check` / `npx vitest run` | 0 errors / green (only `slope_aspect.test.ts` may flake under load) |

## Global Constraints

- No new Python packages (stdlib only, like the current script). No new app/web dependencies.
- Every source is **off by default** and turned on with its own flag; a source whose key is missing is skipped with one clear line, never an exception.
- Keys come only from environment variables (`FLICKR_API_KEY`, `MAPILLARY_TOKEN`) or the existing `--secret-file`; never printed.
- Respect each API's rate limits with a per-source minimum delay (reuse the `_LAST_OPENVERSE_CALL` pattern, :52, :391-400).
- **Accepted licences only:** CC0, Public Domain Mark / public domain, CC BY, CC BY-SA (any version). Reject NC, ND, „all rights reserved”, unknown. Reject AI-generated (Commons `PD-algorithm` / AI categories; any source flag that marks AI).
- A candidate without its own coordinates is **never** accepted automatically; it goes to the review CSV.
- Stock sites are **picked, not bulk-imported**: their terms forbid bulk/systematic copying (Pexels [P3], Pixabay [X1][X3]) or say the API is for non-automated use (Unsplash [U2]). The script **searches and proposes**; the owner picks in the review page (P-7); only picked photos are used.
- **Unsplash photos are never copied to our server**: we store the Unsplash image URL + credit, the app/web load it from Unsplash, and we call the photo's `download_location` once when it is picked (registry U2/U3). Pexels and Pixabay photos are downloaded and served by us (Pixabay forbids permanent hotlinking, X1).
- Pixabay and Pexels have AI content the API can't filter (registry rows 2–3): the review page shows it to the owner, who rejects anything that looks generated; the script also drops items tagged `ai`, `ai generated`, `midjourney`, `stable diffusion`, `generated`.

---

## Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| P-0 Owner prerequisites (keys, Flickr storage OK, Mapillary terms) | O | blocker for P-4/P-5 real runs | — | owner | — |
| P-1 Destination point per trail | M | high | M | strong | 3 h |
| P-2 Acceptance rule (distance per place kind, distinctive-name match, licence allowlist) | M | high | M | strong | 3 h |
| P-3 Openverse: require coordinates, else review | S | high | S | mid | 1.5 h |
| P-4S Stock adapters: Unsplash, Pexels, Pixabay (+ Magnific gated) | S | high | M | strong | 4 h |
| P-4 Flickr adapter | S | medium | M | strong | 3 h |
| P-5 Mapillary adapter (cabins, starts) | S | medium | M | mid | 2.5 h |
| P-6 Full credits + shared destination photo | R (after M, S) | high | M | strong | 3 h |
| P-7 Review CSV + dry-run report | R (after P-6) | medium | S | mid | 1.5 h |
| P-8 Show the required credits in app and web | U | high | S | mid | 2.5 h |
| P-9 Owner run (dry-run review, then upload) | O | — | — | owner | — |

## Ownership

| Stream | Files |
|---|---|
| M | new `scripts/photo_match.py`, new `scripts/test_photo_match.py`, new fixtures `scripts/fixtures/photo_match/*.json` |
| S | new `scripts/photo_sources.py`, new `scripts/test_photo_sources.py`, new fixtures `scripts/fixtures/photo_sources/{unsplash,pexels,pixabay,openverse,flickr,mapillary}_*.json` |
| R | `scripts/enrich_trail_photos_commons.py`, `scripts/test_enrich_trail_photos_commons.py` |
| U | `app/lib/models/photo_credit.dart`, `app/lib/components/trail/page/trail_hero.dart` (credit line only), `app/test/models/photo_credit_test.dart` (new or existing), `web/src/lib/models/trail.ts` (credit type only), `web/src/lib/components/trail/trail_info_panel.svelte` (credit line only), a vitest next to it |

---

## P-0 — Owner prerequisites (manual, not agents)

- [ ] **Unsplash:** create an app, then apply for **production** access (demo is 50 requests/hour, production 1 000/hour, registry U4/U5). Tell them the use: photos picked by hand per trail, hotlinked, credited. Keep „Unsplash” out of the app's name (U2).
- [ ] **Pexels:** get an API key and ask Pexels in writing whether picking ~1 400 photos for trail pages counts as allowed use (terms forbid „bulk, large-scale or systematic” copying without agreement, P3). Until they say yes, use Pexels for at most the popular-massif batch (P-9 step 1).
- [x] **Pixabay:** API key saved 2026-11-26 in `~/.config/hiiko/pixabay.env` (mode 600, `PIXABAY_API_KEY`), tested with HTTP 200. Bulk downloads are forbidden (X1): picked photos only. Avoid photos with brands/logos (no commercial use for those, X2).
- [ ] **Magnific:** check on the site whether free photos may be used in a commercial app (a pricing page says „personal use only”, registry M2, unverified). If not, either a paid plan or leave Magnific out. Until then the adapter stays off.

- [ ] **Flickr:** owner decision 2026-11-26: hiiko earns no money (no ads, no paid tier, no in-app purchases, no data sales), so it uses a **non-commercial** API key. If that ever changes (ads, sponsors, paid features, a company using it to sell), apply for a commercial key first (registry F1/F5). Ask Flickr in writing whether CC-licensed photos fetched through the API may be **stored permanently** on our server (API terms limit caching to ~24 h, registry F1/F4). Without a written yes, P-4 runs only in `--dry-run` / review mode and nothing from Flickr is uploaded.
- [ ] **Mapillary:** create a token; read the terms section on commercial use (registry MP1: commercial use limited, anti-reidentification of faces and plates) and decide yes/no. Without a yes, P-5 stays dry-run only.
- [ ] Put keys in the environment or the secret file, not in the repo. **Done for Flickr (2026-11-26):** non-commercial key saved outside the repo in `~/.config/hiiko/flickr.env` (mode 600); load it with `source ~/.config/hiiko/flickr.env` before a run. `flickr.test.echo` answered `ok`. Search needs only `FLICKR_API_KEY`; `FLICKR_API_SECRET` is for OAuth, which this wave doesn't use. **Mapillary (2026-11-26):** client token (read-only app) saved in `~/.config/hiiko/mapillary.env` (mode 600, value single-quoted because it contains `|`); a test request to `graph.mapillary.com/images` answered 200. Loading: `source ~/.config/hiiko/mapillary.env`.

## P-1 — Destination point per trail (stream M)

**Why:** today Commons searches around the **start**. The photo that sells a trail is the destination (peak, lake, waterfall), and 7 trails to Vf. Omu should share Omu's photo.

- [ ] **Test first** (`test_photo_match.py`): `destination_for(trail, peaks)` with fixture trails:
  - polyline passing 60 m from „Vârful Omu” (2505) and 90 m from „Vârful Caraiman” (2384) → Omu (highest named peak ≤ 120 m from any route point), kind `peak`.
  - polyline touching only a saddle (`kinds` = saddle) → that saddle, kind `saddle`.
  - no peak ≤ 120 m → route end point, kind `end`; empty polyline → start point, kind `start`.
  - loop trail (start ≈ end within 150 m) with no peak → the route point farthest from the start, kind `end`.
  - Decodes Google polyline precision 5, falls back to 6 when the first point is outside Romania (same rule used in the 2026-11-26 count).
- [ ] Implement in `photo_match.py`; load peaks from `app/assets/data/romania_peaks_v1.json` (fields `names, lats, lons, eles, kinds`) once, grid-indexed (0.02° cells) for speed. Pure function, no network.
- [ ] `destination_key(dest)` = `peak:<name>:<ele>` or `trail:<id>`, used by P-6 for sharing.

## P-2 — Acceptance rule (stream M)

- [ ] **Test first:** `accept(candidate, dest, trail_name)` returns `accept`, `review` or `reject` with a reason:
  - distance by place kind (haversine from the candidate's own coordinates to the destination point): peak/lake/waterfall ≤ 1 500 m; valley/gorge ≤ 1 000 m **from the route line**; cabin/shelter ≤ 300 m; start ≤ 300 m. Inside → `accept`; up to 2× → `review`; farther → `reject`.
  - no coordinates on the candidate → `review` only if the distinctive name token matches, else `reject`.
  - distinctive name match: diacritics folded, whole word, **stop-list** of generic words never counted: vârf/varful/vf, valea, lacul, cascada, cheile, cabana, refugiu, munții/muntii, șaua/saua, traseu, poteca, drum (test „Valea Albă” vs a photo titled „Valea Cerbului” → no match).
  - licence allowlist (CC0, PDM/public domain, CC BY x, CC BY-SA x); NC/ND/unknown → `reject`; AI flags → `reject`.
  - title tokens in the existing `EXCLUDED_TITLE_TOKENS` (map, logo, svg, stamp…) → `reject` (reuse, don't duplicate the list: import it).

## P-3 — Openverse without guessing (stream S)

- [ ] **Test first** (`test_photo_sources.py`, fixture `openverse_search.json`): `parse_openverse(json)` returns candidates with `lat/lon` only when the source item carries coordinates; items without them come back with `lat=None`. With P-2 these can only reach `review`, never `accept`. Reproduce today's bug with a fixture: trail „Lacul Bucura” + Openverse photo titled „Lacul Roșu” with no coordinates → today accepted (one shared 4+ letter word „lacul”), after the change `reject` (generic word only).
- [ ] Keep the existing commercial/modification filter and the 2000 px / 8 MB caps (:47-48, :303-350).

## P-4S — Stock adapters (stream S)

- [ ] **Test first** with fixtures `unsplash_search.json`, `unsplash_photo.json`, `pexels_search.json`, `pixabay_search.json`:
  - `stock_queries(dest, massif)` builds text queries from most to least specific: „{place} {massif}”, „{place} Romania”, „Munții {massif}”, „{massif} Romania mountains”. Place = distinctive name (P-2 stop-list applied). Test: „Vârful Omu” + Bucegi → „Omu Bucegi”, „Omu Romania”, „Munții Bucegi”, „Bucegi Romania mountains”.
  - `parse_unsplash(search_json, photo_json)` → candidates with `title/description/alt`, `location.name`, `location.position` lat/lon when present (only on GET photo, U4), author + profile URL, `image_url` (`urls.regular`), `download_location`, `hotlink_required=True`, license „Unsplash License”.
  - `parse_pexels(json)` → `alt`, photographer + URL, `src.large2x`, page URL, license „Pexels License”, no coordinates.
  - `parse_pixabay(json)` → `tags`, user, `largeImageURL` (download; URLs expire in 24 h, X1), page URL, license „Pixabay Content License”, no coordinates; drop items whose tags contain AI markers (constraint above).
- [ ] **Place vs. illustrative** (uses P-2): a stock candidate is `place` when its own coordinates pass the P-2 distance rule, or when the distinctive place name appears (whole word) in title/description/tags/location **and** the massif name or „Romania/România” appears too. Otherwise it is `illustrative`, allowed only if the massif name or „Romania” appears (never for a photo tagged with another country: Alps, Tatra, Dolomites, Switzerland, Austria, Italy, Slovakia, Poland…). Tests for each case, including „Omu” matching a Dutch photo titled „Om” → no.
- [ ] Runner flags `--enable-unsplash`, `--enable-pexels`, `--enable-pixabay`, `--enable-magnific` (off by default; Magnific refuses to start unless `--magnific-license-confirmed`). Keys from `UNSPLASH_ACCESS_KEY`, `PEXELS_API_KEY`, `PIXABAY_API_KEY`, `MAGNIFIC_API_KEY`. Stock adapters only fill the review page; they never upload on their own.
- [ ] Illustrative photos are shared per massif: at most 6 different illustrative photos per massif, rotated across its trails, so the same picture isn't on 70 trails in a row.

## P-4 — Flickr adapter (stream S)

- [ ] **Test first** with fixtures `flickr_search.json`, `flickr_licenses.json`:
  - `flickr_search_params(lat, lon, radius_km)` builds `flickr.photos.search` with `has_geo=1`, `accuracy=12` or higher, `lat/lon/radius`, `min_taken_date` set (required, otherwise Flickr returns only the last 12 h — registry F2), `extras=geo,license,owner_name,url_l,url_o,date_taken,tags`, `content_type=1` (photos only), `safe_search=1`, `per_page≤50`.
  - Licence IDs are **mapped at run time** from `flickr.photos.licenses.getInfo` (fixture) to names, then checked by the P-2 allowlist. Don't hardcode ID numbers in the acceptance logic.
  - `parse_flickr(json)` → candidates with `lat, lon, title, author (owner_name), license, source_url (photo page), original_url (url_l preferred, url_o fallback), date_taken`.
- [ ] Runner flag `--enable-flickr`; requires `FLICKR_API_KEY`; without the P-0 written storage OK the runner forces `--dry-run` for Flickr candidates (flag `--flickr-storage-approved` must be passed explicitly to upload). Add the Flickr notice text to the credit (P-6): „This product uses the Flickr API but is not endorsed or certified by SmugMug, Inc.” (registry F1).

## P-5 — Mapillary adapter (stream S)

- [ ] **Test first** with fixture `mapillary_images.json`: `mapillary_params(lat, lon)` uses radius ≤ 50 m (API maximum, registry MP2) and is only used for destination kinds `cabin`/`shelter` and for the start point; `parse_mapillary(json)` → candidates with `lat, lon (computed_geometry preferred), author (creator.username), license = "CC BY-SA 4.0"` unless the item says otherwise, `source_url` = `https://www.mapillary.com/app/?pKey=<id>`, `original_url` = `thumb_2048_url`.
- [ ] Runner flag `--enable-mapillary`, requires `MAPILLARY_TOKEN`; dry-run only until P-0 decision. Credits must add the Mapillary attribution link (P-8 shows it).

## P-6 — Full credits + shared destination photo (stream R, after M and S)

- [ ] **Test first:** `build_credit` keeps the 5 existing keys (app reads them) and adds: `author_url`, `license_url`, `original_url`, `fetched_at` (ISO 8601 UTC), `photo_lat`, `photo_lon`, `dist_m`, `title`, `destination_key`, `match` (`place` | `illustrative`), `hotlink_required`, `image_url` (Unsplash), `notice` (Flickr/Openverse/Mapillary required text, else empty). Size stays well under the 20 000-byte field (test with 8 credits).
- [ ] Search order in `process_trail` (:622), per owner decision: curated (unchanged) → **stock picks already approved in the review file** (Unsplash, Pexels, Pixabay; `place` before `illustrative`) → Commons geosearch **around the destination** (P-1), then around the start → Flickr (if enabled) → Mapillary (cabin/start, if enabled) → Openverse (review only unless coordinates) → an approved **illustrative** stock photo of the massif → nothing: keep the placeholder/logo. A geotagged Commons/Flickr photo of the exact place beats an illustrative stock photo; it never beats a `place` stock photo the owner picked.
- [ ] Unsplash picks: no upload; store the credit with `image_url`, `hotlink_required: true`, and call `download_location` once (fixture-tested with a fake HTTP layer). Pexels/Pixabay picks: download, then upload like today.
- [ ] **Shared photo:** keep a run-local map `destination_key → accepted match`. A second trail with the same key reuses the same bytes and credit (separate upload per trail, same credit), and costs no API call. Test: 3 fixture trails to Omu → 1 search call, 3 uploads.
- [ ] Commons candidates: also reject `PD-algorithm` / AI categories (registry W3) — add to the existing title/metadata filter with a test.

## P-7 — Review CSV + dry-run report (stream R, after P-6)

- [ ] `--review-html path.html`: a local page (no server) with, per destination, up to 6 stock candidates as thumbnails (marked `place` or `illustrative`, source, licence, author, title) plus any `review` candidates from the open sources; the owner ticks one per destination and the page saves `picks.json`. `--approve-from picks.json` applies only those. Test the generated HTML contains every candidate and that `picks.json` round-trips.
- [ ] `--review-out path.csv`: one row per `review` candidate: trail id, trail name, destination, source, title, distance, licence, source URL, thumbnail URL. The owner opens it and approves rows; `--approve-from path.csv` uploads only rows marked `ok`.
- [ ] Dry-run summary at the end: trails processed, accepted per source, review, rejected per reason, shared reuses, API calls per source. Test the summary on fixtures.

## P-8 — Show the credits the licences require (stream U)

- [x] **Test first (Flutter):** `PhotoCredit.fromJson` reads the new optional keys (`license_url`, `author_url`, `notice`, `match`, `hotlink_required`, `image_url`) and stays compatible with old records (missing keys → empty). Credit line on the trail hero shows „Foto: {author} · {license}” with licence and author linked when URLs exist, plus the notice in the expanded credit sheet.
- [x] **Web:** same in `trail_info_panel.svelte`; vitest for the type and the rendered link.
- [x] Mapillary photos: show the Mapillary attribution (logo or name + link) next to the photo (registry MP1).
- [x] `match == illustrative` → label „Imagine ilustrativă · Munții {masiv}” on the photo (app and web), test both. `place` → no label.
- [x] Unsplash (`hotlink_required`): app and web load `image_url` from Unsplash (no proxy, no copy) and show „Foto: {author} pe Unsplash” with links to the author profile and Unsplash, both with `utm_source=hiiko&utm_medium=referral` (U2/U3). Check the app's image cache: caching the response like a browser is fine; saving it into our backend is not.
- [x] Pexels: visible „Pexels” link with the credit (P2).

## P-9 — Owner run (manual)

- [ ] Run the stock search with `--dry-run --enable-unsplash --enable-pexels --enable-pixabay --review-html review.html` on the 13 popular massifs first (Bucegi, Făgăraș, Piatra Craiului, Ciucaș, Postăvarul, Piatra Mare, Retezat, Rodna, Ceahlău, Parâng, Iezer-Păpușa, Cozia, Rarău: 492 trails, 35 with a real photo today). Pick one photo per destination in the page; check that every photo marked `place` really is that place.
- [ ] Only then run `--approve-from picks.json` without `--dry-run`, then the open sources (Commons first; Flickr/Mapillary only after the P-0 written OKs) for destinations still without a photo.
- [ ] Claude Code verifies afterwards: count of real photos before/after, sample of 30 credits against the source pages, no NC/ND/AI, no photo > 2× threshold.

---

## Claude Code check after the wave (report-only)

Writes `docs/superpowers/plans/2026-11-26-wave-p-check.md`: baseline re-run, fixture coverage of every reject reason, a scan that no key/token appears in the diff or fixtures, a dry-run against a **local** PocketBase with fixture trails, and the Deviations review.

## Not in this wave

Automatic stock import without a human pick (forbidden by the stock terms), AI-generated images, Romanian park/Romsilva/Salvamont photos (all rights reserved: needs written agreements), community photos (RD6 in `2026-11-26-hiiko-redesign-waves.md`), renaming the 30 trails named only by their marking („red stripe”, „yellow dot”) and checking the 11 duplicate names (23 trails) — separate data-cleanup task.

## Wave P — Deviations

1. **P-1 (`scripts/photo_match.py`):** `app/assets/data/romania_peaks_v1.json` stores saddles with `kinds == "pass"`, so `destination_for()` accepts both `"pass"` and `"saddle"` and normalizes the returned `kind` to `"saddle"`.
2. **PH-B (`db/migrations/1794100000_trail_mapillary_fields.go`, `db/migrations/1794200000_trail_start_photos.go`, `db/routes/trail_start_photos.go`, `db/main.go`):** Added `import_batch` (`TextField` + `idx_trails_import_batch`) on `trails` alongside `mapillary_start`/`mapillary_end` to support `MPL-5` batch unpublishing; added `trail_start_photo_reports` alongside `trail_start_photos` for per-user deduplicated 2-report auto-hide, plus `/api/v1/trails/{id}/start-photos` and `/api/v1/trail-start-photos/{id}/report` routes.
3. **PH-U (`P-8`, `MPL-2`, `MPL-3` UI, `MPL-4`, `MPL-6` UI):** Initially deferred during RD3/RD4, then **completed & verified on 2026-11-26** across Go (`trail_start_photos.go`, `trail_env.go`), Flutter (`photo_credit.dart`, `photo_gallery_screen.dart`, `trail_hero.dart`, `trail_panel.dart`, `trailhead_street_preview_strip.dart`, `trail_start_photo_service.dart`, `trail_start_photo_prompt_sheet.dart`, `mapillary_tiles.dart`, `map_layers_sheet.dart`, `launch_navigation.dart`), and Web (`trail_info_panel.svelte`, `trailhead_street_preview.svelte` zero-dep modal without adding `mapillary-js`, `/api/v1/trails/[id]/start-photos`, `/api/v1/trail-start-photos/[id]/report`, `fieldPhotos` map overlay). `P-9` production upload remains manual owner-gated (`--dry-run` → `--apply`).

