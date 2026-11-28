# Wave F — G1a GPS pipeline — detailed steps

Back to the main plan: [`../2026-11-21-wave-f-field-test-fixes.md`](../2026-11-21-wave-f-field-test-fixes.md) · contracts: [`00-contracts.md`](00-contracts.md). Sister file for A6/A8/A10: `g1b-compass-baro-peaks.md` (other agent).

> **Read [02-amendments.md](02-amendments.md) first.** It settles the conflicts between the stream files and overrides this file where they differ.

This stream turns the raw GPS stream into one clean position: every tracelet fix becomes a `NavFix` with its **own** timestamp, passes a plausibility gate (A1) and a step-aided Kalman filter (A7), and only the resulting `FilteredFix` feeds fusion, breadcrumb, stats, dot and pings (A2). It replaces the two fighting stationary machines with one (`MountainPowerEngine`), adds a GPS watchdog and in-place tier changes instead of pipeline restarts, and makes the dot hold still while you stand (A3). It adds a real step counter on Android (`TYPE_STEP_COUNTER`) and iOS (`CMPedometer`) and the Dart side of **all** new motion-channel events (`steps`, `baro`, `rot`) (A4), a field trace file `nav_trace.jsonl` (A5), and replay tests on the 2026-11-21 hike (A9). Findings: **T1, T2, T9 (dot side), T11**, the A3 part of **T5** (non-finite values in the camera follow), DF-1, DF-7, DF-8.

All Dart paths below are relative to `app/` unless they start with `app/`.

## Corrections to the main plan

1. **tracelet has no "continuous / disabled" stationary mode.** `StationaryTrackingMode` in `tracelet-3.8.8/lib/src/models/speed_motion_event.dart:37-45` has only `periodic` and `geofences`. Working alternative (A3): keep `motionDetectionMode: speed` and set `speedStationaryDelay: 86400` (24 h). In `tracelet_ios-3.8.8/.../motion/SpeedMotionManager.swift:366-410` the only path to STATIONARY is that delay expiring, so tracelet never enters its own stationary mode; after `start()` we also call `Tracelet.changePace(true)` (`tracelet-3.8.8/lib/src/tracelet.dart:719`) so a speed state persisted from an older session (`persistState`, same file :440) cannot resume as stationary.
2. **`setConfig` cannot change the distance filter in place.** On iOS `TraceletSdk.setConfig` (`tracelet_ios-3.8.8/.../TraceletSDK/TraceletSdk.swift:1040-1110`) restarts the whole pipeline (`stop()` + start) whenever any of `desiredAccuracy`, `distanceFilter`, `locationUpdateInterval`, … or a motion key changes. tracelet 3.8.8 does have the right API: **`Tracelet.updateLocationProviderOptions({DesiredAccuracy? desiredAccuracy, double? distanceFilter})`** (`tracelet.dart:749`, iOS `TraceletSdk.swift:1460`, Android `TraceletHostApiImpl.kt:559`): "updates the running provider without calling stop or start". A3 uses it for every tier change. On Android its doc says "callback-preserving fused-request re-subscription", so `dumpsys location` will still show one new fused request per change — which is why A3 also makes `foreground3m` and `background5m` identical (3 m) so screen on/off changes nothing natively.
3. **`location.timestamp` is an ISO-8601 `String`**, not a `DateTime` (`tracelet-3.8.8/lib/src/models/location.dart:177-178`; Android sends e.g. `2026-06-15T10:00:00.000Z`). A2 parses it with `DateTime.tryParse` and falls back to `DateTime.now()`.
4. **No cycling distinction exists today**: `_locationFilter` (`services/tracelet_position_source.dart:94-100`) is one shared constant with `maxImpliedSpeed: 15`. Whether a session is cycling is only known in `_initTrailNavigation` (`routes/navigation_screen.dart:850-863`, not G1's) or from `_resumeSeeds.recordingCosting == 'bicycle'` for recordings. A2 adds `TraceletPositionSource.setCycling(bool)` and an integration TODO for the trail case.
5. **Native event key is `kind`, not `type`.** The channel parses `raw['kind']` (`services/power/mountain_motion_channel.dart:79`); contract C-3 also says `kind`. The main plan's A4 shape `{"type":"steps",…}` is wrong; use `{"kind":"steps","total":n,"t":ms}`.
6. **No `shared_preferences` in `pubspec.yaml`.** The stride (A7) is stored in a JSON file `nav_stride.json` in the app documents directory (atomic tmp + rename), like the other Wave F state files.
7. **`AndroidManifest.xml:42-45` strips the permission**: `<uses-permission android:name="android.permission.ACTIVITY_RECOGNITION" tools:node="remove" />`. Step 0 must **replace** that element (and rewrite the comment at `:33-41`), not add a second one — with `tools:node="remove"` present the merged manifest drops every declaration of that name.
8. **`Tracelet.requestMotionAuthorization()` cannot ask for the step permission**: its doc (`tracelet.dart:1502-1508`) says it returns `authorized` without any dialog when `disableMotionActivityUpdates` is true, which this app sets. A4 adds `hasStepPermission` / `requestStepPermission` to the existing `MountainMotionPlugin` instead (no new dependency; there is no `permission_handler`).
9. **Where the step permission is asked.** `request_start_permissions.dart` runs at app start (`components/base/wanderer_layout.dart:114`), not at navigation start as DF-1 wants. A4 asks it from navigation's `initState` block that G1 owns (post-frame, once per run, with `steps_permission_reason`). No TODO in G4's file is needed.
10. **Android `unregisterListener(this)` removes every sensor of that listener** (`MountainMotionPlugin.kt:184-189`, called from `armStationaryWakeInternal` :151 and `stopAllInternal` :177). The step counter (and A6's rotation vector, A8's pressure sensor) must each use their **own** `SensorEventListener` object, or entering stationary sleep silently stops them.
11. **Line numbers (verified on the working tree):** per-fix handler `routes/navigation_screen.dart:754-845` (`_sub = _positionStream.listen(` … `onError`); stationary push `:527-549` (the `MountainPowerEngine(` constructor; `setStationary` at `:531` is right); 15 s `_powerWatchdogTimer` `:675-684`; `nav_camera_follow_controller.dart` `onFix` `:128-152`, `animateMarkerTo` `:156-163`, `_applyAnimatedFrame` `:281-290`; `tracelet_position_source.dart` `setForeground` `:258-268`, `applyGpsTier` `:272-281`, `_onLocation` `:311-328` (timestamp `:325` ✓), motion block `:106-114`, tier switch `:125-140`; `navigation_provider.dart:163-171` ✓ (`:168` ✓); `navigation_stats_provider.dart:189-253` (`onPosition`); `mountain_power_engine.dart:169-173` ✓.
12. **GPX segments.** The breadcrumb is a flat `List<Wpt>` and is persisted with only lat/lon/ele/time (time in whole seconds, `store/breadcrumb_slab_store.dart:92-100`), so a segment marker cannot live in the breadcrumb. A2 derives segments when the GPX is built (`buildBreadcrumbGpx`, new in `provider/navigation_provider.dart`): new `<trkseg>` when two points are > 120 s apart **or** imply > `maxSpeedMps`. The call site `_saveRecordedTrack` (`navigation_screen.dart:2976`) is not G1's → integration TODO.
13. **A1 rule 4 tolerance.** `distance > steps × 0.9 m + accuracy` rejected ≈ 880 good walking fixes in the 10-s replay (two noisy fixes are up to 2σ apart). Use `+ 2 × max(accuracy of both fixes)` — the same tolerance as rule 3's `2 × accuracy`.
14. **A1 rule 5 needs a steps condition.** The real stop at index ≈1185–1322 of the Strava stream has runs of 4 consecutive "agreeing" far fixes; a plain 3-agreeing re-anchor would jump the dot there. Re-anchor needs either no step counter or ≥ 10 steps since the last accepted fix; with 0 steps only a cluster of ≥ 5 agreeing fixes spanning ≥ 120 s re-anchors (escape hatch for a wrong anchor).
15. **Stats minimum step** is `max(5 m, accuracy / 2)`, not `max(3 m, accuracy / 2)`: on the first prototype replay the 3 m rule over-counted by 9–12 %, 5 m by 4.0–4.6 %; with the final engine/pipeline rules the A9 replay reads −2.9 % (ratio 0.968–0.975 over 8 seeds) (filtered output still carries ~2 m of jitter at 1 Hz).
16. **A7 constants measured on prototypes** (seeded runs, see the A7 section): `qWalking = 0.2 m²/s³` (0.5 gave RMS 4.5 m, 0.2 gives 4.1 m), straight-walk test threshold **RMS < 4.5 m** with σ = 8 m per axis (4 m is not reachable with white 8 m noise and a 1 Hz filter without over-smoothing turns). Still test: Gaussian σ = 6 m jitter plus a 60–400 m jump every 30 s (uniform ±60 m with a reported accuracy of 10 m is not a realistic GPS and makes any gate self-confirming).
17. **Strava fixture facts** (A9): `strava_stream_10s.json` is `{"scalars": [[name, value], …], "n": 24274, "pts": [[lat, lon, eleInt, distMInt], …]}` with **2428 points and no timestamps** (every 10th point of the 1 Hz stream, so time = index × 10 s). Stops by index: Terasa 916–975 (clean), "jumpy" stop 1165–1329 (real 60–566 m jumps, Strava's own distance grows 2.7 km there), long break 1557–1854 (clean). Strava's distance without the three stops is **13 277 m** (the 16.7 km headline includes the drift).
18. **Steps-to-move threshold**: 10 steps in 20 s (not 15) — slow uphill walking is ≈ 0.7 steps/s, which never reached 15 in 20 s.
19. **G1 needs two lines outside its methods in `navigation_screen.dart`**: the field `late final NavFixPipeline _fixPipeline;` (class field list, next to `_powerEngine` at `:360`) and `_fixPipeline.dispose();` in `dispose()` (`:2824`). The field is added by G1 (no other stream touches that line); the dispose line is an integration TODO (the pipeline also stops its own timer once `isActive()` is false, so nothing leaks before integration). The screen's import block also gets three additive lines (`nav_trace.dart`, `nav_fix_pipeline.dart`, `step_permission_prompt.dart`).
20. **The seed fix must not anchor anything.** `widget.initialPosition` (from `Geolocator.getLastKnownPosition()`, which can be minutes or hours old, or a map-marker fix) is emitted by `TraceletPositionSource.start` through the same stream. Fed to the gate it would become the anchor, and with 0 steps (standing at the start) every real fix would be rejected for 2 min (persistent-cluster rule). `NavFixPipeline` recognises it by identity (`identical(pos, seed)`) and returns it as display-only (`NavFixResult.isSeed`): the dot shows it, nothing else sees it.
21. **Camera follow lives in `services/navigation/`**, not `util/navigation/`: `lib/services/navigation/nav_camera_follow_controller.dart` (test `test/services/navigation/nav_camera_follow_controller_test.dart`). The dot hold is **unconditional** while the filter is stationary (except a gate re-anchor): a 25 m hold radius let the dot step 25 m during the 50 min break on the replay (GPS drift), the unconditional hold keeps it at 0 m.
22. **Order A3 before A2.** A3 replaces `mountain_power_engine.dart` and `tracelet_position_source.dart` as complete files (the timestamp parsing and cycling filter that the main plan lists under A2 ship inside that file); A2 then only adds the pipeline and the consumers.

## Contract notes

- **C-1:** none against the shape. Addition: `FilteredFix.copyWith({double? altitudeM})` so A8 can replace the altitude in the pipeline without a second type. Until A8 lands, `FilteredFix.altitudeM` carries the last usable **GPS** altitude (the filter copies it); A8 replaces it with baro/DEM in `NavFixPipeline` (see Integration notes).
- **C-2:** `evaluate` gets one more optional named parameter, `bool vehicle = false` (cable car / car: speed limit 15 m/s, no step rule). Additive; existing calls compile. Without it a cable car at 5 m/s would be rejected forever at 10 s fix spacing.
- **C-3:** the engine also exposes `int? get stepsTotal`, `bool get isVehicle`, `void setCycling(bool)`, the callbacks `onStatsFrozenChanged` / `onGpsCheckRequested`, and `ingestGpsFix(..., {bool accepted = true})`. While cycling, `recentSteps`/`stepsPerSecond` return `null` and `hasStepCounter` is false (a cyclist takes no steps; the step rules would freeze a moving bike). `MountainMotionEvent` gets the nullable fields of the brief; `rot.accuracyDeg = −1` (or any negative / non-finite) is parsed to `headingAccuracyDeg = null`. **The engine ignores `baro` and `rot` events** (returns early) — the other G1 agent must not rely on the engine for them.
- **C-4:** two additive members on `StepKalmanFilter`: `bool get isInitialized` and `void learnStride({required double distanceM, required int steps, required Duration span})` (stride learning needs steps, which `update` does not receive). `MotionMode` is derived from the engine by `motionModeOf(engine)` in the new `util/navigation/nav_fix_pipeline.dart`.
- **C-6:** `static NavTrace instance` must be a non-final static field (`static NavTrace instance = NavTrace();`) to be replaceable in tests — written so. "One zip" with the crash log (main plan A5) is not possible without a new dependency (no `archive` package): G5's share row should share the files together with `share_plus` `SharePlus.instance.share(ShareParams(files: [...]))` / `Share.shareXFiles` (whichever `share_plus 12` exposes; G5 checks) — the list comes from `NavTrace.instance.files()` + `CrashLog.instance.filePath()`.
- **C-8:** `onFilteredFix` is G3's; G1's per-fix handler leaves the call as `// TODO(wave-f-integration)` (exact line in Integration notes).
- **C-9 / G2 pings:** G1 does not build pings. What G1 guarantees: `_lastRawSelfFix.timestampMs` (read by `NavLiveSyncController` through `latestRawLat/Lon/latestAccuracy`) is now the **fix's own time** of the last accepted filtered fix, so G2 computes `fix_age_s = (now − timestampMs) / 1000` and `stale = fix_age_s > 60`.
- **New G1 file not in the contracts:** `util/navigation/nav_fix_pipeline.dart` (`NavFixPipeline`, `NavFixResult`, `StrideStore`, `motionModeOf`, `navFixFromPosition`). Other streams may read `NavFixPipeline.lastFiltered` and `lastAcceptedRaw` (G3 C6 "reports take the last raw accepted fix ≤ 60 s old"; A10 peak finder position).
- **New persisted file** (add to the contracts table at integration): `nav_stride.json` — G1 — `{"strideM": 0.74, "savedAt": "<ISO-8601 UTC>"}`.

## Additions for Step 0

- arb key **`steps_permission_allow`** — EN „Allow” / RO „Permite” (button of the step-permission dialog; „Nu acum” reuses the existing `not_now`).
- `AndroidManifest.xml`: **delete** the element at `:42-45` (`<uses-permission android:name="android.permission.ACTIVITY_RECOGNITION" tools:node="remove" />`) and put `<uses-permission android:name="android.permission.ACTIVITY_RECOGNITION" />` in its place; replace the comment at `:33-41` with: „ACTIVITY_RECOGNITION: the app's own step counter (TYPE_STEP_COUNTER in MountainMotionPlugin) tells standing from walking, so the position stops jumping (Wave F, DF-1). Play Data safety: Fitness info, not collected / not shared.” Keep `disableMotionActivityUpdates: true` in tracelet (tracelet must not start Activity Recognition).
- Nothing else: `NSMotionUsageDescription` exists (`Info.plist:128`) and covers `CMPedometer` (Step 0.2 already updates its text).

## Order of work

1. **A1** (`nav_fix.dart`, gate) — pure, no dependencies.
2. **A4** (channel parsing, engine step bookkeeping, Kotlin, Swift, permission prompt) — independent of A1; can run **in parallel with A1**.
3. **A7** (Kalman) — needs only `nav_fix.dart` from A1; **parallel with A4**.
4. **A5** (`nav_trace.dart`) — needs `nav_fix.dart` + the gate types; **parallel with A7/A4**.
5. **A3** (full engine file, full position-source file, camera hold/guards, engine constructor in the screen) — needs A4 (the engine file contains A4's step code) and A5 (tier trace).
6. **A2** (pipeline, providers, per-fix handler) — needs A1, A3, A4, A5, A7.
7. **A9** (replay) — last; it is the acceptance test of everything above.

Sections below are in this order (A1, A4, A7, A5, A3, A2, A9).

The other G1 agent (A6/A8/A10) edits the same native plugins, `mountain_motion_channel.dart`, `navigation_stats_provider.dart` and `nav_camera_follow_controller.dart`. Agreed split: **A4 lands first in `mountain_motion_channel.dart`** (enum + fields + parsing for all three kinds); A6/A8 add only their native code and their consumers. In `navigation_stats_provider.dart` G1a owns distance / speed / `onFilteredFix`, A8 owns the elevation block (`:212-241`). In `nav_camera_follow_controller.dart` G1a owns `onFix`'s guard/hold and `animateMarkerTo` / `_applyAnimatedFrame`, A6 owns the `headingAccuracy:` expressions (`:141`, `:277`). In the native plugins each sensor has its own listener / manager object, so the edits do not overlap except in `onMethodCall` / `handle` (each adds its own `case`) and `stopAllInternal` / `stopInternal` (each adds one line).

## Codebase primer

**Data flow today (one GPS fix):**
1. tracelet native → `TraceletPositionSource._onLocation` (`services/tracelet_position_source.dart:311-328`) converts `tl.Location` to `geo.Position`, stamping `timestamp: DateTime.now()`, and adds it to a broadcast stream.
2. `routes/navigation_screen.dart:754-845` listens (`_sub`). Per fix: `_powerEngine.ingestGpsFix(...)` (power state machine) → `_lastRawSelfFix = SelfGpsObservation(... timestampMs: DateTime.now())` → `_trackProgress.fuseIncomingFix(...)` (G3's `NavTrackProgressController`, wraps G2's `CooperativeGpsFusion.fuse`; returns `FusedGpsResult?`) → `_navNotifier.onPosition(fix, ...)` (Riverpod `Navigation` notifier, appends to the breadcrumb = the saved GPX, and advances maneuvers) → `_statsNotifier.onPosition(pos)` (raw fix: distance, elevation, speed) → `_cameraFollow.onFix(...)` (`NavCameraFollowController`: publishes `rawFixNotifier`, tweens the puck 200 ms, pushes `moveCamera` per frame) → `_trackProgress.handleNavMatchFix(...)` (matcher, ETA, off-trail) → `_liveSync.onLiveCommunityFix(...)` (community presence).
3. Power: `MountainPowerEngine` (`services/power/mountain_power_engine.dart`) is a pure Dart state machine (`movingActive / scrambleGrace / stationaryCabanaSleep / expeditionMoving / sosEmergencyMax`) with an injectable `clock`. Inputs: `ingestMotionEvent` (from `MountainMotionChannel.events`, subscribed at `navigation_screen.dart:662-667`), `ingestGpsFix`, `evaluateTick` (15 s timer `:675`). Outputs: `onStateChanged` and `onGpsTierChanged` callbacks (constructed at `:528-548`; the tier callback calls `_positionSource.applyGpsTier`, which today runs a full `tl.Tracelet.setConfig` = pipeline restart).
4. Native motion: `MountainMotionPlugin.kt` (accelerometer variance every 4 s → `motion_sample`; `TYPE_SIGNIFICANT_MOTION` while asleep → `step_wake`) and `MountainMotionPlugin.swift` (`CMMotionActivityManager` → `motion_sample`/`step_wake`), one method channel `com.openwanderer.wanderer/mountain_motion` and one event channel `…/events`. Android registration: `MainActivity.kt:43` `flutterEngine.plugins.add(MountainMotionPlugin())` (so `ActivityAware` works without touching G4's `MainActivity`); iOS: `AppDelegate.swift:29-30`.
5. No-fix behaviour: `NavTrackProgressController.onCoasterTick` (G3, every 1 s) tethers/coasts and calls `_cameraFollow.animateMarkerTo` directly.

**Test patterns to copy:**
- Pure engine tests with an injected clock: `test/services/power/mountain_power_engine_test.dart` (`var now = DateTime.utc(...)`, `MountainPowerEngine(clock: () => now, ...)`, `addTearDown(engine.dispose)`).
- Channel tests with a fake event stream and a mocked method channel: `test/services/power/mountain_motion_channel_test.dart` (`eventStreamOverride: rawEvents.stream`, `isSupportedPlatformOverride: true`, `TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler`).
- Riverpod family notifier tests: `test/provider/navigation_stats_provider_test.dart` (`ProviderContainer()`, `container.read(navigationStatsProvider(response).notifier)`, `_buildSampleResponse()` and a `_pos(...)` `geo.Position` builder) and `test/provider/navigation_provider_test.dart`.

---

## Task A1: plausibility gate in Dart

**Files:**
- Create `lib/util/navigation/nav_fix.dart` (contract C-1, plus `navDistanceM` and `LocalFrame` helpers used by A1/A7/A9).
- Create `lib/util/navigation/fix_plausibility_gate.dart` (contract C-2).
- Test: create `test/util/navigation/fix_plausibility_gate_test.dart`.

**Interfaces:**
- Produces: `NavFix`, `FilteredFix` (C-1), `FixRejectReason`, `GateVerdict`, `FixPlausibilityGate` (C-2, with the additive `vehicle` parameter), `double navDistanceM(lat1, lon1, lat2, lon2)`, `class LocalFrame`.
- Consumes: nothing.

**Current code:** none (new files). There is no Dart gate today; tracelet's native filter (`services/tracelet_position_source.dart:94-100`) is the only one.

**Rules, in this order** (constants with reasons are in the code):
1. Invalid (NaN / ∞ / |lat| > 90 / |lon| > 180 / accuracy ≤ 0) → `invalid`.
2. accuracy > `maxAccuracyM` (50 navigating, 35 recording) → `poorAccuracy`. A rejected fix here does **not** clear the tier-change flag.
3. First fix after `markTierChange()` with accuracy > 15 m → `afterTierChange`; the flag is cleared by the first fix that reaches this rule.
4. No accepted fix yet → accept (anchor).
5. `dt = fix.time − lastAccepted.time` (seconds, the fixes' own times). `dt ≤ 0` (older or duplicate) → `invalid`.
6. `d > max(2 × acc, vmax × dt + acc)` → `tooFast` (`vmax` = `maxSpeedMps`, or 15 m/s when `vehicle`).
7. Not vehicle, steps known, `dt ≥ 5 s` and `d > steps × 0.9 + 2 × max(acc, lastAcc)` → `moreThanSteps`.
8. Rejected by 6 or 7 → the fix joins the "cluster" if it is within `2 × max(acc) + 3.5 m/s × min(dt, 5 s)` of the cluster's last member, else it starts a new cluster. Cluster length ≥ 3 and (`steps == null` or `steps ≥ 10`) → accept with `reanchored: true`. Cluster ≥ 5 fixes spanning ≥ 120 s → accept with `reanchored: true` whatever the steps. Accepting clears the cluster.
Rejects for rules 1–3 and 5 never touch the cluster.

- [ ] **Step 1: write the failing test** `test/util/navigation/fix_plausibility_gate_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/navigation/fix_plausibility_gate.dart';
import 'package:wanderer/util/navigation/nav_fix.dart';

final _frame = LocalFrame(47.0, 9.0);
final _t0 = DateTime.utc(2026, 11, 21, 8);

/// A fix [east]/[north] metres from the test origin, [s] seconds after _t0.
NavFix _at(double east, double north, int s, double acc) => NavFix(
  lat: _frame.lat(north),
  lon: _frame.lon(east),
  accuracyM: acc,
  time: _t0.add(Duration(seconds: s)),
  speedMps: 1.2,
);

void main() {
  group('NavFix', () {
    test('isValid rejects NaN, infinite, out-of-range and non-positive accuracy', () {
      expect(_at(0, 0, 0, 5).isValid, isTrue);
      expect(NavFix(lat: double.nan, lon: 25, accuracyM: 5, time: _t0).isValid, isFalse);
      expect(NavFix(lat: 45, lon: double.infinity, accuracyM: 5, time: _t0).isValid, isFalse);
      expect(NavFix(lat: 91, lon: 25, accuracyM: 5, time: _t0).isValid, isFalse);
      expect(NavFix(lat: 45, lon: 181, accuracyM: 5, time: _t0).isValid, isFalse);
      expect(NavFix(lat: 45, lon: 25, accuracyM: 0, time: _t0).isValid, isFalse);
    });

    test('LocalFrame round-trips and navDistanceM agrees with it', () {
      final f = _at(300, 400, 0, 5);
      expect(navDistanceM(47.0, 9.0, f.lat, f.lon), closeTo(500, 0.5));
      expect(_frame.east(f.lon), closeTo(300, 1e-6));
      expect(_frame.north(f.lat), closeTo(400, 1e-6));
    });
  });

  group('FixPlausibilityGate', () {
    test('the two field jumps (374 m / 67 s, 34 m / 5 s) are rejected as tooFast', () {
      var gate = FixPlausibilityGate();
      expect(gate.evaluate(_at(0, 0, 0, 10)).accepted, isTrue);
      expect(gate.evaluate(_at(0, 374, 67, 10)).reason, FixRejectReason.tooFast);

      gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 10));
      expect(gate.evaluate(_at(0, 34, 5, 10)).reason, FixRejectReason.tooFast);
    });

    test('a normal 1.2 m/s walk at 1 Hz is accepted fix after fix', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 5));
      for (var s = 1; s <= 60; s++) {
        final v = gate.evaluate(_at(1.2 * s, 0, s, 5), stepsSinceLastAccepted: 2);
        expect(v.accepted, isTrue, reason: 'fix $s');
        expect(v.reanchored, isFalse);
      }
    });

    test('30 m in 20 s with 0 steps is rejected as moreThanSteps', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 5));
      expect(
        gate.evaluate(_at(30, 0, 20, 5), stepsSinceLastAccepted: 0).reason,
        FixRejectReason.moreThanSteps,
      );
    });

    test('a 400 m jump while 0 steps stays rejected, even 3 agreeing fixes', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 8));
      for (var i = 1; i <= 3; i++) {
        final v = gate.evaluate(_at(0, 400.0 + i, 60 + i, 8), stepsSinceLastAccepted: 0);
        expect(v.accepted, isFalse, reason: 'fix $i');
      }
    });

    test('three agreeing far fixes re-anchor without a step counter', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 8));
      expect(gate.evaluate(_at(0, 401, 61, 8)).accepted, isFalse);
      expect(gate.evaluate(_at(0, 402, 62, 8)).accepted, isFalse);
      final third = gate.evaluate(_at(0, 403, 63, 8));
      expect(third.accepted, isTrue);
      expect(third.reanchored, isTrue);
      expect(gate.lastAccepted!.lat, closeTo(_frame.lat(403), 1e-9));
    });

    test('three agreeing far fixes re-anchor when the legs walked (600 steps)', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 8));
      gate.evaluate(_at(0, 401, 61, 8), stepsSinceLastAccepted: 600);
      gate.evaluate(_at(0, 402, 62, 8), stepsSinceLastAccepted: 600);
      final third = gate.evaluate(_at(0, 403, 63, 8), stepsSinceLastAccepted: 600);
      expect(third.reanchored, isTrue);
    });

    test('with 0 steps, 5 agreeing fixes spanning 120 s re-anchor (wrong anchor)', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 10));
      final verdicts = [
        for (var i = 0; i < 5; i++)
          gate.evaluate(_at(300, 0, 30 + 30 * i, 10), stepsSinceLastAccepted: 0),
      ];
      expect(verdicts.take(4).every((v) => !v.accepted), isTrue);
      expect(verdicts.last.accepted, isTrue);
      expect(verdicts.last.reanchored, isTrue);
    });

    test('scattered jumps never agree, so they never re-anchor', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 9));
      // 10 s apart, all >= 250 m from the anchor and > 35 m from each other.
      const offsets = [[300.0, 0.0], [-250.0, 150.0], [0.0, -320.0], [260.0, 220.0], [-300.0, -60.0]];
      for (var i = 0; i < offsets.length; i++) {
        final o = offsets[i];
        expect(gate.evaluate(_at(o[0], o[1], 10 * (i + 1), 9)).accepted, isFalse, reason: 'jump $i');
      }
    });

    test('first fix after a tier change with 40 m accuracy is rejected, the next one is not', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 5));
      gate.markTierChange();
      expect(gate.evaluate(_at(1, 0, 1, 40)).reason, FixRejectReason.afterTierChange);
      expect(gate.evaluate(_at(2, 0, 2, 40)).accepted, isTrue);
    });

    test('a poor-accuracy fix after a tier change keeps the flag for the next fix', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 5));
      gate.markTierChange();
      expect(gate.evaluate(_at(1, 0, 1, 60)).reason, FixRejectReason.poorAccuracy);
      expect(gate.evaluate(_at(2, 0, 2, 20)).reason, FixRejectReason.afterTierChange);
    });

    test('accuracy ceilings: 50 m navigating, 35 m recording', () {
      expect(FixPlausibilityGate().evaluate(_at(0, 0, 0, 60)).reason, FixRejectReason.poorAccuracy);
      expect(FixPlausibilityGate().evaluate(_at(0, 0, 0, 40)).accepted, isTrue);
      expect(
        FixPlausibilityGate(maxAccuracyM: 35).evaluate(_at(0, 0, 0, 40)).reason,
        FixRejectReason.poorAccuracy,
      );
    });

    test('invalid and out-of-order fixes are rejected as invalid', () {
      final gate = FixPlausibilityGate();
      expect(
        gate.evaluate(NavFix(lat: double.nan, lon: 25, accuracyM: 5, time: _t0)).reason,
        FixRejectReason.invalid,
      );
      gate.evaluate(_at(0, 0, 10, 5));
      expect(gate.evaluate(_at(1, 0, 9, 5)).reason, FixRejectReason.invalid);
      expect(gate.evaluate(_at(1, 0, 10, 5)).reason, FixRejectReason.invalid);
    });

    test('vehicle: 150 m in 10 s passes only with vehicle: true', () {
      var gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 8));
      expect(gate.evaluate(_at(150, 0, 10, 8)).reason, FixRejectReason.tooFast);
      gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 8));
      expect(
        gate.evaluate(_at(150, 0, 10, 8), stepsSinceLastAccepted: 0, vehicle: true).accepted,
        isTrue,
      );
    });

    test('reset forgets the anchor', () {
      final gate = FixPlausibilityGate();
      gate.evaluate(_at(0, 0, 0, 5));
      gate.reset();
      expect(gate.lastAccepted, isNull);
      expect(gate.evaluate(_at(5000, 0, 1, 5)).accepted, isTrue);
    });
  });
}
```

- [ ] **Step 2: run it** — `cd app && flutter test test/util/navigation/fix_plausibility_gate_test.dart` → fails to compile: `Target of URI doesn't exist: 'package:wanderer/util/navigation/fix_plausibility_gate.dart'`.

- [ ] **Step 3: implement.** Create `lib/util/navigation/nav_fix.dart`:

```dart
import 'dart:math' as math;

/// One GPS fix as it came from the position source, with the fix's OWN time.
class NavFix {
  const NavFix({
    required this.lat,
    required this.lon,
    required this.accuracyM,
    required this.time,
    this.speedMps,
    this.courseDeg,
    this.altitudeM,
  });

  final double lat;
  final double lon;
  final double accuracyM;
  final DateTime time; // time of the fix, never DateTime.now()
  final double? speedMps;
  final double? courseDeg;
  final double? altitudeM;

  /// False when any of lat/lon/accuracy is NaN, infinite or out of range
  /// (|lat| > 90, |lon| > 180, accuracy <= 0).
  bool get isValid =>
      lat.isFinite &&
      lon.isFinite &&
      accuracyM.isFinite &&
      lat.abs() <= 90 &&
      lon.abs() <= 180 &&
      accuracyM > 0;
}

/// Output of the step-aided Kalman filter (A7). This is "where the user is".
class FilteredFix {
  const FilteredFix({
    required this.lat,
    required this.lon,
    required this.accuracyM,
    required this.time,
    required this.speedMps,
    required this.stationary,
    this.courseDeg,
    this.altitudeM,
  });

  final double lat;
  final double lon;
  final double accuracyM; // 1-sigma from the filter covariance, >= 3 m
  final DateTime time;
  final double speedMps; // 0 when stationary
  final bool stationary; // zero-velocity state
  final double? courseDeg; // direction of travel, null when speed < 0.5 m/s
  final double? altitudeM; // barometer (A8) when present, else DEM, else null

  FilteredFix copyWith({double? altitudeM}) => FilteredFix(
    lat: lat,
    lon: lon,
    accuracyM: accuracyM,
    time: time,
    speedMps: speedMps,
    stationary: stationary,
    courseDeg: courseDeg,
    altitudeM: altitudeM ?? this.altitudeM,
  );
}

const double _kEarthRadiusM = 6371008.8;

/// Great-circle distance in metres (haversine). Pure Dart so the gate, the
/// filter and the replay harness need no map package.
double navDistanceM(double lat1, double lon1, double lat2, double lon2) {
  const toRad = math.pi / 180.0;
  final dLat = (lat2 - lat1) * toRad;
  final dLon = (lon2 - lon1) * toRad;
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * toRad) *
          math.cos(lat2 * toRad) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return 2 * _kEarthRadiusM * math.asin(math.min(1.0, math.sqrt(a)));
}

/// Local east/north tangent frame (equirectangular) around an origin.
/// Error < 0.1 % within 20 km of the origin, plenty for a hike.
class LocalFrame {
  LocalFrame(this.lat0, this.lon0)
    : _mPerDegLat = _kEarthRadiusM * math.pi / 180.0,
      _mPerDegLon =
          _kEarthRadiusM * math.pi / 180.0 * math.cos(lat0 * math.pi / 180.0);

  final double lat0;
  final double lon0;
  final double _mPerDegLat;
  final double _mPerDegLon;

  double east(double lon) => (lon - lon0) * _mPerDegLon;
  double north(double lat) => (lat - lat0) * _mPerDegLat;
  double lat(double north) => lat0 + north / _mPerDegLat;
  double lon(double east) => lon0 + east / _mPerDegLon;
}
```

Create `lib/util/navigation/fix_plausibility_gate.dart`:

```dart
import 'package:wanderer/util/navigation/nav_fix.dart';

enum FixRejectReason { invalid, poorAccuracy, afterTierChange, tooFast, moreThanSteps }

class GateVerdict {
  const GateVerdict.accept({this.reanchored = false}) : reason = null;
  const GateVerdict.reject(FixRejectReason this.reason) : reanchored = false;
  final FixRejectReason? reason; // null = accepted
  final bool reanchored; // accepted through the 3-agreeing-fixes rule
  bool get accepted => reason == null;
}

/// Cheap first line of defence in front of the Kalman filter (A1). Decides
/// per fix whether it is physically possible, given the last ACCEPTED fix,
/// the fix's own timestamps and (when known) the steps walked in between.
class FixPlausibilityGate {
  FixPlausibilityGate({
    this.maxAccuracyM = 50.0, // 35.0 while recording
    this.maxSpeedMps = 3.5, // 15.0 for cycling
  });

  final double maxAccuracyM;
  final double maxSpeedMps;

  /// First fix after a GPS tier change must be at least this good.
  static const double tierChangeMaxAccuracyM = 15.0;

  /// Speed limit while the engine says vehicle (cable car, car).
  static const double vehicleMaxSpeedMps = 15.0;

  /// Longest plausible step; a hiker's stride is 0.45–1.0 m (A7).
  static const double maxStepLengthM = 0.9;

  /// Rule 4 needs a few seconds of steps; step counters report late.
  static const Duration minStepCheckInterval = Duration(seconds: 5);

  /// Rule 5: this many consecutive rejected, mutually agreeing fixes re-anchor.
  static const int reanchorAgreeingFixes = 3;

  /// Rule 5 with a step counter: at least this many steps since the last
  /// accepted fix, otherwise the "jump" contradicts the legs.
  static const int reanchorMinSteps = 10;

  /// Rule 5 escape hatch: a cluster of agreeing rejected fixes that has lasted
  /// this long (and has [persistentClusterMinFixes] fixes) re-anchors even
  /// with 0 steps — the anchor itself was wrong.
  static const Duration persistentClusterSpan = Duration(seconds: 120);
  static const int persistentClusterMinFixes = 5;

  NavFix? _lastAccepted;
  bool _afterTierChange = false;
  final List<NavFix> _cluster = <NavFix>[];

  NavFix? get lastAccepted => _lastAccepted;

  void markTierChange() => _afterTierChange = true;

  void reset() {
    _lastAccepted = null;
    _afterTierChange = false;
    _cluster.clear();
  }

  /// [stepsSinceLastAccepted] is null when the phone has no step counter.
  /// [vehicle] (cable car, car, bike): speed limit [vehicleMaxSpeedMps] and
  /// no step rule.
  GateVerdict evaluate(
    NavFix fix, {
    int? stepsSinceLastAccepted,
    bool vehicle = false,
  }) {
    if (!fix.isValid) return const GateVerdict.reject(FixRejectReason.invalid);

    // Rule 1: accuracy ceiling.
    if (fix.accuracyM > maxAccuracyM) {
      return const GateVerdict.reject(FixRejectReason.poorAccuracy);
    }

    // Rule 2: the first fix after a tier change is usually a cold, poor one.
    if (_afterTierChange) {
      _afterTierChange = false;
      if (fix.accuracyM > tierChangeMaxAccuracyM) {
        return const GateVerdict.reject(FixRejectReason.afterTierChange);
      }
    }

    final last = _lastAccepted;
    if (last == null) {
      _accept(fix);
      return const GateVerdict.accept();
    }

    final dtS = fix.time.difference(last.time).inMicroseconds / 1e6;
    if (dtS <= 0) {
      // Older than (or a duplicate of) the last accepted fix.
      return const GateVerdict.reject(FixRejectReason.invalid);
    }
    final d = navDistanceM(last.lat, last.lon, fix.lat, fix.lon);

    FixRejectReason? reason;
    // Rule 3: speed limit with the fix's own time.
    final vmax = vehicle ? _max(maxSpeedMps, vehicleMaxSpeedMps) : maxSpeedMps;
    final speedLimitM = _max(2 * fix.accuracyM, vmax * dtS + fix.accuracyM);
    if (d > speedLimitM) {
      reason = FixRejectReason.tooFast;
    } else if (!vehicle &&
        stepsSinceLastAccepted != null &&
        dtS >= minStepCheckInterval.inMicroseconds / 1e6 &&
        d >
            stepsSinceLastAccepted * maxStepLengthM +
                2 * _max(fix.accuracyM, last.accuracyM)) {
      // Rule 4: farther than the legs can carry you.
      reason = FixRejectReason.moreThanSteps;
    }

    if (reason == null) {
      _accept(fix);
      return const GateVerdict.accept();
    }

    // Rule 5: re-anchor on agreeing rejected fixes.
    _addToCluster(fix);
    if (_cluster.length >= reanchorAgreeingFixes) {
      final stepsAllow =
          stepsSinceLastAccepted == null ||
          stepsSinceLastAccepted >= reanchorMinSteps;
      final span = _cluster.last.time.difference(_cluster.first.time);
      final persistent =
          _cluster.length >= persistentClusterMinFixes &&
          span >= persistentClusterSpan;
      if (stepsAllow || persistent) {
        _accept(fix);
        return const GateVerdict.accept(reanchored: true);
      }
    }
    return GateVerdict.reject(reason);
  }

  void _accept(NavFix fix) {
    _lastAccepted = fix;
    _cluster.clear();
  }

  /// A rejected fix joins the cluster when it agrees with the cluster's last
  /// member: within twice the larger accuracy plus what walking at
  /// [maxSpeedMps] covers between them. Otherwise it starts a new cluster.
  void _addToCluster(NavFix fix) {
    if (_cluster.isNotEmpty) {
      final prev = _cluster.last;
      final dtS = fix.time.difference(prev.time).inMicroseconds / 1e6;
      final tol =
          2 * _max(fix.accuracyM, prev.accuracyM) +
          maxSpeedMps * _min(_max(0, dtS), clusterMaxGapS);
      if (navDistanceM(prev.lat, prev.lon, fix.lat, fix.lon) > tol) {
        _cluster.clear();
      }
    }
    _cluster.add(fix);
  }

  /// Walking allowance between two cluster members is capped at 5 s, so a
  /// still phone's scattered jumps 10 s apart never "agree".
  static const double clusterMaxGapS = 5.0;

  static double _max(double a, double b) => a > b ? a : b;
  static double _min(double a, double b) => a < b ? a : b;
}
```

- [ ] **Step 4: run** `cd app && flutter test test/util/navigation/fix_plausibility_gate_test.dart` → `All tests passed!` (16 tests).
- [ ] **Step 5:** `cd app && flutter analyze lib/util/navigation/nav_fix.dart lib/util/navigation/fix_plausibility_gate.dart test/util/navigation/fix_plausibility_gate_test.dart` → `No issues found!`

**Must not change:** tracelet's own native filter stays on (it is the first, cheap layer); the gate is a second layer in Dart.

**References:** main plan T1 evidence; `app/test/fixtures/field/2026-11-21/app_recording.gpx` (the 377 m / 67.9 s and 35 m / 5.0 s steps are points 1 and 9 — verified with a scratch replay: the gate rejects points 1, 2, 9, 10 and re-anchors at 3 and 11); Strava stop pattern measured in this session (Corrections 14, 17).


---

## Task A4: step counter (native + channel + engine)

**Files:**
- Modify `lib/services/power/mountain_motion_channel.dart` (enum, event fields, parsing of `steps` / `baro` / `rot`, two permission methods).
- Modify `lib/services/power/mountain_power_engine.dart` (step bookkeeping and the step rule for still/moving).
- Create `lib/services/power/step_permission_prompt.dart` (the once-per-run dialog).
- Modify `android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt`.
- Modify `ios/Runner/MountainMotionPlugin.swift`.
- Tests: modify `test/services/power/mountain_motion_channel_test.dart` (add a test), create `test/services/power/mountain_power_engine_steps_test.dart`.

**Interfaces:**
- Produces (C-3): `MountainMotionEventKind.steps|baro|rot`; `MountainMotionEvent.stepsTotal`, `.baroRelM`, `.rotationMatrix`, `.headingAccuracyDeg`, `.at`; `MountainMotionChannel.hasStepPermission()` / `requestStepPermission()`; on the engine `int? recentSteps(Duration)`, `double? get stepsPerSecond`, `bool get hasStepCounter`, `int? get stepsTotal`; `Future<void> askStepPermissionOnce(BuildContext, MountainMotionChannel)`.
- Consumes: arb keys `steps_permission_reason` (main plan Step 0), `steps_permission_allow` (Additions for Step 0), `not_now` (exists).
- A6/A8 (other G1 agent) consume `rot` / `baro` events straight from `MountainMotionChannel.events`; the engine ignores both.

**Current code:**
- `mountain_motion_channel.dart:7` `enum MountainMotionEventKind { motionSample, stepWake, battery }`; `:9-23` the event class with four fields; `:76-99` `_onRawEvent` (unknown kinds fall through to `motionSample`).
- `mountain_power_engine.dart:110-142` `ingestMotionEvent`: `stepWake` wakes, `battery` updates the battery, everything else is treated as a motion sample.
- Kotlin plugin: one `SensorEventListener` (`this`) for the accelerometer; `unregisterAccelSafe` calls `sm.unregisterListener(this)` (`:184-189`); no `ActivityAware`.
- Swift plugin: `CMMotionActivityManager` only; `handle` switch at `:57-79`; `stopInternal` at `:111-117`.

**Behaviour (exact):**
- Native emits `{"kind":"steps","total":<int>,"t":<ms since epoch>}`. `total` counts from **0 at registration** (the first event is always `total: 0`, sent right after the sensor is registered, so Dart learns there is a working counter even while the user stands). Android batches with a 2 s report latency.
- Native **only** registers (and only then sends the first `total: 0`) when the permission is granted. Reason: the engine trusts the counter once it has seen one event; an event from a counter that then never counts would freeze stats while walking.
- Dart parsing: `steps` needs a finite non-negative `total`, else the event is dropped. `baro` needs a finite `relM`, else dropped. `rot` needs `m` to be a list of exactly 9 finite numbers, else dropped; `accuracyDeg` negative / non-finite / missing → `headingAccuracyDeg = null`. `at` = `DateTime.fromMillisecondsSinceEpoch(t)` when `t` is a number, else `DateTime.now()`. Unknown kinds still parse as `motionSample` (unchanged).
- Engine, counter offset: if a `total` is **lower** than the previous raw `total` (the native listener was re-registered and restarted at 0), the previous raw total is added to an offset, so `stepsTotal` never goes backwards.
- Engine, windows: `recentSteps(w)` = last total − total of the last sample at or before `now − w` (the first sample if none is that old); never negative. `stepsPerSecond` = steps over the last 30 s ÷ span; span = 30 s when an older sample exists, else `now − first sample`; **null if the span is < 10 s**. Samples older than 5 min are dropped (the newest one older than 5 min is kept as the base).
- Engine, still/moving **with a counter**: moving as soon as `recentSteps(20 s) ≥ 10` (sets the last-moving time to the time of the last step sample that added steps); still when `recentSteps(15 s) == 0` **and** the last-moving time is ≥ 15 s ago — still since `max(last step time, last moving time)`. `motion_sample` events no longer change still/moving when a counter is present (the accelerometer variance woke the app on every table bump, T2). `step_wake` still wakes at once (kept for the existing sleep test; the counter then decides within 15 s).
- Engine, **without** a counter: today's behaviour (motion samples + GPS); A3 tightens the GPS side.
- `baro` and `rot` events: `ingestMotionEvent` returns immediately (no recompute, no callbacks).
- Permission prompt: asked once per app run (a static flag), only on Android API ≥ 29 / iOS when not yet granted, from navigation's `initState` (post-frame). Refusal is final for the run; the app works as today without a counter.

- [ ] **Step 1: write the failing tests.**

Add to `test/services/power/mountain_motion_channel_test.dart` (inside `main()`, after the existing test):

```dart
  test('parses steps, baro and rot events and drops malformed ones', () async {
    final rawEvents = StreamController<Object?>.broadcast();
    addTearDown(rawEvents.close);
    final bridge = MountainMotionChannel(
      methodChannel: const MethodChannel('mountain_motion_parse_test'),
      eventStreamOverride: rawEvents.stream,
      isSupportedPlatformOverride: true,
    );
    addTearDown(bridge.dispose);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('mountain_motion_parse_test'),
          (call) async => true,
        );

    final received = <MountainMotionEvent>[];
    final sub = bridge.events.listen(received.add);
    addTearDown(sub.cancel);
    await bridge.startStepMonitoring(); // starts listening

    final t = DateTime.utc(2026, 11, 21, 9).millisecondsSinceEpoch;
    rawEvents
      ..add(<String, Object?>{'kind': 'steps', 'total': 42, 't': t})
      ..add(<String, Object?>{'kind': 'steps', 'total': double.nan, 't': t})
      ..add(<String, Object?>{'kind': 'steps', 'total': -1, 't': t})
      ..add(<String, Object?>{'kind': 'baro', 'relM': -3.5, 't': t})
      ..add(<String, Object?>{'kind': 'baro', 't': t})
      ..add(<String, Object?>{
        'kind': 'rot',
        'm': <double>[1, 0, 0, 0, 1, 0, 0, 0, 1],
        'accuracyDeg': 12.5,
        't': t,
      })
      ..add(<String, Object?>{
        'kind': 'rot',
        'm': <double>[1, 0, 0, 0, 1, 0, 0, 0, 1],
        'accuracyDeg': -1,
      })
      ..add(<String, Object?>{'kind': 'rot', 'm': <double>[1, 0, 0], 't': t})
      ..add(<String, Object?>{
        'kind': 'rot',
        'm': <double>[1, 0, 0, 0, double.infinity, 0, 0, 0, 1],
        't': t,
      });
    await Future<void>.delayed(Duration.zero);

    expect(received.map((e) => e.kind), [
      MountainMotionEventKind.steps,
      MountainMotionEventKind.baro,
      MountainMotionEventKind.rot,
      MountainMotionEventKind.rot,
    ]);
    expect(received[0].stepsTotal, 42);
    expect(received[0].at, DateTime.fromMillisecondsSinceEpoch(t));
    expect(received[1].baroRelM, -3.5);
    expect(received[2].rotationMatrix, hasLength(9));
    expect(received[2].headingAccuracyDeg, 12.5);
    expect(received[3].headingAccuracyDeg, isNull);
    expect(received[3].at, isNotNull); // no `t` → now
  });

  test('step permission methods map to the native calls', () async {
    const channel = MethodChannel('mountain_motion_perm_test');
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return call.method == 'requestStepPermission';
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    final bridge = MountainMotionChannel(
      methodChannel: channel,
      eventStreamOverride: const Stream<Object?>.empty(),
      isSupportedPlatformOverride: true,
    );
    addTearDown(bridge.dispose);

    expect(await bridge.hasStepPermission(), isFalse);
    expect(await bridge.requestStepPermission(), isTrue);
    expect(calls, ['hasStepPermission', 'requestStepPermission']);
  });
```

Create `test/services/power/mountain_power_engine_steps_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/services/power/mountain_motion_channel.dart';
import 'package:wanderer/services/power/mountain_power_engine.dart';

MountainMotionEvent _steps(int total, DateTime at) => MountainMotionEvent(
  kind: MountainMotionEventKind.steps,
  stepsTotal: total,
  at: at,
);

void main() {
  final t0 = DateTime.utc(2026, 11, 21, 9);

  test('no step events: counter getters are null/false', () {
    final engine = MountainPowerEngine(clock: () => t0);
    addTearDown(engine.dispose);
    expect(engine.hasStepCounter, isFalse);
    expect(engine.recentSteps(const Duration(seconds: 20)), isNull);
    expect(engine.stepsPerSecond, isNull);
    expect(engine.stepsTotal, isNull);
  });

  test('windows, cadence and counter restart offset', () {
    var now = t0;
    final engine = MountainPowerEngine(clock: () => now);
    addTearDown(engine.dispose);

    // 3 steps every 2 s for 30 s (1.5 steps/s).
    for (var s = 0; s <= 30; s += 2) {
      now = t0.add(Duration(seconds: s));
      engine.ingestMotionEvent(_steps(s ~/ 2 * 3, now));
    }
    expect(engine.hasStepCounter, isTrue);
    expect(engine.stepsTotal, 45);
    expect(engine.recentSteps(const Duration(seconds: 10)), 15);
    expect(engine.stepsPerSecond, closeTo(1.5, 1e-9));

    // Native listener restarted: raw totals start again at 0.
    now = t0.add(const Duration(seconds: 31));
    engine.ingestMotionEvent(_steps(0, now));
    engine.ingestMotionEvent(_steps(4, now));
    expect(engine.stepsTotal, 49);
    expect(engine.recentSteps(const Duration(seconds: 1)), greaterThanOrEqualTo(4));
  });

  test('cadence is null over a span shorter than 10 s', () {
    var now = t0;
    final engine = MountainPowerEngine(clock: () => now);
    addTearDown(engine.dispose);
    engine.ingestMotionEvent(_steps(0, now));
    now = t0.add(const Duration(seconds: 5));
    engine.ingestMotionEvent(_steps(8, now));
    expect(engine.stepsPerSecond, isNull);
    now = t0.add(const Duration(seconds: 10));
    expect(engine.stepsPerSecond, closeTo(0.8, 1e-9));
  });

  test('with a counter: frozen exactly 15 s after the last step, '
      'GPS speed and motion samples do not unfreeze, 10 steps do', () {
    var now = t0;
    final engine = MountainPowerEngine(clock: () => now);
    addTearDown(engine.dispose);
    for (var s = 0; s <= 30; s += 2) {
      now = t0.add(Duration(seconds: s));
      engine.ingestMotionEvent(_steps(s ~/ 2 * 3, now));
    }
    expect(engine.isStatsFrozen, isFalse);

    now = t0.add(const Duration(seconds: 44));
    engine.evaluateTick();
    expect(engine.isStatsFrozen, isFalse);
    now = t0.add(const Duration(seconds: 45));
    engine.evaluateTick();
    expect(engine.isStatsFrozen, isTrue);

    // Multipath: fast "moving" GPS fix and a table bump.
    now = t0.add(const Duration(seconds: 50));
    engine.ingestGpsFix(lat: 47.0, lon: 9.0, speedMps: 1.5, accuracyM: 5);
    engine.ingestMotionEvent(
      const MountainMotionEvent(
        kind: MountainMotionEventKind.motionSample,
        stepBandVariance: 0.9,
        isMovingHardware: true,
      ),
    );
    expect(engine.isStatsFrozen, isTrue);

    // 12 steps arrive in one batch → moving at once.
    now = t0.add(const Duration(seconds: 60));
    engine.ingestMotionEvent(_steps(57, now));
    expect(engine.isStatsFrozen, isFalse);
    expect(engine.state, MountainPowerState.movingActive);
  });

  test('baro and rot events are ignored by the engine', () {
    var now = t0;
    final states = <MountainPowerState>[];
    final engine = MountainPowerEngine(clock: () => now, onStateChanged: states.add);
    addTearDown(engine.dispose);
    engine.ingestMotionEvent(
      MountainMotionEvent(kind: MountainMotionEventKind.baro, baroRelM: 2, at: now),
    );
    engine.ingestMotionEvent(
      MountainMotionEvent(
        kind: MountainMotionEventKind.rot,
        rotationMatrix: const [1, 0, 0, 0, 1, 0, 0, 0, 1],
        at: now,
      ),
    );
    now = t0.add(const Duration(minutes: 5));
    engine.evaluateTick();
    expect(states, isEmpty);
    expect(engine.hasStepCounter, isFalse);
  });
}
```

- [ ] **Step 2: run** `cd app && flutter test test/services/power/mountain_motion_channel_test.dart test/services/power/mountain_power_engine_steps_test.dart` → compile errors (`stepsTotal`, `MountainMotionEventKind.steps`, `hasStepPermission`, `recentSteps` … are not defined).

- [ ] **Step 3a: channel.** In `mountain_motion_channel.dart` replace `:7-23` (enum + event class) with:

```dart
enum MountainMotionEventKind { motionSample, stepWake, battery, steps, baro, rot }

class MountainMotionEvent {
  const MountainMotionEvent({
    required this.kind,
    this.stepBandVariance = 0.0,
    this.isMovingHardware = true,
    this.batteryPercent,
    this.osLowPowerMode,
    this.stepsTotal,
    this.baroRelM,
    this.rotationMatrix,
    this.headingAccuracyDeg,
    this.at,
  });

  final MountainMotionEventKind kind;
  final double stepBandVariance;
  final bool isMovingHardware;
  final int? batteryPercent;
  final bool? osLowPowerMode;

  /// `steps`: steps since the native stream started (0 at registration).
  final int? stepsTotal;

  /// `baro`: metres relative to the barometer stream start (A8).
  final double? baroRelM;

  /// `rot`: 9 values, row-major device→world rotation (world = X east,
  /// Y true north, Z up) (A6, contract C-3).
  final List<double>? rotationMatrix;

  /// `rot`: heading accuracy in degrees; null when unknown (native −1).
  final double? headingAccuracyDeg;

  /// Sample time from the native `t` (ms since epoch); receive time when
  /// absent. Null only for the legacy kinds.
  final DateTime? at;
}
```

Replace `_onRawEvent` (`:76-99`) with:

```dart
  void _onRawEvent(Object? raw) {
    if (_disposed || _controller.isClosed || raw is! Map) return;
    final event = parseRawEvent(raw, DateTime.now());
    if (event != null) _controller.add(event);
  }

  /// Pure parser for one native event map; null = malformed, dropped.
  @visibleForTesting
  static MountainMotionEvent? parseRawEvent(Map<Object?, Object?> raw, DateTime now) {
    final kindStr = raw['kind']?.toString() ?? 'motion_sample';
    final tRaw = raw['t'];
    final at = tRaw is num && tRaw.isFinite
        ? DateTime.fromMillisecondsSinceEpoch(tRaw.toInt())
        : now;
    switch (kindStr) {
      case 'steps':
        final total = raw['total'];
        if (total is! num || !total.isFinite || total < 0) return null;
        return MountainMotionEvent(
          kind: MountainMotionEventKind.steps,
          stepsTotal: total.toInt(),
          at: at,
        );
      case 'baro':
        final rel = raw['relM'];
        if (rel is! num || !rel.isFinite) return null;
        return MountainMotionEvent(
          kind: MountainMotionEventKind.baro,
          baroRelM: rel.toDouble(),
          at: at,
        );
      case 'rot':
        final m = raw['m'];
        if (m is! List || m.length != 9) return null;
        final values = <double>[];
        for (final v in m) {
          if (v is! num || !v.isFinite) return null;
          values.add(v.toDouble());
        }
        final accRaw = raw['accuracyDeg'];
        final acc = accRaw is num && accRaw.isFinite && accRaw >= 0
            ? accRaw.toDouble()
            : null;
        return MountainMotionEvent(
          kind: MountainMotionEventKind.rot,
          rotationMatrix: List<double>.unmodifiable(values),
          headingAccuracyDeg: acc,
          at: at,
        );
    }
    final kind = switch (kindStr) {
      'step_wake' => MountainMotionEventKind.stepWake,
      'battery' => MountainMotionEventKind.battery,
      _ => MountainMotionEventKind.motionSample,
    };
    final variance = (raw['stepBandVariance'] as num?)?.toDouble() ?? 0.0;
    return MountainMotionEvent(
      kind: kind,
      stepBandVariance: variance.isFinite ? variance : 0.0,
      isMovingHardware: raw['isMovingHardware'] == true,
      batteryPercent: (raw['batteryPercent'] as num?)?.toInt(),
      osLowPowerMode: raw['osLowPowerMode'] as bool?,
    );
  }
```

Change the foundation import at `:4` to `import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;`. Add after `armStationaryWakeTrigger()`:

```dart
  /// Android: ACTIVITY_RECOGNITION granted (always true below API 29).
  /// iOS: Motion & Fitness authorized. False on any error.
  Future<bool> hasStepPermission() => _invokeBool('hasStepPermission');

  /// Shows the system prompt when the OS still allows it. Resolves to the
  /// granted state. False on any error.
  Future<bool> requestStepPermission() => _invokeBool(
    'requestStepPermission',
    timeout: const Duration(minutes: 5), // the user reads the dialog
  );

  Future<bool> _invokeBool(
    String method, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    if (!_isSupported || _disposed) return false;
    try {
      final ok = await _methodChannel.invokeMethod<bool>(method).timeout(timeout);
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }
```

- [ ] **Step 3b: engine (step bookkeeping).** In `mountain_power_engine.dart` add the imports `import 'dart:collection';` and `import 'dart:math' as math;`, and this private class above `MountainPowerEngine`:

```dart
class _StepSample {
  const _StepSample(this.at, this.total);
  final DateTime at;
  final int total; // offset-corrected, never decreasing
}
```

Add to the class (after `_disposed`):

```dart
  // ---- Step counter (A4) ----------------------------------------------------

  /// No steps for this long (and no other movement) = standing.
  static const Duration stepStillWindow = Duration(seconds: 15);

  /// This many steps within [stepMoveWindow] = walking. 10 in 20 s, not 15:
  /// slow uphill walking is ≈ 0.7 steps/s (Correction 18).
  static const Duration stepMoveWindow = Duration(seconds: 20);
  static const int stepMoveMinSteps = 10;

  /// Cadence window, and the shortest span a cadence is computed over.
  static const Duration cadenceWindow = Duration(seconds: 30);
  static const Duration cadenceMinSpan = Duration(seconds: 10);

  /// Samples older than this are dropped (the newest older one stays as base).
  static const Duration stepRetention = Duration(minutes: 5);

  final ListQueue<_StepSample> _stepSamples = ListQueue<_StepSample>();
  bool _stepCounterSeen = false;
  int _stepOffset = 0;
  int? _lastRawStepTotal;
  DateTime? _lastStepAt;

  /// True once a `steps` event arrived (native only sends one with permission).
  bool get hasStepCounter => _stepCounterSeen;

  int? get stepsTotal => _stepCounterSeen && _stepSamples.isNotEmpty
      ? _stepSamples.last.total
      : null;

  int? recentSteps(Duration window) =>
      hasStepCounter ? _stepsIn(window, _clock()) : null;

  double? get stepsPerSecond => hasStepCounter ? _cadenceAt(_clock()) : null;

  void _ingestSteps(MountainMotionEvent event, DateTime now) {
    final raw = event.stepsTotal;
    if (raw == null || raw < 0) return;
    final lastRaw = _lastRawStepTotal;
    if (lastRaw != null && raw < lastRaw) _stepOffset += lastRaw;
    _lastRawStepTotal = raw;
    final total = raw + _stepOffset;
    final prev = _stepSamples.isEmpty ? null : _stepSamples.last;
    var at = event.at ?? now;
    if (prev != null && at.isBefore(prev.at)) at = prev.at; // out of order
    if (prev != null && total > prev.total) _lastStepAt = at;
    _stepSamples.addLast(_StepSample(at, total));
    _stepCounterSeen = true;
    while (_stepSamples.length > 1 &&
        now.difference(_stepSamples.elementAt(1).at) > stepRetention) {
      _stepSamples.removeFirst();
    }
  }

  int _stepsIn(Duration window, DateTime now) {
    if (_stepSamples.isEmpty) return 0;
    final from = now.subtract(window);
    var base = _stepSamples.first.total;
    for (final s in _stepSamples) {
      if (s.at.isAfter(from)) break;
      base = s.total;
    }
    return math.max(0, _stepSamples.last.total - base);
  }

  double? _cadenceAt(DateTime now) {
    if (_stepSamples.isEmpty) return null;
    final from = now.subtract(cadenceWindow);
    var base = _stepSamples.first;
    for (final s in _stepSamples) {
      if (s.at.isAfter(from)) break;
      base = s;
    }
    final span = base.at.isBefore(from) ? cadenceWindow : now.difference(base.at);
    if (span < cadenceMinSpan) return null;
    final steps = math.max(0, _stepSamples.last.total - base.total);
    return steps / (span.inMilliseconds / 1000.0);
  }

  /// With a counter the legs decide: moving on ≥ 10 steps in 20 s, still
  /// once 15 s passed with no step and no other movement.
  void _applyStepRule(DateTime now) {
    if (!hasStepCounter || _sosActive) return;
    if (_stepsIn(stepMoveWindow, now) >= stepMoveMinSteps) {
      final at = _lastStepAt ?? now;
      final lm = _lastMovingAt;
      _lastMovingAt = lm == null || at.isAfter(lm) ? at : lm;
      _stillSince = null;
      _stillAnchorPos = null;
      return;
    }
    if (_stillSince != null || _stepsIn(stepStillWindow, now) != 0) return;
    final lm = _lastMovingAt;
    if (lm != null && now.difference(lm) < stepStillWindow) return;
    final ls = _lastStepAt;
    _stillSince = switch ((ls, lm)) {
      (null, null) => now,
      (final DateTime a, null) => a,
      (null, final DateTime b) => b,
      (final DateTime a, final DateTime b) => a.isAfter(b) ? a : b,
    };
  }
```

Replace `ingestMotionEvent` (`:110-142`) with:

```dart
  void ingestMotionEvent(MountainMotionEvent event) {
    if (_disposed) return;
    final now = _clock();
    switch (event.kind) {
      case MountainMotionEventKind.baro:
      case MountainMotionEventKind.rot:
        return; // A6/A8 read these from the channel; not a power input.
      case MountainMotionEventKind.steps:
        _ingestSteps(event, now);
        _recompute(now: now);
        return;
      case MountainMotionEventKind.battery:
        final pct = event.batteryPercent;
        if (pct != null) {
          ingestBatterySnapshot(
            MountainBatterySnapshot(
              batteryPercent: pct,
              osLowPowerMode: event.osLowPowerMode ?? false,
            ),
          );
        }
        return;
      case MountainMotionEventKind.stepWake:
        _hardwareMoving = true;
        _lastMovingAt = now;
        _stillSince = null;
        _stillAnchorPos = null;
        _recompute(now: now);
        return;
      case MountainMotionEventKind.motionSample:
        _hardwareMoving = event.isMovingHardware;
        if (hasStepCounter) {
          _recompute(now: now); // the counter decides still/moving
          return;
        }
        if (event.isMovingHardware) {
          _lastMovingAt = now;
          _stillSince = null;
          _stillAnchorPos = null;
        } else {
          _stillSince ??= _lastMovingAt ?? now;
        }
        _recompute(now: now);
    }
  }
```

In `ingestGpsFix`, right after `final now = _clock();`, add `if (hasStepCounter) { _recompute(now: now); return; }` (GPS no longer decides still/moving when the legs are counted; A3 replaces this whole method and keeps that rule). In `_recompute`, add `_applyStepRule(ts);` as the first statement after `final ts = now ?? _clock();`.

- [ ] **Step 3c: permission prompt.** Create `lib/services/power/step_permission_prompt.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/services/power/mountain_motion_channel.dart';

bool _askedThisRun = false;

/// Asks for the step-counter permission once per app run, with a short
/// reason first. Safe to call on every navigation start. Always ends by
/// (re)starting step monitoring so a fresh grant registers the counter.
Future<void> askStepPermissionOnce(
  BuildContext context,
  MountainMotionChannel channel,
) async {
  if (!channel.isSupported) return;
  if (await channel.hasStepPermission()) {
    await channel.startStepMonitoring();
    return;
  }
  if (_askedThisRun || !context.mounted) return;
  _askedThisRun = true;
  final l = AppLocalizations.of(context)!;
  final allow = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(l.steps_permission_reason),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l.not_now),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l.steps_permission_allow),
        ),
      ],
    ),
  );
  if (allow != true) return;
  if (await channel.requestStepPermission()) {
    await channel.startStepMonitoring();
  }
}

/// Test hook: forget that the prompt was shown.
@visibleForTesting
void resetStepPermissionPromptForTest() => _askedThisRun = false;
```

(Check the import path of `AppLocalizations` against any screen in `lib/routes/` — the generated file is `lib/i18n/app_localizations.dart`; if the project uses `flutter_gen`, use that import instead.)

- [ ] **Step 3d: Android.** In `MountainMotionPlugin.kt`:

Imports to add: `android.Manifest`, `android.app.Activity`, `android.content.pm.PackageManager`, `android.os.Build`, `io.flutter.embedding.engine.plugins.activity.ActivityAware`, `io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding`, `io.flutter.plugin.common.PluginRegistry`.

Class header: add `ActivityAware,` and `PluginRegistry.RequestPermissionsResultListener,` to the implemented interfaces. Update the KDoc (`:21-28`): the plugin now also uses `TYPE_STEP_COUNTER`, which needs `ACTIVITY_RECOGNITION` on API 29+.

Fields (after `significantMotionSensor`):

```kotlin
    private var stepCounterSensor: Sensor? = null
    private var stepRegistered = false
    private var stepBaseline = -1L
    private var activity: Activity? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    /** Own listener object: `unregisterListener(this)` (accelerometer) must
     *  never stop the step counter (Correction 10). */
    private val stepListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent?) {
            if (event?.sensor?.type != Sensor.TYPE_STEP_COUNTER || event.values.isEmpty()) return
            val raw = event.values[0].toLong()
            if (stepBaseline < 0) stepBaseline = raw
            val total = (raw - stepBaseline).coerceAtLeast(0L)
            // event.timestamp is elapsedRealtimeNanos of the (batched) sample.
            val ageMs = (SystemClock.elapsedRealtimeNanos() - event.timestamp) / 1_000_000L
            val t = System.currentTimeMillis() - ageMs.coerceAtLeast(0L)
            emitOnMain(mapOf("kind" to "steps", "total" to total, "t" to t))
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
    }
```

In `onAttachedToEngine`, after the `significantMotionSensor` line: `stepCounterSensor = sm?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)`.

ActivityAware + permission callbacks (after `onCancel`):

```kotlin
    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        activityBinding = binding
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding = null
        activity = null
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != STEP_PERMISSION_REQUEST_CODE) return false
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingPermissionResult?.success(granted)
        pendingPermissionResult = null
        return true
    }

    private fun hasStepPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
        val ctx = appContext ?: return false
        return ctx.checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun requestStepPermission(result: MethodChannel.Result) {
        if (hasStepPermission()) {
            result.success(true)
            return
        }
        val act = activity
        if (act == null || pendingPermissionResult != null ||
            Build.VERSION.SDK_INT < Build.VERSION_CODES.Q
        ) {
            result.success(false)
            return
        }
        pendingPermissionResult = result
        act.requestPermissions(
            arrayOf(Manifest.permission.ACTIVITY_RECOGNITION),
            STEP_PERMISSION_REQUEST_CODE,
        )
    }

    /** Registers TYPE_STEP_COUNTER once; first event is a synthetic total 0. */
    private fun ensureStepCounterRegistered() {
        if (stepRegistered || !hasStepPermission()) return
        val sm = sensorManager ?: return
        val sensor = stepCounterSensor ?: return
        stepBaseline = -1L
        stepRegistered = sm.registerListener(
            stepListener,
            sensor,
            SensorManager.SENSOR_DELAY_NORMAL,
            STEP_REPORT_LATENCY_US,
        )
        if (stepRegistered) {
            emitOnMain(mapOf("kind" to "steps", "total" to 0L, "t" to System.currentTimeMillis()))
        }
    }

    private fun stopStepCounter() {
        if (stepRegistered) {
            runCatching { sensorManager?.unregisterListener(stepListener) }
            stepRegistered = false
        }
        stepBaseline = -1L
    }
```

`onMethodCall`: add two cases before `else`:

```kotlin
            "hasStepPermission" -> result.success(hasStepPermission())
            "requestStepPermission" -> requestStepPermission(result)
```

Call `ensureStepCounterRegistered()` as the **first line** of `startStepMonitoringInternal()` (`:128`) and of `armStationaryWakeInternal()` (`:145`) — the counter stays on during sleep (it is a batched low-power sensor and is what wakes the app reliably); the accelerometer logic below it is unchanged (it is the fallback for phones without a counter). In `stopAllInternal()` add `stopStepCounter()` after `cancelSignificantMotionSafe(sm)` (outside the `if (sm != null)` is fine: it null-checks itself). Companion: `private const val STEP_REPORT_LATENCY_US = 2_000_000 // 2 s FIFO: the step rule needs fresh counts` and `private const val STEP_PERMISSION_REQUEST_CODE = 0x5717`.

Note: `emitOnMain` takes `Map<String, Any>`; `total` is a `Long`, which the standard codec sends as a Dart `int`.

- [ ] **Step 3e: iOS.** In `MountainMotionPlugin.swift`:

Fields (after `activityManager`):

```swift
  private let pedometer = CMPedometer()
  private var pedometerRunning = false
```

`handle` — add before `default:`:

```swift
    case "hasStepPermission":
      result(CMPedometer.isStepCountingAvailable() &&
             CMPedometer.authorizationStatus() == .authorized)

    case "requestStepPermission":
      requestStepPermission(result)
```

and add `ensurePedometerStarted()` as the first line of both the `"startStepMonitoring"` and `"armStationaryWakeTrigger"` cases.

New methods (after `ensureActivityUpdatesStarted`):

```swift
  /// A one-off query is what shows the Motion & Fitness prompt.
  private func requestStepPermission(_ result: @escaping FlutterResult) {
    guard CMPedometer.isStepCountingAvailable() else {
      result(false)
      return
    }
    switch CMPedometer.authorizationStatus() {
    case .authorized:
      result(true)
    case .notDetermined:
      let now = Date()
      pedometer.queryPedometerData(from: now.addingTimeInterval(-60), to: now) { _, _ in
        DispatchQueue.main.async {
          result(CMPedometer.authorizationStatus() == .authorized)
        }
      }
    default:
      result(false) // denied / restricted: only Settings can change it
    }
  }

  /// Starts live step counting. Only when authorized, so the synthetic
  /// `total: 0` is never sent for a counter that will never count.
  private func ensurePedometerStarted() {
    guard !pedometerRunning,
          CMPedometer.isStepCountingAvailable(),
          CMPedometer.authorizationStatus() == .authorized else { return }
    pedometerRunning = true
    let start = Date()
    emitOnMain([
      "kind": "steps",
      "total": 0,
      "t": Int64(start.timeIntervalSince1970 * 1000),
    ])
    pedometer.startUpdates(from: start) { [weak self] data, error in
      guard let self = self, error == nil, let data = data else { return }
      self.emitOnMain([
        "kind": "steps",
        "total": data.numberOfSteps.intValue,
        "t": Int64(data.endDate.timeIntervalSince1970 * 1000),
      ])
    }
  }
```

In `stopInternal()` add:

```swift
    if pedometerRunning {
      pedometer.stopUpdates()
      pedometerRunning = false
    }
```

Note: `startUpdates(from:)` delivers cumulative steps since `start`, which matches the "0 at registration" contract; a restart (stop → start) begins at 0 again and the Dart offset handles it.

- [ ] **Step 4: run** `cd app && flutter test test/services/power/mountain_motion_channel_test.dart test/services/power/mountain_power_engine_steps_test.dart test/services/power/mountain_power_engine_test.dart` → `All tests passed!`
- [ ] **Step 5:** `cd app && flutter analyze lib/services/power/mountain_motion_channel.dart lib/services/power/mountain_power_engine.dart lib/services/power/step_permission_prompt.dart test/services/power/mountain_motion_channel_test.dart test/services/power/mountain_power_engine_steps_test.dart` → `No issues found!`
- [ ] **Step 6 (native compile, no device needed):** `cd app/android && ./gradlew :app:compileDebugKotlin` → `BUILD SUCCESSFUL`. iOS: open `ios/Runner.xcworkspace` in Xcode and build the Runner target for a simulator (no `pod install` — no pod changed) → `Build Succeeded`.

**Must not change:** the accelerometer `motion_sample` / `step_wake` events and their thresholds (phones without a counter rely on them); the battery path; tracelet's `disableMotionActivityUpdates: true`.

**References:** Android `Sensor.TYPE_STEP_COUNTER` (cumulative since boot, `float`, needs `ACTIVITY_RECOGNITION` on API 29+; batching via `registerListener(…, maxReportLatencyUs)`); `SensorEvent.timestamp` is in the `elapsedRealtimeNanos` base; iOS `CMPedometer.startUpdates(from:withHandler:)` (cumulative since `from`), `CMPedometer.authorizationStatus()`; Flutter `ActivityAware` / `PluginRegistry.RequestPermissionsResultListener`. Main plan DF-1, DF-8.

---

## Task A7: step-aided Kalman filter

**Files:**
- Create `lib/util/navigation/step_kalman_filter.dart` (contract C-4 plus `isInitialized` and `learnStride`).
- Test: create `test/util/navigation/step_kalman_filter_test.dart`.

**Interfaces:**
- Produces: `MotionMode`, `StepKalmanFilter` (C-4).
- Consumes: `NavFix`, `FilteredFix`, `LocalFrame`, `navDistanceM` (A1).

**Current code:** none (new file).

**The maths (what the code does):**
- State `x = [e, n, vₑ, vₙ]` in metres / m·s⁻¹ in a local east/north frame anchored at the first accepted fix (`LocalFrame`, error < 0.1 % within 20 km). Covariance `P` (4×4).
- **Predict** over `dt` (fix time − state time; never negative; nothing happens for `dt ≤ 0`):
  - walking / vehicle: constant velocity `x ← F x`, `F = [[I, dt·I], [0, I]]`, `P ← F P Fᵀ + Q` with white-noise acceleration `Q` per axis `q·[[dt³/3, dt²/2], [dt²/2, dt]]`; `q = 0.2 m²/s³` walking, `3.0` vehicle.
  - still (zero-velocity update, "ZUPT"): `vₑ = vₙ = 0` with zero variance, position variance grows only by `0.05 m²/s × dt`. This is what holds the dot while you sit.
  - **velocity forget:** 30 s after the last accepted update, velocity is set to 0 with σ = 1.5 m/s (the direction of travel is unknown after a long gap; the position must not keep running).
- **Update** with fix `z = [e, n]`: `R = σ²·I`, `σ = max(accuracy, 4 m)`, ×4 for the first fix after a tier change. Innovation `y = z − Hx`, `S = HPHᵀ + R`, Mahalanobis `d² = yᵀ S⁻¹ y`. **`d² > 9.21`** (χ², 2 dof, 99 %) → the fix is rejected (returns null). Otherwise first a **speed pseudo-measurement** (walking only, when the cadence is known): `|v| = cadence × stride` with σ = 0.3 m/s, linearised `H = [0, 0, vₑ/|v|, vₙ/|v|]`, skipped below |v| = 0.3 m/s; then the position update with gain `K = PHᵀS⁻¹`; `P` uses the Joseph form `(I−KH)P(I−KH)ᵀ + KRKᵀ` and is symmetrised, so it stays positive semi-definite.
- **Re-initialisation:** fixes rejected by the innovation test that agree with each other (each within `2·max(acc) + 17.5 m` of the previous one) re-initialise the filter on the latest one: after **3** while walking / vehicle (tunnel exit, wrong anchor), after **5 spanning ≥ 120 s** while still (a sitting phone's jumps must never move the dot). A non-finite / singular `S` also re-initialises.
- **Output:** `accuracyM = max(3, sqrt((Pₑₑ + Pₙₙ)/2))`; `speedMps = |v|` (0 when still); `courseDeg = atan2(vₑ, vₙ)` in [0, 360) only when |v| ≥ 0.5 m/s; `altitudeM` = last finite GPS altitude seen (A8 overrides it later).
- **Stride learning** (`learnStride`, called by the pipeline, A2): a sample = GPS distance ÷ steps over a window of ≥ 60 s and ≥ 50 steps; samples outside 0.3–1.3 m are GPS noise and ignored; the sample is clamped to 0.45–1.0 m and smoothed `stride ← 0.9·stride + 0.1·sample`. Default 0.72 m.

**Constants and why** (measured on seeded prototypes in this session, Correction 16): `qWalking 0.2` (0.5 → straight-walk RMS 4.5 m, 0.2 → 4.1 m; lower over-smooths switchbacks); `qVehicle 3.0` (cable car at 5 m/s with σ 6 m noise: max error 13.8 m, 0 rejects); `qStillPosition 0.05` (still σ 6 m + a 60–400 m jump every 30 s for 10 min: the output moves ≤ 3.3 m after the first minute, all 24 jumps rejected); `minFixSigmaM 4` (phones report 3 m when they are not that good); tier factor 4 (the first fix after a provider change is the coldest); speed σ 0.3 m/s (cadence × stride is good to ≈ 25 % of walking speed).

**Edge cases (explicit):** invalid fix → null and no state change; `predict` before the first fix → null; a fix older than the state (`dt < 0`) is still folded in without propagating (the gate has already rejected out-of-order fixes, so this only happens within the same second); `mode` may change between calls (the pipeline passes the engine's current mode every time).

- [ ] **Step 1: write the failing test** `test/util/navigation/step_kalman_filter_test.dart`:

```dart
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/navigation/nav_fix.dart';
import 'package:wanderer/util/navigation/step_kalman_filter.dart';

final _frame = LocalFrame(47.0, 9.0);
final _t0 = DateTime.utc(2026, 11, 21, 10);

NavFix _fix(double e, double n, int s, double acc) => NavFix(
  lat: _frame.lat(n),
  lon: _frame.lon(e),
  accuracyM: acc,
  time: _t0.add(Duration(seconds: s)),
);

/// Box–Muller; seeded so every run is identical.
double _gauss(math.Random r) {
  final u1 = r.nextDouble().clamp(1e-12, 1.0);
  final u2 = r.nextDouble();
  return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
}

double _distTo(FilteredFix f, double e, double n) =>
    navDistanceM(_frame.lat(n), _frame.lon(e), f.lat, f.lon);

void main() {
  test('predict is null before the first fix; first fix initialises', () {
    final k = StepKalmanFilter();
    expect(k.predict(_t0, mode: MotionMode.walking), isNull);
    expect(k.isInitialized, isFalse);
    final out = k.update(_fix(0, 0, 0, 5), mode: MotionMode.still)!;
    expect(k.isInitialized, isTrue);
    expect(out.stationary, isTrue);
    expect(out.speedMps, 0);
    expect(out.courseDeg, isNull);
    expect(out.accuracyM, closeTo(5, 1e-9));
  });

  test('invalid fix returns null and leaves the state alone', () {
    final k = StepKalmanFilter();
    expect(
      k.update(
        NavFix(lat: double.nan, lon: 9.0, accuracyM: 5, time: _t0),
        mode: MotionMode.walking,
      ),
      isNull,
    );
    expect(k.isInitialized, isFalse);
  });

  test('still: jitter and 60–400 m jumps every 30 s move the output < 5 m '
      'after the first minute (seed 42)', () {
    final r = math.Random(42);
    final k = StepKalmanFilter();
    k.update(_fix(0, 0, 0, 9), mode: MotionMode.still);
    FilteredFix? ref;
    var maxMove = 0.0;
    var maxFromTruth = 0.0;
    var rejected = 0;
    for (var s = 1; s <= 600; s++) {
      var e = 6 * _gauss(r), n = 6 * _gauss(r);
      if (s % 30 == 0) {
        final ang = r.nextDouble() * 2 * math.pi;
        final d = 60 + r.nextDouble() * 340;
        e = d * math.sin(ang);
        n = d * math.cos(ang);
      }
      if (s == 200 || s == 201 || s == 400 || s == 401) {
        e = 300;
        n = 0;
      }
      final out = k.update(_fix(e, n, s, 9), mode: MotionMode.still);
      if (out == null) {
        rejected++;
        continue;
      }
      if (s == 61) ref = out;
      if (s > 61) {
        maxMove = math.max(maxMove, navDistanceM(ref!.lat, ref.lon, out.lat, out.lon));
      }
      maxFromTruth = math.max(maxFromTruth, _distTo(out, 0, 0));
    }
    expect(maxMove, lessThan(5.0)); // measured 3.29 m
    expect(maxFromTruth, lessThan(6.0)); // measured 4.66 m
    expect(rejected, greaterThanOrEqualTo(20)); // measured 24
  });

  test('straight walk at 1.2 m/s with σ = 8 m noise: RMS < 4.5 m (seed 7)', () {
    final r = math.Random(7);
    final k = StepKalmanFilter();
    var se = 0.0;
    var count = 0;
    for (var s = 0; s <= 600; s++) {
      final te = 1.2 * s;
      final out = k.update(
        _fix(te + 8 * _gauss(r), 8 * _gauss(r), s, 8),
        mode: MotionMode.walking,
        stepsPerSecond: 1.2 / 0.72,
      );
      if (s < 30 || out == null) continue;
      final d = _distTo(out, te, 0);
      se += d * d;
      count++;
    }
    expect(count, greaterThan(500));
    expect(math.sqrt(se / count), lessThan(4.5)); // measured 4.12 m
  });

  test('tunnel: after a 20 s gap the position is 400 m off; the filter '
      're-initialises on the 3rd agreeing fix (seed 3)', () {
    final r = math.Random(3);
    final k = StepKalmanFilter();
    for (var s = 0; s <= 120; s++) {
      k.update(
        _fix(1.2 * s + 5 * _gauss(r), 5 * _gauss(r), s, 6),
        mode: MotionMode.walking,
        stepsPerSecond: 1.67,
      );
    }
    final results = <FilteredFix?>[];
    for (var i = 0; i < 4; i++) {
      final s = 140 + i;
      results.add(
        k.update(
          _fix(1.2 * s + 5 * _gauss(r), 400 + 5 * _gauss(r), s, 6),
          mode: MotionMode.walking,
          stepsPerSecond: 1.67,
        ),
      );
    }
    expect(results[0], isNull);
    expect(results[1], isNull);
    expect(results[2], isNotNull);
    expect(_distTo(results[2]!, 1.2 * 142, 400), lessThan(10)); // measured 4.3 m
    expect(_distTo(results[3]!, 1.2 * 143, 400), lessThan(10));
  });

  test('cable car at 5 m/s in vehicle mode: max error < 20 m, nothing '
      'rejected (seed 11)', () {
    final r = math.Random(11);
    final k = StepKalmanFilter();
    var maxErr = 0.0;
    var rejected = 0;
    for (var s = 0; s <= 300; s++) {
      final out = k.update(
        _fix(5.0 * s + 6 * _gauss(r), 6 * _gauss(r), s, 8),
        mode: MotionMode.vehicle,
        stepsPerSecond: 0,
      );
      if (out == null) {
        rejected++;
        continue;
      }
      if (s > 20) maxErr = math.max(maxErr, _distTo(out, 5.0 * s, 0));
    }
    expect(rejected, 0);
    expect(maxErr, lessThan(20)); // measured 13.8 m
  });

  test('course while walking east; velocity forgotten 30 s after the last fix '
      '(seed 5)', () {
    final r = math.Random(5);
    final k = StepKalmanFilter();
    FilteredFix? last;
    for (var s = 0; s <= 60; s++) {
      last = k.update(
            _fix(1.2 * s + 3 * _gauss(r), 3 * _gauss(r), s, 5),
            mode: MotionMode.walking,
            stepsPerSecond: 1.2 / 0.72,
          ) ??
          last;
    }
    expect(last!.courseDeg, closeTo(90, 25)); // measured 76.7°
    expect(last.speedMps, closeTo(1.2, 0.3));

    final at95 = k.predict(_t0.add(const Duration(seconds: 95)), mode: MotionMode.walking)!;
    final at150 = k.predict(_t0.add(const Duration(seconds: 150)), mode: MotionMode.walking)!;
    expect(at95.speedMps, 0);
    expect(at95.courseDeg, isNull);
    // The position stopped running once the velocity was forgotten.
    expect(navDistanceM(at95.lat, at95.lon, at150.lat, at150.lon), lessThan(0.01));
    expect(_frame.east(at150.lon), lessThan(1.2 * 60 + 50));
    expect(at150.accuracyM, greaterThan(last.accuracyM));
  });

  test('afterTierChange: a 25 m step is rejected normally, accepted after a '
      'tier change but only partly applied', () {
    StepKalmanFilter settled() {
      final k = StepKalmanFilter();
      for (var s = 0; s <= 10; s++) {
        k.update(_fix(0, 0, s, 5), mode: MotionMode.walking);
      }
      return k;
    }

    expect(settled().update(_fix(25, 0, 11, 5), mode: MotionMode.walking), isNull);
    final out = settled().update(
      _fix(25, 0, 11, 5),
      mode: MotionMode.walking,
      afterTierChange: true,
    )!;
    expect(_frame.east(out.lon), inInclusiveRange(0.5, 10)); // measured 3.0 m
  });

  test('reset forgets everything', () {
    final k = StepKalmanFilter();
    k.update(_fix(0, 0, 0, 5), mode: MotionMode.walking);
    k.reset();
    expect(k.isInitialized, isFalse);
    expect(k.predict(_t0, mode: MotionMode.walking), isNull);
    final out = k.update(_fix(500, 0, 1, 5), mode: MotionMode.walking)!;
    expect(_distTo(out, 500, 0), lessThan(0.01));
  });

  group('stride', () {
    test('default and constructor clamp', () {
      expect(StepKalmanFilter().strideM, 0.72);
      expect(StepKalmanFilter(strideM: 2).strideM, 1.0);
      expect(StepKalmanFilter(strideM: 0.1).strideM, 0.45);
    });

    test('learns with α = 0.1, ignores short windows and noise, clamps', () {
      final k = StepKalmanFilter();
      k.learnStride(distanceM: 74, steps: 100, span: const Duration(seconds: 60));
      expect(k.strideM, closeTo(0.722, 1e-9));
      k.learnStride(distanceM: 74, steps: 100, span: const Duration(seconds: 59));
      k.learnStride(distanceM: 30, steps: 49, span: const Duration(seconds: 90));
      k.learnStride(distanceM: 150, steps: 100, span: const Duration(seconds: 90));
      k.learnStride(distanceM: 20, steps: 100, span: const Duration(seconds: 90));
      k.learnStride(distanceM: double.nan, steps: 100, span: const Duration(seconds: 90));
      expect(k.strideM, closeTo(0.722, 1e-9));
      k.learnStride(distanceM: 120, steps: 100, span: const Duration(seconds: 60));
      expect(k.strideM, closeTo(0.7498, 1e-9)); // 1.2 clamped to 1.0
    });
  });
}
```

- [ ] **Step 2: run** `cd app && flutter test test/util/navigation/step_kalman_filter_test.dart` → compile error `Target of URI doesn't exist: 'package:wanderer/util/navigation/step_kalman_filter.dart'`.

- [ ] **Step 3: implement** `lib/util/navigation/step_kalman_filter.dart` (complete file; the prototype that produced every measured number above):

```dart
import 'dart:math' as math;

import 'package:wanderer/util/navigation/nav_fix.dart';

enum MotionMode { still, walking, vehicle }

/// 4-state constant-velocity Kalman filter in a local east/north frame,
/// aided by the step counter (A7, DF-8). See the plan for the maths.
class StepKalmanFilter {
  StepKalmanFilter({double strideM = defaultStrideM})
    : _strideM = strideM.clamp(minStrideM, maxStrideM).toDouble();

  // Process noise spectral densities (white-noise acceleration).
  static const double qWalking = 0.2; // m²/s³
  static const double qVehicle = 3.0; // m²/s³
  static const double qStillPosition = 0.05; // m²/s, position random walk
  // Measurement model.
  static const double minFixSigmaM = 4.0;
  static const double tierChangeVarianceFactor = 4.0;
  static const double speedPriorSigmaMps = 0.3;
  static const double chiSquare2Dof99 = 9.21;
  // Velocity is forgotten after this long without an accepted fix.
  static const Duration velocityForgetAfter = Duration(seconds: 30);
  static const double forgottenVelocitySigmaMps = 1.5;
  // Initial velocity uncertainty.
  static const double initVelocitySigmaWalkMps = 1.0;
  static const double initVelocitySigmaVehicleMps = 5.0;
  // Re-anchor on rejected fixes that agree with each other.
  static const int resetAgreeingFixes = 3;
  static const int resetAgreeingFixesStill = 5;
  static const Duration resetMinSpanStill = Duration(seconds: 120);
  // Output.
  static const double minOutputAccuracyM = 3.0;
  static const double courseMinSpeedMps = 0.5;
  // Stride learning.
  static const double defaultStrideM = 0.72;
  static const double minStrideM = 0.45;
  static const double maxStrideM = 1.0;
  static const double strideAlpha = 0.1;
  static const Duration strideMinSpan = Duration(seconds: 60);
  static const int strideMinSteps = 50;

  double _strideM;
  double get strideM => _strideM;

  LocalFrame? _frame;
  // State x = [e, n, ve, vn].
  final List<double> _x = List<double>.filled(4, 0);
  // Covariance P, row-major 4×4.
  final List<double> _p = List<double>.filled(16, 0);
  DateTime? _t; // time of the state
  DateTime? _lastUpdate;
  bool _velocityForgotten = false;
  double? _lastAltitudeM;
  final List<NavFix> _rejected = <NavFix>[];

  bool get isInitialized => _frame != null;

  void reset() {
    _frame = null;
    _t = null;
    _lastUpdate = null;
    _velocityForgotten = false;
    _rejected.clear();
    for (var i = 0; i < 4; i++) {
      _x[i] = 0;
    }
    for (var i = 0; i < 16; i++) {
      _p[i] = 0;
    }
  }

  /// Advances the state to [now] without a measurement (1 s tick).
  /// Returns null before the first accepted fix.
  FilteredFix? predict(
    DateTime now, {
    required MotionMode mode,
    double? stepsPerSecond,
  }) {
    if (!isInitialized) return null;
    _propagate(now, mode);
    return _output(now, mode);
  }

  /// Folds in a fix that already passed the gate. Returns null when the fix
  /// is rejected by the innovation test (d² > 9.21).
  FilteredFix? update(
    NavFix fix, {
    required MotionMode mode,
    double? stepsPerSecond,
    bool afterTierChange = false,
  }) {
    if (!fix.isValid) return null;
    if (!isInitialized) {
      _init(fix, mode);
      return _output(fix.time, mode);
    }
    _propagate(fix.time, mode);

    final frame = _frame!;
    final ze = frame.east(fix.lon);
    final zn = frame.north(fix.lat);
    final sigma = math.max(fix.accuracyM, minFixSigmaM);
    final r = sigma * sigma * (afterTierChange ? tierChangeVarianceFactor : 1.0);

    // Innovation and its covariance S = H P Hᵀ + R (H picks e, n).
    final ye = ze - _x[0];
    final yn = zn - _x[1];
    final s00 = _p[0] + r;
    final s01 = _p[1];
    final s10 = _p[4];
    final s11 = _p[5] + r;
    final det = s00 * s11 - s01 * s10;
    if (!(det > 0) || !det.isFinite) {
      _init(fix, mode);
      return _output(fix.time, mode);
    }
    final i00 = s11 / det, i01 = -s01 / det, i10 = -s10 / det, i11 = s00 / det;
    final d2 = ye * (i00 * ye + i01 * yn) + yn * (i10 * ye + i11 * yn);

    if (d2 > chiSquare2Dof99) {
      if (_registerRejected(fix, mode)) {
        _init(fix, mode);
        return _output(fix.time, mode);
      }
      return null;
    }
    _rejected.clear();

    // Speed pseudo-measurement first (walking only), then position.
    if (mode == MotionMode.walking && stepsPerSecond != null) {
      _speedUpdate(stepsPerSecond * _strideM);
    }
    _positionUpdate(ye: ze - _x[0], yn: zn - _x[1], r: r);
    if (mode == MotionMode.still) _zeroVelocity();

    _lastUpdate = fix.time;
    _velocityForgotten = false;
    if (fix.altitudeM != null && fix.altitudeM!.isFinite) {
      _lastAltitudeM = fix.altitudeM;
    }
    return _output(fix.time, mode);
  }

  /// One stride sample: [distanceM] walked by GPS over [span] with [steps]
  /// counted. Ignored unless span ≥ 60 s and steps ≥ 50; the sample must be
  /// within 0.3–1.3 m (else it is GPS noise), then clamped to 0.45–1.0 m and
  /// smoothed with α = 0.1.
  void learnStride({
    required double distanceM,
    required int steps,
    required Duration span,
  }) {
    if (span < strideMinSpan || steps < strideMinSteps) return;
    if (!distanceM.isFinite || distanceM <= 0) return;
    final sample = distanceM / steps;
    if (sample < 0.3 || sample > 1.3) return;
    final clamped = sample.clamp(minStrideM, maxStrideM).toDouble();
    _strideM = (1 - strideAlpha) * _strideM + strideAlpha * clamped;
  }

  // ---------------------------------------------------------------------------

  void _init(NavFix fix, MotionMode mode) {
    _frame = LocalFrame(fix.lat, fix.lon);
    _x[0] = 0;
    _x[1] = 0;
    _x[2] = 0;
    _x[3] = 0;
    for (var i = 0; i < 16; i++) {
      _p[i] = 0;
    }
    final sigma = math.max(fix.accuracyM, minFixSigmaM);
    final v = mode == MotionMode.vehicle
        ? initVelocitySigmaVehicleMps
        : (mode == MotionMode.still ? 0.0 : initVelocitySigmaWalkMps);
    _p[0] = sigma * sigma;
    _p[5] = sigma * sigma;
    _p[10] = v * v;
    _p[15] = v * v;
    _t = fix.time;
    _lastUpdate = fix.time;
    _velocityForgotten = false;
    _rejected.clear();
    if (fix.altitudeM != null && fix.altitudeM!.isFinite) {
      _lastAltitudeM = fix.altitudeM;
    }
  }

  void _propagate(DateTime now, MotionMode mode) {
    final t = _t;
    if (t == null) return;
    final dt = now.difference(t).inMicroseconds / 1e6;
    if (dt <= 0) return;
    _t = now;

    if (mode == MotionMode.still) {
      // Zero-velocity update: velocity is known to be 0, position may only
      // wander by qStillPosition·dt.
      _zeroVelocity();
      _p[0] += qStillPosition * dt;
      _p[5] += qStillPosition * dt;
      return;
    }

    // Constant velocity: x' = F x, F = [[I, dt·I], [0, I]].
    _x[0] += _x[2] * dt;
    _x[1] += _x[3] * dt;

    // P' = F P Fᵀ, written out per 2×2 block (A = pos, B = pos-vel, D = vel).
    final p = _p;
    // Row/col index helper: p[r*4+c].
    final a00 = p[0] + dt * (p[2] + p[8]) + dt * dt * p[10];
    final a01 = p[1] + dt * (p[3] + p[9]) + dt * dt * p[11];
    final a10 = p[4] + dt * (p[6] + p[12]) + dt * dt * p[14];
    final a11 = p[5] + dt * (p[7] + p[13]) + dt * dt * p[15];
    final b02 = p[2] + dt * p[10];
    final b03 = p[3] + dt * p[11];
    final b12 = p[6] + dt * p[14];
    final b13 = p[7] + dt * p[15];
    final c20 = p[8] + dt * p[10];
    final c21 = p[9] + dt * p[11];
    final c30 = p[12] + dt * p[14];
    final c31 = p[13] + dt * p[15];
    p[0] = a00;
    p[1] = a01;
    p[4] = a10;
    p[5] = a11;
    p[2] = b02;
    p[3] = b03;
    p[6] = b12;
    p[7] = b13;
    p[8] = c20;
    p[9] = c21;
    p[12] = c30;
    p[13] = c31;
    // Velocity block unchanged by F.

    // + Q (white-noise acceleration, per axis).
    final q = mode == MotionMode.vehicle ? qVehicle : qWalking;
    final qpp = q * dt * dt * dt / 3;
    final qpv = q * dt * dt / 2;
    final qvv = q * dt;
    p[0] += qpp;
    p[5] += qpp;
    p[2] += qpv;
    p[8] += qpv;
    p[7] += qpv;
    p[13] += qpv;
    p[10] += qvv;
    p[15] += qvv;

    // Without a fix for 30 s the direction of travel is unknown.
    final lu = _lastUpdate;
    if (!_velocityForgotten &&
        lu != null &&
        now.difference(lu) >= velocityForgetAfter) {
      _velocityForgotten = true;
      _x[2] = 0;
      _x[3] = 0;
      for (final i in const [2, 3, 6, 7, 8, 9, 11, 12, 13, 14]) {
        p[i] = 0;
      }
      const v2 = forgottenVelocitySigmaMps * forgottenVelocitySigmaMps;
      p[10] = v2;
      p[15] = v2;
    }
  }

  void _zeroVelocity() {
    _x[2] = 0;
    _x[3] = 0;
    for (final i in const [2, 3, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]) {
      _p[i] = 0;
    }
  }

  /// Standard update for z = H x + v, H = [[1,0,0,0],[0,1,0,0]], R = r·I,
  /// Joseph form for P so it stays symmetric positive semi-definite.
  void _positionUpdate({
    required double ye,
    required double yn,
    required double r,
  }) {
    final p = _p;
    final s00 = p[0] + r, s01 = p[1], s10 = p[4], s11 = p[5] + r;
    final det = s00 * s11 - s01 * s10;
    if (!(det > 0)) return;
    final i00 = s11 / det, i01 = -s01 / det, i10 = -s10 / det, i11 = s00 / det;
    // K = P Hᵀ S⁻¹ (4×2): column j of P Hᵀ is P's column j (j = 0, 1).
    final k = List<double>.filled(8, 0); // row-major 4×2
    for (var row = 0; row < 4; row++) {
      final ph0 = p[row * 4 + 0];
      final ph1 = p[row * 4 + 1];
      k[row * 2 + 0] = ph0 * i00 + ph1 * i10;
      k[row * 2 + 1] = ph0 * i01 + ph1 * i11;
    }
    for (var row = 0; row < 4; row++) {
      _x[row] += k[row * 2] * ye + k[row * 2 + 1] * yn;
    }
    _josephUpdate(k, 2, (col) => col, r);
  }

  /// Pseudo-measurement z = |v| = cadence × stride, σ = 0.3 m/s.
  /// Linearised: H = [0, 0, ve/|v|, vn/|v|]. Skipped when |v| < 0.3 m/s
  /// (no direction to linearise around).
  void _speedUpdate(double speedPrior) {
    if (!speedPrior.isFinite || speedPrior < 0) return;
    final ve = _x[2], vn = _x[3];
    final sp = math.sqrt(ve * ve + vn * vn);
    if (sp < 0.3) return;
    final h2 = ve / sp, h3 = vn / sp;
    final p = _p;
    const r = speedPriorSigmaMps * speedPriorSigmaMps;
    // P Hᵀ (4×1).
    final ph = List<double>.generate(
      4,
      (row) => p[row * 4 + 2] * h2 + p[row * 4 + 3] * h3,
    );
    final s = h2 * ph[2] + h3 * ph[3] + r;
    if (!(s > 0)) return;
    final y = speedPrior - sp;
    final k = List<double>.generate(4, (row) => ph[row] / s);
    for (var row = 0; row < 4; row++) {
      _x[row] += k[row] * y;
    }
    // Joseph form with H = [0,0,h2,h3].
    final ikh = List<double>.filled(16, 0);
    for (var row = 0; row < 4; row++) {
      for (var col = 0; col < 4; col++) {
        final h = col == 2 ? h2 : (col == 3 ? h3 : 0.0);
        ikh[row * 4 + col] = (row == col ? 1.0 : 0.0) - k[row] * h;
      }
    }
    _setJoseph(ikh, (row, col) => k[row] * k[col] * r);
  }

  /// Joseph update for a position measurement: H rows pick states 0 and 1.
  void _josephUpdate(
    List<double> k,
    int m,
    int Function(int) stateOfRow,
    double r,
  ) {
    final ikh = List<double>.filled(16, 0);
    for (var row = 0; row < 4; row++) {
      for (var col = 0; col < 4; col++) {
        var kh = 0.0;
        for (var j = 0; j < m; j++) {
          if (stateOfRow(j) == col) kh += k[row * m + j];
        }
        ikh[row * 4 + col] = (row == col ? 1.0 : 0.0) - kh;
      }
    }
    _setJoseph(ikh, (row, col) {
      var s = 0.0;
      for (var j = 0; j < m; j++) {
        s += k[row * m + j] * k[col * m + j] * r;
      }
      return s;
    });
  }

  /// P = A P Aᵀ + KRKᵀ, then symmetrised.
  void _setJoseph(List<double> a, double Function(int, int) krk) {
    final p = _p;
    final ap = List<double>.filled(16, 0);
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 4; j++) {
        var s = 0.0;
        for (var l = 0; l < 4; l++) {
          s += a[i * 4 + l] * p[l * 4 + j];
        }
        ap[i * 4 + j] = s;
      }
    }
    final out = List<double>.filled(16, 0);
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 4; j++) {
        var s = 0.0;
        for (var l = 0; l < 4; l++) {
          s += ap[i * 4 + l] * a[j * 4 + l];
        }
        out[i * 4 + j] = s + krk(i, j);
      }
    }
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 4; j++) {
        p[i * 4 + j] = 0.5 * (out[i * 4 + j] + out[j * 4 + i]);
      }
    }
  }

  /// Rejected-by-innovation fixes that agree with each other re-initialise
  /// the filter: 3 while walking or in a vehicle, 5 spanning ≥ 120 s while
  /// still (a still phone's multipath jumps must not move the dot).
  bool _registerRejected(NavFix fix, MotionMode mode) {
    if (_rejected.isNotEmpty) {
      final prev = _rejected.last;
      final tol = 2 * math.max(fix.accuracyM, prev.accuracyM) + 3.5 * 5.0;
      if (navDistanceM(prev.lat, prev.lon, fix.lat, fix.lon) > tol) {
        _rejected.clear();
      }
    }
    _rejected.add(fix);
    if (mode == MotionMode.still) {
      return _rejected.length >= resetAgreeingFixesStill &&
          _rejected.last.time.difference(_rejected.first.time) >=
              resetMinSpanStill;
    }
    return _rejected.length >= resetAgreeingFixes;
  }

  FilteredFix _output(DateTime t, MotionMode mode) {
    final frame = _frame!;
    final still = mode == MotionMode.still;
    final ve = still ? 0.0 : _x[2];
    final vn = still ? 0.0 : _x[3];
    final speed = math.sqrt(ve * ve + vn * vn);
    double? course;
    if (speed >= courseMinSpeedMps) {
      course = (math.atan2(ve, vn) * 180 / math.pi + 360) % 360;
    }
    final acc = math.sqrt(math.max(0.0, (_p[0] + _p[5]) / 2));
    return FilteredFix(
      lat: frame.lat(_x[1]),
      lon: frame.lon(_x[0]),
      accuracyM: math.max(minOutputAccuracyM, acc),
      time: t,
      speedMps: speed,
      stationary: still,
      courseDeg: course,
      altitudeM: _lastAltitudeM,
    );
  }
}
```

- [ ] **Step 4: run** `cd app && flutter test test/util/navigation/step_kalman_filter_test.dart` → `All tests passed!` (11 tests).
- [ ] **Step 5:** `cd app && flutter analyze lib/util/navigation/step_kalman_filter.dart test/util/navigation/step_kalman_filter_test.dart` → `No issues found!`

**References:** Welch & Bishop, "An Introduction to the Kalman Filter" (UNC TR 95-041) — predict/update and the Joseph form; Bar-Shalom, Li & Kirubarajan, *Estimation with Applications to Tracking and Navigation*, ch. 6 (white-noise-acceleration model, `Q = q·[[dt³/3, dt²/2], [dt²/2, dt]]`) and ch. 5 (χ² innovation gating); zero-velocity updates as used in pedestrian dead reckoning (Foxlin, "Pedestrian tracking with shoe-mounted inertial sensors", IEEE CG&A 2005). Main plan DF-8, T1, T9.

---

## Task A5: field trace `nav_trace.jsonl`

**Files:**
- Create `lib/util/navigation/nav_trace.dart` (contract C-6).
- Test: create `test/util/navigation/nav_trace_test.dart`.

**Interfaces:**
- Produces: `DotSource`, `NavTrace` (C-6) with the additive constructor parameters `directory`, `clock`, `maxBytes` (for tests) and `Future<void> flush()`.
- Consumes: `NavFix`, `GateVerdict`, `FixRejectReason` (A1); `path_provider` (already a dependency).
- Callers: G1's pipeline (A2: `fix`, `event('kf_reject')`, `event('steps')`, `dot`), A3 (`event('tier')`, `event('gps_check')`), other streams through `NavTrace.instance.event(...)` (`group`, `sos`, `route`, contract C-6), G5's share row (`files()`).

**Current code:** none (new file). There is no field trace today; the only on-device log is the crash log.

**File format (exact).** One JSON object per line, UTF-8, `\n` line ends, in the app documents directory. Keys are short because a 5 h hike writes ≈ 18 000 fix lines. All times are ISO-8601 **UTC** with milliseconds (`DateTime.toUtc().toIso8601String()`, e.g. `2026-11-21T09:15:02.123Z`). Numbers: lat/lon rounded to 6 decimals (≈ 0.1 m), accuracy/course/altitude to 1, speed to 2. Any non-finite number is written as `null`.

| `k` | Other keys | Written by |
|---|---|---|
| `start` | — | `start()` |
| `stop` | — | `stop()` |
| `fix` | `ft` (fix's own time), `lat`, `lon`, `acc`, `spd` (null when unknown), `crs` (null), `alt` (null), `ok` (bool), `why` (only when rejected: the `FixRejectReason` name), `re` (only when re-anchored: `true`) | `fix(fix, verdict)` — every raw fix, accepted or not |
| `dot` | `src` (`DotSource` name), `lat`, `lon` | `dot(source, lat, lon)` |
| `ev` | `type` (string), `data` (object; values must be JSON-encodable, non-finite doubles → null, anything else not encodable → its `toString()`) | `event(type, data)` |

Every line also has `t` = wall-clock time of writing. Example lines:

```text
{"t":"2026-11-21T09:15:02.123Z","k":"fix","ft":"2026-11-21T09:15:01.000Z","lat":45.483950,"lon":25.591290,"acc":8.0,"spd":1.21,"crs":null,"alt":1450.3,"ok":false,"why":"tooFast"}
{"t":"2026-11-21T09:15:02.124Z","k":"dot","src":"filtered","lat":45.48395,"lon":25.59129}
{"t":"2026-11-21T09:15:10.000Z","k":"ev","type":"steps","data":{"total":10342}}
```

(These two coordinates are the T9 Terasa point already quoted in the main plan; real traces contain the user's track and are only shared by the user, G5.)

**Rules:**
- Rotation: after each flush, if `nav_trace.jsonl` is larger than **5 MiB** (5 × 1024 × 1024 bytes) it is renamed to `nav_trace.1.jsonl` (an older `nav_trace.1.jsonl` is deleted first). At most two files ever exist (≤ 10 MiB on disk). 5 MiB ≈ 25 000 lines ≈ 6–7 h of 1 Hz fixes, so one hike fits in the current + previous file.
- Buffering: lines are kept in memory and appended every **2 s** or as soon as **200** lines are pending, whichever is first, and on `stop()`. A crash loses at most 2 s.
- Dot throttle: a `dot` with the **same source** as the last written dot, less than **1 s** later and less than **1 m** away, is dropped (the camera can report 60 Hz; the trace needs the decisions, not the frames). A different source is always written.
- No-op when not started: `fix`, `dot`, `event` before `start()` or after `stop()` do nothing. `start()` twice is a no-op. `files()` works at any time.
- Never throws: every file error is swallowed (the trace is diagnostics; it must never break navigation). If the directory cannot be resolved, the instance stays stopped.
- Privacy: no names, ids or tokens are written by G1. Other streams must pass only the keys listed in contract C-6.

- [ ] **Step 1: write the failing test** `test/util/navigation/nav_trace_test.dart`:

```dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/navigation/fix_plausibility_gate.dart';
import 'package:wanderer/util/navigation/nav_fix.dart';
import 'package:wanderer/util/navigation/nav_trace.dart';

void main() {
  late Directory dir;
  var now = DateTime.utc(2026, 11, 21, 9);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('nav_trace_test');
    now = DateTime.utc(2026, 11, 21, 9);
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  NavTrace make({int maxBytes = 5 * 1024 * 1024}) =>
      NavTrace(directory: () async => dir, clock: () => now, maxBytes: maxBytes);

  List<Map<String, Object?>> lines(String name) {
    final f = File('${dir.path}/$name');
    if (!f.existsSync()) return const [];
    return f
        .readAsLinesSync()
        .where((l) => l.isNotEmpty)
        .map((l) => jsonDecode(l) as Map<String, Object?>)
        .toList();
  }

  final fixTime = DateTime.utc(2026, 11, 21, 8, 59, 59);
  final fix = NavFix(
    lat: 45.4839501234,
    lon: 25.5912876543,
    accuracyM: 8.04,
    time: fixTime,
    speedMps: 1.2149,
    altitudeM: double.nan,
  );

  test('does nothing before start; files() is empty', () async {
    final trace = make();
    trace.fix(fix, const GateVerdict.accept());
    trace.event('tier');
    await trace.flush();
    expect(await trace.files(), isEmpty);
  });

  test('writes start, fix, dot, event and stop lines in the exact schema', () async {
    final trace = make();
    await trace.start();
    trace.fix(fix, const GateVerdict.reject(FixRejectReason.tooFast));
    trace.fix(fix, const GateVerdict.accept(reanchored: true));
    trace.dot(DotSource.filtered, 45.48395, 25.59129);
    trace.event('tier', {'from': 'foreground3m', 'to': 'stationarySleep', 'x': double.infinity});
    await trace.stop();

    final l = lines(NavTrace.fileName);
    expect(l.map((e) => e['k']), ['start', 'fix', 'fix', 'dot', 'ev', 'stop']);
    expect(l[1], {
      't': '2026-11-21T09:00:00.000Z',
      'k': 'fix',
      'ft': '2026-11-21T08:59:59.000Z',
      'lat': 45.48395,
      'lon': 25.591288,
      'acc': 8.0,
      'spd': 1.21,
      'crs': null,
      'alt': null,
      'ok': false,
      'why': 'tooFast',
    });
    expect(l[2]['ok'], isTrue);
    expect(l[2]['re'], isTrue);
    expect(l[2].containsKey('why'), isFalse);
    expect(l[3], {
      't': '2026-11-21T09:00:00.000Z',
      'k': 'dot',
      'src': 'filtered',
      'lat': 45.48395,
      'lon': 25.59129,
    });
    expect(l[4]['type'], 'tier');
    expect(l[4]['data'], {'from': 'foreground3m', 'to': 'stationarySleep', 'x': null});

    // After stop: no-op again.
    trace.event('late');
    await trace.flush();
    expect(lines(NavTrace.fileName).length, 6);
  });

  test('dot throttle: same source < 1 s and < 1 m is dropped', () async {
    final trace = make();
    await trace.start();
    final f = LocalFrame(47.0, 9.0);
    trace.dot(DotSource.filtered, f.lat(0), f.lon(0));
    now = now.add(const Duration(milliseconds: 500));
    trace.dot(DotSource.filtered, f.lat(0.5), f.lon(0)); // dropped
    trace.dot(DotSource.frozen, f.lat(0.5), f.lon(0)); // other source: kept
    trace.dot(DotSource.frozen, f.lat(3), f.lon(0)); // 2.5 m: kept
    now = now.add(const Duration(seconds: 1));
    trace.dot(DotSource.frozen, f.lat(3), f.lon(0)); // 1 s later: kept
    await trace.stop();
    expect(lines(NavTrace.fileName).where((e) => e['k'] == 'dot').length, 4);
  });

  test('rotates above maxBytes and keeps at most two files', () async {
    final trace = make(maxBytes: 400);
    await trace.start();
    for (var i = 0; i < 10; i++) {
      trace.event('steps', {'total': i});
    }
    await trace.flush(); // > 400 bytes → rotated
    expect(File('${dir.path}/${NavTrace.previousFileName}').existsSync(), isTrue);
    expect(File('${dir.path}/${NavTrace.fileName}').existsSync(), isFalse);

    trace.event('steps', {'total': 99});
    await trace.flush();
    final files = await trace.files();
    expect(files, hasLength(2));
    expect(files.first, endsWith(NavTrace.fileName));
    expect(lines(NavTrace.fileName).single['data'], {'total': 99});

    for (var i = 0; i < 10; i++) {
      trace.event('steps', {'total': 100 + i});
    }
    await trace.stop(); // rotates again: the first rotation's file is gone
    final prev = lines(NavTrace.previousFileName);
    expect(prev.first['data'], {'total': 99});
    expect(File('${dir.path}/${NavTrace.fileName}').existsSync(), isFalse);
    expect(dir.listSync().length, 1); // never more than two
  });

  test('flushes on its own after 200 pending lines', () async {
    final trace = make();
    await trace.start();
    for (var i = 0; i < 200; i++) {
      trace.event('steps', {'total': i});
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // start + 199 events reached 200 pending lines → a flush was scheduled
    // without waiting for the 2 s timer; it takes everything pending (201).
    expect(lines(NavTrace.fileName).length, 201);
    await trace.stop();
  });

  test('a directory that cannot be resolved leaves the trace stopped, never throws', () async {
    final trace = NavTrace(directory: () async => throw const FileSystemException('no'));
    await trace.start();
    expect(trace.isRunning, isFalse);
    trace.fix(fix, const GateVerdict.accept());
    await trace.stop();
    expect(await trace.files(), isEmpty);
  });

  test('instance is replaceable', () {
    final original = NavTrace.instance;
    final mine = make();
    NavTrace.instance = mine;
    expect(NavTrace.instance, same(mine));
    NavTrace.instance = original;
  });
}
```

- [ ] **Step 2: run** `cd app && flutter test test/util/navigation/nav_trace_test.dart` → compile error `Target of URI doesn't exist: 'package:wanderer/util/navigation/nav_trace.dart'`.

- [ ] **Step 3: implement** `lib/util/navigation/nav_trace.dart`:

```dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:wanderer/util/navigation/fix_plausibility_gate.dart';
import 'package:wanderer/util/navigation/nav_fix.dart';

/// Where the dot on the map came from (contract C-6).
enum DotSource { raw, filtered, snapped, fused, tether, coast, frozen }

/// Append-only JSON-lines field trace, so the next hike explains itself
/// (Wave F A5). See the plan for the line schema. Never throws.
class NavTrace {
  NavTrace({
    Future<Directory> Function()? directory,
    DateTime Function()? clock,
    this.maxBytes = 5 * 1024 * 1024,
  }) : _directory = directory ?? getApplicationDocumentsDirectory,
       _clock = clock ?? DateTime.now;

  /// Replaceable in tests (contract C-6).
  static NavTrace instance = NavTrace();

  static const String fileName = 'nav_trace.jsonl';
  static const String previousFileName = 'nav_trace.1.jsonl';

  /// A crash loses at most this much.
  static const Duration flushInterval = Duration(seconds: 2);
  static const int flushLines = 200;

  /// Dot throttle for repeated dots from the same source.
  static const Duration dotMinInterval = Duration(seconds: 1);
  static const double dotMinMoveM = 1.0;

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;
  final int maxBytes;

  Directory? _dir;
  bool _running = false;
  Timer? _timer;
  final List<String> _pending = <String>[];
  Future<void> _chain = Future<void>.value();

  DotSource? _lastDotSource;
  DateTime? _lastDotAt;
  double? _lastDotLat;
  double? _lastDotLon;

  bool get isRunning => _running;

  Future<void> start() async {
    if (_running) return;
    try {
      _dir ??= await _directory();
    } catch (_) {
      return;
    }
    _running = true;
    _lastDotSource = null;
    _write({'k': 'start'});
    _timer = Timer.periodic(flushInterval, (_) => unawaited(flush()));
  }

  Future<void> stop() async {
    if (!_running) return;
    _write({'k': 'stop'});
    _running = false;
    _timer?.cancel();
    _timer = null;
    await flush();
  }

  void fix(NavFix fix, GateVerdict verdict) {
    if (!_running) return;
    final line = <String, Object?>{
      'k': 'fix',
      'ft': fix.time.toUtc().toIso8601String(),
      'lat': _round(fix.lat, 6),
      'lon': _round(fix.lon, 6),
      'acc': _round(fix.accuracyM, 1),
      'spd': _round(fix.speedMps, 2),
      'crs': _round(fix.courseDeg, 1),
      'alt': _round(fix.altitudeM, 1),
      'ok': verdict.accepted,
    };
    final reason = verdict.reason;
    if (reason != null) line['why'] = reason.name;
    if (verdict.reanchored) line['re'] = true;
    _write(line);
  }

  void dot(DotSource source, double lat, double lon) {
    if (!_running || !lat.isFinite || !lon.isFinite) return;
    final now = _clock();
    final lastAt = _lastDotAt;
    if (source == _lastDotSource &&
        lastAt != null &&
        now.difference(lastAt) < dotMinInterval &&
        navDistanceM(_lastDotLat!, _lastDotLon!, lat, lon) < dotMinMoveM) {
      return;
    }
    _lastDotSource = source;
    _lastDotAt = now;
    _lastDotLat = lat;
    _lastDotLon = lon;
    _write({
      'k': 'dot',
      'src': source.name,
      'lat': _round(lat, 6),
      'lon': _round(lon, 6),
    });
  }

  void event(String type, [Map<String, Object?> data = const {}]) {
    if (!_running) return;
    _write({
      'k': 'ev',
      'type': type,
      'data': {for (final e in data.entries) e.key: _clean(e.value)},
    });
  }

  /// Current file first, then the previous one; only files that exist.
  Future<List<String>> files() async {
    try {
      final dir = _dir ??= await _directory();
      return [
        for (final name in const [fileName, previousFileName])
          if (File('${dir.path}/$name').existsSync()) '${dir.path}/$name',
      ];
    } catch (_) {
      return const <String>[];
    }
  }

  /// Appends the pending lines, then rotates if the file got too big.
  /// Serialised: concurrent calls run one after the other.
  Future<void> flush() {
    final next = _chain.then((_) => _flushNow());
    _chain = next.catchError((Object _) {});
    return _chain;
  }

  Future<void> _flushNow() async {
    final dir = _dir;
    if (dir == null || _pending.isEmpty) return;
    final text = '${_pending.join('\n')}\n';
    _pending.clear();
    try {
      final current = File('${dir.path}/$fileName');
      await current.writeAsString(text, mode: FileMode.append, flush: true);
      if (await current.length() > maxBytes) {
        final previous = File('${dir.path}/$previousFileName');
        if (await previous.exists()) await previous.delete();
        await current.rename(previous.path);
      }
    } catch (_) {
      // Diagnostics only: never surface file errors.
    }
  }

  void _write(Map<String, Object?> body) {
    final line = <String, Object?>{
      't': _clock().toUtc().toIso8601String(),
      ...body,
    };
    String encoded;
    try {
      encoded = jsonEncode(line);
    } catch (_) {
      return;
    }
    _pending.add(encoded);
    if (_pending.length >= flushLines) unawaited(flush());
  }

  static double? _round(double? v, int decimals) {
    if (v == null || !v.isFinite) return null;
    return double.parse(v.toStringAsFixed(decimals));
  }

  static Object? _clean(Object? v) {
    if (v == null || v is bool || v is String || v is int) return v;
    if (v is double) return v.isFinite ? v : null;
    if (v is num) return v;
    return v.toString();
  }
}
```

- [ ] **Step 4: run** `cd app && flutter test test/util/navigation/nav_trace_test.dart` → `All tests passed!` (7 tests).
- [ ] **Step 5:** `cd app && flutter analyze lib/util/navigation/nav_trace.dart test/util/navigation/nav_trace_test.dart` → `No issues found!`

**References:** JSON Lines format (jsonlines.org); `dart:io` `File.writeAsString(mode: FileMode.append, flush: true)` and `File.rename` (atomic within one directory on Android/iOS file systems). Main plan A5, contract C-6.

---

## Task A3: one stationary authority, GPS watchdog, in-place tiers, dot hold

**Files:**
- Replace `lib/services/power/mountain_power_engine.dart` (complete file below; it contains A4's step code verbatim).
- Replace `lib/services/tracelet_position_source.dart` (complete file below; it also carries A2's fix-timestamp parsing and the cycling filter, because both live in `_onLocation` / the config builder of the same file).
- Modify `lib/services/navigation/nav_camera_follow_controller.dart` (`onFix` hold + finite guards in `onFix`, `animateMarkerTo`, `_applyAnimatedFrame`).
- Modify `lib/routes/navigation_screen.dart` **only** the `MountainPowerEngine(` constructor block (`:528-548`), plus one import line.
- Tests: create `test/services/power/mountain_power_engine_stationary_test.dart`, create `test/services/tracelet_position_source_test.dart`, modify `test/services/power/mountain_power_engine_test.dart:112-148` (expected values), add to `test/services/navigation/nav_camera_follow_controller_test.dart`.

**Interfaces:**
- Produces (engine, contract C-3 additions): `onStatsFrozenChanged`, `onGpsCheckRequested`, `bool get isVehicle`, `bool get isCycling`, `void setCycling(bool)`, `ingestGpsFix(..., {bool accepted = true})`.
- Produces (position source): `static (tl.DesiredAccuracy, double) providerOptionsForTier(MountainGpsTier, {TargetPlatform? platform})`, `static tl.LocationFilter locationFilterFor({required bool cycling})`, `static DateTime parseFixTime(String iso, DateTime now)`, `Future<bool> applyGpsTier(MountainGpsTier)` (was `Future<void>`; true = native options changed), `bool consumeTierChange()`, `Future<void> requestSingleFix()`, `Future<void> setCycling(bool)`, `MountainGpsTier get currentTier`, `bool get isCycling`; `buildConfigForTier(..., {bool cycling = false})` and `ensureReady(..., {bool cycling = false})` gain an optional parameter.
- Produces (camera): `onFix(..., {bool stationary = false})`.
- Consumes: A4 (steps), A5 (`NavTrace.instance.event('tier' | 'gps_check')`), `navDistanceM` (A1, engine only).

**Current code:**
- `services/tracelet_position_source.dart:106-114` motion block with `speedStationaryDelay: 90` and `stationaryTrackingMode: periodic` (tracelet's own stationary machine; T2), `:125-140` tier switch (background 5 m, sleep 500 m iOS / 250 m Android), `:272-281` `applyGpsTier` → `tl.Tracelet.setConfig(_activeConfig())` = native pipeline restart on every tier change (T11), `:325` `timestamp: DateTime.now()`.
- `services/power/mountain_power_engine.dart:144-180` `ingestGpsFix`: any fix with speed ≥ 0.4 m/s or one fix outside the anchor radius ends "still" (T2: jitter woke it every few minutes); no vehicle notion; no watchdog; `isStatsFrozen` is only read in `onStateChanged`, so the freeze at 15 s is not pushed until the 90 s state change (or the 15 s `_powerWatchdogTimer`).
- `services/navigation/nav_camera_follow_controller.dart:128-152` `onFix` always animates; `:156-163` `animateMarkerTo` and `:281-290` `_applyAnimatedFrame` take NaN (`lerpDouble(...)!` of NaN stays NaN and is pushed to `moveCamera`, the T5 crash family).
- `routes/navigation_screen.dart:528-548` engine constructor: `onGpsTierChanged: (tier) { unawaited(_positionSource.applyGpsTier(tier)); }`.

**Behaviour (exact):**
- **One authority.** tracelet's speed machine can no longer reach `stationary` (`speedStationaryDelay: 86400`, and `Tracelet.changePace(true)` right after `start()`, Correction 1). Only `MountainPowerEngine` decides still / moving / vehicle.
- **With a step counter** (A4): the legs decide (≥ 10 steps / 20 s = moving; 0 steps / 15 s = still). GPS only detects vehicles. Motion samples are ignored. **Result: GPS jitter can never wake a sitting phone** (test: 25 min of jitter + jumps, 0 steps → asleep the whole time, exactly one tier change).
- **Without a counter** (or while cycling): leaving still needs (a) an **accepted** fix with speed ≥ 0.4 m/s **and** accuracy ≤ 20 m (and not the cabană multipath case), or (b) **3 consecutive accepted fixes** outside the anchor radius that agree with each other (within `max(20 m, 2 × accuracy)`), or (c) motion samples saying "moving" continuously for **20 s**, or (d) a `step_wake`. Rejected fixes (`accepted: false`) never change motion.
- **Vehicle** (not cycling): 3+ consecutive accepted fixes > 3 m/s with accuracy ≤ 25 m and ≥ 30 m first-to-last, cadence < 0.5 steps/s or unknown → vehicle; vehicle counts as moving even with 0 steps. Ends after 3 accepted fixes < 1.5 m/s, or at once when cadence ≥ 1.0. **Cycling** (`setCycling(true)`): no step rules, `isVehicle == !still`.
- **Freeze push.** `onStatsFrozenChanged(frozen)` fires on every flip of `isStatsFrozen`; the pipeline's 1 s tick (A2) calls `evaluateTick`, so the stats freeze lands within 1 s of the 15 s mark.
- **GPS watchdog.** While in `stationaryCabanaSleep`: first `onGpsCheckRequested` 10 min after entering sleep, then every 2 min; reset when sleep ends. The screen answers with `requestSingleFix()` (one high-accuracy fix, `persist: false`, 30 s timeout) which goes through the normal stream and the gate. With a counter that fix cannot wake the engine (steps decide); it refreshes the dot and the track.
- **Tiers in place.** `applyGpsTier` calls `Tracelet.updateLocationProviderOptions(desiredAccuracy, distanceFilter)` — never `setConfig` — and only when the options actually differ (`foreground3m` and `background5m` are both (high, 3 m), so screen on/off is a native no-op). Options per tier: SOS (high, 2 m); foreground / background (high, 3 m); expedition (high, 12 m); sleep (iOS veryLow / Android low, **25 m**). After a successful change, the next fix is gated as "first fix after a tier change" (`consumeTierChange()`, A2).
- `setConfig` is still used for the notification text, with the **baseline** (foreground) config, so no location/motion key differs from the persisted one and nothing restarts; the in-place override is re-applied right after.
- **Dot hold.** `onFix(stationary: true)` keeps the marker exactly where it is (the caller passes `f.stationary && !result.reanchored`, A2). A gate re-anchor (a wrong anchor corrected: ≥ 5 agreeing fixes over ≥ 120 s with 0 steps, A1) is passed as not stationary and moves the dot. `rawFixNotifier` publishes the held position too (SOS and reports read it). Measured on the A9 replay over 8 seeds: a hold radius of 25 m let the dot step 25 m during the 50 min break (GPS drift σ 6 m, τ 15 min); the unconditional hold keeps it at 0 m and the jumpy stop within 7.2 m of its median.
- **Finite guards.** `onFix` and `animateMarkerTo` ignore a non-finite lat/lon; a non-finite or negative accuracy keeps the previous accuracy (`onFix` uses 0 for the first fix); `_applyAnimatedFrame` never publishes or pushes a non-finite frame.

- [ ] **Step 1: write the failing tests.**

Create `test/services/power/mountain_power_engine_stationary_test.dart`:

```dart
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/services/power/mountain_motion_channel.dart';
import 'package:wanderer/services/power/mountain_power_engine.dart';
import 'package:wanderer/util/navigation/nav_fix.dart';

final _frame = LocalFrame(47.0, 9.0);
final _t0 = DateTime.utc(2026, 11, 21, 9);

MountainMotionEvent _steps(int total, DateTime at) => MountainMotionEvent(
  kind: MountainMotionEventKind.steps,
  stepsTotal: total,
  at: at,
);

const _still = MountainMotionEvent(
  kind: MountainMotionEventKind.motionSample,
  stepBandVariance: 0.002,
  isMovingHardware: false,
);
const _moving = MountainMotionEvent(
  kind: MountainMotionEventKind.motionSample,
  stepBandVariance: 0.85,
  isMovingHardware: true,
);

void _fix(
  MountainPowerEngine e,
  double east,
  double north, {
  double speed = 0,
  double acc = 8,
  bool accepted = true,
}) => e.ingestGpsFix(
  lat: _frame.lat(north),
  lon: _frame.lon(east),
  speedMps: speed,
  accuracyM: acc,
  accepted: accepted,
);

void main() {
  test('with a counter: 25 min of GPS jitter and 0 steps stays asleep; the '
      'GPS check runs 10 min into sleep, then every 2 min; 12 steps wake it', () {
    var now = _t0;
    final tiers = <MountainGpsTier>[];
    final checks = <DateTime>[];
    final engine = MountainPowerEngine(
      clock: () => now,
      onGpsTierChanged: tiers.add,
      onGpsCheckRequested: () => checks.add(now),
    );
    addTearDown(engine.dispose);
    engine.ingestMotionEvent(_steps(0, now));

    final r = math.Random(1);
    for (var s = 1; s <= 1500; s++) {
      now = _t0.add(Duration(seconds: s));
      final jump = s % 30 == 0;
      _fix(
        engine,
        jump ? 200 : 10 * (r.nextDouble() - 0.5),
        jump ? 50 : 10 * (r.nextDouble() - 0.5),
        speed: 1.5 * r.nextDouble(),
        acc: 9,
        accepted: s % 3 != 0,
      );
      engine.ingestMotionEvent(_moving); // table bumps: ignored with a counter
      engine.evaluateTick();
    }
    expect(engine.state, MountainPowerState.stationaryCabanaSleep);
    expect(tiers, [MountainGpsTier.stationarySleep]);
    expect(checks, hasLength(7));
    expect(checks.first, _t0.add(const Duration(seconds: 690)));
    expect(checks[1], _t0.add(const Duration(seconds: 810)));

    now = _t0.add(const Duration(seconds: 1501));
    engine.ingestMotionEvent(_steps(12, now));
    expect(engine.state, MountainPowerState.movingActive);
    expect(engine.isStatsFrozen, isFalse);
    expect(tiers.last, MountainGpsTier.foreground3m);
  });

  test('onStatsFrozenChanged: true exactly 15 s after the last step, false on '
      'the next 10 steps', () {
    var now = _t0;
    final frozen = <bool>[];
    final engine = MountainPowerEngine(
      clock: () => now,
      onStatsFrozenChanged: frozen.add,
    );
    addTearDown(engine.dispose);
    for (var s = 0; s <= 30; s += 2) {
      now = _t0.add(Duration(seconds: s));
      engine.ingestMotionEvent(_steps(s ~/ 2 * 3, now));
    }
    for (var s = 31; s <= 44; s++) {
      now = _t0.add(Duration(seconds: s));
      engine.evaluateTick();
    }
    expect(frozen, isEmpty);
    now = _t0.add(const Duration(seconds: 45));
    engine.evaluateTick();
    expect(frozen, [true]);
    now = _t0.add(const Duration(seconds: 60));
    engine.ingestMotionEvent(_steps(57, now));
    expect(frozen, [true, false]);
  });

  group('without a counter', () {
    MountainPowerEngine stillEngine(void Function(DateTime) setNow) {
      final engine = MountainPowerEngine(clock: () => _clockNow);
      setNow(_t0);
      _fix(engine, 0, 0, speed: 1.3, acc: 6);
      setNow(_t0.add(const Duration(seconds: 20)));
      engine.ingestMotionEvent(_still);
      _fix(engine, 0, 0, speed: 0.05, acc: 7);
      return engine;
    }

    test('rejected fixes and poor-accuracy speed do not wake; 3 consistent '
        'displaced fixes do', () {
      final engine = stillEngine((t) => _clockNow = t);
      addTearDown(engine.dispose);
      expect(engine.isStatsFrozen, isTrue);

      _clockNow = _t0.add(const Duration(seconds: 21));
      _fix(engine, 0, 0, speed: 1.0, acc: 25);
      _clockNow = _t0.add(const Duration(seconds: 22));
      _fix(engine, 300, 0, speed: 1.2, acc: 8, accepted: false);
      _clockNow = _t0.add(const Duration(seconds: 23));
      _fix(engine, 40, 0);
      _clockNow = _t0.add(const Duration(seconds: 24));
      _fix(engine, 42, 0);
      expect(engine.isStatsFrozen, isTrue);
      _clockNow = _t0.add(const Duration(seconds: 25));
      _fix(engine, 44, 0);
      expect(engine.isStatsFrozen, isFalse);
    });

    test('displaced fixes that disagree with each other never wake', () {
      final engine = stillEngine((t) => _clockNow = t);
      addTearDown(engine.dispose);
      for (var i = 0; i < 20; i++) {
        _clockNow = _t0.add(Duration(seconds: 21 + i));
        _fix(engine, i.isEven ? 40 : -40, 0);
      }
      expect(engine.isStatsFrozen, isTrue);
    });

    test('motion samples must say "moving" for 20 s to wake', () {
      final engine = stillEngine((t) => _clockNow = t);
      addTearDown(engine.dispose);
      _clockNow = _t0.add(const Duration(seconds: 30));
      engine.ingestMotionEvent(_moving);
      _clockNow = _t0.add(const Duration(seconds: 49));
      engine.evaluateTick();
      expect(engine.isStatsFrozen, isTrue);
      _clockNow = _t0.add(const Duration(seconds: 50));
      engine.evaluateTick();
      expect(engine.isStatsFrozen, isFalse);
    });
  });

  test('cycling: no step counter, vehicle while not standing', () {
    var now = _t0;
    final engine = MountainPowerEngine(clock: () => now);
    addTearDown(engine.dispose);
    engine.ingestMotionEvent(_steps(0, now));
    expect(engine.hasStepCounter, isTrue);
    engine.setCycling(true);
    expect(engine.hasStepCounter, isFalse);
    expect(engine.recentSteps(const Duration(seconds: 20)), isNull);
    expect(engine.stepsPerSecond, isNull);
    _fix(engine, 0, 0, speed: 5, acc: 5);
    expect(engine.isVehicle, isTrue);
    now = _t0.add(const Duration(seconds: 5));
    engine.ingestMotionEvent(_still);
    _fix(engine, 0, 0, speed: 0, acc: 5);
    expect(engine.isVehicle, isFalse);
  });

  test('cable car with a counter: vehicle after ≥ 30 m of fast fixes, not '
      'frozen with 0 steps; ends after 3 slow fixes, frozen 15 s later', () {
    var now = _t0;
    final engine = MountainPowerEngine(clock: () => now);
    addTearDown(engine.dispose);
    engine.ingestMotionEvent(_steps(0, now));
    for (var s = 2; s <= 120; s += 2) {
      now = _t0.add(Duration(seconds: s));
      _fix(engine, 5.0 * s, 0, speed: 5, acc: 8);
      engine.evaluateTick();
      if (s == 6) expect(engine.isVehicle, isFalse, reason: 'only 20 m so far');
      if (s == 10) expect(engine.isVehicle, isTrue); // 40 m of progress
    }
    expect(engine.isStatsFrozen, isFalse);
    expect(engine.state, MountainPowerState.movingActive);

    for (final s in [122, 124, 126]) {
      now = _t0.add(Duration(seconds: s));
      _fix(engine, 600, 0, speed: 0.5, acc: 8);
    }
    expect(engine.isVehicle, isFalse);
    now = _t0.add(const Duration(seconds: 138));
    engine.evaluateTick();
    expect(engine.isStatsFrozen, isFalse);
    now = _t0.add(const Duration(seconds: 139));
    engine.evaluateTick();
    expect(engine.isStatsFrozen, isTrue);
  });

  test('walking with a counter: a fast GPS speed alone is not a vehicle', () {
    var now = _t0;
    final engine = MountainPowerEngine(clock: () => now);
    addTearDown(engine.dispose);
    for (var s = 0; s <= 40; s += 2) {
      now = _t0.add(Duration(seconds: s));
      engine.ingestMotionEvent(_steps(s * 2, now)); // 2 steps/s
      _fix(engine, 1.4 * s, 0, speed: 3.5, acc: 8); // GPS speed spike
    }
    expect(engine.isVehicle, isFalse);
  });
}

var _clockNow = _t0;
```

Create `test/services/tracelet_position_source_test.dart`:

```dart
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:tracelet/tracelet.dart' as tl;
import 'package:wanderer/services/power/mountain_power_engine.dart';
import 'package:wanderer/services/tracelet_position_source.dart';

void main() {
  group('providerOptionsForTier', () {
    test('values per tier; foreground and background are identical', () {
      (tl.DesiredAccuracy, double) o(MountainGpsTier t, TargetPlatform p) =>
          TraceletPositionSource.providerOptionsForTier(t, platform: p);
      for (final p in [TargetPlatform.android, TargetPlatform.iOS]) {
        expect(o(MountainGpsTier.sosMax2m, p), (tl.DesiredAccuracy.high, 2.0));
        expect(o(MountainGpsTier.foreground3m, p), (tl.DesiredAccuracy.high, 3.0));
        expect(o(MountainGpsTier.background5m, p), o(MountainGpsTier.foreground3m, p));
        expect(o(MountainGpsTier.expedition12m, p), (tl.DesiredAccuracy.high, 12.0));
      }
      expect(
        o(MountainGpsTier.stationarySleep, TargetPlatform.iOS),
        (tl.DesiredAccuracy.veryLow, 25.0),
      );
      expect(
        o(MountainGpsTier.stationarySleep, TargetPlatform.android),
        (tl.DesiredAccuracy.low, 25.0),
      );
    });
  });

  group('buildConfigForTier', () {
    tl.Config build({bool cycling = false}) => TraceletPositionSource.buildConfigForTier(
      tier: MountainGpsTier.foreground3m,
      notificationTitle: 'T',
      notificationText: 'N',
      platform: TargetPlatform.android,
      cycling: cycling,
    );

    test("tracelet's own stationary machine can never engage", () {
      final c = build();
      expect(c.motion.speedStationaryDelay, 86400);
      expect(c.motion.disableMotionActivityUpdates, isTrue);
    });

    test('native implied-speed gate: 6 m/s hiking, 15 m/s cycling', () {
      expect(build().geo.filter.maxImpliedSpeed, 6);
      expect(build(cycling: true).geo.filter.maxImpliedSpeed, 15);
      expect(build().geo.filter.policy, tl.LocationFilterPolicy.ignore);
    });

    test('A7 is the only smoother: tracelet Kalman off (AM-3)', () {
      expect(build().geo.filter.useKalmanFilter, isFalse);
      expect(build(cycling: true).geo.filter.useKalmanFilter, isFalse);
    });

    test('iOS never pauses location updates by itself (AM-2)', () {
      final c = build();
      expect(c.ios.pausesLocationUpdatesAutomatically, isFalse);
      expect(c.ios.activityType, tl.LocationActivityType.otherNavigation);
    });
  });

  group('parseFixTime', () {
    final now = DateTime.utc(2026, 11, 21, 10).toLocal();

    test('uses the fix time, as local time', () {
      final t = TraceletPositionSource.parseFixTime('2026-11-21T09:59:30.000Z', now);
      expect(t.isAtSameMomentAs(DateTime.utc(2026, 11, 21, 9, 59, 30)), isTrue);
      expect(t.isUtc, isFalse);
    });

    test('unparseable → now; more than 2 s in the future → now', () {
      expect(TraceletPositionSource.parseFixTime('not a date', now), now);
      expect(TraceletPositionSource.parseFixTime('', now), now);
      expect(TraceletPositionSource.parseFixTime('2026-11-21T10:00:05.000Z', now), now);
      expect(
        TraceletPositionSource.parseFixTime(
          '2026-11-21T10:00:01.000Z',
          now,
        ).isAtSameMomentAs(DateTime.utc(2026, 11, 21, 10, 0, 1)),
        isTrue,
      );
    });
  });
}
```

Add to `test/services/navigation/nav_camera_follow_controller_test.dart`, inside the existing `group('NavCameraFollowController', () { … })` (also add `import 'package:wanderer/util/navigation/nav_fix.dart';` at the top, for `LocalFrame`):

```dart
    testWidgets('ignores non-finite fixes and never publishes a NaN frame', (
      tester,
    ) async {
      final moves = <double>[];
      final ctrl = NavCameraFollowController(
        vsync: const TestVSync(),
        onMoveCamera: (lat, lon, _) => moves..add(lat)..add(lon),
        onAnimateCamera: (_, _, _, _) {},
      );
      addTearDown(ctrl.dispose);

      ctrl.onFix(lat: 47.0, lon: 9.0, accuracy: 8);
      await tester.pump(const Duration(milliseconds: 250));
      ctrl.onFix(lat: double.nan, lon: 9.0, accuracy: 8);
      ctrl.onFix(lat: 47.0, lon: double.infinity, accuracy: 8);
      ctrl.animateMarkerTo(double.nan, 9.0, 8);
      ctrl.animateMarkerTo(47.0001, 9.0, double.nan); // bad accuracy only
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(ctrl.rawFixNotifier.value!.latitude, 47.0);
      expect(ctrl.currentPosition.value!.latitude, closeTo(47.0001, 1e-9));
      expect(ctrl.currentPosition.value!.accuracy, 8);
      expect(moves.every((v) => v.isFinite), isTrue);
    });

    testWidgets('stationary fixes hold the dot; a non-stationary fix moves it', (
      tester,
    ) async {
      final ctrl = NavCameraFollowController(
        vsync: const TestVSync(),
        onMoveCamera: (_, _, _) {},
        onAnimateCamera: (_, _, _, _) {},
      );
      addTearDown(ctrl.dispose);
      final f = LocalFrame(47.0, 9.0);
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      ctrl.onFix(lat: f.lat(0), lon: f.lon(0), accuracy: 8);
      await settle();
      ctrl.onFix(lat: f.lat(10), lon: f.lon(0), accuracy: 8, stationary: true);
      await settle();
      expect(ctrl.currentPosition.value!.latitude, closeTo(f.lat(0), 1e-9));
      expect(ctrl.rawFixNotifier.value!.latitude, closeTo(f.lat(0), 1e-9));

      ctrl.onFix(lat: f.lat(300), lon: f.lon(0), accuracy: 8, stationary: true);
      await settle();
      expect(ctrl.currentPosition.value!.latitude, closeTo(f.lat(0), 1e-9));

      ctrl.onFix(lat: f.lat(45), lon: f.lon(0), accuracy: 8);
      await settle();
      expect(ctrl.currentPosition.value!.latitude, closeTo(f.lat(45), 1e-9));
    });
```

In `test/services/power/mountain_power_engine_test.dart` change the three expectations of the config-builder test: `:126` `expect(bg.geo.distanceFilter, 5.0);` → `expect(bg.geo.distanceFilter, 3.0);`, `:137` `500.0` → `25.0`, `:147` `250.0` → `25.0`; and update the two comments above them to „iOS stationary sleep: veryLow accuracy, 25 m filter (Wave F T2)” / „Android stationary sleep: low accuracy, 25 m filter”. (`buildConfigForTier` still sets the tier's options in the config, so this test keeps covering `providerOptionsForTier` through the config.)

- [ ] **Step 2: run** `cd app && flutter test test/services/power/mountain_power_engine_stationary_test.dart test/services/tracelet_position_source_test.dart test/services/navigation/nav_camera_follow_controller_test.dart test/services/power/mountain_power_engine_test.dart` → compile errors (`accepted`, `onGpsCheckRequested`, `onStatsFrozenChanged`, `setCycling`, `isVehicle`, `providerOptionsForTier`, `parseFixTime`, `cycling:`, `stationary:` are not defined) and, once those exist, the three changed expectations fail.

- [ ] **Step 3a: engine.** Replace `lib/services/power/mountain_power_engine.dart` with:

```dart
import 'dart:collection';
import 'dart:math' as math;

import 'package:wanderer/services/power/mountain_motion_channel.dart';
import 'package:wanderer/util/navigation/nav_fix.dart' show navDistanceM;

enum MountainPowerState {
  movingActive,
  scrambleGrace,
  stationaryCabanaSleep,
  expeditionMoving,
  sosEmergencyMax,
}

enum MountainGpsTier {
  sosMax2m,
  foreground3m,
  background5m,
  expedition12m,
  stationarySleep,
}

class _StepSample {
  const _StepSample(this.at, this.total);
  final DateTime at;
  final int total; // offset-corrected, never decreasing
}

/// The ONE motion authority of a navigation session (Wave F A3): decides
/// standing / walking / vehicle from the step counter (A4) when there is
/// one, else from motion samples and accepted GPS fixes, and maps that to a
/// power state and a GPS tier. tracelet's own stationary machine is
/// disabled (`speedStationaryDelay: 86400`, `TraceletPositionSource`).
///
/// Pure Dart with an injectable clock; the pipeline calls [evaluateTick]
/// every second.
class MountainPowerEngine {
  MountainPowerEngine({
    DateTime Function()? clock,
    this.stationarySleepThreshold = const Duration(seconds: 90),
    this.statsFreezeGrace = const Duration(seconds: 15),
    this.stationaryAnchorRadiusMeters = 8.5,
    this.movingSpeedThresholdMps = 0.4,
    this.autoExpeditionBatteryPercent = 15,
    this.onStateChanged,
    this.onGpsTierChanged,
    this.onStatsFrozenChanged,
    this.onGpsCheckRequested,
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Duration stationarySleepThreshold;
  final Duration statsFreezeGrace;
  final double stationaryAnchorRadiusMeters;
  final double movingSpeedThresholdMps;
  final int autoExpeditionBatteryPercent;
  final void Function(MountainPowerState state)? onStateChanged;
  final void Function(MountainGpsTier tier)? onGpsTierChanged;

  /// Fired whenever [isStatsFrozen] flips (the screen pushes it into the
  /// stats notifier). Evaluated on every input and every [evaluateTick].
  final void Function(bool frozen)? onStatsFrozenChanged;

  /// GPS watchdog while asleep: "take one high-accuracy fix now".
  final void Function()? onGpsCheckRequested;

  // ---- Step counter (A4) ----------------------------------------------------

  /// No steps for this long (and no other movement) = standing.
  static const Duration stepStillWindow = Duration(seconds: 15);

  /// This many steps within [stepMoveWindow] = walking. 10 in 20 s, not 15:
  /// slow uphill walking is ≈ 0.7 steps/s (Correction 18).
  static const Duration stepMoveWindow = Duration(seconds: 20);
  static const int stepMoveMinSteps = 10;

  /// Cadence window, and the shortest span a cadence is computed over.
  static const Duration cadenceWindow = Duration(seconds: 30);
  static const Duration cadenceMinSpan = Duration(seconds: 10);

  /// Samples older than this are dropped (the newest older one stays as base).
  static const Duration stepRetention = Duration(minutes: 5);

  // ---- Without a step counter (A3) -----------------------------------------

  /// Leaving "still" on motion samples alone needs this much continuous
  /// "moving" (a table bump or a phone picked up is shorter).
  static const Duration motionMoveConfirm = Duration(seconds: 20);

  /// Leaving "still" on GPS displacement needs this many consecutive
  /// accepted fixes outside the anchor radius that agree with each other
  /// (within max(20 m, 2 × accuracy)). One jumpy fix used to be enough (T2).
  static const int gpsMoveConsistentFixes = 3;

  /// A GPS speed only says "moving" when the fix is at least this good.
  static const double gpsSpeedMaxAccuracyM = 20;

  // ---- Vehicle (cable car, car) --------------------------------------------

  /// Vehicle = [vehicleConfirmFixes] consecutive accepted fixes faster than
  /// [vehicleMinSpeedMps] with accuracy ≤ [vehicleMaxAccuracyM], ≥
  /// [vehicleMinProgressM] apart first to last, while the cadence is below
  /// [vehicleMaxCadence] (or unknown). 3 m/s is above any sustained hiking
  /// pace and below a cable car (5–6 m/s).
  static const double vehicleMinSpeedMps = 3.0;
  static const double vehicleMaxAccuracyM = 25;
  static const int vehicleConfirmFixes = 3;
  static const double vehicleMinProgressM = 30;
  static const double vehicleMaxCadence = 0.5;

  /// Vehicle ends after [vehicleExitFixes] accepted fixes slower than
  /// [vehicleExitSpeedMps], or at once when the cadence reaches
  /// [vehicleExitCadence] (you got out and walk).
  static const double vehicleExitSpeedMps = 1.5;
  static const int vehicleExitFixes = 3;
  static const double vehicleExitCadence = 1.0;

  // ---- GPS watchdog while asleep -------------------------------------------

  /// First check this long into stationary sleep, then every
  /// [gpsCheckInterval]. Bounds a hole in the track to 2 min if a wake
  /// trigger is missed (T2: 3–16 min holes), at ≈ 2–5 s of GNSS per check.
  static const Duration gpsCheckAfterSleep = Duration(minutes: 10);
  static const Duration gpsCheckInterval = Duration(minutes: 2);

  MountainPowerState _state = MountainPowerState.movingActive;
  MountainGpsTier _gpsTier = MountainGpsTier.foreground3m;

  bool _uiForeground = true;
  bool _userExpeditionMode = false;
  bool _lowBatteryAutoExpedition = false;
  bool _sosActive = false;
  bool _cycling = false;

  bool _hardwareMoving = true;
  DateTime? _lastMovingAt;
  DateTime? _stillSince;
  (double, double)? _stillAnchor;
  DateTime? _motionMovingSince;
  final List<(double, double)> _displacedRun = <(double, double)>[];

  bool _vehicle = false;
  final List<(double, double)> _vehicleRun = <(double, double)>[];
  int _vehicleSlowFixes = 0;

  DateTime? _sleepSince;
  DateTime? _lastGpsCheckAt;
  bool _lastStatsFrozen = false;

  final ListQueue<_StepSample> _stepSamples = ListQueue<_StepSample>();
  bool _stepCounterSeen = false;
  int _stepOffset = 0;
  int? _lastRawStepTotal;
  DateTime? _lastStepAt;

  bool _disposed = false;

  MountainPowerState get state => _state;
  MountainGpsTier get gpsTier => _gpsTier;
  bool get isStationarySleep =>
      _state == MountainPowerState.stationaryCabanaSleep && !_sosActive;
  bool get effectiveExpeditionMode =>
      !_sosActive && (_userExpeditionMode || _lowBatteryAutoExpedition);

  /// True once the hiker has been genuinely motionless for at least
  /// [statsFreezeGrace] (`15s`), freezing moving-time & distance
  /// accumulation even before the `90s` deep GNSS sleep engages.
  bool get isStatsFrozen => _statsFrozenAt(_clock());

  /// Cable car / car (or a bike while cycling and not standing still).
  bool get isVehicle =>
      !_sosActive && (_cycling ? _stillSince == null : _vehicle);

  bool get isCycling => _cycling;

  /// True once a `steps` event arrived (native only sends one with
  /// permission). Always false while cycling: a cyclist takes no steps.
  bool get hasStepCounter => _stepCounterSeen && !_cycling;

  int? get stepsTotal => _stepCounterSeen && _stepSamples.isNotEmpty
      ? _stepSamples.last.total
      : null;

  int? recentSteps(Duration window) =>
      hasStepCounter ? _stepsIn(window, _clock()) : null;

  double? get stepsPerSecond => hasStepCounter ? _cadenceAt(_clock()) : null;

  void setUiForeground(bool foreground) {
    if (_disposed || _uiForeground == foreground) return;
    _uiForeground = foreground;
    _recompute();
  }

  void setExpeditionMode(bool enabled) {
    if (_disposed || _userExpeditionMode == enabled) return;
    _userExpeditionMode = enabled;
    _recompute();
  }

  /// Cycling: no step rules (they would freeze a moving bike), vehicle
  /// whenever not still.
  void setCycling(bool cycling) {
    if (_disposed || _cycling == cycling) return;
    _cycling = cycling;
    _vehicle = false;
    _vehicleRun.clear();
    _vehicleSlowFixes = 0;
    _recompute();
  }

  /// Mandatory safety preemption: active own SOS or responding to a nearby SOS
  /// immediately forces maximum 2m GPS precision and disables stationary sleep.
  void setSosActive(bool active) {
    if (_disposed || _sosActive == active) return;
    _sosActive = active;
    if (active) {
      _stillSince = null;
      _stillAnchor = null;
    }
    _recompute();
  }

  void ingestBatterySnapshot(MountainBatterySnapshot snapshot) {
    if (_disposed) return;
    final shouldAuto =
        snapshot.osLowPowerMode ||
        snapshot.batteryPercent <= autoExpeditionBatteryPercent;
    if (_lowBatteryAutoExpedition == shouldAuto) return;
    _lowBatteryAutoExpedition = shouldAuto;
    _recompute();
  }

  void ingestMotionEvent(MountainMotionEvent event) {
    if (_disposed) return;
    final now = _clock();
    switch (event.kind) {
      case MountainMotionEventKind.baro:
      case MountainMotionEventKind.rot:
        return; // A6/A8 read these from the channel; not a power input.
      case MountainMotionEventKind.steps:
        _ingestSteps(event, now);
        _recompute(now: now);
        return;
      case MountainMotionEventKind.battery:
        final pct = event.batteryPercent;
        if (pct != null) {
          ingestBatterySnapshot(
            MountainBatterySnapshot(
              batteryPercent: pct,
              osLowPowerMode: event.osLowPowerMode ?? false,
            ),
          );
        }
        return;
      case MountainMotionEventKind.stepWake:
        _hardwareMoving = true;
        _markMoving(now);
        _recompute(now: now);
        return;
      case MountainMotionEventKind.motionSample:
        _hardwareMoving = event.isMovingHardware;
        if (hasStepCounter) {
          _recompute(now: now); // the counter decides still/moving
          return;
        }
        if (event.isMovingHardware) {
          if (_stillSince == null) {
            _lastMovingAt = now;
          } else {
            _motionMovingSince ??= now; // confirmed in _recompute
          }
        } else {
          _motionMovingSince = null;
          _stillSince ??= _lastMovingAt ?? now;
        }
        _recompute(now: now);
    }
  }

  /// [accepted] = the fix passed the plausibility gate (A1). A rejected fix
  /// says nothing about motion and only triggers a recompute.
  void ingestGpsFix({
    required double lat,
    required double lon,
    required double speedMps,
    required double accuracyM,
    bool accepted = true,
  }) {
    if (_disposed || !lat.isFinite || !lon.isFinite) return;
    final now = _clock();
    if (!accepted) {
      _recompute(now: now);
      return;
    }
    final acc = accuracyM.isFinite && accuracyM > 0 ? accuracyM : 50.0;
    final speed = speedMps.isFinite && speedMps >= 0 ? speedMps : 0.0;
    _updateVehicle(lat, lon, speed, acc, now);
    if (hasStepCounter) {
      _recompute(now: now); // the legs decide; GPS only detects vehicles
      return;
    }

    // Guard against indoor cabană multipath spikes: if hardware IMU
    // reports motionless and fix accuracy is mediocre (> 14m), the speed
    // is not believed.
    final likelyMultipathSpike = !_hardwareMoving && acc > 14.0;
    final speedSaysMoving =
        speed >= movingSpeedThresholdMps &&
        acc <= gpsSpeedMaxAccuracyM &&
        !likelyMultipathSpike;

    var displacedConfirmed = false;
    final anchor = _stillAnchor;
    final radius = acc > 8.0
        ? (stationaryAnchorRadiusMeters + 0.35 * acc).clamp(8.5, 22.0)
        : stationaryAnchorRadiusMeters;
    if (anchor != null &&
        navDistanceM(anchor.$1, anchor.$2, lat, lon) > radius) {
      if (_displacedRun.isNotEmpty) {
        final p = _displacedRun.last;
        if (navDistanceM(p.$1, p.$2, lat, lon) > math.max(20.0, 2 * acc)) {
          _displacedRun.clear();
        }
      }
      _displacedRun.add((lat, lon));
      displacedConfirmed = _displacedRun.length >= gpsMoveConsistentFixes;
    } else {
      _displacedRun.clear();
    }

    if (speedSaysMoving || displacedConfirmed) {
      _hardwareMoving = true;
      _markMoving(now);
    } else {
      _stillSince ??= _lastMovingAt ?? now;
      _stillAnchor ??= (lat, lon);
    }
    _recompute(now: now);
  }

  void evaluateTick() {
    if (_disposed) return;
    _recompute(now: _clock());
  }

  // ---------------------------------------------------------------------------

  void _markMoving(DateTime at) {
    final lm = _lastMovingAt;
    _lastMovingAt = lm == null || at.isAfter(lm) ? at : lm;
    _stillSince = null;
    _stillAnchor = null;
    _motionMovingSince = null;
    _displacedRun.clear();
  }

  bool _statsFrozenAt(DateTime ts) {
    if (_sosActive) return false;
    if (_state == MountainPowerState.stationaryCabanaSleep) return true;
    final since = _stillSince;
    if (since == null) return false;
    return ts.difference(since) >= statsFreezeGrace;
  }

  void _ingestSteps(MountainMotionEvent event, DateTime now) {
    final raw = event.stepsTotal;
    if (raw == null || raw < 0) return;
    final lastRaw = _lastRawStepTotal;
    if (lastRaw != null && raw < lastRaw) _stepOffset += lastRaw;
    _lastRawStepTotal = raw;
    final total = raw + _stepOffset;
    final prev = _stepSamples.isEmpty ? null : _stepSamples.last;
    var at = event.at ?? now;
    if (prev != null && at.isBefore(prev.at)) at = prev.at; // out of order
    if (prev != null && total > prev.total) _lastStepAt = at;
    _stepSamples.addLast(_StepSample(at, total));
    _stepCounterSeen = true;
    while (_stepSamples.length > 1 &&
        now.difference(_stepSamples.elementAt(1).at) > stepRetention) {
      _stepSamples.removeFirst();
    }
  }

  int _stepsIn(Duration window, DateTime now) {
    if (_stepSamples.isEmpty) return 0;
    final from = now.subtract(window);
    var base = _stepSamples.first.total;
    for (final s in _stepSamples) {
      if (s.at.isAfter(from)) break;
      base = s.total;
    }
    return math.max(0, _stepSamples.last.total - base);
  }

  double? _cadenceAt(DateTime now) {
    if (_stepSamples.isEmpty) return null;
    final from = now.subtract(cadenceWindow);
    var base = _stepSamples.first;
    for (final s in _stepSamples) {
      if (s.at.isAfter(from)) break;
      base = s;
    }
    final span = base.at.isBefore(from)
        ? cadenceWindow
        : now.difference(base.at);
    if (span < cadenceMinSpan) return null;
    final steps = math.max(0, _stepSamples.last.total - base.total);
    return steps / (span.inMilliseconds / 1000.0);
  }

  /// With a counter the legs decide: moving on ≥ 10 steps in 20 s, still
  /// once 15 s passed with no step and no other movement.
  void _applyStepRule(DateTime now) {
    if (!hasStepCounter || _sosActive) return;
    if (_stepsIn(stepMoveWindow, now) >= stepMoveMinSteps) {
      _markMoving(_lastStepAt ?? now);
      return;
    }
    if (_stillSince != null || _stepsIn(stepStillWindow, now) != 0) return;
    final lm = _lastMovingAt;
    if (lm != null && now.difference(lm) < stepStillWindow) return;
    final ls = _lastStepAt;
    _stillSince = switch ((ls, lm)) {
      (null, null) => now,
      (final DateTime a, null) => a,
      (null, final DateTime b) => b,
      (final DateTime a, final DateTime b) => a.isAfter(b) ? a : b,
    };
  }

  void _updateVehicle(
    double lat,
    double lon,
    double speed,
    double acc,
    DateTime now,
  ) {
    if (_cycling) return;
    final cadence = hasStepCounter ? _cadenceAt(now) : null;
    if (!_vehicle) {
      final fast =
          speed > vehicleMinSpeedMps &&
          acc <= vehicleMaxAccuracyM &&
          (cadence == null || cadence < vehicleMaxCadence);
      if (!fast) {
        _vehicleRun.clear();
        return;
      }
      _vehicleRun.add((lat, lon));
      if (_vehicleRun.length >= vehicleConfirmFixes) {
        final first = _vehicleRun.first;
        if (navDistanceM(first.$1, first.$2, lat, lon) >=
            vehicleMinProgressM) {
          _vehicle = true;
          _vehicleRun.clear();
          _vehicleSlowFixes = 0;
        }
      }
      return;
    }
    if (cadence != null && cadence >= vehicleExitCadence) {
      _vehicle = false;
      _vehicleSlowFixes = 0;
      return;
    }
    if (speed < vehicleExitSpeedMps) {
      _vehicleSlowFixes++;
      if (_vehicleSlowFixes >= vehicleExitFixes) {
        _vehicle = false;
        _vehicleSlowFixes = 0;
      }
    } else {
      _vehicleSlowFixes = 0;
    }
  }

  void _recompute({DateTime? now}) {
    final ts = now ?? _clock();

    if (!_sosActive) {
      if (isVehicle && !_cycling) {
        _markMoving(ts);
      } else if (hasStepCounter) {
        _applyStepRule(ts);
      } else {
        final since = _motionMovingSince;
        if (_stillSince != null &&
            _hardwareMoving &&
            since != null &&
            ts.difference(since) >= motionMoveConfirm) {
          _markMoving(ts);
        }
      }
    }

    final MountainPowerState nextState;
    final MountainGpsTier nextTier;

    if (_sosActive) {
      nextState = MountainPowerState.sosEmergencyMax;
      nextTier = MountainGpsTier.sosMax2m;
    } else {
      final stillElapsed = _stillSince == null
          ? Duration.zero
          : ts.difference(_stillSince!);
      if (_stillSince != null && stillElapsed >= stationarySleepThreshold) {
        nextState = MountainPowerState.stationaryCabanaSleep;
        nextTier = MountainGpsTier.stationarySleep;
      } else if (_stillSince != null) {
        nextState = MountainPowerState.scrambleGrace;
        nextTier = _movingTier();
      } else if (effectiveExpeditionMode) {
        nextState = MountainPowerState.expeditionMoving;
        nextTier = MountainGpsTier.expedition12m;
      } else {
        nextState = MountainPowerState.movingActive;
        nextTier = _movingTier();
      }
    }

    final stateChanged = nextState != _state;
    final tierChanged = nextTier != _gpsTier;
    _state = nextState;
    _gpsTier = nextTier;

    var checkNow = false;
    if (nextState == MountainPowerState.stationaryCabanaSleep) {
      final sleepSince = _sleepSince ??= ts;
      if (ts.difference(sleepSince) >= gpsCheckAfterSleep) {
        final last = _lastGpsCheckAt;
        if (last == null || ts.difference(last) >= gpsCheckInterval) {
          _lastGpsCheckAt = ts;
          checkNow = true;
        }
      }
    } else {
      _sleepSince = null;
      _lastGpsCheckAt = null;
    }

    final frozen = _statsFrozenAt(ts);
    final frozenChanged = frozen != _lastStatsFrozen;
    _lastStatsFrozen = frozen;

    if (tierChanged) {
      onGpsTierChanged?.call(nextTier);
    }
    if (stateChanged) {
      onStateChanged?.call(nextState);
    }
    if (frozenChanged) {
      onStatsFrozenChanged?.call(frozen);
    }
    if (checkNow) {
      onGpsCheckRequested?.call();
    }
  }

  MountainGpsTier _movingTier() {
    if (effectiveExpeditionMode) return MountainGpsTier.expedition12m;
    return _uiForeground
        ? MountainGpsTier.foreground3m
        : MountainGpsTier.background5m;
  }

  void dispose() {
    _disposed = true;
  }
}
```

- [ ] **Step 3b: position source.** Replace `lib/services/tracelet_position_source.dart` with:

```dart
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:tracelet/tracelet.dart' as tl;
import 'package:wanderer/provider/foreground_position_stream_provider.dart'
    show LocationMarkerPosition;
import 'package:wanderer/services/power/mountain_power_engine.dart'
    show MountainGpsTier;

/// Seed [geo.Position] for [TraceletPositionSource.start] from an
/// already-resolved marker position. Altitude/speed aren't tracked by
/// [LocationMarkerPosition], so they're zeroed rather than left stale.
geo.Position seedPositionFrom(LocationMarkerPosition pos) => geo.Position(
  latitude: pos.latitude,
  longitude: pos.longitude,
  altitude: 0,
  altitudeAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
  heading: pos.heading ?? 0,
  headingAccuracy: pos.headingAccuracy ?? 0,
  accuracy: pos.accuracy,
  timestamp: DateTime.now(),
);

/// Whether [pos] carries a real altitude, as opposed to the "no altitude"
/// placeholder both [seedPositionFrom] and geolocator express as
/// `altitude == 0` with `altitudeAccuracy == 0`. Every consumer that anchors
/// or diffs elevation must ask this — anchoring on a fabricated 0 turns the
/// next real reading into a full-absolute-altitude climb (see the
/// `recording-elevation-gain-jump` debug session).
///
/// Not `altitudeAccuracy > 0` alone: Android reports vertical accuracy only on
/// API 26+, and this app supports API 21+, so that would disable elevation
/// tracking outright on older devices.
bool hasUsableAltitude(geo.Position pos) =>
    pos.altitude.isFinite && (pos.altitudeAccuracy > 0 || pos.altitude != 0);

/// Bridges tracelet's location engine into a [geo.Position] stream, so the
/// navigation screen's existing consumers stay type-compatible.
///
/// One native session drives both recording/stats and the live UI. GPS tiers
/// (accuracy + distance filter) are changed IN PLACE with
/// `Tracelet.updateLocationProviderOptions` — never with `setConfig`, which
/// restarts the whole native pipeline whenever a location key changes (Wave F
/// T11: 40+ GPS restarts in 5 h on Android).
///
/// Lifecycle: [start] once in initState, [setForeground] from
/// `didChangeAppLifecycleState`, [dispose] in dispose().
class TraceletPositionSource {
  final _controller = StreamController<geo.Position>.broadcast();
  final _movingController = StreamController<bool>.broadcast();
  StreamSubscription<tl.Location>? _locationSub;
  StreamSubscription<tl.SpeedMotionEvent>? _motionSub;

  String? _notificationTitle;
  String? _notificationText;

  bool _foreground = true;
  bool _cycling = false;
  MountainGpsTier _currentTier = MountainGpsTier.foreground3m;

  /// Provider options actually applied natively (null = the `ready()`
  /// baseline, i.e. the foreground3m options).
  (tl.DesiredAccuracy, double)? _appliedOptions;

  /// Set when the native provider options changed (and on start): the next
  /// fix is a "first fix after a tier change" for the plausibility gate.
  bool _tierChangePending = false;

  /// uuid of the last emitted location, to drop the duplicate a one-shot
  /// [requestSingleFix] may also deliver through `onLocation`.
  String? _lastUuid;

  Stream<geo.Position> get stream => _controller.stream;

  /// Still exposed for compatibility; nothing in the app listens to it.
  /// The power engine (`MountainPowerEngine`) is the only motion authority.
  Stream<bool> get isMovingStream => _movingController.stream;

  MountainGpsTier get currentTier => _currentTier;
  bool get isCycling => _cycling;

  /// tracelet's native implied-speed gate. 6 m/s (21.6 km/h) for hiking:
  /// above any running pace, below the 20–25 km/h multipath steps of the
  /// 2026-11-21 recording (T1). Cycling keeps 15 m/s (54 km/h).
  static const int hikingMaxImpliedSpeedMps = 6;
  static const int cyclingMaxImpliedSpeedMps = 15;

  /// Never let tracelet's own speed state machine reach STATIONARY: its
  /// periodic mode (one coarse fix every 300 s) fought the app's sleep tier
  /// and left 3–16 min holes in the track (T2). There is no "disabled"
  /// stationary mode in tracelet 3.8.8, so the slowing delay is set to 24 h.
  static const int disabledStationaryDelayS = 86400;

  /// Pedestrian-tuned rejection of bad fixes, shared by every tier.
  ///
  /// tracelet's own defaults are vehicle-scale — `maxImpliedSpeed: 80` (288
  /// km/h) and `trackingAccuracyThreshold: 100` m can never be tripped by a
  /// walker, and the default `policy: adjust` *corrects and records* a
  /// breaching fix rather than dropping it. Left at those defaults, multipath
  /// spikes in a street canyon land in the breadcrumb verbatim and the saved
  /// track becomes a starburst — see the `recording-gps-jitter-still` debug
  /// session.
  ///
  /// One builder, not per-tier literals, because the presets inherit
  /// *different* filters: `highAccuracy` enables the Kalman filter,
  /// `balanced` disables it. Every tier gets the same filter.
  ///
  /// 30 m rather than a tighter urban ceiling: most recording happens outdoors
  /// in non-urban terrain, where conifer canopy and gorges routinely report
  /// 15–25 m, and dropping those would empty the track instead of cleaning it.
  /// The accuracy ceiling is the weaker of the two gates anyway — multipath
  /// spikes frequently report optimistic accuracy — so `maxImpliedSpeed` is
  /// what actually catches them: [hikingMaxImpliedSpeedMps] for walking,
  /// [cyclingMaxImpliedSpeedMps] for a fast bike descent. The Dart gate
  /// (`util/navigation/fix_plausibility_gate.dart`, A1) is the second,
  /// stricter layer.
  static tl.LocationFilter locationFilterFor({required bool cycling}) =>
      tl.LocationFilter(
        trackingAccuracyThreshold: 30, // m
        maxImpliedSpeed: cycling
            ? cyclingMaxImpliedSpeedMps
            : hikingMaxImpliedSpeedMps,
        policy: tl.LocationFilterPolicy.ignore,
        rejectMockLocations: true,
        // Off since Wave F: StepKalmanFilter (A7) is the only smoother. Two
        // filters in series hand A7 time-correlated fixes, which its
        // innovation test assumes are independent (02-amendments AM-3).
        useKalmanFilter: false,
      );

  /// One motion block for every tier, so a tier change never touches a
  /// motion key (motion keys restart the native pipeline).
  static const _pedestrianMotionConfig = tl.MotionConfig(
    disableMotionActivityUpdates: true,
    motionDetectionMode: tl.MotionDetectionMode.speed,
    speedMovingThreshold: 0.4,
    speedStationaryDelay: disabledStationaryDelayS,
    stationaryTrackingMode: tl.StationaryTrackingMode.periodic,
    stationaryPeriodicInterval: 300,
    stationaryPeriodicAccuracy: tl.DesiredAccuracy.low,
  );

  /// Native provider options per tier. `foreground3m` and `background5m`
  /// are deliberately identical so screen on/off changes nothing natively.
  /// Sleep: 25 m on both platforms (was 500 m iOS / 250 m Android, T2);
  /// accuracy stays coarse so GNSS is off while you sit.
  @visibleForTesting
  static (tl.DesiredAccuracy, double) providerOptionsForTier(
    MountainGpsTier tier, {
    TargetPlatform? platform,
  }) {
    final effPlatform = platform ?? defaultTargetPlatform;
    return switch (tier) {
      MountainGpsTier.sosMax2m => (tl.DesiredAccuracy.high, 2.0),
      MountainGpsTier.foreground3m => (tl.DesiredAccuracy.high, 3.0),
      MountainGpsTier.background5m => (tl.DesiredAccuracy.high, 3.0),
      MountainGpsTier.expedition12m => (tl.DesiredAccuracy.high, 12.0),
      MountainGpsTier.stationarySleep =>
        effPlatform == TargetPlatform.iOS
            ? (tl.DesiredAccuracy.veryLow, 25.0)
            : (tl.DesiredAccuracy.low, 25.0),
    };
  }

  @visibleForTesting
  static tl.Config buildConfigForTier({
    required MountainGpsTier tier,
    required String notificationTitle,
    required String notificationText,
    TargetPlatform? platform,
    bool cycling = false,
  }) {
    final base = tl.Config.highAccuracy();
    final (accuracy, distanceFilter) = providerOptionsForTier(
      tier,
      platform: platform,
    );
    return base.copyWith(
      geo: base.geo.copyWith(
        desiredAccuracy: accuracy,
        distanceFilter: distanceFilter,
        enableDeadReckoning: false,
        filter: locationFilterFor(cycling: cycling),
      ),
      motion: _pedestrianMotionConfig,
      app: const tl.AppConfig(stopOnTerminate: false),
      // tracelet's native default lets iOS pause location updates by itself
      // (ConfigManager.swift:574), and a paused manager does not resume on
      // its own: a likely part of the 3–16 min holes (T2, 02-amendments AM-2).
      ios: const tl.IosConfig(
        pausesLocationUpdatesAutomatically: false,
        activityType: tl.LocationActivityType.otherNavigation,
      ),
      android: base.android.copyWith(
        foregroundService: _foregroundServiceConfigFor(
          notificationTitle,
          notificationText,
        ),
      ),
    );
  }

  /// The `ready()` baseline. Every `setConfig` this class sends uses the
  /// baseline too, so no location/motion key ever differs from what is
  /// persisted natively and no restart is triggered.
  tl.Config _baselineConfig() => buildConfigForTier(
    tier: MountainGpsTier.foreground3m,
    notificationTitle: _notificationTitle!,
    notificationText: _notificationText!,
    cycling: _cycling,
  );

  static tl.ForegroundServiceConfig _foregroundServiceConfigFor(
    String notificationTitle,
    String notificationText,
  ) => tl.ForegroundServiceConfig(
    channelId: 'wanderer_tracking',
    channelName: 'Wanderer Tracking',
    notificationTitle: notificationTitle,
    notificationText: notificationText,
    notificationSmallIcon: 'ic_notification_icon',
  );

  Future<void> start({
    required String notificationTitle,
    required String notificationText,
    geo.Position? seed,
  }) async {
    _notificationTitle = notificationTitle;
    _notificationText = notificationText;
    _locationSub = tl.Tracelet.onLocation(_onLocation);
    _motionSub = tl.Tracelet.onSpeedMotionChange(_onSpeedMotionChange);

    // Emit the caller's fix immediately so the live marker isn't blank through
    // tracelet's cold GPS acquisition; overwritten by the first `_onLocation`.
    if (seed != null && !_controller.isClosed) {
      _controller.add(seed);
    }

    await ensureReady(
      notificationTitle: notificationTitle,
      notificationText: notificationText,
      cycling: _cycling,
    );
    await tl.Tracelet.start();
    // A speed state persisted by an older session must not resume as
    // STATIONARY (periodic coarse fixes).
    try {
      await tl.Tracelet.changePace(true);
    } catch (_) {}
    _appliedOptions = null;
    _tierChangePending = true; // first fix of a session is a cold fix
    await _syncProviderOptions();
  }

  /// Brings tracelet's native SDK to its `ready` state with the foreground
  /// profile, without subscribing to anything or starting a session.
  ///
  /// This is a precondition for reading tracelet's store, not just for
  /// tracking: the native SDK answers `getLocations()` with an empty list until
  /// `ready()` has run in the current process, and does so as an ordinary
  /// success rather than an error. A relaunch after the process was killed is a
  /// fresh process, so `session_gap_backfill.dart` has to ready the SDK itself
  /// before it can see the fixes recorded while the app was dead.
  ///
  /// Idempotent in practice — every recording after the first in a process
  /// calls `ready()` again through [start] — but not free: with a session
  /// enabled natively, `ready()` re-enters it.
  static Future<void> ensureReady({
    required String notificationTitle,
    required String notificationText,
    bool cycling = false,
  }) async {
    // Must happen before the service exists: on Android 13+ the
    // foreground-service notification is suppressed without
    // POST_NOTIFICATIONS, and granting it later doesn't surface the running
    // service's notification retroactively.
    await _ensureNotificationPermission();

    await tl.Tracelet.ready(
      buildConfigForTier(
        tier: MountainGpsTier.foreground3m,
        notificationTitle: notificationTitle,
        notificationText: notificationText,
        cycling: cycling,
      ),
    );
  }

  /// Best-effort POST_NOTIFICATIONS request; a no-op below Android 13 and on
  /// iOS. Failures are swallowed: a denied permission costs visibility of the
  /// foreground-service notification, never the recording itself.
  static Future<void> _ensureNotificationPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    } catch (_) {}
  }

  /// Foreground and background now share provider options, so this only
  /// changes the tier bookkeeping; nothing native happens on screen on/off.
  Future<void> setForeground(bool foreground) async {
    _foreground = foreground;
    if (_currentTier == MountainGpsTier.foreground3m ||
        _currentTier == MountainGpsTier.background5m) {
      await applyGpsTier(
        _foreground
            ? MountainGpsTier.foreground3m
            : MountainGpsTier.background5m,
      );
    }
  }

  /// Applies [tier] in place. Returns true when the native provider options
  /// actually changed (the caller logs it; the next fix is gated as a "first
  /// fix after a tier change").
  Future<bool> applyGpsTier(MountainGpsTier tier) async {
    if (_currentTier == tier) return false;
    _currentTier = tier;
    return _syncProviderOptions();
  }

  /// Cycling switches tracelet's native implied-speed gate (6 → 15 m/s).
  /// `maxImpliedSpeed` is a tuning key: iOS applies it without restarting
  /// the pipeline (`TraceletSdk.setConfig` tuningKeys).
  Future<void> setCycling(bool cycling) async {
    if (_cycling == cycling) return;
    _cycling = cycling;
    if (_locationSub == null) return; // start() applies it via ready()
    try {
      await tl.Tracelet.setConfig(
        tl.Config(geo: tl.GeoConfig(filter: locationFilterFor(cycling: cycling))),
      );
    } catch (_) {}
  }

  /// Returns and clears the "provider options changed" flag. Read once per
  /// fix by `NavFixPipeline`.
  bool consumeTierChange() {
    final v = _tierChangePending;
    _tierChangePending = false;
    return v;
  }

  /// One high-accuracy fix while the sleep tier keeps GNSS off (GPS
  /// watchdog, A3). The result goes through the normal stream.
  Future<void> requestSingleFix() async {
    if (_locationSub == null) return;
    try {
      final loc = await tl.Tracelet.getCurrentPosition(
        desiredAccuracy: tl.DesiredAccuracy.high,
        timeout: 30,
        persist: false,
        samples: 1,
      );
      _onLocation(loc);
    } catch (_) {}
  }

  Future<bool> _syncProviderOptions() async {
    if (_locationSub == null ||
        _notificationTitle == null ||
        _notificationText == null) {
      return false;
    }
    final wanted = providerOptionsForTier(_currentTier);
    final current =
        _appliedOptions ??
        providerOptionsForTier(MountainGpsTier.foreground3m);
    if (wanted == current) return false;
    bool ok;
    try {
      ok = await tl.Tracelet.updateLocationProviderOptions(
        desiredAccuracy: wanted.$1,
        distanceFilter: wanted.$2,
      );
    } catch (_) {
      ok = false;
    }
    if (ok) {
      _appliedOptions = wanted;
      _tierChangePending = true;
    }
    return ok;
  }

  /// Rewrites the running session's notification body, leaving the tracking
  /// profile untouched (the baseline config carries no location/motion key
  /// change, so no restart). A no-op before [start].
  Future<void> setNotificationText(String text) async {
    if (_locationSub == null || _notificationText == text) return;
    _notificationText = text;
    await _pushNotificationConfig();
  }

  /// Rewrites both the running session's notification title and body and
  /// reposts the Android foreground-service notification without restarting the
  /// tracking pipeline. A no-op before [start].
  Future<void> setNotificationTitleAndText(String title, String text) async {
    if (_locationSub == null ||
        (_notificationTitle == title && _notificationText == text)) {
      return;
    }
    _notificationTitle = title;
    _notificationText = text;
    await _pushNotificationConfig();
  }

  Future<void> _pushNotificationConfig() async {
    await tl.Tracelet.setConfig(_baselineConfig());
    if (Platform.isAndroid) {
      await tl.Tracelet.updateNotification();
    }
    // Re-assert an in-place override (cheap no-op when on the baseline).
    final applied = _appliedOptions;
    if (applied != null) {
      try {
        await tl.Tracelet.updateLocationProviderOptions(
          desiredAccuracy: applied.$1,
          distanceFilter: applied.$2,
        );
      } catch (_) {}
    }
  }

  /// Parses tracelet's ISO-8601 fix time. Unparseable → [now]; a fix "from
  /// the future" (clock skew, > 2 s ahead) is clamped to [now].
  @visibleForTesting
  static DateTime parseFixTime(String iso, DateTime now) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return now;
    final local = parsed.toLocal();
    if (local.isAfter(now.add(const Duration(seconds: 2)))) return now;
    return local;
  }

  void _onLocation(tl.Location location) {
    if (_controller.isClosed) return;
    final uuid = location.uuid;
    if (uuid.isNotEmpty && uuid == _lastUuid) return;
    _lastUuid = uuid;
    final c = location.coords;
    _controller.add(
      geo.Position(
        latitude: c.latitude,
        longitude: c.longitude,
        altitude: c.altitude,
        altitudeAccuracy: c.altitudeAccuracy,
        speed: c.speed,
        speedAccuracy: c.speedAccuracy,
        heading: c.heading,
        headingAccuracy: c.headingAccuracy,
        accuracy: c.accuracy,
        timestamp: parseFixTime(location.timestamp, DateTime.now()),
      ),
    );
  }

  /// `slowing` counts as moving. Kept for compatibility only: with
  /// `speedStationaryDelay: 86400` tracelet never reaches `stationary`.
  void _onSpeedMotionChange(tl.SpeedMotionEvent event) {
    if (_movingController.isClosed) return;
    _movingController.add(event.state != tl.SpeedMotionState.stationary);
  }

  /// Tear down the Dart-side listeners but leave the native session running,
  /// for when the screen goes away mid-recording (task swiped off recents,
  /// route popped). `stopOnTerminate: false` keeps tracelet recording through
  /// it; the startup reconciliation in `main.dart` then owns the session,
  /// resuming it or calling [stopOrphanedTracking].
  Future<void> detach() async {
    await _locationSub?.cancel();
    _locationSub = null;
    await _motionSub?.cancel();
    _motionSub = null;
    await _controller.close();
    await _movingController.close();
  }

  /// Tear down everything, native tracking session included. Only correct when
  /// the session is genuinely over — use [detach] otherwise.
  Future<void> dispose() async {
    await detach();
    await tl.Tracelet.stop();
  }

  /// Whether a native tracking session is currently running — true after the
  /// app process was killed while `stopOnTerminate: false` kept tracelet
  /// recording, so relaunching should drop straight back into the live session
  /// rather than offering a resume prompt. False when the state can't be read.
  static Future<bool> isTracking() async {
    try {
      return (await tl.Tracelet.getState()).enabled;
    } catch (_) {
      return false;
    }
  }

  /// Best-effort stop of a session left running by a killed app process. When
  /// the persisted session row is dropped rather than resumed, nothing else
  /// ever tells the native service to stop. Called from the startup
  /// reconciliation in `main.dart`; a no-op when nothing is running.
  static Future<void> stopOrphanedTracking() async {
    try {
      await tl.Tracelet.stop();
    } catch (_) {}
  }
}
```

- [ ] **Step 3c: camera follow.** In `lib/services/navigation/nav_camera_follow_controller.dart` replace `onFix` (`:128-152`) and `animateMarkerTo` (`:156-163`) with the code below. **Keep the `headingAccuracy:` expression exactly as it is in the file when you edit** (A6 changes it in parallel; if A6 landed first, its expression stays).

```dart
  /// Records a new fix, publishes [rawFixNotifier], and starts the 200 ms
  /// position tween toward it. [stationary] (the filter's zero-velocity
  /// state, and not a gate re-anchor — the caller passes
  /// `f.stationary && !reanchored`) holds the dot where it is: GPS drift
  /// while you sit never moves it. Non-finite coordinates are ignored.
  void onFix({
    required double lat,
    required double lon,
    required double accuracy,
    double? gpsHeading,
    double? gpsSpeed,
    double deadbandDeg = 0.5,
    bool stationary = false,
  }) {
    if (!lat.isFinite || !lon.isFinite) return;
    final acc = accuracy.isFinite && accuracy >= 0 ? accuracy : _animAccuracy;
    final heldLat = _animTargetLat;
    final heldLon = _animTargetLon;
    var hold = false;
    var outLat = lat;
    var outLon = lon;
    if (stationary && heldLat != null && heldLon != null) {
      hold = true;
      outLat = heldLat;
      outLon = heldLon;
    }
    rawFixNotifier.value = LocationMarkerPosition(
      latitude: outLat,
      longitude: outLon,
      accuracy: acc,
      heading: _smoothedHeading,
      headingAccuracy: _smoothedHeading == null ? null : 0,
    );
    if (hold) {
      _animAccuracy = acc;
    } else {
      animateMarkerTo(lat, lon, acc);
    }
    if (_smoothedHeading == null &&
        gpsHeading != null &&
        gpsHeading.isFinite &&
        gpsHeading >= 0 &&
        gpsSpeed != null &&
        gpsSpeed > 0.5) {
      onHeading(gpsHeading, deadbandDeg: deadbandDeg);
    }
  }

  /// Smoothly interpolates the live map marker (and camera when following) to
  /// `[lat, lon]` — also called by the 1 Hz pace coaster during weak GPS.
  /// Non-finite coordinates are ignored; a non-finite accuracy keeps the
  /// previous one.
  void animateMarkerTo(double lat, double lon, double accuracy) {
    if (!lat.isFinite || !lon.isFinite) return;
    final startLat = _lastLat;
    final startLon = _lastLon;
    _animStartLat = startLat != null && startLat.isFinite ? startLat : lat;
    _animStartLon = startLon != null && startLon.isFinite ? startLon : lon;
    _animTargetLat = lat;
    _animTargetLon = lon;
    if (accuracy.isFinite && accuracy >= 0) _animAccuracy = accuracy;
    _positionAnimController.forward(from: 0);
  }
```

Replace the two `lerpDouble` lines of `_applyAnimatedFrame` (`:286-287`) with:

```dart
    final t = _positionCurve.value;
    final nextLat = lerpDouble(_animStartLat, targetLat, t);
    final nextLon = lerpDouble(_animStartLon, targetLon, t);
    if (nextLat == null ||
        nextLon == null ||
        !nextLat.isFinite ||
        !nextLon.isFinite) {
      return; // never publish or push a non-finite frame (T5)
    }
    _lastLat = nextLat;
    _lastLon = nextLon;
```

- [ ] **Step 3d: screen wiring** (`routes/navigation_screen.dart`, owned block `:528-548`). Add `import 'package:wanderer/util/navigation/nav_trace.dart';` to the import block (additive). Replace the `onGpsTierChanged:` argument (`:545-547`) with:

```dart
      onGpsTierChanged: (tier) {
        NavTrace.instance.event('tier', {
          'from': _positionSource.currentTier.name,
          'to': tier.name,
        });
        unawaited(_positionSource.applyGpsTier(tier));
      },
      // Pushes the 15 s freeze the moment it happens (the 1 s pipeline tick
      // evaluates the engine), not only on the 90 s state change.
      onStatsFrozenChanged: (frozen) => _statsNotifier.setStationary(frozen),
      onGpsCheckRequested: () {
        NavTrace.instance.event('gps_check');
        unawaited(_positionSource.requestSingleFix());
      },
```

Leave `onStateChanged` as it is (its `setStationary(_powerEngine.isStatsFrozen)` is now redundant but harmless and idempotent).

- [ ] **Step 4: run** `cd app && flutter test test/services/power/ test/services/tracelet_position_source_test.dart test/services/navigation/nav_camera_follow_controller_test.dart` → `All tests passed!`
- [ ] **Step 5:** `cd app && flutter analyze lib/services/power/mountain_power_engine.dart lib/services/tracelet_position_source.dart lib/services/navigation/nav_camera_follow_controller.dart lib/routes/navigation_screen.dart test/services/power/mountain_power_engine_stationary_test.dart test/services/tracelet_position_source_test.dart test/services/navigation/nav_camera_follow_controller_test.dart test/services/power/mountain_power_engine_test.dart` → `No issues found!`

**Must not change:** the SOS preemption (`setSosActive`), expedition / low-battery logic, the 90 s sleep threshold, `stopOnTerminate: false`, the foreground-service notification channel, `detach` / `dispose` / `isTracking` / `stopOrphanedTracking`, `hasUsableAltitude` and `seedPositionFrom`.

**Device check (field):** Android `adb shell dumpsys location | grep -i fused` before/after 30 min of screen on/off: no new fused request per screen toggle (only per real tier change, Open question 1). iOS: no "location pipeline restart" lines in the Xcode console when locking the screen.

**References:** tracelet 3.8.8 `Tracelet.updateLocationProviderOptions` (`lib/src/tracelet.dart:749`), `Tracelet.changePace` (`:719`), `Tracelet.getCurrentPosition` (`:616`), `MotionConfig.speedStationaryDelay` (`lib/src/models/config.dart:1904`), iOS `TraceletSdk.setConfig` restart keys (`TraceletSdk.swift:1040-1110`); main plan T2, T5, T9, T11.

---

## Task A2: one clean position for everything (pipeline + consumers)

**Files:**
- Create `lib/util/navigation/nav_fix_pipeline.dart` (`NavFixPipeline`, `NavFixResult`, `navFixFromPosition`, `motionModeOf`, `StrideStore`).
- Modify `lib/provider/navigation_provider.dart` (`onPosition(..., DateTime? time)`; new top-level `buildBreadcrumbGpx`).
- Modify `lib/provider/navigation_stats_provider.dart` (`onFilteredFix`, minimum distance step; `onPosition` delegates).
- Modify `lib/routes/navigation_screen.dart`: the field list (one line next to `_powerEngine`, `:360`), two import lines, and **only** the per-fix block `:749-845` (from the `// Single stream drives …` comment above `_sub = _positionStream.listen(` to the end of its `onError`).
- (The fix-timestamp parsing and the cycling filter of `tracelet_position_source.dart` already landed with A3's full file.)
- Tests: create `test/util/navigation/nav_fix_pipeline_test.dart`, `test/provider/navigation_breadcrumb_gpx_test.dart`, `test/provider/navigation_stats_filtered_fix_test.dart`.

**Interfaces:**
- Produces: `NavFixPipeline` (`onPosition`, `tick`, `setCycling`, `loadStride`, `dispose`, `lastFiltered`, `lastAcceptedRaw`, `isCycling`, `strideM`), `NavFixResult`, `navFixFromPosition`, `motionModeOf`, `StrideStore` (`nav_stride.json`); `Navigation.onPosition(..., {DateTime? time})`; `Gpx buildBreadcrumbGpx(List<Wpt>, {Duration maxGap, double maxSpeedMps})`; `NavigationStatsNotifier.onFilteredFix(FilteredFix, {bool reanchor = false})`, `NavigationStatsNotifier.minDistanceStepM`.
- Consumes: A1 gate, A7 filter, A5 trace, A3/A4 engine + position source (`consumeTierChange`, `setCycling`), A4 `askStepPermissionOnce`.
- G3 consumes `FilteredFix` through `_trackProgress.onFilteredFix(f)` (C-8, integration TODO); G2 reads `_lastRawSelfFix` (now the filtered fix with its own time, Contract notes C-9).

**Current code:**
- `routes/navigation_screen.dart:754-845` (quoted in the Codebase primer): every raw fix goes straight to the engine, `_lastRawSelfFix` (`timestampMs: DateTime.now()`), fusion, breadcrumb, stats, camera, matcher and live sync.
- `provider/navigation_provider.dart:163-171`: `Wpt(..., time: DateTime.now())`.
- `provider/navigation_stats_provider.dart:189-253` `onPosition(geo.Position)`: adds every raw step (no minimum), speed from `pos.speed`.
- `util/gpx/gpx.dart:48` `buildGpxFromPoints` puts every point in one `trkseg`; `computeTrailMetrics` sums per segment, so segments are how holes and jumps stay out of the saved distance.

**Order of operations per fix (exact; this is the contract for the handler):**
0. `result = _fixPipeline.onPosition(pos)`. Inside: **seed** (`identical(pos, widget.initialPosition)`, first time only) → returned as a display-only result (`isSeed`), nothing else runs. Otherwise: (1) `consumeTierChange()` → `gate.markTierChange()` and the filter's `afterTierChange` for the next fix that reaches it; (2) `steps = engine.recentSteps(now − lastAccepted.time)` (null without a counter or before the first accepted fix); (3) `gate.evaluate(raw, steps, vehicle: engine.isVehicle)`; (4) `NavTrace.fix(raw, verdict)` — **every** raw fix is traced; (5) `engine.ingestGpsFix(..., accepted: verdict.accepted)` for every valid fix; (6) rejected → return (no filtered fix); (7) `reanchored` → `kalman.reset()`; (8) `kalman.update(raw, mode: motionModeOf(engine), stepsPerSecond, afterTierChange)`; null → `NavTrace.event('kf_reject')` and return; (9) store `lastAcceptedRaw` / `lastFiltered`, feed stride learning.
1. Handler: `f = result.filtered`; **null → return**: a rejected fix never reaches fusion, breadcrumb, stats, dot, matcher or pings.
2. `isSeed` → `_cameraFollow.onFix(lat, lon, accuracy)` + `NavTrace.dot(raw)` → return.
3. `_lastKnownAltitudeM` ← `result.raw.altitudeM` when non-null (the raw GPS altitude; A8 may later prefer baro).
4. `_lastRawSelfFix = SelfGpsObservation(lat/lon/accuracy of f, ele: f.altitudeM, timestampMs: f.time)` — the **fix's own time**; `_lastRawSpeed = f.speedMps`; `_lastRawHeading = f.courseDeg ?? _lastRawHeading`.
5. `fused = _trackProgress.fuseIncomingFix(_lastRawSelfFix!, rawAccuracy: f.accuracyM, nowMs: now)`; effective lat/lon/accuracy = fused ?? f.
6. `// TODO(wave-f-integration): _trackProgress.onFilteredFix(f);` (G3, C-8).
7. `advanced = _navNotifier.onPosition(effective, altitude: f.altitudeM, heading: f.courseDeg, speed: f.speedMps, accuracy: effectiveAcc, recordBreadcrumb: !_frozen, time: f.time)`.
8. `_statsNotifier.onFilteredFix(f, reanchor: result.reanchored)`.
9. `_cameraFollow.onFix(effective…, gpsHeading: f.courseDeg, gpsSpeed: f.speedMps, stationary: f.stationary && !result.reanchored)` — the dot does not move while standing (A3).
10. `NavTrace.dot(frozen | fused | filtered, held dot position)`.
11. Matcher (`handleNavMatchFix`) with the raw `pos` and the effective position (unchanged call).
12. `_liveSync.onLiveCommunityFix(Geographic(f), f.altitudeM)`.
13. `advanced` → `_persistNow()`.

**The 1 s tick** (`NavFixPipeline.tick`, own `Timer.periodic`): `engine.evaluateTick()` (pushes the 15 s freeze, sleep, GPS watchdog), `kalman.predict(now)` (keeps the filter's clock current; **the dot is not moved by predictions** — between fixes G3's coaster owns the dot, as today), `NavTrace.event('steps', {total})` every 10 s when a counter exists, stride save at most every 5 min when it changed. When `isActive()` returns false (screen unmounted) the tick disposes the pipeline (timer, stride save, `NavTrace.stop()`), so nothing leaks even before the integration `dispose()` line exists.

**Distance rules (stats):** first fix anchors; a step counts only when `≥ max(5 m, accuracy / 2)` from the anchor, then the anchor moves; a smaller step leaves the anchor where it is (slow walking still accumulates once 5 m are reached). `reanchor` moves the anchor without adding distance (a re-anchor is a correction, not a walk). Frozen (paused / stationary) adds nothing and shows speed 0 (unchanged). Speed = `f.speedMps` (NaN / negative → 0).

**GPX segments:** `buildBreadcrumbGpx` starts a new `trkseg` when two consecutive points are **> 120 s** apart or imply **> `maxSpeedMps`** (dt below 1 s counts as 1 s, so a burst of fixes cannot fake a high speed); points without a time never split. At the save site: `maxSpeedMps: _fixPipeline.isCycling ? 20.0 : 6.0` (integration TODO: `_saveRecordedTrack` is not G1's).

- [ ] **Step 1: write the failing tests.**

Create `test/util/navigation/nav_fix_pipeline_test.dart`:

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:wanderer/services/power/mountain_motion_channel.dart';
import 'package:wanderer/services/power/mountain_power_engine.dart';
import 'package:wanderer/util/navigation/fix_plausibility_gate.dart';
import 'package:wanderer/util/navigation/nav_fix.dart';
import 'package:wanderer/util/navigation/nav_fix_pipeline.dart';
import 'package:wanderer/util/navigation/step_kalman_filter.dart';

final _frame = LocalFrame(47.0, 9.0);
final _t0 = DateTime.utc(2026, 11, 21, 9);

geo.Position _pos(
  double east,
  double north,
  int s, {
  double acc = 5,
  double speed = 1.2,
  double heading = 90,
  double altitude = 1450,
  double altitudeAccuracy = 3,
}) => geo.Position(
  latitude: _frame.lat(north),
  longitude: _frame.lon(east),
  timestamp: _t0.add(Duration(seconds: s)),
  accuracy: acc,
  altitude: altitude,
  altitudeAccuracy: altitudeAccuracy,
  heading: heading,
  headingAccuracy: 10,
  speed: speed,
  speedAccuracy: 0.5,
);

class _Rig {
  _Rig({
    bool isRecording = false,
    bool isCycling = false,
    geo.Position? seed,
    StrideStore? strideStore,
  }) {
    engine = MountainPowerEngine(
      clock: () => now,
      onStatsFrozenChanged: frozenEvents.add,
    );
    pipeline = NavFixPipeline(
      engine: engine,
      isRecording: isRecording,
      isCycling: isCycling,
      consumeTierChange: () {
        final v = tierChange;
        tierChange = false;
        return v;
      },
      isActive: () => active,
      seed: seed,
      strideStore: strideStore,
      clock: () => now,
      startTicker: false,
    );
  }

  DateTime now = _t0;
  bool tierChange = false;
  bool active = true;
  final frozenEvents = <bool>[];
  late final MountainPowerEngine engine;
  late final NavFixPipeline pipeline;

  NavFixResult at(int s, double east, double north, {double acc = 5, double speed = 1.2}) {
    now = _t0.add(Duration(seconds: s));
    return pipeline.onPosition(_pos(east, north, s, acc: acc, speed: speed));
  }

  void steps(int s, int total) {
    now = _t0.add(Duration(seconds: s));
    engine.ingestMotionEvent(
      MountainMotionEvent(
        kind: MountainMotionEventKind.steps,
        stepsTotal: total,
        at: now,
      ),
    );
  }

  void dispose() {
    pipeline.dispose();
    engine.dispose();
  }
}

void main() {
  group('navFixFromPosition', () {
    test("keeps the fix's own time; speed, course and altitude rules", () {
      final f = navFixFromPosition(_pos(0, 0, 7));
      expect(f.time, _t0.add(const Duration(seconds: 7)));
      expect(f.speedMps, 1.2);
      expect(f.courseDeg, 90);
      expect(f.altitudeM, 1450);
      expect(navFixFromPosition(_pos(0, 0, 0, speed: 0.3)).courseDeg, isNull);
      expect(navFixFromPosition(_pos(0, 0, 0, speed: double.nan)).speedMps, isNull);
      expect(navFixFromPosition(_pos(0, 0, 0, speed: -1)).speedMps, isNull);
      expect(
        navFixFromPosition(_pos(0, 0, 0, altitude: 0, altitudeAccuracy: 0)).altitudeM,
        isNull,
      );
    });
  });

  test('motionModeOf follows the engine', () {
    final rig = _Rig();
    addTearDown(rig.dispose);
    expect(motionModeOf(rig.engine), MotionMode.walking);
    rig.engine.setCycling(true);
    expect(motionModeOf(rig.engine), MotionMode.vehicle);
  });

  test('the seed is shown but never anchors the gate or the filter', () {
    final seed = _pos(1000, 0, -600);
    final rig = _Rig(seed: seed);
    addTearDown(rig.dispose);
    rig.now = _t0;
    final r0 = rig.pipeline.onPosition(seed);
    expect(r0.isSeed, isTrue);
    expect(r0.filtered!.lat, closeTo(seed.latitude, 1e-12));
    expect(rig.pipeline.lastFiltered, isNull);

    final r1 = rig.at(0, 0, 0);
    expect(r1.isSeed, isFalse);
    expect(r1.accepted, isTrue);
    expect(navDistanceM(_frame.lat(0), _frame.lon(0), r1.filtered!.lat, r1.filtered!.lon), lessThan(0.01));
  });

  test('a 300 m jump is rejected and produces no filtered fix', () {
    final rig = _Rig();
    addTearDown(rig.dispose);
    for (var s = 0; s <= 10; s++) {
      expect(rig.at(s, 1.2 * s, 0).accepted, isTrue, reason: 'fix $s');
    }
    final jump = rig.at(11, 13, 300);
    expect(jump.verdict.reason, FixRejectReason.tooFast);
    expect(jump.filtered, isNull);
    expect(rig.pipeline.lastAcceptedRaw!.time, _t0.add(const Duration(seconds: 10)));
    expect(rig.at(12, 14.4, 0).accepted, isTrue);
  });

  test('first fix after a tier change must be ≤ 15 m; the flag is used once', () {
    final rig = _Rig();
    addTearDown(rig.dispose);
    rig.at(0, 0, 0);
    rig.tierChange = true;
    expect(rig.at(1, 1.2, 0, acc: 20).verdict.reason, FixRejectReason.afterTierChange);
    expect(rig.at(2, 2.4, 0, acc: 20).accepted, isTrue);
  });

  test('recording uses the 35 m accuracy ceiling, navigation 50 m', () {
    final rec = _Rig(isRecording: true);
    final nav = _Rig();
    addTearDown(rec.dispose);
    addTearDown(nav.dispose);
    expect(rec.at(0, 0, 0, acc: 40).verdict.reason, FixRejectReason.poorAccuracy);
    expect(nav.at(0, 0, 0, acc: 40).accepted, isTrue);
  });

  test('cycling raises the speed limit from 3.5 to 15 m/s', () {
    final hike = _Rig();
    final bike = _Rig(isCycling: true);
    addTearDown(hike.dispose);
    addTearDown(bike.dispose);
    for (final rig in [hike, bike]) {
      rig.at(0, 0, 0, speed: 10);
    }
    expect(hike.at(10, 100, 0, speed: 10).verdict.reason, FixRejectReason.tooFast);
    expect(bike.at(10, 100, 0, speed: 10).accepted, isTrue);
    expect(bike.pipeline.isCycling, isTrue);
    expect(bike.engine.hasStepCounter, isFalse);
  });

  test('standing with a counter: the tick pushes the freeze at 15 s and the '
      'filtered fixes become stationary', () {
    final rig = _Rig();
    addTearDown(rig.dispose);
    rig.steps(0, 0);
    FilteredFix? last;
    for (var s = 0; s <= 30; s++) {
      last = rig.at(s, s.isEven ? 2 : -2, 0, speed: 0.2).filtered ?? last;
      rig.pipeline.tick();
    }
    expect(rig.frozenEvents, [true]);
    expect(last!.stationary, isTrue);
    expect(last.speedMps, 0);
  });

  test('the tick disposes the pipeline once the screen is gone', () {
    final rig = _Rig();
    addTearDown(rig.dispose);
    rig.at(0, 0, 0);
    rig.active = false;
    expect(rig.pipeline.tick(), isNull);
    expect(rig.at(1, 1.2, 0).accepted, isFalse);
  });

  test('stride is learned while walking with a counter and saved on dispose', () async {
    final dir = Directory.systemTemp.createTempSync('stride_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = StrideStore(directory: () async => dir);
    final rig = _Rig(strideStore: store);
    // True stride 0.8 m: 1.5 steps/s at 1.2 m/s.
    for (var s = 0; s <= 62; s++) {
      rig.steps(s, (1.5 * s).floor());
      rig.at(s, 1.2 * s, 0, acc: 3);
      rig.pipeline.tick();
    }
    // One sample of ≈ 71.5 m / 90 steps (the filter lags a little): 0.9 × 0.72
    // + 0.1 × 0.79 ≈ 0.726.
    expect(rig.pipeline.strideM, closeTo(0.727, 0.003));
    rig.pipeline.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await store.load(), closeTo(rig.pipeline.strideM, 0.0006));
  });

  group('StrideStore', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('stride_store'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('missing, garbage and out-of-range files load as null', () async {
      final store = StrideStore(directory: () async => dir);
      expect(await store.load(), isNull);
      File('${dir.path}/${StrideStore.fileName}').writeAsStringSync('{oops');
      expect(await store.load(), isNull);
      File('${dir.path}/${StrideStore.fileName}').writeAsStringSync('{"strideM": 1.4}');
      expect(await store.load(), isNull);
    });

    test('save then load round-trips, rounded to mm', () async {
      final store = StrideStore(directory: () async => dir, clock: () => _t0);
      await store.save(0.74123);
      expect(await store.load(), 0.741);
      expect(
        File('${dir.path}/${StrideStore.fileName}').readAsStringSync(),
        '{"strideM":0.741,"savedAt":"2026-11-21T09:00:00.000Z"}',
      );
    });
  });
}
```

Create `test/provider/navigation_breadcrumb_gpx_test.dart`:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart';
import 'package:wanderer/models/navigate_response.dart';
import 'package:wanderer/provider/navigation_provider.dart';
import 'package:wanderer/util/navigation/nav_fix.dart';

final _frame = LocalFrame(47.0, 9.0);
final _t0 = DateTime.utc(2026, 11, 21, 9);

Wpt _w(double north, int ms) => Wpt(
  lat: _frame.lat(north),
  lon: _frame.lon(0),
  time: _t0.add(Duration(milliseconds: ms)),
);

List<int> _segSizes(Gpx gpx) =>
    gpx.trks.single.trksegs.map((s) => s.trkpts.length).toList();

void main() {
  group('buildBreadcrumbGpx', () {
    test('empty breadcrumb → no track', () {
      expect(buildBreadcrumbGpx(const []).trks, isEmpty);
    });

    test('a continuous walk is one segment, points unchanged and in order', () {
      final pts = [for (var i = 0; i <= 10; i++) _w(6.0 * i, 5000 * i)];
      final gpx = buildBreadcrumbGpx(pts);
      expect(_segSizes(gpx), [11]);
      expect(gpx.trks.single.trksegs.single.trkpts, pts);
    });

    test('a gap over 120 s splits; exactly 120 s does not', () {
      expect(_segSizes(buildBreadcrumbGpx([_w(0, 0), _w(5, 120000)])), [2]);
      expect(_segSizes(buildBreadcrumbGpx([_w(0, 0), _w(5, 120001)])), [1, 1]);
    });

    test('an implied speed above maxSpeedMps splits', () {
      final pts = [_w(0, 0), _w(2, 2000), _w(52, 4000), _w(54, 6000)];
      expect(_segSizes(buildBreadcrumbGpx(pts, maxSpeedMps: 6)), [2, 2]);
      expect(_segSizes(buildBreadcrumbGpx(pts, maxSpeedMps: 30)), [4]);
    });

    test('dt below 1 s counts as 1 s', () {
      final pts = [_w(0, 0), _w(5, 200)]; // 25 m/s by the clock, 5 m/s as 1 s
      expect(_segSizes(buildBreadcrumbGpx(pts, maxSpeedMps: 6)), [2]);
    });

    test('points without a time never split', () {
      final pts = [
        _w(0, 0),
        Wpt(lat: _frame.lat(500), lon: _frame.lon(0)),
        _w(1000, 600000),
      ];
      expect(_segSizes(buildBreadcrumbGpx(pts, maxSpeedMps: 6)), [3]);
    });
  });

  group('Navigation.onPosition time', () {
    NavigateResponse response() => NavigateResponse(
      shape: const [
        [47.000, 9.000],
        [47.001, 9.000],
      ],
      maneuvers: const [
        NavigateManeuver(instruction: 'Start', length: 111, beginShapeIndex: 0, bearing: 0),
        NavigateManeuver(instruction: 'Arrive', length: 0, beginShapeIndex: 1, bearing: 0),
      ],
    );

    test("the breadcrumb point carries the fix's own time when given", () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final r = response();
      final n = container.read(navigationProvider(r).notifier);
      final fixTime = DateTime.utc(2026, 11, 21, 8, 59, 58);
      n.onPosition(const Geographic(lat: 47.0, lon: 9.0), time: fixTime);
      n.onPosition(const Geographic(lat: 47.0001, lon: 9.0));
      final crumb = container.read(navigationProvider(r)).breadcrumb;
      expect(crumb[0].time, fixTime);
      expect(DateTime.now().difference(crumb[1].time!).inSeconds.abs(), lessThan(5));
    });
  });
}
```

Create `test/provider/navigation_stats_filtered_fix_test.dart`:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/models/navigate_response.dart';
import 'package:wanderer/provider/navigation_stats_provider.dart';
import 'package:wanderer/util/navigation/nav_fix.dart';

final _frame = LocalFrame(47.0, 9.0);
final _t0 = DateTime.utc(2026, 11, 21, 9);

FilteredFix _ff(
  double north, {
  double acc = 5,
  double speed = 1.2,
  double? alt,
  int s = 0,
}) => FilteredFix(
  lat: _frame.lat(north),
  lon: _frame.lon(0),
  accuracyM: acc,
  time: _t0.add(Duration(seconds: s)),
  speedMps: speed,
  stationary: false,
  altitudeM: alt,
);

void main() {
  late ProviderContainer container;
  late NavigateResponse response;

  setUp(() {
    container = ProviderContainer();
    response = NavigateResponse(
      shape: const [
        [47.0, 9.0],
        [47.001, 9.0],
      ],
      maneuvers: const [
        NavigateManeuver(instruction: 'Start', length: 111, beginShapeIndex: 0, bearing: 0),
        NavigateManeuver(instruction: 'Arrive', length: 0, beginShapeIndex: 1, bearing: 0),
      ],
    );
    // Autodispose provider: keep it alive for the whole test.
    container.listen(navigationStatsProvider(response), (_, _) {});
  });
  tearDown(() => container.dispose());

  NavigationStatsNotifier n() =>
      container.read(navigationStatsProvider(response).notifier);
  NavigationStats read() => container.read(navigationStatsProvider(response));

  test('steps below 5 m do not count until the anchor is 5 m away', () {
    n().onFilteredFix(_ff(0));
    n().onFilteredFix(_ff(3));
    expect(read().distanceMeters, 0);
    n().onFilteredFix(_ff(6));
    expect(read().distanceMeters, closeTo(6, 0.01));
  });

  test('the minimum step grows with accuracy / 2', () {
    n().onFilteredFix(_ff(0, acc: 20));
    n().onFilteredFix(_ff(8, acc: 20));
    expect(read().distanceMeters, 0);
    n().onFilteredFix(_ff(12, acc: 20));
    expect(read().distanceMeters, closeTo(12, 0.01));
  });

  test('a re-anchor moves the anchor without adding distance', () {
    n().onFilteredFix(_ff(0));
    n().onFilteredFix(_ff(500), reanchor: true);
    expect(read().distanceMeters, 0);
    n().onFilteredFix(_ff(510));
    expect(read().distanceMeters, closeTo(10, 0.01));
  });

  test('speed comes from the filter; NaN → 0', () {
    n().onFilteredFix(_ff(0, speed: 1.2));
    expect(read().currentSpeedKmh, closeTo(4.32, 1e-9));
    n().onFilteredFix(_ff(0, speed: double.nan));
    expect(read().currentSpeedKmh, 0);
  });

  test('stationary freezes distance and speed', () {
    n().onFilteredFix(_ff(0));
    n().setStationary(true);
    n().onFilteredFix(_ff(50));
    expect(read().distanceMeters, 0);
    expect(read().currentSpeedKmh, 0);
  });

  test('elevation uses the fix altitude', () {
    n().onFilteredFix(_ff(0, alt: 1450));
    n().onFilteredFix(_ff(0, alt: 1460));
    expect(read().elevationGainMeters, closeTo(10, 1e-9));
  });

  test('minDistanceStepM is 5 m', () {
    expect(NavigationStatsNotifier.minDistanceStepM, 5.0);
  });
}
```

- [ ] **Step 2: run** `cd app && flutter test test/util/navigation/nav_fix_pipeline_test.dart test/provider/navigation_breadcrumb_gpx_test.dart test/provider/navigation_stats_filtered_fix_test.dart` → compile errors (`nav_fix_pipeline.dart` missing, `buildBreadcrumbGpx`, `time:`, `onFilteredFix`, `minDistanceStepM` undefined).

- [ ] **Step 3a: pipeline.** Create `lib/util/navigation/nav_fix_pipeline.dart`:

```dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart' as geo;
import 'package:path_provider/path_provider.dart';
import 'package:wanderer/services/power/mountain_power_engine.dart';
import 'package:wanderer/services/tracelet_position_source.dart'
    show hasUsableAltitude;
import 'package:wanderer/util/navigation/fix_plausibility_gate.dart';
import 'package:wanderer/util/navigation/nav_fix.dart';
import 'package:wanderer/util/navigation/nav_trace.dart';
import 'package:wanderer/util/navigation/step_kalman_filter.dart';

/// What [NavFixPipeline.onPosition] made of one raw fix.
class NavFixResult {
  const NavFixResult({
    required this.raw,
    required this.verdict,
    this.filtered,
    this.isSeed = false,
  });

  final NavFix raw;
  final GateVerdict verdict;

  /// "Where the user is" after this fix; null when the fix was invalid or
  /// rejected by the gate or the filter — then nothing downstream sees it.
  final FilteredFix? filtered;

  /// The screen's seed position (last known / map marker): display only,
  /// never fed to the gate, the filter, the engine, stats or the breadcrumb.
  final bool isSeed;

  bool get accepted => filtered != null;
  bool get reanchored => verdict.reanchored;
}

/// [geo.Position] → [NavFix] with the fix's own time. Speed only when
/// finite and ≥ 0; course only above 0.5 m/s (below that the GPS course is
/// noise); altitude only when [hasUsableAltitude].
NavFix navFixFromPosition(geo.Position pos) {
  final speed = pos.speed.isFinite && pos.speed >= 0 ? pos.speed : null;
  final course =
      speed != null &&
          speed > 0.5 &&
          pos.heading.isFinite &&
          pos.heading >= 0 &&
          pos.heading <= 360
      ? pos.heading % 360
      : null;
  return NavFix(
    lat: pos.latitude,
    lon: pos.longitude,
    accuracyM: pos.accuracy,
    time: pos.timestamp,
    speedMps: speed,
    courseDeg: course,
    altitudeM: hasUsableAltitude(pos) ? pos.altitude : null,
  );
}

/// The filter's motion model, from the one motion authority (A3).
MotionMode motionModeOf(MountainPowerEngine engine) {
  if (engine.isVehicle) return MotionMode.vehicle;
  if (engine.isStatsFrozen) return MotionMode.still;
  return MotionMode.walking;
}

/// Raw GPS fix → plausibility gate (A1) → step-aided Kalman filter (A7) →
/// [FilteredFix]. Owns the 1 s tick that evaluates the power engine and
/// advances the filter, the steps trace line every 10 s, and stride
/// learning/persistence. See the plan (Task A2) for the order of operations.
class NavFixPipeline {
  NavFixPipeline({
    required MountainPowerEngine engine,
    required bool isRecording,
    required bool Function() consumeTierChange,
    required bool Function() isActive,
    bool isCycling = false,
    geo.Position? seed,
    StrideStore? strideStore,
    DateTime Function()? clock,
    bool startTicker = true,
  }) : _engine = engine,
       _isRecording = isRecording,
       _consumeTierChange = consumeTierChange,
       _isActive = isActive,
       _cycling = isCycling,
       _seed = seed,
       _strideStore = strideStore,
       _clock = clock ?? DateTime.now {
    _gate = _buildGate();
    _engine.setCycling(isCycling);
    if (startTicker) {
      _timer = Timer.periodic(tickInterval, (_) => tick());
    }
  }

  /// Gate accuracy ceilings: a recording is saved, so it is stricter.
  static const double navigatingMaxAccuracyM = 50;
  static const double recordingMaxAccuracyM = 35;

  /// Gate speed limits: 3.5 m/s is a fast descent on foot; 15 m/s a bike.
  static const double hikingMaxSpeedMps = 3.5;
  static const double cyclingMaxSpeedMps = 15;

  static const Duration tickInterval = Duration(seconds: 1);
  static const Duration stepsTraceInterval = Duration(seconds: 10);
  static const Duration strideSaveInterval = Duration(minutes: 5);

  /// Stride samples are taken over windows of at least this long while
  /// walking (the filter's own minimum, A7).
  static const Duration strideWindow = StepKalmanFilter.strideMinSpan;

  final MountainPowerEngine _engine;
  final bool _isRecording;
  final bool Function() _consumeTierChange;
  final bool Function() _isActive;
  final StrideStore? _strideStore;
  final DateTime Function() _clock;
  bool _cycling;
  geo.Position? _seed;

  late FixPlausibilityGate _gate;
  StepKalmanFilter _kalman = StepKalmanFilter();
  Timer? _timer;
  bool _disposed = false;
  bool _kalmanTierChange = false;

  FilteredFix? _lastFiltered;
  NavFix? _lastAcceptedRaw;

  (FilteredFix, int)? _strideStart;
  bool _strideDirty = false;
  DateTime? _lastStrideSaveAt;
  DateTime? _lastStepsTraceAt;

  /// Last accepted, filtered position (null before the first one).
  FilteredFix? get lastFiltered => _lastFiltered;

  /// Last raw fix that the gate and the filter accepted (G3 C6 reports,
  /// A10 peak finder).
  NavFix? get lastAcceptedRaw => _lastAcceptedRaw;

  bool get isCycling => _cycling;
  double get strideM => _kalman.strideM;

  FixPlausibilityGate _buildGate() => FixPlausibilityGate(
    maxAccuracyM: _isRecording ? recordingMaxAccuracyM : navigatingMaxAccuracyM,
    maxSpeedMps: _cycling ? cyclingMaxSpeedMps : hikingMaxSpeedMps,
  );

  /// Cycling raises the gate's speed limit and turns the engine's step
  /// rules off. A new gate re-anchors on the next fix.
  void setCycling(bool cycling) {
    if (_disposed || cycling == _cycling) return;
    _cycling = cycling;
    _gate = _buildGate();
    _engine.setCycling(cycling);
  }

  /// Loads the learned stride. Applied only while the filter has not
  /// started (the stride is a constructor value of the filter).
  Future<void> loadStride() async {
    final stride = await _strideStore?.load();
    if (stride == null || _disposed || _kalman.isInitialized) return;
    _kalman = StepKalmanFilter(strideM: stride);
  }

  NavFixResult onPosition(geo.Position pos) {
    final raw = navFixFromPosition(pos);
    if (_disposed) {
      return NavFixResult(
        raw: raw,
        verdict: const GateVerdict.reject(FixRejectReason.invalid),
      );
    }

    // 0. The seed is shown, never trusted: it can be minutes old.
    final seed = _seed;
    if (seed != null && identical(pos, seed)) {
      _seed = null;
      if (!raw.isValid) {
        return NavFixResult(
          raw: raw,
          verdict: const GateVerdict.reject(FixRejectReason.invalid),
        );
      }
      return NavFixResult(
        raw: raw,
        verdict: const GateVerdict.accept(),
        isSeed: true,
        filtered: FilteredFix(
          lat: raw.lat,
          lon: raw.lon,
          accuracyM: math.max(StepKalmanFilter.minOutputAccuracyM, raw.accuracyM),
          time: raw.time,
          speedMps: 0,
          stationary: false,
        ),
      );
    }

    // 1. Provider options changed since the last fix → stricter first fix.
    if (_consumeTierChange()) {
      _gate.markTierChange();
      _kalmanTierChange = true;
    }

    // 2. Gate, with the steps walked since the last accepted fix.
    final last = _gate.lastAccepted;
    final steps = last == null
        ? null
        : _engine.recentSteps(_clock().difference(last.time));
    final verdict = _gate.evaluate(
      raw,
      stepsSinceLastAccepted: steps,
      vehicle: _engine.isVehicle,
    );
    NavTrace.instance.fix(raw, verdict);

    // 3. The engine sees every valid fix, flagged accepted or not.
    if (raw.isValid) {
      _engine.ingestGpsFix(
        lat: raw.lat,
        lon: raw.lon,
        speedMps: raw.speedMps ?? 0,
        accuracyM: raw.accuracyM,
        accepted: verdict.accepted,
      );
    }
    if (!verdict.accepted) return NavFixResult(raw: raw, verdict: verdict);

    // 4. Filter. A gate re-anchor restarts the filter on this fix.
    if (verdict.reanchored) _kalman.reset();
    final mode = motionModeOf(_engine);
    final filtered = _kalman.update(
      raw,
      mode: mode,
      stepsPerSecond: _engine.stepsPerSecond,
      afterTierChange: _kalmanTierChange,
    );
    _kalmanTierChange = false;
    if (filtered == null) {
      NavTrace.instance.event('kf_reject', {
        'ft': raw.time.toUtc().toIso8601String(),
        'acc': raw.accuracyM,
      });
      return NavFixResult(raw: raw, verdict: verdict);
    }

    _lastAcceptedRaw = raw;
    _lastFiltered = filtered;
    _learnStride(filtered, mode);
    return NavFixResult(raw: raw, verdict: verdict, filtered: filtered);
  }

  /// 1 s tick: engine evaluation (pushes the 15 s freeze, sleep, GPS
  /// checks), filter prediction (keeps the state current; the dot is NOT
  /// moved by predictions), steps trace, stride save. Stops itself once the
  /// screen is gone. Returns the prediction (tests).
  FilteredFix? tick() {
    if (_disposed) return null;
    if (!_isActive()) {
      dispose();
      return null;
    }
    final now = _clock();
    _engine.evaluateTick();
    final predicted = _kalman.predict(
      now,
      mode: motionModeOf(_engine),
      stepsPerSecond: _engine.stepsPerSecond,
    );
    final lastTrace = _lastStepsTraceAt;
    if (lastTrace == null || now.difference(lastTrace) >= stepsTraceInterval) {
      _lastStepsTraceAt = now;
      final total = _engine.stepsTotal;
      if (total != null) NavTrace.instance.event('steps', {'total': total});
    }
    final lastSave = _lastStrideSaveAt;
    if (_strideDirty &&
        (lastSave == null || now.difference(lastSave) >= strideSaveInterval)) {
      _saveStride(now);
    }
    return predicted;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    if (_strideDirty) _saveStride(_clock());
    unawaited(NavTrace.instance.stop());
  }

  void _saveStride(DateTime now) {
    _strideDirty = false;
    _lastStrideSaveAt = now;
    final store = _strideStore;
    if (store != null) unawaited(store.save(_kalman.strideM));
  }

  /// One stride sample per ≥ 60 s of uninterrupted walking with a counter:
  /// straight-line filtered distance ÷ steps (A7 rejects implausible ones).
  void _learnStride(FilteredFix f, MotionMode mode) {
    final total = _engine.stepsTotal;
    if (mode != MotionMode.walking || !_engine.hasStepCounter || total == null) {
      _strideStart = null;
      return;
    }
    final start = _strideStart;
    if (start == null) {
      _strideStart = (f, total);
      return;
    }
    final span = f.time.difference(start.$1.time);
    if (span < strideWindow) return;
    final before = _kalman.strideM;
    _kalman.learnStride(
      distanceM: navDistanceM(start.$1.lat, start.$1.lon, f.lat, f.lon),
      steps: total - start.$2,
      span: span,
    );
    if (_kalman.strideM != before) _strideDirty = true;
    _strideStart = (f, total);
  }
}

/// `nav_stride.json` in the app documents directory:
/// `{"strideM": 0.74, "savedAt": "<ISO-8601 UTC>"}`. Atomic write (tmp +
/// rename). Errors are swallowed: without a file the default 0.72 m is used.
class StrideStore {
  StrideStore({
    Future<Directory> Function()? directory,
    DateTime Function()? clock,
  }) : _directory = directory ?? getApplicationDocumentsDirectory,
       _clock = clock ?? DateTime.now;

  static const String fileName = 'nav_stride.json';

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;

  /// The stored stride, or null when missing, unreadable or outside
  /// 0.45–1.0 m.
  Future<double?> load() async {
    try {
      final dir = await _directory();
      final file = File('${dir.path}/$fileName');
      if (!await file.exists()) return null;
      final json = jsonDecode(await file.readAsString());
      if (json is! Map) return null;
      final v = json['strideM'];
      if (v is! num || !v.isFinite) return null;
      final stride = v.toDouble();
      if (stride < StepKalmanFilter.minStrideM ||
          stride > StepKalmanFilter.maxStrideM) {
        return null;
      }
      return stride;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(double strideM) async {
    if (!strideM.isFinite) return;
    try {
      final dir = await _directory();
      final tmp = File('${dir.path}/$fileName.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'strideM': double.parse(strideM.toStringAsFixed(3)),
          'savedAt': _clock().toUtc().toIso8601String(),
        }),
        flush: true,
      );
      await tmp.rename('${dir.path}/$fileName');
    } catch (_) {}
  }
}
```

- [ ] **Step 3b: breadcrumb time + segments** (`provider/navigation_provider.dart`). Add `import 'package:wanderer/util/navigation/nav_fix.dart' show navDistanceM;`. In `onPosition` add the parameter `DateTime? time,` after `bool recordBreadcrumb = true,` and document it („the fix's own time; `DateTime.now()` when null”); in the `Wpt(` at `:168` replace `time: DateTime.now()` with `time: time ?? DateTime.now()`. Add at the end of the file:

```dart
/// The saved recording's GPX, split into `<trkseg>`s wherever the
/// breadcrumb has a hole (> [maxGap] between two points) or a jump (an
/// implied speed > [maxSpeedMps]; dt below 1 s counts as 1 s). Trail
/// metrics sum per segment, so a hole or a jump adds no distance.
/// Points without a time never split.
Gpx buildBreadcrumbGpx(
  List<Wpt> points, {
  Duration maxGap = const Duration(seconds: 120),
  double maxSpeedMps = 15,
}) {
  final gpx = Gpx();
  if (points.isEmpty) return gpx;
  final segments = <Trkseg>[];
  var current = <Wpt>[points.first];
  for (var i = 1; i < points.length; i++) {
    if (_startsNewSegment(points[i - 1], points[i], maxGap, maxSpeedMps)) {
      segments.add(Trkseg(trkpts: current));
      current = <Wpt>[];
    }
    current.add(points[i]);
  }
  segments.add(Trkseg(trkpts: current));
  gpx.trks = [Trk(trksegs: segments)];
  return gpx;
}

bool _startsNewSegment(Wpt a, Wpt b, Duration maxGap, double maxSpeedMps) {
  final ta = a.time;
  final tb = b.time;
  if (ta == null || tb == null) return false;
  final dt = tb.difference(ta);
  if (dt > maxGap) return true;
  final lat1 = a.lat, lon1 = a.lon, lat2 = b.lat, lon2 = b.lon;
  if (lat1 == null || lon1 == null || lat2 == null || lon2 == null) {
    return false;
  }
  final seconds = dt.inMilliseconds / 1000.0;
  final effective = seconds < 1.0 ? 1.0 : seconds;
  return navDistanceM(lat1, lon1, lat2, lon2) / effective > maxSpeedMps;
}
```

- [ ] **Step 3c: stats** (`provider/navigation_stats_provider.dart`). Add `import 'dart:math' as math;` and `import 'package:wanderer/util/navigation/nav_fix.dart' show FilteredFix;`. Replace `onPosition` (`:182-253`, doc comment included) with the three members below. The elevation block inside `_accumulate` is today's block with `hasUsableAltitude(pos)` / `pos.altitude` replaced by `altitudeM`. **A8 (other agent) owns that block**: if A8 landed first, keep A8's block and only make it read `altitudeM`.

```dart
  /// A distance step counts only when the fix is at least this far from the
  /// last counted point (and at least accuracy / 2). 5 m, not 3 m: the
  /// filtered output still has ≈ 2 m of 1 Hz jitter, and 3 m over-counted a
  /// replay of the 2026-11-21 hike by 9–12 % (5 m: 4 %).
  static const double minDistanceStepM = 5.0;

  /// Feeds a raw GPS [Position] (legacy path; navigation uses
  /// [onFilteredFix]). Same rules as [onFilteredFix].
  void onPosition(geo.Position pos) => _accumulate(
    lat: pos.latitude,
    lon: pos.longitude,
    accuracyM: pos.accuracy,
    speedMps: pos.speed,
    altitudeM: hasUsableAltitude(pos) ? pos.altitude : null,
    reanchor: false,
  );

  /// Feeds the filtered position (Wave F A2). [reanchor] = the plausibility
  /// gate re-anchored on this fix: move the reference, add no distance.
  ///
  /// While frozen (manually paused and/or stationary), accumulation is
  /// frozen and current speed is forced to 0. The first fix only sets the
  /// distance/altitude references. Invalid speeds (NaN/negative) are 0.
  void onFilteredFix(FilteredFix fix, {bool reanchor = false}) => _accumulate(
    lat: fix.lat,
    lon: fix.lon,
    accuracyM: fix.accuracyM,
    speedMps: fix.speedMps,
    altitudeM: fix.altitudeM,
    reanchor: reanchor,
  );

  void _accumulate({
    required double lat,
    required double lon,
    required double accuracyM,
    required double speedMps,
    required double? altitudeM,
    required bool reanchor,
  }) {
    // While frozen, do not accumulate distance/elevation; force speed to 0.
    if (state.isPaused || state.isStationary) {
      if (state.currentSpeedKmh != 0) {
        state = state.copyWith(currentSpeedKmh: 0);
      }
      return;
    }
    if (!lat.isFinite || !lon.isFinite) return;

    // Start the stopwatch + ticker on the first fix.
    _start ??= DateTime.now();
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());

    final here = Geographic(lat: lat, lon: lon);

    // Distance (Haversine) with a minimum step; the first fix and a
    // re-anchor only move the reference.
    var dist = state.distanceMeters;
    final last = _lastPoint;
    if (last == null || reanchor) {
      _lastPoint = here;
    } else {
      final step = SphericalGreatCircle(last).distanceTo(here);
      final acc = accuracyM.isFinite && accuracyM > 0 ? accuracyM : 0.0;
      if (step >= math.max(minDistanceStepM, acc / 2)) {
        dist += step;
        _lastPoint = here;
      }
    }

    // Elevation gain/loss with a noise-floor threshold (A8 owns this block).
    // A fix with no real altitude reading (altitudeM == null) never anchors
    // the reference or is diffed against it — see [hasUsableAltitude].
    var gain = state.elevationGainMeters;
    var loss = state.elevationLossMeters;
    if (altitudeM != null && altitudeM.isFinite) {
      if (_lastAltitude != null) {
        final delta = altitudeM - _lastAltitude!;
        if (delta.abs() >= kAltitudeNoiseFloorMeters) {
          if (delta > 0) {
            gain += delta;
          } else {
            loss += -delta;
          }
          _lastAltitude = altitudeM;
        }
      } else {
        _lastAltitude = altitudeM;
      }
    }

    // Current speed: m/s → km/h, guarding NaN/negative.
    final speedKmh = (speedMps.isNaN || speedMps < 0) ? 0.0 : speedMps * 3.6;

    state = state.copyWith(
      distanceMeters: dist,
      elevationGainMeters: gain,
      elevationLossMeters: loss,
      currentSpeedKmh: speedKmh,
    );
  }
```

Also fix the now-wrong docs: `setStationary` (`:276-285`) „Called externally (from the screen) whenever `MountainPowerEngine.isStatsFrozen` flips (`onStatsFrozenChanged`)”; the field doc at `:124-126` „true while the power engine reports the user as stationary”.

- [ ] **Step 3d: per-fix handler** (`routes/navigation_screen.dart`). Add to the imports: `import 'package:wanderer/services/power/step_permission_prompt.dart';` and `import 'package:wanderer/util/navigation/nav_fix_pipeline.dart';` (`nav_trace.dart` came with A3). Add the field `late final NavFixPipeline _fixPipeline;` right after `late final MountainPowerEngine _powerEngine;` (`:360`). Replace `:749-845` (the comment block `// Single stream drives …` through the closing `);` of `_sub = _positionStream.listen(…)`) with:

```dart
    // Every fix goes through the plausibility gate (A1) and the step-aided
    // Kalman filter (A7); only the filtered fix feeds fusion, breadcrumb,
    // stats, dot and pings. The raw fix stays in the field trace (A5).
    // A single stream still drives both recording/stats and the live
    // marker — TraceletPositionSource changes GPS tiers in place.
    _fixPipeline = NavFixPipeline(
      engine: _powerEngine,
      isRecording: widget.isRecording,
      consumeTierChange: _positionSource.consumeTierChange,
      isActive: () => mounted,
      seed: widget.initialPosition,
      strideStore: StrideStore(),
    );
    if (widget.isRecording && _resumeSeeds.recordingCosting == 'bicycle') {
      _fixPipeline.setCycling(true);
      unawaited(_positionSource.setCycling(true));
    }
    unawaited(_fixPipeline.loadStride());
    unawaited(NavTrace.instance.start());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(askStepPermissionOnce(context, _motionChannel));
    });
    _sub = _positionStream.listen(
      (pos) {
        // HOT PATH — one call per GPS fix for the whole session. Zero
        // provider lookups here by design: every ref.read hashes the family
        // argument, which deep-walks the full route shape (see the
        // _navProviderInstance field docs).
        final result = _fixPipeline.onPosition(pos);
        final f = result.filtered;
        // Rejected by the gate or the filter: nothing downstream sees it.
        if (f == null) return;
        if (result.isSeed) {
          // Last-known / marker seed: shown, never recorded or trusted.
          _cameraFollow.onFix(lat: f.lat, lon: f.lon, accuracy: f.accuracyM);
          NavTrace.instance.dot(DotSource.raw, f.lat, f.lon);
          return;
        }

        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final rawAlt = result.raw.altitudeM;
        if (rawAlt != null) _lastKnownAltitudeM = rawAlt;

        _lastRawSelfFix = SelfGpsObservation(
          lat: f.lat,
          lon: f.lon,
          accuracy: f.accuracyM,
          ele: f.altitudeM,
          // The fix's own time: fusion's 6 s freshness and G2's fix_age_s
          // must age a fix from when it was taken, not when it arrived.
          timestampMs: f.time.millisecondsSinceEpoch,
        );
        _lastRawSpeed = f.speedMps;
        _lastRawHeading = f.courseDeg ?? _lastRawHeading;

        final fused = _trackProgress.fuseIncomingFix(
          _lastRawSelfFix!,
          rawAccuracy: f.accuracyM,
          nowMs: nowMs,
        );

        final effectiveLat = fused?.lat ?? f.lat;
        final effectiveLon = fused?.lon ?? f.lon;
        final effectiveAcc = fused?.accuracy ?? f.accuracyM;
        final fix = ml.Geographic(lat: effectiveLat, lon: effectiveLon);

        // TODO(wave-f-integration): _trackProgress.onFilteredFix(f);

        // Frozen (manually paused and/or stationary) must not append to the
        // breadcrumb — that's the data persisted to disk and exported as the
        // saved trail's GPX. Maneuver-advance detection keeps running.
        final advanced = _navNotifier.onPosition(
          fix,
          // `null`, never a fabricated 0, when there is no real altitude
          // (computeTrailMetrics skips waypoints without `ele`).
          altitude: f.altitudeM,
          heading: f.courseDeg,
          speed: f.speedMps,
          accuracy: effectiveAcc,
          recordBreadcrumb: !_frozen,
          time: f.time,
        );
        _statsNotifier.onFilteredFix(f, reanchor: result.reanchored);
        _cameraFollow.onFix(
          lat: effectiveLat,
          lon: effectiveLon,
          accuracy: effectiveAcc,
          gpsHeading: f.courseDeg,
          gpsSpeed: f.speedMps,
          deadbandDeg: _compassRateCfg.deadbandDeg,
          // A gate re-anchor corrects a wrong position: let the dot move.
          stationary: f.stationary && !result.reanchored,
        );
        NavTrace.instance.dot(
          f.stationary
              ? DotSource.frozen
              : (fused != null && fused.source != FusedGpsSource.self
                    ? DotSource.fused
                    : DotSource.filtered),
          _cameraFollow.latestLat ?? effectiveLat,
          _cameraFollow.latestLon ?? effectiveLon,
        );
        // Same position that just drove the map marker, so the map marker
        // and the elevation chart's marker never disagree. Not gated on
        // _frozen — a paused user's position is still valid.
        final matcher = _trackProgress.trackMatcher;
        if (!widget.isRecording && matcher != null) {
          _trackProgress.handleNavMatchFix(
            pos,
            fix,
            matcher: matcher,
            effectiveAccuracy: effectiveAcc,
            fusedSource: fused?.source ?? FusedGpsSource.self,
            nowMs: nowMs,
          );
        }
        _liveSync.onLiveCommunityFix(
          ml.Geographic(lat: f.lat, lon: f.lon),
          f.altitudeM,
        );
        if (advanced) {
          _persistNow();
        }
      },
      onError: (Object error) {
        debugPrint('NavigationScreen: GPS stream error — $error');
      },
    );
```

(`_frozen` is the existing screen field, `:258`; `FusedGpsSource`, `SelfGpsObservation` and `ml` are already imported by the screen; `tracelet_position_source.dart` is imported without `show`, so dropping the `hasUsableAltitude` call leaves no unused import.)

- [ ] **Step 4: run** `cd app && flutter test test/util/navigation/ test/provider/ test/services/` → `All tests passed!`
- [ ] **Step 5:** `cd app && flutter analyze lib/util/navigation/nav_fix_pipeline.dart lib/provider/navigation_provider.dart lib/provider/navigation_stats_provider.dart lib/routes/navigation_screen.dart test/util/navigation/nav_fix_pipeline_test.dart test/provider/navigation_breadcrumb_gpx_test.dart test/provider/navigation_stats_filtered_fix_test.dart` → `No issues found!`

**Must not change:** the hot-path rule (no `ref.read` in the listener), `recordBreadcrumb: !_frozen`, the matcher call and its `isRecording` gate, `_persistNow` on maneuver advance, `buildGpxFromPoints` (still used elsewhere; the save site switches at integration).

**References:** main plan A2, T1, T9, T11, DF-7; contracts C-1, C-2, C-4, C-6, C-8; `CooperativeGpsFusion.maxOwnFixAgeMs = 6000` (judged on `SelfGpsObservation.timestampMs`); GPX 1.1 schema (`trkseg` = "a continuous span of track data", gaps between segments are not part of the track).

---

## Task A9: replay tests on the 2026-11-21 hike

**Files:**
- Create `test/field_replay/replay_harness.dart` (pure Dart helpers: fixture loading, the synthetic 1 Hz GPS model, the replay through the real engine + pipeline, window metrics, the app-recording gate replay).
- Create `test/field_replay/field_2026_11_21_test.dart`.
- Reads (does not modify) `test/fixtures/field/2026-11-21/strava_stream_10s.json` and `app_recording.gpx` (DF-7). `trail_predeal_garbova_azuga.gpx` is not needed by G1.

**Interfaces:**
- Consumes everything of A1–A7 and `NavigationStatsNotifier.onFilteredFix` / `setStationary`.
- Produces nothing for other streams (G3's own replay, if any, can reuse `loadStravaPoints` / `loadAppRecording`).

**Current code:** none. The fixtures exist in the working tree; whether they are committed is DF-7's decision, so **every test skips cleanly** when they are missing: `skip: fieldFixturesSkipReason` (`'field fixtures not present (DF-7)'`), checked once, relative to `app/` (where `flutter test` runs).

**Fixture facts** (read in this session; Correction 17): the Strava file has 2428 points, one per 10 s, no timestamps; stops by index: Terasa 916–975, jumpy 1165–1329, long break 1557–1854. `app_recording.gpx` is one `trkseg` of 454 `trkpt`s with UTC times and `ele`, no accuracy (the harness assumes 10 m); its two field jumps are at points 1 (377 m in 67.9 s) and 9 (35 m in 5.0 s).

**What the replay does (exact):**
- 1 Hz truth = linear interpolation between Strava points; in the jumpy stop the truth is the **median** point of that window (the Strava positions there are the jumps themselves).
- GPS error: Gauss–Markov drift σ 6 m per axis with τ 900 s (`x ← e^(−1/900)·x + sqrt(1−e^(−2/900))·6·N(0,1)`) + white σ 2 m, accuracy 8 m; in Terasa and the long break, multipath jumps of 60–400 m in a random direction, 1–3 s long, starting with probability 1/60 per second, accuracy 9 m; in the jumpy stop the real Strava position + white σ 1.5 m, accuracy 9 m. Three holes without fixes: indices 300–317, 600–629, 1400–1495 (3, 5 and 16 min, like T2).
- Steps: cumulative truth distance ÷ 0.72 m, 0 during the three stops, delivered as `steps` events every 2 s.
- Each second: steps event (even seconds) → `pipeline.onPosition(pos)` (unless in a hole) → filtered fix to the **real** `NavigationStatsNotifier` (`onFilteredFix`, re-anchor flag) and to the dot rule of A3 (a stationary, non-re-anchored fix does not move the dot) → `pipeline.tick()`. The engine's `onStatsFrozenChanged` drives `setStationary`, exactly as in the screen. Recording mode (gate ceiling 35 m), seed `20261121`.
- Measured with these exact rules (plain-Dart copies of the plan's code, 8 seeds): distance ratio 0.968–0.975 (main seed 0.971: truth 13 181 m, stats 12 792 m); dot movement in the long break 0.0 m; Terasa dot ≤ 9.6 m from the Strava stop point (worst seed 22.7 m); jumpy stop dot ≤ 7.2 m from the median; 2 re-anchors; ≈ 1230 gate rejects. App recording: rejected points 1, 2, 9, 10, re-anchored 3 and 11, worst accepted step > 20 m: 1.24 m/s.

- [ ] **Step 1: write the harness and the failing test.**

Create `test/field_replay/replay_harness.dart`:

```dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart' as geo;
import 'package:wanderer/services/power/mountain_motion_channel.dart';
import 'package:wanderer/services/power/mountain_power_engine.dart';
import 'package:wanderer/util/navigation/fix_plausibility_gate.dart';
import 'package:wanderer/util/navigation/nav_fix.dart';
import 'package:wanderer/util/navigation/nav_fix_pipeline.dart';

/// Field data of the 2026-11-21 hike (DF-7). Not committed by default:
/// every test that needs it skips with [fieldFixturesSkipReason].
const String fieldFixtureDir = 'test/fixtures/field/2026-11-21';

/// `skip:` value — null (run) when the fixtures are present.
String? get fieldFixturesSkipReason {
  final ok =
      File('$fieldFixtureDir/strava_stream_10s.json').existsSync() &&
      File('$fieldFixtureDir/app_recording.gpx').existsSync();
  return ok ? null : 'field fixtures not present (DF-7)';
}

/// Half-open index window `[start, end)` into the Strava 10 s stream.
class IndexWindow {
  const IndexWindow(this.start, this.end);
  final int start;
  final int end;
  bool contains(int i) => i >= start && i < end;
}

/// Stops measured on `strava_stream_10s.json` (plan Correction 17).
const IndexWindow terasaStop = IndexWindow(916, 976);
const IndexWindow jumpyStop = IndexWindow(1165, 1330);
const IndexWindow longBreak = IndexWindow(1557, 1855);

/// Synthetic GPS holes (no fixes at all): 3 min, 5 min and 16 min, like T2.
const List<IndexWindow> replayGaps = [
  IndexWindow(300, 318),
  IndexWindow(600, 630),
  IndexWindow(1400, 1496),
];

/// One Strava point: lat, lon, elevation (m).
typedef StravaPoint = ({double lat, double lon, double ele});

/// `{"scalars": [...], "n": 24274, "pts": [[lat, lon, eleInt, distMInt], ...]}`
/// — every 10th point of the 1 Hz stream, so point i is at i × 10 s.
List<StravaPoint> loadStravaPoints([String dir = fieldFixtureDir]) {
  final json =
      jsonDecode(File('$dir/strava_stream_10s.json').readAsStringSync())
          as Map<String, Object?>;
  return [
    for (final p in (json['pts']! as List).cast<List<Object?>>())
      (
        lat: (p[0]! as num).toDouble(),
        lon: (p[1]! as num).toDouble(),
        ele: (p[2]! as num).toDouble(),
      ),
  ];
}

/// `app_recording.gpx` as fixes (the GPX has no accuracy: 10 m assumed).
List<NavFix> loadAppRecording([String dir = fieldFixtureDir]) {
  final text = File('$dir/app_recording.gpx').readAsStringSync();
  final pt = RegExp(r'<trkpt\b([^>]*)>(.*?)</trkpt>', dotAll: true);
  final lat = RegExp(r'lat="([-\d.]+)"');
  final lon = RegExp(r'lon="([-\d.]+)"');
  final time = RegExp(r'<time>([^<]+)</time>');
  return [
    for (final m in pt.allMatches(text))
      NavFix(
        lat: double.parse(lat.firstMatch(m.group(1)!)!.group(1)!),
        lon: double.parse(lon.firstMatch(m.group(1)!)!.group(1)!),
        accuracyM: 10,
        time: DateTime.parse(time.firstMatch(m.group(2)!)!.group(1)!),
      ),
  ];
}

/// Where the replay sends filtered fixes and the freeze flag (the real
/// `NavigationStatsNotifier` in the test).
abstract class ReplayStatsSink {
  void onFilteredFix(FilteredFix fix, {required bool reanchor});
  void setStationary(bool stationary);
  double get distanceMeters;
}

class ReplayResult {
  ReplayResult({
    required this.truthDistanceM,
    required this.statsDistanceM,
    required this.dots,
    required this.filtered,
    required this.jumpyMedian,
    required this.gateRejects,
    required this.kalmanRejects,
    required this.reanchors,
  });

  /// Length of the 1 Hz truth path (interpolated Strava, jumpy stop = its
  /// median point).
  final double truthDistanceM;
  final double statsDistanceM;

  /// Held dot (camera rule: a stationary, non-re-anchored fix does not move
  /// it) per second that had an accepted fix.
  final Map<int, ({double lat, double lon})> dots;
  final Map<int, FilteredFix> filtered;
  final ({double lat, double lon}) jumpyMedian;
  final int gateRejects;
  final int kalmanRejects;
  final int reanchors;
}

/// Box–Muller.
double _gauss(math.Random r) {
  final u1 = r.nextDouble().clamp(1e-12, 1.0);
  final u2 = r.nextDouble();
  return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
}

double _median(List<double> v) {
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

/// Replays the hike at 1 Hz through the REAL power engine, gate, filter and
/// stats, with a synthetic but realistic GPS error model:
/// - walking and clean stops: Gauss–Markov drift (σ 6 m, τ 900 s) plus
///   white noise σ 2 m, reported accuracy 8 m;
/// - clean stops (Terasa, long break): multipath jumps of 60–400 m, 1–3 s
///   long, starting with probability 1/60 per second, accuracy 9 m;
/// - the jumpy stop: the real Strava positions (60–566 m jumps) + σ 1.5 m;
/// - [replayGaps]: no fixes.
/// Steps: truth distance / 0.72 m, delivered every 2 s; 0 during stops.
ReplayResult replayStrava(
  List<StravaPoint> pts,
  ReplayStatsSink stats, {
  int seed = 20261121,
}) {
  final jumpyLat = _median([
    for (var i = jumpyStop.start; i < jumpyStop.end; i++) pts[i].lat,
  ]);
  final jumpyLon = _median([
    for (var i = jumpyStop.start; i < jumpyStop.end; i++) pts[i].lon,
  ]);
  bool still(int i) =>
      terasaStop.contains(i) || jumpyStop.contains(i) || longBreak.contains(i);
  ({double lat, double lon}) truthOf(int i) => jumpyStop.contains(i)
      ? (lat: jumpyLat, lon: jumpyLon)
      : (lat: pts[i].lat, lon: pts[i].lon);
  ({double lat, double lon}) truthAt(int s) {
    final i = s ~/ 10;
    if (i + 1 >= pts.length) return truthOf(pts.length - 1);
    final f = (s % 10) / 10;
    final a = truthOf(i), b = truthOf(i + 1);
    return (lat: a.lat + (b.lat - a.lat) * f, lon: a.lon + (b.lon - a.lon) * f);
  }

  final n = (pts.length - 1) * 10;
  // Cumulative steps per second.
  final cum = List<int>.filled(n + 1, 0);
  var carry = 0.0;
  for (var s = 1; s <= n; s++) {
    if (still(s ~/ 10)) {
      cum[s] = cum[s - 1];
      continue;
    }
    final a = truthAt(s - 1), b = truthAt(s);
    carry += navDistanceM(a.lat, a.lon, b.lat, b.lon) / 0.72;
    final whole = carry.floor();
    carry -= whole;
    cum[s] = cum[s - 1] + whole;
  }

  final t0 = DateTime.utc(2026, 11, 21, 7, 40);
  var now = t0;
  final engine = MountainPowerEngine(
    clock: () => now,
    onStatsFrozenChanged: stats.setStationary,
  );
  final pipeline = NavFixPipeline(
    engine: engine,
    isRecording: true,
    consumeTierChange: () => false,
    isActive: () => true,
    clock: () => now,
    startTicker: false,
  );

  final r = math.Random(seed);
  final decay = math.exp(-1 / 900);
  final drive = math.sqrt(1 - decay * decay);
  var driftE = 0.0, driftN = 0.0;
  var jumpLeft = 0;
  var jumpE = 0.0, jumpN = 0.0;
  var truthDist = 0.0;
  ({double lat, double lon})? lastTruth;
  ({double lat, double lon})? held;
  final dots = <int, ({double lat, double lon})>{};
  final filtered = <int, FilteredFix>{};
  var gateRejects = 0, kalmanRejects = 0, reanchors = 0;

  for (var s = 0; s <= n; s++) {
    final i = s ~/ 10;
    now = t0.add(Duration(seconds: s));
    driftE = decay * driftE + drive * 6 * _gauss(r);
    driftN = decay * driftN + drive * 6 * _gauss(r);
    if (s % 2 == 0) {
      engine.ingestMotionEvent(
        MountainMotionEvent(
          kind: MountainMotionEventKind.steps,
          stepsTotal: cum[s],
          at: now,
        ),
      );
    }
    final tr = truthAt(s);
    final prevTruth = lastTruth;
    final truthStep = prevTruth == null
        ? 0.0
        : navDistanceM(prevTruth.lat, prevTruth.lon, tr.lat, tr.lon);
    truthDist += truthStep;
    lastTruth = tr;

    if (!replayGaps.any((g) => g.contains(i))) {
      double lat, lon;
      var acc = 8.0;
      if (jumpyStop.contains(i)) {
        final f = LocalFrame(pts[i].lat, pts[i].lon);
        lat = f.lat(1.5 * _gauss(r));
        lon = f.lon(1.5 * _gauss(r));
        acc = 9;
      } else {
        var e = driftE + 2 * _gauss(r);
        var nn = driftN + 2 * _gauss(r);
        if (terasaStop.contains(i) || longBreak.contains(i)) {
          if (jumpLeft == 0 && r.nextDouble() < 1 / 60) {
            jumpLeft = 1 + r.nextInt(3);
            final ang = r.nextDouble() * 2 * math.pi;
            final d = 60 + r.nextDouble() * 340;
            jumpE = d * math.sin(ang);
            jumpN = d * math.cos(ang);
          }
          if (jumpLeft > 0) {
            jumpLeft--;
            e = jumpE;
            nn = jumpN;
            acc = 9;
          }
        }
        final f = LocalFrame(tr.lat, tr.lon);
        lat = f.lat(nn);
        lon = f.lon(e);
      }
      final result = pipeline.onPosition(
        geo.Position(
          latitude: lat,
          longitude: lon,
          timestamp: now,
          accuracy: acc,
          altitude: pts[i].ele,
          altitudeAccuracy: 5,
          heading: 0,
          headingAccuracy: 0,
          speed: math.max(0, truthStep + 0.1 * _gauss(r)),
          speedAccuracy: 0.5,
        ),
      );
      final f = result.filtered;
      if (!result.verdict.accepted) {
        gateRejects++;
      } else if (f == null) {
        kalmanRejects++;
      } else {
        if (result.reanchored) reanchors++;
        stats.onFilteredFix(f, reanchor: result.reanchored);
        final h = held;
        // Camera rule (A3): a stationary, non-re-anchored fix never moves
        // the dot.
        if (!(f.stationary && h != null && !result.reanchored)) {
          held = (lat: f.lat, lon: f.lon);
        }
        dots[s] = held!;
        filtered[s] = f;
      }
    }
    pipeline.tick();
  }
  pipeline.dispose();
  engine.dispose();

  return ReplayResult(
    truthDistanceM: truthDist,
    statsDistanceM: stats.distanceMeters,
    dots: dots,
    filtered: filtered,
    jumpyMedian: (lat: jumpyLat, lon: jumpyLon),
    gateRejects: gateRejects,
    kalmanRejects: kalmanRejects,
    reanchors: reanchors,
  );
}

/// Largest distance of any value in [window] (in Strava indices, skipping
/// the first [settleS] seconds) from [ref].
double maxDistanceInWindow(
  Map<int, ({double lat, double lon})> bySecond,
  IndexWindow window,
  ({double lat, double lon}) ref, {
  int settleS = 30,
}) {
  var worst = 0.0;
  bySecond.forEach((s, p) {
    if (s >= window.start * 10 + settleS && s < window.end * 10) {
      worst = math.max(worst, navDistanceM(ref.lat, ref.lon, p.lat, p.lon));
    }
  });
  return worst;
}

/// Gate replay of the app's own recording (A1 acceptance on real data).
({List<GateVerdict> verdicts, double worstAcceptedSpeedOver20m})
replayAppRecordingThroughGate(List<NavFix> fixes) {
  final gate = FixPlausibilityGate();
  final verdicts = <GateVerdict>[];
  NavFix? prev;
  var worst = 0.0;
  for (final f in fixes) {
    final v = gate.evaluate(f);
    verdicts.add(v);
    if (!v.accepted) continue;
    if (!v.reanchored && prev != null) {
      final d = navDistanceM(prev.lat, prev.lon, f.lat, f.lon);
      final dt = f.time.difference(prev.time).inMilliseconds / 1000;
      if (d > 20 && dt > 0) worst = math.max(worst, d / dt);
    }
    prev = f;
  }
  return (verdicts: verdicts, worstAcceptedSpeedOver20m: worst);
}
```

Create `test/field_replay/field_2026_11_21_test.dart`:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/models/navigate_response.dart';
import 'package:wanderer/provider/navigation_stats_provider.dart';
import 'package:wanderer/util/navigation/fix_plausibility_gate.dart';
import 'package:wanderer/util/navigation/nav_fix.dart';

import 'replay_harness.dart';

/// The real stats notifier behind the replay.
class _StatsSink implements ReplayStatsSink {
  _StatsSink(this._container, this._response) {
    _container.listen(navigationStatsProvider(_response), (_, _) {});
  }

  final ProviderContainer _container;
  final NavigateResponse _response;

  NavigationStatsNotifier get _n =>
      _container.read(navigationStatsProvider(_response).notifier);

  @override
  void onFilteredFix(FilteredFix fix, {required bool reanchor}) =>
      _n.onFilteredFix(fix, reanchor: reanchor);

  @override
  void setStationary(bool stationary) => _n.setStationary(stationary);

  @override
  double get distanceMeters =>
      _container.read(navigationStatsProvider(_response)).distanceMeters;
}

/// Strava's stop point at Terasa (main plan T9).
const _terasa = (lat: 45.48395, lon: 25.59129);

void main() {
  final skip = fieldFixturesSkipReason;

  group('field replay 2026-11-21 (Strava stream, synthetic 1 Hz GPS)', () {
    late ReplayResult res;

    setUpAll(() {
      if (skip != null) return;
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final response = NavigateResponse(
        shape: const [
          [0.0, 0.0],
          [0.001, 0.0],
        ],
        maneuvers: const [
          NavigateManeuver(instruction: 'Start', length: 111, beginShapeIndex: 0, bearing: 0),
          NavigateManeuver(instruction: 'Arrive', length: 0, beginShapeIndex: 1, bearing: 0),
        ],
      );
      res = replayStrava(loadStravaPoints(), _StatsSink(container, response));
    });

    test('recorded distance is within 6 % of the true path', () {
      // Measured: truth 13 181 m, stats 12 792 m (ratio 0.971). Before Wave
      // F the same hike recorded 16.7 km on Strava and lost holes in the app.
      final ratio = res.statsDistanceM / res.truthDistanceM;
      expect(ratio, inInclusiveRange(0.94, 1.06), reason: 'ratio $ratio');
    }, skip: skip);

    test('the dot does not move during the 50 min break', () {
      final first = res.dots.entries
          .firstWhere((e) => e.key >= longBreak.start * 10 + 30)
          .value;
      expect(maxDistanceInWindow(res.dots, longBreak, first), lessThan(15));
    }, skip: skip);

    test('at Terasa the dot stays within 25 m of where Strava was (T9)', () {
      expect(maxDistanceInWindow(res.dots, terasaStop, _terasa), lessThan(25));
    }, skip: skip);

    test('in the jumpy stop the dot stays within 25 m of the true spot', () {
      expect(
        maxDistanceInWindow(res.dots, jumpyStop, res.jumpyMedian),
        lessThan(25),
      );
    }, skip: skip);

    test('the gate did real work and re-anchored only rarely', () {
      expect(res.gateRejects, greaterThan(500)); // the stop jumps
      expect(res.reanchors, lessThanOrEqualTo(5));
    }, skip: skip);
  });

  group('field replay 2026-11-21 (the app recording)', () {
    test('the 377 m / 67.9 s and 35 m / 5.0 s jumps are rejected; the gate '
        're-anchors right after; no accepted step > 20 m is faster than 3.5 m/s', () {
      final fixes = loadAppRecording();
      expect(fixes, hasLength(454));
      final r = replayAppRecordingThroughGate(fixes);
      final rejected = [
        for (var i = 0; i < r.verdicts.length; i++)
          if (!r.verdicts[i].accepted) i,
      ];
      final reanchored = [
        for (var i = 0; i < r.verdicts.length; i++)
          if (r.verdicts[i].reanchored) i,
      ];
      expect(rejected, [1, 2, 9, 10]);
      expect(r.verdicts[1].reason, FixRejectReason.tooFast);
      expect(r.verdicts[9].reason, FixRejectReason.tooFast);
      expect(reanchored, [3, 11]);
      expect(r.worstAcceptedSpeedOver20m, lessThan(3.5)); // measured 1.24
    }, skip: skip);
  });
}
```

- [ ] **Step 2: run** `cd app && flutter test test/field_replay/` → before A1–A7 exist: compile errors; with A1–A7 landed (this task comes last) the expected first run is `All tests passed!` — A9 is an acceptance test of the earlier tasks, so its "failing" state is checked by temporarily breaking one rule: set `FixPlausibilityGate.reanchorMinSteps` to 0 locally → the break, Terasa and jumpy-stop tests must fail (measured: the dot ends 300–565 m off, 126 re-anchors — exactly T9); revert.
- [ ] **Step 3: implementation** — none beyond the two files above (they are the deliverable).
- [ ] **Step 4: run** `cd app && flutter test test/field_replay/` → `All tests passed!` (6 tests); with the fixture folder renamed away: `All tests skipped.` / `+0 ~6` (6 skipped, 0 failures).
- [ ] **Step 5:** `cd app && flutter analyze test/field_replay/replay_harness.dart test/field_replay/field_2026_11_21_test.dart` → `No issues found!`

**Privacy:** the harness never prints coordinates; failure messages show only ratios and metres. The only coordinate in the test source is the T9 Terasa point already quoted in the main plan.

**References:** Gauss–Markov GPS error models (e.g. Rankin, "GPS and differential GPS: An error model for sensor simulation", IEEE PLANS 1994); main plan T1, T2, T9, DF-7.

---

## Integration notes

Every `TODO(wave-f-integration)` G1a leaves, and every line outside G1a's files that integration must write:

1. **Dispose the pipeline** — `routes/navigation_screen.dart` `dispose()` (`:2824`), right after `_powerWatchdogTimer?.cancel();`:
   ```dart
       _fixPipeline.dispose();
   ```
   (Before integration the pipeline disposes itself on the first tick after `mounted` turns false, so nothing leaks meanwhile.)
2. **Filtered fix to G3** (C-8) — in the per-fix handler, replace the line `// TODO(wave-f-integration): _trackProgress.onFilteredFix(f);` with:
   ```dart
           _trackProgress.onFilteredFix(f);
   ```
3. **GPX segments at save** — `_saveRecordedTrack` (`routes/navigation_screen.dart:2976`): replace `final gpx = buildGpxFromPoints(navState.breadcrumb);` with:
   ```dart
         // New <trkseg> at holes (> 120 s) and jumps (> 6 m/s on foot,
         // 20 m/s cycling), so neither adds distance (Wave F A2, T2).
         final gpx = buildBreadcrumbGpx(
           navState.breadcrumb,
           maxSpeedMps: _fixPipeline.isCycling ? 20.0 : 6.0,
         );
   ```
   `buildBreadcrumbGpx` is in `provider/navigation_provider.dart`, already imported by the screen (`:54`). If `buildGpxFromPoints` then has no other use in the screen, drop `util/gpx/gpx.dart` from its imports only if `flutter analyze` reports it unused.
4. **Cycling for trail navigation** — `_initTrailNavigation` (`routes/navigation_screen.dart:850-863`), right after the `final isCycling = …;` statement:
   ```dart
       _fixPipeline.setCycling(isCycling);
       unawaited(_positionSource.setCycling(isCycling));
   ```
5. **A8 altitude** (other G1 agent) — the single place to put a baro/DEM altitude into the filtered fix is `NavFixPipeline.onPosition`, step 4, right after the `if (filtered == null) { … }` block and before `_lastAcceptedRaw = raw;`:
   ```dart
       // final altitude = <A8's fused altitude for raw.time>;
       // filtered = filtered.copyWith(altitudeM: altitude);
   ```
   (make `filtered` a non-final local). Stats, breadcrumb, pings and fusion all read `f.altitudeM`, so nothing else changes.
6. **G3 C6 reports** ("last raw accepted fix ≤ 60 s old"):
   ```dart
       final raw = _fixPipeline.lastAcceptedRaw;
       final usable = raw != null &&
           DateTime.now().difference(raw.time) <= const Duration(seconds: 60);
   ```
7. **G5 share row** (C-6): collect `await NavTrace.instance.files()` plus the crash-log path (`CrashLog.instance.filePath()`, contract C-6; skip it when null), then share them in one sheet with `SharePlus.instance.share(ShareParams(files: [for (final p in paths) XFile(p)]))` (or `Share.shareXFiles` — whichever `share_plus 12` exposes; G5 checks). No zip (no `archive` dependency).
8. **Contracts table** (`00-contracts.md`, persisted files): add `nav_stride.json` — G1 — `{"strideM": 0.74, "savedAt": "<ISO-8601 UTC>"}`; and `nav_trace.jsonl` / `nav_trace.1.jsonl` — G1 — JSON lines, schema in this file's A5 section, ≤ 2 × 5 MiB.
9. **Main plan text**: A4's "permission asked in `request_start_permissions.dart` via TODO" is replaced by Correction 9 (asked from navigation's `initState`, no TODO in G4's file). The main plan's `{"type":"steps",…}` shape is `{"kind":"steps",…}` (Correction 5).
10. **Redundant but kept:** the 15 s `_powerWatchdogTimer` (`:675-684`) still calls `evaluateTick()` and refreshes the battery; the 1 s pipeline tick now does the evaluation. Integration may leave both (idempotent).

## Verification checklist

- [ ] `cd app && flutter test test/util/navigation/ test/services/power/ test/services/tracelet_position_source_test.dart test/services/navigation/nav_camera_follow_controller_test.dart test/provider/ test/field_replay/` → `All tests passed!` (field replay: 6 passed with the fixtures, 6 skipped without).
- [ ] `cd app && flutter analyze` on every file named in A1–A9 → `No issues found!`
- [ ] `cd app/android && ./gradlew :app:compileDebugKotlin` → `BUILD SUCCESSFUL`; Xcode Runner simulator build → `Build Succeeded` (no `pod install`).
- [ ] `grep -n "DateTime.now()" app/lib/services/tracelet_position_source.dart` → only `seedPositionFrom`, `parseFixTime`'s caller in `_onLocation` (`DateTime.now()` passed as `now`) — never as a fix timestamp.
- [ ] `grep -n "setConfig" app/lib/services/tracelet_position_source.dart` → only `setCycling` (filter key) and `_pushNotificationConfig` (baseline config); none in `applyGpsTier`.
- [ ] `grep -n "speedStationaryDelay" app/lib/services/tracelet_position_source.dart` → `disabledStationaryDelayS` (86400).
- [ ] Merged manifest (`app/build/app/intermediates/merged_manifests/…/AndroidManifest.xml` after a debug build) contains `android.permission.ACTIVITY_RECOGNITION` exactly once.
- [ ] **Device, sitting test (30 min, phone on a table, navigating):** `nav_trace.jsonl` shows one `tier` event to `stationarySleep` ≈ 90 s after sitting down and no other tier event; `gps_check` events at 10, 12, 14 … min; every `dot` line of the sit has `src: frozen` and the same lat/lon; the stats distance does not grow.
- [ ] **Device, walking off:** stats unfreeze within ≈ 4 s of the first steps (2 s step batching + the 10-steps rule); a `tier` event back to `foreground3m`.
- [ ] **Device, screen on/off 10× while walking:** no `tier` event; Android `adb shell dumpsys location` shows no new fused request per toggle.
- [ ] **Device, tunnel / long hole:** the saved GPX has a new `<trkseg>` after the hole; the saved distance does not include the straight line across it.
- [ ] **Permission:** first navigation of a run shows the reason dialog once (RO „Ca să știm când stai pe loc și să nu sară poziția”, „Nu acum” / „Permite”); „Nu acum” → no system prompt, app works; second navigation in the same run → no dialog.
- [ ] `nav_trace.jsonl` rotates to `nav_trace.1.jsonl` above 5 MiB (unit test) and never more than two files exist.

## Open questions

1. **Android re-subscribes the fused provider on every in-place tier change** (tracelet's own doc for `updateLocationProviderOptions`). With identical foreground/background options this happens only on real tier changes (sleep in/out, expedition, SOS). **Recommended default: accept it** — it is a callback-preserving re-subscription, not a pipeline restart, and the count drops from 40+ per 5 h (T11) to a handful.
2. **Background distance filter 3 m instead of 5 m.** Screen-off walking now records at 3 m. **Recommended default: yes** — the battery cost of 3 m vs 5 m at walking speed is small next to the cost and the track holes of a restart on every screen toggle; expedition (12 m) and sleep (25 m) remain the battery tiers.
3. **A counter that registers but never counts** (permission revoked while running, broken sensor) would make the engine believe the user is standing while walking. Mitigated natively (the first `total: 0` is only sent with permission). **Recommended default: no extra Dart fallback in Wave F**; if a field trace ever shows `steps` totals frozen while `fix` lines move > 100 m, add "3 consistent displaced accepted fixes with 0 steps for 2 min → ignore the counter for the session".
4. **While standing, fusion / pings / reports get the filtered fix, the dot gets the held position.** On the replay's jumpy stop the filtered fix wandered up to 61 m from the true spot while the held dot stayed within 7 m. **Recommended default: leave it for Wave F** (G2's pings already mark `stale`); a later wave can send `_cameraFollow.latestLat/latestLon` while `f.stationary`.
5. **Stride learning uses the straight line over ≥ 60 s windows**, which under-reads on switchbacks (the stride only shapes a σ 0.3 m/s speed prior, is clamped 0.45–1.0 m and smoothed α 0.1). **Recommended default: keep.**
6. **GPS watchdog cadence** (first check 10 min into sleep, then every 2 min). **Recommended default: keep**; revisit only if a field trace shows the checks costing noticeable battery (each is ≈ 2–5 s of GNSS when warm, up to the 30 s timeout when cold).
7. **Trace always on?** **Recommended default: yes** for every navigation/recording session (capped at 2 × 5 MiB, only shared by the user through G5); no settings toggle.
