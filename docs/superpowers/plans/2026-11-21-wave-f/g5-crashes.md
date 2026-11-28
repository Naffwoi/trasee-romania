# Wave F — G5 Crashes, freezes, crash log, mock id — detailed steps

Back to the main plan: [../2026-11-21-wave-f-field-test-fixes.md](../2026-11-21-wave-f-field-test-fixes.md) · shared names: [00-contracts.md](00-contracts.md) (contract C-7 is produced here).

> **Read [02-amendments.md](02-amendments.md) first.** It settles the conflicts between the stream files and overrides this file where they differ.

This stream stops the MapLibre native abort that killed the owner's iPhone 10 times on 2026-11-21 (T5), breaks the relaunch crash loops (T5, T12), makes coming back to a running navigation cheap (T12), records every Dart error, every skipped bad camera and every lifecycle change in an on-device crash log that can be shared from „Despre” (DF-6), moves the two heaviest synchronous jobs (terrain raster render, DEM image decode) off the UI isolate, and stops the 404 storm for `mock-trail-id` (T8). Tasks: **E1a** (crash log core, needed by E0), **E0**, **E0b**, **E4**, **E2**, **E5**, **E1b** (Despre row), **E3** (platform-view finding; mostly notes).

## Corrections to the main plan

1. **How the iOS abort really happens (T5, E0).** In MapLibre iOS 6.29.0 (the version `maplibre_ios 0.3.7` resolves to: `app/ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved` → `maplibre-gl-native-distribution 6.29.0`) a NaN centre does **not** throw at `LatLng` directly. `-[MLNMapView cameraOptionsObjectForAnimatingToCamera:edgePadding:]` skips the centre when `CLLocationCoordinate2DIsValid` is false, then recomputes zoom with `MLNZoomLevelForAltitude(camera.altitude, camera.pitch, camera.centerCoordinate.latitude, self.frame.size)`, which is `log2(cos(lat)…)` → NaN for a NaN/±∞ latitude or a NaN pitch. `Transform::easeTo` (`src/mln/map/transform.cpp:120`) calls `state.constrainCameraAndZoomToBounds(camera, zoom)` **before** its own `isnan(zoom)` guard (`:133`). Because the app sets `maxBounds: romaniaCameraBounds()` and on iOS that becomes `maximumScreenBounds` → `ConstrainMode::Screen` (`MLNMapView.mm:3952-3959`), the constraint runs, compares NaN coordinates (`resultX != startX` is true for NaN) and calls `Projection::unproject({NaN, NaN}, NaN)` (`src/mln/map/transform_state.cpp:996-999`), whose `LatLng` constructor throws `std::domain_error("latitude must not be NaN")` (`include/mln/util/geo.hpp:35-49`). Nothing catches it on this path → `__cxa_throw` → `abort()`. So on iOS these abort: **NaN or ±∞ latitude, NaN pitch, NaN zoom (moveCamera sets `mapView.zoomLevel` directly, `maplibre_ios-0.3.7/lib/src/map_state.dart:239`), NaN padding** (`mln::EdgeInsets` throws, `geo.hpp:191-206`). NaN longitude alone and NaN bearing are silently dropped on iOS (centre invalid → skipped; `camera.heading >= 0` false → skipped). `initCenter` is different: `setCenterCoordinate` → `MLNLatLngFromLocationCoordinate2D` turns the `domain_error` into an uncaught `NSInvalidArgumentException` (`platform/darwin/src/MLNGeometry.mm:39-46`) → abort at map creation.
2. **Android does not abort for a bad lat/lon**: `jni.LatLng.new$1(lat, lon)` (`maplibre_android-0.3.7/lib/src/extensions.dart:11`) runs the Kotlin `require` checks (`LatLng.kt:45-46, 75-76`: NaN, |lat| > 90, NaN/∞ lon) and the `IllegalArgumentException` comes back to Dart as a JNI exception inside the `async` camera method, i.e. an unhandled Future error, not a process death. `LatLngBounds.from` also requires `latNorth >= latSouth` and `lonEast >= lonWest` (`LatLngBounds.kt:494-502`). Zoom, bearing, tilt and padding go to native unchecked (`map_state.dart:408-425, 443-459, 488-496`). The Samsung crash loop is therefore **not explained** by the iOS mechanism; its stack is still needed (`adb shell dumpsys dropbox --print data_app_crash` / `data_app_native_crash`, main plan „Phone logs”).
3. **E4: the trail-page sections are already gated on `!isSkeleton`** (`components/trail/trail_panel.dart:461-536`, since `ae08d216`), so `:496-536` is not where the mock id leaks. The leak is Skeletonizer's switch animation: `AsyncLoader` (`components/async_loader.dart:41-48`) uses `enableSwitchAnimation: true`; `Skeletonizer.build` wraps the `AnimatedSwitcher` **inside** `SkeletonizerScope(enabled: data.enabled)` (`skeletonizer-2.1.3/lib/src/widgets/skeletonizer.dart:303-335`), so when loading ends the outgoing child — the `TrailPanel` built with `Trail.mock()` — rebuilds under `enabled: false` for the whole cross-fade and mounts `TrailReviewsSection` (`commentProvider('mock-trail-id')`), `TrailConditionsSection` (same provider) and `TrailAscentsSection` (`trailLeaderboardProvider('mock-trail-id', …)`). The provider is called `commentProvider` (class `CommentNotifier`, `provider/trail/comment_provider.dart:8-9`).
4. **E5 memory numbers.** `TileProxyServer._generatedPngLru` (`services/tile_proxy_server.dart:326, 353-385`) holds at most **24** PNGs of 256×256 (upper bound 24 × 262 144 B ≈ 6.3 MB uncompressed-equivalent, real zlib PNGs are much smaller); „trim to 20 MB” is a no-op. The real holder is `DemTileGrid._tiles`: up to `maxCachedTiles = 48` (`util/navigation/dem_tile_grid.dart:150`) quantised `Uint16List` tiles of 512×512 = 524 288 B each → **≈ 24 MiB**, plus a second `DemTileGrid` inside the terrain worker isolate (`services/navigation/nav_terrain_worker_isolate.dart:402`, G3). E5 clears the PNG cache and trims the DEM grid to the 9 most recent tiles (≈ 4.5 MiB).
5. **`DemTileGrid.prefetchRadius` already exists** (`dem_tile_grid.dart:285-318`, `prefetchRadius(double lat, double lon, {double radiusMeters = 20000.0, int maxTiles = 36})`). G1's A10 must extend that method, not add a second one. G5 does not touch it.
6. **E3 Android platform view.** The option is `androidMode: ml.AndroidPlatformViewMode.tlhc_hc` **and** `androidTextureMode: true`; with `androidTextureMode: false` (what navigation passes, `navigation_screen.dart:3291`) TLHC silently falls back to Hybrid Composition (`maplibre_platform_interface-0.3.7/lib/src/options/android_platform_view_mode.dart:16-19`). Texture mode was measured in this repo at 76 % of a core on the `TextureViewRend` thread while panning (comment at `components/base/trail_map.dart:195-205`), and navigation moves the camera ~30 times a second. There is no evidence that HC caused the black screen (the iOS reports are the MapLibre abort). See Open question 1; default: no change.
7. **E3 map-tab keep-alive contradicts G6.2** (G6 wants the map tab to give up its native map while the hike is visible) and E5's memory goal (two live GL maps while navigating). The map tab is recreated only when navigation *ends*, not on resume, so it is not part of T12. See Open question 2; default: not implemented.
8. **`navigation_screen.dart:2664`** (`onSelectPeak` → `animateCamera`) is inside `_openPeakFinderSheet`, which G1 owns (A10). G5 does not edit it; G1 uses `safeAnimateCamera(…, tag: 'peak_finder')` (Integration notes).
9. **E5 widget test.** `NavigationScreen` is „too heavy to pump” (`test/routes/navigation_screen_safety_wiring_test.dart:5`). E5 is tested with a pure `NavResumeSequencer` unit test plus a source-level wiring test in `test/routes/navigation_resume_test.dart` (same style as the safety-wiring test).
10. **E5 breadcrumb simplification cannot be done from `didChangeAppLifecycleState`.** `NavMapSourcesController.pushBreadcrumbSources` sets `_frozenCount = pts.length` (`services/navigation/nav_map_sources_controller.dart:244-253`); if the screen passed a simplified list, the very next per-fix push (`navigation_screen.dart:3189`) would see `full.length - frozenCount >= 250` and re-encode the whole unsimplified breadcrumb. The simplification has to happen inside `pushBreadcrumbSources` / `initBreadcrumbLayers` (G3's file) — Integration note I-6. G5 provides the function and defers the push to a later frame.
11. **All app `fitBounds` calls go through `util/map/reliable_fit_bounds.dart:29-42`** (`fitBoundsKeepingRotation`, used by `fitBoundsReliably` and 8 call sites). No stream owns that file; making that one method safe covers every fit (Integration note I-3).
12. `nav_camera_follow_controller.dart` bearing math is guarded (`normalizeHeading` maps non-finite to 0, `util/map/heading_math.dart:7-8`), confirmed. Fusion (`util/navigation/cooperative_gps_fusion.dart:92, 101-104, 167-179, 205`) is guarded, confirmed. The pace coaster is **not** guarded against a NaN along-track value (see E0 „NaN trace”).
13. Line numbers verified at `a522f128` + working tree: `navigation_screen.dart` camera callbacks `:405-420`, other camera calls `:1662, 1706, 1716, 2618` (+ `:2664`, G1), `didChangeAppLifecycleState` `:2750-2821` (G4's SSE disconnect is `:2819` inside it), `MapLibreMap` options `:3278-3293`; `map_screen.dart` hibernation drop `:697-704`, map/placeholder `:755-757`, initial camera `:763-765`.

## Contract notes

- **C-7 `safeFitBounds`** as written has only `bounds`, `padding`, `tag`. The only real caller (`fitBoundsKeepingRotation`, `reliable_fit_bounds.dart:29-42`) must pass `bearing`, `pitch` (Android sends an omitted value as `-1.0`, which rotates the map by 1°, comment at `:24-27`) and `nativeDuration`. G5 adds them as **optional named parameters** (`double? bearing, double? pitch, Duration nativeDuration = const Duration(seconds: 2)`). `safeMoveCamera` / `safeAnimateCamera` also get the optional `EdgeInsets padding = EdgeInsets.zero` that `MapController.moveCamera/animateCamera` have. Nothing is renamed; existing contract calls compile unchanged.
- **`installCrashLogging()` cannot be literally the first line of `main()`**: `AppLifecycleListener` and `PlatformDispatcher.instance` need the binding. It must be the statement right after `WidgetsFlutterBinding.ensureInitialized();` (`lib/main.dart:58`), followed by `await CrashLoopGuard.instance.onLaunch();`.
- **`CrashLoopGuard.markSessionCleared()` cannot delete the saved session**: the session row is in ObjectBox via `store/active_navigation_store.dart` (C7, G3). The method resets the launch history so the next start is normal; the caller (G3's C7 „Nu” path) deletes the session itself. G5 also adds `markBackgrounded()` (a launch that went to background before 30 s is not a crash), `markAlive(Duration)`, `ValueListenable<bool> safeStartListenable` (so the safe-start banner can disappear after 2 min) and `filePath()`. All additive.
- **`launches.json`** keeps the contract shape `{launches: [{at, aliveS}], safeStart}` and adds `bg` (bool) per launch. Readers ignore unknown keys.
- **`CrashLog`** gets a public constructor `CrashLog({Future<Directory> Function()? directory, DateTime Function()? clock, int maxEntries = 200})`, `Future<void> init()`, `void markForeground(bool)`, `bool? get previousRunEndedCleanly`, and a top-level `Future<File> buildErrorLogBundle(...)`. `CrashLog.instance` is `static CrashLog instance = CrashLog();` (replaceable in tests).
- **C-6 `NavTrace.files()`** is G1's; the Despre row includes them through a `TODO(wave-f-integration)` so this stream analyzes clean before G1 lands (Integration note I-9).
- In `navigation_screen.dart`, besides the owned methods, E0/E5 add **one private field** (`_resumeSequencer`, next to `_pendingOpenOffTrailSheetOnResume`), **three private helper methods** placed directly below `didChangeAppLifecycleState` (`_catchUpCameraAfterResume`, `_pushSourcesAfterResume`, `_trimMemoryForBackground`), an override `didHaveMemoryPressure`, and two `import` lines (`safe_camera.dart`, `nav_resume_sequencer.dart`). They are new members (no other stream edits them); listed here so the integrator expects them.

## Additions for Step 0

None. The copy this stream needs is already in Step 0: `crash_log_share`, `nav_safe_start_banner`, `nav_continue_session_title`, `nav_continue_session_body`. The failure toast reuses the existing key `something_went_wrong` (`lib/i18n/app_en.arb` / `app_ro.arb`). No permission, plist or asset.

## Order of work

1. **E1a** — `util/crash_log.dart` core (`CrashLog`, `installCrashLogging`, `buildErrorLogBundle`). E0 and E0b write to it.
2. **E0** — `util/map/safe_camera.dart`, then the navigation follow callbacks first, then the other owned call sites. Highest priority; ship it even if the rest slips.
3. **E0b** — `util/crash_loop_guard.dart` (needs E1a only).
4. **E4** — independent; can run in parallel with 2–3.
5. **E2** — `dem_tile_grid.dart` + `tile_proxy_server.dart` (adds `trimMemory()` used by E5).
6. **E5** — needs E0 (safe camera), E2 (`trimMemory`), new `util/map/polyline_simplify.dart` and `util/map/nav_resume_sequencer.dart`.
7. **E1b** — Despre row (needs E1a, E0b's `filePath()`).
8. **E3** — integration note only (reroute UI-thread fallback) + the two documented decisions.

Parallel: {E0, E0b, E4} after E1a; {E2, E4}; E5 after E0+E2.

## Codebase primer

- **MapLibre binding.** `package:maplibre/maplibre.dart` (imported as `ml`) re-exports `MapController` (`maplibre_platform_interface-0.3.7/lib/src/map_controller.dart:9-140`): `moveCamera({center, zoom, bearing, pitch, padding})`, `animateCamera({…, nativeDuration = 2 s, webSpeed, webMaxDuration, padding})`, `fitBounds({required bounds, bearing, pitch, nativeDuration, …, padding})`, `MapCamera? get camera`, `MapCamera getCamera()`. `ml.Geographic(lat:, lon:)` (geobase) does no validation. `ml.MapCamera(center:, zoom:, bearing:, pitch:)`. `ml.LngLatBounds(longitudeWest:, longitudeEast:, latitudeSouth:, latitudeNorth:)`.
- **Navigation camera today.** `NavCameraFollowController` (`services/navigation/nav_camera_follow_controller.dart`, G1) tweens the dot over 200 ms per fix (`animateMarkerTo` `:155-162`, `_applyAnimatedFrame` `:280-290`) and pushes `_onMoveCamera(lat, lon, _mapBearing)` at most every 33 ms (`_pushCamera` `:301-311`, `CameraPushThrottle`). The screen wires the callbacks to `_controller?.moveCamera/animateCamera` (`routes/navigation_screen.dart:405-420`). Fixes come from `TraceletPositionSource` (`_sub = _positionStream.listen` `:754-841`), the pace coaster and the group tether (`services/navigation/nav_track_progress_controller.dart:351-405`, `onAnimateMarkerTo`).
- **Map tab camera.** `LocationFollowController` (`components/map/location_follow_controller.dart`) moves the camera from `liveLocationProvider` / `liveCompassProvider` (`:126, 137, 194, 243, 252`). `MapScreen` (`routes/map_screen.dart`) owns zoom buttons, GPS centering, cluster taps (`:132, 275, 295, 803, 842, 978`).
- **Resume today.** `didChangeAppLifecycleState` (`navigation_screen.dart:2750-2821`) synchronously re-pushes the whole breadcrumb (`NavMapSourcesController.pushBreadcrumbSources`, `jsonEncode` of every point when the frozen part is ≥ 250 behind) and the off-trail candidates in the resume frame; per-fix pushes are skipped while `_uiVisible` is false (`:3187-3189`), but `_cameraFollow.onFix` keeps running in background, so the first frame after resume plays a tween from the pre-background position.
- **DEM / terrain rasters.** `DemTileGrid` keeps an LRU `Map<(int,int), _DecodedDemTile> _tiles` (max 48). `_loadTile` (`:406-460`) tries a `.dem16` slab, then an offline `.pmtiles` archive, then HTTP; archive/HTTP images are decoded with `package:image` on the calling isolate (`_decodeImagePureDart` `:513-541`, called at `:429` and `:452`). `TileProxyServer._handleTerrainRasterRequest` (`:328-397`) renders slope / cast-shadow RGBA on the UI isolate (`renderAvalancheSlopeRgba` / `renderCastShadowRgba` from `util/navigation/terrain_raster_renderer.dart`) and only PNG-encodes in `Isolate.run` (`:381`). The proxy's `terrainDemGrid` is navigation's `_demGrid` (`navigation_screen.dart:476`).
- **Test patterns to copy.**
  - Fake map controller: `test/util/map/reliable_fit_bounds_test.dart` (`class … implements ml.MapController` + `noSuchMethod`).
  - Provider with a stub Dio: `test/provider/trail/comment_provider_test.dart` / `trail_leaderboard_provider_test.dart` (`_StubApi extends Api`, `_CapturingAdapter implements HttpClientAdapter`, `ProviderContainer(overrides: [apiProvider.overrideWith(() => _StubApi(dio))])`).
  - Source-level wiring test for `navigation_screen.dart`: `test/routes/navigation_screen_safety_wiring_test.dart`.
  - Localised widget pump: `test/routes/settings_screen_test.dart:22-37`.

---
## Task E1 (part a): crash log core

**Files:**
- Create `app/lib/util/crash_log.dart`
- Test: create `app/test/util/crash_log_test.dart`

**Interfaces:**
- Produces (C-7): `class CrashLog { static CrashLog instance; void record(String kind, String message, {Map<String, Object?> data}); Future<String> filePath(); }`, `Future<void> installCrashLogging()`.
- Also produces: `CrashLog({Future<Directory> Function()? directory, DateTime Function()? clock, int maxEntries})`, `Future<void> init()`, `void markForeground(bool)`, `bool? get previousRunEndedCleanly`, `Future<File> buildErrorLogBundle({List<String> extraPaths, Future<Directory> Function()? outDir})`, `@visibleForTesting void resetCrashLoggingForTest()`.
- Consumes: `CrashLoopGuard.instance.markBackgrounded()` (E0b, same stream) from the lifecycle listener.

**Current code:** none (new file). There is no `FlutterError.onError` / `PlatformDispatcher.instance.onError` anywhere in `app/lib` (verified with grep).

Constants and why:
- `kCrashLogMaxEntries = 200` — DF-6.
- `kCrashLogTrimEvery = 50` — trimming rewrites the file; doing it every 50 appends keeps the file ≤ 250 lines between trims and costs one small rewrite per 50 lines.
- `kCrashLogMaxMessageChars = 2000`, `kCrashLogMaxStackChars = 4000` — one runaway error must not push 200 useful lines out with a 1 MB message.
- `kCrashLogDuplicateWindow = Duration(seconds: 2)` — the same uncaught error reaches both `PlatformDispatcher.onError` and the isolate error listener; the second copy is dropped.
- Writes are **synchronous** (`writeAsStringSync(..., flush: true)`): the line before a native abort must be on disk. Lines are small and `bad_camera` is rate-limited to 1/min/tag, so the UI-thread cost is negligible.
- „Ended cleanly” = the foreground flag file `crash_log.foreground` is absent at start. It exists only while the app is in the foreground (created on `resumed`, deleted on `paused`/`hidden`/`detached`), so a crash while on screen leaves it behind; a normal kill of a suspended app (iOS swipe-away) does not.

Edge cases, explicit:
- `record` before `init()` finished → kept in memory (at most `maxEntries` lines) and written when `init()` completes.
- `record` never throws: any failure (directory provider throws, disk full, data not JSON-encodable) is swallowed.
- Non-finite doubles in `data` (the whole point of `bad_camera`) are written as the strings `"NaN"`, `"Infinity"`, `"-Infinity"` (plain `jsonEncode` would throw).
- A file that cannot be read as UTF-8 lines at trim time is deleted and recreated.
- `installCrashLogging()` called twice → the second call does nothing.

- [ ] **Step 1: failing test** — create `app/test/util/crash_log_test.dart`:

```dart
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:wanderer/util/crash_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  var now = DateTime.utc(2026, 11, 21, 9, 31);

  CrashLog newLog() => CrashLog(
    directory: () async => dir,
    clock: () => now,
  );

  List<Map<String, dynamic>> readLines() {
    final f = File('${dir.path}/crash_log.jsonl');
    if (!f.existsSync()) return const [];
    return f
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map((l) => jsonDecode(l) as Map<String, dynamic>)
        .toList();
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('crash_log_test');
    now = DateTime.utc(2026, 11, 21, 9, 31);
  });

  tearDown(() {
    resetCrashLoggingForTest();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('record writes one JSON line with time, kind, msg and data', () async {
    final log = newLog();
    await log.init();
    log.record('note', 'hello', data: {'a': 1, 'b': 'x'});
    final lines = readLines();
    expect(lines, hasLength(1));
    expect(lines.single['t'], '2026-11-21T09:31:00.000Z');
    expect(lines.single['kind'], 'note');
    expect(lines.single['msg'], 'hello');
    expect(lines.single['data'], {'a': 1, 'b': 'x'});
  });

  test('non-finite numbers in data are written as strings', () async {
    final log = newLog();
    await log.init();
    log.record(
      'bad_camera',
      'move skipped',
      data: {
        'lat': double.nan,
        'lon': double.infinity,
        'zoom': double.negativeInfinity,
        'nested': {'v': double.nan},
        'list': [1.5, double.nan],
      },
    );
    final data = readLines().single['data'] as Map<String, dynamic>;
    expect(data['lat'], 'NaN');
    expect(data['lon'], 'Infinity');
    expect(data['zoom'], '-Infinity');
    expect((data['nested'] as Map)['v'], 'NaN');
    expect(data['list'], [1.5, 'NaN']);
  });

  test('keeps only the last 200 entries', () async {
    final log = newLog();
    await log.init();
    for (var i = 0; i < 250; i++) {
      log.record('note', 'n$i');
    }
    final lines = readLines();
    expect(lines, hasLength(200));
    expect(lines.first['msg'], 'n50');
    expect(lines.last['msg'], 'n249');
  });

  test('records made before init are flushed by init', () async {
    final log = newLog();
    log.record('note', 'early');
    expect(File('${dir.path}/crash_log.jsonl').existsSync(), isFalse);
    await log.init();
    expect(readLines().single['msg'], 'early');
  });

  test('a foreground flag left by the previous run means unclean exit', () async {
    File('${dir.path}/crash_log.foreground').writeAsStringSync('1');
    final log = newLog();
    await log.init();
    expect(log.previousRunEndedCleanly, isFalse);
  });

  test('no foreground flag means the previous run ended cleanly', () async {
    final log = newLog();
    await log.init();
    expect(log.previousRunEndedCleanly, isTrue);
    log.markForeground(true);
    expect(File('${dir.path}/crash_log.foreground').existsSync(), isTrue);
    log.markForeground(false);
    expect(File('${dir.path}/crash_log.foreground').existsSync(), isFalse);
  });

  test('record never throws when the directory cannot be resolved', () async {
    final log = CrashLog(directory: () async => throw StateError('no dir'));
    await log.init();
    expect(() => log.record('note', 'x'), returnsNormally);
  });

  test('installCrashLogging routes FlutterError and writes a start line', () async {
    PackageInfo.setMockInitialValues(
      appName: 'app',
      packageName: 'pkg',
      version: '0.2.1',
      buildNumber: '33',
      buildSignature: '',
    );
    final log = newLog();
    CrashLog.instance = log;
    await installCrashLogging();
    FlutterError.reportError(
      FlutterErrorDetails(exception: StateError('boom'), library: 'test'),
    );
    final kinds = readLines().map((l) => l['kind']).toList();
    expect(kinds, contains('start'));
    expect(kinds, contains('flutter_error'));
    final start = readLines().firstWhere((l) => l['kind'] == 'start');
    expect((start['data'] as Map)['version'], '0.2.1 (33)');
    expect((start['data'] as Map)['previousRunEndedCleanly'], isTrue);
  });

  test('buildErrorLogBundle zips the log and the extra files', () async {
    final log = newLog();
    CrashLog.instance = log;
    await log.init();
    log.record('note', 'in zip');
    final extra = File('${dir.path}/launches.json')..writeAsStringSync('{}');
    final missing = '${dir.path}/nav_trace.jsonl';
    final out = Directory('${dir.path}/out')..createSync();
    final zip = await buildErrorLogBundle(
      extraPaths: [extra.path, missing],
      outDir: () async => out,
    );
    final archive = ZipDecoder().decodeBytes(zip.readAsBytesSync());
    expect(archive.files.map((f) => f.name).toSet(), {
      'crash_log.jsonl',
      'launches.json',
    });
  });
}
```

- [ ] **Step 2:** `cd app && flutter test test/util/crash_log_test.dart` → fails to compile (`Target of URI doesn't exist: 'package:wanderer/util/crash_log.dart'`).

- [ ] **Step 3: implementation** — create `app/lib/util/crash_log.dart`:

```dart
/// On-device crash log (Wave F E1, DF-6): uncaught Flutter/Dart/isolate
/// errors, lifecycle changes, skipped bad camera values and notes, one JSON
/// object per line in `<app documents>/crash_log.jsonl`, last 200 entries.
/// Nothing is uploaded; the user shares the file from Despre.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' show PlatformDispatcher;

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wanderer/util/crash_loop_guard.dart';

const String kCrashLogFileName = 'crash_log.jsonl';
const String kCrashLogForegroundFlagName = 'crash_log.foreground';
const String kErrorLogBundleName = 'error-log.zip';
const int kCrashLogMaxEntries = 200;
const int kCrashLogTrimEvery = 50;
const int kCrashLogMaxMessageChars = 2000;
const int kCrashLogMaxStackChars = 4000;
const Duration kCrashLogDuplicateWindow = Duration(seconds: 2);

class CrashLog {
  CrashLog({
    Future<Directory> Function()? directory,
    DateTime Function()? clock,
    this.maxEntries = kCrashLogMaxEntries,
  }) : _directory = directory ?? getApplicationDocumentsDirectory,
       _clock = clock ?? DateTime.now;

  /// Replaceable in tests.
  static CrashLog instance = CrashLog();

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;
  final int maxEntries;

  File? _file;
  File? _foregroundFlag;
  final List<String> _pending = <String>[];
  int _appendsSinceTrim = 0;
  bool? _previousRunEndedCleanly;
  Future<void>? _initFuture;
  String? _lastErrorText;
  DateTime? _lastErrorAt;

  /// Null until [init] completed (or when the directory is unavailable).
  bool? get previousRunEndedCleanly => _previousRunEndedCleanly;

  /// Resolves the directory, trims the file and flushes early records.
  Future<void> init() => _initFuture ??= _init();

  Future<void> _init() async {
    try {
      final dir = await _directory();
      final file = File(p.join(dir.path, kCrashLogFileName));
      final flag = File(p.join(dir.path, kCrashLogForegroundFlagName));
      _previousRunEndedCleanly = !flag.existsSync();
      _file = file;
      _foregroundFlag = flag;
      _trimSync();
      final early = List<String>.of(_pending);
      _pending.clear();
      for (final line in early) {
        _appendSync(line);
      }
    } catch (_) {
      // No directory: records stay in memory (bounded) and are lost.
    }
  }

  /// Appends one JSON line; never throws.
  void record(
    String kind,
    String message, {
    Map<String, Object?> data = const <String, Object?>{},
  }) {
    try {
      final line = jsonEncode(<String, Object?>{
        't': _clock().toUtc().toIso8601String(),
        'kind': kind,
        'msg': _clip(message, kCrashLogMaxMessageChars),
        if (data.isNotEmpty) 'data': _jsonSafe(data),
      });
      if (_file == null) {
        if (_pending.length < maxEntries) _pending.add(line);
        return;
      }
      _appendSync(line);
    } catch (_) {}
  }

  /// True when [text] repeats the previous error within
  /// [kCrashLogDuplicateWindow] (the same uncaught error reaches both the
  /// platform dispatcher and the isolate error listener).
  bool _isDuplicateError(String text) {
    final now = _clock();
    final dup =
        _lastErrorText == text &&
        _lastErrorAt != null &&
        now.difference(_lastErrorAt!) < kCrashLogDuplicateWindow;
    _lastErrorText = text;
    _lastErrorAt = now;
    return dup;
  }

  /// Creates the foreground flag while the app is on screen, removes it when
  /// it leaves. Never throws.
  void markForeground(bool foreground) {
    final flag = _foregroundFlag;
    if (flag == null) return;
    try {
      if (foreground) {
        if (!flag.existsSync()) flag.writeAsStringSync('1', flush: true);
      } else if (flag.existsSync()) {
        flag.deleteSync();
      }
    } catch (_) {}
  }

  /// Path of `crash_log.jsonl`, trimmed to the last [maxEntries] lines.
  Future<String> filePath() async {
    await init();
    try {
      _trimSync();
    } catch (_) {}
    final file = _file;
    if (file != null) return file.path;
    return p.join((await _directory()).path, kCrashLogFileName);
  }

  void _appendSync(String line) {
    final file = _file!;
    file.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    _appendsSinceTrim++;
    if (_appendsSinceTrim >= kCrashLogTrimEvery) _trimSync();
  }

  void _trimSync() {
    _appendsSinceTrim = 0;
    final file = _file;
    if (file == null || !file.existsSync()) return;
    List<String> lines;
    try {
      lines = file
          .readAsLinesSync()
          .where((l) => l.trim().isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      file.deleteSync();
      return;
    }
    if (lines.length <= maxEntries) return;
    final kept = lines.sublist(lines.length - maxEntries);
    final tmp = File('${file.path}.tmp');
    tmp.writeAsStringSync('${kept.join('\n')}\n', flush: true);
    tmp.renameSync(file.path);
  }

  static String _clip(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';

  static Object? _jsonSafe(Object? v) {
    if (v == null || v is bool || v is String || v is int) return v;
    if (v is double) return v.isFinite ? v : v.toString();
    if (v is num) return v.toDouble().isFinite ? v : v.toString();
    if (v is Map) {
      return <String, Object?>{
        for (final e in v.entries) '${e.key}': _jsonSafe(e.value),
      };
    }
    if (v is Iterable) return <Object?>[for (final e in v) _jsonSafe(e)];
    return _clip(v.toString(), kCrashLogMaxMessageChars);
  }
}

bool _installed = false;
FlutterExceptionHandler? _previousFlutterHandler;
ErrorCallback? _previousPlatformHandler;
RawReceivePort? _isolateErrorPort;
AppLifecycleListener? _lifecycleListener;

/// Installs the error hooks and the lifecycle recorder, then writes a
/// `start` line. Call right after `WidgetsFlutterBinding.ensureInitialized()`.
Future<void> installCrashLogging() async {
  if (_installed) return;
  _installed = true;
  final log = CrashLog.instance;
  await log.init();

  _previousFlutterHandler = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    CrashLog.instance.record(
      'flutter_error',
      details.exceptionAsString(),
      data: <String, Object?>{
        'library': details.library,
        'context': details.context?.toString(),
        'stack': CrashLog._clip(
          details.stack?.toString() ?? '',
          kCrashLogMaxStackChars,
        ),
      },
    );
    final previous = _previousFlutterHandler;
    if (previous != null) {
      previous(details);
    } else {
      FlutterError.presentError(details);
    }
  };

  _previousPlatformHandler = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    final text = '$error';
    final current = CrashLog.instance;
    if (!current._isDuplicateError(text)) {
      current.record(
        'dart_error',
        text,
        data: <String, Object?>{
          'stack': CrashLog._clip(stack.toString(), kCrashLogMaxStackChars),
        },
      );
    }
    return _previousPlatformHandler?.call(error, stack) ?? false;
  };

  _isolateErrorPort = RawReceivePort((Object? pair) {
    if (pair is! List || pair.isEmpty) return;
    final text = '${pair.first}';
    final current = CrashLog.instance;
    if (current._isDuplicateError(text)) return;
    current.record(
      'isolate_error',
      text,
      data: <String, Object?>{
        'stack': CrashLog._clip(
          pair.length > 1 ? '${pair[1]}' : '',
          kCrashLogMaxStackChars,
        ),
      },
    );
  });
  Isolate.current.addErrorListener(_isolateErrorPort!.sendPort);

  _lifecycleListener = AppLifecycleListener(
    onStateChange: (AppLifecycleState state) {
      final current = CrashLog.instance;
      current.record('lifecycle', state.name);
      switch (state) {
        case AppLifecycleState.resumed:
          current.markForeground(true);
        case AppLifecycleState.paused:
        case AppLifecycleState.hidden:
        case AppLifecycleState.detached:
          current.markForeground(false);
          CrashLoopGuard.instance.markBackgrounded().ignore();
        case AppLifecycleState.inactive:
          break;
      }
    },
  );
  log.markForeground(true);

  var version = '?';
  try {
    final info = await PackageInfo.fromPlatform();
    version = info.buildNumber.isEmpty
        ? info.version
        : '${info.version} (${info.buildNumber})';
  } catch (_) {}
  log.record(
    'start',
    'app started',
    data: <String, Object?>{
      'version': version,
      'previousRunEndedCleanly': log.previousRunEndedCleanly,
      'os': defaultTargetPlatform.name,
    },
  );
}

/// Restores the previous handlers. Tests only.
@visibleForTesting
void resetCrashLoggingForTest() {
  if (!_installed) return;
  _installed = false;
  FlutterError.onError = _previousFlutterHandler;
  PlatformDispatcher.instance.onError = _previousPlatformHandler;
  final port = _isolateErrorPort;
  if (port != null) {
    Isolate.current.removeErrorListener(port.sendPort);
    port.close();
  }
  _isolateErrorPort = null;
  _lifecycleListener?.dispose();
  _lifecycleListener = null;
}

/// Zips `crash_log.jsonl` plus every existing file in [extraPaths]
/// (launches.json, nav trace files) into `<temp>/error-log.zip`.
/// Missing extra files are skipped.
Future<File> buildErrorLogBundle({
  List<String> extraPaths = const <String>[],
  Future<Directory> Function()? outDir,
}) async {
  final logPath = await CrashLog.instance.filePath();
  final archive = Archive();
  final seen = <String>{};
  for (final path in <String>[logPath, ...extraPaths]) {
    if (!seen.add(path)) continue;
    final file = File(path);
    if (!file.existsSync()) continue;
    archive.addFile(
      ArchiveFile.bytes(p.basename(path), await file.readAsBytes()),
    );
  }
  final bytes = ZipEncoder().encodeBytes(archive);
  final dir = await (outDir ?? getTemporaryDirectory)();
  final out = File(p.join(dir.path, kErrorLogBundleName));
  await out.writeAsBytes(bytes, flush: true);
  return out;
}
```

  Notes: `ErrorCallback` is `bool Function(Object, StackTrace)` from `dart:ui`; `FlutterExceptionHandler` from `package:flutter/foundation.dart`. The `crash_loop_guard.dart` import is created in E0b; write E0b's file before running this test (or stub `markBackgrounded` first).

- [ ] **Step 4:** `cd app && flutter test test/util/crash_log_test.dart` → `All tests passed!` (9 tests).
- [ ] **Step 5:** `cd app && flutter analyze lib/util/crash_log.dart test/util/crash_log_test.dart` → `No issues found!`

**References:** `AppLifecycleListener` (api.flutter.dev/flutter/widgets/AppLifecycleListener-class.html), `PlatformDispatcher.onError` (api.flutter.dev/flutter/dart-ui/PlatformDispatcher/onError.html), `Isolate.addErrorListener` (api.dart.dev dart:isolate), `ZipEncoder.encodeBytes` / `ArchiveFile.bytes` (`archive-4.0.9/lib/src/codecs/zip_encoder.dart:98`, `lib/src/archive/archive_file.dart:89`), `PackageInfo.setMockInitialValues` (`package_info_plus-9.x/lib/package_info_plus.dart:179`).

---

## Task E0 (first, highest priority): never hand MapLibre an invalid camera

**Files:**
- Create `app/lib/util/map/safe_camera.dart`
- Modify `app/lib/routes/navigation_screen.dart`: camera callbacks `:405-420`, `_onGroupMemberTapped` call `:1662-1665`, `onFocusMember` call `:1706-1709`, `_onSosMarkerTapped` `:1716-1719`, `_routeToPoint` call `:2618-2621`, `MapLibreMap` `initCenter` `:3280-3284`; imports.
- Modify `app/lib/components/map/location_follow_controller.dart`: `:126-131`, `:137-142`, `:194-197`, `:243-248`, `:252-255`.
- Modify `app/lib/components/base/trail_map.dart`: `:371-377` only.
- Modify `app/lib/routes/map_screen.dart`: `:132-135`, `:275-279`, `:295-299`, `:763-765`, `:803-807`, `:842-846`, `:978-981`.
- Test: create `app/test/util/map/safe_camera_test.dart`.

**Interfaces:**
- Produces (C-7): `bool isValidLatLon(double lat, double lon)`, `extension SafeCamera on ml.MapController { safeMoveCamera, safeAnimateCamera, safeFitBounds }`.
- Also produces: `SafeCameraValues? sanitizeCamera(...)`, `bool isValidCameraBounds(ml.LngLatBounds)`, `ml.Geographic safeInitCenter(List<ml.Geographic?> candidates, {required ml.Geographic fallback})`, `double safeInitZoom(double? zoom, {required double fallback})`, `@visibleForTesting DateTime Function() safeCameraClock`, `@visibleForTesting void resetSafeCameraLog()`.
- Consumes: `CrashLog.instance.record('bad_camera', …)` (E1a).

### Which Dart values reach native unchecked (maplibre 0.3.7)

| Call | iOS (`maplibre_ios-0.3.7/lib/src/map_state.dart`) | Android (`maplibre_android-0.3.7/lib/src/map_state.dart`) |
|---|---|---|
| `moveCamera` | `:230-251`: `zoom` → `mapView.zoomLevel = zoom` (direct, `:239`), `pitch` → `ffiCamera.pitch`, `bearing` → `ffiCamera.heading`, `center` → `CLLocationCoordinate2D` (`extensions.dart:18-23`, no check), `padding` → `UIEdgeInsets`; then `setCamera:withDuration:0 …` (`:246-250`). **None checked.** | `:400-427`: `center.toLatLng()` (Kotlin `require` → Dart JNI exception), `zoom`/`tilt`/`bearing` into `CameraPosition.Builder` unchecked, padding × pixelRatio unchecked. |
| `animateCamera` | `:128-172`: same, but a zero-size frame skips the zoom part (`:147-159`); `flyToCamera` with `nativeDuration.inMilliseconds / 1000`. | `:430-469`: as moveCamera; `nativeDuration.inMilliseconds` (0 ms is passed as-is; comment at `trail_map.dart:360-361` says `Duration.zero` throws). |
| `fitBounds` | `:195-215`: `bounds.toMLNCoordinateBounds()` (`extensions.dart:62-72`, no check) → deprecated `setVisibleCoordinateBounds:edgePadding:animated:`; bearing/pitch ignored. | `:472-509`: `LatLngBounds.from(n, e, s, w)` (`extensions.dart:44-50`) → Kotlin `require`: NaN, ∞ lon, |lat| > 90, `latNorth >= latSouth`, `lonEast >= lonWest`; bearing/pitch `?? -1.0`. |
| `MapOptions.initCenter/initZoom/initBearing` | `_onPlatformViewCreated` `:89-108`: `setCenterCoordinate(center)` → `MLNLatLngFromLocationCoordinate2D` → `NSInvalidArgumentException` for an invalid coordinate; `zoomLevel = initZoom`. | `:198-205`: `CameraPosition.Builder().zoom(initZoom).bearing(..).tilt(..).target(center.toLatLng())`. |

What makes `mbgl` throw (MapLibre Native, tag `ios-v6.29.0`): `LatLng(lat, lon)` throws `std::domain_error` for NaN latitude, NaN longitude, |latitude| > 90, infinite longitude (`include/mln/util/geo.hpp:35-49`); `EdgeInsets` throws for any NaN side (`:191-206`). The setCamera path converts NaN lat / NaN pitch / NaN zoom into a `LatLng(NaN)` inside `constrainCameraAndZoomToBounds` (Correction 1). Valid input is therefore: finite lat with |lat| ≤ 85.05 (Web Mercator, stricter than 90 so the projection stays finite), finite lon with |lon| ≤ 180, finite zoom, finite bearing, finite pitch, finite non-negative padding.

### Every camera call in `app/lib`

| file:line | call | values from | owner | here? |
|---|---|---|---|---|
| `routes/navigation_screen.dart:410` | `moveCamera(center, bearing)` | `NavCameraFollowController._pushCamera` (`_lastLat/_lastLon` tween, `_mapBearing`) | G5 | **replace** (`nav_follow`) |
| `routes/navigation_screen.dart:416` | `animateCamera(center, bearing, nativeDuration)` | `NavCameraFollowController.onRecenter` (`currentPosition`/`rawFixNotifier`) | G5 | **replace** (`nav_recenter`) |
| `routes/navigation_screen.dart:1662` | `animateCamera(center)` | group member `lat/lon` (server ping / BLE packet) | G5 | **replace** (`nav_group_member`) |
| `routes/navigation_screen.dart:1706` | `animateCamera(center)` | same, from the group sheet | G5 | **replace** (`nav_group_focus`) |
| `routes/navigation_screen.dart:1716` | `animateCamera(center)` | SOS `lat/lon` (server/SSE/BLE) | G5 | **replace** (`nav_sos`) |
| `routes/navigation_screen.dart:2618` | `animateCamera(center)` | `_routeToPoint` target (Salvamont base / SOS) | G5 | **replace** (`nav_route_to_point`) |
| `routes/navigation_screen.dart:2664` | `animateCamera(center)` | peak `lat/lon` | G1 (`_openPeakFinderSheet`) | Integration I-1 |
| `routes/navigation_screen.dart:3280-3285` | `MapOptions(initCenter, initZoom: 15)` | `widget.initialCenter` / `response.shapeAsGeographic.first` (restored session!) / `(0,0)` | G5 | **replace** (`safeInitCenter`) |
| `routes/navigation_screen.dart:3297` | `apply3dCamera(controller, true)` → `util/map/terrain_3d.dart:12` `animateCamera(pitch: 60/0)` | constants | none | Integration I-2 |
| `components/map/location_follow_controller.dart:126, 137` | `animateCamera(center, zoom, bearing)` | `liveLocationProvider` fix, `MapCamera.maybeOf` zoom, compass/GPS heading | G5 | **replace** (`map_follow`) |
| `components/map/location_follow_controller.dart:194` | `moveCamera(center, bearing)` | fix or camera centre; `lerpBearing` | G5 | **replace** (`map_follow`) |
| `components/map/location_follow_controller.dart:243, 252` | `animateCamera` / `moveCamera` | fix | G5 | **replace** (`map_follow`) |
| `components/base/trail_map.dart:371` | `moveCamera(center, zoom: 18)` | `widget.trail.lat ?? 0` | G5 | **replace** (`trail_map`) |
| `components/base/trail_map.dart:252` | `animateCamera(center: event.point, zoom)` | native tap point | not owned | Integration I-2 |
| `components/base/trail_map.dart:185` | `initCenter: trail.lat ?? 0` | trail record | not owned | Integration I-2 |
| `components/base/trail_map.dart:364` | `fitBoundsReliably(bounds: trail.bounds)` | trail record | via util | I-3 |
| `routes/map_screen.dart:132` | `animateCamera(zoom)` | `nextZoom(getCamera().zoom)` | G5 | **replace** (`map_zoom`) |
| `routes/map_screen.dart:275` | `animateCamera(center, zoom)` | one-shot GPS fix | G5 | **replace** (`map_gps`) |
| `routes/map_screen.dart:295` | `animateCamera(center, zoom)` | `widget.initialCenter` (deep link / focus request) | G5 | **replace** (`map_focus`) |
| `routes/map_screen.dart:431` | `fitBoundsKeepingRotation(fromPoints(polyline))` | trail polyline | via util | I-3 |
| `routes/map_screen.dart:763-765` | `TrailCollectionMap(initCenter, initZoom)` | `savedCamera` (centre bounds-checked, zoom not) / settings / GPS | G5 | **replace** (`safeInitZoom`, `safeInitCenter`) |
| `routes/map_screen.dart:803` | `animateCamera(event.point, zoom)` | native tap | G5 | **replace** (`map_double_tap`) |
| `routes/map_screen.dart:825` | `fitBoundsKeepingRotation(cluster box)` | cluster properties | via util | I-3 |
| `routes/map_screen.dart:842` | `animateCamera(event.point, zoom + 3)` | native tap | G5 | **replace** (`map_cluster`) |
| `routes/map_screen.dart:978` | `animateCamera(zoom: 8)` | constant | G5 | **replace** (`map_satellite_hint`) |
| `components/map/map_ui_controls.dart:97` | `animateCamera(center: toLngLat(size.center), bearing: 0)` | screen → lat/lon (NaN if the view is not laid out) | not owned | I-2 |
| `components/base/trail_collection_map.dart:219-221` | `initCenter`, `initZoom` | caller | not owned | I-2 |
| `routes/trail_detail_map_screen.dart:64` | `animateCamera(zoom)` | `nextZoom` | G6 (Phase 2 owns the Navigate button only; no stream owns this line) | I-2 |
| `routes/trail_detail_map_screen.dart:372` | `fitBoundsKeepingRotation` | trail | via util | I-3 |
| `routes/route_planner_screen.dart:296, 547` | `animateCamera(center, zoom)` | GPS button / location search result | not owned | I-2 |
| `routes/route_planner_screen.dart:343, 358` | `fitBoundsReliably` / `fitBoundsKeepingRotation` | route | via util | I-3 |
| `routes/route_planner_screen.dart:396-402` | `initCenter`, `initZoom` | `widget.initialCenter` | not owned | I-2 |
| `routes/profile_trail_map_screen.dart:267, 461, 623, 724` | `animateCamera` | bbox / search / tap / settings location | not owned | I-2 |
| `routes/profile_trail_map_screen.dart:208, 259` | fits | trails | via util | I-3 |
| `routes/list_detail_map_screen.dart:56, 74, 182`, `routes/list_detail_screen.dart:701`, `routes/journal_screen.dart:265`, `routes/settings_offline_regions_map_screen.dart:63` | fits | lists / regions | via util | I-3 |
| `routes/journal_screen.dart:259-260` | `initCenter` const (45.65, 25.3), `initZoom: 6` | constants | — | safe, no change |
| Style/source updates (`updateGeoJsonSource`, `addSource`) | GeoJSON strings built with `jsonEncode` (`nav_map_sources_controller.dart:103-120`, `components/map/*_layer.dart`) | breadcrumb, reroutes | — | `jsonEncode` throws a Dart `JsonUnsupportedObjectError` for NaN, so a NaN never reaches native through a source; the throw can still break a resume push → E5 + I-6 drop non-finite points |
| `ml.Marker` / `WidgetLayer` positions | `toScreenLocation` per frame | dot, peers, SOS | — | iOS returns `(NaN, NaN)` for an invalid coordinate (`convertCoordinate:toPointToView:` guard); Android throws a Dart JNI exception in build (red error, no abort). Covered by validating producers (NaN trace below). |

### NaN trace backwards from the navigation follow camera

Arithmetic that can produce or carry a non-finite value into `_onMoveCamera(lat, lon, _mapBearing)` (`nav_camera_follow_controller.dart:311`):

1. **Raw fix input** — `pos.latitude/longitude/accuracy` from `TraceletPositionSource` (`services/tracelet_position_source.dart:316`) go unchecked into `_cameraFollow.onFix` (`navigation_screen.dart:815-822`, via `effectiveLat = fused?.lat ?? pos.latitude`, `:792-794`). When fusion rejects an invalid self fix it returns `null` (`cooperative_gps_fusion.dart:92-98`), so the raw NaN is used. **G1** (A2 gate: `NavFix.isValid`; A3: `onFix`/`animateMarkerTo` ignore non-finite input).
2. **Sticky tween start** — `animateMarkerTo` sets `_animStartLat = _lastLat ?? lat` (`nav_camera_follow_controller.dart:157`); once `_lastLat` is NaN, every later tween starts from NaN and `lerpDouble(NaN, target, t)` (`:286-287`) stays NaN forever — one bad value becomes a crash on *every* frame. **G1** (A3: reset start to target when non-finite).
3. **`onRecenter`** uses `currentPosition.value ?? rawFixNotifier.value` (`:211-220`), which carry the same NaN. **G1**.
4. **Pace coaster along-track** — `ingestFix` does `matchedAlongM.clamp(0.0, totalDistanceM)` (`util/navigation/gps_pace_coaster.dart:89`); `double.nan.clamp(...)` is NaN in Dart, so `_effectiveAlongM` becomes NaN (sticky, reused by `tickCoasting` `:194-199` and `_advanceAlongByTime` `:240`). `interpolateAt(NaN)` passes both end checks, the binary search ends at segment 0–1, and `t = ((alongM - a.distanceM) / span).clamp(0, 1)` (`:294`) is NaN → `lat: a.lat + (b.lat - a.lat) * t` (`:297`) is NaN → `_onAnimateMarkerTo(coast.lat, …)` (`nav_track_progress_controller.dart:404`). The coaster fires 6 s after the last fix (`coastingTriggerGapMs = 6000`, `gps_pace_coaster.dart:58`) — the same 5–10 s-after-start window as the iOS relaunch loops. Source of a NaN along-track: a NaN fix fed to `TrackPositionMatcher.matchDetailed` (`util/route/track_position_matcher.dart:363, 378`, guarded against zero-length segments but not against NaN input). **G3** owns `nav_track_progress_controller.dart`; `gps_pace_coaster.dart` has no owner → Integration I-5 (guard `matchedAlongM`/`_effectiveAlongM` with `isFinite`).
5. **Coaster span** — zero-length span is guarded (`span <= 0.0` → point `a`, `:286-293`). A track point with NaN `distanceM` (GPX with a missing coordinate) would poison `totalDistanceM` and every `interpolateAt`; **G3** (C7 validates restored route points; I-5 adds the `isFinite` guard).
6. **Group tether** — weighted mean over peers with finite accuracy only (`cooperative_gps_fusion.dart:131-152`), `sumW > 0` always; guarded. Peer `lat/lon` from server/BLE are finite-checked (`:101`). OK.
7. **Bearing** — `lerpBearing`/`normalizeHeading` map NaN to 0 (`heading_math.dart:7-8, 24-26`); `_onBearingFollowTick` divides by `dtSeconds` only after `dtSeconds <= 0` returns (`nav_camera_follow_controller.dart:245-246`). Guarded. A NaN *compass* reading becomes bearing 0 (wrong, not fatal). **G1** (A6).
8. **Zoom from bounds** — the follow camera never sets zoom. `LngLatBounds.fromPoints([])` (map_screen `:431`) asserts in debug and yields inverted ±180/±90 bounds in release → Android `require` throws; caught by `safeFitBounds` (`isValidCameraBounds`).
9. **Restored state** — `NavResumeSeeds.decode` → breadcrumb and response shape (`navigation_screen.dart:481-487`); a NaN `shapeAsGeographic.first` (`models/navigate_response.dart:40-43`, no check) reaches `initCenter` → `NSInvalidArgumentException` at map creation. **G5** (this task, `safeInitCenter`) + **G3** (C7 validation on restore).
10. **`_lastLat` after an app restore** is `null` (fresh controller), so a restart itself does not seed NaN; the NaN must come from 1, 4 or 9 again.

`safeMoveCamera` makes all of these non-fatal; the `bad_camera` line with `tag` tells the next field test which producer it was.

**Current code** (`app/lib/routes/navigation_screen.dart:405-420`):

```dart
    _cameraFollow = NavCameraFollowController(
      vsync: this,
      onMoveCamera: (lat, lon, bearing) {
        _controller?.moveCamera(
          center: ml.Geographic(lat: lat, lon: lon),
          bearing: bearing,
        );
      },
      onAnimateCamera: (lat, lon, bearing, duration) {
        _controller?.animateCamera(
          center: ml.Geographic(lat: lat, lon: lon),
          bearing: bearing,
          nativeDuration: duration,
        );
      },
```

Constants and why:
- `kSafeCameraMaxLat = 85.05` — contract C-7; Web Mercator limit (85.0511…), keeps every projection finite.
- `kSafeCameraMaxZoom = 24`, min 0 — `MapOptions` documents 0–24 (`map_options.dart:66-70`).
- `kSafeCameraMaxPitch = 60` — native max on iOS/Android (`map_options.dart:72-80`).
- `kSafeCameraMinNativeDuration = 1 ms` — Android passes `Duration.zero` badly (`trail_map.dart:360-361`).
- `kSafeCameraLogInterval = 1 min` per tag — follow camera runs at 30 Hz; one line per minute is enough to name the producer.

Behaviour, explicit:
- centre invalid (`!isValidLatLon`) → skip, log.
- zoom non-finite → skip, log. Finite zoom is clamped to 0–24.
- bearing non-finite → replaced by the current camera's bearing when finite, else omitted (native keeps its bearing); logged, call goes on.
- pitch non-finite → same as bearing; finite pitch clamped to 0–60.
- padding with any non-finite or negative side → `EdgeInsets.zero`, logged.
- bounds: any non-finite corner, |lat| > 85.05, |lon| > 180, north < south, east < west, or north == south **and** east == west (a point) → skip, log.
- a Dart exception thrown by the platform call (Android JNI `IllegalArgumentException`, a `StateError` from a disposed map) is caught and logged with `'error'`; never rethrown.
- the current camera is read with `camera` (nullable getter) inside `try`; a throwing/absent getter counts as „no current camera”.

- [ ] **Step 1: failing test** — create `app/test/util/map/safe_camera_test.dart`:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:wanderer/util/crash_log.dart';
import 'package:wanderer/util/map/safe_camera.dart';

/// Throws like the native side would (abort on iOS) whenever a non-finite
/// or out-of-range value reaches it.
class _NativeLikeController implements ml.MapController {
  _NativeLikeController({this.cam});

  ml.MapCamera? cam;
  final List<Map<String, Object?>> calls = <Map<String, Object?>>[];

  @override
  ml.MapCamera? get camera => cam;

  void _check(
    ml.Geographic? c,
    double? zoom,
    double? bearing,
    double? pitch,
    EdgeInsets padding,
  ) {
    bool bad(double? v) => v != null && !v.isFinite;
    if (c != null && (bad(c.lat) || bad(c.lon) || c.lat.abs() > 90)) {
      throw StateError('native abort: center');
    }
    if (bad(zoom) || bad(bearing) || bad(pitch)) {
      throw StateError('native abort: camera');
    }
    for (final s in [padding.left, padding.top, padding.right, padding.bottom]) {
      if (!s.isFinite) throw StateError('native abort: padding');
    }
  }

  @override
  Future<void> moveCamera({
    ml.Geographic? center,
    double? zoom,
    double? bearing,
    double? pitch,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {
    _check(center, zoom, bearing, pitch, padding);
    calls.add({'op': 'move', 'center': center, 'zoom': zoom, 'bearing': bearing, 'pitch': pitch});
  }

  @override
  Future<void> animateCamera({
    ml.Geographic? center,
    double? zoom,
    double? bearing,
    double? pitch,
    Duration nativeDuration = const Duration(seconds: 2),
    double webSpeed = 1.2,
    Duration? webMaxDuration,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {
    _check(center, zoom, bearing, pitch, padding);
    calls.add({'op': 'animate', 'center': center, 'zoom': zoom, 'bearing': bearing, 'duration': nativeDuration});
  }

  @override
  Future<void> fitBounds({
    required ml.LngLatBounds bounds,
    double? bearing,
    double? pitch,
    Duration nativeDuration = const Duration(seconds: 2),
    double webSpeed = 1.2,
    Duration? webMaxDuration,
    Offset offset = Offset.zero,
    double webMaxZoom = double.maxFinite,
    bool webLinear = false,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {
    if (!bounds.latitudeNorth.isFinite || bounds.latitudeNorth < bounds.latitudeSouth) {
      throw StateError('native: bad bounds');
    }
    calls.add({'op': 'fit', 'bearing': bearing, 'pitch': pitch});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingCrashLog extends CrashLog {
  final List<({String kind, String message, Map<String, Object?> data})> lines = [];

  @override
  void record(String kind, String message, {Map<String, Object?> data = const {}}) {
    lines.add((kind: kind, message: message, data: data));
  }
}

const _cam = ml.MapCamera(
  center: ml.Geographic(lat: 45.48, lon: 25.59),
  zoom: 15,
  bearing: 30,
  pitch: 10,
);

void main() {
  late _RecordingCrashLog log;
  late DateTime now;

  setUp(() {
    log = _RecordingCrashLog();
    CrashLog.instance = log;
    now = DateTime.utc(2026, 11, 21, 11, 19);
    safeCameraClock = () => now;
    resetSafeCameraLog();
  });

  group('isValidLatLon', () {
    test('accepts Romania and the Mercator edge', () {
      expect(isValidLatLon(45.48395, 25.59129), isTrue);
      expect(isValidLatLon(85.05, 180), isTrue);
      expect(isValidLatLon(-85.05, -180), isTrue);
    });
    test('rejects NaN, infinity and out of range', () {
      expect(isValidLatLon(double.nan, 25), isFalse);
      expect(isValidLatLon(45, double.nan), isFalse);
      expect(isValidLatLon(double.infinity, 25), isFalse);
      expect(isValidLatLon(45, double.negativeInfinity), isFalse);
      expect(isValidLatLon(85.06, 25), isFalse);
      expect(isValidLatLon(45, 180.0001), isFalse);
    });
  });

  group('sanitizeCamera', () {
    test('valid camera passes through unchanged', () {
      final v = sanitizeCamera(
        center: const ml.Geographic(lat: 45.5, lon: 25.5),
        zoom: 15,
        bearing: 123,
        pitch: 20,
        current: _cam,
      )!;
      expect(v.center!.lat, 45.5);
      expect(v.center!.lon, 25.5);
      expect(v.zoom, 15);
      expect(v.bearing, 123);
      expect(v.pitch, 20);
      expect(v.replaced, isEmpty);
    });
    test('null for a bad centre or a non-finite zoom', () {
      expect(sanitizeCamera(center: const ml.Geographic(lat: double.nan, lon: 25)), isNull);
      expect(sanitizeCamera(center: const ml.Geographic(lat: 91, lon: 25)), isNull);
      expect(sanitizeCamera(zoom: double.nan), isNull);
      expect(sanitizeCamera(zoom: double.infinity), isNull);
    });
    test('non-finite bearing/pitch take the current camera values', () {
      final v = sanitizeCamera(bearing: double.nan, pitch: double.infinity, current: _cam)!;
      expect(v.bearing, 30);
      expect(v.pitch, 10);
      expect(v.replaced, containsAll(<String>['bearing', 'pitch']));
    });
    test('non-finite bearing without a current camera is omitted', () {
      final v = sanitizeCamera(bearing: double.nan)!;
      expect(v.bearing, isNull);
    });
    test('zoom and pitch are clamped, bad padding becomes zero', () {
      final v = sanitizeCamera(
        zoom: 30,
        pitch: 75,
        padding: const EdgeInsets.fromLTRB(double.nan, 0, 0, 0),
      )!;
      expect(v.zoom, 24);
      expect(v.pitch, 60);
      expect(v.padding, EdgeInsets.zero);
      expect(v.replaced, contains('padding'));
    });
  });

  group('SafeCamera extension', () {
    test('NaN centre never reaches the native-like controller and is logged once a minute', () async {
      final c = _NativeLikeController(cam: _cam);
      for (var i = 0; i < 30; i++) {
        await c.safeMoveCamera(
          center: const ml.Geographic(lat: double.nan, lon: 25.5),
          bearing: 0,
          tag: 'nav_follow',
        );
      }
      expect(c.calls, isEmpty);
      expect(log.lines.where((l) => l.kind == 'bad_camera'), hasLength(1));
      final line = log.lines.single;
      expect(line.data['tag'], 'nav_follow');
      expect((line.data['lat'] as double).isNaN, isTrue);

      now = now.add(const Duration(seconds: 61));
      await c.safeMoveCamera(
        center: const ml.Geographic(lat: double.nan, lon: 25.5),
        tag: 'nav_follow',
      );
      expect(log.lines, hasLength(2));
    });

    test('different tags are rate-limited separately', () async {
      final c = _NativeLikeController(cam: _cam);
      await c.safeMoveCamera(zoom: double.nan, tag: 'a');
      await c.safeMoveCamera(zoom: double.nan, tag: 'b');
      expect(log.lines.map((l) => l.data['tag']), ['a', 'b']);
    });

    test('valid move and animate reach the controller unchanged', () async {
      final c = _NativeLikeController(cam: _cam);
      await c.safeMoveCamera(
        center: const ml.Geographic(lat: 45.48395, lon: 25.59129),
        bearing: 12,
        tag: 'nav_follow',
      );
      await c.safeAnimateCamera(
        center: const ml.Geographic(lat: 45.5, lon: 25.5),
        zoom: 14,
        nativeDuration: Duration.zero,
        tag: 'map_gps',
      );
      expect(c.calls.map((m) => m['op']), ['move', 'animate']);
      expect((c.calls.first['center'] as ml.Geographic).lat, 45.48395);
      expect(c.calls.first['bearing'], 12);
      expect(c.calls.last['duration'], const Duration(milliseconds: 1));
      expect(log.lines, isEmpty);
    });

    test('NaN bearing is replaced by the current one, call still happens', () async {
      final c = _NativeLikeController(cam: _cam);
      await c.safeMoveCamera(
        center: const ml.Geographic(lat: 45.5, lon: 25.5),
        bearing: double.nan,
        tag: 'map_follow',
      );
      expect(c.calls.single['bearing'], 30);
      expect(log.lines.single.kind, 'bad_camera');
    });

    test('fitBounds: inverted, non-finite or point bounds are skipped', () async {
      final c = _NativeLikeController(cam: _cam);
      const inverted = ml.LngLatBounds(longitudeWest: 25.6, longitudeEast: 25.5, latitudeSouth: 45.4, latitudeNorth: 45.5);
      const nan = ml.LngLatBounds(longitudeWest: 25.5, longitudeEast: 25.6, latitudeSouth: 45.4, latitudeNorth: double.nan);
      const point = ml.LngLatBounds(longitudeWest: 25.5, longitudeEast: 25.5, latitudeSouth: 45.4, latitudeNorth: 45.4);
      for (final b in [inverted, nan, point]) {
        await c.safeFitBounds(bounds: b, tag: 'fit');
        resetSafeCameraLog();
      }
      expect(c.calls, isEmpty);
      expect(log.lines, hasLength(3));
    });

    test('fitBounds: valid bounds keep the current bearing and pitch when none given', () async {
      final c = _NativeLikeController(cam: _cam);
      await c.safeFitBounds(
        bounds: const ml.LngLatBounds(longitudeWest: 25.5, longitudeEast: 25.6, latitudeSouth: 45.4, latitudeNorth: 45.5),
        bearing: double.nan,
        tag: 'fit',
      );
      expect(c.calls.single['bearing'], 30);
      expect(c.calls.single['pitch'], isNull);
    });

    test('an exception from the platform call is caught and logged', () async {
      // A disposed map / Android JNI IllegalArgumentException.
      final throwing = _ThrowingController();
      await expectLater(
        throwing.safeMoveCamera(
          center: const ml.Geographic(lat: 45.5, lon: 25.5),
          tag: 'disposed',
        ),
        completes,
      );
      expect(log.lines.single.data['error'], contains('disposed'));
    });
  });

  group('init helpers', () {
    test('safeInitCenter returns the first valid candidate', () {
      const fallback = ml.Geographic(lat: 45.9, lon: 25.0);
      final c = safeInitCenter(
        [null, const ml.Geographic(lat: double.nan, lon: 25), const ml.Geographic(lat: 45.4, lon: 25.5)],
        fallback: fallback,
      );
      expect(c.lat, 45.4);
      expect(safeInitCenter([const ml.Geographic(lat: 200, lon: 0)], fallback: fallback).lat, 45.9);
    });
    test('safeInitZoom falls back for null and non-finite, clamps the rest', () {
      expect(safeInitZoom(null, fallback: 6.5), 6.5);
      expect(safeInitZoom(double.nan, fallback: 6.5), 6.5);
      expect(safeInitZoom(30, fallback: 6.5), 24);
      expect(safeInitZoom(14, fallback: 6.5), 14);
    });
  });
}

class _ThrowingController implements ml.MapController {
  @override
  ml.MapCamera? get camera => null;

  @override
  Future<void> moveCamera({
    ml.Geographic? center,
    double? zoom,
    double? bearing,
    double? pitch,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {
    throw StateError('map disposed');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
```


- [ ] **Step 2:** `cd app && flutter test test/util/map/safe_camera_test.dart` → fails to compile (`safe_camera.dart` missing).

- [ ] **Step 3: implementation** — create `app/lib/util/map/safe_camera.dart`:

```dart
/// Validated wrappers around MapLibre camera calls (Wave F E0, contract C-7).
///
/// MapLibre iOS aborts the process (uncaught C++ `std::domain_error`) when a
/// NaN latitude, NaN pitch or NaN zoom reaches `-[MLNMapView setCamera:…]`
/// while camera bounds are set, and Android throws for an invalid `LatLng`.
/// Every camera call in the app goes through these helpers; a skipped call
/// writes one `bad_camera` line per [tag] per minute to the crash log so the
/// producer of the bad value shows up in the next field log.
library;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show EdgeInsets;
import 'package:maplibre/maplibre.dart' as ml;
import 'package:wanderer/util/crash_log.dart';

const double kSafeCameraMaxLat = 85.05;
const double kSafeCameraMaxLon = 180.0;
const double kSafeCameraMinZoom = 0.0;
const double kSafeCameraMaxZoom = 24.0;
const double kSafeCameraMaxPitch = 60.0;
const Duration kSafeCameraMinNativeDuration = Duration(milliseconds: 1);
const Duration kSafeCameraLogInterval = Duration(minutes: 1);

/// Finite, |lat| <= 85.05, |lon| <= 180.
bool isValidLatLon(double lat, double lon) =>
    lat.isFinite &&
    lon.isFinite &&
    lat.abs() <= kSafeCameraMaxLat &&
    lon.abs() <= kSafeCameraMaxLon;

/// Finite corners inside the Mercator range, north >= south, east >= west,
/// and not a single point.
bool isValidCameraBounds(ml.LngLatBounds b) {
  if (!isValidLatLon(b.latitudeNorth, b.longitudeEast) ||
      !isValidLatLon(b.latitudeSouth, b.longitudeWest)) {
    return false;
  }
  if (b.latitudeNorth < b.latitudeSouth || b.longitudeEast < b.longitudeWest) {
    return false;
  }
  return b.latitudeNorth > b.latitudeSouth || b.longitudeEast > b.longitudeWest;
}

/// Values that may be handed to native, plus which ones were replaced.
class SafeCameraValues {
  const SafeCameraValues({
    this.center,
    this.zoom,
    this.bearing,
    this.pitch,
    this.padding = EdgeInsets.zero,
    this.replaced = const <String>[],
  });

  final ml.Geographic? center;
  final double? zoom;
  final double? bearing;
  final double? pitch;
  final EdgeInsets padding;

  /// Names of the inputs that were not usable and got replaced/omitted.
  final List<String> replaced;
}

/// Returns null when the call must be skipped: invalid [center] or
/// non-finite [zoom]. A non-finite [bearing]/[pitch] takes [current]'s value
/// (or is omitted); a bad [padding] becomes zero.
SafeCameraValues? sanitizeCamera({
  ml.Geographic? center,
  double? zoom,
  double? bearing,
  double? pitch,
  EdgeInsets padding = EdgeInsets.zero,
  ml.MapCamera? current,
}) {
  if (center != null && !isValidLatLon(center.lat, center.lon)) return null;
  if (zoom != null && !zoom.isFinite) return null;
  final replaced = <String>[];

  double? safeBearing = bearing;
  if (safeBearing != null && !safeBearing.isFinite) {
    replaced.add('bearing');
    final cb = current?.bearing;
    safeBearing = (cb != null && cb.isFinite) ? cb : null;
  }
  double? safePitch = pitch;
  if (safePitch != null && !safePitch.isFinite) {
    replaced.add('pitch');
    final cp = current?.pitch;
    safePitch = (cp != null && cp.isFinite) ? cp : null;
  }
  if (safePitch != null) {
    safePitch = safePitch.clamp(0.0, kSafeCameraMaxPitch).toDouble();
  }

  var safePadding = padding;
  final sides = <double>[padding.left, padding.top, padding.right, padding.bottom];
  if (sides.any((s) => !s.isFinite || s < 0)) {
    replaced.add('padding');
    safePadding = EdgeInsets.zero;
  }

  return SafeCameraValues(
    center: center,
    zoom: zoom?.clamp(kSafeCameraMinZoom, kSafeCameraMaxZoom).toDouble(),
    bearing: safeBearing,
    pitch: safePitch,
    padding: safePadding,
    replaced: replaced,
  );
}

/// First valid candidate, else [fallback]. For `MapOptions.initCenter`.
ml.Geographic safeInitCenter(
  List<ml.Geographic?> candidates, {
  required ml.Geographic fallback,
}) {
  for (final c in candidates) {
    if (c != null && isValidLatLon(c.lat, c.lon)) return c;
  }
  return fallback;
}

/// [zoom] clamped to 0–24, or [fallback] when null / non-finite.
double safeInitZoom(double? zoom, {required double fallback}) {
  if (zoom == null || !zoom.isFinite) return fallback;
  return zoom.clamp(kSafeCameraMinZoom, kSafeCameraMaxZoom).toDouble();
}

@visibleForTesting
DateTime Function() safeCameraClock = DateTime.now;

final Map<String, DateTime> _lastLoggedAt = <String, DateTime>{};

@visibleForTesting
void resetSafeCameraLog() => _lastLoggedAt.clear();

void _report(String tag, String what, Map<String, Object?> values) {
  final now = safeCameraClock();
  final last = _lastLoggedAt[tag];
  if (last != null && now.difference(last) < kSafeCameraLogInterval) return;
  _lastLoggedAt[tag] = now;
  CrashLog.instance.record(
    'bad_camera',
    what,
    data: <String, Object?>{'tag': tag, ...values},
  );
}

ml.MapCamera? _currentCamera(ml.MapController c) {
  try {
    return c.camera;
  } catch (_) {
    return null;
  }
}

Duration _safeDuration(Duration d) =>
    d < kSafeCameraMinNativeDuration ? kSafeCameraMinNativeDuration : d;

Map<String, Object?> _values(
  ml.Geographic? center,
  double? zoom,
  double? bearing,
  double? pitch,
) => <String, Object?>{
  'lat': center?.lat,
  'lon': center?.lon,
  'zoom': zoom,
  'bearing': bearing,
  'pitch': pitch,
};

extension SafeCamera on ml.MapController {
  /// [ml.MapController.moveCamera] that never forwards an unusable value.
  Future<void> safeMoveCamera({
    ml.Geographic? center,
    double? zoom,
    double? bearing,
    double? pitch,
    EdgeInsets padding = EdgeInsets.zero,
    required String tag,
  }) async {
    final v = sanitizeCamera(
      center: center,
      zoom: zoom,
      bearing: bearing,
      pitch: pitch,
      padding: padding,
      current: _currentCamera(this),
    );
    if (v == null) {
      _report(tag, 'moveCamera skipped', _values(center, zoom, bearing, pitch));
      return;
    }
    if (v.replaced.isNotEmpty) {
      _report(tag, 'moveCamera replaced ${v.replaced.join(',')}',
          _values(center, zoom, bearing, pitch));
    }
    try {
      await moveCamera(
        center: v.center,
        zoom: v.zoom,
        bearing: v.bearing,
        pitch: v.pitch,
        padding: v.padding,
      );
    } catch (e) {
      _report(tag, 'moveCamera threw', <String, Object?>{
        ..._values(center, zoom, bearing, pitch),
        'error': '$e',
      });
    }
  }

  /// [ml.MapController.animateCamera] that never forwards an unusable value.
  Future<void> safeAnimateCamera({
    ml.Geographic? center,
    double? zoom,
    double? bearing,
    double? pitch,
    Duration nativeDuration = const Duration(seconds: 2),
    EdgeInsets padding = EdgeInsets.zero,
    required String tag,
  }) async {
    final v = sanitizeCamera(
      center: center,
      zoom: zoom,
      bearing: bearing,
      pitch: pitch,
      padding: padding,
      current: _currentCamera(this),
    );
    if (v == null) {
      _report(tag, 'animateCamera skipped', _values(center, zoom, bearing, pitch));
      return;
    }
    if (v.replaced.isNotEmpty) {
      _report(tag, 'animateCamera replaced ${v.replaced.join(',')}',
          _values(center, zoom, bearing, pitch));
    }
    try {
      await animateCamera(
        center: v.center,
        zoom: v.zoom,
        bearing: v.bearing,
        pitch: v.pitch,
        nativeDuration: _safeDuration(nativeDuration),
        padding: v.padding,
      );
    } catch (e) {
      _report(tag, 'animateCamera threw', <String, Object?>{
        ..._values(center, zoom, bearing, pitch),
        'error': '$e',
      });
    }
  }

  /// [ml.MapController.fitBounds] that skips unusable bounds. A non-finite
  /// [bearing]/[pitch] takes the current camera's value.
  Future<void> safeFitBounds({
    required ml.LngLatBounds bounds,
    EdgeInsets padding = EdgeInsets.zero,
    double? bearing,
    double? pitch,
    Duration nativeDuration = const Duration(seconds: 2),
    required String tag,
  }) async {
    final boundsValues = <String, Object?>{
      'north': bounds.latitudeNorth,
      'south': bounds.latitudeSouth,
      'east': bounds.longitudeEast,
      'west': bounds.longitudeWest,
    };
    if (!isValidCameraBounds(bounds)) {
      _report(tag, 'fitBounds skipped', boundsValues);
      return;
    }
    final v = sanitizeCamera(
      bearing: bearing,
      pitch: pitch,
      padding: padding,
      current: _currentCamera(this),
    )!;
    if (v.replaced.isNotEmpty) {
      _report(tag, 'fitBounds replaced ${v.replaced.join(',')}', boundsValues);
    }
    try {
      await fitBounds(
        bounds: bounds,
        bearing: v.bearing,
        pitch: v.pitch,
        padding: v.padding,
        nativeDuration: _safeDuration(nativeDuration),
      );
    } catch (e) {
      _report(tag, 'fitBounds threw', <String, Object?>{
        ...boundsValues,
        'error': '$e',
      });
    }
  }
}
```

- [ ] **Step 4:** `cd app && flutter test test/util/map/safe_camera_test.dart` → `All tests passed!`.

- [ ] **Step 5: navigation follow callbacks** (`navigation_screen.dart:405-420`). Add the imports after `import 'package:wanderer/util/map/romania_bounds.dart';` (`:90`):

```dart
import 'package:wanderer/util/map/nav_resume_sequencer.dart';
import 'package:wanderer/util/map/safe_camera.dart';
```

  (`nav_resume_sequencer.dart` is created in E5; if E5 is not done yet, add that import and the `holdCamera` checks below in E5 Step 5 instead.) Replace the callbacks with:

```dart
    _cameraFollow = NavCameraFollowController(
      vsync: this,
      onMoveCamera: (lat, lon, bearing) {
        // E5: no follow push while the resume sequence holds the camera.
        if (_resumeSequencer.holdCamera) return;
        unawaited(
          _controller?.safeMoveCamera(
            center: ml.Geographic(lat: lat, lon: lon),
            bearing: bearing,
            tag: 'nav_follow',
          ),
        );
      },
      onAnimateCamera: (lat, lon, bearing, duration) {
        if (_resumeSequencer.holdCamera) return;
        unawaited(
          _controller?.safeAnimateCamera(
            center: ml.Geographic(lat: lat, lon: lon),
            bearing: bearing,
            nativeDuration: duration,
            tag: 'nav_recenter',
          ),
        );
      },
```

  (keep `onFollowStateChanged` and the closing `);` unchanged).

- [ ] **Step 6: other navigation calls.** Before → after, each exactly:
  - `:1662` `_controller?.animateCamera(center: ml.Geographic(lat: member.lat, lon: member.lon), nativeDuration: const Duration(milliseconds: 300),);` → `unawaited(_controller?.safeAnimateCamera(center: ml.Geographic(lat: member.lat, lon: member.lon), nativeDuration: const Duration(milliseconds: 300), tag: 'nav_group_member'));`
  - `:1706` (inside `onFocusMember`) same change, `tag: 'nav_group_focus'`.
  - `:1716` (`_onSosMarkerTapped`) same change with `sos.lat`/`sos.lon`, `tag: 'nav_sos'`.
  - `:2618` (`_routeToPoint`) `_controller?.animateCamera(center: targetGeo, nativeDuration: const Duration(milliseconds: 500),);` → `unawaited(_controller?.safeAnimateCamera(center: targetGeo, nativeDuration: const Duration(milliseconds: 500), tag: 'nav_route_to_point'));`
  - `:3280-3284` `initCenter:` expression → 

```dart
                        initCenter: safeInitCenter(
                          [
                            widget.initialCenter,
                            widget.response.shapeAsGeographic.firstOrNull,
                          ],
                          fallback: const ml.Geographic(lat: 45.9, lon: 25.0),
                        ),
```

  (`firstOrNull` comes from `package:collection`, already imported at `:7`. The fallback moves from `(0, 0)` to the app's usual Romania centre — same as `map_screen.dart:617` and `trail_collection_map.dart:220` — because `(0, 0)` lies outside `romaniaCameraBounds()`.) Do **not** touch `:2664` (G1) or anything else in the options block in this task.

- [ ] **Step 7: map tab follow** (`components/map/location_follow_controller.dart`): add `import 'package:wanderer/util/map/safe_camera.dart';`. Replace
  - `:126-131` `controller.animateCamera(center: center, zoom: targetZoom, bearing: 0.0, nativeDuration: _kModeTransitionDuration,);` → `unawaited(controller.safeAnimateCamera(center: center, zoom: targetZoom, bearing: 0.0, nativeDuration: _kModeTransitionDuration, tag: 'map_follow'));`
  - `:137-142` same with `bearing: heading`.
  - `:194-197` `controller.moveCamera(center: center, bearing: _currentBearing,);` → `unawaited(controller.safeMoveCamera(center: center, bearing: _currentBearing, tag: 'map_follow'));`
  - `:243-248` → `safeAnimateCamera(..., tag: 'map_follow')` inside `unawaited`.
  - `:252-255` → `unawaited(controller.safeMoveCamera(center: center, bearing: bearing, tag: 'map_follow'));`
  (`dart:async` is already imported for `unawaited`.)

- [ ] **Step 8: `components/base/trail_map.dart:371-377`**: `await controller.moveCamera(center: ml.Geographic(lat: widget.trail.lat ?? 0, lon: widget.trail.lon ?? 0,), zoom: 18,);` → `await controller.safeMoveCamera(center: ml.Geographic(lat: widget.trail.lat ?? 0, lon: widget.trail.lon ?? 0), zoom: 18, tag: 'trail_map');` + import `package:wanderer/util/map/safe_camera.dart`. Nothing else in the file.

- [ ] **Step 9: `routes/map_screen.dart`** (+ import): `:132` `c.animateCamera(zoom: target, nativeDuration: kZoomTapDuration)` → `c.safeAnimateCamera(zoom: target, nativeDuration: kZoomTapDuration, tag: 'map_zoom')` (still inside `unawaited`); `:275` → `ctrl.safeAnimateCamera(..., tag: 'map_gps')`; `:295` → `controller.safeAnimateCamera(..., tag: 'map_focus')`; `:803` → `unawaited(c.safeAnimateCamera(..., tag: 'map_double_tap'))`; `:842` → `unawaited(controller.safeAnimateCamera(..., tag: 'map_cluster'))`; `:978` → `unawaited(_controller?.safeAnimateCamera(zoom: 8, nativeDuration: kZoomTapDuration, tag: 'map_satellite_hint'))`; `:763-765`:

```dart
              initCenter: safeInitCenter(
                [widget.initialCenter, savedCamera?.center],
                fallback: fallbackCenter,
              ),
              initZoom: safeInitZoom(
                widget.initialZoom ?? savedCamera?.zoom,
                fallback: fallbackZoom,
              ),
```

  Do not change `:431` / `:825` (they call `fitBoundsKeepingRotation`, made safe by I-3), the hibernation block `:697-704` or `:755-757`.

- [ ] **Step 10:** `cd app && flutter test test/util/map/ test/components/map/ test/routes/navigation_screen_safety_wiring_test.dart` → all pass.
- [ ] **Step 11:** `cd app && flutter analyze lib/util/map/safe_camera.dart lib/routes/navigation_screen.dart lib/components/map/location_follow_controller.dart lib/components/base/trail_map.dart lib/routes/map_screen.dart test/util/map/safe_camera_test.dart` → `No issues found!`

What must NOT change: `NavCameraFollowController` (G1), the 33 ms throttle, `romaniaCameraBounds()`, `androidMode`/`androidTextureMode` in navigation.

**References:** `maplibre_ios-0.3.7/lib/src/map_state.dart:89-108, 128-251`, `extensions.dart:18-23, 62-72`; `maplibre_android-0.3.7/lib/src/map_state.dart:198-205, 400-509`, `extensions.dart:11, 44-50`; `maplibre_platform_interface-0.3.7/lib/src/map_controller.dart:49-93`; MapLibre Native `ios-v6.29.0`: `include/mln/util/geo.hpp:35-49, 191-206`, `platform/darwin/src/MLNGeometry.mm:39-46, 58-68`, `platform/ios/src/MLNMapView.mm:3952-3959` (maximumScreenBounds), `:4279-4334` (setCamera…completionHandler) and `cameraOptionsObjectForAnimatingToCamera` (`CLLocationCoordinate2DIsValid`, `MLNZoomLevelForAltitude`), `src/mln/map/transform.cpp:109-138`, `src/mln/map/transform_state.cpp:878-1001`; Android `platform/android/MapLibreAndroid/src/main/java/org/maplibre/android/geometry/LatLng.kt:45-76`, `LatLngBounds.kt:494-502`.

---
## Task E0b: break crash loops

**Files:**
- Create `app/lib/util/crash_loop_guard.dart`
- Test: create `app/test/util/crash_loop_guard_test.dart`

**Interfaces:**
- Produces (C-7): `class CrashLoopGuard { static CrashLoopGuard instance; Future<void> onLaunch(); bool get isSafeStart; int get consecutiveShortLaunches; Future<void> markSessionCleared(); }`.
- Also produces (Contract notes): `CrashLoopGuard({Future<Directory> Function()? directory, DateTime Function()? clock})`, `onLaunch({bool startTimers = true})`, `Future<void> markAlive(Duration alive)`, `Future<void> markBackgrounded()`, `ValueListenable<bool> get safeStartListenable`, `Future<String> filePath()`, `void dispose()`, `class LaunchRecord`.
- Consumes: `CrashLog.instance.record('note', …)` (E1a). Called by: `main.dart` (I-1), `installCrashLogging` lifecycle listener (E1a, `markBackgrounded`), navigation safe start (I-2), G3's C7 restore prompt (I-8).

**Current code:** none (new file).

File format (`<app documents>/launches.json`):

```json
{"launches":[{"at":"2026-11-21T11:19:05.000Z","aliveS":4,"bg":false},{"at":"2026-11-21T11:19:10.000Z","aliveS":0,"bg":false}],"safeStart":true}
```

Constants and why:
- `kCrashLoopAliveThreshold = 30 s` — main plan; the iOS loops died 5–10 s after start, a normal start reaches 30 s.
- `kSafeStartClearAfter = 2 min` — main plan („The flag clears after 2 min alive”).
- `kLaunchHistoryMax = 5` — main plan.
- `kShortLaunchesForSafeStart = 2` — main plan („two launches in a row”).

Rules, explicit:
- A launch counts as **short** when `aliveS < 30` **and** `bg == false`. A launch the user sent to background before 30 s (`markBackgrounded`) is not a crash, whatever happens later (iOS memory kill of a suspended app).
- `consecutiveShortLaunches` counts short launches from the newest *previous* launch backwards and stops at the first non-short one. The current launch is not counted.
- `isSafeStart = consecutiveShortLaunches >= 2`, decided once in `onLaunch`; it becomes `false` after 2 min alive (`markAlive`) or `markSessionCleared()`.
- `aliveS` of the current launch is written at 30 s and at 2 min (timers). Timers do not run while iOS suspends the app, so a suspended-then-killed launch keeps its last value; `markBackgrounded` already marked it `bg`.
- A missing, empty, unreadable or malformed file → empty history (the file is deleted and rewritten). A malformed entry is skipped, the others are kept.
- Every method catches everything; the guard can never stop the app from starting.
- `onLaunch` twice on the same instance → second call does nothing.

- [ ] **Step 1: failing test** — create `app/test/util/crash_loop_guard_test.dart`:

```dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/crash_log.dart';
import 'package:wanderer/util/crash_loop_guard.dart';

class _RecordingCrashLog extends CrashLog {
  final List<String> kinds = <String>[];

  @override
  void record(String kind, String message, {Map<String, Object?> data = const {}}) {
    kinds.add(kind);
  }
}

void main() {
  late Directory dir;
  late DateTime now;
  late _RecordingCrashLog log;

  CrashLoopGuard newGuard() =>
      CrashLoopGuard(directory: () async => dir, clock: () => now);

  /// One app start that dies after [alive] (no timers in tests).
  Future<CrashLoopGuard> launch({Duration alive = Duration.zero, bool bg = false}) async {
    final g = newGuard();
    await g.onLaunch(startTimers: false);
    if (alive > Duration.zero) await g.markAlive(alive);
    if (bg) await g.markBackgrounded();
    now = now.add(const Duration(seconds: 5));
    return g;
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('crash_loop_guard_test');
    now = DateTime.utc(2026, 11, 21, 11, 19, 5);
    log = _RecordingCrashLog();
    CrashLog.instance = log;
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('first launch ever is a normal start', () async {
    final g = await launch();
    expect(g.isSafeStart, isFalse);
    expect(g.consecutiveShortLaunches, 0);
    final json = jsonDecode(File('${dir.path}/launches.json').readAsStringSync()) as Map;
    expect((json['launches'] as List), hasLength(1));
    expect(json['safeStart'], isFalse);
  });

  test('two short launches in a row → safe start, logged once', () async {
    await launch();
    await launch();
    final third = await launch();
    expect(third.consecutiveShortLaunches, 2);
    expect(third.isSafeStart, isTrue);
    expect(log.kinds.where((k) => k == 'note'), hasLength(1));
  });

  test('one long launch in between → normal start', () async {
    await launch();
    await launch(alive: const Duration(seconds: 31));
    final third = await launch();
    expect(third.consecutiveShortLaunches, 0);
    expect(third.isSafeStart, isFalse);
  });

  test('only the trailing short launches count', () async {
    await launch();
    await launch();
    await launch(alive: const Duration(minutes: 5));
    await launch();
    final g = await launch();
    expect(g.consecutiveShortLaunches, 1);
    expect(g.isSafeStart, isFalse);
  });

  test('a launch sent to background before 30 s is not a crash', () async {
    await launch(bg: true);
    await launch(bg: true);
    final g = await launch();
    expect(g.consecutiveShortLaunches, 0);
  });

  test('2 min alive clears the safe start and notifies', () async {
    await launch();
    await launch();
    final g = newGuard();
    await g.onLaunch(startTimers: false);
    expect(g.isSafeStart, isTrue);
    var notified = false;
    g.safeStartListenable.addListener(() => notified = true);
    await g.markAlive(const Duration(seconds: 30));
    expect(g.isSafeStart, isTrue);
    await g.markAlive(const Duration(minutes: 2));
    expect(g.isSafeStart, isFalse);
    expect(notified, isTrue);
  });

  test('markSessionCleared resets the history', () async {
    await launch();
    await launch();
    final g = newGuard();
    await g.onLaunch(startTimers: false);
    expect(g.isSafeStart, isTrue);
    await g.markSessionCleared();
    expect(g.isSafeStart, isFalse);
    expect(g.consecutiveShortLaunches, 0);
    final next = await launch();
    expect(next.consecutiveShortLaunches, 1); // only the cleared launch itself
  });

  test('history keeps the last 5 launches', () async {
    for (var i = 0; i < 8; i++) {
      await launch(alive: const Duration(minutes: 3));
    }
    final json = jsonDecode(File('${dir.path}/launches.json').readAsStringSync()) as Map;
    expect((json['launches'] as List), hasLength(5));
  });

  test('a corrupt file is replaced, bad entries are skipped', () async {
    File('${dir.path}/launches.json').writeAsStringSync('{not json');
    final g = await launch();
    expect(g.consecutiveShortLaunches, 0);
    File('${dir.path}/launches.json').writeAsStringSync(jsonEncode({
      'launches': [
        {'at': 'yesterday', 'aliveS': 'x'},
        {'at': '2026-11-21T11:00:00.000Z', 'aliveS': 3, 'bg': false},
      ],
    }));
    final h = await launch();
    expect(h.consecutiveShortLaunches, 1);
  });

  test('an unavailable directory never throws', () async {
    final g = CrashLoopGuard(directory: () async => throw StateError('no dir'));
    await g.onLaunch(startTimers: false);
    expect(g.isSafeStart, isFalse);
    await g.markAlive(const Duration(minutes: 2));
    await g.markBackgrounded();
    await g.markSessionCleared();
  });
}
```

- [ ] **Step 2:** `cd app && flutter test test/util/crash_loop_guard_test.dart` → fails to compile (`crash_loop_guard.dart` missing).

- [ ] **Step 3: implementation** — create `app/lib/util/crash_loop_guard.dart`:

```dart
/// Breaks relaunch crash loops (Wave F E0b, contract C-7).
///
/// Every start is appended to `<app documents>/launches.json` (last 5) with
/// how long it stayed alive. Two previous launches in a row that died before
/// 30 s without going to background → safe start: navigation restores the
/// session but opens without follow camera and terrain overlays.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wanderer/util/crash_log.dart';

const String kLaunchesFileName = 'launches.json';
const Duration kCrashLoopAliveThreshold = Duration(seconds: 30);
const Duration kSafeStartClearAfter = Duration(minutes: 2);
const int kLaunchHistoryMax = 5;
const int kShortLaunchesForSafeStart = 2;

class LaunchRecord {
  const LaunchRecord({required this.at, this.aliveS = 0, this.bg = false});

  final DateTime at;
  final int aliveS;
  final bool bg;

  bool get isShort => aliveS < kCrashLoopAliveThreshold.inSeconds && !bg;

  LaunchRecord copyWith({int? aliveS, bool? bg}) =>
      LaunchRecord(at: at, aliveS: aliveS ?? this.aliveS, bg: bg ?? this.bg);

  Map<String, Object?> toJson() => <String, Object?>{
    'at': at.toUtc().toIso8601String(),
    'aliveS': aliveS,
    'bg': bg,
  };

  /// Null for anything that is not a well-formed record.
  static LaunchRecord? tryParse(Object? json) {
    if (json is! Map) return null;
    final at = json['at'];
    final alive = json['aliveS'];
    final bg = json['bg'];
    if (at is! String || alive is! int || alive < 0) return null;
    final parsed = DateTime.tryParse(at);
    if (parsed == null) return null;
    return LaunchRecord(at: parsed, aliveS: alive, bg: bg is bool && bg);
  }
}

class CrashLoopGuard {
  CrashLoopGuard({
    Future<Directory> Function()? directory,
    DateTime Function()? clock,
  }) : _directory = directory ?? getApplicationDocumentsDirectory,
       _clock = clock ?? DateTime.now;

  /// Replaceable in tests.
  static CrashLoopGuard instance = CrashLoopGuard();

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;

  final ValueNotifier<bool> _safeStart = ValueNotifier<bool>(false);
  List<LaunchRecord> _history = <LaunchRecord>[];
  int _consecutiveShort = 0;
  bool _launched = false;
  File? _file;
  Timer? _aliveTimer;
  Timer? _clearTimer;

  /// True when the two previous launches both died before 30 s.
  bool get isSafeStart => _safeStart.value;

  /// Number of launches in a row that died before 30 s (0, 1, 2…).
  int get consecutiveShortLaunches => _consecutiveShort;

  /// Turns false after 2 min alive or [markSessionCleared].
  ValueListenable<bool> get safeStartListenable => _safeStart;

  /// Call once at start, before runApp. Records the launch and decides.
  Future<void> onLaunch({bool startTimers = true}) async {
    if (_launched) return;
    _launched = true;
    try {
      final dir = await _directory();
      final file = File(p.join(dir.path, kLaunchesFileName));
      _file = file;
      final previous = await _read(file);
      var count = 0;
      for (final r in previous.reversed) {
        if (!r.isShort) break;
        count++;
      }
      _consecutiveShort = count;
      _safeStart.value = count >= kShortLaunchesForSafeStart;
      _history = <LaunchRecord>[...previous, LaunchRecord(at: _clock())];
      if (_history.length > kLaunchHistoryMax) {
        _history = _history.sublist(_history.length - kLaunchHistoryMax);
      }
      await _write();
      if (_safeStart.value) {
        CrashLog.instance.record(
          'note',
          'safe start',
          data: <String, Object?>{'shortLaunches': count},
        );
      }
    } catch (_) {
      _safeStart.value = false;
    }
    if (startTimers) {
      _aliveTimer = Timer(
        kCrashLoopAliveThreshold,
        () => unawaited(markAlive(kCrashLoopAliveThreshold)),
      );
      _clearTimer = Timer(
        kSafeStartClearAfter,
        () => unawaited(markAlive(kSafeStartClearAfter)),
      );
    }
  }

  /// Records that the current launch has been alive for [alive].
  Future<void> markAlive(Duration alive) async {
    try {
      if (_history.isNotEmpty) {
        final last = _history.last;
        _history[_history.length - 1] = last.copyWith(
          aliveS: math.max(last.aliveS, alive.inSeconds),
        );
      }
      if (alive >= kSafeStartClearAfter) _safeStart.value = false;
      await _write();
    } catch (_) {}
  }

  /// The current launch went to background: it no longer counts as a crash.
  Future<void> markBackgrounded() async {
    try {
      if (_history.isEmpty || _history.last.bg) return;
      _history[_history.length - 1] = _history.last.copyWith(bg: true);
      await _write();
    } catch (_) {}
  }

  /// The user answered „Nu” to the restore prompt (C7). The caller deletes
  /// the saved session; this only resets the launch history so the next
  /// start is normal.
  Future<void> markSessionCleared() async {
    try {
      _consecutiveShort = 0;
      _safeStart.value = false;
      _history = _history.isEmpty ? <LaunchRecord>[] : <LaunchRecord>[_history.last];
      await _write();
    } catch (_) {}
  }

  Future<String> filePath() async {
    final file = _file;
    if (file != null) return file.path;
    return p.join((await _directory()).path, kLaunchesFileName);
  }

  void dispose() {
    _aliveTimer?.cancel();
    _clearTimer?.cancel();
  }

  Future<List<LaunchRecord>> _read(File file) async {
    if (!await file.exists()) return <LaunchRecord>[];
    try {
      final json = jsonDecode(await file.readAsString());
      final list = json is Map ? json['launches'] : null;
      if (list is! List) throw const FormatException('launches');
      return <LaunchRecord>[
        for (final e in list) ?LaunchRecord.tryParse(e),
      ];
    } catch (_) {
      try {
        await file.delete();
      } catch (_) {}
      return <LaunchRecord>[];
    }
  }

  Future<void> _write() async {
    final file = _file;
    if (file == null) return;
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      jsonEncode(<String, Object?>{
        'launches': [for (final r in _history) r.toJson()],
        'safeStart': _safeStart.value,
      }),
      flush: true,
    );
    await tmp.rename(file.path);
  }
}
```

  (`?LaunchRecord.tryParse(e)` is a null-aware collection element, Dart ≥ 3.8; the repo already uses this syntax in `settings_about_screen.dart:36`.)

- [ ] **Step 4:** `cd app && flutter test test/util/crash_loop_guard_test.dart test/util/crash_log_test.dart` → `All tests passed!`
- [ ] **Step 5:** `cd app && flutter analyze lib/util/crash_loop_guard.dart test/util/crash_loop_guard_test.dart` → `No issues found!`

What must NOT change: the saved session store (`store/active_navigation_store.dart`, G3) — this task never deletes it.

**References:** main plan E0b; contract C-7; `ValueNotifier` (api.flutter.dev/flutter/foundation/ValueNotifier-class.html); null-aware elements (dart.dev/language/collections#null-aware-element).

---

## Task E4: no more `mock-trail-id`

**Files:**
- Modify `app/lib/components/trail/trail_panel.dart:128` only.
- Modify `app/lib/provider/trail/comment_provider.dart` (`build`, + import).
- Modify `app/lib/provider/trail/trail_leaderboard_provider.dart` (`trailLeaderboard`, + import).
- Test: create `app/test/provider/trail/mock_trail_id_requests_test.dart`.

**Interfaces:** consumes `kMockTrailId`, `isLiveSummaryTrailId` (`provider/trail/trail_live_summary_provider.dart:17-24`). Produces nothing new. No code generation needed (provider signatures unchanged, `*.g.dart` untouched).

**Current code:**

`app/lib/components/trail/trail_panel.dart:126-129`:

```dart
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).value;
    final isSkeleton = Skeletonizer.maybeOf(context)?.enabled ?? false;
```

`app/lib/provider/trail/comment_provider.dart:8-16`:

```dart
@riverpod
class CommentNotifier extends _$CommentNotifier {
  @override
  FutureOr<List<Comment>> build(String trailId) async {
    try {
      final api = ref.watch(apiProvider);

      final response = await api.get(
        "/trail/$trailId/comment",
```

`app/lib/provider/trail/trail_leaderboard_provider.dart:7-13`:

```dart
@riverpod
Future<TrailLeaderboard> trailLeaderboard(
  Ref ref,
  String trailId,
  LeaderboardPeriod period,
) async {
  final api = ref.watch(apiProvider);
```

Why both layers: the panel fix removes the cause (Correction 3: the outgoing mock panel of the Skeletonizer cross-fade is built with `enabled: false`); the provider guards make any other future caller with the mock id, a local id (`local-…`, not on the server either) or an empty id harmless.

- [ ] **Step 1: failing test** — create `app/test/provider/trail/mock_trail_id_requests_test.dart`:

```dart
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/models/trail_leaderboard.dart';
import 'package:wanderer/provider/api_provider.dart';
import 'package:wanderer/provider/trail/comment_provider.dart';
import 'package:wanderer/provider/trail/trail_leaderboard_provider.dart';
import 'package:wanderer/provider/trail/trail_live_summary_provider.dart';

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
}

class _CountingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString('{}', 404);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _CountingAdapter adapter;
  late ProviderContainer container;

  setUp(() {
    adapter = _CountingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
      ..httpClientAdapter = adapter;
    container = ProviderContainer(
      overrides: [apiProvider.overrideWith(() => _StubApi(dio))],
    );
  });

  tearDown(() => container.dispose());

  for (final id in <String>[kMockTrailId, 'local-abc123', '', '  ']) {
    test('commentProvider("$id") returns [] without a request', () async {
      final comments = await container.read(commentProvider(id).future);
      expect(comments, isEmpty);
      expect(adapter.requests, isEmpty);
    });

    test('trailLeaderboardProvider("$id") returns an empty board without a request', () async {
      final board = await container.read(
        trailLeaderboardProvider(id, LeaderboardPeriod.month).future,
      );
      expect(board.trailId, id);
      expect(board.totalAscents, 0);
      expect(board.rows, isEmpty);
      expect(adapter.requests, isEmpty);
    });
  }

  test('TrailPanel treats the mock trail as a skeleton', () {
    final src = File('lib/components/trail/trail_panel.dart').readAsStringSync();
    expect(
      src.contains(
        'final isSkeleton =\n'
        '        (Skeletonizer.maybeOf(context)?.enabled ?? false) ||\n'
        '        trail.id == kMockTrailId;',
      ),
      isTrue,
    );
  });
}
```

- [ ] **Step 2:** `cd app && flutter test test/provider/trail/mock_trail_id_requests_test.dart` → the provider tests fail (`Expected: empty  Actual: [Instance of 'RequestOptions']` / comment provider throws `Exception: Failed to fetch comments: DioException [bad response]…`), the source test fails (`Expected: true Actual: <false>`).

- [ ] **Step 3: implementation.**
  - `trail_panel.dart:128` → (the file already imports `trail_live_summary_provider.dart` at `:31`)

```dart
    // E4: the outgoing Trail.mock() panel of the Skeletonizer cross-fade is
    // rebuilt with enabled: false; it must still never query the server.
    final isSkeleton =
        (Skeletonizer.maybeOf(context)?.enabled ?? false) ||
        trail.id == kMockTrailId;
```

  - `comment_provider.dart`: add `import 'package:wanderer/provider/trail/trail_live_summary_provider.dart';` and make the first statement of `build`:

```dart
  FutureOr<List<Comment>> build(String trailId) async {
    // E4: mock (skeleton), local-only and empty ids have no server comments.
    if (!isLiveSummaryTrailId(trailId)) return const <Comment>[];
    try {
```

  - `trail_leaderboard_provider.dart`: same import, and first statement:

```dart
) async {
  // E4: mock (skeleton), local-only and empty ids have no server board.
  if (!isLiveSummaryTrailId(trailId)) {
    return TrailLeaderboard(
      trailId: trailId,
      period: period,
      totalAscents: 0,
    );
  }
  final api = ref.watch(apiProvider);
```

- [ ] **Step 4:** `cd app && flutter test test/provider/trail/` → `All tests passed!` (existing `comment_provider_test.dart` uses id `t1`, `trail_leaderboard_provider_test.dart` a server-style id — both unaffected).
- [ ] **Step 5:** `cd app && flutter analyze lib/components/trail/trail_panel.dart lib/provider/trail/comment_provider.dart lib/provider/trail/trail_leaderboard_provider.dart test/provider/trail/mock_trail_id_requests_test.dart` → `No issues found!`

Edge cases: `isLiveSummaryTrailId` trims; `'  '` → not live → empty. A trail that was local and then synced gets a server id and a new provider family key, so nothing stale. `TrailReviewsSection` invalidates `commentProvider(trail.id)` after posting (`trail_reviews_section.dart:57, 73`) — for a local id it gets `[]` again instead of an error; the outbox (`live_outbox.dart:59`) invalidates by server id after sync.

What must NOT change: `trail_panel.dart:461-536` gates (already correct), `AsyncLoader`'s switch animation, `Trail.mock()`.

**References:** `skeletonizer-2.1.3/lib/src/widgets/skeletonizer.dart:303-335`; `components/async_loader.dart:41-48`; `routes/trail_detail_screen.dart:174-190`.

---

## Task E2: work off the UI isolate

**Files:**
- Modify `app/lib/util/navigation/dem_tile_grid.dart`: add snapshot types and methods, `trimMemory`, `cachedTileCount`, `_decodeOffUi`; change the two decode calls `:429` and `:452`.
- Modify `app/lib/services/tile_proxy_server.dart`: `:325-397` (`_generatedPngLru` → `TerrainPngLru`, render + encode in one `Isolate.run`), add `trimMemory()`; add top-level `renderTerrainPngSync` / `renderTerrainPngOffUi` and class `TerrainPngLru` at the end of the file.
- Test: create `app/test/services/tile_proxy_terrain_offload_test.dart`, `app/test/util/navigation/dem_tile_grid_offload_test.dart`.

**Interfaces:** Produces `DemTileGrid.snapshotAround(int x, int y)`, `DemTileGrid.fromSnapshot(DemTileSnapshot)`, `int DemTileGrid.trimMemory({int keepTiles = 9})`, `int get cachedTileCount`, `@visibleForTesting static bool decodeOffUiIsolate`; `TileProxyServer.trimMemory()` (used by E5). Does **not** touch `prefetchRadius` (`:285-318`, G1 A10) or `prefetchCorridor`.

**Current code:** `tile_proxy_server.dart:325-397` (render on the UI isolate, encode in `Isolate.run`), verbatim:

```dart
  DemTileGrid? terrainDemGrid;
  final Map<String, Uint8List> _generatedPngLru = {};
  ...
    final cached = _generatedPngLru.remove(cacheKey);
    final Uint8List png;
    if (cached != null) {
      png = cached;
      _generatedPngLru[cacheKey] = png;
    } else {
      final scale = 1 << (z - 12);
      final zx = x ~/ scale;
      final zy = y ~/ scale;
      await Future.wait([
        for (var dy = -1; dy <= 1; dy++)
          for (var dx = -1; dx <= 1; dx++)
            dem.ensureTileLoaded(zx + dx, zy + dy),
      ]);
      final rgba = kind == 'slope'
          ? renderAvalancheSlopeRgba(z, x, y, dem)
          : renderCastShadowRgba(
              z,
              x,
              y,
              dem,
              sunAzimuthDeg: az,
              sunAltitudeDeg: alt,
            );
      if (rgba == null) {
        request.response.statusCode = HttpStatus.serviceUnavailable;
        return request.response.close();
      }
      png = await Isolate.run(() => encodeRgbaToPng(rgba, 256, 256));
      _generatedPngLru[cacheKey] = png;
      while (_generatedPngLru.length > 24) {
        _generatedPngLru.remove(_generatedPngLru.keys.first);
      }
    }
```

`dem_tile_grid.dart:427-433` and `:450-452`:

```dart
      final archiveBytes = await _readFromOfflinePmTiles(x, y);
      if (archiveBytes != null && archiveBytes.isNotEmpty) {
        final decoded = _decodeImagePureDart(archiveBytes);
...
      final bytes = raw is Uint8List ? raw : Uint8List.fromList(raw);
      final decoded = _decodeImagePureDart(bytes);
```

Design and why:
- A `DemTileGrid` holds a `Dio`, open `PmTilesArchive`s and in-flight futures — not sendable. The render only reads `getDecodedTile` / `samplePixelStitched` (`terrain_raster_renderer.dart`), i.e. the 3×3 z12 tiles that the handler already loads. So the handler snapshots those ≤ 9 tiles (plain `Uint16List` + ints) and the isolate rebuilds a grid from them with `DemTileGrid.fromSnapshot`, renders and PNG-encodes in **one** hop (one copy in, one PNG out, instead of render on UI + copy RGBA out).
- `TransferableTypedData` (main plan) is not used: the LRU must keep its own tiles, so a copy is needed either way; a plain capture copies the ≤ 9 × 512 KiB = 4.5 MiB once per *uncached* raster tile, ~2–4 ms of memcpy on the IO side, versus the 30–80 ms render it moves off the UI isolate. Cached tiles (most requests) do no isolate hop at all.
- `_decodeOffUi` is `static`, so the closure given to `Isolate.run` captures only the bytes (an instance-method closure may capture `this`, which holds the unsendable `Dio`).
- `decodeOffUiIsolate` exists so the byte-equality test can compare both paths and so the terrain worker isolate (already off the UI isolate, G3) could skip the nested hop; default `true` everywhere (a nested `Isolate.run` inside the worker is legal and cheap).
- The PNG LRU keeps 24 entries (current behaviour) and gains `totalBytes` so E5 can log what it freed.

- [ ] **Step 1: failing tests.**

  `app/test/util/navigation/dem_tile_grid_offload_test.dart`:

```dart
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:wanderer/util/navigation/dem_tile_grid.dart';

class _PngAdapter implements HttpClientAdapter {
  _PngAdapter(this.png);
  final Uint8List png;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromBytes(png, 200);

  @override
  void close({bool force = false}) {}
}

Uint8List _terrariumPng(int size) {
  final image = img.Image(width: size, height: size, numChannels: 4);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final v = 32768 + 1200 + x * 3 + y; // 1200 m + gradient
      image.setPixelRgba(x, y, v >> 8, v & 0xFF, 0, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

Future<List<double?>> _decodeVia({required bool offUi, required Directory cache}) async {
  DemTileGrid.decodeOffUiIsolate = offUi;
  final dio = Dio()..httpClientAdapter = _PngAdapter(_terrariumPng(64));
  final grid = DemTileGrid(
    dio: dio,
    tileUrlTemplate: 'https://example.test/{z}/{x}/{y}.png',
    cacheRootProvider: () async => cache,
  );
  await grid.ensureTileLoaded(2338, 1468);
  final t = grid.getDecodedTile(2338, 1468)!;
  return [for (var i = 0; i < 64; i++) t.pixel(i, (i * 7) % 64)];
}

void main() {
  tearDown(() => DemTileGrid.decodeOffUiIsolate = true);

  test('decoding off the UI isolate gives the same elevations', () async {
    final a = Directory.systemTemp.createTempSync('dem_a');
    final b = Directory.systemTemp.createTempSync('dem_b');
    addTearDown(() {
      a.deleteSync(recursive: true);
      b.deleteSync(recursive: true);
    });
    final onUi = await _decodeVia(offUi: false, cache: a);
    final offUi = await _decodeVia(offUi: true, cache: b);
    expect(onUi.every((e) => e != null), isTrue);
    expect(offUi, onUi);
  });

  test('snapshotAround + fromSnapshot keep the 3x3 tiles', () {
    final grid = DemTileGrid();
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final rgba = Uint8List(16);
        for (var i = 0; i < 16; i++) {
          rgba[i] = i % 4 == 3 ? 255 : 128 + dx + dy;
        }
        grid.putTileRgbaForTest(2338 + dx, 1468 + dy, width: 2, height: 2, rgba: rgba);
      }
    }
    grid.putTileRgbaForTest(10, 10, width: 2, height: 2, rgba: Uint8List(16));
    final snap = grid.snapshotAround(2338, 1468);
    expect(snap.tiles, hasLength(9));
    final copy = DemTileGrid.fromSnapshot(snap);
    expect(copy.cachedTileCount, 9);
    expect(copy.getDecodedTile(2338, 1468)!.pixel(0, 0), grid.getDecodedTile(2338, 1468)!.pixel(0, 0));
    expect(copy.getDecodedTile(10, 10), isNull);
  });

  test('trimMemory keeps the most recently used tiles', () {
    final grid = DemTileGrid();
    for (var i = 0; i < 20; i++) {
      grid.putTileRgbaForTest(100 + i, 100, width: 1, height: 1, rgba: Uint8List(4));
    }
    grid.getDecodedTile(100, 100); // touch the oldest → most recent
    final dropped = grid.trimMemory(keepTiles: 9);
    expect(dropped, 11);
    expect(grid.cachedTileCount, 9);
    expect(grid.getDecodedTile(100, 100), isNotNull);
    expect(grid.getDecodedTile(101, 100), isNull);
  });
}
```

  `app/test/services/tile_proxy_terrain_offload_test.dart`:

```dart
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/services/tile_proxy_server.dart';
import 'package:wanderer/util/navigation/dem_tile_grid.dart';
import 'package:wanderer/util/navigation/terrain_raster_renderer.dart';

Uint8List _tile(int size, double Function(int c, int r) ele) {
  final rgba = Uint8List(size * size * 4);
  for (var r = 0; r < size; r++) {
    for (var c = 0; c < size; c++) {
      final v = (ele(c, r) + 32768.0).clamp(0.0, 65535.0);
      final rb = (v / 256.0).floor();
      final gb = (v - rb * 256.0).floor();
      final i = (r * size + c) * 4;
      rgba[i] = rb;
      rgba[i + 1] = gb;
      rgba[i + 2] = 0;
      rgba[i + 3] = 255;
    }
  }
  return rgba;
}

DemTileGrid _grid() {
  final g = DemTileGrid();
  const tx = 2338, ty = 1468;
  for (var dy = -1; dy <= 1; dy++) {
    for (var dx = -1; dx <= 1; dx++) {
      g.putTileRgbaForTest(tx + dx, ty + dy, width: 128, height: 128,
          rgba: _tile(128, (c, r) => 1500 + 400 * math.sin((c + dx * 128) / 20) + 3 * (r + dy * 128)));
    }
  }
  return g;
}

void main() {
  const z = 13, x = 4676, y = 2936; // inside z12 tile (2338, 1468)

  test('slope: isolate output equals the main-isolate render + encode', () async {
    final dem = _grid();
    final expected = encodeRgbaToPng(renderAvalancheSlopeRgba(z, x, y, dem)!, 256, 256);
    final got = await renderTerrainPngOffUi(
      kind: 'slope', z: z, x: x, y: y, az: 215, alt: 28,
      snapshot: dem.snapshotAround(x ~/ 2, y ~/ 2),
    );
    expect(got, expected);
  });

  test('shade: isolate output equals the main-isolate render + encode', () async {
    final dem = _grid();
    final expected = encodeRgbaToPng(
      renderCastShadowRgba(z, x, y, dem, sunAzimuthDeg: 250, sunAltitudeDeg: 12)!, 256, 256);
    final got = await renderTerrainPngOffUi(
      kind: 'shade', z: z, x: x, y: y, az: 250, alt: 12,
      snapshot: dem.snapshotAround(x ~/ 2, y ~/ 2),
    );
    expect(got, expected);
  });

  test('missing tiles → null, like the main-isolate render', () async {
    final got = await renderTerrainPngOffUi(
      kind: 'slope', z: 12, x: 100, y: 100, az: 215, alt: 28,
      snapshot: DemTileGrid().snapshotAround(100, 100),
    );
    expect(got, isNull);
  });

  test('TerrainPngLru keeps 24 entries, refreshes on get, clears', () {
    final lru = TerrainPngLru();
    for (var i = 0; i < 30; i++) {
      lru.put('k$i', Uint8List(10));
    }
    expect(lru.length, 24);
    expect(lru.get('k0'), isNull);
    expect(lru.get('k6'), isNotNull); // now most recent
    lru.put('new', Uint8List(10));
    expect(lru.get('k7'), isNull);
    expect(lru.get('k6'), isNotNull);
    expect(lru.totalBytes, 240);
    expect(lru.clear(), 240);
    expect(lru.length, 0);
  });
}
```

- [ ] **Step 2:** `cd app && flutter test test/util/navigation/dem_tile_grid_offload_test.dart test/services/tile_proxy_terrain_offload_test.dart` → fails to compile (`decodeOffUiIsolate`, `snapshotAround`, `renderTerrainPngOffUi`, `TerrainPngLru` not defined).

- [ ] **Step 3: implementation — `dem_tile_grid.dart`.**
  - Imports: add `import 'dart:isolate';` and `import 'package:meta/meta.dart' show visibleForTesting;` (`meta` is a direct dependency, `pubspec.yaml:49`; the file stays free of Flutter imports so it keeps working in the terrain worker isolate).
  - Above `class DemTileGrid`, add:

```dart
/// One decoded z12 tile, sendable to another isolate.
class DemSnapshotTile {
  const DemSnapshotTile(this.x, this.y, this.width, this.height, this.quantizedU16);
  final int x;
  final int y;
  final int width;
  final int height;
  final Uint16List quantizedU16;
}

/// The tiles a terrain raster render needs, without Dio/archives/futures.
class DemTileSnapshot {
  const DemTileSnapshot(this.tiles);
  final List<DemSnapshotTile> tiles;
}
```

  - Inside `DemTileGrid`, after `maxCachedTiles` (`:150`):

```dart
  /// Tiles kept by [trimMemory] (the 3×3 block a raster render needs).
  static const int trimKeepTiles = 9;

  /// Decode archive/HTTP images in `Isolate.run`. Tests compare both paths.
  @visibleForTesting
  static bool decodeOffUiIsolate = true;

  /// Grid backed only by [snapshot]; never loads anything.
  factory DemTileGrid.fromSnapshot(DemTileSnapshot snapshot) {
    final grid = DemTileGrid();
    for (final t in snapshot.tiles) {
      grid._tiles[(t.x, t.y)] = _DecodedDemTile(
        width: t.width,
        height: t.height,
        quantizedU16: t.quantizedU16,
      );
    }
    return grid;
  }

  int get cachedTileCount => _tiles.length;

  /// The loaded tiles of the 3×3 block centred on z12 tile ([x], [y]).
  DemTileSnapshot snapshotAround(int x, int y) {
    final out = <DemSnapshotTile>[];
    for (var dy = -1; dy <= 1; dy++) {
      final ty = y + dy;
      if (ty < 0 || ty >= _gridSize) continue;
      for (var dx = -1; dx <= 1; dx++) {
        final tx = (((x + dx) % _gridSize) + _gridSize) % _gridSize;
        final t = _tiles[(tx, ty)];
        if (t != null) {
          out.add(DemSnapshotTile(tx, ty, t.width, t.height, t.quantizedU16));
        }
      }
    }
    return DemTileSnapshot(out);
  }

  /// Drops all but the [keepTiles] most recently used tiles (E5, app in
  /// background / memory pressure). Returns how many were dropped. The
  /// `.dem16` slabs on disk stay, so a reload costs < 1 ms per tile.
  int trimMemory({int keepTiles = trimKeepTiles}) {
    var dropped = 0;
    while (_tiles.length > keepTiles) {
      _tiles.remove(_tiles.keys.first);
      dropped++;
    }
    return dropped;
  }
```

  (`DemTileGrid()` in the factory creates an unused `Dio` — a plain object, no socket until a request; acceptable inside a short-lived isolate.)
  - Next to `_decodeImagePureDart` (`:513`), add:

```dart
  static Future<_DecodedDemTile?> _decodeOffUi(Uint8List bytes) {
    if (!decodeOffUiIsolate) return Future.value(_decodeImagePureDart(bytes));
    return Isolate.run(() => _decodeImagePureDart(bytes));
  }
```

  - `:429` `final decoded = _decodeImagePureDart(archiveBytes);` → `final decoded = await _decodeOffUi(archiveBytes);`
  - `:452` `final decoded = _decodeImagePureDart(bytes);` → `final decoded = await _decodeOffUi(bytes);`

- [ ] **Step 4: implementation — `tile_proxy_server.dart`.**
  - `:326` `final Map<String, Uint8List> _generatedPngLru = {};` → `final TerrainPngLru _generatedPngLru = TerrainPngLru();`
  - Replace the block `final cached = _generatedPngLru.remove(cacheKey);` … closing `}` of the `else` (`:353-386`) with:

```dart
    var png = _generatedPngLru.get(cacheKey);
    if (png == null) {
      final scale = 1 << (z - 12);
      final zx = x ~/ scale;
      final zy = y ~/ scale;
      await Future.wait([
        for (var dy = -1; dy <= 1; dy++)
          for (var dx = -1; dx <= 1; dx++)
            dem.ensureTileLoaded(zx + dx, zy + dy),
      ]);
      // E2: render + encode in one hop off the UI isolate.
      png = await renderTerrainPngOffUi(
        kind: kind,
        z: z,
        x: x,
        y: y,
        az: az,
        alt: alt,
        snapshot: dem.snapshotAround(zx, zy),
      );
      if (png == null) {
        request.response.statusCode = HttpStatus.serviceUnavailable;
        return request.response.close();
      }
      _generatedPngLru.put(cacheKey, png);
    }
```

  - Below `_handleTerrainRasterRequest`, add:

```dart
  /// E5: frees the generated terrain PNGs (app in background / memory
  /// pressure). Returns the bytes released.
  int trimMemory() => _generatedPngLru.clear();
```

  - At the end of the file add:

```dart
/// Renders one slope (`kind == 'slope'`) or cast-shadow raster tile and
/// PNG-encodes it. Pure; safe to call in any isolate.
Uint8List? renderTerrainPngSync({
  required String kind,
  required int z,
  required int x,
  required int y,
  required double az,
  required double alt,
  required DemTileSnapshot snapshot,
}) {
  final dem = DemTileGrid.fromSnapshot(snapshot);
  final rgba = kind == 'slope'
      ? renderAvalancheSlopeRgba(z, x, y, dem)
      : renderCastShadowRgba(z, x, y, dem, sunAzimuthDeg: az, sunAltitudeDeg: alt);
  if (rgba == null) return null;
  return encodeRgbaToPng(rgba, 256, 256);
}

/// [renderTerrainPngSync] in `Isolate.run`.
Future<Uint8List?> renderTerrainPngOffUi({
  required String kind,
  required int z,
  required int x,
  required int y,
  required double az,
  required double alt,
  required DemTileSnapshot snapshot,
}) => Isolate.run(
  () => renderTerrainPngSync(
    kind: kind, z: z, x: x, y: y, az: az, alt: alt, snapshot: snapshot,
  ),
);

/// Small LRU of generated terrain PNGs (24 tiles, as before Wave F).
class TerrainPngLru {
  TerrainPngLru({this.maxEntries = 24});

  final int maxEntries;
  final Map<String, Uint8List> _map = <String, Uint8List>{};

  int get length => _map.length;
  int get totalBytes => _map.values.fold(0, (s, b) => s + b.length);

  Uint8List? get(String key) {
    final hit = _map.remove(key);
    if (hit != null) _map[key] = hit;
    return hit;
  }

  void put(String key, Uint8List png) {
    _map.remove(key);
    _map[key] = png;
    while (_map.length > maxEntries) {
      _map.remove(_map.keys.first);
    }
  }

  /// Empties the cache; returns the bytes released.
  int clear() {
    final bytes = totalBytes;
    _map.clear();
    return bytes;
  }
}
```

  The closure passed to `Isolate.run` is created in a top-level function, so it captures only the parameters (all sendable: `String`, `int`, `double`, `DemTileSnapshot` of `Uint16List`).

- [ ] **Step 5:** `cd app && flutter test test/util/navigation/ test/services/tile_proxy_terrain_offload_test.dart test/services/tile_proxy_redirect_test.dart` → `All tests passed!` (`terrain_raster_renderer_test.dart` and `dem_slab_and_spatial_matcher_test.dart` must stay green).
- [ ] **Step 6:** `cd app && flutter analyze lib/util/navigation/dem_tile_grid.dart lib/services/tile_proxy_server.dart test/util/navigation/dem_tile_grid_offload_test.dart test/services/tile_proxy_terrain_offload_test.dart` → `No issues found!`

Edge cases: z outside 12–14 is rejected before (unchanged). A tile still missing after `ensureTileLoaded` (offline, no archive) is simply absent from the snapshot; the renderer then returns `null` or falls back to `primary.pixelElevation` exactly as on the UI isolate (same code, same tiles). `Isolate.run` throwing (should not) propagates to the `HttpServer` handler as before.

What must NOT change: cache keys, `Cache-Control: public, max-age=300`, z-range, `prefetchRadius` / `prefetchCorridor`, the `.dem16` slab format.

**References:** `Isolate.run` (api.dart.dev/dart-isolate/Isolate/run.html — „the computation function … is sent to the new isolate”, closures must capture sendable values only); `terrain_raster_renderer.dart:43, 107, 181`; `test/util/navigation/terrain_raster_renderer_test.dart` (fixture pattern).

---
## Task E5: coming back to the app doesn't freeze it (T12)

**Files:**
- Create `app/lib/util/map/polyline_simplify.dart` (Douglas–Peucker; nothing similar exists in `app/lib` — checked `util/map`, `util/geo`, `util/route`, `util/navigation`).
- Create `app/lib/util/map/nav_resume_sequencer.dart`.
- Modify `app/lib/routes/navigation_screen.dart`: `didChangeAppLifecycleState` (`:2750-2821`), the follow callbacks touched in E0 (`holdCamera` check), plus the new members listed in Contract notes (one field `_resumeSequencer`, helpers `_catchUpCameraAfterResume`, `_pushSourcesAfterResume`, `_trimMemoryForBackground`, override `didHaveMemoryPressure`, import of `nav_resume_sequencer.dart`).
- Uses E2's `DemTileGrid.trimMemory()` and `TileProxyServer.trimMemory()`.
- Tests: create `app/test/util/map/polyline_simplify_test.dart`, `app/test/util/map/nav_resume_sequencer_test.dart`, `app/test/routes/navigation_resume_test.dart`.

**Interfaces:**
- Produces: `List<T> simplifyPolylineMetres<T>(List<T> points, {required double? Function(T) latOf, required double? Function(T) lonOf, double toleranceM = 3, int maxPoints = 2000})`, `List<Wpt> simplifyBreadcrumbForMap(List<Wpt> points)` (consumed by G3 at I-6), `class NavResumeSequencer`, `double approxDistanceMeters(...)`.
- Consumes: `safeMoveCamera` / `safeAnimateCamera` (E0), `NavCameraFollowController.latestLat/latestLon/mapBearing/followEnabled` (G1, read only).

**Current code** (`app/lib/routes/navigation_screen.dart:2750-2821`, resumed branch through the end):

```dart
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _uiVisible = true;
        _powerEngine.setUiForeground(true);
        _radioScheduler.updateState(uiForeground: true);
        unawaited(_positionSource.setForeground(true));
        _syncCompassSamplingRate();
        _syncCoasterTimer();
        // Catch the paused native map up on everything recorded while
        // backgrounded — per-fix pushes are skipped while !_uiVisible.
        _mapSources.pushBreadcrumbSources(
          ref.read(_navProviderInstance).breadcrumb,
        );
        if (!widget.isRecording) {
          final opts = _trackProgress.offTrailOptions.value;
          if (opts.backtrack != null ||
              opts.shortest != null ||
              opts.minClimb != null) {
            _mapSources.pushOffTrailCandidates(
              sheetOpen: _trackProgress.isOffTrailSheetOpen,
              selectedChoice: _trackProgress.selectedOffTrailChoice,
              backtrack: opts.backtrack,
              shortest: opts.shortest,
              minClimb: opts.minClimb,
            );
          } else {
            _mapSources.pushOffTrailSource(
              _trackProgress.offTrailListenable.value,
            );
          }
          if (_pendingOpenOffTrailSheetOnResume &&
              _trackProgress.isOffTrailAlerting) {
            _pendingOpenOffTrailSheetOnResume = false;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _trackProgress.isOffTrailAlerting) {
                unawaited(_openOffTrailSheet());
              }
            });
          }
        }
        _pushRescueSource(_rescueRouteNotifier.value);
        unawaited(
          _radioScheduler.triggerImmediateBurst(
            reason: 'app_resumed',
            forceHeartbeat: true,
          ),
        );
        final curFix = _currentGeoFix();
        if (curFix != null && _liveSync.firstHeartbeatSent) {
          _connectLiveSse(curFix);
        }
      case AppLifecycleState.inactive:
        // (comment unchanged)
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        _uiVisible = false;
        _powerEngine.setUiForeground(false);
        _radioScheduler.updateState(uiForeground: false);
        unawaited(_positionSource.setForeground(false));
        _syncCompassSamplingRate();
        _syncCoasterTimer();
        _liveSync.disconnectLiveSse();
    }
  }
```

What goes wrong today, in order, in the single resume frame: the paused native map is asked to re-encode/re-upload the breadcrumb (whole list when the frozen part is ≥ 250 points behind, `nav_map_sources_controller.dart:244-253`) and the off-trail candidates; at the same time the follow tween (whose ticker did not run while paused, so `_lastLat` is the pre-background position) starts sliding the camera from the old position, 30 pushes/s, while GL surfaces are being re-created.

New sequence on `resumed` (frame 0 = the first frame after resume):
1. Everything that is not map work runs as before (power, radio, position source, compass, coaster, burst, SSE).
2. `NavResumeSequencer.run` sets `holdCamera = true` → the follow callbacks drop camera pushes (the dot widget still moves).
3. Wait for frame 0 to finish (`SchedulerBinding.instance.endOfFrame`), then **250 ms** (`kResumeCameraHold`: the follow tween is 200 ms, so it finishes behind the hold and `_lastLat` reaches the latest fix).
4. Release the hold and catch up **once**: gap between the native camera centre and the latest fix > **200 m** → `safeMoveCamera` (jump, main plan); > **5 m** → `safeAnimateCamera` 300 ms (the recenter duration, `nav_camera_follow_controller.dart:219`); else nothing. Only when follow is on.
5. Wait one more frame, then push breadcrumb, off-trail state, pending off-trail sheet, rescue route — never in the same frame as step 4. The breadcrumb push is simplified (≤ 2 000 points, 3 m) inside `NavMapSourcesController` (I-6, Correction 10).
6. Going to background again at any point cancels the sequence (generation counter); the next resume starts over.

On `paused`/`hidden`/`detached`, and on `didHaveMemoryPressure`: `_demGrid.trimMemory()` (48 → 9 tiles: ≈ 24 MiB → ≈ 4.5 MiB, Correction 4) and `TileProxyServer.trimMemory()` (all generated PNGs, ≤ 24 tiles). „Down to 20 MB” in the main plan becomes these two concrete numbers. The worker isolate's own grid (G3) is out of scope (I-10).

- [ ] **Step 1: failing tests.**

  `app/test/util/map/polyline_simplify_test.dart`:

```dart
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:wanderer/util/map/polyline_simplify.dart';

typedef _P = ({double? lat, double? lon});

List<_P> _simplify(List<_P> pts, {double tol = 3, int max = 2000}) =>
    simplifyPolylineMetres<_P>(
      pts,
      latOf: (p) => p.lat,
      lonOf: (p) => p.lon,
      toleranceM: tol,
      maxPoints: max,
    );

void main() {
  const lat0 = 45.48;
  const lon0 = 25.59;
  const mPerDegLat = 110540.0;

  test('a straight line collapses to its two ends', () {
    final pts = [for (var i = 0; i < 3000; i++) (lat: lat0 + i * 1e-5, lon: lon0)];
    final out = _simplify(pts);
    expect(out, hasLength(2));
    expect(out.first, pts.first);
    expect(out.last, pts.last);
  });

  test('corners bigger than the tolerance are kept', () {
    // 100 m north, 100 m east, 100 m north (an S shape).
    final pts = <_P>[
      (lat: lat0, lon: lon0),
      (lat: lat0 + 50 / mPerDegLat, lon: lon0),
      (lat: lat0 + 100 / mPerDegLat, lon: lon0),
      (lat: lat0 + 100 / mPerDegLat, lon: lon0 + 0.0013),
      (lat: lat0 + 200 / mPerDegLat, lon: lon0 + 0.0013),
    ];
    final out = _simplify(pts);
    expect(out, [pts[0], pts[2], pts[3], pts[4]]);
  });

  test('wiggles below 3 m disappear, above 3 m stay', () {
    List<_P> zig(double ampM) => [
      for (var i = 0; i < 50; i++)
        (lat: lat0 + i * 20 / mPerDegLat, lon: lon0 + (i.isEven ? 0 : ampM / 78000)),
    ];
    expect(_simplify(zig(1)).length, lessThan(5));
    expect(_simplify(zig(8)).length, greaterThan(40));
  });

  test('a long noisy walk is capped at maxPoints, ends kept', () {
    final rnd = math.Random(7);
    var lat = lat0, lon = lon0;
    final pts = <_P>[];
    for (var i = 0; i < 30000; i++) {
      lat += (rnd.nextDouble() - 0.5) * 2e-4;
      lon += (rnd.nextDouble() - 0.5) * 2e-4;
      pts.add((lat: lat, lon: lon));
    }
    final out = _simplify(pts);
    expect(out.length, lessThanOrEqualTo(2000));
    expect(out.length, greaterThanOrEqualTo(2));
    expect(out.first, pts.first);
    expect(out.last, pts.last);
  });

  test('invalid points are dropped, never returned', () {
    final pts = <_P>[
      (lat: lat0, lon: lon0),
      (lat: double.nan, lon: lon0),
      (lat: null, lon: lon0),
      (lat: lat0 + 0.001, lon: double.infinity),
      (lat: 91, lon: lon0),
      (lat: lat0 + 0.002, lon: lon0),
    ];
    final out = _simplify(pts);
    expect(out, [pts[0], pts[5]]);
  });

  test('0, 1 and 2 valid points come back as they are', () {
    expect(_simplify(const []), isEmpty);
    final one = <_P>[(lat: lat0, lon: lon0)];
    expect(_simplify(one), one);
  });

  test('closed loop keeps its far point', () {
    final pts = <_P>[
      (lat: lat0, lon: lon0),
      (lat: lat0 + 0.001, lon: lon0),
      (lat: lat0, lon: lon0),
    ];
    expect(_simplify(pts), pts);
  });

  test('simplifyBreadcrumbForMap works on Wpt and keeps the stored list', () {
    final crumbs = [for (var i = 0; i < 3000; i++) Wpt(lat: lat0 + i * 1e-5, lon: lon0)];
    final out = simplifyBreadcrumbForMap(crumbs);
    expect(out, hasLength(2));
    expect(crumbs, hasLength(3000));
  });
}
```

  `app/test/util/map/nav_resume_sequencer_test.dart`:

```dart
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/map/nav_resume_sequencer.dart';

void main() {
  late List<String> events;
  late List<Completer<void>> frames;
  late List<Completer<void>> delays;
  late NavResumeSequencer seq;

  setUp(() {
    events = <String>[];
    frames = <Completer<void>>[];
    delays = <Completer<void>>[];
    seq = NavResumeSequencer(
      waitForFrame: () {
        events.add('frame');
        return (frames..add(Completer<void>())).last.future;
      },
      delay: (d) {
        events.add('delay ${d.inMilliseconds}');
        return (delays..add(Completer<void>())).last.future;
      },
    );
  });

  Future<void> run() => seq.run(
    catchUpCamera: () => events.add('camera hold=${seq.holdCamera}'),
    pushSources: () => events.add('sources'),
  );

  test('frame → 250 ms hold → camera → next frame → sources', () async {
    final done = run();
    expect(seq.holdCamera, isTrue);
    expect(events, ['frame']);
    frames[0].complete();
    await pumpEventQueue();
    expect(events, ['frame', 'delay 250']);
    expect(seq.holdCamera, isTrue);
    delays[0].complete();
    await pumpEventQueue();
    expect(events, ['frame', 'delay 250', 'camera hold=false', 'frame']);
    frames[1].complete();
    await done;
    expect(events.last, 'sources');
    expect(events.where((e) => e.startsWith('camera')), hasLength(1));
  });

  test('cancel (back to background) stops everything and releases the hold', () async {
    final done = run();
    seq.cancel();
    expect(seq.holdCamera, isFalse);
    frames[0].complete();
    await done;
    expect(events, ['frame']);
  });

  test('a second resume supersedes the first', () async {
    final first = run();
    final second = run();
    frames[0].complete();
    frames[1].complete();
    await first;
    await pumpEventQueue();
    delays.last.complete();
    await pumpEventQueue();
    frames.last.complete();
    await second;
    expect(events.where((e) => e == 'sources'), hasLength(1));
    expect(events.where((e) => e.startsWith('camera')), hasLength(1));
  });

  test('approxDistanceMeters', () {
    expect(approxDistanceMeters(45.48, 25.59, 45.48, 25.59), 0);
    expect(approxDistanceMeters(45.48, 25.59, 45.481, 25.59), closeTo(111.2, 1));
    expect(approxDistanceMeters(45.48, 25.59, 45.48, 25.6), closeTo(779, 5));
    expect(approxDistanceMeters(double.nan, 25.59, 45.48, 25.6).isNaN, isTrue);
  });
}
```

  `app/test/routes/navigation_resume_test.dart` (source-level, like `navigation_screen_safety_wiring_test.dart`):

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final src = File('lib/routes/navigation_screen.dart').readAsStringSync();

  String method(String signature) {
    final start = src.indexOf(signature);
    expect(start, isNot(-1), reason: 'missing $signature');
    final end = src.indexOf('\n  }\n', start);
    return src.substring(start, end);
  }

  test('resume defers map work to the sequencer', () {
    final body = method('void didChangeAppLifecycleState(AppLifecycleState state)');
    final resumed = body.substring(
      body.indexOf('case AppLifecycleState.resumed:'),
      body.indexOf('case AppLifecycleState.inactive:'),
    );
    expect(resumed, contains('_resumeSequencer.run('));
    expect(resumed, contains('catchUpCamera: _catchUpCameraAfterResume'));
    expect(resumed, contains('pushSources: _pushSourcesAfterResume'));
    expect(resumed, isNot(contains('pushBreadcrumbSources')));
    expect(resumed, isNot(contains('pushOffTrail')));
    expect(resumed, isNot(contains('_pushRescueSource')));
    expect(resumed, contains("reason: 'app_resumed'"));
  });

  test('background cancels the sequence, trims memory, keeps SSE disconnect', () {
    final body = method('void didChangeAppLifecycleState(AppLifecycleState state)');
    final bg = body.substring(body.indexOf('case AppLifecycleState.paused:'));
    expect(bg, contains('_resumeSequencer.cancel();'));
    expect(bg, contains('_trimMemoryForBackground();'));
    expect(bg, contains('_liveSync.disconnectLiveSse();'));
  });

  test('sources are pushed only from the deferred helper, which re-checks visibility', () {
    final body = method('void _pushSourcesAfterResume()');
    expect(body, contains('if (!mounted || !_uiVisible) return;'));
    expect(body, contains('_mapSources.pushBreadcrumbSources('));
    expect(body, contains('_pushRescueSource(_rescueRouteNotifier.value);'));
    expect(body, contains('_openOffTrailSheet()'));
  });

  test('camera catch-up jumps when far, uses safe calls only', () {
    final body = method('void _catchUpCameraAfterResume()');
    expect(body, contains('kResumeJumpThresholdM'));
    expect(body, contains('safeMoveCamera('));
    expect(body, contains("tag: 'nav_resume'"));
    expect(body, isNot(contains('.moveCamera(')));
  });

  test('follow callbacks respect the resume hold', () {
    final start = src.indexOf('onMoveCamera: (lat, lon, bearing) {');
    final cb = src.substring(start, src.indexOf('onFollowStateChanged:', start));
    expect('_resumeSequencer.holdCamera'.allMatches(cb), hasLength(2));
  });

  test('memory pressure trims too', () {
    expect(method('void didHaveMemoryPressure()'), contains('_trimMemoryForBackground();'));
    final trim = method('void _trimMemoryForBackground()');
    expect(trim, contains('_demGrid.trimMemory()'));
    expect(trim, contains('tileProxyServerProvider'));
  });
}
```

- [ ] **Step 2:** `cd app && flutter test test/util/map/polyline_simplify_test.dart test/util/map/nav_resume_sequencer_test.dart test/routes/navigation_resume_test.dart` → the first two fail to compile (files missing); the source test fails (`missing void _pushSourcesAfterResume()` / `Expected: contains '_resumeSequencer.run('`).

- [ ] **Step 3: implementation — `app/lib/util/map/polyline_simplify.dart`:**

```dart
/// Douglas–Peucker simplification in metres (Wave F E5). Used only for what
/// is sent to the native map; stored tracks are never simplified.
library;

import 'dart:math' as math;

import 'package:gpx/gpx.dart';

/// 3 m: below GPS noise on a phone, invisible at hiking zooms.
const double kBreadcrumbSimplifyToleranceM = 3.0;

/// 2 000 points: one GeoJSON update of ≈ 50 KB, well under a frame of encode.
const int kBreadcrumbMapMaxPoints = 2000;

/// Tolerance doublings before falling back to uniform decimation
/// (3 m · 2¹² ≈ 12 km — far beyond any real need).
const int _kMaxToleranceDoublings = 12;

const double _kMetresPerDegLat = 110540.0;
const double _kMetresPerDegLonAtEquator = 111320.0;

/// Drops points with a null/non-finite/out-of-range coordinate, then keeps
/// the Douglas–Peucker subset for [toleranceM], doubling the tolerance until
/// the result has at most [maxPoints] points. First and last valid points are
/// always kept. Returns the original objects, in order.
List<T> simplifyPolylineMetres<T>(
  List<T> points, {
  required double? Function(T) latOf,
  required double? Function(T) lonOf,
  double toleranceM = kBreadcrumbSimplifyToleranceM,
  int maxPoints = kBreadcrumbMapMaxPoints,
}) {
  assert(maxPoints >= 2);
  final valid = <T>[];
  final lats = <double>[];
  final lons = <double>[];
  for (final p in points) {
    final lat = latOf(p);
    final lon = lonOf(p);
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) continue;
    if (lat.abs() > 90 || lon.abs() > 180) continue;
    valid.add(p);
    lats.add(lat);
    lons.add(lon);
  }
  if (valid.length <= 2) return valid;

  // Local equirectangular projection around the first point: < 0.5 % error
  // over a day's hike, plenty for a 3 m tolerance.
  final kx = _kMetresPerDegLonAtEquator * math.cos(lats.first * math.pi / 180);
  final xs = <double>[for (final lon in lons) (lon - lons.first) * kx];
  final ys = <double>[for (final lat in lats) (lat - lats.first) * _kMetresPerDegLat];

  var tol = toleranceM;
  for (var i = 0; i <= _kMaxToleranceDoublings; i++) {
    final keep = _douglasPeucker(xs, ys, tol);
    if (keep.length <= maxPoints) return <T>[for (final k in keep) valid[k]];
    tol *= 2;
  }
  return _decimate(valid, maxPoints);
}

/// [simplifyPolylineMetres] for a GPX breadcrumb.
List<Wpt> simplifyBreadcrumbForMap(List<Wpt> points) =>
    simplifyPolylineMetres<Wpt>(points, latOf: (p) => p.lat, lonOf: (p) => p.lon);

List<int> _douglasPeucker(List<double> xs, List<double> ys, double tol) {
  final n = xs.length;
  final keep = List<bool>.filled(n, false);
  keep[0] = true;
  keep[n - 1] = true;
  final tol2 = tol * tol;
  final stack = <int>[0, n - 1];
  while (stack.isNotEmpty) {
    final last = stack.removeLast();
    final first = stack.removeLast();
    var maxD2 = -1.0;
    var index = -1;
    for (var i = first + 1; i < last; i++) {
      final d2 = _segmentDistance2(xs[i], ys[i], xs[first], ys[first], xs[last], ys[last]);
      if (d2 > maxD2) {
        maxD2 = d2;
        index = i;
      }
    }
    if (index != -1 && maxD2 > tol2) {
      keep[index] = true;
      stack
        ..add(first)
        ..add(index)
        ..add(index)
        ..add(last);
    }
  }
  return <int>[for (var i = 0; i < n; i++) if (keep[i]) i];
}

/// Squared distance from (px, py) to segment a–b (to point a when a == b).
double _segmentDistance2(double px, double py, double ax, double ay, double bx, double by) {
  final dx = bx - ax;
  final dy = by - ay;
  final len2 = dx * dx + dy * dy;
  var t = len2 == 0 ? 0.0 : ((px - ax) * dx + (py - ay) * dy) / len2;
  t = t.clamp(0.0, 1.0);
  final cx = ax + t * dx - px;
  final cy = ay + t * dy - py;
  return cx * cx + cy * cy;
}

List<T> _decimate<T>(List<T> pts, int maxPoints) {
  final step = (pts.length - 1) / (maxPoints - 1);
  return <T>[for (var i = 0; i < maxPoints; i++) pts[(i * step).round()]];
}
```

- [ ] **Step 4: implementation — `app/lib/util/map/nav_resume_sequencer.dart`:**

```dart
/// Orders the map work after the app returns to the foreground during
/// navigation (Wave F E5, T12): first frame → camera hold → one camera
/// catch-up → next frame → source pushes.
library;

import 'dart:math' as math;

import 'package:flutter/scheduler.dart';

/// Follow tween is 200 ms; holding 250 ms lets it finish unseen.
const Duration kResumeCameraHold = Duration(milliseconds: 250);

/// Main plan: jump (no animation) when the camera is more than 200 m off.
const double kResumeJumpThresholdM = 200.0;

/// Below this the camera is already where the user is.
const double kResumeNudgeThresholdM = 5.0;

class NavResumeSequencer {
  NavResumeSequencer({
    Future<void> Function()? waitForFrame,
    Future<void> Function(Duration)? delay,
  }) : _waitForFrame = waitForFrame ?? _endOfFrame,
       _delay = delay ?? Future<void>.delayed;

  final Future<void> Function() _waitForFrame;
  final Future<void> Function(Duration) _delay;
  int _generation = 0;
  bool _holdCamera = false;

  /// True while camera pushes from the follow controller must be dropped.
  bool get holdCamera => _holdCamera;

  Future<void> run({
    required void Function() catchUpCamera,
    required void Function() pushSources,
  }) async {
    final gen = ++_generation;
    _holdCamera = true;
    await _waitForFrame();
    if (gen != _generation) return;
    await _delay(kResumeCameraHold);
    if (gen != _generation) return;
    _holdCamera = false;
    catchUpCamera();
    await _waitForFrame();
    if (gen != _generation) return;
    pushSources();
  }

  /// Back to background: forget the pending steps and release the hold.
  void cancel() {
    _generation++;
    _holdCamera = false;
  }

  static Future<void> _endOfFrame() => SchedulerBinding.instance.endOfFrame;
}

/// Equirectangular distance in metres; NaN in → NaN out.
double approxDistanceMeters(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  final phi = (lat1 + lat2) / 2 * math.pi / 180;
  final dx = (lon2 - lon1) * math.pi / 180 * math.cos(phi);
  final dy = (lat2 - lat1) * math.pi / 180;
  return r * math.sqrt(dx * dx + dy * dy);
}
```

  (`SchedulerBinding.endOfFrame` schedules a frame when none is pending, so it never hangs while the app is visible.)

- [ ] **Step 5: implementation — `navigation_screen.dart`.**
  - Import (if not already added in E0 Step 5): `import 'package:wanderer/util/map/nav_resume_sequencer.dart';`.
  - Field, next to `bool _pendingOpenOffTrailSheetOnResume = false;` (`:293`):

```dart
  // E5 (T12): orders map work after a resume (frame → camera → sources).
  final NavResumeSequencer _resumeSequencer = NavResumeSequencer();
```

  - The follow callbacks already contain `if (_resumeSequencer.holdCamera) return;` (E0 Step 5).
  - Replace `didChangeAppLifecycleState` with:

```dart
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _uiVisible = true;
        _powerEngine.setUiForeground(true);
        _radioScheduler.updateState(uiForeground: true);
        unawaited(_positionSource.setForeground(true));
        _syncCompassSamplingRate();
        _syncCoasterTimer();
        // E5 (T12): never re-push map sources and move the camera in the
        // resume frame. Let it render, hold the follow camera for 250 ms,
        // catch the camera up once, and push the sources one frame later.
        unawaited(
          _resumeSequencer.run(
            catchUpCamera: _catchUpCameraAfterResume,
            pushSources: _pushSourcesAfterResume,
          ),
        );
        unawaited(
          _radioScheduler.triggerImmediateBurst(
            reason: 'app_resumed',
            forceHeartbeat: true,
          ),
        );
        final curFix = _currentGeoFix();
        if (curFix != null && _liveSync.firstHeartbeatSent) {
          _connectLiveSse(curFix);
        }
      case AppLifecycleState.inactive:
        // Transient (notification shade, incoming call, app-switcher peek) —
        // treating it as background used to bounce tracelet through a full
        // native setConfig round-trip and kill/restart the heading sensor on
        // every shade pull. A real background always delivers paused/hidden
        // right after, so doing nothing here loses nothing.
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        _resumeSequencer.cancel();
        _uiVisible = false;
        _powerEngine.setUiForeground(false);
        _radioScheduler.updateState(uiForeground: false);
        unawaited(_positionSource.setForeground(false));
        _syncCompassSamplingRate();
        _syncCoasterTimer();
        _liveSync.disconnectLiveSse();
        _trimMemoryForBackground();
    }
  }

  @override
  void didHaveMemoryPressure() {
    super.didHaveMemoryPressure();
    _trimMemoryForBackground();
  }

  /// E5: one camera move to where the user is now — a jump when the camera
  /// is more than 200 m away, a short animation when it is a few metres off.
  void _catchUpCameraAfterResume() {
    if (!mounted || !_uiVisible || !_cameraFollow.followEnabled) return;
    final controller = _controller;
    final lat = _cameraFollow.latestLat;
    final lon = _cameraFollow.latestLon;
    if (controller == null || lat == null || lon == null) return;
    final target = ml.Geographic(lat: lat, lon: lon);
    final current = controller.camera?.center;
    final gap = current == null
        ? double.infinity
        : approxDistanceMeters(current.lat, current.lon, lat, lon);
    if (gap > kResumeJumpThresholdM) {
      unawaited(
        controller.safeMoveCamera(
          center: target,
          bearing: _cameraFollow.mapBearing,
          tag: 'nav_resume',
        ),
      );
    } else if (gap > kResumeNudgeThresholdM) {
      unawaited(
        controller.safeAnimateCamera(
          center: target,
          bearing: _cameraFollow.mapBearing,
          nativeDuration: const Duration(milliseconds: 300),
          tag: 'nav_resume',
        ),
      );
    }
  }

  /// E5: catches the native map up on everything recorded while
  /// backgrounded (per-fix pushes are skipped while !_uiVisible). Runs one
  /// frame after the camera catch-up.
  void _pushSourcesAfterResume() {
    if (!mounted || !_uiVisible) return;
    _mapSources.pushBreadcrumbSources(
      ref.read(_navProviderInstance).breadcrumb,
    );
    if (!widget.isRecording) {
      final opts = _trackProgress.offTrailOptions.value;
      if (opts.backtrack != null ||
          opts.shortest != null ||
          opts.minClimb != null) {
        _mapSources.pushOffTrailCandidates(
          sheetOpen: _trackProgress.isOffTrailSheetOpen,
          selectedChoice: _trackProgress.selectedOffTrailChoice,
          backtrack: opts.backtrack,
          shortest: opts.shortest,
          minClimb: opts.minClimb,
        );
      } else {
        _mapSources.pushOffTrailSource(
          _trackProgress.offTrailListenable.value,
        );
      }
      if (_pendingOpenOffTrailSheetOnResume &&
          _trackProgress.isOffTrailAlerting) {
        _pendingOpenOffTrailSheetOnResume = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _trackProgress.isOffTrailAlerting) {
            unawaited(_openOffTrailSheet());
          }
        });
      }
    }
    _pushRescueSource(_rescueRouteNotifier.value);
  }

  /// E5: shrinks what iOS sees when deciding to kill a suspended app:
  /// DEM tiles 48 → 9 (≈ 24 → 4.5 MiB) and all generated terrain PNGs.
  void _trimMemoryForBackground() {
    _demGrid.trimMemory();
    ref.read(tileProxyServerProvider)?.trimMemory();
  }
```

  Notes: `controller.camera` is the cached `MapCamera?` getter (`map_controller.dart`), no platform call. The per-fix breadcrumb listener (`:3181-3190`) is unchanged: once `_uiVisible` is true it pushes the tail every fix; during the ≤ 2 frames + 250 ms before `_pushSourcesAfterResume` runs, the tail push sees `full.length - frozenCount >= 250` and does the full push itself — that is why I-6 (simplify inside the controller) matters more than the deferral; with I-6 that push is ≤ 2 000 points.

- [ ] **Step 6:** `cd app && flutter test test/util/map/ test/routes/navigation_resume_test.dart test/routes/navigation_screen_safety_wiring_test.dart test/services/navigation/nav_map_sources_controller_test.dart` → `All tests passed!`
- [ ] **Step 7:** `cd app && flutter analyze lib/util/map/polyline_simplify.dart lib/util/map/nav_resume_sequencer.dart lib/routes/navigation_screen.dart test/util/map/polyline_simplify_test.dart test/util/map/nav_resume_sequencer_test.dart test/routes/navigation_resume_test.dart` → `No issues found!`

Edge cases: resume while the off-trail sheet must open → it now opens one frame + 250 ms later than before (was: one frame) — acceptable, the alert sound/vibration is independent. Recording mode (`widget.isRecording`) → only breadcrumb + rescue, as before. `_controller == null` (map not created yet after a cold restore) → no catch-up; the map's `initCenter` handles it. A NaN fix → `safeMoveCamera` skips and logs `nav_resume`. Follow off (user panned, or safe start) → no camera move at all. `hidden` then `paused` → cancel/trim run twice, both idempotent.

What must NOT change: the order and content of the non-map work in `resumed`; `_liveSync.disconnectLiveSse()` (G4); the `inactive` no-op; the per-fix breadcrumb listener.

**References:** `SchedulerBinding.endOfFrame` (api.flutter.dev/flutter/scheduler/SchedulerBinding/endOfFrame.html); `WidgetsBindingObserver.didHaveMemoryPressure` (api.flutter.dev/flutter/widgets/WidgetsBindingObserver/didHaveMemoryPressure.html); Douglas & Peucker 1973 (iterative form).

---

## Task E1 (part b): „Trimite jurnalul de erori” in Despre

**Files:**
- Modify `app/lib/routes/settings_about_screen.dart` (constructor, state, one new row after the bug-report row `:96-101`, imports).
- Test: create `app/test/routes/settings_about_error_log_test.dart`.

**Interfaces:** consumes `buildErrorLogBundle` (E1a), `CrashLoopGuard.instance.filePath()` (E0b), `CrashLog.instance.record` (E1a), `l10n.crash_log_share` (Step 0), `l10n.something_went_wrong` (exists). C-6 `NavTrace.instance.files()` via `TODO(wave-f-integration)` (I-9). Share capability: `share_plus 12.0.2` and `archive 4.0.9` are already dependencies (`pubspec.yaml:10, 60`); same pattern as `settings_account_screen.dart:190-197`. No new dependency.

**Current code** (`app/lib/routes/settings_about_screen.dart:14-23, 96-102`):

```dart
class SettingsAboutScreen extends StatefulWidget {
  const SettingsAboutScreen({super.key});
...
class _SettingsAboutScreenState extends State<SettingsAboutScreen> {
  // Held in state so a rebuild (theme switch) doesn't re-query the platform.
  final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();
...
              ListTile(
                leading: const FaIcon(FontAwesomeIcons.bug, size: 18),
                title: Text(l10n.about_report_bug),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => _open(_bugReportUri(version)),
              ),
              const Divider(),
```

Placement: directly below „Raportează o problemă” (same group: reporting a problem), above the Divider before privacy/licence.

- [ ] **Step 1: failing test** — create `app/test/routes/settings_about_error_log_test.dart`:

```dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/routes/settings_about_screen.dart';

Widget _app(SettingsAboutScreen screen) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('ro'),
  home: screen,
);

void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'app',
      packageName: 'pkg',
      version: '0.2.1',
      buildNumber: '33',
      buildSignature: '',
    );
  });

  testWidgets('the row shares the zipped error log', (tester) async {
    File? shared;
    await tester.pumpWidget(_app(SettingsAboutScreen(
      buildErrorLog: () async => File('error-log.zip'),
      shareErrorLog: (file, origin) async => shared = file,
    )));
    await tester.pumpAndSettle();

    final row = find.text('Trimite jurnalul de erori');
    expect(row, findsOneWidget);
    // Directly below the bug-report row.
    final bugY = tester.getTopLeft(find.byType(ListTile).at(2)).dy;
    final rowY = tester.getTopLeft(find.ancestor(of: row, matching: find.byType(ListTile))).dy;
    expect(rowY, greaterThan(bugY));

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(shared?.path, 'error-log.zip');
  });

  testWidgets('a failure shows the generic error toast', (tester) async {
    await tester.pumpWidget(_app(SettingsAboutScreen(
      buildErrorLog: () async => throw const FileSystemException('disk'),
      shareErrorLog: (file, origin) async {},
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trimite jurnalul de erori'));
    await tester.pumpAndSettle();
    expect(find.text('Ceva nu a mers bine'), findsOneWidget);
  });
}
```

- [ ] **Step 2:** `cd app && flutter test test/routes/settings_about_error_log_test.dart` → fails to compile (`No named parameter with the name 'buildErrorLog'`). (Requires Step 0's `crash_log_share` key; without it the failure is `The getter 'crash_log_share' isn't defined`.)

- [ ] **Step 3: implementation.**
  - Imports: add `import 'dart:io';`, `import 'package:share_plus/share_plus.dart';`, `import 'package:wanderer/util/crash_log.dart';`, `import 'package:wanderer/util/crash_loop_guard.dart';`.
  - Constructor:

```dart
class SettingsAboutScreen extends StatefulWidget {
  const SettingsAboutScreen({super.key, this.buildErrorLog, this.shareErrorLog});

  /// Tests only; default zips crash_log.jsonl, launches.json and the nav
  /// trace files.
  @visibleForTesting
  final Future<File> Function()? buildErrorLog;

  /// Tests only; default opens the system share sheet.
  @visibleForTesting
  final Future<void> Function(File file, Rect? origin)? shareErrorLog;
```

  - State, below `_packageInfo`:

```dart
  bool _sharingLog = false;

  Future<File> _defaultBuildErrorLog() async {
    final extra = <String>[await CrashLoopGuard.instance.filePath()];
    // TODO(wave-f-integration): add the C-6 field trace (G1):
    //   extra.addAll(await NavTrace.instance.files());
    return buildErrorLogBundle(extraPaths: extra);
  }

  Future<void> _defaultShareErrorLog(File file, Rect? origin) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/zip')],
        sharePositionOrigin: origin,
      ),
    );
  }

  Future<void> _shareErrorLog(BuildContext tileContext, AppLocalizations l10n) async {
    if (_sharingLog) return;
    // iPad needs an anchor for the share popover.
    final box = tileContext.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sharingLog = true);
    try {
      final file = await (widget.buildErrorLog ?? _defaultBuildErrorLog)();
      await (widget.shareErrorLog ?? _defaultShareErrorLog)(file, origin);
    } catch (e) {
      CrashLog.instance.record(
        'note',
        'error log share failed',
        data: <String, Object?>{'error': '$e'},
      );
      messenger.showSnackBar(SnackBar(content: Text(l10n.something_went_wrong)));
    } finally {
      if (mounted) setState(() => _sharingLog = false);
    }
  }
```

  - New row, inserted between the bug-report `ListTile` (`:96-101`) and `const Divider(),` (`:102`):

```dart
              Builder(
                builder: (tileContext) => ListTile(
                  leading: const FaIcon(FontAwesomeIcons.fileExport, size: 18),
                  title: Text(l10n.crash_log_share),
                  trailing: _sharingLog
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.ios_share, size: 18),
                  onTap: _sharingLog
                      ? null
                      : () => _shareErrorLog(tileContext, l10n),
                ),
              ),
```

  (`visibleForTesting` comes through `package:flutter/material.dart` → `foundation.dart`. The router builds `const SettingsAboutScreen()`; both new parameters are optional, so it still compiles.)

- [ ] **Step 4:** `cd app && flutter test test/routes/settings_about_error_log_test.dart test/routes/settings_screen_test.dart` → `All tests passed!`
- [ ] **Step 5:** `cd app && flutter analyze lib/routes/settings_about_screen.dart test/routes/settings_about_error_log_test.dart` → `No issues found!`

Edge cases: nothing logged yet → the zip contains an empty or missing `crash_log.jsonl` (missing files are skipped; `buildErrorLogBundle` still writes a valid zip). User cancels the share sheet → `share()` returns normally, no toast. Double tap → second tap ignored while busy. The zip contains no coordinates beyond what `bad_camera` lines carry and the C-6 trace; the user decides where to send it (nothing is uploaded).

What must NOT change: the other rows, `_bugReportUri`, version text.

**References:** `share_plus-12.0.2/lib/share_plus.dart` (`ShareParams.sharePositionOrigin`, required on iPad); `settings_account_screen.dart:181-213`.

---

## Task E3: maps that don't go black

**Files:** none edited in this stream. Two items are decisions (Open questions 1 and 2, defaults: no change) and one is an Integration note for G3's file (I-7).

**Current code:**
- Navigation map options `navigation_screen.dart:3291-3292`: `androidTextureMode: false, androidMode: ml.AndroidPlatformViewMode.hc,`.
- `maplibre_platform_interface-0.3.7/lib/src/options/android_platform_view_mode.dart`: `tlhc_vd`, `tlhc_hc` („Texture Layer Hybrid Composition … falls back to Hybrid Composition”), `hc`, `vd`; the TLHC modes only apply with `androidTextureMode: true` (`map_options.dart` doc of `androidTextureMode`).
- Map tab hibernation `map_screen.dart:697-704` (drops the controller) and `:755-757` (`else if (isNavHibernating) ColoredBox(...)`).
- Reroute sync fallback `nav_track_progress_controller.dart:892-916` (`// Synchronous fallback when worker is not spawned (e.g. first ~40ms or unit tests).` then `OffTrailRouter.compute` per mode on the calling isolate). The worker is spawned in an `unawaited` closure (`:262-300`); if `NavTerrainWorkerIsolate.spawn` throws, `_terrainWorker` stays `null` for the whole hike and **every** reroute runs A* on the UI isolate (two modes while the Abatere sheet is open).

Trade-offs found:

| Option | Gain | Cost |
|---|---|---|
| Android `tlhc_hc` + `androidTextureMode: true` for navigation | Flutter composes the map as a texture, no HC thread hop; fewer „black frame” artefacts on some GPUs when overlays animate | Measured 76 % of a core on `TextureViewRend` while panning (`trail_map.dart:195-205`); navigation moves the camera ~30×/s; more battery on a 6-h hike; no evidence HC caused T5/T12 (iOS abort) |
| Keep map-tab map alive (`Offstage` + `TickerMode(false)`) | No GL re-create when navigation ends | Two live GL maps during navigation (memory, the thing E5 trims for iOS), contradicts G6.2 |
| Skip sync A* when the worker was requested (I-7) | No multi-hundred-ms UI stalls from rerouting in the field | Reroute arrives only after the worker is up (first ~40 ms) or after a retry |

- [ ] **Step 1:** Nothing to implement here. Record the decisions from Open questions 1–2 in the verification notes; I-7 is applied by the integrator/G3.

**References:** `maplibre_platform_interface-0.3.7/lib/src/options/android_platform_view_mode.dart:1-30`; Flutter „Hosting native Android views” (docs.flutter.dev/platform-integration/android/platform-views — HC vs TLHC trade-offs).

---

## Integration notes

Every `TODO(wave-f-integration)` and cross-stream change this stream needs, with exact code.

**I-1 — `lib/main.dart` (owner G4): crash logging + crash-loop guard first.** After `WidgetsFlutterBinding.ensureInitialized();` (`:58`):

```dart
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Wave F E1/E0b: before anything that can crash (store, proxy, restore).
  await installCrashLogging();
  await CrashLoopGuard.instance.onLaunch();
```

Imports: `package:wanderer/util/crash_log.dart`, `package:wanderer/util/crash_loop_guard.dart`. Both calls never throw. Cost: two small file reads/writes (< 5 ms).

**I-2 — safe start and other camera calls in `navigation_screen.dart` / unowned files.**
- Safe start, in `initState` directly after the `_cameraFollow = NavCameraFollowController(...);` statement (`:405-424`):

```dart
    // Wave F E0b: two crashes in a row → restore the session, but open the
    // map without follow camera and terrain overlays. The recenter arrow
    // turns follow back on.
    final safeStart = CrashLoopGuard.instance.isSafeStart;
    if (safeStart) _cameraFollow.onPanStart();
```

  and at `:476` `ref.read(tileProxyServerProvider)?.terrainDemGrid = _demGrid;` → `if (!safeStart) ref.read(tileProxyServerProvider)?.terrainDemGrid = _demGrid;` (both statements are in `initState`, `:392-480`, so the local `safeStart` is in scope), and in `onMapCreated` (`:3295-3298`) `if (ref.read(map3dProvider))` → `if (ref.read(map3dProvider) && !CrashLoopGuard.instance.isSafeStart)`.
  Banner, as the last child of the map `Stack` inside `PopScope` (`:3259+`):

```dart
                ValueListenableBuilder<bool>(
                  valueListenable: CrashLoopGuard.instance.safeStartListenable,
                  builder: (context, safe, _) => !safe
                      ? const SizedBox.shrink()
                      : SafeArea(
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Material(
                                color: Theme.of(context).colorScheme.errorContainer,
                                borderRadius: BorderRadius.circular(12),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Text(
                                    AppLocalizations.of(context)!.nav_safe_start_banner,
                                    style: TextStyle(
                                      color: Theme.of(context).colorScheme.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                ),
```

  (The banner hides itself after 2 min alive — `markAlive` flips the listenable; G6 may restyle it.)
- `:2664` (G1, `_openPeakFinderSheet`): `_controller?.animateCamera(center: …, nativeDuration: …)` → `unawaited(_controller?.safeAnimateCamera(center: …, nativeDuration: …, tag: 'peak_finder'))`.
- `util/map/terrain_3d.dart:12`: `controller.animateCamera(pitch: …, nativeDuration: …)` → `controller.safeAnimateCamera(pitch: …, nativeDuration: …, tag: 'terrain_3d')` (keep its try/catch).
- `components/map/map_ui_controls.dart:97`: → `safeAnimateCamera(center: …, bearing: 0, nativeDuration: …, tag: 'compass_reset')`.
- `components/base/trail_map.dart:252` → `safeAnimateCamera(…, tag: 'trail_map_double_tap')`; `:185` `initCenter:` → `safeInitCenter([if (trail.lat != null && trail.lon != null) ml.Geographic(lat: trail.lat!, lon: trail.lon!)], fallback: const ml.Geographic(lat: 45.9, lon: 25.0))`.
- `components/base/trail_collection_map.dart:219-221`: `initCenter: widget.initCenter ?? const ml.Geographic(lat: 45.9, lon: 25.0),` → `initCenter: safeInitCenter([widget.initCenter], fallback: const ml.Geographic(lat: 45.9, lon: 25.0)),`; `initZoom: widget.initZoom ?? 6.5,` → `initZoom: safeInitZoom(widget.initZoom, fallback: 6.5),`.
- `routes/trail_detail_map_screen.dart:64` → `safeAnimateCamera(zoom: …, nativeDuration: …, tag: 'trail_detail_zoom')`.
- `routes/route_planner_screen.dart:296` → `tag: 'planner_gps'`; `:547` → `tag: 'planner_search'`; `:396-402` wrap the existing `initCenter:` conditional unchanged as the single candidate: `initCenter: safeInitCenter([widget.initialCenter.lat == 0 && widget.initialCenter.lon == 0 ? const ml.Geographic(lat: 45.9, lon: 25.0) : widget.initialCenter], fallback: const ml.Geographic(lat: 45.9, lon: 25.0)),` (`initZoom` there is constant 6.5/14 — no change).
- `routes/profile_trail_map_screen.dart:267` → `tag: 'profile_bbox'`; `:461` → `tag: 'profile_search'`; `:623` → `tag: 'profile_cluster'`; `:724` → `tag: 'profile_settings_location'`.

**I-3 — `util/map/reliable_fit_bounds.dart:29-42` (no owner): every fit goes through `safeFitBounds`.**

```dart
  Future<void> fitBoundsKeepingRotation({
    required ml.LngLatBounds bounds,
    EdgeInsets padding = EdgeInsets.zero,
    Duration nativeDuration = const Duration(seconds: 2),
  }) {
    final camera = getCamera();
    return safeFitBounds(
      bounds: bounds,
      bearing: camera.bearing,
      pitch: camera.pitch,
      padding: padding,
      nativeDuration: nativeDuration,
      tag: 'fit_bounds',
    );
  }
```

  (+ `import 'package:wanderer/util/map/safe_camera.dart';`). `test/util/map/reliable_fit_bounds_test.dart` stays green: its fake overrides `fitBounds` and `getCamera`; add `ml.MapCamera? get camera => null;` to the fake if `noSuchMethod` returns a non-null mock for the getter.

**I-4 — lint test (after I-2/I-3): no direct camera call outside `safe_camera.dart`.** Create `app/test/util/map/safe_camera_lint_test.dart`:

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no direct moveCamera/animateCamera/fitBounds outside safe_camera.dart', () {
    final pattern = RegExp(r'[.?]\s*(moveCamera|animateCamera|fitBounds)\(');
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      if (f.path.endsWith('safe_camera.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trimLeft();
        if (line.startsWith('//') || line.startsWith('///')) continue;
        if (pattern.hasMatch(lines[i])) offenders.add('${f.path}:${i + 1}');
      }
    }
    expect(offenders, isEmpty);
  });
}
```

  Run `cd app && flutter test test/util/map/safe_camera_lint_test.dart` → passes only when all I-2/I-3 replacements are in. (`safeMoveCamera(` does not match: the pattern needs `.`/`?.` directly before the name.) Multi-line calls written as `controller\n  .moveCamera(` are caught too because the `.` sits on the same line as the name.

**I-5 — `util/navigation/gps_pace_coaster.dart` (no owner; G3 coordinates): guard the along-track value.**
- `:89` `final clampedMatched = matchedAlongM.clamp(0.0, totalDistanceM);` →

```dart
    // Wave F E0: a NaN matched distance must never become the coast origin
    // (`double.nan.clamp(...)` is NaN and would stick in _effectiveAlongM).
    final clampedMatched = matchedAlongM.isFinite
        ? matchedAlongM.clamp(0.0, totalDistanceM)
        : _effectiveAlongM;
```

- `:253` `if (trackPoints.length == 1 || alongM <= trackPoints.first.distanceM) {` → `if (trackPoints.length == 1 || alongM.isNaN || alongM <= trackPoints.first.distanceM) {` (±∞ is already handled by the two end checks).
- Test (G3 adds to its coaster tests): `GpsPaceCoaster(points).ingestFix(..., matchedAlongM: double.nan, ...)` then `tickCoasting` → snapshot `lat`/`lon` finite; `interpolateAt(double.nan)` → first track point.

**I-6 — `services/navigation/nav_map_sources_controller.dart` (G3): simplify the frozen breadcrumb for the map.** In `pushBreadcrumbSources` (`:244-246`):

```dart
    if (pts.length - _frozenCount >= breadcrumbTailMax) {
      // Wave F E5: the frozen part goes to native simplified (3 m, ≤ 2 000
      // points); the stored breadcrumb is untouched.
      final data = breadcrumbGeoJson(simplifyBreadcrumbForMap(pts));
```

  and in `initBreadcrumbLayers` (`:344-348`): `data: breadcrumbGeoJson(simplifyBreadcrumbForMap(breadcrumb)),`. `_frozenCount` keeps counting **unsimplified** points (`= pts.length`), so the tail logic is unchanged. Also make `breadcrumbGeoJson` skip non-finite points (`for (final p in pts) if (p.lat != null && p.lon != null && p.lat!.isFinite && p.lon!.isFinite) <double>[p.lon!, p.lat!]`) so a NaN crumb cannot make `jsonEncode` throw inside the tail push. Import `package:wanderer/util/map/polyline_simplify.dart`. Existing `nav_map_sources_controller_test.dart` roll test: frozen data now has fewer coordinates for a straight synthetic line — update its expected coordinate count to the simplified count (2 for a straight line).

**I-7 — `services/navigation/nav_track_progress_controller.dart` (G3): no A* on the UI isolate when a worker was requested; retry spawning.**
- New fields next to `NavTerrainWorkerIsolate? _terrainWorker;` (`:140`):

```dart
  // Wave F E3: once a worker was requested, reroutes never fall back to A*
  // on the UI isolate; a failed spawn is retried at most every 30 s.
  bool _terrainWorkerRequested = false;
  DateTime? _terrainWorkerFailedAt;
  VoidCallback? _retryTerrainWorkerSpawn;
  static const Duration _kWorkerRetryInterval = Duration(seconds: 30);
```

- In `initTrailNavigation`, replace `unawaited(() async { … }());` (`:262-300`) by moving its body into a local closure and wrapping the spawn in `try`:

```dart
    _terrainWorkerRequested = true;
    Future<void> spawn() async {
      try {
        // … the existing body from `final supportDirPath = …` through
        // `if (_isActive()) { updateSolarForecast(); }` unchanged …
        _terrainWorkerFailedAt = null;
      } catch (e) {
        _terrainWorkerFailedAt = _clock();
        CrashLog.instance.record('note', 'terrain worker spawn failed', data: {'error': '$e'});
      }
    }
    _retryTerrainWorkerSpawn = () => unawaited(spawn());
    unawaited(spawn());
```

- In `recomputeOffTrailReroute`, directly before `// Synchronous fallback when worker is not spawned …` (`:892`):

```dart
    if (_terrainWorkerRequested) {
      final failedAt = _terrainWorkerFailedAt;
      if (failedAt != null &&
          _clock().difference(failedAt) >= _kWorkerRetryInterval) {
        _terrainWorkerFailedAt = null;
        _retryTerrainWorkerSpawn?.call();
      }
      return; // backtrack candidate above is still published
    }
```

  `spawnWorker: false` (unit tests) never sets `_terrainWorkerRequested`, so their synchronous path is unchanged. Check that `_refreshBacktrackCandidate()` + `_publishOffTrailOptions()` still run for the skipped case (call `_publishOffTrailOptions();` before `return` if the Abatere sheet must show backtrack alone).

**I-8 — C7 restore prompt (G3): use the guard and the log.** Where G3 decides between silent restore and „Continui tura?”: `if (CrashLoopGuard.instance.consecutiveShortLaunches >= 2) { /* show nav_continue_session_title / _body */ }`. On „Nu”: G3 deletes the saved session, then `await CrashLoopGuard.instance.markSessionCleared();`. When restore validation drops a bad value: `CrashLog.instance.record('bad_session', 'dropped invalid restored value', data: {'field': name, 'value': value});`.

**I-9 — C-6 trace in the error-log zip (after G1's `nav_trace.dart` lands).** In `settings_about_screen.dart` `_defaultBuildErrorLog`, replace the TODO comment with `extra.addAll(await NavTrace.instance.files());` and add `import 'package:wanderer/util/navigation/nav_trace.dart';`.

**I-10 — optional follow-ups for other streams.**
- G1 (`nav_camera_follow_controller.dart`, A3): in `animateMarkerTo` (`:157`), when `_lastLat`/`_lastLon` is non-finite, start the tween from the target (`_animStartLat = (_lastLat?.isFinite ?? false) ? _lastLat : lat;` and the same for lon); ignore a non-finite `lat`/`lon`/`accuracy` input. This removes the sticky-NaN producer that `safeMoveCamera` currently only neutralises.
- G3 (`nav_terrain_worker_isolate.dart:402`): the worker's own `DemTileGrid` could get a `trimMemory` message on `paused`; not required for T12.

## Verification checklist

- [ ] `cd app && flutter test test/util/crash_log_test.dart test/util/crash_loop_guard_test.dart test/util/map/ test/util/navigation/ test/services/tile_proxy_terrain_offload_test.dart test/provider/trail/ test/routes/navigation_resume_test.dart test/routes/navigation_screen_safety_wiring_test.dart test/routes/settings_about_error_log_test.dart test/routes/settings_screen_test.dart test/services/navigation/nav_map_sources_controller_test.dart` → `All tests passed!`
- [ ] `cd app && flutter analyze lib/util/crash_log.dart lib/util/crash_loop_guard.dart lib/util/map/safe_camera.dart lib/util/map/polyline_simplify.dart lib/util/map/nav_resume_sequencer.dart lib/routes/navigation_screen.dart lib/routes/map_screen.dart lib/routes/settings_about_screen.dart lib/components/map/location_follow_controller.dart lib/components/base/trail_map.dart lib/components/trail/trail_panel.dart lib/provider/trail/comment_provider.dart lib/provider/trail/trail_leaderboard_provider.dart lib/util/navigation/dem_tile_grid.dart lib/services/tile_proxy_server.dart` → `No issues found!`
- [ ] After Integration: `flutter test test/util/map/safe_camera_lint_test.dart` passes (I-4).
- [ ] `grep -rn "mock-trail-id" app/lib` → only `models/trail.dart` (`Trail.mock`) and `trail_live_summary_provider.dart` (`kMockTrailId`).
- [ ] Device, iPhone (Claude, at verification): start navigation on a restored session; `crash_log.jsonl` has a `start` line with `previousRunEndedCleanly`; no `.ips` with `setCamera` after a 30-min walk. If a `bad_camera` line appears, its `tag` names the producer — file it against G1/G3.
- [ ] Device, iPhone: force two crashes in a row (debug build: `kill -ABRT` the process within 30 s twice) → third start shows the safe-start banner, follow off, no slope/shadow overlay; after 2 min the banner disappears.
- [ ] Device, T12: navigation on, Camera + Strava for 5 min, back → app on screen within 2 s; crash log shows `lifecycle paused` → `lifecycle resumed`, no error lines.
- [ ] Device, trail page: open a trail from the list, watch the server log (laptop-ts) — no `GET /trail/mock-trail-id/comment` or `/live/trail/mock-trail-id/leaderboard`.
- [ ] Despre → „Trimite jurnalul de erori” → share sheet with `error-log.zip` containing `crash_log.jsonl` and `launches.json` (+ trace files after I-9).
- [ ] Samsung: collect `adb shell dumpsys dropbox --print data_app_crash` and `data_app_native_crash` before and after Wave F (Open question 3).

## Open questions

1. **Android navigation platform view: keep Hybrid Composition or switch to `tlhc_hc` + `androidTextureMode: true`?** Texture mode cost 76 % of a core while panning in this repo's own measurement, and nothing links HC to the black screens (those were the iOS abort). **Recommended default: keep `hc`, `androidTextureMode: false`; revisit only if an Android device shows a black map with a clean crash log.**
2. **Keep the map tab's native map alive while navigating (`Offstage` + `TickerMode(false)`)?** It contradicts G6.2 and doubles GL memory during the hike, while T12 is about navigation's own resume. **Recommended default: not implemented; the map tab keeps recreating its map after navigation ends.**
3. **Samsung crash loop.** The iOS mechanism does not abort on Android (Correction 2), so the Samsung loop may have another cause (persisted session data, C7). **Recommended default: ship E0/E0b/C7 as planned and collect the Samsung `dropbox` crash entries in the next field test before adding any Android-specific fix.**
4. **Safe-start threshold.** Two launches dead within 30 s each. A user who opens the app and kills it from the switcher twice within 30 s (without it ever going to background first — rare on both OSes, since the switcher sends `paused`) would also get a safe start. **Recommended default: keep 2 × 30 s as in the main plan; the cost of a false positive is only „follow off for 2 min”.**
