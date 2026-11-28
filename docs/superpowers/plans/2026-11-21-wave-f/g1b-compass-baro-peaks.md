# Wave F — G1b compass, barometer, peak finder — detailed steps

Back to the main plan: [../2026-11-21-wave-f-field-test-fixes.md](../2026-11-21-wave-f-field-test-fixes.md) · shared names: [00-contracts.md](00-contracts.md) · the other half of G1 (A1–A5, A7, A9): `g1a-gps-pipeline.md`.

> **Read [02-amendments.md](02-amendments.md) first.** It settles the conflicts between the stream files and overrides this file where they differ.

This stream delivers three tasks of stream G1. **A6** replaces the compass: the native `MountainMotionPlugin` sends a rotation matrix referenced to **true north** on both platforms (`rot` events, contract C-3), one pure Dart function `headingFromRotationMatrix` (C-5) turns it into a heading that stays stable when the phone is held upright, the heading carries a real accuracy (so the cone widens and a calibration hint can show), and in navigation the GPS course takes over while walking. It fixes **T10** (cone points the wrong way, worst on iPhone because `flutter_rotation_sensor` starts Core Motion without a north reference) and the compass half of **T13**. **A8** adds barometric altitude (`baro` events), anchored slowly to the terrain model, used for elevation gain/loss, the breadcrumb `ele` and the peak finder's observer height. **A10** fixes the rest of **T13**: the peak finder turns with the A6 heading, uses barometer/terrain height (never GPS altitude), loads terrain out to 25 km (zoom 12 near, zoom 11 far), marks peaks behind missing terrain as „neverificat”, recomputes off the UI isolate when you move 150 m, shows a 60° field of view and its strings move to `AppLocalizations`.

## Corrections to the main plan

1. **`flutter_rotation_sensor` iOS line.** The call without a reference frame is at `flutter_rotation_sensor-0.2.0/ios/Classes/FlutterRotationSensorPlugin.swift:40`, not `:39` (`:39` is the `isDeviceMotionAvailable` check):
   ```swift
   motionManager.startDeviceMotionUpdates(to: OperationQueue()) { (motion, error) in
   ```
   It also sends the accuracy slot as a constant `-1.0` (`:47`), so iOS never had a heading accuracy.
2. **Navigation does not read `liveCompassProvider`.** It subscribes to `RotationSensor.orientationStream` itself, in `_syncCompassSamplingRate()` (`routes/navigation_screen.dart:2712-2743`), and feeds `_cameraFollow.onHeading(event.eulerAngles.azimuth * 180 / pi, …)`. That method is not in G1's Ownership row, so the switch of navigation to the new compass is an Integration TODO (see Integration notes, item I-1). Until then the navigation cone keeps today's behaviour; the map tab and the peak finder get the new compass at once.
3. **Accuracy 0 in the camera follow controller** is passed at `services/navigation/nav_camera_follow_controller.dart:141` (`rawFixNotifier`) **and** `:277` (`_publishMarker`), not only `:140`.
4. **Test file name.** The existing compass test is `test/provider/compass_heading_stream_test.dart` (not `compass_heading_stream_provider_test.dart`). A6 rewrites that file.
5. **Event key.** The native event channel uses the key `kind` (`MountainMotionPlugin.kt:62`, `MountainMotionPlugin.swift:96`, parser `mountain_motion_channel.dart:79`). The main plan's snippets `{"type":"rot",…}` / `{"type":"baro",…}` are wrong; contract C-3 (`kind`) is right.
6. **Android heading accuracy.** `TYPE_ROTATION_VECTOR` already reports an estimated heading accuracy in radians in `values[4]` (−1 when unavailable, API 18+). A6 uses it, and uses the `SENSOR_STATUS_*` mapping only as a floor/fallback, instead of the status mapping alone.
7. **iOS magnetic fallback „declination from the last fix”.** iOS has no public declination API. `CLHeading.trueHeading` gives it indirectly, but Apple documents that it „contains a valid value only if location updates are also enabled for the corresponding location manager object”; the plugin does not run location updates (tracelet does, in another manager). So in the rare `.xMagneticNorthZVertical` fallback the plugin uses the declination from `trueHeading − magneticHeading` when that is valid and otherwise 0, and widens the reported accuracy to at least 15° (Romania ≈ +6°).
8. **`DemTileGrid.prefetchRadius` already exists** (`util/navigation/dem_tile_grid.dart:285-319`, `prefetchRadius(double lat, double lon, {double radiusMeters = 20000.0, int maxTiles = 36})`, zoom 12 only, no caller anywhere in `lib/`). The grid is single-zoom (`static const int zoom = 12`, `:151`) with an LRU of 48 tiles (`:153`), so „zoom 11 for 8–25 km” cannot be done by changing that method. A10 calls the **existing** `prefetchRadius` for the near ring (8 km, 12 tiles) and adds **new** members for a separate zoom-11 cache (`prefetchCoarseRadius`, `sampleElevationCoarse`, `sampleElevationAnyZoom`, `terrainSnapshotAround`, `clearCoarseTiles`, `latLonToTileAtZoom`). No existing member changes.
9. **T13 terrain extent.** `_openPeakFinderSheet` calls `_demGrid.prefetchCorridor([center])` only when the DEM at the centre is missing (`navigation_screen.dart:2640-2644`); with one point and the 1 km buffer that loads 1–4 zoom-12 tiles (≈ 6.9 km wide at 45.5° N). `maxPrefetchTiles = 9` (`:152`) is only the cap. So beyond ≈ 4–10 km there is usually no terrain at all.
10. **Double pop in the peak finder.** The list tile pops the sheet (`peak_finder_sheet.dart:166`) and then calls `onSelectPeak`, whose callback in `_openPeakFinderSheet` pops `ctx` again (`navigation_screen.dart:2662`); the second pop can close the route under the sheet. A10 removes the second pop.
11. **Drag offset reset.** `_manualOffsetDeg` already starts at 0 on every open (each `showModalBottomSheet` builds a new `State`); nothing to add beyond keeping it in the sheet's state.
12. **Navigation's `_demGrid` has no terrain around the user by default.** It only gets tiles through the rescue-route / peak-finder prefetches (`navigation_screen.dart:2482, 2584, 2643`); `nav_track_progress_controller.dart:298` prefetches into the worker's own grid. A8's terrain anchor therefore loads the tile under each accepted fix (`ensureTileLoaded`, deduplicated by the grid).
13. **`setStationary` push (main plan root cause T1)** is at `navigation_screen.dart:531` inside the `onStateChanged` callback built at `:527-547` — unchanged by this stream (owned by g1a).

## Contract notes

- **C-3, one event stream for several Dart users.** Today exactly one `MountainMotionChannel` exists (navigation, `navigation_screen.dart:527`). A6 adds a second user (the compass provider, also on the map tab) and A8 a third (stats). Each `MountainMotionChannel` calls `_eventChannel.receiveBroadcastStream()` itself (`mountain_motion_channel.dart:72-74`). Flutter's `EventChannel` keeps one message handler per channel name: a second `receiveBroadcastStream().listen` replaces the first instance's handler (the first stops receiving), and the first one's cancel sends `cancel` to native and clears the sink for everybody. So, as the code stands, opening the peak finder during navigation would silently cut the power engine off its motion events. **Fix (no rename):** all instances share one broadcast `Stream` per channel name — a static map in `_ensureListening` (exact code in A6 step 2). `receiveBroadcastStream()` returns a broadcast stream whose native `listen` happens on the first subscriber and native `cancel` on the last, so N instances = one native subscription. This is a 3-line change inside the g1a-owned parser area; whichever G1 half lands first applies it, the other keeps it. A6 also adds `detach()` (cancel this instance's subscription and close its controller **without** calling native `stop`), because today's `dispose()` calls native `stop`, which stops the power engine's step monitoring.
- **C-3 `rot` needs the display rotation.** The matrix is device→world (fixed device axes), but the app allows landscape (`Info.plist:167-172`; Android has no `screenOrientation`). Today `CoordinateSystem.display()` (`compass_heading_stream_provider.dart:34`) compensates for that. To keep landscape right, the `rot` event carries one extra key **`disp`** (int: 0, 90, 180, 270 = how far the UI is rotated, Android `Display.getRotation()` convention) and **g1a's parser adds `int? displayRotationDeg` to `MountainMotionEvent`** (read `raw['disp']`, `null` when missing). Dart remaps the matrix columns with the new `remapForDisplayRotation` before calling `headingFromRotationMatrix`, so C-5's signature is unchanged. If the parser field is missing at integration, the compass treats it as 0 (portrait) — correct for the common case.
- **C-3 `accuracyDeg = −1`.** The compass accepts both conventions from the parser: `headingAccuracyDeg == null` **or** `< 0` **or** non-finite → unknown (`CompassHeadingReading.accuracy == null`, C-5).
- **C-3 native `stop`.** The existing method `stop` keeps stopping only step monitoring (accelerometer / activity / significant motion). Attitude and barometer get their own `startAttitude`/`stopAttitude`/`startBarometer`/`stopBarometer` methods, and both are also stopped when the last Dart listener cancels the event channel (`onCancel`) and on engine detach.
- **C-3 new kinds reach the power engine.** Navigation forwards every motion event to `MountainPowerEngine.ingestMotionEvent`, which treats any unknown kind as a motion sample with `isMovingHardware` defaulting to `true`. With the shared stream, 20 Hz `rot` events would keep the engine "moving" for ever. A6 step 14b adds `if (event.kind != MountainMotionEventKind.motionSample) return;` after the `battery` branch; g1a's `steps` branch, if any, goes above it.
- **C-1 `FilteredFix.altitudeM` („barometer (A8) when present”).** A8 exposes the barometric altitude as `NavigationStatsNotifier.baroAltitudeM` (a `double?` getter). The Kalman output (g1a, A7) should copy it into `FilteredFix.altitudeM`; see Integration item I-4.
- **C-5 — no change.** `MatrixHeading` and `headingFromRotationMatrix(List<double> m, {bool wasUpright = false})` are implemented exactly as written. Two helpers are added next to it in `heading_math.dart`: `remapForDisplayRotation` and `WalkingCourseArbiter`.

## Additions for Step 0

- **`Info.plist` `NSMotionUsageDescription`:** Step 0.2 replaces the text with one about steps. The current text (`Info.plist:128-129`) also justifies the compass and the barometer, which A6/A8 use through the same Motion permission (`CMAltimeter` crashes the app without this key). Use this RO text instead: „Folosim senzorii telefonului ca să știm când stai pe loc și să nu sară poziția, încotro privești (busola) și cât urci (barometrul).”
- **arb placeholder types:** `peak_finder_on_peak` → `name` `String`, `ele` `int` (A10 passes `peak.ele`, an `int`). No other new keys; A6/A10 use the Step 0 keys `compass_calibrate_hint`, `peak_finder_title`, `peak_finder_on_peak`, `peak_finder_show_on_map`, `peak_unverified`.
- **Permissions:** none. `TYPE_ROTATION_VECTOR`, `TYPE_PRESSURE` and `GeomagneticField` need no permission; reading `LocationManager.getLastKnownLocation` for the declination uses the location permission the app already holds and is skipped without it. iOS heading updates and `CMAltimeter` need nothing beyond the existing keys.

## Order of work

1. **A6.1** pure maths in `util/map/heading_math.dart` (no dependency). Can run in parallel with **A8.1** (pure filter) and **A10.1/A10.2** (DEM additions, engine).
2. **A6.2** Dart channel methods + shared stream in `mountain_motion_channel.dart` — coordinate with g1a (they own the parser; this step adds methods and touches only `_ensureListening`).
3. **A6.3 / A8.2 Android** and **A6.4 / A8.3 iOS** native code — same two files, do attitude and barometer together per file.
4. **A6.5** compass provider (needs A6.1, A6.2 and g1a's `rot` parsing).
5. **A6.6** camera follow controller (needs A6.1; g1a also edits this file for A3 — apply A6.6 after their A3 edits or merge by hand; the edits touch different methods except `onFix`, see the step).
6. **A8.4** stats notifier, **A8.5** per-fix handler lines (after g1a's per-fix handler rewrite lands — the step says which lines to keep).
7. **A10.3** sheet, then **A10.4** `_openPeakFinderSheet` (needs A6.5, A8.4, A10.1, A10.2).

## Codebase primer

**Compass today.** `provider/compass_heading_stream_provider.dart` holds `CompassHeadingReading {heading, accuracy}` (`:14-22`), the injectable raw factory `rawAzimuthDegreesStreamFactoryProvider` (`:25-39`, flutter_rotation_sensor, 50 ms, display coordinates, Euler azimuth → degrees), the notifier `CompassHeadingStream` (`:56-154`, reference-counted `acquire`/`release`, stops on `paused/hidden/detached`, smooths with `CircularHeadingFilter(alpha 0.22, deadband 0.5°)` from `util/map/heading_math.dart:38-85`, never sets `accuracy`) and `liveCompassProvider` (`:48-54`, autoDispose, acquires while watched, returns a replaying stream). Consumers:

| Consumer | What it does with the reading | Change in this stream |
|---|---|---|
| `components/map/location_marker_layer.dart:242-310` (map cone) | `compass?.heading ?? position.heading`; `accuracy = compass != null ? compass.accuracy : position.headingAccuracy`; `LocationPuck` → `coneHalfAngleFromAccuracy` (`heading_math.dart:29`) | **none in the file**: it already forwards `accuracy`, which is now real. The cone width for an unknown accuracy changes through `coneHalfAngleFromAccuracy(null)` (A6.1). |
| `components/map/location_follow_controller.dart:212, 264-268` (heading-up on the map tab) | `_compassHeading = reading?.heading` | **none**: it reads `heading` only; its camera calls belong to G5. |
| `components/map/center_on_location_button.dart:33-45` | `hasHeading = compassSnapshot.data != null || gps heading` | **none**. |
| `components/navigation/peak_finder_sheet.dart:35-47` | centre of the panorama = `heading + drag offset` | A10.3: accuracy hint, frozen labels, 60° FOV. |
| navigation (`navigation_screen.dart:2712-2743`, `RotationSensor` direct) → `NavCameraFollowController.onHeading` (`nav_camera_follow_controller.dart:167-178`) → `headingNotifier`, `currentPosition.heading` | A6.6 changes the controller (accuracy, GPS course); the screen method switch is Integration item I-1. |

The map tab never has GPS speed (its `LocationMarkerPosition`, `provider/foreground_position_stream_provider.dart:13-27`, has no speed) nor steps, so the „GPS course while walking” rule lives only in navigation (`NavCameraFollowController`).

**Motion plugin today.** Dart: `services/power/mountain_motion_channel.dart` — method channel `com.openwanderer.wanderer/mountain_motion`, event channel `…/mountain_motion/events`, events are maps with `kind` (`:77-99`); constructor overrides `eventStreamOverride` and `isSupportedPlatformOverride` for tests (`:41-55`). Android: `android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt` — the class itself is the accelerometer `SensorEventListener` (`:29-33`); **`unregisterAccelSafe` calls `sm.unregisterListener(this)` (`:186`), which removes every sensor registered with `this`**, and `onSensorChanged` ignores non-accelerometer events (`:206`). New sensors must therefore use their **own listener objects**. Events go to Flutter through `emitOnMain` (`:284-290`). iOS: `ios/Runner/MountainMotionPlugin.swift` — `CMMotionActivityManager` on a serial `motionQueue` (`:17-23`), `emitOnMain` (`:130-134`), registered from `AppDelegate.swift:29-30`. The power engine (`services/power/mountain_power_engine.dart`) receives every event through `navigation_screen.dart:662-668` (`_powerEngine.ingestMotionEvent(event)`), so new kinds reach it too. **Careful:** `ingestMotionEvent` (`mountain_power_engine.dart:110-141`) handles `stepWake` and `battery` and treats **every other kind** as a motion sample (`_hardwareMoving = event.isMovingHardware`, `:132`). A `rot` event at 20 Hz would therefore tell the engine 20 times a second that the phone is still. A6 step 14b adds the guard.

**Elevation today.** `provider/navigation_stats_provider.dart:225-241` accumulates gain/loss from GPS altitude with a 2 m noise floor (`kAltitudeNoiseFloorMeters`, `:101`, also used by `session_gap_backfill.dart`); `_applyFrozen` re-anchors `_lastAltitude = null` on unfreeze (`:331`). The breadcrumb `ele` is `usableAlt` from the per-fix handler (`navigation_screen.dart:773, 806`), and `_lastKnownAltitudeM` (`:775`) feeds SOS, reports, off-trail routing and the peak finder (`:2650`).

**DEM.** `util/navigation/dem_tile_grid.dart`: Terrarium tiles at zoom 12 only, decoded to `_DecodedDemTile` (`Uint16List`, 1/6 m steps, `0xFFFF` void), memory LRU of 48, disk slabs `wanderer_dem_v2/12_x_y.dem16`, sources slab → offline pmtiles → HTTP (`_loadTile`, `:406-462`); `customSampler` replaces everything (tests). Navigation's grid uses the tile proxy template `'$base/dem/{z}/{x}/{y}.png'` (`navigation_screen.dart:268-276`); the proxy redirects any `z` (`tile_proxy_server.dart:217, 587-592`).

**Peak finder.** `util/navigation/peak_finder_engine.dart`: `OfflinePeakFinder.computePanorama(dem, lat, lon, eleM)` (`:169-294`) — observer height `max(eleM, DEM)` + 1.7 m, 720 half-degree horizon bins sampled to 35 km, per-peak occlusion ray; `PeakVisibility.unverified` only when no DEM sample at all was found along the ray (`:274-276`); `selectViewportPeaks(pano, heading, fovDeg: 90)` (`:296-348`). The sheet (`components/navigation/peak_finder_sheet.dart`) takes a fixed `HorizonPanorama`, has hard-coded Romanian strings (`:74, :112, :158, :162`) and a 90° painter FOV (`:194`).

**Test patterns to copy.**
- Provider tests with a plain `ProviderContainer` + `overrideWithValue` of a stream factory: `test/provider/compass_heading_stream_test.dart`.
- Widget tests with a stream override: `test/components/map/center_on_location_button_test.dart` (`liveCompassProvider.overrideWithValue(controller.stream)`, `StreamController.broadcast(sync: true)`).
- Channel tests with a mock method channel + `eventStreamOverride`: `test/services/power/mountain_motion_channel_test.dart`.
- Camera follow tests with `const TestVSync()` and an injected clock: `test/services/navigation/nav_camera_follow_controller_test.dart`.
- Stats tests: `test/provider/navigation_stats_provider_test.dart` (`navigationStatsProvider(response)`, `_pos(...)` helper building a geolocator `Position`).
- DEM/engine tests with `DemTileGrid(customSampler: …)`: `test/util/navigation/peak_finder_engine_test.dart`.

---

## Task A6: a compass that points north (T10)

**Files:**
- Modify `app/lib/util/map/heading_math.dart` (append after `:85`; change `coneHalfAngleFromAccuracy` `:29-34`).
- Modify `app/lib/services/power/mountain_motion_channel.dart` (`_ensureListening` `:70-75`; append methods before `dispose` `:160`).
- Modify `app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt` (imports `:3-19`, fields after `:55`, `onAttachedToEngine` `:72-86`, `onDetachedFromEngine` `:88-97`, `onCancel` `:103-105`, `onMethodCall` `:107-126`, new members before `companion object` `:292`, constants).
- Modify `app/ios/Runner/MountainMotionPlugin.swift` (imports, properties after `:27`, `onCancel` `:52-55`, `handle` `:57-79`, new methods, new delegate extension).
- Rewrite `app/lib/provider/compass_heading_stream_provider.dart`.
- Modify `app/lib/services/navigation/nav_camera_follow_controller.dart` (fields, `onFix` `:128-152`, `onHeading` `:167-178`, `_publishMarker` `:268-279`).
- Test: modify `app/test/util/map/heading_math_test.dart`; new `app/test/util/map/heading_from_rotation_matrix_test.dart`; new `app/test/services/power/mountain_motion_channel_sensors_test.dart`; rewrite `app/test/provider/compass_heading_stream_test.dart`; new `app/test/services/navigation/nav_camera_follow_heading_test.dart`.

**Interfaces:**
- Consumes: C-3 `rot` events parsed by g1a into `MountainMotionEvent` (`kind == MountainMotionEventKind.rot`, `rotationMatrix`, `headingAccuracyDeg`, `at`, plus the proposed `displayRotationDeg`); `MountainPowerEngine.stepsPerSecond` (C-3, g1a) at the per-fix handler.
- Produces: C-5 `MatrixHeading`, `headingFromRotationMatrix`; `CompassHeadingReading.accuracy` real (C-5); new
  ```dart
  List<double> remapForDisplayRotation(List<double> m, int rotationDeg);
  class WalkingCourseArbiter { double? onFix({required DateTime at, double? courseDeg, double? speedMps, required double accuracyM, double? stepsPerSecond}); bool get active; bool isStale(DateTime now); void reset(); static const double courseAccuracyDeg = 20.0; }
  class AttitudeSample { const AttitudeSample({required List<double> matrix, required DateTime at, double? accuracyDeg, int displayRotationDeg = 0}); }
  final attitudeSampleStreamFactoryProvider; // Provider<Stream<AttitudeSample> Function()>
  final compassCalibrationHintProvider;     // NotifierProvider<CompassCalibrationHint, bool>
  // MountainMotionChannel:
  Future<bool> startAttitude({Duration period = const Duration(milliseconds: 50)});
  Future<void> stopAttitude();
  Future<bool> startBarometer();
  Future<void> stopBarometer();
  Future<void> detach();
  // NavCameraFollowController:
  void onFix({required double lat, required double lon, required double accuracy, double? gpsHeading, double? gpsSpeed, double deadbandDeg = 0.5, DateTime? fixTime, double? stepsPerSecond});
  void onHeading(double rawDegrees, {required double deadbandDeg, double? accuracyDeg});
  ```

### The maths (read before step 1)

**Conventions.** `m` is the C-3 matrix: 9 doubles, row-major, **device→world**: `world = M · device`, world X = east, Y = true north, Z = up; device axes as Android/iOS define them (X to the right of the screen in portrait, Y to the top edge, Z out of the screen towards the user). Column `j` of `M` is device axis `j` expressed in world coordinates:

- device **Y** (top edge) in world = `(m[1], m[4], m[7])` → its ground direction is `(east, north) = (m[1], m[4])`;
- device **−Z** (where the back camera looks) in world = `(−m[2], −m[5], −m[8])` → ground direction `(−m[2], −m[5])`;
- the z-component of device Z is `m[8]` = cos(angle between the screen normal and „up”). **Tilt** = `acos(m[8])`: 0° flat face-up, 90° upright, 180° flat face-down. The distance from the nearest flat pose is `fromFlat = tilt ≤ 90 ? tilt : 180 − tilt`.

**Rule.** If the phone is near flat (`fromFlat` ≤ 50°, or ≤ 40° when it was already upright) the heading is the top edge: `atan2(m[1], m[4])`. Otherwise it is the camera direction: `atan2(−m[2], −m[5])`. Hysteresis: switch to upright when `fromFlat > 50°`, back to flat only when `fromFlat ≤ 40°` (`wasUpright` carries the state), so it does not flicker around 45°. Raising a phone from flat (top edge forward) to upright (camera forward) keeps the same azimuth, so the switch is continuous for the normal gesture.

**Why it is never degenerate.** In flat mode the top edge's horizontal length is ≥ cos(fromFlat) ≥ cos 50° = 0.64; in upright mode the camera axis's horizontal length is sin(tilt) ≥ sin 40° = 0.64. The old Euler azimuth `atan2(-b, e)` of `Matrix3.toEulerAngles` (`flutter_rotation_sensor-0.2.0/lib/src/math/matrix3.dart:282-294`, `b = m[1]`, `e = m[4]`) is the top-edge rule *always*, which collapses to `atan2(≈0, ≈0)` when the top edge points at the sky. A norm below 0.5 can only come from a malformed matrix → `null`.

**Platform → C-3.**
- **Android.** `SensorManager.getRotationMatrixFromVector(R, values)` gives row-major `R` with `world = R · device`, world X ≈ east, Y = **magnetic** north, Z up (Android `SensorEvent` docs, `TYPE_ROTATION_VECTOR`). To true north, rotate the world frame about Z by the declination `D` (degrees east of true north, `GeomagneticField(lat, lon, altM, timeMs).declination`): a vector with magnetic components `(e_m, n_m)` has true components `e = e_m cos D + n_m sin D`, `n = −e_m sin D + n_m cos D` (check: magnetic north `(0,1)` → `(sin D, cos D)`, bearing D). So `M = Rz · R` with rows `row0 = cos D · R.row0 + sin D · R.row1`, `row1 = −sin D · R.row0 + cos D · R.row1`, `row2 = R.row2`.
- **iOS.** With `.xTrueNorthZVertical` the reference frame has X = true north, Z vertical (up), hence Y = Z × X = **west** (Apple: „The yaw … is 0 when the X axis is aligned with true north”). `CMAttitude.rotationMatrix` is documented only as „a rotation matrix representing the device's attitude”; the usual (and Apple-sample) convention is that it maps **reference → device** (`v_device = R · v_ref`), so device axis `j` in reference coordinates is **row** `j` of `R`: `(m_j1, m_j2, m_j3)`. World from reference: east = −Y_ref, north = X_ref, up = Z_ref. Therefore:
  `M = [ −m12, −m22, −m32,   m11, m21, m31,   m13, m23, m33 ]`.
  Because Apple does not document the direction, the plugin **verifies it at runtime** from gravity (in device coordinates, `CMDeviceMotion.gravity`): under reference→device, `gravity ≈ −(m13, m23, m33)`; under device→reference, `gravity ≈ −(m31, m32, m33)`. It votes on samples where the two differ (`|m13 − m31| + |m23 − m32| > 0.3`) and, if device→reference wins, uses `M = [ −m21, −m22, −m23,   m11, m12, m13,   m31, m32, m33 ]`. With the magnetic fallback the same conversion is followed by the declination rotation above.
- **`.xTrueNorthZVertical` without location.** Apple: „The device must have a magnetometer … Location services must also be available to calculate the difference between magnetic and true north. If the magnetometer isn't currently calibrated, Core Motion prompts the person.” When true north cannot be computed, the update handler receives an error in `CMErrorDomain` with code `CMErrorTrueNorthNotAvailable` („True north isn't available on this device”). Fallback: restart with `.xMagneticNorthZVertical` (if in `availableAttitudeReferenceFrames()`), apply the declination from `CLHeading` when its `trueHeading ≥ 0`, else 0, and report accuracy ≥ 15°. No magnetometer frame at all → `startAttitude` returns `false`, no `rot` events; the cone then uses the GPS heading as today. `showsDeviceMovementDisplay = false` so Core Motion never shows its own calibration UI; the app shows `compass_calibrate_hint` instead.

**Test vectors** (all in A6 step 1; `m` row-major device→world):

| Pose | `m` | heading | upright |
|---|---|---|---|
| flat, top edge N | `[1,0,0, 0,1,0, 0,0,1]` | 0 | false |
| flat, top edge E | `[0,1,0, -1,0,0, 0,0,1]` | 90 | false |
| flat, top edge S | `[-1,0,0, 0,-1,0, 0,0,1]` | 180 | false |
| flat, top edge W | `[0,-1,0, 1,0,0, 0,0,1]` | 270 | false |
| upright, camera N | `[1,0,0, 0,0,-1, 0,1,0]` | 0 | true |
| upright, camera E | `[0,0,-1, -1,0,0, 0,1,0]` | 90 | true |
| upright, camera S | `[-1,0,0, 0,0,1, 0,1,0]` | 180 | true |
| upright, camera W | `[0,0,1, 1,0,0, 0,1,0]` | 270 | true |
| face-down, top edge N | `[-1,0,0, 0,1,0, 0,0,-1]` | 0 | false |
| pitched 45° (top edge N, raised) | `[1,0,0, 0,0.70710678,-0.70710678, 0,0.70710678,0.70710678]` | 0 (from flat) / 0 (from upright) | false / true |
| pitched 60°, top edge N | `[1,0,0, 0,0.5,-0.8660254, 0,0.8660254,0.5]` | 0 | true |
| flat N, UI landscape (disp 90) | remap of identity | 90 | false |

### Steps

- [ ] **Step 1 — failing tests for the maths.** Create `app/test/util/map/heading_from_rotation_matrix_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/map/heading_math.dart';

void main() {
  void expectHeading(
    List<double> m,
    double deg, {
    required bool upright,
    bool wasUpright = false,
  }) {
    final h = headingFromRotationMatrix(m, wasUpright: wasUpright);
    expect(h, isNotNull);
    expect(shortestAngleDelta(h!.deg, deg).abs(), lessThan(1e-6));
    expect(h.upright, upright);
  }

  group('headingFromRotationMatrix', () {
    test('flat face-up: direction of the top edge', () {
      expectHeading([1, 0, 0, 0, 1, 0, 0, 0, 1], 0, upright: false);
      expectHeading([0, 1, 0, -1, 0, 0, 0, 0, 1], 90, upright: false);
      expectHeading([-1, 0, 0, 0, -1, 0, 0, 0, 1], 180, upright: false);
      expectHeading([0, -1, 0, 1, 0, 0, 0, 0, 1], 270, upright: false);
    });

    test('upright: direction the back camera looks', () {
      expectHeading([1, 0, 0, 0, 0, -1, 0, 1, 0], 0, upright: true);
      expectHeading([0, 0, -1, -1, 0, 0, 0, 1, 0], 90, upright: true);
      expectHeading([-1, 0, 0, 0, 0, 1, 0, 1, 0], 180, upright: true);
      expectHeading([0, 0, 1, 1, 0, 0, 0, 1, 0], 270, upright: true);
    });

    test('face-down: top edge, not the camera', () {
      expectHeading([-1, 0, 0, 0, 1, 0, 0, 0, -1], 0, upright: false);
    });

    test('exactly 45 degrees keeps the previous mode (hysteresis)', () {
      const m = <double>[
        1, 0, 0, //
        0, 0.70710678, -0.70710678, //
        0, 0.70710678, 0.70710678,
      ];
      expectHeading(m, 0, upright: false, wasUpright: false);
      expectHeading(m, 0, upright: true, wasUpright: true);
    });

    test('switches to upright above 50 degrees and back below 40', () {
      const at60 = <double>[1, 0, 0, 0, 0.5, -0.8660254, 0, 0.8660254, 0.5];
      expect(headingFromRotationMatrix(at60)!.upright, isTrue);
      // 35 degrees: cos 35 = 0.8191520, sin 35 = 0.5735764
      const at35 = <double>[
        1, 0, 0, //
        0, 0.8191520, -0.5735764, //
        0, 0.5735764, 0.8191520,
      ];
      expect(headingFromRotationMatrix(at35, wasUpright: true)!.upright, isFalse);
      // 42 degrees from upright stays upright: cos 42 = 0.7431448, sin 42 = 0.6691306
      const at42 = <double>[
        1, 0, 0, //
        0, 0.7431448, -0.6691306, //
        0, 0.6691306, 0.7431448,
      ];
      expect(headingFromRotationMatrix(at42, wasUpright: true)!.upright, isTrue);
      expect(headingFromRotationMatrix(at42)!.upright, isFalse);
    });

    test('rejects malformed input', () {
      expect(headingFromRotationMatrix(const [1, 0, 0]), isNull);
      expect(
        headingFromRotationMatrix(const [double.nan, 0, 0, 0, 1, 0, 0, 0, 1]),
        isNull,
      );
      expect(headingFromRotationMatrix(List<double>.filled(9, 0)), isNull);
    });
  });

  group('remapForDisplayRotation', () {
    const flatNorth = <double>[1, 0, 0, 0, 1, 0, 0, 0, 1];
    test('landscape turns the screen-up axis', () {
      expect(
        headingFromRotationMatrix(remapForDisplayRotation(flatNorth, 90))!.deg,
        closeTo(90, 1e-9),
      );
      expect(
        headingFromRotationMatrix(remapForDisplayRotation(flatNorth, 180))!.deg,
        closeTo(180, 1e-9),
      );
      expect(
        headingFromRotationMatrix(remapForDisplayRotation(flatNorth, 270))!.deg,
        closeTo(270, 1e-9),
      );
      expect(remapForDisplayRotation(flatNorth, 0), same(flatNorth));
    });

    test('camera direction does not depend on the UI rotation', () {
      const uprightEast = <double>[0, 0, -1, -1, 0, 0, 0, 1, 0];
      for (final r in [0, 90, 180, 270]) {
        final h = headingFromRotationMatrix(
          remapForDisplayRotation(uprightEast, r),
        )!;
        expect(h.upright, isTrue);
        expect(h.deg, closeTo(90, 1e-9));
      }
    });
  });

  group('WalkingCourseArbiter', () {
    final t0 = DateTime.utc(2026, 11, 21, 9, 39);
    test('takes over after 5 s of walking and hands back when still', () {
      final a = WalkingCourseArbiter();
      for (var s = 0; s < 5; s++) {
        expect(
          a.onFix(
            at: t0.add(Duration(seconds: s)),
            courseDeg: 2,
            speedMps: 1.2,
            accuracyM: 8,
            stepsPerSecond: 1.8,
          ),
          isNull,
        );
      }
      expect(
        a.onFix(
          at: t0.add(const Duration(seconds: 5)),
          courseDeg: 2,
          speedMps: 1.2,
          accuracyM: 8,
          stepsPerSecond: 1.8,
        ),
        2,
      );
      expect(a.active, isTrue);
      // 0.6 m/s is inside the hysteresis band: still on course.
      expect(
        a.onFix(
          at: t0.add(const Duration(seconds: 6)),
          courseDeg: 4,
          speedMps: 0.6,
          accuracyM: 8,
          stepsPerSecond: 1.5,
        ),
        4,
      );
      // Steps stop: back to the compass at once.
      expect(
        a.onFix(
          at: t0.add(const Duration(seconds: 7)),
          courseDeg: 4,
          speedMps: 0.9,
          accuracyM: 8,
          stepsPerSecond: 0,
        ),
        isNull,
      );
      expect(a.active, isFalse);
    });

    test('poor accuracy or missing course never takes over', () {
      final a = WalkingCourseArbiter();
      for (var s = 0; s < 10; s++) {
        expect(
          a.onFix(
            at: t0.add(Duration(seconds: s)),
            courseDeg: s.isEven ? 10 : null,
            speedMps: 1.4,
            accuracyM: s.isEven ? 25 : 8,
          ),
          isNull,
        );
      }
    });

    test('without a step counter speed alone decides; stale after 5 s', () {
      final a = WalkingCourseArbiter();
      for (var s = 0; s <= 5; s++) {
        a.onFix(
          at: t0.add(Duration(seconds: s)),
          courseDeg: 180,
          speedMps: 1.1,
          accuracyM: 10,
        );
      }
      expect(a.active, isTrue);
      expect(a.isStale(t0.add(const Duration(seconds: 9))), isFalse);
      expect(a.isStale(t0.add(const Duration(seconds: 11))), isTrue);
    });
  });
}
```

  And in `app/test/util/map/heading_math_test.dart` change the cone test (`expect(coneHalfAngleFromAccuracy(null), 25);`) to:

```dart
      expect(coneHalfAngleFromAccuracy(null), 35);
```

- [ ] **Step 2 — run, expect failure.** `cd app && flutter test test/util/map/heading_from_rotation_matrix_test.dart test/util/map/heading_math_test.dart` → compile errors (`headingFromRotationMatrix`, `remapForDisplayRotation`, `WalkingCourseArbiter` undefined) and the cone expectation `Expected: <35> Actual: <25.0>`.

- [ ] **Step 3 — implement the maths.** In `app/lib/util/map/heading_math.dart`:

  Before (`:28-34`):
```dart
/// Maps compass/heading accuracy in degrees to the flashlight cone's half-angle.
double coneHalfAngleFromAccuracy(double? accuracyDeg) {
  if (accuracyDeg == null || accuracyDeg.isNaN) return 25.0;
  if (accuracyDeg < 0 || accuracyDeg > 35.0) return 45.0;
  if (accuracyDeg > 15.0) return 35.0;
  return 25.0;
}
```
  After:
```dart
/// Maps compass/heading accuracy in degrees to the flashlight cone's half-angle.
///
/// Unknown accuracy (`null`/NaN) draws the medium cone: since Wave F the
/// compass reports its real accuracy, so "unknown" means a sensor that cannot
/// say how good it is, not a good one.
double coneHalfAngleFromAccuracy(double? accuracyDeg) {
  if (accuracyDeg == null || accuracyDeg.isNaN) return 35.0;
  if (accuracyDeg < 0 || accuracyDeg > 35.0) return 45.0;
  if (accuracyDeg > 15.0) return 35.0;
  return 25.0;
}
```

  Append at the end of the file:
```dart
/// Heading derived from a device→world rotation matrix (contract C-5).
class MatrixHeading {
  const MatrixHeading(this.deg, {required this.upright});

  /// 0..360, clockwise from true north.
  final double deg;

  /// True = the direction of the back camera was used (phone held upright).
  final bool upright;
}

/// Tilt from the nearest flat pose above which the phone counts as upright.
const double kUprightEnterTiltDeg = 50.0;

/// Tilt from the nearest flat pose below which an upright phone counts as
/// flat again (10° hysteresis band around 45°).
const double kUprightExitTiltDeg = 40.0;

/// Turns the 9-value row-major device→world matrix of contract C-3 (world X =
/// east, Y = true north, Z = up) into a heading.
///
/// Column j of [m] is device axis j in world coordinates. Near flat the
/// heading is the top edge (device +Y = `(m[1], m[4])` on the ground); held
/// upright it is the back camera (device −Z = `(−m[2], −m[5])`). Tilt is
/// `acos(m[8])` (0 face-up, 90 upright, 180 face-down); [wasUpright] is the
/// previous result's flag and applies the 50°/40° hysteresis. Returns null for
/// a malformed matrix (wrong length, non-finite value, horizontal component
/// shorter than 0.5, which a rotation matrix can never produce).
MatrixHeading? headingFromRotationMatrix(
  List<double> m, {
  bool wasUpright = false,
}) {
  if (m.length != 9) return null;
  for (final v in m) {
    if (!v.isFinite) return null;
  }
  final tiltDeg = math.acos(m[8].clamp(-1.0, 1.0)) * _radToDeg;
  final fromFlat = tiltDeg <= 90.0 ? tiltDeg : 180.0 - tiltDeg;
  final upright = wasUpright
      ? fromFlat > kUprightExitTiltDeg
      : fromFlat > kUprightEnterTiltDeg;
  final east = upright ? -m[2] : m[1];
  final north = upright ? -m[5] : m[4];
  final norm = math.sqrt(east * east + north * north);
  if (!norm.isFinite || norm < 0.5) return null;
  return MatrixHeading(
    normalizeHeading(math.atan2(east, north) * _radToDeg),
    upright: upright,
  );
}

/// Re-expresses [m] in the axes of the screen as currently drawn.
///
/// [rotationDeg] is how far the UI is rotated from the natural portrait
/// orientation, Android `Display.getRotation()` convention: 90 = device turned
/// 90° counter-clockwise (screen-up = device +X, screen-right = device −Y),
/// 180 = upside down, 270 = turned clockwise (screen-up = device −X). The Z
/// column is unchanged, so the camera direction never depends on it. Any
/// other value returns [m] itself.
List<double> remapForDisplayRotation(List<double> m, int rotationDeg) {
  if (m.length != 9) return m;
  switch (rotationDeg) {
    case 90:
      return <double>[
        -m[1], m[0], m[2], //
        -m[4], m[3], m[5], //
        -m[7], m[6], m[8],
      ];
    case 180:
      return <double>[
        -m[0], -m[1], m[2], //
        -m[3], -m[4], m[5], //
        -m[6], -m[7], m[8],
      ];
    case 270:
      return <double>[
        m[1], -m[0], m[2], //
        m[4], -m[3], m[5], //
        m[7], -m[6], m[8],
      ];
    default:
      return m;
  }
}

/// Decides when the GPS course replaces the magnetometer on foot (what Google
/// Maps does while walking): after [enterAfter] of consecutive fixes faster
/// than [enterSpeedMps] with accuracy ≤ [maxAccuracyM], a valid course and —
/// when a step counter exists — at least [minStepsPerSecond]. Leaves at once
/// on a fix slower than [exitSpeedMps], with poor accuracy, without a course,
/// or with steps below [minStepsPerSecond].
class WalkingCourseArbiter {
  static const double enterSpeedMps = 0.8;
  static const double exitSpeedMps = 0.5;
  static const double maxAccuracyM = 20.0;
  static const double minStepsPerSecond = 0.3;
  static const Duration enterAfter = Duration(seconds: 5);
  static const Duration staleAfter = Duration(seconds: 5);

  /// Accuracy reported for a GPS course on foot (cone half-angle 35°).
  static const double courseAccuracyDeg = 20.0;

  DateTime? _walkingSince;
  DateTime? _lastWalkingFixAt;
  double? _course;
  bool _active = false;

  bool get active => _active;

  /// Feeds one fix; returns the course to show, or null to use the compass.
  double? onFix({
    required DateTime at,
    double? courseDeg,
    double? speedMps,
    required double accuracyM,
    double? stepsPerSecond,
  }) {
    final courseOk = courseDeg != null && courseDeg.isFinite && courseDeg >= 0;
    final speed = speedMps != null && speedMps.isFinite ? speedMps : 0.0;
    final stepsSayStill =
        stepsPerSecond != null && stepsPerSecond < minStepsPerSecond;
    final threshold = _active ? exitSpeedMps : enterSpeedMps;
    final walkingFix =
        courseOk &&
        accuracyM.isFinite &&
        accuracyM <= maxAccuracyM &&
        !stepsSayStill &&
        speed > threshold;
    if (!walkingFix) {
      reset();
      return null;
    }
    _walkingSince ??= at;
    _lastWalkingFixAt = at;
    _course = normalizeHeading(courseDeg);
    if (!_active && at.difference(_walkingSince!) >= enterAfter) {
      _active = true;
    }
    return _active ? _course : null;
  }

  /// True when the course is active but no walking fix came for
  /// [staleAfter] (GPS paused): the compass should take over again.
  bool isStale(DateTime now) =>
      _active &&
      (_lastWalkingFixAt == null ||
          now.difference(_lastWalkingFixAt!) > staleAfter);

  void reset() {
    _walkingSince = null;
    _lastWalkingFixAt = null;
    _course = null;
    _active = false;
  }
}
```
  Constants: 50°/40° from the main plan (10° band centred on 45°); 0.8 m/s enter (slow hike pace; below it GPS course on a phone is noise), 0.5 m/s exit (hysteresis so a short slow-down on a steep bit does not flip it), 20 m (above it the course from a 1 s fix-to-fix distance is meaningless), 0.3 steps/s (a real walk is 1.5–2 steps/s; below 0.3 the person is standing), 5 s enter/stale from the main plan.

- [ ] **Step 4 — run, expect pass.** `cd app && flutter test test/util/map/heading_from_rotation_matrix_test.dart test/util/map/heading_math_test.dart` → `All tests passed!`.

- [ ] **Step 5 — failing channel test.** Create `app/test/services/power/mountain_motion_channel_sensors_test.dart`:

```dart
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/services/power/mountain_motion_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('attitude and barometer methods reach the native side', () async {
    final calls = <MethodCall>[];
    const methodChannel = MethodChannel(
      'com.openwanderer.wanderer/mountain_motion_sensors_test',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (call) async {
          calls.add(call);
          return true;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, null);
    });
    final raw = StreamController<Object?>.broadcast();
    addTearDown(raw.close);
    final bridge = MountainMotionChannel(
      methodChannel: methodChannel,
      eventStreamOverride: raw.stream,
      isSupportedPlatformOverride: true,
    );

    expect(await bridge.startAttitude(), isTrue);
    expect(await bridge.startBarometer(), isTrue);
    await bridge.stopAttitude();
    await bridge.stopBarometer();
    await bridge.detach();

    expect(calls.map((c) => c.method).toList(), [
      'startAttitude',
      'startBarometer',
      'stopAttitude',
      'stopBarometer',
    ]);
    expect(calls.first.arguments, {'periodMs': 50});
    // detach never calls native `stop` (that would stop step monitoring).
    expect(calls.where((c) => c.method == 'stop'), isEmpty);
  });

  test('several instances share one native event subscription', () async {
    const eventChannel = EventChannel(
      'com.openwanderer.wanderer/mountain_motion_shared_test/events',
    );
    const methodChannel = MethodChannel(
      'com.openwanderer.wanderer/mountain_motion_shared_test',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (_) async => true);
    var nativeListens = 0;
    var nativeCancels = 0;
    MockStreamHandlerEventSink? sink;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
          eventChannel,
          MockStreamHandler.inline(
            onListen: (_, events) {
              nativeListens++;
              sink = events;
            },
            onCancel: (_) => nativeCancels++,
          ),
        );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        ..setMockMethodCallHandler(methodChannel, null)
        ..setMockStreamHandler(eventChannel, null);
    });

    final a = MountainMotionChannel(
      methodChannel: methodChannel,
      eventChannel: eventChannel,
      isSupportedPlatformOverride: true,
    );
    final b = MountainMotionChannel(
      methodChannel: methodChannel,
      eventChannel: eventChannel,
      isSupportedPlatformOverride: true,
    );
    final gotA = <MountainMotionEvent>[];
    final gotB = <MountainMotionEvent>[];
    a.events.listen(gotA.add);
    b.events.listen(gotB.add);
    await a.startStepMonitoring();
    await b.startAttitude();
    await Future<void>.delayed(Duration.zero);
    expect(nativeListens, 1);

    sink!.success(<String, Object?>{
      'kind': 'motion_sample',
      'stepBandVariance': 0.5,
      'isMovingHardware': true,
    });
    await Future<void>.delayed(Duration.zero);
    expect(gotA, hasLength(1));
    expect(gotB, hasLength(1));

    await b.detach();
    sink!.success(<String, Object?>{
      'kind': 'motion_sample',
      'stepBandVariance': 0.5,
      'isMovingHardware': true,
    });
    await Future<void>.delayed(Duration.zero);
    expect(gotA, hasLength(2), reason: 'a keeps receiving after b detached');
    expect(nativeCancels, 0);

    await a.detach();
    await Future<void>.delayed(Duration.zero);
    expect(nativeCancels, 1);
  });
}
```

- [ ] **Step 6 — run, expect failure.** `cd app && flutter test test/services/power/mountain_motion_channel_sensors_test.dart` → compile errors (`startAttitude`, `startBarometer`, `stopAttitude`, `stopBarometer`, `detach` undefined). After adding the methods but before the shared stream, the second test fails with `nativeListens` = 2 / `gotA` length 0.

- [ ] **Step 7 — implement the Dart channel methods.** In `app/lib/services/power/mountain_motion_channel.dart`:

  Before (`:70-75`):
```dart
  void _ensureListening() {
    if (_sub != null || !_isSupported || _disposed) return;
    final rawStream =
        _eventStreamOverride ?? _eventChannel.receiveBroadcastStream();
    _sub = rawStream.listen(_onRawEvent, onError: (_) {});
  }
```
  After:
```dart
  /// One broadcast stream per event-channel name for the whole process: a
  /// second `receiveBroadcastStream().listen` on the same channel would steal
  /// the platform message handler from the first instance, and the first
  /// instance's cancel would stop native events for everybody (Wave F, C-3).
  static final Map<String, Stream<dynamic>> _sharedRawStreams =
      <String, Stream<dynamic>>{};

  void _ensureListening() {
    if (_sub != null || !_isSupported || _disposed) return;
    final rawStream =
        _eventStreamOverride ??
        _sharedRawStreams.putIfAbsent(
          _eventChannel.name,
          () => _eventChannel.receiveBroadcastStream(),
        );
    _sub = rawStream.listen(_onRawEvent, onError: (_) {});
  }
```
  Insert before `Future<void> dispose() async {` (`:160`):
```dart
  /// Starts `rot` events (A6) at [period] (native clamps to 20–1000 ms).
  /// False when the phone has no usable rotation sensor / magnetometer frame.
  Future<bool> startAttitude({
    Duration period = const Duration(milliseconds: 50),
  }) => _invokeBool('startAttitude', <String, Object?>{
    'periodMs': period.inMilliseconds,
  });

  Future<void> stopAttitude() => _invokeVoid('stopAttitude');

  /// Starts `baro` events (A8). False without a barometer or when Motion
  /// access is denied (iOS).
  Future<bool> startBarometer() => _invokeBool('startBarometer');

  Future<void> stopBarometer() => _invokeVoid('stopBarometer');

  /// Stops this instance's events without touching native sensors other
  /// instances may use (unlike [dispose], which calls native `stop`).
  Future<void> detach() async {
    _disposed = true;
    await _sub?.cancel();
    _sub = null;
    if (!_controller.isClosed) await _controller.close();
  }

  Future<bool> _invokeBool(String method, [Map<String, Object?>? args]) async {
    if (!_isSupported || _disposed) return false;
    _ensureListening();
    try {
      final ok = await _methodChannel
          .invokeMethod<bool>(method, args)
          .timeout(const Duration(seconds: 3));
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _invokeVoid(String method) async {
    if (!_isSupported) return;
    try {
      await _methodChannel
          .invokeMethod<void>(method)
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }
```
  Also guard the existing `dispose()` against a double close (a channel may be detached first): change `await _controller.close();` (`:165`) to `if (!_controller.isClosed) await _controller.close();`. Do **not** change `_onRawEvent` (g1a owns parsing).

- [ ] **Step 8 — run, expect pass.** `cd app && flutter test test/services/power/mountain_motion_channel_sensors_test.dart test/services/power/mountain_motion_channel_test.dart` → `All tests passed!` (the old test still passes: it uses `eventStreamOverride`).

- [ ] **Step 9 — Android native attitude (and the shared sensor thread used by A8).** In `MountainMotionPlugin.kt`:

  Imports — after `import android.content.Context` (`:3`) add:
```kotlin
import android.Manifest
import android.content.pm.PackageManager
import android.hardware.GeomagneticField
import android.hardware.display.DisplayManager
import android.location.Location
import android.location.LocationManager
import android.os.HandlerThread
import android.view.Display
import android.view.Surface
```
  and after `import kotlin.math.sqrt` (`:19`):
```kotlin
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin
```
  Update the class KDoc (`:21-28`) last sentence to: „Since Wave F it also sends the attitude (`TYPE_ROTATION_VECTOR`, true north) for the compass and barometric altitude (`TYPE_PRESSURE`); neither needs a permission.”

  Fields — after `private var consecutiveImpactSamples = 0` (`:55`) add:
```kotlin
    // ---- Wave F A6 (rot) / A8 (baro). Own listener objects: unregisterAccelSafe
    // calls unregisterListener(this), which must never drop these sensors. ----
    private var rotationSensor: Sensor? = null
    private var pressureSensor: Sensor? = null
    private var sensorThread: HandlerThread? = null
    private var sensorHandler: Handler? = null
    @Volatile private var rotRegistered = false
    @Volatile private var baroRegistered = false
    @Volatile private var rotPeriodMs = 50L
    private var lastRotEmitElapsedMs = 0L
    // Android normally reports the status right after registration; MEDIUM
    // (20°) is the neutral assumption until it does.
    @Volatile private var rotStatus = SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM
    private var declinationRad = 0.0
    private var declinationKnown = false
    private var declinationCheckedElapsedMs = 0L
    private var displayRotationDeg = 0
    private var displayCheckedElapsedMs = 0L
    private val rotQuat = FloatArray(4)
    private val rotRaw = FloatArray(9)
    private var baroRefHpa = Float.NaN
    private val baroWarmup = ArrayList<Float>(3)
    private var lastBaroEventNs = 0L

    private val attitudeListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent?) {
            if (event == null || event.values.size < 4) return
            val nowElapsed = SystemClock.elapsedRealtime()
            if (nowElapsed - lastRotEmitElapsedMs < rotPeriodMs - 5) return
            lastRotEmitElapsedMs = nowElapsed
            val sinceDecl = nowElapsed - declinationCheckedElapsedMs
            if ((!declinationKnown && sinceDecl > DECLINATION_RETRY_MS) ||
                sinceDecl > DECLINATION_REFRESH_MS
            ) {
                refreshDeclination(nowElapsed)
            }
            if (nowElapsed - displayCheckedElapsedMs > DISPLAY_CHECK_MS) {
                refreshDisplayRotation(nowElapsed)
            }
            // Only the 4 quaternion components: some vendors reject 5-value input.
            for (i in 0..3) rotQuat[i] = event.values[i]
            SensorManager.getRotationMatrixFromVector(rotRaw, rotQuat)
            // R is device→world with Y = magnetic north; rotate about Z by the
            // declination so Y = true north (contract C-3).
            val c = cos(declinationRad)
            val s = sin(declinationRad)
            val m = ArrayList<Double>(9)
            for (j in 0..2) m.add(c * rotRaw[j] + s * rotRaw[3 + j])
            for (j in 0..2) m.add(-s * rotRaw[j] + c * rotRaw[3 + j])
            for (j in 0..2) m.add(rotRaw[6 + j].toDouble())
            emitOnMain(
                mapOf(
                    "kind" to "rot",
                    "m" to m,
                    "accuracyDeg" to rotationAccuracyDeg(event),
                    "disp" to displayRotationDeg,
                    "t" to wallClockMs(event.timestamp),
                ),
            )
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
            rotStatus = accuracy
        }
    }
```
  (The baro listener is added in A8 step 7, in the same block.)

  `onAttachedToEngine` — after `significantMotionSensor = …` (`:78`) add:
```kotlin
        rotationSensor = sm?.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        pressureSensor = sm?.getDefaultSensor(Sensor.TYPE_PRESSURE)
```
  `onDetachedFromEngine` — after `stopAllInternal()` (`:89`) add:
```kotlin
        stopAttitudeInternal()
        stopBarometerInternal()
```
  `onCancel` (`:103-105`) becomes:
```kotlin
    override fun onCancel(arguments: Any?) {
        eventSink = null
        // Last Dart listener gone: nobody can receive rot/baro, stop them.
        stopAttitudeInternal()
        stopBarometerInternal()
    }
```
  `onMethodCall` — add before `else -> result.notImplemented()` (`:124`):
```kotlin
            "startAttitude" -> {
                val periodMs = call.argument<Int>("periodMs") ?: 50
                result.success(startAttitudeInternal(periodMs))
            }
            "stopAttitude" -> {
                stopAttitudeInternal()
                result.success(true)
            }
            "startBarometer" -> result.success(startBarometerInternal())
            "stopBarometer" -> {
                stopBarometerInternal()
                result.success(true)
            }
```
  Leave `"stop"` → `stopAllInternal()` and `stopAllInternal` itself unchanged.

  New members — insert before `companion object {` (`:292`):
```kotlin
    private fun ensureSensorHandler(): Handler {
        sensorHandler?.let { return it }
        val thread = HandlerThread("MountainSensors").also { it.start() }
        sensorThread = thread
        return Handler(thread.looper).also { sensorHandler = it }
    }

    private fun releaseSensorThreadIfIdle() {
        if (rotRegistered || baroRegistered) return
        sensorThread?.quitSafely()
        sensorThread = null
        sensorHandler = null
    }

    private fun startAttitudeInternal(periodMs: Int): Boolean {
        val sm = sensorManager ?: return false
        val sensor = rotationSensor ?: return false
        rotPeriodMs = periodMs.coerceIn(20, 1000).toLong()
        if (rotRegistered) return true
        val now = SystemClock.elapsedRealtime()
        declinationKnown = false
        refreshDeclination(now)
        refreshDisplayRotation(now)
        lastRotEmitElapsedMs = 0L
        rotRegistered = sm.registerListener(
            attitudeListener,
            sensor,
            (rotPeriodMs * 1000L).toInt(),
            ensureSensorHandler(),
        )
        if (!rotRegistered) releaseSensorThreadIfIdle()
        return rotRegistered
    }

    private fun stopAttitudeInternal() {
        val sm = sensorManager
        if (rotRegistered && sm != null) {
            runCatching { sm.unregisterListener(attitudeListener) }
        }
        rotRegistered = false
        releaseSensorThreadIfIdle()
    }

    /** Degrees; −1 = unknown. values[4] = estimated heading accuracy (rad, API 18+). */
    private fun rotationAccuracyDeg(event: SensorEvent): Double {
        val v4 = if (event.values.size > 4) event.values[4] else -1f
        val fromVector =
            if (v4.isFinite() && v4 > 0f) Math.toDegrees(v4.toDouble()) else -1.0
        val fromStatus = when (rotStatus) {
            SensorManager.SENSOR_STATUS_ACCURACY_HIGH -> 10.0
            SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM -> 20.0
            SensorManager.SENSOR_STATUS_ACCURACY_LOW -> 45.0
            SensorManager.SENSOR_STATUS_UNRELIABLE -> 60.0
            else -> -1.0 // SENSOR_STATUS_NO_CONTACT
        }
        var acc = when {
            fromVector >= 0.0 && fromStatus >= 45.0 -> max(fromVector, fromStatus)
            fromVector >= 0.0 -> fromVector
            else -> fromStatus
        }
        if (!declinationKnown && acc >= 0.0) acc = max(acc, UNKNOWN_DECLINATION_MIN_ACC_DEG)
        return acc
    }

    private fun refreshDeclination(nowElapsed: Long) {
        declinationCheckedElapsedMs = nowElapsed
        val ctx = appContext ?: return
        val fine = ctx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        val coarse = ctx.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        if (!fine && !coarse) return
        val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return
        var best: Location? = null
        try {
            for (provider in lm.getProviders(true)) {
                val loc = lm.getLastKnownLocation(provider) ?: continue
                if (best == null || loc.time > best.time) best = loc
            }
        } catch (_: SecurityException) {
            return
        } catch (_: IllegalArgumentException) {
            return
        }
        val loc = best ?: return
        val alt = if (loc.hasAltitude()) loc.altitude.toFloat() else 0f
        val d = GeomagneticField(
            loc.latitude.toFloat(),
            loc.longitude.toFloat(),
            alt,
            System.currentTimeMillis(),
        ).declination
        if (!d.isFinite()) return
        declinationRad = Math.toRadians(d.toDouble())
        declinationKnown = true
    }

    private fun refreshDisplayRotation(nowElapsed: Long) {
        displayCheckedElapsedMs = nowElapsed
        val dm = appContext?.getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager
        val rotation = dm?.getDisplay(Display.DEFAULT_DISPLAY)?.rotation ?: Surface.ROTATION_0
        displayRotationDeg = when (rotation) {
            Surface.ROTATION_90 -> 90
            Surface.ROTATION_180 -> 180
            Surface.ROTATION_270 -> 270
            else -> 0
        }
    }

    /** SensorEvent.timestamp is elapsedRealtimeNanos; contract C-3 wants epoch ms. */
    private fun wallClockMs(eventTimestampNs: Long): Long =
        System.currentTimeMillis() -
            (SystemClock.elapsedRealtimeNanos() - eventTimestampNs) / 1_000_000L
```
  Constants — add inside `companion object` after `FOOTSTEP_WAKE_ACCEL_MPS2` (`:299`):
```kotlin
        private const val DECLINATION_RETRY_MS = 60_000L // no last fix yet: retry every minute
        private const val DECLINATION_REFRESH_MS = 600_000L // declination changes < 0.1°/10 km
        private const val DISPLAY_CHECK_MS = 500L
        private const val UNKNOWN_DECLINATION_MIN_ACC_DEG = 15.0 // Romania ≈ +6°, Europe up to ±10°
```
  Threading: sensor callbacks run on the `MountainSensors` `HandlerThread` (matrix maths off the UI thread); `emitOnMain` posts to the main looper as today. Sampling: `samplingPeriodUs = periodMs × 1000` (50 ms → 20 Hz) plus a software throttle, because some devices deliver faster than requested. Battery: `TYPE_ROTATION_VECTOR` fuses accelerometer + gyroscope + magnetometer; at 20 Hz it costs what `flutter_rotation_sensor` already costs today at the same 50 ms (`compass_heading_stream_provider.dart:33`) — this is a replacement, not an addition — and it runs only while a compass consumer is on screen (the Dart provider stops it on pause, A6.5).

- [ ] **Step 10 — iOS native attitude.** In `MountainMotionPlugin.swift`:

  Imports (`:1-3`) become:
```swift
import CoreLocation
import CoreMotion
import Flutter
import UIKit
```
  Properties — after `private var armedForWake = false` (`:27`) add:
```swift
  // ---- Wave F A6 (rot) / A8 (baro) ----
  private let attitudeManager = CMMotionManager()
  private let altimeter = CMAltimeter()
  private var headingManager: CLLocationManager?
  private let sensorQueue: OperationQueue = {
    let q = OperationQueue()
    q.name = "com.openwanderer.wanderer.mountain_sensors"
    q.maxConcurrentOperationCount = 1
    q.qualityOfService = .userInitiated
    return q
  }()
  // Main thread only:
  private var attitudeRunning = false
  private var attitudeFrame: CMAttitudeReferenceFrame = .xTrueNorthZVertical
  private var headingAccuracyDeg: Double = -1
  private var headingAccuracyAt = Date.distantPast
  private var declinationRad: Double = 0
  private var declinationKnown = false
  private var baroRunning = false
  // sensorQueue only:
  private var votesRefToDevice = 0
  private var votesDeviceToRef = 0
  private var lastBaroTimestamp: TimeInterval = 0
```
  `onCancel` (`:52-55`) becomes:
```swift
  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    stopAttitude()
    stopBarometer()
    return nil
  }
```
  `handle` — add before `default:` (`:76`):
```swift
    case "startAttitude":
      let args = call.arguments as? [String: Any]
      let periodMs = (args?["periodMs"] as? Int) ?? 50
      result(startAttitude(periodMs: periodMs))

    case "stopAttitude":
      stopAttitude()
      result(true)

    case "startBarometer":
      result(startBarometer())

    case "stopBarometer":
      stopBarometer()
      result(true)
```
  (`"stop"` keeps calling only `stopInternal()`.)

  New methods — insert before `private func readBatterySnapshot()` (`:119`):
```swift
  // MARK: Attitude (A6)

  private func startAttitude(periodMs: Int) -> Bool {
    guard attitudeManager.isDeviceMotionAvailable else { return false }
    let frames = CMMotionManager.availableAttitudeReferenceFrames()
    let frame: CMAttitudeReferenceFrame
    if frames.contains(.xTrueNorthZVertical) {
      frame = .xTrueNorthZVertical
    } else if frames.contains(.xMagneticNorthZVertical) {
      frame = .xMagneticNorthZVertical
    } else {
      return false
    }
    attitudeManager.deviceMotionUpdateInterval = Double(min(1000, max(20, periodMs))) / 1000.0
    attitudeManager.showsDeviceMovementDisplay = false
    if attitudeRunning { return true }
    attitudeRunning = true
    restartAttitude(with: frame)
    startHeadingAccuracy()
    return true
  }

  private func restartAttitude(with frame: CMAttitudeReferenceFrame) {
    guard attitudeRunning else { return }
    attitudeManager.stopDeviceMotionUpdates()
    attitudeFrame = frame
    attitudeManager.startDeviceMotionUpdates(using: frame, to: sensorQueue) { [weak self] motion, error in
      self?.handleMotion(motion, error)
    }
  }

  private func stopAttitude() {
    attitudeRunning = false
    attitudeManager.stopDeviceMotionUpdates()
    headingManager?.stopUpdatingHeading()
  }

  /// Runs on sensorQueue.
  private func handleMotion(_ motion: CMDeviceMotion?, _ error: Error?) {
    if let nsError = error as NSError? {
      if nsError.domain == CMErrorDomain,
         nsError.code == Int(CMErrorTrueNorthNotAvailable.rawValue) {
        DispatchQueue.main.async { [weak self] in
          guard let self = self, self.attitudeFrame == .xTrueNorthZVertical,
                CMMotionManager.availableAttitudeReferenceFrames().contains(.xMagneticNorthZVertical)
          else { return }
          self.restartAttitude(with: .xMagneticNorthZVertical)
        }
      }
      return
    }
    guard let motion = motion else { return }
    let r = motion.attitude.rotationMatrix
    voteConvention(r, motion.gravity)
    // Reference frame: X = north, Y = west, Z = up. World (C-3): X = east, Y = north, Z = up.
    var m: [Double]
    if votesDeviceToRef > votesRefToDevice {
      // R maps device → reference: device axis j in reference = column j of R.
      m = [-r.m21, -r.m22, -r.m23, r.m11, r.m12, r.m13, r.m31, r.m32, r.m33]
    } else {
      // R maps reference → device (default): device axis j in reference = row j of R.
      m = [-r.m12, -r.m22, -r.m32, r.m11, r.m21, r.m31, r.m13, r.m23, r.m33]
    }
    let calibrationDeg: Double
    switch motion.magneticField.accuracy {
    case .high: calibrationDeg = 10
    case .medium: calibrationDeg = 20
    case .low: calibrationDeg = 45
    default: calibrationDeg = 60 // uncalibrated
    }
    let t = wallMs(motion.timestamp)
    DispatchQueue.main.async { [weak self] in
      guard let self = self, self.attitudeRunning, let sink = self.eventSink else { return }
      let magnetic = self.attitudeFrame == .xMagneticNorthZVertical
      if magnetic && self.declinationKnown {
        let c = cos(self.declinationRad)
        let s = sin(self.declinationRad)
        let row0 = [m[0], m[1], m[2]]
        let row1 = [m[3], m[4], m[5]]
        for j in 0..<3 {
          m[j] = c * row0[j] + s * row1[j]
          m[3 + j] = -s * row0[j] + c * row1[j]
        }
      }
      let headingFresh = Date().timeIntervalSince(self.headingAccuracyAt) < 5 && self.headingAccuracyDeg >= 0
      var acc = headingFresh ? self.headingAccuracyDeg : calibrationDeg
      if magnetic && !self.declinationKnown { acc = max(acc, 15) }
      sink([
        "kind": "rot",
        "m": m,
        "accuracyDeg": acc,
        "disp": self.currentDisplayRotationDeg(),
        "t": t,
      ])
    }
  }

  /// Runs on sensorQueue. Gravity (device frame) tells which way R maps.
  private func voteConvention(_ r: CMRotationMatrix, _ g: CMAcceleration) {
    guard votesRefToDevice + votesDeviceToRef < 50 else { return }
    let decisive = abs(r.m13 - r.m31) + abs(r.m23 - r.m32)
    guard decisive > 0.3 else { return }
    let errRefToDevice = abs(g.x + r.m13) + abs(g.y + r.m23)
    let errDeviceToRef = abs(g.x + r.m31) + abs(g.y + r.m32)
    if errRefToDevice <= errDeviceToRef { votesRefToDevice += 1 } else { votesDeviceToRef += 1 }
  }

  private func startHeadingAccuracy() {
    guard CLLocationManager.headingAvailable() else { return }
    let lm = headingManager ?? CLLocationManager()
    lm.delegate = self
    lm.headingFilter = 1
    headingManager = lm
    lm.startUpdatingHeading()
  }

  /// Main thread only. Same convention as Android Display.getRotation().
  private func currentDisplayRotationDeg() -> Int {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    switch scene?.interfaceOrientation ?? .portrait {
    case .landscapeRight: return 90 // home button right = device turned counter-clockwise
    case .portraitUpsideDown: return 180
    case .landscapeLeft: return 270
    default: return 0
    }
  }

  /// CMLogItem.timestamp is seconds since boot; contract C-3 wants epoch ms.
  private func wallMs(_ timestamp: TimeInterval) -> Int64 {
    let ageS = ProcessInfo.processInfo.systemUptime - timestamp
    return Int64(((Date().timeIntervalSince1970 - ageS) * 1000).rounded())
  }
```
  New extension at the end of the file (after the class's closing brace `:135`):
```swift
extension MountainMotionPlugin: CLLocationManagerDelegate {
  public func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
    headingAccuracyDeg = newHeading.headingAccuracy
    headingAccuracyAt = Date()
    // trueHeading is valid only when this manager also runs location updates
    // (it does not); use it when the system provides it anyway.
    if newHeading.trueHeading >= 0 && newHeading.magneticHeading >= 0 {
      var d = newHeading.trueHeading - newHeading.magneticHeading
      if d > 180 { d -= 360 }
      if d <= -180 { d += 360 }
      declinationRad = d * Double.pi / 180
      declinationKnown = true
    }
  }

  public func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool {
    false // the app shows compass_calibrate_hint itself
  }
}
```
  Threading: Core Motion handlers run on the serial `sensorQueue`; everything that reads state shared with `CLLocationManagerDelegate` (main) runs in the `DispatchQueue.main.async` block, which also sends to the `FlutterEventSink` (must be main). The `CLLocationManager` is created in `handle` (main thread), so its delegate callbacks arrive on main. Sampling: `deviceMotionUpdateInterval` = 0.05 s. Battery: device motion with a magnetometer frame at 20 Hz is what `flutter_rotation_sensor` already runs today; heading updates with a 1° filter share the same magnetometer. Both stop when the compass provider stops (screen off/paused).

- [ ] **Step 11 — failing provider test.** Replace the whole of `app/test/provider/compass_heading_stream_test.dart` with:

```dart
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/provider/compass_heading_stream_provider.dart';

const _flatNorth = <double>[1, 0, 0, 0, 1, 0, 0, 0, 1];
const _uprightEast = <double>[0, 0, -1, -1, 0, 0, 0, 1, 0];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final t0 = DateTime.utc(2026, 11, 21, 9, 39);

  ({
    ProviderContainer container,
    StreamController<AttitudeSample> source,
    List<CompassHeadingReading?> received,
    ProviderSubscription<Stream<CompassHeadingReading?>> sub,
    int Function() starts,
    int Function() stops,
  })
  harness() {
    var startCount = 0;
    var stopCount = 0;
    final source = StreamController<AttitudeSample>.broadcast(
      onListen: () => startCount++,
      onCancel: () => stopCount++,
    );
    final container = ProviderContainer(
      overrides: [
        attitudeSampleStreamFactoryProvider.overrideWithValue(
          () => source.stream,
        ),
      ],
    );
    final received = <CompassHeadingReading?>[];
    StreamSubscription<CompassHeadingReading?>? streamSub;
    final sub = container.listen(liveCompassProvider, (_, stream) {
      streamSub?.cancel();
      streamSub = stream.listen(received.add);
    }, fireImmediately: true);
    addTearDown(() async {
      await streamSub?.cancel();
      container.dispose();
      await source.close();
    });
    return (
      container: container,
      source: source,
      received: received,
      sub: sub,
      starts: () => startCount,
      stops: () => stopCount,
    );
  }

  test('acquires the sensor only while watched and pauses in background',
      () async {
    final h = harness();
    expect(h.starts(), 1);
    h.source.add(AttitudeSample(matrix: _flatNorth, at: t0, accuracyDeg: 8));
    await Future<void>.delayed(Duration.zero);
    expect(h.received.last?.heading, closeTo(0, 0.1));

    h.container
        .read(compassHeadingStreamProvider.notifier)
        .didChangeAppLifecycleState(AppLifecycleState.paused);
    await Future<void>.delayed(Duration.zero);
    expect(h.stops(), 1);

    h.container
        .read(compassHeadingStreamProvider.notifier)
        .didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.delayed(Duration.zero);
    expect(h.starts(), 2);

    h.sub.close();
    await Future<void>.delayed(Duration.zero);
    expect(h.stops(), 2);
  });

  test('a rot sample becomes a reading with its real accuracy', () async {
    final h = harness();
    h.source.add(AttitudeSample(matrix: _flatNorth, at: t0, accuracyDeg: 12));
    await Future<void>.delayed(Duration.zero);
    expect(h.received.last!.heading, closeTo(0, 0.01));
    expect(h.received.last!.accuracy, 12);
  });

  test('upright phone reports the camera direction', () async {
    final h = harness();
    h.source.add(AttitudeSample(matrix: _uprightEast, at: t0, accuracyDeg: 10));
    await Future<void>.delayed(Duration.zero);
    expect(h.received.last!.heading, closeTo(90, 0.01));
  });

  test('landscape UI rotates the top-edge heading', () async {
    final h = harness();
    h.source.add(
      AttitudeSample(
        matrix: _flatNorth,
        at: t0,
        accuracyDeg: 10,
        displayRotationDeg: 90,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(h.received.last!.heading, closeTo(90, 0.01));
  });

  test('accuracy change alone emits a new reading', () async {
    final h = harness();
    h.source.add(AttitudeSample(matrix: _flatNorth, at: t0, accuracyDeg: 10));
    await Future<void>.delayed(Duration.zero);
    h.source.add(
      AttitudeSample(
        matrix: _flatNorth,
        at: t0.add(const Duration(milliseconds: 50)),
        accuracyDeg: 50,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(h.received, hasLength(2));
    expect(h.received.last!.accuracy, 50);
  });

  test('bad accuracy for 3 s raises the calibration hint once', () async {
    final h = harness();
    for (var i = 0; i <= 4; i++) {
      h.source.add(
        AttitudeSample(
          matrix: _flatNorth,
          at: t0.add(Duration(seconds: i)),
          accuracyDeg: 60,
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }
    expect(h.container.read(compassCalibrationHintProvider), isTrue);
    h.container.read(compassCalibrationHintProvider.notifier).consume();
    for (var i = 5; i <= 12; i++) {
      h.source.add(
        AttitudeSample(
          matrix: _flatNorth,
          at: t0.add(Duration(seconds: i)),
          accuracyDeg: 60,
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }
    expect(
      h.container.read(compassCalibrationHintProvider),
      isFalse,
      reason: 'once per app session',
    );
  });

  test('unknown accuracy stays null', () async {
    final h = harness();
    h.source.add(AttitudeSample(matrix: _flatNorth, at: t0));
    await Future<void>.delayed(Duration.zero);
    expect(h.received.last!.accuracy, isNull);
  });
}
```

- [ ] **Step 12 — run, expect failure.** `cd app && flutter test test/provider/compass_heading_stream_test.dart` → compile errors (`AttitudeSample`, `attitudeSampleStreamFactoryProvider`, `compassCalibrationHintProvider` undefined).

- [ ] **Step 13 — implement the provider.** Replace the whole of `app/lib/provider/compass_heading_stream_provider.dart` with:

```dart
import 'dart:async';

import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wanderer/services/power/mountain_motion_channel.dart';
import 'package:wanderer/util/map/heading_math.dart';

/// Smoothed device compass reading (degrees clockwise from true north) and
/// its accuracy in degrees (`null` = the sensor cannot say).
class CompassHeadingReading {
  final double heading;
  final double? accuracy;

  const CompassHeadingReading({
    required this.heading,
    this.accuracy,
  });
}

/// One attitude sample from the motion plugin (contract C-3 `rot`).
class AttitudeSample {
  const AttitudeSample({
    required this.matrix,
    required this.at,
    this.accuracyDeg,
    this.displayRotationDeg = 0,
  });

  /// Row-major device→world (X east, Y true north, Z up).
  final List<double> matrix;
  final DateTime at;

  /// Degrees; null = unknown.
  final double? accuracyDeg;

  /// 0, 90, 180 or 270 (see [remapForDisplayRotation]).
  final int displayRotationDeg;
}

/// Native attitude rate: 20 Hz, same as the old flutter_rotation_sensor setup.
const Duration kCompassSamplePeriod = Duration(milliseconds: 50);

/// Accuracy above which the calibration hint is raised.
const double kCompassBadAccuracyDeg = 35.0;

/// How long the accuracy must stay bad before the hint is raised.
const Duration kCompassBadAccuracyHold = Duration(seconds: 3);

/// Adapts the motion channel's `rot` events. The stream starts native
/// attitude updates on listen and stops them on cancel.
Stream<AttitudeSample> attitudeSamplesFromChannel(
  MountainMotionChannel channel, {
  Duration period = kCompassSamplePeriod,
}) {
  if (!channel.isSupported) return const Stream<AttitudeSample>.empty();
  StreamSubscription<MountainMotionEvent>? sub;
  late final StreamController<AttitudeSample> controller;
  controller = StreamController<AttitudeSample>(
    onListen: () {
      sub = channel.events
          .where((e) => e.kind == MountainMotionEventKind.rot)
          .listen((e) {
            final m = e.rotationMatrix;
            if (m == null || m.length != 9) return;
            final acc = e.headingAccuracyDeg;
            controller.add(
              AttitudeSample(
                matrix: m,
                at: e.at ?? DateTime.now(),
                accuracyDeg: acc == null || !acc.isFinite || acc < 0
                    ? null
                    : acc,
                displayRotationDeg: e.displayRotationDeg ?? 0,
              ),
            );
          });
      unawaited(channel.startAttitude(period: period));
    },
    onCancel: () async {
      await sub?.cancel();
      sub = null;
      await channel.stopAttitude();
      await channel.detach();
    },
  );
  return controller.stream;
}

/// Injectable attitude source (tests override it).
final attitudeSampleStreamFactoryProvider =
    Provider<Stream<AttitudeSample> Function()>((ref) {
      return () => attitudeSamplesFromChannel(MountainMotionChannel());
    });

/// True once per app session when the compass accuracy stayed worse than
/// [kCompassBadAccuracyDeg] (or unknown) for [kCompassBadAccuracyHold].
/// The UI shows `compass_calibrate_hint` and calls [CompassCalibrationHint.consume].
final compassCalibrationHintProvider =
    NotifierProvider<CompassCalibrationHint, bool>(CompassCalibrationHint.new);

class CompassCalibrationHint extends Notifier<bool> {
  bool _raisedThisSession = false;
  DateTime? _badSince;

  @override
  bool build() => false;

  void onReading(double? accuracyDeg, DateTime at) {
    final bad = accuracyDeg == null || accuracyDeg > kCompassBadAccuracyDeg;
    if (!bad) {
      _badSince = null;
      return;
    }
    final since = _badSince ??= at;
    if (!_raisedThisSession &&
        at.difference(since) >= kCompassBadAccuracyHold) {
      _raisedThisSession = true;
      state = true;
    }
  }

  void consume() => state = false;
}

final compassHeadingStreamProvider =
    NotifierProvider<CompassHeadingStream, Stream<CompassHeadingReading?>>(
      CompassHeadingStream.new,
    );

/// Scopes live compass sensor usage to widget lifetime; stops hardware subscription
/// when the last map unmounts or when the app enters the background.
final liveCompassProvider =
    Provider.autoDispose<Stream<CompassHeadingReading?>>((ref) {
      final notifier = ref.read(compassHeadingStreamProvider.notifier);
      notifier.acquire();
      ref.onDispose(notifier.release);
      return notifier.replaying;
    });

class CompassHeadingStream extends Notifier<Stream<CompassHeadingReading?>>
    with WidgetsBindingObserver {
  final _filter = CircularHeadingFilter(alpha: 0.22, deadbandDeg: 0.5);
  StreamSubscription<AttitudeSample>? _sensorSub;
  late StreamController<CompassHeadingReading?> _controller;
  late Stream<CompassHeadingReading?> replaying;

  CompassHeadingReading? _latest;
  bool _wasUpright = false;
  int _consumers = 0;
  bool _uiSuspended = false;

  void acquire() {
    _consumers++;
    if (_consumers == 1 && !_uiSuspended) {
      _startSensor();
    }
  }

  void release() {
    if (_consumers > 0) _consumers--;
    if (_consumers == 0) {
      _stopSensor();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final suspend = switch (state) {
      AppLifecycleState.paused ||
      AppLifecycleState.hidden ||
      AppLifecycleState.detached => true,
      AppLifecycleState.resumed || AppLifecycleState.inactive => false,
    };
    if (suspend == _uiSuspended) return;
    _uiSuspended = suspend;
    if (suspend) {
      _stopSensor();
    } else if (_consumers > 0) {
      _startSensor();
    }
  }

  void _startSensor() {
    if (_sensorSub != null || _consumers == 0 || _uiSuspended) return;
    final factory = ref.read(attitudeSampleStreamFactoryProvider);
    try {
      _sensorSub = factory().listen(
        _onAttitude,
        onError: (_) {
          // Degrade gracefully when the sensor is unavailable.
        },
      );
    } catch (_) {
      // Degrade gracefully when the platform plugin is unavailable.
      _sensorSub = null;
    }
  }

  void _onAttitude(AttitudeSample sample) {
    if (_controller.isClosed) return;
    final m = sample.displayRotationDeg == 0
        ? sample.matrix
        : remapForDisplayRotation(sample.matrix, sample.displayRotationDeg);
    final mh = headingFromRotationMatrix(m, wasUpright: _wasUpright);
    if (mh == null) return; // malformed sample: keep the last reading
    _wasUpright = mh.upright;
    final acc = sample.accuracyDeg;
    ref
        .read(compassCalibrationHintProvider.notifier)
        .onReading(acc, sample.at);
    final smoothed = _filter.update(mh.deg);
    final heading = smoothed ?? _filter.current;
    if (heading == null) return;
    final previous = _latest;
    final accuracyBucketChanged =
        previous == null ||
        coneHalfAngleFromAccuracy(previous.accuracy) !=
            coneHalfAngleFromAccuracy(acc) ||
        (previous.accuracy == null) != (acc == null);
    if (smoothed == null && !accuracyBucketChanged) return;
    _latest = CompassHeadingReading(heading: heading, accuracy: acc);
    _controller.add(_latest);
  }

  void _stopSensor() {
    _sensorSub?.cancel();
    _sensorSub = null;
    _filter.reset();
    _latest = null;
    _wasUpright = false;
  }

  @override
  Stream<CompassHeadingReading?> build() {
    _controller = StreamController<CompassHeadingReading?>.broadcast();
    WidgetsBinding.instance.addObserver(this);

    final ghost = _controller.stream.listen(null, onError: (_) {});
    ref.onDispose(() {
      WidgetsBinding.instance.removeObserver(this);
      ghost.cancel();
      _stopSensor();
      _controller.close();
    });

    replaying = Stream<CompassHeadingReading?>.multi((listener) {
      final latest = _latest;
      if (latest != null) listener.add(latest);
      final sub = _controller.stream.listen(
        listener.add,
        onError: listener.addError,
        onDone: listener.close,
      );
      listener.onCancel = sub.cancel;
    }, isBroadcast: true);

    return _controller.stream;
  }
}
```
  Notes: `e.rotationMatrix`, `e.headingAccuracyDeg`, `e.at` come from g1a's parser (C-3); `e.displayRotationDeg` is the Contract-notes addition — if g1a has not added it when you implement, add `int? displayRotationDeg` to `MountainMotionEvent` and `displayRotationDeg: (raw['disp'] as num?)?.toInt()` in `_onRawEvent` yourself and tell g1a. The import of `flutter_rotation_sensor` disappears from this file; the dependency stays in `pubspec.yaml` (navigation still imports it until Integration I-1; main plan: remove in a later cleanup). `rawAzimuthDegreesStreamFactoryProvider` is removed (only this file and the old test used it — verified with `grep -rn rawAzimuthDegreesStreamFactoryProvider app/lib app/test`). `test/provider/nav_session_hibernation_test.dart`'s `_SpyCompassStream` still compiles (it overrides `build`, `acquire`, `release` only).

- [ ] **Step 14 — run, expect pass.** `cd app && flutter test test/provider/compass_heading_stream_test.dart test/provider/nav_session_hibernation_test.dart test/components/map/center_on_location_button_test.dart` → `All tests passed!`.

- [ ] **Step 14b — keep `rot`/`baro` out of the power engine.** `MountainMotionEvent.isMovingHardware` defaults to `true` (`mountain_motion_channel.dart:13`), so today a `rot` event would reach `_hardwareMoving = event.isMovingHardware` (`mountain_power_engine.dart:132`) and keep the engine "moving" for ever (no stationary sleep, battery drain). Coordinate with g1a (they own `mountain_power_engine.dart` and may add a `steps` branch here; keep theirs above this guard). Test first — append inside `group('MountainPowerEngine state transitions', …)` of `app/test/services/power/mountain_power_engine_test.dart`:

```dart
    test('rot and baro events are not motion samples (Wave F A6/A8)', () {
      var now = DateTime.utc(2026, 11, 18, 10, 0, 0);
      final engine = MountainPowerEngine(clock: () => now);
      addTearDown(engine.dispose);

      engine.ingestGpsFix(lat: 45.4100, lon: 25.5300, speedMps: 1.3, accuracyM: 6.0);
      now = now.add(const Duration(seconds: 20));
      engine.ingestMotionEvent(
        const MountainMotionEvent(
          kind: MountainMotionEventKind.motionSample,
          stepBandVariance: 0.004,
          isMovingHardware: false,
        ),
      );
      engine.ingestGpsFix(lat: 45.41001, lon: 25.53001, speedMps: 0.05, accuracyM: 7.0);
      for (var i = 0; i < 75; i++) {
        now = now.add(const Duration(seconds: 1));
        // Defaults: isMovingHardware = true. Must be ignored.
        engine.ingestMotionEvent(
          const MountainMotionEvent(kind: MountainMotionEventKind.rot),
        );
        engine.ingestMotionEvent(
          const MountainMotionEvent(kind: MountainMotionEventKind.baro),
        );
      }
      engine.evaluateTick();
      expect(engine.state, MountainPowerState.stationaryCabanaSleep);
      expect(engine.isStationarySleep, isTrue);
    });
```
  Run `cd app && flutter test test/services/power/mountain_power_engine_test.dart --plain-name "not motion samples"` → after g1a's enum kinds exist: `Expected: MountainPowerState:<MountainPowerState.stationaryCabanaSleep> Actual: MountainPowerState:<MountainPowerState.movingActive>`. Implementation, in `ingestMotionEvent` right after the `battery` branch's closing brace (`:130`), before `_hardwareMoving = event.isMovingHardware;`:
```dart
    if (event.kind != MountainMotionEventKind.motionSample) {
      // rot/baro (Wave F A6/A8) and any later kind are not motion samples.
      return;
    }
```
  Run again → `All tests passed!` (the other tests in the file only send `motionSample`, `stepWake`, `battery`).

- [ ] **Step 15 — failing camera-follow test.** Create `app/test/services/navigation/nav_camera_follow_heading_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/services/navigation/nav_camera_follow_controller.dart';

void main() {
  group('NavCameraFollowController heading (A6)', () {
    testWidgets('publishes the real compass accuracy, not 0', (tester) async {
      final now = DateTime.utc(2026, 11, 21, 9, 39);
      final ctrl = NavCameraFollowController(
        vsync: const TestVSync(),
        onMoveCamera: (_, _, _) {},
        onAnimateCamera: (_, _, _, _) {},
        clock: () => now,
      );
      addTearDown(ctrl.dispose);

      ctrl.onHeading(90, deadbandDeg: 0.5, accuracyDeg: 12);
      ctrl.onFix(lat: 45.5, lon: 25.5, accuracy: 6);
      expect(ctrl.rawFixNotifier.value!.headingAccuracy, 12);
      await tester.pump(const Duration(milliseconds: 250));
      expect(ctrl.currentPosition.value!.headingAccuracy, 12);
    });

    testWidgets('GPS course takes over while walking and hands back', (
      tester,
    ) async {
      var now = DateTime.utc(2026, 11, 21, 9, 39);
      final ctrl = NavCameraFollowController(
        vsync: const TestVSync(),
        onMoveCamera: (_, _, _) {},
        onAnimateCamera: (_, _, _, _) {},
        clock: () => now,
      );
      addTearDown(ctrl.dispose);

      ctrl.onHeading(10, deadbandDeg: 0.1, accuracyDeg: 10);
      expect(ctrl.smoothedHeading, closeTo(10, 1e-9));

      final t0 = now;
      for (var s = 0; s < 5; s++) {
        now = t0.add(Duration(seconds: s));
        ctrl.onFix(
          lat: 45.5 + s * 1e-5,
          lon: 25.5,
          accuracy: 8,
          gpsHeading: 90,
          gpsSpeed: 1.2,
          deadbandDeg: 0.1,
          fixTime: now,
          stepsPerSecond: 1.8,
        );
      }
      expect(ctrl.smoothedHeading, closeTo(10, 1e-9), reason: 'not yet 5 s');

      for (var s = 5; s < 10; s++) {
        now = t0.add(Duration(seconds: s));
        ctrl.onFix(
          lat: 45.5 + s * 1e-5,
          lon: 25.5,
          accuracy: 8,
          gpsHeading: 90,
          gpsSpeed: 1.2,
          deadbandDeg: 0.1,
          fixTime: now,
          stepsPerSecond: 1.8,
        );
      }
      // 5 course updates with alpha 0.35 from 10°: 90 − 80 × 0.65^5 ≈ 80.7°.
      expect(ctrl.smoothedHeading!, greaterThan(75));
      expect(ctrl.rawFixNotifier.value!.headingAccuracy, 20);

      // Compass is ignored while the course is active.
      final before = ctrl.smoothedHeading!;
      ctrl.onHeading(10, deadbandDeg: 0.1, accuracyDeg: 10);
      expect(ctrl.smoothedHeading, before);

      // Standing still: steps stop -> compass again.
      now = t0.add(const Duration(seconds: 10));
      ctrl.onFix(
        lat: 45.5001,
        lon: 25.5,
        accuracy: 8,
        gpsHeading: 90,
        gpsSpeed: 0.1,
        deadbandDeg: 0.1,
        fixTime: now,
        stepsPerSecond: 0,
      );
      ctrl.onHeading(10, deadbandDeg: 0.1, accuracyDeg: 10);
      expect(ctrl.smoothedHeading!, lessThan(before));
      await tester.pump(const Duration(milliseconds: 250));
    });
  });
}
```

- [ ] **Step 16 — run, expect failure.** `cd app && flutter test test/services/navigation/nav_camera_follow_heading_test.dart` → compile errors (`accuracyDeg`, `fixTime`, `stepsPerSecond` are not parameters).

- [ ] **Step 17 — implement in `nav_camera_follow_controller.dart`.**

  Import (`:12-13`) before → after:
```dart
import 'package:wanderer/util/map/heading_math.dart'
    show lerpBearing, normalizeHeading, shortestAngleDelta;
```
```dart
import 'package:wanderer/util/map/heading_math.dart'
    show
        WalkingCourseArbiter,
        lerpBearing,
        normalizeHeading,
        shortestAngleDelta;
```
  Fields — after `bool _headingSensorActive = false;` (`:112`) add:
```dart
  /// Accuracy (degrees) of the heading in [_smoothedHeading]; null = unknown.
  double? _headingAccuracyDeg;

  /// GPS course on foot replaces the compass (A6).
  final WalkingCourseArbiter _course = WalkingCourseArbiter();
```
  `onFix` (`:128-152`) before → after. Before:
```dart
  void onFix({
    required double lat,
    required double lon,
    required double accuracy,
    double? gpsHeading,
    double? gpsSpeed,
    double deadbandDeg = 0.5,
  }) {
    rawFixNotifier.value = LocationMarkerPosition(
      latitude: lat,
      longitude: lon,
      accuracy: accuracy,
      heading: _smoothedHeading,
      headingAccuracy: _smoothedHeading == null ? null : 0,
    );
    animateMarkerTo(lat, lon, accuracy);
    if (_smoothedHeading == null &&
        gpsHeading != null &&
        gpsHeading.isFinite &&
        gpsHeading >= 0 &&
        gpsSpeed != null &&
        gpsSpeed > 0.5) {
      onHeading(gpsHeading, deadbandDeg: deadbandDeg);
    }
  }
```
  After (g1a may have added a validity guard at the top for A3 — keep it as the first statements):
```dart
  void onFix({
    required double lat,
    required double lon,
    required double accuracy,
    double? gpsHeading,
    double? gpsSpeed,
    double deadbandDeg = 0.5,
    DateTime? fixTime,
    double? stepsPerSecond,
  }) {
    final course = _course.onFix(
      at: fixTime ?? _clock(),
      courseDeg: gpsHeading,
      speedMps: gpsSpeed,
      accuracyM: accuracy,
      stepsPerSecond: stepsPerSecond,
    );
    if (course != null) {
      _applyHeading(
        course,
        deadbandDeg: deadbandDeg,
        accuracyDeg: WalkingCourseArbiter.courseAccuracyDeg,
      );
    } else if (_smoothedHeading == null &&
        gpsHeading != null &&
        gpsHeading.isFinite &&
        gpsHeading >= 0 &&
        gpsSpeed != null &&
        gpsSpeed > 0.5) {
      _applyHeading(
        gpsHeading,
        deadbandDeg: deadbandDeg,
        accuracyDeg: WalkingCourseArbiter.courseAccuracyDeg,
      );
    }
    rawFixNotifier.value = LocationMarkerPosition(
      latitude: lat,
      longitude: lon,
      accuracy: accuracy,
      heading: _smoothedHeading,
      headingAccuracy: _smoothedHeading == null ? null : _headingAccuracyDeg,
    );
    animateMarkerTo(lat, lon, accuracy);
  }
```
  (Heading is applied before publishing so the published fix already carries it.)

  `onHeading` (`:165-178`) before:
```dart
  /// Low-pass smooths a raw orientation-sensor heading in degrees and updates
  /// [headingNotifier] when the smoothed delta exceeds [deadbandDeg].
  void onHeading(double rawDegrees, {required double deadbandDeg}) {
    final normalized = normalizeHeading(rawDegrees);
    final previous = _smoothedHeading;
    _smoothedHeading = previous == null
        ? normalized
        : lerpBearing(previous, normalized, _kHeadingSmoothingAlpha);
    if (previous != null &&
        shortestAngleDelta(previous, _smoothedHeading!).abs() < deadbandDeg) {
      return;
    }
    headingNotifier.value = _smoothedHeading;
  }
```
  After:
```dart
  /// Compass heading (degrees, true north) with its accuracy. Ignored while
  /// the GPS course on foot is active and fresh (A6).
  void onHeading(
    double rawDegrees, {
    required double deadbandDeg,
    double? accuracyDeg,
  }) {
    if (_course.active) {
      if (!_course.isStale(_clock())) return;
      _course.reset();
    }
    _applyHeading(rawDegrees, deadbandDeg: deadbandDeg, accuracyDeg: accuracyDeg);
  }

  /// Low-pass smooths a heading in degrees and updates [headingNotifier] when
  /// the smoothed delta exceeds [deadbandDeg].
  void _applyHeading(
    double rawDegrees, {
    required double deadbandDeg,
    double? accuracyDeg,
  }) {
    if (!rawDegrees.isFinite) return;
    _headingAccuracyDeg = accuracyDeg;
    final normalized = normalizeHeading(rawDegrees);
    final previous = _smoothedHeading;
    _smoothedHeading = previous == null
        ? normalized
        : lerpBearing(previous, normalized, _kHeadingSmoothingAlpha);
    if (previous != null &&
        shortestAngleDelta(previous, _smoothedHeading!).abs() < deadbandDeg) {
      return;
    }
    headingNotifier.value = _smoothedHeading;
  }
```
  `_publishMarker` (`:277`): `headingAccuracy: _smoothedHeading == null ? null : 0,` → `headingAccuracy: _smoothedHeading == null ? null : _headingAccuracyDeg,`.

  Do **not** change `toggleHeadingUp`, `_onBearingFollowTick`, `_pushCamera` (G5/A3 territory) or the animation code.

- [ ] **Step 18 — run, expect pass.** `cd app && flutter test test/services/navigation/nav_camera_follow_heading_test.dart test/services/navigation/nav_camera_follow_controller_test.dart` → `All tests passed!`.

- [ ] **Step 19 — per-fix handler call (G1-owned method).** In `navigation_screen.dart`'s per-fix handler, the `_cameraFollow.onFix(...)` call (today `:815-822`) gets two more arguments; keep whatever lat/lon/accuracy g1a passes (filtered fix):
```dart
        _cameraFollow.onFix(
          lat: effectiveLat,
          lon: effectiveLon,
          accuracy: effectiveAcc,
          gpsHeading: pos.heading,
          gpsSpeed: pos.speed,
          deadbandDeg: _compassRateCfg.deadbandDeg,
          fixTime: pos.timestamp,
          stepsPerSecond: _powerEngine.stepsPerSecond,
        );
```
  If g1a's Kalman output (`FilteredFix`) is available at that point, prefer `gpsHeading: filtered.courseDeg ?? pos.heading` and `gpsSpeed: filtered.speedMps` (the filter's course is smoother than the raw fix-to-fix course); `fixTime` stays the fix's own time.

- [ ] **Step 20 — analyze.** `cd app && flutter analyze lib/util/map/heading_math.dart lib/services/power/mountain_motion_channel.dart lib/provider/compass_heading_stream_provider.dart lib/services/navigation/nav_camera_follow_controller.dart test/util/map/heading_from_rotation_matrix_test.dart test/util/map/heading_math_test.dart test/services/power/mountain_motion_channel_sensors_test.dart test/provider/compass_heading_stream_test.dart test/services/navigation/nav_camera_follow_heading_test.dart` → `No issues found!`. Native files: `cd app/android && ./gradlew :app:compileDebugKotlin` must succeed (compile only; no install). iOS: build check is part of Verification (`mcp` iOS build or Xcode), no `pod install`.

**What must NOT change:** native `stop`/`stopAllInternal`/`stopInternal`; the accelerometer listener `this` on Android; `CompassHeadingReading`'s two fields; `liveCompassProvider`'s acquire/release/replay behaviour; the camera calls in `location_follow_controller.dart` (G5).

**References:**
- Android `SensorEvent` (values of `TYPE_ROTATION_VECTOR`, incl. `values[4]` heading accuracy; `TYPE_PRESSURE` in hPa): https://developer.android.com/reference/android/hardware/SensorEvent
- Android `SensorManager.getRotationMatrixFromVector`, `getAltitude`, `SENSOR_STATUS_*`; `GeomagneticField.getDeclination`; `Display.getRotation` (ROTATION_90 = device turned counter-clockwise).
- Apple `CMAttitudeReferenceFrame.xTrueNorthZVertical` (magnetometer + location services, X = true north): https://developer.apple.com/documentation/coremotion/cmattitudereferenceframe/xtruenorthzvertical
- Apple `CMError` (`CMErrorTrueNorthNotAvailable`): https://developer.apple.com/documentation/coremotion/cmerror
- Apple `CLHeading.trueHeading` (valid only with location updates on the same manager), `CLLocationManager.startUpdatingHeading()`.
- `flutter_rotation_sensor-0.2.0` in the pub cache: `ios/Classes/FlutterRotationSensorPlugin.swift:40` (no reference frame, accuracy `-1.0` at `:47`), `lib/src/math/matrix3.dart:282-294` (`toEulerAngles`, `atan2(-b, e)`).
- Convention check for `CMAttitude.rotationMatrix` (reference→device; transpose for device axes in the reference frame): community note https://forum.xojo.com/37843-iosmotion-questions/ — not documented by Apple, hence the runtime gravity vote.

---

## Task A8: barometric altitude anchored to the terrain model

**Files:**
- Create `app/lib/util/navigation/baro_altitude_filter.dart`; test `app/test/util/navigation/baro_altitude_filter_test.dart`.
- Modify `app/lib/provider/navigation_stats_provider.dart` (imports `:1-9`, new top-level `BaroSample` + factory provider, fields after `:133`, `build` `:141`, `onPosition` `:189-253`, new methods, `_applyFrozen` `:331`); test `app/test/provider/navigation_stats_baro_test.dart`.
- Modify `MountainMotionPlugin.kt` and `MountainMotionPlugin.swift` (barometer halves; the method-channel cases were added in A6 steps 9–10).
- Modify `app/lib/routes/navigation_screen.dart` per-fix handler only (`:772-774`, before `:814`).

**Interfaces:**
- Consumes: C-3 `baro` events (`kind == MountainMotionEventKind.baro`, `baroRelM`, `at`) parsed by g1a; `MountainMotionChannel.startBarometer/stopBarometer/detach` (A6 step 7); `DemTileGrid.sampleElevation` / `ensureTileLoaded` / `latLonToTile` (existing).
- Produces:
  ```dart
  class BaroAltitudeFilter { void addBaro(double relM, DateTime at); bool addAnchor(double demEleM, {required double accuracyM, required DateTime at}); bool hasBaro(DateTime now); double? altitudeM(DateTime now); double? get continuousAltitudeM; double? get relativeM; int get generation; void reset(); }
  class BaroSample { const BaroSample({required double relM, required DateTime at}); }
  final baroSampleStreamFactoryProvider; // Provider<Stream<BaroSample> Function()>
  // NavigationStatsNotifier:
  static const kBaroHysteresisMeters = 3.0;
  void onBaroSample(BaroSample sample);
  void onTerrainElevation(double demEleM, {required double accuracyM, required DateTime at});
  double? get baroAltitudeM; // absolute, null until a DEM anchor or when baro is stale
  ```

**Current code:**
- `provider/navigation_stats_provider.dart:225-241`:
  ```dart
      var gain = state.elevationGainMeters;
      var loss = state.elevationLossMeters;
      if (hasUsableAltitude(pos)) {
        if (_lastAltitude != null) {
          final delta = pos.altitude - _lastAltitude!;
          if (delta.abs() >= kAltitudeNoiseFloorMeters) {
            if (delta > 0) {
              gain += delta;
            } else {
              loss += -delta;
            }
            _lastAltitude = pos.altitude;
          }
        } else {
          _lastAltitude = pos.altitude;
        }
      }
  ```
- `provider/navigation_stats_provider.dart:329-331`:
  ```dart
        // Re-anchor so the frozen interval contributes no distance/elevation.
        _lastPoint = null;
        _lastAltitude = null;
  ```
- `routes/navigation_screen.dart:773-774`:
  ```dart
          final usableAlt = hasUsableAltitude(pos) ? pos.altitude : null;
          if (usableAlt != null) _lastKnownAltitudeM = usableAlt;
  ```
- `routes/navigation_screen.dart:814`: `_statsNotifier.onPosition(pos);`

**How it works.** Native sends altitude *relative to when the barometer started* (`relM`, metres, ±0.1 m resolution, drifts with the weather: 1 hPa ≈ 8.5 m). Dart keeps `altitude = mean(last 5 relM) + offset`. The offset is seeded from the first good terrain anchor (DEM elevation under a fix with accuracy ≤ 10 m, baro sample ≤ 10 s old) and then follows later anchors with a first-order low pass, time constant 10 min — a 1 hPa/2 h weather drift is absorbed, but the ±5–15 m DEM/position noise of single anchors is averaged away. **GPS altitude is never an anchor** (it was up to +60 m off in the field test). Gain/loss use `continuousAltitudeM` (relative + offset or 0 before the first anchor), so the barometer counts climb even with no terrain tile at all; a seed or re-seed bumps `generation` and the stats re-anchor their reference instead of counting the jump.

### Steps

- [ ] **Step 1 — failing filter tests.** Create `app/test/util/navigation/baro_altitude_filter_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/navigation/baro_altitude_filter.dart';

void main() {
  final t0 = DateTime.utc(2026, 11, 21, 8);
  DateTime at(int s) => t0.add(Duration(seconds: s));

  test('no altitude before the first terrain anchor', () {
    final f = BaroAltitudeFilter()..addBaro(0, at(0));
    expect(f.hasBaro(at(0)), isTrue);
    expect(f.altitudeM(at(0)), isNull);
    expect(f.continuousAltitudeM, 0);
    expect(f.addAnchor(1000, accuracyM: 6, at: at(1)), isTrue);
    expect(f.altitudeM(at(1)), closeTo(1000, 1e-9));
    expect(f.generation, 1);
  });

  test('rejects poor accuracy, stale baro and non-finite input', () {
    final f = BaroAltitudeFilter()..addBaro(0, at(0));
    expect(f.addAnchor(1000, accuracyM: 15, at: at(1)), isFalse);
    expect(f.addAnchor(1000, accuracyM: 6, at: at(11)), isFalse);
    expect(f.addAnchor(double.nan, accuracyM: 6, at: at(1)), isFalse);
    f.addBaro(double.infinity, at(2));
    expect(f.relativeM, 0);
    expect(f.hasBaro(at(11)), isFalse);
  });

  test('mean of the last 5 baro samples', () {
    final f = BaroAltitudeFilter();
    for (final v in [0.0, 0.0, 0.0, 0.0, 5.0]) {
      f.addBaro(v, at(0));
    }
    expect(f.relativeM, closeTo(1, 1e-9));
    f.addBaro(5, at(1));
    expect(f.relativeM, closeTo(2, 1e-9));
  });

  test('offset follows anchors with a 10 minute time constant', () {
    final f = BaroAltitudeFilter();
    f.addBaro(0, at(0));
    f.addAnchor(1000, accuracyM: 6, at: at(0));
    for (var s = 1; s <= 600; s++) {
      f.addBaro(0, at(s));
      f.addAnchor(1010, accuracyM: 6, at: at(s));
    }
    // 1000 + 10 * (1 - (600/601)^600) = 1006.32
    expect(f.altitudeM(at(600)), closeTo(1006.32, 0.05));
    expect(f.generation, 1, reason: 'slow following is not a re-seed');
  });

  test('a long gap is clamped to 60 s of learning', () {
    final f = BaroAltitudeFilter();
    f.addBaro(0, at(0));
    f.addAnchor(1000, accuracyM: 6, at: at(0));
    f.addBaro(0, at(1800));
    f.addAnchor(1010, accuracyM: 6, at: at(1800));
    // k = 60 / (600 + 60)
    expect(f.altitudeM(at(1800)), closeTo(1000 + 10 * 60 / 660, 1e-6));
  });

  test('outliers are ignored; 20 in a row re-seed', () {
    final f = BaroAltitudeFilter();
    f.addBaro(0, at(0));
    f.addAnchor(1000, accuracyM: 6, at: at(0));
    for (var s = 1; s < 20; s++) {
      f.addBaro(0, at(s));
      expect(f.addAnchor(1100, accuracyM: 6, at: at(s)), isFalse);
    }
    expect(f.altitudeM(at(19)), closeTo(1000, 1e-9));
    f.addBaro(0, at(20));
    expect(f.addAnchor(1100, accuracyM: 6, at: at(20)), isTrue);
    expect(f.altitudeM(at(20)), closeTo(1100, 1e-9));
    expect(f.generation, 2);
  });

  test('reset forgets everything and bumps the generation', () {
    final f = BaroAltitudeFilter()..addBaro(3, at(0));
    f.addAnchor(1000, accuracyM: 6, at: at(0));
    f.reset();
    expect(f.relativeM, isNull);
    expect(f.altitudeM(at(0)), isNull);
    expect(f.generation, 2);
  });
}
```

- [ ] **Step 2 — run, expect failure.** `cd app && flutter test test/util/navigation/baro_altitude_filter_test.dart` → `Error: Couldn't resolve the package 'wanderer' … baro_altitude_filter.dart` / `BaroAltitudeFilter isn't a type`.

- [ ] **Step 3 — implement.** Create `app/lib/util/navigation/baro_altitude_filter.dart`:

```dart
/// Barometric altitude = relative barometer altitude + an offset learned
/// slowly from the terrain model (Wave F A8).
///
/// Pure Dart, no clock of its own: every call carries its timestamp.
class BaroAltitudeFilter {
  /// Time constant of the offset low pass. Weather moves the pressure by
  /// ~1 hPa (≈ 8.5 m) over hours; DEM anchors are noisy by ±5–15 m per fix.
  static const Duration tau = Duration(minutes: 10);

  /// Longest interval one anchor may "learn" for (GPS pause, tunnel, app in
  /// background): without the clamp, one anchor after an hour would replace
  /// the offset outright.
  static const Duration maxLearnStep = Duration(seconds: 60);

  /// Anchors that disagree with the current offset by more than this are a
  /// wrong DEM pixel (cliff edge, bridge) or a bad fix, not drift.
  static const double outlierM = 50.0;

  /// This many outliers in a row mean the offset itself is wrong (barometer
  /// restarted, airplane-mode jump): seed again.
  static const int reseedAfterOutliers = 20;

  /// Fix accuracy (horizontal, m) required for a terrain anchor. At 10 m on
  /// a 30° slope the DEM under the fix is within ±6 m.
  static const double maxAnchorAccuracyM = 10.0;

  /// A baro value older than this is not used (sensor stopped).
  static const Duration maxBaroAge = Duration(seconds: 10);

  /// Samples averaged (1 Hz native → 5 s), removes ±0.3 m sensor noise.
  static const int smoothSamples = 5;

  final List<double> _recent = <double>[];
  double? _relM;
  DateTime? _relAt;
  double? _offset;
  DateTime? _lastAnchorAt;
  int _outliersInRow = 0;
  int _generation = 0;

  /// Increments when the offset is seeded or re-seeded (a step in altitude
  /// that must not count as climb) and on [reset].
  int get generation => _generation;

  /// Smoothed relative altitude (m since the barometer started), or null.
  double? get relativeM => _relM;

  /// Relative + offset (0 before the first anchor). Continuous between
  /// generations; use it for gain/loss.
  double? get continuousAltitudeM {
    final rel = _relM;
    if (rel == null) return null;
    return rel + (_offset ?? 0.0);
  }

  bool hasBaro(DateTime now) {
    final at = _relAt;
    if (at == null) return false;
    return now.difference(at).abs() <= maxBaroAge;
  }

  /// Absolute altitude (m above sea level), or null without a fresh baro
  /// sample or before the first anchor.
  double? altitudeM(DateTime now) {
    final offset = _offset;
    final rel = _relM;
    if (offset == null || rel == null || !hasBaro(now)) return null;
    return rel + offset;
  }

  void addBaro(double relM, DateTime at) {
    if (!relM.isFinite) return;
    _recent.add(relM);
    if (_recent.length > smoothSamples) _recent.removeAt(0);
    var sum = 0.0;
    for (final v in _recent) {
      sum += v;
    }
    _relM = sum / _recent.length;
    _relAt = at;
  }

  /// Feeds the terrain elevation under a fix. Returns true when used.
  bool addAnchor(
    double demEleM, {
    required double accuracyM,
    required DateTime at,
  }) {
    if (!demEleM.isFinite || !accuracyM.isFinite) return false;
    if (accuracyM > maxAnchorAccuracyM) return false;
    final rel = _relM;
    if (rel == null || !hasBaro(at)) return false;
    final target = demEleM - rel;
    final offset = _offset;
    if (offset == null) {
      _seed(target, at);
      return true;
    }
    final err = target - offset;
    if (err.abs() > outlierM) {
      _outliersInRow++;
      if (_outliersInRow >= reseedAfterOutliers) {
        _seed(target, at);
        return true;
      }
      return false;
    }
    _outliersInRow = 0;
    final last = _lastAnchorAt ?? at;
    var dtMs = at.difference(last).inMilliseconds;
    if (dtMs < 0) dtMs = 0;
    if (dtMs > maxLearnStep.inMilliseconds) dtMs = maxLearnStep.inMilliseconds;
    final k = dtMs / (tau.inMilliseconds + dtMs);
    _offset = offset + k * err;
    _lastAnchorAt = at;
    return true;
  }

  void reset() {
    _recent.clear();
    _relM = null;
    _relAt = null;
    _offset = null;
    _lastAnchorAt = null;
    _outliersInRow = 0;
    _generation++;
  }

  void _seed(double offset, DateTime at) {
    _offset = offset;
    _lastAnchorAt = at;
    _outliersInRow = 0;
    _generation++;
  }
}
```

- [ ] **Step 4 — run, expect pass.** `cd app && flutter test test/util/navigation/baro_altitude_filter_test.dart` → `All tests passed!`.

- [ ] **Step 5 — failing stats tests.** Create `app/test/provider/navigation_stats_baro_test.dart`:

```dart
import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:wanderer/models/navigate_response.dart';
import 'package:wanderer/provider/navigation_stats_provider.dart';

NavigateResponse _response() => const NavigateResponse(
  shape: [
    [45.40, 25.50],
    [45.41, 25.50],
  ],
  maneuvers: [
    NavigateManeuver(
      instruction: 'Start',
      length: 0.0,
      beginShapeIndex: 0,
      bearing: 0.0,
    ),
  ],
);

Position _pos(DateTime at, {double altitude = 0, double accuracy = 6}) =>
    Position(
      latitude: 45.40,
      longitude: 25.50,
      timestamp: at,
      accuracy: accuracy,
      altitude: altitude,
      altitudeAccuracy: 5,
      heading: 0,
      headingAccuracy: 5,
      speed: 1.0,
      speedAccuracy: 1,
    );

void main() {
  late StreamController<BaroSample> source;
  late ProviderContainer container;
  late NavigationStatsNotifierProvider provider;
  final t0 = DateTime.utc(2026, 11, 21, 8);
  DateTime at(int s) => t0.add(Duration(seconds: s));

  setUp(() {
    source = StreamController<BaroSample>.broadcast(sync: true);
    container = ProviderContainer(
      overrides: [
        baroSampleStreamFactoryProvider.overrideWithValue(() => source.stream),
      ],
    );
    provider = navigationStatsProvider(_response());
    container.listen(provider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await source.close();
  });

  test('2 h replay: drift 1 hPa, noise ±0.3 m, noisy GPS altitude ignored', () {
    final n = container.read(provider.notifier);
    final rnd = Random(42);
    double truth(int s) =>
        s <= 3600 ? 1000 + 600 * s / 3600 : 1600 - 400 * (s - 3600) / 3600;

    source.add(BaroSample(relM: 0, at: at(0)));
    n.onPosition(_pos(at(0), altitude: 1000));
    for (var s = 1; s <= 7200; s++) {
      final drift = 8.5 * s / 7200;
      final noise = rnd.nextDouble() * 0.6 - 0.3;
      source.add(BaroSample(relM: truth(s) - 1000 + drift + noise, at: at(s)));
      if (s % 5 == 0) {
        n.onTerrainElevation(
          truth(s) + rnd.nextDouble() * 10 - 5,
          accuracyM: 6,
          at: at(s),
        );
        // GPS altitude wobbles ±40 m: must not count while baro is fresh.
        n.onPosition(_pos(at(s), altitude: truth(s) + 40 * sin(s / 60)));
      }
    }
    final st = container.read(provider);
    expect(st.elevationGainMeters, closeTo(600, 30));
    expect(st.elevationLossMeters, closeTo(400, 20));
    expect(n.baroAltitudeM, closeTo(1200, 5));
  });

  test('no accumulation while stationary; re-anchors after', () {
    final n = container.read(provider.notifier);
    source.add(BaroSample(relM: 0, at: at(0)));
    n.onPosition(_pos(at(0)));
    n.setStationary(true);
    for (var s = 1; s <= 50; s++) {
      source.add(BaroSample(relM: s.toDouble(), at: at(s)));
    }
    expect(container.read(provider).elevationGainMeters, 0);
    n.setStationary(false);
    for (var s = 51; s <= 60; s++) {
      source.add(BaroSample(relM: 50.0 + (s - 50), at: at(s)));
    }
    // Reference re-anchored at the first sample after unfreezing (mean ~47),
    // then +10 m climbed -> between 3 and 13 m, never the 50 m frozen climb.
    final gain = container.read(provider).elevationGainMeters;
    expect(gain, greaterThanOrEqualTo(3));
    expect(gain, lessThan(14));
  });

  test('GPS elevation takes over when the barometer goes stale', () {
    final n = container.read(provider.notifier);
    source.add(BaroSample(relM: 0, at: at(0)));
    n.onPosition(_pos(at(0), altitude: 900));
    n.onPosition(_pos(at(20), altitude: 1000));
    n.onPosition(_pos(at(21), altitude: 1010));
    expect(container.read(provider).elevationGainMeters, closeTo(10, 1e-9));
    expect(n.baroAltitudeM, isNull);
  });

  test('without any barometer the GPS path is unchanged', () {
    final n = container.read(provider.notifier);
    n.onPosition(_pos(at(0), altitude: 1000));
    n.onPosition(_pos(at(1), altitude: 1005));
    expect(container.read(provider).elevationGainMeters, closeTo(5, 1e-9));
    expect(n.baroAltitudeM, isNull);
  });
}
```
  (`NavigationStatsNotifierProvider` is the generated family-element type; if riverpod_generator 4 names it differently in `navigation_stats_provider.g.dart`, use `final provider = navigationStatsProvider(_response());` inside each test instead of the `late` field.)

- [ ] **Step 6 — run, expect failure.** `cd app && flutter test test/provider/navigation_stats_baro_test.dart` → compile errors (`BaroSample`, `baroSampleStreamFactoryProvider`, `onTerrainElevation`, `baroAltitudeM` undefined).

- [ ] **Step 7 — implement in `navigation_stats_provider.dart`.**

  Imports — after `import 'package:wanderer/models/navigate_response.dart';` (`:7`):
```dart
import 'package:wanderer/services/power/mountain_motion_channel.dart';
```
  and after the `hasUsableAltitude` import (`:9`):
```dart
import 'package:wanderer/util/navigation/baro_altitude_filter.dart';
```
  New top-level code — after the `NavigationStatsSeed` class (`:76`), before the `// Notifier` banner:
```dart
/// One barometer sample (contract C-3 `baro`): metres relative to when the
/// barometer started.
class BaroSample {
  const BaroSample({required this.relM, required this.at});

  final double relM;
  final DateTime at;
}

/// Adapts the motion channel's `baro` events; starts the barometer on listen
/// and stops it on cancel. Empty on platforms without the plugin (tests).
Stream<BaroSample> baroSamplesFromChannel(MountainMotionChannel channel) {
  if (!channel.isSupported) return const Stream<BaroSample>.empty();
  StreamSubscription<MountainMotionEvent>? sub;
  late final StreamController<BaroSample> controller;
  controller = StreamController<BaroSample>(
    onListen: () {
      sub = channel.events
          .where((e) => e.kind == MountainMotionEventKind.baro)
          .listen((e) {
            final rel = e.baroRelM;
            if (rel == null || !rel.isFinite) return;
            controller.add(BaroSample(relM: rel, at: e.at ?? DateTime.now()));
          });
      unawaited(channel.startBarometer());
    },
    onCancel: () async {
      await sub?.cancel();
      sub = null;
      await channel.stopBarometer();
      await channel.detach();
    },
  );
  return controller.stream;
}

/// Injectable barometer source (tests override it).
final baroSampleStreamFactoryProvider =
    Provider<Stream<BaroSample> Function()>((ref) {
      return () => baroSamplesFromChannel(MountainMotionChannel());
    });
```
  (`Provider` comes from `riverpod_annotation`, which re-exports riverpod; if the analyzer says otherwise, add `import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider;`.)

  Fields — after `Geographic? _lastPoint;` (`:133`):
```dart
  /// Barometric altitude gain/loss hysteresis (metres). Larger than the GPS
  /// floor's 2 m would suggest? No: the barometer is smooth, so 3 m is a
  /// real 3 m — it filters door slams, wind gusts and the 5-sample lag.
  static const kBaroHysteresisMeters = 3.0;

  /// Relative barometer + DEM-learned offset (A8).
  final BaroAltitudeFilter _baro = BaroAltitudeFilter();

  /// Reference for barometric gain/loss; null = re-anchor on next sample.
  double? _lastBaroAltitude;

  /// [BaroAltitudeFilter.generation] the reference belongs to.
  int _baroGeneration = 0;

  /// Newest fix / baro / anchor time — judges barometer freshness.
  DateTime? _lastEventAt;
```
  `build` — after `ref.onDispose(() => _ticker?.cancel());` (`:141`):
```dart
    final baroSub = ref
        .read(baroSampleStreamFactoryProvider)()
        .listen(onBaroSample, onError: (Object _) {});
    ref.onDispose(baroSub.cancel);
```
  `onPosition` — first statement of the method (before `// While frozen…`, `:190`):
```dart
    _noteEvent(pos.timestamp);
```
  and the elevation block (`:225-241`), before → after. Before: quoted in **Current code** above. After:
```dart
    var gain = state.elevationGainMeters;
    var loss = state.elevationLossMeters;
    if (_baro.hasBaro(pos.timestamp)) {
      // The barometer owns gain/loss while it is fresh (A8, onBaroSample).
      // Drop the GPS reference so GPS re-anchors cleanly if baro stops.
      _lastAltitude = null;
    } else if (hasUsableAltitude(pos)) {
      if (_lastAltitude != null) {
        final delta = pos.altitude - _lastAltitude!;
        if (delta.abs() >= kAltitudeNoiseFloorMeters) {
          if (delta > 0) {
            gain += delta;
          } else {
            loss += -delta;
          }
          _lastAltitude = pos.altitude;
        }
      } else {
        _lastAltitude = pos.altitude;
      }
    }
```
  New methods — after `Duration get pausedAccum => _pausedAccum;` (`:181`):
```dart
  /// Absolute barometric altitude (m), or null without a fresh barometer or
  /// before the first terrain anchor. Used for the breadcrumb `ele`, SOS and
  /// the peak finder's observer height (A8/A10).
  double? get baroAltitudeM {
    final at = _lastEventAt;
    return at == null ? null : _baro.altitudeM(at);
  }

  /// Terrain-model elevation under a fix (A8 anchor). Never pass GPS altitude.
  void onTerrainElevation(
    double demEleM, {
    required double accuracyM,
    required DateTime at,
  }) {
    _noteEvent(at);
    _baro.addAnchor(demEleM, accuracyM: accuracyM, at: at);
  }

  /// One barometer sample: updates the filter and, when not frozen and the
  /// session has started, accumulates gain/loss with [kBaroHysteresisMeters].
  void onBaroSample(BaroSample sample) {
    _baro.addBaro(sample.relM, sample.at);
    _noteEvent(sample.at);
    if (state.isPaused || state.isStationary || _start == null) return;
    final alt = _baro.continuousAltitudeM;
    if (alt == null) return;
    if (_lastBaroAltitude == null || _baroGeneration != _baro.generation) {
      _baroGeneration = _baro.generation;
      _lastBaroAltitude = alt;
      return;
    }
    final delta = alt - _lastBaroAltitude!;
    if (delta.abs() < kBaroHysteresisMeters) return;
    state = delta > 0
        ? state.copyWith(elevationGainMeters: state.elevationGainMeters + delta)
        : state.copyWith(elevationLossMeters: state.elevationLossMeters - delta);
    _lastBaroAltitude = alt;
  }

  void _noteEvent(DateTime at) {
    final last = _lastEventAt;
    if (last == null || at.isAfter(last)) _lastEventAt = at;
  }
```
  `_applyFrozen` (`:329-331`) after → add one line:
```dart
      // Re-anchor so the frozen interval contributes no distance/elevation.
      _lastPoint = null;
      _lastAltitude = null;
      _lastBaroAltitude = null;
```
  No change to `NavigationStats`/`NavigationStatsSeed` or to `build`'s signature, so `navigation_stats_provider.g.dart`/`.freezed.dart` need **no** regeneration. `kAltitudeNoiseFloorMeters` and `session_gap_backfill.dart` stay as they are (the gap backfill works on GPS points only).

- [ ] **Step 8 — run, expect pass.** `cd app && flutter test test/provider/navigation_stats_baro_test.dart test/provider/navigation_stats_provider_test.dart` → `All tests passed!` (on the test host `MountainMotionChannel().isSupported` is false, so the default factory yields an empty stream and the old tests are unaffected).

- [ ] **Step 9 — Android barometer.** In `MountainMotionPlugin.kt`, in the Wave F field block added by A6 step 9, after `attitudeListener`:
```kotlin
    private val baroListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent?) {
            if (event == null || event.values.isEmpty()) return
            val hpa = event.values[0]
            // Outside 300–1100 hPa (≈ +9 km .. −700 m) is a sensor glitch.
            if (!hpa.isFinite() || hpa < 300f || hpa > 1100f) return
            if (lastBaroEventNs != 0L && event.timestamp - lastBaroEventNs < BARO_MIN_INTERVAL_NS) return
            lastBaroEventNs = event.timestamp
            if (baroRefHpa.isNaN()) {
                // Reference = median of the first 3 samples (the first one after
                // registration is often stale on some vendors).
                baroWarmup.add(hpa)
                if (baroWarmup.size < 3) return
                baroWarmup.sort()
                baroRefHpa = baroWarmup[1]
                baroWarmup.clear()
            }
            val p0 = SensorManager.PRESSURE_STANDARD_ATMOSPHERE
            val relM = SensorManager.getAltitude(p0, hpa) - SensorManager.getAltitude(p0, baroRefHpa)
            emitOnMain(
                mapOf(
                    "kind" to "baro",
                    "relM" to relM.toDouble(),
                    "t" to wallClockMs(event.timestamp),
                ),
            )
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }
```
  New members — next to `startAttitudeInternal`:
```kotlin
    private fun startBarometerInternal(): Boolean {
        val sm = sensorManager ?: return false
        val sensor = pressureSensor ?: return false
        if (baroRegistered) return true
        baroRefHpa = Float.NaN
        baroWarmup.clear()
        lastBaroEventNs = 0L
        // 1 Hz with up to 5 s batching: the sensor hub buffers, the CPU wakes
        // ~every 5 s instead of every second.
        baroRegistered = sm.registerListener(
            baroListener,
            sensor,
            BARO_SAMPLING_US,
            BARO_MAX_LATENCY_US,
            ensureSensorHandler(),
        )
        if (!baroRegistered) releaseSensorThreadIfIdle()
        return baroRegistered
    }

    private fun stopBarometerInternal() {
        val sm = sensorManager
        if (baroRegistered && sm != null) {
            runCatching { sm.unregisterListener(baroListener) }
        }
        baroRegistered = false
        releaseSensorThreadIfIdle()
    }
```
  Constants — in `companion object`:
```kotlin
        private const val BARO_SAMPLING_US = 1_000_000
        private const val BARO_MAX_LATENCY_US = 5_000_000
        private const val BARO_MIN_INTERVAL_NS = 900_000_000L // ≤ 1 event/s to Dart
```
  No barometer (`getDefaultSensor(TYPE_PRESSURE) == null`, most budget phones) → `startBarometer` returns `false`, no events, the stats keep the GPS path. Battery: a pressure sensor draws ≈ 0.004–0.1 mA (datasheets of the usual Bosch/ST parts); with batching the cost is negligible next to GPS.

- [ ] **Step 10 — iOS barometer.** In `MountainMotionPlugin.swift`, next to the attitude methods (A6 step 10):
```swift
  // MARK: Barometer (A8)

  private func startBarometer() -> Bool {
    guard CMAltimeter.isRelativeAltitudeAvailable() else { return false }
    switch CMAltimeter.authorizationStatus() {
    case .denied, .restricted:
      return false
    default:
      break // .notDetermined triggers the Motion prompt (NSMotionUsageDescription)
    }
    if baroRunning { return true }
    baroRunning = true
    sensorQueue.addOperation { [weak self] in self?.lastBaroTimestamp = 0 }
    altimeter.startRelativeAltitudeUpdates(to: sensorQueue) { [weak self] data, error in
      guard let self = self else { return }
      if let nsError = error as NSError? {
        if nsError.domain == CMErrorDomain,
           nsError.code == Int(CMErrorMotionActivityNotAuthorized.rawValue) {
          DispatchQueue.main.async { self.stopBarometer() }
        }
        return
      }
      guard let data = data else { return }
      if data.timestamp - self.lastBaroTimestamp < 0.9 { return }
      self.lastBaroTimestamp = data.timestamp
      let rel = data.relativeAltitude.doubleValue
      let t = self.wallMs(data.timestamp)
      DispatchQueue.main.async {
        guard self.baroRunning, let sink = self.eventSink else { return }
        sink(["kind": "baro", "relM": rel, "t": t])
      }
    }
    return true
  }

  private func stopBarometer() {
    baroRunning = false
    altimeter.stopRelativeAltitudeUpdates()
  }
```
  `CMAltimeter` relative altitude is relative to the start of updates, delivered about once per second; the 0.9 s throttle only guards against bursts. Authorization: `CMAltimeter` uses the Motion & Fitness permission; the app already declares `NSMotionUsageDescription` (`Info.plist:128`, see Additions for Step 0 for the new text, which must keep „barometrul”). Battery: negligible (the barometer is always on for the system's floor counting).

- [ ] **Step 11 — per-fix handler (G1-owned).** In `navigation_screen.dart`, replace `:773-774` (or g1a's rewritten equivalent of the `usableAlt` line — keep their surrounding code) with:
```dart
        // A8: terrain anchor for the barometer (DEM under a good raw fix;
        // GPS altitude is never an anchor). Load the tile under the fix when
        // it is missing; the grid de-duplicates concurrent loads.
        if (pos.accuracy <= BaroAltitudeFilter.maxAnchorAccuracyM) {
          final demEle = _demGrid.sampleElevation(pos.latitude, pos.longitude);
          if (demEle != null) {
            _statsNotifier.onTerrainElevation(
              demEle,
              accuracyM: pos.accuracy,
              at: pos.timestamp,
            );
          } else if (ref.read(onlineStatusProvider)) {
            final tile = DemTileGrid.latLonToTile(pos.latitude, pos.longitude);
            unawaited(_demGrid.ensureTileLoaded(tile.x, tile.y));
          }
        }
        final baroAlt = _statsNotifier.baroAltitudeM;
        final usableAlt =
            baroAlt ?? (hasUsableAltitude(pos) ? pos.altitude : null);
        if (usableAlt != null) _lastKnownAltitudeM = usableAlt;
```
  Add `import 'package:wanderer/util/navigation/baro_altitude_filter.dart';` to the screen's imports (alphabetical, after `…/util/navigation/` entries that precede it). `usableAlt` then flows unchanged into `_lastRawSelfFix.ele` (`:781`) and the breadcrumb (`_navNotifier.onPosition(altitude: usableAlt, …)`, `:806`), so the saved GPX uses barometric altitude when present. `_statsNotifier.onPosition(pos)` (`:814`) stays as it is. The online gate matters: an offline HTTP failure marks the tile failed for the whole session (`dem_tile_grid.dart:449-460`, `_failedTiles`).

- [ ] **Step 12 — analyze.** `cd app && flutter analyze lib/util/navigation/baro_altitude_filter.dart lib/provider/navigation_stats_provider.dart lib/routes/navigation_screen.dart test/util/navigation/baro_altitude_filter_test.dart test/provider/navigation_stats_baro_test.dart` → `No issues found!`; `cd app/android && ./gradlew :app:compileDebugKotlin` → `BUILD SUCCESSFUL`.

**Constants and reasons:** τ = 10 min (absorbs a weather front of a few hPa/h within ~20 min while averaging ~120 noisy anchors); 60 s learn clamp; 50 m outlier (a DEM pixel next to a 100 m cliff); 20 outliers to re-seed (≈ 20 good fixes, 20–100 s); anchor accuracy ≤ 10 m (main plan); baro freshness 10 s (native sends at 1 Hz, Android batching up to 5 s); 5-sample mean; 3 m hysteresis (main plan).

**Edge cases:** phone without a barometer → `startBarometer` false, GPS path as today; Motion permission denied (iOS) → false, GPS path; barometer started but never anchored (offline, no tiles) → gain/loss still from the barometer, `baroAltitudeM` null → breadcrumb `ele` falls back to GPS; navigation resumed after the app was killed → native relative altitude restarts at 0, the provider's filter is new (new session state), first anchor seeds; airplane cabin / car with closed windows pressure jumps → outliers, re-seed after 20.

**What must NOT change:** `NavigationStats`/`NavigationStatsSeed` fields (persisted); `kAltitudeNoiseFloorMeters` (shared with the gap backfill); GPS elevation behaviour when no barometer is fresh (all existing tests in `navigation_stats_provider_test.dart` must pass unchanged).

**References:** Android `Sensor.TYPE_PRESSURE` (hPa), `SensorManager.getAltitude(p0, p)`, `SensorManager.registerListener(listener, sensor, samplingPeriodUs, maxReportLatencyUs, handler)`; Apple `CMAltimeter.startRelativeAltitudeUpdates(to:withHandler:)`, `CMAltimeter.authorizationStatus()`, `CMAltitudeData.relativeAltitude` (metres since start); `CMErrorMotionActivityNotAuthorized`.

---

## Task A10: „Ce vârf văd în față?” that matches what you see (T13)

**Files:**
- Modify `app/lib/util/navigation/dem_tile_grid.dart` — **additive only** (new import, new top-level class `DemTerrainSnapshot` at the end of the file, new members inside `DemTileGrid`; no existing line changes; G5 also edits this file).
- Modify `app/lib/util/navigation/peak_finder_engine.dart` (imports, new constants + top-level functions, `computePanorama` body `:169-294`, `selectViewportPeaks` default `:299`, new method).
- Rewrite `app/lib/components/navigation/peak_finder_sheet.dart`.
- Modify `app/lib/routes/navigation_screen.dart` `_openPeakFinderSheet` only (`:2634-2672`).
- Tests: extend `app/test/util/navigation/peak_finder_engine_test.dart`; new `app/test/util/navigation/dem_tile_grid_coarse_test.dart`; new `app/test/components/navigation/peak_finder_sheet_test.dart`.

**Interfaces:**
- Consumes: A6 `liveCompassProvider` readings with real accuracy (C-5); A8 `NavigationStatsNotifier.baroAltitudeM`; A7 (g1a) filtered position via `_currentGeoFix()` (`_cameraFollow.latestLat/Lon` is fed the filtered fix by g1a's per-fix handler).
- Produces:
  ```dart
  // dem_tile_grid.dart
  static const int coarseZoom = 11; static const int maxCoarseTiles = 24;
  static ({int x, int y, double u, double v}) latLonToTileAtZoom(double lat, double lon, int z);
  Future<void> prefetchCoarseRadius(double lat, double lon, {double radiusMeters = 25000.0, int maxTiles = 18});
  double? sampleElevationCoarse(double lat, double lon);
  double? sampleElevationAnyZoom(double lat, double lon);
  DemTerrainSnapshot terrainSnapshotAround(double lat, double lon, {double radiusMeters = 35000.0});
  void clearCoarseTiles();
  class DemTerrainSnapshot { double? sample(double lat, double lon); int get tileCount; }
  // peak_finder_engine.dart
  const double kPeakFinderFovDeg = 60.0; kPeakFinderFineRadiusM = 8000.0; kPeakFinderFineMaxTiles = 12; kPeakFinderCoarseRadiusM = 25000.0; kPeakFinderCoarseMaxTiles = 18; kPeakFinderRecomputeMoveM = 150.0;
  typedef ElevationSampler = double? Function(double lat, double lon);
  HorizonPanorama computeHorizonPanorama({required ElevationSampler sample, required List<PeakEntryModel> peaks, required double lat, required double lon, double? observerGroundEleM, String localeCode = 'ro', double maxRadiusM = 35000.0});
  Future<HorizonPanorama> computeHorizonPanoramaInBackground({required DemTerrainSnapshot terrain, required List<PeakEntryModel> peaks, required double lat, required double lon, double? observerGroundEleM, String localeCode = 'ro', double maxRadiusM = 35000.0});
  Future<HorizonPanorama> OfflinePeakFinder.computePanoramaInBackground(DemTerrainSnapshot terrain, double lat, double lon, double? observerGroundEleM, {String localeCode = 'ro', double maxRadiusM = 35000.0});
  // peak_finder_sheet.dart
  const double kPeakFinderBadAccuracyDeg = 25.0;
  PeakFinderSheet({required ValueListenable<HorizonPanorama> panorama, required OfflinePeakFinder finder, required ValueChanged<PeakEntryModel> onSelectPeak});
  ```

**Current code:**
- `routes/navigation_screen.dart:2634-2672` (whole method):
  ```dart
    Future<void> _openPeakFinderSheet(BuildContext context) async {
      await _peakFinder.ensureLoaded();
      if (!mounted) return;
      final center =
          _currentGeoFix() ??
          _navTrackPoints.firstOrNull?.geographic ??
          const ml.Geographic(lat: 45.4457, lon: 25.4563);
      if (ref.read(onlineStatusProvider) &&
          _demGrid.sampleElevation(center.lat, center.lon) == null) {
        await _demGrid.prefetchCorridor([center]);
        if (!mounted) return;
      }
      final panorama = _peakFinder.computePanorama(
        _demGrid,
        center.lat,
        center.lon,
        _lastKnownAltitudeM,
        localeCode: _localeCode,
      );
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => PeakFinderSheet(
          panorama: panorama,
          finder: _peakFinder,
          onSelectPeak: (peak) {
            Navigator.of(ctx).pop();
            _controller?.animateCamera(
              center: ml.Geographic(lat: peak.lat, lon: peak.lon),
              nativeDuration: const Duration(milliseconds: 500),
            );
          },
        ),
      );
    }
  ```
- `util/navigation/peak_finder_engine.dart:176-180` (observer height = max(GPS, DEM)):
  ```dart
      final demEle = dem.sampleElevation(lat, lon);
      final groundEle = eleM != null && eleM.isFinite
          ? (demEle != null ? math.max(eleM, demEle) : eleM)
          : (demEle ?? 0.0);
  ```
- `util/navigation/peak_finder_engine.dart:274-276` (unverified only when no DEM at all):
  ```dart
            visibility: anyDem || distM <= 125.0
                ? PeakVisibility.visible
                : PeakVisibility.unverified,
  ```
- `util/navigation/peak_finder_engine.dart:299`: `double fovDeg = 90.0,`
- `components/navigation/peak_finder_sheet.dart:74` `'Ce vârf văd în față?'`, `:112` `'Ești pe ${…name} (${…ele} m)'`, `:158` `' · DEM parțial'`, `:162` `'Pe hartă'`, `:194` `static const double _fov = 90.0;`, `:165-168` (pops, then calls `onSelectPeak`):
  ```dart
                              onTap: () {
                                Navigator.of(context).pop();
                                widget.onSelectPeak(vp.peak);
                              },
  ```

**Terrain plan.** Near ring: the **existing** `prefetchRadius(lat, lon, radiusMeters: 8000, maxTiles: 12)` at zoom 12 (tile ≈ 6.9 km wide at 45.5° N, 30 m pixels at 512 px). Far ring: new zoom-11 tiles out to 25 km, at most 18 (tile ≈ 13.7 km), decoded off the UI isolate and **down-sampled 2× keeping the maximum of each 2×2 block** (256 px, ≈ 54 m pixels): a max keeps ridge crests — the only thing that matters for occlusion at 8–35 km — and quarters the memory (128 KB per tile). Total ≤ 30 tiles (main plan). Zoom-11 tiles live in their own LRU (24) so they never evict the zoom-12 tiles navigation uses; slabs go to the same disk cache directory as `11_x_y_h.dem16` (`_h` = half resolution, so a future full-resolution zoom-11 slab cannot collide). Sampling prefers zoom 12 and falls back to zoom 11.

### Steps

- [ ] **Step 1 — failing coarse-DEM test.** Create `app/test/util/navigation/dem_tile_grid_coarse_test.dart`:

```dart
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:wanderer/util/navigation/dem_tile_grid.dart';

class _PngAdapter implements HttpClientAdapter {
  _PngAdapter(this.bytes);
  final Uint8List bytes;
  final List<String> urls = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    urls.add(options.uri.toString());
    return ResponseBody.fromBytes(
      bytes,
      200,
      headers: {
        Headers.contentTypeHeader: ['image/png'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 4×4 Terrarium tile at 1500 m: 133 * 256 + 220 - 32768 = 1500.
Uint8List _terrariumPng({int r = 133, int g = 220}) {
  final image = img.Image(width: 4, height: 4, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(r, g, 0, 255));
  return img.encodePng(image);
}

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('dem_coarse'));
  tearDown(() async => tmp.delete(recursive: true));

  test('zoom-11 ring loads into its own cache and samples', () async {
    final adapter = _PngAdapter(_terrariumPng());
    final dio = Dio()..httpClientAdapter = adapter;
    final grid = DemTileGrid(
      dio: dio,
      tileUrlTemplate: 'https://dem.test/{z}/{x}/{y}.png',
      cacheRootProvider: () async => tmp,
    );
    await grid.prefetchCoarseRadius(45.40, 25.50, radiusMeters: 1000, maxTiles: 4);

    expect(adapter.urls, isNotEmpty);
    expect(adapter.urls.every((u) => u.contains('/11/')), isTrue);
    expect(grid.sampleElevation(45.40, 25.50), isNull, reason: 'zoom 12 untouched');
    expect(grid.sampleElevationCoarse(45.40, 25.50), closeTo(1500, 0.2));
    expect(grid.sampleElevationAnyZoom(45.40, 25.50), closeTo(1500, 0.2));

    final t = DemTileGrid.latLonToTileAtZoom(45.40, 25.50, DemTileGrid.coarseZoom);
    expect(
      File('${tmp.path}/wanderer_dem_v2/11_${t.x}_${t.y}_h.dem16').existsSync(),
      isTrue,
    );

    final snap = grid.terrainSnapshotAround(45.40, 25.50);
    expect(snap.tileCount, greaterThan(0));
    expect(snap.sample(45.40, 25.50), closeTo(1500, 0.2));

    grid.clearCoarseTiles();
    expect(grid.sampleElevationCoarse(45.40, 25.50), isNull);
  });

  test('latLonToTileAtZoom(…, 12) equals latLonToTile', () {
    final a = DemTileGrid.latLonToTile(45.4457, 25.4563);
    final b = DemTileGrid.latLonToTileAtZoom(45.4457, 25.4563, 12);
    expect((b.x, b.y), (a.x, a.y));
    expect(b.u, closeTo(a.u, 1e-12));
    expect(b.v, closeTo(a.v, 1e-12));
  });

  test('custom sampler wins everywhere', () {
    final grid = DemTileGrid(customSampler: (_, _) => 777.0);
    expect(grid.sampleElevationCoarse(1, 1), 777.0);
    expect(grid.sampleElevationAnyZoom(1, 1), 777.0);
    expect(grid.terrainSnapshotAround(1, 1).sample(1, 1), 777.0);
  });
}
```

- [ ] **Step 2 — run, expect failure.** `cd app && flutter test test/util/navigation/dem_tile_grid_coarse_test.dart` → compile errors (`prefetchCoarseRadius`, `sampleElevationCoarse`, `sampleElevationAnyZoom`, `latLonToTileAtZoom`, `coarseZoom`, `terrainSnapshotAround`, `clearCoarseTiles` undefined).

- [ ] **Step 3 — implement the DEM additions (additive only).** In `app/lib/util/navigation/dem_tile_grid.dart`:

  Import — after `import 'dart:io';` (`:1`):
```dart
import 'dart:isolate';
```
  Inside `class DemTileGrid`, directly before `Future<void> closeArchives() async {` (the last method), insert:
```dart
  // ---------------------------------------------------------------------------
  // Wave F A10 — separate zoom-11 cache for the peak finder's far ring.
  // Additive: nothing above this line changes.
  // ---------------------------------------------------------------------------

  static const int coarseZoom = 11;

  /// ≤ 24 × 128 KB (256 × 256 u16 after the 2× max down-sample) ≈ 3 MB.
  static const int maxCoarseTiles = 24;

  final Map<(int, int), _DecodedDemTile> _coarseTiles = {};
  final Set<(int, int)> _coarseFailed = {};
  final Map<(int, int), Future<void>> _coarseInFlight = {};

  /// [latLonToTile] for any zoom.
  static ({int x, int y, double u, double v}) latLonToTileAtZoom(
    double lat,
    double lon,
    int z,
  ) {
    final grid = 1 << z;
    final clampedLat = lat.clamp(-85.05112878, 85.05112878);
    final latRad = clampedLat * math.pi / 180.0;
    final normLon = ((lon + 180.0) / 360.0).clamp(0.0, 0.9999999);
    final fx = normLon * grid;
    final mercY =
        (1.0 - math.log(math.tan(latRad) + 1.0 / math.cos(latRad)) / math.pi) /
        2.0;
    final fy = mercY.clamp(0.0, 0.9999999) * grid;
    final tx = fx.floor().clamp(0, grid - 1);
    final ty = fy.floor().clamp(0, grid - 1);
    return (
      x: tx,
      y: ty,
      u: (fx - tx).clamp(0.0, 1.0),
      v: (fy - ty).clamp(0.0, 1.0),
    );
  }

  /// Loads zoom-11 tiles within [radiusMeters], nearest first, at most
  /// [maxTiles] (capped by [maxCoarseTiles]). Same sources as zoom 12: disk
  /// slab, offline `.pmtiles`, then [tileUrlTemplate].
  Future<void> prefetchCoarseRadius(
    double lat,
    double lon, {
    double radiusMeters = 25000.0,
    int maxTiles = 18,
  }) async {
    if (_customSampler != null || !lat.isFinite || !lon.isFinite) return;
    const grid = 1 << coarseZoom;
    final safeR = radiusMeters.clamp(500.0, 40000.0);
    final dLat = safeR / 111320.0;
    final dLon =
        safeR / (111320.0 * math.max(0.1, math.cos(lat * math.pi / 180.0)));
    final center = latLonToTileAtZoom(lat, lon, coarseZoom);
    final nw = latLonToTileAtZoom(lat + dLat, lon - dLon, coarseZoom);
    final se = latLonToTileAtZoom(lat - dLat, lon + dLon, coarseZoom);
    final candidates = <(int, int)>[];
    for (var y = nw.y; y <= se.y; y++) {
      for (var x = nw.x; x <= se.x; x++) {
        if (x >= 0 && x < grid && y >= 0 && y < grid) candidates.add((x, y));
      }
    }
    candidates.sort((a, b) {
      final da =
          (a.$1 - center.x) * (a.$1 - center.x) +
          (a.$2 - center.y) * (a.$2 - center.y);
      final db =
          (b.$1 - center.x) * (b.$1 - center.x) +
          (b.$2 - center.y) * (b.$2 - center.y);
      return da.compareTo(db);
    });
    final capped = candidates
        .take(math.min(maxTiles, maxCoarseTiles))
        .toList(growable: false);
    await Future.wait(capped.map((t) => _ensureCoarseLoaded(t.$1, t.$2)));
  }

  double? sampleElevationCoarse(double lat, double lon) {
    final custom = _customSampler;
    if (custom != null) return custom(lat, lon);
    if (!lat.isFinite || !lon.isFinite) return null;
    final t = latLonToTileAtZoom(lat, lon, coarseZoom);
    return _coarseTiles[(t.x, t.y)]?.sampleBilinear(t.u, t.v);
  }

  /// Zoom 12 when loaded, else zoom 11, else null.
  double? sampleElevationAnyZoom(double lat, double lon) {
    final custom = _customSampler;
    if (custom != null) return custom(lat, lon);
    return sampleElevation(lat, lon) ?? sampleElevationCoarse(lat, lon);
  }

  /// Immutable copy (tile references) of the loaded zoom-12 and zoom-11 tiles
  /// within [radiusMeters], safe to send to another isolate.
  DemTerrainSnapshot terrainSnapshotAround(
    double lat,
    double lon, {
    double radiusMeters = 35000.0,
  }) {
    final custom = _customSampler;
    if (custom != null) {
      return DemTerrainSnapshot._(
        const <(int, int), _DecodedDemTile>{},
        const <(int, int), _DecodedDemTile>{},
        custom,
      );
    }
    final dLat = radiusMeters / 111320.0;
    final dLon =
        radiusMeters /
        (111320.0 * math.max(0.1, math.cos(lat * math.pi / 180.0)));
    Map<(int, int), _DecodedDemTile> pick(
      Map<(int, int), _DecodedDemTile> source,
      int z,
    ) {
      final nw = latLonToTileAtZoom(lat + dLat, lon - dLon, z);
      final se = latLonToTileAtZoom(lat - dLat, lon + dLon, z);
      return <(int, int), _DecodedDemTile>{
        for (final e in source.entries)
          if (e.key.$1 >= nw.x &&
              e.key.$1 <= se.x &&
              e.key.$2 >= nw.y &&
              e.key.$2 <= se.y)
            e.key: e.value,
      };
    }

    return DemTerrainSnapshot._(
      pick(_tiles, zoom),
      pick(_coarseTiles, coarseZoom),
      null,
    );
  }

  /// Frees the zoom-11 cache (≈ 3 MB) and forgets failed loads, e.g. when
  /// the peak finder closes. Disk slabs stay.
  void clearCoarseTiles() {
    _coarseTiles.clear();
    _coarseFailed.clear();
  }

  Future<void> _ensureCoarseLoaded(int x, int y) {
    final key = (x, y);
    if (_coarseTiles.containsKey(key) || _coarseFailed.contains(key)) {
      return Future.value();
    }
    final existing = _coarseInFlight[key];
    if (existing != null) return existing;
    final future = _loadCoarseTile(x, y).whenComplete(() {
      _coarseInFlight.remove(key);
    });
    _coarseInFlight[key] = future;
    return future;
  }

  Future<void> _loadCoarseTile(int x, int y) async {
    final key = (x, y);
    try {
      final cacheDir = await _cacheDir();
      final slabFile = cacheDir == null
          ? null
          : File(p.join(cacheDir.path, '${coarseZoom}_${x}_${y}_h.dem16'));
      if (slabFile != null && await slabFile.exists()) {
        try {
          final decoded = _DecodedDemTile.fromBinarySlabBytes(
            await slabFile.readAsBytes(),
          );
          if (decoded != null) {
            _storeCoarseTile(key, decoded);
            return;
          }
        } catch (_) {}
      }
      var bytes = await _readFromOfflinePmTilesAt(coarseZoom, x, y);
      if (bytes == null || bytes.isEmpty) {
        final url = tileUrlTemplate
            .replaceAll('{z}', coarseZoom.toString())
            .replaceAll('{x}', x.toString())
            .replaceAll('{y}', y.toString());
        final response = await _dio.get<List<int>>(
          url,
          options: Options(responseType: ResponseType.bytes),
        );
        final raw = response.data;
        if (raw == null || raw.isEmpty) {
          _coarseFailed.add(key);
          return;
        }
        bytes = raw is Uint8List ? raw : Uint8List.fromList(raw);
      }
      final input = bytes;
      // Decoding a 512 px WebP/PNG takes 40–120 ms: keep it off the UI isolate.
      final decoded = await Isolate.run(() => _decodeCoarse(input));
      if (decoded == null) {
        _coarseFailed.add(key);
        return;
      }
      _storeCoarseTile(key, decoded);
      await _persistSlabBestEffort(slabFile, decoded);
    } catch (_) {
      _coarseFailed.add(key);
    }
  }

  void _storeCoarseTile((int, int) key, _DecodedDemTile tile) {
    _coarseTiles.remove(key);
    _coarseTiles[key] = tile;
    while (_coarseTiles.length > maxCoarseTiles) {
      _coarseTiles.remove(_coarseTiles.keys.first);
    }
  }

  Future<Uint8List?> _readFromOfflinePmTilesAt(int z, int x, int y) async {
    if (_demArchivePaths.isEmpty) return null;
    final tileId = ZXY(z, x, y).toTileId();
    for (final path in _demArchivePaths) {
      try {
        var archive = _openArchives[path];
        if (archive == null) {
          final f = File(path);
          if (!f.existsSync()) continue;
          archive = await PmTilesArchive.fromFile(f);
          _openArchives[path] = archive;
        }
        final tile = await archive.tile(tileId);
        final raw = tile.bytes();
        if (raw.isNotEmpty) {
          return raw is Uint8List ? raw : Uint8List.fromList(raw);
        }
      } on TileNotFoundException {
        continue;
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  /// Full decode, then 2× down-sample keeping the highest of each 2×2 block
  /// (ridge crests survive; u16 encoding is monotonic in elevation).
  static _DecodedDemTile? _decodeCoarse(Uint8List bytes) {
    final full = _decodeImagePureDart(bytes);
    if (full == null) return null;
    final w = math.max(1, full.width ~/ 2);
    final h = math.max(1, full.height ~/ 2);
    final out = Uint16List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var best = -1;
        for (var dy = 0; dy < 2; dy++) {
          final sy = math.min(2 * y + dy, full.height - 1);
          for (var dx = 0; dx < 2; dx++) {
            final sx = math.min(2 * x + dx, full.width - 1);
            final v = full.quantizedU16[sy * full.width + sx];
            if (v != _DecodedDemTile.voidSentinel && v > best) best = v;
          }
        }
        out[y * w + x] = best < 0 ? _DecodedDemTile.voidSentinel : best;
      }
    }
    return _DecodedDemTile(width: w, height: h, quantizedU16: out);
  }
```
  At the very end of the file (after `DemTileGrid`'s closing brace) add:
```dart
/// Sendable terrain for an isolate (Wave F A10): zoom-12 tiles first, then
/// zoom-11, or the grid's test sampler.
class DemTerrainSnapshot {
  const DemTerrainSnapshot._(this._fine, this._coarse, this._custom);

  final Map<(int, int), _DecodedDemTile> _fine;
  final Map<(int, int), _DecodedDemTile> _coarse;
  final double? Function(double lat, double lon)? _custom;

  int get tileCount => _fine.length + _coarse.length;

  double? sample(double lat, double lon) {
    final custom = _custom;
    if (custom != null) return custom(lat, lon);
    if (!lat.isFinite || !lon.isFinite) return null;
    final f = DemTileGrid.latLonToTile(lat, lon);
    final fine = _fine[(f.x, f.y)]?.sampleBilinear(f.u, f.v);
    if (fine != null) return fine;
    final c = DemTileGrid.latLonToTileAtZoom(lat, lon, DemTileGrid.coarseZoom);
    return _coarse[(c.x, c.y)]?.sampleBilinear(c.u, c.v);
  }
}
```
  `_DecodedDemTile` is immutable (`Uint16List` + two ints), so sharing references in the snapshot is safe on the UI isolate, and `Isolate.run` copies them for the worker (≤ 12 × 512 KB + 18 × 128 KB ≈ 8.4 MB, ~10 ms).

- [ ] **Step 4 — run, expect pass.** `cd app && flutter test test/util/navigation/dem_tile_grid_coarse_test.dart` → `All tests passed!`. Also run the existing DEM tests: `cd app && flutter test test/util/navigation/` → `All tests passed!`.

- [ ] **Step 5 — failing engine tests.** Append to `app/test/util/navigation/peak_finder_engine_test.dart`: add `import 'package:wanderer/util/map/heading_math.dart';` to the imports, and inside `main()` after the existing group:

```dart
  group('Wave F A10', () {
    // (_ridgeSampler is declared top-level, after main(): see below.)
    // Observer at 45.40 N 25.50 E on flat ground at 1000 m. 1° lat = 111 195 m.
    const obsLat = 45.40;
    const obsLon = 25.50;
    // Ridge band 12 km north (45.5079 ± 300 m) at 2000 m.
    bool inRidge(double lat) => lat >= 45.50522 && lat <= 45.51061;
    const hidden = PeakEntryModel(
      id: 10,
      name: 'Vf. Spate',
      lat: 45.57986, // 20 km north
      lon: obsLon,
      ele: 2400,
      prominenceM: 600,
      kind: 'peak',
    );
    const east = PeakEntryModel(
      id: 11,
      name: 'Vf. Est',
      lat: obsLat,
      lon: 25.6280, // ≈ 10 km east
      ele: 1800,
      prominenceM: 400,
      kind: 'peak',
    );
    const north = PeakEntryModel(
      id: 12,
      name: 'Vf. Nord',
      lat: 45.49000, // ≈ 10 km north, in front of the ridge
      lon: obsLon,
      ele: 1800,
      prominenceM: 400,
      kind: 'peak',
    );

    HorizonPanorama run(double? Function(double, double) sample) =>
        computeHorizonPanorama(
          sample: sample,
          peaks: const [hidden, east, north],
          lat: obsLat,
          lon: obsLon,
        );

    test('2000 m ridge at 12 km hides a 2400 m peak at 20 km', () {
      final pano = run((lat, _) => inRidge(lat) ? 2000.0 : 1000.0);
      final names = pano.visiblePeaks.map((p) => p.peak.name).toList();
      expect(names, isNot(contains('Vf. Spate')));
      expect(names, containsAll(['Vf. Est', 'Vf. Nord']));
      expect(pano.observerEleM, 1000.0, reason: 'DEM height, no GPS');
    });

    test('missing terrain on the line of sight -> unverified, not visible', () {
      final pano = run(
        (lat, _) => lat >= 45.45 && lat <= 45.55 ? null : 1000.0,
      );
      final spate = pano.visiblePeaks.singleWhere(
        (p) => p.peak.name == 'Vf. Spate',
      );
      expect(spate.visibility, PeakVisibility.unverified);
      final est = pano.visiblePeaks.singleWhere((p) => p.peak.name == 'Vf. Est');
      expect(est.visibility, PeakVisibility.visible);
    });

    test('observer height comes from the caller (barometer), not max(GPS, DEM)',
        () {
      final pano = computeHorizonPanorama(
        sample: (_, _) => 1000.0,
        peaks: const [east],
        lat: obsLat,
        lon: obsLon,
        observerGroundEleM: 950.0,
      );
      expect(pano.observerEleM, 950.0);
    });

    test('upright phone facing east puts the east peak in the middle', () {
      final pano = run((_, _) => 1000.0);
      final heading = headingFromRotationMatrix(
        const [0, 0, -1, -1, 0, 0, 0, 1, 0],
      )!;
      expect(heading.upright, isTrue);
      final finder = OfflinePeakFinder.fromPeaks(const [hidden, east, north]);
      final view = finder.selectViewportPeaks(pano, heading.deg);
      expect(view.map((p) => p.peak.name), ['Vf. Est']);
      expect(shortestAngleDelta(heading.deg, view.single.bearingDeg).abs(),
          lessThan(1.0));
      expect(kPeakFinderFovDeg, 60.0);
    });

    test('background computation matches the synchronous one', () async {
      // Top-level sampler: the closure sent to the isolate must be sendable.
      final dem = DemTileGrid(customSampler: _ridgeSampler);
      final finder = OfflinePeakFinder.fromPeaks(const [hidden, east, north]);
      final sync = finder.computePanorama(dem, obsLat, obsLon, null);
      final bg = await finder.computePanoramaInBackground(
        dem.terrainSnapshotAround(obsLat, obsLon),
        obsLat,
        obsLon,
        null,
      );
      expect(
        bg.visiblePeaks.map((p) => p.peak.id).toList(),
        sync.visiblePeaks.map((p) => p.peak.id).toList(),
      );
      expect(bg.farDeg, sync.farDeg);
    });
  });
```
  And at the end of the file, after `main()`'s closing brace:
```dart
double? _ridgeSampler(double lat, double _) =>
    lat >= 45.50522 && lat <= 45.51061 ? 2000.0 : 1000.0;
```
  Check of the first vector: eye = 1001.7 m; ridge angle at 12 km = atan((2000 − 9.8 curvature − 1001.7)/12 000) = 4.71°; peak angle at 20 km = atan((2400 − 27.3 − 1001.7)/20 000) = 3.92°, grace 0.02° → hidden. The east peak at 10 km: +4.3°, flat 1000 m terrain at −0.0x° → visible.

- [ ] **Step 6 — run, expect failure.** `cd app && flutter test test/util/navigation/peak_finder_engine_test.dart` → compile errors (`computeHorizonPanorama`, `computePanoramaInBackground`, `kPeakFinderFovDeg` undefined). After implementing only the function move, the „unverified” test fails with `Expected: PeakVisibility.unverified Actual: PeakVisibility.visible` (today `anyDem` is true because some samples exist).

- [ ] **Step 7 — implement the engine.** In `app/lib/util/navigation/peak_finder_engine.dart`:

  Imports — add after `import 'dart:convert';`:
```dart
import 'dart:isolate';
```
  Constants — after `const double _eyeHeightM = 1.7;`:
```dart
/// What a phone camera / the eye sees in front without turning the head.
const double kPeakFinderFovDeg = 60.0;

/// Zoom-12 ring: ≈ 30 m pixels where occlusion detail matters.
const double kPeakFinderFineRadiusM = 8000.0;
const int kPeakFinderFineMaxTiles = 12;

/// Zoom-11 ring out to 25 km: ridges hiding farther peaks.
const double kPeakFinderCoarseRadiusM = 25000.0;
const int kPeakFinderCoarseMaxTiles = 18;

/// Recompute the panorama after moving this far with the sheet open.
const double kPeakFinderRecomputeMoveM = 150.0;

typedef ElevationSampler = double? Function(double lat, double lon);

/// Pure horizon + visible-peak computation (Wave F A10). [observerGroundEleM]
/// is the barometer altitude when known; otherwise the DEM under the
/// observer, otherwise 0. GPS altitude must never be passed. A peak is
/// [PeakVisibility.unverified] when any terrain sample on its line of sight
/// is missing (tile not loaded) — the hidden ridge may be in that gap.
HorizonPanorama computeHorizonPanorama({
  required ElevationSampler sample,
  required List<PeakEntryModel> peaks,
  required double lat,
  required double lon,
  double? observerGroundEleM,
  String localeCode = 'ro',
  double maxRadiusM = 35000.0,
}) {
  final groundEle = observerGroundEleM != null && observerGroundEleM.isFinite
      ? observerGroundEleM
      : (sample(lat, lon) ?? 0.0);
  final observerH = groundEle + _eyeHeightM;

  const bins = 720;
  final nearDeg = Float32List(bins);
  final midDeg = Float32List(bins);
  final farDeg = Float32List(bins);

  const metersPerDegLat = _degToRad * kEarthRadiusM;
  final metersPerDegLon =
      metersPerDegLat * math.max(0.05, math.cos(lat * _degToRad));

  for (var b = 0; b < bins; b++) {
    final azRad = b * 0.5 * _degToRad;
    final dirE = math.sin(azRad);
    final dirN = math.cos(azRad);
    var maxNear = -15.0;
    var maxMid = -15.0;
    var maxFar = -15.0;
    var d = 60.0;
    while (d <= maxRadiusM) {
      final z = sample(
        lat + (dirN * d) / metersPerDegLat,
        lon + (dirE * d) / metersPerDegLon,
      );
      if (z != null) {
        final effZ = z - kCurvatureRefractionCoeff * d * d;
        final ang = math.atan2(effZ - observerH, d) * _radToDeg;
        if (d <= 4000.0 && ang > maxNear) maxNear = ang;
        if (d <= 12000.0 && ang > maxMid) maxMid = ang;
        if (ang > maxFar) maxFar = ang;
      }
      d += d < 2000.0 ? 50.0 : (d < 10000.0 ? 120.0 : 250.0);
    }
    nearDeg[b] = maxNear;
    midDeg[b] = math.max(maxNear, maxMid);
    farDeg[b] = math.max(midDeg[b], maxFar);
  }

  final origin = SphericalGreatCircle(Geographic(lat: lat, lon: lon));
  PeakEntryModel? standingOnPeak;
  final visible = <VisiblePeakResult>[];

  for (final p in peaks) {
    final distM = origin.distanceTo(Geographic(lat: p.lat, lon: p.lon));
    if (!distM.isFinite || distM > maxRadiusM) continue;
    if (distM < 35.0) {
      if (standingOnPeak == null || p.ele > standingOnPeak.ele) {
        standingOnPeak = p;
      }
      continue;
    }

    final brg = bearingDegrees(lat, lon, p.lat, p.lon);
    final azRad = brg * _degToRad;
    final dirE = math.sin(azRad);
    final dirN = math.cos(azRad);
    final effPeakZ = p.ele - kCurvatureRefractionCoeff * distM * distM;
    final peakAngleDeg = math.atan2(effPeakZ - observerH, distM) * _radToDeg;
    final graceDeg = math.atan2(8.0, distM) * _radToDeg;

    var occluded = false;
    var anyDem = false;
    var anyGap = false;
    var s = 40.0;
    final stopDist = math.max(
      0.0,
      distM - math.min(350.0, math.max(120.0, distM * 0.085)),
    );
    while (s < stopDist) {
      final z = sample(
        lat + (dirN * s) / metersPerDegLat,
        lon + (dirE * s) / metersPerDegLon,
      );
      if (z == null) {
        anyGap = true;
      } else {
        anyDem = true;
        final effZ = z - kCurvatureRefractionCoeff * s * s;
        final terrainAng = math.atan2(effZ - observerH, s) * _radToDeg;
        if (terrainAng > peakAngleDeg + graceDeg) {
          occluded = true;
          break;
        }
      }
      s += s < 1500.0 ? 35.0 : (s < 8000.0 ? 80.0 : 180.0);
    }
    if (occluded) continue;

    final score = p.prominenceM * 2.0 + p.ele * 0.35 - (distM / 1000.0) * 8.0;
    visible.add(
      VisiblePeakResult(
        peak: p,
        distanceM: distM,
        bearingDeg: brg,
        cardinal: cardinalDirection(brg, localeCode: localeCode),
        elevationAngleDeg: peakAngleDeg,
        visibility: !anyGap && (anyDem || distM <= 125.0)
            ? PeakVisibility.visible
            : PeakVisibility.unverified,
        score: score,
        tier: 0,
      ),
    );
  }

  visible.sort((a, b) => b.score.compareTo(a.score));
  return HorizonPanorama(
    observerLat: lat,
    observerLon: lon,
    observerEleM: groundEle,
    standingOnPeak: standingOnPeak,
    nearDeg: nearDeg,
    midDeg: midDeg,
    farDeg: farDeg,
    visiblePeaks: visible,
  );
}

/// [computeHorizonPanorama] on a worker isolate. Top-level on purpose: the
/// closure must capture only sendable values (no `this`).
Future<HorizonPanorama> computeHorizonPanoramaInBackground({
  required DemTerrainSnapshot terrain,
  required List<PeakEntryModel> peaks,
  required double lat,
  required double lon,
  double? observerGroundEleM,
  String localeCode = 'ro',
  double maxRadiusM = 35000.0,
}) {
  return Isolate.run(
    () => computeHorizonPanorama(
      sample: terrain.sample,
      peaks: peaks,
      lat: lat,
      lon: lon,
      observerGroundEleM: observerGroundEleM,
      localeCode: localeCode,
      maxRadiusM: maxRadiusM,
    ),
  );
}
```
  `computePanorama` (`:169-294`) — replace the whole body (signature unchanged) with:
```dart
  HorizonPanorama computePanorama(
    DemTileGrid dem,
    double lat,
    double lon,
    double? eleM, {
    String localeCode = 'ro',
    double maxRadiusM = 35000.0,
  }) {
    return computeHorizonPanorama(
      sample: dem.sampleElevationAnyZoom,
      peaks: queryWithinRadius(lat, lon, maxRadiusM: maxRadiusM),
      lat: lat,
      lon: lon,
      observerGroundEleM: eleM,
      localeCode: localeCode,
      maxRadiusM: maxRadiusM,
    );
  }

  /// Same as [computePanorama], off the UI isolate, on a terrain snapshot.
  Future<HorizonPanorama> computePanoramaInBackground(
    DemTerrainSnapshot terrain,
    double lat,
    double lon,
    double? observerGroundEleM, {
    String localeCode = 'ro',
    double maxRadiusM = 35000.0,
  }) {
    return computeHorizonPanoramaInBackground(
      terrain: terrain,
      peaks: queryWithinRadius(lat, lon, maxRadiusM: maxRadiusM),
      lat: lat,
      lon: lon,
      observerGroundEleM: observerGroundEleM,
      localeCode: localeCode,
      maxRadiusM: maxRadiusM,
    );
  }
```
  Note the semantic change of the 4th parameter: it is now *the* observer ground height (barometer), not „max(GPS, DEM)”; `null` → DEM. The only caller is `_openPeakFinderSheet` (A10 step 11), which now passes `baroAltitudeM`. The existing test passes `1500.0` over a 1500 m DEM → identical result.

  `selectViewportPeaks` (`:299`): `double fovDeg = 90.0,` → `double fovDeg = kPeakFinderFovDeg,`.

- [ ] **Step 8 — run, expect pass.** `cd app && flutter test test/util/navigation/peak_finder_engine_test.dart` → `All tests passed!`.

- [ ] **Step 9 — failing sheet test.** Create `app/test/components/navigation/peak_finder_sheet_test.dart`:

```dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/components/navigation/peak_finder_sheet.dart';
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/provider/compass_heading_stream_provider.dart';
import 'package:wanderer/util/navigation/peak_finder_engine.dart';

const _north = PeakEntryModel(
  id: 1,
  name: 'Vf. Nord',
  lat: 45.49,
  lon: 25.50,
  ele: 1800,
  prominenceM: 400,
  kind: 'peak',
);
const _east = PeakEntryModel(
  id: 2,
  name: 'Vf. Est',
  lat: 45.40,
  lon: 25.628,
  ele: 1800,
  prominenceM: 400,
  kind: 'peak',
);
const _later = PeakEntryModel(
  id: 3,
  name: 'Vf. Nou',
  lat: 45.47,
  lon: 25.51,
  ele: 1900,
  prominenceM: 300,
  kind: 'peak',
);

HorizonPanorama _pano(List<PeakEntryModel> peaks) => computeHorizonPanorama(
  sample: (_, _) => 1000.0,
  peaks: peaks,
  lat: 45.40,
  lon: 25.50,
);

void main() {
  late StreamController<CompassHeadingReading?> compass;
  late ValueNotifier<HorizonPanorama> panorama;
  late List<PeakEntryModel> selected;

  setUp(() {
    compass = StreamController<CompassHeadingReading?>.broadcast(sync: true);
    panorama = ValueNotifier(_pano(const [_north, _east]));
    selected = <PeakEntryModel>[];
  });
  tearDown(() => compass.close());

  final navigatorKey = GlobalKey<NavigatorState>();

  Future<void> pumpSheet(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [liveCompassProvider.overrideWithValue(compass.stream)],
        child: MaterialApp(
          locale: const Locale('ro'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorKey: navigatorKey,
          home: const Scaffold(body: Text('base')),
        ),
      ),
    );
    // The sheet pops itself on tap, so it must not be the only route.
    unawaited(
      navigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: PeakFinderSheet(
              panorama: panorama,
              finder: OfflinePeakFinder.fromPeaks(const [_north, _east, _later]),
              onSelectPeak: selected.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('localized title; turns with the compass; 60° view', (
    tester,
  ) async {
    await pumpSheet(tester);
    compass.add(const CompassHeadingReading(heading: 0, accuracy: 10));
    await tester.pump();
    expect(find.text('Ce vârf văd în față?'), findsOneWidget);
    expect(find.text('Vf. Nord'), findsOneWidget);
    expect(find.text('Vf. Est'), findsNothing, reason: '90° is outside ±30°');
    expect(find.text('Pe hartă'), findsWidgets);
    expect(find.byKey(const ValueKey('peak-finder-calibrate-hint')), findsNothing);

    compass.add(const CompassHeadingReading(heading: 90, accuracy: 10));
    await tester.pump();
    expect(find.text('Vf. Est'), findsOneWidget);
    expect(find.text('Vf. Nord'), findsNothing);
  });

  testWidgets('bad accuracy shows the hint and freezes the list', (
    tester,
  ) async {
    await pumpSheet(tester);
    compass.add(const CompassHeadingReading(heading: 0, accuracy: 10));
    await tester.pump();
    compass.add(const CompassHeadingReading(heading: 90, accuracy: 40));
    await tester.pump();
    expect(find.byKey(const ValueKey('peak-finder-calibrate-hint')), findsOneWidget);
    expect(
      find.text('Calibrează busola: mișcă telefonul în formă de 8'),
      findsOneWidget,
    );
    expect(find.text('Vf. Nord'), findsOneWidget, reason: 'list frozen');
    expect(find.text('Vf. Est'), findsNothing);

    compass.add(const CompassHeadingReading(heading: 90, accuracy: null));
    await tester.pump();
    expect(find.byKey(const ValueKey('peak-finder-calibrate-hint')), findsOneWidget);

    compass.add(const CompassHeadingReading(heading: 90, accuracy: 12));
    await tester.pump();
    expect(find.byKey(const ValueKey('peak-finder-calibrate-hint')), findsNothing);
    expect(find.text('Vf. Est'), findsOneWidget);
  });

  testWidgets('a recomputed panorama replaces the list', (tester) async {
    await pumpSheet(tester);
    compass.add(const CompassHeadingReading(heading: 0, accuracy: 10));
    await tester.pump();
    expect(find.text('Vf. Nou'), findsNothing);
    panorama.value = _pano(const [_north, _east, _later]);
    await tester.pump();
    expect(find.text('Vf. Nou'), findsOneWidget);
  });

  testWidgets('unverified peaks are labelled; tap selects once', (
    tester,
  ) async {
    panorama.value = computeHorizonPanorama(
      sample: (lat, _) => lat > 45.42 && lat < 45.46 ? null : 1000.0,
      peaks: const [_north],
      lat: 45.40,
      lon: 25.50,
    );
    await pumpSheet(tester);
    compass.add(const CompassHeadingReading(heading: 0, accuracy: 10));
    await tester.pump();
    expect(find.textContaining('neverificat'), findsOneWidget);
    await tester.tap(find.text('Vf. Nord'));
    await tester.pumpAndSettle();
    expect(selected, [_north]);
    expect(find.text('base'), findsOneWidget, reason: 'exactly one pop');
  });
}
```
  (The sheet is pushed on top of a base route so the tile's own `pop()` has somewhere to go; the last assertion checks that exactly one route was popped. The RO strings come from Step 0's arb rows.)

- [ ] **Step 10 — run, expect failure.** `cd app && flutter test test/components/navigation/peak_finder_sheet_test.dart` → compile error `The argument type 'ValueNotifier<HorizonPanorama>' can't be assigned to the parameter type 'HorizonPanorama'`.

- [ ] **Step 11 — rewrite the sheet.** Replace the whole of `app/lib/components/navigation/peak_finder_sheet.dart` with:

```dart
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/provider/compass_heading_stream_provider.dart';
import 'package:wanderer/theme/colors.dart';
import 'package:wanderer/util/format.dart';
import 'package:wanderer/util/map/heading_math.dart'
    show normalizeHeading, shortestAngleDelta;
import 'package:wanderer/util/navigation/eta_calculator.dart'
    show cardinalDirection;
import 'package:wanderer/util/navigation/peak_finder_engine.dart';

/// Compass accuracy (degrees) above which the peak list freezes and the
/// calibration hint shows: at 25° a label can sit on the neighbouring peak.
const double kPeakFinderBadAccuracyDeg = 25.0;

class PeakFinderSheet extends ConsumerStatefulWidget {
  const PeakFinderSheet({
    super.key,
    required this.panorama,
    required this.finder,
    required this.onSelectPeak,
  });

  /// Updated in place when the panorama is recomputed (terrain arrived, or
  /// the user moved > [kPeakFinderRecomputeMoveM]).
  final ValueListenable<HorizonPanorama> panorama;
  final OfflinePeakFinder finder;
  final ValueChanged<PeakEntryModel> onSelectPeak;

  @override
  ConsumerState<PeakFinderSheet> createState() => _PeakFinderSheetState();
}

class _PeakFinderSheetState extends ConsumerState<PeakFinderSheet> {
  /// Drag offset; a new State (offset 0) is built on every open.
  double _manualOffsetDeg = 0.0;

  /// Last heading with good accuracy; the view holds it while accuracy is bad.
  double? _lastGoodHeading;

  @override
  Widget build(BuildContext context) {
    final compassStream = ref.watch(liveCompassProvider);
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;

    return ValueListenableBuilder<HorizonPanorama>(
      valueListenable: widget.panorama,
      builder: (context, panorama, _) {
        return StreamBuilder<CompassHeadingReading?>(
          stream: compassStream,
          builder: (context, snap) {
            final reading = snap.data;
            final accuracy = reading?.accuracy;
            final badAccuracy =
                reading != null &&
                (accuracy == null || accuracy > kPeakFinderBadAccuracyDeg);
            if (reading != null && !badAccuracy) {
              _lastGoodHeading = reading.heading;
            }
            final heading = badAccuracy
                ? (_lastGoodHeading ?? reading!.heading)
                : (reading?.heading ?? 0.0);
            final centerDeg = normalizeHeading(heading + _manualOffsetDeg);
            final visible = widget.finder.selectViewportPeaks(
              panorama,
              centerDeg,
            );
            final onPeak = panorama.standingOnPeak;

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Material(
                  key: const ValueKey('peak-finder-sheet'),
                  color: theme.colorScheme.surface.withValues(alpha: 0.96),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(
                      color: theme.colorScheme.outline.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Row(
                                children: [
                                  const Icon(Icons.landscape_outlined, size: 18),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      l10n.peak_finder_title,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.primaryLight,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '${centerDeg.round()}° ${cardinalDirection(centerDeg)}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.close, size: 18),
                            ),
                          ],
                        ),
                        if (onPeak != null) ...[
                          const SizedBox(height: 4),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              l10n.peak_finder_on_peak(onPeak.name, onPeak.ele),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        if (badAccuracy) ...[
                          const SizedBox(height: 6),
                          Row(
                            key: const ValueKey('peak-finder-calibrate-hint'),
                            children: [
                              Icon(
                                Icons.explore_off_outlined,
                                size: 16,
                                color: theme.colorScheme.error,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  l10n.compass_calibrate_hint,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.error,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        GestureDetector(
                          onHorizontalDragUpdate: (d) => setState(
                            () => _manualOffsetDeg -= d.delta.dx * 0.3,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox(
                              height: 155,
                              width: double.infinity,
                              child: CustomPaint(
                                painter: _HorizonPainter(
                                  panorama: panorama,
                                  centerDeg: centerDeg,
                                  peaks: visible,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 165),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: visible.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (ctx, i) {
                              final vp = visible[i];
                              final unverified =
                                  vp.visibility == PeakVisibility.unverified
                                  ? ' · ${l10n.peak_unverified}'
                                  : '';
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  vp.peak.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                subtitle: Text(
                                  '${vp.peak.ele} m · ${formatDistance(vp.distanceM)} · ${vp.bearingDeg.round()}° ${vp.cardinal}$unverified',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                trailing: Text(
                                  l10n.peak_finder_show_on_map,
                                  style: const TextStyle(fontSize: 11),
                                ),
                                onTap: () {
                                  Navigator.of(context).pop();
                                  widget.onSelectPeak(vp.peak);
                                },
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _HorizonPainter extends CustomPainter {
  _HorizonPainter({
    required this.panorama,
    required this.centerDeg,
    required this.peaks,
  });

  final HorizonPanorama panorama;
  final double centerDeg;
  final List<VisiblePeakResult> peaks;
  static const double _fov = kPeakFinderFovDeg;

  void _paintBand(Canvas canvas, Size size, Float32List arr, Color color) {
    final path = Path()..moveTo(0, size.height);
    for (var x = 0.0; x <= size.width; x += 2.0) {
      final az = normalizeHeading(
        centerDeg - _fov / 2.0 + (x / size.width) * _fov,
      );
      final bin = (az * 2.0).round().clamp(0, 719);
      final y = size.height - ((arr[bin] + 8.0) / 34.0) * (size.height - 24.0);
      path.lineTo(x, y);
    }
    path
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  void paint(Canvas canvas, Size size) {
    _paintBand(canvas, size, panorama.farDeg, const Color(0x4064748B));
    _paintBand(canvas, size, panorama.midDeg, const Color(0x61475569));
    _paintBand(canvas, size, panorama.nearDeg, const Color(0x9E242734));

    final stemPaint = Paint()
      ..color = const Color(0xBF94A3B8)
      ..strokeWidth = 1.2;
    for (final vp in peaks) {
      final rel = shortestAngleDelta(centerDeg, vp.bearingDeg);
      final px = ((rel + _fov / 2.0) / _fov) * size.width;
      final py =
          (size.height -
                  ((vp.elevationAngleDeg + 8.0) / 34.0) * (size.height - 24.0))
              .clamp(38.0, size.height - 12.0);
      canvas.drawLine(
        Offset(px, py),
        Offset(px, vp.tier == 1 ? 14.0 : 28.0),
        stemPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HorizonPainter old) =>
      (old.centerDeg - centerDeg).abs() > 0.25 ||
      !identical(old.panorama, panorama) ||
      old.peaks.length != peaks.length;
}
```
  Copy notes: user-facing text only through `AppLocalizations` (`peak_finder_title`, `peak_finder_on_peak`, `peak_finder_show_on_map`, `peak_unverified`, `compass_calibrate_hint`); the numeric/cardinal badge and „m” unit stay as today (not copy). The hint is a plain row, no animation, per the owner's „simple” preference.

- [ ] **Step 12 — run, expect pass.** `cd app && flutter test test/components/navigation/peak_finder_sheet_test.dart` → `All tests passed!`.

- [ ] **Step 13 — `_openPeakFinderSheet` (G1-owned method).** Replace the whole method (`navigation_screen.dart:2634-2672`, quoted in **Current code**) with:

```dart
  Future<void> _openPeakFinderSheet(BuildContext context) async {
    await _peakFinder.ensureLoaded();
    if (!mounted) return;
    // A7 filtered fix (the camera follow controller is fed the filtered
    // position), else the track start, else Bucegi.
    ml.Geographic observer() =>
        _currentGeoFix() ??
        _navTrackPoints.firstOrNull?.geographic ??
        const ml.Geographic(lat: 45.4457, lon: 25.4563);

    var center = observer();
    // Observer height: barometer (A8) when known, else the DEM — never GPS.
    final panorama = ValueNotifier<HorizonPanorama>(
      _peakFinder.computePanorama(
        _demGrid,
        center.lat,
        center.lon,
        _statsNotifier.baroAltitudeM,
        localeCode: _localeCode,
      ),
    );
    var closed = false;
    var computing = false;

    Future<void> recompute() async {
      if (closed || computing) return;
      computing = true;
      try {
        final at = observer();
        final next = await _peakFinder.computePanoramaInBackground(
          _demGrid.terrainSnapshotAround(at.lat, at.lon),
          at.lat,
          at.lon,
          _statsNotifier.baroAltitudeM,
          localeCode: _localeCode,
        );
        if (!closed && mounted) {
          center = at;
          panorama.value = next;
        }
      } catch (e) {
        debugPrint('NavigationScreen: peak finder recompute failed — $e');
      } finally {
        computing = false;
      }
    }

    if (ref.read(onlineStatusProvider)) {
      unawaited(
        Future.wait<void>([
              _demGrid.prefetchRadius(
                center.lat,
                center.lon,
                radiusMeters: kPeakFinderFineRadiusM,
                maxTiles: kPeakFinderFineMaxTiles,
              ),
              _demGrid.prefetchCoarseRadius(
                center.lat,
                center.lon,
                radiusMeters: kPeakFinderCoarseRadiusM,
                maxTiles: kPeakFinderCoarseMaxTiles,
              ),
            ])
            .timeout(const Duration(seconds: 20), onTimeout: () => const [])
            .then((_) => recompute(), onError: (Object _) => recompute()),
      );
    }

    void onFix() {
      final at = observer();
      if (ml.SphericalGreatCircle(center).distanceTo(at) >
          kPeakFinderRecomputeMoveM) {
        unawaited(recompute());
      }
    }

    _cameraFollow.rawFixNotifier.addListener(onFix);
    try {
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => PeakFinderSheet(
          panorama: panorama,
          finder: _peakFinder,
          // The sheet's list tile already pops itself (no second pop here:
          // it could close the route under the sheet).
          onSelectPeak: (peak) {
            _controller?.animateCamera(
              center: ml.Geographic(lat: peak.lat, lon: peak.lon),
              nativeDuration: const Duration(milliseconds: 500),
            );
          },
        ),
      );
    } finally {
      closed = true;
      _cameraFollow.rawFixNotifier.removeListener(onFix);
      _demGrid.clearCoarseTiles();
      // `panorama` is not disposed: the sheet may still be animating out and
      // listening; it is garbage-collected with the closure.
    }
  }
```
  If G5 has changed the `animateCamera` call inside `onSelectPeak` (camera ownership), keep G5's call verbatim and only drop the `Navigator.of(ctx).pop();` line. `ml.SphericalGreatCircle` is exported by `package:maplibre` (already used by `peak_finder_engine.dart:6`); `unawaited` comes from `dart:async` (already imported, `:3`). `prefetchCorridor` is no longer called here (it is still used by the rescue-route code, `:2482`, `:2584`).

- [ ] **Step 14 — analyze.** `cd app && flutter analyze lib/util/navigation/dem_tile_grid.dart lib/util/navigation/peak_finder_engine.dart lib/components/navigation/peak_finder_sheet.dart lib/routes/navigation_screen.dart test/util/navigation/dem_tile_grid_coarse_test.dart test/util/navigation/peak_finder_engine_test.dart test/components/navigation/peak_finder_sheet_test.dart` → `No issues found!`.

**Constants and reasons:** FOV 60° (main plan: what you see in front; the old 90° squeezed labels); bad accuracy 25° (main plan); fine ring 8 km / 12 tiles at zoom 12 and coarse ring 25 km / 18 tiles at zoom 11 (main plan, ≤ 30 tiles); recompute after 150 m (main plan; at 150 m a peak 2 km away shifts by up to 4°); prefetch timeout 20 s (mountain mobile data; the sheet is already usable with the first panorama); horizon sampling stays at 35 km (peaks out to 35 km are queried today — beyond 25 km terrain is usually missing, so those peaks become „neverificat”, which is honest).

**Edge cases:** offline without slabs → first panorama from in-memory tiles only, gaps mark peaks „neverificat”; offline with `.pmtiles` archives → no prefetch (online gate, same as today) but the tiles navigation already loaded are used; compass with unknown accuracy from the first reading (rare sensors) → hint shows, the view follows the live heading because no good heading exists yet; standing on a summit (< 35 m) → `peak_finder_on_peak` line; very fast walking/driving → at most one background computation at a time (`computing` flag), the next fix triggers the next.

**What must NOT change:** `PeakVisibility`, `PeakEntryModel`, `VisiblePeakResult`, `HorizonPanorama` (field names and types); `OfflinePeakFinder.queryWithinRadius` / `ensureLoaded`; all existing `DemTileGrid` members, including `prefetchRadius`, `prefetchCorridor`, `zoom = 12`, `maxCachedTiles = 48`, the zoom-12 slab names (G5 edits this file too); the sheet's `ValueKey('peak-finder-sheet')`.

**References:** Terrarium encoding (`(R·256 + G + B/256) − 32768`) as implemented at `dem_tile_grid.dart:52-56`; Dart `Isolate.run` (sendable closures — top-level function, no `this` captured); Web Mercator tile maths as in `latLonToTile` (`dem_tile_grid.dart:221-243`).

---

## Integration notes

Every `// TODO(wave-f-integration)` this stream leaves, with the exact code for whoever merges `navigation_screen.dart` (or the owner of the named file):

**I-1 — navigation uses the new compass** (`navigation_screen.dart` `_syncCompassSamplingRate`, `:2712-2743`, not G1-owned). Leave at the top of that method: `// TODO(wave-f-integration): A6 — feed _cameraFollow from liveCompassProvider (see g1b I-1).` Then, at integration:
  - Field `:357` before: `StreamSubscription<OrientationEvent>? _headingSub;` → after:
```dart
  StreamSubscription<CompassHeadingReading?>? _headingSub;
  ProviderSubscription<Stream<CompassHeadingReading?>>? _compassProviderSub;
```
  - In `_syncCompassSamplingRate`, replace from `_headingSub?.cancel();` through the closing brace of `if (desired != null && RotationSensor.isPlatformSupported) { … }` with:
```dart
    _headingSub?.cancel();
    _headingSub = null;
    _compassProviderSub?.close();
    _compassProviderSub = null;

    if (desired != null) {
      // Native rate is fixed at kCompassSamplePeriod (50 ms); the policy now
      // only switches the sensor on/off and sets the deadband.
      _compassProviderSub = ref.listenManual<Stream<CompassHeadingReading?>>(
        liveCompassProvider,
        (_, stream) {
          _headingSub?.cancel();
          _headingSub = stream.listen(
            (reading) {
              if (reading == null) return;
              _cameraFollow.onHeading(
                reading.heading,
                deadbandDeg: _compassRateCfg.deadbandDeg,
                accuracyDeg: reading.accuracy,
              );
            },
            onError: (Object error) {
              debugPrint('NavigationScreen: heading sensor error — $error');
            },
          );
        },
        fireImmediately: true,
      );
    }
```
  - In `dispose()` (`:2834`), next to the existing `_headingSub?.cancel();`, add `_compassProviderSub?.close();`.
  - Add `import 'package:wanderer/provider/compass_heading_stream_provider.dart';` if not already imported; remove `import 'package:flutter_rotation_sensor/flutter_rotation_sensor.dart';` (`:12`) and `import 'dart:math'`'s `pi` use only if nothing else needs them (`grep -n "RotationSensor\|OrientationEvent\|\bpi\b" lib/routes/navigation_screen.dart`). The `flutter_rotation_sensor` dependency then has no user in `lib/`; removing it from `pubspec.yaml` is a later cleanup (no `flutter pub` in Wave F).
  - The `_syncCompassSamplingRate` check `desired == _appliedCompassPeriod && (desired == null) == (_headingSub == null)` keeps working (the period is still compared; `_headingSub` is set asynchronously by `fireImmediately`, so compare `_compassProviderSub` instead: `(desired == null) == (_compassProviderSub == null)`).

**I-2 — calibration hint in navigation** (`navigation_screen.dart` `build`, not G1-owned). Leave `// TODO(wave-f-integration): A6 — show compass_calibrate_hint once (see g1b I-2).` Code, at the top of `build` after `final localizations = …` (or wherever the screen reads `AppLocalizations`):
```dart
    ref.listen<bool>(compassCalibrationHintProvider, (_, show) {
      if (!show) return;
      ref.read(compassCalibrationHintProvider.notifier).consume();
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.compass_calibrate_hint),
          duration: const Duration(seconds: 6),
        ),
      );
    });
```

**I-3 — power engine guard** (A6 step 14b, `mountain_power_engine.dart`, G1/g1a). If g1a lands its `steps` handling in `ingestMotionEvent` after this stream, their branch goes **above** the `if (event.kind != MountainMotionEventKind.motionSample) return;` guard.

**I-4 — Kalman altitude** (g1a, `step_kalman_filter.dart` / per-fix handler). Contract C-1 says `FilteredFix.altitudeM` = barometer when present. In the per-fix handler, where g1a builds or consumes the `FilteredFix`, use `altitudeM: _statsNotifier.baroAltitudeM ?? <their GPS/DEM value>`; A8 step 11's `usableAlt` already applies the same rule for the breadcrumb.

**I-5 — `displayRotationDeg` on `MountainMotionEvent`** (g1a parser). Add field `final int? displayRotationDeg;` and in `_onRawEvent` for `kind == 'rot'`: `displayRotationDeg: (raw['disp'] as num?)?.toInt(),`. If missing at merge time, A6 step 13's `e.displayRotationDeg ?? 0` must be replaced by `0` to compile (landscape then shows the top-edge heading 90° off — only when the phone is flat in landscape).

**I-6 — shared event stream** (A6 step 7, `mountain_motion_channel.dart`). If g1a rewrites `_ensureListening`, keep the `_sharedRawStreams` map; without it the compass and the power engine break each other (Contract notes).

## Verification checklist

- [ ] `cd app && flutter test test/util/map/ test/services/power/ test/provider/compass_heading_stream_test.dart test/provider/navigation_stats_provider_test.dart test/provider/navigation_stats_baro_test.dart test/provider/nav_session_hibernation_test.dart test/services/navigation/ test/util/navigation/ test/components/map/ test/components/navigation/` → `All tests passed!`.
- [ ] `cd app && flutter analyze` on every file listed in A6 step 20, A8 step 12, A10 step 14 → `No issues found!`.
- [ ] `grep -rn "rawAzimuthDegreesStreamFactoryProvider\|'Ce vârf văd\|DEM parțial\|'Pe hartă'" app/lib app/test` → no hits.
- [ ] `grep -rn "receiveBroadcastStream" app/lib/services/power/mountain_motion_channel.dart` → only inside `_sharedRawStreams.putIfAbsent`.
- [ ] `cd app/android && ./gradlew :app:compileDebugKotlin` → `BUILD SUCCESSFUL`. iOS: build the Runner target (Xcode or the iOS simulator build tool) without `pod install` → no Swift errors.
- [ ] **Device, iPhone (Claude, at verification):** map tab, phone flat, top edge pointing at a known landmark → cone within ±10° of the landmark; raise the phone upright (camera at the landmark) → the cone does not jump or spin; turn the phone to landscape flat → cone still follows the top edge. Log once the iOS convention votes (temporary `print(votesRefToDevice, votesDeviceToRef)` in a debug build, not committed): expect `votesRefToDevice` to win; if `votesDeviceToRef` wins, the code already switches — note it in the report.
- [ ] **Device, Android:** same checks; put a magnet near the phone → cone widens (accuracy > 35°) and, in navigation, the calibration SnackBar appears once.
- [ ] **Navigation walk (either phone):** walk ≥ 30 s at a normal pace → the nav cone follows the path direction (GPS course) and narrows to the 35° cone; stop → within one fix the cone follows the compass again.
- [ ] **Barometer:** a 20-minute walk with ~100 m of climb → `Urcare` within ±10 m of the map's elevation difference; GPX `ele` smooth (no ±30 m steps). Phone without a barometer (a budget Android): stats behave as before.
- [ ] **Peak finder (main plan device check):** from a known spot (e.g. Predeal looking at Bucegi), phone upright, Vârful Omu / Caraiman in the right direction within 5°; peaks behind the Bucegi wall not listed as visible; offline with no tiles → peaks show „neverificat”. Walk 200 m with the sheet open → the list updates without a UI stutter.
- [ ] Battery spot check: 30 min navigation with the screen off → `adb shell dumpsys sensorservice` (Android) shows no rotation-vector listener from the app while the screen is off (the compass provider stopped on `paused`); the pressure sensor listener is present.

## Open questions for the owner

**Answered by the owner on 2026-11-22:** question 5 — keep 35 km with the „neverificat” label (default). Questions 1–4 — defaults kept.

1. **Calibration hint on the map tab too?** The hint provider fires once per session from any compass user; today only navigation (I-2) and the peak finder show it. **Default:** navigation and peak finder only — the map tab stays quiet.
2. **Compass rate in expedition mode.** The native attitude rate is fixed at 20 Hz while a compass is on screen; the old expedition policy (4 Hz) is lost, costing roughly 1–2 % battery per hour with the screen on. **Default:** accept 20 Hz while the screen is on (the sensor already stops with the screen off); revisit if field tests show drain.
3. **iOS matrix convention.** Apple does not document the direction of `CMAttitude.rotationMatrix`; the plugin decides at run time by a gravity vote. **Default:** ship the vote, confirm on the iPhone at verification (checklist above), and remove the vote later if it always agrees.
4. **Breadcrumb `ele` before the first terrain anchor.** With a barometer but no DEM tile under you (offline, unknown area), the breadcrumb keeps GPS altitude until the first anchor. **Default:** keep GPS altitude until anchored (no altitude is invented from an unanchored barometer).
5. **Peaks beyond 25 km.** Terrain is loaded to 25 km but peaks are listed to 35 km (as today); beyond 25 km they are mostly „neverificat”. **Default:** keep 35 km with the honest label; lowering to 25 km would hide far, famous peaks seen on clear days.
