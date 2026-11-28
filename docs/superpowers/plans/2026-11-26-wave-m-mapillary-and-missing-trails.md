# Wave M: Mapillary street-level photos and trails we are missing

Owner request (2026-11-26): "where Mapillary imagery exists, show it; and if Mapillary has trails we don't have, add them."

Implementer: Antigravity. Claude plans, verifies and audits.

## What we measured (2026-11-26, read-only API calls)

Coverage along our trails. We sampled 120 trails at 10 points each and looked for any image within about 50 m.

| | 80 random trails | 40 trails in Bucegi, Făgăraș, Piatra Craiului, Postăvarul, Piatra Mare, Ciucaș, Retezat |
|---|---|---|
| At least one image anywhere | 28 | 9 |
| Image at the start or end | 21 | 7 |
| Mid-route points with an image | 4% | 5% |
| Trails covered along most of their length | 0 | 0 |

Images sit on roads and car parks. Footpaths are almost empty. A Street View walk along the trail is therefore not possible; a photo of the trailhead is possible for about a third of the trails.

Walking-pace sequences away from our trails. We scanned Bucegi, Piatra Craiului and Postăvarul + Piatra Mare: 30,695 images in 430 sequences. We kept sequences with ≥15 images, >800 m long, 0.3–2.5 m/s, and more than 60% of points farther than 150 m from any of our trails. Two were left: one 9.6 km in north Bucegi and one 1.2 km near Postăvarul. Mapillary is a weak source of new trails. It can flag candidates for review, but it cannot supply trails by itself.

Our trails come from OSM route relations (`scripts/extract_romania_osm_trails.py`). That extractor skips routes that are under 400 m, unnamed, outside Romania, broken, or longer than 12 h (rule DE-3). Those skipped OSM routes are the larger, better-documented pool of "trails we don't have".

## Rules for every task

- No production writes without `--dry-run` first and the owner's yes on the dry-run report.
- Tokens never go into the repo, tests, fixtures or logs. Scripts read `MAPILLARY_TOKEN` from the environment (`~/.config/hiiko/mapillary.env` on the owner's laptop). The app and site get the client token from build-time config (`--dart-define=MAPILLARY_TOKEN=…`, `PUBLIC_MAPILLARY_TOKEN` in `web/.env`, ignored by git). A Mapillary client token is meant to ship in clients, but it still stays out of git.
- Python on this Mac: pass `cafile=/etc/ssl/cert.pem` to `ssl.create_default_context`, or every request fails with CERTIFICATE_VERIFY_FAILED.
- Mapillary images are CC BY-SA 4.0. Show "© Mapillary" and the contributor wherever an image appears. Store image ids, never image files. Thumbnail URLs from the API expire, so fetch them when shown.
- Do not run `pod install` and do not touch `app/ios/Podfile.lock`. M-3 uses `url_launcher`, which the app already has.
- Plain Romanian labels and the hiiko palette. hiiko is always lowercase.

## M-0 Owner decisions (before M-1 runs against production)

1. Accept the Mapillary terms for showing images in hiiko (attribution, no reidentification of people or plates).
2. Decided 2026-11-26: candidate trails from M-5 are **published directly**, with no per-trail review. The owner still sees the dry-run report once before `--apply`, under the global rule.

## M-1 Trailhead image lookup (script)

New `scripts/mapillary_trailhead_images.py` with `--dry-run` (default) and `--apply`.

- For each published trail, query `graph.mapillary.com/images` with `fields=id,geometry,captured_at,is_pano,compass_angle,quality_score,creator` and a bbox of ±0.0005° around the start point, then the end point.
- Pick one image per end: within 50 m, newest within the last 6 years, panoramas first, then the highest `quality_score`.
- Write `trails.mapillary_start` and `trails.mapillary_end` (JSON: `image_id`, `lat`, `lon`, `captured_at`, `is_pano`, `creator_username`). Add the PocketBase migration under `db/migrations/`.
- Concurrency 6, retry 3 times with backoff, stop on 429. The dry-run writes a TSV report with how many trails got an image.
- Tests: picker ordering, the 50 m cut-off, and the bbox string order `minLon,minLat,maxLon,maxLat`, with no network.

## M-2 Site: "Vezi locul de plecare"

On `web/src/routes/trail/view/[handle]/[id]/+page.svelte` and the map trail panel `web/src/routes/map/trail/[handle]/[id]/+page.svelte`:

- When `mapillary_start` is set, show a button "Vezi locul de plecare" below the map.
- It opens a sheet with the MapillaryJS viewer (`mapillary-js`, pinned exact version, MIT), started at `image_id`. The viewer shows its own attribution. Add a line under it: "Poză de pe Mapillary · {creator} · {lună an}".
- The arrows let people step to nearby images. That is how they find the car park and the start of the path.
- If the token is missing or the viewer fails, hide the button.

## M-3 App: trailhead photo on the trail page

In `app/lib/routes/trail_detail_screen.dart`:

- When `mapillary_start` is set, show a small card "Locul de plecare" with a thumbnail. Fetch `thumb_1024_url` at display time through the Graph API, with a 24 h memory cache only.
- Tapping it opens `https://www.mapillary.com/app/?pKey={image_id}` with `url_launcher`, so we add no WebView dependency.
- Credit line under the thumbnail, as in M-2. ARB keys go in `app_ro.arb` and `app_en.arb`.
- Offline: hide the card.

## M-6 Ask the hiker for a trailhead photo (owner request 2026-11-26, canvas board M5)

When a hiker taps Start and the trail has no start photo (no `mapillary_start` and no approved hiker photo), show a bottom sheet before the tour starts.

- Show it only if the phone is within 80 m of the trail start, the hiker has not answered it for this trail before, and the camera permission can be asked. Never block the start: "Nu acum" starts the tour at once and remembers the answer for this trail ("Nu te mai întrebăm la acest traseu.").
- Copy: title "Nu avem încă o poză cu locul de plecare", body "Fă una acum. Cine vine după tine găsește mai ușor parcarea și intrarea pe potecă.", tips "Cu indicatorul sau intrarea pe potecă în cadru" and "Fără oameni în prim-plan", buttons "Nu acum" / "Fă poza".
- After the shot: preview with "Refă" / "Trimite și pornește". The line under it says the photo appears on the trail page with the hiker's name and that date and phone model are removed.
- Upload goes through the existing report-photo path with server-side EXIF stripping (`db/` trail_reports photo upload). Store it in a new `trail_start_photos` collection: `trail`, `author`, `photo`, `created`, `status` (`visible` / `hidden`). GPS stays out of the file; the place is the trail's start point.
- Offline: queue the upload and send it when the phone has signal; the toast says "Mulțumim. Poza se trimite când ai semnal."
- The trail page (M-3, board M1) shows the newest visible hiker photo first, then Mapillary. Credit line: "Poză de la {nume} · {lună an}". Any signed-in user can report it, and two reports hide it until the owner checks.
- One photo per hiker per trail. Once a trail has 3 visible start photos, stop asking.
- Tests: the 80 m gate, the "asked before" flag per trail, the offline queue retry, and that the uploaded file has no EXIF.

## M-4 Map layer "Poze de pe teren" (optional, after M-2)

Add a toggle to `app/lib/components/map/map_layers_sheet.dart` and the web layers panel. It draws Mapillary coverage from the vector tiles `https://tiles.mapillary.com/maps/vtp/mly1_public/2/{z}/{x}/{y}?access_token=…`, at zoom 14 and up only, as thin Cabinet #4A9183 lines. Tapping a line opens the same viewer as M-2 or M-3. Off by default.

## M-5 Trails we are missing (detector, then review, then drafts)

New `scripts/find_missing_trails.py` with `--dry-run` (default) and `--apply`. After the owner has seen the dry-run report, `--apply` publishes the candidates that pass the automatic checks below.

Sources, strongest first:

1. **OSM routes the extractor skipped.** Reuse `extract_romania_osm_trails.py` on the same PBF and record why each relation was skipped (multi-day, unnamed, broken, short). Report counts per massif. Multi-day routes stay out under DE-3 unless the owner changes that rule; they are listed so the owner can see the size of the gap.
2. **Marked OSM ways outside any route relation.** Ways with `osmc:symbol`, or a `marked_trail` / `trail_visibility` tag, longer than 800 m, more than 150 m from our trails.
3. **Mapillary walking sequences.** Use the filter from the measurement above (≥15 images, >800 m, 0.3–2.5 m/s, >60% off our trails). Scan by massif bbox in 0.04° cells (limit 2000 per call). Label them "Nemarcat, după o filmare Mapillary". A sequence is one person's walk and may follow a forest road or cross private land, so it must pass the extra checks below.

Automatic checks before a candidate is published (all sources):

- Length 800 m to 30 km. Not multi-day under DE-3.
- Not a duplicate: less than 40% of its points within 50 m of an existing trail.
- Inside Romania, and not inside a strict-protection zone where walking off marked paths is forbidden (OSM `boundary=protected_area` with `protect_class` 1a or 1b).
- Mapillary-only candidates must also follow an OSM way tagged `highway=path|footway|track` for at least 70% of their length, with no `access=private|no`. The trail's line is that OSM way, not the GPS track. This drops car roads, private land and noisy tracks.
- A candidate that fails any check goes to `rejected.json` with the reason and is not published.

Output: `candidates.json`, `rejected.json` and a one-page dry-run report with counts per source and per massif and a map of everything that would be published.

`--apply` publishes every candidate that passed:

- `source` is `osm_relation`, `osm_way` or `mapillary_sequence`.
- `category` is "Nemarcat" for anything without a marking.
- Elevation comes from `dem_elevation.py`, as in the extractor.
- OSM candidates carry the OSM attribution as existing trails do.
- Every published trail stores `import_batch` (date plus source), so one command can unpublish a whole batch if something looks wrong (`--unpublish-batch <id>`, also dry-run first).
- Trail pages for "Nemarcat" trails show one line: "Potecă nemarcată. Ai harta descărcată înainte să pleci."

For a Mapillary-only candidate, the better long-term path is for the owner or a volunteer to map it in OSM, so the next extract brings it in with proper tags.

Tests: skip-reason classification, the 150 m distance check against a tiny fixture polyline, and the speed filter, all without network.

## Order

M-0 → M-1 dry-run → owner check → M-1 apply → M-2 and M-3 in parallel → M-6 → M-5 dry-run → owner sees the report → M-5 apply (publishes) → M-4 last.

## Do not claim

- No "Street View on trails": coverage on footpaths is about 5%.
- No Google-style Live View: Mapillary has no camera positioning service. The camera view with peak names (RD8, `peak_finder_sheet.dart`) is our own feature and works from GPS and compass.
