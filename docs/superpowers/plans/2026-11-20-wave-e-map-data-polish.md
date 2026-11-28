# Wave E — Map, trail data and on-trail polish Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **Execution in this repo:** Antigravity orchestrates; Claude Code verifies afterwards. Do **Step 0** serially (the orchestrator), then start the nine streams **in parallel**, each subagent editing ONLY the files its Ownership row gives it, tests written before code; then the **Integration** block. The **Data run** section is NOT for Antigravity: it changes the production database and is run by the owner (or by Claude when the owner asks). Nobody commits, pushes, deploys, runs `pod install` or touches `app/ios/Podfile.lock`.

**Goal:** Fix the fourteen things the owner reported on 2026-11-20: trail lines that do not follow the path, slow zoom, trail photos with credit, the author row, multi-day trails, circuit trails, oversized Salvamont markers, a map locked on Romania, a "Finish" action, "link it with…" suggestions, a dead "Cu trenul", map layers that never load, ugly trail lines without arrows, and a Bluetooth permission prompt at start.

**Architecture:** Mostly small Flutter changes over code that exists (MapLibre 0.3.7 host widgets, `TrailLayer`, the Straturi sheet, the trail page, the navigation exit flow), one Go migration (`is_loop`, `photo_credits`) with a Meilisearch document bump, and Python data scripts (extractor, importer, photo enrichment, a new unpublish script). Three of the twelve complaints are data problems, not code problems: they are fixed by re-running the import on the server (section **Data run**).

**Tech Stack:** Flutter (Riverpod, go_router, ObjectBox, Dio, `maplibre: 0.3.7`), Go PocketBase v0.38, Meilisearch, SvelteKit, Python 3 scripts (pyosmium, urllib).

**Spec:** the owner's messages of 2026-11-20 (no canvas board). Verbatim, numbered for this plan:

| # | Owner said | Stream |
|---|---|---|
| R1 | „zoom in încă trebuie să apeși de foarte multe ori” | E-A |
| R2 | „vreau să descarci poze cu traseele și să pui copyright de unde ai luat poza” · „nu neapărat de pe wikimedia, poate să fie și de pe forumuri” | E-H, E-D, E-G |
| R3 | „vreau să scoți rândul cu autorul hărții, cel puțin momentan” | E-D, E-G |
| R4 | „vreau să scoți traseele exagerate, cele care durează mai mult de o zi” | E-H + Data run |
| R5 | „vreau să pui trasee de circuit” | E-G, E-E, E-H |
| R6 | „punctele cu salvamontiști să fie mai micuțe, să nu ocupe harta” | E-A, E-G |
| R7 | „harta să fie blocată pe România” | E-A, E-F, E-G |
| R8 | „vreau ca la final să ai opțiune de «finish»” | E-F |
| R9 | „vreau sugestii când alegi un traseu: «ai putea lega cu … ca să ajungi la gară»” | E-D |
| R10 | „«cu trenul» nu funcționează” | Data run (+ E-E local filter) |
| R11 | „straturile se încarcă foarte greu sau deloc, «cu zăpadă», «poze din satelit astăzi», etc.” | E-C |
| R12 | „liniile pentru traseu nu arată foarte bine, și aș vrea săgeți pentru ele” | E-B, E-A |
| R13 | „automat când intri în aplicație să ceară permisiunea de BT” | E-I |
| R14 | „la final pare tăiat, iar linia e dubioasă rău” · „și nu urmează traseul drumului corect” (screenshots: Transfăgărășan – Fereastra Zmeilor on the web, Zărnești – Curmătura in the app) | E-G, E-H, E-B, E-A + Data run |

## Verified facts (measured on 2026-11-20, do not re-derive)

- **Production search** (`POST https://trasee.skillfy.ro/api/v1/search/trails`): 1630 trails; `train_accessible = true` → **0 hits**; `duration > 43200` → **64**; `duration > 36000` → 95; `duration = 0` → 0.
- **R10 root cause:** the rail columns were added on 2026-11-18 (`db/migrations/1792300000_add_env_hazards_and_rail_trails.go`), after the first import of 2026-11-17. `scripts/import_trails_pocketbase.py:313-316` skips existing trails unless `--update-existing` is passed, so no trail ever received rail data. App, web proxy, Meili settings and the filter clause are all correct.
- **R11 root cause:** the Straturi date option „Ultima trecere” sends the literal `default` as the WMTS time. NASA GIBS resolves `default` to its static `<Default>2026-08-01</Default>`, not to the latest pass. Result for a Romanian tile (z8): true colour = a 1665-byte no-data JPEG (identical MD5 for `default`, for today and for an unrelated tile), snow = an empty 1189-byte PNG. Yesterday's date returns real imagery (7.9 kB). All tile hosts answer in 0.2–0.5 s (GIBS, EOX, Esri, OpenTopoMap, Waymarked), so there is no slow host. Requests above the layer's matrix level return HTTP 400 (the app already caps `maxzoom`). Secondary causes: every toggle calls `controller.setStyle(json)` (full style reload, `trail_collection_map.dart:104-111`), and the RainViewer metadata call has no receive timeout (`map_style_json_provider.dart:26-29`), so a stalled request blocks every later toggle.
- **R1:** the Flutter app has **no** zoom buttons. The only tap-zoom is MapLibre's native double-tap (+1 level). `ml.MapController` has no `zoomBy`; use `animateCamera(zoom: …)`.
- **R3:** there is no map-attribution text row; the only author row is the trail author on the trail page (`app/lib/components/trail/trail_panel.dart:403-428`, avatar + `@user@domain`; web `trail_info_panel.svelte:730-744`). For imported trails it shows the curator account. This plan treats R3 as that row (decision DE-2).
- **R12:** Explore draws the selected trail with two Flutter annotation layers (`trailPolylineLayers`, `trail_layer.dart:253-261`, white 9 px + colour 5 px, no arrows). The trail page and navigation already use native style layers with arrows (`TrailLayer.add`, `trail_layer.dart:69-160`).
- **R14 root causes (measured on the two trails in the owner's screenshots):**
  1. **The line on the map is not the GPX.** Explore (`trailPolylineProvider`, `map_screen.dart:378-394`) and the web map list (`map_with_elevation_maplibre.svelte:283, 348`) draw the stored `trails.polyline`, which the server simplifies with Ramer–Douglas–Peucker at **50 m** (`db/util/polyline.go:76`, `SimplifyLatLonMeters(seg, 50.0)`). „Transfăgărășan – Fereastra Zmeilor” (`foifjfzmwtl5w4l`): GPX 151 points over 2 852 m, stored polyline **20 points**, with straight jumps of more than 1 km. A line may sit up to 50 m beside the real path, so it cuts every bend. Re-simplifying the same GPX: 50 m → 9 points / 42 chars, 10 m → 30 points / 117 chars, 5 m → 63 points / 212 chars. `PolylineMaxLength` is 5 MB, so size is not a constraint.
  2. **Segments joined in the wrong order.** „Fereastra Zmeilor – Șaua dintre Lacuri – Cabana Podragu” (`am9qd3mslzxpuco`): the GPX has 2 `<trkseg>`; the second one ENDS exactly where the first one STARTS (0 m), but `stitch_ways` (`scripts/extract_romania_osm_trails.py:203-253`) only prepends while the current segment is a single way, so the piece stays separate and out of order. The polyline (and `gpx.allPoints` in the app) then joins them with a **2.7 km straight line** across the map.
  3. **„Pare tăiat”:** Explore and the web list draw no start/end markers for the selected trail, and on the web the selected-trail card covers the start of the line (the app already pads the camera, `map_screen.dart:382-391`).
  The server also uses the stored polyline for its own geometry (`db/util/geometry.go:23-32`, `TrailCoordinates`), so a finer polyline improves off-trail checks too. Geometry is recomputed only when a GPX file is uploaded (`db/hooks/trails.go:29-35`).
- **R8:** the finish flow exists as „Salvează tura” / „Salvează parcursul”: `_saveRecordedTrack` (`navigation_screen.dart:2963-3104`) stops recording, marks the draft `completed: true` and opens `/tour/done`. Only the wording and the arrival button need work.
- **Photos today:** 8 bundled Commons photos (`data/location_photos/manifest.json`, with `author`, `license`, `sourceUrl`); the app caption shows title + licence but **not the author**. `scripts/enrich_trail_photos_commons.py` uploads Commons photos into `trails.photos` and prints author/licence to stdout only; nothing is stored.
- **Side finding (corrected after verification):** the card in the owner's screenshot shows „29,6 km · 3 h 52 min · ↑ 1123 m”. That relation is `route=mtb`; the extractor's cycling formula (`distance/12000 + gain/800` hours) gives exactly 3 h 52 min, so the duration is not stale. MTB routes are simply listed among hiking trails.

## Global Constraints

- All Global Constraints of `docs/superpowers/plans/2026-11-19-wave-c-protocols.md` and `2026-11-20-wave-d-redesign.md` still apply (no request to `wanderer.to`; server `https://trasee.skillfy.ro`; the app works without an account; no commit/push/deploy; do not touch `app/ios/Podfile.lock`).
- Plain Romanian, as you'd say it to a friend on a mountain. Every user-visible string goes in `app/lib/i18n/app_en.arb` (template) + `app_ro.arb`, never `isRo ? … : …`. **Only Step 0 edits arb files** and runs `flutter gen-l10n`.
- **Only Step 0 edits freezed/json-annotated sources** (`models/trail.dart`, `models/global_search_models.dart`) and runs `build_runner`. Streams use plain classes/providers.
- **Do not edit** `app/lib/services/sos/**` or `app/lib/services/ble/**`. Reading `bleMeshEngineProvider` (`services/sos/sos_controller.dart:33`) is allowed.
- No new Flutter plugin, no new native permission, no ObjectBox entity change. (Bluetooth usage strings and manifest permissions already exist.)
- One migration: `db/migrations/1793500000_trail_loop_photo_credits.go`, with a test and a working down.
- No broad formatters. Tests first. `flutter analyze` (0 issues), `go vet ./...`, `npx svelte-check --threshold error` clean at Integration.
- Line numbers are from the tree on 2026-11-20; if they moved, find the code by the quoted name.
- Antigravity never runs anything against `trasee.skillfy.ro` and never runs the Data run scripts without `--dry-run`.

## Owner decisions (defaults in bold; the owner may veto any before Step 0)

> **Confirmed by the owner on 2026-11-20: every default below, DE-1 through DE-12.** Streams treat every DE as decided. The Data run stays an owner action (or Claude's, on request).

| # | Decision |
|---|---|
| DE-1 | **Zoom:** a + / − pill (44 × 88 px) on the **left** edge of the Explore map and the full-screen trail map, one tap = **2 zoom levels** (250 ms). On iOS a double-tap also zooms **2 levels** instead of 1 (`MapEventDoubleClick` is emitted on iOS only in `maplibre 0.3.7`; Android keeps the native 1 level). Not added to navigation (it follows the user). Left edge because the right column (Straturi · 3D · Locația mea · SOS · busolă) already reaches the selected-trail card on small phones. |
| DE-2 | **„Autorul hărții” = the trail author row** on the trail page. It is **deleted** in the app and on the web (git keeps it). The profile link from comments/reviews stays. |
| DE-3 | **Day-hike cap = 12 h** (`duration > 43200 s`): 64 imported trails are **unpublished** (`public = false`, reversible), not deleted, and the extractor stops producing them. With 10 h it would be 95. Splitting long routes (Via Transilvanica, Via Valahia) into day stages is deferred. |
| DE-4 | **Circuit** = first and last track point ≤ **200 m** apart (same rule the app already uses in `util/trail/trail_shape.dart`). Stored server-side as `trails.is_loop`, filterable, with a „Circuit” chip in Explore. |
| DE-5 | **Salvamont markers:** visual 18 px (bases) / 16 px (refuges) instead of 30 / 26, inside a 32 px invisible tap target; nothing below zoom 9, bases only from 9, refuges from 11 (today 7 / 9.5). |
| DE-6 | **Romania lock:** camera bounds W 19.8 · S 43.3 · E 30.3 · N 48.6 on Android (limits the map centre) and a padded W 16.0 · S 39.5 · E 34.0 · N 52.5 on iOS (iOS limits the visible screen, so it needs the padding to show the whole country); `minZoom` 5. Includes the Republic of Moldova. Offline-region and peak data are untouched. |
| DE-7 | **Finish:** the primary action is called **„Termină tura”** in the exit sheet and on the arrival banner (replaces „Salvează tura” / „Salvează parcursul”). At arrival the button is always shown; with fewer than 2 recorded points it just leaves navigation. |
| DE-8 | **Linking suggestions:** on the trail page, section **„Poți continua”**, up to 3 trails that start or end within **1 km** of this trail's end. A trail whose far end is within 2.2 km of its railway station is listed first with „Leagă-l cu {traseu} ca să ajungi la gara {gară}”. No routing call, no stitched GPX in this wave. |
| DE-9 | **Photos.** Automatic sources: Wikimedia Commons (geosearch, 4 km) and **Openverse** (CC-licensed aggregator, text search by trail name). Any other source (forums, blogs, your own) goes through a **manual manifest** `data/trail_photos/manifest.jsonl` with `author`, `source_url`, `source_name` and a required `permission` value. Every photo stores a credit and the app shows „Foto: {autor} · {licență sau sursă}”, tappable to the source. **Legal note for the owner:** a forum photo stays its author's property; naming the source is not permission. The script uploads entries with `permission: "unknown"` only with `--allow-unlicensed`, so that choice is explicit and yours. |
| DE-10 | **Satellite layers:** the default date becomes **yesterday (UTC)**, labelled „Ieri”; the toggle is renamed „Poză din satelit”; a hint appears above zoom 10 because VIIRS imagery is 375 m per pixel. Overlay toggles stop reloading the whole style (falls back to today's behaviour behind `kOverlayDiffEnabled` if a platform misbehaves). |
| DE-12 | **Line accuracy:** the server polyline tolerance drops from 50 m to **10 m** (about 3× more points; a 30 km trail is about 1.2 kB) and every stored polyline is recomputed once by the migration. Routes whose pieces cannot be joined (a gap over 300 m left after stitching) keep only their longest connected part when it is at least 70 % of the route, otherwise they are not imported. The selected trail on Explore and on the web list gets a green start dot and a finish flag. |
| DE-11 | **Bluetooth:** once per app start, after the location prompt is answered (or 20 s), the app asks for Bluetooth if it is not granted yet. The OS shows its dialog at most once on iOS and at most twice on Android; afterwards the call is silent. |

## Contract changes

| What | Change |
|---|---|
| PocketBase `trails` | New `is_loop` (bool) and `photo_credits` (json, max 20 000 bytes): array of `{"file": "<stored photo filename>", "author": string, "license": string, "source_name": string, "source_url": string}`. `is_loop` is server-computed on every save (`ApplyGeometryFields`); client values are overwritten. `photo_credits` is writable by the trail author like `photos`. |
| Meili `trails` document (`db/util/meilisearch.go`) | += `"is_loop": bool`. `SearchDocumentVersions["trails"]` 5 → **6** (rebuild at next start). `FilterableAttributes` += `"is_loop"` (`db/main.go` `searchIndexSettings`). `photo_credits` is NOT indexed (the trail page reads the full record). |
| App → `POST /api/v1/search/trails` | Filter text may contain `is_loop = true`. `defaultTrailSearchAttributes` += `is_loop`. The connections lookup sends `attributesToRetrieve: [...defaultTrailSearchAttributes, "polyline"]` and four bbox clauses (`min_lat <= a`, `max_lat >= b`, `min_lon <= c`, `max_lon >= d`), all already filterable. Until the server is redeployed Meili answers `invalid_search_filter` for `is_loop`: the app retries without that clause and filters client-side (same pattern as `durationMax`, `map_trail_search_provider.dart:236-262`). |
| PocketBase `trails.polyline` | Same field and encoding (precision 5); simplification tolerance 50 m → 10 m (`util.PolylineToleranceMeters`). Clients need no change. |
| Scripts | `extract_romania_osm_trails.py` skips trails longer than 12 h, joins route pieces at either end and drops unjoinable fragments (DE-12). `import_trails_pocketbase.py` unchanged in behaviour (run with `--update-existing`). `enrich_trail_photos_commons.py` gains Openverse, `--manifest-extra`, `--allow-unlicensed`, `--radius-m` and writes `photo_credits`. New `unpublish_long_trails.py`. |

---

## Step 0 — orchestrator, serial, before the streams

- [ ] **0.1 Baseline.** `cd app && flutter analyze && flutter test 2>&1 | tail -5`; `cd db && go vet ./...`; `cd web && npm run check`. Save the three outputs; Integration compares against them.

- [ ] **0.2 arb keys.** Add to `app/lib/i18n/app_en.arb` and `app_ro.arb` (with `@key` placeholder metadata in the template, same style as `nav_exit_so_far`), then `cd app && flutter gen-l10n`:

| Key | EN | RO |
|---|---|---|
| `map_zoom_in_a11y` | Zoom in | Mărește harta |
| `map_zoom_out_a11y` | Zoom out | Micșorează harta |
| `chip_loop` | Loop | Circuit |
| `nav_finish_tour` | Finish hike | Termină tura |
| `trail_connections_title` | You can keep going | Poți continua |
| `trail_connection_plain` (`{name}`) | Continue with {name} | Poți continua cu {name} |
| `trail_connection_station` (`{name}`, `{station}`) | Link it with {name} to reach {station} station | Leagă-l cu {name} ca să ajungi la gara {station} |
| `trail_connection_gap` (`{distance}`) | starts {distance} from the end | începe la {distance} de capăt |
| `photo_credit` (`{author}`, `{license}`) | Photo: {author} · {license} | Foto: {author} · {license} |
| `layers_zoom_hint` | Satellite layers are sharp only from far away | Straturile din satelit se văd bine doar de departe |
| `layers_zoom_hint_action` | Zoom out | Micșorează |

  Change existing values: `layers_daily_sat` → EN "Satellite photo" / RO „Poză din satelit”; `layers_sat_date` → EN "Yesterday" / RO „Ieri”; `layers_section_live` → EN "From satellite" / RO „Din satelit”. If `app/test/i18n/glosar_sweep_test.dart` pins any of these three, update its expectation in the same step.

- [ ] **0.3 Models + codegen.** In `app/lib/models/trail.dart`, next to `isWaterGorge` (`:116`):

```dart
    @JsonKey(name: 'is_loop') @Default(false) bool isLoop,
    @JsonKey(name: 'photo_credits', fromJson: photoCreditsFromJson)
    @Default(<PhotoCredit>[])
    List<PhotoCredit> photoCredits,
```

  In `TrailFilter` next to `trainAccessible` (`:318`): `@Default(false) bool isLoop,`. In `toFilterText` right after the `trainAccessible` clause (`:479-481`):

```dart
    if (isLoop) {
      parts.add('is_loop = true');
    }
```

  Add `'is_loop'` to `defaultTrailSearchAttributes` (`:554-590`). In `app/lib/models/global_search_models.dart` next to the rail fields (`:55-61`): `@JsonKey(name: 'is_loop') @Default(false) bool isLoop,`. Create `app/lib/models/photo_credit.dart` (plain class, no codegen):

```dart
class PhotoCredit {
  const PhotoCredit({
    required this.file,
    required this.author,
    required this.license,
    this.sourceName = '',
    this.sourceUrl = '',
  });

  final String file;
  final String author;
  final String license;
  final String sourceName;
  final String sourceUrl;

  /// "CC BY-SA 3.0" when a licence is known, else the source name ("Carpati.org").
  String get licenseOrSource => license.isNotEmpty ? license : sourceName;

  factory PhotoCredit.fromJson(Map<String, dynamic> json) => PhotoCredit(
    file: (json['file'] as String?) ?? '',
    author: (json['author'] as String?) ?? '',
    license: (json['license'] as String?) ?? '',
    sourceName: (json['source_name'] as String?) ?? '',
    sourceUrl: (json['source_url'] as String?) ?? '',
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'file': file,
    'author': author,
    'license': license,
    'source_name': sourceName,
    'source_url': sourceUrl,
  };
}

/// PocketBase returns `null` for an empty json field.
List<PhotoCredit> photoCreditsFromJson(Object? raw) {
  if (raw is! List) return const <PhotoCredit>[];
  return [
    for (final item in raw)
      if (item is Map) PhotoCredit.fromJson(Map<String, dynamic>.from(item)),
  ];
}

/// The credit whose stored filename appears in [photoUrl], or null.
PhotoCredit? creditForPhotoUrl(String photoUrl, List<PhotoCredit> credits) {
  for (final c in credits) {
    if (c.file.isNotEmpty && photoUrl.contains('/${c.file}')) return c;
  }
  return null;
}
```

  Then `cd app && dart run build_runner build --delete-conflicting-outputs` and check `git diff --stat` shows only `trail.freezed.dart`, `trail.g.dart`, `global_search_models.freezed.dart`, `global_search_models.g.dart`.

- [ ] **0.4 Romania constants.** Create `app/lib/util/map/romania_bounds.dart`:

```dart
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:maplibre/maplibre.dart' as ml;

/// Romania plus the Republic of Moldova, with a small margin (DE-6).
const double kRomaniaWest = 19.8;
const double kRomaniaSouth = 43.3;
const double kRomaniaEast = 30.3;
const double kRomaniaNorth = 48.6;

/// Lowest zoom the user can reach: the whole country fits a portrait phone.
const double kRomaniaMinZoom = 5;

/// `bounds` for raster sources ([west, south, east, north]).
const List<double> kRomaniaRasterBounds = <double>[
  kRomaniaWest, kRomaniaSouth, kRomaniaEast, kRomaniaNorth,
];

const ml.LngLatBounds _kCenterBounds = ml.LngLatBounds(
  longitudeWest: kRomaniaWest,
  longitudeEast: kRomaniaEast,
  latitudeSouth: kRomaniaSouth,
  latitudeNorth: kRomaniaNorth,
);

/// iOS limits the visible screen (MLNMapView.maximumScreenBounds), so the box
/// must be taller and wider than the country or zoom 5 is unreachable.
const ml.LngLatBounds _kScreenBounds = ml.LngLatBounds(
  longitudeWest: 16.0,
  longitudeEast: 34.0,
  latitudeSouth: 39.5,
  latitudeNorth: 52.5,
);

/// Android limits the camera centre; iOS limits the visible screen.
ml.LngLatBounds romaniaCameraBounds([TargetPlatform? platform]) =>
    (platform ?? defaultTargetPlatform) == TargetPlatform.iOS
    ? _kScreenBounds
    : _kCenterBounds;

bool isInsideRomania(double lat, double lon) =>
    lat >= kRomaniaSouth &&
    lat <= kRomaniaNorth &&
    lon >= kRomaniaWest &&
    lon <= kRomaniaEast;
```

- [ ] **0.5 `TrailLayer.addPoints`.** In `app/lib/components/map/trail_layer.dart`, split `add` (`:69-160`) mechanically: `add(style, trail, {routeColor})` keeps the first four lines (gpx null / fewer than 2 points → return) and then calls the new method, which receives the rest of the body unchanged:

```dart
  Future<void> addPoints(
    ml.StyleController style,
    List<ml.Geographic> points, {
    Color routeColor = kTrailRouteColor,
  }) async {
    if (points.length < 2) return;
    final data = jsonEncode(<String, Object?>{ /* the existing Feature map, built from [points] */ });
    // ... existing addSource / casing / route / arrows code, unchanged ...
  }
```

  Run `cd app && flutter test test/components/map` (must stay green).

- [ ] **0.6 Stubs** so streams compile against each other:
  - `app/lib/components/map/map_zoom_buttons.dart`: `class MapZoomButtons extends StatelessWidget { const MapZoomButtons({super.key, required this.onZoomIn, required this.onZoomOut}); final VoidCallback onZoomIn; final VoidCallback onZoomOut; @override Widget build(BuildContext context) => const SizedBox.shrink(); }` (E-A fills it).
  - `app/lib/components/map/satellite_zoom_hint.dart`: `class SatelliteZoomHint extends ConsumerWidget { const SatelliteZoomHint({super.key, required this.onZoomOut}); final VoidCallback onZoomOut; @override Widget build(BuildContext context, WidgetRef ref) => const SizedBox.shrink(); }` (E-C fills it).
  - `app/lib/components/trail/page/trail_connections_card.dart`: `class TrailConnectionsCard extends ConsumerWidget { const TrailConnectionsCard({super.key, required this.trail}); final Trail trail; @override Widget build(BuildContext context, WidgetRef ref) => const SizedBox.shrink(); }` (E-D fills it).
  - `app/lib/actions/request_bluetooth_at_start.dart`: `Future<void> requestBluetoothAtStart(WidgetRef ref) async {}` (E-I fills it).
  - `app/lib/components/map/trail_endpoint_markers.dart`: `List<ml.Marker> trailEndpointMarkers(List<ml.Geographic> points) => const <ml.Marker>[];` (E-B fills it).

- [ ] **0.7** `cd app && flutter analyze` → 0 issues. Start the streams.

## Ownership (one owner per file)

| Stream | Owns |
|---|---|
| **E-A** Map controls | `app/lib/routes/map_screen.dart`, `components/base/trail_collection_map.dart`, `components/base/trail_map.dart`, `routes/trail_detail_map_screen.dart`, `routes/route_planner_screen.dart` (the `MapOptions` call only), `components/map/map_zoom_buttons.dart`, `components/map/salvamont_map_layer.dart`, new `util/map/zoom_step.dart`; tests `test/components/map/map_zoom_buttons_test.dart`, `test/util/map/zoom_step_test.dart`, `test/util/map/romania_bounds_test.dart`, `test/components/map/salvamont_map_layer_test.dart`, `test/components/map/map_test_harness.dart` (additive only), updates to `test/routes/map_screen_sheet_gating_test.dart` |
| **E-B** Trail lines | `components/map/trail_layer.dart`, `components/map/route_segment_layer.dart` (paint widths only), new `components/map/trail_endpoint_markers.dart`; tests `test/components/map/trail_layer_style_test.dart`, `test/components/map/trail_endpoint_markers_test.dart` |
| **E-C** Straturi | `util/map/raster_layer_composer.dart`, `provider/map_style_json_provider.dart`, `components/map/map_layers_sheet.dart`, `components/map/satellite_zoom_hint.dart`, new `util/map/satellite_date.dart`, new `util/map/overlay_style_diff.dart`; tests `test/util/map/satellite_date_test.dart`, `test/util/map/raster_layer_composer_test.dart`, `test/util/map/overlay_style_diff_test.dart`, `test/components/map/satellite_zoom_hint_test.dart`, `test/components/map/map_layers_sheet_test.dart` |
| **E-D** Trail page | `components/trail/trail_panel.dart`, `components/trail/page/trail_connections_card.dart`, new `util/trail/trail_connections.dart`, new `provider/trail/trail_connections_provider.dart`, `components/trail/page/trail_hero.dart`, `routes/photo_gallery_screen.dart`, `components/trail/photo_collage.dart` (`PhotoSource` only), `util/trail/curated_carpathian_photos.dart`; tests `test/util/trail/trail_connections_test.dart`, `test/components/trail/page/trail_connections_card_test.dart`, `test/models/photo_credit_test.dart`, updates to `test/components/trail/trail_hero_test.dart`, `test/components/trail/trail_page_layout_test.dart` |
| **E-E** Circuit in the app | `components/map/explore_quick_chips.dart`, `components/trail/page/trail_stats_row.dart`, `components/trail/nearby_trail_row.dart`, `util/trail/filter.dart`, `provider/trail/map_trail_search_provider.dart`, `provider/trail/map_cluster_search_provider.dart` (the tile-mode condition `:262-263` only); tests `test/models/trail_filter_loop_test.dart`, updates to `test/components/map/explore_quick_chips_test.dart` (chip tests only), `test/util/trail/trail_rail_filter_test.dart` |
| **E-F** Finish | `routes/navigation_screen.dart`, `components/navigation/nav_banner.dart`, `components/navigation/nav_exit_sheet.dart`; tests `test/components/navigation/nav_exit_sheet_test.dart`, new `test/components/navigation/nav_banner_finish_test.dart` |
| **E-G** Go + web | `db/migrations/1793500000_trail_loop_photo_credits.go` (+ `_test.go`), `db/util/polyline.go`, `db/util/meilisearch.go`, `db/main.go` (`searchIndexSettings` only), `db/search_index_settings_test.go`, `db/hooks/trails_test.go`; web: `web/src/lib/components/trail/trail_info_panel.svelte`, `web/src/lib/components/trail/map_with_elevation_maplibre.svelte`, `web/src/lib/vendor/maplibre-layer-manager/salvamont-layer.ts` (+ its test), `web/src/lib/models/trail.ts`, `web/src/lib/stores/trail_store.ts`, `web/src/lib/components/trail/trail_search_bar.svelte`, `web/src/lib/i18n/locales/en.json` + `ro.json` |
| **E-H** Data scripts | `scripts/extract_romania_osm_trails.py`, `scripts/enrich_trail_photos_commons.py`, new `scripts/unpublish_long_trails.py`, new `data/trail_photos/README.md` + empty `data/trail_photos/manifest.jsonl`, tests `scripts/test_extract_romania_osm_trails.py`, `scripts/test_enrich_trail_photos_commons.py`, new `scripts/test_unpublish_long_trails.py` |
| **E-I** Bluetooth at start | `actions/request_bluetooth_at_start.dart`, `components/base/wanderer_layout.dart` (one call in `initState`), test `test/actions/request_bluetooth_at_start_test.dart` |

`explore_quick_chips_test.dart` belongs to E-E only. `map_test_harness.dart` belongs to E-A, which only **adds** to it (other streams keep using `cameraFor` and `FakeMapController` as they are). `navigation_screen.dart` gets the Romania bounds from E-F, not E-A. `trail_collection_map.dart` gets the overlay-diff change from the orchestrator at Integration (Task C4), after E-A and E-C have both finished.

---

## E-A — Zoom, Romania lock, Salvamont size (R1, R6, R7, wiring for R12)

Read first: `map_screen.dart:640-870, 1300-1380, 1563-1610`; `trail_collection_map.dart:60-170`; `trail_map.dart:170-280`; `salvamont_map_layer.dart`; `test/components/map/map_test_harness.dart` (`FakeMapController`, `cameraFor`).

### Task A1: zoom step helper

**Files:** Create `app/lib/util/map/zoom_step.dart`; Test `app/test/util/map/zoom_step_test.dart`.

- [ ] **Test first**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/map/zoom_step.dart';

void main() {
  test('one tap moves two levels', () {
    expect(nextZoom(10, zoomIn: true), 12);
    expect(nextZoom(10, zoomIn: false), 8);
  });
  test('clamped to the Romania minimum and the map maximum', () {
    expect(nextZoom(5.5, zoomIn: false), 5);
    expect(nextZoom(17.5, zoomIn: true), 18);
  });
}
```

- [ ] Run `cd app && flutter test test/util/map/zoom_step_test.dart` → FAIL (file missing).
- [ ] **Implement**

```dart
import 'package:wanderer/util/map/romania_bounds.dart';

const double kZoomTapStep = 2;
const double kMapMaxZoom = 18;
const Duration kZoomTapDuration = Duration(milliseconds: 250);

double nextZoom(double current, {required bool zoomIn}) =>
    (current + (zoomIn ? kZoomTapStep : -kZoomTapStep))
        .clamp(kRomaniaMinZoom, kMapMaxZoom)
        .toDouble();
```

- [ ] Run again → PASS.

### Task A2: `MapZoomButtons` widget

**Files:** Modify `app/lib/components/map/map_zoom_buttons.dart`; Test `app/test/components/map/map_zoom_buttons_test.dart`.

- [ ] **Test first:** pump `MapZoomButtons(onZoomIn: () => inTaps++, onZoomOut: () => outTaps++)` inside `MaterialApp` with `AppLocalizations` delegates (locale `ro`); expect `find.bySemanticsLabel('Mărește harta')` and `'Micșorează harta'` once each; tap `ValueKey('map-zoom-in')` → `inTaps == 1`; tap `ValueKey('map-zoom-out')` → `outTaps == 1`; `tester.getSize(find.byType(MapZoomButtons))` is `Size(44, 89)`.
- [ ] Run → FAIL (stub is empty).
- [ ] **Implement:** one `Material` (surface colour, elevation 3, `shadowColor: Colors.black26`, `RoundedRectangleBorder` radius 12 with the same outline as `_MapRightTile`, `map_screen.dart:1591-1598`) holding a `Column`: `InkWell` 44×44 with `Icon(Icons.add, size: 22)` and `Semantics(button: true, label: l10n.map_zoom_in_a11y)`, a 1 px `Divider`, then the same with `Icons.remove` and `map_zoom_out_a11y`. Keys `map-zoom-in`, `map-zoom-out`.
- [ ] Run → PASS.

### Task A3: place the buttons, double-tap ×2, Romania bounds, selected line (Explore)

**Files:** Modify `routes/map_screen.dart`, `components/base/trail_collection_map.dart`, `components/base/trail_map.dart`, `routes/trail_detail_map_screen.dart`, `routes/route_planner_screen.dart`, `test/components/map/map_test_harness.dart`; Test `test/util/map/romania_bounds_test.dart`, update `test/routes/map_screen_sheet_gating_test.dart`.

- [ ] **Test first (bounds):**

```dart
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/map/romania_bounds.dart';

void main() {
  test('Bucharest, Cluj and Chișinău are inside; Budapest and Sofia are not', () {
    expect(isInsideRomania(44.43, 26.10), isTrue);
    expect(isInsideRomania(46.77, 23.59), isTrue);
    expect(isInsideRomania(47.01, 28.86), isTrue);
    expect(isInsideRomania(47.50, 19.04), isFalse);
    expect(isInsideRomania(42.70, 23.32), isFalse);
  });
  test('iOS gets the padded screen box, Android the centre box', () {
    expect(romaniaCameraBounds(TargetPlatform.iOS).latitudeNorth, 52.5);
    expect(romaniaCameraBounds(TargetPlatform.android).latitudeNorth, 48.6);
  });
}
```

- [ ] **Test first (Explore):** `FakeMapController` (`map_test_harness.dart:13`) answers unknown members through `noSuchMethod`; add two real members to it: `double? lastAnimatedZoom;` and an `animateCamera` override with the package's signature (`maplibre_platform_interface-0.3.7/lib/src/map_controller.dart:58-67`) that stores `zoom` into `lastAnimatedZoom` and returns a completed future. Then add a test to `test/routes/map_screen_sheet_gating_test.dart` using its `_pumpMapScreen` helper (`:308-366`): `expect(find.byKey(const ValueKey('map-zoom-in')), findsOneWidget);` and, after tapping it, `expect(fakeController.lastAnimatedZoom, closeTo(startZoom + 2, 0.001));` where `startZoom` is the zoom the helper's camera starts with. If that helper does not inject a `FakeMapController`, test the screen-independent part instead: pump `MapZoomButtons` wired to a `FakeMapController` through the same `nextZoom` call and assert `lastAnimatedZoom`.
- [ ] Run both → FAIL.
- [ ] **`trail_collection_map.dart:124-140`** — add to `ml.MapOptions(...)`:

```dart
      minZoom: kRomaniaMinZoom,
      maxBounds: romaniaCameraBounds(),
```

  and clamp a world fallback: `initCenter: widget.initCenter ?? const ml.Geographic(lat: 45.9, lon: 25.0)`, `initZoom: widget.initZoom ?? 6.5` (was `(0,0)` / `3`).
- [ ] **`trail_map.dart:178-187`** and **`route_planner_screen.dart:393-403`** — the same two options. In the route planner replace the `(0,0)` → zoom 2 fallback with centre `(45.9, 25.0)` zoom 6.5.
- [ ] **`map_screen.dart`** — (a) keep the controller you already receive in `onMapCreated`; add:

```dart
  void _zoomBy({required bool zoomIn}) {
    final controller = _mapController;
    if (controller == null) return;
    controller.animateCamera(
      zoom: nextZoom(controller.getCamera().zoom, zoomIn: zoomIn),
      nativeDuration: kZoomTapDuration,
    );
  }
```

  (use the field name the screen already has for its `ml.MapController`). (b) In the `Stack` next to the right column (`:1307`) add:

```dart
        Positioned(
          top: topInset + 180,
          left: 16,
          child: MapZoomButtons(
            onZoomIn: () => _zoomBy(zoomIn: true),
            onZoomOut: () => _zoomBy(zoomIn: false),
          ),
        ),
        Positioned(
          left: 16,
          right: 76,
          top: topInset + 126,
          child: SatelliteZoomHint(onZoomOut: () {
            _mapController?.animateCamera(zoom: 8, nativeDuration: kZoomTapDuration);
          }),
        ),
```

  Hide `MapZoomButtons` when the map is offline/hibernating (same condition that hides the right column). (c) In `onMapEvent` (`:720`) add a branch **before** `MapEventClick`:

```dart
                if (event is ml.MapEventDoubleClick) {
                  // Native double-tap adds 1 level; the owner wants 2 (DE-1).
                  // maplibre 0.3.7 emits this event on iOS only.
                  final c = _mapController;
                  if (c != null) {
                    c.animateCamera(
                      center: event.point,
                      zoom: nextZoom(c.getCamera().zoom, zoomIn: true),
                      nativeDuration: kZoomTapDuration,
                    );
                  }
                  return;
                }
```

- [ ] **`map_screen.dart` selected line (R12).** Replace the annotation layers (`:656-663`, `trailPolylineLayers([...])`) with the native layer from Step 0.5. Add fields `static const _exploreTrailLayer = TrailLayer(sourceId: 'explore-trail', casingLayerId: 'explore-trail-casing', routeLayerId: 'explore-trail-route', arrowsLayerId: 'explore-trail-arrows'); ml.StyleController? _style; Future<void> _lineSync = Future<void>.value();` and:

```dart
  /// Serialised so a fast select/deselect never interleaves add and remove.
  void _syncSelectedLine() {
    _lineSync = _lineSync.then((_) async {
      final style = _style;
      if (style == null || !mounted) return;
      await _exploreTrailLayer.remove(style);
      final points = _selectedPolyline;
      if (points != null && points.length >= 2) {
        await _exploreTrailLayer.addPoints(style, points);
      }
    }).catchError((Object e) => debugPrint('explore line sync failed: $e'));
  }
```

  Pass `onStyleLoaded: (style) { _style = style; _syncSelectedLine(); }` to `TrailCollectionMap` (keep any existing callback body) and call `_syncSelectedLine()` after every `setState` that assigns `_selectedPolyline` (`:358`, `:393`, `:583`, `:765`, `:794`). `mapLayers` keeps only `...stationWalkLayers`. Remove the now-unused `trailPolylineLayers` import if nothing else in the file uses it.
- [ ] **`map_screen.dart` start and finish markers (R14).** Next to `stationMarkers` (`:653`, mounted at `:819-822`) build `final endpointMarkers = _selectedPolyline == null ? const <ml.Marker>[] : trailEndpointMarkers(_selectedPolyline!);` and mount `[...stationMarkers, ...endpointMarkers]` in that same marker layer (change the `if (stationMarkers.isNotEmpty)` guard to test the combined list).
- [ ] **`trail_detail_map_screen.dart:132-149`** — add `MapZoomButtons` to `controls:` at `Alignment.centerLeft` with 16 px padding, wired to the trail map's controller with the same `nextZoom` call.
- [ ] Run `cd app && flutter analyze && flutter test test/util/map test/components/map test/routes/map_screen_sheet_gating_test.dart` → PASS.

### Task A4: smaller Salvamont markers

**Files:** Modify `components/map/salvamont_map_layer.dart:44-116`; Test `test/components/map/salvamont_map_layer_test.dart`.

- [ ] **Test first** (use `map_test_harness.dart`; override `salvamontDatasetProvider` with one base and one refuge):

```dart
  testWidgets('nothing below zoom 9, bases from 9, refuges from 11', (tester) async {
    await pumpSalvamont(tester, zoom: 8.9);
    expect(find.byKey(const ValueKey('salvamont-marker-base1')), findsNothing);
    await pumpSalvamont(tester, zoom: 9.5);
    expect(find.byKey(const ValueKey('salvamont-marker-base1')), findsOneWidget);
    expect(find.byKey(const ValueKey('salvamont-marker-ref1')), findsNothing);
    await pumpSalvamont(tester, zoom: 11);
    expect(find.byKey(const ValueKey('salvamont-marker-ref1')), findsOneWidget);
  });
  testWidgets('the badge is 18 px inside a 32 px tap target', (tester) async {
    await pumpSalvamont(tester, zoom: 12);
    expect(tester.getSize(find.byKey(const ValueKey('salvamont-badge-base1'))), const Size(18, 18));
    expect(tester.getSize(find.byKey(const ValueKey('salvamont-marker-base1'))), const Size(32, 32));
  });
```

- [ ] Run → FAIL.
- [ ] **Implement:** constants `const double kSalvamontTapTarget = 32; const double kSalvamontBaseBadge = 18; const double kSalvamontRefugeBadge = 16; const double kSalvamontMinZoom = 9; const double kSalvamontRefugeMinZoom = 11;`. Marker `size: const Size(kSalvamontTapTarget, kSalvamontTapTarget)`; child = `MapMarkerGestures(key: ValueKey('salvamont-marker-${pt.id}'), …, child: Center(child: SizedBox(key: ValueKey('salvamont-badge-${pt.id}'), width: dim, height: dim, child: Container(/* same decoration, radius 5, border width 1.2 (base) / 1.5 (refuge) */, child: Icon(…, size: isRefuge ? 10 : 11)))))`. Replace `camera.zoom < 7.0` with `< kSalvamontMinZoom` and `>= 9.5` with `>= kSalvamontRefugeMinZoom`. `forceVisible` keeps bypassing the toggle, not the zoom gate.
- [ ] Run → PASS. Also run `flutter test test/components/ui_refinement_and_group_test.dart test/components/trail/trail_salvamont_card_test.dart`.

---

## E-B — Trail lines (R12)

Read first: `trail_layer.dart:17-260`, `route_segment_layer.dart:90-125`.

### Task B1: thinner line, softer casing, readable arrows

**Files:** Modify `components/map/trail_layer.dart`, `components/map/route_segment_layer.dart`; Test `test/components/map/trail_layer_style_test.dart`.

- [ ] **Test first** — a recording fake `ml.StyleController` (implements `addSource`, `addLayer`, `addImage`/`addImageFromIconData`, `removeLayer`, `removeSource` by appending to lists; other members `throw UnimplementedError()`):

```dart
  test('addPoints draws a 7 px casing, a 4 px route and line-placed arrows', () async {
    final style = RecordingStyle();
    await const TrailLayer().addPoints(style, const [
      ml.Geographic(lat: 45.5, lon: 25.5),
      ml.Geographic(lat: 45.6, lon: 25.6),
    ]);
    final casing = style.layers.whereType<ml.LineStyleLayer>().first;
    final route = style.layers.whereType<ml.LineStyleLayer>().last;
    expect(casing.paint['line-width'], kTrailCasingWidth);
    expect(route.paint['line-width'], kTrailRouteWidth);
    expect(casing.layout['line-join'], 'round');
    final arrows = style.layers.whereType<ml.SymbolStyleLayer>().single;
    expect(arrows.layout['symbol-placement'], 'line');
    expect(arrows.minZoom, 10);
  });
  test('trailPolylineLayers uses the same widths', () {
    final layers = trailPolylineLayers(const []);
    expect((layers[0] as ml.PolylineLayer).width, kTrailCasingWidth);
    expect((layers[1] as ml.PolylineLayer).width, kTrailRouteWidth);
  });
```

- [ ] Run → FAIL (`kTrailCasingWidth` undefined).
- [ ] **Implement** in `trail_layer.dart`: `const double kTrailCasingWidth = 7; const double kTrailRouteWidth = 4;`. Casing paint → `{'line-color': '#ffffff', 'line-width': kTrailCasingWidth, 'line-opacity': 0.9}`; route paint → `'line-width': kTrailRouteWidth`; `trailPolylineLayers` widths 9 → `kTrailCasingWidth`, 5 → `kTrailRouteWidth`. Arrows layer (`:142-158`): `minZoom: 10` (was 8), `'icon-size': 0.6` (was 0.5), keep `'icon-rotation-alignment': 'map'`, `'icon-allow-overlap': true`. Change `_kArrowSpacing` so arrows are denser when zoomed in: `['interpolate', ['linear'], ['zoom'], 10, 220, 14, 120, 17, 90]`. The arrow image stays `Icons.arrow_right`; if it is drawn in the route colour today, draw it **white** (it sits on the coloured line) — check the `color:` argument of `addImageFromIconData` (`:132-140`, `:202-210`) and set `Colors.white`. In `route_segment_layer.dart:98-118` use the same two width constants.
- [ ] Run `cd app && flutter test test/components/map` → PASS.

### Task B2: start and finish markers for a bare line (R14)

**Files:** Modify `components/map/trail_endpoint_markers.dart`; Test `test/components/map/trail_endpoint_markers_test.dart`.

- [ ] **Test first**

```dart
  const a = ml.Geographic(lat: 45.585, lon: 24.6407);
  const b = ml.Geographic(lat: 45.6006, lon: 24.6521);
  test('a start dot and a finish flag at the two ends', () {
    final markers = trailEndpointMarkers(const [a, ml.Geographic(lat: 45.59, lon: 24.645), b]);
    expect(markers, hasLength(2));
    expect(markers.first.point, a);
    expect(markers.last.point, b);
  });
  test('a loop gets one marker, not two stacked ones', () {
    final markers = trailEndpointMarkers(const [a, b, ml.Geographic(lat: 45.58501, lon: 24.64071)]);
    expect(markers, hasLength(1));
  });
  test('fewer than two points → none', () {
    expect(trailEndpointMarkers(const [a]), isEmpty);
  });
```

- [ ] Run → FAIL (the stub returns an empty list).
- [ ] **Implement:** `const double kEndpointMarkerSize = 22;`. Start = `ml.Marker(point: points.first, size: const Size(kEndpointMarkerSize, kEndpointMarkerSize), child: …)` with a white circle (border 2 px white, shadow) filled `Color(0xFF16A34A)` and no icon; finish = the same circle filled `Color(0xFF242734)` with `Icon(FontAwesomeIcons.flagCheckered, size: 11, color: Colors.white)` (the icon `TrailMarkerLayer` already uses, `trail_layer.dart:319`). When the two ends are at most 30 m apart (haversine, use the helper already imported by `util/trail/trail_shape.dart`) return only the start marker. Keys `explore-trail-start`, `explore-trail-end` on the children.
- [ ] Run `cd app && flutter test test/components/map/trail_endpoint_markers_test.dart` → PASS.

---

## E-C — Straturi that actually load (R11)

Read first: `raster_layer_composer.dart` (whole file, 180 lines), `map_style_json_provider.dart:20-118`, `map_layers_sheet.dart:40-170`, `trail_collection_map.dart:80-112`.

### Task C1: a real date instead of `default`

**Files:** Create `app/lib/util/map/satellite_date.dart`; Test `test/util/map/satellite_date_test.dart`.

- [ ] **Test first**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/map/satellite_date.dart';

void main() {
  final now = DateTime.utc(2026, 11, 20, 13, 31);
  test('default means yesterday in UTC, never the literal "default"', () {
    expect(resolveSatelliteDate('default', now), '2026-11-19');
    expect(resolveSatelliteDate('', now), '2026-11-19');
  });
  test('an explicit date is kept', () {
    expect(resolveSatelliteDate('2026-11-15', now), '2026-11-15');
  });
  test('a malformed value falls back to yesterday', () {
    expect(resolveSatelliteDate('2026/11/15', now), '2026-11-19');
  });
  test('month boundary', () {
    expect(resolveSatelliteDate('default', DateTime.utc(2026, 12, 1, 0, 5)), '2026-11-30');
  });
}
```

- [ ] Run → FAIL.
- [ ] **Implement**

```dart
final RegExp _isoDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// GIBS resolves the literal "default" to a fixed date months old (measured
/// 2026-11-20: 2026-08-01), so the app always sends a real day. Yesterday is
/// the newest day that is complete over Romania at any hour.
String resolveSatelliteDate(String setting, DateTime nowUtc) {
  if (_isoDay.hasMatch(setting)) return setting;
  return nowUtc
      .toUtc()
      .subtract(const Duration(days: 1))
      .toIso8601String()
      .substring(0, 10);
}
```

- [ ] Run → PASS.

### Task C2: composer and provider

**Files:** Modify `util/map/raster_layer_composer.dart`, `provider/map_style_json_provider.dart`; Test `test/util/map/raster_layer_composer_test.dart`.

- [ ] **Test first** (call `composeSatelliteAndRasterOverlays` with a minimal style `{'version': 8, 'sources': {}, 'layers': [{'id': 'bg', 'type': 'background'}, {'id': 'labels', 'type': 'symbol', 'source': 'x'}]}`):
  - `activeOverlays: {'dailySatellite'}`, `satelliteDate: '2026-11-19'` → `sources['gibsTrueColor']['tiles'][0]` contains `/default/2026-11-19/GoogleMapsCompatible_Level9/` and does **not** contain `/default/default/`.
  - `satelliteDate: 'default'` → the composer throws `ArgumentError` (the provider must resolve the date first).
  - `activeOverlays: {'snowCover', 'dailySatellite', 'waymarkedHiking'}` → each added source has `'bounds': [19.8, 43.3, 30.3, 48.6]`.
  - `activeOverlays: {'weatherRadar'}` with `rainViewerTemplate: null` → no `rainViewerRadar` source and no layer with that id (radar is skipped, not broken).
- [ ] Run → FAIL.
- [ ] **Implement:** in the composer replace `:80-82` with `if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(satelliteDate)) { throw ArgumentError.value(satelliteDate, 'satelliteDate', 'resolve with resolveSatelliteDate first'); } final safeDate = satelliteDate;` only when `snowCover` or `dailySatellite` is active (other overlays must not throw). Add `'bounds': kRomaniaRasterBounds` to the sources `gibsTrueColor`, `gibsSnowCover`, `gfwDisturbance`, `rainViewerRadar`, `waymarkedHiking` (not to the base rasters). Guard the radar block with the template being non-null if it is not already. In the provider (`:88`): `final satelliteDate = resolveSatelliteDate((ovMap['satelliteDate'] as String?) ?? 'default', DateTime.now().toUtc());`. Replace `_resolveRainViewerTemplate` (`:26-29`) options with `BaseOptions(connectTimeout: const Duration(seconds: 5), receiveTimeout: const Duration(seconds: 5))` and wrap the call in `try { … } on DioException catch (e) { debugPrint('RainViewer unavailable: $e'); return null; }`.
- [ ] Run → PASS. Also `flutter test test/util/region/proxy_style_rewriter_raster_test.dart test/provider/map_style_json_test.dart` (update the calls there that pass `satelliteDate: 'default'` to a real date).

### Task C3: sheet labels and the zoom hint

**Files:** Modify `components/map/map_layers_sheet.dart`, `components/map/satellite_zoom_hint.dart`; Tests `test/components/map/map_layers_sheet_test.dart`, `test/components/map/satellite_zoom_hint_test.dart`.

- [ ] **Test first (sheet):** with `snowCover` on and `satelliteDate: 'default'`, the dropdown shows „Ieri” selected and offers exactly 7 further entries; the first is the day before yesterday (compute from `DateTime.now().toUtc()` in the test). The toggle label is „Poză din satelit”.
- [ ] **Test first (hint):** `SatelliteZoomHint` shows `layers_zoom_hint` only when (`snowCover` or `dailySatellite` is on) **and** the camera zoom is > 10 (use `cameraFor(zoom: 12)` / `cameraFor(zoom: 9)` from the harness); tapping `layers_zoom_hint_action` calls `onZoomOut`.
- [ ] Run → FAIL.
- [ ] **Implement:** in the sheet (`:56-63`) generate `recentDates` from `i + 2` (day before yesterday … 8 days ago), because „Ieri” is now the `default` entry. `SatelliteZoomHint`: `ConsumerWidget`; reads the overlays map the same way the sheet does (`:64`), `ml.MapCamera.maybeOf(context)?.zoom`; renders a pill (surface, radius 12, elevation 2) with the text and a `TextButton`.
- [ ] Run → PASS.

### Task C4: toggle overlays without reloading the style

**Files:** Create `util/map/overlay_style_diff.dart`; Test `test/util/map/overlay_style_diff_test.dart`. E-C delivers only the pure helper and its test. The change in `components/base/trail_collection_map.dart` below is applied by the **orchestrator at Integration** (that file is E-A's during the parallel phase).

- [ ] **Test first** (`test/util/map/overlay_style_diff_test.dart`):

```dart
  test('same base, one overlay added → a diff, not a reload', () {
    final diff = overlayStyleDiff(oldJson: base, newJson: withSnow);
    expect(diff, isNotNull);
    expect(diff!.removeLayerIds, isEmpty);
    expect(diff.addSources.keys, ['gibsSnowCover']);
    expect(diff.addLayers.single['id'], 'gibsSnowCover');
    expect(diff.belowLayerId, 'labels');
  });
  test('overlay removed', () {
    final diff = overlayStyleDiff(oldJson: withSnow, newJson: base)!;
    expect(diff.removeLayerIds, ['gibsSnowCover']);
    expect(diff.removeSourceIds, ['gibsSnowCover']);
  });
  test('same overlay, new date → remove then add', () {
    final diff = overlayStyleDiff(oldJson: withSnow, newJson: withSnowOtherDate)!;
    expect(diff.removeLayerIds, ['gibsSnowCover']);
    expect(diff.addSources.keys, ['gibsSnowCover']);
  });
  test('a base-map change is not a diff', () {
    expect(overlayStyleDiff(oldJson: base, newJson: satelliteBase), isNull);
  });
```

- [ ] Run → FAIL.
- [ ] **Implement** `overlay_style_diff.dart`:

```dart
import 'dart:convert';

const bool kOverlayDiffEnabled = true;

const Set<String> kOverlayIds = <String>{
  'gibsTrueColor', 'gibsSnowCover', 'gfwDisturbance', 'rainViewerRadar', 'waymarkedHiking',
};

class OverlayStyleDiff {
  const OverlayStyleDiff({
    required this.removeLayerIds,
    required this.removeSourceIds,
    required this.addSources,
    required this.addLayers,
    required this.belowLayerId,
  });
  final List<String> removeLayerIds;
  final List<String> removeSourceIds;
  final Map<String, Map<String, dynamic>> addSources;
  final List<Map<String, dynamic>> addLayers;
  final String? belowLayerId;
}

/// Null when the two styles differ in anything but the overlay sources/layers.
OverlayStyleDiff? overlayStyleDiff({required String oldJson, required String newJson}) {
  final a = jsonDecode(oldJson) as Map<String, dynamic>;
  final b = jsonDecode(newJson) as Map<String, dynamic>;
  Map<String, dynamic> strip(Map<String, dynamic> s) => <String, dynamic>{
    ...s,
    'sources': <String, dynamic>{
      for (final e in (s['sources'] as Map<String, dynamic>).entries)
        if (!kOverlayIds.contains(e.key)) e.key: e.value,
    },
    'layers': <dynamic>[
      for (final l in s['layers'] as List<dynamic>)
        if (!kOverlayIds.contains((l as Map<String, dynamic>)['id'])) l,
    ],
  };
  if (jsonEncode(strip(a)) != jsonEncode(strip(b))) return null;

  Map<String, dynamic> overlaySources(Map<String, dynamic> s) => <String, dynamic>{
    for (final e in (s['sources'] as Map<String, dynamic>).entries)
      if (kOverlayIds.contains(e.key)) e.key: e.value,
  };
  final oldSrc = overlaySources(a);
  final newSrc = overlaySources(b);
  final changed = <String>{
    for (final id in <String>{...oldSrc.keys, ...newSrc.keys})
      if (jsonEncode(oldSrc[id]) != jsonEncode(newSrc[id])) id,
  };
  final layersB = (b['layers'] as List<dynamic>).cast<Map<String, dynamic>>();
  String? firstSymbol;
  for (final l in layersB) {
    if (l['type'] == 'symbol') { firstSymbol = l['id'] as String; break; }
  }
  return OverlayStyleDiff(
    removeLayerIds: [for (final id in changed) if (oldSrc.containsKey(id)) id],
    removeSourceIds: [for (final id in changed) if (oldSrc.containsKey(id)) id],
    addSources: {
      for (final id in changed)
        if (newSrc.containsKey(id)) id: newSrc[id] as Map<String, dynamic>,
    },
    addLayers: [for (final l in layersB) if (changed.contains(l['id']) && newSrc.containsKey(l['id'])) l],
    belowLayerId: firstSymbol,
  );
}
```

- [ ] Run → PASS.
- [ ] **Integration change (orchestrator)** in `trail_collection_map.dart:104-111`, `_swapStyle`: store the `ml.StyleController` received in `onStyleLoaded` (`:154-159`) in a field `_style`, then before `controller.setStyle(json)`:

```dart
      final style = _style;
      final diff = kOverlayDiffEnabled && style != null && _lastStyleJson != null
          ? overlayStyleDiff(oldJson: _lastStyleJson!, newJson: json)
          : null;
      if (diff != null) {
        _lastStyleJson = json;
        unawaited(_applyOverlayDiff(style!, diff, fallbackJson: json));
        return;
      }
```

  with

```dart
  Future<void> _applyOverlayDiff(ml.StyleController style, OverlayStyleDiff diff, {required String fallbackJson}) async {
    try {
      for (final id in diff.removeLayerIds) { await style.removeLayer(id); }
      for (final id in diff.removeSourceIds) { await style.removeSource(id); }
      for (final e in diff.addSources.entries) {
        await style.addSource(ml.RasterSource(
          id: e.key,
          tiles: (e.value['tiles'] as List).cast<String>(),
          tileSize: (e.value['tileSize'] as num).toInt(),
          maxZoom: (e.value['maxzoom'] as num).toDouble(),
          bounds: (e.value['bounds'] as List?)?.cast<num>().map((v) => v.toDouble()).toList() ??
              const <double>[-180, -85.051129, 180, 85.051129],
          attribution: e.value['attribution'] as String?,
        ));
      }
      for (final l in diff.addLayers) {
        await style.addLayer(
          ml.RasterStyleLayer(
            id: l['id'] as String,
            sourceId: l['source'] as String,
            paint: (l['paint'] as Map?)?.cast<String, Object>() ?? const <String, Object>{},
          ),
          belowLayerId: diff.belowLayerId,
        );
      }
    } catch (e) {
      debugPrint('overlay diff failed, reloading style: $e');
      _controller?.setStyle(fallbackJson);
    }
  }
```

  Signatures used (package cache on this machine: `/Users/grigoreursu/.ext-sdk/pub-cache/hosted/pub.dev/maplibre_platform_interface-0.3.7/lib/src/`): `RasterSource({required id, url, tiles, bounds, minZoom, maxZoom, tileSize, scheme, attribution, volatile})` in `style/sources/raster_source.dart:9-21`; `RasterStyleLayer` in `style/layers/raster_style_layer.dart` (same `id` / `sourceId` / `paint` shape as `LineStyleLayer`); `addLayer(StyleLayer layer, {String? belowLayerId, String? aboveLayerId, int? atIndex})` in `style_controller.dart:40-45`. If the type of `bounds` or `maxZoom` differs from the cast above, adapt the cast. Add a widget test next to the existing map tests that toggles one overlay and asserts `setStyle` was **not** called on the fake controller. If either platform fails in the simulator pass, set `kOverlayDiffEnabled = false` and report it.

---

## E-D — Trail page: author row, „Poți continua”, photo credits (R3, R9, R2)

Read first: `trail_panel.dart:100-170, 250-270, 395-570`; `page/trail_hero.dart:190-375`; `routes/photo_gallery_screen.dart`; `page/trail_getting_there_card.dart` (visual pattern); `services/journal/my_hikes_repository.dart:468` (`decodePolylineTrack`); `provider/trail/map_trail_search_provider.dart:170-214` (search call shape); `test/components/trail/trail_page_layout_test.dart:216-381`.

### Task D1: remove the author row

- [ ] **Test first:** in `trail_page_layout_test.dart` add, for a trail whose `expand.author` is set: `expect(find.textContaining('@curator@'), findsNothing);` (use the handle of the test fixture's author).
- [ ] Run → FAIL.
- [ ] Delete the block `if (trail.expand?.author != null) ...[ … ],` in `trail_panel.dart:403-428` (the `InkWell` with `ActorAvatar.fromActor` and the `@user@domain` text). Remove imports that become unused.
- [ ] Run → PASS.

### Task D2: connection ranking (pure)

**Files:** Create `app/lib/util/trail/trail_connections.dart`; Test `test/util/trail/trail_connections_test.dart`.

- [ ] **Test first**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/trail/trail_connections.dart';

ConnectionCandidate cand(String id, {required double startLat, required double startLon,
    required double endLat, required double endLon, String station = '',
    double? stationLat, double? stationLon}) => ConnectionCandidate(
  id: id, name: 'T $id', distanceM: 5000, durationS: 7200,
  startLat: startLat, startLon: startLon, endLat: endLat, endLon: endLon,
  trainAccessible: station.isNotEmpty, railStationName: station,
  railStationLat: stationLat, railStationLon: stationLon);

void main() {
  const endLat = 45.4000, endLon = 25.5000; // this trail ends here
  test('keeps trails that start or end within 1 km, nearest first', () {
    final r = rankConnections(selfId: 'self', endLat: endLat, endLon: endLon, candidates: [
      cand('far', startLat: 45.43, startLon: 25.5, endLat: 45.5, endLon: 25.5),   // ~3.3 km
      cand('near', startLat: 45.4030, startLon: 25.5, endLat: 45.45, endLon: 25.5), // ~330 m
      cand('rev', startLat: 45.46, startLon: 25.5, endLat: 45.4060, endLon: 25.5),  // end ~670 m
      cand('self', startLat: endLat, startLon: endLon, endLat: 45.3, endLon: 25.5),
    ]);
    expect(r.map((c) => c.candidate.id), ['near', 'rev']);
    expect(r.first.gapMeters, closeTo(334, 15));
    expect(r.last.reversed, isTrue);
  });
  test('a trail that reaches a station at its far end comes first', () {
    final r = rankConnections(selfId: 'self', endLat: endLat, endLon: endLon, candidates: [
      cand('near', startLat: 45.4030, startLon: 25.5, endLat: 45.45, endLon: 25.5),
      cand('gara', startLat: 45.4070, startLon: 25.5, endLat: 45.35, endLon: 25.54,
          station: 'Bușteni', stationLat: 45.352, stationLon: 25.541),
    ]);
    expect(r.first.candidate.id, 'gara');
    expect(r.first.reachesStation, isTrue);
  });
  test('a station at the joining end does not count', () {
    final r = rankConnections(selfId: 'self', endLat: endLat, endLon: endLon, candidates: [
      cand('x', startLat: 45.4030, startLon: 25.5, endLat: 45.45, endLon: 25.5,
          station: 'Sinaia', stationLat: 45.4035, stationLon: 25.5),
    ]);
    expect(r.single.reachesStation, isFalse);
  });
  test('at most three', () {
    final many = [for (var i = 0; i < 6; i++)
      cand('c$i', startLat: 45.4010 + i * 0.001, startLon: 25.5, endLat: 45.5, endLon: 25.5)];
    expect(rankConnections(selfId: 'self', endLat: endLat, endLon: endLon, candidates: many), hasLength(3));
  });
}
```

- [ ] Run → FAIL.
- [ ] **Implement**

```dart
import 'dart:math' as math;

const double kConnectionMaxGapM = 1000;
const double kConnectionStationRadiusM = 2200;
const int kConnectionMaxResults = 3;

class ConnectionCandidate {
  const ConnectionCandidate({
    required this.id, required this.name, required this.distanceM, required this.durationS,
    required this.startLat, required this.startLon, required this.endLat, required this.endLon,
    this.trainAccessible = false, this.railStationName = '',
    this.railStationLat, this.railStationLon,
  });
  final String id;
  final String name;
  final double distanceM;
  final double durationS;
  final double startLat, startLon, endLat, endLon;
  final bool trainAccessible;
  final String railStationName;
  final double? railStationLat, railStationLon;
}

class TrailConnection {
  const TrailConnection({required this.candidate, required this.gapMeters,
      required this.reversed, required this.reachesStation});
  final ConnectionCandidate candidate;
  final double gapMeters;
  /// True when the candidate's END is the joining point (it is walked backwards).
  final bool reversed;
  final bool reachesStation;
}

double _haversineM(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  final dLat = (lat2 - lat1) * math.pi / 180;
  final dLon = (lon2 - lon1) * math.pi / 180;
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180) * math.cos(lat2 * math.pi / 180) *
          math.sin(dLon / 2) * math.sin(dLon / 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}

List<TrailConnection> rankConnections({
  required String selfId,
  required double endLat,
  required double endLon,
  required List<ConnectionCandidate> candidates,
}) {
  final out = <TrailConnection>[];
  for (final c in candidates) {
    if (c.id == selfId) continue;
    final gapStart = _haversineM(endLat, endLon, c.startLat, c.startLon);
    final gapEnd = _haversineM(endLat, endLon, c.endLat, c.endLon);
    final reversed = gapEnd < gapStart;
    final gap = reversed ? gapEnd : gapStart;
    if (gap > kConnectionMaxGapM) continue;
    final farLat = reversed ? c.startLat : c.endLat;
    final farLon = reversed ? c.startLon : c.endLon;
    final sLat = c.railStationLat, sLon = c.railStationLon;
    final hasStation = c.trainAccessible && c.railStationName.isNotEmpty &&
        sLat != null && sLon != null && (sLat != 0 || sLon != 0);
    final reaches = hasStation &&
        _haversineM(farLat, farLon, sLat, sLon) <= kConnectionStationRadiusM &&
        _haversineM(endLat, endLon, sLat, sLon) > _haversineM(farLat, farLon, sLat, sLon);
    out.add(TrailConnection(candidate: c, gapMeters: gap, reversed: reversed, reachesStation: reaches));
  }
  out.sort((a, b) {
    if (a.reachesStation != b.reachesStation) return a.reachesStation ? -1 : 1;
    return a.gapMeters.compareTo(b.gapMeters);
  });
  return out.take(kConnectionMaxResults).toList();
}
```

- [ ] Run → PASS.

### Task D3: provider + card

**Files:** Create `provider/trail/trail_connections_provider.dart`; Modify `page/trail_connections_card.dart`, `trail_panel.dart`; Tests `test/components/trail/page/trail_connections_card_test.dart`, `trail_page_layout_test.dart`.

- [ ] **Test first (card):** override `trailConnectionsProvider` with two connections (one `reachesStation` with station „Bușteni”, one plain, gap 334 m). Expect: title „Poți continua”; text „Leagă-l cu T gara ca să ajungi la gara Bușteni”; text „Poți continua cu T near”; „începe la 330 m de capăt” (use the app's existing distance formatter and assert on its output for 334 m); tapping a row calls `context.push('/trail/<id>')` (assert with a `GoRouter` test harness as `nearby_trail_row_test.dart` does). With an empty list the card renders nothing (`find.byKey(ValueKey('trail-connections-title'))` → nothing).
- [ ] **Test first (layout):** in `trail_page_layout_test.dart` add `'trail-connections'` to the expected key order right after `'trail-getting-there'`, and make the test's mock adapter answer the new `/search/trails` POST with `{"hits": []}`.
- [ ] Run → FAIL.
- [ ] **Provider** (plain `FutureProvider.autoDispose.family<List<TrailConnection>, Trail>`):
  1. End point: `trail.expand?.gpx?.allPoints` last point; else `decodePolylineTrack(trail.polyline!, maxPoints: 80).last`; if neither → `[]`. Skip when the trail is unsynced (`showsServerSections` is false — the card is only mounted there).
  2. `api.post('/search/trails', data: {'q': '', 'options': {'filter': ['min_lat <= ${endLat + 0.02}', 'max_lat >= ${endLat - 0.02}', 'min_lon <= ${endLon + 0.03}', 'max_lon >= ${endLon - 0.03}'], 'attributesToRetrieve': [...defaultTrailSearchAttributes, 'polyline'], 'hitsPerPage': 30, 'page': 1}})` using the same `api` provider and error handling as `map_trail_search_provider.dart:197-214` (no `map` query parameter).
  3. For each hit map `h`: start = `h['lat']`, `h['lon']`; end = last point of `decodePolylineTrack(h['polyline'], maxPoints: 80)` (or the start when the polyline is empty); build `ConnectionCandidate` from `id`, `name`, `distance`, `duration`, `train_accessible`, `rail_station_name`, `rail_station_lat`, `rail_station_lon`.
  4. `return rankConnections(selfId: trail.id ?? '', endLat: …, endLon: …, candidates: …);` Any `DioException` → `[]` (the section is a suggestion, never an error state).
- [ ] **Card:** `ConsumerWidget`; `ref.watch(trailConnectionsProvider(trail))`; on data with a non-empty list render a card in the style of `TrailGettingThereCard` (same padding, radius, title style): title `trail_connections_title` (key `trail-connections-title`), then one `InkWell` row per connection: leading `Icons.alt_route` (plain) or `Icons.train_outlined` (station), first line `trail_connection_station(name, station)` or `trail_connection_plain(name)`, second line (labelSmall, grey) `trail_connection_gap(distance)` + ` · ` + the app's formatted distance and duration of the candidate. `onTap: () => context.push('/trail/${c.candidate.id}')`. Loading/error/empty → `SizedBox.shrink()`.
- [ ] **Slot** in `trail_panel.dart`, inside the first `if (showsServerSections) ...[` block right after the `trail-getting-there` subtree (`:498`): `KeyedSubtree(key: const ValueKey('trail-connections'), child: !isSkeleton ? TrailConnectionsCard(trail: trail) : const SizedBox.shrink()),`.
- [ ] Run `cd app && flutter test test/components/trail test/util/trail/trail_connections_test.dart` → PASS.

### Task D4: photo credits on the hero, in the gallery, on bundled photos

**Files:** Modify `page/trail_hero.dart`, `routes/photo_gallery_screen.dart`, `components/trail/photo_collage.dart`, `util/trail/curated_carpathian_photos.dart`, `trail_panel.dart:133-147, 260-265`; Tests `test/models/photo_credit_test.dart`, `test/components/trail/trail_hero_test.dart`.

- [ ] **Test first (model):** `photoCreditsFromJson(null)` → empty; a list with one map → one credit with all five fields; `creditForPhotoUrl('https://x/api/files/trails/abc/foto_munte_k3j2.jpg?thumb=1200x0', [PhotoCredit(file: 'foto_munte_k3j2.jpg', author: 'Ana', license: 'CC BY 4.0')])` → that credit; an unrelated URL → null; `licenseOrSource` returns the source name when the licence is empty.
- [ ] **Test first (hero):** (a) a trail with one web photo and a matching credit shows „Foto: Ana · CC BY 4.0” (key `trail-hero-credit`); tapping it calls the injected `urlLauncher` with the credit's `sourceUrl`. (b) a bundled photo shows „Foto: Novichok · CC BY-SA 3.0” for the Piatra Mare asset. (c) a web photo without a credit shows no credit chip.
- [ ] Run → FAIL.
- [ ] **Implement:**
  - `CuratedCarpathianPhoto` gains `required this.author` and `required this.sourceUrl`; fill the eight constants from `data/location_photos/manifest.json`:

| Asset | author | sourceUrl |
|---|---|---|
| `varful_piatra_mare.jpg` | Novichok | `https://commons.wikimedia.org/wiki/File:Masivul_Piatra_Mare_-_panoramio.jpg` |
| `postavarul.jpg` | Treteen | `https://commons.wikimedia.org/wiki/File:Cab.Postavaru.JPG` |
| `varful_ciucas.jpg` | Mlefter | `https://commons.wikimedia.org/wiki/File:Ciucas.jpg` |
| `piatra_craiului.jpg` | Horia Varlan | `https://commons.wikimedia.org/wiki/File:Evening_rays_over_Piatra_Craiului_Mountains.jpg` |
| `cascada_tamina.jpg` | Whitepixels | `https://commons.wikimedia.org/wiki/File:RO_BV_Canionul_Tamina.jpg` |
| `canionul_7_scari.jpg` | Nicu Farcaș | `https://commons.wikimedia.org/wiki/File:RO_BV_Canionul_Sapte_Scari.jpg` |
| `predeal_clabucet.jpg` | Gabriel | `https://commons.wikimedia.org/wiki/File:Mount_Post%C4%83varu,_Predeal.jpg` |
| `cabana_carpati.jpg` | Amorphisman | `https://commons.wikimedia.org/wiki/File:Cabana_Omu,_Varful_Omu.JPG` |

    The web mirror `web/src/lib/util/curated_carpathian_photos.ts` is E-G's.
  - `TrailHero`: new params `List<PhotoCredit> photoCredits = const []` and `Future<bool> Function(Uri)? urlLauncher` (default `launchUrl` with `LaunchMode.externalApplication`). Compute the credit of the photo currently shown: for a web photo `creditForPhotoUrl(url, photoCredits)`; for the bundled photo a `PhotoCredit(file: '', author: curated.author, license: curated.license, sourceUrl: curated.sourceUrl)`. Replace the caption container (`:351-372`) with one chip (same decoration), shown for both cases at `left: 12, bottom: 10` (the photo-count badge keeps bottom-right): text `l10n.photo_credit(credit.author, credit.licenseOrSource)`, `maxLines: 1`, ellipsis, max width 220, key `trail-hero-credit`, `onTap` → `urlLauncher(Uri.parse(credit.sourceUrl))` when the URL is non-empty.
  - `trail_panel.dart`: pass `photoCredits: trail.photoCredits` to `TrailHero` and, where `PhotoSource.network(url)` items are built for the gallery, pass the matching credit.
  - `PhotoSource` (`photo_collage.dart:187-192`): add `final PhotoCredit? credit;` as an optional named parameter on both constructors (`const PhotoSource.network(this.url, {this.credit})`, `const PhotoSource.local(this.localFile, {this.credit})`).
  - `photo_gallery_screen.dart` (`:62-76`): wrap each page in a `Stack` and, when `source.credit != null`, add a bottom-left chip with the same text and tap behaviour.
- [ ] Run `cd app && flutter analyze && flutter test test/models/photo_credit_test.dart test/components/trail` → PASS.

---

## E-E — Circuit in the app (R5) and the local train filter (R10)

Read first: `explore_quick_chips.dart`, `trail_stats_row.dart:14-95`, `nearby_trail_row.dart`, `util/trail/filter.dart:95-110`, `map_trail_search_provider.dart:230-265`, `map_cluster_search_provider.dart:255-265`.

- [ ] **Test first** `test/models/trail_filter_loop_test.dart`: `TrailFilter(...isLoop: true).toFilterText(...)` contains `is_loop = true`; with `false` it does not. `applyTrailFilter` keeps only trails with `isLoop == true` when the filter asks for loops.
- [ ] **Test first** (chips): `explore-chip-loop` exists with label „Circuit”; tapping toggles `filter.isLoop`.
- [ ] **Test first** (stats row): a trail with `isLoop: true` and no GPX shows the „Circuit” label; a trail with `isLoop: false` and a GPX whose ends are 50 m apart still shows „Circuit” (GPX fallback keeps working for local recordings).
- [ ] Run → FAIL.
- [ ] **Implement:**
  - `explore_quick_chips.dart`: a fifth `_QuickStadiumChip(key: const ValueKey('explore-chip-loop'), label: l10n.chip_loop, icon: Icons.loop, selected: filter?.isLoop ?? false, onTap: () => ref.read(trailFilterProvider(filterId).notifier).updateFilter((f) => f.copyWith(isLoop: !f.isLoop)))`, placed after „Cu trenul”.
  - `trail_stats_row.dart:78`: `final loop = trail.isLoop || _resolveIsLoop(gpx ?? trail.expand?.gpx, isLoopOverride);`.
  - `nearby_trail_row.dart`: append ` · ${l10n.chip_loop.toLowerCase()}` to the stats line when the row's trail has `isLoop`.
  - `util/trail/filter.dart` next to the rail check (`:104`): `if (filter.isLoop && !trail.isLoop) return false;`.
  - `map_cluster_search_provider.dart:262-263`: add `|| filter.isLoop` to the condition that forces the POST path.
  - `map_trail_search_provider.dart:236-262`: extend the `invalid_search_filter` retry so it also drops the `is_loop = true` clause and then keeps only hits with `isLoop` on the client (an empty list until the server is redeployed is correct).
- [ ] **R10 note for the Salvate tab:** `TrailEntity` stores no rail fields, so „Cu trenul” in Salvate → Descărcate can never match (ObjectBox change is out of scope here). In `components/saved/library_trail_list.dart` the bar is built by `TrailQuickFilterBar`; that file is not owned by this stream, so report this as a known gap (see Out of scope) and do not touch it.
- [ ] Run `cd app && flutter test test/models test/components/map/explore_quick_chips_test.dart test/util/trail test/provider/trail` → PASS.

---

## E-F — „Termină tura” (R8) and Romania bounds in navigation (R7)

Read first: `nav_exit_sheet.dart`, `nav_banner.dart:100-115, 300-375`, `navigation_screen.dart:2931-2933, 2963-3104, 3255-3290, 3394-3413, 3665-3698`; `test/routes/navigation_screen_safety_wiring_test.dart`, `navigation_screen_draft_gate_test.dart` (both read the source text of the screen; keep `_saveRecordedTrack`'s signature and keep exactly one call to `_notifyLockScreenFinished()`).

- [ ] **Test first** `nav_exit_sheet_test.dart`: with `canSave: true` the primary button (key `nav-exit-save`) reads „Termină tura” (locale `ro`) and still returns `NavExitChoice.saveTrack`.
- [ ] **Test first** `nav_banner_finish_test.dart`: pump `NavBanner` in the arrived state: (a) `hasSavableTrack: true` → a `FilledButton` with key `nav-finish-btn` and text „Termină tura”; tap calls `onSaveRecordedTrack`. (b) `hasSavableTrack: false` → the same button is still shown; tap calls the new `onLeaveNavigation`. (c) `savingTrack: true` → the button is disabled and shows the progress indicator it shows today.
- [ ] Run → FAIL.
- [ ] **Implement:**
  - `nav_exit_sheet.dart:142-160`: the primary label becomes `l10n.nav_finish_tour` (the key `nav_exit_save` stays in the arb files, unused).
  - `nav_banner.dart`: `NavBanner` and `_CompletionBannerContent` get `required VoidCallback onLeaveNavigation`. In `_CompletionBannerContent` (`:357-371`) the button is always built: `key: const ValueKey('nav-finish-btn')`, icon `Icons.flag`, label `localizations.nav_finish_tour`, `onPressed: savingTrack ? null : (hasSavableTrack ? onSaveRecordedTrack : onLeaveNavigation)`.
  - `navigation_screen.dart:3394-3413`: pass `onLeaveNavigation: () { _sessionPersistence.clear(); if (context.mounted) context.pop(); }` (the same two statements as `NavExitChoice.exit`, `:3686-3688`; do not add a call to `_notifyLockScreenFinished`).
  - `navigation_screen.dart:3277-3289` (`_mapOptions ??= ml.MapOptions(`): add `minZoom: kRomaniaMinZoom, maxBounds: romaniaCameraBounds(),`.
- [ ] Run `cd app && flutter analyze && flutter test test/components/navigation test/routes/navigation_screen_safety_wiring_test.dart test/routes/navigation_screen_draft_gate_test.dart` → PASS.

---

## E-G — Go and web

Read first: `db/util/polyline.go:40-120`, `db/util/distance.go`, `db/util/meilisearch.go:26-136`, `db/main.go:700-720`, `db/migrations/1792300000_add_env_hazards_and_rail_trails.go` + its test `db/migrations_env_rail_test.go` (pattern), `db/hooks/trails_test.go`.

### Task G1: migration `is_loop` + `photo_credits`

- [ ] **Test first** `db/migrations/1793500000_trail_loop_photo_credits_test.go` (same isolated-app setup as `1793300000_trail_groups_watch_test.go`): after up, `trails` has a bool field `is_loop` and a json field `photo_credits`; a trail saved before the migration with a polyline whose first and last points are 50 m apart has `is_loop = true` after up, one with ends 5 km apart has `false`; a trail **with a GPX file** whose stored polyline was the old 2-point simplification of a zig-zag (points 15 m off the straight line) has a polyline with more than 2 points after up (R14); a trail whose GPX file is missing keeps its old polyline and the migration does not fail; after down both fields are gone.
- [ ] Run `cd db && go test ./migrations -run LoopPhotoCredits -count=1` → FAIL.
- [ ] **Implement** up: add `&core.BoolField{Name: "is_loop"}` and `&core.JSONField{Name: "photo_credits", MaxSize: 20000}` (guarded with `GetByName(...) == nil` like the rail migration), `app.Save(col)`, then backfill. Each trail's geometry is recomputed from its GPX with the new 10 m tolerance of Task G2 (this is the fix for R14 on existing trails); when the file is missing the old polyline is kept and only `is_loop` is derived from it:

```go
	records, err := app.FindAllRecords("trails")
	if err != nil {
		return err
	}
	for _, r := range records {
		if r.GetString("gpx") != "" {
			if err := util.ApplyGeometryFields(app, r); err == nil {
				if err := app.UnsafeWithoutHooks().Save(r); err != nil {
					return err
				}
				continue
			} else {
				log.Printf("trail %s: geometry not recomputed (%v), keeping the stored polyline", r.Id, err)
			}
		}
		first, last, ok := util.PolylineEnds(r.GetString("polyline"))
		if !ok {
			continue
		}
		r.Set("is_loop", util.HaversineDistanceMeters(first[0], first[1], last[0], last[1]) <= util.LoopThresholdMeters)
		if err := app.UnsafeWithoutHooks().Save(r); err != nil {
			return err
		}
	}
```

  The migration reads every GPX once (about 1 600 small files, a few seconds at start). Log one summary line: recomputed / kept / failed.
  Down removes both fields. (Saving without hooks is correct: the Meili index is rebuilt by the version bump of Task G2.)
- [ ] Run → PASS.

### Task G2: compute on save, index, filter

- [ ] **Test first** in `db/hooks/trails_test.go`: saving a trail whose GPX starts and ends at the same point sets `is_loop = true`; a point-to-point GPX sets `false`; a client-sent `is_loop: true` on a point-to-point GPX is overwritten to `false`; an update **without** a GPX part that sends `is_loop: true` keeps the stored `false`. In `db/util` (new `polyline_tolerance_test.go`): a 1 km track that zig-zags 15 m to each side every 100 m keeps at least 10 points at `PolylineToleranceMeters` (it collapsed to 2 at 50 m), and no kept line is further than 10 m from any original point; a GPX with two segments whose ends are 400 m apart yields a polyline that contains **only the longer segment** (no connector), while two segments 20 m apart are both kept in order. In `db/search_index_settings_test.go`: `is_loop` is in `FilterableAttributes`; `SearchDocumentVersions["trails"] >= 6`; `documentFromTrailRecord` output contains `"is_loop"`. Unit test for `util.PolylineEnds` (empty string → `ok == false`; a two-point encoded polyline → both points within 1e-5).
- [ ] Run `cd db && go test ./util ./hooks -count=1 && go test . -run SearchIndexSettings -count=1` → FAIL.
- [ ] **Implement:**
  - `db/util/polyline.go` (R14): `const PolylineToleranceMeters = 10.0` and `const PolylineMaxJoinGapMeters = 300.0`; replace `SimplifyLatLonMeters(seg, 50.0)` (`:76`) with `SimplifyLatLonMeters(seg, PolylineToleranceMeters)`. Before the loop over `streamed.TrackSegments`, drop connectors that are not real: walk the segments in order and start a new *chain* whenever the gap from the previous segment's last point to this segment's first point is over `PolylineMaxJoinGapMeters`; encode only the chain with the greatest summed length (bounds stay computed from all points). A single-segment GPX is unaffected.
  - `db/hooks/trails.go` `PrepareTrailBeforeSaveHandler` (`:29-35`): add an `else` branch for updates without a new GPX: `if !e.Record.IsNew() { e.Record.Set("is_loop", e.Record.Original().GetBool("is_loop")) }`, so the flag can only come from geometry.
  - `db/util/polyline.go`: `const LoopThresholdMeters = 200.0`; add `IsLoop bool` to `TrailGeometry`; in `ComputeTrailGeometry` remember the first and the last streamed track point (the loop that already feeds the bounding box) and set `geometry.IsLoop = pointCount >= 2 && HaversineDistanceMeters(firstLat, firstLon, lastLat, lastLon) <= LoopThresholdMeters`; in `ApplyGeometryFields` add `r.Set("is_loop", geometry.IsLoop)`. Add:

```go
// PolylineEnds returns the first and the last point of an encoded polyline,
// in the same coordinate order ComputeTrailGeometry encodes them in.
// ok is false for an empty or malformed string or a single point.
func PolylineEnds(encoded string) (first [2]float64, last [2]float64, ok bool) {
	if encoded == "" {
		return first, last, false
	}
	coords, _, err := polyline.DecodeCoords([]byte(encoded))
	if err != nil || len(coords) < 2 {
		return first, last, false
	}
	a, b := coords[0], coords[len(coords)-1]
	if len(a) < 2 || len(b) < 2 {
		return first, last, false
	}
	return [2]float64{a[0], a[1]}, [2]float64{b[0], b[1]}, true
}
```

    `polyline` is `github.com/twpayne/go-polyline`, already imported in this file (`:8`, used by `polyline.EncodeCoords` at `:81`). Read `:60-81` to see whether the encoder is fed `{lat, lon}` or `{lon, lat}` pairs: the migration backfill of Task G1 calls `HaversineDistanceMeters(first[0], first[1], last[0], last[1])`, which expects latitude first; swap the indexes there if the encoder stores longitude first.
  - `db/util/meilisearch.go`: `"is_loop": r.GetBool("is_loop"),` next to `is_water_gorge` (`:131`); `"trails": 6,` with the comment line `// 6 adds is_loop.` (`:26-31`).
  - `db/main.go` `searchIndexSettings()["trails"].FilterableAttributes` += `"is_loop"`.
- [ ] Run → PASS; then `cd db && go vet ./...`.

### Task G3: web parity

- [ ] **Author row (R3):** delete the block `{#if trail.expand?.author} <p class="mt-3 mb-3"> … </p> {/if}` in `web/src/lib/components/trail/trail_info_panel.svelte:730-744`. Run `cd web && npm run check`.
- [ ] **Photo credit (R2):** `web/src/lib/models/trail.ts`: add `photo_credits?: { file: string; author: string; license: string; source_name: string; source_url: string }[];` to the trail type and constructor (same places as `rail_station_name`, `:58-62, 315, 375-377, 419-421`). In `trail_info_panel.svelte`, under the photo gallery, render one line per credit: `Foto: <a href={c.source_url} rel="noopener nofollow" target="_blank">{c.author}</a> · {c.license || c.source_name}` (i18n key `photo-credit` in `en.json` "Photo" / `ro.json` „Foto”). Add `author` + `sourceUrl` to `web/src/lib/util/curated_carpathian_photos.ts` with the same eight values as the table in Task D4 and extend `curated_carpathian_photos.test.ts` to assert every entry has a non-empty author.
- [ ] **Romania lock (R7):** `map_with_elevation_maplibre.svelte:1240-1277`: add to `finalMapOptions` **before** the `...mapOptions` spread: `minZoom: 5, maxBounds: [[16.0, 39.5], [34.0, 52.5]] as [[number, number], [number, number]],`. Keep the exact source text `map = new M.Map(` (pinned by `web/src/lib/util/bundle_split_guards.test.ts:54`).
- [ ] **Salvamont size (R6):** `salvamont-layer.ts:231-262`: bases `minzoom: 9`, `icon-size` `["interpolate", ["linear"], ["zoom"], 9, 0.2, 12, 0.28, 15, 0.34]`; refuges `minzoom: 11`, `icon-size` from 0.2 at z11 to 0.3 at z14. Update the expectations in `salvamont_layer.test.ts`.
- [ ] **Circuit (R5):** `trail_store.ts:898-913`: next to the `trainAccessible` clause add `isLoop === true ? " AND is_loop = true" : ""`, map `is_loop: h.is_loop` from hits (`:745-747`); `trail_search_bar.svelte:649-658`: a chip „Circuit” next to „Cu trenul” (i18n `loop-trail` → "Loop" / „Circuit”). Extend `web/src/lib/stores/trail_rail_filter.test.ts` with one case for the loop clause.
- [ ] **Selected trail not hidden by its card, with end markers (R14):** in `map_with_elevation_maplibre.svelte` the selection fit is the `map.fitBounds(` call at `:614` (and `:720` for the general fit). When the map list shows a selected-trail card, pass `padding: { top: 120, bottom: 280, left: 60, right: 60 }` (the card is about 190 px tall plus the tab bar); keep the existing padding for the other callers. Where the selected trail's line source is built from `decodePolyline(t.polyline, 5)` (`:330-348`), add two `maplibregl.Marker`s (a 16 px green dot at the first coordinate, a dark dot with a flag glyph at the last) that are removed when the selection is cleared; reuse the marker element helper the trail page uses for its start/finish pins if one exists in this component (search for `flag-checkered`).
- [ ] **Lines (R12):** `map_with_elevation_maplibre.svelte:569, 576`: `"line-width": 9` → `7`, `5` → `4`; `:923` hover width `7` → `6`; `:938` → `4`. Arrows already exist (`:584`).
- [ ] Run `cd web && npx vitest run src/lib/vendor/maplibre-layer-manager/salvamont_layer.test.ts src/lib/stores/trail_rail_filter.test.ts src/lib/util/curated_carpathian_photos.test.ts src/lib/util/bundle_split_guards.test.ts && npm run check` → PASS.

---

## E-H — Data scripts (R2, R4, R5, R10)

Read first: `scripts/extract_romania_osm_trails.py:30-40, 380-550`, `scripts/import_trails_pocketbase.py:100-165, 195-330`, `scripts/enrich_trail_photos_commons.py` (whole file), the three test files. Tests run with `PYTHONPATH=scripts python3 -m unittest scripts/<file>.py -v`. No script in this stream is run against a real server by Antigravity.

### Task H1: the extractor drops multi-day routes

- [ ] **Test first** in `scripts/test_extract_romania_osm_trails.py`: build a synthetic straight segment of 60 km (no DEM) and call `build_trail_record` the way the existing gorge test does (`:51`): expect `None`. A 10 km segment still returns a record whose `duration` is `9000` (10 000 / 4000 h).
- [ ] Run → FAIL.
- [ ] **Implement** (`:35-38` and after `duration_s` at `:460`):

```python
MAX_DAY_HIKE_SECONDS = 12 * 3600  # DE-3: longer routes are multi-day and are not imported
```

```python
    if duration_s > MAX_DAY_HIKE_SECONDS:
        return None
```

- [ ] Run → PASS.

### Task H1b: join route pieces at either end and drop unjoinable fragments (R14)

**Files:** Modify `scripts/extract_romania_osm_trails.py` (`stitch_ways`, `:203-253`, and its caller in `build_trail_record`, `:396-401`); Test `scripts/test_extract_romania_osm_trails.py`.

- [ ] **Test first** (coordinates are `(lon, lat)` tuples, as in this script):

```python
class StitchWays(unittest.TestCase):
    A = [(24.6860, 45.6084), (24.6800, 45.6075), (24.6700, 45.6060)]   # main piece, west-bound
    B = [(24.6855, 45.6086), (24.6862, 45.6087), (24.6860, 45.6084)]   # ends where A starts

    def test_a_piece_that_ends_at_the_current_start_is_prepended(self):
        # A is already two ways long, so the old single-way shortcut does not apply.
        segs = stitch_ways([self.A[:2], self.A[1:], self.B])
        self.assertEqual(len(segs), 1)
        self.assertEqual(segs[0][0], self.B[0])
        self.assertEqual(segs[0][-1], self.A[-1])

    def test_a_reversed_piece_at_the_start_is_prepended_reversed(self):
        segs = stitch_ways([self.A[:2], self.A[1:], list(reversed(self.B))])
        self.assertEqual(len(segs), 1)
        self.assertEqual(segs[0][0], self.B[0])

    def test_pieces_given_out_of_order_are_merged_in_a_second_pass(self):
        c = [(24.6700, 45.6060), (24.6600, 45.6050)]
        segs = stitch_ways([self.A[:2], c, self.A[1:]])
        self.assertEqual(len(segs), 1)
        self.assertEqual(segs[0][-1], c[-1])

    def test_a_far_fragment_is_dropped_when_the_main_part_is_most_of_the_route(self):
        far = [(24.7500, 45.6500), (24.7502, 45.6501)]                  # ~6 km away, ~20 m long
        kept = keep_main_chain(stitch_ways([self.A, far]))
        self.assertEqual(kept, [self.A])

    def test_two_far_halves_are_rejected(self):
        other = [(24.7500, 45.6500), (24.7400, 45.6490), (24.7300, 45.6480)]
        self.assertIsNone(keep_main_chain(stitch_ways([self.A, other])))
```

- [ ] Run → FAIL.
- [ ] **Implement:**
  1. In `stitch_ways`, attach a new way to the **start** of the current segment for every segment, not only for a single-way one: delete the `single_way_segment` flag and, after the two tail checks, add `d_start_end <= STITCH_GAP_METERS` → `cur[:0] = pts[:-1] if d_start_end < 1.0 else pts` (prepend as is) and `d_start_start <= STITCH_GAP_METERS` → prepend `reversed(pts)` the same way.
  2. After the loop, a merge pass: repeat until nothing changes: for every pair of segments, if any of the four end combinations is within `STITCH_GAP_METERS`, join them (reversing one when needed) into a single segment.
  3. New function:

```python
MAX_SEGMENT_GAP_METERS = 300.0   # DE-12
MIN_MAIN_CHAIN_SHARE = 0.7


def keep_main_chain(segments):
    """Order the pieces into chains of pieces at most MAX_SEGMENT_GAP_METERS apart.

    Returns the longest chain when it carries at least MIN_MAIN_CHAIN_SHARE of the
    total length, else None (the relation is too broken to draw as one trail).
    """
    if len(segments) <= 1:
        return segments
    remaining = [list(s) for s in segments]
    chains = []
    while remaining:
        chain = [remaining.pop(0)]
        grew = True
        while grew:
            grew = False
            tail = chain[-1][-1]
            head = chain[0][0]
            for i, seg in enumerate(remaining):
                if haversine_meters(tail[0], tail[1], seg[0][0], seg[0][1]) <= MAX_SEGMENT_GAP_METERS:
                    chain.append(remaining.pop(i))
                elif haversine_meters(tail[0], tail[1], seg[-1][0], seg[-1][1]) <= MAX_SEGMENT_GAP_METERS:
                    chain.append(list(reversed(remaining.pop(i))))
                elif haversine_meters(head[0], head[1], seg[-1][0], seg[-1][1]) <= MAX_SEGMENT_GAP_METERS:
                    chain.insert(0, remaining.pop(i))
                elif haversine_meters(head[0], head[1], seg[0][0], seg[0][1]) <= MAX_SEGMENT_GAP_METERS:
                    chain.insert(0, list(reversed(remaining.pop(i))))
                else:
                    continue
                grew = True
                break
        chains.append(chain)
    lengths = [sum(segment_distance(seg) for seg in chain) for chain in chains]
    total = sum(lengths)
    best = max(range(len(chains)), key=lengths.__getitem__)
    if total <= 0 or lengths[best] / total < MIN_MAIN_CHAIN_SHARE:
        return None
    return chains[best]
```

     Confirm the argument order of `haversine_meters` at its definition (the existing calls in `stitch_ways` pass `(point[0], point[1], other[0], other[1])`; keep the same order).
  4. In `build_trail_record`, right after the segments are stitched and before `downsample_segment` (`:396`): `raw_segments = keep_main_chain(raw_segments)`; `if raw_segments is None: return None`. Count both outcomes in the extractor's end-of-run summary (`fragments dropped: N`, `relations rejected as broken: M`).
- [ ] Run → PASS. The existing rail and gorge tests must stay green.

### Task H2: unpublish script

**Files:** Create `scripts/unpublish_long_trails.py`, `scripts/test_unpublish_long_trails.py`.

- [ ] **Test first**

```python
import unittest
from unpublish_long_trails import select_long_trails

class SelectLongTrails(unittest.TestCase):
    def test_only_public_imported_trails_over_the_cap(self):
        rows = [
            {"id": "a", "duration": 61392, "public": True, "description": "x osm:relation:1"},
            {"id": "b", "duration": 43200, "public": True, "description": "x osm:relation:2"},
            {"id": "c", "duration": 90000, "public": False, "description": "x osm:relation:3"},
            {"id": "d", "duration": 90000, "public": True, "description": "a user's own trek"},
        ]
        self.assertEqual([r["id"] for r in select_long_trails(rows, 43200)], ["a"])
```

- [ ] Run → FAIL.
- [ ] **Implement:** `select_long_trails(rows, max_seconds)` returns rows with `public` true, `duration > max_seconds` and `osm:relation:` in the description (user uploads are never touched). `main()`: args `--pb-url` (default `http://127.0.0.1:8090`), `--secret-file` (required), `--max-hours` (default 12), `--apply` (without it the script only prints `id | name | hours`). Reuse `ensure_curator_account` and the HTTP helper from `import_trails_pocketbase.py` (import them; do not copy). List with `GET /api/collections/trails/records?perPage=500&page=N&fields=id,name,duration,public,description&filter=(duration>{max}&&public=true)`; with `--apply`, `PATCH /api/collections/trails/records/{id}` body `{"public": false}`; print a final count and the ids to a file `unpublished_<UTC date>.txt` in the current directory so the change can be reverted.
- [ ] Run → PASS.

### Task H3: photos from more sources, with stored credits

- [ ] **Test first** in `scripts/test_enrich_trail_photos_commons.py`:
  - `build_credit(filename="abc_k3.jpg", author="Ana <b>Pop</b>", license="CC BY 4.0", source_name="Wikimedia Commons", source_url="https://commons.wikimedia.org/wiki/File:X.jpg")` → dict with the five keys, HTML stripped from the author (`"Ana Pop"`), author cut to 80 chars.
  - `new_photo_filename(before=["a.jpg"], after=["a.jpg", "munte_x9.jpg"])` → `"munte_x9.jpg"`; no new file → `None`.
  - `parse_manual_manifest(lines)` for two JSONL lines: one valid `{"trail_id": "abc", "image": "https://…/p.jpg", "author": "Ion", "source_name": "Carpati.org", "source_url": "https://…", "permission": "written-permission"}` and one with `"permission": "unknown"` → with `allow_unlicensed=False` only the first is returned and the second is reported in the skipped list; with `True` both. A line missing `author` or `source_url` raises `ValueError` naming the line number.
  - `openverse_pick(results)` picks the first result whose `license` is not NC/ND (reuse `is_free_license`), width ≥ 1000, and returns `author` = `creator`, `source_url` = `foreign_landing_url`, `license` like `"CC BY-SA 2.0"` (`"CC " + license.upper() + " " + license_version`).
- [ ] Run → FAIL.
- [ ] **Implement:**
  - `PERMISSIONS = {"cc", "public-domain", "written-permission", "own", "unknown"}`.
  - `build_credit`, `new_photo_filename`, `parse_manual_manifest`, `openverse_pick` as tested.
  - `openverse_search_photo(name: str) -> dict | None`: `GET https://api.openverse.org/v1/images/?q=<name>&license_type=commercial,modification&page_size=10` with a generic `User-Agent: trail-photo-enricher/1.0` and a 20 s timeout; no API key; sleep 1 s between calls. Used only when the curated match and the Commons geosearch both return nothing.
  - `commons_geosearch_photo(lat, lon, radius_m=…)`: pass the CLI value `--radius-m` (default **4000**, was a fixed 10 000) so the photo is from the trail's area, not from a town 10 km away.
  - After `upload_trail_photo_pocketbase(...)` returns the updated record: `stored = new_photo_filename(before=trail["photos"], after=record["photos"])`; then `PATCH` the same record with `{"photo_credits": existing_credits + [build_credit(stored, …)]}` (read `photo_credits` in `fetch_trails_needing_photos` by adding it to `fields=`).
  - New args: `--manifest-extra PATH` (default `data/trail_photos/manifest.jsonl`), `--allow-unlicensed`, `--radius-m`, `--skip-openverse`. Manual manifest entries are processed first and are applied even to trails that already have photos (the owner chose them); `image` may be a URL or a path relative to the manifest. `trail_id` or `osm_relation` (matched against `osm:relation:<n>` in the description) identifies the trail.
  - `--dry-run` prints, for every trail, `trail id | name | source | author | licence/permission | URL` and uploads nothing.
- [ ] `data/trail_photos/README.md`: the JSONL format, the five `permission` values and one sentence each on what they mean; „`unknown` = you have not asked the author; uploaded only with `--allow-unlicensed`”.
- [ ] Run all three script test files → PASS.

---

## E-I — Bluetooth permission at start (R13)

Read first: `services/ble/ble_mesh_engine.dart:288-336` (`checkPermissions`, `requestPermissions`), `services/sos/sos_controller.dart:33` (`bleMeshEngineProvider`), `provider/foreground_position_stream_provider.dart:290-305` (the location prompt), `components/base/wanderer_layout.dart` (shell `initState`).

- [ ] **Test first** `test/actions/request_bluetooth_at_start_test.dart` (the action takes injectable functions so no platform channel is needed):

```dart
  test('asks once the location prompt has been answered', () async {
    var asked = 0;
    final locationStates = [LocationPermission.denied, LocationPermission.denied, LocationPermission.whileInUse];
    await runBluetoothStartPrompt(
      checkLocation: () async => locationStates.removeAt(0),
      checkBluetooth: () async => false,
      requestBluetooth: () async { asked++; return true; },
      pollInterval: Duration.zero,
      maxWait: const Duration(seconds: 20),
    );
    expect(asked, 1);
  });
  test('does not ask when Bluetooth is already granted', () async {
    var asked = 0;
    await runBluetoothStartPrompt(
      checkLocation: () async => LocationPermission.always,
      checkBluetooth: () async => true,
      requestBluetooth: () async { asked++; return true; },
      pollInterval: Duration.zero,
      maxWait: const Duration(seconds: 20),
    );
    expect(asked, 0);
  });
  test('asks anyway after the maximum wait', () async {
    var asked = 0;
    await runBluetoothStartPrompt(
      checkLocation: () async => LocationPermission.denied,
      checkBluetooth: () async => false,
      requestBluetooth: () async { asked++; return false; },
      pollInterval: const Duration(milliseconds: 1),
      maxWait: const Duration(milliseconds: 5),
    );
    expect(asked, 1);
  });
```

- [ ] Run → FAIL.
- [ ] **Implement** `actions/request_bluetooth_at_start.dart`:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:wanderer/services/sos/sos_controller.dart' show bleMeshEngineProvider;

bool _askedThisStart = false;

/// Two OS dialogs must never overlap: wait until the location prompt is
/// answered (or [maxWait]), then ask for Bluetooth if it is not granted yet.
Future<void> runBluetoothStartPrompt({
  required Future<LocationPermission> Function() checkLocation,
  required Future<bool> Function() checkBluetooth,
  required Future<bool> Function() requestBluetooth,
  Duration pollInterval = const Duration(seconds: 1),
  Duration maxWait = const Duration(seconds: 20),
}) async {
  final deadline = DateTime.now().add(maxWait);
  while (await checkLocation() == LocationPermission.denied &&
      DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(pollInterval);
  }
  if (await checkBluetooth()) return;
  await requestBluetooth();
}

Future<void> requestBluetoothAtStart(WidgetRef ref) async {
  if (_askedThisStart) return;
  _askedThisStart = true;
  final engine = ref.read(bleMeshEngineProvider);
  await runBluetoothStartPrompt(
    checkLocation: Geolocator.checkPermission,
    checkBluetooth: engine.checkPermissions,
    requestBluetooth: engine.requestPermissions,
  );
}
```

- [ ] In `wanderer_layout.dart` `initState` (convert to `ConsumerStatefulWidget` only if it is not one already), inside a post-frame callback: `unawaited(requestBluetoothAtStart(ref));`. The shell is shown only after Welcome/consent, so the prompt never covers the first-run screens.
- [ ] Run `cd app && flutter analyze && flutter test test/actions/request_bluetooth_at_start_test.dart test/components/base` → PASS.

---

## Integration (orchestrator, after all nine streams)

- [ ] Apply the **Task C4 integration change** to `trail_collection_map.dart` (overlay diff instead of `setStyle`), then continue.
- [ ] `cd app && flutter gen-l10n && dart run build_runner build --delete-conflicting-outputs && flutter analyze` (0 issues) `&& flutter test`; compare with the Step 0.1 baseline (only the known flaky tests of Wave C may differ).
- [ ] `grep -rn "isRo ?" app/lib/components/map app/lib/components/trail/page app/lib/components/navigation/nav_banner.dart app/lib/components/navigation/nav_exit_sheet.dart` → no new hits compared with `git stash`-free `git diff` (only pre-existing ones).
- [ ] `grep -rn "/default/default/\|satelliteDate: 'default'" app/lib` → nothing.
- [ ] `cd db && go vet ./... && go test ./util ./hooks ./migrations -count=1 && go test . -run "SearchIndexSettings|EnvRail" -count=1`.
- [ ] `cd web && npx vitest run && npm run check` (known flaky files of Wave C excepted).
- [ ] `PYTHONPATH=scripts python3 -m unittest scripts/test_extract_romania_osm_trails.py scripts/test_enrich_trail_photos_commons.py scripts/test_unpublish_long_trails.py -v`.
- [ ] **Simulator pass (iOS and Android):**
  1. Cold start as a guest: after the location dialog, the Bluetooth dialog appears once; a second cold start shows none (R13).
  2. Explore: the + / − pill is on the left under the scale bar; three taps on + go from the country view (z 6.5) to z 12.5; one double-tap zooms two levels on iOS (one on Android); nothing overlaps the selected-trail card on a small phone (iPhone SE size / 360 dp wide) (R1).
  3. Pan and zoom out as far as possible: the map stops around Romania and cannot reach Budapest/Sofia centre on Android; on iOS the screen never leaves the padded box and the map does not jump or go blank at zoom 5. If iOS misbehaves, raise `kRomaniaMinZoom` to 5.5 and report it (R7).
  4. Salvamont badges are small, absent below zoom 9, tappable from zoom 9 (bases) and 11 (refuges); the sheet still opens (R6).
  5. Tap a trail in Explore: thin blue line, soft white edge, white arrows along it from zoom 10; deselect removes the line; switching the base map keeps the line (R12).
  6. Straturi: turn on „Zăpadă” and „Poză din satelit” at zoom 7: imagery of yesterday appears within ~2 s and the rest of the map does not flash or reload; the date list starts with „Ieri”; zoom to 13 → the hint „Straturile din satelit se văd bine doar de departe” with „Micșorează” (R11). Turn „Radar ploaie” on with the network throttled: other toggles still respond.
  7. Trail page of an imported trail: no author row; with the test server re-imported (or a fixture), „Poți continua” lists nearby trails and a row opens that trail; a photo shows „Foto: … · …” and the tap opens the source (R3, R9, R2).
  8. Navigation: the X opens „Termini tura?” with the primary „Termină tura”; at the last maneuver the banner shows „Termină tura”; it opens „Tura gata” (R8).
  9. „Circuit” chip: no error before the server is redeployed (empty list), loop trails after (R5).
  10. Against a local server with the migration applied: select „Transfăgărășan – Fereastra Zmeilor” at zoom 15; the line follows the path on the base map within a few metres, has a green dot at the start and a flag at the end, and both are visible above the card (R14).
- [ ] Report per stream (files, tests pass/fail, skipped items, the two fallbacks if used: `kOverlayDiffEnabled`, `kRomaniaMinZoom`). **Stop for review.**

## Data run (owner, or Claude on request — never Antigravity)

Do not start before Wave E2 stream F-F is merged and verified.

> **STOP (added 2026-11-20 after verification): do not start this Data run yet.** The verification found three defects in the scripts and the server geometry code (photos replaced instead of appended, routes written end-to-start, wrong Circuit flags). They are fixed by stream F-F of `2026-11-20-wave-e2-fixes-sos-wind.md`; run the steps below only after that stream is merged and verified. **Update after the Wave E2 verification:** the three blockers are fixed, but two script defects remain (route direction near towns, revert list overwritten on a same-day re-run); they are fixed by stream G-D of `2026-11-20-wave-e3-small-fixes.md`. Start the Data run only after that wave is verified too.

These steps change production data. Do them in this order, after the code is deployed.

1. **Backup + deploy `db`** (migration `1793500000` adds the two fields, recomputes every polyline at 10 m and backfills `is_loop`; Meili document version 6 rebuilds the index at start). Check: `curl -s -X POST https://trasee.skillfy.ro/api/v1/search/trails -H 'content-type: application/json' --data-raw '{"q":"","options":{"filter":["is_loop = true"],"limit":0}}'` returns a non-zero `estimatedTotalHits` and no `invalid_search_filter`.
2. **Re-extract** on the machine that has `romania-latest.osm.pbf` and the DEM: `python3 scripts/extract_romania_osm_trails.py --pbf <pbf> --out-dir <bundle> --dem-dir <dem>` (now without routes over 12 h).
3. **Re-import with updates** (this is the fix for „Cu trenul”, R10, and for stale durations): `python3 scripts/import_trails_pocketbase.py --pb-url http://127.0.0.1:8090 --bundle-dir <bundle> --secret-file <curator secret file> --update-existing`. Pass `--secret-file` explicitly: the script's default still points at the old `/var/www/maps.skillfy.ro/` path. It also re-uploads every GPX, so pieces joined in the wrong order (R14) are replaced. Check: trail `am9qd3mslzxpuco` no longer has a 2.7 km straight line across the map; the `train_accessible = true` search now returns hits with a `rail_station_name`; check three trails you know: the start is at the end named first, and the duration matches `distance / 4 km/h + climb / 600 m/h`.
4. **Unpublish multi-day routes (R4):** `python3 scripts/unpublish_long_trails.py --secret-file <file>` (prints the list, 64 expected), read it, then add `--apply`. Check: `duration > 43200` returns 0 public hits. To undo, set `public = true` for the ids in `unpublished_<date>.txt`.
5. **Photos (R2):** `python3 scripts/enrich_trail_photos_commons.py --base-url http://127.0.0.1:8090 --dry-run --limit 30`, look at the printed sources, then run without `--dry-run` (add `--secret-file`). Photos from forums or other sites: add lines to `data/trail_photos/manifest.jsonl` and run again; entries marked `unknown` need `--allow-unlicensed`.
6. Open the app: „Cu trenul” chip lists trails, the train sheet opens, „Poți continua” mentions stations, cards show real photos.

## Out of scope / deferred (with reason)

- **Drawing the full GPX instead of the polyline on Explore:** not needed at 10 m tolerance (OSM nodes are about 19 m apart on these routes); revisit only if lines still look off after the Data run.
- **Splitting long routes into day stages** (Via Transilvanica, Via Valahia): needs stage data and a new model; DE-3 only hides them.
- **Stitching two trails into one GPX / navigating a linked route:** the suggestion opens the next trail's page; joining tracks through the route planner (`seedSegmentPolylines`) is a separate feature.
- **Trails that pass near the end without starting or ending there** (junctions mid-route): needs an indexed geometry search; the bbox + endpoints rule covers the common case.
- **„Cu trenul” inside Salvate → Descărcate:** `TrailEntity` stores no rail fields, so the local filter never matches; fixing it is an ObjectBox model change (hide the chip there or add the fields in a later wave).
- **Timetable links** (`mersultrenurilor.infofer.ro/ro-RO/Statie/<Name>`): OSM station names do not always match Infofer slugs; verify a sample after the Data run and switch to the generic home page if many fail (DD-1.11 already allows it).
- **Sharper „today” imagery:** VIIRS is 375 m per pixel and the same-day pass over Romania is published in the afternoon; a high-resolution daily source would be a paid service.
- **Zoom buttons in navigation** (DE-1) and **web zoom step** (the web control keeps MapLibre's default).
- **Automatic scraping of forums for photos:** not built; forum photos enter only through the manual manifest, with the permission recorded (DE-9).
